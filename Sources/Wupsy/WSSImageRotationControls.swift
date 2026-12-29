import SwiftUI

struct WSSImageRotationControls: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    let animation: WSSImageRotation?

    private let standard = WSSImageRotation()
    private var resets: WSSResets {
        .init(finishEditing: document.finishEditing, perform: { try? $0() })
    }

    var body: some View {
        WSSInputDisclosureGroup(title: EditorText.imageAnimation.text, fullWidthHeader: true) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(
                    EditorText.imageRotationEnabled.text,
                    isOn: Binding(
                        get: { animation != nil },
                        set: { enabled in
                            guard document.finishEditing() else { return }
                            try? document.editImageRotation(layer, name: .imageRotationEnabled) {
                                if enabled {
                                    if $0 == nil { $0 = WSSImageRotation() }
                                } else {
                                    $0 = nil
                                }
                            }
                        })
                )
                .accessibilityIdentifier("wss.image.animation")
                if let animation {
                    Picker(
                        EditorText.imageRotationAxis.text,
                        selection: selection(animation, \.axis, .imageRotationAxis)
                    ) {
                        ForEach(WSSImageRotation.Axis.allCases, id: \.self) {
                            Text(verbatim: $0.rawValue.uppercased()).tag($0)
                        }
                    }
                    .wssReset(
                        resets, EditorText.imageRotationAxis.text, "wss.image.rotation.reset.axis",
                        isStandard: animation.axis == standard.axis
                    ) { try restore(.imageRotationAxis) { $0.axis = standard.axis } }
                    Picker(
                        EditorText.imageRotationMode.text,
                        selection: Binding(
                            get: { animation.mode },
                            set: { mode in
                                change(.imageRotationMode) { $0.choose(mode) }
                            })
                    ) {
                        Text(EditorText.imageRotationContinuous.text).tag(
                            WSSImageRotation.Mode.continuous)
                        Text(EditorText.imageRotationPendulum.text).tag(
                            WSSImageRotation.Mode.pendulum)
                    }
                    .wssReset(
                        resets, EditorText.imageRotationMode.text, "wss.image.rotation.reset.mode",
                        isStandard: animation.mode == standard.mode
                    ) { try restore(.imageRotationMode) { $0.choose(standard.mode) } }
                    field(
                        .imageRotationPeriod, animation.periodSeconds,
                        WSSImageRotation.periodRange, standard: standard.periodSeconds
                    ) {
                        $0.periodSeconds = $1
                    }
                    Picker(
                        EditorText.imageRotationDirection.text,
                        selection: selection(animation, \.direction, .imageRotationDirection)
                    ) {
                        Text(EditorText.imageRotationPositive.text).tag(
                            WSSImageRotation.Direction.positive)
                        Text(EditorText.imageRotationNegative.text).tag(
                            WSSImageRotation.Direction.negative)
                    }
                    .wssReset(
                        resets, EditorText.imageRotationDirection.text,
                        "wss.image.rotation.reset.direction",
                        isStandard: animation.direction == standard.direction
                    ) { try restore(.imageRotationDirection) { $0.direction = standard.direction } }
                    field(
                        .imageRotationStartAngle, animation.startAngleDegrees,
                        WSSImageRotation.startAngleRange, standard: standard.startAngleDegrees
                    ) {
                        $0.startAngleDegrees = $1
                    }
                    if let halfRange = animation.halfRangeDegrees {
                        field(
                            .imageRotationHalfRange, halfRange, WSSImageRotation.halfRange,
                            standard: WSSImageRotation.defaultHalfRange
                        ) {
                            if $0.mode == .pendulum { $0.halfRangeDegrees = $1 }
                        }
                    }
                    WSSEffectResetButton(
                        identifier: "image.rotation", keeps: .rotation, perform: resets.perform
                    ) {
                        try document.resetImageRotation(layer)
                    }
                }
            }.wupsyPadding(.top, 6)
        }
    }

    private func selection<Value>(
        _ animation: WSSImageRotation, _ key: WritableKeyPath<WSSImageRotation, Value>,
        _ title: EditorText
    ) -> Binding<Value> {
        Binding(
            get: { animation[keyPath: key] },
            set: { value in
                change(title) { $0[keyPath: key] = value }
            })
    }

    private func change(_ title: EditorText, _ apply: (inout WSSImageRotation) -> Void) {
        guard document.finishEditing() else { return }
        try? restore(title, apply)
    }

    private func restore(
        _ title: EditorText, _ apply: (inout WSSImageRotation) -> Void
    ) throws {
        try document.editImageRotation(layer, name: title) { value in
            guard var rotation = value else { return }
            apply(&rotation)
            value = rotation
        }
    }

    private func field(
        _ title: EditorText, _ value: Float, _ range: ClosedRange<Float>,
        standard: Float,
        apply: @escaping (inout WSSImageRotation, Float) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.text).wupsyFont(.caption).foregroundStyle(.secondary)
            WSSParameterTextField(
                value: value, range: range, title: title.text, maximumFractionDigits: 2
            ) {
                newValue in
                guard document.finishParameterInteractions() else { return }
                try document.editImageRotation(layer, name: title) { value in
                    guard var rotation = value else { return }
                    apply(&rotation, newValue)
                    value = rotation
                }
            }
            .wssFieldReset(
                resets, title.text, "wss.image.rotation.reset." + title.rawValue,
                isStandard: value == standard
            ) { try restore(title) { apply(&$0, standard) } }
        }
    }
}

extension WSSEditorDocument {
    func editImageRotation(
        _ layer: WSSLayerID, name: EditorText, _ edit: (inout WSSImageRotation?) -> Void
    ) throws {
        guard let index = identity.layers.firstIndex(where: { $0.id == layer }),
            case .image(var image) = state.workingModel.layers[index].content
        else { return }
        edit(&image.animation)
        var model = state.workingModel
        model.layers[index].content = .image(image)
        try mutate(model, name: name.text)
    }
}
