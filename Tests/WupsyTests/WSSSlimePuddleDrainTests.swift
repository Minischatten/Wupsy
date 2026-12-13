import Metal
import XCTest
import simd

@testable import Wupsy

/// The mask-based drain of a painted puddle (order G3): format, preparation, reuse,
/// rendering and the animation rule. Synthetic masks only.
@MainActor final class WSSSlimePuddleDrainTests: XCTestCase {
    private typealias Puddle = WSSSlimePuddleLayer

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

    static let width = 200
    static let height = 100

    private func bitmap(_ inside: (Int, Int) -> Bool) throws -> WSSMaskBitmap {
        var pixels = [UInt8](repeating: 0, count: Self.width * Self.height)
        for y in 0..<Self.height {
            for x in 0..<Self.width where inside(x, y) { pixels[y * Self.width + x] = 255 }
        }
        return try WSSMaskBitmap(
            width: Self.width, height: Self.height, uvScale: SIMD2(1, 1), pixels: Data(pixels))
    }

    /// A slab of slime with a round opening on its right half.
    private func slime() throws -> WSSMaskBitmap {
        try bitmap { x, y in x > 8 && x < 192 && y > 8 && y < 92 }
    }
    private func opening(x center: Int = 150) throws -> WSSMaskBitmap {
        try bitmap { x, y in (x - center) * (x - center) + (y - 50) * (y - 50) < 12 * 12 }
    }

    private func puddle(
        motion: WSSSlimeDrainMotion = .detail, field: WSSSlimeDrainField = .smooth,
        drain: Bool = true
    ) throws -> (Puddle, [String: WSSMaskBitmap]) {
        var layer = Puddle(transform: .init(center: [160, 100], size: [200, 100]))
        layer.shape = .custom
        layer.mask = try slime().definition(path: "assets/slime.png")
        var masks = ["assets/slime.png": try slime()]
        if drain {
            layer.drainMask = try opening().definition(path: "assets/drain.png")
            masks["assets/drain.png"] = try opening()
        }
        layer.drain.motion = motion
        layer.drain.field = field
        return (layer, masks)
    }

    private func resources(_ layer: Puddle, _ masks: [String: WSSMaskBitmap]) throws
        -> WSSStaticResources
    {
        try WSSStaticResources(
            scene: WSSScene(
                width: 320, height: 200, background: SIMD3(0.5, 0.5, 0.5),
                layers: [.slimePuddle(layer)]),
            assets: Masks(masks: masks), device: WSSStaticTests().device())
    }

    private func render(_ value: WSSStaticResources, _ time: Double) throws -> Data {
        try WSSStormLightingRenderTests().render(value, time: time, width: 320, height: 200).0
    }

    private func difference(_ a: Data, _ b: Data) -> Int {
        zip(a, b).filter { abs(Int($0) - Int($1)) > 2 }.count
    }

    // MARK: Format

    private func document(_ layer: Puddle) throws -> WSSSceneDocumentV1 {
        var document = try WSSSceneDocumentV1.decode(
            data: Data(
                #"{"format":"wss-scene","version":1,"title":"t","canvas":{"width":640,"height":480},"layers":[{"type":"slimePuddle","transform":{"center":[1,1],"size":[100,100],"scale":[1,1],"rotation":0},"puddle":{"irregularity":0.2,"seed":1,"doming":0,"rimWidth":22,"undulation":1,"color":{"red":0,"green":0,"blue":0},"reflectionColor":{"red":1,"green":1,"blue":1},"opacity":1,"gloss":1}}]}"#
                    .utf8))
        document.layers = [.init(content: .slimePuddle(layer))]
        return document
    }

    func testFormatWritesNothingWithoutADrainAndRoundTripsWithOne() throws {
        let (plain, _) = try puddle(drain: false)
        let text = String(decoding: try document(plain).encoded(), as: UTF8.self)
        XCTAssertFalse(text.contains("drain"))
        var (layer, _) = try puddle()
        var encoded = try document(layer).encoded()
        XCTAssertTrue(String(decoding: encoded, as: UTF8.self).contains("\"drainMask\""))
        // Defaults are not written; everything else is.
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("\"drain\":"))
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: encoded), try document(layer))
        layer.drain.motion = .none
        layer.drain.field = .direct
        layer.drain.lowering = 0.5
        layer.drain.speed = 20
        layer.drain.detail = 1.5
        encoded = try document(layer).encoded()
        let decoded = try WSSSceneDocumentV1.decode(data: encoded)
        XCTAssertEqual(decoded, try document(layer))
        XCTAssertEqual(
            Set(decoded.referencedPaths), ["assets/slime.png", "assets/drain.png"])
        // The key is new, so a reader that knows only the earlier keys refuses the file.
        let earlier: Set = ["type", "name", "visible", "transform", "puddle", "shape", "mask"]
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let keys = try XCTUnwrap((root["layers"] as? [[String: Any]])?.first).keys
        XCTAssertFalse(Set(keys).isSubset(of: earlier))
    }

    func testInvalidDrainConfigurationsAreRejected() throws {
        let (layer, _) = try puddle()
        let data = try document(layer).encoded()
        func rejects(_ label: String, _ change: (inout [String: Any]) -> Void) throws {
            var root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            var layers = try XCTUnwrap(root["layers"] as? [[String: Any]])
            change(&layers[0])
            root["layers"] = layers
            XCTAssertThrowsError(
                try WSSSceneDocumentV1.decode(data: JSONSerialization.data(withJSONObject: root)),
                label)
        }
        func definition(_ layer: inout [String: Any], _ key: String, _ value: Any) {
            var mask = layer["drainMask"] as! [String: Any]
            mask[key] = value
            layer["drainMask"] = mask
        }
        try rejects("null drain mask") { $0["drainMask"] = NSNull() }
        try rejects("other size") { definition(&$0, "width", 100) }
        try rejects("too wide") { definition(&$0, "width", 2049) }
        try rejects("nearest") { definition(&$0, "filter", "nearest") }
        try rejects("same file") { definition(&$0, "asset", "assets/slime.png") }
        try rejects("unsafe path") { definition(&$0, "asset", "../x.png") }
        try rejects("settings without mask") {
            $0["drainMask"] = nil
            $0["drain"] = ["speed": 10]
        }
        try rejects("drain without painted mask") {
            $0["mask"] = nil
            $0["shape"] = nil
        }
        for (key, value) in [
            ("motion", "flow" as Any), ("field", "other"), ("lowering", 2), ("lowering", -0.1),
            ("speed", 201), ("detail", 2.5), ("speed", NSNull()), ("unknown", 1),
        ] {
            try rejects("drain \(key)") { $0["drain"] = [key: value] }
        }
        // Not a finite number.
        var broken = layer
        broken.drain.speed = .nan
        XCTAssertThrowsError(try document(broken).encoded())
        // Missing or differently sized files fail the preparation.
        XCTAssertThrowsError(try resources(layer, ["assets/slime.png": try slime()]))
        XCTAssertThrowsError(
            try resources(
                layer,
                [
                    "assets/slime.png": try slime(),
                    "assets/drain.png": try WSSMaskBitmap(
                        width: 4, height: 4, uvScale: SIMD2(1, 1), pixels: Data(count: 16)),
                ]))
    }

    // MARK: Preparation and reuse

    func testPreparedSurfaceHasTheOpeningAndOnlyTheNeededTexture() throws {
        let device = try WSSStaticTests().device()
        let (plain, plainMasks) = try puddle(drain: false)
        let reference = try WSSSlimePuddlePrepared.make(
            plain.surface, painted: plainMasks["assets/slime.png"], device: device)
        XCTAssertNil(reference.flowTexture)
        for (field, motion, format, bytes) in [
            (WSSSlimeDrainField.direct, WSSSlimeDrainMotion.waves, MTLPixelFormat.r16Unorm, 2),
            (.smooth, .detail, .rg16Unorm, 4),
        ] {
            let (layer, masks) = try puddle(motion: motion, field: field)
            let prepared = try WSSSlimePuddlePrepared.make(
                layer.surface, painted: masks["assets/slime.png"],
                drained: masks["assets/drain.png"], device: device)
            let flow = try XCTUnwrap(prepared.flowTexture)
            XCTAssertEqual(flow.pixelFormat, format)
            XCTAssertEqual(flow.width, prepared.texture.width)
            XCTAssertEqual(flow.allocatedSize >= flow.width * flow.height * bytes, true)
            // The opening is no material, so a drop on it finds none; elsewhere nothing changed.
            let hole = SIMD2<Float>(150 - 0, 50)
            XCTAssertGreaterThan(prepared.signedDistance(at: hole), 0)
            XCTAssertLessThan(reference.signedDistance(at: hole), 0)
            XCTAssertEqual(
                prepared.signedDistance(at: SIMD2(30, 50)),
                reference.signedDistance(at: SIMD2(30, 50)),
                accuracy: 0.01)
            // Without movement there is no flow texture at all.
            let (still, stillMasks) = try puddle(motion: .none, field: field)
            let fixed = try WSSSlimePuddlePrepared.make(
                still.surface, painted: stillMasks["assets/slime.png"],
                drained: stillMasks["assets/drain.png"], device: device)
            XCTAssertNil(fixed.flowTexture)
            XCTAssertEqual(fixed.distance, prepared.distance)
            withExtendedLifetime(fixed) {}
        }
    }

    func testMaskWithoutEffectLeavesThePuddleAsItWas() throws {
        let device = try WSSStaticTests().device()
        let (plain, plainMasks) = try puddle(drain: false)
        let reference = try WSSSlimePuddlePrepared.make(
            plain.surface, painted: plainMasks["assets/slime.png"], device: device)
        var (layer, masks) = try puddle()
        // Far outside the slime slab, in the margin of the paint area.
        let far = try bitmap { x, y in x < 4 && y < 4 }
        masks["assets/drain.png"] = far
        layer.drainMask = far.definition(path: "assets/drain.png")
        let prepared = try WSSSlimePuddlePrepared.make(
            layer.surface, painted: masks["assets/slime.png"], drained: far, device: device)
        XCTAssertNil(prepared.flowTexture)
        XCTAssertEqual(prepared.distance, reference.distance)
        // So the scene does not start to animate for it.
        XCTAssertFalse(try resources(layer, masks).isAnimated)
    }

    func testStagesAreReusedAndBounded() throws {
        let device = try WSSStaticTests().device()
        let cache = WSSSlimeDrainCache.shared
        cache.purge()
        let start = cache.computations
        let (layer, masks) = try puddle(motion: .waves, field: .smooth)
        func make(_ change: (inout Puddle) -> Void) throws {
            var copy = layer
            change(&copy)
            _ = try WSSSlimePuddlePrepared.make(
                copy.surface, painted: masks["assets/slime.png"],
                drained: masks["assets/drain.png"], device: device)
        }
        try make { _ in }
        XCTAssertEqual(cache.computations.bases - start.bases, 1)
        XCTAssertEqual(cache.computations.flows - start.flows, 1)
        // Lowering, motion and a back and forth of both reuse the solution.
        try make { $0.drain.lowering = 0.5 }
        try make { $0.drain.motion = .none }
        try make { $0.drain.motion = .detail }
        // Speed and structure do not even change the surface.
        var other = layer
        other.drain.speed = 10
        other.drain.detail = 0.3
        XCTAssertEqual(other.surface, layer.surface)
        XCTAssertEqual(cache.computations.flows - start.flows, 1)
        XCTAssertEqual(cache.computations.bases - start.bases, 1)
        // Another field computes once, and switching back is free.
        try make { $0.drain.field = .direct }
        XCTAssertEqual(cache.computations.flows - start.flows, 2)
        try make { _ in }
        try make {
            $0.drain.field = .direct
            $0.drain.lowering = 0.2
        }
        XCTAssertEqual(cache.computations.flows - start.flows, 2)
        XCTAssertEqual(cache.computations.bases - start.bases, 1)
        // The caches stay bounded however many masks follow.
        for x in [60, 90, 120, 170] {
            let moved = try opening(x: x)
            var changed = layer
            changed.drainMask = moved.definition(path: "assets/drain\(x).png")
            _ = try WSSSlimePuddlePrepared.make(
                changed.surface, painted: masks["assets/slime.png"], drained: moved,
                device: device)
        }
        XCTAssertLessThanOrEqual(cache.entries.flows, WSSSlimeDrainCache.flowLimit)
        XCTAssertLessThanOrEqual(cache.entries.bases, WSSSlimeDrainCache.baseLimit)
        cache.purge()
        XCTAssertEqual(cache.entries.flows, 0)
        XCTAssertEqual(cache.bytes, 0)
    }

    func testIdenticalConcurrentRequestsComputeOnce() async throws {
        let device = try WSSStaticTests().device()
        let cache = WSSSlimeDrainCache.shared
        cache.purge()
        let before = cache.computations
        let (layer, masks) = try puddle()
        let slime = try XCTUnwrap(masks["assets/slime.png"])
        let drain = try XCTUnwrap(masks["assets/drain.png"])
        let surface = layer.surface
        await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<4 {
                group.addTask {
                    _ = try WSSSlimePuddlePrepared.make(
                        surface, painted: slime, drained: drain, device: device)
                }
            }
        }
        XCTAssertEqual(cache.computations.flows, before.flows + 1)
        XCTAssertEqual(cache.computations.bases, before.bases + 1)
    }

    func testCancelledPreparationLeavesNoEntryBehind() async throws {
        let device = try WSSStaticTests().device()
        let cache = WSSSlimeDrainCache.shared
        cache.purge()
        let (layer, masks) = try puddle()
        let slime = try XCTUnwrap(masks["assets/slime.png"])
        let drain = try XCTUnwrap(masks["assets/drain.png"])
        let surface = layer.surface
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try WSSSlimePuddlePrepared.make(
                surface, painted: slime, drained: drain, device: device)
        }
        let result = await task.result
        if case .success = result { XCTFail("a cancelled preparation must not finish") }
        XCTAssertEqual(cache.entries.flows, 0)
    }

    // MARK: Rendering

    func testPuddlesWithoutADrainDrawAsBefore() throws {
        // A stored drain mask under the generated shape changes nothing.
        let (plain, plainMasks) = try puddle(drain: false)
        var generated = plain
        generated.shape = .generated
        var withDrain = try puddle().0
        withDrain.shape = .generated
        let a = try render(resources(generated, plainMasks), 1.0)
        let b = try render(resources(withDrain, try puddle().1), 1.0)
        XCTAssertEqual(a, b)
        let still = try resources(plain, plainMasks)
        XCTAssertFalse(still.isAnimated)
        XCTAssertNil(still.slimePuddles[0]?.flowTexture)
    }

    func testDrainShowsTheOpeningAndTheMovementFollowsSceneTime() throws {
        let (plain, plainMasks) = try puddle(drain: false)
        let reference = try render(resources(plain, plainMasks), 0)
        let width = 320
        func luminance(_ data: Data, _ x: Int, _ y: Int) -> Int {
            let i = (y * width + x) * 4
            return Int(data[i]) + Int(data[i + 1]) + Int(data[i + 2])
        }
        for field in WSSSlimeDrainField.allCases {
            let (still, masks) = try puddle(motion: .none, field: field)
            let fixed = try resources(still, masks)
            XCTAssertFalse(fixed.isAnimated, "a static lowering does not animate")
            let a = try render(fixed, 0)
            let b = try render(fixed, 2.5)
            XCTAssertEqual(a, b, "a static lowering has no time")
            XCTAssertGreaterThan(difference(a, reference), 200)
            // The opening shows the background (50 % gray) and no slime.
            let center = Int(160 - 100 + 150)
            XCTAssertEqual(luminance(a, center, 150), luminance(a, 5, 5), accuracy: 6)
            for motion in [WSSSlimeDrainMotion.waves, .detail] {
                let (layer, moving) = try puddle(motion: motion, field: field)
                let value = try resources(layer, moving)
                XCTAssertTrue(value.isAnimated)
                let first = try render(value, 0.3)
                let second = try render(value, 0.9)
                XCTAssertGreaterThan(difference(first, second), 100, "\(field) \(motion)")
                // The same time gives the same picture, also from another preparation.
                XCTAssertEqual(first, try render(resources(layer, moving), 0.3))
                // Nothing moves outside the slime: the corner is untouched.
                for (x, y) in [(5, 5), (315, 195)] {
                    XCTAssertEqual(luminance(first, x, y), luminance(second, x, y))
                }
                // Speed zero freezes it and ends the animation.
                var frozen = layer
                frozen.drain.speed = 0
                let held = try resources(frozen, moving)
                XCTAssertFalse(held.isAnimated)
                XCTAssertEqual(try render(held, 0.3), try render(held, 5))
            }
        }
    }

    func testHiddenOrTransparentPuddleDoesNotAnimate() throws {
        var (layer, masks) = try puddle()
        layer.visible = false
        XCTAssertFalse(try resources(layer, masks).isAnimated)
        layer.visible = true
        layer.configuration.opacity = 0
        XCTAssertFalse(try resources(layer, masks).isAnimated)
        layer.configuration.opacity = 1
        XCTAssertTrue(try resources(layer, masks).isAnimated)
    }

    func testRefractionAndDropsKeepWorkingWithADrain() throws {
        var (layer, masks) = try puddle()
        layer.configuration.refraction = true
        let value = try resources(layer, masks)
        let a = try render(value, 0.5)
        XCTAssertNotEqual(a, try render(value, 1.5))
        // The memory of the surface counts the flow texture.
        let surface = try XCTUnwrap(value.slimePuddles[0])
        XCTAssertGreaterThan(surface.textureBytes, surface.texture.allocatedSize)
    }

    // MARK: Acceptance wallpapers

    /// The three synthetic wallpapers load, prepare the expected drains and move with the
    /// scene clock; `WUPSY_SNAPSHOT` writes frames for a look.
    func testAcceptanceWallpapersLoadAndMove() async throws {
        let helper = WSSEditorLivePreviewTests()
        try await helper.setUp()
        let expected: [(String, puddles: Int, moving: Int)] = [
            ("WSS-Slime-Drain-Mask-Floor-v1", 1, 1),
            ("WSS-Slime-Drain-Mask-Variants-v1", 6, 4),
            ("WSS-Slime-Drain-Mask-Special-v1", 8, 3),
        ]
        for (name, puddles, moving) in expected {
            let loaded = try await helper.project(name)
            let resources = try await WSSStaticPreparation.shared.prepare(loaded.handle.wallpaper)
            XCTAssertEqual(resources.slimePuddles.count, puddles, name)
            XCTAssertEqual(
                resources.slimePuddles.values.filter { $0.flowTexture != nil }.count, moving, name)
            XCTAssertTrue(resources.isAnimated, name)
            if let output = ProcessInfo.processInfo.environment["WUPSY_SNAPSHOT"] {
                for time in [0.0, 1.3] {
                    let bytes = try WSSStormLightingRenderTests().render(
                        resources, time: time, width: Int(loaded.document.canvas.width),
                        height: Int(loaded.document.canvas.height)
                    ).0
                    try Data(bytes).write(
                        to: URL(fileURLWithPath: output + "/\(name)-\(time).bgra"))
                }
            }
        }
        try await helper.tearDown()
    }

    // MARK: Falling drops and openings

    /// A slab of slime with a full-height gap, the opening, at local x 140…160.
    private func gapPuddle(drain: Bool) throws -> (Puddle, [String: WSSMaskBitmap]) {
        var layer = Puddle(transform: .init(center: [160, 100], size: [200, 100]))
        layer.shape = .custom
        layer.mask = try slime().definition(path: "assets/slime.png")
        var masks = ["assets/slime.png": try slime()]
        if drain {
            let gap = try bitmap { x, y in x >= 140 && x < 160 && y > 4 && y < 96 }
            layer.drainMask = gap.definition(path: "assets/drain.png")
            masks["assets/drain.png"] = gap
        }
        layer.configuration.irregularity = 0
        return (layer, masks)
    }

    /// A direct drop above the puddle's list position, falling straight down at `x`.
    private func dropSource(x: Float) -> WSSSceneLayer {
        var layer = WSSSlimeLayer(transform: .init(center: [x, 190], size: [32, 32]))
        layer.configuration.mode = .directDrop
        layer.configuration.distance = 150
        layer.configuration.dropSize = 30
        return .slime(layer)
    }

    private func interaction(drain: Bool, x: Float) throws -> WSSSlimePuddleInteraction {
        let (layer, masks) = try gapPuddle(drain: drain)
        let value = try WSSStaticResources(
            scene: WSSScene(
                width: 320, height: 200, background: SIMD3(0.5, 0.5, 0.5),
                layers: [.slimePuddle(layer), dropSource(x: x)]),
            assets: Masks(masks: masks), device: WSSStaticTests().device())
        return try XCTUnwrap(value.puddleInteraction)
    }

    /// Hits and reactions of the production event path over several drop cycles.
    private func outcome(_ interaction: WSSSlimePuddleInteraction) -> (
        hits: Int, waves: Int, taken: Int
    ) {
        var hits = 0
        for drop in interaction.sources.drops(from: 0, to: 30) where interaction.hit(drop) != nil {
            hits += 1
        }
        var waves = 0
        var taken = 0
        for step in 0..<300 {
            let frame = interaction.frame(at: Double(step) * 0.1)
            waves += frame.waves.values.reduce(0) { $0 + $1.count }
            taken += frame.drops.values.reduce(0) { $0 + $1.count }
        }
        return (hits, waves, taken)
    }

    func testDropOnAnOpeningIsNeitherTakenNorMakesWaves() throws {
        // Local x 150 is the middle of the gap: scene x 160 - 100 + 150.
        let over = outcome(try interaction(drain: true, x: 210))
        XCTAssertEqual(over.hits, 0)
        XCTAssertEqual(over.waves, 0)
        XCTAssertEqual(over.taken, 0)
        // The same path on the same slime without a drain mask meets the solid slab.
        let solid = outcome(try interaction(drain: false, x: 210))
        XCTAssertGreaterThan(solid.hits, 0)
        XCTAssertGreaterThan(solid.waves, 0)
        XCTAssertGreaterThan(solid.taken, 0)
    }

    func testDropBesideAnOpeningIsTakenAsBeforeAndPuddlesWithoutDrainAreUnchanged() throws {
        // Local x 100 lies on slime beside the gap.
        let beside = try interaction(drain: true, x: 160)
        let plain = try interaction(drain: false, x: 160)
        let withDrain = outcome(beside)
        let without = outcome(plain)
        XCTAssertGreaterThan(withDrain.hits, 0)
        XCTAssertEqual(withDrain.hits, without.hits)
        XCTAssertEqual(withDrain.waves, without.waves)
        XCTAssertEqual(withDrain.taken, without.taken)
        // Same drops hit the same points: the opening far away changes nothing.
        let first = try XCTUnwrap(
            beside.sources.drops(from: 0, to: 30).compactMap { drop in
                beside.hit(drop).map { ($0.point, $0.contactTime) }
            }.first)
        let other = try XCTUnwrap(
            plain.sources.drops(from: 0, to: 30).compactMap { drop in
                plain.hit(drop).map { ($0.point, $0.contactTime) }
            }.first)
        XCTAssertEqual(first.0, other.0)
        XCTAssertEqual(first.1, other.1)
    }

    func testDropMeetingTheSlabOnlyBeyondTheOpeningIsTakenThere() throws {
        // Source at x 210 but a gap that does not span the whole height: the drop crosses the
        // opening and is taken only by material further along its path, never inside the gap.
        var (layer, masks) = try gapPuddle(drain: true)
        let gap = try bitmap { x, y in x >= 140 && x < 160 && y > 40 && y < 96 }
        layer.drainMask = gap.definition(path: "assets/drain.png")
        masks["assets/drain.png"] = gap
        let value = try WSSStaticResources(
            scene: WSSScene(
                width: 320, height: 200, background: SIMD3(0.5, 0.5, 0.5),
                layers: [.slimePuddle(layer), dropSource(x: 210)]),
            assets: Masks(masks: masks), device: WSSStaticTests().device())
        let interaction = try XCTUnwrap(value.puddleInteraction)
        let result = outcome(interaction)
        XCTAssertGreaterThan(result.hits, 0)
        for drop in interaction.sources.drops(from: 0, to: 30) {
            guard let hit = interaction.hit(drop) else { continue }
            let local = interaction.puddles[hit.puddle].local(
                drop.origin + drop.direction * hit.point)
            // Sinking happens on slime, never inside the opening.
            XCTAssertFalse(local.x >= 140 && local.x < 160 && local.y > 40 && local.y < 96)
        }
    }

    // MARK: Preparation and lifetime (order G4)

    /// Painted area of the performance scenes: 800 × 400 canvas pixels, slime with a grate of
    /// five slots and a round hole.
    private func largeMasks(shift: Int = 0) throws -> (WSSMaskBitmap, WSSMaskBitmap) {
        func make(_ inside: (Double, Double) -> Bool) throws -> WSSMaskBitmap {
            var pixels = [UInt8](repeating: 0, count: 800 * 400)
            for y in 0..<400 {
                for x in 0..<800 where inside(Double(x), Double(y)) { pixels[y * 800 + x] = 255 }
            }
            return try WSSMaskBitmap(
                width: 800, height: 400, uvScale: SIMD2(1, 1), pixels: Data(pixels))
        }
        let slime = try make { x, y in
            hypot(x - 230, y - 200) < 170 || hypot(x - 520, y - 190) < 150
                || hypot(x - 640, y - 240) < 110
        }
        let drain = try make { x, y in
            let dx = x - Double(shift)
            return (0..<5).contains { i in
                abs(dx - (120 + 26 * Double(i))) < 6 && abs(y - 200) < 70
            } || hypot(dx - 560, y - 170) < 22
        }
        return (slime, drain)
    }

    private func milliseconds(_ body: () throws -> Void) rethrows -> Double {
        let start = ContinuousClock.now
        try body()
        let elapsed = ContinuousClock.now - start
        return Double(elapsed.components.seconds) * 1000
            + Double(elapsed.components.attoseconds) / 1e15
    }

    func testPreparationTimesReuseAndReleaseOfBothFields() throws {
        let device = try WSSStaticTests().device()
        let cache = WSSSlimeDrainCache.shared
        cache.purge()
        let (slime, drain) = try largeMasks()
        var layer = Puddle(transform: .init(center: [1280, 720], size: [800, 400]))
        layer.shape = .custom
        layer.mask = slime.definition(path: "assets/slime.png")
        layer.drainMask = drain.definition(path: "assets/drain.png")
        var kept: [WSSSlimePuddlePrepared] = []
        func step(_ label: String, _ change: (inout Puddle) -> Void) throws -> Double {
            var copy = layer
            change(&copy)
            let before = cache.computations
            var made: WSSSlimePuddlePrepared?
            let time = try milliseconds {
                made = try WSSSlimePuddlePrepared.make(
                    copy.surface, painted: slime, drained: drain, device: device)
            }
            let after = cache.computations
            let flowBytes = made?.flowTexture.map { $0.width * $0.height * 4 } ?? 0
            print(
                "G4METRIC \(label) ms=\(String(format: "%.1f", time)) "
                    + "bases+\(after.bases - before.bases) flows+\(after.flows - before.flows) "
                    + "flowTexture=\(made?.flowTexture.map { "\($0.pixelFormat.rawValue) \($0.width)x\($0.height)" } ?? "none")"
                    + " cacheBytes=\(cache.bytes)")
            _ = flowBytes
            if let made { kept.append(made) }
            return time
        }
        // Plain base without a drain for reference.
        var plain = layer
        plain.drainMask = nil
        let plainTime = try milliseconds {
            _ = try WSSSlimePuddlePrepared.make(plain.surface, painted: slime, device: device)
        }
        print("G4METRIC plain-surface ms=\(String(format: "%.1f", plainTime))")
        cache.purge()
        for field in [WSSSlimeDrainField.smooth, .direct] {
            cache.purge()
            kept.removeAll()
            _ = try step("\(field)-cold-waves") {
                $0.drain.field = field
                $0.drain.motion = .waves
            }
            let flows = cache.computations.flows
            _ = try step("\(field)-lowering-0.5") {
                $0.drain.field = field
                $0.drain.motion = .waves
                $0.drain.lowering = 0.5
            }
            _ = try step("\(field)-motion-none") {
                $0.drain.field = field
                $0.drain.motion = .none
            }
            _ = try step("\(field)-motion-detail") {
                $0.drain.field = field
                $0.drain.motion = .detail
            }
            // Only the first step computed the solution.
            XCTAssertEqual(cache.computations.flows, flows)
        }
        // Speed and structure strength leave the surface untouched: no preparation at all.
        var faster = layer
        faster.drain.speed = 150
        faster.drain.detail = 2
        XCTAssertEqual(faster.surface, layer.surface)

        // Repeated mask changes and field switches stay bounded.
        cache.purge()
        kept.removeAll()
        var peak = 0
        for index in 0..<12 {
            let (_, moved) = try largeMasks(shift: 10 * index)
            var changed = layer
            changed.drainMask = moved.definition(path: "assets/drain\(index).png")
            changed.drain.field = index % 2 == 0 ? .smooth : .direct
            let time = try milliseconds {
                _ = try WSSSlimePuddlePrepared.make(
                    changed.surface, painted: slime, drained: moved, device: device)
            }
            print("G4METRIC repeated-\(index) ms=\(String(format: "%.1f", time))")
            peak = max(peak, cache.bytes)
            XCTAssertLessThanOrEqual(cache.entries.flows, WSSSlimeDrainCache.flowLimit)
            XCTAssertLessThanOrEqual(cache.entries.bases, WSSSlimeDrainCache.baseLimit)
        }
        print("G4METRIC repeated-peak-cache-bytes \(peak)")

        // The prepared surface lives only as long as some consumer holds it.
        let key = layer.surface
        var held: WSSSlimePuddlePrepared? = try WSSSlimePuddlePrepared.make(
            key, painted: slime, drained: drain, device: device)
        let digest = WSSSlimePuddlePrepared.digest(slime) + WSSSlimePuddlePrepared.digest(drain)
        XCTAssertNotNil(WSSSlimePuddlePrepared.cached(key, device: device, digest: digest))
        let weakHeld = { [weak held] in held }
        held = nil
        kept.removeAll()
        XCTAssertNil(weakHeld())
        XCTAssertNil(WSSSlimePuddlePrepared.cached(key, device: device, digest: digest))
    }

    func testIdleDrainStagesAreDroppedAfterTheIdleTime() throws {
        let device = try WSSStaticTests().device()
        let cache = WSSSlimeDrainCache.shared
        cache.purge()
        let (slime, drain) = try largeMasks()
        var layer = Puddle(transform: .init(center: [1280, 720], size: [800, 400]))
        layer.shape = .custom
        layer.mask = slime.definition(path: "assets/slime.png")
        layer.drainMask = drain.definition(path: "assets/drain.png")
        _ = try WSSSlimePuddlePrepared.make(
            layer.surface, painted: slime, drained: drain, device: device)
        XCTAssertEqual(cache.entries.flows, 1)
        XCTAssertGreaterThan(cache.bytes, 0)
        Thread.sleep(forTimeInterval: WSSSlimeDrainCache.idleSeconds + 3)
        XCTAssertEqual(cache.entries.flows, 0)
        XCTAssertEqual(cache.entries.bases, 0)
        XCTAssertEqual(cache.bytes, 0)
    }
}
