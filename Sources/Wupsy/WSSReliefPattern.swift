import Foundation

/// A structure on the face of a raised shape. It only knows places in shape units, so it
/// works for any shape with a relief field. Lengths are fractions of the shape height.
struct WSSReliefPattern: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case grooves, weave, hammered, diamonds
        /// The brightness of the surface image is the height.
        case image
        /// The brightness of a separate picture is the height.
        case custom

        /// Values a pattern starts with when it is chosen.
        var defaults: (form: Form, strength: Double, size: Double, direction: Double) {
            switch self {
            case .grooves: (.engraved, 0.7, 0.05, 45)
            case .weave: (.raised, 0.7, 0.05, 45)
            case .hammered: (.engraved, 0.7, 0.05, 0)
            case .diamonds: (.raised, 0.7, 0.05, 0)
            case .image: (.raised, 1, 0.05, 0)
            case .custom: (.raised, 0.7, 0.05, 0)
            }
        }
        /// An image brings its own size and direction.
        var hasGeometry: Bool { self != .image && self != .custom }
    }
    enum Form: String, Codable, CaseIterable {
        case raised, engraved
    }

    /// A picture of its own with its own settings, which stay while another pattern is chosen.
    struct Picture: Codable, Equatable {
        static let sizeRange: ClosedRange<Double> = 0.1...2
        static let directionRange: ClosedRange<Double> = -180...180
        static let standard = (strength: 0.7, size: 0.4, direction: 0.0)
        static let standardForm = Form.raised

        var image: WSSNativeImageDefinition
        // Only the project asset identifies the pixels. The ID is a localization hint.
        var displayName: String?
        var textureID: String?
        var form = standardForm
        var strength = standard.strength
        /// Height of the upright picture. Around it the picture repeats mirrored.
        var size = standard.size
        /// Degrees counterclockwise.
        var direction = standard.direction

        enum CodingKeys: String, CodingKey, CaseIterable {
            case image, displayName, textureID, form, strength, size, direction
        }
    }

    static let strengthRange: ClosedRange<Double> = 0...1.5
    static let sizeRange: ClosedRange<Double> = 0.015...0.15
    static let directionRange: ClosedRange<Double> = -90...90

    var enabled = false
    var kind: Kind
    var form: Form
    /// Height of a raised, depth of an engraved pattern.
    var strength: Double
    /// One repetition.
    var size: Double
    /// Degrees counterclockwise. At 0 grooves are horizontal.
    var direction: Double
    /// Kept for every kind, used by `custom`. Without it that kind is smooth.
    var picture: Picture?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case enabled, kind, form, strength, size, direction, picture
    }

    /// The drawn height, negative for an engraved pattern, 0 for a smooth face.
    var effectiveStrength: Double {
        guard kind == .custom else { return form == .raised ? strength : -strength }
        return picture.map { $0.form == .raised ? $0.strength : -$0.strength } ?? 0
    }

    init(_ kind: Kind = .grooves) {
        self.kind = kind
        (form, strength, size, direction) = kind.defaults
    }

    func validate() throws {
        guard strength.isFinite, Self.strengthRange.contains(strength),
            size.isFinite, Self.sizeRange.contains(size),
            direction.isFinite, Self.directionRange.contains(direction)
        else { throw WSSDocumentError.invalid("musicNotes.relief.pattern") }
        try picture?.validate()
    }

    /// Changes the pattern. Values the user has not changed follow it.
    mutating func choose(_ next: Kind) {
        let old = kind.defaults
        let new = next.defaults
        if form == old.form { form = new.form }
        if strength == old.strength { strength = new.strength }
        if size == old.size { size = new.size }
        if direction == old.direction { direction = new.direction }
        kind = next
    }
}

extension WSSReliefPattern {
    init(from decoder: Decoder) throws {
        try decoder.fields(CodingKeys.allCases.map(\.rawValue))
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decode(Bool.self, forKey: .enabled)
        kind = try c.decode(Kind.self, forKey: .kind)
        form = try c.decode(Form.self, forKey: .form)
        strength = try c.decode(Double.self, forKey: .strength)
        size = try c.decode(Double.self, forKey: .size)
        direction = try c.decode(Double.self, forKey: .direction)
        picture = try c.decodeIfPresent(Picture.self, forKey: .picture)
        try validate()
    }
}

extension WSSReliefPattern.Picture {
    init(from decoder: Decoder) throws {
        try decoder.fields(CodingKeys.allCases.map(\.rawValue))
        let c = try decoder.container(keyedBy: CodingKeys.self)
        image = try c.decode(WSSNativeImageDefinition.self, forKey: .image)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName)
        textureID = try c.decodeIfPresent(String.self, forKey: .textureID)
        form = try c.decode(WSSReliefPattern.Form.self, forKey: .form)
        strength = try c.decode(Double.self, forKey: .strength)
        size = try c.decode(Double.self, forKey: .size)
        direction = try c.decode(Double.self, forKey: .direction)
        try validate()
    }

    func validate() throws {
        let field = "musicNotes.relief.pattern.picture"
        try WSSNoteImage.validate(
            image, displayName: displayName, textureID: textureID, field: field)
        guard strength.isFinite, WSSReliefPattern.strengthRange.contains(strength),
            size.isFinite, Self.sizeRange.contains(size),
            direction.isFinite, Self.directionRange.contains(direction)
        else { throw WSSDocumentError.invalid(field) }
    }
}
