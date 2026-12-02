import Metal
import XCTest

@testable import Wupsy

final class SceneDiagnosticLabelTests: XCTestCase {
    private func scene(_ fixture: String) throws -> WSSScene {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Test-Wallpaper/\(fixture)/scene.wss.json")
        return try WSSSceneDocumentV1.decode(data: Data(contentsOf: url)).scene()
    }

    private func label(_ layers: [WSSSceneLayer]) -> String {
        let scene = WSSScene(width: 64, height: 64, layers: layers)
        return scene.remainingDiagnosticLabel(isAnimated: scene.isAnimated)
    }

    private func slimeLayer() throws -> WSSSceneLayer {
        try XCTUnwrap(
            scene("WSS-Slime-v1").layers.first {
                if case .slime = $0 { return true }
                return false
            })
    }

    private func puddleLayer() throws -> WSSSceneLayer {
        try XCTUnwrap(
            scene("WSS-Slime-Puddle-v1").layers.first {
                if case .slimePuddle = $0 { return true }
                return false
            })
    }

    private var image: WSSImageLayer {
        WSSImageLayer(
            asset: WSSAssetID(value: "image"),
            transform: WSSImageTransform(center: SIMD2(32, 32), size: SIMD2(64, 64)))
    }

    func testPureSlimeScenesAreNamedSlime() throws {
        let slime = try slimeLayer()
        let puddle = try puddleLayer()
        XCTAssertTrue(WSSScene(width: 64, height: 64, layers: [slime]).isAnimated)
        XCTAssertEqual(label([slime]), "WSS slime v1")
        XCTAssertEqual(label([.image(image), slime]), "WSS slime v1")
        // A resting puddle does not animate, but the scene is still a Slime scene.
        XCTAssertEqual(label([puddle]), "WSS slime v1")
        XCTAssertEqual(label([.image(image), slime, puddle]), "WSS slime v1")
    }

    func testMixedAndOtherScenesAreNotNamedCloudsOrSlime() throws {
        let slime = try slimeLayer()
        let starfield = try XCTUnwrap(
            scene("WSS-Starfield-Shooting-Stars-v1").layers.first {
                if case .starfield = $0 { return true }
                return false
            })
        XCTAssertEqual(label([slime, starfield]), "WSS effects v1")
        XCTAssertEqual(label([starfield]), "WSS effects v1")
        XCTAssertEqual(label([.image(image)]), "WSS static images")
        XCTAssertEqual(label([.image(image), .starfield(hidden(starfield))]), "WSS static images")
    }

    func testVisibleCloudsKeepTheirLabelAndHiddenLayersDoNotCount() throws {
        let slime = try slimeLayer()
        var clouds = image
        clouds.effects = [.clouds(WSSCloudsEffect())]
        XCTAssertEqual(label([.image(clouds)]), "WSS clouds v1")
        XCTAssertEqual(label([.image(clouds), slime]), "WSS clouds v1")
        clouds.visible = false
        XCTAssertEqual(label([.image(clouds), slime]), "WSS slime v1")
        XCTAssertEqual(label([.image(clouds)]), "WSS static images")
        guard case .slime(var hiddenSlime) = slime else { return XCTFail("Missing Slime") }
        hiddenSlime.visible = false
        XCTAssertEqual(label([.image(image), .slime(hiddenSlime)]), "WSS static images")
    }

    @MainActor func testPlayerReportsSlimeForAPureSlimeScene() throws {
        let resources = try WSSStaticResources(
            scene: scene("WSS-Slime-v1"), assets: WSSStaticTests.Assets(values: [:]),
            device: WSSStaticTests().device())
        let player = WSSStaticPlayer(
            resources: resources, size: CGSize(width: 64, height: 64), scale: 1,
            maxDimension: 64, fps: 24, resolution: .standard, offset: 0, onError: { XCTFail($0) })
        defer { player.stop() }
        XCTAssertEqual(player.diagnostics.shader, "WSS slime v1")
    }

    private func hidden(_ layer: WSSSceneLayer) -> WSSStarfieldLayer {
        guard case .starfield(var starfield) = layer else { preconditionFailure("starfield") }
        starfield.visible = false
        return starfield
    }
}
