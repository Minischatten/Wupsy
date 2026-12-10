import AppKit
import XCTest
import simd

@testable import Wupsy

/// Surface flow as the third mode of the Slime layer.
@MainActor final class WSSSlimeSurfaceFlowTests: XCTestCase {
    private typealias Configuration = WSSSlimeConfiguration
    private static let name = "WSS-Slime-Surface-Flow-v1"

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

    private func canvas() -> WSSSceneDocumentV1.Canvas {
        try! JSONDecoder().decode(
            WSSSceneDocumentV1.Canvas.self, from: Data(#"{"width":640,"height":360}"#.utf8))
    }

    private func layer() -> WSSSlimeLayer {
        var layer = WSSSlimeLayer(transform: .init(center: [320, 280], size: [32, 32]))
        layer.configuration.mode = .surfaceFlow
        layer.prepareSurfaceFlow(canvas: canvas())
        return layer
    }

    private func json(_ layer: WSSSlimeLayer) throws -> [String: Any] {
        let data = try JSONEncoder().encode(
            WSSSceneDocumentV1.Layer(content: .slime(layer)))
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

    private func resources(_ model: WSSSceneDocumentV1) throws -> WSSStaticResources {
        try WSSStaticResources(
            scene: model.scene(), assets: WSSStaticTests.Assets(values: [:]),
            device: WSSStaticTests().device())
    }

    private func render(_ resources: WSSStaticResources, _ time: Double) throws -> Data {
        try WSSStormLightingRenderTests().render(resources, time: time, width: 640, height: 360).0
    }

    private func lit(_ frame: Data) -> Int {
        let background = [UInt8](frame.prefix(4))
        return stride(from: 0, to: frame.count, by: 4).reduce(0) { count, i in
            count + ((0..<3).contains { abs(Int(frame[i + $0]) - Int(background[$0])) > 6 } ? 1 : 0)
        }
    }

    // MARK: Format

    func testFirstSwitchCreatesAStraightOpenPathInTheCanvas() throws {
        let value = layer()
        XCTAssertEqual(value.flowRegion, .init(x: 0, y: 0, width: 640, height: 360))
        XCTAssertEqual(value.path, .editorDefault)
        XCTAssertEqual(value.path?.anchors.count, 2)
        XCTAssertEqual(value.path?.closed, false)
        let c = value.configuration
        XCTAssertEqual(
            [c.flowSpeed, c.flowWidth, c.segmentLength, c.headBulge, c.tailTaper, c.irregularity],
            [60, 24, 220, 1.35, 0.6, 0.25])
        // Preparing again keeps an edited path and rectangle.
        var edited = value
        edited.path?.direction = .reverse
        edited.flowRegion = .init(x: 10, y: 20, width: 100, height: 80)
        let before = edited
        edited.prepareSurfaceFlow(canvas: canvas())
        XCTAssertEqual(edited, before)
    }

    func testRoundTripOmitsDefaultsAndKeepsFlowSettingsInEveryMode() throws {
        let plain = WSSSlimeLayer(transform: .init(center: [320, 280], size: [32, 32]))
        let stored = try json(plain)
        XCTAssertNil(stored["region"])
        XCTAssertNil(stored["path"])
        let keys = try XCTUnwrap(stored["slime"] as? [String: Any]).keys
        XCTAssertTrue(
            Set(keys).isDisjoint(with: Configuration.FlowValue.allCases.map(\.rawValue)))

        var value = layer()
        XCTAssertEqual(try decode(try json(value)), value)
        let defaults = try XCTUnwrap(try json(value)["slime"] as? [String: Any]).keys
        XCTAssertTrue(
            Set(defaults).isDisjoint(with: Configuration.FlowValue.allCases.map(\.rawValue)))
        value.configuration.flowSpeed = 0
        value.configuration.flowWidth = 40
        value.configuration.segmentLength = 600
        value.configuration.headBulge = 2
        value.configuration.tailTaper = 0
        value.configuration.irregularity = 1
        for mode in Configuration.Mode.allCases {
            value.configuration.mode = mode
            XCTAssertEqual(try decode(try json(value)), value, mode.rawValue)
        }
        let model = try fixture()
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: model.encoded()), model)
        XCTAssertEqual(model.layers.count, 5)
        XCTAssertNoThrow(try model.scene().validate())
    }

    func testStrictValidation() throws {
        let valid = try json(layer())
        func rejects(_ change: (inout [String: Any]) -> Void, _ note: String) {
            var object = valid
            change(&object)
            XCTAssertThrowsError(try decode(object), note)
        }
        func slime(_ key: String, _ value: Any) -> (inout [String: Any]) -> Void {
            { object in
                var inner = object["slime"] as! [String: Any]
                inner[key] = value
                object["slime"] = inner
            }
        }
        func path(_ key: String, _ value: Any) -> (inout [String: Any]) -> Void {
            { object in
                var inner = object["path"] as! [String: Any]
                inner[key] = value
                object["path"] = inner
            }
        }
        rejects({ $0["path"] = nil }, "flow without path")
        rejects({ $0["region"] = nil }, "flow without rectangle")
        rejects({ $0["path"] = NSNull() }, "null path")
        rejects({ $0["staff"] = [:] }, "unknown layer field")
        rejects(path("closed", true), "closed path")
        rejects(path("enabled", false), "disabled path")
        rejects({ $0["region"] = ["x": 0, "y": 0, "width": 0, "height": 10] }, "empty rectangle")
        rejects(slime("flowDepth", 1), "unknown setting")
        rejects(slime("flowSpeed", NSNull()), "null setting")
        for (key, values) in [
            ("flowSpeed", [-1, 0.5, 0.999, 601]), ("flowWidth", [5.9, 97]),
            ("segmentLength", [23, 2001]), ("headBulge", [0.9, 2.1]),
            ("tailTaper", [-0.1, 1.1]), ("irregularity", [-0.1, 1.1]),
        ] {
            for value in values { rejects(slime(key, value), "\(key) \(value)") }
        }
        for (key, value) in [("flowSpeed", 0), ("flowSpeed", 1), ("flowSpeed", 600)] {
            var object = valid
            slime(key, value)(&object)
            XCTAssertNoThrow(try decode(object), "\(key) \(value)")
        }
        var slow = Configuration()
        slow.flowSpeed = 0.5
        XCTAssertThrowsError(try slow.validate()) {
            let error = $0 as? WSSSlimeTimingError
            XCTAssertNotNil(error)
            XCTAssertNotEqual(error?.localized(language: "de"), error?.localized(language: "en"))
        }
    }

    // MARK: Time

    /// The only visible segment, or nothing visible.
    private func single(_ layer: WSSSlimeLayer, _ time: Double) throws -> WSSSlimeFlow.Frame {
        let frames = try layer.flowFrames(at: time, canvasHeight: 360)
        XCTAssertLessThanOrEqual(frames.count, 1)
        return frames.first
            ?? .init(capsules: [], visibility: 0, head: 0, tail: 0, gathered: 0)
    }

    func testMotionFollowsSceneTimeAndStaysBounded() throws {
        var value = layer()
        let flow = try value.flow(canvasHeight: 360)
        XCTAssertEqual(
            flow.cycle,
            WSSSlimeFlow.emergence + Double((flow.course.length + 220) / 60)
                + WSSSlimeFlow.shrinking + WSSSlimeFlow.pause, accuracy: 0.001)
        XCTAssertEqual(try single(value, 0).visibility, 0)
        let moving = try single(value, 3)
        XCTAssertEqual(moving.head, 60 * 2.2, accuracy: 0.001)
        XCTAssertEqual(try single(value, 3), moving)
        value.configuration.cycleOffset = 0.5
        // The offset advances the schedule by that fraction of the flow cycle.
        XCTAssertEqual(
            try single(value, 0),
            flow.frame(at: flow.cycle / 2))
        XCTAssertEqual(
            try single(value, 3 + flow.cycle / 2).head, moving.head,
            accuracy: 0.001)
        // The settings of the falling shapes do not reach surface flow.
        value.configuration.cycleOffset = 0
        value.configuration.speed = 0
        value.configuration.spawnRegion = .rectangle
        value.configuration.distance = 4000
        value.configuration.dropSize = 38
        XCTAssertEqual(try single(value, 3), moving)
        XCTAssertTrue(value.isAnimated)
        XCTAssertEqual(try value.fallingCapacity(transform: value.nativeTransform()), 0)

        value.configuration.flowSpeed = Configuration.minimumFlowSpeed
        value.configuration.segmentLength = 2000
        XCTAssertLessThan(try value.flow(canvasHeight: 360).cycle, 3000)
    }

    func testSpeedZeroShowsOneRestingSegment() throws {
        var value = layer()
        value.configuration.flowSpeed = 0
        value.configuration.cycleOffset = 0.7
        XCTAssertFalse(value.isAnimated)
        let rest = try single(value, 0)
        XCTAssertEqual(try single(value, 12345.6), rest)
        XCTAssertEqual(rest.visibility, 1)
        XCTAssertEqual(rest.gathered, 0)
        let length = try value.flow(canvasHeight: 360).course.length
        XCTAssertEqual((rest.head + rest.tail) / 2, length / 2, accuracy: 0.001)
        XCTAssertEqual(rest.head - rest.tail, 220, accuracy: 0.001)
        // A segment longer than the path covers it.
        value.configuration.segmentLength = 2000
        let covered = try single(value, 0)
        XCTAssertEqual(covered.tail, 0)
        XCTAssertEqual(covered.head, length)
        XCTAssertTrue(
            covered.capsules.allSatisfy { $0.a.x.isFinite && $0.a.z.isFinite && $0.b.z >= 0 })
    }

    // MARK: Rendering and resources

    func testSceneRenderingStillPoseThumbnailAndStaticCanvas() throws {
        let model = try fixture()
        let prepared = try resources(model)
        XCTAssertNotNil(prepared.slimeFlow)
        XCTAssertTrue(prepared.scene.isAnimated)
        let start = try render(prepared, 0)
        let later = try render(prepared, 3.1)
        XCTAssertNotEqual(start, later)
        XCTAssertGreaterThan(lit(later), 3000)
        XCTAssertEqual(try render(prepared, 3.1), later)

        let resting = prepared.restingSlimeFlow()
        XCTAssertTrue(resting.sharesPreparedResources(with: prepared))
        XCTAssertFalse(resting.scene.isAnimated)
        XCTAssertGreaterThan(lit(try render(resting, 0)), 8000)
        XCTAssertEqual(try render(resting, 0), try render(resting, 9))
        let canvas = try resources(WSSStaticComposition.model(model))
        XCTAssertEqual(try render(canvas, 0), try render(resting, 0))
        let thumbnail = try WSSLibraryThumbnail.render(prepared, maxPixel: 480)
        let bitmap = try XCTUnwrap(
            thumbnail.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        var colored = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 3) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 3) {
                let color = try XCTUnwrap(bitmap.colorAt(x: x, y: y))
                if color.greenComponent > 0.12 || color.redComponent > 0.12 { colored += 1 }
            }
        }
        XCTAssertGreaterThan(colored, 100)
    }

    func testEveryLayerAndMaterialSettingReachesTheImage() throws {
        let model = try fixture()
        let base = try render(try resources(model), 3.1)
        for index in model.layers.indices {
            var hidden = model
            guard case .slime(var layer) = hidden.layers[index].content else { return XCTFail() }
            layer.visible = false
            hidden.layers[index].content = .slime(layer)
            XCTAssertNotEqual(try render(try resources(hidden), 3.1), base, "layer \(index)")
        }
        let changes: [(String, (inout Configuration) -> Void)] = [
            ("color", { $0.color = .init(red: 0.9, green: 0.9, blue: 0.1) }),
            ("reflection", { $0.reflectionColor = .init(red: 1, green: 0, blue: 0) }),
            ("opacity", { $0.opacity = 0.3 }), ("gloss", { $0.gloss = 0 }),
            ("width", { $0.flowWidth = 60 }), ("length", { $0.segmentLength = 80 }),
            ("head", { $0.headBulge = 2 }), ("taper", { $0.tailTaper = 0 }),
            ("irregularity", { $0.irregularity = 1 }), ("speed", { $0.flowSpeed = 200 }),
        ]
        let still = try resources(model)
        for (name, change) in changes {
            var edited = model
            for index in edited.layers.indices {
                guard case .slime(var layer) = edited.layers[index].content else { continue }
                change(&layer.configuration)
                edited.layers[index].content = .slime(layer)
            }
            // Parameter changes reuse everything already prepared.
            let updated = try XCTUnwrap(
                try still.updatingTransforms(from: model, to: edited), name)
            XCTAssertTrue(updated.sharesPreparedResources(with: still), name)
            XCTAssertNotNil(updated.slimeFlow)
            let image = try render(updated, 3.1)
            XCTAssertNotEqual(image, base, name)
            XCTAssertEqual(image, try render(try resources(edited), 3.1), name)
        }
    }

    func testFirstSwitchToSurfaceFlowAddsOnlyItsPipeline() throws {
        var model = try fixture()
        var falling = model
        for index in falling.layers.indices {
            guard case .slime(var layer) = falling.layers[index].content else { continue }
            layer.configuration.mode = .directDrop
            falling.layers[index].content = .slime(layer)
        }
        let first = try resources(falling)
        XCTAssertNil(first.slimeFlow)
        let switched = try XCTUnwrap(try first.updatingTransforms(from: falling, to: model))
        XCTAssertNotNil(switched.slimeFlow)
        XCTAssertTrue(switched.sharesPreparedResources(with: first))
        XCTAssertEqual(try render(switched, 3.1), try render(try resources(model), 3.1))
        guard case .slime(var layer) = model.layers[0].content else { return XCTFail() }
        layer.path?.direction = .reverse
        model.layers[0].content = .slime(layer)
        XCTAssertNotNil(try switched.updatingTransforms(from: try fixture(), to: model))
    }

    // MARK: Editor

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
        // These tests work on the first layer; opening selects the front one.
        document.select(.layer(document.identity.layers[0].id))
        try await body(document, document.identity.layers[0].id, loaded)
        document.close()
        await document.waitForDraftCleanup()
        try await fixtures.tearDown()
    }

    func testModeSwitchKeepsEverySettingAndThePath() async throws {
        try await withDocument { document, _, _ in
            try document.addSlime()
            let id = try XCTUnwrap(document.identity.layers.last?.id)
            try document.changeSlime(id, name: "Setup") {
                $0.configuration.width = 30
                $0.configuration.length = 200
                $0.configuration.dropSize = 25
                $0.configuration.distance = 300
                $0.configuration.direction = 160
                $0.configuration.speed = 1.5
                $0.configuration.extraWait = 4
                $0.configuration.sizeVariation = 0.2
                $0.configuration.spawnRegion = .rectangle
                $0.configuration.regionWidth = 90
            }
            let falling = try XCTUnwrap(document.slimeLayer(id))
            XCTAssertNil(falling.path)
            XCTAssertNil(document.pathLayer(id))

            try document.changeSlimeMode(id, to: .surfaceFlow)
            var flowing = try XCTUnwrap(document.slimeLayer(id))
            let canvas = document.state.workingModel.canvas
            XCTAssertEqual(flowing.flowRegion?.width, Float(canvas.width))
            XCTAssertEqual(flowing.path, .editorDefault)
            XCTAssertNotNil(document.pathLayer(id))
            var expected = falling.configuration
            expected.mode = .surfaceFlow
            XCTAssertEqual(flowing.configuration, expected)
            XCTAssertEqual(flowing.transform, falling.transform)
            try document.changeSlime(id, name: "Flow") {
                $0.configuration.flowSpeed = 90
                $0.configuration.irregularity = 0.8
            }
            try document.changeMusicNotesPath(id, name: "Direction") { $0?.direction = .reverse }
            flowing = try XCTUnwrap(document.slimeLayer(id))

            try document.changeSlimeMode(id, to: .directDrop)
            XCTAssertNil(document.pathLayer(id))
            XCTAssertEqual(document.slimeLayer(id)?.path, flowing.path)
            try document.changeSlimeMode(id, to: .hangingThread)
            try document.changeSlimeMode(id, to: .surfaceFlow)
            XCTAssertEqual(document.slimeLayer(id), flowing)

            document.undoManager.undo()
            XCTAssertEqual(document.slimeLayer(id)?.configuration.mode, .hangingThread)
            document.undoManager.redo()
            XCTAssertEqual(document.slimeLayer(id), flowing)
        }
    }

    func testSharedPathEditingOnSlime() async throws {
        try await withDocument { document, id, _ in
            let original = try XCTUnwrap(document.slimeLayer(id))
            let path = try XCTUnwrap(original.path)
            XCTAssertEqual(document.pathLayer(id)?.pathTemplates, [.straightPath, .openArc])
            XCTAssertThrowsError(
                try document.changeMusicNotesPath(id, name: "Closed") {
                    try $0?.setClosed(true, in: original.region)
                }
            ) { XCTAssertEqual($0 as? WSSSceneError, .invalid("slime path type")) }
            XCTAssertThrowsError(
                try document.applyMusicNotesPathTemplate(.ellipsePath, layer: id))
            XCTAssertEqual(document.slimeLayer(id), original)
            XCTAssertFalse(document.undoManager.canUndo)

            document.beginMusicNotesPathEditing(id)
            XCTAssertEqual(document.musicNotesPathEditLayer, id)
            try document.insertMusicNotesPathAnchor(segment: 0, fraction: 0.5)
            XCTAssertEqual(document.slimeLayer(id)?.path?.anchors.count, path.anchors.count + 1)
            XCTAssertTrue(document.beginMusicNotesPathGesture(.anchor(1)))
            document.dragMusicNotesPath(by: SIMD2(0.02, -0.1))
            document.finishMusicNotesPathGesture()
            try document.smoothMusicNotesPathAnchor(on: id)
            let edited = try XCTUnwrap(document.slimeLayer(id))
            XCTAssertNotEqual(edited.path, path)
            XCTAssertTrue(document.beginMusicNotesPathGesture(.anchor(0)))
            document.dragMusicNotesPath(by: SIMD2(0.05, 0))
            XCTAssertTrue(document.cancelTransformInteraction())
            XCTAssertEqual(document.slimeLayer(id), edited)
            try document.removeMusicNotesPathAnchor()
            document.musicNotesPathAnchor = 1
            try document.removeMusicNotesPathAnchor()
            XCTAssertEqual(document.slimeLayer(id)?.path?.anchors.count, path.anchors.count)
            try document.applyMusicNotesPathTemplate(.straightPath, layer: id)
            XCTAssertEqual(
                document.slimeLayer(id)?.path?.anchors,
                original.path.map { _ in
                    WSSMusicNotesPath.editorDefault.anchors
                })
            // Leaving the mode ends path editing.
            try document.changeSlimeMode(id, to: .directDrop)
            XCTAssertNil(document.musicNotesPathEditLayer)
            while document.undoManager.canUndo { document.undoManager.undo() }
            XCTAssertEqual(document.slimeLayer(id), original)
        }
    }

    func testMovementRectangleMovesAndResizesWithUndoAndSave() async throws {
        try await withDocument { document, id, loaded in
            let original = try XCTUnwrap(document.slimeLayer(id))
            let region = try XCTUnwrap(original.flowRegion)
            let native = document.workingScene.layers[0]
            // The round handle turns the path; the rectangle itself stays upright.
            XCTAssertTrue(native.allowsCanvasRotation)
            XCTAssertTrue(native.allowsCanvasEdgeScaling)
            XCTAssertFalse(native.isSpawnRectangle)
            XCTAssertEqual(
                native.canvasTransform?.center,
                SIMD2(region.x + region.width / 2, region.y + region.height / 2))
            XCTAssertNotNil(document.transformHelp(for: .layer(id)))
            XCTAssertTrue(document.beginCanvasTransform(id, kind: .rotate))
            document.endCanvasTransform(cancel: true)
            XCTAssertEqual(document.slimeLayer(id), original)

            var transform = original.editingTransform
            XCTAssertTrue(document.beginCanvasTransform(id, kind: .move))
            transform.center = [transform.center[0] + 30, transform.center[1] - 20]
            try document.updateCanvasTransform(transform)
            document.endCanvasTransform()
            var moved = try XCTUnwrap(document.slimeLayer(id))
            XCTAssertEqual(moved.flowRegion?.x, region.x + 30)
            XCTAssertEqual(moved.flowRegion?.y, region.y - 20)
            XCTAssertEqual(moved.flowRegion?.width, region.width)
            XCTAssertEqual(moved.transform, original.transform)
            XCTAssertEqual(moved.path, original.path)

            XCTAssertTrue(document.beginCanvasTransform(id, kind: .scaleEdge(1)))
            var wider = moved.editingTransform
            wider.size = [wider.size[0] + 100, wider.size[1]]
            wider.center = [wider.center[0] + 50, wider.center[1]]
            try document.updateCanvasTransform(wider)
            // An invalid rectangle keeps the last valid one.
            var invalid = wider
            invalid.size = [0, invalid.size[1]]
            XCTAssertThrowsError(try document.updateCanvasTransform(invalid))
            document.endCanvasTransform()
            moved = try XCTUnwrap(document.slimeLayer(id))
            XCTAssertEqual(moved.flowRegion?.width, region.width + 100)
            XCTAssertEqual(moved.flowRegion?.x, region.x + 30)

            let saved = await document.save()
            XCTAssertTrue(saved)
            let reopened = try await WSSEditorProjectLoader().load(loaded.handle.wallpaper)
            XCTAssertEqual(reopened.document, document.state.workingModel)
            document.undoManager.undo()
            document.undoManager.undo()
            XCTAssertEqual(document.slimeLayer(id), original)
        }
    }

    func testDuplicationCopiesTheWholeLayer() async throws {
        try await withDocument { document, id, _ in
            let original = try XCTUnwrap(document.slimeLayer(id))
            let count = document.identity.layers.count
            try await document.duplicateLayer(id)
            XCTAssertEqual(document.identity.layers.count, count + 1)
            let copy = try XCTUnwrap(document.selection?.layer)
            XCTAssertNotEqual(copy, id)
            XCTAssertEqual(document.slimeLayer(copy), original)
            try document.changeMusicNotesPath(copy, name: "Direction") { $0?.direction = .reverse }
            XCTAssertEqual(document.slimeLayer(id), original)
            document.undoManager.undo()
            document.undoManager.undo()
            XCTAssertEqual(document.identity.layers.count, count)
        }
    }

    func testRejectedFlowSpeedLeavesTheDocumentAndPausedPreviewFollowsEdits() async throws {
        try await withDocument { document, id, _ in
            let original = document.state.workingModel
            XCTAssertThrowsError(
                try document.changeSlime(id, name: "Speed") { $0.configuration.flowSpeed = 0.5 }
            ) { XCTAssertTrue($0 is WSSSlimeTimingError) }
            XCTAssertEqual(document.state.workingModel, original)
            XCTAssertFalse(document.undoManager.canUndo)
            for playing in [false, true] {
                document.playing = playing
                try document.changeSlime(id, name: "Width") {
                    $0.configuration.flowWidth = playing ? 44 : 36
                }
                await document.waitForPreview()
                XCTAssertTrue(document.previewIsCurrent)
                XCTAssertEqual(document.playing, playing)
                guard case .slime(let shown) = document.previewResources.scene.layers[0] else {
                    return XCTFail("slime layer expected")
                }
                XCTAssertEqual(shown, document.slimeLayer(id))
            }
        }
    }

    // MARK: Presentation

    func testSurfaceFlowPresentsOnScreen() async throws {
        let strict = ProcessInfo.processInfo.environment["WUPSY_REQUIRE_METAL_PRESENTATION"] == "1"
        guard let screen = NSScreen.main else {
            if strict { return XCTFail("No physical screen available") }
            throw XCTSkip("No screen available")
        }
        switch await MetalPresentationProbe.run(
            on: screen, scene: try fixture().scene(), sceneTime: 3.1)
        {
        case .confirmed: break
        case .failed(let reason): XCTFail(reason)
        case .notConfirmed:
            if strict {
                XCTFail("Surface flow Metal presentation was not confirmed")
            } else {
                throw XCTSkip("Surface flow Metal presentation was not confirmed")
            }
        }
    }
}
