import AppKit
import Combine
import SwiftUI

/// Leads the user from the drafts of earlier runs to an editor: the overview, the question
/// before a wallpaper with a draft opens, and the messages about both.
@MainActor final class EditorDraftPresentation: ObservableObject {
    enum OpenChoice { case restore, original, cancel }
    @MainActor struct Environment {
        var language: String?
        /// False while a dialog, sheet or menu of Wupsy would get in the way.
        var canOpenWindow: () -> Bool
        /// The result of an update installation comes first.
        var updateHasPriority: () -> Bool
        /// Asked on the window the user works in.
        var chooseOpening: (NSAlert) async -> OpenChoice
        var confirmDiscard: (NSAlert, NSWindow?) async -> Bool
        var notify: (NSAlert) async -> Void
        var reveal: (URL) -> Void
        /// Between two looks whether the overview may appear by itself.
        var pause: Duration = .seconds(1)
    }
    let offers: EditorDraftOffers
    let window: EditorDraftWindow
    /// Why the last attempt for a draft failed; shown in its row, not in another window.
    @Published private(set) var failures: [UUID: EditorDraftText] = [:]
    private let editors: WSSEditorCoordinator
    private let environment: Environment
    private var launch: Task<Void, Never>?
    private var asking: Set<UUID> = []
    private var observation: AnyCancellable?
    var language: String? { environment.language }

    init(
        offers: EditorDraftOffers, editors: WSSEditorCoordinator, environment: Environment,
        window: EditorDraftWindow? = nil
    ) {
        self.offers = offers
        self.editors = editors
        self.environment = environment
        self.window = window ?? EditorDraftWindow()
        self.window.onLater = { [weak self] in self?.perform(.later) }
        self.window.onBecomeKey = { [weak self] in
            Task { await self?.offers.refresh() }
        }
        observation = offers.objectWillChange.merge(with: objectWillChange).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.window.contentDidChange() }
        }
    }

    var content: EditorDraftListContent {
        .init(
            entries: offers.entries, busy: offers.busy, failures: failures,
            isIncomplete: offers.error != nil)
    }

    // MARK: Start

    /// Once after the launch. Finds the drafts at once; the overview waits for the result of
    /// an update installation and never activates Wupsy.
    @discardableResult
    func start(after review: Task<Void, Never>? = nil) -> Task<Void, Never> {
        let launch = Task { await offers.start() }
        self.launch = launch
        return Task { [weak self] in
            await launch.value
            await review?.value
            while let self, offers.needsAttention, !window.isShown {
                if !environment.updateHasPriority(), environment.canOpenWindow() {
                    window.show(self, arrival: .visible)
                    offers.wasShown()
                    return
                }
                try? await Task.sleep(for: environment.pause)
            }
        }
    }

    // MARK: Entries

    /// The menu item. Always possible, also without drafts.
    func show() {
        failures = [:]
        window.show(self, arrival: .activate)
        offers.wasShown()
        Task {
            await offers.refresh()
            if window.isShown { offers.wasShown() }
        }
    }
    /// Every regular way to open a wallpaper in the editor leads through here.
    func open(_ wallpaper: Wallpaper) async throws {
        // Interrupted removals are finished before the first editor opens.
        await launch?.value
        guard let entry = await offers.entry(forOpening: wallpaper.id) else {
            return try await editors.open(wallpaperID: wallpaper.id)
        }
        // A second request while the question is open changes nothing.
        guard asking.insert(wallpaper.id).inserted else { return }
        defer { asking.remove(wallpaper.id) }
        switch await environment.chooseOpening(
            Self.openingQuestion(entry, title: wallpaper.title, language: language))
        {
        case .cancel: return
        case .original: try await editors.open(wallpaperID: wallpaper.id)
        case .restore:
            await restore(entry.id)
            // The row explains what went wrong and keeps the other choices.
            if failures[entry.id] != nil { window.show(self, arrival: .activate) }
        }
    }

    // MARK: Actions

    func perform(_ action: EditorDraftAction) {
        switch action {
        case .later:
            offers.later()
            window.close()
            failures = [:]
        case .reveal(let id):
            if let entry = offers.entries.first(where: { $0.id == id }) {
                environment.reveal(entry.folder)
            }
        case .restore(let id): Task { await restore(id) }
        case .discard(let id): Task { await discard(id) }
        }
    }
    func restore(_ id: UUID) async {
        guard !offers.busy.contains(id) else { return }
        let expected = offers.entries.first { $0.id == id }?.state
        failures[id] = nil
        do {
            let result = try await offers.restore(id)
            closeIfDone()
            switch result {
            case .independent(.failed):
                await environment.notify(notice(.originalFailedTitle, .originalFailedDetail))
            case .independent where expected == .ready(.unchanged):
                await environment.notify(notice(.nowChangedTitle, .nowChangedDetail))
            default: break
            }
        } catch { failures[id] = EditorDraftText.failure(error) }
    }
    func discard(_ id: UUID) async {
        guard !offers.busy.contains(id), asking.insert(id).inserted,
            let entry = offers.entries.first(where: { $0.id == id })
        else { return }
        defer { asking.remove(id) }
        guard
            await environment.confirmDiscard(
                Self.discardQuestion(entry, language: language), window.panel)
        else { return }
        failures[id] = nil
        do {
            try await offers.discard(id)
            closeIfDone()
        } catch { failures[id] = EditorDraftText.failure(error) }
    }
    private func closeIfDone() {
        if offers.entries.isEmpty, offers.error == nil { window.close() }
    }

    // MARK: Messages

    private func notice(_ title: EditorDraftText, _ detail: EditorDraftText) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = title.text(language: language)
        alert.informativeText = detail.text(language: language)
        alert.addButton(withTitle: ProductText.ok.localized(language: language))
        return alert
    }
    /// Restore, original, cancel in the order of the buttons. Escape cancels.
    static func openingQuestion(
        _ entry: EditorDraftEntry, title: String, language: String? = nil
    ) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = EditorDraftText.openTitle.format(title, language: language)
        alert.informativeText = EditorDraftText.openDetail.format(
            EditorDraftText.date(entry.savedAt ?? .distantPast, language: language),
            entry.explanation.text(language: language), language: language)
        alert.addButton(withTitle: EditorDraftText.openRestore.text(language: language))
        alert.addButton(withTitle: EditorDraftText.openOriginal.text(language: language))
        alert.addButton(withTitle: ProductText.cancel.localized(language: language))
            .keyEquivalent = "\u{1b}"
        return alert
    }
    /// Cancel first, for Return and Escape.
    static func discardQuestion(_ entry: EditorDraftEntry, language: String? = nil) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = EditorDraftText.discardTitle.format(
            entry.name(language: language), language: language)
        let detail: EditorDraftText
        switch entry.state {
        case .ready(.none), .ready(.missing): detail = .discardNeverSaved
        case .ready: detail = .discardDetail
        default: detail = .discardUnusable
        }
        alert.informativeText = detail.text(language: language)
        let cancel = alert.addButton(withTitle: ProductText.cancel.localized(language: language))
        alert.addButton(withTitle: EditorDraftText.discardConfirm.text(language: language))
            .hasDestructiveAction = true
        let keys = WSSDismissKeys(frame: .zero)
        keys.button = cancel
        alert.accessoryView = keys
        return alert
    }
}

extension EditorDraftPresentation.Environment {
    static func live(updateHasPriority: @escaping () -> Bool) -> Self {
        /// On a window if there is one, otherwise alone. Never blocks the main queue.
        func run(_ alert: NSAlert, on window: NSWindow?) async -> NSApplication.ModalResponse {
            if let window, window.isVisible, window.attachedSheet == nil {
                return await withCheckedContinuation { continuation in
                    alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
                }
            }
            return await withCheckedContinuation { continuation in
                RunLoop.main.perform(inModes: [.common]) {
                    MainActor.assumeIsolated { continuation.resume(returning: alert.runModal()) }
                }
            }
        }
        return Self(
            canOpenWindow: UpdateInstallPresentation.Environment.canOpenWindowNow,
            updateHasPriority: updateHasPriority,
            chooseOpening: { alert in
                switch await run(alert, on: NSApp.keyWindow) {
                case .alertFirstButtonReturn: return .restore
                case .alertSecondButtonReturn: return .original
                default: return .cancel
                }
            },
            confirmDiscard: { alert, window in
                await run(alert, on: window) == .alertSecondButtonReturn
            },
            notify: { alert in _ = await run(alert, on: NSApp.keyWindow) },
            reveal: { NSWorkspace.shared.activateFileViewerSelecting([$0]) })
    }
}

/// Always in the menu, because Wupsy has no Dock icon to find a covered window with.
struct EditorDraftMenuItem: View {
    @ObservedObject var offers: EditorDraftOffers
    let show: () -> Void

    static func title(count: Int, language: String? = nil) -> String {
        count == 0
            ? EditorDraftText.menu.text(language: language)
            : EditorDraftText.menuCount.format(Int64(count), language: language)
    }
    var body: some View { Button(Self.title(count: offers.waiting), action: show) }
}
