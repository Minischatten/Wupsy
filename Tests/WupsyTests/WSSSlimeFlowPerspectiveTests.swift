import AppKit
import Metal
import SwiftUI
import XCTest
import simd

@testable import Wupsy

/// Perspective of the surface flow.
@MainActor final class WSSSlimeFlowPerspectiveTests: XCTestCase {
    private typealias Flow = WSSSlimeFlow
    private typealias Configuration = WSSSlimeConfiguration
    private static let name = "WSS-Slime-Surface-Flow-Perspective-v1"

    private static var fixtureRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Test-Wallpaper/" + name)
    }

    private func fixture() throws -> WSSSceneDocumentV1 {
        try WSSSceneDocumentV1.load(
            entry: Self.fixtureRoot.appendingPathComponent("scene.wss.json"),
            root: Self.fixtureRoot)
    }

    private func perspective(_ start: Float, _ end: Float, enabled: Bool = true)
        -> WSSPathPerspective
    {
        var value = WSSPathPerspective()
        value.enabled = enabled
        value.start = start
        value.end = end
        return value
    }

    /// A straight path of 500 px from (100, 150) to (600, 150) in a 600 px high scene.
    private func layer(
        _ start: Float? = 100, _ end: Float = 30, reverse: Bool = false,
        length: Double = 500, change: (inout Configuration) -> Void = { _ in }
    ) -> WSSSlimeLayer {
        var layer = WSSSlimeLayer(transform: .init(center: [100, 100], size: [32, 32]))
        layer.configuration.mode = .surfaceFlow
        layer.configuration.flowSpeed = 100
        layer.configuration.segmentLength = 160
        change(&layer.configuration)
        layer.flowRegion = .init(x: 100, y: 400, width: Float(length), height: 100)
        var path = WSSMusicNotesPath.editorDefault
        path.anchors = [
            .init(position: [0, 0.5], incoming: [0, 0.5], outgoing: [1.0 / 3, 0.5]),
            .init(position: [1, 0.5], incoming: [2.0 / 3, 0.5], outgoing: [1, 0.5]),
        ]
        path.direction = reverse ? .reverse : .forward
        layer.path = path
        if let start { layer.perspective = perspective(start, end) }
        return layer
    }

    private func flow(_ layer: WSSSlimeLayer) throws -> Flow { try layer.flow(canvasHeight: 600) }

    private func largest(_ frame: Flow.Frame) -> Float {
        frame.capsules.map { max($0.a.z, $0.b.z) }.max() ?? 0
    }

    private func json(_ layer: WSSSlimeLayer) throws -> [String: Any] {
        let data = try JSONEncoder().encode(WSSSceneDocumentV1.Layer(content: .slime(layer)))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func decode(_ object: [String: Any]) throws -> WSSSlimeLayer {
        let node = try JSONDecoder().decode(
            WSSSceneDocumentV1.Layer.self,
            from: JSONSerialization.data(withJSONObject: object))
        guard case .slime(let layer) = node.content else {
            throw WSSDocumentError.invalid("not slime")
        }
        return layer
    }

    // MARK: Format

    func testOptionalStrictStorageInEveryMode() throws {
        let plain = layer(nil)
        var stored = try json(plain)
        XCTAssertNil(stored["perspective"])
        XCTAssertNil((stored["slime"] as? [String: Any])?["perspectiveAttenuation"])
        XCTAssertTrue(Configuration().perspectiveAttenuation)
        XCTAssertFalse(WSSPathPerspective().enabled)
        XCTAssertEqual([WSSPathPerspective().start, WSSPathPerspective().end], [100, 30])

        var value = layer(10, 200)
        value.configuration.perspectiveAttenuation = false
        for mode in Configuration.Mode.allCases {
            value.configuration.mode = mode
            XCTAssertEqual(try decode(try json(value)), value, mode.rawValue)
        }
        value.perspective?.enabled = false
        XCTAssertEqual(try decode(try json(value)), value)
        stored = try json(value)
        let object = try XCTUnwrap(stored["perspective"] as? [String: Any])
        // The shared object keeps the Music Notes form.
        XCTAssertEqual(Set(object.keys), ["enabled", "start", "end"])
        for broken: [String: Any] in [
            ["enabled": true, "start": 9, "end": 30],
            ["enabled": false, "start": 100, "end": 201],
            ["enabled": true, "start": 100],
            ["enabled": true, "start": 100, "end": 30, "attenuate": true],
        ] {
            var copy = stored
            copy["perspective"] = broken
            XCTAssertThrowsError(try decode(copy), "\(broken)")
        }
        var null = stored
        null["perspective"] = NSNull()
        XCTAssertThrowsError(try decode(null))
        var wrong = stored
        var slime = try XCTUnwrap(wrong["slime"] as? [String: Any])
        slime["perspectiveAttenuation"] = "no"
        wrong["slime"] = slime
        XCTAssertThrowsError(try decode(wrong))

        let model = try fixture()
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: model.encoded()), model)
        XCTAssertEqual(model.layers.count, 11)
        XCTAssertNoThrow(try model.scene().validate())
        for key in ["perspectiveAttenuation", "perspectiveAttenuationHelp", "perspectiveHelp"] {
            let full = "editor.slime." + key
            let german = Localization.string(key: full, language: "de")
            XCTAssertNotEqual(german, full)
            XCTAssertNotEqual(german, Localization.string(key: full, language: "en"))
        }
    }

    // MARK: Geometry and time

    func testDisabledAndNeutralPerspectiveAreExactlyTheOriginalFlow() throws {
        let plain = layer(nil)
        var disabled = layer(100, 30)
        disabled.perspective?.enabled = false
        let neutral = layer(100, 100) { $0.perspectiveAttenuation = false }
        for value in [disabled, neutral] {
            XCTAssertNil(try flow(value).course.warp)
            XCTAssertEqual(value.flowBlend, 0.3 * 24)
            for time in stride(from: 0.0, to: 12, by: 0.37) {
                XCTAssertEqual(
                    try value.flowFrames(at: time, canvasHeight: 600),
                    try plain.flowFrames(at: time, canvasHeight: 600))
            }
        }
        // 50 % at both ends is a uniform scale, not neutral.
        let half = try flow(layer(50, 50))
        XCTAssertEqual(half.course.length, 1000, accuracy: 0.01)
        XCTAssertEqual(
            largest(half.frame(at: 4)), largest(try flow(plain).frame(at: 4)) / 2,
            accuracy: 0.8)
        XCTAssertEqual(layer(50, 50).flowBlend, 0.15 * 24, accuracy: 1e-5)
    }

    func testClosedFormMatchesTheIntegralAndInverts() {
        for (a, b): (Float, Float) in [
            (100, 30), (30, 100), (100, 10), (100, 200), (50, 50), (50, 50.00001),
            (100, 100.00001), (200, 10), (10, 200),
        ] {
            let warp = Flow.Warp(perspective(a, b), pathLength: 500, reversed: false)
            let first = Double(a) / 100
            let last = Double(b) / 100
            var sum = 0.0
            let steps = 20_000
            for step in 0..<steps {
                let s = (Double(step) + 0.5) / Double(steps) * 500
                sum += 500 / Double(steps) / (first + (last - first) * s / 500)
                if step % 2000 == 1999 {
                    let edge = Double(step + 1) / Double(steps) * 500
                    XCTAssertEqual(
                        warp.material(atPath: edge), sum, accuracy: sum * 1e-5, "\(a) \(b)")
                    XCTAssertEqual(
                        warp.path(atMaterial: warp.material(atPath: edge)), edge,
                        accuracy: 1e-6)
                }
            }
            XCTAssertEqual(warp.length, sum, accuracy: sum * 1e-5, "\(a) \(b)")
            XCTAssertEqual(warp.factor(atMaterial: 0), Float(first), accuracy: 1e-5)
            XCTAssertEqual(warp.factor(atMaterial: warp.length), Float(last), accuracy: 1e-5)
        }
    }

    func testSizeAndSpeedChangeLocallyInBothDirections() throws {
        for reverse in [false, true] {
            let value = try flow(layer(100, 30, reverse: reverse))
            // The factors stay with the anchors.
            XCTAssertEqual(
                value.course.sample(at: 0).position.x, reverse ? 600 : 100, accuracy: 0.5)
            XCTAssertEqual(value.course.scale(at: 0), reverse ? 0.3 : 1, accuracy: 1e-5)
            XCTAssertEqual(
                value.course.scale(at: value.course.length), reverse ? 1 : 0.3, accuracy: 1e-5)
            var previous: Float?
            for step in 0..<Int((value.arrival - 3) * 30) {
                let width = largest(value.frame(at: 3 + Double(step) / 30))
                if let previous { XCTAssertLessThan(abs(width - previous), 0.4) }
                previous = width
            }
            for time in [1.2, value.arrival - 2] {
                let head = Float(100 * (time - Flow.emergence))
                let a = value.course.sample(at: head).position.x
                let b = value.course.sample(at: head + 50).position.x
                XCTAssertEqual(
                    abs(b - a), 50 * value.course.scale(at: head + 25), accuracy: 0.6, "\(time)")
            }
        }
    }

    func testBothMaterialVariantsAndLocalMergeShares() throws {
        let attenuated = try flow(layer(100, 30)).frame(at: 6)
        let kept = try flow(layer(100, 30) { $0.perspectiveAttenuation = false }).frame(at: 6)
        XCTAssertEqual(attenuated.capsules.map(\.a), kept.capsules.map(\.a))
        XCTAssertTrue(attenuated.capsules.allSatisfy { $0.fade.z == 1 })
        XCTAssertTrue(kept.capsules.allSatisfy { $0.fade.z > 1 && $0.fade.z < 3.4 })
        XCTAssertTrue(kept.capsules.allSatisfy { $0.fade.w > 0.29 && $0.fade.w <= 1 })
        XCTAssertEqual(layer(100, 200).flowBlend, 0.3 * 24 * 2, accuracy: 1e-5)
        XCTAssertNotEqual(try render([attenuated]), try render([kept]))
    }

    func testDropTakesTheSizeOfTheExitAnchorAndKeepsIt() throws {
        func dripping(_ start: Float, _ end: Float, reverse: Bool = false) throws -> Flow {
            try flow(
                layer(start, end, reverse: reverse) {
                    $0.flowEnd = .drip
                    $0.dropSize = 28
                    $0.distance = 120
                    $0.perspectiveAttenuation = false
                })
        }
        let plain = try dripping(100, 100)
        for (end, reverse): (Float, Bool) in [(30, false), (200, false), (30, true), (10, false)] {
            let value = try dripping(100, end, reverse: reverse)
            let exit: Float = reverse ? 1 : end / 100
            XCTAssertEqual(
                largest(value.frame(at: value.collected - 0.0005)),
                largest(value.frame(at: value.collected)), accuracy: 0.05 * exit + 0.02)
            XCTAssertEqual(value.release - value.collected, Flow.forming, accuracy: 1e-9)
            XCTAssertEqual(value.fallTime, plain.fallTime)
            for age in [0.5, 0.6] {
                let drop = value.frame(at: value.release + age)
                // No minimum size, and the same size while falling.
                XCTAssertEqual(largest(drop), 14 * exit * 0.94, accuracy: 14 * exit * 0.07)
                XCTAssertTrue(drop.capsules.allSatisfy { abs($0.fade.z - 1 / exit) < 1e-4 })
            }
            let position = value.course.sample(at: value.course.length).position
            let lowest = value.frame(at: value.release + 0.6).capsules.map { $0.a.y }.max()!
            XCTAssertEqual(
                lowest - position.y, 96 * 0.36 + min(14 * exit * 2.6, 120 * 0.35), accuracy: 6)
        }
    }

    // MARK: Timing and budgets

    func testRunningTimeMinimumIntervalAndBudgetsFollowThePerspective() throws {
        let plain = try flow(layer(nil))
        for (end, factor): (Float, Float) in [(10, 2.558), (30, 1.72), (50, 1.386), (200, 0.693)] {
            let value = try flow(layer(100, end))
            XCTAssertEqual(value.course.length / plain.course.length, factor, accuracy: 0.002)
            XCTAssertEqual(
                value.arrival - Flow.emergence, Double(value.course.length) / 100, accuracy: 1e-4)
            XCTAssertEqual(value.cycle, value.lifetime + Flow.pause)
        }
        var value = layer(100, 10) {
            $0.timing = .fixedInterval
            $0.dropInterval = 100
            $0.intervalVariation = 0.3
            $0.variationSeed = 11
            $0.sizeVariation = 0.4
        }
        let lifetime = try flow(value).budgetWindow
        let minimum = value.minimumFlowInterval(lifetime: lifetime)
        XCTAssertGreaterThan(
            minimum, value.minimumFlowInterval(lifetime: try flow(layer(nil)).budgetWindow))
        value.configuration.dropInterval = minimum
        XCTAssertEqual(try value.flowCapacity(), 8)
        for time in stride(from: 0.0, to: 120, by: 0.7) {
            let frames = try value.flowFrames(at: time, canvasHeight: 600)
            XCTAssertLessThanOrEqual(frames.count, 8)
            XCTAssertTrue(frames.allSatisfy { $0.capsules.count <= Flow.maximumCapsules })
            XCTAssertEqual(try value.flowFrames(at: time, canvasHeight: 600), frames)
        }
        value.configuration.dropInterval = minimum - 0.002
        XCTAssertThrowsError(try value.flowCapacity())
        // The same interval is valid again without the perspective.
        value.perspective?.enabled = false
        XCTAssertNoThrow(try value.flowCapacity())
        // Extra wait, offset and seed keep working with the longer events.
        let waiting = layer(100, 30) {
            $0.extraWait = 4
            $0.cycleOffset = 0.5
            $0.variationSeed = 3
        }
        var shown = 0
        for time in stride(from: 0.0, to: 90, by: 0.25) {
            let frames = try waiting.flowFrames(at: time, canvasHeight: 600)
            XCTAssertLessThanOrEqual(frames.count, 1)
            shown += frames.count
        }
        XCTAssertGreaterThan(shown, 100)
    }

    // MARK: Static Canvas and thumbnail

    func testExamplePosesOnTheCanvasOnly() throws {
        func canvasFrames(_ value: WSSSlimeLayer) throws -> [Flow.Frame] {
            var resting = value
            resting.configuration.flowSpeed = 0
            resting.showsExamplePoses = true
            return try resting.flowFrames(at: 0, canvasHeight: 600)
        }
        XCTAssertEqual(try canvasFrames(layer(nil)).count, 1)
        XCTAssertEqual(try canvasFrames(layer(100, 100)).count, 1)
        // Long and short paths: poses from start to end that keep apart.
        for (length, count): (Double, Int) in [(900, 3), (300, 3), (150, 2), (60, 1)] {
            let frames = try canvasFrames(layer(100, 100.5, length: length))
            XCTAssertEqual(frames.count, count, "\(length)")
            let spans = frames.map { frame in
                (
                    frame.capsules.map { min($0.a.x - $0.a.z, $0.b.x - $0.b.z) }.min()!,
                    frame.capsules.map { max($0.a.x + $0.a.z, $0.b.x + $0.b.z) }.max()!
                )
            }
            for (before, after) in zip(spans, spans.dropFirst()) {
                XCTAssertLessThan(before.1, after.0, "\(length)")
            }
        }
        let sizes = try canvasFrames(layer(100, 30, length: 900)).map(largest)
        XCTAssertEqual(sizes, sizes.sorted(by: >))
        XCTAssertLessThan(sizes[2], 0.6 * sizes[0])

        let model = try fixture()
        let canvas = try WSSStaticComposition.model(model).scene()
        let play = try model.scene()
        for (index, node) in canvas.layers.enumerated() {
            guard case .slime(let still) = node, case .slime(var live) = play.layers[index] else {
                return XCTFail()
            }
            XCTAssertEqual(
                try still.flowFrames(at: 0, canvasHeight: 720).count,
                still.perspective == nil ? 1 : 3, "\(index)")
            XCTAssertEqual(
                try still.flowFrames(at: 0, canvasHeight: 720),
                try still.flowFrames(at: 9, canvasHeight: 720))
            // The thumbnail and a resting playback keep one segment.
            live.configuration.flowSpeed = 0
            XCTAssertEqual(try live.flowFrames(at: 0, canvasHeight: 720).count, 1)
        }
    }

    // MARK: Editor

    private func withDocument(
        _ body: (WSSEditorDocument, WSSLayerID, WSSLoadedEditorProject) async throws -> Void
    ) async throws {
        let fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
        let loaded = try await fixtures.project("WSS-Slime-Surface-Flow-v1")
        let storage = fixtures.helper.root.appendingPathComponent("library.json")
        try JSONEncoder().encode([loaded.handle.wallpaper]).write(to: storage)
        let store = ManagedWallpaperStore(storage: storage)
        let document = WSSEditorDocument(
            project: loaded,
            save: { snapshot in
                let candidate = try await WSSManifestSaveValidator().prepare(
                    snapshot, handle: loaded.handle)
                return try await store.commitWSSManifest(candidate)
            })
        try await body(document, document.identity.layers[0].id, loaded)
        document.close()
        await document.waitForDraftCleanup()
        try await fixtures.tearDown()
    }

    func testEditorKeepsValuesRejectsInvalidOnesAndSaves() async throws {
        try await withDocument { document, id, loaded in
            XCTAssertNil(document.slimeLayer(id)?.perspective)
            try document.changeSlime(id, name: "On") {
                $0.perspective = perspective(100, 30)
                $0.configuration.perspectiveAttenuation = false
            }
            let enabled = try XCTUnwrap(document.slimeLayer(id))
            document.undoManager.undo()
            XCTAssertNil(document.slimeLayer(id)?.perspective)
            document.undoManager.redo()
            XCTAssertEqual(document.slimeLayer(id), enabled)
            XCTAssertThrowsError(
                try document.changeSlime(id, name: "Bad") { $0.perspective?.start = 5 })
            XCTAssertEqual(document.slimeLayer(id), enabled)
            // Enabling must not make a stored interval too short.
            try document.changeSlime(id, name: "Off") { $0.perspective?.enabled = false }
            var off = try XCTUnwrap(document.slimeLayer(id))
            let minimum = off.minimumFlowInterval(
                lifetime: try off.flow(canvasHeight: 0).budgetWindow)
            try document.changeSlime(id, name: "Interval") {
                $0.configuration.timing = .fixedInterval
                $0.configuration.dropInterval = minimum
            }
            off = try XCTUnwrap(document.slimeLayer(id))
            XCTAssertThrowsError(
                try document.changeSlime(id, name: "On") { $0.perspective?.enabled = true }
            ) {
                XCTAssertTrue($0 is WSSSlimeTimingError)
            }
            XCTAssertEqual(document.slimeLayer(id), off)
            try document.changeSlimeMode(id, to: .directDrop)
            try document.changeSlimeMode(id, to: .surfaceFlow)
            XCTAssertEqual(document.slimeLayer(id), off)
            try await document.duplicateLayer(id)
            let copy = try XCTUnwrap(document.selection?.layer)
            XCTAssertEqual(document.slimeLayer(copy), off)
            // The static Canvas follows without a selection of the layer.
            let index = try XCTUnwrap(document.identity.layers.firstIndex { $0.id == id })
            guard case .slime(let still) = document.canvasModel.layers[index].content else {
                return XCTFail()
            }
            XCTAssertTrue(still.showsExamplePoses)
            let saved = await document.save()
            XCTAssertTrue(saved)
            let reopened = try await WSSEditorProjectLoader().load(loaded.handle.wallpaper)
            XCTAssertEqual(reopened.document, document.state.workingModel)
            await document.waitForPreview()
            XCTAssertTrue(document.previewIsCurrent)
        }
    }

    func testInspectorShowsPerspectiveFieldsOnlyWhenEnabled() async throws {
        try await withDocument { document, id, _ in
            let host = NSHostingView(
                rootView: WSSSlimeParameterControls(document: document, layer: id))
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 440, height: 1800),
                styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.orderFrontRegardless()
            defer { window.close() }
            @MainActor func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
            @MainActor func field(_ key: String) -> Bool {
                all(host).contains {
                    ($0 as? NSTextField)?.accessibilityLabel() == WSSMusicNotesText.text(key)
                }
            }
            @MainActor func settle(_ present: Bool) async throws {
                for _ in 0..<100 {
                    host.layoutSubtreeIfNeeded()
                    if field("perspectiveStart") == present { break }
                    try await Task.sleep(for: .milliseconds(10))
                }
                XCTAssertEqual(field("perspectiveStart"), present)
                XCTAssertEqual(field("perspectiveEnd"), present)
            }
            try await settle(false)
            try document.changeSlime(id, name: "On") { $0.perspective = perspective(100, 30) }
            try await settle(true)
            try document.changeSlimeMode(id, to: .directDrop)
            try await settle(false)
        }
    }

    // MARK: Rendering

    private func render(
        _ frames: [Flow.Frame], blend: Float = 7.2
    ) throws -> [UInt8] {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let renderer = try WSSSlimeFlowRenderer(device: device)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: 640, height: 480, mipmapped: false)
        descriptor.storageMode = .shared
        descriptor.usage = .renderTarget
        let texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let command = try XCTUnwrap(queue.makeCommandBuffer())
        let encoder = try XCTUnwrap(command.makeRenderCommandEncoder(descriptor: pass))
        renderer.encode(
            frames, look: .init(), canvas: SIMD2(640, 480), blend: blend, encoder: encoder)
        encoder.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        XCTAssertEqual(command.status, .completed, String(describing: command.error))
        var pixels = [UInt8](repeating: 0, count: 640 * 480 * 4)
        pixels.withUnsafeMutableBytes {
            texture.getBytes(
                $0.baseAddress!, bytesPerRow: 640 * 4,
                from: MTLRegionMake2D(0, 0, 640, 480), mipmapLevel: 0)
        }
        return pixels
    }

    func testNeutralPerspectiveRendersAsBeforeAndTheFixturePresents() async throws {
        let model = try fixture()
        func resources(_ model: WSSSceneDocumentV1) throws -> WSSStaticResources {
            try WSSStaticResources(
                scene: model.scene(), assets: WSSStaticTests.Assets(values: [:]),
                device: WSSStaticTests().device())
        }
        func render(_ resources: WSSStaticResources, _ time: Double) throws -> Data {
            try WSSStormLightingRenderTests().render(
                resources, time: time, width: 1280, height: 720
            ).0
        }
        var plain = model
        var neutral = model
        for index in model.layers.indices {
            guard case .slime(var layer) = model.layers[index].content else { return XCTFail() }
            layer.perspective = nil
            plain.layers[index].content = .slime(layer)
            layer.perspective = perspective(100, 100)
            layer.configuration.perspectiveAttenuation = false
            neutral.layers[index].content = .slime(layer)
        }
        let shown = try resources(model)
        for time in [3.0, 8] {
            XCTAssertEqual(
                try render(try resources(neutral), time), try render(try resources(plain), time))
            XCTAssertNotEqual(try render(shown, time), try render(try resources(plain), time))
            XCTAssertEqual(try render(shown, time), try render(shown, time))
        }
        let thumbnail = try WSSLibraryThumbnail.render(shown, maxPixel: 480)
        XCTAssertGreaterThan(thumbnail.size.width, 0)
        let strict = ProcessInfo.processInfo.environment["WUPSY_REQUIRE_METAL_PRESENTATION"] == "1"
        guard let screen = NSScreen.main else {
            if strict { return XCTFail("No physical screen available") }
            throw XCTSkip("No screen available")
        }
        switch await MetalPresentationProbe.run(on: screen, scene: try model.scene(), sceneTime: 6)
        {
        case .confirmed: break
        case .failed(let reason): XCTFail(reason)
        case .notConfirmed:
            if strict {
                XCTFail("Perspective Metal presentation was not confirmed")
            } else {
                throw XCTSkip("Perspective Metal presentation was not confirmed")
            }
        }
    }

    func testMaterialCompensationAndLocalMergeWidthInTheShader() throws {
        func bar(
            _ a: SIMD2<Float>, _ b: SIMD2<Float>, material: Float = 1, merge: Float = 1
        ) -> Flow.Frame {
            var capsule = Flow.Capsule(a: SIMD4(a.x, a.y, 3, 0), b: SIMD4(b.x, b.y, 3, 0))
            capsule.fade.z = material
            capsule.fade.w = merge
            return .init(capsules: [capsule], visibility: 1, head: 0, tail: 0, gathered: 0)
        }
        func alpha(_ pixels: [UInt8]) -> [Int] {
            stride(from: 3, to: pixels.count, by: 4).map { Int(pixels[$0]) }
        }
        let thin = alpha(try render([bar(SIMD2(100, 240), SIMD2(500, 240))]))
        let kept = alpha(try render([bar(SIMD2(100, 240), SIMD2(500, 240), material: 5)]))
        XCTAssertGreaterThan(kept.max()!, thin.max()! + 30)
        XCTAssertEqual(kept.filter { $0 > 0 }.count, thin.filter { $0 > 0 }.count)
        func covered(_ merge: Float) throws -> Int {
            alpha(
                try render([
                    bar(SIMD2(200, 240), SIMD2(440, 240), merge: merge),
                    bar(SIMD2(320, 150), SIMD2(320, 330), merge: merge),
                ])
            ).filter { $0 > 40 }.count
        }
        XCTAssertLessThan(try covered(0.15), try covered(1))
    }
}
