import AppKit

/// Turns on `AXEnhancedUserInterface` for the test process. It stays on for the
/// rest of the process. Test use only.
///
/// Why it is needed: without it SwiftUI exposes no accessibility children in the
/// test process. Tests that find and operate SwiftUI controls through the
/// accessibility tree then fail.
///
/// Why the deprecated API stays: no working public replacement was found. This
/// is the one accepted compiler warning of the test code; do not hide it.
///
/// Tried without success (2026-12-01, Swift 6.4.2, macOS 27.2): the
/// `NSAccessibility` protocol has no setter for this attribute; hit testing,
/// focus, window, visible and ordered children queries, a layout change
/// notification, `setAccessibilityElement` and `setAccessibilityEnabled` did not
/// build the tree; `AXUIElementSetAttributeValue` on the own process failed in
/// an untrusted process (error -25208). It was not tried with the Accessibility
/// permission, which tests must not require.
///
/// A suitable public replacement only needs to be adopted here.
@MainActor func enableEnhancedUserInterface() {
    NSApp.accessibilitySetValue(true, forAttribute: .init(rawValue: "AXEnhancedUserInterface"))
}
