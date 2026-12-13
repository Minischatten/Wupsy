import AppKit
import XCTest

@testable import Wupsy

// Option and the arrow keys, sent as native key events through the editor window.
// Hardware arrow keys also carry the numericPad and function flags.
@MainActor final class WSSEditorKeyboardMoveTests: XCTestCase {
    private var fixture: WSSMaskManagementTests!
    private var controller: WSSEditorWindowController!
    private var suite: String!
    private var defaults: UserDefaults!
    private var doc: WSSEditorDocument { fixture.doc }
    private var window: NSWindow { controller.window! }
    private nonisolated static let arrows: NSEvent.ModifierFlags = [.numericPad, .function]

    override func setUp() async throws {
        _ = NSApplication.shared
        fixture = WSSMaskManagementTests()
        try await fixture.setUp()
        try doc.addRain()
        try doc.addTrail()
        suite = "Wupsy-KeyboardMove-" + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)!
        controller = WSSEditorWindowController(
            document: doc, onClose: {},
            sizePreferences: .init(defaults: defaults), appearance: .init(defaults: defaults))
        controller.showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        doc.undoManager.removeAllActions()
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
        try await Task.sleep(for: .milliseconds(80))
        window.contentView?.layoutSubtreeIfNeeded()
    }
    private func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let result = view as? T { return result }
        return view.subviews.lazy.compactMap { self.find(type, in: $0) }.first
    }
    private var list: NSOutlineView { find(NSOutlineView.self, in: window.contentView!)! }
    private var listed: [WSSEditorSelection] { doc.displayedStructureRows.map(\.id) }
    private var listedLayers: [WSSLayerID] {
        doc.displayedStructureRows.filter { $0.depth == 0 }.map(\.id.layer)
    }

    private func focusList(selecting row: WSSEditorSelection) async throws {
        doc.select(row)
        try await settle()
        XCTAssertTrue(window.makeFirstResponder(list))
        try await settle()
        XCTAssertEqual(list.selectedRow, listed.firstIndex(of: row))
    }

    /// As the application delivers it: key equivalents first, then the window.
    private func press(
        up: Bool, option: Bool = true, repeated: Bool = false,
        extra: NSEvent.ModifierFlags = arrows, waitForLayout: Bool = true
    ) async throws {
        let key = String(
            Character(
                try XCTUnwrap(UnicodeScalar(up ? NSUpArrowFunctionKey : NSDownArrowFunctionKey))))
        let event = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero,
                modifierFlags: option ? extra.union(.option) : extra,
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: key,
                charactersIgnoringModifiers: key, isARepeat: repeated, keyCode: up ? 126 : 125))
        if !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
        if waitForLayout { try await settle() }
    }

    /// The row the native list highlights agrees with the document selection.
    private func assertSelected(
        _ row: WSSEditorSelection, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(doc.selection, row, file: file, line: line)
        XCTAssertEqual(list.selectedRow, listed.firstIndex(of: row), file: file, line: line)
    }

    func testOptionArrowsMoveTheSelectedMiddleLayerAndKeepItSelected() async throws {
        let original = listedLayers
        XCTAssertEqual(original.count, 4)
        let middle = original[1]
        try await focusList(selecting: .layer(middle))
        try await press(up: true)
        XCTAssertEqual(listedLayers, [middle, original[0], original[2], original[3]])
        assertSelected(.layer(middle))
        // The list keeps the keyboard focus for the next press.
        try await press(up: false)
        XCTAssertEqual(listedLayers, original)
        assertSelected(.layer(middle))
        try await press(up: false)
        XCTAssertEqual(listedLayers, [original[0], original[2], middle, original[3]])
        assertSelected(.layer(middle))

        doc.undoManager.undo()
        XCTAssertEqual(listedLayers, original)
        XCTAssertEqual(doc.selection, .layer(middle))
        doc.undoManager.redo()
        XCTAssertEqual(listedLayers, [original[0], original[2], middle, original[3]])
        XCTAssertEqual(doc.selection, .layer(middle))
    }

    func testEveryArrowFlagCombinationAndKeyRepeat() async throws {
        let original = listedLayers
        let layer = original[2]
        try await focusList(selecting: .layer(layer))
        for extra: NSEvent.ModifierFlags in [[], [.numericPad], Self.arrows, [.capsLock]] {
            try await press(up: true, extra: extra.union([]))
            XCTAssertEqual(listedLayers.firstIndex(of: layer), 1, "\(extra.rawValue)")
            try await press(up: false, extra: extra)
            XCTAssertEqual(listedLayers, original)
            assertSelected(.layer(layer))
        }
        try await press(up: true)
        try await press(up: true, repeated: true)
        XCTAssertEqual(listedLayers.first, layer)
        assertSelected(.layer(layer))
        try await press(up: true, repeated: true)
        XCTAssertEqual(listedLayers.first, layer)
        assertSelected(.layer(layer))
    }

    func testTheListEndsNeitherMoveNorChangeTheSelection() async throws {
        let original = listedLayers
        for (up, row) in [(true, listed.first!), (false, listed.last!)] {
            try await focusList(selecting: row)
            let model = doc.state.workingModel
            try await press(up: up)
            try await press(up: up, repeated: true)
            XCTAssertEqual(doc.state.workingModel, model)
            XCTAssertEqual(listedLayers, original)
            assertSelected(row)
            XCTAssertFalse(doc.undoManager.canUndo)
        }
    }

    func testEffectsMoveWithinTheirChainInTheVisibleDirection() async throws {
        let ids = try XCTUnwrap(doc.identity.layers.first { $0.effects.count >= 1 })
        doc.select(.layer(ids.id))
        try doc.addEffect(.ripple)
        try await settle()
        doc.undoManager.removeAllActions()
        let effects = try XCTUnwrap(doc.identity.layers.first { $0.id == ids.id }).effects
        XCTAssertGreaterThanOrEqual(effects.count, 2)
        let layers = listedLayers
        func chain() -> [WSSEffectID] {
            listed.compactMap {
                if case .effect(let owner, let effect) = $0, owner == ids.id { return effect }
                return nil
            }
        }
        let last = WSSEditorSelection.effect(ids.id, effects[effects.count - 1])
        try await focusList(selecting: last)
        let row = try XCTUnwrap(listed.firstIndex(of: last))
        try await press(up: false)
        XCTAssertEqual(chain(), effects)  // End of the chain, the next row is a layer.
        assertSelected(last)
        try await press(up: true)
        var expected = effects
        expected.swapAt(effects.count - 1, effects.count - 2)
        XCTAssertEqual(chain(), expected)
        XCTAssertEqual(listed.firstIndex(of: last), row - 1)
        assertSelected(last)
        XCTAssertEqual(listedLayers, layers)
        doc.undoManager.undo()
        XCTAssertEqual(chain(), effects)
        doc.undoManager.redo()
        XCTAssertEqual(chain(), expected)

        let first = WSSEditorSelection.effect(ids.id, chain()[0])
        try await focusList(selecting: first)
        let order = chain()
        try await press(up: true)
        XCTAssertEqual(chain(), order)  // Never above its own image row.
        assertSelected(first)
    }

    func testRapidNavigationCommitsBeforeTheNextKey() async throws {
        let rows = listed
        let model = doc.state.workingModel
        try await focusList(selecting: rows[0])
        for index in 1..<rows.count {
            try await press(up: false, option: false, waitForLayout: false)
            assertSelected(rows[index])
        }
        try await settle()
        assertSelected(rows.last!)
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertFalse(doc.undoManager.canUndo)
    }

    func testNativeRowRequestsRespectNewerSelectionAndEdits() async throws {
        let rows = listed
        try await focusList(selecting: rows[0])
        list.selectRowIndexes([1], byExtendingSelection: false)
        list.selectRowIndexes([2], byExtendingSelection: false)
        XCTAssertEqual(doc.selection, rows[0])
        try await settle()
        assertSelected(rows[2])
        list.selectRowIndexes([1], byExtendingSelection: false)
        doc.select(rows[0])
        try await settle()
        assertSelected(rows[0])
        list.selectRowIndexes([1], byExtendingSelection: false)
        try doc.toggleVisibility(rows[0].layer)
        try await settle()
        assertSelected(rows[0])
        doc.undoManager.undo()
        try await settle()
        assertSelected(rows[0])
    }

    func testReplacingDocumentDiscardsPendingListSelection() async throws {
        let replacement = WSSMaskManagementTests()
        try await replacement.setUp()
        let original = doc.selection
        let next = replacement.doc.selection
        list.selectRowIndexes(
            [try XCTUnwrap(listed.firstIndex { $0 != original })],
            byExtendingSelection: false)
        try controller.replaceDocument(replacement.doc, onClose: {})
        await replacement.doc.waitForPreview()
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertTrue(doc.closed)
        XCTAssertEqual(doc.selection, original)
        XCTAssertEqual(replacement.doc.selection, next)
        XCTAssertFalse(replacement.doc.undoManager.canUndo)
        replacement.doc.close()
        try await replacement.tearDown()
    }

    func testArrowsWithoutOptionOnlyNavigate() async throws {
        let model = doc.state.workingModel
        try await focusList(selecting: listed[1])
        try await press(up: false, option: false)
        assertSelected(listed[2])
        try await press(up: true, option: false)
        try await press(up: true, option: false)
        assertSelected(listed[0])
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertFalse(doc.undoManager.canUndo)
    }

    func testRenameAndInputFieldsKeepOptionArrows() async throws {
        let model = doc.state.workingModel
        let layer = listedLayers[1]
        try await focusList(selecting: .layer(layer))
        XCTAssertTrue(doc.beginLayerRename(layer))
        for _ in 0..<20 where !(window.firstResponder is NSTextView) { try await settle() }
        let rename = try XCTUnwrap(window.firstResponder as? NSTextView)
        try await press(up: true)
        try await press(up: false)
        XCTAssertEqual(doc.renamingLayer, layer)
        XCTAssertIdentical(window.firstResponder, rename)
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertEqual(doc.selection, .layer(layer))
        // Escape ends the rename.
        window.sendEvent(
            try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: "\u{1B}",
                    charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53)))
        try await settle()

        let image = try XCTUnwrap(
            doc.identity.layers.indices.first {
                doc.state.workingModel.layers[$0].imageTransform != nil
            })
        let target = WSSEditorSelection.layer(doc.identity.layers[image].id)
        doc.select(target)
        try await settle()
        func field(in view: NSView) -> NSTextField? {
            if let field = view as? NSTextField,
                field.accessibilityLabel() == WSSImageProperty.centerX.title
            {
                return field
            }
            return view.subviews.lazy.compactMap { field(in: $0) }.first
        }
        let input = try XCTUnwrap(field(in: window.contentView!))
        for value in [nil, "999999999"] as [String?] {
            XCTAssertTrue(window.makeFirstResponder(input))
            let editor = try XCTUnwrap(input.currentEditor() as? NSTextView)
            if let value {
                // A rejected draft keeps its protection.
                editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
                editor.insertText(value, replacementRange: editor.selectedRange())
            }
            try await press(up: true)
            try await press(up: false)
            XCTAssertIdentical(window.firstResponder, editor)
            XCTAssertEqual(doc.state.workingModel, model)
            XCTAssertEqual(doc.selection, target)
        }
        doc.discardInputDraft?()
    }
}
