import SwiftUI

struct WSSRainParameterControls: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    @State private var error: String?
    /// The refused slider change behind `error`; it goes away when that change would succeed.
    @State private var rejection: (message: String, parameter: WSSRainParameter, value: Float)?
    /// None on a canvas that is too small for rain.
    private var standard: WSSRainEffect? {
        try? .standard(canvas: document.state.workingModel.canvas)
    }
    private var resets: WSSResets {
        .init(finishEditing: document.finishEditing) { action in
            do {
                try action()
                error = nil
                rejection = nil
            } catch { self.error = EditorErrorPresentation.message(error) }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(EditorText.effectRain.text).wupsyFont(.headline)
            ForEach(WSSRainParameter.allCases, id: \.self) { parameter in
                if let rain = document.rainLayer(layer) {
                    let value = parameter.value(rain.rain.effect)
                    let standard = standard.map { parameter.value($0) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(parameter.title).wupsyFont(.caption).foregroundStyle(.secondary)
                        HStack {
                            Slider(
                                value: Binding(
                                    get: {
                                        Double(
                                            min(
                                                parameter.sliderRange.upperBound,
                                                max(parameter.sliderRange.lowerBound, value)))
                                    },
                                    set: {
                                        do {
                                            try document.setRain(
                                                parameter, value: Float($0), layer: layer,
                                                undo: document.rainDrag == nil)
                                            error = nil
                                            rejection = nil
                                        } catch {
                                            let message = EditorErrorPresentation.message(error)
                                            self.error = message
                                            rejection = (message, parameter, Float($0))
                                        }
                                    }),
                                in: Double(
                                    parameter.sliderRange.lowerBound)...Double(
                                        parameter.sliderRange.upperBound),
                                onEditingChanged: { active in
                                    if active {
                                        document.beginRainSlider(parameter, layer: layer)
                                    } else {
                                        document.endRainSlider()
                                    }
                                }
                            )
                            .accessibilityLabel(parameter.title)
                            .wssSliderValue(
                                Double(value), unit: .init(inTitle: parameter.title),
                                digits: parameter.displayFractionDigits)
                            WSSParameterTextField(
                                value: value, range: parameter.range, title: parameter.title,
                                maximumFractionDigits: parameter.displayFractionDigits
                            ) {
                                try document.setRain(parameter, value: $0, layer: layer)
                            }.wupsyControlFrame(width: 85)
                                .wssFieldReset(
                                    resets, parameter.title, "wss.rain.reset.\(parameter.key)",
                                    isStandard: standard == nil || value == standard
                                ) {
                                    if let standard {
                                        try document.setRain(
                                            parameter, value: standard, layer: layer)
                                    }
                                }
                        }
                    }
                }
            }
            if let seed = document.rainLayer(layer)?.rain.effect.seed {
                WSSSeedField(
                    seed: seed, title: WSSSeedText.title, rollHelp: WSSSeedText.roll,
                    commit: { try document.setRainSeed($0, layer: layer) },
                    roll: {
                        do {
                            try document.rerollRainSeed(layer)
                            error = nil
                        } catch { self.error = EditorErrorPresentation.message(error) }
                    },
                    invalid: {
                        WSSDocumentError.invalid("rain seed must be an unsigned 32-bit integer")
                    })
            }
            Text(EditorText.rainLayerHelp.text).wupsyFont(.caption).foregroundStyle(.secondary)
            WSSEffectResetButton(identifier: "rain", perform: resets.perform) {
                try document.resetEffect(layer)
            }
            if let error { Text(error).wupsyFont(.caption).foregroundStyle(.red) }
        }.disabled(document.interactionLocked)
            .onChange(of: document.state.workingRevision) { _, _ in
                guard let rejected = rejection else { return }
                if error != rejected.message {
                    rejection = nil
                } else if document.rainParameterWouldSucceed(
                    rejected.parameter, value: rejected.value, layer: layer)
                {
                    error = nil
                    rejection = nil
                }
            }
    }
}

// Display policy only. Persisted parameter ranges and values remain untouched.
extension WSSRainParameter {
    /// For identifiers.
    var key: String {
        switch self {
        case .density: return "density"
        case .speed: return "speed"
        case .slant: return "slant"
        case .length(let index): return "length\(index + 1)"
        case .width(let index): return "width\(index + 1)"
        }
    }
    var displayFractionDigits: Int {
        if case .width = self { return 2 }
        return 1
    }
}
