import SwiftUI

/// What every reset button of an inspector needs from it: rejected drafts first, then the
/// change with the messages of that inspector.
struct WSSResets {
    let finishEditing: () -> Bool
    let perform: (() throws -> Void) -> Void

    static func title(_ setting: String) -> String {
        String(format: WSSMusicNotesRelief.text("resetValue"), locale: .current, setting)
    }
}

extension View {
    /// A reset button after a picker, a switch or another control of SwiftUI. It shows only
    /// while the setting differs from its default. `reset` stores the default in one Undo step.
    func wssReset(
        _ resets: WSSResets, _ title: String, _ identifier: String, isStandard: Bool,
        reset: @escaping () throws -> Void
    ) -> some View {
        modifier(
            WSSResetModifier(
                resets: resets, title: title, identifier: identifier, isStandard: isStandard,
                precedes: false, reset: reset))
    }

    /// The same button before a number field or a color, at the end of a row.
    func wssFieldReset(
        _ resets: WSSResets, _ title: String, _ identifier: String, isStandard: Bool,
        reset: @escaping () throws -> Void
    ) -> some View {
        modifier(
            WSSResetModifier(
                resets: resets, title: title, identifier: identifier, isStandard: isStandard,
                precedes: true, reset: reset))
    }
}

private struct WSSFocusRequestKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    /// Every new number moves the keyboard focus into the number field or color of the row.
    var wssFocusRequest: Int {
        get { self[WSSFocusRequestKey.self] }
        set { self[WSSFocusRequestKey.self] = newValue }
    }
}

private struct WSSResetModifier: ViewModifier {
    let resets: WSSResets
    let title: String
    let identifier: String
    let isStandard: Bool
    let precedes: Bool
    let reset: () throws -> Void
    @FocusState private var buttonFocused: Bool
    @FocusState private var controlFocused: Bool
    @AccessibilityFocusState private var controlRead: Bool
    @State private var focusRequest = 0

    func body(content: Content) -> some View {
        HStack {
            if precedes {
                button
                content.environment(\.wssFocusRequest, focusRequest)
            } else {
                content
                    .focused($controlFocused)
                    .accessibilityFocused($controlRead)
                    .frame(maxWidth: .infinity, alignment: .leading)
                button
            }
        }
    }

    /// Keeps its place, so nothing moves when it appears or goes away.
    private var button: some View {
        Button {
            // The button goes away with its focus. A mouse click never had it.
            let followed = buttonFocused || WSSResettableNumber.voiceOverRuns()
            resets.perform {
                guard resets.finishEditing() else { return }
                try reset()
                if followed { follow() }
            }
        } label: {
            Image(systemName: "arrow.counterclockwise")
        }
        .buttonStyle(.borderless)
        .focused($buttonFocused)
        .help(WSSResets.title(title))
        .accessibilityLabel(WSSResets.title(title))
        .accessibilityIdentifier(identifier)
        .opacity(isStandard ? 0 : 1)
        .disabled(isStandard)
        .accessibilityHidden(isStandard)
    }

    private func follow() {
        guard !precedes else {
            focusRequest += 1
            return
        }
        // After the update that disables the button which had the focus.
        DispatchQueue.main.async {
            controlFocused = true
            controlRead = true
        }
    }
}
