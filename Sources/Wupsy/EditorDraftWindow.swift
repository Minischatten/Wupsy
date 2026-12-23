import AppKit
import SwiftUI

/// What the overview shows. A plain value, so that every state can be laid out in tests.
struct EditorDraftListContent: Equatable {
    var entries: [EditorDraftEntry] = []
    var busy: Set<UUID> = []
    var failures: [UUID: EditorDraftText] = [:]
    /// The list may be incomplete.
    var isIncomplete = false
}

enum EditorDraftAction: Equatable {
    case restore(UUID)
    case discard(UUID)
    case reveal(UUID)
    case later
}

extension EditorDraftEntry {
    func name(language: String? = nil) -> String {
        if let title, !title.isEmpty { return title }
        switch state {
        case .ready: return ProductIdentity.name
        case .damaged: return EditorDraftText.titleDamaged.text(language: language)
        case .newerFormat: return EditorDraftText.titleNewer.text(language: language)
        case .inUse: return EditorDraftText.titleInUse.text(language: language)
        case .unreadable: return EditorDraftText.titleUnreadable.text(language: language)
        }
    }
    var explanation: EditorDraftText {
        switch state {
        case .ready(.none): return .originalNone
        case .ready(.unchanged): return .originalUnchanged
        case .ready(.changed): return .originalChanged
        case .ready(.missing): return .originalMissing
        case .damaged: return .damaged
        case .newerFormat: return .newer
        case .inUse: return .inUse
        case .unreadable: return .unreadable
        }
    }
    /// A draft that is in use or cannot be read at the moment needs no decision now.
    var needsDecision: Bool {
        switch state {
        case .ready, .damaged, .newerFormat: return true
        case .inUse, .unreadable: return false
        }
    }
    var canDiscard: Bool { needsDecision }
}

/// One draft with its own buttons. The row takes the keyboard: arrows move, Return
/// restores, Delete asks whether to discard.
private struct EditorDraftRow: View {
    let entry: EditorDraftEntry
    let isBusy: Bool
    let failure: EditorDraftText?
    let isFocused: Bool
    var language: String?
    let action: (EditorDraftAction) -> Void
    @Environment(\.wupsyMetrics) private var metrics

    private func text(_ key: EditorDraftText) -> String { key.text(language: language) }
    private var details: String {
        let size = EditorDraftText.amount(entry.bytes, language: language)
        guard let date = entry.savedAt else {
            return EditorDraftText.size.format(size, language: language)
        }
        return EditorDraftText.lastState.format(
            EditorDraftText.date(date, language: language), size, language: language)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing(6)) {
            Text(verbatim: entry.name(language: language)).wupsyFont(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: details).wupsyFont(.callout).foregroundStyle(.wupsyQuiet)
            note(
                text(entry.explanation), entry.canRestore ? "info.circle" : "exclamationmark.circle"
            )
            if entry.wasInterrupted {
                note(text(.interrupted), "arrow.counterclockwise.circle")
            }
            if let failure {
                note(text(failure), "exclamationmark.triangle.fill", warning: true)
            }
            if isBusy {
                HStack(spacing: metrics.spacing(8)) {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
                    Text(verbatim: text(.working))
                }
            }
            buttons.wupsyPadding(.top, 2)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wupsyPadding(.all, 12)
        .background(
            Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8).strokeBorder(
                isFocused
                    ? Color(nsColor: .controlAccentColor)
                    : Color(nsColor: .separatorColor), lineWidth: isFocused ? 3 : 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(entry.name(language: language))
    }
    private func note(_ text: String, _ symbol: String, warning: Bool = false) -> some View {
        Label {
            Text(verbatim: text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(warning ? Color.orange : .secondary)
                .accessibilityHidden(true)
        }
    }
    private var buttons: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                finder
                Spacer(minLength: metrics.spacing(12))
                discard
                restore
            }
            VStack(alignment: .trailing) {
                restore
                discard
                finder
            }.frame(maxWidth: .infinity, alignment: .trailing)
        }.disabled(isBusy)
    }
    private func label(_ key: EditorDraftText) -> String {
        key.format(entry.name(language: language), language: language)
    }
    private var finder: some View {
        Button(ProductText.showFinder.localized(language: language)) { action(.reveal(entry.id)) }
            .fixedSize().accessibilityLabel(label(.finderAX))
    }
    @ViewBuilder private var discard: some View {
        if entry.canDiscard {
            Button(text(.discard)) { action(.discard(entry.id)) }
                .fixedSize().accessibilityLabel(label(.discardAX))
        }
    }
    @ViewBuilder private var restore: some View {
        if entry.canRestore {
            Button(text(.restore)) { action(.restore(entry.id)) }
                .fixedSize().accessibilityLabel(label(.restoreAX))
        }
    }
}

struct EditorDraftListView: View {
    static let width: CGFloat = 600
    let content: EditorDraftListContent
    var language: String?
    let action: (EditorDraftAction) -> Void
    @Environment(\.wupsyMetrics) private var metrics
    @FocusState private var focused: UUID?

    private func text(_ key: EditorDraftText) -> String { key.text(language: language) }

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing(14)) {
            VStack(alignment: .leading, spacing: metrics.spacing(8)) {
                Text(verbatim: text(content.entries.isEmpty ? .emptyTitle : .title))
                    .wupsyFont(.title3).fontWeight(.semibold)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: text(content.entries.isEmpty ? .emptyDetail : .intro))
                if content.isIncomplete {
                    Label {
                        Text(verbatim: text(.listFailed))
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange).accessibilityHidden(true)
                    }
                }
            }.fixedSize(horizontal: false, vertical: true)
            if !content.entries.isEmpty {
                // As high as its content, until the screen or the limit of the window ends it.
                // Not two variants in a `ViewThatFits`: they would share one focus.
                ScrollViewReader { reader in
                    ScrollView { list }.scrollBounceBehavior(.basedOnSize)
                        .onChange(of: focused) { _, id in
                            if let id { reader.scrollTo(id) }
                        }
                }
            }
            footer
        }
        .wupsyPadding(.all, 20).wupsyControlFrame(width: Self.width)
        .onAppear { focusFirst() }
        .onChange(of: content.entries.map(\.id)) { _, ids in
            if focused.map(ids.contains) != true { focusFirst() }
        }
    }
    private func focusFirst() {
        focused = (content.entries.first { $0.canRestore } ?? content.entries.first)?.id
    }
    private var list: some View {
        VStack(spacing: metrics.spacing(10)) {
            ForEach(content.entries) { entry in
                EditorDraftRow(
                    entry: entry, isBusy: content.busy.contains(entry.id),
                    failure: content.failures[entry.id], isFocused: focused == entry.id,
                    language: language, action: action
                )
                // The row draws its own border, which follows the shape of the row.
                .focusable().focused($focused, equals: entry.id).focusEffectDisabled()
                .onKeyPress(phases: .down) { press(entry, $0) }
                .id(entry.id)
            }
        }
    }
    /// Only for the row itself, never while one of its buttons has the keyboard.
    private func press(_ entry: EditorDraftEntry, _ key: KeyPress) -> KeyPress.Result {
        guard focused == entry.id,
            key.modifiers.isDisjoint(with: [.command, .control, .option, .shift])
        else { return .ignored }
        let isBusy = content.busy.contains(entry.id)
        switch key.key {
        case .upArrow: return move(entry, -1)
        case .downArrow: return move(entry, 1)
        case .return:
            guard entry.canRestore, !isBusy else { return .ignored }
            action(.restore(entry.id))
        // The key itself sends U+007F, not the character of `.delete`.
        case .delete, .deleteForward, "\u{7f}":
            guard entry.canDiscard, !isBusy else { return .ignored }
            action(.discard(entry.id))
        default: return .ignored
        }
        return .handled
    }
    private func move(_ entry: EditorDraftEntry, _ offset: Int) -> KeyPress.Result {
        guard let index = content.entries.firstIndex(where: { $0.id == entry.id }) else {
            return .ignored
        }
        if content.entries.indices.contains(index + offset) {
            focused = content.entries[index + offset].id
        }
        return .handled
    }
    private var footer: some View {
        HStack(alignment: .center, spacing: metrics.spacing(12)) {
            if !content.entries.isEmpty {
                Text(verbatim: text(.laterHint)).wupsyFont(.callout).foregroundStyle(.wupsyQuiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button(text(content.entries.isEmpty ? .close : .later)) { action(.later) }
                .keyboardShortcut(.cancelAction).fixedSize()
        }
    }
}

/// Keeps one view alive while drafts come and go, so that the focus stays where it is.
private struct EditorDraftListScope: View {
    @ObservedObject var presentation: EditorDraftPresentation
    @ObservedObject var offers: EditorDraftOffers
    var body: some View {
        EditorDraftListView(
            content: presentation.content, language: presentation.language
        ) { presentation.perform($0) }
    }
}

/// The overview of the drafts. Follows the rules of the update windows: it never changes the
/// activation policy, and by itself it appears without activating Wupsy.
@MainActor final class EditorDraftWindow: NSObject, NSWindowDelegate {
    /// Higher lists scroll.
    static let height: CGFloat = 640
    private(set) var panel: UpdateWindow.Panel?
    private(set) var lastArrival: UpdateWindow.Arrival?
    var isShown: Bool { panel != nil }
    var onLater: (() -> Void)?
    var onBecomeKey: (() -> Void)?
    private let appearance: WupsyAppearance
    private let onScreen: Bool
    private var fit: (() -> Void)?

    /// Tests lay the panel out without putting it on the screen.
    init(appearance: WupsyAppearance? = nil, onScreen: Bool = true) {
        self.appearance = appearance ?? .shared
        self.onScreen = onScreen
    }
    func show(_ presentation: EditorDraftPresentation, arrival: UpdateWindow.Arrival) {
        if panel == nil {
            let panel = UpdateWindow.Panel(
                contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered,
                defer: false)
            panel.title = EditorDraftText.title.text(language: presentation.language)
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.delegate = self
            panel.onEscape = { [weak self] in self?.onLater?() }
            self.panel = panel
            let view = WupsyPanelHostingView(
                appearance: appearance,
                root: EditorDraftListScope(
                    presentation: presentation, offers: presentation.offers),
                maximumHeight: Self.height)
            panel.contentView = view
            fit = { [weak view] in view?.fitWindow() }
            panel.center()
        }
        lastArrival = arrival
        panel?.arrive(arrival, onScreen: onScreen)
    }
    /// After the content changed: SwiftUI has to apply it first.
    func contentDidChange() {
        Task { [weak self] in
            await Task.yield()
            self?.fit?()
        }
    }
    func close() {
        fit = nil
        panel?.delegate = nil
        panel?.close()
        panel = nil
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        onLater?()
        return false
    }
    func windowDidBecomeKey(_ notification: Notification) { onBecomeKey?() }
}
