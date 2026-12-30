import AppKit
import XCTest

@testable import Wupsy

/// Rejected numeric drafts must not block closing or reverting. Real editor window,
/// field editor, alert sheet and close paths; synthetic project and preferences.
@MainActor final class WSSEditorInvalidInputTests: XCTestCase {
    var fixture: WSSMaskManagementTests!
    var controller: WSSEditorWindowController!
    var suite: String!
    var defaults: UserDefaults!
    var doc: WSSEditorDocument { fixture.doc }
    var window: NSWindow { controller.window! }

    override func setUp() async throws {
        _ = NSApplication.shared
        fixture = WSSMaskManagementTests()
        try await fixture.setUp()
        suite = testDomain("Wupsy-InvalidInput")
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
        controller = nil
        try await fixture.tearDown()
        defaults.removePersistentDomain(forName: suite)
    }
    private func settle() async throws {
        await doc.waitForPreview()
        window.contentView?.layoutSubtreeIfNeeded()
        for _ in 0..<3 { await Task.yield() }
        window.contentView?.layoutSubtreeIfNeeded()
    }
    private func field(_ title: String, in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.accessibilityLabel() == title { return field }
        return view.subviews.lazy.compactMap { self.field(title, in: $0) }.first
    }
    private func edit(_ value: String) async throws -> (NSTextField, NSTextView) {
        doc.select(.layer(doc.identity.layers[0].id))
        try await settle()
        let input = try XCTUnwrap(field(WSSImageProperty.centerX.title, in: window.contentView!))
        XCTAssertTrue(window.makeFirstResponder(input))
        let editor = try XCTUnwrap(input.currentEditor() as? NSTextView)
        editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
        editor.insertText(value, replacementRange: editor.selectedRange())
        return (input, editor)
    }

    private var effect: WSSEditorSelection {
        .effect(doc.identity.layers[0].id, doc.identity.layers[0].effects[0])
    }
    private var centerX: Float {
        guard case .image(let image) = doc.state.workingModel.layers[0].content else { return .nan }
        return WSSImageProperty.centerX.value(image)
    }
    private var disk: Data { get throws { try Data(contentsOf: doc.project.handle.entry) } }
    private func hint(of input: NSTextField) throws -> NSTextField {
        let stack = try XCTUnwrap(input.superview as? NSStackView)
        return try XCTUnwrap(stack.views.last as? NSTextField)
    }
    private func confirm(_ editor: NSTextView) {
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    }
    private func sheet() async throws -> NSWindow {
        for _ in 0..<100 {
            if let sheet = window.attachedSheet { return sheet }
            try await Task.sleep(for: .milliseconds(10))
        }
        return try XCTUnwrap(window.attachedSheet, "Expected a warning sheet")
    }
    private func button(_ title: String, in view: NSView) -> NSButton? {
        if let button = view as? NSButton, button.title == title { return button }
        return view.subviews.lazy.compactMap { self.button(title, in: $0) }.first
    }
    private func press(_ title: String) async throws {
        let sheet = try await sheet()
        try XCTUnwrap(button(title, in: sheet.contentView!)).performClick(nil)
        try await waitForDismissal()
        try await Task.sleep(for: .milliseconds(30))
    }
    /// The sheet leaves the window before the close has finished resolving, and
    /// another close request is ignored until then. Waits at most about one second.
    private func waitForDismissal() async throws {
        for _ in 0..<100 where window.attachedSheet != nil || doc.isResolvingClose {
            try await Task.sleep(for: .milliseconds(10))
        }
    }
    private func assertInvalidDraftKept(_ input: NSTextField, _ editor: NSTextView) throws {
        XCTAssertTrue(window.isVisible)
        XCTAssertFalse(doc.closed)
        XCTAssertTrue(window.firstResponder === editor)
        XCTAssertEqual(input.stringValue, "999999999")
        XCTAssertTrue(input.isEnabled)
        XCTAssertFalse(try hint(of: input).isHidden)
    }

    func testConfirmedInvalidValueShowsHintAndNeverSaves() async throws {
        let original = try disk
        try doc.setImage(.opacity, value: 0.5, layer: doc.identity.layers[0].id)
        try await settle()
        let model = doc.state.workingModel
        let (input, editor) = try await edit("999999999")
        confirm(editor)
        XCTAssertFalse(try hint(of: input).isHidden)
        let saving = Task { await doc.save() }
        try await press(ProductText.ok.text)
        let saved = await saving.value
        XCTAssertFalse(saved)
        let commands = WSSEditorCommands(document: doc, window: window)
        XCTAssertTrue(commands.canPerform(.save))
        commands.perform(.save)
        try await press(ProductText.ok.text)
        XCTAssertEqual(try disk, original)
        XCTAssertEqual(doc.state.workingModel, model)
        try assertInvalidDraftKept(input, editor)
    }

    func testEveryClosePathWarnsOnceAndCancelKeepsEverything() async throws {
        for dirty in [false, true] {
            if dirty {
                _ = window.makeFirstResponder(nil)
                try doc.setImage(.opacity, value: 0.5, layer: doc.identity.layers[0].id)
            }
            let model = doc.state.workingModel
            let undo = doc.undoManager.canUndo
            let (input, editor) = try await edit("999999999")
            if !dirty { confirm(editor) }  // The dirty round leaves the draft unconfirmed.
            let closeButton = try XCTUnwrap(window.standardWindowButton(.closeButton))
            let commandW = try XCTUnwrap(
                NSMenuItem(
                    title: "", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"
                ).action)
            let paths: [() -> Void] = [
                { closeButton.performClick(nil) },
                { _ = NSApp.sendAction(commandW, to: self.window, from: nil) },
            ]
            for close in paths {
                close()
                let first = try await sheet()
                XCTAssertTrue(doc.isResolvingClose)
                XCTAssertFalse(controller.windowShouldClose(window))
                XCTAssertTrue(window.attachedSheet === first)
                try await press(ProductText.cancel.text)
                XCTAssertNil(window.attachedSheet, "No second dialog")
                try assertInvalidDraftKept(input, editor)
                XCTAssertEqual(doc.state.workingModel, model)
                XCTAssertEqual(doc.undoManager.canUndo, undo)
            }
            // The editor stays usable: Escape drops the draft as before.
            editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            XCTAssertTrue(try hint(of: input).isHidden)
        }
    }

    func testWarningDefaultsToCancelForReturnAndEscape() async throws {
        let (input, editor) = try await edit("999999999")
        for (characters, code) in [("\r", UInt16(36)), ("\u{1B}", UInt16(53))] {
            window.performClose(nil)
            let alert = try await sheet()
            XCTAssertNotNil(button(EditorText.closeWithoutSaving.text, in: alert.contentView!))
            let event = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: alert.windowNumber, context: nil, characters: characters,
                    charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
            try await Task.sleep(for: .milliseconds(100))
            XCTAssertEqual(alert.defaultButtonCell?.title, ProductText.cancel.text)
            if !alert.performKeyEquivalent(with: event) { alert.sendEvent(event) }
            try await waitForDismissal()
            XCTAssertNil(window.attachedSheet, "Key code \(code) must cancel")
            XCTAssertFalse(doc.isResolvingClose, "Key code \(code): close still resolving")
            try assertInvalidDraftKept(input, editor)
        }
    }

    func testCloseWithoutSavingDiscardsEverythingAndKeepsTheFile() async throws {
        for dirty in [false, true] {
            if dirty {
                tearDownEditor()
                try await setUp()
                try doc.setImage(.opacity, value: 0.5, layer: doc.identity.layers[0].id)
            }
            let original = try disk
            let (_, editor) = try await edit("999999999")
            confirm(editor)
            window.performClose(nil)
            try await press(EditorText.closeWithoutSaving.text)
            XCTAssertNil(window.attachedSheet)
            XCTAssertFalse(window.isVisible)
            XCTAssertEqual(try disk, original)
        }
    }
    private func tearDownEditor() {
        doc.close()
        controller.close()
        defaults.removePersistentDomain(forName: suite)
    }

    func testRevertDiscardsInvalidDraftAndRestoresSavedVersion() async throws {
        let original = try disk
        let saved = doc.state.workingModel
        for dirty in [false, true] {
            if dirty {
                try doc.setImage(.centerX, value: 40, layer: doc.identity.layers[0].id)
                try doc.setImage(.opacity, value: 0.5, layer: doc.identity.layers[0].id)
                try await settle()
            }
            let unsaved = doc.state.workingModel
            let shown = dirty ? Float(40) : centerX
            for confirmed in [true, false] {
                let (input, editor) = try await edit("999999999")
                if confirmed { confirm(editor) }
                let commands = WSSEditorCommands(document: doc, window: window)
                XCTAssertTrue(commands.canPerform(.revert))
                XCTAssertTrue(
                    controller.validateToolbarItem(
                        try XCTUnwrap(
                            window.toolbar?.items.first {
                                $0.itemIdentifier.rawValue == "wss.revert"
                            })))
                commands.perform(.revert)
                try await settle()
                XCTAssertEqual(doc.state.workingModel, saved)
                XCTAssertFalse(doc.isDirty)
                XCTAssertTrue(try hint(of: input).isHidden)
                XCTAssertNotEqual(input.stringValue, "999999999")
                XCTAssertNil(input.currentEditor())
                XCTAssertTrue(doc.finishEditing())
                XCTAssertFalse(doc.canRevert)
                if dirty {
                    // Revert stays one undoable step, without the rejected text.
                    doc.undoManager.undo()
                    XCTAssertEqual(doc.state.workingModel, unsaved)
                    try await settle()
                    XCTAssertEqual(
                        Float(input.stringValue.replacingOccurrences(of: ",", with: ".")), shown)
                    if confirmed {
                        XCTAssertTrue(doc.canRevert)
                    } else {
                        doc.undoManager.redo()
                        XCTAssertEqual(doc.state.workingModel, saved)
                    }
                }
            }
        }
        XCTAssertEqual(try disk, original)
        // Normal editing and saving continue afterwards.
        let (_, editor) = try await edit("41")
        confirm(editor)
        XCTAssertEqual(centerX, 41)
        let didSave = await doc.save()
        XCTAssertTrue(didSave)
        XCTAssertNotEqual(try disk, original)
        window.performClose(nil)
        XCTAssertNil(window.attachedSheet)
        XCTAssertFalse(window.isVisible)
    }

    func testValidChangesKeepTheExistingCloseDialog() async throws {
        let (_, editor) = try await edit("42")
        window.performClose(nil)  // Unconfirmed valid text commits, as before.
        let alert = try await sheet()
        XCTAssertEqual(centerX, 42)
        XCTAssertFalse(window.firstResponder === editor)
        XCTAssertNotNil(button(ProductText.save.text, in: alert.contentView!))
        XCTAssertNotNil(button(EditorText.dontSave.text, in: alert.contentView!))
        XCTAssertNil(button(EditorText.closeWithoutSaving.text, in: alert.contentView!))
        try await press(ProductText.cancel.text)
        XCTAssertTrue(window.isVisible)
    }

    func testNumericFieldsOfDifferentEffectsShareTheBehaviour() async throws {
        let original = try disk
        let saved = doc.state.workingModel
        let additions: [(String, () throws -> Void)] = [
            ("starfield", { try self.doc.addStarfield() }), ("fog", { try self.doc.addFog() }),
            ("slime", { try self.doc.addSlime() }), ("rain", { try self.doc.addRain() }),
            (
                "effect",
                {
                    self.doc.select(
                        .effect(
                            self.doc.identity.layers[0].id, self.doc.identity.layers[0].effects[0]))
                }
            ),
        ]
        func inputs(_ view: NSView) -> [NSTextField] {
            if let field = view as? NSTextField,
                field.delegate is WSSParameterTextField.Coordinator
            {
                return [field]
            }
            return view.subviews.flatMap(inputs)
        }
        for (name, add) in additions {
            _ = window.makeFirstResponder(nil)
            try add()
            try await settle()
            try await Task.sleep(for: .milliseconds(100))
            try await settle()
            let fields = inputs(window.contentView!).filter(\.isEnabled)
            let input = try XCTUnwrap(fields.last, name)
            XCTAssertTrue(window.makeFirstResponder(input), name)
            let editor = try XCTUnwrap(input.currentEditor() as? NSTextView, name)
            editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
            editor.insertText("999999999999", replacementRange: editor.selectedRange())
            confirm(editor)
            XCTAssertFalse(try hint(of: input).isHidden, name)
            window.performClose(nil)
            try await press(ProductText.cancel.text)
            XCTAssertEqual(input.stringValue, "999999999999", name)
            XCTAssertTrue(window.firstResponder === editor, name)
            let commands = WSSEditorCommands(document: doc, window: window)
            XCTAssertTrue(commands.canPerform(.revert), name)
            commands.perform(.revert)
            try await settle()
            XCTAssertEqual(doc.state.workingModel, saved, name)
            XCTAssertTrue(doc.finishEditing(), name)
        }
        XCTAssertEqual(try disk, original)
    }

    func testRestoreAndQuitWarnAndCancelPreservesTheDraft() async throws {
        let coordinator = WSSEditorCoordinator(
            lookup: { _ in throw WSSEditorOpenError.unavailable })
        defer { coordinator.shutdown() }
        // The document path shared by quit, restore and the window close button.
        let (input, editor) = try await edit("999999999")
        confirm(editor)
        let resolving = Task { await doc.resolveChanges() }
        try await press(ProductText.cancel.text)
        let cancelled = await resolving.value
        XCTAssertFalse(cancelled)
        try await settle()
        try assertInvalidDraftKept(input, editor)
        let discarding = Task { await doc.resolveChanges() }
        try await press(EditorText.closeWithoutSaving.text)
        let approved = await discarding.value
        XCTAssertTrue(approved)
        XCTAssertFalse(doc.interactionLocked)
    }

    func testRestoreAndQuitThroughTheCoordinator() async throws {
        let (helper, project) = try await WSSEditorEditingTests().fixture()
        defer { try? helper.tearDownWithError() }
        let maintenance = MaintenanceCoordinator()
        var opened: WSSEditorWindowController?
        let defaults = defaults!
        let coordinator = WSSEditorCoordinator(
            maintenance: maintenance, lookup: { _ in project.handle.wallpaper },
            load: { _ in project },
            makeWindow: { document, close in
                let controller = WSSEditorWindowController(
                    document: document, onClose: close,
                    sizePreferences: .init(defaults: defaults),
                    appearance: .init(defaults: defaults))
                opened = controller
                return controller
            })
        defer { coordinator.shutdown() }
        try await coordinator.open(wallpaperID: project.handle.id)
        // Point the helpers at the coordinator's own real window and document.
        let own = controller
        controller = try XCTUnwrap(opened)
        defer { controller = own }
        let document = controller.editorDocument
        window.makeKeyAndOrderFront(nil)
        document.select(.layer(document.identity.layers[0].id))
        for _ in 0..<5 {
            await document.waitForPreview()
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
        let input = try XCTUnwrap(field(WSSImageProperty.centerX.title, in: window.contentView!))
        XCTAssertTrue(window.makeFirstResponder(input))
        let editor = try XCTUnwrap(input.currentEditor() as? NSTextView)
        editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
        editor.insertText("999999999", replacementRange: editor.selectedRange())
        confirm(editor)

        func answer(_ title: String) async throws {
            let alert = try await sheet()
            try await Task.sleep(for: .milliseconds(150))  // Let SwiftUI apply any lock.
            try XCTUnwrap(button(title, in: alert.contentView!)).performClick(nil)
        }
        for restore in [false, true] {
            let job = restore ? try maintenance.reserve(.restore) : nil
            if restore { try maintenance.freeze() }
            let resolving = Task { () -> Bool in
                if restore {
                    return await coordinator.resolveAndCloseAllForMaintenance() == .approved
                }
                return await coordinator.approveTermination()
            }
            try await answer(ProductText.cancel.text)
            let approved = await resolving.value
            XCTAssertFalse(approved)
            if restore {
                try maintenance.cancelFreeze()
                job?.finish()
            }
            try await Task.sleep(for: .milliseconds(50))
            XCTAssertNil(window.attachedSheet)
            XCTAssertTrue(window.firstResponder === editor)
            XCTAssertEqual(input.stringValue, "999999999")
            XCTAssertTrue(input.isEnabled)
            XCTAssertFalse(document.interactionLocked)
        }
        let quitting = Task { await coordinator.approveTermination() }
        try await answer(EditorText.closeWithoutSaving.text)
        let quit = await quitting.value
        XCTAssertTrue(quit)
    }

    func testTypingAloneEnablesRevertInMenusAndToolbar() async throws {
        let commands = WSSEditorCommands(document: doc, window: window)
        XCTAssertFalse(commands.canPerform(.revert))
        var published = 0
        let observation = doc.objectWillChange.sink { published += 1 }
        defer { observation.cancel() }
        let (_, editor) = try await edit("999999999")
        XCTAssertGreaterThan(published, 0)  // The SwiftUI menu refreshes from this.
        XCTAssertTrue(commands.canPerform(.revert))
        XCTAssertTrue(commands.canPerform(.save))  // Saving explains why it cannot.
        editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertFalse(commands.canPerform(.revert))
    }

    private var parameterInputs: [NSTextField] {
        func inputs(_ view: NSView) -> [NSTextField] {
            if let field = view as? NSTextField,
                field.delegate is WSSParameterTextField.Coordinator
            {
                return [field]
            }
            return view.subviews.flatMap(inputs)
        }
        return inputs(window.contentView!)
    }
    private func refusals(_ input: NSTextField) -> Int {
        (input.delegate as? WSSParameterTextField.Coordinator)?.refusedEndEditing ?? -1
    }

    /// AppKit beeps for every refused resignation; the sound itself is not observable here.
    func testSavingAndDiscardingNeverAskARejectedFieldToResign() async throws {
        var (input, editor) = try await edit("999999999")
        confirm(editor)
        // Held strongly: the field's delegate reference ends with the window.
        var coordinator = try XCTUnwrap(input.delegate as? WSSParameterTextField.Coordinator)
        try XCTUnwrap(window.standardWindowButton(.closeButton)).performClick(nil)
        try await press(ProductText.cancel.text)
        let saving = Task { await doc.save() }
        try await press(ProductText.ok.text)
        _ = await saving.value
        XCTAssertEqual(coordinator.refusedEndEditing, 0)
        doc.revert()
        try await settle()
        XCTAssertEqual(coordinator.refusedEndEditing, 0)
        (input, editor) = try await edit("999999999")
        coordinator = try XCTUnwrap(input.delegate as? WSSParameterTextField.Coordinator)
        window.performClose(nil)
        try await press(EditorText.closeWithoutSaving.text)
        XCTAssertFalse(window.isVisible)
        XCTAssertEqual(coordinator.refusedEndEditing, 0)
    }

    /// Slime, fog and music notes disable their inspector while a save or sheet is active.
    /// Save As once lost the draft that way and wrote a copy with the old value.
    func testSaveAndSaveAsAreRefusedWithoutAnyWriteInEveryInspector() async throws {
        let helper = WSSEditorWorkspaceTests()
        try await helper.setUp()
        let storage = helper.helper.root.appendingPathComponent("library.json")
        try JSONEncoder().encode([helper.item!]).write(to: storage)
        let store = ManagedWallpaperStore(storage: storage)
        let defaults = defaults!
        var opened: WSSEditorWindowController?
        var writes = 0
        let coordinator = WSSEditorCoordinator(
            lookup: { id in try XCTUnwrap(try store.load().first { $0.id == id }) },
            save: { snapshot in
                writes += 1
                let item = try XCTUnwrap(try store.load().first)
                let candidate = try await WSSManifestSaveValidator().prepare(
                    snapshot, handle: WSSExistingProjectResolver.resolve(item))
                return try await store.commitWSSManifest(candidate)
            },
            saveAs: { snapshot in
                writes += 1
                return try await store.saveWSSAs(snapshot)
            },
            makeWindow: { document, close in
                let controller = WSSEditorWindowController(
                    document: document, onClose: close,
                    sizePreferences: .init(defaults: defaults),
                    appearance: .init(defaults: defaults))
                opened = controller
                return controller
            })
        try await coordinator.open(wallpaperID: helper.item.id)
        let own = controller
        controller = try XCTUnwrap(opened)
        var document = controller.editorDocument
        func idle() async throws {
            for _ in 0..<5 {
                await document.waitForPreview()
                window.contentView?.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(30))
            }
        }
        func files() throws -> [String: Data] {
            let root = helper.helper.root
            var result: [String: Data] = [:]
            for path in try FileManager.default.subpathsOfDirectory(atPath: root.path) {
                result[path] = (try? Data(contentsOf: root.appendingPathComponent(path))) ?? Data()
            }
            return result
        }
        window.makeKeyAndOrderFront(nil)
        for kind in ["slime", "fog", "music", "starfield", "rain"] {
            _ = window.makeFirstResponder(nil)
            switch kind {
            case "slime": try document.addSlime()
            case "fog": try document.addFog()
            case "music": try document.addMusicNotes()
            case "starfield": try document.addStarfield()
            default: try document.addRain()
            }
            try await idle()
            for confirmed in [true, false] {
                let input = try XCTUnwrap(parameterInputs.filter(\.isEnabled).last, kind)
                XCTAssertTrue(window.makeFirstResponder(input), kind)
                let editor = try XCTUnwrap(input.currentEditor() as? NSTextView, kind)
                editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
                editor.insertText("999999999999", replacementRange: editor.selectedRange())
                if confirmed { confirm(editor) }
                let model = document.state.workingModel
                let before = try files()
                let library = try store.load().map(\.id)
                for action in [WSSEditorCommands.Action.saveAs, .save] {
                    let commands = WSSEditorCommands(document: document, window: window)
                    XCTAssertTrue(commands.canPerform(action), kind)
                    commands.perform(action)
                    let notice = try await sheet()
                    XCTAssertNil(
                        button(ProductText.cancel.text, in: notice.contentView!),
                        "\(kind): only the notice, no name request")
                    // A re-render while the sheet is open must not drop the draft.
                    document.objectWillChange.send()
                    try await Task.sleep(for: .milliseconds(150))
                    try await press(ProductText.ok.text)
                    XCTAssertNil(window.attachedSheet, kind)
                    XCTAssertTrue(window.firstResponder === editor, kind)
                    XCTAssertEqual(input.stringValue, "999999999999", kind)
                    XCTAssertFalse(try hint(of: input).isHidden, kind)
                }
                XCTAssertEqual(writes, 0, kind)
                XCTAssertEqual(try files(), before, kind)
                XCTAssertEqual(try store.load().map(\.id), library, kind)
                XCTAssertEqual(document.state.workingModel, model, kind)
                XCTAssertEqual(refusals(input), 0, kind)
                editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
                try await idle()
            }
        }
        // Corrected input saves normally, and Save As asks for the name again.
        let input = try XCTUnwrap(parameterInputs.filter(\.isEnabled).last)
        let valid = input.stringValue
        func type(_ text: String) throws {
            if input.currentEditor() == nil { XCTAssertTrue(window.makeFirstResponder(input)) }
            let editor = try XCTUnwrap(input.currentEditor() as? NSTextView)
            editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
            editor.insertText(text, replacementRange: editor.selectedRange())
        }
        try type("abc")
        try type(valid)
        let saved = await document.save()
        XCTAssertTrue(saved)
        XCTAssertEqual(writes, 1)
        XCTAssertNil(window.attachedSheet)
        try type(valid)
        WSSEditorCommands(document: document, window: window).perform(.saveAs)
        try await press(ProductText.save.text)
        for _ in 0..<200 where controller.editorDocument === document {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(writes, 2)
        XCTAssertEqual(try store.load().count, 2)
        document = controller.editorDocument
        try await idle()
        controller = own
        coordinator.shutdown()
        try await helper.tearDown()
    }

    private var outline: NSOutlineView {
        func find(_ view: NSView) -> NSOutlineView? {
            if let outline = view as? NSOutlineView { return outline }
            return view.subviews.lazy.compactMap(find).first
        }
        return find(window.contentView!)!
    }
    private var canvas: WSSCanvasScrollView {
        func find(_ view: NSView) -> WSSCanvasScrollView? {
            if let canvas = view as? WSSCanvasScrollView { return canvas }
            return view.subviews.lazy.compactMap(find).first
        }
        return find(window.contentView!)!
    }
    private func mouse(_ type: NSEvent.EventType, _ point: NSPoint) throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                pressure: 1))
    }

    /// Every document change stays refused, but quietly and without leaving the field.
    func testBlockedDocumentActionsKeepTheFieldWithoutAskingItToResign() async throws {
        let first = doc.identity.layers[0].id
        let second = doc.identity.layers[1].id
        try doc.setImage(.opacity, value: 0.5, layer: first)
        try doc.setImage(.opacity, value: 0.7, layer: first)
        doc.undoManager.undo()
        try await settle()
        let (input, editor) = try await edit("999999999")
        confirm(editor)
        let coordinator = try XCTUnwrap(input.delegate as? WSSParameterTextField.Coordinator)
        let model = doc.state.workingModel
        let selection = doc.selection
        let editorWindow = try XCTUnwrap(window as? WSSEditorNativeWindow)
        let row = outline.convert(
            NSPoint(
                x: outline.rect(ofRow: outline.numberOfRows - 1).midX,
                y: outline.rect(ofRow: outline.numberOfRows - 1).midY), to: nil)
        let center = canvas.convert(
            NSPoint(x: canvas.bounds.midX, y: canvas.bounds.midY), to: nil)
        let actions: [(String, () async throws -> Void)] = [
            ("undo", { editorWindow.undo(nil) }), ("redo", { editorWindow.redo(nil) }),
            ("select layer", { self.doc.select(.layer(second)) }),
            (
                "select effect",
                {
                    self.doc.select(.effect(first, self.doc.identity.layers[0].effects[0]))
                }
            ),
            ("toggle visibility", { try? self.doc.toggleVisibility(first) }),
            ("move", { try? self.doc.moveSelection(by: 1) }),
            ("drag", { _ = try? self.doc.moveLayer(first, to: 1) }),
            ("rename", { XCTAssertFalse(self.doc.beginLayerRename(first)) }),
            ("add layer", { try? self.doc.addStarfield() }),
            ("add slime", { try? self.doc.addSlime() }),
            (
                "add effect",
                {
                    if let kind = WSSAddableEffect.allCases.first(where: self.doc.canAddEffect) {
                        try? self.doc.addEffect(kind)
                    }
                }
            ),
            (
                "delete",
                {
                    self.doc.structureCommands.perform(.delete)
                    try? self.doc.deleteSelection()
                }
            ),
            (
                "duplicate",
                {
                    self.doc.structureCommands.perform(.duplicateLayer(nil))
                    try? await self.doc.duplicateLayer(first)
                }
            ),
            ("new wallpaper", { XCTAssertFalse(self.doc.finishEditing()) }),
            (
                "transform",
                {
                    XCTAssertFalse(self.doc.activateTransformMode(first))
                    XCTAssertFalse(self.doc.beginCanvasTransform(first, kind: .move))
                }
            ),
            (
                "canvas click",
                {
                    self.window.sendEvent(try self.mouse(.leftMouseDown, center))
                    self.canvas.beginInteraction(try self.mouse(.leftMouseDown, center))
                }
            ),
            (
                "list click",
                {
                    self.window.sendEvent(try self.mouse(.leftMouseDown, row))
                    self.window.sendEvent(try self.mouse(.rightMouseDown, row))
                }
            ),
        ]
        for (name, action) in actions {
            try await action()
            try await settle()
            XCTAssertNil(window.attachedSheet, name)
            XCTAssertEqual(coordinator.refusedEndEditing, 0, name)
            XCTAssertEqual(doc.state.workingModel, model, name)
            XCTAssertEqual(doc.selection, selection, name)
            XCTAssertTrue(doc.undoManager.canUndo, name)
            XCTAssertTrue(doc.undoManager.canRedo, name)
            try assertInvalidDraftKept(input, editor)
        }
        // Ordinary text editing in the field is unaffected.
        editor.deleteBackward(nil)
        XCTAssertEqual(input.stringValue, "99999999")
        editor.insertText("1", replacementRange: editor.selectedRange())
        XCTAssertEqual(input.stringValue, "999999991")
        XCTAssertEqual(doc.state.workingModel, model)
        // Another input field keeps the standard refusal.
        XCTAssertFalse(window.makeFirstResponder(nil))
        XCTAssertEqual(coordinator.refusedEndEditing, 1)
        // After the correction everything works again.
        editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
        editor.insertText("41", replacementRange: editor.selectedRange())
        doc.select(.layer(second))
        try await settle()
        XCTAssertEqual(doc.selection, .layer(second))
        XCTAssertEqual(centerX, 41)
        try doc.toggleVisibility(second)
        XCTAssertNotEqual(doc.state.workingModel, model)
    }

    /// Accessibility clients change the list selection without a mouse click.
    func testListHighlightFollowsTheEditedSelection() async throws {
        let (input, editor) = try await edit("999999999")
        confirm(editor)
        try await settle()
        let selected = outline.selectedRow
        let selection = doc.selection
        for row in 0..<outline.numberOfRows where row != selected {
            outline.selectRowIndexes([row], byExtendingSelection: false)
            for _ in 0..<5 {
                try await settle()
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertEqual(outline.selectedRow, selected, "row \(row)")
            XCTAssertEqual(doc.selection, selection)
            try assertInvalidDraftKept(input, editor)
        }
        editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
        editor.insertText("41", replacementRange: editor.selectedRange())
        outline.selectRowIndexes([outline.numberOfRows - 1], byExtendingSelection: false)
        try await settle()
        XCTAssertNotEqual(doc.selection, selection)
        XCTAssertEqual(outline.selectedRow, outline.numberOfRows - 1)
        let destination = doc.selection
        XCTAssertEqual(centerX, 41)
        XCTAssertTrue(doc.isDirty)
        doc.undoManager.undo()
        try await settle()
        XCTAssertEqual(doc.selection, selection)
        XCTAssertEqual(outline.selectedRow, selected)
        XCTAssertFalse(doc.isDirty)
        XCTAssertFalse(doc.undoManager.canUndo)
        doc.undoManager.redo()
        try await settle()
        XCTAssertEqual(centerX, 41)
        XCTAssertEqual(doc.selection, destination)
        XCTAssertEqual(outline.selectedRow, outline.numberOfRows - 1)
        XCTAssertEqual(doc.canvasModel, WSSStaticComposition.model(doc.state.workingModel))
    }

    private func accessibility(_ role: NSAccessibility.Role, title: String? = nil) -> NSObject? {
        func find(_ any: Any, _ depth: Int) -> NSObject? {
            guard depth < 40, let object = any as? NSObject else { return nil }
            if object.responds(to: #selector(NSAccessibilityProtocol.accessibilityRole)),
                object.value(forKey: "accessibilityRole") as? String == role.rawValue,
                title.map({
                    (object.value(forKey: "accessibilityLabel") as? String)?.contains($0) == true
                }) ?? true
            {
                return object
            }
            guard object.responds(to: #selector(NSAccessibilityProtocol.accessibilityChildren)),
                let children = object.value(forKey: "accessibilityChildren") as? [Any]
            else { return nil }
            return children.lazy.compactMap { find($0, depth + 1) }.first
        }
        return find(window.contentView!, 0)
    }

    private func inspectorHeader(_ title: String? = nil) throws -> NSObject {
        try XCTUnwrap(accessibility(.disclosureTriangle, title: title))
    }

    private func toggleInspector(_ title: String? = nil) async throws {
        let header = try inspectorHeader(title)
        _ = header.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
        try await idle()
    }

    private func typeParameter(_ label: String, _ value: String) throws -> NSTextView {
        let input = try XCTUnwrap(
            parameterInputs.first {
                $0.accessibilityLabel()?.hasPrefix(label) == true && !$0.isHiddenOrHasHiddenAncestor
                    && $0.window != nil
            }, label)
        XCTAssertTrue(window.makeFirstResponder(input))
        let editor = try XCTUnwrap(input.currentEditor() as? NSTextView)
        editor.insertText(
            value, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        return editor
    }

    func testCollapseCommitsNumericFieldsOnce() async throws {
        enableEnhancedUserInterface()
        doc.select(effect)
        try await idle()
        let address = try XCTUnwrap(doc.effectAddress)
        for (label, text, confirmed) in [
            (EditorText.rippleSeed.text, "7", false), (EditorText.rippleSeed.text, "8", true),
            (EditorText.rippleDirection.text, "23", false),
        ] {
            try await toggleInspector()
            let revision = doc.state.workingRevision
            let editor = try typeParameter(label, text)
            XCTAssertTrue(doc.hasInputDraft?() == true)
            if confirmed { confirm(editor) }
            XCTAssertEqual(doc.state.workingRevision, revision + (confirmed ? 1 : 0))
            try await toggleInspector()
            XCTAssertFalse(window.firstResponder === editor)
            XCTAssertFalse(doc.hasInputDraft?() == true)
            XCTAssertEqual(doc.state.workingRevision, revision + 1)
            if text == "23" {
                XCTAssertEqual(
                    WSSEditorParameter.rippleDirection.value(
                        in: doc.state.workingModel, at: address), 23)
            } else {
                XCTAssertEqual(
                    WSSEditorParameter.rippleSeed(in: doc.state.workingModel, at: address),
                    UInt32(text))
            }
        }
        try doc.addParticles(seed: 42)
        try await idle()
        let layer = try XCTUnwrap(doc.identity.layers.last?.id)
        let group = WSSParticlesText.text("section.distribution")
        try await toggleInspector(group)
        let revision = doc.state.workingRevision
        let editor = try typeParameter(WSSSeedText.title, "77")
        try await toggleInspector(group)
        XCTAssertFalse(window.firstResponder === editor)
        XCTAssertFalse(doc.hasInputDraft?() == true)
        XCTAssertEqual(doc.state.workingRevision, revision + 1)
        XCTAssertEqual(doc.particlesLayer(layer)?.seed, 77)
        doc.undoManager.undo()
        XCTAssertEqual(doc.particlesLayer(layer)?.seed, 42)
        doc.undoManager.redo()
        XCTAssertEqual(doc.particlesLayer(layer)?.seed, 77)
    }

    func testMouseCollapseSavesExactSeedAndUnchangedInputHasNoUndo() async throws {
        enableEnhancedUserInterface()
        doc.select(effect)
        try await idle()
        let address = try XCTUnwrap(doc.effectAddress)
        // The fixture starts at UInt32.max. Its neighbour must remain distinct.
        let exactSeed = UInt32.max - 1
        let original = doc.state.workingModel
        let revision = doc.state.workingRevision
        let commands = WSSEditorCommands(document: doc, window: window)
        let revert = try XCTUnwrap(
            window.toolbar?.items.first { $0.itemIdentifier.rawValue == "wss.revert" })
        try await toggleInspector()
        let editor = try typeParameter(EditorText.rippleSeed.text, String(exactSeed))
        XCTAssertTrue(commands.canPerform(.revert))
        XCTAssertTrue(controller.validateToolbarItem(revert))
        let header = try inspectorHeader()
        let frame = try XCTUnwrap(header.value(forKey: "accessibilityFrame") as? NSRect)
        let point = window.convertPoint(fromScreen: NSPoint(x: frame.midX, y: frame.midY))
        NSApp.postEvent(try mouse(.leftMouseUp, point), atStart: false)
        window.sendEvent(try mouse(.leftMouseDown, point))
        while let up = NSApp.nextEvent(
            matching: .leftMouseUp, until: Date(), inMode: .default, dequeue: true)
        {
            window.sendEvent(up)
        }
        XCTAssertFalse(window.firstResponder === editor)
        XCTAssertFalse(doc.hasInputDraft?() == true)
        XCTAssertEqual(doc.state.workingRevision, revision + 1)
        XCTAssertEqual(
            WSSEditorParameter.rippleSeed(in: doc.state.workingModel, at: address), exactSeed)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        XCTAssertTrue(String(decoding: try disk, as: UTF8.self).contains(String(exactSeed)))
        XCTAssertFalse(commands.canPerform(.revert))
        XCTAssertFalse(controller.validateToolbarItem(revert))
        try await idle()
        XCTAssertEqual((try inspectorHeader()).value(forKey: "accessibilityValue") as? NSNumber, 0)
        try await toggleInspector()
        let unchanged = doc.state.workingRevision
        _ = try typeParameter(EditorText.rippleSeed.text, String(exactSeed))
        try await toggleInspector()
        XCTAssertEqual(doc.state.workingRevision, unchanged)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, original)
        XCTAssertFalse(doc.undoManager.canUndo)
        doc.undoManager.redo()
        XCTAssertEqual(
            WSSEditorParameter.rippleSeed(in: doc.state.workingModel, at: address), exactSeed)
    }

    func testNumericTabEscapeAndFocusChangeInExpandedGroup() async throws {
        enableEnhancedUserInterface()
        doc.select(effect)
        try await idle()
        try await toggleInspector()
        let address = try XCTUnwrap(doc.effectAddress)
        let start = doc.state.workingRevision
        let editor = try typeParameter(EditorText.rippleSeed.text, "4294967296")
        try await toggleInspector()
        XCTAssertTrue(window.firstResponder === editor)
        XCTAssertEqual(editor.string, "4294967296")
        XCTAssertTrue(doc.hasRejectedDraft?() == true)
        editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertEqual(doc.state.workingRevision, start)
        XCTAssertFalse(doc.hasInputDraft?() == true)
        let invalid = try typeParameter(EditorText.rippleDirection.text, "361")
        try await toggleInspector()
        XCTAssertTrue(window.firstResponder === invalid)
        XCTAssertEqual(invalid.string, "361")
        XCTAssertFalse(try hint(of: XCTUnwrap(invalid.delegate as? NSTextField)).isHidden)
        XCTAssertEqual(doc.state.workingRevision, start)
        // Correct the rejected draft in place, without asking it to resign first.
        invalid.insertText(
            "32", replacementRange: NSRange(location: 0, length: invalid.string.utf16.count))
        invalid.doCommand(by: #selector(NSResponder.insertTab(_:)))
        try await idle()
        XCTAssertEqual(
            WSSEditorParameter.rippleDirection.value(in: doc.state.workingModel, at: address), 32)
        _ = try typeParameter(EditorText.rippleSeed.text, "0")
        _ = try typeParameter(EditorText.rippleDirection.text, "32")
        XCTAssertEqual(WSSEditorParameter.rippleSeed(in: doc.state.workingModel, at: address), 0)
        XCTAssertEqual(doc.state.workingRevision, start + 2)
        try await toggleInspector()
        XCTAssertFalse(doc.hasInputDraft?() == true)
    }

    func testCollapsingTheAdvancedSectionNeverDropsARejectedValue() async throws {
        enableEnhancedUserInterface()
        doc.select(effect)
        try await settle()
        func toggle() async throws {
            let triangle = try XCTUnwrap(accessibility(.disclosureTriangle))
            _ = triangle.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
            for _ in 0..<5 {
                try await settle()
                try await Task.sleep(for: .milliseconds(40))
            }
        }
        func seed() -> NSTextField? {
            parameterInputs.first {
                $0.accessibilityLabel() == EditorText.rippleSeed.text && $0.window != nil
                    && !$0.isHiddenOrHasHiddenAncestor
            }
        }
        let original = try disk
        let closed = parameterInputs.count
        try await toggle()
        let advanced = Array(parameterInputs.dropFirst(0))
        XCTAssertGreaterThan(advanced.count, closed)
        // The seed and every other numeric field inside the section.
        let labels = advanced.compactMap { $0.accessibilityLabel() }
        XCTAssertTrue(labels.contains(EditorText.rippleSeed.text))
        for confirmed in [true, false] {
            let input = try XCTUnwrap(seed())
            XCTAssertTrue(window.makeFirstResponder(input))
            let editor = try XCTUnwrap(input.currentEditor() as? NSTextView)
            editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
            editor.insertText("99999999999", replacementRange: editor.selectedRange())
            if confirmed { confirm(editor) }
            let coordinator = try XCTUnwrap(input.delegate as? WSSParameterTextField.Coordinator)
            let model = doc.state.workingModel
            try await toggle()
            XCTAssertNotNil(seed(), "The section must stay open")
            XCTAssertTrue(window.firstResponder === editor)
            XCTAssertEqual(input.stringValue, "99999999999")
            XCTAssertFalse(try hint(of: input).isHidden)
            XCTAssertEqual(coordinator.refusedEndEditing, 0)
            XCTAssertEqual(doc.state.workingModel, model)
            let saving = Task { await doc.save() }
            try await press(ProductText.ok.text)
            let saved = await saving.value
            XCTAssertFalse(saved)
            XCTAssertEqual(try disk, original)
            editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            try await settle()
        }
        // A valid unconfirmed value is committed and the section closes.
        let input = try XCTUnwrap(seed())
        XCTAssertTrue(window.makeFirstResponder(input))
        let editor = try XCTUnwrap(input.currentEditor() as? NSTextView)
        editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
        editor.insertText("7", replacementRange: editor.selectedRange())
        try await toggle()
        let address = try XCTUnwrap(doc.effectAddress)
        XCTAssertEqual(WSSEditorParameter.rippleSeed(in: doc.state.workingModel, at: address), 7)
        XCTAssertFalse(window.firstResponder === editor)
    }

    func testImageAndMaskActionsAreRefusedBeforeAnyFilePanel() async throws {
        var panels = 0
        let first = doc.identity.layers[0].id
        let (input, editor) = try await edit("999999999")
        doc.chooseImageFile = {
            panels += 1
            return nil
        }
        doc.chooseMaskFile = {
            panels += 1
            return nil
        }
        let model = doc.state.workingModel
        let actions: [() async -> Void] = [
            { await self.doc.chooseImage() },
            { await self.doc.chooseImage(replacing: first) },
            { await self.doc.performMaskAction(.replace) },
            { await self.doc.performMaskAction(.create) },
            { await self.doc.performMaskAction(.remove) },
        ]
        for action in actions {
            let running = Task { await action() }
            let notice = try await sheet()
            XCTAssertNil(button(ProductText.cancel.text, in: notice.contentView!))
            XCTAssertFalse(doc.importingImage)
            try await press(ProductText.ok.text)
            await running.value
            XCTAssertNil(window.attachedSheet, "No follow-up message")
            XCTAssertEqual(panels, 0)
            XCTAssertEqual(doc.state.workingModel, model)
            try assertInvalidDraftKept(input, editor)
        }
        editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
        editor.insertText("41", replacementRange: editor.selectedRange())
        await doc.chooseImage()
        XCTAssertEqual(panels, 1)
        XCTAssertEqual(centerX, 41)
    }

    /// The list and the canvas would take the focus before any validation could run.
    func testMouseDownOnListAndCanvasIsCheckedBeforeAppKitMovesTheFocus() async throws {
        let (input, editor) = try await edit("999999999")
        let points = [
            outline.convert(
                NSPoint(x: outline.rect(ofRow: 1).midX, y: outline.rect(ofRow: 1).midY), to: nil),
            canvas.convert(NSPoint(x: canvas.bounds.midX, y: canvas.bounds.midY), to: nil),
        ]
        for point in points {
            // Unconfirmed: only the check on mouse down can reveal the hint.
            editor.insertText("9", replacementRange: editor.selectedRange())
            (input.delegate as? WSSParameterTextField.Coordinator)?.controlTextDidChange(
                Notification(name: NSControl.textDidChangeNotification, object: input))
            XCTAssertTrue(try hint(of: input).isHidden)
            window.sendEvent(try mouse(.leftMouseDown, point))
            XCTAssertFalse(try hint(of: input).isHidden)
            XCTAssertTrue(window.firstResponder === editor)
        }
    }

    /// SwiftUI draws these pickers itself: open them through accessibility and choose
    /// from the real menu once it tracks. With `titles` nothing is chosen from another menu.
    private func choose(_ popup: NSObject, item: Int, of titles: [String]? = nil) async throws {
        var chosen = false
        var opened: [String]?
        let observer = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
        ) { note in
            guard let tracked = note.object as? NSMenu else { return }
            nonisolated(unsafe) let menu = tracked
            chosen = true
            RunLoop.main.perform(inModes: [.eventTracking, .common]) {
                MainActor.assumeIsolated {
                    opened = menu.items.map(\.title)
                    if titles == nil || titles == opened { menu.performActionForItem(at: item) }
                    menu.cancelTrackingWithoutAnimation()
                }
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        _ = popup.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
        for _ in 0..<5 {
            try await settle()
            try await Task.sleep(for: .milliseconds(40))
        }
        XCTAssertTrue(chosen, "The picker menu did not open")
        if let titles { XCTAssertEqual(opened, titles, "Another menu opened") }
    }
    private var popups: [NSObject] {
        func find(_ any: Any, _ depth: Int) -> [NSObject] {
            guard depth < 40, let object = any as? NSObject else { return [] }
            if object.responds(to: #selector(NSAccessibilityProtocol.accessibilityRole)),
                object.value(forKey: "accessibilityRole") as? String
                    == NSAccessibility.Role.popUpButton.rawValue
            {
                return [object]
            }
            guard object.responds(to: #selector(NSAccessibilityProtocol.accessibilityChildren)),
                let children = object.value(forKey: "accessibilityChildren") as? [Any]
            else { return [] }
            return children.flatMap { find($0, depth + 1) }
        }
        return find(window.contentView!, 0)
    }
    private var popupValues: [String] {
        popups.map { $0.value(forKey: "accessibilityValue") as? String ?? "?" }
    }

    /// The menus of the Slime inspector that remove numeric fields. The other menus of the
    /// window differ between macOS versions, so each is found by its own choices.
    private enum SlimeMenu {
        case mode, timing, spawnRegion

        var choices: [String] {
            let values: [String] =
                switch self {
                case .mode: WSSSlimeConfiguration.Mode.allCases.map(\.rawValue)
                case .timing: WSSSlimeConfiguration.Timing.allCases.map(\.rawValue)
                case .spawnRegion: WSSSlimeConfiguration.SpawnRegion.allCases.map(\.rawValue)
                }
            return values.map { WSSSlimeText.text($0) }
        }
    }
    private func slimeMenu(_ menu: SlimeMenu) throws -> NSObject {
        let found = popups.filter {
            menu.choices.contains($0.value(forKey: "accessibilityValue") as? String ?? "")
        }
        return try XCTUnwrap(
            found.count == 1 ? found[0] : nil, "\(found.count) menus for \(menu) in \(popupValues)")
    }
    private func choose(_ value: String, in menu: SlimeMenu) async throws {
        let title = WSSSlimeText.text(value)
        let item = try XCTUnwrap(menu.choices.firstIndex(of: title), title)
        try await choose(slimeMenu(menu), item: item, of: menu.choices)
    }

    /// The target puddle menu of the Slime inspector. These tests add no puddle, so it
    /// is disabled and cannot be opened like the other menus.
    private func isTargetPuddleMenu(_ object: NSObject) -> Bool {
        object.responds(to: #selector(NSAccessibilityProtocol.accessibilityIdentifier))
            && object.value(forKey: "accessibilityIdentifier") as? String
                == "wss.slime.targetPuddle"
    }
    private func assertDisabledTargetPuddleMenu(_ object: NSObject, _ context: String) {
        XCTAssertTrue(doc.puddleTargetOptions.isEmpty, context)
        XCTAssertEqual(object.value(forKey: "accessibilityEnabled") as? Bool, false, context)
        XCTAssertEqual(
            object.value(forKey: "accessibilityValue") as? String,
            WSSSlimeText.text("targetNone"), context)
    }

    /// These pickers remove numeric fields, which would drop a rejected draft.
    func testPickersThatRemoveFieldsAreRefusedAndKeepShowingTheModel() async throws {
        enableEnhancedUserInterface()
        try doc.addSlime()
        let id = try XCTUnwrap(doc.selection?.layer)
        try doc.changeSlime(id, name: "setup") {
            $0.configuration.timing = .fixedInterval
            $0.configuration.spawnRegion = .rectangle
        }
        for _ in 0..<5 {
            try await settle()
            try await Task.sleep(for: .milliseconds(40))
        }
        for title in ["dropInterval", "regionWidth"].map({ WSSSlimeText.text($0) }) {
            let input = try XCTUnwrap(field(title, in: window.contentView!), title)
            XCTAssertTrue(window.makeFirstResponder(input))
            let editor = try XCTUnwrap(input.currentEditor() as? NSTextView)
            editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
            editor.insertText("999999999", replacementRange: editor.selectedRange())
            confirm(editor)
            try await settle()
            let model = doc.state.workingModel
            let shown = popupValues
            let targets = popups.filter(isTargetPuddleMenu)
            XCTAssertEqual(targets.count, 1, title)
            assertDisabledTargetPuddleMenu(try XCTUnwrap(targets.first, title), title)
            // Each menu is asked for a choice that it does not show.
            for (menu, current, other) in [
                (SlimeMenu.mode, "hangingThread", "directDrop"),
                (.timing, "fixedInterval", "automaticCycle"),
                (.spawnRegion, "rectangle", "point"),
            ] {
                XCTAssertEqual(
                    try slimeMenu(menu).value(forKey: "accessibilityValue") as? String,
                    WSSSlimeText.text(current), "\(title) \(menu)")
                try await choose(other, in: menu)
                XCTAssertEqual(doc.state.workingModel, model, "\(title) \(menu)")
                XCTAssertEqual(popupValues, shown, "\(title) \(menu)")
                XCTAssertNotNil(input.window, title)
                XCTAssertTrue(window.firstResponder === editor, title)
                XCTAssertEqual(input.stringValue, "999999999", title)
                XCTAssertEqual(
                    (input.delegate as? WSSParameterTextField.Coordinator)?.refusedEndEditing, 0)
            }
            editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            try await settle()
        }
        // With valid input the same picker works.
        _ = window.makeFirstResponder(nil)
        let shown = popupValues
        try await choose("automaticCycle", in: .timing)
        XCTAssertEqual(doc.slimeLayer(id)?.configuration.timing, .automaticCycle)
        XCTAssertNotEqual(popupValues, shown)
    }

    private struct Control {
        let object: NSObject
        let role: String
        let label: String
        var value: String
    }
    private func controls() -> [Control] {
        func text(_ object: NSObject, _ key: String) -> String {
            object.responds(to: Selector((key)))
                ? object.value(forKey: key) as? String ?? "" : ""
        }
        func find(_ any: Any, _ depth: Int) -> [Control] {
            guard depth < 40, let object = any as? NSObject else { return [] }
            let role = text(object, "accessibilityRole")
            if ["AXSlider", "AXCheckBox", "AXPopUpButton", "AXRadioButton", "AXButton"].contains(
                role)
            {
                let value =
                    object.responds(to: #selector(NSAccessibilityProtocol.accessibilityValue))
                    ? String(describing: object.value(forKey: "accessibilityValue") ?? "") : ""
                let label = [
                    text(object, "accessibilityLabel"), text(object, "accessibilityTitle"),
                ]
                .joined()
                return [Control(object: object, role: role, label: label, value: value)]
            }
            guard object.responds(to: #selector(NSAccessibilityProtocol.accessibilityChildren)),
                let children = object.value(forKey: "accessibilityChildren") as? [Any]
            else { return [] }
            return children.flatMap { find($0, depth + 1) }
        }
        // Scroll bars are display state, not document controls.
        return find(window.contentView!, 0).filter {
            !String(describing: type(of: $0.object)).contains("Scroller")
        }
    }
    private func segment(_ title: String) throws -> Control {
        let options = controls().filter { $0.role == "AXRadioButton" }
        return try XCTUnwrap(
            options.first { $0.label == title }, "\(title) in \(options.map(\.label))")
    }

    private func chooseSegment(_ title: String) async throws {
        let option = try segment(title)
        _ = option.object.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
        try await idle()
        XCTAssertEqual(doc.canvasModel, WSSStaticComposition.model(doc.state.workingModel))
    }

    private func exercisePathSegments(_ layer: WSSLayerID, canClose: Bool) async throws {
        let initial = try XCTUnwrap(doc.pathLayer(layer)?.path)
        if canClose {
            for closed in [true, false] {
                let revision = doc.state.workingRevision
                try await chooseSegment(WSSMusicNotesText.text(closed ? "closed" : "open"))
                XCTAssertEqual(doc.pathLayer(layer)?.path?.closed, closed)
                XCTAssertEqual(doc.state.workingRevision, revision + 1)
            }
        }
        for reverse in [true, false] {
            let revision = doc.state.workingRevision
            try await chooseSegment(WSSMusicNotesText.text(reverse ? "reverse" : "forward"))
            XCTAssertEqual(doc.pathLayer(layer)?.path?.direction, reverse ? .reverse : .forward)
            XCTAssertEqual(doc.state.workingRevision, revision + 1)
        }
        XCTAssertEqual(doc.pathLayer(layer)?.path, initial)
        XCTAssertTrue(doc.previewIsCurrent)
    }

    func testMusicModePickerDraftsAndUndo() async throws {
        enableEnhancedUserInterface()
        try doc.addMusicNotes(seed: 42)
        try await idle()
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        let path = WSSMusicNotesText.text("path")
        let linear = WSSMusicNotesText.text("linear")
        XCTAssertNil(doc.musicNotesLayer(id)?.path)
        for enabled in [true, false, true, false] {
            let revision = doc.state.workingRevision
            try await chooseSegment(enabled ? path : linear)
            XCTAssertEqual(doc.state.workingRevision, revision + 1)
            var expected = WSSMusicNotesPath.editorDefault
            expected.enabled = enabled
            XCTAssertEqual(doc.musicNotesLayer(id)?.path, expected)
        }
        let revision = doc.state.workingRevision
        _ = try typeParameter(WSSSeedText.title, "31")
        try await chooseSegment(path)
        XCTAssertEqual(doc.state.workingRevision, revision + 2)
        XCTAssertEqual(doc.musicNotesLayer(id)?.notes.seed, 31)
        XCTAssertEqual(doc.musicNotesLayer(id)?.path?.enabled, true)
        XCTAssertFalse(doc.hasInputDraft?() == true)
        doc.undoManager.undo()
        XCTAssertEqual(doc.musicNotesLayer(id)?.path?.enabled, false)
        XCTAssertEqual(doc.musicNotesLayer(id)?.notes.seed, 31)
        doc.undoManager.undo()
        XCTAssertEqual(doc.musicNotesLayer(id)?.notes.seed, 42)
        doc.undoManager.redo()
        doc.undoManager.redo()
        try await idle()
        let editor = try typeParameter(WSSSeedText.title, "99999999999")
        let before = doc.state.workingRevision
        try await chooseSegment(linear)
        XCTAssertEqual(doc.state.workingRevision, before)
        XCTAssertTrue(window.firstResponder === editor)
        XCTAssertEqual(editor.string, "99999999999")
        XCTAssertFalse(try hint(of: XCTUnwrap(editor.delegate as? NSTextField)).isHidden)
        XCTAssertEqual(try segment(path).value, "1")
        editor.insertText(
            "32", replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        try await chooseSegment(linear)
        XCTAssertEqual(doc.musicNotesLayer(id)?.notes.seed, 32)
        XCTAssertEqual(doc.musicNotesLayer(id)?.path?.enabled, false)
        XCTAssertEqual(doc.state.workingRevision, before + 2)
    }

    func testMusicModePickerRapidSequencePreservesEachUndo() async throws {
        enableEnhancedUserInterface()
        try doc.addMusicNotes(seed: 42)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        try await idle()
        let revision = doc.state.workingRevision
        for key in ["path", "linear", "path", "linear"] {
            let item = try segment(WSSMusicNotesText.text(key))
            _ = item.object.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
        }
        try await idle()
        XCTAssertEqual(doc.state.workingRevision, revision + 4)
        XCTAssertEqual(doc.musicNotesLayer(id)?.path?.enabled, false)
        for enabled in [true, false, true] {
            doc.undoManager.undo()
            XCTAssertEqual(doc.musicNotesLayer(id)?.path?.enabled, enabled)
        }
        doc.undoManager.undo()
        XCTAssertNil(doc.musicNotesLayer(id)?.path)
        for _ in 0..<4 { doc.undoManager.redo() }
        try await idle()
        XCTAssertEqual(doc.musicNotesLayer(id)?.path?.enabled, false)
        XCTAssertTrue(doc.previewIsCurrent)
        XCTAssertEqual(doc.canvasModel, WSSStaticComposition.model(doc.state.workingModel))
        XCTAssertEqual(try segment(WSSMusicNotesText.text("linear")).value, "1")
    }

    func testMusicModePickerDropsStaleActions() async throws {
        try doc.addMusicNotes(seed: 42)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        try await idle()
        func enqueue() {
            doc.pathPickerActions.request(.enabled(true), in: doc, layer: id) { action in
                XCTFail("Obsolete choice reached the document")
            }
        }
        enqueue()
        doc.select(effect)
        doc.select(.layer(id))
        try await idle()
        enqueue()
        try doc.changeMusicNotes(id, name: "seed") { $0.seed = 44 }
        try await idle()
        enqueue()
        doc.maintenanceInteractionLocked = true
        try await idle()
        doc.maintenanceInteractionLocked = false
        XCTAssertNil(doc.musicNotesLayer(id)?.path)
        XCTAssertEqual(doc.musicNotesLayer(id)?.notes.seed, 44)
        let replacement = WSSMaskManagementTests()
        try await replacement.setUp()
        let original = replacement.doc.state.workingModel
        enqueue()
        try controller.replaceDocument(replacement.doc, onClose: {})
        try await idle()
        XCTAssertTrue(doc.closed)
        XCTAssertNil(doc.musicNotesLayer(id)?.path)
        XCTAssertEqual(replacement.doc.state.workingModel, original)
        XCTAssertFalse(replacement.doc.undoManager.canUndo)
        replacement.doc.close()
        try await replacement.tearDown()
    }

    func testSharedPickerMusic() async throws {
        enableEnhancedUserInterface()
        try doc.addMusicNotes(seed: 42)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        try doc.setMusicNotesPathEnabled(true, layer: id)
        try doc.changeMusicNotesPlacement(id, name: "Perspective") {
            var perspective = WSSMusicNotesPerspective()
            perspective.enabled = true
            $0.perspective = perspective
        }
        try doc.setDepthTarget(doc.identity.layers[0].id, for: id)
        try doc.addDepthChange(at: 35, layer: id)
        doc.beginMusicNotesPathEditing(id)
        let model = doc.state.workingModel
        try await idle()
        try await exercisePathSegments(id, canClose: true)
        XCTAssertEqual(doc.musicNotesPathEditLayer, id)
        XCTAssertEqual(doc.state.workingModel, model)
        try await chooseSegment(WSSMusicNotesText.text("linear"))
        XCTAssertNil(doc.musicNotesPathEditLayer)
        try await chooseSegment(WSSMusicNotesText.text("path"))
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertTrue(doc.previewIsCurrent)
    }

    func testSharedPickerParticles() async throws {
        enableEnhancedUserInterface()
        try doc.addParticles(seed: 42)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        try doc.changeParticlesSource(id, to: .openPath)
        try doc.changeParticles(id, name: "Motion") { $0.motion.kind = .path }
        try await idle()
        try await exercisePathSegments(id, canClose: true)
    }

    func testSharedPickerSlime() async throws {
        enableEnhancedUserInterface()
        try doc.addSlime(seed: 42)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        try doc.changeSlimeMode(id, to: .surfaceFlow)
        try await idle()
        try await exercisePathSegments(id, canClose: false)
    }

    func testPuddlePickerControl() async throws {
        enableEnhancedUserInterface()
        try doc.addSlimePuddle(seed: 42)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        try await idle()
        for shape in [WSSSlimePuddleShapeMode.custom, .generated] {
            try await chooseSegment(WSSSlimePuddleText.text(shape.rawValue))
            XCTAssertEqual(doc.slimePuddleLayer(id)?.shape, shape)
        }
    }

    private func wells(_ view: NSView) -> [NSColorWell] {
        if let well = view as? NSColorWell { return [well] }
        return view.subviews.flatMap(wells)
    }
    private func idle() async throws {
        for _ in 0..<3 {
            try await settle()
            try await Task.sleep(for: .milliseconds(30))
        }
    }

    private var layerKinds: [(String, () throws -> Void)] {
        [
            ("image", { self.doc.select(.layer(self.doc.identity.layers[0].id)) }),
            ("ripple", { self.doc.select(self.effect) }),
            ("starfield", { try self.doc.addStarfield() }), ("fog", { try self.doc.addFog() }),
            ("slime", { try self.doc.addSlime() }), ("music", { try self.doc.addMusicNotes() }),
            ("rain", { try self.doc.addRain() }), ("storm", { try self.doc.addStorm() }),
            ("trail", { try self.doc.addTrail() }),
        ]
    }
    /// Playback, frame stepping, preview size, diagnostics and the snapping preferences
    /// never change the document.
    private func isDisplayOnly(_ label: String) -> Bool {
        [
            EditorText.playPreview.text, EditorText.pausePreview.text,
            EditorText.previousFrame.text,
            EditorText.nextFrame.text, EditorText.enlargePreview.text,
            EditorText.returnPreview.text,
            EditorText.snapping.text, EditorText.snappingBounds.text,
        ].contains { label.contains($0) } || label.contains("Performance")
            || label.contains("diagnos") || isBrushSetting(label)
    }
    /// Brush diameter and opacity configure the tool, not the document.
    private func isBrushSetting(_ label: String) -> Bool {
        [EditorText.maskDiameter.text, EditorText.maskOpacityAX.text].contains {
            label.contains($0)
        }
    }
    /// Exactly one accessibility action. Opposite actions must never follow each other
    /// directly: on macOS 26 the second one still starts from the old slider value,
    /// so their changes can cancel out.
    private func perform(_ action: String, on control: Control) async throws {
        if control.role == "AXPopUpButton" {
            try await choose(control.object, item: 1)
        } else {
            // The returned flag is not evidence: it can be false after a real change.
            _ = control.object.perform(Selector((action)))
        }
        try await idle()
    }
    private func actions(_ control: Control) -> [String] {
        control.role == "AXSlider"
            ? ["accessibilityPerformIncrement", "accessibilityPerformDecrement"]
            : ["accessibilityPerformPress"]
    }
    private func number(_ object: NSObject, _ key: String) -> Double? {
        object.responds(to: Selector((key)))
            ? (object.value(forKey: key) as? NSNumber)?.doubleValue : nil
    }
    private func isAtMaximum(_ object: NSObject) -> Bool {
        guard let value = number(object, "accessibilityValue"),
            let maximum = number(object, "accessibilityMaxValue")
        else { return false }
        return value >= maximum
    }
    private func describe(_ control: Control) -> String {
        func shown(_ key: String) -> String {
            number(control.object, key).map { String($0) } ?? "-"
        }
        return "\(control.role) '\(control.label)' class=\(type(of: control.object)) "
            + "value=\(shown("accessibilityValue")) min=\(shown("accessibilityMinValue")) "
            + "max=\(shown("accessibilityMaxValue"))"
    }
    private func dismissNotice(_ context: String) async throws {
        if let notice = window.attachedSheet {
            XCTAssertNil(button(ProductText.cancel.text, in: notice.contentView!), context)
            try await press(ProductText.ok.text)
        }
    }
    private func changeColor(_ well: NSColorWell) async throws {
        well.color = NSColor(srgbRed: 0.9, green: 0.1, blue: 0.2, alpha: 1)
        _ = well.sendAction(well.action, to: well.target)
        try await idle()
    }

    /// The actions of the sweep with valid input: only an action that can change the
    /// document proves something when it is refused. Every change is undone again.
    private func verifyActionsTakeEffect(
        _ name: String, effective: inout [String: Int]
    ) async throws {
        _ = window.makeFirstResponder(nil)
        try await idle()
        XCTAssertNotEqual(doc.hasRejectedDraft?(), true, name)
        let selection = doc.selection
        func restore(_ model: WSSSceneDocumentV1, _ context: String) async throws {
            doc.undoManager.undo()
            try await idle()
            if doc.selection != selection, let selection {
                doc.select(selection)
                try await idle()
            }
            XCTAssertEqual(doc.state.workingModel, model, "undo after \(context)")
        }
        let count = controls().count
        for index in 0..<count {
            let current = controls()
            guard index < current.count, !isDisplayOnly(current[index].label) else { continue }
            for action in actions(current[index]) {
                let control = try XCTUnwrap(
                    controls().indices.contains(index) ? controls()[index] : nil, name)
                let context = "\(name): \(action) on \(describe(control))"
                if isTargetPuddleMenu(control.object) {
                    assertDisabledTargetPuddleMenu(control.object, context)
                    continue
                }
                let atBound =
                    action == "accessibilityPerformIncrement" && isAtMaximum(control.object)
                let model = doc.state.workingModel
                try await perform(action, on: control)
                try await dismissNotice(context)
                let changed = doc.state.workingModel != model
                // Every switch and slider direction must work; buttons, menus and
                // radio buttons can be without effect in the current state.
                if control.role == "AXCheckBox" || control.role == "AXSlider" && !atBound {
                    XCTAssertTrue(changed, "No effect with valid input, \(context)")
                }
                if changed {
                    effective[control.role == "AXSlider" ? action : control.role, default: 0] += 1
                    try await restore(model, context)
                }
            }
        }
        for index in wells(window.contentView!).indices {
            let model = doc.state.workingModel
            try await changeColor(wells(window.contentView!)[index])
            XCTAssertNotEqual(doc.state.workingModel, model, "\(name): color well \(index)")
            if doc.state.workingModel != model {
                effective["wells", default: 0] += 1
                try await restore(model, "\(name): color well \(index)")
            }
        }
    }

    func testSnappingSwitchWorksWithoutTouchingARejectedDraft() async throws {
        enableEnhancedUserInterface()
        _ = window.makeFirstResponder(nil)
        doc.select(.layer(doc.identity.layers[0].id))
        try await idle()
        let input = try XCTUnwrap(parameterInputs.filter(\.isEnabled).last)
        XCTAssertTrue(window.makeFirstResponder(input))
        let editor = try XCTUnwrap(input.currentEditor() as? NSTextView)
        editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
        editor.insertText("999999999999", replacementRange: editor.selectedRange())
        confirm(editor)
        try await idle()
        let model = doc.state.workingModel
        XCTAssertTrue(doc.snapping.enabled)
        let magnet = try XCTUnwrap(
            controls().first { $0.label == EditorText.snapping.text })
        _ = magnet.object.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
        try await idle()
        XCTAssertFalse(doc.snapping.enabled)
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertTrue(window.firstResponder === editor)
        XCTAssertEqual(input.stringValue, "999999999999")
        XCTAssertNil(window.attachedSheet)
    }

    /// Sweeps every slider, switch, menu, button and color well of every inspector.
    func testNoControlChangesTheDocumentWhileADraftIsRejected() async throws {
        enableEnhancedUserInterface()
        var operated: [String: Int] = [:]
        var effective: [String: Int] = [:]
        var disabledTargetMenus = 0
        for (name, add) in layerKinds {
            doc.chooseImageFile = {
                XCTFail("File panel while a draft is rejected")
                return nil
            }
            doc.chooseMaskFile = doc.chooseImageFile
            _ = window.makeFirstResponder(nil)
            try add()
            try await idle()
            let input = try XCTUnwrap(parameterInputs.filter(\.isEnabled).last, name)
            XCTAssertTrue(window.makeFirstResponder(input), name)
            let editor = try XCTUnwrap(input.currentEditor() as? NSTextView, name)
            editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
            editor.insertText("999999999999", replacementRange: editor.selectedRange())
            confirm(editor)
            try await idle()
            let coordinator = try XCTUnwrap(
                input.delegate as? WSSParameterTextField.Coordinator, name)
            let model = doc.state.workingModel
            let identity = doc.identity
            let selection = doc.selection
            let undo = doc.undoManager.canUndo
            let values = controls().filter { !isDisplayOnly($0.label) }.map(\.value)
            let maskBrush = doc.maskCanvas.brushEnabled
            let directionBrush = doc.directionCanvas.brushEnabled
            func verify(_ what: String) throws {
                let context = "\(name): \(what)"
                XCTAssertEqual(doc.state.workingModel, model, context)
                XCTAssertEqual(doc.identity, identity, context)
                XCTAssertEqual(doc.selection, selection, context)
                XCTAssertEqual(doc.undoManager.canUndo, undo, context)
                XCTAssertEqual(doc.directionCanvas.brushEnabled, directionBrush, context)
                XCTAssertEqual(doc.maskCanvas.brushEnabled, maskBrush, context)
                XCTAssertNil(doc.canvasTransform, context)
                XCTAssertTrue(window.firstResponder === editor, context)
                XCTAssertEqual(input.stringValue, "999999999999", context)
                XCTAssertFalse(try hint(of: input).isHidden, context)
                XCTAssertEqual(coordinator.refusedEndEditing, 0, context)
                XCTAssertEqual(
                    controls().filter { !isDisplayOnly($0.label) }.map(\.value), values, context)
            }
            let count = controls().count
            for index in 0..<count {
                let current = controls()
                guard index < current.count, !isDisplayOnly(current[index].label) else { continue }
                // Checked after every single action, so no two can cancel out.
                for action in actions(current[index]) {
                    let control = try XCTUnwrap(
                        controls().indices.contains(index) ? controls()[index] : nil, name)
                    let context = "\(action) on \(control.role) \(control.label)"
                    if isTargetPuddleMenu(control.object) {
                        assertDisabledTargetPuddleMenu(control.object, context)
                        disabledTargetMenus += 1
                    } else {
                        try await perform(action, on: control)
                        try await dismissNotice(context)
                    }
                    try verify(context)
                }
                if !isTargetPuddleMenu(current[index].object) {
                    operated[current[index].role, default: 0] += 1
                }
            }
            for (index, well) in wells(window.contentView!).enumerated() {
                try await changeColor(well)
                operated["wells", default: 0] += 1
                try verify("color well \(index)")
            }
            doc.maskCanvas.setBrush(true)
            doc.directionCanvas.setEnabled(true)
            try await idle()
            XCTAssertEqual(doc.maskCanvas.brushEnabled, maskBrush, name)
            try verify("brush activation")
            let saving = Task { await doc.save() }
            try await press(ProductText.ok.text)
            let saved = await saving.value
            XCTAssertFalse(saved, name)
            editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            try await idle()
            doc.chooseImageFile = { nil }
            doc.chooseMaskFile = doc.chooseImageFile
            try await verifyActionsTakeEffect(name, effective: &effective)
        }
        // Only the Slime inspector has this menu.
        XCTAssertEqual(disabledTargetMenus, 1)
        for role in [
            "AXSlider", "AXCheckBox", "AXPopUpButton", "AXRadioButton", "AXButton", "wells",
        ] {
            XCTAssertGreaterThan(operated[role] ?? 0, 0, role)
        }
        for role in [
            "accessibilityPerformIncrement", "accessibilityPerformDecrement", "AXCheckBox",
            "AXPopUpButton", "AXRadioButton", "AXButton", "wells",
        ] {
            XCTAssertGreaterThan(effective[role] ?? 0, 0, role)
        }
    }

    /// The same controls work again once the value is corrected.
    func testControlsWorkAfterTheDraftIsCorrected() async throws {
        enableEnhancedUserInterface()
        for (name, add) in layerKinds where name != "image" {
            _ = window.makeFirstResponder(nil)
            try add()
            try await idle()
            let input = try XCTUnwrap(parameterInputs.filter(\.isEnabled).last, name)
            XCTAssertTrue(window.makeFirstResponder(input), name)
            let editor = try XCTUnwrap(input.currentEditor() as? NSTextView, name)
            let valid = input.stringValue
            editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
            editor.insertText("999999999999", replacementRange: editor.selectedRange())
            confirm(editor)
            editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
            editor.insertText(valid, replacementRange: editor.selectedRange())
            confirm(editor)
            try await idle()
            XCTAssertEqual(input.stringValue, valid, name)
            XCTAssertTrue(try hint(of: input).isHidden, name)
            XCTAssertNotEqual(doc.hasRejectedDraft?(), true, name)
            let model = doc.state.workingModel
            let slider = controls().first {
                $0.role == "AXSlider" && !$0.label.contains("Pinsel")
                    && !$0.label.contains("rush")
            }
            let used: String
            if name == "slime" {
                used = "spawn region menu"
                try await choose("rectangle", in: .spawnRegion)
            } else if let slider {
                let action =
                    isAtMaximum(slider.object)
                    ? "accessibilityPerformDecrement" : "accessibilityPerformIncrement"
                used = "\(action) on \(describe(slider))"
                try await perform(action, on: slider)
            } else {
                let box = try XCTUnwrap(controls().last { $0.role == "AXCheckBox" }, name)
                used = "press on \(describe(box))"
                try await perform("accessibilityPerformPress", on: box)
            }
            for _ in 0..<20 where doc.state.workingModel == model { try await idle() }
            let after = controls().first { $0.object === slider?.object }
            XCTAssertNotEqual(
                doc.state.workingModel, model,
                "\(name): no document change after \(used); now \(after.map(describe) ?? "-")")
        }
    }

    private func axButton(_ label: String) -> NSObject? {
        controls().first { $0.role == "AXButton" && $0.label.contains(label) }?.object
    }
    private func enableAccessibility() async throws {
        enableEnhancedUserInterface()
        try await idle()
    }
    private func pressTrash() async throws {
        let trash = try XCTUnwrap(axButton(doc.deleteSelectionTitle), "trash button")
        _ = trash.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
        try await idle()
    }
    private func imageCenterX(_ index: Int) -> Float {
        guard case .image(let image) = doc.state.workingModel.layers[index].content else {
            return .nan
        }
        return WSSImageProperty.centerX.value(image)
    }

    func testTrashCommitsAnUnconfirmedValueAndDeletesWithOrdinaryUndo() async throws {
        try await enableAccessibility()
        // Twice: the restored layer and its field must work again the same way.
        for value: Float in [40, 41] {
            let original = doc.state.workingModel
            let ids = doc.identity
            let (input, editor) = try await edit(String(Int(value)))
            let coordinator = try XCTUnwrap(input.delegate as? WSSParameterTextField.Coordinator)
            try await idle()
            XCTAssertTrue(window.firstResponder === editor)
            XCTAssertNotEqual(imageCenterX(0), value)  // Still a draft.
            try await pressTrash()
            XCTAssertEqual(doc.state.workingModel.layers.count, original.layers.count - 1)
            XCTAssertEqual(coordinator.refusedEndEditing, 0)
            XCTAssertNil(window.attachedSheet)
            // Two ordinary steps: the deletion, then the committed value.
            doc.undoManager.undo()
            XCTAssertEqual(doc.identity, ids)
            XCTAssertEqual(imageCenterX(0), value)
            doc.undoManager.undo()
            XCTAssertEqual(doc.state.workingModel, original)
            doc.undoManager.redo()
            XCTAssertEqual(imageCenterX(0), value)
            doc.undoManager.redo()
            XCTAssertEqual(doc.state.workingModel.layers.count, original.layers.count - 1)
            doc.undoManager.undo()
            doc.undoManager.undo()
            XCTAssertEqual(doc.state.workingModel, original)
        }
    }

    /// Chooses the first entry of the layer row's real context menu.
    private func duplicateFromContextMenu(row: Int) async throws {
        var chosen = false
        let observer = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
        ) { note in
            guard let tracked = note.object as? NSMenu else { return }
            nonisolated(unsafe) let menu = tracked
            chosen = true
            RunLoop.main.perform(inModes: [.eventTracking, .common]) {
                MainActor.assumeIsolated {
                    if menu.numberOfItems > 0 { menu.performActionForItem(at: 0) }
                    menu.cancelTrackingWithoutAnimation()
                }
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        let rect = outline.rect(ofRow: row)
        let point = outline.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
        window.sendEvent(try mouse(.rightMouseDown, point))
        for _ in 0..<20 {
            try await idle()
            if chosen { break }
        }
        XCTAssertTrue(chosen, "The context menu did not open")
    }

    func testContextMenuDuplicateCopiesTheJustTypedValue() async throws {
        try await enableAccessibility()
        let original = doc.state.workingModel
        let (input, _) = try await edit("42")
        let coordinator = try XCTUnwrap(input.delegate as? WSSParameterTextField.Coordinator)
        try await idle()
        try await duplicateFromContextMenu(row: outline.selectedRow)
        for _ in 0..<100 where doc.state.workingModel.layers.count == original.layers.count {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(doc.state.workingModel.layers.count, original.layers.count + 1)
        XCTAssertEqual(imageCenterX(0), 42)
        XCTAssertEqual(imageCenterX(1), 42)
        XCTAssertEqual(coordinator.refusedEndEditing, 0)
        let duplicated = doc.state.workingModel
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel.layers.count, original.layers.count)
        XCTAssertEqual(imageCenterX(0), 42)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, original)
        doc.undoManager.redo()
        doc.undoManager.redo()
        XCTAssertEqual(doc.state.workingModel, duplicated)
    }

    func testTrashDeletesTheSelectedEffectWhileItsSeedFieldIsActive() async throws {
        try await enableAccessibility()
        doc.select(effect)
        try await idle()
        let triangle = try XCTUnwrap(accessibility(.disclosureTriangle))
        _ = triangle.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
        try await idle()
        let input = try XCTUnwrap(
            parameterInputs.first { $0.accessibilityLabel() == EditorText.rippleSeed.text })
        XCTAssertTrue(window.makeFirstResponder(input))
        let editor = try XCTUnwrap(input.currentEditor() as? NSTextView)
        editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
        editor.insertText("11", replacementRange: editor.selectedRange())
        try await idle()
        let effects = doc.identity.layers[0].effects.count
        let address = try XCTUnwrap(doc.effectAddress)
        try await pressTrash()
        XCTAssertEqual(doc.identity.layers[0].effects.count, effects - 1)
        doc.undoManager.undo()
        XCTAssertEqual(WSSEditorParameter.rippleSeed(in: doc.state.workingModel, at: address), 11)
    }

    func testInvalidValueStillRefusesMouseDeleteAndDuplicate() async throws {
        try await enableAccessibility()
        let (input, editor) = try await edit("999999999")
        let coordinator = try XCTUnwrap(input.delegate as? WSSParameterTextField.Coordinator)
        try await idle()
        let model = doc.state.workingModel
        let ids = doc.identity
        let selection = doc.selection
        try await pressTrash()
        doc.structureCommands.performFromControl(.delete)
        doc.structureCommands.performFromControl(.duplicateLayer(nil))
        try await idle()
        XCTAssertNil(window.attachedSheet)
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertEqual(doc.identity, ids)
        XCTAssertEqual(doc.selection, selection)
        XCTAssertFalse(doc.undoManager.canUndo)
        XCTAssertEqual(coordinator.refusedEndEditing, 0)
        try assertInvalidDraftKept(input, editor)
    }

    func testKeyboardCommandsStayTextEditingWhileAFieldIsActive() async throws {
        let (_, editor) = try await edit("43")
        try await idle()
        let model = doc.state.workingModel
        let commands = WSSEditorCommands(document: doc, window: window)
        XCTAssertFalse(commands.canPerform(.delete))
        XCTAssertFalse(commands.canPerform(.duplicateLayer(nil)))
        XCTAssertTrue(commands.canPerformFromControl(.delete))
        let commandD = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "d",
                charactersIgnoringModifiers: "d", isARepeat: false, keyCode: 2))
        XCTAssertFalse(window.performKeyEquivalent(with: commandD))
        editor.deleteBackward(nil)
        (window as? WSSEditorNativeWindow)?.delete(nil)
        try await idle()
        XCTAssertEqual(editor.string, "4")
        XCTAssertTrue(window.firstResponder === editor)
        XCTAssertEqual(doc.state.workingModel, model)
    }
}
