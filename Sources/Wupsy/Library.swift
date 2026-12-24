import AppKit
import Combine
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import os

@MainActor final class Library: NSObject, ObservableObject {
    @Published var items: [Wallpaper] = []
    @Published var selected: UUID? {
        didSet {
            if revertingPreference { return }
            guard !maintenanceStopped, let admission = try? maintenance.beginMutation() else {
                revertingPreference = true
                selected = oldValue
                revertingPreference = false
                return
            }
            defer { admission.finish() }
            defaults.set(selected?.uuidString, forKey: "selectedWallpaper")
        }
    }
    @Published private(set) var favorites: Set<UUID> = []
    @Published var message: String? { didSet { messagePresentation = nil } }
    @Published private(set) var messagePresentation: String?
    @Published var importFailureReport: ImportFailureReport?
    @Published private(set) var playbackStatus: LibraryPlaybackStatus = .ready {
        didSet {
            if oldValue != playbackStatus { recordPlayback(.status(playbackStatus)) }
            desktopPerformance?.reconcile()
        }
    }
    var status: String { playbackStatus.title }
    @Published private(set) var playbackEvents: [PlaybackActivity] = []
    @Published var manuallyPaused = false {
        didSet {
            if revertingPreference { return }
            guard !maintenanceStopped, let admission = try? maintenance.beginMutation() else {
                revertingPreference = true
                manuallyPaused = oldValue
                revertingPreference = false
                return
            }
            defer { admission.finish() }

            defaults.set(manuallyPaused, forKey: "manuallyPaused")
            updatePolicy()
        }
    }
    private var clearingManualPauseForApply = false
    @Published var conserve = true {
        didSet {
            if revertingPreference { return }
            guard !maintenanceStopped, let admission = try? maintenance.beginMutation() else {
                revertingPreference = true
                conserve = oldValue
                revertingPreference = false
                return
            }
            defer { admission.finish() }

            defaults.set(conserve, forKey: "conserve")
            updatePolicy()
        }
    }
    @Published var pauseOnBattery = true {
        didSet {
            if revertingPreference { return }
            guard !maintenanceStopped, let admission = try? maintenance.beginMutation() else {
                revertingPreference = true
                pauseOnBattery = oldValue
                revertingPreference = false
                return
            }
            defer { admission.finish() }

            defaults.set(pauseOnBattery, forKey: "pauseOnBattery")
            updatePolicy()
        }
    }
    @Published var allDisplays = true {
        didSet {
            if revertingPreference { return }
            guard !maintenanceStopped, let admission = try? maintenance.beginMutation() else {
                revertingPreference = true
                allDisplays = oldValue
                revertingPreference = false
                return
            }
            defer { admission.finish() }

            defaults.set(allDisplays, forKey: "allDisplays")
            displaysChanged()
        }
    }
    @Published var profile: QualityProfile = .original {
        didSet {
            if revertingPreference { return }
            guard !maintenanceStopped, let admission = try? maintenance.beginMutation() else {
                revertingPreference = true
                profile = oldValue
                revertingPreference = false
                return
            }
            defer { admission.finish() }

            defaults.set(profile.rawValue, forKey: "profile")
            if !changeSettingsOfRetainedRenderers() { reapply() }
            scheduleLookAhead()
        }
    }
    @Published var sceneRenderResolution: SceneRenderResolution = .hiDPI {
        didSet {
            if revertingPreference { return }
            guard !maintenanceStopped, let admission = try? maintenance.beginMutation() else {
                revertingPreference = true
                sceneRenderResolution = oldValue
                revertingPreference = false
                return
            }
            defer { admission.finish() }

            defaults.set(
                sceneRenderResolution.rawValue, forKey: SceneRenderResolution.preferenceKey)
            for renderer in renderers + parkedDesktopSlots {
                if renderer.paused, renderer.wallpaper.kind == .scene {
                    renderer.changeSettings(rendererSettings)
                } else {
                    renderer.setSceneRenderResolution(sceneRenderResolution)
                }
            }
        }
    }
    @Published var sceneFPS = 30 {
        didSet {
            if revertingPreference { return }
            guard !maintenanceStopped, let admission = try? maintenance.beginMutation() else {
                revertingPreference = true
                sceneFPS = oldValue
                revertingPreference = false
                return
            }
            defer { admission.finish() }

            defaults.set(sceneFPS, forKey: "sceneFPS")
            if active?.kind == .scene, !changeSettingsOfRetainedRenderers() { reapply() }
        }
    }
    private var revertingPreference = false
    lazy var livePreview = WSSLibraryPreviewOwner(maintenance: maintenance)
    let maintenance: MaintenanceCoordinator
    private var maintenanceStopped = false
    private let runtimeTasks = RuntimeTaskDrain()
    private let rendererTasks = RuntimeTaskDrain()
    /// Preparations that may export a video copy; a regular quit waits for them.
    private let videoTasks = RuntimeTaskDrain()
    private var quitting = false
    private let edits = LibraryEditQueue()
    private let beforeLibraryPublication: (String) async -> Void
    private var renaming = false
    @Published var importing = false
    @Published private(set) var preparing = false { didSet { scheduleLookAhead() } }
    @Published private(set) var active: Wallpaper?
    @Published private(set) var usingOptimizedVideo = false
    private(set) var renderers: [Renderer] = [] {
        didSet { desktopPerformance?.reconcile() }
    }
    private var desktopPerformance: DesktopPerformancePanel?

    func openPerformancePanel() {
        if desktopPerformance == nil {
            desktopPerformance = DesktopPerformancePanel(
                defaults: defaults, targets: { [weak self] in self?.performanceTargets() ?? [] },
                status: { [weak self] in self?.playbackStatus.title })
        }
        desktopPerformance?.open()
    }

    func closePerformancePanel() { desktopPerformance?.close() }

    private func performanceTargets() -> [(DesktopPerformancePanel.Choice, Renderer)] {
        let screens = targetScreens()
        return screens.enumerated().compactMap { index, screen in
            let id = DesktopPerformancePanel.DisplayID(screen)
            guard
                let renderer = renderers.first(where: {
                    !$0.stopped && DesktopPerformancePanel.DisplayID($0.screen) == id
                })
            else { return nil }
            let name =
                screens.filter { $0.localizedName == screen.localizedName }.count > 1
                ? ProductText.performanceDisplayName.format(screen.localizedName, Int64(index + 1))
                : screen.localizedName
            return (.init(id: id, name: name), renderer)
        }
    }
    @Published private(set) var pauseReason: PauseReason? { didSet { scheduleLookAhead() } }
    @Published private(set) var displaysMissing = false { didSet { scheduleLookAhead() } }
    /// An accepted wallpaper, or a playlist change, has no display to prepare for.
    private var awaitingDisplay = false
    /// The configuration the desktop renderers were last built or adjusted for.
    private var knownDisplays: DisplayConfiguration?
    private struct DisplayConfiguration: Equatable {
        let allDisplays: Bool
        let topology: [WSSDesktopRefreshTargets.Display]
        let slots: [DesktopPerformancePanel.DisplayID]
        let colorProfiles: [Data?]
    }
    var onPlaybackCommand: ((WallpaperPlaybackCommand) -> Void)?
    var isLibraryReadable: Bool { storageLoadError == nil }
    private var conditions = PlaybackConditions()
    private var preparation: Task<Void, Never>?
    private var videoChange: Task<Void, Never>? { didSet { scheduleLookAhead() } }
    private var videoChangeID = UUID()
    private var videoChangeProfile: QualityProfile?
    private var incomingVideoURL: URL?
    private var generation = UUID()
    private var displayReconciliationPending = false
    private var displayPreparation: Task<Void, Never>?
    private var displayPreparationID = UUID()
    private var disconnectedSceneTime: Double = 0
    private var wakeTransition = false
    private var parkedDesktopSlots: [Renderer] = []
    private var wakeDeadline: ContinuousClock.Instant?
    private var wakeCompletion: Task<Void, Never>?

    /// A change that waits until no pause reason applies and the shown wallpaper
    /// is available again.
    private var deferredChange: (wallpaper: Wallpaper, request: WallpaperApplyRequest)? {
        didSet { scheduleLookAhead() }
    }
    private var pendingApply: WallpaperApplyRequest? { didSet { scheduleLookAhead() } }
    private var transitionRequest: WallpaperApplyRequest? { didSet { scheduleLookAhead() } }
    private var transitionItem: Wallpaper?
    /// Identifies the running preparation; one request can need several.
    private var transitionTicket: UUID?
    /// The profile a running video transition prepares its file for.
    private var transitionProfile = QualityProfile.original
    /// The file preparation a running transition waits for.
    private var transitionCopy: VideoCopyJob?
    /// The latest started preparation; its successor lets it end first.
    private var lastCopy: VideoCopyJob?
    /// The playlist entry that follows the shown one.
    private var upcoming: Wallpaper?
    /// The preparation of that entry before it is due, or its finished file.
    private var lookAhead: VideoCopyJob?
    /// A look-ahead that failed is not repeated; the due change tries once.
    private var failedLookAhead: (id: UUID, path: String, profile: QualityProfile)?
    /// Set by clearing the video cache until the next playlist entry is shown.
    private var lookAheadHeldBack = false
    private var lookAheadScheduled = false
    private var maintenanceState: AnyCancellable?
    private var transitionTask: Task<Void, Never>?
    private var replacementPreparationID: UUID?
    private var startingRenderers = false
    private var startupError: String?
    private var memoryRecovery: Task<Void, Never>?
    private var pressureRecovery = MemoryPressureRecovery()
    private var pressureSource: DispatchSourceMemoryPressure?
    private var powerSource: CFRunLoopSource?
    private let wssSaveValidator = WSSManifestSaveValidator()
    private let managedStore: ManagedWallpaperStore
    let webThumbnails: WebThumbnailStore?
    private var storageLoadError: String?
    private var removingWallpaper: UUID?
    var backupStorage: URL { storage }
    var backupPreferences: LibraryBackupPreferences {
        get throws { try LibraryBackupPreferences(defaults: defaults) }
    }
    private let storage: URL
    private let defaults: UserDefaults
    private let targetScreens: () -> [NSScreen]
    private let displaySlotID: @MainActor (NSScreen, Int) -> DesktopPerformancePanel.DisplayID
    private let rendererStart: @MainActor (Renderer, Int) throws -> Void
    private let draftPreview: ((WSSLoadedEditorProject) async -> Bool)?
    private let confirmWebImport: @MainActor (WebImportConfirmation) -> Bool
    private let scenePreparation: (Wallpaper) async throws -> PreparedScenePlayback
    private let makeVideoOptimizer: @MainActor () -> VideoOptimizer
    private let readinessLimit: Duration
    private let copyEndLimit: Duration
    init(
        maintenance: MaintenanceCoordinator? = nil,
        beforeLibraryPublication: @escaping (String) async -> Void = { _ in },
        beforeMovePersistence: @escaping () throws -> Void = {},
        storage: URL? = nil, defaults: UserDefaults = .standard, restoreOnLaunch: Bool = true,
        targetScreens: @escaping () -> [NSScreen] = { NSScreen.screens },
        displaySlotID: @escaping @MainActor (NSScreen, Int) -> DesktopPerformancePanel.DisplayID = {
            screen, _ in DesktopPerformancePanel.DisplayID(screen)
        },
        rendererStart: @escaping @MainActor (Renderer, Int) throws -> Void = { renderer, _ in
            renderer.setPaused(false)
        },
        scenePreparation: @escaping (Wallpaper) async throws -> PreparedScenePlayback = {
            try await ScenePlayback.prepare(for: $0)
        },
        makeVideoOptimizer: @escaping @MainActor () -> VideoOptimizer = { VideoOptimizer() },
        draftPreview: ((WSSLoadedEditorProject) async -> Bool)? = nil,
        confirmWebImport: @escaping @MainActor (WebImportConfirmation) -> Bool =
            WebImportConfirmation.ask,
        webThumbnails: WebThumbnailStore? = nil,
        readinessLimit: Duration = .seconds(20),
        copyEndLimit: Duration = .seconds(3)
    ) {
        self.readinessLimit = readinessLimit
        // A Library on injected storage never writes into the user's caches.
        self.webThumbnails =
            webThumbnails
            ?? (storage == nil
                ? WebThumbnailStore(
                    directory: ProductPaths.current.webThumbnails, maintenance: maintenance) : nil)
        self.confirmWebImport = confirmWebImport
        self.beforeLibraryPublication = beforeLibraryPublication
        self.maintenance = maintenance ?? .shared
        self.targetScreens = targetScreens
        self.displaySlotID = displaySlotID
        self.rendererStart = rendererStart
        self.scenePreparation = scenePreparation
        self.draftPreview = draftPreview
        self.makeVideoOptimizer = makeVideoOptimizer
        self.copyEndLimit = copyEndLimit
        self.storage =
            storage
            ?? ProductPaths.current.library
        managedStore = ManagedWallpaperStore(
            storage: self.storage, beforeMovePersistence: beforeMovePersistence)
        self.defaults = defaults
        super.init()
        livePreview.onWindowClosedChange = { [weak self] closed in
            self?.webThumbnails?.setSuspended(closed)
        }
        if FileManager.default.fileExists(atPath: self.storage.path) {
            do {
                items = try managedStore.load()
            } catch {
                storageLoadError =
                    "Could not read library.json safely: \(error.localizedDescription)"
                message = storageLoadError
                messagePresentation = ProductText.libraryLoadError.text
            }
        }
        conserve = defaults.object(forKey: "conserve") as? Bool ?? true
        pauseOnBattery = defaults.object(forKey: "pauseOnBattery") as? Bool ?? true
        allDisplays = defaults.object(forKey: "allDisplays") as? Bool ?? true
        profile =
            QualityProfile(rawValue: defaults.string(forKey: "profile") ?? "original") ?? .original
        sceneRenderResolution = SceneRenderResolution.stored(in: defaults)
        let savedSceneFPS = defaults.integer(forKey: "sceneFPS")
        sceneFPS = [24, 30, 60].contains(savedSceneFPS) ? savedSceneFPS : 30
        selected = LibraryOrder.initialSelection(
            defaults.string(forKey: "selectedWallpaper").flatMap(UUID.init(uuidString:)), in: items)
        favorites = Set(
            (defaults.stringArray(forKey: "favorites") ?? []).compactMap(UUID.init(uuidString:)))
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(
            self, selector: #selector(systemSleep), name: NSWorkspace.willSleepNotification,
            object: nil)
        workspace.addObserver(
            self, selector: #selector(systemWake), name: NSWorkspace.didWakeNotification,
            object: nil)
        workspace.addObserver(
            self, selector: #selector(screenSleep), name: NSWorkspace.screensDidSleepNotification,
            object: nil)
        workspace.addObserver(
            self, selector: #selector(screenWake), name: NSWorkspace.screensDidWakeNotification,
            object: nil)
        workspace.addObserver(
            self, selector: #selector(sessionInactive),
            name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        workspace.addObserver(
            self, selector: #selector(sessionActive),
            name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(updatePolicy), name: .NSProcessInfoPowerStateDidChange,
            object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(updatePolicy),
            name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(displayConfigurationChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // A backup or restore ends a look-ahead; it continues afterwards.
        maintenanceState = self.maintenance.$state.dropFirst().sink { [weak self] _ in
            self?.scheduleLookAhead()
        }
        let pressure = DispatchSource.makeMemoryPressureSource(
            eventMask: [.normal, .warning, .critical], queue: .main)
        pressure.setEventHandler { [weak self, weak pressure] in
            guard let self, let pressure else { return }
            let event = pressure.data
            if event.contains(.critical) {
                self.handleCriticalMemoryPressure()
            } else {
                if event.contains(.warning) { Task { await ImageLoader.shared.clear() } }
                if self.conditions.memoryPressure { self.startMemoryRecovery() }
            }
        }
        pressure.activate()
        pressureSource = pressure
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            MainActor.assumeIsolated {
                Unmanaged<Library>.fromOpaque(context).takeUnretainedValue().updatePolicy()
            }
        }
        powerSource = IOPSNotificationCreateRunLoopSource(
            callback, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
        if let powerSource { CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .commonModes) }
        manuallyPaused = defaults.bool(forKey: "manuallyPaused")
        updatePolicy()
        if storage == nil, restoreOnLaunch { restorePlayback() }
    }
    /// Shared startup path; custom-storage tests can restore without using user data.
    func restorePlayback() {
        if let id = defaults.string(forKey: "activeWallpaper").flatMap(UUID.init(uuidString:)),
            let item = items.first(where: { $0.id == id })
        {
            apply(item, source: .restoration)
        }
    }
    deinit {
        let request = pendingApply
        let transition = transitionRequest
        let deferred = deferredChange?.request
        Task { @MainActor in
            request?.finish(.superseded)
            transition?.finish(.superseded)
            deferred?.finish(.superseded)
        }
        preparation?.cancel()
        transitionTask?.cancel()
        lookAhead?.task.cancel()
        pressureSource?.cancel()
        memoryRecovery?.cancel()
        if let powerSource { CFRunLoopSourceInvalidate(powerSource) }
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
    func recordPlayback(_ event: PlaybackActivity.Event, at time: Date = Date()) {
        playbackEvents.append(PlaybackActivity(time: time, event: event))
        if playbackEvents.count > 50 { playbackEvents.removeFirst(playbackEvents.count - 50) }
    }
    func handleCriticalMemoryPressure() {
        pressureRecovery.critical()
        conditions.memoryPressure = true
        Task { await ImageLoader.shared.clear() }
        updatePolicy()
        startMemoryRecovery()
    }

    private func startMemoryRecovery() {
        guard memoryRecovery == nil else { return }
        memoryRecovery = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                guard let self else { return }
                if self.pressureRecovery.check(
                    level: MemoryPressureRecovery.currentLevel(),
                    now: ProcessInfo.processInfo.systemUptime)
                {
                    self.conditions.memoryPressure = false
                    self.memoryRecovery = nil
                    self.recordPlayback(.diagnostic(.memoryRecovered))
                    self.updatePolicy()
                    return
                }
            }
        }
    }
    func importFiles() { importFiles(onSuccess: nil) }

    static func importPanel(language: String? = nil) -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.prompt = ProductText.importAction.localized(language: language)
        // The native panel grows to fit its message on one line; keep it short.
        panel.message = ImportText.panelHint.localized(language: language)
        return panel
    }

    /// The caller may reveal the last successfully imported item after the batch finishes.
    func importFiles(onSuccess: ((UUID) -> Void)?) {
        guard !maintenanceStopped, maintenance.allowsMutation else { return }

        let panel = Self.importPanel()
        guard panel.runModal() == .OK else { return }
        importURLs(panel.urls, onSuccess: onSuccess)

    }
    func importDroppedFiles(_ providers: [NSItemProvider]) -> Bool {
        guard maintenance.allowsNewOperations else { return false }
        Task {
            var urls: [URL] = []
            var failures: [ImportFailurePresentation] = []
            for (index, provider) in providers.enumerated() {
                let identifier = UTType.fileURL.identifier
                guard provider.hasItemConformingToTypeIdentifier(identifier) else { continue }
                let url: URL? = await withCheckedContinuation { continuation in
                    provider.loadItem(forTypeIdentifier: identifier, options: nil) { item, _ in
                        let url =
                            (item as? URL)
                            ?? (item as? Data).flatMap {
                                URL(dataRepresentation: $0, relativeTo: nil)
                            }
                        continuation.resume(returning: url)
                    }
                }
                if let url, url.isFileURL {
                    urls.append(url)
                } else {
                    failures.append(
                        ImportFailurePresentation(
                            source: URL(fileURLWithPath: "/"),
                            error: WallpaperImportDiagnostic(.unsupportedSource),
                            sourceLabel: ImportText.unreadableDrop.format(Int64(index + 1))))
                }
            }
            if !urls.isEmpty || !failures.isEmpty {
                importURLs(urls, initialFailures: failures)
            }
        }
        return true
    }

    func importURLs(
        _ urls: [URL], initialFailures: [ImportFailurePresentation] = [],
        onSuccess: ((UUID) -> Void)? = nil
    ) {
        guard !maintenanceStopped, maintenance.allowsMutation else { return }

        guard !importing, !renaming else {
            message = ProductText.operationWait.text
            return
        }
        guard storageLoadError == nil else {
            message = storageLoadError
            messagePresentation = ProductText.libraryLoadError.text
            return
        }
        guard !maintenanceStopped, let admission = try? maintenance.beginMutation() else { return }
        importing = true
        Task {
            defer { admission.finish() }
            await MaintenanceOperation.$id.withValue(admission.id) {

                var importedID: UUID?
                var successes: [String] = []
                var importedSingleHTML = false
                var cancelled: [String] = []
                var errors = initialFailures
                let batch = await Task.detached(priority: .userInitiated) {
                    WallpaperImportBatch(urls)
                }.value

                @MainActor func importItem(_ url: URL) async -> Wallpaper? {
                    do {
                        try await edits.acquire()
                        defer { edits.release() }
                        let ask = confirmWebImport
                        let item = try await managedStore.importWallpaper(
                            url, existing: items, confirm: { await ask($0) })
                        await beforeLibraryPublication("import")
                        items.append(item)
                        selected = item.id
                        webThumbnails?.prepare(item)
                        importedID = item.id
                        let name = ImportFailurePresentation.name(for: url)
                        successes.append(item.title == name ? name : "\(item.title) (\(name))")
                        if item.kind == .web,
                            ["html", "htm"].contains(item.url.pathExtension.lowercased()),
                            (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory
                                == false
                        {
                            importedSingleHTML = true
                        }
                        return item
                    } catch WebImportError.cancelled(let name) {
                        // The user's own decision is reported, not as a failure.
                        cancelled.append(WebImportError.cancelled(name).localized())
                        return nil
                    } catch {
                        errors.append(ImportFailurePresentation(source: url, error: error))
                        return nil
                    }
                }

                for project in batch.projects {
                    if let item = await importItem(project.input) {
                        if !project.components.isEmpty {
                            let committed = await Task.detached {
                                project.committedComponents(of: item)
                            }.value
                            for component in project.components where !committed.contains(component)
                            {
                                _ = await importItem(component)
                            }
                        }
                    } else {
                        let root = project.manifest.deletingLastPathComponent()
                        let projectName = ImportFailurePresentation.name(for: project.input)
                        for part in project.additionalInputs + project.components {
                            let relative = part.pathComponents.dropFirst(root.pathComponents.count)
                            let sourceName = ([root.lastPathComponent] + relative).joined(
                                separator: "/")
                            errors.append(
                                ImportFailurePresentation(
                                    source: part,
                                    error: WallpaperImportDiagnostic(
                                        .projectComponent, disposition: .invalidOrUnsafe,
                                        detail: projectName),
                                    sourceLabel: sourceName))
                        }
                    }
                }
                for url in batch.independentInputs { _ = await importItem(url) }

                importing = false
                let notes =
                    cancelled + (importedSingleHTML ? [ImportText.singleHTMLNotice.text] : [])
                let note = notes.isEmpty ? nil : notes.joined(separator: "\n")
                importFailureReport =
                    errors.isEmpty
                    ? nil
                    : ImportFailureReport(failures: errors, successes: successes, note: note)
                if errors.isEmpty, let note { message = note }
                if let importedID { onSuccess?(importedID) }

            }
        }

    }
    func saveWSSAs(
        _ snapshot: WSSSaveAsSnapshot, preview: ((WSSLoadedEditorProject) async -> Bool)? = nil
    ) async throws -> WSSSaveAsReceipt {
        guard !maintenanceStopped else { throw MaintenanceError.restartRequired }
        return try await maintenance.withMutationAsync {

            if storageLoadError != nil { throw WSSSaveAsError.library }
            let receipt = try await edits.withEdit {
                let receipt = try await managedStore.saveWSSAs(snapshot)
                await beforeLibraryPublication("saveWSSAs")
                let item = receipt.project.handle.wallpaper
                if let index = items.firstIndex(where: { $0.id == item.id }) {
                    items[index] = item
                } else {
                    items.append(item)
                }
                return receipt
            }
            let item = receipt.project.handle.wallpaper
            selected = item.id
            let success: Bool
            if let preview {
                success = await preview(receipt.project)
            } else {
                success = await ImageLoader.shared.committedWSS(
                    item, basis: receipt.project.diskBasis, resources: receipt.project.resources)
            }
            NotificationCenter.default.post(name: .wssPreviewCommitted, object: item.id)
            return WSSSaveAsReceipt(
                operationID: receipt.operationID, project: receipt.project,
                warnings: receipt.warnings
                    + (success
                        ? []
                        : [
                            EditorText.copyPreviewWarning.text
                        ]))

        }
    }

    func publishWSSDraft(_ snapshot: WSSSaveAsSnapshot) async throws -> WSSSaveAsReceipt {
        guard !maintenanceStopped else { throw MaintenanceError.restartRequired }
        return try await maintenance.withMutationAsync {

            guard storageLoadError == nil else { throw WSSSaveAsError.library }
            let receipt = try await edits.withEdit {
                let receipt = try await managedStore.publishWSSDraft(snapshot)
                await beforeLibraryPublication("publishWSSDraft")
                let item = receipt.project.handle.wallpaper
                if let index = items.firstIndex(where: { $0.id == item.id }) {
                    items[index] = item
                } else {
                    items.append(item)
                }
                return receipt
            }
            let item = receipt.project.handle.wallpaper
            var warnings = receipt.warnings
            if snapshot.publication.replacement != nil {
                warnings += completeImageReplacement(receipt.project)
            }
            // Thumbnail work cannot repeat or roll back committed publication.
            let prepared: Bool
            if let draftPreview {
                prepared = await draftPreview(receipt.project)
            } else {
                prepared = await defaultCommittedDraftPreview(receipt.project)
            }
            NotificationCenter.default.post(name: .wssPreviewCommitted, object: item.id)
            return WSSSaveAsReceipt(
                operationID: receipt.operationID, project: receipt.project,
                warnings: warnings + (prepared ? [] : [EditorText.thumbnailWarning.text]))

        }
    }

    private func completeImageReplacement(_ project: WSSLoadedEditorProject) -> [String] {
        let item = project.handle.wallpaper
        guard !maintenanceStopped, maintenance.allowsMutation,
            active?.id == item.id && active?.kind == .image
                || renderers.contains(where: {
                    $0.wallpaper.id == item.id && $0.wallpaper.kind == .image
                }),
            items.first(where: { $0.id == item.id }) == item
        else { return [] }
        do {
            // A newer editor save must never be replaced by this older receipt.
            try project.diskBasis.verify(project.handle)
            let repeats = transitionRequest != nil
            interruptTransition()
            defer { if repeats { updatePolicy() } }
            if active?.id == item.id && (pendingApply != nil || preparing || renderers.isEmpty) {
                retargetPreparation(to: item)
            } else {
                try refreshActiveWallpaper(
                    id: item.id, playback: .init(wss: project.resources), committedItem: item)
            }
            return []
        } catch is CancellationError {
            // A newer action wins; the saved project is still authoritative.
            return []
        } catch {
            return [EditorText.desktopWarning.format(EditorErrorPresentation.message(error))]
        }
    }

    // Preserve the original request/outcome and playlist transition. No apply(),
    // manual command, preference write, Stop or intermediate ready state.
    private func retargetPreparation(to item: Wallpaper) {
        interruptTransition()
        generation = UUID()
        preparation?.cancel()
        preparation = nil
        active = item
        replacementPreparationID = item.id
        if let pauseReason {
            preparing = false
            playbackStatus = .paused(pauseReason)
        } else {
            prepare(item)
        }
    }

    private func defaultCommittedDraftPreview(_ project: WSSLoadedEditorProject) async -> Bool {
        await ImageLoader.shared.committedWSS(
            project.handle.wallpaper,
            basis: project.diskBasis, resources: project.resources)
    }

    // Explicit editor save; only an already-active UUID may refresh after commit.
    func saveWSSManifest(_ snapshot: WSSSaveSnapshot) async throws -> WSSSaveReceipt {
        guard !maintenanceStopped else { throw MaintenanceError.restartRequired }
        return try await maintenance.withMutationAsync {

            let item: Wallpaper
            do { item = try wallpaperForEditor(id: snapshot.diskBasis.identity.wallpaperID) } catch
            {
                throw WSSSaveError.targetDisappeared
            }
            let handle = try WSSExistingProjectResolver.resolve(item)
            let candidate = try await wssSaveValidator.prepare(snapshot, handle: handle)
            let receipt = try await managedStore.commitWSSManifest(candidate)
            let completed = completeWSSSave(receipt, playback: candidate.playback)
            if case .committed = receipt.outcome, let playback = candidate.playback {
                await ImageLoader.shared.committedWSS(
                    item, basis: receipt.diskBasis, resources: playback.resources)
                NotificationCenter.default.post(name: .wssPreviewCommitted, object: item.id)
            }
            return completed

        }
    }

    /// After an editor has closed. Without a result for anyone: what stays, stays.
    func cleanUpWSSResources(_ request: WSSResourceCleanup.Request, basis: WSSProjectDiskBasis)
        async
    {
        _ = await managedStore.cleanUpWSSResources(request, basis: basis)
    }

    // A post-commit playback failure remains a committed save, with a separate warning.
    func completeWSSSave(_ receipt: WSSSaveReceipt, playback: PreparedScenePlayback?)
        -> WSSSaveReceipt
    {
        let id = receipt.snapshot.diskBasis.identity.wallpaperID
        guard case .committed(let warnings) = receipt.outcome, active?.id == id,
            let playback
        else { return receipt }
        do {
            try refreshActiveWallpaper(id: id, playback: playback)
            return receipt
        } catch {
            return WSSSaveReceipt(
                snapshot: receipt.snapshot, diskBasis: receipt.diskBasis,
                outcome: .committed(
                    warnings: warnings + [
                        EditorText.desktopWarning.format(EditorErrorPresentation.message(error))
                    ]), cleanup: receipt.cleanup)
        }
    }

    func wallpaperForEditor(id: UUID) throws -> Wallpaper {
        if let storageLoadError { throw ImportFailure.message(storageLoadError) }
        guard removingWallpaper != id, items.filter({ $0.id == id }).count == 1,
            let item = items.first(where: { $0.id == id }), item.managed != nil,
            item.canOpenInEditor
        else { throw WSSEditorOpenError.unavailable }
        return try managedStore.resolve(item)
    }

    /// Placement is expressed in the reversed, visible library order.
    func move(wallpaperID: UUID, relativeTo targetID: UUID, placement: LibraryMovePlacement)
        async throws
    {
        guard !maintenanceStopped else { throw MaintenanceError.restartRequired }
        try await maintenance.withMutationAsync {
            if let storageLoadError { throw ImportFailure.message(storageLoadError) }
            try await edits.withEdit {
                let committed = try await managedStore.move(
                    wallpaperID: wallpaperID, relativeTo: targetID, placement: placement)
                // The queue remains held through publication; no older append/receipt can follow it.
                await beforeLibraryPublication("move")
                if items != committed { items = committed }
            }
        }
    }

    func rename(wallpaperID: UUID, newTitle: String) async throws {
        guard !maintenanceStopped else { throw MaintenanceError.restartRequired }
        return try await maintenance.withMutationAsync {

            let title = try WallpaperTitle.normalized(newTitle)
            if let storageLoadError { throw ImportFailure.message(storageLoadError) }
            guard !importing, !renaming else {
                throw ImportFailure.message(ProductText.operationWait.text)
            }
            guard items.filter({ $0.id == wallpaperID }).count == 1 else {
                throw ImportFailure.message(
                    ProductText.wallpaperAmbiguous.text)
            }
            renaming = true
            defer { renaming = false }
            try await edits.acquire()
            defer { edits.release() }
            let saved = try await managedStore.rename(wallpaperID: wallpaperID, newTitle: title)
            await beforeLibraryPublication("rename")
            // Publish only after persistence. Never replace playback resources or requests.
            if let index = items.firstIndex(where: { $0.id == wallpaperID }),
                items[index].title != saved.title
            {
                items[index].title = saved.title
            }
            if active?.id == wallpaperID, active?.title != saved.title {
                active?.title = saved.title
            }

        }
    }

    /// Existing UI callers may discard the handle; automatic callers await its outcome.
    @discardableResult func apply(
        _ requested: Wallpaper, source: WallpaperApplySource = .manual
    ) -> WallpaperApplyRequest {
        let item = currentPlaybackRecord(requested)
        guard !quitting, !maintenanceStopped, maintenance.allowsMutation else {
            let request = WallpaperApplyRequest()
            request.finish(.superseded)
            return request
        }

        // A picture beyond the limits is refused before anything shown is touched.
        if item.kind == .image || item.isGIF, let rejection = MediaResourceCheck.rejection(item.url)
        {
            let request = WallpaperApplyRequest()
            presentWallpaperFailure(rejection, item: item, operation: .playbackError)
            request.finish(.failed(rejection))
            return request
        }

        if source == .manual { onPlaybackCommand?(.manualApply) }
        cancelDisplayPreparation()
        let releasesFrozenCoverage =
            transitionRequest != nil && renderers.contains(where: \.hasFrozenDesktop)
        cancelTransition()
        dropDeferredChange()
        if pendingApply != nil { stopPlayback(preserveSelection: true) }
        let request = WallpaperApplyRequest()
        request.restoresFrozenDesktop =
            source == .restoration && manuallyPaused && item.supportsRetainedDesktop
        request.keepsThroughInterruption = source == .manual
        request.waitsForDisplay =
            source == .automatic || (source != .manual && !targetScreens().isEmpty)
        if removingWallpaper == item.id {
            reject(request, ProductText.operationWait.text)
            if releasesFrozenCoverage { updatePolicy() }
            return request
        }
        guard item.kind == .scene || FileManager.default.fileExists(atPath: item.path) else {
            reject(
                request, ProductText.wallpaperMissing.text)
            if releasesFrozenCoverage { updatePolicy() }
            return request
        }
        if source.clearsManualPause { cancelWakeTransition() }
        if source.clearsManualPause, manuallyPaused {
            clearingManualPauseForApply = true
            manuallyPaused = false
            clearingManualPauseForApply = false
        }
        startApply(item, request: request)
        return request
    }

    /// An accepted wallpaper stays until its replacement is ready. Only without one
    /// is a new wallpaper prepared directly.
    private func startApply(_ item: Wallpaper, request: WallpaperApplyRequest) {
        if active != nil, pendingApply == nil {
            if pauseReason != nil {
                deferChange(item, request: request)
                updatePolicy()
                return
            }
            prepareTransition(to: item, request: request)
            // A wallpaper released by a pause that has just ended is loaded again
            // while its replacement is prepared. A frozen one stays as it is.
            if renderers.contains(where: { $0.paused && !$0.hasFrozenDesktop }) { updatePolicy() }
            return
        }
        stopPlayback(preserveSelection: true)
        pendingApply = request
        request.cancel = { [weak self, weak request] in
            guard let self, let request, self.pendingApply === request else { return }
            self.stopPlayback(preserveSelection: true)
        }
        active = item
        updatePolicy()
    }

    /// Ends the running preparation but not its request.
    private func endTransition() {
        transitionRequest = nil
        transitionItem = nil
        transitionTicket = nil
        transitionCopy?.cancel()
        transitionCopy = nil
        transitionTask?.cancel()
        transitionTask = nil
        incomingVideoURL = nil
        preparing = false
    }

    private func cancelTransition(interrupted: Bool = false) {
        guard let request = transitionRequest else { return }
        if interrupted { request.markInterrupted() }
        endTransition()
        request.finish(.superseded)
    }

    /// A temporary interruption keeps the requested change: an explicit Apply stays
    /// pending here, any other one is issued again by its owner.
    private func interruptTransition() {
        guard let request = transitionRequest else { return }
        guard request.keepsThroughInterruption, let item = transitionItem else {
            cancelTransition(interrupted: true)
            return
        }
        endTransition()
        deferChange(item, request: request)
    }

    private func deferChange(_ item: Wallpaper, request: WallpaperApplyRequest) {
        deferredChange = (item, request)
        request.cancel = { [weak self, weak request] in
            guard let self, let request, deferredChange?.request === request else { return }
            dropDeferredChange()
        }
    }

    private func dropDeferredChange() {
        let request = deferredChange?.request
        deferredChange = nil
        request?.finish(.superseded)
    }

    private func prepareTransition(to item: Wallpaper, request: WallpaperApplyRequest) {
        guard let admission = try? maintenance.beginMutation(kind: .runtime) else {
            request.finish(.superseded)
            return
        }
        // The shown wallpaper keeps its file; other work on it stops.
        preparation?.cancel()
        preparation = nil
        cancelVideoChange()
        for renderer in renderers { renderer.abandonVideoReplacement() }
        let ticket = UUID()
        let previous = renderers
        let available = targetScreens()
        let topology = WSSDesktopRefreshTargets.topology(available)
        let screens = allDisplays ? available : Array(available.prefix(1))
        let quality = profile
        // A matching look-ahead becomes the preparation of this change.
        let copy = item.kind == .video ? takeCopy(of: item, profile: quality) : nil
        transitionCopy = copy?.job
        incomingVideoURL = copy?.job.url
        transitionRequest = request
        transitionItem = item
        transitionTicket = ticket
        transitionProfile = quality
        preparing = true
        playbackStatus = .preparing(quality)
        request.cancel = { [weak self, weak request] in
            guard let self, let request, self.transitionRequest === request else { return }
            self.cancelTransition()
            self.updatePolicy()
        }
        let task = Task { [self] in
            defer { admission.finish() }
            await MaintenanceOperation.$id.withValue(admission.id) {
                var candidates: [Renderer] = []
                var candidateFailure: RuntimeDiagnostic?
                defer {
                    for renderer in candidates {
                        retire(renderer)
                    }
                }
                do {
                    guard !screens.isEmpty else {
                        throw ImportFailure.message(ProductText.noDisplay.text)
                    }
                    try Task.checkCancellation()
                    let scene = item.kind == .scene ? try await scenePreparation(item) : nil
                    // The file is complete before any player or window exists.
                    var url = item.url
                    if let copy {
                        url = try await file(from: copy) { [weak self] retry in
                            if self?.transitionTicket == ticket { self?.transitionCopy = retry }
                        }
                    } else if item.kind == .video {
                        throw CancellationError()
                    }
                    try Task.checkCancellation()
                    incomingVideoURL = item.kind == .video ? url : nil
                    var stillBytes = 0
                    for (index, screen) in screens.enumerated() {
                        let renderer = makeRenderer(
                            item, screen: screen, mediaURL: url, quality: quality,
                            playback: scene, ticket: ticket, slotID: displaySlotID(screen, index),
                            onError: { [weak self] diagnostic, renderer in
                                guard let self else { return }
                                if self.transitionTicket == ticket, self.generation != ticket {
                                    candidateFailure = candidateFailure ?? diagnostic
                                } else {
                                    self.rendererFailed(
                                        diagnostic, ticket: ticket, renderer: renderer)
                                }
                            })
                        renderer.readinessLimit = readinessLimit
                        candidates.append(renderer)
                        if scene != nil {
                            let size = renderer.transitionRasterSize
                            stillBytes += Int(size.width) * Int(size.height) * 4
                            guard stillBytes <= 128 * 1024 * 1024 else {
                                throw ImportFailure.message(ProductText.playbackError.text)
                            }
                        }
                        incomingVideoURL = item.kind == .video ? url : nil
                        try await renderer.prepareTransition()
                        try Task.checkCancellation()
                        try rendererStart(renderer, index)
                        if let candidateFailure { throw candidateFailure }
                    }
                    for renderer in candidates {
                        try await renderer.surfaceTransition(
                            above: replaced(by: renderer, in: previous))
                    }
                    if let candidateFailure { throw candidateFailure }
                    try Task.checkCancellation()
                    guard transitionTicket == ticket, maintenance.allowsMutation else {
                        throw CancellationError()
                    }
                    guard topology == WSSDesktopRefreshTargets.topology(targetScreens())
                    else { throw ImportFailure.message(EditorText.desktopTopologyChanged.text) }
                    guard currentPlaybackRecord(item) == item, previous.count == renderers.count,
                        zip(previous, renderers).allSatisfy({ $0 === $1 })
                    else { throw CancellationError() }

                    generation = ticket
                    knownDisplays = displayConfiguration()
                    awaitingDisplay = false
                    displayReconciliationPending = false
                    disconnectedSceneTime = 0
                    replacementPreparationID = nil
                    incomingVideoURL = nil
                    renderers = candidates
                    active = item
                    usingOptimizedVideo = url != item.url
                    for renderer in candidates {
                        // Settings may have changed since this renderer was built.
                        renderer.changeSettings(rendererSettings)
                        renderer.presentTransition(above: replaced(by: renderer, in: previous))
                    }
                    candidates.removeAll()
                    // The new pictures reach the window server before the old ones leave.
                    CATransaction.flush()
                    for renderer in previous { retire(renderer) }
                    transitionRequest = nil
                    transitionItem = nil
                    transitionTicket = nil
                    transitionCopy = nil
                    transitionTask = nil
                    preparing = false
                    defaults.set(item.id.uuidString, forKey: "activeWallpaper")
                    request.finish(.accepted)
                    updatePolicy()
                } catch {
                    guard transitionTicket == ticket else { return }
                    noteDisplayAvailability()
                    incomingVideoURL = nil
                    // A change that a display change overtook is repeated.
                    let overtaken =
                        !screens.isEmpty
                        && topology != WSSDesktopRefreshTargets.topology(targetScreens())
                    if !(error is CancellationError),
                        overtaken && request.keepsThroughInterruption
                            || request.waitsForDisplay && (overtaken || screens.isEmpty)
                    {
                        interruptTransition()
                        updatePolicy()
                        return
                    }
                    endTransition()
                    if error is CancellationError {
                        request.finish(.superseded)
                    } else {
                        presentWallpaperFailure(error, item: item, operation: .playbackError)
                        if let diagnostic = error as? RuntimeDiagnostic, message != nil {
                            messagePresentation = diagnostic.localized()
                        }
                        request.finish(.failed(error))
                    }
                    updatePolicy()
                }
            }
        }
        transitionTask = task
        runtimeTasks.track(task)
        if item.kind == .video { videoTasks.track(task) }
    }
    /// The shown renderer a prepared one takes the place of.
    private func replaced(by candidate: Renderer, in previous: [Renderer]) -> Renderer? {
        let display = WSSDesktopRefreshTargets.number(candidate.screen)
        return previous.first {
            $0.screen === candidate.screen
                || (display != nil && WSSDesktopRefreshTargets.number($0.screen) == display)
        }
    }
    private func currentPlaybackRecord(_ requested: Wallpaper) -> Wallpaper {
        if requested.kind == .image,
            let current = items.first(where: { $0.id == requested.id }), current.kind == .scene
        {
            return current
        }
        return requested
    }
    private func reject(_ request: WallpaperApplyRequest, _ text: String) {
        message = text
        request.finish(.failed(ImportFailure.message(text)))
    }
    private func showProductError(_ detail: String, presentation: ProductText) {
        message = detail
        messagePresentation = presentation.text
    }
    func presentWallpaperFailure(_ error: Error, item: Wallpaper, operation: ProductText) {
        if WSSFailurePresentation(error) != nil || error is WallpaperImportDiagnostic
            || error is MediaResourceError
        {
            message = nil
            importFailureReport = ImportFailureReport(
                failures: [.init(source: item.url, error: error, wallpaperTitle: item.title)],
                heading: operation == .playbackError
                    ? ProductText.wallpaperPlaybackFailed.text : ProductText.editorOpenError.text)
        } else {
            showProductError(error.localizedDescription, presentation: operation)
        }
    }

    private func failPreparation(_ error: Error, item: Wallpaper) {
        presentWallpaperFailure(error, item: item, operation: .playbackError)
        pendingApply?.finish(.failed(error))
        pendingApply = nil
        let waiting = deferredChange
        deferredChange = nil
        stopPlayback(preserveSelection: true)
        // A requested change does not depend on restoring the previous wallpaper.
        if let waiting { startApply(waiting.wallpaper, request: waiting.request) }
    }
    private func rendererFailed(_ diagnostic: RuntimeDiagnostic, ticket: UUID, renderer: Renderer) {
        let text = diagnostic.technicalDescription
        guard generation == ticket, !renderer.stopped else { return }
        // A refused picture names its reason in the interface language.
        var startupText = text
        if case .media = diagnostic { startupText = diagnostic.localized() }
        if startingRenderers {
            startupError = startupError ?? startupText
        } else {
            // Resume can report a synchronous load error inside updatePolicy's
            // renderer loop. Defer policy mutation to avoid reentrant unpausing.
            Task { @MainActor [weak self, weak renderer] in
                guard let self, let renderer, !renderer.stopped, self.generation == ticket else {
                    return
                }
                // While a replacement is prepared, this generation still owns the
                // outgoing windows. Its runtime errors must not pause the replacement.
                guard self.transitionRequest == nil else { return }
                self.showProductError(text, presentation: .playbackError)
                self.messagePresentation = diagnostic.localized()
                self.recordPlayback(.diagnostic(diagnostic))
                if !renderer.hasTransitionStill {
                    if renderer.wallpaper.kind != .scene { renderer.setPaused(true) }
                    self.manuallyPaused = true
                }
            }
        }
    }
    private func prepare(_ item: Wallpaper) {
        let afterImageReplacement = replacementPreparationID == item.id
        guard !quitting, !maintenanceStopped,
            let admission = try? maintenance.beginMutation(kind: .runtime)
        else { return }

        let ticket = UUID()
        generation = ticket
        let quality = profile
        let scenePreparation = self.scenePreparation
        awaitingDisplay = false
        knownDisplays = displayConfiguration()
        preparing = true
        if pauseReason == nil { playbackStatus = .preparing(quality) }
        preparation = Task { [self] in
            defer { admission.finish() }
            await MaintenanceOperation.$id.withValue(admission.id) {

                do {
                    let scenePlayback =
                        item.kind == .scene
                        ? try await scenePreparation(item) : nil
                    try Task.checkCancellation()
                    var url = item.url
                    if item.kind == .video {
                        guard let copy = takeCopy(of: item, profile: quality) else {
                            throw CancellationError()
                        }
                        url = try await file(from: copy)
                    }
                    try Task.checkCancellation()
                    guard generation == ticket else { return }
                    let current = currentPlaybackRecord(item)
                    if current != item {
                        retargetPreparation(to: current)
                        return
                    }
                    let available = targetScreens()
                    let screens = allDisplays ? available : Array(available.prefix(1))
                    guard !screens.isEmpty else {
                        if pendingApply?.waitsForDisplay
                            ?? (defaults.string(forKey: "activeWallpaper") == item.id.uuidString)
                        {
                            awaitDisplay()
                            return
                        }
                        throw ImportFailure.message(ProductText.noDisplay.text)
                    }
                    knownDisplays = displayConfiguration()
                    usingOptimizedVideo = url != item.url
                    startingRenderers = true
                    startupError = nil
                    defer { startingRenderers = false }
                    for (index, screen) in screens.enumerated() {
                        let renderer = makeRenderer(
                            item, screen: screen, mediaURL: url, quality: quality,
                            playback: scenePlayback, ticket: ticket,
                            slotID: displaySlotID(screen, index),
                            onError: { [weak self] error, renderer in
                                self?.rendererFailed(error, ticket: ticket, renderer: renderer)
                            })
                        renderers.append(renderer)
                        if pendingApply?.restoresFrozenDesktop == true, pauseReason == .manual {
                            renderer.startDesktopSlot(
                                offset: 0, reasons: [.manual], surfaceAvailable: true,
                                restoring: true)
                        } else {
                            try rendererStart(renderer, index)
                        }
                        guard generation == ticket, !Task.isCancelled else { return }
                        if let startupError { throw ImportFailure.message(startupError) }
                    }
                    // All targets have accepted synchronous startup. Async decoding,
                    // navigation and later runtime health remain Renderer responsibilities.
                    preparation = nil
                    preparing = false
                    replacementPreparationID = nil
                    defaults.set(item.id.uuidString, forKey: "activeWallpaper")
                    pendingApply?.finish(.accepted)
                    pendingApply = nil
                    updatePolicy()
                } catch {
                    guard generation == ticket, !Task.isCancelled else { return }
                    failPreparation(error, item: item)
                    if afterImageReplacement, WSSFailurePresentation(error) == nil,
                        !(error is WallpaperImportDiagnostic)
                    {
                        let warning = EditorText.desktopWarning.format(
                            EditorErrorPresentation.message(error))
                        message = warning
                        messagePresentation = warning
                    }
                }

            }
        }
        if let preparation {
            runtimeTasks.track(preparation)
            if item.kind == .video { videoTasks.track(preparation) }
        }

    }
    // Shared native player/window construction. Refresh never enters apply() or emits a playlist command.
    private func makeRenderer(
        _ item: Wallpaper, screen: NSScreen, mediaURL: URL, quality: QualityProfile,
        mediaProfile: QualityProfile? = nil, playback: PreparedScenePlayback?, ticket: UUID,
        slotID: DesktopPerformancePanel.DisplayID,
        onError: @escaping (RuntimeDiagnostic, Renderer) -> Void
    ) -> Renderer {
        weak var owner: Renderer?
        let renderer = Renderer(
            maintenance: maintenance, wallpaper: item, screen: screen, mediaURL: mediaURL,
            profile: quality,
            initiallyPaused: true, scenePlayback: playback, sceneFPS: sceneFPS,
            mediaProfile: mediaProfile, sceneRenderResolution: sceneRenderResolution,
            onEvent: { [weak self] event in
                guard let self, let owner, !owner.stopped, self.generation == ticket else { return }
                self.recordPlayback(.diagnostic(event))
            },
            onDiagnostic: { diagnostic in
                guard let owner, !owner.stopped else { return }
                onError(diagnostic, owner)
            },
            onError: { message in
                guard let owner, !owner.stopped else { return }
                onError(.failure(message), owner)
            })
        owner = renderer
        renderer.desktopSlotID = slotID
        renderer.onReplacementFailure = { [weak self] diagnostic in
            guard let self, let owner, !owner.stopped, self.generation == ticket else { return }
            self.showProductError(diagnostic.technicalDescription, presentation: .playbackError)
            self.messagePresentation = diagnostic.localized()
            self.recordPlayback(.diagnostic(diagnostic))
        }
        return renderer
    }

    private func refreshActiveWallpaper(
        id: UUID, playback: PreparedScenePlayback, committedItem: Wallpaper? = nil
    ) throws {
        guard !maintenanceStopped, maintenance.allowsMutation else { return }
        let previous = active
        guard previous?.id == id || renderers.contains(where: { $0.wallpaper.id == id }) else {
            return
        }
        guard let item = committedItem ?? items.first(where: { $0.id == id }) ?? previous,
            item.id == id, item.kind == .scene
        else { throw ScenePlaybackError.notSceneWallpaper }
        cancelDisplayPreparation()
        let repeats = transitionRequest != nil
        interruptTransition()
        defer { if repeats { updatePolicy() } }
        if pendingApply != nil || preparing || renderers.isEmpty {
            guard previous?.id == id else { throw CancellationError() }
            retargetPreparation(to: item)
            return
        }
        let ticket = generation
        let available = targetScreens()
        let topology = WSSDesktopRefreshTargets.topology(available)
        let targets = try WSSDesktopRefreshTargets.select(
            id: id, renderers: renderers, screens: available)
        guard !targets.isEmpty else { return }
        var replacements: [(Int, Renderer)] = []
        var installing = true
        var startupFailure: String?
        func verifyCurrent() throws {
            guard !maintenanceStopped, maintenance.allowsMutation,
                active == previous, generation == ticket, transitionRequest == nil
            else { throw CancellationError() }
            guard topology == WSSDesktopRefreshTargets.topology(targetScreens()) else {
                throw ImportFailure.message(EditorText.desktopTopologyChanged.text)
            }
            if let startupFailure { throw ImportFailure.message(startupFailure) }
        }
        do {
            for target in targets {
                try verifyCurrent()
                let renderer = makeRenderer(
                    item, screen: target.screen, mediaURL: item.url,
                    quality: profile, playback: playback, ticket: ticket,
                    slotID: target.renderer.desktopSlotID,
                    onError: { [weak self] diagnostic, renderer in
                        if installing {
                            startupFailure = diagnostic.technicalDescription
                        } else {
                            self?.rendererFailed(diagnostic, ticket: ticket, renderer: renderer)
                        }
                    })
                renderer.deferPresentation()
                replacements.append((target.index, renderer))
                try rendererStart(renderer, target.index)
                try verifyCurrent()
            }
            for (_, renderer) in replacements { renderer.setPaused(pauseReason != nil) }
            try verifyCurrent()
        } catch {
            installing = false
            for (_, renderer) in replacements {
                retire(renderer)
            }
            throw error
        }
        let old = targets.map(\.renderer)
        // Keep the action generation: unaffected renderer callbacks remain valid.
        // Retired renderer lifetimes suppress their own delayed diagnostics.
        for (index, renderer) in replacements { renderers[index] = renderer }
        if previous?.id == id {
            active = item
            usingOptimizedVideo = false
        }
        installing = false
        for (_, renderer) in replacements { renderer.presentPreparedContent() }
        for renderer in old { retire(renderer) }
    }

    func toggleFavorite(_ item: Wallpaper) {
        guard !maintenanceStopped, maintenance.allowsMutation else { return }
        try? maintenance.withMutation {

            if favorites.contains(item.id) {
                favorites.remove(item.id)
            } else {
                favorites.insert(item.id)
            }
            defaults.set(favorites.map(\.uuidString), forKey: "favorites")

        }
    }
    private var rendererSettings: RendererSettings {
        RendererSettings(
            profile: profile, sceneFPS: sceneFPS, sceneRenderResolution: sceneRenderResolution)
    }
    /// A rebuild closes the desktop windows before the next picture is ready, and
    /// cannot start new players during a pause. Retained formats therefore keep
    /// their renderers. Each one applies the latest settings at once when it plays,
    /// otherwise when its own pause reasons have cleared.
    private func changeSettingsOfRetainedRenderers() -> Bool {
        guard !maintenanceStopped, maintenance.allowsMutation else { return false }
        // A running transition goes on, so its request stays pending. The shown
        // renderers take the change now, the prepared ones when they are adopted.
        if let request = transitionRequest, let item = transitionItem {
            for renderer in renderers + parkedDesktopSlots {
                renderer.changeSettings(rendererSettings)
            }
            // Only a video file depends on the profile: the same request starts
            // over, and the outdated export is discarded.
            if item.kind == .video, transitionProfile != profile {
                endTransition()
                prepareTransition(to: item, request: request)
            } else {
                playbackStatus = .preparing(profile)
            }
            return true
        }
        guard pendingApply == nil, !preparing else { return false }
        let slots = renderers + parkedDesktopSlots
        guard !slots.isEmpty, slots.allSatisfy(\.wallpaper.supportsRetainedDesktop),
            slots.contains(where: \.paused) || slots.allSatisfy(\.takesSettingsWhilePlaying)
        else { return false }
        // A copy still in preparation for another profile is of no use any more.
        if videoChange != nil, videoChangeProfile != profile {
            cancelVideoChange()
            for renderer in slots { renderer.abandonVideoReplacement() }
        }
        for renderer in slots { renderer.changeSettings(rendererSettings) }
        applyVideoProfileAfterResume()
        return true
    }
    private func cancelVideoChange() {
        videoChangeID = UUID()
        videoChange?.cancel()
        videoChange = nil
        incomingVideoURL = nil
    }
    /// A playing video continues with its current file while the copy for the new
    /// profile is prepared, and then continues with it at the same position.
    private func applyVideoProfileAfterResume() {
        guard !quitting, videoChange == nil, !preparing, transitionRequest == nil,
            pendingApply == nil,
            let item = active, item.kind == .video,
            let quality = renderers.first(where: \.needsVideoCopy)?.profile,
            let admission = try? maintenance.beginMutation(kind: .runtime)
        else { return }
        videoChangeID = UUID()
        let id = videoChangeID
        videoChangeProfile = quality
        videoChange = Task { [weak self] in
            defer { admission.finish() }
            await MaintenanceOperation.$id.withValue(admission.id) {
                guard let self else { return }
                var targets: [Renderer] = []
                do {
                    let url = try await self.makeVideoOptimizer().preparedURL(
                        for: item, profile: quality,
                        protectedURLs: { [weak self] in self?.usedVideoURLs ?? [] },
                        beforeExport: { [weak self] in await self?.yieldLookAhead() })
                    try Task.checkCancellation()
                    guard self.videoChangeID == id else { return }
                    self.incomingVideoURL = url
                    targets = self.renderers.filter {
                        $0.needsVideoCopy && $0.profile == quality
                    }
                    for renderer in targets {
                        do {
                            try await renderer.replaceVideo(with: url, for: quality)
                        } catch is CancellationError {
                            // This display paused or went away; others continue.
                            try Task.checkCancellation()
                        }
                    }
                } catch {
                    guard !Task.isCancelled, self.videoChangeID == id else { return }
                    if targets.isEmpty {
                        targets = self.renderers.filter {
                            $0.needsVideoCopy && $0.profile == quality
                        }
                    }
                    for renderer in targets where renderer.needsVideoCopy {
                        renderer.keepVideoCopy()
                    }
                    self.presentWallpaperFailure(error, item: item, operation: .playbackError)
                }
                guard self.videoChangeID == id else { return }
                self.videoChange = nil
                self.incomingVideoURL = nil
                self.usingOptimizedVideo = self.renderers.contains { $0.mediaURL != item.url }
                self.applyVideoProfileAfterResume()
            }
        }
        if let videoChange {
            runtimeTasks.track(videoChange)
            videoTasks.track(videoChange)
        }
    }
    var usedVideoURLs: [URL] {
        (renderers + parkedDesktopSlots).map(\.mediaURL)
            + [incomingVideoURL, lookAhead?.url].compactMap { $0 }
    }

    // MARK: Video file preparation and playlist look-ahead

    /// An explicit request to play ends a manual pause, like an explicit Apply.
    func endManualPause() {
        guard !quitting, !maintenanceStopped, maintenance.allowsMutation else { return }
        cancelWakeTransition()
        if manuallyPaused { manuallyPaused = false }
    }

    /// The playlist entry that is due next, or nil. A video that needs an own copy
    /// is prepared at once; nothing else is prepared and no player is created.
    func prepareAhead(_ item: Wallpaper?, afterAdoption: Bool = false) {
        if afterAdoption { lookAheadHeldBack = false }
        if let item, failedLookAhead.map({ $0.id != item.id || $0.path != item.path }) == true {
            failedLookAhead = nil
        }
        upcoming = item
        // Later, so that a change which is requested right now can take the job over.
        scheduleLookAhead()
    }
    /// Whether the look-ahead preparation or its file exists.
    var lookAheadWallpaperID: UUID? { lookAhead?.item.id }
    var lookAheadFile: URL? { lookAhead?.url }

    private func scheduleLookAhead() {
        guard !lookAheadScheduled, upcoming != nil || lookAhead != nil else { return }
        lookAheadScheduled = true
        Task { [weak self] in
            guard let self else { return }
            lookAheadScheduled = false
            reconcileLookAhead()
        }
    }

    private func reconcileLookAhead() {
        let wanted = upcoming.flatMap { entry in
            items.first { $0.id == entry.id }.flatMap {
                $0.kind == .video && $0.id != active?.id && $0.id != removingWallpaper ? $0 : nil
            }
        }
        // A pause, a missing display, memory pressure, backup, restore and Quit.
        let interrupted =
            quitting || maintenanceStopped || maintenance.state != .normal || pauseReason != nil
            || displaysMissing
        if let job = lookAhead {
            let current = wanted.map { job.matches($0, profile) } ?? false
            if !current || interrupted && job.url == nil { dropLookAhead() }
        }
        // A change that is wanted now comes first.
        guard !interrupted, !lookAheadHeldBack, !preparing, pendingApply == nil,
            transitionRequest == nil, deferredChange == nil, videoChange == nil,
            lookAhead == nil, profile != .original, let wanted
        else { return }
        if let failed = failedLookAhead, failed.id == wanted.id, failed.path == wanted.path,
            failed.profile == profile
        {
            return
        }
        guard let job = startCopy(of: wanted, profile: profile, ahead: true) else { return }
        lookAhead = job
        let observer = Task { [weak self] in
            do {
                let url = try await job.value()
                if self?.lookAhead === job { job.url = url }
            } catch {
                guard let self, lookAhead === job else { return }
                lookAhead = nil
                guard !(error is CancellationError) else { return }
                failedLookAhead = (job.item.id, job.item.path, job.profile)
                let value = error as NSError
                Logger(subsystem: ProductIdentity.bundleIdentifier, category: "video-cache").notice(
                    "look-ahead preparation failed: domain=\(value.domain, privacy: .public) code=\(value.code, privacy: .public)"
                )
            }
        }
        videoTasks.track(observer)
    }

    private func startCopy(of item: Wallpaper, profile: QualityProfile, ahead: Bool)
        -> VideoCopyJob?
    {
        guard !quitting, let admission = try? maintenance.beginMutation(kind: .runtime) else {
            return nil
        }
        // Only a cancelled one is waited for; a running one is displaced on demand.
        let predecessor = lastCopy.flatMap { $0.task.isCancelled ? $0 : nil }
        let optimizer = makeVideoOptimizer()
        let task = Task { [weak self] () async throws -> URL in
            defer { admission.finish() }
            return try await MaintenanceOperation.$id.withValue(admission.id) {
                // A cancelled preparation ends first, as far as it ends at all.
                await predecessor?.ended()
                try Task.checkCancellation()
                return try await optimizer.preparedURL(
                    for: item, profile: profile,
                    protectedURLs: { [weak self] in self?.usedVideoURLs ?? [] },
                    beforeExport: ahead ? nil : { [weak self] in await self?.yieldLookAhead() })
            }
        }
        let job = VideoCopyJob(
            item: item, profile: profile, limit: copyEndLimit, release: { admission.finish() },
            task: task)
        lastCopy = job
        return job
    }

    /// The preparation for a change that is wanted now. A matching look-ahead is
    /// taken over, running or finished.
    private func takeCopy(of item: Wallpaper, profile: QualityProfile)
        -> (job: VideoCopyJob, taken: Bool)?
    {
        if let job = lookAhead, job.matches(item, profile) {
            lookAhead = nil
            upcoming = nil
            return (job, true)
        }
        return startCopy(of: item, profile: profile, ahead: false).map { ($0, false) }
    }

    /// A look-ahead that fails after it was taken over still leaves the change its
    /// one regular attempt.
    private func file(
        from copy: (job: VideoCopyJob, taken: Bool), retrying: (VideoCopyJob) -> Void = { _ in }
    ) async throws -> URL {
        do {
            return try await copy.job.value()
        } catch {
            guard copy.taken, !(error is CancellationError), !Task.isCancelled,
                let retry = startCopy(of: copy.job.item, profile: copy.job.profile, ahead: false)
            else { throw error }
            retrying(retry)
            return try await retry.value()
        }
    }

    private func dropLookAhead() {
        let job = lookAhead
        lookAhead = nil
        job?.cancel()
    }

    /// An export that is needed now displaces the look-ahead.
    private func yieldLookAhead() async {
        guard let job = lookAhead, job.url == nil else { return }
        dropLookAhead()
        await job.ended()
    }
    /// Rebuild the current target without creating or completing a new external request.
    private func reapply() {
        guard !maintenanceStopped, maintenance.allowsMutation else { return }
        guard let item = active else { return }
        interruptTransition()
        let request = pendingApply
        let waiting = deferredChange
        let replacementID = replacementPreparationID
        pendingApply = nil
        deferredChange = nil
        stopPlayback(preserveSelection: true)
        pendingApply = request
        deferredChange = waiting
        replacementPreparationID = replacementID
        active = item
        updatePolicy()

    }
    func canRemove(_ item: Wallpaper?) -> Bool {
        guard let item else { return false }
        return !maintenanceStopped && maintenance.allowsNewOperations
            && !importing && !renaming && storageLoadError == nil
            && items.contains { $0.id == item.id }
    }
    func remove(_ item: Wallpaper) {
        guard !maintenanceStopped, maintenance.allowsMutation else { return }

        guard !importing, !renaming else {
            message = ProductText.operationWait.text
            return
        }
        guard storageLoadError == nil else {
            message = storageLoadError
            messagePresentation = ProductText.libraryLoadError.text
            return
        }
        guard let existing = items.first(where: { $0.id == item.id }) else { return }
        let backupLease: LibraryMutationBarrier.Lease
        do { backupLease = try LibraryMutationBarrier.shared.mutation() } catch {
            showProductError(error.localizedDescription, presentation: .operationWait)
            return
        }
        guard !maintenanceStopped, let admission = try? maintenance.beginMutation() else { return }
        removingWallpaper = existing.id
        if upcoming?.id == existing.id { upcoming = nil }
        if lookAhead?.item.id == existing.id { dropLookAhead() }
        removePlayback(of: existing.id)
        importing = true
        Task {
            defer { admission.finish() }
            await MaintenanceOperation.$id.withValue(admission.id) {

                defer { withExtendedLifetime(backupLease) {} }
                do {
                    // Its file is not removed under a preparation that reads it.
                    if let copy = lastCopy, copy.item.id == existing.id, copy.task.isCancelled {
                        await copy.ended()
                    }
                    try await edits.acquire()
                    defer { edits.release() }
                    let warning = try await managedStore.remove(existing, existing: items)
                    await beforeLibraryPublication("remove")
                    onPlaybackCommand?(.remove(existing.id))
                    items.removeAll { $0.id == existing.id }
                    webThumbnails?.discard(existing.id)
                    favorites.remove(existing.id)
                    defaults.set(favorites.map(\.uuidString), forKey: "favorites")
                    if selected == existing.id { selected = nil }
                    if let warning {
                        showProductError(warning, presentation: .removeCleanupWarning)
                    }
                } catch { showProductError(error.localizedDescription, presentation: .removeError) }
                removingWallpaper = nil
                importing = false

            }
        }

    }
    /// Ends what involves a wallpaper that is about to be deleted.
    private func removePlayback(of id: UUID) {
        let change =
            transitionRequest.flatMap { request in transitionItem.map { ($0, request) } }
            ?? deferredChange.map { ($0.wallpaper, $0.request) }
        if active?.id == id {
            // A different wallpaper that was already requested is still wanted.
            if let change, change.0.id != id {
                if transitionRequest != nil { endTransition() }
                deferredChange = nil
                stopPlayback()
                startApply(change.0, request: change.1)
            } else {
                stopPlayback()
            }
        } else if change?.0.id == id {
            cancelTransition()
            dropDeferredChange()
            updatePolicy()
        }
    }
    func stop(preserveSelection: Bool = false) {
        guard preserveSelection || (!maintenanceStopped && maintenance.allowsMutation) else {
            return
        }

        onPlaybackCommand?(preserveSelection ? .shutdown : .stop)
        upcoming = nil
        dropLookAhead()
        stopPlayback(
            preserveSelection: preserveSelection, clearManualPause: !preserveSelection)

    }
    /// Ends playback for a regular quit and keeps the selection. Nothing new is
    /// applied or exported afterwards.
    func prepareToQuit() {
        quitting = true
        closePerformancePanel()
        stop(preserveSelection: true)
    }
    /// Waits until cancelled video preparations have removed their temporary
    /// folders, at most for `limit`. Without one it returns at once. A folder left
    /// behind by a longer cancellation is removed by a later preparation.
    @discardableResult func finishVideoPreparations(limit: Duration = .seconds(3)) async -> Bool {
        let drain = videoTasks
        let ended: Bool = await withCheckedContinuation {
            (continuation: CheckedContinuation<Bool, Never>) in
            let waiter = OneShotContinuation(continuation)
            let timeout = Task {
                do { try await Task.sleep(for: limit) } catch { return }
                waiter.resume(false)
            }
            Task {
                await drain.cancelAndDrain()
                timeout.cancel()
                waiter.resume(true)
            }
        }
        if !ended {
            Logger(subsystem: ProductIdentity.bundleIdentifier, category: "video-cache").error(
                "quitting although a cancelled video preparation has not ended in time")
        }
        return ended
    }
    private func stopPlayback(
        preserveSelection: Bool = false, clearManualPause: Bool = false
    ) {
        cancelWakeTransition()
        cancelDisplayPreparation()
        disconnectedSceneTime = 0
        displayReconciliationPending = false
        cancelVideoChange()
        cancelTransition()
        replacementPreparationID = nil
        pendingApply?.finish(.superseded)
        pendingApply = nil
        dropDeferredChange()
        if !preserveSelection { defaults.removeObject(forKey: "activeWallpaper") }
        generation = UUID()
        preparation?.cancel()
        preparation = nil
        awaitingDisplay = false
        preparing = false
        for renderer in renderers { retire(renderer) }
        renderers.removeAll()
        active = nil
        usingOptimizedVideo = false
        if clearManualPause, manuallyPaused { manuallyPaused = false }
        playbackStatus = .stopped
    }
    private func retire(_ renderer: Renderer) {
        renderer.stop()
        let task = Task { await renderer.stopAndDrainForMaintenance() }
        rendererTasks.track(task)
    }
    func stopAndDrainForMaintenance() async {
        // Finish accepted imports/saves and their preference/model continuations
        // before the terminal flag starts rejecting even previously accepted work.
        await maintenance.drainMutations()
        maintenanceStopped = true
        await livePreview.shutdownAndDrain()
        await webThumbnails?.shutdownAndDrain()
        stop(preserveSelection: true)
        await lastCopy?.ended()
        memoryRecovery?.cancel()
        pressureSource?.cancel()
        if let powerSource { CFRunLoopSourceInvalidate(powerSource) }
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        await runtimeTasks.cancelAndDrain()
        await rendererTasks.cancelAndDrain()
        await memoryRecovery?.value
        await maintenance.drain()
    }
    func clearCache() {
        guard !maintenanceStopped, maintenance.allowsMutation else { return }
        try? maintenance.withMutation {

            guard !preparing else {
                message = ProductText.operationWait.text
                return
            }
            // Not refilled before the playlist has shown its next entry.
            lookAheadHeldBack = true
            dropLookAhead()
            do {
                try makeVideoOptimizer().trim(to: 0, excluding: usedVideoURLs)
            } catch { showProductError(error.localizedDescription, presentation: .cacheError) }

        }
    }
    private func cancelDisplayPreparation() {
        displayPreparationID = UUID()
        displayPreparation?.cancel()
        displayPreparation = nil
    }

    private func enabledScreens() -> [NSScreen] {
        let screens = targetScreens()
        return allDisplays ? screens : Array(screens.prefix(1))
    }

    @objc private func displayConfigurationChanged() {
        displaysChanged()
        scheduleWakeCompletion()
    }

    private func displayConfiguration() -> DisplayConfiguration {
        let screens = targetScreens()
        return DisplayConfiguration(
            allDisplays: allDisplays,
            topology: WSSDesktopRefreshTargets.topology(screens),
            slots: screens.enumerated().map { displaySlotID($0.element, $0.offset) },
            colorProfiles: screens.map { $0.colorSpace?.iccProfileData })
    }

    private func noteDisplayAvailability() {
        let missing = targetScreens().isEmpty
        if displaysMissing != missing { displaysMissing = missing }
    }

    /// Keeps the wallpaper and a pending change until a display returns.
    private func awaitDisplay() {
        noteDisplayAvailability()
        awaitingDisplay = true
        preparation = nil
        preparing = false
        playbackStatus = .ready
    }

    func displaysChanged() {
        guard !maintenanceStopped, maintenance.allowsMutation else { return }
        noteDisplayAvailability()
        guard let item = active else { return }
        let configuration = displayConfiguration()
        if awaitingDisplay {
            guard !displaysMissing else { return }
            knownDisplays = configuration
            updatePolicy()
            return
        }
        guard configuration != knownDisplays else {
            // A repeated message must not cancel or restart a running change. Kept
            // renderers are still reconciled: after sleep this restores their windows.
            if !preparing, pendingApply == nil, item.supportsRetainedDesktop {
                reconcileDesktopDisplays(item)
            }
            return
        }
        knownDisplays = configuration
        guard item.supportsRetainedDesktop, pendingApply == nil else {
            reapply()
            return
        }
        let releasesFrozenCoverage =
            transitionRequest != nil
            && renderers.contains(where: \.hasFrozenDesktop)
        interruptTransition()
        guard !preparing else {
            reapply()
            return
        }
        reconcileDesktopDisplays(item)
        if releasesFrozenCoverage || deferredChange != nil { updatePolicy() }
    }

    private func reconcileDesktopDisplays(
        _ item: Wallpaper, prepared: PreparedScenePlayback? = nil
    ) {
        awaitingDisplay = false
        knownDisplays = displayConfiguration()
        let targets = enabledScreens()
        let current = renderers + parkedDesktopSlots
        let targetIDs = targets.enumerated().map { displaySlotID($0.element, $0.offset) }
        let matches = WSSDesktopRefreshTargets.matchSlots(
            current: current.map(\.desktopSlotID), target: targetIDs)
        let retained = Set(matches.compactMap { $0 })
        let template = current.compactMap { $0.scene as? WSSStaticPlayer }.first
        let source = prepared ?? template.map { PreparedScenePlayback(wss: $0.resources) }
        let mediaURL = current.first?.mediaURL ?? item.url
        let mediaProfile = current.first?.mediaProfile
        if let template { disconnectedSceneTime = template.elapsed }
        let reasons = desktopPauseReasons
        let mayPrepare =
            !wakeTransition && Renderer.canRetainScene(for: reasons)
            && !conditions.surfaceUnavailable
        let missing = matches.contains(nil)
        if !missing { cancelDisplayPreparation() }

        let previouslyParked = Set(parkedDesktopSlots.map(ObjectIdentifier.init))
        var parked: [Renderer] = []
        for (index, renderer) in current.enumerated()
        where !retained.contains(index)
            || (conditions.surfaceUnavailable
                && previouslyParked.contains(ObjectIdentifier(renderer)))
        {
            if wakeTransition && Renderer.canRetainScene(for: reasons) {
                if !previouslyParked.contains(ObjectIdentifier(renderer)) {
                    renderer.applyPauseReasons(reasons, surfaceAvailable: false)
                    renderer.hideDesktopSlot()
                }
                parked.append(renderer)
            } else {
                retire(renderer)
            }
        }
        let parkedIDs = Set(parked.map(ObjectIdentifier.init))
        parkedDesktopSlots = parked
        var result: [Renderer] = []
        let ticket = generation
        for (targetIndex, screen) in targets.enumerated() {
            if let index = matches[targetIndex] {
                let renderer = current[index]
                guard !parkedIDs.contains(ObjectIdentifier(renderer)), !renderer.stopped else {
                    continue
                }
                renderer.updateScreen(screen)
                if previouslyParked.contains(ObjectIdentifier(renderer)) {
                    renderer.showDesktopSlot()
                    renderer.applyPauseReasons(
                        reasons, surfaceAvailable: !conditions.surfaceUnavailable)
                }
                result.append(renderer)
            } else if mayPrepare, source != nil || item.kind != .scene {
                let renderer = makeRenderer(
                    item, screen: screen, mediaURL: mediaURL, quality: profile,
                    mediaProfile: mediaProfile, playback: source, ticket: ticket,
                    slotID: targetIDs[targetIndex],
                    onError: { [weak self] error, renderer in
                        self?.rendererFailed(error, ticket: ticket, renderer: renderer)
                    })
                renderer.startDesktopSlot(
                    offset: disconnectedSceneTime, reasons: reasons, surfaceAvailable: true)
                result.append(renderer)
            }
        }
        if result.map(ObjectIdentifier.init) != renderers.map(ObjectIdentifier.init) {
            renderers = result
        }
        if item.kind == .video, !result.isEmpty { usingOptimizedVideo = mediaURL != item.url }
        displayReconciliationPending = result.count != targets.count || targets.isEmpty
        if reasons.isEmpty {
            playbackStatus = result.isEmpty ? .ready : .playing(displayCount: result.count)
        }

        if item.kind == .scene, mayPrepare, missing, source == nil, displayPreparation == nil,
            defaults.string(forKey: "activeWallpaper") == item.id.uuidString,
            let admission = try? maintenance.beginMutation(kind: .runtime)
        {
            let id = displayPreparationID
            displayPreparation = Task { [weak self] in
                defer { admission.finish() }
                await MaintenanceOperation.$id.withValue(admission.id) {
                    guard let self else { return }
                    defer {
                        if self.displayPreparationID == id { self.displayPreparation = nil }
                    }
                    do {
                        let prepared = try await self.scenePreparation(item)
                        guard !Task.isCancelled, self.displayPreparationID == id,
                            self.generation == ticket, self.active == item,
                            self.transitionRequest == nil
                        else { return }
                        self.reconcileDesktopDisplays(
                            item, prepared: prepared)
                        if self.deferredChange != nil { self.updatePolicy() }
                    } catch {
                        guard !Task.isCancelled, self.displayPreparationID == id,
                            self.generation == ticket, self.active == item
                        else { return }
                        self.presentWallpaperFailure(error, item: item, operation: .playbackError)
                    }
                }
            }
            if let displayPreparation { runtimeTasks.track(displayPreparation) }
        }
    }

    private var desktopPauseReasons: Set<PauseReason> {
        var reasons = conditions.reasons(conserve: conserve, pauseOnBattery: pauseOnBattery)
        if wakeTransition { reasons.insert(.sleep) }
        return reasons
    }

    private func beginWakeTransition() {
        guard active?.supportsRetainedDesktop == true else { return }
        wakeTransition = true
        wakeCompletion?.cancel()
        wakeCompletion = nil
        wakeDeadline = nil
    }

    private func scheduleWakeCompletion() {
        guard wakeTransition else { return }
        if conditions.surfaceUnavailable {
            guard !parkedDesktopSlots.isEmpty, wakeCompletion == nil else { return }
            // Bound retention even when a display sleeps without the whole Mac sleeping.
            wakeCompletion = Task { [weak self] in
                do { try await SuspendingClock().sleep(for: .seconds(30)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                self.wakeCompletion = nil
                if self.conditions.surfaceUnavailable {
                    self.releaseParkedSlots()
                } else {
                    self.scheduleWakeCompletion()
                }
            }
            return
        }
        let now = ContinuousClock.now
        let deadline = wakeDeadline ?? now.advanced(by: .seconds(15))
        wakeDeadline = deadline
        // Late display notifications extend the quiet interval, within the wake deadline.
        let finish = min(deadline, now.advanced(by: .seconds(5)))
        wakeCompletion?.cancel()
        wakeCompletion = Task { [weak self] in
            do { try await ContinuousClock().sleep(until: finish) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.wakeCompletion = nil
            if self.conditions.surfaceUnavailable {
                self.scheduleWakeCompletion()
            } else {
                self.finishWakeTransition()
            }
        }
    }

    func finishWakeTransition() {
        guard wakeTransition, !conditions.surfaceUnavailable else { return }
        if let active, active.supportsRetainedDesktop, pendingApply == nil, !preparing {
            reconcileDesktopDisplays(active)
        }
        cancelWakeTransition()
        displaysChanged()
        updatePolicy()
    }

    private func releaseParkedSlots() {
        let parked = parkedDesktopSlots
        parkedDesktopSlots.removeAll()
        for renderer in parked { retire(renderer) }
    }

    private func cancelWakeTransition() {
        wakeCompletion?.cancel()
        wakeCompletion = nil
        wakeDeadline = nil
        wakeTransition = false
        releaseParkedSlots()
    }

    @objc func systemSleep() {
        beginWakeTransition()
        conditions.systemSleeping = true
        updatePolicy()
        scheduleWakeCompletion()
    }
    @objc func systemWake() {
        conditions.systemSleeping = false
        updatePolicy()
        scheduleWakeCompletion()
    }
    @objc func screenSleep() {
        beginWakeTransition()
        conditions.sleeping = true
        updatePolicy()
        scheduleWakeCompletion()
    }
    @objc func screenWake() {
        conditions.sleeping = false
        updatePolicy()
        scheduleWakeCompletion()
    }
    @objc func sessionInactive() {
        conditions.inactive = true
        updatePolicy()
        scheduleWakeCompletion()
    }
    @objc func sessionActive() {
        conditions.inactive = false
        updatePolicy()
        scheduleWakeCompletion()
    }
    @objc func updatePolicy() {
        guard !maintenanceStopped, maintenance.allowsMutation else { return }

        noteDisplayAvailability()
        conditions.manual = manuallyPaused
        conditions.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        conditions.hot = [.serious, .critical].contains(ProcessInfo.processInfo.thermalState)
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
        {
            conditions.onBattery = (type as String) == kIOPSBatteryPowerValue
        }
        let reasons = desktopPauseReasons
        let reason = PauseReason.allCases.first(where: reasons.contains)
        if pauseReason != reason { pauseReason = reason }
        // Apply will either replace the renderers or keep their frozen coverage during preparation.
        if clearingManualPauseForApply { return }
        if reason != nil {
            interruptTransition()
            cancelVideoChange()
        }
        // Preserve the usual interruption policy for system pauses and rotations.
        let restoreStill =
            pendingApply?.restoresFrozenDesktop == true && reasons == [.manual]
            && !conditions.surfaceUnavailable
        if reason != nil, preparing, !restoreStill {
            generation = UUID()
            preparation?.cancel()
            preparation = nil
            preparing = false
        }
        if !Renderer.canRetainScene(for: reasons) {
            releaseParkedSlots()
        }
        if !Renderer.canRetainScene(for: reasons) || conditions.surfaceUnavailable {
            cancelDisplayPreparation()
        }
        for renderer in renderers where !(transitionRequest != nil && renderer.hasFrozenDesktop) {
            renderer.applyPauseReasons(reasons, surfaceAvailable: !conditions.surfaceUnavailable)
        }
        defer { applyVideoProfileAfterResume() }
        guard let active else {
            playbackStatus = .ready
            return
        }
        if displayReconciliationPending, active.supportsRetainedDesktop,
            pendingApply == nil, transitionRequest == nil, !preparing,
            defaults.string(forKey: "activeWallpaper") == active.id.uuidString
        {
            reconcileDesktopDisplays(active)
            if let reason { playbackStatus = .paused(reason) }
            if reason != nil || deferredChange == nil { return }
        }
        if let reason {
            playbackStatus = .paused(reason)
            if restoreStill, renderers.isEmpty, !preparing, !displaysMissing {
                prepare(active)
            }
            return
        }
        // A waiting change starts once the shown wallpaper is back; it needs a display.
        if !preparing, !displaysMissing, !renderers.isEmpty, let deferred = deferredChange {
            deferredChange = nil
            startApply(currentPlaybackRecord(deferred.wallpaper), request: deferred.request)
            return
        }
        if renderers.isEmpty, !preparing, !wakeTransition {
            if awaitingDisplay, displaysMissing {
                playbackStatus = .ready
            } else {
                prepare(active)
            }
            return
        }
        if !preparing {
            playbackStatus = .playing(displayCount: renderers.count)
        }

    }
}
