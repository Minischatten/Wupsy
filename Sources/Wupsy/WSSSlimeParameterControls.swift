import SwiftUI

enum WSSSlimeText {
    static func text(_ key: String) -> String {
        Localization.string(key: "editor.slime." + key)
    }
}

extension WSSSceneDocumentV1 {
    /// Slime layers including hidden ones, without the puddles.
    var slimeLayerCount: Int {
        layers.filter {
            if case .slime = $0.content { return true }
            return false
        }.count
    }
}

extension WSSSlimeLayer {
    /// A new source on this canvas; a reset restores its values as well.
    static func standard(canvas: WSSSceneDocumentV1.Canvas) -> Self {
        .init(
            transform: .init(
                center: [
                    Float(canvas.width) * 0.5,
                    Float(canvas.height) * (1 - 83.0 / 360.0),
                ],
                size: [newSourceSize, newSourceSize]),
            configuration: .init())
    }

    /// The shown width (0) or height (1). Setting it leaves the other side as it is.
    subscript(side axis: Int) -> Float {
        get { transform.size[axis] * transform.scale[axis] }
        set {
            transform.size[axis] = newValue
            transform.scale[axis] = 1
        }
    }
}

extension WSSEditorDocument {
    func slimeLayer(_ id: WSSLayerID) -> WSSSlimeLayer? {
        guard let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .slime(let layer) = state.workingModel.layers[index].content
        else { return nil }
        return layer
    }

    func modelAddingSlime() throws -> WSSSceneDocumentV1 {
        var model = state.workingModel
        guard model.layers.count < 128 else { throw WSSImageImportError.layerLimit }
        // Report the regular limit itself; validation only knows invalid data.
        guard model.slimeLayerCount < WSSSlimeLayer.maximumLayers else {
            throw WSSSlimeTimingError.layerCapacity
        }
        let phases = model.layers.compactMap { node -> Float? in
            guard case .slime(let layer) = node.content else { return nil }
            return layer.configuration.cycleOffset
        }
        var layer = WSSSlimeLayer.standard(canvas: model.canvas)
        layer.configuration.cycleOffset = WSSSlimeConfiguration.nextCycleOffset(occupied: phases)
        model.layers.append(.init(content: .slime(layer)))
        return model
    }
    /// Without a seed the new layer keeps the model's default.
    func addSlime(seed: UInt32? = nil) throws {
        guard permitsStructureEditing, finishEditing(), permitsStructureEditing else { return }
        try maintenance.withMutation {
            var model = try modelAddingSlime()
            if let seed,
                case .slime(var layer) = model.layers[model.layers.count - 1].content
            {
                layer.configuration.variationSeed = seed
                model.layers[model.layers.count - 1].content = .slime(layer)
            }
            var ids = identity
            let id = WSSLayerID()
            ids.layers.append(.init(id: id, effects: []))
            try mutate(model, name: WSSSlimeText.text("title"), ids: ids, selected: .layer(id))
            _ = activateTransformMode(id)
        }
    }

    /// Every setting of every mode is kept. Surface flow gets its movement
    /// rectangle and a straight path on the first switch.
    func changeSlimeMode(_ id: WSSLayerID, to mode: WSSSlimeConfiguration.Mode) throws {
        let canvas = state.workingModel.canvas
        try changeSlime(id, name: WSSSlimeText.text("mode")) {
            $0.configuration.mode = mode
            if mode == .surfaceFlow { $0.prepareSurfaceFlow(canvas: canvas) }
        }
    }

    func changeSlime(_ id: WSSLayerID, name: String, change: (inout WSSSlimeLayer) -> Void) throws {
        guard permitsStructureEditing, finishParameterInteractions(),
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .slime(var layer) = state.workingModel.layers[index].content
        else { return }
        change(&layer)
        var model = state.workingModel
        model.layers[index].content = .slime(layer)
        try mutate(model, name: name)
        fieldNotice = nil
    }
}

struct WSSSlimeParameterControls: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    @State private var editError: String?
    @State private var revealsInterval = false

    private var standard: WSSSlimeLayer {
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
    private func isStandard<T: Equatable>(_ property: KeyPath<WSSSlimeLayer, T>) -> Bool {
        document.slimeLayer(layer)?[keyPath: property] == standard[keyPath: property]
    }
    private func restore<T>(_ title: String, _ property: WritableKeyPath<WSSSlimeLayer, T>) throws {
        let value = standard[keyPath: property]
        try document.changeSlime(layer, name: title) { $0[keyPath: property] = value }
    }
    /// A choice with dependent settings goes the same way as in its picker.
    private func finish(_ outcome: WSSChoiceOutcome) {
        switch outcome {
        case .applied, .handled: editError = nil
        case .failed(let message): editError = message
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let slime = document.slimeLayer(layer) {
                Text(WSSSlimeText.text("title")).wupsyFont(.headline)
                Picker(
                    WSSSlimeText.text("mode"),
                    selection: Binding(
                        get: { document.slimeLayer(layer)?.configuration.mode ?? .hangingThread },
                        set: { mode in
                            // This choice removes fields: never drop a rejected draft.
                            guard document.finishEditing() else { return }
                            switch document.requestSlimeMode(layer, to: mode) {
                            case .applied, .handled: editError = nil
                            case .failed(let message): editError = message
                            }
                        }
                    )
                ) {
                    ForEach(WSSSlimeConfiguration.Mode.allCases, id: \.self) { mode in
                        Text(WSSSlimeText.text(mode.rawValue)).tag(mode)
                    }
                }
                .wssReset(
                    resets, WSSSlimeText.text("mode"), "wss.slime.reset.mode",
                    isStandard: isStandard(\.configuration.mode)
                ) {
                    let mode = standard.configuration.mode
                    finish(document.requestSlimeMode(layer, to: mode))
                }
                refusalNotice(for: WSSSlimeText.text("mode"))
                if slime.flows {
                    flowTimingControls(slime)
                    flowControls(slime)
                } else {
                    // A kept surface path can stay linked: its group is shown here too.
                    WSSPathLinkIndicator(document: document, layer: layer)
                    fallControls(slime)
                }
                refractionControls(slime.configuration)
                field(
                    "cycleOffset", min(99, slime.configuration.cycleOffset * 100), 0...99, unit: "%"
                ) {
                    $0.configuration.cycleOffset = $1 / 100
                }
                WSSEffectResetButton(identifier: "slime", perform: resets.perform) {
                    try document.resetEffect(layer)
                }
                if let editError { Text(editError).wupsyFont(.caption).foregroundStyle(.red) }
            }
        }
        .disabled(!document.permitsStructureEditing)
    }

    /// The red reason below the field that refused its value, across the inspector width.
    @ViewBuilder private func refusalNotice(for title: String) -> some View {
        WSSFieldNoticeView(document: document, layer: layer, field: title)
    }

    /// The grey line below the interval field with the currently allowed minimum interval.
    @ViewBuilder private func intervalHint(_ minimum: WSSSlimeTimingError?) -> some View {
        if let minimum {
            Text(minimum.hint()).wupsyFont(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func flowControls(_ slime: WSSSlimeLayer) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            WSSPathControls(
                document: document, layer: layer, value: slime,
                perform: { action in
                    do {
                        try action()
                        editError = nil
                    } catch {
                        editError = EditorErrorPresentation.message(error)
                    }
                }
            ) { EmptyView() }
        }
        perspectiveControls(slime)
        WSSDepthControls(
            document: document, layer: layer, depth: slime.depth,
            change: { name, change in
                try document.changeSlime(layer, name: name) {
                    guard var depth = $0.depth else { return }
                    change(&depth)
                    $0.depth = depth
                }
            },
            extra: { _, _ in EmptyView() }
        )
        .id(layer)
        flowField(.flowSpeed, slime.configuration)
        flowField(.flowWidth, slime.configuration)
        field(
            "widthVariation", slime.configuration.sizeVariation * 100, 0...50,
            resets: \.configuration.sizeVariation, factor: 100
        ) {
            $0.configuration.sizeVariation = $1 / 100
        }
        if slime.configuration.variesSize {
            let width = Double(slime.configuration.flowWidth)
            let variation = slime.configuration.sizeFraction
            caption("flowWidths", width * (1 - variation), width * (1 + variation))
        }
        if slime.configuration.variesTiming || slime.configuration.variesSize {
            seedField(slime.configuration.variationSeed)
        }
        flowField(.segmentLength, slime.configuration)
        flowField(.headBulge, slime.configuration, percent: true)
        flowField(.tailTaper, slime.configuration, percent: true)
        flowField(.irregularity, slime.configuration, percent: true)
        flowEndControls(slime)
        colorField("color", slime.configuration.color, property: \.color)
        colorField(
            "reflectionColor", slime.configuration.reflectionColor, property: \.reflectionColor)
        ForEach([WSSSlimeConfiguration.Value.opacity, .gloss], id: \.self) { parameter in
            field(
                parameter.rawValue, slime.configuration[keyPath: parameter.keyPath],
                parameter.range,
                resets: (\WSSSlimeLayer.configuration).appending(path: parameter.keyPath)
            ) {
                $0.configuration[keyPath: parameter.keyPath] = $1
            }
        }
        caption("flowHelp")
    }

    private func perspectiveControls(_ slime: WSSSlimeLayer) -> some View {
        WSSPerspectiveControls(
            document: document, perspective: slime.perspective ?? .init(),
            identifier: "wss.slime.perspective",
            perform: { action in
                do {
                    try action()
                    editError = nil
                } catch {
                    editError = EditorErrorPresentation.message(error)
                }
            },
            change: { name, change in
                try document.changeSlime(layer, name: name) {
                    var perspective = $0.perspective ?? .init()
                    change(&perspective)
                    $0.perspective = perspective
                }
            },
            extra: {
                Toggle(
                    WSSSlimeText.text("perspectiveAttenuation"),
                    isOn: Binding(
                        get: {
                            document.slimeLayer(layer)?.configuration.perspectiveAttenuation ?? true
                        },
                        set: { attenuates in
                            guard document.finishEditing() else { return }
                            do {
                                try document.changeSlime(
                                    layer, name: WSSSlimeText.text("perspectiveAttenuation")
                                ) {
                                    $0.configuration.perspectiveAttenuation = attenuates
                                }
                                editError = nil
                            } catch {
                                editError = EditorErrorPresentation.message(error)
                            }
                        }
                    )
                )
                .accessibilityIdentifier("wss.slime.perspective.attenuation")
                .wssReset(
                    resets, WSSSlimeText.text("perspectiveAttenuation"),
                    "wss.slime.reset.perspectiveAttenuation",
                    isStandard: isStandard(\.configuration.perspectiveAttenuation)
                ) {
                    try restore(
                        WSSSlimeText.text("perspectiveAttenuation"),
                        \.configuration.perspectiveAttenuation)
                }
                caption("perspectiveAttenuationHelp")
                caption("perspectiveHelp")
            })
    }

    // The drop settings are the stored ones of the falling modes.
    @ViewBuilder private func flowEndControls(_ slime: WSSSlimeLayer) -> some View {
        Picker(
            WSSSlimeText.text("flowEnd"),
            selection: Binding(
                get: { document.slimeLayer(layer)?.configuration.flowEnd ?? .shrink },
                set: { end in
                    // This choice removes fields: never drop a rejected draft.
                    guard document.finishEditing() else { return }
                    do {
                        try document.changeSlime(layer, name: WSSSlimeText.text("flowEnd")) {
                            $0.configuration.flowEnd = end
                        }
                        editError = nil
                    } catch {
                        editError = EditorErrorPresentation.message(error)
                    }
                }
            )
        ) {
            ForEach(WSSSlimeConfiguration.FlowEnd.allCases, id: \.self) { end in
                Text(WSSSlimeText.text(end.rawValue)).tag(end)
            }
        }
        .wssReset(
            resets, WSSSlimeText.text("flowEnd"), "wss.slime.reset.flowEnd",
            isStandard: isStandard(\.configuration.flowEnd)
        ) {
            try restore(WSSSlimeText.text("flowEnd"), \.configuration.flowEnd)
        }
        if slime.configuration.flowEnd == .drip {
            field(
                "dropSize", slime.configuration.dropSize,
                WSSSlimeConfiguration.Value.dropSize.range,
                resets: \.configuration.dropSize
            ) {
                $0.configuration.dropSize = $1
            }
            if slime.configuration.variesSize {
                let sizes = slime.configuration.dropSizeBounds
                caption("dropSizes", Double(sizes.lowerBound), Double(sizes.upperBound))
            }
            field(
                "direction", slime.configuration.direction,
                WSSSlimeConfiguration.Value.direction.range,
                resets: \.configuration.direction
            ) {
                $0.configuration.direction = $1
            }
            field(
                "flowDistance", slime.configuration.distance,
                WSSSlimeConfiguration.Value.distance.range
                    .lowerBound...slime.distanceInspectorLimit(
                        canvas: document.state.workingModel.canvas),
                resets: \.configuration.distance
            ) {
                $0.configuration.distance = $1
            }
            caption("dripHelp")
        }
        if slime.configuration.flowEnd == .drain {
            flowField(.drainIntake, slime.configuration)
            caption("drainHelp")
        }
    }

    // The same settings as for the falling modes, with the limits of surface flow.
    @ViewBuilder private func flowTimingControls(_ slime: WSSSlimeLayer) -> some View {
        Picker(
            WSSSlimeText.text("timing"),
            selection: Binding(
                get: { document.slimeLayer(layer)?.configuration.timing ?? .automaticCycle },
                set: { timing in
                    // This choice removes fields: never drop a rejected draft.
                    guard document.finishEditing() else { return }
                    switch document.requestSlimeTiming(layer, to: timing) {
                    case .applied:
                        editError = nil
                        revealsInterval = false
                    case .handled:
                        editError = nil
                        // The interval has to be editable to get out of this.
                        revealsInterval = timing == .fixedInterval
                    case .failed(let message):
                        editError = message
                        revealsInterval = timing == .fixedInterval
                    }
                }
            )
        ) {
            Text(WSSSlimeText.text("automaticCycle")).tag(
                WSSSlimeConfiguration.Timing.automaticCycle)
            Text(WSSSlimeText.text("fixedFlowInterval")).tag(
                WSSSlimeConfiguration.Timing.fixedInterval)
        }
        .wssReset(
            resets, WSSSlimeText.text("timing"), "wss.slime.reset.timing",
            isStandard: isStandard(\.configuration.timing)
        ) {
            let timing = standard.configuration.timing
            finish(document.requestSlimeTiming(layer, to: timing))
            revealsInterval = false
        }
        refusalNotice(for: WSSSlimeText.text("timing"))
        let fixed = slime.configuration.timing == .fixedInterval
        if fixed || revealsInterval {
            field(
                "emissionInterval", slime.configuration.dropInterval,
                WSSSlimeConfiguration.intervalRange,
                resets: \.configuration.dropInterval
            ) {
                $0.configuration.dropInterval = $1
            }
            if let window = try? slime.flow(canvasHeight: 0).budgetWindow,
                slime.configuration.flowSpeed > 0
            {
                intervalHint(
                    WSSSlimeTimingError.flowMinimum(slime.minimumFlowInterval(lifetime: window)))
            } else {
                intervalHint(nil)
            }
        }
        if fixed {
            field(
                "intervalVariation", slime.configuration.intervalVariation * 100, 0...50,
                resets: \.configuration.intervalVariation, factor: 100
            ) {
                $0.configuration.intervalVariation = $1 / 100
            }
            if slime.configuration.variesTiming {
                let interval = Double(slime.configuration.dropInterval)
                let variation = slime.configuration.variationFraction
                caption("spacing", interval * (1 - variation), interval * (1 + variation))
            }
        } else {
            intervalHint(nil)
            field(
                "extraWait", slime.configuration.extraWait, WSSSlimeConfiguration.extraWaitRange,
                resets: \.configuration.extraWait
            ) {
                $0.configuration.extraWait = $1
            }
            if slime.configuration.variesTiming {
                caption("extraWaitHelp", Double(slime.configuration.extraWait))
            }
        }
    }

    private func flowField(
        _ parameter: WSSSlimeConfiguration.FlowValue, _ configuration: WSSSlimeConfiguration,
        percent: Bool = false
    ) -> some View {
        let factor: Float = percent ? 100 : 1
        return field(
            parameter.rawValue, configuration[keyPath: parameter.keyPath] * factor,
            parameter.range.lowerBound * factor...parameter.range.upperBound * factor,
            resets: (\WSSSlimeLayer.configuration).appending(path: parameter.keyPath),
            factor: factor
        ) {
            $0.configuration[keyPath: parameter.keyPath] = $1 / factor
        }
    }

    @ViewBuilder private func fallControls(_ slime: WSSSlimeLayer) -> some View {
        Picker(
            WSSSlimeText.text("timing"),
            selection: Binding(
                get: {
                    document.slimeLayer(layer)?.configuration.timing ?? .automaticCycle
                },
                set: { timing in
                    // This choice removes fields: never drop a rejected draft.
                    guard document.finishEditing() else { return }
                    switch document.requestSlimeTiming(layer, to: timing) {
                    case .applied, .handled: editError = nil
                    case .failed(let message): editError = message
                    }
                }
            )
        ) {
            ForEach(WSSSlimeConfiguration.Timing.allCases, id: \.self) { timing in
                Text(WSSSlimeText.text(timing.rawValue)).tag(timing)
            }
        }
        .wssReset(
            resets, WSSSlimeText.text("timing"), "wss.slime.reset.timing",
            isStandard: isStandard(\.configuration.timing)
        ) {
            let timing = standard.configuration.timing
            finish(document.requestSlimeTiming(layer, to: timing))
        }
        refusalNotice(for: WSSSlimeText.text("timing"))
        if slime.configuration.timing == .fixedInterval {
            field(
                "dropInterval", slime.configuration.dropInterval,
                WSSSlimeConfiguration.intervalRange,
                resets: \.configuration.dropInterval
            ) {
                $0.configuration.dropInterval = $1
            }
            field(
                "intervalVariation", slime.configuration.intervalVariation * 100, 0...50,
                resets: \.configuration.intervalVariation, factor: 100
            ) {
                $0.configuration.intervalVariation = $1 / 100
            }
            if let transform = try? slime.nativeTransform() {
                intervalHint(
                    WSSSlimeTimingError.minimum(
                        slime.fixedTiming(transform: transform).minimumInterval))
            } else {
                intervalHint(nil)
            }
            if slime.configuration.variesTiming {
                let interval = Double(slime.configuration.dropInterval)
                let variation = slime.configuration.variationFraction
                caption(
                    "spacing", interval * (1 - variation), interval * (1 + variation))
            }
        } else {
            intervalHint(nil)
            field(
                "extraWait", slime.configuration.extraWait,
                WSSSlimeConfiguration.extraWaitRange,
                resets: \.configuration.extraWait
            ) {
                $0.configuration.extraWait = $1
            }
            if slime.configuration.variesTiming {
                caption("extraWaitHelp", Double(slime.configuration.extraWait))
            }
        }
        spawnRegionControls(slime.configuration)
        // A target puddle chooses its points from the seed, too.
        if slime.configuration.usesSeed || slime.configuration.targetPuddle != nil {
            seedField(slime.configuration.variationSeed)
        }
        colorField("color", slime.configuration.color, property: \.color)
        colorField(
            "reflectionColor", slime.configuration.reflectionColor,
            property: \.reflectionColor)
        field(
            "anchorX", slime.transform.center[0], -1_000_000...1_000_000,
            resets: \.transform.center[0]
        ) {
            $0.transform.center[0] = $1
        }
        field(
            "anchorY", slime.transform.center[1], -1_000_000...1_000_000,
            resets: \.transform.center[1]
        ) {
            $0.transform.center[1] = $1
        }
        ForEach(0..<2, id: \.self) { axis in
            field(
                axis == 0 ? "sizeX" : "sizeY", slime[side: axis], WSSSlimeLayer.sizeRange,
                resets: \.[side: axis]
            ) { $0[side: axis] = $1 }
        }
        if slime.configuration.mode == .hangingThread {
            anchorToggle
        }
        // With a target puddle the fall distance follows from the puddle (shown below).
        let automaticDistance = document.targetReport(for: layer) != nil
        ForEach(
            slime.configuration.inspectorParameters.filter {
                !($0 == .distance && automaticDistance)
            }, id: \.self
        ) { parameter in
            field(
                parameter.rawValue, slime.configuration[keyPath: parameter.keyPath],
                parameter == .distance
                    ? parameter.range
                        .lowerBound...slime.distanceInspectorLimit(
                            canvas: document.state.workingModel.canvas)
                    : parameter.range,
                resets: (\WSSSlimeLayer.configuration).appending(path: parameter.keyPath)
            ) {
                $0.configuration[keyPath: parameter.keyPath] = $1
            }
            if parameter == .dropSize {
                field(
                    "sizeVariation", slime.configuration.sizeVariation * 100, 0...50,
                    resets: \.configuration.sizeVariation, factor: 100
                ) {
                    $0.configuration.sizeVariation = $1 / 100
                }
                if slime.configuration.variesSize {
                    let sizes = slime.configuration.dropSizeBounds
                    caption(
                        "dropSizes", Double(sizes.lowerBound), Double(sizes.upperBound))
                }
            }
        }
        WSSSlimeTargetControls(document: document, layer: layer)
        Text(
            WSSSlimeText.text(
                slime.configuration.mode == .directDrop
                    ? "directSpatialHelp" : "spatialHelp")
        )
        .wupsyFont(.caption)
        .foregroundStyle(.secondary)
    }

    // The strength stays stored while the refraction is off.
    @ViewBuilder private func refractionControls(_ configuration: WSSSlimeConfiguration)
        -> some View
    {
        Toggle(
            WSSSlimeText.text("refraction"),
            isOn: Binding(
                get: { document.slimeLayer(layer)?.configuration.refraction ?? false },
                set: { enabled in
                    guard document.finishEditing() else { return }
                    do {
                        try document.changeSlime(layer, name: WSSSlimeText.text("refraction")) {
                            $0.configuration.refraction = enabled
                        }
                        editError = nil
                    } catch {
                        editError = EditorErrorPresentation.message(error)
                    }
                })
        )
        .help(WSSSlimeText.text("refractionHelp"))
        .accessibilityIdentifier("wss.slime.refraction")
        .accessibilityHint(WSSSlimeText.text("refractionHelp"))
        .wssReset(
            resets, WSSSlimeText.text("refraction"), "wss.slime.reset.refraction",
            isStandard: isStandard(\.configuration.refraction)
        ) {
            try restore(WSSSlimeText.text("refraction"), \.configuration.refraction)
        }
        field(
            "refractionStrength", (configuration.refractionStrength * 100).rounded(), 0...100,
            resets: \.configuration.refractionStrength, factor: 100
        ) {
            $0.configuration.refractionStrength = $1.rounded() / 100
        }
        .disabled(!configuration.refraction)
    }

    // The anchor's position and size above stay in effect while it is hidden.
    private var anchorToggle: some View {
        Toggle(
            WSSSlimeText.text("showAnchor"),
            isOn: Binding(
                get: { document.slimeLayer(layer)?.configuration.showsAnchor ?? true },
                set: { shows in
                    guard document.finishEditing() else { return }
                    do {
                        try document.changeSlime(layer, name: WSSSlimeText.text("showAnchor")) {
                            $0.configuration.showsAnchor = shows
                        }
                        editError = nil
                    } catch {
                        editError = EditorErrorPresentation.message(error)
                    }
                })
        )
        .help(WSSSlimeText.text("showAnchorHelp"))
        .accessibilityIdentifier("wss.slime.showAnchor")
        .accessibilityHint(WSSSlimeText.text("showAnchorHelp"))
        .wssReset(
            resets, WSSSlimeText.text("showAnchor"), "wss.slime.reset.showAnchor",
            isStandard: isStandard(\.configuration.showsAnchor)
        ) {
            try restore(WSSSlimeText.text("showAnchor"), \.configuration.showsAnchor)
        }
    }

    @ViewBuilder private func spawnRegionControls(_ configuration: WSSSlimeConfiguration)
        -> some View
    {
        Picker(
            WSSSlimeText.text("spawnRegion"),
            selection: Binding(
                get: { document.slimeLayer(layer)?.configuration.spawnRegion ?? .point },
                set: { region in
                    // This choice removes fields: never drop a rejected draft.
                    guard document.finishEditing() else { return }
                    do {
                        try document.changeSlime(layer, name: WSSSlimeText.text("spawnRegion")) {
                            $0.configuration.spawnRegion = region
                        }
                        editError = nil
                    } catch {
                        editError = EditorErrorPresentation.message(error)
                    }
                }
            )
        ) {
            ForEach(WSSSlimeConfiguration.SpawnRegion.allCases, id: \.self) { region in
                Text(WSSSlimeText.text(region.rawValue)).tag(region)
            }
        }
        .wssReset(
            resets, WSSSlimeText.text("spawnRegion"), "wss.slime.reset.spawnRegion",
            isStandard: isStandard(\.configuration.spawnRegion)
        ) {
            try restore(WSSSlimeText.text("spawnRegion"), \.configuration.spawnRegion)
        }
        if configuration.spawnsInRectangle {
            field(
                "regionWidth", configuration.regionWidth, WSSSlimeConfiguration.regionRange,
                resets: \.configuration.regionWidth
            ) {
                $0.configuration.regionWidth = $1
            }
            field(
                "regionHeight", configuration.regionHeight, WSSSlimeConfiguration.regionRange,
                resets: \.configuration.regionHeight
            ) {
                $0.configuration.regionHeight = $1
            }
            formationsField(configuration.formations)
            if configuration.formations > 1 { caption("formationsTiming") }
            caption("regionHelp")
        }
    }

    private func caption(_ key: String, _ values: Double...) -> some View {
        Text(String(format: WSSSlimeText.text(key), locale: .current, arguments: values))
            .wupsyFont(.caption)
            .foregroundStyle(.secondary)
    }

    // Shared by every setting; there is nothing to set per formation.
    private func formationsField(_ formations: Int) -> some View {
        let title = WSSSlimeText.text("formations")
        let help = WSSSlimeText.text("formationsHelp")
        let range = WSSSlimeFormation.range
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).wupsyFont(.caption).help(help)
                Spacer()
                WSSParameterTextField(
                    value: Float(formations),
                    range: Float(range.lowerBound)...Float(range.upperBound), title: title,
                    maximumFractionDigits: 0, exactValue: Double(formations),
                    exactRange: Double(range.lowerBound)...Double(range.upperBound),
                    commitExact: { value in
                        guard let count = Int(exactly: value), range.contains(count) else {
                            throw WSSSlimeTimingError.formations
                        }
                        try document.changeSlime(layer, name: title) {
                            $0.configuration.formations = count
                        }
                    },
                    onRefusal: { error, entry, typed in
                        document.resolveSlimeRefusal(
                            layer: layer, title: title, shown: Double(formations), entry: entry,
                            typed: typed,
                            error: error,
                            edit: {
                                $0.configuration.formations = Int(typed.rounded())
                            })
                    },
                    commit: { _ in throw WSSSlimeTimingError.formations }
                ).wupsyControlFrame(width: 110)
                    .help(help)
                    .accessibilityIdentifier("wss.slime.formations")
                    .wssFieldReset(
                        resets, title, "wss.slime.reset.formations",
                        isStandard: isStandard(\.configuration.formations)
                    ) {
                        do { try restore(title, \.configuration.formations) } catch {
                            let wanted = standard.configuration.formations
                            guard
                                document.resolveSlimeRefusal(
                                    layer: layer, title: title, shown: Double(formations),
                                    entry: String(wanted), typed: Double(wanted), error: error,
                                    edit: { $0.configuration.formations = wanted })
                            else { throw error }
                        }
                    }
            }
            refusalNotice(for: title)
        }
    }

    private func seedField(_ seed: UInt32) -> some View {
        let title = WSSSlimeText.text("variationSeed")
        return WSSSeedField(
            seed: seed, title: title, rollHelp: WSSSeedText.roll,
            commit: { seed in
                try document.changeSlime(layer, name: title) {
                    $0.configuration.variationSeed = seed
                }
            },
            roll: {
                do {
                    try document.rerollSlimeSeed(layer)
                    editError = nil
                } catch {
                    editError = EditorErrorPresentation.message(error)
                }
            },
            invalid: { WSSSlimeTimingError.seed })
    }

    private func colorField(
        _ key: String, _ color: WSSFogConfiguration.Color,
        property: WritableKeyPath<WSSSlimeConfiguration, WSSFogConfiguration.Color>
    ) -> some View {
        let title = WSSSlimeText.text(key)
        return HStack {
            Text(title).wupsyFont(.caption)
            Spacer()
            WSSNativeSDRColorWell(color: color, title: title) { value in
                do {
                    try document.changeSlime(layer, name: title) {
                        $0.configuration[keyPath: property] = value
                    }
                    editError = nil
                } catch {
                    editError = EditorErrorPresentation.message(error)
                }
            }.wupsyControlFrame(width: 50, height: 24)
                .wssFieldReset(
                    resets, title, "wss.slime.reset." + key,
                    isStandard: isStandard((\WSSSlimeLayer.configuration).appending(path: property))
                ) {
                    try restore(title, (\WSSSlimeLayer.configuration).appending(path: property))
                }
        }
    }

    /// A default that timing or budgets refuse is handled like the same value typed.
    private func resetNumber(
        _ title: String, _ property: WritableKeyPath<WSSSlimeLayer, Float>, shown: Float,
        factor: Float
    ) throws {
        do { try restore(title, property) } catch {
            let wanted = standard[keyPath: property]
            let typed = Double(wanted * factor)
            guard
                document.resolveSlimeRefusal(
                    layer: layer, title: title, shown: Double(shown),
                    entry: WSSParameterNumberPresentation().display(typed), typed: typed,
                    error: error, edit: { $0[keyPath: property] = wanted })
            else { throw error }
        }
    }

    private func field(
        _ key: String, _ value: Float, _ range: ClosedRange<Float>, unit: String? = nil,
        resets property: WritableKeyPath<WSSSlimeLayer, Float>? = nil, factor: Float = 1,
        change: @escaping (inout WSSSlimeLayer, Float) -> Void
    ) -> some View {
        let title = WSSSlimeText.text(key)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).wupsyFont(.caption)
                Spacer()
                WSSParameterTextField(
                    value: value, range: range, title: title, maximumFractionDigits: 3,
                    onRefusal: { error, entry, typed in
                        document.resolveSlimeRefusal(
                            layer: layer, title: title, shown: Double(value), entry: entry,
                            typed: typed, error: error, edit: { change(&$0, Float(typed)) })
                    }
                ) {
                    newValue in
                    try document.changeSlime(layer, name: title) { change(&$0, newValue) }
                }.wupsyControlFrame(width: 100)
                    .wssFieldReset(
                        resets, title, "wss.slime.reset." + key,
                        isStandard: property.map(isStandard) ?? true
                    ) {
                        if let property {
                            try resetNumber(title, property, shown: value, factor: factor)
                        }
                    }
                if let unit { Text(unit).wupsyFont(.caption) }
            }
            refusalNotice(for: title)
        }
    }
}
