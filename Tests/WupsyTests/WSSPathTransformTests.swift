import AppKit
import XCTest
import simd

@testable import Wupsy

/// Moving, scaling, turning and mirroring whole paths. Gestures are mouse events
/// sent to the canvas of a real editor window.
@MainActor final class WSSPathTransformTests: XCTestCase {
    private typealias Side = WSSMusicNotesDepth.Side
    private typealias Region = WSSSceneDocumentV1.Region
    private var fixtures: WSSEditorLivePreviewTests!
    private var doc: WSSEditorDocument!
    private var controller: WSSEditorWindowController!
    private var window: NSWindow!
    private var canvas: WSSCanvasScrollView!

    private var surface: WSSStaticCanvasSurface { canvas.surface }
    private var overlay: WSSMusicNotesPathOverlay { canvas.surface.musicNotesPathOverlay }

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

    /// A lopsided curve that crosses itself, with a hard corner, in a wide rectangle.
    private static let anchors: [WSSMusicNotesPath.Anchor] = [
        .init(position: [0.05, 0.2], incoming: [0.05, 0.2], outgoing: [0.4, 0.25]),
        .init(position: [0.7, 0.8], incoming: [0.65, 0.5], outgoing: [0.75, 0.98]),
        .init(position: [0.35, 0.75], incoming: [0.4, 0.98], outgoing: [0.35, 0.75]),
        .init(position: [0.9, 0.15], incoming: [0.9, 0.15], outgoing: [0.9, 0.15]),
    ]
    private static let wide = Region(x: 390, y: 260, width: 500, height: 200)

    private func notes(
        closed: Bool = false, direction: WSSMusicNotesPath.Direction = .forward,
        region: Region? = nil, changes: [Float] = [12, 41, 63, 88]
    ) throws -> WSSLayerID {
        let region = region ?? Self.wide
        try doc.addMusicNotes()
        let id = try XCTUnwrap(doc.selection?.layer)
        try doc.setMusicNotesPathEnabled(true, layer: id)
        try doc.changeMusicNotesPlacement(id, name: "Setup") {
            $0.region = region
            $0.path = .init(
                enabled: true, closed: closed, direction: direction, anchors: Self.anchors)
        }
        if !changes.isEmpty {
            try doc.setDepthTarget(doc.identity.layers[0].id, for: id)
            try doc.changeMusicNotesPlacement(id, name: "Setup") {
                $0.depth?.changes = changes.enumerated().map {
                    .init(position: $0.element, side: $0.offset % 2 == 0 ? .behind : .inFront)
                }
            }
        }
        doc.undoManager.removeAllActions()
        refresh()
        return id
    }

    private func layer(_ id: WSSLayerID) throws -> any WSSPathLayer {
        try XCTUnwrap(doc.pathLayer(id))
    }

    /// All anchors and grips in scene units.
    private func points(_ id: WSSLayerID) throws -> [SIMD2<Double>] {
        let layer = try layer(id)
        let region = layer.region
        return try XCTUnwrap(layer.path).anchors.flatMap {
            [$0.position, $0.incoming, $0.outgoing]
        }.map {
            SIMD2(Double(region.x), Double(region.y))
                + $0 * SIMD2(Double(region.width), Double(region.height))
        }
    }

    private func center(_ region: Region) -> SIMD2<Double> {
        SIMD2(Double(region.x + region.width / 2), Double(region.y + region.height / 2))
    }

    /// The point at a share of the path length, in scene units.
    private func point(_ id: WSSLayerID, percent: Float) throws -> SIMD2<Double> {
        let layer = try layer(id)
        let line = try XCTUnwrap(layer.path).staffCenterline(
            scale: SIMD2(Double(layer.region.width), Double(layer.region.height)))
        let target = percent / 100
        let upper = try XCTUnwrap(line.progress.firstIndex { $0 >= target })
        let lower = max(0, upper - 1)
        let span = line.progress[upper] - line.progress[lower]
        let share = span > 0 ? Double((target - line.progress[lower]) / span) : 0
        return SIMD2(Double(layer.region.x), Double(layer.region.y)) + line.origin
            + line.points[lower] + (line.points[upper] - line.points[lower]) * share
    }

    private func changes(_ id: WSSLayerID) -> [Float] {
        doc.pathDepth(id)?.changes.map(\.position) ?? []
    }

    private func assertNear(
        _ a: SIMD2<Double>, _ b: SIMD2<Double>, _ accuracy: Double = 0.01, _ message: String = "",
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertLessThanOrEqual(
            simd_distance(a, b), accuracy, "\(a) \(b) \(message)", file: file, line: line)
    }

    /// Applies the change and compares every anchor, grip and depth place with
    /// the given mapping of scene points.
    private func check(
        _ change: WSSPathTransform, _ id: WSSLayerID,
        _ map: (SIMD2<Double>, _ center: SIMD2<Double>) -> SIMD2<Double>,
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let before = doc.state.workingModel
        let old = try XCTUnwrap(try layer(id).path)
        let middle = center(try layer(id).region)
        let expected = try points(id).map { map($0, middle) }
        let places = try changes(id).map { map(try point(id, percent: $0), middle) }
        let sides = doc.pathDepth(id)?.changes.map(\.side)
        let oldChanges = changes(id)
        try doc.transformPath(change, layer: id)
        for (a, b) in zip(try points(id), expected) {
            assertNear(a, b, 0.01, "\(change)", file: file, line: line)
        }
        for (position, place) in zip(changes(id), places) {
            assertNear(
                try point(id, percent: position), place, 0.2, "\(change)", file: file, line: line)
        }
        if !change.stretches { XCTAssertEqual(changes(id), oldChanges, file: file, line: line) }
        let new = try XCTUnwrap(try layer(id).path)
        XCTAssertEqual(new.closed, old.closed, file: file, line: line)
        XCTAssertEqual(new.direction, old.direction, file: file, line: line)
        XCTAssertEqual(new.anchors.count, old.anchors.count, file: file, line: line)
        XCTAssertEqual(doc.pathDepth(id)?.changes.map(\.side), sides, file: file, line: line)
        // Nothing but the path, its rectangle and the places along it changes.
        var expectedNotes = try XCTUnwrap(
            before.layers.compactMap { layer -> WSSMusicNotesLayer? in
                if case .musicNotes(let notes) = layer.content { return notes }
                return nil
            }.last, file: file, line: line)
        let result = try XCTUnwrap(doc.musicNotesLayer(id), file: file, line: line)
        expectedNotes.path = result.path
        expectedNotes.region = result.region
        expectedNotes.depth = result.depth.map { depth in
            var value = depth
            value.changes = depth.changes
            return value
        }
        expectedNotes.anchorPosition = result.anchorPosition
        XCTAssertEqual(result, expectedNotes, file: file, line: line)
        XCTAssertEqual(doc.undoManager.undoActionName, WSSPathTransformText.text(change.undoKey))
        let after = doc.state.workingModel
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, before, file: file, line: line)
        doc.undoManager.redo()
        XCTAssertEqual(doc.state.workingModel, after, file: file, line: line)
        doc.undoManager.undo()
        doc.undoManager.removeAllActions()
    }

    private func rotation(_ degrees: Double) -> (SIMD2<Double>, SIMD2<Double>) -> SIMD2<Double> {
        { point, center in
            let angle = degrees * .pi / 180
            let d = point - center
            return center
                + SIMD2(
                    d.x * cos(angle) - d.y * sin(angle), d.x * sin(angle) + d.y * cos(angle))
        }
    }

    func testEveryChangeKeepsTheCurveAndItsDepthPlaces() throws {
        for (closed, direction) in [
            (false, WSSMusicNotesPath.Direction.forward), (true, .reverse),
        ] {
            let id = try notes(closed: closed, direction: direction)
            try check(.move(x: 37.5, y: -400), id) { p, _ in p + SIMD2(37.5, -400) }
            try check(.scale(x: 1.6, y: 1.6), id) { p, c in c + (p - c) * 1.6 }
            try check(.scale(x: 0.4, y: 2.5), id) { p, c in c + (p - c) * SIMD2(0.4, 2.5) }
            try check(.scale(x: 1.25, y: 0.8), id) { p, c in c + (p - c) * SIMD2(1.25, 0.8) }
            try check(.mirrorHorizontally, id) { p, c in SIMD2(2 * c.x - p.x, p.y) }
            try check(.mirrorVertically, id) { p, c in SIMD2(p.x, 2 * c.y - p.y) }
            for degrees in [90, 180, -90, 270, 33.7, -135, 1] {
                try check(.rotate(degrees: degrees), id, rotation(degrees))
            }
        }
    }

    /// A figure eight passes its middle twice. Each change point there has to
    /// stay on its own pass when the rectangle is stretched.
    func testStretchingKeepsChangePointsOnTheirOwnPassOfACrossing() throws {
        let id = try notes(changes: [])
        try doc.changeMusicNotesPath(id, name: "Setup") {
            $0?.anchors = [
                .init(position: [0.1, 0.1], incoming: [0.1, 0.1], outgoing: [0.1, 0.1]),
                .init(position: [0.9, 0.9], incoming: [0.9, 0.9], outgoing: [0.9, 0.9]),
                .init(position: [0.9, 0.1], incoming: [0.9, 0.1], outgoing: [0.9, 0.1]),
                .init(position: [0.1, 0.9], incoming: [0.1, 0.9], outgoing: [0.1, 0.9]),
            ]
        }
        let path = try XCTUnwrap(try layer(id).path)
        let diagonal = simd_length(SIMD2<Double>(400, 160))
        let total = 2 * diagonal + 160
        let crossings = [
            Float(diagonal / 2 / total * 100), Float((diagonal * 1.5 + 160) / total * 100),
        ]
        let map = try XCTUnwrap(
            try path.stretchMap(from: [500, 200], to: [200, 900]))
        let longDiagonal = simd_length(SIMD2<Double>(160, 720))
        let newTotal = 2 * longDiagonal + 720
        XCTAssertEqual(map(crossings[0]), Float(longDiagonal / 2 / newTotal * 100), accuracy: 0.01)
        XCTAssertEqual(
            map(crossings[1]), Float((longDiagonal * 1.5 + 720) / newTotal * 100), accuracy: 0.01)
        // Proportional changes name no new places.
        XCTAssertNil(try path.stretchMap(from: [500, 200], to: [1250, 500]))
        // There and back gives the old percentages.
        let back = try XCTUnwrap(try path.stretchMap(from: [200, 900], to: [500, 200]))
        for value: Float in [3, 27, 50, 71.5, 99] {
            XCTAssertEqual(back(map(value)), value, accuracy: 0.01)
        }
    }

    func testASingleSymbolStaysAtItsPlaceAndPerspectiveStays() throws {
        let id = try notes(changes: [])
        try doc.changeMusicNotesPlacement(id, name: "Setup") {
            $0.placement = .anchoredSingle
            $0.anchorPosition = 30
            var perspective = WSSPathPerspective()
            perspective.enabled = true
            perspective.end = 40
            $0.perspective = perspective
        }
        let before = try XCTUnwrap(doc.musicNotesLayer(id))
        let place = try point(id, percent: 30)
        let middle = center(before.region)
        try doc.transformPath(.scale(x: 0.5, y: 2), layer: id)
        let after = try XCTUnwrap(doc.musicNotesLayer(id))
        XCTAssertNotEqual(after.anchorPosition, 30)
        assertNear(
            try point(id, percent: try XCTUnwrap(after.anchorPosition)),
            middle + (place - middle) * SIMD2(0.5, 2), 0.2)
        XCTAssertEqual(after.perspective, before.perspective)
        XCTAssertEqual(after.notes, before.notes)
        try doc.transformPath(.rotate(degrees: 50), layer: id)
        XCTAssertEqual(doc.musicNotesLayer(id)?.anchorPosition, after.anchorPosition)
        XCTAssertEqual(doc.musicNotesLayer(id)?.perspective, before.perspective)
    }

    /// Notes are drawn at most 48 % as large as the shorter side.
    private func drawnSize(_ id: WSSLayerID) throws -> Float {
        let notes = try XCTUnwrap(doc.musicNotesLayer(id))
        return min(notes.notes.size, min(notes.region.width, notes.region.height) * 0.48)
    }

    func testTurningAndMirroringKeepTheDrawnNoteSize() throws {
        let id = try notes()
        // Once with the limit idle, once with it in force (200 * 0.48 = 96).
        for size: Float in [48, 150] {
            try doc.changeMusicNotes(id, name: "Setup") { $0.size = size }
            let drawn = try drawnSize(id)
            for change: WSSPathTransform in [
                .rotate(degrees: 90), .rotate(degrees: 180), .rotate(degrees: 270),
                .mirrorHorizontally, .mirrorVertically,
            ] {
                try doc.transformPath(change, layer: id)
                XCTAssertEqual(try drawnSize(id), drawn, "\(change)")
                doc.undoManager.undo()
            }
            for degrees in stride(from: 5.0, to: 360, by: 17) {
                try doc.transformPath(.rotate(degrees: degrees), layer: id)
                if size == 48 {
                    XCTAssertEqual(try drawnSize(id), drawn, "\(degrees)")
                } else {
                    XCTAssertGreaterThanOrEqual(try drawnSize(id), drawn, "\(degrees)")
                }
                doc.undoManager.undo()
            }
        }
    }

    /// A flat curve with the limit in force: a small turn keeps the size, a steep
    /// one needs two long sides and draws the notes at their full size.
    func testTheOneCaseInWhichATurnEnlargesNotes() throws {
        let id = try notes(changes: [])
        try doc.changeMusicNotesPath(id, name: "Setup") {
            $0?.anchors = [
                .init(position: [0.1, 0.5], incoming: [0.1, 0.5], outgoing: [0.1, 0.5]),
                .init(position: [0.9, 0.5], incoming: [0.9, 0.5], outgoing: [0.9, 0.5]),
            ]
        }
        try doc.changeMusicNotesPlacement(id, name: "Setup") {
            $0.region = .init(x: 200, y: 300, width: 800, height: 60)
            $0.notes.size = 100
        }
        XCTAssertEqual(try drawnSize(id), 28.8, accuracy: 0.01)
        try doc.transformPath(.rotate(degrees: 2), layer: id)
        XCTAssertEqual(try drawnSize(id), 28.8, accuracy: 0.01)
        try doc.transformPath(.rotate(degrees: 43), layer: id)
        XCTAssertEqual(try drawnSize(id), 100)
        XCTAssertEqual(doc.musicNotesLayer(id)?.notes.size, 100)
    }

    func testRepeatedTurnsReturnWithoutDriftOrGrowth() throws {
        let id = try notes()
        let start = try points(id)
        let percentages = changes(id)
        for _ in 0..<12 { try doc.transformPath(.rotate(degrees: 30), layer: id) }
        for (a, b) in zip(try points(id), start) { assertNear(a, b, 0.05) }
        XCTAssertEqual(changes(id), percentages)
        let region = try layer(id).region
        XCTAssertEqual(center(region).x, center(Self.wide).x, accuracy: 0.01)
        XCTAssertEqual(center(region).y, center(Self.wide).y, accuracy: 0.01)
        XCTAssertLessThanOrEqual(region.width, Self.wide.width + 2)
        XCTAssertLessThanOrEqual(region.height, Self.wide.height + 2)
    }

    func testPathsOutsideTheImageStayExact() throws {
        let id = try notes(region: .init(x: -900, y: 1500, width: 500, height: 200))
        try check(.rotate(degrees: 71), id, rotation(71))
        try check(.mirrorVertically, id) { p, c in SIMD2(p.x, 2 * c.y - p.y) }
    }

    func testAFlatStretchIsSampledByAFinerTable() throws {
        // Rejected before the refinement of open paths: so flat that the 513 sample
        // table could not follow it within two units. Now a finer table does.
        let id = try notes()
        let before = doc.state.workingModel
        try doc.transformPath(.scale(x: 3, y: 0.5), layer: id)
        XCTAssertNotEqual(doc.state.workingModel, before)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, before)
    }

    func testInvalidResultsChangeNothing() throws {
        let id = try notes()
        let before = doc.state.workingModel
        for change: WSSPathTransform in [
            .scale(x: 20, y: 20), .scale(x: 0.001, y: 1), .scale(x: 0, y: 1),
            .scale(x: -1, y: 1), .move(x: 2_000_000, y: 0), .rotate(degrees: .infinity),
        ] {
            XCTAssertThrowsError(try doc.transformPath(change, layer: id), "\(change)")
            XCTAssertEqual(doc.state.workingModel, before)
            XCTAssertFalse(doc.undoManager.canUndo)
        }
    }

    func testSlimeSharesTheChangesAndKeepsItsOwnLimits() async throws {
        let id = doc.identity.layers[6].id
        doc.select(.layer(id))
        refresh()
        let original = try XCTUnwrap(doc.slimeLayer(id))
        for change: WSSPathTransform in [
            .move(x: 20, y: 10), .rotate(degrees: 25), .rotate(degrees: 90),
            .mirrorHorizontally, .mirrorVertically, .scale(x: 0.8, y: 0.8),
            .scale(x: 0.7, y: 0.9),
        ] {
            let middle = center(original.region)
            let places = try changes(id).map { try point(id, percent: $0) }
            try doc.transformPath(change, layer: id)
            let result = try XCTUnwrap(doc.slimeLayer(id))
            XCTAssertEqual(result.configuration, original.configuration, "\(change)")
            XCTAssertEqual(result.perspective, original.perspective)
            XCTAssertEqual(result.path?.closed, false)
            XCTAssertEqual(result.depth?.target, original.depth?.target)
            if case .scale(let x, let y) = change {
                for (position, place) in zip(changes(id), places) {
                    assertNear(
                        try point(id, percent: position),
                        middle + (place - middle) * SIMD2(x, y), 0.2)
                }
            } else {
                XCTAssertEqual(result.depth, original.depth)
            }
            doc.undoManager.undo()
            XCTAssertEqual(doc.slimeLayer(id), original)
        }
        // A much longer path needs a longer interval: refused with the reason.
        XCTAssertThrowsError(try doc.transformPath(.scale(x: 6, y: 6), layer: id)) {
            XCTAssertFalse(EditorErrorPresentation.message($0).isEmpty)
        }
        XCTAssertEqual(doc.slimeLayer(id), original)

        try doc.transformPath(.rotate(degrees: 40), layer: id)
        try doc.transformPath(.scale(x: 0.8, y: 0.6), layer: id)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, doc.state.workingModel)
    }

    func testSavedMusicNotesReopenUnchanged() async throws {
        let id = try notes()
        try doc.transformPath(.rotate(degrees: 33), layer: id)
        try doc.transformPath(.scale(x: 1.3, y: 0.7), layer: id)
        try doc.transformPath(.mirrorHorizontally, layer: id)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, doc.state.workingModel)
    }

    // MARK: Mouse

    private func event(
        _ type: NSEvent.EventType, _ scene: SIMD2<Double>, _ flags: NSEvent.ModifierFlags
    ) throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.mouseEvent(
                with: type, location: surface.convert(overlay.view(scene), to: nil),
                modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                pressure: 1))
    }

    private func press(_ scene: SIMD2<Double>, flags: NSEvent.ModifierFlags = []) throws {
        surface.scrollToVisible(
            CGRect(origin: overlay.view(scene), size: .zero).insetBy(dx: -60, dy: -60))
        surface.mouseDown(with: try event(.leftMouseDown, scene, flags))
    }
    private func move(_ scene: SIMD2<Double>, flags: NSEvent.ModifierFlags = []) throws {
        surface.mouseDragged(with: try event(.leftMouseDragged, scene, flags))
        refresh(zoom: canvas.presentationZoom)
    }
    private func release(_ scene: SIMD2<Double>) throws {
        surface.mouseUp(with: try event(.leftMouseUp, scene, []))
        refresh(zoom: canvas.presentationZoom)
    }
    private func drag(
        _ from: SIMD2<Double>, _ to: SIMD2<Double>, flags: NSEvent.ModifierFlags = []
    ) throws {
        try press(from, flags: flags)
        try move(to, flags: flags)
        try release(to)
    }
    private func escape() throws {
        let event = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        try XCTUnwrap(window.firstResponder).keyDown(with: event)
        refresh(zoom: canvas.presentationZoom)
    }

    private func frame(_ id: WSSLayerID) throws {
        XCTAssertTrue(doc.activateTransformMode(id))
        refresh(zoom: canvas.presentationZoom)
    }

    /// The round handle above the frame, in scene units.
    private func rotationHandle(_ region: Region) -> SIMD2<Double> {
        center(region)
            + SIMD2(0, Double(region.height) / 2 + 28 / Double(overlay.zoom))
    }

    private func turned(_ point: SIMD2<Double>, _ middle: SIMD2<Double>, _ degrees: Double)
        -> SIMD2<Double>
    {
        rotation(degrees)(point, middle)
    }

    func testTheRoundHandleTurnsThePathAsOneUndoStep() throws {
        let music = try notes()
        let slime = doc.identity.layers[6].id
        for (id, zoom) in [(music, CGFloat?.none), (music, 0.5), (music, 2), (slime, nil)] {
            doc.select(.layer(id))
            refresh(zoom: zoom)
            try frame(id)
            let before = doc.state.workingModel
            let region = try layer(id).region
            let middle = center(region)
            let handle = rotationHandle(region)
            let degrees = id == slime ? 20.0 : 40
            let target = turned(handle, middle, degrees)
            let expected = try points(id).map { turned($0, middle, degrees) }
            let oldChanges = changes(id)
            try press(handle)
            try move(turned(handle, middle, degrees / 2))
            XCTAssertNotEqual(doc.state.workingModel, before, "The canvas follows the drag")
            try move(target)
            try release(target)
            // Event positions are rounded to view points.
            for (a, b) in zip(try points(id), expected) {
                assertNear(a, b, 6 / Double(overlay.zoom))
            }
            XCTAssertEqual(changes(id), oldChanges)
            XCTAssertEqual(doc.undoManager.undoActionName, WSSPathTransformText.text("rotateUndo"))
            doc.undoManager.undo()
            XCTAssertEqual(doc.state.workingModel, before)
            XCTAssertFalse(doc.undoManager.canUndo)
            // Escape during the drag restores everything and records nothing.
            refresh(zoom: zoom)
            try frame(id)
            try press(handle)
            try move(target)
            try escape()
            XCTAssertEqual(doc.state.workingModel, before)
            try release(target)
            XCTAssertEqual(doc.state.workingModel, before)
            XCTAssertFalse(doc.undoManager.canUndo)
            doc.undoManager.removeAllActions()
        }
    }

    func testCornersStretchFreelyAndShiftKeepsTheProportions() throws {
        let music = try notes()
        let slime = doc.identity.layers[6].id
        for id in [music, slime] {
            doc.select(.layer(id))
            refresh()
            try frame(id)
            let before = doc.state.workingModel
            let region = try layer(id).region
            let low = SIMD2(Double(region.x), Double(region.y))
            let size = SIMD2(Double(region.width), Double(region.height))
            let corner = low + size
            // Free: only wider. Change points stay at their points of the curve.
            let oldChanges = changes(id)
            let places = try oldChanges.map { try point(id, percent: $0) }
            try drag(corner, corner - SIMD2(size.x * 0.3, 0))
            let free = try layer(id).region
            XCTAssertEqual(Double(free.height), size.y, accuracy: 4)
            XCTAssertEqual(Double(free.width), size.x * 0.7, accuracy: 4)
            // A straight path keeps its percentages even when stretched.
            if id == music { XCTAssertNotEqual(changes(id), oldChanges) }
            let factor = SIMD2(
                Double(free.width) / size.x, Double(free.height) / size.y)
            for (position, place) in zip(changes(id), places) {
                assertNear(
                    try point(id, percent: position),
                    SIMD2(Double(free.x), Double(free.y)) + (place - low) * factor, 0.5)
            }
            doc.undoManager.undo()
            XCTAssertEqual(doc.state.workingModel, before)
            // With Shift both sides shrink alike and percentages stay.
            refresh()
            try frame(id)
            try drag(corner, corner - SIMD2(size.x * 0.3, 0), flags: .shift)
            let even = try layer(id).region
            XCTAssertEqual(
                Double(even.width / even.height), size.x / size.y, accuracy: 0.001)
            XCTAssertLessThan(Double(even.width), size.x)
            XCTAssertEqual(changes(id), oldChanges)
            doc.undoManager.undo()
            // Moving the frame changes no percentage.
            refresh()
            try frame(id)
            try drag(low + size * 0.5, low + size * 0.5 + SIMD2(60, 40))
            XCTAssertEqual(changes(id), oldChanges)
            XCTAssertEqual(
                try layer(id).path,
                before.layers[
                    try XCTUnwrap(
                        doc.identity.layers.firstIndex { $0.id == id })
                ].content.pathLayer?.path)
            doc.undoManager.undo()
            XCTAssertEqual(doc.state.workingModel, before)
            doc.undoManager.removeAllActions()
        }
    }

    /// Dragging out and back within one gesture ends exactly where it began.
    func testAStretchDraggedBackLeavesNoTrace() throws {
        let id = try notes()
        try frame(id)
        let before = doc.state.workingModel
        let corner = SIMD2(
            Double(Self.wide.x + Self.wide.width), Double(Self.wide.y + Self.wide.height))
        try press(corner)
        try move(corner + SIMD2(150, -90))
        try move(corner + SIMD2(-200, 60))
        try move(corner)
        try release(corner)
        let after = try XCTUnwrap(doc.musicNotesLayer(id))
        XCTAssertEqual(Double(after.region.width), Double(Self.wide.width), accuracy: 2)
        for (a, b) in zip(changes(id), [12, 41, 63, 88]) {
            XCTAssertEqual(a, Float(b), accuracy: 0.3)
        }
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, before)
    }

    func testTheHandleExistsOnlyWithTheFrameOfAPath() throws {
        let id = try notes()
        func allowsRotation() throws -> Bool {
            let index = try XCTUnwrap(doc.identity.layers.firstIndex { $0.id == id })
            return doc.workingScene.layers[index].allowsCanvasRotation
        }
        XCTAssertTrue(try allowsRotation())
        // Anchor editing has no frame handles: nothing turns.
        doc.beginMusicNotesPathEditing(id)
        refresh()
        let before = doc.state.workingModel
        let handle = rotationHandle(Self.wide)
        try drag(handle, turned(handle, center(Self.wide), 45))
        XCTAssertEqual(doc.state.workingModel, before)
        // Neither while the pen is on, where the inspector controls are off too.
        doc.beginPathDrawing(id, extending: false)
        refresh()
        XCTAssertFalse(doc.canTransformPath(id))
        try doc.transformPath(.mirrorVertically, layer: id)
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertTrue(doc.cancelPathDrawing())
        // Numbers work during anchor editing, which stays on.
        doc.beginMusicNotesPathEditing(id)
        try doc.transformPath(.mirrorVertically, layer: id)
        XCTAssertEqual(doc.musicNotesPathEditLayer, id)
        XCTAssertNotEqual(doc.state.workingModel, before)
        doc.undoManager.undo()
        // A path that is not followed has no handle.
        try doc.setMusicNotesPathEnabled(false, layer: id)
        XCTAssertFalse(try allowsRotation())
        XCTAssertFalse(doc.canTransformPath(id))
    }

    func testTransformTextsInBothLanguages() {
        for key in [
            "title", "help", "angle", "rotate", "rotateLeft", "rotateRight", "mirrorHorizontal",
            "mirrorVertical", "size", "scale", "width", "height", "stretch", "moveX", "moveY",
            "move", "moveUndo", "rotateUndo", "scaleUndo", "mirrorUndo",
        ] {
            let english = WSSPathTransformText.text(key, language: "en")
            let german = WSSPathTransformText.text(key, language: "de")
            XCTAssertFalse(english.hasPrefix("editor."), key)
            XCTAssertFalse(german.hasPrefix("editor."), key)
        }
    }
}
