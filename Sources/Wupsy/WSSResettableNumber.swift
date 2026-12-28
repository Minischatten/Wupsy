import SwiftUI

/// An inspector number: label, range, reset button and numeric field above the slider.
/// The caller owns the value, its default and the Undo step of a slider drag.
struct WSSResettableNumber: View {
    let title, help, unit: String
    let range: ClosedRange<Double>
    let value: Double
    let standard: Double
    var hasSlider = true
    /// Group and name of the accessibility identifiers.
    let identifier: (group: String, name: String)
    /// Slider positions become plain numbers.
    let rounded: (Double) -> Double
    let set: (Double) throws -> Void
    let begin: () -> Bool
    let end: () -> Void
    let finishEditing: () -> Bool
    let perform: (() throws -> Void) -> Void
    @State private var rejectsDrag = false
    @State private var dragging = false
    @FocusState private var resetFocused: Bool
    @State private var focusRequest = 0
    /// Replaced by tests.
    @MainActor static var voiceOverRuns = { NSWorkspace.shared.isVoiceOverEnabled }

    private var suffix: String { unit == "°" ? "°" : " " + unit }

    var body: some View {
        // A dash next to a minus sign would be hard to read.
        let dash = range.lowerBound < 0 ? "…" : "–"
        let bounds =
            "\(range.lowerBound.formatted())\(dash)\(range.upperBound.formatted())\(suffix)"
        let resetTitle = String(
            format: WSSMusicNotesRelief.text("resetValue"), locale: .current, title)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                VStack(alignment: .leading) {
                    Text(title).wupsyFont(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(bounds).wupsyFont(.caption).foregroundStyle(.secondary)
                }
                .help(help)
                Spacer()
                // Keeps its place, so nothing moves while a slider is dragged.
                Button {
                    // The button goes away with its focus. A mouse click never had it.
                    let followed = resetFocused || Self.voiceOverRuns()
                    perform {
                        guard finishEditing() else { return }
                        try set(standard)
                        if followed { focusRequest += 1 }
                    }
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.borderless)
                .focused($resetFocused)
                .help(resetTitle)
                .accessibilityLabel(resetTitle)
                .accessibilityIdentifier(identifier.group + "reset." + identifier.name)
                .opacity(value == standard ? 0 : 1)
                .disabled(value == standard)
                .accessibilityHidden(value == standard)
                WSSParameterTextField(
                    value: Float(value), range: Float(range.lowerBound)...Float(range.upperBound),
                    title: "\(title) (\(bounds))", maximumFractionDigits: 3,
                    exactValue: value, exactRange: range, commitExact: set,
                    accessibilityHelp: help, focusRequest: focusRequest, commit: { _ in }
                ).wupsyControlFrame(width: 85)
            }
            if hasSlider { slider }
        }
    }

    private var slider: some View {
        let span = range.upperBound - range.lowerBound
        return WSSFineSlider(
            position: Binding(
                get: { (value - range.lowerBound) / span },
                set: { position in
                    guard !rejectsDrag else { return }
                    // Keyboard steps arrive without a drag.
                    if !dragging, !finishEditing() { return }
                    perform { try set(rounded(range.lowerBound + position * span)) }
                })
        ) {
            Text(title).wupsyFont(.caption)
        } onEditingChanged: { editing in
            if editing {
                dragging = begin()
                rejectsDrag = !dragging
            } else {
                if dragging { end() }
                dragging = false
                rejectsDrag = false
            }
        }
        .accessibilityValue(
            value.formatted(.number.precision(.fractionLength(0...3))) + suffix
        )
        .accessibilityIdentifier(identifier.group + "slider." + identifier.name)
    }
}
