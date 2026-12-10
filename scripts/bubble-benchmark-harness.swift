// Measurement blocks of scripts/benchmark-bubbles.py. The script copies the source tree, adds
// this file as the only test of that copy and builds it in Release with testability; it is
// not part of the app or of the repository's test suite. Synthetic scenes only.
import AppKit
import Metal
import SwiftUI
import XCTest
import simd

@testable import Wupsy

@MainActor final class BubbleBenchmarkHarness: XCTestCase {
    private var env: [String: String] { ProcessInfo.processInfo.environment }

    private func block(_ name: String) throws -> (scenes: URL, out: URL) {
        guard env["BB_BLOCK"] == name, let scenes = env["BB_SCENES"], let out = env["BB_OUT"]
        else { throw XCTSkip("not this block") }
        return (URL(fileURLWithPath: scenes), URL(fileURLWithPath: out))
    }

    private func write(_ value: Any, _ url: URL) throws {
        try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
            .write(to: url, options: .atomic)
    }

    private func item(_ root: URL, _ name: String) -> Wallpaper {
        let folder = root.appendingPathComponent("Wallpapers/WSS/\(name)")
        return Wallpaper(
            title: name, path: folder.appendingPathComponent("scene.wss.json").path,
            root: folder.path, kind: .scene,
            managed: .init(directory: "WSS/\(name)", entry: "scene.wss.json"),
            sceneSource: .nativeWSS)
    }

    private func resources(_ root: URL, _ name: String) async throws -> WSSStaticResources {
        try await ScenePlayback.prepare(for: item(root, name)).resources
    }

    private func footprint() -> Double {
        Double(PerformanceMemory.processFootprintBytes() ?? 0) / 1_048_576
    }

    private let device = MTLCreateSystemDefaultDevice()!
    private func metal() -> Double { Double(device.currentAllocatedSize) / 1_048_576 }

    /// Graphics regions of this process as `vmmap -summary` counts them.
    private func regions() -> [String: Any] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/vmmap")
        p.arguments = ["-summary", String(ProcessInfo.processInfo.processIdentifier)]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return ["count": -1] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        var result: [String: Any] = [:]
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n")
        where line.hasPrefix("IOAccelerator") || line.hasPrefix("IOSurface")
            || line.hasPrefix("MALLOC_") || line.hasPrefix("TOTAL ")
        {
            let parts = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard let first = parts.firstIndex(where: { $0.first?.isNumber == true }),
                parts.count - first >= 8
            else { continue }
            let name = parts[..<first].joined(separator: " ")
            // virtual, resident, dirty, swapped, volatile, nonvol, empty, region count
            result[name] = [
                "virtual": parts[first], "dirty": parts[first + 2],
                "count": Int(parts[first + 7]) ?? -1,
            ]
        }
        let graphics = (result["IOAccelerator (graphics)"] as? [String: Any])?["count"] as? Int
        result["count"] = graphics ?? 0
        return result
    }

    private func memory() -> [String: Any] {
        ["footprintMiB": footprint(), "metalMiB": metal(), "regions": regions()]
    }

    private func target(_ width: Int, _ height: Int) throws -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        d.storageMode = .private
        d.usage = [.renderTarget, .shaderRead]
        return try XCTUnwrap(device.makeTexture(descriptor: d))
    }

    private struct Frames {
        var gpu: [Double] = []
        var cpu: [Double] = []
    }

    /// Renders offscreen at 30 FPS, one frame in flight, as the productive renderer encodes.
    private func render(
        _ resources: WSSStaticResources, into target: MTLTexture,
        context: WSSStormLightingRenderContext, from start: Double, seconds: Double
    ) throws -> Frames {
        var frames = Frames()
        let count = Int(seconds * 30)
        var next = ProcessInfo.processInfo.systemUptime
        let color = resources.scene.background
        for frame in 0..<count {
            try autoreleasepool {
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = target
                pass.colorAttachments[0].loadAction = .clear
                pass.colorAttachments[0].storeAction = .store
                pass.colorAttachments[0].clearColor = MTLClearColorMake(
                    Double(color.x), Double(color.y), Double(color.z), 1)
                let command = try XCTUnwrap(resources.queue.makeCommandBuffer())
                let began = CFAbsoluteTimeGetCurrent()
                try resources.encode(
                    command: command, descriptor: pass,
                    size: CGSize(width: target.width, height: target.height),
                    time: start + Double(frame) / 30, lightingContext: context)
                frames.cpu.append((CFAbsoluteTimeGetCurrent() - began) * 1000)
                command.commit()
                command.waitUntilCompleted()
                XCTAssertEqual(command.status, .completed)
                frames.gpu.append(max(0, command.gpuEndTime - command.gpuStartTime) * 1000)
            }
            next += 1.0 / 30
            let wait = next - ProcessInfo.processInfo.systemUptime
            if wait > 0 { Thread.sleep(forTimeInterval: wait) }
        }
        return frames
    }

    private func mean(_ v: [Double]) -> Double { v.reduce(0, +) / Double(max(1, v.count)) }
    private func p95(_ v: [Double]) -> Double {
        v.isEmpty ? 0 : v.sorted()[Int(Double(v.count - 1) * 0.95)]
    }

    /// Bubbles, droplets and covered quad area from the product's model, plus its CPU time.
    private func load(_ resources: WSSStaticResources, from start: Double, seconds: Double)
        -> [String: Any]
    {
        let scene = resources.scene
        let size = SIMD2(Double(scene.width), Double(scene.height))
        var bubbles: [Double] = []
        var droplets: [Double] = []
        var area: [Double] = []
        var model: [Double] = []
        var layers = 0
        var scenePasses = 0
        for step in 0..<Int(seconds * 30) {
            let time = start + Double(step) / 30
            var b = 0
            var d = 0
            var a = 0.0
            let began = CFAbsoluteTimeGetCurrent()
            var n = 0
            var r = 0
            for case .bubbles(let layer) in scene.layers where layer.isAnimated {
                let frame = WSSBubblesModel.frame(
                    layer.bubbles, canvas: size, time: time,
                    mask: layer.mask.flatMap { resources.bubbleMasks[$0.asset] })
                b += frame.bubbles.count
                d += frame.droplets.count
                a += frame.quadArea
                n += 1
                if layer.bubbles.refractsScene { r += 1 }
            }
            model.append((CFAbsoluteTimeGetCurrent() - began) * 1000)
            layers = max(layers, n)
            scenePasses = max(scenePasses, r)
            bubbles.append(Double(b))
            droplets.append(Double(d))
            area.append(a / (size.x * size.y) * 100)
        }
        return [
            "bubbleLayers": layers, "sceneRefractingLayers": scenePasses,
            "bubblesMean": mean(bubbles), "bubblesMax": bubbles.max() ?? 0,
            "dropletsMean": mean(droplets), "quadAreaPercent": mean(area),
            "modelMs": mean(model),
        ]
    }

    // MARK: One scene per process

    func testScene() async throws {
        let (root, out) = try block("scene")
        let name = try XCTUnwrap(env["BB_SCENE"])
        let width = Int(env["BB_W"] ?? "") ?? 2560
        let height = Int(env["BB_H"] ?? "") ?? 1440
        let seconds = Double(env["BB_SECONDS"] ?? "") ?? 10
        let target = try target(width, height)
        let before = memory()
        let began = CFAbsoluteTimeGetCurrent()
        let resources = try await resources(root, name)
        let prepare = (CFAbsoluteTimeGetCurrent() - began) * 1000
        let context = WSSStormLightingRenderContext(device: device)
        _ = try render(resources, into: target, context: context, from: 20, seconds: 2)
        let cpu = Benchmark.cpuSeconds()
        let wall = ProcessInfo.processInfo.systemUptime
        let frames = try render(
            resources, into: target, context: context, from: 22, seconds: seconds)
        let percent =
            (Benchmark.cpuSeconds() - cpu) / (ProcessInfo.processInfo.systemUptime - wall) * 100
        var result: [String: Any] = [
            "scene": name, "width": width, "height": height, "seconds": seconds,
            "prepareMs": prepare, "gpuMs": mean(frames.gpu), "gpuP95Ms": p95(frames.gpu),
            "encodeMs": mean(frames.cpu), "encodeP95Ms": p95(frames.cpu),
            "cpuPercent": percent, "before": before, "after": memory(),
            "sceneTextureMiB": Double(resources.textureBytes) / 1_048_576,
            "intermediateMiB": Double(context.textureBytes) / 1_048_576,
            "bubbleBufferKiB": Double(resources.bubbles?.bufferBytes ?? 0) / 1024,
            "dropletBufferKiB": Double(resources.bubbles?.dropletBufferBytes ?? 0) / 1024,
            "pipelines": (resources.bubbles?.builtPipelines ?? []).sorted(),
            "maskTables": resources.bubbleMasks.count,
            "maskTableKiB": Double(resources.bubbleMasks.values.reduce(0) { $0 + $1.tableBytes })
                / 1024,
        ]
        result.merge(load(resources, from: 22, seconds: seconds)) { _, new in new }
        try write(result, out)
    }

    // MARK: Resource lifetime in one process, offscreen

    /// Switches through the scenes like wallpaper changes: new resources for each step, one
    /// render context that stays, as a player keeps its context.
    func testLifecycle() async throws {
        let (root, out) = try block("lifecycle")
        let names = try XCTUnwrap(env["BB_NAMES"]).split(separator: ",").map(String.init)
        let cycles = Int(env["BB_CYCLES"] ?? "") ?? 8
        let target = try target(2560, 1440)
        let context = WSSStormLightingRenderContext(device: device)
        var rows: [[String: Any]] = []
        func record(_ cycle: Int, _ name: String, _ extra: [String: Any] = [:]) {
            var row = memory()
            row["cycle"] = cycle
            row["step"] = name
            row["intermediateMiB"] = Double(context.textureBytes) / 1_048_576
            row.merge(extra) { _, new in new }
            rows.append(row)
        }
        record(0, "start")
        for cycle in 1...cycles {
            for name in names {
                var extra: [String: Any] = [:]
                do {
                    let r = try await resources(root, name)
                    _ = try render(r, into: target, context: context, from: 20, seconds: 1)
                    extra = [
                        "bubbleBufferKiB": Double(r.bubbles?.bufferBytes ?? 0) / 1024,
                        "maskTables": r.bubbleMasks.count,
                    ]
                }
                record(cycle, name, extra)
            }
            try write(rows, out)
        }
        context.discardResources()
        try await Task.sleep(for: .seconds(8))
        record(cycles + 1, "released, 8 s idle")
        try write(rows, out)
    }

    /// The sequence of the B3 probe, with and without an autorelease pool around each frame
    /// and with and without its still pictures, to find what its footprint growth was.
    func testProbeReplay() async throws {
        let (root, out) = try block("replay")
        let names = try XCTUnwrap(env["BB_NAMES"]).split(separator: ",").map(String.init)
        let pooled = env["BB_POOL"] == "1"
        let stills = env["BB_STILLS"] == "1"
        var rows: [[String: Any]] = []
        var row = memory()
        row["step"] = "start"
        rows.append(row)
        let target = try target(2560, 1440)
        for name in names {
            let r = try await resources(root, name)
            for frame in 0..<90 {
                func draw() throws {
                    let pass = MTLRenderPassDescriptor()
                    pass.colorAttachments[0].texture = target
                    pass.colorAttachments[0].loadAction = .clear
                    pass.colorAttachments[0].storeAction = .store
                    let command = try XCTUnwrap(r.queue.makeCommandBuffer())
                    try r.encode(
                        command: command, descriptor: pass, size: CGSize(width: 2560, height: 1440),
                        time: 2 + Double(frame) / 30)
                    command.commit()
                    command.waitUntilCompleted()
                }
                if pooled { try autoreleasepool { try draw() } } else { try draw() }
            }
            if stills {
                let d = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: .bgra8Unorm, width: 2560, height: 1440, mipmapped: false)
                d.storageMode = .shared
                d.usage = [.renderTarget]
                let shot = try XCTUnwrap(device.makeTexture(descriptor: d))
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = shot
                pass.colorAttachments[0].loadAction = .clear
                pass.colorAttachments[0].storeAction = .store
                let command = try XCTUnwrap(r.queue.makeCommandBuffer())
                try r.encode(
                    command: command, descriptor: pass, size: CGSize(width: 2560, height: 1440),
                    time: 5)
                command.commit()
                command.waitUntilCompleted()
                var bytes = [UInt8](repeating: 0, count: 2560 * 1440 * 4)
                shot.getBytes(
                    &bytes, bytesPerRow: 2560 * 4, from: MTLRegionMake2D(0, 0, 2560, 1440),
                    mipmapLevel: 0)
                let rep = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: 2560, pixelsHigh: 1440, bitsPerSample: 8,
                    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                    bytesPerRow: 2560 * 4, bitsPerPixel: 32)!
                bytes.withUnsafeBytes {
                    rep.bitmapData!.update(
                        from: $0.bindMemory(to: UInt8.self).baseAddress!, count: bytes.count)
                }
                _ = rep.representation(using: .png, properties: [:])
            }
            var row = memory()
            row["step"] = name
            rows.append(row)
        }
        try write(rows, out)
    }

    // MARK: Painted mask as birth source

    func testMask() async throws {
        let (root, out) = try block("mask")
        var result: [String: Any] = [:]
        for name in ["mask-region", "mask-one", "mask-three-same", "mask-three-different"] {
            let started = CFAbsoluteTimeGetCurrent()
            let r = try await resources(root, name)
            var entry: [String: Any] = [
                "firstPrepareMs": (CFAbsoluteTimeGetCurrent() - started) * 1000,
                "tables": r.bubbleMasks.count,
                "tableBytes": r.bubbleMasks.values.reduce(0) { $0 + $1.tableBytes },
                "textureBytes": r.textureBytes,
            ]
            entry.merge(load(r, from: 22, seconds: 20)) { _, new in new }
            result[name] = entry
        }
        // The evaluation table alone, for the two largest mask sizes.
        for (w, h) in [(512, 288), (512, 512)] {
            var pixels = Data(count: w * h)
            for i in 0..<(w * h) where (i / 37) % 3 == 0 { pixels[i] = UInt8(i % 255) }
            let bitmap = try WSSMaskBitmap(
                width: w, height: h, uvScale: SIMD2(1, 1), pixels: pixels)
            var times: [Double] = []
            var bytes = 0
            for _ in 0..<50 {
                let began = CFAbsoluteTimeGetCurrent()
                let table = try WSSBubblesMaskDistribution(bitmap)
                times.append((CFAbsoluteTimeGetCurrent() - began) * 1000)
                bytes = table.tableBytes
            }
            result["table \(w)x\(h)"] = [
                "buildMsMean": mean(times), "buildMsP95": p95(times), "bytes": bytes,
            ]
        }
        // Reading and decoding the mask picture plus the table, as after a changed mask.
        let loaded = try await WSSEditorProjectLoader().load(item(root, "mask-one"))
        let document = WSSEditorDocument(project: loaded, save: { _ in throw CancellationError() })
        let preparation = WSSStaticCanvasPreparation()
        var times: [Double] = []
        for _ in 0..<10 {
            let began = CFAbsoluteTimeGetCurrent()
            _ = try await preparation.prepare(
                document.canvasModel, handle: loaded.handle,
                catalog: document.state.resourceCatalog,
                sessionAssets: document.state.sessionAssets)
            times.append((CFAbsoluteTimeGetCurrent() - began) * 1000)
        }
        result["canvasFullPrepareMs"] = ["mean": mean(times), "p95": p95(times)]
        try write(result, out)
    }

    // MARK: Editor with its static canvas and Live Preview, in a visible window

    private func settle(_ seconds: Double) async throws {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            while let event = NSApp.nextEvent(
                matching: .any, until: nil, inMode: .default, dequeue: true)
            {
                NSApp.sendEvent(event)
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// CPU of the process over an idle stretch, without the event polling of `settle`.
    private func idle(_ seconds: Double) async throws -> [String: Any] {
        let cpu = Benchmark.cpuSeconds()
        let wall = ProcessInfo.processInfo.systemUptime
        try await Task.sleep(for: .seconds(seconds))
        var result = memory()
        result["cpuPercent"] =
            (Benchmark.cpuSeconds() - cpu) / (ProcessInfo.processInfo.systemUptime - wall) * 100
        return result
    }

    func testEditor() async throws {
        let (root, out) = try block("editor")
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        NSApp.finishLaunching()
        var rows: [[String: Any]] = []
        func add(_ step: String, _ value: [String: Any]) throws {
            var row = value
            row["step"] = step
            rows.append(row)
            try write(rows, out)
        }
        try add("before the editor", try await idle(3))

        func open(_ name: String, playing: Bool) async throws -> (WSSEditorDocument, NSWindow) {
            let project = try await WSSEditorProjectLoader().load(item(root, name))
            let document = WSSEditorDocument(
                project: project, save: { _ in throw CancellationError() })
            document.playing = playing
            let host = NSHostingView(rootView: WSSEditorView(document: document))
            let window = NSWindow(
                contentRect: CGRect(x: 100, y: 100, width: 1400, height: 900),
                styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = .floating
            window.title = "Wupsy bubble measurement"
            window.contentView = host
            window.orderFrontRegardless()
            try await settle(3)
            return (document, window)
        }
        func close(_ document: WSSEditorDocument, _ window: NSWindow) async throws {
            await document.closeAndDrainForMaintenance()
            window.contentView = nil
            window.close()
            try await settle(2)
        }

        for name in ["editor-reference", "editor-plain", "editor-bubbles"] {
            let (document, window) = try await open(name, playing: false)
            try await settle(2)
            try add("\(name): paused preview, static canvas", try await idle(8))
            document.playing = true
            try await settle(3)
            try add("\(name): running preview", try await idle(8))
            document.playing = false
            try await settle(2)
            try add("\(name): paused again", try await idle(8))
            try await close(document, window)
            try add("\(name): closed", try await idle(3))
        }

        let (document, window) = try await open("editor-bubbles", playing: false)
        let layers = document.state.workingModel.layers
        var ids: [WSSLayerID] = []
        for entry in document.identity.layers where document.bubblesLayer(entry.id) != nil {
            ids.append(entry.id)
        }
        try add("bubble layers: \(ids.count) of \(layers.count)", memory())
        // Layers of the fixture: 0 soap with scene refraction, 1 mask source, 2 line source.
        func changes(_ label: String, _ count: Int, _ edit: (Int) throws -> Void) async throws {
            let cpu = Benchmark.cpuSeconds()
            let wall = ProcessInfo.processInfo.systemUptime
            for index in 0..<count {
                try edit(index)
                try await settle(0.15)
            }
            let spent = Benchmark.cpuSeconds() - cpu
            var value = memory()
            value["changes"] = count
            value["cpuSecondsIncludingPolling"] = spent
            value["wallSeconds"] = ProcessInfo.processInfo.systemUptime - wall
            try add(label, value)
            try await settle(1)
            try add(label + ", idle after", try await idle(5))
        }
        document.select(.layer(ids[0]))
        try await changes("40 region changes", 40) { i in
            try document.changeBubbles(ids[0], name: "region") {
                $0.source = .region
                $0.regionX = Double(100 + i * 10)
            }
        }
        document.select(.layer(ids[2]))
        try await changes("40 line changes", 40) { i in
            try document.changeBubbles(ids[2], name: "line") {
                $0.source = .line
                $0.sourceX = Double(400 + i * 10)
            }
        }
        try await changes("40 point changes", 40) { i in
            try document.changeBubbles(ids[2], name: "point") {
                $0.source = .point
                $0.sourceY = Double(200 + i * 10)
            }
        }
        document.select(.layer(ids[1]))
        try await changes("10 changes between mask and scene source", 10) { i in
            try document.changeBubbles(ids[1], name: "source") {
                $0.source = i % 2 == 0 ? .scene : .mask
            }
        }
        try await changes("20 changes of refraction", 20) { i in
            try document.changeBubbles(ids[0], name: "refraction") {
                $0.refraction = i % 2 == 0 ? .none : .scene
            }
        }
        for (index, id) in ids.enumerated() {
            try document.setVisibility(false, layer: id)
            try await settle(1.5)
            try add("hidden bubble layers: \(index + 1)", memory())
        }
        for id in ids { try document.setVisibility(true, layer: id) }
        try await settle(1.5)
        for (index, id) in ids.enumerated() {
            document.select(.layer(id))
            try document.deleteLayer(id)
            try await settle(1.5)
            try add("deleted bubble layers: \(index + 1)", memory())
        }
        try await close(document, window)
        try add("closed", try await idle(3))

        for cycle in 1...10 {
            let (document, window) = try await open("editor-bubbles", playing: cycle % 2 == 0)
            try await close(document, window)
            try add("open and close \(cycle)", memory())
        }
        try add("after 10 s idle", try await idle(10))
    }

    // MARK: "Start without bubbles" in the editor's preview preparation, without a window

    func testRestart() async throws {
        let (root, out) = try block("restart")
        let project = try await WSSEditorProjectLoader().load(item(root, "editor-bubbles"))
        let document = WSSEditorDocument(project: project, save: { _ in throw CancellationError() })
        let id = try XCTUnwrap(
            document.identity.layers.first { document.bubblesLayer($0.id) != nil }?.id)
        document.select(.layer(id))
        try await Task.sleep(for: .seconds(2))
        let first = document.previewResources
        func restart() -> ObjectIdentifier? {
            for case .bubbles(let layer) in document.previewResources.scene.layers {
                return layer.restart.map(ObjectIdentifier.init)
            }
            return nil
        }
        func change(_ edit: @escaping (inout WSSBubblesConfiguration) -> Void) async throws {
            let revision = document.previewRevision
            try document.changeBubbles(id, name: "measurement", change: edit)
            for _ in 0..<100 where document.previewRevision == revision {
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertNotEqual(document.previewRevision, revision)
        }
        var shared = 0
        var restarts: Set<ObjectIdentifier> = []
        let before = metal()
        for index in 0..<20 {
            try await change { $0.emptyStart = index % 2 == 0 }
            if document.previewResources.sharesPreparedResources(with: first) { shared += 1 }
            if let value = restart() { restarts.insert(value) }
        }
        try await change { $0.emptyStart = true }
        let active = restart()
        var kept = 0
        for index in 0..<20 {
            try await change { $0.opacity = 0.5 + Double(index) / 100 }
            if restart() == active, active != nil { kept += 1 }
        }
        try write(
            [
                "toggles": 20, "togglesReusingResources": shared,
                "distinctRestartMarks": restarts.count, "unrelatedChanges": 20,
                "unrelatedChangesKeepingTheRestart": kept, "metalMiBBefore": before,
                "metalMiBAfter": metal(),
            ] as [String: Any], out)
        await document.closeAndDrainForMaintenance()
    }

    // MARK: Desktop renderer: start, switch, pause and a longer run

    private func windowSample(_ renderer: Renderer, _ seconds: Double) async throws -> [String: Any]
    {
        let player = renderer.scene as? WSSStaticPlayer
        _ = player?.performanceSnapshot()
        let cpu = Benchmark.cpuSeconds()
        let wall = ProcessInfo.processInfo.systemUptime
        try await settle(seconds)
        let duration = ProcessInfo.processInfo.systemUptime - wall
        let window = player?.performanceSnapshot()?.frameWindow
        var value = memory()
        value["seconds"] = duration
        value["cpuPercentIncludingPolling"] = (Benchmark.cpuSeconds() - cpu) / duration * 100
        value["submissions"] = window?.submissions as Any? ?? NSNull()
        value["gpuCompletionsPerSecond"] = window?.gpuCompletionsPerSecond as Any? ?? NSNull()
        value["presentedFPS"] = window?.presentedFPS as Any? ?? NSNull()
        value["sceneTime"] = player?.elapsed as Any? ?? NSNull()
        value["intermediateMiB"] =
            player.map { Double($0.diagnostics.intermediateTextureBytes) / 1_048_576 } as Any?
            ?? NSNull()
        return value
    }

    func testDesktop() async throws {
        let (root, out) = try block("desktop")
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        NSApp.finishLaunching()
        let screen = try XCTUnwrap(NSScreen.main)
        let minutes = Double(env["BB_MINUTES"] ?? "") ?? 8
        var rows: [[String: Any]] = []
        func add(_ step: String, _ value: [String: Any]) throws {
            var row = value
            row["step"] = step
            rows.append(row)
            try write(rows, out)
        }
        func start(_ name: String) async throws -> Renderer {
            let wallpaper = item(root, name)
            let prepared = try await ScenePlayback.prepare(for: wallpaper)
            let renderer = Renderer(
                wallpaper: wallpaper, screen: screen, scenePlayback: prepared,
                onError: { XCTFail($0) })
            renderer.window.orderFront(nil)
            renderer.measuresPerformance = true
            return renderer
        }
        try add("process start", memory())

        // Empty start against distributed start: births from the beginning of the scene.
        for name in ["start-distributed", "start-empty"] {
            let renderer = try await start(name)
            let resources = (renderer.scene as? WSSStaticPlayer)
            for index in 0..<6 {
                var value = try await windowSample(renderer, index == 0 ? 1 : 4)
                if let time = resources?.elapsed {
                    let r = try await self.resources(root, name)
                    var visible = 0
                    for case .bubbles(let layer) in r.scene.layers {
                        visible +=
                            WSSBubblesModel.frame(
                                layer.bubbles,
                                canvas: SIMD2(Double(r.scene.width), Double(r.scene.height)),
                                time: time
                            ).bubbles.count
                    }
                    value["modelBubblesAtSceneTime"] = visible
                }
                try add("\(name) window \(index)", value)
            }
            renderer.setPaused(true, retainingScene: true)
            try await settle(1)
            try add("\(name) paused", try await windowSample(renderer, 4))
            renderer.setPaused(false)
            try await settle(1)
            try add("\(name) resumed", try await windowSample(renderer, 4))
            renderer.stop()
            try await settle(2)
            try add("\(name) stopped", memory())
        }

        // Switching between wallpapers with and without bubbles.
        for cycle in 1...6 {
            for name in ["ref", "refraction-scene-two", "burst-droplets", "refraction-none"] {
                let renderer = try await start(name)
                try await settle(2.5)
                var value = try await windowSample(renderer, 1)
                value["cycle"] = cycle
                try add("switch \(cycle) \(name)", value)
                renderer.stop()
                try await settle(0.5)
            }
        }
        try add("after switching, stopped", try await idle(5))

        // Longer run with refraction, droplets and a painted mask, then pauses.
        let renderer = try await start("long-run")
        defer { renderer.stop() }
        try await settle(5)
        for index in 0..<Int(minutes * 2) {
            try add("long \(index)", try await windowSample(renderer, 30))
        }
        for cycle in 1...3 {
            renderer.setPaused(true, retainingScene: true)
            try await settle(1)
            try add("pause \(cycle)", try await windowSample(renderer, 10))
            renderer.setPaused(false)
            try await settle(1)
            try add("resume \(cycle)", try await windowSample(renderer, 10))
        }
        renderer.stop()
        try await settle(3)
        try add("stopped", try await idle(8))
    }
}
