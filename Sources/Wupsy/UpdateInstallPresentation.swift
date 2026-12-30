import AppKit
import Combine

extension UpdateWindowContent {
    /// What a running operation shows. Nil while an existing window of Wupsy is in front:
    /// the question about unsaved changes, the file dialog and the backup progress.
    @MainActor init?(
        _ update: UpdateInstallCoordinator, installed: String, language: String? = nil
    ) {
        func text(_ key: UpdateInstallText) -> String { key.text(language: language) }
        let version = update.offer?.version.description ?? ""
        switch update.state {
        case .idle, .resolvingEditors, .backingUp: return nil
        case .searching:
            self.init(form: .progress, title: text(.searching), dismiss: .cancel)
        case .offered:
            self.init(
                form: .offer, title: UpdateText.available.text(language: language),
                detail: UpdateText.availableDetail.format(installed, version, language: language),
                iconSize: 48, dismiss: .cancel, actions: [.install, .backUpAndInstall])
            notesTitle = UpdateInstallText.notesTitle.format(version, language: language)
            switch update.notes.selection(language: language) {
            case .matching(let value): notes = value
            case .otherLanguage(let value):
                notes = value
                notesHint = text(
                    update.notes.selection(language: "de") == .matching(value)
                        ? .notesOnlyGerman : .notesOnlyEnglish)
            case .missing: notesHint = text(.notesMissing)
            }
        case .confirmingIncompleteBackup:
            self.init(
                title: text(.incompleteTitle), detail: text(.incompleteDetail), dismiss: .cancel,
                actions: [.installAnyway], standard: .cancel)
        case .downloading:
            self.init(
                form: .progress,
                title: UpdateInstallText.downloading.format(version, language: language),
                dismiss: .cancel)
        case .preparing, .finalCheck:
            self.init(
                form: .progress, title: text(.preparing), detail: text(.preparingDetail),
                dismiss: .cancel)
        case .approved:
            self.init(
                form: .progress, title: text(.restarting), detail: text(.restartingDetail))
        case .withdrawing:
            self.init(
                form: .progress, title: text(.withdrawing),
                detail: update.reached == .preparing ? text(.withdrawingPreparing) : "")
        case .unconfirmed:
            self.init(
                title: text(.unconfirmedTitle), detail: text(.unconfirmedDetail), dismiss: .close,
                actions: [.quitAnyway, .retry])
        }
    }

    /// The message after an operation. Nil if the user ended it and needs no explanation.
    @MainActor init?(
        _ notice: UpdateInstallCoordinator.Notice, reached: UpdateInstallCoordinator.Stage,
        installed: String, folder: String, language: String? = nil
    ) {
        func text(_ key: UpdateInstallText) -> String { key.text(language: language) }
        /// Only after a confirmed withdrawal that came before the approval: until then no
        /// installation can have begun.
        func unchanged(_ detail: String, _ actions: [UpdateWindowAction]) -> Self {
            .init(
                title: text(.failedTitle), detail: detail + "\n\n" + text(.unchanged),
                dismiss: .close, actions: actions)
        }
        func searchFailed(_ detail: String, _ actions: [UpdateWindowAction]) -> Self {
            .init(
                title: UpdateText.failed.text(language: language), detail: detail,
                dismiss: .close, actions: actions)
        }
        let again: [UpdateWindowAction] = [.downloadPage, .searchAgain]
        let move = Self(
            title: text(.locationTitle), detail: text(.moveDetail), dismiss: .close)
        let rights = Self(
            title: text(.locationTitle),
            detail: UpdateInstallText.rightsDetail.format(folder, language: language),
            dismiss: .close, actions: [.downloadPage])
        let busy = Self(title: text(.busyTitle), detail: text(.busyDetail), dismiss: .close)
        switch notice {
        case .cancelled, .quit, .editorsCancelled, .incompleteBackupDeclined,
            .withdrawalUnconfirmed:
            return nil
        case .upToDate:
            self.init(
                title: UpdateText.current.text(language: language),
                detail: UpdateText.currentDetail.format(installed, language: language),
                iconSize: 64, dismiss: .close)
        case .maintenanceActive, .backupUnavailable: self = busy
        case .location(.readOnlyVolume), .location(.translocated): self = move
        case .location(.notWritable), .location(.otherOwner): self = rights
        case .location(.runningAsRoot):
            self.init(title: text(.busyTitle), detail: text(.rootDetail), dismiss: .close)
        case .conditionsChanged: self = unchanged(text(.changedDetail), [.searchAgain])
        case .attemptNotRecorded: self = unchanged(text(.recordDetail), again)
        case .quitRefused:
            // Approved before, but withdrawn with confirmation; claims no more than that.
            self.init(
                title: text(.failedTitle), detail: text(.quitRefusedDetail), dismiss: .close,
                actions: [.searchAgain])
        case .backupFailed(let phase, let error):
            self = unchanged(
                phase.localizedFailureTitle(language: language) + "\n"
                    + BackupErrorPresentation.detail(error, language: language), [.searchAgain])
        case .failed(.unsuitableLocation): self = move
        case .failed(.notWritable): self = rights
        case .failed(let failure):
            switch reached {
            case .none, .searching:
                switch failure {
                case .notAuthentic:
                    self = searchFailed(text(.notAuthenticDetail), [.downloadPage])
                case .search(let cause):
                    self = searchFailed(
                        UpdateInstallText(cause).text(language: language), again)
                default: self = searchFailed(text(.searchFailedDetail), again)
                }
            case .approved:
                self.init(
                    title: text(.notCompletedTitle), detail: text(.unclearDetail),
                    dismiss: .close, actions: again)
            case .offered, .downloading, .preparing, .ready:
                switch failure {
                case .notAuthentic:
                    self = unchanged(text(.notAuthenticDetail), [.downloadPage])
                case .network where reached == .downloading:
                    self = unchanged(text(.downloadFailedDetail), again)
                case .authorizationDeclined:
                    self = unchanged(text(.authorizationDetail), again)
                default: self = unchanged(text(.errorDetail), again)
                }
            }
        }
    }

    init(_ notice: UpdateLaunchReview.Notice, installed: String, language: String? = nil) {
        switch notice {
        case .updated(let version, true):
            self.init(
                title: UpdateInstallText.updatedTitle.text(language: language),
                detail: UpdateInstallText.updatedDetail.format(version, language: language),
                iconSize: 64, dismiss: .close)
        case .updated(let version, false):
            self.init(
                title: UpdateInstallText.damagedTitle.text(language: language),
                detail: UpdateInstallText.damagedDetail.format(version, language: language),
                dismiss: .close, actions: [.downloadPage])
        case .notCompleted(let version):
            self.init(
                title: UpdateInstallText.notCompletedTitle.text(language: language),
                detail: UpdateInstallText.notCompletedDetail.format(
                    installed, version, language: language),
                dismiss: .close, actions: [.downloadPage, .searchAgain])
        }
    }
}

extension UpdateInstallText {
    init(_ cause: UpdateSearchFailure) {
        switch cause {
        case .offline: self = .searchOffline
        case .serverUnreachable: self = .searchUnreachable
        case .timedOut: self = .searchTimedOut
        case .missing: self = .searchMissing
        case .serverError: self = .searchServerError
        case .unreadable: self = .searchUnreadable
        }
    }
}

/// Shows the operations of `UpdateInstallCoordinator` in one window. An automatic search
/// stays invisible until it has an offer; from then on both kinds are the same.
@MainActor final class UpdateInstallPresentation: ObservableObject {
    @MainActor struct Environment {
        var installed: () -> String
        /// The folder that contains the app.
        var folder: String
        var language: String?
        /// False while a dialog, sheet or menu of Wupsy would get in the way.
        var canOpenWindow: () -> Bool
        /// Brings the editor question or the backup forward.
        var revealDialog: () -> Void
        var openDownloadPage: () -> Void
        var quit: () -> Void
        var launchReview: () async -> UpdateLaunchReview.Notice?
        /// A withdrawal that ends sooner is not shown, to avoid a flash.
        var withdrawalDelay: Duration = .milliseconds(300)

        static func canOpenWindowNow() -> Bool {
            NSApp.modalWindow == nil
                && !NSApp.windows.contains { $0.attachedSheet != nil }
                && RunLoop.current.currentMode != .eventTracking
        }
        static func live(
            backup: LibraryBackupCoordinator, bundle: Bundle = .main,
            launchReview: @escaping () async -> UpdateLaunchReview.Notice?
        ) -> Self {
            Self(
                installed: {
                    (try? ReleaseVersion.installed(in: bundle))?.description ?? "—"
                },
                folder: bundle.bundleURL.deletingLastPathComponent().path,
                canOpenWindow: canOpenWindowNow,
                revealDialog: {
                    NSApp.activate(ignoringOtherApps: true)
                    if let window = NSApp.modalWindow
                        ?? NSApp.windows.first(where: { $0.isVisible && $0.attachedSheet != nil })
                    {
                        window.makeKeyAndOrderFront(nil)
                    } else {
                        backup.showProgress()
                    }
                },
                openDownloadPage: { NSWorkspace.shared.open(downloadPage) },
                quit: { NSApp.terminate(nil) }, launchReview: launchReview)
        }
    }
    static let downloadPage = URL(
        string: "https://github.com/Minischatten/Wupsy/releases/latest")!

    /// The menu item then shows the existing window instead of starting a search.
    @Published private(set) var showsOperation = false
    let coordinator: UpdateInstallCoordinator
    let window: UpdateWindow
    /// Lets the automatic check present a result that had to wait for this window.
    var onWindowClosed: (() -> Void)?
    private let reminder: UpdateReminder
    private let environment: Environment
    private var observation: AnyCancellable?
    private var refreshPending = false
    private var active = false
    /// An automatic search that has shown nothing yet.
    private var quiet = false
    /// The engine found a version that must not be offered automatically yet.
    private var suppressed = false
    /// The user asked for a search while such a version was being withdrawn.
    private var searchNext = false
    private var offered: ReleaseVersion?
    /// The result of the last operation or launch while its window is open.
    private var message: UpdateWindowContent?
    private var launchWarning = false
    private var waitingLaunchNotice: UpdateLaunchReview.Notice?
    private var unconfirmedClosed = false
    private var arrival = UpdateWindow.Arrival.key
    private var withdrawalTimer: Task<Void, Never>?
    private var withdrawalIsLong = false
    private var retry: Task<Void, Never>?

    init(
        coordinator: UpdateInstallCoordinator, reminder: UpdateReminder,
        environment: Environment, window: UpdateWindow? = nil
    ) {
        self.coordinator = coordinator
        self.reminder = reminder
        self.environment = environment
        self.window = window ?? UpdateWindow()
        self.window.onAction = { [weak self] in self?.perform($0) }
        // Published values change one by one; look at them once they belong together.
        observation = coordinator.objectWillChange.sink { [weak self] _ in
            MainActor.assumeIsolated { self?.setNeedsRefresh() }
        }
    }

    /// Everything of the running app. Nothing is searched and Sparkle is not started here.
    static func live(
        library: Library, editors: WSSEditorCoordinator, backup: LibraryBackupCoordinator,
        engine: (any UpdateEngine)? = nil, defaults: UserDefaults = .standard
    ) -> UpdateInstallPresentation {
        let engine = engine ?? SparkleUpdateEngine()
        let attempts = UpdateInstallAttemptStore(domain: ProductIdentity.bundleIdentifier)
        let coordinator = UpdateInstallCoordinator(
            engine: engine,
            environment: .live(library: library, editors: editors, backup: backup),
            attempts: attempts)
        return UpdateInstallPresentation(
            coordinator: coordinator, reminder: UpdateReminder(defaults: defaults),
            environment: .live(backup: backup) {
                guard let running = try? UpdateBuild.installed() else { return nil }
                return await UpdateLaunchReview.run(
                    store: attempts, running: running, appPath: Bundle.main.bundlePath,
                    now: Date(), installerIsActive: engine.installerIsActive,
                    isIntact: {
                        await UpdateLaunchReview.signatureIsIntact(Bundle.main.bundleURL)
                    })
            })
    }

    /// A result is shown or waiting, or an operation is running. Other windows that appear by
    /// themselves come later.
    var hasPriority: Bool {
        active || message != nil || waitingLaunchNotice != nil || window.isShown
            || coordinator.state != .idle
    }

    // MARK: Entries

    /// The menu item: starts a visible search or shows what is going on.
    func checkNow() {
        if suppressed, coordinator.state != .idle {
            searchNext = true
        } else if coordinator.state != .idle {
            quiet = false
            unconfirmedClosed = false
            if coordinator.state == .resolvingEditors || coordinator.state == .backingUp {
                environment.revealDialog()
            } else {
                arrival = .activate
                withdrawalIsLong = true
                refresh()
                window.raise(.activate)
            }
        } else if launchWarning, message != nil {
            window.raise(.activate)
        } else {
            begin(quiet: false)
        }
    }
    /// A release found by the automatic check. Leads to the same offer as a manual search.
    func offerAutomatically(_ version: ReleaseVersion) {
        guard coordinator.state == .idle, !window.isShown,
            reminder.allowsAutomaticOffer(of: version)
        else { return }
        begin(quiet: true)
    }
    private func begin(quiet: Bool) {
        self.quiet = quiet
        suppressed = false
        offered = nil
        message = nil
        launchWarning = false
        arrival = quiet ? .inFront : .activate
        active = true
        coordinator.start()
        // Refused without any reason to show, for example while quitting.
        if coordinator.state == .idle, coordinator.notice == nil { active = false }
        refresh()
        if !quiet { window.raise(.activate) }
    }
    /// Once after the launch; never activates Wupsy.
    func reviewLaunch() async {
        guard let notice = await environment.launchReview() else { return }
        if active || window.isShown {
            waitingLaunchNotice = notice
        } else {
            showLaunchNotice(notice)
        }
    }
    private func showLaunchNotice(_ notice: UpdateLaunchReview.Notice) {
        message = .init(
            notice, installed: environment.installed(), language: environment.language)
        if case .updated(_, true) = notice {
            launchWarning = false
            arrival = .behindKeyWindow
        } else {
            launchWarning = true
            arrival = .visible
        }
        refresh()
    }

    // MARK: Actions

    private func perform(_ action: UpdateWindowAction) {
        switch action {
        case .backUpAndInstall: coordinator.choose(.backUpAndInstall)
        case .install: coordinator.choose(.install)
        case .installAnyway: coordinator.confirmIncompleteBackup(true)
        case .cancel:
            switch coordinator.state {
            case .offered: coordinator.choose(.cancel)
            case .confirmingIncompleteBackup: coordinator.confirmIncompleteBackup(false)
            default: coordinator.cancel()
            }
        case .retry: coordinator.cancel()
        case .searchAgain: begin(quiet: false)
        case .downloadPage:
            environment.openDownloadPage()
            closeMessage()
        case .quitAnyway:
            // The window has just explained what this can lead to.
            coordinator.allowQuitDespiteUnconfirmedWithdrawal()
            environment.quit()
        case .close:
            if coordinator.state == .unconfirmed {
                unconfirmedClosed = true
                window.hide()
            } else {
                closeMessage()
            }
        }
    }
    private func closeMessage() {
        guard coordinator.state == .idle else { return }
        message = nil
        launchWarning = false
        refresh()
    }

    // MARK: Display

    private func setNeedsRefresh() {
        guard !refreshPending else { return }
        refreshPending = true
        // Also while a dialog is open.
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated {
                self?.refreshPending = false
                self?.refresh()
            }
        }
    }
    private func refresh() {
        let state = coordinator.state
        if let offer = coordinator.offer { offered = offer.version }
        if state == .idle, active, let notice = coordinator.notice {
            finish(notice)
            if searchNext {
                searchNext = false
                begin(quiet: false)
                return
            }
        }
        if state == .offered, quiet {
            if let offered, !reminder.allowsAutomaticOffer(of: offered) {
                suppressed = true
                coordinator.cancel()
                return
            }
            quiet = false
        }
        // The user has to know this, however the operation began.
        if state == .unconfirmed { quiet = false } else { unconfirmedClosed = false }
        let shows = state == .idle ? launchWarning && message != nil : !quiet && !suppressed
        if showsOperation != shows { showsOperation = shows }
        if state != .withdrawing {
            withdrawalTimer?.cancel()
            withdrawalTimer = nil
            withdrawalIsLong = false
        }
        window.progress.fraction = state == .downloading ? coordinator.progress : nil

        switch state {
        case .idle:
            if let message { present(message) } else { closeWindow() }
        case _ where quiet || suppressed: break
        case .resolvingEditors, .backingUp: window.hide()
        case .withdrawing where !withdrawalIsLong: waitForWithdrawal()
        case .unconfirmed where unconfirmedClosed: break
        default:
            guard
                let content = UpdateWindowContent(
                    coordinator, installed: environment.installed(),
                    language: environment.language)
            else { return }
            present(content)
            // Also answers a refused quit, possibly behind other windows.
            if state == .unconfirmed { window.raise(.visible) }
        }
    }
    private func finish(_ notice: UpdateInstallCoordinator.Notice) {
        active = false
        switch notice {
        case .cancelled, .editorsCancelled, .incompleteBackupDeclined, .quitRefused:
            if let offered, !suppressed { reminder.recordDeclined(offered) }
        default: break
        }
        if !quiet, !suppressed {
            message = .init(
                notice, reached: coordinator.reached, installed: environment.installed(),
                folder: environment.folder, language: environment.language)
        }
        quiet = false
        suppressed = false
    }
    private func present(_ content: UpdateWindowContent) {
        guard window.isShown || environment.canOpenWindow() else {
            retry?.cancel()
            retry = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { self?.refresh() }
            }
            return
        }
        window.show(content, arrival: arrival)
        arrival = .key
    }
    private func waitForWithdrawal() {
        guard withdrawalTimer == nil else { return }
        withdrawalTimer = Task { [weak self, delay = environment.withdrawalDelay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            withdrawalIsLong = true
            refresh()
        }
    }
    private func closeWindow() {
        let wasOpen = window.panel != nil
        window.close()
        if let notice = waitingLaunchNotice {
            waitingLaunchNotice = nil
            showLaunchNotice(notice)
        } else if wasOpen {
            onWindowClosed?()
        }
    }
}

/// Lets the existing automatic check lead to the offer instead of its own message.
extension UpdateInstallPresentation: UpdatePresenting {
    var canPresent: Bool {
        coordinator.state == .idle && !window.isShown && environment.canOpenWindow()
    }
    func present(
        _ result: UpdateCheckResult, manual: Bool, completion: @escaping (UpdateCheckAction) -> Void
    ) {
        if manual {
            checkNow()
        } else if case .available(_, let release, _) = result {
            offerAutomatically(release.version)
        }
        completion(.close)
    }
    /// Maintenance or quitting. A running operation is ended by its coordinator.
    func dismiss() { closeMessage() }
}
