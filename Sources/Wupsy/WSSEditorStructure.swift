import Foundation

// Every item is an independent native List row, including effects. IDs come from
// the session identity map, never from the rendered row's index or its title.
struct WSSEditorStructureRow: Identifiable, Equatable {
    let id: WSSEditorSelection
    let title: String
    let depth: Int
    /// Only layer rows have visibility. Resolve it once, including workingScene's fallback.
    let visible: Bool?
    var symbol: String {
        guard let visible else { return Self.effectSymbol }
        return visible ? "eye" : "eye.slash"
    }

    /// The mark of every effect, as its own layer or below an image.
    static let effectSymbol = "fx"
}

extension WSSSceneDocumentV1.Layer.Content {
    /// The one rule of the layer list: only image layers carry the picture symbol,
    /// every other layer is an effect.
    var listSymbol: String {
        if case .image = self { return "photo" }
        return WSSEditorStructureRow.effectSymbol
    }
}

extension WSSEditorDocument {
    /// The kind symbol next to the visibility button, none for a hidden layer.
    func layerKindSymbol(_ id: WSSLayerID) -> String? {
        guard !closed, !interactionLocked,
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            workingScene.layers[index].visible
        else { return nil }
        return state.workingModel.layers[index].content.listSymbol
    }

    /// Model (painter) order. The list renders `displayedStructureRows`.
    var structureRows: [WSSEditorStructureRow] {
        var rows: [WSSEditorStructureRow] = []
        let names = layerNames
        let scene = workingScene
        for (index, layer) in state.workingModel.layers.enumerated() {
            guard identity.layers.indices.contains(index) else { continue }
            let ids = identity.layers[index]
            rows.append(
                WSSEditorStructureRow(
                    id: .layer(ids.id), title: names[index],
                    depth: 0, visible: scene.layers[index].visible))
            guard case .image(let image) = layer.content else { continue }
            for (effectIndex, effect) in image.effects.enumerated() {
                guard ids.effects.indices.contains(effectIndex) else { continue }
                let name = effect.native.editorTitle()
                rows.append(
                    WSSEditorStructureRow(
                        id: .effect(ids.id, ids.effects[effectIndex]),
                        title: EditorText.effectOrdinal.format(effectIndex + 1, name), depth: 1,
                        visible: nil))
            }
        }
        return rows
    }

    // Selection and summary dispatch never inspect translated presentation text.
    var inspectorSections: [WSSInspectionSection] {
        WSSInspectionSection.summaries(selectedInspection)
    }

    var selectedInspection: [WSSInspectionSection] {
        WSSInspectionSection.selected(inspection, effectIndex: effectAddress?.effectIndex)
    }
}
