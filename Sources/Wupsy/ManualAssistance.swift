import AppKit
import Combine

/// Whether the open manual is used with VoiceOver or keyboard navigation. Both need the whole
/// chapter: text that is built only while scrolling does not exist for them.
///
/// Lives as long as the manual window. It only reads the system settings, never changes them.
@MainActor final class ManualAssistance: ObservableObject {
    /// macOS does not report changes of keyboard navigation (see
    /// `NSApplication.isFullKeyboardAccessEnabled`), so an open manual asks this often. Reading
    /// the value is cheap.
    static let checkInterval: TimeInterval = 1

    @Published private(set) var voiceOver: Bool
    @Published private(set) var keyboardNavigation: Bool
    var needsWholeChapter: Bool { voiceOver || keyboardNavigation }

    private let readVoiceOver: @MainActor () -> Bool
    private let readKeyboardNavigation: @MainActor () -> Bool
    private var observations: [AnyCancellable] = []

    init(
        voiceOver: @escaping @MainActor () -> Bool = { NSWorkspace.shared.isVoiceOverEnabled },
        keyboardNavigation: @escaping @MainActor () -> Bool = { NSApp.isFullKeyboardAccessEnabled }
    ) {
        readVoiceOver = voiceOver
        readKeyboardNavigation = keyboardNavigation
        self.voiceOver = voiceOver()
        self.keyboardNavigation = keyboardNavigation()
        observations = [
            NSWorkspace.shared.publisher(for: \.isVoiceOverEnabled).dropFirst()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } },
            Timer.publish(
                every: Self.checkInterval, tolerance: Self.checkInterval / 2, on: .main,
                in: .common
            ).autoconnect()
                .sink { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } },
        ]
    }

    /// Takes over the current settings; publishes only real changes.
    func refresh() {
        let speaking = readVoiceOver()
        let keyboard = readKeyboardNavigation()
        if speaking != voiceOver { voiceOver = speaking }
        if keyboard != keyboardNavigation { keyboardNavigation = keyboard }
    }
}
