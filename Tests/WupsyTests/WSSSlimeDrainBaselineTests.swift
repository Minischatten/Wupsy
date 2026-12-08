import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
import simd

@testable import Wupsy

/// Order S2: the surface flow wallpapers with the end behaviors `shrink` and
/// `drip` render and lay out exactly as before the drain prototype. The
/// reference hashes were recorded on the starting commit (`9edabb9`) before any
/// source change.
///
/// Record: `WUPSY_S2_CAPTURE=<json file> [WUPSY_S2_IMAGES=<folder>] swift test --filter
/// WSSSlimeDrainBaselineTests`. Compare: the same test without the variable. A
/// reference from another graphics device is skipped, because pixels are only
/// reproducible per device.
final class WSSSlimeDrainBaselineTests: XCTestCase {
    private static let fixtures = [
        "WSS-Slime-Surface-Flow-v1", "WSS-Slime-Surface-Flow-Multi-v1",
        "WSS-Slime-Surface-Flow-Drip-v1", "WSS-Slime-Surface-Flow-Perspective-v1",
        "WSS-Slime-Surface-Flow-Depth-v1", "WSS-Slime-Refraction-Depth-v1",
        "WSS-Slime-Refraction-Puddles-v1",
    ]
    private static let times: [Double] = [0.7, 3.1, 6.4, 11.9, 17.3]
    private static let width = 640
    private static let height = 360

    struct Reference: Codable, Equatable {
        var device: String
        var pixels: [String: String]
        var geometry: [String: String]
    }

    private static var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    private static var referenceFile: URL {
        root.appendingPathComponent("Tests/WupsyTests/Fixtures/S2-Ausgangsstand.json")
    }

    private static func hex<D: DataProtocol>(_ data: D) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Every number of every visible segment of every flowing layer.
    static func geometryHash(_ scene: WSSScene, time: Double) throws -> String {
        var bytes = Data()
        func add(_ value: Float) {
            withUnsafeBytes(of: value.bitPattern) { bytes.append(contentsOf: $0) }
        }
        func add(_ vector: SIMD4<Float>) { [vector.x, vector.y, vector.z, vector.w].forEach(add) }
        for layer in scene.layers {
            guard case .slime(let slime) = layer, slime.flows else { continue }
            for frame in try slime.flowFrames(at: time, canvasHeight: Float(scene.height)) {
                bytes.append(UInt8(frame.capsules.count & 0xff))
                for capsule in frame.capsules {
                    add(capsule.a)
                    add(capsule.b)
                    add(capsule.fade)
                }
                [frame.visibility, frame.head, frame.tail, frame.gathered, frame.travel]
                    .forEach(add)
                bytes.append(frame.dropped ? 1 : 0)
                bytes.append(UInt8((frame.freeDrop ?? 255) & 0xff))
            }
            bytes.append(0xff)
        }
        return hex(bytes)
    }

    static func png(_ bgra: Data, width: Int, height: Int, to url: URL) {
        var rgba = bgra
        rgba.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
            for index in stride(from: 0, to: buffer.count, by: 4) {
                buffer.swapAt(index, index + 2)
            }
        }
        guard let provider = CGDataProvider(data: rgba as CFData),
            let image = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false,
                intent: .defaultIntent),
            let destination = CGImageDestinationCreateWithURL(
                url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { return }
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
    }

    private func record() throws -> Reference {
        let device = try WSSStaticTests().device()
        var reference = Reference(device: device.name, pixels: [:], geometry: [:])
        let images = ProcessInfo.processInfo.environment["WUPSY_S2_IMAGES"].map {
            URL(fileURLWithPath: $0)
        }
        if let images {
            try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        }
        for name in Self.fixtures {
            let folder = Self.root.appendingPathComponent("Test-Wallpaper/" + name)
            let model = try WSSSceneDocumentV1.load(
                entry: folder.appendingPathComponent("scene.wss.json"), root: folder)
            let resources = try WSSStaticResources(
                scene: model.scene(), assets: model.assetSource(root: folder), device: device)
            let context = WSSStormLightingRenderContext(device: device)
            for time in Self.times {
                let key = "\(name)@\(time)"
                let pixels = try WSSStormLightingRenderTests().render(
                    resources, time: time, context: context, width: Self.width,
                    height: Self.height
                ).0
                reference.pixels[key] = Self.hex(pixels)
                reference.geometry[key] = try Self.geometryHash(resources.scene, time: time)
                if let images {
                    Self.png(
                        pixels, width: Self.width, height: Self.height,
                        to: images.appendingPathComponent("\(name)-t\(time).png"))
                }
            }
        }
        return reference
    }

    func testShrinkAndDripWallpapersMatchTheStartingCommit() throws {
        let environment = ProcessInfo.processInfo.environment
        let measured = try record()
        if let target = environment["WUPSY_S2_CAPTURE"] {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(measured).write(to: URL(fileURLWithPath: target))
            return
        }
        guard let data = try? Data(contentsOf: Self.referenceFile) else {
            throw XCTSkip("no S2 reference file")
        }
        let stored = try JSONDecoder().decode(Reference.self, from: data)
        guard stored.device == measured.device else {
            throw XCTSkip("reference recorded on \(stored.device), this is \(measured.device)")
        }
        XCTAssertEqual(measured.geometry.count, Self.fixtures.count * Self.times.count)
        for key in stored.geometry.keys.sorted() {
            XCTAssertEqual(measured.geometry[key], stored.geometry[key], "geometry \(key)")
            XCTAssertEqual(measured.pixels[key], stored.pixels[key], "pixels \(key)")
        }
        XCTAssertEqual(Set(measured.pixels.keys), Set(stored.pixels.keys))
    }
}
