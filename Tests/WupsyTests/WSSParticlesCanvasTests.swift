import AppKit
import MetalKit
import XCTest

@testable import Wupsy

@MainActor final class WSSParticlesCanvasTests: XCTestCase {
    private var lab: WSSEditorProjectTests!

    override func setUp() async throws {
        lab = WSSEditorProjectTests()
        try lab.setUpWithError()
    }

    override func tearDown() async throws {
        try lab.tearDownWithError()
        lab = nil
    }

    private func open(_ layers: [WSSSceneDocumentV1.Layer]) async throws -> WSSEditorDocument {
        let item = try lab.native()
        let manifest = """
            {"format":"wss-scene","version":1,"title":"Canvas particles",
             "canvas":{"width":256,"height":256},"layers":[{"type":"particles","source":{"type":"scene"}}]}
            """
        var model = try WSSSceneDocumentV1.decode(data: Data(manifest.utf8))
        model.layers = layers
        try model.encoded().write(to: item.url)
        try JSONEncoder().encode([item]).write(to: lab.root.appendingPathComponent("library.json"))
        return WSSEditorDocument(project: try await WSSEditorProjectLoader().load(item))
    }

    private func layer(
        _ source: WSSParticlesLayer.Source = .scene,
        motion: WSSParticlesLayer.Movement = .stationary
    ) -> WSSParticlesLayer {
        var value = WSSParticlesLayer()
        value.count = 96
        value.bandWidth = 28
        value.motion.kind = motion
        value.motion.crossEnabled = source.followsPath && motion != .directed
        value.source = source
        return value
    }

    private func node(_ value: WSSParticlesLayer) -> WSSSceneDocumentV1.Layer {
        .init(content: .particles(value))
    }

    private func path(closed: Bool) -> WSSParticlesLayer.Source {
        let path = WSSMusicNotesPath(
            enabled: true, closed: closed, direction: .forward,
            anchors: [
                .init(
                    position: SIMD2(0.1, 0.5), incoming: SIMD2(0.1, 0.15),
                    outgoing: SIMD2(0.1, 0.85)),
                .init(
                    position: SIMD2(0.9, 0.5), incoming: SIMD2(0.9, 0.85),
                    outgoing: SIMD2(0.9, 0.15)),
            ])
        return .bezier(region: .init(x: 12, y: 12, width: 220, height: 190), path: path)
    }

    private func canvas(_ doc: WSSEditorDocument) async throws -> WSSStaticResources {
        try await WSSStaticCanvasPreparation().prepare(
            doc.canvasModel, handle: doc.project.handle, catalog: doc.state.resourceCatalog)
    }

    private func pixels(_ resources: WSSStaticResources, time: Double = 0) throws -> Data {
        try WSSStaticTests().render(resources, width: 256, height: 256, time: time)
    }

    func testCanvasMatchesProductionTimeZeroForAllSixSources() async throws {
        let cases: [WSSParticlesLayer] = [
            layer(.scene),
            layer(.rectangle(.init(x: 25, y: 35, width: 140, height: 155)), motion: .drift),
            layer(.point(center: SIMD2(100, 40), radius: 25), motion: .directed),
            layer(.line(start: SIMD2(45, 70), end: SIMD2(200, 125), reverse: true), motion: .path),
            layer(path(closed: false), motion: .path),
            layer(path(closed: true), motion: .path),
        ]
        for (index, input) in cases.enumerated() {
            var value = input
            value.distribution = index.isMultiple(of: 2) ? .balanced : .random
            value.appearance.shape = [.soft, .sharp, .star, .mixed][index % 4]
            value.appearance.blend = index.isMultiple(of: 2) ? .sourceOver : .additive
            value.appearance.endColor = .init(red: 0.1, green: 0.4, blue: 1)
            if index == 0 { value.appearance.twinkle = 0 }
            let doc = try await open([node(value)])
            defer { doc.close() }
            XCTAssertEqual(doc.canvasModel.layers, doc.state.workingModel.layers)
            let still = try await canvas(doc)
            let initial = try pixels(still)
            XCTAssertNotNil(still.particles)
            XCTAssertEqual(initial, try pixels(doc.project.resources))
            XCTAssertEqual(initial, try pixels(still))
            XCTAssertGreaterThan(
                Set(initial.enumerated().filter { $0.offset % 4 != 3 }.map(\.element)).count, 1)
            let playback = try pixels(doc.previewResources, time: 0.79)
            if index == 0 {
                XCTAssertEqual(playback, initial)
            } else {
                XCTAssertNotEqual(playback, initial)
            }
            XCTAssertEqual(
                try pixels(still), initial, "Rendering playback must not move the canvas pose")
        }
    }

    func testCanvasCompositionRespectsOrderAndBlends() throws {
        let device = try WSSStaticTests().device()
        let id = WSSAssetID(value: "panel")
        let assets = WSSStaticTests.Assets(values: [id: WSSStaticTests().solid([64, 82, 118, 255])])
        let tint = WSSImageLayer(
            asset: id, transform: .init(center: SIMD2(128, 128), size: SIMD2(256, 256)))
        func picture(_ layers: [WSSSceneLayer]) throws -> Data {
            try pixels(
                WSSStaticResources(
                    scene: WSSScene(width: 256, height: 256, layers: layers), assets: assets,
                    device: device,
                    staticCanvas: true))
        }
        var p = layer(.point(center: SIMD2(128, 128), radius: 0))
        p.count = 1
        p.appearance.size = 32
        p.appearance.opacity = 0.6
        p.appearance.twinkle = 0
        p.appearance.halo = 0
        p.appearance.shape = .sharp
        let image = try picture([.image(tint)])
        XCTAssertEqual(try picture([.particles(p), .image(tint)]), image)
        let over = try picture([.image(tint), .particles(p)])
        XCTAssertNotEqual(over, image)
        p.appearance.blend = .additive
        let add = try picture([.image(tint), .particles(p)])
        XCTAssertNotEqual(add, over)
        XCTAssertEqual(try picture([.particles(p), .image(tint)]), image)
    }

    func testLargeEditorCanvasUpdatesResourcesWithoutRunningPlayback() async throws {
        _ = NSApplication.shared
        let moving = layer(path(closed: true), motion: .path)
        let doc = try await open([node(moving)])
        let scroll = WSSCanvasScrollView(document: doc)
        scroll.frame = CGRect(x: 0, y: 0, width: 600, height: 500)
        defer {
            scroll.shutdown()
            doc.close()
        }
        scroll.update(doc, zoom: 1.5)
        let surface = try XCTUnwrap(scroll.documentView as? WSSStaticCanvasSurface)
        await surface.preparationTask?.value
        let original = try XCTUnwrap(surface.resources)
        let first = try pixels(original)
        let metal = try XCTUnwrap(surface.subviews.compactMap { $0 as? MTKView }.first)
        XCTAssertTrue(metal.isPaused)
        XCTAssertTrue(metal.enableSetNeedsDisplay)
        scroll.update(doc, zoom: 2)
        XCTAssertTrue(surface.resources === original)
        XCTAssertEqual(try pixels(original), first)

        func install(_ value: WSSParticlesLayer) async throws -> WSSStaticResources {
            var model = doc.state.workingModel
            model.layers[0] = node(value)
            try doc.mutate(model, name: "Synthetic canvas change", undo: false)
            scroll.update(doc, zoom: 2)
            await surface.preparationTask?.value
            return try XCTUnwrap(surface.resources)
        }

        var edited = moving
        edited.appearance.color = .init(red: 0.2, green: 0.6, blue: 1)
        let restyled = try await install(edited)
        XCTAssertTrue(
            restyled.particles?.populations.values.first
                === original.particles?.populations.values.first)
        XCTAssertTrue(restyled.particles?.paths[0]?.buffer === original.particles?.paths[0]?.buffer)
        XCTAssertNotEqual(try pixels(restyled), first)
        edited.seed += 1
        let resampled = try await install(edited)
        XCTAssertFalse(
            resampled.particles?.populations.values.first
                === restyled.particles?.populations.values.first)
        XCTAssertTrue(
            resampled.particles?.paths[0]?.buffer === restyled.particles?.paths[0]?.buffer)
        edited.source = path(closed: false)
        let rebuilt = try await install(edited)
        XCTAssertTrue(
            rebuilt.particles?.populations.values.first
                === resampled.particles?.populations.values.first)
        XCTAssertFalse(
            rebuilt.particles?.paths[0]?.buffer === resampled.particles?.paths[0]?.buffer)

        let id = try XCTUnwrap(doc.identity.layers.first?.id)
        try doc.setVisibility(false, layer: id)
        scroll.update(doc, zoom: 2)
        XCTAssertNil(surface.resources?.particles)
        try doc.setVisibility(true, layer: id)
        scroll.update(doc, zoom: 2)
        XCTAssertEqual(try pixels(XCTUnwrap(surface.resources)), try pixels(rebuilt))
        for mode in 0..<2 {
            var inactive = edited
            if mode == 0 { inactive.count = 0 } else { inactive.appearance.opacity = 0 }
            let empty = try await install(inactive)
            XCTAssertNil(empty.particles)
            XCTAssertFalse(empty.isAnimated)
        }
        XCTAssertTrue(metal.isPaused && metal.enableSetNeedsDisplay)

        let another = try await open([
            node(layer(.point(center: SIMD2(100, 100), radius: 20), motion: .drift))
        ])
        defer { another.close() }
        let otherScroll = WSSCanvasScrollView(document: another)
        defer { otherScroll.shutdown() }
        let otherSurface = try XCTUnwrap(otherScroll.documentView as? WSSStaticCanvasSurface)
        await otherSurface.preparationTask?.value
        let other = try XCTUnwrap(otherSurface.resources)
        XCTAssertNotNil(other.particles)
        XCTAssertFalse(other.sharesPreparedResources(with: rebuilt))
        XCTAssertNotEqual(try pixels(other), try pixels(rebuilt))
    }
}
