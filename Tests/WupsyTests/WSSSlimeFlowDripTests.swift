import AppKit
import XCTest
import simd

@testable import Wupsy

/// The falling drop at the end of a surface flow path.
@MainActor final class WSSSlimeFlowDripTests: XCTestCase {
    private typealias Configuration = WSSSlimeConfiguration
    private typealias Flow = WSSSlimeFlow
    private static let name = "WSS-Slime-Surface-Flow-Drip-v1"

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

    /// A straight path of 1000 px from (100, 150) to (1100, 150).
    private func layer(
        interval: Float? = nil, speed: Float = 100,
        change: (inout Configuration) -> Void = { _ in }
    ) -> WSSSlimeLayer {
        var layer = WSSSlimeLayer(transform: .init(center: [100, 100], size: [32, 32]))
        layer.configuration.mode = .surfaceFlow
        layer.configuration.flowEnd = .drip
        layer.configuration.flowSpeed = speed
        layer.configuration.segmentLength = 220
        layer.configuration.dropSize = 30
        layer.configuration.distance = 250
        if let interval {
            layer.configuration.timing = .fixedInterval
            layer.configuration.dropInterval = interval
        }
        change(&layer.configuration)
        layer.flowRegion = .init(x: 100, y: 400, width: 1000, height: 100)
        var path = WSSMusicNotesPath.editorDefault
        path.anchors = [
            .init(position: [0, 0.5], incoming: [0, 0.5], outgoing: [1.0 / 3, 0.5]),
            .init(position: [1, 0.5], incoming: [2.0 / 3, 0.5], outgoing: [1, 0.5]),
        ]
        layer.path = path
        return layer
    }

    private func flow(_ layer: WSSSlimeLayer) throws -> Flow {
        try layer.flow(canvasHeight: 600)
    }

    /// The center of all pieces, weighted by their area.
    private func center(_ frame: Flow.Frame) -> SIMD2<Float> {
        var sum = SIMD2<Float>.zero
        var total: Float = 0
        for capsule in frame.capsules {
            for end in [capsule.a, capsule.b] {
                sum += SIMD2(end.x, end.y) * end.z * end.z
                total += end.z * end.z
            }
        }
        return sum / total
    }

    // MARK: Format

    func testShrinkIsTheDefaultAndDripIsStoredOnlyWhenChosen() throws {
        var value = layer()
        value.configuration.flowEnd = .shrink
        func json(_ layer: WSSSlimeLayer) throws -> String {
            String(
                decoding: try JSONEncoder().encode(
                    WSSSceneDocumentV1.Layer(content: .slime(layer))), as: UTF8.self)
        }
        func decoded(_ text: String) throws -> WSSSlimeLayer {
            let node = try JSONDecoder().decode(
                WSSSceneDocumentV1.Layer.self, from: Data(text.utf8))
            guard case .slime(let layer) = node.content else {
                throw WSSDocumentError.invalid("not slime")
            }
            return layer
        }
        XCTAssertEqual(Configuration().flowEnd, .shrink)
        XCTAssertFalse(try json(value).contains("flowEnd"))
        XCTAssertNil(try flow(value).parameters.drip)
        value.configuration.flowEnd = .drip
        XCTAssertTrue(try json(value).contains("\"flowEnd\":\"drip\""))
        // The choice and the drop settings survive every mode.
        for mode in Configuration.Mode.allCases {
            value.configuration.mode = mode
            XCTAssertEqual(try decoded(try json(value)), value, mode.rawValue)
        }
        value.configuration.mode = .surfaceFlow
        XCTAssertThrowsError(
            try decoded(try json(value).replacingOccurrences(of: "\"drip\"", with: "\"puddle\"")))
        let model = try fixture()
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: model.encoded()), model)
        XCTAssertEqual(model.layers.count, 6)
        XCTAssertNoThrow(try model.scene().validate())
        for key in ["flowEnd", "shrink", "drip", "flowDistance", "dripHelp"] {
            let full = "editor.slime." + key
            let german = Localization.string(key: full, language: "de")
            XCTAssertNotEqual(german, full)
            XCTAssertNotEqual(Localization.string(key: full, language: "en"), full)
        }
    }

    // MARK: Geometry and time

    func testNothingChangesUntilTheMaterialIsCollected() throws {
        let dripping = try flow(layer())
        var plain = dripping
        plain.parameters.drip = nil
        for time in stride(from: 0.16, to: plain.collected - 0.001, by: 0.113) {
            XCTAssertEqual(dripping.frame(at: time), plain.frame(at: time), "\(time)")
        }
        XCTAssertEqual(dripping.collected, plain.collected)
        XCTAssertEqual(plain.lifetime, plain.collected + Flow.shrinking)
        XCTAssertEqual(
            dripping.lifetime, dripping.release + (250.0 / 96).squareRoot(), accuracy: 1e-6)
    }

    func testDropGrowsFromTheCollectedMaterialAndFallsWithoutJumps() throws {
        let value = try flow(layer())
        let end = value.course.sample(at: value.course.length).position
        // The collected material is one round shape at the path end, and the drop
        // starts as exactly that.
        let before = value.frame(at: value.collected - 0.0005)
        let after = value.frame(at: value.collected)
        let largest = before.capsules.map { max($0.a.z, $0.b.z) }.max()!
        XCTAssertEqual(
            after.capsules.map { max($0.a.z, $0.b.z) }.max()!, largest, accuracy: 0.05)
        for capsule in after.capsules {
            XCTAssertEqual(simd_distance(SIMD2(capsule.a.x, capsule.a.y), end), 0, accuracy: 0.01)
        }
        // The lowest and the highest edge move continuously until the release and
        // while the drop falls.
        func extent(_ frame: Flow.Frame) -> (Float, Float) {
            let pieces = frame.capsules.flatMap { [$0.a, $0.b] }
            return (pieces.map { $0.y - $0.z }.min()!, pieces.map { $0.y + $0.z }.max()!)
        }
        var previous = extent(after)
        var time = value.collected
        while time < value.lifetime - 0.05 {
            time += 1.0 / 240
            let frame = value.frame(at: time)
            // The drop has faded out before the longest possible fall ends.
            if frame.capsules.isEmpty { break }
            let next = extent(frame)
            XCTAssertLessThan(abs(next.1 - previous.1), 3, "bottom at \(time)")
            // The top leaves the path end only when what stayed there is gone.
            if time < value.release + Flow.residue - 0.05 {
                XCTAssertLessThan(abs(next.0 - previous.0), 3, "top at \(time)")
            }
            XCTAssertLessThanOrEqual(frame.capsules.count, Flow.maximumCapsules)
            previous = next
        }
        XCTAssertEqual(value.frame(at: value.lifetime - 0.001).visibility, 0, accuracy: 0.01)
    }

    func testDropFallsFromEitherPathEndInTheChosenDirection() throws {
        for reverse in [false, true] {
            for direction: Float in [180, 150, 90, 0] {
                var value = layer { $0.direction = direction }
                value.path?.direction = reverse ? .reverse : .forward
                let flow = try flow(value)
                let end = flow.course.sample(at: flow.course.length).position
                XCTAssertEqual(end.x, reverse ? 100 : 1100, accuracy: 0.5)
                let down = try XCTUnwrap(flow.parameters.drip).down
                XCTAssertEqual(simd_length(down), 1, accuracy: 1e-5)
                if direction == 180 { XCTAssertEqual(down.y, 1, accuracy: 1e-5) }
                // 1.2 s after the release only the drop is left.
                let fallen = center(flow.frame(at: flow.release + 1.2)) - end
                // Typed parts: Swift 6.3.3 cannot infer the literals as one expression.
                let radius: Double = 30 / 2
                let distance: Double = radius * 2.6 + 96 * 1.2 * 1.2
                XCTAssertEqual(simd_dot(fallen, down), Float(distance), accuracy: 12)
                XCTAssertLessThan(
                    abs(fallen.x * down.y - fallen.y * down.x), 0.5, "\(reverse) \(direction)")
            }
        }
    }

    /// The horizontal center of everything the rendered picture shows.
    private func renderedCenter(_ resources: WSSStaticResources, _ time: Double) throws -> Double {
        let frame = [UInt8](
            try WSSStormLightingRenderTests().render(
                resources, time: time, width: 1280, height: 600
            ).0)
        var sum = 0.0
        var count = 0.0
        for index in stride(from: 0, to: frame.count, by: 4)
        where (0..<3).contains(where: { abs(Int(frame[index + $0]) - Int(frame[$0])) > 6 }) {
            sum += Double(index / 4 % 1280)
            count += 1
        }
        XCTAssertGreaterThan(count, 100, "nothing visible at \(time)")
        return sum / max(1, count)
    }

    func testReverseDirectionMovesTheMaterialFromTheLastAnchorToTheFirst() throws {
        for reverse in [false, true] {
            var value = layer()
            value.configuration.flowEnd = .shrink
            value.path?.direction = reverse ? .reverse : .forward
            let resources = try WSSStaticResources(
                scene: WSSScene(width: 1280, height: 600, layers: [.slime(value)]),
                assets: WSSStaticTests.Assets(values: [:]), device: WSSStaticTests().device())
            // Followed in the picture while the material is under way.
            let centers = try [1.5, 3, 5, 7].map { try renderedCenter(resources, $0) }
            // The path runs from x 100 (first anchor) to x 1100 (last anchor).
            if reverse {
                XCTAssertGreaterThan(centers[0], 900)
                XCTAssertEqual(centers, centers.sorted(by: >), "\(centers)")
                XCTAssertLessThan(centers[3], centers[0] - 400)
            } else {
                XCTAssertLessThan(centers[0], 300)
                XCTAssertEqual(centers, centers.sorted(), "\(centers)")
                XCTAssertGreaterThan(centers[3], centers[0] + 400)
            }
        }
    }

    func testFlowSpeedAndRectangleDoNotChangeTheFall() throws {
        let slow = try flow(layer(speed: 40))
        let fast = try flow(layer(speed: 400))
        XCTAssertEqual(slow.fallTime, fast.fallTime)
        var tall = layer()
        tall.flowRegion = .init(x: 100, y: 200, width: 1000, height: 300)
        XCTAssertEqual(try flow(tall).parameters.drip, slow.parameters.drip)
        for age in [0.2, 0.9, 1.4] {
            let a = slow.frame(at: slow.release + age)
            let b = fast.frame(at: fast.release + age)
            XCTAssertEqual(center(a).y, center(b).y, accuracy: 0.01)
            XCTAssertEqual(a.visibility, b.visibility, accuracy: 1e-4)
        }
    }

    func testSizeVariationScalesTheDropWithItsSegment() throws {
        let value = layer(interval: 4) {
            $0.sizeVariation = 0.5
            $0.variationSeed = 9
        }
        let nominal = try flow(value)
        var factors: [Float] = []
        // 1.4 s after its release a segment is a lone drop.
        for event in 3..<12 {
            let time = Double(event) * 4 + nominal.release + 1.4
            let frames = try value.flowFrames(at: time, canvasHeight: 600)
            let drop = try XCTUnwrap(
                frames.first { frame in
                    frame.capsules.allSatisfy { $0.a.y > 210 && $0.a.z < 30 }
                })
            factors.append(drop.capsules.map { $0.a.z }.max()! / (15 * (1 - 0.08)))
        }
        XCTAssertTrue(factors.allSatisfy { (0.49...1.51).contains($0) }, "\(factors)")
        XCTAssertGreaterThan(factors.max()! - factors.min()!, 0.3)
    }

    func testSpeedZeroShowsNoDrop() throws {
        let dripping = layer(interval: 3, speed: 0)
        var shrinking = dripping
        shrinking.configuration.flowEnd = .shrink
        for time in [0.0, 5, 1000] {
            XCTAssertEqual(
                try dripping.flowFrames(at: time, canvasHeight: 600),
                try shrinking.flowFrames(at: time, canvasHeight: 600))
        }
        XCTAssertEqual(try dripping.flowCapacity(), 1)
        XCTAssertEqual(
            try dripping.fallingCapacity(transform: try dripping.nativeTransform()), 0)
    }

    func testCyclesWaitForTheWholeEventAndFixedDropsKeepFalling() throws {
        let automatic = layer()
        let value = try flow(automatic)
        XCTAssertEqual(value.cycle, value.lifetime + Flow.pause)
        for time in stride(from: 0.2, to: 3 * value.cycle, by: 0.05) {
            XCTAssertLessThanOrEqual(
                try automatic.flowFrames(at: time, canvasHeight: 600).count, 1)
        }
        let fixed = layer(interval: 2.2)
        var most = 0
        var falling = false
        for step in 0..<1200 {
            let time = 30 + Double(step) / 60
            let frames = try fixed.flowFrames(at: time, canvasHeight: 600)
            most = max(most, frames.count)
            // A lone drop below the path while other segments flow on it.
            let below = frames.contains { frame in frame.capsules.allSatisfy { $0.a.y > 210 } }
            let along = frames.contains { frame in frame.capsules.contains { $0.a.x < 600 } }
            falling = falling || (below && along)
            XCTAssertEqual(try fixed.flowFrames(at: time, canvasHeight: 600), frames)
        }
        XCTAssertTrue(falling)
        XCTAssertGreaterThanOrEqual(most, 6)
        XCTAssertLessThanOrEqual(most, Flow.maximumEvents)
        for time in [1e6, 1e9, 4e12] {
            let frames = try fixed.flowFrames(at: time, canvasHeight: 600)
            XCTAssertLessThanOrEqual(frames.count, Flow.maximumEvents)
            XCTAssertEqual(try fixed.flowFrames(at: time, canvasHeight: 600), frames)
        }
    }

    // MARK: Limits

    func testBothBudgetsHoldAtTheMinimumInterval() throws {
        for (variation, speed, distance): (Float, Float, Float) in [
            (0, 100, 250), (0.5, 600, 250), (0, 600, 4000), (0.3, 40, 20),
        ] {
            var value = layer(interval: 100, speed: speed) {
                $0.distance = distance
                $0.intervalVariation = variation
                $0.variationSeed = 17
            }
            let flow = try flow(value)
            let minimum = value.minimumFlowInterval(lifetime: flow.budgetWindow)
            value.configuration.dropInterval = minimum
            let under = try value.flowCapacity()
            let falling = try value.fallingCapacity(transform: try value.nativeTransform())
            XCTAssertLessThanOrEqual(under, Flow.maximumPerSource)
            XCTAssertLessThanOrEqual(falling, WSSSlimeLayer.maxFallingPerSource)
            let interval = Double(minimum)
            let schedule = WSSSlimeSchedule(
                period: interval, offset: 0,
                amplitude: value.configuration.variationFraction * interval / 2, seed: 17)
            for time in stride(from: 0.0, to: 400 * interval, by: interval / 31) {
                let ages = schedule.events(at: time).prefix(60).map(\.age)
                XCTAssertLessThanOrEqual(ages.filter { $0 < flow.active }.count, under)
                XCTAssertLessThanOrEqual(
                    ages.filter { $0 >= flow.release && $0 < flow.lifetime }.count, falling)
                XCTAssertLessThanOrEqual(
                    ages.filter { $0 < flow.lifetime }.count, Flow.maximumEvents)
            }
            value.configuration.dropInterval = minimum - 0.002
            XCTAssertThrowsError(try value.flowCapacity())
            XCTAssertThrowsError(
                try value.fallingCapacity(transform: try value.nativeTransform()))
        }
    }

    func testFlowDropsShareTheFallingBudgetOfTheScene() throws {
        func scene(_ layers: [WSSSlimeLayer]) -> WSSScene {
            WSSScene(width: 1280, height: 720, layers: layers.map(WSSSceneLayer.slime))
        }
        var falling = WSSSlimeLayer(transform: .init(center: [100, 600], size: [32, 32]))
        falling.configuration.timing = .fixedInterval
        falling.configuration.dropInterval = 5
        let each = try falling.fallingCapacity(transform: try falling.nativeTransform())
        XCTAssertGreaterThan(each, 0)
        let dripping = layer()
        XCTAssertEqual(
            try dripping.fallingCapacity(transform: try dripping.nativeTransform()), 1)
        // As many falling layers as the budget allows without the flow drops.
        let count = min(15, WSSSlimeLayer.maxFallingPerScene / each)
        let used = count * each
        let free = WSSSlimeLayer.maxFallingPerScene - used
        var drips = layer(interval: 100)
        let flow = try flow(drips)
        drips.configuration.dropInterval = drips.minimumFlowInterval(lifetime: flow.budgetWindow)
        let perDrip = try drips.fallingCapacity(transform: try drips.nativeTransform())
        XCTAssertGreaterThan(perDrip, 0)
        let fits = min(free / perDrip, 16 - count, Flow.maximumPerScene / 8)
        let base = Array(repeating: falling, count: count)
        XCTAssertNoThrow(
            try scene(base + Array(repeating: drips, count: fits)).validate())
        if used + (fits + 1) * perDrip > WSSSlimeLayer.maxFallingPerScene {
            XCTAssertThrowsError(
                try scene(base + Array(repeating: drips, count: fits + 1)).validate())
        }
    }

    // MARK: Editor

    func testChoosingTheEndKeepsSettingsAndIsUndoable() async throws {
        try await withDocument { document, id, loaded in
            let original = try XCTUnwrap(document.slimeLayer(id))
            XCTAssertEqual(original.configuration.flowEnd, .shrink)
            let second = document.identity.layers[1].id
            XCTAssertEqual(document.slimeLayer(second)?.configuration.flowEnd, .drip)
            try document.changeSlime(id, name: "End") {
                $0.configuration.flowEnd = .drip
                $0.configuration.dropSize = 27
                $0.configuration.distance = 190
                $0.configuration.direction = 200
            }
            let dripping = try XCTUnwrap(document.slimeLayer(id))
            try document.changeSlime(id, name: "End") { $0.configuration.flowEnd = .shrink }
            XCTAssertEqual(document.slimeLayer(id)?.configuration.dropSize, 27)
            document.undoManager.undo()
            XCTAssertEqual(document.slimeLayer(id), dripping)
            try document.changeSlimeMode(id, to: .directDrop)
            try document.changeSlimeMode(id, to: .surfaceFlow)
            XCTAssertEqual(document.slimeLayer(id), dripping)
            // An invalid interval keeps the last valid state.
            try document.changeSlime(id, name: "Interval") {
                $0.configuration.dropInterval = 0.2
            }
            let before = document.slimeLayer(id)
            XCTAssertThrowsError(
                try document.changeSlime(id, name: "Fixed") {
                    $0.configuration.timing = .fixedInterval
                })
            XCTAssertEqual(document.slimeLayer(id), before)
            try await document.duplicateLayer(id)
            let copy = try XCTUnwrap(document.selection?.layer)
            XCTAssertEqual(document.slimeLayer(copy), before)
            let saved = await document.save()
            XCTAssertTrue(saved)
            let reopened = try await WSSEditorProjectLoader().load(loaded.handle.wallpaper)
            XCTAssertEqual(reopened.document, document.state.workingModel)
            await document.waitForPreview()
            XCTAssertTrue(document.previewIsCurrent)
        }
    }

    private func withDocument(
        _ body: (WSSEditorDocument, WSSLayerID, WSSLoadedEditorProject) async throws -> Void
    ) async throws {
        let fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
        let loaded = try await fixtures.project(Self.name)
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

    // MARK: Rendering

    func testFixtureRendersDeterministicallyWithStillPictureAndPresentation() async throws {
        let model = try fixture()
        let resources = try WSSStaticResources(
            scene: model.scene(), assets: WSSStaticTests.Assets(values: [:]),
            device: WSSStaticTests().device())
        func render(_ time: Double) throws -> Data {
            try WSSStormLightingRenderTests().render(
                resources, time: time, width: 1280, height: 720
            ).0
        }
        for time in [3.0, 9, 12.5] {
            let image = try render(time)
            XCTAssertEqual(try render(time), image)
        }
        XCTAssertNotEqual(try render(9), try render(9.1))
        let canvas = try WSSStaticComposition.model(model).scene()
        for case .slime(let layer) in canvas.layers where layer.flows {
            XCTAssertEqual(try layer.flowFrames(at: 0, canvasHeight: 720).count, 1)
        }
        let strict = ProcessInfo.processInfo.environment["WUPSY_REQUIRE_METAL_PRESENTATION"] == "1"
        guard let screen = NSScreen.main else {
            if strict { return XCTFail("No physical screen available") }
            throw XCTSkip("No screen available")
        }
        switch await MetalPresentationProbe.run(on: screen, scene: try model.scene(), sceneTime: 12)
        {
        case .confirmed: break
        case .failed(let reason): XCTFail(reason)
        case .notConfirmed:
            if strict {
                XCTFail("Drip Metal presentation was not confirmed")
            } else {
                throw XCTSkip("Drip Metal presentation was not confirmed")
            }
        }
    }
}
