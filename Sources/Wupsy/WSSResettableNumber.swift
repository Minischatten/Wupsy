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
    /// Replaced by tests.
    @MainActor static var voiceOverRuns = { NSWorkspace.shared.isVoiceOverEnabled }

    /// Shows a value the model refused where the caller shows its messages. The field then
    /// returns to the value before instead of keeping the refused draft.
    var refused: ((Error) -> Void)? = nil

    private var suffix: String { unit == "°" || unit.isEmpty ? unit : " " + unit }

    var body: some View {
        // A dash next to a minus sign would be hard to read.
        let dash = range.lowerBound < 0 ? "…" : "–"
        let bounds =
            "\(range.lowerBound.formatted())\(dash)\(range.upperBound.formatted())\(suffix)"
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                VStack(alignment: .leading) {
                    Text(title).wupsyFont(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(bounds).wupsyFont(.caption).foregroundStyle(.secondary)
                }
                .help(help)
                Spacer()
                WSSParameterTextField(
                    value: Float(value), range: Float(range.lowerBound)...Float(range.upperBound),
                    title: "\(title) (\(bounds))", maximumFractionDigits: 3,
                    exactValue: value, exactRange: range, commitExact: set,
                    accessibilityHelp: help,
                    onRefusal: refused.map { show in
                        { error, _, _ in
                            show(error)
                            return true
                        }
                    }, commit: { _ in }
                ).wupsyControlFrame(width: 85)
                    .wssFieldReset(
                        .init(finishEditing: finishEditing, perform: perform), title,
                        identifier.group + "reset." + identifier.name,
                        isStandard: value == standard
                    ) { try set(standard) }
            }
            if hasSlider { slider }
        }
    }

    /// Dragging shows the value under the pointer; a single step always changes the value.
    private func shown(at position: Double) -> Double {
        guard !dragging else {
            return rounded(range.lowerBound + position * (range.upperBound - range.lowerBound))
        }
        return WSSFineSliderPosition.value(
            after: value, steppedTo: position, in: range, rounded: rounded)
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
                    perform { try set(shown(at: position)) }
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
        .wssSliderValue(value, unit: WSSValueUnit(rawValue: unit) ?? .none)
        .accessibilityIdentifier(identifier.group + "slider." + identifier.name)
    }
}
