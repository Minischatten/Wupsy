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
        /// A drop that forms at the path end instead of the material contracting.
        var drip: Drip?
        /// With a perspective, small parts lose opacity and gloss like small flows.
        var attenuatesMaterial = true
        /// The body tapers to nothing at the path end instead of collecting and
        /// contracting.
        var drain: Drain?

        init() {}

        init(_ configuration: WSSSlimeConfiguration) {
            width = configuration.flowWidth
            length = configuration.segmentLength
            speed = configuration.flowSpeed
            headBulge = configuration.headBulge
            tailTaper = configuration.tailTaper
            irregularity = configuration.irregularity
            attenuatesMaterial = configuration.perspectiveAttenuation
            if configuration.flowEnd == .drip {
                let down = WSSSlimePrototype.fallAxis(direction: configuration.direction)
                drip = Drip(
                    diameter: configuration.dropSize, down: SIMD2(down.x, -down.y),
                    distance: configuration.distance)
            }
            if configuration.flowEnd == .drain {
                drain = Drain(intake: configuration.drainIntake)
            }
        }
    }

    /// The drain end: the radius runs to zero over the last stretch of the path
    /// (the intake), measured in widths of the slime and in material coordinates,
    /// so that a perspective scales it with the body. A pure function of the
    /// position on the path: no state, no collecting, no contracting and no
    /// fading of the whole segment.
    struct Drain: Equatable {
        /// Length of the intake in widths of the slime.
        var intake: Float

        /// Radius factor 0…1 at material coordinate `s` of a path `length` long:
        /// one before the intake, zero at the path end, smooth in between and
        /// finite for any length, including paths shorter than the intake.
        func factor(at s: Float, length: Float, width: Float) -> Float {
            let reach = max(1e-3, min(intake * width, length))
            let x = min(1, max(0, (s - (length - reach)) / reach))
            return 1 - WSSSlimePrototype.ramp(x)
        }
    }

    /// The falling drop of one segment.
    struct Drip: Equatable {
        /// Transverse diameter at release, scene pixels.
        var diameter: Float
        /// Unit fall direction in top-left scene coordinates.
        var down: SIMD2<Float>
        /// From the path end to the drop center where it has faded out.
        var distance: Float
    }

    /// Scene seconds in which the collected material turns into the drop, and in
    /// which what stays at the path end vanishes after the release.
    static let forming = 0.9
    static let residue = 0.4

    static let emergence = 0.8
    static let shrinking = 1.2
    static let pause = 0.5
    static let maximumSegments = 128
    /// Segments plus the source and the collected material at the end.
    static let maximumCapsules = maximumSegments + 2
    /// Material segments that can be under way at once, per layer and per scene.
    static let maximumPerSource = 8
    static let maximumPerScene = 32
    /// Segments under way plus drops still falling, per layer.
    static let maximumEvents = maximumPerSource + WSSSlimeLayer.maxFallingPerSource

    /// A round-ended, tapered piece. XY center in top-left scene pixels, Z radius,
    /// W material coordinate (arc length behind the head of the material).
    struct Capsule: Equatable {
        var a: SIMD4<Float>
        var b: SIMD4<Float>
        /// X is the visibility where several segments are drawn together. With a
        /// perspective, Z compensates the material for the local size (one keeps
        /// the radius dependent look) and W is the local share of the merge width.
        var fade = SIMD4<Float>(1, 0, 1, 1)
    }

    struct Frame: Equatable {
        var capsules: [Capsule]
        var visibility: Float
        /// Arc lengths of the visible body.
        var head: Float
        var tail: Float
        /// Length of material that has arrived at the end of the path.
        var gathered: Float
        /// Material coordinate of the head, from which each piece's own follows.
        var travel: Float = 0
        /// A forming or falling drop with what stays behind.
        var dropped = false
        /// The first capsule of the released, free drop; none before release.
        var freeDrop: Int?
    }

    /// A prepared open path, placed in top-left scene pixels.
    struct Course {
        private let table: WSSMusicNotesPath.Table
        private let origin: SIMD2<Double>
        /// Material starts at the last anchor. Distances count from the start.
        private let reversed: Bool
        private let pathLength: Float
        private(set) var warp: Warp?
        /// Distances along the course count in material coordinates: path arc
        /// length, or with a perspective pixels at 100 %.
        var length: Float { warp.map { Float($0.length) } ?? pathLength }

        mutating func apply(_ perspective: WSSPathPerspective?) {
            warp = perspective.flatMap {
                $0.isNeutral ? nil : .init($0, pathLength: pathLength, reversed: reversed)
            }
        }

        /// Geometric arc length, which a perspective does not change.
        var geometricLength: Float { pathLength }

        /// The distance along the course of a progress 0…1 on the authored path.
        func material(atAuthored progress: Float) -> Float {
            let along = (reversed ? 1 - progress : progress) * pathLength
            return warp.map { Float($0.material(atPath: Double(along))) } ?? along
        }

        /// Progress 0…1 along the authored path of a distance along the course.
        func authoredProgress(atMaterial distance: Float) -> Float {
            let along = warp.map { Float($0.path(atMaterial: Double(distance))) } ?? distance
            let fraction = min(1, max(0, along / pathLength))
            return reversed ? 1 - fraction : fraction
        }

        /// Local size factor, one without a perspective.
        func scale(at distance: Float) -> Float {
            warp?.factor(atMaterial: Double(distance)) ?? 1
        }

        init(path: WSSMusicNotesPath, region: WSSSceneDocumentV1.Region, canvasHeight: Float) throws
        {
            guard !path.closed else { throw WSSSceneError.invalid("slime flow needs an open path") }
            table = try path.prepare(in: region)
            reversed = path.direction == .reverse
            origin = SIMD2(
                Double(region.x) + table.origin.x,
                Double(canvasHeight) - Double(region.y) - table.origin.y)
            pathLength = Float(table.length)
        }

        /// Position and unit tangent at an arc length, clamped to the path.
        func sample(at distance: Float) -> (position: SIMD2<Float>, tangent: SIMD2<Float>) {
            let last = table.samples.count - 1
            let onPath = warp.map { Float($0.path(atMaterial: Double(distance))) } ?? distance
            let along = min(1, max(0, onPath / pathLength))
            let index = (reversed ? 1 - along : along) * Float(last)
            let lower = min(last - 1, Int(index))
            let fraction = index - Float(lower)
            let a = table.samples[lower]
            let b = table.samples[lower + 1]
            let position = a.position + (b.position - a.position) * fraction
            var tangent = a.tangent + (b.tangent - a.tangent) * fraction
            tangent = simd_length(tangent) > 0.001 ? simd_normalize(tangent) : a.tangent
            let heading = reversed ? -tangent : tangent
            return (
                SIMD2(Float(origin.x) + position.x, Float(origin.y) - position.y),
                SIMD2(heading.x, -heading.y)
            )
        }
    }

    var course: Course
    /// Material coordinate of the head of a resting segment, by default centered.
    var restingHead: Float?
    var parameters = Parameters()

    /// Animation second at which the head reaches the end of the path.
    var arrival: Double { Self.emergence + Double(course.length / parameters.speed) }
    /// Animation second at which the tail has arrived as well.
    var collected: Double {
        Self.emergence + Double((course.length + parameters.length) / parameters.speed)
    }
    /// Animation second at which a drop leaves the path end.
    var release: Double { collected + Self.forming }
    /// Seconds a released drop needs at most. It does not depend on the flow speed.
    var fallTime: Double {
        guard let drip else { return 0 }
        return sqrt(Double(drip.distance) / Double(WSSSlimePrototype.fallCoefficient))
    }
    private var drip: Drip? { parameters.drip }
    /// Animation second after which nothing of a segment is left.
    var lifetime: Double {
        if parameters.drain != nil, drip == nil { return collected }
        return drip == nil ? collected + Self.shrinking : release + max(fallTime, Self.residue)
    }
    /// How long a segment counts as one under way on the path.
    var active: Double { drip == nil ? lifetime : release + Self.residue }
    /// The longest time one event occupies one of the eight places of a layer,
    /// under way or falling.
    var budgetWindow: Double { max(active, fallTime) }
    /// One segment followed by a pause, repeated without end. Zero at speed zero,
    /// which shows one resting segment instead.
    var cycle: Double {
        parameters.speed > 0 ? lifetime + Self.pause : 0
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
            : restingHead ?? (length + min(parameters.length, length)) / 2
        let head = min(travel, length)
        let tail = min(max(travel - parameters.length, 0), length)
        // A drain lets the material run out; nothing collects at the path end.
        let drain = drip == nil ? parameters.drain : nil
        let gathered = drain != nil ? 0 : min(max(travel - length, 0), parameters.length)
        // With a drop the collected material does not contract.
        let shrink =
            moving && drip == nil && drain == nil ? Float((t - collected) / Self.shrinking) : 0
        let visibility =
            WSSSlimePrototype.ramp(Float(t) / 0.15)
            * (1 - WSSSlimePrototype.ramp((shrink - 0.6) / 0.4))
        let visible = head - tail

        if moving, let drip, t >= collected {
            // The drop keeps the size factor of the end it leaves.
            let scale = course.scale(at: length)
            var local = drip
            local.diameter *= scale
            var frame = dripFrame(
                after: t - collected, drip: local,
                collected: radius * parameters.headBulge
                    * (1 + 0.6 * WSSSlimePrototype.ramp(parameters.length / (6 * width))) * scale)
            if let warp = course.warp {
                for index in frame.capsules.indices {
                    apply(scale, of: warp, to: &frame.capsules[index])
                }
            }
            return frame
        }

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
            if let drain { r *= drain.factor(at: s, length: length, width: width) }
            if gathered > 0 {
                let near = 1 - WSSSlimePrototype.ramp((length - s) / max(1, 3 * collectionSize))
                r += max(0, collectionSize - r) * collecting * near
                // The remaining tail contracts together with the collected material.
                r *= contract
            }
            let point = course.sample(at: s)
            let scale = course.scale(at: s)
            let position =
                point.position + SIMD2(-point.tangent.y, point.tangent.x) * (sway * scale)
            return SIMD4(position.x, position.y, max(0, r) * scale, material)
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
            if visible <= 0.001 { start.z = beadSize * course.scale(at: 0) }
            capsules.append(.init(a: start, b: start))
        }
        // Variant B: material collects at the end, then contracts.
        if gathered > 0 {
            var end = body(length)
            if visible <= 0.001 { end.z = collectionSize * course.scale(at: length) }
            capsules.append(.init(a: end, b: end))
        }
        if let warp = course.warp {
            for index in capsules.indices {
                let c = capsules[index]
                apply(
                    (course.scale(at: travel - c.a.w) + course.scale(at: travel - c.b.w)) / 2,
                    of: warp, to: &capsules[index])
            }
        }
        return Frame(
            capsules: capsules, visibility: visibility, head: head, tail: tail,
            gathered: gathered, travel: travel)
    }

    /// Material look and merge width of a piece with this size factor.
    private func apply(_ factor: Float, of warp: Warp, to capsule: inout Capsule) {
        capsule.fade.z = parameters.attenuatesMaterial ? 1 : 1 / factor
        capsule.fade.w = factor / warp.largest
    }

    /// Where a released drop is: all lengths in scene pixels from the path end.
    struct DripFall {
        /// Center at release.
        let offset: Float
        /// Way the center can still fall, and its part already fallen.
        let travel: Float
        let fallen: Float
        let visibility: Float
        /// Half width of the rounded drop; its tail trails behind within it.
        let radius: Float
    }

    /// The fall law of a drop `age` seconds after its release, shared by drawing
    /// and drop events.
    static func dripFall(_ drip: Drip, age: Float) -> DripFall {
        // Center of the drop at release, measured from the path end.
        let offset = min(drip.diameter / 2 * 2.6, drip.distance * 0.35)
        let travel = drip.distance - offset
        let fallen = min(travel, WSSSlimePrototype.fallCoefficient * age * age)
        let fade = min(42, travel * (42.0 / 147.0))
        return DripFall(
            offset: offset, travel: travel, fallen: fallen,
            visibility: fallen < travel
                ? 1 - WSSSlimePrototype.ramp((fallen - (travel - fade)) / fade) : 0,
            radius: drip.diameter / 2 * (1 - 0.08 * WSSSlimePrototype.ramp(fallen / 90)))
    }

    /// The collected material turns into a drop that falls. Everything of one
    /// event stays in one frame, so that its parts never add opacity.
    private func dripFrame(after time: Double, drip: Drip, collected size: Float) -> Frame {
        // The path end itself: the collected material sits exactly there.
        let end = course.sample(at: course.length).position
        let radius = drip.diameter / 2
        let ramp = WSSSlimePrototype.ramp
        let offset = Self.dripFall(drip, age: 0).offset
        // What stays at the path end when the drop lets go.
        let stump = 0.4 * radius
        func piece(_ a: SIMD2<Float>, _ ar: Float, _ b: SIMD2<Float>, _ br: Float) -> Capsule {
            .init(a: SIMD4(a.x, a.y, ar, 0), b: SIMD4(b.x, b.y, br, 0))
        }
        // Chains of closely spaced round pieces, so that thread and drop are
        // smooth surfaces without joints.
        var capsules: [Capsule] = []
        func chain(
            _ from: SIMD2<Float>, _ to: SIMD2<Float>, steps: Int, radius: (Float) -> Float
        ) {
            var previous = (from, radius(0))
            for index in 1...steps {
                let x = Float(index) / Float(steps)
                let next = (from + (to - from) * x, radius(x))
                if previous.1 > 0.05 || next.1 > 0.05 {
                    capsules.append(piece(previous.0, previous.1, next.0, next.1))
                }
                previous = next
            }
        }
        // A rounded nose at `center` and a slimmer end `tail` pixels behind it.
        // Without a tail it is a circle of radius `wide`.
        func teardrop(_ center: SIMD2<Float>, wide: Float, tail: Float) {
            // The nose is a piece of its own: a tapered piece beside it would
            // notch its flanks.
            capsules.append(piece(center, wide, center, wide))
            guard tail > 0.01 else { return }
            chain(center, center - drip.down * tail, steps: 8) { x in
                max(0, wide - 0.55 * tail * x)
            }
        }
        // Tail of a drop at release and in full fall.
        let tailAtRelease = 1.05 * radius
        var visibility: Float = 1
        var freeDrop: Int?
        if time < Self.forming {
            let f = ramp(Float(time / Self.forming))
            let root = size + (stump - size) * ramp(Float(time / Self.forming) * 1.25)
            let wide = size + (radius - size) * f
            let center = offset * f
            capsules.append(piece(end, root, end, root))
            // One surface from the path end to the drop. It draws out as a whole
            // while both ends still overlap, so that no seam shows between them,
            // then narrows into a thread that parts before the release.
            if center > 0.01 {
                let separation = center / max(0.001, root + wide)
                let pinch = 0.85 * ramp((separation - 1) / 0.5)
                let present = 1 - ramp((f - 0.82) / 0.18)
                chain(end, end + drip.down * center, steps: 28) { x in
                    (root + (wide - root) * x) * (1 - pinch * sin(.pi * x)) * present
                }
            }
            // The trailing end of the drop grows once there is room for it.
            let room = max(0, center - root - 0.6 * wide)
            teardrop(
                end + drip.down * center, wide: wide,
                tail: min(tailAtRelease * f, room * (1 + ramp((f - 0.8) / 0.2))))
        } else {
            let age = Float(time - Self.forming)
            let fall = Self.dripFall(drip, age: age)
            let fallen = fall.fallen
            let travel = fall.travel
            let rest = stump * (1 - ramp(age / Float(Self.residue)))
            if rest > 0.05 { capsules.append(piece(end, rest, end, rest)) }
            if fallen < travel {
                // The tail draws in while the drop falls.
                let settled = ramp(fallen / 90)
                freeDrop = capsules.count
                teardrop(
                    end + drip.down * (offset + fallen), wide: fall.radius,
                    tail: tailAtRelease * (1 - 0.45 * settled))
                visibility = fall.visibility
            }
            if capsules.isEmpty { visibility = 0 }
        }
        return Frame(
            capsules: capsules, visibility: visibility, head: course.length,
            tail: course.length, gathered: parameters.length, travel: course.length,
            dropped: true, freeDrop: freeDrop)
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
