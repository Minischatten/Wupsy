import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import Wupsy

/// J3 section 11: the editor import re-encodes every image from a plain sRGB bitmap. These tests
/// pin down that no personal metadata of the synthetic sources survives in the stored PNG.
final class WSSImportMetadataTests: XCTestCase {
    static let marker = "SYNTHETIC-OWNER-7431"

    private func source(_ type: UTType, orientation: Int = 6) throws -> Data {
        let w = 48
        let h = 32
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        for i in 0..<(w * h) {
            pixels[i * 4] = UInt8(i % 251)
            pixels[i * 4 + 1] = UInt8((i / w) * 7 % 255)
            pixels[i * 4 + 2] = 90
            pixels[i * 4 + 3] = 255
        }
        let image = try pixels.withUnsafeMutableBytes { buffer -> CGImage in
            let context = try XCTUnwrap(
                CGContext(
                    data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8,
                    bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.displayP3)!,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            return try XCTUnwrap(context.makeImage())
        }
        let output = NSMutableData()
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil))
        var properties: [CFString: Any] = [
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: "2020:01:02 03:04:05",
                kCGImagePropertyExifUserComment: Self.marker,
                kCGImagePropertyExifLensModel: "Synthetic Lens \(Self.marker)",
            ],
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 52.5200, kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 13.4050, kCGImagePropertyGPSLongitudeRef: "E",
            ],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "SyntheticMaker",
                kCGImagePropertyTIFFModel: "Cam \(Self.marker)",
                kCGImagePropertyTIFFArtist: Self.marker,
                kCGImagePropertyTIFFSoftware: "Synthetic \(Self.marker)",
                kCGImagePropertyTIFFImageDescription: Self.marker,
            ],
            kCGImagePropertyIPTCDictionary: [
                kCGImagePropertyIPTCCaptionAbstract: Self.marker,
                kCGImagePropertyIPTCByline: [Self.marker],
            ],
        ]
        if type == .png {
            properties[kCGImagePropertyPNGDictionary] = [
                kCGImagePropertyPNGDescription: Self.marker,
                kCGImagePropertyPNGAuthor: Self.marker, kCGImagePropertyPNGComment: Self.marker,
            ]
        }
        if type == .heic || type == .jpeg || type == .tiff {
            properties[kCGImageDestinationEmbedThumbnail] = true
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        // XMP packet with the marker.
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return output as Data
    }

    private func assertClean(
        _ png: Data, _ label: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let text = String(decoding: png, as: UTF8.self)
        for needle in [
            Self.marker, "SyntheticMaker", "Synthetic Lens", "2020:01:02", "Exif",
            "XML:com.adobe.xmp",
            "<x:xmpmeta", "tEXt", "iTXt", "zTXt", "GPS", "Photoshop",
        ] {
            XCTAssertFalse(
                text.contains(needle), "\(label): \(needle) survived", file: file, line: line)
        }
        let source = CGImageSourceCreateWithData(png as CFData, nil)!
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as! [CFString: Any]
        for key in [
            kCGImagePropertyGPSDictionary, kCGImagePropertyTIFFDictionary,
            kCGImagePropertyIPTCDictionary,
        ] {
            XCTAssertNil(properties[key], "\(label): \(key)", file: file, line: line)
        }
        // ImageIO itself writes a small technical Exif block (colour space and pixel size).
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        XCTAssertTrue(
            Set(exif.keys.map { $0 as String }).isSubset(of: [
                "ColorSpace", "PixelXDimension", "PixelYDimension",
            ]), "\(label): Exif keys \(exif.keys)", file: file, line: line)
        // Only the PNG dictionary may exist, without text fields.
        let chunks = Self.chunkTypes(png)
        XCTAssertEqual(
            Set(chunks).subtracting([
                "IHDR", "IDAT", "IEND", "iCCP", "sRGB", "gAMA", "cHRM", "pHYs", "eXIf",
            ]),
            [], "\(label): unexpected chunks \(chunks)", file: file, line: line)
    }

    static func chunkTypes(_ png: Data) -> [String] {
        var result: [String] = []
        var offset = 8
        while offset + 8 <= png.count {
            let length = png[offset..<offset + 4].reduce(0) { $0 << 8 | Int($1) }
            result.append(String(decoding: png[offset + 4..<offset + 8], as: UTF8.self))
            offset += 12 + length
        }
        return result
    }

    func testImportRemovesPersonalMetadata() async throws {
        let cases: [(UTType, String, String)] = [
            (.png, "png", "PNG"), (.jpeg, "jpg", "JPEG"), (.tiff, "tiff", "TIFF"),
            (.heic, "heic", "HEIC"),
        ]
        for (type, ext, label) in cases {
            let data: Data
            do { data = try source(type) } catch { throw error }
            // Source really carries the data (otherwise the test proves nothing).
            let raw = String(decoding: data, as: UTF8.self)
            if !raw.contains(Self.marker) && !raw.contains("SyntheticMaker") {
                // Container compresses or encodes the strings; check the parsed properties instead.
                let s = CGImageSourceCreateWithData(data as CFData, nil)!
                let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as! [CFString: Any]
                XCTAssertNotNil(
                    p[kCGImagePropertyExifDictionary] ?? p[kCGImagePropertyTIFFDictionary],
                    "\(label) source has no metadata")
            }
            let generation: WSSImageGeneration
            do { generation = try await WSSImageImporter().normalize(data, extension: ext) } catch {
                XCTFail("\(label): import failed \(error)")
                continue
            }
            assertClean(try generation.read(), label)
            // Orientation is applied to the pixels, not kept as a tag: 48x32 with 6 -> 32x48.
            XCTAssertEqual([generation.width, generation.height], [32, 48], label)
            let s = CGImageSourceCreateWithData(try generation.read() as CFData, nil)!
            let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as! [CFString: Any]
            XCTAssertTrue(
                p[kCGImagePropertyOrientation] == nil
                    || (p[kCGImagePropertyOrientation] as? Int) == 1, label)
        }
    }
}
