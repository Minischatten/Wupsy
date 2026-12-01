import Metal
import simd

/// Internal acceptance geometry in logical canvas units, with Y pointing down.
struct WSSSlimePrototype {
    static let canvas = SIMD2<Float>(480, 360)
    static let duration = 7.0
    static let release = 3.8
    static let referenceWidth: Float = 18
    static let referenceDropSize: Float = 19
    static let fallCoefficient: Float = 96

    static func cycleDuration(distance: Float) -> Double {
        max(duration, release + sqrt(Double(distance) / Double(fallCoefficient)) + 0.05)
    }

    static func fallAxis(direction: Float) -> SIMD2<Float> {
        let angle = (direction - 180) * (.pi / 180)
        return SIMD2(-sin(angle), -cos(angle))
    }
    static let anchor = SIMD2<Float>(240, 83)
    static let segments = 12

    struct Material {
        var tintAndOpacity: SIMD4<Float>

        static let dark = Self(tintAndOpacity: SIMD4(0.13, 0.26, 0.15, 0.87))
        static let clear = Self(tintAndOpacity: SIMD4(0.71, 0.82, 0.79, 0.30))
    }

    struct Frame: Equatable {
        // XY center, Z radius.
        var stem: [SIMD4<Float>]
        var neck: SIMD4<Float>
        // XY center, Z horizontal radius, W vertical radius.
        var drop: SIMD4<Float>
        var visibility: Float
        /// Offset of this event's anchor from the layer anchor, in scene coordinates.
        var origin = SIMD2<Float>.zero
        /// Coverage of the attachment pad and what is attached to it. Below one
        /// only with a spawn rectangle.
        var padVisibility: Float = 1
        /// How far a hanging filament has left its anchor, and the same for the
        /// drop still attached to it. Only a hidden anchor draws with them.
        var rootPresence: Float = 1
        var tipPresence: Float = 1
    }

    /// Gravity-aligned scene pixels. Only the pad follows the layer transform.
    struct Placement {
        let axisX: SIMD2<Float>
        let axisY: SIMD2<Float>
        let anchorTilt: Float
        let longitudinalScale: Float
        let padTransform: SIMD4<Float>
        let padExtent: SIMD2<Float>
        /// Unit axes of the layer rotation in scene coordinates.
        let regionX: SIMD2<Float>
        let regionY: SIMD2<Float>

        init(_ transform: WSSImageTransform, direction: Float) {
            let down = fallAxis(direction: direction)
            let right = SIMD2(-down.y, down.x)
            let scaleX = simd_length(transform.axisX) / WSSSlimeLayer.referenceSize
            let scaleY = simd_length(transform.axisY) / WSSSlimeLayer.referenceSize
            axisX = right
            axisY = down
            longitudinalScale = scaleY

            let padRight = simd_normalize(transform.axisX)
            let padDown = -simd_normalize(transform.axisY)
            regionX = padRight
            regionY = -padDown
            let padNormal = SIMD2(
                simd_dot(padDown, right), simd_dot(padDown, down))
            let tilt = atan2(padNormal.x, padNormal.y)
            // The pad has two sides. For a nearly opposing normal, blend back to
            // gravity instead of folding the filament or jumping at the angle wrap.
            anchorTilt = tilt * (1 - ramp((abs(tilt) - 2) / (.pi - 2)))

            padTransform = SIMD4(
                simd_dot(axisX, padRight) / scaleX, simd_dot(axisY, padRight) / scaleX,
                simd_dot(axisX, padDown) / scaleY, simd_dot(axisY, padDown) / scaleY)
            let padX = SIMD2(simd_dot(padRight, right), simd_dot(padRight, down)) * (16 * scaleX)
            let padY = SIMD2(simd_dot(padDown, right), simd_dot(padDown, down)) * (8 * scaleY)
            padExtent = SIMD2(
                simd_length(SIMD2(padX.x, padY.x)),
                simd_length(SIMD2(padX.y, padY.y)))
        }
    }

    private struct Centerline {
        let reach: Float
        let tilt: Float
        let bend: Float
        let sway: Float
        private static let turnLength: Float = 22

        func point(at distance: Float) -> SIMD2<Float> {
            // Integrate a tangent that turns uniformly from the pad normal to gravity.
            // Mid-angle form avoids cancellation for an almost straight filament.
            let arc = min(distance, Self.turnLength)
            let halfTurn = tilt * arc / (2 * Self.turnLength)
            let meanAngle = tilt - halfTurn
            let arcFactor = abs(halfTurn) < 0.001 ? 1 : sin(halfTurn) / halfTurn
            let u = distance / reach
            let swayOffset = (bend * u * u + sway * sin(u * .pi)) * ramp(distance / Self.turnLength)
            return anchor
                + SIMD2(
                    arc * arcFactor * sin(meanAngle) + swayOffset,
                    arc * arcFactor * cos(meanAngle) + distance - arc)
        }

        var tip: SIMD2<Float> { point(at: reach) }
        var tipTangent: SIMD2<Float> { simd_normalize(tip - point(at: reach - 0.25)) }
    }

    static func ramp(_ value: Float) -> Float {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }

    static let directRelease = 0.85
    // Animation seconds of the pad of one event in a spawn rectangle.
    static let padFadeIn = 0.25
    static let padFadeOut = 0.5

    /// Animation second at which the pad of one event starts to fade out: at the
    /// release of a direct drop, and once the hanging filament has fully retracted.
    static func padFadeStart(_ mode: WSSSlimeConfiguration.Mode) -> Double {
        mode == .hangingThread ? release + retractionDuration : directRelease
    }

    /// Places the frame of one event inside the spawn rectangle, with its own pad
    /// that fades in at the start of the event and out from `padFadeStart`. A point
    /// source and a resting layer (speed zero) are returned unchanged.
    private static func spawned(
        _ frame: Frame, phase: Double, event: UInt64, configuration: WSSSlimeConfiguration,
        drawing: Placement
    ) -> Frame {
        guard configuration.spawnsInRectangle, configuration.speed > 0 else { return frame }
        var result = frame
        result.origin = configuration.spawnOffset(
            event: event, axisX: drawing.regionX, axisY: drawing.regionY)
        result.padVisibility =
            ramp(Float(phase / padFadeIn))
            * (1 - ramp(Float((phase - padFadeStart(configuration.mode)) / padFadeOut)))
        return result
    }
    static let retractionDuration = 0.92

    /// Release geometry of the hanging filament. `diameters` are the drop sizes
    /// that share one filament: the fit is the same for all of them, so only the
    /// drop and its offset follow the size of an event.
    struct HangingRelease {
        let lengthScale: Float
        private let filament: SIMD2<Float>
        private let tangent: SIMD2<Float>
        private let distance: Float
        private(set) var fit: Float = 1

        init(
            _ configuration: WSSSlimeConfiguration, tilt: Float, diameters: ClosedRange<Float>
        ) {
            let released = Centerline(
                reach: configuration.length, tilt: tilt, bend: 6, sway: 2.5)
            let arcLength = (1...segments).reduce(Float.zero) { length, index in
                let step = released.reach / Float(segments)
                let previous = released.point(at: Float(index - 1) * step)
                let next = released.point(at: Float(index) * step)
                return length + simd_distance(previous, next)
            }
            lengthScale = configuration.length / arcLength
            filament = (released.tip - anchor) * lengthScale
            tangent = released.tipTangent
            distance = configuration.distance
            let minimumTravel = min(12, distance * 0.25)
            // The offset is linear in the diameter, so the two extremes bound all sizes.
            for diameter in [diameters.lowerBound, diameters.upperBound] {
                fit = min(fit, (distance - minimumTravel) / max(1, vector(diameter).y))
            }
        }

        func dropOffset(_ diameter: Float) -> Float { 13.5 * (diameter / referenceDropSize) }

        /// Anchor to drop center at release, before fitting.
        func vector(_ diameter: Float) -> SIMD2<Float> {
            filament + tangent * dropOffset(diameter)
        }

        func travel(_ diameter: Float) -> Float { distance - vector(diameter).y * fit }
    }

    /// Automatic cycle in animation seconds. It is a property of the layer, not of
    /// an event: size variation extends it only if the longest fall would not fit.
    private static func sizedDuration(
        _ nominal: Double, release: Double, travels: [Float], longitudinalScale: Float
    ) -> Double {
        travels.reduce(nominal) { duration, travel in
            max(
                duration,
                release + sqrt(Double(travel / longitudinalScale) / Double(fallCoefficient)))
        }
    }

    static func directOffset(_ configuration: WSSSlimeConfiguration, drawing: Placement)
        -> Float
    {
        min(
            drawing.padExtent.y + configuration.dropSize * 0.5 * 0.35,
            configuration.distance - min(12, configuration.distance * 0.25))
    }

    struct FixedTiming {
        let releaseTime: Double
        let readyTime: Double
        let fallDuration: Double
        let variation: Double
        let perFormation: Int

        init(configuration: WSSSlimeConfiguration, drawing: Placement) {
            let speed = Double(configuration.speed)
            variation = configuration.variationFraction
            let hanging = configuration.mode == .hangingThread
            let release = hanging ? WSSSlimePrototype.release : directRelease
            releaseTime = speed > 0 ? release / speed : 0
            readyTime = speed > 0 ? (release + (hanging ? retractionDuration : 0)) / speed : 0
            // Each formation may keep its share of the layer's falling drops.
            perFormation = WSSSlimeLayer.maxFallingPerSource / configuration.activeFormations
            // Use the full anchor distance as a conservative bound. This stays valid
            // for rotation, filament fitting and the offset of the direct drop.
            fallDuration =
                speed > 0
                ? sqrt(
                    Double(configuration.distance)
                        / Double(fallCoefficient * drawing.longitudinalScale))
                : 0
        }

        /// Smallest nominal interval whose shortest actual gap is still valid.
        var minimumInterval: Float {
            WSSSlimeSchedule.minimumInterval(
                shortestGap: max(
                    readyTime, fallDuration / Double(perFormation)),
                variation: variation)
        }

        func capacity(interval: Double) -> Int {
            guard variation > 0 else { return Int(ceil(fallDuration / interval)) }
            return Int(ceil(fallDuration / (interval * (1 - variation)) - 1e-6))
        }
    }

    struct FixedFrames {
        var source: Frame
        var previousDrops: [Frame]
        /// The event of each frame, as the drop events name it.
        var sourceEvent: UInt64 = 0
        var previousEvents: [UInt64] = []
    }

    static func fixedFrames(
        at time: Double, configuration: WSSSlimeConfiguration, drawing: Placement
    ) -> FixedFrames {
        let timing = FixedTiming(configuration: configuration, drawing: drawing)
        let speed = Double(configuration.speed)
        let active = time.isFinite && time >= 0 && speed > 0
        let hanging = configuration.mode == .hangingThread
        let shape = hanging ? hangingShape(configuration, drawing: drawing) : nil

        func frame(age: Double, index: UInt64, stem: Bool) -> Frame {
            let configuration = configuration.sized(event: index)
            let fallAge = max(0, age - timing.releaseTime)
            let value =
                if let shape {
                    hangingFrame(
                        phase: age * speed, fallAge: age >= timing.releaseTime ? fallAge : nil,
                        configuration: configuration, anchorTilt: drawing.anchorTilt,
                        longitudinalScale: drawing.longitudinalScale, shape: shape,
                        includeStem: stem)
                } else {
                    directFrame(
                        phase: age * speed, fallAge: fallAge, configuration: configuration,
                        releaseOffset: directOffset(configuration, drawing: drawing),
                        longitudinalScale: drawing.longitudinalScale)
                }
            return spawned(
                value, phase: age * speed, event: index, configuration: configuration,
                drawing: drawing)
        }

        if active, configuration.usesSeed {
            // Before the first event the source rests, like at age zero.
            var newest: WSSSlimeSchedule.Event?
            var drops: [Frame] = []
            var dropEvents: [UInt64] = []
            for event in intervalEvents(at: time, configuration: configuration) {
                guard newest != nil else {
                    newest = event
                    continue
                }
                // An earlier event keeps its own pad, and a hanging filament its
                // remaining stub, until faded. This can outlast a short fall.
                let padRemains =
                    configuration.spawnsInRectangle
                    && event.age * speed < padFadeStart(configuration.mode) + padFadeOut
                if event.age - timing.releaseTime >= timing.fallDuration, !padRemains { break }
                let drop = frame(age: event.age, index: event.index, stem: padRemains)
                if drop.visibility > 0 || padRemains && drop.padVisibility > 0 {
                    drops.append(drop)
                    dropEvents.append(event.index)
                }
                if drops.count == WSSSlimeLayer.maxFallingPerSource { break }
            }
            return FixedFrames(
                source: frame(age: newest?.age ?? 0, index: newest?.index ?? 0, stem: true),
                previousDrops: drops.reversed(), sourceEvent: newest?.index ?? 0,
                previousEvents: dropEvents.reversed())
        }

        // Without variation every event looks like event zero.
        var older: [Frame] = []
        var olderEvents: [UInt64] = []
        var local = 0.0
        var newestEvent: UInt64 = 0
        if active {
            let events = intervalEvents(at: time, configuration: configuration).makeIterator()
            let newest = events.next()
            local = newest?.age ?? 0
            newestEvent = newest?.index ?? 0
            for _ in 1...WSSSlimeLayer.maxFallingPerSource {
                guard let event = events.next() else { break }
                if event.age - timing.releaseTime >= timing.fallDuration { break }
                let drop = frame(age: event.age, index: 0, stem: false)
                if drop.visibility > 0 {
                    older.append(drop)
                    olderEvents.append(event.index)
                }
            }
        }
        return FixedFrames(
            source: frame(age: local, index: 0, stem: true), previousDrops: older.reversed(),
            sourceEvent: newestEvent, previousEvents: olderEvents.reversed())
    }

    /// The event an automatic cycle shows, as the drop events name it.
    static func cycleEvent(
        at time: Double, configuration: WSSSlimeConfiguration, drawing: Placement
    ) -> UInt64 {
        let duration =
            configuration.mode == .hangingThread
            ? hangingDuration(
                configuration, anchorTilt: drawing.anchorTilt,
                longitudinalScale: drawing.longitudinalScale)
            : directDuration(configuration, drawing: drawing)
        return cycles(at: max(0, time), duration: duration, configuration: configuration)
            .first { _ in true }?.index ?? 0
    }

    /// The events of an emission interval that have started at a running scene
    /// time, newest first, with their age in scene seconds. Lazy and independent
    /// of how long the scene has run.
    static func intervalEvents(
        at time: Double, configuration: WSSSlimeConfiguration
    ) -> AnySequence<WSSSlimeSchedule.Event> {
        let interval = Double(configuration.dropInterval)
        if configuration.usesSeed {
            let schedule = WSSSlimeSchedule(
                period: interval, offset: Double(configuration.cycleOffset),
                amplitude: configuration.variationFraction * interval / 2,
                seed: configuration.variationSeed)
            return AnySequence(schedule.events(at: time))
        }
        let offset = Double(configuration.cycleOffset) * interval
        let shifted = time.truncatingRemainder(dividingBy: interval) + offset
        let local = shifted >= interval ? shifted - interval : shifted
        // The index only names an event here; nothing is drawn from it.
        let newest = WSSSlimeSchedule.bounded(index: (time - local + offset) / interval)
        // Typed steps: Swift 6.3.3 cannot infer the chain as one expression.
        let steps: UnfoldFirstSequence<Int> = sequence(first: 0) {
            (previous: Int) -> Int? in previous + 1
        }
        let started: LazyPrefixWhileSequence<UnfoldFirstSequence<Int>> = steps.lazy.prefix {
            (previous: Int) -> Bool in
            previous == 0 || time >= Double(previous) * interval - offset
        }
        let events = started.map { (previous: Int) -> WSSSlimeSchedule.Event in
            let index = UInt64(max(0, newest - Double(previous)))
            let age: Double = local + Double(previous) * interval
            return WSSSlimeSchedule.Event(index: index, age: age)
        }
        return AnySequence(events)
    }

    /// Phase of the current cycle and its event index. The index is only
    /// determined where a variation needs it.
    private static func cyclePhase(
        at time: Double, duration: Double, configuration: WSSSlimeConfiguration
    ) -> (phase: Double, event: UInt64) {
        let speed = Double(configuration.speed)
        guard time.isFinite, time >= 0, speed > 0,
            let cycle = cycles(at: time, duration: duration, configuration: configuration)
                .first(where: { _ in true })
        else { return (0, 0) }
        // Between two waiting cycles the source shows its resting pose.
        let phase = configuration.extraWait > 0 && cycle.phase >= duration ? 0 : cycle.phase
        let varies =
            configuration.extraWait > 0 || configuration.variesSize
            || configuration.spawnsInRectangle
        return (phase, varies ? cycle.index : 0)
    }

    /// One automatic cycle that has started.
    struct Cycle {
        /// Which event it is; the source of its variations.
        let index: UInt64
        /// Animation seconds since it began.
        let phase: Double
    }

    /// The automatic cycles that have started at a running scene time, newest
    /// first. Cycles with extra waiting start `cycle … cycle + extraWait` scene
    /// seconds apart, so they never overlap.
    static func cycles(
        at time: Double, duration: Double, configuration: WSSSlimeConfiguration
    ) -> AnySequence<Cycle> {
        let speed = Double(configuration.speed)
        let wait = Double(configuration.extraWait)
        if wait > 0 || configuration.variesSize || configuration.spawnsInRectangle {
            // Without waiting the same grid without a shift.
            let schedule = WSSSlimeSchedule(
                period: wait > 0 ? duration / speed + wait / 2 : duration / speed,
                offset: Double(configuration.cycleOffset), amplitude: wait / 4,
                seed: configuration.variationSeed)
            return AnySequence(
                schedule.events(at: time).lazy.map {
                    Cycle(index: $0.index, phase: $0.age * speed)
                })
        }
        let base = time.truncatingRemainder(dividingBy: duration / speed) * speed
        let shifted = base + Double(configuration.cycleOffset) * duration
        let phase = shifted >= duration ? shifted - duration : shifted
        let offset = Double(configuration.cycleOffset)
        let newest = WSSSlimeSchedule.bounded(
            index: (time * speed - phase) / duration + offset)
        // Typed steps: Swift 6.3.3 cannot infer the chain as one expression.
        let steps: UnfoldFirstSequence<Double> = sequence(first: 0.0) {
            (previous: Double) -> Double? in previous + 1
        }
        let started: LazyPrefixWhileSequence<UnfoldFirstSequence<Double>> = steps.lazy.prefix {
            (previous: Double) -> Bool in previous <= newest
        }
        let begun = started.map { (previous: Double) -> Cycle in
            let index = UInt64(newest - previous)
            let cyclePhase: Double = phase + previous * duration
            return Cycle(index: index, phase: cyclePhase)
        }
        return AnySequence(begun)
    }

    static func fall(
        age: Float, travel: Float, longitudinalScale: Float
    ) -> (distance: Float, visibility: Float) {
        let distance = min(travel, fallCoefficient * longitudinalScale * age * age)
        let fadeDistance = min(42 * longitudinalScale, travel * (42.0 / 147.0))
        return (distance, 1 - ramp((distance - (travel - fadeDistance)) / fadeDistance))
    }

    static func directDropFrame(
        at time: Double, configuration: WSSSlimeConfiguration, drawing: Placement
    ) -> Frame {
        let scale = drawing.longitudinalScale
        let duration = directDuration(configuration, drawing: drawing)
        let cycle = cyclePhase(at: time, duration: duration, configuration: configuration)
        let event = configuration.sized(event: cycle.event)
        return spawned(
            directFrame(
                phase: cycle.phase, fallAge: max(0, cycle.phase - directRelease),
                configuration: event, releaseOffset: directOffset(event, drawing: drawing),
                longitudinalScale: scale),
            phase: cycle.phase, event: cycle.event, configuration: configuration, drawing: drawing)
    }

    /// The automatic cycle of a direct drop in animation seconds.
    static func directDuration(
        _ configuration: WSSSlimeConfiguration, drawing: Placement
    ) -> Double {
        let travel = configuration.distance - directOffset(configuration, drawing: drawing)
        let scale = drawing.longitudinalScale
        var duration = max(
            2.4, directRelease + sqrt(Double(travel / scale) / Double(fallCoefficient)) + 0.05)
        if configuration.variesSize {
            // The smallest drop starts closest to the anchor and falls furthest.
            var smallest = configuration
            smallest.dropSize = configuration.dropSizeBounds.lowerBound
            duration = sizedDuration(
                duration, release: directRelease,
                travels: [configuration.distance - directOffset(smallest, drawing: drawing)],
                longitudinalScale: scale)
        }
        return duration
    }

    /// The release geometry shared by all events of a hanging filament.
    static func hangingShape(
        _ configuration: WSSSlimeConfiguration, drawing: Placement
    ) -> HangingRelease {
        let size = configuration.dropSize
        return HangingRelease(
            configuration, tilt: drawing.anchorTilt,
            diameters: configuration.variesSize ? configuration.dropSizeBounds : size...size)
    }

    /// The automatic cycle of a hanging filament in animation seconds.
    static func hangingDuration(
        _ configuration: WSSSlimeConfiguration, anchorTilt: Float, longitudinalScale: Float
    ) -> Double {
        let size = configuration.dropSize
        let nominal = HangingRelease(configuration, tilt: anchorTilt, diameters: size...size)
        let duration = cycleDuration(distance: nominal.travel(size) / longitudinalScale)
        guard configuration.variesSize else { return duration }
        let sizes = configuration.dropSizeBounds
        let shape = HangingRelease(configuration, tilt: anchorTilt, diameters: sizes)
        return sizedDuration(
            duration, release: release,
            travels: [shape.travel(sizes.lowerBound), shape.travel(sizes.upperBound)],
            longitudinalScale: longitudinalScale)
    }

    static func directFrame(
        phase: Double, fallAge: Double, configuration: WSSSlimeConfiguration,
        releaseOffset: Float, longitudinalScale: Float
    ) -> Frame {
        let radius = configuration.dropSize * 0.5
        let travel = configuration.distance - releaseOffset
        let growth = ramp(Float(phase / directRelease))
        let falling = fall(
            age: Float(fallAge), travel: travel, longitudinalScale: longitudinalScale)
        let stretch = ramp(falling.distance / 90)
        return Frame(
            stem: [],
            neck: SIMD4(anchor.x, anchor.y, 0, 0),
            drop: SIMD4(
                anchor.x, anchor.y + releaseOffset * growth + falling.distance,
                max(0.01, radius * growth * (1 - 0.14 * stretch)),
                max(0.01, radius * growth * (1 + 0.35 * growth + 0.15 * stretch))),
            visibility: falling.distance >= travel ? 0 : growth * falling.visibility)
    }

    /// The automatic cycle of a hanging filament, placed like the layer draws it.
    static func hangingThreadFrame(
        at time: Double, configuration: WSSSlimeConfiguration, drawing: Placement
    ) -> Frame {
        let value = hangingCycle(
            at: time, configuration: configuration, anchorTilt: drawing.anchorTilt,
            longitudinalScale: drawing.longitudinalScale)
        return spawned(
            value.frame, phase: value.phase, event: value.event, configuration: configuration,
            drawing: drawing)
    }

    /// The automatic cycle at the anchor, without a spawn position.
    static func frame(
        at time: Double, configuration: WSSSlimeConfiguration = .init(), anchorTilt: Float = 0,
        longitudinalScale: Float = 1
    ) -> Frame {
        hangingCycle(
            at: time, configuration: configuration, anchorTilt: anchorTilt,
            longitudinalScale: longitudinalScale
        ).frame
    }

    private static func hangingCycle(
        at time: Double, configuration: WSSSlimeConfiguration, anchorTilt: Float,
        longitudinalScale: Float
    ) -> (frame: Frame, phase: Double, event: UInt64) {
        let size = configuration.dropSize
        let shape = HangingRelease(
            configuration, tilt: anchorTilt,
            diameters: configuration.variesSize ? configuration.dropSizeBounds : size...size)
        let duration = hangingDuration(
            configuration, anchorTilt: anchorTilt, longitudinalScale: longitudinalScale)
        let cycle = cyclePhase(at: time, duration: duration, configuration: configuration)
        let frame = hangingFrame(
            phase: cycle.phase, fallAge: nil,
            configuration: configuration.sized(event: cycle.event),
            anchorTilt: anchorTilt, longitudinalScale: longitudinalScale, shape: shape,
            includeStem: true)
        return (frame, cycle.phase, cycle.event)
    }

    static func hangingFrame(
        phase: Double, fallAge: Double?, configuration: WSSSlimeConfiguration, anchorTilt: Float,
        longitudinalScale: Float, shape: HangingRelease, includeStem: Bool
    ) -> Frame {
        let lengthScale = shape.lengthScale
        let fit = shape.fit
        let travel = shape.travel(configuration.dropSize)
        let dropSize = configuration.dropSize / referenceDropSize
        let widthFactor = configuration.width / referenceWidth
        let age = Float(phase)
        let fall = max(0, Float(phase - release))
        let growth = ramp((age - 0.30) / 3.1)
        let stretch = ramp((age - 2.45) / 1.35)
        let settling = ramp(fall / Float(retractionDuration))
        // The tip draws in faster than the lateral bend relaxes, then slows into the pad.
        let retract = settling + 0.60 * settling * (1 - settling)
        let reach =
            (5 + (configuration.length - 20) * growth + 15 * stretch) * (1 - retract)
            + 5 * retract
        let relaxedBend = 1 - settling
        let bend = (6 * growth + 1.2 * sin(age * 2) * growth * (1 - stretch)) * relaxedBend
        let gathering = 4 * settling * (1 - settling)
        let bulgeCenter = 1 - 0.36 * settling
        let line = Centerline(
            reach: reach, tilt: anchorTilt, bend: bend, sway: 2.5 * growth * relaxedBend)
        let stem =
            includeStem
            ? (0...segments).map { index -> SIMD4<Float> in
                let u = Float(index) / Float(segments)
                let taper = 9 * (1 - u) * (1 - 0.38 * stretch * u * (1 - retract))
                // The existing round-ended tube gathers material near its tip, then into the stem.
                let bulge = 3.8 * gathering * u * (1 - ramp(abs(u - bulgeCenter) / 0.48))
                let longitudinal = u + 0.24 * gathering * u * (1 - u)
                let point =
                    anchor + (line.point(at: reach * longitudinal) - anchor) * (lengthScale * fit)
                return SIMD4(point.x, point.y, (taper + bulge) * widthFactor, 0)
            } : []

        let falling = Self.fall(
            age: fallAge.map(Float.init) ?? fall, travel: travel,
            longitudinalScale: longitudinalScale)
        let distance = falling.distance
        let dropCenter: SIMD2<Float>
        if fall > 0 || fallAge != nil {
            dropCenter = anchor + shape.vector(configuration.dropSize) * fit + SIMD2(0, distance)
        } else {
            dropCenter =
                anchor
                + ((line.tip - anchor) * lengthScale + line.tipTangent
                    * (stretch * shape.dropOffset(configuration.dropSize)))
                * fit
        }
        let drop = SIMD4(
            dropCenter.x, dropCenter.y,
            (1.2 + 8.3 * growth - 1.4 * ramp(distance / 90)) * dropSize,
            (1.2 + 8.3 * growth + 4 * stretch + 2 * ramp(distance / 90)) * dropSize)
        let neckCenter =
            anchor
            + ((line.tip - anchor) * lengthScale + line.tipTangent * (5 * stretch)) * fit
        let neck = SIMD4(
            neckCenter.x, neckCenter.y, 4.5 * growth * (1 - stretch) * widthFactor, 0)
        // The resting stub is 5 long; a filament counts as present once it has
        // grown beyond it by half of what it can, at most by 18.
        let emerged = ramp((reach - 5) / min(18, (configuration.length - 5) * 0.5))
        return Frame(
            stem: stem, neck: neck, drop: drop,
            visibility: fallAge != nil && distance >= travel
                ? 0 : ramp((age - 0.4) / 0.6) * falling.visibility,
            rootPresence: emerged, tipPresence: fall > 0 || fallAge != nil ? 1 : emerged)
    }

    /// What is drawn of an event without the material at its anchor: the stub
    /// that only gathers there thins out with it. A released drop stays whole.
    static func withoutAnchor(_ frame: Frame) -> Frame {
        var result = frame
        let root = frame.rootPresence
        result.stem = frame.stem.map { SIMD4($0.x, $0.y, $0.z * root, $0.w) }
        result.neck.z *= root
        let tip = frame.tipPresence
        if tip < 1 {
            result.drop.z = max(0.01, frame.drop.z * tip)
            result.drop.w = max(0.01, frame.drop.w * tip)
            // Below a pixel a drop fades, so that no dot remains.
            result.visibility *=
                min(1, min(result.drop.z, result.drop.w))
                * (tip > 0 ? 1 : 0)
        }
        return result
    }
}

struct WSSSlimePrototypeRenderer {
    private let pipeline: MTLRenderPipelineState

    init(device: MTLDevice, refraction: Bool = false) throws {
        var options: MTLCompileOptions?
        if refraction {
            let variant = MTLCompileOptions()
            variant.preprocessorMacros = ["SLIME_REFRACT": NSNumber(value: 1)]
            options = variant
        }
        let library = try device.makeLibrary(source: Self.shader, options: options)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "slimeVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "slimeFragment")
        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = .bgra8Unorm
        // Refraction composes the result itself, from the target it reads.
        attachment.isBlendingEnabled = !refraction
        attachment.sourceRGBBlendFactor = .one
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
    }

    func encode(
        at time: Double, material: WSSSlimePrototype.Material,
        configuration: WSSSlimeConfiguration = .init(),
        transform: WSSImageTransform? = nil, canvas: SIMD2<Float> = WSSSlimePrototype.canvas,
        crop: SIMD2<Float> = SIMD2(repeating: 1), takes: [UInt64: WSSSlimePuddleTake] = [:],
        encoder: MTLRenderCommandEncoder
    ) {
        let anchor = WSSSlimePrototype.anchor
        let placement =
            transform
            ?? WSSImageTransform(
                center: SIMD2(anchor.x, canvas.y - anchor.y),
                size: SIMD2(repeating: WSSSlimeLayer.referenceSize))
        let drawing = WSSSlimePrototype.Placement(placement, direction: configuration.direction)
        encoder.setRenderPipelineState(pipeline)
        var projection = [
            SIMD4(placement.center.x, placement.center.y, anchor.x, anchor.y),
            SIMD4(drawing.axisX.x, drawing.axisX.y, drawing.axisY.x, drawing.axisY.y),
            SIMD4(canvas.x, canvas.y, crop.x, crop.y),
        ]
        // Each event is drawn in its own local quads around its own anchor.
        Self.visit(
            at: time, configuration: configuration, drawing: drawing, takes: takes
        ) { frame, detached in
            let center = placement.center + frame.origin
            projection[0] = SIMD4(center.x, center.y, anchor.x, anchor.y)
            projection.withUnsafeBytes {
                encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 1)
            }
            self.draw(
                frame, detached: detached, material: material, configuration: configuration,
                drawing: drawing, encoder: encoder)
        }
    }

    /// The box in scene pixels around everything `encode` draws, or nil for nothing.
    /// Shares the walk over the events with `encode`.
    static func sceneBounds(
        at time: Double, configuration: WSSSlimeConfiguration, transform: WSSImageTransform,
        canvas: SIMD2<Float>, takes: [UInt64: WSSSlimePuddleTake] = [:]
    ) -> (low: SIMD2<Float>, high: SIMD2<Float>)? {
        let anchor = WSSSlimePrototype.anchor
        let drawing = WSSSlimePrototype.Placement(transform, direction: configuration.direction)
        var low = SIMD2<Float>(repeating: .greatestFiniteMagnitude)
        var high = -low
        visit(at: time, configuration: configuration, drawing: drawing, takes: takes) {
            frame, detached in
            let center = transform.center + frame.origin
            let boxes =
                detached
                ? [dropBounds(frame.drop)] : drawBounds(frame: frame, drawing: drawing)
            for box in boxes {
                for corner in [
                    SIMD2(box.x, box.y), SIMD2(box.z, box.y), SIMD2(box.x, box.w),
                    SIMD2(box.z, box.w),
                ] {
                    let local = corner - anchor
                    let point =
                        center + drawing.axisX * local.x + drawing.axisY * local.y
                    low = simd_min(low, point)
                    high = simd_max(high, point)
                }
            }
        }
        return low.x <= high.x ? (low, high) : nil
    }

    /// Calls `draw` for every shape of every formation, in drawing order, with the
    /// frame as it is drawn and whether it is a detached drop.
    private static func visit(
        at time: Double, configuration: WSSSlimeConfiguration,
        drawing: WSSSlimePrototype.Placement, takes: [UInt64: WSSSlimePuddleTake],
        draw: (WSSSlimePrototype.Frame, Bool) -> Void
    ) {
        func shape(_ frame: WSSSlimePrototype.Frame, event: UInt64, detached: Bool) {
            var detached = detached
            var frame = frame
            // Only the free drop changes: a puddle draws a taken one.
            switch takes[event] {
            case .approaching: frame.visibility = 1
            case .taken: frame.visibility = 0
            case nil: break
            }
            if configuration.spawnsInRectangle {
                // Without a pad only the drop remains, if anything.
                detached = frame.padVisibility <= 0
                if detached, frame.visibility <= 0 { return }
            }
            draw(frame, detached)
        }
        // Every formation draws its earlier drops and its current shape, above
        // the formations before it.
        for formation in 0..<configuration.activeFormations {
            let own = configuration.formation(formation)
            if configuration.timing == .fixedInterval {
                let frames = WSSSlimePrototype.fixedFrames(
                    at: time, configuration: own, drawing: drawing)
                for (drop, index) in zip(frames.previousDrops, frames.previousEvents) {
                    shape(drop, event: WSSSlimeFormation.event(formation, index), detached: true)
                }
                shape(
                    frames.source,
                    event: WSSSlimeFormation.event(formation, frames.sourceEvent), detached: false)
            } else {
                let frame: WSSSlimePrototype.Frame
                switch configuration.mode {
                case .hangingThread:
                    frame = WSSSlimePrototype.hangingThreadFrame(
                        at: time, configuration: own, drawing: drawing)
                case .directDrop:
                    frame = WSSSlimePrototype.directDropFrame(
                        at: time, configuration: own, drawing: drawing)
                case .surfaceFlow:
                    // Drawn by WSSSlimeFlowRenderer, never by this one.
                    return
                }
                let index =
                    takes.isEmpty
                    ? 0
                    : WSSSlimePrototype.cycleEvent(
                        at: time, configuration: own, drawing: drawing)
                shape(frame, event: WSSSlimeFormation.event(formation, index), detached: false)
            }
        }
    }

    private func draw(
        _ frame: WSSSlimePrototype.Frame, detached: Bool, material: WSSSlimePrototype.Material,
        configuration: WSSSlimeConfiguration, drawing: WSSSlimePrototype.Placement,
        encoder: MTLRenderCommandEncoder
    ) {
        let reflection = configuration.reflectionColor
        // A detached drop has no anchor to hide.
        let hidesAnchor =
            !detached && !configuration.showsAnchor && configuration.mode == .hangingThread
        let frame = hidesAnchor ? WSSSlimePrototype.withoutAnchor(frame) : frame
        let parameters = [
            frame.neck, frame.drop, material.tintAndOpacity,
            SIMD4(
                frame.visibility, configuration.gloss, configuration.opacity,
                detached ? -1 : frame.stem.isEmpty ? 0 : hidesAnchor ? 2 : 1),
            SIMD4(reflection.red, reflection.green, reflection.blue, frame.padVisibility),
            drawing.padTransform,
        ]
        if frame.stem.isEmpty {
            var unusedStem = SIMD4<Float>.zero
            encoder.setFragmentBytes(
                &unusedStem, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
        } else {
            frame.stem.withUnsafeBytes {
                encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0)
            }
        }
        parameters.withUnsafeBytes {
            encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1)
        }
        let boundsList =
            detached
            ? [Self.dropBounds(frame.drop)] : Self.drawBounds(frame: frame, drawing: drawing)
        for var bounds in boundsList {
            encoder.setVertexBytes(&bounds, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
    }

    static func drawBounds(
        frame: WSSSlimePrototype.Frame, drawing: WSSSlimePrototype.Placement
    ) -> [SIMD4<Float>] {
        let anchor = WSSSlimePrototype.anchor
        let padExtent = drawing.padExtent + SIMD2<Float>(repeating: 2)
        var bounds = SIMD4(
            anchor.x - padExtent.x, anchor.y - padExtent.y,
            anchor.x + padExtent.x, anchor.y + padExtent.y)
        for sample in frame.stem + [frame.neck] {
            bounds.x = min(bounds.x, sample.x - sample.z - 2)
            bounds.y = min(bounds.y, sample.y - sample.z - 2)
            bounds.z = max(bounds.z, sample.x + sample.z + 2)
            bounds.w = max(bounds.w, sample.y + sample.z + 2)
        }
        guard frame.visibility > 0 else { return [bounds] }
        let dropBounds = Self.dropBounds(frame.drop)
        // Separated quads omit the empty path between the pad and a distant drop.
        // Overlapping quads and the connected neck keep a single coverage evaluation.
        if frame.neck.z <= 0.001,
            bounds.z <= dropBounds.x || dropBounds.z <= bounds.x
                || bounds.w <= dropBounds.y || dropBounds.w <= bounds.y
        {
            return [bounds, dropBounds]
        }
        return [
            SIMD4(
                min(bounds.x, dropBounds.x), min(bounds.y, dropBounds.y),
                max(bounds.z, dropBounds.z), max(bounds.w, dropBounds.w))
        ]
    }

    private static func dropBounds(_ drop: SIMD4<Float>) -> SIMD4<Float> {
        SIMD4(drop.x - drop.z - 2, drop.y - drop.w - 2, drop.x + drop.z + 2, drop.y + drop.w + 2)
    }

    /// Surface description and material shading, shared with surface flow.
    static let materialSource = """
        struct Surface {
            float distance;
            float radius;
            float2 slope;
        };

        float4 shadeMaterial(
            Surface surface, float4 material, float coverage, float thickness, float intensity,
            float3 reflection
        ) {
            float2 slope = surface.slope * rsqrt(max(1.0f, dot(surface.slope, surface.slope)));
            float3 normal = float3(slope, sqrt(max(0.0f, 1 - dot(slope, slope))));
            // Two broad reflections with different orientations over a tinted body.
            float diffuse = saturate(dot(normal, float3(-0.49, -0.39, 0.78)));
            float key = smoothstep(0.64f, 1.0f, dot(normal, float3(-0.42, -0.38, 0.824)));
            float fill = smoothstep(0.60f, 1.0f, dot(normal, float3(0.60, 0.35, 0.72)));
            float rim = 1 - normal.z;
            float gloss = intensity * (0.38f * key * key + 0.13f * fill) * mix(0.35f, 1.0f, thickness);
            float alpha = coverage * saturate(
                material.a * mix(0.45f, 1.0f, thickness) + 0.22f * gloss + 0.06f * rim);
            float3 body = material.rgb * mix(0.54f, 1.02f, diffuse);
            float3 color = mix(body, reflection, gloss);
            return float4(color * alpha, alpha);
        }

        #ifdef SLIME_REFRACT
        // Light refraction: the scene behind the surface, seen through it. `backdrop`
        // is a copy of the target from before the layer. `current` is the target
        // itself, which holds earlier parts of the same layer; the shifted lookup only
        // adds its change against the unshifted one to it, so that overlapping parts
        // of one layer keep each other and nothing outside the shape changes.
        // `refraction`: x the strength 0…1, y output pixels per scene pixel.
        // `range` is the local radius in scene pixels; it bounds the offset and the
        // fade towards the contour.
        float4 refractedMaterial(
            float4 shaded, float4 current, float distance, float range, float2 slope,
            float coverage, float2 pixel, texture2d<float> backdrop, constant float4 &refraction
        ) {
            constexpr sampler scene(coord::pixel, filter::linear, address::clamp_to_edge);
            float depth = saturate(-distance / max(range, 1.0f));
            float edge = smoothstep(0.0f, 0.55f, depth) * coverage;
            float2 bent = slope * rsqrt(max(1.0f, dot(slope, slope)));
            float reach = min(30.0f, 1.5f * range) * refraction.x * refraction.y;
            float3 shifted = backdrop.sample(scene, pixel - bent * (reach * edge)).rgb;
            float3 straight = backdrop.sample(scene, pixel).rgb;
            float3 color = shaded.rgb + (current.rgb + shifted - straight) * (1.0f - shaded.a);
            return float4(saturate(color), shaded.a + current.a * (1.0f - shaded.a));
        }
        #define SLIME_REFRACTED(shaded, distance, range, slope, coverage) refractedMaterial(shaded, current, distance, range, slope, coverage, in.position.xy, backdrop, refraction)
        #define SLIME_REFRACT_ARGUMENTS , texture2d<float> backdrop [[texture(12)]], constant float4 &refraction [[buffer(12)]], float4 current [[color(0)]]
        // Where nothing is drawn, a refracting pipeline keeps the target as it is.
        #define SLIME_NOTHING current
        #else
        #define SLIME_NOTHING float4(0)
        #define SLIME_REFRACTED(shaded, distance, range, slope, coverage) (shaded)
        #define SLIME_REFRACT_ARGUMENTS
        #endif
        """

    private static let shader = """
        #include <metal_stdlib>
        using namespace metal;

        struct Raster { float4 position [[position]]; float2 p; };

        vertex Raster slimeVertex(
            uint id [[vertex_id]], constant float4 &bounds [[buffer(0)]],
            constant float4 *projection [[buffer(1)]]
        ) {
            float2 uv = float2(id & 1, id >> 1);
            float2 p = mix(bounds.xy, bounds.zw, uv);
            float2 local = p - projection[0].zw;
            float2 scene = projection[0].xy + projection[1].xy * local.x + projection[1].zw * local.y;
            float2 clip = (scene / projection[2].xy * 2 - 1) / projection[2].zw;
            return { float4(clip, 0, 1), p };
        }

        \(materialSource)

        Surface ellipse(float2 p, float4 shape) {
            float2 q = (p - shape.xy) / shape.zw;
            return { (length(q) - 1) * min(shape.z, shape.w), shape.z,
                q * min(shape.z, shape.w) / shape.zw };
        }

        Surface tube(float2 p, float4 a, float4 b) {
            float2 axis = b.xy - a.xy;
            float lengthSquared = max(dot(axis, axis), 0.00001f);
            float t = clamp(dot(p - a.xy, axis) / lengthSquared, 0.0, 1.0);
            float2 delta = p - mix(a.xy, b.xy, t);
            float r = mix(a.z, b.z, t);
            float inverseLength = rsqrt(lengthSquared);
            float2 tangent = axis * inverseLength;
            float2 lateral = float2(tangent.y, -tangent.x);
            float taper = clamp((a.z - b.z) * inverseLength, -0.5f, 0.5f);
            float2 slope = delta / max(r, 0.1f) + tangent * taper;
            // Small longitudinal changes in apparent surface curvature break up the reflection.
            slope += lateral * (0.13f * sin((p.y - 83) * 0.16f)
                + 0.06f * sin((p.y - 83) * 0.37f));
            return { length(delta) - r, r, slope };
        }

        Surface nearest(Surface a, Surface b) { return a.distance <= b.distance ? a : b; }

        fragment float4 slimeFragment(
            Raster in [[stage_in]], constant float4 *stem [[buffer(0)]],
            constant float4 *params [[buffer(1)]] SLIME_REFRACT_ARGUMENTS
        ) {
            float2 p = in.p;
            if (params[3].w < 0) {
                Surface drop = ellipse(p, params[1]);
                float aa = max(length(dfdx(p)) + length(dfdy(p)), 0.001) * 0.5;
                float coverage = (1 - smoothstep(-aa, aa, drop.distance)) * params[3].x;
                float thickness = smoothstep(0.0, 9.0, drop.radius);
                return SLIME_REFRACTED(
                    shadeMaterial(drop, params[2], coverage, thickness, params[3].y, params[4].rgb)
                        * params[3].z,
                    drop.distance, drop.radius, drop.slope, coverage);
            }
            float2 anchor = float2(240, 83);
            float2 relative = p - anchor;
            float4 pad = params[5];
            float2 padPoint = float2(dot(pad.xy, relative), dot(pad.zw, relative));
            Surface surface = ellipse(padPoint, float4(0, 0, 16, 8));
            // Transform the pad normal and convert its signed distance into drawing space.
            float2 localSlope = surface.slope;
            surface.slope = pad.xy * localSlope.x + pad.zw * localSlope.y;
            float slopeLength = length(localSlope);
            if (slopeLength > 0.0001f) {
                surface.distance *= slopeLength / max(length(surface.slope), 0.0001f);
            }
            if (params[3].w > 1.5) {
                // A hidden anchor: only the filament and the drop make the surface.
                surface = { 1e6, 0.0, float2(0.0) };
            }
            if (params[3].w > 0) {
                for (uint i = 0; i < \(WSSSlimePrototype.segments); ++i) {
                    surface = nearest(surface, tube(p, stem[i], stem[i + 1]));
                }
            }
            float4 neck = params[0], drop = params[1], material = params[2];
            if (neck.z > 0.001) {
                surface = nearest(surface, tube(p, stem[\(WSSSlimePrototype.segments)], neck));
                surface = nearest(surface, tube(p, neck, float4(drop.xy, neck.z * 0.5, 0)));
            }
            float aa = max(length(dfdx(p)) + length(dfdy(p)), 0.001) * 0.5;
            Surface falling = ellipse(p, drop);
            float visibility = params[3].x;
            // Hide the free drop by fading its coverage, without layering alpha over the stem.
            float bodyCoverage = (1 - smoothstep(-aa, aa, surface.distance)) *
                smoothstep(0.0, aa, surface.radius);
            float padCoverage = params[4].w;
            bodyCoverage *= padCoverage;
            float dropCoverage = (1 - smoothstep(-aa, aa, falling.distance)) * visibility;
            if (dropCoverage > 0 && (falling.distance < surface.distance || bodyCoverage == 0)) {
                // Coverage remains the union; shading follows the nearest contour.
                float weight = bodyCoverage == 0 ? 1.0 : visibility;
                surface.radius = mix(surface.radius, falling.radius, weight);
                surface.slope = mix(surface.slope, falling.slope, weight);
            }
            if (padCoverage < 1 && dropCoverage > 0) {
                // A fading pad hands its shading over to the drop without a step.
                surface.radius = mix(falling.radius, surface.radius, padCoverage);
                surface.slope = mix(falling.slope, surface.slope, padCoverage);
            }
            float coverage = max(bodyCoverage, dropCoverage);
            float thickness = smoothstep(0.0, 9.0, surface.radius);
            return SLIME_REFRACTED(
                shadeMaterial(surface, material, coverage, thickness, params[3].y, params[4].rgb)
                    * params[3].z,
                surface.distance, surface.radius, surface.slope, coverage);
        }
        """
}
