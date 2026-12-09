import Foundation
import simd

// The drain of a painted slime puddle: opening, flow field (geodesic distance or Poisson
// potential), lowering and the compact flow data for the shader. Derived from the
// accepted prototype (docs/analysis/Maskenabfluss-Prototyp-G2.md); the prototype itself
// stays outside the product.

struct WSSSlimeDrainParameters: Hashable {
    /// Smallest opening radius in scene pixels; smaller ones are raised to it.
    var minimumOpening: Float = 1.5
    /// Smoothing of the field in texels, against kinks on watersheds.
    var smoothing: Float = 2
}

/// The slime surface of a prepared puddle as the drain stages read it.
struct WSSSlimeDrainBase {
    let width: Int
    let height: Int
    let size: SIMD2<Float>
    let local: SIMD2<Float>
    let step: SIMD2<Float>
    let texel: Float
    let slimeSigned: [Float]
    let elevation: [Float]

    init(_ field: WSSSlimePuddleField, local: SIMD2<Float>) {
        width = field.width
        height = field.height
        size = field.size
        self.local = local
        step = field.size / SIMD2(Float(field.width), Float(field.height))
        texel = (step.x + step.y) / 2
        slimeSigned = field.distance
        elevation = field.elevation
    }
}

/// Layout of the flow texture, what the shader reads besides the main texture.
enum WSSSlimeDrainLayout: Int {
    /// Phase only (r16Unorm, 2 bytes per texel); the direction comes from its gradient.
    case single2 = 1
    /// Phase and potential (rg16Unorm, 4 bytes per texel).
    case dual4 = 2
    /// No flow texture: static lowering, or no effective opening.
    case none = 0

    var bytesPerTexel: Int { [0, 2, 4][rawValue] }

    /// The accepted layout of a field: 2 bytes for the shortest way, 4 for the inflow.
    static func forField(_ field: WSSSlimeDrainField) -> Self {
        field == .direct ? .single2 : .dual4
    }
}

/// Stage 2a: the opening and the raw solution (geodesic distance or Poisson potential). It
/// depends on the base, the drain mask and the field kind, but not on the smoothing, so
/// moving the smoothing slider does not repeat the expensive solve.
final class WSSSlimeDrainPrelude {
    let holeSigned: [Float]
    let finalSigned: [Float]
    let domain: [Bool]
    let activeOpenings: Int
    let ignoredOpenings: Int
    let raisedOpenings: Int
    /// Geodesic: distance (huge where unreached); Poisson: potential. Empty without an opening.
    let raw: [Float]
    let reachable: [Bool]
    let residual: Float
    let timings: [(String, Double)]

    init?(
        base: WSSSlimeDrainBase, drain: WSSMaskBitmap?, kind: WSSSlimeDrainField,
        parameters: WSSSlimeDrainParameters,
        cancelled: () -> Bool = { false }
    ) {
        var marks: [(String, Double)] = []
        var clock = WSSSlimeDrainMath.now()
        func lap(_ name: String) {
            let t = WSSSlimeDrainMath.now()
            marks.append((name, t - clock))
            clock = t
        }
        let width = base.width
        let height = base.height
        let step = base.step
        let local = base.local
        let texel = base.texel
        let count = width * height
        let slimeSigned = base.slimeSigned
        var holeSigned = [Float](repeating: 1e4, count: count)
        var holeInside = [Bool](repeating: false, count: count)
        var domain = [Bool](repeating: false, count: count)
        var active = 0
        var ignored = 0
        var raised = 0
        if let drain, drain.hasMaterial {
            var holeCoverage = WSSSlimeDrainMath.conservativeCoverage(
                drain, width: width, height: height, step: step, local: local)
            let inside = holeCoverage.map { $0 >= 0.5 }
            // Connected openings; only those touching slime act.
            let labels = WSSSlimeDrainMath.label(inside, width: width, height: height)
            let components = (labels.max() ?? 0)
            var touches = [Bool](repeating: false, count: Int(components) + 1)
            var area = [Int](repeating: 0, count: Int(components) + 1)
            var sumX = [Float](repeating: 0, count: Int(components) + 1)
            var sumY = [Float](repeating: 0, count: Int(components) + 1)
            let contact = 2 * texel
            for i in 0..<count where labels[i] > 0 {
                let c = Int(labels[i])
                area[c] += 1
                sumX[c] += Float(i % width) + 0.5
                sumY[c] += Float(i / width) + 0.5
                if slimeSigned[i] < contact { touches[c] = true }
            }
            // Raise tiny active openings to the minimum radius around their center.
            var lifted = [Bool](repeating: false, count: count)
            for c in 1...max(1, Int(components)) where c <= Int(components) {
                guard touches[c] else {
                    ignored += 1
                    continue
                }
                active += 1
                let equivalent = (Float(area[c]) / .pi).squareRoot() * texel
                if equivalent < parameters.minimumOpening {
                    raised += 1
                    let cx = sumX[c] / Float(area[c])
                    let cy = sumY[c] / Float(area[c])
                    let r = max(parameters.minimumOpening, texel * 0.75) / texel
                    let x0 = max(0, Int(cx - r - 1))
                    let x1 = min(width - 1, Int(cx + r + 1))
                    let y0 = max(0, Int(cy - r - 1))
                    let y1 = min(height - 1, Int(cy + r + 1))
                    for y in y0...y1 {
                        for x in x0...x1 {
                            let dx = Float(x) + 0.5 - cx
                            let dy = Float(y) + 0.5 - cy
                            if dx * dx + dy * dy <= r * r { lifted[y * width + x] = true }
                        }
                    }
                }
            }
            for i in 0..<count {
                let keep = labels[i] > 0 && touches[Int(labels[i])]
                if keep || lifted[i] {
                    holeInside[i] = true
                    holeCoverage[i] = max(holeCoverage[i], lifted[i] ? 1 : holeCoverage[i])
                } else {
                    holeCoverage[i] = 0
                }
            }
            holeSigned = WSSSlimeDrainMath.signed(
                coverage: holeCoverage, inside: holeInside, width: width, height: height,
                texel: texel)
            WSSSlimeDrainMath.blur(&holeSigned, width: width, height: height, sigma: 1)
            for i in 0..<count where holeInside[i] {
                holeSigned[i] = min(holeSigned[i], -0.01 * texel)
            }
        }
        lap("opening")
        if cancelled() { return nil }
        for i in 0..<count { domain[i] = slimeSigned[i] < 0 && holeSigned[i] > 0 }
        var finalSigned = slimeSigned
        for i in 0..<count { finalSigned[i] = max(slimeSigned[i], -holeSigned[i]) }

        var raw: [Float] = []
        var reachable = [Bool](repeating: false, count: count)
        var residual: Float = 0
        if active > 0 {
            if kind == .direct {
                raw = WSSSlimeDrainMath.geodesic(
                    domain: domain, hole: holeSigned, width: width, height: height, texel: texel)
                lap("geodesic distance")
                if cancelled() { return nil }
                reachable = raw.map { $0.isFinite && $0 < 1e8 }
            } else {
                // Reachability by connected areas: the same set the sweeping reaches, without
                // the sweeping (the potential needs only the set, not the distances).
                reachable = WSSSlimeDrainMath.reachableAreas(
                    domain: domain, hole: holeSigned, width: width, height: height, texel: texel)
                lap("reachable areas")
                if cancelled() { return nil }
                raw = WSSSlimeDrainMath.poisson(
                    domain: domain, reachable: reachable, hole: holeSigned, width: width,
                    height: height, texel: texel, residual: &residual, cancelled: cancelled)
                lap("poisson potential")
                if cancelled() { return nil }
            }
        }
        self.holeSigned = holeSigned
        self.finalSigned = finalSigned
        self.domain = domain
        activeOpenings = active
        ignoredOpenings = ignored
        raisedOpenings = raised
        self.raw = raw
        self.reachable = reachable
        self.residual = residual
        timings = marks
    }
}

/// Stage 2: the opening and the flow data. It depends on the base, the drain mask, the
/// field kind, the smoothing and the minimum opening, and on nothing that only animates
/// or shades (speed, lowering, structure, material, refraction, variant).
final class WSSSlimeDrainFlow {
    let kind: WSSSlimeDrainField
    let holeSigned: [Float]
    let finalSigned: [Float]
    let domain: [Bool]
    /// Distance (geodesic) or arc length along the streamlines (Poisson); -1 where none.
    let phase: [Float]
    let direction: [SIMD2<Float>]
    let speed: [Float]
    let potential: [Float]
    let activeOpenings: Int
    let ignoredOpenings: Int
    let raisedOpenings: Int
    let residual: Float
    /// Poisson: the gradient length (per px) that counts as full speed.
    let speedReference: Float
    let prelude: WSSSlimeDrainPrelude
    private(set) var timings: [(String, Double)] = []

    var hasDrain: Bool { activeOpenings > 0 }

    init?(
        base: WSSSlimeDrainBase, drain: WSSMaskBitmap?, kind: WSSSlimeDrainField,
        parameters: WSSSlimeDrainParameters,
        reuse: WSSSlimeDrainPrelude? = nil, cancelled: () -> Bool = { false }
    ) {
        var marks: [(String, Double)] = []
        var clock = WSSSlimeDrainMath.now()
        func lap(_ name: String) {
            let t = WSSSlimeDrainMath.now()
            marks.append((name, t - clock))
            clock = t
        }
        self.kind = kind
        let width = base.width
        let height = base.height
        let texel = base.texel
        let count = width * height

        let prelude: WSSSlimeDrainPrelude
        if let given = reuse {
            prelude = given
        } else {
            guard
                let made = WSSSlimeDrainPrelude(
                    base: base, drain: drain, kind: kind, parameters: parameters,
                    cancelled: cancelled)
            else { return nil }
            prelude = made
            marks += made.timings
        }
        clock = WSSSlimeDrainMath.now()
        let holeSigned = prelude.holeSigned
        let finalSigned = prelude.finalSigned
        let domain = prelude.domain
        let active = prelude.activeOpenings
        let ignored = prelude.ignoredOpenings
        let raised = prelude.raisedOpenings
        self.prelude = prelude

        var phase = [Float](repeating: WSSSlimeDrainMath.noFlow, count: count)
        var direction = [SIMD2<Float>](repeating: .zero, count: count)
        var speed = [Float](repeating: 0, count: count)
        var potential: [Float] = []
        var residual: Float = 0
        var speedReference: Float = 1
        if active > 0 {
            if kind == .direct {
                var d = prelude.raw
                let reachable = prelude.reachable
                WSSSlimeDrainMath.smooth(
                    &d, domain: reachable, width: width, height: height, sigma: parameters.smoothing
                )
                WSSSlimeDrainMath.fill(
                    &d, domain: reachable, width: width, height: height, rounds: 4)
                for i in 0..<count where holeSigned[i] <= 0 { d[i] = 0 }
                for y in 0..<height {
                    for x in 0..<width {
                        let i = y * width + x
                        let dx = d[y * width + min(x + 1, width - 1)] - d[y * width + max(x - 1, 0)]
                        let dy =
                            d[min(y + 1, height - 1) * width + x] - d[max(y - 1, 0) * width + x]
                        let g = SIMD2<Float>(dx, dy) / (2 * texel)
                        let len = simd_length(g)
                        if reachable[i], len > 1e-4 {
                            direction[i] = -g / len
                            speed[i] = 1
                        }
                        phase[i] = d[i] < 1e8 ? d[i] : WSSSlimeDrainMath.noFlow
                    }
                }
                lap("smoothing and direction")
            } else {
                let reachable = prelude.reachable
                var pot = prelude.raw
                residual = prelude.residual
                WSSSlimeDrainMath.smooth(
                    &pot, domain: reachable, width: width, height: height,
                    sigma: parameters.smoothing)
                WSSSlimeDrainMath.fill(
                    &pot, domain: reachable, width: width, height: height, rounds: 4)
                for i in 0..<count where holeSigned[i] <= 0 { pot[i] = 0 }
                lap("smoothing")
                var gradient = [Float](repeating: 0, count: count)
                var vectors = [SIMD2<Float>](repeating: .zero, count: count)
                for y in 0..<height {
                    for x in 0..<width {
                        let i = y * width + x
                        guard reachable[i] else { continue }
                        let dx =
                            pot[y * width + min(x + 1, width - 1)] - pot[y * width + max(x - 1, 0)]
                        let dy =
                            pot[min(y + 1, height - 1) * width + x] - pot[max(y - 1, 0) * width + x]
                        let g = SIMD2<Float>(dx, dy) / (2 * texel)
                        vectors[i] = g
                        gradient[i] = simd_length(g)
                    }
                }
                lap("gradient")
                // Phase: arc length along the streamlines of -grad u. Texels are visited
                // from low to high potential; each takes the weighted mean of the
                // downhill neighbors' arc length plus the step to them, weighted by the
                // potential drop per length. This keeps the wave spacing even, which the
                // plain ratio u / |grad u| does not (it saturates in basins behind a neck).
                var keys: [UInt64] = []
                keys.reserveCapacity(count)
                for i in 0..<count where reachable[i] && domain[i] {
                    keys.append(UInt64(max(pot[i], 0).bitPattern) << 32 | UInt64(i))
                }
                keys.sort()
                var arc = [Float](repeating: 0, count: count)
                let root2 = Float(2).squareRoot()
                let offsets: [(Int, Int, Float)] = [
                    (-1, 0, 1), (1, 0, 1), (0, -1, 1), (0, 1, 1), (-1, -1, root2),
                    (1, -1, root2), (-1, 1, root2), (1, 1, root2),
                ]
                for key in keys {
                    let i = Int(key & 0xFFFF_FFFF)
                    let x = i % width
                    let y = i / width
                    var sum: Float = 0
                    var weights: Float = 0
                    for (dx, dy, scale) in offsets {
                        let xx = x + dx
                        let yy = y + dy
                        guard xx >= 0, yy >= 0, xx < width, yy < height else { continue }
                        let j = yy * width + xx
                        guard (reachable[j] && domain[j]) || holeSigned[j] <= 0 else { continue }
                        let pj = holeSigned[j] <= 0 ? 0 : pot[j]
                        guard pj < pot[i] else { continue }
                        let length = scale * texel
                        let drop = pot[i] - pj
                        let w = drop / length
                        let along = gradient[i] > 1e-6 ? min(length, drop / gradient[i]) : length
                        sum += w * (arc[j] + along)
                        weights += w
                    }
                    if weights > 0 { arc[i] = sum / weights }
                }
                lap("arc length")
                if cancelled() { return nil }
                // Speed from the potential gradient, relative to its 95th percentile so that
                // one narrow neck does not flatten the rest.
                var sample = (0..<count).filter { reachable[$0] && domain[$0] }.map { gradient[$0] }
                let reference = max(
                    sample.isEmpty
                        ? 1
                        : WSSSlimeDrainMath.select(
                            &sample,
                            sample.count * 95 / 100 > sample.count - 1
                                ? sample.count - 1 : sample.count * 95 / 100),
                    1e-6)
                speedReference = reference
                for i in 0..<count where reachable[i] {
                    phase[i] = arc[i]
                    if gradient[i] > 1e-6 { direction[i] = -vectors[i] / gradient[i] }
                    speed[i] = simd_clamp(gradient[i] / reference, 0.12, 1)
                }
                potential = pot
                for i in 0..<count where holeSigned[i] <= 0 { phase[i] = 0 }
                lap("speed")
            }
        }
        self.holeSigned = holeSigned
        self.finalSigned = finalSigned
        self.domain = domain
        self.phase = phase
        self.direction = direction
        self.speed = speed
        self.potential = potential
        activeOpenings = active
        ignoredOpenings = ignored
        raisedOpenings = raised
        self.residual = residual
        self.speedReference = speedReference
        timings = marks
    }
}

/// What reaches the textures: the output of the baking stage.
struct WSSSlimeDrainBaked {
    let width: Int
    let height: Int
    let size: SIMD2<Float>
    let main: [SIMD4<Int16>]
    let layout: WSSSlimeDrainLayout
    /// rg16Unorm: phase code, speed (4 bytes/texel).
    let flowDual: [SIMD2<UInt16>]?
    /// r16Unorm: phase code, 0 = no flow (2 bytes/texel).
    let flowSingle: [UInt16]?
    /// Largest phase the codes can hold, px: code 1...65535 spans 0...phaseRange.
    let phaseRange: Float
    /// 4 byte layout with Poisson: the green channel holds the potential, 0...potentialRange.
    let potentialRange: Float
    let speedReference: Float
    let hasDrain: Bool
    /// The lowering is already part of `main` (no lowering in the shader).
    let baked: Bool
}

enum WSSSlimeDrainBake {
    /// Depth and reach of the funnel, shared with the shader.
    static let depth: Float = 26
    static let reach: Float = 46

    /// Stage 3. `sink` nil: the G2 shape, lowering left to the shader. Otherwise the
    /// lowering is subtracted from the height before the normals are derived and the
    /// thickness is thinned, so that the shader needs neither the flow texture nor extra work
    /// for variant A. `layout` selects the flow texture.
    static func make(
        base: WSSSlimeDrainBase, flow: WSSSlimeDrainFlow, sink: Float?, layout: WSSSlimeDrainLayout
    ) -> WSSSlimeDrainBaked {
        let width = base.width
        let height = base.height
        let step = base.step
        let count = width * height
        let elevation = base.elevation
        var thinning = [Float](repeating: 1, count: count)
        // The lowering is added to the slope as a funnel along the flow direction, which is
        // what the shader added at runtime in G2 (differentiating a lowered height would
        // pick up the noise of the phase and wrinkle the surface).
        var funnel = [SIMD2<Float>](repeating: .zero, count: count)
        if let sink, flow.hasDrain {
            for i in 0..<count where flow.phase[i] >= 0 && flow.domain[i] {
                let g = exp(-flow.phase[i] / reach)
                funnel[i] = flow.direction[i] * (sink * depth / reach * g)
                thinning[i] =
                    max(0.2, 1 - 0.55 * min(sink, 1.5) * exp(-flow.phase[i] / (reach * 0.8)))
            }
        }
        var main = [SIMD4<Int16>](repeating: .zero, count: count)
        func quantized(_ value: Float) -> Int16 { Int16(simd_clamp(value, -1, 1) * 32767) }
        for y in 0..<height {
            for x in 0..<width {
                let i = y * width + x
                let dx =
                    (elevation[y * width + min(x + 1, width - 1)]
                        - elevation[y * width + max(x - 1, 0)]) / (2 * step.x)
                let dy =
                    (elevation[min(y + 1, height - 1) * width + x]
                        - elevation[max(y - 1, 0) * width + x]) / (2 * step.y)
                var normal = SIMD2<Float>(-dx, -dy) / (1 + dx * dx + dy * dy).squareRoot()
                normal.y += 0.14 * (1 - min(1, simd_length(normal)))
                normal += funnel[i]
                main[i] = SIMD4(
                    quantized(normal.x), quantized(normal.y),
                    quantized(flow.finalSigned[i] / WSSSlimeDrainMath.distanceRange),
                    quantized(simd_smoothstep(-1, 6, -flow.finalSigned[i]) * thinning[i]))
            }
        }
        var dual: [SIMD2<UInt16>]?
        var single: [UInt16]?
        var range: Float = 1
        var potentialRange: Float = 1
        if flow.hasDrain, layout != .none {
            do {
                // The phase is extended a few texels beyond the reachable material (not into
                // other material) for the interpolation and the gradient taps of the shader.
                var filled = flow.phase
                var largest: Float = 0
                for p in filled where p > largest { largest = p }
                range = max(64, (largest * 1.02 + 2).rounded(.up))
                let reachable = filled.map { $0 >= 0 }
                var eligible = [Bool](repeating: true, count: count)
                for i in 0..<count where base.slimeSigned[i] < 0 && !reachable[i] {
                    eligible[i] = false
                }
                WSSSlimeDrainMath.fill(
                    &filled, domain: reachable, width: width, height: height, rounds: 4,
                    eligible: eligible)
                var codes = [UInt16](repeating: 0, count: count)
                for i in 0..<count where filled[i] >= 0 && base.slimeSigned[i] < 4.5 * base.texel {
                    codes[i] = UInt16(max(1, min(65535, 1 + (filled[i] / range * 65534).rounded())))
                }
                if layout == .single2 {
                    single = codes
                } else {
                    var pairs = [SIMD2<UInt16>](repeating: .zero, count: count)
                    if flow.kind == .smooth {
                        var potential = flow.potential
                        var top: Float = 0
                        for p in potential where p > top { top = p }
                        potentialRange = max(1, top * 1.02)
                        WSSSlimeDrainMath.fill(
                            &potential, domain: reachable, width: width, height: height,
                            rounds: 4, eligible: eligible)
                        for i in 0..<count where codes[i] > 0 {
                            let u = max(0, min(potentialRange, potential[i]))
                            pairs[i] = SIMD2(
                                codes[i], UInt16((u / potentialRange * 65535).rounded()))
                        }
                    } else {
                        for i in 0..<count where codes[i] > 0 {
                            pairs[i] = SIMD2(
                                codes[i], UInt16(simd_clamp(flow.speed[i], 0, 1) * 65535))
                        }
                    }
                    dual = pairs
                }
            }
        }
        return WSSSlimeDrainBaked(
            width: width, height: height, size: base.size, main: main,
            layout: flow.hasDrain ? layout : .none, flowDual: dual,
            flowSingle: single, phaseRange: range, potentialRange: potentialRange,
            speedReference: flow.speedReference, hasDrain: flow.hasDrain,
            baked: sink != nil)
    }
}

enum WSSSlimeDrainMath {
    static let padding = WSSSlimePuddleField.padding
    static let distanceRange = WSSSlimePuddleField.distanceRange
    /// Stored where no opening can be reached.
    static let noFlow: Float = -1
    static func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }
    // MARK: Mask sampling

    /// Bilinear mask coverage at every texel center, as the product samples it.
    static func bilinearCoverage(
        _ mask: WSSMaskBitmap, width: Int, height: Int, step: SIMD2<Float>, local: SIMD2<Float>
    ) -> [Float] {
        var coverage = [Float](repeating: 0, count: width * height)
        let maskScale = SIMD2<Float>(Float(mask.width), Float(mask.height)) / local
        func value(_ x: Int, _ y: Int) -> Float {
            x < 0 || y < 0 || x >= mask.width || y >= mask.height
                ? 0 : Float(mask.pixels[y * mask.width + x]) / 255
        }
        for y in 0..<height {
            for x in 0..<width {
                let position =
                    SIMD2<Float>(Float(x) + 0.5, Float(y) + 0.5) * step
                    - SIMD2<Float>(repeating: padding)
                if position.x < 0 || position.y < 0 || position.x > local.x || position.y > local.y
                {
                    continue
                }
                let p = position * maskScale - SIMD2<Float>(repeating: 0.5)
                let x0 = Int(p.x.rounded(.down))
                let y0 = Int(p.y.rounded(.down))
                let f = p - SIMD2<Float>(Float(x0), Float(y0))
                let left = max(x0, 0)
                let right = min(x0 + 1, mask.width - 1)
                let top = max(y0, 0)
                let bottom = min(y0 + 1, mask.height - 1)
                let upper = value(left, top) * (1 - f.x) + value(right, top) * f.x
                let lower = value(left, bottom) * (1 - f.x) + value(right, bottom) * f.x
                coverage[y * width + x] = upper * (1 - f.y) + lower * f.y
            }
        }
        return coverage
    }

    /// Opening coverage that cannot vanish: the maximum over all mask pixels in the
    /// footprint of a texel, and at least the bilinear value.
    static func conservativeCoverage(
        _ mask: WSSMaskBitmap, width: Int, height: Int, step: SIMD2<Float>, local: SIMD2<Float>
    ) -> [Float] {
        var result = bilinearCoverage(mask, width: width, height: height, step: step, local: local)
        let maskScale = SIMD2<Float>(Float(mask.width), Float(mask.height)) / local
        for y in 0..<height {
            for x in 0..<width {
                let center =
                    SIMD2<Float>(Float(x) + 0.5, Float(y) + 0.5) * step
                    - SIMD2<Float>(repeating: padding)
                let low = (center - step / 2) * maskScale
                let high = (center + step / 2) * maskScale
                let x0 = max(0, Int(low.x.rounded(.down)))
                let x1 = min(mask.width - 1, Int(high.x.rounded(.up)) - 1)
                let y0 = max(0, Int(low.y.rounded(.down)))
                let y1 = min(mask.height - 1, Int(high.y.rounded(.up)) - 1)
                guard x0 <= x1, y0 <= y1 else { continue }
                var best: UInt8 = 0
                for yy in y0...y1 {
                    for xx in x0...x1 { best = max(best, mask.pixels[yy * mask.width + xx]) }
                }
                result[y * width + x] = max(result[y * width + x], Float(best) / 255)
            }
        }
        return result
    }

    /// Signed distance in scene pixels, negative inside, antialiased contour texels
    /// placed by their coverage.
    static func signed(
        coverage: [Float], inside: [Bool], width: Int, height: Int, texel: Float
    ) -> [Float] {
        let count = width * height
        let toInside = squaredDistances(width: width, height: height) { inside[$0] }
        let toOutside = squaredDistances(width: width, height: height) { !inside[$0] }
        var signed = [Float](repeating: 0, count: count)
        for i in 0..<count {
            var value =
                inside[i] ? -(toOutside[i].squareRoot() - 0.5) : toInside[i].squareRoot() - 0.5
            if coverage[i] > 0.02, coverage[i] < 0.98, abs(value) <= 1 { value = 0.5 - coverage[i] }
            signed[i] = value * texel
        }
        return signed
    }

    /// Connected components (four-neighborhood), numbered from one.
    static func label(_ inside: [Bool], width: Int, height: Int) -> [UInt16] {
        let count = inside.count
        var labels = [UInt16](repeating: 0, count: count)
        var next: UInt16 = 0
        var stack: [Int] = []
        for start in 0..<count where inside[start] && labels[start] == 0 {
            next += 1
            labels[start] = next
            stack.append(start)
            while let i = stack.popLast() {
                let x = i % width
                if x > 0, inside[i - 1], labels[i - 1] == 0 {
                    labels[i - 1] = next
                    stack.append(i - 1)
                }
                if x < width - 1, inside[i + 1], labels[i + 1] == 0 {
                    labels[i + 1] = next
                    stack.append(i + 1)
                }
                if i >= width, inside[i - width], labels[i - width] == 0 {
                    labels[i - width] = next
                    stack.append(i - width)
                }
                if i + width < count, inside[i + width], labels[i + width] == 0 {
                    labels[i + width] = next
                    stack.append(i + width)
                }
            }
        }
        return labels
    }

    /// Texels of the connected material areas that contain a seed of the sweeping (a texel
    /// within 1.6 texels of the opening): exactly what the sweeping reaches.
    static func reachableAreas(
        domain: [Bool], hole: [Float], width: Int, height: Int, texel: Float
    ) -> [Bool] {
        let labels = label(domain, width: width, height: height)
        var seeded = [Bool](repeating: false, count: Int(labels.max() ?? 0) + 1)
        for i in 0..<domain.count where domain[i] && hole[i] < 1.6 * texel {
            seeded[Int(labels[i])] = true
        }
        return (0..<domain.count).map { domain[$0] && seeded[Int(labels[$0])] }
    }

    /// The k-th smallest value (quickselect); reorders `values`.
    static func select(_ values: inout [Float], _ k: Int) -> Float {
        var low = 0
        var high = values.count - 1
        while low < high {
            let pivot = values[(low + high) / 2]
            var i = low
            var j = high
            while i <= j {
                while values[i] < pivot { i += 1 }
                while values[j] > pivot { j -= 1 }
                if i <= j {
                    values.swapAt(i, j)
                    i += 1
                    j -= 1
                }
            }
            if k <= j { high = j } else if k >= i { low = i } else { return values[k] }
        }
        return values[k]
    }

    // MARK: Geodesic distance (fast sweeping)

    /// Eikonal solution |grad D| = 1 inside `domain`, from the opening, in scene
    /// pixels. Unreached texels stay at 1e9.
    static func geodesic(
        domain: [Bool], hole: [Float], width: Int, height: Int, texel: Float
    ) -> [Float] {
        let far: Float = 1e9
        let count = width * height
        var d = [Float](repeating: far, count: count)
        // Seeds: domain texels next to the opening start with the exact distance to
        // its contour, which the distance field of the opening provides.
        for i in 0..<count where domain[i] && hole[i] < 1.6 * texel { d[i] = max(hole[i], 0) }
        let h = texel
        d.withUnsafeMutableBufferPointer { d in
            domain.withUnsafeBufferPointer { domain in
                func update(_ x: Int, _ y: Int) -> Bool {
                    let i = y * width + x
                    guard domain[i] else { return false }
                    let a = min(
                        x > 0 && domain[i - 1] ? d[i - 1] : far,
                        x < width - 1 && domain[i + 1] ? d[i + 1] : far)
                    let b = min(
                        y > 0 && domain[i - width] ? d[i - width] : far,
                        y < height - 1 && domain[i + width] ? d[i + width] : far)
                    let low = min(a, b)
                    if low >= far { return false }
                    let value: Float
                    if abs(a - b) >= h {
                        value = low + h
                    } else {
                        value = (a + b + (2 * h * h - (a - b) * (a - b)).squareRoot()) / 2
                    }
                    if value < d[i] - 1e-5 {
                        d[i] = value
                        return true
                    }
                    return false
                }
                for _ in 0..<80 {
                    var changed = false
                    for (xs, ys) in [(1, 1), (-1, 1), (1, -1), (-1, -1)] {
                        for y in stride(
                            from: ys > 0 ? 0 : height - 1, through: ys > 0 ? height - 1 : 0, by: ys)
                        {
                            for x in stride(
                                from: xs > 0 ? 0 : width - 1, through: xs > 0 ? width - 1 : 0,
                                by: xs)
                            {
                                if update(x, y) { changed = true }
                            }
                        }
                    }
                    if !changed { break }
                }
            }
        }
        return d
    }

    /// Smoothing inside the reachable domain only (normalized convolution), so that
    /// the walls do not leak distance across them.
    static func smooth(
        _ values: inout [Float], domain: [Bool], width: Int, height: Int, sigma: Float
    ) {
        guard sigma > 0.3 else { return }
        let count = width * height
        var v = [Float](repeating: 0, count: count)
        var w = [Float](repeating: 0, count: count)
        for i in 0..<count where domain[i] {
            v[i] = values[i]
            w[i] = 1
        }
        blur(&v, width: width, height: height, sigma: sigma)
        blur(&w, width: width, height: height, sigma: sigma)
        for i in 0..<count where domain[i] && w[i] > 1e-4 { values[i] = v[i] / w[i] }
    }

    /// Spreads values by a few texels outside the domain, for safe interpolation.
    static func fill(
        _ values: inout [Float], domain: [Bool], width: Int, height: Int, rounds: Int,
        eligible: [Bool]? = nil
    ) {
        var known = domain
        for _ in 0..<rounds {
            var next = values
            var nextKnown = known
            for y in 0..<height {
                for x in 0..<width {
                    let i = y * width + x
                    guard !known[i], eligible?[i] ?? true else { continue }
                    var sum: Float = 0
                    var n: Float = 0
                    for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                        let xx = x + dx
                        let yy = y + dy
                        if xx >= 0, yy >= 0, xx < width, yy < height, known[yy * width + xx] {
                            sum += values[yy * width + xx]
                            n += 1
                        }
                    }
                    if n > 0 {
                        next[i] = sum / n
                        nextKnown[i] = true
                    }
                }
            }
            values = next
            known = nextKnown
        }
    }

    // MARK: Poisson potential

    /// Solves -laplace(u) = 1 on the reachable material, u = 0 in the opening,
    /// no flux through the contour. The potential is smooth, so it is solved on a grid
    /// of at most about 256 cells per side (coarse to fine, red-black relaxation until
    /// the residual is small) and interpolated to the full grid. The result is in
    /// square scene pixels.
    /// Relaxation factor, residual tolerance (of the equation -laplace u = 1, in its own
    /// units) and sweep cap of the Poisson solve; variable only for the solver comparison.
    static let poissonOmega = 1.98
    static let poissonTolerance: Float = 0.01
    static let poissonSweepCap = 6000

    static func poisson(
        domain: [Bool], reachable: [Bool], hole: [Float], width: Int, height: Int, texel: Float,
        residual: inout Float, cancelled: () -> Bool = { false }
    ) -> [Float] {
        let base = max(1, (max(width, height) + 255) / 256)
        var result: [Double] = []
        var previous = (width: 0, height: 0)
        var cellsFinest: [UInt8] = []
        var finest = (w: 0, h: 0)
        for factor in [4 * base, 2 * base, base] {
            let w = (width + factor - 1) / factor
            let h = (height + factor - 1) / factor
            // 0 closed, 1 material, 2 opening (fixed at zero).
            var cell = [UInt8](repeating: 0, count: w * h)
            for y in 0..<h {
                for x in 0..<w {
                    var material = false
                    var opening = false
                    for yy in (y * factor)..<min((y + 1) * factor, height) {
                        for xx in (x * factor)..<min((x + 1) * factor, width) {
                            let i = yy * width + xx
                            if reachable[i] && domain[i] { material = true }
                            if hole[i] <= 0 { opening = true }
                        }
                    }
                    // The opening wins in a mixed block, so that narrow ones persist.
                    cell[y * w + x] = opening ? 2 : (material ? 1 : 0)
                }
            }
            var u = [Double](repeating: 0, count: w * h)
            if !result.isEmpty {
                for y in 0..<h {
                    for x in 0..<w where cell[y * w + x] == 1 {
                        let px = max(0, (Float(x) + 0.5) / 2 - 0.5)
                        let py = max(0, (Float(y) + 0.5) / 2 - 0.5)
                        let x0 = min(Int(px), previous.width - 1)
                        let y0 = min(Int(py), previous.height - 1)
                        let x1 = min(x0 + 1, previous.width - 1)
                        let y1 = min(y0 + 1, previous.height - 1)
                        let fx = Double(px - Float(x0))
                        let fy = Double(py - Float(y0))
                        let upper =
                            result[y0 * previous.width + x0] * (1 - fx) + result[
                                y0 * previous.width + x1] * fx
                        let lower =
                            result[y1 * previous.width + x0] * (1 - fx) + result[
                                y1 * previous.width + x1] * fx
                        u[y * w + x] = upper * (1 - fy) + lower * fy
                    }
                }
            }
            let hh = Double(factor) * Double(texel)
            let h2 = hh * hh
            let omega = poissonOmega
            var worst: Float = 0
            var sweeps = 0
            u.withUnsafeMutableBufferPointer { u in
                cell.withUnsafeBufferPointer { cell in
                    // One colour only reads the other colour, so rows can be relaxed in
                    // any order and in parallel with bit-identical results.
                    let chunks = h >= 64 ? min(8, ProcessInfo.processInfo.activeProcessorCount) : 1
                    let rowsPer = (h + chunks - 1) / chunks
                    func parallelRows(_ body: (Range<Int>) -> Void) {
                        if chunks == 1 {
                            body(0..<h)
                        } else {
                            DispatchQueue.concurrentPerform(iterations: chunks) { c in
                                body((c * rowsPer)..<min(h, (c + 1) * rowsPer))
                            }
                        }
                    }
                    func sweep(_ color: Int) {
                        parallelRows { rows in
                            for y in rows {
                                var x = (y + color) & 1
                                while x < w {
                                    let i = y * w + x
                                    if cell[i] == 1 {
                                        var sum = 0.0
                                        var open = 0.0
                                        if x > 0, cell[i - 1] != 0 {
                                            sum += u[i - 1]
                                            open += 1
                                        }
                                        if x < w - 1, cell[i + 1] != 0 {
                                            sum += u[i + 1]
                                            open += 1
                                        }
                                        if y > 0, cell[i - w] != 0 {
                                            sum += u[i - w]
                                            open += 1
                                        }
                                        if y < h - 1, cell[i + w] != 0 {
                                            sum += u[i + w]
                                            open += 1
                                        }
                                        if open > 0 { u[i] += omega * ((h2 + sum) / open - u[i]) }
                                    }
                                    x += 2
                                }
                            }
                        }
                    }
                    func maxResidual() -> Float {
                        let partial = UnsafeMutableBufferPointer<Float>.allocate(capacity: chunks)
                        partial.initialize(repeating: 0)
                        defer { partial.deallocate() }
                        let chunkRows = (h + chunks - 1) / chunks
                        DispatchQueue.concurrentPerform(iterations: chunks) { c in
                            var worst: Float = 0
                            for y in (c * chunkRows)..<min(h, (c + 1) * chunkRows) {
                                for x in 0..<w {
                                    let i = y * w + x
                                    guard cell[i] == 1 else { continue }
                                    var sum = 0.0
                                    var open = 0.0
                                    if x > 0, cell[i - 1] != 0 {
                                        sum += u[i - 1]
                                        open += 1
                                    }
                                    if x < w - 1, cell[i + 1] != 0 {
                                        sum += u[i + 1]
                                        open += 1
                                    }
                                    if y > 0, cell[i - w] != 0 {
                                        sum += u[i - w]
                                        open += 1
                                    }
                                    if y < h - 1, cell[i + w] != 0 {
                                        sum += u[i + w]
                                        open += 1
                                    }
                                    worst = max(worst, Float(abs((open * u[i] - sum) / h2 - 1)))
                                }
                            }
                            partial[c] = worst
                        }
                        return partial.max() ?? 0
                    }
                    var done = 0
                    while done < poissonSweepCap {
                        for _ in 0..<20 {
                            sweep(0)
                            sweep(1)
                        }
                        done += 20
                        worst = maxResidual()
                        if worst < poissonTolerance || cancelled() { break }
                    }
                    sweeps = done
                }
            }
            result = u
            previous = (w, h)
            residual = worst
            cellsFinest = cell
            finest = (w, h)
        }
        // Interpolate to the full grid from the solved cells only, so that the closed
        // cells (zero) do not pull the potential down at the contour.
        var full = [Float](repeating: 0, count: width * height)
        let b = Float(base)
        for y in 0..<height {
            for x in 0..<width where reachable[y * width + x] && domain[y * width + x] {
                let px = (Float(x) + 0.5) / b - 0.5
                let py = (Float(y) + 0.5) / b - 0.5
                let x0 = Int(px.rounded(.down))
                let y0 = Int(py.rounded(.down))
                let fx = Double(px - Float(x0))
                let fy = Double(py - Float(y0))
                var sum = 0.0
                var weight = 0.0
                for (dx, dy, w0) in [
                    (0, 0, (1 - fx) * (1 - fy)), (1, 0, fx * (1 - fy)), (0, 1, (1 - fx) * fy),
                    (1, 1, fx * fy),
                ] {
                    let cx = min(max(x0 + dx, 0), finest.w - 1)
                    let cy = min(max(y0 + dy, 0), finest.h - 1)
                    let c = cellsFinest[cy * finest.w + cx]
                    if c != 0 {
                        sum += result[cy * finest.w + cx] * w0
                        weight += w0
                    }
                }
                full[y * width + x] = weight > 0 ? Float(sum / weight) : 0
            }
        }
        return full
    }

    static func squaredDistances(width: Int, height: Int, site: (Int) -> Bool) -> [Float] {
        let far: Float = 1e12
        var grid = (0..<width * height).map { site($0) ? Float(0) : far }
        let length = max(width, height)
        var f = [Float](repeating: 0, count: length)
        var hull = [Int](repeating: 0, count: length)
        var bounds = [Float](repeating: 0, count: length + 1)
        func transform(_ count: Int, offset: Int, stride: Int) {
            var i = 0
            while i < count {
                f[i] = grid[offset + i * stride]
                i += 1
            }
            var k = 0
            hull[0] = 0
            bounds[0] = -.greatestFiniteMagnitude
            bounds[1] = .greatestFiniteMagnitude
            var q = 1
            while q < count {
                var s: Float = 0
                while true {
                    let p = hull[k]
                    s = (f[q] + Float(q * q) - f[p] - Float(p * p)) / Float(2 * (q - p))
                    if s > bounds[k] || k == 0 { break }
                    k -= 1
                }
                k += 1
                hull[k] = q
                bounds[k] = s
                bounds[k + 1] = .greatestFiniteMagnitude
                q += 1
            }
            k = 0
            q = 0
            while q < count {
                while bounds[k + 1] < Float(q) { k += 1 }
                let p = hull[k]
                grid[offset + q * stride] = Float((q - p) * (q - p)) + f[p]
                q += 1
            }
        }
        for x in 0..<width { transform(height, offset: x, stride: width) }
        for y in 0..<height { transform(width, offset: y * width, stride: 1) }
        return grid
    }

    static func blur(_ values: inout [Float], width: Int, height: Int, sigma: Float) {
        let radius = max(1, Int((sigma * sigma + 0.25).squareRoot().rounded()))
        var line = [Float](repeating: 0, count: max(width, height))
        func pass(_ count: Int, offset: Int, stride: Int) {
            for i in 0..<count { line[i] = values[offset + i * stride] }
            var sum: Float = 0
            for i in -radius...radius { sum += line[min(max(i, 0), count - 1)] }
            let scale = 1 / Float(2 * radius + 1)
            for i in 0..<count {
                values[offset + i * stride] = sum * scale
                sum += line[min(i + radius + 1, count - 1)] - line[max(i - radius, 0)]
            }
        }
        if sigma <= 1 {
            for y in 0..<height {
                for x in 0..<width { line[x] = values[y * width + x] }
                for x in 0..<width {
                    values[y * width + x] =
                        0.25 * line[max(x - 1, 0)] + 0.5 * line[x] + 0.25
                        * line[min(x + 1, width - 1)]
                }
            }
            for x in 0..<width {
                for y in 0..<height { line[y] = values[y * width + x] }
                for y in 0..<height {
                    values[y * width + x] =
                        0.25 * line[max(y - 1, 0)] + 0.5 * line[y] + 0.25
                        * line[min(y + 1, height - 1)]
                }
            }
            return
        }
        for _ in 0..<3 {
            for y in 0..<height { pass(width, offset: y * width, stride: 1) }
            for x in 0..<width { pass(height, offset: x, stride: width) }
        }
    }

}
