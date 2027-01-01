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
        /// What the popover with the patterns shows.
        weak var picker: NSView?
        /// Not part of the check: AppKit may keep the empty window.
        weak var window: NSWindow?

        var alive: [String] {
            let all: [(String, AnyObject?)] = [
                ("document", document), ("controller", controller), ("canvas", canvas),
                ("text entry", entry), ("resources", resources), ("renderer", renderer),
                ("field", field), ("picker", picker),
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
        editing: Bool, openPicker: Bool = false,
        keep: (WSSEditorDocument) -> Void = { _ in }
    ) async throws -> Parts {
        let parts = Parts()
        let document = try await document()
        let id = try XCTUnwrap(document.identity.layers.last).id
        if openPicker {
            try document.setMusicNotesReliefEnabled(true, layer: id)
            try document.changeMusicNotesRelief(id, name: "Pattern") {
                $0.pattern = .init(.weave)
                $0.pattern?.enabled = true
            }
        }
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
        if openPicker {
            let picker = try await openPatternPicker(in: window)
            XCTAssertTrue(picker.isVisible)
            parts.picker = picker.contentView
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

    // MARK: Pattern picker

    private func nodes(_ any: Any, _ depth: Int = 0) -> [NSObject] {
        guard depth < 60, let object = any as? NSObject else { return [] }
        let children =
            object.responds(to: #selector(NSAccessibilityProtocol.accessibilityChildren))
            ? object.value(forKey: "accessibilityChildren") as? [Any] ?? [] : []
        return [object] + children.flatMap { nodes($0, depth + 1) }
    }

    private func scrollAreas(_ view: NSView) -> [NSScrollView] {
        (view is WSSCanvasScrollView ? [] : (view as? NSScrollView).map { [$0] } ?? [])
            + view.subviews.flatMap(scrollAreas)
    }

    private func text(_ object: NSObject, _ key: String) -> String {
        guard object.responds(to: NSSelectorFromString(key)), let value = object.value(forKey: key)
        else { return "" }
        return "\(value)"
    }

    /// Waits for a control of the window, by identifier or by role and title.
    private func control(
        in window: NSWindow, _ matches: (NSObject) -> Bool
    ) async throws -> NSObject {
        for _ in 0..<200 {
            window.contentView?.layoutSubtreeIfNeeded()
            if let found = window.contentView.flatMap({ nodes($0).first(where: matches) }) {
                return found
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        return try XCTUnwrap(nil, "The control did not appear")
    }

    /// Opens the group of the raised letters and chooses the own pattern in the real menu.
    /// Without a picture that opens the picker. Returns its window.
    private func openPatternPicker(in window: NSWindow) async throws -> NSWindow {
        enableEnhancedUserInterface()
        let press = #selector(NSAccessibilityProtocol.accessibilityPerformPress)
        let title = WSSMaterialSubject.letters.relief("title")
        let group = try await control(in: window) {
            text($0, "accessibilityRole") == NSAccessibility.Role.disclosureTriangle.rawValue
                && (text($0, "accessibilityLabel") + text($0, "accessibilityTitle"))
                    .contains(title)
        }
        _ = group.perform(press)
        let menu = try await control(in: window) {
            text($0, "accessibilityIdentifier") == "wss.musicNotes.relief.patternKind"
        }
        // The popover needs its place on screen: scroll the inspector to the menu.
        let frame = try XCTUnwrap(menu.value(forKey: "accessibilityFrame") as? NSValue).rectValue
        let place = window.convertFromScreen(frame)
        for area in scrollAreas(window.contentView!) {
            guard let content = area.documentView else { continue }
            let target = content.convert(place, from: nil)
            if content.bounds.contains(target) { content.scrollToVisible(target) }
        }
        window.contentView?.layoutSubtreeIfNeeded()
        let item = try XCTUnwrap(WSSReliefPattern.Kind.allCases.firstIndex(of: .custom))
        let observer = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
        ) { note in
            guard let tracked = note.object as? NSMenu else { return }
            nonisolated(unsafe) let menu = tracked
            RunLoop.main.perform(inModes: [.eventTracking, .common]) {
                MainActor.assumeIsolated {
                    menu.performActionForItem(at: item)
                    menu.cancelTrackingWithoutAnimation()
                }
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        _ = menu.perform(press)
        for _ in 0..<200 {
            if let picker = window.childWindows?.first(where: \.isVisible) { return picker }
            try await Task.sleep(for: .milliseconds(10))
        }
        return try XCTUnwrap(nil, "The picker did not open")
    }

    private func checkRelease(
        editing: Bool, openPicker: Bool = false, line: UInt = #line
    ) async throws {
        let parts = try await openAndClose(editing: editing, openPicker: openPicker)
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

    /// macOS 26 keeps a window that closes together with an open popover. The editor takes its
    /// content out, so that window holds nothing.
    func testClosingWithAnOpenPatternPickerReleasesDocumentAndRenderer() async throws {
        try await checkRelease(editing: false, openPicker: true)
        XCTAssertFalse(
            NSApp.windows.contains { $0.isVisible && "\(type(of: $0))".contains("Popover") })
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
