import SwiftUI

struct WSSTextParameterControls: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    /// Opens the groups for the surface and the relief at the start.
    var expandsGroups = false
    @State private var error: Error?
    /// Why the last input was refused, and the layer it was refused for. Any change ends it.
    @State private var refusedInput: (error: Error, value: WSSTextLayer)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(WSSTextStrings.title).wupsyFont(.headline)
            if let value = document.textLayer(layer) {
                entry(value)
                WSSTextFontPicker(document: document, layer: layer, perform: perform)
                notices(value)
                number(.size, value)
                setting(value)
                arrangement(value)
                if value.usesSeed { seed(value.motion.seed) }
                if value.motion.arrangement != .path { gentleMotion(value) }
                WSSTextColorControls(
                    document: document, layer: layer, perform: perform, refused: refuse)
                WSSMusicNotesSurfaceControls(
                    document: document, layer: layer, surface: value.surface,
                    initiallyExpanded: expandsGroups
                )
                .id(layer)
                WSSMusicNotesReliefControls(
                    document: document, layer: layer, initiallyExpanded: expandsGroups
                )
                .id(layer)
                Button(WSSEffectReset.title) { perform { try document.requestTextReset(layer) } }
                    .help(WSSTextStrings.text("resetHelp"))
                    .accessibilityHint(WSSTextStrings.text("resetHelp"))
                    .accessibilityIdentifier("wss.text.reset")
                if let error { refusal(error) }
            }
        }
        .disabled(!document.permitsStructureEditing)
    }

    // MARK: Text

    @ViewBuilder private func entry(_ value: WSSTextLayer) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(WSSTextStrings.text("string")).wupsyFont(.caption)
            WSSTextEntry(document: document, layer: layer, string: value.text.string) { failure in
                if let failure, let current = document.textLayer(layer) {
                    refusedInput = (failure, current)
                } else if refusedInput != nil {
                    refusedInput = nil
                }
            }
            .wupsyControlFrame(height: 76)
            if let refusedInput, refusedInput.value == value {
                refusal(refusedInput.error)
                    .accessibilityIdentifier("wss.text.refused")
            }
            if value.text.string.allSatisfy(\.isWhitespace) {
                message(WSSTextStrings.text("empty"))
            } else if value.motion.arrangement == .path, value.text.string.contains("\n") {
                message(WSSTextStrings.text("pathOneLine"))
            }
        }
    }

    /// What macOS or the memory budget changed. The scene keeps what was chosen.
    @ViewBuilder private func notices(_ value: WSSTextLayer) -> some View {
        let report = WSSTextSet.of(.init(value, device: nil)).report
        if let substitute = report.substitute {
            message(
                format(
                    "substitute", value.text.font.family + " " + value.text.font.style,
                    WSSTextFont.displayName(substitute)), .orange)
        }
        if !report.borrowed.isEmpty {
            let characters = report.borrowed.keys.sorted().map { report.borrowed[$0]! }.joined()
            message(
                format(
                    "borrowed", spaced(characters),
                    report.borrowed.keys.map(WSSTextFont.displayName).sorted().joined(
                        separator: ", ")))
        }
        if !report.undrawn.isEmpty {
            message(format("undrawn", spaced(report.undrawn)), .orange)
        }
        if document.showsReducedText { message(WSSTextStrings.text("reduced"), .orange) }
    }

    private func spaced(_ characters: String) -> String {
        characters.prefix(12).map(String.init).joined(separator: " ")
            + (characters.count > 12 ? " …" : "")
    }

    private func format(_ key: String, _ arguments: String...) -> String {
        String(format: WSSTextStrings.text(key), locale: .current, arguments: arguments)
    }

    @ViewBuilder private func setting(_ value: WSSTextLayer) -> some View {
        let arrangement = value.motion.arrangement
        if arrangement == .block || arrangement == .copies {
            picker("alignment", WSSTextLayer.Alignment.allCases, value.text.alignment) {
                $0.text.alignment = $1
            }
            .pickerStyle(.segmented)
            number(.lineSpacing, value)
        }
        if arrangement != .characters {
            number(.tracking, value)
            toggle("ligatures", value.text.ligatures) { $0.text.ligatures = $1 }
        }
    }

    // MARK: Arrangement and motion

    @ViewBuilder private func arrangement(_ value: WSSTextLayer) -> some View {
        let arrangement = value.motion.arrangement
        VStack(alignment: .leading, spacing: 4) {
            Text(WSSTextStrings.text("arrangement")).wupsyFont(.caption)
            Picker(
                WSSTextStrings.text("arrangement"),
                selection: Binding(
                    get: { document.textLayer(layer)?.motion.arrangement ?? arrangement },
                    set: { next in
                        perform { try document.requestTextArrangement(next, layer) }
                    })
            ) {
                ForEach(WSSTextLayer.Arrangement.allCases, id: \.self) {
                    Text(WSSTextStrings.text("arrangement." + $0.rawValue)).tag($0)
                }
            }
            .labelsHidden().frame(maxWidth: .infinity)
            .accessibilityIdentifier("wss.text.arrangement")
            message(WSSTextStrings.text("arrangement." + arrangement.rawValue + ".hint"))
        }
        switch arrangement {
        case .block:
            number(.positionX, value)
            number(.positionY, value)
            number(.rotation, value)
        case .copies, .characters:
            number(.count, value, title: WSSTextStrings.text("count." + arrangement.rawValue))
            WSSDirectionGrid(
                angle: Double(value.motion.direction),
                currentTitle: WSSTextParameter.direction.title,
                identifierPrefix: "wss.text.direction."
            ) { arrow in
                perform {
                    guard document.finishEditing() else { return }
                    try document.setText(.direction, value: Double(arrow.rawValue), layer: layer)
                }
            }
            number(.direction, value)
            number(.speed, value)
        case .path:
            WSSPathControls(
                document: document, layer: layer, value: value, perform: perform
            ) { EmptyView() }
            picker("letters", WSSTextLayer.Motion.Letters.allCases, value.motion.letters) {
                $0.motion.letters = $1
            }
            number(.position, value)
            number(.speed, value)
            WSSPerspectiveControls(
                document: document, perspective: value.perspective ?? .init(),
                unavailable: value.supportsPerspective
                    ? nil
                    : WSSMusicNotesText.text(
                        value.usesActivePath ? "perspectiveClosed" : "perspectiveNeedsPath"),
                identifier: "wss.text.perspective", perform: perform, refused: refuse,
                change: { name, change in
                    try document.changeText(layer, name: name) {
                        var perspective = $0.perspective ?? .init()
                        change(&perspective)
                        $0.perspective = perspective
                    }
                },
                extra: { EmptyView() })
        }
    }

    @ViewBuilder private func gentleMotion(_ value: WSSTextLayer) -> some View {
        let motion = value.motion
        Text(WSSMusicNotesText.text("gentleMotion")).wupsyFont(.headline)
        toggle("hover", motion.hover != nil) { $0.motion.hover = $1 ? .hovering : nil }
        if motion.hover != nil {
            number(.hoverStrength, value)
            number(.hoverFrequency, value)
        }
        toggle("rocking", motion.rocking != nil) { $0.motion.rocking = $1 ? .rocking : nil }
        if motion.rocking != nil {
            number(.rockingStrength, value)
            number(.rockingFrequency, value)
        }
        toggle("spin", motion.spin != nil) { $0.motion.spin = $1 ? .init() : nil }
        if let spin = motion.spin {
            shared("spinAxis", WSSMusicNotesLayer.SpinAxis.allCases, spin.axis) {
                $0.motion.spin?.axis = $1
            }
            number(.spinPeriod, value)
            shared("spinDirection", WSSMusicNotesLayer.SpinDirection.allCases, spin.direction) {
                $0.motion.spin?.direction = $1
            }
        }
    }

    private func seed(_ seed: UInt32) -> some View {
        WSSSeedField(
            seed: seed, title: WSSSeedText.title, rollHelp: WSSSeedText.roll,
            commit: { value in
                try document.changeText(layer, name: WSSSeedText.title) { $0.motion.seed = value }
            },
            roll: { perform { try document.rerollTextSeed(layer) } },
            invalid: { WSSDocumentError.invalid("text seed must be an unsigned 32-bit integer") })
    }

    // MARK: Rows

    private func number(
        _ parameter: WSSTextParameter, _ value: WSSTextLayer, title: String? = nil
    ) -> some View {
        WSSTextNumber(
            document: document, layer: layer, parameter: parameter, value: value, title: title,
            perform: perform, refused: refuse)
    }

    private func toggle(
        _ key: String, _ value: Bool, set: @escaping (inout WSSTextLayer, Bool) -> Void
    ) -> some View {
        Toggle(WSSTextStrings.text(key), isOn: binding(key, value, set))
            .accessibilityIdentifier("wss.text." + key)
    }

    private func picker<T: RawRepresentable & Hashable>(
        _ key: String, _ options: [T], _ value: T, set: @escaping (inout WSSTextLayer, T) -> Void
    ) -> some View where T.RawValue == String {
        VStack(alignment: .leading, spacing: 4) {
            Text(WSSTextStrings.text(key)).wupsyFont(.caption)
            Picker(WSSTextStrings.text(key), selection: binding(key, value, set)) {
                ForEach(options, id: \.self) {
                    Text(WSSTextStrings.text(key + "." + $0.rawValue)).tag($0)
                }
            }
            .labelsHidden().frame(maxWidth: .infinity)
            .accessibilityIdentifier("wss.text." + key)
        }
    }

    /// A choice named like that of a single note.
    private func shared<T: RawRepresentable & Hashable>(
        _ key: String, _ options: [T], _ value: T, set: @escaping (inout WSSTextLayer, T) -> Void
    ) -> some View where T.RawValue == String {
        Picker(WSSMusicNotesText.text(key), selection: binding(key, value, set)) {
            ForEach(options, id: \.self) { Text(WSSMusicNotesText.text($0.rawValue)).tag($0) }
        }
        .accessibilityLabel(WSSMusicNotesText.text(key))
        .accessibilityIdentifier("wss.text." + key)
    }

    private func binding<T: Equatable>(
        _ key: String, _ value: T, _ set: @escaping (inout WSSTextLayer, T) -> Void
    ) -> Binding<T> {
        Binding(
            get: { value },
            set: { next in
                guard next != value else { return }
                perform {
                    guard document.finishEditing() else { return }
                    try document.changeText(layer, name: WSSTextStrings.text(key)) {
                        set(&$0, next)
                    }
                }
            })
    }

    private func message(_ text: String, _ color: Color = .secondary) -> some View {
        Text(text).wupsyFont(.caption).foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func refusal(_ error: Error) -> some View {
        WSSRefusalText(error: error).fixedSize(horizontal: false, vertical: true)
    }

    private func refuse(_ error: Error) { self.error = error }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            if error != nil { error = nil }
        } catch { refuse(error) }
    }
}

extension WSSTextLayer {
    /// Places and choices that depend on chance.
    var usesSeed: Bool { motion.arrangement == .copies || motion.arrangement == .characters }
}

/// A number of a text layer with its reset button. A value the memory budget refuses goes
/// back to the one before and shows why, so no field keeps the editor locked.
struct WSSTextNumber: View {
    let document: WSSEditorDocument
    let layer: WSSLayerID
    let parameter: WSSTextParameter
    let value: WSSTextLayer
    var title: String? = nil
    let perform: (() throws -> Void) -> Void
    let refused: (Error) -> Void

    var body: some View {
        WSSResettableNumber(
            title: title ?? parameter.title, help: parameter.help, unit: parameter.unit,
            range: parameter.range, value: parameter.value(in: value),
            standard: parameter.standard(for: value, canvas: document.state.workingModel.canvas),
            hasSlider: parameter.hasSlider, identifier: ("wss.text.", parameter.rawValue),
            rounded: parameter.rounded,
            set: { next in
                try document.setText(parameter, value: next, layer: layer)
            },
            begin: {
                document.finishEditing()
                    && document.beginTextChange(
                        layer, key: parameter.rawValue, name: parameter.title)
            },
            end: {
                if document.textDrag?.key == parameter.rawValue { document.endTextChange() }
            },
            finishEditing: document.finishEditing, perform: perform, refused: refused
        )
        .id(parameter)
    }
}

/// One color or a gradient of two, and the opacity.
struct WSSTextColorControls: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    let perform: (() throws -> Void) -> Void
    let refused: (Error) -> Void

    var body: some View {
        if let value = document.textLayer(layer) {
            Text(WSSTextStrings.text("colorSection")).wupsyFont(.headline)
            let gradient = value.gradient.flatMap { $0.enabled ? $0 : nil }
            if gradient == nil {
                color("color", value.text.color) { $0.text.color = $1 }
            }
            Toggle(
                WSSTextStrings.text("gradient"),
                isOn: Binding(
                    get: { document.textLayer(layer)?.gradient?.enabled == true },
                    set: { enabled in
                        change("gradient") {
                            var next =
                                $0.gradient
                                ?? {
                                    var fresh = WSSColorGradient()
                                    fresh.start = $0
                                    return fresh
                                }($0.text.color)
                            next.enabled = enabled
                            $0.gradient = next
                        }
                    })
            )
            .help(WSSTextStrings.text("gradientHelp"))
            .accessibilityHint(WSSTextStrings.text("gradientHelp"))
            .accessibilityIdentifier("wss.text.gradient")
            if let gradient {
                color("gradientStart", gradient.start) { $0.gradient?.start = $1 }
                color("gradientEnd", gradient.end) { $0.gradient?.end = $1 }
                Button(WSSTextStrings.text("gradientSwap")) {
                    change("gradientSwap") {
                        guard var next = $0.gradient else { return }
                        (next.start, next.end) = (next.end, next.start)
                        $0.gradient = next
                    }
                }
                .accessibilityIdentifier("wss.text.gradientSwap")
                VStack(alignment: .leading, spacing: 4) {
                    Text(WSSTextStrings.text("gradientKind")).wupsyFont(.caption)
                    Picker(
                        WSSTextStrings.text("gradientKind"),
                        selection: Binding(
                            get: { gradient.kind },
                            set: { kind in
                                guard kind != gradient.kind else { return }
                                change("gradientKind") { $0.gradient?.kind = kind }
                            })
                    ) {
                        ForEach(WSSColorGradient.Kind.allCases, id: \.self) {
                            Text(WSSTextStrings.text("gradientKind." + $0.rawValue)).tag($0)
                        }
                    }
                    .labelsHidden().frame(maxWidth: .infinity)
                    .accessibilityIdentifier("wss.text.gradientKind")
                }
                if gradient.kind.usesAngle { number(.gradientAngle, value) }
                number(.gradientPosition, value)
                WSSTextAreaPicker(
                    document: document, layer: layer, use: .gradient, perform: perform)
            }
            number(.opacity, value)
        }
    }

    private func number(_ parameter: WSSTextParameter, _ value: WSSTextLayer) -> some View {
        WSSTextNumber(
            document: document, layer: layer, parameter: parameter, value: value,
            perform: perform, refused: refused)
    }

    private func color(
        _ key: String, _ value: WSSFogConfiguration.Color,
        set: @escaping (inout WSSTextLayer, WSSFogConfiguration.Color) -> Void
    ) -> some View {
        let title = WSSTextStrings.text(key)
        return HStack {
            Text(title).wupsyFont(.caption)
            Spacer()
            WSSNativeSDRColorWell(color: value, title: title) { color in
                perform { try document.changeText(layer, name: title) { set(&$0, color) } }
            }.wupsyControlFrame(width: 50, height: 24)
        }
    }

    private func change(_ key: String, _ change: @escaping (inout WSSTextLayer) -> Void) {
        perform {
            guard document.finishEditing() else { return }
            try document.changeText(layer, name: WSSTextStrings.text(key), change: change)
        }
    }
}

/// Whether an image, a pattern or a gradient belongs to each character or continues over the
/// whole text. Characters that move on their own always have their own.
struct WSSTextAreaPicker: View {
    enum Use: String {
        case surface, pattern, gradient

        func area(in layer: WSSTextLayer) -> WSSTextLayer.Area {
            switch self {
            case .surface: layer.surfaceArea
            case .pattern: layer.relief?.patternArea ?? .character
            case .gradient: layer.gradientArea
            }
        }
        func set(_ area: WSSTextLayer.Area, in layer: inout WSSTextLayer) {
            switch self {
            case .surface: layer.surfaceArea = area
            case .pattern: layer.relief?.patternArea = area
            case .gradient: layer.gradientArea = area
            }
        }
    }
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    let use: Use
    let perform: (() throws -> Void) -> Void

    var body: some View {
        if let value = document.textLayer(layer), value.motion.arrangement != .characters {
            let title = WSSTextStrings.text("area." + use.rawValue)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).wupsyFont(.caption)
                Picker(
                    title,
                    selection: Binding(
                        get: { use.area(in: value) },
                        set: { area in
                            guard area != use.area(in: value) else { return }
                            perform {
                                guard document.finishEditing() else { return }
                                try document.changeText(layer, name: title) {
                                    use.set(area, in: &$0)
                                }
                            }
                        })
                ) {
                    Text(WSSTextStrings.text("area.character")).tag(WSSTextLayer.Area.character)
                    Text(WSSTextStrings.text("area.text")).tag(WSSTextLayer.Area.text)
                }
                .labelsHidden().frame(maxWidth: .infinity)
                .help(WSSTextStrings.text("areaHelp"))
                .accessibilityHint(WSSTextStrings.text("areaHelp"))
                .accessibilityIdentifier("wss.text.area." + use.rawValue)
            }
        }
    }
}

/// The edge follows the strokes of the font until a width is chosen.
struct WSSTextEdgeWidth: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    let perform: (() throws -> Void) -> Void

    var body: some View {
        if let value = document.textLayer(layer), let relief = value.relief {
            Toggle(
                WSSTextStrings.text("edgeAutomatic"),
                isOn: Binding(
                    get: { document.textLayer(layer)?.relief?.width == nil },
                    set: { automatic in
                        perform {
                            guard document.finishEditing() else { return }
                            // The own width starts with the one in use, so nothing jumps.
                            let stroke = WSSTextStrokes.ready(.init(value, device: nil))?.stroke
                            let width = relief.edgeWidth(stroke: Double(stroke ?? 0.08))
                            try document.changeText(
                                layer, name: WSSTextStrings.text("edgeAutomatic")
                            ) {
                                $0.relief?.width =
                                    automatic ? nil : (width * 10_000).rounded() / 10_000
                            }
                        }
                    })
            )
            .help(WSSTextStrings.text("edgeAutomaticHelp"))
            .accessibilityHint(WSSTextStrings.text("edgeAutomaticHelp"))
            .accessibilityIdentifier("wss.text.edgeAutomatic")
            if relief.width != nil {
                WSSTextNumber(
                    document: document, layer: layer, parameter: .edgeWidth, value: value,
                    perform: perform, refused: { failure in perform { throw failure } })
            }
        }
    }
}
