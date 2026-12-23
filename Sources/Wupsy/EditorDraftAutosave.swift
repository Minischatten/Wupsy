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
}

/// Backs up one open editor document while it is edited. It only observes the document:
/// nothing is locked, published or registered for Undo.
///
/// There is no repeating timer. An editor without a change that still has to be backed up
/// causes no wake-up at all.
@MainActor final class EditorDraftAutosave {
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

    let writer: EditorDraftWriter
    private weak var document: WSSEditorDocument?
    private let title: @MainActor (WSSEditorDocument) -> String
    private let clock: EditorDraftClock
    private var observation: AnyCancellable?
    private var state: State
    private var pending: Pending?
    private var wake: AnyCancellable?
    /// The writer accepts nothing earlier after a failure.
    private var notBefore: TimeInterval = 0
    private(set) var running: Task<Void, Never>?
    /// After each attempt; nil stands for a draft that is no longer needed. For tests and
    /// measurements.
    var didFinish: ((Result<EditorDraftWriter.Outcome?, Error>) -> Void)?

    init(
        document: WSSEditorDocument, writer: EditorDraftWriter,
        clock: EditorDraftClock = EditorDraftClock(),
        title: @escaping @MainActor (WSSEditorDocument) -> String = {
            $0.project.handle.wallpaper.title
        }
    ) {
        self.document = document
        self.writer = writer
        self.clock = clock
        self.title = title
        state = State(document.state)
        // Every lasting change of the scene is published here. The document still holds the
        // previous value during the call, so only the numbers of the new one are used.
        observation = document.$snapshot.dropFirst().sink { [weak self] snapshot in
            MainActor.assumeIsolated { self?.observe(State(snapshot.state)) }
        }
    }

    private func observe(_ new: State) {
        guard new != state else { return }
        state = new
        let now = clock.uptime()
        if pending == nil { pending = Pending(first: now, latest: now) }
        pending?.latest = now
        schedule()
    }

    /// One wake-up at a time. Later changes do not move it: it finds out by itself that it
    /// came too early, so that dragging a slider does not restart a timer for every event.
    private func schedule() {
        guard wake == nil, running == nil, let pending else { return }
        let delay = max(0, max(pending.due, notBefore) - clock.uptime())
        wake = clock.wake(delay) { [weak self] in self?.wakeUp() }
    }

    private func wakeUp() {
        wake = nil
        guard running == nil, let pending, let document, !document.closed else { return }
        guard clock.uptime() >= max(pending.due, notBefore) else { return schedule() }
        self.pending = nil
        backUp(document, since: pending)
    }

    private func backUp(_ document: WSSEditorDocument, since attempted: Pending) {
        let writer = writer
        // Equal to the saved wallpaper again, or a new one without any change.
        let request: Request?
        if document.state.isDirty {
            do { request = try Request(document, title: title(document)) } catch {
                return finish(.failure(error), retryAt: 0, attempted)
            }
        } else {
            request = nil
        }
        running = Task(priority: .utility) { [weak self] in
            let result: Result<EditorDraftWriter.Outcome?, Error>
            do {
                if let request {
                    // The writer reads the files until it returns.
                    defer { withExtendedLifetime(request) {} }
                    result = .success(try await writer.write(request.snapshot))
                } else {
                    try await writer.remove()
                    result = .success(nil)
                }
            } catch { result = .failure(error) }
            let retryAt = await writer.retryAt
            self?.running = nil
            self?.finish(result, retryAt: retryAt, attempted)
        }
    }

    private func finish(
        _ result: Result<EditorDraftWriter.Outcome?, Error>, retryAt: TimeInterval,
        _ attempted: Pending
    ) {
        notBefore = retryAt
        // The same scene can never succeed after a permanent error. Its next change is tried.
        if case .failure(let error) = result, (error as? EditorDraftError)?.isPermanent == false {
            pending = Pending(first: attempted.first, latest: pending?.latest ?? attempted.latest)
        }
        schedule()
        didFinish?(result)
    }
}

extension EditorDraftError {
    /// Only another scene can help, not another attempt.
    fileprivate var isPermanent: Bool {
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
            let staged = state.sessionAssets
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
