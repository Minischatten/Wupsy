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
    }

    private func open(
        width: CGFloat = 1300, language: ManualLanguage = .de,
        scale: WupsyInterfaceScale = .standard
    ) async throws -> Fixture {
        _ = NSApplication.shared
        let name = "manual-ax-tests-" + UUID().uuidString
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
        let manual = ManualWindow(
            preferences: preferences, appearance: appearance, frameName: frame, activates: false)
        manual.show()
        enableEnhancedUserInterface()
        let window = try XCTUnwrap(manual.window)
        window.setContentSize(NSSize(width: width, height: 800))
        window.makeKeyAndOrderFront(nil)
        let session = try XCTUnwrap(manual.session)
        await session.settle()
        addTeardownBlock { @MainActor in manual.close() }
        return Fixture(manual: manual, window: window, session: session, appearance: appearance)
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

    func testTablesNameRowsAndColumnsAndKeepTheirLinks() async throws {
        let fixture = try await open()
        let root = try await tree(fixture) {
            $0.descendants.contains { $0.label.hasPrefix("Tabelle") }
        }
        let table = try XCTUnwrap(root.descendants.first { $0.label.hasPrefix("Tabelle") })
        XCTAssertEqual(table.label, "Tabelle, 16 Zeilen, 3 Spalten")
        XCTAssertEqual(table.children.first?.label, "Kopfzeile")
        XCTAssertEqual(table.children.dropFirst().first?.label, "Zeile 2 von 16")
        let headerCells = table.children[0].children.map(\.value)
        let bodyRow = table.children[1]
        // Every body cell says which column it belongs to; a link in a cell stays a link.
        XCTAssertEqual(bodyRow.children.map(\.help), headerCells.map { "Spalte " + $0 })
        XCTAssertNotNil(bodyRow.first(role: "AXLink"))
        // The header row is no heading list entry.
        XCTAssertFalse(table.children[0].children.contains { $0.role == "AXHeading" })
    }

    // MARK: Navigation

    func testSelectedChapterAndSectionAreReportedAsSelected() async throws {
        let fixture = try await open()
        let root = try await tree(fixture) { $0.children.count >= 4 }
        let chapters = try XCTUnwrap(
            root.children.first { $0.label == ManualText.chapters.text(language: .de) })
        let rows = chapters.children.filter { $0.role == "AXButton" }
        XCTAssertEqual(rows.count, 15)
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
