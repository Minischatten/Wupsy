import XCTest

@testable import Wupsy

/// The notice of a refused movement frame gesture: the same notice as for a refused
/// anchor or grip, given when the frame is released at a refused draft. Through the
/// productive entry points the canvas calls; synthetic scenes only.
@MainActor final class WSSFrameGestureNoticeTests: XCTestCase {
    typealias Document = WSSSceneDocumentV1
    typealias Layer = WSSSceneDocumentV1.Layer
    typealias Transform = WSSSceneDocumentV1.Transform
    typealias Format = WSSPathLinkFormatTests

    let tools = WSSPathGroupToolTests()
    var scenes: WSSPathGroupChangeTests { tools.scenes }

    func text(_ key: String, _ language: String) -> String {
        Localization.string(key: key, language: language)
    }

    func frame(_ editor: WSSEditorDocument, _ index: Int) throws -> Transform {
        switch editor.state.workingModel.layers[index].content {
        case .musicNotes(let notes): return notes.canvasTransform
        case .particles(let particles): return try XCTUnwrap(particles.canvasTransform)
        case .slime(let slime): return slime.editingTransform
        default: throw XCTSkip("no frame")
        }
    }

    /// A frame gesture through the given scale steps, released at the last one.
    @discardableResult
    func gesture(
        _ editor: WSSEditorDocument, _ id: WSSLayerID, _ index: Int,
        kind: WSSCanvasGesture.Kind = .scale(2, independent: false), scales: [Float],
        cancel: Bool = false
    ) throws -> [Bool] {
        let base = try frame(editor, index)
        XCTAssertTrue(editor.beginCanvasTransform(id, kind: kind))
        var accepted: [Bool] = []
        for scale in scales {
            var draft = base
            draft.scale = [scale, scale]
            accepted.append((try? editor.updateCanvasTransform(draft)) != nil)
        }
        editor.endCanvasTransform(cancel: cancel)
        return accepted
    }

    /// Music Notes and Particles linked with a Slime whose fixed interval fits the
    /// path exactly: a larger frame is refused by the Slime, a smaller one passes.
    func tightGroup() throws -> [Layer] {
        let id = UUID()
        var (slime, _) = try scenes.tightSlime(width: Format.region.width)
        slime.name = "Schleim knapp"
        let region = try XCTUnwrap(slime.content.linkableGeometry?.region)
        var notes = Format.notes(region: region)
        notes.name = "Noten"
        var particles = Format.particles(region: region)
        particles.name = "Partikel"
        return [scenes.linked(notes, id), scenes.linked(particles, id), scenes.linked(slime, id)]
    }

    // MARK: Linked paths

    func testPartlyAdoptedLinkedGestureNamesTheSlimeAndKeepsOneUndoStep() async throws {
        try await tools.edit(try tightGroup()) { editor, ids in
            XCTAssertTrue(editor.activateTransformMode(ids[0]))
            let original = editor.state.workingModel
            XCTAssertEqual(
                try gesture(editor, ids[0], 0, scales: [0.9, 0.8, 2]), [true, true, false])
            tools.assertShared(editor, [0, 1, 2])
            XCTAssertNotEqual(editor.state.workingModel, original)
            let notice = try XCTUnwrap(editor.visiblePathGestureNotice)
            XCTAssertEqual(notice.layer, ids[0])
            for language in ["de", "en"] {
                let message = editor.pathGestureNoticeMessage(
                    for: try XCTUnwrap(refusalOfLastDraft(editor, ids[0], 0, scale: 2)),
                    layer: ids[0], adopted: true, language: language, context: .frame)
                XCTAssertTrue(message.hasPrefix(text("editor.path.gesture.refused", language)))
                XCTAssertTrue(message.contains(text("editor.path.gesture.partial", language)))
                XCTAssertFalse(message.contains(text("editor.path.gesture.unchanged", language)))
                XCTAssertTrue(
                    message.contains(
                        String(
                            format: text("editor.path.gesture.member", language),
                            "Schleim knapp")))
                XCTAssertTrue(message.contains(text("editor.path.group.shared", language)))
            }
            XCTAssertTrue(
                notice.message.contains("Schleim knapp"), "the shown notice names the Slime")
            // One Undo step for the adopted part, back to the start for all three.
            XCTAssertEqual(tools.undoSteps(editor), 1)
            let changed = editor.state.workingModel
            editor.undoManager.undo()
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertNil(editor.visiblePathGestureNotice, "the frame it explained is gone")
            XCTAssertNil(editor.pathGestureNotice)
            editor.undoManager.redo()
            XCTAssertEqual(editor.state.workingModel, changed)
        }
    }

    /// The error a second gesture to `scale` gets, without changing anything.
    func refusalOfLastDraft(
        _ editor: WSSEditorDocument, _ id: WSSLayerID, _ index: Int, scale: Float
    ) throws -> Error? {
        let before = editor.state.workingModel
        let notice = editor.pathGestureNotice
        let base = try frame(editor, index)
        XCTAssertTrue(editor.beginCanvasTransform(id, kind: .scale(2, independent: false)))
        var draft = base
        draft.scale = [scale, scale]
        var refusal: Error?
        do { try editor.updateCanvasTransform(draft) } catch { refusal = error }
        editor.endCanvasTransform(cancel: true)
        XCTAssertEqual(editor.state.workingModel, before)
        editor.pathGestureNotice = notice
        return refusal
    }

    func testWhollyRefusedLinkedGestureChangesNothingAndHasNoUndo() async throws {
        try await tools.edit(try tightGroup(), select: 1) { editor, ids in
            XCTAssertTrue(editor.activateTransformMode(ids[1]))
            let original = editor.state.workingModel
            XCTAssertEqual(try gesture(editor, ids[1], 1, scales: [1.5, 2]), [false, false])
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertFalse(editor.undoManager.canUndo)
            let notice = try XCTUnwrap(editor.visiblePathGestureNotice)
            XCTAssertEqual(notice.layer, ids[1])
            let lines = notice.message.components(separatedBy: "\n")
            XCTAssertEqual(
                lines.first,
                Localization.string(key: "editor.path.gesture.refused") + " "
                    + Localization.string(key: "editor.path.gesture.unchanged"))
            XCTAssertFalse(notice.message.contains("⌘Z"))
            XCTAssertTrue(notice.message.contains("Schleim knapp"))
        }
    }

    func testSharedSceneBudgetIsExplainedAsSharedCause() async throws {
        // Five linked flows at six segments each; the larger frame needs a seventh.
        func capacity(_ width: Float, _ factor: Float) throws -> Int? {
            let (layer, _) = try scenes.tightSlime(width: width * factor, interval: 2)
            guard case .slime(let slime) = layer.content else { return nil }
            return try? slime.flowCapacity()
        }
        var found: (Float, Float)?
        search: for width in stride(from: Float(100), through: 3000, by: 10)
        where try capacity(width, 1) == 6 {
            for factor in stride(from: Float(1.05), through: 2, by: 0.05)
            where try capacity(width, factor) == 7 {
                found = (width, factor)
                break search
            }
        }
        let (width, factor) = try XCTUnwrap(found)
        let id = UUID()
        let layers = try (0..<5).map { _ in
            scenes.linked(try scenes.tightSlime(width: width, interval: 2).0, id)
        }
        try await tools.edit(layers, select: 2) { editor, ids in
            XCTAssertTrue(editor.activateTransformMode(ids[2]))
            let original = editor.state.workingModel
            let base = try frame(editor, 2)
            XCTAssertTrue(editor.beginCanvasTransform(ids[2], kind: .scaleEdge(1)))
            var draft = base
            draft.scale = [factor, 1]
            var refusal: Error?
            do { try editor.updateCanvasTransform(draft) } catch { refusal = error }
            editor.endCanvasTransform()
            XCTAssertEqual((refusal as? WSSPathGroupRefusal)?.rejection.cause, .scene)
            XCTAssertEqual(editor.state.workingModel, original)
            let notice = try XCTUnwrap(editor.visiblePathGestureNotice)
            XCTAssertTrue(
                notice.message.contains(Localization.string(key: "editor.path.gesture.scene")))
            XCTAssertFalse(
                notice.message.contains(
                    Localization.string(key: "editor.path.gesture.member")
                        .components(separatedBy: "%@")[0]))
        }
    }

    // MARK: Unlinked paths

    func testUnlinkedFrameRefusalsGiveTheFrameReasonWithDetailsLast() async throws {
        var notes = Format.notes()
        notes.name = "Noten allein"
        try await tools.edit([notes, Format.particles()]) { editor, ids in
            XCTAssertTrue(editor.activateTransformMode(ids[0]))
            let original = editor.state.workingModel
            // Valid steps, then a frame beyond 8192 px.
            XCTAssertEqual(try gesture(editor, ids[0], 0, scales: [1.2, 40]), [true, false])
            XCTAssertEqual(editor.state.workingModel.layers[1], original.layers[1])
            let notice = try XCTUnwrap(editor.visiblePathGestureNotice)
            for language in ["de", "en"] {
                let message = editor.pathGestureNoticeMessage(
                    for: WSSSceneError.invalid("musicNotes region"), layer: ids[0],
                    adopted: true, language: language, context: .frame)
                XCTAssertTrue(message.contains(text("editor.path.reject.region.frame", language)))
                XCTAssertTrue(message.contains(text("editor.path.gesture.partial", language)))
                XCTAssertFalse(message.contains(text("editor.path.group.shared", language)))
                XCTAssertTrue(message.hasSuffix("musicNotes region"), "details last")
            }
            XCTAssertTrue(
                notice.message.contains(
                    Localization.string(key: "editor.path.reject.region.frame")),
                notice.message)
            XCTAssertEqual(tools.undoSteps(editor), 1)
        }
    }

    func testFrameDraggedPastItsOppositeSideIsExplained() async throws {
        try await tools.edit([Format.notes()]) { editor, ids in
            XCTAssertTrue(editor.activateTransformMode(ids[0]))
            let original = editor.state.workingModel
            XCTAssertTrue(editor.beginCanvasTransform(ids[0], kind: .scale(2, independent: true)))
            // The canvas reports the draft the gesture refuses before the document.
            editor.refuseCanvasTransform(WSSCanvasGesture.crossingZero)
            editor.endCanvasTransform()
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertFalse(editor.undoManager.canUndo)
            let notice = try XCTUnwrap(editor.visiblePathGestureNotice)
            for language in ["de", "en"] {
                let message = editor.pathGestureNoticeMessage(
                    for: WSSCanvasGesture.crossingZero, layer: ids[0], adopted: false,
                    language: language, context: .frame)
                XCTAssertEqual(
                    message,
                    text("editor.path.gesture.refused", language) + " "
                        + text("editor.path.gesture.unchanged", language) + "\n"
                        + text("editor.path.frame.flip", language))
            }
            XCTAssertTrue(
                notice.message.contains(Localization.string(key: "editor.path.frame.flip")))
        }
    }

    // MARK: Lifetime

    func testNoNoticeForValidReleaseEscapeOrAFreeSymbol() async throws {
        var free = WSSMusicNotesLayer(region: Format.region, path: Format.open)
        free.placement = .freeSingle
        free.freePosition = [100, 90]
        try await tools.edit(try tightGroup() + [Layer(content: .musicNotes(free))]) {
            editor, ids in
            XCTAssertTrue(editor.activateTransformMode(ids[0]))
            // Refused on the way, released at a valid frame.
            XCTAssertEqual(try gesture(editor, ids[0], 0, scales: [2, 0.9]), [false, true])
            XCTAssertNil(editor.pathGestureNotice)
            // Escape after a refused draft: start restored, no notice, no new step.
            let before = editor.state.workingModel
            let steps = tools.undoSteps(editor)
            try gesture(editor, ids[0], 0, scales: [0.8, 2], cancel: true)
            XCTAssertEqual(editor.state.workingModel, before)
            XCTAssertNil(editor.pathGestureNotice)
            XCTAssertEqual(tools.undoSteps(editor), steps)
            // A free symbol moves alone and has no frame to explain.
            editor.select(.layer(ids[3]))
            XCTAssertTrue(editor.activateTransformMode(ids[3]))
            let symbol = try frame(editor, 3)
            XCTAssertTrue(editor.beginCanvasTransform(ids[3], kind: .move))
            var away = symbol
            away.center = [5_000_000, 0]
            XCTAssertThrowsError(try editor.updateCanvasTransform(away))
            editor.endCanvasTransform()
            XCTAssertNil(editor.pathGestureNotice)
        }
    }

    func testNoticeStaysWithItsFrameAndGoesWithTheNextChange() async throws {
        try await tools.edit(try tightGroup()) { editor, ids in
            XCTAssertTrue(editor.activateTransformMode(ids[0]))
            try gesture(editor, ids[0], 0, scales: [2])
            XCTAssertNotNil(editor.visiblePathGestureNotice)
            // Hidden while the next frame gesture runs; back if it changed nothing.
            let base = try frame(editor, 0)
            XCTAssertTrue(editor.beginCanvasTransform(ids[0], kind: .move))
            XCTAssertNil(editor.visiblePathGestureNotice)
            editor.endCanvasTransform()
            XCTAssertNotNil(editor.visiblePathGestureNotice)
            // A valid change ends it.
            XCTAssertTrue(editor.beginCanvasTransform(ids[0], kind: .move))
            var moved = base
            moved.center[0] += 20
            try editor.updateCanvasTransform(moved)
            editor.endCanvasTransform()
            XCTAssertNil(editor.visiblePathGestureNotice)
            XCTAssertNil(editor.pathGestureNotice)
            // Leaving the frame ends it too.
            try gesture(editor, ids[0], 0, scales: [2])
            XCTAssertNotNil(editor.visiblePathGestureNotice)
            editor.leaveTransformMode()
            XCTAssertNil(editor.visiblePathGestureNotice)
            XCTAssertNil(editor.pathGestureNotice)
            // A numeric change of the same path is no frame gesture and gives none.
            XCTAssertTrue(editor.activateTransformMode(ids[0]))
            XCTAssertThrowsError(try editor.transformPath(.scale(x: 2, y: 2), layer: ids[0]))
            XCTAssertNil(editor.pathGestureNotice)
        }
    }
}
