import AppKit

/// Message alerts raised at the end of a main-actor task.
///
/// `runModal` called inside a task or main-queue block keeps the main queue busy until
/// the alert closes. AppKit accepts a quit request while an alert without explicitly
/// added buttons is open, and then waits for `WupsyDelegate`'s reply. That reply needs
/// the main queue, so the app hangs and even closing the alert no longer helps.
/// Opening the alert from the run loop lets the task return first.
@MainActor enum MessageAlert {
    /// Replaced only by tests, which must not open a real alert.
    static var run: (NSAlert) -> Void = { $0.runModal() }

    /// Returns immediately; nothing may depend on the alert having been closed.
    static func show(_ alert: NSAlert) {
        let run = run
        // Common modes: also while another dialog is open, like a task would.
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated { run(alert) }
        }
    }
}
