import Foundation
import Metal

enum WSSStaticComposition {
    static func model(_ model: WSSSceneDocumentV1) -> WSSSceneDocumentV1 {
        var result = model
        result.layers = model.layers.compactMap { layer in
            // Music Notes rest where playback starts: without travel, hover or turning.
            if case .musicNotes(var notes) = layer.content {
                notes.notes.speed = 0
                notes.notes.hover = false
                notes.notes.rotation = false
                notes.freeSymbol?.rotationMode = WSSMusicNotesLayer.SingleRotationMode.none
                notes.anchoredSymbol?.rotationMode = WSSMusicNotesLayer.SingleRotationMode.none
                return .init(content: .musicNotes(notes))
            }
            if case .text(var text) = layer.content {
                text.motion.speed = 0
                text.motion.hover = nil
                text.motion.rocking = nil
                text.motion.spin = nil
                var node = layer
                node.content = .text(text)
                return node
            }
            // Stars and the Milky Way rest at their seeded places, in full brightness and
            // without shooting stars.
            if case .starfield(var stars) = layer.content {
                let still = WSSStarfieldConfiguration()
                stars.starfield.twinkleEnabled = false
                stars.starfield.twinkleIntensity = still.twinkleIntensity
                stars.starfield.twinkleSpeed = still.twinkleSpeed
                stars.starfield.driftX = 0
                stars.starfield.driftY = 0
                stars.starfield.shootingStars = still.shootingStars
                var node = layer
                node.content = .starfield(stars)
                return node
            }
            // A puddle rests anyway.
            if case .slimePuddle = layer.content { return layer }
            if case .slime(var slime) = layer.content {
                slime.configuration.speed = 0
                // Surface flow shows its resting segment as the example pose.
                if slime.flows {
                    slime.configuration.flowSpeed = 0
                    slime.showsExamplePoses = true
                }
                var node = layer
                node.content = .slime(slime)
                return node
            }
            if case .bubbles(var bubbles) = layer.content {
                bubbles.showsStill = true
                // Only a mask that bubbles are born from is read.
                if bubbles.neededMask == nil { bubbles.mask = nil }
                var node = layer
                node.content = .bubbles(bubbles)
                return node
            }
            // Particles already have a seeded population at time zero. Use the
            // playback layer unchanged so placement, appearance and blend match.
            if case .particles = layer.content { return layer }
            guard case .image(var image) = layer.content else { return nil }
            image.effects = []
            image.animation = nil
            var node = layer
            node.content = .image(image)
            return node
        }
        return result
    }
    static func scene(_ model: WSSSceneDocumentV1) throws -> WSSScene {
        WSSScene(
            width: model.canvas.width, height: model.canvas.height,
            background: SIMD3(model.background[0], model.background[1], model.background[2]),
            layers: try model.layers.map { try $0.makeNative() })
    }
}
actor WSSStaticCanvasPreparation {
    func prepare(
        _ model: WSSSceneDocumentV1, handle: WSSProjectHandle,
        catalog: [String: WSSContentFingerprint],
        sessionAssets: [String: WSSImageGeneration] = [:]
    ) throws -> WSSStaticResources {
        try Task.checkCancellation()
        let capture = WSSProjectReadCapture()
        var assets = try model.assetSource(root: handle.root)
        assets.sessionAssets = sessionAssets
        assets.didRead = { try capture.record($0, $1) }
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw WSSSceneError.metalUnavailable
        }
        let resources = try WSSStaticResources(
            scene: WSSStaticComposition.scene(model), assets: assets, device: device,
            staticCanvas: true)
        guard capture.assets == catalog.filter({ model.referencedPaths.contains($0.key) }),
            model.referencedPaths.isSubset(of: Set(catalog.keys))
        else { throw WSSSaveError.externalConflict }
        try Task.checkCancellation()
        return resources
    }
}
