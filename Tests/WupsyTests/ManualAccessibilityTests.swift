import SwiftUI
import XCTest

@testable import Wupsy

/// The real accessibility tree of the manual window, as VoiceOver reads it: walked through
/// `accessibilityChildren` of the hosted window with `AXEnhancedUserInterface` on, like the other
/// accessibility tests of the project. These tests do not replace a check with VoiceOver itself.
@MainActor final class ManualAccessibilityTests: XCTestCase {
    struct Node {
        let object: NSObject
        let role: String
        let subrole: String
        let label: String
        let value: String
        let help: String
        let selected: Bool
        let headingLevel: Int?
        let children: [Node]

        var descendants: [Node] { children + children.flatMap(\.descendants) }

        func first(role: String, label: String? = nil) -> Node? {
            descendants.first { $0.role == role && (label == nil || $0.label == label) }
        }
    }

    private func read(_ object: NSObject, _ key: String) -> String {
        guard object.responds(to: Selector(key)) else { return "" }
        let found = object.value(forKey: key)
        if let number = found as? NSNumber { return number.stringValue }
        return found as? String ?? ""
    }

    private func node(_ element: Any, depth: Int = 0) -> Node? {
        guard depth < 16, let object = element as? NSObject else { return nil }
        let role = read(object, "accessibilityRole")
        var children: [Node] = []
        if object.responds(to: NSSelectorFromString("accessibilityChildren")),
            let found = object.value(forKey: "accessibilityChildren") as? [Any]
        {
            children = found.prefix(400).compactMap { node($0, depth: depth + 1) }
        }
        let level =
            role == "AXHeading"
            ? (object.accessibilityAttributeValue(
                NSAccessibility.Attribute(rawValue: "AXHeadingLevel")) as? Int) : nil
        let selected =
            object.responds(to: NSSelectorFromString("isAccessibilitySelected"))
            ? ((object.value(forKey: "accessibilitySelected") as? Bool) ?? false) : false
        return Node(
            object: object, role: role, subrole: read(object, "accessibilitySubrole"),
            label: read(object, "accessibilityLabel"), value: read(object, "accessibilityValue"),
            help: read(object, "accessibilityHelp"), selected: selected, headingLevel: level,
            children: children)
    }

    private struct Fixture {
        let manual: ManualWindow
        let window: NSWindow
        let session: ManualSession
        let appearance: WupsyAppearance
        let settings: Settings
    }

    /// Stands in for the system settings, so the tests do not depend on those of the computer.
    private final class Settings {
        var voiceOver = false
        var keyboardNavigation = false
        var assistance: ManualAssistance?
    }

    private func open(
        width: CGFloat = 1300, language: ManualLanguage = .de,
        scale: WupsyInterfaceScale = .standard, keyboardNavigation: Bool = false,
        openInBrowser: @escaping (URL) -> Void = { _ in }
    ) async throws -> Fixture {
        _ = NSApplication.shared
        let name = testDomain("manual-ax-tests")
        let defaults = UserDefaults(suiteName: name)!
        let frame = "ManualAXTest" + UUID().uuidString
        addTeardownBlock {
            defaults.removePersistentDomain(forName: name)
            UserDefaults.standard.removeObject(forKey: "NSWindow Frame " + frame)
        }
        let appearance = WupsyAppearance(defaults: defaults)
        appearance.scale = scale
        let preferences = ManualPreferences(defaults: defaults)
        preferences.language = language
        let settings = Settings()
        settings.keyboardNavigation = keyboardNavigation
        let manual = ManualWindow(
            preferences: preferences, appearance: appearance, frameName: frame, activates: false,
            openInBrowser: openInBrowser,
            assistance: {
                let assistance = ManualAssistance(
                    voiceOver: { settings.voiceOver },
                    keyboardNavigation: { settings.keyboardNavigation })
                settings.assistance = assistance
                return assistance
            })
        manual.show()
        enableEnhancedUserInterface()
        let window = try XCTUnwrap(manual.window)
        window.setContentSize(NSSize(width: width, height: 800))
        window.makeKeyAndOrderFront(nil)
        let session = try XCTUnwrap(manual.session)
        await session.settle()
        addTeardownBlock { @MainActor in manual.close() }
        return Fixture(
            manual: manual, window: window, session: session, appearance: appearance,
            settings: settings)
    }

    /// Waits until the tree satisfies a condition (SwiftUI builds it after the layout).
    private func tree(
        _ fixture: Fixture, until condition: (Node) -> Bool = { _ in true }
    ) async throws -> Node {
        var last: Node?
        for _ in 0..<40 {
            fixture.window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(nanoseconds: 100_000_000)
            if let root = node(fixture.window), let hosting = root.children.first,
                condition(hosting)
            {
                return hosting
            }
            last = node(fixture.window)
        }
        return try XCTUnwrap(last?.children.first, "no accessibility tree")
    }

    private func labels(_ node: Node, _ language: ManualLanguage) -> [String] {
        node.children.map { "\($0.role):\($0.label)" }
    }

    // MARK: Regions

    func testWindowHasLabelledRegionsInReadingOrder() async throws {
        for language in ManualLanguage.allCases {
            let fixture = try await open(language: language)
            let root = try await tree(fixture) { $0.children.count >= 4 }
            XCTAssertEqual(
                labels(root, language),
                [
                    "AXGroup:" + ManualText.toolbar.text(language: language),
                    "AXScrollArea:" + ManualText.chapters.text(language: language),
                    "AXScrollArea:" + ManualText.reading.text(language: language),
                    "AXScrollArea:" + ManualText.onThisPage.text(language: language),
                ], "\(language)")
            XCTAssertEqual(fixture.window.title, ManualText.windowTitle.text(language: language))
            fixture.manual.close()
        }
    }

    func testToolbarControlsAreLabelledOnceAndFlat() async throws {
        let fixture = try await open()
        let root = try await tree(fixture) { $0.children.count >= 4 }
        let toolbar = try XCTUnwrap(root.children.first)
        let roles = toolbar.children.map { $0.role }
        XCTAssertEqual(
            roles,
            ["AXButton", "AXButton", "AXButton", "AXTextField", "AXRadioGroup", "AXButton"])
        XCTAssertEqual(toolbar.children[1].label, ManualText.back.text(language: .de))
        XCTAssertEqual(toolbar.children[2].label, ManualText.forward.text(language: .de))
        XCTAssertEqual(toolbar.children[3].label, ManualText.searchPlaceholder.text(language: .de))
        // The language switch is named once, not "Handbuchsprache, Handbuchsprache".
        XCTAssertEqual(toolbar.children[4].label, ManualText.language.text(language: .de))
        XCTAssertEqual(toolbar.children[4].children.map(\.label), ["DE", "EN"])
        // The segment that is on is reported as such.
        XCTAssertEqual(toolbar.children[4].children.map(\.value), ["1", "0"])
    }

    // MARK: Reading area

    func testParticleHeadingLevelsInBothLanguages() async throws {
        for language in [ManualLanguage.de, .en] {
            let fixture = try await open(language: language)
            fixture.session.navigate(chapter: "particles")
            await fixture.session.settle()
            let title = language == .de ? "Partikel in Wupsy" : "Particles in Wupsy"
            let band = language == .de ? "Lichtband" : "Light Band"
            let structure = language == .de ? "Bandstruktur" : "Band structure"
            let start = try await tree(fixture) {
                $0.first(role: "AXHeading", label: title) != nil
            }
            XCTAssertEqual(start.first(role: "AXHeading", label: title)?.headingLevel, 1)
            fixture.session.navigate(section: language == .de ? "lichtband" : "light-band")
            await fixture.session.settle()
            let section = try await tree(fixture) {
                $0.first(role: "AXHeading", label: structure) != nil
            }
            XCTAssertEqual(section.first(role: "AXHeading", label: band)?.headingLevel, 2)
            XCTAssertEqual(section.first(role: "AXHeading", label: structure)?.headingLevel, 3)
        }
    }

    func testReadingAreaHasRealHeadingsAndNoTextAreas() async throws {
        let fixture = try await open()
        let root = try await tree(fixture) {
            $0.first(role: "AXHeading", label: "Wupsy-Benutzeranleitung") != nil
        }
        let reading = try XCTUnwrap(
            root.children.first { $0.label == ManualText.reading.text(language: .de) })
        // Selectable text must not be a text area: VoiceOver would have to enter it.
        XCTAssertNil(reading.first(role: "AXTextArea"))
        XCTAssertNil(reading.first(role: "AXTextField"))
        let headings = reading.descendants.filter { $0.role == "AXHeading" }
        XCTAssertEqual(headings.first?.label, "Wupsy-Benutzeranleitung")
        XCTAssertEqual(headings.first?.headingLevel, 1)
        XCTAssertTrue(headings.dropFirst().contains { $0.headingLevel == 2 })
        // No static text that only repeats the static text it contains.
        for text in reading.descendants where text.role == "AXStaticText" {
            XCTAssertFalse(
                text.children.contains { $0.role == "AXStaticText" && $0.value == text.value },
                text.value)
        }
    }

    func testInternalLinksAreExposedAsLinks() async throws {
        let fixture = try await open()
        let root = try await tree(fixture) {
            $0.first(role: "AXLink", label: "Editor-Anleitung") != nil
        }
        let reading = try XCTUnwrap(
            root.children.first { $0.label == ManualText.reading.text(language: .de) })
        // Links stay links inside the reading area (VoiceOver link rotor, VO+Space). The rotor
        // elements are SwiftUI's own and cannot be pressed from a test; activation itself is
        // covered by the session tests and by the manual VoiceOver check.
        let links = reading.descendants.filter { $0.role == "AXLink" }
        XCTAssertTrue(links.contains { $0.label == "Editor-Anleitung" })
        XCTAssertTrue(links.contains { $0.label == "English" })
        XCTAssertTrue(links.allSatisfy { !$0.label.isEmpty })
    }

    func testWebLinksSayThatTheyOpenInTheBrowser() async throws {
        for (language, label) in [
            (ManualLanguage.de, "Sparkle, öffnet im Browser"), (.en, "Sparkle, opens in browser"),
        ] {
            let fixture = try await open(language: language)
            let document = try XCTUnwrap(fixture.session.document)
            // The acknowledgements are the last section of the guide.
            let section = try XCTUnwrap(ManualOutline.items(of: document).last)
            fixture.session.navigate(section: section.id)
            let root = try await tree(fixture) { $0.first(role: "AXLink", label: label) != nil }
            XCTAssertNotNil(root.first(role: "AXLink", label: label), label)
        }
    }

    func testTablesNameRowsAndColumnsAndKeepTheirLinks() async throws {
        let fixture = try await open()
        let root = try await tree(fixture) {
            $0.descendants.contains { $0.label.hasPrefix("Tabelle") }
        }
        let table = try XCTUnwrap(root.descendants.first { $0.label.hasPrefix("Tabelle") })
        XCTAssertEqual(table.label, "Tabelle, 17 Zeilen, 3 Spalten")
        XCTAssertEqual(table.children.first?.label, "Kopfzeile")
        XCTAssertEqual(table.children.dropFirst().first?.label, "Zeile 2 von 17")
        let headerCells = table.children[0].children.map(\.value)
        let bodyRow = table.children[1]
        // Every body cell says which column it belongs to; a link in a cell stays a link.
        XCTAssertEqual(bodyRow.children.map(\.help), headerCells.map { "Spalte " + $0 })
        XCTAssertNotNil(bodyRow.first(role: "AXLink"))
        // The header row is no heading list entry.
        XCTAssertFalse(table.children[0].children.contains { $0.role == "AXHeading" })
    }

    // MARK: Whole chapters and links

    /// Every text of a block in the order it has to be read: role and text.
    private func expected(_ blocks: [ManualBlock], _ language: ManualLanguage) -> [String] {
        func rich(_ spans: [ManualSpan], heading: Bool = false) -> [String] {
            let text = spans.map(\.text).joined()
            let links = ManualLinkItem.items(in: spans)
            let onlyLink = !heading && links.count == 1 && links[0].text == text
            return
                (onlyLink || text.isEmpty
                ? [] : [(heading ? "AXHeading " : "AXStaticText ") + text])
                + links.map { "AXLink " + $0.label(language: language) }
        }
        return blocks.flatMap { block -> [String] in
            switch block {
            case .heading(_, _, let spans): return rich(spans, heading: true)
            case .paragraph(let spans): return rich(spans)
            case .quote(let blocks): return expected(blocks, language)
            case .table(let table):
                return ([table.header] + table.rows).flatMap { $0.flatMap { rich($0) } }
            case .list(let ordered, let start, let items):
                return items.enumerated().flatMap { index, item in
                    (ordered ? ["AXStaticText \(start + index)."] : [])
                        + expected(item.blocks, language)
                }
            }
        }
    }

    private func texts(_ root: Node, _ language: ManualLanguage) -> [String] {
        let reading = root.children.first {
            $0.label == ManualText.reading.text(language: language)
        }
        func ordered(_ node: Node) -> [Node] { [node] + node.children.flatMap(ordered) }
        return (reading.map(ordered) ?? []).compactMap { node in
            switch node.role {
            // An empty table cell is an element too, but there is nothing to read.
            case "AXStaticText": return node.value.isEmpty ? nil : "AXStaticText " + node.value
            case "AXHeading", "AXLink": return node.role + " " + node.label
            default: return nil
            }
        }
    }

    func testKeyboardNavigationMakesEveryTextOfEveryChapterReadableInOrder() async throws {
        for language in ManualLanguage.allCases {
            let fixture = try await open(language: language, keyboardNavigation: true)
            for chapter in fixture.session.manifest.chapters.map(\.id) {
                fixture.session.navigate(chapter: chapter)
                await fixture.session.settle()
                let wanted = expected(
                    try XCTUnwrap(fixture.session.document).blocks, language)
                XCTAssertGreaterThan(wanted.count, 10, chapter)
                let found = texts(
                    try await tree(fixture) { self.texts($0, language) == wanted }, language)
                XCTAssertEqual(found.count, wanted.count, "\(chapter) \(language)")
                if let index = zip(found, wanted).enumerated().first(where: { $1.0 != $1.1 }) {
                    XCTFail("\(chapter) \(language) \(index.offset): \(index.element)")
                }
            }
            fixture.manual.close()
        }
    }

    /// VoiceOver does not simply follow the tree: a scroll area hands out its children in an order
    /// of its own, by their place on the page. So this order is read here, at several widths,
    /// because it depends on where the links wrap.
    func testVoiceOverMovesThroughEveryChapterInReadingOrder() async throws {
        for language in ManualLanguage.allCases {
            let fixture = try await open(language: language, keyboardNavigation: true)
            for chapter in fixture.session.manifest.chapters.map(\.id) {
                fixture.session.navigate(chapter: chapter)
                await fixture.session.settle()
                let wanted = expected(
                    try XCTUnwrap(fixture.session.document).blocks, language)
                for width in chapter == "general" ? [1300, 1000, 820] : [1000] {
                    fixture.window.setContentSize(NSSize(width: CGFloat(width), height: 800))
                    let root = try await tree(fixture) {
                        self.texts($0, language) == wanted
                            && self.readingElements($0, language).map(\.text) == wanted
                    }
                    let place = "\(chapter) \(language) \(width)"
                    let found = readingElements(root, language)
                    XCTAssertEqual(found.count, wanted.count, place)
                    if let index = zip(found.map(\.text), wanted).enumerated()
                        .first(where: { $1.0 != $1.1 })
                    {
                        XCTFail("\(place) \(index.offset): \(index.element)")
                    }
                    checkFrames(root, language, place)
                }
            }
            fixture.manual.close()
        }
    }

    private func frame(_ object: NSObject) -> CGRect {
        (object.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue ?? .null
    }

    private func readingElements(
        _ root: Node, _ language: ManualLanguage
    ) -> [(text: String, frame: CGRect)] {
        func walk(_ object: NSObject) -> [(text: String, frame: CGRect)] {
            let role = read(object, "accessibilityRole")
            let value = read(object, "accessibilityValue")
            var own: [(text: String, frame: CGRect)] = []
            if role == "AXStaticText", !value.isEmpty {
                own = [(role + " " + value, frame(object))]
            } else if role == "AXHeading" || role == "AXLink" {
                own = [(role + " " + read(object, "accessibilityLabel"), frame(object))]
            }
            let key = "accessibilityChildrenInNavigationOrder"
            let children =
                object.responds(to: NSSelectorFromString(key))
                ? object.value(forKey: key) as? [NSObject] : nil
            return own + (children ?? []).flatMap(walk)
        }
        let reading = root.children.first {
            $0.label == ManualText.reading.text(language: language)
        }
        return reading.map { walk($0.object) } ?? []
    }

    /// What VoiceOver marks is not larger than what it says: a link does not reach into other
    /// lines, table rows and list items do not reach into the next one.
    private func checkFrames(_ root: Node, _ language: ManualLanguage, _ place: String) {
        for element in readingElements(root, language) where element.text.hasPrefix("AXLink") {
            XCTAssertLessThan(element.frame.height, 20, "\(place) \(element.text)")
        }
        let reading = root.children.first {
            $0.label == ManualText.reading.text(language: language)
        }
        for parent in reading.map({ [$0] + $0.descendants }) ?? [] {
            let groups = parent.children.filter { $0.role == "AXGroup" }
            for (upper, lower) in zip(groups, groups.dropFirst()) {
                XCTAssertGreaterThanOrEqual(
                    frame(upper.object).minY + 1, frame(lower.object).maxY,
                    "\(place) \(upper.label) \(lower.label)")
            }
        }
    }

    /// The frame of a link is the link itself: VoiceOver draws its cursor there.
    func testLinkElementsAreAsLargeAsTheirText() async throws {
        let fixture = try await open(keyboardNavigation: true)
        defer { fixture.manual.close() }
        func link(_ root: Node) -> Node? { root.first(role: "AXLink", label: "Editor-Anleitung") }
        let root = try await tree(fixture) { link($0) != nil }
        let element = try XCTUnwrap(link(root)).object
        let frame = try XCTUnwrap(element.value(forKey: "accessibilityFrame") as? NSValue).rectValue
        XCTAssertEqual(frame.height, 17, accuracy: 2)
        XCTAssertEqual(frame.width, 105, accuracy: 3)
    }

    func testChangingTheSettingsChangesTheLoadingAndKeepsThePlace() async throws {
        let fixture = try await open()
        fixture.session.navigate(chapter: "editor")
        await fixture.session.settle()
        let document = try XCTUnwrap(fixture.session.document)
        let all = expected(document.blocks, .de).count
        let section = try XCTUnwrap(
            ManualOutline.items(of: document).last { $0.level == 2 })
        fixture.session.navigate(section: section.id)
        try await Task.sleep(nanoseconds: 900_000_000)
        let entry = fixture.session.history[fixture.session.historyIndex]
        let partly = try await tree(fixture)
        XCTAssertLessThan(texts(partly, .de).count, all)

        for (voiceOver, keyboard) in [
            (true, false), (false, false), (false, true), (true, true), (false, false),
        ] {
            fixture.settings.voiceOver = voiceOver
            fixture.settings.keyboardNavigation = keyboard
            // Nobody calls refresh: the open manual has to notice it by itself.
            let whole = voiceOver || keyboard
            let root = try await tree(fixture) { (self.texts($0, .de).count == all) == whole }
            XCTAssertEqual(texts(root, .de).count == all, whole, "\(voiceOver) \(keyboard)")
            try await Task.sleep(nanoseconds: 900_000_000)
            XCTAssertEqual(fixture.session.activeSection, section.id, "\(voiceOver) \(keyboard)")
            XCTAssertEqual(
                fixture.session.history[fixture.session.historyIndex], entry,
                "\(voiceOver) \(keyboard)")
        }
    }

    /// The keyboard focus is a reading position too, also after a jump from another chapter.
    /// SwiftUI only completes Tab inside the event loop of the app.
    func testTheFocusOnALinkIsReportedAfterAJump() throws {
        var result: Result<Void, Error> = .success(())
        Task { @MainActor in
            do { try await focusOnALinkIsReportedAfterAJump() } catch { result = .failure(error) }
            NSApp.stop(nil)
            // `stop` takes effect after the next event.
            if let event = NSEvent.otherEvent(
                with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0)
            {
                NSApp.postEvent(event, atStart: false)
            }
        }
        _ = NSApplication.shared
        NSApp.run()
        try result.get()
    }

    private func focusOnALinkIsReportedAfterAJump() async throws {
        // The test process is never the active app, and the system setting must not decide
        // about the result.
        var restore: [() -> Void] = []
        defer { for undo in restore.reversed() { undo() } }
        for (type, name): (AnyClass, String) in [
            (NSApplication.self, "isActive"), (NSWindow.self, "isKeyWindow"),
            (NSApplication.self, "isFullKeyboardAccessEnabled"),
            (NSWindow.self, "_allowsAnyValidResponder"),
        ] {
            let method = try XCTUnwrap(
                class_getInstanceMethod(type, NSSelectorFromString(name)), name)
            let old = method_getImplementation(method)
            let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
            method_setImplementation(method, imp_implementationWithBlock(yes))
            restore.append { method_setImplementation(method, old) }
        }
        let fixture = try await open(keyboardNavigation: true)
        defer { fixture.manual.close() }
        let key = try XCTUnwrap(
            class_getInstanceMethod(
                NSApplication.self, #selector(getter: NSApplication.keyWindow)))
        let old = method_getImplementation(key)
        let window = fixture.window
        let shown: @convention(block) (AnyObject) -> NSWindow? = { _ in window }
        method_setImplementation(key, imp_implementationWithBlock(shown))
        restore.append { method_setImplementation(key, old) }
        window.makeKeyAndOrderFront(nil)
        let session = fixture.session
        for chapter in ["editor", "general"] {
            session.navigate(chapter: chapter)
            await session.settle()
            try await Task.sleep(nanoseconds: 900_000_000)
        }
        XCTAssertEqual(session.history[session.historyIndex].block, 0)
        for _ in 0..<150 where session.history[session.historyIndex].block == 0 {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                fixture.window.sendEvent(
                    try XCTUnwrap(
                        NSEvent.keyEvent(
                            with: type, location: .zero, modifierFlags: [],
                            timestamp: ProcessInfo.processInfo.systemUptime,
                            windowNumber: fixture.window.windowNumber, context: nil,
                            characters: "\t", charactersIgnoringModifiers: "\t",
                            isARepeat: false, keyCode: 48)))
            }
            try await Task.sleep(nanoseconds: 30_000_000)
        }
        let document = try XCTUnwrap(session.document)
        let block = try XCTUnwrap(session.history[session.historyIndex].block)
        XCTAssertGreaterThan(block, 0, "Tab never reached a link")
        XCTAssertEqual(
            session.activeSection, ManualOutline.activeItem(in: document, block: block))
    }

    func testAssistanceIsReleasedWithTheWindow() async throws {
        let fixture = try await open(keyboardNavigation: true)
        weak var assistance: ManualAssistance?
        assistance = fixture.settings.assistance
        XCTAssertEqual(assistance?.needsWholeChapter, true)
        fixture.settings.assistance = nil
        fixture.manual.close()
        for _ in 0..<30 where assistance != nil {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertNil(assistance)
    }

    func testTheArrivalNamesTheReadingAreaAndTheChapter() throws {
        let library = try ManualLibrary(source: XCTUnwrap(ManualSource.bundled))
        XCTAssertEqual(
            ManualDocumentView.arrivalText(try library.document(chapter: "editor", language: .de)),
            "Handbuchtext, Nativer Editor")
    }

    // MARK: Navigation

    func testSelectedChapterAndSectionAreReportedAsSelected() async throws {
        let fixture = try await open()
        let root = try await tree(fixture) { $0.children.count >= 4 }
        let chapters = try XCTUnwrap(
            root.children.first { $0.label == ManualText.chapters.text(language: .de) })
        let rows = chapters.children.filter { $0.role == "AXButton" }
        XCTAssertEqual(rows.count, 16)
        XCTAssertEqual(rows.filter(\.selected).map(\.label), ["Wupsy-Benutzeranleitung"])
        fixture.session.navigate(chapter: "editor")
        await fixture.session.settle()
        let updated = try await tree(fixture) {
            $0.children.first { $0.label == ManualText.chapters.text(language: .de) }?.children
                .first { $0.selected }?.label == "Nativer Editor"
        }
        let outline = try XCTUnwrap(updated.children.last)
        XCTAssertEqual(outline.label, ManualText.onThisPage.text(language: .de))
        XCTAssertEqual(outline.children.filter { $0.role == "AXButton" && $0.selected }.count, 1)
        XCTAssertEqual(outline.children.filter { $0.role == "AXHeading" }.count, 1)
    }

    func testNarrowWindowKeepsTheRegionsItShowsAndLabelsThem() async throws {
        let fixture = try await open(width: 700)
        let root = try await tree(fixture) { $0.children.count >= 2 }
        let names = root.children.map(\.label)
        XCTAssertEqual(names.first, ManualText.toolbar.text(language: .de))
        XCTAssertTrue(names.contains(ManualText.reading.text(language: .de)))
        // The sidebars that do not fit are left out of the tree, not left behind unlabelled.
        for child in root.children where child.role == "AXScrollArea" {
            XCTAssertFalse(child.label.isEmpty)
        }
        XCTAssertTrue(fixture.session.showsChapters, "the choice is unchanged")
    }

    func testAllScalesGiveTheSameStructure() async throws {
        var shapes: [[String]] = []
        for scale in WupsyInterfaceScale.allCases {
            let fixture = try await open(width: 1500, scale: scale)
            let root = try await tree(fixture) { $0.children.count >= 4 }
            shapes.append(root.children.map { "\($0.role):\($0.label)" })
            fixture.manual.close()
        }
        XCTAssertEqual(Set(shapes).count, 1, "\(shapes)")
    }

    // MARK: Search

    func testSearchFieldAndClearButtonAreLabelled() async throws {
        let fixture = try await open()
        fixture.session.searchText = "farbe"
        await fixture.session.settleSearch()
        let root = try await tree(fixture) {
            $0.first(role: "AXButton", label: ManualText.searchClear.text(language: .de)) != nil
        }
        let toolbar = try XCTUnwrap(root.children.first)
        XCTAssertEqual(
            toolbar.first(role: "AXTextField")?.label,
            ManualText.searchPlaceholder.text(language: .de))
        XCTAssertNotNil(
            toolbar.first(role: "AXButton", label: ManualText.searchClear.text(language: .de)))
    }

    func testResultsReplaceTheChapterListAndAreOperableByTheirRows() async throws {
        let fixture = try await open()
        fixture.session.searchText = "reflexionsfarbe"
        await fixture.session.settleSearch()
        let results = ManualText.searchResults.text(language: .de)
        let root = try await tree(fixture) { $0.descendants.contains { $0.label == results } }
        XCTAssertNil(root.children.first { $0.label == ManualText.chapters.text(language: .de) })
        let panel = try XCTUnwrap(root.descendants.first { $0.label == results })
        let status = try XCTUnwrap(panel.first(role: "AXHeading"))
        XCTAssertEqual(
            status.label, ManualText.resultCount(fixture.session.searchHits.count, language: .de))
        let rows = panel.descendants.filter { $0.role == "AXButton" }
        XCTAssertEqual(rows.count, fixture.session.searchHits.count)
        for (row, hit) in zip(rows, fixture.session.searchHits) {
            XCTAssertTrue(row.label.contains(hit.chapterTitle))
            XCTAssertTrue(row.label.contains(hit.sectionTitle))
        }
        // Activating a row opens the result and marks it as selected; the list stays.
        // (SwiftUI's own row elements cannot be pressed from a test: the row's action is the
        // session call that its Button makes.)
        fixture.session.open(hit: fixture.session.searchHits[1])
        await fixture.session.settle()
        XCTAssertEqual(fixture.session.selectedHit, fixture.session.searchHits[1].id)
        let after = try await tree(fixture) {
            $0.descendants.first { $0.label == results }?.descendants
                .filter { $0.role == "AXButton" && $0.selected }.count == 1
        }
        let selected = after.descendants.first { $0.label == results }?.descendants
            .first { $0.role == "AXButton" && $0.selected }
        XCTAssertEqual(selected?.label, rows[1].label)
        // Ending the search brings the chapter list back.
        fixture.session.clearSearch()
        let back = try await tree(fixture) {
            $0.children.contains { $0.label == ManualText.chapters.text(language: .de) }
        }
        XCTAssertNil(back.descendants.first { $0.label == results })
    }

    func testResultsStayReachableWhenTheChapterListIsHidden() async throws {
        let fixture = try await open()
        fixture.session.showsChapters = false
        fixture.session.searchText = "reflexionsfarbe"
        await fixture.session.settleSearch()
        let results = ManualText.searchResults.text(language: .en)
        _ = results
        let label = ManualText.searchResults.text(language: .de)
        let root = try await tree(fixture) { $0.descendants.contains { $0.label == label } }
        let panel = try XCTUnwrap(root.descendants.first { $0.label == label })
        XCTAssertFalse(panel.descendants.filter { $0.role == "AXButton" }.isEmpty)
        // The floating panel can be closed with a labelled button; the search itself stays.
        let hide = try XCTUnwrap(
            panel.first(role: "AXButton", label: ManualText.searchHide.text(language: .de)))
        _ = hide.object.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
        XCTAssertTrue(fixture.session.resultsHidden)
        XCTAssertTrue(fixture.session.isSearching)
        XCTAssertFalse(fixture.session.showsChapters, "the sidebar choice is untouched")
    }

    func testResultsAreSearchedAndLabelledInTheChosenLanguage() async throws {
        let fixture = try await open(language: .en)
        fixture.session.searchText = "interface size"
        await fixture.session.settleSearch()
        let label = ManualText.searchResults.text(language: .en)
        let root = try await tree(fixture) { $0.descendants.contains { $0.label == label } }
        let panel = try XCTUnwrap(root.descendants.first { $0.label == label })
        XCTAssertEqual(
            panel.first(role: "AXHeading")?.label,
            ManualText.resultCount(fixture.session.searchHits.count, language: .en))
    }

    func testAnnouncementsAreOneShortSentenceAndOnlyWithVoiceOver() {
        XCTAssertEqual(
            ManualSearchAnnouncement.text(count: 3, query: "x", language: .de), "3 Ergebnisse")
        XCTAssertEqual(
            ManualSearchAnnouncement.text(count: 1, query: "x", language: .en), "1 result")
        XCTAssertEqual(
            ManualSearchAnnouncement.text(count: 0, query: "abc", language: .de),
            "Keine Treffer für „abc“.")
        // The wait after the last keystroke is long enough to skip typing, short enough to help.
        XCTAssertGreaterThanOrEqual(ManualSearchAnnouncement.quietTime, 500_000_000)
        XCTAssertLessThanOrEqual(ManualSearchAnnouncement.quietTime, 1_500_000_000)
    }

    func testAccessibilityTextsExistInBothLanguages() {
        for text in [ManualText.reading, .toolbar, .tableHeaderRow, .tableRow, .tableColumn] {
            for language in ManualLanguage.allCases {
                XCTAssertNotEqual(text.text(language: language), text.rawValue)
            }
            XCTAssertNotEqual(text.text(language: .de), text.text(language: .en), text.rawValue)
        }
        XCTAssertEqual(ManualText.tableRow(2, of: 5, language: .en), "Row 3 of 5")
        XCTAssertEqual(ManualText.tableRow(0, of: 5, language: .de), "Kopfzeile")
        XCTAssertEqual(ManualText.tableColumn("Name", language: .de), "Spalte Name")
    }
}
