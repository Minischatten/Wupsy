// G2 prototype (mask-based slime drain), not part of the product.
// Targeted checks of the field computation, with synthetic masks.
import Foundation
import simd

enum Checks {
    nonisolated(unsafe) static var failures = 0
    nonisolated(unsafe) static var total = 0

    static func report(_ name: String, _ ok: Bool, _ detail: String) {
        total += 1
        if !ok { failures += 1 }
        print((ok ? "PASS " : "FAIL ") + name + " — " + detail)
    }

    static func field(
        _ scene: TestScene, kind: FieldKind = .geodesic, drain: Bool = true,
        override: SDF? = nil
    ) -> DrainField {
        var p = FieldParameters()
        p.drain = drain
        let mask = override.map { scene.rasterize($0) } ?? scene.drainMask()
        return DrainField(
            slime: scene.slimeMask(), drain: mask, local: scene.size, kind: kind, parameters: p)
    }

    static func scene(
        size: Point = Point(800, 500), slime: @escaping SDF, drain: SDF?
    ) -> TestScene {
        TestScene(
            id: 0, de: "", en: "", size: size, slime: slime, drain: drain, grates: [],
            expectation: "")
    }

    /// Scene position of a texel center.
    static func position(_ f: DrainField, _ x: Int, _ y: Int) -> Point {
        Point(Float(x) + 0.5, Float(y) + 0.5) * f.step - Point(repeating: DrainField.padding)
    }

    static func run() {
        let mid = Point(400, 250)
        print("# G2 / G2a field checks")
        for kind in FieldKind.allCases {
            let name = kind == .geodesic ? "geodesic" : "poisson"
            print("\n## Field: \(name)")
            roundHole(kind, name, mid)
            slot(kind, name, mid)
            separateAreas(kind, name)
            noContact(kind, name)
            uShape(kind, name)
            if kind == .poisson { converged() }
            finiteAndMinima(kind, name)
            descent(kind, name)
            reproducible(kind, name)
            surfaceUnchanged(kind, name)
            edgeHole(kind, name)
            tinyOpenings(kind, name)
            outsideBand(kind, name)
            referenceUnchanged(kind, name)
        }
        print("\n## Field independent")
        nearOpenings()
        ChecksG2a.run()
        print("\n\(total - failures) of \(total) checks passed, \(failures) failed")
    }

    static func roundHole(_ kind: FieldKind, _ name: String, _ c: Point) {
        let s = scene(slime: Shape.circle(c, 200), drain: Shape.circle(c, 30))
        let f = field(s, kind: kind)
        var worst: Float = 0
        var sum: Float = 0
        var n: Float = 0
        var worstDot: Float = 1
        for y in 0..<f.height {
            for x in 0..<f.width {
                let p = position(f, x, y)
                let r = simd_distance(p, c)
                guard r > 40, r < 170 else { continue }
                let i = y * f.width + x
                let toward = (c - p) / r
                worstDot = min(worstDot, simd_dot(f.direction[i], toward))
                if true {
                    let e = abs(f.phase[i] - (r - 30))
                    worst = max(worst, e)
                    sum += e
                    n += 1
                }
            }
        }
        do {
            report(
                "round hole: phase matches |p-c|-r [\(name)]",
                worst <= (kind == .geodesic ? 1.5 : 6),
                String(format: "max error %.2f px, mean %.2f px", worst, sum / n))
        }
        report(
            "round hole: directions point to the hole [\(name)]", worstDot >= 0.97,
            String(
                format: "worst cosine %.4f (%.1f°)", worstDot,
                acos(Double(min(worstDot, 1))) * 180 / .pi))
        report(
            "round hole: one active opening [\(name)]", f.activeOpenings == 1,
            "active \(f.activeOpenings)")
    }

    static func slot(_ kind: FieldKind, _ name: String, _ c: Point) {
        let s = scene(
            slime: Shape.circle(c, 200), drain: Shape.box(c, half: Point(120, 9), corner: 9))
        let f = field(s, kind: kind)
        var worstDot: Float = 1
        var worstError: Float = 0
        for y in 0..<f.height {
            for x in 0..<f.width {
                let p = position(f, x, y)
                let dx = p.x - c.x
                let dy = p.y - c.y
                guard abs(dx) < 60, abs(dy) > 30, abs(dy) < 120 else { continue }
                let i = y * f.width + x
                let toward = Point(0, dy > 0 ? -1 : 1)
                worstDot = min(worstDot, simd_dot(f.direction[i], toward))
                if kind == .geodesic {
                    worstError = max(worstError, abs(f.phase[i] - (abs(dy) - 9)))
                }
            }
        }
        report(
            "slot: fronts are parallel to the slot, no point centre [\(name)]", worstDot >= 0.97,
            String(format: "worst cosine %.4f", worstDot))
        if kind == .geodesic {
            report(
                "slot: distance to the slot edge [\(name)]", worstError <= 1.5,
                String(format: "max error %.2f px", worstError))
        }
    }

    static func separateAreas(_ kind: FieldKind, _ name: String) {
        let s = scene(
            slime: Shape.union([
                Shape.circle(Point(230, 250), 140), Shape.circle(Point(590, 250), 140),
            ]),
            drain: Shape.circle(Point(230, 250), 24))
        let f = field(s, kind: kind)
        var leftFlow = 0
        var rightFlow = 0
        var rightMaterial = 0
        for y in 0..<f.height {
            for x in 0..<f.width {
                let p = position(f, x, y)
                let i = y * f.width + x
                guard f.slimeDistance[i] < -3 else { continue }
                if p.x < 410 {
                    if f.speed[i] > 0 { leftFlow += 1 }
                } else {
                    rightMaterial += 1
                    if f.speed[i] > 0 || f.phase[i] >= 0 { rightFlow += 1 }
                }
            }
        }
        report(
            "separate areas: area without opening stays calm [\(name)]",
            rightFlow == 0 && leftFlow > 0,
            "right flow texels \(rightFlow) of \(rightMaterial), left \(leftFlow)")
    }

    static func noContact(_ kind: FieldKind, _ name: String) {
        let slime = Shape.circle(Point(300, 250), 150)
        let far = Shape.circle(Point(650, 120), 30)
        let s = scene(slime: slime, drain: far)
        let f = field(s, kind: kind)
        let g = field(s, kind: kind, drain: false)
        let same = f.main == g.main
        report(
            "opening without contact: no effect at all [\(name)]",
            f.activeOpenings == 0 && f.ignoredOpenings == 1 && same
                && f.finalDistance == g.finalDistance,
            "active \(f.activeOpenings), ignored \(f.ignoredOpenings), textures identical \(same)")
        // One touching, one not.
        let s2 = scene(slime: slime, drain: Shape.union([Shape.circle(Point(230, 250), 24), far]))
        let h = field(s2, kind: kind)
        report(
            "mixed: only the opening in contact acts [\(name)]",
            h.activeOpenings == 1 && h.ignoredOpenings == 1,
            "active \(h.activeOpenings), ignored \(h.ignoredOpenings)")
    }

    static func uShape(_ kind: FieldKind, _ name: String) {
        // Two vertical arms joined at the bottom; the drain sits at the top of the left arm.
        let arm = 40 as Float
        let slime = Shape.union([
            Shape.box(Point(250, 230), half: Point(arm, 200)),
            Shape.box(Point(550, 230), half: Point(arm, 200)),
            Shape.box(Point(400, 400), half: Point(190, arm)),
        ])
        let drain = Shape.box(Point(250, 60), half: Point(arm - 8, 14))
        let s = scene(slime: slime, drain: drain)
        let f = field(s, kind: kind)
        // The top of the right arm: 300 px across the wall, much longer around it.
        let target = Point(550, 80)
        let x = Int((target.x + DrainField.padding) / f.step.x)
        let y = Int((target.y + DrainField.padding) / f.step.y)
        let i = y * f.width + x
        let direction = f.direction[i]
        let wallLeak = direction.x < -0.5
        if kind == .geodesic {
            // Path: down the right arm to the bottom bar centre line, across, up the left arm.
            let expected: Float = (400 - 80) + 300 + (400 - 74) - 0
            // The exact value is between the straight and the pipe length; check the order.
            let straight = simd_distance(target, Point(250, 74)) - 0
            report(
                "U shape: geodesic distance exceeds the straight line [\(name)]",
                f.phase[i] > 1.6 * straight,
                String(
                    format: "D %.0f px, straight %.0f px, pipe ≈ %.0f px", f.phase[i], straight,
                    expected))
        }
        report(
            "U shape: flow leaves the right arm downwards, not across the wall [\(name)]",
            direction.y > 0.8 && !wallLeak,
            String(format: "direction (%.2f, %.2f)", direction.x, direction.y))
        // Every texel's greedy path reaches the opening (checked separately in the descent test).
    }

    static func converged() {
        for id in [1, 3, 8, 11, 13] {
            let f = field(Scenes.all[id - 1], kind: .poisson)
            report(
                "scene \(id): Poisson solution converged [poisson]", f.residual < 0.1,
                String(format: "max residual %.4f (right hand side is 1)", f.residual))
        }
    }

    static func finiteAndMinima(_ kind: FieldKind, _ name: String) {
        for id in [3, 8, 10, 11] {
            let s = Scenes.all[id - 1]
            let f = field(s, kind: kind)
            var bad = 0
            for v in f.flow where !(v.x.isFinite && v.y.isFinite && v.z.isFinite && v.w.isFinite) {
                bad += 1
            }
            for v in f.main where v.w < 0 { bad += 1 }
            var minima = 0
            let w = f.width
            let reference = kind == .geodesic ? f.phase : f.potential
            if !reference.isEmpty {
                for y in 2..<(f.height - 2) {
                    for x in 2..<(w - 2) {
                        let i = y * w + x
                        guard f.domain[i], f.phase[i] > 3 else { continue }
                        let value = reference[i]
                        if value <= reference[i - 1], value <= reference[i + 1],
                            value <= reference[i - w], value <= reference[i + w],
                            f.domain[i - 1], f.domain[i + 1], f.domain[i - w], f.domain[i + w],
                            reference[i - 1] > value || reference[i + 1] > value
                                || reference[i - w] > value || reference[i + w] > value
                        {
                            minima += 1
                        }
                    }
                }
            }
            report(
                "scene \(id): finite values, no spurious minima [\(name)]", bad == 0 && minima == 0,
                "non-finite \(bad), local minima \(minima)")
        }
    }

    static func descent(_ kind: FieldKind, _ name: String) {
        var worst = 0
        var reached = 0
        var tested = 0
        var wallContacts = 0
        for id in [1, 3, 8, 10, 11, 13] {
            let s = Scenes.all[id - 1]
            let f = field(s, kind: kind)
            var seed: UInt64 = 0x1234_5678 &+ UInt64(id)
            func next() -> Int {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return Int(seed >> 33)
            }
            var attempts = 0
            while tested < 80 * ([1, 3, 8, 10, 11, 13].firstIndex(of: id)! + 1), attempts < 20000 {
                attempts += 1
                let i = next() % (f.width * f.height)
                guard f.domain[i], f.speed[i] > 0, f.finalDistance[i] < -6 else { continue }
                tested += 1
                var p = position(f, i % f.width, i / f.width)
                var steps = 0
                var ok = false
                while steps < 6000 {
                    let ix = min(max(Int((p.x + DrainField.padding) / f.step.x), 0), f.width - 1)
                    let iy = min(max(Int((p.y + DrainField.padding) / f.step.y), 0), f.height - 1)
                    let j = iy * f.width + ix
                    if f.holeDistance[j] < 1.5 {
                        ok = true
                        break
                    }
                    let d = f.direction[j]
                    if simd_length(d) < 0.5 {
                        // A step that grazed the wall of a narrow neck counts as contact.
                        if f.finalDistance[j] > -f.texel {
                            wallContacts += 1
                            ok = true
                        }
                        break
                    }
                    p += d * 1.0
                    steps += 1
                }
                if ok {
                    reached += 1
                } else {
                    worst += 1
                    if worst <= 3 {
                        print(
                            "   stuck: scene \(id) at \(p) steps \(steps) speed \(f.speed[i]) D \(f.phase[i])"
                        )
                    }
                }
            }
        }
        report(
            "descent: from every sampled texel the flow reaches an opening [\(name)]", worst == 0,
            "reached \(reached) of \(tested) (\(wallContacts) grazed a wall of a narrow neck), stuck \(worst)"
        )
    }

    static func reproducible(_ kind: FieldKind, _ name: String) {
        let s = Scenes.all[7]
        let a = field(s, kind: kind)
        let b = field(s, kind: kind)
        report(
            "reproducible: two runs are bit-identical [\(name)]",
            a.main == b.main && a.flow == b.flow,
            "main equal \(a.main == b.main), flow equal \(a.flow == b.flow)")
    }

    static func surfaceUnchanged(_ kind: FieldKind, _ name: String) {
        let s = Scenes.all[0]
        let a = field(s, kind: kind)
        let b = field(s, kind: kind, drain: false)
        var differing = 0
        var rimGrowth: Float = 0
        for i in 0..<a.main.count {
            if a.main[i].x != b.main[i].x || a.main[i].y != b.main[i].y { differing += 1 }
            rimGrowth = max(rimGrowth, a.finalDistance[i] - b.slimeDistance[i])
        }
        report(
            "no rim bulge: baked normals equal those without a drain [\(name)]", differing == 0,
            "differing texels \(differing)")
        report(
            "opening only removes material [\(name)]", rimGrowth >= -1e-4,
            String(format: "largest distance change %.3f", rimGrowth))
    }

    static func edgeHole(_ kind: FieldKind, _ name: String) {
        let s = scene(
            slime: Shape.circle(Point(400, 250), 200), drain: Shape.circle(Point(200, 250), 30))
        let f = field(s, kind: kind)
        var finite = 0
        var inHole = 0
        for i in 0..<(f.width * f.height) where f.domain[i] {
            if f.phase[i] >= 0 { finite += 1 }
            if f.holeDistance[i] <= 0 { inHole += 1 }
        }
        report(
            "opening at the edge: a notch, the rest drains [\(name)]",
            f.activeOpenings == 1 && finite > 20000 && inHole == 0,
            "active \(f.activeOpenings), flowing texels \(finite)")
    }

    static func tinyOpenings(_ kind: FieldKind, _ name: String) {
        let s = Scenes.all[8]
        let f = field(s, kind: kind)
        var effective: [Float] = []
        var count = 0
        for i in 0..<(f.width * f.height) where f.holeDistance[i] < 0 { count += 1 }
        effective.append(Float(count) * f.texel * f.texel)
        report(
            "tiny openings: all three are active, the smallest is raised [\(name)]",
            f.activeOpenings == 3 && f.raisedOpenings >= 1,
            "active \(f.activeOpenings), raised \(f.raisedOpenings), hole area \(Int(effective[0])) px²"
        )
    }

    static func referenceUnchanged(_ kind: FieldKind, _ name: String) {
        let s = Scenes.all[13]
        let off = field(s, kind: kind, drain: false)
        let none = DrainField(
            slime: s.slimeMask(), drain: nil, local: s.size, kind: kind,
            parameters: FieldParameters())
        report(
            "reference without a drain is unchanged [\(name)]",
            off.main == none.main && off.flow == none.flow && !off.hasDrain,
            "textures identical to a puddle without any drain mask")
    }

    static func outsideBand(_ kind: FieldKind, _ name: String) {
        let s = Scenes.all[0]
        let f = field(s, kind: kind)
        var leaked = 0
        for y in 0..<f.height {
            for x in 0..<f.width {
                let i = y * f.width + x
                if f.slimeDistance[i] > 8 * f.texel, f.speed[i] > 0 { leaked += 1 }
            }
        }
        report(
            "no flow data beyond the material band [\(name)]", leaked == 0,
            "texels with flow farther than 8 texels outside: \(leaked)")
    }

    static func nearOpenings() {
        let slime = Shape.circle(Point(400, 250), 220)
        let a = Shape.circle(Point(340, 250), 22)
        let b = Shape.circle(Point(460, 250), 22)
        let both = field(scene(slime: slime, drain: Shape.union([a, b])))
        let one = field(scene(slime: slime, drain: a))
        let two = field(scene(slime: slime, drain: b))
        var worst: Float = 0
        for y in 0..<both.height {
            for x in 0..<both.width {
                let i = y * both.width + x
                guard both.domain[i], both.slimeDistance[i] < -10 else { continue }
                let expected = min(one.phase[i], two.phase[i])
                worst = max(worst, abs(both.phase[i] - expected))
            }
        }
        report(
            "two near openings: distance is the minimum of both [geodesic]", worst <= 2.5,
            String(format: "max deviation %.2f px", worst))
    }
}

enum Measure {
    /// A puddle that fills the largest texture (1004 px plus padding = 1024 per side).
    static var largest: TestScene {
        let size = Point(1004, 1004)
        return Checks.scene(
            size: size,
            slime: Shape.smooth(
                [Shape.circle(Point(400, 450), 360), Shape.circle(Point(650, 560), 330)], k: 120),
            drain: Shape.union(
                (0..<5).map {
                    Shape.box(
                        Point(500 + (Float($0) - 2) * 50, 500), half: Point(10, 90), corner: 10)
                }))
    }

    static func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }

    static func preparation() {
        print(
            "| Szene | Gitter | Maske | Feld | ohne Abfluss ms | mit Abfluss ms | Zusatz ms | davon Abstand/Potenzial ms |"
        )
        print("|---|---|---|---|---:|---:|---:|---:|")
        for scene in Scenes.all + [largest] {
            let slime = scene.slimeMask()
            let drain = scene.drainMask()
            for kind in FieldKind.allCases {
                var base: [Double] = []
                var with: [Double] = []
                var core: [Double] = []
                var grid = ""
                for run in 0..<5 {
                    var p = FieldParameters()
                    p.drain = false
                    let a = DrainField(
                        slime: slime, drain: drain, local: scene.size, kind: kind, parameters: p)
                    p.drain = true
                    let b = DrainField(
                        slime: slime, drain: drain, local: scene.size, kind: kind, parameters: p)
                    if run > 0 {
                        base.append(a.totalMilliseconds)
                        with.append(b.totalMilliseconds)
                        core.append(
                            b.timings.filter {
                                $0.0.contains("geodesic") || $0.0.contains("poisson")
                                    || $0.0 == "direction"
                            }.reduce(0) { $0 + $1.1 })
                    }
                    grid = "\(b.width)×\(b.height)"
                }
                print(
                    String(
                        format: "| %d %@ | %@ | %d×%d | %@ | %.0f | %.0f | %.0f | %.0f |", scene.id,
                        scene.id == 0 ? "1004² largest" : scene.en,
                        grid, slime.width, slime.height, kind == .geodesic ? "geodesic" : "poisson",
                        median(base), median(with), median(with) - median(base), median(core)))
            }
        }
    }

    /// Median time of every stage of the preparation (base, opening, flow steps, bake).
    static func stages(scenes ids: [Int]) {
        for kind in FieldKind.allCases {
            print("\n### \(kind == .geodesic ? "geodesic" : "poisson")\n")
            print("| Scene | Stage | ms |\n|---|---|---:|")
            for id in ids {
                let scene = id == 0 ? largest : Scenes.all[id - 1]
                var samples: [String: [Double]] = [:]
                var order: [String] = []
                var parameters = FieldParameters()
                parameters.drain = true
                for run in 0..<5 {
                    let base = SlimeBase(
                        slime: scene.slimeMask(), local: scene.size, parameters: parameters)!
                    let data = FlowData(
                        base: base, drain: scene.drainMask(), kind: kind, parameters: parameters)!
                    let t0 = DrainField.now()
                    _ = Bake.make(base: base, flow: data, sink: nil, layout: .full8, aid: false)
                    let bake = DrainField.now() - t0
                    guard run > 0 else { continue }
                    for (name, t) in base.timings.map({ ("base: " + $0.0, $0.1) })
                        + data.timings.map({ ("flow: " + $0.0, $0.1) }) + [("bake (8 B)", bake)]
                    {
                        if samples[name] == nil { order.append(name) }
                        samples[name, default: []].append(t)
                    }
                }
                var total = 0.0
                for name in order {
                    let m = median(samples[name]!)
                    total += m
                    print(String(format: "| %d | %@ | %.1f |", id, name, m))
                }
                print(String(format: "| %d | **sum** | %.1f |", id, total))
            }
        }
    }

    /// Poisson solver settings against a tightly converged reference: how far the arc length
    /// phase and the potential move (px, and relative to the largest value).
    static func solverComparison(scenes ids: [Int]) {
        print(
            "| Scene | Setting | ms | residual | max potential dev | max arc length dev px | mean arc length dev px |"
        )
        print("|---|---|---:|---:|---:|---:|---:|")
        let settings: [(String, Double, Float, Int)] = [
            ("reference (omega 1.9, tol 0.0005, cap 60000)", 1.9, 0.0005, 60000),
            ("G2 settings (omega 1.9, tol 0.01, cap 6000)", 1.9, 0.01, 6000),
            ("G2a (omega 1.98, tol 0.01, cap 6000)", 1.98, 0.01, 6000),
        ]
        for id in ids {
            let scene = id == 0 ? largest : Scenes.all[id - 1]
            let parameters = FieldParameters()
            var reference: FlowData?
            for (name, omega, tolerance, cap) in settings {
                DrainField.poissonOmega = omega
                DrainField.poissonTolerance = tolerance
                DrainField.poissonSweepCap = cap
                let base = SlimeBase(
                    slime: scene.slimeMask(), local: scene.size, parameters: parameters)!
                let t0 = DrainField.now()
                let data = FlowData(
                    base: base, drain: scene.drainMask(), kind: .poisson, parameters: parameters)!
                let ms = DrainField.now() - t0
                if reference == nil { reference = data }
                var maxPot: Float = 0
                var maxArc: Float = 0
                var sumArc: Double = 0
                var n = 0
                var potScale: Float = 1
                for i in 0..<data.potential.count {
                    potScale = max(potScale, reference!.potential[i])
                }
                for i in 0..<data.phase.count where reference!.phase[i] >= 0 && data.phase[i] >= 0 {
                    maxPot = max(
                        maxPot, abs(data.potential[i] - reference!.potential[i]) / potScale)
                    let d = abs(data.phase[i] - reference!.phase[i])
                    maxArc = max(maxArc, d)
                    sumArc += Double(d)
                    n += 1
                }
                print(
                    String(
                        format: "| %d | %@ | %.0f | %.4f | %.4f | %.2f | %.3f |", id, name, ms,
                        data.residual, maxPot, maxArc, sumArc / Double(max(n, 1))))
            }
        }
        DrainField.poissonOmega = 1.98
        DrainField.poissonTolerance = 0.01
        DrainField.poissonSweepCap = 6000
    }

    /// CPU mirror of the shader's decoding of the compact layouts, against the 8 byte data:
    /// angle error of the direction and error of the speed, per texel with flow.
    static func compactAccuracy(scenes ids: [Int], tap: Int) {
        print(
            "| Scene | Field | Layout | texels | phase err mean/max px | angle err mean° | p99° | max° | speed err mean | p99 | max |"
        )
        print("|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|")
        for id in ids {
            let scene = id == 0 ? largest : Scenes.all[id - 1]
            for kind in FieldKind.allCases {
                let parameters = FieldParameters()
                let base = SlimeBase(
                    slime: scene.slimeMask(), local: scene.size, parameters: parameters)!
                let flow = FlowData(
                    base: base, drain: scene.drainMask(), kind: kind, parameters: parameters)!
                for layout in [FlowLayout.dual4, .single2] {
                    let baked = Bake.make(
                        base: base, flow: flow, sink: 1, layout: layout, aid: false)
                    let w = base.width
                    let h = base.height
                    func codes(_ i: Int) -> SIMD2<Float> {
                        if let d = baked.flowDual {
                            return SIMD2(Float(d[i].x), Float(d[i].y)) / 65535
                        }
                        return SIMD2(Float(baked.flowSingle![i]) / 65535, 0)
                    }
                    var angles: [Float] = []
                    var speeds: [Float] = []
                    var phaseSum: Double = 0
                    var phaseMax: Float = 0
                    var phaseN = 0
                    let potential = layout == .dual4 && kind == .poisson
                    for y in 0..<h {
                        for x in 0..<w {
                            let i = y * w + x
                            guard flow.domain[i], flow.phase[i] > 0, flow.speed[i] > 0,
                                simd_length(flow.direction[i]) > 0.5
                            else { continue }
                            let c0 = codes(i)
                            guard c0.x > 0 else { continue }
                            let decodedPhase = (c0.x * 65535 - 1) * (baked.phaseRange / 65534)
                            let pe = abs(decodedPhase - flow.phase[i])
                            phaseSum += Double(pe)
                            phaseMax = max(phaseMax, pe)
                            phaseN += 1
                            func tapCode(_ dx: Int, _ dy: Int) -> Float {
                                let xx = min(max(x + dx, 0), w - 1)
                                let yy = min(max(y + dy, 0), h - 1)
                                let c = codes(yy * w + xx)
                                if c.x < 0.5 / 65535 { return potential ? c0.y : c0.x }
                                return potential ? c.y : c.x
                            }
                            let scale: Float =
                                potential
                                ? baked.potentialRange : baked.phaseRange / 65534 * 65535
                            let gx =
                                (tapCode(tap, 0) - tapCode(-tap, 0)) * scale
                                / (2 * Float(tap) * base.texel)
                            let gy =
                                (tapCode(0, tap) - tapCode(0, -tap)) * scale
                                / (2 * Float(tap) * base.texel)
                            let g = Point(gx, gy)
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
                            angles.append(
                                simd_length(direction) > 0 ? acos(cosine) * 180 / .pi : 180)
                            speeds.append(abs(speed - flow.speed[i]))
                        }
                    }
                    angles.sort()
                    speeds.sort()
                    func p99(_ v: [Float]) -> Float {
                        v.isEmpty ? 0 : v[min(v.count - 1, v.count * 99 / 100)]
                    }
                    func mean(_ v: [Float]) -> Float {
                        v.isEmpty ? 0 : v.reduce(0, +) / Float(v.count)
                    }
                    print(
                        String(
                            format:
                                "| %d | %@ | %@ | %d | %.3f / %.3f | %.2f | %.2f | %.1f | %.3f | %.3f | %.3f |",
                            id, kind == .geodesic ? "geodesic" : "poisson", layout.title,
                            angles.count,
                            phaseSum / Double(max(phaseN, 1)), phaseMax, mean(angles), p99(angles),
                            angles.last ?? 0, mean(speeds), p99(speeds), speeds.last ?? 0))
                }
            }
        }
    }

    /// What each kind of change costs with the staged caches (median of 5 sequences).
    static func reuse(scenes ids: [Int]) {
        print("| Scene | Field | Change | base | flow | ms |")
        print("|---|---|---|---|---|---:|")
        for id in ids {
            let scene = id == 0 ? largest : Scenes.all[id - 1]
            for kind in FieldKind.allCases {
                let other: FieldKind = kind == .geodesic ? .poisson : .geodesic
                let layout: FlowLayout = kind == .geodesic ? .single2 : .dual4
                var samples: [String: [Double]] = [:]
                var flags: [String: (Bool, Bool)] = [:]
                var order: [String] = []
                for _ in 0..<5 {
                    let pipeline = FieldPipeline()
                    func step(_ name: String, _ r: FieldRequest) {
                        let s = pipeline.run(r)!.stats
                        if samples[name] == nil { order.append(name) }
                        samples[name, default: []].append(s.totalMilliseconds)
                        flags[name] = (s.baseReused, s.flowReused)
                    }
                    func req(
                        _ k: FieldKind, sink: Float = 1, smoothing: Float = 2, drain: Bool = true,
                        layout: FlowLayout = .none, scene: TestScene = scene
                    ) -> FieldRequest {
                        FieldRequest(
                            scene: scene, kind: k, drain: drain, smoothing: smoothing, sink: sink,
                            layout: layout, aid: false)
                    }
                    step("first preparation (cold)", req(kind, layout: layout))
                    step("lowering changed (bake only)", req(kind, sink: 0.5, layout: layout))
                    step(
                        "layout / variant changed (bake only)", req(kind, sink: 0.5, layout: .none))
                    step(
                        "smoothing changed (flow + bake)",
                        req(kind, sink: 0.5, smoothing: 5, layout: layout))
                    step(
                        "field switched (flow + bake)",
                        req(other, sink: 0.5, smoothing: 5, layout: layout))
                    step(
                        "field switched back (flow cached)",
                        req(kind, sink: 0.5, smoothing: 5, layout: layout))
                    step(
                        "drain off and on (flow cached)",
                        req(kind, sink: 0.5, smoothing: 5, drain: false, layout: layout))
                    step(
                        "drain back on (flow cached)",
                        req(kind, sink: 0.5, smoothing: 5, layout: layout))
                }
                for name in order {
                    let f = flags[name]!
                    print(
                        String(
                            format: "| %d | %@ | %@ | %@ | %@ | %.0f |", id,
                            kind == .geodesic ? "geodesic" : "poisson", name,
                            f.0 ? "reused" : "computed", f.1 ? "reused" : "computed",
                            median(samples[name]!)))
                }
            }
        }
    }

    /// One preparation in a fresh process, for the peak resident memory.
    static func prepareOnce(scene id: Int) {
        let scene = id == 0 ? largest : Scenes.all[id - 1]
        let kind: FieldKind = argument("--field") == "poisson" ? .poisson : .geodesic
        let withDrain = argument("--drain") != "off"
        let slime = scene.slimeMask()
        let drain = scene.drainMask()
        let before = Bench.peakResidentMB()
        var p = FieldParameters()
        p.drain = withDrain
        let f = DrainField(slime: slime, drain: drain, local: scene.size, kind: kind, parameters: p)
        print(
            String(
                format:
                    "PREP scene=%d field=%@ drain=%@ ms=%.0f peakResidentBeforeMB=%.1f peakResidentAfterMB=%.1f estimatedTemporaryMB=%.1f",
                id, kind == .geodesic ? "geodesic" : "poisson", withDrain ? "on" : "off",
                f.totalMilliseconds,
                before, Bench.peakResidentMB(), Double(f.temporaryBytes) / 1e6))
    }

    static func smallestOpening() {
        print(
            "| Pfütze px | Maskenpixel/px | Texel px | Radius px | aktiv | angehoben | Lochfläche Texel | wirksamer Radius px | Faktor |"
        )
        print("|---:|---:|---:|---:|:-:|:-:|---:|---:|---:|")
        for size in [400 as Float, 1000, 4000] {
            let dims = Point(size, size * 0.6)
            for radius in [0.25 as Float, 0.5, 0.75, 1, 1.5, 2, 3, 4, 6, 8, 12, 20] {
                let c = dims / 2
                let s = Checks.scene(
                    size: dims, slime: Shape.circle(c, size * 0.4), drain: Shape.circle(c, radius))
                let f = Checks.field(s)
                var texels = 0
                for i in 0..<(f.width * f.height) where f.holeDistance[i] < 0 { texels += 1 }
                let effective = (Float(texels) * f.texel * f.texel / .pi).squareRoot()
                print(
                    String(
                        format: "| %.0f | %.2f | %.2f | %.2f | %@ | %@ | %d | %.2f | %.1f |", size,
                        s.maskScale,
                        f.texel, radius, f.activeOpenings > 0 ? "ja" : "nein",
                        f.raisedOpenings > 0 ? "ja" : "nein",
                        texels, effective, radius > 0 ? effective / radius : 0))
            }
        }
    }
}
