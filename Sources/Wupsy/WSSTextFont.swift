import CoreText
import Foundation

/// Finds the fonts that macOS offers. Nothing is bundled, installed or downloaded.
enum WSSTextFont {
    struct Resolved {
        let font: CTFont
        /// The font drawn in place of a missing one.
        let substitute: String?
    }

    /// Contours are read at this size and scaled to a font size of 1.
    static let size: CGFloat = 1000
    /// Families that stand in when the chosen one is missing. The first has the most weights.
    private static let substitutes = ["Helvetica Neue", "Helvetica"]

    /// macOS answers a request for a missing font with another font and no error, so the name
    /// of the answer decides.
    static func resolve(_ font: WSSTextLayer.Font) -> Resolved {
        let key = Key(font: font, fonts: generation)
        if let known = lock.withLock({ resolved[key] }) { return known }
        let result: Resolved
        if let exact = exact(font.postScriptName) {
            result = Resolved(font: exact, substitute: nil)
        } else {
            let style = Style(of: font)
            let similar = ([font.family] + substitutes).lazy.compactMap {
                nearest(to: style, in: $0)
            }.first
            let made = similar ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
            result = Resolved(font: made, substitute: name(made))
        }
        lock.withLock {
            if resolved.count > 256 || resolved.keys.first?.fonts != key.fonts { resolved = [:] }
            resolved[key] = result
        }
        return result
    }

    /// The name people know, in their language.
    static func displayName(_ postScriptName: String) -> String {
        CTFontCopyDisplayName(CTFontCreateWithName(postScriptName as CFString, 12, nil)) as String
    }

    private struct Key: Hashable {
        let font: WSSTextLayer.Font
        let fonts: Int
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var resolved: [Key: Resolved] = [:]

    /// The active font of a family whose weight, slant and width come nearest.
    private static func nearest(to style: Style, in family: String) -> CTFont? {
        let wanted = CTFontDescriptorCreateWithAttributes(
            [kCTFontFamilyNameAttribute: family] as CFDictionary)
        let mandatory = Set([kCTFontFamilyNameAttribute]) as CFSet
        let found =
            CTFontDescriptorCreateMatchingFontDescriptors(wanted, mandatory)
            as? [CTFontDescriptor] ?? []
        return found.map { (Style(of: $0), $0) }.min {
            $0.0.distance(to: style) < $1.0.distance(to: style)
        }.map { CTFontCreateWithFontDescriptor($0.1, size, nil) }
    }

    /// What can be imitated of a font. A missing font leaves only its names to read it from.
    struct Style: Equatable {
        /// The scale of `kCTFontWeightTrait`.
        var weight = 0.0
        var slanted = false
        /// The scale of `kCTFontWidthTrait`.
        var width = 0.0

        private static let weights: [(names: [String], value: Double)] = [
            (["ultralight", "extralight", "hairline"], -0.8), (["thin"], -0.6),
            // Without its own semibold a family shows bold rather than medium.
            (["semibold", "demibold", "halbfett"], 0.32), (["ultrabold", "extrabold"], 0.56),
            (["light", "leicht"], -0.4), (["medium"], 0.23), (["heavy", "ultra"], 0.56),
            (["black", "fat"], 0.62), (["bold", "fett"], 0.4), (["demi"], 0.32),
        ]

        init(of font: WSSTextLayer.Font) {
            // The style of the PostScript name follows the hyphen and is never translated.
            let suffix = font.postScriptName.split(separator: "-", maxSplits: 1).dropFirst()
            let words = (font.style + " " + (suffix.first.map(String.init) ?? "")).lowercased()
                .filter { $0.isLetter }
            weight =
                Self.weights.first { $0.names.contains(where: words.contains) }?.value ?? 0
            slanted = ["italic", "oblique", "kursiv", "slanted"].contains(where: words.contains)
            if ["condensed", "narrow", "compressed", "schmal"].contains(where: words.contains) {
                width = -0.2
            }
            if ["extended", "expanded", "wide", "breit"].contains(where: words.contains) {
                width = 0.2
            }
        }

        /// Of a font that is available, from the font itself.
        init(ofActive font: WSSTextLayer.Font) {
            let name = font.postScriptName as CFString
            self.init(of: CTFontDescriptorCreateWithNameAndSize(name, WSSTextFont.size))
        }

        init(of font: CTFontDescriptor) {
            let traits =
                CTFontDescriptorCopyAttribute(font, kCTFontTraitsAttribute) as? [CFString: Any]
            weight = traits?[kCTFontWeightTrait] as? Double ?? 0
            width = traits?[kCTFontWidthTrait] as? Double ?? 0
            let symbolic = CTFontSymbolicTraits(
                rawValue: traits?[kCTFontSymbolicTrait] as? UInt32 ?? 0)
            slanted = symbolic.contains(.traitItalic)
        }

        /// A wrong slant shows more than a neighboring weight.
        func distance(to other: Style) -> Double {
            abs(weight - other.weight) + 2 * abs(width - other.width)
                + (slanted == other.slanted ? 0 : 1)
        }
    }

    static func isAvailable(_ postScriptName: String) -> Bool { exact(postScriptName) != nil }

    static func name(_ font: CTFont) -> String { CTFontCopyPostScriptName(font) as String }

    private static func exact(_ name: String) -> CTFont? {
        guard !name.hasPrefix(".") else { return nil }
        let font = CTFontCreateWithName(name as CFString, size, nil)
        return self.name(font) == name ? font : nil
    }

    /// Grows whenever fonts are added, removed, enabled or disabled. Prepared text of an
    /// earlier generation stays on screen but is not used for new requests.
    static var generation: Int { changes.count }

    private static let changes = Changes()
    private final class Changes: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        var count: Int { lock.withLock { value } }

        init() {
            _ = NotificationCenter.default.addObserver(
                forName: Notification.Name(
                    kCTFontManagerRegisteredFontsChangedNotification as String),
                object: nil, queue: nil
            ) { [weak self] _ in self?.advance() }
        }
        func advance() { lock.withLock { value += 1 } }
    }
}
