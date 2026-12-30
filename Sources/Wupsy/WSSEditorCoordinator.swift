import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

@MainActor protocol WSSEditorWindow: AnyObject {
    func focus()
    func close()
    func replaceDocument(_ document: WSSEditorDocument, onClose: @escaping () -> Void) throws
}
extension WSSEditorWindow {
    func replaceDocument(_ document: WSSEditorDocument, onClose: @escaping () -> Void) throws {
        throw WSSSaveAsError.invalid
    }
}

/// A decision about unsaved changes, valid only for the revisions it was made for.
@MainActor struct WSSEditorApproval {
    private let revisions: [UUID: UInt64]
    init(_ documents: [WSSEditorDocument]) {
        revisions = Dictionary(
            documents.map { ($0.state.sessionID, $0.state.workingRevision) },
            uniquingKeysWith: { $1 })
    }
    func covers(_ document: WSSEditorDocument) -> Bool {
        guard !document.saving, !document.saveAsBusy, !document.isResolvingClose,
            !document.hasActivePaintInteraction, document.hasInputDraft?() != true
        else { return false }
        return !document.isDirty
            || revisions[document.state.sessionID] == document.state.workingRevision
    }
}

@MainActor final class WSSEditorCoordinator: ObservableObject {
    typealias Load = (Wallpaper) async throws -> WSSLoadedEditorProject
    typealias MakeWindow = (WSSEditorDocument, @escaping () -> Void) throws -> any WSSEditorWindow
    typealias CleanUpResources = (WSSResourceCleanup.Request, WSSProjectDiskBasis) async -> Void
    typealias MakeDraftWriter = @MainActor () -> EditorDraftWriter
    private struct Pending {
        let token: UUID
        let task: Task<Void, Error>
    }
    /// One entry of the menu bar list. `id` is the session's opening order and
    /// survives Save As and the first save of a draft.
    struct OpenEditor: Identifiable, Equatable {
        let id: Int
        let name: String
        /// Set for a restored draft that was not saved since.
        var restoration: EditorDraftRestoration?
    }
    /// What an explicit restore led to.
    enum RestoredDraft {
        /// The unchanged original with the draft as its unsaved changes.
        case original
        /// A new, unsaved wallpaper. `original` tells what became of the current state of a
        /// changed original, which opens in an editor of its own.
        case independent(original: CurrentOriginal)
        /// This draft was restored before; its editor came to the front.
        case alreadyOpen
    }
    enum CurrentOriginal {
        case none, opened
        case failed(Error)
    }
    private struct Session {
        let order: Int
        let document: WSSEditorDocument
        let window: any WSSEditorWindow
        let observation: AnyCancellable
        /// Ends with the session, not with a change of its wallpaper identifier.
        let drafts: EditorDraftAutosave?
        /// The draft this editor was restored from.
        let restored: UUID?
    }
    private let onTermination: () -> Void
    private let finishRuntime: () async -> Void
    typealias SaveAs = (WSSSaveAsSnapshot) async throws -> WSSSaveAsReceipt
    private let saveAs: SaveAs?
    private let publishDraft: SaveAs?
    private let makeDraftWriter: MakeDraftWriter?
    private let draftClock: EditorDraftClock
    private let recovery: EditorDraftRecovery?
    private var restoring: [UUID: Task<RestoredDraft, Error>] = [:]
    var presentCreationError: ((Error) async -> Void)?
    var chooseNewImage: (() async -> URL?)?
    /// Removals of drafts whose editors are closed already.
    private var draftEndings: [UUID: Task<Void, Never>] = [:]
    @Published private(set) var creatingWallpaper = false
    private var creationTask: Task<Void, Never>?
    private let draftPreparation = WSSDraftPreparation()
    private let save: WSSEditorDocument.Save?
    @Published private(set) var quitting = false
    private let lookup: (UUID) throws -> Wallpaper
    private let libraryTitle: (UUID) -> String?
    private let load: Load
    private let cleanUpResources: CleanUpResources?
    private let makeWindow: MakeWindow
    private var pending: [UUID: Pending] = [:]
    private var saveAsReservations: Set<UUID> = []
    private var sessions: [UUID: Session] = [:] {
        willSet { objectWillChange.send() }
    }
    private var sessionOrder = 0
    private let keyWindow: @MainActor () -> NSWindow?
    private var terminated = false
    private var maintenanceClosed = false
    let maintenance: MaintenanceCoordinator
    private var activeSaveAs = 0
    private var saveAsWaiters: [CheckedContinuation<Void, Never>] = []
    private let documentDrains = RuntimeTaskDrain()
    private var terminationObserver: NSObjectProtocol?
    private var focusObservers: [NSObjectProtocol] = []
    private enum CommandContext: Equatable {
        case none, creationBlocked
        case editor(ObjectIdentifier, ObjectIdentifier, WSSEditorCommands.Input, blocked: Bool)
    }
    private var commandContext = CommandContext.none
    private var commandRefreshPending = false
    @Published private(set) var editorHasFocus = false
    var openIDs: Set<UUID> { Set(sessions.keys) }
    /// An editor shows this wallpaper, or a new one made from this library image.
    func isOpen(_ wallpaper: UUID) -> Bool {
        sessions[wallpaper] != nil
            || sessions.values.contains { $0.document.libraryImageSource?.id == wallpaper }
    }

    init(
        maintenance: MaintenanceCoordinator? = nil,
        lookup: @escaping (UUID) throws -> Wallpaper,
        libraryTitle: @escaping (UUID) -> String? = { _ in nil },
        save: WSSEditorDocument.Save? = nil,
        saveAs: SaveAs? = nil, publishDraft: SaveAs? = nil,
        cleanUpResources: CleanUpResources? = nil,
        onTermination: @escaping () -> Void = {},
        finishRuntime: @escaping () async -> Void = {},
        load: Load? = nil, makeWindow: MakeWindow? = nil,
        // Nil: no drafts, as in benchmark runs.
        makeDraftWriter: MakeDraftWriter? = nil, draftClock: EditorDraftClock = .init(),
        recovery: EditorDraftRecovery? = nil,
        keyWindow: @escaping @MainActor () -> NSWindow? = { NSApp?.keyWindow }
    ) {
        self.maintenance = maintenance ?? .shared
        self.keyWindow = keyWindow
        self.onTermination = onTermination
        self.finishRuntime = finishRuntime
        self.save = save
        self.saveAs = saveAs
        self.publishDraft = publishDraft
        self.cleanUpResources = cleanUpResources
        self.makeDraftWriter = makeDraftWriter
        self.draftClock = draftClock
        self.recovery = recovery
        self.lookup = lookup
        self.libraryTitle = libraryTitle
        let loader = WSSEditorProjectLoader()
        self.load = load ?? { try await loader.load($0) }
        self.makeWindow = makeWindow ?? { WSSEditorWindowController(document: $0, onClose: $1) }
        WupsyDelegate.editorCoordinator = self
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.shutdown() } }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            focusObservers.append(
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
                    [weak self] notification in
                    MainActor.assumeIsolated {
                        guard let self, !self.terminated else { return }
                        let editor = Self.document(in: notification.object as? NSWindow) != nil
                        guard editor || name == NSWindow.didBecomeKeyNotification else { return }
                        let focused = editor && name == NSWindow.didBecomeKeyNotification
                        if self.editorHasFocus != focused { self.editorHasFocus = focused }
                    }
                })
        }
        focusObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSWindow.didUpdateNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleCommandRefresh() }
            })
    }

    private func currentCommandContext() -> CommandContext {
        let window = keyWindow()
        let modal = NSApp?.modalWindow != nil
        guard let window, let commands = WSSEditorCommands.inWindow(window) else {
            // New Wallpaper also depends on dialogs outside the editor.
            return publishDraft != nil && (modal || window?.attachedSheet != nil)
                ? .creationBlocked : .none
        }
        return .editor(
            ObjectIdentifier(window), ObjectIdentifier(commands.document),
            commands.input, blocked: modal || commands.hasSheet)
    }

    private func scheduleCommandRefresh() {
        guard !terminated, !commandRefreshPending, currentCommandContext() != commandContext else {
            return
        }
        commandRefreshPending = true
        // didUpdate can run inside SwiftUI. Recheck after the update without
        // retaining a window or routing any commands through this snapshot.
        DispatchQueue.main.async { [weak self] in
            guard let self, !terminated else { return }
            commandRefreshPending = false
            let current = currentCommandContext()
            guard current != commandContext else { return }
            commandContext = current
            objectWillChange.send()
        }
    }
    deinit {
        for observer in focusObservers { NotificationCenter.default.removeObserver(observer) }
        if let terminationObserver {
            NotificationCenter.default.removeObserver(terminationObserver)
        }
    }
    var canCreateWallpaper: Bool {
        !terminated && !maintenanceClosed && maintenance.allowsNewOperations && !quitting
            && !creatingWallpaper && publishDraft != nil
            && NSApp?.modalWindow == nil && keyWindow()?.attachedSheet == nil
            && (activeCommands?.permitsDocumentCommands ?? true)
    }
    func newWallpaper() async { await newWallpaper(onFirstSave: nil) }

    /// Optional presentation follow-up for this draft's first successful library publication.
    func newWallpaper(onFirstSave: ((UUID) -> Void)?) async {
        guard !maintenanceClosed, maintenance.allowsMutation else { return }
        (try? await maintenance.withMutationAsync {

            guard canCreateWallpaper, activeDocument?.finishEditing() ?? true else { return }
            creatingWallpaper = true
            defer {
                creatingWallpaper = false
                creationTask = nil
            }
            let task = Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    let url: URL?
                    if let chooseNewImage {
                        url = await chooseNewImage()
                    } else {
                        let panel = NSOpenPanel()
                        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff]
                        panel.allowsMultipleSelection = false
                        panel.canChooseDirectories = false
                        panel.prompt = EditorText.newWallpaperPanel.text
                        NSApp.activate(ignoringOtherApps: true)
                        url = await withTaskCancellationHandler(
                            operation: {
                                await withCheckedContinuation { continuation in
                                    let parent = [NSApp.keyWindow, NSApp.mainWindow].compactMap {
                                        $0
                                    }
                                    .first { $0.isVisible && $0.canBecomeMain }
                                    if let parent {
                                        panel.beginSheetModal(for: parent) { result in
                                            continuation.resume(
                                                returning: result == .OK ? panel.url : nil)
                                        }
                                    } else {
                                        panel.begin { result in
                                            continuation.resume(
                                                returning: result == .OK ? panel.url : nil)
                                        }
                                    }
                                }
                            }, onCancel: { Task { @MainActor in panel.cancel(nil) } })
                    }
                    guard let url else { return }
                    try Task.checkCancellation()
                    let project = try await draftPreparation.create(image: url)
                    do {
                        try Task.checkCancellation()
                        guard !terminated, !maintenanceClosed, !quitting, maintenance.allowsMutation
                        else { throw CancellationError() }
                        try await presentDraft(project, onFirstSave: onFirstSave)
                    } catch {
                        try project.handle.draftOwner?.discard()
                        throw error
                    }
                } catch is CancellationError {} catch {
                    guard !terminated else { return }
                    if let presentCreationError {
                        await presentCreationError(error)
                        return
                    }
                    let alert = NSAlert()
                    alert.messageText = EditorText.createError.text
                    alert.informativeText = EditorErrorPresentation.message(error)
                    if let window = NSApp?.keyWindow {
                        await alert.beginSheetModal(for: window)
                    } else {
                        MessageAlert.show(alert)
                    }
                }
            }
            creationTask = task
            await task.value

        })
    }
    // Both creation entry points use the same draft/session and publication lifecycle.
    private func presentDraft(
        _ project: WSSLoadedEditorProject, source: Wallpaper? = nil,
        replacement: WSSImageReplacementTarget? = nil,
        onFirstSave: ((UUID) -> Void)? = nil,
        restoring: (restoration: EditorDraftRestoration, writer: EditorDraftWriter)? = nil
    ) async throws {
        let id = project.handle.id
        guard sessions[id] == nil, pending[id] == nil else {
            throw WSSSaveAsError.collision
        }
        let document = makeDocument(project)
        if let publishDraft {
            document.publishDraft = { snapshot in
                let receipt = try await publishDraft(snapshot)
                onFirstSave?(receipt.project.handle.id)
                return receipt
            }
        }
        document.libraryImageSource = source
        document.libraryImageReplacement = replacement
        if let restoring { try document.restore(restoring.restoration) }
        document.didPublishDraft = { [weak self, weak document] targetID in
            guard let self, let document,
                let oldID = sessions.first(where: { $0.value.document === document })?.key,
                oldID != targetID, let session = sessions.removeValue(forKey: oldID)
            else { return }
            sessions[targetID] = session
        }
        configureSaveAs(document)
        let window: any WSSEditorWindow
        do {
            window = try makeWindow(document) { [weak self, weak document] in
                guard let self, let document,
                    let key = sessions.first(where: { $0.value.document === document })?.key
                else { return }
                windowClosed(wallpaperID: key)
            }
        } catch {
            document.close()
            documentDrains.track(
                Task { await document.closeAndDrainForMaintenance() })
            await document.waitForDraftCleanup()
            throw error
        }
        sessions[id] = makeSession(
            document, window, restored: restoring.map { ($0.restoration.draft, $0.writer) })
        if let session = sessions[id] { present(session) }
    }

    /// Opens a draft of an earlier run after the user asked for it. Until an editor has taken
    /// it over, every failure leaves draft, library and original as they were. Two requests
    /// for the same draft lead to one editor.
    func restoreDraft(_ id: UUID) async throws -> RestoredDraft {
        guard !maintenanceClosed else { throw MaintenanceError.restartRequired }
        return try await maintenance.withMutationAsync {
            guard !terminated, !maintenanceClosed, !quitting, maintenance.allowsMutation,
                let recovery, let makeDraftWriter
            else { throw CancellationError() }
            if let session = sessions.values.first(where: { $0.restored == id }) {
                present(session)
                return .alreadyOpen
            }
            if let running = restoring[id] {
                _ = try await running.value
                return .alreadyOpen
            }
            let task = Task { @MainActor [weak self] in
                guard let self else { throw CancellationError() }
                defer { restoring[id] = nil }
                let claim = try await recovery.claim(id)
                do {
                    return try await restore(claim, recovery, makeDraftWriter())
                } catch {
                    await recovery.release(claim)
                    throw error
                }
            }
            restoring[id] = task
            return try await task.value
        }
    }
    private func checkRestoring() throws {
        try Task.checkCancellation()
        guard !terminated, !maintenanceClosed, !quitting, maintenance.allowsMutation else {
            throw CancellationError()
        }
    }
    private func restore(
        _ claim: EditorDraftClaim, _ recovery: EditorDraftRecovery, _ writer: EditorDraftWriter
    ) async throws -> RestoredDraft {
        try checkRestoring()
        if claim.original == .unchanged, let wallpaper = claim.wallpaper,
            try await restore(claim, into: wallpaper, recovery, writer)
        {
            return .original
        }
        let project = try await recovery.independentProject(of: claim)
        do {
            try claim.folder.hooks.restore(.projectPrepared)
            try checkRestoring()
            // The current original first, so that the draft ends up in front of it.
            var original = CurrentOriginal.none
            var state = claim.original
            if state == .unchanged { state = .changed }
            if state == .changed, let wallpaper = claim.wallpaper {
                do {
                    try await open(wallpaperID: wallpaper.id)
                    original = .opened
                } catch { original = .failed(error) }
                try checkRestoring()
            }
            try await writer.adopt(claim)
            try claim.folder.hooks.restore(.adopted)
            try checkRestoring()
            // The way for large drafts only adds wallpapers and replaces none.
            let bytes = claim.manifest.info.resources.reduce(0) { $0 + $1.content.bytes }
            let replacement =
                bytes <= WSSSaveAsPreparation.projectLimit ? claim.replacement : nil
            try await presentDraft(
                project, source: replacement?.wallpaper, replacement: replacement,
                restoring: (restoration(of: claim, .independent(state)), writer))
            try await finishRestoring(claim, writer)
            return .independent(original: original)
        } catch {
            try? project.handle.draftOwner?.discard()
            throw error
        }
    }
    /// `false` if the draft does not fit the original after all.
    private func restore(
        _ claim: EditorDraftClaim, into wallpaper: Wallpaper, _ recovery: EditorDraftRecovery,
        _ writer: EditorDraftWriter
    ) async throws -> Bool {
        let id = wallpaper.id
        guard !saveAsReservations.contains(id) else { throw WSSSaveAsError.busy }
        if let request = pending[id] { try? await request.task.value }
        try checkRestoring()
        try checkIsUnedited(id)
        // Opening the original normally in the meantime waits for this editor.
        let token = UUID()
        let task = Task { @MainActor [weak self] () -> Bool in
            guard let self else { throw CancellationError() }
            defer { if pending[id]?.token == token { pending[id] = nil } }
            let project = try await load(lookup(id))
            guard let insertion = try await recovery.insertion(of: claim, into: project) else {
                return false
            }
            try claim.folder.hooks.restore(.projectPrepared)
            let document = makeDocument(project)
            let window: any WSSEditorWindow
            do {
                do { try document.restore(restoration(of: claim, .original), insertion) } catch {
                    // More than one editor session may hold; an independent wallpaper has its
                    // files in a project folder instead.
                    document.close()
                    return false
                }
                try await writer.adopt(claim)
                try claim.folder.hooks.restore(.adopted)
                try checkRestoring()
                try checkIsUnedited(id)
                configureSaveAs(document)
                // Shows the original without any change, so nothing is lost.
                sessions[id]?.window.close()
                guard sessions[id] == nil else {
                    throw EditorDraftRecoveryError.originalIsEdited
                }
                window = try makeWindow(document) { [weak self] in
                    self?.windowClosed(wallpaperID: id)
                }
            } catch {
                document.close()
                documentDrains.track(Task { await document.closeAndDrainForMaintenance() })
                throw error
            }
            sessions[id] = makeSession(
                document, window, restored: (claim.folder.id, writer))
            if let session = sessions[id] { present(session) }
            try await finishRestoring(claim, writer)
            return true
        }
        let request = Task {
            try await withTaskCancellationHandler {
                _ = try await task.value
            } onCancel: {
                task.cancel()
            }
        }
        pending[id] = Pending(token: token, task: request)
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }
    private func checkIsUnedited(_ id: UUID) throws {
        guard let document = sessions[id]?.document else { return }
        guard !document.isDirty, !document.saving, !document.saveAsBusy,
            !document.importingImage, !document.isResolvingClose, !document.interactionLocked,
            !document.hasActivePaintInteraction, document.hasInputDraft?() != true
        else { throw EditorDraftRecoveryError.originalIsEdited }
    }
    private func restoration(
        of claim: EditorDraftClaim, _ kind: EditorDraftRestoration.Kind
    ) -> EditorDraftRestoration {
        EditorDraftRestoration(
            draft: claim.folder.id, kind: kind,
            savedAt: Date(timeIntervalSince1970: Double(claim.manifest.info.savedAt)))
    }
    private func finishRestoring(_ claim: EditorDraftClaim, _ writer: EditorDraftWriter)
        async throws
    {
        // The editor is open: nothing from here on takes it back.
        try? claim.folder.hooks.restore(.opened)
        await writer.finishRestoring()
        try? claim.folder.hooks.restore(.finished)
    }
    func open(wallpaperID id: UUID) async throws {
        guard !maintenanceClosed else { throw MaintenanceError.restartRequired }
        try await maintenance.withMutationAsync {

            guard !terminated, !maintenanceClosed, !quitting, maintenance.allowsMutation else {
                throw CancellationError()
            }
            guard !saveAsReservations.contains(id) else { throw WSSSaveAsError.busy }
            if let session = sessions.values.first(where: {
                $0.document.libraryImageSource?.id == id
            }) {
                present(session)
                return
            }
            if let session = sessions[id] {
                present(session)
                return
            }
            if let request = pending[id] {
                try await request.task.value
                return
            }
            let wallpaper = try lookup(id)
            guard wallpaper.id == id, wallpaper.canOpenInEditor else {
                throw WSSEditorOpenError.unavailable
            }
            let token = UUID()
            let task = Task { @MainActor [weak self] in
                guard let self else { throw CancellationError() }
                do {
                    let project: WSSLoadedEditorProject
                    let replacement: WSSImageReplacementTarget?
                    if wallpaper.kind == .image {
                        (project, replacement) = try await draftPreparation.create(
                            libraryImage: wallpaper)
                    } else {
                        project = try await load(wallpaper)
                        replacement = nil
                    }
                    try Task.checkCancellation()
                    guard !terminated, !quitting, pending[id]?.token == token else {
                        throw CancellationError()
                    }
                    let current = try lookup(id)
                    guard current.id == wallpaper.id, current.managed == wallpaper.managed,
                        current.root == wallpaper.root, current.path == wallpaper.path,
                        current.sceneSource == wallpaper.sceneSource
                    else { throw WSSEditorOpenError.unavailable }
                    if wallpaper.kind == .image {
                        try await presentDraft(project, source: wallpaper, replacement: replacement)
                        pending[id] = nil
                        return
                    }
                    let document = makeDocument(project)
                    configureSaveAs(document)
                    let window = try makeWindow(document) { [weak self] in
                        self?.windowClosed(wallpaperID: id)
                    }
                    sessions[id] = makeSession(document, window)
                    pending[id] = nil
                    if let session = sessions[id] { present(session) }
                } catch {
                    if pending[id]?.token == token { pending[id] = nil }
                    throw error
                }
            }
            pending[id] = Pending(token: token, task: task)
            try await task.value

        }
    }
    private func makeDocument(_ project: WSSLoadedEditorProject) -> WSSEditorDocument {
        let document = WSSEditorDocument(project: project, save: save)
        document.cleanUpResources = cleanUpResources
        return document
    }
    private func makeSession(
        _ document: WSSEditorDocument, _ window: any WSSEditorWindow, order: Int? = nil,
        restored: (draft: UUID, writer: EditorDraftWriter)? = nil
    ) -> Session {
        if order == nil { sessionOrder += 1 }
        let drafts = makeDraftWriter.map { makeWriter in
            EditorDraftAutosave(
                document: document, writer: restored?.writer ?? makeWriter(), clock: draftClock,
                continuesDraft: restored != nil
            ) { [weak self] in self?.name(of: $0) ?? $0.project.handle.wallpaper.title }
        }
        if let drafts {
            document.didDecideDiscard = { [weak drafts] in await drafts?.discard() }
        }
        return Session(
            order: order ?? sessionOrder, document: document, window: window,
            observation: document.objectWillChange.sink { [weak self] _ in
                self?.objectWillChange.send()
            },
            drafts: drafts, restored: restored?.draft)
    }
    /// The Library name wins, so a rename there is visible; a new wallpaper has no record.
    private func name(of document: WSSEditorDocument) -> String {
        libraryTitle(document.libraryImageSource?.id ?? document.project.handle.id)
            ?? document.project.handle.wallpaper.title
    }
    private func present(_ session: Session) {
        guard !terminated, !session.document.closed else { return }
        session.window.focus()
    }
    /// Open editors in opening order. Equal names are numbered so each stays selectable.
    var openEditors: [OpenEditor] {
        var used: Set<String> = []
        return sessions.sorted { $0.value.order < $1.value.order }.map { id, session in
            // The Library name wins, so a rename there is visible; a draft has no record.
            // Only the in-memory list is read: this runs on every menu update.
            let document = session.document
            let title =
                libraryTitle(document.libraryImageSource?.id ?? id)
                ?? document.project.handle.wallpaper.title
            let base =
                document.restoration == nil ? title : EditorDraftText.restoredName.format(title)
            var name = base
            var number = 1
            while !used.insert(name).inserted {
                number += 1
                name = "\(base) (\(number))"
            }
            return OpenEditor(
                id: session.order, name: name, restoration: document.restoration)
        }
    }
    /// In opening order.
    var draftAutosaves: [EditorDraftAutosave] {
        sessions.values.sorted { $0.order < $1.order }.compactMap(\.drafts)
    }
    func openDraftIDs() async -> Set<UUID> {
        var result: Set<UUID> = []
        for drafts in draftAutosaves {
            if let id = await drafts.writer.draftID { result.insert(id) }
        }
        return result
    }
    /// Stores what is not in the drafts yet. Never waited for, see docs/EDITOR-DRAFTS.md.
    func backUpDraftsNow() {
        for drafts in draftAutosaves { drafts.backUpNow() }
    }
    /// Quitting was cancelled: every editor that stays open is protected again.
    func resumeDrafts() {
        // An editor that is being closed on its own keeps its decision.
        for session in sessions.values where !session.document.isResolvingClose {
            session.drafts?.resume()
        }
    }
    /// Call before the document is closed. The draft goes only if nothing unsaved is left
    /// or the changes were deliberately discarded.
    private func endDrafts(_ session: Session, takenOver: Bool = false) {
        guard let ending = session.drafts?.end(takenOver: takenOver) else { return }
        let id = UUID()
        draftEndings[id] = ending
        Task { [weak self] in
            await ending.value
            self?.draftEndings[id] = nil
        }
    }
    /// A slow or missing volume must not keep Wupsy from quitting.
    private func finishDraftEndings() async {
        let endings = Array(draftEndings.values)
        guard !endings.isEmpty else { return }
        await EditorDraftAutosave.wait(for: endings, atMost: draftClock.longestWait)
    }
    /// Brings an existing editor forward; never opens or reloads one.
    func showEditor(_ id: Int) {
        guard let session = sessions.values.first(where: { $0.order == id }) else { return }
        present(session)
    }
    private func configureSaveAs(_ document: WSSEditorDocument) {
        document.maintenance = maintenance
        guard saveAs != nil else { return }
        document.requestSaveAs = { [weak self, weak document] in
            guard let self, let document else { return false }
            return await self.saveAs(document: document)
        }
    }
    func saveAs(document: WSSEditorDocument) async -> Bool {
        guard !maintenanceClosed, maintenance.allowsMutation else { return false }
        // Before the name request and before saveAsBusy: nothing may be created, and
        // a valid draft must reach the model while the controls still accept it.
        if document.canSaveAs, !terminated, !quitting,
            sessions[document.project.handle.id]?.document === document,
            document.finishInputInteractions() == .rejected
        {
            await document.presentInvalidInput?()
            return false
        }
        return
            (try? await maintenance.withMutationAsync {

                activeSaveAs += 1
                defer {
                    activeSaveAs -= 1
                    if activeSaveAs == 0 {
                        let waiters = saveAsWaiters
                        saveAsWaiters.removeAll()
                        for waiter in waiters { waiter.resume() }
                    }
                }
                let sourceID = document.project.handle.id
                guard document.canSaveAs, !terminated, !quitting,
                    sessions[sourceID]?.document === document, let saveAs
                else { return false }
                document.saveAsBusy = true
                var reserved: UUID?
                defer { if let reserved { saveAsReservations.remove(reserved) } }
                defer {
                    document.saveAsBusy = false
                    document.interactionLocked = false
                }
                do {
                    let receipt: WSSSaveAsReceipt
                    if let committed = document.committedCopy {
                        guard committed.revision == document.state.workingRevision else {
                            await document.presentMessage?(
                                EditorText.copyAlreadyCreated.text,
                                EditorText.copyAlreadyCreatedHint.text
                            )
                            return false
                        }
                        receipt = committed.receipt
                        document.interactionLocked = true
                    } else {
                        let defaultName = try lookup(sourceID).title + " Copy"
                        guard let name = await document.chooseSaveAsName?(defaultName) else {
                            return false
                        }
                        _ = try WSSSaveAsSnapshot.title(name)
                        guard !document.closed, !terminated, !quitting,
                            sessions[sourceID]?.document === document,
                            document.finishEditing(), !document.importingImage, !document.saving
                        else { return false }
                        document.interactionLocked = true
                        let snapshot = try WSSSaveAsSnapshot(
                            document: document.state.workingModel, state: document.state,
                            source: document.project.handle, name: name)
                        reserved = snapshot.destinationID
                        saveAsReservations.insert(snapshot.destinationID)
                        receipt = try await saveAs(snapshot)
                        // Retain the committed result before any fallible editor takeover.
                        document.committedCopy = (receipt, snapshot.revision)
                    }
                    guard !terminated, !document.closed, !quitting,
                        let session = sessions[sourceID], session.document === document,
                        sessions[receipt.project.handle.id] == nil,
                        pending[receipt.project.handle.id] == nil
                    else { throw WSSSaveAsError.invalid }
                    let target = try lookup(receipt.project.handle.id)
                    let expected = receipt.project.handle.wallpaper
                    guard target.id == expected.id, target.managed == expected.managed,
                        target.sceneSource == expected.sceneSource, target.path == expected.path,
                        target.root == expected.root
                    else { throw WSSSaveAsError.invalid }
                    let replacement = makeDocument(receipt.project)
                    replacement.playing = document.playing
                    let index = document.selectedLayer
                    if replacement.identity.layers.indices.contains(index) {
                        if let address = document.effectAddress,
                            replacement.identity.layers[index].effects.indices.contains(
                                address.effectIndex)
                        {
                            replacement.selection = .effect(
                                replacement.identity.layers[index].id,
                                replacement.identity.layers[index].effects[address.effectIndex])
                        } else {
                            replacement.selection = .layer(replacement.identity.layers[index].id)
                        }
                    }
                    configureSaveAs(replacement)
                    replacement.saveAsBusy = true
                    replacement.interactionLocked = true
                    defer {
                        replacement.saveAsBusy = false
                        replacement.interactionLocked = false
                    }
                    let targetID = receipt.project.handle.id
                    do {
                        try session.window.replaceDocument(replacement) { [weak self] in
                            self?.windowClosed(wallpaperID: targetID)
                        }
                    } catch {
                        replacement.close()
                        throw error
                    }
                    sessions.removeValue(forKey: sourceID)
                    sessions[targetID] = makeSession(
                        replacement, session.window, order: session.order)
                    // The copy holds exactly this state and is open now.
                    endDrafts(session, takenOver: true)
                    document.close()
                    documentDrains.track(Task { await document.closeAndDrainForMaintenance() })
                    if !receipt.warnings.isEmpty {
                        await replacement.presentMessage?(
                            EditorText.copyWarning.text, receipt.warnings.joined(separator: "\n"))
                    }
                    return true
                } catch {
                    if document.committedCopy != nil {
                        await document.presentMessage?(
                            EditorText.copyCreated.text,
                            EditorText.copySwitchHint.text
                        )
                    } else {
                        let message: String
                        if let error = error as? WSSSaveAsError {
                            message = EditorText.saveAsDetail(error)
                        } else {
                            message = EditorErrorPresentation.message(WSSSaveAsError.invalid)
                        }
                        await document.presentMessage?(EditorText.copyError.text, message)
                    }
                    return false
                }

            }) ?? false
    }
    private func windowClosed(wallpaperID id: UUID) {
        if let session = sessions.removeValue(forKey: id) {
            let document = session.document
            endDrafts(session)
            document.close()
            documentDrains.track(Task { await document.closeAndDrainForMaintenance() })
        }
    }
    func close(wallpaperID id: UUID) {
        pending[id]?.task.cancel()
        guard !quitting, sessions[id]?.document.saveAsBusy != true else { return }
        sessions[id]?.window.close()
    }
    static func document(in window: NSWindow?) -> WSSEditorDocument? {
        var candidate = window
        while let window = candidate {
            if let controller = window.windowController as? WSSEditorWindowController {
                return controller.editorDocument
            }
            candidate = window.parent
        }
        return nil
    }
    var activeDocument: WSSEditorDocument? { Self.document(in: keyWindow()) }
    var activeCommands: WSSEditorCommands? { .inWindow(keyWindow()) }
    enum MaintenanceCloseResult: Equatable { case approved, cancelled, failure }
    private func cancelAndDrainPending() async {
        let creation = creationTask
        let requests = pending.values.map(\.task)
        creation?.cancel()
        for request in requests { request.cancel() }
        let restores = Array(restoring.values)
        for restore in restores { restore.cancel() }
        for restore in restores { _ = try? await restore.value }
        await creation?.value
        for request in requests { _ = try? await request.value }
        if activeSaveAs > 0 {
            await withCheckedContinuation { saveAsWaiters.append($0) }
        }
    }
    // Before the normal-mutation drain: cancel dialogs/open/create tasks which
    // otherwise need user input. Do not permanently terminate or close documents.
    func cancelPendingForMaintenance() async throws {
        guard maintenance.state == .restoreFreezing, !quitting, !terminated,
            !maintenanceClosed
        else { throw MaintenanceError.invalidTransition }
        quitting = true
        defer { quitting = false }
        await cancelAndDrainPending()
    }
    private func resolveAllChanges(
        _ previous: WSSEditorApproval? = nil, isFinal: Bool = true
    ) async -> Bool {
        await cancelAndDrainPending()
        let documents = sessions.sorted { $0.key.uuidString < $1.key.uuidString }.map {
            $0.value.document
        }
        let originalLocks = documents.map { $0.saving ? false : $0.operationInteractionLocked }
        defer {
            for (document, locked) in zip(documents, originalLocks) {
                document.interactionLocked = locked
            }
        }
        var rejected: [WSSEditorDocument] = []
        for document in documents {
            guard !document.isResolvingClose else { return false }
            switch document.finishInputInteractions() {
            case .finished: break
            case .rejected: rejected.append(document)
            case .blocked: return false
            }
        }
        // Locking would disable a rejected draft's field before its dialog.
        for document in documents where !rejected.contains(where: { $0 === document }) {
            document.interactionLocked = true
        }
        // Finishing the inputs may have changed something.
        backUpDraftsNow()
        for document in documents {
            if previous?.covers(document) == true {
                // Not asked again. Only quitting makes the earlier answer final.
                if isFinal, document.isDirty { await document.didDecideDiscard?() }
            } else {
                guard await document.resolveChanges(isFinal: isFinal) else { return false }
            }
        }
        return true
    }
    /// Documents already decided in `previous` and unchanged since are not asked again.
    func approveTermination(_ previous: WSSEditorApproval? = nil) async -> Bool {
        let approved = await approveChanges(previous, isFinal: true) != nil
        if !approved { resumeDrafts() }
        return approved
    }
    /// Asks about unsaved changes as before quitting, but closes nothing. Nil if the
    /// user cancelled or an editor is busy.
    /// Only a final approval discards drafts; without a quit it would be too early.
    func approveChanges(
        _ previous: WSSEditorApproval? = nil, isFinal: Bool = false
    ) async -> WSSEditorApproval? {
        if maintenance.state == .restartRequired { return WSSEditorApproval([]) }
        guard !quitting, activeSaveAs == 0 else { return nil }
        quitting = true
        defer { quitting = false }
        guard await resolveAllChanges(previous, isFinal: isFinal) else { return nil }
        // Only now: a cancelled quit keeps every draft.
        for session in sessions.values { session.document.discardInputDraft?() }
        return WSSEditorApproval(sessions.values.map(\.document))
    }
    /// False after new edits, in a new unsaved editor and while any editor is busy.
    func isUnchanged(since approval: WSSEditorApproval) -> Bool {
        !quitting && !creatingWallpaper && pending.isEmpty && activeSaveAs == 0
            && restoring.isEmpty && sessions.values.allSatisfy { approval.covers($0.document) }
    }
    func resolveAndCloseAllForMaintenance(
        beforeClosing: () -> Bool = { true }
    ) async -> MaintenanceCloseResult {
        guard !terminated, !maintenanceClosed, !quitting else { return .failure }
        quitting = true
        let initiallyOpen = sessions.values.map(\.document)
        let originalMaintenanceLocks = initiallyOpen.map(\.maintenanceInteractionLocked)
        // Commit valid drafts while they still can reach the model. A rejected one
        // stays unlocked: disabling its field would end it before the dialog.
        for document in initiallyOpen where document.finishInputInteractions() != .rejected {
            document.maintenanceInteractionLocked = true
        }
        defer {
            quitting = false
            for (document, locked) in zip(initiallyOpen, originalMaintenanceLocks) {
                document.maintenanceInteractionLocked = locked
            }
        }
        defer { if !maintenanceClosed { resumeDrafts() } }
        do {
            return try await maintenance.resolveEditors {
                guard await self.resolveAllChanges() else { return .cancelled }
                await self.maintenance.drainMutations()
                guard beforeClosing() else { return .cancelled }
                self.maintenanceClosed = true
                let approved = self.sessions
                self.sessions.removeAll()
                for session in approved.values {
                    self.endDrafts(session)
                    // Mark closed before NSWindow.close so Don't Save is not prompted twice.
                    session.document.close()
                    session.window.close()
                    await session.document.closeAndDrainForMaintenance()
                }
                await self.documentDrains.cancelAndDrain()
                await self.finishDraftEndings()
                return .approved
            }
        } catch { return .failure }
    }
    func finishTermination() async {
        let documents = sessions.values.map(\.document)
        await cancelAndDrainPending()
        let creation = creationTask
        shutdown()
        await creation?.value
        for document in documents { await document.closeAndDrainForMaintenance() }
        await documentDrains.cancelAndDrain()
        await finishDraftEndings()
        await finishRuntime()
    }
    func shutdown() {
        guard !terminated else { return }
        terminated = true
        creationTask?.cancel()
        onTermination()
        for request in pending.values { request.task.cancel() }
        for restore in restoring.values { restore.cancel() }
        // Pending entries remove themselves only when their tasks actually end.
        let existing = sessions
        sessions.removeAll()
        for session in existing.values {
            endDrafts(session)
            session.document.close()
            session.window.close()
            // Also awaited if `finishTermination` runs only after this.
            let document = session.document
            documentDrains.track(Task { await document.closeAndDrainForMaintenance() })
        }
    }
}

@MainActor
final class WSSEditorWindowController: NSWindowController, NSWindowDelegate, WSSEditorWindow,
    NSToolbarDelegate, NSToolbarItemValidation
{
    private(set) var editorDocument: WSSEditorDocument
    private var observation: AnyCancellable?
    private var draftObservations: Set<AnyCancellable> = []
    private var inputDraft = false
    private var appearanceObservation: AnyCancellable?
    let appearance: WupsyAppearance
    private var approvedClose = false
    private var closing = false
    private var onClose: (() -> Void)?
    private let sizePreferences: WSSEditorWindowSize
    private var adjustingWindowSize = false
    private var suppressUserResize = false
    private var userResizing = false
    private var fullScreenTransition = false
    init(
        document: WSSEditorDocument, onClose: @escaping () -> Void,
        sizePreferences: WSSEditorWindowSize = .init(), appearance: WupsyAppearance? = nil
    ) {
        self.appearance = appearance ?? .shared
        self.sizePreferences = sizePreferences
        editorDocument = document
        self.onClose = onClose
        let window = WSSEditorNativeWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered,
            defer: false)
        window.editorDocument = document
        window.title = EditorText.windowTitle.format(document.project.handle.wallpaper.title)
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.isReleasedWhenClosed = false
        window.acceptsMouseMovedEvents = true
        window.isRestorable = false
        window.tabbingMode = .disallowed
        // Full-frame autosaving stays off: only the shared user-selected size is persisted.
        super.init(window: window)
        window.delegate = self
        let toolbar = NSToolbar(identifier: "WSSEditor")
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        appearanceObservation = self.appearance.$scale.dropFirst().sink { [weak self] scale in
            guard let self, let toolbar = self.window?.toolbar else { return }
            for item in toolbar.items { self.applyToolbarScale(scale, to: item) }
        }
        let visible =
            (NSApp.keyWindow?.screen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        constrainWindow(to: visible, restoringSize: true)
        // Construct native canvases only after the final initial frame is known.
        window.contentView = NSHostingView(
            rootView: WupsyAppearanceScope(self.appearance) {
                WSSEditorView(document: document)
            })
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenParametersChanged(_:)),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        for name in [
            NSControl.textDidChangeNotification, NSControl.textDidEndEditingNotification,
            WSSParameterTextField.Coordinator.didConfirm,
        ] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(inputDraftChanged(_:)), name: name, object: nil)
        }
        bindDocument(document)
    }
    /// Screen adjustments never write preferences or reload another editor's latest size.
    func constrainWindow(to visible: NSRect, restoringSize: Bool = false) {
        guard let window, !adjustingWindowSize, !fullScreenTransition,
            !window.styleMask.contains(.fullScreen),
            visible.width.isFinite, visible.height.isFinite,
            visible.width > 0, visible.height > 0
        else { return }
        let minimum = window.frameRect(
            forContentRect: NSRect(origin: .zero, size: WSSEditorWindowSize.minimumContent)
        ).size
        let effectiveMinimum = WSSEditorWindowSize.bounded(
            minimum, available: visible.size, minimum: .zero)
        adjustingWindowSize = true
        if userResizing { suppressUserResize = true }
        defer { adjustingWindowSize = false }
        window.contentMinSize =
            window.contentRect(
                forFrameRect: NSRect(origin: .zero, size: effectiveMinimum)
            ).size
        let frame =
            restoringSize
            ? sizePreferences.initialFrame(in: visible, minimum: minimum)
            : WSSEditorWindowSize.constrained(window.frame, to: visible, minimum: minimum)
        if frame != window.frame {
            window.setFrame(frame, display: window.isVisible)
        }
    }
    private func constrainWindowToCurrentScreen() {
        guard let screen = window?.screen ?? NSScreen.main else { return }
        constrainWindow(to: screen.visibleFrame)
    }
    @objc private func screenParametersChanged(_ notification: Notification) {
        constrainWindowToCurrentScreen()
    }
    func windowDidChangeScreen(_ notification: Notification) { constrainWindowToCurrentScreen() }
    func windowWillStartLiveResize(_ notification: Notification) {
        userResizing = true
        suppressUserResize =
            adjustingWindowSize || fullScreenTransition
            || window?.styleMask.contains(.fullScreen) == true
    }
    func windowDidEndLiveResize(_ notification: Notification) {
        defer { userResizing = false }
        guard userResizing, let window, !suppressUserResize, !adjustingWindowSize,
            !fullScreenTransition,
            !window.styleMask.contains(.fullScreen)
        else { return }
        sizePreferences.recordUserSize(window.frame.size)
    }
    func windowShouldZoom(_ window: NSWindow, toFrame newFrame: NSRect) -> Bool {
        if !adjustingWindowSize, !fullScreenTransition, !window.styleMask.contains(.fullScreen) {
            sizePreferences.recordUserSize(newFrame.size)
        }
        return true
    }
    /// Controls are off while a sheet is open. What was drawn meanwhile has to be drawn again,
    /// also when the sheet itself changed nothing in the document.
    func windowDidEndSheet(_ notification: Notification) {
        guard !editorDocument.closed else { return }
        editorDocument.objectWillChange.send()
    }
    func windowWillEnterFullScreen(_ notification: Notification) { fullScreenTransition = true }
    func windowDidEnterFullScreen(_ notification: Notification) { fullScreenTransition = false }
    func windowWillExitFullScreen(_ notification: Notification) { fullScreenTransition = true }
    func windowDidExitFullScreen(_ notification: Notification) {
        fullScreenTransition = false
        constrainWindowToCurrentScreen()
    }
    func windowDidFailToEnterFullScreen(_ window: NSWindow) { fullScreenTransition = false }
    func windowDidFailToExitFullScreen(_ window: NSWindow) { fullScreenTransition = false }

    private var focusedParameterInput: (WSSParameterTextField.Coordinator, NSTextField)? {
        guard let editor = window?.firstResponder as? NSTextView, editor.isFieldEditor,
            let field = editor.delegate as? NSTextField,
            let coordinator = field.delegate as? WSSParameterTextField.Coordinator
        else { return nil }
        return (coordinator, field)
    }
    // Typing publishes no model change, but it can enable Revert to Saved.
    @objc private func inputDraftChanged(_ notification: Notification) {
        guard let field = notification.object as? NSTextField, field.window === window else {
            return
        }
        let draft = editorDocument.hasInputDraft?() == true
        guard draft != inputDraft else { return }
        inputDraft = draft
        editorDocument.objectWillChange.send()
        window?.toolbar?.validateVisibleItems()
    }
    /// A warning with a single OK button.
    private func presentNotice(_ title: String, _ hint: String) async {
        guard let window, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = hint
        let keys = WSSDismissKeys(frame: .zero)
        keys.button = alert.addButton(withTitle: ProductText.ok.text)
        alert.accessoryView = keys
        await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { _ in continuation.resume() }
        }
    }
    private func bindDocument(_ document: WSSEditorDocument) {
        let window = self.window
        observation = document.$snapshot.sink { [weak window, weak document] snapshot in
            guard let document else { return }
            window?.isDocumentEdited =
                snapshot.state.isDirty || document.project.handle.origin == .draft
            window?.title = EditorText.windowTitle.format(document.project.handle.wallpaper.title)
        }
        observeDraft(of: document)
        document.finishInput = { [weak window] in
            guard let window else { return true }
            // Selection is also driven by native List/AX navigation. Only an actual
            // text editor needs to resign (and validate); keep other focus intact.
            guard let text = window.firstResponder as? NSText, text.isEditable else { return true }
            return window.makeFirstResponder(nil)
        }
        inputDraft = false
        document.hasInputDraft = { [weak self] in
            guard let (coordinator, field) = self?.focusedParameterInput else { return false }
            return coordinator.hasDraft(in: field)
        }
        document.discardInputDraft = { [weak self] in
            guard let (coordinator, field) = self?.focusedParameterInput else { return }
            coordinator.discardDraft(in: field)
        }
        document.hasRejectedDraft = { [weak self] in
            guard let (coordinator, field) = self?.focusedParameterInput else { return false }
            return coordinator.revealsRejectedDraft(in: field)
        }
        document.acceptInput = { [weak self] in
            guard let (coordinator, field) = self?.focusedParameterInput else { return true }
            return coordinator.accept(field)
        }
        document.presentRefusal = { [weak self] title, reason in
            await self?.presentNotice(title, reason)
        }
        document.presentInvalidInput = { [weak self] in
            await self?.presentNotice(
                EditorText.saveBlockedTitle.text, EditorText.saveBlockedHint.text)
        }
        document.presentBlockedResourceAction = { [weak self] in
            await self?.presentNotice(
                EditorText.actionBlockedTitle.text, EditorText.actionBlockedHint.text)
        }
        document.chooseDiscardInvalidInput = { [weak self] in
            guard let window = self?.window else { return false }
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = EditorText.invalidInputTitle.text
            alert.informativeText = EditorText.invalidInputHint.text
            // The first button is the Return default; keep it harmless.
            let cancel = alert.addButton(withTitle: ProductText.cancel.text)
            alert.addButton(withTitle: EditorText.closeWithoutSaving.text).hasDestructiveAction =
                true
            // Return and Escape must both cancel, but a button has one key equivalent
            // and AppKit moves it between the two depending on the localized title.
            let keys = WSSDismissKeys(frame: .zero)
            keys.button = cancel
            alert.accessoryView = keys
            return await withCheckedContinuation { continuation in
                alert.beginSheetModal(for: window) {
                    continuation.resume(returning: $0 == .alertSecondButtonReturn)
                }
                // Presentation lays the buttons out again; mark the default afterwards.
                alert.window.defaultButtonCell = cancel.cell as? NSButtonCell
            }
        }
        document.chooseDependentAdjustment = { [weak self] prompt in
            guard let window = self?.window, window.attachedSheet == nil else { return false }
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = prompt.title
            let rows = prompt.rows.map { "\($0.name): \($0.old) → \($0.new) (\($0.tag))" }
            alert.informativeText = ([prompt.explanation] + rows).joined(separator: "\n\n")
            // Cancel is the harmless default for Return and Escape.
            let cancel = alert.addButton(withTitle: ProductText.cancel.text)
            alert.addButton(withTitle: prompt.applyTitle)
            let keys = WSSDismissKeys(frame: .zero)
            keys.button = cancel
            alert.accessoryView = keys
            return await withCheckedContinuation { continuation in
                alert.beginSheetModal(for: window) {
                    continuation.resume(returning: $0 == .alertSecondButtonReturn)
                }
                alert.window.defaultButtonCell = cancel.cell as? NSButtonCell
            }
        }
        document.choosePathUnlink = { [weak self] prompt in
            guard let window = self?.window, window.attachedSheet == nil else { return false }
            let alert = WSSEditorCoordinator.pathUnlinkAlert(prompt)
            return await withCheckedContinuation { continuation in
                alert.beginSheetModal(for: window) {
                    continuation.resume(returning: $0 == .alertSecondButtonReturn)
                }
                alert.window.defaultButtonCell = alert.buttons.first?.cell as? NSButtonCell
            }
        }
        document.chooseFirstSaveName = { [weak self] proposedName in
            guard let window = self?.window else { return nil }
            return await WSSWallpaperNameRequest.present(
                title: EditorText.saveWallpaper.text, proposedName: proposedName, window: window)
        }
        document.chooseImageFirstSave = { [weak self] proposedName in
            guard let window = self?.window else { return nil }
            return await WSSWallpaperNameRequest.presentImage(
                proposedName: proposedName, window: window)
        }
        document.chooseSaveAsName = { [weak self] proposedName in
            guard let window = self?.window else { return nil }
            return await WSSWallpaperNameRequest.present(
                title: EditorText.saveWallpaperAs.text, proposedName: proposedName, window: window)
        }
        document.chooseMaskFile = { [weak self] in
            guard let window = self?.window else { return nil }
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.png, .jpeg]
            panel.allowsMultipleSelection = false
            panel.canChooseDirectories = false
            panel.canChooseFiles = true
            panel.title = EditorText.maskImportPanel.text
            panel.prompt = EditorText.maskImportPanel.text
            panel.message = EditorText.maskImportHint.text
            return await withCheckedContinuation { continuation in
                panel.beginSheetModal(for: window) { result in
                    continuation.resume(returning: result == .OK ? panel.url : nil)
                }
            }
        }
        document.chooseImageFile = { [weak self] in
            guard let window = self?.window else { return nil }
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff]
            panel.allowsMultipleSelection = false
            panel.canChooseDirectories = false
            panel.canChooseFiles = true
            panel.prompt = EditorText.chooseImage.text
            return await withCheckedContinuation { continuation in
                panel.beginSheetModal(for: window) { result in
                    continuation.resume(returning: result == .OK ? panel.url : nil)
                }
            }
        }
        document.presentMessage = { [weak self] title, detail in
            guard let window = self?.window else { return }
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = detail
            alert.addButton(withTitle: ProductText.ok.text)
            alert.addButton(withTitle: ImportText.copyDetails.text)
            if await alert.beginSheetModal(for: window) == .alertSecondButtonReturn {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(detail, forType: .string)
            }
        }
        document.chooseClose = { [weak self] in
            guard let window = self?.window else { return .cancel }
            let alert = NSAlert()
            alert.messageText = EditorText.closeTitle.text
            alert.informativeText =
                EditorText.closeHint.text
            alert.addButton(withTitle: ProductText.save.text)
            alert.addButton(withTitle: EditorText.dontSave.text)
            alert.addButton(withTitle: ProductText.cancel.text).keyEquivalent = "\u{1b}"
            switch await alert.beginSheetModal(for: window) {
            case .alertFirstButtonReturn: return .save
            case .alertSecondButtonReturn: return .discard
            default: return .cancel
            }
        }
    }
    /// A restored draft stays marked until it is saved. A failed backup is marked as well and
    /// announced once, not at every further attempt.
    private func observeDraft(of document: WSSEditorDocument) {
        draftObservations = []
        let model = document.draftStatus
        // After the change, and never during a SwiftUI update.
        Publishers.Merge3(
            document.$snapshot.map { _ in }, document.$restoration.map { _ in },
            model.$status.map { _ in }
        ).receive(on: DispatchQueue.main).sink { [weak self, weak document] in
            MainActor.assumeIsolated {
                guard let self, let document, document === self.editorDocument, !document.closed
                else { return }
                let subtitle = EditorDraftStatusModel.subtitle(
                    restoration: document.restoration, status: model.status,
                    isUnsaved: document.isDirty)
                if self.window?.subtitle != subtitle { self.window?.subtitle = subtitle }
            }
        }.store(in: &draftObservations)
        model.$status.map { $0?.error != nil }.removeDuplicates().filter { $0 }
            .receive(on: DispatchQueue.main).sink { [weak self, weak document] _ in
                MainActor.assumeIsolated {
                    guard let window = self?.window, let document, document.isDirty,
                        let status = model.status, status.error != nil
                    else { return }
                    NSAccessibility.post(
                        element: window, notification: .announcementRequested,
                        userInfo: [
                            .announcement: EditorDraftStatusContent(status, isUnsaved: true).text,
                            .priority: NSAccessibilityPriorityLevel.medium.rawValue,
                        ])
                }
            }.store(in: &draftObservations)
    }
    func replaceDocument(_ document: WSSEditorDocument, onClose: @escaping () -> Void) throws {
        guard let window, !closing, !approvedClose, !editorDocument.closed else {
            throw WSSSaveAsError.invalid
        }
        func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
            if let match = view as? T { return match }
            return view.subviews.lazy.compactMap { find(type, in: $0) }.first
        }
        if let content = window.contentView {
            document.initialCanvasZoom =
                find(WSSCanvasScrollView.self, in: content)?.presentationZoom
            let preview = find(WSSPreviewHost.self, in: content)
            document.initialPreviewTime = preview?.surface.player?.elapsed ?? 0
            document.previewExpanded = preview?.expandedWindow != nil
        }
        // Shutdown A before constructing B's native surfaces: no parallel player,
        // no old dismantle/shutdown callback is ever rebound to B.
        observation?.cancel()
        editorDocument.close()
        window.contentView = nil
        editorDocument = document
        self.onClose = onClose
        (window as? WSSEditorNativeWindow)?.editorDocument = document
        window.title = EditorText.windowTitle.format(document.project.handle.wallpaper.title)
        window.isDocumentEdited = false
        window.contentView = NSHostingView(
            rootView: WupsyAppearanceScope(self.appearance) {
                WSSEditorView(document: document)
            })
        bindDocument(document)
        window.makeFirstResponder(window.contentView)
        window.makeKeyAndOrderFront(nil)
        // Finish the inherited presentation before takeover completes. A queued
        // viewDidMoveToWindow task is not a completion signal for this operation.
        window.contentView?.layoutSubtreeIfNeeded()
        if document.previewExpanded, let content = window.contentView {
            find(WSSPreviewHost.self, in: content)?.expand()
        }
    }
    private static let saveItem = NSToolbarItem.Identifier("wss.save")
    private static let saveAsItem = NSToolbarItem.Identifier("wss.saveAs")
    private static let revertItem = NSToolbarItem.Identifier("wss.revert")
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.saveItem, Self.saveAsItem, Self.revertItem, .flexibleSpace]
    }
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.saveItem, Self.saveAsItem, Self.revertItem, .flexibleSpace]
    }
    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        let item = WSSAppearanceToolbarItem(itemIdentifier: id)
        if id == Self.saveItem {
            item.label = ProductText.save.text
        } else if id == Self.saveAsItem {
            item.label = EditorText.saveAs.text
            item.toolTip = EditorText.saveAsHelp.text
        } else if id == Self.revertItem {
            item.label = EditorText.revert.text
        } else {
            return nil
        }
        item.paletteLabel = item.label
        applyToolbarScale(appearance.scale, to: item)
        return item
    }
    private func applyToolbarScale(_ scale: WupsyInterfaceScale, to item: NSToolbarItem) {
        let symbol: String
        let accessibility: String
        let action: Selector
        switch item.itemIdentifier {
        case Self.saveItem:
            symbol = "square.and.arrow.down"
            accessibility = EditorText.saveWallpaperAX.text
            action = #selector(saveEditor(_:))
        case Self.saveAsItem:
            symbol = "square.and.arrow.down.on.square"
            accessibility = EditorText.saveCopyAX.text
            action = #selector(saveAsEditor(_:))
        case Self.revertItem:
            symbol = "arrow.uturn.backward"
            accessibility = EditorText.revert.text
            action = #selector(revertEditor(_:))
        default: return
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: accessibility)
        if scale == .standard {
            item.label = item.paletteLabel
            item.view = nil
            item.image = image
        } else {
            let metrics = WupsyMetrics(scale: scale)
            let button = NSButton(title: item.paletteLabel, target: self, action: action)
            button.controlSize = metrics.nativeControlSize
            button.font = .systemFont(ofSize: metrics.points(NSFont.systemFontSize))
            button.image = image?.withSymbolConfiguration(
                .init(pointSize: metrics.points(13), weight: .regular))
            button.imagePosition = .imageLeading
            button.toolTip = item.toolTip ?? accessibility
            button.setAccessibilityLabel(accessibility)
            button.setFrameSize(button.fittingSize)
            item.view = button
            item.label = ""
        }
        // AppKit can clear the target-action binding when replacing the view.
        item.target = self
        item.action = action
        item.validate()
    }
    private var commands: WSSEditorCommands {
        WSSEditorCommands(document: editorDocument, window: window)
    }
    func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
        if item.itemIdentifier == Self.saveItem { return commands.canPerform(.save) }
        if item.itemIdentifier == Self.saveAsItem { return commands.canPerform(.saveAs) }
        return commands.canPerform(.revert)
    }
    @objc private func saveEditor(_ sender: Any?) { commands.perform(.save) }
    @objc private func saveAsEditor(_ sender: Any?) { commands.perform(.saveAs) }
    @objc private func revertEditor(_ sender: Any?) { commands.perform(.revert) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func focus() {
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? {
        editorDocument.undoManager
    }
    func windowDidResignKey(_ notification: Notification) {
        editorDocument.endTrailInteraction()
        editorDocument.endRainSlider()
        editorDocument.endSlider()
        editorDocument.endImageSlider()
        editorDocument.releaseFieldNotice()
    }
    override func close() {
        if approvedClose || editorDocument.closed {
            super.close()
            return
        }
        window?.performClose(nil)
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if approvedClose || editorDocument.closed { return true }
        guard !closing, !editorDocument.saveAsBusy, !editorDocument.interactionLocked,
            !editorDocument.isResolvingClose
        else { return false }
        let input = editorDocument.finishInputInteractions()
        guard input != .blocked else { return false }
        if input == .finished && !editorDocument.isDirty && !editorDocument.saving { return true }
        closing = true
        Task { [weak self] in
            guard let self else { return }
            if await editorDocument.resolveChanges() {
                approvedClose = true
                close()
            }
            closing = false
        }
        return false
    }
    func windowWillClose(_ notification: Notification) {
        editorDocument.discardInputDraft?()
        NotificationCenter.default.removeObserver(self)
        let callback = onClose
        onClose = nil
        callback?()
        window?.contentView = nil
    }
}

// Explicit responder targets also work when no SwiftUI text control has focus.
final class WSSEditorNativeWindow: NSWindow {
    weak var editorDocument: WSSEditorDocument?
    /// VoiceOver names the window by its title alone.
    override func accessibilityTitle() -> String? {
        subtitle.isEmpty ? title : title + ", " + subtitle
    }
    override var undoManager: UndoManager? { editorDocument?.undoManager }
    private func handleCanvasZoom(_ event: NSEvent) -> Bool {
        // Plain field editors keep their text/selection; zoom does not end editing.
        // Rich-text views retain their own font-size equivalents.
        if let text = firstResponder as? NSTextView, text.isRichText && !text.isFieldEditor {
            return false
        }
        guard let action = WSSCanvasZoomCommand.decode(event) else { return false }
        return editorDocument?.canvasZoomCommand?(action) == true
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if handleCanvasZoom(event) { return true }
        if event.type == .keyDown, !event.isARepeat,
            event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command,
            event.charactersIgnoringModifiers?.lowercased() == "v",
            let document = editorDocument,
            WSSEditorCommands(document: document, window: self).canPerform(.paste)
        {
            paste(nil)
            return true
        }
        if event.type == .keyDown, !event.isARepeat,
            event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command,
            event.charactersIgnoringModifiers?.lowercased() == "d",
            let document = editorDocument
        {
            let commands = WSSEditorCommands(document: document, window: self)
            if commands.canPerform(.duplicateLayer(nil)) {
                commands.perform(.duplicateLayer(nil))
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }
    /// Under macOS 15 checkboxes and disclosure triangles have the focus through a view of
    /// SwiftUI beside the scrolled content, at an outdated position, or through the whole
    /// inspector. AppKit would sort it there after every change of the inspector, so Tab went
    /// on at a wrong control. Only these views move the focus themselves, and SwiftUI knows
    /// the control they stand for.
    private func isFocusStandIn(_ view: NSView) -> Bool {
        if #available(macOS 26, *) { return false }
        return view.responds(to: #selector(selectNextKeyView(_:)))
    }
    /// The view that shows the control with the focus.
    private var focusedControl: NSView? {
        var focused = firstResponder as? NSView
        if let text = focused as? NSTextView, text.isFieldEditor {
            focused = text.delegate as? NSView
        }
        // The view with the focus ring is part of the scrolled content. AppKit has no public
        // name for it; without it the inspector stays where it is.
        let ring = NSSelectorFromString("designatedFocusRingView")
        if let view = focused, isFocusStandIn(view), view.responds(to: ring) {
            focused = view.perform(ring)?.takeUnretainedValue() as? NSView
        }
        // A text view of its own scrolls inside its frame; the inspector shows the frame.
        if let scroll = focused?.enclosingScrollView, scroll.documentView === focused {
            focused = scroll
        }
        return focused
    }
    /// SwiftUI goes on correctly from its stand-in, but behind the last control of the
    /// inspector it starts again at the first one. AppKit knows what follows the inspector.
    private func moveFocus(ofStandIn view: NSView, with event: NSEvent, back: Bool) {
        let content = focusedControl?.enclosingScrollView?.documentView
        let start = content.flatMap { content in
            focusedControl.map { $0.convert($0.bounds, to: content) }
        }
        super.sendEvent(event)
        guard let content, let start, let control = focusedControl,
            control.isDescendant(of: content),
            let pane = content.isDescendant(of: view) ? view : view.superview
        else { return }
        let end = control.convert(control.bounds, to: content)
        guard back ? end.minY >= start.maxY : end.maxY <= start.minY else { return }
        // Settings that disappeared leave a gap in the order.
        if (back ? view.previousValidKeyView : view.nextValidKeyView) == nil {
            recalculateKeyViewLoop()
        }
        var next: NSView? = view
        for _ in 0..<1000 {
            next = back ? next?.previousValidKeyView : next?.nextValidKeyView
            guard let next else { return }
            if !next.isDescendant(of: pane) {
                makeFirstResponder(next)
                return
            }
        }
    }
    /// In a scrolled inspector SwiftUI looks for the next control at outdated positions: it
    /// skipped number fields and went back to earlier ones. The key view loop of AppKit
    /// stays correct. Text input and the layer list keep their own handling of Tab.
    private func moveFocus(byTab event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard modifiers.isEmpty || modifiers == .shift, let view = firstResponder as? NSView,
            !(view is NSText), !(view is NSTableView)
        else { return false }
        if isFocusStandIn(view) {
            moveFocus(ofStandIn: view, with: event, back: modifiers == .shift)
            return true
        }
        if modifiers == .shift { selectPreviousKeyView(nil) } else { selectNextKeyView(nil) }
        return firstResponder !== view
    }
    /// Neither AppKit nor SwiftUI scrolls to the control that Tab reaches. Clicks and
    /// programmatic focus changes scroll nothing.
    private func revealFocusedControl() {
        guard let focused = focusedControl,
            let content = focused.enclosingScrollView?.documentView, content !== focused
        else { return }
        // Two lines of text keep the label above a control in view.
        focused.scrollToVisible(focused.bounds.insetBy(dx: 0, dy: -40))
    }
    /// The layer list and the canvas take the focus on mouse down, which AppKit does
    /// before any validation: a rejected draft would sound the alert, and the list
    /// would move its highlight. Other input fields keep the standard behaviour.
    private func wouldTakeFocusFromInput(_ event: NSEvent) -> Bool {
        guard event.type == .leftMouseDown || event.type == .rightMouseDown,
            let frameView = contentView?.superview,
            var view = frameView.hitTest(event.locationInWindow)
        else { return false }
        while true {
            if view is WSSCanvasScrollView || view is NSTableView { return true }
            if (view as? NSScrollView)?.documentView is NSTableView { return true }
            // Row buttons and scrollers do not take the focus.
            if view is NSScroller || view is NSButton { return false }
            if (view as? NSTextField)?.isEditable == true { return false }
            guard let parent = view.superview else { return false }
            view = parent
        }
    }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 48 {
            // After the focus change, so that it sees the final positions.
            defer { DispatchQueue.main.async { [weak self] in self?.revealFocusedControl() } }
            if !moveFocus(byTab: event) { super.sendEvent(event) }
            return
        }
        if handleCanvasZoom(event) { return }
        if wouldTakeFocusFromInput(event), editorDocument?.acceptInput?() == false { return }
        if event.type == .keyDown, event.keyCode == 36, !event.isARepeat,
            event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
            firstResponder is NSOutlineView, let document = editorDocument,
            case .layer(let id) = document.selection, document.beginLayerRename(id)
        {
            return
        }
        if event.type == .leftMouseDown, event.clickCount == 2,
            event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
            let contentView,
            let id = WSSLayerNameHitRegion.Marker.layer(
                at: event.locationInWindow, in: contentView),
            editorDocument?.beginLayerRename(id) == true
        {
            return
        }
        // Option-Up/Down move the selected row of the focused layer list, also on key
        // repeat. Hardware arrow events carry numericPad and function flags, and the
        // list takes any Option-arrow left to it as "first or last row". So it is
        // consumed here, also at the list ends. Field editors are not the outline view.
        if event.type == .keyDown, event.keyCode == 126 || event.keyCode == 125,
            event.modifierFlags.intersection([.command, .control, .option, .shift]) == .option,
            firstResponder is NSOutlineView, let document = editorDocument
        {
            try? document.moveSelectionInList(by: event.keyCode == 126 ? -1 : 1)
            return
        }
        // Track Space without consuming text-field input. A subsequent Canvas down
        // must still pan when the Canvas did not own the preceding key-down.
        if event.type == .keyDown || event.type == .keyUp, event.keyCode == 49 {
            editorDocument?.canvasSpaceDown = event.type == .keyDown
        }
        // SwiftUI's native List can consume Escape before cancelOperation reaches
        // the window. Route Canvas-tool Escape at this editor's boundary;
        // field editors keep their own cancel/validation semantics.
        if event.type == .keyDown, event.keyCode == 53,
            event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
            !(firstResponder is NSTextView),
            editorDocument?.cancelPaintInteraction() == true
                || editorDocument?.cancelTransformInteraction() == true
        {
            return
        }
        super.sendEvent(event)
        WSSFineSliderKeySteps.finish(in: self)
        // Apply navigation before the next key (including Move, Delete or Rename).
        editorDocument?.finishListSelection()
        if let editorDocument { editorDocument.pathPickerActions.finish(in: editorDocument) }
    }
    override func cancelOperation(_ sender: Any?) {
        if editorDocument?.cancelPaintInteraction() != true
            && editorDocument?.cancelTransformInteraction() != true
        {
            super.cancelOperation(sender)
        }
    }
    // Use the standard Edit > Delete responder action. Text responders consume it
    // first; structural editing is only the editor window's fallback.
    @objc func delete(_ sender: Any?) {
        guard let document = editorDocument else { return }
        // While drawing, Delete belongs to the pen and never removes the layer.
        if document.pathDrawing != nil {
            document.pathDrawing?.removeLast()
            return
        }
        WSSEditorCommands(document: document, window: self).perform(.delete)
    }
    @objc func paste(_ sender: Any?) {
        guard let document = editorDocument else { return }
        WSSEditorCommands(document: document, window: self).perform(.paste)
    }
    @objc func undo(_ sender: Any?) {
        guard let document = editorDocument,
            WSSEditorCommands(document: document, window: self).permitsDocumentCommands,
            document.finishEditing()
        else { return }
        document.undoManager.undo()
    }
    @objc func redo(_ sender: Any?) {
        guard let document = editorDocument,
            WSSEditorCommands(document: document, window: self).permitsDocumentCommands,
            document.finishEditing()
        else { return }
        document.undoManager.redo()
    }
    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(paste(_:)) {
            return editorDocument.map {
                WSSEditorCommands(document: $0, window: self).canPerform(.paste)
            } == true
        }
        if menuItem.action == #selector(delete(_:)) {
            return editorDocument.map {
                WSSEditorCommands(document: $0, window: self).canPerform(.delete)
            } == true
        }
        if menuItem.action == #selector(undo(_:)) {
            return editorDocument.map {
                WSSEditorCommands(document: $0, window: self).permitsDocumentCommands
            } == true
                && editorDocument?.undoManager.canUndo == true
        }
        if menuItem.action == #selector(redo(_:)) {
            return editorDocument.map {
                WSSEditorCommands(document: $0, window: self).permitsDocumentCommands
            } == true
                && editorDocument?.undoManager.canRedo == true
        }
        return super.validateMenuItem(menuItem)
    }
}

/// Return and Escape press the harmless button of a warning.
extension WSSEditorCoordinator {
    /// Cancel first and as the default for Return and Escape; the combined operation
    /// is the second, destructive button.
    static func pathUnlinkAlert(_ prompt: WSSPathUnlinkPrompt) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = prompt.title
        alert.informativeText = prompt.explanation
        let cancel = alert.addButton(withTitle: ProductText.cancel.text)
        alert.addButton(withTitle: prompt.confirm).hasDestructiveAction = true
        let keys = WSSDismissKeys(frame: .zero)
        keys.button = cancel
        alert.accessoryView = keys
        return alert
    }
}

final class WSSDismissKeys: NSView {
    weak var button: NSButton?
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, [36, 76, 53].contains(event.keyCode),
            event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
            let button
        else { return super.performKeyEquivalent(with: event) }
        button.performClick(nil)
        return true
    }
}

@MainActor private final class WSSAppearanceToolbarItem: NSToolbarItem {
    override func validate() {
        guard let button = view as? NSButton,
            let validator = target as? NSToolbarItemValidation
        else {
            super.validate()
            return
        }
        let enabled = validator.validateToolbarItem(self)
        isEnabled = enabled
        button.isEnabled = enabled
    }
}
