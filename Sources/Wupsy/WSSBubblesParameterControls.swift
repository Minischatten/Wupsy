import SwiftUI

/// The inspector of a bubble layer: the frequent settings on top, the rest in topic groups.
/// Settings that do not matter for the chosen function are not shown; their stored values
/// stay as they are and return when the function is chosen again.
struct WSSBubblesParameterControls: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    /// Opens every group at the start; the inspector itself starts with all of them closed.
    var expandsGroups = false
    @State private var error: String?
    /// The message about a rejected number of bubbles, shown in the place of its hint.
    @State private var countMessage: String?
    /// A slider for a whole number is being dragged; steps of the keyboard arrive without this.
    @State private var dragging = false

    private typealias Configuration = WSSBubblesConfiguration

    /// Settings without a slider: coordinates and other values that are typed.
    private static let typedOnly: Set<String> = [
        "regionX", "regionY", "regionWidth", "regionHeight", "sourceX", "sourceY", "lineLength",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let bubbles = document.bubblesLayer(layer)?.bubbles {
                Text(WSSBubblesText.title).wupsyFont(.headline)
                general(bubbles)
                group("source") { source(bubbles) }
                group("motion") { motion() }
                group("size") { size() }
                group("material") { material(bubbles) }
                group("film") { film(bubbles) }
                group("refraction") { refraction(bubbles) }
                group("life") { life(bubbles) }
                WSSEffectResetButton(identifier: "bubbles", keeps: .bubblesType, perform: perform) {
                    try document.resetEffect(layer)
                }
                if let error { Text(error).wupsyFont(.caption).foregroundStyle(.red) }
            }
        }
        .disabled(!document.permitsStructureEditing)
    }

    private func group<Content: View>(
        _ key: String, @ViewBuilder _ content: @escaping () -> Content
    )
        -> some View
    {
        WSSInputDisclosureGroup(
            title: WSSBubblesText.text("section." + key), initiallyExpanded: expandsGroups,
            fullWidthHeader: true
        ) {
            VStack(alignment: .leading, spacing: 8) { content() }.wupsyPadding(.top, 4)
        }
    }

    // MARK: Sections

    @ViewBuilder private func general(_ c: Configuration) -> some View {
        caption("preset")
        let types = Configuration.MaterialPreset.allCases.sorted {
            WSSBubblesText.text("preset." + $0.rawValue).localizedCompare(
                WSSBubblesText.text("preset." + $1.rawValue)) == .orderedAscending
        }
        picker(
            "preset",
            selection: Binding<Int>(
                get: { types.firstIndex(of: current.type) ?? 0 },
                set: { index in
                    // Choosing the shown type again must not reset edited values.
                    guard types[index] != current.type else { return }
                    perform { try document.applyBubblesPreset(layer, types[index]) }
                }),
            options: types.enumerated().map {
                (WSSBubblesText.text("preset." + $0.element.rawValue), $0.offset)
            })
        Text(WSSBubblesText.text("presetHint")).wupsyFont(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        count(
            "slots", value: c.slots, range: Configuration.slotRange,
            sliderLimit: document.availableBubbleSlots(for: layer), standard: standard.slots
        ) { $0.slots = $1 }
        // Hint and error share one area of fixed height, so nothing below moves when a
        // message appears or goes.
        ZStack(alignment: .topLeading) {
            Text(WSSBubblesText.text("slotsHint")).foregroundStyle(.secondary)
                .opacity(countMessage == nil ? 1 : 0)
                .accessibilityHidden(countMessage != nil)
                .fixedSize(horizontal: false, vertical: true)
            Text(countMessage ?? " ").foregroundStyle(.red)
                .opacity(countMessage == nil ? 0 : 1)
                .accessibilityHidden(countMessage == nil)
                .accessibilityIdentifier("wss.bubbles.countMessage")
        }
        .wupsyFont(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
        number("opacity", c)
        WSSSeedField(
            seed: c.seed, title: WSSBubblesText.text("seed"),
            rollHelp: WSSBubblesText.text("rollSeed"),
            commit: { value in
                try document.changeBubbles(layer, name: WSSBubblesText.text("seed")) {
                    $0.seed = value
                }
            },
            roll: { perform { try document.rerollBubblesSeed(layer) } },
            invalid: { WSSSlimeTimingError.seed })
        toggle("emptyStart", c.emptyStart) { $0.emptyStart = $1 }
            .wssReset(
                resets, WSSBubblesText.text("emptyStart"), "wss.bubbles.reset.emptyStart",
                isStandard: c.emptyStart == standard.emptyStart
            ) { try reset("emptyStart", \.emptyStart) }
    }

    @ViewBuilder private func source(_ c: Configuration) -> some View {
        caption("sourceType")
        picker(
            "sourceType",
            selection: enumBinding(\.source, WSSBubblesSource.allCases),
            options: WSSBubblesSource.allCases.enumerated().map {
                (WSSBubblesText.text("source." + $0.element.rawValue), $0.offset)
            }
        )
        .wssReset(
            resets, WSSBubblesText.text("sourceType"), "wss.bubbles.reset.source",
            isStandard: c.source == standard.source
        ) { try reset("sourceType", \.source) }
        switch c.source {
        case .scene: EmptyView()
        case .mask: WSSBubblesMaskHint(document: document, layer: layer)
        case .region:
            number("regionX", c)
            number("regionY", c)
            number("regionWidth", c)
            number("regionHeight", c)
        case .line:
            number("sourceX", c)
            number("sourceY", c)
            number("lineLength", c)
            number("lineAngle", c)
            number("spread", c)
        case .point:
            number("sourceX", c)
            number("sourceY", c)
            number("spread", c)
        }
    }

    @ViewBuilder private func motion() -> some View {
        let c = current
        ForEach(
            [
                "direction", "directionSpread", "speed", "speedSpread", "buoyancy",
                "swayAmplitude", "swayFrequency", "turnAmplitude", "turnFrequency", "growth",
            ], id: \.self
        ) { number($0, c) }
    }

    @ViewBuilder private func size() -> some View {
        let c = current
        ForEach(
            [
                "sizeMin", "sizeMax", "sizeSkew", "depthEffect", "wobble", "wobbleFrequency",
                "flatten",
            ], id: \.self
        ) { number($0, c) }
    }

    @ViewBuilder private func material(_ c: Configuration) -> some View {
        ForEach(["bodyOpacity", "rimStrength", "rimPower", "glow"], id: \.self) { number($0, c) }
        HStack {
            let title = WSSBubblesText.text("color")
            Text(title).wupsyFont(.caption)
            Spacer()
            WSSNativeSDRColorWell(
                color: .init(red: Float(c.red), green: Float(c.green), blue: Float(c.blue)),
                title: title
            ) { color in
                perform {
                    try document.changeBubbles(layer, name: title) {
                        $0.red = Double(color.red)
                        $0.green = Double(color.green)
                        $0.blue = Double(color.blue)
                    }
                }
            }.wupsyControlFrame(width: 50, height: 24)
                .wssFieldReset(
                    resets, title, "wss.bubbles.reset.color",
                    isStandard: c.red == standard.red && c.green == standard.green
                        && c.blue == standard.blue
                ) {
                    let fresh = standard
                    try document.changeBubbles(layer, name: title) {
                        $0.red = fresh.red
                        $0.green = fresh.green
                        $0.blue = fresh.blue
                    }
                }
        }
        ForEach(
            [
                "tintAmount", "spatial", "keyLight", "fillLight", "counterLight", "highlightSize",
                "darkRing",
            ], id: \.self
        ) { number($0, c) }
        if c.darkRing > 0 { number("darkRingWidth", c) }
    }

    @ViewBuilder private func film(_ c: Configuration) -> some View {
        caption("filmMode")
        picker(
            "filmMode", selection: enumBinding(\.film, WSSBubblesFilm.allCases),
            options: WSSBubblesFilm.allCases.enumerated().map {
                (WSSBubblesText.text("film." + $0.element.rawValue), $0.offset)
            }
        )
        .wssReset(
            resets, WSSBubblesText.text("filmMode"), "wss.bubbles.reset.film",
            isStandard: c.film == standard.film
        ) { try reset("filmMode", \.film) }
        if c.film != .off {
            ForEach(["filmGain", "filmThickness", "filmSpeed", "filmGradient"], id: \.self) {
                number($0, c)
            }
        }
    }

    @ViewBuilder private func refraction(_ c: Configuration) -> some View {
        caption("refractionMode")
        picker(
            "refractionMode",
            selection: Binding<Int>(
                get: { WSSBubblesRefraction.allCases.firstIndex(of: current.refraction) ?? 0 },
                set: { index in
                    perform {
                        try document.setBubblesRefraction(
                            layer, WSSBubblesRefraction.allCases[index])
                    }
                }),
            options: WSSBubblesRefraction.allCases.enumerated().map {
                (WSSBubblesText.text("refractionOption." + $0.element.rawValue), $0.offset)
            }
        )
        .wssReset(
            resets, WSSBubblesText.text("refractionMode"), "wss.bubbles.reset.refraction",
            isStandard: c.refraction == standard.refraction
        ) { try document.setBubblesRefraction(layer, standard.refraction) }
        if c.refraction != .none {
            number("refractionStrength", c)
            caption("lens")
            picker(
                "lens", selection: enumBinding(\.lens, WSSBubblesLens.allCases),
                options: WSSBubblesLens.allCases.enumerated().map {
                    (WSSBubblesText.text("lens." + $0.element.rawValue), $0.offset)
                }
            )
            .wssReset(
                resets, WSSBubblesText.text("lens"), "wss.bubbles.reset.lens",
                isStandard: c.lens == standard.lens
            ) { try reset("lens", \.lens) }
        }
        if c.refraction == .image { imagePicker(c) }
        if c.refraction == .scene {
            Text(WSSBubblesText.text("sceneHint")).wupsyFont(.caption)
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func imagePicker(_ c: Configuration) -> some View {
        let choices = document.bubbleImageChoices
        caption("refractionImage")
        if choices.isEmpty {
            Text(WSSBubblesText.text("needsImageLayer")).wupsyFont(.caption)
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } else {
            Picker(
                "",
                selection: Binding<String>(
                    get: { current.refractionImage ?? "" },
                    set: { asset in
                        perform {
                            try document.changeBubbles(
                                layer, name: WSSBubblesText.text("refractionImage")
                            ) { $0.refractionImage = asset }
                        }
                    })
            ) {
                ForEach(choices, id: \.asset) { Text($0.title).tag($0.asset) }
            }
            .labelsHidden().pickerStyle(.menu)
            .accessibilityLabel(WSSBubblesText.text("refractionImage"))
        }
    }

    @ViewBuilder private func life(_ c: Configuration) -> some View {
        ForEach(["life", "lifeSpread", "regularity"], id: \.self) { number($0, c) }
        caption("end")
        picker(
            "end", selection: enumBinding(\.end, WSSBubblesEnd.allCases),
            options: WSSBubblesEnd.allCases.enumerated().map {
                (WSSBubblesText.text("end." + $0.element.rawValue), $0.offset)
            }
        )
        .wssReset(
            resets, WSSBubblesText.text("end"), "wss.bubbles.reset.end",
            isStandard: c.end == standard.end
        ) { try reset("end", \.end) }
        if c.end.pops { number("popShare", c) }
        if c.end.pops { number("popDuration", c) }
        if c.end != .leave && (c.end == .fade || c.popShare < 1) { number("fadeFraction", c) }
        if c.end == .tearDroplets {
            count(
                "dropletCount", value: c.dropletCount, range: Configuration.dropletRange,
                sliderLimit: Configuration.dropletRange.upperBound,
                standard: standard.dropletCount
            ) { $0.dropletCount = $1 }
        }
    }

    // MARK: Rows

    private var current: Configuration { document.bubblesLayer(layer)?.bubbles ?? .init() }
    /// Resetting single settings keeps the material, so its own values are the defaults.
    private var standard: Configuration { .standard(current.type) }
    private var resets: WSSResets {
        .init(finishEditing: document.finishEditing, perform: perform)
    }

    private func reset<T>(_ key: String, _ property: WritableKeyPath<Configuration, T>) throws {
        let value = standard[keyPath: property]
        try document.changeBubbles(layer, name: WSSBubblesText.text(key)) {
            $0[keyPath: property] = value
        }
    }

    private func caption(_ key: String) -> some View {
        Text(WSSBubblesText.text(key)).wupsyFont(.caption)
    }

    /// A menu with the label above it: the label never sits beside the control, so the row
    /// cannot change its layout while the animation runs.
    private func picker(
        _ key: String, selection: Binding<Int>, options: [(String, Int)]
    ) -> some View {
        Picker("", selection: selection) {
            ForEach(options, id: \.1) { Text($0.0).tag($0.1) }
        }
        .labelsHidden().pickerStyle(.menu)
        .accessibilityLabel(WSSBubblesText.text(key))
    }

    private func enumBinding<T: Equatable>(
        _ keyPath: WritableKeyPath<Configuration, T>, _ all: [T]
    ) -> Binding<Int> {
        Binding(
            get: { all.firstIndex(of: current[keyPath: keyPath]) ?? 0 },
            set: { index in
                perform {
                    try document.changeBubbles(layer, name: WSSBubblesText.text("section.general"))
                    {
                        $0[keyPath: keyPath] = all[index]
                    }
                }
            })
    }

    private func toggle(
        _ key: String, _ value: Bool, _ set: @escaping (inout Configuration, Bool) -> Void
    )
        -> some View
    {
        Toggle(
            WSSBubblesText.text(key),
            isOn: Binding(
                get: { value },
                set: { newValue in
                    perform {
                        try document.changeBubbles(layer, name: WSSBubblesText.text(key)) {
                            set(&$0, newValue)
                        }
                    }
                })
        ).wupsyFont(.caption)
    }

    /// Label, typed value and, where it helps, a slider below.
    @ViewBuilder private func number(_ name: String, _ c: Configuration) -> some View {
        if let field = Configuration.fields.first(where: { $0.name == name }) {
            let title = WSSBubblesText.text(name)
            let value = c[keyPath: field.keyPath]
            let range = field.range
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title).wupsyFont(.caption)
                    Spacer()
                    WSSParameterTextField(
                        value: Float(value),
                        range: Float(range.lowerBound)...Float(range.upperBound),
                        title: title, maximumFractionDigits: 3, exactValue: value,
                        exactRange: range,
                        commitExact: { newValue in
                            try document.changeBubbles(layer, name: title) {
                                $0[keyPath: field.keyPath] = newValue
                            }
                        },
                        onRefusal: name == "sizeMin" || name == "sizeMax"
                            ? { _, entry, typed in
                                document.resolveBubblesSizeRefusal(
                                    layer: layer, title: title, shown: value, entry: entry,
                                    typed: typed, field: name == "sizeMin" ? .minimum : .maximum)
                            } : nil,
                        commit: { newValue in
                            try document.changeBubbles(layer, name: title) {
                                $0[keyPath: field.keyPath] = Double(newValue)
                            }
                        }
                    ).wupsyControlFrame(width: 100)
                        .wssFieldReset(
                            resets, title, "wss.bubbles.reset." + name,
                            isStandard: value == standard[keyPath: field.keyPath]
                        ) { try resetNumber(name, field.keyPath, shown: value) }
                }
                WSSFieldNoticeView(document: document, layer: layer, field: title)
                if !Self.typedOnly.contains(name) {
                    WSSFineSlider(
                        position: Binding(
                            get: {
                                min(
                                    1,
                                    max(
                                        0,
                                        (value - range.lowerBound)
                                            / (range.upperBound - range.lowerBound)))
                            },
                            set: { position in
                                let newValue =
                                    range.lowerBound + position
                                    * (range.upperBound - range.lowerBound)
                                slide(title) {
                                    $0[keyPath: field.keyPath] = min(
                                        range.upperBound, max(range.lowerBound, newValue))
                                }
                            })
                    ) {
                        Text(title).wupsyFont(.caption)
                    } onEditingChanged: { active in
                        dragging = active
                        if !active { document.endBubblesSlider() }
                    }
                    .wssSliderValue(value, unit: .init(inTitle: title))
                }
            }
        }
    }

    /// The two sizes depend on each other: a refused default is handled like a typed one.
    private func resetNumber(
        _ name: String, _ property: WritableKeyPath<Configuration, Double>, shown: Double
    ) throws {
        do { try reset(name, property) } catch {
            let wanted = standard[keyPath: property]
            guard name == "sizeMin" || name == "sizeMax",
                document.resolveBubblesSizeRefusal(
                    layer: layer, title: WSSBubblesText.text(name), shown: shown,
                    entry: WSSParameterNumberPresentation().display(wanted), typed: wanted,
                    field: name == "sizeMin" ? .minimum : .maximum)
            else { throw error }
        }
    }

    /// A whole number with the same typed field and slider as the other values. The slider
    /// covers the whole range but stops at `sliderLimit`, the part the scene still has free.
    private func count(
        _ name: String, value: Int, range: ClosedRange<Int>, sliderLimit: Int,
        standard: Int,
        _ set: @escaping (inout Configuration, Int) -> Void
    ) -> some View {
        let title = WSSBubblesText.text(name)
        let exact = Double(range.lowerBound)...Double(range.upperBound)
        let span = exact.upperBound - exact.lowerBound
        let commit: (Double) throws -> Void = { newValue in
            let wanted = Int(newValue.rounded())
            if name == "slots", wanted > document.availableBubbleSlots(for: layer) {
                throw WSSBubblesEditError.tooManyBubbles(
                    free: document.availableBubbleSlots(for: layer))
            }
            try document.changeBubbles(layer, name: title) { set(&$0, wanted) }
        }
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).wupsyFont(.caption)
                Spacer()
                WSSParameterTextField(
                    value: Float(value), range: Float(exact.lowerBound)...Float(exact.upperBound),
                    title: title, maximumFractionDigits: 0, exactValue: Double(value),
                    exactRange: exact, commitExact: commit,
                    showMessage: name == "slots" ? { countMessage = $0 } : nil,
                    rangeMessage: name == "slots" ? WSSBubblesText.text("slotsRange") : nil,
                    commit: { try commit(Double($0)) }
                ).wupsyControlFrame(width: 100)
                    .wssFieldReset(
                        resets, title, "wss.bubbles.reset." + name, isStandard: value == standard
                    ) { try commit(Double(standard)) }
            }
            WSSFineSlider(
                position: Binding(
                    get: { min(1, max(0, (Double(value) - exact.lowerBound) / span)) },
                    set: { position in
                        func shown(_ value: Double) -> Double {
                            Double(max(range.lowerBound, min(Int(value.rounded()), sliderLimit)))
                        }
                        let allowed = Int(
                            dragging
                                ? shown(exact.lowerBound + position * span)
                                : WSSFineSliderPosition.value(
                                    after: Double(value), steppedTo: position, in: exact,
                                    rounded: shown))
                        slide(title) { set(&$0, allowed) }
                    })
            ) {
                Text(title).wupsyFont(.caption)
            } onEditingChanged: { active in
                dragging = active
                if !active { document.endBubblesSlider() }
            }
            .wssSliderValue(Double(value), digits: 0)
            .accessibilityIdentifier("wss.bubbles.slider." + name)
        }
    }

    /// A whole drag is one Undo step. Arrow keys and accessibility steps arrive without a drag,
    /// and each of them is a step of its own.
    private func slide(_ title: String, _ change: (inout Configuration) -> Void) {
        perform {
            if dragging {
                try document.dragBubbles(layer, name: title, change: change)
            } else if document.finishEditing() {
                try document.changeBubbles(layer, name: title, change: change)
            }
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            if error != nil { error = nil }
        } catch { self.error = EditorErrorPresentation.message(error) }
    }
}

/// What to do with the painted source. One text that changes with the state of the mask.
private struct WSSBubblesMaskHint: View {
    @ObservedObject var document: WSSEditorDocument
    @ObservedObject var session: WSSMaskCanvasSession
    let layer: WSSLayerID

    init(document: WSSEditorDocument, layer: WSSLayerID) {
        self.document = document
        session = document.maskCanvas
        self.layer = layer
    }

    var body: some View {
        let missing = document.bubblesLayer(layer)?.mask == nil
        let empty = missing || session.emptyBubbleMask
        Text(WSSBubblesText.text(empty ? "maskEmpty" : "maskHint"))
            .wupsyFont(.caption).foregroundStyle(empty ? .primary : .secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("wss.bubbles.maskHint")
    }
}
