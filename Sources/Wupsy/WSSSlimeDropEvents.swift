import Foundation
import simd

/// One falling drop of a Slime source. All positions are scene pixels with Y up,
/// all times scene seconds. The value follows from the scene time and the
/// source's parameters alone.
struct WSSSlimeDrop: Equatable {
    /// Index into `WSSSlimeDropSources.sources`.
    let source: Int
    /// Deterministic number of the event within its source.
    let event: UInt64
    /// When the event began, when the drop let go and when its fall ends.
    let start: Double
    let release: Double
    let end: Double
    /// Drop center at release.
    let origin: SIMD2<Float>
    /// Unit fall direction.
    let direction: SIMD2<Float>
    /// Diameter of this event. Flow with a perspective includes the size there.
    let diameter: Float
    /// Fallen way after `t` seconds: `min(distance, acceleration · t²)`.
    let acceleration: Float
    /// Way from the release position to the end of the fall.
    let distance: Float
    /// Length at the end of the way over which the drop fades out.
    let fadeDistance: Float

    func fallen(at time: Double) -> Float {
        let age = Float(max(0, time - release))
        return min(distance, acceleration * age * age)
    }

    /// When the drop center has fallen `way` pixels, nil beyond its distance.
    func time(atFallen way: Float) -> Double? {
        guard way >= 0, way <= distance, acceleration > 0 else { return nil }
        return release + Double((way / acceleration).squareRoot())
    }
}

/// The falling drops of every Slime source of one scene, as one shared source of
/// events. Preparing it reads the static geometry once; it holds no history and
/// no per event cache, so one value serves every puddle and every frame until a
/// source changes.
struct WSSSlimeDropSources {
    struct Material: Equatable {
        let color: WSSFogConfiguration.Color
        let reflectionColor: WSSFogConfiguration.Color
        /// Body alpha before the layer opacity.
        let density: Float
        let opacity: Float
        let gloss: Float
        /// Compensation of the radius dependent look for a perspective, one
        /// without one or where the material attenuates with the size.
        let compensation: Float
    }

    /// The depth side every drop of a surface flow keeps while it falls.
    struct Depth: Equatable {
        /// Scene layer index of the image it passes behind or in front of.
        let target: Int
        let inFront: Bool
    }

    /// What a drop looks like at one moment, exactly as it is drawn.
    struct State: Equatable {
        let center: SIMD2<Float>
        /// Half width across and half length along the fall.
        let radii: SIMD2<Float>
        let visibility: Float
    }

    struct Source {
        /// Scene layer index, the identity of the source.
        let layer: Int
        let mode: WSSSlimeConfiguration.Mode
        let material: Material
        let depth: Depth?
        /// A box around everything a drop of this source can reach.
        let bounds: (low: SIMD2<Float>, high: SIMD2<Float>)
        /// Shortest time between two events and longest time from the beginning
        /// of an event to the end of its fall.
        let shortestGap: Double
        let longestLife: Double
        /// Independent formations, each with its own events.
        var formations = 1
        /// The target plan of a falling source, nil without one.
        var targetPlan: WSSSlimeTargetPlan? = nil
        /// The source has a target puddle, whether or not its link takes effect.
        var linked: Bool { targetPlan != nil || linkStored }
        fileprivate(set) var linkStored = false
        fileprivate let motion: Motion
    }

    fileprivate struct Falling {
        let layer: WSSSlimeLayer
        let drawing: WSSSlimePrototype.Placement
        let center: SIMD2<Float>
        let shape: WSSSlimePrototype.HangingRelease?
        /// The automatic cycle in animation seconds; unused with an interval.
        let duration: Double
        /// An interval's renderer stops looking at an event after this.
        let intervalFall: Double
    }

    fileprivate struct Flowing {
        let layer: WSSSlimeLayer
        let flow: WSSSlimeFlow
        let canvasHeight: Float
    }

    fileprivate enum Motion {
        case falling(Falling)
        case flowing(Flowing)
    }

    private(set) var sources: [Source] = []

    /// Hidden or transparent layers, sources at speed zero and flows that shrink
    /// at their end have no falling drops and are left out.
    init(scene: WSSScene) throws {
        let depthPlan = WSSMusicNotesDepth.plan(for: scene)
        for (index, node) in scene.layers.enumerated() {
            guard case .slime(let layer) = node, layer.visible, layer.configuration.opacity > 0
            else { continue }
            if layer.flows {
                var target: Int?
                for (image, drawn) in depthPlan where drawn.contains(index) { target = image }
                if let source = try Self.flowing(
                    layer, index: index, depthTarget: target, canvasHeight: Float(scene.height))
                {
                    sources.append(source)
                }
            } else if layer.configuration.speed > 0 {
                sources.append(try Self.falling(layer, index: index))
            }
        }
    }

    private static func falling(_ layer: WSSSlimeLayer, index: Int) throws -> Source {
        let configuration = layer.configuration
        let transform = try layer.nativeTransform()
        let drawing = WSSSlimePrototype.Placement(transform, direction: configuration.direction)
        let hanging = configuration.mode == .hangingThread
        let speed = Double(configuration.speed)
        let release = hanging ? WSSSlimePrototype.release : WSSSlimePrototype.directRelease
        let scale = Double(drawing.longitudinalScale)
        let coefficient = Double(WSSSlimePrototype.fallCoefficient)
        let longestFall = (Double(configuration.distance) / (coefficient * scale)).squareRoot()
        let timing = layer.fixedTiming(transform: transform)
        let fixed = configuration.timing == .fixedInterval
        let duration =
            hanging
            ? WSSSlimePrototype.hangingDuration(
                configuration, anchorTilt: drawing.anchorTilt,
                longitudinalScale: drawing.longitudinalScale)
            : WSSSlimePrototype.directDuration(configuration, drawing: drawing)
        // Automatic cycles run in animation seconds, an interval's fall does not.
        let gap =
            fixed
            ? Double(configuration.dropInterval) * (1 - configuration.variationFraction)
            : duration / speed
        let life = release / speed + (fixed ? longestFall : longestFall / speed)

        let region =
            configuration.spawnsInRectangle
            ? simd_length(SIMD2(configuration.regionWidth, configuration.regionHeight)) / 2 : 0
        // A filament leans out sideways by less than its length; drops stay small.
        let margin =
            region + configuration.dropSizeBounds.upperBound * 2
            + (hanging ? configuration.length : 0) + simd_length(drawing.padExtent)
        let end = transform.center + drawing.axisY * configuration.distance
        return Source(
            layer: index, mode: configuration.mode,
            material: Material(
                color: configuration.color, reflectionColor: configuration.reflectionColor,
                density: WSSSlimePuddleRenderer.density, opacity: configuration.opacity,
                gloss: configuration.gloss, compensation: 1),
            depth: nil,
            bounds: (
                simd_min(transform.center, end) - margin, simd_max(transform.center, end) + margin
            ),
            shortestGap: gap, longestLife: life, formations: configuration.activeFormations,
            targetPlan: configuration.puddleTarget,
            linkStored: configuration.targetPuddle != nil,
            motion: .falling(
                Falling(
                    layer: layer, drawing: drawing, center: transform.center,
                    shape: hanging
                        ? WSSSlimePrototype.hangingShape(configuration, drawing: drawing) : nil,
                    duration: duration, intervalFall: timing.fallDuration)))
    }

    private static func flowing(
        _ layer: WSSSlimeLayer, index: Int, depthTarget: Int?, canvasHeight: Float
    ) throws -> Source? {
        let configuration = layer.configuration
        guard configuration.flowEnd == .drip, configuration.flowSpeed > 0 else { return nil }
        let flow = try layer.flow(canvasHeight: canvasHeight)
        guard let drip = flow.parameters.drip else { return nil }
        let course = flow.course
        let factor = course.scale(at: course.length)
        let exit = course.sample(at: course.length).position
        let anchor = SIMD2(exit.x, canvasHeight - exit.y)
        let depth = depthTarget.flatMap { target in
            layer.depth.map {
                Depth(
                    target: target,
                    inFront: WSSSlimeDepth.isFront(
                        $0, at: course.authoredProgress(atMaterial: course.length)))
            }
        }
        let end = anchor + SIMD2(drip.down.x, -drip.down.y) * drip.distance
        let margin =
            configuration.dropSizeBounds.upperBound * factor
            * Float(1 + configuration.sizeFraction) * 2
        let schedule = layer.flowSchedule(flow)
        let gap =
            configuration.timing == .fixedInterval || configuration.extraWait > 0
                || configuration.variesSize
            ? schedule.period - 2 * schedule.amplitude : flow.cycle
        return Source(
            layer: index, mode: .surfaceFlow,
            material: Material(
                color: configuration.color, reflectionColor: configuration.reflectionColor,
                density: WSSSlimePuddleRenderer.density, opacity: configuration.opacity,
                gloss: configuration.gloss,
                compensation: course.warp == nil || flow.parameters.attenuatesMaterial
                    ? 1 : 1 / factor),
            depth: depth,
            bounds: (simd_min(anchor, end) - margin, simd_max(anchor, end) + margin),
            shortestGap: gap, longestLife: flow.release + flow.fallTime,
            motion: .flowing(Flowing(layer: layer, flow: flow, canvasHeight: canvasHeight)))
    }

    // MARK: Events

    /// Every drop whose free fall overlaps `from ... to`, oldest release first.
    /// For reactions that outlast a fall, the caller moves `from` back by their
    /// length. The work follows from the window and the sources, not from how
    /// long the scene has run.
    func drops(from: Double, to: Double) -> [WSSSlimeDrop] {
        guard from.isFinite, to.isFinite, to >= 0, to >= from else { return [] }
        var result: [WSSSlimeDrop] = []
        result.reserveCapacity(sources.count * 4)
        for (index, source) in sources.enumerated() {
            // Events older than this have ended before the window.
            let oldest = to - from + source.longestLife
            func keep(_ drop: WSSSlimeDrop) {
                if drop.release <= to, drop.end >= from, drop.distance > 0 { result.append(drop) }
            }
            switch source.motion {
            case .falling(let falling):
                let speed = Double(falling.layer.configuration.speed)
                for formation in 0..<source.formations {
                    let configuration = falling.layer.configuration.formation(formation)
                    func add(_ event: UInt64, age: Double) {
                        keep(
                            Self.drop(
                                falling, source: index,
                                event: WSSSlimeFormation.event(formation, event), start: to - age))
                    }
                    if configuration.timing == .fixedInterval {
                        for event in WSSSlimePrototype.intervalEvents(
                            at: to, configuration: configuration)
                        {
                            if event.age > oldest { break }
                            add(event.index, age: event.age)
                        }
                    } else {
                        for cycle in WSSSlimePrototype.cycles(
                            at: to, duration: falling.duration, configuration: configuration)
                        {
                            let age = cycle.phase / speed
                            if age > oldest { break }
                            add(cycle.index, age: age)
                        }
                    }
                }
            case .flowing(let flowing):
                for event in Self.flowEvents(flowing, at: to) {
                    if event.age > oldest { break }
                    keep(
                        Self.drop(
                            flowing, source: index, event: event.index, start: to - event.age))
                }
            }
        }
        result.sort {
            ($0.release, $0.source, $0.event) < ($1.release, $1.source, $1.event)
        }
        return result
    }

    /// An upper bound of the drops `drops(from:to:)` can return for a window of
    /// this length: the ones already falling at its beginning, at most eight per
    /// source by the source budgets, and those released within it.
    func maximumDrops(window: Double) -> Int {
        sources.reduce(0) {
            let released = Int((max(0, window) / max($1.shortestGap, 0.001)).rounded(.up)) + 1
            return $0 + WSSSlimeLayer.maxFallingPerSource + $1.formations * released
        }
    }

    private static func flowEvents(_ flowing: Flowing, at time: Double)
        -> AnySequence<WSSSlimeSchedule.Event>
    {
        let layer = flowing.layer
        let configuration = layer.configuration
        let flow = flowing.flow
        if configuration.timing == .fixedInterval || configuration.extraWait > 0
            || configuration.variesSize
        {
            return AnySequence(layer.flowSchedule(flow).events(at: time))
        }
        // The unvaried automatic cycle, shifted as it is drawn.
        let shifted = time + Double(configuration.cycleOffset) * flow.cycle
        let age = shifted.truncatingRemainder(dividingBy: flow.cycle)
        let newest = WSSSlimeSchedule.bounded(index: (shifted - age) / flow.cycle)
        // Typed steps: Swift 6.3.3 cannot infer the chain as one expression.
        let steps: UnfoldFirstSequence<Double> = sequence(first: 0.0) {
            (previous: Double) -> Double? in previous + 1
        }
        let started: LazyPrefixWhileSequence<UnfoldFirstSequence<Double>> = steps.lazy.prefix {
            (previous: Double) -> Bool in previous <= newest
        }
        let events = started.map { (previous: Double) -> WSSSlimeSchedule.Event in
            let index = UInt64(newest - previous)
            let eventAge: Double = age + previous * flow.cycle
            return WSSSlimeSchedule.Event(index: index, age: eventAge)
        }
        return AnySequence(events)
    }

    private static func drop(
        _ falling: Falling, source: Int, event index: UInt64, start: Double
    ) -> WSSSlimeDrop {
        let (formation, number) = WSSSlimeFormation.split(index)
        let configuration = falling.layer.configuration.formation(formation)
        // Without variation the drawing treats every event like event zero.
        let sized = configuration.sized(event: number)
        let drawing = falling.drawing
        let speed = Double(configuration.speed)
        let fixed = configuration.timing == .fixedInterval
        let coefficient = WSSSlimePrototype.fallCoefficient * drawing.longitudinalScale
        // The release pose in drawing coordinates, relative to the anchor.
        let release: Double
        let offset: SIMD2<Float>
        let travel: Float
        if let shape = falling.shape {
            release = WSSSlimePrototype.release
            offset = shape.vector(sized.dropSize) * shape.fit
            travel = shape.travel(sized.dropSize)
        } else {
            release = WSSSlimePrototype.directRelease
            let way = WSSSlimePrototype.directOffset(sized, drawing: drawing)
            offset = SIMD2(0, way)
            travel = sized.distance - way
        }
        let acceleration = fixed ? coefficient : coefficient * Float(speed * speed)
        let spawn = configuration.spawnOffset(
            event: number, axisX: drawing.regionX, axisY: drawing.regionY)
        let released = start + release / speed
        return WSSSlimeDrop(
            source: source, event: index, start: start, release: released,
            end: released + Double((max(0, travel) / acceleration).squareRoot()),
            origin: falling.center + spawn + drawing.axisX * offset.x + drawing.axisY * offset.y,
            direction: drawing.axisY, diameter: sized.dropSize, acceleration: acceleration,
            distance: max(0, travel),
            fadeDistance: min(42 * drawing.longitudinalScale, travel * (42.0 / 147.0)))
    }

    private static func drop(
        _ flowing: Flowing, source: Int, event index: UInt64, start: Double
    ) -> WSSSlimeDrop {
        let flow = flowing.layer.flowEvent(flowing.flow, index: index)
        let (drip, exit, factor) = exitDrip(flow)
        let fall = WSSSlimeFlow.dripFall(drip, age: 0)
        let down = SIMD2(drip.down.x, -drip.down.y)
        let anchor = SIMD2(exit.x, flowing.canvasHeight - exit.y)
        let released = start + flow.release
        let way = fall.travel
        return WSSSlimeDrop(
            source: source, event: index, start: start, release: released,
            end: released
                + Double((max(0, way) / WSSSlimePrototype.fallCoefficient).squareRoot()),
            origin: anchor + down * fall.offset, direction: down,
            diameter: flow.parameters.drip.map { $0.diameter * factor } ?? 0,
            acceleration: WSSSlimePrototype.fallCoefficient, distance: way,
            fadeDistance: min(42, way * (42.0 / 147.0)))
    }

    /// The drip as it leaves the path end, with the size there.
    private static func exitDrip(_ flow: WSSSlimeFlow)
        -> (drip: WSSSlimeFlow.Drip, exit: SIMD2<Float>, factor: Float)
    {
        let course = flow.course
        let factor = course.scale(at: course.length)
        var drip = flow.parameters.drip!
        drip.diameter *= factor
        return (drip, course.sample(at: course.length).position, factor)
    }

    // MARK: Target

    /// The impact point of a drop whose source has a target plan, as ways along the
    /// fall from the drop's own origin.
    func plannedTarget(for drop: WSSSlimeDrop) -> (entry: Float, point: Float)? {
        guard sources.indices.contains(drop.source),
            case .falling(let falling) = sources[drop.source].motion,
            let plan = falling.layer.configuration.puddleTarget
        else { return nil }
        let (formation, number) = WSSSlimeFormation.split(drop.event)
        let configuration = falling.layer.configuration.formation(formation)
        guard let target = plan.target(event: number, configuration: configuration) else {
            return nil
        }
        // The drop starts a little way down the line, by the pad and its own size.
        let start = simd_dot(drop.origin - target.anchor, plan.fall)
        return (target.entry - start, target.way - start)
    }

    // MARK: Motion

    /// The capsules of a surface flow drop as its source draws them at `time`,
    /// in scene pixels with Y down.
    func freeDrop(of drop: WSSSlimeDrop, at time: Double) -> [WSSSlimeFlow.Capsule] {
        guard sources.indices.contains(drop.source),
            case .flowing(let flowing) = sources[drop.source].motion
        else { return [] }
        let frame = flowing.layer.flowEvent(flowing.flow, index: drop.event)
            .frame(at: time - drop.start)
        guard let first = frame.freeDrop else { return [] }
        return Array(frame.capsules[first...])
    }

    /// The drop as the renderer draws it at `time`, through the renderer's own
    /// frame functions; nil before its release and after its fall.
    func state(of drop: WSSSlimeDrop, at time: Double) -> State? {
        guard time >= drop.release, time <= drop.end, sources.indices.contains(drop.source)
        else { return nil }
        switch sources[drop.source].motion {
        case .falling(let falling):
            let (formation, number) = WSSSlimeFormation.split(drop.event)
            let configuration = falling.layer.configuration.formation(formation)
            let sized = configuration.sized(event: number)
            let drawing = falling.drawing
            let speed = Double(configuration.speed)
            let age = time - drop.start
            let fixed = configuration.timing == .fixedInterval
            let release =
                falling.shape == nil
                ? WSSSlimePrototype.directRelease : WSSSlimePrototype.release
            // As the drawing counts the fall: scene seconds with an interval,
            // animation seconds in an automatic cycle.
            let fallAge =
                fixed ? max(0, age - release / speed) : max(0, age * speed - release)
            let frame: WSSSlimePrototype.Frame
            if let shape = falling.shape {
                frame = WSSSlimePrototype.hangingFrame(
                    phase: age * speed, fallAge: fallAge, configuration: sized,
                    anchorTilt: drawing.anchorTilt,
                    longitudinalScale: drawing.longitudinalScale, shape: shape,
                    includeStem: false)
            } else {
                frame = WSSSlimePrototype.directFrame(
                    phase: age * speed, fallAge: fallAge, configuration: sized,
                    releaseOffset: WSSSlimePrototype.directOffset(sized, drawing: drawing),
                    longitudinalScale: drawing.longitudinalScale)
            }
            let local = SIMD2(frame.drop.x, frame.drop.y) - WSSSlimePrototype.anchor
            let spawn = configuration.spawnOffset(
                event: number, axisX: drawing.regionX, axisY: drawing.regionY)
            return State(
                center: falling.center + spawn + drawing.axisX * local.x + drawing.axisY * local.y,
                radii: SIMD2(frame.drop.z, frame.drop.w), visibility: frame.visibility)
        case .flowing(let flowing):
            let flow = flowing.layer.flowEvent(flowing.flow, index: drop.event)
            let drip = Self.exitDrip(flow).drip
            let fall = WSSSlimeFlow.dripFall(drip, age: Float(time - drop.release))
            return State(
                center: drop.origin + drop.direction * fall.fallen,
                radii: SIMD2(repeating: fall.radius), visibility: fall.visibility)
        }
    }
}
