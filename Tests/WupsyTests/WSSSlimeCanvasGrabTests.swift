import AppKit
import XCTest
import simd

@testable import Wupsy

/// The invisible minimum size of the area that moves a selected Slime layer.
@MainActor final class WSSSlimeCanvasGrabTests: XCTestCase {
    private let origin = CGPoint(x: 40, y: 60)
    private let height: Float = 360

    private func region(
        width: Float = 480, height regionHeight: Float = 4, center: SIMD2<Float> = [240, 180],
        rotation: Float = 0
    ) -> WSSSlimeLayer {
        var layer = WSSSlimeLayer(transform: .init(center: [center.x, center.y], size: [64, 64]))
        layer.transform.rotation = rotation
        layer.configuration.spawnRegion = .rectangle
        layer.configuration.regionWidth = width
        layer.configuration.regionHeight = regionHeight
        return layer
    }

    private func scene(_ layers: [WSSSlimeLayer]) throws -> (WSSScene, WSSEditorIdentity) {
        try scene(layers.map { WSSSceneDocumentV1.Layer(content: .slime($0)) })
    }

    private func scene(_ layers: [WSSSceneDocumentV1.Layer]) throws -> (WSSScene, WSSEditorIdentity)
    {
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Test-Wallpaper/WSS-Slime-v1/scene.wss.json")
        var model = try WSSSceneDocumentV1.decode(data: Data(contentsOf: fixture))
        model.layers = layers
        return (try model.scene(), WSSEditorIdentity(model))
    }

    /// A hit at an offset in view points from the scene point, Y pointing down.
    private func hit(
        _ scene: (WSSScene, WSSEditorIdentity), selected: Int?,
        at point: SIMD2<Float> = [240, 180],
        offset: CGPoint = .zero, zoom: CGFloat
    ) -> WSSCanvasHit? {
        var view = WSSCanvasGeometry.viewportPoint(
            point, origin: origin, zoom: zoom, height: CGFloat(height))
        view.x += offset.x
        view.y += offset.y
        return WSSCanvasInteractionGeometry.hit(
            point: view, scene: scene.0, identity: scene.1,
            selected: selected.map { scene.1.layers[$0].id }, origin: origin, zoom: zoom)
    }

    func testFlatRegionMovesWithinTheMinimumHeightAtEveryZoom() throws {
        let scene = try scene([region()])
        let id = scene.1.layers[0].id
        for zoom: CGFloat in [0.1, 0.2, 0.25, 0.5, 1, 2, 4] {
            // The region is 4 scene pixels high: 0.4 to 16 view points.
            for dy: CGFloat in [-11.5, -6, 0, 6, 11.5] {
                XCTAssertEqual(
                    hit(scene, selected: 0, offset: CGPoint(x: 0, y: dy), zoom: zoom), .image(id),
                    "zoom \(zoom), offset \(dy)")
            }
            for dy: CGFloat in [-13, 13] {
                XCTAssertNil(
                    hit(scene, selected: 0, offset: CGPoint(x: 0, y: dy), zoom: zoom),
                    "zoom \(zoom), offset \(dy)")
            }
        }
    }

    func testMinimumAreaFollowsTheRotationOfTheRegion() throws {
        let scene = try scene([region(rotation: .pi / 2)])
        let id = scene.1.layers[0].id
        XCTAssertEqual(
            hit(scene, selected: 0, offset: CGPoint(x: 11, y: 0), zoom: 0.25), .image(id))
        XCTAssertNil(hit(scene, selected: 0, offset: CGPoint(x: 13, y: 0), zoom: 0.25))
    }

    func testLargeRegionsKeepTheirExactArea() throws {
        let scene = try scene([region(width: 480, height: 200)])
        let id = scene.1.layers[0].id
        // 100 view points high at zoom 0.5.
        XCTAssertEqual(hit(scene, selected: 0, offset: CGPoint(x: 0, y: 49), zoom: 0.5), .image(id))
        XCTAssertNil(hit(scene, selected: 0, offset: CGPoint(x: 0, y: 51), zoom: 0.5))
        XCTAssertNil(hit(scene, selected: 0, offset: CGPoint(x: 130, y: 0), zoom: 0.5))
    }

    func testHandlesKeepPriorityOverTheMinimumArea() throws {
        let layer = region()
        let scene = try scene([layer])
        let id = scene.1.layers[0].id
        let zoom: CGFloat = 0.25
        let handles = WSSCanvasInteractionGeometry.handles(
            transform: try layer.editingTransform.native(), origin: origin, zoom: zoom,
            height: CGFloat(height))
        for (index, handle) in handles.enumerated() {
            for dy: CGFloat in [-6, 0, 6] {
                let result = WSSCanvasInteractionGeometry.hit(
                    point: CGPoint(x: handle.x, y: handle.y + dy), scene: scene.0,
                    identity: scene.1, selected: id, origin: origin, zoom: zoom)
                if index == 4 {
                    XCTAssertEqual(result, .rotation(id))
                } else {
                    guard case .corner(id, _) = result else {
                        return XCTFail("handle \(index): \(String(describing: result))")
                    }
                }
            }
        }
    }

    func testOnlyTheSelectedLayerGetsTheMinimumArea() throws {
        // Two flat regions, 3 view points apart at zoom 0.25: the areas overlap.
        let scene = try scene([region(center: [240, 180]), region(center: [240, 168])])
        for selected in 0..<2 {
            XCTAssertEqual(
                hit(scene, selected: selected, zoom: 0.25), .image(scene.1.layers[selected].id))
        }
        // Unselected Slime is chosen in the layer list, never by a canvas click.
        XCTAssertNil(hit(scene, selected: nil, zoom: 0.25))
    }

    func testPointSourceWithAFlatPadAndOtherLayersAreUnaffected() throws {
        var pad = WSSSlimeLayer(transform: .init(center: [240, 180], size: [128, 4]))
        pad.configuration.spawnRegion = .point
        let flat = try scene([pad])
        XCTAssertEqual(
            hit(flat, selected: 0, offset: CGPoint(x: 0, y: 11), zoom: 0.25),
            .image(flat.1.layers[0].id))
        let puddle = WSSSlimePuddleLayer(transform: .init(center: [240, 180], size: [480, 16]))
        let other = try scene([WSSSceneDocumentV1.Layer(content: .slimePuddle(puddle))])
        // Away from its handles a flat puddle keeps its exact 4 point height.
        XCTAssertNil(hit(other, selected: 0, offset: CGPoint(x: 30, y: 6), zoom: 0.25))
    }
}
