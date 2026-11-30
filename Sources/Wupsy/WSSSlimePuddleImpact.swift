import Foundation
import simd

/// Direct drops falling onto one prepared puddle, for the debug prototype of
/// phase 5.1 B. Everything follows from the scene time and fixed event values;
/// nothing is remembered between frames. Scene coordinates have Y down.
struct WSSSlimePuddleImpact {
    typealias Prototype = WSSSlimePrototype

    /// Seconds a wave exists, the fade of a displaced wave and the sinking time.
    static let waveLifetime: Double = 2.0
    static let displacedFade: Double = 0.3
    static let sinking: Double = 0.3
    /// Seconds in which a drop over budget disappears at its contact.
    static let absorption: Double = 0.15
    /// Provisional budgets per puddle.
    static let raster: Double = 0.1
    static let dropsPerRaster = 3
    static let regularWaves = 8
    static let maximumWaves = 12
    static let maximumSinking = 12
    /// The prototype canvas shows the Slime drawing at twice its size.
    static let scale: Float = 2

    struct Source: Equatable {
        var origin: SIMD2<Float>
        /// Fall direction, a unit vector.
        var direction = SIMD2<Float>(0, 1)
        var diameter: Float = 28
        /// The existing maximum fall distance from the origin, never extended.
        var distance: Float = 320
        var period: Double = 2.6
        var phase: Double = 0
        /// Seeded shift of each start; nil uses a quarter period, at most 0.3 s.
        var jitter: Double?

        var shift: Double { jitter ?? min(0.3, period * 0.25) }
    }

    struct Placement: Equatable {
        var center: SIMD2<Float>
        /// The puddle rectangle in scene pixels, without rotation.
        var size: SIMD2<Float>
        var rotation: Float = 0

        func rotated(_ v: SIMD2<Float>, by angle: Float) -> SIMD2<Float> {
            SIMD2(cos(angle) * v.x - sin(angle) * v.y, sin(angle) * v.x + cos(angle) * v.y)
        }

        func local(_ scene: SIMD2<Float>) -> SIMD2<Float> {
            rotated(scene - center, by: -rotation) + size / 2
        }

        func scene(_ local: SIMD2<Float>) -> SIMD2<Float> {
            center + rotated(local - size / 2, by: rotation)
        }
    }

    enum ImpactPoint: String, CaseIterable {
        /// Near the middle of the first wide enough stretch of material.
        case inside
        /// Just behind the contour where the path enters.
        case edge
    }

    /// What happens to a hit drop over the budget. Waves and sinking drops keep
    /// their budgets in every case.
    enum Overflow: String, CaseIterable {
        /// Flattens, takes over the puddle material and is gone shortly.
        case absorb
        /// Only fades at the impact point, for comparison.
        case fade
        /// Falls on through the puddle, the behaviour of 5.1 B.
        case through
    }

    /// Where one source meets the puddle, as distances along its path.
    struct Target: Equatable {
        let entry: Float
        let exit: Float
    }

    struct Hit: Equatable {
        /// Distance along the path from the origin.
        let travel: Float
        let local: SIMD2<Float>
        let label: UInt8
    }

    struct Drop: Equatable {
        var center: SIMD2<Float>
        var direction: SIMD2<Float>
        /// Half width and half length.
        var radii: SIMD2<Float>
        var visibility: Float
        /// Progress 0…1 of sinking into the puddle; zero while falling.
        var sinking: Float = 0
        /// Only a fully taken drop lets the puddle contour reach towards it.
        var merges = false
    }

    struct Wave: Equatable {
        var local: SIMD2<Float>
        var start: Double
        var age: Float
        var strength: Float
        var radius: Float
        var label: UInt8
        /// Below one only for a wave displaced by newer ones.
        var fade: Float = 1
    }

    struct Frame: Equatable {
        var drops: [Drop] = []
        var waves: [Wave] = []
        var sinking = 0
        /// Visible drops that hit while over the budget.
        var overBudget = 0
        /// Events looked at for this time and the impacts among them so far.
        var events = 0
        var impacts = 0
    }

    let sources: [Source]
    let placement: Placement
    let point: ImpactPoint
    var overflow = Overflow.absorb
    var seed: UInt32 = 7
    let targets: [Target?]
    private let field: WSSSlimePuddleField
    /// One byte per texel: the connected area, spread a little beyond its contour.
    let labels: [UInt8]

    init(
        field: WSSSlimePuddleField, labels: [UInt8], placement: Placement, sources: [Source],
        point: ImpactPoint = .inside, seed: UInt32 = 7
    ) {
        self.field = field
        self.labels = labels
        self.placement = placement
        self.sources = sources
        self.point = point
        self.seed = seed
        targets = sources.map { Self.target($0, placement: placement, field: field) }
    }

    /// The first stretch of material along the path that is long enough for this
    /// drop. Holes, bays and gaps separate stretches; the rectangle does not count.
    static func target(
        _ source: Source, placement: Placement, field: WSSSlimePuddleField
    ) -> Target? {
        // Far enough to see the whole stretch that starts within the fall distance.
        return firstStretch(
            diameter: source.diameter, limit: source.distance,
            end: source.distance + simd_length(placement.size)
        ) {
            field.signedDistance(at: placement.local(source.origin + source.direction * $0))
        }
    }

    /// The first stretch of material along a path that starts within `limit` and
    /// is at least a quarter of the drop diameter long, at least two pixels.
    /// `distance` is the signed distance to the material after a way.
    static func firstStretch(
        diameter: Float, limit: Float, end: Float, distance: (Float) -> Float
    ) -> Target? {
        /// The contour between an outside and an inside position.
        func contour(_ outside: Float, _ inside: Float) -> Float {
            var a = outside
            var b = inside
            for _ in 0..<12 {
                let m = (a + b) / 2
                if distance(m) < 0 { b = m } else { a = m }
            }
            return b
        }
        let minimum = max(2, diameter * 0.25)
        var s: Float = 0
        var previous: Float = 0
        var entry: Float?
        var wasInside = distance(0) < 0
        // A path starting on the material has not arrived from outside.
        while s <= end {
            let value = distance(s)
            let inside = value < 0
            if inside, !wasInside { entry = contour(previous, s) }
            if !inside, wasInside, let start = entry {
                let exit = contour(s, previous)
                if exit - start >= minimum {
                    return start < limit ? Target(entry: start, exit: exit) : nil
                }
                entry = nil
            }
            wasInside = inside
            previous = s
            // The distance to the contour is a safe step, at least half a pixel.
            s += max(0.5, abs(value) * 0.8)
        }
        return nil
    }

    private func random(_ source: Int, _ event: Int, _ salt: UInt64) -> Float {
        Float(
            WSSSlimePuddleOutline.random(
                seed, (UInt64(source) << 40 | UInt64(event) << 4 | salt) &+ 1000))
    }

    /// The impact of one event, nil without material within the fall distance.
    func hit(source index: Int, event: Int) -> Hit? {
        guard let target = targets[index] else { return nil }
        let source = sources[index]
        let length = target.exit - target.entry
        let jitter = random(index, event, 1) - 0.5
        let depth: Float
        switch point {
        case .inside: depth = length * (0.5 + 0.3 * jitter)
        case .edge: depth = min(source.diameter * (0.35 + 0.1 * jitter), length / 2)
        }
        let travel = min(target.entry + depth, source.distance)
        // Cut short by the fall distance, there has to be material enough.
        guard travel - target.entry >= min(length, source.diameter * 0.25) / 2 else { return nil }
        let local = placement.local(source.origin + source.direction * travel)
        guard field.signedDistance(at: local) < 0 else { return nil }
        return Hit(travel: travel, local: local, label: labels[field.index(at: local)])
    }

    // MARK: Motion

    private func configuration(_ source: Source) -> WSSSlimeConfiguration {
        var configuration = WSSSlimeConfiguration()
        configuration.dropSize = source.diameter / Self.scale
        configuration.distance = source.distance / Self.scale
        return configuration
    }

    /// The existing direct drop, `age` seconds after its event began.
    private func motion(_ source: Source, age: Double) -> (
        center: Float, radii: SIMD2<Float>, visibility: Float, fall: Float
    ) {
        let configuration = configuration(source)
        let offset = configuration.dropSize * 0.4
        let frame = Prototype.directFrame(
            phase: age, fallAge: max(0, age - Prototype.directRelease),
            configuration: configuration, releaseOffset: offset, longitudinalScale: 1)
        let center = frame.drop.y - Prototype.anchor.y
        return (
            center * Self.scale, SIMD2(frame.drop.z, frame.drop.w) * Self.scale, frame.visibility,
            (center - offset) * Self.scale
        )
    }

    /// Seconds from the event's beginning to its contact, and where the drop's
    /// center is then. The leading end dips slightly past the impact point.
    func contact(_ source: Source, hit: Hit) -> (age: Double, center: Float, speed: Float) {
        let configuration = configuration(source)
        let offset = configuration.dropSize * 0.4 * Self.scale
        let acceleration = Prototype.fallCoefficient * Self.scale
        // The length grows with the fallen way; a few steps settle it.
        var center = hit.travel
        var fallen: Float = 0
        for _ in 0..<4 {
            fallen = max(0, center - offset)
            let age = Prototype.directRelease + Double((fallen / acceleration).squareRoot())
            center = max(offset, hit.travel - 0.6 * motion(source, age: age).radii.y)
        }
        fallen = max(0, center - offset)
        let time = (fallen / acceleration).squareRoot()
        return (Prototype.directRelease + Double(time), center, 2 * acceleration * time)
    }

    /// Bounded reaction strength from drop size and impact speed.
    static func strength(diameter: Float, speed: Float) -> Float {
        let size = pow(max(0, diameter) / 28, 1.5)
        let velocity = (max(0, speed) / 450).squareRoot()
        return simd_clamp(size * velocity, 0.35, 1.5)
    }

    private struct Event {
        let source: Int
        let index: Int
        let start: Double
        let hit: Hit?
        let contact: (age: Double, center: Float, speed: Float)?
    }

    /// Events that can still show anything or count towards a budget.
    private func events(at time: Double) -> [Event] {
        var result: [Event] = []
        for (index, source) in sources.enumerated() {
            let longest =
                Prototype.directRelease
                + Double(
                    (source.distance / (Prototype.fallCoefficient * Self.scale)).squareRoot())
            let horizon = longest + Self.waveLifetime + Self.displacedFade + 2 * Self.raster
            let jitter = source.shift
            let first = max(
                0, Int(((time - horizon - source.phase) / source.period).rounded(.down)))
            let last = Int(((time - source.phase) / source.period).rounded(.down)) + 1
            guard last >= first else { continue }
            for event in first...last {
                let start =
                    source.phase + Double(event) * source.period + Double(random(index, event, 2))
                    * jitter
                guard start <= time else { continue }
                let hit = hit(source: index, event: event)
                result.append(
                    Event(
                        source: index, index: event, start: start, hit: hit,
                        contact: hit.map { contact(source, hit: $0) }))
            }
        }
        return result
    }

    func frame(at time: Double) -> Frame {
        var frame = Frame()
        guard time.isFinite, time >= 0 else { return frame }
        let events = events(at: time)
        frame.events = events.count
        // Impacts so far, in their fixed order, decide the budgets.
        let impacts = events.indices.compactMap { i -> (time: Double, event: Int)? in
            guard let contact = events[i].contact else { return nil }
            let at = events[i].start + contact.age
            return at <= time ? (at, i) : nil
        }.sorted {
            ($0.time, events[$0.event].source, events[$0.event].index)
                < ($1.time, events[$1.event].source, events[$1.event].index)
        }
        frame.impacts = impacts.count
        var accepted: [Int: Double] = [:]
        var waves: [Wave] = []
        var raster = Int.min
        var taken = 0
        for impact in impacts {
            let current = Int((impact.time / Self.raster).rounded(.down))
            if current != raster {
                raster = current
                taken = 0
            }
            guard taken < Self.dropsPerRaster else { continue }
            let event = events[impact.event]
            accepted[impact.event] = impact.time
            if taken == 0, let hit = event.hit, let contact = event.contact {
                let source = sources[event.source]
                waves.append(
                    Wave(
                        local: hit.local, start: impact.time, age: Float(time - impact.time),
                        strength: Self.strength(diameter: source.diameter, speed: contact.speed),
                        radius: source.diameter / 2, label: hit.label))
            }
            taken += 1
        }
        for (i, wave) in waves.enumerated() where Double(wave.age) < Self.waveLifetime {
            var wave = wave
            if i + Self.regularWaves < waves.count {
                let displaced = waves[i + Self.regularWaves].start
                wave.fade = max(0, 1 - Float((time - displaced) / Self.displacedFade))
            }
            if wave.fade > 0 { frame.waves.append(wave) }
        }

        let contacts = Dictionary(uniqueKeysWithValues: impacts.map { ($0.event, $0.time) })
        for (i, event) in events.enumerated().sorted(by: { $0.element.start < $1.element.start }) {
            let source = sources[event.source]
            let age = time - event.start
            let full = accepted[i] != nil
            if let at = contacts[i], full || overflow != .through, let hit = event.hit,
                let contact = event.contact
            {
                let since = time - at
                let length = full ? Self.sinking : Self.absorption
                guard since < length else { continue }
                let touching = motion(source, age: contact.age)
                // Decelerates from the impact speed down to the impact point.
                let way = max(0, hit.travel - contact.center)
                let duration = Double(simd_clamp(2 * way / max(contact.speed, 1), 0.05, 0.25))
                let m = Float(min(1, since / duration))
                let center = contact.center + way * (1 - (1 - m) * (1 - m))
                let s = Float(since / length)
                var drop = Drop(
                    center: source.origin + source.direction * center,
                    direction: source.direction, radii: touching.radii, visibility: 1)
                if full || overflow == .absorb {
                    let squash = Prototype.ramp(s * 2)
                    let start: Float = full ? 0.45 : 0.3
                    let gone = 1 - Prototype.ramp((s - start) / (1 - start))
                    drop.radii *= SIMD2(1 + 0.5 * squash, 1 - 0.5 * squash) * gone
                    let fading: Float = full ? 0.8 : 0.6
                    drop.visibility = 1 - Prototype.ramp((s - fading) / (1 - fading))
                    drop.sinking = max(s, 1e-4)
                    drop.merges = full
                } else {
                    drop.visibility = 1 - Prototype.ramp(s)
                }
                frame.drops.append(drop)
                if full { frame.sinking += 1 } else { frame.overBudget += 1 }
                continue
            }
            // A hit still ahead stays fully visible; others fall and fade as always.
            let value = motion(source, age: age)
            var visibility = value.visibility
            if let contact = event.contact, age < contact.age {
                visibility = Prototype.ramp(Float(age / Prototype.directRelease))
            } else if event.contact != nil, visibility > 0 {
                frame.overBudget += 1
            }
            guard visibility > 0, value.radii.x > 0.05 else { continue }
            frame.drops.append(
                Drop(
                    center: source.origin + source.direction * value.center,
                    direction: source.direction, radii: value.radii, visibility: visibility))
        }
        return frame
    }

    /// The first impact of a source at or after `time`, for the preview's pauses.
    func impactTime(source index: Int = 0, event: Int = 0) -> Double? {
        let source = sources[index]
        guard let hit = hit(source: index, event: event) else { return nil }
        return source.phase + Double(event) * source.period + Double(random(index, event, 2))
            * source.shift + contact(source, hit: hit).age
    }

    // MARK: Areas

    /// Connected areas of the field, numbered from one and spread by up to `reach`
    /// texels so that contour effects stay with their own area.
    static func labels(_ field: WSSSlimePuddleField, reach: Int = 14) -> [UInt8] {
        let width = field.width
        var labels = [UInt8](repeating: 0, count: field.distance.count)
        var next: UInt8 = 0
        var border: [Int] = []
        func neighbors(_ i: Int) -> [Int] {
            var result: [Int] = []
            if i % width > 0 { result.append(i - 1) }
            if i % width < width - 1 { result.append(i + 1) }
            if i >= width { result.append(i - width) }
            if i + width < labels.count { result.append(i + width) }
            return result
        }
        for start in labels.indices where labels[start] == 0 && field.distance[start] < 0 {
            next = next == 255 ? 255 : next + 1
            labels[start] = next
            var stack = [start]
            while let i = stack.popLast() {
                var edge = false
                for n in neighbors(i) {
                    if field.distance[n] >= 0 {
                        edge = true
                    } else if labels[n] == 0 {
                        labels[n] = next
                        stack.append(n)
                    }
                }
                if edge { border.append(i) }
            }
        }
        for _ in 0..<reach {
            var grown: [Int] = []
            for i in border {
                for n in neighbors(i) where labels[n] == 0 {
                    labels[n] = labels[i]
                    grown.append(n)
                }
            }
            border = grown
        }
        return labels
    }
}
