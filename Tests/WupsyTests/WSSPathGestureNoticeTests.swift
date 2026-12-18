import AppKit
import XCTest
import simd

@testable import Wupsy

/// A refused anchor or grip gesture explains itself, for every effect with a path.
@MainActor final class WSSPathGestureNoticeTests: XCTestCase {
    private typealias Tests = WSSPathSamplingStagesTests
    private typealias Path = WSSMusicNotesPath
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

    /// 16 sharp corners over 12,000 px: valid, with the finest table.
    private var zigzag: Path {
        Tests.zigzag(anchors: 16, interior: 17, length: 12000, in: size, seed: 0)
    }
    private var region: WSSSceneDocumentV1.Region { Tests.region(size.x, size.y) }
    /// Dragging this grip of the zigzag breaks the sampling accuracy.
    private let refusedGrip = Path.Handle.incoming(12)
    private let refusedDelta = SIMD2(0.0, 0.02)

    enum Effect: CaseIterable { case slime, musicNotes, particles }

    /// A layer of the effect with the zigzag, selected and in path editing.
    private func prepare(_ effect: Effect) throws -> WSSLayerID {
        let path = zigzag
        let id: WSSLayerID
        switch effect {
        case .slime:
            id = try XCTUnwrap(doc.selection?.layer ?? doc.identity.layers[6].id)
            doc.select(.layer(id))
            try doc.changeSlime(id, name: "Setup") {
                $0.flowRegion = region
                $0.path = path
                $0.configuration.dropInterval = 30
            }
        case .musicNotes:
            try doc.addMusicNotes()
            id = try XCTUnwrap(doc.selection?.layer)
            try doc.setMusicNotesPathEnabled(true, layer: id)
            try doc.changeMusicNotesPlacement(id, name: "Setup") {
                $0.region = region
                $0.path = path
            }
        case .particles:
            try doc.addParticles()
            id = try XCTUnwrap(doc.selection?.layer)
            try doc.changeParticles(id, name: "Setup") {
                $0.source = .bezier(region: region, path: path)
            }
        }
        doc.undoManager.removeAllActions()
        doc.beginMusicNotesPathEditing(id)
        XCTAssertEqual(doc.musicNotesPathEditLayer, id)
        return id
    }

    private func current(_ id: WSSLayerID) -> Path? { doc.pathLayer(id)?.path }

    private func gesture(
        _ handle: Path.Handle, _ delta: SIMD2<Double>, cancel: Bool = false, settle: Bool = false
    ) async throws {
        XCTAssertTrue(doc.beginMusicNotesPathGesture(handle))
        doc.dragMusicNotesPath(by: delta)
        if settle { try await Task.sleep(for: .milliseconds(200)) }
        doc.finishMusicNotesPathGesture(cancel: cancel)
    }

    private func text(_ reason: WSSPathRejection.Reason) -> String {
        WSSPathRejection(reason: reason, context: .gesture, detail: "").localized()
    }

    // MARK: Refused grips and anchors

    func testRefusedGripShowsTheSamplingReasonForEveryEffect() async throws {
        for effect in Effect.allCases {
            let id = try prepare(effect)
            let before = doc.state.workingModel
            let start = try XCTUnwrap(current(id))
            try await gesture(refusedGrip, refusedDelta)
            let notice = try XCTUnwrap(doc.visiblePathGestureNotice, "\(effect)")
            XCTAssertEqual(notice.layer, id)
            XCTAssertTrue(notice.message.contains(text(.sampling)), notice.message)
            XCTAssertEqual(current(id), start, "\(effect)")
            XCTAssertEqual(doc.state.workingModel, before)
            XCTAssertFalse(doc.undoManager.canUndo)
            let words = ["Szenendatei", "scene file", "beschädigt", "damaged"]
            for word in words { XCTAssertFalse(notice.message.contains(word), word) }
            if effect != .musicNotes {
                XCTAssertFalse(notice.message.contains("musicNotes"), "\(effect)")
            }
            doc.leaveMusicNotesPathEditing(restoreTransform: false)
        }
    }

    func testRefusedAnchorShowsTheNeighborReason() async throws {
        let id = try prepare(.slime)
        let path = try XCTUnwrap(current(id))
        let onto = path.anchors[4].position - path.anchors[5].position
        try await gesture(.anchor(5), onto)
        let notice = try XCTUnwrap(doc.visiblePathGestureNotice)
        XCTAssertTrue(notice.message.contains(text(.tooClose)), notice.message)
        XCTAssertEqual(current(id), path)
        XCTAssertFalse(doc.undoManager.canUndo)
    }

    func testEarlierValidStepsOfTheGestureStayAndAreNotClaimedUndone() async throws {
        let id = try prepare(.particles)
        let start = try XCTUnwrap(current(id))
        let before = doc.state.workingModel
        XCTAssertTrue(doc.beginMusicNotesPathGesture(.anchor(9)))
        doc.dragMusicNotesPath(by: SIMD2(0.0, 0.0004))
        try await Task.sleep(for: .milliseconds(250))
        let installed = try XCTUnwrap(current(id))
        XCTAssertNotEqual(installed, start, "A valid intermediate step was taken over")
        let path = try XCTUnwrap(current(id))
        doc.dragMusicNotesPath(by: path.anchors[8].position - start.anchors[9].position)
        doc.finishMusicNotesPathGesture()
        XCTAssertEqual(current(id), installed, "The last valid shape is kept")
        let message = try XCTUnwrap(doc.visiblePathGestureNotice).message
        XCTAssertTrue(message.contains(text(.tooClose)))
        for claim in ["unverändert", "unchanged", "Szene ist"] {
            XCTAssertFalse(message.contains(claim), claim)
        }
        // One Undo step for what was taken over; Undo and Redo behave as before.
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, before)
        doc.undoManager.redo()
        XCTAssertEqual(current(id), installed)
    }

    // MARK: Lifetime of the notice

    func testNoticeStaysUntilASuccessfulChangeAndEditingContinues() async throws {
        let id = try prepare(.musicNotes)
        let start = try XCTUnwrap(current(id))
        try await gesture(refusedGrip, refusedDelta)
        XCTAssertNotNil(doc.visiblePathGestureNotice)
        // Another refused gesture replaces it without stacking.
        try await gesture(refusedGrip, refusedDelta)
        XCTAssertNotNil(doc.visiblePathGestureNotice)
        // A successful gesture removes it and is one Undo step.
        try await gesture(.anchor(3), SIMD2(0.0, 0.0004), settle: true)
        XCTAssertNil(doc.visiblePathGestureNotice)
        XCTAssertNotEqual(current(id), start)
        XCTAssertTrue(doc.undoManager.canUndo)
        doc.undoManager.undo()
        XCTAssertEqual(current(id), start)
        XCTAssertNil(doc.visiblePathGestureNotice)
    }

    func testEscapeIsAnIntentionalCancelWithoutAMessage() async throws {
        let id = try prepare(.slime)
        let before = doc.state.workingModel
        try await gesture(refusedGrip, refusedDelta, cancel: true)
        XCTAssertNil(doc.pathGestureNotice)
        XCTAssertEqual(doc.state.workingModel, before)
        _ = id
    }

    func testStaleNoticesGoWithTheLayerTheModeAndTheShape() async throws {
        let id = try prepare(.slime)
        try await gesture(refusedGrip, refusedDelta)
        XCTAssertNotNil(doc.visiblePathGestureNotice)
        // Another change of the path.
        try doc.transformPath(.mirrorHorizontally, layer: id)
        XCTAssertNil(doc.visiblePathGestureNotice)
        doc.undoManager.undo()
        // Leaving the mode.
        try await gesture(refusedGrip, refusedDelta)
        XCTAssertNotNil(doc.visiblePathGestureNotice)
        doc.leaveMusicNotesPathEditing(restoreTransform: false)
        XCTAssertNil(doc.pathGestureNotice)
        // Another layer.
        doc.beginMusicNotesPathEditing(id)
        try await gesture(refusedGrip, refusedDelta)
        XCTAssertNotNil(doc.visiblePathGestureNotice)
        try doc.addMusicNotes()
        doc.reconcileMusicNotesPathEditing()
        XCTAssertNil(doc.visiblePathGestureNotice)
        XCTAssertNil(doc.pathGestureNotice)
    }

    // MARK: Texts

    func testTextsExistInBothLanguagesForEveryReason() {
        var all: Set<String> = []
        for reason in WSSPathRejection.Reason.allCases {
            for language in ["de", "en"] {
                let value = WSSPathRejection(reason: reason, context: .gesture, detail: "")
                    .localized(language: language)
                XCTAssertFalse(value.hasPrefix("editor.path.reject"), "\(reason)")
                // The outcome comes from the notice; the reason explains and advises.
                XCTAssertTrue(
                    value.hasPrefix(language == "de" ? "Mit dieser Position" : "At this position"))
                all.insert(value)
            }
        }
        XCTAssertEqual(all.count, 8)
    }
}
