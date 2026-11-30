import Foundation
import simd

@testable import Wupsy

/// Synthetic shapes for tests of the puddle surface and its hits, standing in for
/// later painted ones. Every shape becomes the same 8-bit mask.
enum WSSSlimePuddleShape: Int, CaseIterable {
    case ellipse = 1
    case generated, irregular, narrow, bays, holes, islands, large

    var title: String {
        switch self {
        case .ellipse: return "flat ellipse"
        case .generated: return "generated organic"
        case .irregular: return "painted, very irregular"
        case .narrow: return "narrow connections"
        case .bays: return "deep indentations"
        case .holes: return "holes"
        case .islands: return "separate areas"
        case .large: return "large, uneven"
        }
    }

    /// The nominal local size in scene pixels.
    var size: SIMD2<Float> {
        switch self {
        case .large: return SIMD2(720, 360)
        case .narrow: return SIMD2(560, 200)
        default: return SIMD2(480, 240)
        }
    }

    /// A round stamp or a stroke with two radii, in local scene pixels.
    private struct Stroke {
        var a: SIMD2<Float>
        var b: SIMD2<Float>
        var ra: Float
        var rb: Float
        var erases = false

        init(_ x: Float, _ y: Float, _ r: Float, erases: Bool = false) {
            a = SIMD2(x, y)
            b = a
            ra = r
            rb = r
            self.erases = erases
        }

        init(
            _ x: Float, _ y: Float, _ r: Float, to x2: Float, _ y2: Float, _ r2: Float,
            erases: Bool = false
        ) {
            a = SIMD2(x, y)
            b = SIMD2(x2, y2)
            ra = r
            rb = r2
            self.erases = erases
        }

        /// Negative inside.
        func distance(_ p: SIMD2<Float>) -> Float {
            let axis = b - a
            let t = simd_clamp(
                simd_dot(p - a, axis) / max(simd_length_squared(axis), 1e-6), 0, 1)
            return simd_length(p - a - axis * t) - (ra + (rb - ra) * t)
        }
    }

    private var strokes: [Stroke] {
        switch self {
        case .ellipse, .generated: return []
        case .irregular:
            return [
                .init(120, 120, 74), .init(120, 120, 52, to: 250, 96, 38),
                .init(250, 96, 62), .init(250, 96, 20, to: 330, 170, 44),
                .init(330, 170, 22, to: 420, 140, 12), .init(420, 140, 26),
                .init(170, 160, 34, to: 140, 214, 10), .init(290, 70, 14, to: 372, 40, 6),
                .init(72, 76, 30), .init(205, 150, 40),
            ]
        case .narrow:
            return [
                .init(66, 100, 56), .init(84, 112, 40), .init(66, 100, 28, to: 156, 84, 11),
                .init(156, 84, 11, to: 214, 80, 8), .init(214, 80, 8, to: 292, 118, 16),
                .init(310, 120, 40), .init(330, 108, 30),
                .init(310, 120, 14, to: 396, 106, 3), .init(396, 106, 3, to: 450, 98, 8),
                .init(490, 102, 48), .init(498, 118, 36),
                .init(310, 120, 20, to: 362, 184, 2),
            ]
        case .bays:
            return [
                .init(150, 120, 96), .init(330, 120, 96), .init(150, 120, 88, to: 330, 120, 88),
                .init(240, -6, 20, to: 232, 108, 13, erases: true),
                .init(112, 252, 28, to: 168, 150, 6, erases: true),
                .init(392, 250, 40, to: 340, 168, 12, erases: true),
                .init(482, 84, 40, to: 388, 112, 5, erases: true),
            ]
        case .holes:
            return [
                .init(140, 122, 100), .init(300, 118, 106), .init(380, 130, 78),
                .init(128, 118, 36, erases: true),
                .init(268, 100, 22, to: 316, 140, 30, erases: true),
                .init(392, 138, 13, erases: true), .init(204, 172, 6, erases: true),
            ]
        case .islands:
            return [
                .init(92, 112, 62), .init(92, 112, 40, to: 160, 140, 30),
                .init(268, 78, 44), .init(300, 94, 28), .init(250, 180, 26),
                .init(392, 150, 56, to: 424, 128, 40), .init(330, 204, 11),
                .init(196, 46, 7), .init(446, 62, 4),
            ]
        case .large:
            return [
                .init(120, 200, 96), .init(120, 200, 90, to: 300, 170, 128),
                .init(300, 170, 128, to: 470, 190, 48), .init(470, 190, 36, to: 590, 170, 92),
                .init(590, 170, 92, to: 668, 198, 36), .init(240, 262, 70, to: 400, 286, 20),
                .init(190, 100, 44, to: 130, 60, 12), .init(528, 108, 24, to: 560, 66, 6),
            ]
        }
    }

    /// The mask at `resolution` mask pixels per scene pixel. Painted strokes have
    /// hard edges; only the pixel on the contour is antialiased.
    func mask(resolution: Float = 1, seed: UInt32 = 7, irregularity: Float = 0.22) throws
        -> WSSMaskBitmap
    {
        let size = self.size
        if self == .generated {
            return try WSSSlimePuddleOutline.mask(
                size: size, seed: seed, irregularity: irregularity,
                maximumSide: Int((max(size.x, size.y) * resolution).rounded()))
        }
        let width = max(1, Int((size.x * resolution).rounded()))
        let height = max(1, Int((size.y * resolution).rounded()))
        let step = SIMD2(size.x / Float(width), size.y / Float(height))
        var pixels = [UInt8](repeating: 0, count: width * height)
        let strokes = self.strokes
        for y in 0..<height {
            for x in 0..<width {
                let p = SIMD2(Float(x) + 0.5, Float(y) + 0.5) * step
                var distance: Float = .greatestFiniteMagnitude
                if strokes.isEmpty {
                    let base = size * 0.5 - SIMD2<Float>(repeating: 16)
                    distance = (simd_length((p - size * 0.5) / base) - 1) * min(base.x, base.y)
                } else {
                    for stroke in strokes {
                        let value = stroke.distance(p)
                        distance = stroke.erases ? max(distance, -value) : min(distance, value)
                    }
                }
                let coverage = simd_clamp(0.5 - distance / step.x, 0, 1)
                pixels[y * width + x] = UInt8((coverage * 255).rounded())
            }
        }
        return try WSSMaskBitmap(
            width: width, height: height, uvScale: SIMD2(repeating: 1), pixels: Data(pixels))
    }
}
