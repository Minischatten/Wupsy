import Foundation
import simd

struct WSSImageRotation: Codable, Equatable, Sendable {
    enum Axis: String, Codable, CaseIterable, Sendable { case x, y, z }
    enum Mode: String, Codable, CaseIterable, Sendable { case continuous, pendulum }
    enum Direction: String, Codable, CaseIterable, Sendable { case positive, negative }

    static let periodRange: ClosedRange<Float> = 0.25...300
    static let startAngleRange: ClosedRange<Float> = -180...180
    static let halfRange: ClosedRange<Float> = 1...180
    static let defaultHalfRange: Float = 35

    var axis = Axis.y
    var mode = Mode.continuous
    var periodSeconds: Float = 8
    var direction = Direction.positive
    var startAngleDegrees: Float = 0
    var halfRangeDegrees: Float?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case axis, mode, periodSeconds, direction, startAngleDegrees, halfRangeDegrees
    }

    init() {}

    /// Only a pendulum has a deflection. It starts with its default.
    mutating func choose(_ next: Mode) {
        guard mode != next else { return }
        mode = next
        halfRangeDegrees = next == .pendulum ? Self.defaultHalfRange : nil
    }

    init(from decoder: Decoder) throws {
        try decoder.fields(CodingKeys.allCases.map(\.rawValue))
        let c = try decoder.container(keyedBy: CodingKeys.self)
        axis = try c.decode(Axis.self, forKey: .axis)
        mode = try c.decode(Mode.self, forKey: .mode)
        periodSeconds = try c.decode(Float.self, forKey: .periodSeconds)
        direction = try c.decode(Direction.self, forKey: .direction)
        startAngleDegrees = try c.decode(Float.self, forKey: .startAngleDegrees)
        if c.contains(.halfRangeDegrees) {
            halfRangeDegrees = try c.decode(Float.self, forKey: .halfRangeDegrees)
        }
        try validate()
    }

    func validate() throws {
        guard Self.periodRange.contains(periodSeconds),
            Self.startAngleRange.contains(startAngleDegrees),
            mode == .pendulum
                ? halfRangeDegrees.map(Self.halfRange.contains) == true : halfRangeDegrees == nil
        else { throw WSSSceneError.invalid("image animation parameters") }
    }

    // Composition and the image lens share these axes. A nil pose is exactly edge-on.
    func projectedAxes(
        of base: WSSImageTransform, at time: Double
    ) -> (x: SIMD2<Float>, y: SIMD2<Float>)? {
        let period = Double(periodSeconds)
        let phase = time.truncatingRemainder(dividingBy: period) / period
        let travel =
            mode == .continuous
            ? 360 * phase : Double(halfRangeDegrees ?? Self.defaultHalfRange) * sin(2 * .pi * phase)
        let sign = direction == .positive ? 1.0 : -1.0
        let angle = (Double(startAngleDegrees) + sign * travel).truncatingRemainder(dividingBy: 360)
        if axis != .z, abs(angle) == 90 || abs(angle) == 270 { return nil }
        let radians = angle * .pi / 180
        let c = Float(cos(radians))
        switch axis {
        case .x: return (base.axisX, base.axisY * c)
        case .y: return (base.axisX * c, base.axisY)
        case .z:
            let s = Float(sin(radians))
            let rotation = simd_float2x2(columns: (SIMD2(c, s), SIMD2(-s, c)))
            return (rotation * base.axisX, rotation * base.axisY)
        }
    }
}
