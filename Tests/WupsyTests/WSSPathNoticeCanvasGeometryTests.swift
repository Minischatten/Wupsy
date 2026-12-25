import AppKit
import XCTest
import simd

@testable import Wupsy

/// The notice of a refused path gesture must not move the canvas. Mouse events go to
/// the view AppKit's hit testing finds in a real editor window; positions are measured
/// in window coordinates. Synthetic scenes only.
@MainActor final class WSSPathNoticeCanvasGeometryTests: XCTestCase {
    typealias Document = WSSSceneDocumentV1
    typealias Path = WSSMusicNotesPath

    static let region = Document.Region(x: 140, y: 110, width: 1000, height: 500)

    /// Corner at the frame's lower left, peak in the middle, end at the lower right.
    static func peak(_ y: Double) -> Path {
        Path(
            enabled: true, closed: false, direction: .forward,
            anchors: [
                .init(position: [0, 0], incoming: [0, 0], outgoing: [1.0 / 6, 1.0 / 6]),
                .init(
                    position: [0.5, 0.5], incoming: [1.0 / 3, 1.0 / 3],
                    outgoing: [2.0 / 3, 1.0 / 3]),
                .init(position: [1, 0], incoming: [5.0 / 6, 1.0 / 6], outgoing: [1, 0]),
            ]
        ).moving(.anchor(1), by: [0, y - 0.5])
    }

    /// The manual test scene `T9d1a-Gestenablehnung`: Music Notes, Particles and a
    /// Slime whose fixed interval allows the peak up to 75 % of the frame. Unlinked:
    /// Music Notes alone.
    static func scene(linked: Bool) throws -> Document {
        var document = try Document.decode(
            data: Data(
                """
                {"format":"wss-scene","version":1,"title":"Notice geometry","canvas":{"width":1280,"height":720},
                 "layers":[{"type":"musicNotes","region":{"x":0,"y":0,"width":100,"height":80},
                 "musicNotes":{"count":8,"size":40,"color":{"red":1,"green":0.8,"blue":0.3},"opacity":0.85,
                 "direction":90,"speed":60,"hover":false,"rotation":false,"seed":1,"symbols":["quarter"]}}]}
                """.utf8))
        var notes = WSSMusicNotesLayer(region: region)
        notes.path = peak(0.5)
        guard linked else {
            document.layers = [.init(content: .musicNotes(notes))]
            document.layers[0].name = "Noten unverknüpft"
            return document
        }
        var particles = WSSParticlesLayer()
        particles.source = .bezier(region: region, path: peak(0.5))
        particles.motion.kind = .path
        var slime = WSSSlimeLayer(transform: .init(center: [156, 126], size: [32, 32]))
        slime.configuration.mode = .surfaceFlow
        slime.configuration.flowWidth = 24
        slime.configuration.timing = .fixedInterval
        slime.flowRegion = region
        slime.path = peak(0.75)
        slime.configuration.dropInterval = 0.1
        do { _ = try slime.flowCapacity() } catch WSSSlimeTimingError.flowMinimum(let minimum) {
            slime.configuration.dropInterval = (minimum * 1000).rounded(.up) / 1000
        }
        slime.path = peak(0.5)
        let group = UUID()
        document.layers = [
            .init(content: .musicNotes(notes)), .init(content: .particles(particles)),
            .init(content: .slime(slime)),
        ]
        for (index, name) in ["Noten E", "Partikel E", "Schleim E Grenze"].enumerated() {
            document.layers[index].name = name
            document.layers[index].pathLink = group
        }
        _ = try document.scene()
        return document
    }

    // MARK: Window

    @MainActor final class Harness {
        let editor: WSSEditorDocument
        let window: NSWindow
        let canvas: WSSCanvasScrollView
        let layer: WSSLayerID
        var surface: WSSStaticCanvasSurface { canvas.surface }
        var overlay: WSSMusicNotesPathOverlay { canvas.surface.musicNotesPathOverlay }

        init(editor: WSSEditorDocument, window: NSWindow, canvas: WSSCanvasScrollView) {
            self.editor = editor
            self.window = window
            self.canvas = canvas
            layer = editor.identity.layers[0].id
        }
    }

    /// Where the canvas shows what: everything the notice must leave alone.
    struct Geometry: Equatable, CustomStringConvertible {
        var canvas: CGRect
        var visible: CGRect
        var zoom: CGFloat
        var image: CGRect
        var anchors: [CGPoint]
        var grips: [CGPoint]

        var description: String {
            func p(_ point: CGPoint) -> String { String(format: "(%.1f, %.1f)", point.x, point.y) }
            func r(_ rect: CGRect) -> String {
                String(
                    format: "(%.1f, %.1f, %.1f × %.1f)", rect.minX, rect.minY, rect.width,
                    rect.height)
            }
            return
                "canvas \(r(canvas)) visible \(r(visible)) zoom \(String(format: "%.4f", zoom)) image \(r(image)) anchors \(anchors.map(p)) grips \(grips.map(p))"
        }

        func assertEqual(
            _ other: Geometry, _ message: String, file: StaticString = #filePath,
            line: UInt = #line
        ) {
            func close(_ a: CGPoint, _ b: CGPoint) -> Bool {
                abs(a.x - b.x) < 0.01 && abs(a.y - b.y) < 0.01
            }
            func close(_ a: CGRect, _ b: CGRect) -> Bool {
                close(a.origin, b.origin)
                    && close(CGPoint(x: a.width, y: a.height), CGPoint(x: b.width, y: b.height))
            }
            let same =
                close(canvas, other.canvas) && close(visible, other.visible)
                && abs(zoom - other.zoom) < 0.000_01 && close(image, other.image)
                && anchors.count == other.anchors.count
                && zip(anchors, other.anchors).allSatisfy(close)
                && grips.count == other.grips.count && zip(grips, other.grips).allSatisfy(close)
            XCTAssertTrue(
                same, "\(message)\n before \(self)\n after  \(other)", file: file, line: line)
        }
    }

    func geometry(_ h: Harness) throws -> Geometry {
        let path = try XCTUnwrap(h.editor.pathLayer(h.layer)?.path)
        let overlay = h.overlay
        func window(_ point: SIMD2<Double>) -> CGPoint {
            overlay.convert(CGPoint(x: point.x, y: point.y), to: nil)
        }
        let size = h.surface.sceneSize
        let origin = overlay.convert(overlay.imageOrigin, to: nil)
        return Geometry(
            canvas: h.canvas.convert(h.canvas.bounds, to: nil),
            visible: h.canvas.contentView.convert(h.canvas.contentView.bounds, to: nil),
            zoom: overlay.zoom,
            image: CGRect(
                x: origin.x, y: origin.y, width: size.width * overlay.zoom,
                height: size.height * overlay.zoom),
            anchors: path.anchors.map { window(overlay.viewport($0.position)) },
            grips: path.anchors.flatMap {
                [window(overlay.viewport($0.incoming)), window(overlay.viewport($0.outgoing))]
            })
    }

    func withWindow(
        linked: Bool, size: NSSize, _ body: (Harness) async throws -> Void
    ) async throws {
        try await NoticeGeometryEditor.withWindow(
            try Self.scene(linked: linked), size: size, folderName: "PathGroups",
            title: "Path groups"
        ) { editor, window in
            let content = try XCTUnwrap(window.contentView)
            content.layoutSubtreeIfNeeded()
            @MainActor func find(_ view: NSView) -> WSSCanvasScrollView? {
                if let canvas = view as? WSSCanvasScrollView { return canvas }
                return view.subviews.lazy.compactMap { find($0) }.first
            }
            let harness = Harness(
                editor: editor, window: window, canvas: try XCTUnwrap(find(content)))
            editor.select(.layer(harness.layer))
            editor.beginMusicNotesPathEditing(harness.layer)
            try await settle(harness)
            try await body(harness)
        }
    }

    func testThrowAfterOpeningClosesTheEditor() async throws {
        enum Expected: Error { case stop }
        var opened: Harness?
        do {
            try await withWindow(linked: true, size: NSSize(width: 1400, height: 900)) { h in
                opened = h
                XCTAssertTrue(h.window.isVisible)
                throw Expected.stop
            }
            XCTFail("The window helper swallowed the error")
        } catch Expected.stop {
            let h = try XCTUnwrap(opened)
            XCTAssertTrue(h.editor.closed)
            XCTAssertFalse(h.window.isVisible)
            XCTAssertFalse(h.window.isMiniaturized)
        }
    }

    /// Lets SwiftUI apply the document's changes and AppKit lay out the window.
    func settle(_ h: Harness) async throws {
        for _ in 0..<6 {
            try await Task.sleep(for: .milliseconds(15))
            h.window.contentView?.layoutSubtreeIfNeeded()
        }
    }

    func event(_ h: Harness, _ type: NSEvent.EventType, _ location: CGPoint) throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.mouseEvent(
                with: type, location: location, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: h.window.windowNumber, context: nil, eventNumber: 0,
                clickCount: 1, pressure: 1))
    }

    /// The view AppKit delivers a click at this window location to.
    func target(_ h: Harness, _ location: CGPoint) throws -> NSView {
        let content = try XCTUnwrap(h.window.contentView)
        return try XCTUnwrap(
            content.hitTest(content.superview?.convert(location, from: nil) ?? location))
    }

    func press(_ h: Harness, _ location: CGPoint) throws {
        let view = try target(h, location)
        XCTAssertTrue(view === h.surface, "The click reaches the canvas: \(view)")
        view.mouseDown(with: try event(h, .leftMouseDown, location))
    }

    /// The window location of a place of the path frame, in path units.
    func location(_ h: Harness, _ point: SIMD2<Double>) -> CGPoint {
        let viewport = h.overlay.viewport(point)
        return h.overlay.convert(CGPoint(x: viewport.x, y: viewport.y), to: nil)
    }

    /// Drags a handle with the mouse through `points` (path units), waiting for the
    /// draft of each step, and releases at the last one.
    func drag(_ h: Harness, from start: CGPoint, through points: [CGPoint]) async throws {
        try press(h, start)
        for point in points {
            h.surface.mouseDragged(with: try event(h, .leftMouseDragged, point))
            try await Task.sleep(for: .milliseconds(120))
        }
        h.surface.mouseUp(with: try event(h, .leftMouseUp, points.last!))
        try await settle(h)
    }

    /// A refused gesture whose notice appears: the peak dragged beyond the lower left
    /// corner (too close; valid steps before it) or, in the group, far upwards.
    func refuse(_ h: Harness, upwards: Bool) async throws {
        let path = try XCTUnwrap(h.editor.pathLayer(h.layer)?.path)
        let peak = path.anchors[1].position
        let start = location(h, peak)
        let points: [CGPoint]
        if upwards {
            points = [0.6, 0.7, 0.95].map { location(h, [peak.x, $0]) }
        } else {
            let corner = location(h, [0, 0])
            points = [0.5, 0.8, 1.2].map {
                CGPoint(
                    x: start.x + (corner.x - start.x) * $0, y: start.y + (corner.y - start.y) * $0)
            }
        }
        try await drag(h, from: start, through: points)
        XCTAssertNotNil(h.editor.visiblePathGestureNotice, "the refused gesture shows its notice")
    }

    enum View { case fit, zoomed, scrolled }

    func prepare(_ h: Harness, _ view: View) async throws {
        switch view {
        case .fit:
            break
        case .zoomed, .scrolled:
            // Through the zoom binding, as the zoom menu does.
            h.canvas.onZoom?(1)
            try await settle(h)
            XCTAssertEqual(h.overlay.zoom, 1)
            // Centre the peak; a scrolled canvas is moved further by hand.
            let peak = location(h, [0.5, 0.5])
            let clip = h.canvas.contentView
            var origin = clip.bounds.origin
            let middle = clip.convert(CGPoint(x: clip.bounds.midX, y: clip.bounds.midY), to: nil)
            origin.x += peak.x - middle.x
            origin.y += middle.y - peak.y
            if view == .scrolled {
                origin.x += 37
                origin.y += 23
            }
            clip.scroll(
                to: clip.constrainBoundsRect(CGRect(origin: origin, size: clip.bounds.size)).origin)
            h.canvas.reflectScrolledClipView(clip)
            try await settle(h)
        }
    }

    // MARK: Tests

    /// Show, change and hide the notice: nothing on the canvas moves, and the next press
    /// on the same anchor finds the anchor under the mouse.
    func checkNoticeLeavesTheCanvasAlone(
        linked: Bool, size: NSSize, view: View, upwards: Bool
    ) async throws {
        let name = "linked \(linked) size \(size) view \(view) upwards \(upwards)"
        try await withWindow(linked: linked, size: size) { h in
            try await prepare(h, view)
            // Before: no notice. A valid gesture first, so the anchor is selected.
            let before = try geometry(h)
            try await refuse(h, upwards: upwards)
            let shown = try geometry(h)
            // The comparison is with the geometry of the same path without notice.
            let notice = try XCTUnwrap(h.editor.pathGestureNotice)
            h.editor.pathGestureNotice = nil
            try await settle(h)
            let without = try geometry(h)
            print("MEASURE \(name)\n  start   \(before)\n  notice  \(shown)\n  without \(without)")
            without.assertEqual(shown, "\(name): showing the notice")
            XCTAssertEqual(before.canvas, without.canvas, name)
            XCTAssertEqual(before.zoom, without.zoom, name)
            XCTAssertEqual(before.visible, without.visible, name)
            h.editor.pathGestureNotice = notice
            try await settle(h)
            without.assertEqual(try geometry(h), "\(name): showing it again")

            // Longer and shorter messages, in both languages.
            for language in ["de", "en"] {
                for adopted in [true, false] {
                    let message = h.editor.pathGestureNoticeMessage(
                        for: WSSSceneError.invalid("musicNotes path anchors too close"),
                        layer: h.layer, adopted: adopted, language: language)
                    h.editor.pathGestureNotice = .init(
                        layer: notice.layer, path: notice.path,
                        message: linked ? message + " " + message : message)
                    try await settle(h)
                    XCTAssertNotNil(h.editor.visiblePathGestureNotice)
                    without.assertEqual(try geometry(h), "\(name): \(language) \(adopted)")
                }
            }

            // Pressing the anchor again hides the notice; the anchor stays under the mouse.
            let path = try XCTUnwrap(h.editor.pathLayer(h.layer)?.path)
            let anchor = location(h, path.anchors[1].position)
            try press(h, anchor)
            try await settle(h)
            XCTAssertNotNil(h.editor.musicNotesPathGesture)
            XCTAssertNil(h.editor.visiblePathGestureNotice)
            let pressed = try geometry(h)
            print("  pressed \(pressed)")
            without.assertEqual(pressed, "\(name): hiding the notice on the next press")
            let moved = CGPoint(x: anchor.x + 12, y: anchor.y - 9)
            h.surface.mouseDragged(with: try event(h, .leftMouseDragged, moved))
            try await Task.sleep(for: .milliseconds(120))
            h.surface.mouseUp(with: try event(h, .leftMouseUp, moved))
            try await settle(h)
            let after = try geometry(h)
            XCTAssertEqual(after.anchors[1].x, moved.x, accuracy: 0.01, name)
            XCTAssertEqual(after.anchors[1].y, moved.y, accuracy: 0.01, name)

            // A grip of the selected anchor follows the mouse the same way.
            let grip = after.grips[3]
            let target = CGPoint(x: grip.x + 15, y: grip.y + 10)
            try press(h, grip)
            XCTAssertEqual(h.editor.musicNotesPathGesture?.handle, .outgoing(1))
            try await settle(h)
            h.surface.mouseDragged(with: try event(h, .leftMouseDragged, target))
            try await Task.sleep(for: .milliseconds(120))
            h.surface.mouseUp(with: try event(h, .leftMouseUp, target))
            try await settle(h)
            let gripped = try geometry(h)
            XCTAssertEqual(gripped.grips[3].x, target.x, accuracy: 0.01, name)
            XCTAssertEqual(gripped.grips[3].y, target.y, accuracy: 0.01, name)
        }
    }

    func testLinkedGroupInFitView() async throws {
        try await checkNoticeLeavesTheCanvasAlone(
            linked: true, size: NSSize(width: 1400, height: 900), view: .fit, upwards: true)
    }

    func testLinkedGroupZoomedAndScrolled() async throws {
        try await checkNoticeLeavesTheCanvasAlone(
            linked: true, size: NSSize(width: 1100, height: 760), view: .scrolled, upwards: true)
    }

    func testUnlinkedPathInFitViewOfASmallWindow() async throws {
        try await checkNoticeLeavesTheCanvasAlone(
            linked: false, size: NSSize(width: 1000, height: 680), view: .fit, upwards: false)
    }

    func testUnlinkedPathZoomed() async throws {
        try await checkNoticeLeavesTheCanvasAlone(
            linked: false, size: NSSize(width: 1400, height: 900), view: .zoomed, upwards: false)
    }

    func testLinkedTooCloseInALargeWindow() async throws {
        try await checkNoticeLeavesTheCanvasAlone(
            linked: true, size: NSSize(width: 1700, height: 1050), view: .fit, upwards: false)
    }

    /// The notice lies over the canvas but takes no clicks.
    func testClicksUnderTheNoticeReachTheCanvas() async throws {
        try await withWindow(linked: true, size: NSSize(width: 1400, height: 900)) { h in
            try await refuse(h, upwards: true)
            let visible = h.canvas.contentView.convert(h.canvas.contentView.bounds, to: nil)
            if let folder = ProcessInfo.processInfo.environment["WUPSY_NOTICE_SNAPSHOT"],
                let content = h.window.contentView,
                let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds)
            {
                // For the report: the window with the notice over the canvas.
                content.cacheDisplay(in: content.bounds, to: bitmap)
                try bitmap.representation(using: .png, properties: [:])?.write(
                    to: URL(fileURLWithPath: folder).appendingPathComponent("notice-window.png"))
            }
            for x in stride(from: visible.minX + 20, to: visible.maxX - 20, by: 40) {
                for depth in [6.0, 18.0, 30.0] {
                    let location = CGPoint(x: x, y: visible.maxY - depth)
                    XCTAssertTrue(try target(h, location) === h.surface, "\(location)")
                }
            }
        }
    }
}
