import AppKit
import SwiftUI
import XCTest
import simd

@testable import Wupsy

/// Depth control of surface flow, shared with Music Notes.
@MainActor final class WSSSlimeDepthTests: XCTestCase {
    private typealias Configuration = WSSSlimeConfiguration
    private static let name = "WSS-Slime-Surface-Flow-Depth-v1"
    private static let target = UUID()
    private static let asset = WSSAssetID(value: "foreground")

    private static var fixtureRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Test-Wallpaper/" + name)
    }

    private func depth(
        _ changes: [(Float, WSSMusicNotesDepth.Side)] = [(35, .behind), (65, .inFront)],
        start: WSSMusicNotesDepth.Side = .inFront
    ) -> WSSMusicNotesDepth {
        var value = WSSMusicNotesDepth(target: Self.target)
        value.start = start
        value.changes = changes.map { .init(position: $0.0, side: $0.1) }
        return value
    }

    /// Surface flow in a 512 × 256 scene.
    private func layer(
        path: WSSSlimeFlow.TestPath? = nil, depth: WSSMusicNotesDepth?,
        change: (inout Configuration) -> Void = { _ in }
    ) -> WSSSlimeLayer {
        var layer = WSSSlimeLayer(transform: .init(center: [100, 100], size: [32, 32]))
        layer.configuration.mode = .surfaceFlow
        layer.configuration.flowSpeed = 100
        layer.configuration.segmentLength = 160
        layer.configuration.flowWidth = 22
        layer.configuration.opacity = 0.6
        change(&layer.configuration)
        layer.flowRegion = .init(x: 0, y: 0, width: 512, height: 256)
        var value = path?.path ?? .editorDefault
        if path == nil {
            value.anchors = [
                .init(position: [0.05, 0.5], incoming: [0.05, 0.5], outgoing: [0.35, 0.5]),
                .init(position: [0.95, 0.5], incoming: [0.65, 0.5], outgoing: [0.95, 0.5]),
            ]
        }
        layer.path = value
        layer.depth = depth
        return layer
    }

    /// The image covers the whole scene with this color and alpha.
    private func resources(
        _ slime: WSSSlimeLayer, alpha: UInt8, imageVisible: Bool = true,
        rotation: WSSImageRotation? = nil
    ) throws -> WSSStaticResources {
        var image = WSSImageLayer(
            asset: Self.asset,
            transform: .init(center: SIMD2(256, 128), size: SIMD2(512, 256)),
            depthID: Self.target)
        image.visible = imageVisible
        image.animation = rotation
        return try WSSStaticResources(
            scene: WSSScene(width: 512, height: 256, layers: [.image(image), .slime(slime)]),
            assets: WSSStaticTests.Assets(values: [
                Self.asset: WSSImageAsset(
                    width: 1, height: 1, payload: .rgba8(Data([0, 0, 200, alpha])))
            ]), device: WSSStaticTests().device())
    }

    private func render(_ resources: WSSStaticResources, _ time: Double) throws -> [UInt8] {
        [UInt8](
            try WSSStormLightingRenderTests().render(
                resources, time: time, width: 512, height: 256
            ).0)
    }

    private func differing(_ a: [UInt8], _ b: [UInt8], by limit: Int = 3) -> Int {
        stride(from: 0, to: a.count, by: 4).reduce(0) { count, i in
            count + ((0..<3).contains { abs(Int(a[i + $0]) - Int(b[i + $0])) > limit } ? 1 : 0)
        }
    }

    // MARK: Format and plan

    func testOptionalStrictStorageInEveryModeWithoutStaffLines() throws {
        func json(_ layer: WSSSlimeLayer) throws -> [String: Any] {
            let data = try JSONEncoder().encode(
                WSSSceneDocumentV1.Layer(content: .slime(layer)))
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        func decode(_ object: [String: Any]) throws -> WSSSlimeLayer {
            let node = try JSONDecoder().decode(
                WSSSceneDocumentV1.Layer.self,
                from: JSONSerialization.data(withJSONObject: object))
            guard case .slime(let layer) = node.content else {
                throw WSSDocumentError.invalid("not slime")
            }
            return layer
        }
        XCTAssertNil(try json(layer(depth: nil))["depth"])
        var value = layer(depth: depth())
        for mode in Configuration.Mode.allCases {
            value.configuration.mode = mode
            XCTAssertEqual(try decode(try json(value)), value, mode.rawValue)
        }
        let stored = try json(value)
        let object = try XCTUnwrap(stored["depth"] as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["enabled", "target", "start", "changes"])
        func rejects(_ change: (inout [String: Any]) -> Void, _ note: String) {
            var copy = stored
            var inner = object
            change(&inner)
            copy["depth"] = inner
            XCTAssertThrowsError(try decode(copy), note)
        }
        rejects({ $0["includesStaff"] = true }, "staff")
        rejects({ $0["includesStaff"] = false }, "staff off")
        rejects({ $0["merge"] = "shared" }, "unknown")
        rejects({ $0["start"] = "above" }, "side")
        rejects({ $0["changes"] = [["position": 0, "side": "behind"]] }, "zero")
        rejects(
            {
                $0["changes"] = [
                    ["position": 50, "side": "behind"], ["position": 40, "side": "inFront"],
                ]
            }, "order")
        rejects(
            {
                $0["changes"] = (1...9).map { ["position": $0 * 10, "side": "behind"] }
            }, "nine")
        var null = stored
        null["depth"] = NSNull()
        XCTAssertThrowsError(try decode(null))

        let model = try WSSSceneDocumentV1.load(
            entry: Self.fixtureRoot.appendingPathComponent("scene.wss.json"),
            root: Self.fixtureRoot)
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: model.encoded()), model)
        XCTAssertEqual(model.layers.count, 12)
        XCTAssertEqual(WSSMusicNotesDepth.plan(for: try model.scene()).values.joined().count, 6)
    }

    func testOnlyVisibleSurfaceFlowWithAnAvailableImageIsRouted() throws {
        let active = layer(depth: depth())
        XCTAssertEqual(
            WSSMusicNotesDepth.plan(for: try resources(active, alpha: 255).scene), [0: [1]])
        XCTAssertNotNil(try resources(active, alpha: 255).slimeDepth)
        var cases: [WSSSlimeLayer] = [layer(depth: nil)]
        var disabled = active
        disabled.depth?.enabled = false
        var missing = active
        missing.depth?.target = UUID()
        var hidden = active
        hidden.visible = false
        var falling = active
        falling.configuration.mode = .directDrop
        var hanging = active
        hanging.configuration.mode = .hangingThread
        cases += [disabled, missing, hidden, falling, hanging]
        for value in cases {
            let prepared = try resources(value, alpha: 255)
            XCTAssertTrue(WSSMusicNotesDepth.plan(for: prepared.scene).isEmpty)
            XCTAssertNil(prepared.slimeDepth)
        }
        XCTAssertTrue(
            WSSMusicNotesDepth.plan(
                for: try resources(active, alpha: 255, imageVisible: false).scene
            ).isEmpty)
        // A disabled or unavailable depth draws like none at all.
        let plain = try render(try resources(layer(depth: nil), alpha: 90), 4)
        XCTAssertEqual(try render(try resources(disabled, alpha: 90), 4), plain)
        XCTAssertEqual(try render(try resources(missing, alpha: 90), 4), plain)
    }

    // MARK: Rendering

    func testATransparentImageLeavesTheSurfaceUnchanged() throws {
        var perspective = WSSPathPerspective()
        perspective.enabled = true
        var shown = 0
        for (path, reverse, tapered, drip, several, kept):
            (
                WSSSlimeFlow.TestPath?, Bool, Bool, Bool, Bool, Bool
            ) in [
                (nil, false, false, false, false, false), (nil, true, true, false, true, true),
                (.sCurve, false, true, false, true, false),
                (.tightTurn, false, false, false, true, false),
                (nil, false, false, true, true, false),
                (.selfCrossing, false, false, false, false, false),
            ]
        {
            var value = layer(path: path, depth: nil) {
                if several {
                    $0.timing = .fixedInterval
                    $0.dropInterval = 3
                }
                if drip {
                    $0.flowEnd = .drip
                    $0.distance = 100
                }
                $0.perspectiveAttenuation = !kept
            }
            value.path?.direction = reverse ? .reverse : .forward
            if tapered { value.perspective = perspective }
            var routed = value
            // The whole path behind gives the plain surface under the image too.
            routed.depth = depth([(35, .behind), (65, .inFront)])
            let plain = try resources(value, alpha: 0)
            let split = try resources(routed, alpha: 0)
            for time in [2.5, 6.1, 9.4, 13.0] {
                let a = try render(plain, time)
                let b = try render(split, time)
                let different = differing(a, b)
                // Crossings of different sides are two bodies by decision.
                XCTAssertLessThan(
                    different, path == .selfCrossing ? 900 : 60,
                    "\(String(describing: path)) \(reverse) \(drip) \(time)")
                shown += differing(a, [UInt8](repeating: 0, count: a.count), by: 12) > 500 ? 1 : 0
                XCTAssertEqual(try render(split, time), b)
            }
        }
        XCTAssertGreaterThan(shown, 12)
    }

    func testTheImageCoversWhatIsBehindAndShowsThroughWhereTranslucent() throws {
        // The segment covers the whole path at rest.
        var value = layer(depth: depth([(40, .behind), (60, .inFront)])) {
            $0.segmentLength = 1000
            $0.flowSpeed = 0
            $0.opacity = 1
        }
        let opaque = try render(try resources(value, alpha: 255), 0)
        let clear = try render(try resources(value, alpha: 0), 0)
        let half = try render(try resources(value, alpha: 128), 0)
        func blue(_ image: [UInt8], _ x: Int) -> Int { Int(image[(128 * 512 + x) * 4]) }
        func green(_ image: [UInt8], _ x: Int) -> Int { Int(image[(128 * 512 + x) * 4 + 1]) }
        // In the middle the path is behind: the opaque image is all there is.
        XCTAssertEqual(blue(opaque, 256), 200)
        XCTAssertEqual(green(opaque, 256), 0)
        XCTAssertGreaterThan(green(clear, 256), 40)
        XCTAssertGreaterThan(green(half, 256), 20)
        XCTAssertLessThan(green(half, 256), green(clear, 256))
        // At both ends it lies in front, whatever the image's alpha.
        for x in [70, 440] {
            XCTAssertGreaterThan(green(opaque, x), 40)
            XCTAssertEqual(green(opaque, x), green(half, x), accuracy: 30)
        }
        // Reversing keeps the sections where they are.
        value.path?.direction = .reverse
        let reversed = try render(try resources(value, alpha: 255), 0)
        XCTAssertEqual(green(reversed, 256), 0)
        XCTAssertGreaterThan(green(reversed, 70), 40)
    }

    func testRotatingHalfAlphaTargetKeepsTheFlowAndDepthSectionsInSceneSpace() throws {
        let value = layer(depth: depth([(40, .behind), (60, .inFront)])) {
            $0.segmentLength = 1000
            $0.flowSpeed = 0
            $0.opacity = 1
        }
        var config = WSSImageRotation()
        config.axis = .x
        let moving = try resources(value, alpha: 128, rotation: config)
        let staticHalf = try resources(value, alpha: 128)
        let clear = try resources(value, alpha: 0)
        XCTAssertEqual(try render(moving, 0), try render(staticHalf, 0))
        for time in [2.0, 6] {
            XCTAssertEqual(try render(moving, time), try render(clear, time))
        }
        let back = try render(moving, 4)
        XCTAssertEqual(back, try render(staticHalf, 4))
        XCTAssertNotEqual(back, try render(clear, 4))
    }

    func testSidesMergeForThemselvesWhereTheyCross() throws {
        func picture(_ changes: [(Float, WSSMusicNotesDepth.Side)]) throws -> [UInt8] {
            let value = layer(path: .selfCrossing, depth: depth(changes, start: .behind)) {
                $0.segmentLength = 2000
                $0.flowSpeed = 0
            }
            return try render(try resources(value, alpha: 0), 0)
        }
        let same = try picture([])
        let crossed = try picture([(50, .inFront)])
        let different = differing(same, crossed)
        XCTAssertGreaterThan(different, 50)
        XCTAssertLessThan(different, 3000)
    }

    func testProgressIsGeometricAndADropStaysAtItsExit() throws {
        var perspective = WSSPathPerspective()
        perspective.enabled = true
        for reverse in [false, true] {
            var value = layer(path: .sCurve, depth: depth()) {
                $0.flowEnd = .drip
                $0.distance = 100
            }
            value.path?.direction = reverse ? .reverse : .forward
            let authored = try WSSSlimeFlow.Course(
                path: WSSSlimeFlow.TestPath.sCurve.path, region: value.region, canvasHeight: 256)
            let plainTimes = try value.flow(canvasHeight: 256)
            var undepth = value
            undepth.depth = nil
            XCTAssertEqual(try undepth.flow(canvasHeight: 256).lifetime, plainTimes.lifetime)
            value.perspective = perspective
            let flow = try value.flow(canvasHeight: 256)
            let frame = flow.frame(at: 4)
            for (capsule, progress) in zip(
                frame.capsules, WSSSlimeDepth.progress(of: frame, course: flow.course))
            {
                let place = authored.sample(at: progress.x * authored.length).position
                XCTAssertLessThan(simd_distance(place, SIMD2(capsule.a.x, capsule.a.y)), 5)
            }
            let exit: Float = reverse ? 0 : 1
            for time in [flow.collected + 0.1, flow.release - 0.1, flow.release + 0.6] {
                let drop = flow.frame(at: time)
                XCTAssertTrue(drop.dropped)
                XCTAssertTrue(
                    WSSSlimeDepth.progress(of: drop, course: flow.course).allSatisfy {
                        $0 == SIMD4(exit, exit, 1, 0)
                    })
            }
        }
    }

    // MARK: Canvas

    func testCanvasPosesAndTicksShowEveryChange() throws {
        let changes: [(Float, WSSMusicNotesDepth.Side)] = [
            (12, .behind), (30, .inFront), (55, .behind), (88, .inFront),
        ]
        for tapered in [false, true] {
            var value = layer(depth: depth(changes)) { $0.segmentLength = 90 }
            if tapered {
                var perspective = WSSPathPerspective()
                perspective.enabled = true
                value.perspective = perspective
            }
            value.configuration.flowSpeed = 0
            var canvas = value
            canvas.showsExamplePoses = true
            let flow = try canvas.flow(canvasHeight: 256)
            let frames = try canvas.flowFrames(at: 0, canvasHeight: 256)
            for change in changes {
                let at = flow.course.material(atAuthored: change.0 / 100)
                XCTAssertTrue(
                    frames.contains { $0.tail < at && at < $0.head }, "\(tapered) \(change.0)")
            }
            // Playback at rest and the thumbnail keep the single segment.
            XCTAssertEqual(try value.flowFrames(at: 0, canvasHeight: 256).count, 1)
        }
        let overlay = WSSMusicNotesPathOverlay()
        let value = layer(depth: depth(changes))
        overlay.region = value.region
        overlay.sceneHeight = 256
        overlay.zoom = 1
        overlay.depthMarks = changes.map(\.0)
        let points = overlay.depthMarkPoints(try XCTUnwrap(value.path))
        XCTAssertEqual(points.count, 4)
        for (change, mark) in zip(changes, points) {
            XCTAssertEqual(mark.point.x, 512 * (0.05 + 0.9 * Double(change.0) / 100), accuracy: 1)
            XCTAssertEqual(mark.point.y, 128, accuracy: 0.5)
            XCTAssertEqual(abs(mark.normal.dy), 1, accuracy: 0.001)
        }
    }

    // MARK: Editor

    private func withDocument(
        _ body: (WSSEditorDocument, WSSLoadedEditorProject) async throws -> Void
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
        try await body(document, loaded)
        document.close()
        await document.waitForDraftCleanup()
        try await fixtures.tearDown()
    }

    func testEditorKeepsReferencesThroughEveryLayerOperation() async throws {
        try await withDocument { document, loaded in
            let image = document.identity.layers[0].id
            let slime = document.identity.layers[6].id
            @MainActor func routed(_ id: WSSLayerID) -> Bool {
                let scene = document.workingScene
                guard let index = document.identity.layers.firstIndex(where: { $0.id == id })
                else { return false }
                return WSSMusicNotesDepth.plan(for: scene).values.joined().contains(index)
            }
            let original = try XCTUnwrap(document.slimeLayer(slime))
            XCTAssertTrue(routed(slime))
            // Another image, undone and redone.
            let other = document.identity.layers[1].id
            try document.setDepthTarget(other, for: slime)
            XCTAssertNotEqual(document.slimeLayer(slime)?.depth?.target, original.depth?.target)
            document.undoManager.undo()
            XCTAssertEqual(document.slimeLayer(slime), original)
            document.undoManager.redo()
            document.undoManager.undo()

            try document.renameLayer(image, to: "Pipes")
            try document.moveLayer(image, to: 3)
            XCTAssertTrue(routed(slime))
            document.undoManager.undo()
            document.undoManager.undo()

            document.select(.layer(image))
            try document.deleteLayer(image)
            XCTAssertFalse(routed(slime))
            XCTAssertEqual(document.slimeLayer(slime), original)
            document.undoManager.undo()
            XCTAssertTrue(routed(slime))

            // A duplicated image gets its own identifier, the flow keeps the first.
            try await document.duplicateLayer(image)
            let copy = try XCTUnwrap(document.selection?.layer)
            XCTAssertTrue(routed(slime))
            XCTAssertEqual(document.slimeLayer(slime), original)
            XCTAssertNotEqual(copy, image)
            document.undoManager.undo()
            try await document.duplicateLayer(slime)
            let second = try XCTUnwrap(document.selection?.layer)
            XCTAssertEqual(document.slimeLayer(second)?.depth, original.depth)
            XCTAssertTrue(routed(second))
            document.undoManager.undo()

            // Invalid positions are rejected, other modes keep the settings.
            XCTAssertThrowsError(
                try document.changeSlime(slime, name: "Bad") {
                    $0.depth?.changes[1].position = 5
                })
            XCTAssertEqual(document.slimeLayer(slime), original)
            try document.changeSlimeMode(slime, to: .directDrop)
            XCTAssertFalse(routed(slime))
            XCTAssertEqual(document.slimeLayer(slime)?.depth, original.depth)
            try document.changeSlimeMode(slime, to: .surfaceFlow)
            XCTAssertEqual(document.slimeLayer(slime), original)
            try document.changeSlime(slime, name: "Edit") {
                $0.depth?.changes[0].position = 21
                $0.depth?.start = .behind
            }
            let saved = await document.save()
            XCTAssertTrue(saved)
            let reopened = try await WSSEditorProjectLoader().load(loaded.handle.wallpaper)
            XCTAssertEqual(reopened.document, document.state.workingModel)
            await document.waitForPreview()
            XCTAssertTrue(document.previewIsCurrent)
        }
    }

    func testInspectorOffersTheSharedControlsWithoutStaffLines() async throws {
        try await withDocument { document, _ in
            let id = document.identity.layers[6].id
            let host = NSHostingView(
                rootView: WSSSlimeParameterControls(document: document, layer: id))
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 440, height: 2200),
                styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.orderFrontRegardless()
            defer { window.close() }
            @MainActor func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
            @MainActor func positions() -> Int {
                all(host).filter {
                    ($0 as? NSTextField)?.accessibilityLabel()
                        == WSSMusicNotesText.text("depthPosition")
                }.count
            }
            @MainActor func wait(_ count: Int) async throws {
                for _ in 0..<100 {
                    host.layoutSubtreeIfNeeded()
                    if positions() == count { break }
                    try await Task.sleep(for: .milliseconds(10))
                }
                XCTAssertEqual(positions(), count)
            }
            try await wait(4)
            try document.changeSlime(id, name: "Off") { $0.depth?.enabled = false }
            try await wait(0)
        }
    }

    // MARK: Fixture

    func testFixtureThumbnailAndPresentation() async throws {
        try await withDocument { document, loaded in
            let model = loaded.document
            var plain = model
            for index in plain.layers.indices {
                guard case .slime(var layer) = plain.layers[index].content else { continue }
                layer.depth = nil
                plain.layers[index].content = .slime(layer)
            }
            func thumbnail(_ resources: WSSStaticResources) throws -> Data {
                try XCTUnwrap(
                    try WSSLibraryThumbnail.render(resources, maxPixel: 640).tiffRepresentation)
            }
            let device = try WSSStaticTests().device()
            let unrouted = try WSSStaticResources(
                scene: plain.scene(), assets: plain.assetSource(root: loaded.handle.root),
                device: device)
            XCTAssertNotEqual(try thumbnail(loaded.resources), try thumbnail(unrouted))
            XCTAssertNotNil(loaded.resources.slimeDepth)
            let strict =
                ProcessInfo.processInfo.environment["WUPSY_REQUIRE_METAL_PRESENTATION"] == "1"
            guard let screen = NSScreen.main else {
                if strict { return XCTFail("No physical screen available") }
                throw XCTSkip("No screen available")
            }
            switch await MetalPresentationProbe.run(
                on: screen, scene: try model.scene(), sceneTime: 6,
                assets: try model.assetSource(root: loaded.handle.root))
            {
            case .confirmed: break
            case .failed(let reason): XCTFail(reason)
            case .notConfirmed:
                if strict {
                    XCTFail("Depth Metal presentation was not confirmed")
                } else {
                    throw XCTSkip("Depth Metal presentation was not confirmed")
                }
            }
        }
    }
}
