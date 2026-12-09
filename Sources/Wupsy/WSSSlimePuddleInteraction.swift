import Foundation
import simd

/// How a source treats one of its drops that a puddle takes.
enum WSSSlimePuddleTake: Equatable {
    /// Still above the puddle: drawn by its source, without fading.
    case approaching
    /// Drawn by the puddle from now on.
    case taken
}

/// Automatic hits of the falling Slime drops on the puddles of a scene, and the
/// taking up of the hit drops. Everything follows from the scene time and the
/// stored values; nothing is remembered between frames.
///
/// A puddle takes drops of sources drawn above it. For a surface flow under
/// depth control the sides decide instead: a puddle below the target image is
/// behind, above it in front, and only equal sides meet.
///
/// A puddle draws a hit drop from the moment it first reaches its material, when
/// nothing overlaps yet; so the change of the drawing step shows nowhere, and
/// from then on drop and puddle share one coverage.
struct WSSSlimePuddleInteraction {
    /// Seconds a drop sinks, and the shorter absorption over budget.
    static let sinking: Double = 0.3
    static let absorption: Double = 0.15
    /// At most three drops per puddle and tenth of a second sink fully, so that
    /// at most twelve sink at once.
    static let raster: Double = 0.1
    static let dropsPerRaster = 3
    static let maximumSinking = 12
    /// Waves: the first impact of each raster, for this long. A wave displaced by
    /// eight newer ones fades, so that at most twelve show.
    static let waveLifetime: Double = 2
    static let displacedFade: Double = 0.3
    static let regularWaves = 8
    static let maximumWaves = 12

    struct Puddle {
        /// Scene layer index.
        let layer: Int
        let configuration: WSSSlimePuddleConfiguration
        let center: SIMD2<Float>
        let axisX: SIMD2<Float>
        let axisY: SIMD2<Float>
        let size: SIMD2<Float>
        let surface: WSSSlimePuddlePrepared
        let low: SIMD2<Float>
        let high: SIMD2<Float>

        /// Position in the puddle's rectangle with Y down, from the scene's Y up.
        func local(_ scene: SIMD2<Float>) -> SIMD2<Float> {
            let offset = scene - center
            return SIMD2(
                simd_dot(offset, axisX) + size.x / 2, size.y / 2 - simd_dot(offset, axisY))
        }
    }

    struct Hit: Equatable {
        /// Index into `puddles`.
        let puddle: Int
        /// Ways of the drop center from the release: where its material stretch
        /// begins, where it sinks in and where it is when sinking begins.
        let entry: Float
        let point: Float
        let contact: Float
        let handover: Double
        let contactTime: Double
        /// Scene pixels per second at contact.
        let speed: Float
    }

    /// One drop a puddle draws. Positions are scene pixels with Y down.
    struct Taken: Equatable {
        /// Center of the drop and the axes its drawing is shaded in.
        var center: SIMD2<Float>
        var across: SIMD2<Float>
        var along: SIMD2<Float>
        /// Half width and half length of an ellipse, or nil capsules.
        var radii: SIMD2<Float>
        /// A surface flow drop as its capsules, relative to the center.
        var capsules: [WSSSlimeFlow.Capsule]
        /// Flattening while sinking.
        var squash = SIMD2<Float>(1, 1)
        /// Progress 0…1 of sinking; zero while falling.
        var sinking: Float = 0
        /// Only a fully sinking drop lets the puddle contour reach towards it.
        var merges = false
        var visibility: Float = 1
        let material: WSSSlimeDropSources.Material
    }

    /// One impact's reaction on a puddle.
    struct Wave: Equatable {
        /// Position in the puddle's rectangle, Y down.
        var local: SIMD2<Float>
        var start: Double
        var age: Float
        /// Includes the puddle's strength and a displaced wave's fade.
        var strength: Float
        var radius: Float
        var area: UInt8
        /// Stable identity of the impact and its strength before any fade; for
        /// effects derived from it.
        var impact: UInt64 = 0
        var impulse: Float = 0
    }

    struct Frame: Equatable {
        /// By scene layer index of the puddle.
        var waves: [Int: [Wave]] = [:]
        /// By scene layer index of the source, then event.
        var takes: [Int: [UInt64: WSSSlimePuddleTake]] = [:]
        /// By scene layer index of the puddle.
        var drops: [Int: [Taken]] = [:]
        var sinking: [Int: Int] = [:]
    }

    let sources: WSSSlimeDropSources
    let puddles: [Puddle]
    private let canvasHeight: Float
    /// Puddles each source can reach at all, by index.
    private let candidates: [[Int]]
    /// How far back a drop matters: it may still be sinking, or its wave showing.
    /// A contact never lies after the end of its drop's fall.
    private let window: Double

    /// Nil where no drop of the scene can ever reach a puddle.
    init?(scene: WSSScene, surfaces: [Int: WSSSlimePuddlePrepared]) throws {
        guard !surfaces.isEmpty else { return nil }
        var puddles: [Puddle] = []
        for index in surfaces.keys.sorted() {
            guard case .slimePuddle(let layer) = scene.layers[index], layer.visible,
                layer.configuration.opacity > 0, let surface = surfaces[index]
            else { continue }
            let transform = try layer.nativeTransform()
            let x = simd_normalize(transform.axisX)
            let y = simd_normalize(transform.axisY)
            let size = layer.size
            let extent = simd_abs(x) * (size.x / 2) + simd_abs(y) * (size.y / 2)
            puddles.append(
                Puddle(
                    layer: index, configuration: layer.configuration, center: transform.center,
                    axisX: x, axisY: y, size: size, surface: surface,
                    low: transform.center - extent, high: transform.center + extent))
        }
        guard !puddles.isEmpty else { return nil }
        let sources = try WSSSlimeDropSources(scene: scene)
        let candidates = sources.sources.map { source -> [Int] in
            // A source with a target falls into that puddle alone. Where its link takes no
            // effect (no plan), it falls into none, and never into another one.
            if let plan = source.targetPlan {
                return puddles.indices.filter { puddles[$0].layer == plan.puddleLayer }
            }
            if source.linked { return [] }
            return puddles.indices.filter { index in
                let puddle = puddles[index]
                guard Self.meets(puddle: puddle.layer, source: source) else { return false }
                return puddle.low.x <= source.bounds.high.x && puddle.high.x >= source.bounds.low.x
                    && puddle.low.y <= source.bounds.high.y && puddle.high.y >= source.bounds.low.y
            }
        }
        guard candidates.contains(where: { !$0.isEmpty }) else { return nil }
        window =
            puddles.contains { $0.configuration.impactReactions }
            ? Self.waveLifetime + Self.displacedFade + 2 * Self.raster
            : Self.sinking + 2 * Self.raster
        self.sources = sources
        self.puddles = puddles
        self.candidates = candidates
        canvasHeight = Float(scene.height)
    }

    /// The drawing order rule. Layers draw in their order, so a smaller index
    /// lies below.
    static func meets(puddle: Int, source: WSSSlimeDropSources.Source) -> Bool {
        if let depth = source.depth { return (puddle > depth.target) == depth.inFront }
        return puddle < source.layer
    }

    // MARK: Hits

    /// The one puddle that takes a drop: the first material along its path within
    /// its fall distance, the upper puddle where two begin alike.
    func hit(_ drop: WSSSlimeDrop) -> Hit? {
        if sources.sources[drop.source].targetPlan != nil { return plannedHit(drop) }
        var best: (puddle: Int, stretch: WSSSlimePuddleStretch, point: Float)?
        for index in candidates[drop.source] {
            let puddle = puddles[index]
            // The path has to come near the rectangle at all.
            let end = drop.origin + drop.direction * drop.distance
            let margin = drop.diameter
            guard simd_reduce_min(simd_max(drop.origin, end) - puddle.low) >= -margin,
                simd_reduce_min(puddle.high - simd_min(drop.origin, end)) >= -margin
            else { continue }
            let reach = drop.distance + simd_length(puddle.size)
            guard
                let stretch = WSSSlimePuddleStretch.first(
                    diameter: drop.diameter, limit: drop.distance, end: reach,
                    distance: {
                        puddle.surface.signedDistance(
                            at: puddle.local(drop.origin + drop.direction * $0))
                    })
            else { continue }
            // Near the middle of the stretch, with a seeded scatter.
            let length = stretch.exit - stretch.entry
            // Further formations scatter on their own.
            let (formation, number) = WSSSlimeFormation.split(drop.event)
            let sample = WSSSlimePuddleOutline.random(
                puddle.configuration.seed,
                (number << 8 | UInt64(drop.source & 0xFF))
                    &+ UInt64(formation) &* 0x9E37_79B9_7F4A_7C15)
            let depth = length * (0.5 + 0.3 * (Float(sample) - 0.5))
            let point = min(stretch.entry + depth, drop.distance)
            // Cut short by the fall distance, there has to be material enough.
            guard
                point >= stretch.entry + depth
                    || point - stretch.entry >= min(length, drop.diameter * 0.25) / 2,
                puddle.surface.signedDistance(
                    at: puddle.local(drop.origin + drop.direction * point)) < 0
            else { continue }
            if let current = best {
                let first = stretch.entry < current.stretch.entry - 0.5
                let upper =
                    abs(stretch.entry - current.stretch.entry) <= 0.5
                    && puddle.layer > puddles[current.puddle].layer
                guard first || upper else { continue }
            }
            best = (index, stretch, point)
        }
        guard let best else { return nil }
        return finish(
            drop, puddle: best.puddle, entry: best.stretch.entry, point: best.point)
    }

    /// A drop of a source with a target plan: the point is the plan's, anywhere in
    /// the material along the line, and always on the one target puddle.
    private func plannedHit(_ drop: WSSSlimeDrop) -> Hit? {
        guard let index = candidates[drop.source].first,
            let planned = sources.plannedTarget(for: drop), planned.point > 0,
            planned.point <= drop.distance
        else { return nil }
        let puddle = puddles[index]
        guard
            puddle.surface.signedDistance(
                at: puddle.local(drop.origin + drop.direction * planned.point)) < 0
        else { return nil }
        return finish(drop, puddle: index, entry: max(0, planned.entry), point: planned.point)
    }

    /// Contact, hand over and speed of a drop that sinks in at `point`.
    private func finish(_ drop: WSSSlimeDrop, puddle bestPuddle: Int, entry: Float, point: Float)
        -> Hit?
    {
        // The leading end dips slightly past the point when sinking begins.
        var contact = point
        var length: Float = 0
        for _ in 0..<4 {
            guard let time = drop.time(atFallen: contact),
                let state = sources.state(of: drop, at: time)
            else { return nil }
            length = state.radii.y
            contact = max(0, point - 0.6 * length)
        }
        guard let contactTime = drop.time(atFallen: contact) else { return nil }
        // The first moment anything of the drop could touch material.
        let puddle = puddles[bestPuddle]
        let reach = max(length, drop.diameter / 2) + 1.5
        var way: Float = 0
        while way < contact {
            let distance = puddle.surface.signedDistance(
                at: puddle.local(drop.origin + drop.direction * way))
            if distance <= reach { break }
            way += max(0.5, (distance - reach) * 0.8)
        }
        guard let handover = drop.time(atFallen: min(way, contact)) else { return nil }
        return Hit(
            puddle: bestPuddle, entry: entry, point: point, contact: contact,
            handover: handover, contactTime: contactTime,
            speed: 2 * drop.acceleration * Float(contactTime - drop.release))
    }

    /// Reaction strength from drop size and impact speed, bounded.
    static func strength(diameter: Float, speed: Float) -> Float {
        let size = pow(max(0, diameter) / 28, 1.5)
        let velocity = (max(0, speed) / 450).squareRoot()
        return simd_clamp(size * velocity, 0.35, 1.5)
    }

    // MARK: Frame

    func frame(at time: Double) -> Frame {
        var result = Frame()
        guard time.isFinite, time >= 0 else { return result }
        // One query for every puddle: falling drops, and those that may still
        // be sinking.
        let drops = sources.drops(from: max(0, time - window), to: time)
        var hits: [(drop: WSSSlimeDrop, hit: Hit)] = []
        for drop in drops {
            if let hit = hit(drop) { hits.append((drop, hit)) }
        }
        // Impacts so far in their fixed order decide the budget of each puddle.
        var order = hits.indices.filter { hits[$0].hit.contactTime <= time }
        order.sort {
            let a = hits[$0]
            let b = hits[$1]
            return (a.hit.contactTime, a.drop.source, a.drop.event)
                < (b.hit.contactTime, b.drop.source, b.drop.event)
        }
        var full = Set<Int>()
        var waves: [Int: [Wave]] = [:]
        var counts: [Int: (raster: Int, taken: Int)] = [:]
        for index in order {
            let hit = hits[index].hit
            let raster = Int(min(1e15, (hit.contactTime / Self.raster).rounded(.down)))
            var count = counts[hit.puddle] ?? (raster, 0)
            if count.raster != raster { count = (raster, 0) }
            // One wave per raster. Taking a drop does not depend on it.
            let puddle = puddles[hit.puddle]
            if count.taken == 0, puddle.configuration.impactReactions {
                let drop = hits[index].drop
                let local = puddle.local(drop.origin + drop.direction * hit.point)
                let strength =
                    Self.strength(diameter: drop.diameter, speed: hit.speed)
                    * puddle.configuration.reactionStrength
                // The event names the formation too; the layer names the source.
                let impact =
                    (drop.event &* 0x9E37_79B9_7F4A_7C15)
                    ^ UInt64(sources.sources[drop.source].layer) << 32
                    ^ UInt64(puddle.configuration.seed)
                waves[hit.puddle, default: []].append(
                    Wave(
                        local: local, start: hit.contactTime,
                        age: Float(time - hit.contactTime), strength: strength,
                        radius: drop.diameter / 2, area: puddle.surface.area(at: local),
                        impact: impact, impulse: strength))
            }
            if count.taken < Self.dropsPerRaster {
                count.taken += 1
                full.insert(index)
            }
            counts[hit.puddle] = count
        }
        for (index, all) in waves {
            var shown: [Wave] = []
            for (i, wave) in all.enumerated() where Double(wave.age) < Self.waveLifetime {
                var wave = wave
                if i + Self.regularWaves < all.count {
                    let displaced = all[i + Self.regularWaves].start
                    wave.strength *= max(0, 1 - Float((time - displaced) / Self.displacedFade))
                }
                if wave.strength > 0 { shown.append(wave) }
            }
            if !shown.isEmpty { result.waves[puddles[index].layer] = shown }
        }
        for (index, entry) in hits.enumerated() {
            let (drop, hit) = entry
            let source = sources.sources[drop.source]
            if time < hit.handover {
                result.takes[source.layer, default: [:]][drop.event] = .approaching
                continue
            }
            // A source draws its drop only until the end of the fall.
            if time <= drop.end + Self.raster {
                result.takes[source.layer, default: [:]][drop.event] = .taken
            }
            let puddle = puddles[hit.puddle].layer
            if time < hit.contactTime {
                if let taken = taken(drop, at: time) {
                    result.drops[puddle, default: []].append(taken)
                }
                continue
            }
            let since = time - hit.contactTime
            let fully = full.contains(index)
            let length = fully ? Self.sinking : Self.absorption
            guard since < length, var taken = taken(drop, at: hit.contactTime) else { continue }
            // Decelerates from the falling speed down to the impact point.
            let way = max(0, hit.point - hit.contact)
            let duration = Double(simd_clamp(2 * way / max(hit.speed, 1), 0.05, 0.25))
            let m = Float(min(1, since / duration))
            let down = SIMD2(drop.direction.x, -drop.direction.y)
            taken.center += down * way * (1 - (1 - m) * (1 - m))
            let s = Float(since / length)
            let squash = WSSSlimePrototype.ramp(s * 2)
            let start: Float = fully ? 0.45 : 0.3
            let gone = 1 - WSSSlimePrototype.ramp((s - start) / (1 - start))
            taken.squash = SIMD2(1 + 0.5 * squash, 1 - 0.5 * squash) * gone
            let fading: Float = fully ? 0.8 : 0.6
            taken.visibility = 1 - WSSSlimePrototype.ramp((s - fading) / (1 - fading))
            taken.sinking = max(s, 1e-4)
            taken.merges = fully
            result.drops[puddle, default: []].append(taken)
            if fully { result.sinking[puddle, default: 0] += 1 }
        }
        return result
    }

    /// A falling drop exactly as its source draws it.
    private func taken(_ drop: WSSSlimeDrop, at time: Double) -> Taken? {
        guard let state = sources.state(of: drop, at: time) else { return nil }
        let center = SIMD2(state.center.x, canvasHeight - state.center.y)
        let along = SIMD2(drop.direction.x, -drop.direction.y)
        let material = sources.sources[drop.source].material
        guard sources.sources[drop.source].mode == .surfaceFlow else {
            // The filament drawing shades in its own axes: across, then down.
            return Taken(
                center: center, across: SIMD2(along.y, -along.x), along: along,
                radii: state.radii, capsules: [], material: material)
        }
        let capsules = sources.freeDrop(of: drop, at: time).map { capsule in
            var local = capsule
            local.a -= SIMD4(center.x, center.y, 0, 0)
            local.b -= SIMD4(center.x, center.y, 0, 0)
            return local
        }
        guard !capsules.isEmpty else { return nil }
        return Taken(
            center: center, across: SIMD2(1, 0), along: along, radii: state.radii,
            capsules: capsules, material: material)
    }
}
