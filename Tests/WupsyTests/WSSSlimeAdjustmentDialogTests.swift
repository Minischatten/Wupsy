import AppKit
import XCTest

@testable import Wupsy

/// The adjustment dialog, notice and focus behaviour of the Slime text fields. Real editor
/// window and field editor; synthetic project and preferences.
@MainActor final class WSSSlimeAdjustmentDialogTests: XCTestCase {
    var fixture: WSSMaskManagementTests!
    var controller: WSSEditorWindowController!
    var suite: String!
    var defaults: UserDefaults!
    var doc: WSSEditorDocument { fixture.doc }
    var window: NSWindow { controller.window! }
    var layerID: WSSLayerID!

    override func setUp() async throws {
        _ = NSApplication.shared
        fixture = WSSMaskManagementTests()
        try await fixture.setUp()
        suite = testDomain("Wupsy-Adjustment")
        defaults = UserDefaults(suiteName: suite)!
        doc.snapping = WSSSnappingSettings(defaults: defaults)
        controller = WSSEditorWindowController(
            document: doc, onClose: {},
            sizePreferences: .init(defaults: defaults), appearance: .init(defaults: defaults))
        controller.showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        try await settle()
        try doc.addSlime()
        layerID = try XCTUnwrap(doc.selection?.layer)
        try doc.changeSlime(layerID, name: "setup") {
            $0.configuration.timing = .fixedInterval
            $0.configuration.dropInterval = 7
        }
        // Setup edits are not under test.
        doc.undoManager.removeAllActions()
        for _ in 0..<5 {
            try await settle()
            try await Task.sleep(for: .milliseconds(40))
        }
    }
    override func tearDown() async throws {
        doc.close()
        controller.close()
        controller = nil
        try await fixture.tearDown()
        defaults.removePersistentDomain(forName: suite)
    }

    // MARK: Helpers

    private func settle() async throws {
        await doc.waitForPreview()
        window.contentView?.layoutSubtreeIfNeeded()
        for _ in 0..<3 { await Task.yield() }
        window.contentView?.layoutSubtreeIfNeeded()
    }
    private func field(_ key: String) throws -> NSTextField {
        let title = WSSSlimeText.text(key)
        func find(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.accessibilityLabel() == title {
                return field
            }
            return view.subviews.lazy.compactMap { find($0) }.first
        }
        return try XCTUnwrap(find(window.contentView!), key)
    }
    private func hint(of input: NSTextField) throws -> NSTextField {
        let stack = try XCTUnwrap(input.superview as? NSStackView)
        return try XCTUnwrap(stack.views.last as? NSTextField)
    }
    private func type(_ key: String, _ text: String) throws -> (NSTextField, NSTextView) {
        let input = try field(key)
        window.makeKeyAndOrderFront(nil)
        XCTAssertTrue(
            window.makeFirstResponder(input),
            "focus \(key) enabled=\(input.isEnabled) sheet=\(String(describing: window.attachedSheet))"
        )
        let editor = try XCTUnwrap(
            input.currentEditor() as? NSTextView,
            "enabled=\(input.isEnabled) responder=\(String(describing: window.firstResponder))")
        editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
        editor.insertText(text, replacementRange: editor.selectedRange())
        return (input, editor)
    }
    private func confirm(_ editor: NSTextView) {
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    }
    private var configuration: WSSSlimeConfiguration { doc.slimeLayer(layerID)!.configuration }
    private func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
    }
    /// Replaces the dialog by a stub that records the prompt and answers.
    private func stub(answer: Bool, before: (() -> Void)? = nil) -> Box {
        let box = Box()
        doc.chooseDependentAdjustment = { prompt in
            box.prompts.append(prompt)
            before?()
            return answer
        }
        return box
    }
    final class Box { var prompts: [WSSAdjustmentPrompt] = [] }

    private func assertRestored(
        _ input: NSTextField, _ editor: NSTextView, shown: String, line: UInt = #line
    ) {
        XCTAssertEqual(input.stringValue, shown, line: line)
        XCTAssertNotEqual(doc.hasRejectedDraft?(), true, line: line)
        XCTAssertNotEqual(doc.hasInputDraft?(), true, line: line)
        // Return keeps the focus in the field.
        XCTAssertTrue(window.makeFirstResponder(nil), "The field can be left", line: line)
        XCTAssertFalse(window.firstResponder === editor, line: line)
    }

    // MARK: Confirmation, undo and redo

    func testConfirmAppliesBothValuesInOneUndoStep() async throws {
        let box = stub(answer: true)
        let (input, editor) = try type("speed", "0.5")
        let before = doc.state.workingModel
        confirm(editor)
        try await waitFor { !box.prompts.isEmpty }
        try await waitFor { self.configuration.speed == 0.5 }
        try await settle()
        XCTAssertEqual(box.prompts.count, 1)
        XCTAssertEqual(configuration.speed, 0.5)
        XCTAssertEqual(configuration.dropInterval, 9.441, accuracy: 0.0005)
        XCTAssertEqual(input.stringValue, WSSEditorDocument.adjustmentNumber(0.5))
        XCTAssertTrue(window.firstResponder === editor, "Return keeps the focus")
        XCTAssertTrue(window.makeFirstResponder(try field("dropInterval")))
        XCTAssertEqual(
            try field("dropInterval").stringValue, WSSEditorDocument.adjustmentNumber(9.441))
        _ = window.makeFirstResponder(nil)
        XCTAssertTrue(doc.undoManager.canUndo)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, before, "one step restores both values")
        XCTAssertFalse(doc.undoManager.canUndo)
        doc.undoManager.redo()
        XCTAssertEqual(configuration.speed, 0.5)
        XCTAssertEqual(configuration.dropInterval, 9.441, accuracy: 0.0005)
    }

    func testPromptShowsNamesOldAndNewValuesAndUnits() async throws {
        let box = stub(answer: false)
        let (_, editor) = try type("speed", "0.5")
        confirm(editor)
        try await waitFor { !box.prompts.isEmpty }
        let prompt = try XCTUnwrap(box.prompts.first)
        XCTAssertEqual(prompt.rows.count, 2)
        XCTAssertEqual(prompt.rows[0].name, WSSSlimeText.text("speed"))
        XCTAssertEqual(prompt.rows[0].old, WSSEditorDocument.adjustmentNumber(1))
        XCTAssertEqual(prompt.rows[0].new, "0.5", "the entry as typed")
        XCTAssertEqual(prompt.rows[1].name, WSSSlimeText.text("dropInterval"))
        XCTAssertTrue(prompt.rows[1].name.contains("(s)"), "the unit is part of the name")
        XCTAssertEqual(prompt.rows[1].old, WSSEditorDocument.adjustmentNumber(7))
        XCTAssertEqual(prompt.rows[1].new, WSSEditorDocument.adjustmentNumber(9.441))
    }

    func testIntervalVariationAndSurfaceFlowAndDripSourcesOpenTheDialog() async throws {
        var box = stub(answer: true)
        var (_, editor) = try type("intervalVariation", "50")
        confirm(editor)
        try await waitFor { self.configuration.intervalVariation == 0.5 }
        try await settle()
        XCTAssertEqual(box.prompts.count, 1)
        XCTAssertEqual(configuration.dropInterval, 9.441, accuracy: 0.0005)

        // Surface flow: the interval has to follow a lower flow speed.
        try doc.changeSlimeMode(layerID, to: .surfaceFlow)
        try doc.changeSlime(layerID, name: "setup") {
            $0.configuration.intervalVariation = 0
            $0.configuration.dropInterval = 4
        }
        for _ in 0..<5 {
            try await settle()
            try await Task.sleep(for: .milliseconds(40))
        }
        box = stub(answer: true)
        let base = doc.state.workingModel
        let index = try XCTUnwrap(doc.identity.layers.firstIndex { $0.id == layerID })
        var slow = base
        var changed = try XCTUnwrap(doc.slimeLayer(layerID))
        changed.configuration.flowSpeed = 3
        slow.layers[index].content = .slime(changed)
        let expected = try XCTUnwrap(
            WSSSlimeIntervalSolver.proposal(baseline: base, candidate: slow, layer: index))
        (_, editor) = try type("flowSpeed", "3")
        confirm(editor)
        try await waitFor { self.configuration.flowSpeed == 3 }
        try await settle()
        XCTAssertEqual(box.prompts.count, 1)
        XCTAssertEqual(configuration.dropInterval, expected.adjustments[0].new)
        XCTAssertGreaterThan(configuration.dropInterval, 4)
        XCTAssertEqual(box.prompts[0].rows[1].name, WSSSlimeText.text("emissionInterval"))
    }

    // MARK: Cancel

    func testCancelLeavesEverythingUnchanged() async throws {
        let box = stub(answer: false)
        let (input, editor) = try type("speed", "0.5")
        let before = doc.state.workingModel
        let dirty = doc.isDirty
        let revision = doc.state.workingRevision
        confirm(editor)
        try await waitFor { !box.prompts.isEmpty }
        try await settle()
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertEqual(doc.isDirty, dirty)
        XCTAssertEqual(doc.state.workingRevision, revision)
        XCTAssertFalse(doc.undoManager.canUndo)
        assertRestored(input, editor, shown: "1")
        XCTAssertTrue(window.makeFirstResponder(try field("dropInterval")), "no focus lock")
        XCTAssertNil(doc.fieldNotice)
    }

    func testRealSheetCancelsWithButtonReturnAndEscapeAndAppliesWithItsButton() async throws {
        func sheet() async throws -> NSWindow {
            for _ in 0..<200 {
                if let sheet = window.attachedSheet { return sheet }
                try await Task.sleep(for: .milliseconds(10))
            }
            return try XCTUnwrap(window.attachedSheet)
        }
        func button(_ title: String, in view: NSView) -> NSButton? {
            if let button = view as? NSButton, button.title == title { return button }
            return view.subviews.lazy.compactMap { button(title, in: $0) }.first
        }
        func press(code: UInt16) async throws {
            let sheet = try await sheet()
            let event = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: sheet.windowNumber, context: nil, characters: "",
                    charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
            XCTAssertTrue(sheet.contentView!.performKeyEquivalent(with: event))
        }
        func wait() async throws {
            for _ in 0..<200 where window.attachedSheet != nil || doc.adjustmentPending {
                try await Task.sleep(for: .milliseconds(10))
            }
            try await Task.sleep(for: .milliseconds(150))
            try await settle()
        }
        let before = doc.state.workingModel
        // Button, Return, Escape: all cancel.
        for mode in 0..<3 {
            let (_, editor) = try type("speed", "0.5")
            confirm(editor)
            let current = try await sheet()
            XCTAssertNotNil(
                button(
                    WSSSlimeText.text("speed").isEmpty ? "" : ProductText.cancel.text,
                    in: current.contentView!))
            switch mode {
            case 0:
                try XCTUnwrap(button(ProductText.cancel.text, in: current.contentView!))
                    .performClick(nil)
            case 1: try await press(code: 36)
            default: try await press(code: 53)
            }
            try await wait()
            XCTAssertEqual(doc.state.workingModel, before, "mode \(mode)")
            XCTAssertFalse(doc.undoManager.canUndo, "mode \(mode)")
        }
        // The second button applies.
        let (_, editor) = try type("speed", "0.5")
        confirm(editor)
        let current = try await sheet()
        let apply = Localization.string(key: "editor.dependent.apply")
        try XCTUnwrap(button(apply, in: current.contentView!)).performClick(nil)
        try await wait()
        XCTAssertEqual(configuration.speed, 0.5)
        XCTAssertEqual(configuration.dropInterval, 9.441, accuracy: 0.0005)
    }

    // MARK: Timing of the dialog

    func testNoDialogWhileTypingAndOneDialogPerConfirmedEntry() async throws {
        let box = stub(answer: false)
        let (_, editor) = try type("speed", "0")
        for text in ["0.", "0.5"] {
            editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
            editor.insertText(text, replacementRange: editor.selectedRange())
        }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(box.prompts.isEmpty, "typing opens nothing")
        confirm(editor)
        // Focus changes after the confirmation do not ask again.
        _ = window.makeFirstResponder(try field("dropInterval"))
        _ = window.makeFirstResponder(nil)
        _ = window.makeFirstResponder(try field("speed"))
        _ = window.makeFirstResponder(nil)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(box.prompts.count, 1)
    }

    // MARK: F2: refusals without a proposal

    func testShortIntervalTypedDirectlyIsRestoredWithANonModalNotice() async throws {
        let box = stub(answer: true)
        let (input, editor) = try type("dropInterval", "2")
        let before = doc.state.workingModel
        confirm(editor)
        try await settle()
        XCTAssertTrue(box.prompts.isEmpty)
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)
        assertRestored(input, editor, shown: "7")
        try await waitFor { self.doc.fieldNotice != nil }
        let notice = try XCTUnwrap(doc.fieldNotice)
        XCTAssertEqual(notice.layer, layerID)
        XCTAssertEqual(
            notice.text,
            String(
                format: Localization.string(key: "editor.slime.intervalTooShort"),
                locale: .current, WSSEditorDocument.adjustmentNumber(2),
                WSSEditorDocument.adjustmentNumber(4.721)))
        XCTAssertTrue(notice.text.contains("4,721") || notice.text.contains("4.721"), notice.text)
        // Remains until the next successful change; no timer removes it.
        try await Task.sleep(for: .milliseconds(1200))
        XCTAssertNotNil(doc.fieldNotice)
        // A refusal elsewhere replaces it, a successful change clears it.
        let (_, editor2) = try type("speed", "1,5")
        confirm(editor2)
        try await settle()
        XCTAssertNil(doc.fieldNotice)
        XCTAssertTrue(window.makeFirstResponder(try field("speed")), "the field can be left")
        XCTAssertNil(window.attachedSheet)
    }

    func testIntervalAboveTheLimitAndSceneBudgetGetNoticesToo() async throws {
        // Required interval above 3600 s.
        try doc.changeSlime(layerID, name: "setup") { $0.configuration.dropInterval = 3600 }
        try await settle()
        var (input, editor) = try type("speed", "0.0013")
        confirm(editor)
        try await settle()
        assertRestored(input, editor, shown: "1")
        try await waitFor { self.doc.fieldNotice != nil }
        XCTAssertTrue(
            try XCTUnwrap(doc.fieldNotice).text.contains(
                WSSSlimeTimingError.minimum(5000).localized()))

        // Scene budget used up by other layers: this layer alone cannot help.
        let targetName = "Budget target"
        try doc.renameLayer(layerID, to: targetName)
        let eight = try Self.reserving(8)
        let six = try Self.reserving(6)
        var model = doc.state.workingModel
        var ids = doc.identity
        for layer in Array(repeating: eight, count: 7) + [six] {
            model.layers.append(.init(content: .slime(layer)))
            ids.layers.append(.init(id: WSSLayerID(), effects: []))
        }
        try doc.mutate(model, name: "fill", ids: ids, selected: .layer(layerID))
        try doc.changeSlime(layerID, name: "setup") {
            $0.configuration.mode = .directDrop
            $0.configuration.spawnRegion = .rectangle
            $0.configuration.dropInterval = 3600
        }
        doc.undoManager.removeAllActions()
        for _ in 0..<5 {
            try await settle()
            try await Task.sleep(for: .milliseconds(40))
        }
        let box = stub(answer: true)
        let reference = doc.state.workingModel
        doc.fieldNotice = nil
        (input, editor) = try type("formations", "4")
        confirm(editor)
        try await settle()
        try await waitFor { self.doc.fieldNotice != nil }
        XCTAssertTrue(box.prompts.isEmpty)
        XCTAssertEqual(doc.state.workingModel, reference)
        assertRestored(input, editor, shown: "1")
        let text = try XCTUnwrap(doc.fieldNotice).text
        XCTAssertTrue(text.contains(budgetDropsText(layer: targetName)), text)
        XCTAssertFalse(text.contains(WSSSlimeTimingError.sceneCapacity.localized()))
    }

    private static func reserving(_ count: Int) throws -> WSSSlimeLayer {
        var configuration = WSSSlimeConfiguration()
        configuration.mode = .directDrop
        configuration.timing = .fixedInterval
        configuration.distance = WSSSlimeLayer.maximumDistance
        var value = WSSSlimeLayer(
            transform: .init(center: [540, 1100], size: [64, 4]), configuration: configuration)
        let transform = try value.nativeTransform()
        var milliseconds = Int(value.fixedTiming(transform: transform).minimumInterval * 1000)
        while milliseconds < 3_600_000 {
            value.configuration.dropInterval = Float(Double(milliseconds) / 1000)
            if (try? value.fallingCapacity(transform: transform)) == count { return value }
            milliseconds += 1
        }
        throw XCTSkip("no interval reserves \(count) falls")
    }

    // MARK: Unchanged input behaviour

    func testTypoAndRangeViolationKeepTheDraftAsBefore() async throws {
        for text in ["abc", "999999"] {
            let (input, editor) = try type("speed", text)
            confirm(editor)
            try await settle()
            XCTAssertTrue(window.firstResponder === editor, text)
            XCTAssertEqual(input.stringValue, text)
            XCTAssertFalse(try hint(of: input).isHidden, text)
            XCTAssertEqual(doc.hasRejectedDraft?(), true, text)
            XCTAssertFalse(window.makeFirstResponder(try field("dropInterval")), text)
            XCTAssertNil(doc.fieldNotice)
            XCTAssertFalse(doc.undoManager.canUndo)
            editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            XCTAssertEqual(input.stringValue, "1")
            XCTAssertFalse(window.firstResponder === editor)
        }
    }

    func testAMalformedDripSourceCountIsStillARejectedDraft() async throws {
        try doc.changeSlime(layerID, name: "setup") {
            $0.configuration.mode = .directDrop
            $0.configuration.spawnRegion = .rectangle
        }
        for _ in 0..<5 {
            try await settle()
            try await Task.sleep(for: .milliseconds(40))
        }
        let (input, editor) = try type("formations", "2.5")
        confirm(editor)
        try await settle()
        XCTAssertTrue(window.firstResponder === editor)
        XCTAssertEqual(input.stringValue, "2.5")
        XCTAssertEqual(doc.hasRejectedDraft?(), true)
        XCTAssertNil(doc.fieldNotice)
    }

    // MARK: Stale proposals

    func testProposalIsNotAppliedAfterTheDocumentChanged() async throws {
        let id = try XCTUnwrap(layerID)
        let box = stub(answer: true) {
            // Another change lands while the dialog is open.
            try? self.doc.changeSlime(id, name: "other") { $0.configuration.opacity = 0.5 }
        }
        let (_, editor) = try type("speed", "0.5")
        confirm(editor)
        try await waitFor { !box.prompts.isEmpty }
        try await waitFor { self.doc.fieldNotice != nil }
        XCTAssertEqual(configuration.speed, 1)
        XCTAssertEqual(configuration.dropInterval, 7)
        XCTAssertEqual(configuration.opacity, 0.5)
        XCTAssertEqual(
            doc.fieldNotice?.text, Localization.string(key: "editor.dependent.stale"))
    }

    func testProposalIsNotAppliedToAnotherSelectedLayer() async throws {
        let first = try XCTUnwrap(layerID)
        let box = stub(answer: true) {
            try? self.doc.addSlime()
            XCTAssertNotEqual(self.doc.selection?.layer, first)
        }
        let before = doc.slimeLayer(first)?.configuration
        let (_, editor) = try type("speed", "0.5")
        confirm(editor)
        try await waitFor { !box.prompts.isEmpty }
        try await waitFor { !self.doc.adjustmentPending }
        try await settle()
        XCTAssertEqual(doc.slimeLayer(first)?.configuration, before)
    }

    func testProposalIsNotAppliedAfterUndo() async throws {
        try doc.changeSlime(layerID, name: "other") { $0.configuration.opacity = 0.4 }
        let box = stub(answer: true) { self.doc.undoManager.undo() }
        let (_, editor) = try type("speed", "0.5")
        confirm(editor)
        try await waitFor { !box.prompts.isEmpty }
        try await waitFor { !self.doc.adjustmentPending }
        try await settle()
        XCTAssertEqual(configuration.speed, 1)
        XCTAssertEqual(configuration.dropInterval, 7)
    }

    // MARK: Accuracy of the entry and placement

    func testRefusalNamesTheTypedNumberExactly() async throws {
        try doc.changeSlime(layerID, name: "setup") { $0.configuration.dropInterval = 3600 }
        for _ in 0..<5 {
            try await settle()
            try await Task.sleep(for: .milliseconds(40))
        }
        for entry in ["0,0013", "0,0014", "0,0100"] {
            doc.fieldNotice = nil
            let box = stub(answer: false)
            let (_, editor) = try type("speed", entry)
            confirm(editor)
            try await settle()
            try await Task.sleep(for: .milliseconds(150))
            if let notice = doc.fieldNotice {
                XCTAssertTrue(notice.text.contains(entry), "\(entry): \(notice.text)")
                XCTAssertEqual(notice.field, WSSSlimeText.text("speed"), "below the field")
            } else if let prompt = box.prompts.first {
                XCTAssertEqual(prompt.rows[0].new, entry)
            }
            _ = window.makeFirstResponder(nil)
        }
    }

    /// A scene budget conflict: nine other Slime layers use 62 of the 64 falls.
    func testSceneBudgetRefusalOfDripSourcesShowsTheNoticeBelowThatField() async throws {
        func filler(formations: Int, interval: Float?) throws -> WSSSlimeLayer {
            var configuration = WSSSlimeConfiguration()
            configuration.mode = .directDrop
            configuration.timing = .fixedInterval
            configuration.spawnRegion = .rectangle
            configuration.formations = formations
            var value = WSSSlimeLayer(
                transform: .init(center: [540, 600], size: [64, 64]), configuration: configuration)
            let transform = try value.nativeTransform()
            value.configuration.dropInterval =
                interval ?? value.fixedTiming(transform: transform).minimumInterval
            return value
        }
        var model = doc.state.workingModel
        var ids = doc.identity
        let others =
            try (0..<7).map { _ in try filler(formations: 4, interval: nil) }
            + [
                try filler(formations: 4, interval: 3600),
                try filler(formations: 2, interval: 3600),
            ]
        for layer in others {
            model.layers.append(.init(content: .slime(layer)))
            ids.layers.append(.init(id: WSSLayerID(), effects: []))
        }
        try doc.mutate(model, name: "fill", ids: ids, selected: .layer(layerID))
        try doc.changeSlime(layerID, name: "setup") {
            $0.configuration.mode = .directDrop
            $0.configuration.spawnRegion = .rectangle
            $0.configuration.dropInterval = 3600
        }
        try doc.renameLayer(layerID, to: "ZIEL-Ebene")
        doc.undoManager.removeAllActions()
        for _ in 0..<5 {
            try await settle()
            try await Task.sleep(for: .milliseconds(40))
        }
        let box = stub(answer: true)
        let reference = doc.state.workingModel
        let (input, editor) = try type("formations", "4")
        confirm(editor)
        try await settle()
        try await waitFor { self.doc.fieldNotice != nil }
        XCTAssertTrue(box.prompts.isEmpty)
        XCTAssertEqual(doc.state.workingModel, reference)
        assertRestored(input, editor, shown: "1")
        let notice = try XCTUnwrap(doc.fieldNotice)
        XCTAssertEqual(notice.field, WSSSlimeText.text("formations"))
        // The edited layer is named, the shared budget is named, no other layer is blamed,
        // and the entry and the restoration are stated.
        XCTAssertTrue(notice.text.contains("ZIEL-Ebene"), notice.text)
        XCTAssertEqual(
            notice.text,
            String(
                format: Localization.string(key: "editor.slime.fieldRefused"), locale: .current,
                WSSSlimeText.text("formations"), "4",
                budgetDropsText(layer: "ZIEL-Ebene")))
        XCTAssertTrue(notice.text.contains("64"))
        XCTAssertFalse(notice.text.contains("Füller"))
    }

    /// The flow budget: four layers use all 32 flow segments, the edited layer would add one.
    func testFlowBudgetRefusalNamesTheEditedLayerAndLeavesTheOthersAlone() async throws {
        var model = doc.state.workingModel
        var ids = doc.identity
        let canvas = model.canvas
        for index in 1...4 {
            var configuration = WSSSlimeConfiguration()
            configuration.mode = .surfaceFlow
            configuration.timing = .fixedInterval
            var layer = WSSSlimeLayer(
                transform: .init(center: [540, 1100], size: [64, 64]), configuration: configuration)
            layer.prepareSurfaceFlow(canvas: canvas)
            layer.configuration.dropInterval = layer.minimumFlowInterval(
                lifetime: try layer.flow(canvasHeight: 0).budgetWindow)
            XCTAssertEqual(try layer.flowCapacity(), 8)
            var node = WSSSceneDocumentV1.Layer(content: .slime(layer))
            node.name = "Fluss-Füller \(index)"
            model.layers.append(node)
            ids.layers.append(.init(id: WSSLayerID(), effects: []))
        }
        try doc.mutate(model, name: "fill", ids: ids, selected: .layer(layerID))
        try doc.renameLayer(layerID, to: "ZIEL-Ebene")
        doc.undoManager.removeAllActions()
        for _ in 0..<5 {
            try await settle()
            try await Task.sleep(for: .milliseconds(40))
        }
        let box = stub(answer: true)
        let reference = doc.state.workingModel
        XCTAssertEqual(doc.requestSlimeMode(layerID, to: .surfaceFlow), .handled)
        try await waitFor { self.doc.fieldNotice != nil }
        XCTAssertTrue(box.prompts.isEmpty, "no interval of the edited layer can help")
        XCTAssertEqual(doc.state.workingModel, reference, "every layer keeps its values")
        XCTAssertFalse(doc.undoManager.canUndo)
        let notice = try XCTUnwrap(doc.fieldNotice)
        XCTAssertEqual(notice.field, WSSSlimeText.text("mode"))
        let budget = String(
            format: Localization.string(key: "editor.slime.budgetFlow"), locale: .current,
            "ZIEL-Ebene")
        XCTAssertEqual(
            notice.text,
            String(
                format: Localization.string(key: "editor.slime.choiceRefused"), locale: .current,
                WSSSlimeText.text("mode"), WSSSlimeText.text("surfaceFlow"), budget))
        XCTAssertTrue(notice.text.contains("32"))
        XCTAssertFalse(notice.text.contains("Fluss-Füller"))
        // Saving and reloading keeps the unchanged scene exactly.
        let data = try JSONEncoder().encode(doc.state.workingModel)
        XCTAssertEqual(
            try JSONDecoder().decode(WSSSceneDocumentV1.self, from: data), reference)
    }

    func testNoticeBelongsToTheRefusedField() async throws {
        let (_, editor) = try type("dropInterval", "2")
        confirm(editor)
        try await settle()
        try await waitFor { self.doc.fieldNotice != nil }
        XCTAssertEqual(doc.fieldNotice?.field, WSSSlimeText.text("dropInterval"))
    }

    func testSmallValuesInTheDialogAreNotRounded() {
        XCTAssertEqual(
            WSSEditorDocument.adjustmentNumber(0.0013),
            "0,0013".replacingOccurrences(of: ",", with: Locale.current.decimalSeparator ?? ","))
        XCTAssertEqual(
            WSSEditorDocument.adjustmentNumber(9.441), 9.441.formatted(.number.grouping(.never)))
    }

    // MARK: Pickers: mode, timing and drip sources

    private func prepare(_ edit: (inout WSSSlimeConfiguration) -> Void) async throws {
        try doc.changeSlime(layerID, name: "setup") { edit(&$0.configuration) }
        doc.undoManager.removeAllActions()
        for _ in 0..<5 {
            try await settle()
            try await Task.sleep(for: .milliseconds(40))
        }
    }
    private func waitIdle() async throws {
        try await waitFor { !self.doc.adjustmentPending }
        try await settle()
    }

    func testValidModeChoiceNeedsNoDialog() async throws {
        try await prepare {
            $0.mode = .directDrop
            $0.dropInterval = 7
        }
        let box = stub(answer: true)
        XCTAssertEqual(doc.requestSlimeMode(layerID, to: .hangingThread), .applied)
        XCTAssertTrue(box.prompts.isEmpty)
        XCTAssertEqual(configuration.mode, .hangingThread)
        XCTAssertEqual(configuration.dropInterval, 7)
    }

    func testDirectDropToHangingThreadOffersTheLongerInterval() async throws {
        try await prepare {
            $0.mode = .directDrop
            $0.dropInterval = 1
        }
        let box = stub(answer: true)
        let before = doc.state.workingModel
        XCTAssertEqual(doc.requestSlimeMode(layerID, to: .hangingThread), .handled)
        try await waitIdle()
        let prompt = try XCTUnwrap(box.prompts.first)
        XCTAssertEqual(box.prompts.count, 1)
        XCTAssertEqual(prompt.rows[0].name, WSSSlimeText.text("mode"))
        XCTAssertEqual(prompt.rows[0].old, WSSSlimeText.text("directDrop"))
        XCTAssertEqual(prompt.rows[0].new, WSSSlimeText.text("hangingThread"))
        XCTAssertEqual(prompt.rows[0].tag, Localization.string(key: "editor.dependent.yourChoice"))
        XCTAssertEqual(prompt.rows[1].old, "1")
        XCTAssertEqual(prompt.rows[1].new, WSSEditorDocument.adjustmentNumber(4.721))
        XCTAssertEqual(configuration.mode, .hangingThread)
        XCTAssertEqual(configuration.dropInterval, 4.721, accuracy: 0.0005)
        // One undo step restores both values, redo applies both again.
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)
        doc.undoManager.redo()
        XCTAssertEqual(configuration.mode, .hangingThread)
        XCTAssertEqual(configuration.dropInterval, 4.721, accuracy: 0.0005)
    }

    func testAutomaticCycleToEmissionIntervalOffersTheLongerInterval() async throws {
        try await prepare {
            $0.timing = .automaticCycle
            $0.dropInterval = 1
        }
        let box = stub(answer: true)
        XCTAssertEqual(doc.requestSlimeTiming(layerID, to: .fixedInterval), .handled)
        try await waitIdle()
        let prompt = try XCTUnwrap(box.prompts.first)
        XCTAssertEqual(prompt.rows[0].name, WSSSlimeText.text("timing"))
        XCTAssertEqual(prompt.rows[0].old, WSSSlimeText.text("automaticCycle"))
        XCTAssertEqual(prompt.rows[0].new, WSSSlimeText.text("fixedInterval"))
        XCTAssertEqual(configuration.timing, .fixedInterval)
        XCTAssertEqual(configuration.dropInterval, 4.721, accuracy: 0.0005)
        doc.undoManager.undo()
        XCTAssertEqual(configuration.timing, .automaticCycle)
        XCTAssertEqual(configuration.dropInterval, 1)
        XCTAssertFalse(doc.undoManager.canUndo)
    }

    func testValidTimingChoiceNeedsNoDialog() async throws {
        try await prepare {
            $0.timing = .automaticCycle
            $0.dropInterval = 7
        }
        let box = stub(answer: true)
        XCTAssertEqual(doc.requestSlimeTiming(layerID, to: .fixedInterval), .applied)
        XCTAssertTrue(box.prompts.isEmpty)
    }

    /// Drip sources raise the minimum interval only through the scene's drop budget.
    func testDripSourcesUseTheSameDialogWhenTheBudgetNeedsALongerInterval() async throws {
        func filler(formations: Int, interval: Float?) throws -> WSSSlimeLayer {
            var configuration = WSSSlimeConfiguration()
            configuration.mode = .directDrop
            configuration.timing = .fixedInterval
            configuration.spawnRegion = .rectangle
            configuration.formations = formations
            var value = WSSSlimeLayer(
                transform: .init(center: [540, 600], size: [64, 64]), configuration: configuration)
            let transform = try value.nativeTransform()
            value.configuration.dropInterval =
                interval ?? value.fixedTiming(transform: transform).minimumInterval
            return value
        }
        var model = doc.state.workingModel
        var ids = doc.identity
        let others =
            try (0..<7).map { _ in try filler(formations: 4, interval: nil) }
            + [try filler(formations: 4, interval: 3600)]
        for layer in others {
            model.layers.append(.init(content: .slime(layer)))
            ids.layers.append(.init(id: WSSLayerID(), effects: []))
        }
        try doc.mutate(model, name: "fill", ids: ids, selected: .layer(layerID))
        try await prepare {
            $0.mode = .directDrop
            $0.spawnRegion = .rectangle
            $0.dropInterval = 0.85
        }
        let box = stub(answer: true)
        let before = doc.state.workingModel
        let (_, editor) = try type("formations", "4")
        confirm(editor)
        try await waitFor { !box.prompts.isEmpty }
        try await waitIdle()
        let prompt = try XCTUnwrap(box.prompts.first)
        XCTAssertEqual(prompt.rows[0].name, WSSSlimeText.text("formations"))
        XCTAssertEqual(prompt.rows[0].old, "1")
        XCTAssertEqual(prompt.rows[0].new, "4")
        XCTAssertEqual(configuration.formations, 4)
        XCTAssertGreaterThan(configuration.dropInterval, 0.85)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)
    }

    func testCancelKeepsTheChoiceAndEverythingElse() async throws {
        try await prepare {
            $0.mode = .directDrop
            $0.dropInterval = 1
        }
        let box = stub(answer: false)
        let before = doc.state.workingModel
        let dirty = doc.isDirty
        XCTAssertEqual(doc.requestSlimeMode(layerID, to: .hangingThread), .handled)
        try await waitIdle()
        XCTAssertEqual(box.prompts.count, 1)
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertEqual(doc.isDirty, dirty)
        XCTAssertFalse(doc.undoManager.canUndo)
        XCTAssertNil(doc.fieldNotice)
    }

    func testUnsolvableModeChoiceShowsTheNoticeBelowThePicker() async throws {
        try await prepare {
            $0.mode = .directDrop
            $0.speed = 0.0013
            $0.dropInterval = 3600
        }
        let box = stub(answer: true)
        let before = doc.state.workingModel
        XCTAssertEqual(doc.requestSlimeMode(layerID, to: .hangingThread), .handled)
        try await waitFor { self.doc.fieldNotice != nil }
        XCTAssertTrue(box.prompts.isEmpty)
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)
        let notice = try XCTUnwrap(doc.fieldNotice)
        XCTAssertEqual(notice.field, WSSSlimeText.text("mode"))
        XCTAssertTrue(notice.text.contains(WSSSlimeText.text("hangingThread")), notice.text)
        XCTAssertEqual(
            notice.text,
            String(
                format: Localization.string(key: "editor.slime.choiceRefused"), locale: .current,
                WSSSlimeText.text("mode"), WSSSlimeText.text("hangingThread"),
                EditorErrorPresentation.message(WSSSlimeTimingError.minimum(3631))))
    }

    func testUnsolvableTimingChoiceShowsTheNoticeBelowThePicker() async throws {
        try await prepare {
            $0.timing = .automaticCycle
            $0.speed = 0.0013
            $0.dropInterval = 3600
        }
        let box = stub(answer: true)
        XCTAssertEqual(doc.requestSlimeTiming(layerID, to: .fixedInterval), .handled)
        try await waitFor { self.doc.fieldNotice != nil }
        XCTAssertTrue(box.prompts.isEmpty)
        XCTAssertEqual(configuration.timing, .automaticCycle)
        XCTAssertEqual(doc.fieldNotice?.field, WSSSlimeText.text("timing"))
        // Until the next successful change; then it is gone.
        XCTAssertEqual(doc.requestSlimeTiming(layerID, to: .automaticCycle), .applied)
        XCTAssertNil(doc.fieldNotice)
    }

    func testStaleChoiceProposalIsNotApplied() async throws {
        try await prepare {
            $0.mode = .directDrop
            $0.dropInterval = 1
        }
        let id = try XCTUnwrap(layerID)
        let box = stub(answer: true) {
            try? self.doc.changeSlime(id, name: "other") { $0.configuration.opacity = 0.5 }
        }
        XCTAssertEqual(doc.requestSlimeMode(id, to: .hangingThread), .handled)
        try await waitFor { !box.prompts.isEmpty }
        try await waitFor { self.doc.fieldNotice != nil }
        XCTAssertEqual(configuration.mode, .directDrop)
        XCTAssertEqual(configuration.dropInterval, 1)
        XCTAssertEqual(doc.fieldNotice?.text, Localization.string(key: "editor.dependent.stale"))
    }

    func testNoSecondDialogWhileOneIsOpen() async throws {
        try await prepare {
            $0.mode = .directDrop
            $0.dropInterval = 1
        }
        var release: CheckedContinuation<Bool, Never>?
        var prompts = 0
        doc.chooseDependentAdjustment = { _ in
            prompts += 1
            return await withCheckedContinuation { release = $0 }
        }
        XCTAssertEqual(doc.requestSlimeMode(layerID, to: .hangingThread), .handled)
        try await waitFor { release != nil }
        XCTAssertEqual(doc.requestSlimeMode(layerID, to: .hangingThread), .handled)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(prompts, 1)
        release?.resume(returning: false)
        try await waitIdle()
    }

    /// The click path of the manual test guide, from a freshly added Slime layer.
    func testManualGuideSequencesFromDefaultValues() async throws {
        // A new layer, as the guide starts: default values, automatic cycle.
        try doc.addSlime()
        layerID = try XCTUnwrap(doc.selection?.layer)
        for _ in 0..<15 {
            try await settle()
            try await Task.sleep(for: .milliseconds(80))
        }
        let box = stub(answer: false)
        XCTAssertEqual(doc.requestSlimeMode(layerID, to: .directDrop), .applied)
        XCTAssertEqual(doc.requestSlimeTiming(layerID, to: .fixedInterval), .applied)
        for _ in 0..<15 {
            try await settle()
            try await Task.sleep(for: .milliseconds(80))
        }
        var (_, editor) = try type("dropInterval", "1")
        confirm(editor)
        try await settle()
        XCTAssertEqual(configuration.dropInterval, 1)
        XCTAssertEqual(configuration.speed, 1)
        XCTAssertEqual(configuration.intervalVariation, 0)
        // Case 1: mode.
        XCTAssertEqual(doc.requestSlimeMode(layerID, to: .hangingThread), .handled)
        try await waitIdle()
        XCTAssertEqual(box.prompts.count, 1)
        // Case 2: timing, with the interval stored while automatic.
        XCTAssertEqual(doc.requestSlimeTiming(layerID, to: .automaticCycle), .applied)
        XCTAssertEqual(doc.requestSlimeMode(layerID, to: .hangingThread), .applied)
        XCTAssertEqual(doc.requestSlimeTiming(layerID, to: .fixedInterval), .handled)
        try await waitIdle()
        XCTAssertEqual(box.prompts.count, 2)
        XCTAssertEqual(box.prompts[1].rows[1].new, WSSEditorDocument.adjustmentNumber(4.721))
        // Case 3 and 4: nothing helps below 3600 s.
        XCTAssertEqual(doc.requestSlimeMode(layerID, to: .directDrop), .applied)
        XCTAssertEqual(doc.requestSlimeTiming(layerID, to: .fixedInterval), .applied)
        for _ in 0..<15 {
            try await settle()
            try await Task.sleep(for: .milliseconds(80))
        }
        (_, editor) = try type("dropInterval", "3600")
        confirm(editor)
        try await settle()
        (_, editor) = try type("speed", "0,0013")
        confirm(editor)
        try await settle()
        XCTAssertEqual(configuration.speed, 0.0013)
        XCTAssertEqual(doc.requestSlimeMode(layerID, to: .hangingThread), .handled)
        try await waitFor { self.doc.fieldNotice?.field == WSSSlimeText.text("mode") }
        XCTAssertEqual(box.prompts.count, 2)
        XCTAssertEqual(doc.requestSlimeTiming(layerID, to: .automaticCycle), .applied)
        XCTAssertNil(doc.fieldNotice)
        XCTAssertEqual(doc.requestSlimeMode(layerID, to: .hangingThread), .applied)
        XCTAssertEqual(doc.requestSlimeTiming(layerID, to: .fixedInterval), .handled)
        try await waitFor { self.doc.fieldNotice?.field == WSSSlimeText.text("timing") }
        XCTAssertEqual(box.prompts.count, 2)
    }

    func testChoiceTextsExistInGermanAndEnglish() {
        for key in [
            "editor.dependent.explanationChoice", "editor.dependent.yourChoice",
            "editor.slime.choiceRefused",
        ] {
            let german = Localization.string(key: key, language: "de")
            let english = Localization.string(key: key, language: "en")
            XCTAssertNotEqual(german, key)
            XCTAssertNotEqual(english, key)
            XCTAssertNotEqual(german, english)
            XCTAssertEqual(
                german.components(separatedBy: "%").count,
                english.components(separatedBy: "%").count)
        }
    }

    // MARK: Adaptive display of small values

    private let german = Locale(identifier: "de_DE")
    private func shown(_ value: Float, _ digits: Int?) -> String {
        WSSParameterNumberPresentation(maximumFractionDigits: digits, locale: german)
            .display(value)
    }

    func testOrdinaryValuesStayCompactAndSmallOnesKeepTheirDigits() {
        for digits in [1, 2, 3] {
            XCTAssertEqual(shown(1, digits), "1")
            XCTAssertEqual(shown(0.5, digits), "0,5")
            XCTAssertEqual(shown(100, digits), "100")
            XCTAssertEqual(shown(0.1 + 0.2, digits), digits == 1 ? "0,3" : "0,3")
        }
        XCTAssertEqual(shown(33.333332, 3), "33,333")
        XCTAssertEqual(shown(33.333332, 2), "33,33")
        XCTAssertEqual(shown(33.333332, 1), "33,3")
        // Small values keep three significant digits, whatever is configured.
        for digits in [1, 2, 3] {
            XCTAssertEqual(shown(0.0014, digits), "0,0014")
            XCTAssertEqual(shown(0.0004, digits), "0,0004")
            XCTAssertEqual(shown(0.05, digits), "0,05")
        }
        XCTAssertEqual(shown(0.00123456, 3), "0,00123")
        XCTAssertEqual(shown(0.012345, 2), "0,0123")
        XCTAssertEqual(shown(0.8335735, 2), "0,83", "from 0,1 up the configured digits")
        XCTAssertEqual(shown(0, 3), "0")
        XCTAssertEqual(shown(-0.0014, 3), "-0,0014")
        // Whole-number fields and fields without a limit are untouched.
        XCTAssertEqual(shown(5, 0), "5")
        XCTAssertEqual(shown(0.0014, 0), "0")
        XCTAssertEqual(shown(0.0014, nil), String(Float(0.0014)))
    }

    func testRemainingLimitsOfTheSevenDecimalCap() {
        XCTAssertEqual(shown(0.0000123, 3), "0,0000123")
        // Less than three significant digits, but still a nonzero text.
        XCTAssertEqual(shown(0.00000123, 3), "0,0000012")
        // Below five hundred-thousandths of a millionth the text is a plain zero.
        XCTAssertEqual(shown(0.00000004, 3), "0")
    }

    func testAcceptedSmallValueIsShownExactlyAndKeptAcrossFocusAndUndo() async throws {
        try doc.changeSlime(layerID, name: "setup") { $0.configuration.dropInterval = 3600 }
        let (input, editor) = try type("speed", "0,0014")
        confirm(editor)
        try await settle()
        XCTAssertEqual(configuration.speed, 0.0014)
        let expected = "0" + (Locale.current.decimalSeparator ?? ".") + "0014"
        XCTAssertEqual(input.stringValue, expected)
        let before = doc.state.workingModel
        // Focusing and confirming without typing changes nothing.
        XCTAssertTrue(window.makeFirstResponder(input))
        confirm(try XCTUnwrap(input.currentEditor() as? NSTextView))
        try await settle()
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertEqual(input.stringValue, expected)
        doc.undoManager.undo()
        try await settle()
        XCTAssertEqual(configuration.speed, 1)
        doc.undoManager.redo()
        try await settle()
        XCTAssertEqual(configuration.speed, 0.0014)
        XCTAssertEqual(try field("speed").stringValue, expected)
    }

    func testTypedEntryEqualToTheRoundedTextStillReplacesTheExactValue() async throws {
        // The model holds more digits than the field shows.
        try doc.changeSlime(layerID, name: "setup") {
            $0.configuration.timing = .automaticCycle
            $0.configuration.speed = 0.00123456
        }
        for _ in 0..<15 {
            try await settle()
            try await Task.sleep(for: .milliseconds(80))
        }
        doc.undoManager.removeAllActions()
        let input = try field("speed")
        XCTAssertEqual(input.stringValue, "0" + (Locale.current.decimalSeparator ?? ".") + "00123")
        // Only focusing and confirming: the exact value stays and no undo step appears.
        XCTAssertTrue(window.makeFirstResponder(input))
        confirm(try XCTUnwrap(input.currentEditor() as? NSTextView))
        try await settle()
        XCTAssertEqual(configuration.speed, 0.00123456)
        XCTAssertFalse(doc.undoManager.canUndo)
        // A deliberate entry of the shown text is an entry.
        let (_, editor) = try type("speed", "0,00123")
        confirm(editor)
        try await settle()
        XCTAssertEqual(configuration.speed, 0.00123)
        XCTAssertTrue(doc.undoManager.canUndo)
    }

    func testWholeNumberFieldIsUnchanged() async throws {
        try doc.changeSlime(layerID, name: "setup") {
            $0.configuration.mode = .directDrop
            $0.configuration.spawnRegion = .rectangle
        }
        for _ in 0..<15 {
            try await settle()
            try await Task.sleep(for: .milliseconds(80))
        }
        let (input, editor) = try type("formations", "3")
        confirm(editor)
        try await settle()
        XCTAssertEqual(input.stringValue, "3")
        XCTAssertEqual(configuration.formations, 3)
    }

    private func budgetDropsText(layer: String) -> String {
        String(
            format: Localization.string(key: "editor.slime.budgetDrops"), locale: .current, layer)
    }

    // MARK: Hint texts

    func testGreyMinimumHintIsNeutralInBothLanguages() {
        let hanging = WSSSlimeTimingError.minimum(4.721)
        XCTAssertEqual(
            hanging.hint(language: "de"), "Aktuell zulässiges Mindestintervall: 4,721 s")
        XCTAssertEqual(
            hanging.hint(language: "en"), "Currently allowed minimum interval: 4.721 s")
        XCTAssertEqual(
            WSSSlimeTimingError.flowMinimum(6.309).hint(language: "de"),
            "Aktuell zulässiges Mindestintervall: 6,309 s")
        // The refusal reasons keep their wording and the unavailable case its own text.
        XCTAssertEqual(
            WSSSlimeTimingError.minimum(5000).hint(language: "de"),
            WSSSlimeTimingError.minimum(5000).localized(language: "de"))
        XCTAssertTrue(
            WSSSlimeTimingError.minimum(4.721).localized(language: "de").contains("mindestens"))
    }

    func testRefusedValueNeverLeavesTheFieldUnexplainedAfterFocusMoves() async throws {
        let (_, editor) = try type("dropInterval", "2")
        confirm(editor)
        try await settle()
        try await waitFor { self.doc.fieldNotice != nil }
        _ = window.makeFirstResponder(try field("speed"))
        _ = window.makeFirstResponder(nil)
        XCTAssertNotNil(doc.fieldNotice, "a focus change does not hide the reason")
        XCTAssertEqual(try field("dropInterval").stringValue, "7")
    }

    // MARK: Localization

    func testTextsExistInGermanAndEnglish() {
        for key in [
            "editor.dependent.title", "editor.dependent.explanationInterval",
            "editor.dependent.yourEntry", "editor.dependent.adjusted", "editor.dependent.apply",
            "editor.dependent.stale", "editor.dependent.notApplied", "editor.slime.fieldRefused",
            "editor.slime.intervalMinimumHint", "editor.slime.intervalTooShort",
        ] {
            let german = Localization.string(key: key, language: "de")
            let english = Localization.string(key: key, language: "en")
            XCTAssertNotEqual(german, key, key)
            XCTAssertNotEqual(english, key, key)
            XCTAssertNotEqual(german, english, key)
            XCTAssertEqual(
                german.components(separatedBy: "%").count,
                english.components(separatedBy: "%").count,
                "placeholders of \(key)")
        }
        XCTAssertEqual(
            Localization.string(key: "editor.dependent.apply", language: "de"),
            "Beide Änderungen übernehmen")
        XCTAssertEqual(
            Localization.string(key: "editor.dependent.apply", language: "en"),
            "Apply Both Changes")
    }
}
