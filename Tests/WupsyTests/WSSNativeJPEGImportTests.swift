import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import Wupsy

/// J4: which JPEG files are stored natively, what the cleaning removes and what stays.
final class WSSNativeJPEGImportTests: XCTestCase {
    static let marker = "SYNTHETIC-OWNER-7431"

    // MARK: Fixtures

    /// A JPEG that carries the metadata an importer must not keep.
    static func jpegWithMetadata(
        _ space: WSSJPEGUploadTests.Space = .srgb, width: Int = 96, height: Int = 64,
        progressive: Bool = false, orientation: Int? = nil,
        content: WSSJPEGUploadTests.Content = .photo
    ) throws -> Data {
        let plain = try WSSJPEGUploadTests.jpeg(
            space, content, width: width, height: height, progressive: progressive)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(plain as CFData, nil))
        let output = NSMutableData()
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil))
        let metadata = CGImageMetadataCreateMutable()
        for (path, value) in [
            ("tiff:Artist", marker), ("tiff:Make", "SyntheticMaker"),
            ("tiff:Model", "Cam " + marker),
            ("exif:UserComment", marker), ("exif:BodySerialNumber", "SN-" + marker),
            ("dc:creator", marker),
        ] {
            CGImageMetadataSetValueWithPath(metadata, nil, path as CFString, value as CFString)
        }
        if let orientation {
            XCTAssertTrue(
                CGImageMetadataSetValueWithPath(
                    metadata, nil, "tiff:Orientation" as CFString, orientation as CFNumber))
        }
        let options: [CFString: Any] = [
            kCGImageDestinationMetadata: metadata,
            kCGImageDestinationMergeMetadata: true,
        ]
        var error: Unmanaged<CFError>?
        XCTAssertTrue(
            CGImageDestinationCopyImageSource(destination, source, options as CFDictionary, &error))
        return output as Data
    }

    /// Inserts segments behind the first marker segment (or SOI).
    static func inserting(_ segments: [(UInt8, [UInt8])], into jpeg: Data) -> Data {
        var out = Data(jpeg.prefix(2))
        for (marker, payload) in segments {
            let length = payload.count + 2
            out += [0xFF, marker, UInt8(length >> 8), UInt8(length & 0xFF)] + payload
        }
        out += jpeg.dropFirst(2)
        return out
    }

    static func iccSRGB() throws -> Data {
        try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)?.copyICCData() as Data?)
    }
    static func iccSegment(_ profile: Data) -> (UInt8, [UInt8]) {
        (0xE2, Array("ICC_PROFILE".utf8) + [0, 1, 1] + Array(profile))
    }

    private func normalize(_ data: Data, _ ext: String = "jpg") async throws -> WSSImageGeneration {
        try await WSSImageImporter().normalize(data, extension: ext)
    }
    private func decodedPixels(_ data: Data) throws -> [UInt8] {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try XCTUnwrap(
            CGContext(
                data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return pixels
    }
    /// The stored file is a clean, complete JPEG with exactly the coded picture of the source.
    private func assertNative(
        _ source: Data, _ generation: WSSImageGeneration, file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        XCTAssertEqual(generation.kind, .jpeg, file: file, line: line)
        XCTAssertTrue(generation.path.hasPrefix("assets/editor-"), file: file, line: line)
        XCTAssertTrue(generation.path.hasSuffix(".jpg"), file: file, line: line)
        let stored = try generation.read()
        let before = try XCTUnwrap(WSSJPEGStructure.parse(source), file: file, line: line)
        let after = try XCTUnwrap(WSSJPEGStructure.parse(stored), file: file, line: line)
        XCTAssertEqual(
            after.end, stored.count, "data behind the end marker", file: file, line: line)
        XCTAssertTrue(
            WSSJPEGStructure.sameCodedPicture(source, before, stored, after), file: file,
            line: line)
        XCTAssertTrue(
            WSSJPEGNativeImport.onlyAllowedSegments(stored, after), file: file, line: line)
        XCTAssertEqual(try decodedPixels(stored), try decodedPixels(source), file: file, line: line)
        XCTAssertFalse(String(decoding: stored, as: UTF8.self).contains(Self.marker))
    }

    // MARK: Native storage

    func testPlainJPEGIsStoredNativelyWithoutMetadata() async throws {
        let source = try Self.jpegWithMetadata()
        XCTAssertTrue(String(decoding: source, as: UTF8.self).contains(Self.marker))
        let generation = try await normalize(source)
        try assertNative(source, generation)
        XCTAssertLessThan(generation.fingerprint.byteCount, source.count)
        XCTAssertEqual([generation.width, generation.height], [96, 64])
        XCTAssertEqual(generation.definition.encoding, "image")
        XCTAssertEqual(generation.definition.asset, generation.path)
    }

    func testBaselineAndProgressiveKeepTheirCodedData() async throws {
        for progressive in [false, true] {
            let source = try Self.jpegWithMetadata(progressive: progressive, content: .saturated)
            let layout = try XCTUnwrap(WSSJPEGStructure.parse(source))
            XCTAssertEqual(layout.scans.count > 1, progressive)
            let generation = try await normalize(source)
            try assertNative(source, generation)
            let stored = try XCTUnwrap(WSSJPEGStructure.parse(try generation.read()))
            XCTAssertEqual(stored.scans.count, layout.scans.count)
        }
    }

    func testEmbeddedSRGBProfileIsKeptAndOtherProfilesFallBack() async throws {
        let plain = try WSSJPEGUploadTests.jpeg(.srgb, .photo, width: 64, height: 48)
        let tagged = Self.inserting([Self.iccSegment(try Self.iccSRGB())], into: plain)
        let generation = try await normalize(tagged)
        try assertNative(tagged, generation)
        let stored = try generation.read()
        let layout = try XCTUnwrap(WSSJPEGStructure.parse(stored))
        XCTAssertEqual(WSSJPEGNativeImport.iccSegments(stored, layout).count, 1)
        for space in [
            WSSJPEGUploadTests.Space.displayP3, .adobeRGB, .rec2020, .linearSRGB,
        ] {
            let data = try Self.jpegWithMetadata(space)
            let result = try await normalize(data)
            XCTAssertEqual(result.kind, .png, "\(space)")
        }
    }

    func testUnneededDataBehindTheEndMarkerIsRemoved() async throws {
        let base = try Self.jpegWithMetadata()
        let expected = try await normalize(base).fingerprint.byteCount
        let cases: [(String, Data)] = [
            ("padding byte", base + Data(repeating: 0xA5, count: 4096)),
            ("zero padding", base + Data(repeating: 0, count: 512)),
            ("text", base + Data("private note \(Self.marker)".utf8)),
        ]
        for (name, source) in cases {
            let generation = try await normalize(source)
            try assertNative(source, generation)
            XCTAssertEqual(try generation.read().count, expected, name)
        }
    }

    func testPictureRelevantOrUnclearExtrasUsePNGNormalization() async throws {
        let base = try Self.jpegWithMetadata()
        let second = try WSSJPEGUploadTests.jpeg(.srgb, .sharpEdges, width: 32, height: 32)
        let mpf = Self.inserting([(0xE2, Array("MPF".utf8) + [0, 1, 2, 3, 4, 5])], into: base)
        let xmp = { (text: String) in
            Self.inserting(
                [(0xE1, Array("http://ns.adobe.com/xap/1.0/".utf8) + [0] + Array(text.utf8))],
                into: base)
        }
        var varied = Data()
        for i in 0..<600 { varied.append(UInt8((i * 37 + 11) & 0xFF)) }
        let cases: [(String, Data)] = [
            ("MPF with attached JPEG", mpf + second),
            ("MPF with two attached JPEGs", mpf + second + second),
            ("MPF without attached picture", mpf),
            ("XMP hdrgm", xmp("<x:xmpmeta hdrgm:Version=\"1.0\"/>")),
            ("XMP GainMap", xmp("Item:Semantic=\"GainMap\"")),
            ("ISO 21496 in a segment", xmp("urn:iso:std:iso:ts:21496:-1")),
            ("ISO 21496 behind the end", base + Data("urn:iso:std:iso:ts:21496:-1".utf8)),
            ("gain map like", mpf + Data("urn:iso:std:iso:ts:21496:-1".utf8) + second),
            ("second JPEG without MPF", base + second),
            ("marker lookalike", base + Data([0xFF, 0xD9, 0xFF, 0xD8, 0xFF, 0xD9, 0x00])),
            ("unclassifiable binary data", base + varied),
            ("PNG behind the end", base + Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3])),
        ]
        for (name, source) in cases {
            let generation = try await normalize(source)
            XCTAssertEqual(generation.kind, .png, name)
            // The fallback is the unchanged PNG normalization of the decoded picture.
            XCTAssertEqual(generation.width, 96, name)
            let bytes = try generation.read()
            XCTAssertEqual(Array(bytes.prefix(8)), [137, 80, 78, 71, 13, 10, 26, 10], name)
            XCTAssertNil(bytes.range(of: Data(Self.marker.utf8)), name)
        }
    }

    func testEveryNonPictureSegmentIsRemoved() async throws {
        let base = try WSSJPEGUploadTests.jpeg(.srgb, .photo, width: 64, height: 48)
        let extras: [(UInt8, [UInt8])] = [
            (0xE1, Array("Exif".utf8) + [0, 0] + Array(Self.marker.utf8)),
            (0xE1, Array("http://ns.adobe.com/xap/1.0/".utf8) + [0] + Array(Self.marker.utf8)),
            (0xED, Array("Photoshop 3.0".utf8) + [0] + Array(Self.marker.utf8)),
            (0xFE, Array("comment \(Self.marker)".utf8)),
            (0xE4, Array("vendor \(Self.marker)".utf8)),
            (0xE5, Array("RMETA".utf8) + Array(Self.marker.utf8)),
            (0xEB, Array("Ducky".utf8) + Array(Self.marker.utf8)),
            // JFXX extension with a thumbnail.
            (0xE0, Array("JFXX".utf8) + [0, 0x10] + Array(Self.marker.utf8)),
        ]
        let source = Self.inserting(extras, into: base)
        let generation = try await normalize(source)
        try assertNative(source, generation)
        let layout = try XCTUnwrap(WSSJPEGStructure.parse(try generation.read()))
        XCTAssertTrue(
            Set(layout.segments.map(\.marker)).isSubset(of: [0xE0, 0xDB, 0xC4, 0xC0, 0xDA, 0xDD]))
    }

    func testJFIFWithThumbnailIsDropped() async throws {
        let base = try WSSJPEGUploadTests.jpeg(.srgb, .photo, width: 64, height: 48)
        let layout = try XCTUnwrap(WSSJPEGStructure.parse(base))
        let withThumbnail = Self.inserting(
            [
                (
                    0xE0,
                    Array("JFIF".utf8) + [0, 1, 1, 0, 0, 1, 0, 1, 2, 1]
                        + Array(repeating: 7, count: 6)
                )
            ],
            into: Data(base.prefix(2)) + base[(layout.segments.first!.payload.upperBound)...])
        let generation = try await normalize(withThumbnail)
        try assertNative(withThumbnail, generation)
        let stored = try XCTUnwrap(WSSJPEGStructure.parse(try generation.read()))
        XCTAssertFalse(stored.segments.contains { $0.marker == 0xE0 })
    }

    // MARK: PNG fallback

    func testOrientationsOtherThanOneUseThePNGPath() async throws {
        for orientation in 2...8 {
            let source = try Self.jpegWithMetadata(orientation: orientation)
            let generation = try await normalize(source)
            XCTAssertEqual(generation.kind, .png, "orientation \(orientation)")
            XCTAssertTrue(generation.path.hasSuffix(".png"))
            let swapped = orientation >= 5
            XCTAssertEqual(generation.width, swapped ? 64 : 96, "orientation \(orientation)")
            XCTAssertEqual(generation.height, swapped ? 96 : 64)
        }
        let one = try await normalize(try Self.jpegWithMetadata(orientation: 1))
        XCTAssertEqual(one.kind, .jpeg)
    }

    func testGrayscaleCMYKAndAdobeMarkedFilesUseThePNGPath() async throws {
        for space in [WSSJPEGUploadTests.Space.gray, .cmyk] {
            let source = try Self.jpegWithMetadata(space)
            let generation = try await normalize(source)
            XCTAssertEqual(generation.kind, .png, "\(space)")
        }
        let plain = try WSSJPEGUploadTests.jpeg(.srgb, .photo, width: 64, height: 48)
        let adobe = Self.inserting(
            [(0xEE, Array("Adobe".utf8) + [0, 100, 0, 0, 0, 0, 1])], into: plain)
        let generation = try await normalize(adobe)
        XCTAssertEqual(generation.kind, .png)
        XCTAssertFalse(String(decoding: try generation.read(), as: UTF8.self).contains("Adobe"))
    }

    func testPNGHEICAndTIFFAreProcessedAsBefore() async throws {
        let png = try WSSJPEGUploadTests.png(width: 24, height: 16, alpha: true)
        let result = try await normalize(png, "png")
        XCTAssertEqual(result.kind, .png)
        XCTAssertTrue(result.path.hasSuffix(".png"))
        for (type, ext) in [(UTType.tiff, "tiff"), (UTType.heic, "heic")] {
            let output = NSMutableData()
            let destination = try XCTUnwrap(
                CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil))
            let image = try XCTUnwrap(
                CGImageSourceCreateImageAtIndex(
                    try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil)), 0, nil))
            CGImageDestinationAddImage(destination, image, nil)
            XCTAssertTrue(CGImageDestinationFinalize(destination))
            let generation = try await normalize(output as Data, ext)
            XCTAssertEqual(generation.kind, .png, ext)
        }
    }

    // MARK: Rejection

    func testTruncatedAndDamagedJPEGsAreRejectedNotRescued() async throws {
        let base = try Self.jpegWithMetadata(progressive: true)
        let layout = try XCTUnwrap(WSSJPEGStructure.parse(base))
        let firstScan = layout.scans[0]
        let cuts: [(String, Data)] = [
            ("half", Data(base.prefix(base.count / 2))),
            ("no end marker", Data(base.dropLast(2))),
            ("inside a scan", Data(base.prefix(firstScan.lowerBound + firstScan.count / 2))),
            ("inside a header", Data(base.prefix(40))),
        ]
        for (name, data) in cuts {
            do {
                let generation = try await normalize(data)
                XCTFail("\(name) accepted as \(generation.kind)")
            } catch let error as WSSImageImportError {
                XCTAssertTrue([.truncated, .corrupt].contains(error), "\(name): \(error)")
            }
        }
        // An invalid segment length reaching beyond the file.
        var damaged = base
        damaged[4] = 0xFF
        damaged[5] = 0xFF
        do {
            let generation = try await normalize(damaged)
            XCTFail("invalid length accepted as \(generation.kind)")
        } catch {}
        // The sources are never rescued by the PNG path: nothing was staged.
    }

    func testUndecodableWrongExtensionAndLimitsBehaveAsBefore() async throws {
        let base = try Self.jpegWithMetadata()
        do {
            _ = try await normalize(Data(base.prefix(2)) + Data(repeating: 0x55, count: 100))
            XCTFail("accepted")
        } catch {}
        do {
            _ = try await normalize(base, "png")
            XCTFail("accepted")
        } catch let error as WSSImageImportError { XCTAssertEqual(error, .unsupported) }
        let wide = try WSSJPEGUploadTests.jpeg(.srgb, .gradient, width: 8193, height: 1)
        do {
            _ = try await normalize(wide)
            XCTFail("accepted")
        } catch let error as WSSImageImportError { XCTAssertEqual(error, .dimensions) }
        let big = try await normalize(base).fingerprint.byteCount
        do {
            _ = try await WSSImageImporter().normalize(
                base, extension: "jpg", remainingBudget: big - 1)
            XCTFail("accepted")
        } catch let error as WSSImageImportError { XCTAssertEqual(error, .stagingBudget) }
        // Oversized input is refused before any parsing.
        let huge = Data(count: WSSImageImporter.inputLimit + 1)
        do {
            _ = try await normalize(huge)
            XCTFail("accepted")
        } catch let error as WSSImageImportError { XCTAssertEqual(error, .fileSize) }
    }

    func testFileImportUsesTheSafeReaderAndRefusesSymlinks() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "j4-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("photo.jpg")
        let source = try Self.jpegWithMetadata()
        try source.write(to: file)
        let generation = try await WSSImageImporter().load(file)
        try assertNative(source, generation)
        let link = directory.appendingPathComponent("link.jpg")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        do {
            _ = try await WSSImageImporter().load(link)
            XCTFail("symlink accepted")
        } catch {}
        // The source file is never modified.
        XCTAssertEqual(try Data(contentsOf: file), source)
    }

    func testImportDoesNotLeaveFileDescriptorsOpen() async throws {
        func openCount() -> Int {
            (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count) ?? 0
        }
        let source = try Self.jpegWithMetadata()
        _ = try await normalize(source)
        let before = openCount()
        var generations: [WSSImageGeneration] = []
        for _ in 0..<150 { generations.append(try await normalize(source)) }
        XCTAssertLessThanOrEqual(openCount(), before + 2)
        XCTAssertEqual(Set(generations.map(\.path)).count, 150)
        generations.removeAll()
    }
}
