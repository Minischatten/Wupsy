import SwiftUI

struct WSSParticlesParameterControls: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    var expandsGroups = false
    @State private var error: String?

    private typealias Particles = WSSParticlesLayer
    private let standard = Particles()
    private var resets: WSSResets {
        .init(finishEditing: document.finishEditing, perform: perform)
    }
    /// The geometry the source type starts with on this canvas.
    private func standardSource(_ kind: WSSParticlesSourceKind) -> Particles.Source {
        (try? .standard(kind, canvas: document.state.workingModel.canvas)) ?? .scene
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let value = document.particlesLayer(layer) {
                Text(WSSParticlesText.text("title")).wupsyFont(.headline)
                group("source", expanded: true) { source(value) }
                group("distribution") { distribution(value) }
                group("motion") { motion(value) }
                group("appearance") { appearance(value) }
                group("color") { colors(value) }
                group("lighting") { lighting(value) }
                if value.source.followsPath {
                    group("band") { lightBand(value.lightBand ?? .init()) }
                    if !value.source.isClosed {
                        group("perspective", title: WSSMusicNotesText.text("perspectiveTitle")) {
                            WSSPerspectiveControls(
                                document: document, perspective: value.perspective ?? .init(),
                                identifier: "wss.particles.perspective", showsHeading: false,
                                perform: perform,
                                change: { name, edit in
                                    try document.changeParticles(layer, name: name) {
                                        var perspective = $0.perspective ?? .init()
                                        edit(&perspective)
                                        $0.perspective = perspective
                                    }
                                },
                                extra: { EmptyView() })
                        }
                    }
                    group("depth", title: WSSMusicNotesText.text("depthTitle")) {
                        WSSDepthControls(
                            document: document, layer: layer, depth: value.depth,
                            showsHeading: false,
                            change: { name, edit in
                                try document.changePathDepth(layer, name: name, change: edit)
                            },
                            extra: { _, _ in EmptyView() })
                    }
                }
                WSSEffectResetButton(
                    identifier: "particles", keeps: .particlesSource, perform: perform
                ) {
                    try document.resetEffect(layer)
                }
                if let error {
                    Text(error).wupsyFont(.caption).foregroundStyle(.red)
                        .accessibilityIdentifier("wss.particles.error")
                }
            }
        }
        .disabled(!document.permitsStructureEditing)
    }

    private func group<Content: View>(
        _ key: String, title: String? = nil, expanded: Bool = false,
        @ViewBuilder _ content: @escaping () -> Content
    ) -> some View {
        WSSInputDisclosureGroup(
            title: title ?? WSSParticlesText.text("section." + key),
            initiallyExpanded: expanded || expandsGroups,
            fullWidthHeader: true
        ) {
            VStack(alignment: .leading, spacing: 8, content: content).wupsyPadding(.top, 4)
        }
    }

    @ViewBuilder private func source(_ value: Particles) -> some View {
        let kind = WSSParticlesSourceKind(value.source)
        picker(
            "sourceType", value: kind, options: WSSParticlesSourceKind.allCases, prefix: "source."
        ) {
            document.requestParticlesSource(layer, to: $0)
        }
        WSSFieldNoticeView(
            document: document, layer: layer, field: WSSParticlesText.text("sourceType"),
            identifier: "wss.particles.sourceNotice")
        if value.lightBand != nil || value.perspective != nil || value.depth != nil {
            Text(WSSParticlesText.text("bandSourceHint"))
                .wupsyFont(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        switch (value.source, standardSource(kind)) {
        case (.rectangle(let frame), .rectangle(let fresh)):
            region(frame, standard: fresh)
        case (.point(let center, let radius), .point(let middle, let standard)):
            forPoint("centerX", center.x, coordinate: 0, standard: middle.x)
            forPoint("centerY", center.y, coordinate: 1, standard: middle.y)
            number("radius", radius, 0...200, unit: .pixels, standard: standard) { layer, radius in
                guard case .point(let center, _) = layer.source else { return }
                layer.source = .point(center: center, radius: radius)
            }
        case (.line(let start, let end, let reverse), .line(let left, let right, let standard)):
            endpoint("startX", start.x, endpoint: 0, axis: 0, standard: left.x)
            endpoint("startY", start.y, endpoint: 0, axis: 1, standard: left.y)
            endpoint("endX", end.x, endpoint: 1, axis: 0, standard: right.x)
            endpoint("endY", end.y, endpoint: 1, axis: 1, standard: right.y)
            if value.motion.kind == .path {
                toggle("reverse", reverse, standard: standard) { layer, reverse in
                    guard case .line(let start, let end, _) = layer.source else { return }
                    layer.source = .line(start: start, end: end, reverse: reverse)
                }
            }
        case (.bezier, _):
            WSSPathControls(
                document: document, layer: layer, value: value,
                showsDirection: value.motion.kind == .path,
                perform: { action in
                    document.showingRefusal(
                        Localization.string(key: "editor.path.notChanged"), action)
                }, hint: { EmptyView() })
        default: EmptyView()
        }
    }

    @ViewBuilder private func region(
        _ frame: WSSSceneDocumentV1.Region, standard: WSSSceneDocumentV1.Region
    ) -> some View {
        let items: [(String, Float, ClosedRange<Float>)] = [
            ("x", frame.x, -1_000_000...1_000_000), ("y", frame.y, -1_000_000...1_000_000),
            ("width", frame.width, 1...8192), ("height", frame.height, 1...8192),
        ]
        let fresh = [standard.x, standard.y, standard.width, standard.height]
        ForEach(items.indices, id: \.self) { i in
            let (key, value, range) = items[i]
            number(key, value, range, unit: .pixels, slider: false, standard: fresh[i]) {
                layer, v in
                guard case .rectangle(let frame) = layer.source else { return }
                layer.source = .rectangle(
                    .init(
                        x: i == 0 ? v : frame.x, y: i == 1 ? v : frame.y,
                        width: i == 2 ? v : frame.width, height: i == 3 ? v : frame.height))
            }
        }
    }

    private func forPoint(_ key: String, _ value: Float, coordinate: Int, standard: Float)
        -> some View
    {
        number(
            key, value, -1_000_000...1_000_000, unit: .pixels, slider: false, standard: standard
        ) { layer, v in
            guard case .point(var center, let radius) = layer.source else { return }
            center[coordinate] = v
            layer.source = .point(center: center, radius: radius)
        }
    }

    private func endpoint(
        _ key: String, _ value: Float, endpoint: Int, axis: Int, standard: Float
    ) -> some View {
        number(
            key, value, -1_000_000...1_000_000, unit: .pixels, slider: false, standard: standard
        ) { layer, v in
            guard case .line(var start, var end, let reverse) = layer.source else { return }
            if endpoint == 0 { start[axis] = v } else { end[axis] = v }
            layer.source = .line(start: start, end: end, reverse: reverse)
        }
    }

    @ViewBuilder private func distribution(_ value: Particles) -> some View {
        number(
            "count", Float(value.count), 0...Float(Particles.maximumCount), digits: 0,
            standard: Float(standard.count)
        ) { $0.count = Int($1) }
        if value.hasParticleSpacingControl {
            picker(
                "spacing", value: value.distribution, standard: standard.distribution,
                options: [.balanced, .random],
                prefix: "spacing."
            ) {
                option in try change("spacing") { $0.distribution = option }
            }
        }
        if value.source.followsPath {
            number("bandWidth", value, \.bandWidth, 0...200, unit: .pixels)
        }
        if (value.count > 0 && value.appearance.opacity > 0)
            || (value.source.followsPath && value.lightBand?.isEffective == true
                && value.lightBand?.hasStructure == true)
        {
            WSSSeedField(
                seed: value.seed, title: WSSSeedText.title, rollHelp: WSSSeedText.roll,
                commit: { seed in
                    try document.changeParticles(layer, name: WSSSeedText.title) { $0.seed = seed }
                },
                roll: { perform { try document.rerollParticlesSeed(layer) } },
                invalid: { WSSSlimeTimingError.seed })
        }
    }

    @ViewBuilder private func motion(_ value: Particles) -> some View {
        let movement = value.motion.kind
        picker(
            "movement", value: movement, standard: standard.motion.kind,
            options: WSSParticlesSourceKind(value.source).movements,
            prefix: "movement."
        ) { kind in try change("movement") { $0.setMovement(kind) } }
        if movement == .path || movement == .directed {
            number("speed", value, \.motion.speed, 0...300, unit: .speed)
            number("speedVariation", value, \.motion.variation, 0...0.75, unit: .percent)
        }
        if movement == .directed {
            number("direction", value, \.motion.direction, -180...180, unit: .degrees)
            number("spread", value, \.motion.spread, 0...90, unit: .degrees)
        }
        if movement == .drift {
            number("driftRadius", value, \.motion.driftRadius, 0...96, unit: .pixels)
            number("driftFrequency", value, \.motion.driftFrequency, 0...1, unit: .frequency)
            number("driftVariation", value, \.motion.driftVariation, 0...0.75, unit: .percent)
        }
        if value.source.followsPath && movement != .directed && value.bandWidth > 0 {
            toggle(
                "crossEnabled", value.motion.crossEnabled, standard: standard.motion.crossEnabled
            ) { $0.motion.crossEnabled = $1 }
            if value.motion.crossEnabled {
                number("crossRadius", value, \.motion.crossRadius, 0...70, unit: .pixels)
                number("crossFrequency", value, \.motion.crossFrequency, 0...1, unit: .frequency)
            }
        }
    }

    @ViewBuilder private func appearance(_ value: Particles) -> some View {
        picker(
            "shape", value: value.appearance.shape, standard: standard.appearance.shape,
            options: [.soft, .sharp, .star, .mixed],
            prefix: "shape."
        ) { choice in try change("shape") { $0.appearance.shape = choice } }
        if value.appearance.shape == .mixed {
            number("stars", value, \.appearance.stars, 0...1, unit: .percent)
        }
        number("size", value, \.appearance.size, 0.5...32, unit: .pixels)
        number("sizeVariation", value, \.appearance.sizeVariation, 0...0.90, unit: .percent)
        number("opacity", value, \.appearance.opacity, 0...1, unit: .percent)
        if value.appearance.opacity > 0 {
            number(
                "opacityVariation", value, \.appearance.opacityVariation, 0...0.90, unit: .percent)
        }
        picker(
            "blend", value: value.appearance.blend, standard: standard.appearance.blend,
            options: [.sourceOver, .additive],
            prefix: "blend."
        ) { mode in try change("blend") { $0.appearance.blend = mode } }
    }

    @ViewBuilder private func colors(_ value: Particles) -> some View {
        color("baseColor", value.appearance.color, standard: standard.appearance.color) {
            $0.appearance.color = $1
        }
        // Turning the gradient off discards its color, so the switch has no reset button.
        toggle("gradient", value.appearance.endColor != nil, standard: nil) { layer, enabled in
            layer.appearance.endColor =
                enabled ? layer.appearance.endColor ?? layer.appearance.color : nil
        }
        if let end = value.appearance.endColor {
            // A new gradient begins with the base color.
            color("endColor", end, standard: value.appearance.color) {
                $0.appearance.endColor = $1
            }
        }
        number("colorVariation", value, \.appearance.colorVariation, 0...1, unit: .percent)
    }

    @ViewBuilder private func lighting(_ value: Particles) -> some View {
        number("glow", value, \.appearance.glow, 0...1, unit: .percent)
        if value.appearance.glow > 0 {
            number("halo", value, \.appearance.halo, 0...48, unit: .pixels)
        }
        number("twinkle", value, \.appearance.twinkle, 0...1, unit: .percent)
        if value.appearance.twinkle > 0 {
            number("frequency", value, \.appearance.frequency, 0...4, unit: .frequency)
        }
    }

    @ViewBuilder private func lightBand(_ value: Particles.LightBand) -> some View {
        let fresh = Particles.LightBand()
        toggle("bandEnabled", value.enabled, standard: fresh.enabled) { layer, enabled in
            layer.editBand { $0.enabled = enabled }
        }
        if value.enabled {
            bandNumber("thickness", value, \.thickness, 0.5...32, unit: .pixels)
            color("bandColor", value.color, standard: fresh.color) { layer, color in
                layer.editBand { $0.color = color }
            }
            bandNumber("opacity", value, \.opacity, 0...1, unit: .percent)
            bandNumber("glow", value, \.glow, 0...1, unit: .percent)
            if value.glow > 0 { bandNumber("halo", value, \.halo, 0...32, unit: .pixels) }
            let freshStructure = Particles.LightBand.Structure()
            let structure = value.structure ?? freshStructure
            toggle(
                "structureEnabled", structure.enabled, standard: freshStructure.enabled
            ) { layer, enabled in
                layer.editStructure { $0.enabled = enabled }
            }
            if structure.enabled {
                picker(
                    "profile", value: structure.profile, standard: freshStructure.profile,
                    options: [.grain, .porous],
                    prefix: "profile."
                ) {
                    profile in try change("profile") { $0.editStructure { $0.profile = profile } }
                }
                number(
                    "strength", structure.strength, 0...1, unit: .percent,
                    standard: freshStructure.strength
                ) { layer, value in
                    layer.editStructure { $0.strength = value }
                }
                number(
                    "structureSize", structure.size, 2...36, unit: .pixels,
                    standard: freshStructure.size
                ) { layer, value in
                    layer.editStructure { $0.size = value }
                }
                number(
                    "softness", structure.softness, 0...1, unit: .percent,
                    standard: freshStructure.softness
                ) { layer, value in
                    layer.editStructure { $0.softness = value }
                }
            }
        }
    }

    private func bandNumber(
        _ key: String, _ value: Particles.LightBand,
        _ field: WritableKeyPath<Particles.LightBand, Float>, _ range: ClosedRange<Float>,
        unit: Unit
    ) -> some View {
        number(
            key, value[keyPath: field], range, unit: unit,
            standard: Particles.LightBand()[keyPath: field], resetKey: "band." + key
        ) { layer, value in
            layer.editBand { $0[keyPath: field] = value }
        }
    }

    private func picker<T: RawRepresentable & Hashable>(
        _ key: String, value: T, standard: T? = nil, options: [T], prefix: String,
        _ apply: @escaping (T) throws -> Void
    ) -> some View where T.RawValue == String {
        let title = WSSParticlesText.text(key)
        return VStack(alignment: .leading, spacing: 4) {
            Text(title).wupsyFont(.caption)
            Picker(
                title,
                selection: Binding(
                    get: { value },
                    set: { choice in
                        perform { if document.finishEditing() { try apply(choice) } }
                    })
            ) {
                ForEach(options, id: \.self) { option in
                    Text(WSSParticlesText.text(prefix + option.rawValue)).tag(option)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .accessibilityIdentifier("wss.particles." + key)
            .wssReset(
                resets, title, "wss.particles.reset." + key,
                isStandard: standard == nil || value == standard
            ) { if let standard { try apply(standard) } }
        }
    }

    private func toggle(
        _ key: String, _ value: Bool, standard: Bool?,
        _ apply: @escaping (inout Particles, Bool) -> Void
    ) -> some View {
        Toggle(
            WSSParticlesText.text(key),
            isOn: Binding(
                get: { value },
                set: { enabled in
                    perform {
                        if document.finishEditing() { try change(key) { apply(&$0, enabled) } }
                    }
                })
        )
        .accessibilityIdentifier("wss.particles." + key)
        .wssReset(
            resets, WSSParticlesText.text(key), "wss.particles.reset." + key,
            isStandard: standard == nil || value == standard
        ) { if let standard { try change(key) { apply(&$0, standard) } } }
    }

    private func color(
        _ key: String, _ value: WSSFogConfiguration.Color, standard: WSSFogConfiguration.Color,
        _ apply: @escaping (inout Particles, WSSFogConfiguration.Color) -> Void
    ) -> some View {
        let title = WSSParticlesText.text(key)
        return HStack {
            Text(title).wupsyFont(.caption)
            Spacer()
            WSSNativeSDRColorWell(color: value, title: title) { value in
                perform { if document.finishEditing() { try change(key) { apply(&$0, value) } } }
            }.wupsyControlFrame(width: 50, height: 24)
                .wssFieldReset(
                    resets, title, "wss.particles.reset." + key, isStandard: value == standard
                ) { try change(key) { apply(&$0, standard) } }
        }
    }

    fileprivate enum Unit: String {
        case pixels, speed, percent, degrees, frequency
    }

    private func number(
        _ key: String, _ value: Particles, _ field: WritableKeyPath<Particles, Float>,
        _ range: ClosedRange<Float>, unit: Unit
    ) -> some View {
        number(
            key, value[keyPath: field], range, unit: unit, standard: standard[keyPath: field]
        ) { $0[keyPath: field] = $1 }
    }

    private func number(
        _ key: String, _ value: Float, _ range: ClosedRange<Float>, unit: Unit? = nil,
        slider: Bool = true, digits: Int = 3, standard: Float,
        resetKey: String? = nil, _ apply: @escaping (inout Particles, Float) -> Void
    ) -> some View {
        let title = WSSParticlesText.text(key)
        let display =
            unit.map { title + " (" + WSSParticlesText.text("unit." + $0.rawValue) + ")" } ?? title
        let factor: Float = unit == .percent ? 100 : 1
        return WSSParticlesNumber(
            title: display, value: value * factor,
            range: range.lowerBound * factor...range.upperBound * factor,
            digits: digits, slider: slider,
            begin: { document.beginParticlesSlider(layer, key: key) },
            update: { input in
                try document.dragParticlesSlider(layer, key: key) { apply(&$0, input / factor) }
            },
            end: {
                if document.particlesSlider?.layer == layer && document.particlesSlider?.key == key
                {
                    document.endParticlesSlider()
                }
            },
            finishEditing: document.finishEditing,
            commit: { input in
                guard digits != 0 || input == input.rounded() else {
                    throw WSSParticlesIntegerInputError()
                }
                try change(key) { apply(&$0, input / factor) }
            },
            perform: perform, resets: resets, isStandard: value == standard,
            reset: { try change(key) { apply(&$0, standard) } }, key: key,
            resetKey: resetKey ?? key
        )
    }

    private func change(_ key: String, _ action: (inout Particles) -> Void) throws {
        try document.changeParticles(layer, name: WSSParticlesText.text(key), action)
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            error = nil
        } catch { self.error = EditorErrorPresentation.message(error) }
    }
}

extension WSSParticlesLayer {
    fileprivate var hasParticleSpacingControl: Bool {
        if case .point(_, 0) = source {
            return appearance.endColor != nil && motion.kind != .directed
        }
        return true
    }

    fileprivate mutating func editBand(_ edit: (inout LightBand) -> Void) {
        var band = lightBand ?? .init()
        edit(&band)
        lightBand = band
    }

    fileprivate mutating func editStructure(_ edit: (inout LightBand.Structure) -> Void) {
        editBand {
            var structure = $0.structure ?? .init()
            edit(&structure)
            $0.structure = structure
        }
    }
}

private struct WSSParticlesIntegerInputError: LocalizedError {
    var errorDescription: String? { WSSParticlesText.text("integerError") }
}

private struct WSSParticlesNumber: View {
    let title: String
    let value: Float
    let range: ClosedRange<Float>
    let digits: Int
    let slider: Bool
    let begin: () -> Bool
    let update: (Float) throws -> Void
    let end: () -> Void
    let finishEditing: () -> Bool
    let commit: (Float) throws -> Void
    let perform: (() throws -> Void) -> Void
    let resets: WSSResets
    let isStandard: Bool
    let reset: () throws -> Void
    let key: String
    /// The light band has settings with the same names as the particles.
    let resetKey: String
    @State private var dragging = false
    @State private var rejectedDrag = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).wupsyFont(.caption)
                Spacer()
                WSSParameterTextField(
                    value: value, range: range, title: title,
                    maximumFractionDigits: digits,
                    commit: commit
                ).wupsyControlFrame(width: 102)
                    .accessibilityIdentifier("wss.particles." + key)
                    .wssFieldReset(
                        resets, title, "wss.particles.reset." + resetKey, isStandard: isStandard,
                        reset: reset)
            }
            if slider {
                let span = range.upperBound - range.lowerBound
                WSSFineSlider(
                    position: Binding(
                        get: { Double((value - range.lowerBound) / span) },
                        set: { fraction in
                            guard !rejectedDrag else { return }
                            let v = range.lowerBound + Float(fraction) * span
                            let candidate = digits == 0 ? v.rounded() : v
                            if dragging {
                                perform { try update(candidate) }
                            } else if finishEditing() {
                                perform { try commit(candidate) }
                            }
                        }
                    ), label: { Text(title) },
                    onEditingChanged: { active in
                        if active {
                            rejectedDrag = !begin()
                            dragging = !rejectedDrag
                        } else {
                            if dragging { end() }
                            dragging = false
                            rejectedDrag = false
                        }
                    }
                )
                .wssSliderValue(Double(value), unit: .init(inTitle: title), digits: digits)
                .accessibilityIdentifier("wss.particles." + key)
                .onDisappear {
                    if dragging { end() }
                }
            }
        }
    }
}
