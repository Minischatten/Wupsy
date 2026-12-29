import CoreText
import CryptoKit
import Foundation
import simd

/// Lines set by Core Text and split into contours that belong together. All lengths are
/// fractions of the font size, Y points down, the origin is the start of the first baseline.
struct WSSTextSetting {
    /// Contours drawn from one field.
    struct Block {
        /// Hash of the contours, so equal shapes share a field whatever font they come from.
        let contourID: Data
        let contour: CGPath
        let origin: SIMD2<Float>
        let box: CGRect
    }

    enum Grouping: Hashable {
        /// Touching characters share a field, others keep their own.
        case touching
        case glyphs
        case everything
    }

    /// What the chosen font could not draw itself.
    struct Report: Equatable {
        /// The font drawn in place of a missing one.
        var substitute: String?
        /// Characters macOS took from another font, by the name of that font.
        var borrowed: [String: String] = [:]
        /// Characters without a contour, such as emoji. They are not drawn.
        var undrawn = ""

        var isEmpty: Bool { self == Report() }

        mutating func merge(_ other: Report) {
            substitute = substitute ?? other.substitute
            for (font, characters) in other.borrowed {
                for character in characters where borrowed[font]?.contains(character) != true {
                    borrowed[font, default: ""].append(character)
                }
            }
            for character in other.undrawn where !undrawn.contains(character) {
                undrawn.append(character)
            }
        }
    }

    var blocks: [Block] = []
    /// Around all contours.
    var frame = CGRect(x: 0, y: -0.7, width: 0.5, height: 0.7)
    /// The middle by width and font metrics, which stays put when letters with descenders
    /// are added. The text turns around it.
    var middle = SIMD2<Float>.zero
    var report = Report()

    private struct Glyph {
        let origin: CGPoint
        let contour: CGPath
    }

    init(
        _ string: String, font resolved: WSSTextFont.Resolved, tracking: Double = 0,
        ligatures: Bool = true, lineSpacing: Double = 1,
        alignment: WSSTextLayer.Alignment = .left, grouping: Grouping = .touching
    ) {
        let font = resolved.font
        let em = WSSTextFont.size
        report.substitute = resolved.substitute
        var attributes: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): font,
            .init(kCTLigatureAttributeName as String): ligatures ? 1 : 0,
        ]
        if tracking != 0 {
            attributes[.init(kCTKernAttributeName as String)] = tracking * em
        }
        let advance =
            (CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)) / em
            * lineSpacing
        let texts = string.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let lines = texts.map {
            CTLineCreateWithAttributedString(NSAttributedString(string: $0, attributes: attributes))
        }
        let widths = lines.map { line in
            let length = CTLineGetTypographicBounds(line, nil, nil, nil)
            guard length > 0 else { return 0.0 }
            return (length - CTLineGetTrailingWhitespaceWidth(line)) / em - tracking
        }
        let width = widths.max() ?? 0
        var glyphs: [Glyph] = []
        for (index, line) in lines.enumerated() {
            let free = width - widths[index]
            let start = CGPoint(
                x: alignment == .left ? 0 : alignment == .center ? free / 2 : free,
                y: Double(index) * advance)
            glyphs += Self.glyphs(
                line, of: texts[index] as NSString, at: start, font: font, report: &report)
        }
        middle = SIMD2(
            Float(width / 2),
            Float((Double(max(lines.count, 1) - 1) * advance - CTFontGetCapHeight(font) / em) / 2))
        guard !glyphs.isEmpty else { return }

        let placed = glyphs.map { glyph -> CGPath in
            var move = CGAffineTransform(translationX: glyph.origin.x, y: glyph.origin.y)
            return glyph.contour.copy(using: &move) ?? glyph.contour
        }
        let boxes = placed.map(\.boundingBoxOfPath)
        frame = boxes.reduce(.null) { $0.union($1) }
        var parent = Array(glyphs.indices)
        func root(_ index: Int) -> Int {
            var index = index
            while parent[index] != index { index = parent[index] }
            return index
        }
        switch grouping {
        case .glyphs: break
        case .everything: parent = parent.map { _ in 0 }
        case .touching:
            // Also joins a descender that reaches into the next line.
            for i in glyphs.indices {
                for j in glyphs.indices where j > i && boxes[i].intersects(boxes[j]) {
                    let a = root(i)
                    let b = root(j)
                    if a != b, placed[i].intersects(placed[j], using: .winding) {
                        parent[max(a, b)] = min(a, b)
                    }
                }
            }
        }
        var members: [Int: [Int]] = [:]
        for index in glyphs.indices { members[root(index), default: []].append(index) }
        blocks = members.sorted { $0.key < $1.key }.map { _, indices in
            let origin = glyphs[indices[0]].origin
            let contour = CGMutablePath()
            for index in indices {
                let glyph = glyphs[index]
                contour.addPath(
                    glyph.contour,
                    transform: CGAffineTransform(
                        translationX: glyph.origin.x - origin.x, y: glyph.origin.y - origin.y))
            }
            return Block(
                contourID: Self.identity(of: contour), contour: contour,
                origin: SIMD2(Float(origin.x), Float(origin.y)), box: contour.boundingBoxOfPath)
        }
    }

    private static func glyphs(
        _ line: CTLine, of text: NSString, at start: CGPoint, font: CTFont,
        report: inout Report
    ) -> [Glyph] {
        let em = WSSTextFont.size
        let chosen = WSSTextFont.name(font)
        var result: [Glyph] = []
        guard let runs = CTLineGetGlyphRuns(line) as? [CTRun] else { return [] }
        for run in runs {
            let count = CTRunGetGlyphCount(run)
            var ids = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            var indices = [CFIndex](repeating: 0, count: count)
            CTRunGetGlyphs(run, CFRange(), &ids)
            CTRunGetPositions(run, CFRange(), &positions)
            CTRunGetStringIndices(run, CFRange(), &indices)
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard let value = attributes[kCTFontAttributeName as String] else { continue }
            let used = value as! CTFont
            let name = WSSTextFont.name(used)
            let colored = CTFontGetSymbolicTraits(used).contains(.traitColorGlyphs)
            for k in 0..<count {
                let range = text.rangeOfComposedCharacterSequence(at: indices[k])
                let character = text.substring(with: range)
                let blank = character.allSatisfy(\.isWhitespace)
                // Y down and a font size of 1.
                var scale = CGAffineTransform(scaleX: 1 / em, y: -1 / em)
                let contour =
                    name == ".LastResort" ? nil : CTFontCreatePathForGlyph(used, ids[k], &scale)
                guard let contour, !contour.isEmpty, !contour.boundingBoxOfPath.isEmpty else {
                    if !blank, name != chosen || colored, !report.undrawn.contains(character) {
                        report.undrawn += character
                    }
                    continue
                }
                if name != chosen, report.borrowed[name]?.contains(character) != true {
                    report.borrowed[name, default: ""] += character
                }
                result.append(
                    Glyph(
                        origin: CGPoint(
                            x: start.x + positions[k].x / em, y: start.y - positions[k].y / em),
                        contour: contour))
            }
        }
        return result
    }

    /// Coordinates are rounded far below one texel, so equal glyphs match wherever they stand.
    private static func identity(of path: CGPath) -> Data {
        var bytes = Data()
        path.applyWithBlock { element in
            let points: Int
            switch element.pointee.type {
            case .moveToPoint, .addLineToPoint: points = 1
            case .addQuadCurveToPoint: points = 2
            case .addCurveToPoint: points = 3
            case .closeSubpath: points = 0
            @unknown default: points = 0
            }
            bytes.append(UInt8(truncatingIfNeeded: element.pointee.type.rawValue))
            for index in 0..<points {
                let point = element.pointee.points[index]
                for value in [point.x, point.y] {
                    withUnsafeBytes(of: Int32((value * 16384).rounded())) {
                        bytes.append(contentsOf: $0)
                    }
                }
            }
        }
        return Data(SHA256.hash(data: bytes))
    }
}
