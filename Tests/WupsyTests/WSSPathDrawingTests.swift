import AppKit
import XCTest
import simd

@testable import Wupsy

/// The pen on the static canvas. Mouse and key events are sent to the view that
/// AppKit's hit testing finds in a real editor window.
@MainActor final class WSSPathDrawingTests: XCTestCase {
    private typealias Side = WSSMusicNotesDepth.Side
    private var fixtures: WSSEditorLivePreviewTests!
    private var doc: WSSEditorDocument!
    private var controller: WSSEditorWindowController!
    private var window: NSWindow!
    private var canvas: WSSCanvasScrollView!

    private var surface: WSSStaticCanvasSurface { canvas.surface }
    private var overlay: WSSMusicNotesPathOverlay { canvas.surface.musicNotesPathOverlay }
    private var size: SIMD2<Double> {
        SIMD2(
            Double(doc.state.workingModel.canvas.width),
            Double(doc.state.workingModel.canvas.height))
    }

    override func setUp() async throws {
        fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
        let loaded = try await fixtures.project("WSS-Slime-Surface-Flow-Depth-v1")
        let storage = fixtures.helper.root.appendingPathComponent("library.json")
        try JSONEncoder().encode([loaded.handle.wallpaper]).write(to: storage)
        let store = ManagedWallpaperStore(storage: storage)
        doc = WSSEditorDocument(
            project: loaded,
            save: { snapshot in
                let candidate = try await WSSManifestSaveValidator().prepare(
                    snapshot, handle: loaded.handle)
                return try await store.commitWSSManifest(candidate)
            })
        controller = WSSEditorWindowController(document: doc, onClose: {})
        controller.showWindow(nil)
        window = try XCTUnwrap(controller.window)
        window.setContentSize(NSSize(width: 1400, height: 900))
        let content = try XCTUnwrap(window.contentView)
        content.layoutSubtreeIfNeeded()
        func find(_ view: NSView) -> WSSCanvasScrollView? {
            if let canvas = view as? WSSCanvasScrollView { return canvas }
            return view.subviews.lazy.compactMap(find).first
        }
        canvas = try XCTUnwrap(find(content))
        try await Task.sleep(for: .milliseconds(50))
        refresh()
    }

    override func tearDown() async throws {
        // The document first: a changed document would otherwise keep the window
        // open, waiting for a save decision that never comes.
        doc?.close()
        controller?.close()
        XCTAssertFalse(window?.isVisible ?? false, "the editor window stays visible")
        await doc?.waitForDraftCleanup()
        try await fixtures?.tearDown()
    }

    private func refresh(zoom: CGFloat? = nil) {
        canvas.update(doc, zoom: zoom)
        canvas.layoutSubtreeIfNeeded()
    }

    /// Places of the canvas as shares of the image, origin bottom left.
    private func at(_ x: Double, _ y: Double) -> SIMD2<Double> { SIMD2(x, y) * size }

    /// New Music Notes whose movement rectangle covers the middle of the image.
    private func notes(
        _ points: [SIMD2<Double>] = [[0.2, 0.5], [0.8, 0.5]], closed: Bool = false,
        region: WSSSceneDocumentV1.Region? = nil
    ) throws -> WSSLayerID {
        try doc.addMusicNotes()
        let id = try XCTUnwrap(doc.selection?.layer)
        try doc.setMusicNotesPathEnabled(true, layer: id)
        let area =
            region
            ?? .init(x: 0, y: 0, width: Float(size.x), height: Float(size.y))
        try doc.changeMusicNotesPlacement(id, name: "Setup") {
            $0.region = area
            $0.path = .init(
                enabled: true, closed: closed, direction: .forward,
                anchors: points.map { .init(position: $0, incoming: $0, outgoing: $0) })
        }
        doc.undoManager.removeAllActions()
        refresh()
        return id
    }

    private func path(_ id: WSSLayerID) throws -> WSSMusicNotesPath {
        try XCTUnwrap(doc.pathLayer(id)?.path)
    }

    /// An anchor position of the stored path in scene units.
    private func scene(_ id: WSSLayerID, _ unit: SIMD2<Double>) throws -> SIMD2<Double> {
        let region = try XCTUnwrap(doc.pathLayer(id)?.region)
        return SIMD2(Double(region.x), Double(region.y))
            + unit * SIMD2(Double(region.width), Double(region.height))
    }

    private func assertNear(
        _ a: SIMD2<Double>, _ b: SIMD2<Double>, _ accuracy: Double = 1.5, _ message: String = "",
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertLessThanOrEqual(
            simd_distance(a, b), accuracy, "\(a) \(b) \(message)", file: file, line: line)
    }

    private func event(_ type: NSEvent.EventType, _ point: CGPoint, clicks: Int = 1) throws
        -> NSEvent
    {
        try XCTUnwrap(
            NSEvent.mouseEvent(
                with: type, location: surface.convert(point, to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                clickCount: clicks, pressure: 1))
    }

    private func target(_ point: CGPoint) throws -> NSView {
        let content = try XCTUnwrap(window.contentView)
        let location = surface.convert(point, to: nil)
        return try XCTUnwrap(
            content.hitTest(content.superview?.convert(location, from: nil) ?? location))
    }

    /// A click, or with `drag` a press that is pulled there before release.
    private func click(_ scene: SIMD2<Double>, drag: SIMD2<Double>? = nil, clicks: Int = 1)
        throws
    {
        let start = overlay.view(scene)
        surface.scrollToVisible(CGRect(origin: start, size: .zero).insetBy(dx: -40, dy: -40))
        let view = try target(start)
        XCTAssertTrue(view === surface, "Another view takes the click: \(view)")
        view.mouseDown(with: try event(.leftMouseDown, start, clicks: clicks))
        var end = start
        if let drag {
            end = overlay.view(drag)
            surface.mouseDragged(with: try event(.leftMouseDragged, end))
        }
        surface.mouseUp(with: try event(.leftMouseUp, end, clicks: clicks))
        refresh(zoom: canvas.presentationZoom)
    }

    private func key(_ code: UInt16, _ characters: String) throws {
        let event = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
        try XCTUnwrap(window.firstResponder).keyDown(with: event)
        refresh(zoom: canvas.presentationZoom)
    }
    private func pressReturn() throws { try key(36, "\r") }
    private func escape() throws { try key(53, "\u{1b}") }
    private func delete() throws { try key(51, "\u{7f}") }

    private func begin(_ id: WSSLayerID, extending: Bool = false) {
        doc.beginPathDrawing(id, extending: extending)
        refresh(zoom: canvas.presentationZoom)
        XCTAssertNotNil(doc.pathDrawing)
        XCTAssertTrue(window.firstResponder === canvas)
    }

    /// The point at a share of the path length, in scene units.
    private func point(_ id: WSSLayerID, percent: Float) throws -> SIMD2<Double> {
        let layer = try XCTUnwrap(doc.pathLayer(id))
        let table = try XCTUnwrap(layer.path).prepare(in: layer.region)
        let index = Double(percent) / 100 * Double(table.samples.count - 1)
        let lower = min(table.samples.count - 2, Int(index))
        let a = SIMD2<Double>(table.samples[lower].position)
        let b = SIMD2<Double>(table.samples[lower + 1].position)
        return SIMD2(Double(layer.region.x), Double(layer.region.y)) + table.origin
            + a + (b - a) * (index - Double(lower))
    }

    // MARK: New paths

    func testClicksDrawAPolygonAsOneUndoStep() throws {
        let id = try notes()
        let before = doc.state.workingModel
        begin(id)
        let corners = [at(0.2, 0.2), at(0.7, 0.25), at(0.75, 0.7), at(0.3, 0.75)]
        for corner in corners { try click(corner) }
        XCTAssertEqual(doc.pathDrawing?.anchors.count, 4)
        XCTAssertEqual(doc.state.workingModel, before, "Nothing before finishing")
        XCTAssertFalse(canvas.isTransforming)
        try pressReturn()
        XCTAssertNil(doc.pathDrawing)
        let drawn = try path(id)
        XCTAssertFalse(drawn.closed)
        XCTAssertEqual(drawn.anchors.count, 4)
        for (anchor, corner) in zip(drawn.anchors, corners) {
            assertNear(try scene(id, anchor.position), corner)
            XCTAssertEqual(anchor.incoming, anchor.position)
            XCTAssertEqual(anchor.outgoing, anchor.position)
        }
        // Only the path changed.
        var layer = try XCTUnwrap(doc.musicNotesLayer(id))
        layer.path = before.layers.last.flatMap {
            if case .musicNotes(let old) = $0.content { return old.path }
            return nil
        }
        var restored = doc.state.workingModel
        restored.layers[restored.layers.count - 1].content = .musicNotes(layer)
        XCTAssertEqual(restored, before)
        XCTAssertEqual(doc.transformModeLayer, id, "The movement frame is back")
        let after = doc.state.workingModel
        XCTAssertEqual(doc.undoManager.undoActionName, WSSPathDrawingText.text("drawUndo"))
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)
        doc.undoManager.redo()
        XCTAssertEqual(doc.state.workingModel, after)
        // The result is an ordinary path for the existing tools.
        doc.beginMusicNotesPathEditing(id)
        refresh()
        XCTAssertNotNil(overlay.handle(at: overlay.view(corners[1])))
    }

    func testDragMakesSmoothAnchorsBesideCorners() throws {
        let id = try notes()
        begin(id)
        try click(at(0.2, 0.3))
        try click(at(0.45, 0.6), drag: at(0.55, 0.65))
        try click(at(0.7, 0.3))
        XCTAssertEqual(doc.pathDrawing?.anchors.count, 3)
        try pressReturn()
        let anchors = try path(id).anchors
        XCTAssertEqual(anchors[0].outgoing, anchors[0].position)
        assertNear(try scene(id, anchors[1].outgoing), at(0.55, 0.65))
        assertNear(try scene(id, anchors[1].incoming), at(0.35, 0.55))
        XCTAssertEqual(anchors[2].incoming, anchors[2].position)
    }

    func testClickOnTheFirstPointClosesAndDoubleClickFinishesOpen() throws {
        let id = try notes()
        begin(id)
        let points = [at(0.3, 0.3), at(0.7, 0.3), at(0.5, 0.7)]
        for point in points { try click(point) }
        try click(points[0])
        XCTAssertNil(doc.pathDrawing)
        XCTAssertTrue(try path(id).closed)
        XCTAssertEqual(try path(id).anchors.count, 3)

        begin(id)
        try click(points[0])
        try click(points[1])
        try click(points[2])
        try click(points[2], clicks: 2)
        XCTAssertNil(doc.pathDrawing)
        XCTAssertFalse(try path(id).closed)
        XCTAssertEqual(try path(id).anchors.count, 3)
        // A closed path can't be extended.
        try doc.changeMusicNotesPath(id, name: "Close") {
            try $0?.setClosed(true, in: XCTUnwrap(doc.pathLayer(id)?.region))
        }
        XCTAssertFalse(doc.canExtendPath(id))
        doc.beginPathDrawing(id, extending: true)
        XCTAssertNil(doc.pathDrawing)
    }

    func testEscapeAndIncompleteDrawingsLeaveTheDocumentAlone() throws {
        let id = try notes()
        doc.beginMusicNotesPathEditing(id)
        refresh()
        let before = doc.state.workingModel
        begin(id)
        XCTAssertNil(doc.musicNotesPathEditLayer)
        try click(at(0.3, 0.3))
        try click(at(0.6, 0.6))
        try escape()
        XCTAssertNil(doc.pathDrawing)
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertEqual(doc.musicNotesPathEditLayer, id, "Path editing is back")
        XCTAssertFalse(doc.undoManager.canUndo)

        begin(id)
        try click(at(0.3, 0.3))
        try pressReturn()
        XCTAssertEqual(doc.pathDrawing?.hint, .tooFew)
        // A second click on the same spot adds nothing.
        try click(at(0.3, 0.3))
        XCTAssertEqual(doc.pathDrawing?.anchors.count, 1)
        XCTAssertEqual(doc.state.workingModel, before)
        try escape()

        begin(id, extending: true)
        try pressReturn()
        XCTAssertNotNil(doc.pathDrawing, "Choosing an end has nothing to finish")
        try click(at(0.8, 0.5))
        try pressReturn()
        XCTAssertNil(doc.pathDrawing)
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)
    }

    func testDeleteAndUndoTakeBackPointsWithoutTouchingTheLayer() throws {
        let id = try notes()
        let layers = doc.state.workingModel.layers.count
        try doc.changeMusicNotesPlacement(id, name: "Earlier") { $0.region = $0.region }
        let before = doc.state.workingModel
        begin(id)
        for x in [0.2, 0.4, 0.6] { try click(at(x, 0.4)) }
        try delete()
        XCTAssertEqual(doc.pathDrawing?.anchors.count, 2)
        XCTAssertTrue(doc.undoManager.canUndo)
        XCTAssertFalse(doc.undoManager.canRedo)
        doc.undoManager.undo()
        XCTAssertEqual(doc.pathDrawing?.anchors.count, 1)
        // The menu command Delete is the pen's, too.
        window.tryToPerform(#selector(NSText.delete(_:)), with: nil)
        XCTAssertEqual(doc.pathDrawing?.anchors.count, 0)
        try delete()
        XCTAssertNotNil(doc.pathDrawing)
        doc.undoManager.undo()
        XCTAssertNil(doc.pathDrawing)
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertEqual(doc.state.workingModel.layers.count, layers)
    }

    func testTheSeventeenthPointIsRefusedAndNothingIsLost() throws {
        let id = try notes()
        begin(id)
        for index in 0..<17 {
            try click(at(0.1 + 0.047 * Double(index), index % 2 == 0 ? 0.4 : 0.55))
        }
        XCTAssertEqual(doc.pathDrawing?.anchors.count, WSSMusicNotesPath.maximumAnchors)
        XCTAssertEqual(doc.pathDrawing?.hint, .limit)
        try pressReturn()
        XCTAssertEqual(try path(id).anchors.count, WSSMusicNotesPath.maximumAnchors)
        XCTAssertFalse(doc.canExtendPath(id))
    }

    func testZoomLevelsAndPanningKeepSceneCoordinates() throws {
        let id = try notes()
        for zoom in [0.25, 0.5, 1, 2] as [CGFloat] {
            refresh(zoom: zoom)
            begin(id)
            refresh(zoom: zoom)
            try click(at(0.35, 0.4))
            // The view moves between two points.
            canvas.contentView.scroll(to: NSPoint(x: 37, y: 21))
            canvas.reflectScrolledClipView(canvas.contentView)
            try click(at(0.62, 0.58), drag: at(0.68, 0.58))
            try pressReturn()
            let anchors = try path(id).anchors
            let accuracy = 1.5 / Double(zoom)
            assertNear(try scene(id, anchors[0].position), at(0.35, 0.4), accuracy, "\(zoom)")
            assertNear(try scene(id, anchors[1].position), at(0.62, 0.58), accuracy, "\(zoom)")
            assertNear(try scene(id, anchors[1].incoming), at(0.56, 0.58), accuracy, "\(zoom)")
        }
    }

    func testTheRectangleGrowsOnlyWherePointsLeaveIt() throws {
        let small = WSSSceneDocumentV1.Region(
            x: Float(size.x * 0.3).rounded(), y: Float(size.y * 0.3).rounded(),
            width: Float(size.x * 0.4).rounded(), height: Float(size.y * 0.4).rounded())
        let id = try notes(region: small)
        begin(id)
        try click(at(0.4, 0.4))
        try click(at(0.6, 0.6))
        try pressReturn()
        XCTAssertEqual(doc.pathLayer(id)?.region, small, "Inside: unchanged")
        begin(id)
        try click(at(0.1, 0.5))
        try click(at(0.6, 0.9))
        try pressReturn()
        let grown = try XCTUnwrap(doc.pathLayer(id)?.region)
        XCTAssertEqual(grown.x, Float(at(0.1, 0).x), accuracy: 2)
        XCTAssertEqual(grown.x + grown.width, small.x + small.width, accuracy: 0.01)
        XCTAssertEqual(grown.y, small.y)
        assertNear(try scene(id, try path(id).anchors[1].position), at(0.6, 0.9))
    }

    // MARK: Extending

    private func depth(_ id: WSSLayerID, _ values: [Float]) throws {
        try doc.setDepthTarget(doc.identity.layers[0].id, for: id)
        try doc.changeMusicNotesPlacement(id, name: "Depth") {
            $0.depth?.changes = values.enumerated().map {
                .init(position: $0.element, side: $0.offset % 2 == 0 ? .behind : .inFront)
            }
        }
        doc.undoManager.removeAllActions()
        refresh()
    }

    /// The stored anchors of a curved path to extend.
    private func curved() throws -> WSSLayerID {
        let id = try notes()
        try doc.changeMusicNotesPath(id, name: "Setup") {
            $0?.anchors = [
                .init(position: [0.3, 0.5], incoming: [0.3, 0.5], outgoing: [0.38, 0.7]),
                .init(position: [0.5, 0.5], incoming: [0.42, 0.3], outgoing: [0.58, 0.7]),
                .init(position: [0.7, 0.5], incoming: [0.62, 0.3], outgoing: [0.7, 0.5]),
            ]
        }
        try depth(id, [25, 60])
        return id
    }

    func testExtendingAtTheEndKeepsOldSectionsAndDepthPlaces() throws {
        let id = try curved()
        let old = try path(id)
        let places = try [25, 60].map { try point(id, percent: $0) }
        let before = doc.state.workingModel
        begin(id, extending: true)
        try click(try scene(id, old.anchors[2].position))
        XCTAssertEqual(doc.pathDrawing?.phase, .extend(atStart: false))
        try click(at(0.85, 0.7))
        try click(at(0.9, 0.35), drag: at(0.85, 0.25))
        XCTAssertEqual(overlay.depthMarks, [25, 60])
        try pressReturn()
        let new = try path(id)
        XCTAssertEqual(new.anchors.count, 5)
        // Stored numbers of the old sections are identical.
        XCTAssertEqual(Array(new.anchors[0...1]), Array(old.anchors[0...1]))
        XCTAssertEqual(new.anchors[2].position, old.anchors[2].position)
        XCTAssertEqual(new.anchors[2].incoming, old.anchors[2].incoming)
        let changes = try XCTUnwrap(doc.pathDepth(id)?.changes)
        XCTAssertLessThan(changes[0].position, 25)
        for (change, place) in zip(changes, places) {
            assertNear(try point(id, percent: change.position), place, 2)
        }
        XCTAssertEqual(changes.map(\.side), [.behind, .inFront])
        XCTAssertEqual(doc.undoManager.undoActionName, WSSPathDrawingText.text("extendUndo"))
        let after = doc.state.workingModel
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)
        doc.undoManager.redo()
        XCTAssertEqual(doc.state.workingModel, after)
    }

    /// Pressing on an end chooses it and nothing else, however far the mouse
    /// moves before release. Only a second drag there pulls out the grip.
    func testOnlyASecondDragOnTheChosenEndPullsAGrip() throws {
        let music = try curved()
        let slime = doc.identity.layers[6].id
        for id in [music, slime] {
            doc.select(.layer(id))
            refresh()
            for atStart in [false, true] {
                let old = try path(id)
                let anchor = atStart ? old.anchors[0] : old.anchors[old.anchors.count - 1]
                let end = try scene(id, anchor.position)
                let inward = SIMD2<Double>(
                    end.x > size.x / 2 ? -1 : 1, end.y > size.y / 2 ? -1 : 1)
                let pull = end + inward * SIMD2(110, 90)
                let slip = end + inward * SIMD2(5 / Double(overlay.zoom), 0)
                func grip() throws -> Double {
                    let drawing = try XCTUnwrap(doc.pathDrawing)
                    let last = try XCTUnwrap(drawing.anchors.last)
                    return simd_distance(last.outgoing, last.position)
                }
                // A second press counted as a double click must drag as well.
                for (first, clicks) in [(slip, 1), (pull, 1), (pull, 2)] {
                    begin(id, extending: true)
                    try click(end, drag: first)
                    XCTAssertEqual(doc.pathDrawing?.phase, .extend(atStart: atStart))
                    XCTAssertNil(canvas.penPress)
                    XCTAssertEqual(try grip(), 0)
                    try click(end, drag: pull, clicks: clicks)
                    XCTAssertEqual(doc.pathDrawing?.added, 0)
                    XCTAssertNil(canvas.penPress)
                    XCTAssertGreaterThan(try grip(), 50)
                    try escape()
                    XCTAssertEqual(try path(id), old)
                }
                // A plain double click on the end leaves the drawing open.
                begin(id, extending: true)
                try click(end)
                try click(end, clicks: 2)
                XCTAssertEqual(doc.pathDrawing?.added, 0)
                XCTAssertEqual(try grip(), 0)
                try escape()
            }
        }
    }

    func testExtendingAtTheStartShiftsThePercentagesNotThePlaces() throws {
        let id = try curved()
        let old = try path(id)
        let places = try [25, 60].map { try point(id, percent: $0) }
        begin(id, extending: true)
        try click(try scene(id, old.anchors[0].position))
        XCTAssertEqual(doc.pathDrawing?.phase, .extend(atStart: true))
        try click(at(0.2, 0.75))
        try click(at(0.1, 0.4))
        try pressReturn()
        let new = try path(id)
        XCTAssertEqual(new.anchors.count, 5)
        // The new points come first, the last one drawn at the very start.
        assertNear(try scene(id, new.anchors[0].position), at(0.1, 0.4))
        assertNear(try scene(id, new.anchors[1].position), at(0.2, 0.75))
        XCTAssertEqual(Array(new.anchors[3...4]), Array(old.anchors[1...2]))
        XCTAssertEqual(new.anchors[2].position, old.anchors[0].position)
        XCTAssertEqual(new.anchors[2].outgoing, old.anchors[0].outgoing)
        let changes = try XCTUnwrap(doc.pathDepth(id)?.changes)
        XCTAssertGreaterThan(changes[0].position, 25)
        for (change, place) in zip(changes, places) {
            assertNear(try point(id, percent: change.position), place, 2)
        }
        XCTAssertEqual(doc.pathDepth(id)?.start, .inFront)
    }

    func testExtendingBeyondTheRectangleLeavesTheOldCurveWhereItIs() throws {
        let region = WSSSceneDocumentV1.Region(
            x: Float(size.x * 0.25).rounded(), y: Float(size.y * 0.25).rounded(),
            width: Float(size.x * 0.5).rounded(), height: Float(size.y * 0.5).rounded())
        let id = try notes([[0.1, 0.5], [0.5, 0.9], [0.9, 0.5]], region: region)
        let places = try [0, 30, 70, 100].map { try point(id, percent: $0) }
        let oldLength = try path(id).prepare(in: region).length
        begin(id, extending: true)
        try click(places[3])
        // Dragging on the chosen end gives a smooth transition.
        try click(at(0.95, 0.2))
        try pressReturn()
        let grown = try XCTUnwrap(doc.pathLayer(id)?.region)
        XCTAssertNotEqual(grown, region)
        let newLength = try path(id).prepare(in: grown).length
        for (percent, place) in zip([0, 30, 70, 100] as [Double], places) {
            assertNear(
                try point(id, percent: Float(percent * oldLength / newLength)), place, 2)
        }
    }

    func testPerspectiveValuesStayAndASinglePlaceMovesWithTheShape() throws {
        let id = try curved()
        try doc.changeMusicNotesPlacement(id, name: "Perspective") {
            var value = WSSPathPerspective()
            value.enabled = true
            $0.perspective = value
            $0.anchorPosition = 40
        }
        let perspective = doc.musicNotesLayer(id)?.perspective
        let place = try point(id, percent: 40)
        XCTAssertTrue(doc.pathPerspectiveAffectsLength(id))
        begin(id, extending: true)
        doc.choosePathDrawingEnd(atStart: false)
        refresh()
        try click(at(0.9, 0.8))
        try pressReturn()
        XCTAssertEqual(doc.musicNotesLayer(id)?.perspective, perspective)
        assertNear(
            try point(id, percent: try XCTUnwrap(doc.musicNotesLayer(id)?.anchorPosition)),
            place, 2)
    }

    func testSurfaceFlowDrawsAndExtendsWithItsDepthChangesAndStaysOpen() async throws {
        let id = doc.identity.layers[6].id
        doc.select(.layer(id))
        refresh()
        let before = try XCTUnwrap(doc.slimeLayer(id))
        let places = try XCTUnwrap(before.depth).changes.map {
            try point(id, percent: $0.position)
        }
        let end = try scene(id, try XCTUnwrap(before.path?.anchors.last).position)
        let extensionPoint = simd_clamp(end + SIMD2(120, 60), at(0.02, 0.02), at(0.98, 0.98))
        begin(id, extending: true)
        try click(end)
        try click(extensionPoint)
        try pressReturn()
        XCTAssertNil(doc.pathDrawing, doc.pathDrawing?.failure ?? "")
        let after = try XCTUnwrap(doc.slimeLayer(id))
        XCTAssertEqual(after.configuration, before.configuration)
        XCTAssertEqual(after.perspective, before.perspective)
        XCTAssertEqual(after.path?.anchors.count, (before.path?.anchors.count ?? 0) + 1)
        for (change, place) in zip(try XCTUnwrap(after.depth).changes, places) {
            assertNear(try point(id, percent: change.position), place, 3)
        }
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, doc.state.workingModel)
        doc.undoManager.undo()
        XCTAssertEqual(doc.slimeLayer(id), before)
        refresh()

        // A new path stays open: a click on the first point is just another point.
        begin(id)
        let points = [at(0.2, 0.2), at(0.7, 0.3), at(0.5, 0.7)]
        for point in points { try click(point) }
        try click(points[0])
        XCTAssertEqual(doc.pathDrawing?.anchors.count, 4)
        // The much longer path breaks the slime's own limit for the emission interval:
        // the reason is shown, nothing is written and the drawing is kept.
        let unchanged = doc.state.workingModel
        try pressReturn()
        XCTAssertEqual(doc.pathDrawing?.hint, .invalid)
        XCTAssertNotNil(doc.pathDrawing?.failure)
        XCTAssertEqual(doc.pathDrawing?.anchors.count, 4)
        XCTAssertEqual(doc.state.workingModel, unchanged)
        try doc.changeSlime(id, name: "Interval") { $0.configuration.dropInterval = 30 }
        refresh()
        XCTAssertNotNil(doc.pathDrawing, "Another setting does not end the drawing")
        try pressReturn()
        XCTAssertNil(doc.pathDrawing, doc.pathDrawing?.failure ?? "")
        XCTAssertEqual(doc.slimeLayer(id)?.path?.closed, false)
        XCTAssertEqual(doc.slimeLayer(id)?.path?.anchors.count, 4)
    }

    func testSavedDrawingsReopenUnchanged() async throws {
        let id = try notes()
        begin(id)
        try click(at(0.2, 0.2), drag: at(0.3, 0.35))
        try click(at(0.7, 0.3))
        try click(at(0.5, 0.7), drag: at(0.3, 0.75))
        try click(at(0.2, 0.2))
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, doc.state.workingModel)
        XCTAssertTrue(try path(id).closed)
    }

    // MARK: Other tools

    func testOtherToolsStayQuietAndSelectionChangesEndTheDrawing() throws {
        let id = try curved()
        let before = doc.state.workingModel
        begin(id)
        // On an old depth mark, on an old anchor and on another layer: only points.
        XCTAssertNil(canvas.depthMenu(at: overlay.view(at(0.5, 0.5))))
        try click(at(0.5, 0.5))
        try click(at(0.05, 0.95), drag: at(0.1, 0.95))
        XCTAssertEqual(doc.pathDrawing?.anchors.count, 2)
        XCTAssertEqual(doc.selection, .layer(id))
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertNil(doc.depthDrag)
        XCTAssertNil(doc.canvasTransform)

        doc.select(.layer(doc.identity.layers[0].id))
        XCTAssertNil(doc.pathDrawing)
        XCTAssertEqual(doc.state.workingModel, before)

        doc.select(.layer(id))
        refresh()
        begin(id)
        try doc.setVisibility(false, layer: id)
        XCTAssertNil(doc.pathDrawing)
        XCTAssertFalse(doc.canDrawPath(id))
        try doc.setVisibility(true, layer: id)
        refresh()
        begin(id)
        XCTAssertTrue(doc.activateTransformMode(id))
        XCTAssertNil(doc.pathDrawing)
        XCTAssertEqual(doc.transformModeLayer, id)
        begin(id)
        doc.beginMusicNotesPathEditing(id)
        XCTAssertNil(doc.pathDrawing)
        XCTAssertEqual(doc.musicNotesPathEditLayer, id)
        // Holding Space moves the view instead of placing a point.
        begin(id)
        doc.canvasSpaceDown = true
        surface.mouseDown(with: try event(.leftMouseDown, overlay.view(at(0.5, 0.5))))
        surface.mouseUp(with: try event(.leftMouseUp, overlay.view(at(0.5, 0.5))))
        doc.canvasSpaceDown = false
        XCTAssertEqual(doc.pathDrawing?.anchors.count, 0)
    }

    func testDraftAndPreviewAreDrawnOnlyWhileThePenIsOn() throws {
        let id = try curved()
        begin(id)
        try click(at(0.2, 0.2), drag: at(0.3, 0.3))
        try click(at(0.6, 0.3))
        surface.mouseMoved(with: try event(.mouseMoved, overlay.view(at(0.7, 0.6))))
        XCTAssertNotNil(overlay.penCursor)
        XCTAssertEqual(overlay.drawing, doc.pathDrawing)
        XCTAssertTrue(overlay.depthMarks.isEmpty)
        XCTAssertNotNil(overlay.bitmapImageRepForCachingDisplay(in: overlay.bounds))
        overlay.display()
        try escape()
        XCTAssertNil(overlay.drawing)
        XCTAssertNil(overlay.penCursor)
        XCTAssertEqual(overlay.depthMarks, [25, 60])
    }

    func testPenTextsInBothLanguages() {
        for key in [
            "drawNew", "extend", "extendFull", "newTitle", "extendTitle", "count", "newHelp",
            "newHelpClosable", "chooseEnd", "extendHelp", "atStart", "atEnd", "removeLast",
            "finish", "cancel", "limit", "tooFew", "closeNeedsThree", "invalid", "perspective",
            "drawUndo", "extendUndo",
        ] {
            let de = WSSPathDrawingText.text(key, language: "de")
            let en = WSSPathDrawingText.text(key, language: "en")
            XCTAssertNotEqual(de, en, key)
            XCTAssertNotEqual(de, "Wupsy", key)
            XCTAssertNotEqual(en, "Wupsy", key)
        }
    }
}
