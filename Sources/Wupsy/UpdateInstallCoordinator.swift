import AppKit
import Combine
import OSLog

/// Runs one update from the search to the approval. Every decision comes before the
/// download; a prepared update is approved or withdrawn at once and never waits for
/// the user. Only `approved` may lead to an installation.
@MainActor final class UpdateInstallCoordinator: ObservableObject {
    enum State: CaseIterable {
        case idle, searching, offered, resolvingEditors, backingUp, confirmingIncompleteBackup
        case downloading, preparing, finalCheck, approved, withdrawing
        /// The withdrawal could not be confirmed; quitting might still install.
        case unconfirmed

        var successors: Set<State> {
            switch self {
            case .idle: return [.searching]
            case .searching: return [.offered, .withdrawing]
            case .offered: return [.resolvingEditors, .withdrawing]
            case .resolvingEditors: return [.backingUp, .downloading, .withdrawing]
            case .backingUp:
                return [
                    .confirmingIncompleteBackup, .resolvingEditors, .downloading, .withdrawing,
                ]
            case .confirmingIncompleteBackup:
                return [.resolvingEditors, .downloading, .withdrawing]
            case .downloading: return [.preparing, .withdrawing]
            case .preparing: return [.finalCheck, .withdrawing]
            case .finalCheck: return [.approved, .withdrawing]
            case .approved: return [.withdrawing]
            case .withdrawing: return [.idle, .unconfirmed]
            case .unconfirmed: return [.withdrawing]
            }
        }
    }
    enum Choice { case backUpAndInstall, install, cancel }
    /// Why the last operation ended. The app is unchanged in every case.
    enum Notice {
        case upToDate
        case cancelled
        case quit
        case quitRefused
        case editorsCancelled
        /// New edits, an open dialog or a lost installer at the final check.
        case conditionsChanged
        case backupFailed(LibraryBackupPhase, Error)
        case backupUnavailable(Error)
        case incompleteBackupDeclined
        case maintenanceActive
        case location(UpdateInstallLocation.Problem)
        case attemptNotRecorded
        case failed(UpdateEngineFailure)
        case withdrawalUnconfirmed
    }
    @MainActor struct Environment {
        var installed: () throws -> UpdateBuild
        var appURL: URL
        var locationProblem: () -> UpdateInstallLocation.Problem?
        /// Nil if the user cancelled.
        var resolveEditors: () async -> WSSEditorApproval?
        var editorsAreUnchanged: (WSSEditorApproval) -> Bool
        var runBackup: () async -> LibraryBackupResult
        var cancelBackup: () -> Void
        var dialogIsOpen: () -> Bool
        var now: () -> Date = Date.init

        static func live(
            library: Library, editors: WSSEditorCoordinator, backup: LibraryBackupCoordinator,
            bundle: Bundle = .main
        ) -> Self {
            Self(
                installed: { try .installed(in: bundle) }, appURL: bundle.bundleURL,
                locationProblem: { UpdateInstallLocation.problem(of: bundle.bundleURL) },
                resolveEditors: { await editors.approveChanges() },
                editorsAreUnchanged: { editors.isUnchanged(since: $0) },
                runBackup: { await backup.run(library: library) },
                cancelBackup: { backup.cancel() },
                dialogIsOpen: {
                    NSApp.modalWindow != nil
                        || NSApp.windows.contains { $0.isVisible && $0.attachedSheet != nil }
                })
        }
    }
    /// Longest waits for a confirmed withdrawal, from the feasibility studies.
    struct Limits {
        var session: Duration = .seconds(25)
        var preparation: Duration = .seconds(85)
        var approved: Duration = .seconds(65)
        var poll: Duration = .milliseconds(20)
    }
    /// How far the engine got; decides how it is withdrawn.
    enum Stage { case none, searching, offered, downloading, preparing, ready, approved }

    @Published private(set) var state = State.idle
    @Published private(set) var offer: UpdateBuild?
    @Published private(set) var notes = UpdateReleaseNotes.none
    @Published private(set) var progress: Double?
    @Published private(set) var notice: Notice?
    /// How far the current or last operation got; tells a failed search from a failed
    /// installation.
    @Published private(set) var reached = Stage.none
    /// Reused when quitting for the update, so that nothing is asked twice.
    private(set) var editorApproval: WSSEditorApproval?
    private static let log = Logger(
        subsystem: ProductIdentity.bundleIdentifier, category: "updates")
    private let engine: any UpdateEngine
    private let environment: Environment
    private let maintenance: MaintenanceCoordinator
    private let attempts: UpdateInstallAttemptStore
    private let limits: Limits
    private var operation: UUID?
    private var stage = Stage.none {
        didSet { if stage != .none { reached = stage } }
    }
    private var installed: UpdateBuild?
    private var attempt: UpdateInstallAttempt?
    private var lease: MaintenanceCoordinator.Lease?
    private var withdrawal: Task<Bool, Never>?
    private var withdrawnAfterApproval = false
    private var outcome: Notice?
    private var editorDialog = false
    private var backupRunning = false
    private var incompleteDecision: CheckedContinuation<Bool, Never>?
    private var quitting = false
    private var quitForInstaller = false
    private var quitDespiteUnconfirmed = false

    init(
        engine: any UpdateEngine, environment: Environment,
        maintenance: MaintenanceCoordinator? = nil, attempts: UpdateInstallAttemptStore,
        limits: Limits = .init()
    ) {
        self.engine = engine
        self.environment = environment
        self.maintenance = maintenance ?? .shared
        self.attempts = attempts
        self.limits = limits
        engine.onEvent = { [weak self] in self?.receive($1, for: $0) }
    }

    private func move(to next: State) {
        assert(state.successors.contains(next), "\(state) -> \(next)")
        state = next
    }

    // MARK: Actions

    /// The same entry for the manual search and for an automatically found release.
    func start() {
        guard state == .idle, !quitting else { return }
        notice = nil
        reached = .none
        guard maintenance.state == .normal, !maintenance.jobIsActive else {
            notice = .maintenanceActive
            return
        }
        if let problem = environment.locationProblem() {
            // An automatic search shows nothing.
            if problem == .runningAsRoot { Self.log.error("Updates refused: running as root") }
            notice = .location(problem)
            return
        }
        do { installed = try environment.installed() } catch {
            notice = .failed(.other(0))
            return
        }
        let id = UUID()
        operation = id
        stage = .searching
        move(to: .searching)
        engine.search(id)
    }
    func choose(_ choice: Choice) {
        guard state == .offered, !quitting, let operation else { return }
        if choice == .cancel {
            withdraw(.cancelled)
        } else {
            move(to: .resolvingEditors)
            Task { await decide(operation, backUp: choice == .backUpAndInstall) }
        }
    }
    func confirmIncompleteBackup(_ accepted: Bool) {
        guard state == .confirmingIncompleteBackup else { return }
        incompleteDecision?.resume(returning: accepted)
        incompleteDecision = nil
    }
    /// Possible in every state. Also retries an unconfirmed withdrawal.
    func cancel() {
        guard state != .idle, state != .withdrawing else { return }
        withdraw(state == .unconfirmed ? outcome ?? .cancelled : .cancelled)
    }
    /// Only after the user has been told that quitting may install the update.
    func allowQuitDespiteUnconfirmedWithdrawal() {
        if state == .unconfirmed { quitDespiteUnconfirmed = true }
    }

    // MARK: Before the download

    private func isCurrent(_ id: UUID, _ expected: State) -> Bool {
        operation == id && state == expected
    }
    private func decide(_ id: UUID, backUp: Bool) async {
        guard var approval = await editorDecision(id) else { return }
        if backUp {
            guard isCurrent(id, .resolvingEditors) else { return }
            move(to: .backingUp)
            guard await backupAllowsInstallation(id) else { return }
            // Edits made meanwhile are clarified now, while nothing is prepared.
            if !environment.editorsAreUnchanged(approval) {
                move(to: .resolvingEditors)
                guard let renewed = await editorDecision(id) else { return }
                approval = renewed
            }
        }
        download(id, approval)
    }
    private func editorDecision(_ id: UUID) async -> WSSEditorApproval? {
        guard isCurrent(id, .resolvingEditors) else { return nil }
        editorDialog = true
        let approval = await environment.resolveEditors()
        editorDialog = false
        guard isCurrent(id, .resolvingEditors) else { return nil }
        if approval == nil { withdraw(.editorsCancelled) }
        return approval
    }
    private func backupAllowsInstallation(_ id: UUID) async -> Bool {
        backupRunning = true
        let result = await environment.runBackup()
        backupRunning = false
        // A finished backup is kept in every case.
        guard isCurrent(id, .backingUp) else { return false }
        switch result {
        case .complete: return true
        case .incomplete:
            move(to: .confirmingIncompleteBackup)
            let accepted = await withCheckedContinuation { incompleteDecision = $0 }
            guard isCurrent(id, .confirmingIncompleteBackup) else { return false }
            if !accepted { withdraw(.incompleteBackupDeclined) }
            return accepted
        case .cancelled: withdraw(.cancelled)
        case .failed(let phase, let error): withdraw(.backupFailed(phase, error))
        case .unavailable(let error): withdraw(.backupUnavailable(error))
        }
        return false
    }
    private func download(_ id: UUID, _ approval: WSSEditorApproval) {
        guard let offer, let installed else { return }
        if let problem = environment.locationProblem() {
            withdraw(.location(problem))
            return
        }
        do { lease = try maintenance.reserve(.update) } catch {
            withdraw(.maintenanceActive)
            return
        }
        let attempt = UpdateInstallAttempt(
            id: id, stage: .begun, from: installed, to: offer, date: environment.now(),
            appPath: environment.appURL.path)
        self.attempt = attempt  // Also cleared if only the confirmation failed.
        do { try attempts.save(attempt) } catch {
            withdraw(.attemptNotRecorded)
            return
        }
        editorApproval = approval
        stage = .downloading
        move(to: .downloading)
        engine.download()
    }

    // MARK: Engine

    private func receive(_ event: UpdateEngineEvent, for id: UUID) {
        guard id == operation else { return }  // Late events of an ended operation.
        if state == .withdrawing || state == .unconfirmed {
            // The engine may have moved on before the withdrawal reached it.
            switch event {
            case .found: engage(.offered)
            case .preparing: stage = .preparing
            case .ready: engage(.ready)
            case .upToDate, .progress, .failed: break
            }
            return
        }
        switch (event, state) {
        case (.found(let build, let notes), .searching):
            stage = .offered
            guard let installed, build.isNewer(than: installed) else {
                withdraw(.upToDate)
                return
            }
            offer = build
            self.notes = notes
            move(to: .offered)
        case (.upToDate, .searching): withdraw(.upToDate, engineEnded: true)
        case (.progress(let value), .downloading):
            progress = value
            // Without write permission Sparkle would ask for an administrator password and
            // block the main thread. Cancelling the download prevents that, except at its very end.
            if let problem = environment.locationProblem() { withdraw(.location(problem)) }
        case (.preparing, .downloading):
            stage = .preparing
            progress = nil
            move(to: .preparing)
        case (.ready, .downloading), (.ready, .preparing):
            stage = .ready
            if state == .downloading { move(to: .preparing) }
            move(to: .finalCheck)
            approveOrWithdraw()
        case (.failed(let failure), _): withdraw(.failed(failure), engineEnded: true)
        default: break
        }
    }
    /// Without any suspension: from here on a crash would install the update.
    private func approveOrWithdraw() {
        guard !quitting, let approval = editorApproval, environment.editorsAreUnchanged(approval),
            !environment.dialogIsOpen(), maintenance.state == .normal, engine.installerIsActive
        else {
            withdraw(.conditionsChanged)
            return
        }
        attempt?.stage = .approved
        guard let attempt, (try? attempts.save(attempt)) != nil else {
            withdraw(.attemptNotRecorded)
            return
        }
        // Last of all, both read anew: rights lost during the download can have started the
        // installer with administrator rights. It must not get the approval.
        if let problem = environment.locationProblem() {
            withdraw(.location(problem))
            return
        }
        guard engine.installerHasOwnRights else {
            withdraw(.failed(.installerRights))
            return
        }
        stage = .approved
        move(to: .approved)
        engine.approve()
    }

    // MARK: Withdrawal

    private func engage(_ reached: Stage) {
        stage = reached
        sendWithdrawal()
    }
    private func sendWithdrawal() {
        switch stage {
        case .none: break
        case .searching: engine.cancelSearch()
        case .offered: engine.dismissOffer()
        case .downloading: engine.cancelDownload()
        case .preparing: break  // Not possible yet; answered when it is ready.
        case .ready: engine.withdrawPrepared()
        case .approved: engine.withdrawApproved()
        }
    }
    @discardableResult
    private func withdraw(_ reason: Notice, engineEnded: Bool = false) -> Task<Bool, Never> {
        if let withdrawal { return withdrawal }
        outcome = reason
        withdrawnAfterApproval = state == .approved
        editorApproval = nil
        progress = nil
        quitDespiteUnconfirmed = false
        move(to: .withdrawing)
        incompleteDecision?.resume(returning: false)
        incompleteDecision = nil
        if engineEnded { stage = .none } else { sendWithdrawal() }
        let task = Task {
            let confirmed = await settle()
            withdrawal = nil
            conclude(confirmed)
            return confirmed
        }
        withdrawal = task
        return task
    }
    private func settle() async -> Bool {
        let clock = ContinuousClock()
        var waitingFor = stage
        var deadline = clock.now + limit(stage)
        while true {
            // Cancelling the task that waits for a backup would not end the backup. A
            // backup that has only just been requested can be cancelled a moment later.
            if backupRunning { environment.cancelBackup() }
            if engine.isIdle {
                if !backupRunning, !editorDialog { return true }
            } else {
                if stage != waitingFor {
                    waitingFor = stage
                    deadline = clock.now + limit(stage)
                }
                if clock.now >= deadline { return false }
            }
            try? await Task.sleep(for: limits.poll)
        }
    }
    private func limit(_ stage: Stage) -> Duration {
        switch stage {
        case .preparing: return limits.preparation
        case .approved: return limits.approved
        default: return limits.session
        }
    }
    private func conclude(_ confirmed: Bool) {
        guard confirmed else {
            // The job stays reserved: a restore would end in a quit without questions.
            if var attempt, attempt.stage == .approved {
                attempt.stage = .begun
                self.attempt = attempt
                try? attempts.save(attempt)
            }
            move(to: .unconfirmed)
            notice = .withdrawalUnconfirmed
            return
        }
        if attempt != nil { try? attempts.clear() }
        attempt = nil
        lease?.finish()
        lease = nil
        operation = nil
        stage = .none
        installed = nil
        offer = nil
        notes = .none
        move(to: .idle)
        notice = outcome
        outcome = nil
    }

    // MARK: Quitting

    /// Before any question about editors. False if the app has to stay open.
    func prepareToQuit() async -> Bool {
        quitting = true
        if state == .withdrawing, let withdrawal {
            // The installer may have asked for this quit before the withdrawal.
            let approved = withdrawnAfterApproval
            if await withdrawal.value, approved { return refuseQuit() }
        }
        switch state {
        case .idle: return true
        case .approved:
            quitForInstaller = true
            return true
        case .unconfirmed where quitDespiteUnconfirmed: return true
        case .unconfirmed: return await withdraw(outcome ?? .quit).value || refuseQuit()
        default: return await withdraw(.quit).value || refuseQuit()
        }
    }
    /// After the editors were asked and before anything is closed. False if the app has
    /// to stay open, also when the installer was lost during the question.
    func completeQuit(editorsApproved: Bool) -> Bool {
        if editorsApproved, !quitForInstaller || state == .approved { return true }
        return refuseQuit()
    }
    private func refuseQuit() -> Bool {
        quitting = false
        quitForInstaller = false
        quitDespiteUnconfirmed = false
        // Not awaited: the engine can end its session only after the refusal.
        if state == .approved { withdraw(.quitRefused) }
        return false
    }
}
