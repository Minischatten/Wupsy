import SwiftUI

/// The position grid of a finely resolved slider.
enum WSSFineSliderPosition {
    static let stepsPerRange: Double = 1000
    /// The nearest grid position within 0...1.
    static func snapped(_ position: Double) -> Double {
        min(1, max(0, (position * stepsPerRange).rounded() / stepsPerRange))
    }
    /// One keyboard or accessibility step. A position between two grid points
    /// lands on the grid, as with a stepped slider.
    static func stepped(_ position: Double, up: Bool) -> Double {
        snapped(position + (up ? 1 : -1) / stepsPerRange)
    }

    /// The value after one such step to `position`, for sliders that round their values. The
    /// step can be smaller than the rounding, for example 0.36° for whole degrees. It then
    /// goes on to the next value in its direction instead of standing still or, from a typed
    /// value such as 12.1°, going back. Only a limit keeps the value.
    static func value(
        after value: Double, steppedTo position: Double, in range: ClosedRange<Double>,
        rounded: (Double) -> Double
    ) -> Double {
        let span = range.upperBound - range.lowerBound
        func shown(_ position: Double) -> Double {
            rounded(range.lowerBound + position * span)
        }
        let start = (value - range.lowerBound) / span
        guard position != start else { return value }
        let up = position > start
        var next = position
        while up ? shown(next) <= value : shown(next) >= value, next > 0, next < 1 {
            next = stepped(next, up: up)
        }
        return shown(next)
    }
}

/// A slider over 0...1 with a resolution of 0.001 and no step marks.
///
/// `Slider(value:in:step:)` lays out one mark per step. With 1000 steps this made
/// every inspector update cost about 0.2 s. Rounding the binding keeps the
/// resolution; arrow keys and accessibility adjustments keep the single step,
/// which a continuous slider would otherwise replace with 5 and 10 percent.
/// Accessibility is a separate undrawn slider with that step, because macOS 26 ignores
/// `accessibilityAdjustableAction` on the visible one.
/// Reading never rounds: a stored value changes only through user input.
struct WSSFineSlider<Label: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    @Binding var position: Double
    @ViewBuilder let label: () -> Label
    let onEditingChanged: (Bool) -> Void

    var body: some View {
        Slider(
            value: snappedPosition,
            in: 0...1, label: label, onEditingChanged: onEditingChanged
        )
        .labelsHidden()
        // The accessibility element is a separate slider with the single step. It is
        // not drawn, so it creates no step marks. `accessibilityAdjustableAction` on
        // the visible slider is ignored under macOS 26, which then steps by 5 percent.
        .accessibilityRepresentation {
            Slider(
                value: snappedPosition, in: 0...1,
                step: 1 / WSSFineSliderPosition.stepsPerRange, label: label)
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            guard isEnabled else { return .ignored }
            step(up: press.key == .rightArrow || press.key == .upArrow)
            return .handled
        }
    }

    private var snappedPosition: Binding<Double> {
        Binding(
            get: { position },
            set: { position = WSSFineSliderPosition.snapped($0) })
    }

    private func step(up: Bool) {
        guard isEnabled else { return }
        position = WSSFineSliderPosition.stepped(position, up: up)
    }
}
