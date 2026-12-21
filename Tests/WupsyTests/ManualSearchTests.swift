import SwiftUI
import XCTest

@testable import Wupsy

/// The search core, on parsed fixtures and on the bundled manual.
final class ManualSearchCoreTests: XCTestCase {
    static let guideDE = """
        # Übungsleitfaden

        Einleitung mit **Fett**schrift und *kursivem* Text.

        ## Größe ändern

        Die Straße wird über [diesen Link](ALPHA-DE.md#eins) geändert und `Inline-Code` genutzt.

        - Liste Punkt Mandelbrot
        - Zweiter Punkt

        > Zitat über Wasserfall

        | Name | Wert |
        |---|---|
        | Zeile Quarzglas | 12 |

        ## Anderes

        Wasserfall noch einmal. Wasserfall am Ende. Café 👩‍👩‍👧 Ende.

        ### Wasserfall Unterabschnitt

        Nur ein Absatz.
        """

    static let guideEN = """
        # Training guide

        Introduction with plain text.

        ## Change size

        The street is changed.
        """

    static func parser() throws -> ManualParser {
        let manifest = ManualManifest(
            groups: [
                .init(
                    id: "all", titles: [.de: "Alle", .en: "All"],
                    chapters: [
                        .init(id: "alpha", files: [.de: "ALPHA-DE.md", .en: "ALPHA-EN.md"]),
                        .init(id: "guide", files: [.de: "GUIDE-DE.md", .en: "GUIDE-EN.md"]),
                    ])
            ], contexts: [])
        return ManualParser(manifest: manifest)
    }

    static func documents() throws -> [ManualDocument] {
        let parser = try parser()
        return [
            try parser.parse(markdown: "# Alpha\n\n## Eins\n\nText.\n", file: "ALPHA-DE.md"),
            try parser.parse(markdown: guideDE, file: "GUIDE-DE.md"),
        ]
    }

    private func search(_ query: String) throws -> [ManualSearchHit] {
        let index = ManualSearchIndex(language: .de, documents: try Self.documents())
        return ManualSearch.search(ManualSearchTerms.parse(query), in: index)
    }

    // MARK: Fields and order

    func testFindsChapterTitlesHeadingsAndContentInThatOrder() throws {
        let hits = try search("wasserfall")
        // Heading "Wasserfall Unterabschnitt" first, then the sections whose content matches.
        XCTAssertEqual(hits.map(\.rank), [.heading, .content, .content])
        XCTAssertEqual(
            hits.map(\.sectionTitle), ["Wasserfall Unterabschnitt", "Größe ändern", "Anderes"])
        let title = try search("übungsleitfaden")
        XCTAssertEqual(title.first?.rank, .chapterTitle)
        XCTAssertEqual(title.first?.block, 0)
        XCTAssertEqual(title.first?.chapterID, "guide")
    }

    func testFindsTextListsQuotesTablesCodeAndLinkTexts() throws {
        XCTAssertEqual(try search("mandelbrot").map(\.sectionTitle), ["Größe ändern"])
        XCTAssertEqual(try search("quarzglas").map(\.sectionTitle), ["Größe ändern"])
        XCTAssertEqual(try search("Wert").first?.sectionTitle, "Größe ändern")
        XCTAssertEqual(try search("inline-code").map(\.sectionTitle), ["Größe ändern"])
        XCTAssertEqual(try search("diesen link").map(\.sectionTitle), ["Größe ändern"])
        XCTAssertEqual(try search("zitat").map(\.sectionTitle), ["Größe ändern"])
    }

    func testCaseDiacriticsPartialWordsAndGermanSpecialCharacters() throws {
        XCTAssertEqual(try search("MANDEL").count, 1)
        XCTAssertEqual(try search("ubungs").first?.rank, .chapterTitle, "Ü matches U")
        XCTAssertEqual(try search("strasse").count, 1, "ß matches ss")
        XCTAssertEqual(try search("Straße").count, 1)
        XCTAssertEqual(try search("geandert").count, 1, "ä matches a")
        XCTAssertEqual(try search("cafe").count, 1, "accents are ignored")
        XCTAssertEqual(try search("fettschrift").first?.chapterTitle, "Übungsleitfaden")
    }

    func testSeveralTermsNeedToOccurInTheSameSectionNotNecessarilyTogether() throws {
        XCTAssertEqual(try search("mandelbrot quarzglas").count, 1)
        XCTAssertEqual(try search("mandelbrot wasserfall").map(\.sectionTitle), ["Größe ändern"])
        XCTAssertEqual(try search("mandelbrot café").count, 0, "different sections")
        XCTAssertEqual(try search("mandelbrot  quarzglas").count, 1, "extra spaces")
    }

    func testPhrasesMustOccurInOneBlockInThatOrder() throws {
        XCTAssertEqual(try search("\"zweiter punkt\"").count, 1)
        XCTAssertEqual(try search("\"punkt zweiter\"").count, 0)
        XCTAssertEqual(try search("„zweiter punkt“").count, 1)
        XCTAssertEqual(try search("\"liste punkt\" mandelbrot").count, 1)
        // The cells of a table row are not one phrase.
        XCTAssertEqual(try search("\"quarzglas 12\"").count, 0)
    }

    func testEmptyAndBlankQueriesHaveNoTermsAndNoResults() throws {
        for query in ["", "   ", "\n", "\"\"", "\" \""] {
            XCTAssertTrue(ManualSearchTerms.parse(query).isEmpty, query)
            XCTAssertEqual(try search(query), [])
        }
        XCTAssertEqual(
            ManualSearchTerms.parse("  wasserfall  "), ManualSearchTerms.parse("wasserfall"))
    }

    func testNoMatchesGiveNoHits() throws {
        XCTAssertEqual(try search("xyzzyqq"), [])
    }

    func testInvisibleSyntaxAndLinkTargetsNeverMatch() throws {
        // Link destination, file name, heading id and Markdown characters are not text.
        for query in [
            "alpha-de", ".md", "#eins", "**", "größe-ändern", "groesse-aendern", "](", "`",
        ] {
            XCTAssertEqual(try search(query), [], query)
        }
    }

    func testOneHitPerSectionWithTheNumberOfMatches() throws {
        let hit = try XCTUnwrap(try search("wasserfall").first { $0.sectionTitle == "Anderes" })
        XCTAssertEqual(hit.matchCount, 2)
        XCTAssertEqual(try search("wasserfall").filter { $0.sectionTitle == "Anderes" }.count, 1)
    }

    func testOrderIsStable() throws {
        let first = try search("a")
        for _ in 0..<5 { XCTAssertEqual(try search("a"), first) }
        let ids = first.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count)
    }

    // MARK: Snippets and ranges

    func testSnippetContainsTheMatchAndItsRangesPointAtIt() throws {
        let hit = try XCTUnwrap(try search("mandelbrot").first)
        XCTAssertTrue(hit.snippet.contains("Mandelbrot"))
        let characters = Array(hit.snippet)
        XCTAssertEqual(hit.highlights.count, 1)
        XCTAssertEqual(String(characters[hit.highlights[0]]), "Mandelbrot")
        XCTAssertFalse(hit.snippet.contains("\n"))
        XCTAssertEqual(hit.block, 4, "the block of the match, not only the section")
    }

    func testLongTextsAreCutAtWordsAroundTheMatchWithEllipses() {
        let text =
            String(repeating: "wort ", count: 80) + "Zielwort "
            + String(repeating: "mehr ", count: 80)
        let ranges = ManualSearchTerms.parse("zielwort").ranges(in: text)
        let snippet = ManualSearch.snippet(text: text, ranges: ranges)
        XCTAssertTrue(snippet.text.hasPrefix("…"))
        XCTAssertTrue(snippet.text.hasSuffix("…"))
        XCTAssertLessThan(snippet.text.count, 200)
        XCTAssertEqual(String(Array(snippet.text)[snippet.highlights[0]]), "Zielwort")
    }

    func testRangesAreCharacterOffsetsAndSafeForUnicode() {
        // Decomposed é, an emoji family (one Character) and ß in front of the match.
        let text = "Cafe\u{301} 👩‍👩‍👧 Straße Ziel"
        let terms = ManualSearchTerms.parse("ziel")
        let ranges = terms.ranges(in: text)
        XCTAssertEqual(ranges.count, 1)
        XCTAssertEqual(String(Array(text)[ranges[0]]), "Ziel")
        let cafe = ManualSearchTerms.parse("café").ranges(in: text)
        XCTAssertEqual(String(Array(text)[cafe[0]]), "Cafe\u{301}")
        // A match inside ß marks the whole character.
        let ss = ManualSearchTerms.parse("ss").ranges(in: text)
        XCTAssertEqual(String(Array(text)[ss[0]]), "ß")
        XCTAssertEqual(ManualSearchTerms.parse("é").ranges(in: "e\u{301}").count, 1)
    }

    func testTermsAcrossDifferentlyFormattedSpansAreOneMatch() throws {
        let spans = [
            ManualSpan(text: "Fett", bold: true), ManualSpan(text: "schrift "),
            ManualSpan(text: "und ", italic: true), ManualSpan(text: "Code", code: true),
        ]
        let terms = ManualSearchTerms.parse("fettschrift")
        let styled = ManualInlineText.make(spans, size: 14, highlight: terms)
        let marked = styled.text.runs.filter {
            $0.backgroundColor == ManualInlineText.searchHighlight
        }
        XCTAssertEqual(
            marked.map { String(styled.text[$0.range].characters) }.joined(), "Fettschrift")
        // A phrase over bold, italic and code.
        let phrase = ManualSearchTerms.parse("\"schrift und code\"")
        XCTAssertEqual(phrase.ranges(in: spans.plainText).count, 1)
    }

    func testHighlightingChangesNeitherTextNorFontsNorLinks() throws {
        let link = ManualLink(
            destination: "ALPHA-DE.md#eins",
            target: .chapter(id: "alpha", language: .de, anchor: "eins"))
        let spans = [
            ManualSpan(text: "Ein ", bold: false), ManualSpan(text: "Wasserfall", bold: true),
            ManualSpan(text: " im ", italic: true), ManualSpan(text: "Link", link: link),
            ManualSpan(text: " code", code: true),
        ]
        let plain = ManualInlineText.make(spans, size: 14)
        let marked = ManualInlineText.make(
            spans, size: 14, highlight: ManualSearchTerms.parse("wasserfall link code"))
        XCTAssertEqual(String(plain.text.characters), String(marked.text.characters))
        XCTAssertEqual(plain.links, marked.links)
        func perCharacter<T>(_ text: AttributedString, _ key: KeyPath<AttributedString.Runs.Run, T>)
            -> [T]
        {
            text.runs.flatMap { run in
                Array(repeating: run[keyPath: key], count: text[run.range].characters.count)
            }
        }
        // Fonts and links are the same for every character; only the background differs.
        XCTAssertEqual(
            perCharacter(plain.text, \.font).map { "\(String(describing: $0))" },
            perCharacter(marked.text, \.font).map { "\(String(describing: $0))" })
        XCTAssertEqual(perCharacter(plain.text, \.link), perCharacter(marked.text, \.link))
        XCTAssertTrue(
            marked.text.runs.contains { $0.backgroundColor == ManualInlineText.searchHighlight })
        XCTAssertFalse(
            plain.text.runs.contains { $0.backgroundColor == ManualInlineText.searchHighlight })
    }

    // MARK: The bundled manual

    func testFeatureQueriesFindBundledInstructions() throws {
        let library = try ManualLibrary(source: XCTUnwrap(ManualSource.bundled))
        for language in ManualLanguage.allCases {
            let documents = try library.manifest.chapters.map {
                try library.document(chapter: $0.id, language: language)
            }
            let index = ManualSearchIndex(language: language, documents: documents)
            func check(_ chapter: String, _ section: String, _ queries: [String]) {
                for query in queries {
                    for input in [query, "\"\(query)\""] {
                        let hits = ManualSearch.search(ManualSearchTerms.parse(input), in: index)
                        XCTAssertTrue(
                            hits.contains { $0.chapterID == chapter && $0.sectionID == section },
                            "\(language) \(input) → \(chapter)#\(section)")
                    }
                }
            }
            switch language {
            case .de:
                check(
                    "music-notes", "noten-mit-einer-textur-gestalten",
                    ["Musiknotenoberfläche", "Textur auswählen"])
                check("music-notes", "pfade-verknüpfen", ["Pfadverknüpfung", "Pfade verknüpfen"])
                check(
                    "editor", "arbeitsfläche-und-vorschau",
                    ["Einzelbildsteuerung", "Einzelbild vor"])
            case .en:
                check(
                    "music-notes", "give-notes-a-texture",
                    ["Music Notes surface", "Choose Texture"])
                check("music-notes", "link-paths", ["Path linking", "Link paths"])
                check(
                    "editor", "canvas-and-preview",
                    ["Frame stepping", "frame-by-frame", "Next frame"])
            }
        }
    }

    func testSearchWorksOnEveryBundledChapterInBothLanguages() throws {
        let library = try ManualLibrary(source: XCTUnwrap(ManualSource.bundled))
        for language in ManualLanguage.allCases {
            let documents = try library.manifest.chapters.map {
                try library.document(chapter: $0.id, language: language)
            }
            XCTAssertEqual(documents.count, 15)
            let index = ManualSearchIndex(language: language, documents: documents)
            XCTAssertEqual(Set(index.units.map(\.chapterID)).count, documents.count)
            for document in documents {
                // Every chapter is found by its own title, at its first block.
                let terms = ManualSearchTerms.parse("\"\(document.title)\"")
                let hits = ManualSearch.search(terms, in: index)
                let own = hits.first {
                    $0.chapterID == document.chapterID && $0.rank == .chapterTitle
                }
                XCTAssertNotNil(own, "\(document.chapterID) \(language)")
                XCTAssertEqual(own?.block, document.sections.first?.blocks.lowerBound)
                // Every section is found by its heading.
                for section in document.sections {
                    let found = ManualSearch.search(
                        ManualSearchTerms.parse("\"\(section.title)\""), in: index)
                    XCTAssertTrue(
                        found.contains {
                            $0.chapterID == document.chapterID && $0.sectionID == section.id
                        },
                        "\(document.chapterID)#\(section.id)")
                }
                // Table content is searchable.
                for block in document.blocks {
                    guard case .table(let table) = block, let cell = table.rows.first?.first
                    else { continue }
                    let word = cell.plainText.split(separator: " ").first.map(String.init) ?? ""
                    guard !word.isEmpty else { continue }
                    XCTAssertFalse(
                        ManualSearch.search(ManualSearchTerms.parse(word), in: index).isEmpty, word)
                }
            }
            XCTAssertEqual(
                ManualSearch.search(ManualSearchTerms.parse("xyzzyqq"), in: index), [])
        }
    }

    func testGermanSearchDoesNotSeeEnglishText() throws {
        let library = try ManualLibrary(source: XCTUnwrap(ManualSource.bundled))
        let german = try library.manifest.chapters.map {
            try library.document(chapter: $0.id, language: .de)
        }
        let index = ManualSearchIndex(language: .de, documents: german)
        XCTAssertFalse(
            index.units.contains { $0.blocks.contains { $0.text.contains("This chapter") } })
    }
}

@MainActor final class ManualSearchSessionTests: XCTestCase {
    private lazy var manifest = ManualManifest(
        groups: [
            .init(
                id: "all", titles: [.de: "Alle", .en: "All"],
                chapters: [
                    .init(id: "alpha", files: [.de: "ALPHA-DE.md", .en: "ALPHA-EN.md"]),
                    .init(id: "guide", files: [.de: "GUIDE-DE.md", .en: "GUIDE-EN.md"]),
                ])
        ], contexts: [])

    private var sources: [String: String] {
        [
            "ALPHA-DE.md": "# Alpha\n\nText.\n\n## Eins\n\nAbsatz Wasserfall.\n",
            "ALPHA-EN.md": "# Alpha\n\nText.\n\n## One\n\nParagraph waterfall.\n",
            "GUIDE-DE.md": ManualSearchCoreTests.guideDE,
            "GUIDE-EN.md": ManualSearchCoreTests.guideEN,
        ]
    }

    private func session() async -> ManualSession {
        let manifest = self.manifest
        let sources = self.sources
        let name = "manual-search-tests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let session = ManualSession(
            manifest: manifest,
            loader: { chapter, language in
                guard let file = manifest.chapter(id: chapter)?.files[language],
                    let text = sources[file]
                else { throw ManualError.manifest("missing") }
                return try ManualParser(manifest: manifest).parse(markdown: text, file: file)
            },
            preferences: ManualPreferences(defaults: defaults), appLanguage: .de)
        await session.settle()
        return session
    }

    func testTypingSearchesButNeverCreatesNavigationEntries() async throws {
        let session = await session()
        session.searchText = "wasserfall"
        await session.settleSearch()
        XCTAssertTrue(session.isSearching)
        XCTAssertEqual(session.searchHits.count, 4)
        XCTAssertEqual(session.history.count, 1)
        XCTAssertFalse(session.canGoBack)
        session.searchText = "  "
        XCTAssertFalse(session.isSearching)
        XCTAssertTrue(session.searchHits.isEmpty, "a blank query lists nothing")
    }

    func testOnlyTheNewestQueryDeterminesTheResults() async throws {
        let session = await session()
        for query in ["w", "wa", "was", "wass", "mandelbrot", "quarz"] {
            session.searchText = query
        }
        await session.settleSearch()
        XCTAssertEqual(session.searchHits.map(\.sectionTitle), ["Größe ändern"])
        XCTAssertEqual(session.searchTerms, ManualSearchTerms.parse("quarz"))
    }

    func testLanguageSwitchKeepsTheTextAndSearchesOnlyTheNewLanguage() async throws {
        let session = await session()
        session.searchText = "wasserfall"
        await session.settleSearch()
        XCTAssertFalse(session.searchHits.isEmpty)
        session.setLanguage(.en)
        XCTAssertTrue(session.searchHits.isEmpty, "the old results are dropped at once")
        await session.settleSearch()
        await session.settle()
        XCTAssertEqual(session.searchText, "wasserfall", "the text is not translated")
        XCTAssertTrue(session.searchHits.isEmpty, "no German text is searched in English")
        XCTAssertEqual(session.history.count, 1, "a language switch is no navigation entry")
        session.searchText = "waterfall"
        await session.settleSearch()
        XCTAssertEqual(session.searchHits.map(\.chapterID), ["alpha"])
    }

    func testOpeningAHitNavigatesWithOneHistoryEntryAndKeepsTheResults() async throws {
        let session = await session()
        session.searchText = "mandelbrot"
        await session.settleSearch()
        let hit = try XCTUnwrap(session.searchHits.first)
        session.open(hit: hit)
        await session.settle()
        XCTAssertEqual(session.chapterID, "guide")
        XCTAssertEqual(session.scrollRequest?.block, hit.block)
        XCTAssertEqual(session.selectedHit, hit.id)
        XCTAssertEqual(session.activeSection, "größe-ändern")
        XCTAssertEqual(session.history.count, 2)
        XCTAssertTrue(session.canGoBack)
        XCTAssertEqual(session.searchHits.count, 1, "the list stays open")
        XCTAssertTrue(session.isSearching)
        // Opening the same result again adds nothing.
        session.open(hit: hit)
        await session.settle()
        XCTAssertEqual(session.history.count, 2)
        // Back and forward work as before.
        session.goBack()
        await session.settle()
        XCTAssertEqual(session.chapterID, "alpha")
        session.goForward()
        await session.settle()
        XCTAssertEqual(session.chapterID, "guide")
        XCTAssertEqual(session.scrollRequest?.block, hit.block)
    }

    func testKeyboardSelectionMovesAndReturnOpens() async throws {
        let session = await session()
        session.searchText = "wasserfall"
        await session.settleSearch()
        XCTAssertNil(session.selectedHit)
        session.moveSelection(by: 1)
        XCTAssertEqual(session.selectedHit, session.searchHits[0].id)
        session.moveSelection(by: 1)
        XCTAssertEqual(session.selectedHit, session.searchHits[1].id)
        session.moveSelection(by: -5)
        XCTAssertEqual(session.selectedHit, session.searchHits[0].id)
        session.moveSelection(by: 99)
        XCTAssertEqual(session.selectedHit, session.searchHits.last?.id)
        session.moveSelection(by: -1)
        session.openSelectedHit()
        await session.settle()
        XCTAssertEqual(
            session.chapterID, session.searchHits[session.searchHits.count - 2].chapterID)
    }

    func testEndingTheSearchRemovesMarksResultsAndData() async throws {
        let session = await session()
        session.searchText = "wasserfall"
        await session.settleSearch()
        XCTAssertTrue(session.holdsSearchData)
        let position = session.scrollRequest
        session.clearSearch()
        XCTAssertEqual(session.searchText, "")
        XCTAssertNil(session.searchTerms, "no marks in the reading area")
        XCTAssertTrue(session.searchHits.isEmpty)
        XCTAssertNil(session.selectedHit)
        await session.settleSearch()
        XCTAssertFalse(session.holdsSearchData, "the index is released")
        XCTAssertEqual(session.scrollRequest, position, "the reading position stays")
    }

    func testCancelReleasesTheSearchData() async throws {
        let session = await session()
        session.searchText = "wasserfall"
        await session.settleSearch()
        session.cancel()
        XCTAssertFalse(session.holdsSearchData)
        XCTAssertTrue(session.searchHits.isEmpty)
    }

    func testResultsStayReachableWhenTheChapterSidebarIsHidden() {
        typealias Layout = ManualWindowLayout
        XCTAssertEqual(
            Layout.resultsPlacement(searching: false, showsChapters: true, hidden: false), .none)
        XCTAssertEqual(
            Layout.resultsPlacement(searching: true, showsChapters: true, hidden: false), .sidebar)
        XCTAssertEqual(
            Layout.resultsPlacement(searching: true, showsChapters: false, hidden: false), .floating
        )
        XCTAssertEqual(
            Layout.resultsPlacement(searching: true, showsChapters: false, hidden: true), .none)
        // A narrow window hides the sidebar without changing the choice; results float.
        let narrow = Layout.resolve(width: 560, scale: 1, wantsChapters: true, wantsOutline: true)
        XCTAssertFalse(narrow.showsChapters)
        XCTAssertEqual(
            Layout.resultsPlacement(
                searching: true, showsChapters: narrow.showsChapters, hidden: false),
            .floating)
    }

    func testSearchTextsExistInBothLanguages() {
        for text in ManualText.allCases where text.rawValue.hasPrefix("manual.search.") {
            for language in ManualLanguage.allCases {
                let value = text.text(language: language)
                XCTAssertFalse(value.isEmpty)
                XCTAssertNotEqual(value, text.rawValue, "\(text.rawValue) \(language)")
            }
            XCTAssertNotEqual(text.text(language: .de), text.text(language: .en), text.rawValue)
        }
        XCTAssertEqual(ManualText.resultCount(1, language: .de), "1 Ergebnis")
        XCTAssertEqual(ManualText.resultCount(3, language: .en), "3 results")
        XCTAssertTrue(ManualText.noResults(for: "abc", language: .de).contains("abc"))
    }
}
