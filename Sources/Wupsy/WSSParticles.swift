import Foundation
import simd

struct WSSParticlesLayer: Equatable {
    static let maximumLayers = 8
    static let maximumCount = 1_024
    static let maximumPerScene = 4_096
    static let maximumQuadAreaPerScene = 24_000_000.0

    enum Source: Equatable, Codable {
        case scene
        case rectangle(WSSSceneDocumentV1.Region)
        case point(center: SIMD2<Float>, radius: Float)
        case line(start: SIMD2<Float>, end: SIMD2<Float>, reverse: Bool)
        case bezier(region: WSSSceneDocumentV1.Region, path: WSSMusicNotesPath)

        private enum Kind: String, Codable { case scene, rectangle, point, line, bezier }
        private enum CodingKeys: String, CodingKey {
            case type, region, center, radius, start, end, reverse, path
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func fields(_ keys: CodingKeys...) throws {
                try decoder.fields(["type"] + keys.map(\.rawValue))
            }
            switch try c.decode(Kind.self, forKey: .type) {
            case .scene:
                try fields()
                self = .scene
            case .rectangle:
                try fields(.region)
                self = .rectangle(try c.decode(WSSSceneDocumentV1.Region.self, forKey: .region))
            case .point:
                try fields(.center, .radius)
                self = .point(
                    center: try c.decode(SIMD2<Float>.self, forKey: .center),
                    radius: try c.decode(Float.self, forKey: .radius))
            case .line:
                try fields(.start, .end, .reverse)
                self = .line(
                    start: try c.decode(SIMD2<Float>.self, forKey: .start),
                    end: try c.decode(SIMD2<Float>.self, forKey: .end),
                    reverse: c.contains(.reverse)
                        ? try c.decode(Bool.self, forKey: .reverse) : false)
            case .bezier:
                try fields(.region, .path)
                self = .bezier(
                    region: try c.decode(WSSSceneDocumentV1.Region.self, forKey: .region),
                    path: try c.decode(WSSMusicNotesPath.self, forKey: .path))
            }
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .scene: try c.encode(Kind.scene, forKey: .type)
            case .rectangle(let region):
                try c.encode(Kind.rectangle, forKey: .type)
                try c.encode(region, forKey: .region)
            case .point(let center, let radius):
                try c.encode(Kind.point, forKey: .type)
                try c.encode(center, forKey: .center)
                try c.encode(radius, forKey: .radius)
            case .line(let start, let end, let reverse):
                try c.encode(Kind.line, forKey: .type)
                try c.encode(start, forKey: .start)
                try c.encode(end, forKey: .end)
                if reverse { try c.encode(true, forKey: .reverse) }
            case .bezier(let region, let path):
                try c.encode(Kind.bezier, forKey: .type)
                try c.encode(region, forKey: .region)
                try c.encode(path, forKey: .path)
            }
        }

        var followsPath: Bool {
            switch self {
            case .line, .bezier: true
            default: false
            }
        }

        var isClosed: Bool {
            if case .bezier(_, let path) = self { return path.closed }
            return false
        }

        var reverse: Bool {
            switch self {
            case .line(_, _, let reverse): reverse
            case .bezier(_, let path): path.direction == .reverse
            default: false
            }
        }

        func validate() throws {
            func point(_ p: SIMD2<Float>) -> Bool {
                (-1_000_000...1_000_000).contains(p.x) && (-1_000_000...1_000_000).contains(p.y)
            }
            switch self {
            case .scene: break
            case .rectangle(let region): try WSSMusicNotesLayer.validateRegion(region)
            case .point(let center, let radius):
                guard point(center), (0...200).contains(radius) else {
                    throw WSSSceneError.invalid("particles point source")
                }
            case .line(let start, let end, _):
                guard point(start), (0.01...8192).contains(simd_distance(start, end)) else {
                    throw WSSSceneError.invalid("particles line source")
                }
            case .bezier(let region, let path):
                guard path.enabled else { throw WSSSceneError.invalid("particles path disabled") }
                _ = try path.prepare(in: region)
            }
        }

        // Direction changes do not affect the prepared buffer.
        func samePath(as other: Self) -> Bool {
            switch (self, other) {
            case (.line(let a, let b, _), .line(let c, let d, _)): a == c && b == d
            case (.bezier(let a, let b), .bezier(let c, let d)): a == c && b.sameCurve(as: d)
            default: false
            }
        }
    }

    enum Distribution: String, Codable { case balanced, random }
    enum Blend: String, Codable { case sourceOver, additive }
    enum Shape: String, Codable { case soft, sharp, star, mixed }
    enum Movement: String, Codable { case stationary, path, directed, drift }

    var visible = true
    var source = Source.scene
    var distribution = Distribution.balanced
    var count = 320
    var seed: UInt32 = 184
    var bandWidth: Float = 144
    var motion = Motion()
    var appearance = Appearance()
    var perspective: WSSPathPerspective?
    var depth: WSSMusicNotesDepth?
    var lightBand: LightBand?

    var isEffective: Bool { visible && count > 0 && appearance.opacity > 0 }
    var showsLightBand: Bool { visible && source.followsPath && lightBand?.isEffective == true }
    var twinkles: Bool { appearance.twinkle > 0 && appearance.frequency > 0 }
    var crosses: Bool {
        source.followsPath && motion.kind != .directed && motion.crossEnabled
            && motion.crossRadius > 0 && motion.crossFrequency > 0 && bandWidth > 0
    }

    var activeMovement: Movement {
        switch motion.kind {
        case .path, .directed: motion.speed > 0 ? motion.kind : .stationary
        case .drift: motion.driftRadius > 0 && motion.driftFrequency > 0 ? .drift : .stationary
        case .stationary: .stationary
        }
    }

    var isAnimated: Bool { isEffective && (activeMovement != .stationary || twinkles || crosses) }

    var perspectiveFactors: SIMD2<Float> {
        guard source.followsPath, !source.isClosed, let perspective, !perspective.isNeutral else {
            return SIMD2(repeating: 1)
        }
        return perspective.factors
    }

    var activeDepth: WSSMusicNotesDepth? {
        guard source.followsPath, visible, let depth, depth.enabled else { return nil }
        return depth
    }

    var maximumQuadArea: Double {
        let a = appearance
        let starScale = a.shape == .star || (a.shape == .mixed && a.stars > 0) ? 1.65 : 1.0
        let radius = Double(a.size) * 0.5 * (1 + Double(a.sizeVariation)) * starScale
        let halo = a.glow > 0 ? Double(a.halo) : 0
        let factors = perspectiveFactors
        let scale = Double(max(1, max(factors.x, factors.y)))
        let side = 2 * ((radius + halo) * scale + 1)
        return Double(count) * side * side
    }

    func validate() throws {
        if perspective != nil || depth != nil {
            guard source.followsPath, depth?.includesStaff == nil else {
                throw WSSSceneError.invalid("particles path perspective or depth")
            }
            try perspective?.validate()
            try depth?.validate()
        }
        try source.validate()
        if let lightBand {
            guard source.followsPath else {
                throw WSSSceneError.invalid("particles light band requires a path source")
            }
            try lightBand.validate()
        }
        try motion.validate()
        try appearance.validate()
        guard (0...Self.maximumCount).contains(count), (0...200).contains(bandWidth) else {
            throw WSSSceneError.invalid("particles distribution")
        }
        let allowed: Bool
        switch source {
        case .scene, .rectangle, .point: allowed = motion.kind != .path
        case .line: allowed = motion.kind != .drift
        case .bezier: allowed = motion.kind == .stationary || motion.kind == .path
        }
        guard allowed, !motion.crossEnabled || (source.followsPath && motion.kind != .directed)
        else {
            throw WSSSceneError.invalid("particles source and movement")
        }
    }
}

extension WSSParticlesLayer {
    struct Motion: Codable, Equatable {
        var kind: Movement = .stationary
        var speed: Float = 62
        var variation: Float = 0
        var direction: Float = 90
        var spread: Float = 26
        var driftRadius: Float = 12
        var driftFrequency: Float = 0.11
        var driftVariation: Float = 0.30
        var crossEnabled: Bool = false
        var crossRadius: Float = 12
        var crossFrequency: Float = 0.22

        private enum CodingKeys: String, CodingKey, CaseIterable {
            case kind, speed, variation, direction, spread, driftRadius
            case driftFrequency, driftVariation, crossEnabled, crossRadius, crossFrequency
        }

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.particleFields(CodingKeys.self)
            kind = try c.particleValue(.kind, default: kind)
            speed = try c.particleValue(.speed, default: speed)
            variation = try c.particleValue(.variation, default: variation)
            direction = try c.particleValue(.direction, default: direction)
            spread = try c.particleValue(.spread, default: spread)
            driftRadius = try c.particleValue(.driftRadius, default: driftRadius)
            driftFrequency = try c.particleValue(.driftFrequency, default: driftFrequency)
            driftVariation = try c.particleValue(.driftVariation, default: driftVariation)
            crossEnabled = try c.particleValue(.crossEnabled, default: crossEnabled)
            crossRadius = try c.particleValue(.crossRadius, default: crossRadius)
            crossFrequency = try c.particleValue(.crossFrequency, default: crossFrequency)
            try validate()
        }

        func validate() throws {
            guard (0...300).contains(speed),
                (0...0.75).contains(variation),
                (-180...180).contains(direction),
                (0...90).contains(spread),
                (0...96).contains(driftRadius),
                (0...1).contains(driftFrequency),
                (0...0.75).contains(driftVariation),
                (0...70).contains(crossRadius),
                (0...1).contains(crossFrequency)
            else { throw WSSSceneError.invalid("particles motion") }
        }
    }

    struct Appearance: Codable, Equatable {
        var shape: Shape = .mixed
        var blend: Blend = .sourceOver
        var size: Float = 5
        var sizeVariation: Float = 0.60
        var opacity: Float = 0.92
        var opacityVariation: Float = 0.45
        var color: WSSFogConfiguration.Color = .init(red: 1, green: 0.66, blue: 0.25)
        var endColor: WSSFogConfiguration.Color? = nil
        var colorVariation: Float = 0.26
        var stars: Float = 0.09
        var halo: Float = 9
        var glow: Float = 0.46
        var twinkle: Float = 0.76
        var frequency: Float = 0.85

        private enum CodingKeys: String, CodingKey, CaseIterable {
            case shape, blend, size, sizeVariation, opacity, opacityVariation
            case color, endColor, colorVariation, stars, halo, glow
            case twinkle, frequency
        }

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.particleFields(CodingKeys.self)
            shape = try c.particleValue(.shape, default: shape)
            blend = try c.particleValue(.blend, default: blend)
            size = try c.particleValue(.size, default: size)
            sizeVariation = try c.particleValue(.sizeVariation, default: sizeVariation)
            opacity = try c.particleValue(.opacity, default: opacity)
            opacityVariation = try c.particleValue(.opacityVariation, default: opacityVariation)
            color = try c.particleValue(.color, default: color)
            if c.contains(.endColor) {
                endColor = try c.decode(WSSFogConfiguration.Color.self, forKey: .endColor)
            }
            colorVariation = try c.particleValue(.colorVariation, default: colorVariation)
            stars = try c.particleValue(.stars, default: stars)
            halo = try c.particleValue(.halo, default: halo)
            glow = try c.particleValue(.glow, default: glow)
            twinkle = try c.particleValue(.twinkle, default: twinkle)
            frequency = try c.particleValue(.frequency, default: frequency)
            try validate()
        }

        func validate() throws {
            guard (0.5...32).contains(size),
                (0...0.90).contains(sizeVariation),
                (0...1).contains(opacity),
                (0...0.90).contains(opacityVariation),
                (0...1).contains(colorVariation),
                (0...1).contains(stars),
                (0...48).contains(halo),
                (0...1).contains(glow),
                (0...1).contains(twinkle),
                (0...4).contains(frequency),
                WSSParticlesLayer.validColor(color),
                endColor.map(WSSParticlesLayer.validColor) ?? true
            else { throw WSSSceneError.invalid("particles appearance") }
        }
    }

    private static func validColor(_ color: WSSFogConfiguration.Color) -> Bool {
        (0...1).contains(color.red) && (0...1).contains(color.green)
            && (0...1).contains(color.blue)
    }

    struct LightBand: Codable, Equatable {
        struct Structure: Codable, Equatable {
            enum Profile: String, Codable { case grain, porous }
            var enabled = false
            var profile = Profile.grain
            var strength: Float = 0.60
            var size: Float = 6
            var softness: Float = 0.28

            var isEffective: Bool { enabled && strength > 0 }

            private enum CodingKeys: String, CodingKey, CaseIterable {
                case enabled, profile, strength, size, softness
            }

            init() {}

            init(from decoder: Decoder) throws {
                let c = try decoder.particleFields(CodingKeys.self)
                enabled = try c.particleValue(.enabled, default: enabled)
                profile = try c.particleValue(.profile, default: profile)
                strength = try c.particleValue(.strength, default: strength)
                size = try c.particleValue(.size, default: size)
                softness = try c.particleValue(.softness, default: softness)
                try validate()
            }

            func validate() throws {
                guard (0...1).contains(strength), (2...36).contains(size),
                    (0...1).contains(softness)
                else { throw WSSSceneError.invalid("particles light band structure") }
            }
        }

        var enabled = false
        var thickness: Float = 3
        var color = WSSFogConfiguration.Color(red: 1, green: 0.70, blue: 0.26)
        var opacity: Float = 0.65
        var halo: Float = 8
        var glow: Float = 0.50
        var structure: Structure?

        var isEffective: Bool { enabled && opacity > 0 }
        var hasStructure: Bool { structure?.isEffective == true }

        private enum CodingKeys: String, CodingKey, CaseIterable {
            case enabled, thickness, color, opacity, halo, glow, structure
        }

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.particleFields(CodingKeys.self)
            enabled = try c.particleValue(.enabled, default: enabled)
            thickness = try c.particleValue(.thickness, default: thickness)
            color = try c.particleValue(.color, default: color)
            opacity = try c.particleValue(.opacity, default: opacity)
            halo = try c.particleValue(.halo, default: halo)
            glow = try c.particleValue(.glow, default: glow)
            if c.contains(.structure) {
                structure = try c.decode(Structure.self, forKey: .structure)
            }
            try validate()
        }

        func validate() throws {
            guard (0.5...32).contains(thickness), (0...1).contains(opacity),
                (0...32).contains(halo),
                (0...1).contains(glow), WSSParticlesLayer.validColor(color)
            else { throw WSSSceneError.invalid("particles light band") }
            try structure?.validate()
        }
    }
}

extension Decoder {
    fileprivate func particleFields<Key: CodingKey & CaseIterable>(_ type: Key.Type) throws
        -> KeyedDecodingContainer<Key>
    {
        try fields(Key.allCases.map(\.stringValue))
        return try container(keyedBy: type)
    }
}

extension KeyedDecodingContainer {
    func particleValue<T: Decodable>(_ key: Key, default value: T) throws -> T {
        contains(key) ? try decode(T.self, forKey: key) : value
    }
}
