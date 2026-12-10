import AppKit
import Metal
import XCTest

@testable import Wupsy

/// Productive Metal check of the bubble layer on the physical Mac, run on demand:
/// `WUPSY_BUBBLES_PROBE=<output folder> swift test --filter WSSBubblesMetalProbeTests`.
/// Writes a table of graphics regions, footprint and timings per variant and stills.
final class WSSBubblesMetalProbeTests: XCTestCase {
    private struct Row {
        var name: String
        var regions: Int
        var footprintMiB: Double
        var gpuMs: Double
        var cpuMs: Double
        var bubbles: Int
        var bufferKiB: Int
    }

    private static func vmmapRegions() -> Int {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/vmmap")
        p.arguments = ["-summary", String(ProcessInfo.processInfo.processIdentifier)]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        try? p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n")
        where line.hasPrefix("IOAccelerator (graphics)") {
            // Columns: name, virtual, resident, dirty, swapped, volatile, nonvol, empty, region count.
            return Int(line.split(separator: " ", omittingEmptySubsequences: true).last ?? "") ?? -1
        }
        return 0
    }
    private static func footprintMiB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return Double(info.phys_footprint) / 1_048_576
    }

    func testProbe() throws {
        guard let out = ProcessInfo.processInfo.environment["WUPSY_BUBBLES_PROBE"] else {
            throw XCTSkip("on demand only")
        }
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let device = try WSSStaticTests().device()
        let w = 2560
        let h = 1440
        var pixels = Data(count: 1024 * 576 * 4)
        pixels.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) in
            for y in 0..<576 {
                for x in 0..<1024 {
                    let r = hypot(Double(x) - 512, Double(y) - 288)
                    let o = (y * 1024 + x) * 4
                    raw[o] = UInt8(60 + 140 * (0.5 + 0.5 * sin(r / 14)))
                    raw[o + 1] = UInt8(80 + 100 * (0.5 + 0.5 * sin(Double(x + y) / 11)))
                    raw[o + 2] = UInt8(120 + 100 * Double(y) / 576)
                    raw[o + 3] = 255
                }
            }
        }
        let assets = WSSStaticTests.Assets(values: [
            .init(value: "bg"): WSSImageAsset(width: 1024, height: 576, payload: .rgba8(pixels))
        ])
        let base = WSSSceneLayer.image(
            .init(
                asset: .init(value: "bg"),
                transform: .init(center: [1280, 720], size: [2560, 1440])))
        func bubbleLayer(_ edit: (inout WSSBubblesConfiguration) -> Void) -> WSSSceneLayer {
            var c = WSSBubblesConfiguration()
            c.apply(.soap)
            c.slots = 120
            c.sizeMin = 30
            c.sizeMax = 120
            c.life = 10
            edit(&c)
            return .bubbles(.init(bubbles: c))
        }
        let variants: [(String, [WSSSceneLayer])] = [
            ("reference", [base]),
            ("R0 soap F2", [base, bubbleLayer { _ in }]),
            (
                "R1 image",
                [
                    base,
                    bubbleLayer {
                        $0.refraction = .image
                        $0.refractionImage = "bg"
                        $0.refractionStrength = 0.3
                    },
                ]
            ),
            (
                "R2 scene",
                [
                    base,
                    bubbleLayer {
                        $0.refraction = .scene
                        $0.refractionStrength = 0.3
                    },
                ]
            ),
            (
                "R2 two layers",
                [
                    base,
                    bubbleLayer {
                        $0.refraction = .scene
                        $0.seed = 5
                    },
                    bubbleLayer {
                        $0.refraction = .scene
                        $0.seed = 6
                    },
                ]
            ),
            (
                "burst droplets",
                [
                    base,
                    bubbleLayer {
                        $0.end = .tearDroplets
                        $0.life = 4
                    },
                ]
            ),
            ("back to R0", [base, bubbleLayer { _ in }]),
            ("reference again", [base]),
        ]
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.storageMode = .private
        d.usage = [.renderTarget, .shaderRead]
        let target = try XCTUnwrap(device.makeTexture(descriptor: d))
        var rows: [Row] = []
        for (index, (name, layers)) in variants.enumerated() {
            let resources = try WSSStaticResources(
                scene: WSSScene(
                    width: w, height: h, background: SIMD3(repeating: 0.05), layers: layers),
                assets: assets, device: device)
            var gpu = 0.0
            var cpu = 0.0
            var count = 0
            var active = 0
            let frames = 90
            for frame in 0..<frames {
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = target
                pass.colorAttachments[0].loadAction = .clear
                pass.colorAttachments[0].storeAction = .store
                let cmd = try XCTUnwrap(queue.makeCommandBuffer())
                let t0 = CFAbsoluteTimeGetCurrent()
                try resources.encode(
                    command: cmd, descriptor: pass, size: CGSize(width: w, height: h),
                    time: 2 + Double(frame) / 30 * 1.0)
                cpu += (CFAbsoluteTimeGetCurrent() - t0) * 1000
                cmd.commit()
                cmd.waitUntilCompleted()
                XCTAssertEqual(cmd.status, .completed)
                gpu += max(0, cmd.gpuEndTime - cmd.gpuStartTime) * 1000
                count += 1
            }
            for case .bubbles(let l) in layers {
                active +=
                    WSSBubblesModel.frame(l.bubbles, canvas: SIMD2(Double(w), Double(h)), time: 5)
                    .bubbles.count
            }
            rows.append(
                Row(
                    name: name, regions: Self.vmmapRegions(), footprintMiB: Self.footprintMiB(),
                    gpuMs: gpu / Double(count), cpuMs: cpu / Double(count), bubbles: active,
                    bufferKiB: (resources.bubbles?.bufferBytes ?? 0) / 1024))
            if index == 0 || name.hasPrefix("R2 scene") || name.hasPrefix("burst")
                || name.hasPrefix("R1")
            {
                // A still for the eye.
                let shot = try XCTUnwrap(
                    device.makeTexture(
                        descriptor: {
                            let s = MTLTextureDescriptor.texture2DDescriptor(
                                pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
                            s.storageMode = .shared
                            s.usage = [.renderTarget]
                            return s
                        }()))
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = shot
                pass.colorAttachments[0].loadAction = .clear
                pass.colorAttachments[0].storeAction = .store
                let cmd = try XCTUnwrap(queue.makeCommandBuffer())
                try resources.encode(
                    command: cmd, descriptor: pass, size: CGSize(width: w, height: h), time: 5)
                cmd.commit()
                cmd.waitUntilCompleted()
                var bytes = [UInt8](repeating: 0, count: w * h * 4)
                shot.getBytes(
                    &bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
                for i in stride(from: 0, to: bytes.count, by: 4) { bytes.swapAt(i, i + 2) }
                let rep = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                    bytesPerRow: w * 4, bitsPerPixel: 32)!
                bytes.withUnsafeBytes {
                    rep.bitmapData!.update(
                        from: $0.bindMemory(to: UInt8.self).baseAddress!, count: bytes.count)
                }
                try rep.representation(using: .png, properties: [:])!.write(
                    to: URL(
                        fileURLWithPath: out + "/still-"
                            + name.replacingOccurrences(of: " ", with: "_") + ".png"))
            }
        }
        var table =
            "variant | graphics regions | footprint MiB | GPU ms/frame | CPU encode ms/frame | bubbles@5s | bubble buffers KiB\n"
        for r in rows {
            table += String(
                format: "%@ | %d | %.1f | %.3f | %.3f | %d | %d\n", r.name, r.regions,
                r.footprintMiB, r.gpuMs, r.cpuMs, r.bubbles, r.bufferKiB)
        }
        try table.write(toFile: out + "/probe.txt", atomically: true, encoding: .utf8)
        print(table)
    }
}
