import Foundation

/// Editor only: the new start of a bubble layer whose empty start was just switched on while
/// Live Preview was already running. The layer counts its time from the first picture drawn
/// with it; every other layer keeps the scene time. Never stored.
final class WSSBubblesRestart: Equatable, @unchecked Sendable {
    private var origin: Double?

    /// The time of the layer at `sceneTime`. A scene time before the start begins anew.
    func layerTime(at sceneTime: Double) -> Double {
        let start = origin.map { min($0, sceneTime) } ?? sceneTime
        origin = start
        return sceneTime - start
    }

    static func == (a: WSSBubblesRestart, b: WSSBubblesRestart) -> Bool { a === b }
}

extension WSSEditorDocument {
    /// Remembers each bubble layer's empty start and gives a layer a new start when it was
    /// switched on, by an edit, Undo, Redo or Revert.
    func trackBubblesEmptyStarts() {
        for (index, layer) in state.workingModel.layers.enumerated() {
            guard case .bubbles(let bubbles) = layer.content,
                identity.layers.indices.contains(index)
            else { continue }
            let id = identity.layers[index].id
            let enabled = bubbles.bubbles.emptyStart
            if !enabled {
                bubblesRestarts[id] = nil
            } else if bubblesEmptyStarts[id] == false {
                bubblesRestarts[id] = WSSBubblesRestart()
            }
            bubblesEmptyStarts[id] = enabled
        }
    }

    /// The model Live Preview prepares: the working model with the new starts.
    func withBubblesRestarts(_ model: WSSSceneDocumentV1) -> WSSSceneDocumentV1 {
        guard !bubblesRestarts.isEmpty else { return model }
        var result = model
        for index in result.layers.indices where identity.layers.indices.contains(index) {
            guard case .bubbles(var layer) = result.layers[index].content,
                let restart = bubblesRestarts[identity.layers[index].id]
            else { continue }
            layer.restart = restart
            result.layers[index].content = .bubbles(layer)
        }
        return result
    }
}
