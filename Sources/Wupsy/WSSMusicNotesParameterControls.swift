import SwiftUI

enum WSSMusicNotesText {
    static var title: String { text("title") }

    static func text(_ key: String) -> String {
        Localization.string(key: "editor.musicNotes." + key)
    }
}

extension WSSEditorDocument {
    func musicNotesLayer(_ id: WSSLayerID) -> WSSMusicNotesLayer? {
        guard let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .musicNotes(let layer) = state.workingModel.layers[index].content
        else { return nil }
        return layer
    }

    /// Without a seed the model's fixed default stays.
    func addMusicNotes(seed: UInt32? = nil) throws {
        guard permitsStructureEditing, finishEditing(), permitsStructureEditing else { return }
        try maintenance.withMutation {
            var model = try modelAddingMusicNotes()
            if let seed, case .musicNotes(var layer) = model.layers[model.layers.count - 1].content
            {
                layer.notes.seed = seed
                model.layers[model.layers.count - 1].content = .musicNotes(layer)
            }
            var ids = identity
            let id = WSSLayerID()
            ids.layers.append(.init(id: id, effects: []))
            try mutate(model, name: WSSMusicNotesText.title, ids: ids, selected: .layer(id))
            _ = activateTransformMode(id)
        }
    }

    func modelAddingMusicNotes() throws -> WSSSceneDocumentV1 {
        var model = state.workingModel
        guard model.layers.count < 128 else { throw WSSImageImportError.layerLimit }
        let region = WSSSceneDocumentV1.Region(
            x: 0, y: 0, width: Float(model.canvas.width), height: Float(model.canvas.height))
        model.layers.append(.init(content: .musicNotes(.init(region: region))))
        return model
    }

    func resetMusicNotes(_ id: WSSLayerID) throws {
        guard permitsStructureEditing, finishEditing(),
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            var layer = musicNotesLayer(id)
        else { return }
        layer.notes = .init()
        layer.staff = nil
        layer.depth = nil
        layer.perspective = nil
        layer.surface = nil
        layer.relief = nil
        layer.gradient = nil
        layer.placement = nil
        layer.freeSymbol = nil
        layer.anchoredSymbol = nil
        layer.freePosition = nil
        layer.anchorPosition = nil
        layer.alignToPath = nil
        layer.path?.enabled = false
        var model = state.workingModel
        model.layers[index].content = .musicNotes(layer)
        try mutate(model, name: WSSEffectReset.title)
    }

    func changeMusicNotes(
        _ id: WSSLayerID, name: String,
        change: (inout WSSMusicNotesLayer.Configuration) throws -> Void
    ) throws {
        guard permitsStructureEditing, finishParameterInteractions(),
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .musicNotes(var layer) = state.workingModel.layers[index].content
        else { return }
        try change(&layer.notes)
        var model = state.workingModel
        model.layers[index].content = .musicNotes(layer)
        try mutate(model, name: name)
    }
    func changeMusicNotesPlacement(
        _ id: WSSLayerID, name: String, change: (inout WSSMusicNotesLayer) -> Void
    ) throws {
        guard permitsStructureEditing, finishParameterInteractions(),
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            var layer = musicNotesLayer(id)
        else { return }
        change(&layer)
        var model = state.workingModel
        model.layers[index].content = .musicNotes(layer)
        try mutate(model, name: name)
    }

    func setMusicNoteSymbol(_ symbol: WSSMusicNoteSymbol, enabled: Bool, layer: WSSLayerID) throws {
        guard finishEditing() else { return }
        try changeMusicNotes(layer, name: WSSMusicNotesText.text(symbol.rawValue)) { notes in
            if enabled, !notes.symbols.contains(symbol) {
                notes.symbols.append(symbol)
            } else if !enabled, notes.symbols.count > 1 {
                notes.symbols.removeAll { $0 == symbol }
            }
        }
    }

    func setMusicNotesMotion(
        _ parameter: WSSMusicNotesLayer.MotionParameter, value: Double, layer id: WSSLayerID
    ) throws {
        guard parameter.range.contains(value) else {
            throw WSSSceneError.invalid("musicNotes motion parameters")
        }
        let editing =
            musicNotesMotionDrag?.layer == id && musicNotesMotionDrag?.parameter == parameter
        guard permitsStructureEditing, editing || finishParameterInteractions(),
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            var layer = musicNotesLayer(id), parameter.value(in: layer.notes) != value
        else { return }
        let original = editing ? musicNotesMotionDrag?.original : parameter.stored(in: layer.notes)
        let stored = value == parameter.defaultValue ? (original == value ? original : nil) : value
        parameter.set(stored, in: &layer.notes)
        var model = state.workingModel
        model.layers[index].content = .musicNotes(layer)
        try mutate(model, name: WSSMusicNotesText.text(parameter.rawValue), undo: !editing)
    }

    func beginMusicNotesMotion(
        _ parameter: WSSMusicNotesLayer.MotionParameter, layer id: WSSLayerID
    ) -> Bool {
        guard permitsStructureEditing, finishEditing(), let layer = musicNotesLayer(id) else {
            return false
        }
        musicNotesMotionDrag = (id, parameter, parameter.stored(in: layer.notes))
        return true
    }

    func endMusicNotesMotion() {
        guard let drag = musicNotesMotionDrag else { return }
        musicNotesMotionDrag = nil
        guard let index = identity.layers.firstIndex(where: { $0.id == drag.layer }),
            var layer = musicNotesLayer(drag.layer),
            drag.parameter.stored(in: layer.notes) != drag.original
        else { return }
        drag.parameter.set(drag.original, in: &layer.notes)
        var before = state.workingModel
        before.layers[index].content = .musicNotes(layer)
        registerModelUndo(before, name: WSSMusicNotesText.text(drag.parameter.rawValue))
        objectWillChange.send()
    }

}

struct WSSMusicNotesParameterControls: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    /// Opens the group for raised notes at the start; the inspector starts with it closed.
    var expandsRelief = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(WSSMusicNotesText.title).wupsyFont(.headline)
            if let value = document.musicNotesLayer(layer) {
                let notes = value.notes
                placementPicker(value)
                WSSMusicNotesSurfaceControls(
                    document: document, layer: layer, surface: value.surface
                )
                .id(layer)
                WSSMusicNotesReliefControls(
                    document: document, layer: layer, initiallyExpanded: expandsRelief
                )
                .id(layer)
                if value.placementMode == .animatedPath {
                    pathControls(value)
                    perspectiveControls(value)
                    if value.usesActivePath {
                        depthControls(value)
                            .id(layer)
                    }
                    WSSMusicNotesStaffControls(document: document, layer: layer, value: value)
                        .id(layer)
                    field(
                        "count", value: Float(notes.count),
                        range: 0...Float(WSSMusicNotesLayer.maximumCount), digits: 0
                    ) { notes, value in
                        guard value.rounded() == value else {
                            throw WSSSceneError.invalid("musicNotes count")
                        }
                        notes.count = Int(value)
                    }
                    field("size", value: notes.size, range: WSSMusicNotesLayer.sizeRange) {
                        $0.size = $1
                    }
                    field("opacity", value: notes.opacity, range: 0...1) { $0.opacity = $1 }
                    colorControls(value)
                    ForEach(WSSMusicNoteSymbol.allCases, id: \.self) { symbol in
                        let selected = notes.symbols.contains(symbol)
                        let title = WSSMusicNotesText.text(symbol.rawValue)
                        Toggle(
                            title,
                            isOn: Binding(
                                get: { selected },
                                set: { enabled in
                                    perform {
                                        try document.setMusicNoteSymbol(
                                            symbol, enabled: enabled, layer: layer)
                                    }
                                })
                        )
                        .disabled(selected && notes.symbols.count == 1)
                        .accessibilityIdentifier("wss.musicNotes.symbol.\(symbol.rawValue)")
                    }
                    if value.path?.enabled != true {
                        let direction = WSSMusicNotesText.text("direction")
                        Text(direction).wupsyFont(.caption)
                        WSSDirectionGrid(
                            angle: Double(notes.direction), currentTitle: direction,
                            identifierPrefix: "wss.musicNotes.direction."
                        ) { arrow in
                            perform {
                                guard document.finishEditing() else { return }
                                try document.changeMusicNotes(layer, name: direction) {
                                    $0.direction = Float(arrow.rawValue)
                                }
                            }
                        }
                        field("direction", value: notes.direction, range: 0...360) {
                            $0.direction = $1
                        }
                    }
                    WSSMusicNotesSpeedControl(
                        speed: notes.speed, begin: document.finishEditing,
                        commit: { speed in
                            perform {
                                try document.changeMusicNotes(
                                    layer, name: WSSMusicNotesText.text("speed")
                                ) {
                                    $0.speed = speed
                                }
                            }
                        },
                        commitField: { speed in
                            try document.changeMusicNotes(
                                layer, name: WSSMusicNotesText.text("speed")
                            ) {
                                $0.speed = speed
                            }
                        })
                } else {
                    if value.placementMode == .anchoredSingle { pathControls(value) }
                    singleControls(value)
                }
                Text(WSSMusicNotesText.text("gentleMotion")).wupsyFont(.headline)
                toggle("hover", notes: notes, property: \.hover)
                motionControls(.hoverStrength, .hoverFrequency, notes: notes)
                if let single = value.singleSymbol {
                    singleRotationControls(single, value: value)
                } else {
                    toggle("rotation", notes: notes, property: \.rotation)
                    motionControls(.rotationStrength, .rotationFrequency, notes: notes)
                }
                if value.usesSeed { seedField(notes.seed) }
                Button(WSSEffectReset.title) { perform { try document.resetMusicNotes(layer) } }
                if let error { Text(error).wupsyFont(.caption).foregroundStyle(.red) }
            }
        }
        .disabled(!document.permitsStructureEditing)
    }

    private func seedField(_ seed: UInt32) -> some View {
        let title = WSSSeedText.title
        return WSSSeedField(
            seed: seed, title: title, rollHelp: WSSSeedText.roll,
            commit: { value in
                try document.changeMusicNotes(layer, name: title) { $0.seed = value }
            },
            roll: { perform { try document.rerollMusicNotesSeed(layer) } },
            invalid: {
                WSSDocumentError.invalid("music notes seed must be an unsigned 32-bit integer")
            })
    }

    private func depthControls(_ value: WSSMusicNotesLayer) -> some View {
        WSSDepthControls(
            document: document, layer: layer, depth: value.depth,
            change: { name, change in
                try document.changeMusicNotesPlacement(layer, name: name) {
                    guard var depth = $0.depth else { return }
                    change(&depth)
                    $0.depth = depth
                }
            },
            extra: { targets, target in
                if let depth = value.depth {
                    Picker(
                        WSSMusicNotesText.text("depthAppliesTo"),
                        selection: Binding(
                            get: { depth.includesStaff == true },
                            set: { enabled in
                                perform {
                                    guard document.finishEditing() else { return }
                                    try document.changeMusicNotesPlacement(
                                        layer, name: WSSMusicNotesText.text("depthAppliesTo")
                                    ) { $0.depth?.includesStaff = enabled ? true : nil }
                                }
                            })
                    ) {
                        Text(WSSMusicNotesText.text("depthNotesOnly")).tag(false)
                        Text(WSSMusicNotesText.text("depthNotesAndStaff")).tag(true)
                    }
                    .disabled(
                        document.musicNotesLayer(layer)?.staff?.enabled != true
                            || !targets.contains { $0.id == target && $0.visible })
                }
            })
    }

    private func perspectiveControls(_ value: WSSMusicNotesLayer) -> some View {
        WSSPerspectiveControls(
            document: document, perspective: value.perspective ?? .init(),
            unavailable: value.supportsPerspective
                ? nil
                : WSSMusicNotesText.text(
                    value.usesActivePath ? "perspectiveClosed" : "perspectiveNeedsPath"),
            identifier: "wss.musicNotes.perspective", perform: perform,
            change: { name, change in
                try document.changeMusicNotesPlacement(layer, name: name) { layer in
                    var perspective = layer.perspective ?? .init()
                    change(&perspective)
                    layer.perspective = perspective
                }
            },
            extra: { EmptyView() }
        )
    }

    /// The color of the notes or of the single symbol, or a gradient on each of them.
    private func colorControls(_ value: WSSMusicNotesLayer) -> some View {
        let title = WSSMusicNotesText.text("color")
        return WSSColorGradientControls(
            gradient: value.gradient, shownColor: value.shownColor, colorTitle: title,
            subject: .notes, identifierPrefix: "wss.musicNotes.",
            finishEditing: document.finishEditing, perform: perform,
            setColor: { color in
                try document.changeMusicNotesPlacement(layer, name: title) {
                    $0.shownColor = color
                }
            },
            change: { name, change in
                try document.changeMusicNotesPlacement(layer, name: name) {
                    change(&$0.gradient)
                }
            },
            number: { parameter in
                WSSResettableNumber(
                    title: parameter.title, help: parameter.help, unit: parameter.unit,
                    range: parameter.range, value: parameter.value(in: value.gradient),
                    standard: parameter.standard,
                    identifier: ("wss.musicNotes.", parameter.rawValue),
                    rounded: parameter.rounded,
                    set: {
                        try document.setMusicNotesGradient(parameter, value: $0, layer: layer)
                    },
                    begin: { document.beginMusicNotesGradient(parameter, layer: layer) },
                    end: {
                        if document.musicNotesGradientDrag?.parameter == parameter {
                            document.endMusicNotesGradient()
                        }
                    },
                    finishEditing: document.finishEditing, perform: perform
                )
                .id(parameter)
            }
        )
        .id(layer)
    }

    private func placementPicker(_ value: WSSMusicNotesLayer) -> some View {
        Picker(
            WSSMusicNotesText.text("placement"),
            selection: Binding(
                get: { value.placementMode },
                set: { mode in
                    perform {
                        guard document.finishEditing() else { return }
                        if mode == .freeSingle && document.musicNotesPathEditLayer == layer {
                            document.leaveMusicNotesPathEditing(restoreTransform: true)
                        }
                        try document.changeMusicNotesPlacement(
                            layer, name: WSSMusicNotesText.text("placement")
                        ) { $0.placement = mode == .animatedPath ? nil : mode }
                    }
                })
        ) {
            ForEach(WSSMusicNotesLayer.Placement.allCases, id: \.self) { mode in
                Text(WSSMusicNotesText.text(mode.rawValue)).tag(mode)
            }
        }
        .accessibilityIdentifier("wss.musicNotes.placement")
    }

    @ViewBuilder private func singleControls(_ value: WSSMusicNotesLayer) -> some View {
        if let symbol = value.singleSymbol {
            let free = value.placementMode == .freeSingle
            Picker(
                WSSMusicNotesText.text("singleSymbol"),
                selection: Binding(
                    get: { symbol.symbol },
                    set: { next in
                        perform {
                            try changeSingle("singleSymbol", free: free) { $0.symbol = next }
                        }
                    })
            ) {
                ForEach(WSSMusicNoteSymbol.allCases, id: \.self) { note in
                    Text(WSSMusicNotesText.text(note.rawValue)).tag(note)
                }
            }
            singleField("size", value: symbol.size, range: WSSMusicNotesLayer.sizeRange) { next in
                try changeSingle("size", free: free) { $0.size = next }
            }
            singleField("opacity", value: symbol.opacity, range: 0...1) { next in
                try changeSingle("opacity", free: free) { $0.opacity = next }
            }
            colorControls(value)
            if free {
                singleField(
                    "positionX", value: value.singleCenter.x,
                    range: WSSMusicNotesLayer.singlePositionRange
                ) { next in
                    try document.changeMusicNotesPlacement(
                        layer, name: WSSMusicNotesText.text("positionX")
                    ) {
                        $0.freePosition = SIMD2(next, $0.singleCenter.y)
                    }
                }
                singleField(
                    "positionY", value: value.singleCenter.y,
                    range: WSSMusicNotesLayer.singlePositionRange
                ) { next in
                    try document.changeMusicNotesPlacement(
                        layer, name: WSSMusicNotesText.text("positionY")
                    ) {
                        $0.freePosition = SIMD2($0.singleCenter.x, next)
                    }
                }
            } else if value.usesActivePath {
                singleField("anchorPosition", value: value.anchorPosition ?? 50, range: 0...100) {
                    next in
                    try document.changeMusicNotesPlacement(
                        layer, name: WSSMusicNotesText.text("anchorPosition")
                    ) {
                        $0.anchorPosition = next
                    }
                }
                Toggle(
                    WSSMusicNotesText.text("alignToPath"),
                    isOn: Binding(
                        get: { value.alignToPath ?? false },
                        set: { align in
                            perform {
                                guard document.finishEditing() else { return }
                                try document.changeMusicNotesPlacement(
                                    layer, name: WSSMusicNotesText.text("alignToPath")
                                ) { $0.alignToPath = align }
                            }
                        }))
            } else {
                Text(WSSMusicNotesText.text("anchorNeedsPath"))
                    .wupsyFont(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private func singleRotationControls(
        _ single: WSSMusicNotesLayer.SingleSymbol, value: WSSMusicNotesLayer
    ) -> some View {
        let free = value.placementMode == .freeSingle
        let mode = single.effectiveRotationMode(legacyRocking: value.notes.rotation)
        Picker(
            WSSMusicNotesText.text("rotationMode"),
            selection: Binding(
                get: { mode },
                set: { next in
                    perform {
                        guard document.finishEditing() else { return }
                        try changeSingle("rotationMode", free: free) { $0.rotationMode = next }
                    }
                })
        ) {
            Text(WSSMusicNotesText.text("rotationNone")).tag(
                WSSMusicNotesLayer.SingleRotationMode.none)
            Text(WSSMusicNotesText.text("rotation")).tag(
                WSSMusicNotesLayer.SingleRotationMode.rocking)
            Text(WSSMusicNotesText.text("rotationContinuous")).tag(
                WSSMusicNotesLayer.SingleRotationMode.continuous)
        }
        .accessibilityIdentifier("wss.musicNotes.rotationMode")

        if mode == .rocking {
            motionControls(.rotationStrength, .rotationFrequency, notes: value.notes)
        } else if mode == .continuous {
            Picker(
                WSSMusicNotesText.text("spinAxis"),
                selection: Binding(
                    get: { single.spinAxis ?? .imagePlane },
                    set: { axis in
                        perform {
                            guard document.finishEditing() else { return }
                            try changeSingle("spinAxis", free: free) { $0.spinAxis = axis }
                        }
                    })
            ) {
                ForEach(WSSMusicNotesLayer.SpinAxis.allCases, id: \.self) { axis in
                    Text(WSSMusicNotesText.text(axis.rawValue)).tag(axis)
                }
            }
            .accessibilityIdentifier("wss.musicNotes.spinAxis")
            let period = single.spinPeriod ?? WSSMusicNotesLayer.SingleSymbol.defaultSpinPeriod
            let range = WSSMusicNotesLayer.SingleSymbol.spinPeriodRange
            let title = WSSMusicNotesText.text("spinPeriod")
            HStack {
                VStack(alignment: .leading) {
                    Text(title).wupsyFont(.caption)
                    Text("5–300 s").wupsyFont(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                WSSParameterTextField(
                    value: Float(period), range: Float(range.lowerBound)...Float(range.upperBound),
                    title: title, maximumFractionDigits: 3, exactValue: period, exactRange: range,
                    commitExact: { next in
                        try changeSingle("spinPeriod", free: free) { $0.spinPeriod = next }
                    },
                    commit: { _ in }
                ).wupsyControlFrame(width: 85)
            }
            Picker(
                WSSMusicNotesText.text("spinDirection"),
                selection: Binding(
                    get: {
                        single.spinDirection ?? WSSMusicNotesLayer.SingleSymbol.defaultSpinDirection
                    },
                    set: { direction in
                        perform {
                            guard document.finishEditing() else { return }
                            try changeSingle("spinDirection", free: free) {
                                $0.spinDirection = direction
                            }
                        }
                    })
            ) {
                ForEach(WSSMusicNotesLayer.SpinDirection.allCases, id: \.self) { direction in
                    Text(WSSMusicNotesText.text(direction.rawValue)).tag(direction)
                }
            }
        }
    }

    private func changeSingle(
        _ key: String, free: Bool, change: (inout WSSMusicNotesLayer.SingleSymbol) -> Void
    ) throws {
        try document.changeMusicNotesPlacement(layer, name: WSSMusicNotesText.text(key)) { layer in
            var symbol = (free ? layer.freeSymbol : layer.anchoredSymbol) ?? .init()
            change(&symbol)
            if free { layer.freeSymbol = symbol } else { layer.anchoredSymbol = symbol }
        }
    }

    private func singleField(
        _ key: String, value: Float, range: ClosedRange<Float>,
        commit: @escaping (Float) throws -> Void
    ) -> some View {
        let title = WSSMusicNotesText.text(key)
        return HStack {
            Text(title).wupsyFont(.caption)
            Spacer()
            WSSParameterTextField(
                value: value, range: range, title: title, maximumFractionDigits: 3, commit: commit
            ).wupsyControlFrame(width: 100)
        }
    }

    private func motionControls(
        _ strength: WSSMusicNotesLayer.MotionParameter,
        _ frequency: WSSMusicNotesLayer.MotionParameter,
        notes: WSSMusicNotesLayer.Configuration
    ) -> some View {
        ForEach([strength, frequency], id: \.self) { parameter in
            WSSMusicNotesMotionControl(
                document: document, layer: layer, parameter: parameter,
                value: parameter.value(in: notes), perform: perform)
        }
        .id(layer)
    }

    private func pathControls(_ value: WSSMusicNotesLayer) -> some View {
        let enabled = value.path?.enabled == true
        return VStack(alignment: .leading, spacing: 6) {
            Picker(
                WSSMusicNotesText.text("motionMode"),
                selection: Binding(
                    get: { enabled },
                    set: { enabled in
                        document.pathPickerActions.request(
                            .enabled(enabled), in: document, layer: layer, perform: perform)
                    }
                )
            ) {
                Text(WSSMusicNotesText.text("linear")).tag(false)
                Text(WSSMusicNotesText.text("path")).tag(true)
            }.pickerStyle(.segmented)
            WSSPathControls(
                document: document, layer: layer, value: value,
                showsDirection: value.placementMode == .animatedPath, perform: perform
            ) {
                if value.placementMode == .animatedPath && value.hasShortOpenPathFade {
                    Text(WSSMusicNotesText.text("shortPath")).wupsyFont(.caption).foregroundStyle(
                        .secondary)
                }
            }
        }
    }

    private func field(
        _ key: String, value: Float, range: ClosedRange<Float>, digits: Int = 3,
        apply: @escaping (inout WSSMusicNotesLayer.Configuration, Float) throws -> Void
    ) -> some View {
        let title = WSSMusicNotesText.text(key)
        return HStack {
            Text(title).wupsyFont(.caption)
            Spacer()
            WSSParameterTextField(
                value: value, range: range, title: title, maximumFractionDigits: digits
            ) { value in
                try document.changeMusicNotes(layer, name: title) { try apply(&$0, value) }
            }.wupsyControlFrame(width: 100)
        }
    }

    private func toggle(
        _ key: String, notes: WSSMusicNotesLayer.Configuration,
        property: WritableKeyPath<WSSMusicNotesLayer.Configuration, Bool>
    ) -> some View {
        let title = WSSMusicNotesText.text(key)
        return Toggle(
            title,
            isOn: Binding(
                get: { notes[keyPath: property] },
                set: { enabled in
                    perform {
                        guard document.finishEditing() else { return }
                        try document.changeMusicNotes(layer, name: title) {
                            $0[keyPath: property] = enabled
                        }
                    }
                }))
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            if error != nil { error = nil }
        } catch { self.error = EditorErrorPresentation.message(error) }
    }
}

/// Label, range and numeric field above the slider, like the other slider rows.
private struct WSSMusicNotesSpeedControl: View {
    let speed: Float
    let begin: () -> Bool
    let commit: (Float) -> Void
    let commitField: (Float) throws -> Void
    @State private var dragging = false
    @State private var draft: Double?
    private let logRange = log1p(Double(WSSMusicNotesLayer.speedRange.upperBound) / 0.1)

    var body: some View {
        let position = log1p(Double(speed) / 0.1) / logRange
        let shown = draft.map(speed(at:)) ?? speed
        let title = WSSMusicNotesText.text("speed")
        let range = WSSMusicNotesLayer.speedRange
        let bounds = "\(range.lowerBound.formatted())–\(range.upperBound.formatted())"
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                VStack(alignment: .leading) {
                    Text(title).wupsyFont(.caption)
                    Text(bounds).wupsyFont(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                WSSParameterTextField(
                    value: shown, range: range, title: "\(title) (\(bounds))",
                    maximumFractionDigits: 3
                ) { try commitField($0) }.wupsyControlFrame(width: 85)
            }
            WSSFineSlider(
                position: Binding(
                    get: { draft ?? position },
                    set: { value in
                        if dragging {
                            if draft != nil { draft = value }
                        } else if begin() {
                            commit(speed(at: value))
                        }
                    })
            ) {
                Text(title).wupsyFont(.caption)
            } onEditingChanged: { active in
                dragging = active
                if active {
                    if begin() { draft = position }
                } else {
                    if let draft, draft != position { commit(speed(at: draft)) }
                    draft = nil
                }
            }
            .wssSliderValue(Double(shown))
        }
    }

    private func speed(at position: Double) -> Float {
        min(WSSMusicNotesLayer.speedRange.upperBound, Float(0.1 * expm1(position * logRange)))
    }
}

private struct WSSMusicNotesMotionControl: View {
    let document: WSSEditorDocument
    let layer: WSSLayerID
    let parameter: WSSMusicNotesLayer.MotionParameter
    let value: Double
    let perform: (() throws -> Void) -> Void
    @State private var rejectsDrag = false

    var body: some View {
        let title = WSSMusicNotesText.text(parameter.rawValue)
        let range = parameter.range
        let unit = parameter.isStrength ? "%" : "Hz"
        let bounds = "\(range.lowerBound.formatted())–\(range.upperBound.formatted()) \(unit)"
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                VStack(alignment: .leading) {
                    Text(title).wupsyFont(.caption)
                    Text(bounds).wupsyFont(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                WSSParameterTextField(
                    value: Float(value), range: Float(range.lowerBound)...Float(range.upperBound),
                    title: "\(title) (\(bounds))", maximumFractionDigits: 3,
                    exactValue: value, exactRange: range,
                    commitExact: {
                        try document.setMusicNotesMotion(parameter, value: $0, layer: layer)
                    },
                    commit: { _ in }
                ).wupsyControlFrame(width: 85)
            }
            Slider(
                value: Binding(
                    get: { value },
                    set: { next in
                        guard !rejectsDrag else { return }
                        if document.musicNotesMotionDrag == nil, !document.finishEditing() {
                            return
                        }
                        perform {
                            try document.setMusicNotesMotion(parameter, value: next, layer: layer)
                        }
                    }),
                in: range,
                onEditingChanged: { editing in
                    if editing {
                        rejectsDrag = !document.beginMusicNotesMotion(parameter, layer: layer)
                    } else {
                        if document.musicNotesMotionDrag?.parameter == parameter {
                            document.endMusicNotesMotion()
                        }
                        rejectsDrag = false
                    }
                }
            )
            .accessibilityLabel(title)
            .wssSliderValue(value, unit: WSSValueUnit(rawValue: unit) ?? .none)
        }
    }
}
