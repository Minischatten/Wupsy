import Metal
import XCTest

@testable import Wupsy

final class WSSParticlesTests: XCTestCase {
    private let background = SIMD3<Float>(0.038, 0.049, 0.081)

    private func document(_ fields: String) throws -> WSSSceneDocumentV1 {
        try WSSSceneDocumentV1.decode(
            data: Data(
                """
                {"format":"wss-scene","version":1,"title":"Particles",
                 "canvas":{"width":960,"height":600},"background":[0.038,0.049,0.081],
                 "layers":[{"type":"particles","source":{"type":"scene"}\(fields)}]}
                """.utf8))
    }

    private func render(_ resources: WSSStaticResources, _ time: Double = 0, width: Int = 480)
        throws -> Data
    {
        try WSSStormLightingRenderTests().render(
            resources, time: time, width: width, height: width * 5 / 8
        ).0
    }

    private func resources(_ layers: [WSSSceneLayer], device: MTLDevice) throws
        -> WSSStaticResources
    {
        try WSSStaticResources(
            scene: WSSScene(width: 960, height: 600, background: background, layers: layers),
            assets: WSSStaticTests.Assets(values: [:]), device: device)
    }

    private func path(_ closed: Bool, reverse: Bool = false) -> WSSParticlesLayer.Source {
        let start = SIMD2<Double>(0.1, 0.5)
        let end = SIMD2<Double>(0.9, 0.5)
        let anchors: [WSSMusicNotesPath.Anchor] = [
            .init(position: start, incoming: SIMD2(0.1, 0.15), outgoing: SIMD2(0.1, 0.85)),
            .init(position: end, incoming: SIMD2(0.9, 0.85), outgoing: SIMD2(0.9, 0.15)),
        ]
        return .bezier(
            region: .init(x: 120, y: 80, width: 720, height: 440),
            path: .init(
                enabled: true, closed: closed, direction: reverse ? .reverse : .forward,
                anchors: anchors))
    }

    func testStrictCodecDefaultsAndLimits() throws {
        let original = try document("")
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: original.encoded()), original)
        guard case .particles(let defaults) = original.layers[0].content else {
            return XCTFail("Missing particles")
        }
        XCTAssertEqual(defaults, WSSParticlesLayer())
        let custom = try document(
            """
            ,"count":0,"seed":4294967295,"motion":{"kind":"drift","driftRadius":16},
            "appearance":{"blend":"additive","shape":"sharp","opacity":0}
            """)
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: custom.encoded()), custom)
        XCTAssertFalse(try custom.scene().isAnimated)
        for fields in [
            ",\"count\":1025", ",\"seed\":-1", ",\"seed\":null", ",\"visible\":null",
            ",\"motion\":{\"kind\":\"path\"}", ",\"motion\":{\"crossEnabled\":true}",
            ",\"appearance\":{\"size\":33}",
            ",\"appearance\":{\"color\":{\"red\":1,\"green\":1,\"blue\":2}}",
            ",\"appearance\":{\"endColor\":null}", ",\"appearance\":{\"extra\":0}",
            ",\"appearance\":{\"halo\":1e999}", ",\"extra\":false",
            ",\"depth\":null", ",\"perspective\":{\"enabled\":false,\"start\":100,\"end\":100}",
            ",\"lightBand\":{\"enabled\":false}",
        ] {
            XCTAssertThrowsError(try document(fields).scene(), fields)
        }
        var invalid = defaults
        invalid.source = .line(start: .zero, end: .zero, reverse: false)
        XCTAssertThrowsError(try invalid.validate())
        invalid.source = .point(center: SIMD2(.nan, 2), radius: 1)
        XCTAssertThrowsError(try invalid.validate())
        invalid.source = path(true)
        invalid.motion.kind = .directed
        XCTAssertThrowsError(try invalid.validate())
        var large = defaults
        large.count = 1_024
        large.appearance.size = 32
        large.appearance.sizeVariation = 0.9
        large.appearance.halo = 48
        XCTAssertThrowsError(
            try WSSScene(width: 960, height: 600, layers: [.particles(large), .particles(large)])
                .validate())
        var small = defaults
        small.count = 1_024
        XCTAssertThrowsError(
            try WSSScene(
                width: 960, height: 600, layers: Array(repeating: .particles(small), count: 5)
            ).validate())
        small.count = 0
        XCTAssertThrowsError(
            try WSSScene(
                width: 960, height: 600, layers: Array(repeating: .particles(small), count: 9)
            ).validate())
    }

    func testGPUAllSourcesMovementsAndShapes() throws {
        let device = try WSSStaticTests().device()
        let sources: [(WSSParticlesLayer.Source, WSSParticlesLayer.Movement)] = [
            (.scene, .drift),
            (.rectangle(.init(x: 160, y: 160, width: 480, height: 280)), .directed),
            (.point(center: SIMD2(460, 160), radius: 36), .directed),
            (.line(start: SIMD2(180, 300), end: SIMD2(780, 300), reverse: false), .path),
            (path(false), .path), (path(true), .path),
        ]
        let reference = try render(resources([.particles(.init(visible: false))], device: device))
        for (index, entry) in sources.enumerated() {
            var layer = WSSParticlesLayer()
            layer.source = entry.0
            layer.motion.kind = entry.1
            layer.motion.crossEnabled = index >= 3
            layer.distribution = index.isMultiple(of: 2) ? .balanced : .random
            layer.appearance.shape = [.soft, .sharp, .star, .mixed][index % 4]
            layer.appearance.blend = index.isMultiple(of: 2) ? .sourceOver : .additive
            layer.appearance.twinkle = 0
            let snapshot = try resources([.particles(layer)], device: device)
            XCTAssertTrue(snapshot.isAnimated)
            let first = try render(snapshot)
            XCTAssertNotEqual(first, reference)
            XCTAssertNotEqual(try render(snapshot, 0.6), first)
            XCTAssertEqual(try render(snapshot), first)
            XCTAssertEqual(snapshot.particles?.paths.isEmpty, !layer.source.followsPath)
        }
    }

    func testGPULongTimeSeamReverseAndInactiveSnapshots() throws {
        let device = try WSSStaticTests().device()
        var layer = WSSParticlesLayer()
        layer.count = 1
        layer.source = .line(start: SIMD2(220, 300), end: SIMD2(732, 300), reverse: false)
        layer.bandWidth = 0
        layer.motion.kind = .path
        layer.motion.speed = 64
        layer.appearance.twinkle = 0
        layer.appearance.halo = 0
        let moving = try resources([.particles(layer)], device: device)
        XCTAssertEqual(try render(moving, 0.25), try render(moving, 8_000_000.25))
        let initial = try render(moving)
        let phase = Double(
            WSSParticlesRenderer.Instance.prepare(count: 1, seed: layer.seed)[0].placement.w)
        let ending = (1 - phase) * 8
        var zero = layer
        zero.count = 0
        let nothing = try resources([.particles(zero)], device: device)
        XCTAssertNil(nothing.particles)
        XCTAssertFalse(nothing.isAnimated)
        XCTAssertEqual(try render(moving, ending), try render(nothing))
        layer.source = .line(start: SIMD2(220, 300), end: SIMD2(732, 300), reverse: true)
        let reverse = try resources([.particles(layer)], device: device)
        XCTAssertEqual(try render(reverse), initial)
        XCTAssertNotEqual(try render(reverse, 0.25), try render(moving, 0.25))
        layer.source = path(true)
        let loop = try resources([.particles(layer)], device: device)
        let period = try XCTUnwrap(loop.particles?.paths[0]).length / Double(layer.motion.speed)
        XCTAssertEqual(try render(loop, period), try render(loop))
        layer.motion.speed = 0
        let frozen = try resources([.particles(layer)], device: device)
        XCTAssertFalse(frozen.isAnimated)
        XCTAssertEqual(try render(frozen, 50), try render(frozen))
        layer.appearance.opacity = 0
        let clear = try resources([.particles(layer)], device: device)
        XCTAssertNil(clear.particles)
        XCTAssertEqual(try render(clear), try render(nothing))
        XCTAssertNil(try resources([.particles(.init(visible: false))], device: device).particles)
    }

    func testPlaybackClockAndFrameStepsDriveSameGPUFrame() throws {
        let device = try WSSStaticTests().device()
        let snapshot = try resources([.particles(WSSParticlesLayer())], device: device)
        var clock = WSSPlaybackClock()
        clock.play(now: 10)
        clock.stop(now: 11)
        let paused = try render(snapshot, clock.time(now: 200))
        XCTAssertEqual(paused, try render(snapshot, 1))
        var steps = WSSPreviewFramePosition(anchor: clock.time(now: 200))
        let next = steps.step(.forward, fps: 60)
        XCTAssertNotEqual(try render(snapshot, next), paused)
        let previous = steps.step(.backward, fps: 60)
        XCTAssertEqual(try render(snapshot, previous), paused)
        clock.freeze(at: next)
        clock.play(now: 200)
        XCTAssertEqual(try render(snapshot, clock.time(now: 201)), try render(snapshot, next + 1))
    }

    func testStyleSnapshotsReusePopulationAndPath() throws {
        let device = try WSSStaticTests().device()
        var layer = WSSParticlesLayer()
        layer.source = path(false)
        layer.count = 1
        layer.appearance.twinkle = 0
        layer.appearance.halo = 0
        layer.appearance.shape = .sharp
        layer.appearance.size = 21
        layer.appearance.colorVariation = 0
        layer.appearance.color = .init(red: 1, green: 0.17, blue: 0.08)
        var model = try document("")
        model.layers[0].content = .particles(layer)
        let a = try resources(model.scene().layers, device: device)
        layer.appearance.color = .init(red: 1, green: 0.80, blue: 1)
        var edited = model
        edited.layers[0].content = .particles(layer)
        let b = try XCTUnwrap(a.updatingTransforms(from: model, to: edited))
        XCTAssertTrue(
            a.particles?.populations.values.first === b.particles?.populations.values.first)
        XCTAssertTrue(a.particles?.paths[0]?.buffer === b.particles?.paths[0]?.buffer)
        let first = try render(a)
        let second = try render(b)
        XCTAssertNotEqual(first, second)
        let red = stride(from: 2, to: first.count, by: 4)
        XCTAssertTrue(red.contains { first[$0] > first[2] })
        XCTAssertTrue(red.allSatisfy { first[$0] == second[$0] })
        layer.count = 0
        let empty = WSSSceneDocumentV1.Layer(content: .particles(layer))
        var removed = edited
        removed.layers[0] = empty
        XCTAssertNil(try XCTUnwrap(b.updatingTransforms(from: edited, to: removed)).particles)
    }

    func testExportLocalPrototypeComparisonsWhenRequested() throws {
        guard let directory = ProcessInfo.processInfo.environment["WUPSY_PRT3A_COMPARISON"] else {
            throw XCTSkip("No local prototype comparison directory requested")
        }
        let root = URL(fileURLWithPath: directory, isDirectory: true)
        let device = try WSSStaticTests().device()
        for name in ["fireflies", "decor", "energy"] {
            let directory = root.appendingPathComponent("scenes/\(name)")
            let model = try WSSSceneDocumentV1.decode(
                data: Data(contentsOf: directory.appendingPathComponent("scene.wss.json")))
            let snapshot = try resources(model.scene().layers, device: device)
            let particles = try XCTUnwrap(snapshot.particles)
            let buffers = Array(particles.populations.values) + particles.paths.values.map(\.buffer)
            print(
                "PRT3a \(name): \(particles.bufferBytes) B payload, \(buffers.reduce(0) { $0 + $1.allocatedSize }) B allocated"
            )
            try render(snapshot, 1.25, width: 960).write(
                to: root.appendingPathComponent("\(name).bgra"))
        }
    }
}
