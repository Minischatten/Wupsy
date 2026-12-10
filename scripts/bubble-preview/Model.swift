// B2 prototype (air and soap bubbles), not part of the product.
//
// Stateless bubble model: every bubble is a pure function of seed, slot, event index and scene
// time. Nothing is remembered between frames. Canvas units are scene pixels with Y down;
// directions use 0° up and 90° right.
import Foundation
import simd

enum SourceKind: Int, CaseIterable {
    case scene, region, line, point
    var title: String { ["Ganze Szene", "Lokale Region", "Linienquelle", "Punktquelle"][rawValue] }
}

/// V0 leave, V1 fade, P0 widen and vanish, P1 skin tears, P2 skin and droplets, P3 ring wave.
enum EndMode: Int, CaseIterable {
    case leave, fade, widen, tear, tearDroplets, ring
    var title: String {
        [
            "V0 – Verlassen des Bereichs", "V1 – Sanftes Ausblenden",
            "P0 – Aufweiten und Verschwinden",
            "P1 – Hautrückzug / Aufreißen", "P2 – Hautrückzug mit Tröpfchen", "P3 – Ringwelle",
        ][rawValue]
    }
    var pops: Bool { rawValue >= 2 }
    /// Variant passed to the shader: 0 widen, 1 tear, 2 tear, 3 ring.
    var shaderVariant: Float { [0, 0, 0, 1, 2, 3][rawValue] }
}

struct Params: Equatable {
    // Material
    var bodyOpacity = 0.05
    var rimStrength = 0.55
    var rimPower = 2.2
    var glow = 0.3
    var tintR = 0.75
    var tintG = 0.9
    var tintB = 1.0
    var tintAmount = 0.5
    var spatial = 1.0
    var keyLight = 0.9
    var fillLight = 0.45
    var highlightSize = 1.0
    var counterLight = 0.3
    var darkRing = 0.0
    var darkWidth = 0.14
    var wobble = 0.04
    var flatten = 0.0
    var wobbleFreq = 0.9
    /// 0 off, 1 F1 cosine palette, 2 F2 three-wavelength two-beam interference.
    var film = 0
    var filmGain = 1.4
    var filmThickness = 1.0
    var filmSpeed = 1.0
    var filmGradient = 0.5
    // Refraction: 0 R0, 1 R1, 2 R2
    var refractMode = 0
    var refractStrength = 0.6
    /// 1 shrinks the picture inside (air in water), -1 magnifies.
    var refractSign = 1.0
    // Source
    var source = SourceKind.scene.rawValue
    var regionX = 560.0
    var regionY = 300.0
    var regionW = 800.0
    var regionH = 480.0
    var lineX = 960.0
    var lineY = 1000.0
    var lineLength = 400.0
    var lineAngle = 0.0
    var spread = 12.0
    // Emission
    var slots = 40
    var life = 14.0
    var lifeSpread = 0.3
    var regularity = 0.0
    var emptyStart = false
    var seed: UInt32 = 1
    // Motion
    var direction = 0.0
    var dirSpread = 6.0
    var speed = 60.0
    var speedSpread = 0.3
    var buoyancy = 0.0
    var swayAmp = 14.0
    var swayFreq = 0.25
    var turnAmp = 10.0
    var turnFreq = 0.07
    var growth = 0.3
    var sizeMin = 14.0
    var sizeMax = 70.0
    var sizeSkew = 1.7
    var depthEffect = 0.5
    // End
    var endMode = EndMode.fade.rawValue
    var popShare = 1.0
    var popDuration = 0.25
    var fadeFrac = 0.2
    var dropletCount = 8.0

    static let canvas = SIMD2<Double>(1920, 1080)
}

/// Material presets: starting points for experiments, not product defaults.
extension Params {
    mutating func applyMaterial(_ name: String) {
        var d = Params()
        // Keep everything that is not material.
        d.refractMode = refractMode
        d.source = source
        d.regionX = regionX
        d.regionY = regionY
        d.regionW = regionW
        d.regionH = regionH
        d.lineX = lineX
        d.lineY = lineY
        d.lineLength = lineLength
        d.lineAngle = lineAngle
        d.spread = spread
        d.slots = slots
        d.life = life
        d.lifeSpread = lifeSpread
        d.regularity = regularity
        d.emptyStart = emptyStart
        d.seed = seed
        d.direction = direction
        d.dirSpread = dirSpread
        d.speed = speed
        d.speedSpread = speedSpread
        d.buoyancy = buoyancy
        d.swayAmp = swayAmp
        d.swayFreq = swayFreq
        d.turnAmp = turnAmp
        d.turnFreq = turnFreq
        d.growth = growth
        d.sizeMin = sizeMin
        d.sizeMax = sizeMax
        d.sizeSkew = sizeSkew
        d.depthEffect = depthEffect
        d.endMode = endMode
        d.popShare = popShare
        d.popDuration = popDuration
        d.fadeFrac = fadeFrac
        d.dropletCount = dropletCount
        switch name {
        case "B":  // underwater air bubble
            d.bodyOpacity = 0.06
            d.rimStrength = 0.5
            d.rimPower = 3.0
            d.glow = 0.05
            d.tintR = 0.7
            d.tintG = 0.9
            d.tintB = 1.0
            d.tintAmount = 0.3
            d.keyLight = 1.0
            d.fillLight = 0.3
            d.counterLight = 0.5
            d.darkRing = 0.55
            d.darkWidth = 0.14
            d.wobble = 0.06
            d.flatten = 0.1
            d.wobbleFreq = 1.4
            d.refractStrength = 0.6
            d.refractSign = 1
        case "C":  // soap bubble
            d.bodyOpacity = 0.02
            d.rimStrength = 0.25
            d.rimPower = 2.5
            d.glow = 0.08
            d.tintR = 1
            d.tintG = 1
            d.tintB = 1
            d.tintAmount = 0.1
            d.keyLight = 0.7
            d.fillLight = 0.7
            d.counterLight = 0.3
            d.wobble = 0.05
            d.wobbleFreq = 0.8
            d.film = 2
            d.filmGain = 1.4
            d.filmThickness = 1.0
            d.filmSpeed = 1.0
            d.refractStrength = 0.15
            d.refractSign = 1
        default:  // A, decorative
            break
        }
        self = d
    }

    mutating func applyMotion(_ name: String) {
        switch name {
        case "float":  // free floating
            speed = 14
            speedSpread = 0.6
            direction = 0
            dirSpread = 180
            swayAmp = 30
            swayFreq = 0.18
            turnAmp = 40
            turnFreq = 0.05
            buoyancy = 0
            growth = 0
            life = 22
            lifeSpread = 0.35
        case "chain":  // regular bubble chain from a line source
            source = SourceKind.line.rawValue
            lineLength = 120
            lineAngle = 0
            lineX = 960
            lineY = 1010
            spread = 4
            speed = 90
            speedSpread = 0.1
            direction = 0
            dirSpread = 2
            swayAmp = 8
            swayFreq = 0.4
            turnAmp = 4
            regularity = 1
            lifeSpread = 0.05
            slots = 28
            life = 10
            growth = 0.6
            buoyancy = 8
            sizeMin = 16
            sizeMax = 30
        default:  // rising
            source = SourceKind.scene.rawValue
            speed = 60
            speedSpread = 0.3
            direction = 0
            dirSpread = 6
            swayAmp = 14
            swayFreq = 0.25
            turnAmp = 10
            turnFreq = 0.07
            buoyancy = 0
            growth = 0.3
            life = 14
            lifeSpread = 0.3
            regularity = 0
        }
    }
}

// MARK: Random

enum BubbleRandom {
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
        case swayFreq = 0x4255_5346
        case turnPhase = 0x4255_5450
        case turnFreq = 0x4255_5446
        case wobble = 0x4255_5742
        case life = 0x4255_4C46
        case end = 0x4255_454E
        case holeSeed = 0x4255_4853
        case filmSeed = 0x4255_464C
        case drop = 0x4255_4450
    }

    /// Output `index` of SplitMix64 started at `seed << 32 | stream` (the product's recurrence).
    static func unit(_ seed: UInt32, _ stream: Stream, _ index: UInt64) -> Double {
        let state = UInt64(seed) << 32 | UInt64(stream.rawValue)
        var z = (state &+ index &* 0x9E37_79B9_7F4A_7C15) &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) / 9_007_199_254_740_992.0
    }

    /// Index of one event of one slot; negative events (before scene start) are valid.
    static func event(_ slot: Int, _ k: Int) -> UInt64 {
        UInt64(slot) &* 0x1_0000_0000 &+ UInt64(truncatingIfNeeded: Int64(k) + 0x4000_0000)
    }
}

// MARK: Instances

struct BubbleInstance {
    var a = SIMD4<Float>()  // center x, y, radius, alpha
    var b = SIMD4<Float>()  // wobble, axis angle, seed, film time
    var c = SIMD4<Float>()  // pop phase (-1 none), variant, blur, reserved
    var d = SIMD4<Float>()  // quad extent in radii, depth, reserved, reserved
}

struct BubbleKey: Hashable {
    let slot: Int
    let k: Int
}

/// What the preview needs to draw and to answer a click.
struct BubbleFrame {
    var bubbles: [BubbleInstance] = []
    var keys: [BubbleKey] = []
    var popping: [Bool] = []
    var droplets: [SIMD4<Float>] = []
    /// Sum of the drawn quad areas in canvas px².
    var quadArea = 0.0
}

enum BubbleModel {
    struct Event {
        let slot: Int
        let k: Int
        let start: Double
        let body: Double
        let pops: Bool
        let variant: EndMode
        let total: Double
        // Motion
        let p0: SIMD2<Double>
        let dir: SIMD2<Double>
        let normal: SIMD2<Double>
        let speed: Double
        let radius: Double
        let alpha: Double
        let depth: Double
        let blur: Double
        let seed: Double
        let sway: (Double, Double, Double)  // frequency, phase, amplitude
        let turn: (Double, Double, Double, Double, Double)
        let wobblePhase: Double
        let baseLife: Double
    }

    /// Period, phase fraction and start jitter of a slot.
    static func slot(_ p: Params, _ i: Int) -> (period: Double, phase: Double, jitter: Double) {
        let lifeMax = p.life * (1 + p.lifeSpread)
        let window = lifeMax + (EndMode(rawValue: p.endMode)!.pops ? p.popDuration : 0)
        let uPer = BubbleRandom.unit(p.seed, .period, UInt64(i))
        let uPh = BubbleRandom.unit(p.seed, .phase, UInt64(i))
        let period = window * (1.15 + 0.35 * (1 - p.regularity) * uPer)
        let phase = p.regularity * (Double(i) / Double(max(1, p.slots))) + (1 - p.regularity) * uPh
        let jitter = 0.5 * (period - window) * 0.9 * (1 - p.regularity)
        return (period, phase, jitter)
    }

    static func rotated(_ degrees: Double) -> (SIMD2<Double>, SIMD2<Double>) {
        let a = degrees * .pi / 180
        return (SIMD2(sin(a), -cos(a)), SIMD2(cos(a), sin(a)))
    }

    /// First positive time at which a quadratic path leaves the interval [lo, hi].
    static func leave(_ x0: Double, _ v: Double, _ a: Double, _ lo: Double, _ hi: Double) -> Double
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

    /// The event k of slot i, with its start time, or nil when it must not exist (empty start).
    static func event(_ p: Params, _ i: Int, _ k: Int, forced: [BubbleKey: Double]) -> Event? {
        let s = slot(p, i)
        let id = BubbleRandom.event(i, k)
        let seed = p.seed
        let start =
            (Double(k) - s.phase) * s.period
            + s.jitter * (2 * BubbleRandom.unit(seed, .jitter, id) - 1)
        if p.emptyStart && start < 0 { return nil }
        let end = EndMode(rawValue: p.endMode)!
        let u = { (st: BubbleRandom.Stream) in BubbleRandom.unit(seed, st, id) }
        // Depth is a property of the slot: slots are stratified by depth, so the slot order
        // is the far-to-near drawing order.
        let z = (Double(i) + BubbleRandom.unit(seed, .depth, UInt64(i))) / Double(max(1, p.slots))
        let far = (1 - z) * p.depthEffect
        let size = p.sizeMin + (p.sizeMax - p.sizeMin) * pow(u(.size), p.sizeSkew)
        let radius = size * (1 - 0.55 * far)
        let speed = p.speed * (1 + p.speedSpread * (2 * u(.speed) - 1)) * (1 - 0.5 * far)
        let angle = p.direction + p.dirSpread * (2 * u(.dir) - 1)
        let (dir, normal) = rotated(angle)
        let canvas = Params.canvas
        var p0: SIMD2<Double>
        let ua = u(.posA)
        let ub = u(.posB)
        switch SourceKind(rawValue: p.source)! {
        case .scene: p0 = SIMD2(ua * canvas.x, ub * canvas.y)
        case .region:
            p0 = SIMD2(p.regionX + ua * p.regionW, p.regionY + ub * p.regionH)
        case .line:
            let a = p.lineAngle * .pi / 180
            let along = SIMD2(cos(a), sin(a))
            let across = SIMD2(-sin(a), cos(a))
            p0 =
                SIMD2(p.lineX, p.lineY) + along * ((ua - 0.5) * p.lineLength)
                + across * (p.spread * (2 * ub - 1))
        case .point:
            let a = 2 * Double.pi * ua
            p0 = SIMD2(p.lineX, p.lineY) + SIMD2(cos(a), sin(a)) * (p.spread * ub.squareRoot())
        }
        let baseLife = max(0.5, p.life * (1 + p.lifeSpread * (2 * u(.life) - 1)))
        var body = baseLife
        let acc = dir * p.buoyancy
        if end == .leave {
            let vel = dir * speed
            let tx = leave(p0.x, vel.x, acc.x, -radius, canvas.x + radius)
            let ty = leave(p0.y, vel.y, acc.y, -radius, canvas.y + radius)
            body = max(0.3, min(body, min(tx, ty)))
        }
        var pops = end.pops && u(.end) < p.popShare
        var variant = pops ? end : EndMode.fade
        if end == .leave { variant = .leave }
        if let t = forced[BubbleKey(slot: i, k: k)], t >= start, t - start < body {
            body = t - start
            pops = true
            variant = end.pops ? end : .tear
        }
        let popD = pops ? p.popDuration : 0
        return Event(
            slot: i, k: k, start: start, body: body, pops: pops, variant: variant,
            total: body + popD, p0: p0, dir: dir, normal: normal, speed: speed, radius: radius,
            alpha: 1 - 0.55 * far, depth: z,
            blur: 0.35 * far * p.depthEffect / max(0.01, p.depthEffect),
            seed: u(.holeSeed),
            sway: (
                p.swayFreq * (0.7 + 0.6 * u(.swayFreq)), 2 * .pi * u(.swayPhase),
                p.swayAmp * (1 - 0.5 * far)
            ),
            turn: (
                p.turnFreq * (0.7 + 0.6 * u(.turnFreq)), 2 * .pi * u(.turnPhase),
                p.turnAmp * (1 - 0.5 * far), p.turnFreq * (0.6 + 0.8 * u(.turnFreq)),
                2 * .pi * u(.turnPhase) * 0.37
            ), wobblePhase: 2 * .pi * u(.wobble), baseLife: baseLife)
    }

    static func ease(_ x: Double) -> Double { 1 - pow(1 - min(1, max(0, x)), 3) }
    static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    /// All bubbles alive at `time`: for each slot the events whose window contains the time.
    static func frame(
        _ p: Params, time: Double, forced: [BubbleKey: Double] = [:], pixelScale: Double = 1
    ) -> BubbleFrame {
        var out = BubbleFrame()
        let end = EndMode(rawValue: p.endMode)!
        for i in 0..<p.slots {
            let s = slot(p, i)
            let k0 = Int(floor(time / s.period + s.phase))
            for k in (k0 - 1)...(k0 + 1) {
                guard let e = event(p, i, k, forced: forced) else { continue }
                let age = time - e.start
                guard age >= 0, age < e.total else { continue }
                append(&out, p, e, age: age, end: end)
            }
        }
        return out
    }

    static func append(_ out: inout BubbleFrame, _ p: Params, _ e: Event, age: Double, end: EndMode)
    {
        let ageC = min(age, e.body)
        let travel: Double = e.speed * ageC + 0.5 * p.buoyancy * ageC * ageC
        var pos: SIMD2<Double> = e.p0 + e.dir * travel
        let swayArg: Double = 2 * Double.pi * e.sway.0 * ageC + e.sway.1
        pos += e.normal * (e.sway.2 * sin(swayArg))
        let turnA: Double = 2 * Double.pi * e.turn.0 * ageC + e.turn.1
        let turnB: Double = 2 * Double.pi * e.turn.3 * ageC + e.turn.4
        let alongTurn: SIMD2<Double> = e.dir * (e.turn.2 * sin(turnA))
        let acrossTurn: SIMD2<Double> = e.normal * (0.7 * e.turn.2 * sin(turnB))
        pos += alongTurn
        pos += acrossTurn
        var radius = e.radius * (1 + p.growth * ageC / e.baseLife)
        var alpha = e.alpha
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
                alpha *= smooth(e.body, e.body * (1 - p.fadeFrac), age)
            }
        } else {
            let q = (age - e.body) / max(0.001, p.popDuration)
            popPhase = Float(q)
            variant = end.shaderVariant
            switch e.variant {
            case .widen:
                radius *= 1 + 0.3 * ease(q)
                alpha *= pow(1 - q, 2)
            case .ring:
                extent = 2.3
            default: break
            }
            if e.variant == .tear || e.variant == .tearDroplets {
                variant = e.variant == .tear ? 1 : 2
            }
            if e.variant == .ring { variant = 3 }
        }
        let wobbleRate: Double = 2 * Double.pi * p.wobbleFreq * (0.8 + 0.4 * sin(e.wobblePhase))
        let wobbleNow: Double = p.wobble * sin(wobbleRate * age + e.wobblePhase)
        let squash: Double = p.flatten * min(1.5, e.speed / 100)
        let eps: Double = wobbleNow - squash
        let angle = atan2(e.dir.y, e.dir.x)
        var inst = BubbleInstance()
        inst.a = SIMD4(Float(pos.x), Float(pos.y), Float(radius), Float(alpha))
        inst.b = SIMD4(
            Float(eps), Float(angle), Float(e.seed), Float(age * p.filmSpeed + e.seed * 40))
        inst.c = SIMD4(popPhase, variant, Float(e.blur), 0)
        inst.d = SIMD4(extent, Float(e.depth), 0, 0)
        out.bubbles.append(inst)
        out.keys.append(BubbleKey(slot: e.slot, k: e.k))
        out.popping.append(popPhase >= 0)
        out.quadArea += pow(2 * radius * Double(extent), 2)
        if popPhase >= 0, e.variant == .tearDroplets {
            let tau = age - e.body
            let count = Int(p.dropletCount.rounded())
            let id = BubbleRandom.event(e.slot, e.k)
            for j in 0..<count {
                let ua = BubbleRandom.unit(p.seed, .drop, id &* 31 &+ UInt64(j))
                let ub = BubbleRandom.unit(p.seed, .drop, id &* 31 &+ UInt64(j) &+ 1000)
                let ang = 2 * Double.pi * (Double(j) + ua * 0.8) / Double(max(1, count))
                let v = radius * (2.2 + 2.6 * ub) / max(0.15, p.popDuration)
                let k = 5.0 / max(0.15, p.popDuration)
                let reach = v * (1 - exp(-k * tau)) / k
                let dpos = SIMD2(
                    pos.x + cos(ang) * (radius * 0.85 + reach),
                    pos.y + sin(ang) * (radius * 0.85 + reach) + 0.5 * 420 * tau * tau)
                let fade = max(0, 1 - tau / p.popDuration)
                let r = radius * (0.05 + 0.07 * ua) * (1 - 0.5 * (tau / p.popDuration))
                out.droplets.append(
                    SIMD4(
                        Float(dpos.x), Float(dpos.y), Float(max(0.6, r)),
                        Float(pow(fade, 1.2) * e.alpha)))
            }
        }
    }
}
