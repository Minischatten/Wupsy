import AppKit
import XCTest
import simd

@testable import Wupsy

/// Line and point source on the canvas, and the empty start in Live Preview. Synthetic
/// projects in isolated folders only.
@MainActor final class WSSBubblesSourceEditingTests: XCTestCase {
    private var lab: WSSEditorProjectTests!
    override func setUp() async throws {
        lab = WSSEditorProjectTests()
        try lab.setUpWithError()
    }
    override func tearDown() async throws {
        try lab.tearDownWithError()
        lab = nil
    }

    private func open(_ width: Int = 1920, _ height: Int = 1080) async throws
        -> WSSEditorDocument
    {
        let item = try lab.native()
        let layer: [String: Any] = [
            "image": "assets/base.png",
            "transform": ["center": [width / 2, height / 2], "size": [width, height]],
            "composition": "replace",
        ]
        let json: [String: Any] = [
            "format": "wss-scene", "version": 1, "title": "Synthetic",
            "canvas": ["width": width, "height": height], "layers": [layer],
        ]
        try JSONSerialization.data(withJSONObject: json).write(to: item.url)
        let storage = lab.root.appendingPathComponent("library.json")
        try JSONEncoder().encode([item]).write(to: storage)
        let store = ManagedWallpaperStore(storage: storage)
        let project = try await WSSEditorProjectLoader().load(item)
        return WSSEditorDocument(
            project: project,
            save: { snapshot in
                let candidate = try await WSSManifestSaveValidator().prepare(
                    snapshot, handle: project.handle)
                return try await store.commitWSSManifest(candidate)
            })
    }

    private func add(_ doc: WSSEditorDocument, _ source: WSSBubblesSource) throws -> WSSLayerID {
        try doc.addBubbles(seed: 3)
        let id = try XCTUnwrap(doc.selection?.layer)
        try doc.changeBubbles(id, name: "source") {
            $0.source = source
            $0.sourceX = 600
            $0.sourceY = 400
            $0.lineLength = 400
            $0.lineAngle = 0
        }
        return id
    }

    private func source(_ doc: WSSEditorDocument, _ id: WSSLayerID) throws -> [Double] {
        let c = try XCTUnwrap(doc.bubblesLayer(id)).bubbles
        return [c.sourceX, c.sourceY, c.lineLength, c.lineAngle]
    }

    func testDraggingChangesOnlyWhatTheHandleMeans() {
        var c = WSSBubblesConfiguration()
        c.source = .line
        c.sourceX = 100.25
        c.sourceY = 200
        c.lineLength = 333.33
        c.lineAngle = 17.5
        let moved = c.dragging(.body, by: SIMD2(10, -20))
        var expected = c
        expected.sourceX = 110.25
        expected.sourceY = 180
        XCTAssertEqual(moved, expected)
        XCTAssertEqual(c.dragging(.end(1), by: .zero), c)

        c.sourceX = 500
        c.sourceY = 500
        c.lineLength = 200
        c.lineAngle = 0
        // The right end goes up; the left end stays.
        let turned = c.dragging(.end(1), by: SIMD2(-200, 200))
        XCTAssertEqual(turned.lineAngle, 90)
        XCTAssertEqual(turned.lineLength, 200)
        XCTAssertEqual([turned.sourceX, turned.sourceY], [400, 600])
        // Past the vertical the angle stays within ±90 degrees, the fixed end stays.
        for index in 0...1 {
            for target in [SIMD2<Double>(150, 620), SIMD2(820, 130), SIMD2(380, 410)] {
                let fixed = c.lineEnds[1 - index]
                let result = c.dragging(.end(index), by: target - c.lineEnds[index])
                XCTAssertLessThanOrEqual(abs(result.lineAngle), 90)
                for wanted in [fixed, target] {
                    XCTAssertTrue(
                        result.lineEnds.contains { simd_distance($0, wanted) < 0.1 },
                        "\(index) \(target) \(result.lineEnds)")
                }
            }
        }
        // Shorter, longer, and down to nothing, where the angle is kept.
        XCTAssertEqual(c.dragging(.end(1), by: SIMD2(-150, 0)).lineLength, 50)
        XCTAssertEqual(c.dragging(.end(0), by: SIMD2(-300, 0)).lineLength, 500)
        c.lineAngle = 30
        let none = c.dragging(.end(1), by: c.lineEnds[0] - c.lineEnds[1])
        XCTAssertEqual(none.lineLength, 0)
        XCTAssertEqual(none.lineAngle, 30)
        // A very short line keeps all three handles apart.
        let points = WSSBubblesSourceGeometry.handles(
            none, origin: .zero, zoom: 1, height: 1080, minimumHalfLength: 16)
        XCTAssertEqual(
            hypot(points[0].x - points[1].x, points[0].y - points[1].y), 32, accuracy: 0.1)
        let middle = CGPoint(
            x: (points[0].x + points[1].x) / 2, y: (points[0].y + points[1].y) / 2)
        func hit(_ p: CGPoint) -> WSSBubblesSourceHandle? {
            WSSBubblesSourceGeometry.hit(p, none, origin: .zero, zoom: 1, height: 1080)
        }
        XCTAssertEqual(hit(middle), .body)
        XCTAssertEqual(hit(points[0]), .end(0))
        XCTAssertEqual(hit(points[1]), .end(1))
        XCTAssertNil(hit(CGPoint(x: middle.x + 60, y: middle.y)))
    }

    func testHandlesFollowSelectionSourceAndVisibility() async throws {
        let doc = try await open()
        defer { doc.close() }
        let line = try add(doc, .line)
        let point = try add(doc, .point)
        XCTAssertEqual(doc.editedBubblesSource?.layer, point)
        doc.select(.layer(line))
        XCTAssertEqual(doc.editedBubblesSource?.layer, line)
        XCTAssertEqual(doc.editedBubblesSource?.configuration.source, .line)
        doc.select(.layer(doc.identity.layers[0].id))
        XCTAssertNil(doc.editedBubblesSource)
        doc.select(.layer(line))
        for source in [WSSBubblesSource.scene, .line, .region, .point, .mask, .line] {
            try doc.changeBubbles(line, name: "source") { $0.source = source }
            XCTAssertEqual(
                doc.editedBubblesSource != nil, source == .line || source == .point, "\(source)")
        }
        // A number from the inspector moves the handles.
        try doc.changeBubbles(line, name: "x") { $0.sourceX = 123 }
        XCTAssertEqual(doc.editedBubblesSource?.configuration.sourceX, 123)
        try doc.setVisibility(false, layer: line)
        XCTAssertNil(doc.editedBubblesSource)
        for language in ["de", "en"] {
            for key in ["lineHelp", "pointHelp", "lineMoveUndo", "lineEndUndo", "pointMoveUndo"] {
                XCTAssertNotEqual(
                    WSSBubblesText.text(key, language: language), "editor.bubbles." + key)
            }
        }
    }

    func testMouseEditsLineAndPointAtSeveralCanvasSizesAndZoomLevels() async throws {
        _ = NSApplication.shared
        for (width, height) in [(1920, 1080), (900, 1600)] {
            for zoom: CGFloat in [0.25, 0.5, 1.5] {
                let doc = try await open(width, height)
                defer { doc.close() }
                let id = try add(doc, .line)
                let window = NSWindow(
                    contentRect: NSRect(x: 0, y: 0, width: 900, height: 700),
                    styleMask: [.titled], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                let canvas = WSSCanvasScrollView(document: doc)
                window.contentView = canvas
                canvas.frame = CGRect(x: 0, y: 0, width: 900, height: 700)
                canvas.update(doc, zoom: zoom)
                canvas.layoutSubtreeIfNeeded()
                defer {
                    canvas.shutdown()
                    window.close()
                }
                let surface = try XCTUnwrap(canvas.documentView as? WSSStaticCanvasSurface)
                func event(_ type: NSEvent.EventType, _ scene: SIMD2<Float>) throws -> NSEvent {
                    try XCTUnwrap(
                        NSEvent.mouseEvent(
                            with: type,
                            location: surface.convert(canvas.viewPoint(for: scene), to: nil),
                            modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                }
                func drag(_ from: SIMD2<Float>, _ to: SIMD2<Float>) throws {
                    canvas.beginInteraction(try event(.leftMouseDown, from))
                    canvas.dragInteraction(try event(.leftMouseDragged, (from + to) / 2))
                    canvas.dragInteraction(try event(.leftMouseDragged, to))
                    canvas.endInteraction(try event(.leftMouseUp, to))
                }
                func check(_ expected: [Double], _ step: String) throws {
                    for (value, wanted) in zip(try source(doc, id), expected) {
                        XCTAssertEqual(value, wanted, accuracy: 0.1, "\(step) \(width) \(zoom)")
                    }
                    XCTAssertEqual(
                        surface.bubblesSourceOverlay.configuration,
                        doc.bubblesLayer(id)?.bubbles, step)
                }
                doc.undoManager.removeAllActions()
                XCTAssertNil(surface.pathGuideTransform)
                XCTAssertFalse(surface.showsTransformHandles)
                // Move the whole line from a place between its ends.
                try drag(SIMD2(650, 400), SIMD2(710, 440))
                try check([660, 440, 400, 0], "move")
                // Longer by the right end, which stays level.
                try drag(SIMD2(860, 440), SIMD2(960, 440))
                try check([710, 440, 500, 0], "right end")
                // The left end goes up: the right end stays, the line turns.
                try drag(SIMD2(460, 440), SIMD2(660, 840))
                try check([810, 640, 500, -53.13], "left end")
                for expected: [Double] in [
                    [710, 440, 500, 0], [660, 440, 400, 0], [600, 400, 400, 0],
                ] {
                    doc.undoManager.undo()
                    try check(expected, "undo")
                    surface.update(doc)
                }
                XCTAssertFalse(doc.undoManager.canUndo)
                doc.undoManager.redo()
                try check([660, 440, 400, 0], "redo")
                // Escape during a drag restores the start and adds no Undo step.
                canvas.beginInteraction(try event(.leftMouseDown, SIMD2(660, 440)))
                canvas.dragInteraction(try event(.leftMouseDragged, SIMD2(800, 600)))
                XCTAssertEqual(canvas.interactionPhase, .moving)
                XCTAssertTrue(doc.cancelTransformInteraction())
                canvas.update(doc, zoom: zoom)
                try check([660, 440, 400, 0], "escape")
                XCTAssertEqual(canvas.interactionPhase, .idle)

                // The same place of the same layer as a point.
                try doc.changeBubbles(id, name: "source") { $0.source = .point }
                canvas.update(doc, zoom: zoom)
                doc.undoManager.removeAllActions()
                try drag(SIMD2(660, 440), SIMD2(300, 700))
                try check([300, 700, 400, 0], "point")
                doc.undoManager.undo()
                try check([660, 440, 400, 0], "point undo")
                XCTAssertFalse(doc.undoManager.canUndo)
                doc.undoManager.redo()
                try check([300, 700, 400, 0], "point redo")
                canvas.beginInteraction(try event(.leftMouseDown, SIMD2(300, 700)))
                canvas.dragInteraction(try event(.leftMouseDragged, SIMD2(500, 500)))
                XCTAssertTrue(doc.cancelTransformInteraction())
                try check([300, 700, 400, 0], "point escape")
                // Outside the allowed numbers the drag keeps the last valid place.
                XCTAssertTrue(doc.beginBubblesSourceDrag(id, .body))
                XCTAssertThrowsError(try doc.dragBubblesSource(by: SIMD2(500_000, 0)))
                doc.endCanvasTransform()
                try check([300, 700, 400, 0], "limit")
            }
        }
    }

    func testDraggedSourceSurvivesSaving() async throws {
        let doc = try await open()
        defer { doc.close() }
        let id = try add(doc, .line)
        XCTAssertTrue(doc.beginBubblesSourceDrag(id, .end(1)))
        try doc.dragBubblesSource(by: SIMD2(0, 300))
        doc.endCanvasTransform()
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, doc.state.workingModel)
    }

    // MARK: Empty start

    private func preview(_ doc: WSSEditorDocument, _ time: Double) async throws -> Data {
        await doc.waitForPreview()
        XCTAssertTrue(doc.previewIsCurrent)
        return try WSSCloudsTests().render(
            doc.previewResources, time: time, width: 192, height: 108
        ).0
    }

    private func canvasPicture(_ doc: WSSEditorDocument) async throws -> Data {
        let resources = try await WSSStaticCanvasPreparation().prepare(
            doc.canvasModel, handle: doc.project.handle, catalog: doc.state.resourceCatalog,
            sessionAssets: doc.state.sessionAssets)
        return try WSSCloudsTests().render(resources, width: 192, height: 108).0
    }

    private func large(_ c: inout WSSBubblesConfiguration) {
        c.sizeMin = 60
        c.sizeMax = 90
        c.slots = 40
    }

    func testSwitchingOnTheEmptyStartRestartsOnlyThatLayerForEverySource() async throws {
        for source in [WSSBubblesSource.scene, .region, .line, .point, .mask] {
            let doc = try await open()
            defer { doc.close() }
            let background = try await preview(doc, 100)
            let id = try add(doc, source)
            try doc.changeBubbles(id, name: "size", change: large)
            if source == .mask {
                try await doc.manageMask(.create)
                try await doc.manageMask(.fill)
            }
            let distributed = try await preview(doc, 100)
            XCTAssertNotEqual(distributed, background, "\(source)")
            let still = try await canvasPicture(doc)
            try doc.changeBubbles(id, name: "empty") { $0.emptyStart = true }
            // Empty at once, at whatever time the preview has reached ...
            let started = try await preview(doc, 100)
            XCTAssertEqual(started, background, "\(source)")
            // ... then bubbles are born, and they keep coming after the first ones ended.
            let soon = try await preview(doc, 108)
            XCTAssertNotEqual(soon, background, "\(source)")
            let later = try await preview(doc, 190)
            XCTAssertNotEqual(later, background, "\(source)")
            // Another edit of the layer does not start it again.
            try doc.changeBubbles(id, name: "glow") { $0.glow = 0.9 }
            let edited = try await preview(doc, 108)
            XCTAssertNotEqual(edited, background, "\(source)")
            doc.undoManager.undo()
            let same = try await preview(doc, 108)
            XCTAssertEqual(same, soon, "\(source)")
            // The canvas picture ignores the option.
            let unchanged = try await canvasPicture(doc)
            XCTAssertEqual(unchanged, still, "\(source)")
            // Off: the distributed state of the scene time again.
            try doc.changeBubbles(id, name: "empty") { $0.emptyStart = false }
            let off = try await preview(doc, 100)
            XCTAssertEqual(off, distributed, "\(source)")
            // Undo and Redo switch it on again, with a new empty start.
            doc.undoManager.undo()
            let undone = try await preview(doc, 300)
            XCTAssertEqual(undone, background, "\(source)")
            doc.undoManager.redo()
            _ = try await preview(doc, 300)
            doc.undoManager.undo()
            let again = try await preview(doc, 400)
            XCTAssertEqual(again, background, "\(source)")
        }
    }

    func testOtherLayersKeepTheirTimeAndTheStoredSceneStartsEmpty() async throws {
        let doc = try await open()
        defer { doc.close() }
        let background = try await preview(doc, 100)
        let first = try add(doc, .scene)
        try doc.changeBubbles(first, name: "size", change: large)
        let alone = try await preview(doc, 100)
        let second = try add(doc, .region)
        try doc.changeBubbles(second, name: "size", change: large)
        try doc.changeBubbles(second, name: "empty") { $0.emptyStart = true }
        // Only the switched layer is empty; the other one is where it was.
        let both = try await preview(doc, 100)
        XCTAssertEqual(both, alone)
        // The restart never reaches the document.
        for case .bubbles(let layer) in try doc.state.workingModel.scene().layers {
            XCTAssertNil(layer.restart)
        }
        doc.select(.layer(first))
        try doc.deleteLayer(first)
        XCTAssertEqual(doc.state.workingModel.layers.count, 2)
        let remaining = try await preview(doc, 100)
        XCTAssertEqual(remaining, background)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        // A start of the saved scene, as on the desktop: empty at zero, filled later.
        let project = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        func desktop(_ time: Double) throws -> Data {
            try WSSCloudsTests().render(project.resources, time: time, width: 192, height: 108).0
        }
        XCTAssertEqual(try desktop(0), background)
        XCTAssertNotEqual(try desktop(8), background)
        // Opening the editor again starts it like the desktop does.
        let again = WSSEditorDocument(project: project)
        defer { again.close() }
        let opened = try await preview(again, 0)
        XCTAssertEqual(opened, background)
        let running = try await preview(again, 8)
        XCTAssertNotEqual(running, background)
    }

    func testPausedPlayerShowsTheEmptyStartAtItsFrozenTime() {
        let restart = WSSBubblesRestart()
        XCTAssertEqual(restart.layerTime(at: 42), 0)
        XCTAssertEqual(restart.layerTime(at: 42), 0)
        XCTAssertEqual(restart.layerTime(at: 45), 3)
        // A preview that begins again from zero starts the layer again.
        XCTAssertEqual(restart.layerTime(at: 0), 0)
        XCTAssertEqual(restart.layerTime(at: 2), 2)
    }
}
