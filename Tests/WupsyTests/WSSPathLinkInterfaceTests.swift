import AppKit
import XCTest

@testable import Wupsy

/// The interface of linked paths: the link sources of the layer list's context menu,
/// the group information in the path controls and the layer list, and the
/// confirmations of operations that remove a linked path. Productive entry points and real editor windows; synthetic
/// scenes only.
@MainActor final class WSSPathLinkInterfaceTests: XCTestCase {
    typealias Document = WSSSceneDocumentV1
    typealias Layer = WSSSceneDocumentV1.Layer
    typealias Format = WSSPathLinkFormatTests

    let scenes = WSSPathGroupChangeTests()
    let tools = WSSPathGroupToolTests()
    let base = WSSParticlesSourceNoticeTests()
    let windows = WSSFrameNoticePreviewGeometryTests()
    let lifecycle = WSSPathLinkLifecycleTests()
    var groupMarks: WSSPathGroupMarkTests { WSSPathGroupMarkTests() }

    override func setUp() async throws {
        _ = NSApplication.shared
        enableEnhancedUserInterface()
    }

    func named(_ layer: Layer, _ name: String, link: UUID? = nil) -> Layer {
        var layer = scenes.linked(layer, link)
        layer.name = name
        return layer
    }

    func hidden(_ layer: Layer) -> Layer {
        var layer = layer
        if case .musicNotes(var notes) = layer.content {
            notes.visible = false
            layer.content = .musicNotes(notes)
        }
        return layer
    }

    func linear(_ layer: Layer) -> Layer {
        var layer = layer
        if case .musicNotes(var notes) = layer.content {
            notes.path?.enabled = false
            layer.content = .musicNotes(notes)
        }
        return layer
    }

    /// Model order (the list shows it reversed):
    /// 0 Noten, 1 Partikel (closed), 2 Schleim, 3 Nebel, 4 Leer (notes without path),
    /// 5 Szene (particles without a path), 6 Noten (hidden, other shape), 7 Linear,
    /// 8 G1 and 9 G2 (one group).
    func menuScene() -> [Layer] {
        var scene = WSSParticlesLayer()
        scene.source = .scene
        let group = UUID()
        return [
            named(Format.notes(), "Noten"),
            named(Format.particles(Format.closed), "Partikel"),
            named(Format.slime(), "Schleim"),
            named(Layer(content: .fog(WSSFogLayer(fog: .defaults))), "Nebel"),
            named(Format.notes(nil), "Leer"),
            named(Layer(content: .particles(scene)), "Szene"),
            named(hidden(lifecycle.withGeometry(Format.notes(), lifecycle.other)), "Noten"),
            named(linear(Format.notes()), "Linear"),
            named(Format.particles(), "G1", link: group),
            named(Format.notes(), "G2", link: group),
        ]
    }

    // MARK: Sources of the context menu

    func testTheMenuOffersSuitablePathsByNameInListOrder() async throws {
        try await tools.edit(menuScene()) { editor, ids in
            let sources = try XCTUnwrap(editor.pathLinkSources(for: ids[0]))
            // Not the layer itself, no fog, no layer without a path.
            XCTAssertEqual(sources.map(\.id), [9, 8, 7, 6, 2, 1].map { ids[$0] })
            // Two layers are called "Noten": the list position tells them apart.
            XCTAssertEqual(
                sources.map(\.title),
                [
                    "G2", "G1", "Linear", WSSPathLinkText.format("source.position", "Noten", 4),
                    "Schleim", "Partikel",
                ])
            XCTAssertEqual(sources.map(\.members), [2, 2, 0, 0, 0, 0])
            XCTAssertTrue(sources.allSatisfy(\.available))
            XCTAssertTrue(sources[0].label.contains("2"), sources[0].label)

            // Slime takes no closed path: the closed source is shown, not selectable.
            let forSlime = try XCTUnwrap(editor.pathLinkSources(for: ids[2]))
            XCTAssertEqual(forSlime.first { $0.id == ids[1] }?.available, false)
            XCTAssertEqual(forSlime.filter { !$0.available }.count, 1)
            XCTAssertEqual(
                forSlime.first { $0.id == ids[0] }?.title,
                WSSPathLinkText.format("source.position", "Noten", 10))

            // No menu entry for layers without a path or already in a group.
            for index in [4, 5, 8, 9] {
                XCTAssertNil(editor.pathLinkSources(for: ids[index]), "layer \(index)")
            }
            XCTAssertNil(editor.pathLinkSources(for: ids[3]))
        }
    }

    func testAMenuEntryLinksTheSelectedLayerWithExactlyThatLayer() async throws {
        try await tools.edit(menuScene()) { editor, ids in
            let original = editor.state.workingModel
            // Two layers are called "Noten": the entry carries the hidden one's ID.
            let entry = try XCTUnwrap(
                editor.pathLinkSources(for: ids[7])?.first { $0.id == ids[6] })
            XCTAssertNotEqual(entry.title, "Noten")
            try editor.linkPath(ids[7], to: entry.id)
            let now = editor.state.workingModel
            XCTAssertEqual(now.layers[7].pathLink, now.layers[6].pathLink)
            XCTAssertNil(now.layers[0].pathLink)
            // The selected layer takes the source's shape and frame, not the reverse.
            XCTAssertEqual(
                now.layers[7].content.linkableGeometry, original.layers[6].content.linkableGeometry)
            XCTAssertEqual(
                now.layers[6],
                {
                    var layer = original.layers[6]
                    layer.pathLink = now.layers[6].pathLink
                    return layer
                }())
            // Hidden and inactive stay so; no setting of the source is taken over.
            guard case .musicNotes(let target) = now.layers[7].content,
                case .musicNotes(let source) = now.layers[6].content
            else { return XCTFail() }
            XCTAssertEqual(target.path?.enabled, false)
            XCTAssertTrue(target.visible)
            XCTAssertFalse(source.visible)

            // Joining an existing group from the menu: the count follows.
            try editor.linkPath(ids[0], to: ids[9])
            XCTAssertEqual(
                editor.pathLinkSources(for: ids[2])?.first { $0.id == ids[8] }?.members, 3)
            XCTAssertNil(editor.pathLinkSources(for: ids[0]))
        }
    }

    // MARK: Group mark

    func testTheGroupMarkFollowsRenameDuplicateDeleteUndoAndUnlink() async throws {
        let group = UUID()
        let layers = [
            named(Format.notes(), "A", link: group), named(Format.particles(), "B", link: group),
            named(Format.slime(), "C", link: group), named(Format.notes(), "D"),
        ]
        try await tools.edit(layers) { editor, ids in
            @MainActor func names(_ index: Int) -> [String]? {
                editor.pathLinkMembers(of: ids[index])?.map(\.name)
            }
            XCTAssertEqual(names(0), ["C", "B"])
            XCTAssertNil(names(3))
            XCTAssertEqual(ids.map(editor.isPathLinked), [true, true, true, false])

            try editor.renameLayer(ids[1], to: "Bahn")
            XCTAssertEqual(names(0), ["C", "Bahn"])

            editor.select(.layer(ids[2]))
            try await editor.duplicateLayer(ids[2])
            let copy = try XCTUnwrap(editor.selection?.layer)
            XCTAssertTrue(editor.isPathLinked(copy))
            XCTAssertEqual(names(0)?.count, 3)

            editor.select(.layer(copy))
            try editor.deleteLayer(copy)
            editor.select(.layer(ids[2]))
            try editor.deleteLayer(ids[2])
            XCTAssertEqual(names(0), ["Bahn"])

            // Unlinking one of two: both marks go at once.
            XCTAssertEqual(try editor.unlinkPath(ids[1]), .unlinked(dissolved: 0))
            XCTAssertNil(names(0))
            XCTAssertNil(names(1))
            XCTAssertFalse(editor.isPathLinked(ids[0]))
            editor.undoManager.undo()
            XCTAssertEqual(names(0), ["Bahn"])
            editor.undoManager.undo()
            XCTAssertEqual(names(0), ["C", "Bahn"])
            editor.undoManager.redo()
            editor.undoManager.redo()
            XCTAssertNil(names(0))
        }
    }

    // MARK: Confirmations

    /// Records presented refusals instead of opening a sheet.
    func capture(_ editor: WSSEditorDocument) -> () -> [(String, String)] {
        var shown: [(String, String)] = []
        editor.presentRefusal = { title, reason in shown.append((title, reason)) }
        return { shown }
    }

    func settle(_ condition: @escaping () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTFail("not settled")
    }

    func testDeletingALinkedPathAsksAndCancelsOrUnlinksAtomically() async throws {
        let group = UUID()
        let layers = [
            named(Format.notes(), "A", link: group), named(Format.particles(), "B", link: group),
            named(Format.notes(), "Frei"),
        ]
        try await tools.edit(layers) { editor, ids in
            let shown = capture(editor)
            var prompts: [WSSPathUnlinkPrompt] = []
            var answer = false
            editor.choosePathUnlink = { prompt in
                prompts.append(prompt)
                return answer
            }
            let original = editor.state.workingModel
            let revision = editor.state.workingRevision

            // Cancel: nothing changes, no Undo, no message.
            try editor.requestMusicNotesPathRemoval(ids[0])
            try await settle { prompts.count == 1 }
            try await Task.sleep(for: .milliseconds(30))
            lifecycle.assertUnchanged(editor, original, revision)
            XCTAssertEqual(prompts.first, WSSPathUnlinkPrompt(.removePath))
            XCTAssertTrue(shown().isEmpty)

            // Confirm: unlinked and deleted in one step; the other member is alone.
            answer = true
            try editor.requestMusicNotesPathRemoval(ids[0])
            try await settle { editor.state.workingRevision != revision }
            let now = editor.state.workingModel
            XCTAssertNil(now.layers[0].content.storedPath)
            XCTAssertNil(now.layers[0].pathLink)
            XCTAssertNil(now.layers[1].pathLink)
            XCTAssertEqual(now.layers[1].content, original.layers[1].content)
            lifecycle.assertOneStep(editor, original, now)

            // An unlinked layer deletes without asking, as before.
            try editor.requestMusicNotesPathRemoval(ids[2])
            XCTAssertNil(editor.state.workingModel.layers[2].content.storedPath)
            XCTAssertEqual(prompts.count, 2)
            XCTAssertTrue(shown().isEmpty)
        }
    }

    func testAConfirmationForAnOutdatedStateChangesNothing() async throws {
        let group = UUID()
        let layers = [
            named(Format.notes(), "A", link: group), named(Format.particles(), "B", link: group),
            named(Format.notes(), "Frei"),
        ]
        // The scene, the selection or the group changes while the sheet is open.
        let changes: [(String, (WSSEditorDocument, [WSSLayerID]) throws -> Void)] = [
            ("scene", { editor, ids in try editor.setVisibility(false, layer: ids[2]) }),
            ("selection", { editor, ids in editor.select(.layer(ids[2])) }),
            ("unlinked", { editor, ids in try editor.unlinkPath(ids[1]) }),
        ]
        for (name, change) in changes {
            try await tools.edit(layers) { editor, ids in
                let shown = capture(editor)
                editor.choosePathUnlink = { _ in
                    try? change(editor, ids)
                    return true
                }
                try editor.requestMusicNotesPathRemoval(ids[0])
                try await settle { !shown().isEmpty }
                let before = editor.state.workingModel
                XCTAssertNotNil(before.layers[0].content.storedPath, name)
                XCTAssertEqual(shown().first?.1, WSSPathLinkText.text("refusal.stale"), name)
                XCTAssertEqual(lifecycle.tools.undoSteps(editor), name == "selection" ? 0 : 1)
            }
        }
    }

    func testChangingALinkedParticlesSourceAsksAndKeepsTheClosedPathNotice() async throws {
        let group = UUID()
        let slime = UUID()
        let layers = [
            named(Format.particles(), "P", link: group), named(Format.notes(), "N", link: group),
            named(Format.particles(), "Q", link: slime), named(Format.slime(), "S", link: slime),
        ]
        try await tools.edit(layers) { editor, ids in
            var answer = false
            var asked = 0
            editor.choosePathUnlink = { prompt in
                XCTAssertEqual(prompt, WSSPathUnlinkPrompt(.particlesSource(.scene)))
                asked += 1
                return answer
            }
            let field = WSSParticlesText.text("sourceType")
            let original = editor.state.workingModel
            let revision = editor.state.workingRevision
            editor.select(.layer(ids[0]))
            editor.requestParticlesSource(ids[0], to: .scene)
            try await settle { asked == 1 }
            try await Task.sleep(for: .milliseconds(30))
            lifecycle.assertUnchanged(editor, original, revision)
            XCTAssertNil(editor.fieldNotice)

            answer = true
            editor.requestParticlesSource(ids[0], to: .scene)
            try await settle { editor.state.workingRevision != revision }
            let now = editor.state.workingModel
            XCTAssertEqual(
                editor.particlesLayer(ids[0]).map { WSSParticlesSourceKind($0.source) }, .scene)
            XCTAssertNil(now.layers[0].pathLink)
            XCTAssertNil(now.layers[1].pathLink)
            XCTAssertNil(editor.fieldNotice)
            lifecycle.assertOneStep(editor, original, now)

            // Open to closed in a Slime group asks nothing and keeps the accepted notice.
            editor.select(.layer(ids[2]))
            editor.requestParticlesSource(ids[2], to: .closedPath)
            XCTAssertEqual(asked, 2)
            try await settle { editor.fieldNotice != nil }
            let notice = try XCTUnwrap(editor.fieldNotice(layer: ids[2], field: field))
            XCTAssertTrue(notice.text.contains("S"), notice.text)
            XCTAssertEqual(editor.state.workingModel, now)
        }
    }

    func testLinkedTextAsksBeforeItLeavesThePath() async throws {
        let group = UUID()
        let layers = [
            named(scenes.textMember(), "T", link: group), named(Format.notes(), "N", link: group),
            named(Format.text(), "Frei"),
        ]
        typealias Request = (WSSEditorDocument, WSSLayerID) throws -> Void
        let requests: [(WSSPathLifecycleOperation, WSSTextLayer.Arrangement, Request)] = [
            (.textArrangement(.copies), .copies, { try $0.requestTextArrangement(.copies, $1) }),
            (.resetText, .block, { try $0.requestTextReset($1) }),
        ]
        for (operation, arrangement, request) in requests {
            try await tools.edit(layers) { editor, ids in
                let shown = capture(editor)
                var prompts: [WSSPathUnlinkPrompt] = []
                var answer = false
                editor.choosePathUnlink = { prompt in
                    prompts.append(prompt)
                    return answer
                }
                let original = editor.state.workingModel
                let revision = editor.state.workingRevision
                try request(editor, ids[0])
                try await settle { prompts.count == 1 }
                try await Task.sleep(for: .milliseconds(30))
                lifecycle.assertUnchanged(editor, original, revision)
                XCTAssertEqual(prompts, [WSSPathUnlinkPrompt(operation)])

                answer = true
                try request(editor, ids[0])
                try await settle { editor.state.workingRevision != revision }
                let now = editor.state.workingModel
                XCTAssertEqual(now.layers.map(\.pathLink), [nil, nil, nil])
                XCTAssertEqual(editor.textLayer(ids[0])?.motion.arrangement, arrangement)
                XCTAssertEqual(now.layers[1].content, original.layers[1].content)
                lifecycle.assertOneStep(editor, original, now)

                // Unlinked text asks nothing, and the path arrangement never does.
                editor.select(.layer(ids[2]))
                try editor.requestTextArrangement(.path, ids[2])
                try request(editor, ids[2])
                XCTAssertEqual(editor.textLayer(ids[2])?.motion.arrangement, arrangement)
                XCTAssertEqual(prompts.count, 2)
                XCTAssertTrue(shown().isEmpty)
            }
        }
        // Something else changed while the question was open.
        try await tools.edit(layers) { editor, ids in
            let shown = capture(editor)
            editor.choosePathUnlink = { _ in
                try? editor.setVisibility(false, layer: ids[2])
                return true
            }
            try editor.requestTextReset(ids[0])
            try await settle { !shown().isEmpty }
            XCTAssertEqual(shown().first?.0, WSSTextStrings.text("notChanged"))
            XCTAssertEqual(shown().first?.1, WSSPathLinkText.text("refusal.stale"))
            XCTAssertEqual(editor.state.workingModel.layers[0].pathLink, group)
        }
    }

    func testTheMenuOffersTextOnlyAlongItsPath() async throws {
        let layers = [
            named(Format.notes(), "Noten"), named(Format.text(), "Schrift"),
            named(Format.text(Format.open, .block), "Block"), named(Format.text(), "Zweite"),
        ]
        try await tools.edit(layers) { editor, ids in
            XCTAssertEqual(
                editor.pathLinkSources(for: ids[0])?.map(\.title), ["Zweite", "Schrift"])
            XCTAssertEqual(
                editor.pathLinkSources(for: ids[1])?.map(\.title), ["Zweite", "Noten"])
            XCTAssertNil(editor.pathLinkSources(for: ids[2]))
            try editor.linkPath(ids[1], to: ids[0])
            try editor.linkPath(ids[3], to: ids[1])
            XCTAssertEqual(
                editor.pathLinkMembers(of: ids[1])?.map(\.name).sorted(), ["Noten", "Zweite"])
            XCTAssertEqual(ids.map { editor.pathGroupNumber(of: $0) }, [1, 1, nil, 1])
        }
    }

    func testTheConfirmationSheetCancelsByDefault() {
        for language in ["de", "en"] {
            for operation in [
                WSSPathLifecycleOperation.removePath, .particlesSource(.point),
                .textArrangement(.block), .resetText,
            ] {
                let prompt = WSSPathUnlinkPrompt(operation, language: language)
                XCTAssertFalse(prompt.title.isEmpty)
                XCTAssertFalse(prompt.explanation.isEmpty)
                XCTAssertNotEqual(prompt.title, prompt.explanation)
            }
        }
        XCTAssertEqual(
            WSSPathUnlinkPrompt(.removePath, language: "de").title,
            "Verknüpfung lösen und Pfad löschen?")
        XCTAssertEqual(
            WSSPathUnlinkPrompt(.removePath, language: "de").confirm, "Lösen und löschen")
        let alert = WSSEditorCoordinator.pathUnlinkAlert(WSSPathUnlinkPrompt(.removePath))
        XCTAssertEqual(alert.buttons.count, 2)
        XCTAssertEqual(alert.buttons[0].title, ProductText.cancel.text)
        XCTAssertTrue(alert.buttons[1].hasDestructiveAction)
        XCTAssertNotNil(alert.accessoryView, "Return and Escape cancel")
        XCTAssertEqual(alert.alertStyle, .warning)
    }

    // MARK: Refusals

    func testRefusedLinksExplainThemselvesAndChangeNothing() async throws {
        let (tight, _) = try scenes.tightSlime(width: Format.region.width)
        let longer = WSSPathLink.Geometry(
            region: .init(x: 0, y: 0, width: Format.region.width * 3, height: 240),
            closed: false, anchors: Format.open.anchors)
        let layers = [
            named(lifecycle.withGeometry(Format.notes(), longer), "Lang"), named(tight, "Eng"),
            named(Format.particles(Format.closed), "Ring"),
        ]
        try await tools.edit(layers) { editor, ids in
            let shown = capture(editor)
            let original = editor.state.workingModel
            let revision = editor.state.workingRevision
            for (target, source) in [(1, 0), (1, 2)] {
                editor.showingRefusal(WSSPathLinkText.text("notLinked")) {
                    try editor.linkPath(ids[target], to: ids[source])
                }
            }
            try await settle { shown().count == 2 }
            lifecycle.assertUnchanged(editor, original, revision)
            XCTAssertEqual(
                shown().map(\.0), Array(repeating: WSSPathLinkText.text("notLinked"), count: 2))
            XCTAssertTrue(shown()[0].1.contains("Eng"), shown()[0].1)
            XCTAssertTrue(shown()[1].1.contains("Eng"), shown()[1].1)
        }
    }

    func testEveryTextExistsInGermanAndEnglish() throws {
        let keys = [
            "menu", "takesPath", "noSources", "source.linked", "source.closed",
            "source.position", "notLinked", "groupLabel", "unlinkGroup", "members.none",
            "members.one", "members.many", "link", "unlink",
        ]
        let refusals: [WSSPathLinkRefusal.Reason] = [
            .sameLayer, .unsupportedLayer, .missingPath, .otherGroup, .linked, .stale,
        ]
        let prefix = "editor.path.link."
        for key in keys
            + ["removePath", "source", "arrangement", "resetText"].flatMap({ kind in
                ["title", "explanation", "action"].map { "confirm.\(kind).\($0)" }
            })
        {
            let german = Localization.string(key: prefix + key, language: "de")
            let english = Localization.string(key: prefix + key, language: "en")
            XCTAssertFalse(german.isEmpty || english.isEmpty, key)
            XCTAssertFalse(german.contains(prefix) || english.contains(prefix), key)
            XCTAssertNotEqual(german, english, key)
        }
        for reason in refusals {
            let refusal = WSSPathLinkRefusal(reason: reason, layers: [])
            let german = refusal.localized(language: "de")
            let english = refusal.localized(language: "en")
            XCTAssertNotEqual(german, english)
            XCTAssertEqual(EditorErrorPresentation.message(refusal, language: "en"), english)
        }
        XCTAssertEqual(
            Localization.string(key: prefix + "menu", language: "de"),
            "Mit anderem Pfad verknüpfen")
        let usesGerman = Localization.bundle.preferredLocalizations.first == "de"
        for (key, german, english) in [
            ("groupLabel", "Verknüpfter Pfad (Gruppe 3)", "Linked path (group 3)"),
            ("unlinkGroup", "Verknüpfung lösen (Gruppe 3)", "Unlink Path (Group 3)"),
        ] {
            for (language, expected) in [("de", german), ("en", english)] {
                let template = Localization.string(key: prefix + key, language: language)
                XCTAssertEqual(
                    String(format: template, locale: Locale(identifier: language), 3), expected, key
                )
            }
            XCTAssertEqual(WSSPathLinkText.format(key, 3), usesGerman ? german : english, key)
        }
        XCTAssertEqual(
            Localization.string(key: prefix + "menu", language: "en"), "Link with Another Path")
        XCTAssertEqual(Localization.string(key: prefix + "unlink", language: "en"), "Unlink Path")
        XCTAssertEqual(
            Localization.string(key: "editor.path.group.keep.link", language: "en"),
            "The link was not created. No layer was changed.")
        XCTAssertEqual(
            Localization.string(key: "editor.path.group.keep.link", language: "de"),
            "Die Verknüpfung wurde nicht erstellt. Keine Ebene wurde geändert.")
        XCTAssertEqual(
            Localization.string(key: prefix + "unlink", language: "de"), "Verknüpfung lösen")
    }

    // MARK: Saving and opening again

    func testLinksSurviveSavingAndOpeningAgain() async throws {
        var saved: Data?
        try await tools.edit([named(Format.notes(), "A"), named(Format.particles(), "B")]) {
            editor, ids in
            try editor.linkPath(ids[1], to: ids[0])
            saved = try editor.state.workingModel.encoded()
        }
        let reopened = try Document.decode(data: XCTUnwrap(saved))
        try await tools.edit(reopened.layers) { editor, ids in
            XCTAssertEqual(editor.pathLinkMembers(of: ids[0])?.map(\.name), ["B"])
            XCTAssertNil(editor.pathLinkSources(for: ids[1]))
            XCTAssertEqual(try editor.unlinkPath(ids[0]), .unlinked(dissolved: 1))
        }
    }

    // MARK: Windows

    /// Chain marks in the rows of the layer list, read from each row's accessibility
    /// elements. The rows are not reachable from the window's own element tree.
    func marks(_ window: NSWindow) -> Int {
        guard let table = windows.find(NSTableView.self, in: window.contentView) else {
            XCTFail("no layer list")
            return 0
        }
        func found(_ any: Any, _ depth: Int) -> Bool {
            guard depth < 12, let object = any as? NSObject else { return false }
            if object.value(forKey: "accessibilityIdentifier") as? String == "wss.layer.pathLink" {
                return true
            }
            let children = object.value(forKey: "accessibilityChildren") as? [Any] ?? []
            return children.contains { found($0, depth + 1) }
        }
        return (0..<table.numberOfRows).filter { row in
            table.rowView(atRow: row, makeIfNecessary: true).map { found($0, 0) } ?? false
        }.count
    }

    func indicator(_ window: NSWindow) -> NSObject? {
        base.elements(window).first { $0.id == "wss.path.link" }?.object
    }

    func testTheWindowShowsAndUpdatesTheGroupWithoutMovingTheStage() async throws {
        let log = RuntimeWarningLog()
        defer { XCTAssertEqual(try? log.warnings(), []) }
        let group = UUID()
        // Eight members with long names, and two free layers.
        // Few particles each, within the shared particle budget of the scene.
        func particles(_ name: String, link: UUID?) -> Layer {
            var layer = named(Format.particles(), name, link: link)
            if case .particles(var value) = layer.content {
                value.count = 40
                layer.content = .particles(value)
            }
            return layer
        }
        // At most eight Particles layers per scene: six of them and two Music Notes.
        var layers = (1...6).map { particles("Partikel mit langem Namen \($0)", link: group) }
        layers += (7...8).map { named(Format.notes(), "Noten mit langem Namen \($0)", link: group) }
        layers += [particles("Frei", link: nil), named(Format.notes(), "Noten frei")]
        for size in [NSSize(width: 1400, height: 900), NSSize(width: 1000, height: 520)] {
            try await windows.withWindow(try scenes.scene(layers), size: size) { editor, window in
                let ids = editor.identity.layers.map(\.id)
                let name = "\(Int(size.width))×\(Int(size.height))"
                editor.select(.layer(ids[0]))
                try await base.settle(window)
                let stage = try base.stage(window)
                XCTAssertEqual(marks(window), 8, name)

                // Compact even for a large group: two lines of names at most.
                let mark = try XCTUnwrap(indicator(window), name)
                let box = try base.frame(mark, window)
                print("T9f \(name): group mark \(windows.rect(box))")
                XCTAssertLessThan(box.height, 110, name)
                XCTAssertGreaterThan(box.height, 30, name)
                XCTAssertTrue(
                    base.visible(try base.inspector(window)).insetBy(dx: -1, dy: -1).contains(box),
                    name)

                // The inspector only informs; unlink from the context menu of the
                // selected layer's row, the last one: the mark goes, the list follows.
                XCTAssertFalse(base.elements(window).contains { $0.id == "wss.path.unlink" })
                let menu = try groupMarks.contextMenu(window, row: ids.count - 1)
                let unlink = try XCTUnwrap(
                    menu.items.firstIndex {
                        $0.title == WSSPathLinkText.format("unlinkGroup", 1)
                    })
                menu.performActionForItem(at: unlink)
                try await base.settle(window)
                XCTAssertNil(editor.state.workingModel.layers[0].pathLink, name)
                XCTAssertNil(indicator(window), name)
                XCTAssertEqual(marks(window), 7, name)
                XCTAssertEqual(try base.stage(window), stage, name)

                // Undo brings both marks back; a new link shows them.
                editor.undoManager.undo()
                try await base.settle(window)
                XCTAssertNotNil(indicator(window), name)
                XCTAssertEqual(marks(window), 8, name)
                try editor.linkPath(ids[9], to: ids[8])
                try await base.settle(window)
                XCTAssertEqual(marks(window), 10, name)
                editor.select(.layer(ids[8]))
                try await base.settle(window)
                XCTAssertNotNil(indicator(window), name)
                XCTAssertEqual(editor.pathLinkMembers(of: ids[8])?.map(\.name), ["Noten frei"])
                XCTAssertEqual(try base.stage(window), stage, name)
            }
        }
    }
}
