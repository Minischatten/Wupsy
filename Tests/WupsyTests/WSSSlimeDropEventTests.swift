import XCTest
import simd

@testable import Wupsy

/// The shared falling drop events of phase 5.3 A, checked against what the
/// renderers draw.
final class WSSSlimeDropEventTests: XCTestCase {
    private typealias Sources = WSSSlimeDropSources
    private typealias Configuration = WSSSlimeConfiguration

    private static let canvas = SIMD2<Float>(1280, 720)

    private func scene(_ layers: [WSSSlimeLayer]) -> WSSScene {
        WSSScene(width: 1280, height: 720, layers: layers.map(WSSSceneLayer.slime))
    }

    private func falling(
        _ mode: Configuration.Mode, rotation: Float = 0, scale: Float = 1,
        change: (inout Configuration) -> Void = { _ in }
    ) -> WSSSlimeLayer {
        var layer = WSSSlimeLayer(
            transform: .init(center: [400, 600], size: [32, 32]))
        layer.transform.rotation = rotation
        layer.transform.scale = [scale, scale]
        layer.configuration.mode = mode
        layer.configuration.distance = 320
        change(&layer.configuration)
        return layer
    }

    /// A drip over a straight path, optionally with a perspective.
    private func flowing(
        perspective: (Float, Float)? = nil, reverse: Bool = false,
        change: (inout Configuration) -> Void = { _ in }
    ) -> WSSSlimeLayer {
        var layer = WSSSlimeLayer(transform: .init(center: [100, 100], size: [32, 32]))
        layer.configuration.mode = .surfaceFlow
        layer.configuration.flowEnd = .drip
        layer.configuration.flowSpeed = 220
        layer.configuration.segmentLength = 120
        layer.configuration.dropSize = 26
        layer.configuration.distance = 260
        change(&layer.configuration)
        layer.flowRegion = .init(x: 100, y: 300, width: 800, height: 200)
        var path = WSSMusicNotesPath.editorDefault
        path.anchors = [
            .init(position: [0, 0.2], incoming: [0, 0.2], outgoing: [0.3, 0.2]),
            .init(position: [1, 0.8], incoming: [0.7, 0.8], outgoing: [1, 0.8]),
        ]
        path.direction = reverse ? .reverse : .forward
        layer.path = path
        if let perspective {
            var value = WSSPathPerspective()
            value.enabled = true
            value.start = perspective.0 * 100
            value.end = perspective.1 * 100
            layer.perspective = value
        }
        return layer
    }

    /// Falling layers covering the timing, variation and placement options.
    private func fallingCases() -> [(String, WSSSlimeLayer)] {
        var cases: [(String, WSSSlimeLayer)] = []
        for mode in [Configuration.Mode.hangingThread, .directDrop] {
            func add(
                _ name: String, rotation: Float = 0, scale: Float = 1,
                _ change: @escaping (inout Configuration) -> Void
            ) {
                cases.append(
                    (
                        "\(mode) \(name)",
                        falling(mode, rotation: rotation, scale: scale, change: change)
                    ))
            }
            let interval: Float = mode == .hangingThread ? 5.5 : 0.7
            add("automatic") { _ in }
            add("automatic offset fast") {
                $0.cycleOffset = 0.37
                $0.speed = 2.6
                $0.direction = 215
            }
            add("automatic waiting sized") {
                $0.extraWait = 2.5
                $0.sizeVariation = 0.4
                $0.speed = 1.7
                $0.variationSeed = 9
            }
            add("automatic rectangle", rotation: 0.7, scale: 1.6) {
                $0.spawnRegion = .rectangle
                $0.regionWidth = 260
                $0.regionHeight = 60
                $0.sizeVariation = 0.2
            }
            add("interval") {
                $0.timing = .fixedInterval
                $0.dropInterval = interval
                $0.cycleOffset = 0.6
                $0.speed = 1.4
                $0.distance = 700
            }
            add("interval varied rectangle", rotation: -0.4) {
                $0.timing = .fixedInterval
                $0.dropInterval = interval * 1.3
                $0.intervalVariation = 0.3
                $0.sizeVariation = 0.35
                $0.spawnRegion = .rectangle
                $0.variationSeed = 123
                $0.direction = 150
                $0.speed = 2
            }
        }
        return cases
    }

    private func flowingCases() -> [(String, WSSSlimeLayer)] {
        [
            ("automatic", flowing()),
            ("offset reverse", flowing(reverse: true) { $0.cycleOffset = 0.4 }),
            (
                "waiting sized",
                flowing {
                    $0.extraWait = 3
                    $0.sizeVariation = 0.4
                }
            ),
            (
                "interval overlapping",
                flowing {
                    $0.timing = .fixedInterval
                    $0.dropInterval = 1.4
                    $0.intervalVariation = 0.4
                    $0.sizeVariation = 0.3
                    $0.direction = 160
                }
            ),
            ("perspective", flowing(perspective: (1, 0.35)) { $0.timing = .automaticCycle }),
            (
                "perspective compensated reverse",
                flowing(perspective: (0.4, 1.6), reverse: true) {
                    $0.perspectiveAttenuation = false
                    $0.timing = .fixedInterval
                    $0.dropInterval = 2
                }
            ),
        ]
    }

    private static let times: [Double] =
        (0..<400).map { Double($0) * 0.083 } + [1000.35, 86_400.7, 3_000_000.123]

    // MARK: Agreement with the drawing

    private struct Drawn {
        let center: SIMD2<Float>
        let radii: SIMD2<Float>
        let visibility: Float
    }

    /// The falling or growing drops of a falling source as its renderer places them.
    private func drawn(_ layer: WSSSlimeLayer, at time: Double) throws -> [Drawn] {
        let transform = try layer.nativeTransform()
        let drawing = WSSSlimePrototype.Placement(
            transform, direction: layer.configuration.direction)
        var frames: [WSSSlimePrototype.Frame] = []
        // As the renderer does: one formation after the other.
        for formation in 0..<layer.configuration.activeFormations {
            let configuration = layer.configuration.formation(formation)
            if configuration.timing == .fixedInterval {
                let all = WSSSlimePrototype.fixedFrames(
                    at: time, configuration: configuration, drawing: drawing)
                frames += all.previousDrops + [all.source]
            } else if configuration.mode == .directDrop {
                frames.append(
                    WSSSlimePrototype.directDropFrame(
                        at: time, configuration: configuration, drawing: drawing))
            } else {
                frames.append(
                    WSSSlimePrototype.hangingThreadFrame(
                        at: time, configuration: configuration, drawing: drawing))
            }
        }
        return frames.compactMap { frame in
            guard frame.visibility > 0.001 else { return nil }
            let local = SIMD2(frame.drop.x, frame.drop.y) - WSSSlimePrototype.anchor
            return Drawn(
                center: transform.center + frame.origin + drawing.axisX * local.x
                    + drawing.axisY * local.y,
                radii: SIMD2(frame.drop.z, frame.drop.w), visibility: frame.visibility)
        }
    }

    func testFallingSourcesAgreeWithTheirDrawing() throws {
        for (name, layer) in fallingCases() {
            XCTAssertNoThrow(try scene([layer]).validate(), name)
            let sources = try Sources(scene: scene([layer]))
            XCTAssertEqual(sources.sources.count, 1, name)
            var matched = 0
            for time in Self.times {
                var remaining = try drawn(layer, at: time)
                for drop in sources.drops(from: time, to: time) {
                    guard let state = sources.state(of: drop, at: time), state.visibility > 0.001
                    else { continue }
                    let index = remaining.firstIndex {
                        simd_distance($0.center, state.center) < 0.02
                    }
                    guard let index else {
                        XCTFail("\(name) \(time): not drawn \(state)")
                        continue
                    }
                    let shown = remaining.remove(at: index)
                    XCTAssertLessThan(simd_distance(shown.radii, state.radii), 0.01, name)
                    XCTAssertEqual(shown.visibility, state.visibility, accuracy: 0.002, name)
                    matched += 1
                }
                // What else is drawn is still growing at its source.
                let growing = sources.drops(from: time, to: time + 12).filter {
                    $0.start <= time + 1e-6 && $0.release > time - 1e-6
                }
                XCTAssertLessThanOrEqual(remaining.count, growing.count, "\(name) \(time)")
            }
            XCTAssertGreaterThan(matched, 20, name)
        }
    }

    func testFlowDripsAgreeWithTheirDrawing() throws {
        for (name, layer) in flowingCases() {
            XCTAssertNoThrow(try scene([layer]).validate(), name)
            let sources = try Sources(scene: scene([layer]))
            XCTAssertEqual(sources.sources.count, 1, name)
            var matched = 0
            for time in Self.times {
                let frames = try layer.flowFrames(at: time, canvasHeight: Self.canvas.y)
                var states: [Sources.State] = []
                for drop in sources.drops(from: time, to: time) {
                    guard let state = sources.state(of: drop, at: time), state.visibility > 0.001
                    else { continue }
                    states.append(state)
                    let center = SIMD2(state.center.x, Self.canvas.y - state.center.y)
                    let found = frames.contains { frame in
                        frame.dropped
                            && abs(frame.visibility - state.visibility) < 0.002
                            && frame.capsules.contains {
                                simd_distance(SIMD2($0.a.x, $0.a.y), center) < 0.02
                                    && $0.a == $0.b && abs($0.a.z - state.radii.x) < 0.01
                            }
                    }
                    XCTAssertTrue(found, "\(name) \(time) \(state)")
                    matched += found ? 1 : 0
                }
                // Released drops in the drawing, and no others.
                let flow = try layer.flow(canvasHeight: Self.canvas.y)
                let released = frames.filter { frame in
                    guard frame.dropped, frame.visibility > 0.001 else { return false }
                    let exit = flow.course.sample(at: flow.course.length).position
                    // Beyond the position of release; before it the drop forms.
                    let release = WSSSlimeFlow.dripFall(flow.parameters.drip!, age: 0)
                    return frame.capsules.contains {
                        $0.a == $0.b
                            && simd_distance(SIMD2($0.a.x, $0.a.y), exit) > release.offset * 1.5
                    }
                }
                XCTAssertGreaterThanOrEqual(states.count, released.count, "\(name) \(time)")
            }
            XCTAssertGreaterThan(matched, 10, name)
        }
    }

    func testFixturesAgreeWithTheirDrawing() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Test-Wallpaper")
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path)
            .filter { $0.hasPrefix("WSS-Slime") }
        var checked = 0
        for name in names.sorted() {
            let folder = root.appendingPathComponent(name)
            let scene = try WSSSceneDocumentV1.load(
                entry: folder.appendingPathComponent("scene.wss.json"), root: folder
            ).scene()
            let sources = try Sources(scene: scene)
            for source in sources.sources where source.mode != .surfaceFlow {
                guard case .slime(let layer) = scene.layers[source.layer] else { continue }
                let only = try Sources(scene: self.scene([layer]))
                for time in stride(from: 0.0, to: 30, by: 0.31) {
                    let shown = try drawn(layer, at: time)
                    for drop in only.drops(from: time, to: time) {
                        guard let state = only.state(of: drop, at: time), state.visibility > 0.001
                        else { continue }
                        XCTAssertTrue(
                            shown.contains { simd_distance($0.center, state.center) < 0.02 },
                            "\(name) \(time)")
                        checked += 1
                    }
                }
            }
        }
        XCTAssertGreaterThan(checked, 500)
    }

    // MARK: Motion and release

    func testReleaseAndFallFollowTheExistingLaws() throws {
        let direct = falling(.directDrop) { $0.speed = 2 }
        var interval = direct
        interval.configuration.timing = .fixedInterval
        interval.configuration.dropInterval = 3
        let automatic = try XCTUnwrap(
            try Sources(scene: scene([direct])).drops(from: 0, to: 3).first)
        let spaced = try XCTUnwrap(
            try Sources(scene: scene([interval])).drops(from: 0, to: 3).first)
        // Both let go 0.85 animation seconds after their beginning.
        for drop in [automatic, spaced] {
            XCTAssertEqual(drop.release - drop.start, 0.85 / 2, accuracy: 1e-9)
        }
        // An automatic cycle speeds up its fall with the cycle, an interval does not.
        XCTAssertEqual(spaced.acceleration, 96)
        XCTAssertEqual(automatic.acceleration, 96 * 4)
        XCTAssertEqual(spaced.origin, automatic.origin)
        XCTAssertEqual(spaced.direction, SIMD2(0, -1))
        XCTAssertEqual(
            spaced.origin.y + spaced.direction.y * spaced.distance, 600 - 320, accuracy: 0.01)
        XCTAssertEqual(spaced.fallen(at: spaced.end), spaced.distance, accuracy: 0.01)
        XCTAssertEqual(
            try XCTUnwrap(spaced.time(atFallen: spaced.distance)), spaced.end, accuracy: 1e-6)

        let flow = flowing(perspective: (1, 0.5))
        let sources = try Sources(scene: scene([flow]))
        let prepared = try flow.flow(canvasHeight: 720)
        let drop = try XCTUnwrap(sources.drops(from: 0, to: prepared.release + 0.01).first)
        XCTAssertEqual(drop.release, prepared.release, accuracy: 1e-9)
        XCTAssertEqual(drop.diameter, 13, accuracy: 0.05)
        XCTAssertEqual(drop.acceleration, 96)
        XCTAssertNil(sources.state(of: drop, at: drop.release - 0.001))
        XCTAssertNil(sources.state(of: drop, at: drop.end + 0.001))
    }

    func testMaterialPerspectiveAndDepth() throws {
        var attenuated = flowing(perspective: (1, 0.5))
        let plain = try Sources(scene: scene([attenuated])).sources[0].material
        XCTAssertEqual(plain.compensation, 1)
        XCTAssertEqual(plain.density, 0.87)
        attenuated.configuration.perspectiveAttenuation = false
        XCTAssertEqual(
            try Sources(scene: scene([attenuated])).sources[0].material.compensation, 2,
            accuracy: 0.001)

        let id = UUID()
        var layer = flowing()
        var depth = WSSMusicNotesDepth(target: id)
        depth.start = .inFront
        depth.changes = [.init(position: 50, side: .behind)]
        layer.depth = depth
        var image = WSSImageLayer(
            asset: .init(value: "x"), transform: .init(center: [10, 10], size: [10, 10]))
        image.depthID = id
        func sources(_ layer: WSSSlimeLayer, _ image: WSSImageLayer) throws -> Sources.Depth? {
            try Sources(
                scene: WSSScene(width: 1280, height: 720, layers: [.image(image), .slime(layer)])
            ).sources[0].depth
        }
        XCTAssertEqual(try sources(layer, image), .init(target: 0, inFront: false))
        // The exit at the other end of the authored path.
        var reversed = layer
        reversed.path?.direction = .reverse
        XCTAssertEqual(try sources(reversed, image), .init(target: 0, inFront: true))
        var hidden = image
        hidden.visible = false
        XCTAssertNil(try sources(layer, hidden))
        var off = layer
        off.depth?.enabled = false
        XCTAssertNil(try sources(off, image))
        XCTAssertNil(
            try sources(layer, WSSImageLayer(asset: image.asset, transform: image.transform)))
    }

    func testSourcesWithoutFallingDrops() throws {
        var hidden = falling(.directDrop)
        hidden.visible = false
        let transparent = falling(.directDrop) { $0.opacity = 0 }
        let resting = falling(.hangingThread) { $0.speed = 0 }
        let shrinking = flowing { $0.flowEnd = .shrink }
        let still = flowing { $0.flowSpeed = 0 }
        let sources = try Sources(scene: scene([hidden, transparent, resting, shrinking, still]))
        XCTAssertTrue(sources.sources.isEmpty)
        XCTAssertTrue(sources.drops(from: 0, to: 100).isEmpty)
        // The identity is the layer's place in the scene.
        let mixed = try Sources(scene: scene([hidden, falling(.directDrop), still, flowing()]))
        XCTAssertEqual(mixed.sources.map(\.layer), [1, 3])
    }

    // MARK: Windows, bounds and determinism

    private func everyCase() -> [(String, WSSSlimeLayer)] { fallingCases() + flowingCases() }

    func testWindowsReturnExactlyTheOverlappingFalls() throws {
        for (name, layer) in everyCase() {
            let sources = try Sources(scene: scene([layer]))
            for to in [0.0, 1.3, 9.1, 40.0, 61.7] {
                let all = sources.drops(from: 0, to: to)
                for window in [0.0, 0.4, 2.5, 7.0] {
                    let from = max(0, to - window)
                    let expected = all.filter { $0.end >= from && $0.release <= to }
                    let found = sources.drops(from: from, to: to)
                    XCTAssertEqual(found.map(\.event), expected.map(\.event), "\(name) \(to)")
                    for (a, b) in zip(found, expected) {
                        XCTAssertEqual(a.release, b.release, accuracy: 1e-6, name)
                        XCTAssertLessThan(simd_distance(a.origin, b.origin), 0.01, name)
                        XCTAssertEqual(a.diameter, b.diameter, name)
                    }
                    XCTAssertLessThanOrEqual(
                        found.count, sources.maximumDrops(window: window), name)
                }
            }
        }
    }

    func testEventsKeepTheirValuesAcrossTimeOrderCopiesAndReopening() throws {
        for (name, layer) in everyCase() {
            let sources = try Sources(scene: scene([layer]))
            // Every event reads the same whenever it is looked at.
            var seen: [UInt64: WSSSlimeDrop] = [:]
            for time in stride(from: 40.0, to: 0, by: -1.0 / 7) {
                for drop in sources.drops(from: time - 2.5, to: time) {
                    guard let first = seen[drop.event] else {
                        seen[drop.event] = drop
                        continue
                    }
                    XCTAssertEqual(first.release, drop.release, accuracy: 1e-6, name)
                    XCTAssertEqual(first.diameter, drop.diameter, name)
                    XCTAssertEqual(first.origin, drop.origin, name)
                    XCTAssertEqual(first.distance, drop.distance, name)
                }
            }
            XCTAssertGreaterThan(seen.count, 1, name)
            XCTAssertEqual(
                sources.drops(from: 10, to: 12), sources.drops(from: 10, to: 12), name)
            // A copy of the layer, also after saving and reopening.
            let copies = try Sources(scene: scene([layer, layer])).drops(from: 0, to: 25)
            let first = copies.filter { $0.source == 0 }
            let second = copies.filter { $0.source == 1 }
            XCTAssertEqual(first.map(\.release), second.map(\.release), name)
            XCTAssertEqual(first.map(\.origin), second.map(\.origin), name)
            let decoded = try JSONDecoder().decode(
                WSSSlimeConfiguration.self, from: JSONEncoder().encode(layer.configuration))
            var reopened = layer
            reopened.configuration = decoded
            XCTAssertEqual(
                try Sources(scene: scene([reopened])).drops(from: 0, to: 25),
                sources.drops(from: 0, to: 25), name)
        }
    }

    func testVeryLongSceneTimesStayBounded() throws {
        let layers = everyCase().map(\.1)
        for layer in layers {
            let sources = try Sources(scene: scene([layer]))
            // Beyond any real runtime nothing has to be exact, only harmless.
            for time in [1.0e300, Double.greatestFiniteMagnitude] {
                XCTAssertLessThanOrEqual(
                    sources.drops(from: time, to: time).count, sources.maximumDrops(window: 0))
            }
            for time in [1.0e6, 1.0e9, 4.0e12] {
                let drops = sources.drops(from: time - 2.5, to: time)
                XCTAssertLessThanOrEqual(drops.count, sources.maximumDrops(window: 2.5))
                for drop in drops {
                    XCTAssertGreaterThanOrEqual(drop.end, time - 2.5)
                }
            }
        }
        XCTAssertTrue(
            try Sources(scene: scene(layers.prefix(2).map { $0 })).drops(from: 1, to: .infinity)
                .isEmpty)
    }

    func testDensestSourcesStayWithinTheBudgets() throws {
        var layer = falling(.directDrop) {
            $0.timing = .fixedInterval
            $0.speed = 3
            $0.distance = 120
        }
        let timing = layer.fixedTiming(transform: try layer.nativeTransform())
        layer.configuration.dropInterval = timing.minimumInterval
        let scene = scene(Array(repeating: layer, count: WSSSlimeLayer.maximumLayers))
        let sources = try Sources(scene: scene)
        var most = 0
        for time in stride(from: 5.0, to: 9, by: 0.01) {
            let drops = sources.drops(from: time, to: time)
            for index in sources.sources.indices {
                XCTAssertLessThanOrEqual(
                    drops.filter { $0.source == index }.count, WSSSlimeLayer.maxFallingPerSource)
            }
            let window = sources.drops(from: time - 2.5, to: time)
            XCTAssertLessThanOrEqual(window.count, sources.maximumDrops(window: 2.5))
            most = max(most, window.count)
        }
        XCTAssertGreaterThan(most, 100)
        XCTAssertLessThanOrEqual(sources.maximumDrops(window: 2.5), 16 * (8 + 11))
    }

    func testBoundsContainEveryDrop() throws {
        for (name, layer) in everyCase() {
            let sources = try Sources(scene: scene([layer]))
            let bounds = sources.sources[0].bounds
            for drop in sources.drops(from: 0, to: 40) {
                for time in [drop.release, (drop.release + drop.end) / 2, drop.end - 1e-6] {
                    let state = try XCTUnwrap(sources.state(of: drop, at: time), name)
                    let low = state.center - state.radii
                    let high = state.center + state.radii
                    XCTAssertTrue(
                        low.x >= bounds.low.x && low.y >= bounds.low.y && high.x <= bounds.high.x
                            && high.y <= bounds.high.y, "\(name) \(state.center) \(bounds)")
                }
            }
        }
    }
}
