import AppKit
import SwiftUI

struct WSSTrailParameterControls: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    @State private var error: String?
    @State private var colorEnd: Task<Void, Never>?
    @State private var activeColor: Int?
    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            error = nil
        } catch { self.error = EditorErrorPresentation.message(error) }
    }
    private var standard: WSSTrailConfiguration {
        .standard(canvas: document.state.workingModel.canvas)
    }
    private var resets: WSSResets {
        .init(finishEditing: document.finishEditing, perform: perform)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(EditorText.effectTrail.text).wupsyFont(.headline)
            if let configuration = document.trailLayer(layer) {
                if configuration.colorMode == .ageGradient && configuration.colors.count == 2 {
                    ForEach(0..<2, id: \.self) { index in
                        let fresh = standard.colors[index]
                        ColorPicker(
                            index == 0 ? EditorText.trailColor1.text : EditorText.trailColor2.text,
                            selection: Binding(
                                get: {
                                    Color(
                                        nsColor: WSSTrailColorAdapter.system(
                                            configuration.colors[index]))
                                },
                                set: { color in
                                    guard let linear = WSSTrailColorAdapter.linear(NSColor(color))
                                    else { return }
                                    if activeColor != index || document.trailDrag?.0 != layer {
                                        document.beginTrailInteraction(
                                            layer,
                                            name: index == 0
                                                ? EditorText.trailColor1.text
                                                : EditorText.trailColor2.text)
                                        activeColor = index
                                    }
                                    perform {
                                        try document.setTrailColor(
                                            linear, index: index, layer: layer, undo: false)
                                    }
                                    colorEnd?.cancel()
                                    colorEnd = Task { @MainActor in
                                        try? await Task.sleep(for: .milliseconds(400))
                                        guard !Task.isCancelled else { return }
                                        document.endTrailInteraction()
                                        activeColor = nil
                                    }
                                }), supportsOpacity: false
                        )
                        .wssColorClipboard(.init(configuration.colors[index])) { color in
                            guard document.finishParameterInteractions() else { return }
                            perform {
                                try document.setTrailColor(
                                    color.linearColor, index: index, layer: layer)
                            }
                        }
                        .wssReset(
                            resets,
                            index == 0 ? EditorText.trailColor1.text : EditorText.trailColor2.text,
                            "wss.trail.reset.color\(index + 1)",
                            isStandard: configuration.colors[index] == fresh
                        ) {
                            guard document.finishParameterInteractions() else { return }
                            try document.setTrailColor(fresh, index: index, layer: layer)
                        }
                    }
                } else {
                    Text(EditorText.trailLegacy.text).wupsyFont(.caption)
                    Button(EditorText.trailConvert.text) {
                        perform { try document.convertTrailColors(layer) }
                    }
                }
                ForEach(WSSTrailParameter.allCases, id: \.self) { parameter in
                    VStack(alignment: .leading, spacing: 4) {
                        if parameter == .curveSmoothing {
                            Text(EditorText.trailCurveHelp.text).wupsyFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(parameter.title).wupsyFont(.caption).foregroundStyle(.secondary)
                        if let value = parameter.value(configuration) {
                            let range = parameter.slider(canvas: document.state.workingModel)
                            let digits = parameter == .length ? 1 : 2
                            HStack {
                                Slider(
                                    value: Binding(
                                        get: {
                                            Double(
                                                min(range.upperBound, max(range.lowerBound, value)))
                                        },
                                        set: { newValue in
                                            perform {
                                                try document.setTrail(
                                                    parameter, value: Float(newValue), layer: layer,
                                                    undo: document.trailDrag == nil)
                                            }
                                        }), in: Double(range.lowerBound)...Double(range.upperBound),
                                    onEditingChanged: { active in
                                        colorEnd?.cancel()
                                        activeColor = nil
                                        if active {
                                            document.beginTrailInteraction(
                                                layer, name: parameter.title)
                                        } else {
                                            document.endTrailInteraction()
                                        }
                                    }
                                ).accessibilityLabel(parameter.title)
                                    .wssSliderValue(Double(value), digits: digits)
                                WSSParameterTextField(
                                    value: value, range: parameter.range, title: parameter.title,
                                    maximumFractionDigits: digits,
                                    exactValue: parameter == .lifetime
                                        ? configuration.lifetime : nil,
                                    exactRange: parameter == .lifetime
                                        ? Double.leastNonzeroMagnitude...10 : nil,
                                    commitExact: parameter == .lifetime
                                        ? { try document.setTrailLifetime($0, layer: layer) } : nil
                                ) {
                                    try document.setTrail(parameter, value: $0, layer: layer)
                                }.wupsyControlFrame(width: 85)
                                    .wssFieldReset(
                                        resets, parameter.title,
                                        "wss.trail.reset.\(parameter)",
                                        isStandard: parameter == .lifetime
                                            ? configuration.lifetime == standard.lifetime
                                            : value == parameter.value(standard)
                                    ) {
                                        if parameter == .lifetime {
                                            try document.setTrailLifetime(
                                                standard.lifetime, layer: layer)
                                        } else if let value = parameter.value(standard) {
                                            try document.setTrail(
                                                parameter, value: value, layer: layer)
                                        }
                                    }
                            }
                        } else {
                            Text(EditorText.trailUnlimited.text).wupsyFont(.caption)
                            Button(EditorText.trailLimit.text) {
                                perform {
                                    if let length = standard.maxLength {
                                        try document.setTrail(.length, value: length, layer: layer)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if let configuration = document.trailLayer(layer), configuration.usesSeed {
                WSSSeedField(
                    seed: configuration.seed, title: WSSSeedText.title,
                    rollHelp: WSSSeedText.roll,
                    commit: { value in
                        try document.changeTrail(layer, name: WSSSeedText.title) {
                            $0.seed = value
                        }
                    },
                    roll: { perform { try document.rerollTrailSeed(layer) } },
                    invalid: { WSSTrailAuthoringError.invalid })
            }
            Text(EditorText.trailPreviewHelp.text).wupsyFont(.caption).foregroundStyle(.secondary)
            WSSEffectResetButton(identifier: "trail", perform: perform) {
                try document.resetEffect(layer)
            }
            if let error { Text(error).wupsyFont(.caption).foregroundStyle(.red) }
        }.disabled(document.interactionLocked)
            .onDisappear {
                colorEnd?.cancel()
                document.endTrailInteraction()
            }
    }
}
