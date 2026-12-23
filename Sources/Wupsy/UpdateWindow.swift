import AppKit
import SwiftUI

enum UpdateWindowAction: String, CaseIterable {
    case backUpAndInstall, install, cancel, installAnyway, close, searchAgain, retry, quitAnyway
    case downloadPage

    func title(language: String? = nil) -> String {
        switch self {
        case .backUpAndInstall: return UpdateInstallText.backUpAndInstall.text(language: language)
        case .install: return UpdateInstallText.install.text(language: language)
        case .installAnyway: return UpdateInstallText.installAnyway.text(language: language)
        case .searchAgain: return UpdateInstallText.searchAgain.text(language: language)
        case .retry: return UpdateInstallText.retry.text(language: language)
        case .quitAnyway: return UpdateInstallText.quitAnyway.text(language: language)
        case .cancel: return ProductText.cancel.localized(language: language)
        case .close: return UpdateText.close.text(language: language)
        case .downloadPage: return UpdateText.download.text(language: language)
        }
    }
}

struct UpdateWindowContent: Equatable {
    enum Form { case message, progress, offer }
    var form = Form.message
    var title: String
    var detail = ""
    /// For the offer and good news, as in the message of the update check.
    var iconSize: CGFloat?
    /// Leading button; also Escape and the close button. Nil while nothing can be stopped.
    var dismiss: UpdateWindowAction?
    /// Other buttons in reading order; the last one is the most suitable.
    var actions: [UpdateWindowAction] = []
    /// Return key. Nil: the last action, otherwise the leading button.
    var standard: UpdateWindowAction?
    var notesTitle = ""
    var notes: String?
    var notesHint: String?

    /// Progress ignores Return, so that a late key press cannot cancel anything.
    var defaultAction: UpdateWindowAction? {
        form == .progress ? nil : standard ?? actions.last ?? dismiss
    }
}

/// The only value that changes while the content stays the same. Nil: not known.
@MainActor final class UpdateWindowProgress: ObservableObject { @Published var fraction: Double? }

struct UpdateWindowView: View {
    /// Wide enough for the three German buttons of the offer in one row.
    static let width: CGFloat = 560
    let content: UpdateWindowContent
    @ObservedObject var progress: UpdateWindowProgress
    let availableHeight: CGFloat
    var language: String?
    let action: (UpdateWindowAction) -> Void
    @Environment(\.wupsyMetrics) private var metrics

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing(14)) {
            header
            if content.form == .progress { progressBar }
            if !content.detail.isEmpty {
                Text(verbatim: content.detail)
                    .foregroundStyle(content.form == .progress ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            if content.form == .offer { offer }
            if content.dismiss != nil { buttons.wupsyPadding(.top, 4) }
        }
        .wupsyPadding(.all, 22).wupsyControlFrame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var header: some View {
        if let size = content.iconSize {
            VStack(spacing: 10) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable().scaledToFit().frame(width: size, height: size)
                    .accessibilityHidden(true)
                title.multilineTextAlignment(.center)
            }.frame(maxWidth: .infinity)
        } else {
            title
        }
    }
    private var title: some View {
        Text(verbatim: content.title).wupsyFont(.headline)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
    @ViewBuilder private var progressBar: some View {
        if let value = progress.fraction {
            HStack(spacing: metrics.spacing(10)) {
                ProgressView(value: value).progressViewStyle(.linear)
                    .accessibilityLabel(content.title)
                Text(
                    value,
                    format: .percent.precision(.fractionLength(0))
                        .locale(language.map(Locale.init(identifier:)) ?? .current)
                )
                .monospacedDigit().foregroundStyle(.secondary)
                .frame(minWidth: metrics.points(40), alignment: .trailing)
                .accessibilityHidden(true)
            }
        } else {
            ProgressView().progressViewStyle(.linear).accessibilityLabel(content.title)
        }
    }
    private var offer: some View {
        VStack(alignment: .leading, spacing: metrics.spacing(12)) {
            if let notes = content.notes {
                VStack(alignment: .leading, spacing: metrics.spacing(6)) {
                    Text(verbatim: content.notesTitle).fontWeight(.semibold)
                    if let hint = content.notesHint {
                        Text(verbatim: hint).wupsyFont(.callout).foregroundStyle(.secondary)
                    }
                    ReleaseNotesText(
                        text: notes, label: content.notesTitle, fontSize: metrics.points(12),
                        inset: metrics.spacing(8)
                    )
                    .frame(height: notesHeight(notes))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color(nsColor: .separatorColor)))
                }
            } else if let hint = content.notesHint {
                Text(verbatim: hint).foregroundStyle(.secondary)
            }
            Text(verbatim: UpdateInstallText.restartHint.text(language: language))
                .fixedSize(horizontal: false, vertical: true)
            Label {
                Text(verbatim: UpdateInstallText.recommendation.text(language: language))
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "externaldrive.badge.checkmark").accessibilityHidden(true)
            }
        }
    }
    /// Short notes get a small box. Longer ones scroll; everything else keeps its size, so
    /// that the buttons stay visible on small screens.
    private func notesHeight(_ notes: String) -> CGFloat {
        let limit = max(
            metrics.points(56), min(metrics.points(190), availableHeight - metrics.points(370)))
        // Leaves room for the paddings, the text margins and a scroller.
        let width = metrics.points(Self.width - 60) - 28
        let needed = NSAttributedString(
            string: notes, attributes: [.font: NSFont.systemFont(ofSize: metrics.points(12))]
        ).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        ).height
        return min(limit, max(metrics.points(56), ceil(needed) + metrics.spacing(16) + 4))
    }

    private var buttons: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                if content.actions.isEmpty { Spacer() }
                if let dismiss = content.dismiss { button(dismiss) }
                if !content.actions.isEmpty { Spacer() }
                ForEach(content.actions, id: \.self) { button($0) }
            }
            // Keeps longer labels reachable.
            VStack(alignment: .trailing) {
                ForEach(content.actions.reversed(), id: \.self) { button($0) }
                if let dismiss = content.dismiss { button(dismiss) }
            }.frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
    @ViewBuilder private func button(_ item: UpdateWindowAction) -> some View {
        let label = Button(item.title(language: language)) { action(item) }.fixedSize()
        if item == content.defaultAction {
            label.keyboardShortcut(.defaultAction)
        } else if item == content.dismiss {
            label.keyboardShortcut(.cancelAction)
        } else {
            label
        }
    }
}

/// The notes get the keyboard first, for scrolling and copying. Return still belongs to the
/// default button; a text view would swallow it.
final class NotesTextView: NSTextView {
    override func keyDown(with event: NSEvent) {
        if ["\r", "\u{3}"].contains(event.charactersIgnoringModifiers),
            window?.performKeyEquivalent(with: event) == true
        {
            return
        }
        super.keyDown(with: event)
    }
}

/// Plain text only: markup and addresses stay ordinary characters, nothing is loaded.
private struct ReleaseNotesText: NSViewRepresentable {
    let text: String
    let label: String
    let fontSize: CGFloat
    let inset: CGFloat

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NotesTextView.scrollableTextView()
        scroll.borderType = .noBorder
        scroll.autohidesScrollers = true
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.isSelectable = true
            view.isRichText = false
            view.isAutomaticLinkDetectionEnabled = false
            view.isAutomaticDataDetectionEnabled = false
            view.textColor = .textColor
            view.backgroundColor = .textBackgroundColor
        }
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        view.font = .systemFont(ofSize: fontSize)
        view.textContainerInset = NSSize(width: inset, height: inset)
        if view.string != text { view.string = text }
        view.setAccessibilityLabel(label)
    }
}

/// One nonmodal panel for a whole update; only its content changes and its upper edge stays
/// in place. Never changes the activation policy and activates Wupsy only on request.
@MainActor final class UpdateWindow: NSObject, NSWindowDelegate {
    enum Arrival {
        /// The user asked for it.
        case activate
        /// Continues an operation, or waits behind the window the user works in.
        case key, behindKeyWindow
        /// An automatic offer: in front of other apps, which stay active and keep the
        /// keyboard. Without a Dock icon a covered offer would go unnoticed.
        case inFront
        /// Visible above other apps without taking the keyboard.
        case visible
    }
    /// Also the panel of the draft overview.
    final class Panel: NSPanel {
        var onEscape: (() -> Void)?
        /// VoiceOver reaches for every new dialog, even one of an inactive app. macOS then
        /// sorts it behind the active app and VoiceOver leaves the user's work.
        var isUnrequested = false
        override func accessibilitySubrole() -> NSAccessibility.Subrole? {
            isUnrequested ? .standardWindow : super.accessibilitySubrole()
        }
        override func cancelOperation(_ sender: Any?) { onEscape?() }
        func arrive(_ arrival: Arrival, onScreen: Bool = true) {
            isUnrequested = arrival == .inFront || arrival == .visible
            guard onScreen else { return }
            switch arrival {
            case .activate:
                NSApp.activate(ignoringOtherApps: true)
                makeKeyAndOrderFront(nil)
            case .key: makeKeyAndOrderFront(nil)
            case .behindKeyWindow:
                if NSApp.keyWindow == nil {
                    makeKeyAndOrderFront(nil)
                } else {
                    orderFront(nil)
                }
            case .inFront:
                // Key only within Wupsy; this does not activate it.
                if NSApp.keyWindow == nil { makeKeyAndOrderFront(nil) }
                orderFrontRegardless()
            case .visible: orderFrontRegardless()
            }
        }
    }
    let progress = UpdateWindowProgress()
    private(set) var panel: NSPanel?
    private(set) var content: UpdateWindowContent?
    /// Also true while other windows cover it.
    private(set) var isShown = false
    private(set) var lastArrival: Arrival?
    var onAction: ((UpdateWindowAction) -> Void)?
    private let appearance: WupsyAppearance
    private let language: String?
    private let onScreen: Bool
    private let availableHeight: CGFloat?

    /// Tests lay the panel out without putting it on the screen.
    init(
        appearance: WupsyAppearance? = nil, language: String? = nil, onScreen: Bool = true,
        availableHeight: CGFloat? = nil
    ) {
        self.appearance = appearance ?? .shared
        self.language = language
        self.onScreen = onScreen
        self.availableHeight = availableHeight
    }

    func show(_ content: UpdateWindowContent, arrival: Arrival) {
        let isNew = panel == nil
        let panel = panel as? Panel ?? makePanel()
        if self.content != content {
            self.content = content
            let mask: NSWindow.StyleMask =
                content.form == .progress ? [.titled] : [.titled, .closable]
            if panel.styleMask != mask { panel.styleMask = mask }
            let screen = panel.screen ?? NSScreen.main
            let height =
                availableHeight
                ?? screen.map { panel.contentRect(forFrameRect: $0.visibleFrame).height } ?? 800
            // Fits the panel to the content and keeps its upper edge.
            panel.contentView = WupsyPanelHostingView(
                appearance: appearance,
                root: UpdateWindowView(
                    content: content, progress: progress, availableHeight: height,
                    language: language
                ) { [weak self] in self?.onAction?($0) })
            announce(content.title)
        }
        if isNew { panel.center() }
        if !isShown {
            isShown = true
            raise(arrival)
        }
    }
    func raise(_ arrival: Arrival) {
        lastArrival = arrival
        (panel as? Panel)?.arrive(arrival, onScreen: onScreen && isShown)
    }
    /// While an editor question or the backup is shown; returns at the same place.
    func hide() {
        isShown = false
        panel?.orderOut(nil)
    }
    func close() {
        isShown = false
        content = nil
        panel?.delegate = nil
        panel?.close()
        panel = nil
    }
    private func makePanel() -> Panel {
        let panel = Panel(
            contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = ProductIdentity.name
        panel.isReleasedWhenClosed = false
        // Panels disappear by default while the app is inactive, which is the normal state of
        // this accessory app, also right after an update.
        panel.hidesOnDeactivate = false
        panel.delegate = self
        panel.onEscape = { [weak self] in self?.dismiss() }
        self.panel = panel
        return panel
    }
    private func announce(_ title: String) {
        guard onScreen, let panel else { return }
        NSAccessibility.post(
            element: panel, notification: .announcementRequested,
            userInfo: [
                .announcement: title,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ])
    }
    private func dismiss() { if let action = content?.dismiss { onAction?(action) } }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        dismiss()
        return false
    }
}
