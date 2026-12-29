import Foundation

/// Written text drawn with a font of this Mac. The scene stores the text and the name of the
/// font, never a font file, contours or anything computed from them. Lengths of the relief
/// are fractions of the font size.
struct WSSTextLayer: Equatable {
    static let maximumLayers = 16
    static let maximumCharacters = 500
    static let maximumLines = 20
    static let maximumCount = 128
    /// Characters of all layers, each counted as often as it is drawn.
    static let maximumDrawnCharacters = 4096
    static let sizeRange: ClosedRange<Float> = 4...1024
    static let lineSpacingRange: ClosedRange<Double> = 0.5...3
    static let trackingRange: ClosedRange<Double> = -0.2...1
    static let rotationRange: ClosedRange<Double> = -180...180

    /// Whether an image or a pattern belongs to each character or continues over all of them.
    enum Area: String, Codable, CaseIterable { case character, text }

    struct Font: Codable, Equatable, Hashable {
        /// Identifies the font. It stays as chosen while a substitute is drawn.
        var postScriptName: String
        /// Readable names for messages, never used to find the font.
        var family: String
        var style: String

        enum CodingKeys: String, CodingKey, CaseIterable { case postScriptName, family, style }
    }

    enum Alignment: String, Codable, CaseIterable { case left, center, right }

    struct Configuration: Codable, Equatable {
        /// Line feeds separate the lines.
        var string: String
        var font: Font
        var size: Float = 200
        var color = WSSFogConfiguration.Color(red: 1, green: 1, blue: 1)
        var opacity: Float = 1
        var alignment = Alignment.center
        /// Multiples of the natural line height of the font.
        var lineSpacing: Double = 1
        /// Additional distance between characters as a fraction of the font size.
        var tracking: Double = 0
        var ligatures = true

        enum CodingKeys: String, CodingKey, CaseIterable {
            case string, font, size, color, opacity, alignment, lineSpacing, tracking, ligatures
        }
    }

    var visible = true
    /// Still text stands in its middle. Moving text crosses it, a path lies in it.
    var region: WSSSceneDocumentV1.Region
    /// Turns still text around its middle, in degrees and counterclockwise like images. The
    /// other arrangements keep the angle without using it.
    var rotation: Double = 0
    var text: Configuration
    var motion = Motion()
    var path: WSSMusicNotesPath?
    var perspective: WSSPathPerspective?
    var surface: WSSMusicNotesSurface?
    var surfaceArea = Area.character
    /// Replaces the single color of the text.
    var gradient: WSSColorGradient?
    var gradientArea = Area.text
    /// Without a relief the text is flat.
    var relief: WSSTextRelief?

    var isAnimated: Bool { drawsText && motion.isAnimated(onPath: usesActivePath) }
    var drawsText: Bool {
        visible && text.opacity > 0 && motion.drawnCount > 0
            && text.string.contains { !$0.isWhitespace }
    }
    var usesActivePath: Bool { motion.arrangement == .path && path?.enabled == true }
    /// On a closed path sizes would jump where it closes.
    var supportsPerspective: Bool { usesActivePath && path?.closed == false }
    var activePerspective: WSSPathPerspective? {
        guard supportsPerspective, let perspective, !perspective.isNeutral else { return nil }
        return perspective
    }
    /// The angle in use, in radians.
    var blockAngle: Float {
        motion.arrangement == .block ? Float(rotation * .pi / 180) : 0
    }
    var regionCenter: SIMD2<Float> {
        SIMD2(region.x + region.width / 2, region.y + region.height / 2)
    }
    /// How many characters are drawn at most.
    var drawnCharacters: Int {
        motion.arrangement == .characters
            ? motion.count : text.string.count * motion.drawnCount
    }

    func validate() throws {
        guard Self.rotationRange.contains(rotation) else {
            throw WSSDocumentError.invalid("text.rotation")
        }
        try text.validate()
        try motion.validate()
        try surface?.validate()
        try gradient?.validate()
        try relief?.validate()
        try perspective?.validate()
        if let path {
            _ = try path.prepare(in: region)
        } else {
            try WSSMusicNotesLayer.validateRegion(region)
        }
    }
}

extension WSSTextLayer {
    enum Arrangement: String, Codable, CaseIterable {
        /// The complete text, once, at a fixed place.
        case block
        /// The complete text several times, each moving as a whole.
        case copies
        /// Single characters of the text, moving like notes.
        case characters
        /// One line along the path. Line feeds become spaces.
        case path
    }

    struct Motion: Codable, Equatable {
        /// How characters follow a path.
        enum Letters: String, Codable, CaseIterable { case bent, rigid }

        struct Swing: Codable, Equatable {
            var strength: Double
            var frequency: Double

            enum CodingKeys: String, CodingKey, CaseIterable { case strength, frequency }
        }
        struct Spin: Codable, Equatable {
            var axis = WSSMusicNotesLayer.SpinAxis.imagePlane
            var direction = WSSMusicNotesLayer.SpinDirection.clockwise
            var period: Double = 60

            enum CodingKeys: String, CodingKey, CaseIterable { case axis, direction, period }
        }

        var arrangement = Arrangement.block
        /// Copies or single characters.
        var count = 12
        var direction: Float = 90
        var speed: Float = 0
        var seed: UInt32 = 1
        /// Place on the path in percent, where moving text starts.
        var position: Float = 50
        var letters = Letters.bent
        /// Without these keys the text neither hovers, rocks nor turns.
        var hover: Swing?
        var rocking: Swing?
        var spin: Spin?

        enum CodingKeys: String, CodingKey, CaseIterable {
            case arrangement, count, direction, speed, seed, position, letters, hover, rocking,
                spin
        }

        var drawnCount: Int { arrangement == .copies || arrangement == .characters ? count : 1 }
        var travels: Bool { arrangement != .block && speed > 0 }
        var hoverAmount: Float { hover.map { Float($0.strength / 100) } ?? 0 }
        var rockingAmount: Float { rocking.map { Float($0.strength / 100) } ?? 0 }
        func isAnimated(onPath: Bool) -> Bool {
            if arrangement == .path { return onPath && speed > 0 }
            return travels || hoverAmount > 0 || rockingAmount > 0 || spin != nil
        }
    }
}

extension WSSTextLayer.Font {
    init(from decoder: Decoder) throws {
        try decoder.fields(CodingKeys.allCases.map(\.rawValue))
        let c = try decoder.container(keyedBy: CodingKeys.self)
        postScriptName = try c.decode(String.self, forKey: .postScriptName)
        family = try c.decode(String.self, forKey: .family)
        style = try c.decode(String.self, forKey: .style)
        try validate()
    }

    /// Names with a leading dot belong to macOS itself and are not stable.
    func validate() throws {
        guard !postScriptName.hasPrefix("."),
            [postScriptName, family, style].allSatisfy({
                !$0.isEmpty && $0.utf8.count <= 256
                    && !$0.unicodeScalars.contains { $0.properties.generalCategory == .control }
            })
        else { throw WSSDocumentError.invalid("text.font") }
    }
}

extension WSSTextLayer.Configuration {
    init(from decoder: Decoder) throws {
        try decoder.fields(CodingKeys.allCases.map(\.rawValue))
        let c = try decoder.container(keyedBy: CodingKeys.self)
        string = try c.decode(String.self, forKey: .string)
        font = try c.decode(WSSTextLayer.Font.self, forKey: .font)
        size = try c.decode(Float.self, forKey: .size)
        color = try c.decode(WSSFogConfiguration.Color.self, forKey: .color)
        opacity = try c.decode(Float.self, forKey: .opacity)
        alignment = try c.decode(WSSTextLayer.Alignment.self, forKey: .alignment)
        lineSpacing = try c.decode(Double.self, forKey: .lineSpacing)
        tracking = try c.decode(Double.self, forKey: .tracking)
        ligatures = try c.decode(Bool.self, forKey: .ligatures)
        try validate()
    }

    func validate() throws {
        try font.validate()
        // Other line separators are normalized before they reach a scene.
        guard string.count <= WSSTextLayer.maximumCharacters,
            string.utf8.count <= 16 * WSSTextLayer.maximumCharacters,
            string.split(separator: "\n", omittingEmptySubsequences: false).count
                <= WSSTextLayer.maximumLines,
            !string.unicodeScalars.contains(where: {
                $0 != "\n"
                    && [.control, .lineSeparator, .paragraphSeparator].contains(
                        $0.properties.generalCategory)
            })
        else { throw WSSDocumentError.invalid("text.string") }
        guard WSSTextLayer.sizeRange.contains(size),
            WSSTextLayer.lineSpacingRange.contains(lineSpacing),
            WSSTextLayer.trackingRange.contains(tracking),
            [opacity, color.red, color.green, color.blue].allSatisfy({ (0...1).contains($0) })
        else { throw WSSDocumentError.invalid("text parameters") }
    }

    /// Any input with line feeds as the only control characters.
    static func normalized(_ input: String) -> String {
        var result = String.UnicodeScalarView()
        let joined = input.replacingOccurrences(of: "\r\n", with: "\n")
        for scalar in joined.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .lineSeparator, .paragraphSeparator: result.append("\n")
            case .control:
                if scalar == "\n" || scalar == "\r" { result.append("\n") }
                if scalar == "\t" { result.append(" ") }
            default: result.append(scalar)
            }
        }
        return String(result)
    }
}

extension WSSTextLayer.Motion {
    init(from decoder: Decoder) throws {
        try decoder.fields(CodingKeys.allCases.map(\.rawValue))
        let c = try decoder.container(keyedBy: CodingKeys.self)
        arrangement = try c.decode(WSSTextLayer.Arrangement.self, forKey: .arrangement)
        count = try c.decode(Int.self, forKey: .count)
        direction = try c.decode(Float.self, forKey: .direction)
        speed = try c.decode(Float.self, forKey: .speed)
        seed = try c.decode(UInt32.self, forKey: .seed)
        position = try c.decode(Float.self, forKey: .position)
        letters = try c.decode(Letters.self, forKey: .letters)
        hover = try c.decodeIfPresent(Swing.self, forKey: .hover)
        rocking = try c.decodeIfPresent(Swing.self, forKey: .rocking)
        spin = try c.decodeIfPresent(Spin.self, forKey: .spin)
        try validate()
    }

    /// The ranges of moving notes.
    func validate() throws {
        func inside(
            _ swing: Swing?, strength: WSSMusicNotesLayer.MotionParameter,
            frequency: WSSMusicNotesLayer.MotionParameter
        ) -> Bool {
            swing.map {
                strength.range.contains($0.strength) && frequency.range.contains($0.frequency)
            } ?? true
        }
        guard (0...WSSTextLayer.maximumCount).contains(count), (0...360).contains(direction),
            WSSMusicNotesLayer.speedRange.contains(speed), (0...100).contains(position),
            inside(hover, strength: .hoverStrength, frequency: .hoverFrequency),
            inside(rocking, strength: .rotationStrength, frequency: .rotationFrequency),
            spin.map({
                WSSMusicNotesLayer.SingleSymbol.spinPeriodRange.contains($0.period)
            }) ?? true
        else { throw WSSDocumentError.invalid("text.motion") }
    }
}

extension WSSTextLayer.Motion.Swing {
    init(from decoder: Decoder) throws {
        try decoder.fields(CodingKeys.allCases.map(\.rawValue))
        let c = try decoder.container(keyedBy: CodingKeys.self)
        strength = try c.decode(Double.self, forKey: .strength)
        frequency = try c.decode(Double.self, forKey: .frequency)
    }
}

extension WSSTextLayer.Motion.Spin {
    init(from decoder: Decoder) throws {
        try decoder.fields(CodingKeys.allCases.map(\.rawValue))
        let c = try decoder.container(keyedBy: CodingKeys.self)
        axis = try c.decode(WSSMusicNotesLayer.SpinAxis.self, forKey: .axis)
        direction = try c.decode(WSSMusicNotesLayer.SpinDirection.self, forKey: .direction)
        period = try c.decode(Double.self, forKey: .period)
    }
}
