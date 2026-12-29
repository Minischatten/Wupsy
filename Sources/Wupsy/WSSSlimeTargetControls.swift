import SwiftUI

/// How the target puddle of a drop source relates to the scene (order T3).
enum WSSSlimeTargetLink: Equatable {
    case none
    /// No puddle has the stored identity.
    case missing
    case hidden
    /// The source lies below the puddle in the layer list.
    case below
    /// The link takes effect, as far as the stored scene tells; the plan may still find
    /// the puddle unreachable.
    case linked
}

extension WSSEditorDocument {
    /// The puddle layers that a source can fall into, in display order (top of the layer
    /// list first). Titles carry a position only where puddles share the same title.
    var puddleTargetOptions: [(id: WSSLayerID, puddleID: UUID?, title: String, visible: Bool)] {
        let puddles = state.workingModel.layers.enumerated().reversed().compactMap {
            index, node -> (index: Int, puddle: WSSSlimePuddleLayer, title: String)? in
            guard case .slimePuddle(let puddle) = node.content,
                identity.layers.indices.contains(index)
            else { return nil }
            return (index, puddle, layerDisplayName(at: index))
        }
        let totals = Dictionary(puddles.map { ($0.title, 1) }, uniquingKeysWith: +)
        var seen: [String: Int] = [:]
        return puddles.map { entry in
            let position = (seen[entry.title] ?? 0) + 1
            seen[entry.title] = position
            let total = totals[entry.title] ?? 1
            let title =
                total > 1
                ? String(
                    format: WSSSlimeText.text("targetPuddleSameName"), entry.title, position, total)
                : entry.title
            return (identity.layers[entry.index].id, entry.puddle.id, title, entry.puddle.visible)
        }
    }

    func targetLink(for source: WSSLayerID) -> WSSSlimeTargetLink {
        guard let index = identity.layers.firstIndex(where: { $0.id == source }),
            case .slime(let slime) = state.workingModel.layers[index].content,
            let id = slime.configuration.targetPuddle
        else { return .none }
        let found = state.workingModel.layers.enumerated().first { _, node in
            if case .slimePuddle(let puddle) = node.content { return puddle.id == id }
            return false
        }
        guard let found, case .slimePuddle(let puddle) = found.element.content else {
            return .missing
        }
        if !puddle.visible || puddle.configuration.opacity <= 0 { return .hidden }
        return found.offset < index ? .linked : .below
    }

    /// What planning found for the source in the running preview, nil without a link or
    /// while the preview is not up to date.
    func targetReport(for source: WSSLayerID) -> WSSSlimeTargetReport? {
        guard let index = identity.layers.firstIndex(where: { $0.id == source }) else {
            return nil
        }
        return editorPreviewResources.targetStates[index]?.report
    }

    /// Links the source to the puddle, giving the puddle its permanent identity where it
    /// has none, or removes the link; as one Undo step.
    func setPuddleTarget(_ target: WSSLayerID?, for source: WSSLayerID) throws {
        guard permitsStructureEditing, finishEditing(),
            let sourceIndex = identity.layers.firstIndex(where: { $0.id == source }),
            case .slime(var slime) = state.workingModel.layers[sourceIndex].content
        else { return }
        var model = state.workingModel
        if let target {
            guard let targetIndex = identity.layers.firstIndex(where: { $0.id == target }),
                case .slimePuddle(var puddle) = model.layers[targetIndex].content
            else { return }
            let id = puddle.id ?? UUID()
            puddle.id = id
            model.layers[targetIndex].content = .slimePuddle(puddle)
            slime.configuration.targetPuddle = id
        } else {
            slime.configuration.targetPuddle = nil
        }
        model.layers[sourceIndex].content = .slime(slime)
        try mutate(model, name: WSSSlimeText.text("targetTitle"))
    }
}

/// The inspector section for the target puddle of a direct drop or hanging filament source.
struct WSSSlimeTargetControls: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    @State private var error: String?

    var body: some View {
        let options = document.puddleTargetOptions
        let slime = document.slimeLayer(layer)
        let stored = slime?.configuration.targetPuddle
        let link = document.targetLink(for: layer)
        let standard = WSSSlimeConfiguration().targetPerspective
        let selected = options.first { stored != nil && $0.puddleID == stored }?.id
        VStack(alignment: .leading, spacing: 6) {
            Text(WSSSlimeText.text("targetTitle")).wupsyFont(.headline)
            Picker(
                WSSSlimeText.text("targetPuddle"),
                selection: Binding(
                    get: { selected },
                    set: { id in perform { try document.setPuddleTarget(id, for: layer) } })
            ) {
                Text(WSSSlimeText.text("targetNone")).tag(nil as WSSLayerID?)
                ForEach(options, id: \.id) { option in
                    Text(option.title).tag(option.id as WSSLayerID?)
                }
            }
            .accessibilityIdentifier("wss.slime.targetPuddle")
            .accessibilityHint(WSSSlimeText.text("targetHelp"))
            .disabled(options.isEmpty && stored == nil)
            if stored == nil {
                note("targetHelp")
            }
            if let slime, stored != nil {
                Toggle(
                    WSSSlimeText.text("targetPerspective"),
                    isOn: Binding(
                        get: { slime.configuration.targetPerspective },
                        set: { value in
                            perform {
                                try document.changeSlime(
                                    layer, name: WSSSlimeText.text("targetPerspective")
                                ) { $0.configuration.targetPerspective = value }
                            }
                        })
                )
                .help(WSSSlimeText.text("targetPerspectiveHelp"))
                .accessibilityIdentifier("wss.slime.targetPerspective")
                .accessibilityHint(WSSSlimeText.text("targetPerspectiveHelp"))
                .wssReset(
                    .init(finishEditing: document.finishEditing, perform: perform),
                    WSSSlimeText.text("targetPerspective"), "wss.slime.reset.targetPerspective",
                    isStandard: slime.configuration.targetPerspective == standard
                ) {
                    try document.changeSlime(
                        layer, name: WSSSlimeText.text("targetPerspective")
                    ) { $0.configuration.targetPerspective = standard }
                }
            }
            switch link {
            case .none: EmptyView()
            case .missing:
                note("targetMissing")
                Button(WSSSlimeText.text("targetRemoveLink")) {
                    perform { try document.setPuddleTarget(nil, for: layer) }
                }
                .accessibilityIdentifier("wss.slime.targetRemove")
            case .hidden: note("targetHidden")
            case .below: note("targetBelow")
            case .linked:
                if let report = document.targetReport(for: layer) {
                    Text(
                        String(
                            format: WSSSlimeText.text("targetDistanceAuto"), locale: .current,
                            Double(report.effectiveDistance))
                    )
                    .wupsyFont(.caption).foregroundStyle(.secondary)
                    if report.lengthensInterval {
                        Text(
                            String(
                                format: WSSSlimeText.text("targetInterval"), locale: .current,
                                Double(report.effectiveInterval), Double(report.storedInterval))
                        )
                        .wupsyFont(.caption).foregroundStyle(.secondary)
                    }
                } else if document.editorPreviewResources.targetStates[
                    document.identity.layers.firstIndex { $0.id == layer } ?? -1] != nil
                {
                    note("targetUnreachable")
                }
            }
            if let error { Text(error).wupsyFont(.caption).foregroundStyle(.red) }
        }
    }

    private func note(_ key: String) -> some View {
        Text(WSSSlimeText.text(key)).wupsyFont(.caption).foregroundStyle(.secondary)
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            error = nil
        } catch {
            self.error = EditorErrorPresentation.message(error)
        }
    }
}
