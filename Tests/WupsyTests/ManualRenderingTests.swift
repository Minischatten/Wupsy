import XCTest

@testable import Wupsy

final class ManualRenderingTests: XCTestCase {
    private var fixtures: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/ManualRendering")
    }

    // MARK: Layout values

    func testContentWidthIsLimitedAndFollowsTheWindow() {
        XCTAssertEqual(ManualRenderStyle.contentWidth(available: 2000, scale: 1), 700)
        XCTAssertEqual(ManualRenderStyle.contentWidth(available: 2000, scale: 1.5), 1050)
        XCTAssertEqual(ManualRenderStyle.contentWidth(available: 500, scale: 1), 444)
        // Tiny windows keep a minimum instead of collapsing.
        XCTAssertEqual(ManualRenderStyle.contentWidth(available: 200, scale: 1.5), 200)
        XCTAssertEqual(ManualRenderStyle.contentWidth(available: 400, scale: 1.5), 316)
    }

    func testSpacingAndMarkerWidths() {
        let heading = ManualBlock.heading(level: 2, id: "a", spans: [])
        let paragraph = ManualBlock.paragraph([])
        XCTAssertEqual(ManualRenderStyle.gap(before: heading, after: nil), 0)
        XCTAssertLessThan(
            ManualRenderStyle.gap(before: paragraph, after: heading),
            ManualRenderStyle.gap(before: heading, after: paragraph))
        XCTAssertGreaterThan(
            ManualRenderStyle.gap(before: heading, after: paragraph),
            ManualRenderStyle.gap(before: paragraph, after: paragraph))
        XCTAssertGreaterThan(
            ManualRenderStyle.markerWidth(ordered: true, start: 8, count: 5),
            ManualRenderStyle.markerWidth(ordered: true, start: 1, count: 5))
        XCTAssertEqual(ManualRenderStyle.headingSize(level: 1), 28)
        for level in 1...3 {
            XCTAssertGreaterThan(
                ManualRenderStyle.headingSize(level: level),
                ManualRenderStyle.headingSize(level: level + 1))
        }
    }

    // MARK: Table widths

    private let columns = [
        ManualTableSizing.Column(ideal: 200, longestWord: 60),
        ManualTableSizing.Column(ideal: 400, longestWord: 90),
    ]

    func testTableKeepsNaturalWidthsWhenItFits() {
        let result = ManualTableSizing.widths(
            columns: columns, available: 700, inset: 10, floor: 84)
        XCTAssertEqual(result.widths, [220, 420])
        XCTAssertFalse(result.overflows)
    }

    func testTableSharesTheSpaceAndRespectsTheMinimum() {
        let result = ManualTableSizing.widths(
            columns: columns, available: 500, inset: 10, floor: 84)
        XCTAssertFalse(result.overflows)
        XCTAssertEqual(result.total, 500, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(result.widths[0], 84)
        XCTAssertGreaterThanOrEqual(result.widths[1], 110)
        XCTAssertLessThan(result.widths[1], 420)
    }

    func testTableScrollsInsteadOfShrinkingBelowTheMinimum() {
        let result = ManualTableSizing.widths(
            columns: columns, available: 150, inset: 10, floor: 84)
        XCTAssertTrue(result.overflows)
        XCTAssertEqual(result.widths, [84, 110])
    }

    func testMeasuringUsesLongestLineAndLongestWord() {
        let column = ManualTableSizing.measure(
            [ManualSpan(text: "short\na much longer second line")], size: 14, bold: false)
        XCTAssertGreaterThan(column.ideal, column.longestWord)
        let bold = ManualTableSizing.measure(
            [ManualSpan(text: "short\na much longer second line")], size: 14, bold: true)
        XCTAssertGreaterThan(bold.ideal, column.ideal)
        let big = ManualTableSizing.measure(
            [ManualSpan(text: "short\na much longer second line")], size: 21, bold: false)
        XCTAssertGreaterThan(big.ideal, column.ideal)
    }

    // MARK: Texts

    func testAccessibilityTextsExistInBothLanguages() {
        for language in ManualLanguage.allCases {
            for text in ManualText.allCases {
                let value = text.text(language: language)
                XCTAssertNotEqual(value, text.rawValue, "\(text) \(language)")
                XCTAssertFalse(value.isEmpty)
            }
        }
        XCTAssertNotEqual(
            ManualText.tableSummary(rows: 3, columns: 2, language: .de),
            ManualText.tableSummary(rows: 3, columns: 2, language: .en))
        XCTAssertTrue(ManualText.tableSummary(rows: 3, columns: 2, language: .en).contains("3"))
    }

    // MARK: Fixtures

    private func fixtureParser() -> ManualParser {
        ManualParser(
            manifest: ManualManifest(
                groups: [
                    .init(
                        id: "fixture", titles: [.de: "Prüfseite", .en: "Fixture"],
                        chapters: [
                            .init(
                                id: "fixture",
                                files: [.de: "FIXTURE-DE.md", .en: "FIXTURE-EN.md"])
                        ])
                ], contexts: []))
    }

    func testFixturesParseInBothLanguagesWithEveryElement() throws {
        let parser = fixtureParser()
        for name in ["FIXTURE-EN.md", "FIXTURE-DE.md"] {
            let text = try String(
                contentsOf: fixtures.appendingPathComponent(name), encoding: .utf8)
            let document = try parser.parse(markdown: text, file: name)
            var levels = Set<Int>()
            var starts: [Int] = []
            var nested = false
            var quote = false
            var tables = 0
            func visit(_ blocks: [ManualBlock]) {
                for block in blocks {
                    switch block {
                    case .heading(let level, _, _): levels.insert(level)
                    case .list(let ordered, let start, let items):
                        if ordered { starts.append(start) }
                        for item in items {
                            if item.blocks.contains(where: {
                                if case .list = $0 { true } else { false }
                            }) {
                                nested = true
                            }
                            visit(item.blocks)
                        }
                    case .quote(let inner):
                        quote = true
                        visit(inner)
                    case .table: tables += 1
                    case .paragraph: break
                    }
                }
            }
            visit(document.blocks)
            XCTAssertEqual(levels, [1, 2, 3, 4], name)
            XCTAssertTrue(starts.contains(5), name)
            XCTAssertTrue(nested, name)
            XCTAssertTrue(quote, name)
            XCTAssertGreaterThanOrEqual(tables, 2, name)
        }
    }

    func testInlineTextExposesOnlyActivatableLinks() throws {
        let parser = fixtureParser()
        let text = try String(
            contentsOf: fixtures.appendingPathComponent("FIXTURE-EN.md"), encoding: .utf8)
        let document = try parser.parse(markdown: text, file: "FIXTURE-EN.md")
        let links = document.blocks.flatMap(\.links)
        XCTAssertFalse(links.isEmpty)
        let activatable = links.filter { link in
            switch link.target {
            case .sameDocument, .chapter, .otherLanguage: return true
            default: return false
            }
        }
        XCTAssertLessThan(activatable.count, links.count, "technical and invalid stay text")
    }

    func testTheSparkleLinkOfBothGuidesOpensInTheBrowserAndSaysSo() throws {
        let library = try ManualLibrary(source: XCTUnwrap(ManualSource.bundled))
        for (language, note) in [
            (ManualLanguage.en, "opens in browser"), (.de, "öffnet im Browser"),
        ] {
            let document = try library.document(chapter: "general", language: language)
            let spans = try XCTUnwrap(
                document.blocks.compactMap { block -> [ManualSpan]? in
                    guard case .paragraph(let spans) = block,
                        spans.contains(where: { $0.link?.target.browserURL != nil })
                    else { return nil }
                    return spans
                }.first)
            let shown = ManualInlineText.make(spans, size: 14)
            XCTAssertEqual(
                shown.links.values.compactMap(\.browserURL?.absoluteString),
                ["https://sparkle-project.org/"])
            // Only VoiceOver gets the note; both ways lead to the same target.
            XCTAssertFalse(String(shown.text.characters).contains(note))
            let links = ManualLinkItem.items(in: spans)
            XCTAssertEqual(links.map(\.target), Array(shown.links.values))
            XCTAssertEqual(links.map { $0.label(language: language) }, ["Sparkle, " + note])
        }
    }

    func testOnlyHTTPSBecomesAWebLink() {
        func links(_ address: String) -> Int {
            let link = ManualLink(destination: address, target: .external(url: address))
            return ManualInlineText.make([ManualSpan(text: "x", link: link)], size: 14).links.count
        }
        XCTAssertEqual(links("https://example.com"), 1)
        XCTAssertEqual(links("HTTPS://example.com"), 1)
        for address in ["http://example.com", "https:", "ftp://example.com", "file:///tmp"] {
            XCTAssertEqual(links(address), 0, address)
        }
    }

    func testLinksInTableCellsReachTheLinkHandlerInAllGuides() throws {
        let library = try ManualLibrary(source: XCTUnwrap(ManualSource.bundled))
        var checked = 0
        for document in try library.allDocuments() {
            for case .table(let table) in document.blocks {
                for row in [table.header] + table.rows {
                    for cell in row {
                        let navigable = cell.compactMap(\.link).filter(\.target.isNavigable)
                        let styled = ManualInlineText.make(cell, size: 14)
                        XCTAssertEqual(styled.links.count, navigable.count, document.file)
                        for target in navigable.map(\.target) {
                            XCTAssertTrue(styled.links.values.contains(target), document.file)
                        }
                        checked += navigable.count
                    }
                }
            }
        }
        XCTAssertGreaterThan(checked, 0, "the guides link to chapters from tables")
    }
}
