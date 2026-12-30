import Foundation

/// Raised edges and a lit material for all symbols of a Music Notes layer. The note color
/// and the optional surface image stay independent of it. Lengths are fractions of the
/// drawn note height, so a note keeps its look at every size.
struct WSSMusicNotesRelief: Codable, Equatable {
    enum Profile: String, Codable, CaseIterable {
        case round, bevel, rim

        /// The width an edge starts with when the profile is chosen.
        var defaultWidth: Double {
            switch self {
            case .round: 0.11
            case .bevel: 0.03
            case .rim: 0.045
            }
        }
    }
    enum Clef: String, Codable, CaseIterable {
        /// Lines pass visibly over and under each other.
        case separated
        /// One connected body.
        case joined
    }

    struct Light: Codable, Equatable {
        static let intensityRange: ClosedRange<Double> = 0...2
        static let reflectionRange: ClosedRange<Double> = 0...2

        /// Where the light comes from, in degrees counterclockwise from the right.
        var direction: Double = 125
        var intensity: Double = 1
        /// Strength of the artificial surroundings mirrored by the note.
        var reflection: Double = 1

        private enum CodingKeys: String, CodingKey, CaseIterable {
            case direction, intensity, reflection
        }

        init() {}

        init(from decoder: Decoder) throws {
            try decoder.fields(CodingKeys.allCases.map(\.rawValue))
            let c = try decoder.container(keyedBy: CodingKeys.self)
            direction = try c.decode(Double.self, forKey: .direction)
            intensity = try c.decode(Double.self, forKey: .intensity)
            reflection = try c.decode(Double.self, forKey: .reflection)
        }
    }

    struct Shadow: Codable, Equatable {
        static let distanceRange: ClosedRange<Double> = 0...0.08
        static let softnessRange: ClosedRange<Double> = 0.002...0.05

        var enabled = false
        /// Falls away from the light.
        var distance: Double = 0.03
        var softness: Double = 0.03
        var opacity: Double = 0.55

        private enum CodingKeys: String, CodingKey, CaseIterable {
            case enabled, distance, softness, opacity
        }

        init() {}

        init(from decoder: Decoder) throws {
            try decoder.fields(CodingKeys.allCases.map(\.rawValue))
            let c = try decoder.container(keyedBy: CodingKeys.self)
            enabled = try c.decode(Bool.self, forKey: .enabled)
            distance = try c.decode(Double.self, forKey: .distance)
            softness = try c.decode(Double.self, forKey: .softness)
            opacity = try c.decode(Double.self, forKey: .opacity)
        }
    }

    struct Outline: Codable, Equatable {
        static let widthRange: ClosedRange<Double> = 0...0.03

        var enabled = false
        /// Added on every side of the original contour.
        var width: Double = 0.01

        private enum CodingKeys: String, CodingKey, CaseIterable { case enabled, width }

        init() {}

        init(from decoder: Decoder) throws {
            try decoder.fields(CodingKeys.allCases.map(\.rawValue))
            let c = try decoder.container(keyedBy: CodingKeys.self)
            enabled = try c.decode(Bool.self, forKey: .enabled)
            width = try c.decode(Double.self, forKey: .width)
        }
    }

    static let widthRange: ClosedRange<Double> = 0.005...0.15
    static let heightRange: ClosedRange<Double> = 0...2

    var enabled = true
    var profile: Profile = .round
    var width: Double = Profile.round.defaultWidth
    /// 1 is a half-round edge.
    var height: Double = 0.9
    var clef: Clef = .separated
    var metallic: Double = 1
    var gloss: Double = 0.82
    var light = Light()
    /// Without these keys the shadow and the thicker outline are off.
    var shadow: Shadow?
    var outline: Outline?
    /// Without this key the face is smooth.
    var pattern: WSSReliefPattern?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case enabled, profile, width, height, clef, metallic, gloss, light, shadow, outline,
            pattern
    }

    func validate() throws {
        func inside(_ value: Double, _ range: ClosedRange<Double>) -> Bool {
            value.isFinite && range.contains(value)
        }
        guard inside(width, Self.widthRange), inside(height, Self.heightRange),
            inside(metallic, 0...1), inside(gloss, 0...1),
            inside(light.direction, 0...360),
            inside(light.intensity, Light.intensityRange),
            inside(light.reflection, Light.reflectionRange),
            shadow.map({
                inside($0.distance, Shadow.distanceRange)
                    && inside($0.softness, Shadow.softnessRange) && inside($0.opacity, 0...1)
            }) ?? true,
            outline.map({ inside($0.width, Outline.widthRange) }) ?? true
        else { throw WSSDocumentError.invalid("musicNotes.relief") }
        try pattern?.validate()
    }

    var activeShadow: Shadow? {
        shadow.flatMap { $0.enabled && $0.opacity > 0 ? $0 : nil }
    }
    var outlineWidth: Double { outline.map { $0.enabled ? $0.width : 0 } ?? 0 }
}

extension WSSMusicNotesRelief {
    init(from decoder: Decoder) throws {
        try decoder.fields(CodingKeys.allCases.map(\.rawValue))
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decode(Bool.self, forKey: .enabled)
        profile = try c.decode(Profile.self, forKey: .profile)
        width = try c.decode(Double.self, forKey: .width)
        height = try c.decode(Double.self, forKey: .height)
        clef = try c.decode(Clef.self, forKey: .clef)
        metallic = try c.decode(Double.self, forKey: .metallic)
        gloss = try c.decode(Double.self, forKey: .gloss)
        light = try c.decode(Light.self, forKey: .light)
        shadow = try c.decodeIfPresent(Shadow.self, forKey: .shadow)
        outline = try c.decodeIfPresent(Outline.self, forKey: .outline)
        pattern = try c.decodeIfPresent(WSSReliefPattern.self, forKey: .pattern)
        try validate()
    }
}

/// Which prepared motif a symbol needs.
enum WSSMusicNotesMotif: String, CaseIterable, Codable {
    case quarter, eighth, double, trebleClef, separatedTrebleClef

    init(_ symbol: WSSMusicNoteSymbol, clef: WSSMusicNotesRelief.Clef) {
        switch symbol {
        case .quarter: self = .quarter
        case .eighth: self = .eighth
        case .double: self = .double
        case .trebleClef: self = clef == .separated ? .separatedTrebleClef : .trebleClef
        }
    }
}

extension WSSMusicNotesLayer {
    var activeRelief: WSSMusicNotesRelief? {
        guard let relief, relief.enabled, drawsSymbols else { return nil }
        return relief
    }

    /// The brightness of the surface needs an enabled image, whose intensity only affects the
    /// color. A custom pattern needs its picture.
    var activePattern: WSSReliefPattern? {
        guard let pattern = activeRelief?.pattern, pattern.enabled, pattern.effectiveStrength != 0,
            pattern.kind != .image || surface?.enabled == true
        else { return nil }
        return pattern
    }

    var reliefVariant: WSSMusicNotesReliefDemand.Variant {
        .init(
            textured: activeSurface != nil, patterned: activePattern != nil,
            pictured: activePattern?.kind == .custom, gradient: activeGradient != nil,
            edged: activeRelief.map { $0.profile != .round } ?? false)
    }

    var activeGradient: WSSColorGradient? {
        guard let gradient, gradient.enabled, drawsSymbols else { return nil }
        return gradient
    }

    fileprivate var reliefMotifs: Set<WSSMusicNotesMotif> {
        guard let activeRelief else { return [] }
        let symbols = singleSymbol.map { [$0.symbol] } ?? notes.symbols
        return Set(symbols.map { WSSMusicNotesMotif($0, clef: activeRelief.clef) })
    }
}

/// What raised notes and gradients of a scene need prepared. Without either it is empty.
struct WSSMusicNotesReliefDemand: Equatable {
    var motifs: Set<WSSMusicNotesMotif> = []
    /// Images, patterns, patterns from a picture, gradients and the edges of bevels and rims need
    /// their own shaders. Text draws gradients and edges without one.
    struct Variant: Hashable {
        var textured, patterned, pictured: Bool
        var gradient = false
        var edged = false
    }
    var variants: Set<Variant> = []
    /// Flat notes with a gradient, without and with an image.
    var flat: Set<Variant> = []
    var hammered = false
    /// Pictures drawn as patterns.
    var pictures: Set<WSSAssetID> = []

    init() {}

    init(scene: WSSScene) {
        for case .musicNotes(let layer) in scene.layers {
            guard layer.activeRelief != nil else {
                if layer.activeGradient != nil { flat.insert(layer.reliefVariant) }
                continue
            }
            motifs.formUnion(layer.reliefMotifs)
            // Another edge profile in the editor finds its shader ready.
            for edged in [false, true] {
                var variant = layer.reliefVariant
                variant.edged = edged
                variants.insert(variant)
            }
            let pattern = layer.activePattern
            hammered = hammered || pattern?.kind == .hammered
            if pattern?.kind == .custom, let image = pattern?.picture?.image {
                pictures.insert(WSSAssetID(value: image.asset))
            }
        }
    }

    var hasGradients: Bool { !flat.isEmpty || variants.contains(where: \.gradient) }

    func covers(_ other: Self) -> Bool {
        other.flat.isSubset(of: flat) && other.motifs.isSubset(of: motifs)
            && other.variants.isSubset(of: variants)
            && (hammered || !other.hammered) && other.pictures.isSubset(of: pictures)
    }
}
