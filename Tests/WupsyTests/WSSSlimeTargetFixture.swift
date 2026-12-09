import XCTest

@testable import Wupsy

/// Whether the target drops' size follows the depth of the point they fall to.
enum TargetPerspective {
    /// Perspective off: every drop keeps its size.
    case flat
    /// Perspective on, the default of a linked source.
    case perspective
}

/// The regular test wallpaper `WSS-Slime-Target-v1` for the target puddle tests: reduced to its
/// puddle and its first drop source (the direct drop source), so that the single source cases
/// stay as they are, and planned through the product planner.
enum WSSSlimeTargetFixtures {
    static let name = "WSS-Slime-Target-v1"

    static func root(_ name: String = Self.name) -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Test-Wallpaper/" + name)
    }

    /// The wallpaper as stored, with both sources.
    static func loadWhole() throws -> (model: WSSSceneDocumentV1, folder: URL) {
        let folder = root()
        let model = try WSSSceneDocumentV1.load(
            entry: folder.appendingPathComponent("scene.wss.json"), root: folder)
        return (model, folder)
    }

    /// Puddle and first source only. With `budget` the source of the budget case: a short
    /// interval and slowly falling drops, so that the fall budget of one source cannot
    /// reach the front of the puddle without lengthening the interval.
    static func load(budget: Bool = false) throws -> (
        model: WSSSceneDocumentV1, scene: WSSScene, folder: URL
    ) {
        var (model, folder) = try loadWhole()
        var seen = false
        model.layers = model.layers.filter {
            guard case .slime = $0.content else { return true }
            defer { seen = true }
            return !seen
        }
        if budget {
            for index in model.layers.indices {
                guard case .slime(var layer) = model.layers[index].content else { continue }
                layer.configuration.distance = 560
                layer.configuration.dropInterval = 0.45
                layer.configuration.intervalVariation = 0
                layer.transform.size = [32, 16]
                model.layers[index].content = .slime(layer)
            }
        }
        return (model, try model.scene(), folder)
    }

    /// Plans the scene with the perspective of every linked source set, and returns the
    /// reports of the planned sources in layer order.
    static func plan(
        scene: WSSScene, surfaces: [Int: WSSSlimePuddlePrepared], _ mode: TargetPerspective
    ) throws -> (scene: WSSScene, reports: [WSSSlimeTargetReport]) {
        var scene = scene
        for case (let index, .slime(var layer)) in scene.layers.enumerated()
        where layer.configuration.targetPuddle != nil {
            layer.configuration.targetPerspective = mode == .perspective
            scene.layers[index] = .slime(layer)
        }
        let (planned, states) = try WSSSlimeTargetPlanner.plan(scene: scene, surfaces: surfaces)
        return (planned, states.keys.sorted().compactMap { states[$0]?.report })
    }
}
