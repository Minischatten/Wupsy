import Foundation

/// A layer whose shapes carry the shared surface: raised edges with a lit material, an image,
/// a pattern and a color gradient. The inspector and the editing commands work on this alone;
/// several of them keep their Music Notes names.
protocol WSSMaterialLayer {
    /// The values that all such layers share. Setting keeps what only one kind has.
    var sharedRelief: WSSMusicNotesRelief? { get set }
    var surface: WSSMusicNotesSurface? { get set }
    /// Replaces the shown color while it is on.
    var gradient: WSSColorGradient? { get set }
    /// The color a material preset sets and reads.
    var shownColor: WSSFogConfiguration.Color { get set }
    var showsTrebleClef: Bool { get }
    var materialSubject: WSSMaterialSubject { get }
    /// The layer as scene content, for writing it back.
    var content: WSSSceneDocumentV1.Layer.Content { get }
    /// Back to the starting values, also those that only this kind has.
    mutating func resetRelief()
}

/// What the texts of the inspector call the shapes.
enum WSSMaterialSubject {
    case notes, letters

    /// Texts that name the shapes. All others are the same for every subject.
    static let letterReliefKeys: Set<String> = [
        "enabledHelp", "heightHelp", "lightDirectionHelp", "lightReflectionHelp", "materialHint",
        "metallicHelp", "outlineHelp", "outlineWidthHelp", "patternDirectionHelp",
        "patternFormHelp", "patternHelp", "patternImageHint", "patternImageMissing",
        "patternSizeHelp", "patternStrengthHelp", "pictureDirectionHelp", "pictureMissing",
        "pictureSizeHelp", "pictureStrengthHelp", "resetHelp", "shadowDistanceHelp",
        "shadowSoftnessHelp",
    ]
    static let letterSurfaceKeys: Set<String> = ["rotationHelp", "scaleHelp"]

    func relief(_ key: String) -> String {
        self == .letters && Self.letterReliefKeys.contains(key)
            ? WSSTextStrings.text("relief." + key) : WSSMusicNotesRelief.text(key)
    }
    func surface(_ key: String) -> String {
        self == .letters && Self.letterSurfaceKeys.contains(key)
            ? WSSTextStrings.text("surface." + key) : WSSMusicNotesSurface.text(key)
    }
    /// Notes and letters share all texts of a gradient but one.
    func gradient(_ key: String) -> String {
        self == .notes && key == "gradientHelp"
            ? WSSMusicNotesText.text(key) : WSSTextStrings.text(key)
    }
}

extension WSSMaterialLayer {
    /// The preset whose values the layer has now, or nil for individual ones.
    var reliefMaterial: WSSMusicNotesRelief.Material? {
        guard let relief = sharedRelief else { return nil }
        let color = shownColor
        return WSSMusicNotesRelief.Material.allCases.first { material in
            guard material.metallic == relief.metallic, material.gloss == relief.gloss
            else { return false }
            return material.color.map { $0 == color } ?? true
        }
    }

    mutating func apply(_ material: WSSMusicNotesRelief.Material) {
        var next = sharedRelief ?? .init()
        next.metallic = material.metallic
        next.gloss = material.gloss
        sharedRelief = next
        if let color = material.color { shownColor = color }
    }
}

extension WSSMusicNotesLayer: WSSMaterialLayer {
    var sharedRelief: WSSMusicNotesRelief? {
        get { relief }
        set { relief = newValue }
    }
    var materialSubject: WSSMaterialSubject { .notes }
    mutating func resetRelief() { relief = .init() }
}

extension WSSTextLayer: WSSMaterialLayer {
    /// The edge width is not shared: text can derive it from the strokes of the font.
    var sharedRelief: WSSMusicNotesRelief? {
        get {
            relief.map {
                var shared = WSSMusicNotesRelief()
                shared.enabled = $0.enabled
                shared.profile = $0.profile
                shared.width = $0.profile.defaultWidth
                shared.height = $0.height
                shared.metallic = $0.metallic
                shared.gloss = $0.gloss
                shared.light = $0.light
                shared.shadow = $0.shadow
                shared.outline = $0.outline
                shared.pattern = $0.pattern
                return shared
            }
        }
        set {
            guard let shared = newValue else {
                relief = nil
                return
            }
            var next = relief ?? .init()
            next.enabled = shared.enabled
            next.profile = shared.profile
            next.height = shared.height
            next.metallic = shared.metallic
            next.gloss = shared.gloss
            next.light = shared.light
            next.shadow = shared.shadow
            next.outline = shared.outline
            next.pattern = shared.pattern
            relief = next
        }
    }
    var shownColor: WSSFogConfiguration.Color {
        get { text.color }
        set { text.color = newValue }
    }
    var showsTrebleClef: Bool { false }
    var materialSubject: WSSMaterialSubject { .letters }
    var content: WSSSceneDocumentV1.Layer.Content { .text(self) }
    mutating func resetRelief() { relief = .init() }
}

extension WSSSceneDocumentV1.Layer.Content {
    var materialLayer: (any WSSMaterialLayer)? {
        switch self {
        case .musicNotes(let layer): layer
        case .text(let layer): layer
        default: nil
        }
    }
}

extension WSSEditorDocument {
    func materialLayer(_ id: WSSLayerID) -> (any WSSMaterialLayer)? {
        guard let index = identity.layers.firstIndex(where: { $0.id == id }) else { return nil }
        return state.workingModel.layers[index].content.materialLayer
    }
}
