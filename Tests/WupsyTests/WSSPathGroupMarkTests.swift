import AppKit
import XCTest

@testable import Wupsy

/// Group numbers and colors of linked paths, and linking and unlinking from the layer
/// list's context menu. Productive entry points, real editor windows and the context
/// menu AppKit builds for a row; synthetic scenes only.
@MainActor final class WSSPathGroupMarkTests: XCTestCase {
    typealias Document = WSSSceneDocumentV1
    typealias Layer = WSSSceneDocumentV1.Layer
    typealias Format = WSSPathLinkFormatTests

    let ui = WSSPathLinkInterfaceTests()
    let scenes = WSSPathGroupChangeTests()
    let tools = WSSPathGroupToolTests()
    let base = WSSParticlesSourceNoticeTests()
    let windows = WSSFrameNoticePreviewGeometryTests()

    private var usesGerman: Bool { Localization.bundle.preferredLocalizations.first == "de" }

    private var expectedSourceTitles: [String] {
        if usesGerman {
            return [
                "A3 (Gruppe 1, 3 Ebenen)", "B2 (Gruppe 2, 2 Ebenen)",
                "A2 (Gruppe 1, 3 Ebenen)", "B1 (Gruppe 2, 2 Ebenen)",
                "A1 (Gruppe 1, 3 Ebenen)",
            ]
        }
        return [
            "A3 (group 1, 3 layers)", "B2 (group 2, 2 layers)",
            "A2 (group 1, 3 layers)", "B1 (group 2, 2 layers)",
            "A1 (group 1, 3 layers)",
        ]
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        enableEnhancedUserInterface()
    }

    func named(_ layer: Layer, _ name: String, link: UUID? = nil) -> Layer {
        ui.named(layer, name, link: link)
    }

    func number(_ editor: WSSEditorDocument, _ ids: [WSSLayerID], _ index: Int) -> Int? {
        editor.pathGroupNumber(of: ids[index])
    }

    /// Model order, mixed groups (the list shows it reversed):
    /// 0 A1, 1 B1, 2 frei, 3 A2, 4 B2, 5 A3.
    func mixedScene() -> (layers: [Layer], a: UUID, b: UUID) {
        let a = UUID()
        let b = UUID()
        let layers = [
            named(Format.notes(), "A1", link: a), named(Format.particles(), "B1", link: b),
            named(Format.notes(), "frei"), named(Format.particles(), "A2", link: a),
            named(Format.notes(), "B2", link: b), named(Format.slime(), "A3", link: a),
        ]
        return (layers, a, b)
    }

    // MARK: Numbers

    func testIndependentGroupsHaveTheirOwnNumberOnEveryMember() async throws {
        let scene = mixedScene()
        try await tools.edit(scene.layers) { editor, ids in
            // Numbered in list order: A3 is the top layer.
            XCTAssertEqual(ids.indices.map { number(editor, ids, $0) }, [1, 2, nil, 1, 2, 1])
            XCTAssertEqual(editor.pathGroupNumbers(), [scene.a: 1, scene.b: 2])
            XCTAssertNotEqual(WSSPathGroupStyle.color(1), WSSPathGroupStyle.color(2))
            // The same number in the inspector text and in the menu entry of a source.
            XCTAssertEqual(
                WSSPathLinkText.format("groupLabel", 2),
                usesGerman ? "Verknüpfter Pfad (Gruppe 2)" : "Linked path (group 2)")
            let sources = try XCTUnwrap(editor.pathLinkSources(for: ids[2]))
            XCTAssertEqual(
                sources.map(\.label),
                expectedSourceTitles)
        }
    }

    func testNumbersStayWhileLayersMoveRenameAndGroupsChange() async throws {
        let scene = mixedScene()
        try await tools.edit(scene.layers) { editor, ids in
            XCTAssertEqual(editor.pathGroupNumbers(), [scene.a: 1, scene.b: 2])
            // Moving a member of group 2 above every member of group 1 keeps the numbers.
            try editor.moveLayer(ids[4], to: 5)
            try editor.renameLayer(ids[1], to: "Neu")
            XCTAssertEqual(editor.pathGroupNumbers(), [scene.a: 1, scene.b: 2])
            XCTAssertEqual(number(editor, ids, 4), 2)

            // Joining and leaving: the group keeps its number.
            try editor.linkPath(ids[2], to: ids[4])
            XCTAssertEqual(number(editor, ids, 2), 2)
            XCTAssertEqual(try editor.unlinkPath(ids[0]), .unlinked(dissolved: nil))
            XCTAssertNil(number(editor, ids, 0))
            XCTAssertEqual(editor.pathGroupNumbers(), [scene.a: 1, scene.b: 2])

            // Group 1 dissolves; group 2 keeps its number, a new group takes the free 1.
            _ = try editor.unlinkPath(ids[3])
            XCTAssertEqual(editor.pathGroupNumbers(), [scene.b: 2])
            try editor.linkPath(ids[0], to: ids[3])
            XCTAssertEqual(number(editor, ids, 0), 1)
            XCTAssertEqual(number(editor, ids, 3), 1)
            XCTAssertEqual(number(editor, ids, 4), 2)
        }
    }

    func testUndoRedoAndOpeningAgainKeepOrRebuildNumbers() async throws {
        let scene = mixedScene()
        var saved: Data?
        try await tools.edit(scene.layers) { editor, ids in
            XCTAssertEqual(editor.pathGroupNumbers(), [scene.a: 1, scene.b: 2])
            // Group 1 dissolves; Undo brings its UUID back and with it its number.
            _ = try editor.unlinkPath(ids[0])
            _ = try editor.unlinkPath(ids[3])
            XCTAssertEqual(editor.pathGroupNumbers(), [scene.b: 2])
            editor.undoManager.undo()
            editor.undoManager.undo()
            XCTAssertEqual(editor.pathGroupNumbers(), [scene.a: 1, scene.b: 2])
            editor.undoManager.redo()
            editor.undoManager.redo()
            XCTAssertEqual(editor.pathGroupNumbers(), [scene.b: 2])
            editor.undoManager.undo()
            editor.undoManager.undo()
            // Group 2 now becomes the top group: numbers stay for this session.
            try editor.moveLayer(ids[1], to: 5)
            XCTAssertEqual(editor.pathGroupNumbers(), [scene.a: 1, scene.b: 2])
            saved = try editor.state.workingModel.encoded()
        }
        // Nothing of the numbers is saved: opening again numbers in list order.
        let data = try XCTUnwrap(saved)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("Gruppe"))
        let reopened = try Document.decode(data: data)
        try await tools.edit(reopened.layers) { editor, _ in
            XCTAssertEqual(editor.pathGroupNumbers(), [scene.b: 1, scene.a: 2])
        }
    }

    func testMoreGroupsThanColorsKeepUniqueNumbers() async throws {
        let count = WSSPathGroupStyle.colors.count + 3
        var layers: [Layer] = []
        for index in 0..<count {
            let group = UUID()
            layers += [
                named(Format.notes(), "N\(index)", link: group),
                named(Format.slime(), "S\(index)", link: group),
            ]
        }
        try await tools.edit(layers) { editor, ids in
            let numbers = editor.pathGroupNumbers()
            XCTAssertEqual(Set(numbers.values), Set(1...count))
            XCTAssertEqual(
                WSSPathGroupStyle.color(1),
                WSSPathGroupStyle.color(WSSPathGroupStyle.colors.count + 1))
            XCTAssertEqual(Set(WSSPathGroupStyle.colors).count, WSSPathGroupStyle.colors.count)
            // Every member of one group shows the same number.
            for pair in stride(from: 0, to: ids.count, by: 2) {
                XCTAssertEqual(number(editor, ids, pair), number(editor, ids, pair + 1))
            }
        }
    }

    // MARK: Context menu entries

    /// Model order: 0 Ziel (notes), 1 Linear (path off), 2 Fall (slime without surface
    /// flow, kept path), 3 Versteckt (hidden), 4 Leer (no path), 5 Nebel, 6/7 group.
    func contextScene() -> [Layer] {
        let group = UUID()
        return [
            named(Format.notes(), "Ziel"),
            named(ui.linear(Format.notes()), "Linear"),
            named(Format.slime(flows: false), "Fall"),
            named(ui.hidden(Format.notes()), "Versteckt"),
            named(Format.notes(nil), "Leer"),
            named(Layer(content: .fog(WSSFogLayer(fog: .defaults))), "Nebel"),
            named(Format.particles(), "G1", link: group),
            named(Format.notes(), "G2", link: group),
        ]
    }

    func testInactivePathsAndHiddenLayersLinkAndUnlinkWithoutChangingTheirMode() async throws {
        try await tools.edit(contextScene()) { editor, ids in
            // Inactive and hidden layers are targets and sources; no path, no fog: neither.
            for index in [1, 2, 3] {
                let sources = try XCTUnwrap(editor.pathLinkSources(for: ids[index]), "\(index)")
                XCTAssertFalse(sources.contains { $0.id == ids[4] || $0.id == ids[5] })
            }
            XCTAssertNil(editor.pathLinkSources(for: ids[4]))
            XCTAssertNil(editor.pathLinkSources(for: ids[5]))

            let before = editor.state.workingModel
            try editor.linkPath(ids[1], to: ids[7])
            try editor.linkPath(ids[2], to: ids[7])
            try editor.linkPath(ids[3], to: ids[7])
            let now = editor.state.workingModel
            for index in [1, 2, 3] {
                XCTAssertEqual(now.layers[index].pathLink, now.layers[7].pathLink, "\(index)")
                XCTAssertEqual(
                    now.layers[index].content.linkableGeometry,
                    before.layers[7].content.linkableGeometry)
            }
            guard case .musicNotes(let linear) = now.layers[1].content,
                case .slime(let fall) = now.layers[2].content,
                case .musicNotes(let hidden) = now.layers[3].content
            else { return XCTFail() }
            XCTAssertEqual(linear.path?.enabled, false)
            XCTAssertFalse(fall.flows)
            XCTAssertFalse(hidden.visible)
            XCTAssertEqual(number(editor, ids, 2), number(editor, ids, 7))

            for index in [1, 2, 3] { _ = try editor.unlinkPath(ids[index]) }
            XCTAssertEqual(editor.state.workingModel.layers[1].content, before.layers[1].content)
            guard case .slime(let after) = editor.state.workingModel.layers[2].content else {
                return XCTFail()
            }
            XCTAssertFalse(after.flows)
        }
    }

    func testARefusedLinkSaysNoLinkWasMadeAndChangesNothing() async throws {
        // Slime takes no closed path: the target refuses the source's shape.
        let layers = [
            named(Format.particles(Format.closed), "Ring"), named(Format.slime(), "Schleim"),
        ]
        try await tools.edit(layers) { editor, ids in
            let model = editor.state.workingModel
            let revision = editor.state.workingRevision
            XCTAssertThrowsError(try editor.linkPath(ids[1], to: ids[0])) { error in
                let message = EditorErrorPresentation.message(error)
                XCTAssertTrue(
                    message.hasSuffix(
                        usesGerman
                            ? "Die Verknüpfung wurde nicht erstellt. Keine Ebene wurde geändert."
                            : "The link was not created. No layer was changed."),
                    message)
                XCTAssertFalse(
                    message.contains(
                        usesGerman ? "Keiner der verknüpften Pfade" : "None of the linked paths"),
                    message)
            }
            XCTAssertEqual(editor.state.workingModel, model)
            XCTAssertEqual(editor.state.workingRevision, revision)
            XCTAssertFalse(editor.undoManager.canUndo)
            XCTAssertEqual(
                Localization.string(key: "editor.path.group.keep.link", language: "en"),
                "The link was not created. No layer was changed.")
        }
    }

    // MARK: Windows and the real context menu

    /// The context menu AppKit builds for a row of the layer list.
    func contextMenu(_ window: NSWindow, row: Int) throws -> NSMenu {
        let table = try XCTUnwrap(windows.find(NSTableView.self, in: window.contentView))
        let rect = table.rect(ofRow: row)
        let point = table.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
        let event = try XCTUnwrap(
            NSEvent.mouseEvent(
                with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                pressure: 1))
        return try XCTUnwrap(table.menu(for: event))
    }

    /// Group labels of the list rows, from each row's accessibility elements, top first.
    func listMarks(_ window: NSWindow) throws -> [String?] {
        let table = try XCTUnwrap(windows.find(NSTableView.self, in: window.contentView))
        func label(_ any: Any, _ depth: Int) -> String? {
            guard depth < 12, let object = any as? NSObject else { return nil }
            if object.value(forKey: "accessibilityIdentifier") as? String == "wss.layer.pathLink" {
                return object.value(forKey: "accessibilityLabel") as? String
            }
            let children = object.value(forKey: "accessibilityChildren") as? [Any] ?? []
            return children.lazy.compactMap { label($0, depth + 1) }.first
        }
        return (0..<table.numberOfRows).map { row in
            table.rowView(atRow: row, makeIfNecessary: true).flatMap { label($0, 0) }
        }
    }

    func testTheContextMenuLinksAndUnlinksTheClickedRow() async throws {
        let log = RuntimeWarningLog()
        defer { XCTAssertEqual(try? log.warnings(), []) }
        let scene = mixedScene()
        try await windows.withWindow(
            try scenes.scene(scene.layers), size: NSSize(width: 1400, height: 900)
        ) { editor, window in
            let ids = editor.identity.layers.map(\.id)
            // The list shows A3 B2 A2 frei B1 A1.
            editor.select(.layer(ids[5]))
            try await base.settle(window)
            let stage = try base.stage(window)
            let g1 = WSSPathLinkText.format("groupLabel", 1)
            let g2 = WSSPathLinkText.format("groupLabel", 2)
            XCTAssertEqual(Array(try listMarks(window).prefix(6)), [g1, g2, g1, nil, g2, g1])

            // An unlinked row: Duplicate stays, the link submenu names the row as target.
            let free = try contextMenu(window, row: 3)
            XCTAssertEqual(
                free.items.map(\.title),
                [
                    Localization.string(key: "editor.duplicateLayer"),
                    WSSPathLinkText.text("menu"),
                ])
            let submenu = try XCTUnwrap(free.items[1].submenu)
            let titles = submenu.items.filter { !$0.isSeparatorItem }.map(\.title)
            XCTAssertEqual(titles.first, WSSPathLinkText.format("takesPath", "frei"))
            XCTAssertEqual(
                Array(titles.dropFirst()),
                expectedSourceTitles)
            XCTAssertTrue(submenu.items[1].isSectionHeader || submenu.items[0].isSectionHeader)
            // Linked sources carry the chain image on the AppKit menu item.
            let linkedItems = submenu.items.filter { expectedSourceTitles.contains($0.title) }
            XCTAssertEqual(linkedItems.count, expectedSourceTitles.count)
            XCTAssertTrue(linkedItems.allSatisfy { $0.image != nil })

            // Link the clicked, not the selected row: "frei" takes the path of B2.
            let entry = try XCTUnwrap(
                submenu.items.firstIndex { $0.title.hasPrefix("B2 ") })
            submenu.performActionForItem(at: entry)
            try await base.settle(window)
            XCTAssertEqual(editor.selection, .layer(ids[5]))
            let model = editor.state.workingModel
            XCTAssertEqual(model.layers[2].pathLink, scene.b)
            XCTAssertEqual(
                model.layers[2].content.linkableGeometry, model.layers[4].content.linkableGeometry)
            XCTAssertEqual(try listMarks(window)[3], g2)

            // A linked row offers only unlinking, with its group number.
            let linked = try contextMenu(window, row: 1)
            XCTAssertEqual(
                linked.items.map(\.title),
                [
                    Localization.string(key: "editor.duplicateLayer"),
                    WSSPathLinkText.format("unlinkGroup", 2),
                ])
            linked.performActionForItem(at: 1)
            try await base.settle(window)
            XCTAssertNil(editor.state.workingModel.layers[4].pathLink)
            XCTAssertEqual(editor.selection, .layer(ids[5]))
            XCTAssertEqual(Array(try listMarks(window).prefix(6)), [g1, nil, g1, g2, g2, g1])

            // The inspector of the selected layer only informs: no link actions.
            let labels = base.elements(window).map(\.label)
            XCTAssertFalse(labels.contains(WSSPathLinkText.format("unlinkGroup", 1)))
            XCTAssertFalse(labels.contains(WSSPathLinkText.text("menu")))
            XCTAssertFalse(base.elements(window).contains { $0.id == "wss.path.unlink" })
            XCTAssertNotNil(base.elements(window).first { $0.id == "wss.path.link" })
            XCTAssertTrue(labels.contains(g1), "inspector names group 1")
            XCTAssertEqual(try base.stage(window), stage)

            // Undo: B2 is linked again with its group number.
            editor.undoManager.undo()
            try await base.settle(window)
            XCTAssertEqual(Array(try listMarks(window).prefix(6)), [g1, g2, g1, g2, g2, g1])
            XCTAssertEqual(try base.stage(window), stage)
        }
    }

    /// Text rows link, unlink and show their group like the other rows.
    func testTheContextMenuLinksAndUnlinksText() async throws {
        let layers = [
            named(Format.notes(), "Noten"), named(scenes.textMember(), "Schrift"),
            named(Format.text(Format.open, .block), "Block"),
        ]
        try await windows.withWindow(
            try scenes.scene(layers), size: NSSize(width: 1400, height: 900)
        ) { editor, window in
            let ids = editor.identity.layers.map(\.id)
            editor.select(.layer(ids[1]))
            try await base.settle(window)
            // The list shows Block, Schrift, Noten.
            XCTAssertEqual(try contextMenu(window, row: 0).items.count, 1)
            let free = try contextMenu(window, row: 1)
            let submenu = try XCTUnwrap(free.items.last?.submenu)
            let entry = try XCTUnwrap(submenu.items.firstIndex { $0.title == "Noten" })
            submenu.performActionForItem(at: entry)
            try await base.settle(window)
            tools.assertShared(editor, [0, 1])
            let mark = WSSPathLinkText.format("groupLabel", 1)
            XCTAssertEqual(Array(try listMarks(window).prefix(3)), [nil, mark, mark])
            XCTAssertTrue(base.elements(window).contains { $0.id == "wss.path.link" })
            let linked = try contextMenu(window, row: 1)
            XCTAssertEqual(linked.items.last?.title, WSSPathLinkText.format("unlinkGroup", 1))
            linked.performActionForItem(at: linked.items.count - 1)
            try await base.settle(window)
            XCTAssertEqual(editor.state.workingModel.layers.map(\.pathLink), [nil, nil, nil])
        }
    }

    func testDeletingFromOneOfTwoGroupsRefreshesOnlyTheAffectedMarks() async throws {
        let scene = mixedScene()
        try await windows.withWindow(
            try scenes.scene(scene.layers), size: NSSize(width: 1400, height: 900)
        ) { editor, window in
            let id = editor.identity.layers[4].id
            editor.select(.layer(id))
            try await base.settle(window)
            let a = WSSPathLinkText.format("groupLabel", 1)
            let b = WSSPathLinkText.format("groupLabel", 2)
            let original: [String?] = [a, b, a, nil, b, a]
            let deleted: [String?] = [a, a, nil, nil, a]
            XCTAssertEqual(try listMarks(window), original)
            try editor.deleteLayer(id)
            try await base.settle(window)
            XCTAssertEqual(try listMarks(window), deleted)
            editor.undoManager.undo()
            try await base.settle(window)
            XCTAssertEqual(try listMarks(window), original)
            editor.undoManager.redo()
            try await base.settle(window)
            XCTAssertEqual(try listMarks(window), deleted)
        }
    }

    func testSlimeOutsideSurfaceFlowShowsItsGroupOnlyAsInformation() async throws {
        let group = UUID()
        let layers = [
            named(Format.slime(flows: false), "Fall", link: group),
            named(Format.notes(), "Noten", link: group),
        ]
        try await windows.withWindow(
            try scenes.scene(layers), size: NSSize(width: 1400, height: 900)
        ) { editor, window in
            let ids = editor.identity.layers.map(\.id)
            editor.select(.layer(ids[0]))
            try await base.settle(window)
            let elements = base.elements(window)
            XCTAssertNotNil(elements.first { $0.id == "wss.path.link" })
            XCTAssertTrue(elements.contains { $0.label == WSSPathLinkText.format("groupLabel", 1) })
            XCTAssertFalse(elements.contains { $0.id == "wss.path.unlink" })
            XCTAssertEqual(try listMarks(window).compactMap { $0 }.count, 2)
            // Unlinking from the row, without a mode change.
            let menu = try contextMenu(window, row: 1)
            XCTAssertEqual(menu.items.last?.title, WSSPathLinkText.format("unlinkGroup", 1))
            menu.performActionForItem(at: menu.items.count - 1)
            try await base.settle(window)
            guard case .slime(let slime) = editor.state.workingModel.layers[0].content else {
                return XCTFail()
            }
            XCTAssertFalse(slime.flows)
            XCTAssertNil(editor.state.workingModel.layers[0].pathLink)
            XCTAssertFalse(base.elements(window).contains { $0.id == "wss.path.link" })
        }
    }
}
