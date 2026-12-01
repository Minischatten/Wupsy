import AppKit
import Metal
import XCTest
import simd

@testable import Wupsy

/// Several surface flow segments, their timing, variation and limits.
@MainActor final class WSSSlimeFlowScheduleTests: XCTestCase {
    private typealias Configuration = WSSSlimeConfiguration
    private typealias Flow = WSSSlimeFlow
    private static let name = "WSS-Slime-Surface-Flow-Multi-v1"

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

    /// A straight path of 1000 px. At speed 100 a segment lasts 14.2 s.
    private func layer(
        interval: Float? = 2, speed: Float = 100, length: Float = 220,
        change: (inout Configuration) -> Void = { _ in }
    ) -> WSSSlimeLayer {
        var layer = WSSSlimeLayer(transform: .init(center: [100, 100], size: [32, 32]))
        layer.configuration.mode = .surfaceFlow
        layer.configuration.flowSpeed = speed
        layer.configuration.segmentLength = length
        if let interval {
            layer.configuration.timing = .fixedInterval
            layer.configuration.dropInterval = interval
        }
        change(&layer.configuration)
        layer.flowRegion = .init(x: 100, y: 100, width: 1000, height: 100)
        var path = WSSMusicNotesPath.editorDefault
        path.anchors = [
            .init(position: [0, 0.5], incoming: [0, 0.5], outgoing: [1.0 / 3, 0.5]),
            .init(position: [1, 0.5], incoming: [2.0 / 3, 0.5], outgoing: [1, 0.5]),
        ]
        layer.path = path
        return layer
    }

    private func frames(_ layer: WSSSlimeLayer, _ time: Double) throws -> [Flow.Frame] {
        try layer.flowFrames(at: time, canvasHeight: 600)
    }

    /// The width of a segment, from its widest piece without irregularity.
    private func widest(_ frame: Flow.Frame) -> Float {
        frame.capsules.map { max($0.a.z, $0.b.z) }.max() ?? 0
    }

    // MARK: Timing

    func testAutomaticCycleWithoutNewOptionsIsUnchanged() throws {
        let value = layer(interval: nil) { $0.cycleOffset = 0.25 }
        let flow = try value.flow(canvasHeight: 600)
        for time in stride(from: 0.0, to: 60, by: 0.31) {
            let expected = flow.frame(at: time + 0.25 * flow.cycle)
            XCTAssertEqual(
                try frames(value, time), expected.visibility > 0 ? [expected] : [], "\(time)")
        }
        XCTAssertEqual(try value.flowCapacity(), 1)
    }

    func testAutomaticExtraWaitOnlyLengthensTheGaps() throws {
        let value = layer(interval: nil) {
            $0.extraWait = 8
            $0.variationSeed = 3
        }
        let flow = try value.flow(canvasHeight: 600)
        var starts: [Double] = []
        var wasEmpty = true
        for step in 0..<40_000 {
            let time = Double(step) * 0.01
            let visible = try frames(value, time)
            XCTAssertLessThanOrEqual(visible.count, 1)
            if wasEmpty && !visible.isEmpty { starts.append(time) }
            wasEmpty = visible.isEmpty
        }
        let gaps = zip(starts.dropFirst().dropFirst(), starts.dropFirst()).map(-)
        XCTAssertGreaterThan(gaps.count, 10)
        for gap in gaps {
            XCTAssertGreaterThanOrEqual(gap, flow.cycle - 0.03)
            XCTAssertLessThanOrEqual(gap, flow.cycle + 8 + 0.03)
        }
        XCTAssertGreaterThan(gaps.max()! - gaps.min()!, 1)
        XCTAssertEqual(try value.flowCapacity(), 1)
    }

    func testFixedIntervalKeepsSeveralSegmentsMovingUndisturbed() throws {
        let value = layer()
        XCTAssertEqual(try value.flowCapacity(), 8)
        var most = 0
        for time in stride(from: 0.0, to: 30, by: 0.05) {
            let visible = try frames(value, time)
            most = max(most, visible.count)
            // Oldest first, two seconds and so 200 px apart.
            for (older, newer) in zip(visible, visible.dropFirst()) {
                XCTAssertGreaterThanOrEqual(older.head, newer.head)
                if older.head < 1000 && newer.head > 0 {
                    XCTAssertEqual(older.head - newer.head, 200, accuracy: 0.01)
                }
            }
        }
        XCTAssertEqual(most, 8)
        // A segment keeps its course while later ones start behind it.
        let age = 1.5
        for step in 0..<50 {
            let t = 4 + age + Double(step) * 0.1
            let expected = try value.flow(canvasHeight: 600).frame(at: t - 4)
            XCTAssertTrue(
                try frames(value, t).contains {
                    abs($0.head - expected.head) < 0.001 && abs($0.tail - expected.tail) < 0.001
                }, "\(t)")
        }
    }

    func testFlowSpeedAndIntervalAreIndependent() throws {
        // The same segment by age, whatever the interval.
        let a = try XCTUnwrap(try frames(layer(interval: 3), 1.7).last)
        let b = try XCTUnwrap(try frames(layer(interval: 7), 1.7).last)
        XCTAssertEqual(a, b)
        // The same start times, whatever the speed.
        for speed: Float in [100, 200, 400] {
            let value = layer(interval: 3, speed: speed)
            let newest = try XCTUnwrap(try frames(value, 6 + 1.8).last)
            XCTAssertEqual(newest.head, speed, accuracy: 0.001, "\(speed)")
        }
    }

    func testCycleOffsetAdvancesEitherTiming() throws {
        let fixed = layer(interval: 4) { $0.cycleOffset = 0.5 }
        let reference = layer(interval: 4)
        XCTAssertEqual(try frames(fixed, 3), try frames(reference, 5))
        let waiting = layer(interval: nil) {
            $0.extraWait = 4
            $0.cycleOffset = 0.5
        }
        let period = try waiting.flow(canvasHeight: 600).cycle + 2
        // Event zero has run for half a period, give or take the shift.
        XCTAssertEqual(
            try XCTUnwrap(try frames(waiting, 0).first).head, Float((period / 2 - 0.8) * 100),
            accuracy: 101)
    }

    // MARK: Variation and seed

    func testTimeAndWidthVariationAreDeterministicAndIndependent() throws {
        let timed = layer(interval: 4) {
            $0.intervalVariation = 0.5
            $0.variationSeed = 17
            $0.irregularity = 0
        }
        var sized = timed
        sized.configuration.sizeVariation = 0.5
        var other = timed
        other.configuration.variationSeed = 18
        var differs = false
        var widths = Set<Int>()
        for time in stride(from: 0.0, to: 200, by: 0.43) {
            let a = try frames(timed, time)
            XCTAssertEqual(try frames(timed, time), a)
            let b = try frames(sized, time)
            // Width variation moves no start time, and so no head.
            XCTAssertEqual(a.map(\.head), b.map(\.head))
            XCTAssertEqual(a.map(\.tail), b.map(\.tail))
            differs = try differs || frames(other, time).map(\.head) != a.map(\.head)
            for frame in b where frame.tail > 100 && frame.head < 900 {
                widths.insert(Int((widest(frame) * 10).rounded()))
            }
        }
        XCTAssertTrue(differs)
        XCTAssertGreaterThan(widths.count, 20)
        // Head bulge times half the width, within the 50 % range.
        let nominal: Float = 12 * 1.35
        XCTAssertGreaterThanOrEqual(Float(widths.min()!) / 10, nominal * 0.5 - 0.2)
        XCTAssertLessThanOrEqual(Float(widths.max()!) / 10, nominal * 1.5 + 0.2)

        // Without time variation the widths still differ and the times do not.
        var onlySize = layer(interval: 4) {
            $0.sizeVariation = 0.5
            $0.irregularity = 0
        }
        XCTAssertEqual(
            try frames(onlySize, 31).map(\.head), try frames(layer(interval: 4), 31).map(\.head))
        onlySize.configuration.variationSeed = 2
        XCTAssertNotEqual(
            try frames(onlySize, 31), try frames(layer(interval: 4) { $0.sizeVariation = 0.5 }, 31))
    }

    func testOneSegmentKeepsItsWidthThroughItsWholeLife() throws {
        let value = layer(interval: nil) {
            $0.sizeVariation = 0.5
            $0.irregularity = 0
            $0.variationSeed = 5
        }
        let cycle = try value.flow(canvasHeight: 600).cycle
        for index in 0..<4 {
            let widths = stride(from: 3.0, to: 9.0, by: 0.25).compactMap {
                try? frames(value, Double(index) * cycle + $0).first.map(widest)
            }
            XCTAssertGreaterThan(widths.count, 20)
            XCTAssertLessThan(widths.max()! - widths.min()!, 0.05, "event \(index)")
        }
    }

    func testLongRunningScenesStayBoundedAndReproducible() throws {
        let value = layer(interval: 2.4) {
            $0.intervalVariation = 0.5
            $0.sizeVariation = 0.5
            $0.cycleOffset = 0.7
        }
        for time in [1e6 + 0.25, 1e9 + 3, 1e12 + 7, 1e20, .greatestFiniteMagnitude] {
            let first = try frames(value, time)
            XCTAssertLessThanOrEqual(first.count, Flow.maximumPerSource, "\(time)")
            _ = try frames(value, 12)
            XCTAssertEqual(try frames(value, time), first, "\(time)")
        }
        XCTAssertEqual(try frames(value, .nan), try frames(value, 0))
    }

    func testSpeedZeroShowsOneRestingSegmentForEveryTiming() throws {
        let value = layer(interval: 0.1, speed: 0) {
            $0.sizeVariation = 0.5
            $0.intervalVariation = 0.5
            $0.extraWait = 9
        }
        let rest = try frames(value, 0)
        XCTAssertEqual(rest.count, 1)
        XCTAssertEqual(try frames(value, 987), rest)
        XCTAssertEqual(try value.flowCapacity(), 1)
        XCTAssertFalse(value.isAnimated)
    }

    // MARK: Limits

    func testCapacityHoldsAtTheMinimumIntervalWithStrongestVariation() throws {
        for (variation, length, speed): (Float, Float, Float) in [
            (0, 220, 100), (0.2, 24, 600), (0.5, 220, 100), (0.5, 2000, 20), (0.37, 800, 55),
        ] {
            var value = layer(speed: speed, length: length) {
                $0.intervalVariation = variation
                $0.sizeVariation = 0.5
                $0.variationSeed = 41
            }
            let lifetime = try value.flow(canvasHeight: 0).lifetime
            let minimum = value.minimumFlowInterval(lifetime: lifetime)
            value.configuration.dropInterval = minimum
            let capacity = try value.flowCapacity()
            XCTAssertLessThanOrEqual(capacity, Flow.maximumPerSource, "\(variation) \(length)")
            XCTAssertGreaterThanOrEqual(capacity, 7)
            // Counted from the schedule itself, without any cap of the renderer.
            let interval = Double(minimum)
            let schedule = WSSSlimeSchedule(
                period: interval, offset: 0,
                amplitude: value.configuration.variationFraction * interval / 2, seed: 41)
            var most = 0
            for time in stride(from: 0.0, to: 600 * interval, by: interval / 37) {
                most = max(
                    most,
                    schedule.events(at: time).prefix(40).filter {
                        $0.age < lifetime
                    }.count)
            }
            XCTAssertLessThanOrEqual(most, capacity, "\(variation) \(length)")

            value.configuration.dropInterval = minimum - 0.002
            XCTAssertThrowsError(try value.flowCapacity()) {
                guard case WSSSlimeTimingError.flowMinimum(let shown) = $0 else {
                    return XCTFail("\($0)")
                }
                XCTAssertEqual(shown, minimum)
            }
        }
    }

    func testSceneLimitsForFlowAndFallingSlimeAreSeparate() throws {
        func scene(_ layers: [WSSSlimeLayer]) -> WSSScene {
            WSSScene(width: 1280, height: 720, layers: layers.map(WSSSceneLayer.slime))
        }
        // 14.2 s at an interval of 1.8 s reserves eight segments.
        let full = layer(interval: 1.8)
        XCTAssertEqual(try full.flowCapacity(), 8)
        XCTAssertNoThrow(try scene(Array(repeating: full, count: 4)).validate())
        var hidden = layer(interval: nil)
        hidden.visible = false
        XCTAssertThrowsError(try scene(Array(repeating: full, count: 4) + [hidden]).validate()) {
            guard case WSSSlimeTimingError.flowSceneCapacity = $0 else { return XCTFail("\($0)") }
        }
        // Falling drops have their own budget and do not count here.
        var falling = WSSSlimeLayer(transform: .init(center: [100, 600], size: [32, 32]))
        falling.configuration.timing = .fixedInterval
        falling.configuration.dropInterval = 5
        XCTAssertNoThrow(
            try scene(Array(repeating: full, count: 4) + Array(repeating: falling, count: 8))
                .validate())
        for error: WSSSlimeTimingError in [
            .flowMinimum(2), .flowMinimum(4000), .flowSceneCapacity,
        ] {
            XCTAssertNotEqual(error.localized(language: "de"), error.localized(language: "en"))
            XCTAssertFalse(error.localized(language: "de").contains("editor.slime"))
        }
        // A stored interval below the limit is rejected on load.
        var model = try fixture()
        guard case .slime(var first) = model.layers[0].content else { return XCTFail() }
        first.configuration.dropInterval = 0.2
        model.layers[0].content = .slime(first)
        XCTAssertThrowsError(try model.scene())
    }

    // MARK: Rendering

    private struct Target {
        let device: MTLDevice
        let queue: MTLCommandQueue
        let renderer: WSSSlimeFlowRenderer
        let texture: MTLTexture

        init() throws {
            device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
            queue = try XCTUnwrap(device.makeCommandQueue())
            renderer = try WSSSlimeFlowRenderer(device: device)
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm, width: 640, height: 480, mipmapped: false)
            descriptor.storageMode = .shared
            descriptor.usage = .renderTarget
            texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        }

        func render(_ frames: [WSSSlimeFlow.Frame], _ look: WSSSlimeFlowRenderer.Look) throws
            -> [UInt8]
        {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            let command = try XCTUnwrap(queue.makeCommandBuffer())
            let encoder = try XCTUnwrap(command.makeRenderCommandEncoder(descriptor: pass))
            renderer.encode(frames, look: look, canvas: SIMD2(640, 480), encoder: encoder)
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
    }

    private func bar(
        _ a: SIMD2<Float>, _ b: SIMD2<Float>, visibility: Float = 1
    ) -> Flow.Frame {
        .init(
            capsules: [.init(a: SIMD4(a.x, a.y, 20, 0), b: SIMD4(b.x, b.y, 20, 0))],
            visibility: visibility, head: 0, tail: 0, gathered: 0)
    }

    private func largestDifference(_ a: [UInt8], _ b: [UInt8]) -> Int {
        zip(a, b).reduce(0) { max($0, abs(Int($1.0) - Int($1.1))) }
    }

    func testMetalOverlappingSegmentsAddNeitherOpacityNorReflection() throws {
        let target = try Target()
        var clear = WSSSlimeFlowRenderer.Look()
        clear.density = 0.3
        let across = bar(SIMD2(100, 240), SIMD2(500, 240))
        let down = bar(SIMD2(300, 100), SIMD2(300, 380))
        for look in [clear, WSSSlimeFlowRenderer.Look()] {
            let single = try target.render([across], look)
            // The same segment twice covers no more and is no denser.
            let twice = try target.render([across, across], look)
            let alpha = { (pixels: [UInt8]) in
                stride(from: 3, to: pixels.count, by: 4).map { Int(pixels[$0]) }
            }
            XCTAssertLessThanOrEqual(alpha(twice).max()!, alpha(single).max()! + 2)
            XCTAssertEqual(
                alpha(twice).filter { $0 > 20 }.count, alpha(single).filter { $0 > 20 }.count,
                accuracy: 40)
            let both = try target.render([across, down], look)
            XCTAssertLessThanOrEqual(
                largestDifference(try target.render([down, across], look), both), 1)
            let alone = try target.render([down], look)
            // No pixel is stronger than the stronger of the two on its own.
            for channel in 0..<4 {
                let highest = { (pixels: [UInt8]) in
                    stride(from: channel, to: pixels.count, by: 4).map { pixels[$0] }.max()!
                }
                XCTAssertLessThanOrEqual(
                    Int(highest(both)), Int(max(highest(single), highest(alone))) + 2)
            }
            // Away from the crossing nothing changes.
            for x in [120, 180, 460] {
                let index = (240 * 640 + x) * 4
                for channel in 0..<4 {
                    XCTAssertEqual(
                        Int(both[index + channel]), Int(single[index + channel]), accuracy: 1)
                }
            }
        }
    }

    func testMetalSegmentEndOverAnotherSegmentHasNoHardEdge() throws {
        let target = try Target()
        var wide = bar(SIMD2(150, 240), SIMD2(300, 240))
        wide.capsules[0].a.z = 22
        wide.capsules[0].b.z = 22
        var thin = bar(SIMD2(240, 240), SIMD2(480, 240))
        thin.capsules[0].a.z = 12
        thin.capsules[0].b.z = 12
        // The largest step between neighbors, across the round end of the wide
        // piece and inside the thin one.
        func steepest(_ frames: [Flow.Frame]) throws -> Int {
            let pixels = try target.render(frames, .init())
            var result = 0
            for y in 231...249 {
                for x in 285..<330 {
                    let index = (y * 640 + x) * 4
                    for channel in 0..<3 {
                        result = max(
                            result,
                            abs(Int(pixels[index + channel]) - Int(pixels[index + 4 + channel])))
                    }
                }
            }
            return result
        }
        // As pieces of one segment the tallest surface wins, which leaves an edge.
        var joined = wide
        joined.capsules += thin.capsules
        let hard = try steepest([joined])
        let soft = try steepest([wide, thin])
        // The front end stays recognizable; only its edge is softer.
        XCTAssertLessThan(soft, hard, "hard \(hard), soft \(soft)")
    }

    func testMetalSegmentsAppearAndVanishWithinOverlapsWithoutJumps() throws {
        let target = try Target()
        var value = layer(interval: 1.9, speed: 60, length: 200)
        value.configuration.flowWidth = 30
        value.flowRegion = .init(x: 20, y: 200, width: 600, height: 80)
        let flow = try value.flow(canvasHeight: 480)
        // A whole interval around a birth at the start, and one around the end of
        // the oldest segment, in quarter frames.
        for start in [7.6, flow.lifetime - 0.9] {
            var previous: [UInt8]?
            var worst = 0
            for step in 0..<420 {
                let frames = try value.flowFrames(
                    at: start + Double(step) / 240, canvasHeight: 480)
                XCTAssertGreaterThan(frames.count, 1)
                let image = try target.render(frames, .init())
                if let previous {
                    worst = max(
                        worst,
                        zip(previous, image).reduce(0) {
                            $0 + (abs(Int($1.0) - Int($1.1)) > 48 ? 1 : 0)
                        })
                }
                previous = image
            }
            XCTAssertLessThan(worst, 120, "from \(start)")
        }
    }

    func testMetalFixtureFillsWithoutExceedingOneLayerOfOpacity() throws {
        let model = try fixture()
        guard case .slime(var layer) = model.layers[3].content else { return XCTFail() }
        let target = try Target()
        var look = WSSSlimeFlowRenderer.Look()
        look.density = 0.3
        look.gloss = 0
        layer.flowRegion = .init(x: 20, y: 100, width: 600, height: 200)
        layer.configuration.dropInterval = 3
        let visible = try layer.flowFrames(at: 40, canvasHeight: 480)
        XCTAssertGreaterThan(visible.count, 2)
        let pixels = try target.render(visible, look)
        XCTAssertLessThanOrEqual(
            stride(from: 3, to: pixels.count, by: 4).map { pixels[$0] }.max()!, 100)
        for frame in visible {
            XCTAssertLessThanOrEqual(frame.capsules.count, Flow.maximumCapsules)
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
        // These tests work on the first layer; opening selects the front one.
        document.select(.layer(document.identity.layers[0].id))
        try await body(document, document.identity.layers[0].id, loaded)
        document.close()
        await document.waitForDraftCleanup()
        try await fixtures.tearDown()
    }

    func testEditorRejectsSettingsPathsAndRectanglesBeyondTheLimit() async throws {
        try await withDocument { document, id, loaded in
            let original = try XCTUnwrap(document.slimeLayer(id))
            let lifetime = try original.flow(canvasHeight: 0).lifetime
            func rejected(_ body: () throws -> Void) {
                XCTAssertThrowsError(try body()) { XCTAssertTrue($0 is WSSSlimeTimingError) }
            }
            // Too short an interval cannot be selected; it stays editable first.
            try document.changeSlime(id, name: "Interval") { $0.configuration.dropInterval = 0.2 }
            rejected {
                try document.changeSlime(id, name: "Fixed") {
                    $0.configuration.timing = .fixedInterval
                }
            }
            let minimum = original.minimumFlowInterval(lifetime: lifetime)
            try document.changeSlime(id, name: "Interval") {
                $0.configuration.dropInterval = minimum
            }
            try document.changeSlime(id, name: "Fixed") {
                $0.configuration.timing = .fixedInterval
            }
            let fixed = try XCTUnwrap(document.slimeLayer(id))
            XCTAssertEqual(try fixed.flowCapacity(), 8)

            // Slower flow keeps segments longer on the path than the limit allows.
            rejected {
                try document.changeSlime(id, name: "Speed") { $0.configuration.flowSpeed /= 2 }
            }
            XCTAssertEqual(document.slimeLayer(id), fixed)

            // A longer path from a larger rectangle keeps the last valid one.
            XCTAssertTrue(document.beginCanvasTransform(id, kind: .scaleEdge(1)))
            var wider = fixed.editingTransform
            wider.size[0] *= 3
            rejected { try document.updateCanvasTransform(wider) }
            document.endCanvasTransform()
            XCTAssertEqual(document.slimeLayer(id), fixed)

            // So does a dragged anchor.
            let anchor = try XCTUnwrap(fixed.path?.anchors[0])
            document.beginMusicNotesPathEditing(id)
            XCTAssertTrue(document.beginMusicNotesPathGesture(.outgoing(0)))
            document.dragMusicNotesPath(by: SIMD2(0.2, 0.2) - anchor.outgoing + anchor.position)
            document.dragMusicNotesPath(by: SIMD2(-1, 1))
            document.finishMusicNotesPathGesture()
            XCTAssertNoThrow(try document.state.workingModel.scene())
            document.leaveMusicNotesPathEditing(restoreTransform: true)

            // Duplication copies the seed; the copy counts against the scene limit.
            try document.changeSlime(id, name: "Seed") {
                $0.configuration.variationSeed = 77
                $0.configuration.sizeVariation = 0.2
            }
            let seeded = try XCTUnwrap(document.slimeLayer(id))
            try await document.duplicateLayer(id)
            let copy = try XCTUnwrap(document.selection?.layer)
            XCTAssertNotEqual(copy, id)
            XCTAssertEqual(document.slimeLayer(copy), seeded)

            // Switching modes keeps every flow and timing setting.
            try document.changeSlimeMode(copy, to: .directDrop)
            try document.changeSlimeMode(copy, to: .surfaceFlow)
            XCTAssertEqual(document.slimeLayer(copy), seeded)

            let saved = await document.save()
            XCTAssertTrue(saved)
            let reopened = try await WSSEditorProjectLoader().load(loaded.handle.wallpaper)
            XCTAssertEqual(reopened.document, document.state.workingModel)
            XCTAssertEqual(document.slimeLayer(id)?.configuration.variationSeed, 77)
            await document.waitForPreview()
            XCTAssertTrue(document.previewIsCurrent)
        }
    }

    // MARK: Fixture

    func testFixtureAndStillPicturesAndPresentation() async throws {
        let model = try fixture()
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: model.encoded()), model)
        let scene = try model.scene()
        let total = try scene.layers.reduce(0) {
            guard case .slime(let layer) = $1 else { return $0 }
            return $0 + (try layer.flowCapacity())
        }
        XCTAssertGreaterThan(total, 20)
        XCTAssertLessThanOrEqual(total, Flow.maximumPerScene)
        let canvas = try WSSStaticComposition.model(model).scene()
        for case .slime(let layer) in canvas.layers where layer.flows {
            XCTAssertEqual(try layer.flowFrames(at: 0, canvasHeight: 720).count, 1)
        }
        let strict = ProcessInfo.processInfo.environment["WUPSY_REQUIRE_METAL_PRESENTATION"] == "1"
        guard let screen = NSScreen.main else {
            if strict { return XCTFail("No physical screen available") }
            throw XCTSkip("No screen available")
        }
        switch await MetalPresentationProbe.run(on: screen, scene: scene, sceneTime: 20) {
        case .confirmed: break
        case .failed(let reason): XCTFail(reason)
        case .notConfirmed:
            if strict {
                XCTFail("Multi flow Metal presentation was not confirmed")
            } else {
                throw XCTSkip("Multi flow Metal presentation was not confirmed")
            }
        }
    }
}
