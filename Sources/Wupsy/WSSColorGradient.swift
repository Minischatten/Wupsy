import Foundation
import simd

/// Two colors that pass into each other over an area. It knows nothing about what it colors:
/// the owner gives the place within the area and uses the result as its base color.
struct WSSColorGradient: Codable, Equatable {
    typealias Color = WSSFogConfiguration.Color

    enum Kind: String, Codable, CaseIterable {
        /// From one side to the other.
        case linear
        /// From the middle outward, as an ellipse that touches the sides.
        case radial
        /// From the middle to two opposite sides.
        case mirrored

        /// A radial gradient looks the same in every direction.
        var usesAngle: Bool { self != .radial }
        fileprivate var shaderIndex: Float {
            switch self {
            case .linear: 0
            case .radial: 1
            case .mirrored: 2
            }
        }
    }

    static let angleRange: ClosedRange<Double> = 0...360
    static let positionRange: ClosedRange<Double> = 0...1

    /// Turned off it keeps its settings.
    var enabled = true
    var kind = Kind.linear
    var start = Color(red: 1, green: 0.78, blue: 0.2)
    var end = Color(red: 0.85, green: 0.1, blue: 0.45)
    /// Where the second color lies: 0° right, 90° up.
    var angle: Double = 270
    /// Where both colors are mixed in equal parts, as a share of the way.
    var position: Double = 0.5

    enum CodingKeys: String, CodingKey, CaseIterable {
        case enabled, kind, start, end, angle, position
    }

    init() {}

    /// A new gradient begins with the color it replaces.
    init(replacing color: Color) { start = color }

    init(from decoder: Decoder) throws {
        try decoder.fields(CodingKeys.allCases.map(\.rawValue))
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decode(Bool.self, forKey: .enabled)
        kind = try c.decode(Kind.self, forKey: .kind)
        start = try c.decode(Color.self, forKey: .start)
        end = try c.decode(Color.self, forKey: .end)
        angle = try c.decode(Double.self, forKey: .angle)
        position = try c.decode(Double.self, forKey: .position)
        try validate()
    }

    func validate() throws {
        guard Self.angleRange.contains(angle), Self.positionRange.contains(position),
            [start.red, start.green, start.blue, end.red, end.green, end.blue].allSatisfy({
                (0...1).contains($0)
            })
        else { throw WSSDocumentError.invalid("gradient") }
    }

    /// Matches `ColorGradient` in the shader.
    struct Uniforms {
        /// Direction with Y down, kind, exponent. An exponent of 0 turns the gradient off.
        var axis = SIMD4<Float>.zero
        var start = SIMD4<Float>.zero
        var end = SIMD4<Float>.zero
    }

    var uniforms: Uniforms {
        guard enabled else { return Uniforms() }
        let radians = Float(angle) * .pi / 180
        // At this power one half lies at the position. The ends stay pure colors.
        let middle = min(max(position, 0.001), 0.999)
        return Uniforms(
            axis: SIMD4(
                cos(radians), -sin(radians), kind.shaderIndex, Float(log(0.5) / log(middle))),
            start: SIMD4(start.red, start.green, start.blue, 1),
            end: SIMD4(end.red, end.green, end.blue, 1))
    }

    static let shader = """
        struct ColorGradient { float4 axis, start, end; };

        // `at` is the place from the middle of an area of this size.
        float3 gradientColor(float3 color, float2 at, float2 size, constant ColorGradient &g) {
            if (g.axis.w <= 0) return color;
            size = max(size, 1e-4f);
            float way = dot(at, g.axis.xy) / dot(size, abs(g.axis.xy));
            float t = g.axis.z < 0.5f ? 0.5f + way
                : g.axis.z < 1.5f ? 2 * length(at / size) : 2 * abs(way);
            return mix(g.start.rgb, g.end.rgb, pow(saturate(t), g.axis.w));
        }
        """
}
