import AppKit
import Carbon.HIToolbox
import XCTest

@testable import Wupsy

@MainActor extension XCTestCase {
    fileprivate func makeManual(_ frame: String) -> ManualWindow {
        _ = NSApplication.shared
        let name = testDomain("manual-shortcut-tests")
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock {
            defaults.removePersistentDomain(forName: name)
            UserDefaults.standard.removeObject(forKey: "NSWindow Frame " + frame)
        }
        return ManualWindow(
            library: { try ManualLibrary(source: XCTUnwrap(ManualSource.bundled)) },
            preferences: ManualPreferences(defaults: defaults),
            appearance: WupsyAppearance(defaults: defaults), frameName: frame, activates: false)
    }

    fileprivate func openManual(_ frame: String) async throws -> (
        ManualWindow, ManualNSWindow, ManualSession
    ) {
        let manual = makeManual(frame)
        manual.show()
        let window = try XCTUnwrap(manual.window as? ManualNSWindow)
        let session = try XCTUnwrap(manual.session)
        await session.settle()
        session.navigate(chapter: "editor")
        await session.settle()
        return (manual, window, session)
    }

    /// A key press with the characters and marks that macOS itself gives it in the current layout.
    fileprivate func realKey(
        _ code: UInt16, _ modifiers: NSEvent.ModifierFlags, fromProgram: Bool = false
    ) throws -> NSEvent {
        let key = try XCTUnwrap(
            CGEvent(
                keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: code,
                keyDown: true))
        key.flags.formUnion(CGEventFlags(rawValue: UInt64(modifiers.rawValue)))
        // macOS adds this unnamed mark when a program creates the event.
        let mark = CGEventFlags(rawValue: 0x2000_0000)
        if fromProgram { key.flags.formUnion(mark) } else { key.flags.subtract(mark) }
        return try XCTUnwrap(NSEvent(cgEvent: key))
    }
}

/// Back and forward in the manual with events as real keys produce them.
@MainActor final class ManualShortcutTests: XCTestCase {
    private func check(_ back: KeyboardLayout.Key, _ forward: KeyboardLayout.Key, frame: String)
        async throws
    {
        let (manual, window, session) = try await openManual(frame)
        for fromProgram in [false, true] {
            let left = try realKey(back.code, back.held.union(.command), fromProgram: fromProgram)
            XCTAssertTrue(window.performKeyEquivalent(with: left), "\(back)")
            await session.settle()
            XCTAssertEqual(session.chapterID, "general", "\(back)")
            let right = try realKey(
                forward.code, forward.held.union(.command), fromProgram: fromProgram)
            XCTAssertTrue(window.performKeyEquivalent(with: right), "\(forward)")
            await session.settle()
            XCTAssertEqual(session.chapterID, "editor", "\(forward)")
        }
        manual.window?.performClose(nil)
        XCTAssertFalse(manual.isOpen)
    }

    func testRealArrowKeysGoBackAndForward() async throws {
        let marks = try realKey(123, .command).modifierFlags
        XCTAssertTrue(
            marks.isSuperset(of: [.command, .numericPad, .function]), "marks of a real arrow key")
        try await check(
            .init(code: 123, held: []), .init(code: 124, held: []), frame: "ManualTestRealArrows")
    }

    func testRealBracketKeysGoBackAndForward() async throws {
        let layout = try XCTUnwrap(KeyboardLayout.current)
        let back = try XCTUnwrap(layout.keys(typing: "[").first)
        let forward = try XCTUnwrap(layout.keys(typing: "]").first)
        try await check(back, forward, frame: "ManualTestRealBrackets")
    }

    func testOtherArrowCombinationsAreLeftAlone() throws {
        let others: [NSEvent.ModifierFlags] = [
            [], .shift, .option, .control, [.command, .shift], [.command, .option],
            [.command, .control],
            [.command, .option, .shift], [.command, .capsLock],
        ]
        for code: UInt16 in [123, 124] {
            for modifiers in others {
                XCTAssertNil(
                    ManualHistoryKey(try realKey(code, modifiers), editsText: false),
                    "\(code) \(modifiers)")
            }
        }
        // Up and down, Home and End carry the same marks.
        for code: UInt16 in [125, 126, 115, 119] {
            XCTAssertNil(ManualHistoryKey(try realKey(code, .command), editsText: false), "\(code)")
        }
    }

    func testArrowsInTheSearchFieldMoveTheInsertionPoint() async throws {
        let (manual, window, session) = try await openManual("ManualTestSearchArrows")
        defer { manual.window?.performClose(nil) }
        session.requestSearchFocus()
        for _ in 0..<100 where (window.firstResponder as? NSText)?.isEditable != true {
            try await Task.sleep(for: .milliseconds(20))
        }
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        editor.insertText("rain", replacementRange: editor.selectedRange())
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 4, length: 0))
        for (code, position): (UInt16, Int) in [(123, 0), (124, 4)] {
            let key = try realKey(code, .command)
            XCTAssertFalse(window.performKeyEquivalent(with: key))
            // The text only processes events that name its window.
            let inWindow = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: key.modifierFlags, timestamp: 0,
                    windowNumber: window.windowNumber, context: nil,
                    characters: key.characters ?? "",
                    charactersIgnoringModifiers: key.charactersIgnoringModifiers ?? "",
                    isARepeat: false,
                    keyCode: code))
            editor.keyDown(with: inWindow)
            XCTAssertEqual(editor.selectedRange(), NSRange(location: position, length: 0))
        }
        XCTAssertEqual(session.chapterID, "editor")
        // The brackets with Command never belong to the text and keep working.
        let bracket = try XCTUnwrap(KeyboardLayout.current?.keys(typing: "[").first)
        XCTAssertTrue(
            window.performKeyEquivalent(
                with: try realKey(bracket.code, bracket.held.union(.command))))
        await session.settle()
        XCTAssertEqual(session.chapterID, "general")
    }

    /// Every key with every modifier, in layouts that type the brackets in different ways.
    func testBracketsInDifferentKeyboardLayouts() throws {
        let option: NSEvent.ModifierFlags = .option
        let layouts: [(String, NSEvent.ModifierFlags)] = [
            ("US", []), ("ABC", []), ("Dvorak", []), ("2SetHangul", []), ("German", option),
            ("Austrian", option),
            ("SwissGerman", option), ("SwissFrench", option), ("Spanish-ISO", option),
            ("Swedish", option),
            ("Italian-Pro", option), ("French", [.option, .shift]),
        ]
        for (name, held) in layouts {
            let layout = try XCTUnwrap(KeyboardLayout(name: name), name)
            XCTAssertTrue(layout.keys(typing: "[").contains { $0.held == held }, name)
            var found: [ManualHistoryKey: Set<KeyboardLayout.Key>] = [:]
            for key in KeyboardLayout.allKeys {
                func direction(_ modifiers: NSEvent.ModifierFlags) throws -> ManualHistoryKey? {
                    ManualHistoryKey(
                        try layout.event(key, adding: modifiers), editsText: false,
                        typed: layout.typed)
                }
                if let match = try direction(.command) { found[match, default: []].insert(key) }
                for others: NSEvent.ModifierFlags in [
                    [], [.command, .control], [.command, .capsLock], [.command, .function],
                ] {
                    XCTAssertNil(try direction(others), "\(name) \(key) \(others)")
                }
            }
            // Exactly the keys that type a bracket, and nothing else.
            XCTAssertEqual(found[.back], Set(layout.keys(typing: "[")), name)
            XCTAssertEqual(found[.forward], Set(layout.keys(typing: "]")), name)
        }
    }
}

/// Typing in the search field of the manual and the ways out of it, with real window events.
@MainActor final class ManualSearchFocusTests: XCTestCase {
    private var manual: ManualWindow!
    private var window: ManualNSWindow!
    private var session: ManualSession!
    private var log: RuntimeWarningLog!

    private func open(_ frame: String) async throws {
        log = RuntimeWarningLog()
        (manual, window, session) = try await openManual(frame)
        session.setLanguage(.de)
        await session.settle()
        window.setContentSize(NSSize(width: 1180, height: 760))
        try await pause()
    }

    override func tearDown() async throws {
        window?.performClose(nil)
        (manual, window, session) = (nil, nil, nil)
        // No key may publish a change during a view update. Other messages stay visible: jumps in
        // the text can log one about `onChange`, also without any key.
        if let log {
            let warnings = try log.warnings()
            XCTAssertEqual(warnings.filter { $0.contains("Publishing changes") }, [])
            for other in warnings where !other.contains("Publishing changes") {
                print("Other runtime message:", other)
            }
        }
        log = nil
    }

    private var editor: NSTextView? {
        (window.firstResponder as? NSTextView).flatMap { $0.isEditable ? $0 : nil }
    }

    private func pause() async throws { try await Task.sleep(for: .milliseconds(200)) }

    private func wait(
        _ what: String, line: UInt = #line, until condition: () -> Bool
    ) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), what, line: line)
    }

    private func send(
        _ characters: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = [],
        held: Bool = false
    ) throws {
        window.sendEvent(
            try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: characters,
                    charactersIgnoringModifiers: characters, isARepeat: held, keyCode: code)))
    }

    private func down(held: Bool = false) throws {
        try send(
            String(UnicodeScalar(NSDownArrowFunctionKey)!), 125, [.numericPad, .function],
            held: held)
    }

    private func up(held: Bool = false) throws {
        try send(
            String(UnicodeScalar(NSUpArrowFunctionKey)!), 126, [.numericPad, .function], held: held)
    }

    private var place: Int? {
        session.searchHits.firstIndex { $0.id == session.selectedHit }
    }

    /// From the left or, if negative, the right edge and from the top edge of the window content.
    private func click(_ x: CGFloat, _ y: CGFloat) throws {
        let size = try XCTUnwrap(window.contentView).bounds.size
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: type,
                    location: NSPoint(x: x < 0 ? size.width + x : x, y: size.height - y),
                    modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1,
                    pressure: 1))
        }
        // A text field waits for the button to come up in the event queue; others get it here.
        NSApp.postEvent(try event(.leftMouseUp), atStart: false)
        window.sendEvent(try event(.leftMouseDown))
        if let up = NSApp.nextEvent(
            matching: .leftMouseUp, until: nil, inMode: .eventTracking, dequeue: true)
        {
            window.sendEvent(up)
        }
    }

    /// The list of results is on screen with its rows and takes a click at this place, given like
    /// in `click`. The results of the session are ready earlier, before SwiftUI draws them.
    private func resultRowTakesClicks(_ x: CGFloat, _ y: CGFloat) -> Bool {
        guard let content = window.contentView, let frame = content.superview else { return false }
        let point = NSPoint(x: x, y: content.bounds.height - y)
        func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
        func area(_ view: NSView) -> NSRect { view.convert(view.bounds, to: nil) }
        let all = views(content)
        let lists = all.filter { $0 is ManualSearchArea.Marker && area($0).contains(point) }
        let target = content.hitTest(frame.convert(point, from: nil))
        // The reading area scrolls as well, also below the floating list: only the scroll view
        // inside the list counts. Without rows its content is not taller than itself.
        return all.contains { view in
            guard let scroll = view as? NSScrollView, let rows = scroll.documentView,
                area(scroll).contains(point), rows.bounds.height > scroll.bounds.height
            else { return false }
            return lists.contains { area($0).contains(area(scroll)) }
                && target?.isDescendant(of: scroll) == true
        }
    }

    private func find(_ text: String = "") async throws {
        try send("f", 3, .command)
        try await wait("⌘F puts the focus into the field") { editor != nil }
        try await pause()
        guard !text.isEmpty else { return }
        for character in text { try send(String(character), 0) }
        try await wait("the field takes typed text") { session.searchText == text }
        await session.settleSearch()
        XCTAssertFalse(session.searchHits.isEmpty)
    }

    /// The field has really lost the keyboard: typing changes nothing, and ⌘← goes back again.
    private func assertLeft(_ what: String, line: UInt = #line) async throws {
        try await wait("\(what) leaves the field", line: line) { editor == nil }
        try await pause()
        XCTAssertNil(editor, "\(what): the focus stays away", line: line)
        let text = session.searchText
        try send("x", 7)
        try await pause()
        XCTAssertEqual(
            session.searchText, text, "\(what): typing no longer reaches the field", line: line)
        session.navigate(chapter: "general")
        await session.settle()
        session.navigate(chapter: "slime")
        await session.settle()
        XCTAssertTrue(
            window.performKeyEquivalent(with: try realKey(123, .command)), what, line: line)
        await session.settle()
        XCTAssertEqual(session.chapterID, "general", "\(what): back", line: line)
        XCTAssertTrue(
            window.performKeyEquivalent(with: try realKey(124, .command)), what, line: line)
        await session.settle()
        XCTAssertEqual(session.chapterID, "slime", "\(what): forward", line: line)
    }

    func testEscapeLeavesTheEmptyField() async throws {
        try await open("ManualTestEscapeEmpty")
        for _ in 0..<2 {  // ⌘F works again afterwards.
            try await find()
            try send("\u{1b}", 53)
            try await assertLeft("Escape")
        }
    }

    func testEscapeLeavesTheFilledFieldAndEndsTheSearch() async throws {
        try await open("ManualTestEscapeFilled")
        for _ in 0..<2 {
            try await find("rain")
            try send("\u{1b}", 53)
            try await wait("the text is gone") { session.searchText.isEmpty }
            XCTAssertFalse(session.isSearching)
            XCTAssertTrue(session.searchHits.isEmpty)
            try await assertLeft("Escape")
        }
    }

    func testClicksOutsideLeaveTheFieldAndKeepTheSearch() async throws {
        try await open("ManualTestClicksOutside")
        let places: [(String, CGFloat, CGFloat)] = [
            ("reading area", 560, 400), ("outline", -110, 130), ("toolbar", 300, 20),
            ("toolbar button", -30, 22),
        ]
        for (place, x, y) in places {
            session.navigate(chapter: "editor")
            await session.settle()
            try await find("rain")
            let hits = session.searchHits.map(\.id)
            let section = session.activeSection
            let outline = session.showsOutline
            try click(x, y)
            try await pause()
            if place == "outline" {
                XCTAssertNotEqual(session.activeSection, section, "the click itself works")
            }
            XCTAssertEqual(session.showsOutline != outline, place == "toolbar button", place)
            try await assertLeft(place)
            XCTAssertEqual(session.searchText, "rain", place)
            XCTAssertTrue(session.isSearching, place)
            XCTAssertEqual(session.searchHits.map(\.id), hits, place)
            // ⌘F selects the kept text, so that typing replaces it.
            try await find()
            XCTAssertEqual(editor?.selectedRange(), NSRange(location: 0, length: 4), place)
            try send("\u{1b}", 53)
            try await wait("Escape leaves the field") { editor == nil }
        }
    }

    func testAClickOnAChapterLeavesTheField() async throws {
        try await open("ManualTestChapterClick")
        session.navigate(chapter: "bubbles")
        await session.settle()
        try await find()
        try click(110, 180)
        await session.settle()
        XCTAssertNotEqual(session.chapterID, "bubbles", "the click itself works")
        try await assertLeft("chapter")
    }

    func testResultsCanBeChosenByClickAndKeyboard() async throws {
        try await open("ManualTestResults")
        for showsChapters in [true, false] {  // results in the sidebar and floating
            session.showsChapters = showsChapters
            session.navigate(chapter: "editor")
            await session.settle()
            try await find("editor")
            let hits = session.searchHits.map(\.id)
            XCTAssertGreaterThan(hits.count, 5)
            try await wait("the result is ready for the click") { resultRowTakesClicks(150, 120) }
            // The click lies in the first row. Which result belongs there is known before it.
            let expected = try XCTUnwrap(session.searchHits.first)
            let earlierScroll = session.scrollRequest?.serial
            try click(150, 120)
            try await wait("the click chooses a result") { session.selectedHit != nil }
            await session.settle()
            let clicked = try XCTUnwrap(session.searchHits.first { $0.id == session.selectedHit })
            XCTAssertEqual(session.chapterID, clicked.chapterID)
            XCTAssertEqual(clicked.id, expected.id, "the clicked result is selected")
            XCTAssertEqual(session.chapterID, expected.chapterID, "its chapter is open")
            XCTAssertEqual(session.scrollRequest?.block, expected.block, "its place is open")
            XCTAssertNotEqual(session.scrollRequest?.serial, earlierScroll, "the click opened it")
            XCTAssertNotNil(editor, "the results belong to the search")
            try down()
            try await wait("↓ goes on") { session.selectedHit != clicked.id }
            try send("\r", 36)
            await session.settle()
            let opened = try XCTUnwrap(session.searchHits.first { $0.id == session.selectedHit })
            XCTAssertEqual(session.chapterID, opened.chapterID)
            XCTAssertEqual(session.searchText, "editor")
            XCTAssertEqual(session.searchHits.map(\.id), hits)
            try click(560, 700)
            try await assertLeft("reading area")
            try await find()
            try send("\u{1b}", 53)
            try await wait("Escape leaves the field") { editor == nil }
        }
    }

    /// No pause between the keys: each one has taken effect before the next one arrives.
    func testFastAndHeldArrowKeysMoveOnePlaceEach() async throws {
        try await open("ManualTestFastArrows")
        try await find("editor")
        let count = session.searchHits.count
        XCTAssertGreaterThan(count, 12)
        for expected in 0..<8 {
            try down(held: expected > 0)
            XCTAssertEqual(place, expected)
        }
        var expected = 7
        for goesDown in [false, true, true, false, false, false, true, false, true, true] {
            if goesDown { try down() } else { try up() }
            expected += goesDown ? 1 : -1
            XCTAssertEqual(place, expected, "change of direction")
        }
        for _ in 0..<(count + 5) { try down(held: true) }
        XCTAssertEqual(place, count - 1, "held until the end")
        for step in 1..<count {
            try up(held: true)
            XCTAssertEqual(place, count - 1 - step)
        }
        try await pause()
        XCTAssertEqual(place, 0, "nothing follows later")
        XCTAssertEqual(session.searchText, "editor")
        XCTAssertNotNil(editor)
    }

    func testReturnRightAfterArrowKeysOpensThatResult() async throws {
        try await open("ManualTestFastReturn")
        try await find("editor")
        let hits = session.searchHits
        for (keys, expected) in [(3, 2), (4, 6), (1, 7)] {
            let entries = session.history.count
            for _ in 0..<keys { try down() }
            try send("\r", 36)
            XCTAssertEqual(session.selectedHit, hits[expected].id)
            XCTAssertEqual(session.chapterID, hits[expected].chapterID)
            XCTAssertEqual(session.history.count, entries + 1, "opened once")
            XCTAssertEqual(session.history.last?.block, hits[expected].block)
        }
        await session.settle()
        try await pause()
        XCTAssertEqual(session.selectedHit, hits[7].id)
        XCTAssertEqual(session.searchHits.map(\.id), hits.map(\.id))
    }

    func testEscapeRightAfterArrowKeysEndsTheSearchForGood() async throws {
        try await open("ManualTestFastEscape")
        for _ in 0..<2 {
            try await find("editor")
            for _ in 0..<5 { try down(held: true) }
            try up()
            try send("\u{1b}", 53)
            XCTAssertEqual(session.searchText, "")
            XCTAssertFalse(session.isSearching)
            XCTAssertNil(session.selectedHit)
            XCTAssertFalse(session.holdsSearchData)
            try await pause()
            XCTAssertNil(session.selectedHit, "no key acts later")
            XCTAssertTrue(session.searchHits.isEmpty)
            XCTAssertFalse(session.holdsSearchData)
            XCTAssertNil(editor)
        }
    }

    func testANewSearchIsUntouchedByTheKeysOfTheOneBefore() async throws {
        try await open("ManualTestNewSearch")
        for runs in [false, true] {  // ended with results, and ended while it still runs
            if runs {
                try await find()
                for character in "editor" { try send(String(character), 0) }
            } else {
                try await find("editor")
            }
            try down()
            try down()
            try send("\u{1b}", 53)
            XCTAssertEqual(session.searchText, "")
            try await wait("Escape leaves the field") { editor == nil }
            try send("f", 3, .command)
            try await wait("⌘F gives an empty field") { editor?.string == "" }
            try await pause()
            for character in "farbe" { try send(String(character), 0) }
            await session.settleSearch()
            try await pause()
            XCTAssertEqual(session.searchText, "farbe")
            XCTAssertNil(session.selectedHit, "the new search starts without a selection")
            let hits = session.searchHits
            XCTAssertGreaterThan(hits.count, 2)
            try down()
            try down()
            XCTAssertEqual(place, 1)
            // Another word in the same field: the selection never points to a missing result.
            try send("a", 0, .command)
            (window.firstResponder as? NSTextView)?.selectAll(nil)
            try send("x", 7)
            try down()
            await session.settleSearch()
            XCTAssertEqual(session.searchText, "x")
            if let selected = session.selectedHit {
                XCTAssertTrue(session.searchHits.contains { $0.id == selected })
            }
            try send("\u{1b}", 53)
            try await wait("Escape leaves the field") { editor == nil }
        }
    }

    func testClosingRightAfterKeysChangesNothingLaterAndReleasesEverything() async throws {
        weak var weakSession: ManualSession?
        weak var weakView: NSView?
        for waits in [false, true] {
            try await open("ManualTestCloseAfterKeys")
            try await find("editor")
            for _ in 0..<5 { try down(held: true) }
            XCTAssertEqual(place, 4)
            (weakSession, weakView) = (session, window.contentView)
            // Keys that are still noted when the window closes are dropped.
            if waits {
                session.note(.up)
                session.note(.escape)
            }
            let closed = session!
            manual.close()
            XCTAssertNil(manual.session)
            XCTAssertNil(closed.selectedHit)
            try await pause()
            XCTAssertNil(closed.selectedHit)
            XCTAssertFalse(closed.holdsSearchData)
            XCTAssertNil(closed.document)
            XCTAssertEqual(closed.searchText, "editor")
            (manual, window, session) = (nil, nil, nil)
        }
        try await wait("the session and its chapter are released") { weakSession == nil }
        try await wait("the SwiftUI view is released") { weakView == nil }
    }

    /// A key that does not come through the event of the window is not lost either.
    func testAKeyOutsideAnEventIsCarriedOutInOrder() async throws {
        try await open("ManualTestNotedKeys")
        try await find("editor")
        for key in [ManualSearchKey.down, .down, .down, .up] { session.note(key) }
        XCTAssertNil(session.selectedHit)
        try await wait("carried out without a further event") { place == 1 }
        session.note(.down)
        try down()
        XCTAssertEqual(place, 3, "earlier keys come first")
    }

    func testTheActiveFieldEditsTextAsUsual() async throws {
        try await open("ManualTestEditing")
        try await find("rain")
        let field = try XCTUnwrap(editor)
        let arrow: NSEvent.ModifierFlags = [.command, .numericPad, .function]
        try send(String(UnicodeScalar(NSLeftArrowFunctionKey)!), 123, arrow)
        XCTAssertEqual(field.selectedRange(), NSRange(location: 0, length: 0))
        try send("t", 17)
        try send(String(UnicodeScalar(NSRightArrowFunctionKey)!), 124, arrow)
        XCTAssertEqual(field.selectedRange(), NSRange(location: 5, length: 0))
        try send("\u{7f}", 51)
        try await wait("typing and deleting") { session.searchText == "trai" }
        let center = field.convert(NSPoint(x: field.bounds.midX, y: field.bounds.midY), to: nil)
        let height = try XCTUnwrap(window.contentView).bounds.height
        try click(center.x, height - center.y)
        try await pause()
        XCTAssertNotNil(editor, "a click into the field keeps the focus")
        XCTAssertEqual(session.searchText, "trai")
        XCTAssertEqual(session.chapterID, "editor")
        let end = field.convert(NSPoint(x: field.bounds.maxX, y: field.bounds.midY), to: nil)
        try click(end.x + 17, height - end.y)
        try await wait("the clear button empties the field") { session.searchText.isEmpty }
        try await pause()
        XCTAssertNotNil(editor, "after clearing, typing goes on")
    }
}

/// A keyboard layout of macOS, read without selecting it.
@MainActor private struct KeyboardLayout {
    struct Key: Hashable, CustomStringConvertible {
        let code: UInt16
        private let raw: UInt
        var held: NSEvent.ModifierFlags { .init(rawValue: raw) }
        var description: String { "key \(code) with \(raw)" }

        init(code: UInt16, held: NSEvent.ModifierFlags) {
            self.code = code
            raw = held.rawValue
        }
    }

    /// The main block of the keyboard.
    static let allKeys = (UInt16(0)...50).flatMap { code in
        [[], .shift, .option, [.option, .shift]].map { Key(code: code, held: $0) }
    }
    static var current: Self? {
        Self(source: TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue())
    }

    private let data: Data

    init?(name: String) {
        let filter =
            [kTISPropertyInputSourceID as String: "com.apple.keylayout." + name] as CFDictionary
        let sources =
            TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource]
        guard let source = sources?.first else { return nil }
        self.init(source: source)
    }

    private init?(source: TISInputSource) {
        guard let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else {
            return nil
        }
        data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
    }

    /// The keys that type the character, each with exactly the modifiers it needs.
    func keys(typing character: String) -> [Key] {
        Self.allKeys.filter { key in
            text(key.code, key.held) == character
                && (key.held.isEmpty || text(key.code, []) != character)
        }
    }

    func typed(_ event: NSEvent, _ modifiers: NSEvent.ModifierFlags) -> String? {
        text(event.keyCode, modifiers)
    }

    func event(_ key: Key, adding modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
        let flags = key.held.union(modifiers)
        return try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: 0,
                context: nil, characters: text(key.code, flags),
                charactersIgnoringModifiers: text(key.code, flags.intersection(.shift)),
                isARepeat: false,
                keyCode: key.code))
    }

    private func text(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags) -> String {
        var state = 0
        for (flag, bit) in [
            (NSEvent.ModifierFlags.command, cmdKey), (.shift, shiftKey), (.option, optionKey),
            (.control, controlKey), (.capsLock, alphaLock),
        ] where modifiers.contains(flag) { state |= bit }
        var dead: UInt32 = 0
        var length = 0
        var units = [UniChar](repeating: 0, count: 8)
        let status = data.withUnsafeBytes { bytes in
            UCKeyTranslate(
                bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress!, code,
                UInt16(kUCKeyActionDown),
                UInt32(state >> 8), UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysMask),
                &dead, units.count, &length, &units)
        }
        return status == noErr ? String(utf16CodeUnits: units, count: length) : ""
    }
}

/// A newly opened manual never starts in the search field, where ⌘← and ⌘→ belong to the
/// insertion point. The keyboard navigation setting and the screen size are only simulated.
@MainActor final class ManualOpeningFocusTests: XCTestCase {
    private static let small = NSSize(width: 1024, height: 674)
    private static let large = NSSize(width: 1920, height: 1055)
    private var restore: [() -> Void] = []
    private var log: RuntimeWarningLog!

    override func setUp() async throws {
        _ = NSApplication.shared
        log = RuntimeWarningLog()
    }

    override func tearDown() async throws {
        endSimulation()
        XCTAssertEqual(try log.warnings().filter { $0.contains("Publishing changes") }, [])
        log = nil
    }

    private func endSimulation() {
        for undo in restore.reversed() { undo() }
        restore = []
    }

    private func replace(_ type: AnyClass, _ name: String, _ block: Any) throws {
        let method = try XCTUnwrap(class_getInstanceMethod(type, NSSelectorFromString(name)), name)
        let old = method_setImplementation(method, imp_implementationWithBlock(block))
        restore.append { method_setImplementation(method, old) }
    }

    private func simulate(navigation: Bool, screen: NSSize) throws {
        endSimulation()
        let answer: @convention(block) (AnyObject) -> Bool = { _ in navigation }
        try replace(NSApplication.self, "isFullKeyboardAccessEnabled", answer)
        try replace(NSWindow.self, "_allowsAnyValidResponder", answer)
        let visible: @convention(block) (AnyObject) -> NSRect = { _ in
            NSRect(origin: .zero, size: screen)
        }
        try replace(NSScreen.self, "visibleFrame", visible)
    }

    private func save(_ frame: String) {
        UserDefaults.standard.set(
            "60 60 1000 620 0 0 1024 674 ", forKey: "NSWindow Frame " + frame)
    }

    private func parts(_ manual: ManualWindow) throws -> (ManualNSWindow, ManualSession) {
        (try XCTUnwrap(manual.window as? ManualNSWindow), try XCTUnwrap(manual.session))
    }

    private func editor(_ window: NSWindow) -> NSTextView? {
        (window.firstResponder as? NSTextView).flatMap { $0.isEditable ? $0 : nil }
    }

    private func find(_ window: ManualNSWindow) throws -> Bool {
        window.performKeyEquivalent(
            with: try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: "f",
                    charactersIgnoringModifiers: "f", isARepeat: false, keyCode: 3)))
    }

    private func waitForField(_ window: NSWindow, _ what: String, line: UInt = #line) async throws
        -> NSTextView
    {
        for _ in 0..<100 where editor(window) == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        return try XCTUnwrap(
            editor(window), "\(what): ⌘F puts the focus into the field", line: line)
    }

    /// Back to the chapter before and forward again with the real arrow keys.
    private func assertArrowsNavigate(
        _ window: ManualNSWindow, _ session: ManualSession, _ what: String, line: UInt = #line
    ) async throws {
        XCTAssertNil(editor(window), "\(what): the search field has the focus", line: line)
        session.navigate(chapter: "general")
        await session.settle()
        session.navigate(chapter: "slime")
        await session.settle()
        for (code, chapter): (UInt16, String) in [(123, "general"), (124, "slime")] {
            XCTAssertTrue(
                window.performKeyEquivalent(with: try realKey(code, .command)),
                "\(what): key \(code)", line: line)
            await session.settle()
            XCTAssertEqual(session.chapterID, chapter, "\(what): key \(code)", line: line)
        }
        XCTAssertNil(editor(window), "\(what): the focus stays away", line: line)
    }

    /// Small and large screen, with and without a saved frame, opened twice each.
    private func checkOpening(navigation: Bool) async throws {
        for screen in [Self.small, Self.large] {
            for saved in [false, true] {
                try simulate(navigation: navigation, screen: screen)
                let frame = "ManualTestOpening\(navigation)\(Int(screen.width))\(saved)"
                let manual = makeManual(frame)
                if saved { save(frame) }
                for opening in ["first", "second"] {
                    let what = "\(frame) \(opening)"
                    manual.show()
                    let (window, session) = try parts(manual)
                    XCTAssertNil(editor(window), "\(what): right after opening")
                    await session.settle()
                    try await Task.sleep(for: .milliseconds(200))
                    if navigation {
                        // The place that AppKit chose, as before.
                        XCTAssertFalse(window.firstResponder === window, what)
                    }
                    try await assertArrowsNavigate(window, session, what)
                    XCTAssertTrue(try find(window))
                    let field = try await waitForField(window, what)
                    field.insertText("rain", replacementRange: field.selectedRange())
                    XCTAssertEqual(session.searchText, "rain", what)
                    XCTAssertFalse(
                        window.performKeyEquivalent(with: try realKey(123, .command)),
                        "\(what): ⌘← belongs to the edited text")
                    XCTAssertEqual(session.chapterID, "slime", what)
                    window.performClose(nil)
                    XCTAssertFalse(manual.isOpen, what)
                }
            }
        }
    }

    func testOpeningWithoutKeyboardNavigation() async throws {
        try await checkOpening(navigation: false)
    }

    func testOpeningWithKeyboardNavigation() async throws {
        try await checkOpening(navigation: true)
    }

    func testOpeningAtAPlace() async throws {
        for navigation in [false, true] {
            try simulate(navigation: navigation, screen: Self.small)
            let frame = "ManualTestOpeningPlace\(navigation)"
            let manual = makeManual(frame)
            save(frame)
            manual.show()
            manual.session?.setLanguage(.en)
            manual.close()
            for (place, show) in [
                ("section", { manual.show(chapter: "editor", anchor: "rejected-input") }),
                ("chapter", { manual.show(chapter: "editor") }),
                ("context", { manual.show(context: "does.not.exist") }),
            ] {
                let what = "\(frame) \(place)"
                show()
                let (window, session) = try parts(manual)
                XCTAssertNil(editor(window), what)
                await session.settle()
                try await Task.sleep(for: .milliseconds(200))
                XCTAssertEqual(session.chapterID, place == "context" ? "general" : "editor", what)
                let block = session.history[session.historyIndex].block ?? 0
                XCTAssertEqual(block > 0, place == "section", what)
                try await assertArrowsNavigate(window, session, what)
                window.performClose(nil)
            }
        }
    }

    func testFindRightAfterOpeningReachesTheField() async throws {
        for navigation in [false, true] {
            try simulate(navigation: navigation, screen: Self.small)
            let frame = "ManualTestOpeningFind\(navigation)"
            let manual = makeManual(frame)
            save(frame)
            manual.show()
            let (window, session) = try parts(manual)
            XCTAssertTrue(try find(window), "without waiting for anything")
            _ = try await waitForField(window, frame)
            await session.settle()
            try await Task.sleep(for: .milliseconds(300))
            let field = try XCTUnwrap(editor(window), "\(frame): the field keeps the focus")
            field.insertText("rain", replacementRange: field.selectedRange())
            XCTAssertEqual(session.searchText, "rain")
            window.performClose(nil)
        }
    }

    /// Showing an open manual again, also one that is not visible at the moment, is no opening.
    func testAnOpenManualKeepsItsFocus() async throws {
        for navigation in [false, true] {
            try simulate(navigation: navigation, screen: Self.small)
            let frame = "ManualTestOpeningKept\(navigation)"
            let manual = makeManual(frame)
            save(frame)
            manual.show()
            let (window, session) = try parts(manual)
            await session.settle()
            XCTAssertTrue(try find(window))
            let field = try await waitForField(window, frame)
            field.insertText("rain", replacementRange: field.selectedRange())
            for hidden in [false, true] {
                for show in [{ manual.show() }, { manual.show(chapter: "editor") }] {
                    if hidden { window.orderOut(nil) }
                    show()
                    await session.settle()
                    try await Task.sleep(for: .milliseconds(200))
                    XCTAssertTrue(manual.window === window)
                    XCTAssertTrue(editor(window) === field, "\(frame) hidden \(hidden)")
                    XCTAssertEqual(session.searchText, "rain")
                }
            }
            window.performClose(nil)
        }
    }
}
