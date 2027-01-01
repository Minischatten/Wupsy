import AppKit
import XCTest

@testable import Wupsy

/// A regularly closed editor window releases its document and everything the text needs.
///
/// Under load AppKit can keep a closed window alive forever: its opening or closing animation
/// never ends. The editor therefore takes the content out of the window when it closes. An
/// empty window that AppKit still holds is no failure here, a document or a renderer is.
@MainActor final class WSSEditorWindowReleaseTests: XCTestCase {
    private var fixtures: WSSEditorLivePreviewTests!

    override func setUp() async throws {
        _ = NSApplication.shared
        fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
    }
    override func tearDown() async throws { try await fixtures?.tearDown() }

    /// What has to end with the editor, known by weak references only.
    @MainActor private final class Parts {
        weak var document: WSSEditorDocument?
        weak var controller: WSSEditorWindowController?
        weak var canvas: WSSCanvasScrollView?
        weak var entry: WSSTextEntryView?
        weak var resources: WSSStaticResources?
        weak var renderer: WSSTextRenderer?
        weak var field: WSSTextField?
        /// Not part of the check: AppKit may keep the empty window.
        weak var window: NSWindow?

        var alive: [String] {
            let all: [(String, AnyObject?)] = [
                ("document", document), ("controller", controller), ("canvas", canvas),
                ("text entry", entry), ("resources", resources), ("renderer", renderer),
                ("field", field),
            ]
            return all.filter { $0.1 != nil }.map(\.0)
        }
        /// Waits no longer than `testFieldsEndWithTheirLastUser`, until only these are left.
        func wait(for expected: [String]) async throws {
            let limit = ContinuousClock.now + .seconds(3)
            while alive != expected, ContinuousClock.now < limit {
                try await Task.sleep(for: .milliseconds(2))
            }
        }
    }

    private func document() async throws -> WSSEditorDocument {
        let loaded = try await fixtures.project("WSS-Music-Notes-Paths")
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
        try document.addText()
        return document
    }

    private func find<Found: NSView>(_ type: Found.Type, in view: NSView?) -> Found? {
        guard let view else { return nil }
        return (view as? Found) ?? view.subviews.lazy.compactMap { self.find(type, in: $0) }.first
    }

    /// Opens the real editor window with a prepared text and closes it as a user does.
    /// Only `keep` can hold anything after the return.
    private func openAndClose(
        editing: Bool, keep: (WSSEditorDocument) -> Void = { _ in }
    ) async throws -> Parts {
        let parts = Parts()
        let document = try await document()
        let id = try XCTUnwrap(document.identity.layers.last).id
        if !editing {
            let saved = await document.save()
            XCTAssertTrue(saved)
        }
        await document.waitForPreview()
        let controller = WSSEditorWindowController(
            document: document, onClose: { [weak document] in document?.close() })
        let window = try XCTUnwrap(controller.window)
        controller.showWindow(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        if editing {
            var entry: WSSTextEntryView?
            for _ in 0..<200 {
                entry = find(WSSTextEntryView.self, in: window.contentView)
                if entry != nil { break }
                try await Task.sleep(for: .milliseconds(10))
                window.contentView?.layoutSubtreeIfNeeded()
            }
            let view = try XCTUnwrap(entry)
            XCTAssertTrue(window.makeFirstResponder(view))
            let before = try XCTUnwrap(document.textLayer(id)).text.string
            view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
            view.insertText("!", replacementRange: view.selectedRange())
            let saved = await document.save()
            XCTAssertTrue(saved)
            XCTAssertEqual(document.textLayer(id)?.text.string, before + "!")
            await document.waitForPreview()
            parts.entry = view
        }
        let resources = document.previewResources
        parts.document = document
        parts.controller = controller
        parts.canvas = try XCTUnwrap(find(WSSCanvasScrollView.self, in: window.contentView))
        parts.resources = resources
        parts.renderer = try XCTUnwrap(resources.textRenderer)
        parts.field = try XCTUnwrap(resources.texts.values.first?.uniqueFields.first)
        parts.window = window
        keep(document)
        XCTAssertFalse(document.isDirty)
        window.performClose(nil)
        for _ in 0..<100 where window.isVisible { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(window.isVisible)
        XCTAssertTrue(document.closed)
        XCTAssertNil(window.contentView)
        return parts
    }

    private func checkRelease(editing: Bool, line: UInt = #line) async throws {
        let parts = try await openAndClose(editing: editing)
        let diagnosis = ReleaseDiagnosis()
        try await parts.wait(for: [])
        XCTAssertEqual(parts.alive, [], "still in use after closing", line: line)
        XCTAssertNil(parts.window?.contentView, line: line)
        if let watched = ReleaseDiagnosis.Watched(parts.document ?? parts.renderer) {
            await diagnosis.report(watched)
        }
    }

    func testClosingAfterAnEditReleasesDocumentAndRenderer() async throws {
        try await checkRelease(editing: true)
    }

    func testClosingRightAfterOpeningReleasesDocumentAndRenderer() async throws {
        try await checkRelease(editing: false)
    }

    // The checks above notice what something else still holds.

    func testAHeldDocumentIsFound() async throws {
        var held: WSSEditorDocument?
        let parts = try await openAndClose(editing: false) { held = $0 }
        let expected = ["document", "resources", "renderer", "field"]
        try await parts.wait(for: expected)
        XCTAssertEqual(parts.alive, expected)
        XCTAssertNotNil(held)
        held = nil
        try await parts.wait(for: [])
        XCTAssertEqual(parts.alive, [])
    }

    func testAHeldRendererIsFound() async throws {
        var held: WSSTextRenderer?
        let parts = try await openAndClose(editing: false) {
            held = $0.previewResources.textRenderer
        }
        try await parts.wait(for: ["renderer"])
        XCTAssertEqual(parts.alive, ["renderer"])
        XCTAssertNotNil(held)
        held = nil
        try await parts.wait(for: [])
        XCTAssertEqual(parts.alive, [])
    }
}
