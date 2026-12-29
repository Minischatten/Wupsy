import Foundation

/// Raised edges and a lit material for text. The parts mean the same as for raised notes and
/// are drawn by the same shader code; only the edge can follow the strokes of the font.
struct WSSTextRelief: Codable, Equatable {
    typealias Profile = WSSMusicNotesRelief.Profile

    static let widthRange: ClosedRange<Double> = 0.003...0.15

    var enabled = true
    var profile: Profile = .round
    /// Without this key the width follows the measured strokes of the font.
    var width: Double?
    var height: Double = 0.9
    var metallic: Double = 1
    var gloss: Double = 0.82
    var light = WSSMusicNotesRelief.Light()
    var shadow: WSSMusicNotesRelief.Shadow?
    var outline: WSSMusicNotesRelief.Outline?
    var pattern: WSSReliefPattern?
    var patternArea = WSSTextLayer.Area.character

    enum CodingKeys: String, CodingKey, CaseIterable {
        case enabled, profile, width, height, metallic, gloss, light, shadow, outline, pattern,
            patternArea
    }

    var activeShadow: WSSMusicNotesRelief.Shadow? {
        shadow.flatMap { $0.enabled && $0.opacity > 0 ? $0 : nil }
    }
    var outlineWidth: Double { outline.map { $0.enabled ? $0.width : 0 } ?? 0 }

    /// The drawn width for strokes of this thickness.
    func edgeWidth(stroke: Double) -> Double {
        width
            ?? min(
                max(stroke * profile.strokeShare, Self.widthRange.lowerBound),
                Self.widthRange.upperBound)
    }

    func validate() throws {
        // The shared values keep the ranges of raised notes.
        var shared = WSSMusicNotesRelief()
        shared.height = height
        shared.metallic = metallic
        shared.gloss = gloss
        shared.light = light
        shared.shadow = shadow
        shared.outline = outline
        shared.pattern = pattern
        do { try shared.validate() } catch { throw WSSDocumentError.invalid("text.relief") }
        guard width.map({ $0.isFinite && Self.widthRange.contains($0) }) ?? true else {
            throw WSSDocumentError.invalid("text.relief.width")
        }
    }
}

extension WSSTextRelief {
    init(from decoder: Decoder) throws {
        try decoder.fields(CodingKeys.allCases.map(\.rawValue))
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decode(Bool.self, forKey: .enabled)
        profile = try c.decode(Profile.self, forKey: .profile)
        width = try c.decodeIfPresent(Double.self, forKey: .width)
        height = try c.decode(Double.self, forKey: .height)
        metallic = try c.decode(Double.self, forKey: .metallic)
        gloss = try c.decode(Double.self, forKey: .gloss)
        light = try c.decode(WSSMusicNotesRelief.Light.self, forKey: .light)
        shadow = try c.decodeIfPresent(WSSMusicNotesRelief.Shadow.self, forKey: .shadow)
        outline = try c.decodeIfPresent(WSSMusicNotesRelief.Outline.self, forKey: .outline)
        pattern = try c.decodeIfPresent(WSSReliefPattern.self, forKey: .pattern)
        patternArea = try c.decode(WSSTextLayer.Area.self, forKey: .patternArea)
        try validate()
    }
}

extension WSSMusicNotesRelief.Profile {
    /// Automatic edge width of text as a share of the measured stroke width.
    var strokeShare: Double {
        switch self {
        case .round: 0.6
        case .bevel, .rim: 0.18
        }
    }
}

extension WSSTextLayer {
    /// The images stored with the layer, whether they are drawn or not.
    var storedImages: [WSSNativeImageDefinition] {
        [surface?.image, relief?.pattern?.picture?.image].compactMap { $0 }
    }
    var activeRelief: WSSTextRelief? {
        guard let relief, relief.enabled, drawsText else { return nil }
        return relief
    }
    /// The rules of raised notes.
    var activePattern: WSSReliefPattern? {
        guard let pattern = activeRelief?.pattern, pattern.enabled, pattern.effectiveStrength != 0,
            pattern.kind != .image || surface?.enabled == true
        else { return nil }
        return pattern
    }
    var activeSurface: WSSMusicNotesSurface? {
        guard let surface, surface.enabled, drawsText,
            surface.intensity > 0 || activePattern?.kind == .image
        else { return nil }
        return surface
    }
}
