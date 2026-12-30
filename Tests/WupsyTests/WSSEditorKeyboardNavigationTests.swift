import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

/// Real Tab events in the real editor window: which control has the focus after each key,
/// not only which controls exist.
@MainActor final class WSSEditorKeyboardNavigationTests: XCTestCase {
    private typealias Relief = WSSMusicNotesRelief
    private struct Stop: Equatable {
        /// The control itself, see `target`; kept, so that no other one gets its address.
        let object: NSObject
        let area: Int
        var view: ObjectIdentifier { .init(object) }
        let description: String
        static func == (lhs: Self, rhs: Self) -> Bool { lhs.view == rhs.view }
    }

    private var fixtures: WSSEditorLivePreviewTests!
    private var doc: WSSEditorDocument!
    private var id: WSSLayerID!
    private var controller: WSSEditorWindowController!
    private var suite: String!
    /// Space on another control could open a menu, which never returns to the test.
    private struct NotFocused: Error { let control: String }
    private var defaults: UserDefaults!
    private var restore: [() -> Void] = []
    private let closesWithKey = WSSTextFontPicker.closesWithKey
    private var window: NSWindow { controller.window! }

    /// The test process is never the active app, and the system setting must not decide
    /// about the result.
    private func answer(_ type: AnyClass, _ name: String, _ value: @escaping () -> Bool) throws {
        let selector = NSSelectorFromString(name)
        guard let method = class_getInstanceMethod(type, selector) else {
            throw XCTSkip("\(name) is missing")
        }
        let old = method_getImplementation(method)
        let block: @convention(block) (AnyObject) -> Bool = { _ in value() }
        method_setImplementation(method, imp_implementationWithBlock(block))
        restore.append { method_setImplementation(method, old) }
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        enableEnhancedUserInterface()
        fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
        doc = WSSEditorDocument(project: try await fixtures.project("WSS-Music-Notes-Paths"))
        id = doc.identity.layers[0].id
        doc.select(.layer(id))
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try doc.setMusicNotesRelief(.gloss, value: 12, layer: id)
        suite = testDomain("Wupsy-KeyboardNavigation")
        defaults = UserDefaults(suiteName: suite)!
    }

    override func tearDown() async throws {
        WSSResettableNumber.voiceOverRuns = { NSWorkspace.shared.isVoiceOverEnabled }
        WSSTextFontPicker.closesWithKey = closesWithKey
        doc?.close()
        controller?.close()
        for undo in restore.reversed() { undo() }
        restore = []
        await doc?.waitForDraftCleanup()
        doc = nil
        try await fixtures?.tearDown()
        defaults.removePersistentDomain(forName: suite)
        controller = nil
    }

    /// SwiftUI and AppKit only complete Tab and Space inside the event loop of the app.
    private func run(_ body: @escaping @MainActor () async throws -> Void) throws {
        var result: Result<Void, Error> = .success(())
        Task { @MainActor in
            do { try await body() } catch { result = .failure(error) }
            NSApp.stop(nil)
            // `stop` takes effect after the next event.
            if let event = NSEvent.otherEvent(
                with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0)
            {
                NSApp.postEvent(event, atStart: false)
            }
        }
        NSApp.run()
        try result.get()
    }

    private func open(keyboardNavigation: Bool = true) async throws {
        try answer(NSApplication.self, "isActive") { true }
        try answer(NSWindow.self, "isKeyWindow") { true }
        try answer(NSApplication.self, "isFullKeyboardAccessEnabled") { keyboardNavigation }
        try answer(NSWindow.self, "_allowsAnyValidResponder") { keyboardNavigation }
        controller = WSSEditorWindowController(
            document: doc, onClose: {}, sizePreferences: .init(defaults: defaults),
            appearance: .init(defaults: defaults))
        let window = controller.window
        let method = try XCTUnwrap(
            class_getInstanceMethod(
                NSApplication.self, #selector(getter: NSApplication.keyWindow)))
        let old = method_getImplementation(method)
        let block: @convention(block) (AnyObject) -> NSWindow? = { _ in window }
        method_setImplementation(method, imp_implementationWithBlock(block))
        restore.append { method_setImplementation(method, old) }
        controller.showWindow(nil)
        self.window.setContentSize(NSSize(width: 1400, height: 820))
        self.window.makeKeyAndOrderFront(nil)
        await doc.waitForPreview()
        try await settle(12)
        if element("wss.musicNotes.relief.slider.gloss") == nil {
            for group in try XCTUnwrap(disclosures()) { press(group) }
            try await settle(8)
        }
    }

    private func settle(_ turns: Int = 2) async throws {
        for _ in 0..<turns {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(15))
        }
    }

    // MARK: Elements

    private func nodes(_ any: Any, _ depth: Int = 0) -> [NSObject] {
        guard depth < 60, let object = any as? NSObject else { return [] }
        let selector = #selector(NSAccessibilityProtocol.accessibilityChildren)
        let children =
            object.responds(to: selector)
            ? object.value(forKey: "accessibilityChildren") as? [Any] ?? [] : []
        return [object] + children.flatMap { nodes($0, depth + 1) }
    }
    private func text(_ object: NSObject, _ key: String) -> String {
        guard object.responds(to: NSSelectorFromString(key)), let value = object.value(forKey: key)
        else { return "" }
        return "\(value)"
    }
    private func element(_ identifier: String) -> NSObject? {
        nodes(window.contentView!).first { text($0, "accessibilityIdentifier") == identifier }
    }
    private func disclosures() -> [NSObject]? {
        nodes(window.contentView!).filter {
            text($0, "accessibilityRole") == "AXDisclosureTriangle"
        }
    }
    private func press(_ element: NSObject) {
        _ = element.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
    }
    private func frame(_ element: NSObject) -> NSRect {
        (element.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue ?? .zero
    }
    private func views<T: NSView>(_ type: T.Type) -> [T] {
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        return all(window.contentView!).compactMap { $0 as? T }
    }
    private var focused: NSView? {
        if let text = window.firstResponder as? NSTextView, text.isFieldEditor {
            return text.delegate as? NSView
        }
        return window.firstResponder as? NSView
    }
    private func screenFrame(_ view: NSView) -> NSRect {
        window.convertToScreen(view.convert(view.bounds, to: nil))
    }
    /// Under macOS 15 checkboxes and disclosure triangles have the focus through views beside
    /// the scrolled content. SwiftUI uses one of them for several controls, and its position
    /// is outdated. After a reset it is the whole inspector instead. So only accessibility
    /// tells which control has the focus.
    private var focusStandsIn: Bool {
        if #available(macOS 26, *) { return false }
        guard let name = focused.map({ "\(type(of: $0))" }) else { return false }
        return name == "KeyViewProxy" || name.hasPrefix("NSHostingView<")
    }
    private func focusedElement() -> NSObject? {
        nodes(window.contentView!).first {
            !($0 is NSView) && text($0, "isAccessibilityFocused") == "1"
        }
    }
    private func isFocused(_ element: NSObject) -> Bool {
        guard let focused else { return false }
        if focusStandsIn { return text(element, "isAccessibilityFocused") == "1" }
        let a = screenFrame(focused)
        let b = frame(element)
        return a.insetBy(dx: -3, dy: -3).contains(NSPoint(x: b.midX, y: b.midY))
            && a.width < b.width + 30 && a.height < b.height + 30
    }
    private func field(_ parameter: Relief.Parameter) throws -> NSTextField {
        try XCTUnwrap(
            views(NSTextField.self).first {
                $0.isEditable && ($0.accessibilityLabel() ?? "").hasPrefix(parameter.title + " (")
            })
    }

    // MARK: Keys

    private func key(_ code: UInt16, _ characters: String, shift: Bool = false) async throws {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            window.sendEvent(
                try XCTUnwrap(
                    NSEvent.keyEvent(
                        with: type, location: .zero, modifierFlags: shift ? .shift : [],
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil, characters: characters,
                        charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)))
        }
        try await settle()
    }
    private func tab(back: Bool = false) async throws {
        try await key(48, back ? "\u{19}" : "\t", shift: back)
    }
    /// 0 toolbar and window, 1 layer list, 2 canvas, 3 inspector and preview.
    private func stop() throws -> Stop {
        let view = try XCTUnwrap(focused, "Nothing has the focus")
        let split = try XCTUnwrap(
            views(NSSplitView.self).first { $0.isVertical && $0.arrangedSubviews.count == 3 })
        let area = split.arrangedSubviews.firstIndex { view.isDescendant(of: $0) }.map { $0 + 1 }
        let element = focusStandsIn ? focusedElement() : nil
        let place = element.map(frame) ?? screenFrame(view)
        return Stop(
            object: element ?? view, area: area ?? 0,
            description: "\(type(of: view)) \(Int(place.minX)),\(Int(place.maxY))"
                + (element.map { " " + text($0, "accessibilityLabel") } ?? ""))
    }
    /// The control with the focus lies completely in the visible part of its scroll view.
    private func focusIsVisible() -> Bool {
        guard let focused else { return false }
        guard focusStandsIn else { return isVisible(focused) }
        // Only the canvas as a whole has no element.
        guard let element = focusedElement() else { return !focused.isDescendant(of: inspector) }
        return screenFrame(inspector).insetBy(dx: -1, dy: -1).contains(frame(element))
    }
    /// The scroll view with the settings of the selected layer.
    private var inspector: NSScrollView {
        let split = views(NSSplitView.self).first {
            $0.isVertical && $0.arrangedSubviews.count == 3
        }
        return views(NSScrollView.self)
            .filter { $0.isDescendant(of: split!.arrangedSubviews[2]) }
            .max { $0.frame.height < $1.frame.height }!
    }
    private func isVisible(_ view: NSView) -> Bool {
        guard let scroll = view.enclosingScrollView else { return true }
        return scroll.convert(scroll.bounds, to: nil).insetBy(dx: -1, dy: -1)
            .contains(view.convert(view.bounds, to: nil))
    }
    /// Starts at the layer list and ends before it is reached again.
    private func circle(back: Bool = false, line: UInt = #line) async throws -> [Stop] {
        let list = try XCTUnwrap(views(NSOutlineView.self).first)
        XCTAssertTrue(window.makeFirstResponder(list), line: line)
        try await settle()
        var stops = [try stop()]
        for _ in 0..<150 {
            try await tab(back: back)
            let next = try stop()
            if next == stops[0] { return stops }
            XCTAssertFalse(stops.contains(next), "Twice: \(next.description)", line: line)
            XCTAssertTrue(focusIsVisible(), next.description, line: line)
            stops.append(next)
        }
        XCTFail("The circle never closed", line: line)
        return stops
    }
    /// Consecutive stops of one area count once.
    private func areas(_ stops: [Stop]) -> [Int] {
        stops.map(\.area).reduce(into: []) { if $0.last != $1 { $0.append($1) } }
    }
    private func inspectorScroll() throws -> NSScrollView {
        let field = try field(.gloss)
        return try XCTUnwrap(field.enclosingScrollView)
    }
    private func tab(to element: @autoclosure () -> NSObject?, line: UInt = #line) async throws {
        for _ in 0..<150 {
            if let element = element(), isFocused(element) { return }
            try await tab()
        }
        XCTFail("Tab never reached the control", line: line)
        throw NotFocused(control: element().map { text($0, "accessibilityIdentifier") } ?? "")
    }
    /// Space, and only on the control that is meant.
    private func space(on name: String, line: UInt = #line) async throws {
        guard let element = element(name), isFocused(element) else {
            XCTFail("\(name) has no focus: \(try stop().description)", line: line)
            throw NotFocused(control: name)
        }
        try await key(49, " ")
    }

    // MARK: Order

    func testTabPassesAllAreasInBothDirections() throws {
        try run(tabPassesAllAreasInBothDirections)
    }
    private func tabPassesAllAreasInBothDirections() async throws {
        try await open()
        let forward = try await circle()
        XCTAssertEqual(areas(forward), [1, 2, 3, 0, 1], "\(forward.map(\.description))")
        // The list, then the eye of the selected row, then the buttons below the list.
        XCTAssertTrue(
            views(WSSLayerVisibilityControl.self).contains {
                ObjectIdentifier($0) == forward[1].view
            })
        XCTAssertTrue(
            forward.contains {
                $0.view == ObjectIdentifier(views(WSSCanvasScrollView.self)[0])
            })
        // Every number field of the inspector, from top to bottom.
        let content = try XCTUnwrap(inspectorScroll().documentView)
        let fields = views(NSTextField.self).filter {
            $0.isEditable && $0.isDescendant(of: content)
        }
        XCTAssertGreaterThan(fields.count, 12)
        let expected =
            fields
            .map { (ObjectIdentifier($0), $0.convert($0.bounds, to: content)) }
            .sorted { content.isFlipped ? $0.1.minY < $1.1.minY : $0.1.maxY > $1.1.maxY }
            .map(\.0)
        XCTAssertEqual(forward.map(\.view).filter(expected.contains), expected)

        let backward = try await circle(back: true)
        XCTAssertEqual([backward[0]] + backward.dropFirst().reversed(), forward)
    }

    func testTheDeleteButtonIsReachedAndWorks() throws { try run(theDeleteButtonIsReachedAndWorks) }
    private func theDeleteButtonIsReachedAndWorks() async throws {
        try await doc.duplicateLayer(id)
        doc.select(.layer(id))
        try await open()
        let count = doc.identity.layers.count
        let title = doc.deleteSelectionTitle
        let button = nodes(window.contentView!).first {
            text($0, "accessibilityRole") == "AXButton"
                && [text($0, "accessibilityLabel"), text($0, "accessibilityTitle")].contains(title)
        }
        let list = try XCTUnwrap(views(NSOutlineView.self).first)
        XCTAssertTrue(window.makeFirstResponder(list))
        try await tab(to: button)
        try await key(49, " ")
        XCTAssertEqual(doc.identity.layers.count, count - 1)
    }

    /// The order must not depend on how far the inspector is scrolled.
    func testAScrolledInspectorKeepsTheOrder() throws { try run(aScrolledInspectorKeepsTheOrder) }
    private func aScrolledInspectorKeepsTheOrder() async throws {
        try await open()
        let expected = try await circle()
        let scroll = try inspectorScroll()
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 700))
        scroll.reflectScrolledClipView(scroll.contentView)
        try await settle(4)
        let stops = try await circle()
        XCTAssertEqual(stops, expected)
    }

    func testTheEyeOfTheSelectedRowBelongsToTheOrder() throws {
        try run(theEyeOfTheSelectedRowBelongsToTheOrder)
    }
    private func theEyeOfTheSelectedRowBelongsToTheOrder() async throws {
        for _ in 0..<2 { try await doc.duplicateLayer(id) }
        try await open()
        for layer in doc.identity.layers.map(\.id) {
            doc.select(.layer(layer))
            try await settle(3)
            let list = try XCTUnwrap(views(NSOutlineView.self).first)
            XCTAssertTrue(window.makeFirstResponder(list))
            try await tab()
            let eye = try XCTUnwrap(focused as? WSSLayerVisibilityControl)
            XCTAssertEqual(list.row(for: eye), list.selectedRow)
            try await tab()
            XCTAssertEqual(try stop().area, 1)
            XCTAssertFalse(try XCTUnwrap(focused).isDescendant(of: list))
            try await tab(back: true)
            XCTAssertTrue(focused === eye)
            try await tab(back: true)
            XCTAssertTrue(focused === list)
        }
        // Space hides the layer and keeps the focus.
        try await tab()
        let layer = try XCTUnwrap(doc.identity.layers.last?.id)
        let visible = doc.structureRows.first { $0.id == .layer(layer) }?.visible
        try await key(49, " ")
        XCTAssertNotNil(visible)
        XCTAssertNotEqual(doc.structureRows.first { $0.id == .layer(layer) }?.visible, visible)
        XCTAssertTrue(focused is WSSLayerVisibilityControl)
    }

    /// Without keyboard navigation macOS stops at lists, the canvas and text fields only.
    func testWithoutKeyboardNavigationOnlyTextAndListsAreStops() throws {
        try run(withoutKeyboardNavigationOnlyTextAndListsAreStops)
    }
    private func withoutKeyboardNavigationOnlyTextAndListsAreStops() async throws {
        try await open(keyboardNavigation: false)
        let forward = try await circle()
        XCTAssertEqual(areas(forward), [1, 2, 3])
        XCTAssertEqual(forward.filter { $0.area == 1 }.count, 1)
        XCTAssertEqual(forward.filter { $0.area == 2 }.count, 1)
        let fields = Set(views(NSTextField.self).filter(\.isEditable).map(ObjectIdentifier.init))
        let inspector = forward.filter { $0.area == 3 }.map(\.view)
        XCTAssertEqual(Set(inspector), fields)
        let backward = try await circle(back: true)
        XCTAssertEqual([backward[0]] + backward.dropFirst().reversed(), forward)
    }

    // MARK: Focus after a change

    func testTheKeyboardResetMovesTheFocusToTheNumber() throws {
        try run(theKeyboardResetMovesTheFocusToTheNumber)
    }
    private func theKeyboardResetMovesTheFocusToTheNumber() async throws {
        try await open()
        let list = try XCTUnwrap(views(NSOutlineView.self).first)
        XCTAssertTrue(window.makeFirstResponder(list))
        let name = "wss.musicNotes.relief.reset.gloss"
        try await tab(to: element(name))
        try await key(49, " ")
        try await settle(4)
        XCTAssertEqual(
            doc.musicNotesLayer(id)?.relief?.gloss, Relief().gloss)
        XCTAssertTrue(focused === (try field(.gloss)))
        XCTAssertNil(element(name))
        // The button is gone from the order, the slider follows, and the way back works.
        try await tab()
        let slider = try XCTUnwrap(element("wss.musicNotes.relief.slider.gloss"))
        XCTAssertTrue(isFocused(slider))
        try await tab(back: true)
        XCTAssertTrue(focused === (try field(.gloss)))
        // Nothing was typed: leaving the field changes nothing.
        XCTAssertEqual(doc.musicNotesLayer(id)?.relief?.gloss, Relief().gloss)
        doc.undoManager.undo()
        XCTAssertEqual(try XCTUnwrap(doc.musicNotesLayer(id)?.relief?.gloss), 0.12, accuracy: 1e-9)
    }

    /// Menus, switches and colors get the focus of their reset button like numbers.
    func testTheKeyboardResetMovesTheFocusToEveryKindOfControl() throws {
        try run(theKeyboardResetMovesTheFocusToEveryKindOfControl)
    }
    private func theKeyboardResetMovesTheFocusToEveryKindOfControl() async throws {
        try doc.changeMusicNotesRelief(id, name: "Change") {
            $0.profile = .bevel
            $0.outline = .init()
            $0.outline?.enabled = true
        }
        try doc.changeMusicNotesPlacement(id, name: "Change") {
            $0.notes.color = .init(red: 0.1, green: 0.2, blue: 0.3)
        }
        try await open()
        for (reset, control) in [
            ("wss.musicNotes.relief.reset.profile", "wss.musicNotes.relief.profile"),
            ("wss.musicNotes.relief.reset.outline", "wss.musicNotes.relief.outline"),
            ("wss.musicNotes.reset.color", nil),
        ] as [(String, String?)] {
            // A color has no identifier of its own; its well has the focus.
            func reached() throws -> Bool {
                guard let control else { return focused is NSColorWell }
                return isFocused(try XCTUnwrap(element(control), control))
            }
            let list = try XCTUnwrap(views(NSOutlineView.self).first)
            XCTAssertTrue(window.makeFirstResponder(list))
            try await tab(to: element(reset))
            let before = doc.state.workingModel
            try await key(49, " ")
            try await settle(6)
            XCTAssertNotEqual(doc.state.workingModel, before, reset)
            XCTAssertNil(element(reset), reset)
            XCTAssertTrue(try reached(), "\(reset) \(String(describing: focused))")
            let after = doc.state.workingModel
            // Going on and back changes nothing.
            try await tab()
            try await tab(back: true)
            XCTAssertTrue(try reached(), reset)
            XCTAssertEqual(doc.state.workingModel, after, reset)
        }
    }

    /// "Reset to Defaults" stays in place, so it keeps the focus and Tab goes on from there.
    func testTheGlobalResetIsReachedByTabAndKeepsTheFocus() throws {
        try run(theGlobalResetIsReachedByTabAndKeepsTheFocus)
    }
    private func theGlobalResetIsReachedByTabAndKeepsTheFocus() async throws {
        try doc.addStarfield()
        let stars = try XCTUnwrap(doc.identity.layers.last?.id)
        try doc.changeStarfield(stars, name: "Change") { $0.starfield.milkyWay.width = 0.5 }
        doc.select(.layer(stars))
        let changed = doc.state.workingModel
        try await open()
        let name = "wss.starfield.resetAll"
        let list = try XCTUnwrap(views(NSOutlineView.self).first)
        XCTAssertTrue(window.makeFirstResponder(list))
        try await tab(to: element(name))
        XCTAssertEqual(
            text(try XCTUnwrap(element(name)), "accessibilityRole"),
            NSAccessibility.Role.button.rawValue)
        doc.undoManager.removeAllActions()
        try await key(49, " ")
        try await settle(6)
        XCTAssertNotEqual(doc.state.workingModel, changed)
        XCTAssertTrue(isFocused(try XCTUnwrap(element(name))), "\(focused as Any)")
        let after = doc.state.workingModel
        try await tab(back: true)
        try await tab()
        XCTAssertTrue(isFocused(try XCTUnwrap(element(name))))
        XCTAssertEqual(doc.state.workingModel, after)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, changed)
        XCTAssertFalse(doc.undoManager.canUndo)
    }

    func testARejectedEntryBlocksEveryReset() throws { try run(aRejectedEntryBlocksEveryReset) }
    private func aRejectedEntryBlocksEveryReset() async throws {
        try doc.changeMusicNotesRelief(id, name: "Change") { $0.profile = .bevel }
        try await open()
        let field = try field(.gloss)
        XCTAssertTrue(window.makeFirstResponder(field))
        try await enter("900")
        let before = doc.state.workingModel
        for name in ["profile", "gloss"] {
            press(try XCTUnwrap(element("wss.musicNotes.relief.reset." + name)))
            try await settle(4)
            XCTAssertEqual(doc.state.workingModel, before, name)
            XCTAssertEqual(field.stringValue, "900")
        }
    }

    func testVoiceOverResetMovesTheFocusAndAClickDoesNot() throws {
        try run(voiceOverResetMovesTheFocusAndAClickDoesNot)
    }
    private func voiceOverResetMovesTheFocusAndAClickDoesNot() async throws {
        try await open()
        let canvas = try XCTUnwrap(views(WSSCanvasScrollView.self).first)
        for voiceOver in [false, true] {
            WSSResettableNumber.voiceOverRuns = { voiceOver }
            try doc.setMusicNotesRelief(.gloss, value: 12, layer: id)
            try await settle(4)
            XCTAssertTrue(window.makeFirstResponder(canvas))
            let button = try XCTUnwrap(element("wss.musicNotes.relief.reset.gloss"))
            press(button)
            try await settle(4)
            XCTAssertEqual(doc.musicNotesLayer(id)?.relief?.gloss, Relief().gloss)
            XCTAssertTrue(focused === (voiceOver ? try field(.gloss) : canvas))
        }
    }

    func testSettingsThatAppearAndDisappearKeepTheFocusAndTheOrder() throws {
        try run(settingsThatAppearAndDisappearKeepTheFocusAndTheOrder)
    }
    private func settingsThatAppearAndDisappearKeepTheFocusAndTheOrder() async throws {
        try await open()
        let name = "wss.musicNotes.relief.outline"
        XCTAssertTrue(window.makeFirstResponder(try field(.gloss)))
        try await tab(to: element(name))
        let short = try await count(from: name)
        try await space(on: name)
        try await settle(4)
        XCTAssertEqual(doc.musicNotesLayer(id)?.relief?.outline?.enabled, true)
        XCTAssertTrue(isFocused(try XCTUnwrap(element(name))))
        let full = try await count(from: name)
        XCTAssertGreaterThan(full, short)
        try await space(on: name)
        try await settle(4)
        XCTAssertTrue(isFocused(try XCTUnwrap(element(name))))
        let again = try await count(from: name)
        XCTAssertEqual(again, short)
    }
    /// Stops after the control until the inspector ends, then back to the control.
    private func count(from name: String) async throws -> Int {
        var count = 0
        while try stop().area == 3, count < 100 {
            try await tab()
            count += 1
        }
        for _ in 0..<count { try await tab(back: true) }
        XCTAssertTrue(isFocused(try XCTUnwrap(element(name))))
        return count
    }

    /// Space changes a switch once, and Tab goes on at the neighbors that a new round from
    /// the layer list finds as well, although settings appear and disappear.
    func testTabGoesOnFromEveryKindOfSwitchAfterSpace() throws {
        try run(tabGoesOnFromEveryKindOfSwitchAfterSpace)
    }
    private func tabGoesOnFromEveryKindOfSwitchAfterSpace() async throws {
        try await open()
        let list = try XCTUnwrap(views(NSOutlineView.self).first)
        // Rows above appear and disappear: only accessibility knows the new place at once.
        func hasFocus(_ name: String) throws -> Bool {
            text(try XCTUnwrap(element(name)), "isAccessibilityFocused") == "1"
        }
        func neighbors(_ back: Bool) async throws -> [Stop] {
            var stops: [Stop] = []
            for _ in 0..<2 {
                try await tab(back: back)
                stops.append(try stop())
                XCTAssertTrue(focusIsVisible(), stops.last!.description)
            }
            return stops
        }
        for (name, back) in [
            ("wss.musicNotes.relief.enabled", false), ("wss.musicNotes.relief.outline", true),
            ("wss.musicNotes.staff.enabled", false), ("wss.musicNotes.symbol.trebleClef", false),
        ] {
            XCTAssertTrue(window.makeFirstResponder(list))
            try await tab(to: element(name))
            for turn in 1...2 {
                let before = doc.state.workingModel
                let revision = doc.state.workingRevision
                doc.undoManager.removeAllActions()
                try await space(on: name)
                try await settle(6)
                let after = doc.state.workingModel
                XCTAssertNotEqual(after, before, name)
                XCTAssertEqual(doc.state.workingRevision, revision + 1, name)
                XCTAssertTrue(try hasFocus(name), name)
                let stops = try await neighbors(back)
                for _ in stops { try await tab(back: !back) }
                XCTAssertTrue(try hasFocus(name), name)
                XCTAssertTrue(window.makeFirstResponder(list))
                try await tab(to: element(name))
                let expected = try await neighbors(back)
                XCTAssertEqual(
                    stops, expected,
                    "\(name) \(turn): \(stops.map(\.description)) \(expected.map(\.description))")
                for _ in stops { try await tab(back: !back) }
                // Moving the focus changed nothing, and Space was one step.
                XCTAssertEqual(doc.state.workingModel, after, name)
                doc.undoManager.undo()
                XCTAssertEqual(doc.state.workingModel, before, name)
                XCTAssertFalse(doc.undoManager.canUndo, name)
                doc.undoManager.redo()
                XCTAssertEqual(doc.state.workingModel, after, name)
                try await settle(6)
                XCTAssertTrue(try hasFocus(name), name)
            }
        }
    }

    /// Tab scrolls to a hidden control, not for one in view, and never on its own.
    func testTabScrollsOnlyToHiddenControls() throws { try run(tabScrollsOnlyToHiddenControls) }
    private func tabScrollsOnlyToHiddenControls() async throws {
        try await open()
        let clip = inspector.contentView
        func scroll(to y: CGFloat) async throws {
            clip.scroll(to: NSPoint(x: 0, y: y))
            inspector.reflectScrolledClipView(clip)
            try await settle(4)
        }
        let first = "wss.musicNotes.relief.shadow"
        let second = "wss.musicNotes.relief.outline"
        XCTAssertTrue(window.makeFirstResponder(try field(.gloss)))
        try await tab(to: element(first))
        // Both switches in the middle: the inspector rests in both directions.
        let place = frame(try XCTUnwrap(element(first)))
        try await scroll(to: clip.bounds.minY + screenFrame(inspector).midY - place.midY)
        let offset = clip.bounds.minY
        try await tab()
        XCTAssertTrue(isFocused(try XCTUnwrap(element(second))))
        XCTAssertEqual(clip.bounds.minY, offset)
        try await tab(back: true)
        XCTAssertTrue(isFocused(try XCTUnwrap(element(first))))
        XCTAssertEqual(clip.bounds.minY, offset)
        // Scrolled away by hand on either side it stays there until the next Tab.
        for y in [0, offset + 700] {
            try await scroll(to: y)
            XCTAssertFalse(focusIsVisible())
            try await settle(6)
            XCTAssertEqual(clip.bounds.minY, y)
            try await tab()
            XCTAssertTrue(isFocused(try XCTUnwrap(element(second))))
            XCTAssertTrue(focusIsVisible())
            try await tab(back: true)
            XCTAssertTrue(isFocused(try XCTUnwrap(element(first))))
        }
    }

    // MARK: Return in a number field

    private func enter(_ text: String) async throws {
        for character in text { try await key(0, String(character)) }
    }
    private func pressReturn() async throws { try await key(36, "\r") }
    /// The caret or selection is in this field, and accessibility names it as well.
    private func assertEditing(_ field: NSTextField, line: UInt = #line) {
        XCTAssertTrue(focused === field, "\(String(describing: focused))", line: line)
        let editor = window.firstResponder as? NSTextView
        // Everything is selected: the next digit replaces the value.
        XCTAssertEqual(
            editor?.selectedRange(), NSRange(location: 0, length: field.stringValue.utf16.count),
            line: line)
        let element = window.value(forKey: "accessibilityFocusedUIElement") as? NSObject
        XCTAssertTrue(
            element === editor || element === field || element === field.cell,
            "\(String(describing: element))", line: line)
    }
    private var gloss: Double? { doc.musicNotesLayer(id)?.relief?.gloss }

    func testReturnKeepsTheFocusForRepeatedEntries() throws {
        try run(returnKeepsTheFocusForRepeatedEntries)
    }
    private func returnKeepsTheFocusForRepeatedEntries() async throws {
        try await open()
        let field = try field(.gloss)
        let list = try XCTUnwrap(views(NSOutlineView.self).first)
        XCTAssertTrue(window.makeFirstResponder(list))
        while focused !== field { try await tab() }
        for value in [40, 55, 70] {
            try await enter("\(value)")
            XCTAssertNotEqual(gloss, Double(value) / 100, "Only Return confirms")
            XCTAssertEqual(doc.hasInputDraft?(), true)
            try await pressReturn()
            XCTAssertEqual(try XCTUnwrap(gloss), Double(value) / 100, accuracy: 1e-9)
            XCTAssertEqual(doc.hasInputDraft?(), false)
            assertEditing(field)
        }
        // Return without a new entry changes nothing.
        let revision = doc.state.workingRevision
        try await pressReturn()
        assertEditing(field)
        XCTAssertEqual(doc.state.workingRevision, revision)
        // One Undo step for each entry, also while the field has the focus.
        for value in [0.55, 0.4, 0.12] {
            window.firstResponder?.tryToPerform(NSSelectorFromString("undo:"), with: nil)
            try await settle(3)
            XCTAssertEqual(try XCTUnwrap(gloss), value, accuracy: 1e-9)
            XCTAssertEqual(field.stringValue, "\(Int((value * 100).rounded()))")
        }
        for value in [0.4, 0.55, 0.7] {
            window.firstResponder?.tryToPerform(NSSelectorFromString("redo:"), with: nil)
            try await settle(3)
            XCTAssertEqual(try XCTUnwrap(gloss), value, accuracy: 1e-9)
        }
        XCTAssertTrue(window.makeFirstResponder(field))
        try await enter("33")
        try await pressReturn()
        XCTAssertEqual(try XCTUnwrap(gloss), 0.33, accuracy: 1e-9)
    }

    func testTabContinuesAtTheNumberAfterReturn() throws {
        try run(tabContinuesAtTheNumberAfterReturn)
    }
    private func tabContinuesAtTheNumberAfterReturn() async throws {
        try await open()
        let field = try field(.gloss)
        let scroll = try inspectorScroll()
        // Without an entry, as the reference.
        XCTAssertTrue(window.makeFirstResponder(field))
        try await tab()
        let next = try stop()
        try await tab(back: true)
        try await tab(back: true)
        let previous = try stop()
        for (back, expected) in [(false, next), (true, previous)] {
            XCTAssertTrue(window.makeFirstResponder(field))
            try await enter(back ? "44" : "45")
            let offset = scroll.contentView.bounds.origin
            try await pressReturn()
            // Confirming does not move the inspector.
            XCTAssertEqual(scroll.contentView.bounds.origin, offset)
            XCTAssertTrue(isVisible(field))
            let revision = doc.state.workingRevision
            try await tab(back: back)
            // The reset button appears with the first differing value, before the field.
            XCTAssertEqual(try stop(), expected)
            XCTAssertEqual(doc.state.workingRevision, revision, "Leaving commits nothing again")
        }
    }

    func testReturnAndResetAlternate() throws { try run(returnAndResetAlternate) }
    private func returnAndResetAlternate() async throws {
        try await open()
        let name = "wss.musicNotes.relief.reset.gloss"
        for voiceOver in [false, true] {
            WSSResettableNumber.voiceOverRuns = { voiceOver }
            let field = try field(.gloss)
            XCTAssertTrue(window.makeFirstResponder(field))
            for value in [21, 34, 48] {
                try await enter("\(value)")
                try await pressReturn()
                try await settle(2)
                XCTAssertEqual(try XCTUnwrap(gloss), Double(value) / 100, accuracy: 1e-9)
                assertEditing(field)
                let button = try XCTUnwrap(element(name))
                if voiceOver {
                    press(button)
                } else {
                    // The button precedes its field.
                    try await tab(back: true)
                    XCTAssertTrue(isFocused(button))
                    try await key(49, " ")
                }
                try await settle(4)
                XCTAssertEqual(gloss, Relief().gloss)
                XCTAssertNil(element(name))
                assertEditing(field)
            }
        }
    }

    func testARejectedEntryStaysUntilItIsCorrected() throws {
        try run(aRejectedEntryStaysUntilItIsCorrected)
    }
    private func aRejectedEntryStaysUntilItIsCorrected() async throws {
        try await open()
        let field = try field(.gloss)
        XCTAssertTrue(window.makeFirstResponder(field))
        for entry in ["900", "x"] {
            try await enter(entry)
            for _ in 0..<2 {
                try await pressReturn()
                XCTAssertTrue(focused === field)
                XCTAssertEqual(field.stringValue, entry)
                XCTAssertEqual(try XCTUnwrap(gloss), 0.12, accuracy: 1e-9)
                XCTAssertEqual(doc.hasRejectedDraft?(), true)
            }
            // Tab cannot leave a rejected entry either.
            try await tab()
            XCTAssertTrue(focused === field)
            field.currentEditor()?.selectAll(nil)
        }
        try await enter("62")
        try await pressReturn()
        XCTAssertEqual(try XCTUnwrap(gloss), 0.62, accuracy: 1e-9)
        XCTAssertEqual(doc.hasRejectedDraft?(), false)
        assertEditing(field)
    }

    private func click(_ view: NSView) async throws {
        if view.enclosingScrollView != nil {
            view.scrollToVisible(view.bounds.insetBy(dx: 0, dy: -60))
            try await settle(4)
        }
        let point = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                    clickCount: 1, pressure: 1))
        }
        // Text fields wait for the release in their own loop.
        NSApp.postEvent(try event(.leftMouseUp), atStart: false)
        window.sendEvent(try event(.leftMouseDown))
        try await settle(4)
    }

    func testTheMouseWorksAsBeforeAfterReturn() throws { try run(theMouseWorksAsBeforeAfterReturn) }
    private func theMouseWorksAsBeforeAfterReturn() async throws {
        try await open()
        let gloss = try field(.gloss)
        let metallic = try field(.metallic)
        try await click(gloss)
        XCTAssertTrue(focused === gloss)
        gloss.currentEditor()?.selectAll(nil)
        try await enter("26")
        try await pressReturn()
        assertEditing(gloss)
        // A click into another field moves the focus and commits nothing again.
        let revision = doc.state.workingRevision
        try await click(metallic)
        XCTAssertTrue(focused === metallic)
        XCTAssertEqual(doc.state.workingRevision, revision)
        // Leaving a changed field with a click still confirms it.
        metallic.currentEditor()?.selectAll(nil)
        try await enter("31")
        try await click(gloss)
        XCTAssertTrue(focused === gloss)
        XCTAssertEqual(
            try XCTUnwrap(doc.musicNotesLayer(id)?.relief?.metallic), 0.31, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(self.gloss), 0.26, accuracy: 1e-9)
        let canvas = try XCTUnwrap(views(WSSCanvasScrollView.self).first)
        // The test window does not pass synthetic clicks on to the canvas surface.
        let center = canvas.convert(
            NSPoint(x: canvas.bounds.midX, y: canvas.bounds.midY), to: nil)
        canvas.surface.mouseDown(
            with: try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: .leftMouseDown, location: center, modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                    clickCount: 1, pressure: 1)))
        XCTAssertTrue(window.firstResponder === canvas)
    }

    func testReturnKeepsTheFocusWithoutKeyboardNavigation() throws {
        try run(returnKeepsTheFocusWithoutKeyboardNavigation)
    }
    private func returnKeepsTheFocusWithoutKeyboardNavigation() async throws {
        try await open(keyboardNavigation: false)
        let field = try field(.gloss)
        XCTAssertTrue(window.makeFirstResponder(field))
        try await tab()
        let next = try stop()
        XCTAssertTrue(window.makeFirstResponder(field))
        try await enter("37")
        try await pressReturn()
        XCTAssertEqual(try XCTUnwrap(gloss), 0.37, accuracy: 1e-9)
        assertEditing(field)
        try await tab()
        XCTAssertEqual(try stop(), next)
    }

    // MARK: Gradient of notes

    func testTheGradientOfNotesIsReachedAndChangedWithTheKeyboard() throws {
        try run(theGradientOfNotesIsReachedAndChangedWithTheKeyboard)
    }
    private func theGradientOfNotesIsReachedAndChangedWithTheKeyboard() async throws {
        try await open()
        let prefix = "wss.musicNotes."
        let toggle = prefix + "gradient"
        try await tab(to: element(toggle))
        try await key(49, " ")
        try await settle(6)
        XCTAssertEqual(doc.musicNotesLayer(id)?.gradient?.enabled, true)
        // The row above disappears. Only accessibility knows the new place at once.
        XCTAssertEqual(text(try XCTUnwrap(element(toggle)), "isAccessibilityFocused"), "1")
        try doc.setMusicNotesGradient(.angle, value: 40, layer: id)
        try await settle(6)
        // From the switch downward, each control once.
        let names = [
            "gradientSwap", "gradientKind", "reset.gradientAngle", "slider.gradientAngle",
            "slider.gradientPosition",
        ]
        var reached: [String] = []
        for _ in 0..<14 {
            try await tab()
            for name in names where !reached.contains(name) {
                if let element = element(prefix + name), isFocused(element) {
                    reached.append(name)
                }
            }
        }
        XCTAssertEqual(reached, names)
        // The numbers keep the focus after Return, with the decimal sign of the system.
        for (parameter, typed, value) in [
            (WSSColorGradient.Parameter.angle, "123", 123.0), (.position, "25", 25),
        ] {
            let field = try XCTUnwrap(
                views(NSTextField.self).first {
                    $0.isEditable
                        && ($0.accessibilityLabel() ?? "").hasPrefix(parameter.title + " (")
                })
            XCTAssertTrue(window.makeFirstResponder(field))
            try await enter(typed)
            try await pressReturn()
            XCTAssertEqual(
                parameter.value(in: doc.musicNotesLayer(id)?.gradient), value, accuracy: 1e-9)
            assertEditing(field)
        }
        let forward = try await circle()
        let backward = try await circle(back: true)
        XCTAssertEqual([backward[0]] + backward.dropFirst().reversed(), forward)
        for node in nodes(window.contentView!)
        where text(node, "accessibilityIdentifier").contains("radient") {
            XCTAssertFalse(
                text(node, "accessibilityLabel").isEmpty
                    && text(node, "accessibilityTitle").isEmpty,
                text(node, "accessibilityIdentifier"))
        }
    }

    // MARK: Text layers

    func testTextLayersAreReachedCompletelyWithTheKeyboard() throws {
        try run(textLayersAreReachedCompletelyWithTheKeyboard)
    }
    private func textLayersAreReachedCompletelyWithTheKeyboard() async throws {
        try doc.addText()
        id = try XCTUnwrap(doc.identity.layers.last).id
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try doc.changeText(id, name: "All") { $0.gradient = .init() }
        try await open()
        for arrangement in WSSTextLayer.Arrangement.allCases {
            try doc.setTextArrangement(arrangement, id)
            try await settle(6)
            let forward = try await circle()
            XCTAssertEqual(areas(forward), [1, 2, 3, 0, 1], "\(arrangement)")
            let entry = try XCTUnwrap(views(WSSTextEntryView.self).first)
            XCTAssertTrue(forward.contains { $0.view == ObjectIdentifier(entry) })
            let content = try XCTUnwrap(
                views(NSScrollView.self).first {
                    $0.documentView.map { entry.isDescendant(of: $0) } == true
                        && $0 !== entry.enclosingScrollView
                }?.documentView)
            let fields = views(NSTextField.self).filter {
                $0.isEditable && $0.isDescendant(of: content)
            }
            XCTAssertGreaterThan(fields.count, 8)
            let expected =
                fields
                .map { (ObjectIdentifier($0), $0.convert($0.bounds, to: content)) }
                .sorted { content.isFlipped ? $0.1.minY < $1.1.minY : $0.1.maxY > $1.1.maxY }
                .map(\.0)
            XCTAssertEqual(
                forward.map(\.view).filter(expected.contains), expected, "\(arrangement)")
            let backward = try await circle(back: true)
            XCTAssertEqual(
                [backward[0]] + backward.dropFirst().reversed(), forward, "\(arrangement)")
        }
    }

    func testSlimeIsReachedCompletelyWithTheKeyboard() throws {
        try run {
            try await self.open()
            try self.doc.addLayerFromMenu(.slime)
            try await self.settle(8)
            try await self.everyNumberIsReached()
        }
    }
    func testImagesAreReachedCompletelyWithTheKeyboard() throws {
        try run {
            self.doc.close()
            await self.doc.waitForDraftCleanup()
            self.doc = WSSEditorDocument(project: try await self.fixtures.project("WSS-Ripple-v1"))
            self.doc.select(.layer(self.doc.identity.layers[0].id))
            // Only a changed wallpaper has active buttons in the toolbar.
            try self.doc.setImage(.opacity, value: 0.5, layer: self.doc.identity.layers[0].id)
            try await self.open()
            // The last control is a switch here, and Tab leaves the inspector behind it.
            let name = "wss.image.animation"
            try await self.tab(to: self.element(name))
            try await self.tab()
            let next = try self.stop()
            XCTAssertFalse(try XCTUnwrap(self.focused).isDescendant(of: self.inspector))
            for appears in [true, false] {
                try await self.tab(back: true)
                try await self.space(on: name)
                try await self.settle(6)
                XCTAssertTrue(self.isFocused(try XCTUnwrap(self.element(name))))
                try await self.tab()
                XCTAssertEqual(try self.stop() == next, !appears)
            }
            try await self.everyNumberIsReached()
        }
    }
    private func everyNumberIsReached() async throws {
        let forward = try await circle()
        XCTAssertEqual(areas(forward), [1, 2, 3, 0, 1])
        let content = try XCTUnwrap(inspector.documentView)
        let fields = views(NSTextField.self).filter {
            $0.isEditable && $0.isEnabled && $0.isDescendant(of: content)
        }
        XCTAssertGreaterThan(fields.count, 3)
        XCTAssertEqual(Set(fields.map(ObjectIdentifier.init)).subtracting(forward.map(\.view)), [])
        let backward = try await circle(back: true)
        XCTAssertEqual([backward[0]] + backward.dropFirst().reversed(), forward)
    }

    /// Slime and text with their own settings, as the notes above.
    func testWithoutKeyboardNavigationOtherLayersKeepOnlyTextAsStops() throws {
        try run {
            try await self.open(keyboardNavigation: false)
            for layer in [WSSLayerAddition.slime, .text] {
                try self.doc.addLayerFromMenu(layer)
                try await self.settle(8)
                let content = try XCTUnwrap(self.inspector.documentView)
                let text = self.views(NSView.self).filter {
                    ($0 is WSSTextEntryView
                        || ($0 as? NSTextField).map { $0.isEditable && $0.isEnabled } == true)
                        && $0.isDescendant(of: content)
                }
                let forward = try await self.circle()
                XCTAssertEqual(
                    Set(forward.filter { $0.area == 3 }.map(\.view)),
                    Set(text.map(ObjectIdentifier.init)), "\(layer)")
                let backward = try await self.circle(back: true)
                XCTAssertEqual(
                    [backward[0]] + backward.dropFirst().reversed(), forward, "\(layer)")
            }
        }
    }

    func testTextNumbersKeepTheFocusAfterReturnAndReset() throws {
        try run(textNumbersKeepTheFocusAfterReturnAndReset)
    }
    private func textNumbersKeepTheFocusAfterReturnAndReset() async throws {
        try doc.addText()
        id = try XCTUnwrap(doc.identity.layers.last).id
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try await open()
        let field = try XCTUnwrap(
            views(NSTextField.self).first {
                $0.isEditable
                    && ($0.accessibilityLabel() ?? "").hasPrefix(WSSTextStrings.text("tracking"))
            })
        let entry = try XCTUnwrap(views(WSSTextEntryView.self).first)
        XCTAssertTrue(window.makeFirstResponder(entry))
        // The text takes Return, Tab leaves it.
        entry.setSelectedRange(NSRange(location: entry.string.utf16.count, length: 0))
        try await pressReturn()
        try await enter("b")
        XCTAssertEqual(doc.textLayer(id)?.text.string, "Text\nb")
        for _ in 0..<40 where focused !== field { try await tab() }
        XCTAssertTrue(focused === field)
        for value in [7, 12] {
            try await enter("\(value)")
            try await pressReturn()
            XCTAssertEqual(
                try XCTUnwrap(doc.textLayer(id)).text.tracking, Double(value) / 100, accuracy: 1e-6)
            assertEditing(field)
        }
        try await tab(back: true)
        let button = try XCTUnwrap(element("wss.text.reset.tracking"))
        XCTAssertTrue(isFocused(button))
        try await key(49, " ")
        try await settle(4)
        XCTAssertEqual(doc.textLayer(id)?.text.tracking, 0)
        XCTAssertNil(element("wss.text.reset.tracking"))
        assertEditing(field)
        // A value over the memory budget is refused, and the field stays free.
        try doc.changeText(id, name: "Font") {
            $0.text.font = .init(postScriptName: "Zapfino", family: "Zapfino", style: "Regular")
            $0.text.string = "Abc"
        }
        try await settle(4)
        let text = try XCTUnwrap(doc.textLayer(id))
        XCTAssertTrue(window.makeFirstResponder(entry))
        entry.selectAll(nil)
        entry.insertText(
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz".map { "\($0) " }.joined()
                + "ÄÖÜäöüß0123456789",
            replacementRange: entry.selectedRange())
        try await settle(4)
        XCTAssertEqual(doc.textLayer(id), text)
        XCTAssertEqual(entry.string, "Abc")
        XCTAssertTrue(window.firstResponder === entry)
        try await enter("d")
        XCTAssertNotEqual(doc.textLayer(id), text)
        XCTAssertTrue(doc.permitsDocumentChange())
    }

    /// The window of the open font list.
    private func fontList() -> NSWindow? {
        NSApp.windows.first { candidate in
            candidate !== window && candidate.isVisible
                && candidate.contentView.map {
                    nodes($0).contains {
                        text($0, "accessibilityIdentifier") == "wss.text.fontDone"
                    }
                } == true
        }
    }

    /// Tab goes from the search through the list to the button; Space there and Escape
    /// finish. The list stands in the editor window, which gets the test's keys.
    func testTheKeyboardReachesAndFinishesTheFontList() throws {
        try run(theKeyboardReachesAndFinishesTheFontList)
    }
    private func theKeyboardReachesAndFinishesTheFontList() async throws {
        try await open()
        var finished = 0
        var chosen: [String] = []
        var accepts = true
        window.contentViewController = nil
        window.contentView = NSHostingView(
            rootView: WSSTextFontListView(
                current: "Didot", sample: "Abc", finished: { finished += 1 }
            ) {
                chosen.append($0)
                $1(accepts)
            })
        try await settle(12)
        let done = try XCTUnwrap(element("wss.text.fontDone"))
        let table = try XCTUnwrap(views(NSTableView.self).first)
        let search = try XCTUnwrap(views(NSTextField.self).first { $0.isEditable })
        XCTAssertTrue(window.makeFirstResponder(search))
        try await tab()
        XCTAssertTrue(focused === table)
        // A visible scroll bar can be a stop of its own.
        try await tab(to: done)
        XCTAssertEqual(finished, 0)
        try await key(49, " ")
        XCTAssertEqual(finished, 1)
        // The arrow keys still apply a font without finishing.
        XCTAssertTrue(window.makeFirstResponder(table))
        try await key(125, "\u{F701}")
        XCTAssertEqual(chosen.count, 1)
        XCTAssertEqual(finished, 1)
        let row = table.selectedRow
        XCTAssertEqual(WSSTextFontList.families[row].name, chosen.last)
        // A refused font does not stay selected.
        accepts = false
        try await key(125, "\u{F701}")
        try await settle(8)
        XCTAssertEqual(chosen.count, 2)
        XCTAssertEqual(WSSTextFontList.families[table.selectedRow].name, "Didot")
        XCTAssertTrue(window.makeFirstResponder(search))
        try await key(53, "\u{1b}")
        XCTAssertEqual(finished, 2)
    }

    func testTheFontListIsFinishedInEveryWayAndGivesTheFocusBack() throws {
        try run(theFontListIsFinishedInEveryWayAndGivesTheFocusBack)
    }
    private func theFontListIsFinishedInEveryWayAndGivesTheFocusBack() async throws {
        try doc.addText()
        id = try XCTUnwrap(doc.identity.layers.last).id
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try await open()
        let log = RuntimeWarningLog()
        defer { XCTAssertEqual(try? log.warnings(), []) }
        let field = try XCTUnwrap(
            views(NSTextField.self).first {
                $0.isEditable
                    && ($0.accessibilityLabel() ?? "").hasPrefix(WSSTextStrings.text("tracking"))
            })
        enum Way: CaseIterable { case press, escapeInSearch, escapeInList, outside }
        for way in Way.allCases {
            let before = try XCTUnwrap(doc.textLayer(id)).text.font
            XCTAssertTrue(window.makeFirstResponder(field))
            press(try XCTUnwrap(element("wss.text.font")))
            for _ in 0..<60 where fontList() == nil { try await settle() }
            let list = try XCTUnwrap(fontList(), "\(way)")
            try await settle(8)
            let table = try XCTUnwrap(
                nodes(list.contentView!).lazy.compactMap { $0 as? NSTableView }.first)
            // Several fonts one after another; the list stays open.
            for name in ["Georgia", "Didot", "Courier New"] {
                let families = WSSTextFontList.families
                let row = try XCTUnwrap(families.firstIndex { $0.name == name })
                table.selectRowIndexes([row], byExtendingSelection: false)
                try await settle(4)
                XCTAssertEqual(doc.textLayer(id)?.text.font.family, name, "\(way)")
                XCTAssertTrue(list.isVisible, "\(way)")
            }
            let done = try XCTUnwrap(
                nodes(list.contentView!).first {
                    text($0, "accessibilityIdentifier") == "wss.text.fontDone"
                })
            XCTAssertEqual(text(done, "accessibilityRole"), "AXButton")
            let name =
                [text(done, "accessibilityLabel"), text(done, "accessibilityTitle")]
            XCTAssertTrue(name.contains(WSSTextStrings.text("fontDone")), "\(name)")
            switch way {
            case .press: press(done)
            case .escapeInSearch, .escapeInList:
                func search(_ view: NSView) -> NSTextField? {
                    if let field = view as? NSTextField, field.isEditable { return field }
                    return view.subviews.lazy.compactMap(search).first
                }
                // The keys of the test do not reach a popover of an inactive app.
                WSSTextFontPicker.closesWithKey = { way == .escapeInList }
                (way == .escapeInList ? table : try XCTUnwrap(search(list.contentView!)))
                    .doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            case .outside:
                WSSTextFontPicker.closesWithKey = { false }
                XCTAssertTrue(window.makeFirstResponder(field))
                // A real click: under macOS 26 SwiftUI does not notice when only the window of
                // the list is closed. Posted, as the pressed button waits for its release.
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    NSApp.postEvent(
                        try XCTUnwrap(
                            NSEvent.mouseEvent(
                                with: type, location: NSPoint(x: 5, y: 5), modifierFlags: [],
                                timestamp: ProcessInfo.processInfo.systemUptime,
                                windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                clickCount: 1, pressure: 1)), atStart: false)
                }
            }
            for _ in 0..<60 where fontList() != nil || doc.textDrag != nil { try await settle() }
            try await settle(8)
            XCTAssertNil(fontList(), "\(way)")
            XCTAssertNil(doc.textDrag, "\(way)")
            XCTAssertEqual(doc.textLayer(id)?.text.font.family, "Courier New", "\(way)")
            if way == .outside {
                XCTAssertTrue(focused === field)
            } else {
                XCTAssertTrue(isFocused(try XCTUnwrap(element("wss.text.font"))), "\(way)")
            }
            // Everything tried out is one Undo step.
            doc.undoManager.undo()
            XCTAssertEqual(doc.textLayer(id)?.text.font, before, "\(way)")
            doc.undoManager.redo()
            XCTAssertEqual(doc.textLayer(id)?.text.font.family, "Courier New", "\(way)")
            doc.undoManager.undo()
            try await settle(4)
        }
    }

    /// Opens the font list of a new text layer, as a user does.
    private func openFontList() async throws -> (list: NSWindow, table: NSTableView) {
        press(try XCTUnwrap(element("wss.text.font")))
        for _ in 0..<60 where fontList() == nil { try await settle() }
        let list = try XCTUnwrap(fontList())
        try await settle(8)
        return (
            list,
            try XCTUnwrap(
                nodes(list.contentView!).lazy.compactMap { $0 as? NSTableView }.first)
        )
    }

    /// Mouse down and up on what is drawn at a row. The list follows the mouse until the
    /// button is released, so this returns after the selection.
    private func click(_ row: Int, in table: NSTableView) throws {
        let list = try XCTUnwrap(table.window)
        let frame = table.rect(ofRow: row).intersection(table.visibleRect)
        XCTAssertGreaterThan(frame.height, 4, "row \(row)")
        let point = table.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: list.windowNumber, context: nil, eventNumber: 0,
                    clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1))
        }
        let cell = try XCTUnwrap(list.contentView?.superview?.hitTest(point))
        XCTAssertTrue(cell.isDescendant(of: table))
        let (down, up) = (try event(.leftMouseDown), try event(.leftMouseUp))
        NSApp.postEvent(up, atStart: false)
        cell.mouseDown(with: down)
    }

    /// The font is applied after the update of the list, not within it.
    func testClickingFontsAppliesThemWithoutPublishingInAViewUpdate() throws {
        try run(clickingFontsAppliesThemWithoutPublishingInAViewUpdate)
    }
    private func clickingFontsAppliesThemWithoutPublishingInAViewUpdate() async throws {
        try doc.addText()
        id = try XCTUnwrap(doc.identity.layers.last).id
        try await open()
        let before = try XCTUnwrap(doc.textLayer(id)).text.font
        let log = RuntimeWarningLog()
        let (list, table) = try await openFontList()
        let visible = table.rows(in: table.visibleRect)
        let rows = (visible.location + 1..<visible.location + visible.length - 1).filter {
            WSSTextFontList.families[$0].name != before.family
        }
        XCTAssertGreaterThan(rows.count, 3)
        // One after another.
        for row in rows.prefix(3) {
            let name = WSSTextFontList.families[row].name
            try click(row, in: table)
            for _ in 0..<60 where doc.textLayer(id)?.text.font.family != name {
                try await settle(1)
            }
            XCTAssertEqual(doc.textLayer(id)?.text.font.family, name)
            XCTAssertEqual(table.selectedRow, row)
            try await settle(4)
            XCTAssertEqual(table.selectedRow, row)
        }
        // Several clicks without a pause: the last one counts.
        for row in rows.prefix(4) { try click(row, in: table) }
        let last = rows.prefix(4).last!
        let name = WSSTextFontList.families[last].name
        for _ in 0..<60 where doc.textLayer(id)?.text.font.family != name { try await settle(1) }
        try await settle(4)
        XCTAssertEqual(doc.textLayer(id)?.text.font.family, name)
        XCTAssertEqual(table.selectedRow, last)
        XCTAssertTrue(list.isVisible)
        // Undo with the list still open takes back all of them, and the list follows.
        doc.undoManager.undo()
        XCTAssertEqual(doc.textLayer(id)?.text.font, before)
        try await settle(8)
        XCTAssertEqual(
            table.selectedRow, WSSTextFontList.families.firstIndex { $0.name == before.family })
        XCTAssertEqual(try log.warnings(), [])
    }

    /// The list goes away in the same moment as the last click: closed and opened again,
    /// another layer selected, or the editor closed.
    func testAClickRightBeforeTheListGoesAwayStaysWithItsLayer() throws {
        try run(aClickRightBeforeTheListGoesAwayStaysWithItsLayer)
    }
    private func aClickRightBeforeTheListGoesAwayStaysWithItsLayer() async throws {
        try doc.addText()
        let other = try XCTUnwrap(doc.identity.layers.last).id
        try doc.addText()
        id = try XCTUnwrap(doc.identity.layers.last).id
        try await open()
        let before = try XCTUnwrap(doc.textLayer(id)).text.font
        let log = RuntimeWarningLog()
        func clickAnother(_ table: NSTableView, _ offset: Int) throws -> String {
            let row = table.rows(in: table.visibleRect).location + offset
            try click(row, in: table)
            return WSSTextFontList.families[row].name
        }
        func done(_ list: NSWindow) throws -> NSObject {
            try XCTUnwrap(
                nodes(list.contentView!).first {
                    text($0, "accessibilityIdentifier") == "wss.text.fontDone"
                })
        }

        // Three times without a pause between the click, the button and the next opening.
        var names: [String] = []
        for offset in 1...3 {
            let (list, table) = try await openFontList()
            names.append(try clickAnother(table, offset))
            press(try done(list))
            for _ in 0..<60 where list.isVisible { try await settle(1) }
        }
        try await settle(8)
        XCTAssertEqual(doc.textLayer(id)?.text.font.family, names[2])
        XCTAssertNil(doc.textDrag)
        XCTAssertTrue(isFocused(try XCTUnwrap(element("wss.text.font"))))
        for name in [names[1], names[0], before.family] {
            doc.undoManager.undo()
            XCTAssertEqual(doc.textLayer(id)?.text.font.family, name)
        }
        try await settle(4)

        // Another layer is selected right after the click.
        var (list, table) = try await openFontList()
        var name = try clickAnother(table, 1)
        doc.select(.layer(other))
        for _ in 0..<60 where list.isVisible { try await settle() }
        try await settle(8)
        XCTAssertEqual(doc.selection, .layer(other))
        XCTAssertEqual(doc.textLayer(id)?.text.font.family, name)
        XCTAssertEqual(doc.textLayer(other)?.text.font, before)
        XCTAssertNil(doc.textDrag)
        doc.undoManager.undo()
        XCTAssertEqual(doc.textLayer(id)?.text.font, before)

        // The editor closes right after the click. As in the app, it finishes editing first.
        doc.select(.layer(id))
        try await settle(8)
        (list, table) = try await openFontList()
        name = try clickAnother(table, 2)
        XCTAssertTrue(doc.finishEditing())
        doc.close()
        controller.close()
        let model = doc.state.workingModel
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(doc.textLayer(id)?.text.font.family, name)
        XCTAssertEqual(doc.textLayer(other)?.text.font, before)
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertNil(doc.textFontChoice)
        XCTAssertEqual(try log.warnings(), [])
    }

    func testEveryControlOfATextLayerHasASpokenName() throws {
        try run(everyControlOfATextLayerHasASpokenName)
    }
    private func everyControlOfATextLayerHasASpokenName() async throws {
        try doc.addText()
        id = try XCTUnwrap(doc.identity.layers.last).id
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try doc.changeText(id, name: "All") {
            $0.gradient = .init()
            $0.motion.hover = .hovering
            $0.motion.rocking = .rocking
            $0.motion.spin = .init()
            $0.relief?.shadow = .init()
            $0.relief?.shadow?.enabled = true
            $0.relief?.outline = .init()
            $0.relief?.outline?.enabled = true
        }
        try await open()
        for arrangement in WSSTextLayer.Arrangement.allCases {
            try doc.setTextArrangement(arrangement, id)
            try await settle(6)
            let roles = [
                "AXSlider", "AXPopUpButton", "AXCheckBox", "AXButton", "AXTextField", "AXTextArea",
                "AXColorWell", "AXMenuButton", "AXRadioGroup",
            ]
            var seen = 0
            for node in nodes(window.contentView!)
            where roles.contains(text(node, "accessibilityRole")) {
                let identifier = text(node, "accessibilityIdentifier")
                guard identifier.hasPrefix("wss.text") || identifier.hasPrefix("wss.musicNotes")
                else { continue }
                seen += 1
                XCTAssertFalse(
                    text(node, "accessibilityLabel").isEmpty
                        && text(node, "accessibilityTitle").isEmpty, identifier)
            }
            XCTAssertGreaterThan(seen, 25, "\(arrangement)")
        }
        let entry = try XCTUnwrap(views(WSSTextEntryView.self).first)
        XCTAssertFalse((entry.accessibilityLabel() ?? "").isEmpty)
    }

    /// The number field is shared. Every enabled one of every layer kind keeps the focus.
    func testReturnKeepsTheFocusInTheNumbersOfAllLayers() throws {
        try run(returnKeepsTheFocusInTheNumbersOfAllLayers)
    }
    private func returnKeepsTheFocusInTheNumbersOfAllLayers() async throws {
        try await open()
        for kind in WSSAddMenuLayer.allCases {
            if let addition = kind.addition {
                try doc.addLayerFromMenu(addition)
            } else {
                try doc.addFog()
            }
            try await settle(6)
            for group in disclosures() ?? [] where text(group, "accessibilityValue") == "0" {
                press(group)
            }
            try await settle(4)
            let content = try XCTUnwrap(
                views(NSScrollView.self).first {
                    $0.documentView.map { document in
                        views(NSTextField.self).contains {
                            $0.isEditable && $0.delegate is WSSParameterTextField.Coordinator
                                && $0.isDescendant(of: document)
                        }
                    } == true
                }, "\(kind)")
            let fields = views(NSTextField.self).filter {
                $0.isEditable && $0.isEnabled && $0.isDescendant(of: content)
                    && $0.delegate is WSSParameterTextField.Coordinator
            }
            XCTAssertGreaterThan(fields.count, 1, "\(kind)")
            var changed = 0
            for field in fields where field.window != nil && field.isEnabled {
                let coordinator = try XCTUnwrap(
                    field.delegate as? WSSParameterTextField.Coordinator)
                let range = coordinator.parent.range
                let value = coordinator.parent.value
                // A small valid step; whole numbers stay whole.
                let step: Float = value + 1 <= range.upperBound ? 1 : -1
                let entry = step + value >= range.lowerBound ? value + step : range.lowerBound
                let before = doc.state.workingRevision
                XCTAssertTrue(window.makeFirstResponder(field), field.accessibilityLabel() ?? "")
                field.currentEditor()?.insertText("\(entry)")
                try await pressReturn()
                let name = "\(kind): \(field.accessibilityLabel() ?? "")"
                XCTAssertTrue(focused === field, name)
                if doc.state.workingRevision != before { changed += 1 }
                if coordinator.hasDraft(in: field) { coordinator.discardDraft(in: field) }
            }
            XCTAssertGreaterThan(changed, 0, "\(kind)")
        }
    }
}
