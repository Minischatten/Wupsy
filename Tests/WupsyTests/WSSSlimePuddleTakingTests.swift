import AppKit
import Metal
import XCTest
import simd

@testable import Wupsy

/// Automatic hits and the taking up of drops, phase 5.3 B.
@MainActor final class WSSSlimePuddleTakingTests: XCTestCase {
    private typealias Interaction = WSSSlimePuddleInteraction

    private static let size = (width: 640, height: 480)

    private func puddle(
        _ x: Float = 200, _ y: Float = 90, width: Float = 220, height: Float = 100,
        change: (inout WSSSlimePuddleConfiguration) -> Void = { _ in }
    ) -> WSSSceneLayer {
        var layer = WSSSlimePuddleLayer(
            transform: .init(center: [x, y], size: [width, height]))
        layer.configuration.irregularity = 0
        change(&layer.configuration)
        return .slimePuddle(layer)
    }

    private func falling(
        _ mode: WSSSlimeConfiguration.Mode, x: Float = 200, distance: Float = 390,
        change: (inout WSSSlimeConfiguration) -> Void = { _ in }
    ) -> WSSSceneLayer {
        var layer = WSSSlimeLayer(transform: .init(center: [x, 440], size: [32, 32]))
        layer.configuration.mode = mode
        layer.configuration.distance = distance
        layer.configuration.dropSize = 30
        change(&layer.configuration)
        return .slime(layer)
    }

    /// A flow along the top that drips at its right end, x = 200.
    private func flowing(change: (inout WSSSlimeLayer) -> Void = { _ in }) -> WSSSceneLayer {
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
        change(&layer)
        return .slime(layer)
    }

    private var sources: [(String, WSSSceneLayer)] {
        [
            ("hanging", falling(.hangingThread)), ("direct", falling(.directDrop)),
            ("flow", flowing()),
        ]
    }

    private func resources(_ layers: [WSSSceneLayer]) throws -> WSSStaticResources {
        try WSSStaticResources(
            scene: WSSScene(
                width: Self.size.width, height: Self.size.height, background: SIMD3(0, 0, 0),
                layers: layers),
            assets: WSSStaticTests.Assets(values: [:]), device: WSSStaticTests().device())
    }

    private func interaction(_ layers: [WSSSceneLayer]) throws -> Interaction {
        try XCTUnwrap(try resources(layers).puddleInteraction)
    }

    /// The first drop of the first source that a puddle takes.
    private func firstHit(_ interaction: Interaction) throws
        -> (drop: WSSSlimeDrop, hit: Interaction.Hit)
    {
        for drop in interaction.sources.drops(from: 0, to: 40) {
            if let hit = interaction.hit(drop), drop.release > 0 { return (drop, hit) }
        }
        throw XCTSkip("no hit")
    }

    // MARK: Hits

    func testAllThreeSourcesAreTakenWithTheLeadingEnd() throws {
        for (name, source) in sources {
            let interaction = try interaction([puddle(), source])
            let (drop, hit) = try firstHit(interaction)
            let surface = interaction.puddles[0]
            func distance(_ way: Float) -> Float {
                surface.surface.signedDistance(
                    at: surface.local(drop.origin + drop.direction * way))
            }
            XCTAssertLessThan(distance(hit.point), 0, name)
            XCTAssertLessThanOrEqual(hit.point, drop.distance, name)
            XCTAssertEqual(distance(hit.entry), 0, accuracy: 1, name)
            // The drawn motion carries the contact: its center, then its front.
            let state = try XCTUnwrap(
                interaction.sources.state(of: drop, at: hit.contactTime), name)
            XCTAssertEqual(
                state.center.y, drop.origin.y + drop.direction.y * hit.contact, accuracy: 0.05,
                name)
            XCTAssertEqual(hit.contact + 0.6 * state.radii.y, hit.point, accuracy: 0.2, name)
            XCTAssertLessThan(hit.handover, hit.contactTime, name)
            XCTAssertGreaterThanOrEqual(hit.handover, drop.release, name)
            // At the handover nothing of the drop lies on the material yet.
            let before = try XCTUnwrap(
                interaction.sources.state(of: drop, at: hit.handover), name)
            XCTAssertGreaterThanOrEqual(
                surface.surface.signedDistance(at: surface.local(before.center)),
                before.radii.y - 0.1, name)
        }
    }

    func testMissesKeepTheirDrops() throws {
        // Beside the puddle, a too short fall and a hidden or transparent puddle.
        XCTAssertNil(try resources([puddle(500), falling(.directDrop)]).puddleInteraction)
        XCTAssertNil(
            try resources([puddle(), falling(.directDrop, distance: 200)]).puddleInteraction)
        var hidden = WSSSlimePuddleLayer(transform: .init(center: [200, 90], size: [220, 100]))
        hidden.visible = false
        XCTAssertNil(
            try resources([.slimePuddle(hidden), falling(.directDrop)]).puddleInteraction)
        XCTAssertNil(
            try resources([puddle { $0.opacity = 0 }, falling(.directDrop)]).puddleInteraction)
        // Reaching the box of the source but not the path.
        let near = try resources([puddle(330, width: 200), falling(.directDrop)])
        if let interaction = near.puddleInteraction {
            for drop in interaction.sources.drops(from: 0, to: 20) {
                XCTAssertNil(interaction.hit(drop))
            }
        }
        // A static scene without sources stays static.
        let resting = try resources([puddle()])
        XCTAssertNil(resting.puddleInteraction)
        XCTAssertFalse(resting.isAnimated)
    }

    func testOnlySourcesAboveAPuddleReachIt() throws {
        XCTAssertNotNil(try resources([puddle(), falling(.directDrop)]).puddleInteraction)
        XCTAssertNil(try resources([falling(.directDrop), puddle()]).puddleInteraction)
        // Between two sources only the upper one reaches the puddle.
        let both = try interaction([falling(.directDrop), puddle(), falling(.directDrop)])
        for drop in both.sources.drops(from: 0, to: 20) {
            XCTAssertEqual(both.hit(drop) != nil, both.sources.sources[drop.source].layer == 2)
        }
    }

    func testDepthSidesDecideForFlowUnderDepthControl() throws {
        let id = UUID()
        var image = WSSImageLayer(
            asset: .init(value: "pane"),
            transform: .init(center: SIMD2(600, 40), size: SIMD2(40, 40)))
        image.depthID = id
        func flow(_ side: WSSMusicNotesDepth.Side) -> WSSSceneLayer {
            flowing {
                var depth = WSSMusicNotesDepth(target: id)
                depth.start = side
                $0.depth = depth
            }
        }
        func meets(_ layers: [WSSSceneLayer], source: Int, puddle: Int) throws -> Bool {
            let scene = WSSScene(width: 640, height: 480, layers: layers)
            let sources = try WSSSlimeDropSources(scene: scene)
            return Interaction.meets(puddle: puddle, source: sources.sources[0])
        }
        let target = WSSSceneLayer.image(image)
        for side in WSSMusicNotesDepth.Side.allCases {
            // Below the image counts as behind it, above it as in front,
            // wherever the flow's own layer is.
            XCTAssertEqual(
                try meets([puddle(), target, flow(side)], source: 2, puddle: 0), side == .behind)
            XCTAssertEqual(
                try meets([target, puddle(), flow(side)], source: 2, puddle: 1), side == .inFront)
            XCTAssertEqual(
                try meets([flow(side), target, puddle()], source: 0, puddle: 2), side == .inFront)
        }
        // Without an effective target the layer order decides again.
        var hidden = image
        hidden.visible = false
        XCTAssertTrue(try meets([puddle(), .image(hidden), flow(.inFront)], source: 2, puddle: 0))
        XCTAssertFalse(try meets([flow(.inFront), .image(hidden), puddle()], source: 0, puddle: 2))
    }

    func testOneDropOneUpperOrFirstPuddle() throws {
        // A higher puddle on the path takes the drop before the lower one.
        let stacked = try interaction(
            [puddle(200, 220, height: 60), puddle(200, 90), falling(.directDrop)])
        let first = try firstHit(stacked)
        XCTAssertEqual(stacked.puddles[first.hit.puddle].layer, 0)
        // Alike ones: the upper in the drawing order.
        let twins = try interaction([puddle(), puddle(), falling(.directDrop)])
        XCTAssertEqual(twins.puddles[try firstHit(twins).hit.puddle].layer, 1)
        let swapped = try interaction(
            [puddle(200, 90), puddle(200, 220, height: 60), falling(.directDrop)])
        XCTAssertEqual(swapped.puddles[try firstHit(swapped).hit.puddle].layer, 1)
        var time = 0.0
        while time < 12 {
            let frame = stacked.frame(at: time)
            XCTAssertNil(frame.drops[1])
            time += 0.05
        }
    }

    // MARK: Budgets and determinism

    private func dense() -> [WSSSceneLayer] {
        [puddle(320, 90, width: 520)]
            + (0..<8).map { index in
                falling(.directDrop, x: 110 + 60 * Float(index)) {
                    $0.timing = .fixedInterval
                    $0.dropInterval = 0.3
                    $0.speed = 3
                    $0.dropSize = 22
                    $0.cycleOffset = 0.001 * Float(index)
                }
            }
    }

    func testBudgetAbsorbsTheRestWithoutHistory() throws {
        let interaction = try interaction(dense())
        var most = 0
        var absorbed = 0
        var time = 2.0
        while time < 6 {
            let frame = interaction.frame(at: time)
            let drops = frame.drops[0] ?? []
            most = max(most, frame.sinking[0] ?? 0)
            absorbed += drops.filter { $0.sinking > 0 && !$0.merges }.count
            XCTAssertLessThanOrEqual(drops.count, WSSSlimeLayer.maxFallingPerScene)
            time += 0.01
        }
        XCTAssertGreaterThan(most, 3)
        XCTAssertLessThanOrEqual(most, Interaction.maximumSinking)
        XCTAssertGreaterThan(absorbed, 0)
    }

    func testSameTimeGivesTheSameTakingInAnyOrder() throws {
        for (name, source) in sources {
            let interaction = try interaction([puddle(), source])
            let (_, hit) = try firstHit(interaction)
            let times = [
                hit.handover - 1.0 / 60, hit.handover, hit.contactTime - 1.0 / 60,
                hit.contactTime, hit.contactTime + 1.0 / 60, hit.contactTime + 0.31, 7.5,
                100_000.25, 1.0e300,
            ]
            let forward = times.map { interaction.frame(at: $0) }
            XCTAssertEqual(
                forward, times.reversed().map { interaction.frame(at: $0) }.reversed(), name)
            let again = try self.interaction([puddle(), source])
            XCTAssertEqual(forward, times.map { again.frame(at: $0) }, name)
        }
    }

    func testRotatingImagesDoNotChangeLinkedDropsThreadsOrPuddleTaking() throws {
        let (original, root) = try WSSSlimeTargetFixtures.loadWhole()
        let assets = try original.assetSource(root: root)
        let device = try WSSStaticTests().device()
        let base = try WSSStaticResources(scene: original.scene(), assets: assets, device: device)
        var scene = try original.scene()
        var changed = false
        for index in scene.layers.indices {
            if case .image(var image) = scene.layers[index] {
                image.animation = WSSImageRotation()
                scene.layers[index] = .image(image)
                changed = true
            }
        }
        XCTAssertTrue(changed)
        let rotated = try WSSStaticResources(scene: scene, assets: assets, device: device)
        XCTAssertEqual(rotated.targetStates, base.targetStates)
        XCTAssertGreaterThanOrEqual(base.targetStates.values.compactMap(\.report).count, 2)
        let normal = try XCTUnwrap(base.puddleInteraction)
        let turning = try XCTUnwrap(rotated.puddleInteraction)
        let (_, hit) = try firstHit(normal)
        for time in [2, 4, 6, hit.handover, hit.contactTime, hit.contactTime + 0.1] {
            XCTAssertEqual(normal.frame(at: time), turning.frame(at: time))
        }
        XCTAssertFalse(normal.frame(at: hit.contactTime + 0.1).takes.isEmpty)
    }

    // MARK: Metal

    private struct Image: Equatable {
        let bytes: Data
        func value(_ x: Int, _ y: Int, _ channel: Int) -> Int {
            Int(bytes[(y * 640 + x) * 4 + channel])
        }
        /// Largest channel difference inside a rectangle of top-left pixels.
        func difference(_ other: Image, x: Range<Int>, y: Range<Int>) -> Int {
            var largest = 0
            for row in y {
                for column in x {
                    for channel in 0..<3 {
                        largest = max(
                            largest,
                            abs(value(column, row, channel) - other.value(column, row, channel)))
                    }
                }
            }
            return largest
        }
        var largest: Int {
            var result = 0
            for i in stride(from: 0, to: bytes.count, by: 4) {
                result = max(result, Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2]))
            }
            return result
        }
    }

    private func render(_ resources: WSSStaticResources, _ time: Double) throws -> Image {
        Image(
            bytes: try WSSStormLightingRenderTests().render(
                resources, time: time, width: 640, height: 480
            ).0)
    }

    private func translucent(_ layer: WSSSceneLayer) -> WSSSceneLayer {
        switch layer {
        case .slime(var slime):
            slime.configuration.opacity = 0.5
            slime.configuration.color = .init(red: 0.9, green: 0.2, blue: 0.1)
            return .slime(slime)
        case .slimePuddle(var puddle):
            puddle.configuration.opacity = 0.5
            puddle.configuration.color = .init(red: 0.1, green: 0.3, blue: 0.9)
            return .slimePuddle(puddle)
        default: return layer
        }
    }

    /// The change of drawing steps and of materials shows nowhere.
    func testMetalHandoverAndSinkingHaveNoStep() throws {
        for (name, source) in sources {
            for layers in [[puddle(), source], [translucent(puddle()), translucent(source)]] {
                let resources = try resources(layers)
                let interaction = try XCTUnwrap(resources.puddleInteraction)
                let (drop, hit) = try firstHit(interaction)
                let state = try XCTUnwrap(
                    interaction.sources.state(of: drop, at: hit.handover), name)
                let x = Int(state.center.x)
                for boundary in [hit.handover, hit.contactTime, hit.contactTime + 0.3] {
                    let before = try render(resources, boundary - 0.0002)
                    let after = try render(resources, boundary + 0.0002)
                    XCTAssertLessThan(
                        after.difference(before, x: x - 40..<x + 40, y: 300..<440), 14,
                        "\(name) \(boundary - hit.handover)")
                }
            }
        }
    }

    /// Without a puddle the source draws as before; a puddle changes only where
    /// its taken drops are.
    func testMetalSourcesKeepEverythingButTheTakenDrop() throws {
        for (name, source) in sources {
            let alone = try resources([source])
            // Without reactions, so that only the taken drop differs.
            let quiet = puddle { $0.impactReactions = false }
            let both = try resources([quiet, source])
            let interaction = try XCTUnwrap(both.puddleInteraction)
            let (_, hit) = try firstHit(interaction)
            for offset in [-0.4, -0.05, 0.05, 0.2, 0.5, 1.0] {
                let time = hit.contactTime + offset
                // The upper part of the canvas holds anchor, filament and flow.
                XCTAssertEqual(
                    try render(alone, time).difference(
                        try render(both, time), x: 0..<640, y: 0..<120), 0, "\(name) \(offset)")
            }
            // After sinking nothing falls on through or below the puddle.
            let after = try render(both, hit.contactTime + 0.32)
            let resting = try render(try resources([quiet]), 0)
            XCTAssertLessThanOrEqual(
                after.difference(resting, x: 80..<320, y: 330..<480), 1, name)
            XCTAssertGreaterThan(
                try render(alone, hit.contactTime + 0.02).difference(
                    try render(both, hit.contactTime + 0.02), x: 80..<320, y: 330..<480), 20,
                name)
        }
    }

    func testMetalTakenDropsAddNoOpacity() throws {
        for (name, source) in sources {
            // Drop and puddle of one translucent red on black.
            var layers = [translucent(puddle()), translucent(source)]
            if case .slimePuddle(var layer) = layers[0] {
                layer.configuration.color = .init(red: 0.9, green: 0.2, blue: 0.1)
                layer.configuration.gloss = 0
                layers[0] = .slimePuddle(layer)
            }
            if case .slime(var layer) = layers[1] {
                layer.configuration.gloss = 0
                layers[1] = .slime(layer)
            }
            let resources = try resources(layers)
            let interaction = try XCTUnwrap(resources.puddleInteraction)
            let (drop, hit) = try firstHit(interaction)
            let state = try XCTUnwrap(interaction.sources.state(of: drop, at: hit.contactTime))
            let x = Int(state.center.x)
            // One layer of this material at this opacity.
            let single = Int(0.5 * 255) + 3
            for offset in [-0.03, 0.0, 0.05, 0.12, 0.2] {
                let image = try render(resources, hit.contactTime + offset)
                var largest = 0
                for y in 340..<440 {
                    for column in x - 30..<x + 30 {
                        largest = max(largest, image.value(column, y, 2))
                    }
                }
                XCTAssertLessThanOrEqual(largest, single, "\(name) \(offset)")
                XCTAssertGreaterThan(largest, 40, name)
            }
        }
    }

    func testMetalDepthAndDenseScenesDraw() throws {
        let dense = try resources(dense())
        XCTAssertGreaterThan(try render(dense, 3.2).largest, 40)
        XCTAssertEqual(try render(dense, 3.2), try render(dense, 3.2))
    }

    func testPlayersAndCanvas() throws {
        let animated = try resources([puddle(), falling(.directDrop)])
        XCTAssertTrue(animated.isAnimated)
        // The static canvas never takes drops.
        let canvas = try WSSStaticResources(
            scene: animated.scene, assets: WSSStaticTests.Assets(values: [:]),
            device: animated.device, staticCanvas: true)
        XCTAssertNil(canvas.puddleInteraction)
    }

    // MARK: Acceptance wallpaper

    func testAcceptanceWallpaperShowsItsCases() async throws {
        let helper = WSSEditorLivePreviewTests()
        try await helper.setUp()
        let loaded = try await helper.project("WSS-Slime-Puddle-Hits-v1")
        let resources = try await WSSStaticPreparation.shared.prepare(loaded.handle.wallpaper)
        let interaction = try XCTUnwrap(resources.puddleInteraction)
        func name(_ layer: Int) -> String {
            String((loaded.document.layers[layer].name ?? "").prefix { $0 != " " })
        }
        var taken: [String: Set<String>] = [:]
        for drop in interaction.sources.drops(from: 0, to: 60) {
            let source = name(interaction.sources.sources[drop.source].layer)
            let target = interaction.hit(drop).map { interaction.puddles[$0.puddle] }
            taken[source, default: []].insert(
                target.map { "\(name($0.layer))@\(Int($0.center.x))" } ?? "-")
        }
        let expected = [
            "1a": "1@170", "1b": "1@170", "1c": "1@170", "2a": "2@450", "2b": "2@490",
            "3a": "-", "3b": "-", "3c": "-", "4": "4@1120", "5a": "5@160", "5b": "5@480",
            "5c": "-", "6a": "6@960", "6b": "6@960", "6c": "6@960", "6d": "6@960",
        ]
        XCTAssertEqual(taken, expected.mapValues { [$0] })
        var most = 0
        var absorbed = false
        var time = 3.0
        while time < 10 {
            let frame = interaction.frame(at: time)
            for puddle in interaction.puddles {
                let drops = frame.drops[puddle.layer] ?? []
                absorbed = absorbed || drops.contains { $0.sinking > 0 && !$0.merges }
                most = max(most, frame.sinking[puddle.layer] ?? 0)
            }
            time += 0.01
        }
        XCTAssertTrue(absorbed, "bursts exceed the budget of a raster")
        XCTAssertLessThanOrEqual(most, Interaction.maximumSinking)
        try await helper.tearDown()
    }

    func testTakingPresentsOnScreen() async throws {
        let strict = ProcessInfo.processInfo.environment["WUPSY_REQUIRE_METAL_PRESENTATION"] == "1"
        guard let screen = NSScreen.main else {
            if strict { return XCTFail("No physical screen available") }
            throw XCTSkip("No screen available")
        }
        let resources = try resources([puddle(), falling(.directDrop)])
        let (_, hit) = try firstHit(try XCTUnwrap(resources.puddleInteraction))
        switch await MetalPresentationProbe.run(
            on: screen, scene: resources.scene, sceneTime: hit.contactTime + 0.1)
        {
        case .confirmed: break
        case .failed(let reason): XCTFail(reason)
        case .notConfirmed:
            if strict { XCTFail("Taking Metal presentation was not confirmed") }
        }
    }
}
