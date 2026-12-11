import SwiftUI

struct WSSImageRotationControls: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    let animation: WSSImageRotation?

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
                        }))
                if let animation {
                    Picker(
                        EditorText.imageRotationAxis.text,
                        selection: selection(animation, \.axis, .imageRotationAxis)
                    ) {
                        ForEach(WSSImageRotation.Axis.allCases, id: \.self) {
                            Text(verbatim: $0.rawValue.uppercased()).tag($0)
                        }
                    }
                    Picker(
                        EditorText.imageRotationMode.text,
                        selection: Binding(
                            get: { animation.mode },
                            set: { mode in
                                change(.imageRotationMode) {
                                    guard $0.mode != mode else { return }
                                    $0.mode = mode
                                    $0.halfRangeDegrees =
                                        mode == .pendulum ? WSSImageRotation.defaultHalfRange : nil
                                }
                            })
                    ) {
                        Text(EditorText.imageRotationContinuous.text).tag(
                            WSSImageRotation.Mode.continuous)
                        Text(EditorText.imageRotationPendulum.text).tag(
                            WSSImageRotation.Mode.pendulum)
                    }
                    field(
                        .imageRotationPeriod, animation.periodSeconds, WSSImageRotation.periodRange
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
                    field(
                        .imageRotationStartAngle, animation.startAngleDegrees,
                        WSSImageRotation.startAngleRange
                    ) {
                        $0.startAngleDegrees = $1
                    }
                    if let halfRange = animation.halfRangeDegrees {
                        field(.imageRotationHalfRange, halfRange, WSSImageRotation.halfRange) {
                            if $0.mode == .pendulum { $0.halfRangeDegrees = $1 }
                        }
                    }
                }
            }.wupsyPadding(.top, 6)
        }
        .accessibilityIdentifier("wss.image.animation")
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
        try? document.editImageRotation(layer, name: title) { value in
            guard var rotation = value else { return }
            apply(&rotation)
            value = rotation
        }
    }

    private func field(
        _ title: EditorText, _ value: Float, _ range: ClosedRange<Float>,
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
