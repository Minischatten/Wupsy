import AppKit
import SwiftUI

struct WSSMilkyWayParameterControls: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    @State private var error: String?
    @State private var colorEnd: Task<Void, Never>?
    private var standard: WSSMilkyWay {
        WSSStarfieldConfiguration.standard(canvas: document.state.workingModel.canvas).milkyWay
    }
    private var resets: WSSResets {
        .init(finishEditing: document.finishEditing, perform: perform)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            Text(WSSStarfieldText.text("milkyWay.title")).wupsyFont(.headline)
            if let m = document.starfieldLayer(layer)?.starfield.milkyWay {
                Toggle(
                    WSSStarfieldText.text("milkyWay.enabled"),
                    isOn: Binding(
                        get: { m.enabled },
                        set: { enabled in
                            perform {
                                try document.changeStarfield(
                                    layer, name: WSSStarfieldText.text("milkyWay.enabled")
                                ) { $0.starfield.milkyWay.enabled = enabled }
                            }
                        })
                )
                .wssReset(
                    resets, WSSStarfieldText.text("milkyWay.enabled"),
                    "wss.starfield.reset.milkyWay.enabled",
                    isStandard: m.enabled == standard.enabled
                ) {
                    let enabled = standard.enabled
                    try document.changeStarfield(
                        layer, name: WSSStarfieldText.text("milkyWay.enabled")
                    ) { $0.starfield.milkyWay.enabled = enabled }
                }
                ColorPicker(
                    WSSStarfieldText.text("milkyWay.color"),
                    selection: Binding(
                        get: {
                            Color(
                                nsColor: WSSTrailColorAdapter.system(
                                    .init(r: Float(m.red), g: Float(m.green), b: Float(m.blue))))
                        },
                        set: { color in
                            guard let rgb = WSSTrailColorAdapter.linear(NSColor(color)) else {
                                return
                            }
                            if document.starfieldColorDrag?.0 != layer
                                || document.starfieldColorRole != .milkyWay
                            {
                                document.beginStarfieldColorInteraction(layer, role: .milkyWay)
                            }
                            perform {
                                try document.setStarfieldColor(
                                    rgb, layer: layer, role: .milkyWay, undo: false)
                            }
                            colorEnd?.cancel()
                            colorEnd = Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(400))
                                guard !Task.isCancelled else { return }
                                document.endStarfieldColorInteraction()
                            }
                        }), supportsOpacity: false
                )
                .wssColorClipboard(
                    .init(space: .linearSRGB, red: m.red, green: m.green, blue: m.blue)
                ) { color in
                    perform {
                        try document.pasteStarfieldColor(color, layer: layer, role: .milkyWay)
                    }
                }
                .wssReset(
                    resets, WSSStarfieldText.text("milkyWay.color"),
                    "wss.starfield.reset.milkyWay.color",
                    isStandard: m.red == standard.red && m.green == standard.green
                        && m.blue == standard.blue
                ) {
                    try document.pasteStarfieldColor(
                        .init(
                            space: .linearSRGB, red: standard.red, green: standard.green,
                            blue: standard.blue), layer: layer, role: .milkyWay)
                }
                ForEach(WSSMilkyWayParameter.allCases, id: \.self) { parameter in
                    if parameter == .seed {
                        WSSSeedField(
                            seed: m.seed, title: parameter.title,
                            rollHelp: WSSSeedText.rollMilkyWay,
                            commit: {
                                try document.setMilkyWay(.seed, value: Double($0), layer: layer)
                            },
                            roll: { perform { try document.rerollMilkyWaySeed(layer) } },
                            invalid: { WSSSceneError.invalid("milky way parameter") },
                            rollIdentifier: "wss.seed.roll.milkyWay")
                    } else {
                        HStack {
                            Text(parameter.title).wupsyFont(.caption)
                            Spacer()
                            WSSParameterTextField(
                                value: Float(parameter.value(m)),
                                range: Float(
                                    parameter.range.lowerBound)...Float(parameter.range.upperBound),
                                title: parameter.title, maximumFractionDigits: 3,
                                exactValue: parameter.value(m), exactRange: parameter.range,
                                commitExact: {
                                    try document.setMilkyWay(parameter, value: $0, layer: layer)
                                },
                                commit: {
                                    try document.setMilkyWay(
                                        parameter, value: Double($0), layer: layer)
                                }
                            ).wupsyControlFrame(width: 110)
                                .wssFieldReset(
                                    resets, parameter.title,
                                    "wss.starfield.reset.milkyWay." + parameter.rawValue,
                                    isStandard: parameter.value(m) == parameter.value(standard)
                                ) {
                                    try document.setMilkyWay(
                                        parameter, value: parameter.value(standard), layer: layer)
                                }
                        }
                    }
                }
                Text(WSSStarfieldText.text("milkyWay.help")).wupsyFont(.caption).foregroundStyle(
                    .secondary)
            }
            if let error { Text(error).wupsyFont(.caption).foregroundStyle(.red) }
        }
        .onDisappear {
            colorEnd?.cancel()
            document.endStarfieldColorInteraction()
        }
        .onChange(of: layer) { _, _ in
            colorEnd?.cancel()
            document.endStarfieldColorInteraction()
            error = nil
        }
        .disabled(document.interactionLocked)
    }
    private func perform(_ change: () throws -> Void) {
        do {
            try change()
            error = nil
        } catch { self.error = EditorErrorPresentation.message(error) }
    }
}
extension WSSEditorDocument {
    func setMilkyWay(_ parameter: WSSMilkyWayParameter, value: Double, layer: WSSLayerID) throws {
        try changeStarfield(layer, name: parameter.title) {
            try parameter.apply(value, to: &$0.starfield.milkyWay)
        }
    }
}
