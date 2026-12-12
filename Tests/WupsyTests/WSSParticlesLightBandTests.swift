import MetalKit
import XCTest

@testable import Wupsy

@MainActor final class WSSParticlesLightBandTests: XCTestCase {
    private let background = SIMD3<Float>(0.038, 0.049, 0.081)
    private let y = 300

    private func layer(profile: WSSParticlesLayer.LightBand.Structure.Profile? = nil)
        -> WSSParticlesLayer
    {
        var layer = WSSParticlesLayer()
        layer.source = .line(start: SIMD2(90, Float(y)), end: SIMD2(870, Float(y)), reverse: false)
        layer.count = 0
        var band = WSSParticlesLayer.LightBand()
        band.enabled = true
        band.thickness = 31
        band.opacity = 0.88
        if let profile {
            var structure = WSSParticlesLayer.LightBand.Structure()
            structure.enabled = true
            structure.profile = profile
            structure.strength = 1
            structure.size = 11
            structure.softness = 0.13
            band.structure = structure
        }
        layer.lightBand = band
        return layer
    }

    private func model(_ layer: WSSParticlesLayer) throws -> WSSSceneDocumentV1 {
        let template = """
            {"format":"wss-scene","version":1,"title":"Light band","canvas":{"width":960,"height":600},
             "background":[0.038,0.049,0.081],"layers":[{"type":"particles","source":{"type":"scene"}}]}
            """
        var result = try WSSSceneDocumentV1.decode(data: Data(template.utf8))
        result.layers = [.init(content: .particles(layer))]
        return result
    }

    private func resources(_ layer: WSSParticlesLayer, device: MTLDevice) throws
        -> WSSStaticResources
    {
        try WSSStaticResources(
            scene: model(layer).scene(), assets: WSSStaticTests.Assets(values: [:]), device: device)
    }

    private func frame(_ resources: WSSStaticResources, time: Double = 0, width: Int = 960) throws
        -> Data
    {
        try WSSStaticTests().render(resources, width: width, height: width * 5 / 8, time: time)
    }

    func testStrictLightBandCodec() throws {
        for style in [layer(), layer(profile: .grain), layer(profile: .porous)] {
            let original = try model(style)
            XCTAssertEqual(try WSSSceneDocumentV1.decode(data: original.encoded()), original)
            XCTAssertFalse(try original.scene().isAnimated)
        }
        let base = try model(layer(profile: .grain)).encoded()
        for (field, value) in [
            ("enabled", "null"), ("structure", "null"), ("structure", "{\"profile\":\"other\"}"),
            ("structure", "{\"size\":1}"), ("structure", "{\"strength\":1.1}"),
            ("structure", "{\"softness\":-1}"), ("structure", "{\"extra\":1}"),
            ("extra", "true"), ("halo", "33"), ("thickness", "0.49"),
        ] {
            var body = try XCTUnwrap(JSONSerialization.jsonObject(with: base) as? [String: Any])
            var nodes = try XCTUnwrap(body["layers"] as? [[String: Any]])
            var band = try XCTUnwrap(nodes[0]["lightBand"] as? [String: Any])
            band[field] = try JSONSerialization.jsonObject(
                with: Data(value.utf8), options: [.fragmentsAllowed])
            nodes[0]["lightBand"] = band
            body["layers"] = nodes
            XCTAssertThrowsError(
                try WSSSceneDocumentV1.decode(data: JSONSerialization.data(withJSONObject: body)),
                field)
        }
        var nonPath = layer()
        nonPath.source = .scene
        XCTAssertThrowsError(try model(nonPath).encoded())
        var invalid = layer(profile: .porous)
        invalid.lightBand?.glow = .infinity
        XCTAssertThrowsError(try model(invalid).encoded())
    }

    func testBandOnlyStructureAndNoTimeDependence() throws {
        let device = try WSSStaticTests().device()
        var style = layer(profile: .porous)
        let porous = try resources(style, device: device)
        XCTAssertFalse(porous.isAnimated)
        XCTAssertTrue(try XCTUnwrap(porous.particles).populations.isEmpty)
        XCTAssertEqual(porous.particles?.bufferBytes, 32)
        XCTAssertNil(porous.particles?.lightBand?.clean)
        XCTAssertNotNil(porous.particles?.lightBand?.structured)
        let source = try frame(porous)
        XCTAssertEqual(try frame(porous, time: 732), source)
        style.lightBand?.halo = 0
        let noHalo = try frame(resources(style, device: device))
        XCTAssertNotEqual(noHalo, source)
        style.lightBand?.structure?.enabled = false
        let smooth = try resources(style, device: device)
        let clean = try frame(smooth)
        XCTAssertNil(smooth.particles?.lightBand?.structured)
        let interior = (160..<800).flatMap { x in
            (290...310).map { ((599 - $0) * 960 + x) * 4 + 2 }
        }
        XCTAssertGreaterThan(
            interior.filter {
                clean[$0] > clean[2] + 30 && source[$0] == source[2] && noHalo[$0] == noHalo[2]
            }.count, 200)
        XCTAssertGreaterThan(
            interior.filter { source[$0] > source[2] && source[$0] < clean[$0] }.count, 100)
        style.lightBand?.structure?.enabled = true
        style.lightBand?.structure?.strength = 0
        XCTAssertEqual(try frame(resources(style, device: device)), clean)
        style.lightBand?.structure?.strength = 1
        style.lightBand?.structure?.profile = .grain
        let grain = try frame(resources(style, device: device))
        XCTAssertNotEqual(grain, clean)
        XCTAssertNotEqual(grain, noHalo)
        style.seed += 1
        XCTAssertNotEqual(try frame(resources(style, device: device)), grain)
    }

    func testSnapshotsSharePathAndParticlesAndReleaseInactiveBand() throws {
        let device = try WSSStaticTests().device()
        var style = layer(profile: .grain)
        style.count = 150
        style.appearance.twinkle = 0
        let first = try resources(style, device: device)
        let firstModel = try model(style)
        style.lightBand?.structure?.profile = .porous
        style.lightBand?.structure?.size = 19
        let secondModel = try model(style)
        let second = try XCTUnwrap(first.updatingTransforms(from: firstModel, to: secondModel))
        XCTAssertTrue(first.particles?.paths[0]?.buffer === second.particles?.paths[0]?.buffer)
        XCTAssertTrue(
            first.particles?.populations.values.first === second.particles?.populations.values.first
        )
        XCTAssertTrue(
            first.particles?.lightBand?.structured === second.particles?.lightBand?.structured)
        XCTAssertNotEqual(try frame(first), try frame(second))
        style.count = 0
        let bandModel = try model(style)
        let band = try XCTUnwrap(second.updatingTransforms(from: secondModel, to: bandModel))
        XCTAssertTrue(try XCTUnwrap(band.particles).populations.isEmpty)
        XCTAssertTrue(second.particles?.paths[0]?.buffer === band.particles?.paths[0]?.buffer)
        style.lightBand?.opacity = 0
        let off = try XCTUnwrap(band.updatingTransforms(from: bandModel, to: model(style)))
        XCTAssertNil(off.particles)
        XCTAssertFalse(off.isAnimated)
    }

    func testBandAndPointOnSameCenterlineAndParticleDrawsLast() throws {
        let device = try WSSStaticTests().device()
        var style = layer()
        style.count = 1
        style.bandWidth = 0
        style.appearance.opacity = 1
        style.appearance.opacityVariation = 0
        style.appearance.twinkle = 0
        style.appearance.halo = 0
        style.appearance.shape = .sharp
        style.appearance.size = 14
        style.appearance.sizeVariation = 0
        style.appearance.colorVariation = 0
        style.appearance.color = .init(red: 0.03, green: 1, blue: 0.04)
        let both = try frame(resources(style, device: device))
        style.lightBand?.enabled = false
        let dots = try frame(resources(style, device: device))
        let step = (599 - y) * 960 * 4
        let greens = stride(from: step + 1, to: step + 960 * 4, by: 4).filter { dots[$0] >= 250 }
        XCTAssertFalse(greens.isEmpty)
        style.lightBand?.enabled = true
        style.count = 0
        let band = try frame(resources(style, device: device))
        for pixel in greens {
            XCTAssertEqual(both[pixel], dots[pixel])
            XCTAssertGreaterThan(band[pixel], band[1])
            XCTAssertLessThan(band[pixel], both[pixel])
        }
    }

    private func foldedLayer() -> WSSParticlesLayer {
        var style = layer(profile: .grain)
        let points: [SIMD2<Double>] = [SIMD2(0.14, 0.28), SIMD2(0.39, 0.76), SIMD2(0.43, 0.27)]
        style.source = .bezier(
            region: .init(x: 0, y: 0, width: 960, height: 600),
            path: .init(
                enabled: true, closed: false, direction: .forward,
                anchors: points.map {
                    .init(position: $0, incoming: $0, outgoing: $0)
                }))
        return style
    }

    func testCorrectionReusedAcrossStylesAndOutputs() throws {
        let device = try WSSStaticTests().device()
        var style = foldedLayer()
        let first = try resources(style, device: device)
        let geometry = try XCTUnwrap(first.particles?.lightBand?.geometries[0])
        let correction = try XCTUnwrap(geometry.correction(pixel: 1))
        XCTAssertEqual(correction.buffer.length, correction.patchCount * 32)
        XCTAssertNotNil(geometry.correction(pixel: 2))
        XCTAssertTrue(geometry.correction(pixel: 1)?.buffer === correction.buffer)
        let baseline = try frame(first)
        XCTAssertEqual(try frame(first, time: 732), baseline)
        let oldModel = try model(style)
        style.lightBand?.structure?.profile = .porous
        style.lightBand?.color.red = 0.25
        let newModel = try model(style)
        let changed = try XCTUnwrap(first.updatingTransforms(from: oldModel, to: newModel))
        XCTAssertTrue(changed.particles?.lightBand?.geometries[0] === geometry)
        XCTAssertNotEqual(try frame(changed), baseline)
        style.lightBand?.halo = 32
        let widerModel = try model(style)
        let wider = try XCTUnwrap(changed.updatingTransforms(from: newModel, to: widerModel))
        XCTAssertFalse(wider.particles?.lightBand?.geometries[0] === geometry)
        XCTAssertTrue(wider.particles?.paths[0]?.buffer === geometry.path.buffer)
        style.lightBand?.enabled = false
        let off = try XCTUnwrap(wider.updatingTransforms(from: widerModel, to: model(style)))
        XCTAssertNil(off.particles)
    }

    func testCanvasAndLiveFramesUseSameBandOnlyResources() async throws {
        let lab = WSSEditorProjectTests()
        try lab.setUpWithError()
        defer { try? lab.tearDownWithError() }
        let item = try lab.native()
        let style = foldedLayer()
        try model(style).encoded().write(to: item.url)
        try JSONEncoder().encode([item]).write(to: lab.root.appendingPathComponent("library.json"))
        let project = try await WSSEditorProjectLoader().load(item)
        let doc = WSSEditorDocument(project: project)
        let scroll = WSSCanvasScrollView(document: doc)
        defer {
            scroll.shutdown()
            doc.close()
        }
        scroll.frame = CGRect(x: 0, y: 0, width: 720, height: 480)
        scroll.update(doc, zoom: 1.5)
        let surface = try XCTUnwrap(scroll.documentView as? WSSStaticCanvasSurface)
        await surface.preparationTask?.value
        let still = try XCTUnwrap(surface.resources)
        let metal = try XCTUnwrap(surface.subviews.compactMap { $0 as? MTKView }.first)
        XCTAssertTrue(metal.isPaused && metal.enableSetNeedsDisplay)
        XCTAssertFalse(still.isAnimated)
        XCTAssertNotNil(still.particles?.lightBand?.geometries[0]?.correction(pixel: 2))
        let initial = try frame(still, width: 480)
        XCTAssertEqual(initial, try frame(doc.previewResources, time: 1.25, width: 480))
        XCTAssertTrue(try XCTUnwrap(still.particles).populations.isEmpty)
    }

    func testCorrectedBandDuringLiveAndDesktopPlayback() async throws {
        guard ProcessInfo.processInfo.environment["WUPSY_REQUIRE_METAL_PRESENTATION"] == "1"
        else { throw XCTSkip("Physical Metal presentation check requires an explicit local run") }
        var style = foldedLayer()
        style.count = 96
        style.motion.kind = .path
        style.motion.speed = 55
        let target = UUID()
        let asset = WSSAssetID(value: "actor")
        style.depth = .init(target: target)
        style.depth?.start = .behind
        style.depth?.changes = [.init(position: 44, side: .inFront)]
        style.perspective = .init()
        style.perspective?.enabled = true
        let image = WSSImageLayer(
            asset: asset, transform: .init(center: SIMD2(480, 300), size: SIMD2(420, 300)),
            depthID: target, animation: .init())
        let device = try WSSStaticTests().device()
        let prepared = try WSSStaticResources(
            scene: WSSScene(width: 960, height: 600, layers: [.particles(style), .image(image)]),
            assets: WSSStaticTests.Assets(values: [asset: WSSStaticTests().solid([0, 0, 190, 160])]
            ),
            device: device)
        XCTAssertTrue(prepared.isAnimated)
        let size = CGSize(width: 480, height: 300)
        for desktop in [false, true] {
            let window = NSWindow(
                contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled],
                backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = PresentationWindows.level
            var presented = false
            let player = WSSStaticPlayer(
                resources: prepared, size: size, scale: 1, maxDimension: 480, fps: 30,
                resolution: .hiDPI, offset: 0.6, projection: .fullCanvas,
                desktopPlayback: desktop, editorFrameStepping: !desktop,
                onFirstFramePresented: { presented = true }, onError: { XCTFail($0) })
            defer {
                player.stop()
                window.close()
            }
            window.contentView = player.view
            window.center()
            window.orderFrontRegardless()
            var times: [Double] = []
            player.onFrameEncoded = { time, _, _ in
                if times.count < 4 { times.append(time) }
            }
            if !desktop { player.setEditorSurfaceAvailable(true) }
            player.play()
            let deadline = ContinuousClock.now + .seconds(4)
            while ContinuousClock.now < deadline, !presented || times.count < 4 {
                PresentationWindows.processEvents()
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertTrue(presented, "desktopPlayback=\(desktop)")
            XCTAssertGreaterThan(times.last ?? 0, times.first ?? 0)
        }
    }

    func testLocalBandFixturesAndExportsWhenRequested() throws {
        guard let directory = ProcessInfo.processInfo.environment["WUPSY_PRT3B_FIXTURES"] else {
            throw XCTSkip("No local light-band comparison folder requested")
        }
        let root = URL(fileURLWithPath: directory, isDirectory: true)
        let scenes = root.appendingPathComponent("scenes", isDirectory: true)
        let device = try WSSStaticTests().device()
        for folder in try FileManager.default.contentsOfDirectory(
            at: scenes, includingPropertiesForKeys: nil
        ).sorted(by: { $0.path < $1.path }) {
            let manifest = folder.appendingPathComponent("scene.wss.json")
            let document = try WSSSceneDocumentV1.decode(data: Data(contentsOf: manifest))
            let r = try WSSStaticResources(
                scene: document.scene(), assets: document.assetSource(root: folder), device: device)
            let geometries = r.particles?.lightBand?.geometries.values.map { $0 } ?? []
            let corrections = geometries.compactMap { $0.correction(pixel: 1) }
            let groups = corrections.reduce(0) { $0 + $1.patchCount }
            let payload = corrections.reduce(0) { $0 + $1.buffer.length }
            let allocated = corrections.reduce(0) { $0 + $1.buffer.allocatedSize }
            let draws =
                geometries.count - corrections.count + corrections.reduce(0) { $0 + $1.drawCount }
            print(
                "PRT3b.3 \(folder.lastPathComponent): \(groups) groups, \(payload) B payload, "
                    + "\(allocated) B allocated, \(draws) band draws")
            for width in [240, 480, 960, 1920] {
                let pixels = try frame(r, time: 1.25, width: width)
                if folder.lastPathComponent != "hidden" {
                    XCTAssertTrue(
                        stride(from: 0, to: pixels.count, by: 4).contains { offset in
                            pixels[offset] != pixels[0] || pixels[offset + 1] != pixels[1]
                                || pixels[offset + 2] != pixels[2]
                        }, "\(folder.lastPathComponent) at \(width) px")
                } else {
                    XCTAssertNil(r.particles)
                }
                if width == 960 {
                    try pixels.write(
                        to: root.appendingPathComponent(folder.lastPathComponent + ".bgra"))
                }
            }
        }
    }
}
