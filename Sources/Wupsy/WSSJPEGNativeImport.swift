import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Segment structure of a JPEG file, read from bytes without decoding the picture.
/// Used to classify a source for native storage and to prove that cleaning left the
/// coded picture data untouched. Anything unusual yields nil.
struct WSSJPEGStructure {
    struct Segment {
        let marker: UInt8
        /// The segment content without marker and length field.
        let payload: Range<Int>
    }
    private(set) var segments: [Segment] = []
    /// Entropy-coded data behind each start-of-scan segment, in order.
    private(set) var scans: [Range<Int>] = []
    /// Offset directly behind the end-of-image marker.
    private(set) var end = 0

    static func parse(_ data: Data) -> WSSJPEGStructure? {
        data.withUnsafeBytes { raw -> WSSJPEGStructure? in
            let b = raw.bindMemory(to: UInt8.self)
            let n = b.count
            guard n >= 4, b[0] == 0xFF, b[1] == 0xD8 else { return nil }
            var result = WSSJPEGStructure()
            var i = 2
            while true {
                guard i < n, b[i] == 0xFF else { return nil }
                while i < n, b[i] == 0xFF { i += 1 }
                guard i < n else { return nil }
                let marker = b[i]
                i += 1
                if marker == 0xD9 {
                    result.end = i
                    return result.scans.isEmpty ? nil : result
                }
                // Restart, TEM and a second SOI have no place between segments.
                guard marker != 0x00, marker != 0x01, !(0xD0...0xD8).contains(marker),
                    i + 2 <= n
                else { return nil }
                let length = Int(b[i]) << 8 | Int(b[i + 1])
                guard length >= 2, i + length <= n else { return nil }
                result.segments.append(.init(marker: marker, payload: (i + 2)..<(i + length)))
                i += length
                guard marker == 0xDA else { continue }
                let start = i
                while i < n {
                    guard let hit = memchr(b.baseAddress! + i, 0xFF, n - i) else {
                        i = n
                        break
                    }
                    i = b.baseAddress!.distance(to: hit.assumingMemoryBound(to: UInt8.self))
                    guard i + 1 < n else { return nil }
                    let next = b[i + 1]
                    if next == 0x00 || (0xD0...0xD7).contains(next) {
                        i += 2
                    } else if next == 0xFF {
                        i += 1
                    } else {
                        break
                    }
                }
                guard i < n else { return nil }
                result.scans.append(start..<i)
            }
        }
    }

    private static let codingMarkers: Set<UInt8> = [0xDB, 0xC4, 0xDD, 0xC0, 0xC1, 0xC2, 0xDA]

    /// True if both files hold the same quantization and Huffman tables, frame and
    /// scan headers and the same coded bytes, in the same order.
    static func sameCodedPicture(
        _ a: Data, _ x: WSSJPEGStructure, _ b: Data, _ y: WSSJPEGStructure
    ) -> Bool {
        func items(_ s: WSSJPEGStructure) -> [(marker: UInt8, range: Range<Int>)] {
            var result: [(UInt8, Range<Int>)] = []
            var scan = 0
            for segment in s.segments where codingMarkers.contains(segment.marker) {
                result.append((segment.marker, segment.payload))
                if segment.marker == 0xDA {
                    result.append((0, s.scans[scan]))
                    scan += 1
                }
            }
            return result
        }
        let left = items(x)
        let right = items(y)
        guard left.count == right.count, !left.isEmpty else { return false }
        return a.withUnsafeBytes { ra in
            b.withUnsafeBytes { rb in
                for (p, q) in zip(left, right) {
                    guard p.marker == q.marker, p.range.count == q.range.count else {
                        return false
                    }
                    guard
                        p.range.isEmpty
                            || memcmp(
                                ra.baseAddress! + p.range.lowerBound,
                                rb.baseAddress! + q.range.lowerBound, p.range.count) == 0
                    else { return false }
                }
                return true
            }
        }
    }
}

/// Decides whether a JPEG import is stored as it is (cleaned of metadata, coded picture
/// data unchanged) or goes through the PNG normalization. Everything is derived from
/// the bytes the caller already holds; the source file is never opened again.
enum WSSJPEGNativeImport {
    /// Returns the cleaned file, or nil if the PNG normalization must be used.
    /// Truncated files throw; they are never rescued by the PNG path.
    static func prepare(
        _ bytes: Data, source: CGImageSource, properties: [CFString: Any], width: Int, height: Int
    ) throws -> Data? {
        if try MediaFileIntegrity.isTruncated(bytes) { throw WSSImageImportError.truncated }
        // Rotation or mirroring is baked into pixels only by the PNG path.
        guard (properties[kCGImagePropertyOrientation] as? Int ?? 1) == 1,
            let layout = WSSJPEGStructure.parse(bytes),
            eligible(bytes, layout, width: width, height: height),
            !hasPictureRelevantExtras(bytes, layout),
            colorIsSafe(bytes, layout, source: source),
            case let cleaned = rewrite(bytes, layout), cleaned.count <= WSSImageImporter.inputLimit,
            let result = WSSJPEGStructure.parse(cleaned), result.end == cleaned.count,
            onlyAllowedSegments(cleaned, result),
            sameIccProfile(bytes, layout, cleaned, result),
            WSSJPEGStructure.sameCodedPicture(bytes, layout, cleaned, result),
            decodable(cleaned, width: width, height: height)
        else { return nil }
        return cleaned
    }

    static func eligible(
        _ bytes: Data, _ layout: WSSJPEGStructure, width: Int, height: Int
    ) -> Bool {
        let notFrame: Set<UInt8> = [0xC4, 0xC8, 0xCC]
        let frames = layout.segments.filter {
            (0xC0...0xCF).contains($0.marker) && !notFrame.contains($0.marker)
        }
        // One 8-bit Huffman frame (baseline, extended sequential or progressive).
        guard frames.count == 1, let frame = frames.first,
            [0xC0, 0xC1, 0xC2].contains(frame.marker), frame.payload.count >= 6 + 9
        else { return false }
        let f = frame.payload.lowerBound
        guard bytes[f] == 8, bytes[f + 5] == 3,
            Int(bytes[f + 1]) << 8 | Int(bytes[f + 2]) == height,
            Int(bytes[f + 3]) << 8 | Int(bytes[f + 4]) == width
        else { return false }
        // Component identifiers 'R', 'G', 'B' mean unconverted RGB data.
        let ids = [bytes[f + 6], bytes[f + 9], bytes[f + 12]]
        guard ids != [0x52, 0x47, 0x42] else { return false }
        // Adobe (APP14) can redefine the color transform; DNL redefines the height.
        for segment in layout.segments {
            if segment.marker == 0xEE { return false }
            if segment.marker == 0xDC { return false }
        }
        return true
    }

    /// Identifiers of multi-picture, gain-map and HDR information (APPn payloads and
    /// trailing data). The list is a best-effort filter, not proof that nothing
    /// else relevant is present; when in doubt the PNG import is used.
    private static let relevantIdentifiers: [[UInt8]] = [
        "MPF\0", "hdrgm", "GainMap", "gainmap", "HDRGain", "HDRMap", "21496", "urn:iso:std:iso",
        "apple_desktop", "AuxiliaryImage", "Container:Directory", "GContainer", "Item:Semantic",
    ].map { Array($0.utf8) }
    /// Signatures of other containers; only meaningful behind the end marker (inside
    /// EXIF a TIFF header is normal).
    private static let trailingSignatures: [[UInt8]] =
        ["ftyp", "heic", "RIFF", "WEBP", "GIF8", "II*\0", "MM\0*"].map { Array($0.utf8) }
        + [[0x89, 0x50, 0x4E, 0x47]]

    /// Multi-picture files, gain maps and other additional pictures change what a viewer
    /// shows. They, and trailing data that cannot be classified as unneeded, are not
    /// stored natively. Unneeded trailing data: nothing, one repeated byte (padding), or
    /// plain text without any known identifier.
    static func hasPictureRelevantExtras(_ bytes: Data, _ layout: WSSJPEGStructure) -> Bool {
        func contains(_ range: Range<Int>, _ list: [[UInt8]] = relevantIdentifiers) -> Bool {
            let slice = bytes[range]
            return list.contains { id in slice.range(of: Data(id)) != nil }
        }
        for segment in layout.segments where segment.marker != 0xDA && segment.marker != 0xDB {
            // Quantization and Huffman tables are binary and cannot be classified by name.
            if [0xC0, 0xC1, 0xC2, 0xC4, 0xDD].contains(segment.marker) { continue }
            if contains(segment.payload) { return true }
        }
        let trailing = layout.end..<bytes.count
        guard !trailing.isEmpty else { return false }
        let tail = bytes[trailing]
        if tail.range(of: Data([0xFF, 0xD8])) != nil || contains(trailing)
            || contains(trailing, trailingSignatures)
        {
            return true
        }
        let first = tail[tail.startIndex]
        if tail.allSatisfy({ $0 == first }) { return false }
        let text = tail.allSatisfy { $0 == 9 || $0 == 10 || $0 == 13 || (32...126).contains($0) }
        return !text
    }

    static func iccSegments(_ bytes: Data, _ layout: WSSJPEGStructure) -> [Data] {
        let tag = Array("ICC_PROFILE".utf8) + [0]
        return layout.segments.filter {
            $0.marker == 0xE2 && $0.payload.count > tag.count
                && bytes[$0.payload.lowerBound..<$0.payload.lowerBound + tag.count].elementsEqual(
                    tag)
        }.map { Data(bytes[$0.payload]) }
    }

    /// Without an embedded profile the picture is interpreted as device RGB, as in
    /// the PNG path. With one, only the system's sRGB space is stored natively.
    static func colorIsSafe(
        _ bytes: Data, _ layout: WSSJPEGStructure, source: CGImageSource
    ) -> Bool {
        guard !iccSegments(bytes, layout).isEmpty else { return true }
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return false }
        return image.colorSpace?.name == CGColorSpace.sRGB
    }

    /// Rewrites the file from its own segments, keeping only what is needed to draw
    /// the picture: coding segments, a JFIF header without thumbnail and the ICC
    /// profile. EXIF, GPS, XMP, IPTC, comments, previews, vendor segments and all data
    /// behind the end marker are dropped; the coded bytes are copied unchanged.
    ///
    /// `CGImageDestinationCopyImageSource` with empty metadata was evaluated first
    /// (J2, J4): it removes the content but leaves empty XMP and Photoshop segments
    /// and keeps the data behind the end marker, so it does not meet the requirement
    /// by itself. Filtering by structure gives the guarantee by construction.
    static func rewrite(_ bytes: Data, _ layout: WSSJPEGStructure) -> Data {
        let coding: Set<UInt8> = [0xDB, 0xC4, 0xDD, 0xC0, 0xC1, 0xC2, 0xDA]
        let icc = Array("ICC_PROFILE".utf8) + [0]
        var out = Data([0xFF, 0xD8])
        out.reserveCapacity(bytes.count)
        var scan = 0
        for segment in layout.segments {
            let p = segment.payload
            let keep: Bool
            switch segment.marker {
            case _ where coding.contains(segment.marker): keep = true
            case 0xE0:
                keep =
                    p.count == 14
                    && bytes[p.lowerBound..<p.lowerBound + 5].elementsEqual([
                        0x4A, 0x46, 0x49, 0x46, 0,
                    ])
                    && bytes[p.upperBound - 2] == 0 && bytes[p.upperBound - 1] == 0
            case 0xE2:
                keep =
                    p.count > icc.count
                    && bytes[p.lowerBound..<p.lowerBound + icc.count].elementsEqual(icc)
            default: keep = false
            }
            if keep {
                let length = p.count + 2
                out += [0xFF, segment.marker, UInt8(length >> 8), UInt8(length & 0xFF)]
                out += bytes[p]
            }
            if segment.marker == 0xDA {
                out += bytes[layout.scans[scan]]
                scan += 1
            }
        }
        out += [0xFF, 0xD9]
        return out
    }

    /// The cleaned file may hold only the structures needed to draw the picture:
    /// coding segments, a JFIF header without thumbnail and the ICC profile.
    static func onlyAllowedSegments(_ bytes: Data, _ layout: WSSJPEGStructure) -> Bool {
        let coding: Set<UInt8> = [0xDB, 0xC4, 0xDD, 0xC0, 0xC1, 0xC2, 0xDA]
        let icc = Array("ICC_PROFILE".utf8) + [0]
        for segment in layout.segments {
            if coding.contains(segment.marker) { continue }
            let p = segment.payload
            switch segment.marker {
            case 0xE0:
                // JFIF, exactly 14 bytes, thumbnail size 0 x 0.
                guard p.count == 14,
                    bytes[p.lowerBound..<p.lowerBound + 5].elementsEqual([
                        0x4A, 0x46, 0x49, 0x46, 0,
                    ]),
                    bytes[p.upperBound - 2] == 0, bytes[p.upperBound - 1] == 0
                else { return false }
            case 0xE2:
                guard p.count > icc.count,
                    bytes[p.lowerBound..<p.lowerBound + icc.count].elementsEqual(icc)
                else { return false }
            default:
                return false
            }
        }
        return true
    }

    static func sameIccProfile(
        _ a: Data, _ x: WSSJPEGStructure, _ b: Data, _ y: WSSJPEGStructure
    ) -> Bool {
        iccSegments(a, x) == iccSegments(b, y)
    }
}

extension WSSJPEGNativeImport {
    /// The result is a single JPEG picture of the declared size (header level only;
    /// the picture is decoded once, later, when the resource is prepared).
    static func decodable(_ bytes: Data, width: Int, height: Int) -> Bool {
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
            CGImageSourceGetCount(source) == 1,
            CGImageSourceGetType(source) as String? == UTType.jpeg.identifier,
            let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return false }
        return props[kCGImagePropertyPixelWidth] as? Int == width
            && props[kCGImagePropertyPixelHeight] as? Int == height
            && (props[kCGImagePropertyOrientation] as? Int ?? 1) == 1
    }
}
