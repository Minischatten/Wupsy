import SwiftUI

extension WSSColorGradient {
    /// A number of the inspector, in the unit it is shown in.
    enum Parameter: String, CaseIterable {
        case angle = "gradientAngle"
        case position = "gradientPosition"

        var title: String { WSSTextStrings.text(rawValue) }
        var help: String { WSSTextStrings.text(rawValue + "Help") }
        var unit: String { self == .angle ? "°" : "%" }
        var range: ClosedRange<Double> { self == .angle ? 0...360 : 0...100 }
        var standard: Double { value(in: .init()) }

        func value(in gradient: WSSColorGradient?) -> Double {
            let gradient = gradient ?? .init()
            return self == .angle
                ? gradient.angle : (gradient.position * 100).rounded(toDecimals: 9)
        }

        /// A gradient that was removed meanwhile stays away.
        func set(_ value: Double, in gradient: inout WSSColorGradient?) {
            switch self {
            case .angle: gradient?.angle = value
            case .position: gradient?.position = value / 100
            }
        }

        /// Slider positions become plain numbers.
        func rounded(_ value: Double) -> Double {
            min(
                max(value.rounded(toDecimals: self == .angle ? 0 : 1), range.lowerBound),
                range.upperBound)
        }
    }
}

/// One color, or a gradient of two that replaces it. Notes and text share it; the caller owns
/// the values, the numbers and the Undo steps.
struct WSSColorGradientControls<Number: View>: View {
    typealias Color = WSSColorGradient.Color
    let gradient: WSSColorGradient?
    let shownColor: Color
    let standardColor: Color
    let colorTitle: String
    let subject: WSSMaterialSubject
    let identifierPrefix: String
    let finishEditing: () -> Bool
    let perform: (() throws -> Void) -> Void
    let setColor: (Color) throws -> Void
    /// Changes the gradient in one Undo step of this name.
    let change: (String, (inout WSSColorGradient?) -> Void) throws -> Void
    @ViewBuilder let number: (WSSColorGradient.Parameter) -> Number

    private let standard = WSSColorGradient()
    private var resets: WSSResets { .init(finishEditing: finishEditing, perform: perform) }

    var body: some View {
        let active = gradient.flatMap { $0.enabled ? $0 : nil }
        if active == nil {
            well("color", colorTitle, shownColor, standard: standardColor, set: setColor)
        }
        Toggle(
            subject.gradient("gradient"),
            isOn: Binding(
                get: { gradient?.enabled == true },
                set: { enabled in
                    edit("gradient") {
                        // The first one starts with the color it replaces.
                        if $0 == nil { $0 = .init(replacing: shownColor) }
                        $0?.enabled = enabled
                    }
                })
        )
        .help(subject.gradient("gradientHelp"))
        .accessibilityHint(subject.gradient("gradientHelp"))
        .accessibilityIdentifier(identifierPrefix + "gradient")
        .wssReset(
            resets, subject.gradient("gradient"), identifierPrefix + "reset.gradient",
            isStandard: active == nil
        ) { try change(subject.gradient("gradient")) { $0?.enabled = false } }
        if let active {
            color(
                "gradientStart", active.start,
                standard: WSSColorGradient(replacing: shownColor).start
            ) { $0?.start = $1 }
            color("gradientEnd", active.end, standard: standard.end) { $0?.end = $1 }
            Button(subject.gradient("gradientSwap")) {
                edit("gradientSwap") {
                    guard var next = $0 else { return }
                    (next.start, next.end) = (next.end, next.start)
                    $0 = next
                }
            }
            .accessibilityIdentifier(identifierPrefix + "gradientSwap")
            VStack(alignment: .leading, spacing: 4) {
                Text(subject.gradient("gradientKind")).wupsyFont(.caption)
                Picker(
                    subject.gradient("gradientKind"),
                    selection: Binding(
                        get: { active.kind },
                        set: { kind in
                            guard kind != active.kind else { return }
                            edit("gradientKind") { $0?.kind = kind }
                        })
                ) {
                    ForEach(WSSColorGradient.Kind.allCases, id: \.self) {
                        Text(subject.gradient("gradientKind." + $0.rawValue)).tag($0)
                    }
                }
                .labelsHidden().frame(maxWidth: .infinity)
                .accessibilityIdentifier(identifierPrefix + "gradientKind")
                .wssReset(
                    resets, subject.gradient("gradientKind"),
                    identifierPrefix + "reset.gradientKind",
                    isStandard: active.kind == standard.kind
                ) { try change(subject.gradient("gradientKind")) { $0?.kind = standard.kind } }
            }
            if active.kind.usesAngle { number(.angle) }
            number(.position)
        }
    }

    private func color(
        _ key: String, _ value: Color, standard: Color,
        set: @escaping (inout WSSColorGradient?, Color) -> Void
    ) -> some View {
        let title = subject.gradient(key)
        return well(key, title, value, standard: standard) { color in
            try change(title) { set(&$0, color) }
        }
    }

    private func well(
        _ key: String, _ title: String, _ value: Color, standard: Color,
        set: @escaping (Color) throws -> Void
    ) -> some View {
        HStack {
            Text(title).wupsyFont(.caption)
            Spacer()
            WSSNativeSDRColorWell(color: value, title: title) { color in
                perform { try set(color) }
            }.wupsyControlFrame(width: 50, height: 24)
                .wssFieldReset(
                    resets, title, identifierPrefix + "reset." + key,
                    isStandard: value == standard
                ) { try set(standard) }
        }
    }

    private func edit(_ key: String, _ body: (inout WSSColorGradient?) -> Void) {
        perform {
            guard finishEditing() else { return }
            try change(subject.gradient(key), body)
        }
    }
}

extension WSSEditorDocument {
    func setMusicNotesGradient(
        _ parameter: WSSColorGradient.Parameter, value: Double, layer id: WSSLayerID
    ) throws {
        guard parameter.range.contains(value) else {
            throw WSSDocumentError.invalid("musicNotes.gradient")
        }
        let drag =
            musicNotesGradientDrag.map { $0.layer == id && $0.parameter == parameter } == true
        guard permitsStructureEditing, drag || finishParameterInteractions(),
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            var layer = musicNotesLayer(id), layer.gradient != nil,
            parameter.value(in: layer.gradient) != value
        else { return }
        parameter.set(value, in: &layer.gradient)
        var model = state.workingModel
        model.layers[index].content = .musicNotes(layer)
        try mutate(model, name: parameter.title, undo: !drag)
    }

    func beginMusicNotesGradient(
        _ parameter: WSSColorGradient.Parameter, layer id: WSSLayerID
    ) -> Bool {
        guard permitsStructureEditing, finishEditing(), musicNotesLayer(id)?.gradient != nil
        else { return false }
        musicNotesGradientDrag = (id, parameter, state.workingModel)
        return true
    }

    /// One Undo step for the whole slider drag.
    func endMusicNotesGradient() {
        guard let drag = musicNotesGradientDrag else { return }
        musicNotesGradientDrag = nil
        guard drag.original != state.workingModel else { return }
        registerModelUndo(drag.original, name: drag.parameter.title)
        objectWillChange.send()
    }
}
