import Combine
import Foundation

/// Time and one-shot wake-ups for the automatic drafts. Tests replace both.
struct EditorDraftClock {
    var uptime: @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    /// Calls the action once after the delay, unless the returned token is cancelled.
    var wake: @MainActor (TimeInterval, @escaping @MainActor () -> Void) -> AnyCancellable = {
        delay, action in
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + delay, leeway: .milliseconds(50))
        timer.setEventHandler { MainActor.assumeIsolated { action() } }
        timer.resume()
        return AnyCancellable { timer.cancel() }
    }
    /// How long a decision or a quit waits for the drafts at most.
    var longestWait: Duration = .seconds(2)
}

/// What a restart would find for one open editor.
struct EditorDraftStatus: Equatable {
    enum Draft: Equatable {
        /// Nothing could be restored, for example before the first backup.
        case none
        /// A valid draft, but not of the latest change.
        case outdated
        case current
    }
    var draft = Draft.none
    /// Why the last attempt failed. Nil again after the next success.
    var error: EditorDraftError?
}

/// Backs up one open editor document while it is edited, and removes the draft when it is
/// no longer needed. It only observes the document: nothing is locked, published or
/// registered for Undo.
///
/// There is no repeating timer. An editor without a change that still has to be backed up
/// causes no wake-up at all.
///
/// The draft stays unless there is a reason to remove it: the scene equals the saved
/// wallpaper, a copy took it over, or the user discarded it. A restored wallpaper without an
/// original is never equal to anything before its first save.
@MainActor final class EditorDraftAutosave: ObservableObject {
    nonisolated static let quietDelay: TimeInterval = 2
    nonisolated static let longestDelay: TimeInterval = 10

    /// Changes exactly when the scene or its saved original changes, never with a selection.
    private struct State: Equatable {
        let session: UUID
        let revision: UInt64
        let original: WSSContentFingerprint
        init(_ state: WSSEditorDocumentState) {
            session = state.sessionID
            revision = state.workingRevision
            original = state.diskBasis.manifest
        }
    }
    private struct Pending {
        let first: TimeInterval
        var latest: TimeInterval
        var due: TimeInterval { min(latest + quietDelay, first + longestDelay) }
    }
    private enum Phase {
        case active
        /// Not to be saved, but the editor is still open. `resume` takes it back.
        case discarded
        case ended
    }

    let writer: EditorDraftWriter
    @Published private(set) var status = EditorDraftStatus() {
        didSet { document?.draftStatus.status = status }
    }
    private weak var document: WSSEditorDocument?
    private let title: @MainActor (WSSEditorDocument) -> String
    private let clock: EditorDraftClock
    private var observations: Set<AnyCancellable> = []
    private var phase = Phase.active
    private var state: State
    private var pending: Pending?
    /// The next attempt waits neither for a pause in editing nor for the retry delay.
    private var urgent = false
    /// A save has started and is neither adopted by the editor nor failed.
    private var isSaving = false
    private var wake: AnyCancellable?
    /// The writer accepts nothing earlier after a failure.
    private var notBefore: TimeInterval = 0
    /// The latest work of the writer. Each one first waits for the previous one.
    private(set) var running: Task<Void, Never>?
    private var runs = 0
    /// After each attempt; nil stands for a draft that is no longer needed. For tests and
    /// measurements.
    var didFinish: ((Result<EditorDraftWriter.Outcome?, Error>) -> Void)?

    init(
        document: WSSEditorDocument, writer: EditorDraftWriter,
        clock: EditorDraftClock = EditorDraftClock(), continuesDraft: Bool = false,
        title: @escaping @MainActor (WSSEditorDocument) -> String = {
            $0.project.handle.wallpaper.title
        }
    ) {
        self.document = document
        self.writer = writer
        self.clock = clock
        self.title = title
        state = State(document.state)
        document.draftStatus.status = status
        // Every lasting change of the scene is published here. The document still holds the
        // previous value during the call, so only the new one is used.
        document.$snapshot.dropFirst().sink { [weak self] snapshot in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.observe(
                    State(snapshot.state),
                    isDirty: snapshot.state.isDirty
                        || self.document?.isUnsavedRestoration == true)
            }
        }.store(in: &observations)
        document.$saving.dropFirst().removeDuplicates().sink { [weak self] started in
            MainActor.assumeIsolated { self?.observeSaving(started) }
        }.store(in: &observations)
        document.$saveAsBusy.dropFirst().removeDuplicates().filter { $0 }.sink { [weak self] _ in
            MainActor.assumeIsolated { self?.backUpNow() }
        }.store(in: &observations)
        if continuesDraft {
            // The stored draft is valid. It only has to follow the names and the identity
            // that this editor will save under.
            status.draft = .current
            note()
            urgent = true
            start(document)
        }
    }

    // MARK: Changes

    private func observe(_ new: State, isDirty: Bool) {
        guard new != state else { return }
        let saved = new.original != state.original || new.session != state.session
        state = new
        if status.draft == .current { status.draft = .outdated }
        note()
        if saved {
            isSaving = false
            // Saved: the draft goes at once, or later changes need one with the new original.
            urgent = true
            if !isDirty { running?.cancel() }
        }
        reschedule()
    }
    /// Right before saving the draft becomes current. If Wupsy ends between the save and the
    /// removal of the draft, both are equal.
    private func observeSaving(_ started: Bool) {
        isSaving = started
        if started { return backUpNow() }
        // A removal may have waited for the end of a save that failed.
        guard phase == .active, status.draft != .none else { return }
        note()
        reschedule()
    }
    private func note() {
        let now = clock.uptime()
        if pending == nil { pending = Pending(first: now, latest: now) }
        pending?.latest = now
    }

    /// One wake-up at a time. Later changes do not move it: it finds out by itself that it
    /// came too early, so that dragging a slider does not restart a timer for every event.
    private func schedule() {
        guard phase == .active, wake == nil, running == nil, let due else { return }
        wake = clock.wake(max(0, due - clock.uptime())) { [weak self] in self?.wakeUp() }
    }
    private func reschedule() {
        if urgent { wake = nil }
        schedule()
    }
    private var due: TimeInterval? {
        guard let pending else { return nil }
        return urgent ? 0 : max(pending.due, notBefore)
    }

    private func wakeUp() {
        wake = nil
        guard phase == .active, running == nil, let due, let document, !document.closed else {
            return
        }
        guard clock.uptime() >= due else { return schedule() }
        start(document)
    }

    /// Backs up a change that is still waiting, without a delay and without being waited for.
    func backUpNow() {
        guard phase == .active, pending != nil, let document, !document.closed else { return }
        urgent = true
        // Otherwise it follows the running one.
        if running == nil { start(document) }
    }

    // MARK: Decisions

    /// Records that the changes are not to be saved. From here on no restart offers them.
    /// Returns after the record is durable, or after `longestWait`.
    func discard() async {
        guard phase == .active else { return }
        phase = .discarded
        wake = nil
        running?.cancel()
        let task = enqueue { [weak self, writer] in
            var failure: Error?
            do { try await writer.discard() } catch { failure = error }
            let valid = await writer.hasValidDraft
            self?.update(valid: valid, failure)
        }
        await Self.wait(for: [task], atMost: clock.longestWait)
    }
    /// The editor stays open after `discard`: its current state is backed up at once.
    func resume() {
        guard phase == .discarded, let document, !document.closed else { return }
        phase = .active
        note()
        start(document, withdrawing: true)
    }
    /// Before the editor closes. Returns the removal, or nil if the draft stays because
    /// nobody decided about the changes.
    func end(takenOver: Bool = false) -> Task<Void, Never>? {
        guard phase != .ended else { return nil }
        let open = document.flatMap { $0.closed ? nil : $0 }
        let isSaved =
            open.map { !$0.state.isDirty && !$0.isUnsavedRestoration && !isSaving } ?? false
        guard takenOver || isSaved || phase == .discarded else {
            // Not only a request, because nothing follows a running backup any more.
            urgent = true
            if let open { start(open) }
            phase = .ended
            wake = nil
            return nil
        }
        phase = .ended
        wake = nil
        running?.cancel()
        return enqueue { [weak self, writer] in
            var failure: Error?
            do { try await writer.remove() } catch { failure = error }
            let valid = await writer.hasValidDraft
            self?.update(valid: valid, failure)
        }
    }

    /// Returns after all tasks or the limit, whichever comes first. The tasks go on.
    static func wait(for tasks: [Task<Void, Never>], atMost limit: Duration) async {
        var timer: Task<Void, Never>?
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let once = OneShotContinuation(continuation)
            timer = Task {
                try? await Task.sleep(for: limit)
                once.resume(())
            }
            Task {
                for task in tasks { await task.value }
                once.resume(())
            }
        }
        timer?.cancel()
    }

    // MARK: Work of the writer

    @discardableResult
    private func enqueue(
        priority: TaskPriority = .userInitiated, _ work: @escaping @MainActor () async -> Void
    ) -> Task<Void, Never> {
        let previous = running
        runs += 1
        let run = runs
        let task = Task(priority: priority) { [weak self] in
            await previous?.value
            await work()
            guard let self, runs == run else { return }
            running = nil
            schedule()
        }
        running = task
        return task
    }

    private func start(_ document: WSSEditorDocument, withdrawing: Bool = false) {
        guard let attempted = pending else { return }
        let urgent = urgent || withdrawing
        pending = nil
        wake = nil
        self.urgent = false
        // Equal to the saved wallpaper again, or a new one without any change. While a save
        // runs, the saved state is about to change, so the draft stays.
        let request: Result<Request?, Error> =
            document.state.isDirty || document.isUnsavedRestoration
                || (isSaving && !document.isUnpublished)
            ? Result { try Request(document, title: title(document)) } : .success(nil)
        enqueue(priority: urgent ? .userInitiated : .utility) { [weak self, writer] in
            if withdrawing { try? await writer.withdrawDiscard() }
            let result: Result<EditorDraftWriter.Outcome?, Error>
            do {
                if let request = try request.get() {
                    // The writer reads the files until it returns.
                    defer { withExtendedLifetime(request) {} }
                    result = .success(try await writer.write(request.snapshot, urgent: urgent))
                } else {
                    try await writer.remove()
                    result = .success(nil)
                }
            } catch { result = .failure(error) }
            let retryAt = await writer.retryAt
            let valid = await writer.hasValidDraft
            self?.finish(result, retryAt: retryAt, valid: valid, attempted)
        }
    }

    private func finish(
        _ result: Result<EditorDraftWriter.Outcome?, Error>, retryAt: TimeInterval, valid: Bool,
        _ attempted: Pending
    ) {
        notBefore = retryAt
        switch result {
        case .success: update(valid: valid, nil)
        case .failure(let error):
            if error is CancellationError {
                // A decision or a finished save replaced it and has its own work.
                return update(valid: valid, status.error)
            }
            // The same scene can never succeed after a permanent error. Its next change is tried.
            if (error as? EditorDraftError)?.isPermanent != true {
                pending = Pending(
                    first: attempted.first, latest: pending?.latest ?? attempted.latest)
            }
            update(valid: valid, error)
        }
        didFinish?(result)
    }
    private func update(valid: Bool, _ error: Error?) {
        let new = EditorDraftStatus(
            draft: !valid ? .none : pending == nil && error == nil ? .current : .outdated,
            error: error.map {
                $0 as? EditorDraftError ?? .storage(step: "backup", code: EIO)
            })
        if new != status { status = new }
    }
}

extension EditorDraftError {
    /// Only another scene can help, not another attempt.
    var isPermanent: Bool {
        switch self {
        case .limit, .invalidRequest: return true
        default: return false
        }
    }
}

extension EditorDraftAutosave {
    /// One state of the document, together with everything that keeps its files alive.
    @MainActor fileprivate struct Request {
        let snapshot: EditorDraftSnapshot
        private let generations: [WSSEditorAssetGeneration]
        private let lease: WSSSessionResourceLease
        private let workspace: WSSDraftOwner?

        init(_ document: WSSEditorDocument, title: String) throws {
            let state = document.state
            let handle = document.project.handle
            let staged = state.writableAssets
            var used: [WSSEditorAssetGeneration] = []
            let resources = try state.workingModel.referencedPaths.sorted().map {
                path -> EditorDraftSnapshot.Source in
                // A published file belongs to the project, even if the session still has it.
                if state.diskBasis.assets[path] == nil, let generation = staged[path] {
                    used.append(generation)
                    return .init(generation)
                }
                // The catalog also knows project files that only Undo still refers to.
                guard let content = state.diskBasis.assets[path] ?? state.resourceCatalog[path]
                else { throw EditorDraftError.invalidRequest("unknown resource") }
                return .init(path: path, content: content, project: handle.root)
            }
            let base: EditorDraftBase =
                handle.origin == .draft
                ? .unsaved(
                    document: handle.id,
                    replacing: document.libraryImageReplacement.map {
                        .init(
                            wallpaper: $0.wallpaper.id,
                            image: EditorDraftFingerprint($0.fingerprint))
                    })
                : .library(handle.id, basis: state.diskBasis)
            snapshot = EditorDraftSnapshot(
                scene: state.workingModel, title: title, base: base, resources: resources)
            generations = used
            lease = state.pinPreviewResources(Set(used.map(\.path)))
            workspace = handle.draftOwner
        }
    }
}
