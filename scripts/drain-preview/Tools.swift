// G2 prototype (mask-based slime drain), not part of the product.
// Command line modes: still images, field checks, short measurements.
import AppKit
import Foundation
import MachO
import simd

enum Bench {
    static func cpuSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func s(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }
        return s(usage.ru_utime) + s(usage.ru_stime)
    }
    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
    static func peakResidentMB() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_maxrss) / 1_048_576
    }
}

enum CommandLineTools {
    static func runIfRequested() {
        let a = CommandLine.arguments
        if let dir = argument("--stills") {
            stills(directory: dir)
            exit(0)
        }
        if a.contains("--check") {
            Checks.run()
            exit(0)
        }
        if a.contains("--measure-prep") {
            Measure.preparation()
            exit(0)
        }
        if let dirs = argument("--diff-dirs"), let other = argument("--against") {
            ImageDiff.compare(directory: dirs, against: other)
            exit(0)
        }
        if a.contains("--measure-reuse") {
            Measure.reuse(
                scenes: argument("--scenes")?.split(separator: ",").compactMap { Int($0) }
                    ?? [1, 8, 12])
            exit(0)
        }
        if a.contains("--compact-accuracy") {
            Measure.compactAccuracy(
                scenes: argument("--scenes")?.split(separator: ",").compactMap { Int($0) }
                    ?? [1, 8, 13, 12],
                tap: Int(argument("--tap") ?? "1") ?? 1)
            exit(0)
        }
        if a.contains("--compare-solver") {
            Measure.solverComparison(
                scenes: argument("--scenes")?.split(separator: ",").compactMap { Int($0) }
                    ?? [1, 5, 8, 12, 13, 0])
            exit(0)
        }
        if a.contains("--measure-stages") {
            Measure.stages(
                scenes: argument("--scenes")?.split(separator: ",").compactMap { Int($0) }
                    ?? [1, 8, 12, 13, 0])
            exit(0)
        }
        if a.contains("--measure-opening") {
            Measure.smallestOpening()
            exit(0)
        }
        if let scene = argument("--prep-one").flatMap(Int.init) {
            Measure.prepareOnce(scene: scene)
            exit(0)
        }
    }

    /// `--stills DIR [--scenes 1,2] [--variants ABCD] [--views material,distance,direction]
    /// [--travel 0,30] [--field geodesic|poisson] [--size 1280x800]`
    static func stills(directory: String) {
        try? FileManager.default.createDirectory(
            atPath: directory, withIntermediateDirectories: true)
        let sceneIDs =
            argument("--scenes")?.split(separator: ",").compactMap { Int($0) }
            ?? Array(1...Scenes.all.count)
        let variants = (argument("--variants") ?? "ABCD").uppercased().compactMap {
            ["A", "B", "C", "D"].firstIndex(of: String($0)).flatMap(Variant.init(rawValue:))
        }
        let views = (argument("--views") ?? "material").split(separator: ",").compactMap {
            v -> ShowMode? in
            switch v {
            case "material": return .material
            case "distance": return .distance
            case "direction": return .direction
            default: return nil
            }
        }
        let travels = argument("--travel")?.split(separator: ",").compactMap { Float($0) } ?? [0]
        let kind: FieldKind = argument("--field") == "poisson" ? .poisson : .geodesic
        let size = (argument("--size") ?? "1280x800").split(separator: "x").compactMap { Int($0) }
        let noRefraction = argument("--refraction") == "off"
        let drainOn = argument("--drain") != "off"
        for id in sceneIDs {
            let scene = Scenes.all[id - 1]
            let renderer = try! DrainRenderer(scene: scene)
            var parameters = FieldParameters()
            parameters.drain = drainOn
            let mode = DataMode.allCases.first { $0.short == argument("--layout") } ?? .original
            let pipeline = FieldPipeline()
            if mode == .original {
                let field = DrainField(
                    slime: scene.slimeMask(), drain: scene.drainMask(), local: scene.size,
                    kind: kind, parameters: parameters)
                renderer.install(field, scene: scene)
            }
            for variant in variants {
                for view in views {
                    if mode != .original {
                        let needsFlow = variant != .staticSink || view != .material
                        let request = FieldRequest(
                            scene: scene, kind: kind, drain: drainOn,
                            smoothing: parameters.smoothing,
                            sink: Float(argument("--sink").flatMap(Float.init) ?? 100) / 100,
                            layout: needsFlow ? mode.layout : .none,
                            aid: !scene.floor && drainOn)
                        let result = pipeline.run(request)!
                        renderer.install(baked: result.baked, scene: scene)
                    }
                    for travel in travels {
                        var settings = RenderSettings()
                        settings.variant = variant
                        settings.kind = kind
                        settings.show = view
                        settings.refraction = !noRefraction
                        settings.drainActive = drainOn
                        settings.sink = Float(argument("--sink").flatMap(Float.init) ?? 100) / 100
                        settings.upperGrates = argument("--grates") != "off"
                        if let o = argument("--opacity").flatMap(Float.init) {
                            settings.upperOpacity = o / 100
                        }
                        let name = String(
                            format: "scene%02d-%@-%@-%@-t%.0f.png", id, variant.letter,
                            kind == .geodesic ? "geo" : "poi", "\(view)", travel)
                        if let data = renderer.png(
                            settings: settings, travel: travel, width: size[0], height: size[1])
                        {
                            try? data.write(to: URL(fileURLWithPath: directory + "/" + name))
                            print("wrote", name)
                        }
                    }
                }
            }
        }
    }
}

/// Pixel differences between two directories of equally named PNG stills.
enum ImageDiff {
    static func pixels(_ path: String) -> (Int, Int, [UInt8])? {
        guard let image = NSImage(contentsOfFile: path),
            let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return nil }
        let w = cg.width
        let h = cg.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard
            let context = CGContext(
                data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return (w, h, bytes)
    }

    static func compare(directory: String, against other: String) {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? [])
            .filter { $0.hasSuffix(".png") }.sorted()
        print("| Still | mean | p99.9 | max | pixels > 8 | pixels > 24 |")
        print("|---|---:|---:|---:|---:|---:|")
        for name in names {
            guard let a = pixels(directory + "/" + name), let b = pixels(other + "/" + name),
                a.0 == b.0, a.1 == b.1
            else {
                print("| \(name) | missing |")
                continue
            }
            var histogram = [Int](repeating: 0, count: 256)
            var sum = 0
            var over8 = 0
            var over24 = 0
            let n = a.0 * a.1
            for i in 0..<n {
                var d = 0
                for c in 0..<3 { d = max(d, abs(Int(a.2[i * 4 + c]) - Int(b.2[i * 4 + c]))) }
                histogram[d] += 1
                sum += d
                if d > 8 { over8 += 1 }
                if d > 24 { over24 += 1 }
            }
            var acc = 0
            var p999 = 0
            for d in 0..<256 {
                acc += histogram[d]
                if Double(acc) >= 0.999 * Double(n) {
                    p999 = d
                    break
                }
            }
            let maxDiff = (0..<256).last { histogram[$0] > 0 } ?? 0
            print(
                String(
                    format: "| %@ | %.3f | %d | %d | %.3f %% | %.3f %% |", name,
                    Double(sum) / Double(n), p999, maxDiff, 100 * Double(over8) / Double(n),
                    100 * Double(over24) / Double(n)))
        }
    }
}
