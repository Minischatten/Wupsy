import AppKit
import XCTest
import simd

@testable import Wupsy

/// The canvas frame of the bubble birth region. Synthetic projects in isolated folders only.
@MainActor final class WSSBubblesRegionTests: XCTestCase {
    private var lab: WSSEditorProjectTests!
    override func setUp() async throws {
        lab = WSSEditorProjectTests()
        try lab.setUpWithError()
    }
    override func tearDown() async throws {
        try lab.tearDownWithError()
        lab = nil
    }

    private func open(_ width: Int = 64, _ height: Int = 64) async throws -> WSSEditorDocument {
        let item = try lab.native()
        let layer: [String: Any] = [
            "image": "assets/base.png",
            "transform": [
                "center": [width / 2, height / 2], "size": [width, height],
            ],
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

    private func addRegion(_ doc: WSSEditorDocument) throws -> WSSLayerID {
        try doc.addBubbles(seed: 1)
        let id = try XCTUnwrap(doc.selection?.layer)
        try doc.changeBubbles(id, name: "source") {
            $0.source = .region
            $0.regionX = 400
            $0.regionY = 200
            $0.regionWidth = 800
            $0.regionHeight = 400
        }
        return id
    }

    private func region(_ doc: WSSEditorDocument, _ id: WSSLayerID) throws -> [Double] {
        let c = try XCTUnwrap(doc.bubblesLayer(id)).bubbles
        return [c.regionX, c.regionY, c.regionWidth, c.regionHeight]
    }

    func testFrameBelongsOnlyToTheSelectedRegionSource() async throws {
        let doc = try await open(1920, 1080)
        defer { doc.close() }
        try doc.addBubbles()
        let id = try XCTUnwrap(doc.selection?.layer)
        XCTAssertFalse(doc.canTransform(id))
        XCTAssertNil(doc.transformModeLayer)
        for source in [WSSBubblesSource.region, .scene, .region, .line, .region, .point, .mask] {
            try doc.changeBubbles(id, name: "source") { $0.source = source }
            // Region, line and point are edited on the canvas, see the source editing tests.
            let editable = [.region, .line, .point].contains(source)
            XCTAssertEqual(doc.canTransform(id), editable, "\(source)")
            XCTAssertEqual(doc.transformModeLayer, editable ? id : nil, "\(source)")
        }
        // Undo back to the region source brings the frame back.
        doc.undoManager.undo()
        XCTAssertEqual(doc.bubblesLayer(id)?.bubbles.source, .point)
        try doc.changeBubbles(id, name: "source") { $0.source = .region }
        // Another selection removes it, selecting the layer again shows it.
        doc.select(.layer(doc.identity.layers[0].id))
        XCTAssertNotEqual(doc.transformModeLayer, id)
        doc.select(.layer(id))
        XCTAssertEqual(doc.transformModeLayer, id)
        // Escape closes it, and a later value change leaves it closed.
        XCTAssertTrue(doc.cancelTransformInteraction())
        try doc.changeBubbles(id, name: "x") { $0.regionX = 10 }
        XCTAssertNil(doc.transformModeLayer)
        try doc.setVisibility(false, layer: id)
        XCTAssertFalse(doc.canTransform(id))
    }

    func testMouseMovesAndResizesAtSeveralCanvasSizesAndZoomLevels() async throws {
        _ = NSApplication.shared
        for (width, height) in [(1920, 1080), (900, 1600)] {
            for zoom: CGFloat in [0.25, 0.5, 1.5] {
                let doc = try await open(width, height)
                defer { doc.close() }
                let id = try addRegion(doc)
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
                func event(_ type: NSEvent.EventType, _ scene: SIMD2<Float>) throws -> NSEvent {
                    let surface = try XCTUnwrap(canvas.documentView)
                    return try XCTUnwrap(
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
                    for (value, wanted) in zip(try region(doc, id), expected) {
                        // A view point covers 1 / zoom scene pixels.
                        XCTAssertEqual(
                            value, wanted, accuracy: 0.05, "\(step) \(width) \(zoom)")
                    }
                }
                doc.undoManager.removeAllActions()
                // Move from inside.
                try drag(SIMD2(700, 350), SIMD2(760, 390))
                try check([460, 240, 800, 400], "move")
                // Right edge handle: only the width follows.
                try drag(SIMD2(1260, 440), SIMD2(1160, 520))
                try check([460, 240, 700, 400], "edge")
                // Top right corner: both sides, the lower left corner stays.
                try drag(SIMD2(1160, 640), SIMD2(1060, 700))
                try check([460, 240, 600, 460], "corner")
                // Lower left corner: the upper right corner stays.
                try drag(SIMD2(460, 240), SIMD2(360, 200))
                try check([360, 200, 700, 500], "opposite corner")
                // A drag across the opposite side keeps the last valid size.
                try drag(SIMD2(1060, 450), SIMD2(100, 450))
                XCTAssertGreaterThanOrEqual(try region(doc, id)[2], 1)
                XCTAssertEqual(try region(doc, id)[0], 360, accuracy: 0.05)
                // One gesture is one Undo step.
                for expected: [Double] in [
                    [360, 200, 700, 500], [460, 240, 600, 460], [460, 240, 700, 400],
                    [460, 240, 800, 400], [400, 200, 800, 400],
                ].dropFirst(try region(doc, id)[2] == 700 ? 1 : 0) {
                    doc.undoManager.undo()
                    try check(expected, "undo")
                }
                XCTAssertFalse(doc.undoManager.canUndo)
                doc.undoManager.redo()
                try check([460, 240, 800, 400], "redo")
            }
        }
    }

    func testFrameAndNumbersFollowEachOtherAndSurviveSaving() async throws {
        let doc = try await open(1920, 1080)
        defer { doc.close() }
        let id = try addRegion(doc)
        let index = try XCTUnwrap(doc.identity.layers.firstIndex { $0.id == id })
        func frame() throws -> WSSImageTransform {
            try XCTUnwrap(doc.workingScene.layers[index].canvasTransform)
        }
        XCTAssertEqual(try frame().center, SIMD2(800, 400))
        XCTAssertEqual(try frame().axisX.x, 800)
        // A number from the inspector moves the frame.
        try doc.changeBubbles(id, name: "w") { $0.regionWidth = 1000 }
        XCTAssertEqual(try frame().center, SIMD2(900, 400))
        // A region beyond the size limit of a transform still has a frame.
        try doc.changeBubbles(id, name: "w") { $0.regionWidth = 100_000 }
        XCTAssertEqual(try frame().axisX.x, 100_000, accuracy: 1)
        // A move keeps fractional numbers and both sides exactly.
        try doc.changeBubbles(id, name: "w") {
            $0.regionWidth = 333.33
            $0.regionHeight = 0.5 + 100
        }
        let before = try XCTUnwrap(doc.bubblesLayer(id)).bubbles
        XCTAssertTrue(doc.beginCanvasTransform(id, kind: .move))
        var moved = before.regionTransform
        moved.center = [moved.center[0] + 25, moved.center[1] - 10]
        try doc.updateCanvasTransform(moved)
        doc.endCanvasTransform()
        XCTAssertEqual(try region(doc, id), [425, 190, 333.33, 100.5])
        // Nothing but the region changed; the motion of bubbles knows no frame.
        var expected = before
        expected.regionX = 425
        expected.regionY = 190
        XCTAssertEqual(doc.bubblesLayer(id)?.bubbles, expected)
        XCTAssertFalse(doc.beginCanvasTransform(id, kind: .rotate))
        // Outside the allowed numbers the drag keeps the last valid region.
        XCTAssertTrue(doc.beginCanvasTransform(id, kind: .move))
        var far = expected.regionTransform
        far.center = [500_000, 0]
        XCTAssertThrowsError(try doc.updateCanvasTransform(far))
        doc.endCanvasTransform()
        XCTAssertEqual(doc.bubblesLayer(id)?.bubbles, expected)
        // Escape during a drag restores the start.
        XCTAssertTrue(doc.beginCanvasTransform(id, kind: .move))
        try doc.updateCanvasTransform(before.regionTransform)
        XCTAssertTrue(doc.cancelTransformInteraction())
        XCTAssertEqual(doc.bubblesLayer(id)?.bubbles, expected)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, doc.state.workingModel)
    }

    func testTextsExistInBothLanguages() {
        for language in ["de", "en"] {
            for key in ["regionFrameHelp", "regionMoveUndo", "regionResizeUndo"] {
                XCTAssertNotEqual(
                    WSSBubblesText.text(key, language: language), "editor.bubbles." + key)
            }
        }
    }
}
