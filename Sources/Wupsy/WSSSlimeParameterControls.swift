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
        let size = WSSSlimeLayer.newSourceSize
        let transform = WSSSceneDocumentV1.Transform(
            center: [
                Float(model.canvas.width) * 0.5,
                Float(model.canvas.height) * (1 - 83.0 / 360.0),
            ],
            size: [size, size])
        let phases = model.layers.compactMap { node -> Float? in
            guard case .slime(let layer) = node.content else { return nil }
            return layer.configuration.cycleOffset
        }
        var configuration = WSSSlimeConfiguration()
        configuration.cycleOffset = WSSSlimeConfiguration.nextCycleOffset(occupied: phases)
        model.layers.append(
            .init(
                content: .slime(
                    .init(
                        transform: transform, configuration: configuration))))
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
        field("widthVariation", slime.configuration.sizeVariation * 100, 0...50) {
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
                parameter.rawValue, slime.configuration[keyPath: parameter.keyPath], parameter.range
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
        if slime.configuration.flowEnd == .drip {
            field(
                "dropSize", slime.configuration.dropSize,
                WSSSlimeConfiguration.Value.dropSize.range
            ) {
                $0.configuration.dropSize = $1
            }
            if slime.configuration.variesSize {
                let sizes = slime.configuration.dropSizeBounds
                caption("dropSizes", Double(sizes.lowerBound), Double(sizes.upperBound))
            }
            field(
                "direction", slime.configuration.direction,
                WSSSlimeConfiguration.Value.direction.range
            ) {
                $0.configuration.direction = $1
            }
            field(
                "flowDistance", slime.configuration.distance,
                WSSSlimeConfiguration.Value.distance.range
                    .lowerBound...slime.distanceInspectorLimit(
                        canvas: document.state.workingModel.canvas)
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
        refusalNotice(for: WSSSlimeText.text("timing"))
        let fixed = slime.configuration.timing == .fixedInterval
        if fixed || revealsInterval {
            field(
                "emissionInterval", slime.configuration.dropInterval,
                WSSSlimeConfiguration.intervalRange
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
            field("intervalVariation", slime.configuration.intervalVariation * 100, 0...50) {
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
                "extraWait", slime.configuration.extraWait, WSSSlimeConfiguration.extraWaitRange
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
            parameter.range.lowerBound * factor...parameter.range.upperBound * factor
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
        refusalNotice(for: WSSSlimeText.text("timing"))
        if slime.configuration.timing == .fixedInterval {
            field(
                "dropInterval", slime.configuration.dropInterval,
                WSSSlimeConfiguration.intervalRange
            ) {
                $0.configuration.dropInterval = $1
            }
            field(
                "intervalVariation", slime.configuration.intervalVariation * 100, 0...50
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
                WSSSlimeConfiguration.extraWaitRange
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
        field("anchorX", slime.transform.center[0], -1_000_000...1_000_000) {
            $0.transform.center[0] = $1
        }
        field("anchorY", slime.transform.center[1], -1_000_000...1_000_000) {
            $0.transform.center[1] = $1
        }
        ForEach(0..<2, id: \.self) { axis in
            let size = slime.transform.size[axis] * slime.transform.scale[axis]
            field(axis == 0 ? "sizeX" : "sizeY", size, WSSSlimeLayer.sizeRange) {
                $0.transform.size[axis] = $1
                $0.transform.scale[axis] = 1
            }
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
                    : parameter.range
            ) {
                $0.configuration[keyPath: parameter.keyPath] = $1
            }
            if parameter == .dropSize {
                field(
                    "sizeVariation", slime.configuration.sizeVariation * 100, 0...50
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
        field(
            "refractionStrength", (configuration.refractionStrength * 100).rounded(), 0...100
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
        if configuration.spawnsInRectangle {
            field("regionWidth", configuration.regionWidth, WSSSlimeConfiguration.regionRange) {
                $0.configuration.regionWidth = $1
            }
            field("regionHeight", configuration.regionHeight, WSSSlimeConfiguration.regionRange) {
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
        let range = WSSSlimeFormation.range
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).wupsyFont(.caption)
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
            }
            refusalNotice(for: title)
        }
        .help(WSSSlimeText.text("formationsHelp"))
        .accessibilityIdentifier("wss.slime.formations")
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
        }
    }

    private func field(
        _ key: String, _ value: Float, _ range: ClosedRange<Float>, unit: String? = nil,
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
                if let unit { Text(unit).wupsyFont(.caption) }
            }
            refusalNotice(for: title)
        }
    }
}
