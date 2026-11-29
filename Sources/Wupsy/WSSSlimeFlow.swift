import Foundation
import simd

/// Slime surface flow: one material segment that follows an open Bézier path.
/// The frame follows from the time alone.
struct WSSSlimeFlow {
    /// Lengths are scene pixels, speed is scene pixels per second.
    struct Parameters: Equatable {
        var width: Float = 24
        var length: Float = 220
        var speed: Float = 60
        /// Head diameter as a factor of the width, 1…2.
        var headBulge: Float = 1.35
        /// 0…1. At 1 the tail ends in a point.
        var tailTaper: Float = 0.6
        /// 0…1
        var irregularity: Float = 0.25

        init() {}

        init(_ configuration: WSSSlimeConfiguration) {
            width = configuration.flowWidth
            length = configuration.segmentLength
            speed = configuration.flowSpeed
            headBulge = configuration.headBulge
            tailTaper = configuration.tailTaper
            irregularity = configuration.irregularity
        }
    }

    static let emergence = 0.8
    static let shrinking = 1.2
    static let pause = 0.5
    static let maximumSegments = 128
    /// Segments plus the source and the collected material at the end.
    static let maximumCapsules = maximumSegments + 2
    /// Material segments that can be under way at once, per layer and per scene.
    static let maximumPerSource = 8
    static let maximumPerScene = 32

    /// A round-ended, tapered piece. XY center in top-left scene pixels, Z radius,
    /// W material coordinate (arc length behind the head of the material).
    struct Capsule: Equatable {
        var a: SIMD4<Float>
        var b: SIMD4<Float>
        /// X is the visibility where several segments are drawn together.
        var fade = SIMD4<Float>(1, 0, 0, 0)
    }

    struct Frame: Equatable {
        var capsules: [Capsule]
        var visibility: Float
        /// Arc lengths of the visible body.
        var head: Float
        var tail: Float
        /// Length of material that has arrived at the end of the path.
        var gathered: Float
    }

    /// A prepared open path, placed in top-left scene pixels.
    struct Course {
        private let table: WSSMusicNotesPath.Table
        private let origin: SIMD2<Double>
        let length: Float

        init(path: WSSMusicNotesPath, region: WSSSceneDocumentV1.Region, canvasHeight: Float) throws
        {
            guard !path.closed else { throw WSSSceneError.invalid("slime flow needs an open path") }
            table = try path.prepare(in: region)
            origin = SIMD2(
                Double(region.x) + table.origin.x,
                Double(canvasHeight) - Double(region.y) - table.origin.y)
            length = Float(table.length)
        }

        /// Position and unit tangent at an arc length, clamped to the path.
        func sample(at distance: Float) -> (position: SIMD2<Float>, tangent: SIMD2<Float>) {
            let last = table.samples.count - 1
            let index = min(1, max(0, distance / length)) * Float(last)
            let lower = min(last - 1, Int(index))
            let fraction = index - Float(lower)
            let a = table.samples[lower]
            let b = table.samples[lower + 1]
            let position = a.position + (b.position - a.position) * fraction
            var tangent = a.tangent + (b.tangent - a.tangent) * fraction
            tangent = simd_length(tangent) > 0.001 ? simd_normalize(tangent) : a.tangent
            return (
                SIMD2(Float(origin.x) + position.x, Float(origin.y) - position.y),
                SIMD2(tangent.x, -tangent.y)
            )
        }
    }

    let course: Course
    var parameters = Parameters()

    /// Animation second at which the head reaches the end of the path.
    var arrival: Double { Self.emergence + Double(course.length / parameters.speed) }
    /// Animation second at which the tail has arrived as well.
    var collected: Double {
        Self.emergence + Double((course.length + parameters.length) / parameters.speed)
    }
    /// Animation second after which nothing of a segment is left.
    var lifetime: Double { collected + Self.shrinking }
    /// One segment followed by a pause, repeated without end. Zero at speed zero,
    /// which shows one resting segment instead.
    var cycle: Double {
        parameters.speed > 0 ? collected + Self.shrinking + Self.pause : 0
    }

    func frame(at time: Double) -> Frame {
        let moving = parameters.speed > 0
        var t = time.isFinite && time > 0 ? time : 0
        // At speed zero the time has no meaning: past any emergence.
        t = moving ? t.truncatingRemainder(dividingBy: cycle) : 2 * Self.emergence
        let width = parameters.width
        let radius = width / 2
        let length = course.length
        // Virtual head position: constant speed along the arc, also past the end.
        // At rest the segment sits in the middle of the path, or covers a short one.
        let travel =
            moving
            ? parameters.speed * Float(max(0, t - Self.emergence))
            : (length + min(parameters.length, length)) / 2
        let head = min(travel, length)
        let tail = min(max(travel - parameters.length, 0), length)
        let gathered = min(max(travel - length, 0), parameters.length)
        let shrink = moving ? Float((t - collected) / Self.shrinking) : 0
        let visibility =
            WSSSlimePrototype.ramp(Float(t) / 0.15)
            * (1 - WSSSlimePrototype.ramp((shrink - 0.6) / 0.4))
        let visible = head - tail

        // The swelling at the start and the collection at the end are part of the
        // outline of the body, so that neither sits on it as a separate shape.
        let contract = 1 - WSSSlimePrototype.ramp(shrink)
        let collectionSize =
            radius * parameters.headBulge
            * (1 + 0.6 * WSSSlimePrototype.ramp(gathered / (6 * width))) * contract
        let collecting = WSSSlimePrototype.ramp(
            gathered / max(1, min(1.5 * width, parameters.length)))
        let reach = min(parameters.length, 3 * width)
        let beadSize =
            radius * parameters.headBulge * WSSSlimePrototype.ramp(Float(t / Self.emergence))
        let draining = tail == 0 ? 1 - WSSSlimePrototype.ramp(travel / reach) : 0

        // One point of the body. `s` is the arc length on the path.
        func body(_ s: Float) -> SIMD4<Float> {
            let behindHead = max(0, head - s)
            let beforeTail = max(0, s - tail)
            let bulge =
                1 + (parameters.headBulge - 1)
                * (1 - WSSSlimePrototype.ramp(behindHead / (1.8 * width)))
            let taperLength = max(min(0.6 * parameters.length, visible), 1)
            let taper =
                parameters.tailTaper * WSSSlimePrototype.ramp(visible / (3 * width))
                * (1 - WSSSlimePrototype.ramp(beforeTail / taperLength))
            // Irregularities belong to the material and travel with it.
            let material = travel - s
            let wave = material * 2 * .pi / width
            let swell = (sin(wave / 3.1 + 1.3) + 0.6 * sin(wave / 1.7 + 4.1)) / 1.6
            let settled = WSSSlimePrototype.ramp(travel / (2 * width))
            var r =
                radius * bulge * (1 - taper)
                * (1 + 0.22 * parameters.irregularity * swell * settled)
            let sway =
                0.12 * parameters.irregularity * width * sin(wave / 5.3 + 2)
                * WSSSlimePrototype.ramp(s / (2 * width))
                * WSSSlimePrototype.ramp((length - s) / (2 * width))
            r += (beadSize - r) * draining * (1 - WSSSlimePrototype.ramp(s / (2.5 * radius)))
            if gathered > 0 {
                let near = 1 - WSSSlimePrototype.ramp((length - s) / max(1, 3 * collectionSize))
                r += max(0, collectionSize - r) * collecting * near
                // The remaining tail contracts together with the collected material.
                r *= contract
            }
            let point = course.sample(at: s)
            let position = point.position + SIMD2(-point.tangent.y, point.tangent.x) * sway
            return SIMD4(position.x, position.y, max(0, r), material)
        }

        var capsules: [Capsule] = []
        if visible > 0.001 {
            let spacing = max(2, width / 6)
            let segments = min(Self.maximumSegments, max(1, Int((visible / spacing).rounded(.up))))
            var previous = body(tail)
            for index in 1...segments {
                let s = index == segments ? head : tail + visible * Float(index) / Float(segments)
                let next = body(s)
                capsules.append(.init(a: previous, b: next))
                previous = next
            }
        }
        // The bead swells at the start and drains into the tail of the body.
        if tail == 0 && travel < reach {
            var start = body(0)
            if visible <= 0.001 { start.z = beadSize }
            capsules.append(.init(a: start, b: start))
        }
        // Variant B: material collects at the end, then contracts.
        if gathered > 0 {
            var end = body(length)
            if visible <= 0.001 { end.z = collectionSize }
            capsules.append(.init(a: end, b: end))
        }
        return Frame(
            capsules: capsules, visibility: visibility, head: head, tail: tail,
            gathered: gathered)
    }

    /// Non-overlapping local squares, each listing the capsules that can reach it.
    struct Tiles: Equatable {
        struct Tile: Equatable {
            var origin: SIMD2<Float>
            var first: UInt32
            var count: UInt32
        }

        var tiles: [Tile] = []
        var indices: [UInt32] = []
    }

    static let tileSize: Float = 32

    /// `margin` covers antialiasing beyond the contour.
    static func tiles(
        _ capsules: [Capsule], margin: Float, size: Float = tileSize
    ) -> Tiles {
        var bins: [SIMD2<Int32>: [UInt32]] = [:]
        for (index, capsule) in capsules.enumerated() {
            let a = SIMD2(capsule.a.x, capsule.a.y)
            let b = SIMD2(capsule.b.x, capsule.b.y)
            let reach = max(capsule.a.z, capsule.b.z) + margin
            let low = (simd_min(a, b) - reach) / size
            let high = (simd_max(a, b) + reach) / size
            let axis = b - a
            let squared = max(simd_length_squared(axis), 0.00001)
            for y in Int32(low.y.rounded(.down))...Int32(high.y.rounded(.down)) {
                for x in Int32(low.x.rounded(.down))...Int32(high.x.rounded(.down)) {
                    let center = (SIMD2(Float(x), Float(y)) + 0.5) * size
                    let t = min(1, max(0, simd_dot(center - a, axis) / squared))
                    guard simd_distance(center, a + axis * t) <= reach + size * 0.7072 else {
                        continue
                    }
                    bins[SIMD2(x, y), default: []].append(UInt32(index))
                }
            }
        }
        var result = Tiles()
        for key in bins.keys.sorted(by: { $0.y != $1.y ? $0.y < $1.y : $0.x < $1.x }) {
            let list = bins[key]!
            result.tiles.append(
                .init(
                    origin: SIMD2(Float(key.x), Float(key.y)) * size,
                    first: UInt32(result.indices.count), count: UInt32(list.count)))
            result.indices += list
        }
        return result
    }

    /// Synthetic review paths on a 640 × 480 canvas.
    enum TestPath: String, CaseIterable {
        case straight, sCurve, tightTurn, short, selfCrossing

        static let canvas = SIMD2<Float>(640, 480)
        static let region = WSSSceneDocumentV1.Region(x: 0, y: 0, width: 640, height: 480)

        var path: WSSMusicNotesPath {
            typealias Anchor = WSSMusicNotesPath.Anchor
            func anchor(
                _ x: Double, _ y: Double, _ ix: Double, _ iy: Double, _ ox: Double, _ oy: Double
            ) -> Anchor {
                Anchor(position: .init(x, y), incoming: .init(ix, iy), outgoing: .init(ox, oy))
            }
            let anchors: [Anchor]
            switch self {
            case .straight:
                anchors = [
                    anchor(0.10, 0.68, 0.10, 0.68, 0.36, 0.56),
                    anchor(0.90, 0.32, 0.64, 0.44, 0.90, 0.32),
                ]
            case .sCurve:
                anchors = [
                    anchor(0.12, 0.84, 0.12, 0.84, 0.62, 0.92),
                    anchor(0.50, 0.50, 0.78, 0.66, 0.22, 0.34),
                    anchor(0.88, 0.16, 0.38, 0.08, 0.88, 0.16),
                ]
            case .tightTurn:
                // The turn has a radius of about 10 px, less than half the width.
                anchors = [
                    anchor(0.12, 0.72, 0.12, 0.72, 0.34, 0.68),
                    anchor(0.78, 0.555, 0.62, 0.575, 0.804, 0.552),
                    anchor(0.78, 0.515, 0.804, 0.518, 0.62, 0.495),
                    anchor(0.14, 0.24, 0.36, 0.34, 0.14, 0.24),
                ]
            case .short:
                anchors = [
                    anchor(0.42, 0.56, 0.42, 0.56, 0.48, 0.60),
                    anchor(0.58, 0.46, 0.55, 0.53, 0.58, 0.46),
                ]
            case .selfCrossing:
                anchors = [
                    anchor(0.10, 0.28, 0.10, 0.28, 0.40, 0.30),
                    anchor(0.62, 0.62, 0.64, 0.42, 0.60, 0.84),
                    anchor(0.40, 0.66, 0.40, 0.86, 0.40, 0.46),
                    anchor(0.90, 0.28, 0.60, 0.28, 0.90, 0.28),
                ]
            }
            return .init(enabled: true, closed: false, direction: .forward, anchors: anchors)
        }

        func course() throws -> Course {
            try .init(path: path, region: Self.region, canvasHeight: Self.canvas.y)
        }
    }
}
