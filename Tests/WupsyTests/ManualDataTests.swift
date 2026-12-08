import XCTest

@testable import Wupsy

final class ManualDataTests: XCTestCase {
    private var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }
    private var guides: URL { repository.appendingPathComponent("docs/anleitungen") }

    private func bundledLibrary() throws -> ManualLibrary {
        try ManualLibrary(source: XCTUnwrap(ManualSource.bundled))
    }

    private func parser() throws -> ManualParser {
        ManualParser(manifest: try bundledLibrary().manifest)
    }

    private func parse(_ markdown: String, file: String = "GUIDE.md") throws -> ManualDocument {
        try parser().parse(markdown: markdown, file: file)
    }

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
            "manual-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    // MARK: Bundle and manifest

    func testBundledGuidesAreRealFilesIdenticalToTheSource() throws {
        let bundled = try XCTUnwrap(ManualSource.bundled).root
        let sourceNames = try FileManager.default.contentsOfDirectory(atPath: guides.path)
            .filter { !$0.hasPrefix(".") }.sorted()
        let bundledNames = try FileManager.default.contentsOfDirectory(atPath: bundled.path)
            .filter { !$0.hasPrefix(".") }.sorted()
        XCTAssertEqual(bundledNames, sourceNames)
        for name in sourceNames {
            let copy = bundled.appendingPathComponent(name)
            let values = try copy.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
            XCTAssertEqual(values.isRegularFile, true, name)
            XCTAssertNotEqual(values.isSymbolicLink, true, name)
            XCTAssertEqual(
                try Data(contentsOf: copy),
                try Data(contentsOf: guides.appendingPathComponent(name)),
                name)
        }
    }

    func testEveryGuideFileIsInTheManifestAndEveryManifestFileExists() throws {
        let manifest = try ManualSource(root: guides).manifest()
        let markdown = try FileManager.default.contentsOfDirectory(atPath: guides.path)
            .filter { $0.hasSuffix(".md") }
        XCTAssertEqual(Set(markdown), manifest.fileNames)
        XCTAssertEqual(manifest.chapters.count * 2, manifest.fileNames.count)
        XCTAssertEqual(Set(manifest.chapters.map(\.id)).count, manifest.chapters.count)
        XCTAssertEqual(manifest.chapters.count, 13)
    }

    func testManifestDefectsAreRefused() throws {
        func manifest(_ text: String) throws { _ = try ManualManifest.decode(Data(text.utf8)) }
        let good = """
            {"format":1,"groups":[{"id":"g","title":{"de":"G","en":"G"},"chapters":[
            {"id":"c","files":{"de":"A.md","en":"B.md"}}]}],"contexts":[]}
            """
        XCTAssertNoThrow(try manifest(good))
        let defects: [String: String] = [
            "not JSON": "{",
            "wrong format": good.replacingOccurrences(of: "\"format\":1", with: "\"format\":2"),
            "no format": good.replacingOccurrences(of: "\"format\":1,", with: ""),
            "no groups": #"{"format":1,"groups":[]}"#,
            "bad id": good.replacingOccurrences(of: "\"id\":\"c\"", with: "\"id\":\"C c\""),
            "missing language": good.replacingOccurrences(of: ",\"en\":\"B.md\"", with: ""),
            "same file twice": good.replacingOccurrences(of: "B.md", with: "A.md"),
            "path in file": good.replacingOccurrences(of: "B.md", with: "../B.md"),
            "no markdown": good.replacingOccurrences(of: "B.md", with: "B.txt"),
            "hidden file": good.replacingOccurrences(of: "B.md", with: ".B.md"),
            "empty title": good.replacingOccurrences(of: "\"de\":\"G\"", with: "\"de\":\" \""),
            "unknown language": good.replacingOccurrences(of: "\"en\":\"G\"", with: "\"fr\":\"G\""),
            "unknown context chapter": good.replacingOccurrences(
                of: "\"contexts\":[]",
                with: #""contexts":[{"id":"x","chapter":"nope","sections":{"de":"a","en":"b"}}]"#),
        ]
        for (name, text) in defects {
            XCTAssertThrowsError(try manifest(text), name) { error in
                XCTAssertTrue(error is ManualError, name)
            }
        }
    }

    func testChapterTitlesComeFromTheGuides() throws {
        let library = try bundledLibrary()
        let slime = try library.document(chapter: "slime", language: .en)
        XCTAssertEqual(slime.title, "Slime in Wupsy")
        XCTAssertEqual(
            try library.document(chapter: "slime", language: .de).title, "Schleim in Wupsy")
        XCTAssertEqual(
            try library.document(chapter: "editor", language: .de).title, "Nativer Editor")
        XCTAssertEqual(try library.manifest.chapter(id: "slime")?.files[.en], "SLIME.md")
    }

    // MARK: Whole manual

    func testAllGuidesParseWithoutIssues() throws {
        let library = try bundledLibrary()
        let documents = try library.allDocuments()
        XCTAssertEqual(documents.count, 26)
        XCTAssertEqual(library.validate(documents), [])
        for document in documents {
            XCTAssertFalse(document.sections.isEmpty, document.file)
            XCTAssertFalse(document.blocks.isEmpty, document.file)
            XCTAssertEqual(document.sections.first?.level, 1, document.file)
            XCTAssertEqual(
                Set(document.sections.map(\.id)).count, document.sections.count, document.file)
        }
        let kinds = documents.flatMap(\.blocks).reduce(into: Set<String>()) { result, block in
            switch block {
            case .heading: result.insert("heading")
            case .paragraph: result.insert("paragraph")
            case .list: result.insert("list")
            case .quote: result.insert("quote")
            case .table: result.insert("table")
            }
        }
        XCTAssertEqual(kinds, ["heading", "paragraph", "list", "quote", "table"])
    }

    func testTheSlimeGuideKeepsItsQuoteAndTables() throws {
        let slime = try bundledLibrary().document(chapter: "slime", language: .en)
        let quotes = slime.blocks.filter {
            if case .quote = $0 { return true } else { return false }
        }
        XCTAssertEqual(quotes.count, 1)
        XCTAssertTrue(quotes[0].plainText.hasPrefix("A note on compatibility."))
        let tables = slime.blocks.compactMap { block -> ManualTable? in
            if case .table(let table) = block { return table }
            return nil
        }
        XCTAssertFalse(tables.isEmpty)
        for table in tables {
            XCTAssertFalse(table.header.isEmpty)
            for row in table.rows { XCTAssertEqual(row.count, table.header.count) }
        }
    }

    func testLanguagePairsAreVerifiedSectionBySection() throws {
        let library = try bundledLibrary()
        for chapter in library.manifest.chapters {
            let german = try library.document(chapter: chapter.id, language: .de)
            let english = try library.document(chapter: chapter.id, language: .en)
            let pairing = ManualSectionPairing(german: german, english: english)
            XCTAssertEqual(pairing.mismatches, [], chapter.id)
            XCTAssertEqual(pairing.pairs.count, german.sections.count, chapter.id)
        }
        let german = try library.document(chapter: "slime", language: .de)
        let english = try library.document(chapter: "slime", language: .en)
        let pairing = ManualSectionPairing(german: german, english: english)
        XCTAssertEqual(pairing.counterpart(of: "lichtbrechung", from: .de), "refraction")
        XCTAssertEqual(pairing.counterpart(of: "refraction", from: .en), "lichtbrechung")
        XCTAssertNil(pairing.counterpart(of: "unknown", from: .en))
    }

    func testSectionPairingDoesNotTrustEqualHeadingCountsAlone() throws {
        let german = try parse(
            "# Titel\n\n## Eins\n\nText\n\n## Zwei\n\n- a\n- b\n", file: "ANLEITUNG.md")
        let english = try parse("# Title\n\n## One\n\n- a\n- b\n\n## Two\n\nText\n")
        XCTAssertEqual(german.sections.count, english.sections.count)
        let pairing = ManualSectionPairing(german: german, english: english)
        XCTAssertEqual(pairing.pairs.count, 1)
        XCTAssertEqual(pairing.mismatches.count, 2)
        XCTAssertNil(pairing.counterpart(of: "eins", from: .de))
        let linked = try parse("# T\n\n[x](#a)\n\n## A\n\n## B\n", file: "ANLEITUNG.md")
        let crossed = try parse("# T\n\n[x](#b)\n\n## A\n\n## B\n")
        XCTAssertFalse(ManualSectionPairing(german: linked, english: crossed).mismatches.isEmpty)
    }

    func testLoadingAllGuidesOffTheMainThread() async throws {
        let documents = try await bundledLibrary().loadAll()
        XCTAssertEqual(documents.count, 26)
    }

    func testCreatingTheLibraryReadsOnlyTheManifest() throws {
        let folder = try temporaryFolder()
        try FileManager.default.copyItem(
            at: guides.appendingPathComponent("manual.json"),
            to: folder.appendingPathComponent("manual.json"))
        let library = try ManualLibrary(source: ManualSource(root: folder))
        XCTAssertThrowsError(try library.document(chapter: "flow", language: .en)) { error in
            XCTAssertTrue(error is ManualError)
        }
    }

    // MARK: Elements

    func testListsKeepSeveralParagraphsPerItem() throws {
        let document = try parse("# T\n\n1. First\n\n   More of first\n2. Second\n\n- a\n- b\n")
        guard case .list(let ordered, _, let items) = document.blocks[1] else {
            return XCTFail("expected an ordered list")
        }
        XCTAssertTrue(ordered)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].blocks.map(\.plainText), ["First", "More of first"])
        guard case .list(false, _, let bullets) = document.blocks[2] else {
            return XCTFail("expected a bullet list")
        }
        XCTAssertEqual(bullets.map { $0.blocks.map(\.plainText) }, [["a"], ["b"]])
    }

    func testNumberedListsKeepTheirStartValue() throws {
        let document = try parse("# T\n\n5. a\n6. b\n\ntext\n\n1. x\n1. y\n\ntext\n\n3. only\n")
        let starts = document.blocks.compactMap { block -> Int? in
            if case .list(true, let start, _) = block { return start }
            return nil
        }
        XCTAssertEqual(starts, [5, 1, 3])
        guard case .list(false, let bullets, _) = try parse("# T\n\n- a\n").blocks[1] else {
            return XCTFail("bullet list")
        }
        XCTAssertEqual(bullets, 1)
    }

    func testNestedListsAndQuoteParagraphsStayTogether() throws {
        let document = try parse("# T\n\n- a\n  - inner\n\n> One\n>\n> Two\n")
        guard case .list(_, _, let items) = document.blocks[1], items[0].blocks.count == 2,
            case .list = items[0].blocks[1]
        else { return XCTFail("nested list lost") }
        guard case .quote(let paragraphs) = document.blocks[2] else {
            return XCTFail("quote lost")
        }
        XCTAssertEqual(paragraphs.map(\.plainText), ["One", "Two"])
    }

    func testTablesKeepFormattingAndLinksInCells() throws {
        let markdown = """
            # T

            | Name | Mode |
            | --- | :-: |
            | **Bold** and `code` | [Editor](EDITOR.md#rejected-input) |
            | plain | |
            """
        let document = try parse(markdown)
        guard case .table(let table) = document.blocks[1] else { return XCTFail("table lost") }
        XCTAssertEqual(table.alignments, [.leading, .center])
        XCTAssertEqual(table.header.map(\.plainText), ["Name", "Mode"])
        XCTAssertEqual(table.rows.count, 2)
        XCTAssertEqual(table.rows[0][0].map(\.bold), [true, false, false])
        XCTAssertEqual(table.rows[0][0].map(\.code), [false, false, true])
        XCTAssertEqual(
            table.rows[0][1].first?.link?.target,
            .chapter(id: "editor", language: .en, anchor: "rejected-input"))
        XCTAssertEqual(table.rows[1][1], [])
    }

    func testInlineStylesBreaksAndLinks() throws {
        let document = try parse(
            "# T\n\nA **b** *i* `c` d\ne  \nf [l](#t)\n")
        guard case .paragraph(let spans) = document.blocks[1] else { return XCTFail() }
        XCTAssertEqual(spans.plainText, "A b i c d e\nf l")
        XCTAssertEqual(spans.filter(\.bold).map(\.text), ["b"])
        XCTAssertEqual(spans.filter(\.italic).map(\.text), ["i"])
        XCTAssertEqual(spans.filter(\.code).map(\.text), ["c"])
        XCTAssertEqual(
            spans.last?.link, ManualLink(destination: "#t", target: .sameDocument(anchor: "t")))
    }

    func testHeadingsOneToFourGetGitHubAnchors() throws {
        let document = try parse(
            "# Wupsy-Anleitung\n\n## Häufige Fragen\n\n### Same\n\n### Same\n\n#### Deep `code`?\n",
            file: "ANLEITUNG.md")
        XCTAssertEqual(
            document.sections.map(\.id),
            ["wupsy-anleitung", "häufige-fragen", "same", "same-1", "deep-code"])
        XCTAssertEqual(document.sections[1].blocks, 1..<5)
        XCTAssertEqual(
            ManualAnchor.slug("Quality, resolution and frame rate"),
            "quality-resolution-and-frame-rate")
    }

    // MARK: Unsupported elements and partial results

    func testUnsupportedElementsAreRefused() throws {
        let samples: [String: String] = [
            "code fence": "# T\n\n```\ncode\n```\n",
            "tilde fence": "# T\n\n~~~\ncode\n~~~\n",
            "indented code": "# T\n\ntext\n\n    code\n",
            "rule": "# T\n\ntext\n\n---\n\ntext\n",
            "image": "# T\n\n![alt](a.png)\n",
            "HTML block": "# T\n\n<div>x</div>\n",
            "inline HTML": "# T\n\nA <b>x</b> y\n",
            "strikethrough": "# T\n\nA ~~x~~ y\n",
            "footnote": "# T\n\nA[^1]\n\n[^1]: note\n",
            "reference": "# T\n\nA [x][r]\n\n[r]: A.md\n",
            "task": "# T\n\n- [ ] todo\n",
            "heading 5": "# T\n\n##### Five\n",
            "heading in quote": "# T\n\n> ## Quoted\n",
        ]
        for (name, markdown) in samples {
            XCTAssertThrowsError(try parse(markdown), name) { error in
                guard case .unsupported = error as? ManualError else {
                    return XCTFail("\(name): \(error)")
                }
            }
        }
        XCTAssertNoThrow(try parse("# T\n\nCode with `<b>` and `![x](y)` and `~~` stays fine.\n"))
        XCTAssertNoThrow(try parse("# T\n\n| A | B |\n| --- | --- |\n| `---` | x |\n"))
    }

    func testDefectiveInputNeverGivesAPartialResult() throws {
        XCTAssertThrowsError(try parse("no heading\n")) { error in
            XCTAssertEqual(error as? ManualError, .parse(file: "GUIDE.md", "no level-1 heading"))
        }
        XCTAssertThrowsError(try parser().parse(markdown: "# T\n", file: "OTHER.md")) { error in
            XCTAssertEqual(error as? ManualError, .file("OTHER.md", "not listed in manual.json"))
        }
        // A table row without any text vanishes in Foundation; the row count must notice.
        XCTAssertThrowsError(try parse("# T\n\n| A | B |\n| - | - |\n| | |\n| x | y |\n")) {
            error in
            guard case .parse = error as? ManualError else { return XCTFail("\(error)") }
        }
    }

    // MARK: Links

    func testLinkClassification() throws {
        let manifest = try bundledLibrary().manifest
        let resolver = ManualLinkResolver(manifest: manifest, chapterID: "storm", language: .en)
        func target(_ text: String) -> ManualLinkTarget { resolver.classify(text) }
        XCTAssertEqual(target("#add-storm"), .sameDocument(anchor: "add-storm"))
        XCTAssertEqual(target("GEWITTER.md"), .otherLanguage(language: .de, anchor: nil))
        XCTAssertEqual(
            target("GEWITTER.md#hinzufügen"), .otherLanguage(language: .de, anchor: "hinzufügen"))
        XCTAssertEqual(
            target("GEWITTER.md#hinzuf%C3%BCgen"),
            .otherLanguage(language: .de, anchor: "hinzufügen"))
        XCTAssertEqual(target("EDITOR.md"), .chapter(id: "editor", language: .en, anchor: nil))
        XCTAssertEqual(
            target("./SCHLEIM.md#x"), .chapter(id: "slime", language: .de, anchor: "x"))
        XCTAssertEqual(
            target("../anleitungen/FLOW.md"), .chapter(id: "flow", language: .en, anchor: nil))
        XCTAssertEqual(target("../effects/STORM.md"), .technical(path: "docs/effects/STORM.md"))
        XCTAssertEqual(target("../../WSS-EFFECTS.md"), .technical(path: "WSS-EFFECTS.md"))
        XCTAssertEqual(
            target("https://example.invalid/x"), .external(url: "https://example.invalid/x"))
        XCTAssertFalse(target("../effects/STORM.md").isNavigable)
        XCTAssertFalse(target("https://example.invalid/x").isNavigable)
    }

    func testUnsafeAndInvalidDestinationsNeverBecomeFiles() throws {
        let manifest = try bundledLibrary().manifest
        let resolver = ManualLinkResolver(manifest: manifest, chapterID: "storm", language: .en)
        let rejected = [
            "", "#", "NOPE.md", "sub/STORM.md", "../../../etc/passwd", "../../../../x.md",
            "../..", "..", ".", "/etc/passwd", "//host/x", "file:///etc/passwd",
            "javascript:alert(1)", "mailto:a@b.invalid", "..%2F..%2F..%2Fetc%2Fpasswd",
            "%2e%2e/%2e%2e/%2e%2e/x.md", "a\\b.md", "STORM.md/../../../x", "a//b.md",
            "storm.md", "STORM.md#", "\u{0}x.md", "x\ny.md",
        ]
        for destination in rejected {
            guard case .invalid = resolver.classify(destination) else {
                return XCTFail(
                    "accepted \(destination.debugDescription): "
                        + "\(resolver.classify(destination))")
            }
        }
    }

    func testBrokenAnchorsAreReported() throws {
        let library = try bundledLibrary()
        let document = try parse(
            "# T\n\n[a](#missing) [b](EDITOR.md#nope) [c](NOPE.md)\n", file: "GUIDE.md")
        let editor = try library.document(chapter: "editor", language: .en)
        let issues = library.validate([document, editor])
        XCTAssertTrue(issues.contains { $0.message.contains("unknown anchor #missing") })
        XCTAssertTrue(issues.contains { $0.message.contains("EDITOR.md#nope") })
        XCTAssertTrue(issues.contains { $0.message.contains("NOPE.md") })
    }

    func testContextsAreCheckedAgainstTheGuides() throws {
        let folder = try temporaryFolder()
        for name in ["manual.json", "GUIDE.md", "ANLEITUNG.md"] {
            try FileManager.default.copyItem(
                at: guides.appendingPathComponent(name), to: folder.appendingPathComponent(name))
        }
        func library(context: String) throws -> ManualLibrary {
            let data = try Data(contentsOf: guides.appendingPathComponent("manual.json"))
            let text = String(decoding: data, as: UTF8.self).replacingOccurrences(
                of: "\"contexts\": []", with: "\"contexts\": [\(context)]")
            try Data(text.utf8).write(to: folder.appendingPathComponent("manual.json"))
            return try ManualLibrary(source: ManualSource(root: folder))
        }
        let good = try library(
            context:
                #"{"id":"general-basics","chapter":"general","sections":{"de":"grundlagen","en":"the-basics"}}"#
        )
        let documents = [
            try good.document(chapter: "general", language: .de),
            try good.document(chapter: "general", language: .en),
        ]
        XCTAssertEqual(good.validate(documents).filter { $0.file == "manual.json" }, [])
        let bad = try library(
            context:
                #"{"id":"general-basics","chapter":"general","sections":{"de":"grundlagen","en":"nowhere"}}"#
        )
        XCTAssertEqual(bad.validate(documents).filter { $0.file == "manual.json" }.count, 1)
    }

    // MARK: File access

    func testOnlyListedPlainFilesCanBeRead() throws {
        let folder = try temporaryFolder()
        let outside = try temporaryFolder()
        try Data("secret".utf8).write(to: outside.appendingPathComponent("secret.md"))
        try FileManager.default.copyItem(
            at: guides.appendingPathComponent("manual.json"),
            to: folder.appendingPathComponent("manual.json"))
        try Data("# T\n".utf8).write(to: folder.appendingPathComponent("GUIDE.md"))
        try Data("# T\n".utf8).write(to: folder.appendingPathComponent("unlisted.md"))
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent("ANLEITUNG.md"),
            withDestinationURL: outside.appendingPathComponent("secret.md"))
        let source = ManualSource(root: folder)
        let manifest = try source.manifest()
        XCTAssertNoThrow(try source.markdown(file: "GUIDE.md", manifest: manifest))
        XCTAssertThrowsError(try source.markdown(file: "unlisted.md", manifest: manifest))
        XCTAssertThrowsError(try source.markdown(file: "../secret.md", manifest: manifest))
        XCTAssertThrowsError(try source.markdown(file: "ANLEITUNG.md", manifest: manifest))
        let library = try ManualLibrary(source: source)
        XCTAssertThrowsError(try library.document(chapter: "general", language: .de))
        XCTAssertThrowsError(try library.document(chapter: "../x", language: .de))
    }
}
