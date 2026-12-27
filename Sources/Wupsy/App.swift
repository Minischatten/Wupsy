import AppKit
import SwiftUI

@MainActor final class WupsyDelegate: NSObject, NSApplicationDelegate {
    static weak var editorCoordinator: WSSEditorCoordinator?
    static weak var restoreCoordinator: LibraryRestoreCoordinator?
    static weak var updateCoordinator: UpdateCheckCoordinator?
    /// Nil in benchmark runs and development builds; see docs/ARCHITECTURE.md, "Update installation".
    static var installPresentation: UpdateInstallPresentation?
    /// Nil in benchmark runs; see docs/EDITOR-DRAFTS.md.
    static var draftPresentation: EditorDraftPresentation?
    static weak var launchPlaylist: WallpaperPlaylist?
    private var deciding = false
    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.launchPlaylist?.restorePlaybackOnLaunch()
        Self.launchPlaylist = nil
        Self.updateCoordinator?.start()
        let review = Self.installPresentation.map { presentation in
            Task { await presentation.reviewLaunch() }
        }
        Self.draftPresentation?.start(after: review)
    }
    func applicationWillTerminate(_ notification: Notification) {
        Self.updateCoordinator?.shutdown()
        EditorWorkArea.shared.release()
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Self.launchPlaylist = nil
        Self.updateCoordinator?.suspendForTermination()
        if MaintenanceCoordinator.shared.state == .restartRequired { return .terminateNow }
        // First of all and without waiting: at a logout macOS allows only a moment.
        Self.editorCoordinator?.backUpDraftsNow()
        guard !deciding else { return .terminateLater }
        guard let coordinator = Self.editorCoordinator else { return .terminateNow }
        deciding = true
        Task {
            let approved = await Self.resolveTermination(
                editors: coordinator, restore: Self.restoreCoordinator,
                updates: Self.updateCoordinator, install: Self.installPresentation?.coordinator)
            deciding = false
            sender.reply(toApplicationShouldTerminate: approved)
        }
        return .terminateLater
    }
    /// Everything of a regular quit between AppKit's question and the reply.
    static func resolveTermination(
        editors: WSSEditorCoordinator, restore: LibraryRestoreCoordinator?,
        updates: UpdateCheckCoordinator?, install: UpdateInstallCoordinator? = nil,
        maintenance: MaintenanceCoordinator? = nil
    ) async -> Bool {
        // An update that was not approved must be withdrawn before anything else.
        if let install, !(await install.prepareToQuit()) {
            updates?.cancelTermination()
            return false
        }
        await restore?.prepareToQuit()
        if (maintenance ?? .shared).state == .restartRequired { return true }
        let editorsApproved = await editors.approveTermination(install?.editorApproval)
        let approved =
            install?.completeQuit(editorsApproved: editorsApproved) ?? editorsApproved
        if approved {
            await editors.finishTermination()
        } else {
            // Also if the installer was lost after every editor had been decided.
            editors.resumeDrafts()
            updates?.cancelTermination()
        }
        return approved
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

struct WupsyApp: App {
    @NSApplicationDelegateAdaptor(WupsyDelegate.self) private var delegate
    @ObservedObject private var appearance = WupsyAppearance.shared
    @ObservedObject private var maintenance = MaintenanceCoordinator.shared
    @StateObject private var backup: LibraryBackupCoordinator
    @StateObject private var restore = LibraryRestoreUI()
    @StateObject private var widgets: DesktopWidgets
    @StateObject private var library: Library
    @StateObject private var playlist: WallpaperPlaylist
    @StateObject private var editors: WSSEditorCoordinator
    @StateObject private var updates: UpdateCheckCoordinator
    init() {
        let benchmark = CommandLine.arguments.contains("--benchmark")
        let library: Library
        let playlistURL: URL
        if benchmark {
            let suite = UserDefaults(suiteName: ProductIdentity.benchmarkDomain)!
            library = Library(
                storage: ProductPaths.current.benchmarkLibrary, defaults: suite,
                restoreOnLaunch: false)
            playlistURL = ProductPaths.current.benchmarkPlaylists
        } else {
            library = Library(restoreOnLaunch: false)
            playlistURL = ProductPaths.current.playlists
        }
        _widgets = StateObject(
            wrappedValue: DesktopWidgets(
                defaults: benchmark
                    ? UserDefaults(suiteName: ProductIdentity.benchmarkDomain)! : .standard))
        _library = StateObject(wrappedValue: library)
        // Drafts are kept for real sessions only, see docs/EDITOR-DRAFTS.md.
        let drafts =
            benchmark ? nil : EditorDraftStore(supportRoot: ProductPaths.current.supportRoot)
        let recovery = drafts.map {
            EditorDraftRecovery(
                store: $0, library: ManagedWallpaperStore(storage: ProductPaths.current.library))
        }
        let editors = WSSEditorCoordinator(
            lookup: { try library.wallpaperForEditor(id: $0) },
            libraryTitle: { id in library.items.first { $0.id == id }?.title },
            save: { try await library.saveWSSManifest($0) },
            saveAs: { try await library.saveWSSAs($0) },
            publishDraft: { try await library.publishWSSDraft($0) },
            cleanUpResources: { await library.cleanUpWSSResources($0, basis: $1) },
            onTermination: { library.prepareToQuit() },
            finishRuntime: { await library.finishVideoPreparations() },
            makeDraftWriter: drafts.map { store in
                { EditorDraftWriter(store: store, bundle: .main) }
            }, recovery: recovery)
        _editors = StateObject(wrappedValue: editors)
        let backup = LibraryBackupCoordinator()
        _backup = StateObject(wrappedValue: backup)
        // Benchmark runs and development builds never start a network check, even with retained
        // or restored settings.
        let updatesAllowed = !benchmark && ProductVariant.running.allowsLoginItemAndUpdates
        let install =
            !updatesAllowed
            ? nil
            : UpdateInstallPresentation.live(library: library, editors: editors, backup: backup)
        let updates = UpdateCheckCoordinator.live(
            defaults: benchmark
                ? UserDefaults(suiteName: ProductIdentity.benchmarkDomain)! : .standard,
            presenter: install)
        install?.onWindowClosed = { [weak updates] in updates?.flushPresentation() }
        _updates = StateObject(wrappedValue: updates)
        WupsyDelegate.updateCoordinator = updatesAllowed ? updates : nil
        WupsyDelegate.installPresentation = install
        WupsyDelegate.draftPresentation = recovery.map {
            EditorDraftPresentation(
                offers: EditorDraftOffers(recovery: $0, editors: editors, defaults: .standard),
                editors: editors,
                environment: .live(updateHasPriority: { [weak install] in
                    install?.hasPriority == true
                }))
        }
        // Construct eagerly so launch does not depend on a window reading the StateObject.
        let playlist = WallpaperPlaylist(
            library: library, storage: playlistURL,
            defaults: benchmark
                ? UserDefaults(suiteName: ProductIdentity.benchmarkDomain)! : .standard,
            restoreOnLaunch: !benchmark || !CommandLine.arguments.contains("--report"))
        _playlist = StateObject(wrappedValue: playlist)
        WupsyDelegate.launchPlaylist = playlist
    }
    private var editorHasFocus: Bool {
        editors.editorHasFocus || editors.activeDocument != nil
    }

    var body: some Scene {
        Window("Wupsy", id: "library") {
            WupsyAppearanceScope(appearance) {
                LibraryView().environmentObject(editors).environmentObject(library)
                    .environmentObject(
                        widgets
                    ).environmentObject(
                        playlist
                    )
                    .frame(minWidth: 1040, minHeight: 740).preferredColorScheme(.dark).tint(
                        WupsyTheme.accent
                    )
                    .modifier(RestoreLibraryWindowGate(coordinator: restore.coordinator))
                    .task { await Benchmark.runIfRequested(library) }
            }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1200, height: 830)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(AboutText.title.text()) { AboutPresentation.shared.show() }
            }
            CommandGroup(replacing: .help) {
                Button(ManualText.windowTitle.appText) { ManualWindow.shared.show() }
                    .keyboardShortcut(
                        ManualShortcut.key, modifiers: ManualShortcut.modifiers,
                        localization: ManualShortcut.localization)
            }
            CommandGroup(replacing: .newItem) {
                Button(ProductText.newWallpaper.text) { Task { await editors.newWallpaper() } }
                    .keyboardShortcut("n").disabled(!editors.canCreateWallpaper)
                Button(ProductText.importWallpaper.text) {
                    guard !editorHasFocus else { return }
                    library.importFiles()
                }.disabled(editorHasFocus || !maintenance.allowsNewOperations).keyboardShortcut("o")
            }
            CommandGroup(replacing: .saveItem) {
                CloseWindowCommand()
                Divider()
                Button(ProductText.save.text) { editors.activeCommands?.perform(.save) }
                    .keyboardShortcut("s")
                    .disabled(editors.activeCommands?.canPerform(.save) != true)
                Button(EditorText.saveAs.text) { editors.activeCommands?.perform(.saveAs) }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                    .disabled(editors.activeCommands?.canPerform(.saveAs) != true)
                Button(EditorText.revert.text) { editors.activeCommands?.perform(.revert) }
                    .disabled(editors.activeCommands?.canPerform(.revert) != true)
            }
            CommandGroup(after: .toolbar) {
                Button(EditorText.zoomIn.text) { editors.activeCommands?.perform(.zoom(.zoomIn)) }
                    .keyboardShortcut("+")
                    .disabled(editors.activeCommands?.canPerform(.zoom(.zoomIn)) != true)
                Button(EditorText.zoomOut.text) { editors.activeCommands?.perform(.zoom(.zoomOut)) }
                    .keyboardShortcut("-")
                    .disabled(editors.activeCommands?.canPerform(.zoom(.zoomOut)) != true)
                Button(EditorText.fit.text) { editors.activeCommands?.perform(.zoom(.fit)) }
                    .keyboardShortcut("0")
                    .disabled(editors.activeCommands?.canPerform(.zoom(.fit)) != true)
                Button(EditorText.actualSize.text) {
                    editors.activeCommands?.perform(.zoom(.actualSize))
                }
                .keyboardShortcut("1")
                .disabled(editors.activeCommands?.canPerform(.zoom(.actualSize)) != true)
            }
            CommandMenu(ProductText.wallpaperMenu.text) {
                Button(ProductText.applySelected.text) {
                    if !editorHasFocus,
                        let item = library.items.first(where: { $0.id == library.selected })
                    {
                        library.apply(item)
                    }
                }.keyboardShortcut(.return, modifiers: .command).disabled(
                    editorHasFocus || library.selected == nil || !maintenance.allowsNewOperations)
                Button(library.manuallyPaused ? ProductText.resume.text : ProductText.pause.text) {
                    if !editorHasFocus { library.manuallyPaused.toggle() }
                }.keyboardShortcut("p", modifiers: [.command, .shift]).disabled(
                    editorHasFocus || library.active == nil || !maintenance.allowsNewOperations)
                Button(ProductText.stop.text) { if !editorHasFocus { library.stop() } }.disabled(
                    editorHasFocus || !maintenance.allowsNewOperations)
            }
        }
        Settings {
            WupsyAppearanceScope(appearance) {
                WupsySettings(
                    appearance: appearance, library: library, widgets: widgets,
                    playlist: playlist, editors: editors, backup: backup, restore: restore,
                    updates: updates, maintenance: maintenance)
            }
        }
        MenuBarExtra {
            WupsyMenu().environmentObject(library).environmentObject(widgets)
                .environmentObject(editors)
        } label: {
            Image(nsImage: MenuBarIcon.image).renderingMode(.template)
                .accessibilityLabel("Wupsy")
        }

    }
}

/// During an update there is no Dock icon to find a covered window with.
struct UpdateMenuItem: View {
    @ObservedObject var presentation: UpdateInstallPresentation
    @ObservedObject private var maintenance = MaintenanceCoordinator.shared

    static func title(showsOperation: Bool, language: String? = nil) -> String {
        showsOperation
            ? UpdateInstallText.show.text(language: language)
            : UpdateText.checkNow.text(language: language)
    }
    var body: some View {
        Button(Self.title(showsOperation: presentation.showsOperation)) { presentation.checkNow() }
            .disabled(!presentation.showsOperation && maintenance.state != .normal)
    }
}

struct WupsyMenu: View {
    @ObservedObject private var maintenance = MaintenanceCoordinator.shared
    @EnvironmentObject private var widgets: DesktopWidgets
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var editors: WSSEditorCoordinator
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    static func playbackAction(manuallyPaused: Bool) -> ProductText {
        manuallyPaused ? .resumeWallpapers : .pauseWallpapers
    }

    var body: some View {
        Text(library.status)
        Button(Localization.string(.libraryOpen)) {
            guard maintenance.allowsNewOperations else { return }
            openWindow(id: "library")
            NSApp.activate(ignoringOtherApps: true)
        }.disabled(!maintenance.allowsNewOperations)
        Button(Self.playbackAction(manuallyPaused: library.manuallyPaused).text) {
            library.manuallyPaused.toggle()
        }.disabled(library.active == nil || !maintenance.allowsNewOperations)
        Button(widgets.editing ? ProductText.widgetsFinish.text : ProductText.widgetsEdit.text) {
            widgets.setEditing(!widgets.editing)
        }.disabled(!maintenance.allowsNewOperations)
        let openEditors = editors.openEditors
        // A menu section draws its own separators.
        if openEditors.isEmpty {
            Divider()
        } else {
            Section(ProductText.openEditors.text) {
                ForEach(openEditors) { editor in
                    Button(editor.name) {
                        NSApp.activate(ignoringOtherApps: true)
                        editors.showEditor(editor.id)
                    }
                }
            }
        }
        if let drafts = WupsyDelegate.draftPresentation {
            EditorDraftMenuItem(offers: drafts.offers) { drafts.show() }
        }
        Button(ProductText.openSettings.text) {
            // Opening the scene alone can leave this accessory app behind the active app.
            openSettings()
            NSApp.activate(ignoringOtherApps: true)
        }
        Button(ProductText.manualMenu.text) {
            ManualWindow.shared.show()
        }
        if let presentation = WupsyDelegate.installPresentation {
            UpdateMenuItem(presentation: presentation)
        }
        Divider()
        Button(AboutText.title.text()) { AboutPresentation.shared.show() }
        Button(ProductText.quit.text) {
            NSApp.terminate(nil)
        }.keyboardShortcut("q")
        if maintenance.state == .restartRequired {
            Text(Localization.string(.libraryRestartHint))
        }
    }
}
