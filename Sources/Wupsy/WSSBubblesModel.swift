import Foundation
import simd

/// Stateless bubble model: every bubble is a pure function of the configuration, the seed, the
/// slot and the event index of the slot, and the scene time. Nothing is remembered between
/// frames, so seeking, pausing, stepping and thumbnails all give the same picture for the same
/// time. Scene units, Y up; directions count 0° up and 90° right.
enum WSSBubblesModel {
    /// One drawn bubble.
    struct Instance: Equatable {
        /// Center x, y, radius, alpha.
        var a = SIMD4<Float>()
        /// Deformation, axis angle, seed, film time.
        var b = SIMD4<Float>()
        /// Burst phase (negative: none), burst variant, blur, reserved.
        var c = SIMD4<Float>()
        /// Quad extent in radii, depth, reserved, reserved.
        var d = SIMD4<Float>()
    }

    struct Frame: Equatable {
        var bubbles: [Instance] = []
        /// Center x, y, radius, alpha of each burst droplet.
        var droplets: [SIMD4<Float>] = []
        /// Sum of the quad areas in scene units squared.
        var quadArea = 0.0
        /// Corners of the area that the lookups of refraction can reach, in scene units.
        var low = SIMD2<Float>(repeating: .greatestFiniteMagnitude)
        var high = SIMD2<Float>(repeating: -.greatestFiniteMagnitude)
        var isEmpty: Bool { bubbles.isEmpty && droplets.isEmpty }
    }

    // MARK: Random streams

    /// Independent streams: the stream constant is mixed into the seed, so that changing one
    /// attribute never changes another.
    enum Stream: UInt32 {
        case phase = 0x4255_5048
        case period = 0x4255_5052
        case depth = 0x4255_445A
        case jitter = 0x4255_4A54
        case posA = 0x4255_5041
        case posB = 0x4255_5042
        case size = 0x4255_535A
        case speed = 0x4255_5350
        case dir = 0x4255_4452
        case swayPhase = 0x4255_5351
        case swayFrequency = 0x4255_5346
        case turnPhase = 0x4255_5450
        case turnFrequency = 0x4255_5446
        case wobble = 0x4255_5742
        case life = 0x4255_4C46
        case end = 0x4255_454E
        case holeSeed = 0x4255_4853
        case drop = 0x4255_4450
    }

    /// Output `index` of SplitMix64 started at `seed << 32 | stream`, as a value in [0, 1).
    static func unit(_ seed: UInt32, _ stream: Stream, _ index: UInt64) -> Double {
        let state = UInt64(seed) << 32 | UInt64(stream.rawValue)
        var z = (state &+ index &* 0x9E37_79B9_7F4A_7C15) &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) / 9_007_199_254_740_992.0
    }

    /// Index of event `k` of a slot. Events before the scene start have a negative `k`.
    static func eventID(_ slot: Int, _ k: Int) -> UInt64 {
        UInt64(slot) &* 0x1_0000_0000 &+ UInt64(truncatingIfNeeded: Int64(k) + 0x4000_0000)
    }

    // MARK: Time grid

    /// Period, phase and start jitter of a slot. Event k starts at
    /// `(k − phase) × period + jitter × (2u − 1)`, so that the equilibrium already exists at
    /// time zero; the life never exceeds the period minus twice the jitter.
    static func slot(_ c: WSSBubblesConfiguration, _ i: Int) -> (
        period: Double, phase: Double, jitter: Double
    ) {
        let lifeMax = c.life * (1 + c.lifeSpread)
        let window = lifeMax + (c.end.pops ? c.popDuration : 0)
        let uPeriod = unit(c.seed, .period, UInt64(i))
        let uPhase = unit(c.seed, .phase, UInt64(i))
        let period = window * (1.15 + 0.35 * (1 - c.regularity) * uPeriod)
        let phase =
            c.regularity * (Double(i) / Double(max(1, c.slots))) + (1 - c.regularity) * uPhase
        let jitter = 0.5 * (period - window) * 0.9 * (1 - c.regularity)
        return (period, phase, jitter)
    }

    /// Direction and perpendicular of an angle in degrees, 0 up and 90 right, Y up.
    static func axes(_ degrees: Double) -> (direction: SIMD2<Double>, normal: SIMD2<Double>) {
        let a = degrees * .pi / 180
        return (SIMD2(sin(a), cos(a)), SIMD2(cos(a), -sin(a)))
    }

    /// First positive time at which a quadratic path leaves the interval [lo, hi].
    static func leaves(_ x0: Double, _ v: Double, _ a: Double, _ lo: Double, _ hi: Double) -> Double
    {
        if x0 < lo || x0 > hi { return 0 }
        var best = Double.infinity
        for bound in [lo, hi] {
            if abs(a) < 1e-9 {
                if abs(v) > 1e-9 {
                    let t = (bound - x0) / v
                    if t > 0 { best = min(best, t) }
                }
            } else {
                let disc = v * v - 2 * a * (x0 - bound)
                if disc >= 0 {
                    let s = disc.squareRoot()
                    for t in [(-v - s) / a, (-v + s) / a] where t > 0 { best = min(best, t) }
                }
            }
        }
        return best
    }

    struct Event {
        let slot: Int
        let k: Int
        let start: Double
        let body: Double
        let total: Double
        let pops: Bool
        let variant: WSSBubblesEnd
        let origin: SIMD2<Double>
        let direction: SIMD2<Double>
        let normal: SIMD2<Double>
        let speed: Double
        let radius: Double
        let alpha: Double
        let depth: Double
        let blur: Double
        let seed: Double
        let swayFrequency: Double
        let swayPhase: Double
        let swayAmplitude: Double
        let turnFrequencyA: Double
        let turnPhaseA: Double
        let turnAmplitude: Double
        let turnFrequencyB: Double
        let turnPhaseB: Double
        let wobblePhase: Double
        let baseLife: Double
    }

    /// Event `k` of slot `i`, or nil where it does not exist (events before the scene start
    /// with an empty start).
    static func event(
        _ c: WSSBubblesConfiguration, _ i: Int, _ k: Int, canvas: SIMD2<Double>,
        mask: WSSBubblesMaskDistribution? = nil
    ) -> Event? {
        let s = slot(c, i)
        let id = eventID(i, k)
        let seed = c.seed
        let start =
            (Double(k) - s.phase) * s.period + s.jitter * (2 * unit(seed, .jitter, id) - 1)
        if c.emptyStart && start < 0 { return nil }
        func u(_ stream: Stream) -> Double { unit(seed, stream, id) }
        // Depth is a property of the slot: slots are stratified by depth, so the slot order
        // is the far-to-near drawing order.
        let z = (Double(i) + unit(seed, .depth, UInt64(i))) / Double(max(1, c.slots))
        let far = (1 - z) * c.depthEffect
        let size = c.sizeMin + (c.sizeMax - c.sizeMin) * pow(u(.size), c.sizeSkew)
        let radius = size * (1 - 0.55 * far)
        let speed = c.speed * (1 + c.speedSpread * (2 * u(.speed) - 1)) * (1 - 0.5 * far)
        let angle = c.direction + c.directionSpread * (2 * u(.dir) - 1)
        let (direction, normal) = axes(angle)
        let ua = u(.posA)
        let ub = u(.posB)
        let origin: SIMD2<Double>
        switch c.source {
        case .scene: origin = SIMD2(ua * canvas.x, ub * canvas.y)
        case .region:
            origin = SIMD2(c.regionX + ua * c.regionWidth, c.regionY + ub * c.regionHeight)
        case .line:
            let a = c.lineAngle * .pi / 180
            let along = SIMD2(cos(a), sin(a))
            let across = SIMD2(-sin(a), cos(a))
            origin =
                SIMD2(c.sourceX, c.sourceY) + along * ((ua - 0.5) * c.lineLength)
                + across * (c.spread * (2 * ub - 1))
        case .point:
            let a = 2 * Double.pi * ua
            origin =
                SIMD2(c.sourceX, c.sourceY) + SIMD2(cos(a), sin(a)) * (c.spread * ub.squareRoot())
        case .mask:
            // Without paint there is no birth place and so no bubble. The mask only
            // decides where a bubble starts, never where it may go.
            guard let place = mask?.point(ua, ub) else { return nil }
            origin = place * canvas
        }
        let baseLife = max(0.5, c.life * (1 + c.lifeSpread * (2 * u(.life) - 1)))
        var body = baseLife
        if c.end == .leave {
            let velocity = direction * speed
            let tx = leaves(
                origin.x, velocity.x, direction.x * c.buoyancy, -radius, canvas.x + radius)
            let ty = leaves(
                origin.y, velocity.y, direction.y * c.buoyancy, -radius, canvas.y + radius)
            body = max(0.3, min(body, min(tx, ty)))
        }
        let pops = c.end.pops && u(.end) < c.popShare
        let variant: WSSBubblesEnd = c.end == .leave ? .leave : (pops ? c.end : .fade)
        let popDuration = pops ? c.popDuration : 0
        let turnPhase = 2 * Double.pi * u(.turnPhase)
        return Event(
            slot: i, k: k, start: start, body: body, total: body + popDuration, pops: pops,
            variant: variant, origin: origin, direction: direction, normal: normal, speed: speed,
            radius: radius, alpha: 1 - 0.55 * far, depth: z, blur: 0.35 * far,
            seed: u(.holeSeed),
            swayFrequency: c.swayFrequency * (0.7 + 0.6 * u(.swayFrequency)),
            swayPhase: 2 * Double.pi * u(.swayPhase),
            swayAmplitude: c.swayAmplitude * (1 - 0.5 * far),
            turnFrequencyA: c.turnFrequency * (0.7 + 0.6 * u(.turnFrequency)),
            turnPhaseA: turnPhase, turnAmplitude: c.turnAmplitude * (1 - 0.5 * far),
            turnFrequencyB: c.turnFrequency * (0.6 + 0.8 * u(.turnFrequency)),
            turnPhaseB: turnPhase * 0.37, wobblePhase: 2 * Double.pi * u(.wobble),
            baseLife: baseLife)
    }

    static func ease(_ x: Double) -> Double { 1 - pow(1 - min(1, max(0, x)), 3) }
    static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    /// All bubbles alive at `time`: for each slot, the events whose window contains the time.
    /// At most one event per slot is alive, so the count never exceeds the number of slots.
    static func frame(
        _ c: WSSBubblesConfiguration, canvas: SIMD2<Double>, time: Double,
        mask: WSSBubblesMaskDistribution? = nil
    ) -> Frame {
        var out = Frame()
        guard c.isEffective, time.isFinite, time >= 0 else { return out }
        if c.source == .mask, mask?.isEmpty != false { return out }
        for i in 0..<c.slots {
            let s = slot(c, i)
            let k0 = Int(floor(time / s.period + s.phase))
            for k in (k0 - 1)...(k0 + 1) {
                guard let e = event(c, i, k, canvas: canvas, mask: mask) else { continue }
                let age = time - e.start
                guard age >= 0, age < e.total else { continue }
                append(&out, c, e, age: age)
            }
        }
        return out
    }

    private static func append(
        _ out: inout Frame, _ c: WSSBubblesConfiguration, _ e: Event, age: Double
    ) {
        let ageC = min(age, e.body)
        let travel: Double = e.speed * ageC + 0.5 * c.buoyancy * ageC * ageC
        var pos: SIMD2<Double> = e.origin + e.direction * travel
        let swayArgument: Double = 2 * Double.pi * e.swayFrequency * ageC + e.swayPhase
        pos += e.normal * (e.swayAmplitude * sin(swayArgument))
        let turnA: Double = 2 * Double.pi * e.turnFrequencyA * ageC + e.turnPhaseA
        let turnB: Double = 2 * Double.pi * e.turnFrequencyB * ageC + e.turnPhaseB
        pos += e.direction * (e.turnAmplitude * sin(turnA))
        pos += e.normal * (0.7 * e.turnAmplitude * sin(turnB))
        var radius = e.radius * (1 + c.growth * ageC / e.baseLife)
        var alpha = e.alpha * c.opacity
        // Birth: a short grow-in, so that no bubble appears abruptly.
        let birth = smooth(0, 0.35, age)
        radius *= 0.35 + 0.65 * ease(birth)
        alpha *= birth
        var popPhase: Float = -1
        var variant: Float = 0
        var extent: Float = 1.35
        if age < e.body {
            if e.variant == .leave {
                alpha *= smooth(e.body, e.body - 0.3, age)
            } else if !e.pops {
                alpha *= smooth(e.body, e.body * (1 - c.fadeFraction), age)
            }
        } else {
            let q = (age - e.body) / max(0.001, c.popDuration)
            popPhase = Float(q)
            switch e.variant {
            case .widen:
                radius *= 1 + 0.3 * ease(q)
                alpha *= pow(1 - q, 2)
            case .ring: extent = 2.3
            default: break
            }
            variant = e.variant.shaderVariant
        }
        let wobbleRate: Double =
            2 * Double.pi * c.wobbleFrequency * (0.8 + 0.4 * sin(e.wobblePhase))
        let wobbleNow: Double = c.wobble * sin(wobbleRate * age + e.wobblePhase)
        let squash: Double = c.flatten * min(1.5, e.speed / 100)
        let deformation: Double = wobbleNow - squash
        // The shader shades in screen space with Y down, so the axis angle is given that way.
        let axis = atan2(-e.direction.y, e.direction.x)
        var instance = Instance()
        instance.a = SIMD4(Float(pos.x), Float(pos.y), Float(radius), Float(alpha))
        instance.b = SIMD4(
            Float(deformation), Float(axis), Float(e.seed), Float(age * c.filmSpeed + e.seed * 40))
        instance.c = SIMD4(popPhase, variant, Float(e.blur), 0)
        instance.d = SIMD4(extent, Float(e.depth), 0, 0)
        out.bubbles.append(instance)
        out.quadArea += pow(2 * radius * Double(extent), 2)
        // What the lookups of refraction can reach: the quad plus the largest offset.
        let reach =
            Float(radius)
            * (extent + (c.refraction == .none ? 0 : Float(c.refractionStrength * 1.2)))
        out.low = simd_min(out.low, SIMD2(Float(pos.x) - reach, Float(pos.y) - reach))
        out.high = simd_max(out.high, SIMD2(Float(pos.x) + reach, Float(pos.y) + reach))
        if popPhase >= 0, e.variant == .tearDroplets {
            let tau = age - e.body
            let count = c.dropletCount
            let id = eventID(e.slot, e.k)
            let duration = max(0.15, c.popDuration)
            for j in 0..<count {
                let ua = unit(c.seed, .drop, id &* 31 &+ UInt64(j))
                let ub = unit(c.seed, .drop, id &* 31 &+ UInt64(j) &+ 1000)
                let angle = 2 * Double.pi * (Double(j) + ua * 0.8) / Double(max(1, count))
                let v = radius * (2.2 + 2.6 * ub) / duration
                let drag = 5.0 / duration
                let reachOut = v * (1 - exp(-drag * tau)) / drag
                // Computed with Y down, as the burst was designed, then turned.
                let dx = pos.x + cos(angle) * (radius * 0.85 + reachOut)
                let dy = pos.y - (sin(angle) * (radius * 0.85 + reachOut) + 0.5 * 420 * tau * tau)
                let fade = max(0, 1 - tau / c.popDuration)
                let r = radius * (0.05 + 0.07 * ua) * (1 - 0.5 * (tau / c.popDuration))
                let drop = SIMD4<Float>(
                    Float(dx), Float(dy), Float(max(0.6, r)),
                    Float(pow(fade, 1.2) * e.alpha * c.opacity))
                out.droplets.append(drop)
                let dr = drop.z * 1.3
                out.low = simd_min(out.low, SIMD2(drop.x - dr, drop.y - dr))
                out.high = simd_max(out.high, SIMD2(drop.x + dr, drop.y + dr))
            }
        }
    }
}
