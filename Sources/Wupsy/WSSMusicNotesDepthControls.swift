import SwiftUI

extension WSSEditorDocument {
    /// Gives the image its depth identifier where it has none and lets the Music
    /// Notes or surface flow layer refer to it, as one Undo step.
    func setDepthTarget(_ target: WSSLayerID, for source: WSSLayerID) throws {
        guard permitsStructureEditing, finishEditing(),
            let sourceIndex = identity.layers.firstIndex(where: { $0.id == source }),
            let targetIndex = identity.layers.firstIndex(where: { $0.id == target })
        else { return }
        var model = state.workingModel
        guard case .image(var image) = model.layers[targetIndex].content,
            image.composition == "sourceOver"
        else { return }
        let id = image.depthID ?? UUID()
        func updated(_ depth: WSSMusicNotesDepth?) -> WSSMusicNotesDepth {
            var result = depth ?? .init(target: id)
            result.target = id
            return result
        }
        switch model.layers[sourceIndex].content {
        case .particles(var layer) where layer.source.followsPath:
            layer.depth = updated(layer.depth)
            model.layers[sourceIndex].content = .particles(layer)
        case .musicNotes(var notes):
            notes.depth = updated(notes.depth)
            model.layers[sourceIndex].content = .musicNotes(notes)
        case .slime(var slime):
            slime.depth = updated(slime.depth)
            model.layers[sourceIndex].content = .slime(slime)
        default: return
        }
        image.depthID = id
        model.layers[targetIndex].content = .image(image)
        try mutate(model, name: WSSMusicNotesText.text("depthTarget"))
    }
}

struct WSSDepthChangeFocus: Equatable {
    let layer: WSSLayerID
    let index: Int
}

extension WSSEditorDocument {
    /// What the canvas shows about the depth changes of a path layer: the change
    /// points while they are enabled, and the side of every section only while
    /// they take effect in the rendered scene.
    func pathDepthGuide(_ id: WSSLayerID) -> (marks: [Float], sides: [WSSMusicNotesDepth.Side])? {
        guard let index = identity.layers.firstIndex(where: { $0.id == id }) else { return nil }
        guard let depth = pathDepth(id), depth.enabled else { return nil }
        let effective = WSSMusicNotesDepth.plan(for: workingScene).values.contains {
            $0.contains(index)
        }
        return (
            depth.changes.map(\.position),
            effective ? [depth.start] + depth.changes.map(\.side) : []
        )
    }
}

/// The depth change controls shared by Music Notes and surface flow. The texts
/// are stored under the Music Notes keys.
struct WSSDepthControls<Extra: View>: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    let depth: WSSMusicNotesDepth?
    var showsHeading = true
    /// Applies one change of the layer's depth under this undo name.
    let change: (_ name: String, _ change: (inout WSSMusicNotesDepth) -> Void) throws -> Void
    /// Effect specific controls, shown while depth changes are enabled. They get
    /// the available targets.
    @ViewBuilder var extra:
        (_ targets: [(id: WSSLayerID, visible: Bool)], _ target: WSSLayerID?)
            -> Extra
    @State private var error: String?
    private var resets: WSSResets {
        .init(finishEditing: document.finishEditing, perform: perform)
    }

    var body: some View {
        let options = document.depthTargetOptions
        let target = depth.flatMap { depth in options.first { $0.depthID == depth.target }?.id }
        VStack(alignment: .leading, spacing: 6) {
            if showsHeading { Text(WSSMusicNotesText.text("depthTitle")).wupsyFont(.headline) }
            Picker(
                WSSMusicNotesText.text("depthTarget"),
                selection: Binding(
                    get: { target },
                    set: { id in
                        perform {
                            if let id { try document.setDepthTarget(id, for: layer) }
                        }
                    })
            ) {
                Text(WSSMusicNotesText.text("depthChoose")).tag(nil as WSSLayerID?).disabled(true)
                ForEach(options, id: \.id) { option in
                    Text(option.title).tag(option.id as WSSLayerID?)
                }
            }
            .disabled(options.isEmpty)
            if let depth {
                Toggle(
                    WSSMusicNotesText.text("depthEnabled"),
                    isOn: Binding(
                        get: { depth.enabled },
                        set: { value in edit("depthEnabled") { $0.enabled = value } })
                )
                .wssReset(
                    resets, WSSMusicNotesText.text("depthEnabled"), "wss.depth.reset.enabled",
                    isStandard: depth.enabled == standard(depth).enabled
                ) {
                    try change(WSSMusicNotesText.text("depthEnabled")) {
                        $0.enabled = standard($0).enabled
                    }
                }
                if depth.enabled {
                    extra(options.map { ($0.id, $0.visible) }, target)
                    if target == nil {
                        Text(WSSMusicNotesText.text("depthUnavailable")).wupsyFont(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if document.pathDepthGuide(layer)?.sides.isEmpty == false {
                        note(WSSMusicNotesText.text("depthLineLegend"))
                    }
                    if let path = document.pathLayer(layer)?.path, !path.closed,
                        path.direction == .reverse
                    {
                        note(WSSMusicNotesText.text("depthReverseNote"))
                    }
                    sidePicker("depthStart", value: depth.start) { side in
                        edit("depthStart") { $0.start = side }
                    }
                    .wssReset(
                        resets, WSSMusicNotesText.text("depthStart"), "wss.depth.reset.start",
                        isStandard: depth.start == standard(depth).start
                    ) {
                        try change(WSSMusicNotesText.text("depthStart")) {
                            $0.start = standard($0).start
                        }
                    }
                    note(
                        Self.sectionText(
                            from: 0, to: depth.changes.first?.position ?? 100, side: depth.start))
                    ForEach(depth.changes.indices, id: \.self) { index in
                        changeRow(
                            depth.changes[index],
                            end: index + 1 < depth.changes.count
                                ? depth.changes[index + 1].position : 100,
                            index: index)
                    }
                    Button(WSSMusicNotesText.text("depthAdd")) {
                        var added: Int?
                        edit("depthAdd") { value in
                            let boundaries = [Float(0)] + value.changes.map(\.position) + [100]
                            let intervals = boundaries.indices.dropLast()
                            guard
                                let i = intervals.max(by: {
                                    boundaries[$0 + 1] - boundaries[$0] < boundaries[$1 + 1]
                                        - boundaries[$1]
                                })
                            else { return }
                            added = value.insertChange(
                                at: (boundaries[i] + boundaries[i + 1]) / 2)
                        }
                        if error == nil, let added { focus(added) }
                    }.disabled(depth.changes.count >= WSSMusicNotesDepth.maximumChanges)
                }
            }
            if let error { Text(error).wupsyFont(.caption).foregroundStyle(.red) }
        }
    }

    /// The image is a link and the change points are drawn by the user: neither has a default.
    private func standard(_ depth: WSSMusicNotesDepth) -> WSSMusicNotesDepth {
        .init(target: depth.target)
    }

    private func sidePicker(
        _ key: String, value: WSSMusicNotesDepth.Side,
        set: @escaping (WSSMusicNotesDepth.Side) -> Void
    ) -> some View {
        Picker(
            WSSMusicNotesText.text(key),
            selection: Binding(get: { value }, set: set)
        ) {
            ForEach(WSSMusicNotesDepth.Side.allCases, id: \.self) { side in
                Text(WSSMusicNotesText.text(side.rawValue)).tag(side)
            }
        }
    }

    static func sectionText(from: Float, to: Float, side: WSSMusicNotesDepth.Side) -> String {
        func percent(_ value: Float) -> String {
            value.formatted(.number.precision(.fractionLength(0...3)))
        }
        return String(
            format: WSSMusicNotesText.text("depthRange"), percent(from), percent(to),
            WSSMusicNotesText.text(side.rawValue))
    }

    private func note(_ text: String) -> some View {
        Text(text).wupsyFont(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func focus(_ index: Int) {
        let value = WSSDepthChangeFocus(layer: layer, index: index)
        if document.highlightedDepthChange != value { document.highlightedDepthChange = value }
    }

    /// The heading carries the number of the canvas mark and selects it.
    private func changeHeading(index: Int, section: String) -> some View {
        let value = WSSDepthChangeFocus(layer: layer, index: index)
        let selected = document.highlightedDepthChange == value
        let title = String(format: WSSMusicNotesText.text("depthChangeHeading"), index + 1)
        return VStack(alignment: .leading, spacing: 2) {
            Button {
                document.highlightedDepthChange = selected ? nil : value
            } label: {
                Label(title, systemImage: selected ? "largecircle.fill.circle" : "circle")
                    .wupsyFont(.caption).fontWeight(selected ? .bold : .regular)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityHint(
                String(format: WSSMusicNotesText.text("depthHighlightHint"), index + 1))
            note(section)
        }
    }

    private func changeRow(
        _ point: WSSMusicNotesDepth.Change, end: Float, index: Int
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            changeHeading(
                index: index,
                section: Self.sectionText(from: point.position, to: end, side: point.side))
            HStack {
                Text(WSSMusicNotesText.text("depthPosition")).wupsyFont(.caption)
                Spacer()
                WSSParameterTextField(
                    value: point.position, range: 0...100,
                    title: WSSMusicNotesText.text("depthPosition"),
                    maximumFractionDigits: 3,
                    onFocus: { focus(index) },
                    accessibilityHelp: String(
                        format: WSSMusicNotesText.text("depthChangeHeading"), index + 1)
                ) { position in
                    try change(WSSMusicNotesText.text("depthPosition")) {
                        guard $0.changes.indices.contains(index) else { return }
                        $0.changes[index].position = position
                    }
                }.wupsyControlFrame(width: 76)
            }
            sidePicker("depthSection", value: point.side) { side in
                focus(index)
                edit("depthSection") {
                    if $0.changes.indices.contains(index) { $0.changes[index].side = side }
                }
            }
            Button(WSSMusicNotesText.text("depthRemove")) {
                // The following points move up by one number.
                document.highlightedDepthChange = nil
                edit("depthRemove") {
                    if $0.changes.indices.contains(index) { $0.changes.remove(at: index) }
                }
            }
        }
    }

    private func edit(_ key: String, _ update: (inout WSSMusicNotesDepth) -> Void) {
        perform {
            guard document.finishEditing() else { return }
            try change(WSSMusicNotesText.text(key), update)
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            error = nil
        } catch { self.error = EditorErrorPresentation.message(error) }
    }
}
