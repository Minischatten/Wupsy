import Foundation
import simd

/// Where the contour of a puddle comes from.
enum WSSSlimePuddleShapeMode: String, Codable, CaseIterable {
    case generated, custom
}

/// The Slime Puddle layer: a resting flat body of the Slime material with a
/// generated or a painted contour. Only the mask differs between the two.
struct WSSSlimePuddleLayer: Equatable {
    /// Width and height range in scene pixels.
    static let sizeRange: ClosedRange<Float> = 16...4096
    static let maximumLayers = 8

    var transform: WSSSceneDocumentV1.Transform
    var configuration = WSSSlimePuddleConfiguration()
    var visible = true
    var shape = WSSSlimePuddleShapeMode.generated
    /// The painted material area, stretched over the rectangle; row 0 is its top.
    /// Kept while the generated shape is shown.
    var mask: WSSNativeImageDefinition?
    /// The opening where the slime drains, painted like the material area and
    /// of the same size. Kept while the generated shape is shown.
    var drainMask: WSSNativeImageDefinition?
    var drain = WSSSlimePuddleDrain()
    /// Permanent identity that drop sources refer to as their target (order T3). Set
    /// when a source is first linked to the puddle; independent of name and position.
    var id: UUID? = nil

    /// Longest side of a stored puddle mask. The prepared surface stays at
    /// `WSSSlimePuddleField.maximumSide`; the reserve lets a paint area grow.
    static let maximumMaskSide = 2048

    static func validate(maskWidth width: Int, height: Int) throws {
        guard (1...maximumMaskSide).contains(width), (1...maximumMaskSide).contains(height) else {
            throw WSSSlimePuddleError.maskSize
        }
    }

    /// The shown width and height in scene pixels.
    var size: SIMD2<Float> {
        guard transform.size.count == 2, transform.scale.count == 2 else { return .zero }
        return SIMD2(
            transform.size[0] * transform.scale[0], transform.size[1] * transform.scale[1])
    }

    /// The rectangle with its rotation, validated.
    func nativeTransform() throws -> WSSImageTransform {
        let native = try transform.native()
        let size = self.size
        // Rounding of size times scale must not reject the limits themselves.
        guard Self.sizeRange.lowerBound - 0.001 <= min(size.x, size.y),
            max(size.x, size.y) <= Self.sizeRange.upperBound + 0.001
        else { throw WSSSlimePuddleError.size }
        return native
    }

    func validate() throws {
        _ = try nativeTransform()
        try configuration.validate()
        if let mask {
            // A coverage image read texel by texel, never a sampled picture.
            guard mask.encoding == "image", mask.filter == "linear", mask.edge == "clamp",
                !mask.mipmapped, mask.uvScale == [1, 1]
            else { throw WSSSlimePuddleError.maskContract }
            try Self.validate(maskWidth: mask.width, height: mask.height)
        } else if shape == .custom {
            throw WSSSlimePuddleError.maskMissing
        }
        try drain.validate()
        if let drainMask {
            // The drain is a second mask over the same rectangle: same contract, same size.
            guard let mask, drainMask.encoding == "image", drainMask.filter == "linear",
                drainMask.edge == "clamp", !drainMask.mipmapped, drainMask.uvScale == [1, 1]
            else { throw WSSSlimePuddleError.maskContract }
            try Self.validate(maskWidth: drainMask.width, height: drainMask.height)
            guard drainMask.asset != mask.asset else { throw WSSSlimePuddleError.maskContract }
            guard drainMask.width == mask.width, drainMask.height == mask.height else {
                throw WSSSlimePuddleError.drainMaskSize
            }
        } else if drain != WSSSlimePuddleDrain() {
            // Settings without an opening would be silently ignored.
            throw WSSSlimePuddleError.drainMaskMissing
        }
    }

    /// The drain that shapes the surface: only a painted shape has one.
    var effectiveDrainMask: WSSNativeImageDefinition? { shape == .custom ? drainMask : nil }

    /// Whether the drain moves the surface, as far as the layer can tell. A mask that
    /// reaches no material is found only when the surface is prepared.
    var drainMoves: Bool { visible && effectiveDrainMask != nil && drain.moves }

    /// Everything the prepared surface depends on. Position, rotation and
    /// material are not part of it.
    var surface: WSSSlimePuddleSurfaceKey {
        // A painted contour does not depend on the generator's irregularity.
        let custom = shape == .custom
        return WSSSlimePuddleSurfaceKey(
            size: size, irregularity: custom ? 0 : configuration.irregularity,
            seed: configuration.seed, doming: configuration.doming,
            rimWidth: configuration.rimWidth, undulation: configuration.undulation,
            mask: custom ? mask?.asset : nil,
            drain: effectiveDrainMask.map {
                var value = drain.surface
                value.mask = $0.asset
                return value
            })
    }
}

struct WSSSlimePuddleSurfaceKey: Hashable {
    var size: SIMD2<Float>
    var irregularity: Float
    var seed: UInt32
    var doming: Float
    var rimWidth: Float
    var undulation: Float
    /// The painted mask of a custom shape.
    var mask: String? = nil
    /// The drain of a painted shape, if it has one.
    var drain: WSSSlimePuddleDrainSurface? = nil

    /// Whether only the size differs, so that a prepared surface can stand in,
    /// stretched, while the exact one is prepared.
    func differsOnlyInSize(from other: Self) -> Bool {
        var resized = other
        resized.size = size
        return resized == self
    }
}

/// How a puddle's surface answers an impact.
enum WSSSlimePuddleReaction: String, Codable, CaseIterable {
    case soft, heavy, ringing

    /// Dent depth, rebound rate, dent decay, wave height.
    var dent: SIMD4<Float> {
        switch self {
        case .soft: return SIMD4(9, 9, 0.35, 4)
        case .heavy: return SIMD4(24, 6, 0.8, 2.5)
        case .ringing: return SIMD4(8, 11, 0.4, 7)
        }
    }

    /// Wave speed, wave width, wave decay, contour bulge.
    var wave: SIMD4<Float> {
        switch self {
        case .soft: return SIMD4(90, 22, 0.75, 5)
        case .heavy: return SIMD4(55, 30, 0.8, 7)
        case .ringing: return SIMD4(130, 17, 0.95, 4)
        }
    }
}

struct WSSSlimePuddleConfiguration: Codable, Equatable {
    /// Strength of the generated contour's lobes.
    var irregularity: Float = 0.22
    /// Chooses the contour and the surface undulation.
    var seed: UInt32 = 1
    /// From a flat middle with a rounded rim (0) to a domed surface (1).
    var doming: Float = 0
    /// Width of the rounded rim in scene pixels.
    var rimWidth: Float = 22
    /// Gentle large undulations; 1 is the accepted strength.
    var undulation: Float = 1
    var color = WSSSlimeConfiguration().color
    var reflectionColor = WSSSlimeConfiguration.defaultReflectionColor
    var opacity: Float = 1
    var gloss: Float = 1
    /// Dent, wave and contour bulge where drops arrive. Drops are taken either way.
    var impactReactions = true
    var reaction = WSSSlimePuddleReaction.soft
    /// A factor on the strength that follows from drop size and impact speed.
    var reactionStrength: Float = 1
    /// Flattening of the reaction across the puddle's height; 1 spreads in circles.
    var wavePerspective: Float = 1
    /// Small splashes where drops arrive; they need the impact reactions.
    var splashes = false
    var splashStyle = WSSSlimeSplashStyle.subtle
    /// A factor on height and reach of a splash, and its root on the size.
    var splashStrength: Float = 1
    /// Heavy splashes lower and slower, ringing higher and finer.
    var splashAdapts = true
    /// Optional light refraction, as for the other Slime; off by default.
    var refraction = false
    var refractionStrength = WSSSlimeConfiguration.defaultRefractionStrength
    var refracts: Bool { refraction && refractionStrength > 0 }

    enum Value: String, CaseIterable {
        case irregularity, doming, rimWidth, undulation, opacity, gloss, reactionStrength,
            wavePerspective, splashStrength

        var range: ClosedRange<Float> {
            switch self {
            case .irregularity: return 0...0.4
            case .doming, .opacity: return 0...1
            case .rimWidth: return 4...80
            case .undulation, .gloss: return 0...2
            case .reactionStrength, .splashStrength: return 0.25...2
            case .wavePerspective: return 0.25...1
            }
        }

        var keyPath: WritableKeyPath<WSSSlimePuddleConfiguration, Float> {
            switch self {
            case .irregularity: return \.irregularity
            case .doming: return \.doming
            case .rimWidth: return \.rimWidth
            case .undulation: return \.undulation
            case .opacity: return \.opacity
            case .gloss: return \.gloss
            case .reactionStrength: return \.reactionStrength
            case .wavePerspective: return \.wavePerspective
            case .splashStrength: return \.splashStrength
            }
        }
    }

    private enum Key: String, CodingKey, CaseIterable {
        case irregularity, seed, doming, rimWidth, undulation, color, reflectionColor, opacity,
            gloss, impactReactions, reaction, reactionStrength, wavePerspective, splashes,
            splashStyle, splashStrength, splashAdapts, refraction, refractionStrength
    }

    init() {}

    init(from decoder: Decoder) throws {
        try decoder.fields(Key.allCases.map(\.rawValue))
        let c = try decoder.container(keyedBy: Key.self)
        irregularity = try c.decode(Float.self, forKey: .irregularity)
        seed = try c.decode(UInt32.self, forKey: .seed)
        doming = try c.decode(Float.self, forKey: .doming)
        rimWidth = try c.decode(Float.self, forKey: .rimWidth)
        undulation = try c.decode(Float.self, forKey: .undulation)
        color = try c.decode(WSSFogConfiguration.Color.self, forKey: .color)
        reflectionColor = try c.decode(WSSFogConfiguration.Color.self, forKey: .reflectionColor)
        opacity = try c.decode(Float.self, forKey: .opacity)
        gloss = try c.decode(Float.self, forKey: .gloss)
        // Absent in puddles saved before reactions existed; null is invalid.
        if c.contains(.impactReactions) {
            impactReactions = try c.decode(Bool.self, forKey: .impactReactions)
        }
        if c.contains(.reaction) {
            reaction = try c.decode(WSSSlimePuddleReaction.self, forKey: .reaction)
        }
        if c.contains(.reactionStrength) {
            reactionStrength = try c.decode(Float.self, forKey: .reactionStrength)
        }
        if c.contains(.wavePerspective) {
            wavePerspective = try c.decode(Float.self, forKey: .wavePerspective)
        }
        if c.contains(.splashes) { splashes = try c.decode(Bool.self, forKey: .splashes) }
        if c.contains(.splashStyle) {
            splashStyle = try c.decode(WSSSlimeSplashStyle.self, forKey: .splashStyle)
        }
        if c.contains(.splashStrength) {
            splashStrength = try c.decode(Float.self, forKey: .splashStrength)
        }
        if c.contains(.splashAdapts) {
            splashAdapts = try c.decode(Bool.self, forKey: .splashAdapts)
        }
        if c.contains(.refraction) { refraction = try c.decode(Bool.self, forKey: .refraction) }
        if c.contains(.refractionStrength) {
            refractionStrength = try c.decode(Float.self, forKey: .refractionStrength)
        }
        try validate()
    }

    func encode(to encoder: Encoder) throws {
        try validate()
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(irregularity, forKey: .irregularity)
        try c.encode(seed, forKey: .seed)
        try c.encode(doming, forKey: .doming)
        try c.encode(rimWidth, forKey: .rimWidth)
        try c.encode(undulation, forKey: .undulation)
        try c.encode(color, forKey: .color)
        try c.encode(reflectionColor, forKey: .reflectionColor)
        try c.encode(opacity, forKey: .opacity)
        try c.encode(gloss, forKey: .gloss)
        // Defaults are omitted, so earlier puddles are saved as they were.
        let defaults = WSSSlimePuddleConfiguration()
        if impactReactions != defaults.impactReactions {
            try c.encode(impactReactions, forKey: .impactReactions)
        }
        if reaction != defaults.reaction { try c.encode(reaction, forKey: .reaction) }
        if reactionStrength != defaults.reactionStrength {
            try c.encode(reactionStrength, forKey: .reactionStrength)
        }
        if wavePerspective != defaults.wavePerspective {
            try c.encode(wavePerspective, forKey: .wavePerspective)
        }
        if splashes != defaults.splashes { try c.encode(splashes, forKey: .splashes) }
        if splashStyle != defaults.splashStyle {
            try c.encode(splashStyle, forKey: .splashStyle)
        }
        if splashStrength != defaults.splashStrength {
            try c.encode(splashStrength, forKey: .splashStrength)
        }
        if splashAdapts != defaults.splashAdapts {
            try c.encode(splashAdapts, forKey: .splashAdapts)
        }
        if refraction != defaults.refraction { try c.encode(refraction, forKey: .refraction) }
        if refractionStrength != defaults.refractionStrength {
            try c.encode(refractionStrength, forKey: .refractionStrength)
        }
    }

    func validate() throws {
        for value in Value.allCases {
            let number = self[keyPath: value.keyPath]
            guard number.isFinite, value.range.contains(number) else {
                throw WSSSceneError.invalid("slimePuddle \(value.rawValue)")
            }
        }
        guard WSSSlimeConfiguration.refractionRange.contains(refractionStrength) else {
            throw WSSSceneError.invalid("slimePuddle refractionStrength")
        }
        for tint in [color, reflectionColor] {
            guard [tint.red, tint.green, tint.blue].allSatisfy({ (0...1).contains($0) }) else {
                throw WSSSceneError.invalid("slimePuddle color")
            }
        }
    }
}

enum WSSSlimePuddleError: LocalizedError {
    case size, sceneCapacity, seed, maskSize, maskMissing, maskContract, paintArea
    case drainMaskSize, drainMaskMissing

    var errorDescription: String? { localized() }

    func localized(language: String? = nil) -> String {
        let key: String
        switch self {
        case .size: key = "sizeInvalid"
        case .sceneCapacity: key = "sceneLimit"
        case .seed: key = "seedInvalid"
        case .maskSize: key = "maskSizeInvalid"
        case .maskMissing: key = "maskMissing"
        case .maskContract: key = "maskInvalid"
        case .paintArea: key = "paintAreaLimit"
        case .drainMaskSize: key = "drainMaskSize"
        case .drainMaskMissing: key = "drainMaskMissing"
        }
        return Localization.string(key: "editor.slimePuddle." + key, language: language)
    }
}

/// The generated base shape as the same 8-bit mask later painting will produce.
enum WSSSlimePuddleOutline {
    /// Deterministic value 0…1, independent of the Slime event streams.
    static func random(_ seed: UInt32, _ index: UInt64) -> Double {
        let state = UInt64(seed) << 32 | 0x534C_5055  // SLPU
        return WSSStormRandom.unit(state &+ index &* 0x9E37_79B9_7F4A_7C15)
    }

    /// A lobed ellipse inside a `size` rectangle in scene pixels, at one mask pixel
    /// per scene pixel and at most `maximumSide` per side. Only the pixels on the
    /// contour are antialiased.
    static func mask(
        size: SIMD2<Float>, seed: UInt32, irregularity: Float,
        maximumSide: Int = WSSSlimePuddleField.maximumSide
    ) throws -> WSSMaskBitmap {
        let resolution = min(1, Float(maximumSide) / max(size.x, size.y))
        let width = max(1, Int((size.x * resolution).rounded()))
        let height = max(1, Int((size.y * resolution).rounded()))
        let step = SIMD2(size.x / Float(width), size.y / Float(height))
        // Seeded harmonics around the ellipse; the same values give the same shape.
        let harmonics: [(order: Float, amplitude: Float, phase: Float)] = (2...7).map { order in
            let index = UInt64(order) * 2
            let a = random(seed, index)
            let b = random(seed, index + 1)
            return (
                Float(order), irregularity * Float(0.35 + 0.65 * a) * 2 / Float(order),
                Float(b) * 2 * .pi
            )
        }
        let reach = 1 + harmonics.reduce(0) { $0 + $1.amplitude }
        // A small margin keeps the contour inside the rectangle.
        let margin = min(6, min(size.x, size.y) * 0.1)
        let base = (size * 0.5 - SIMD2<Float>(repeating: margin)) / reach
        var pixels = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let p = SIMD2(Float(x) + 0.5, Float(y) + 0.5) * step
                let q = (p - size * 0.5) / base
                let angle = atan2(q.y, q.x)
                let r = harmonics.reduce(Float(1)) {
                    $0 + $1.amplitude * sin($1.order * angle + $1.phase)
                }
                // The middle never pinches off, however deep the lobes are.
                let distance = (simd_length(q) - max(r, 0.2)) * min(base.x, base.y)
                let coverage = simd_clamp(0.5 - distance / step.x, 0, 1)
                pixels[y * width + x] = UInt8((coverage * 255).rounded())
            }
        }
        return try WSSMaskBitmap(
            width: width, height: height, uvScale: SIMD2(repeating: 1), pixels: Data(pixels))
    }
}
