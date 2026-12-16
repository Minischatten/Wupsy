import XCTest
import simd

@testable import Wupsy

/// Path editing shared between path layers. Music Notes behaviour in the editor
/// is covered further by `WSSMusicNotesPathEditorTests`.
@MainActor final class WSSSharedPathEditingTests: XCTestCase {
    private typealias Path = WSSMusicNotesPath

    /// A layer that only supports open paths, as surface flow will.
    private struct OpenOnly: WSSPathLayer {
        var perspective: WSSPathPerspective?
        var depth: WSSMusicNotesDepth?
        var path: Path? = .editorDefault
        var region = WSSSceneDocumentV1.Region(x: 0, y: 0, width: 640, height: 360)
        var visible = true
        var usesActivePath: Bool { path?.enabled == true }
        var allowsClosedPath: Bool { false }
        var allowsPathRemoval: Bool { false }
        var pathSubject: String { "slime" }
        var content: WSSSceneDocumentV1.Layer.Content {
            .musicNotes(.init(region: region, path: path))
        }
    }

    private func detail(_ body: () throws -> Void) -> String? {
        do {
            try body()
        } catch WSSSceneError.invalid(let detail) {
            return detail
        } catch {
            return "unexpected: \(error)"
        }
        return nil
    }

    func testOpenOnlyLayersOfferNoClosedPathAndStayUnchanged() throws {
        var layer = OpenOnly()
        let bounds = layer.region
        XCTAssertEqual(layer.pathTemplates, [.straightPath])
        let original = layer.path
        XCTAssertEqual(
            detail {
                try layer.changePath { try $0?.setClosed(true, in: bounds) }
            }, "slime path type")
        XCTAssertEqual(
            detail {
                try layer.changePath {
                    $0 = Path.EditorTemplate.ellipsePath.makePath(direction: .forward)
                }
            }, "slime path type")
        XCTAssertEqual(layer.path, original)
        try layer.changePath { _ = try $0?.insertAnchor(in: 0, at: 0.5) }
        XCTAssertEqual(layer.path?.anchors.count, 3)
        try layer.changePath { $0?.direction = .reverse }
        XCTAssertEqual(layer.path?.direction, .reverse)
        try layer.changePath { $0 = nil }
        XCTAssertNil(layer.path)
    }

    func testSharedErrorsNameTheEditedLayer() throws {
        var other = OpenOnly()
        var notes = WSSMusicNotesLayer(region: other.region, path: .editorDefault)
        XCTAssertTrue(notes.allowsClosedPath)
        // The open arc belongs to Slime alone.
        XCTAssertEqual(notes.pathTemplates, [.straightPath, .ellipsePath])
        let invalid: (inout Path?) throws -> Void = { _ = try $0?.insertAnchor(in: 9, at: 0.5) }
        XCTAssertEqual(
            detail { try other.changePath(invalid) }, "slime path anchor insertion")
        XCTAssertEqual(
            detail { try notes.changePath(invalid) }, "musicNotes path anchor insertion")
        let region = WSSSceneDocumentV1.Region(x: 0, y: 0, width: 0, height: 10)
        // A preparation limit is a path rejection of an interactive change, still
        // naming this layer in its technical detail.
        XCTAssertThrowsError(try other.changePath { _ = try $0?.prepare(in: region) }) {
            XCTAssertEqual(
                $0 as? WSSPathRejection,
                WSSPathRejection(reason: .region, context: .change, detail: "slime region"))
        }
        XCTAssertEqual(other.pathErrorDetail("canvas size"), "canvas size")
        try notes.changePath { try $0?.setClosed(true, in: other.region) }
        XCTAssertEqual(notes.path?.closed, true)
    }

    func testOnlyMusicNotesAndSurfaceFlowContentHaveAPath() {
        let slime = WSSSceneDocumentV1.Layer.Content.slime(
            .init(transform: .init(center: [1, 1], size: [32, 32])))
        XCTAssertNil(slime.pathLayer)
        let notes = WSSMusicNotesLayer(region: OpenOnly().region)
        XCTAssertEqual(
            WSSSceneDocumentV1.Layer.Content.musicNotes(notes).pathLayer?.content,
            .musicNotes(notes))
    }

    private func withDocument(_ body: (WSSEditorDocument) async throws -> Void) async throws {
        let fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
        let loaded = try await fixtures.project("WSS-Music-Notes-Paths")
        let document = WSSEditorDocument(project: loaded, save: { _ in throw CancellationError() })
        // These tests work on the first layer; opening selects the front one.
        document.select(.layer(document.identity.layers[0].id))
        try await body(document)
        document.close()
        await document.waitForDraftCleanup()
        try await fixtures.tearDown()
    }

    func testPausedPreviewFollowsSharedPathEditsAndUndo() async throws {
        try await withDocument { document in
            let id = document.identity.layers[0].id
            let original = try XCTUnwrap(document.pathLayer(id)?.path)
            let region = try XCTUnwrap(document.pathLayer(id)?.region)
            for playing in [false, true] {
                document.playing = playing
                try document.changeMusicNotesPath(id, name: "Direction") {
                    $0?.direction = .reverse
                }
                try document.changeMusicNotesPath(id, name: "Closed") {
                    try $0?.setClosed(true, in: region)
                }
                document.beginMusicNotesPathEditing(id)
                try document.insertMusicNotesPathAnchor(segment: 0, fraction: 0.5)
                try document.smoothMusicNotesPathAnchor(on: id)
                await document.waitForPreview()
                XCTAssertTrue(document.previewIsCurrent)
                XCTAssertEqual(document.playing, playing)
                guard case .musicNotes(let shown) = document.previewResources.scene.layers[0]
                else { return XCTFail("music notes layer expected") }
                XCTAssertEqual(shown.path, document.pathLayer(id)?.path)
                XCTAssertEqual(shown.path?.anchors.count, original.anchors.count + 1)

                try document.removeMusicNotesPathAnchor()
                XCTAssertEqual(document.pathLayer(id)?.path?.anchors.count, original.anchors.count)
                document.leaveMusicNotesPathEditing(restoreTransform: true)
                while document.undoManager.canUndo { document.undoManager.undo() }
                await document.waitForPreview()
                XCTAssertEqual(document.pathLayer(id)?.path, original)
                XCTAssertTrue(document.previewIsCurrent)
            }
        }
    }

    func testRejectedInputLocksEveryPathChange() async throws {
        try await withDocument { document in
            let id = document.identity.layers[0].id
            document.beginMusicNotesPathEditing(id)
            document.musicNotesPathAnchor = 0
            let model = document.state.workingModel
            document.hasInputDraft = { true }
            document.hasRejectedDraft = { true }
            document.acceptInput = { false }
            try document.changeMusicNotesPath(id, name: "Direction") { $0?.direction = .reverse }
            try document.applyMusicNotesPathTemplate(.ellipsePath, layer: id)
            try document.insertMusicNotesPathAnchor(segment: 0, fraction: 0.5)
            try document.smoothMusicNotesPathAnchor(on: id)
            try document.removeMusicNotesPathAnchor()
            XCTAssertEqual(document.state.workingModel, model)
            XCTAssertFalse(document.undoManager.canUndo)
            document.hasInputDraft = nil
            document.hasRejectedDraft = nil
            document.acceptInput = nil
        }
    }

    /// Drags are refused at the canvas, before a gesture can start.
    func testCanvasStartsNoPathDragWhileInputIsRejected() async throws {
        try await withDocument { document in
            let id = document.identity.layers[0].id
            let controller = WSSEditorWindowController(document: document, onClose: {})
            defer { controller.close() }
            controller.showWindow(nil)
            let window = try XCTUnwrap(controller.window)
            let content = try XCTUnwrap(window.contentView)
            content.layoutSubtreeIfNeeded()
            @MainActor func find(in view: NSView) -> WSSCanvasScrollView? {
                if let canvas = view as? WSSCanvasScrollView { return canvas }
                return view.subviews.lazy.compactMap { find(in: $0) }.first
            }
            let canvas = try XCTUnwrap(find(in: content))
            try await Task.sleep(for: .milliseconds(50))
            document.beginMusicNotesPathEditing(id)
            canvas.update(document, zoom: nil)
            canvas.layoutSubtreeIfNeeded()
            let overlay = canvas.surface.musicNotesPathOverlay
            let anchor = try XCTUnwrap(document.pathLayer(id)?.path?.anchors[0])
            let position = overlay.viewport(anchor.position)
            let event = try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: .leftMouseDown,
                    location: canvas.surface.convert(
                        CGPoint(x: position.x, y: position.y), to: nil),
                    modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            window.makeFirstResponder(nil)
            document.acceptInput = { false }
            canvas.beginInteraction(event)
            XCTAssertNil(document.musicNotesPathGesture)
            // The same event starts a drag once the input is accepted.
            document.acceptInput = { true }
            canvas.beginInteraction(event)
            XCTAssertNotNil(document.musicNotesPathGesture)
            canvas.finishTransform(cancel: true)
            document.acceptInput = nil
        }
    }
}
