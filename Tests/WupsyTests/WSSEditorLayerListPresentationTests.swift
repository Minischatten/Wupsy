import AppKit
import XCTest

@testable import Wupsy

// Slime budgets reported by editor actions, and the marks and indentation of the
// structure list.
@MainActor final class WSSEditorLayerListPresentationTests: XCTestCase {
    private var fixtures: WSSEditorLivePreviewTests!

    override func setUp() async throws {
        fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
    }

    override func tearDown() async throws {
        try await fixtures.tearDown()
    }

    private func document(_ name: String) async throws -> WSSEditorDocument {
        WSSEditorDocument(project: try await fixtures.project(name))
    }

    private func layers(
        _ doc: WSSEditorDocument, _ matches: (WSSSceneDocumentV1.Layer.Content) -> Bool
    ) -> [WSSLayerID] {
        doc.state.workingModel.layers.indices.filter {
            matches(doc.state.workingModel.layers[$0].content)
        }.map { doc.identity.layers[$0].id }
    }

    private func slimes(_ doc: WSSEditorDocument) -> [WSSLayerID] {
        layers(doc) {
            if case .slime = $0 { return true }
            return false
        }
    }

    private func puddles(_ doc: WSSEditorDocument) -> [WSSLayerID] {
        layers(doc) {
            if case .slimePuddle = $0 { return true }
            return false
        }
    }

    private func assertSlimeLimit(
        _ error: Error, file: StaticString = #filePath, line: UInt = #line
    ) {
        guard case WSSSlimeTimingError.layerCapacity = error else {
            return XCTFail("Unexpected error: \(error)", file: file, line: line)
        }
    }

    private func assertPuddleLimit(
        _ error: Error, file: StaticString = #filePath, line: UInt = #line
    ) {
        guard case WSSSlimePuddleError.sceneCapacity = error else {
            return XCTFail("Unexpected error: \(error)", file: file, line: line)
        }
    }

    // The fixture uses all sixteen Slime layers and eight puddles.
    func testRejectedAddAndDuplicateNameTheLimitAndLeaveTheDocumentUntouched() async throws {
        let doc = try await document("WSS-Slime-Puddle-Hits-v1")
        defer { doc.close() }
        XCTAssertEqual(slimes(doc).count, WSSSlimeLayer.maximumLayers)
        XCTAssertEqual(puddles(doc).count, WSSSlimePuddleLayer.maximumLayers)
        let original = doc.state.workingModel
        // One earlier step, to see that the rejection leaves the history alone.
        try doc.toggleVisibility(slimes(doc)[0])
        let model = doc.state.workingModel
        let ids = doc.identity
        let revision = doc.state.workingRevision
        func unchanged(_ selection: WSSEditorSelection, _ context: String) {
            XCTAssertEqual(doc.state.workingModel, model, context)
            XCTAssertEqual(doc.identity, ids, context)
            XCTAssertEqual(doc.selection, selection, context)
            XCTAssertEqual(doc.state.workingRevision, revision, context)
            XCTAssertTrue(doc.undoManager.canUndo, context)
            XCTAssertFalse(doc.undoManager.canRedo, context)
            XCTAssertFalse(doc.duplicatingLayer, context)
        }
        // Hidden layers count, so the limit also applies to the hidden source.
        for id in slimes(doc) {
            doc.select(.layer(id))
            do {
                try await doc.duplicateLayer(id)
                XCTFail("Expected the Slime layer limit")
            } catch { assertSlimeLimit(error) }
            unchanged(.layer(id), "Slime duplicate")
        }
        for id in puddles(doc) {
            doc.select(.layer(id))
            do {
                try await doc.duplicateLayer(id)
                XCTFail("Expected the puddle limit")
            } catch { assertPuddleLimit(error) }
            unchanged(.layer(id), "puddle duplicate")
        }
        let selected = try XCTUnwrap(doc.selection)
        XCTAssertThrowsError(try doc.addSlime()) { assertSlimeLimit($0) }
        unchanged(selected, "add Slime")
        XCTAssertThrowsError(try doc.addSlimePuddle()) { assertPuddleLimit($0) }
        unchanged(selected, "add puddle")
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, original)
        XCTAssertFalse(doc.undoManager.canUndo)

        // Only Slime layers are counted: another layer can still be duplicated.
        let image = doc.identity.layers[0].id
        try await doc.duplicateLayer(image)
        XCTAssertEqual(doc.identity.layers.count, original.layers.count + 1)
    }

    func testTheDuplicateCommandPresentsTheLimit() async throws {
        let doc = try await document("WSS-Slime-Puddle-Hits-v1")
        defer { doc.close() }
        var shown: [(String, String)] = []
        doc.presentMessage = { shown.append(($0, $1)) }
        let id = slimes(doc)[0]
        doc.select(.layer(id))
        WSSEditorCommands(document: doc, window: nil).performFromControl(
            .duplicateLayer(.layer(id)))
        for _ in 0..<100 where shown.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(shown.map(\.0), [EditorText.duplicateLayer.text])
        XCTAssertEqual(
            shown.map(\.1), [EditorErrorPresentation.message(WSSSlimeTimingError.layerCapacity)])
        XCTAssertFalse(doc.isDirty)
    }

    func testLimitMessagesInBothLanguages() {
        XCTAssertEqual(
            EditorErrorPresentation.message(WSSSlimeTimingError.layerCapacity, language: "en"),
            "A wallpaper can contain at most 16 Slime layers, hidden ones included. "
                + "No further Slime layer was added. To add another one, delete a Slime layer first."
        )
        XCTAssertEqual(
            EditorErrorPresentation.message(WSSSlimeTimingError.layerCapacity, language: "de"),
            "Ein Wallpaper kann höchstens 16 Schleimebenen enthalten, ausgeblendete mitgezählt. "
                + "Es wurde keine weitere Schleimebene angelegt. "
                + "Lösche zuerst eine Schleimebene, um eine weitere anzulegen.")
        XCTAssertEqual(
            WSSSlimePuddleError.sceneCapacity.localized(language: "en"),
            "A wallpaper can contain at most 8 slime puddles, hidden ones included. "
                + "To add another one, delete a puddle first.")
        XCTAssertEqual(
            WSSSlimePuddleError.sceneCapacity.localized(language: "de"),
            "Ein Wallpaper kann höchstens 8 Schleimpfützen enthalten, ausgeblendete mitgezählt. "
                + "Lösche zuerst eine Pfütze, um eine weitere anzulegen.")
        for language in ["en", "de"] {
            XCTAssertFalse(
                EditorErrorPresentation.message(
                    WSSSlimeTimingError.layerCapacity, language: language
                ).contains(ImportText.wssInvalid.localized(language: language)))
        }
    }

    // A file beyond the limit or with damaged values stays invalid data.
    func testInvalidSceneFilesAreStillReportedAsInvalid() async throws {
        let loaded = try await fixtures.project("WSS-Slime-Puddle-Hits-v1")
        let entry = loaded.handle.entry
        let original = try Data(contentsOf: entry)
        func broken(_ change: (inout [[String: Any]]) -> Void) async throws {
            var scene = try XCTUnwrap(
                JSONSerialization.jsonObject(with: original) as? [String: Any])
            var layers = try XCTUnwrap(scene["layers"] as? [[String: Any]])
            change(&layers)
            scene["layers"] = layers
            try JSONSerialization.data(withJSONObject: scene).write(to: entry)
            do {
                _ = try await WSSEditorProjectLoader().load(loaded.handle.wallpaper)
                XCTFail("Expected invalid data")
            } catch {
                for language in ["en", "de"] {
                    XCTAssertEqual(
                        WSSFailurePresentation(error, language: language)?.explanation,
                        ImportText.wssInvalid.localized(language: language), "\(error)")
                }
            }
        }
        try await broken { layers in
            layers.append(layers.last { $0["type"] as? String == "slime" }!)
        }
        try await broken { layers in
            let index = layers.firstIndex { $0["type"] as? String == "slime" }!
            layers[index]["transform"] = ["center": [0, 0], "size": [-1, -1]]
        }
    }

    func testBothSlimeTypesCarryTheEffectMarkAndOtherKindsKeepTheirSymbol() async throws {
        let doc = try await document("WSS-Flow-Ripple-v1")
        defer { doc.close() }
        func added(_ add: () throws -> Void) throws -> String? {
            try add()
            return doc.layerKindSymbol(try XCTUnwrap(doc.selection?.layer))
        }
        XCTAssertEqual(doc.layerKindSymbol(doc.identity.layers[0].id), "photo")
        XCTAssertEqual(try added { try doc.addSlime() }, "fx")
        XCTAssertEqual(try added { try doc.addSlimePuddle() }, "fx")
        XCTAssertEqual(try added { try doc.addStorm() }, "fx")
        XCTAssertEqual(try added { try doc.addStarfield() }, "fx")
        XCTAssertEqual(try added { try doc.addMusicNotes() }, "fx")
        XCTAssertEqual(try added { try doc.addRain() }, "fx")
        for add in [doc.addTrail, doc.addFog] {
            XCTAssertEqual(try added(add), "fx")
        }
        let effects = doc.structureRows.filter { $0.depth == 1 }
        XCTAssertFalse(effects.isEmpty)
        XCTAssertTrue(effects.allSatisfy { $0.symbol == "fx" })
        // The visibility button of a layer row is no effect mark.
        XCTAssertTrue(doc.structureRows.filter { $0.depth == 0 }.allSatisfy { $0.symbol != "fx" })
        let images = doc.identity.layers.map(\.id).filter { doc.layerKindSymbol($0) == "photo" }
        XCTAssertEqual(images, Array(doc.identity.layers.map(\.id).prefix(3)))
        try doc.toggleVisibility(images[0])
        XCTAssertNil(doc.layerKindSymbol(images[0]))
    }

    func testEffectRowsAreIndentedUnderTheirImageOnly() async throws {
        let doc = try await document("WSS-Flow-Ripple-v1")
        defer { doc.close() }
        try doc.addSlime()
        try doc.addSlimePuddle()
        // Rain, Cursor Trail and Fog now carry a mark as well and share the column.
        try doc.addRain()
        try doc.addTrail()
        try doc.addFog()
        let controller = WSSEditorWindowController(document: doc, onClose: {})
        defer { controller.close() }
        controller.showWindow(nil)
        enableEnhancedUserInterface()
        let content = try XCTUnwrap(controller.window?.contentView)
        for _ in 0..<5 {
            await doc.waitForPreview()
            content.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(60))
        }
        func table(_ view: NSView) -> NSTableView? {
            if let table = view as? NSTableView { return table }
            return view.subviews.lazy.compactMap { table($0) }.first
        }
        let list = try XCTUnwrap(table(content))
        // Left edges of the static texts, by their text.
        var edges: [String: Set<CGFloat>] = [:]
        func visit(_ element: Any, _ depth: Int) {
            guard depth < 40, let object = element as? NSObject else { return }
            func value(_ key: String) -> Any? {
                object.responds(to: Selector((key))) ? object.value(forKey: key) : nil
            }
            if value("accessibilityRole") as? String == "AXStaticText",
                let frame = (value("accessibilityFrame") as? NSValue)?.rectValue
            {
                for key in ["accessibilityValue", "accessibilityLabel"] {
                    if let text = value(key) as? String, !text.isEmpty {
                        edges[text, default: []].insert(frame.minX.rounded())
                    }
                }
            }
            for child in value("accessibilityChildren") as? [Any] ?? [] {
                visit(child, depth + 1)
            }
        }
        for row in 0..<list.numberOfRows {
            if let cell = list.view(atColumn: 0, row: row, makeIfNecessary: true) { visit(cell, 0) }
        }
        func edge(_ rows: [WSSEditorStructureRow]) throws -> Set<CGFloat> {
            try rows.reduce(into: Set<CGFloat>()) {
                $0.formUnion(try XCTUnwrap(edges[$1.title], "no text for \($1.title)"))
            }
        }
        let rows = doc.displayedStructureRows
        // Image, Slime and puddle titles share one column: no layer is indented.
        let layerEdges = try edge(rows.filter { $0.depth == 0 })
        let effectEdges = try edge(rows.filter { $0.depth == 1 })
        XCTAssertEqual(layerEdges.count, 1, "\(edges)")
        XCTAssertEqual(effectEdges.count, 1, "\(edges)")
        XCTAssertGreaterThan(
            try XCTUnwrap(effectEdges.first), try XCTUnwrap(layerEdges.first) + 8)
        // Selection through the native list still addresses the indented row.
        let effect = try XCTUnwrap(rows.firstIndex { $0.depth == 1 })
        list.selectRowIndexes(IndexSet(integer: effect), byExtendingSelection: false)
        for _ in 0..<50 where doc.selection != rows[effect].id {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(doc.selection, rows[effect].id)
    }
}
