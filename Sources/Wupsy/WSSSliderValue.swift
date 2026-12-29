import SwiftUI

/// The units of the inspector, as they are shown and as a slider names them aloud.
enum WSSValueUnit: String, CaseIterable {
    case none = ""
    case percent = "%"
    case degrees = "°"
    case pixels = "px"
    case speed = "px/s"
    case acceleration = "px/s²"
    case frequency = "Hz"
    case seconds = "s"

    /// The unit a title shows at its end, for example "Direction (°, 0 = up)". Anything else
    /// in parentheses, such as a range, is no unit.
    init(inTitle title: String) {
        guard title.hasSuffix(")"), let start = title.lastIndex(of: "(") else {
            self = .none
            return
        }
        let content = title[title.index(after: start)...].dropLast()
        self = Self(rawValue: String(content.prefix { $0 != "," })) ?? .none
    }

    fileprivate var key: String {
        switch self {
        case .none: "none"
        case .percent: "percent"
        case .degrees: "degrees"
        case .pixels: "pixels"
        case .speed: "speed"
        case .acceleration: "acceleration"
        case .frequency: "frequency"
        case .seconds: "seconds"
        }
    }

    /// The number as the field beside the slider shows it, with the unit as a word, because
    /// screen readers do not read "px" and the like reliably. `digits` is the precision of
    /// the field.
    func spoken(
        _ value: Double, digits: Int, locale: Locale = .current, language: String? = nil
    ) -> String {
        let number = WSSParameterNumberPresentation(
            maximumFractionDigits: digits, locale: locale
        ).display(value)
        guard self != .none else { return number }
        let form = number == "1" ? ".one" : ""
        return String(
            format: Localization.string(
                key: "editor.spokenUnit." + key + form, language: language), number)
    }
}

extension View {
    /// What VoiceOver reads for a slider. Without it, macOS turns the position into percent.
    /// The value is the one of the model, also where it lies beyond the range of the slider.
    func wssSliderValue(
        _ value: Double, unit: WSSValueUnit = .none, digits: Int = 3
    ) -> some View {
        accessibilityValue(unit.spoken(value, digits: digits))
    }
}
