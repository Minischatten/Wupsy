import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

/// Image imports in the real editor window with its real message sheet. Only the file panel is
/// replaced. Synthetic project, images and preferences.
@MainActor final class WSSImageImportDialogTests: XCTestCase {
    private typealias Relief = WSSMusicNotesRelief
    private var fixtures: WSSEditorLivePreviewTests!
    private var controller: WSSEditorWindowController!
    private var suite: String!
    private var defaults: UserDefaults!
    private var doc: WSSEditorDocument!
    private var id: WSSLayerID!
    private var good: URL!
    private var tooLarge: URL!
    private var window: NSWindow { controller.window! }

    override func setUp() async throws {
        _ = NSApplication.shared
        fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
        let project = try await fixtures.project("WSS-Music-Notes-Paths")
        doc = WSSEditorDocument(project: project)
        id = doc.identity.layers[0].id
        doc.select(.layer(id))
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try doc.changeMusicNotesRelief(id, name: "Pattern") {
            $0.pattern = .init(.weave)
            $0.pattern?.enabled = true
        }
        doc.undoManager.removeAllActions()
        let root = fixtures.helper.root
        good = root.appendingPathComponent("good.png")
        try WSSImageImportTests().image(width: 64, height: 48).write(to: good)
        // 6144 x 6144 pixels need 192 MiB with their smaller levels.
        tooLarge = root.appendingPathComponent("large.png")
        try WSSImageImportTests().image(width: 6144, height: 6144).write(to: tooLarge)
        suite = testDomain("Wupsy-Image-Import")
        defaults = UserDefaults(suiteName: suite)!
        doc.snapping = WSSSnappingSettings(defaults: defaults)
        controller = WSSEditorWindowController(
            document: doc, onClose: {},
            sizePreferences: .init(defaults: defaults), appearance: .init(defaults: defaults))
        controller.showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        try await settle()
    }

    override func tearDown() async throws {
        doc.close()
        controller.close()
        await doc.waitForDraftCleanup()
        controller = nil
        doc = nil
        try await fixtures.tearDown()
        defaults.removePersistentDomain(forName: suite)
    }

    private func settle() async throws {
        await doc.waitForPreview()
        for _ in 0..<12 {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    /// Native controls of the whole window and whether they can be used.
    private func controls() -> [Bool] {
        func all(_ view: NSView) -> [NSControl] {
            ((view as? NSControl).map { [$0] } ?? []) + view.subviews.flatMap(all)
        }
        return all(window.contentView!).map(\.isEnabled)
    }

    /// Confirms the message like a click on OK.
    private func confirmMessage() async throws {
        func button(_ view: NSView) -> NSButton? {
            if let button = view as? NSButton, button.title == ProductText.ok.text { return button }
            return view.subviews.lazy.compactMap { button($0) }.first
        }
        func confirmation() -> NSButton? {
            window.attachedSheet?.contentView.flatMap { button($0) }
        }
        for _ in 0..<1000 where confirmation() == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        // While it is open the window is updated as in daily use.
        try await settle()
        try XCTUnwrap(confirmation(), "No message").performClick(nil)
    }

    private var pattern: WSSReliefPattern? { doc.materialLayer(id)?.sharedRelief?.pattern }

    /// Runs an action that ends with a message, and confirms it.
    private func rejected(_ line: UInt = #line, _ action: @escaping @MainActor () async -> Void)
        async throws
    {
        let model = doc.state.workingModel
        let assets = Set(doc.state.sessionAssets.keys)
        let revision = doc.state.workingRevision
        let steps = doc.undoManager.canUndo
        let before = controls()
        XCTAssertGreaterThan(before.filter { $0 }.count, 10, line: line)
        let task = Task { await action() }
        try await confirmMessage()
        await task.value
        try await settle()
        XCTAssertNil(window.attachedSheet, line: line)
        XCTAssertEqual(controls(), before, line: line)
        XCTAssertTrue(doc.permitsStructureEditing, line: line)
        XCTAssertFalse(doc.importingImage, line: line)
        XCTAssertEqual(doc.state.workingModel, model, line: line)
        XCTAssertEqual(Set(doc.state.sessionAssets.keys), assets, line: line)
        XCTAssertEqual(doc.state.workingRevision, revision, line: line)
        XCTAssertEqual(doc.undoManager.canUndo, steps, line: line)
    }

    /// A sheet in place of the file panel, which ends right before the message begins.
    private func file(_ url: URL) -> () async -> URL? {
        { [self] in
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: .titled,
                backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            return await withCheckedContinuation { continuation in
                window.beginSheet(panel) { _ in
                    panel.orderOut(nil)
                    continuation.resume(returning: url)
                }
                Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    window.endSheet(panel, returnCode: .OK)
                }
            }
        }
    }

    func testRejectedPatternImagesLeaveTheEditorUsableAndTheNextOneWorks() async throws {
        let previous = pattern
        doc.chooseImageFile = file(tooLarge)
        for _ in 0..<3 {
            try await rejected { [self] in await doc.chooseMusicNotesImage(.pattern, id) }
        }
        XCTAssertEqual(pattern, previous)
        doc.chooseImageFile = file(good)
        await doc.chooseMusicNotesImage(.pattern, id)
        try await settle()
        XCTAssertNil(window.attachedSheet)
        XCTAssertEqual(pattern?.kind, .custom)
        XCTAssertEqual(pattern?.picture?.displayName, "good.png")
        XCTAssertFalse(
            (doc.previewResources.musicNotes?.pictures ?? [:]).isEmpty
                && doc.previewResources.texts.isEmpty)
        // A failed replacement keeps the picture.
        doc.chooseImageFile = file(tooLarge)
        try await rejected { [self] in await doc.chooseMusicNotesImage(.pattern, id) }
        // One step for the pattern and its picture.
        let chosen = pattern
        doc.undoManager.undo()
        XCTAssertEqual(pattern, previous)
        XCTAssertFalse(doc.undoManager.canUndo)
        doc.undoManager.redo()
        XCTAssertEqual(pattern, chosen)
        try doc.setMusicNotesRelief(.gloss, value: 20, layer: id)
        XCTAssertEqual(doc.materialLayer(id)?.sharedRelief?.gloss, 0.2)
    }

    /// The message sheet is shared by all imports.
    func testOtherRejectedImagesLeaveTheEditorUsable() async throws {
        doc.chooseImageFile = file(tooLarge)
        try await rejected { [self] in await doc.chooseMusicNotesImage(.surface, id) }
        try await rejected { [self] in await doc.chooseImage() }
        let broken = fixtures.helper.root.appendingPathComponent("broken.png")
        try Data("broken".utf8).write(to: broken)
        doc.chooseImageFile = file(broken)
        try await rejected { [self] in await doc.chooseMusicNotesImage(.pattern, id) }
    }

    /// The real file panel, canceled and confirmed.
    func testFilePanelEndsLeaveTheEditorUsable() async throws {
        let before = controls()
        let model = doc.state.workingModel
        let task = Task { await doc.chooseMusicNotesImage(.pattern, id) }
        for _ in 0..<500 where window.attachedSheet == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        let panel = try XCTUnwrap(window.attachedSheet as? NSOpenPanel)
        try await settle()
        panel.cancel(nil)
        await task.value
        try await settle()
        XCTAssertNil(window.attachedSheet)
        XCTAssertEqual(controls(), before)
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertFalse(doc.undoManager.canUndo)
        XCTAssertFalse(doc.importingImage)
    }

    // MARK: Pattern menu

    private func nodes(_ any: Any, _ depth: Int = 0) -> [NSObject] {
        guard depth < 40, let object = any as? NSObject else { return [] }
        let children =
            object.responds(to: #selector(NSAccessibilityProtocol.accessibilityChildren))
            ? object.value(forKey: "accessibilityChildren") as? [Any] ?? [] : []
        return [object] + children.flatMap { nodes($0, depth + 1) }
    }

    func testCustomPatternOpensThePickerOnlyWithoutAPicture() async throws {
        enableEnhancedUserInterface()
        let host = NSWindow(
            contentRect: NSRect(x: 100, y: 0, width: 330, height: 1000), styleMask: .titled,
            backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        host.contentView = NSHostingView(
            rootView: WSSMusicNotesReliefControls(
                document: doc, layer: id, initiallyExpanded: true
            ).frame(width: 330, height: 1000, alignment: .top))
        host.orderFrontRegardless()
        defer { host.close() }
        // An AppKit animation that never ends can keep a closed popover with everything it shows.
        let still = NotificationCenter.default.addObserver(
            forName: NSPopover.willShowNotification, object: nil, queue: nil
        ) { note in
            let popover = note.object as? NSPopover
            MainActor.assumeIsolated { popover?.animates = false }
        }
        defer { NotificationCenter.default.removeObserver(still) }
        try await settle()
        func title(_ kind: WSSReliefPattern.Kind) -> String {
            Relief.text("pattern." + kind.rawValue)
        }
        func menu() throws -> NSObject {
            try XCTUnwrap(
                nodes(host.contentView!).first {
                    $0.responds(to: #selector(NSAccessibilityProtocol.accessibilityIdentifier))
                        && $0.value(forKey: "accessibilityIdentifier") as? String
                            == "wss.musicNotes.relief.patternKind"
                })
        }
        func shown() throws -> String? {
            try menu().value(forKey: "accessibilityValue") as? String
        }
        /// SwiftUI draws the menu itself: open it and choose from the real one once it tracks.
        func select(_ kind: WSSReliefPattern.Kind) async throws {
            let item = WSSReliefPattern.Kind.allCases.firstIndex(of: kind)!
            var chosen = false
            let observer = NotificationCenter.default.addObserver(
                forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
            ) { note in
                guard let tracked = note.object as? NSMenu else { return }
                nonisolated(unsafe) let menu = tracked
                chosen = true
                RunLoop.main.perform(inModes: [.eventTracking, .common]) {
                    MainActor.assumeIsolated {
                        menu.performActionForItem(at: item)
                        menu.cancelTrackingWithoutAnimation()
                    }
                }
            }
            defer { NotificationCenter.default.removeObserver(observer) }
            _ = try menu().perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
            try await settle()
            XCTAssertTrue(chosen, "The menu did not open")
        }
        func picker() -> NSWindow? {
            host.childWindows?.first { $0.isVisible }
        }
        /// Escape closes it like in the app. Closing its window would bypass the popover, and
        /// macOS 26 would then keep this window with everything it shows.
        func close(_ open: NSWindow) async throws {
            let escape = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: open.windowNumber, context: nil, characters: "\u{1B}",
                    charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
            open.sendEvent(escape)
            for _ in 0..<200 where picker() != nil { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertNil(picker())
        }
        let model = doc.state.workingModel
        let previous = pattern
        XCTAssertNil(picker())

        // Leaving the picker changes nothing, and the menu shows the previous pattern.
        try await select(.custom)
        let open = try XCTUnwrap(picker())
        XCTAssertEqual(doc.state.workingModel, model)
        try await close(open)
        XCTAssertEqual(try shown(), title(.weave))
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertFalse(doc.undoManager.canUndo)

        // It opens again, and an own file is taken with one click.
        doc.chooseImageFile = { [good] in good }
        try await select(.custom)
        let again = try XCTUnwrap(picker())
        let own = try XCTUnwrap(
            nodes(again.contentView!).first { node in
                // Not every node has both, and asking for a missing one raises an exception.
                ["accessibilityLabel", "accessibilityTitle"].contains { key in
                    node.responds(to: NSSelectorFromString(key))
                        && node.value(forKey: key) as? String
                            == WSSMusicNotesText.text("texture.custom")
                }
            })
        _ = own.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
        for _ in 0..<200 where pattern?.picture == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        try await settle()
        XCTAssertNil(picker())
        XCTAssertEqual(pattern?.kind, .custom)
        XCTAssertEqual(try shown(), title(.custom))
        let picture = try XCTUnwrap(pattern?.picture)

        // With a stored picture the change is direct.
        try await select(.weave)
        XCTAssertEqual(pattern?.kind, .weave)
        try await select(.custom)
        XCTAssertNil(picker())
        XCTAssertEqual(pattern?.kind, .custom)
        XCTAssertEqual(pattern?.picture, picture)

        // Removed: the button stays, and the menu asks again after another pattern.
        try doc.changeMusicNotesRelief(id, name: "Remove") { $0.pattern?.picture = nil }
        try await settle()
        XCTAssertEqual(pattern?.kind, .custom)
        try await select(.weave)
        try await select(.custom)
        let last = try XCTUnwrap(picker())
        XCTAssertEqual(pattern?.kind, .weave)
        try await close(last)
        doc.undoManager.undo()
        doc.undoManager.undo()
        XCTAssertEqual(pattern?.picture, picture)
        for _ in 0..<3 { doc.undoManager.undo() }
        XCTAssertEqual(pattern, previous)
    }

    // MARK: Text layers

    /// The same controls, dialogs and messages with letters in place of notes.
    private func useText() async throws {
        try doc.addText()
        id = try XCTUnwrap(doc.identity.layers.last).id
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try doc.changeMusicNotesRelief(id, name: "Pattern") {
            $0.pattern = .init(.weave)
            $0.pattern?.enabled = true
        }
        doc.undoManager.removeAllActions()
        try await settle()
    }
    func testTextRejectedPatternImages() async throws {
        try await useText()
        try await testRejectedPatternImagesLeaveTheEditorUsableAndTheNextOneWorks()
    }
    func testTextOtherRejectedImages() async throws {
        try await useText()
        try await testOtherRejectedImagesLeaveTheEditorUsable()
    }
    func testTextFilePanelEnds() async throws {
        try await useText()
        try await testFilePanelEndsLeaveTheEditorUsable()
    }
    func testTextCustomPatternOpensThePickerOnlyWithoutAPicture() async throws {
        try await useText()
        try await testCustomPatternOpensThePickerOnlyWithoutAPicture()
    }
}
