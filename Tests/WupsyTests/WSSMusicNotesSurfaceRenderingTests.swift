import AppKit
import MetalKit
import XCTest

@testable import Wupsy

final class WSSMusicNotesSurfaceRenderingTests: XCTestCase {
    private typealias Layer = WSSMusicNotesLayer
    private let path = "assets/a.png"
    private let pixels = stride(from: 0, to: 128 * 128 * 4, by: 4)

    private func note(_ size: Int = 1) -> Layer {
        var l = Layer(region: .init(x: 0, y: 0, width: 128, height: 128))
        l.placement = .freeSingle
        l.freeSymbol = .init()
        l.freeSymbol?.size = 112
        l.freeSymbol?.symbol = .double
        l.freeSymbol?.opacity = 0.8
        l.surface = .init(
            image: .init(
                asset: path, encoding: "image", width: size, height: size,
                uvScale: [1, 1], filter: "linear", edge: "clamp", mipmapped: true),
            mode: .imageColor)
        return l
    }

    private func resources(
        _ layers: [Layer], _ rgba: [UInt8] = [255, 0, 0, 255],
        foreground: WSSImageLayer? = nil
    ) throws -> WSSStaticResources {
        var assets = WSSNativeAssets(root: FileManager.default.temporaryDirectory)
        var nodes = layers.map { WSSSceneLayer.musicNotes($0) }
        var files: [String: Data] = [:]
        for l in layers {
            guard let d = l.surface?.image else { continue }
            assets.imageDefinitions[.init(value: d.asset)] = d
            files[d.asset] = try WSSNativeSceneTests().png(rgba, width: d.width, height: d.height)
        }
        if let foreground {
            nodes.append(.image(foreground))
            if files[foreground.asset.value] == nil {
                files[foreground.asset.value] = try WSSNativeSceneTests().png(
                    [0, 0, 255, 128], width: 1, height: 1)
            }
        }
        assets.fileBytes = files
        return try WSSStaticResources(
            scene: WSSScene(width: 128, height: 128, layers: nodes),
            assets: assets, device: WSSStaticTests().device())
    }

    func staticScene(
        configuring configure: (inout WSSMusicNotesLayer) -> Void = { _ in }
    ) throws -> WSSStaticResources {
        var layer = note()
        configure(&layer)
        return try resources([layer])
    }

    // Transparent BGRA8 target so coverage can be checked independently of color.
    private func frame(_ r: WSSStaticResources, _ time: Double = 0) throws -> [UInt8] {
        let target = try WSSRippleChainTests().target(r.device, width: 128, height: 128)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0].storeAction = .store
        let command = try XCTUnwrap(r.queue.makeCommandBuffer())
        try r.encode(
            command: command, descriptor: pass, size: CGSize(width: 128, height: 128), time: time)
        command.commit()
        command.waitUntilCompleted()
        XCTAssertEqual(command.status, .completed)
        var data = [UInt8](repeating: 0, count: 128 * 128 * 4)
        target.getBytes(
            &data, bytesPerRow: 512, from: MTLRegionMake2D(0, 0, 128, 128), mipmapLevel: 0)
        return data
    }

    func testSixModesOnTranslucentGray() throws {
        var l = note()
        l.freeSymbol?.color = .init(red: 1, green: 0, blue: 0.5)
        l.surface?.intensity = 0.75
        let weight = 0.75 * 128 / 255
        let gray = 64.0 / 255
        for mode in WSSMusicNotesSurface.Mode.allCases {
            l.surface?.mode = mode
            let data = try frame(resources([l], [64, 64, 64, 128]))
            var color = SIMD3<Double>(0.5, 0, 1)
            var alpha = 204.0
            switch mode {
            case .darken: color *= 1 - weight * (1 - gray)
            case .modulate, .lightAndShadow: color *= 1 - weight * 0.5
            case .imageColor: color = color * (1 - weight) + gray * weight
            case .alphaMask: alpha *= 0.25 + weight
            case .luminanceMask: alpha *= 0.25 + weight * gray
            }
            let i = try XCTUnwrap(pixels.max { data[$0 + 3] < data[$1 + 3] })
            XCTAssertEqual(Double(data[i + 3]), alpha, accuracy: 2, mode.rawValue)
            for c in 0..<3 {
                XCTAssertEqual(Double(data[i + c]), color[c] * alpha, accuracy: 2, mode.rawValue)
                XCTAssertTrue(pixels.allSatisfy { data[$0 + c] <= data[$0 + 3] })
            }
        }
    }

    /// Colour modes only change the material of raised notes, mask modes only their coverage.
    func testSixModesOnRaisedNotes() throws {
        var l = note()
        l.relief = .init()
        l.surface?.intensity = 1
        var plain = l
        plain.surface = nil
        let reference = try frame(resources([plain]))
        let inside = pixels.filter { reference[$0 + 3] > 200 }
        XCTAssertGreaterThan(inside.count, 100)
        for mode in WSSMusicNotesSurface.Mode.allCases {
            l.surface?.mode = mode
            let data = try frame(resources([l], [64, 64, 64, 128]))
            XCTAssertNotEqual(data, reference, mode.rawValue)
            XCTAssertTrue(
                pixels.allSatisfy { i in (0..<3).allSatisfy { data[i + $0] <= data[i + 3] } })
            let coverage = pixels.allSatisfy { abs(Int(data[$0 + 3]) - Int(reference[$0 + 3])) < 2 }
            XCTAssertEqual(coverage, ![.alphaMask, .luminanceMask].contains(mode), mode.rawValue)
            if mode != .luminanceMask {
                // The image does not hide the light.
                XCTAssertGreaterThan(Set(inside.map { data[$0] }).count, 20, mode.rawValue)
            }
        }
        // A fully transparent image leaves the material as it is.
        l.surface?.mode = .imageColor
        let clear = try frame(resources([l], [255, 0, 0, 0]))
        XCTAssertTrue(zip(clear, reference).allSatisfy { abs(Int($0) - Int($1)) <= 1 })
    }

    func testNeutralTransparentAndHighlight() throws {
        for red in [0, 1] {
            var l = note()
            l.freeSymbol?.color = .init(red: Float(red), green: Float(red), blue: Float(red))
            var plain = l
            plain.surface = nil
            let reference = try frame(resources([plain]))
            for mode in [WSSMusicNotesSurface.Mode.modulate, .lightAndShadow] {
                l.surface?.mode = mode
                XCTAssertTrue(
                    zip(reference, try frame(resources([l], [128, 128, 128, 255]))).allSatisfy {
                        abs(Int($0) - Int($1)) <= 1
                    })
                let white = try frame(resources([l], [255, 255, 255, 255]))
                XCTAssertEqual(
                    pixels.map { white[$0] }.max(), red == 1 || mode == .lightAndShadow ? 204 : 0)
            }
            for mode in [WSSMusicNotesSurface.Mode.darken, .modulate, .lightAndShadow, .imageColor]
            {
                l.surface?.mode = mode
                XCTAssertTrue(reference == (try frame(resources([l], [255, 0, 0, 0]))))
            }
        }
    }

    private var ramp: [UInt8] {
        (0..<4096).flatMap { i -> [UInt8] in [UInt8((i % 64) * 4 + 2), 0, 0, 255] }
    }

    func testSymbolCoordinatesAndVerticalSpin() throws {
        var l = note(64)
        l.freeSymbol?.rotationMode = .continuous
        l.freeSymbol?.spinPeriod = 8
        l.freeSymbol?.spinAxis = .vertical
        for symbol in WSSMusicNoteSymbol.allCases {
            l.freeSymbol?.symbol = symbol
            for mapping in WSSMusicNotesSurface.Mapping.allCases {
                l.surface?.mapping = mapping
                let r = try resources([l], ramp)
                let front = try frame(r)
                let back = try frame(r, 4)
                XCTAssertEqual(try frame(r, 2).max(), 0)
                let width = symbol == .trebleClef && mapping == .stretch ? 56.0 : 112.0
                let covered = pixels.filter { front[$0 + 3] > 100 }
                XCTAssertFalse(covered.isEmpty)
                let errors = covered.map { i -> Double in
                    let x = i / 4 % 128
                    let expected = Double(front[i + 3]) * (0.5 + (Double(x) - 63.5) / width)
                    let mirror = i + 4 * (127 - 2 * x)
                    return max(
                        abs(Double(front[i + 2]) - expected),
                        abs(Double(back[mirror + 2]) - expected))
                }
                XCTAssertLessThan(errors.max() ?? 999, 3)
            }
        }
    }

    func testMinificationAndMipChain() throws {
        var l = note(256)
        l.freeSymbol?.size = 16
        let checks = (0..<65536).flatMap { i -> [UInt8] in
            (i + i / 256) % 2 == 0 ? [255, 255, 255, 255] : [0, 0, 0, 255]
        }
        let r = try resources([l], checks)
        XCTAssertEqual(r.images.values.first?.texture.mipmapLevelCount, 9)
        let data = try frame(r)
        XCTAssertGreaterThan(data.max() ?? 0, 100)
        XCTAssertTrue(pixels.allSatisfy { abs(Int(data[$0]) * 2 - Int(data[$0 + 3])) <= 3 })
    }
    private func region() -> Layer {
        var l = note()
        l.placement = nil
        l.notes.count = 1
        l.notes.symbols = [.double]
        l.notes.size = 48
        l.notes.opacity = 1
        l.notes.speed = 16
        l.notes.direction = 0
        return l
    }

    func testRegionalTranslationAndSeam() throws {
        var l = region()
        l.surface = note(64).surface
        let seed = try XCTUnwrap(
            (UInt32(1)...100).first {
                let p = Layer.instances(seed: $0)[0]
                return (0.3...0.55).contains(p.x) && (0.3...0.7).contains(p.y)
            })
        l.notes.seed = seed
        let r = try resources([l], ramp)
        let a = try frame(r)
        let b = try frame(r, 1)
        let inside = pixels.filter { a[$0 + 3] > 100 }
        XCTAssertFalse(inside.isEmpty)
        XCTAssertTrue(inside.allSatisfy { abs(Int(a[$0 + 2]) - Int(b[$0 + 66])) <= 2 })
        let seam = (1 - Double(Layer.instances(seed: seed)[0].x)) * 8
        let wrapped = try frame(r, seam)
        l.surface = nil
        let plain = try frame(resources([l]), seam)
        XCTAssertTrue(pixels.allSatisfy { plain[$0 + 3] == wrapped[$0 + 3] })
        for side in [true, false] {
            let half = pixels.filter { wrapped[$0 + 3] > 100 && ($0 / 4 % 128 < 64) == side }
            XCTAssertFalse(half.isEmpty)
            XCTAssertTrue(
                half.allSatisfy { (Int(wrapped[$0 + 2]) * 2 >= Int(wrapped[$0 + 3])) == side })
        }
    }

    private func compareRed(_ l: Layer, foreground: WSSImageLayer? = nil) throws {
        var plain = l
        plain.surface = nil
        plain.notes.color = .init(red: 1, green: 0, blue: 0)
        plain.anchoredSymbol?.color = plain.notes.color
        let reference = try resources([plain], foreground: foreground)
        let textured = try resources([l], foreground: foreground)
        for t in [0.0, 0.37, 1.3] {
            let output = try frame(textured, t)
            XCTAssertTrue(pixels.contains { output[$0 + 2] > 30 })
            XCTAssertTrue(output == (try frame(reference, t)))
        }
    }

    func testCurvesPerspectiveAndAnchoredMotion() throws {
        var l = region()
        l.notes.count = 5
        l.notes.hover = true
        l.notes.rotation = true
        l.alignToPath = true
        for template in [WSSMusicNotesPath.EditorTemplate.openArc, .ellipsePath] {
            for direction in [WSSMusicNotesPath.Direction.forward, .reverse] {
                l.path = template.makePath(direction: direction)
                l.perspective = .init()
                l.perspective?.enabled = template == .openArc
                try compareRed(l)
                var anchored = l
                anchored.placement = .anchoredSingle
                anchored.anchoredSymbol = .init()
                anchored.anchorPosition = 37
                try compareRed(anchored)
            }
        }
    }

    private func image(_ asset: String, id: UUID) -> WSSImageLayer {
        .init(
            asset: .init(value: asset),
            transform: .init(center: SIMD2(64, 64), size: SIMD2(128, 128)), depthID: id)
    }

    func testDepthUsesNoteSourceOnBothSides() throws {
        var l = region()
        l.notes.count = 4
        l.notes.size = 23
        l.notes.speed = 0
        l.path = .editorDefault
        let id = UUID()
        let front = image("assets/front.png", id: id)
        l.depth = .init(target: id)
        l.depth?.changes = [.init(position: 50, side: .behind)]
        try compareRed(l, foreground: front)
        let data = try frame(resources([l], foreground: front))
        for left in [true, false] {
            let half = pixels.filter { ($0 / 4 % 128 < 64) == left }
            let peak = half.map { data[$0 + 2] }.max() ?? 0
            XCTAssertEqual(Double(peak), left ? 255 : 127, accuracy: 3)
        }
    }

    func testStaffAndInvisibleSymbols() throws {
        var l = region()
        l.path = .editorDefault
        l.staff = .init()
        l.staff?.enabled = true
        l.surface?.mode = .alphaMask
        let masked = try frame(resources([l], [255, 0, 0, 0]))
        XCTAssertTrue(masked.contains { $0 > 0 })
        l.notes.count = 0
        let staff = try resources([l])
        XCTAssertTrue(staff.images.isEmpty)
        XCTAssertTrue(masked == (try frame(staff)))
        l.notes.count = 1
        l.notes.opacity = 0
        XCTAssertTrue(try resources([l]).images.isEmpty)
        l.placement = .freeSingle
        XCTAssertEqual(try resources([l]).images.count, 1)
        l.freeSymbol?.opacity = 0
        XCTAssertTrue(try resources([l]).images.isEmpty)
        l = note()
        l.visible = false
        XCTAssertTrue(try resources([l]).images.isEmpty)
    }

    func testOffPathSharingAndOwnership() throws {
        var plain = note(64)
        plain.surface = nil
        var disabled = note(64)
        disabled.surface?.enabled = false
        var zero = note(64)
        zero.surface?.intensity = 0
        let on = note(64)
        var other = on
        other.surface?.image = .init(
            asset: "assets/b.png", encoding: "image", width: 64, height: 64,
            uvScale: [1, 1], filter: "linear", edge: "clamp", mipmapped: true)
        let reference = try frame(resources([plain]))
        let cases = [
            ("plain", [plain], 0), ("disabled", [disabled], 0), ("zero", [zero], 0),
            ("on", [on], 1), ("shared", [on, on], 1), ("different", [on, other], 2),
            ("replaced", [other], 1), ("removed", [plain], 0),
        ]
        for (name, layers, count) in cases {
            weak var released: MTLTexture?
            try autoreleasepool {
                let r = try resources(layers, ramp)
                released = r.images.values.first?.texture
                XCTAssertEqual(r.images.count, count)
                let sizes = r.images.values.map { $0.texture.allocatedSize }
                print("Note GPU \(r.device.name) \(name) images=\(sizes) total=\(r.textureBytes)")
                XCTAssertEqual(
                    r.textureBytes, (r.musicNotes?.textureBytes ?? 0) + sizes.reduce(0, +))
                if count == 0 { XCTAssertTrue(reference == (try frame(r))) }
            }
            XCTAssertNil(released)
        }
        let shared = try resources([on], ramp, foreground: image(path, id: UUID()))
        XCTAssertEqual(shared.images.count, 1)
        XCTAssertEqual(shared.images.values.first?.texture.mipmapLevelCount, 7)
        let red = try staticScene()
        let blue = try resources([note()], [0, 0, 255, 255])
        XCTAssertFalse(try frame(red) == frame(blue))
    }
    func testTransparentColoredTexelsDoNotBleed() throws {
        var l = note(2)
        l.freeSymbol?.color = .init(red: 0, green: 0, blue: 1)
        let row: [UInt8] = [255, 0, 0, 0, 0, 0, 255, 255]
        let data = try frame(resources([l], row + row))
        XCTAssertTrue(pixels.allSatisfy { data[$0 + 2] == 0 && data[$0] == data[$0 + 3] })
    }

    @MainActor func testJPEGImageColorAndAlphaMask() throws {
        let jpg = "assets/test.jpg"
        let definition = WSSNativeImageDefinition(
            asset: jpg, encoding: "image", width: 12, height: 8,
            uvScale: [1, 1], filter: "linear", edge: "clamp", mipmapped: true)
        var assets = WSSNativeAssets(root: FileManager.default.temporaryDirectory)
        assets.imageDefinitions[.init(value: jpg)] = definition
        assets.fileBytes = [jpg: try WSSImageImportTests().image(.jpeg)]
        var l = note()
        for mode in [WSSMusicNotesSurface.Mode.imageColor, .alphaMask] {
            l.surface = .init(image: definition, mode: mode)
            let r = try WSSStaticResources(
                scene: WSSScene(width: 128, height: 128, layers: [.musicNotes(l)]),
                assets: assets, device: WSSStaticTests().device())
            let data = try frame(r)
            XCTAssertEqual(r.images.values.first?.texture.mipmapLevelCount, 4)
            let i = try XCTUnwrap(pixels.max { data[$0 + 3] < data[$1 + 3] })
            XCTAssertEqual(data[i + 3], 204)
            if mode == .imageColor {
                XCTAssertEqual(Double(data[i + 2]), 163, accuracy: 5)
                XCTAssertEqual(Double(data[i + 1]), 41, accuracy: 5)
                XCTAssertEqual(Double(data[i]), 20, accuracy: 5)
            } else {
                XCTAssertEqual(data[i + 2], 204)
            }
        }
    }
}
