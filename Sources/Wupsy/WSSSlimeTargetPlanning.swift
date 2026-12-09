import Foundation
import simd

/// The target puddle of one linked drop source (direct drop or hanging filament), and
/// everything needed to pick an impact point for any event: a pure function of the
/// event number, the seeds and the geometry, without a state. The source drawing,
/// the drop events and the hit of the puddle all ask this one value, so they agree.
/// It is derived from the stored scene when resources are prepared and never stored.
final class WSSSlimeTargetPlan: Equatable, @unchecked Sendable {
    /// Where an event's drop sinks in, all ways in scene pixels along the fall
    /// line from the anchor (the source position of the event before the pad
    /// offset).
    struct Target: Equatable {
        let anchor: SIMD2<Float>
        let way: Float
        /// Where the material stretch of the point begins.
        let entry: Float
        /// 0 at the back (upper edge of the material in the scene), 1 in front.
        let depth: Float
        /// Factor on the drop diameter; 1 unless the plan has a perspective.
        let sizeFactor: Float
    }

    /// Impact points need at least this fraction of the drop radius to the contour.
    static let edgeFraction: Float = 0.6
    private static let golden = 0.618_033_988_749_894_9

    let perspective: Bool
    /// Scene layer index of the target puddle.
    let puddleLayer: Int
    let surface: WSSSlimePuddlePrepared
    let puddleCenter: SIMD2<Float>
    let puddleAxisX: SIMD2<Float>
    let puddleAxisY: SIMD2<Float>
    let puddleSize: SIMD2<Float>
    /// Source geometry in scene coordinates with Y up.
    let center: SIMD2<Float>
    let regionX: SIMD2<Float>
    let regionY: SIMD2<Float>
    let fall: SIMD2<Float>
    /// Pad half extent along the fall, to keep targets below the start.
    let padExtent: Float
    /// Furthest way along the fall lines that targets may have.
    let reach: Float
    /// Scene Y (up) of the lowest and highest material of the puddle.
    let low: Float
    let high: Float
    /// Size factor at the back, from the puddle's wave perspective.
    let backFactor: Float
    /// The point is chosen over the area first and the start follows from it (a spawn
    /// rectangle); a point source has the one fall line.
    let lateral: Bool
    /// Size of the spawn rectangle and the nominal drop diameter, for the table.
    let regionSize: SIMD2<Float>
    let nominalDiameter: Float
    /// The release geometry of a hanging filament, nil for a direct drop.
    let hang: Hanging?

    /// Where a hanging filament lets its drop go, relative to its anchor.
    struct Hanging {
        let release: WSSSlimePrototype.HangingRelease
        /// The gravity aligned axis the filament leans along.
        let axisX: SIMD2<Float>
    }

    init(
        perspective: Bool, puddleLayer: Int, surface: WSSSlimePuddlePrepared,
        puddleCenter: SIMD2<Float>, puddleAxisX: SIMD2<Float>, puddleAxisY: SIMD2<Float>,
        puddleSize: SIMD2<Float>, center: SIMD2<Float>, regionX: SIMD2<Float>,
        regionY: SIMD2<Float>, fall: SIMD2<Float>, padExtent: Float, reach: Float, low: Float,
        high: Float, backFactor: Float,
        lateral: Bool = false, regionSize: SIMD2<Float> = .zero, nominalDiameter: Float = 0,
        hang: Hanging? = nil
    ) {
        self.hang = hang
        self.lateral = lateral
        self.regionSize = regionSize
        self.nominalDiameter = nominalDiameter
        self.perspective = perspective
        self.puddleLayer = puddleLayer
        self.surface = surface
        self.puddleCenter = puddleCenter
        self.puddleAxisX = puddleAxisX
        self.puddleAxisY = puddleAxisY
        self.puddleSize = puddleSize
        self.center = center
        self.regionX = regionX
        self.regionY = regionY
        self.fall = fall
        self.padExtent = padExtent
        self.reach = reach
        self.low = low
        self.high = high
        self.backFactor = backFactor
    }

    /// The same plan with another reach and reference speed.
    func resolved(reach: Float, hang: Hanging? = nil)
        -> WSSSlimeTargetPlan
    {
        WSSSlimeTargetPlan(
            perspective: perspective, puddleLayer: puddleLayer, surface: surface,
            puddleCenter: puddleCenter, puddleAxisX: puddleAxisX, puddleAxisY: puddleAxisY,
            puddleSize: puddleSize, center: center, regionX: regionX, regionY: regionY,
            fall: fall, padExtent: padExtent, reach: reach, low: low, high: high,
            backFactor: backFactor, lateral: lateral, regionSize: regionSize,
            nominalDiameter: nominalDiameter, hang: hang ?? self.hang)
    }

    /// The way along the fall from the anchor beyond which a drop of this diameter may
    /// sink in: one diameter below where it lets go (the pad's edge for a direct drop).
    func begin(_ diameter: Float) -> Float {
        guard let hang else { return padExtent + diameter * 1.175 }
        return hang.release.vector(diameter).y * hang.release.fit + diameter
    }

    /// How far the fall line of a drop of this diameter lies beside its anchor's, along
    /// `normal`: the filament leans, and the drop lets go at its tip.
    func shift(_ diameter: Float) -> Float {
        guard let hang else { return 0 }
        return simd_dot(hang.axisX, normal) * hang.release.vector(diameter).x * hang.release.fit
    }

    static func == (lhs: WSSSlimeTargetPlan, rhs: WSSSlimeTargetPlan) -> Bool { lhs === rhs }

    /// Position in the puddle's rectangle with Y down, from the scene's Y up.
    func local(_ scene: SIMD2<Float>) -> SIMD2<Float> {
        let offset = scene - puddleCenter
        return SIMD2(
            simd_dot(offset, puddleAxisX) + puddleSize.x / 2,
            puddleSize.y / 2 - simd_dot(offset, puddleAxisY))
    }

    func signedDistance(at scene: SIMD2<Float>) -> Float {
        surface.signedDistance(at: local(scene))
    }

    /// Where the fall line of the event starts: its position in the spawn region.
    func anchor(event index: UInt64, configuration: WSSSlimeConfiguration) -> SIMD2<Float> {
        center + configuration.plainSpawnOffset(event: index, axisX: regionX, axisY: regionY)
    }

    /// Where the start of the event lies relative to the source: derived from the
    /// target point with the area based selection, nil where it has no target.
    func spawnOffset(event index: UInt64, configuration: WSSSlimeConfiguration) -> SIMD2<Float>? {
        target(event: index, configuration: configuration).map { $0.anchor - center }
    }

    /// The stretches of material along the fall line from `anchor`, the nearest
    /// first, beginning one drop diameter below the pad. With `inset` only those
    /// points count that lie at least this far inside the contour.
    func stretches(
        from anchor: SIMD2<Float>, diameter: Float, limit: Float, inset: Float = 0
    ) -> [WSSSlimePuddleStretch] {
        let start = begin(diameter)
        return WSSSlimePuddleStretch.all(
            diameter: diameter, start: start, limit: limit,
            distance: { signedDistance(at: anchor + fall * $0) + inset })
    }

    /// The point of the event on its fall line, nil where the line meets no
    /// material within the reach. Equal arguments give equal results.
    ///
    /// The point is uniform over all material of the line that keeps the edge
    /// distance, one fixed number of the low discrepancy sequence of the event
    /// number; where no point keeps it, uniform over all material.
    func target(event index: UInt64, configuration: WSSSlimeConfiguration) -> Target? {
        let key = CacheKey(
            event: index, seed: configuration.variationSeed,
            size: configuration.dropSize.bitPattern)
        lock.lock()
        if let cached = cache[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        let result = computeTarget(event: index, configuration: configuration)
        lock.lock()
        // Only a shortcut: the value is the same function of the same arguments.
        if cache.count >= Self.cacheLimit { cache.removeAll(keepingCapacity: true) }
        cache[key] = .some(result)
        lock.unlock()
        return result
    }

    private struct CacheKey: Hashable {
        let event: UInt64
        let seed: UInt32
        let size: UInt32
    }
    private static let cacheLimit = 256
    /// Entries of the shortcut cache, at most `cacheLimit`.
    var cachedTargetCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return cache.count
    }
    private let lock = NSLock()
    private var cache: [CacheKey: Target?] = [:]
    fileprivate let tableLock = NSLock()
    fileprivate var tableBuilt = false
    fileprivate var tableValue: LateralTable?

    private func computeTarget(event index: UInt64, configuration: WSSSlimeConfiguration)
        -> Target?
    {
        let base = configuration.baseSized(event: index)
        if lateral { return computeLateralTarget(event: index, configuration: base) }
        let anchor = anchor(event: index, configuration: base)
        let diameter = base.dropSize
        // A hanging drop lets go at the tip of its filament: the line lies beside the anchor.
        let line = hang == nil ? anchor : anchor + normal * shift(diameter)
        var ways = stretches(
            from: line, diameter: diameter, limit: reach,
            inset: Self.edgeFraction * diameter / 2)
        var insetUsed = true
        if ways.isEmpty {
            ways = stretches(from: line, diameter: diameter, limit: reach)
            insetUsed = false
        }
        let total = ways.reduce(Float.zero) { $0 + ($1.exit - $1.entry) }
        guard total > 0 else { return nil }
        // A sequence of low discrepancy in the event number, shifted by the seed.
        let shiftSeed = WSSSlimeSchedule.sample(
            seed: base.variationSeed, stream: .target, index: 0)
        // A direct drop takes its first try. A hanging drop's line moves with its size, which
        // the depth of the point sets: a point that then no longer keeps the edge distance
        // makes the next try of the same sequence.
        for attempt in 0..<(hang == nil ? 1 : 8) {
            let n = Double(index &+ 1 &+ UInt64(attempt) &* 104_729)
            let u = (shiftSeed + n * Self.golden).truncatingRemainder(dividingBy: 1)
            var rest = Float(u) * total
            var found = ways[ways.count - 1]
            var way = found.exit
            for stretch in ways {
                let length = stretch.exit - stretch.entry
                if rest < length {
                    found = stretch
                    way = stretch.entry + rest
                    break
                }
                rest -= length
            }
            let point = line + fall * way
            let depth = high > low ? simd_clamp((high - point.y) / (high - low), 0, 1) : 0.5
            let factor = perspective ? backFactor + (1 - backFactor) * depth : 1
            if hang != nil {
                let actual = diameter * factor
                let moved = anchor + normal * shift(actual) + fall * way
                let margin = insetUsed ? Self.edgeFraction * actual / 2 : 0
                guard -signedDistance(at: moved) >= margin, way >= begin(actual) else { continue }
            }
            return Target(
                anchor: anchor, way: way, entry: found.entry, depth: depth, sizeFactor: factor)
        }
        return nil
    }
}

/// What planning found for one linked source, for the inspector and the tests.
struct WSSSlimeTargetReport: Equatable {
    /// Layer index of the source in the scene.
    let layer: Int
    let storedDistance: Float
    let neededDistance: Float
    let effectiveDistance: Float
    let storedInterval: Float
    let effectiveInterval: Float
    /// Share of the material along the fall lines beyond the effective distance.
    let unreachableShare: Float
    /// The area based selection's table: cells and bytes, zero for a point source.
    var tableCells = 0
    var tableBytes = 0
    var hanging = false

    /// The effective interval is longer than the stored one.
    var lengthensInterval: Bool { effectiveInterval > storedInterval }
}

/// Whether the link of a source takes effect, and if not why.
enum WSSSlimeTargetState: Equatable {
    /// The source falls into its puddle; planning succeeded.
    case active(WSSSlimeTargetReport)
    /// No puddle of the scene has the stored identity.
    case missing
    /// The puddle is hidden or transparent.
    case hidden
    /// The source lies below the puddle in the layer list, where its drops would be
    /// drawn under it. The link is kept and takes effect again above the puddle.
    case below
    /// The material of the puddle cannot be reached from the spawn region.
    case unreachable

    var report: WSSSlimeTargetReport? {
        if case .active(let report) = self { return report }
        return nil
    }
}

/// Prepares a scene for playback: every direct drop or hanging filament source with a
/// target puddle gets its plan, the fall distance that reaches the whole material, and
/// where the shared drop budgets need it a longer effective interval. The result is only
/// used for playback and never stored; stored values stay as the user set them.
enum WSSSlimeTargetPlanner {
    private static let gridLines = 17
    /// Steps of the common lengthening of the intervals.
    private static let intervalStep: Float = 1.03

    static func planned(scene: WSSScene, surfaces: [Int: WSSSlimePuddlePrepared]) throws
        -> WSSScene
    {
        try plan(scene: scene, surfaces: surfaces).scene
    }

    /// The modes that a target can be set for.
    static func supportsTarget(_ mode: WSSSlimeConfiguration.Mode) -> Bool {
        mode == .directDrop || mode == .hangingThread
    }

    private struct Candidate {
        let index: Int
        var layer: WSSSlimeLayer
        let transform: WSSImageTransform
        let drawing: WSSSlimePrototype.Placement
        let probe: WSSSlimeTargetPlan
        let found: (exit: Float, middle: Float, length: Float)
        let needed: Float
        let hanging: Bool
        let lateral: Bool
    }

    static func plan(scene: WSSScene, surfaces: [Int: WSSSlimePuddlePrepared]) throws
        -> (scene: WSSScene, states: [Int: WSSSlimeTargetState])
    {
        var states: [Int: WSSSlimeTargetState] = [:]
        var candidates: [Candidate] = []
        var identities: [UUID: Int] = [:]
        for (index, node) in scene.layers.enumerated() {
            if case .slimePuddle(let puddle) = node, let id = puddle.id, identities[id] == nil {
                identities[id] = index
            }
        }
        for (index, node) in scene.layers.enumerated() {
            guard case .slime(let layer) = node, layer.visible,
                let id = layer.configuration.targetPuddle,
                supportsTarget(layer.configuration.mode), layer.configuration.speed > 0,
                layer.configuration.opacity > 0
            else { continue }
            guard let puddleIndex = identities[id],
                case .slimePuddle(let puddle) = scene.layers[puddleIndex]
            else {
                states[index] = .missing
                continue
            }
            guard puddle.visible, puddle.configuration.opacity > 0 else {
                states[index] = .hidden
                continue
            }
            guard puddleIndex < index else {
                states[index] = .below
                continue
            }
            guard let surface = surfaces[puddleIndex], !surface.isEmpty,
                let candidate = try candidate(
                    layer, index: index, puddleIndex: puddleIndex, puddle: puddle,
                    surface: surface)
            else {
                states[index] = .unreachable
                continue
            }
            candidates.append(candidate)
        }
        guard !candidates.isEmpty else { return (scene, states) }

        // The shared budget: the sources that are not planned keep their stored capacity;
        // the planned ones need the whole area, and every planned interval grows by the
        // same factor until all fit. The result depends on the scene alone, not on the
        // order of the layers.
        var fixed = 0
        let plannedIndices = Set(candidates.map(\.index))
        for (index, node) in scene.layers.enumerated() {
            guard case .slime(let layer) = node, !plannedIndices.contains(index) else { continue }
            fixed += (try? layer.fallingCapacity(transform: layer.nativeTransform())) ?? 0
        }
        func intervals(step: Int) -> [Float] {
            candidates.map { candidate in
                let stored = candidate.layer.configuration.dropInterval
                guard step > 0, candidate.layer.configuration.timing == .fixedInterval else {
                    return stored
                }
                let grown = (stored * pow(intervalStep, Float(step)) * 1000).rounded(.up) / 1000
                return min(WSSSlimeConfiguration.intervalRange.upperBound, max(stored, grown))
            }
        }
        func fits(_ list: [Float]) -> Bool {
            var total = fixed
            for (candidate, interval) in zip(candidates, list) {
                var trial = candidate.layer
                trial.configuration.distance = candidate.needed
                trial.configuration.dropInterval = interval
                guard let capacity = try? trial.fallingCapacity(transform: candidate.transform)
                else { return false }
                total += capacity
            }
            return total <= WSSSlimeLayer.maxFallingPerScene
        }
        var chosen: [Float]?
        var step = 0
        while step <= 400 {
            let list = intervals(step: step)
            if fits(list) {
                chosen = list
                break
            }
            if list.allSatisfy({ $0 >= WSSSlimeConfiguration.intervalRange.upperBound }) { break }
            step += 1
        }
        var result = scene
        for (position, candidate) in candidates.enumerated() {
            var layer = candidate.layer
            let configuration = layer.configuration
            let storedDistance = configuration.distance
            let storedInterval = configuration.dropInterval
            // Without a feasible choice the stored values stay: the whole area is then not
            // reachable, which the report states.
            let distance = chosen == nil ? storedDistance : candidate.needed
            let interval = chosen?[position] ?? storedInterval
            layer.configuration.distance = distance
            layer.configuration.dropInterval = interval
            let finalHang =
                candidate.hanging
                ? WSSSlimeTargetPlan.Hanging(
                    release: WSSSlimePrototype.hangingShape(
                        layer.configuration, drawing: candidate.drawing),
                    axisX: candidate.drawing.axisX) : nil
            let plan = candidate.probe.resolved(reach: distance, hang: finalHang)
            let reached: Float
            var tableBytes = 0
            var tableCells = 0
            if candidate.lateral, let table = plan.lateralTable() {
                reached = table.total
                tableBytes = table.bytes
                tableCells = table.cells
            } else {
                reached = Self.scan(plan, configuration: configuration, limit: distance).length
            }
            let whole = candidate.found.length
            let unreachable = whole > 0 ? max(0, whole - reached) / whole : 0
            layer.configuration.puddleTarget = plan
            result.layers[candidate.index] = .slime(layer)
            states[candidate.index] = .active(
                WSSSlimeTargetReport(
                    layer: candidate.index, storedDistance: storedDistance,
                    neededDistance: candidate.needed,
                    effectiveDistance: distance, storedInterval: storedInterval,
                    effectiveInterval: interval, unreachableShare: unreachable,
                    tableCells: tableCells, tableBytes: tableBytes, hanging: candidate.hanging))
        }
        return (result, states)
    }

    private static func candidate(
        _ layer: WSSSlimeLayer, index: Int, puddleIndex: Int, puddle: WSSSlimePuddleLayer,
        surface: WSSSlimePuddlePrepared
    ) throws -> Candidate? {
        let configuration = layer.configuration
        let transform = try layer.nativeTransform()
        let drawing = WSSSlimePrototype.Placement(transform, direction: configuration.direction)
        let puddleTransform = try puddle.nativeTransform()
        let axisX = simd_normalize(puddleTransform.axisX)
        let axisY = simd_normalize(puddleTransform.axisY)
        let size = puddle.size
        // Vertical extent of the material in the scene, from the field texels.
        let (low, high) = verticalExtent(
            surface, center: puddleTransform.center, axisX: axisX, axisY: axisY, size: size)
        guard high > low else { return nil }
        let lateral = configuration.spawnsInRectangle
        let hanging = configuration.mode == .hangingThread
        // The filament's release geometry depends on the fall distance only through the
        // fit, which a long distance leaves at one: the first plan assumes the longest.
        var probeConfiguration = configuration
        probeConfiguration.distance = WSSSlimeLayer.maximumDistance
        let probeHang =
            hanging
            ? WSSSlimeTargetPlan.Hanging(
                release: WSSSlimePrototype.hangingShape(probeConfiguration, drawing: drawing),
                axisX: drawing.axisX) : nil
        let wave = puddle.configuration.wavePerspective
        let probe = WSSSlimeTargetPlan(
            perspective: configuration.targetPerspective, puddleLayer: puddleIndex,
            surface: surface, puddleCenter: puddleTransform.center, puddleAxisX: axisX,
            puddleAxisY: axisY, puddleSize: size, center: transform.center,
            regionX: drawing.regionX, regionY: drawing.regionY, fall: drawing.axisY,
            padExtent: drawing.padExtent.y, reach: WSSSlimeLayer.maximumDistance, low: low,
            high: high, backFactor: 0.55 + 0.45 * wave, lateral: lateral,
            regionSize: SIMD2(configuration.regionWidth, configuration.regionHeight),
            nominalDiameter: configuration.dropSize, hang: probeHang)
        let found: (exit: Float, middle: Float, length: Float)
        if lateral {
            guard let table = probe.lateralTable(), table.total > 0 else { return nil }
            found = (table.exit, table.middle, table.total)
        } else {
            found = scan(probe, configuration: configuration, limit: WSSSlimeLayer.maximumDistance)
        }
        guard found.exit > 0 else { return nil }
        let needed = min(max(24, found.exit), WSSSlimeLayer.maximumDistance)
        return Candidate(
            index: index, layer: layer, transform: transform, drawing: drawing, probe: probe,
            found: found, needed: needed, hanging: hanging, lateral: lateral)
    }

    /// Over a grid of positions in the spawn region: the furthest end of material
    /// along any fall line, the mean position of its middle, and its total length.
    private static func scan(
        _ plan: WSSSlimeTargetPlan, configuration: WSSSlimeConfiguration, limit: Float
    ) -> (exit: Float, middle: Float, length: Float) {
        let lines = configuration.spawnsInRectangle ? gridLines : 1
        var exit: Float = 0
        var middles: [Float] = []
        var length: Float = 0
        for column in 0..<lines {
            for row in 0..<lines {
                var offset = SIMD2<Float>.zero
                if configuration.spawnsInRectangle {
                    let x = (Float(column) + 0.5) / Float(lines) - 0.5
                    let y = (Float(row) + 0.5) / Float(lines) - 0.5
                    offset =
                        plan.regionX * (x * configuration.regionWidth)
                        + plan.regionY * (y * configuration.regionHeight)
                }
                let line =
                    plan.hang == nil
                    ? plan.center + offset
                    : plan.center + offset + plan.normal * plan.shift(configuration.dropSize)
                let stretches = plan.stretches(
                    from: line, diameter: configuration.dropSize, limit: limit)
                guard let last = stretches.last else { continue }
                exit = max(exit, last.exit)
                let total = stretches.reduce(Float.zero) { $0 + ($1.exit - $1.entry) }
                length += total
                var rest = total / 2
                for stretch in stretches {
                    let part = stretch.exit - stretch.entry
                    if rest < part {
                        middles.append(stretch.entry + rest)
                        break
                    }
                    rest -= part
                }
            }
        }
        let middle = middles.isEmpty ? 0 : middles.reduce(0, +) / Float(middles.count)
        return (exit, middle, length)
    }

    /// Lowest and highest scene Y (up) of any material texel of the puddle.
    static func verticalExtent(
        _ surface: WSSSlimePuddlePrepared, center: SIMD2<Float>, axisX: SIMD2<Float>,
        axisY: SIMD2<Float>, size: SIMD2<Float>
    ) -> (low: Float, high: Float) {
        // One pass over the texels per surface and placement; moving a source or changing
        // its settings asks again with the same values.
        let key = [center.x, center.y, axisX.x, axisX.y, axisY.x, axisY.y, size.x, size.y]
        return surface.verticalExtent(key) { measure(surface, center, axisX, axisY, size) }
    }

    private static func measure(
        _ surface: WSSSlimePuddlePrepared, _ center: SIMD2<Float>, _ axisX: SIMD2<Float>,
        _ axisY: SIMD2<Float>, _ size: SIMD2<Float>
    ) -> (low: Float, high: Float) {
        let width = surface.texture.width
        let height = surface.texture.height
        let texel = surface.size / SIMD2(Float(width), Float(height))
        var low = Float.infinity
        var high = -Float.infinity
        let padding = WSSSlimePuddleField.padding
        for y in 0..<height {
            for x in 0..<width where surface.distance[y * width + x] < 0 {
                let local =
                    (SIMD2(Float(x), Float(y)) + SIMD2(repeating: 0.5)) * texel
                    - SIMD2(repeating: padding)
                let scene =
                    center.y + axisX.y * (local.x - size.x / 2) + axisY.y * (size.y / 2 - local.y)
                low = min(low, scene)
                high = max(high, scene)
            }
        }
        return (low, high)
    }
}

// MARK: Area based selection

extension WSSSlimeTargetPlan {
    /// The cross section of the reachable material across the fall: for each of a
    /// few hundred parallel fall lines through the spawn rectangle the length of
    /// material on it, as running sums. Built once for a plan, by the first query.
    struct LateralTable {
        let normal: SIMD2<Float>
        /// Offset across the fall of the first cell's edge, and the width of a cell.
        let first: Float
        let width: Float
        /// Running sums of the material length per cell, one more than cells.
        let cumulative: [Float]
        /// Whether the edge distance applied to the lengths.
        let insetUsed: Bool
        /// The reach that the furthest material needs from the far end of its chord.
        let exit: Float
        /// Mean way of the middle of the material from the start of a drop.
        let middle: Float

        var cells: Int { cumulative.count - 1 }
        var total: Float { cumulative.last ?? 0 }
        var bytes: Int { cumulative.count * MemoryLayout<Float>.stride + 64 }
    }

    private static let jitter = 0.03
    private static let cellWidth: Float = 3
    private static let cellRange = 64...512
    /// The two dimensional low discrepancy sequence of the plastic number for the point
    /// (across, along), and the golden section for the independent choice of the start.
    private static let sequence: (Double, Double, Double) = (
        0.754_877_666_246_692_8, 0.569_840_290_998_053_3, 0.618_033_988_749_894_9
    )

    var normal: SIMD2<Float> { SIMD2(-fall.y, fall.x) }

    /// The part of the fall line across the spawn rectangle: from where it enters
    /// to where it leaves, as a way along the fall from the rectangle's center.
    func chord(across offset: Float) -> (entry: Float, exit: Float)? {
        var low = -Float.infinity
        var high = Float.infinity
        let n = normal
        for (axis, half) in [(regionX, regionSize.x / 2), (regionY, regionSize.y / 2)] {
            let shift = simd_dot(n, axis) * offset
            let rate = simd_dot(fall, axis)
            if abs(rate) < 1e-6 {
                if abs(shift) > half { return nil }
            } else {
                let a = (-half - shift) / rate
                let b = (half - shift) / rate
                low = max(low, min(a, b))
                high = min(high, max(a, b))
            }
        }
        return high - low > 0.5 ? (low, high) : nil
    }

    /// The material along the fall line `offset` across, measured from where the line
    /// enters the spawn rectangle.
    private func line(across offset: Float, diameter: Float, inset: Float, shift: Float = 0)
        -> (
            reference: SIMD2<Float>, entry: Float, chord: Float,
            ways: [WSSSlimePuddleStretch]
        )?
    {
        // `offset` is where the drop falls; a hanging drop's anchor lies `shift` beside it.
        guard let chord = chord(across: offset - shift) else { return nil }
        let reference = center + normal * offset + fall * chord.entry
        let length = chord.exit - chord.entry
        let ways = stretches(
            from: reference, diameter: diameter, limit: length + reach, inset: inset)
        return (reference, chord.entry, length, ways)
    }

    /// The table of this plan, built on the first call. Equal plans give equal tables.
    func lateralTable() -> LateralTable? {
        tableLock.lock()
        defer { tableLock.unlock() }
        if !tableBuilt {
            tableValue = buildTable()
            tableBuilt = true
        }
        return tableValue
    }

    private func buildTable() -> LateralTable? {
        guard lateral, regionSize.x > 0, regionSize.y > 0 else { return nil }
        let half =
            (abs(simd_dot(normal, regionX)) * regionSize.x
                + abs(simd_dot(normal, regionY)) * regionSize.y) / 2
        let cells = min(
            Self.cellRange.upperBound,
            max(Self.cellRange.lowerBound, Int((half * 2 / Self.cellWidth).rounded(.up))))
        let width = half * 2 / Float(cells)
        let inset = Self.edgeFraction * nominalDiameter / 2
        let beside = shift(nominalDiameter)
        for useInset in [true, false] {
            var sums = [Float](repeating: 0, count: cells + 1)
            var exit: Float = 0
            var weighted: Float = 0
            for cell in 0..<cells {
                let offset = (-half + beside) + (Float(cell) + 0.5) * width
                var length: Float = 0
                if let found = line(
                    across: offset, diameter: nominalDiameter, inset: useInset ? inset : 0,
                    shift: beside),
                    let last = found.ways.last
                {
                    length = found.ways.reduce(0) { $0 + ($1.exit - $1.entry) }
                    exit = max(exit, last.exit - found.chord)
                    var rest = length / 2
                    for stretch in found.ways {
                        let part = stretch.exit - stretch.entry
                        if rest < part {
                            weighted += length * max(1, stretch.entry + rest - found.chord / 2)
                            break
                        }
                        rest -= part
                    }
                }
                sums[cell + 1] = sums[cell] + length
            }
            if sums[cells] > 0 || !useInset {
                let total = sums[cells]
                return LateralTable(
                    normal: normal, first: -half + beside, width: width, cumulative: sums,
                    insetUsed: useInset, exit: exit, middle: total > 0 ? weighted / total : 0)
            }
        }
        return nil
    }

    /// The target of one event: a point uniform over the reachable material of the
    /// spawn rectangle's strip, then a start on the line through it that lies in the
    /// rectangle and lets the drop fall to the point within the reach. A pure function
    /// of the event number, the seeds and the geometry. Where a try finds no material
    /// on its line (a cell at the very edge of the material), the next try of the
    /// same sequence follows; no target after eight tries.
    func computeLateralTarget(event index: UInt64, configuration base: WSSSlimeConfiguration)
        -> Target?
    {
        guard let table = lateralTable(), table.total > 0 else { return nil }
        let diameter = base.dropSize
        let begin = self.begin(diameter)
        let beside = shift(diameter)
        let shifts = (0..<3).map {
            WSSSlimeSchedule.sample(seed: base.variationSeed, stream: .target, index: UInt64($0))
        }
        let inset = table.insetUsed ? Self.edgeFraction * diameter / 2 : 0
        for attempt in 0..<8 {
            let n = Double((index &+ 1) &+ UInt64(attempt) &* 104_729)
            func fraction(_ shift: Double, _ step: Double) -> Double {
                (shift + n * step).truncatingRemainder(dividingBy: 1)
            }
            // A small seeded jitter keeps the sequence from showing its lattice.
            func jittered(_ value: Double, _ stream: UInt64) -> Double {
                let noise = WSSSlimeSchedule.sample(
                    seed: base.variationSeed, stream: .target,
                    index: 16 &+ (index &+ UInt64(attempt) &* 104_729) &* 2 &+ stream)
                let moved = value + (noise - 0.5) * Self.jitter
                return moved - moved.rounded(.down)
            }
            let u1 = jittered(fraction(shifts[0], Self.sequence.0), 0)
            let u2 = jittered(fraction(shifts[1], Self.sequence.1), 1)
            let u3 = fraction(shifts[2], Self.sequence.2)
            // The cell by the running sums, the offset within the cell by the remainder.
            var rest = Float(u1) * table.total
            var lo = 0
            var hi = table.cells - 1
            while lo < hi {
                let middle = (lo + hi) / 2
                if table.cumulative[middle + 1] > rest { hi = middle } else { lo = middle + 1 }
            }
            let cell = lo
            let size = table.cumulative[cell + 1] - table.cumulative[cell]
            guard size > 0 else { continue }
            rest -= table.cumulative[cell]
            let offset = table.first + (Float(cell) + min(rest / size, 1)) * table.width
            // A line without material that keeps the edge distance (a cell at the very
            // rim of the material) makes the next try, never a point close to the edge.
            guard
                let found = line(
                    across: offset, diameter: diameter, inset: inset, shift: beside)
            else {
                continue
            }
            let total = found.ways.reduce(Float.zero) { $0 + ($1.exit - $1.entry) }
            guard total > 0 else { continue }
            var remaining = Float(u2) * total
            var stretch = found.ways[found.ways.count - 1]
            var along = stretch.exit
            for candidate in found.ways {
                let length = candidate.exit - candidate.entry
                if remaining < length {
                    stretch = candidate
                    along = candidate.entry + remaining
                    break
                }
                remaining -= length
            }
            let depth =
                self.high > self.low
                ? simd_clamp(
                    (self.high - (found.reference + fall * along).y) / (self.high - self.low), 0, 1)
                : 0.5
            let factor = perspective ? backFactor + (1 - backFactor) * depth : 1
            // The start lies on the chord, early enough to leave room and late enough
            // to reach the point. A hanging drop's line lies beside its anchor by an amount
            // that follows its size, which the depth of the point sets: the anchor line comes
            // from the actual size, so that the drop falls exactly through the point.
            var anchorLine = offset
            var lowest: Float = 0
            var highest = found.chord
            var latestWay = along - begin
            if hang != nil {
                let actual = diameter * factor
                anchorLine = offset - shift(actual)
                guard let now = chord(across: anchorLine) else { continue }
                lowest = now.entry - found.entry
                highest = now.exit - found.entry
                latestWay = along - self.begin(actual)
            }
            let earliest = max(lowest, along - reach)
            let latest = min(highest, latestWay)
            guard latest >= earliest else { continue }
            let start = earliest + Float(u3) * (latest - earliest)
            let anchor =
                hang == nil
                ? found.reference + fall * start
                : center + normal * anchorLine + fall * (found.entry + start)
            return Target(
                anchor: anchor, way: along - start, entry: max(begin, stretch.entry - start),
                depth: depth, sizeFactor: factor)
        }
        return nil
    }
}
