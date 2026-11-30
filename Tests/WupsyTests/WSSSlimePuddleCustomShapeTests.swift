import AppKit
import Metal
import XCTest
import simd

@testable import Wupsy

/// Painted puddle shapes, phase 5.4.
@MainActor final class WSSSlimePuddleCustomShapeTests: XCTestCase {
    private typealias Puddle = WSSSlimePuddleLayer
    private typealias Interaction = WSSSlimePuddleInteraction

    private struct Masks: WSSImageAssetSource {
        var masks: [String: WSSMaskBitmap]
        func image(for id: WSSAssetID) throws -> WSSImageAsset {
            throw WSSSceneError.invalid("no images")
        }
        func mask(for id: WSSAssetID) throws -> WSSMaskAsset {
            guard let value = masks[id.value] else { throw WSSDocumentError.missingAsset(id.value) }
            return WSSMaskAsset(
                width: value.width, height: value.height, pixels: value.pixels,
                uvScale: value.uvScale)
        }
        func flowMap(for id: WSSAssetID) throws -> WSSFlowMapAsset {
            throw WSSSceneError.invalid("no flow maps")
        }
        func vectorField(for id: WSSAssetID) throws -> WSSVectorFieldAsset {
            throw WSSSceneError.invalid("no fields")
        }
    }

    private func bitmap(
        _ width: Int, _ height: Int, _ inside: (Int, Int) -> Bool
    ) throws -> WSSMaskBitmap {
        var pixels = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width where inside(x, y) { pixels[y * width + x] = 255 }
        }
        return try WSSMaskBitmap(
            width: width, height: height, uvScale: SIMD2(1, 1), pixels: Data(pixels))
    }

    private func custom(
        _ mask: WSSMaskBitmap, path: String = "assets/shape.png",
        center: SIMD2<Float> = SIMD2(200, 90), size: SIMD2<Float> = SIMD2(220, 100),
        rotation: Float = 0
    ) -> Puddle {
        var layer = Puddle(transform: .init(center: [center.x, center.y], size: [size.x, size.y]))
        layer.transform.rotation = rotation
        layer.shape = .custom
        layer.mask = mask.definition(path: path)
        return layer
    }

    private func falling(_ mode: WSSSlimeConfiguration.Mode, x: Float = 200) -> WSSSceneLayer {
        var layer = WSSSlimeLayer(transform: .init(center: [x, 440], size: [32, 32]))
        layer.configuration.mode = mode
        layer.configuration.distance = 390
        layer.configuration.dropSize = 30
        return .slime(layer)
    }

    private func flowing() -> WSSSceneLayer {
        var layer = WSSSlimeLayer(transform: .init(center: [100, 100], size: [32, 32]))
        layer.configuration.mode = .surfaceFlow
        layer.configuration.flowEnd = .drip
        layer.configuration.flowSpeed = 200
        layer.configuration.segmentLength = 90
        layer.configuration.dropSize = 30
        layer.configuration.distance = 380
        layer.flowRegion = .init(x: 40, y: 400, width: 160, height: 40)
        var path = WSSMusicNotesPath.editorDefault
        path.anchors = [
            .init(position: [0, 0.5], incoming: [0, 0.5], outgoing: [0.3, 0.5]),
            .init(position: [1, 0.5], incoming: [0.7, 0.5], outgoing: [1, 0.5]),
        ]
        layer.path = path
        return .slime(layer)
    }

    private func resources(
        _ layers: [WSSSceneLayer], _ masks: [String: WSSMaskBitmap]
    ) throws -> WSSStaticResources {
        try WSSStaticResources(
            scene: WSSScene(width: 640, height: 480, background: SIMD3(0, 0, 0), layers: layers),
            assets: Masks(masks: masks), device: WSSStaticTests().device())
    }

    // MARK: Format

    func testFormatIsOptionalStrictAndKeepsBothShapes() throws {
        let mask = try bitmap(8, 4) { x, _ in x < 4 }
        var layer = custom(mask)
        func model(_ layer: Puddle) throws -> WSSSceneDocumentV1 {
            try WSSSceneDocumentV1.decode(
                data: Data(
                    #"{"format":"wss-scene","version":1,"title":"t","canvas":{"width":640,"height":480},"layers":[{"type":"slimePuddle","transform":{"center":[1,1],"size":[100,100],"scale":[1,1],"rotation":0},"puddle":{"irregularity":0.2,"seed":1,"doming":0,"rimWidth":22,"undulation":1,"color":{"red":0,"green":0,"blue":0},"reflectionColor":{"red":1,"green":1,"blue":1},"opacity":1,"gloss":1}}]}"#
                        .utf8)
            ).replacing(layer)
        }
        var document = try model(layer)
        XCTAssertEqual(document.referencedPaths, ["assets/shape.png"])
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: document.encoded()), document)
        // The mask stays referenced and saved while the generated shape shows.
        layer.shape = .generated
        document = try model(layer)
        XCTAssertEqual(document.referencedPaths, ["assets/shape.png"])
        let kept = String(decoding: try document.encoded(), as: UTF8.self)
        XCTAssertFalse(kept.contains("\"shape\""))
        XCTAssertTrue(kept.contains("\"mask\""))
        layer.mask = nil
        let plain = String(decoding: try model(layer).encoded(), as: UTF8.self)
        XCTAssertFalse(plain.contains("\"mask\""))

        let data = try model(custom(mask)).encoded()
        func rejects(_ label: String, _ change: (inout [String: Any]) -> Void) throws {
            var root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            var layers = try XCTUnwrap(root["layers"] as? [[String: Any]])
            change(&layers[0])
            root["layers"] = layers
            XCTAssertThrowsError(
                try WSSSceneDocumentV1.decode(
                    data: JSONSerialization.data(withJSONObject: root)), label)
        }
        func definition(_ layer: inout [String: Any], _ key: String, _ value: Any) {
            var mask = layer["mask"] as! [String: Any]
            mask[key] = value
            layer["mask"] = mask
        }
        try rejects("unknown mode") { $0["shape"] = "painted" }
        try rejects("null mode") { $0["shape"] = NSNull() }
        try rejects("null mask") { $0["mask"] = NSNull() }
        try rejects("custom without mask") { $0["mask"] = nil }
        try rejects("too wide") { definition(&$0, "width", 2049) }
        try rejects("empty") { definition(&$0, "height", 0) }
        try rejects("cropped") { definition(&$0, "uvScale", [0.5, 1]) }
        try rejects("raw bytes") { definition(&$0, "encoding", "rgba8") }
        try rejects("nearest") { definition(&$0, "filter", "nearest") }
        try rejects("unsafe path") { definition(&$0, "asset", "../x.png") }
        // A missing or differently sized file fails preparation, also while unused.
        for shape in WSSSlimePuddleShapeMode.allCases {
            var puddle = custom(mask)
            puddle.shape = shape
            XCTAssertThrowsError(try resources([.slimePuddle(puddle)], [:]))
            XCTAssertThrowsError(
                try resources(
                    [.slimePuddle(puddle)], ["assets/shape.png": bitmap(4, 4) { _, _ in true }]))
        }
    }

    // MARK: Preparation

    func testEqualMaskGivesTheGeneratedSurfaceAndContentDecidesSharing() throws {
        let device = try WSSStaticTests().device()
        var generated = Puddle(transform: .init(center: [200, 90], size: [220, 100]))
        generated.configuration.seed = 5
        let outline = try WSSSlimePuddleOutline.mask(
            size: generated.size, seed: 5, irregularity: generated.configuration.irregularity)
        var painted = generated
        painted.shape = .custom
        painted.mask = outline.definition(path: "assets/shape.png")
        let first = try WSSSlimePuddlePrepared.make(generated.surface, device: device)
        let second = try WSSSlimePuddlePrepared.make(
            painted.surface, painted: outline, device: device)
        XCTAssertEqual(first.distance, second.distance)
        XCTAssertEqual(first.areas, second.areas)
        // The same relative path with other content is another surface.
        let other = try bitmap(outline.width, outline.height) { x, _ in x < 40 }
        let third = try WSSSlimePuddlePrepared.make(
            painted.surface, painted: other, device: device)
        XCTAssertFalse(third === second)
        XCTAssertNotEqual(third.distance, second.distance)
        let count = WSSSlimePuddlePrepared.preparations
        XCTAssertTrue(
            try WSSSlimePuddlePrepared.make(painted.surface, painted: other, device: device)
                === third)
        XCTAssertEqual(WSSSlimePuddlePrepared.preparations, count)
        // A painted contour ignores the generator's irregularity.
        var changed = painted
        changed.configuration.irregularity = 0.05
        XCTAssertEqual(changed.surface, painted.surface)
        withExtendedLifetime((first, second, third)) {}
    }

    func testEmptyAndFullMasks() throws {
        let empty = try bitmap(220, 100) { _, _ in false }
        let full = try bitmap(220, 100) { _, _ in true }
        for (mask, hits) in [(empty, false), (full, true)] {
            let value = try resources(
                [.slimePuddle(custom(mask)), falling(.directDrop)], ["assets/shape.png": mask])
            let surface = try XCTUnwrap(value.slimePuddles[0])
            XCTAssertTrue(surface.distance.allSatisfy { $0.isFinite })
            XCTAssertEqual(surface.signedDistance(at: SIMD2(110, 50)) < 0, hits)
            XCTAssertEqual(surface.area(at: SIMD2(110, 50)) != 0, hits)
            // Material up to the rectangle, none beyond it.
            XCTAssertEqual(surface.signedDistance(at: SIMD2(2, 50)) < 0, hits)
            XCTAssertGreaterThan(surface.signedDistance(at: SIMD2(-3, 50)), 0)
            let interaction = try XCTUnwrap(value.puddleInteraction)
            let taken = interaction.sources.drops(from: 0, to: 20).compactMap {
                interaction.hit($0)
            }
            XCTAssertEqual(!taken.isEmpty, hits)
            let image = try WSSStormLightingRenderTests().render(
                value, time: 0, width: 640, height: 480
            ).0
            let center = (390 * 640 + 200) * 4
            XCTAssertEqual(image[center + 1] > 20, hits)
        }
    }

    func testEmptyShapeNeedsNoPreparationAndFollowsAResizeAtOnce() throws {
        let empty = try bitmap(40, 20) { _, _ in false }
        let value = try resources([.slimePuddle(custom(empty))], ["assets/shape.png": empty])
        let surface = try XCTUnwrap(value.slimePuddles[0])
        XCTAssertTrue(surface.isEmpty)
        XCTAssertEqual(surface.texture.width, 3)
        var key = surface.key
        key.size = SIMD2(4096, 4096)
        let resized = try WSSSlimePuddlePrepared.empty(
            key, digest: surface.digest, device: value.device)
        XCTAssertEqual(resized.texture.width, 3)
        XCTAssertEqual(resized.key, key)
    }

    // MARK: Hits and waves

    func testHolesAndGapsLetEverySourceFallThrough() throws {
        // Two separate columns of material with a gap under the sources at x = 200.
        let gap = try bitmap(220, 100) { x, _ in x < 70 || x >= 150 }
        let solid = try bitmap(220, 100) { _, _ in true }
        for (name, source) in [
            ("hanging", falling(.hangingThread)), ("direct", falling(.directDrop)),
            ("flow", flowing()),
        ] {
            for (mask, expected) in [(gap, false), (solid, true)] {
                let value = try resources(
                    [.slimePuddle(custom(mask)), source], ["assets/shape.png": mask])
                let interaction = try XCTUnwrap(value.puddleInteraction, name)
                let hits = interaction.sources.drops(from: 0, to: 40).compactMap {
                    interaction.hit($0)
                }
                XCTAssertEqual(!hits.isEmpty, expected, name)
            }
        }
        let value = try resources(
            [.slimePuddle(custom(gap)), falling(.directDrop, x: 130)], ["assets/shape.png": gap])
        let surface = try XCTUnwrap(value.slimePuddles[0])
        let left = surface.area(at: SIMD2(35, 50))
        let right = surface.area(at: SIMD2(185, 50))
        XCTAssertNotEqual(left, 0)
        XCTAssertNotEqual(right, 0)
        XCTAssertNotEqual(left, right)
        let interaction = try XCTUnwrap(value.puddleInteraction)
        var waves = 0
        for step in 0..<200 {
            for wave in interaction.frame(at: Double(step) * 0.1).waves[0] ?? [] {
                XCTAssertEqual(wave.area, left)
                waves += 1
            }
        }
        XCTAssertGreaterThan(waves, 0)
    }

    // MARK: Brush

    func testHardBrushIsRoundInScenePixelsOnStretchedMasks() throws {
        // Two scene pixels per texel across, one down.
        let empty = try bitmap(100, 100) { _, _ in false }
        let resolved = WSSResolvedMaskTarget(
            target: WSSMaskTarget(sessionID: UUID(), layerID: WSSLayerID(), slot: .puddle),
            path: "assets/shape.png", fingerprint: WSSContentFingerprint(Data()), definition: nil)
        var stroke = try WSSMaskStrokeTransaction(
            resolved: resolved, revision: 0, bitmap: empty,
            settings: .init(
                diameter: 40, opacity: 1, mode: .paint, hard: true, texelSize: SIMD2(2, 1)),
            start: SIMD2(50, 50))
        let disc = try XCTUnwrap(try stroke.finish()).result
        func value(_ x: Int, _ y: Int) -> UInt8 { disc.pixels[y * 100 + x] }
        XCTAssertEqual(value(50 + 8, 50), 255)
        XCTAssertEqual(value(50 + 12, 50), 0)
        XCTAssertEqual(value(50, 50 + 18), 255)
        XCTAssertEqual(value(50, 50 + 22), 0)
        // One fast movement leaves an unbroken stroke, and erasing cuts it.
        var line = try WSSMaskStrokeTransaction(
            resolved: resolved, revision: 0, bitmap: empty,
            settings: .init(diameter: 3, opacity: 1, mode: .paint, hard: true),
            start: SIMD2(3, 10))
        try line.append(SIMD2(96, 80))
        let painted = try XCTUnwrap(try line.finish()).result
        for x in 3...96 {
            let y = 10 + Double(x - 3) * 70 / 93
            XCTAssertEqual(painted.pixels[Int(y.rounded()) * 100 + x] > 127, true, "\(x)")
        }
        var erase = try WSSMaskStrokeTransaction(
            resolved: resolved, revision: 0, bitmap: painted,
            settings: .init(diameter: 12, opacity: 1, mode: .erase, hard: true),
            start: SIMD2(50, 0))
        try erase.append(SIMD2(50, 99))
        let cut = try XCTUnwrap(try erase.finish()).result
        XCTAssertTrue((0..<100).allSatisfy { cut.pixels[$0 * 100 + 50] == 0 })
    }

    // MARK: Paint area

    func testExtendingKeepsMaterialInPlaceAlsoWhenTurned() throws {
        let mask = try bitmap(110, 50) { x, y in x > 10 && x < 60 && y > 5 && y < 30 }
        let layer = custom(mask, size: SIMD2(220, 100), rotation: 0.6)
        func place(_ layer: Puddle, _ mask: WSSMaskBitmap, _ x: Int, _ y: Int) throws
            -> SIMD2<Float>
        {
            WSSMaskCanvasGeometry(transform: try layer.nativeTransform(), bitmap: mask)
                .scene(SIMD2(Double(x), Double(y)))
        }
        for side in WSSSlimePuddleSide.allCases {
            let result = try WSSSlimePuddlePaintArea.extended(
                layer, mask: mask, side: side, by: 40)
            let axis = side.isHorizontal ? 0 : 1
            XCTAssertEqual(result.layer.size[axis], layer.size[axis] + 40, accuracy: 0.001)
            XCTAssertEqual(result.layer.size[1 - axis], layer.size[1 - axis], accuracy: 0.001)
            XCTAssertEqual(
                result.mask.pixels.filter { $0 > 0 }.count, mask.pixels.filter { $0 > 0 }.count)
            let shiftX = side == .left ? 20 : 0
            let shiftY = side == .top ? 20 : 0
            for (x, y) in [(11, 6), (59, 29), (30, 20)] {
                XCTAssertEqual(
                    result.mask.pixels[(y + shiftY) * result.mask.width + x + shiftX], 255)
                XCTAssertLessThan(
                    simd_distance(
                        try place(layer, mask, x, y),
                        try place(result.layer, result.mask, x + shiftX, y + shiftY)), 0.01,
                    side.rawValue)
            }
        }
        // Bounded by the mask side and the scene size.
        let wide = try bitmap(2000, 10) { _, _ in true }
        let near = custom(wide, size: SIMD2(2000, 40))
        let grown = try WSSSlimePuddlePaintArea.extended(near, mask: wide, side: .right, by: 500)
        XCTAssertEqual(grown.mask.width, 2048)
        XCTAssertThrowsError(
            try WSSSlimePuddlePaintArea.extended(
                grown.layer, mask: grown.mask, side: .left, by: 10))
        let large = custom(mask, size: SIMD2(4096, 100))
        XCTAssertThrowsError(
            try WSSSlimePuddlePaintArea.extended(large, mask: mask, side: .right, by: 10))
    }

    // MARK: Acceptance wallpaper

    func testAcceptanceWallpaperShowsItsCases() async throws {
        let helper = WSSEditorLivePreviewTests()
        try await helper.setUp()
        let loaded = try await helper.project("WSS-Slime-Puddle-Custom-v1")
        let resources = try await WSSStaticPreparation.shared.prepare(loaded.handle.wallpaper)
        XCTAssertEqual(resources.slimePuddles.count, 6)
        XCTAssertEqual(resources.slimePuddles.values.filter { $0.key.mask != nil }.count, 5)
        let interaction = try XCTUnwrap(resources.puddleInteraction)
        // Sources aimed through a hole or a gap never meet a puddle.
        var hit = Set<String>()
        var missed = Set<String>()
        let names = loaded.document.layers.map { $0.name ?? "" }
        for drop in interaction.sources.drops(from: 0, to: 30) {
            let name = names[interaction.sources.sources[drop.source].layer]
            if interaction.hit(drop) == nil { missed.insert(name) } else { hit.insert(name) }
        }
        XCTAssertEqual(missed, ["4 in die Lücke / into the gap"])
        XCTAssertEqual(hit.count, 9, "\(hit)")
        var reacting = Set<Int>()
        for step in 30..<140 {
            reacting.formUnion(interaction.frame(at: Double(step) * 0.1).waves.keys)
        }
        XCTAssertEqual(reacting.count, 6)
        guard let screen = NSScreen.main else { return XCTFail("No screen available") }
        switch await MetalPresentationProbe.run(
            on: screen, scene: resources.scene, sceneTime: 4.2,
            assets: try loaded.document.assetSource(root: loaded.handle.root))
        {
        case .confirmed: break
        case .failed(let reason): XCTFail(reason)
        case .notConfirmed:
            if ProcessInfo.processInfo.environment["WUPSY_REQUIRE_METAL_PRESENTATION"] == "1" {
                XCTFail("Metal presentation was not confirmed")
            }
        }
        if let output = ProcessInfo.processInfo.environment["WUPSY_SNAPSHOT"] {
            for (name, value, time) in [
                ("still", resources.stillPicture(), 0.0), ("play", resources, 4.2),
            ] {
                let bytes = try WSSStormLightingRenderTests().render(
                    value, time: time, width: 1280, height: 720
                ).0
                try Data(bytes).write(to: URL(fileURLWithPath: output + "/" + name + ".bgra"))
            }
        }
        try await helper.tearDown()
    }
}

extension WSSSceneDocumentV1 {
    fileprivate func replacing(_ layer: WSSSlimePuddleLayer) -> Self {
        var result = self
        result.layers = [.init(content: .slimePuddle(layer))]
        return result
    }
}
