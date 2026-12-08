import Metal
import XCTest
import simd

@testable import Wupsy

/// The drain end behavior of the surface flow (order S3): tapers the body to
/// nothing at the path end. Default intake 2 widths, adjustable 1…8.
@MainActor final class WSSSlimeDrainTests: XCTestCase {
    private typealias Flow = WSSSlimeFlow
    private typealias Drain = WSSSlimeFlow.Drain
    private typealias Configuration = WSSSlimeConfiguration
    private static let name = "WSS-Slime-Drain-v1"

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

    /// The intake lengths of the review wallpaper and the limits of the range.
    private let variants: [Drain] = [1, 2, 6, 8].map { Drain(intake: $0) }

    private func flow(
        _ path: Flow.TestPath = .straight, width: Float = 24, length: Float = 220,
        speed: Float = 60, drain: Drain? = nil, perspective: WSSPathPerspective? = nil
    ) throws -> Flow {
        var course = try path.course()
        course.apply(perspective)
        var flow = Flow(course: course)
        flow.parameters.width = width
        flow.parameters.length = length
        flow.parameters.speed = speed
        flow.parameters.drain = drain
        return flow
    }

    private func perspective(_ start: Float, _ end: Float) -> WSSPathPerspective {
        var value = WSSPathPerspective()
        value.enabled = true
        value.start = start
        value.end = end
        return value
    }

    /// Radius times piece length summed over all pieces: the amount of material.
    private func mass(_ frame: Flow.Frame) -> Float {
        frame.capsules.reduce(0) { sum, c in
            let a = SIMD2(c.a.x, c.a.y)
            let b = SIMD2(c.b.x, c.b.y)
            return sum + simd_distance(a, b) * (c.a.z + c.b.z)
        }
    }

    private func assertValid(_ frame: Flow.Frame, _ note: String) {
        XCTAssertTrue(frame.visibility.isFinite && frame.visibility >= 0, note)
        for c in frame.capsules {
            for value in [c.a, c.b, c.fade] {
                XCTAssertTrue(
                    value.x.isFinite && value.y.isFinite && value.z.isFinite && value.w.isFinite,
                    note)
            }
            XCTAssertGreaterThanOrEqual(c.a.z, 0, note)
            XCTAssertGreaterThanOrEqual(c.b.z, 0, note)
        }
    }

    private func layer(
        _ end: Configuration.FlowEnd, interval: Float = 6,
        change: (inout Configuration) -> Void = { _ in }
    ) -> WSSSlimeLayer {
        var layer = WSSSlimeLayer(transform: .init(center: [100, 100], size: [32, 32]))
        layer.configuration.mode = .surfaceFlow
        layer.configuration.flowEnd = end
        layer.configuration.timing = .fixedInterval
        layer.configuration.dropInterval = interval
        change(&layer.configuration)
        layer.flowRegion = .init(x: 0, y: 0, width: 640, height: 480)
        layer.path = Flow.TestPath.sCurve.path
        return layer
    }

    // MARK: The profile

    func testProfileIsOneBeforeTheIntakeZeroAtTheEndAndMonotone() {
        for drain in variants {
            for length in [3, 40, 220, 900] as [Float] {
                for width in [4, 24, 64] as [Float] {
                    var previous: Float = 1
                    XCTAssertEqual(drain.factor(at: 0, length: length, width: width) <= 1, true)
                    for step in 0...200 {
                        let s = length * Float(step) / 200
                        let value = drain.factor(at: s, length: length, width: width)
                        XCTAssertTrue(value.isFinite && (0...1).contains(value))
                        XCTAssertLessThanOrEqual(value, previous + 1e-6)
                        previous = value
                    }
                    XCTAssertEqual(drain.factor(at: length, length: length, width: width), 0)
                    let reach = min(drain.intake * width, length)
                    XCTAssertEqual(
                        drain.factor(at: max(0, length - reach - 1), length: length, width: width),
                        1)
                }
            }
        }
    }

    func testProfileIsFiniteForDegenerateLengths() {
        for drain in variants {
            for length in [0, 1e-6, 0.5] as [Float] {
                for s in [0, length, 1, -3, 1e9] as [Float] {
                    let value = drain.factor(at: s, length: length, width: 24)
                    XCTAssertTrue(value.isFinite && (0...1).contains(value))
                }
            }
        }
    }

    func testIntakeIsMeasuredInWidths() {
        let drain = Drain(intake: 3)
        // Half way into an intake of 3 widths of 20 px: factor one half.
        XCTAssertEqual(drain.factor(at: 970, length: 1000, width: 20), 0.5, accuracy: 1e-5)
        XCTAssertEqual(drain.factor(at: 940, length: 1000, width: 20), 1, accuracy: 1e-5)
    }

    // MARK: Geometry

    func testEveryFrameIsValidAndTheRadiusEndsAtZero() throws {
        for path in Flow.TestPath.allCases {
            for drain in variants {
                for width in [6, 24, 60] as [Float] {
                    let flow = try flow(path, width: width, drain: drain)
                    var time = 0.0
                    while time < flow.lifetime + 0.5 {
                        let frame = flow.frame(at: time)
                        assertValid(frame, "\(path) \(drain) \(width) @\(time)")
                        XCTAssertEqual(frame.gathered, 0)
                        XCTAssertFalse(frame.dropped)
                        // No capsule reaches over the path end with a radius.
                        let end = flow.course.sample(at: flow.course.length).position
                        for c in frame.capsules {
                            for p in [c.a, c.b] where simd_distance(SIMD2(p.x, p.y), end) < 0.01 {
                                XCTAssertLessThan(p.z, 0.01, "\(path) \(drain) @\(time)")
                            }
                        }
                        time += 0.07
                    }
                }
            }
        }
    }

    func testNothingIsLeftAtTheLifetimeAndTheMassRunsOutSmoothly() throws {
        for path in Flow.TestPath.allCases {
            for drain in variants {
                let flow = try flow(path, drain: drain)
                XCTAssertEqual(flow.lifetime, flow.collected)
                XCTAssertTrue(flow.frame(at: flow.lifetime).capsules.isEmpty, "\(path)")
                // The last stretch: what is left is thin and shrinking.
                let before = mass(flow.frame(at: flow.lifetime - 0.02))
                let earlier = mass(flow.frame(at: flow.lifetime - 0.5))
                XCTAssertLessThan(before, 0.05 * max(earlier, 1) + 1.0, "\(path) \(drain)")
            }
        }
    }

    func testTheMassChangesWithoutJumps() throws {
        for path in Flow.TestPath.allCases {
            for drain in variants.map({ Optional($0) }) + [nil] {
                let flow = try flow(path, drain: drain)
                var peak: Float = 0
                var previous = mass(flow.frame(at: 0))
                var jump: Float = 0
                var time = 1.0 / 240
                while time < flow.lifetime - 1.0 / 240 {
                    let value = mass(flow.frame(at: time))
                    jump = max(jump, abs(value - previous))
                    peak = max(peak, value)
                    previous = value
                    time += 1.0 / 240
                }
                // The mass at the very end: a drain falls to nothing, which is the
                // last step of the sweep.
                XCTAssertLessThan(jump, 0.03 * peak, "\(path) \(String(describing: drain))")
            }
        }
    }

    func testTheBodyBeforeTheIntakeIsUnchanged() throws {
        // Early in the flow, while the head is far from the intake, a drain and the
        // shrinking end give the same body.
        let plain = try flow(.sCurve)
        for drain in variants {
            let drained = try flow(.sCurve, drain: drain)
            let time = WSSSlimeFlow.emergence + 2
            XCTAssertEqual(drained.frame(at: time).capsules, plain.frame(at: time).capsules)
        }
    }

    func testShortPathsAndWideSlimeStayFiniteAndRunOut() throws {
        for drain in variants {
            for width in [8, 24, 80] as [Float] {
                for length in [30, 220, 600] as [Float] {
                    let flow = try flow(.short, width: width, length: length, drain: drain)
                    var time = 0.0
                    while time <= flow.lifetime {
                        assertValid(flow.frame(at: time), "short \(drain) \(width) \(length)")
                        time += 0.05
                    }
                    XCTAssertTrue(flow.frame(at: flow.lifetime).capsules.isEmpty)
                }
            }
        }
    }

    func testPerspectiveScalesTheIntakeWithTheBody() throws {
        for drain in variants {
            for (start, end) in [(100, 25), (25, 100), (200, 10), (10, 200)] as [(Float, Float)] {
                for path in [Flow.TestPath.straight, .sCurve, .tightTurn] {
                    let flow = try flow(
                        path, drain: drain, perspective: perspective(start, end))
                    var time = 0.0
                    while time <= flow.lifetime {
                        let frame = flow.frame(at: time)
                        assertValid(frame, "perspective \(start) \(end) \(path) @\(time)")
                        time += 0.1
                    }
                    XCTAssertTrue(flow.frame(at: flow.lifetime).capsules.isEmpty)
                }
            }
        }
    }

    func testReverseDirectionTapersAtTheEndOfTheMaterialPath() throws {
        var path = Flow.TestPath.sCurve.path
        path.direction = .reverse
        let course = try Flow.Course(
            path: path, region: Flow.TestPath.region, canvasHeight: Flow.TestPath.canvas.y)
        for drain in variants {
            var flow = Flow(course: course)
            flow.parameters.drain = drain
            let end = course.sample(at: course.length).position
            var time = 0.0
            while time <= flow.lifetime {
                let frame = flow.frame(at: time)
                assertValid(frame, "reverse \(drain) @\(time)")
                for c in frame.capsules {
                    for p in [c.a, c.b] where simd_distance(SIMD2(p.x, p.y), end) < 0.01 {
                        XCTAssertLessThan(p.z, 0.01)
                    }
                }
                time += 0.1
            }
        }
    }

    func testFramesAreDeterministic() throws {
        for drain in variants {
            let a = try flow(.sCurve, drain: drain, perspective: perspective(150, 40))
            let b = try flow(.sCurve, drain: drain, perspective: perspective(150, 40))
            for time in stride(from: 0.0, through: a.lifetime, by: 0.37) {
                XCTAssertEqual(a.frame(at: time), b.frame(at: time))
                XCTAssertEqual(a.frame(at: time), a.frame(at: time))
            }
        }
    }

    // MARK: Lifetime, budget and emission

    func testDrainDropsOnlyTheContractionFromTheLifetime() throws {
        let plain = try flow(.straight)
        let drained = try flow(.straight, drain: variants[0])
        XCTAssertEqual(plain.lifetime - drained.lifetime, WSSSlimeFlow.shrinking, accuracy: 1e-9)
        XCTAssertEqual(drained.active, drained.lifetime)
        XCTAssertEqual(drained.budgetWindow, drained.lifetime)
        XCTAssertEqual(drained.cycle, drained.lifetime + WSSSlimeFlow.pause, accuracy: 1e-9)
        XCTAssertEqual(drained.arrival, plain.arrival)
        XCTAssertEqual(drained.collected, plain.collected)
    }

    func testShrinkAndDripKeepTheirLifetimeBudgetAndGeometry() throws {
        for end in [Configuration.FlowEnd.shrink, .drip] {
            let plain = layer(end)
            var changed = plain
            changed.configuration.drainIntake = 7
            XCTAssertNil(try plain.flow(canvasHeight: 480).parameters.drain)
            XCTAssertNil(try changed.flow(canvasHeight: 480).parameters.drain)
            let a = try plain.flow(canvasHeight: 480)
            let b = try changed.flow(canvasHeight: 480)
            XCTAssertEqual(a.lifetime, b.lifetime)
            XCTAssertEqual(a.budgetWindow, b.budgetWindow)
            XCTAssertEqual(try plain.flowCapacity(), try changed.flowCapacity())
            for second in 0..<24 {
                XCTAssertEqual(
                    try plain.flowFrames(at: Double(second), canvasHeight: 480),
                    try changed.flowFrames(at: Double(second), canvasHeight: 480))
            }
        }
        // And the shrinking lifetime is longer by the contraction.
        let shrinking = try layer(.shrink).flow(canvasHeight: 480)
        let draining = try layer(.drain).flow(canvasHeight: 480)
        XCTAssertEqual(shrinking.lifetime - draining.lifetime, Flow.shrinking, accuracy: 1e-9)
        XCTAssertLessThanOrEqual(
            try layer(.drain).flowCapacity(), try layer(.shrink).flowCapacity())
    }

    func testEmissionKeepsItsTimesAndTheBudgetStaysWithinTheLimits() throws {
        for intake in [1, 2, 6, 8] as [Float] {
            let layer = layer(.drain, interval: 1.3) {
                $0.segmentLength = 340
                $0.flowSpeed = 170
                $0.drainIntake = intake
            }
            let capacity = try layer.flowCapacity()
            XCTAssertLessThanOrEqual(capacity, Flow.maximumPerSource)
            var most = 0
            for step in 0..<400 {
                let frames = try layer.flowFrames(at: Double(step) * 0.1, canvasHeight: 480)
                most = max(most, frames.count)
                XCTAssertLessThanOrEqual(frames.count, capacity)
                for frame in frames { assertValid(frame, "emission \(intake) @\(step)") }
            }
            XCTAssertGreaterThan(most, 1)
        }
    }

    // MARK: Format

    private func json(_ layer: WSSSlimeLayer) throws -> String {
        String(
            decoding: try JSONEncoder().encode(WSSSceneDocumentV1.Layer(content: .slime(layer))),
            as: UTF8.self)
    }

    private func decoded(_ text: String) throws -> WSSSlimeLayer {
        let node = try JSONDecoder().decode(WSSSceneDocumentV1.Layer.self, from: Data(text.utf8))
        guard case .slime(let layer) = node.content else {
            throw WSSDocumentError.invalid("not slime")
        }
        return layer
    }

    func testDefaultsAndTheStoredForm() throws {
        XCTAssertEqual(Configuration.defaultDrainIntake, 2)
        XCTAssertEqual(Configuration().drainIntake, 2)
        XCTAssertEqual(Configuration.FlowValue.drainIntake.range, 1...8)
        var value = layer(.shrink)
        // Existing projects: nothing of the drain is written.
        XCTAssertFalse(try json(value).contains("drain"))
        value.configuration.flowEnd = .drip
        XCTAssertFalse(try json(value).contains("drain"))
        value.configuration.flowEnd = .drain
        XCTAssertTrue(try json(value).contains("\"flowEnd\":\"drain\""))
        // The default intake is not written; any other value is.
        XCTAssertFalse(try json(value).contains("drainIntake"))
        value.configuration.drainIntake = 6
        XCTAssertTrue(try json(value).contains("\"drainIntake\":6"))
        for mode in Configuration.Mode.allCases {
            value.configuration.mode = mode
            XCTAssertEqual(try decoded(try json(value)), value, mode.rawValue)
        }
        // The intake is kept while another end is chosen, and has no effect there.
        value.configuration.mode = .surfaceFlow
        value.configuration.flowEnd = .shrink
        XCTAssertEqual(try decoded(try json(value)).configuration.drainIntake, 6)
        XCTAssertNil(try value.flow(canvasHeight: 480).parameters.drain)
        value.configuration.flowEnd = .drain
        XCTAssertEqual(try value.flow(canvasHeight: 480).parameters.drain, Drain(intake: 6))
    }

    func testIntakeLimitsAndInvalidValues() throws {
        var value = layer(.drain)
        for intake in [1, 2, 6, 8] as [Float] {
            value.configuration.drainIntake = intake
            XCTAssertEqual(try decoded(try json(value)).configuration.drainIntake, intake)
        }
        for bad in [0.99, 0, -1, 8.01, 100, Float.nan, Float.infinity] as [Float] {
            value.configuration.drainIntake = bad
            XCTAssertThrowsError(try json(value), "\(bad)")
        }
        value.configuration.drainIntake = 2
        let text = try json(value).replacingOccurrences(
            of: "\"flowEnd\":\"drain\"", with: "\"flowEnd\":\"drain\",\"drainIntake\":9")
        XCTAssertThrowsError(try decoded(text))
        XCTAssertThrowsError(
            try decoded(
                try json(value).replacingOccurrences(of: "\"drain\"", with: "\"puddle\"")))
    }

    func testReviewWallpaperLoadsRoundtripsAndIsLocalized() throws {
        let model = try fixture()
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: model.encoded()), model)
        XCTAssertEqual(model.layers.count, 11)
        XCTAssertNoThrow(try model.scene().validate())
        var intakes: [Float] = []
        for layer in model.layers {
            if case .slime(let slime) = layer.content {
                XCTAssertEqual(slime.configuration.flowEnd, .drain)
                intakes.append(slime.configuration.drainIntake)
            }
        }
        XCTAssertEqual(intakes.count, 9)
        XCTAssertEqual(intakes.filter { $0 == 6 }.count, 2)
        XCTAssertEqual(intakes.filter { $0 == 2 }.count, 7)
        for key in ["drain", "drainIntake", "drainHelp"] {
            let full = "editor.slime." + key
            let german = Localization.string(key: full, language: "de")
            XCTAssertNotEqual(german, full)
            XCTAssertNotEqual(Localization.string(key: full, language: "en"), full)
            XCTAssertNotEqual(german, Localization.string(key: full, language: "en"))
        }
    }

    // MARK: Rendering

    private func device() throws -> MTLDevice { try WSSStaticTests().device() }

    func testReviewWallpaperRendersEveryTimeAndRestingViewsAreValid() throws {
        let model = try fixture()
        let device = try device()
        let resources = try WSSStaticResources(
            scene: model.scene(), assets: model.assetSource(root: Self.fixtureRoot),
            device: device)
        let context = WSSStormLightingRenderContext(device: device)
        for time in [0.5, 4, 8, 12, 20] as [Double] {
            let pixels = try WSSStormLightingRenderTests().render(
                resources, time: time, context: context, width: 640, height: 360
            ).0
            XCTAssertEqual(pixels.count, 640 * 360 * 4)
        }
        // The static editing view and the library preview use resting segments.
        for resting in [resources.restingSlimeFlow()] {
            for layer in resting.scene.layers {
                guard case .slime(let slime) = layer else { continue }
                for frame in try slime.flowFrames(at: 3, canvasHeight: 720) {
                    assertValid(frame, "resting")
                }
            }
            _ = try WSSStormLightingRenderTests().render(
                resting, time: 0, context: context, width: 640, height: 360)
        }
    }

    func testNothingRemainsAtTheDrainAfterTheSegmentHasRunOut() throws {
        let device = try device()
        let context = WSSStormLightingRenderContext(device: device)
        let floor = WSSAssetID(value: "floor")
        let assets = WSSStaticTests.Assets(values: [
            floor: WSSImageAsset(width: 1, height: 1, payload: .rgba8(Data([90, 120, 100, 255])))
        ])
        func scene(_ slime: WSSSlimeLayer?) -> WSSScene {
            var layers: [WSSSceneLayer] = [
                .image(
                    .init(
                        asset: floor,
                        transform: .init(center: SIMD2(320, 240), size: SIMD2(640, 480))))
            ]
            if let slime { layers.append(.slime(slime)) }
            return WSSScene(width: 640, height: 480, layers: layers)
        }
        let bare = try WSSStaticResources(scene: scene(nil), assets: assets, device: device)
        for refraction in [false, true] {
            for intake in [1, 2, 6, 8] as [Float] {
                let layer = layer(.drain, interval: 40) {
                    $0.refraction = refraction
                    $0.drainIntake = intake
                }
                let flowing = try WSSStaticResources(
                    scene: scene(layer), assets: assets, device: device)
                let flow = try layer.flow(canvasHeight: 480)
                let during = try WSSStormLightingRenderTests().render(
                    flowing, time: 3, context: context, width: 640, height: 480
                ).0
                let empty = try WSSStormLightingRenderTests().render(
                    bare, time: 3, context: context, width: 640, height: 480
                ).0
                XCTAssertNotEqual(during, empty, "the segment is visible at 3 s")
                for time in [flow.lifetime + 0.001, flow.lifetime + 1, flow.lifetime + 5] {
                    let after = try WSSStormLightingRenderTests().render(
                        flowing, time: time, context: context, width: 640, height: 480
                    ).0
                    XCTAssertEqual(
                        after, empty, "residue, intake \(intake), refraction \(refraction)")
                }
            }
        }
    }

    // MARK: Editor

    func testChoosingTheEndIsUndoableDuplicableAndSavedAndReopened() async throws {
        try await withDocument { document, id, loaded in
            let original = try XCTUnwrap(document.slimeLayer(id))
            XCTAssertEqual(original.configuration.flowEnd, .drain)
            XCTAssertEqual(original.configuration.drainIntake, 2)
            try document.changeSlime(id, name: "Intake") { $0.configuration.drainIntake = 6 }
            XCTAssertEqual(document.slimeLayer(id)?.configuration.drainIntake, 6)
            document.undoManager.undo()
            XCTAssertEqual(document.slimeLayer(id)?.configuration.drainIntake, 2)
            document.undoManager.redo()
            XCTAssertEqual(document.slimeLayer(id)?.configuration.drainIntake, 6)
            // Every change of the end keeps the intake and is undoable.
            for end in [Configuration.FlowEnd.drip, .shrink, .drain] {
                try document.changeSlime(id, name: "End") { $0.configuration.flowEnd = end }
                XCTAssertEqual(document.slimeLayer(id)?.configuration.flowEnd, end)
                XCTAssertEqual(document.slimeLayer(id)?.configuration.drainIntake, 6)
            }
            document.undoManager.undo()
            XCTAssertEqual(document.slimeLayer(id)?.configuration.flowEnd, .shrink)
            document.undoManager.redo()
            // Values outside the range are rejected and leave the last valid state.
            let before = document.slimeLayer(id)
            for bad in [0.5, 8.5] as [Float] {
                XCTAssertThrowsError(
                    try document.changeSlime(id, name: "Intake") {
                        $0.configuration.drainIntake = bad
                    })
                XCTAssertEqual(document.slimeLayer(id), before)
            }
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
        // The first slime layer follows the two images.
        let firstSlime = try XCTUnwrap(
            document.identity.layers.first { document.slimeLayer($0.id) != nil })
        try await body(document, firstSlime.id, loaded)
        document.close()
        await document.waitForDraftCleanup()
        try await fixtures.tearDown()
    }
}
