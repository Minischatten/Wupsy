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

/// The depth change controls shared by Music Notes and surface flow. The texts
/// are stored under the Music Notes keys.
struct WSSDepthControls<Extra: View>: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    let depth: WSSMusicNotesDepth?
    /// Applies one change of the layer's depth under this undo name.
    let change: (_ name: String, _ change: (inout WSSMusicNotesDepth) -> Void) throws -> Void
    /// Effect specific controls, shown while depth changes are enabled. They get
    /// the available targets.
    @ViewBuilder var extra:
        (_ targets: [(id: WSSLayerID, visible: Bool)], _ target: WSSLayerID?)
            -> Extra
    @State private var error: String?

    private var targets: [(id: WSSLayerID, depthID: UUID?, title: String, visible: Bool)] {
        document.state.workingModel.layers.enumerated().compactMap { index, node in
            guard case .image(let image) = node.content, image.composition == "sourceOver"
            else { return nil }
            let title = node.name ?? URL(fileURLWithPath: image.asset).lastPathComponent
            return (
                document.identity.layers[index].id, image.depthID, "\(index + 1). \(title)",
                image.visible
            )
        }
    }

    var body: some View {
        let options = targets
        let target = depth.flatMap { depth in options.first { $0.depthID == depth.target }?.id }
        VStack(alignment: .leading, spacing: 6) {
            Text(WSSMusicNotesText.text("depthTitle")).wupsyFont(.headline)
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
                        set: { value in edit("depthEnabled") { $0.enabled = value } }))
                if depth.enabled {
                    extra(options.map { ($0.id, $0.visible) }, target)
                    if target == nil {
                        Text(WSSMusicNotesText.text("depthUnavailable")).wupsyFont(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    sidePicker("depthStart", value: depth.start) { side in
                        edit("depthStart") { $0.start = side }
                    }
                    ForEach(depth.changes.indices, id: \.self) { index in
                        changeRow(depth.changes[index], index: index)
                    }
                    Button(WSSMusicNotesText.text("depthAdd")) {
                        edit("depthAdd") { value in
                            let boundaries = [Float(0)] + value.changes.map(\.position) + [100]
                            let intervals = boundaries.indices.dropLast()
                            guard
                                let i = intervals.max(by: {
                                    boundaries[$0 + 1] - boundaries[$0] < boundaries[$1 + 1]
                                        - boundaries[$1]
                                })
                            else { return }
                            let position = (boundaries[i] + boundaries[i + 1]) / 2
                            let side = i == 0 ? value.start : value.changes[i - 1].side
                            value.changes.insert(
                                .init(
                                    position: position, side: side == .inFront ? .behind : .inFront),
                                at: i)
                        }
                    }.disabled(depth.changes.count >= WSSMusicNotesDepth.maximumChanges)
                }
            }
            if let error { Text(error).wupsyFont(.caption).foregroundStyle(.red) }
        }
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

    private func changeRow(_ point: WSSMusicNotesDepth.Change, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(WSSMusicNotesText.text("depthPosition")).wupsyFont(.caption)
                Spacer()
                WSSParameterTextField(
                    value: point.position, range: 0...100,
                    title: WSSMusicNotesText.text("depthPosition"),
                    maximumFractionDigits: 3
                ) { position in
                    try change(WSSMusicNotesText.text("depthPosition")) {
                        guard $0.changes.indices.contains(index) else { return }
                        $0.changes[index].position = position
                    }
                }.wupsyControlFrame(width: 76)
            }
            sidePicker("depthSection", value: point.side) { side in
                edit("depthSection") {
                    if $0.changes.indices.contains(index) { $0.changes[index].side = side }
                }
            }
            Button(WSSMusicNotesText.text("depthRemove")) {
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
