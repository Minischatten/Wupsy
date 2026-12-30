import AppKit
import Combine
import XCTest

@testable import Wupsy

/// Behaves like the studied installer: answers arrive later, a prepared update cannot be
/// cancelled while it is being unpacked, and helpers end some time after the withdrawal.
@MainActor final class FakeEngine: UpdateEngine {
    var onEvent: ((UUID, UpdateEngineEvent) -> Void)?
    var isIdle = true
    var installerIsActive = false
    var installerHasOwnRights = true
    var calls: [String] = []
    /// Withdrawal requests that never take effect.
    var stuck = false
    private(set) var operation: UUID?

    func send(_ event: UpdateEngineEvent, for id: UUID? = nil) {
        guard let id = id ?? operation else { return }
        if event == .ready { installerIsActive = true }
        if case .failed = event, id == operation { end() }
        if event == .upToDate { end() }
        onEvent?(id, event)
    }
    func end() {
        isIdle = true
        installerIsActive = false
    }
    private func withdraw(_ call: String) {
        calls.append(call)
        guard !stuck else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(5))
            end()
        }
    }
    func search(_ operation: UUID) {
        calls.append("search")
        self.operation = operation
        isIdle = false
    }
    func download() { calls.append("download") }
    func approve() { calls.append("approve") }
    func cancelSearch() { withdraw("cancelSearch") }
    func dismissOffer() { withdraw("dismissOffer") }
    func cancelDownload() { withdraw("cancelDownload") }
    func withdrawPrepared() { withdraw("withdrawPrepared") }
    func withdrawApproved() { withdraw("withdrawApproved") }
}

@MainActor private final class UpdateTestWindow: WSSEditorWindow {
    let callback: () -> Void
    init(_ callback: @escaping () -> Void) { self.callback = callback }
    func focus() {}
    func close() { callback() }
}

@MainActor final class UpdateInstallCoordinatorTests: XCTestCase {
    typealias State = UpdateInstallCoordinator.State
    private struct Broken: Error {}
    private let address = WSSEffectAddress(layerIndex: 0, effectIndex: 0)
    private var engine: FakeEngine!
    private var maintenance: MaintenanceCoordinator!
    private var editors: WSSEditorCoordinator!
    private var documents: [WSSEditorDocument] = []
    private var updates: UpdateInstallCoordinator!
    private var attempts: UpdateInstallAttemptStore!
    private var folder: URL!
    private var transitions: [(State, State)] = []
    private var observation: AnyCancellable?
    private var helper: WSSEditorProjectTests?
    // Answers of the replaced parts.
    private var backup: () async -> LibraryBackupResult = { .cancelled }
    private var backupCancelled: () -> Void = {}
    private var dialogOpen = false
    private var problem: UpdateInstallLocation.Problem?
    private var questions = 0
    private var answer: () async -> WSSEditorDocument.CloseChoice = { .cancel }

    private func build(_ version: String, _ build: UInt64) throws -> UpdateBuild {
        try UpdateBuild(version: ReleaseVersion(version), build: build)
    }
    override func setUp() async throws {
        engine = FakeEngine()
        maintenance = MaintenanceCoordinator()
        // A path as the domain keeps the file out of the user's preferences.
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(
            "WupsyUpdateInstall-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        attempts = UpdateInstallAttemptStore(domain: folder.appendingPathComponent("a").path)
        editors = WSSEditorCoordinator(maintenance: maintenance, lookup: { _ in throw Broken() })
        updates = try coordinator()
    }
    override func tearDown() async throws {
        editors.shutdown()
        for document in documents { document.close() }
        documents = []
        attempts.synchronizeDomain = { _ in true }
        try attempts.clear()
        try FileManager.default.removeItem(at: folder)
        try helper?.tearDownWithError()
        helper = nil
        observation = nil
        updates = nil
        for (from, to) in transitions {
            XCTAssertTrue(from.successors.contains(to), "\(from) -> \(to)")
        }
        transitions = []
    }
    private func coordinator() throws -> UpdateInstallCoordinator {
        let installed = try build("0.11.0", 8)
        let result = UpdateInstallCoordinator(
            engine: engine,
            environment: .init(
                installed: { installed }, appURL: URL(fileURLWithPath: "/Test/Wupsy.app"),
                locationProblem: { [unowned self] in problem },
                resolveEditors: { [unowned self] in await editors.approveChanges() },
                editorsAreUnchanged: { [unowned self] in editors.isUnchanged(since: $0) },
                runBackup: { [unowned self] in await backup() },
                cancelBackup: { [unowned self] in backupCancelled() },
                dialogIsOpen: { [unowned self] in dialogOpen }),
            maintenance: maintenance,
            attempts: attempts,
            limits: .init(
                session: .milliseconds(150), preparation: .milliseconds(400),
                approved: .milliseconds(150), poll: .milliseconds(2)))
        var last = State.idle
        transitions = []
        observation = result.$state.dropFirst().sink { [unowned self] in
            transitions.append((last, $0))
            last = $0
        }
        return result
    }
    private func wait(
        _ state: State, file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        for _ in 0..<1500 {
            if updates.state == state { return }
            try await Task.sleep(for: .milliseconds(2))
        }
        XCTFail("Still \(updates.state), not \(state)", file: file, line: line)
        throw Broken()
    }
    /// Two open editors with unsaved changes, or as many as given.
    private func openEditors(_ count: Int = 2) async throws {
        let (helper, project) = try await WSSEditorEditingTests().fixture()
        self.helper = helper
        editors.shutdown()
        var wallpapers: [UUID: Wallpaper] = [:]
        for _ in 0..<count + 1 {
            var wallpaper = project.handle.wallpaper
            wallpaper.id = UUID()
            wallpapers[wallpaper.id] = wallpaper
        }
        editors = WSSEditorCoordinator(
            maintenance: maintenance, lookup: { try XCTUnwrap(wallpapers[$0]) },
            save: {
                WSSSaveReceipt(
                    snapshot: $0, diskBasis: $0.diskBasis, outcome: .committed(warnings: []))
            }, load: { _ in project },
            makeWindow: { [unowned self] document, close in
                documents.append(document)
                document.chooseClose = { [unowned self] in
                    questions += 1
                    return await answer()
                }
                return UpdateTestWindow(close)
            })
        unopened = Array(wallpapers.keys)
        for _ in 0..<count { try await openAnother() }
        for document in documents { try edit(document, 20) }
    }
    private var unopened: [UUID] = []
    private func openAnother() async throws {
        try await editors.open(wallpaperID: unopened.removeLast())
    }
    private func edit(_ document: WSSEditorDocument, _ value: Float) throws {
        try document.setParameter(.rippleAmplitude, at: address, value: value)
    }
    private func manifest(_ completeness: String) -> LibraryBackupManifest {
        LibraryBackupManifest(
            createdAt: Date(), appVersion: nil, appBuild: nil, completeness: completeness,
            notes: [], wallpapers: [], playlistIDs: [], recovery: [], files: [], fileCount: 1,
            totalLogicalSize: 0)
    }
    private func result(_ completeness: String) -> LibraryBackupResult {
        .init(published: manifest(completeness), at: URL(fileURLWithPath: "/Test/a.wssbackup"))
    }

    private var incomplete: LibraryBackupResult { result("incomplete") }

    /// Brings a new coordinator into a state on the regular way.
    private func reach(_ state: State) async throws {
        if state == .idle { return }
        updates.start()
        if state == .searching { return }
        engine.send(.found(try build("0.12.0", 9)))
        switch state {
        case .offered: return
        case .resolvingEditors:
            if documents.isEmpty { try await openEditors(1) }
            answer = {
                try? await Task.sleep(for: .milliseconds(60))
                return .cancel
            }
            updates.choose(.install)
            while questions == 0 { await Task.yield() }
            return
        case .backingUp:
            var cancelled = false
            backupCancelled = { cancelled = true }
            backup = {
                while !cancelled { try? await Task.sleep(for: .milliseconds(2)) }
                return .cancelled
            }
            updates.choose(.backUpAndInstall)
            try await wait(.backingUp)
            return
        case .confirmingIncompleteBackup:
            let incomplete = incomplete
            backup = { incomplete }
            updates.choose(.backUpAndInstall)
            try await wait(.confirmingIncompleteBackup)
            await Task.yield()
            return
        default: break
        }
        updates.choose(.install)
        try await wait(.downloading)
        if state == .downloading { return }
        engine.send(.preparing)
        if state == .preparing { return }
        if state == .withdrawing || state == .unconfirmed {
            engine.stuck = true
            engine.send(.ready)
            XCTAssertEqual(updates.state, .approved)
            updates.cancel()
            if state == .unconfirmed { try await wait(.unconfirmed) }
            return
        }
        engine.send(.ready)
    }
    private func assertWithdrawn(
        _ message: String = "", file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(updates.state, .idle, message, file: file, line: line)
        XCTAssertTrue(engine.isIdle, message, file: file, line: line)
        XCTAssertNil(attempts.load(), message, file: file, line: line)
        XCTAssertNil(updates.offer, message, file: file, line: line)
        XCTAssertNil(updates.editorApproval, message, file: file, line: line)
        XCTAssertFalse(maintenance.updating, message, file: file, line: line)
        XCTAssertFalse(maintenance.jobIsActive, message, file: file, line: line)
    }
    private func quit() async -> Bool {
        await WupsyDelegate.resolveTermination(
            editors: editors, restore: nil, updates: nil, install: updates,
            maintenance: maintenance)
    }

    // MARK: Regular way

    func testUpdateWithBackupRunsThroughAllStatesAndQuits() async throws {
        let complete = result("complete")
        backup = { [unowned self] in
            XCTAssertFalse(maintenance.updating, "The backup needs the job for itself.")
            return complete
        }
        updates.start()
        let target = try build("0.12.0", 9)
        engine.send(.found(target))
        XCTAssertEqual(updates.offer, target)
        updates.choose(.backUpAndInstall)
        try await wait(.downloading)
        XCTAssertEqual(maintenance.state, .normal)
        XCTAssertTrue(maintenance.updating)
        XCTAssertEqual(attempts.load()?.stage, .begun)
        engine.send(.progress(0.5))
        XCTAssertEqual(updates.progress, 0.5)
        engine.send(.preparing)
        engine.send(.ready)
        // Approved without another step: no window for F1c and F6 but this call.
        XCTAssertEqual(updates.state, .approved)
        XCTAssertEqual(attempts.load()?.stage, .approved)
        XCTAssertEqual(engine.calls, ["search", "download", "approve"])
        XCTAssertEqual(
            transitions.map(\.1),
            [
                .searching, .offered, .resolvingEditors, .backingUp, .downloading, .preparing,
                .finalCheck, .approved,
            ])
        let approved = await quit()
        XCTAssertTrue(approved)
        XCTAssertEqual(attempts.load()?.stage, .approved, "Assessed at the next launch.")
        XCTAssertEqual(engine.calls.last, "approve")
    }
    func testOnlyNewerVersionAndBuildAreOffered() async throws {
        for (version, number) in [("0.11.0", 8), ("0.12.0", 8), ("0.11.0", 9), ("0.10.0", 7)] {
            updates.start()
            engine.send(.found(try build(version, UInt64(number))))
            try await wait(.idle)
            guard case .upToDate? = updates.notice else { return XCTFail("\(version)") }
            assertWithdrawn(version)
        }
        updates.start()
        engine.send(.upToDate)
        try await wait(.idle)
        guard case .upToDate? = updates.notice else { return XCTFail("not up to date") }
        XCTAssertEqual(engine.calls.last, "search", "Nothing is left to withdraw.")
    }
    func testTransitionTable() {
        for state in State.allCases {
            XCTAssertFalse(state.successors.isEmpty)
            XCTAssertFalse(state.successors.contains(state))
            // Every active state can be withdrawn; only the final check may approve.
            XCTAssertEqual(
                state.successors.contains(.withdrawing), state != .idle && state != .withdrawing)
            XCTAssertEqual(state.successors.contains(.approved), state == .finalCheck)
            XCTAssertEqual(state.successors.contains(.idle), state == .withdrawing)
        }
    }

    // MARK: Cancel and quit in every state

    private let withdrawalCalls: [State: String] = [
        .searching: "cancelSearch", .offered: "dismissOffer", .resolvingEditors: "dismissOffer",
        .backingUp: "dismissOffer", .confirmingIncompleteBackup: "dismissOffer",
        .downloading: "cancelDownload", .approved: "withdrawApproved",
    ]
    /// `finalCheck` never outlasts one call, so nothing can happen in it.
    private var observable: [State] { State.allCases.filter { $0 != .finalCheck } }

    private func restart() async throws {
        engine = FakeEngine()
        questions = 0
        answer = { .discard }
        updates = try coordinator()
    }
    func testCancelInEveryState() async throws {
        for state in observable where ![.idle, .withdrawing, .unconfirmed].contains(state) {
            try await restart()
            try await reach(state)
            XCTAssertEqual(updates.state, state)
            updates.cancel()
            updates.cancel()
            XCTAssertEqual(updates.state, .withdrawing)
            if state == .preparing {
                try await Task.sleep(for: .milliseconds(20))
                XCTAssertEqual(updates.state, .withdrawing, "Waits for the unpacking.")
                engine.send(.ready)
                XCTAssertEqual(engine.calls.last, "withdrawPrepared")
            } else {
                XCTAssertEqual(engine.calls.last, withdrawalCalls[state], "\(state)")
            }
            try await wait(.idle)
            assertWithdrawn("\(state)")
            guard case .cancelled? = updates.notice else { return XCTFail("\(state)") }
            XCTAssertEqual(engine.calls.contains("approve"), state == .approved)
            // A new search is possible at once.
            updates.start()
            XCTAssertEqual(updates.state, .searching)
            updates.cancel()
            try await wait(.idle)
        }
    }
    func testQuitInEveryState() async throws {
        for state in observable where ![.withdrawing, .unconfirmed].contains(state) {
            try await restart()
            try await reach(state)
            // After the withdrawal an open editor is asked about in the usual way.
            if state == .resolvingEditors {
                answer = { [unowned self] in
                    if questions == 1 {
                        try? await Task.sleep(for: .milliseconds(40))
                        return .cancel
                    }
                    return .discard
                }
            }
            if state == .preparing {
                Task {
                    try? await Task.sleep(for: .milliseconds(20))
                    self.engine.send(.ready)
                }
            }
            let approved = await quit()
            XCTAssertTrue(approved, "\(state)")
            if state == .approved {
                XCTAssertEqual(updates.state, .approved)
                XCTAssertEqual(engine.calls.last, "approve")
                try attempts.clear()
            } else {
                assertWithdrawn("\(state)")
                XCTAssertFalse(engine.calls.contains("approve"), "\(state)")
            }
            updates.start()
            XCTAssertNotEqual(updates.state, .searching, "Nothing starts while quitting.")
            editors = WSSEditorCoordinator(
                maintenance: maintenance, lookup: { _ in throw Broken() })
            for document in documents { document.close() }
            documents = []
            try helper?.tearDownWithError()
            helper = nil
            maintenance = MaintenanceCoordinator()
        }
    }
    func testQuitWhileACancelledDownloadIsWithdrawnWaitsForIt() async throws {
        try await reach(.downloading)
        engine.stuck = true
        updates.cancel()
        Task {
            try? await Task.sleep(for: .milliseconds(30))
            self.engine.end()
        }
        let approved = await quit()
        XCTAssertTrue(approved)
        assertWithdrawn()
    }
    /// The installer may have asked for the quit just before the user cancelled.
    func testQuitWhileAnApprovedUpdateIsWithdrawnIsRefused() async throws {
        try await reach(.approved)
        updates.cancel()
        let approved = await quit()
        XCTAssertFalse(approved)
        assertWithdrawn()
        let later = await quit()
        XCTAssertTrue(later)
    }

    // MARK: Backup

    func testEveryBackupResult() async throws {
        let cases: [(LibraryBackupResult, String?)] = [
            (result("complete"), nil), (.cancelled, "cancelled"),
            (.failed(.archive, Broken()), "backupFailed"),
            (.unavailable(MaintenanceError.jobActive), "backupUnavailable"),
        ]
        for (value, reason) in cases {
            try await restart()
            try await reach(.offered)
            backup = { value }
            updates.choose(.backUpAndInstall)
            guard let reason else {
                try await wait(.downloading)
                updates.cancel()
                try await wait(.idle)
                continue
            }
            try await wait(.idle)
            assertWithdrawn(reason)
            XCTAssertTrue(updates.notice.map { "\($0)" }?.hasPrefix(reason) == true, reason)
            XCTAssertFalse(engine.calls.contains("download"), reason)
        }
    }
    func testIncompleteBackupNeedsConsent() async throws {
        for accepted in [false, true] {
            try await restart()
            try await reach(.confirmingIncompleteBackup)
            XCTAssertFalse(engine.calls.contains("download"))
            updates.confirmIncompleteBackup(accepted)
            try await wait(accepted ? .downloading : .idle)
            if accepted {
                updates.cancel()
                try await wait(.idle)
            } else {
                assertWithdrawn()
                guard case .incompleteBackupDeclined? = updates.notice else {
                    return XCTFail("wrong reason")
                }
            }
        }
    }
    /// The real backup: a cancelled task would not end it, `cancel()` does, even if the
    /// update is cancelled before the backup has begun.
    func testCancelReachesTheRealBackup() async throws {
        let fixture = LibraryBackupTests()
        try fixture.setUpWithError()
        defer { try? fixture.tearDownWithError() }
        try fixture.save([fixture.media()])
        let library = Library(
            maintenance: maintenance, storage: fixture.storage, defaults: fixture.defaults,
            restoreOnLaunch: false)
        defer { library.stop() }
        let target = fixture.root.appendingPathComponent("update.wssbackup")
        let real = LibraryBackupCoordinator(
            maintenance: maintenance, chooseDestination: { target },
            perform: {
                try await LibraryBackupCoordinator.perform(
                    storage: $0, destination: $1, preferences: $2, release: $3, progress: $4,
                    checkpoint: { if $0 == .archive { Thread.sleep(forTimeInterval: 0.1) } })
            })
        backup = { await real.run(library: library) }
        backupCancelled = { real.cancel() }
        for early in [true, false] {
            try await restart()
            try await reach(.offered)
            updates.choose(.backUpAndInstall)
            try await wait(.backingUp)
            while !early, !real.running { try await Task.sleep(for: .milliseconds(1)) }
            updates.cancel()
            try await wait(.idle)
            XCTAssertFalse(real.running)
            XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
            assertWithdrawn()
        }
        try await reach(.offered)
        updates.choose(.backUpAndInstall)
        try await wait(.downloading)
        updates.cancel()
        try await wait(.idle)
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: target.path), "The backup is always kept.")
    }

    // MARK: Editors

    func testDecisionForSeveralEditorsIsNotAskedAgain() async throws {
        try await openEditors()
        answer = { .discard }
        try await reach(.approved)
        XCTAssertEqual(updates.state, .approved)
        XCTAssertEqual(questions, 2)
        XCTAssertTrue(documents.allSatisfy(\.isDirty))
        let approved = await quit()
        XCTAssertTrue(approved)
        XCTAssertEqual(questions, 2, "Unchanged editors are not asked again.")
    }
    func testCancelInOneOfSeveralEditorsEndsTheUpdate() async throws {
        try await openEditors()
        answer = { [unowned self] in questions == 1 ? .discard : .cancel }
        try await reach(.offered)
        updates.choose(.install)
        try await wait(.idle)
        XCTAssertEqual(questions, 2)
        guard case .editorsCancelled? = updates.notice else { return XCTFail("wrong reason") }
        assertWithdrawn()
        XCTAssertTrue(documents.allSatisfy { !$0.closed && !$0.interactionLocked && $0.isDirty })
        XCTAssertFalse(engine.calls.contains("download"))
    }
    /// The withdrawal comes first; no question is asked while an update is prepared.
    func testEditsAfterTheDecisionWithdrawThePreparedUpdate() async throws {
        try await openEditors()
        answer = { .discard }
        try await reach(.downloading)
        try edit(documents[1], 30)
        engine.send(.preparing)
        engine.send(.ready)
        XCTAssertEqual(updates.state, .withdrawing)
        XCTAssertEqual(engine.calls.last, "withdrawPrepared")
        XCTAssertEqual(questions, 2)
        try await wait(.idle)
        guard case .conditionsChanged? = updates.notice else { return XCTFail("wrong reason") }
        XCTAssertFalse(engine.calls.contains("approve"))
        XCTAssertEqual(questions, 2)
        assertWithdrawn()
        // The next attempt asks before the download again.
        try await reach(.downloading)
        XCTAssertEqual(questions, 4)
    }
    func testNewEditorsOnlyMatterWithChanges() async throws {
        for changed in [false, true] {
            try await openEditors(1)
            try await restart()
            answer = { .discard }
            try await reach(.downloading)
            try await openAnother()
            if changed { try edit(try XCTUnwrap(documents.last), 30) }
            engine.send(.ready)
            XCTAssertEqual(updates.state, changed ? .withdrawing : .approved)
            updates.cancel()
            try await wait(.idle)
            documents = []
            try helper?.tearDownWithError()
            helper = nil
        }
    }
    func testInputDraftAndOpenDialogWithdraw() async throws {
        try await openEditors(1)
        answer = { .discard }
        for draft in [true, false] {
            try await restart()
            documents[0].hasInputDraft = nil
            dialogOpen = false
            try await reach(.preparing)
            if draft { documents[0].hasInputDraft = { true } } else { dialogOpen = true }
            engine.send(.ready)
            XCTAssertEqual(updates.state, .withdrawing)
            try await wait(.idle)
            guard case .conditionsChanged? = updates.notice else { return XCTFail("\(draft)") }
        }
    }
    func testEditsDuringTheBackupAreClarifiedBeforeTheDownload() async throws {
        try await openEditors()
        answer = { .discard }
        let complete = result("complete")
        backup = { [unowned self] in
            try? edit(documents[0], 40)
            return complete
        }
        try await reach(.offered)
        updates.choose(.backUpAndInstall)
        try await wait(.downloading)
        XCTAssertEqual(questions, 4)
        engine.send(.ready)
        XCTAssertEqual(updates.state, .approved)
    }
    func testEditsAfterTheApprovalAreAskedWhenQuitting() async throws {
        try await openEditors()
        answer = { .discard }
        try await reach(.approved)
        try edit(documents[0], 50)
        answer = { .cancel }
        let refused = await quit()
        XCTAssertFalse(refused)
        XCTAssertEqual(questions, 3, "Only the changed editor.")
        XCTAssertEqual(engine.calls.last, "withdrawApproved")
        XCTAssertEqual(updates.state, .withdrawing)
        try await wait(.idle)
        guard case .quitRefused? = updates.notice else { return XCTFail("wrong reason") }
        assertWithdrawn()
        answer = { .discard }
        let later = await quit()
        XCTAssertTrue(later)
        XCTAssertEqual(engine.calls.last, "withdrawApproved", "Nothing is left to install.")
    }

    // MARK: Failures

    func testFailureInEveryStateEndsTheOperation() async throws {
        for state: State in [
            .searching, .offered, .resolvingEditors, .backingUp, .confirmingIncompleteBackup,
            .downloading, .preparing, .approved,
        ] {
            try await restart()
            try await reach(state)
            engine.send(.failed(.network))
            XCTAssertEqual(updates.state, .withdrawing)
            try await wait(.idle)
            guard case .failed(.network)? = updates.notice else { return XCTFail("\(state)") }
            assertWithdrawn("\(state)")
        }
    }
    /// F3c: saving must not end the app when no installer is left to reopen it.
    func testInstallerLostDuringTheQuitQuestionKeepsTheAppOpen() async throws {
        try await openEditors(1)
        answer = { .discard }
        try await reach(.approved)
        try edit(documents[0], 60)
        answer = { [unowned self] in
            engine.send(.failed(.installerLost))
            return .save
        }
        let approved = await quit()
        XCTAssertFalse(approved)
        XCTAssertFalse(documents[0].closed)
        XCTAssertFalse(documents[0].isDirty, "The save itself is kept.")
        try await wait(.idle)
        guard case .failed(.installerLost)? = updates.notice else {
            return XCTFail("wrong reason")
        }
        assertWithdrawn()
        let later = await quit()
        XCTAssertTrue(later)
    }
    func testInstallerWithoutProvenOwnRightsIsWithdrawnAndNotApproved() async throws {
        try await reach(.preparing)
        engine.installerHasOwnRights = false
        engine.send(.ready)
        XCTAssertEqual(updates.state, .withdrawing)
        XCTAssertEqual(engine.calls.last, "withdrawPrepared")
        try await wait(.idle)
        XCTAssertFalse(engine.calls.contains("approve"))
        guard case .failed(.installerRights)? = updates.notice else {
            return XCTFail("wrong reason")
        }
        assertWithdrawn()
        // An update after that starts from the beginning and is approved again.
        engine.installerHasOwnRights = true
        try await reach(.approved)
        XCTAssertEqual(engine.calls.last, "approve")
    }
    func testRightsLostBeforeTheApprovalWithdrawThePreparedUpdate() async throws {
        for lost in [UpdateInstallLocation.Problem.notWritable, .otherOwner, .readOnlyVolume] {
            try await reach(.preparing)
            problem = lost
            engine.send(.ready)
            XCTAssertEqual(engine.calls.last, "withdrawPrepared")
            try await wait(.idle)
            guard case .location(lost)? = updates.notice else { return XCTFail("no notice") }
            XCTAssertFalse(engine.calls.contains("approve"))
            assertWithdrawn()
            problem = nil
        }
    }
    func testRootNeverReachesTheEngine() {
        problem = .runningAsRoot
        updates.start()
        XCTAssertEqual(updates.state, .idle)
        XCTAssertEqual(engine.calls, [])
        guard case .location(.runningAsRoot)? = updates.notice else {
            return XCTFail("no notice")
        }
    }
    func testLostInstallerIsNotApproved() async throws {
        try await reach(.preparing)
        engine.installerIsActive = false
        engine.onEvent?(try XCTUnwrap(engine.operation), .ready)
        XCTAssertFalse(engine.calls.contains("approve"))
        try await wait(.idle)
        assertWithdrawn()
    }
    func testUnconfirmedWithdrawalRefusesToQuitUntilConfirmedOrAllowed() async throws {
        for allowed in [false, true] {
            try await restart()
            try await reach(.unconfirmed)
            guard case .withdrawalUnconfirmed? = updates.notice else {
                return XCTFail("no notice")
            }
            XCTAssertEqual(attempts.load()?.stage, .begun)
            XCTAssertThrowsError(try maintenance.reserve(.restore)) {
                XCTAssertEqual($0 as? MaintenanceError, .updateActive)
            }
            let first = await quit()
            XCTAssertFalse(first)
            XCTAssertEqual(updates.state, .unconfirmed)
            if allowed {
                updates.allowQuitDespiteUnconfirmedWithdrawal()
                let second = await quit()
                XCTAssertTrue(second)
                _ = updates.completeQuit(editorsApproved: false)
            }
            // Retrying works as soon as the engine responds again.
            engine.stuck = false
            updates.cancel()
            try await wait(.idle)
            guard case .cancelled? = updates.notice else { return XCTFail("wrong reason") }
            assertWithdrawn()
        }
    }
    func testAttemptThatCannotBeRecordedIsNotInstalled() async throws {
        var writes = 0
        for failing in [1, 2] {
            writes = 0
            // Before the download and, with the update prepared, before the approval.
            attempts.synchronizeDomain = { _ in
                writes += 1
                return writes != failing
            }
            try await restart()
            try await reach(.offered)
            updates.choose(.install)
            if failing == 2 {
                try await wait(.downloading)
                engine.send(.ready)
                XCTAssertEqual(engine.calls.last, "withdrawPrepared")
            }
            try await wait(.idle)
            guard case .attemptNotRecorded? = updates.notice else {
                return XCTFail("wrong reason")
            }
            XCTAssertEqual(engine.calls.contains("download"), failing == 2)
            XCTAssertFalse(engine.calls.contains("approve"))
            assertWithdrawn()
        }
    }

    // MARK: Late and competing events

    func testLateEventsOfAnEndedOperationAreIgnored() async throws {
        try await reach(.downloading)
        let old = try XCTUnwrap(engine.operation)
        updates.cancel()
        try await wait(.idle)
        let events: [UpdateEngineEvent] = [
            .found(try build("0.12.0", 9)), .upToDate, .progress(1), .preparing, .ready,
            .failed(.network),
        ]
        for event in events { engine.onEvent?(old, event) }
        XCTAssertEqual(updates.state, .idle)
        updates.start()
        for event in events { engine.onEvent?(old, event) }
        XCTAssertEqual(updates.state, .searching)
        XCTAssertFalse(engine.calls.contains("approve"))
        // Events that do not belong to the state are ignored as well.
        engine.send(.ready)
        XCTAssertEqual(updates.state, .searching)
    }
    func testEngineThatMovedOnIsStillWithdrawn() async throws {
        try await reach(.searching)
        engine.stuck = true
        updates.cancel()
        engine.stuck = false
        engine.send(.found(try build("0.12.0", 9)))
        XCTAssertEqual(engine.calls.last, "dismissOffer")
        try await wait(.idle)
        try await reach(.downloading)
        engine.stuck = true
        updates.cancel()
        engine.send(.preparing)
        // Longer than a normal withdrawal, but unpacking may take its time.
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(updates.state, .withdrawing)
        engine.stuck = false
        engine.send(.ready)
        XCTAssertEqual(engine.calls.last, "withdrawPrepared")
        try await wait(.idle)
        assertWithdrawn()
    }
    func testMaintenanceJobsExcludeEachOther() async throws {
        for job in [MaintenanceCoordinator.Job.backup, .restore] {
            let lease = try maintenance.reserve(job)
            updates.start()
            XCTAssertEqual(updates.state, .idle)
            guard case .maintenanceActive? = updates.notice else { return XCTFail("\(job)") }
            XCTAssertThrowsError(try maintenance.reserve(.update))
            lease.finish()
            // A job that began after the offer.
            try await reach(.offered)
            let late = try maintenance.reserve(job)
            updates.choose(.install)
            try await wait(.idle)
            guard case .maintenanceActive? = updates.notice else { return XCTFail("\(job)") }
            XCTAssertTrue(maintenance.jobIsActive)
            XCTAssertFalse(maintenance.updating)
            late.finish()
            XCTAssertFalse(maintenance.jobIsActive)
        }
        try await reach(.downloading)
        for job in [MaintenanceCoordinator.Job.backup, .restore, .update] {
            XCTAssertThrowsError(try maintenance.reserve(job)) {
                XCTAssertEqual($0 as? MaintenanceError, .updateActive)
            }
        }
        XCTAssertTrue(maintenance.allowsMutation)
    }
    func testRightsLostDuringTheDownloadEndItBeforeThePreparation() async throws {
        for lost in [UpdateInstallLocation.Problem.notWritable, .otherOwner, .readOnlyVolume] {
            try await reach(.downloading)
            engine.send(.progress(0.4))
            XCTAssertEqual(updates.state, .downloading)
            problem = lost
            engine.send(.progress(0.5))
            XCTAssertEqual(updates.state, .withdrawing)
            XCTAssertEqual(engine.calls.last, "cancelDownload")
            try await wait(.idle)
            guard case .location(lost)? = updates.notice else { return XCTFail("no notice") }
            XCTAssertNil(attempts.load())
            XCTAssertFalse(maintenance.jobIsActive)
            problem = nil
        }
    }
    /// The last check can come too late to stop the installer from starting.
    func testRightsLostAtTheEndAreStillReportedAfterADeclinedPrompt() async throws {
        try await reach(.downloading)
        engine.stuck = true
        problem = .notWritable
        engine.send(.progress(1))
        engine.send(.preparing)
        XCTAssertEqual(updates.state, .withdrawing)
        engine.end()
        try await wait(.idle)
        guard case .location(.notWritable)? = updates.notice else { return XCTFail("no notice") }
        XCTAssertFalse(engine.calls.contains("approve"))
    }
    func testUnsuitableLocationIsReportedBeforeTheSearchAndTheDownload() async throws {
        problem = .notWritable
        updates.start()
        XCTAssertEqual(updates.state, .idle)
        XCTAssertEqual(engine.calls, [])
        guard case .location(.notWritable)? = updates.notice else { return XCTFail("no notice") }
        problem = nil
        try await reach(.offered)
        problem = .otherOwner
        updates.choose(.install)
        try await wait(.idle)
        guard case .location(.otherOwner)? = updates.notice else { return XCTFail("no notice") }
        XCTAssertFalse(engine.calls.contains("download"))
    }
}
