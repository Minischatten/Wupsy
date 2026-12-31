import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

/// The two logarithmic speed sliders (Music Notes and Fog) run without step marks
/// and keep the resolution, steps and undo behaviour of the former stepped slider.
@MainActor final class WSSFineSliderTests: XCTestCase {
    private enum Kind: CaseIterable { case musicNotes, fog }

    private var restore: [() -> Void] = []

    override func setUp() async throws { _ = NSApplication.shared }
    override func tearDown() async throws {
        for undo in restore.reversed() { undo() }
        restore = []
    }

    /// The test process is never the active app, and the system setting must not decide
    /// about the result (as in `WSSEditorKeyboardNavigationTests`).
    private func answerTrue(_ type: AnyClass, _ name: String) throws {
        let method = try XCTUnwrap(
            class_getInstanceMethod(type, NSSelectorFromString(name)), "\(name) is missing")
        let old = method_getImplementation(method)
        let block: @convention(block) (AnyObject) -> Bool = { _ in true }
        method_setImplementation(method, imp_implementationWithBlock(block))
        restore.append { method_setImplementation(method, old) }
    }

    private struct Editor {
        let fixtures: WSSEditorLivePreviewTests
        let document: WSSEditorDocument
        let controller: WSSEditorWindowController
        let layer: WSSLayerID
        let kind: Kind
        @MainActor var window: NSWindow { controller.window! }
        @MainActor var speed: Double {
            kind == .musicNotes
                ? Double(document.musicNotesLayer(layer)!.notes.speed)
                : document.fogLayer(layer)!.fog.driftSpeed
        }
        @MainActor var maximum: Double {
            kind == .musicNotes
                ? Double(WSSMusicNotesLayer.speedRange.upperBound)
                : WSSFogConfiguration.driftSpeedLimit(in: document.fogSpeedDirection(layer))
        }
        // The unchanged logarithmic mapping, written out independently of the views.
        @MainActor func position(of speed: Double) -> Double {
            log1p(speed / 0.1) / log1p(maximum / 0.1)
        }
        @MainActor func speed(at position: Double) -> Double {
            let value = 0.1 * expm1(position * log1p(maximum / 0.1))
            return kind == .musicNotes ? Double(min(Float(maximum), Float(value))) : value
        }
        @MainActor func setSpeed(_ value: Double) throws {
            if kind == .musicNotes {
                try document.changeMusicNotes(layer, name: "Speed") { $0.speed = Float(value) }
            } else {
                try document.setFogNumericSpeed(value, layer: layer)
            }
        }
        @MainActor var speedTitle: String {
            kind == .musicNotes ? WSSMusicNotesText.text("speed") : WSSFogText.text("speed")
        }
    }

    private func withEditor(_ kind: Kind, _ body: (Editor) async throws -> Void) async throws {
        let fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
        let project = try await fixtures.project(
            kind == .musicNotes ? "WSS-Music-Notes-Paths" : "WSS-Flow-v1")
        let document = WSSEditorDocument(project: project)
        let layer: WSSLayerID
        if kind == .musicNotes {
            layer = document.identity.layers[0].id
            document.select(.layer(layer))
        } else {
            try document.addFog()
            layer = try XCTUnwrap(document.selection?.layer)
        }
        await document.waitForPreview()
        document.undoManager.removeAllActions()
        let controller = WSSEditorWindowController(document: document, onClose: {})
        controller.showWindow(nil)
        controller.window?.setContentSize(NSSize(width: 1400, height: 950))
        controller.window?.makeKeyAndOrderFront(nil)
        let editor = Editor(
            fixtures: fixtures, document: document, controller: controller, layer: layer,
            kind: kind)
        var failure: Error?
        do {
            try await settle()
            try await body(editor)
        } catch { failure = error }
        // The document first: a changed document would otherwise keep the window
        // open, waiting for a save decision that never comes.
        document.close()
        controller.close()
        XCTAssertFalse(controller.window?.isVisible ?? false, "the editor window stays visible")
        await document.waitForDraftCleanup()
        try await fixtures.tearDown()
        if let failure { throw failure }
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(400)) }

    private func waitUntil(
        _ message: String, file: StaticString = #filePath, line: UInt = #line,
        _ condition: () -> Bool
    ) async throws {
        for _ in 0..<300 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail(message, file: file, line: line)
    }

    private func value(_ object: NSObject, _ key: String) -> Any? {
        object.responds(to: Selector((key))) ? object.value(forKey: key) : nil
    }

    /// The fine slider is the only 0...1 slider labelled with the title. Its
    /// accessibility element is the representation with the single step.
    private func slider(_ editor: Editor, titled title: String) throws -> NSObject {
        func find(_ any: Any, _ depth: Int) -> [NSObject] {
            guard depth < 40, let object = any as? NSObject else { return [] }
            if value(object, "accessibilityRole") as? String == "AXSlider" { return [object] }
            guard object.responds(to: #selector(NSAccessibilityProtocol.accessibilityChildren)),
                let children = object.value(forKey: "accessibilityChildren") as? [Any]
            else { return [] }
            return children.flatMap { find($0, depth + 1) }
        }
        let matches = find(editor.window.contentView!, 0).filter {
            [title, title + " (px)"].contains(value($0, "accessibilityLabel") as? String)
                && (value($0, "accessibilityMaxValue") as? NSNumber)?.doubleValue == 1
                && (value($0, "accessibilityMinValue") as? NSNumber)?.doubleValue == 0
        }
        XCTAssertEqual(matches.count, 1, title)
        return try XCTUnwrap(matches.first)
    }
    private func speedSlider(_ editor: Editor) throws -> NSObject {
        try slider(editor, titled: editor.speedTitle)
    }

    private func shownPosition(_ editor: Editor, titled title: String) throws -> Double {
        try XCTUnwrap(
            value(slider(editor, titled: title), "accessibilityValue") as? NSNumber
        ).doubleValue
    }
    private func shownPosition(_ editor: Editor) throws -> Double {
        try shownPosition(editor, titled: editor.speedTitle)
    }

    /// The number of steps, not only the state at the end: one Undo for everything also ends there.
    private func undoAll(_ manager: UndoManager) -> Int {
        var count = 0
        while manager.canUndo {
            manager.undo()
            count += 1
        }
        return count
    }

    private func adjust(_ editor: Editor, up: Bool) async throws {
        try await waitUntil("slider does not show the model") {
            (try? shownPosition(editor)).map {
                abs($0 - min(1, editor.position(of: editor.speed))) < 1e-6
            } == true
        }
        _ = try speedSlider(editor).perform(
            Selector((up ? "accessibilityPerformIncrement" : "accessibilityPerformDecrement")))
        try await settle()
    }

    private func previewSpeed(_ editor: Editor) throws -> Double {
        let index = try XCTUnwrap(
            editor.document.identity.layers.firstIndex { $0.id == editor.layer })
        switch editor.document.previewResources.scene.layers[index] {
        case .fog(let fog): return fog.fog.driftSpeed
        case .musicNotes(let notes): return Double(notes.notes.speed)
        default: break
        }
        throw WSSDocumentError.invalid("no speed layer in the preview")
    }

    func testPositionGrid() {
        XCTAssertEqual(WSSFineSliderPosition.snapped(0.8668925265451136), 0.867)
        XCTAssertEqual(WSSFineSliderPosition.snapped(0.8664999), 0.866)
        XCTAssertEqual(WSSFineSliderPosition.snapped(-0.2), 0)
        XCTAssertEqual(WSSFineSliderPosition.snapped(1.2), 1)
        XCTAssertEqual(WSSFineSliderPosition.snapped(0), 0)
        XCTAssertEqual(WSSFineSliderPosition.snapped(1), 1)
        // Off the grid a step lands on the grid; on the grid it is exactly 0.001.
        XCTAssertEqual(WSSFineSliderPosition.stepped(0.8668925265451136, up: true), 0.868)
        XCTAssertEqual(WSSFineSliderPosition.stepped(0.868, up: true), 0.869)
        XCTAssertEqual(WSSFineSliderPosition.stepped(0.869, up: false), 0.868)
        XCTAssertEqual(WSSFineSliderPosition.stepped(0.5194837135910079, up: true), 0.52)
        XCTAssertEqual(WSSFineSliderPosition.stepped(0, up: false), 0)
        XCTAssertEqual(WSSFineSliderPosition.stepped(1, up: true), 1)
        for index in 0...1000 {
            let position = Double(index) / 1000
            XCTAssertEqual(WSSFineSliderPosition.snapped(position), position)
        }
    }

    func testShowingTheInspectorNeverRoundsAStoredSpeed() async throws {
        for kind in Kind.allCases {
            try await withEditor(kind) { editor in
                try editor.setSpeed(2.0123)
                await editor.document.waitForPreview()
                editor.document.undoManager.removeAllActions()
                let model = editor.document.state.workingModel
                let revision = editor.document.state.workingRevision
                // Rebuild the inspector for the stored off-grid value.
                editor.document.select(.layer(editor.document.identity.layers[0].id))
                editor.document.select(.layer(editor.layer))
                try await settle()
                try await settle()
                XCTAssertEqual(
                    try shownPosition(editor), editor.position(of: editor.speed), accuracy: 1e-9)
                XCTAssertEqual(editor.document.state.workingModel, model)
                XCTAssertEqual(editor.document.state.workingRevision, revision)
                XCTAssertFalse(editor.document.undoManager.canUndo)
            }
        }
    }

    func testAccessibilityStepsMappingUndoRedoAndPreviews() async throws {
        enableEnhancedUserInterface()
        for kind in Kind.allCases {
            try await withEditor(kind) { editor in
                let document = editor.document
                try editor.setSpeed(2)
                await document.waitForPreview()
                document.undoManager.removeAllActions()
                try await settle()
                let original = editor.speed
                var position = editor.position(of: original)
                var history = [original]
                for up in [true, true, false] {
                    position = WSSFineSliderPosition.stepped(position, up: up)
                    try await adjust(editor, up: up)
                    XCTAssertEqual(editor.speed, editor.speed(at: position), accuracy: 1e-5)
                    history.append(editor.speed)
                }
                XCTAssertEqual(
                    editor.position(of: history[2]) - editor.position(of: history[1]), 0.001,
                    accuracy: 1e-6)
                await document.waitForPreview()
                XCTAssertTrue(document.previewIsCurrent)
                XCTAssertEqual(
                    document.canvasModel, WSSStaticComposition.model(document.state.workingModel))
                XCTAssertEqual(try previewSpeed(editor), editor.speed, accuracy: 1e-5)
                // One undo step per adjustment.
                for expected in history.dropLast().reversed() {
                    XCTAssertTrue(document.undoManager.canUndo)
                    document.undoManager.undo()
                    XCTAssertEqual(editor.speed, expected)
                }
                XCTAssertFalse(document.undoManager.canUndo)
                for expected in history.dropFirst() {
                    document.undoManager.redo()
                    XCTAssertEqual(editor.speed, expected)
                }
                XCTAssertFalse(document.undoManager.canRedo)
            }
        }
    }

    func testAccessibilityStepsStopAtBothLimits() async throws {
        enableEnhancedUserInterface()
        for kind in Kind.allCases {
            try await withEditor(kind) { editor in
                for (limit, up) in [(editor.maximum, true), (0, false)] {
                    try editor.setSpeed(limit)
                    await editor.document.waitForPreview()
                    editor.document.undoManager.removeAllActions()
                    try await settle()
                    let stored = editor.speed
                    try await adjust(editor, up: up)
                    XCTAssertEqual(editor.speed, stored, accuracy: 1e-9)
                    XCTAssertFalse(editor.document.undoManager.canUndo)
                    try await adjust(editor, up: !up)
                    XCTAssertEqual(
                        editor.speed, editor.speed(at: up ? 0.999 : 0.001), accuracy: 1e-5)
                }
            }
        }
    }

    func testNumericFieldsBesideTheSlidersKeepDraftsAndCommit() async throws {
        for kind in Kind.allCases {
            try await withEditor(kind) { editor in
                @MainActor func fields(_ view: NSView) -> [NSTextField] {
                    if let field = view as? NSTextField,
                        field.delegate is WSSParameterTextField.Coordinator
                    {
                        return [field]
                    }
                    return view.subviews.flatMap(fields)
                }
                let titles =
                    kind == .musicNotes
                    ? [WSSMusicNotesText.text("count"), editor.speedTitle]
                    : [WSSFogText.text("density"), editor.speedTitle]
                for (title, text) in zip(titles, ["7", "3"]) {
                    let input = try XCTUnwrap(
                        fields(editor.window.contentView!).first {
                            $0.accessibilityLabel()?.hasPrefix(title) == true
                        }, title)
                    XCTAssertTrue(editor.window.makeFirstResponder(input))
                    try await settle()
                    let text = title == WSSFogText.text("density") ? "0" : text
                    let field = try XCTUnwrap(input.currentEditor() as? NSTextView)
                    let model = editor.document.state.workingModel
                    field.selectAll(nil)
                    field.deleteBackward(nil)
                    try await settle()
                    XCTAssertEqual(field.string, "")
                    XCTAssertEqual(editor.document.state.workingModel, model)
                    field.insertText(text, replacementRange: field.selectedRange())
                    try await settle()
                    XCTAssertEqual(field.string, text)
                    XCTAssertEqual(editor.document.state.workingModel, model)
                    field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
                    try await settle()
                    XCTAssertNotEqual(editor.document.state.workingModel, model, title)
                }
                XCTAssertEqual(editor.speed, 3, accuracy: 1e-6)
                XCTAssertEqual(
                    try shownPosition(editor), editor.position(of: 3), accuracy: 1e-6)
            }
        }
    }

    /// The keys go through the window to the control with the focus, which Tab reaches
    /// from the number field above the slider.
    func testArrowKeysMoveOneStep() async throws {
        enableEnhancedUserInterface()
        try answerTrue(NSApplication.self, "isActive")
        try answerTrue(NSApplication.self, "isFullKeyboardAccessEnabled")
        try answerTrue(NSWindow.self, "isKeyWindow")
        try answerTrue(NSWindow.self, "_allowsAnyValidResponder")
        for kind in Kind.allCases {
            try await withEditor(kind) { editor in
                let window = editor.window
                try editor.setSpeed(2)
                try await settle()
                @MainActor func fields(_ view: NSView) -> [NSTextField] {
                    if let field = view as? NSTextField,
                        field.delegate is WSSParameterTextField.Coordinator
                    {
                        return [field]
                    }
                    return view.subviews.flatMap(fields)
                }
                let after = try XCTUnwrap(
                    fields(window.contentView!).first {
                        $0.accessibilityLabel()?.hasPrefix(editor.speedTitle) == true
                    })
                XCTAssertTrue(window.makeFirstResponder(after))
                @MainActor func key(
                    _ code: UInt16, _ character: String, _ flags: NSEvent.ModifierFlags
                )
                    async throws
                {
                    let event = try XCTUnwrap(
                        NSEvent.keyEvent(
                            with: .keyDown, location: .zero, modifierFlags: flags,
                            timestamp: ProcessInfo.processInfo.systemUptime,
                            windowNumber: window.windowNumber, context: nil, characters: character,
                            charactersIgnoringModifiers: character, isARepeat: false, keyCode: code)
                    )
                    window.sendEvent(event)
                    try await settle()
                }
                try await key(48, "\t", [])
                let focus = try XCTUnwrap(window.firstResponder as? NSView)
                let focusFrame = window.convertToScreen(focus.convert(focus.bounds, to: nil))
                let slider = try XCTUnwrap(
                    value(speedSlider(editor), "accessibilityFrame") as? NSValue
                ).rectValue
                XCTAssertTrue(
                    abs(focusFrame.midX - slider.midX) < 3 && abs(focusFrame.midY - slider.midY) < 3
                        && abs(focusFrame.width - slider.width) < 6,
                    "Tab reached \(type(of: focus)) \(focusFrame), slider \(slider)")
                let log = RuntimeWarningLog()
                editor.document.undoManager.removeAllActions()
                var position = editor.position(of: editor.speed)
                var before = editor.speed
                for (code, character, up): (UInt16, String, Bool) in [
                    (124, "\u{f703}", true), (126, "\u{f700}", true),
                    (123, "\u{f702}", false), (125, "\u{f701}", false),
                ] {
                    position = WSSFineSliderPosition.stepped(position, up: up)
                    before = editor.speed
                    try await key(code, character, [.numericPad, .function])
                    XCTAssertEqual(editor.speed, editor.speed(at: position), accuracy: 1e-5)
                    XCTAssertEqual(editor.speed > before, up, "\(before) \(editor.speed)")
                    XCTAssertNotEqual(editor.speed, before)
                }
                let end = editor.speed
                editor.document.undoManager.undo()
                XCTAssertEqual(editor.speed, before)
                editor.document.undoManager.redo()
                XCTAssertEqual(editor.speed, end)
                XCTAssertEqual(try log.warnings(), [])
            }
        }
    }

    // MARK: Arrow keys without a pause

    private func number(
        _ editor: Editor, titled title: String
    ) throws -> NSTextField {
        @MainActor func fields(_ view: NSView) -> [NSTextField] {
            if let field = view as? NSTextField,
                field.delegate is WSSParameterTextField.Coordinator
            {
                return [field]
            }
            return view.subviews.flatMap(fields)
        }
        return try XCTUnwrap(
            fields(editor.window.contentView!).first {
                $0.accessibilityLabel()?.hasPrefix(title) == true
            }, title)
    }

    private func press(
        _ code: UInt16, _ character: String, _ window: NSWindow, isRepeat: Bool = false
    ) throws {
        window.sendEvent(
            try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero,
                    modifierFlags: code == 48 ? [] : [.numericPad, .function],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, characters: character,
                    charactersIgnoringModifiers: character, isARepeat: isRepeat, keyCode: code)))
    }
    private func arrow(_ up: Bool, _ window: NSWindow, isRepeat: Bool = false) throws {
        try press(up ? 124 : 123, up ? "\u{f703}" : "\u{f702}", window, isRepeat: isRepeat)
    }

    /// Tab reaches the slider from its number field, as in `testArrowKeysMoveOneStep`.
    private func focusSlider(_ editor: Editor, _ title: String) async throws -> NSTextField {
        let field = try number(editor, titled: title)
        XCTAssertTrue(editor.window.makeFirstResponder(field))
        try press(48, "\t", editor.window)
        try await settle()
        XCTAssertFalse(editor.window.firstResponder is NSText, title)
        editor.document.undoManager.removeAllActions()
        return field
    }

    private func answerForKeys() throws {
        enableEnhancedUserInterface()
        try answerTrue(NSApplication.self, "isActive")
        try answerTrue(NSApplication.self, "isFullKeyboardAccessEnabled")
        try answerTrue(NSWindow.self, "isKeyWindow")
        try answerTrue(NSWindow.self, "_allowsAnyValidResponder")
    }

    /// Every key that the slider takes is one step, also when the next key is there before the
    /// inspector is drawn again. The model has the step when the event is handled, and nothing
    /// is published during a view update.
    func testEveryArrowKeyIsOneStepWithoutAPause() async throws {
        try answerForKeys()
        for kind in Kind.allCases {
            try await withEditor(kind) { editor in
                try editor.setSpeed(2)
                try await settle()
                let field = try await focusSlider(editor, editor.speedTitle)
                let log = RuntimeWarningLog()
                let manager = editor.document.undoManager
                let original = editor.speed
                var position = editor.position(of: original)
                let sequences: [[Bool]] = [
                    Array(repeating: true, count: 40), Array(repeating: false, count: 25),
                    [true, false, true, true, false, false, true, false, true, true],
                ]
                for (index, steps) in sequences.enumerated() {
                    for (number, up) in steps.enumerated() {
                        position = WSSFineSliderPosition.stepped(position, up: up)
                        // The second sequence is a held key.
                        try arrow(up, editor.window, isRepeat: index == 1 && number > 0)
                        XCTAssertEqual(
                            editor.speed, editor.speed(at: position), accuracy: 1e-5,
                            "\(kind) sequence \(index) key \(number)")
                    }
                    try await settle()
                    XCTAssertEqual(editor.speed, editor.speed(at: position), accuracy: 1e-5)
                    XCTAssertEqual(
                        try shownPosition(editor), editor.position(of: editor.speed), accuracy: 1e-6
                    )
                    let coordinator = try XCTUnwrap(
                        field.delegate as? WSSParameterTextField.Coordinator)
                    XCTAssertFalse(coordinator.hasDraft(in: field))
                    XCTAssertEqual(
                        Double(coordinator.parent.value), editor.speed, accuracy: 1e-5)
                }
                let end = editor.speed
                XCTAssertEqual(undoAll(manager), sequences.joined().count)
                XCTAssertEqual(editor.speed, original)
                while manager.canRedo { manager.redo() }
                XCTAssertEqual(editor.speed, end)
                XCTAssertEqual(try log.warnings(), [])
            }
        }
    }

    /// A key directly after Undo starts at the restored value, and keys at a limit change nothing.
    func testArrowKeysStartAtTheCurrentValueAndStopAtBothLimits() async throws {
        try answerForKeys()
        for kind in Kind.allCases {
            try await withEditor(kind) { editor in
                try editor.setSpeed(2)
                try await settle()
                _ = try await focusSlider(editor, editor.speedTitle)
                let log = RuntimeWarningLog()
                let manager = editor.document.undoManager
                let original = editor.speed
                for _ in 0..<5 { try arrow(true, editor.window) }
                while manager.canUndo { manager.undo() }
                XCTAssertEqual(editor.speed, original)
                try arrow(true, editor.window)
                XCTAssertEqual(
                    editor.speed,
                    editor.speed(
                        at: WSSFineSliderPosition.stepped(editor.position(of: original), up: true)),
                    accuracy: 1e-5)
                for up in [true, false] {
                    try editor.setSpeed(editor.speed(at: up ? 0.998 : 0.002))
                    for _ in 0..<5 { try arrow(up, editor.window) }
                    XCTAssertEqual(editor.speed, up ? editor.maximum : 0, accuracy: 1e-5)
                    // Keys beyond the limit are not saved up.
                    try arrow(!up, editor.window)
                    XCTAssertEqual(
                        editor.speed, editor.speed(at: up ? 0.999 : 0.001), accuracy: 1e-5)
                }
                XCTAssertEqual(try log.warnings(), [])
            }
        }
    }

    /// Nothing is left to do after the event, so a later focus, layer or document never changes.
    func testArrowKeysChangeNothingAfterAFocusChangeOrClosing() async throws {
        try answerForKeys()
        for kind in Kind.allCases {
            try await withEditor(kind) { editor in
                let document = editor.document
                try editor.setSpeed(2)
                try await settle()
                let field = try await focusSlider(editor, editor.speedTitle)
                let log = RuntimeWarningLog()
                var position = editor.position(of: editor.speed)
                for _ in 0..<3 {
                    position = WSSFineSliderPosition.stepped(position, up: true)
                    try arrow(true, editor.window)
                }
                XCTAssertTrue(editor.window.makeFirstResponder(field))
                XCTAssertEqual(editor.speed, editor.speed(at: position), accuracy: 1e-5)
                var model = document.state.workingModel
                try await settle()
                XCTAssertEqual(document.state.workingModel, model)

                _ = try await focusSlider(editor, editor.speedTitle)
                try arrow(true, editor.window)
                model = document.state.workingModel
                // The slider is gone before the next key.
                document.select(nil)
                try arrow(true, editor.window)
                try await settle()
                XCTAssertEqual(document.state.workingModel, model)

                document.select(.layer(editor.layer))
                try await settle()
                _ = try await focusSlider(editor, editor.speedTitle)
                try arrow(true, editor.window)
                XCTAssertNotEqual(document.state.workingModel, model)
                model = document.state.workingModel
                document.close()
                try arrow(true, editor.window)
                try await settle()
                XCTAssertEqual(document.state.workingModel, model)
                XCTAssertEqual(try log.warnings(), [])
            }
        }
    }

    // MARK: The other inspectors with this slider

    private struct Parameter {
        let title: String
        let range: ClosedRange<Double>
        /// Away from the limit at which the default value may be.
        let up: Bool
        let value: @MainActor (WSSEditorDocument, WSSLayerID) -> Double?
        func position(of value: Double) -> Double {
            (value - range.lowerBound) / (range.upperBound - range.lowerBound)
        }
    }
    private static let otherInspectors: [(WSSLayerAddition, [Parameter])] = [
        (
            .bubbles,
            [
                Parameter(
                    title: WSSBubblesText.text("slots"),
                    range: Double(
                        WSSBubblesConfiguration.slotRange.lowerBound)...Double(
                            WSSBubblesConfiguration.slotRange.upperBound), up: true
                ) { ($0.bubblesLayer($1)?.bubbles.slots).map(Double.init) },
                Parameter(title: WSSBubblesText.text("opacity"), range: 0...1, up: false) {
                    $0.bubblesLayer($1)?.bubbles.opacity
                },
            ]
        ),
        (
            .particles,
            [
                Parameter(title: WSSParticlesText.text("radius"), range: 0...200, up: true) {
                    guard case .point(_, let radius)? = $0.particlesLayer($1)?.source else {
                        return nil
                    }
                    return Double(radius)
                }
            ]
        ),
        (
            .text,
            [
                Parameter(title: WSSTextParameter.tracking.title, range: -20...100, up: false) {
                    ($0.textLayer($1)?.text.tracking).map { $0 * 100 }
                }
            ]
        ),
    ]

    private func forEachOtherInspector(
        _ body: (Editor, WSSLayerID, Parameter) async throws -> Void
    ) async throws {
        for (addition, parameters) in Self.otherInspectors {
            try await withOtherInspector(addition) { editor, layer in
                for parameter in parameters { try await body(editor, layer, parameter) }
            }
        }
    }

    private func withOtherInspector(
        _ addition: WSSLayerAddition, _ body: (Editor, WSSLayerID) async throws -> Void
    ) async throws {
        try await withEditor(.fog) { editor in
            let document = editor.document
            try document.addLayerFromMenu(addition)
            let layer = try XCTUnwrap(document.selection?.layer)
            if addition == .particles {
                try document.changeParticles(layer, name: "") {
                    $0.source = .point(center: SIMD2(100, 100), radius: 24)
                }
            }
            try await settle()
            await document.waitForPreview()
            try await body(editor, layer)
        }
    }

    /// The number field and the slider show the value of the model.
    private func checkShown(
        _ editor: Editor, _ layer: WSSLayerID, _ parameter: Parameter, _ field: NSTextField,
        _ context: String, line: UInt = #line
    ) async throws {
        let value = try XCTUnwrap(parameter.value(editor.document, layer), context, line: line)
        let coordinator = try XCTUnwrap(field.delegate as? WSSParameterTextField.Coordinator)
        try await waitUntil("\(parameter.title), \(context): not shown, model \(value)", line: line)
        {
            guard let position = try? shownPosition(editor, titled: parameter.title),
                let typed = Double(field.stringValue.replacingOccurrences(of: ",", with: "."))
            else { return false }
            return abs(position - parameter.position(of: value)) < 1e-5
                && abs(Double(coordinator.parent.value) - value) < 1e-4
                && abs(typed - value) < 0.0051
        }
    }

    private final class FrameCounter: NSObject {
        var count = 0
        @objc func count(_ link: CADisplayLink) { count += 1 }
    }

    /// The next step comes in a later frame of the window. SwiftUI reports two updates of an
    /// observed value within one frame, and this test is not about steps faster than that.
    /// The second signal is needed, because the first one can belong to the current frame.
    private func waitForNextFrame(_ editor: Editor, _ context: String, line: UInt) async throws {
        let frames = FrameCounter()
        let link = try XCTUnwrap(editor.window.contentView, context, line: line).displayLink(
            target: frames, selector: #selector(FrameCounter.count(_:)))
        link.add(to: .main, forMode: .common)
        defer { link.invalidate() }
        try await waitUntil("\(context): the window shows no new frame", line: line) {
            frames.count >= 2
        }
    }

    /// Takes back every step one by one and restores it. `models` has the state before the first
    /// step and after each one. They are not printed, a whole scene would hide the message.
    private func checkUndo(
        _ editor: Editor, _ layer: WSSLayerID, _ parameter: Parameter, _ field: NSTextField,
        _ models: [WSSSceneDocumentV1], _ context: String, line: UInt = #line
    ) async throws {
        let document = editor.document
        let manager = document.undoManager
        let last = models.count - 1
        func checkStep(_ step: String) async throws {
            try await checkShown(
                editor, layer, parameter, field, "\(context) \(step)", line: line)
            try await waitForNextFrame(
                editor, "\(parameter.title), \(context) \(step)", line: line)
        }
        try await waitForNextFrame(editor, "\(parameter.title), \(context)", line: line)
        // Only the last step, and exactly this one again.
        manager.undo()
        XCTAssertTrue(document.state.workingModel == models[last - 1], context, line: line)
        try await checkStep("undo")
        manager.redo()
        XCTAssertTrue(document.state.workingModel == models[last], context, line: line)
        try await checkStep("redo")
        for index in (0..<last).reversed() {
            XCTAssertTrue(manager.canUndo, "\(context) undo \(index)", line: line)
            manager.undo()
            XCTAssertTrue(
                document.state.workingModel == models[index], "\(context) undo \(index)", line: line
            )
            try await checkStep("undo \(index)")
        }
        XCTAssertFalse(manager.canUndo, context, line: line)
        for index in 1...last {
            XCTAssertTrue(manager.canRedo, "\(context) redo \(index)", line: line)
            manager.redo()
            XCTAssertTrue(
                document.state.workingModel == models[index], "\(context) redo \(index)", line: line
            )
            try await checkStep("redo \(index)")
        }
        XCTAssertFalse(manager.canRedo, context, line: line)
        XCTAssertEqual(undoAll(manager), last, context, line: line)
    }

    /// Every arrow key is a step of its own for Undo and Redo, also without a pause.
    func testEveryArrowKeyIsOneUndoInTheOtherInspectors() async throws {
        try answerForKeys()
        try await forEachOtherInspector { editor, layer, parameter in
            let document = editor.document
            let field = try await focusSlider(editor, parameter.title)
            let log = RuntimeWarningLog()
            var models = [document.state.workingModel]
            // The last keys are held.
            for (number, forward) in [true, true, true, false, true, true, true].enumerated() {
                try arrow(forward == parameter.up, editor.window, isRepeat: number > 4)
                XCTAssertNotEqual(
                    document.state.workingModel, models.last, "\(parameter.title) key \(number)")
                models.append(document.state.workingModel)
            }
            try await checkShown(editor, layer, parameter, field, "keys")
            try await checkUndo(editor, layer, parameter, field, models, "keys")
            XCTAssertEqual(try log.warnings(), [], parameter.title)
        }
    }

    /// The same for the single steps of VoiceOver and other assistive applications.
    func testEveryAccessibilityStepIsOneUndoInTheOtherInspectors() async throws {
        try answerForKeys()
        try await forEachOtherInspector { editor, layer, parameter in
            let document = editor.document
            let field = try await focusSlider(editor, parameter.title)
            let log = RuntimeWarningLog()
            var models = [document.state.workingModel]
            for forward in [true, true, false, true] {
                _ = try slider(editor, titled: parameter.title).perform(
                    Selector(
                        (forward == parameter.up
                            ? "accessibilityPerformIncrement" : "accessibilityPerformDecrement")))
                try await waitUntil("\(parameter.title): no step") {
                    document.state.workingModel != models.last
                }
                models.append(document.state.workingModel)
                try await checkShown(editor, layer, parameter, field, "accessibility")
            }
            try await checkUndo(editor, layer, parameter, field, models, "accessibility")
            XCTAssertEqual(try log.warnings(), [], parameter.title)
        }
    }

    private func replaceTracking(
        of slider: NSSlider, with drag: @escaping @MainActor () -> Void,
        while body: () throws -> Void
    ) throws {
        let selector = #selector(NSCell.trackMouse(with:in:of:untilMouseUp:))
        let method = try XCTUnwrap(
            class_getInstanceMethod(type(of: try XCTUnwrap(slider.cell)), selector))
        let old = method_getImplementation(method)
        let block: @convention(block) (AnyObject, NSEvent, NSRect, NSView, Bool) -> Bool = {
            _, _, _, _, _ in
            MainActor.assumeIsolated {
                // The start and the end that the loop reports.
                guard let cell = slider.cell else { return }
                _ = cell.startTracking(at: .zero, in: slider)
                drag()
                cell.stopTracking(last: .zero, current: .zero, in: slider, mouseIsUp: true)
            }
            return true
        }
        let replacement = imp_implementationWithBlock(block)
        method_setImplementation(method, replacement)
        defer {
            method_setImplementation(method, old)
            // Otherwise the runtime keeps the block, and with it the document of the drag.
            imp_removeBlock(replacement)
        }
        try body()
    }

    /// A whole drag with the mouse is one step, and a single step after it is another one.
    func testADragIsOneUndoInTheOtherInspectors() async throws {
        try answerForKeys()
        try await forEachOtherInspector { editor, layer, parameter in
            let document = editor.document
            let field = try await focusSlider(editor, parameter.title)
            let log = RuntimeWarningLog()
            let control = try slider(editor, titled: parameter.title)
            let frame = try XCTUnwrap((value(control, "accessibilityFrame") as? NSValue)?.rectValue)
            @MainActor func send(_ type: NSEvent.EventType, _ part: Double) throws {
                editor.window.sendEvent(
                    try XCTUnwrap(
                        NSEvent.mouseEvent(
                            with: type,
                            location: editor.window.convertPoint(
                                fromScreen: NSPoint(
                                    x: frame.minX + frame.width * part, y: frame.midY)),
                            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                            windowNumber: editor.window.windowNumber, context: nil,
                            eventNumber: 0, clickCount: 1, pressure: 1)))
            }
            let original = document.state.workingModel
            var previous = original
            let parts = [0.45, 0.6, 0.7, 0.5]
            let content = try XCTUnwrap(editor.window.contentView)
            let middle = editor.window.convertPoint(
                fromScreen: NSPoint(x: frame.midX, y: frame.midY))
            if let system = content.hitTest(content.superview!.convert(middle, from: nil))
                as? NSSlider
            {
                // Before macOS 27 this is an AppKit slider. It follows the mouse in a loop of its
                // own, which ends at once without a pressed button. Only that loop is replaced.
                var changes = 0
                try replaceTracking(of: system) {
                    for part in parts {
                        system.doubleValue = part
                        system.sendAction(system.action, to: system.target)
                        if document.state.workingModel != previous { changes += 1 }
                        previous = document.state.workingModel
                    }
                } while: {
                    try send(.leftMouseDown, 0.35)
                }
                XCTAssertEqual(changes, parts.count, parameter.title)
            } else {
                try send(.leftMouseDown, 0.35)
                for part in parts {
                    try send(.leftMouseDragged, part)
                    try await waitUntil("\(parameter.title): the drag to \(part) changes nothing") {
                        document.state.workingModel != previous
                    }
                    previous = document.state.workingModel
                    // SwiftUI skips observer calls if a frame gets several updates.
                    try await waitForNextFrame(
                        editor, "\(parameter.title), drag to \(part)", line: #line)
                }
                try send(.leftMouseUp, 0.5)
            }
            try await settle()
            let dragged = document.state.workingModel
            try await checkShown(editor, layer, parameter, field, "drag")
            _ = control.perform(#selector(NSAccessibilityProtocol.accessibilityPerformIncrement))
            try await waitUntil("\(parameter.title): no step") {
                document.state.workingModel != dragged
            }
            try await checkUndo(
                editor, layer, parameter, field,
                [original, dragged, document.state.workingModel], "drag")
            XCTAssertEqual(try log.warnings(), [], parameter.title)
        }
    }

    /// Every layer kind whose inspector has this slider. A closed editor must not keep its
    /// document, which would stay in memory with its textures until Wupsy quits.
    func testAClosedEditorReleasesItsDocumentWithEverySliderInspector() async throws {
        try answerForKeys()
        func check(
            _ name: String,
            _ open: (_ use: (Editor, String) async throws -> Void) async throws -> Void
        )
            async throws
        {
            for withKeys in [false, true] {
                weak var document: WSSEditorDocument?
                weak var controller: WSSEditorWindowController?
                try await open { editor, title in
                    document = editor.document
                    controller = editor.controller
                    // Without the slider the test would say nothing.
                    _ = try slider(editor, titled: title)
                    guard withKeys else { return }
                    _ = try await focusSlider(editor, title)
                    let model = editor.document.state.workingModel
                    try arrow(true, editor.window)
                    try arrow(false, editor.window)
                    try arrow(false, editor.window)
                    XCTAssertNotEqual(editor.document.state.workingModel, model, name)
                }
                let context = "\(name), \(withKeys ? "after arrow keys" : "only shown")"
                try await waitUntil("\(context): the closed editor keeps its document") {
                    document == nil
                }
                XCTAssertNil(controller, context)
            }
        }
        for kind in Kind.allCases {
            try await check("\(kind)") { use in
                try await withEditor(kind) { try await use($0, $0.speedTitle) }
            }
        }
        for (addition, parameters) in Self.otherInspectors {
            try await check("\(addition)") { use in
                try await withOtherInspector(addition) { editor, _ in
                    try await use(editor, parameters[0].title)
                }
            }
        }
    }

    /// The other inspectors with this slider, among them values that are rounded: keys without a
    /// pause have to end where the same keys end with a pause.
    func testFastArrowKeysMatchSlowOnesInTheOtherInspectors() async throws {
        try answerForKeys()
        try await forEachOtherInspector { editor, _, parameter in
            let title = parameter.title
            let document = editor.document
            _ = try await focusSlider(editor, title)
            let log = RuntimeWarningLog()
            let manager = document.undoManager
            let original = document.state.workingModel
            let steps = Array(repeating: true, count: 9) + [false, false, true, false]
            var changes = 0
            for up in steps {
                let before = document.state.workingModel
                try arrow(up, editor.window)
                if document.state.workingModel != before { changes += 1 }
                try await Task.sleep(for: .milliseconds(120))
            }
            let slow = document.state.workingModel
            XCTAssertNotEqual(slow, original, title)
            XCTAssertTrue(document.finishEditing())
            XCTAssertEqual(undoAll(manager), changes, title)
            XCTAssertEqual(document.state.workingModel, original, title)
            try await settle()
            for up in steps { try arrow(up, editor.window) }
            XCTAssertEqual(document.state.workingModel, slow, title)
            try await settle()
            XCTAssertEqual(document.state.workingModel, slow, title)
            XCTAssertTrue(document.finishEditing())
            XCTAssertEqual(undoAll(manager), changes, title)
            XCTAssertEqual(document.state.workingModel, original, title)
            XCTAssertEqual(try log.warnings(), [], title)
        }
    }
}
