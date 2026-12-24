import AppKit
import Darwin
import XCTest

@testable import Wupsy

/// Asks and closes like the real editor window, without showing anything.
@MainActor final class LifetimeTestWindow: WSSEditorWindow {
    private(set) var document: WSSEditorDocument
    private var onClose: () -> Void
    var failsToReplace = false
    /// While a replaced document is taken over.
    var willReplace: (() -> Void)?
    init(_ document: WSSEditorDocument, _ onClose: @escaping () -> Void) {
        self.document = document
        self.onClose = onClose
    }
    func focus() {}
    /// Without any question, as the coordinator does after its own.
    func close() { onClose() }
    func userCloses() async {
        if document.isDirty || document.saving {
            guard await document.resolveChanges() else { return }
        }
        onClose()
    }
    func replaceDocument(_ document: WSSEditorDocument, onClose: @escaping () -> Void) throws {
        willReplace?()
        if failsToReplace { throw WSSSaveAsError.invalid }
        self.document.close()
        self.document = document
        self.onClose = onClose
    }
}

/// A library with two wallpapers below one test folder, and a coordinator with drafts.
@MainActor final class DraftLibrary {
    let box: EditorDraftSandbox
    let store: ManagedWallpaperStore
    var recovery: EditorDraftRecovery!
    let maintenance = MaintenanceCoordinator()
    var coordinator: WSSEditorCoordinator!
    var windows: [LifetimeTestWindow] = []
    /// Answers in the order of the questions. `asked` counts them.
    var answers: [() async -> WSSEditorDocument.CloseChoice] = []
    var asked: [WSSEditorDocument] = []
    var messages = 0
    /// Runs before and after a save reaches the library.
    var beforeSave: () async throws -> Void = {}
    var afterSave: () async throws -> Void = {}
    var firstSaveName: String? = "New"
    /// Fails instead of showing a window.
    var windowError: Error?
    /// Interrupts the publication of a new wallpaper.
    nonisolated(unsafe) var publication: WSSSaveAsCheckpoint?
    /// Interrupts a regular save, and the removal of unused files after it.
    nonisolated(unsafe) var manifestStep: WSSManifestWriter.Checkpoint?
    nonisolated(unsafe) var cleanupStep: WSSResourceCleanup.Hook?
    var lastCleanup: WSSResourceCleanup.Result?

    init(
        _ box: EditorDraftSandbox, regularSaveLimit: Int = WSSSaveAsPreparation.projectLimit,
        importCheckpoint: @escaping (ManagedWallpaperStore.ImportStage) throws -> Void = { _ in }
    ) {
        self.box = box
        store = ManagedWallpaperStore(
            storage: box.root.appendingPathComponent("library.json"),
            regularSaveLimit: regularSaveLimit, importCheckpoint: importCheckpoint)
    }
    func open(hooks: EditorDraftHooks = .init(), clock: EditorDraftClock) {
        let store = store
        let box = box
        let recovery = EditorDraftRecovery(store: box.store(hooks), library: store)
        self.recovery = recovery
        coordinator = WSSEditorCoordinator(
            maintenance: maintenance,
            lookup: { id in
                guard let item = try store.load().first(where: { $0.id == id }) else {
                    throw WSSEditorOpenError.unavailable
                }
                return item
            },
            save: { [unowned self] snapshot in
                try await beforeSave()
                let id = snapshot.diskBasis.identity.wallpaperID
                let item = try XCTUnwrap(store.load().first { $0.id == id })
                let candidate = try await WSSManifestSaveValidator().prepare(
                    snapshot, handle: WSSExistingProjectResolver.resolve(item))
                let receipt = try await store.commitWSSManifest(
                    candidate, checkpoint: { [unowned self] in try manifestStep?($0) },
                    cleanupHook: { [unowned self] in try cleanupStep?($0) })
                lastCleanup = receipt.cleanup
                try await afterSave()
                return receipt
            },
            saveAs: { [unowned self] snapshot in
                try await beforeSave()
                let receipt = try await store.saveWSSAs(snapshot)
                try await afterSave()
                return receipt
            },
            publishDraft: { [unowned self] snapshot in
                try await beforeSave()
                let receipt = try await store.publishWSSDraft(
                    snapshot, checkpoint: { [unowned self] in try publication?($0) })
                try await afterSave()
                return receipt
            },
            cleanUpResources: { [unowned self] in
                lastCleanup = await store.cleanUpWSSResources($0, basis: $1)
            },
            makeWindow: { [unowned self] document, close in
                if let windowError { throw windowError }
                let window = LifetimeTestWindow(document, close)
                windows.append(window)
                prepare(document)
                return window
            },
            makeDraftWriter: {
                EditorDraftWriter(
                    store: box.store(hooks), appVersion: "1", appBuild: "1", uptime: clock.uptime)
            }, draftClock: clock, recovery: recovery)
        let source = box.root.appendingPathComponent("Example.png")
        coordinator.chooseNewImage = { source }
    }
    func prepare(_ document: WSSEditorDocument) {
        document.presentMessage = { [unowned self] _, _ in messages += 1 }
        document.chooseFirstSaveName = { [unowned self] _ in firstSaveName }
        document.chooseSaveAsName = { _ in "Copy" }
        document.chooseClose = { [unowned self, unowned document] in
            asked.append(document)
            return answers.isEmpty ? .cancel : await answers.removeFirst()()
        }
    }
    /// Publishes two wallpapers and leaves no editor open.
    func fill() async throws {
        try WSSImageImportTests().image(width: 12, height: 8).write(
            to: box.root.appendingPathComponent("Example.png"))
        open(clock: .init())
        for _ in 0..<2 {
            await coordinator.newWallpaper()
            let window = try XCTUnwrap(windows.last)
            guard await window.document.save() else { throw WSSSaveAsError.invalid }
            await window.userCloses()
        }
        coordinator.shutdown()
        await coordinator.finishTermination()
        windows = []
        guard try store.load().count == 2 else { throw WSSSaveAsError.invalid }
    }
    func openAll() async throws {
        for item in try store.load() { try await coordinator.open(wallpaperID: item.id) }
    }
    func change(_ value: Float, _ index: Int = 0) throws {
        let document = windows[index].document
        try document.setImage(.opacity, value: value, layer: document.identity.layers[0].id)
    }
    /// The opacity in the library, as a sign of what was saved.
    nonisolated static func opacity(_ scene: WSSSceneDocumentV1) -> Float? {
        guard case .image(let image) = scene.layers[0].content else { return nil }
        return Float(image.opacity)
    }
    func saved(_ index: Int) throws -> Float? {
        let project = try WSSExistingProjectResolver.resolve(store.load()[index]).root
        return Self.opacity(
            try .decode(data: Data(contentsOf: project.appendingPathComponent("scene.wss.json"))))
    }
    var drafts: [EditorDraftAutosave] { coordinator.draftAutosaves }
    /// Waits for the work that is already running, without moving the clock.
    func settle() async {
        for _ in 0..<5 {
            for draft in drafts { await draft.running?.value }
            await Task.yield()
        }
    }
}

/// What a restart would find in a draft folder, read without its lock.
enum DraftOnDisk: Equatable {
    case none, discarded
    case valid(Float?)
    static func read(_ box: EditorDraftSandbox, _ id: UUID) throws -> DraftOnDisk {
        let folder = box.folder(id)
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("draft.json")) else {
            return FileManager.default.fileExists(
                atPath: folder.appendingPathComponent("discarded").path) ? .discarded : .none
        }
        guard case .valid(let manifest) = EditorDraftManifest.read(data) else {
            throw EditorDraftError.missing
        }
        for resource in manifest.info.resources {
            let file = folder.appendingPathComponent("assets/" + resource.content.sha256)
            guard
                EditorDraftFingerprint(WSSContentFingerprint(try Data(contentsOf: file)))
                    == resource.content
            else { throw EditorDraftError.sourceChanged(path: resource.path) }
        }
        return .valid(DraftLibrary.opacity(manifest.scene))
    }
    /// Of all drafts that a restart would offer.
    static func offered(_ box: EditorDraftSandbox) throws -> [Float?] {
        try box.store().draftIDs().compactMap {
            if case .valid(let value) = try read(box, $0) { return value }
            return nil
        }
    }
}

@MainActor final class EditorDraftLifetimeTests: XCTestCase {
    private var box: EditorDraftSandbox!
    private var manual: ManualDraftClock!
    private var library: DraftLibrary!
    /// Set to let the steps of the writer fail or wait.
    private nonisolated(unsafe) var step: (EditorDraftStep) throws -> Void = { _ in }

    override func setUp() async throws {
        box = try EditorDraftSandbox()
        manual = ManualDraftClock()
        library = DraftLibrary(box)
        try await library.fill()
        step = { _ in }
    }
    override func tearDown() async throws {
        step = { _ in }
        library.coordinator.shutdown()
        await library.coordinator.finishTermination()
        library = nil
        box.delete()
    }
    /// Both wallpapers open, each with an unsaved change and a draft: 0.5 and 0.6.
    private func edited(
        refusesDiscardRename: Bool = false, clones: Bool = true, wait: Duration = .seconds(2)
    ) async throws {
        var clock = manual.clock
        clock.longestWait = wait
        library.open(
            hooks: EditorDraftHooks(
                step: { [unowned self] in try step($0) }, allowsClones: clones,
                refusesDiscardRename: refusesDiscardRename), clock: clock)
        try await library.openAll()
        try library.change(0.5, 0)
        try library.change(0.6, 1)
        await manual.advance(2, library.drafts)
        XCTAssertEqual(try offered(), [0.5, 0.6])
        XCTAssertEqual(library.drafts.map(\.status.draft), [.current, .current])
    }
    private func offered() throws -> [Float] {
        try DraftOnDisk.offered(box).compactMap { $0 }.sorted()
    }
    /// Lets everything run that is due at this moment, without moving the clock.
    private func now() async {
        await library.settle()
        await manual.advance(0, library.drafts)
        await library.settle()
    }
    private func id(_ index: Int) async throws -> UUID {
        let id = await library.drafts[index].writer.draftID
        return try XCTUnwrap(id)
    }
    private func until(
        _ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        for _ in 0..<2500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(2))
        }
        XCTFail("timeout", file: file, line: line)
        throw CancellationError()
    }

    // MARK: Saving

    func testDraftGoesRightAfterTheSaveAndNotBefore() async throws {
        try await edited()
        try library.change(0.7)
        library.afterSave = { [unowned self] in
            // In the library, but not yet adopted: the draft already has the saved state.
            try await until { (try? offered()) == [0.6, 0.7] }
            XCTAssertEqual(try library.saved(0), 0.7)
        }
        let saved = await library.windows[0].document.save()
        XCTAssertTrue(saved)
        await now()
        XCTAssertEqual(try offered(), [0.6])
        XCTAssertEqual(library.drafts[0].status, EditorDraftStatus())
        await manual.advance(60, library.drafts)
        XCTAssertEqual(try offered(), [0.6])
        XCTAssertEqual(manual.scheduled, 0)
    }

    func testChangesDuringASaveStayProtected() async throws {
        try await edited()
        library.beforeSave = { [unowned self] in try library.change(0.8) }
        let document = library.windows[0].document
        let saved = await document.save()
        XCTAssertTrue(saved)
        XCTAssertTrue(document.isDirty)
        await now()
        XCTAssertEqual(try library.saved(0), 0.5)
        XCTAssertEqual(try offered(), [0.6, 0.8])
        let data = try Data(
            contentsOf: box.folder(await id(0)).appendingPathComponent("draft.json"))
        guard case .valid(let manifest) = EditorDraftManifest.read(data) else { return XCTFail() }
        XCTAssertEqual(
            manifest.info.base,
            .library(document.project.handle.id, basis: document.state.diskBasis)
        )
    }

    func testFailedSaveKeepsTheDraft() async throws {
        try await edited()
        try library.change(0.7)
        library.beforeSave = { throw WSSSaveError.externalConflict }
        let saved = await library.windows[0].document.save()
        XCTAssertFalse(saved)
        XCTAssertEqual(library.messages, 1)
        await now()
        XCTAssertEqual(try offered(), [0.6, 0.7])
        await manual.advance(60, library.drafts)
        XCTAssertEqual(try offered(), [0.6, 0.7])
        XCTAssertEqual(library.drafts[0].status.draft, .current)
    }

    /// Undo to the old original while a newer state is being saved.
    func testUndoDuringASaveIsProtectedUntilTheResultIsKnown() async throws {
        for fails in [false, true] {
            try await edited()
            let document = library.windows[0].document
            library.beforeSave = { [unowned self] in
                document.undoManager.undo()
                XCTAssertFalse(document.isDirty)
                await manual.advance(20, library.drafts)
                XCTAssertEqual(try offered(), [0.6, 1])
                if fails { throw WSSSaveError.externalConflict }
            }
            let saved = await document.save()
            XCTAssertEqual(saved, !fails)
            await now()
            await manual.advance(2, library.drafts)
            XCTAssertEqual(document.isDirty, !fails)
            XCTAssertEqual(try offered(), fails ? [0.6] : [0.6, 1])
            library.beforeSave = {}
            library.coordinator.shutdown()
            await library.coordinator.finishTermination()
            library.windows = []
            try FileManager.default.removeItem(at: box.drafts)
            try await library.fillAgain()
        }
    }

    func testUndoAndRedoToTheSavedState() async throws {
        try await edited()
        let document = library.windows[0].document
        let saved = await document.save()
        XCTAssertTrue(saved)
        await now()
        document.undoManager.undo()
        await manual.advance(2, library.drafts)
        XCTAssertEqual(try offered(), [0.6, 1])
        document.undoManager.redo()
        XCTAssertFalse(document.isDirty)
        await manual.advance(2, library.drafts)
        XCTAssertEqual(try offered(), [0.6])
    }

    func testFirstSaveCancelledFailedAndSuccessful() async throws {
        library.open(clock: manual.clock)
        await library.coordinator.newWallpaper()
        let document = library.windows[0].document
        try library.change(0.4)
        library.firstSaveName = nil
        var saved = await document.save()
        XCTAssertFalse(saved)
        await now()
        // Backed up at the beginning of the save already.
        XCTAssertEqual(try offered(), [0.4])
        library.firstSaveName = "New"
        library.beforeSave = { throw WSSSaveAsError.conflict }
        saved = await document.save()
        XCTAssertFalse(saved)
        await manual.advance(20, library.drafts)
        XCTAssertEqual(try offered(), [0.4])
        let session = document.state.sessionID
        library.beforeSave = {}
        library.afterSave = { [unowned self] in XCTAssertEqual(try offered(), [0.4]) }
        saved = await document.save()
        XCTAssertTrue(saved)
        XCTAssertNotEqual(document.state.sessionID, session)
        await now()
        XCTAssertEqual(try offered(), [])
        XCTAssertEqual(try box.store().draftIDs(), [])
        try library.change(0.3)
        await manual.advance(2, library.drafts)
        XCTAssertEqual(try offered(), [0.3])
    }

    func testSaveAsRemovesTheDraftOnlyAfterTheEditorTookTheCopyOver() async throws {
        try await edited()
        try library.change(0.7)
        let window = library.windows[0]
        let original = window.document
        // Cancelled, failed, and copied without a takeover.
        original.chooseSaveAsName = { _ in nil }
        var copied = await library.coordinator.saveAs(document: original)
        XCTAssertFalse(copied)
        original.chooseSaveAsName = { _ in "Copy" }
        library.beforeSave = { throw WSSSaveAsError.conflict }
        copied = await library.coordinator.saveAs(document: original)
        XCTAssertFalse(copied)
        library.beforeSave = {}
        window.failsToReplace = true
        copied = await library.coordinator.saveAs(document: original)
        XCTAssertFalse(copied)
        XCTAssertEqual(try library.store.load().count, 3)
        await now()
        await manual.advance(30, library.drafts)
        XCTAssertEqual(try offered(), [0.6, 0.7])

        window.failsToReplace = false
        window.willReplace = { [unowned self] in
            XCTAssertEqual(try? offered(), [0.6, 0.7])
        }
        copied = await library.coordinator.saveAs(document: original)
        XCTAssertTrue(copied)
        try await until { (try? offered()) == [0.6] }
        XCTAssertEqual(try library.saved(0), 1)
        // The copy has a draft of its own.
        try library.change(0.2)
        await manual.advance(2, library.drafts)
        XCTAssertEqual(try offered(), [0.2, 0.6])
    }

    // MARK: Closing

    func testClosingAnEditor() async throws {
        try await edited()
        // Cancelled.
        await library.windows[0].userCloses()
        await now()
        XCTAssertEqual(try offered(), [0.5, 0.6])
        // Discarded: recorded before the window closes.
        library.answers = [{ .discard }]
        let first = try await id(0)
        nonisolated(unsafe) var steps: [EditorDraftStep] = []
        step = { steps.append($0) }
        await library.windows[0].userCloses()
        XCTAssertEqual(steps.first, .discardMarked)
        try await until { (try? DraftOnDisk.read(box, first)) == DraftOnDisk.none }
        XCTAssertEqual(try offered(), [0.6])
        // Back at the saved state for less than two seconds.
        library.windows[1].document.undoManager.undo()
        await library.windows[1].userCloses()
        try await until { (try? box.store().draftIDs()) == [] }
        XCTAssertEqual(library.asked.count, 2)
    }

    func testClosingWithoutADecisionKeepsTheLatestState() async throws {
        try await edited()
        try library.change(0.7)
        library.windows[0].close()
        XCTAssertTrue(library.windows[0].document.closed)
        try await until { (try? offered()) == [0.6, 0.7] }
        try library.change(0.8, 1)
        library.coordinator.shutdown()
        try await until { (try? offered()) == [0.7, 0.8] }
    }

    func testRefusedQuitDoesNotTakeBackTheDecisionOfAClosingEditor() async throws {
        try await edited()
        let gate = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var entered = false
        step = {
            guard $0 == .discardMarked, !entered else { return }
            entered = true
            gate.wait()
        }
        library.answers = [{ .discard }]
        let closing = Task { await library.windows[0].userCloses() }
        try await until { entered }
        let approved = await library.coordinator.approveTermination()
        XCTAssertFalse(approved)
        gate.signal()
        await closing.value
        try await until { (try? box.store().draftIDs().count) == 1 }
        XCTAssertEqual(try offered(), [0.6])
    }

    func testRealWindowRecordsTheDiscard() async throws {
        try await edited()
        let document = library.windows[0].document
        let controller = WSSEditorWindowController(document: document) { [library] in
            library!.windows[0].close()
        }
        library.prepare(document)
        library.answers = [{ .cancel }, { .discard }]
        controller.window?.performClose(nil)
        try await until { library.asked.count == 1 && !document.isResolvingClose }
        XCTAssertEqual(try offered(), [0.5, 0.6])
        controller.window?.performClose(nil)
        try await until { document.closed }
        try await until { (try? box.store().draftIDs().count) == 1 }
        XCTAssertEqual(try offered(), [0.6])
    }

    // MARK: Quitting

    func testQuitWithSeveralEditors() async throws {
        try await edited()
        let coordinator = library.coordinator!
        // First editor discarded, second question open.
        var second: CheckedContinuation<WSSEditorDocument.CloseChoice, Never>?
        library.answers = [{ .discard }, { await withCheckedContinuation { second = $0 } }]
        let quit = Task { await coordinator.approveTermination() }
        try await until { second != nil }
        let first = try XCTUnwrap(library.windows.firstIndex { $0.document === library.asked[0] })
        let marked = try await id(first)
        XCTAssertEqual(try DraftOnDisk.read(box, marked), .discarded)
        XCTAssertEqual(try offered(), [first == 0 ? 0.6 : 0.5])
        XCTAssertEqual(library.drafts[first].status.draft, .none)
        // A restart at this moment removes only the discarded one.
        second?.resume(returning: .cancel)
        let approved = await quit.value
        XCTAssertFalse(approved)
        await library.settle()
        // Without moving the clock.
        XCTAssertEqual(try offered(), [0.5, 0.6])
        XCTAssertEqual(library.drafts.map(\.status.draft), [.current, .current])
        // The backups go on.
        try library.change(0.3, first)
        await manual.advance(2, library.drafts)
        XCTAssertTrue(try offered().contains(0.3))

        library.answers = [{ .discard }, { .discard }]
        let again = await coordinator.approveTermination()
        XCTAssertTrue(again)
        XCTAssertEqual(try offered(), [])
        await coordinator.finishTermination()
        XCTAssertEqual(try box.store().draftIDs(), [])
    }

    func testCancelledQuitStoresWhatTheDraftDidNotHaveYet() async throws {
        try await edited()
        try library.change(0.31, 0)
        try library.change(0.32, 1)
        library.answers = [{ .discard }, { .cancel }]
        let approved = await library.coordinator.approveTermination()
        XCTAssertFalse(approved)
        await now()
        XCTAssertEqual(try offered(), [0.31, 0.32])
    }

    func testFullVolumeAfterADiscardShowsThatThereIsNoDraft() async throws {
        try await edited(refusesDiscardRename: true)
        nonisolated(unsafe) var full = true
        step = {
            if full, $0 == .manifestPartlyWritten {
                throw EditorDraftError.storage(step: "write", code: ENOSPC)
            }
        }
        library.answers = [{ .discard }, { .cancel }]
        let approved = await library.coordinator.approveTermination()
        XCTAssertFalse(approved)
        await library.settle()
        let first = try XCTUnwrap(library.windows.firstIndex { $0.document === library.asked[0] })
        XCTAssertEqual(try offered().count, 1)
        XCTAssertEqual(
            library.drafts[first].status,
            EditorDraftStatus(draft: .none, error: .storage(step: "write", code: ENOSPC)))
        XCTAssertEqual(library.drafts[1 - first].status, EditorDraftStatus(draft: .current))
        // Tried again without a further change.
        full = false
        await manual.advance(10, library.drafts)
        XCTAssertEqual(try offered(), [0.5, 0.6])
        XCTAssertEqual(library.drafts[first].status, EditorDraftStatus(draft: .current))
    }

    func testFailedBackupIsReportedAsOutdated() async throws {
        try await edited()
        step = { _ in throw EditorDraftError.storage(step: "write", code: EIO) }
        try library.change(0.7)
        XCTAssertEqual(library.drafts[0].status, EditorDraftStatus(draft: .outdated))
        await manual.advance(2, library.drafts)
        XCTAssertEqual(
            library.drafts[0].status,
            EditorDraftStatus(draft: .outdated, error: .storage(step: "write", code: EIO)))
        XCTAssertEqual(try offered(), [0.5, 0.6])
    }

    func testBackupAtTheBeginningOfAQuitIsNotWaitedFor() async throws {
        try await edited()
        let gate = DispatchSemaphore(value: 0)
        step = { if $0 == .manifestFlushed { gate.wait() } }
        try library.change(0.7)
        let start = ContinuousClock.now
        library.coordinator.backUpDraftsNow()
        XCTAssertLessThan(ContinuousClock.now - start, .milliseconds(500))
        // The question appears while the backup is still running.
        var question: CheckedContinuation<WSSEditorDocument.CloseChoice, Never>?
        library.answers = [{ await withCheckedContinuation { question = $0 } }]
        let coordinator = library.coordinator!
        let quit = Task { await coordinator.approveTermination() }
        try await until { question != nil }
        XCTAssertEqual(try offered(), [0.5, 0.6])
        step = { _ in }
        gate.signal()
        try await until { (try? offered()) == [0.6, 0.7] }
        question?.resume(returning: .cancel)
        _ = await quit.value
        // The delegate starts it before anything can suspend.
        let app = try String(
            contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("../../Sources/Wupsy/App.swift").standardizedFileURL,
            encoding: .utf8)
        let body = try XCTUnwrap(
            app.components(separatedBy: "func applicationShouldTerminate(").last)
        let backup = try XCTUnwrap(body.range(of: "backUpDraftsNow()"))
        XCTAssertLessThan(
            backup.lowerBound, try XCTUnwrap(body.range(of: "guard !deciding")).lowerBound)
    }

    func testLongCopyGivesWayToTheDecision() async throws {
        try await edited(clones: false)
        let generation = try await WSSImageImporter().normalize(
            WSSImageImportTests().image(width: 16, height: 8), extension: "png")
        try await library.windows[0].document.installImage(generation)
        let first = try await id(0)
        let gate = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var entered = false
        nonisolated(unsafe) var steps: [EditorDraftStep] = []
        step = {
            steps.append($0)
            guard $0 == .resourcePartlyCopied, !entered else { return }
            entered = true
            gate.wait()
        }
        library.coordinator.backUpDraftsNow()
        try await until { entered }
        library.answers = [{ .discard }]
        let closing = Task { await library.windows[0].userCloses() }
        try await until { !library.asked.isEmpty }
        for _ in 0..<50 { await Task.yield() }
        gate.signal()
        await closing.value
        try await until { (try? DraftOnDisk.read(box, first)) == DraftOnDisk.none }
        try await until { (try? box.store().draftIDs().count) == 1 }
        // Given up: nothing of the outdated state was published.
        XCTAssertFalse(steps.contains(.manifestPublished))
        XCTAssertEqual(try offered(), [0.6])
    }

    func testVolumeThatDoesNotAnswerDoesNotHoldUpTheQuit() async throws {
        try await edited(wait: .milliseconds(150))
        let gate = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var entered = false
        step = {
            guard $0 == .manifestFlushed else { return }
            entered = true
            gate.wait()
        }
        defer {
            step = { _ in }
            gate.signal()
        }
        try library.change(0.7)
        library.coordinator.backUpDraftsNow()
        try await until { entered }
        library.answers = [{ .discard }, { .discard }]
        let start = ContinuousClock.now
        let approved = await library.coordinator.approveTermination()
        XCTAssertTrue(approved)
        await library.coordinator.finishTermination()
        let time = ContinuousClock.now - start
        XCTAssertGreaterThan(time, .milliseconds(150))
        XCTAssertLessThan(time, .seconds(2))
    }

    func testOutdatedBackupNeverBringsARemovedDraftBack() async throws {
        try await edited()
        let gate = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var entered = false
        step = {
            guard $0 == .manifestPartlyWritten, !entered else { return }
            entered = true
            gate.wait()
        }
        try library.change(0.7)
        library.coordinator.backUpDraftsNow()
        try await until { entered }
        let saved = await library.windows[0].document.save()
        XCTAssertTrue(saved)
        gate.signal()
        await now()
        await now()
        XCTAssertEqual(try offered(), [0.6])
        await manual.advance(60, library.drafts)
        XCTAssertEqual(try offered(), [0.6])
    }

    // MARK: Maintenance and updates

    func testRestoreCancelledAndApproved() async throws {
        try await edited()
        let coordinator = library.coordinator!
        let job = try library.maintenance.reserve(.restore)
        defer { job.finish() }
        try library.maintenance.freeze()
        library.answers = [{ .discard }, { .cancel }]
        var result = await coordinator.resolveAndCloseAllForMaintenance()
        XCTAssertEqual(result, .cancelled)
        await library.settle()
        XCTAssertEqual(try offered(), [0.5, 0.6])
        // Decided, but the restore was withdrawn at its last moment.
        library.answers = [{ .discard }, { .discard }]
        result = await coordinator.resolveAndCloseAllForMaintenance { false }
        XCTAssertEqual(result, .cancelled)
        await library.settle()
        XCTAssertEqual(try offered(), [0.5, 0.6])
        library.answers = [{ .discard }, { .save }]
        result = await coordinator.resolveAndCloseAllForMaintenance()
        XCTAssertEqual(result, .approved)
        // Finished before the library is replaced.
        XCTAssertEqual(try box.store().draftIDs(), [])
    }

    private func update(_ engine: FakeEngine) throws -> UpdateInstallCoordinator {
        let installed = try UpdateBuild(version: ReleaseVersion("0.11.0"), build: 8)
        let editors = library.coordinator!
        return UpdateInstallCoordinator(
            engine: engine,
            environment: .init(
                installed: { installed }, appURL: URL(fileURLWithPath: "/Test/Wupsy.app"),
                locationProblem: { nil }, resolveEditors: { await editors.approveChanges() },
                editorsAreUnchanged: { editors.isUnchanged(since: $0) },
                runBackup: { .cancelled }, cancelBackup: {}, dialogIsOpen: { false }),
            maintenance: library.maintenance,
            attempts: UpdateInstallAttemptStore(
                domain: box.root.appendingPathComponent("attempt").path),
            limits: .init(
                session: .milliseconds(150), preparation: .milliseconds(400),
                approved: .milliseconds(150), poll: .milliseconds(2)))
    }
    private func prepareUpdate(_ updates: UpdateInstallCoordinator, _ engine: FakeEngine)
        async throws
    {
        library.answers = [{ .discard }, { .discard }]
        updates.start()
        engine.send(
            .found(try UpdateBuild(version: ReleaseVersion("0.12.0"), build: 9), .none))
        updates.choose(.install)
        try await until { updates.state == .downloading }
    }
    private func quit(_ updates: UpdateInstallCoordinator) async -> Bool {
        await WupsyDelegate.resolveTermination(
            editors: library.coordinator, restore: nil, updates: nil, install: updates,
            maintenance: library.maintenance)
    }

    func testPreparedUpdateKeepsTheDraftsUntilWupsyQuits() async throws {
        try await edited()
        let engine = FakeEngine()
        let updates = try update(engine)
        try await prepareUpdate(updates, engine)
        await now()
        XCTAssertEqual(library.asked.count, 2)
        XCTAssertEqual(try offered(), [0.5, 0.6])
        // Withdrawn: nothing has happened to the drafts, and they go on.
        updates.cancel()
        try await until { updates.state == .idle }
        XCTAssertEqual(try offered(), [0.5, 0.6])
        try library.change(0.4)
        await manual.advance(2, library.drafts)
        XCTAssertEqual(try offered(), [0.4, 0.6])

        try await prepareUpdate(updates, engine)
        engine.send(.ready)
        XCTAssertEqual(updates.state, .approved)
        await now()
        XCTAssertEqual(try offered(), [0.4, 0.6])
        XCTAssertEqual(library.asked.count, 4)
        // The quit for the installation makes the answers final without asking again.
        let approved = await quit(updates)
        XCTAssertTrue(approved)
        XCTAssertEqual(library.asked.count, 4)
        XCTAssertEqual(try box.store().draftIDs(), [])
        // The new version starts without anything to offer.
        XCTAssertEqual(try box.store().removeLeftovers(), [])
    }

    func testInstallerLostDuringTheQuitBringsTheDraftsBack() async throws {
        try await edited()
        let engine = FakeEngine()
        let updates = try update(engine)
        try await prepareUpdate(updates, engine)
        engine.send(.ready)
        try library.change(0.4)
        library.answers = [
            { [unowned self] in
                // The other editor may be marked by its earlier answer already.
                XCTAssertFalse(try! offered().isEmpty)
                engine.send(.failed(.installerLost))
                return .discard
            }
        ]
        let approved = await quit(updates)
        XCTAssertFalse(approved)
        await library.settle()
        XCTAssertFalse(library.windows[0].document.closed)
        XCTAssertEqual(try offered(), [0.4, 0.6])
        XCTAssertEqual(library.drafts.map(\.status.draft), [.current, .current])
        try await until { updates.state == .idle }
    }

    func testCancelledUpdateDecisionKeepsTheDrafts() async throws {
        try await edited()
        library.answers = [{ .discard }, { .cancel }]
        let approval = await library.coordinator.approveChanges()
        XCTAssertNil(approval)
        await now()
        XCTAssertEqual(try offered(), [0.5, 0.6])
        // An end without questions must not take the earlier answer for a decision.
        library.answers = [{ .discard }, { .discard }]
        let second = await library.coordinator.approveChanges()
        XCTAssertNotNil(second)
        library.coordinator.shutdown()
        for _ in 0..<50 { try await Task.sleep(for: .milliseconds(2)) }
        XCTAssertEqual(try offered(), [0.5, 0.6])
    }
}

extension DraftLibrary {
    /// Starts again with two unchanged wallpapers.
    func fillAgain() async throws {
        for name in ["library.json", "Wallpapers"] {
            let url = box.root.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
        }
        try await fill()
    }
}
