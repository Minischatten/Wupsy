import Foundation

/// A size factor that changes linearly with the arc length of an authored open
/// path. "Start" and "end" belong to the first and last anchor, whatever the
/// direction of travel. Shared between path layers.
struct WSSPathPerspective: Codable, Equatable {
    static let percentRange: ClosedRange<Float> = 10...200

    var enabled = false
    var start: Float = 100
    var end: Float = 30

    private enum CodingKeys: String, CodingKey, CaseIterable { case enabled, start, end }

    init() {}

    init(from decoder: Decoder) throws {
        try decoder.fields(CodingKeys.allCases.map(\.rawValue))
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decode(Bool.self, forKey: .enabled)
        start = try c.decode(Float.self, forKey: .start)
        end = try c.decode(Float.self, forKey: .end)
        try validate()
    }

    var factors: SIMD2<Float> { SIMD2(start, end) / 100 }

    /// Without any effect: disabled, or 100 % at both ends.
    var isNeutral: Bool { !enabled || (start == 100 && end == 100) }

    func factor(at progress: Float) -> Float {
        let limits = factors
        return limits.x + (limits.y - limits.x) * progress
    }

    /// The error names the effect the geometry began with, like the shared path.
    func validate() throws {
        guard Self.percentRange.contains(start), Self.percentRange.contains(end) else {
            throw WSSSceneError.invalid("musicNotes perspective")
        }
    }
}
