import MetalKit
import XCTest

@testable import Wupsy

@MainActor final class WSSParticlesDepthPerspectiveTests: XCTestCase {
    private let staticTests = WSSStaticTests()
    private let target = UUID()
    private let imageAsset = WSSAssetID(value: "actor")
    private let background = SIMD3<Float>(0.038, 0.049, 0.081)

    private func bandLine() -> WSSParticlesLayer {
        var layer = WSSParticlesLayer()
        layer.source = .line(start: SIMD2(120, 300), end: SIMD2(840, 300), reverse: false)
        layer.count = 0
        layer.lightBand = .init()
        layer.lightBand?.enabled = true
        layer.lightBand?.thickness = 22
        layer.lightBand?.opacity = 0.74
        layer.lightBand?.halo = 16
        return layer
    }

    private func depth() -> WSSMusicNotesDepth {
        var depth = WSSMusicNotesDepth(target: target)
        depth.start = .behind
        depth.changes = [
            .init(position: 28, side: .inFront), .init(position: 60, side: .behind),
            .init(position: 82, side: .inFront),
        ]
        return depth
    }

    private func perspective(_ start: Float = 50, _ end: Float = 155) -> WSSPathPerspective {
        var p = WSSPathPerspective()
        p.enabled = true
        p.start = start
        p.end = end
        return p
    }

    private func image(rotation: WSSImageRotation? = nil) -> WSSImageLayer {
        WSSImageLayer(
            asset: imageAsset, transform: .init(center: SIMD2(480, 300), size: SIMD2(960, 600)),
            depthID: target, animation: rotation)
    }

    private func resources(
        _ layers: [WSSSceneLayer], device: MTLDevice, texture: WSSImageAsset? = nil
    )
        throws -> WSSStaticResources
    {
        try WSSStaticResources(
            scene: WSSScene(width: 960, height: 600, background: background, layers: layers),
            assets: WSSStaticTests.Assets(values: [
                imageAsset: texture ?? staticTests.solid([0, 0, 255, 0])
            ]),
            device: device)
    }

    private func frame(
        _ layers: [WSSSceneLayer], device: MTLDevice, texture: WSSImageAsset? = nil,
        time: Double = 0
    ) throws -> Data {
        try staticTests.render(
            resources(layers, device: device, texture: texture), width: 960,
            height: 600, time: time)
    }

    private func red(_ image: Data, _ x: Int, _ y: Int) -> Int {
        Int(image[((599 - y) * 960 + x) * 4 + 2])
    }

    private func model(_ layer: WSSParticlesLayer) throws -> WSSSceneDocumentV1 {
        let template = """
            {"format":"wss-scene","version":1,"title":"Particle depth","canvas":{"width":960,"height":600},
             "layers":[{"type":"particles","source":{"type":"scene"}}]}
            """
        var document = try WSSSceneDocumentV1.decode(data: Data(template.utf8))
        document.layers = [.init(content: .particles(layer))]
        return document
    }

    func testStrictModelAndNeutralClosedPath() throws {
        var layer = bandLine()
        layer.depth = depth()
        layer.perspective = perspective(10, 200)
        let document = try model(layer)
        let bytes = try document.encoded()
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: bytes), document)
        for (key, value) in [
            ("depth", "null"), ("perspective", "null"),
            ("perspective", #"{"enabled":false,"start":9,"end":100}"#),
            ("perspective", #"{"enabled":true,"start":100,"end":201}"#),
            ("depth", #"{"enabled":true,"target":"bad","start":"behind","changes":[]}"#),
        ] {
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            var layers = try XCTUnwrap(json["layers"] as? [[String: Any]])
            layers[0][key] = try JSONSerialization.jsonObject(
                with: Data(value.utf8), options: [.fragmentsAllowed])
            json["layers"] = layers
            XCTAssertThrowsError(
                try WSSSceneDocumentV1.decode(data: JSONSerialization.data(withJSONObject: json)))
        }
        let staffKey = String(decoding: bytes, as: UTF8.self)
            .replacingOccurrences(of: "\"changes\"", with: "\"includesStaff\":null,\"changes\"")
        XCTAssertThrowsError(try WSSSceneDocumentV1.decode(data: Data(staffKey.utf8)))
        layer.depth?.changes.append(.init(position: 15, side: .inFront))
        XCTAssertThrowsError(try layer.validate())
        layer.depth = depth()
        layer.source = .scene
        layer.lightBand = nil
        XCTAssertThrowsError(try layer.validate())
        layer.source = .bezier(
            region: .init(x: 0, y: 0, width: 960, height: 600),
            path: WSSMusicNotesPath.EditorTemplate.ellipsePath.makePath(direction: .forward))
        XCTAssertEqual(layer.perspectiveFactors, SIMD2(repeating: 1))
        XCTAssertNoThrow(try layer.validate())
    }

    func testPerspectiveBandCoreHaloAndStructureStayAtTheGeometricEnds() throws {
        let gpu = try staticTests.device()
        var layer = bandLine()
        let original = try frame([.particles(layer)], device: gpu)
        layer.perspective = perspective(100, 100)
        XCTAssertEqual(try frame([.particles(layer)], device: gpu), original)
        layer.perspective = perspective()
        XCTAssertFalse(layer.isAnimated)
        let tapered = try frame([.particles(layer)], device: gpu)
        func width(_ x: Int, threshold: Int) -> Int {
            (260...340).filter { red(tapered, x, $0) > threshold }.count
        }
        XCTAssertGreaterThan(width(765, threshold: 100), width(195, threshold: 100) * 2)
        XCTAssertGreaterThan(width(765, threshold: 13), width(195, threshold: 13) * 2)
        for profile in [WSSParticlesLayer.LightBand.Structure.Profile.grain, .porous] {
            var structure = WSSParticlesLayer.LightBand.Structure()
            structure.enabled = true
            structure.profile = profile
            structure.strength = 1
            layer.lightBand?.structure = structure
            let forward = try frame([.particles(layer)], device: gpu)
            XCTAssertNotEqual(forward, tapered)
            layer.source = .line(start: SIMD2(120, 300), end: SIMD2(840, 300), reverse: true)
            XCTAssertEqual(try frame([.particles(layer)], device: gpu, time: 23), forward)
            layer.source = .line(start: SIMD2(120, 300), end: SIMD2(840, 300), reverse: false)
        }
    }

    func testPartiallyTransparentTargetAndExactEdgeOnRotation() throws {
        let gpu = try staticTests.device()
        var layer = bandLine()
        layer.perspective = perspective()
        layer.depth = depth()
        let unobscured = try frame([.particles(layer)], device: gpu)

        // Four vertical texel bands: transparent, partial, opaque, transparent.
        let row: [UInt8] = [
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 255, 128, 0, 0, 255, 128,
            0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 0, 0, 0, 0, 0, 0,
        ]
        var lower = row
        lower[6 * 4 + 3] = 220
        let texture = WSSImageAsset(width: 8, height: 2, payload: .rgba8(Data(row + lower)))
        let withTarget = try frame(
            [.particles(layer), .image(image())], device: gpu, texture: texture)
        var noDepth = layer
        noDepth.depth = nil
        let front = try frame(
            [.image(image()), .particles(noDepth)], device: gpu, texture: texture)
        XCTAssertEqual(red(withTarget, 165, 300), red(unobscured, 165, 300))
        XCTAssertEqual(red(withTarget, 410, 300), red(front, 410, 300))
        XCTAssertLessThan(red(withTarget, 630, 300), red(unobscured, 630, 300) / 2)
        let partial = staticTests.solid([0, 0, 255, 128])
        let half = try frame([.particles(layer), .image(image())], device: gpu, texture: partial)
        let halfFront = try frame(
            [.image(image()), .particles(noDepth)], device: gpu, texture: partial)
        XCTAssertEqual(
            Double(red(half, 205, 300)), Double(red(unobscured, 205, 300)) / 2, accuracy: 2)
        XCTAssertEqual(red(half, 430, 300), red(halfFront, 430, 300))

        for axis in WSSImageRotation.Axis.allCases {
            var rotation = WSSImageRotation()
            rotation.axis = axis
            let nodes: [WSSSceneLayer] = [.particles(layer), .image(image(rotation: rotation))]
            XCTAssertEqual(try frame(nodes, device: gpu, texture: texture), withTarget)
            let quarter = try frame(nodes, device: gpu, texture: texture, time: 2)
            if axis != .z {
                XCTAssertEqual(quarter, unobscured)
            } else {
                XCTAssertNotEqual(quarter, withTarget)
            }
            let back = try frame(nodes, device: gpu, texture: texture, time: 4)
            XCTAssertNotEqual(back, withTarget)
        }

        for blend in [WSSParticlesLayer.Blend.sourceOver, .additive] {
            layer.appearance.blend = blend
            layer.appearance.twinkle = 0
            layer.count = 72
            layer.bandWidth = 19
            layer.lightBand = nil
            let plain = try frame([.particles(layer)], device: gpu)
            let split = try frame([.particles(layer), .image(image())], device: gpu)
            let changed = stride(from: 0, to: plain.count, by: 4).filter { offset in
                plain[offset..<offset + 4] != split[offset..<offset + 4]
            }.count
            print("Transparent image, \(blend.rawValue): \(changed) reordered pixels")
            XCTAssertLessThan(changed, 1000)
            var tiny = layer
            tiny.bandWidth = 0
            tiny.appearance.size = 0.5
            tiny.appearance.halo = 0
            XCTAssertEqual(
                try frame([.particles(tiny), .image(image())], device: gpu),
                try frame([.particles(tiny)], device: gpu))
            let routed = try frame(
                [.particles(layer), .image(image())], device: gpu, texture: texture)
            XCTAssertNotEqual(routed, plain)
            var hidden = image()
            hidden.visible = false
            XCTAssertEqual(
                try frame([.particles(layer), .image(hidden)], device: gpu, texture: texture), plain
            )
            hidden.visible = true
            hidden.opacity = 0
            hidden.composition = .replace
            XCTAssertEqual(
                try frame([.particles(layer), .image(hidden)], device: gpu, texture: texture), plain
            )
        }
    }

    func testCorrectedBandDepthMarksDoNotRestartTheStructure() throws {
        let device = try staticTests.device()
        var layer = bandLine()
        let pts: [SIMD2<Double>] = [[0.10, 0.21], [0.39, 0.76], [0.44, 0.33], [0.73, 0.61]]
        layer.source = .bezier(
            region: .init(x: 0, y: 0, width: 960, height: 600),
            path: .init(
                enabled: true, closed: false, direction: .forward,
                anchors: pts.map {
                    .init(position: $0, incoming: $0, outgoing: $0)
                }))
        layer.lightBand?.thickness = 32
        layer.lightBand?.halo = 22
        layer.depth = depth()
        layer.perspective = perspective(130, 54)
        for profile in [WSSParticlesLayer.LightBand.Structure.Profile.grain, .porous] {
            var structure = WSSParticlesLayer.LightBand.Structure()
            structure.enabled = true
            structure.profile = profile
            layer.lightBand?.structure = structure
            let corrected = try resources([.particles(layer), .image(image())], device: device)
            let buffer = try XCTUnwrap(
                corrected.particles?.lightBand?.geometries[0]?.correction(pixel: 1))
            XCTAssertGreaterThan(buffer.patchCount, 0)
            let stations = try XCTUnwrap(corrected.particles?.paths[0]).segments
            let groups = buffer.buffer.contents().bindMemory(
                to: WSSParticlesLightBandGeometry.Patch.self,
                capacity: buffer.patchCount)
            let mark = 50 * Float(groups[0].span.x + groups[0].span.y) / Float(stations)
            layer.depth?.changes = [.init(position: mark, side: .inFront)]
            let control = try frame([.particles(layer)], device: device)
            let routed = try frame([.particles(layer), .image(image())], device: device)
            XCTAssertEqual(routed, control)
        }
    }

    func testPerspectiveScalesParticleSpreadWithoutReversingTheGeometry() throws {
        let device = try staticTests.device()
        var layer = bandLine()
        layer.lightBand = nil
        layer.count = 170
        layer.bandWidth = 100
        layer.appearance.shape = .sharp
        layer.appearance.twinkle = 0
        layer.appearance.sizeVariation = 0
        layer.appearance.opacityVariation = 0
        layer.appearance.halo = 12
        layer.perspective = perspective(40, 170)
        layer.motion.kind = .path
        layer.motion.crossEnabled = true
        let first = try frame([.particles(layer)], device: device)
        func reach(_ x: Range<Int>) -> Int {
            (170...430).filter { y in x.contains { red(first, $0, y) > 18 } }.count
        }
        XCTAssertGreaterThan(reach(675..<790), reach(170..<285) * 2)
        layer.source = .line(start: SIMD2(120, 300), end: SIMD2(840, 300), reverse: true)
        XCTAssertEqual(try frame([.particles(layer)], device: device), first)
        XCTAssertNotEqual(try frame([.particles(layer)], device: device, time: 1), first)
        layer.perspective = perspective(100, 100)
        let previous = try model(layer)
        var neutral = try resources([.particles(layer)], device: device)
        let stations = neutral.particles?.paths[0]?.buffer
        layer.perspective = perspective(170, 45)
        // The prepared path is independent of perspective and the population of depth.
        neutral = try XCTUnwrap(neutral.updatingTransforms(from: previous, to: model(layer)))
        XCTAssertTrue(neutral.particles?.paths[0]?.buffer === stations)
    }

    func testClosedIndependentCrossingBranchesCanHaveDifferentDepth() throws {
        let device = try staticTests.device()
        var layer = bandLine()
        let pts: [SIMD2<Double>] = [[0.18, 0.18], [0.82, 0.82], [0.18, 0.82], [0.82, 0.18]]
        layer.source = .bezier(
            region: .init(x: 0, y: 0, width: 960, height: 600),
            path: .init(
                enabled: true, closed: true, direction: .forward,
                anchors: pts.map {
                    .init(position: $0, incoming: $0, outgoing: $0)
                }))
        layer.lightBand?.opacity = 0.5
        layer.lightBand?.halo = 0
        layer.lightBand?.thickness = 16
        layer.depth = depth()
        layer.depth?.changes = [.init(position: 50, side: .inFront)]
        layer.perspective = perspective(180, 10)
        let clear = try frame([.particles(layer)], device: device)
        let blue = staticTests.solid([0, 0, 255, 255])
        let routed = try frame([.particles(layer), .image(image())], device: device, texture: blue)
        XCTAssertGreaterThan(red(clear, 480, 300), 180)
        XCTAssertEqual(Double(red(routed, 480, 300)), 128, accuracy: 3)
        layer.perspective = nil
        XCTAssertEqual(try frame([.particles(layer)], device: device), clear)
    }

    func testSyntheticLibraryAndLocalExportsWhenRequested() throws {
        guard let directory = ProcessInfo.processInfo.environment["WUPSY_PRT3D_FIXTURES"] else {
            throw XCTSkip("No local perspective and depth fixtures requested")
        }
        let root = URL(fileURLWithPath: directory, isDirectory: true)
        let scenes = root.appendingPathComponent("scenes", isDirectory: true)
        let device = try staticTests.device()
        for folder in try FileManager.default.contentsOfDirectory(
            at: scenes, includingPropertiesForKeys: nil)
        {
            let model = try WSSSceneDocumentV1.decode(
                data: Data(contentsOf: folder.appendingPathComponent("scene.wss.json")))
            let assets = try model.assetSource(root: folder)
            let prepared = try WSSStaticResources(
                scene: model.scene(), assets: assets, device: device)
            let staticModel = WSSStaticComposition.model(model)
            let canvas = try WSSStaticResources(
                scene: WSSStaticComposition.scene(staticModel), assets: assets, device: device,
                staticCanvas: true)
            XCTAssertNotNil(canvas.particles)
            XCTAssertNotNil(prepared.particles)
            let key = folder.lastPathComponent
            if ["kink", "heart", "crossing", "fallback"].contains(key) {
                let plan = WSSMusicNotesDepth.plan(for: prepared.scene)
                for (index, node) in prepared.scene.layers.enumerated() {
                    guard case .particles(let layer) = node else { continue }
                    let patch = prepared.particles?.lightBand?.geometries[index]?.correction(
                        pixel: 1)
                    let depthPasses =
                        plan.values.joined().contains(index)
                            && layer.depth?.usesBothSides == true ? 2 : 1
                    let bandDraws =
                        (patch?.drawCount ?? (layer.showsLightBand ? 1 : 0)) * depthPasses
                    let particleDraws = (layer.isEffective ? 1 : 0) * depthPasses
                    print(
                        "PRT3d \(key): \(patch?.patchCount ?? 0) patches, "
                            + "\(patch?.buffer.length ?? 0) payload / \(patch?.buffer.allocatedSize ?? 0) allocated bytes; "
                            + "\(bandDraws) band draws, \(particleDraws) particle draws at time zero"
                    )
                }
            }
            let time = key == "reference-clean" ? 1.25 : 0
            let base = try staticTests.render(prepared, width: 960, height: 600, time: time)
            try base.write(to: root.appendingPathComponent(key + ".bgra"))
            if key.hasPrefix("heart-") {
                let unrotatedCanvas = try staticTests.render(canvas, width: 960, height: 600)
                XCTAssertEqual(base, unrotatedCanvas)
                let quarter = try staticTests.render(prepared, width: 960, height: 600, time: 2)
                let back = try staticTests.render(prepared, width: 960, height: 600, time: 4)
                XCTAssertNotEqual(quarter, base)
                XCTAssertNotEqual(back, base)
                try quarter.write(to: root.appendingPathComponent(key + "-quarter.bgra"))
                try back.write(to: root.appendingPathComponent(key + "-back.bgra"))
            }
        }
    }

    func testEditorDepthTargetDragUndoAndStretch() async throws {
        let fixture = WSSEditorWorkspaceTests()
        try await fixture.setUp()
        addTeardownBlock { @MainActor in try await fixture.tearDown() }
        let project = try XCTUnwrap(fixture.project)
        let storage = fixture.helper.root.appendingPathComponent("library.json")
        try JSONEncoder().encode([project.handle.wallpaper]).write(to: storage)
        let store = ManagedWallpaperStore(storage: storage)
        let doc = WSSEditorDocument(
            project: project,
            save: { snapshot in
                try await store.commitWSSManifest(
                    WSSManifestSaveValidator().prepare(snapshot, handle: project.handle))
            })
        defer { doc.close() }
        let image = doc.identity.layers[1].id
        try doc.addParticles(seed: 6)
        let id = try XCTUnwrap(doc.selection?.layer)
        try doc.changeParticlesSource(id, to: .line)
        try doc.setDepthTarget(image, for: id)
        try doc.addDepthChange(at: 35, layer: id)
        try doc.addDepthChange(at: 65, layer: id)
        XCTAssertNotNil(doc.particleLineDepthGuide(id))
        XCTAssertEqual(doc.pathDepthGuide(id)?.sides.count, 3)
        let canvas = WSSCanvasScrollView(document: doc)
        defer { canvas.shutdown() }
        canvas.frame = CGRect(x: 0, y: 0, width: 720, height: 480)
        canvas.update(doc, zoom: 1.5)
        let surface = try XCTUnwrap(canvas.documentView as? WSSStaticCanvasSurface)
        let overlay = surface.musicNotesPathOverlay
        let guide = try XCTUnwrap(overlay.path)
        let line = try XCTUnwrap(overlay.polyline(guide))
        let mark = line.point(at: 0.35)
        XCTAssertEqual(canvas.depthMarkHit(at: mark)?.index, 0)
        XCTAssertNotNil(canvas.depthMenu(at: mark))
        XCTAssertTrue(doc.beginDepthDrag(0, layer: id))
        doc.dragDepthChange(to: 98)
        XCTAssertLessThan(doc.pathDepth(id)?.changes[0].position ?? 100, 65)
        XCTAssertTrue(doc.finishDepthDrag())
        doc.undoManager.undo()
        XCTAssertEqual(doc.pathDepth(id)?.changes[0].position, 35)
        doc.undoManager.redo()
        XCTAssertGreaterThan(doc.pathDepth(id)?.changes[0].position ?? 0, 35)
        try doc.changeParticlesSource(id, to: .openPath)
        let before = try XCTUnwrap(doc.pathDepth(id))
        try doc.transformPath(.scale(x: 1.4, y: 0.66), layer: id)
        XCTAssertNotEqual(doc.pathDepth(id)?.changes, before.changes)
        doc.undoManager.undo()
        XCTAssertEqual(doc.pathDepth(id), before)
        try doc.changeParticlesSource(id, to: .point)
        XCTAssertNil(doc.pathDepth(id))
        doc.undoManager.undo()
        XCTAssertEqual(doc.pathDepth(id), before)
        doc.beginPathDrawing(id, extending: true)
        doc.choosePathDrawingEnd(atStart: false)
        _ = doc.pathDrawing?.add(SIMD2(860, 460))
        XCTAssertTrue(doc.finishPathDrawing())
        let extended = try XCTUnwrap(doc.pathDepth(id))
        XCTAssertLessThan(extended.changes[0].position, before.changes[0].position)
        doc.undoManager.undo()
        XCTAssertEqual(doc.pathDepth(id), before)
        doc.undoManager.redo()
        XCTAssertEqual(doc.pathDepth(id), extended)
        let model = doc.state.workingModel
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(project.handle.wallpaper)
        XCTAssertEqual(reopened.document, model)
    }
}
