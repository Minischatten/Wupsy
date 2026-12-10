// B2 prototype (air and soap bubbles), not part of the product.
// Command line modes: still images and functional checks.
import AppKit
import Foundation
import simd

enum CommandLineTools {
    static func runIfRequested() {
        if let dir = argument("--stills") {
            stills(directory: dir)
            exit(0)
        }
        if CommandLine.arguments.contains("--measure") || argument("--measure") != nil {
            Measure.scenario()
            exit(0)
        }
        if CommandLine.arguments.contains("--lifecycle") {
            Measure.lifecycle()
            exit(0)
        }
        if CommandLine.arguments.contains("--check") {
            Checks.run()
            exit(0)
        }
    }

    static func write(_ data: Data?, _ path: String) {
        guard let data else {
            print("FAILED \(path)")
            return
        }
        try? data.write(to: URL(fileURLWithPath: path))
    }

    static func stills(directory: String) {
        try? FileManager.default.createDirectory(
            atPath: directory, withIntermediateDirectories: true)
        let r = try! BubbleRenderer()
        let size = (1280, 720)
        func still(
            _ name: String, _ p: Params, _ bg: BackgroundKind, t: Double = 6,
            forced: [BubbleKey: Double] = [:], time: Double? = nil
        ) {
            r.setBackground(bg, custom: nil)
            write(
                r.png(params: p, time: time ?? t, forced: forced, width: size.0, height: size.1),
                "\(directory)/\(name).png")
        }
        // Materials on three backgrounds.
        for m in ["A", "B", "C"] {
            var p = Params()
            p.applyMaterial(m)
            p.slots = 36
            for bg in [BackgroundKind.dark, .light, .layers, .gradient] {
                still("material-\(m)-bg\(bg.rawValue)", p, bg)
            }
        }
        // Film levels.
        var c = Params()
        c.applyMaterial("C")
        c.slots = 14
        c.sizeMin = 60
        c.sizeMax = 150
        for f in 0...2 {
            c.film = f
            still("film-F\(f)", c, .dark)
        }
        // Refraction on the layered and the checker background.
        for m in ["B", "C"] {
            var p = Params()
            p.applyMaterial(m)
            p.slots = 20
            p.sizeMin = 50
            p.sizeMax = 130
            p.refractStrength = m == "B" ? 1.0 : 0.6
            for mode in 0...2 {
                p.refractMode = mode
                still("refract-\(m)-R\(mode)-layers", p, .layers)
                still("refract-\(m)-R\(mode)-checker", p, .checker)
            }
        }
        // Bursting: one chosen bubble at four phases of a long, readable burst.
        for end in 2...5 {
            var p = Params()
            p.applyMaterial("C")
            p.endMode = end
            p.slots = 3
            p.sizeMin = 150
            p.sizeMax = 190
            p.popDuration = 0.8
            p.depthEffect = 0
            let frame = BubbleModel.frame(p, time: 6)
            guard let key = frame.keys.first else { continue }
            for (n, phase) in [0.05, 0.25, 0.5, 0.8].enumerated() {
                still("pop-\(end - 2)-\(n)", p, .dark, forced: [key: 6], time: 6 + phase * 0.8)
            }
        }
        // Start of the scene: distributed against empty.
        var s = Params()
        s.applyMaterial("B")
        still("start-distributed", s, .underwater, time: 0)
        s.emptyStart = true
        still("start-empty", s, .underwater, time: 0)
        still("start-empty-8s", s, .underwater, time: 8)
        print("stills written to \(directory)")
    }
}

enum Checks {
    nonisolated(unsafe) static var failures = 0
    static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        print("\(ok ? "PASS" : "FAIL") \(name)\(detail.isEmpty ? "" : " – " + detail)")
        if !ok { failures += 1 }
    }

    static func same(_ a: BubbleFrame, _ b: BubbleFrame) -> Bool {
        a.bubbles.count == b.bubbles.count
            && zip(a.bubbles, b.bubbles).allSatisfy { $0.a == $1.a && $0.b == $1.b && $0.c == $1.c }
            && a.droplets == b.droplets
    }

    static func run() {
        var p = Params()
        p.applyMaterial("B")
        // 1. Determinism and independence of evaluation order.
        let t1 = 37.3
        let t2 = 91.7
        let a1 = BubbleModel.frame(p, time: t1)
        _ = BubbleModel.frame(p, time: t2)
        let a2 = BubbleModel.frame(p, time: t1)
        check("deterministic, independent of evaluation order", same(a1, a2))
        // 2. Steady state at time 0 against the long-run mean.
        var counts: [Int] = []
        for i in 0..<200 {
            counts.append(BubbleModel.frame(p, time: 100 + Double(i) * 0.9).bubbles.count)
        }
        let mean = Double(counts.reduce(0, +)) / Double(counts.count)
        let at0 = Double(BubbleModel.frame(p, time: 0).bubbles.count)
        check(
            "distributed start: count at t=0 within 25 % of the long-run mean",
            abs(at0 - mean) <= 0.25 * mean, "t=0: \(at0), mean: \(mean)")
        var e = p
        e.emptyStart = true
        let empty0 = BubbleModel.frame(e, time: 0).bubbles.count
        let emptyLate = BubbleModel.frame(e, time: 40).bubbles.count
        check(
            "empty start: no bubble at t=0, filled later", empty0 == 0 && emptyLate > 0,
            "t=0: \(empty0), t=40: \(emptyLate)")
        // 3. At most one living event per slot without forced pops.
        var worst = 0
        for ends in EndMode.allCases {
            var q = p
            q.endMode = ends.rawValue
            for i in 0..<400 {
                let f = BubbleModel.frame(q, time: Double(i) * 1.37)
                var seen: [Int: Int] = [:]
                for k in f.keys { seen[k.slot, default: 0] += 1 }
                worst = max(worst, seen.values.max() ?? 0)
            }
        }
        check("never more than one bubble per slot", worst <= 1, "max \(worst)")
        // 4. Region budget: instances never exceed the slots.
        var many = p
        many.slots = 512
        let big = BubbleModel.frame(many, time: 123.4)
        check("instances ≤ slots ≤ buffer capacity (1024)", big.bubbles.count <= 512)
        // 5. Leaving: centres stay near the canvas.
        var l = p
        l.endMode = EndMode.leave.rawValue
        var outside = 0
        var total = 0
        for i in 0..<200 {
            for b in BubbleModel.frame(l, time: 10 + Double(i) * 1.1).bubbles {
                total += 1
                if b.a.x < -b.a.z - 80 || b.a.x > 1920 + b.a.z + 80 || b.a.y < -b.a.z - 80
                    || b.a.y > 1080 + b.a.z + 80
                {
                    outside += 1
                }
            }
        }
        check(
            "leave: bubbles end at the edge of the canvas", total > 0 && outside * 100 <= total,
            "\(outside) of \(total) outside")
        // 6. A forced burst: visible at 24, 30 and 60 FPS, ends cleanly.
        var q = p
        q.endMode = EndMode.tear.rawValue
        q.popDuration = 0.25
        let f0 = BubbleModel.frame(q, time: 50)
        if let key = f0.keys.first {
            for fps in [24, 30, 60] {
                var visible = 0
                var first = -1.0
                for n in 0..<(fps * 2) {
                    let t = 50 + Double(n) / Double(fps)
                    let f = BubbleModel.frame(q, time: t, forced: [key: 50])
                    if let i = f.keys.firstIndex(of: key), f.popping[i] {
                        visible += 1
                        if first < 0 { first = Double(f.bubbles[i].c.x) }
                    }
                }
                let expected = Int((0.25 * Double(fps)).rounded(.down))
                check(
                    "burst of 0.25 s shows ≥ \(expected) frames at \(fps) FPS", visible >= expected,
                    "\(visible) frames, first phase \(String(format: "%.2f", first))")
            }
            let gone = BubbleModel.frame(q, time: 50.26, forced: [key: 50]).keys.contains(key)
            check("a burst bubble is gone after the burst", !gone)
        } else {
            check("a bubble exists for the burst check", false)
        }
        // 7. Droplets only with variant P2.
        var d = p
        d.endMode = EndMode.tearDroplets.rawValue
        d.popDuration = 0.5
        let df = BubbleModel.frame(d, time: 50)
        if let key = df.keys.first {
            let g = BubbleModel.frame(d, time: 50.2, forced: [key: 50])
            check(
                "P2 emits droplets",
                g.droplets.count > 0 && g.droplets.count % Int(d.dropletCount.rounded()) == 0,
                "\(g.droplets.count)")
            d.endMode = EndMode.tear.rawValue
            check(
                "P1 emits none",
                BubbleModel.frame(d, time: 50.2, forced: [key: 50]).droplets.isEmpty)
        }
        // 8. Rendering: R1 and R2 change the picture, R0 frees the R2 textures.
        if let r = try? BubbleRenderer() {
            r.setBackground(.checker, custom: nil)
            var b = Params()
            b.applyMaterial("B")
            b.slots = 12
            b.sizeMin = 60
            b.sizeMax = 120
            b.refractStrength = 1
            func png(_ mode: Int) -> Data? {
                b.refractMode = mode
                return r.png(params: b, time: 12, width: 640, height: 360)
            }
            let r0 = png(0)
            let r1 = png(1)
            let r2 = png(2)
            check("R0, R1, R2 render", r0 != nil && r1 != nil && r2 != nil)
            check("R1 differs from R0", r0 != r1)
            check("R2 differs from R0", r0 != r2)
            check(
                "R2 textures exist while R2 draws", r.intermediateBytes > 0,
                "\(r.intermediateBytes) bytes at 640 × 360")
            _ = png(0)
            check("R2 textures are freed after leaving R2", r.intermediateBytes == 0)
        } else {
            check("renderer available", false)
        }
        print(failures == 0 ? "ALL CHECKS PASSED" : "\(failures) CHECK(S) FAILED")
    }
}
