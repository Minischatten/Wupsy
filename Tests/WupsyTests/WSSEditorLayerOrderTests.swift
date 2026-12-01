import AppKit
import XCTest

@testable import Wupsy

// The structure list shows the front layer at the top. These tests check the
// displayed order and the gestures against it; the model keeps painter order.
@MainActor final class WSSEditorLayerOrderTests: XCTestCase {
    private var fixture: WSSMaskEditingTests!
    private var doc: WSSEditorDocument { fixture.doc }

    override func setUp() async throws {
        fixture = WSSMaskEditingTests()
        try await fixture.setUp()
    }

    override func tearDown() async throws {
        try await fixture.tearDown()
    }

    private var modelLayers: [WSSLayerID] { doc.identity.layers.map(\.id) }
    private var listedLayers: [WSSLayerID] {
        doc.displayedStructureRows.filter { $0.depth == 0 }.map(\.id.layer)
    }

    private func added(_ add: () throws -> Void) throws -> WSSLayerID {
        try add()
        let id = try XCTUnwrap(doc.selection?.layer)
        XCTAssertEqual(listedLayers.first, id, "A new layer is the top row")
        XCTAssertEqual(modelLayers.last, id, "and the last model layer")
        XCTAssertEqual(doc.displayedStructureRows.first?.id, .layer(id))
        return id
    }

    // The two fixture images with effects, then one layer of every other type.
    private func addEveryType() throws -> [WSSLayerID] {
        [
            try added { try doc.addRain() }, try added { try doc.addTrail() },
            try added { try doc.addStarfield() }, try added { try doc.addMusicNotes() },
            try added { try doc.addSlime() }, try added { try doc.addSlimePuddle() },
            try added { try doc.addFog() }, try added { try doc.addStorm() },
        ]
    }

    func testEveryTypeIsListedFrontFirstWithUnchangedEffectGroups() throws {
        let images = modelLayers
        let others = try addEveryType()
        XCTAssertEqual(modelLayers, images + others)
        XCTAssertEqual(listedLayers, Array(modelLayers.reversed()))
        XCTAssertEqual(doc.structureRows.filter { $0.depth == 0 }.map(\.id.layer), modelLayers)

        var expected: [WSSEditorSelection] = []
        for ids in doc.identity.layers.reversed() {
            expected.append(.layer(ids.id))
            expected += ids.effects.map { .effect(ids.id, $0) }
        }
        XCTAssertEqual(doc.displayedStructureRows.map(\.id), expected)
        XCTAssertTrue(doc.identity.layers.contains { !$0.effects.isEmpty })
        // Same rows, same titles and indentation; only the groups are reordered.
        for row in doc.displayedStructureRows {
            let model = try XCTUnwrap(doc.structureRows.first { $0.id == row.id })
            XCTAssertEqual(row.title, model.title)
            XCTAssertEqual(row.depth, model.depth)
        }
        XCTAssertEqual(
            doc.structureRows.filter { $0.depth == 0 }.map(\.title),
            modelLayers.indices.map { doc.layerDisplayName(at: $0) })
    }

    func testImportedImagesAreListedAtTheTop() async throws {
        let before = listedLayers
        let source = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: source) }
        try NativeImageTestWriter().save(
            Data([20, 40, 100, 255]), width: 1, height: 1, to: source)
        let generation = try await doc.imageImporter.load(source)
        try await doc.installImage(generation, replacing: nil)
        let image = try XCTUnwrap(doc.selection?.layer)
        XCTAssertEqual(listedLayers, [image] + before)
        XCTAssertEqual(modelLayers.last, image)
    }

    // Every layer onto every list boundary, with expanded effect groups.
    func testEveryLayerDragBoundaryFollowsTheList() throws {
        _ = try added { try doc.addRain() }
        _ = try added { try doc.addTrail() }
        let model = doc.state.workingModel
        let ids = doc.identity
        let rows = doc.displayedStructureRows
        let listed = listedLayers
        XCTAssertGreaterThan(rows.count, listed.count)
        var moved = 0
        for source in listed {
            let from = try XCTUnwrap(rows.firstIndex { $0.id == .layer(source) })
            for boundary in 0...rows.count {
                doc.undoManager.removeAllActions()
                let accepted = try doc.moveStructureRows(
                    IndexSet(integer: from), to: boundary, rows: rows,
                    session: doc.state.sessionID)
                // A boundary inside a layer group is no place for a layer.
                guard boundary == rows.count || rows[boundary].depth == 0 else {
                    XCTAssertFalse(accepted, "boundary \(boundary)")
                    XCTAssertEqual(doc.identity, ids)
                    XCTAssertFalse(doc.undoManager.canUndo)
                    continue
                }
                XCTAssertTrue(accepted)
                var expected = listed
                let position = rows.prefix(boundary).filter { $0.depth == 0 }.count
                let old = try XCTUnwrap(expected.firstIndex(of: source))
                expected.remove(at: old)
                expected.insert(source, at: position - (old < position ? 1 : 0))
                XCTAssertEqual(listedLayers, expected, "\(old) to boundary \(boundary)")
                XCTAssertEqual(modelLayers, Array(expected.reversed()))
                for entry in doc.identity.layers {
                    XCTAssertEqual(entry, ids.layers.first { $0.id == entry.id })
                }
                if expected == listed {
                    XCTAssertFalse(doc.undoManager.canUndo)
                } else {
                    moved += 1
                    XCTAssertEqual(doc.selection, .layer(source))
                    doc.undoManager.undo()
                    XCTAssertEqual(doc.state.workingModel, model)
                    XCTAssertEqual(doc.identity, ids)
                    XCTAssertEqual(doc.selection, .layer(source))
                    doc.undoManager.redo()
                    XCTAssertEqual(listedLayers, expected)
                    doc.undoManager.undo()
                }
            }
        }
        XCTAssertEqual(moved, listed.count * (listed.count - 1))
    }

    func testArrowDirectionsAndAvailabilityAtBothEnds() throws {
        _ = try added { try doc.addRain() }
        let listed = listedLayers
        XCTAssertEqual(listed.count, 3)
        XCTAssertEqual(doc.moveUpHelp, EditorText.moveLayerUp.text)
        XCTAssertEqual(doc.moveDownHelp, EditorText.moveLayerDown.text)
        for (row, up, down) in [(0, false, true), (1, true, true), (2, true, false)] {
            doc.select(.layer(listed[row]))
            XCTAssertEqual(doc.canMoveSelectionInList(by: -1), up, "row \(row)")
            XCTAssertEqual(doc.canMoveSelectionInList(by: 1), down, "row \(row)")
        }
        doc.select(.layer(listed[0]))
        let revision = doc.state.workingRevision
        try doc.moveSelectionInList(by: -1)
        XCTAssertEqual(doc.state.workingRevision, revision)
        try doc.moveSelectionInList(by: 1)
        XCTAssertEqual(listedLayers, [listed[1], listed[0], listed[2]])
        XCTAssertEqual(doc.selection, .layer(listed[0]))
        try doc.moveSelectionInList(by: -1)
        XCTAssertEqual(listedLayers, listed)
        doc.select(.layer(listed[2]))
        try doc.moveSelectionInList(by: -1)
        XCTAssertEqual(listedLayers, [listed[0], listed[2], listed[1]])
        doc.undoManager.undo()
        XCTAssertEqual(listedLayers, listed)
        XCTAssertEqual(doc.selection, .layer(listed[2]))
        doc.undoManager.redo()
        XCTAssertEqual(listedLayers, [listed[0], listed[2], listed[1]])
    }

    func testEffectArrowsKeepTheirProcessingDirection() throws {
        var model = doc.state.workingModel
        guard case .image(var image) = model.layers[0].content else { return XCTFail("image") }
        image.effects = (0..<3).map { i in
            .init(
                parameters: .ripple(WSSRippleEffect(amplitude: Float(i + 2))), mask: nil,
                field: nil)
        }
        model.layers[0].content = .image(image)
        try doc.mutate(model, name: "Setup", ids: WSSEditorIdentity(model))
        let layer = doc.identity.layers[0]
        func listed() -> [WSSEffectID] {
            doc.displayedStructureRows.compactMap {
                if case .effect(let owner, let effect) = $0.id, owner == layer.id { return effect }
                return nil
            }
        }
        XCTAssertEqual(listed(), layer.effects)
        doc.select(.effect(layer.id, layer.effects[0]))
        XCTAssertFalse(doc.canMoveSelectionInList(by: -1))
        XCTAssertTrue(doc.canMoveSelectionInList(by: 1))
        XCTAssertEqual(doc.moveUpHelp, EditorText.moveEffectEarlier.text)
        XCTAssertEqual(doc.moveDownHelp, EditorText.moveEffectLater.text)
        try doc.moveSelectionInList(by: 1)
        let expected = [layer.effects[1], layer.effects[0], layer.effects[2]]
        XCTAssertEqual(listed(), expected)
        XCTAssertEqual(doc.identity.layers[0].effects, expected)
        doc.select(.effect(layer.id, layer.effects[2]))
        XCTAssertFalse(doc.canMoveSelectionInList(by: 1))
        XCTAssertTrue(doc.canMoveSelectionInList(by: -1))
    }

    func testArrowButtonsMoveInTheListDirection() async throws {
        _ = try added { try doc.addRain() }
        let listed = listedLayers
        let controller = WSSEditorWindowController(document: doc, onClose: {})
        defer { controller.close() }
        controller.showWindow(nil)
        enableEnhancedUserInterface()
        let content = try XCTUnwrap(controller.window?.contentView)
        func settle() async throws {
            content.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(150))
        }
        // The same accessibility traversal as the invalid input tests.
        func button(_ label: String, in element: Any, depth: Int = 0) -> NSObject? {
            guard depth < 40, let object = element as? NSObject else { return nil }
            func text(_ key: String) -> String {
                object.responds(to: Selector((key)))
                    ? object.value(forKey: key) as? String ?? "" : ""
            }
            if text("accessibilityRole") == "AXButton",
                (text("accessibilityLabel") + text("accessibilityTitle")).contains(label)
            {
                return object
            }
            guard object.responds(to: #selector(NSAccessibilityProtocol.accessibilityChildren)),
                let children = object.value(forKey: "accessibilityChildren") as? [Any]
            else { return nil }
            for child in children {
                if let match = button(label, in: child, depth: depth + 1) { return match }
            }
            return nil
        }
        doc.select(.layer(listed[0]))
        try await settle()
        let down = try XCTUnwrap(button(EditorText.moveLayerDown.text, in: content), "down")
        _ = down.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
        try await settle()
        XCTAssertEqual(listedLayers, [listed[1], listed[0], listed[2]])
        let up = try XCTUnwrap(button(EditorText.moveLayerUp.text, in: content), "up")
        _ = up.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
        try await settle()
        XCTAssertEqual(listedLayers, listed)
    }

    func testEveryTypeAndEveryTriggerDuplicatesDirectlyAbove() async throws {
        let originals = [doc.identity.layers[0].id] + (try addEveryType())
        let window = WSSEditorNativeWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 200),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.editorDocument = doc
        window.contentView = NSView(frame: window.contentRect(forFrameRect: window.frame))
        defer { window.close() }
        XCTAssertTrue(window.makeFirstResponder(window))
        let commands = WSSEditorCommands(document: doc, window: window)
        let shortcut = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command,
                timestamp: 0, windowNumber: window.windowNumber, context: nil,
                characters: "d", charactersIgnoringModifiers: "d", isARepeat: false, keyCode: 2))
        // The row's context menu, the menu or toolbar command, and Cmd+D.
        let triggers: [(String, (WSSLayerID) -> Void)] = [
            ("context", { commands.performFromControl(.duplicateLayer(.layer($0))) }),
            ("menu", { _ in commands.perform(.duplicateLayer(nil)) }),
            ("shortcut", { _ in XCTAssertTrue(window.performKeyEquivalent(with: shortcut)) }),
        ]
        for original in originals {
            for (name, trigger) in triggers {
                doc.select(.layer(original))
                let ids = doc.identity
                let model = doc.state.workingModel
                let before = listedLayers
                trigger(original)
                for _ in 0..<200
                where doc.identity.layers.count == ids.layers.count || doc.duplicatingLayer {
                    try await Task.sleep(for: .milliseconds(20))
                }
                XCTAssertEqual(doc.identity.layers.count, ids.layers.count + 1, name)
                let copy = try XCTUnwrap(doc.selection?.layer)
                XCTAssertEqual(doc.selection, .layer(copy), name)
                var expected = before
                expected.insert(copy, at: try XCTUnwrap(before.firstIndex(of: original)))
                XCTAssertEqual(listedLayers, expected, name)
                doc.undoManager.undo()
                XCTAssertEqual(doc.identity, ids, name)
                XCTAssertEqual(doc.state.workingModel, model, name)
                XCTAssertEqual(doc.selection, .layer(original), name)
            }
        }
    }

    func testDeletingSelectsTheRowBelowOtherwiseTheRowAbove() throws {
        _ = try added { try doc.addRain() }
        _ = try added { try doc.addTrail() }
        let listed = listedLayers
        let ids = doc.identity
        XCTAssertEqual(listed.count, 4)
        // (deleted row, selected row afterwards) in the original list.
        for (row, next) in [(0, 1), (1, 2), (2, 3), (3, 2)] {
            doc.select(.layer(listed[row]))
            try doc.deleteSelection()
            XCTAssertEqual(doc.selection, .layer(listed[next]), "row \(row)")
            doc.undoManager.undo()
            XCTAssertEqual(doc.identity, ids)
            XCTAssertEqual(doc.selection, .layer(listed[row]))
            doc.undoManager.redo()
            XCTAssertEqual(doc.selection, .layer(listed[next]))
            doc.undoManager.undo()
        }
        for id in listed.dropLast() {
            doc.select(.layer(id))
            try doc.deleteSelection()
        }
        XCTAssertEqual(listedLayers, [listed[3]])
        XCTAssertEqual(doc.selection, .layer(listed[3]))
        XCTAssertNil(doc.currentDeletableSelection)
        try doc.deleteSelection()
        XCTAssertEqual(listedLayers, [listed[3]])
    }

    func testOpenAndRevertSelectTheTopRowWithItsTransformMode() async throws {
        for (name, transforms) in [
            ("WSS-Rain-v1", false), ("WSS-Starfield-v1", false),
            ("WSS-Slime-Puddle-Hits-v1", true), ("WSS-Storm-Lighting-v1", false),
        ] {
            let fixtures = WSSEditorLivePreviewTests()
            try await fixtures.setUp()
            defer { try? fixtures.helper.tearDownWithError() }
            let loaded = try await fixtures.project(name)
            let document = WSSEditorDocument(project: loaded)
            defer { document.close() }
            let top = try XCTUnwrap(document.displayedStructureRows.first?.id)
            XCTAssertEqual(top, .layer(try XCTUnwrap(document.identity.layers.last?.id)), name)
            XCTAssertEqual(document.selection, top, name)
            let front = try XCTUnwrap(loaded.scene.layers.last)
            XCTAssertEqual(front.visible && front.isPositionableRegion, transforms, name)
            XCTAssertEqual(document.transformModeLayer, transforms ? top.layer : nil, name)
        }
        // A positionable layer at the back does not start its transform mode
        // while an image is in front of it.
        try doc.addStarfield()
        let starfield = try XCTUnwrap(doc.selection?.layer)
        try doc.moveLayer(starfield, to: 0)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        let second = fixture.makeDocument(reopened)
        defer { second.close() }
        XCTAssertEqual(second.selection, .layer(try XCTUnwrap(second.identity.layers.last?.id)))
        XCTAssertNil(second.transformModeLayer)

        // Revert keeps a surviving selection and otherwise takes the top row.
        let kept = second.identity.layers[0].id
        try second.addRain()
        second.select(.layer(kept))
        second.revert()
        XCTAssertEqual(second.selection, .layer(kept))
        try second.addRain()
        second.revert()
        XCTAssertEqual(second.selection, .layer(try XCTUnwrap(second.identity.layers.last?.id)))
        XCTAssertEqual(second.displayedStructureRows.first?.id, second.selection)
        XCTAssertNil(second.transformModeLayer)
        try second.addStarfield()
        let added = try XCTUnwrap(second.selection?.layer)
        let savedAgain = await second.save()
        XCTAssertTrue(savedAgain)
        try second.addRain()
        second.revert()
        XCTAssertEqual(second.selection, .layer(added))
        XCTAssertEqual(second.transformModeLayer, added)
        // A surviving selection keeps its transform mode as well.
        try second.addRain()
        second.select(.layer(added))
        XCTAssertEqual(second.transformModeLayer, added)
        second.revert()
        XCTAssertEqual(second.selection, .layer(added))
        XCTAssertEqual(second.transformModeLayer, added)
    }

    func testDepthTargetsAreListedFrontFirstAndNumberedOnlyForEqualNames() throws {
        let back = doc.identity.layers[0].id
        let front = doc.identity.layers[1].id
        var model = doc.state.workingModel
        for index in 0...1 {
            guard case .image(var image) = model.layers[index].content else {
                return XCTFail("image")
            }
            image.composition = "sourceOver"
            model.layers[index].content = .image(image)
        }
        try doc.mutate(model, name: "Targets")
        try doc.renameLayer(back, to: "Back")
        try doc.renameLayer(front, to: "Front")
        try doc.addMusicNotes()
        let notes = try XCTUnwrap(doc.selection?.layer)
        XCTAssertEqual(doc.depthTargetOptions.map(\.id), [front, back])
        XCTAssertEqual(doc.depthTargetOptions.map(\.title), ["Front", "Back"])

        try doc.setDepthTarget(back, for: notes)
        let depthID = try XCTUnwrap(doc.musicNotesLayer(notes)?.depth?.target)
        try doc.renameLayer(back, to: "Photo")
        try doc.renameLayer(front, to: "Photo")
        func title(_ position: Int) -> String {
            EditorText.depthTargetSameName.format("Photo", position, 2)
        }
        XCTAssertEqual(doc.depthTargetOptions.map(\.id), [front, back])
        XCTAssertEqual(doc.depthTargetOptions.map(\.title), [title(1), title(2)])
        XCTAssertEqual(doc.layerNames.prefix(2), ["Photo", "Photo"])

        try doc.moveLayer(back, to: 1)
        XCTAssertEqual(doc.depthTargetOptions.map(\.id), [back, front])
        XCTAssertEqual(doc.depthTargetOptions.map(\.title), [title(1), title(2)])
        XCTAssertEqual(doc.depthTargetOptions.first { $0.id == back }?.depthID, depthID)
        XCTAssertEqual(doc.musicNotesLayer(notes)?.depth?.target, depthID)

        // An equally named image that cannot be a target still counts, so that
        // the position matches the layer list.
        var replacing = doc.state.workingModel
        let index = try XCTUnwrap(doc.identity.layers.firstIndex { $0.id == front })
        guard case .image(var image) = replacing.layers[index].content else {
            return XCTFail("image")
        }
        image.composition = "replace"
        replacing.layers[index].content = .image(image)
        try doc.mutate(replacing, name: "Replace")
        XCTAssertEqual(doc.depthTargetOptions.map(\.id), [back])
        XCTAssertEqual(doc.depthTargetOptions.map(\.title), [title(1)])
    }
}
