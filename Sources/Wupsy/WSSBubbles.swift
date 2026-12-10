import Foundation
import simd

/// Original native procedural air and soap bubble layer. No textures, imported assets,
/// simulation state or history: every bubble is a pure function of the configuration, the seed
/// and the scene time ([contract](docs/effects/BUBBLES.md)).
struct WSSBubblesLayer: Equatable {
    static let maximumLayers = 8
    /// Provisional hard limit of all slots of a scene, see the contract.
    static let maximumSlotsPerScene = 512

    var visible: Bool
    var bubbles: WSSBubblesConfiguration
    /// The painted birth places of the source `mask`. Kept while another source is chosen.
    var mask: WSSNativeImageDefinition?
    /// Set only by the static editor canvas: draw the resting picture instead of a moment of
    /// the animation. Never stored.
    var showsStill = false
    /// Set only by the editor's Live Preview, see `WSSBubblesRestart`. Never stored.
    var restart: WSSBubblesRestart?

    init(
        visible: Bool = true, bubbles: WSSBubblesConfiguration = .init(),
        mask: WSSNativeImageDefinition? = nil
    ) {
        self.visible = visible
        self.bubbles = bubbles
        self.mask = mask
    }

    var isAnimated: Bool { visible && bubbles.isEffective }

    func validate() throws {
        try bubbles.validate()
        if let mask {
            let limit = WSSBubblesMaskDistribution.resolution
            guard mask.encoding == "image", mask.filter == "linear", mask.edge == "clamp",
                !mask.mipmapped, mask.uvScale == [1, 1], mask.width <= limit, mask.height <= limit
            else { throw WSSSceneError.invalid("bubbles mask") }
        }
    }
}

enum WSSBubblesSource: String, CaseIterable, Codable {
    case scene, region, line, point, mask
}

/// How a bubble ends: leaving the scene, fading out or one of four bursts.
enum WSSBubblesEnd: String, CaseIterable, Codable {
    case leave, fade, widen, tear, tearDroplets, ring
    var pops: Bool { self != .leave && self != .fade }
    /// The burst variant of the shader: 0 widen, 1 tear, 2 tear with droplets, 3 ring.
    var shaderVariant: Float {
        switch self {
        case .leave, .fade, .widen: return 0
        case .tear: return 1
        case .tearDroplets: return 2
        case .ring: return 3
        }
    }
}

enum WSSBubblesFilm: String, CaseIterable, Codable {
    case off, palette, interference
    var shaderValue: Float {
        switch self {
        case .off: return 0
        case .palette: return 1
        case .interference: return 2
        }
    }
}

enum WSSBubblesRefraction: String, CaseIterable, Codable {
    /// No refraction of what lies behind.
    case none
    /// The picture of one image layer, looked up directly: no copy, no extra pass.
    case image
    /// The whole scene below the layer, through the copy that Slime refraction uses.
    case scene
}

enum WSSBubblesLens: String, CaseIterable, Codable {
    case shrinking, magnifying
    var sign: Double { self == .shrinking ? 1 : -1 }
}

struct WSSBubblesConfiguration: Codable, Equatable {
    /// The type the user chose as the starting point of the look. It is stored and shown in
    /// the inspector only; rendering never reads it.
    var type = MaterialPreset.decorative

    // Material
    var opacity = 1.0
    var bodyOpacity = 0.05
    var rimStrength = 0.55
    var rimPower = 2.2
    var glow = 0.3
    var red = 0.75
    var green = 0.9
    var blue = 1.0
    var tintAmount = 0.5
    var spatial = 1.0
    var keyLight = 0.9
    var fillLight = 0.45
    var highlightSize = 1.0
    var counterLight = 0.3
    var darkRing = 0.0
    var darkRingWidth = 0.14
    var wobble = 0.04
    var flatten = 0.0
    var wobbleFrequency = 0.9
    var film = WSSBubblesFilm.off
    var filmGain = 1.4
    var filmThickness = 1.0
    var filmSpeed = 1.0
    var filmGradient = 0.5
    // Refraction
    var refraction = WSSBubblesRefraction.none
    var refractionStrength = 0.6
    var lens = WSSBubblesLens.shrinking
    /// The asset of the image layer that mode `image` looks through.
    var refractionImage: String?
    // Source
    var source = WSSBubblesSource.scene
    var regionX = 560.0
    var regionY = 300.0
    var regionWidth = 800.0
    var regionHeight = 480.0
    var sourceX = 960.0
    var sourceY = 80.0
    var lineLength = 400.0
    var lineAngle = 0.0
    var spread = 12.0
    // Emission
    var slots = 40
    var life = 14.0
    var lifeSpread = 0.3
    var regularity = 0.0
    var emptyStart = false
    var seed: UInt32 = 1
    // Motion
    var direction = 0.0
    var directionSpread = 6.0
    var speed = 60.0
    var speedSpread = 0.3
    var buoyancy = 0.0
    var swayAmplitude = 14.0
    var swayFrequency = 0.25
    var turnAmplitude = 10.0
    var turnFrequency = 0.07
    var growth = 0.3
    var sizeMin = 14.0
    var sizeMax = 70.0
    var sizeSkew = 1.7
    var depthEffect = 0.5
    // End
    var end = WSSBubblesEnd.fade
    var popShare = 1.0
    var popDuration = 0.25
    var fadeFraction = 0.2
    var dropletCount = 8

    init() {}

    /// A numeric field of the document with its permitted range.
    struct Field {
        let name: String
        let keyPath: WritableKeyPath<WSSBubblesConfiguration, Double>
        let range: ClosedRange<Double>
    }

    static let fields: [Field] = [
        Field(name: "opacity", keyPath: \.opacity, range: 0...1),
        Field(name: "bodyOpacity", keyPath: \.bodyOpacity, range: 0...0.6),
        Field(name: "rimStrength", keyPath: \.rimStrength, range: 0...1.5),
        Field(name: "rimPower", keyPath: \.rimPower, range: 0.5...8),
        Field(name: "glow", keyPath: \.glow, range: 0...1),
        Field(name: "red", keyPath: \.red, range: 0...1),
        Field(name: "green", keyPath: \.green, range: 0...1),
        Field(name: "blue", keyPath: \.blue, range: 0...1),
        Field(name: "tintAmount", keyPath: \.tintAmount, range: 0...1),
        Field(name: "spatial", keyPath: \.spatial, range: 0.5...1.5),
        Field(name: "keyLight", keyPath: \.keyLight, range: 0...1.5),
        Field(name: "fillLight", keyPath: \.fillLight, range: 0...1.5),
        Field(name: "highlightSize", keyPath: \.highlightSize, range: 0.3...3),
        Field(name: "counterLight", keyPath: \.counterLight, range: 0...1.5),
        Field(name: "darkRing", keyPath: \.darkRing, range: 0...1),
        Field(name: "darkRingWidth", keyPath: \.darkRingWidth, range: 0.03...0.4),
        Field(name: "wobble", keyPath: \.wobble, range: 0...0.25),
        Field(name: "flatten", keyPath: \.flatten, range: 0...0.3),
        Field(name: "wobbleFrequency", keyPath: \.wobbleFrequency, range: 0.1...4),
        Field(name: "filmGain", keyPath: \.filmGain, range: 0...12),
        Field(name: "filmThickness", keyPath: \.filmThickness, range: 0.1...3),
        Field(name: "filmSpeed", keyPath: \.filmSpeed, range: 0...5),
        Field(name: "filmGradient", keyPath: \.filmGradient, range: 0...2),
        Field(name: "refractionStrength", keyPath: \.refractionStrength, range: 0...1.5),
        Field(name: "regionX", keyPath: \.regionX, range: -100_000...100_000),
        Field(name: "regionY", keyPath: \.regionY, range: -100_000...100_000),
        Field(name: "regionWidth", keyPath: \.regionWidth, range: 1...100_000),
        Field(name: "regionHeight", keyPath: \.regionHeight, range: 1...100_000),
        Field(name: "sourceX", keyPath: \.sourceX, range: -100_000...100_000),
        Field(name: "sourceY", keyPath: \.sourceY, range: -100_000...100_000),
        Field(name: "lineLength", keyPath: \.lineLength, range: 0...100_000),
        Field(name: "lineAngle", keyPath: \.lineAngle, range: -90...90),
        Field(name: "spread", keyPath: \.spread, range: 0...1000),
        Field(name: "life", keyPath: \.life, range: 1...60),
        Field(name: "lifeSpread", keyPath: \.lifeSpread, range: 0...0.9),
        Field(name: "regularity", keyPath: \.regularity, range: 0...1),
        Field(name: "direction", keyPath: \.direction, range: 0...360),
        Field(name: "directionSpread", keyPath: \.directionSpread, range: 0...180),
        Field(name: "speed", keyPath: \.speed, range: 0...300),
        Field(name: "speedSpread", keyPath: \.speedSpread, range: 0...1),
        Field(name: "buoyancy", keyPath: \.buoyancy, range: -40...80),
        Field(name: "swayAmplitude", keyPath: \.swayAmplitude, range: 0...120),
        Field(name: "swayFrequency", keyPath: \.swayFrequency, range: 0.02...1.5),
        Field(name: "turnAmplitude", keyPath: \.turnAmplitude, range: 0...150),
        Field(name: "turnFrequency", keyPath: \.turnFrequency, range: 0.01...0.6),
        Field(name: "growth", keyPath: \.growth, range: 0...2),
        Field(name: "sizeMin", keyPath: \.sizeMin, range: 3...300),
        Field(name: "sizeMax", keyPath: \.sizeMax, range: 3...400),
        Field(name: "sizeSkew", keyPath: \.sizeSkew, range: 0.5...4),
        Field(name: "depthEffect", keyPath: \.depthEffect, range: 0...1),
        Field(name: "popShare", keyPath: \.popShare, range: 0...1),
        Field(name: "popDuration", keyPath: \.popDuration, range: 0.05...1.5),
        Field(name: "fadeFraction", keyPath: \.fadeFraction, range: 0.05...1),
    ]

    static let slotRange = 1...WSSBubblesLayer.maximumSlotsPerScene
    static let dropletRange = 2...12

    enum Names {
        static let type = "type"
        static let film = "film"
        static let refraction = "refraction"
        static let lens = "lens"
        static let refractionImage = "refractionImage"
        static let source = "source"
        static let slots = "slots"
        static let emptyStart = "emptyStart"
        static let seed = "seed"
        static let end = "end"
        static let dropletCount = "dropletCount"
    }

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ name: String) { stringValue = name }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    static var allNames: [String] {
        fields.map(\.name) + [
            Names.film, Names.refraction, Names.lens, Names.refractionImage, Names.source,
            Names.slots, Names.emptyStart, Names.seed, Names.end, Names.dropletCount, Names.type,
        ]
    }

    init(from decoder: Decoder) throws {
        try decoder.fields(Self.allNames)
        let c = try decoder.container(keyedBy: Key.self)
        for field in Self.fields {
            self[keyPath: field.keyPath] = try c.decode(Double.self, forKey: Key(field.name))
        }
        film = try c.decode(WSSBubblesFilm.self, forKey: Key(Names.film))
        refraction = try c.decode(WSSBubblesRefraction.self, forKey: Key(Names.refraction))
        lens = try c.decode(WSSBubblesLens.self, forKey: Key(Names.lens))
        // Absent when no image is chosen; an explicit null is invalid like everywhere else.
        if c.contains(Key(Names.refractionImage)) {
            refractionImage = try c.decode(String.self, forKey: Key(Names.refractionImage))
        }
        source = try c.decode(WSSBubblesSource.self, forKey: Key(Names.source))
        slots = try c.decode(Int.self, forKey: Key(Names.slots))
        emptyStart = try c.decode(Bool.self, forKey: Key(Names.emptyStart))
        seed = try c.decode(UInt32.self, forKey: Key(Names.seed))
        end = try c.decode(WSSBubblesEnd.self, forKey: Key(Names.end))
        dropletCount = try c.decode(Int.self, forKey: Key(Names.dropletCount))
        // Optional: files written before the type was stored get it once from their
        // material values. No preset is applied. An unknown value or null is invalid.
        if c.contains(Key(Names.type)) {
            type = try c.decode(MaterialPreset.self, forKey: Key(Names.type))
        } else {
            type = nearestPreset
        }
        try validate()
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(type, forKey: Key(Names.type))
        for field in Self.fields {
            try c.encode(self[keyPath: field.keyPath], forKey: Key(field.name))
        }
        try c.encode(film, forKey: Key(Names.film))
        try c.encode(refraction, forKey: Key(Names.refraction))
        try c.encode(lens, forKey: Key(Names.lens))
        try c.encodeIfPresent(refractionImage, forKey: Key(Names.refractionImage))
        try c.encode(source, forKey: Key(Names.source))
        try c.encode(slots, forKey: Key(Names.slots))
        try c.encode(emptyStart, forKey: Key(Names.emptyStart))
        try c.encode(seed, forKey: Key(Names.seed))
        try c.encode(end, forKey: Key(Names.end))
        try c.encode(dropletCount, forKey: Key(Names.dropletCount))
    }

    func validate() throws {
        guard Self.fields.allSatisfy({ $0.range.contains(self[keyPath: $0.keyPath]) }),
            Self.slotRange.contains(slots), Self.dropletRange.contains(dropletCount),
            sizeMin <= sizeMax
        else { throw WSSSceneError.invalid("bubbles parameters") }
        if let refractionImage {
            // The same path rule as every other asset reference.
            do { try WSSNativeAssets.validatePath(refractionImage) } catch {
                throw WSSSceneError.invalid("bubbles refraction image")
            }
        }
    }

    /// Whether the layer can show anything at all.
    var isEffective: Bool { opacity > 0 && slots > 0 }

    /// Whether bursts draw droplets.
    var hasDroplets: Bool { end == .tearDroplets }

    /// Whether the layer asks for the scene refraction: the scene texture and its copy.
    var refractsScene: Bool { refraction == .scene && refractionStrength > 0 && isEffective }

    // MARK: Material presets

    enum MaterialPreset: String, CaseIterable, Codable {
        case decorative, airBubble, soap
    }

    /// Starting points for material, refraction strength and dark ring. Everything else
    /// (source, motion, emission, end) stays as it is.
    mutating func apply(_ preset: MaterialPreset) {
        var d = Self()
        d.type = preset
        d.source = source
        d.regionX = regionX
        d.regionY = regionY
        d.regionWidth = regionWidth
        d.regionHeight = regionHeight
        d.sourceX = sourceX
        d.sourceY = sourceY
        d.lineLength = lineLength
        d.lineAngle = lineAngle
        d.spread = spread
        d.slots = slots
        d.life = life
        d.lifeSpread = lifeSpread
        d.regularity = regularity
        d.emptyStart = emptyStart
        d.seed = seed
        d.direction = direction
        d.directionSpread = directionSpread
        d.speed = speed
        d.speedSpread = speedSpread
        d.buoyancy = buoyancy
        d.swayAmplitude = swayAmplitude
        d.swayFrequency = swayFrequency
        d.turnAmplitude = turnAmplitude
        d.turnFrequency = turnFrequency
        d.growth = growth
        d.sizeMin = sizeMin
        d.sizeMax = sizeMax
        d.sizeSkew = sizeSkew
        d.depthEffect = depthEffect
        d.end = end
        d.popShare = popShare
        d.popDuration = popDuration
        d.fadeFraction = fadeFraction
        d.dropletCount = dropletCount
        d.opacity = opacity
        d.refraction = refraction
        d.refractionImage = refractionImage
        switch preset {
        case .decorative: break
        case .airBubble:
            d.bodyOpacity = 0.06
            d.rimStrength = 0.5
            d.rimPower = 3.0
            d.glow = 0.05
            d.red = 0.7
            d.green = 0.9
            d.blue = 1.0
            d.tintAmount = 0.3
            d.keyLight = 1.0
            d.fillLight = 0.3
            d.counterLight = 0.5
            d.darkRing = 0.25
            d.darkRingWidth = 0.14
            d.wobble = 0.06
            d.flatten = 0.1
            d.wobbleFrequency = 1.4
            d.refractionStrength = 0.6
            d.lens = .shrinking
        case .soap:
            d.bodyOpacity = 0.02
            d.rimStrength = 0.25
            d.rimPower = 2.5
            d.glow = 0.08
            d.red = 1
            d.green = 1
            d.blue = 1
            d.tintAmount = 0.1
            d.keyLight = 0.7
            d.fillLight = 0.7
            d.counterLight = 0.3
            d.wobble = 0.05
            d.wobbleFrequency = 0.8
            d.film = .interference
            d.filmGain = 1.4
            d.filmThickness = 1.0
            d.filmSpeed = 1.0
            d.refractionStrength = 0.15
            d.lens = .shrinking
        }
        self = d
    }
}

enum WSSBubblesText {
    /// The name of the layer in the layer list.
    static var title: String { text("title") }

    static func text(_ key: String, language: String? = nil) -> String {
        Localization.string(key: "editor.bubbles." + key, language: language)
    }
}

/// Reasons the editor refuses a bubble action; every one is a message about one attempt.
enum WSSBubblesEditError: LocalizedError, Equatable {
    /// Refraction of a background image needs an image layer in the scene.
    case needsImageLayer
    /// More bubbles than the scene has free; short enough for the place below the count.
    case tooManyBubbles(free: Int)

    var errorDescription: String? { localized() }

    func localized(language: String? = nil) -> String {
        switch self {
        case .needsImageLayer:
            return WSSBubblesText.text("needsImageLayer", language: language)
        case .tooManyBubbles(let free):
            return String(
                format: WSSBubblesText.text("slotsBudget", language: language), free,
                WSSBubblesLayer.maximumSlotsPerScene)
        }
    }
}

extension WSSBubblesConfiguration {
    /// Parameters that a material preset overwrites; everything else stays as it is.
    static let presetParameters: [String] = [
        "bodyOpacity", "rimStrength", "rimPower", "glow", "red", "green", "blue", "tintAmount",
        "spatial", "keyLight", "fillLight", "counterLight", "highlightSize", "darkRing",
        "darkRingWidth", "wobble", "flatten",
        "wobbleFrequency", "film", "filmGain", "filmThickness", "filmSpeed", "filmGradient",
        "refractionStrength", "lens",
    ]
}

extension WSSBubblesConfiguration {
    /// The preset whose material parameters are closest to the stored ones. Used once, to
    /// give a type to a layer from a file that was written without one.
    var nearestPreset: MaterialPreset {
        let names = Set(Self.presetParameters)
        func distance(_ preset: MaterialPreset) -> Double {
            var reference = self
            reference.apply(preset)
            var total = Self.fields.filter { names.contains($0.name) }.reduce(0.0) {
                let span = $1.range.upperBound - $1.range.lowerBound
                return $0 + abs(self[keyPath: $1.keyPath] - reference[keyPath: $1.keyPath]) / span
            }
            if film != reference.film { total += 1 }
            if lens != reference.lens { total += 1 }
            return total
        }
        return MaterialPreset.allCases.min { distance($0) < distance($1) } ?? .decorative
    }
}

extension WSSSceneDocumentV1 {
    /// Brings every bubble layer that refracts an image into line after the image layers
    /// changed: a reference to `old` follows to `new`, or the layer stops refracting when the
    /// asset is gone from the scene. Other layers are untouched.
    func retargetingBubbleImages(from old: String, to new: String?) -> WSSSceneDocumentV1 {
        let stillUsed = layers.contains {
            if case .image(let image) = $0.content { return image.asset == old }
            return false
        }
        guard !stillUsed else { return self }
        var model = self
        for index in model.layers.indices {
            guard case .bubbles(var layer) = model.layers[index].content,
                layer.bubbles.refractionImage == old
            else { continue }
            if let new {
                layer.bubbles.refractionImage = new
            } else if layer.bubbles.refraction == .image {
                layer.bubbles.refraction = .none
            } else {
                continue
            }
            model.layers[index].content = .bubbles(layer)
        }
        return model
    }
}
