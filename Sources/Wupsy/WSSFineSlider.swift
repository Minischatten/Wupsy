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

/// Steps that arrow keys asked for. SwiftUI delivers keys during a view update, in which the
/// model must not publish a change. The editor window therefore carries the steps out as soon
/// as it has delivered the event, before the next one.
@MainActor enum WSSFineSliderKeySteps {
    private static var pending: [() -> Void] = []

    static func add(_ step: @escaping () -> Void) {
        pending.append(step)
        // Only for a window that does not call `finish`: every editor window does.
        if pending.count == 1 { Task { finish(in: nil) } }
    }

    static func finish(in window: NSWindow?) {
        while !pending.isEmpty {
            // The slider first shows all earlier changes, so that no step starts at an old value.
            // Under macOS 15 a change of the model alone does not ask for this layout.
            var view = window?.firstResponder as? NSView
            while let shown = view {
                shown.needsLayout = true
                view = shown.superview
            }
            window?.contentView?.layoutSubtreeIfNeeded()
            pending.removeFirst()()
        }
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
    /// What the view showed last. A key step reads it when it is carried out.
    /// It must not keep the view: the view has this object as its state, and the cycle would
    /// keep the document of a closed editor.
    private final class Shown {
        var position: Binding<Double>?
        var isEnabled = false
        func step(up: Bool) {
            guard isEnabled, let position else { return }
            position.wrappedValue = WSSFineSliderPosition.stepped(position.wrappedValue, up: up)
        }
    }
    @State private var shown = Shown()

    var body: some View {
        shown.position = $position
        shown.isEnabled = isEnabled
        return Slider(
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
            let up = press.key == .rightArrow || press.key == .upArrow
            WSSFineSliderKeySteps.add { [shown] in shown.step(up: up) }
            return .handled
        }
    }

    private var snappedPosition: Binding<Double> {
        Binding(
            get: { position },
            set: { position = WSSFineSliderPosition.snapped($0) })
    }
}
