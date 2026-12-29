import SwiftUI

extension WSSMusicNotesRelief {
    static func text(_ key: String) -> String { WSSMusicNotesText.text("relief." + key) }

    /// Starting values for the material of raised notes. Nothing about a preset is stored:
    /// color, metallic effect and gloss stay free afterwards.
    enum Material: String, CaseIterable {
        case gold, silver, copper, lacquer, matte

        /// Metals bring their color. Lacquer and matte are finishes and keep the note color.
        var color: WSSFogConfiguration.Color? {
            switch self {
            case .gold: .init(red: 0.89, green: 0.66, blue: 0.26)
            case .silver: .init(red: 0.86, green: 0.87, blue: 0.89)
            case .copper: .init(red: 0.86, green: 0.5, blue: 0.35)
            case .lacquer, .matte: nil
            }
        }
        var metallic: Double { color == nil ? 0 : 1 }
        var gloss: Double {
            switch self {
            case .gold: 0.82
            case .silver: 0.85
            case .copper: 0.8
            case .lacquer: 0.95
            case .matte: 0.1
            }
        }
    }

    /// A number of the inspector. Shares are shown in percent.
    enum Parameter: String, CaseIterable {
        case metallic, gloss
        case width, height
        case lightDirection, lightIntensity, lightReflection
        case shadowOpacity, shadowDistance, shadowSoftness
        case outlineWidth
        case patternStrength, patternSize, patternDirection
        /// The same three numbers of a custom pattern, stored with its picture.
        case pictureStrength, pictureSize, pictureDirection

        var title: String {
            switch self {
            case .pictureStrength: Self.patternStrength.title
            case .pictureSize: Self.patternSize.title
            case .pictureDirection: Self.patternDirection.title
            default: text(rawValue)
            }
        }
        var help: String { text(rawValue + "Help") }

        private var bounds: ClosedRange<Double> {
            switch self {
            case .metallic, .gloss, .shadowOpacity: 0...1
            case .width: WSSMusicNotesRelief.widthRange
            case .height: WSSMusicNotesRelief.heightRange
            case .lightDirection: 0...360
            case .lightIntensity: Light.intensityRange
            case .lightReflection: Light.reflectionRange
            case .shadowDistance: Shadow.distanceRange
            case .shadowSoftness: Shadow.softnessRange
            case .outlineWidth: Outline.widthRange
            case .patternStrength: WSSReliefPattern.strengthRange
            case .patternSize: WSSReliefPattern.sizeRange
            case .patternDirection: WSSReliefPattern.directionRange
            case .pictureStrength: WSSReliefPattern.strengthRange
            case .pictureSize: WSSReliefPattern.Picture.sizeRange
            case .pictureDirection: WSSReliefPattern.Picture.directionRange
            }
        }
        private var isAngle: Bool {
            self == .lightDirection || self == .patternDirection || self == .pictureDirection
        }
        private var scale: Double { isAngle ? 1 : 100 }
        var unit: String { isAngle ? "°" : "%" }

        /// In the unit of the inspector.
        var range: ClosedRange<Double> {
            Self.tidy(bounds.lowerBound * scale)...Self.tidy(bounds.upperBound * scale)
        }
        var hasSlider: Bool { self != .lightDirection }

        /// Removes the binary remainder of the conversion to percent.
        private static func tidy(_ value: Double) -> Double { (value * 1e9).rounded() / 1e9 }

        func value(in relief: WSSMusicNotesRelief) -> Double {
            let stored =
                switch self {
                case .metallic: relief.metallic
                case .gloss: relief.gloss
                case .width: relief.width
                case .height: relief.height
                case .lightDirection: relief.light.direction
                case .lightIntensity: relief.light.intensity
                case .lightReflection: relief.light.reflection
                case .shadowOpacity: (relief.shadow ?? .init()).opacity
                case .shadowDistance: (relief.shadow ?? .init()).distance
                case .shadowSoftness: (relief.shadow ?? .init()).softness
                case .outlineWidth: (relief.outline ?? .init()).width
                case .patternStrength: (relief.pattern ?? .init()).strength
                case .patternSize: (relief.pattern ?? .init()).size
                case .patternDirection: (relief.pattern ?? .init()).direction
                case .pictureStrength:
                    relief.pattern?.picture?.strength ?? WSSReliefPattern.Picture.standard.strength
                case .pictureSize:
                    relief.pattern?.picture?.size ?? WSSReliefPattern.Picture.standard.size
                case .pictureDirection:
                    relief.pattern?.picture?.direction
                        ?? WSSReliefPattern.Picture.standard.direction
                }
            return Self.tidy(stored * scale)
        }

        func set(_ shown: Double, in relief: inout WSSMusicNotesRelief) {
            let value = min(max(shown / scale, bounds.lowerBound), bounds.upperBound)
            switch self {
            case .metallic: relief.metallic = value
            case .gloss: relief.gloss = value
            case .width: relief.width = value
            case .height: relief.height = value
            case .lightDirection: relief.light.direction = value
            case .lightIntensity: relief.light.intensity = value
            case .lightReflection: relief.light.reflection = value
            case .shadowOpacity: relief.shadow = (relief.shadow ?? .init()).with(\.opacity, value)
            case .shadowDistance:
                relief.shadow = (relief.shadow ?? .init()).with(\.distance, value)
            case .shadowSoftness:
                relief.shadow = (relief.shadow ?? .init()).with(\.softness, value)
            case .outlineWidth: relief.outline = (relief.outline ?? .init()).with(\.width, value)
            case .patternStrength:
                relief.pattern = (relief.pattern ?? .init()).with(\.strength, value)
            case .patternSize: relief.pattern = (relief.pattern ?? .init()).with(\.size, value)
            case .patternDirection:
                relief.pattern = (relief.pattern ?? .init()).with(\.direction, value)
            case .pictureStrength: relief.pattern?.picture?.strength = value
            case .pictureSize: relief.pattern?.picture?.size = value
            case .pictureDirection: relief.pattern?.picture?.direction = value
            }
        }

        /// The edge width starts differently for every profile, a pattern for every kind.
        func defaultValue(for relief: WSSMusicNotesRelief) -> Double {
            var standard = WSSMusicNotesRelief()
            standard.width = relief.profile.defaultWidth
            standard.pattern = relief.pattern.map { WSSReliefPattern($0.kind) }
            return value(in: standard)
        }

        /// Slider positions become plain numbers.
        func rounded(_ shown: Double) -> Double {
            let steps: Double =
                range.upperBound <= 10 ? 1000 : self == .width || self == .patternSize ? 100 : 10
            return min(max((shown * steps).rounded() / steps, range.lowerBound), range.upperBound)
        }
    }

    /// Changes the profile. A width the user has not changed follows it.
    mutating func choose(_ next: Profile) {
        if width == profile.defaultWidth { width = next.defaultWidth }
        profile = next
    }
}

extension WSSMusicNotesRelief.Shadow {
    fileprivate func with(_ key: WritableKeyPath<Self, Double>, _ value: Double) -> Self {
        var next = self
        next[keyPath: key] = value
        return next
    }
}

extension WSSMusicNotesRelief.Outline {
    fileprivate func with(_ key: WritableKeyPath<Self, Double>, _ value: Double) -> Self {
        var next = self
        next[keyPath: key] = value
        return next
    }
}

extension WSSReliefPattern {
    fileprivate func with(_ key: WritableKeyPath<Self, Double>, _ value: Double) -> Self {
        var next = self
        next[keyPath: key] = value
        return next
    }
}

extension WSSMusicNotesLayer {
    /// The color shown in the inspector: that of the notes, or of the single symbol.
    var shownColor: WSSFogConfiguration.Color {
        get { singleSymbol?.color ?? notes.color }
        set {
            switch placementMode {
            case .animatedPath: notes.color = newValue
            case .freeSingle:
                var symbol = freeSymbol ?? .init()
                symbol.color = newValue
                freeSymbol = symbol
            case .anchoredSingle:
                var symbol = anchoredSymbol ?? .init()
                symbol.color = newValue
                anchoredSymbol = symbol
            }
        }
    }

    var showsTrebleClef: Bool {
        singleSymbol.map { $0.symbol == .trebleClef } ?? notes.symbols.contains(.trebleClef)
    }
}

extension WSSEditorDocument {
    /// Turning the relief on for the first time starts with gold. Later its settings return.
    func setMusicNotesReliefEnabled(_ enabled: Bool, layer id: WSSLayerID) throws {
        guard finishEditing() else { return }
        try changeMusicNotesReliefLayer(id, name: WSSMusicNotesRelief.text("title")) { layer in
            if layer.sharedRelief != nil {
                layer.sharedRelief?.enabled = enabled
            } else if enabled {
                layer.apply(.gold)
            }
        }
    }

    func applyMusicNotesMaterial(
        _ material: WSSMusicNotesRelief.Material, layer id: WSSLayerID
    ) throws {
        guard finishEditing() else { return }
        try changeMusicNotesReliefLayer(id, name: WSSMusicNotesRelief.text("material")) {
            if $0.sharedRelief != nil { $0.apply(material) }
        }
    }

    /// Back to the starting values of the relief. It stays on; the color is untouched.
    func resetMusicNotesRelief(_ id: WSSLayerID) throws {
        guard finishEditing() else { return }
        try changeMusicNotesReliefLayer(id, name: WSSMusicNotesRelief.text("reset")) {
            if $0.sharedRelief != nil { $0.resetRelief() }
        }
    }

    func changeMusicNotesRelief(
        _ id: WSSLayerID, name: String, change: (inout WSSMusicNotesRelief) -> Void
    ) throws {
        try changeMusicNotesReliefLayer(id, name: name) { layer in
            guard var relief = layer.sharedRelief else { return }
            change(&relief)
            layer.sharedRelief = relief
        }
    }

    func setMusicNotesRelief(
        _ parameter: WSSMusicNotesRelief.Parameter, value: Double, layer id: WSSLayerID
    ) throws {
        guard parameter.range.contains(value) else {
            throw WSSDocumentError.invalid("musicNotes.relief")
        }
        guard let relief = materialLayer(id)?.sharedRelief, parameter.value(in: relief) != value
        else { return }
        let drag = musicNotesReliefDrag.map { $0.layer == id && $0.parameter == parameter } == true
        try changeMusicNotesReliefLayer(
            id, name: parameter.title, drag: drag
        ) { layer in
            guard var relief = layer.sharedRelief else { return }
            parameter.set(value, in: &relief)
            layer.sharedRelief = relief
        }
    }

    func beginMusicNotesRelief(
        _ parameter: WSSMusicNotesRelief.Parameter, layer id: WSSLayerID
    ) -> Bool {
        guard permitsStructureEditing, finishEditing(), materialLayer(id)?.sharedRelief != nil
        else {
            return false
        }
        musicNotesReliefDrag = (id, parameter, state.workingModel)
        return true
    }

    /// One Undo step for the whole slider drag.
    func endMusicNotesRelief() {
        guard let drag = musicNotesReliefDrag else { return }
        musicNotesReliefDrag = nil
        guard drag.original != state.workingModel else { return }
        registerModelUndo(
            drag.original, name: drag.parameter.title)
        objectWillChange.send()
    }

    private func changeMusicNotesReliefLayer(
        _ id: WSSLayerID, name: String, drag: Bool = false,
        change: (inout any WSSMaterialLayer) -> Void
    ) throws {
        guard permitsStructureEditing, drag || finishParameterInteractions(),
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            let original = materialLayer(id)
        else { return }
        var layer = original
        change(&layer)
        guard layer.content != original.content else { return }
        try layer.sharedRelief?.validate()
        var model = state.workingModel
        model.layers[index].content = layer.content
        try mutate(model, name: name, undo: !drag)
    }
}

/// The collapsible group for raised shapes. Settings that have no effect are not shown;
/// their stored values stay and return with the option.
struct WSSMusicNotesReliefControls: View {
    private typealias Relief = WSSMusicNotesRelief
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    var initiallyExpanded = false
    @State private var error: Error?
    @State private var choosingPicture = false

    private let standard = Relief()
    private var resets: WSSResets {
        .init(finishEditing: document.finishEditing, perform: perform)
    }
    private var current: (any WSSMaterialLayer)? { document.materialLayer(layer) }
    private var subject: WSSMaterialSubject { current?.materialSubject ?? .notes }

    var body: some View {
        WSSInputDisclosureGroup(
            title: subject.relief("title"), initiallyExpanded: initiallyExpanded,
            fullWidthHeader: true
        ) {
            VStack(alignment: .leading, spacing: 8) {
                toggle("enabled", get: { $0.enabled }) {
                    try document.setMusicNotesReliefEnabled($0, layer: layer)
                }
                if let value = current, let relief = value.sharedRelief, relief.enabled {
                    material(value)
                    heading("edge")
                    profile(relief)
                    if document.textLayer(layer) == nil {
                        number(.width, relief)
                    } else {
                        WSSTextEdgeWidth(document: document, layer: layer, perform: perform)
                    }
                    number(.height, relief)
                    if value.showsTrebleClef { clef(relief) }
                    pattern(value, relief)
                    heading("light")
                    direction(relief)
                    number(.lightIntensity, relief)
                    number(.lightReflection, relief)
                    heading("extras")
                    toggle("shadow", get: { $0.shadow?.enabled == true }) { enabled in
                        try change("shadow") {
                            var shadow = $0.shadow ?? .init()
                            shadow.enabled = enabled
                            $0.shadow = shadow
                        }
                    }
                    if relief.shadow?.enabled == true {
                        number(.shadowOpacity, relief)
                        number(.shadowDistance, relief)
                        number(.shadowSoftness, relief)
                    }
                    toggle("outline", get: { $0.outline?.enabled == true }) { enabled in
                        try change("outline") {
                            var outline = $0.outline ?? .init()
                            outline.enabled = enabled
                            $0.outline = outline
                        }
                    }
                    if relief.outline?.enabled == true { number(.outlineWidth, relief) }
                    Button(subject.relief("reset")) {
                        perform { try document.resetMusicNotesRelief(layer) }
                    }
                    .help(subject.relief("resetHelp"))
                    .accessibilityHint(subject.relief("resetHelp"))
                    .accessibilityIdentifier("wss.musicNotes.relief.reset")
                }
                if let error {
                    WSSRefusalText(error: error)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .wupsyPadding(.top, 4)
        }
    }

    // MARK: Sections

    @ViewBuilder private func material(_ value: any WSSMaterialLayer) -> some View {
        if let relief = value.sharedRelief {
            heading("materialSection")
            caption("material")
            Picker(
                subject.relief("material"),
                selection: Binding<Relief.Material?>(
                    get: { current?.reliefMaterial },
                    set: { next in
                        guard let next, next != current?.reliefMaterial else { return }
                        perform { try document.applyMusicNotesMaterial(next, layer: layer) }
                    })
            ) {
                if value.reliefMaterial == nil {
                    Text(subject.relief("material.individual")).tag(Relief.Material?.none)
                }
                ForEach(Relief.Material.allCases, id: \.self) { material in
                    Text(subject.relief("material." + material.rawValue))
                        .tag(Relief.Material?.some(material))
                }
            }
            .labelsHidden().frame(maxWidth: .infinity)
            .help(subject.relief("materialHint"))
            .accessibilityHint(subject.relief("materialHint"))
            .accessibilityIdentifier("wss.musicNotes.relief.material")
            Text(subject.relief("materialHint")).wupsyFont(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            number(.metallic, relief)
            number(.gloss, relief)
        }
    }

    @ViewBuilder private func profile(_ relief: Relief) -> some View {
        caption("profile")
        Picker(
            subject.relief("profile"),
            selection: choice(relief.profile, "profile") { $0.choose($1) }
        ) {
            ForEach(Relief.Profile.allCases, id: \.self) {
                Text(subject.relief("profile." + $0.rawValue)).tag($0)
            }
        }
        .labelsHidden().frame(maxWidth: .infinity)
        .accessibilityIdentifier("wss.musicNotes.relief.profile")
        .wssReset(
            resets, subject.relief("profile"), "wss.musicNotes.relief.reset.profile",
            isStandard: relief.profile == standard.profile
        ) { try change("profile") { $0.choose(standard.profile) } }
    }

    @ViewBuilder private func clef(_ relief: Relief) -> some View {
        caption("clef")
        Picker(subject.relief("clef"), selection: choice(relief.clef, "clef") { $0.clef = $1 }) {
            ForEach(Relief.Clef.allCases, id: \.self) {
                Text(subject.relief("clef." + $0.rawValue)).tag($0)
            }
        }
        .labelsHidden().frame(maxWidth: .infinity)
        .help(subject.relief("clefHelp"))
        .accessibilityHint(subject.relief("clefHelp"))
        .accessibilityIdentifier("wss.musicNotes.relief.clef")
        .wssReset(
            resets, subject.relief("clef"), "wss.musicNotes.relief.reset.clef",
            isStandard: relief.clef == standard.clef
        ) { try change("clef") { $0.clef = standard.clef } }
    }

    @ViewBuilder private func pattern(_ value: any WSSMaterialLayer, _ relief: Relief) -> some View
    {
        heading("patternSection")
        toggle(
            "pattern", get: { $0.pattern?.enabled == true },
            set: { enabled in
                try change("pattern") {
                    var pattern = $0.pattern ?? .init()
                    pattern.enabled = enabled
                    $0.pattern = pattern
                }
            })
        if let pattern = relief.pattern, pattern.enabled {
            caption("patternKind")
            Picker(
                subject.relief("patternKind"),
                selection: kind(pattern)
            ) {
                ForEach(WSSReliefPattern.Kind.allCases, id: \.self) {
                    Text(subject.relief("pattern." + $0.rawValue)).tag($0)
                }
            }
            .labelsHidden().frame(maxWidth: .infinity)
            .accessibilityIdentifier("wss.musicNotes.relief.patternKind")
            .noteTexturePicker(isPresented: $choosingPicture, select: choosePicture)
            .wssReset(
                resets, subject.relief("patternKind"), "wss.musicNotes.relief.reset.patternKind",
                isStandard: pattern.kind == WSSReliefPattern().kind
            ) { try change("patternKind") { $0.pattern?.choose(WSSReliefPattern().kind) } }
            if pattern.kind == .custom {
                picture(pattern)
            } else {
                presets(pattern, value, relief)
            }
            if document.textLayer(layer) != nil {
                WSSTextAreaPicker(
                    document: document, layer: layer, use: .pattern, perform: perform)
            }
        }
    }

    /// Without a picture the custom pattern asks for one first. Until an import succeeds, the
    /// previous pattern stays.
    private func kind(_ pattern: WSSReliefPattern) -> Binding<WSSReliefPattern.Kind> {
        let stored = choice(pattern.kind, "patternKind") { $0.pattern?.choose($1) }
        return Binding(
            get: { stored.wrappedValue },
            set: { next in
                guard next == .custom, pattern.kind != .custom, pattern.picture == nil else {
                    stored.wrappedValue = next
                    return
                }
                perform { choosingPicture = document.finishEditing() }
            })
    }

    private func choosePicture(_ texture: WSSNoteTexture?) {
        Task { await document.chooseMusicNotesImage(.pattern, layer, texture: texture) }
    }

    /// The separate picture with its own values, independent of the surface image above.
    @ViewBuilder private func picture(_ pattern: WSSReliefPattern) -> some View {
        if let picture = pattern.picture {
            WSSNoteImagePreview(
                document: document, image: picture.image,
                name: WSSNoteTexture.title(
                    id: picture.textureID, displayName: picture.displayName,
                    asset: picture.image.asset))
        }
        WSSNoteTextureButton(
            title: subject.relief(pattern.picture == nil ? "choosePicture" : "exchangePicture"),
            identifier: "wss.musicNotes.relief.choosePicture", select: choosePicture)
        if let picture = pattern.picture {
            Button(subject.relief("removePicture")) {
                perform {
                    guard document.finishEditing() else { return }
                    try change("removePicture") { $0.pattern?.picture = nil }
                }
            }
            .accessibilityIdentifier("wss.musicNotes.relief.removePicture")
            hint("pictureHint")
            form(picture.form, standard: WSSReliefPattern.Picture.standardForm) {
                $0.pattern?.picture?.form = $1
            }
            if let relief = current?.sharedRelief {
                number(.pictureStrength, relief)
                number(.pictureSize, relief)
                number(.pictureDirection, relief)
            }
        } else {
            hint("pictureMissing")
        }
    }

    private func hint(_ key: String) -> some View {
        Text(subject.relief(key)).wupsyFont(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("wss.musicNotes.relief." + key)
    }

    @ViewBuilder private func form(
        _ value: WSSReliefPattern.Form, standard: WSSReliefPattern.Form,
        set: @escaping (inout Relief, WSSReliefPattern.Form) -> Void
    ) -> some View {
        caption("patternForm")
        Picker(
            subject.relief("patternForm"), selection: choice(value, "patternForm", set: set)
        ) {
            ForEach(WSSReliefPattern.Form.allCases, id: \.self) {
                Text(subject.relief("patternForm." + $0.rawValue)).tag($0)
            }
        }
        .labelsHidden().frame(maxWidth: .infinity)
        .help(subject.relief("patternFormHelp"))
        .accessibilityHint(subject.relief("patternFormHelp"))
        .accessibilityIdentifier("wss.musicNotes.relief.patternForm")
        .wssReset(
            resets, subject.relief("patternForm"), "wss.musicNotes.relief.reset.patternForm",
            isStandard: value == standard
        ) { try change("patternForm") { set(&$0, standard) } }
    }

    @ViewBuilder private func presets(
        _ pattern: WSSReliefPattern, _ value: any WSSMaterialLayer, _ relief: Relief
    ) -> some View {
        Group {
            if !pattern.kind.hasGeometry {
                let ready = value.surface?.enabled == true
                Text(subject.relief(ready ? "patternImageHint" : "patternImageMissing"))
                    .wupsyFont(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(
                        "wss.musicNotes.relief." + (ready ? "imageHint" : "imageMissing"))
            }
            form(pattern.form, standard: pattern.kind.defaults.form) { $0.pattern?.form = $1 }
            number(.patternStrength, relief)
            if pattern.kind.hasGeometry {
                number(.patternSize, relief)
                number(.patternDirection, relief)
            }
        }
    }

    @ViewBuilder private func direction(_ relief: Relief) -> some View {
        WSSDirectionGrid(
            angle: relief.light.direction, currentTitle: subject.relief("lightDirection"),
            identifierPrefix: "wss.musicNotes.relief.lightDirection."
        ) { arrow in
            perform {
                guard document.finishEditing() else { return }
                try document.setMusicNotesRelief(
                    .lightDirection, value: Double(arrow.rawValue), layer: layer)
            }
        }
        number(.lightDirection, relief)
    }

    // MARK: Rows

    private func heading(_ key: String) -> some View {
        Text(subject.relief(key))
            .wupsyFont(.subheadline).fontWeight(.semibold)
            .wupsyPadding(.top, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func caption(_ key: String) -> some View {
        Text(subject.relief(key)).wupsyFont(.caption)
    }

    private func number(_ parameter: Relief.Parameter, _ relief: Relief) -> some View {
        WSSResettableNumber(
            title: parameter.title, help: subject.relief(parameter.rawValue + "Help"),
            unit: parameter.unit, range: parameter.range, value: parameter.value(in: relief),
            standard: parameter.defaultValue(for: relief), hasSlider: parameter.hasSlider,
            identifier: ("wss.musicNotes.relief.", parameter.rawValue),
            rounded: parameter.rounded,
            set: { try document.setMusicNotesRelief(parameter, value: $0, layer: layer) },
            begin: { document.beginMusicNotesRelief(parameter, layer: layer) },
            end: {
                if document.musicNotesReliefDrag?.parameter == parameter {
                    document.endMusicNotesRelief()
                }
            },
            finishEditing: document.finishEditing, perform: perform
        )
        .id(parameter)
    }

    private func toggle(
        _ key: String, get: @escaping (Relief) -> Bool, set: @escaping (Bool) throws -> Void
    ) -> some View {
        let shown = current?.sharedRelief.map(get) ?? false
        return Toggle(
            subject.relief(key),
            isOn: Binding(
                get: { current?.sharedRelief.map(get) ?? false },
                set: { enabled in
                    perform {
                        // Turning off removes fields: never drop a rejected draft.
                        guard document.finishEditing() else { return }
                        try set(enabled)
                    }
                })
        )
        .fixedSize(horizontal: false, vertical: true)
        .help(subject.relief(key + "Help"))
        .accessibilityHint(subject.relief(key + "Help"))
        .accessibilityIdentifier("wss.musicNotes.relief." + key)
        // Off in a new layer. The settings below keep their values.
        .wssReset(
            resets, subject.relief(key), "wss.musicNotes.relief.reset." + key, isStandard: !shown
        ) { try set(false) }
    }

    private func choice<T: Equatable>(
        _ value: T, _ key: String, set: @escaping (inout Relief, T) -> Void
    ) -> Binding<T> {
        Binding(
            get: { value },
            set: { next in
                guard next != value else { return }
                perform {
                    guard document.finishEditing() else { return }
                    try change(key) { set(&$0, next) }
                }
            })
    }

    private func change(_ key: String, _ change: (inout Relief) -> Void) throws {
        try document.changeMusicNotesRelief(layer, name: subject.relief(key), change: change)
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            if error != nil { error = nil }
        } catch { self.error = error }
    }
}
