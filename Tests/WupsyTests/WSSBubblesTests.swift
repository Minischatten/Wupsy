import Metal
import XCTest

@testable import Wupsy

final class WSSBubblesTests: XCTestCase {
    private func layer(_ edit: (inout WSSBubblesConfiguration) -> Void = { _ in })
        -> WSSBubblesLayer
    {
        var c = WSSBubblesConfiguration()
        edit(&c)
        return WSSBubblesLayer(bubbles: c)
    }
    private func document(_ layer: WSSBubblesLayer) throws -> WSSSceneDocumentV1 {
        let json = """
            {"format":"wss-scene","version":1,"title":"B","canvas":{"width":64,"height":64},"layers":[]}
            """
        var d = try WSSSceneDocumentV1.decode(
            data: Data(
                json.replacingOccurrences(
                    of: "\"layers\":[]",
                    with:
                        "\"layers\":[{\"type\":\"fog\",\"fog\":{\"density\":0.4,\"softness\":0.7,\"driftX\":4,\"driftY\":0,\"scale\":1500,\"height\":0.6,\"color\":{\"red\":1,\"green\":1,\"blue\":1}}}]"
                ).utf8))
        d.layers = [.init(content: .bubbles(layer))]
        return d
    }

    func testRoundTripAndStrictDecoding() throws {
        let d = try document(
            layer {
                $0.film = .interference
                $0.end = .tearDroplets
                $0.seed = 77
            })
        let data = try d.encoded()
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: data), d)
        let text = String(decoding: data, as: UTF8.self)
        for bad in [
            text.replacingOccurrences(of: "\"slots\"", with: "\"slotz\""),
            text.replacingOccurrences(of: "\"bubbles\":{", with: "\"bubbles\":{\"extra\":1,"),
            text.replacingOccurrences(of: "\"seed\":77", with: "\"seed\":null"),
            text.replacingOccurrences(
                of: "\"type\":\"bubbles\"", with: "\"type\":\"bubbles\",\"other\":1"),
        ] {
            XCTAssertThrowsError(try WSSSceneDocumentV1.decode(data: Data(bad.utf8)))
        }
    }

    func testValidationAndBudgets() throws {
        XCTAssertThrowsError(try layer { $0.slots = 513 }.validate())
        XCTAssertThrowsError(
            try layer {
                $0.sizeMin = 90
                $0.sizeMax = 10
            }.validate())
        var scene = WSSScene(
            width: 64, height: 64,
            layers: [
                .bubbles(layer { $0.slots = 300 }), .bubbles(layer { $0.slots = 300 }),
            ])
        XCTAssertThrowsError(try scene.validate(allowEmpty: false))
        scene.layers = [.bubbles(layer { $0.slots = 256 }), .bubbles(layer { $0.slots = 256 })]
        XCTAssertNoThrow(try scene.validate(allowEmpty: false))
        XCTAssertTrue(scene.isAnimated)
        scene.layers = [.bubbles(.init(visible: false))]
        XCTAssertFalse(scene.isAnimated)
    }

    func testDeterminismAndLongTime() {
        var c = WSSBubblesConfiguration()
        c.slots = 40
        let canvas = SIMD2<Double>(1000, 600)
        XCTAssertEqual(
            WSSBubblesModel.frame(c, canvas: canvas, time: 12.5),
            WSSBubblesModel.frame(c, canvas: canvas, time: 12.5))
        c.seed += 1
        XCTAssertNotEqual(
            WSSBubblesModel.frame(c, canvas: canvas, time: 12.5),
            WSSBubblesModel.frame(WSSBubblesConfiguration(), canvas: canvas, time: 12.5))
        for t in [0.0, 1e5, 1e7, 3e8] {
            let f = WSSBubblesModel.frame(c, canvas: canvas, time: t)
            XCTAssertLessThanOrEqual(f.bubbles.count, c.slots)
            XCTAssertGreaterThan(f.bubbles.count, 0, "time \(t)")
        }
    }

    func testDistributedAndEmptyStart() {
        var c = WSSBubblesConfiguration()
        c.slots = 60
        let canvas = SIMD2<Double>(1000, 600)
        XCTAssertGreaterThan(WSSBubblesModel.frame(c, canvas: canvas, time: 0).bubbles.count, 5)
        c.emptyStart = true
        XCTAssertEqual(WSSBubblesModel.frame(c, canvas: canvas, time: 0).bubbles.count, 0)
        XCTAssertGreaterThan(WSSBubblesModel.frame(c, canvas: canvas, time: 60).bubbles.count, 0)
    }

    func testDropletsOnlyWithTearDroplets() {
        let canvas = SIMD2<Double>(1000, 600)
        var c = WSSBubblesConfiguration()
        c.slots = 80
        c.popShare = 1
        c.end = .tear
        var sawPop = false
        for t in stride(from: 0.0, to: 40, by: 0.25) {
            let f = WSSBubblesModel.frame(c, canvas: canvas, time: t)
            XCTAssertTrue(f.droplets.isEmpty)
            if f.bubbles.contains(where: { $0.c.x >= 0 }) { sawPop = true }
        }
        XCTAssertTrue(sawPop)
        c.end = .tearDroplets
        var drops = 0
        for t in stride(from: 0.0, to: 40, by: 0.25) {
            let n = WSSBubblesModel.frame(c, canvas: canvas, time: t).droplets.count
            XCTAssertEqual(n % c.dropletCount, 0)
            drops += n
        }
        XCTAssertGreaterThan(drops, 0)
    }

    func testSceneWithoutBubblesHasNoRenderer() throws {
        let device = try WSSStaticTests().device()
        let assets = WSSStaticTests.Assets(values: [:])
        let none = try WSSStaticResources(
            scene: WSSScene(width: 64, height: 64, layers: [.fog(.init(fog: .defaults))]),
            assets: assets, device: device)
        XCTAssertNil(none.bubbles)
    }

    @MainActor func testRenderingVariantsAndResources() throws {
        let device = try WSSStaticTests().device()
        let assets = WSSStaticTests.Assets(values: [:])
        let helper = WSSCloudsTests()
        func resources(_ edit: (inout WSSBubblesConfiguration) -> Void) throws -> WSSStaticResources
        {
            try WSSStaticResources(
                scene: WSSScene(
                    width: 128, height: 128,
                    layers: [
                        .bubbles(
                            layer {
                                $0.slots = 30
                                $0.sizeMin = 20
                                $0.sizeMax = 30
                                edit(&$0)
                            })
                    ]), assets: assets, device: device)
        }
        let plain = try resources { $0.opacity = 1 }
        let a = try helper.render(plain, time: 3, width: 128, height: 128).0
        XCTAssertEqual(a, try helper.render(plain, time: 3, width: 128, height: 128).0)
        XCTAssertNotEqual(a, try helper.render(plain, time: 9, width: 128, height: 128).0)
        XCTAssertNotEqual(a, Data(count: a.count))
        XCTAssertEqual(plain.bubbles?.builtPipelines, ["plain"])
        XCTAssertEqual(plain.bubbles?.dropletBufferBytes, 0)
        for film in [WSSBubblesFilm.palette, .interference] {
            let r = try resources { $0.film = film }
            XCTAssertNotEqual(try helper.render(r, time: 3, width: 128, height: 128).0, a)
            XCTAssertEqual(r.bubbles?.builtPipelines, ["plain"])
        }
        var fog = WSSFogConfiguration.defaults
        fog.scale = 110
        fog.density = 0.9
        func backed(_ edit: (inout WSSBubblesConfiguration) -> Void) throws -> WSSStaticResources {
            try WSSStaticResources(
                scene: WSSScene(
                    width: 128, height: 128,
                    layers: [
                        .fog(.init(fog: fog)),
                        .bubbles(
                            layer {
                                $0.slots = 30
                                $0.sizeMin = 20
                                $0.sizeMax = 30
                                edit(&$0)
                            }),
                    ]), assets: assets, device: device)
        }
        let flat = try backed { $0.refraction = .none }
        let scene = try backed {
            $0.refraction = .scene
            $0.refractionStrength = 0.6
        }
        let s = try helper.render(scene, time: 3, width: 128, height: 128).0
        XCTAssertNotEqual(s, try helper.render(flat, time: 3, width: 128, height: 128).0)
        XCTAssertTrue(scene.bubbles?.builtPipelines.contains("scene") ?? false)
        let tear = try resources {
            $0.end = .tearDroplets
            $0.popShare = 1
            $0.life = 3
        }
        for t in stride(from: 0.0, to: 20, by: 1.7) {
            _ = try helper.render(tear, time: t, width: 128, height: 128)
        }
        XCTAssertTrue(tear.bubbles?.builtPipelines.contains("droplet") ?? false)
    }

    func testSyntheticTestWallpapersDecodeAndValidate() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Test-Wallpaper")
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path)
            .filter { $0.hasPrefix("WSS-Bubbles-") }
        XCTAssertEqual(names.count, 6)
        for name in names {
            let data = try Data(contentsOf: root.appendingPathComponent(name + "/scene.wss.json"))
            let document = try WSSSceneDocumentV1.decode(data: data)
            XCTAssertEqual(try WSSSceneDocumentV1.decode(data: document.encoded()), document, name)
            let scene = try WSSStaticComposition.scene(document)
            XCTAssertNoThrow(try scene.validate(allowEmpty: false), name)
            XCTAssertTrue(
                scene.layers.contains {
                    if case .bubbles = $0 { return true } else { return false }
                })
        }
    }
}
