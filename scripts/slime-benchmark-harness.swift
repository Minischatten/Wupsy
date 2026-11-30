// Measurement blocks of scripts/benchmark-slime.py that the app's own
// --benchmark mode cannot cover. The script copies the source tree, adds this
// file to the tests of that copy and builds it in Release with testability; it
// is not part of the app or of the repository's test suite.
import AppKit
import Metal
import XCTest
import simd

@testable import Wupsy

@MainActor final class SlimeBenchmarkHarness: XCTestCase {
    private var env: [String: String] { ProcessInfo.processInfo.environment }

    private func block(_ name: String) throws -> (scenes: URL, out: URL, names: [String]) {
        guard env["SLIME_BLOCK"] == name, let scenes = env["SLIME_SCENES"],
            let out = env["SLIME_OUT"], let names = env["SLIME_NAMES"]
        else { throw XCTSkip("not this block") }
        return (
            URL(fileURLWithPath: scenes), URL(fileURLWithPath: out),
            names.split(separator: ",").map(String.init)
        )
    }

    private func item(_ root: URL, _ name: String) -> Wallpaper {
        let folder = root.appendingPathComponent(name)
        return Wallpaper(
            title: name, path: folder.appendingPathComponent("scene.wss.json").path,
            root: folder.path, kind: .scene, sceneSource: .nativeWSS)
    }

    private func write(_ value: Any, _ url: URL) throws {
        try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
            .write(to: url, options: .atomic)
    }

    private func footprintMiB() -> Double {
        Double(PerformanceMemory.processFootprintBytes() ?? 0) / 1_048_576
    }

    // MARK: Derived load, from the product's frame functions, without drawing

    private struct Series {
        var values: [String: [Double]] = [:]
        mutating func add(_ sample: [String: Double]) {
            for (key, value) in sample { values[key, default: []].append(value) }
        }
        var summary: [String: [String: Double]] {
            values.mapValues {
                ["mean": $0.reduce(0, +) / Double($0.count), "max": $0.max() ?? 0]
            }
        }
    }

    /// Mirrors WSSSlimePrototypeRenderer.encode without Metal commands.
    private func filament(
        _ layer: WSSSlimeLayer, time: Double, canvas: SIMD2<Float>,
        into sample: inout [String: Double]
    ) throws {
        let configuration = layer.configuration
        let placement = try layer.nativeTransform()
        let drawing = WSSSlimePrototype.Placement(placement, direction: configuration.direction)
        let anchor = WSSSlimePrototype.anchor
        func draw(_ original: WSSSlimePrototype.Frame, detached: Bool) {
            var frame = original
            var detached = detached
            if configuration.spawnsInRectangle {
                detached = frame.padVisibility <= 0
                if detached, frame.visibility <= 0 { return }
            }
            if !detached, !configuration.showsAnchor, configuration.mode == .hangingThread {
                frame = WSSSlimePrototype.withoutAnchor(frame)
            }
            let center = placement.center + frame.origin
            let drop = frame.drop
            let own = SIMD4(
                drop.x - drop.z - 2, drop.y - drop.w - 2, drop.x + drop.z + 2, drop.y + drop.w + 2)
            let list =
                detached
                ? [own] : WSSSlimePrototypeRenderer.drawBounds(frame: frame, drawing: drawing)
            func scene(_ p: SIMD2<Float>) -> SIMD2<Float> {
                let local = p - anchor
                return center + drawing.axisX * local.x + drawing.axisY * local.y
            }
            for b in list {
                sample["filamentDraws", default: 0] += 1
                let p = scene(SIMD2(b.x, b.y))
                let q = scene(SIMD2(b.z, b.w))
                let low = simd_max(simd_min(p, q), SIMD2<Float>.zero)
                let high = simd_min(simd_max(p, q), canvas)
                sample["filamentQuadKiloPixels", default: 0] +=
                    Double(max(0, high.x - low.x)) * Double(max(0, high.y - low.y)) / 1000
            }
            if frame.visibility > 0 {
                sample["visibleDrops", default: 0] += 1
                if detached { sample["detachedDrops", default: 0] += 1 }
            }
            if !detached, frame.padVisibility > 0, configuration.showsAnchor {
                sample["anchors", default: 0] += 1
            }
            if !detached, let tip = frame.stem.last,
                simd_distance(SIMD2(tip.x, tip.y), anchor) > 8
            {
                sample["filaments", default: 0] += 1
            }
        }
        for formation in 0..<configuration.activeFormations {
            let own = configuration.formation(formation)
            if own.timing == .fixedInterval {
                let frames = WSSSlimePrototype.fixedFrames(
                    at: time, configuration: own, drawing: drawing)
                for drop in frames.previousDrops { draw(drop, detached: true) }
                draw(frames.source, detached: false)
            } else if own.mode == .hangingThread {
                draw(
                    WSSSlimePrototype.hangingThreadFrame(
                        at: time, configuration: own, drawing: drawing), detached: false)
            } else {
                draw(
                    WSSSlimePrototype.directDropFrame(
                        at: time, configuration: own, drawing: drawing), detached: false)
            }
        }
    }

    private func load(_ resources: WSSStaticResources, time: Double) throws -> [String: Double] {
        let scene = resources.scene
        let canvas = SIMD2(Float(scene.width), Float(scene.height))
        var sample: [String: Double] = [:]
        for key in [
            "filamentDraws", "filamentQuadKiloPixels", "visibleDrops", "detachedDrops",
            "anchors", "filaments", "flowSegments", "flowPieces", "flowDraws", "puddleDraws",
            "relevantDropEvents", "takenDrops", "puddleDrawnDrops", "sinkingDrops", "waves",
            "splashDroplets",
        ] {
            sample[key] = 0
        }
        let taking = resources.puddleInteraction?.frame(at: time)
        if let interaction = resources.puddleInteraction {
            sample["relevantDropEvents"] = Double(
                interaction.sources.drops(from: max(0, time - 2.5), to: time).count)
        }
        for (index, node) in scene.layers.enumerated() {
            switch node {
            case .slime(let layer) where layer.visible && layer.configuration.opacity > 0:
                if layer.flows {
                    let frames = try layer.flowFrames(
                        at: time, canvasHeight: canvas.y, takes: taking?.takes[index] ?? [:])
                    let shown = frames.filter { $0.visibility > 0 && !$0.capsules.isEmpty }
                    sample["flowSegments", default: 0] += Double(shown.count)
                    sample["flowPieces", default: 0] += Double(
                        shown.reduce(0) { $0 + $1.capsules.count })
                    if !shown.isEmpty {
                        sample["flowDraws", default: 0] += layer.depth?.enabled == true ? 2 : 1
                    }
                } else {
                    try filament(layer, time: time, canvas: canvas, into: &sample)
                }
            case .slimePuddle(let layer) where layer.visible:
                let drops = taking?.drops[index] ?? []
                let waves = taking?.waves[index] ?? []
                sample["puddleDrawnDrops", default: 0] += Double(drops.count)
                sample["waves", default: 0] += Double(waves.count)
                sample["sinkingDrops", default: 0] += Double(taking?.sinking[index] ?? 0)
                var droplets = 0
                if layer.configuration.splashes, layer.configuration.impactReactions {
                    for wave in WSSSlimeSplash.impacts(waves) {
                        droplets += try WSSSlimeSplash.droplets(wave, puddle: layer).count
                    }
                }
                sample["splashDroplets", default: 0] += Double(droplets)
                sample["puddleDraws", default: 0] +=
                    1 + (drops.isEmpty ? 0 : 1) + (droplets > 0 ? 1 : 0)
            default: break
            }
        }
        for takes in (taking?.takes ?? [:]).values {
            sample["takenDrops", default: 0] += Double(takes.count)
        }
        return sample
    }

    func testAnalysis() async throws {
        let (root, out, names) = try block("analysis")
        var result: [String: Any] = [:]
        for name in names {
            print("analysis \(name)")
            let resources = try await ScenePlayback.prepare(for: item(root, name)).resources
            var series = Series()
            // 60 s of scene time in 30 Hz steps, after the start.
            for step in 0..<1800 {
                series.add(try load(resources, time: 20 + Double(step) / 30))
            }
            var falling = 0
            var segments = 0
            var slimeLayers = 0
            var puddles = 0
            for node in resources.scene.layers {
                if case .slime(let layer) = node {
                    slimeLayers += 1
                    falling += try layer.fallingCapacity(transform: layer.nativeTransform())
                    segments += try layer.flowCapacity()
                }
                if case .slimePuddle = node { puddles += 1 }
            }
            // The CPU part of the puddle interaction alone, per frame.
            var interactionMicroseconds: [Double] = []
            if let interaction = resources.puddleInteraction {
                for round in 0..<5 {
                    let start = DispatchTime.now().uptimeNanoseconds
                    var sink = 0
                    for step in 0..<300 {
                        sink &+= interaction.frame(at: 30 + Double(step + round) / 30).takes.count
                    }
                    XCTAssertGreaterThanOrEqual(sink, 0)
                    interactionMicroseconds.append(
                        Double(DispatchTime.now().uptimeNanoseconds - start) / 300_000)
                }
                interactionMicroseconds.sort()
            }
            result[name] = [
                "perFrame": series.summary,
                "reserved": [
                    "slimeLayers": slimeLayers, "fallingDrops": falling, "flowSegments": segments,
                    "puddles": puddles,
                ],
                "puddleInteractionMicrosecondsPerFrame":
                    interactionMicroseconds.isEmpty ? NSNull() : interactionMicroseconds[2] as Any,
                "textureMiB": Double(resources.textureBytes) / 1_048_576,
            ]
        }
        try write(result, out)
    }

    // MARK: Preparation of painted puddle shapes, once per change

    private func milliseconds(_ body: () throws -> Void) rethrows -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        try body()
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }

    /// The highest footprint while `body` runs, sampled each millisecond.
    private func peakFootprint(_ body: () throws -> Void) rethrows -> Double {
        let lock = NSLock()
        nonisolated(unsafe) var peak = 0.0
        nonisolated(unsafe) var running = true
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInteractive).async {
            while true {
                let value = Double(PerformanceMemory.processFootprintBytes() ?? 0) / 1_048_576
                lock.lock()
                peak = max(peak, value)
                let more = running
                lock.unlock()
                if !more { break }
                usleep(1000)
            }
            done.signal()
        }
        try body()
        lock.lock()
        running = false
        lock.unlock()
        done.wait()
        return peak
    }

    func testPreparation() throws {
        let (_, out, _) = try block("prep")
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        // Stored mask side lengths and the puddle they are shown on.
        let cases: [(String, Int, Int, SIMD2<Float>)] = [
            ("small-560x200", 560, 200, SIMD2(560, 200)),
            ("medium-1024x512", 1024, 512, SIMD2(1024, 512)),
            ("large-2048x1024", 2048, 1024, SIMD2(2048, 1024)),
            ("limit-2048x2048", 2048, 2048, SIMD2(4096, 4096)),
        ]
        var result: [String: Any] = [:]
        var seed: UInt32 = 1000
        for (name, width, height, size) in cases {
            let outline = try WSSSlimePuddleOutline.mask(
                size: SIMD2(Float(width), Float(height)), seed: 3, irregularity: 0.2,
                maximumSide: 2048)
            XCTAssertEqual(outline.width, width)
            var key = WSSSlimePuddleSurfaceKey(
                size: size, irregularity: 0, seed: 0, doming: 0, rimWidth: 22, undulation: 1)
            key.mask = "assets/measure.png"
            var times: [Double] = []
            var held: WSSSlimePuddlePrepared?
            var before = 0.0
            var peak = 0.0
            for _ in 0..<5 {
                seed += 1
                key.seed = seed  // A new key, so nothing is reused.
                held = nil
                before = footprintMiB()
                var value = 0.0
                peak = try peakFootprint {
                    value = try milliseconds {
                        held = try WSSSlimePuddlePrepared.make(
                            key, painted: outline, device: device)
                    }
                }
                times.append(value)
            }
            let kept = footprintMiB()
            var hit: [Double] = []
            for _ in 0..<5 {
                hit.append(
                    try milliseconds {
                        _ = try WSSSlimePuddlePrepared.make(key, painted: outline, device: device)
                    })
            }
            var encode: [Double] = []
            for _ in 0..<5 { encode.append(try milliseconds { _ = try outline.encoded() }) }
            // One long stroke of a 200 px brush, as committed at pointer release.
            let resolved = WSSResolvedMaskTarget(
                target: WSSMaskTarget(sessionID: UUID(), layerID: WSSLayerID(), slot: .puddle),
                path: "assets/measure.png", fingerprint: WSSContentFingerprint(Data()),
                definition: nil)
            let texel = SIMD2(Double(size.x) / Double(width), Double(size.y) / Double(height))
            let stroke = try milliseconds {
                var transaction = try WSSMaskStrokeTransaction(
                    resolved: resolved, revision: 0, bitmap: outline,
                    settings: .init(
                        diameter: 200, opacity: 1, mode: .erase, hard: true, texelSize: texel),
                    start: SIMD2(Double(width) * 0.1, Double(height) * 0.5))
                try transaction.append(SIMD2(Double(width) * 0.9, Double(height) * 0.5))
                _ = try transaction.finish()
            }
            times.sort()
            hit.sort()
            encode.sort()
            result[name] = [
                "preparationMilliseconds": times[2], "preparationMinimum": times[0],
                "cacheHitMilliseconds": hit[2], "pngEncodeMilliseconds": encode[2],
                "strokeMilliseconds": stroke,
                "footprintBeforeMiB": before, "footprintPeakMiB": peak,
                "footprintKeptMiB": kept,
                "preparedTexture": [held?.texture.width ?? 0, held?.texture.height ?? 0],
                "preparedTextureMiB": Double(held?.textureBytes ?? 0) / 1_048_576,
                "retainedDistanceMiB": Double((held?.distance.count ?? 0) * 4) / 1_048_576,
            ]
        }
        try write(result, out)
    }

    // MARK: Editor live preview surface, isolated

    private var launched = false

    // Only for a sample with submissions but no confirmed presentation, after
    // the measured interval. The test process runs no AppKit event loop, so the
    // pending events are processed first; otherwise the occlusion state is stale.
    private func windowState(_ window: NSWindow?) -> Any {
        guard let window else { return "unknown" }
        let app = NSApplication.shared
        if !launched {
            launched = true
            app.finishLaunching()
        }
        let deadline = Date().addingTimeInterval(0.2)
        while let event = app.nextEvent(
            matching: .any, until: deadline, inMode: .default, dequeue: true)
        {
            app.sendEvent(event)
        }
        // Not visible may mean covered or a state macOS never updated. Read after
        // the interval, so it does not show the state during the whole interval.
        return [
            "isVisible": window.isVisible, "isMiniaturized": window.isMiniaturized,
            "occlusionStateVisible": window.occlusionState.contains(.visible),
            "level": window.level.rawValue,
        ] as [String: Any]
    }

    private func sample(
        _ seconds: Double, player: @MainActor () -> WSSStaticPlayer?
    ) async throws -> [String: Any] {
        let start = player()?.performanceSnapshot()
        let begin = ProcessInfo.processInfo.systemUptime
        let cpu = Benchmark.cpuSeconds()
        var memory: [Double] = []
        while ProcessInfo.processInfo.systemUptime - begin < seconds {
            memory.append(footprintMiB())
            try await Task.sleep(for: .seconds(1))
        }
        let duration = ProcessInfo.processInfo.systemUptime - begin
        let snapshot = player()?.performanceSnapshot()
        var result = Benchmark.sceneMeasurement(
            start: start?.completions, end: snapshot?.completions, seconds: duration)
        let frames = snapshot?.frameWindow
        result["seconds"] = duration
        result["cpuPercentOfOneCore"] = (Benchmark.cpuSeconds() - cpu) / duration * 100
        result["meanFootprintMiB"] = memory.reduce(0, +) / Double(max(1, memory.count))
        result["metalMiB"] = Double(player()?.metalAllocation()?.bytes ?? 0) / 1_048_576
        result["cpuEncodeMs"] = frames?.averageCPUMilliseconds as Any? ?? NSNull()
        result["submissions"] = frames?.submissions as Any? ?? NSNull()
        result["gpuCompletionsPerSecond"] = frames?.gpuCompletionsPerSecond as Any? ?? NSNull()
        result["presentedFPS"] = frames?.presentedFPS as Any? ?? NSNull()
        result["confirmedPresentations"] = frames?.confirmedPresentations as Any? ?? NSNull()
        result["drawableWidth"] = snapshot?.submittedDrawableSize?.width as Any? ?? NSNull()
        result["drawableHeight"] = snapshot?.submittedDrawableSize?.height as Any? ?? NSNull()
        if let frames, frames.submissions > 0, frames.confirmedPresentations == 0 {
            result["windowStateWithoutPresentation"] = windowState(player()?.view.window)
        }
        return result
    }

    private func app() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
    }

    func testEditorPreview() async throws {
        let (root, out, names) = try block("editor")
        app()
        var result: [String: Any] = [:]
        for name in names {
            let resources = try await ScenePlayback.prepare(for: item(root, name)).resources
            let surface = WSSPreviewSurface(
                resources: resources, editorPlayback: true, onError: { XCTFail($0) })
            surface.measuresPerformance = true
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 640, height: 360), styleMask: [.titled],
                backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = .floating
            window.title = "Wupsy Slime measurement"
            surface.frame = NSRect(x: 0, y: 0, width: 640, height: 360)
            window.contentView = surface
            window.center()
            window.orderFrontRegardless()
            try await Task.sleep(for: .seconds(4))
            var value = try await sample(20) { surface.player }
            surface.setPlaying(false)
            try await Task.sleep(for: .milliseconds(500))
            value["paused"] = try await sample(5) { surface.player }
            surface.setPlaying(true)
            try await Task.sleep(for: .seconds(1))
            value["resumed"] = try await sample(5) { surface.player }
            result[name] = value
            surface.player?.stop()
            window.close()
            window.contentView = nil
        }
        try write(result, out)
    }

    // MARK: Pause, resume and a continuous stretch with the desktop renderer

    func testStability() async throws {
        let (root, out, names) = try block("stability")
        app()
        let minutes = Double(env["SLIME_MINUTES"] ?? "3") ?? 3
        let screen = try XCTUnwrap(NSScreen.main)
        let wallpaper = item(root, try XCTUnwrap(names.first))
        let prepared = try await ScenePlayback.prepare(for: wallpaper)
        let renderer = Renderer(
            wallpaper: wallpaper, screen: screen, scenePlayback: prepared,
            onError: { XCTFail($0) })
        renderer.window.orderFront(nil)
        defer { renderer.stop() }
        renderer.measuresPerformance = true
        let player = { renderer.scene as? WSSStaticPlayer }
        var rows: [[String: Any]] = []
        let partial = out.appendingPathExtension("rows")
        func record(_ phase: String, _ seconds: Double) async throws {
            var row = try await sample(seconds, player: player)
            row["phase"] = phase
            row["sceneTime"] = player()?.elapsed ?? -1
            rows.append(row)
            try write(rows, partial)
        }
        try await Task.sleep(for: .seconds(5))
        for _ in 0..<Int(minutes * 6) { try await record("playing", 10) }
        for cycle in 1...3 {
            renderer.setPaused(true, retainingScene: true)
            try await Task.sleep(for: .milliseconds(500))
            try await record("paused-\(cycle)", cycle == 1 ? 20 : 8)
            renderer.setPaused(false)
            try await Task.sleep(for: .milliseconds(500))
            try await record("resumed-\(cycle)", 10)
        }
        try write(rows, out)
        try? FileManager.default.removeItem(at: partial)
    }
}
