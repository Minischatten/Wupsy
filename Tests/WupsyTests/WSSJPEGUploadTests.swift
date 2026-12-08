import ImageIO
import MetalKit
import UniformTypeIdentifiers
import XCTest

@testable import Wupsy

/// J3: JPEG image resources are decoded once through ImageIO into 8-bit sRGB and must be
/// bit-identical to the editor's PNG normalization of the same file.
final class WSSJPEGUploadTests: XCTestCase {
    // MARK: Synthetic content

    enum Content: CaseIterable {
        case photo, fineStripes, sharpEdges, saturated, gradient, flatWithDetail
        func rgb(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> (Double, Double, Double) {
            let fx = Double(x) / Double(w)
            let fy = Double(y) / Double(h)
            switch self {
            case .photo:
                let base = 0.5 + 0.5 * sin(fx * 9 + fy * 5) * cos(fy * 7)
                let n = Double((x &* 73 &+ y &* 151) % 17) / 17 * 0.05
                return (base + n, 0.5 + 0.5 * sin(fx * 4 + 1) * base, fy * 0.8 + 0.2 * base)
            case .fineStripes:
                let a = (x + (y / 3)) % 2 == 0 ? 1.0 : 0.0
                return (a, 1 - a, 0.5)
            case .sharpEdges:
                let a = ((x / 11) + (y / 13)) % 2 == 0 ? 0.95 : 0.05
                return (a, a * 0.6, 1 - a)
            case .saturated:
                let band = (x * 6) / w
                let table: [(Double, Double, Double)] = [
                    (1, 0, 0), (0, 1, 0), (0, 0, 1), (0, 1, 1), (1, 0, 1), (1, 1, 0),
                ]
                return table[min(5, band)]
            case .gradient:
                return (fx, fy, 0.5 * (fx + fy))
            case .flatWithDetail:
                let inside = x > w / 3 && x < w / 3 + 9 && y > h / 4 && y < h / 4 + 7
                return inside ? (0.9, 0.1, 0.2) : (0.3, 0.5, 0.7)
            }
        }
    }

    enum Space: CaseIterable {
        case srgb, untagged, displayP3, adobeRGB, rec2020, linearSRGB, gray, cmyk
        var colorSpace: CGColorSpace {
            switch self {
            case .srgb: return CGColorSpace(name: CGColorSpace.sRGB)!
            case .untagged: return CGColorSpaceCreateDeviceRGB()
            case .displayP3: return CGColorSpace(name: CGColorSpace.displayP3)!
            case .adobeRGB: return CGColorSpace(name: CGColorSpace.adobeRGB1998)!
            case .rec2020: return CGColorSpace(name: CGColorSpace.itur_2020)!
            case .linearSRGB: return CGColorSpace(name: CGColorSpace.linearSRGB)!
            case .gray: return CGColorSpaceCreateDeviceGray()
            case .cmyk: return CGColorSpaceCreateDeviceCMYK()
            }
        }
    }

    static func jpeg(
        _ space: Space, _ content: Content, width: Int, height: Int, quality: Double = 0.9,
        progressive: Bool = false, orientation: Int? = nil
    ) throws -> Data {
        func byte(_ v: Double) -> UInt8 { UInt8(max(0, min(255, (v * 255).rounded()))) }
        var pixels: [UInt8]
        let bytesPerPixel: Int
        let info: UInt32
        switch space {
        case .gray:
            bytesPerPixel = 1
            info = CGImageAlphaInfo.none.rawValue
            pixels = []
            for y in 0..<height {
                for x in 0..<width {
                    let c = content.rgb(x, y, width, height)
                    pixels.append(byte(0.3 * c.0 + 0.59 * c.1 + 0.11 * c.2))
                }
            }
        case .cmyk:
            bytesPerPixel = 4
            info = CGImageAlphaInfo.none.rawValue
            pixels = []
            for y in 0..<height {
                for x in 0..<width {
                    let c = content.rgb(x, y, width, height)
                    let k = 1 - max(c.0, c.1, c.2)
                    let d = max(1 - k, 0.0001)
                    pixels += [
                        byte((1 - c.0 - k) / d), byte((1 - c.1 - k) / d), byte((1 - c.2 - k) / d),
                        byte(k),
                    ]
                }
            }
        default:
            bytesPerPixel = 4
            info = CGImageAlphaInfo.noneSkipLast.rawValue
            pixels = []
            for y in 0..<height {
                for x in 0..<width {
                    let c = content.rgb(x, y, width, height)
                    pixels += [byte(c.0), byte(c.1), byte(c.2), 255]
                }
            }
        }
        let image = try pixels.withUnsafeMutableBytes { buffer -> CGImage in
            let context = try XCTUnwrap(
                CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * bytesPerPixel, space: space.colorSpace, bitmapInfo: info))
            return try XCTUnwrap(context.makeImage())
        }
        let output = NSMutableData()
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil))
        var options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        if progressive {
            options[kCGImagePropertyJFIFDictionary] = [kCGImagePropertyJFIFIsProgressive: true]
        }
        if let orientation { options[kCGImagePropertyOrientation] = orientation }
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return output as Data
    }

    static func png(width: Int, height: Int, alpha: Bool, content: Content = .photo) throws -> Data
    {
        var pixels: [UInt8] = []
        for y in 0..<height {
            for x in 0..<width {
                let c = content.rgb(x, y, width, height)
                let a: UInt8 = alpha ? UInt8(40 + (x * 200) / width) : 255
                pixels += [
                    UInt8(max(0, min(255, c.0 * 255 * Double(a) / 255))),
                    UInt8(max(0, min(255, c.1 * 255 * Double(a) / 255))),
                    UInt8(max(0, min(255, c.2 * 255 * Double(a) / 255))), a,
                ]
            }
        }
        let context = try XCTUnwrap(
            pixels.withUnsafeMutableBytes {
                CGContext(
                    data: $0.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: (alpha
                        ? CGImageAlphaInfo.premultipliedLast : CGImageAlphaInfo.noneSkipLast)
                        .rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
            })
        let image = try XCTUnwrap(context.makeImage())
        let output = NSMutableData()
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return output as Data
    }

    // MARK: Helpers

    private func device() throws -> MTLDevice { try WSSStaticTests().device() }

    private func asset(_ data: Data, _ width: Int, _ height: Int) -> WSSImageAsset {
        WSSImageAsset(width: width, height: height, payload: .encoded(data), mipmapped: true)
    }

    private func resources(
        _ assets: [String: WSSImageAsset], layers: [WSSImageLayer], width: Int, height: Int
    ) throws -> WSSStaticResources {
        try WSSStaticResources(
            scene: WSSScene(
                width: width, height: height, background: SIMD3(repeating: 0.1),
                layers: layers.map(WSSSceneLayer.image)),
            assets: WSSStaticTests.Assets(
                values: Dictionary(uniqueKeysWithValues: assets.map { (.init(value: $0), $1) })),
            device: try device())
    }

    private func layer(_ name: String, _ w: Int, _ h: Int, opacity: Float = 1) -> WSSImageLayer {
        WSSImageLayer(
            asset: .init(value: name),
            transform: .init(center: [Float(w) / 2, Float(h) / 2], size: [Float(w), Float(h)]),
            opacity: opacity)
    }

    private func single(_ name: String, _ a: WSSImageAsset) throws -> WSSStaticResources {
        try resources(
            [name: a], layers: [layer(name, a.width, a.height)], width: a.width, height: a.height)
    }

    /// Level-0 RGBA of one image texture.
    private func level0(_ r: WSSStaticResources, _ name: String) throws -> (
        bytes: [UInt8], texture: MTLTexture
    ) {
        let t = try XCTUnwrap(r.images[.init(value: name)]).texture
        let w = t.width
        let h = t.height
        let buffer = try XCTUnwrap(
            r.device.makeBuffer(length: w * h * 4, options: .storageModeShared))
        let command = try XCTUnwrap(r.queue.makeCommandBuffer())
        let blit = try XCTUnwrap(command.makeBlitCommandEncoder())
        blit.copy(
            from: t, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(),
            sourceSize: MTLSize(width: w, height: h, depth: 1), to: buffer, destinationOffset: 0,
            destinationBytesPerRow: w * 4, destinationBytesPerImage: w * h * 4)
        blit.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        var bytes = Array(
            UnsafeBufferPointer(
                start: buffer.contents().assumingMemoryBound(to: UInt8.self), count: w * h * 4))
        if t.pixelFormat == .bgra8Unorm {
            for i in stride(from: 0, to: bytes.count, by: 4) { bytes.swapAt(i, i + 2) }
        }
        return (bytes, t)
    }

    private func render(_ r: WSSStaticResources, _ w: Int, _ h: Int, time: Double = 1) throws
        -> Data
    {
        try WSSStormLightingRenderTests().render(r, time: time, width: w, height: h).0
    }

    /// The editor's PNG normalization of the same JPEG, as texture bytes.
    private func normalizedPNGBytes(_ jpeg: Data) async throws -> (
        [UInt8], Int, Int
    ) {
        let generation = try await WSSImageImporter().normalize(jpeg, extension: "jpg")
        let r = try single("png", asset(try generation.read(), generation.width, generation.height))
        return (try level0(r, "png").bytes, generation.width, generation.height)
    }

    // MARK: Pixel comparison

    func testJPEGIsBitIdenticalToEditorPNGNormalizationForAllProfilesAndContents() async throws {
        for space in Space.allCases {
            for content in Content.allCases {
                let w = 160
                let h = 96
                let jpeg = try Self.jpeg(space, content, width: w, height: h)
                let (expected, ew, eh) = try await normalizedPNGBytes(jpeg)
                XCTAssertEqual([ew, eh], [w, h])
                let r = try single("jpg", asset(jpeg, w, h))
                let actual = try level0(r, "jpg")
                XCTAssertEqual(actual.bytes.count, expected.count)
                XCTAssertTrue(
                    actual.bytes == expected, "\(space) \(content): level 0 differs from PNG import"
                )
                XCTAssertEqual(actual.texture.storageMode, .private, "\(space) \(content)")
                XCTAssertGreaterThan(actual.texture.mipmapLevelCount, 1)
                XCTAssertEqual(actual.texture.width, w)
                XCTAssertEqual(actual.texture.height, h)
            }
        }
    }

    func testProgressiveAndOddSizesAreBitIdentical() async throws {
        for (w, h) in [(257, 131), (33, 7), (1, 1), (64, 1)] {
            for progressive in [false, true] {
                let jpeg = try Self.jpeg(
                    .srgb, .photo, width: w, height: h, quality: 0.8, progressive: progressive)
                let (expected, _, _) = try await normalizedPNGBytes(jpeg)
                let r = try single("jpg", asset(jpeg, w, h))
                XCTAssertTrue(
                    try level0(r, "jpg").bytes == expected, "\(w)x\(h) progressive \(progressive)")
            }
        }
    }

    func testGrayscaleAndCMYKProduceOpaqueRGBA() throws {
        for space in [Space.gray, .cmyk] {
            let jpeg = try Self.jpeg(space, .photo, width: 64, height: 48)
            let r = try single("jpg", asset(jpeg, 64, 48))
            let bytes = try level0(r, "jpg").bytes
            XCTAssertEqual(bytes.count, 64 * 48 * 4)
            for i in stride(from: 3, to: bytes.count, by: 4) { XCTAssertEqual(bytes[i], 255) }
            if space == .gray {
                for i in stride(from: 0, to: bytes.count, by: 4) {
                    XCTAssertEqual(bytes[i], bytes[i + 1])
                    XCTAssertEqual(bytes[i], bytes[i + 2])
                }
            }
        }
    }

    // MARK: Composition

    func testJPEGLayerOpacityMatchesPNGLayerOpacity() async throws {
        let w = 96
        let h = 64
        let jpeg = try Self.jpeg(.srgb, .gradient, width: w, height: h)
        let generation = try await WSSImageImporter().normalize(jpeg, extension: "jpg")
        for opacity: Float in [1, 0.5, 0.25] {
            let a = try resources(
                ["a": asset(try generation.read(), w, h)],
                layers: [layer("a", w, h, opacity: opacity)], width: w, height: h)
            let b = try resources(
                ["a": asset(jpeg, w, h)], layers: [layer("a", w, h, opacity: opacity)], width: w,
                height: h)
            XCTAssertEqual(try render(a, w, h), try render(b, w, h), "opacity \(opacity)")
        }
        // Half opacity really blends with the background (not stored as alpha in the file).
        let full = try render(
            try resources(
                ["a": asset(jpeg, w, h)], layers: [layer("a", w, h)], width: w, height: h),
            w, h)
        let half = try render(
            try resources(
                ["a": asset(jpeg, w, h)], layers: [layer("a", w, h, opacity: 0.5)], width: w,
                height: h), w, h)
        XCTAssertNotEqual(full, half)
    }

    func testMixedPNGAndSeveralJPEGLayersMatchAllPNGScene() async throws {
        let w = 96
        let h = 64
        let j1 = try Self.jpeg(.srgb, .photo, width: w, height: h)
        let j2 = try Self.jpeg(.displayP3, .saturated, width: w, height: h)
        let png = try Self.png(width: w, height: h, alpha: true, content: .sharpEdges)
        let g1 = try await WSSImageImporter().normalize(j1, extension: "jpg")
        let g2 = try await WSSImageImporter().normalize(j2, extension: "jpg")
        let layers = [
            layer("one", w, h), layer("png", w, h, opacity: 0.6), layer("two", w, h, opacity: 0.4),
        ]
        let mixed = try resources(
            ["one": asset(j1, w, h), "png": asset(png, w, h), "two": asset(j2, w, h)],
            layers: layers, width: w, height: h)
        let reference = try resources(
            [
                "one": asset(try g1.read(), w, h), "png": asset(png, w, h),
                "two": asset(try g2.read(), w, h),
            ], layers: layers, width: w, height: h)
        XCTAssertEqual(try render(mixed, w, h), try render(reference, w, h))
    }

    func testImageEffectChainOnJPEGMatchesPNG() async throws {
        let w = 96
        let h = 64
        let jpeg = try Self.jpeg(.srgb, .photo, width: w, height: h)
        let generation = try await WSSImageImporter().normalize(jpeg, extension: "jpg")
        func scene(_ data: Data) throws -> WSSStaticResources {
            var base = layer("a", w, h)
            base.effects = [.ripple(WSSRippleEffect()), .ripple(WSSRippleEffect())]
            return try resources(["a": asset(data, w, h)], layers: [base], width: w, height: h)
        }
        let a = try scene(try generation.read())
        let b = try scene(jpeg)
        for time in [0.0, 0.7, 2.3] {
            XCTAssertEqual(try render(a, w, h, time: time), try render(b, w, h, time: time))
        }
    }

    func testSlimeRefractionOnJPEGMatchesPNG() async throws {
        let w = 160
        let h = 120
        let jpeg = try Self.jpeg(.srgb, .sharpEdges, width: w, height: h)
        let generation = try await WSSImageImporter().normalize(jpeg, extension: "jpg")
        func scene(_ data: Data) throws -> WSSStaticResources {
            var puddle = WSSSlimePuddleLayer(transform: .init(center: [80, 60], size: [90, 50]))
            puddle.configuration.irregularity = 0
            puddle.configuration.opacity = 0.5
            puddle.configuration.refraction = true
            return try WSSStaticResources(
                scene: WSSScene(
                    width: w, height: h, background: SIMD3(repeating: 0.1),
                    layers: [.image(layer("a", w, h)), .slimePuddle(puddle)]),
                assets: WSSStaticTests.Assets(values: [.init(value: "a"): asset(data, w, h)]),
                device: try device())
        }
        let a = try scene(try generation.read())
        let b = try scene(jpeg)
        XCTAssertEqual(try render(a, w, h), try render(b, w, h))
    }

    // MARK: PNG unchanged

    func testPNGUploadPathsAreUnchanged() throws {
        let w = 40
        let h = 30
        // Opaque PNG: loader path, source values unchanged for sRGB content.
        let opaque = try Self.png(width: w, height: h, alpha: false, content: .gradient)
        let o = try level0(try single("p", asset(opaque, w, h)), "p")
        XCTAssertEqual(o.texture.storageMode, .private)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(opaque as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        var expected = [UInt8](repeating: 0, count: w * h * 4)
        let context = try XCTUnwrap(
            CGContext(
                data: &expected, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
                    | CGBitmapInfo.byteOrder32Big.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        XCTAssertEqual(o.bytes, expected)
        // PNG with alpha: shared storage, premultiplied bytes, mipmaps.
        let alpha = try Self.png(width: w, height: h, alpha: true)
        let a = try level0(try single("p", asset(alpha, w, h)), "p")
        XCTAssertEqual(a.texture.storageMode, .shared)
        XCTAssertGreaterThan(a.texture.mipmapLevelCount, 1)
        XCTAssertTrue(a.bytes.contains { $0 != 255 })
    }

    // MARK: Orientation, errors, limits

    func testExifOrientationIsStillIgnoredAtLoad() throws {
        // 0.9.1 behaviour is kept: raw dimensions, pixels not rotated.
        let w = 80
        let h = 40
        let plain = try Self.jpeg(.srgb, .sharpEdges, width: w, height: h)
        let rotated = try Self.jpeg(.srgb, .sharpEdges, width: w, height: h, orientation: 6)
        let a = try level0(try single("a", asset(plain, w, h)), "a")
        let b = try level0(try single("b", asset(rotated, w, h)), "b")
        XCTAssertEqual([b.texture.width, b.texture.height], [w, h])
        XCTAssertTrue(a.bytes == b.bytes)
    }

    func testBrokenResourcesAreRejected() throws {
        let w = 64
        let h = 48
        let jpeg = try Self.jpeg(.srgb, .photo, width: w, height: h)
        // Declared size differs from the raw size.
        XCTAssertThrowsError(try single("j", asset(jpeg, w + 1, h)))
        XCTAssertThrowsError(try single("j", asset(jpeg, w, h - 1)))
        // Not decodable.
        XCTAssertThrowsError(try single("j", asset(Data(jpeg.prefix(2)) + Data(count: 50), w, h)))
        XCTAssertThrowsError(try single("j", asset(Data(), w, h)))
        // Truncated inside the entropy data: must not crash; it either fails or decodes.
        let truncated = jpeg.prefix(jpeg.count / 2)
        _ = try? single("j", asset(Data(truncated), w, h))
    }

    func testDecodedBudgetStillAppliesToJPEG() throws {
        // 8192 x 4096 declared decoded bytes = 128 MiB for the first image alone; a second image
        // exceeds the aggregate limit before any pixel is decoded.
        let small = try Self.jpeg(.srgb, .photo, width: 16, height: 16)
        let scene = WSSScene(
            width: 16, height: 16,
            layers: [
                .image(layer("s", 16, 16)),
                .image(layer("big", 16, 16)),
            ])
        let assets = WSSStaticTests.Assets(values: [
            .init(value: "s"): asset(small, 16, 16),
            .init(value: "big"): WSSImageAsset(width: 8192, height: 4096, payload: .rgba8(Data())),
        ])
        XCTAssertThrowsError(
            try WSSStaticResources(scene: scene, assets: assets, device: try device())
        ) {
            XCTAssertEqual(($0 as? WSSSceneError), .decodedImageBudget)
        }
    }

    // MARK: Lifetime

    func testRepeatedLoadAndReleaseDoesNotGrowMetalMemory() throws {
        let device = try device()
        let w = 512
        let h = 288
        let jpeg = try Self.jpeg(.displayP3, .photo, width: w, height: h)
        var sizes: [Int] = []
        for _ in 0..<6 {
            autoreleasepool {
                let r = try? single("j", asset(jpeg, w, h))
                XCTAssertNotNil(r)
            }
            sizes.append(device.currentAllocatedSize)
        }
        // After the first cycle the allocation must not keep growing.
        XCTAssertLessThanOrEqual(sizes.last!, sizes[1] + 4 * 1024 * 1024, "\(sizes)")
    }
}
