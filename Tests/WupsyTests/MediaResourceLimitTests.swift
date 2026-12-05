import AppKit
import ImageIO
import XCTest

@testable import Wupsy

/// Synthetic pictures only. Sizes beyond the limits are mostly declared in headers,
/// so that no large resource is ever produced.
@MainActor final class MediaResourceLimitTests: XCTestCase {
    private var root: URL!
    private var defaults: UserDefaults!
    private var suite: String!
    private var libraries: [Library] = []
    private let files = FileManager.default

    override func setUpWithError() throws {
        suite = "WupsyMediaLimits-" + UUID().uuidString
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(false, forKey: "conserve")
        defaults.set(false, forKey: "pauseOnBattery")
        root = files.temporaryDirectory.appendingPathComponent(suite).resolvingSymlinksInPath()
        try files.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws {
        for library in libraries { library.stop() }
        libraries.removeAll()
        defaults.removePersistentDomain(forName: suite)
        try files.removeItem(at: root)
    }

    private func write(_ name: String, _ data: Data) throws -> URL {
        let url = root.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }
    /// A complete PNG container that only declares its size. Its pixel data is empty.
    private func declaredPNG(_ width: UInt32, _ height: UInt32) -> Data {
        func word(_ value: UInt32) -> [UInt8] {
            [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: value >> $0) }
        }
        func chunk(_ type: String, _ payload: [UInt8]) -> [UInt8] {
            let body = Array(type.utf8) + payload
            var crc: UInt32 = 0xFFFF_FFFF
            for byte in body {
                crc ^= UInt32(byte)
                for _ in 0..<8 { crc = crc >> 1 ^ (crc & 1 == 1 ? 0xEDB8_8320 : 0) }
            }
            return word(UInt32(payload.count)) + body + word(~crc)
        }
        return Data(
            [137, 80, 78, 71, 13, 10, 26, 10]
                + chunk("IHDR", word(width) + word(height) + [8, 0, 0, 0, 0])
                + chunk("IDAT", [0x78, 0x9C, 0x03, 0x00, 0x00, 0x00, 0x00, 0x01])
                + chunk("IEND", []))
    }
    /// A GIF with the given canvas and frames of a single pixel.
    private func gif(_ width: Int, _ height: Int, frames: Int = 1) -> Data {
        func short(_ value: Int) -> [UInt8] { [UInt8(value & 255), UInt8(value >> 8 & 255)] }
        var data = Data(Array("GIF89a".utf8) + short(width) + short(height) + [0x80, 0, 0])
        data.append(contentsOf: [255, 255, 255, 0, 0, 0])
        let frame: [UInt8] = [0x2C, 0, 0, 0, 0, 1, 0, 1, 0, 0, 2, 2, 0x44, 1, 0]
        for _ in 0..<frames { data.append(contentsOf: frame) }
        data.append(0x3B)
        return data
    }
    private func picture(
        _ name: String, type: String, width: Int, height: Int, pages: Int = 1, noise: Bool = true
    ) throws -> URL {
        // HEIC is written in colour; all other samples are 8 bit gray.
        let channels = type == "public.heic" ? 4 : 1
        var pixels = [UInt8](repeating: 90, count: width * height * channels)
        if noise {
            var seed: UInt32 = 7
            for index in pixels.indices {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                pixels[index] = UInt8(seed >> 24)
            }
        }
        let provider = try XCTUnwrap(CGDataProvider(data: Data(pixels) as CFData))
        let image = try XCTUnwrap(
            CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8 * channels,
                bytesPerRow: width * channels,
                space: channels == 1
                    ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(
                    rawValue: channels == 1 ? 0 : CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let url = root.appendingPathComponent(name)
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithURL(url as CFURL, type as CFString, pages, nil))
        for _ in 0..<pages { CGImageDestinationAddImage(destination, image, nil) }
        XCTAssertTrue(CGImageDestinationFinalize(destination), name)
        return url
    }
    private func reason(
        _ url: URL, import importing: Bool = false, file: StaticString = #filePath,
        line: UInt = #line
    ) -> MediaResourceError? {
        do {
            if importing {
                try MediaResourceCheck.inspectImport(url)
            } else {
                try MediaResourceCheck.inspect(url)
            }
            return nil
        } catch let error as MediaResourceError {
            return error
        } catch {
            XCTFail("Unexpected error \(error)", file: file, line: line)
            return nil
        }
    }
    private func store() -> ManagedWallpaperStore {
        ManagedWallpaperStore(storage: root.appendingPathComponent("Support/library.json"))
    }
    private func storedFiles() -> [String] {
        let support = root.appendingPathComponent("Support")
        return files.enumerator(atPath: support.path)?.compactMap { $0 as? String }.filter {
            var directory: ObjCBool = false
            files.fileExists(
                atPath: support.appendingPathComponent($0).path, isDirectory: &directory)
            return !directory.boolValue || $0.contains(".import-")
        } ?? []
    }

    func testLimitsAreInclusiveAndOverflowSafe() {
        let image = MediaResourceLimit.image
        XCTAssertTrue(image.allows(width: 15_000, height: 10_000))
        XCTAssertFalse(image.allows(width: 15_000, height: 10_001))
        XCTAssertTrue(image.allows(width: 32_768, height: 4577))
        XCTAssertFalse(image.allows(width: 32_768, height: 4578))
        XCTAssertFalse(image.allows(width: 32_769, height: 1))
        XCTAssertFalse(image.allows(width: 1, height: 32_769))
        let canvas = MediaResourceLimit.gifCanvas
        XCTAssertTrue(canvas.allows(width: 4096, height: 4096))
        XCTAssertFalse(canvas.allows(width: 4096, height: 4097))
        XCTAssertTrue(canvas.allows(width: 5120, height: 2880))
        XCTAssertTrue(canvas.allows(width: 8192, height: 2048))
        XCTAssertFalse(canvas.allows(width: 8193, height: 1))
        XCTAssertFalse(canvas.allows(width: 1, height: 8193))
        let unbounded = MediaResourceLimit(maximumPixels: .max, maximumSide: .max)
        XCTAssertFalse(unbounded.allows(width: .max, height: .max))
        XCTAssertFalse(unbounded.allows(width: .max, height: 2))
        for (width, height) in [(0, 1), (1, 0), (-1, 1), (1, -1), (.min, .min)] {
            XCTAssertFalse(image.allows(width: width, height: height))
        }
        XCTAssertEqual(MediaResourceLimit.maximumGIFFrames, 20_000)
    }

    func testImageHeaderLimitsApplyWithoutPixelData() throws {
        // At the limits the size is accepted. macOS may still decline the empty data.
        for (width, height) in [(15_000, 10_000), (32_768, 1), (1, 32_768)] {
            let url = try write("at.png", declaredPNG(UInt32(width), UInt32(height)))
            XCTAssertTrue([nil, .undecodable].contains(reason(url)), "\(width)x\(height)")
        }
        let largest = try picture(
            "largest.png", type: "public.png", width: 15_000, height: 10_000, noise: false)
        XCTAssertNil(reason(largest, import: true))
        for (width, height) in [
            (15_000, 10_001), (32_769, 1), (1, 32_769), (2_147_483_647, 2_147_483_647),
            (4_294_967_295, 4_294_967_295),
        ] {
            let url = try write("above.png", declaredPNG(UInt32(width), UInt32(height)))
            XCTAssertEqual(reason(url), .imageTooLarge(width: width, height: height))
            XCTAssertEqual(
                reason(url, import: true), .imageTooLarge(width: width, height: height))
        }
        for (width, height) in [(0, 10), (10, 0)] {
            let url = try write("zero.png", declaredPNG(UInt32(width), UInt32(height)))
            XCTAssertEqual(reason(url), .invalidDimensions)
        }
    }

    func testGIFHeaderAndFrameLimits() async throws {
        for (width, height) in [(5120, 2880), (4096, 4096), (8192, 2048)] {
            let url = try picture(
                "at.gif", type: "com.compuserve.gif", width: width, height: height)
            XCTAssertNil(reason(url, import: true), "\(width)x\(height)")
        }
        // macOS itself refuses a large canvas with implausibly little data.
        XCTAssertEqual(reason(try write("sparse.gif", gif(5120, 2880))), .undecodable)
        for (width, height) in [(4096, 4097), (8193, 1), (1, 8193), (65_535, 65_535)] {
            let url = try write("above.gif", gif(width, height))
            XCTAssertEqual(reason(url), .gifTooLarge(width: width, height: height))
        }
        // The canvas is refused from its fixed header alone, without any frame.
        let headerOnly = try write("header.gif", gif(65_535, 65_535).prefix(10))
        XCTAssertEqual(
            reason(headerOnly, import: true), .gifTooLarge(width: 65_535, height: 65_535))
        XCTAssertNil(reason(try write("most.gif", gif(2, 2, frames: 20_000)), import: true))
        let tooMany = try write("many.gif", gif(2, 2, frames: 20_001))
        XCTAssertEqual(reason(tooMany), .gifFrameCount(20_001))
        XCTAssertEqual(reason(tooMany, import: true), .gifFrameCount(20_001))
        func player(_ url: URL) -> GIFPlayer {
            GIFPlayer(url: url, size: CGSize(width: 64, height: 64), maxPixel: 64, fps: 30)
        }
        let refused = player(tooMany)
        defer { refused.stop() }
        var failure: RuntimeDiagnostic?
        refused.onFailure = { failure = $0 }
        let most = player(root.appendingPathComponent("most.gif"))
        defer { most.stop() }
        most.onFailure = { XCTFail($0.technicalDescription) }
        for _ in 0..<500 where failure == nil || most.frameCount == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(failure, .media(.gifFrameCount(20_001)))
        XCTAssertEqual(most.frameCount, 20_000)
    }

    func testUnreadableContentAndMissingFilesStayDistinct() throws {
        for data in [Data(), Data("not a picture".utf8), Data("GIF89a".utf8)] {
            let url = try write("bad-\(data.count).png", data)
            XCTAssertNotNil(reason(url))
        }
        // A GIF without a canvas size is measured by its first frame, as macOS does.
        XCTAssertNil(reason(try write("zero.gif", gif(0, 0))))
        XCTAssertEqual(reason(try write("text.png", Data("not a picture".utf8))), .undecodable)
        let missing = root.appendingPathComponent("missing.png")
        XCTAssertThrowsError(try MediaResourceCheck.inspect(missing)) {
            XCTAssertFalse($0 is MediaResourceError)
        }
        XCTAssertNil(MediaResourceCheck.rejection(missing))
    }

    func testCentralDecoderRefusesDecodablePicturesBeyondTheLimits() async throws {
        let wide = try picture("wide.png", type: "public.png", width: 32_769, height: 1)
        let canvas = try picture("wide.gif", type: "com.compuserve.gif", width: 8193, height: 1)
        for url in [wide, canvas] {
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            XCTAssertNotNil(CGImageSourceCreateImageAtIndex(source, 0, nil))
            let image = await ImageLoader.shared.image(url, maxPixel: 64)
            XCTAssertNil(image)
        }
        let allowed = try picture("limit.png", type: "public.png", width: 32_768, height: 1)
        let image = await ImageLoader.shared.image(allowed, maxPixel: 64)
        XCTAssertNotNil(image)
    }

    func testHighResolutionPicturesImport() async throws {
        let store = store()
        for (name, type, width, height) in [
            ("4k.png", "public.png", 3840, 2160), ("8k.png", "public.png", 7680, 4320),
            ("8k.jpg", "public.jpeg", 7680, 4320), ("8k.heic", "public.heic", 7680, 4320),
            ("5k.gif", "com.compuserve.gif", 5120, 2880),
        ] {
            let source = try picture(name, type: type, width: width, height: height)
            let item = try await store.importWallpaper(source, existing: [])
            XCTAssertEqual(try Data(contentsOf: item.url), try Data(contentsOf: source), name)
        }
    }

    func testCutFilesAreRefusedAndCompleteOnesAccepted() throws {
        let samples = [
            try picture("a.png", type: "public.png", width: 320, height: 240),
            try picture("a.jpg", type: "public.jpeg", width: 320, height: 240),
            try picture("a.tiff", type: "public.tiff", width: 320, height: 240),
            try picture("pages.tiff", type: "public.tiff", width: 160, height: 120, pages: 3),
            try picture("a.heic", type: "public.heic", width: 640, height: 480),
            try picture("a.gif", type: "com.compuserve.gif", width: 320, height: 240, pages: 3),
        ]
        for sample in samples {
            let whole = try Data(contentsOf: sample)
            XCTAssertNil(reason(sample, import: true), sample.lastPathComponent)
            for length in [
                whole.count / 10, whole.count / 2, whole.count * 9 / 10, whole.count - 64,
            ] {
                let cut = try write("cut-" + sample.lastPathComponent, whole.prefix(length))
                XCTAssertEqual(
                    reason(cut, import: true), .truncated,
                    "\(sample.lastPathComponent) at \(length) of \(whole.count)")
            }
        }
    }

    func testTolerancesAndUnjudgedData() throws {
        // Some writers omit the GIF trailer; such files stay usable.
        let whole = gif(4, 4, frames: 3)
        XCTAssertNil(reason(try write("open.gif", whole.dropLast()), import: true))
        XCTAssertEqual(reason(try write("cut.gif", whole.dropLast(5)), import: true), .truncated)
        for (name, type) in [
            ("t.png", "public.png"), ("t.jpg", "public.jpeg"), ("t.heic", "public.heic"),
            ("t.tiff", "public.tiff"), ("t.gif", "com.compuserve.gif"),
        ] {
            let url = try picture(name, type: type, width: 64, height: 48)
            var data = try Data(contentsOf: url)
            data.append(Data(repeating: 0, count: 100))
            XCTAssertNil(reason(try write("tail-" + name, data), import: true), name)
        }
        let bitmap = try picture("b.bmp", type: "com.microsoft.bmp", width: 32, height: 32)
        XCTAssertNil(reason(bitmap, import: true))
    }

    func testRefusedImportsLeaveNothingBehind() async throws {
        let store = store()
        let complete = try Data(
            contentsOf: picture("whole.png", type: "public.png", width: 320, height: 240))
        let cases: [(String, Data, MediaResourceError)] = [
            (
                "large.png", declaredPNG(15_000, 10_001),
                .imageTooLarge(width: 15_000, height: 10_001)
            ),
            ("large.gif", gif(4096, 4097), .gifTooLarge(width: 4096, height: 4097)),
            ("frames.gif", gif(2, 2, frames: 20_001), .gifFrameCount(20_001)),
            ("cut.png", complete.prefix(complete.count / 2), .truncated),
            ("text.png", Data("not a picture".utf8), .undecodable),
        ]
        for (name, data, expected) in cases {
            let source = try write(name, data)
            do {
                _ = try await store.importWallpaper(source, existing: [])
                XCTFail("Imported \(name)")
            } catch {
                XCTAssertEqual(error as? MediaResourceError, expected, name)
            }
            XCTAssertEqual(try Data(contentsOf: source), data, name)
            XCTAssertEqual(storedFiles(), [], name)
        }
    }

    func testReasonsAreConcreteInBothLanguages() {
        let errors: [MediaResourceError] = [
            .undecodable, .invalidDimensions, .imageTooLarge(width: 20_000, height: 10_000),
            .gifTooLarge(width: 7680, height: 4320), .gifFrameCount(20_001), .truncated,
        ]
        for error in errors {
            let german = error.localized(language: "de")
            let english = error.localized(language: "en")
            XCTAssertNotEqual(german, english)
            for text in [german, english] {
                XCTAssertFalse(text.contains("media."), text)
                XCTAssertFalse(text.contains("%"), text)
            }
            let report = ImportFailurePresentation(
                source: root.appendingPathComponent("a.png"), error: error, language: "de")
            XCTAssertEqual(report.explanation, german)
            XCTAssertTrue(report.technicalDetails.contains(english))
        }
        XCTAssertTrue(errors[2].localized(language: "de").contains("150.000.000"))
        XCTAssertTrue(errors[2].localized(language: "en").contains("32,768"))
        XCTAssertTrue(errors[3].localized(language: "de").contains("MP4"))
        XCTAssertTrue(errors[3].localized(language: "en").contains("MP4"))
        XCTAssertTrue(errors[3].localized(language: "en").contains("16,777,216"))
    }

    private func library() throws -> Library {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let library = Library(
            storage: root.appendingPathComponent("library.json"), defaults: defaults,
            targetScreens: { [screen] },
            rendererStart: { renderer, _ in renderer.setPaused(false) })
        libraries.append(library)
        return library
    }
    private func entry(_ url: URL, _ kind: WallpaperKind) -> Wallpaper {
        Wallpaper(
            title: url.lastPathComponent, path: url.path, root: root.path, kind: kind)
    }

    func testStoredEntriesBeyondTheLimitsKeepTheRunningWallpaper() async throws {
        let library = try library()
        let first = entry(try picture("ok.png", type: "public.png", width: 8, height: 8), .image)
        guard case .accepted = await library.apply(first).outcome else {
            return XCTFail("Expected acceptance")
        }
        let renderer = try XCTUnwrap(library.renderers.first)
        let oversized = [
            entry(try picture("old.png", type: "public.png", width: 32_769, height: 1), .image),
            entry(try write("old.gif", gif(4096, 4097)), .web),
            entry(try write("many.gif", gif(2, 2, frames: 20_001)), .web),
        ]
        for paused in [false, true] {
            library.manuallyPaused = paused
            for item in oversized {
                let bytes = try Data(contentsOf: item.url)
                let thumbnail = await ImageLoader.shared.thumbnail(item, maxPixel: 480)
                XCTAssertNil(thumbnail)
                let expected = try XCTUnwrap(MediaResourceCheck.rejection(item.url))
                library.importFailureReport = nil
                guard case .failed(let error) = await library.apply(item).outcome else {
                    return XCTFail("Expected refusal")
                }
                XCTAssertEqual(error as? MediaResourceError, expected)
                XCTAssertNotNil(library.importFailureReport)
                XCTAssertTrue(library.renderers.first === renderer)
                XCTAssertFalse(renderer.stopped)
                XCTAssertEqual(library.active?.id, first.id)
                XCTAssertEqual(defaults.string(forKey: "activeWallpaper"), first.id.uuidString)
                XCTAssertEqual(library.manuallyPaused, paused)
                XCTAssertEqual(try Data(contentsOf: item.url), bytes)
            }
        }
    }

    func testUndecodablePicturesKeepTheRunningWallpaper() async throws {
        let library = try library()
        let first = entry(try picture("ok.png", type: "public.png", width: 8, height: 8), .image)
        guard case .accepted = await library.apply(first).outcome else {
            return XCTFail("Expected acceptance")
        }
        let renderer = try XCTUnwrap(library.renderers.first)
        // Refused by the header check before the apply touches anything.
        let refused = entry(try write("text.png", Data("invalid image".utf8)), .image)
        // Accepted by every file check, then refused by the decoder in the transition.
        let damaged = entry(try write("damaged.heic", undecodablePictureData()), .image)
        await assertFailsOnlyInDecoder(damaged.url)
        for item in [refused, damaged] {
            let bytes = try Data(contentsOf: item.url)
            library.importFailureReport = nil
            library.message = nil
            guard case .failed(let error) = await library.apply(item).outcome else {
                return XCTFail("Expected refusal")
            }
            if item.id == refused.id {
                XCTAssertEqual(error as? MediaResourceError, .undecodable)
                XCTAssertNotNil(library.importFailureReport)
            } else {
                XCTAssertEqual(error as? RuntimeDiagnostic, .imageDecode)
                XCTAssertEqual(library.message, RuntimeDiagnostic.imageDecode.technicalDescription)
            }
            XCTAssertTrue(library.renderers.first === renderer)
            XCTAssertFalse(renderer.stopped)
            XCTAssertEqual(library.active?.id, first.id)
            XCTAssertEqual(defaults.string(forKey: "activeWallpaper"), first.id.uuidString)
            XCTAssertEqual(try Data(contentsOf: item.url), bytes)
        }
    }

    func testStoredIncompleteGIFWithinTheLimitsStaysUsable() async throws {
        let url = try write("stored.gif", gif(8, 8, frames: 3).dropLast(5))
        XCTAssertEqual(reason(url, import: true), .truncated)
        XCTAssertNil(MediaResourceCheck.rejection(url))
        let library = try library()
        guard case .accepted = await library.apply(entry(url, .web)).outcome else {
            return XCTFail("Expected acceptance")
        }
    }
}
