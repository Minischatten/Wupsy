import Foundation
import simd

/// How the slime moves towards the drain opening. The lowering itself stays
/// with every motion; `none` only switches the movement off.
enum WSSSlimeDrainMotion: String, Codable, CaseIterable {
    case none, waves, detail
}

/// Which flow field leads the movement: the shortest way to the opening
/// (geodesic distance) or the inflow of a potential (Poisson solution).
enum WSSSlimeDrainField: String, Codable, CaseIterable {
    case direct, smooth
}

/// Settings of the drain of a painted puddle. They matter only while the
/// layer holds a drain mask.
struct WSSSlimePuddleDrain: Codable, Equatable {
    var motion = WSSSlimeDrainMotion.detail
    var field = WSSSlimeDrainField.smooth
    /// Depth of the funnel towards the opening; 1 is the accepted strength.
    var lowering: Float = 1
    /// Speed of the waves and the structure in scene pixels per second.
    var speed: Float = 60
    /// Strength of the moving surface structure; 1 is the accepted strength.
    var detail: Float = 1

    enum Value: String, CaseIterable {
        case lowering, speed, detail

        var range: ClosedRange<Float> {
            switch self {
            case .lowering: return 0...1.5
            case .speed: return 0...200
            case .detail: return 0...2
            }
        }

        var keyPath: WritableKeyPath<WSSSlimePuddleDrain, Float> {
            switch self {
            case .lowering: return \.lowering
            case .speed: return \.speed
            case .detail: return \.detail
            }
        }
    }

    /// Whether the settings move the surface at all.
    var moves: Bool { motion != .none && speed > 0 }

    private enum Key: String, CodingKey, CaseIterable {
        case motion, field, lowering, speed, detail
    }

    init() {}

    init(from decoder: Decoder) throws {
        try decoder.fields(Key.allCases.map(\.rawValue))
        let c = try decoder.container(keyedBy: Key.self)
        // Every key is optional: an absent one keeps its default; null is invalid.
        if c.contains(.motion) { motion = try c.decode(WSSSlimeDrainMotion.self, forKey: .motion) }
        if c.contains(.field) { field = try c.decode(WSSSlimeDrainField.self, forKey: .field) }
        if c.contains(.lowering) { lowering = try c.decode(Float.self, forKey: .lowering) }
        if c.contains(.speed) { speed = try c.decode(Float.self, forKey: .speed) }
        if c.contains(.detail) { detail = try c.decode(Float.self, forKey: .detail) }
        try validate()
    }

    func encode(to encoder: Encoder) throws {
        try validate()
        var c = encoder.container(keyedBy: Key.self)
        let defaults = WSSSlimePuddleDrain()
        if motion != defaults.motion { try c.encode(motion, forKey: .motion) }
        if field != defaults.field { try c.encode(field, forKey: .field) }
        if lowering != defaults.lowering { try c.encode(lowering, forKey: .lowering) }
        if speed != defaults.speed { try c.encode(speed, forKey: .speed) }
        if detail != defaults.detail { try c.encode(detail, forKey: .detail) }
    }

    func validate() throws {
        for value in Value.allCases {
            let number = self[keyPath: value.keyPath]
            guard number.isFinite, value.range.contains(number) else {
                throw WSSSceneError.invalid("slimePuddle drain \(value.rawValue)")
            }
        }
    }

    /// The part of the settings that changes what is prepared.
    var surface: WSSSlimePuddleDrainSurface {
        WSSSlimePuddleDrainSurface(field: field, lowering: lowering, moving: moves)
    }
}

/// What the prepared surface of a puddle depends on besides its shape: the
/// drain mask (by its path) and these values.
struct WSSSlimePuddleDrainSurface: Hashable {
    var mask = ""
    var field = WSSSlimeDrainField.smooth
    var lowering: Float = 1
    /// A flow texture is needed only for a moving drain.
    var moving = false
}
