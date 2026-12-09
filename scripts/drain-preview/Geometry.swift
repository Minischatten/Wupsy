// G2 prototype (mask-based slime drain), not part of the product.
// Synthetic shapes, masks and test scenes. Nothing here reads user files.
import Foundation
import simd

typealias Point = SIMD2<Float>
typealias SDF = (Point) -> Float

/// An 8-bit mask as the product stores it: one byte per pixel, 255 = covered.
struct Bitmap {
    var width: Int
    var height: Int
    var pixels: [UInt8]
    var hasMaterial: Bool { pixels.contains { $0 >= 128 } }
}

enum Shape {
    static func circle(_ c: Point, _ r: Float) -> SDF { { simd_distance($0, c) - r } }

    static func box(_ c: Point, half: Point, corner: Float = 0, angle: Float = 0) -> SDF {
        let cs = cos(angle)
        let sn = sin(angle)
        return { p in
            let d = p - c
            let q = Point(cs * d.x + sn * d.y, -sn * d.x + cs * d.y)
            let e = simd_abs(q) - (half - Point(repeating: corner))
            return simd_length(simd_max(e, .zero)) + min(max(e.x, e.y), 0) - corner
        }
    }

    static func capsule(_ a: Point, _ b: Point, _ r: Float) -> SDF {
        { p in
            let ab = b - a
            let t = simd_clamp(simd_dot(p - a, ab) / max(simd_dot(ab, ab), 1e-6), 0, 1)
            return simd_distance(p, a + ab * t) - r
        }
    }

    static func union(_ shapes: [SDF]) -> SDF { { p in shapes.map { $0(p) }.min() ?? 1e9 } }

    /// Smooth union with blend width `k`, for organic outlines.
    static func smooth(_ shapes: [SDF], k: Float) -> SDF {
        { p in
            var result: Float = 1e9
            for s in shapes {
                let d = s(p)
                let h = max(k - abs(result - d), 0) / k
                result = min(result, d) - h * h * k * 0.25
            }
            return result
        }
    }

    static func subtract(_ a: @escaping SDF, _ b: @escaping SDF) -> SDF { { max(a($0), -b($0)) } }

    /// A wobbly outline around a center: a circle whose radius varies smoothly.
    static func blob(_ c: Point, _ r: Float, wobble: Float = 0.12, seed: Float = 1) -> SDF {
        { p in
            let d = p - c
            let a = atan2(d.y, d.x)
            let w =
                1 + wobble
                * (sin(3 * a + seed) * 0.6 + sin(5 * a + 2 * seed) * 0.3
                    + sin(8 * a + 3 * seed) * 0.15)
            return (simd_length(d) - r * w) * 0.85
        }
    }
}

/// A grate as part of the background picture: a frame with parallel slots.
struct Grate {
    var center: Point
    var half: Point
    var slots: Int
    /// 0: slots run along y, 1: along x.
    var orientation: Int
    var slotWidth: Float

    var pitch: Float {
        let across = orientation == 0 ? half.x : half.y
        return 2 * (across - 14) / Float(slots)
    }

    /// The slot openings as one signed distance field.
    var slotSDF: SDF {
        let g = self
        var shapes: [SDF] = []
        for i in 0..<slots {
            let offset = (Float(i) + 0.5 - Float(slots) / 2) * g.pitch
            let along = (g.orientation == 0 ? g.half.y : g.half.x) - 18
            if g.orientation == 0 {
                shapes.append(
                    Shape.box(
                        g.center + Point(offset, 0),
                        half: Point(g.slotWidth / 2, along), corner: g.slotWidth / 2))
            } else {
                shapes.append(
                    Shape.box(
                        g.center + Point(0, offset),
                        half: Point(along, g.slotWidth / 2), corner: g.slotWidth / 2))
            }
        }
        return Shape.union(shapes)
    }
}

struct TestScene {
    let id: Int
    let de: String
    let en: String
    let size: Point
    let slime: SDF
    /// Drain mask shape; nil for a scene without a drain brush.
    let drain: SDF?
    var grates: [Grate] = []
    var floor: Bool { !grates.isEmpty }
    /// What the scene is meant to show (for the instruction).
    let expectation: String
    /// Mask pixels per scene pixel, at most 2048 along the longer side.
    var maskScale: Float { min(1, 2048 / max(size.x, size.y)) }

    func name(german: Bool) -> String { german ? de : en }

    func rasterize(_ sdf: @escaping SDF) -> Bitmap {
        let scale = maskScale
        let w = max(1, Int((size.x * scale).rounded()))
        let h = max(1, Int((size.y * scale).rounded()))
        let step = 1 / scale
        var pixels = [UInt8](repeating: 0, count: w * h)
        pixels.withUnsafeMutableBufferPointer { buffer in
            DispatchQueue.concurrentPerform(iterations: h) { y in
                for x in 0..<w {
                    let p = Point((Float(x) + 0.5) * step, (Float(y) + 0.5) * step)
                    let c = simd_clamp(0.5 - sdf(p) / step, 0, 1)
                    buffer[y * w + x] = UInt8((c * 255).rounded())
                }
            }
        }
        return Bitmap(width: w, height: h, pixels: pixels)
    }

    func slimeMask() -> Bitmap { rasterize(slime) }
    func drainMask() -> Bitmap? { drain.map { rasterize($0) } }
}

enum Scenes {
    static let all: [TestScene] = {
        let s = Point(800, 500)
        let mid = Point(400, 250)
        func puddle(_ c: Point, _ r: Float, _ seed: Float = 1) -> SDF {
            Shape.blob(c, r, wobble: 0.1, seed: seed)
        }
        var list: [TestScene] = []
        func add(
            _ de: String, _ en: String, _ size: Point = s, slime: @escaping SDF,
            drain: SDF?, grates: [Grate] = [], expect: String
        ) {
            list.append(
                TestScene(
                    id: list.count + 1, de: de, en: en, size: size, slime: slime, drain: drain,
                    grates: grates, expectation: expect))
        }
        add(
            "Runder Abfluss", "Round drain", slime: puddle(mid, 200),
            drain: Shape.circle(mid, 28),
            expect: "Concentric fronts run to the hole from every side.")
        add(
            "Schlitz", "Slot", slime: puddle(mid, 200),
            drain: Shape.box(mid, half: Point(120, 9), corner: 9),
            expect: "Parallel bands run to the long slot, no point-like centre.")
        add(
            "Gitter, fünf Schlitze", "Grate, five slots", slime: puddle(mid, 205),
            drain: Shape.union(
                (0..<5).map {
                    Shape.box(
                        mid + Point((Float($0) - 2) * 38, 0), half: Point(8, 52), corner: 8)
                }),
            expect: "Each slot draws fluid from its own side; meeting lines between slots.")
        add(
            "Zwei nahe Abflüsse", "Two near drains", slime: puddle(mid, 205),
            drain: Shape.union([
                Shape.circle(Point(350, 250), 22), Shape.circle(Point(448, 250), 22),
            ]),
            expect: "Two funnels with a watershed line in between, no artefact on it.")
        add(
            "Abfluss am Rand", "Drain at the edge", slime: Shape.circle(mid, 200),
            drain: Shape.circle(Point(200, 250), 30),
            expect: "A notch in the contour; fluid runs to it, nothing outside.")
        add(
            "Öffnung ohne Kontakt", "Opening without contact", slime: puddle(Point(330, 250), 190),
            drain: Shape.union([
                Shape.circle(Point(250, 250), 24), Shape.circle(Point(700, 110), 30),
            ]),
            expect: "Only the opening in contact acts; the outside one has no effect at all.")
        add(
            "Zwei getrennte Flächen", "Two separate areas",
            slime: Shape.union([puddle(Point(230, 250), 150, 2), puddle(Point(590, 250), 140, 4)]),
            drain: Shape.circle(Point(230, 250), 24),
            expect: "Left area drains, right area (no opening) stays calm.")
        add(
            "Engstelle", "Bottleneck",
            slime: Shape.union([
                Shape.circle(Point(220, 250), 130), Shape.circle(Point(580, 250), 130),
                Shape.capsule(Point(220, 250), Point(580, 250), 9),
            ]),
            drain: Shape.circle(Point(170, 250), 22),
            expect:
                "The right bulb drains through the neck; fronts bend around, never through the wall."
        )
        add(
            "Sehr kleine Öffnungen", "Very small openings", slime: puddle(mid, 200),
            drain: Shape.union([
                Shape.circle(Point(400, 250), 4), Shape.circle(Point(300, 190), 2),
                Shape.circle(Point(500, 320), 1),
            ]),
            expect: "Radius 4, 2 and 1 px: the smallest ones are raised to a minimum size.")
        add(
            "Sehr große Öffnung", "Very large opening", slime: puddle(mid, 220),
            drain: Shape.circle(Point(330, 250), 130),
            expect: "Most slime is gone; the rest flows into the large hole.")
        add(
            "Unregelmäßige Form", "Irregular shape",
            slime: Shape.smooth(
                [
                    Shape.circle(Point(260, 230), 130), Shape.circle(Point(430, 300), 120),
                    Shape.circle(Point(560, 190), 90),
                    Shape.capsule(Point(300, 380), Point(520, 400), 36),
                ], k: 60),
            drain: Shape.smooth(
                [
                    Shape.circle(Point(420, 270), 22), Shape.circle(Point(455, 295), 17),
                    Shape.capsule(Point(405, 250), Point(380, 215), 11),
                ], k: 14),
            expect: "The fronts follow the irregular opening, not a point.")
        let large = Point(3000, 1800)
        add(
            "Große Pfütze (3000 px)", "Large puddle (3000 px)", large,
            slime: Shape.smooth(
                [
                    Shape.circle(Point(1100, 900), 700), Shape.circle(Point(1900, 800), 600),
                    Shape.circle(Point(2300, 1100), 420),
                ], k: 250),
            drain: Shape.union(
                (0..<5).map {
                    Shape.box(
                        Point(1500 + (Float($0) - 2) * 80, 880), half: Point(16, 120), corner: 16)
                } + [Shape.circle(Point(2300, 1100), 40)]),
            expect:
                "At 3000 px the field is coarser (about 3 px per texel); the slots stay readable.")
        let grateA = Grate(
            center: Point(430, 430), half: Point(170, 100), slots: 9, orientation: 0, slotWidth: 10)
        let grateB = Grate(
            center: Point(1010, 330), half: Point(120, 130), slots: 7, orientation: 1,
            slotWidth: 11)
        add(
            "Bodenszene mit zwei Gitterrosten", "Floor with two grates", Point(1400, 800),
            slime: Shape.smooth(
                [
                    Shape.circle(Point(430, 430), 220), Shape.circle(Point(720, 470), 170),
                    Shape.circle(Point(1010, 340), 190), Shape.circle(Point(820, 250), 120),
                ], k: 90),
            drain: Shape.union([grateA.slotSDF, grateB.slotSDF]), grates: [grateA, grateB],
            expect: "Slime runs into the slots; with the upper grate layer it flows under the bars."
        )
        add(
            "Rechteckige Öffnung", "Rectangular opening", slime: puddle(mid, 205),
            drain: Shape.box(mid, half: Point(60, 36), corner: 3, angle: 0.35),
            expect: "Fronts follow the rectangle: straight along the sides, rounded at the corners."
        )
        return list
    }()
}
