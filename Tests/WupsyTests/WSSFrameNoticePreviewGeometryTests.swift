import AppKit
import XCTest
import simd

@testable import Wupsy

@MainActor enum NoticeGeometryEditor {
    /// Opens `document` in an editor window. `preparePreview` replaces the preview
    /// preparation, so a test decides when the preview is current.
    static func withWindow(
        _ document: WSSSceneDocumentV1, size: NSSize, folderName: String, title: String,
        preparePreview: WSSEditorDocument.PreviewPrepare? = nil,
        _ body: (WSSEditorDocument, NSWindow) async throws -> Void
    ) async throws {
        let fixtures = WSSNativeSceneTests()
        try fixtures.setUpWithError()
        defer { try? fixtures.tearDownWithError() }
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: document.encoded()) as? [String: Any])
        let folder = try fixtures.fixture(object, name: "Wallpapers/WSS/\(folderName)")
        let item = Wallpaper(
            title: title, path: folder.appendingPathComponent("scene.wss.json").path,
            root: folder.path, kind: .scene,
            managed: .init(directory: "WSS/\(folderName)", entry: "scene.wss.json"),
            sceneSource: .nativeWSS)
        let loaded = try await WSSEditorProjectLoader().load(item)
        let editor = WSSEditorDocument(
            project: loaded, save: { _ in throw CancellationError() },
            preparePreview: preparePreview)
        let controller = WSSEditorWindowController(document: editor, onClose: {})
        controller.showWindow(nil)
        let opened = controller.window
        var failure: Error?
        do {
            let window = try XCTUnwrap(opened)
            window.setContentSize(size)
            try await body(editor, window)
        } catch {
            failure = error
        }

        // Keep the fixture alive through preview cleanup, even when the body throws.
        editor.close()
        controller.close()
        func checkClosed() {
            XCTAssertTrue(editor.closed)
            XCTAssertFalse(opened?.isVisible ?? false)
            XCTAssertFalse(opened?.isMiniaturized ?? false)
        }
        checkClosed()
        await Task.yield()
        checkClosed()
        await editor.waitForDraftCleanup()
        checkClosed()
        if let failure { throw failure }
    }
}

/// Notices must not move what they lie over: the frame notice on the canvas and the
/// update status on the live preview. Real editor windows; mouse events go to the view
/// AppKit's hit testing finds; positions are measured in window coordinates. Synthetic
/// scenes only.
@MainActor final class WSSFrameNoticePreviewGeometryTests: XCTestCase {
    typealias Document = WSSSceneDocumentV1

    let scenes = WSSPathGroupChangeTests()
    let canvasTests = WSSPathNoticeCanvasGeometryTests()

    // MARK: Window

    func withWindow(
        _ document: Document, size: NSSize,
        preparePreview: WSSEditorDocument.PreviewPrepare? = nil,
        _ body: (WSSEditorDocument, NSWindow) async throws -> Void
    ) async throws {
        try await NoticeGeometryEditor.withWindow(
            document, size: size, folderName: "NoticeGeometry", title: "Notice geometry",
            preparePreview: preparePreview
        ) { editor, window in
            window.contentView?.layoutSubtreeIfNeeded()
            try await settle(window)
            try await body(editor, window)
        }
    }

    func settle(_ window: NSWindow) async throws {
        for _ in 0..<6 {
            try await Task.sleep(for: .milliseconds(15))
            window.contentView?.layoutSubtreeIfNeeded()
        }
    }

    func find<T: NSView>(_ type: T.Type, in view: NSView?) -> T? {
        guard let view else { return nil }
        if let found = view as? T { return found }
        return view.subviews.lazy.compactMap { self.find(type, in: $0) }.first
    }

    func count<T: NSView>(_ type: T.Type, in view: NSView?) -> Int {
        guard let view else { return 0 }
        return (view is T ? 1 : 0) + view.subviews.map { count(type, in: $0) }.reduce(0, +)
    }

    func rect(_ r: CGRect) -> String {
        String(format: "(%.1f, %.1f, %.1f × %.1f)", r.minX, r.minY, r.width, r.height)
    }

    // MARK: Live preview

    /// Holds preview preparations until released; returns the loaded resources, so
    /// the surface keeps its player and only the status changes.
    @MainActor final class Gate {
        var closed = false
        private var waiters: [CheckedContinuation<Void, Never>] = []
        func wait() async {
            guard closed else { return }
            await withCheckedContinuation { waiters.append($0) }
        }
        func open() {
            closed = false
            let pending = waiters
            waiters = []
            for waiter in pending { waiter.resume() }
        }
    }

    /// Everything the status must leave alone, and the objects it must not replace.
    struct Preview: Equatable, CustomStringConvertible {
        var window: CGRect
        var host: CGRect
        var image: CGRect
        var drawable: CGSize
        var hosts: Int
        var hostID: ObjectIdentifier
        var playerID: ObjectIdentifier?
        var metalID: ObjectIdentifier?

        var description: String {
            func r(_ r: CGRect) -> String {
                String(format: "(%.1f, %.1f, %.1f × %.1f)", r.minX, r.minY, r.width, r.height)
            }
            return
                "window \(r(window)) host \(r(host)) image \(r(image)) aspect \(String(format: "%.4f", image.width / max(image.height, 1))) drawable \(Int(drawable.width))×\(Int(drawable.height)) hosts \(hosts)"
        }
    }

    func preview(_ window: NSWindow) throws -> Preview {
        let host = try XCTUnwrap(find(WSSPreviewHost.self, in: window.contentView))
        let player = host.surface.player
        return Preview(
            window: window.frame, host: host.convert(host.bounds, to: nil),
            image: host.surface.convert(host.surface.bounds, to: nil),
            drawable: player?.view.drawableSize ?? .zero,
            hosts: count(WSSPreviewHost.self, in: window.contentView),
            hostID: ObjectIdentifier(host), playerID: player.map(ObjectIdentifier.init),
            metalID: player.map { ObjectIdentifier($0.view) })
    }

    static func scene(width: Int, height: Int) throws -> Document {
        var document = try Document.decode(
            data: Data(
                """
                {"format":"wss-scene","version":1,"title":"Preview geometry","canvas":{"width":\(width),"height":\(height)},
                 "background":[0.1,0.2,0.3],
                 "layers":[{"type":"musicNotes","region":{"x":0,"y":0,"width":100,"height":80},
                 "musicNotes":{"count":8,"size":40,"color":{"red":1,"green":0.8,"blue":0.3},"opacity":0.85,
                 "direction":90,"speed":60,"hover":false,"rotation":false,"seed":1,"symbols":["quarter"]}}]}
                """.utf8))
        var notes = WSSMusicNotesLayer(
            region: .init(
                x: Float(width) * 0.1, y: Float(height) * 0.2, width: Float(width) * 0.8,
                height: Float(height) * 0.5))
        notes.path = WSSPathNoticeCanvasGeometryTests.peak(0.5)
        document.layers = [.init(content: .musicNotes(notes))]
        _ = try document.scene()
        return document
    }

    func checkPreviewStatus(canvas: (Int, Int), size: NSSize) async throws {
        let name = "canvas \(canvas.0)×\(canvas.1) window \(Int(size.width))×\(Int(size.height))"
        let gate = Gate()
        var resources: WSSStaticResources?
        var preparations = 0
        let prepare: WSSEditorDocument.PreviewPrepare = { _, _, _, _ in
            preparations += 1
            await gate.wait()
            return try XCTUnwrap(resources)
        }
        try await withWindow(
            try Self.scene(width: canvas.0, height: canvas.1), size: size, preparePreview: prepare
        ) { editor, window in
            defer { gate.open() }
            resources = editor.project.resources
            await editor.waitForPreview()
            try await settle(window)
            XCTAssertTrue(editor.previewIsCurrent, name)
            let before = try preview(window)
            XCTAssertNotNil(before.playerID, name)
            XCTAssertEqual(before.hosts, 1)
            let layer = editor.identity.layers[0].id

            // Shown: a change waits for its preview.
            gate.closed = true
            try editor.transformPath(.move(x: 10, y: 0), layer: layer)
            try await settle(window)
            XCTAssertFalse(editor.previewIsCurrent, name)
            let shown = try preview(window)
            if let folder = ProcessInfo.processInfo.environment["WUPSY_PREVIEW_SNAPSHOT"],
                let content = window.contentView,
                let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds)
            {
                content.cacheDisplay(in: content.bounds, to: bitmap)
                try bitmap.representation(using: .png, properties: [:])?.write(
                    to: URL(fileURLWithPath: folder).appendingPathComponent(
                        "preview-status-\(canvas.0)x\(canvas.1).png"))
            }

            // Hidden again: the preview is current.
            gate.open()
            await editor.waitForPreview()
            try await settle(window)
            XCTAssertTrue(editor.previewIsCurrent, name)
            let hidden = try preview(window)

            // A second round, also through Undo.
            gate.closed = true
            editor.undoManager.undo()
            try await settle(window)
            XCTAssertFalse(editor.previewIsCurrent, name)
            let again = try preview(window)
            gate.open()
            await editor.waitForPreview()
            try await settle(window)
            let last = try preview(window)

            print(
                "MEASURE \(name)\n  before \(before)\n  shown  \(shown)\n  hidden \(hidden)\n  again  \(again)\n  last   \(last)"
            )
            for (label, other) in [
                ("shown", shown), ("hidden", hidden), ("again", again), ("last", last),
            ] {
                XCTAssertEqual(other, before, "\(name): \(label)")
            }
            XCTAssertGreaterThanOrEqual(preparations, 2, name)

            // The status takes no clicks: the preview gets them, also under the text.
            gate.closed = true
            try editor.transformPath(.move(x: 10, y: 0), layer: layer)
            try await settle(window)
            let host = try XCTUnwrap(find(WSSPreviewHost.self, in: window.contentView))
            let frame = host.convert(host.bounds, to: nil)
            let content = try XCTUnwrap(window.contentView)
            for x in stride(
                from: frame.minX + 12, to: min(frame.maxX - 12, frame.minX + 240), by: 30)
            {
                for depth in [10.0, 20.0, 30.0] {
                    let location = CGPoint(x: x, y: frame.maxY - depth)
                    let target = content.hitTest(
                        content.superview?.convert(location, from: nil) ?? location)
                    XCTAssertTrue(
                        target.map { $0 === host || $0.isDescendant(of: host) } == true,
                        "\(name): \(location) -> \(String(describing: target))")
                }
            }
            gate.open()
            await editor.waitForPreview()
        }
    }

    func testPreviewStatusLandscapeInALargeWindow() async throws {
        try await checkPreviewStatus(canvas: (1280, 720), size: NSSize(width: 1400, height: 900))
    }

    func testPreviewStatusPortraitInASmallWindow() async throws {
        try await checkPreviewStatus(canvas: (720, 1280), size: NSSize(width: 1000, height: 680))
    }

    func testPreviewStatusSquareInAWideWindow() async throws {
        try await checkPreviewStatus(canvas: (1000, 1000), size: NSSize(width: 1700, height: 1050))
    }

    // MARK: Canvas frame notice

    struct Canvas: Equatable, CustomStringConvertible {
        var canvas: CGRect
        var visible: CGRect
        var zoom: CGFloat
        var image: CGRect
        var corners: [CGPoint]

        var description: String {
            func p(_ point: CGPoint) -> String { String(format: "(%.1f, %.1f)", point.x, point.y) }
            func r(_ r: CGRect) -> String {
                String(format: "(%.1f, %.1f, %.1f × %.1f)", r.minX, r.minY, r.width, r.height)
            }
            return
                "canvas \(r(canvas)) visible \(r(visible)) zoom \(String(format: "%.4f", zoom)) image \(r(image)) corners \(corners.map(p))"
        }

        func assertEqual(_ other: Canvas, _ message: String, line: UInt = #line) {
            func close(_ a: CGPoint, _ b: CGPoint) -> Bool {
                abs(a.x - b.x) < 0.01 && abs(a.y - b.y) < 0.01
            }
            func close(_ a: CGRect, _ b: CGRect) -> Bool {
                close(a.origin, b.origin)
                    && close(CGPoint(x: a.width, y: a.height), CGPoint(x: b.width, y: b.height))
            }
            XCTAssertTrue(
                close(canvas, other.canvas) && close(visible, other.visible)
                    && abs(zoom - other.zoom) < 0.000_01 && close(image, other.image)
                    && zip(corners, other.corners).allSatisfy(close),
                "\(message)\n before \(self)\n after  \(other)", line: line)
        }
    }

    func canvasGeometry(_ editor: WSSEditorDocument, _ window: NSWindow) throws -> Canvas {
        let canvas = try XCTUnwrap(find(WSSCanvasScrollView.self, in: window.contentView))
        let overlay = canvas.surface.musicNotesPathOverlay
        let size = canvas.surface.sceneSize
        let origin = overlay.convert(overlay.imageOrigin, to: nil)
        return Canvas(
            canvas: canvas.convert(canvas.bounds, to: nil),
            visible: canvas.contentView.convert(canvas.contentView.bounds, to: nil),
            zoom: overlay.zoom,
            image: CGRect(
                x: origin.x, y: origin.y, width: size.width * overlay.zoom,
                height: size.height * overlay.zoom),
            corners: try corners(editor, window))
    }

    /// The window locations of the frame corners of the first layer.
    func corners(_ editor: WSSEditorDocument, _ window: NSWindow) throws -> [CGPoint] {
        let canvas = try XCTUnwrap(find(WSSCanvasScrollView.self, in: window.contentView))
        let transform = try XCTUnwrap(editor.workingScene.layers[0].canvasTransform)
        return WSSCanvasInteractionGeometry.corners.map {
            canvas.surface.convert(canvas.viewPoint(for: transform.point($0)), to: nil)
        }
    }

    func mouse(_ window: NSWindow, _ type: NSEvent.EventType, _ location: CGPoint) throws
        -> NSEvent
    {
        try XCTUnwrap(
            NSEvent.mouseEvent(
                with: type, location: location, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                clickCount: 1, pressure: 1))
    }

    /// Presses at `start` where AppKit delivers it, drags through `points` and
    /// releases at the last one.
    func drag(_ window: NSWindow, from start: CGPoint, through points: [CGPoint]) async throws {
        let canvas = try XCTUnwrap(find(WSSCanvasScrollView.self, in: window.contentView))
        let content = try XCTUnwrap(window.contentView)
        let target = content.hitTest(content.superview?.convert(start, from: nil) ?? start)
        XCTAssertTrue(
            target === canvas.surface, "the press reaches the canvas: \(String(describing: target))"
        )
        canvas.surface.mouseDown(with: try mouse(window, .leftMouseDown, start))
        for point in points {
            canvas.surface.mouseDragged(with: try mouse(window, .leftMouseDragged, point))
            try await Task.sleep(for: .milliseconds(30))
        }
        canvas.surface.mouseUp(with: try mouse(window, .leftMouseUp, points.last!))
        try await settle(window)
    }

    /// A corner dragged outwards (`factors` > 1) or past the opposite corner (< 0),
    /// relative to the frame centre.
    func points(_ corners: [CGPoint], corner: Int, factors: [CGFloat]) -> [CGPoint] {
        let center = CGPoint(
            x: corners.map(\.x).reduce(0, +) / 4, y: corners.map(\.y).reduce(0, +) / 4)
        let c = corners[corner]
        return factors.map {
            CGPoint(x: center.x + (c.x - center.x) * $0, y: center.y + (c.y - center.y) * $0)
        }
    }

    func checkFrameNotice(linked: Bool, size: NSSize, zoomed: Bool) async throws {
        let name = "linked \(linked) window \(Int(size.width))×\(Int(size.height)) zoomed \(zoomed)"
        try await withWindow(
            try WSSPathNoticeCanvasGeometryTests.scene(linked: linked), size: size
        ) { editor, window in
            let layer = editor.identity.layers[0].id
            editor.select(.layer(layer))
            XCTAssertTrue(editor.activateTransformMode(layer))
            let canvas = try XCTUnwrap(find(WSSCanvasScrollView.self, in: window.contentView))
            if zoomed {
                canvas.onZoom?(0.25)
                try await settle(window)
            }
            try await settle(window)
            let original = editor.state.workingModel
            let start = try canvasGeometry(editor, window)
            // Linked: the Slime refuses a much larger frame. Unlinked: past the
            // opposite corner. Both after a valid first step.
            let refused = points(
                start.corners, corner: 2, factors: linked ? [1.03, 1.6, 2.2] : [0.6, -1.6])
            try await drag(window, from: start.corners[2], through: refused)
            let notice = try XCTUnwrap(editor.visiblePathGestureNotice, name)
            XCTAssertNotEqual(editor.state.workingModel, original, "\(name): valid first step")
            XCTAssertTrue(notice.message.contains("⌘Z"), name)
            XCTAssertTrue(
                notice.message.contains(
                    Localization.string(
                        key: linked ? "editor.path.group.shared" : "editor.path.frame.flip")),
                "\(name): \(notice.message)")
            let shown = try canvasGeometry(editor, window)
            editor.pathGestureNotice = nil
            try await settle(window)
            let without = try canvasGeometry(editor, window)
            print(
                "MEASURE frame \(name)\n  start   \(start)\n  notice  \(shown)\n  without \(without)"
            )
            without.assertEqual(shown, "\(name): showing the notice")
            XCTAssertEqual(start.canvas, without.canvas, name)
            XCTAssertEqual(start.visible, without.visible, name)
            XCTAssertEqual(start.zoom, without.zoom, name)
            editor.pathGestureNotice = notice
            try await settle(window)
            XCTAssertNotNil(editor.visiblePathGestureNotice)
            without.assertEqual(try canvasGeometry(editor, window), "\(name): shown again")

            // Long messages in both languages leave it alone too.
            for language in ["de", "en"] {
                for adopted in [true, false] {
                    let message = editor.pathGestureNoticeMessage(
                        for: WSSSceneError.invalid("musicNotes region"), layer: layer,
                        adopted: adopted, language: language, context: .frame)
                    editor.pathGestureNotice = .init(
                        layer: notice.layer, path: notice.path,
                        message: message + " " + message, frame: notice.frame)
                    try await settle(window)
                    XCTAssertNotNil(editor.visiblePathGestureNotice)
                    without.assertEqual(
                        try canvasGeometry(editor, window), "\(name): \(language) \(adopted)")
                }
            }
            editor.pathGestureNotice = notice
            try await settle(window)

            // The same corner again: it follows the mouse, without a jump, and the
            // notice goes with the change.
            let corner = without.corners[2]
            let target = CGPoint(x: corner.x - 14, y: corner.y + 9)
            try await drag(
                window, from: corner,
                through: [CGPoint(x: corner.x - 7, y: corner.y + 4), target])
            XCTAssertNil(editor.visiblePathGestureNotice, name)
            let after = try canvasGeometry(editor, window)
            XCTAssertEqual(after.corners[2].x, target.x, accuracy: 0.05, name)
            XCTAssertEqual(after.corners[2].y, target.y, accuracy: 0.05, name)
            XCTAssertEqual(after.canvas, without.canvas, name)
            XCTAssertEqual(after.zoom, without.zoom, name)

            // Undo and Redo step back through both gestures, for every member.
            let changed = editor.state.workingModel
            editor.undoManager.undo()
            editor.undoManager.undo()
            XCTAssertEqual(editor.state.workingModel, original, name)
            XCTAssertFalse(editor.undoManager.canUndo, name)
            editor.undoManager.redo()
            editor.undoManager.redo()
            XCTAssertEqual(editor.state.workingModel, changed, name)
        }
    }

    func testLinkedFrameNoticeInALargeWindow() async throws {
        try await checkFrameNotice(
            linked: true, size: NSSize(width: 1400, height: 900), zoomed: false)
    }

    func testLinkedFrameNoticeZoomedOutInASmallWindow() async throws {
        try await checkFrameNotice(
            linked: true, size: NSSize(width: 1000, height: 680), zoomed: true)
    }

    func testUnlinkedFrameNoticeInAWideWindow() async throws {
        try await checkFrameNotice(
            linked: false, size: NSSize(width: 1700, height: 1050), zoomed: false)
    }
}
