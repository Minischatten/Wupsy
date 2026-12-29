import SwiftUI

enum WSSSlimePuddleText {
    static func text(_ key: String) -> String {
        Localization.string(key: "editor.slimePuddle." + key)
    }
}

extension WSSEditorDocument {
    func slimePuddleLayer(_ id: WSSLayerID) -> WSSSlimePuddleLayer? {
        guard let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .slimePuddle(let layer) = state.workingModel.layers[index].content
        else { return nil }
        return layer
    }

    func modelAddingSlimePuddle() throws -> WSSSceneDocumentV1 {
        var model = state.workingModel
        guard model.layers.count < 128 else { throw WSSImageImportError.layerLimit }
        let seeds = model.layers.compactMap { node -> UInt32? in
            guard case .slimePuddle(let layer) = node.content else { return nil }
            return layer.configuration.seed
        }
        guard seeds.count < WSSSlimePuddleLayer.maximumLayers else {
            throw WSSSlimePuddleError.sceneCapacity
        }
        var layer = WSSSlimePuddleLayer.standard(canvas: model.canvas)
        layer.configuration.seed =
            (1...UInt32(WSSSlimePuddleLayer.maximumLayers + 1))
            .first { !seeds.contains($0) } ?? 1
        model.layers.append(.init(content: .slimePuddle(layer)))
        return model
    }
    /// A puddle in the lower part of the canvas. Without a seed it takes one not yet in use.
    func addSlimePuddle(seed: UInt32? = nil) throws {
        guard permitsStructureEditing, finishEditing(), permitsStructureEditing else { return }
        try maintenance.withMutation {
            var model = try modelAddingSlimePuddle()
            if let seed,
                case .slimePuddle(var layer) = model.layers[model.layers.count - 1].content
            {
                layer.configuration.seed = seed
                model.layers[model.layers.count - 1].content = .slimePuddle(layer)
            }
            var ids = identity
            let id = WSSLayerID()
            ids.layers.append(.init(id: id, effects: []))
            try mutate(
                model, name: WSSSlimePuddleText.text("title"), ids: ids, selected: .layer(id))
            _ = activateTransformMode(id)
        }
    }

    func changeSlimePuddle(
        _ id: WSSLayerID, name: String, change: (inout WSSSlimePuddleLayer) -> Void
    ) throws {
        guard permitsStructureEditing, finishParameterInteractions(),
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .slimePuddle(var layer) = state.workingModel.layers[index].content
        else { return }
        change(&layer)
        try layer.validate()
        var model = state.workingModel
        model.layers[index].content = .slimePuddle(layer)
        try mutate(model, name: name)
    }
}

extension WSSSlimePuddleLayer {
    /// A new puddle on this canvas; a reset restores its values as well.
    static func standard(canvas: WSSSceneDocumentV1.Canvas) -> Self {
        let width = min(480, max(sizeRange.lowerBound * 2, Float(canvas.width) * 0.4))
        // Scene coordinates have Y up.
        return .init(
            transform: .init(
                center: [Float(canvas.width) / 2, Float(canvas.height) / 4],
                size: [width, width / 2]),
            configuration: .init())
    }

    /// The shown width (0) or height (1). Setting it leaves the other side as it is.
    subscript(side axis: Int) -> Float {
        get { size[axis] }
        set {
            transform.size[axis] = newValue
            transform.scale[axis] = 1
        }
    }
}

struct WSSSlimePuddleParameterControls: View {
    @ObservedObject var document: WSSEditorDocument
    @ObservedObject private var maskCanvas: WSSMaskCanvasSession
    let layer: WSSLayerID

    init(document: WSSEditorDocument, layer: WSSLayerID) {
        self.document = document
        maskCanvas = document.maskCanvas
        self.layer = layer
    }
    @State private var editError: String?
    @State private var paintAreaMessage: String?
    // How much empty room one step adds, in scene pixels; not part of the file.
    @State private var paintAreaStep: Double = 100

    private var standard: WSSSlimePuddleLayer {
        .standard(canvas: document.state.workingModel.canvas)
    }
    private var resets: WSSResets {
        .init(finishEditing: document.finishEditing) { action in
            do {
                try action()
                editError = nil
            } catch { editError = EditorErrorPresentation.message(error) }
        }
    }
    private func isStandard<T: Equatable>(_ property: KeyPath<WSSSlimePuddleLayer, T>) -> Bool {
        document.slimePuddleLayer(layer)?[keyPath: property] == standard[keyPath: property]
    }
    private func restore<T>(_ title: String, _ property: WritableKeyPath<WSSSlimePuddleLayer, T>)
        throws
    {
        let value = standard[keyPath: property]
        try document.changeSlimePuddle(layer, name: title) { $0[keyPath: property] = value }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let puddle = document.slimePuddleLayer(layer) {
                Text(WSSSlimePuddleText.text("title")).wupsyFont(.headline)
                Text(WSSSlimePuddleText.text("placement")).wupsyFont(.subheadline)
                ForEach(0..<2, id: \.self) { axis in
                    field(
                        axis == 0 ? "positionX" : "positionY", puddle.transform.center[axis],
                        -1_000_000...1_000_000,
                        resets: \.transform.center[axis]
                    ) { $0.transform.center[axis] = $1 }
                }
                ForEach(0..<2, id: \.self) { axis in
                    field(
                        axis == 0 ? "width" : "height", puddle.size[axis],
                        WSSSlimePuddleLayer.sizeRange, resets: \.[side: axis]
                    ) { $0[side: axis] = $1 }
                }
                // The file keeps radians; an untouched value is never rewritten.
                field(
                    "rotation", puddle.transform.rotation * 180 / .pi, -360...360, unit: "°",
                    resets: \.transform.rotation
                ) {
                    $0.transform.rotation = $1 * .pi / 180
                }
                shapeControls(puddle)
                // The seed also shapes the surface of a painted puddle.
                seedField(puddle.configuration.seed)
                Text(WSSSlimePuddleText.text("surface")).wupsyFont(.subheadline)
                valueField(.doming, puddle, percent: true)
                valueField(.rimWidth, puddle)
                valueField(.undulation, puddle, percent: true)
                Text(WSSSlimePuddleText.text("material")).wupsyFont(.subheadline)
                colorField("color", puddle.configuration.color, property: \.color)
                colorField(
                    "reflectionColor", puddle.configuration.reflectionColor,
                    property: \.reflectionColor)
                // Opacity and gloss read like those of Slime.
                ForEach([WSSSlimePuddleConfiguration.Value.opacity, .gloss], id: \.self) {
                    parameter in
                    titledField(
                        parameter.rawValue, WSSSlimeText.text(parameter.rawValue),
                        puddle.configuration[keyPath: parameter.keyPath], parameter.range,
                        unit: nil,
                        resets: (\WSSSlimePuddleLayer.configuration).appending(
                            path: parameter.keyPath)
                    ) { $0.configuration[keyPath: parameter.keyPath] = $1 }
                }
                refractionControls(puddle.configuration)
                reactionControls(puddle)
                Text(WSSSlimePuddleText.text("help")).wupsyFont(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                WSSEffectResetButton(
                    identifier: "slimePuddle", keeps: .puddleFrame, perform: resets.perform
                ) {
                    try document.resetEffect(layer)
                }
                if let editError { Text(editError).wupsyFont(.caption).foregroundStyle(.red) }
            }
        }
        .disabled(!document.permitsStructureEditing)
    }

    @ViewBuilder private func shapeControls(_ puddle: WSSSlimePuddleLayer) -> some View {
        Text(WSSSlimePuddleText.text("shapeMode")).wupsyFont(.subheadline)
        Picker(
            WSSSlimePuddleText.text("shapeMode"),
            selection: Binding(
                get: { document.slimePuddleLayer(layer)?.shape ?? .generated },
                set: { value in
                    run { try await document.setSlimePuddleShape(layer, value) }
                })
        ) {
            ForEach(WSSSlimePuddleShapeMode.allCases, id: \.self) { shape in
                Text(WSSSlimePuddleText.text(shape.rawValue)).tag(shape)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .accessibilityLabel(WSSSlimePuddleText.text("shapeMode"))
        .accessibilityIdentifier("wss.slimePuddle.shape")
        .wssReset(
            resets, WSSSlimePuddleText.text("shapeMode"), "wss.slimePuddle.reset.shapeMode",
            isStandard: isStandard(\.shape)
        ) { try restore(WSSSlimePuddleText.text("shapeMode"), \.shape) }
        if puddle.shape == .generated {
            valueField(.irregularity, puddle, percent: true)
        } else if let mask = puddle.mask {
            Text(WSSSlimePuddleText.text("customHelp")).wupsyFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            maskResolution(puddle, mask)
            paintAreaControls
            WSSInputMessage(text: paintAreaMessage)
            if puddle.drainMask != nil { drainControls(puddle) }
        }
    }

    /// Only what matters for the chosen motion: no speed without movement, no structure
    /// strength without the structure.
    @ViewBuilder private func drainControls(_ puddle: WSSSlimePuddleLayer) -> some View {
        Text(WSSSlimePuddleText.text("drain")).wupsyFont(.subheadline)
        Picker(
            WSSSlimePuddleText.text("drainMotion"),
            selection: Binding(
                get: { document.slimePuddleLayer(layer)?.drain.motion ?? .detail },
                set: { value in
                    guard document.finishEditing() else { return }
                    change(WSSSlimePuddleText.text("drainMotion")) { $0.drain.motion = value }
                })
        ) {
            ForEach(WSSSlimeDrainMotion.allCases, id: \.self) { motion in
                Text(WSSSlimePuddleText.text("drainMotion." + motion.rawValue)).tag(motion)
            }
        }
        .accessibilityIdentifier("wss.slimePuddle.drainMotion")
        .wssReset(
            resets, WSSSlimePuddleText.text("drainMotion"), "wss.slimePuddle.reset.drainMotion",
            isStandard: isStandard(\.drain.motion)
        ) { try restore(WSSSlimePuddleText.text("drainMotion"), \.drain.motion) }
        Picker(
            WSSSlimePuddleText.text("drainField"),
            selection: Binding(
                get: { document.slimePuddleLayer(layer)?.drain.field ?? .smooth },
                set: { value in
                    guard document.finishEditing() else { return }
                    change(WSSSlimePuddleText.text("drainField")) { $0.drain.field = value }
                })
        ) {
            ForEach(WSSSlimeDrainField.allCases, id: \.self) { field in
                Text(WSSSlimePuddleText.text("drainField." + field.rawValue)).tag(field)
            }
        }
        .accessibilityIdentifier("wss.slimePuddle.drainField")
        .wssReset(
            resets, WSSSlimePuddleText.text("drainField"), "wss.slimePuddle.reset.drainField",
            isStandard: isStandard(\.drain.field)
        ) { try restore(WSSSlimePuddleText.text("drainField"), \.drain.field) }
        let lowering = WSSSlimePuddleDrain.Value.lowering
        titledField(
            "drainLowering", WSSSlimePuddleText.text("drainLowering"), puddle.drain.lowering * 100,
            lowering.range.lowerBound * 100...lowering.range.upperBound * 100, unit: "%",
            resets: \.drain.lowering
        ) { $0.drain.lowering = $1 / 100 }
        if puddle.drain.motion != .none {
            let speed = WSSSlimePuddleDrain.Value.speed
            titledField(
                "drainSpeed", WSSSlimePuddleText.text("drainSpeed"), puddle.drain.speed,
                speed.range,
                unit: "px/s", resets: \.drain.speed
            ) { $0.drain.speed = $1 }
        }
        if puddle.drain.motion == .detail {
            let detail = WSSSlimePuddleDrain.Value.detail
            titledField(
                "drainDetail", WSSSlimePuddleText.text("drainDetail"), puddle.drain.detail * 100,
                detail.range.lowerBound * 100...detail.range.upperBound * 100, unit: "%",
                resets: \.drain.detail
            ) { $0.drain.detail = $1 / 100 }
        }
        Text(WSSSlimePuddleText.text("drainHelp")).wupsyFont(.caption)
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    // An empty area is painted at the resolution of its current size.
    private func maskResolution(_ puddle: WSSSlimePuddleLayer, _ mask: WSSNativeImageDefinition)
        -> some View
    {
        let fresh =
            maskCanvas.emptyShape
            ? try? WSSSlimePuddlePaintArea.empty(size: puddle.size) : nil
        return Text(
            String(
                format: WSSSlimePuddleText.text("maskResolution"), fresh?.width ?? mask.width,
                fresh?.height ?? mask.height)
        ).wupsyFont(.caption).foregroundStyle(.secondary)
    }

    private var paintAreaControls: some View {
        HStack {
            Menu(WSSSlimePuddleText.text("extendPaintArea")) {
                ForEach(WSSSlimePuddleSide.allCases, id: \.self) { side in
                    Button(WSSSlimePuddleText.text("extend." + side.rawValue)) {
                        // A menu leaves the focus in the field, so its number may be a draft.
                        guard document.finishEditing() else { return }
                        let amount = Float(paintAreaStep)
                        run {
                            try await document.extendSlimePuddlePaintArea(
                                layer, side: side, by: amount)
                        }
                    }
                }
            }
            .fixedSize()
            .help(WSSSlimePuddleText.text("extendHelp"))
            .accessibilityIdentifier("wss.slimePuddle.extend")
            Spacer()
            WSSParameterTextField(
                WSSSlimePuddleText.text("extendAmount"), value: paintAreaStep, range: .everyNumber,
                digits: 0, showMessage: { paintAreaMessage = $0 }, commit: { paintAreaStep = $0 }
            )
            .fixedSize(horizontal: false, vertical: true).wupsyControlFrame(width: 70)
            Text("px").wupsyFont(.caption)
        }
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do {
                try await action()
                editError = nil
            } catch {
                editError = EditorErrorPresentation.message(error)
            }
        }
    }

    // Hidden settings keep their values while reactions are off.
    @ViewBuilder private func reactionControls(_ puddle: WSSSlimePuddleLayer) -> some View {
        Text(WSSSlimePuddleText.text("reactions")).wupsyFont(.subheadline)
        Toggle(
            WSSSlimePuddleText.text("impactReactions"),
            isOn: Binding(
                get: {
                    document.slimePuddleLayer(layer)?.configuration.impactReactions ?? true
                },
                set: { value in
                    // This choice removes fields: never drop a rejected draft.
                    guard document.finishEditing() else { return }
                    change(WSSSlimePuddleText.text("impactReactions")) {
                        $0.configuration.impactReactions = value
                    }
                })
        )
        .help(WSSSlimePuddleText.text("impactReactionsHelp"))
        .accessibilityIdentifier("wss.slimePuddle.reactions")
        .wssReset(
            resets, WSSSlimePuddleText.text("impactReactions"),
            "wss.slimePuddle.reset.impactReactions",
            isStandard: isStandard(\.configuration.impactReactions)
        ) {
            try restore(WSSSlimePuddleText.text("impactReactions"), \.configuration.impactReactions)
        }
        if puddle.configuration.impactReactions {
            Picker(
                WSSSlimePuddleText.text("reaction"),
                selection: Binding(
                    get: { document.slimePuddleLayer(layer)?.configuration.reaction ?? .soft },
                    set: { value in
                        guard document.finishEditing() else { return }
                        change(WSSSlimePuddleText.text("reaction")) {
                            $0.configuration.reaction = value
                        }
                    })
            ) {
                ForEach(WSSSlimePuddleReaction.allCases, id: \.self) { reaction in
                    Text(WSSSlimePuddleText.text(reaction.rawValue)).tag(reaction)
                }
            }
            .wssReset(
                resets, WSSSlimePuddleText.text("reaction"), "wss.slimePuddle.reset.reaction",
                isStandard: isStandard(\.configuration.reaction)
            ) { try restore(WSSSlimePuddleText.text("reaction"), \.configuration.reaction) }
            valueField(.reactionStrength, puddle, percent: true)
            valueField(.wavePerspective, puddle, percent: true)
            splashControls(puddle)
        }
        Text(WSSSlimePuddleText.text("reactionsHelp")).wupsyFont(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    // Splash settings keep their values while splashes or reactions are off.
    @ViewBuilder private func splashControls(_ puddle: WSSSlimePuddleLayer) -> some View {
        toggle("splashes", \.splashes, identifier: "wss.slimePuddle.splashes")
        if puddle.configuration.splashes {
            Picker(
                WSSSlimePuddleText.text("splashStyle"),
                selection: Binding(
                    get: { document.slimePuddleLayer(layer)?.configuration.splashStyle ?? .subtle },
                    set: { value in
                        guard document.finishEditing() else { return }
                        change(WSSSlimePuddleText.text("splashStyle")) {
                            $0.configuration.splashStyle = value
                        }
                    })
            ) {
                ForEach(WSSSlimeSplashStyle.allCases, id: \.self) { style in
                    Text(WSSSlimePuddleText.text("splashStyle." + style.rawValue)).tag(style)
                }
            }
            .accessibilityIdentifier("wss.slimePuddle.splashStyle")
            .wssReset(
                resets, WSSSlimePuddleText.text("splashStyle"), "wss.slimePuddle.reset.splashStyle",
                isStandard: isStandard(\.configuration.splashStyle)
            ) { try restore(WSSSlimePuddleText.text("splashStyle"), \.configuration.splashStyle) }
            let range = WSSSlimePuddleConfiguration.Value.splashStrength.range
            field(
                "splashStrength", puddle.configuration.splashStrength * 100,
                range.lowerBound * 100...range.upperBound * 100,
                resets: \.configuration.splashStrength
            ) { $0.configuration.splashStrength = $1 / 100 }
            toggle(
                "splashAdapts", \.splashAdapts, identifier: "wss.slimePuddle.splashAdapts")
        }
    }

    // The same two settings and texts as the other Slime; the strength stays while off.
    @ViewBuilder private func refractionControls(_ configuration: WSSSlimePuddleConfiguration)
        -> some View
    {
        let title = WSSSlimeText.text("refraction")
        Toggle(
            title,
            isOn: Binding(
                get: { document.slimePuddleLayer(layer)?.configuration.refraction ?? false },
                set: { value in
                    guard document.finishEditing() else { return }
                    change(title) { $0.configuration.refraction = value }
                })
        )
        .help(WSSSlimeText.text("refractionHelp"))
        .accessibilityIdentifier("wss.slimePuddle.refraction")
        .accessibilityHint(WSSSlimeText.text("refractionHelp"))
        .wssReset(
            resets, title, "wss.slimePuddle.reset.refraction",
            isStandard: isStandard(\.configuration.refraction)
        ) { try restore(title, \.configuration.refraction) }
        titledField(
            "refractionStrength", WSSSlimeText.text("refractionStrength"),
            (configuration.refractionStrength * 100).rounded(),
            0...100, unit: nil, resets: \.configuration.refractionStrength
        ) { $0.configuration.refractionStrength = $1.rounded() / 100 }
        .disabled(!configuration.refraction)
    }

    private func toggle(
        _ key: String, _ property: WritableKeyPath<WSSSlimePuddleConfiguration, Bool>,
        identifier: String
    ) -> some View {
        let title = WSSSlimePuddleText.text(key)
        return Toggle(
            title,
            isOn: Binding(
                get: {
                    document.slimePuddleLayer(layer)?.configuration[keyPath: property] ?? false
                },
                set: { value in
                    // This choice removes fields: never drop a rejected draft.
                    guard document.finishEditing() else { return }
                    change(title) { $0.configuration[keyPath: property] = value }
                })
        )
        .help(WSSSlimePuddleText.text(key + "Help"))
        .accessibilityIdentifier(identifier)
        .wssReset(
            resets, title, "wss.slimePuddle.reset." + key,
            isStandard: isStandard((\WSSSlimePuddleLayer.configuration).appending(path: property))
        ) { try restore(title, (\WSSSlimePuddleLayer.configuration).appending(path: property)) }
    }

    private func change(_ name: String, _ update: (inout WSSSlimePuddleLayer) -> Void) {
        do {
            try document.changeSlimePuddle(layer, name: name, change: update)
            editError = nil
        } catch {
            editError = EditorErrorPresentation.message(error)
        }
    }

    private func valueField(
        _ parameter: WSSSlimePuddleConfiguration.Value, _ puddle: WSSSlimePuddleLayer,
        percent: Bool = false
    ) -> some View {
        let factor: Float = percent ? 100 : 1
        return field(
            parameter.rawValue, puddle.configuration[keyPath: parameter.keyPath] * factor,
            parameter.range.lowerBound * factor...parameter.range.upperBound * factor,
            unit: percent ? "%" : nil,
            resets: (\WSSSlimePuddleLayer.configuration).appending(path: parameter.keyPath)
        ) { $0.configuration[keyPath: parameter.keyPath] = $1 / factor }
    }

    private func field(
        _ key: String, _ value: Float, _ range: ClosedRange<Float>, unit: String? = nil,
        resets property: WritableKeyPath<WSSSlimePuddleLayer, Float>,
        change: @escaping (inout WSSSlimePuddleLayer, Float) -> Void
    ) -> some View {
        titledField(
            key, WSSSlimePuddleText.text(key), value, range, unit: unit, resets: property,
            change: change)
    }

    private func titledField(
        _ key: String, _ title: String, _ value: Float, _ range: ClosedRange<Float>, unit: String?,
        resets property: WritableKeyPath<WSSSlimePuddleLayer, Float>,
        change: @escaping (inout WSSSlimePuddleLayer, Float) -> Void
    ) -> some View {
        HStack {
            Text(title).wupsyFont(.caption)
            Spacer()
            WSSParameterTextField(
                value: value, range: range, title: title, maximumFractionDigits: 3
            ) { newValue in
                try document.changeSlimePuddle(layer, name: title) { change(&$0, newValue) }
            }.wupsyControlFrame(width: 100)
                .wssFieldReset(
                    resets, title, "wss.slimePuddle.reset." + key,
                    isStandard: isStandard(property)
                ) { try restore(title, property) }
            if let unit { Text(unit).wupsyFont(.caption) }
        }
    }

    private func seedField(_ seed: UInt32) -> some View {
        let title = WSSSlimePuddleText.text("seed")
        return WSSSeedField(
            seed: seed, title: title, rollHelp: WSSSeedText.roll,
            commit: { seed in
                try document.changeSlimePuddle(layer, name: title) {
                    $0.configuration.seed = seed
                }
            },
            roll: {
                do {
                    try document.rerollSlimePuddleSeed(layer)
                    editError = nil
                } catch {
                    editError = EditorErrorPresentation.message(error)
                }
            },
            invalid: { WSSSlimePuddleError.seed })
    }

    private func colorField(
        _ key: String, _ color: WSSFogConfiguration.Color,
        property: WritableKeyPath<WSSSlimePuddleConfiguration, WSSFogConfiguration.Color>
    ) -> some View {
        let title = WSSSlimeText.text(key)
        return HStack {
            Text(title).wupsyFont(.caption)
            Spacer()
            WSSNativeSDRColorWell(color: color, title: title) { value in
                do {
                    try document.changeSlimePuddle(layer, name: title) {
                        $0.configuration[keyPath: property] = value
                    }
                    editError = nil
                } catch {
                    editError = EditorErrorPresentation.message(error)
                }
            }.wupsyControlFrame(width: 50, height: 24)
                .wssFieldReset(
                    resets, title, "wss.slimePuddle.reset." + key,
                    isStandard: isStandard(
                        (\WSSSlimePuddleLayer.configuration).appending(path: property))
                ) {
                    try restore(
                        title, (\WSSSlimePuddleLayer.configuration).appending(path: property))
                }
        }
    }
}
