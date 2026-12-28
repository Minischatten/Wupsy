import Foundation

/// One immutable source shared by every placement of a Music Notes layer.
struct WSSMusicNotesSurface: Codable, Equatable {
    enum Mode: String, Codable, CaseIterable {
        case darken, modulate, lightAndShadow, imageColor, alphaMask, luminanceMask
    }
    enum Mapping: String, Codable, CaseIterable {
        case fill, stretch
    }

    var image: WSSNativeImageDefinition
    // Only the project asset identifies the pixels. The ID is a localization hint.
    var displayName: String?
    var textureID: String?
    var enabled = true
    var mode: Mode = .modulate
    var intensity: Double = 1
    var mapping: Mapping = .fill
    /// Drawn size of the image, 1 without the key. Outside of it the image repeats mirrored.
    var scale: Double?
    /// Degrees counterclockwise, 0 without the key.
    var rotation: Double?

    static let scaleRange: ClosedRange<Double> = 0.25...4
    static let rotationRange: ClosedRange<Double> = -180...180

    enum CodingKeys: String, CodingKey, CaseIterable {
        case image, enabled, mode, intensity, mapping, displayName, textureID, scale, rotation
    }

    func validate() throws {
        try WSSNoteImage.validate(
            image, displayName: displayName, textureID: textureID, field: "musicNotes.surface")
        guard intensity.isFinite, (0...1).contains(intensity),
            scale.map({ $0.isFinite && Self.scaleRange.contains($0) }) ?? true,
            rotation.map({ $0.isFinite && Self.rotationRange.contains($0) }) ?? true
        else { throw WSSDocumentError.invalid("musicNotes.surface") }
    }
}

extension WSSMusicNotesSurface {
    init(from decoder: Decoder) throws {
        try decoder.fields(CodingKeys.allCases.map(\.rawValue))
        let c = try decoder.container(keyedBy: CodingKeys.self)
        image = try c.decode(WSSNativeImageDefinition.self, forKey: .image)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName)
        textureID = try c.decodeIfPresent(String.self, forKey: .textureID)
        enabled = try c.decode(Bool.self, forKey: .enabled)
        mode = try c.decode(Mode.self, forKey: .mode)
        intensity = try c.decode(Double.self, forKey: .intensity)
        mapping = try c.decode(Mapping.self, forKey: .mapping)
        scale = try c.decodeIfPresent(Double.self, forKey: .scale)
        rotation = try c.decodeIfPresent(Double.self, forKey: .rotation)
        try validate()
    }
}
