// B2e measurement mode of the bubble prototype, not part of the product.
// Renders offscreen at a fixed output size, paced at a fixed frame rate, and prints one line of
// numbers per run. Nothing is presented: GPU completions are counted, presentations are not.
import AppKit
import Darwin
import Foundation
import MachO
import Metal
import simd

enum Measure {
    static func cpuSeconds() -> Double {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        func s(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }
        return s(u.ru_utime) + s(u.ru_stime)
    }

    static func footprintMiB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return r == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }

    /// Region count and dirty size of the "IOAccelerator (graphics)" row of `vmmap -summary`.
    static func graphicsRegions() -> (regions: Int, row: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/vmmap")
        p.arguments = ["-summary", String(getpid())]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        guard (try? p.run()) != nil else { return (-1, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self)
        for line in text.split(separator: "\n") where line.hasPrefix("IOAccelerator (graphics)") {
            let cols = line.split(separator: " ", omittingEmptySubsequences: true)
            if let last = cols.last, let n = Int(last) {
                return (n, cols.dropFirst(2).prefix(4).joined(separator: " "))
            }
        }
        return (0, "")
    }

    static func configure(_ p: inout Params) {
        if let m = argument("--material") { p.applyMaterial(m.uppercased()) }
        if let f = argument("--film").flatMap(Int.init) { p.film = f }
        if let r = argument("--refract").flatMap(Int.init) { p.refractMode = r }
        if let n = argument("--slots").flatMap(Int.init) { p.slots = n }
        if let e = argument("--end").flatMap(Int.init) { p.endMode = e }
        if let v = argument("--popshare").flatMap(Double.init) { p.popShare = v }
        if let v = argument("--popd").flatMap(Double.init) { p.popDuration = v }
        if let v = argument("--droplets").flatMap(Double.init) { p.dropletCount = v }
        if let v = argument("--life").flatMap(Double.init) { p.life = v }
        if let s = argument("--size")?.split(separator: ",").compactMap({ Double($0) }),
            s.count == 2
        {
            p.sizeMin = s[0]
            p.sizeMax = s[1]
        }
        if let v = argument("--strength").flatMap(Double.init) { p.refractStrength = v }
    }

    /// Runs `seconds` of frames at `fps`; returns per-run numbers.
    struct Sample {
        var frames = 0
        var wall = 0.0
        var cpu = 0.0
        var modelSeconds = 0.0
        var encodeSeconds = 0.0
        var bubbles = 0.0
        var droplets = 0.0
        var quadPixels = 0.0
        var popping = 0.0
        var maxBubbles = 0
        var passes = 0
        var draws = 0
        var gpu: [Double] = []
    }

    static func run(
        _ r: BubbleRenderer, _ target: MTLTexture, _ p: Params, from t0: Double, seconds: Double,
        fps: Int, forced: [BubbleKey: Double] = [:]
    ) -> (Sample, Double) {
        r.resetGPUSamples()
        var s = Sample()
        let frameDur = 1.0 / Double(fps)
        let scale = Double(target.width) / Params.canvas.x
        let start = CACurrentMediaTime()
        let cpu0 = cpuSeconds()
        var n = 0
        while CACurrentMediaTime() - start < seconds {
            let due = start + Double(n) * frameDur
            while CACurrentMediaTime() < due { usleep(300) }
            let t = t0 + Double(n) * frameDur
            let a = CACurrentMediaTime()
            let frame = BubbleModel.frame(p, time: t, forced: forced)
            let b = CACurrentMediaTime()
            let e = r.drawOffscreen(target: target, params: p, frame: frame, time: t)
            s.modelSeconds += b - a
            s.encodeSeconds += e.encodeSeconds
            s.bubbles += Double(frame.bubbles.count)
            s.droplets += Double(frame.droplets.count)
            s.quadPixels += frame.quadArea * scale * scale
            s.popping += Double(frame.popping.filter { $0 }.count)
            s.maxBubbles = max(s.maxBubbles, frame.bubbles.count)
            s.passes = r.passCount
            s.draws = r.drawCount
            n += 1
        }
        s.frames = n
        s.wall = CACurrentMediaTime() - start
        s.cpu = cpuSeconds() - cpu0
        r.queue.makeCommandBuffer().map {
            $0.commit()
            $0.waitUntilCompleted()
        }
        usleep(50_000)
        s.gpu = r.gpuSnapshot()
        return (s, t0 + Double(n) * frameDur)
    }

    static func target(_ r: BubbleRenderer, _ w: Int, _ h: Int) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        return r.device.makeTexture(descriptor: d)!
    }

    static func percentile(_ v: [Double], _ q: Double) -> Double {
        guard !v.isEmpty else { return 0 }
        let s = v.sorted()
        return s[min(s.count - 1, Int(Double(s.count) * q))]
    }

    static func line(
        _ name: String, _ r: BubbleRenderer, _ s: Sample, _ w: Int, _ h: Int,
        regions: (Int, String)?
    ) -> String {
        let n = Double(max(1, s.frames))
        let px = Double(w * h)
        let gpuMean = s.gpu.isEmpty ? 0 : s.gpu.reduce(0, +) / Double(s.gpu.count) * 1000
        var out = String(
            format:
                "RESULT %@ | fps %.2f | cpu%% %.2f | model %.3f ms | encode %.3f ms | gpu %.3f ms p95 %.3f max %.3f (n %d/%d) | bubbles %.1f max %d | popping %.1f | droplets %.1f | quad %.2f Mpx = %.1f %% | passes %d draws %d | footprint %.1f MiB | metal %.1f MiB | r2tex %.2f MiB | instbuf %.0f KiB",
            name, Double(s.frames) / s.wall, s.cpu / s.wall * 100, s.modelSeconds / n * 1000,
            s.encodeSeconds / n * 1000, gpuMean, percentile(s.gpu, 0.95) * 1000,
            (s.gpu.max() ?? 0) * 1000, s.gpu.count, s.frames, s.bubbles / n, s.maxBubbles,
            s.popping / n, s.droplets / n, s.quadPixels / n / 1e6, s.quadPixels / n / px * 100,
            s.passes, s.draws, footprintMiB(), Double(r.device.currentAllocatedSize) / 1_048_576,
            Double(r.intermediateBytes) / 1_048_576, Double(r.instanceBufferBytes) / 1024)
        if let regions { out += " | gfx regions \(regions.0) (\(regions.1))" }
        return out
    }

    /// One scenario per process: `--measure NAME [options]`.
    static func scenario() {
        var p = Params()
        configure(&p)
        let w = Int(argument("--width") ?? "2560") ?? 2560
        let h = Int(argument("--height") ?? "1440") ?? 1440
        let fps = Int(argument("--fps") ?? "30") ?? 30
        let warm = Double(argument("--warm") ?? "3") ?? 3
        let seconds = Double(argument("--seconds") ?? "12") ?? 12
        let bg = argument("--bg").flatMap(Int.init).flatMap(BackgroundKind.init) ?? .layers
        let r = try! BubbleRenderer(background: bg)
        let t = target(r, w, h)
        let name = argument("--measure") ?? "run"
        var (_, time) = run(r, t, p, from: 0, seconds: warm, fps: fps)
        // vmmap takes a moment; take it between warm-up and the sample, then measure.
        let regions = graphicsRegions()
        (_, time) = run(r, t, p, from: time, seconds: 1, fps: fps)
        let (s, _) = run(r, t, p, from: time, seconds: seconds, fps: fps)
        print(line(name, r, s, w, h, regions: regions))
        fflush(stdout)
    }

    /// Lifetime of resources: one process, several steps with snapshots in between.
    static func lifecycle() {
        var p = Params()
        p.applyMaterial("C")
        p.slots = 40
        let w = 2560
        let h = 1440
        let fps = 30
        let r = try! BubbleRenderer(background: .layers)
        let t = target(r, w, h)
        var time = 0.0
        func step(_ label: String, _ q: Params, seconds: Double = 3, startAt: Double? = nil) {
            if let startAt { time = startAt }
            let (s, next) = run(r, t, q, from: time, seconds: seconds, fps: fps)
            time = next
            let reg = graphicsRegions()
            print(line(label, r, s, w, h, regions: reg))
            fflush(stdout)
        }
        var q = p
        step("01 start R0", q)
        q.refractMode = 1
        step("02 R1", q)
        q.refractMode = 2
        step("03 R2", q)
        step("04 R2 again", q)
        q.refractMode = 0
        step("05 back to R0", q)
        for i in 0..<6 {
            q.refractMode = i % 2 == 0 ? 2 : 0
            step("06.\(i) toggle R\(q.refractMode)", q, seconds: 1.5)
        }
        // Pause: the frame stays, nothing is encoded; the process only holds its resources.
        q.refractMode = 2
        step("07 R2 before pause", q, seconds: 2)
        let reg0 = graphicsRegions()
        let cpu0 = cpuSeconds()
        let wall0 = CACurrentMediaTime()
        sleep(5)
        print(
            String(
                format:
                    "RESULT 08 paused 5 s | cpu%% %.2f | footprint %.1f MiB | metal %.1f MiB | gfx regions %d (before %d)",
                (cpuSeconds() - cpu0) / (CACurrentMediaTime() - wall0) * 100, footprintMiB(),
                Double(r.device.currentAllocatedSize) / 1_048_576, graphicsRegions().0, reg0.0))
        step("09 resumed R2", q, seconds: 2)
        q.refractMode = 0
        q.slots = 0
        step("10 effect off (no bubbles), R0", q, seconds: 2)
        for i in 0..<6 {
            q.slots = i % 2 == 0 ? 40 : 0
            q.refractMode = i % 4 < 2 ? 2 : 0
            step("11.\(i) on/off slots=\(q.slots) R\(q.refractMode)", q, seconds: 1.5)
        }
        q.slots = 40
        q.refractMode = 0
        for m in ["A", "B", "C"] {
            q.applyMaterial(m)
            step("12 material \(m)", q, seconds: 2)
        }
        // Long scene time: one day and ten days (time is reduced per slot in Double).
        q.applyMaterial("C")
        step("13 scene time 1 day", q, seconds: 2, startAt: 86_400)
        step("14 scene time 10 days", q, seconds: 2, startAt: 864_000)
        step("15 back to time 0", q, seconds: 2, startAt: 0)
    }
}
