import AppKit
import XCTest
import simd

@testable import Wupsy

/// Keep the original window through the checks, even if AppKit detaches its controller.
/// XCTest runs teardown blocks before the fixture's async tearDown, including on throw.
@MainActor final class WSSWindowTestSession {
    private let document: WSSEditorDocument
    private var controller: WSSEditorWindowController?
    private var opened: NSWindow?

    init(_ document: WSSEditorDocument) {
        self.document = document
    }

    convenience init(_ document: WSSEditorDocument, in test: XCTestCase) {
        self.init(document)
        test.addTeardownBlock { @MainActor in await self.close() }
    }

    func showEditor(appearance: WupsyAppearance? = nil) throws -> NSWindow {
        let controller = WSSEditorWindowController(
            document: document, onClose: {}, appearance: appearance)
        self.controller = controller
        controller.showWindow(nil)
        opened = controller.window
        return try XCTUnwrap(opened)
    }

    @discardableResult func showInspector(_ host: NSView) -> NSWindow {
        let window = NSWindow(
            contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        opened = window
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        return window
    }

    func close() async {
        let window = opened
        XCTAssertNil(window?.attachedSheet)
        document.close()
        if let controller {
            controller.close()
        } else {
            window?.contentView = nil
            window?.close()
        }
        func checkClosed() {
            XCTAssertTrue(document.closed)
            XCTAssertFalse(document.isResolvingClose)
            XCTAssertNil(window?.attachedSheet)
            XCTAssertFalse(window?.isVisible ?? false)
            XCTAssertFalse(window?.isMiniaturized ?? false)
        }
        checkClosed()
        await Task.yield()
        checkClosed()
        await document.waitForDraftCleanup()
        checkClosed()
        controller = nil
        opened = nil
    }
}

/// Editing depth change points directly on the static canvas. Mouse and key events
/// are sent to the view that AppKit's hit testing finds in a real editor window.
@MainActor final class WSSDepthCanvasEditingTests: XCTestCase {
    private typealias Side = WSSMusicNotesDepth.Side
    private var fixtures: WSSEditorLivePreviewTests!
    private var doc: WSSEditorDocument!
    private var editor: WSSWindowTestSession?
    private var window: NSWindow!
    private var canvas: WSSCanvasScrollView!

    private var surface: WSSStaticCanvasSurface { canvas.surface }
    private var overlay: WSSMusicNotesPathOverlay { canvas.surface.musicNotesPathOverlay }

    override func setUp() async throws {
        try await prepare { _ in }
    }

    fileprivate func prepare(afterOpening: (NSWindow) throws -> Void) async throws {
        let fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
        self.fixtures = fixtures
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
        let editor = WSSWindowTestSession(doc)
        self.editor = editor
        window = try editor.showEditor()
        try afterOpening(window)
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

    fileprivate var hasSetupState: Bool {
        canvas != nil || window != nil || editor != nil || doc != nil || fixtures != nil
    }

    override func tearDown() async throws {
        defer { XCTAssertFalse(hasSetupState) }
        await editor?.close()
        canvas = nil
        window = nil
        editor = nil
        doc = nil
        let fixture = fixtures
        fixtures = nil
        try await fixture?.tearDown()
    }

    private func refresh(zoom: CGFloat? = nil) {
        canvas.update(doc, zoom: zoom)
        canvas.layoutSubtreeIfNeeded()
    }

    /// New Music Notes over the whole canvas with depth changes against the first image.
    private func notes(
        _ path: WSSMusicNotesPath, changes: [(Float, Side)] = [(30, .behind), (70, .inFront)]
    ) throws -> WSSLayerID {
        let image = doc.identity.layers[0].id
        try doc.addMusicNotes()
        let id = try XCTUnwrap(doc.selection?.layer)
        try doc.setMusicNotesPathEnabled(true, layer: id)
        try doc.setDepthTarget(image, for: id)
        try doc.changeMusicNotesPlacement(id, name: "Setup") {
            $0.path = path
            $0.depth?.changes = changes.map { .init(position: $0.0, side: $0.1) }
        }
        doc.undoManager.removeAllActions()
        refresh()
        return id
    }

    private func line(_ points: [SIMD2<Double>], closed: Bool = false) -> WSSMusicNotesPath {
        // Straight segments between the given places.
        let anchors = points.indices.map { index -> WSSMusicNotesPath.Anchor in
            let here = points[index]
            let before = points[(index + points.count - 1) % points.count]
            let after = points[(index + 1) % points.count]
            return .init(
                position: here, incoming: here + (before - here) / 3,
                outgoing: here + (after - here) / 3)
        }
        return .init(enabled: true, closed: closed, direction: .forward, anchors: anchors)
    }

    private var straight: WSSMusicNotesPath { line([[0.1, 0.5], [0.9, 0.5]]) }

    private func place(_ percent: CGFloat) throws -> CGPoint {
        try XCTUnwrap(overlay.polyline(try XCTUnwrap(overlay.path))).point(at: percent / 100)
    }

    private func event(
        _ type: NSEvent.EventType, _ point: CGPoint, clicks: Int = 1,
        modifiers: NSEvent.ModifierFlags = []
    ) throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.mouseEvent(
                with: type, location: surface.convert(point, to: nil), modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                clickCount: clicks, pressure: 1))
    }

    /// The view AppKit would deliver a click at this place of the canvas to.
    private func target(_ point: CGPoint) throws -> NSView {
        let content = try XCTUnwrap(window.contentView)
        let location = surface.convert(point, to: nil)
        return try XCTUnwrap(
            content.hitTest(content.superview?.convert(location, from: nil) ?? location))
    }

    private func press(_ point: CGPoint, clicks: Int = 1) throws {
        let view = try target(point)
        XCTAssertTrue(view === surface, "Overlays must not take the click: \(view)")
        view.mouseDown(with: try event(.leftMouseDown, point, clicks: clicks))
    }

    private func drag(_ points: [CGPoint]) throws {
        for point in points { surface.mouseDragged(with: try event(.leftMouseDragged, point)) }
    }

    private func release(_ point: CGPoint) throws {
        surface.mouseUp(with: try event(.leftMouseUp, point))
    }

    private func escape() throws {
        let key = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        try XCTUnwrap(window.firstResponder).keyDown(with: key)
    }

    /// Presses the mark at `from` and moves along the path to `to`, in small steps.
    private func moveMark(from: CGFloat, to: CGFloat, release released: Bool = true) throws {
        let start = try place(from)
        let way = try stride(from: 0, through: 1, by: 0.05).map {
            try place(from + (to - from) * CGFloat($0))
        }
        try press(start)
        try drag(way)
        if released { try release(try XCTUnwrap(way.last)) }
    }

    private func positions(_ id: WSSLayerID) -> [Float] {
        doc.pathDepth(id)?.changes.map(\.position) ?? []
    }

    private func contextMenu(_ point: CGPoint) throws -> NSMenu? {
        try target(point).menu(for: try event(.rightMouseDown, point))
    }

    private func choose(_ menu: NSMenu?, _ index: Int = 0) throws {
        let menu = try XCTUnwrap(menu)
        XCTAssertTrue(menu.items[index].isEnabled)
        menu.performActionForItem(at: index)
        refresh()
    }

    // MARK: Moving

    func testDraggingMovesOnlyThatChangeAsOneUndoStep() throws {
        let id = try notes(straight)
        let before = doc.state.workingModel
        try moveMark(from: 30, to: 45, release: false)
        // Inspector value, marks and line styles follow during the drag.
        XCTAssertEqual(positions(id)[0], 45, accuracy: 0.2)
        XCTAssertEqual(overlay.depthMarks, positions(id))
        XCTAssertEqual(overlay.highlightedMark, 0)
        let boundary = try XCTUnwrap(overlay.guides(try XCTUnwrap(overlay.path)).sections.last)
        XCTAssertEqual(overlay.guides(try XCTUnwrap(overlay.path)).sections.count, 3)
        XCTAssertEqual(boundary.points[0].x, try place(70).x, accuracy: 1)
        XCTAssertEqual(doc.canvasModel, WSSStaticComposition.model(doc.state.workingModel))
        XCTAssertFalse(canvas.canPerformZoom)
        try release(try place(45))
        XCTAssertTrue(canvas.canPerformZoom)
        let after = doc.state.workingModel
        // Nothing but this one number changed: path shape, sides and the rest stay.
        var expected = try XCTUnwrap(doc.musicNotesLayer(id))
        expected.depth?.changes[0].position = 30
        var restored = after
        restored.layers[restored.layers.count - 1].content = .musicNotes(expected)
        XCTAssertEqual(restored, before)
        XCTAssertEqual(doc.undoManager.undoActionName, WSSMusicNotesText.text("depthMove"))
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)
        doc.undoManager.redo()
        XCTAssertEqual(doc.state.workingModel, after)
    }

    func testEscapeRestoresTheStartAndAClickChangesNothing() throws {
        let id = try notes(straight)
        let before = doc.state.workingModel
        try moveMark(from: 70, to: 55, release: false)
        XCTAssertEqual(positions(id)[1], 55, accuracy: 0.2)
        try escape()
        XCTAssertEqual(doc.state.workingModel, before)
        // Further movement of the still pressed mouse does nothing.
        try drag([try place(40)])
        try release(try place(40))
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)

        try press(try place(30))
        try release(try place(30))
        XCTAssertEqual(doc.highlightedDepthChange, .init(layer: id, index: 0))
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)
    }

    func testNeighborsAndPathEndsStopTheMark() throws {
        let id = try notes(straight, changes: [(48, .behind), (52, .inFront)])
        try moveMark(from: 48, to: 90)
        XCTAssertEqual(positions(id), [51.9, 52])
        // The two ticks now lie on each other; each number still picks its own mark.
        let number = try XCTUnwrap(overlay.guides(try XCTUnwrap(overlay.path)).marks.last)
            .numberRect
        let badge = CGPoint(x: number.midX, y: number.midY)
        XCTAssertEqual(canvas.depthMarkHit(at: badge)?.index, 1)
        let offset = CGVector(dx: badge.x - (try place(52)).x, dy: badge.y - (try place(52)).y)
        let way = try [60, 75, 90, 100].map { percent -> CGPoint in
            let on = try place(percent)
            return CGPoint(x: on.x + offset.dx, y: on.y + offset.dy)
        }
        try press(badge)
        try drag(way)
        try release(way[3])
        XCTAssertEqual(positions(id), [51.9, 99.9])
        try moveMark(from: 51.9, to: 0)
        XCTAssertEqual(positions(id), [0.1, 99.9])
        XCTAssertEqual(doc.pathDepth(id)?.changes.map(\.side), [.behind, .inFront])
        XCTAssertNoThrow(try doc.pathDepth(id)?.validate())
    }

    func testClosedPathStopsAtTheSeamAndReverseKeepsThePositions() throws {
        var square = line([[0.3, 0.3], [0.7, 0.3], [0.7, 0.7], [0.3, 0.7]], closed: true)
        let id = try notes(square, changes: [(10, .behind), (60, .inFront)])
        // Across the seam towards the end of the loop: the first mark stays first.
        let way = try [10, 7, 4, 1, 99, 96, 93].map { try place($0) }
        try press(way[0])
        try drag(way)
        try release(way[6])
        XCTAssertEqual(positions(id), [0.1, 60])

        square.direction = .reverse
        try doc.changeMusicNotesPlacement(id, name: "Reverse") { $0.path = square }
        refresh()
        try moveMark(from: 60, to: 40)
        XCTAssertEqual(positions(id)[1], 40, accuracy: 0.2)
    }

    func testACrossingNeverTakesTheMarkOver() throws {
        // A bow tie: the first and the third segment cross in the middle.
        let id = try notes(
            line([[0.2, 0.2], [0.8, 0.8], [0.8, 0.2], [0.2, 0.8]]),
            changes: [(10, .behind)])
        let line = try XCTUnwrap(overlay.polyline(try XCTUnwrap(overlay.path)))
        let crossing = line.passes(near: try place(try crossingPercent()), within: 8)
        XCTAssertEqual(crossing.count, 2)
        let first = crossing.min()! * 100
        // Through the crossing in few, large mouse movements.
        try press(try place(10))
        try drag([try place(first - 4), try place(first), try place(first + 6)])
        XCTAssertEqual(CGFloat(positions(id)[0]), first + 6, accuracy: 0.5)
        try drag([try place(first), try place(first - 6)])
        XCTAssertEqual(CGFloat(positions(id)[0]), first - 6, accuracy: 0.5)
        try release(try place(first - 6))
    }

    /// Halfway along the first segment of the bow tie, which is where it crosses.
    private func crossingPercent() throws -> CGFloat {
        let line = try XCTUnwrap(overlay.polyline(try XCTUnwrap(overlay.path)))
        let a = overlay.viewport(SIMD2(0.2, 0.2))
        let b = overlay.viewport(SIMD2(0.8, 0.8))
        let middle = (a + b) / 2
        let fraction = line.nearest(
            to: CGPoint(x: middle.x, y: middle.y), from: 0, to: 0.4, preferring: 0.2)
        return fraction * 100
    }

    func testACloseParallelStretchDoesNotAttractTheMark() throws {
        // Out and back, a few points apart.
        let id = try notes(
            line([
                [0.2, 0.505], [0.8, 0.505], [0.8, 0.3], [0.85, 0.3], [0.85, 0.495], [0.2, 0.495],
            ]),
            changes: [(10, .behind)])
        let start = try place(10)
        let ahead = try place(20)
        // The pointer drifts onto and beyond the way back while moving ahead.
        let gap = overlay.viewport(SIMD2(0.2, 0.495)).y - overlay.viewport(SIMD2(0.2, 0.505)).y
        try press(start)
        try drag([CGPoint(x: ahead.x, y: ahead.y + CGFloat(gap) * 1.5)])
        try release(CGPoint(x: ahead.x, y: ahead.y + CGFloat(gap) * 1.5))
        XCTAssertEqual(positions(id)[0], 20, accuracy: 0.5)
    }

    func testSurfaceFlowAndOtherZoomLevels() throws {
        let id = doc.identity.layers[6].id
        doc.select(.layer(id))
        for zoom in [nil, 0.5, 1] as [CGFloat?] {
            refresh(zoom: zoom)
            canvas.contentView.scroll(to: .zero)
            let before = try XCTUnwrap(doc.slimeLayer(id))
            let from = CGFloat(before.depth!.changes[0].position)
            surface.scrollToVisible(
                CGRect(origin: try place(from), size: .zero).insetBy(dx: -120, dy: -120))
            try moveMark(from: from, to: from + 6)
            let after = try XCTUnwrap(doc.slimeLayer(id))
            XCTAssertEqual(
                CGFloat(after.depth!.changes[0].position), from + 6, accuracy: 0.5,
                "\(String(describing: zoom))")
            XCTAssertEqual(after.path, before.path)
            XCTAssertEqual(after.configuration, before.configuration)
            XCTAssertEqual(doc.undoManager.undoActionName, WSSMusicNotesText.text("depthMove"))
            doc.undoManager.undo()
            XCTAssertEqual(doc.slimeLayer(id), before)
        }
    }

    // MARK: Context menu

    func testMenuAddsAndRemovesWithOneUndoStepEach() throws {
        let id = try notes(straight)
        let path = doc.musicNotesLayer(id)?.path
        let before = doc.state.workingModel
        let menu = try XCTUnwrap(try contextMenu(try place(50)))
        XCTAssertEqual(menu.items.count, 1)
        XCTAssertTrue(menu.items[0].title.contains("50"))
        try choose(menu)
        XCTAssertEqual(positions(id).count, 3)
        XCTAssertEqual(positions(id)[1], 50, accuracy: 0.2)
        // The section it splits was behind, so the new point switches to the front.
        XCTAssertEqual(doc.pathDepth(id)?.changes.map(\.side), [.behind, .inFront, .inFront])
        XCTAssertEqual(overlay.depthMarks, positions(id))
        XCTAssertEqual(overlay.highlightedMark, 1)
        XCTAssertEqual(doc.musicNotesLayer(id)?.path, path)
        let added = doc.state.workingModel
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)
        doc.undoManager.redo()
        XCTAssertEqual(doc.state.workingModel, added)
        refresh()

        let remove = try XCTUnwrap(try contextMenu(try place(50)))
        XCTAssertEqual(
            remove.items.map(\.title),
            [String(format: WSSMusicNotesText.text("depthRemoveNumber"), 2)])
        try choose(remove)
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertNil(doc.highlightedDepthChange)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, added)

        // Away from the path there is no menu.
        XCTAssertNil(try contextMenu(CGPoint(x: try place(50).x, y: try place(50).y - 60)))
    }

    func testMenuStopsAtEightAndNeedsEnabledDepthAndAVisibleLayer() throws {
        let id = try notes(straight, changes: [])
        for percent in [10, 20, 30, 40, 50, 60, 70, 80] as [CGFloat] {
            try choose(try contextMenu(try place(percent)))
        }
        XCTAssertEqual(positions(id).count, WSSMusicNotesDepth.maximumChanges)
        XCTAssertEqual(positions(id), positions(id).sorted())
        let full = try XCTUnwrap(try contextMenu(try place(90)))
        XCTAssertEqual(full.items.map(\.title), [WSSMusicNotesText.text("depthLimit")])
        XCTAssertFalse(full.items[0].isEnabled)
        // An existing mark can still be removed.
        XCTAssertTrue(try XCTUnwrap(try contextMenu(try place(10))).items[0].isEnabled)

        try doc.changeMusicNotesPlacement(id, name: "Off") { $0.depth?.enabled = false }
        refresh()
        XCTAssertNil(canvas.depthMarkHit(at: try place(10)))
        let off = try XCTUnwrap(try contextMenu(try place(10)))
        XCTAssertEqual(off.items.map(\.title), [WSSMusicNotesText.text("depthMenuDisabled")])
        XCTAssertFalse(off.items[0].isEnabled)
        doc.undoManager.undo()
        refresh()

        // A hidden target leaves the depth without effect; the points stay editable.
        try doc.setVisibility(false, layer: doc.identity.layers[0].id)
        refresh()
        XCTAssertTrue(overlay.depthSides.isEmpty)
        try moveMark(from: 10, to: 14)
        XCTAssertEqual(positions(id)[0], 14, accuracy: 0.2)

        let place14 = try place(14)
        try doc.setVisibility(false, layer: id)
        refresh()
        XCTAssertNil(canvas.depthMarkHit(at: place14))
        XCTAssertNil(try contextMenu(place14))
        try doc.setVisibility(true, layer: id)
        doc.select(.layer(doc.identity.layers[0].id))
        refresh()
        XCTAssertNil(canvas.depthMarkHit(at: place14))
        XCTAssertNil(canvas.depthMenu(at: place14))
    }

    func testMenuOffersBothStretchesOfACrossing() throws {
        let id = try notes(
            line([[0.2, 0.2], [0.8, 0.8], [0.8, 0.2], [0.2, 0.8]]), changes: [])
        let menu = try XCTUnwrap(try contextMenu(try place(try crossingPercent())))
        XCTAssertEqual(menu.items.count, 2)
        XCTAssertNotEqual(menu.items[0].title, menu.items[1].title)
        try choose(menu, 1)
        XCTAssertEqual(positions(id).count, 1)
    }

    // MARK: Other canvas tools

    func testPathEditingKeepsAnchorsAndNeverGetsOneFromAMark() throws {
        // A third anchor exactly under the first change point.
        let id = try notes(
            line([[0.1, 0.5], [0.5, 0.5], [0.9, 0.5]]), changes: [(50, .behind), (75, .inFront)])
        doc.beginMusicNotesPathEditing(id)
        refresh()
        let path = try XCTUnwrap(doc.musicNotesLayer(id)?.path)
        // The anchor wins where it coincides with a mark.
        let anchor = try place(50)
        try press(anchor)
        XCTAssertNotNil(doc.musicNotesPathGesture)
        XCTAssertNil(doc.depthDrag)
        try release(anchor)
        // The other mark moves, also on a double click, without a new anchor.
        let mark = try place(75)
        try press(mark, clicks: 2)
        try release(mark)
        XCTAssertEqual(doc.musicNotesLayer(id)?.path, path)
        try moveMark(from: 75, to: 85)
        XCTAssertEqual(positions(id)[1], 85, accuracy: 0.2)
        XCTAssertEqual(doc.musicNotesLayer(id)?.path, path)
        XCTAssertEqual(doc.musicNotesPathEditLayer, id)
        // Away from marks a double click still inserts an anchor.
        try press(try place(25), clicks: 2)
        try release(try place(25))
        XCTAssertEqual(doc.musicNotesLayer(id)?.path?.anchors.count, 4)
        XCTAssertEqual(positions(id)[1], 85, accuracy: 0.2)
    }

    func testMovementFrameAndSpacePanStayAsBefore() throws {
        let id = try notes(straight)
        let region = try XCTUnwrap(doc.musicNotesLayer(id)).region
        let depth = doc.pathDepth(id)
        XCTAssertEqual(doc.transformModeLayer, id)
        // Inside the frame, away from marks, a drag still moves the whole layer.
        let free = CGPoint(x: try place(50).x, y: try place(50).y - 80)
        try press(free)
        try drag([CGPoint(x: free.x + 30, y: free.y)])
        try release(CGPoint(x: free.x + 30, y: free.y))
        XCTAssertNotEqual(doc.musicNotesLayer(id)?.region.x, region.x)
        XCTAssertEqual(doc.pathDepth(id), depth)
        doc.undoManager.undo()
        refresh()

        doc.canvasSpaceDown = true
        let before = doc.state.workingModel
        try moveMark(from: 30, to: 45)
        doc.canvasSpaceDown = false
        XCTAssertEqual(doc.state.workingModel, before)
        // The overlay takes no clicks itself.
        XCTAssertNil(overlay.hitTest(try place(30)))
    }

    func testMenuTextsInBothLanguages() {
        for key in [
            "depthMove", "depthAddHere", "depthRemoveNumber", "depthLimit", "depthMenuDisabled",
            "depthMarkHelp",
        ] {
            let de = Localization.string(key: "editor.musicNotes." + key, language: "de")
            let en = Localization.string(key: "editor.musicNotes." + key, language: "en")
            XCTAssertNotEqual(de, en, key)
            XCTAssertNotEqual(de, "Wupsy", key)
        }
    }
}

@MainActor final class WSSDepthCanvasSetupTests: XCTestCase {
    func testFailureAfterOpeningBeforeCanvasLookup() async throws {
        enum SetupFailure: Error { case expected }
        let harness = WSSDepthCanvasEditingTests()
        var opened: NSWindow?
        do {
            try await harness.prepare { window in
                opened = window
                XCTAssertTrue(window.isVisible)
                throw SetupFailure.expected
            }
            XCTFail("Setup unexpectedly completed")
        } catch SetupFailure.expected {
            // Exercise the same teardown as XCTest after a failed setUp.
        } catch {
            try await harness.tearDown()
            throw error
        }
        try await harness.tearDown()
        XCTAssertFalse(harness.hasSetupState)
        let window = try XCTUnwrap(opened)
        XCTAssertFalse(window.isVisible)
        XCTAssertFalse(window.isMiniaturized)
        XCTAssertNil(window.attachedSheet)
    }
}
