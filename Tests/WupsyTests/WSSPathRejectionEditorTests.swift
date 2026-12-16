import AppKit
import XCTest
import simd

@testable import Wupsy

/// A refused path change in the editor: the reason, an unchanged document and an
/// editor that stays usable. Surface flow layer of the Slime fixture, with a large
/// movement rectangle.
@MainActor final class WSSPathRejectionEditorTests: XCTestCase {
    private typealias Tests = WSSPathSamplingStagesTests
    private var fixtures: WSSEditorLivePreviewTests!
    private var doc: WSSEditorDocument!
    private var controller: WSSEditorWindowController!
    private let size = SIMD2(8000.0, 4000.0)

    override func setUp() async throws {
        fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
        let loaded = try await fixtures.project("WSS-Slime-Surface-Flow-Depth-v1")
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
        controller = WSSEditorWindowController(document: doc, onClose: {})
        controller.showWindow(nil)
        try await Task.sleep(for: .milliseconds(50))
    }

    override func tearDown() async throws {
        doc?.close()
        controller?.close()
        await doc?.waitForDraftCleanup()
        try await fixtures?.tearDown()
    }

    /// The selected Slime layer with a path in the large rectangle.
    private func layer(_ path: WSSMusicNotesPath, frame: SIMD2<Double>? = nil) throws
        -> WSSLayerID
    {
        let frame = frame ?? size
        let id = try XCTUnwrap(doc.selection?.layer)
        var model = doc.state.workingModel
        let index = try XCTUnwrap(doc.identity.layers.firstIndex { $0.id == id })
        guard case .slime(var slime) = model.layers[index].content else {
            throw XCTSkip("not a Slime layer")
        }
        slime.flowRegion = .init(x: 0, y: 0, width: Float(frame.x), height: Float(frame.y))
        slime.path = path
        model.layers[index].content = .slime(slime)
        try doc.mutate(model, name: "Setup")
        doc.undoManager.removeAllActions()
        return id
    }

    private func scene(_ unit: SIMD2<Double>) -> SIMD2<Double> { unit * size }

    private var tooSharp: WSSMusicNotesPath {
        Tests.zigzag(anchors: 16, interior: 17, length: 60000, in: size, seed: 1)
    }

    private func rejection(
        _ reason: WSSPathRejection.Reason, _ context: WSSPathRejection.Context
    ) -> String {
        WSSPathRejection(reason: reason, context: context, detail: "").localized()
    }

    func testPenShowsThePathReasonAndKeepsEverythingElse() throws {
        let id = try layer(Tests.corners([[0.1, 0.5], [0.9, 0.5]]))
        let before = doc.state.workingModel
        doc.beginPathDrawing(id, extending: false)
        for point in tooSharp.anchors { _ = doc.pathDrawing?.add(scene(point.position)) }
        XCTAssertFalse(doc.finishPathDrawing())
        XCTAssertEqual(doc.pathDrawing?.hint, .invalid)
        let failure = try XCTUnwrap(doc.pathDrawing?.failure)
        XCTAssertTrue(failure.contains(rejection(.sampling, .drawing)), failure)
        XCTAssertFalse(failure.contains("Szenendatei") || failure.contains("scene file"))
        XCTAssertFalse(
            failure.contains("musicNotes"), "The detail names the layer, not Music Notes")
        XCTAssertTrue(failure.contains("slime path sampling budget"), failure)
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.pathLayer(id)?.path?.anchors.count == 16)
        // The last point back, a path that fits: applied as one Undo step.
        doc.pathDrawing = nil
        doc.beginPathDrawing(id, extending: false)
        for point in Tests.corners(Tests.screenshot).anchors {
            _ = doc.pathDrawing?.add(scene(point.position))
        }
        XCTAssertTrue(doc.finishPathDrawing(), doc.pathDrawing?.failure ?? "")
        XCTAssertEqual(doc.pathLayer(id)?.path?.anchors.count, 7)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, before)
    }

    func testRejectedPenAndEscapeLeaveTheEditorUsable() throws {
        let id = try layer(Tests.corners([[0.1, 0.5], [0.9, 0.5]]))
        doc.beginPathDrawing(id, extending: false)
        for point in tooSharp.anchors { _ = doc.pathDrawing?.add(scene(point.position)) }
        XCTAssertFalse(doc.finishPathDrawing())
        XCTAssertTrue(doc.cancelPathDrawing())
        XCTAssertNil(doc.pathDrawing)
        XCTAssertEqual(doc.transformModeLayer, id)
        // Path editing starts, an anchor moves.
        doc.beginMusicNotesPathEditing(id)
        XCTAssertEqual(doc.musicNotesPathEditLayer, id)
        XCTAssertTrue(doc.beginMusicNotesPathGesture(.anchor(1)))
        doc.dragMusicNotesPath(by: SIMD2(0, 0.1))
        doc.finishMusicNotesPathGesture()
        XCTAssertNotEqual(doc.pathLayer(id)?.path?.anchors[1].position.y, 0.5)
        XCTAssertTrue(doc.undoManager.canUndo)
    }

    func testRejectedExtensionKeepsThePathAndIsExplained() throws {
        let base = Tests.zigzag(anchors: 4, interior: 60, length: 4000, in: size, seed: 4)
        let id = try layer(base)
        let before = doc.state.workingModel
        doc.beginPathDrawing(id, extending: true)
        doc.choosePathDrawingEnd(atStart: false)
        let rest = tooSharp.anchors.map { scene($0.position) }
        for point in rest.prefix(12) { _ = doc.pathDrawing?.add(point) }
        XCTAssertFalse(doc.finishPathDrawing())
        let failure = try XCTUnwrap(doc.pathDrawing?.failure)
        XCTAssertTrue(failure.contains(rejection(.sampling, .drawing)), failure)
        XCTAssertEqual(doc.state.workingModel, before)
        doc.cancelPathDrawing()
        XCTAssertEqual(doc.pathLayer(id)?.path, base)
    }

    func testRejectedTransformNamesTheReasonAndChangesNothing() throws {
        // Accepted at 1x, too sharp and too long at three times the size.
        let frame = SIMD2(2600.0, 1400.0)
        let base = Tests.zigzag(anchors: 12, interior: 17, length: 9000, in: frame, seed: 2)
        XCTAssertNoThrow(try base.prepare(in: Tests.region(frame.x, frame.y)))
        let id = try layer(base, frame: frame)
        let before = doc.state.workingModel
        XCTAssertThrowsError(try doc.transformPath(.scale(x: 3, y: 3), layer: id)) {
            let error = $0 as? WSSPathRejection
            XCTAssertEqual(error?.reason, .sampling)
            XCTAssertEqual(error?.context, .change)
            let text = EditorErrorPresentation.message($0)
            XCTAssertTrue(text.contains(rejection(.sampling, .change)), text)
            XCTAssertFalse(text.contains("musicNotes"))
        }
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)
        // A smaller change is accepted and one Undo step.
        try doc.transformPath(.mirrorHorizontally, layer: id)
        XCTAssertTrue(doc.undoManager.canUndo)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, before)
    }

    func testAnotherEditThatTheTableRefusesIsExplainedAsPathChange() throws {
        let id = try layer(Tests.corners([[0.1, 0.5], [0.9, 0.5]]))
        let before = doc.state.workingModel
        let sharp = tooSharp
        XCTAssertThrowsError(
            try doc.changeMusicNotesPath(id, name: "Test") { $0 = sharp }
        ) {
            XCTAssertEqual(($0 as? WSSPathRejection)?.reason, .sampling)
            XCTAssertEqual(($0 as? WSSPathRejection)?.context, .change)
        }
        XCTAssertEqual(doc.state.workingModel, before)
    }

    func testDraggingIntoARefusedShapeKeepsTheLastValidOneAndEditingContinues() async throws {
        let start = Tests.zigzag(anchors: 7, interior: 17, length: 3000, in: size, seed: 2)
        let base = try layer(start)
        doc.beginMusicNotesPathEditing(base)
        let valid = try XCTUnwrap(doc.pathLayer(base)?.path)
        XCTAssertTrue(doc.beginMusicNotesPathGesture(.anchor(3)))
        // The unit step is far enough to reach a refused shape or a valid one: either
        // way, afterwards the document holds a valid path and the next gesture works.
        doc.dragMusicNotesPath(by: SIMD2(0.9, 0.9))
        try await Task.sleep(for: .milliseconds(150))
        doc.finishMusicNotesPathGesture()
        let afterwards = try XCTUnwrap(doc.pathLayer(base)?.path)
        XCTAssertNoThrow(try afterwards.prepare(in: Tests.region(size.x, size.y)))
        XCTAssertNil(doc.musicNotesPathGesture)
        XCTAssertTrue(doc.beginMusicNotesPathGesture(.anchor(5)))
        doc.finishMusicNotesPathGesture(cancel: true)
        XCTAssertEqual(doc.pathLayer(base)?.path, afterwards)
        _ = valid
    }

    func testAcceptedLongPathSurvivesSaveAndReload() async throws {
        let path = Tests.corners(Tests.screenshot)
        let id = try layer(path)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, doc.state.workingModel)
        XCTAssertEqual(doc.pathLayer(id)?.path, path)
        XCTAssertEqual(
            try path.prepare(in: Tests.region(size.x, size.y)).samples.count > 513, true)
    }
}
