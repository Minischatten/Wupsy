import MetalKit
import XCTest
import simd

@testable import Wupsy

/// Optional light refraction of Slime, phase 6.3.
final class WSSSlimeRefractionTests: XCTestCase {
    private static let width = 160
    private static let height = 120

    // MARK: Scenes

    /// Black and white stripes, so that every shift of the picture shows.
    private func stripes() -> WSSImageAsset {
        var bytes: [UInt8] = []
        for y in 0..<64 {
            for x in 0..<64 {
                let on = ((x / 4) + (y / 8)) % 2 == 0
                bytes += on ? [255, 40, 40, 255] : [30, 60, 255, 255]
            }
        }
        return WSSImageAsset(width: 64, height: 64, payload: .rgba8(Data(bytes)))
    }

    private func image(_ name: String, center: SIMD2<Float>, size: SIMD2<Float>) -> WSSSceneLayer {
        .image(.init(asset: .init(value: name), transform: .init(center: center, size: size)))
    }

    private func puddle(
        _ center: SIMD2<Float> = [80, 60], size: SIMD2<Float> = [90, 50],
        change: (inout WSSSlimePuddleConfiguration) -> Void = { _ in }
    ) -> WSSSceneLayer {
        var layer = WSSSlimePuddleLayer(
            transform: .init(center: [center.x, center.y], size: [size.x, size.y]))
        layer.configuration.irregularity = 0
        layer.configuration.opacity = 0.5
        change(&layer.configuration)
        return .slimePuddle(layer)
    }

    private func flowing(refraction: Bool, strength: Float = 1) -> WSSSceneLayer {
        var layer = WSSSlimeLayer(transform: .init(center: [80, 60], size: [32, 32]))
        layer.configuration.mode = .surfaceFlow
        layer.configuration.flowSpeed = 80
        layer.configuration.segmentLength = 120
        layer.configuration.flowWidth = 30
        layer.configuration.opacity = 0.5
        layer.configuration.refraction = refraction
        layer.configuration.refractionStrength = strength
        layer.flowRegion = .init(x: 10, y: 40, width: 140, height: 40)
        var path = WSSMusicNotesPath.editorDefault
        path.anchors = [
            .init(position: [0, 0.5], incoming: [0, 0.5], outgoing: [0.3, 0.5]),
            .init(position: [1, 0.5], incoming: [0.7, 0.5], outgoing: [1, 0.5]),
        ]
        layer.path = path
        return .slime(layer)
    }

    private func dropping(refraction: Bool) -> WSSSceneLayer {
        var layer = WSSSlimeLayer(transform: .init(center: [80, 100], size: [32, 32]))
        layer.configuration.mode = .directDrop
        layer.configuration.dropSize = 30
        layer.configuration.distance = 80
        layer.configuration.opacity = 0.5
        layer.configuration.refraction = refraction
        return .slime(layer)
    }

    private func resources(_ layers: [WSSSceneLayer]) throws -> WSSStaticResources {
        try WSSStaticResources(
            scene: WSSScene(
                width: Self.width, height: Self.height, background: SIMD3(repeating: 0.1),
                layers: layers),
            assets: WSSStaticTests.Assets(values: [.init(value: "base"): stripes()]),
            device: WSSStaticTests().device())
    }

    private func render(
        _ resources: WSSStaticResources, time: Double = 1, scale: Int = 1,
        context: WSSStormLightingRenderContext? = nil
    ) throws -> Data {
        try WSSStormLightingRenderTests().render(
            resources, time: time, context: context, width: Self.width * scale,
            height: Self.height * scale
        ).0
    }

    private func base(_ layers: [WSSSceneLayer]) -> [WSSSceneLayer] {
        [image("base", center: [80, 60], size: [160, 120])] + layers
    }

    private func differing(_ a: Data, _ b: Data, width: Int = WSSSlimeRefractionTests.width)
        -> [(x: Int, y: Int)]
    {
        var result: [(Int, Int)] = []
        for index in 0..<(a.count / 4)
        where a[index * 4..<index * 4 + 4] != b[index * 4..<index * 4 + 4] {
            result.append((index % width, index / width))
        }
        return result
    }

    // MARK: File and defaults

    func testRefractionReadsTheRotatedSceneAndKeepsItsOwnGeometry() throws {
        let background = image("base", center: [80, 60], size: [160, 120])
        guard case .image(var rotating) = background else { return XCTFail("Missing background") }
        var animation = WSSImageRotation()
        animation.axis = .z
        animation.startAngleDegrees = 31
        rotating.animation = animation
        let time = 3.0
        var frozen = rotating
        let axes = try XCTUnwrap(animation.projectedAxes(of: frozen.transform, at: time))
        frozen.transform.axisX = axes.x
        frozen.transform.axisY = axes.y
        frozen.animation = nil
        for overlay in [
            flowing(refraction: true), dropping(refraction: true),
            puddle {
                $0.refraction = true
                $0.refractionStrength = 1
            },
        ] {
            let animated = try render(resources([.image(rotating), overlay]), time: time)
            XCTAssertEqual(animated, try render(resources([.image(frozen), overlay]), time: time))
            XCTAssertNotEqual(animated, try render(resources([background, overlay]), time: time))
        }
    }

    func testRefractionIsOffByDefaultAndSavedOnlyWhenUsed() throws {
        let defaults = WSSSlimeConfiguration()
        XCTAssertFalse(defaults.refraction)
        XCTAssertEqual(defaults.refractionStrength, 0.5)
        XCTAssertFalse(defaults.refracts)
        let puddleDefaults = WSSSlimePuddleConfiguration()
        XCTAssertFalse(puddleDefaults.refraction)
        XCTAssertEqual(puddleDefaults.refractionStrength, 0.5)

        func json<T: Encodable>(_ value: T) throws -> String {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            return String(decoding: try encoder.encode(value), as: UTF8.self)
        }
        // A file without the settings is the same as before.
        XCTAssertFalse(try json(defaults).contains("refraction"))
        XCTAssertFalse(try json(puddleDefaults).contains("refraction"))

        var on = defaults
        on.refraction = true
        on.refractionStrength = 0.8
        let decoded = try JSONDecoder().decode(
            WSSSlimeConfiguration.self, from: Data(try json(on).utf8))
        XCTAssertEqual(decoded, on)
        XCTAssertTrue(decoded.refracts)
        // The strength is kept while the refraction is off.
        var off = on
        off.refraction = false
        let kept = try JSONDecoder().decode(
            WSSSlimeConfiguration.self, from: Data(try json(off).utf8))
        XCTAssertEqual(kept.refractionStrength, 0.8)
        XCTAssertFalse(kept.refracts)
        var zero = on
        zero.refractionStrength = 0
        XCTAssertFalse(zero.refracts)

        var puddleOn = puddleDefaults
        puddleOn.refraction = true
        puddleOn.refractionStrength = 0.25
        let puddleDecoded = try JSONDecoder().decode(
            WSSSlimePuddleConfiguration.self, from: Data(try json(puddleOn).utf8))
        XCTAssertEqual(puddleDecoded, puddleOn)

        var invalid = on
        invalid.refractionStrength = 1.5
        XCTAssertThrowsError(try json(invalid))
        invalid.refractionStrength = .nan
        XCTAssertThrowsError(try json(invalid))
        var invalidPuddle = puddleOn
        invalidPuddle.refractionStrength = -0.1
        XCTAssertThrowsError(try json(invalidPuddle))
    }

    // MARK: Rendering

    func testOffAndZeroStrengthKeepTheDirectPathWithoutTextures() throws {
        let off = try resources(
            base([puddle(), flowing(refraction: false), dropping(refraction: false)]))
        let zero = try resources(
            base([
                puddle {
                    $0.refraction = true
                    $0.refractionStrength = 0
                },
                flowing(refraction: true, strength: 0), dropping(refraction: false),
            ]))
        XCTAssertFalse(off.scene.hasSlimeRefraction)
        XCTAssertFalse(zero.scene.hasSlimeRefraction)
        let context = WSSStormLightingRenderContext(device: off.device)
        let a = try render(off, context: context)
        let b = try render(zero, context: context)
        XCTAssertEqual(a, b)
        // No scene texture, no copy and no extra pass came into existence.
        XCTAssertEqual(context.textureBytes, 0)
    }

    func testRefractionDistortsOnlyInsideTheContourAndKeepsTheAlpha() throws {
        let plain = try resources(base([puddle()]))
        let bent = try resources(
            base([
                puddle {
                    $0.refraction = true
                    $0.refractionStrength = 1
                }
            ]))
        XCTAssertTrue(bent.scene.hasSlimeRefraction)
        let context = WSSStormLightingRenderContext(device: bent.device)
        let a = try render(plain, context: context)
        let b = try render(bent, context: context)
        let changed = differing(a, b)
        XCTAssertGreaterThan(changed.count, 100, "refraction changes the picture")
        // Everything lies within the puddle's rectangle plus its padding.
        for (x, y) in changed {
            XCTAssertTrue((80 - 45 - 12...80 + 45 + 12).contains(x), "x \(x)")
            XCTAssertTrue((60 - 25 - 12...60 + 25 + 12).contains(y), "y \(y)")
        }
        for index in 0..<(b.count / 4) { XCTAssertEqual(b[index * 4 + 3], 255) }
        // Lease textures are held until the GPU finished and are freed on demand.
        XCTAssertGreaterThan(context.textureBytes, 0)
        context.discardResources()
        XCTAssertEqual(context.textureBytes, 0)
    }

    func testStrengthGrowsTheDistortion() throws {
        let context: WSSStormLightingRenderContext? = nil
        var amounts: [Int] = []
        for strength in [Float(0.25), 0.5, 1] {
            let plain = try resources(base([puddle()]))
            let bent = try resources(
                base([
                    puddle {
                        $0.refraction = true
                        $0.refractionStrength = strength
                    }
                ]))
            let a = try render(plain, context: context)
            let b = try render(bent, context: context)
            var sum = 0
            for index in 0..<a.count where index % 4 != 3 {
                sum += abs(Int(a[index]) - Int(b[index]))
            }
            amounts.append(sum)
        }
        XCTAssertLessThan(amounts[0], amounts[1])
        XCTAssertLessThan(amounts[1], amounts[2])
    }

    func testTheDistortionIsConsistentAcrossRenderResolutions() throws {
        let plain = try resources(base([puddle()]))
        let bent = try resources(
            base([
                puddle {
                    $0.refraction = true
                    $0.refractionStrength = 1
                }
            ]))
        func amount(_ scale: Int) throws -> Double {
            let a = try render(plain, scale: scale)
            let b = try render(bent, scale: scale)
            var sum = 0
            for index in 0..<a.count where index % 4 != 3 {
                sum += abs(Int(a[index]) - Int(b[index]))
            }
            // Per scene pixel.
            return Double(sum) / Double(scale * scale)
        }
        let small = try amount(1)
        let large = try amount(3)
        XCTAssertGreaterThan(small, 0)
        // The picture is finer at the larger size, so the sums differ a little, but
        // the distortion covers the same scene area by the same amount.
        XCTAssertEqual(large / small, 1, accuracy: 0.35)
    }

    func testLayersInFrontAreNotDistortedAndLayersBehindAre() throws {
        let plain = try resources(
            base([puddle(), image("base", center: [80, 60], size: [160, 40])]))
        let bent = try resources(
            base([
                puddle {
                    $0.refraction = true
                    $0.refractionStrength = 1
                },
                image("base", center: [80, 60], size: [160, 40]),
            ]))
        // The strip lies above the puddle and covers its middle, so only what is
        // visible outside it can differ.
        let a = try render(plain)
        let b = try render(bent)
        for y in 40..<80 {
            for x in 0..<Self.width {
                XCTAssertEqual(
                    Array(a[(y * Self.width + x) * 4..<(y * Self.width + x) * 4 + 4]),
                    Array(b[(y * Self.width + x) * 4..<(y * Self.width + x) * 4 + 4]),
                    "(\(x), \(y)) lies in front")
            }
        }
    }

    func testOverlappingRefractingLayersKeepEachOther() throws {
        let one = puddle([60, 60]) {
            $0.refraction = true
            $0.refractionStrength = 1
        }
        let two = puddle([100, 60]) {
            $0.refraction = true
            $0.refractionStrength = 1
        }
        let both = try resources(base([one, two]))
        let first = try resources(base([one]))
        let image = try render(both)
        let alone = try render(first)
        // The first body is still there beneath the second: where only the first
        // reaches, the picture equals the picture with the first alone.
        var same = 0
        var total = 0
        for y in 45..<75 {
            for x in 30..<52 {
                total += 1
                let index = (y * Self.width + x) * 4
                if image[index..<index + 4] == alone[index..<index + 4] { same += 1 }
            }
        }
        XCTAssertGreaterThan(Double(same) / Double(total), 0.95)
        for index in 0..<(image.count / 4) { XCTAssertEqual(image[index * 4 + 3], 255) }
    }

    func testSurfaceFlowAndDropsRefract() throws {
        for (name, off, on) in [
            ("flow", flowing(refraction: false), flowing(refraction: true)),
            ("drop", dropping(refraction: false), dropping(refraction: true)),
        ] {
            let a = try render(try resources(base([off])), time: 0.8)
            let b = try render(try resources(base([on])), time: 0.8)
            XCTAssertFalse(differing(a, b).isEmpty, name)
            // The base picture itself is unchanged away from the slime.
            XCTAssertEqual(Array(a[0..<4 * Self.width]), Array(b[0..<4 * Self.width]), name)
            // No black or empty areas, as from tiles that draw nothing.
            var empty = 0
            for index in 0..<(a.count / 4)
            where b[index * 4..<index * 4 + 3].allSatisfy({ $0 == 0 })
                && !a[index * 4..<index * 4 + 3].allSatisfy({ $0 == 0 })
            {
                empty += 1
            }
            XCTAssertEqual(empty, 0, name)
            // Only the slime's own area changes, not a whole tile of the picture.
            XCTAssertLessThan(differing(a, b).count, Self.width * Self.height / 4, name)
        }
    }

    func testReactionsOfAPuddleBendTheLookup() throws {
        var layers = base([
            puddle([80, 90], size: [120, 40]) {
                $0.refraction = true
                $0.refractionStrength = 1
            },
            dropping(refraction: false),
        ])
        guard case .slime(var source) = layers[2] else { return XCTFail("no source") }
        source.configuration.mode = .directDrop
        source.transform = .init(center: [80, 30], size: [32, 32])
        source.configuration.distance = 60
        layers[2] = .slime(source)
        let resting = try resources(Array(layers.prefix(2)))
        let taking = try resources(layers)
        let calm = try render(resting, time: 1)
        var largest = 0
        for time in stride(from: 0.2, through: 3.0, by: 0.2) {
            let a = try render(taking, time: time)
            largest = max(largest, differing(calm, a).count)
        }
        XCTAssertGreaterThan(largest, 0)
    }

    /// Over a picture without structure no lookup can change anything. Whatever
    /// differs then comes from the composition itself: amplified opacity, colour
    /// overshoot, seams of tiles and copies or doubled overlaps. Each scene has one
    /// refracting layer, because a layer above another sees its body, as intended.
    func testOverlapsInsideOneTranslucentLayerComposeLikeTheDirectPath() throws {
        func scene(_ make: (Bool) -> WSSSceneLayer, refraction: Bool) throws -> WSSStaticResources {
            try WSSStaticResources(
                scene: WSSScene(
                    width: Self.width, height: Self.height, background: SIMD3(repeating: 0.1),
                    layers: [
                        .image(
                            .init(
                                asset: .init(value: "gray"),
                                transform: .init(center: [80, 60], size: [160, 120]))),
                        make(refraction),
                    ]),
                assets: WSSStaticTests.Assets(values: [
                    .init(value: "gray"): WSSImageAsset(
                        width: 1, height: 1, payload: .rgba8(Data([120, 130, 140, 255])))
                ]), device: WSSStaticTests().device())
        }
        let makers: [(String, (Bool) -> WSSSceneLayer)] = [
            (
                "puddle",
                { refraction in
                    self.puddle([80, 60]) {
                        $0.refraction = refraction
                        $0.refractionStrength = 1
                    }
                }
            ),
            ("flow", { self.flowing(refraction: $0) }),
            (
                "several drops",
                { refraction in
                    guard case .slime(var layer) = self.dropping(refraction: refraction) else {
                        preconditionFailure("slime")
                    }
                    layer.configuration.formations = 4
                    layer.configuration.spawnRegion = .rectangle
                    layer.configuration.regionWidth = 50
                    layer.configuration.regionHeight = 10
                    return .slime(layer)
                }
            ),
        ]
        for (name, make) in makers {
            let plain = try scene(make, refraction: false)
            let bent = try scene(make, refraction: true)
            XCTAssertTrue(bent.scene.hasSlimeRefraction, name)
            for time in [0.4, 0.8, 1.5, 2.5] {
                let a = try render(plain, time: time)
                let b = try render(bent, time: time)
                var largest = 0
                for index in 0..<a.count {
                    largest = max(largest, abs(Int(a[index]) - Int(b[index])))
                }
                // One level of rounding where two ways of blending meet.
                XCTAssertLessThanOrEqual(largest, 2, "\(name), time \(time)")
            }
        }
    }

    func testDepthChangesRefractOnBothSidesOfTheTarget() throws {
        let target = UUID()
        func resources(
            refraction: Bool, changes: [(Float, WSSMusicNotesDepth.Side)],
            start: WSSMusicNotesDepth.Side
        ) throws -> WSSStaticResources {
            var depth = WSSMusicNotesDepth(target: target)
            depth.start = start
            depth.changes = changes.map { .init(position: $0.0, side: $0.1) }
            var layer = WSSSlimeLayer(transform: .init(center: [100, 100], size: [32, 32]))
            layer.configuration.mode = .surfaceFlow
            layer.configuration.flowSpeed = 100
            layer.configuration.segmentLength = 160
            layer.configuration.flowWidth = 22
            layer.configuration.opacity = 0.6
            layer.configuration.refraction = refraction
            layer.flowRegion = .init(x: 0, y: 0, width: 512, height: 256)
            var path = WSSMusicNotesPath.editorDefault
            path.anchors = [
                .init(position: [0.05, 0.5], incoming: [0.05, 0.5], outgoing: [0.35, 0.5]),
                .init(position: [0.95, 0.5], incoming: [0.65, 0.5], outgoing: [0.95, 0.5]),
            ]
            layer.path = path
            layer.depth = depth
            let image = WSSImageLayer(
                asset: .init(value: "base"),
                transform: .init(center: SIMD2(256, 128), size: SIMD2(512, 256)),
                depthID: target)
            return try WSSStaticResources(
                scene: WSSScene(width: 512, height: 256, layers: [.image(image), .slime(layer)]),
                assets: WSSStaticTests.Assets(values: [.init(value: "base"): stripes()]),
                device: WSSStaticTests().device())
        }
        func picture(_ r: WSSStaticResources, _ time: Double) throws -> Data {
            try WSSStormLightingRenderTests().render(r, time: time, width: 512, height: 256).0
        }
        let crossing: [(Float, WSSMusicNotesDepth.Side)] = [(35, .behind), (65, .inFront)]
        for time in [1.0, 1.6] {
            // The front parts refract the target image; the behind parts see only
            // what lies under the opaque target and so change nothing visible.
            let off = try picture(
                try resources(refraction: false, changes: crossing, start: .inFront), time)
            let on = try picture(
                try resources(refraction: true, changes: crossing, start: .inFront), time)
            XCTAssertFalse(differing(off, on, width: 512).isEmpty, "front, time \(time)")
            for index in 0..<(on.count / 4) {
                XCTAssertEqual(on[index * 4 + 3], 255)
            }
            let hidden = try picture(
                try resources(refraction: false, changes: [], start: .behind), time)
            let hiddenBent = try picture(
                try resources(refraction: true, changes: [], start: .behind), time)
            XCTAssertEqual(hidden, hiddenBent, "behind the opaque target, time \(time)")
        }
    }

    /// The copy that the refraction reads keeps every byte, including alpha, and
    /// touches nothing outside its area.
    func testTheAreaCopyKeepsEveryByteAndLeavesTheRestAlone() throws {
        let device = try WSSStaticTests().device()
        let kit = WSSSlimeRefractionKit(device: device)
        let pipeline = try XCTUnwrap(kit.copy)
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let width = 523
        let height = 389
        func texture(_ bytes: [UInt8]) throws -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .shared
            let result = try XCTUnwrap(device.makeTexture(descriptor: d))
            result.replace(
                region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                withBytes: bytes, bytesPerRow: width * 4)
            return result
        }
        // Every value in every channel, independently of the others.
        var generator: UInt64 = 0x9E37_79B9_7F4A_7C15
        func random() -> [UInt8] {
            (0..<(width * height * 4)).map { _ in
                generator ^= generator << 13
                generator ^= generator >> 7
                generator ^= generator << 17
                return UInt8(truncatingIfNeeded: generator >> 24)
            }
        }
        let pixels = random()
        let before = random()
        let source = try texture(pixels)
        let areas: [WSSSlimeRefractionKit.Area] = [
            .init(x: 0, y: 0, width: width, height: height),
            .init(x: 0, y: 0, width: 1, height: 1),
            .init(x: width - 1, y: height - 1, width: 1, height: 1),
            .init(x: 31, y: 33, width: 65, height: 63),
            .init(x: 0, y: 200, width: width, height: 1),
            .init(x: 400, y: 0, width: width - 400, height: height),
        ]
        for area in areas {
            let target = try texture(before)
            let command = try XCTUnwrap(queue.makeCommandBuffer())
            XCTAssertTrue(
                WSSSlimeRefractionKit.encodeCopy(
                    area, from: source, into: target, pipeline: pipeline, command: command))
            command.commit()
            command.waitUntilCompleted()
            XCTAssertEqual(command.status, .completed)
            var result = [UInt8](repeating: 0, count: width * height * 4)
            target.getBytes(
                &result, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height),
                mipmapLevel: 0)
            var expected = before
            for y in area.y..<area.y + area.height {
                let row = (y * width + area.x) * 4
                expected.replaceSubrange(
                    row..<row + area.width * 4, with: pixels[row..<row + area.width * 4])
            }
            XCTAssertTrue(result == expected, "\(area)")
        }
    }

    /// The editor changes between the small and the enlarged preview. Textures that
    /// are reused or made anew must give the picture of a fresh context, also with
    /// Storm lighting and several refracting layers.
    func testAReusedContextGivesTheSamePicturesAcrossSizeChanges() throws {
        var storm = WSSStormIlluminationTests().configuration()
        storm.x = 32
        storm.y = 60
        let bend: (inout WSSSlimePuddleConfiguration) -> Void = {
            $0.refraction = true
            $0.refractionStrength = 1
        }
        let scene = try resources(
            base([
                .storm(.init(storm: storm)), puddle([20, 20], change: bend),
                puddle([100, 70], change: bend), flowing(refraction: true),
                dropping(refraction: true),
            ]))
        let onset = WSSStormTests().onset(storm)
        let context = WSSStormLightingRenderContext(device: scene.device)
        for (scale, time) in [(1, 0.8), (4, 1.4), (1, onset + 0.01), (4, onset + 0.01), (1, 0.8)] {
            let reused = try render(scene, time: time, scale: scale, context: context)
            let fresh = try render(
                scene, time: time, scale: scale,
                context: WSSStormLightingRenderContext(device: scene.device))
            XCTAssertTrue(reused == fresh, "scale \(scale), time \(time)")
        }
    }

    /// Review aid: `WUPSY_SNAPSHOT=<folder>` writes off and on pictures as PNG.
    func testWritesReviewPicturesWhenAsked() throws {
        guard let folder = ProcessInfo.processInfo.environment["WUPSY_SNAPSHOT"] else {
            throw XCTSkip("review pictures are written on request")
        }
        func save(_ data: Data, _ name: String) throws {
            let scale = 4
            let width = Self.width * scale
            let height = Self.height * scale
            let provider = try XCTUnwrap(CGDataProvider(data: data as CFData))
            let image = try XCTUnwrap(
                CGImage(
                    width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                    bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo(
                        rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue
                            | CGBitmapInfo.byteOrder32Little.rawValue),
                    provider: provider, decode: nil, shouldInterpolate: false,
                    intent: .defaultIntent))
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
                .write(to: URL(fileURLWithPath: folder + "/" + name + ".png"))
        }
        for (name, off, on, time) in [
            (
                "puddle", puddle(),
                puddle {
                    $0.refraction = true
                    $0.refractionStrength = 1
                }, 1.0
            ),
            ("flow", flowing(refraction: false), flowing(refraction: true), 0.8),
            ("drop", dropping(refraction: false), dropping(refraction: true), 0.8),
        ] {
            try save(try render(try resources(base([off])), time: time, scale: 4), name + "-off")
            try save(try render(try resources(base([on])), time: time, scale: 4), name + "-on")
        }
    }

    func testRefractionWithStormLightingAndWithoutIt() throws {
        var storm = WSSStormIlluminationTests().configuration()
        storm.x = 32
        storm.y = 60
        let layers: [WSSSceneLayer] = base([.storm(.init(storm: storm))])
        let lit = try resources(layers)
        let both = try resources(
            layers + [
                puddle {
                    $0.refraction = true
                    $0.refractionStrength = 1
                }
            ])
        let plainPuddle = try resources(layers + [puddle()])
        let context = WSSStormLightingRenderContext(device: lit.device)
        let a = try render(plainPuddle, context: context)
        let b = try render(both, context: context)
        XCTAssertFalse(differing(a, b).isEmpty)
        for index in 0..<(b.count / 4) { XCTAssertEqual(b[index * 4 + 3], 255) }
        // Rendering again with the same context reuses its textures.
        let bytes = context.textureBytes
        _ = try render(both, context: context)
        XCTAssertEqual(context.textureBytes, bytes)
        context.discardResources()
        XCTAssertEqual(context.textureBytes, 0)
    }
}

/// The two settings in the editor: undo and redo, duplication, saving and invalid
/// values, for Slime and for puddles.
@MainActor final class WSSSlimeRefractionEditorTests: XCTestCase {
    func testSettingsSurviveUndoDuplicateSaveAndRejectInvalidValues() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        do {
            try await exercise(helper)
        } catch {
            try await helper.tearDown()
            throw error
        }
        try await helper.tearDown()
    }

    private func exercise(_ helper: WSSMaskEditingTests) async throws {
        let doc = helper.doc!
        try doc.addSlime()
        let slime = try XCTUnwrap(doc.selection?.layer)
        try doc.addSlimePuddle()
        let puddle = try XCTUnwrap(doc.selection?.layer)
        XCTAssertEqual(doc.slimeLayer(slime)?.configuration.refraction, false)
        XCTAssertEqual(doc.slimeLayer(slime)?.configuration.refractionStrength, 0.5)
        XCTAssertEqual(doc.slimePuddleLayer(puddle)?.configuration.refraction, false)
        doc.undoManager.removeAllActions()

        try doc.changeSlime(slime, name: "Refraction") {
            $0.configuration.refraction = true
            $0.configuration.refractionStrength = 0.7
        }
        try doc.changeSlimePuddle(puddle, name: "Refraction") {
            $0.configuration.refraction = true
            $0.configuration.refractionStrength = 0.3
        }
        doc.undoManager.undo()
        XCTAssertEqual(doc.slimePuddleLayer(puddle)?.configuration.refraction, false)
        doc.undoManager.undo()
        XCTAssertEqual(doc.slimeLayer(slime)?.configuration.refraction, false)
        XCTAssertEqual(doc.slimeLayer(slime)?.configuration.refractionStrength, 0.5)
        doc.undoManager.redo()
        doc.undoManager.redo()
        XCTAssertEqual(doc.slimeLayer(slime)?.configuration.refractionStrength, 0.7)
        XCTAssertEqual(doc.slimePuddleLayer(puddle)?.configuration.refractionStrength, 0.3)

        // Invalid values are refused by the central validation and leave no change.
        let before = doc.state.workingModel
        for bad: Float in [-0.01, 1.01, .nan, .infinity] {
            XCTAssertThrowsError(
                try doc.changeSlime(slime, name: "Strength") {
                    $0.configuration.refractionStrength = bad
                })
            XCTAssertThrowsError(
                try doc.changeSlimePuddle(puddle, name: "Strength") {
                    $0.configuration.refractionStrength = bad
                })
        }
        XCTAssertEqual(doc.state.workingModel, before)

        // The strength stays while the refraction is off.
        try doc.changeSlime(slime, name: "Refraction") { $0.configuration.refraction = false }
        XCTAssertEqual(doc.slimeLayer(slime)?.configuration.refractionStrength, 0.7)
        try doc.changeSlime(slime, name: "Refraction") { $0.configuration.refraction = true }

        try await doc.duplicateLayer(slime)
        let copy = try XCTUnwrap(doc.selection?.layer)
        XCTAssertNotEqual(copy, slime)
        XCTAssertEqual(doc.slimeLayer(copy)?.configuration.refraction, true)
        XCTAssertEqual(doc.slimeLayer(copy)?.configuration.refractionStrength, 0.7)
        try await doc.duplicateLayer(puddle)
        let puddleCopy = try XCTUnwrap(doc.selection?.layer)
        XCTAssertEqual(doc.slimePuddleLayer(puddleCopy)?.configuration.refractionStrength, 0.3)

        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = WSSEditorDocument(
            project: try await WSSEditorProjectLoader().load(helper.helper.item))
        XCTAssertEqual(reopened.state.workingModel, doc.state.workingModel)
        let strengths = reopened.state.workingModel.layers.compactMap { node -> Float? in
            if case .slime(let layer) = node.content {
                return layer.configuration.refractionStrength
            }
            return nil
        }
        XCTAssertEqual(strengths, [0.7, 0.7])
        reopened.close()
        await reopened.waitForDraftCleanup()
    }
}

/// The two acceptance wallpapers of phase 6.3.
final class WSSSlimeRefractionFixtureTests: XCTestCase {
    private func root(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Test-Wallpaper/" + name)
    }

    func testAcceptanceWallpapersLoadRefractAndDifferFromTheirPlainVersion() throws {
        for name in ["WSS-Slime-Refraction-Depth-v1", "WSS-Slime-Refraction-Puddles-v1"] {
            let folder = root(name)
            let model = try WSSSceneDocumentV1.load(
                entry: folder.appendingPathComponent("scene.wss.json"), root: folder)
            var plain = model
            var refracting = 0
            for index in plain.layers.indices {
                switch plain.layers[index].content {
                case .slime(var layer):
                    if layer.configuration.refraction { refracting += 1 }
                    layer.configuration.refraction = false
                    plain.layers[index].content = .slime(layer)
                case .slimePuddle(var layer):
                    if layer.configuration.refraction { refracting += 1 }
                    layer.configuration.refraction = false
                    plain.layers[index].content = .slimePuddle(layer)
                default: break
                }
            }
            XCTAssertGreaterThanOrEqual(refracting, 6, name)
            let device = try WSSStaticTests().device()
            let bent = try WSSStaticResources(
                scene: try model.scene(), assets: model.assetSource(root: folder), device: device)
            let flat = try WSSStaticResources(
                scene: try plain.scene(), assets: plain.assetSource(root: folder), device: device)
            XCTAssertTrue(bent.scene.hasSlimeRefraction, name)
            XCTAssertFalse(flat.scene.hasSlimeRefraction, name)
            let context = WSSStormLightingRenderContext(device: device)
            for time in [2.0, 5.0] {
                let a = try WSSStormLightingRenderTests().render(
                    bent, time: time, context: context, width: 1280, height: 720
                ).0
                let b = try WSSStormLightingRenderTests().render(
                    flat, time: time, context: context, width: 1280, height: 720
                ).0
                var changed = 0
                for index in stride(from: 0, to: a.count, by: 4)
                where a[index..<index + 3] != b[index..<index + 3] {
                    changed += 1
                }
                XCTAssertGreaterThan(changed, 500, "\(name) at \(time)")
            }
        }
    }
}
