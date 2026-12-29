import AppKit
import XCTest

@testable import Wupsy

/// A typed seed that was not confirmed yet, followed by the dice. Real editor window with its
/// field editor and input hooks; synthetic project and preferences.
@MainActor final class WSSSeedDraftTests: XCTestCase {
    private var fixture: WSSMaskManagementTests!
    private var controller: WSSEditorWindowController!
    private var suite: String!
    private var defaults: UserDefaults!
    private var doc: WSSEditorDocument { fixture.doc }
    private var window: NSWindow { controller.window! }

    override func setUp() async throws {
        _ = NSApplication.shared
        fixture = WSSMaskManagementTests()
        try await fixture.setUp()
        suite = testDomain("Wupsy-SeedDraft")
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
        try await Task.sleep(for: .milliseconds(30))
        window.contentView?.layoutSubtreeIfNeeded()
    }
    private func field(_ title: String, in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.accessibilityLabel() == title { return field }
        return view.subviews.lazy.compactMap { self.field(title, in: $0) }.first
    }
    private func type(_ value: String, into title: String) async throws -> NSTextField {
        var found: NSTextField?
        for _ in 0..<100 {
            found = field(title, in: window.contentView!)
            if found != nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let input = try XCTUnwrap(found, title)
        XCTAssertTrue(window.makeFirstResponder(input))
        let editor = try XCTUnwrap(input.currentEditor() as? NSTextView)
        editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
        editor.insertText(value, replacementRange: editor.selectedRange())
        return input
    }

    /// The dice commits the typed value first, as its own Undo step, so that leaving the
    /// field afterwards cannot bring it back.
    func testBubblesDiceAfterAnUnconfirmedValue() async throws {
        try doc.addBubbles(seed: 100)
        let layer = try XCTUnwrap(doc.selection?.layer)
        try await check(
            "bubbles", title: WSSBubblesText.text("seed"),
            seed: { self.doc.bubblesLayer(layer)?.bubbles.seed },
            roll: { try self.doc.rerollBubblesSeed(layer) })
    }

    func testRainDiceAfterAnUnconfirmedValue() async throws {
        try doc.addRain(seed: 100)
        let layer = try XCTUnwrap(doc.selection?.layer)
        try await check(
            "rain", title: WSSSeedText.title,
            seed: { self.doc.rainLayer(layer)?.rain.effect.seed },
            roll: { try self.doc.rerollRainSeed(layer) })
    }

    func testMusicNotesDiceAfterAnUnconfirmedValue() async throws {
        try doc.addMusicNotes(seed: 100)
        let layer = try XCTUnwrap(doc.selection?.layer)
        try await check(
            "music notes", title: WSSSeedText.title,
            seed: { self.doc.musicNotesLayer(layer)?.notes.seed },
            roll: { try self.doc.rerollMusicNotesSeed(layer) })
    }

    func testTextDiceAfterAnUnconfirmedValue() async throws {
        try doc.addText(seed: 100)
        let layer = try XCTUnwrap(doc.selection?.layer)
        try doc.setTextArrangement(.characters, layer)
        try await check(
            "text", title: WSSSeedText.title,
            seed: { self.doc.textLayer(layer)?.motion.seed },
            roll: { try self.doc.rerollTextSeed(layer) })
    }

    func testTrailDiceAfterAnUnconfirmedValue() async throws {
        try doc.addTrail()
        let layer = try XCTUnwrap(doc.selection?.layer)
        try doc.changeTrail(layer, name: "legacy") {
            $0.colorMode = .sampleRandom
            $0.seed = 100
        }
        try await check(
            "trail", title: WSSSeedText.title,
            seed: { self.doc.trailLayer(layer)?.seed },
            roll: { try self.doc.rerollTrailSeed(layer) })
    }

    func testCloudsDiceAfterAnUnconfirmedValue() async throws {
        let image = doc.identity.layers[0].id
        // The fixture's image already has an effect; its Clouds gets the next place.
        doc.select(.layer(image))
        try doc.addEffect(.clouds, seed: 100)
        let effect = try XCTUnwrap(doc.identity.layers[0].effects.last)
        doc.select(.effect(image, effect))
        let address = try XCTUnwrap(doc.identity.address(image, effect: effect))
        try await check(
            "clouds", title: WSSSeedText.title,
            seed: {
                WSSEditorParameter.cloudsSeed(in: self.doc.state.workingModel, at: address)
            },
            roll: { try self.doc.rerollCloudsSeed(at: address) })
    }

    private func check(
        _ name: String, title: String, seed: () -> UInt32?, roll: () throws -> Void
    ) async throws {
        try await settle()
        let original = doc.state.workingModel
        _ = try await type("1234", into: title)
        XCTAssertEqual(seed(), 100, name)
        try roll()
        let rolled = try XCTUnwrap(seed())
        XCTAssertNotEqual(rolled, 1234, name)
        try await settle()
        XCTAssertTrue(window.makeFirstResponder(nil), name)
        try await settle()
        XCTAssertEqual(seed(), rolled, name)
        let result = doc.state.workingModel
        // One step for the roll, one for the typed value before it.
        doc.undoManager.undo()
        XCTAssertEqual(seed(), 1234, name)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, original, name)
        doc.undoManager.redo()
        doc.undoManager.redo()
        XCTAssertEqual(doc.state.workingModel, result, name)

        // A rejected draft stays in the field and the dice changes nothing.
        try await settle()
        let input = try await type("abc", into: title)
        try roll()
        try await settle()
        XCTAssertEqual(doc.state.workingModel, result, name)
        XCTAssertEqual(input.stringValue, "abc", name)
        let editor = try XCTUnwrap(input.currentEditor() as? NSTextView, name)
        editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        try await settle()
        XCTAssertEqual(doc.state.workingModel, result, name)
    }
}
