// G2a prototype (mask-based slime drain), not part of the product.
// Additional checks for the changed computation, the compact formats and the cache concepts.
import Foundation
import simd

enum ChecksG2a {
    static func request(
        _ scene: TestScene, kind: FieldKind, drain: Bool = true, sink: Float? = 1,
        layout: FlowLayout = .dual4, smoothing: Float = 2
    ) -> FieldRequest {
        FieldRequest(
            scene: scene, kind: kind, drain: drain, smoothing: smoothing, sink: sink,
            layout: layout, aid: false)
    }

    static func run() {
        print("\n## G2a: changed computation, formats, caches")
        for kind in FieldKind.allCases {
            let name = kind == .geodesic ? "geodesic" : "poisson"
            bakedMatchesRuntime(kind, name)
            referenceWithoutDrain(kind, name)
            deterministic(kind, name)
            compactDecode(kind, name, .dual4)
            compactDecode(kind, name, .single2)
            noFlowOutside(kind, name)
        }
        solverAgainstReference()
        solverConvergedHard()
        cacheReuse()
        cacheBounded()
        intermediatesFreed()
        serviceCoalescing()
        serviceCancellation()
    }

    static func scene(_ id: Int) -> TestScene { Scenes.all[id - 1] }

    /// The lowering baked into the main texture equals what the G2 shader added at runtime.
    static func bakedMatchesRuntime(_ kind: FieldKind, _ name: String) {
        var worst = 0
        var checked = 0
        for id in [1, 8, 11] {
            let s = scene(id)
            let legacy = Checks.field(s, kind: kind)
            let result = FieldPipeline().run(request(s, kind: kind, layout: .none))!
            let baked = result.baked
            for i in 0..<legacy.main.count where legacy.domain[i] && legacy.phase[i] >= 0 {
                let g = exp(-legacy.phase[i] / Bake.reach)
                let funnel = legacy.direction[i] * (1 * Bake.depth / Bake.reach * g)
                for axis in 0..<2 {
                    let expected = Float(legacy.main[i][axis]) / 32767 + funnel[axis]
                    guard abs(expected) < 0.99 else { continue }
                    let diff = abs(Int(baked.main[i][axis]) - Int((expected * 32767).rounded()))
                    worst = max(worst, diff)
                }
                // Distance channel untouched.
                worst = max(worst, abs(Int(baked.main[i][2]) - Int(legacy.main[i][2])))
                checked += 1
            }
        }
        Checks.report(
            "baked lowering equals runtime lowering [\(name)]", worst <= 3 && checked > 1000,
            "\(checked) texels, largest difference \(worst) of 32767 codes")
    }

    /// Without a drain nothing is baked and no flow data exists; the surface equals G2's.
    static func referenceWithoutDrain(_ kind: FieldKind, _ name: String) {
        let s = scene(1)
        let legacy = Checks.field(s, kind: kind, drain: false)
        let result = FieldPipeline().run(request(s, kind: kind, drain: false, layout: .dual4))!
        let same = zip(legacy.main, result.baked.main).allSatisfy { $0 == $1 }
        let none =
            result.baked.layout == .none && result.baked.flowDual == nil
            && result.baked.flowSingle == nil && result.baked.flowFull == nil
        Checks.report(
            "reference without drain unchanged, no flow data [\(name)]", same && none,
            "surface identical to G2: \(same), layout none: \(none)")
    }

    /// Two runs from empty caches give identical bytes (parallel solver included).
    static func deterministic(_ kind: FieldKind, _ name: String) {
        var equal = true
        for id in [8, 13] {
            let a = FieldPipeline().run(request(scene(id), kind: kind))!
            let b = FieldPipeline().run(request(scene(id), kind: kind))!
            equal =
                equal && a.baked.main == b.baked.main && a.baked.flowDual == b.baked.flowDual
                && a.flow.phase == b.flow.phase && a.flow.potential == b.flow.potential
        }
        Checks.report(
            "fields reproducible, parallel solver [\(name)]", equal,
            "scenes 8 and 13, bitwise equal")
    }

    /// Decoding the compact layouts as the shader does, against the 8 byte data.
    static func compactDecode(_ kind: FieldKind, _ name: String, _ layout: FlowLayout) {
        var phaseMax: Float = 0
        var angles: [Float] = []
        var speedErrors: [Float] = []
        for id in [1, 8, 13] {
            let s = scene(id)
            let result = FieldPipeline().run(request(s, kind: kind, layout: layout))!
            let (flow, baked, base) = (result.flow, result.baked, result.base)
            let w = base.width
            let h = base.height
            let potential = layout == .dual4 && kind == .poisson
            func codes(_ i: Int) -> SIMD2<Float> {
                if let d = baked.flowDual { return SIMD2(Float(d[i].x), Float(d[i].y)) / 65535 }
                return SIMD2(Float(baked.flowSingle![i]) / 65535, 0)
            }
            for y in 1..<(h - 1) {
                for x in 1..<(w - 1) {
                    let i = y * w + x
                    guard flow.domain[i], flow.phase[i] > 0, flow.speed[i] > 0,
                        simd_length(flow.direction[i]) > 0.5
                    else { continue }
                    let c0 = codes(i)
                    guard c0.x > 0 else { continue }
                    phaseMax = max(
                        phaseMax,
                        abs((c0.x * 65535 - 1) * (baked.phaseRange / 65534) - flow.phase[i]))
                    func tap(_ dx: Int, _ dy: Int) -> Float {
                        let c = codes((y + dy) * w + x + dx)
                        if c.x < 0.5 / 65535 { return potential ? c0.y : c0.x }
                        return potential ? c.y : c.x
                    }
                    let scale = potential ? baked.potentialRange : baked.phaseRange / 65534 * 65535
                    let g =
                        Point(tap(1, 0) - tap(-1, 0), tap(0, 1) - tap(0, -1)) * scale
                        / (2 * base.texel)
                    let len = simd_length(g)
                    var direction = Point.zero
                    var speed: Float = 0
                    if potential {
                        if len > 1e-6 {
                            direction = -g / len
                            speed = simd_clamp(len / baked.speedReference, 0.12, 1)
                        }
                    } else if len > 0.02 {
                        direction = -g / len
                        speed = layout == .dual4 ? c0.y : 1
                    }
                    let cosine = simd_clamp(simd_dot(direction, flow.direction[i]), -1, 1)
                    angles.append(simd_length(direction) > 0 ? acos(cosine) * 180 / .pi : 180)
                    speedErrors.append(abs(speed - flow.speed[i]))
                }
            }
        }
        angles.sort()
        speedErrors.sort()
        let p99 = angles[angles.count * 99 / 100]
        let speedP99 = speedErrors[speedErrors.count * 99 / 100]
        // The phase-only layout cannot carry the Poisson direction or speed: the check there
        // documents the difference instead of requiring accuracy.
        let expectedExact = !(layout == .single2 && kind == .poisson)
        let ok =
            phaseMax < 0.02
            && (expectedExact ? (p99 < 6 && speedP99 < 0.03) : p99 > 6)
        Checks.report(
            "compact decoding \(layout.title) [\(name)]", ok,
            String(
                format:
                    "phase error max %.4f px, angle p99 %.2f°, speed error p99 %.3f%@",
                phaseMax, p99, speedP99,
                expectedExact ? "" : " (expected to differ: no direction/speed information)"))
    }

    /// Flow only where the slime flows to an opening: none in separate areas, none far outside.
    static func noFlowOutside(_ kind: FieldKind, _ name: String) {
        var strayMaterial = 0
        var farOutside = 0
        var flowTexels = 0
        for id in [7, 6] {
            let s = scene(id)
            let result = FieldPipeline().run(request(s, kind: kind, layout: .single2))!
            let (baked, base, flow) = (result.baked, result.base, result.flow)
            let w = base.width
            let h = base.height
            let reachable = flow.phase.map { $0 >= 0 }
            for i in 0..<(w * h) {
                let code = baked.flowSingle?[i] ?? 0
                if code == 0 { continue }
                flowTexels += 1
                if base.slimeSigned[i] < 0 && !reachable[i] { strayMaterial += 1 }
                if base.slimeSigned[i] > 5 * base.texel { farOutside += 1 }
            }
        }
        Checks.report(
            "no flow in separate areas or far outside the slime [\(name)]",
            strayMaterial == 0 && farOutside == 0,
            "\(flowTexels) texels with flow, \(strayMaterial) in unreachable slime, \(farOutside) farther than 5 texels outside"
        )
    }

    /// The faster solver stays on the tightly converged solution.
    static func solverAgainstReference() {
        let s = scene(8)
        let parameters = FieldParameters()
        func solve(_ omega: Double, _ tolerance: Float, _ cap: Int) -> FlowData {
            DrainField.poissonOmega = omega
            DrainField.poissonTolerance = tolerance
            DrainField.poissonSweepCap = cap
            let base = SlimeBase(slime: s.slimeMask(), local: s.size, parameters: parameters)!
            return FlowData(
                base: base, drain: s.drainMask(), kind: .poisson, parameters: parameters)!
        }
        let reference = solve(1.9, 0.0005, 60000)
        let fast = solve(1.98, 0.01, 6000)
        DrainField.poissonOmega = 1.98
        DrainField.poissonTolerance = 0.01
        DrainField.poissonSweepCap = 6000
        var top: Float = 1
        for p in reference.potential where p > top { top = p }
        var potentialDeviation: Float = 0
        var arcDeviation: Float = 0
        for i in 0..<reference.phase.count where reference.phase[i] >= 0 && fast.phase[i] >= 0 {
            potentialDeviation = max(
                potentialDeviation, abs(fast.potential[i] - reference.potential[i]) / top)
            arcDeviation = max(arcDeviation, abs(fast.phase[i] - reference.phase[i]))
        }
        Checks.report(
            "solver settings keep the converged solution [poisson]",
            potentialDeviation < 0.002 && arcDeviation < 0.5,
            String(
                format: "potential deviation %.4f of the maximum, arc length deviation %.2f px",
                potentialDeviation, arcDeviation))
    }

    /// Bottleneck and largest scene: the residual target is reached before the sweep cap.
    static func solverConvergedHard() {
        var worst: Float = 0
        for s in [scene(8), Measure.largest] {
            let f = Checks.field(s, kind: .poisson)
            worst = max(worst, f.residual)
        }
        Checks.report(
            "residual target reached on bottleneck and largest scene [poisson]", worst < 0.0101,
            String(format: "largest residual %.4f (target 0.01)", worst))
    }

    static func cacheReuse() {
        let pipeline = FieldPipeline()
        let s = scene(8)
        func stats(_ r: FieldRequest) -> FieldStats { pipeline.run(r)!.stats }
        let first = stats(request(s, kind: .poisson))
        let lowering = stats(request(s, kind: .poisson, sink: 0.4))
        let variantOnly = stats(request(s, kind: .poisson, sink: 0.4))
        let layout = stats(request(s, kind: .poisson, sink: 0.4, layout: .single2))
        let field = stats(request(s, kind: .geodesic, sink: 0.4))
        let back = stats(request(s, kind: .poisson, sink: 0.4))
        let smoothing = stats(request(s, kind: .poisson, sink: 0.4, smoothing: 4))
        let ok =
            !first.baseReused && !first.flowReused
            && lowering.baseReused && lowering.flowReused
            && variantOnly.baseReused && variantOnly.flowReused
            && layout.baseReused && layout.flowReused
            && field.baseReused && !field.flowReused
            && back.baseReused && back.flowReused
            && smoothing.baseReused && !smoothing.flowReused && smoothing.solveReused
            && !first.solveReused
        Checks.report(
            "reuse: lowering, layout and variant keep base and flow; field switch recomputes the solve, smoothing only the derivation",
            ok,
            String(
                format:
                    "cold %.0f ms, lowering %.0f ms, layout %.0f ms, field switch %.0f ms, back to first field %.0f ms",
                first.totalMilliseconds, lowering.totalMilliseconds, layout.totalMilliseconds,
                field.totalMilliseconds, back.totalMilliseconds))
        let other = stats(request(scene(1), kind: .poisson))
        Checks.report(
            "reuse: another scene recomputes base and flow", !other.baseReused && !other.flowReused,
            String(format: "%.0f ms", other.totalMilliseconds))
    }

    static func cacheBounded() {
        let pipeline = FieldPipeline()
        let s = scene(1)
        for smoothing in [0, 2, 4, 6, 8, 10] as [Float] {
            _ = pipeline.run(request(s, kind: .geodesic, smoothing: smoothing))
        }
        _ = pipeline.run(request(scene(2), kind: .geodesic))
        let entries = pipeline.cachedEntries
        Checks.report(
            "caches stay bounded",
            entries.base <= FieldPipeline.baseLimit && entries.flow <= FieldPipeline.flowLimit
                && entries.solve <= FieldPipeline.solveLimit,
            "\(entries.base) base, \(entries.solve) solve, \(entries.flow) flow entries after 7 different requests"
        )
    }

    /// The oldest intermediates are really released when the cache evicts them.
    static func intermediatesFreed() {
        let pipeline = FieldPipeline()
        weak var firstFlow: FlowData?
        weak var firstBase: SlimeBase?
        weak var firstSolve: FlowPrelude?
        do {
            let r = pipeline.run(request(scene(1), kind: .poisson))!
            firstFlow = r.flow
            firstBase = r.base
            firstSolve = r.flow.prelude
        }
        let held = firstFlow != nil && firstBase != nil
        for id in [2, 3, 4] {
            _ = pipeline.run(request(scene(id), kind: .geodesic))
        }
        Checks.report(
            "evicted intermediates are freed",
            held && firstFlow == nil && firstBase == nil && firstSolve == nil,
            "cached while current: \(held), released after eviction: \(firstFlow == nil && firstBase == nil)"
        )
    }

    /// Ten lowering changes in a burst: identical flow data, so the worker neither
    /// recomputes nor delivers stale results.
    static func serviceCoalescing() {
        let service = FieldService()
        let s = scene(8)
        let done = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var delivered: [Float] = []
        // Warm the caches so the worker is quick and the burst arrives while it runs.
        _ = service.pipeline.run(request(s, kind: .poisson, sink: 0))
        for k in 0..<10 {
            let sink = Float(k) / 10
            service.submit(request(s, kind: .poisson, sink: sink)) { result in
                if result != nil {
                    lock.lock()
                    delivered.append(sink)
                    lock.unlock()
                }
                done.signal()
            }
        }
        for _ in 0..<10 { done.wait() }
        let counters = service.counters()
        Checks.report(
            "burst of 10 identical-flow requests coalesces, last wins",
            delivered.last == 0.9 && counters.started < 10 && counters.dropped > 0
                && delivered.count <= counters.started,
            "started \(counters.started), dropped \(counters.dropped), delivered \(delivered.count), last sink \(delivered.last ?? -1)"
        )
    }

    /// A running solve is cancelled when the newest request needs different flow data.
    static func serviceCancellation() {
        let service = FieldService()
        let done = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var firstCancelled = false
        var secondDelivered = false
        service.submit(request(Measure.largest, kind: .poisson)) { result in
            lock.lock()
            firstCancelled = result == nil
            lock.unlock()
            done.signal()
        }
        Thread.sleep(forTimeInterval: 0.25)
        service.submit(request(scene(1), kind: .geodesic)) { result in
            lock.lock()
            secondDelivered = result != nil
            lock.unlock()
            done.signal()
        }
        done.wait()
        done.wait()
        let counters = service.counters()
        Checks.report(
            "stale running request is cancelled, newest is delivered",
            firstCancelled && secondDelivered && counters.cancelled >= 1,
            "first cancelled: \(firstCancelled), second delivered: \(secondDelivered), cancelled runs \(counters.cancelled)"
        )
    }
}
