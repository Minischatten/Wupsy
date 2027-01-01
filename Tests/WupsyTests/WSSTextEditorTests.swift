import AppKit
import SwiftUI
import XCTest
import simd

@testable import Wupsy

@MainActor final class WSSTextEditorTests: XCTestCase {
    private var fixtures: WSSEditorLivePreviewTests!
    private var project: WSSLoadedEditorProject!
    private var doc: WSSEditorDocument!
    private var id: WSSLayerID!

    override func setUp() async throws {
        fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
        let loaded = try await fixtures.project("WSS-Music-Notes-Paths")
        project = loaded
        let storage = fixtures.helper.root.appendingPathComponent("library.json")
        try JSONEncoder().encode([loaded.handle.wallpaper]).write(to: storage)
        let store = ManagedWallpaperStore(storage: storage)
        doc = WSSEditorDocument(
            project: loaded,
            save: { snapshot in
                let candidate = try await WSSManifestSaveValidator().prepare(
                    snapshot, handle: loaded.handle)
                return try await store.commitWSSManifest(candidate)
            })
        try doc.addText()
        id = try XCTUnwrap(doc.identity.layers.last).id
    }

    override func tearDown() async throws {
        doc?.close()
        await doc?.waitForDraftCleanup()
        doc = nil
        project = nil
        try await fixtures?.tearDown()
    }

    private func layer(_ line: UInt = #line) throws -> WSSTextLayer {
        try XCTUnwrap(doc.textLayer(id), line: line)
    }
    private func change(_ change: (inout WSSTextLayer) -> Void) throws {
        try doc.changeText(id, name: "Change", change: change)
    }
    private static let zapfino = WSSTextLayer.Font(
        postScriptName: "Zapfino", family: "Zapfino", style: "Regular")
    /// More fields than a scene may have, for a font that needs the fine ones.
    private static let alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"
        .map { "\($0) " }.joined()

    // MARK: Layer

    func testAddDuplicateRemoveAndUndo() async throws {
        XCTAssertEqual(doc.selection, .layer(id))
        XCTAssertEqual(doc.transformModeLayer, id)
        let first = try layer()
        XCTAssertEqual(first.motion.arrangement, .block)
        XCTAssertNil(first.gradient)
        XCTAssertNil(first.relief)
        XCTAssertEqual(first.text.font, WSSTextLayer.standardFont)
        XCTAssertTrue(first.drawsText)
        XCTAssertNoThrow(try first.validate())
        try change {
            $0.text.string = "Zwei\nZeilen"
            $0.gradient = .init()
            $0.relief = .init()
        }
        let changed = try layer()
        let known = Set(doc.identity.layers.map(\.id))
        try await doc.duplicateLayer(id)
        let copy = try XCTUnwrap(doc.identity.layers.first { !known.contains($0.id) }).id
        XCTAssertEqual(doc.textLayer(copy), changed)
        try doc.changeText(copy, name: "Copy") { $0.text.string = "Kopie" }
        XCTAssertEqual(try layer(), changed)
        try doc.deleteLayer(copy)
        XCTAssertNil(doc.textLayer(copy))
        doc.undoManager.undo()
        XCTAssertEqual(doc.textLayer(copy)?.text.string, "Kopie")
        doc.undoManager.undo()
        doc.undoManager.undo()
        doc.undoManager.undo()
        XCTAssertEqual(try layer(), first)
        doc.undoManager.undo()
        XCTAssertNil(doc.textLayer(id))
        doc.undoManager.redo()
        XCTAssertEqual(try layer(), first)
        XCTAssertTrue(WSSAddMenuLayer.sorted().contains(.text))
    }

    func testArrangementsBringTheirStartingValuesButKeepChosenOnes() throws {
        try doc.setTextArrangement(.copies, id)
        XCTAssertEqual(try layer().motion.count, 3)
        XCTAssertEqual(try layer().motion.speed, 24)
        try doc.setText(.count, value: 1, layer: id)
        XCTAssertThrowsError(try doc.setText(.count, value: 0, layer: id))
        XCTAssertThrowsError(try doc.setText(.count, value: 1.5, layer: id))
        try doc.setTextArrangement(.characters, id)
        XCTAssertEqual(try layer().motion.count, 1)
        XCTAssertEqual(try layer().motion.speed, 24)
        try doc.setTextArrangement(.path, id)
        XCTAssertEqual(try layer().motion.speed, 0)
        XCTAssertEqual(try layer().motion.letters, .bent)
        XCTAssertTrue(try layer().usesActivePath)
        XCTAssertNotNil(doc.pathLayer(id))
        // A path the user changed stays as it is.
        try doc.changeMusicNotesPath(id, name: "Path") { $0?.direction = .reverse }
        let path = try layer().path
        try doc.setTextArrangement(.block, id)
        XCTAssertNil(doc.pathLayer(id))
        XCTAssertEqual(try layer().path, path)
        try doc.setTextArrangement(.path, id)
        XCTAssertEqual(try layer().path, path)
        doc.undoManager.undo()
        XCTAssertEqual(try layer().motion.arrangement, .block)
    }

    func testNumbersHaveDefaultsAndResets() throws {
        let canvas = doc.state.workingModel.canvas
        for arrangement in WSSTextLayer.Arrangement.allCases {
            try change {
                $0 = .standard(canvas: canvas)
                $0.motion.hover = .hovering
                $0.motion.rocking = .rocking
                $0.motion.spin = .init()
                $0.gradient = .init()
                $0.relief = .init()
                $0.relief?.width = WSSTextRelief.Profile.round.defaultWidth
                $0.choose(arrangement)
            }
            let start = try layer()
            for parameter in WSSTextParameter.allCases {
                let standard = parameter.standard(for: start, canvas: canvas)
                XCTAssertEqual(
                    parameter.value(in: start), standard, accuracy: 1e-4, parameter.rawValue)
                XCTAssertTrue(parameter.range.contains(standard), parameter.rawValue)
                let other = parameter.rounded(standard == 50 ? 25 : 50)
                try doc.setText(parameter, value: other, layer: id)
                XCTAssertEqual(
                    parameter.value(in: try layer()), other, accuracy: 1e-4, parameter.rawValue)
                try doc.setText(parameter, value: standard, layer: id)
                XCTAssertEqual(try layer(), start, parameter.rawValue)
            }
        }
    }

    func testResetKeepsTextPlaceAndPath() throws {
        try doc.setTextArrangement(.path, id)
        try change {
            $0.text.string = "Bleibt"
            $0.text.font = Self.zapfino
            $0.region = .init(x: 5, y: 6, width: 200, height: 100)
            $0.gradient = .init()
            $0.relief = .init()
            $0.perspective = .init()
            $0.rotation = 25
        }
        let before = try layer()
        try doc.resetText(id)
        var expected = WSSTextLayer.standard(canvas: doc.state.workingModel.canvas)
        expected.text.string = "Bleibt"
        expected.region = before.region
        expected.path = before.path
        XCTAssertEqual(try layer(), expected)
        doc.undoManager.undo()
        XCTAssertEqual(try layer(), before)
    }

    func testSliderDragIsOneUndoStep() throws {
        let before = try layer()
        XCTAssertTrue(doc.beginTextChange(id, key: "size", name: "Size"))
        for size in stride(from: 100.0, through: 200, by: 10) {
            try doc.setText(.size, value: size, layer: id)
        }
        XCTAssertTrue(doc.undoManager.canUndo)
        doc.undoManager.undo()
        XCTAssertEqual(try layer(), before)
        doc.undoManager.redo()
        XCTAssertEqual(try layer().text.size, 200)
    }

    // MARK: Material

    func testReliefKeepsWhatOnlyTextHas() throws {
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        XCTAssertEqual(try layer().reliefMaterial, .gold)
        XCTAssertNil(try layer().relief?.width)
        try change {
            $0.relief?.width = 0.02
            $0.relief?.patternArea = .text
        }
        try doc.applyMusicNotesMaterial(.silver, layer: id)
        try doc.changeMusicNotesRelief(id, name: "Edge") { $0.choose(.rim) }
        try doc.setMusicNotesRelief(.gloss, value: 30, layer: id)
        XCTAssertEqual(try layer().relief?.width, 0.02)
        XCTAssertEqual(try layer().relief?.patternArea, .text)
        XCTAssertEqual(try layer().relief?.profile, .rim)
        XCTAssertEqual(try layer().relief?.gloss, 0.3)
        try doc.resetMusicNotesRelief(id)
        XCTAssertEqual(try layer().relief, WSSTextRelief())
    }

    func testSurfacePatternAndGradientAreIndependent() async throws {
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try doc.changeMusicNotesRelief(id, name: "Pattern") {
            $0.pattern = .init(.custom)
            $0.pattern?.enabled = true
        }
        try change {
            $0.gradient = .init()
            $0.gradientArea = .character
        }
        try await doc.importMusicNotesImage(
            WSSNoteTexture.marble.url(in: Localization.bundle), as: .surface, layer: id,
            texture: .marble)
        try await doc.importMusicNotesImage(
            WSSNoteTexture.grid.url(in: Localization.bundle), as: .pattern, layer: id,
            texture: .grid)
        let full = try layer()
        XCTAssertEqual(full.surface?.textureID, "marble")
        XCTAssertEqual(full.relief?.pattern?.picture?.textureID, "grid")
        XCTAssertEqual(full.gradient, WSSColorGradient())
        try doc.setText(.gradientAngle, value: 45, layer: id)
        try change { $0.surfaceArea = .text }
        XCTAssertEqual(try layer().gradientArea, .character)
        XCTAssertEqual(try layer().relief?.patternArea, .character)
        XCTAssertEqual(try layer().relief, full.relief)
        XCTAssertEqual(try layer().surface, full.surface)
        try doc.removeMusicNotesSurface(id, name: "Remove")
        XCTAssertNil(try layer().surface)
        XCTAssertEqual(try layer().relief, full.relief)
        XCTAssertEqual(try layer().gradient?.angle, 45)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(project.handle.wallpaper)
        XCTAssertEqual(reopened.document, doc.state.workingModel)
    }

    // MARK: Budget

    func testAnEditOverTheFieldBudgetIsRefusedAndTheEditorStaysUsable() async throws {
        try change {
            $0.text.font = Self.zapfino
            $0.text.string = "Abc"
        }
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try doc.changeMusicNotesRelief(id, name: "Edge") { $0.choose(.rim) }
        let before = doc.state.workingModel
        let undo = doc.undoManager.undoActionName
        func refused(_ change: () throws -> Void, _ line: UInt = #line) {
            XCTAssertThrowsError(try change(), line: line) {
                XCTAssertEqual(
                    $0 as? WSSEditorLimitError, WSSEditorLimitError(limit: .textFields),
                    line: line)
            }
        }
        refused { try change { $0.text.string = Self.alphabet } }
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertEqual(doc.undoManager.undoActionName, undo)
        XCTAssertFalse(doc.showsReducedText)
        // Everything else goes on.
        try doc.setText(.size, value: 90, layer: id)
        XCTAssertEqual(try layer().text.size, 90)
        try change { $0.text.string = "Abcd" }
        doc.select(.layer(doc.identity.layers[0].id))
        XCTAssertEqual(doc.selection, .layer(doc.identity.layers[0].id))
        doc.select(.layer(id))
        await doc.waitForPreview()
        XCTAssertNil(doc.preparationError)
        let saved = await doc.save()
        XCTAssertTrue(saved)
    }

    /// As when a substitute for a missing font needs more than the font did.
    func testASceneOverTheBudgetIsDrawnCoarserAndCanBeEdited() async throws {
        var model = doc.state.workingModel
        var text = try layer()
        text.text.font = Self.zapfino
        text.text.string = Self.alphabet
        text.relief = .init()
        text.relief?.profile = .rim
        model.layers[model.layers.count - 1].content = .text(text)
        doc.installMutation(model, ids: nil, selected: nil)
        await doc.waitForPreview()
        XCTAssertNil(doc.preparationError)
        XCTAssertTrue(doc.showsReducedText)
        XCTAssertLessThanOrEqual(
            WSSStaticResources.textFieldBytes(doc.previewResources.texts.values),
            WSSTextDemand.budget)
        try change { $0.text.color = .init(red: 0, green: 1, blue: 0) }
        try change { $0.text.string = String(Self.alphabet.dropLast(4)) }
        XCTAssertThrowsError(try change { $0.text.string += "yzÄÖÜ" })
        try change { $0.text.string = "Abc" }
        await doc.waitForPreview()
        XCTAssertFalse(doc.showsReducedText)
    }

    // MARK: Canvas

    func testStillTextIsMovedAndScaledByItsContours() throws {
        try change { $0.text.string = "Wupsy" }
        let index = doc.identity.layers.count - 1
        let start = try XCTUnwrap(doc.state.workingModel.layers[index].canvasTransform)
        XCTAssertLessThan(start.size[0], try layer().region.width)
        XCTAssertTrue(doc.workingScene.layers[index].allowsCanvasRotation)
        XCTAssertFalse(doc.workingScene.layers[index].allowsCanvasEdgeScaling)
        XCTAssertEqual(doc.transformHint(for: id), .textBlock)
        var moved = start
        moved.center = [start.center[0] + 30, start.center[1] - 12]
        XCTAssertTrue(doc.beginCanvasTransform(id, kind: .move))
        try doc.updateCanvasTransform(moved)
        doc.endCanvasTransform()
        let place = try XCTUnwrap(doc.state.workingModel.layers[index].canvasTransform)
        XCTAssertEqual(place.center[0], moved.center[0], accuracy: 0.01)
        XCTAssertEqual(place.center[1], moved.center[1], accuracy: 0.01)
        XCTAssertEqual(place.size[0], start.size[0], accuracy: 0.01)
        let size = try layer().text.size
        var larger = place
        larger.scale = [1.5, 1.5]
        XCTAssertTrue(doc.beginCanvasTransform(id, kind: .scale(2, independent: false)))
        try doc.updateCanvasTransform(larger)
        larger.scale = [100, 100]
        XCTAssertThrowsError(try doc.updateCanvasTransform(larger))
        doc.endCanvasTransform()
        XCTAssertEqual(try layer().text.size, size * 1.5, accuracy: 0.01)
        XCTAssertNotNil(doc.visiblePathGestureNotice)
        doc.undoManager.undo()
        XCTAssertEqual(try layer().text.size, size)
        let point = doc.state.workingModel.canvas
        let hit = WSSCanvasInteractionGeometry.hit(
            point: CGPoint(
                x: Double(place.center[0]), y: Double(Float(point.height) - place.center[1])),
            scene: doc.workingScene, identity: doc.identity, selected: nil, origin: .zero, zoom: 1)
        XCTAssertEqual(hit, .image(id))
    }

    /// Real mouse events on the canvas: the round handle turns, a corner scales the turned
    /// frame around the opposite corner and the text stays selectable.
    func testStillTextIsTurnedOnTheCanvas() async throws {
        try change {
            $0.text.string = "Wupsy\ngj"
            $0.text.size = 60
        }
        let canvas = WSSCanvasScrollView(document: doc)
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 800, height: 600), styleMask: .titled,
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = canvas
        defer {
            canvas.shutdown()
            window.close()
        }
        func update() {
            canvas.update(doc, zoom: 0.7)
            canvas.layoutSubtreeIfNeeded()
        }
        update()
        let surface = try XCTUnwrap(canvas.documentView as? WSSStaticCanvasSurface)
        func mouse(_ type: NSEvent.EventType, _ scene: SIMD2<Float>) throws -> NSEvent {
            try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: type, location: surface.convert(canvas.viewPoint(for: scene), to: nil),
                    modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        func drag(_ points: [SIMD2<Float>]) throws {
            canvas.beginInteraction(try mouse(.leftMouseDown, points[0]))
            for point in points.dropFirst() {
                canvas.dragInteraction(try mouse(.leftMouseDragged, point))
            }
            canvas.endInteraction(try mouse(.leftMouseUp, points.last!))
            update()
        }
        func frame() throws -> WSSImageTransform {
            try layer().canvasTransform.native()
        }
        /// 28 points above the frame.
        func handle() throws -> SIMD2<Float> {
            let frame = try frame()
            return frame.point(SIMD2(0, 0.5)) + simd_normalize(frame.axisY) * 28 / 0.7
        }
        XCTAssertTrue(doc.activateTransformMode(id))
        update()
        let start = try layer()
        let pivot = start.regionCenter
        func turned(_ point: SIMD2<Float>, _ degrees: Float) -> SIMD2<Float> {
            let (c, s) = (cos(degrees * .pi / 180), sin(degrees * .pi / 180))
            let v = point - pivot
            return pivot + SIMD2(c * v.x - s * v.y, s * v.x + c * v.y)
        }
        let grip = try handle()
        try drag([grip, turned(grip, 25), turned(grip, 50)])
        XCTAssertEqual(try layer().rotation, 50, accuracy: 0.5)
        XCTAssertEqual(try layer().region, start.region)
        XCTAssertEqual(try layer().text, start.text)
        // The handle is where the pointer let go of it.
        XCTAssertLessThan(simd_distance(try handle(), turned(grip, 50)), 1)
        doc.undoManager.undo()
        XCTAssertEqual(try layer(), start)
        doc.undoManager.redo()
        update()
        XCTAssertEqual(try layer().rotation, 50, accuracy: 0.5)

        // Beyond half a turn the angle goes on at the other side.
        let next = try handle()
        try drag([next] + (1...8).map { turned(next, Float($0) * 20) })
        XCTAssertEqual(try layer().rotation, -150, accuracy: 0.5)
        doc.undoManager.undo()
        update()

        let before = try frame()
        let corner = before.point(SIMD2(0.5, 0.5))
        let fixed = before.point(SIMD2(-0.5, -0.5))
        try drag([corner, fixed + (corner - fixed) * 1.5])
        XCTAssertEqual(try layer().text.size, 90, accuracy: 0.5)
        XCTAssertLessThan(simd_distance(try frame().point(SIMD2(-0.5, -0.5)), fixed), 0.5)
        XCTAssertEqual(try layer().rotation, 50, accuracy: 0.5)
        let middle = try frame().center
        try drag([middle, middle + SIMD2(40, 20)])
        XCTAssertLessThan(simd_distance(try frame().center, middle + SIMD2(40, 20)), 0.1)

        // Picked inside of the turned frame, not in the corners of an upright one.
        let shown = try frame()
        func hit(_ point: SIMD2<Float>) -> WSSCanvasHit? {
            WSSCanvasInteractionGeometry.hit(
                point: canvas.viewPoint(for: point), scene: doc.workingScene,
                identity: doc.identity, selected: nil,
                origin: canvas.viewPoint(for: SIMD2(0, Float(doc.workingScene.height))),
                zoom: 0.7)
        }
        XCTAssertEqual(hit(shown.point(SIMD2(0.45, 0.4))), .image(id))
        XCTAssertNotEqual(hit(shown.point(SIMD2(0.55, 0.4))), .image(id))
        window.makeFirstResponder(nil)
        await doc.waitForPreview()
        XCTAssertNil(doc.preparationError)
    }

    func testRotationIsKeptByOtherArrangementsResetAndSaved() async throws {
        let start = try layer()
        doc.beginTextChange(id, key: "rotation", name: "Rotation")
        for value in [5.0, 20, 35] { try doc.setText(.rotation, value: value, layer: id) }
        doc.endTextChange()
        XCTAssertEqual(try layer().rotation, 35)
        doc.undoManager.undo()
        XCTAssertEqual(try layer(), start)
        doc.undoManager.redo()
        XCTAssertThrowsError(try doc.setText(.rotation, value: 181, layer: id))
        let frame = try XCTUnwrap(doc.state.workingModel.layers.last?.canvasTransform)
        for arrangement in [WSSTextLayer.Arrangement.copies, .characters, .path] {
            try doc.setTextArrangement(arrangement, id)
            XCTAssertEqual(try layer().rotation, 35)
            XCTAssertEqual(try layer().canvasTransform.rotation, 0)
        }
        try doc.setTextArrangement(.block, id)
        XCTAssertEqual(doc.state.workingModel.layers.last?.canvasTransform, frame)
        try doc.setText(.rotation, value: 0, layer: id)
        XCTAssertEqual(try layer().rotation, 0)
        try doc.setText(.rotation, value: -90, layer: id)
        try doc.resetText(id)
        XCTAssertEqual(try layer().rotation, 0)
        doc.undoManager.undo()
        XCTAssertEqual(try layer().rotation, -90)
        await doc.waitForPreview()
        guard case .text(let shown) = doc.previewResources.scene.layers.last else {
            return XCTFail()
        }
        XCTAssertEqual(shown.rotation, -90)
        // The still picture keeps the angle, only motion ends.
        guard
            case .text(let still) = WSSStaticComposition.model(doc.state.workingModel).layers.last?
                .content
        else { return XCTFail() }
        XCTAssertEqual(still.rotation, -90)
        let model = doc.state.workingModel
        let saved = await doc.save()
        XCTAssertTrue(saved)
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: model.encoded()), model)
    }

    func testTheRotationBelongsToTheBlockAndHasItsReset() async throws {
        let (window, _) = try await openInspector()
        defer { window.close() }
        for arrangement in WSSTextLayer.Arrangement.allCases {
            try doc.setTextArrangement(arrangement, id)
            try doc.setText(.rotation, value: 0, layer: id)
            try await settle(window)
            try await settle(window)
            XCTAssertEqual(
                places(window)["wss.text.slider.rotation"] != nil, arrangement == .block)
            XCTAssertNil(places(window)["wss.text.reset.rotation"])
            try doc.setText(.rotation, value: 12, layer: id)
            try await settle(window)
            try await settle(window)
            XCTAssertEqual(
                places(window)["wss.text.reset.rotation"] != nil, arrangement == .block)
        }
    }

    /// One notice for the memory limit, wherever the inspector refuses a change.
    func testTheLimitIsExplainedInTwoParts() {
        for language in ["de", "en"] {
            let error = WSSEditorLimitError(limit: .textFields)
            let summary = error.summary(language: language)
            let detail = error.detail(language: language) ?? ""
            XCTAssertFalse(summary.contains("128"), language)
            XCTAssertTrue(detail.contains("128 MiB"), language)
            XCTAssertEqual(error.localized(language: language), summary + " " + detail)
            XCTAssertFalse(summary.contains("editor.limit") || detail.contains("editor.limit"))
        }
        for limit in WSSEditorLimitError.Limit.allCases where limit != .textFields {
            XCTAssertNil(WSSEditorLimitError(limit: limit).detail())
        }
    }

    func testMovingTextHasARectangleAndPathToolsWork() throws {
        try doc.setTextArrangement(.copies, id)
        let index = doc.identity.layers.count - 1
        XCTAssertTrue(doc.workingScene.layers[index].allowsCanvasEdgeScaling)
        XCTAssertEqual(doc.transformHint(for: id), .textRegion)
        XCTAssertFalse(doc.workingScene.layers[index].allowsCanvasRotation)
        let size = try layer().text.size
        var frame = try XCTUnwrap(doc.state.workingModel.layers[index].canvasTransform)
        frame.scale = [0.5, 0.8]
        XCTAssertTrue(doc.beginCanvasTransform(id, kind: .scale(2, independent: true)))
        try doc.updateCanvasTransform(frame)
        doc.endCanvasTransform()
        XCTAssertEqual(try layer().region.width, frame.size[0] * 0.5, accuracy: 0.01)
        XCTAssertEqual(try layer().text.size, size)

        try doc.setTextArrangement(.path, id)
        XCTAssertTrue(doc.workingScene.layers[index].allowsCanvasRotation)
        let path = try layer().path
        try doc.transformPath(.rotate(degrees: 30), layer: id)
        XCTAssertNotEqual(try layer().path, path)
        try doc.setText(.position, value: 20, layer: id)
        doc.copyPath(id)
        XCTAssertTrue(doc.canPastePath(id))
        XCTAssertNil(doc.pathDepth(id))
        XCTAssertEqual(doc.pathLinkSources(for: id)?.isEmpty, false)
        XCTAssertFalse(try WSSPathPasteSettings(doc, id).supportsDepth)
        doc.beginMusicNotesPathEditing(id)
        XCTAssertEqual(doc.musicNotesPathEditLayer, id)
        try doc.setTextArrangement(.block, id)
        XCTAssertNil(doc.musicNotesPathEditLayer)
        XCTAssertNil(doc.pathLinkSources(for: id))
    }

    func testPausedPreviewStepsBothWaysAndKeepsItsTime() async throws {
        try doc.setTextArrangement(.characters, id)
        await doc.waitForPreview()
        let resources = try XCTUnwrap(doc.previewResources)
        let surface = WSSPreviewSurface(document: doc)
        defer { surface.shutdown() }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 300), styleMask: .titled,
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = surface
        window.orderFrontRegardless()
        defer { window.close() }
        surface.update(resources: resources, playing: false)
        surface.layoutSubtreeIfNeeded()
        let player = try XCTUnwrap(surface.player)
        let start = player.elapsed
        for step in 1...3 {
            for _ in 0..<100 where !surface.frameControls.forward {
                try await Task.sleep(for: .milliseconds(20))
            }
            surface.stepFrame(.forward)
            XCTAssertEqual(player.elapsed, start + Double(step) / 30, accuracy: 1e-6)
        }
        for step in (0...2).reversed() {
            for _ in 0..<100 where !surface.frameControls.backward {
                try await Task.sleep(for: .milliseconds(20))
            }
            surface.stepFrame(.backward)
            XCTAssertEqual(player.elapsed, start + Double(step) / 30, accuracy: 1e-6)
        }
        // New letters appear at the shown time.
        try change { $0.text.string = "Neu" }
        await doc.waitForPreview()
        surface.update(resources: try XCTUnwrap(doc.previewResources), playing: false)
        XCTAssertEqual(try XCTUnwrap(surface.player).elapsed, start, accuracy: 1e-6)
    }

    /// Linked text in the live preview: a change of the other member arrives at the shown
    /// time without new letters, and single steps go on from there.
    func testLinkedTextFollowsInThePausedPreview() async throws {
        try doc.setTextArrangement(.path, id)
        try doc.setText(.speed, value: 40, layer: id)
        let notes = doc.identity.layers[0].id
        try doc.linkPath(id, to: notes)
        await doc.waitForPreview()
        let surface = WSSPreviewSurface(document: doc)
        defer { surface.shutdown() }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 300), styleMask: .titled,
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = surface
        window.orderFrontRegardless()
        defer { window.close() }
        surface.update(resources: try XCTUnwrap(doc.previewResources), playing: false)
        surface.layoutSubtreeIfNeeded()
        func step(_ direction: WSSPreviewFrameDirection) async throws -> Double {
            let player = try XCTUnwrap(surface.player)
            for _ in 0..<100
            where
                !(direction == .forward
                ? surface.frameControls.forward : surface.frameControls.backward)
            {
                try await Task.sleep(for: .milliseconds(20))
            }
            surface.stepFrame(direction)
            return player.elapsed
        }
        let start = try XCTUnwrap(surface.player).elapsed
        let second = try await step(.forward)
        XCTAssertEqual(second, start + 1.0 / 30, accuracy: 1e-6)
        let fields = WSSTextFields.computations
        doc.select(.layer(notes))
        try doc.transformPath(.scale(x: 0.8, y: 0.9), layer: notes)
        let index = try XCTUnwrap(doc.identity.layers.firstIndex { $0.id == id })
        XCTAssertEqual(
            doc.state.workingModel.layers[index].content.linkableGeometry,
            doc.state.workingModel.layers[0].content.linkableGeometry)
        await doc.waitForPreview()
        XCTAssertTrue(doc.previewIsCurrent)
        XCTAssertEqual(
            doc.canvasModel, WSSStaticComposition.model(doc.state.workingModel))
        XCTAssertEqual(WSSTextFields.computations, fields)
        surface.update(resources: try XCTUnwrap(doc.previewResources), playing: false)
        XCTAssertEqual(try XCTUnwrap(surface.player).elapsed, second, accuracy: 1e-6)
        let back = try await step(.backward)
        XCTAssertEqual(back, start, accuracy: 1e-6)
    }

    /// Repeated changes of text, font and style leave nothing behind.
    func testRepeatedChangesReleaseTheirFields() async throws {
        await doc.waitForPreview()
        let living = WSSTextFields.living
        let first = try layer()
        let fonts = ["Georgia", "Helvetica", "Zapfino", "Didot"].compactMap {
            WSSTextFontList.font(in: $0, like: WSSTextLayer.standardFont)
        }
        XCTAssertEqual(fonts.count, 4)
        for round in 0..<12 {
            try change {
                $0.text.font = fonts[round % 4]
                $0.text.string = "Runde \(round)"
            }
            if round % 3 == 0 { await doc.waitForPreview() }
        }
        try change { $0 = first }
        await doc.waitForPreview()
        for _ in 0..<50 where WSSTextFields.living > living {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertLessThanOrEqual(WSSTextFields.living, living)
    }

    // MARK: Interface

    func testTypingIsOneUndoStepAndRefusedInputGoesBack() async throws {
        _ = NSApplication.shared
        try change { $0.text.string = "Wupsy" }
        var failure: Error?
        let host = NSHostingView(
            rootView: Observed(document: doc) { [id] doc in
                WSSTextEntry(
                    document: doc, layer: id!, string: doc.textLayer(id!)?.text.string ?? ""
                ) { failure = $0 }
            }.frame(width: 300, height: 90))
        let window = NSWindow(
            contentRect: NSRect(x: 40, y: 40, width: 300, height: 90), styleMask: .titled,
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        func find(_ view: NSView) -> WSSTextEntryView? {
            (view as? WSSTextEntryView) ?? view.subviews.lazy.compactMap(find).first
        }
        let entry = try XCTUnwrap(find(host))
        XCTAssertEqual(entry.string, "Wupsy")
        XCTAssertTrue(window.makeFirstResponder(entry))
        entry.setSelectedRange(NSRange(location: 5, length: 0))
        for character in " ist da" {
            entry.insertText(String(character), replacementRange: entry.selectedRange())
        }
        entry.insertNewline(nil)
        entry.insertText("Ja", replacementRange: entry.selectedRange())
        XCTAssertEqual(try layer().text.string, "Wupsy ist da\nJa")
        XCTAssertTrue(window.firstResponder === entry)
        doc.undoManager.undo()
        XCTAssertEqual(try layer().text.string, "Wupsy")
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(entry.string, "Wupsy")
        // An unfinished accent is not part of the text yet.
        entry.setSelectedRange(NSRange(location: 5, length: 0))
        entry.setMarkedText(
            "´", selectedRange: NSRange(location: 1, length: 0),
            replacementRange: entry.selectedRange())
        XCTAssertEqual(try layer().text.string, "Wupsy")
        entry.insertText("é", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(try layer().text.string, "Wupsyé")
        // Too much text is not taken over, and nothing stays locked.
        entry.insertText(
            String(repeating: "x", count: 600), replacementRange: entry.selectedRange())
        XCTAssertNotNil(failure)
        XCTAssertEqual(entry.string, "Wupsyé")
        entry.insertText("a\r\nb\tc", replacementRange: entry.selectedRange())
        XCTAssertNil(failure)
        XCTAssertEqual(try layer().text.string, "Wupsyéa\nb c")
        XCTAssertEqual(entry.string, "Wupsyéa\nb c")
        XCTAssertTrue(doc.permitsDocumentChange())
        XCTAssertTrue(doc.finishEditing())
        XCTAssertNil(doc.textDrag)
    }

    /// The whole inspector of the layer with its real text field.
    private func openInspector() async throws -> (window: NSWindow, entry: WSSTextEntryView) {
        _ = NSApplication.shared
        enableEnhancedUserInterface()
        let host = NSHostingView(
            rootView: WSSTextParameterControls(document: doc, layer: id)
                .frame(width: 330, height: 2400, alignment: .top))
        let window = NSWindow(
            contentRect: NSRect(x: 40, y: 40, width: 330, height: 2400), styleMask: .titled,
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        try await settle(window)
        func find(_ view: NSView) -> WSSTextEntryView? {
            (view as? WSSTextEntryView) ?? view.subviews.lazy.compactMap(find).first
        }
        let entry = try XCTUnwrap(find(host))
        XCTAssertTrue(window.makeFirstResponder(entry))
        entry.setSelectedRange(NSRange(location: entry.string.utf16.count, length: 0))
        return (window, entry)
    }
    private func settle(_ window: NSWindow) async throws {
        for _ in 0..<2 {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(12))
        }
    }
    /// Vertical places of the controls from the top, by identifier.
    private func places(_ window: NSWindow) -> [String: [CGFloat]] {
        func nodes(_ any: Any, _ depth: Int) -> [NSObject] {
            guard depth < 40, let object = any as? NSObject else { return [] }
            let children =
                object.responds(to: #selector(NSAccessibilityProtocol.accessibilityChildren))
                ? object.value(forKey: "accessibilityChildren") as? [Any] ?? [] : []
            return [object] + children.flatMap { nodes($0, depth + 1) }
        }
        var result: [String: [CGFloat]] = [:]
        for node in nodes(window.contentView!, 0)
        where node.responds(to: #selector(NSAccessibilityProtocol.accessibilityIdentifier))
            && node.responds(to: NSSelectorFromString("accessibilityFrame"))
        {
            guard let name = node.value(forKey: "accessibilityIdentifier") as? String,
                name.hasPrefix("wss."),
                let frame = (node.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue
            else { continue }
            result[name, default: []].append(window.frame.maxY - frame.midY)
        }
        return result
    }
    private func showsRefusal(_ window: NSWindow) -> Bool {
        places(window)["wss.text.refused"] != nil
    }
    private func demand(_ string: String? = nil) throws -> Int {
        var model = doc.state.workingModel
        var text = try layer()
        if let string { text.text.string = string }
        model.layers[model.layers.count - 1].content = .text(text)
        return try WSSTextDemand(model, device: doc.previewResources.device).bytes
    }
    private func fill(_ name: String, _ family: String, _ string: String) throws {
        try change {
            $0.text.font = .init(postScriptName: name, family: family, style: "Regular")
            $0.text.string = string
            $0.text.size = 250
            $0.relief = .init()
            $0.relief?.profile = .rim
        }
    }

    /// SwiftUI removes the field while the typed text is not an Undo step yet. A change
    /// published at that moment ended the app on macOS 26.
    func testRemovingTheFieldPublishesTheTypedStepOnlyAfterwards() async throws {
        // The preview publishes as well, so it waits until the step is checked. Closing the
        // document cancels its task, which ends the waiting too.
        let (held, release) = AsyncStream.makeStream(of: Void.self)
        defer { release.finish() }
        doc.close()
        await doc.waitForDraftCleanup()
        let preparation = WSSEditorPreviewPreparation()
        doc = WSSEditorDocument(
            project: project,
            preparePreview: { model, basis, handle, assets in
                for await _ in held {}
                try Task.checkCancellation()
                return try await preparation.prepare(
                    model, basis: basis, handle: handle, sessionAssets: assets)
            })
        try doc.addText()
        id = try XCTUnwrap(doc.identity.layers.last).id
        let (window, entry) = try await openInspector()
        defer { window.close() }
        let before = try layer().text.string
        // Nothing waits between the input and the removal: a pause would end the step itself.
        entry.insertText("!", replacementRange: entry.selectedRange())
        XCTAssertNotNil(doc.textDrag)
        var published = 0
        let observer = doc.objectWillChange.sink { published += 1 }
        defer { observer.cancel() }
        WSSTextEntry.dismantleNSView(
            try XCTUnwrap(entry.enclosingScrollView),
            coordinator: try XCTUnwrap(entry.delegate as? WSSTextEntry.Coordinator))
        window.makeFirstResponder(nil)
        XCTAssertEqual(published, 0)
        for _ in 0..<50 where doc.textDrag != nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertNil(doc.textDrag)
        XCTAssertEqual(published, 1)
        XCTAssertEqual(try layer().text.string, before + "!")
        doc.undoManager.undo()
        XCTAssertEqual(try layer().text.string, before)
        doc.undoManager.undo()
        XCTAssertNil(doc.textLayer(id), "the input left more than one Undo step")
        release.finish()
        await doc.waitForPreview()
    }

    /// Every input at the limit is taken over completely without a message or refused
    /// completely with one, whatever was refused before.
    func testEveryInputAtTheBudgetIsTakenOrRefusedCompletely() async throws {
        for (name, family, start) in [
            ("Zapfino", "Zapfino", "abcdefghijklmnopqr"),
            (
                "SnellRoundhand-Bold", "Snell Roundhand",
                "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVW"
            ),
        ] {
            try fill(name, family, start)
            let (window, entry) = try await openInspector()
            var taken = 0
            var refused = 0
            var known = 0
            func input(_ step: String, _ action: () -> Void, wanted: String) async throws {
                let before = entry.string
                let selection = entry.selectedRange()
                let fits = try demand(wanted) <= WSSTextDemand.budget
                action()
                XCTAssertEqual(entry.string, fits ? wanted : before, "\(name) \(step)")
                XCTAssertEqual(try layer().text.string, entry.string, "\(name) \(step)")
                XCTAssertLessThanOrEqual(try demand(), WSSTextDemand.budget)
                if fits { taken += 1 } else { refused += 1 }
                if !fits, before.contains(step) { known += 1 }
                if !fits { XCTAssertEqual(entry.selectedRange(), selection, step) }
                try await settle(window)
                XCTAssertEqual(showsRefusal(window), !fits, "\(name) \(step)")
            }
            func type(_ text: String) async throws {
                for character in text {
                    let string = String(character)
                    try await input(
                        string,
                        { entry.insertText(string, replacementRange: entry.selectedRange()) },
                        wanted: entry.string + string)
                }
            }
            try await type("XYZstuaaa a a b\nabc ffi fi Ad d d")
            XCTAssertGreaterThan(taken, 5, name)
            XCTAssertGreaterThan(refused, 5, name)
            XCTAssertGreaterThan(known, 0, "\(name): letters already used, joined anew")
            for _ in 0..<3 {
                try await input(
                    "delete", { entry.deleteBackward(nil) },
                    wanted: String(entry.string.dropLast()))
            }
            try await type(" d d")
            // Pasted text is taken as a whole or not at all.
            let board = NSPasteboard(name: .init("Wupsy-Text-\(UUID().uuidString)"))
            defer { board.releaseGlobally() }
            for text in [String(start.prefix(4)) + " ", "ÄÖÜ&%123456789", "  \n "] {
                board.clearContents()
                board.setString(text, forType: .string)
                try await input(
                    text, { XCTAssertTrue(entry.readSelection(from: board)) },
                    wanted: entry.string + text)
            }
            await doc.waitForPreview()
            XCTAssertNil(doc.preparationError)
            let texts = doc.previewResources.texts
            XCTAssertLessThanOrEqual(
                WSSStaticResources.textFieldBytes(texts.values), WSSTextDemand.budget)
            XCTAssertFalse(texts.values.contains(where: \.isReduced))
            guard case .text(let drawn) = doc.previewResources.scene.layers.last else {
                return XCTFail()
            }
            XCTAssertEqual(drawn.text.string, entry.string)
            window.close()
        }
    }

    /// macOS changes text by itself after a key. At the limit that second change was refused
    /// with a sound and a message although the typed letter had been taken over.
    func testMacOSDoesNotChangeTypedText() async throws {
        try fill("Zapfino", "Zapfino", "abcdefghijklmnopqr ")
        let (window, entry) = try await openInspector()
        defer { window.close() }
        XCTAssertEqual(entry.enabledTextCheckingTypes, 0)
        XCTAssertEqual(entry.inlinePredictionType, .no)
        XCTAssertFalse(entry.isAutomaticTextCompletionEnabled)
        entry.insertText("a", replacementRange: entry.selectedRange())
        let typed = "abcdefghijklmnopqr a"
        XCTAssertEqual(entry.string, typed)
        XCTAssertGreaterThan(
            try demand("abcdefghijklmnopqr A"), WSSTextDemand.budget, "It would be refused")
        entry.insertText("A", replacementRange: NSRange(location: 19, length: 1))
        XCTAssertEqual(entry.string, typed)
        try await settle(window)
        XCTAssertFalse(showsRefusal(window))
        // Two spaces stay two spaces, as separate change and in place of the second one.
        entry.insertText(" ", replacementRange: entry.selectedRange())
        entry.insertText(". ", replacementRange: NSRange(location: 20, length: 1))
        XCTAssertEqual(entry.string, typed + "  ")
        entry.insertText(". ", replacementRange: NSRange(location: 20, length: 2))
        XCTAssertEqual(entry.string, typed + "  ")
        XCTAssertEqual(try layer().text.string, typed + "  ")
        // Chosen by the user, the same changes work.
        try change { $0.text.string = "wupsy" }
        try await settle(window)
        entry.setSelectedRange(NSRange(location: 0, length: 1))
        entry.insertText("W", replacementRange: entry.selectedRange())
        XCTAssertEqual(try layer().text.string, "Wupsy")
        entry.insertText("á", replacementRange: NSRange(location: 1, length: 1))
        XCTAssertEqual(try layer().text.string, "Wápsy")
    }

    func testRefusedInputInTheMiddleAndUndoKeepTheirPlace() async throws {
        try fill("Zapfino", "Zapfino", "abcdefghijklmnopqr")
        let (window, entry) = try await openInspector()
        defer { window.close() }
        let steps = { [self] in doc.undoManager.undoActionName }
        let action = steps()
        for selection in [NSRange(location: 3, length: 0), NSRange(location: 2, length: 1)] {
            entry.setSelectedRange(selection)
            // Without a pause between the keys.
            for _ in 0..<20 { entry.insertText("XYZ&", replacementRange: entry.selectedRange()) }
            XCTAssertEqual(entry.string, "abcdefghijklmnopqr")
            XCTAssertEqual(entry.selectedRange(), selection)
        }
        window.makeFirstResponder(nil)
        XCTAssertEqual(steps(), action, "Refused input is no Undo step")
        XCTAssertTrue(window.makeFirstResponder(entry))
        entry.setSelectedRange(NSRange(location: 18, length: 0))
        entry.insertText(" ", replacementRange: entry.selectedRange())
        entry.insertText("Z", replacementRange: entry.selectedRange())
        entry.insertText("a", replacementRange: entry.selectedRange())
        XCTAssertEqual(try layer().text.string, "abcdefghijklmnopqr a")
        window.makeFirstResponder(nil)
        doc.undoManager.undo()
        XCTAssertEqual(try layer().text.string, "abcdefghijklmnopqr")
        try await settle(window)
        XCTAssertEqual(entry.string, "abcdefghijklmnopqr")
        doc.undoManager.redo()
        try await settle(window)
        XCTAssertEqual(entry.string, "abcdefghijklmnopqr a")
        XCTAssertEqual(try layer().text.string, entry.string)
        // The message ends when the reason is gone, also through another setting.
        XCTAssertTrue(window.makeFirstResponder(entry))
        entry.insertText("Z&", replacementRange: entry.selectedRange())
        try await settle(window)
        XCTAssertTrue(showsRefusal(window))
        try doc.setText(.size, value: 40, layer: id)
        try await settle(window)
        XCTAssertFalse(showsRefusal(window))
    }

    func testMotionFollowsTheArrangementBeforeColorAndSurface() async throws {
        let (window, _) = try await openInspector()
        defer { window.close() }
        try change {
            $0.motion.hover = .hovering
            $0.motion.rocking = .rocking
            $0.motion.spin = .init()
        }
        let motion = ["hover", "rocking", "spin", "spinAxis", "spinDirection"]
        for arrangement in WSSTextLayer.Arrangement.allCases {
            let before = try layer().motion
            try doc.setTextArrangement(arrangement, id)
            XCTAssertEqual(try layer().motion.hover, before.hover)
            XCTAssertEqual(try layer().motion.spin, before.spin)
            try await settle(window)
            try await settle(window)
            let shown = places(window)
            let choice = try XCTUnwrap(shown["wss.text.arrangement"]?.first)
            let color = try XCTUnwrap(
                shown["wss.text.color"]?.first ?? shown["wss.text.gradient"]?.first)
            for name in motion {
                let found = shown["wss.text." + name] ?? []
                XCTAssertEqual(
                    Set(found.map { $0.rounded() }).count, arrangement == .path ? 0 : 1,
                    "\(arrangement) \(name)")
                for place in found {
                    XCTAssertGreaterThan(place, choice, "\(arrangement) \(name)")
                    XCTAssertLessThan(place, color, "\(arrangement) \(name)")
                }
            }
        }
    }

    private struct Observed<Content: View>: View {
        @ObservedObject var document: WSSEditorDocument
        @ViewBuilder let content: (WSSEditorDocument) -> Content
        var body: some View { content(document) }
    }

    /// Every slider of the inspector, moved the way VoiceOver does it: each step changes the
    /// value a little, and steps back return. Whole numbers used to stay where they were
    /// when one step was less than half of them, such as the rotation.
    func testAccessibilityStepsMoveEverySlider() async throws {
        _ = NSApplication.shared
        enableEnhancedUserInterface()
        func nodes(_ any: Any, _ depth: Int = 0) -> [NSObject] {
            guard depth < 60, let object = any as? NSObject else { return [] }
            let children =
                object.responds(to: #selector(NSAccessibilityProtocol.accessibilityChildren))
                ? object.value(forKey: "accessibilityChildren") as? [Any] ?? [] : []
            return [object] + children.flatMap { nodes($0, depth + 1) }
        }
        var reached = Set<WSSTextParameter>()
        for arrangement in WSSTextLayer.Arrangement.allCases {
            try change {
                $0.choose(arrangement)
                $0.motion.hover = .hovering
                $0.motion.rocking = .rocking
                $0.gradient = .init()
                $0.relief = .init()
            }
            let host = NSHostingView(
                rootView: Observed(document: doc) { [id] doc in
                    WSSTextParameterControls(document: doc, layer: id!, expandsGroups: true)
                        .frame(width: 330, height: 5000, alignment: .top)
                })
            let window = NSWindow(
                contentRect: NSRect(x: 40, y: 40, width: 330, height: 5000), styleMask: .titled,
                backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.animationBehavior = .none
            window.contentView = host
            window.makeKeyAndOrderFront(nil)
            defer { window.close() }
            try await settle(window)
            func slider(_ parameter: WSSTextParameter) -> NSObject? {
                nodes(host).first {
                    $0.responds(to: #selector(NSAccessibilityProtocol.accessibilityIdentifier))
                        && $0.value(forKey: "accessibilityIdentifier") as? String
                            == "wss.text.slider." + parameter.rawValue
                }
            }
            func step(_ parameter: WSSTextParameter, up: Bool) async throws -> Double {
                let name = up ? "accessibilityPerformIncrement" : "accessibilityPerformDecrement"
                _ = try XCTUnwrap(slider(parameter)).perform(NSSelectorFromString(name))
                try await settle(window)
                return parameter.value(in: try layer())
            }
            for parameter in WSSTextParameter.allCases
            where parameter.hasSlider && !reached.contains(parameter) && slider(parameter) != nil {
                reached.insert(parameter)
                let range = parameter.range
                let span = range.upperBound - range.lowerBound
                let start = parameter.rounded(range.lowerBound + span / 2)
                try doc.setText(parameter, value: start, layer: id)
                try await settle(window)
                let first = try await step(parameter, up: true)
                let second = try await step(parameter, up: true)
                XCTAssertGreaterThan(first, start, parameter.rawValue)
                XCTAssertGreaterThan(second, first, parameter.rawValue)
                XCTAssertLessThanOrEqual(second - start, max(2, span / 300), parameter.rawValue)
                let back = try await step(parameter, up: false)
                let again = try await step(parameter, up: false)
                XCTAssertLessThan(back, second, parameter.rawValue)
                XCTAssertLessThan(again, back, parameter.rawValue)
                // Each step is one Undo step.
                doc.undoManager.undo()
                XCTAssertEqual(parameter.value(in: try layer()), back, parameter.rawValue)
                doc.undoManager.redo()
                XCTAssertEqual(parameter.value(in: try layer()), again, parameter.rawValue)
                for (limit, up) in [(range.upperBound, true), (range.lowerBound, false)] {
                    try doc.setText(parameter, value: limit, layer: id)
                    try await settle(window)
                    let same = try await step(parameter, up: up)
                    XCTAssertEqual(same, limit, parameter.rawValue)
                    let inside = try await step(parameter, up: !up)
                    XCTAssertNotEqual(inside, limit, parameter.rawValue)
                }
                if parameter == .rotation {
                    // A typed value between two steps never moves against the direction.
                    for (typed, up, expected) in [(12.1, true, 13.0), (11.9, false, 11.0)] {
                        try doc.setText(parameter, value: typed, layer: id)
                        try await settle(window)
                        let next = try await step(parameter, up: up)
                        XCTAssertEqual(next, expected)
                    }
                }
                try change { parameter.set(parameter.rounded(start), in: &$0) }
            }
        }
        // The edge width belongs to the group for the relief.
        XCTAssertEqual(
            reached, Set(WSSTextParameter.allCases.filter { $0.hasSlider && $0 != .edgeWidth }))
    }

    private func font(_ family: String) throws -> WSSTextLayer.Font {
        try XCTUnwrap(WSSTextFontList.font(in: family, like: WSSTextLayer.standardFont), family)
    }

    /// The font list chooses during a view update: nothing is published at that moment, and
    /// everything that needs the scene before the choice is due applies it first.
    func testALaterFontChoiceIsAppliedOnceAndOnlyToItsLayer() async throws {
        let fonts = try ["Georgia", "Didot", "Courier New"].map(font)
        let before = try layer().text.font
        var published = 0
        let observer = doc.objectWillChange.sink { published += 1 }
        defer { observer.cancel() }
        var finished = 0
        func choose(_ font: WSSTextLayer.Font) {
            doc.chooseTextFontLater(font, layer: id) {
                XCTAssertNil($0)
                finished += 1
            }
        }
        func nextTurn() async {
            await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        }

        // Several choices in one turn: the last one counts.
        fonts.forEach(choose)
        XCTAssertEqual(published, 0)
        XCTAssertEqual(try layer().text.font, before)
        XCTAssertTrue(doc.undoManager.canUndo)
        await nextTurn()
        XCTAssertGreaterThan(published, 0)
        XCTAssertEqual(finished, 1)
        XCTAssertEqual(try layer().text.font, fonts[2])
        // Another one in the same opened list, closed at once: one Undo step for all.
        choose(fonts[0])
        doc.endTextChangeLater(id, key: WSSEditorDocument.textFontKey)
        await nextTurn()
        XCTAssertNil(doc.textDrag)
        XCTAssertEqual(try layer().text.font, fonts[0])
        doc.undoManager.undo()
        XCTAssertEqual(try layer().text.font, before)
        doc.undoManager.redo()
        XCTAssertEqual(try layer().text.font, fonts[0])
        doc.undoManager.undo()

        // The first choice of a list that closes in the same turn is a complete step too.
        choose(fonts[1])
        doc.endTextChangeLater(id, key: WSSEditorDocument.textFontKey)
        await nextTurn()
        XCTAssertNil(doc.textDrag)
        XCTAssertEqual(try layer().text.font, fonts[1])

        // Undo before the choice is due takes back the choice.
        choose(fonts[2])
        doc.undoManager.undo()
        XCTAssertEqual(try layer().text.font, fonts[1])
        await nextTurn()
        XCTAssertEqual(try layer().text.font, fonts[1])

        // Another layer is selected before the choice is due.
        let first = try XCTUnwrap(id)
        try doc.addText()
        let second = try XCTUnwrap(doc.identity.layers.last).id
        doc.select(.layer(first))
        choose(fonts[0])
        doc.select(.layer(second))
        await nextTurn()
        XCTAssertEqual(doc.selection, .layer(second))
        XCTAssertEqual(try layer().text.font, fonts[0])
        XCTAssertEqual(doc.textLayer(second)?.text.font, WSSTextLayer.standardFont)
        XCTAssertNil(doc.textDrag)

        // Its layer is deleted: the other one keeps its font.
        doc.select(.layer(first))
        choose(fonts[2])
        try doc.deleteLayer(first)
        await nextTurn()
        XCTAssertNil(doc.textLayer(first))
        XCTAssertEqual(doc.textLayer(second)?.text.font, WSSTextLayer.standardFont)
        id = second

        // Closing the editor drops what is not due yet.
        let model = doc.state.workingModel
        choose(fonts[2])
        doc.close()
        published = 0
        await nextTurn()
        XCTAssertEqual(published, 0)
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertNil(doc.textFontChoice)
    }

    func testARefusedLaterFontChoiceReportsItsErrorAndKeepsTheFont() async throws {
        try change { $0.text.string = Self.alphabet }
        let before = try layer()
        var failure: Error?
        doc.chooseTextFontLater(Self.zapfino, layer: id) { failure = $0 }
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        XCTAssertNotNil(failure)
        XCTAssertEqual(try layer(), before)
        doc.endTextChange()
        XCTAssertNil(doc.textDrag)
    }

    func testFontListFindsFamiliesAndKeepsTheStyle() throws {
        let families = WSSTextFontList.families
        XCTAssertGreaterThan(families.count, 50)
        XCTAssertEqual(Set(families.map(\.name)).count, families.count)
        XCTAssertFalse(families.contains { $0.name.hasPrefix(".") })
        XCTAssertFalse(families.contains { $0.name == "Apple Color Emoji" })
        XCTAssertTrue(
            WSSTextFontList.search(families, for: "helv neue").contains {
                $0.name == "Helvetica Neue"
            })
        XCTAssertTrue(WSSTextFontList.search(families, for: "gibt es nicht").isEmpty)
        let bold = WSSTextLayer.standardFont
        XCTAssertEqual(
            WSSTextFontList.font(in: "Georgia", like: bold)?.postScriptName, "Georgia-Bold")
        for family in families {
            let font = try XCTUnwrap(WSSTextFontList.font(in: family.name, like: bold), family.name)
            XCTAssertNoThrow(try font.validate(), family.name)
            XCTAssertNil(WSSTextFont.resolve(font).substitute, font.postScriptName)
        }
    }

    func testEveryTextOfTheInspectorExistsInBothLanguages() {
        var keys = [
            "string", "stringHelp", "empty", "pathOneLine", "font", "fontHelp", "fontSearch",
            "fontNone", "style", "substitute", "borrowed", "undrawn", "reduced", "alignment",
            "ligatures", "arrangement", "count.copies", "count.characters", "letters", "hover",
            "rocking", "spin", "colorSection", "color", "gradient", "gradientHelp",
            "gradientStart", "gradientEnd", "gradientSwap", "gradientKind", "area.surface",
            "area.pattern", "area.gradient", "area.character", "area.text", "areaHelp",
            "edgeAutomatic", "edgeAutomaticHelp", "resetHelp", "blockCanvasHelp", "regionHelp",
            "gestureUnchanged", "defaultText", "title",
        ]
        keys += WSSTextLayer.Arrangement.allCases.flatMap {
            ["arrangement." + $0.rawValue, "arrangement." + $0.rawValue + ".hint"]
        }
        keys += WSSTextLayer.Alignment.allCases.map { "alignment." + $0.rawValue }
        keys += WSSTextLayer.Motion.Letters.allCases.map { "letters." + $0.rawValue }
        keys += WSSColorGradient.Kind.allCases.map { "gradientKind." + $0.rawValue }
        keys += WSSTextParameter.allCases.flatMap { [$0.rawValue, $0.rawValue + "Help"] }
        keys += WSSMaterialSubject.letterReliefKeys.map { "relief." + $0 }
        keys += WSSMaterialSubject.letterSurfaceKeys.map { "surface." + $0 }
        for key in keys {
            for language in ["de", "en"] {
                let full = "editor.text." + key
                let text = Localization.string(key: full, language: language)
                XCTAssertNotEqual(text, full)
                XCTAssertFalse(text.isEmpty, full)
            }
        }
        // No text about letters speaks of notes.
        for key in WSSMaterialSubject.letterReliefKeys {
            XCTAssertFalse(WSSMaterialSubject.letters.relief(key).contains("Note"), key)
        }
    }
}
