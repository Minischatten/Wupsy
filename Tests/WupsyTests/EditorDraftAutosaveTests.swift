import Combine
import XCTest

@testable import Wupsy

/// Wake-ups happen only when a test moves the time.
@MainActor final class ManualDraftClock {
    let time = TestClock()
    private var wakes: [(id: Int, at: TimeInterval, action: @MainActor () -> Void)] = []
    private(set) var wakeCount = 0
    var scheduled: Int { wakes.count }

    var clock: EditorDraftClock {
        let time = time
        return EditorDraftClock(
            uptime: { time.now },
            wake: { [unowned self] delay, action in
                wakeCount += 1
                let id = wakeCount
                wakes.append((id, time.now + delay, action))
                return AnyCancellable { [weak self] in
                    MainActor.assumeIsolated { self?.wakes.removeAll { $0.id == id } }
                }
            })
    }
    /// Moves on in time and waits for the backups that become due on the way.
    func advance(_ seconds: TimeInterval, _ autosaves: [EditorDraftAutosave]) async {
        let end = time.now + seconds
        // Running work, for example from a save, may schedule a wake-up when it ends.
        for autosave in autosaves { await autosave.running?.value }
        while let next = wakes.filter({ $0.at <= end }).min(by: { $0.at < $1.at }) {
            wakes.removeAll { $0.id == next.id }
            time.now = max(time.now, next.at)
            next.action()
            for autosave in autosaves { await autosave.running?.value }
        }
        time.now = end
    }
}

@MainActor final class EditorDraftAutosaveTests: XCTestCase {
    private var fixture: WSSMaskEditingTests!
    private var box: EditorDraftSandbox!
    private var manual: ManualDraftClock!
    private var doc: WSSEditorDocument { fixture.doc }
    private var layer: WSSLayerID { doc.identity.layers[0].id }

    override func setUp() async throws {
        fixture = WSSMaskEditingTests()
        try await fixture.setUp()
        box = try EditorDraftSandbox()
        manual = ManualDraftClock()
    }
    override func tearDown() async throws {
        try await fixture.tearDown()
        box.delete()
        fixture = nil
        manual = nil
    }

    /// What the attempts of one editor led to.
    @MainActor private final class Log {
        var results: [Result<EditorDraftWriter.Outcome?, Error>] = []
        var published: Int {
            results.filter {
                if case .success(.published) = $0 { return true }
                return false
            }.count
        }
        var failures: [EditorDraftError] {
            results.compactMap {
                if case .failure(let error) = $0 { return error as? EditorDraftError }
                return nil
            }
        }
    }
    private func writer(_ hooks: EditorDraftHooks = EditorDraftHooks()) -> EditorDraftWriter {
        let time = manual.time
        return EditorDraftWriter(
            store: box.store(hooks), appVersion: "0.0.1", appBuild: "7", uptime: { time.now })
    }
    private func autosave(
        _ document: WSSEditorDocument? = nil, hooks: EditorDraftHooks = EditorDraftHooks()
    ) -> (EditorDraftAutosave, Log) {
        let result = EditorDraftAutosave(
            document: document ?? doc, writer: writer(hooks), clock: manual.clock)
        let log = Log()
        result.didFinish = { log.results.append($0) }
        return (result, log)
    }
    private func change(_ value: Float, _ document: WSSEditorDocument? = nil) throws {
        let document = document ?? doc
        try document.setImage(.opacity, value: value, layer: document.identity.layers[0].id)
    }
    /// The stored draft, read like after the end of the editor that wrote it.
    private func stored(_ autosave: EditorDraftAutosave) async throws -> EditorDraftManifest? {
        guard let id = await autosave.writer.draftID else { return nil }
        let data = try Data(contentsOf: box.folder(id).appendingPathComponent("draft.json"))
        guard case .valid(let manifest) = EditorDraftManifest.read(data) else {
            throw EditorDraftError.missing
        }
        for resource in manifest.info.resources {
            let file = box.folder(id).appendingPathComponent("assets/" + resource.content.sha256)
            XCTAssertEqual(
                EditorDraftFingerprint(WSSContentFingerprint(try Data(contentsOf: file))),
                resource.content)
        }
        return manifest
    }
    private var draftsExist: Bool { FileManager.default.fileExists(atPath: box.drafts.path) }

    // MARK: Rhythm

    func testAnUnchangedEditorNeverWakesUp() async throws {
        let (autosave, log) = autosave()
        doc.select(.layer(doc.identity.layers[1].id))
        doc.select(nil)
        doc.playing.toggle()
        try change(XCTUnwrap(doc.state.workingModel.layers[0].opacityForTest))
        await manual.advance(3600, [autosave])
        XCTAssertEqual(manual.wakeCount, 0)
        XCTAssertTrue(log.results.isEmpty)
        XCTAssertFalse(draftsExist)
    }

    func testBackupTwoSecondsAfterTheLastChange() async throws {
        let (autosave, log) = autosave()
        try change(0.5)
        await manual.advance(1.5, [autosave])
        try change(0.4)
        await manual.advance(1.9, [autosave])
        XCTAssertEqual(log.published, 0)
        XCTAssertFalse(draftsExist)
        await manual.advance(0.1, [autosave])
        XCTAssertEqual(log.published, 1)
        let draft = try await stored(autosave)
        XCTAssertEqual(draft?.scene, doc.state.workingModel)
        XCTAssertEqual(draft?.info.title, doc.project.handle.wallpaper.title)
        // Nothing is left to do: no wake-up, no file touched.
        let files = try box.contents()
        let wakes = manual.wakeCount
        await manual.advance(3600, [autosave])
        XCTAssertEqual(manual.scheduled, 0)
        XCTAssertEqual(manual.wakeCount, wakes)
        XCTAssertEqual(try box.contents(), files)
    }

    func testContinuousEditingIsBackedUpEveryTenSeconds() async throws {
        let (autosave, log) = autosave()
        doc.beginImageSlider(.opacity, layer: layer)
        // 60 s of a dragged slider, 20 changes per second.
        var times: [TimeInterval] = []
        autosave.didFinish = { [manual] in
            log.results.append($0)
            times.append(manual!.time.now)
        }
        let start = manual.time.now
        for step in 0..<1200 {
            try doc.setImage(
                .opacity, value: Float(step % 100) / 100 + 0.001, layer: layer, undo: false)
            await manual.advance(0.05, [autosave])
        }
        XCTAssertEqual(log.published, 5)
        for (index, time) in times.enumerated() {
            XCTAssertEqual(time - start, Double(index + 1) * 10, accuracy: 0.6)
        }
        // One timer chain, not one timer per change.
        XCTAssertLessThan(manual.wakeCount, 60)
        doc.endImageSlider()
        await manual.advance(2, [autosave])
        XCTAssertEqual(log.published, 6)
        let draft = try await stored(autosave)
        XCTAssertEqual(draft?.scene, doc.state.workingModel)
        // The whole drag is still one Undo step.
        doc.undoManager.undo()
        XCTAssertFalse(doc.isDirty)
        XCTAssertFalse(doc.undoManager.canUndo)
    }

    func testChangeAndBackWritesNothingNew() async throws {
        let (autosave, log) = autosave()
        try change(0.5)
        await manual.advance(2, [autosave])
        let files = try box.contents()
        try change(0.6)
        try change(0.5)
        doc.select(.layer(doc.identity.layers[1].id))
        await manual.advance(20, [autosave])
        XCTAssertEqual(log.results.count, 2)
        guard case .success(.unchanged) = log.results[1] else { return XCTFail("\(log.results)") }
        XCTAssertEqual(try box.contents(), files)
    }

    // MARK: Undo

    func testUndoRedoAndReturnToTheSavedState() async throws {
        let (autosave, log) = autosave()
        try change(0.5)
        try change(0.4)
        await manual.advance(2, [autosave])
        doc.undoManager.undo()
        await manual.advance(2, [autosave])
        var draft = try await stored(autosave)
        XCTAssertEqual(draft?.scene, doc.state.workingModel)
        XCTAssertEqual(log.published, 2)
        doc.undoManager.undo()
        XCTAssertFalse(doc.isDirty)
        await manual.advance(1.9, [autosave])
        XCTAssertEqual(try box.store().draftIDs().count, 1)
        await manual.advance(0.1, [autosave])
        XCTAssertEqual(try box.store().draftIDs(), [])
        XCTAssertTrue(doc.undoManager.canRedo)
        doc.undoManager.redo()
        doc.undoManager.redo()
        await manual.advance(2, [autosave])
        draft = try await stored(autosave)
        XCTAssertEqual(draft?.scene, doc.state.workingModel)
        XCTAssertFalse(doc.undoManager.canRedo)
        XCTAssertTrue(doc.undoManager.canUndo)
        doc.revert()
        await manual.advance(2, [autosave])
        XCTAssertEqual(try box.store().draftIDs(), [])
    }

    // MARK: Resources

    func testImagesAndMasksAreInTheDraftAndTheOriginalStaysUntouched() async throws {
        let original = try ManagedLibraryTests().snapshot(doc.project.handle.root)
        let (autosave, log) = autosave()
        let generation = try await WSSImageImporter().normalize(
            WSSImageImportTests().image(width: 12, height: 8), extension: "png")
        try await doc.installImage(generation)
        await manual.advance(2, [autosave])
        try await fixture.paint()
        await manual.advance(2, [autosave])
        XCTAssertEqual(log.published, 2)
        var draft = try await stored(autosave)
        XCTAssertEqual(draft?.scene, doc.state.workingModel)
        let staged = draft?.info.resources.filter { $0.generation != nil }.map(\.path)
        XCTAssertEqual(
            Set(staged ?? []),
            Set(doc.state.sessionAssets.keys).intersection(doc.state.workingModel.referencedPaths))
        XCTAssertEqual(staged?.count, 2)
        // Back before the mask: its file leaves the draft again.
        doc.undoManager.undo()
        await manual.advance(2, [autosave])
        draft = try await stored(autosave)
        XCTAssertEqual(draft?.info.resources.filter { $0.generation != nil }.count, 1)
        XCTAssertEqual(try ManagedLibraryTests().snapshot(doc.project.handle.root), original)
    }

    func testDraftHoldsThePictureOfACustomPattern() async throws {
        let (autosave, _) = autosave()
        try doc.addMusicNotes()
        let id = try XCTUnwrap(doc.selection?.layer)
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try doc.changeMusicNotesRelief(id, name: "Pattern") {
            $0.pattern = .init(.custom)
            $0.pattern?.enabled = true
        }
        try doc.changeMusicNotesPlacement(id, name: "Gradient") { $0.gradient = .init() }
        try await doc.importMusicNotesImage(
            WSSNoteTexture.grid.url(in: Localization.bundle), as: .pattern, layer: id)
        await manual.advance(2, [autosave])
        let draft = try await stored(autosave)
        XCTAssertEqual(draft?.scene, doc.state.workingModel)
        guard case .musicNotes(let kept) = draft?.scene.layers.last?.content else {
            return XCTFail()
        }
        XCTAssertEqual(kept.gradient, .init())
        let path = try XCTUnwrap(doc.musicNotesLayer(id)?.relief?.pattern?.picture?.image.asset)
        XCTAssertEqual(
            draft?.info.resources.filter { $0.generation != nil }.map(\.path), [path])
    }

    func testDraftHoldsTextWithTheNameOfItsFontOnly() async throws {
        let (autosave, _) = autosave()
        try doc.addText()
        let id = try XCTUnwrap(doc.selection?.layer)
        try doc.changeText(id, name: "Text") {
            $0.text.string = "Größe\nzwei"
            $0.text.font = .init(postScriptName: "Gone-Bold", family: "Gone", style: "Bold")
            $0.gradient = .init()
            $0.relief = .init()
        }
        await manual.advance(2, [autosave])
        let draft = try await stored(autosave)
        XCTAssertEqual(draft?.scene, doc.state.workingModel)
        guard case .text(let kept) = draft?.scene.layers.last?.content else { return XCTFail() }
        XCTAssertEqual(kept, doc.textLayer(id))
        XCTAssertEqual(draft?.info.resources.filter { $0.generation != nil }.count, 0)
    }

    func testDraftHoldsAFontThatIsStillChosenInTheOpenList() async throws {
        let (autosave, _) = autosave()
        try doc.addText()
        let id = try XCTUnwrap(doc.selection?.layer)
        await manual.advance(2, [autosave])
        let font = try XCTUnwrap(
            WSSTextFontList.font(in: "Georgia", like: WSSTextLayer.standardFont))
        doc.chooseTextFontLater(font, layer: id) { XCTAssertNil($0) }
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        // The list is still open.
        XCTAssertNotNil(doc.textDrag)
        await manual.advance(20, [autosave])
        let draft = try await stored(autosave)
        guard case .text(let kept) = draft?.scene.layers.last?.content else { return XCTFail() }
        XCTAssertEqual(kept.text.font, font)
        XCTAssertEqual(draft?.scene, doc.state.workingModel)
    }

    func testDraftHoldsTheLinkOfTextAndOpensAgain() async throws {
        let (autosave, _) = autosave()
        var ids: [WSSLayerID] = []
        for _ in 0..<2 {
            try doc.addText()
            let id = try XCTUnwrap(doc.selection?.layer)
            try doc.setTextArrangement(.path, id)
            ids.append(id)
        }
        try doc.linkPath(ids[1], to: ids[0])
        await manual.advance(2, [autosave])
        let draft = try await stored(autosave)
        XCTAssertEqual(draft?.scene, doc.state.workingModel)
        let links = try XCTUnwrap(draft).scene.layers.suffix(2).map(\.pathLink)
        XCTAssertNotNil(links[0])
        XCTAssertEqual(links[0], links[1])
        XCTAssertNoThrow(try draft?.scene.scene())
    }

    func testUndoAfterSavingFindsFilesOnlyTheProjectStillHas() async throws {
        let (autosave, log) = autosave()
        let removed = doc.state.workingModel.referencedPaths
        // Every layer that shows the image, so that only Undo still refers to its file.
        var generation: WSSImageGeneration!
        for layer in doc.identity.layers {
            generation = try await WSSImageImporter().normalize(
                WSSImageImportTests().image(width: 12, height: 8), extension: "png")
            try await doc.installImage(generation, replacing: layer.id)
        }
        XCTAssertFalse(removed.isSubset(of: doc.state.workingModel.referencedPaths))
        await manual.advance(2, [autosave])
        let saved = await doc.save()
        XCTAssertTrue(saved)
        // Equal to the wallpaper: no draft is needed any more.
        await manual.advance(2, [autosave])
        XCTAssertEqual(try box.store().draftIDs(), [])
        // The published image is a file of the project now, no longer one of the session.
        try change(0.9)
        await manual.advance(2, [autosave])
        var draft = try await stored(autosave)
        XCTAssertTrue(doc.state.workingModel.referencedPaths.contains(generation.path))
        XCTAssertEqual(draft?.info.resources.filter { $0.generation != nil }.count, 0)
        while doc.undoManager.canUndo { doc.undoManager.undo() }
        XCTAssertTrue(removed.isSubset(of: doc.state.workingModel.referencedPaths))
        await manual.advance(2, [autosave])
        XCTAssertEqual(log.failures, [])
        draft = try await stored(autosave)
        XCTAssertEqual(draft?.scene, doc.state.workingModel)
        XCTAssertEqual(
            draft?.info.base, .library(doc.project.handle.id, basis: doc.state.diskBasis))
    }

    func testSnapshotFilesOutliveTheEditor() async throws {
        // Holds the writer in the first resource until the editor has closed.
        let entered = expectation(description: "writing")
        let gate = DispatchSemaphore(value: 0)
        let once = NSLock()
        nonisolated(unsafe) var first = true
        let (autosave, log) = autosave(
            hooks: EditorDraftHooks(step: { step in
                guard step == .lockCreated else { return }
                once.lock()
                defer { once.unlock() }
                guard first else { return }
                first = false
                entered.fulfill()
                gate.wait()
            }))
        weak var generation: WSSImageGeneration?
        do {
            let image = try await WSSImageImporter().normalize(
                WSSImageImportTests().image(width: 12, height: 8), extension: "png")
            generation = image
            try await doc.installImage(image)
        }
        await doc.waitForPreview()
        let model = doc.state.workingModel
        manual.time.now += 2
        let advance = Task { await manual.advance(0, [autosave]) }
        await fulfillment(of: [entered], timeout: 10)
        doc.close()
        XCTAssertNotNil(generation)
        gate.signal()
        await advance.value
        XCTAssertEqual(log.published, 1)
        let draft = try await stored(autosave)
        XCTAssertEqual(draft?.scene, model)
        await doc.waitForDraftCleanup()
    }

    func testBackupsKeepNoGenerationAlive() async throws {
        let (autosave, log) = autosave()
        weak var generation: WSSImageGeneration?
        do {
            let image = try await WSSImageImporter().normalize(
                WSSImageImportTests().image(width: 12, height: 8), extension: "png")
            generation = image
            try await doc.installImage(image)
        }
        await manual.advance(2, [autosave])
        XCTAssertEqual(log.published, 1)
        XCTAssertNotNil(generation)
        await doc.waitForPreview()
        doc.close()
        await doc.waitForDraftCleanup()
        XCTAssertNil(generation)
    }

    // MARK: Concurrency

    func testChangeDuringABackupIsBackedUpAfterwards() async throws {
        let entered = expectation(description: "writing")
        let gate = DispatchSemaphore(value: 0)
        let once = NSLock()
        nonisolated(unsafe) var first = true
        let (autosave, log) = autosave(
            hooks: EditorDraftHooks(step: { step in
                guard step == .manifestFlushed else { return }
                once.lock()
                defer { once.unlock() }
                guard first else { return }
                first = false
                entered.fulfill()
                gate.wait()
            }))
        try change(0.5)
        let old = doc.state.workingModel
        manual.time.now += 2
        let advance = Task { await manual.advance(0, [autosave]) }
        await fulfillment(of: [entered], timeout: 10)
        // The editor stays usable, and no second backup starts next to the first.
        try change(0.3)
        XCTAssertEqual(manual.scheduled, 0)
        gate.signal()
        await advance.value
        var draft = try await stored(autosave)
        XCTAssertEqual(draft?.scene, old)
        XCTAssertEqual(manual.scheduled, 1)
        await manual.advance(2, [autosave])
        draft = try await stored(autosave)
        XCTAssertEqual(draft?.scene, doc.state.workingModel)
        XCTAssertEqual(log.published, 2)
    }

    func testSavingDuringABackupLeavesNoOutdatedDraft() async throws {
        let (autosave, _) = autosave()
        try change(0.5)
        manual.time.now += 2
        let advance = Task { await manual.advance(0, [autosave]) }
        let saved = await doc.save()
        XCTAssertTrue(saved)
        await advance.value
        await manual.advance(12, [autosave])
        XCTAssertEqual(try box.store().draftIDs(), [])
        // Edited on while saving: the draft refers to the new original.
        try change(0.2)
        await manual.advance(2, [autosave])
        let draft = try await stored(autosave)
        XCTAssertEqual(
            draft?.info.base, .library(doc.project.handle.id, basis: doc.state.diskBasis))
    }

    // MARK: Failures

    func testFailuresAreRetriedMoreAndMoreRarely() async throws {
        nonisolated(unsafe) var failing = true
        let (autosave, log) = autosave(
            hooks: EditorDraftHooks(step: { step in
                if failing, step == .manifestPartlyWritten {
                    throw EditorDraftError.storage(step: "test", code: ENOSPC)
                }
            }))
        var times: [TimeInterval] = []
        let start = manual.time.now
        autosave.didFinish = { [manual] in
            log.results.append($0)
            times.append(manual!.time.now - start)
        }
        try change(0.5)
        await manual.advance(320, [autosave])
        XCTAssertEqual(times, [2, 12, 32, 72, 152, 312])
        XCTAssertEqual(log.failures.count, 6)
        // Continuing to edit does not shorten the interval.
        for step in 0..<100 {
            try change(Float(step % 90) / 100 + 0.05)
            await manual.advance(1, [autosave])
        }
        XCTAssertEqual(times.count, 6)
        XCTAssertEqual(try box.store().draftIDs().count, 1)
        failing = false
        await manual.advance(300, [autosave])
        XCTAssertEqual(times.last, 612)
        XCTAssertEqual(log.published, 1)
        let draft = try await stored(autosave)
        XCTAssertEqual(draft?.scene, doc.state.workingModel)
        XCTAssertEqual(manual.scheduled, 0)
    }

    func testMissingSourceIsRetriedUntilItIsBack() async throws {
        let (autosave, log) = autosave()
        try change(0.5)
        // Of files with the same content one is enough, so all of them have to go.
        let assets = doc.state.diskBasis.assets
        let content = try XCTUnwrap(assets.sorted { $0.key < $1.key }.first?.value)
        let images = assets.filter { $0.value == content }.keys.map {
            doc.project.handle.root.appendingPathComponent($0)
        }
        let bytes = try Data(contentsOf: images[0])
        for image in images { try FileManager.default.removeItem(at: image) }
        await manual.advance(12, [autosave])
        XCTAssertEqual(log.failures.count, 2)
        guard case .sourceUnavailable = log.failures[0] else { return XCTFail() }
        for image in images { try bytes.write(to: image) }
        await manual.advance(20, [autosave])
        XCTAssertEqual(log.published, 1)
    }

    func testStateBeyondTheDraftLimitIsReportedOnceAndWritesNothing() async throws {
        let handle = doc.project.handle
        let basis = doc.state.diskBasis
        // The same project with a file that claims to be larger than a draft may be.
        let path = try XCTUnwrap(basis.assets.keys.sorted().first)
        var assets = basis.assets
        assets[path] = WSSContentFingerprint(Data(count: EditorDraftManifest.resourceLimit + 1))
        let large = WSSLoadedEditorProject(
            handle: handle, document: doc.project.document, scene: doc.project.scene,
            assets: doc.project.assets, resources: doc.project.resources,
            diskBasis: WSSProjectDiskBasis(
                identity: basis.identity, manifest: basis.manifest, assets: assets))
        let document = WSSEditorDocument(project: large)
        defer { document.close() }
        let (autosave, log) = autosave(document)
        try change(0.5, document)
        await manual.advance(3600, [autosave])
        XCTAssertEqual(log.failures, [.limit])
        XCTAssertFalse(draftsExist)
        XCTAssertEqual(manual.scheduled, 0)
    }

    // MARK: Coordinator

    @MainActor private final class Window: WSSEditorWindow {
        let onClose: () -> Void
        init(_ onClose: @escaping () -> Void) { self.onClose = onClose }
        func focus() {}
        func close() { onClose() }
    }

    func testNewWallpaperFirstSaveAndIndependentEditors() async throws {
        let store = ManagedWallpaperStore(storage: box.root.appendingPathComponent("library.json"))
        let source = box.root.appendingPathComponent("Example.png")
        try WSSImageImportTests().image(width: 12, height: 8).write(to: source)
        let clock = manual.clock
        var docs: [WSSEditorDocument] = []
        let coordinator = WSSEditorCoordinator(
            lookup: { _ in throw WSSEditorOpenError.unavailable },
            publishDraft: { try await store.publishWSSDraft($0) },
            makeWindow: { document, close in
                document.chooseFirstSaveName = { _ in "Published" }
                docs.append(document)
                return Window(close)
            },
            makeDraftWriter: { [unowned self] in self.writer() }, draftClock: clock)
        defer { coordinator.shutdown() }
        coordinator.chooseNewImage = { source }
        await coordinator.newWallpaper()
        await coordinator.newWallpaper()
        let autosaves = coordinator.draftAutosaves
        XCTAssertEqual(autosaves.count, 2)

        // New wallpapers count as unsaved, but nothing has been changed yet.
        XCTAssertTrue(docs[0].isDirty)
        docs[0].select(nil)
        await manual.advance(60, autosaves)
        XCTAssertFalse(draftsExist)

        try change(0.5, docs[0])
        await manual.advance(2, autosaves)
        XCTAssertEqual(try box.store().draftIDs().count, 1)
        try change(0.7, docs[1])
        await manual.advance(2, autosaves)
        XCTAssertEqual(try box.store().draftIDs().count, 2)
        for (document, autosave) in zip(docs, autosaves) {
            let draft = try await stored(autosave)
            XCTAssertEqual(draft?.scene, document.state.workingModel)
            XCTAssertEqual(
                draft?.info.base, .unsaved(document: document.project.handle.id, replacing: nil))
        }
        // Undone completely, a new wallpaper is as untouched as before.
        docs[0].undoManager.undo()
        await manual.advance(2, autosaves)
        XCTAssertEqual(try box.store().draftIDs().count, 1)
        docs[0].undoManager.redo()
        await manual.advance(2, autosaves)
        XCTAssertEqual(try box.store().draftIDs().count, 2)
        let kept = await autosaves[1].writer.draftID

        // The first save starts a new session with revision 0 in the same editor.
        let session = docs[0].state.sessionID
        let saved = await docs[0].save()
        XCTAssertTrue(saved)
        XCTAssertNotEqual(docs[0].state.sessionID, session)
        XCTAssertTrue(coordinator.draftAutosaves[0] === autosaves[0])
        await manual.advance(2, autosaves)
        XCTAssertEqual(try box.store().draftIDs(), [kept].compactMap { $0 })
        try change(0.3, docs[0])
        await manual.advance(2, autosaves)
        let draft = try await stored(autosaves[0])
        XCTAssertEqual(draft?.info.title, "Published")
        XCTAssertEqual(
            draft?.info.base,
            .library(docs[0].project.handle.id, basis: docs[0].state.diskBasis))
        XCTAssertEqual(try box.store().draftIDs().count, 2)
    }

    /// Drafts are on in the app, and off without a writer, as in benchmark runs.
    func testDraftsNeedAWriterWhichOnlyRealSessionsGet() throws {
        let coordinator = WSSEditorCoordinator(
            lookup: { _ in throw WSSEditorOpenError.unavailable })
        defer { coordinator.shutdown() }
        XCTAssertTrue(coordinator.draftAutosaves.isEmpty)
        let app = try String(
            contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("../../Sources/Wupsy/App.swift").standardizedFileURL,
            encoding: .utf8)
        XCTAssertTrue(app.contains("makeDraftWriter: drafts.map"))
        XCTAssertTrue(app.contains("benchmark ? nil : EditorDraftStore("))
        XCTAssertTrue(app.contains("Self.draftPresentation?.start(after: review)"))
    }
}

extension WSSSceneDocumentV1.Layer {
    fileprivate var opacityForTest: Float? {
        guard case .image(let image) = content else { return nil }
        return Float(image.opacity)
    }
}
