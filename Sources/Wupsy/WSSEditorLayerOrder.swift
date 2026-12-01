import Foundation

// The one place that translates between the two layer orders:
//
// - Model order is painter order (manifest, renderer, identity map): index 0 is
//   drawn first, behind every later layer.
// - Display order is the structure list: the front layer is the top row.
//
// Only the layer groups are reversed. A group is a layer row followed by its
// effect rows, which stay in processing order.
enum WSSLayerListOrder {
    static func displayed(_ modelRows: [WSSEditorStructureRow]) -> [WSSEditorStructureRow] {
        var groups: [[WSSEditorStructureRow]] = []
        for row in modelRows {
            if row.depth == 0 || groups.isEmpty {
                groups.append([row])
            } else {
                groups[groups.count - 1].append(row)
            }
        }
        return groups.reversed().flatMap { $0 }
    }

    /// Model index offset of one step in the list. A list step of -1 is up.
    static func modelOffset(listStep: Int, for selection: WSSEditorSelection) -> Int {
        switch selection {
        case .layer: return -listStep
        case .effect: return listStep
        }
    }
}

extension WSSEditorDocument {
    /// The rows exactly as the structure list renders them.
    var displayedStructureRows: [WSSEditorStructureRow] {
        WSSLayerListOrder.displayed(structureRows)
    }

    func canMoveSelectionInList(by listStep: Int) -> Bool {
        guard let selection else { return false }
        return canMoveSelection(
            by: WSSLayerListOrder.modelOffset(listStep: listStep, for: selection))
    }

    func moveSelectionInList(by listStep: Int) throws {
        guard let selection else { return }
        try moveSelection(by: WSSLayerListOrder.modelOffset(listStep: listStep, for: selection))
    }

    /// Image layers that depth control can refer to, in display order. Titles
    /// carry a position only where image layers share the same title.
    var depthTargetOptions: [(id: WSSLayerID, depthID: UUID?, title: String, visible: Bool)] {
        let images = state.workingModel.layers.enumerated().reversed().compactMap {
            index, node
                -> (index: Int, image: WSSSceneDocumentV1.Image, title: String)? in
            guard case .image(let image) = node.content, identity.layers.indices.contains(index)
            else { return nil }
            return (index, image, node.name ?? URL(fileURLWithPath: image.asset).lastPathComponent)
        }
        let totals = Dictionary(images.map { ($0.title, 1) }, uniquingKeysWith: +)
        var seen: [String: Int] = [:]
        return images.compactMap { entry in
            // Count every image row of the list, also those that cannot be a target.
            let position = (seen[entry.title] ?? 0) + 1
            seen[entry.title] = position
            guard entry.image.composition == "sourceOver" else { return nil }
            let total = totals[entry.title] ?? 1
            let title =
                total > 1
                ? EditorText.depthTargetSameName.format(entry.title, position, total)
                : entry.title
            return (
                identity.layers[entry.index].id, entry.image.depthID, title, entry.image.visible
            )
        }
    }
}
