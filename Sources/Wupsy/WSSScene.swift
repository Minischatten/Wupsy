import Foundation
import simd

struct WSSAssetID: Hashable, Sendable {
    let value: String
}
struct WSSImageTransform {
    let localSize: SIMD2<Float>
    var center: SIMD2<Float>
    var axisX: SIMD2<Float>
    var axisY: SIMD2<Float>

    init(
        center: SIMD2<Float>, size: SIMD2<Float>, scale: SIMD2<Float> = SIMD2(repeating: 1),
        rotation: Float = 0
    ) {
        localSize = size
        self.center = center
        axisX = SIMD2(cos(rotation), sin(rotation)) * size.x * scale.x
        axisY = SIMD2(-sin(rotation), cos(rotation)) * size.y * scale.y
    }
    func point(_ local: SIMD2<Float>) -> SIMD2<Float> { center + axisX * local.x + axisY * local.y }
}
struct WSSImageLayer {
    enum Composition { case replace, sourceOver }
    var asset: WSSAssetID
    var transform: WSSImageTransform
    var opacity: Float = 1
    var visible = true
    var composition: Composition = .sourceOver
    var effects: [WSSImageEffect] = []
    var depthID: UUID?
    var animation: WSSImageRotation?

    var rotates: Bool { visible && opacity > 0 && animation != nil }
}
enum WSSSceneLayer {
    case image(WSSImageLayer)
    case rain(WSSRainLayer)
    case trail(WSSTrailLayer)
    case storm(WSSStormLayer)
    case starfield(WSSStarfieldLayer)
    case slime(WSSSlimeLayer)
    case slimePuddle(WSSSlimePuddleLayer)
    case fog(WSSFogLayer)
    case musicNotes(WSSMusicNotesLayer)
    case text(WSSTextLayer)
    case particles(WSSParticlesLayer)
    case bubbles(WSSBubblesLayer)
    var visible: Bool {
        switch self {
        case .image(let l): return l.visible
        case .rain(let l): return l.visible
        case .trail(let l): return l.visible
        case .storm(let l): return l.visible
        case .starfield(let l): return l.visible
        case .slime(let l): return l.visible
        case .slimePuddle(let l): return l.visible
        case .fog(let l): return l.visible
        case .musicNotes(let l): return l.visible
        case .text(let l): return l.visible
        case .particles(let l): return l.visible
        case .bubbles(let l): return l.visible
        }
    }
}
struct WSSScene {
    var width: Int
    var height: Int
    var background: SIMD3<Float> = .zero
    var layers: [WSSSceneLayer]
    var imageLayers: [WSSImageLayer] {
        layers.compactMap {
            if case .image(let l) = $0 { return l }
            return nil
        }
    }
    init(width: Int, height: Int, background: SIMD3<Float> = .zero, layers: [WSSSceneLayer]) {
        self.width = width
        self.height = height
        self.background = background
        self.layers = layers
    }
    init(width: Int, height: Int, background: SIMD3<Float> = .zero, layers: [WSSImageLayer]) {
        self.init(
            width: width, height: height, background: background,
            layers: layers.map(WSSSceneLayer.image))
    }

    /// A surface flow layer that is drawn around an image.
    var hasSlimeDepth: Bool {
        WSSMusicNotesDepth.plan(for: self).values.joined().contains {
            if case .slime = layers[$0] { return true }
            return false
        }
    }

    var hasSlimeSurfaceFlow: Bool {
        layers.contains {
            if case .slime(let layer) = $0 { return layer.flows }
            return false
        }
    }

    var isAnimated: Bool { requiresAnimation(fogIsEmpty: { _ in false }) }

    func requiresAnimation(fogIsEmpty: (WSSFogLayer) -> Bool) -> Bool {
        layers.contains {
            switch $0 {
            case .image(let l):
                return l.visible
                    && (l.rotates
                        || l.effects.contains {
                            switch $0 {
                            case .clouds: return true
                            case .flow(let e): return e.speed > 0 && e.strength > 0
                            case .ripple(let e):
                                return e.amplitude > 0 && (e.travelSpeed > 0 || e.evolutionRate > 0)
                            }
                        })
            case .trail(let l): return l.visible
            case .starfield(let l): return l.visible && l.starfield.isAnimated
            case .slime(let l): return l.isAnimated
            // Without impacts a puddle rests.
            case .slimePuddle: return false
            case .fog(let l): return l.visible && l.fog.isAnimated && !fogIsEmpty(l)
            case .musicNotes(let l): return l.isAnimated
            case .text(let l): return l.isAnimated
            case .particles(let l): return l.isAnimated
            case .bubbles(let l): return l.isAnimated
            case .storm(let l): return l.isAnimated
            case .rain(let l):
                return l.visible && l.rain.speed > 0 && l.rain.density > 0 && l.rain.opacity.max > 0
            }
        }
    }

    /// Diagnostic shader label of a scene without storm, flow, rain, ripple or fog
    /// resources. Names only what is visible; it selects no renderer.
    func remainingDiagnosticLabel(isAnimated: Bool) -> String {
        let hasClouds = imageLayers.contains {
            $0.visible
                && $0.effects.contains {
                    if case .clouds = $0 { return true }
                    return false
                }
        }
        if hasClouds { return "WSS clouds v1" }
        var slime = false
        var otherEffects = false
        for layer in layers where layer.visible {
            switch layer {
            case .image: break
            case .slime, .slimePuddle: slime = true
            default: otherEffects = true
            }
        }
        if slime && !otherEffects { return "WSS slime v1" }
        return isAnimated ? "WSS effects v1" : "WSS static images"
    }

    func validate(allowEmpty: Bool = false) throws {
        guard (1...8192).contains(width), (1...8192).contains(height),
            width * height <= 32 * 1024 * 1024,
            ((allowEmpty ? 0 : 1)...128).contains(layers.count), (0...1).contains(background.x),
            (0...1).contains(background.y), (0...1).contains(background.z)
        else { throw WSSSceneError.invalid("canvas, background or layer count") }
        let depthIDs = imageLayers.compactMap(\.depthID)
        guard Set(depthIDs).count == depthIDs.count else {
            throw WSSSceneError.invalid("duplicate depth target ID")
        }
        var puddleIDs: [UUID] = []
        for case .slimePuddle(let puddle) in layers {
            if let id = puddle.id { puddleIDs.append(id) }
        }
        guard Set(puddleIDs).count == puddleIDs.count else {
            throw WSSSceneError.invalid("duplicate puddle ID")
        }
        var effectPasses = 0
        for layer in imageLayers {
            effectPasses += try WSSImageEffectPlan.validateBudget(layer.effects)
            guard effectPasses <= WSSImageEffectPlan.maximumPassesPerScene else {
                throw WSSSceneError.invalid("scene effect pass budget exceeded (256)")
            }
        }
        var starCount = 0
        var starLayers = 0
        for node in layers {
            if case .starfield(let layer) = node {
                try layer.validate()
                starLayers += 1
                starCount += layer.starfield.count
            }
        }
        guard starLayers <= WSSStarfieldPopulation.maximumLayers,
            starCount <= WSSStarfieldPopulation.maximumPerScene
        else { throw WSSSceneError.invalid("starfield scene budget") }
        var stormCount = 0
        var stormSegments = 0
        for node in layers {
            if case .storm(let layer) = node {
                try layer.validate()
                stormCount += 1
                stormSegments += layer.storm.segmentCount
            }
        }
        guard stormCount <= WSSStormGeometry.maximumLayers,
            stormSegments <= WSSStormGeometry.maximumSegmentsPerScene
        else { throw WSSSceneError.invalid("storm scene budget") }
        var noteLayers = 0
        var noteCount = 0
        for case .musicNotes(let layer) in layers {
            noteLayers += 1
            guard noteLayers <= WSSMusicNotesLayer.maximumLayers else {
                throw WSSSceneError.invalid("musicNotes scene budget")
            }
            try layer.validate()
            noteCount += max(layer.notes.count, layer.singleSymbol == nil ? 0 : 1)
            guard noteCount <= WSSMusicNotesLayer.maximumPerScene else {
                throw WSSSceneError.invalid("musicNotes scene budget")
            }
        }
        var textLayers = 0
        var characters = 0
        for case .text(let layer) in layers {
            textLayers += 1
            try layer.validate()
            characters += layer.drawnCharacters
            guard textLayers <= WSSTextLayer.maximumLayers,
                characters <= WSSTextLayer.maximumDrawnCharacters
            else { throw WSSSceneError.invalid("text scene budget") }
        }
        var particleLayers = 0
        var particles = 0
        var particleArea = 0.0
        for case .particles(let layer) in layers {
            try layer.validate()
            particleLayers += 1
            particles += layer.count
            particleArea += layer.maximumQuadArea
            guard particleLayers <= WSSParticlesLayer.maximumLayers,
                particles <= WSSParticlesLayer.maximumPerScene,
                particleArea <= WSSParticlesLayer.maximumQuadAreaPerScene
            else { throw WSSSceneError.invalid("particles scene budget") }
        }
        var bubbleLayers = 0
        var bubbleSlots = 0
        for case .bubbles(let layer) in layers {
            bubbleLayers += 1
            try layer.validate()
            bubbleSlots += layer.bubbles.slots
            guard bubbleLayers <= WSSBubblesLayer.maximumLayers,
                bubbleSlots <= WSSBubblesLayer.maximumSlotsPerScene
            else { throw WSSSceneError.invalid("bubbles scene budget") }
            if let asset = layer.bubbles.refractionImage,
                layer.bubbles.refraction == .image,
                !imageLayers.contains(where: { $0.asset.value == asset })
            {
                throw WSSSceneError.invalid("bubbles refraction image")
            }
        }
        var puddleCount = 0
        for case .slimePuddle(let layer) in layers {
            puddleCount += 1
            guard puddleCount <= WSSSlimePuddleLayer.maximumLayers else {
                throw WSSSlimePuddleError.sceneCapacity
            }
            try layer.validate()
        }
        var slimeCount = 0
        var slimeFallingCapacity = 0
        var slimeFlowCapacity = 0
        for case .slime(let layer) in layers {
            slimeCount += 1
            guard slimeCount <= WSSSlimeLayer.maximumLayers else {
                throw WSSSceneError.invalid("slime scene budget")
            }
            try layer.configuration.validate()
            let transform = try layer.nativeTransform()
            try layer.validateFlowGeometry()
            slimeFlowCapacity += try layer.flowCapacity()
            guard slimeFlowCapacity <= WSSSlimeFlow.maximumPerScene else {
                throw WSSSlimeTimingError.flowSceneCapacity
            }
            slimeFallingCapacity += try layer.fallingCapacity(transform: transform)
            guard slimeFallingCapacity <= WSSSlimeLayer.maxFallingPerScene else {
                throw WSSSlimeTimingError.sceneCapacity
            }
        }
        var trailBudget = 0.0
        var rainCount = 0
        for node in layers {
            if case .fog(let layer) = node {
                try layer.fog.validate()
                continue
            }
            if case .trail(let trail) = node {
                try trail.configuration.validate()
                trailBudget += trail.configuration.lifetime * trail.configuration.emissionRate
                guard trailBudget <= 4096 else { throw WSSSceneError.invalid("total trail budget") }
                continue
            }
            if case .rain(let rain) = node {
                rainCount += try WSSRainPopulation(rain).instances.count
                guard rainCount <= WSSRainPopulation.budget else {
                    throw WSSSceneError.invalid("total rain instance budget exceeded (8192)")
                }
                continue
            }
            guard case .image(let layer) = node else { continue }
            for effect in layer.effects {
                switch effect {
                case .clouds(let clouds): try clouds.validate()
                case .flow(let flow): try flow.validate()
                case .ripple(let ripple): try ripple.validate()
                }
            }
            try layer.animation?.validate()
            let t = layer.transform
            guard t.localSize.x.isFinite, t.localSize.y.isFinite, t.localSize.x > 0,
                t.localSize.y > 0,
                t.localSize.x <= 8192, t.localSize.y <= 8192, !layer.asset.value.isEmpty,
                (0...1).contains(layer.opacity),
                [t.center.x, t.center.y, t.axisX.x, t.axisX.y, t.axisY.x, t.axisY.y].allSatisfy({
                    $0.isFinite && abs($0) <= 1_000_000
                }),
                simd_length(t.axisX) > 0, simd_length(t.axisY) > 0
            else { throw WSSSceneError.invalid("image layer") }
        }
    }
}

enum WSSSceneError: LocalizedError, Equatable {
    case unsupported(String)
    case invalid(String)
    case decodedImageBudget
    case metalUnavailable
    case preparationFailed(String)
    var errorDescription: String? {
        switch self {
        case .unsupported(let detail):
            return "WSS scenes do not support: \(detail). No effects or layers were omitted."
        case .invalid(let detail): return "Invalid WSS scene: \(detail)"
        case .decodedImageBudget: return "Invalid WSS scene: decoded image budget"
        case .metalUnavailable: return "Metal unavailable"
        case .preparationFailed(let detail): return "WSS resource preparation failed: \(detail)"
        }
    }
}

// Asset IDs are independent of paths and formats. Native scenes can provide their own source.
protocol WSSImageAssetSource {
    func image(for id: WSSAssetID) throws -> WSSImageAsset
    func mask(for id: WSSAssetID) throws -> WSSMaskAsset
    func flowMap(for id: WSSAssetID) throws -> WSSFlowMapAsset
    func vectorField(for id: WSSAssetID) throws -> WSSVectorFieldAsset
    func flowRegion(for id: WSSAssetID) throws -> WSSFlowRegion
}
struct WSSImageAsset {
    enum Payload {
        case rgba8(Data)
        case encoded(Data)
    }
    enum Filter { case linear, nearest }
    enum Edge { case clamp, repeatImage }
    var width: Int
    var height: Int
    var payload: Payload  // RGBA8 input is straight alpha; encoded input is a single image.
    var uvScale = SIMD2<Float>(repeating: 1)
    var filter: Filter = .linear
    var edge: Edge = .clamp
    var mipmapped = false
}

struct WSSMaskAsset {
    var width: Int
    var height: Int
    var pixels: Data
    var uvScale = SIMD2<Float>(repeating: 1)
}
extension WSSImageAssetSource {
    func flowRegion(for id: WSSAssetID) throws -> WSSFlowRegion {
        throw WSSSceneError.unsupported("explicit flow region provider required")
    }
    // Existing providers keep their Flow-v1 entry point; future consumers share this one.
    func vectorField(for id: WSSAssetID) throws -> WSSVectorFieldAsset {
        try flowMap(for: id)
    }

    func flowMap(for id: WSSAssetID) throws -> WSSFlowMapAsset {
        throw WSSSceneError.unsupported("flow map requires an explicit data asset provider")
    }

    func mask(for id: WSSAssetID) throws -> WSSMaskAsset {
        let a = try image(for: id)
        if case .encoded(let bytes) = a.payload {
            return try WSSMaskAsset.decode(
                bytes, width: a.width, height: a.height, uvScale: a.uvScale)
        }
        guard case .rgba8(let bytes) = a.payload, a.width > 0, a.height > 0,
            a.width <= 8192, a.height <= 8192, bytes.count == a.width * a.height * 4
        else { throw WSSSceneError.unsupported("mask requires unmodified scalar/RGBA pixels") }
        return WSSMaskAsset(
            width: a.width, height: a.height,
            pixels: Data(stride(from: 0, to: bytes.count, by: 4).map { bytes[$0] }),
            uvScale: a.uvScale)
    }
}
