import AppKit
import Combine
import SwiftUI

/// The shortcut of the Help menu entry, "⌘?".
///
/// Real key events on a German keyboard (⌘⇧ß) are `characters` "/" and
/// `charactersIgnoringModifiers` "?" with ⌘ and ⇧. SwiftUI's automatic localization of key
/// equivalents turns the declaration into a key the event does not match, and a declared "?"
/// is never found. "/" with ⌘ and ⇧ and the localization switched off (`.custom`) is the
/// declaration that fires on the real key press (checked on a German keyboard).
enum ManualShortcut {
    static let key: KeyEquivalent = "/"
    static let modifiers: EventModifiers = [.command, .shift]
    static let localization = KeyboardShortcut.Localization.custom
}

/// The manual window. There is at most one; every entry point (menu bar menu, Help menu,
/// later the editor's help buttons) calls `show` here.
///
/// The window is an AppKit window with SwiftUI content, owned like the About window.
/// Closing it releases the view, the session and the parsed chapter; the next `show` builds
/// them again. Nothing of the manual is created at app start.
@MainActor final class ManualWindow: NSObject, NSWindowDelegate {
    static let shared = ManualWindow()

    private let makeLibrary: () throws -> ManualLibrary
    private let preferences: ManualPreferences
    private let appearance: WupsyAppearance
    private let frameName: String
    private let activates: Bool
    private let openInBrowser: (URL) -> Void
    private let makeAssistance: @MainActor () -> ManualAssistance

    private(set) var window: NSWindow?
    private(set) var session: ManualSession?
    private var observations: [AnyCancellable] = []
    /// The window was built but not shown yet.
    private var isNew = false

    var isOpen: Bool { window != nil }

    init(
        library: @escaping () throws -> ManualLibrary = {
            guard let source = ManualSource.bundled else {
                throw ManualError.manifest("the manual is missing from the app")
            }
            return try ManualLibrary(source: source)
        },
        preferences: ManualPreferences = ManualPreferences(),
        appearance: WupsyAppearance? = nil, frameName: String = "WupsyManualWindow",
        activates: Bool = true,
        openInBrowser: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) },
        assistance: @escaping @MainActor () -> ManualAssistance = { ManualAssistance() }
    ) {
        makeLibrary = library
        self.preferences = preferences
        self.appearance = appearance ?? .shared
        self.frameName = frameName
        self.activates = activates
        self.openInBrowser = openInBrowser
        makeAssistance = assistance
    }

    // MARK: Entry points

    /// Opens the manual, or brings the open window to the front. With a chapter it also goes
    /// there; without one an open window stays where it is.
    func show(chapter: String? = nil, anchor: String? = nil) {
        guard prepare() else { return }
        if let chapter { session?.navigate(chapter: chapter, anchor: anchor) }
        reveal()
    }

    /// Opens the place that a language-neutral help context names, for example from the editor.
    func show(context: String) {
        guard prepare() else { return }
        session?.open(context: context)
        reveal()
    }

    func close() { window?.close() }

    // MARK: Window

    private func prepare() -> Bool {
        if window != nil { return true }
        do {
            let session = ManualSession(
                library: try makeLibrary(), preferences: preferences, openInBrowser: openInBrowser)
            build(session)
            return true
        } catch {
            let alert = NSAlert()
            alert.messageText = ManualText.openFailed.appText
            alert.informativeText = "\(error)"
            alert.runModal()
            return false
        }
    }

    private func reveal() {
        guard let window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        // Without keyboard navigation AppKit can give a new window's focus to the search field,
        // where ⌘← and ⌘→ belong to the insertion point. A focus chosen later stays.
        if isNew, (window.firstResponder as? NSText)?.isEditable == true {
            window.makeFirstResponder(nil)
        }
        isNew = false
        if activates { NSApp.activate(ignoringOtherApps: true) }
    }

    private func build(_ session: ManualSession) {
        let window = ManualNSWindow(
            contentRect: NSRect(origin: .zero, size: ManualWindowLayout.defaultWindowSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.appearance = NSAppearance(named: .darkAqua)
        window.title = ManualText.windowTitle.text(language: session.language)
        window.onBack = { [weak session] in
            if session?.canGoBack == true { session?.goBack() }
        }
        window.onForward = { [weak session] in
            if session?.canGoForward == true { session?.goForward() }
        }
        window.onFind = { [weak session] in session?.requestSearchFocus() }
        window.onDelivered = { [weak session] in session?.carryOutNotedKeys() }
        let assistance = makeAssistance()
        let hosting = NSHostingView(
            rootView: WupsyAppearanceScope(appearance) {
                ManualWindowView(session: session, assistance: assistance)
                    .preferredColorScheme(.dark)
                    .tint(WupsyTheme.accent)
            })
        // The window decides its size, not the content.
        hosting.sizingOptions = []
        window.contentView = hosting
        applyMinimumSize(to: window)
        if !window.setFrameUsingName(frameName) {
            fitDefaultSize(window)
            window.center()
        }
        window.setFrameAutosaveName(frameName)
        self.window = window
        self.session = session
        isNew = true
        observations = [
            session.$language.dropFirst().sink { [weak window] language in
                window?.title = ManualText.windowTitle.text(language: language)
            },
            appearance.$scale.dropFirst().sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let window = self?.window else { return }
                    self?.applyMinimumSize(to: window)
                }
            },
        ]
    }

    private func applyMinimumSize(to window: NSWindow) {
        let scale = appearance.scale.factor
        let minimum = NSSize(
            width: ManualWindowLayout.minimumWindowWidth * scale,
            height: ManualWindowLayout.minimumWindowHeight * scale)
        window.contentMinSize = minimum
        let content = window.contentLayoutRect.size
        if content.width < minimum.width || content.height < minimum.height {
            window.setContentSize(
                NSSize(
                    width: max(content.width, minimum.width),
                    height: max(content.height, minimum.height)))
        }
    }

    private func fitDefaultSize(_ window: NSWindow) {
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame.size
        var size = ManualWindowLayout.defaultWindowSize
        if let visible {
            size.width = min(size.width, visible.width * 0.92)
            size.height = min(size.height, visible.height * 0.92)
        }
        window.setContentSize(size)
    }

    func windowWillClose(_ notification: Notification) {
        observations = []
        session?.cancel()
        window?.contentView = nil
        window?.delegate = nil
        window = nil
        session = nil
    }
}

/// ⌘[ and ⌘← (back), ⌘] and ⌘→ (forward), as real keys report them.
enum ManualHistoryKey {
    case back, forward

    /// `typed` tells what the key types with the given modifiers in the current keyboard layout.
    /// While text is edited, ⌘← and ⌘→ belong to the insertion point.
    init?(
        _ event: NSEvent, editsText: Bool,
        typed: (NSEvent, NSEvent.ModifierFlags) -> String? = {
            $0.characters(byApplyingModifiers: $1)
        }
    ) {
        // Events that do not come from a keyboard can carry further, unnamed marks.
        let flags = event.modifierFlags.intersection([
            .command, .option, .shift, .control, .capsLock, .numericPad, .function,
        ])
        guard flags.contains(.command) else { return nil }
        switch event.charactersIgnoringModifiers {
        case String(UnicodeScalar(NSLeftArrowFunctionKey)!): self = .back
        case String(UnicodeScalar(NSRightArrowFunctionKey)!): self = .forward
        default:
            let held = flags.subtracting(.command)
            var character = event.charactersIgnoringModifiers
            if !held.isEmpty {
                // Many layouts type the brackets only with Option, some also with Shift. Modifiers
                // that the bracket does not need make another shortcut.
                guard held.isSubset(of: [.option, .shift]) else { return nil }
                character = typed(event, held)
                guard character != typed(event, []) else { return nil }
            }
            switch character {
            case "[": self = .back
            case "]": self = .forward
            default: return nil
            }
            return
        }
        // macOS marks every arrow key as a function key on the numeric pad.
        guard !editsText, flags.subtracting([.numericPad, .function]) == .command else {
            return nil
        }
    }
}

/// Adds the back and forward shortcuts, ⌘F (search) and ⌘W, which a menu bar app has no menu for.
/// A click outside the search also ends typing in its field; SwiftUI leaves the focus there.
final class ManualNSWindow: NSWindow {
    var onBack: () -> Void = {}
    var onForward: () -> Void = {}
    var onFind: () -> Void = {}
    /// Called after every event, outside SwiftUI's view updates.
    var onDelivered: () -> Void = {}

    private var editsText: Bool { (firstResponder as? NSText)?.isEditable == true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, editsText,
            !ManualSearchArea.contains(event.locationInWindow, in: contentView)
        {
            makeFirstResponder(nil)
        }
        super.sendEvent(event)
        onDelivered()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        switch ManualHistoryKey(event, editsText: editsText) {
        case .back:
            onBack()
            return true
        case .forward:
            onForward()
            return true
        case nil: break
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command {
            switch event.charactersIgnoringModifiers {
            case "f":
                onFind()
                return true
            case "w":
                performClose(nil)
                return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}
