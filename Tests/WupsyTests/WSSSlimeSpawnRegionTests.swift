import AppKit
import SwiftUI
import XCTest
import simd

@testable import Wupsy

final class WSSSlimeSpawnRegionTests: XCTestCase {
    private typealias Mode = WSSSlimeConfiguration.Mode
    private typealias Timing = WSSSlimeConfiguration.Timing
    private typealias Frame = WSSSlimePrototype.Frame

    private func layer(
        _ timing: Timing = .fixedInterval, width: Float = 200, height: Float = 80,
        rotation: Float = 0, size: Float = 0, time: Float = 0, wait: Float = 0, seed: UInt32 = 7,
        region: WSSSlimeConfiguration.SpawnRegion = .rectangle
    ) -> WSSSlimeLayer {
        var configuration = WSSSlimeConfiguration()
        configuration.mode = .directDrop
        configuration.timing = timing
        configuration.speed = 2
        configuration.dropInterval = 1.2
        configuration.distance = 940
        configuration.dropSize = 30
        configuration.sizeVariation = size
        configuration.intervalVariation = time
        configuration.extraWait = wait
        configuration.variationSeed = seed
        configuration.spawnRegion = region
        configuration.regionWidth = width
        configuration.regionHeight = height
        var transform = WSSSceneDocumentV1.Transform(center: [200, 1100], size: [32, 16])
        transform.rotation = rotation
        return .init(transform: transform, configuration: configuration)
    }

    private func drawing(_ layer: WSSSlimeLayer) throws -> WSSSlimePrototype.Placement {
        .init(try layer.nativeTransform(), direction: layer.configuration.direction)
    }

    /// The source and earlier drops, for either timing.
    private func frames(_ layer: WSSSlimeLayer, _ time: Double) throws
        -> WSSSlimePrototype.FixedFrames
    {
        let drawing = try drawing(layer)
        if layer.configuration.timing == .fixedInterval {
            return WSSSlimePrototype.fixedFrames(
                at: time, configuration: layer.configuration, drawing: drawing)
        }
        return .init(
            source: WSSSlimePrototype.directDropFrame(
                at: time, configuration: layer.configuration, drawing: drawing),
            previousDrops: [])
    }

    private func all(_ layer: WSSSlimeLayer, _ time: Double) throws -> [Frame] {
        let value = try frames(layer, time)
        return value.previousDrops + [value.source]
    }

    private func offset(_ layer: WSSSlimeLayer, _ index: UInt64) throws -> SIMD2<Float> {
        let drawing = try drawing(layer)
        return layer.configuration.spawnOffset(
            event: index, axisX: drawing.regionX, axisY: drawing.regionY)
    }

    // Persisted contract. A failure means saved patterns would change.
    func testPositionStreamGoldenValues() {
        XCTAssertEqual(WSSSlimeSchedule.Stream.positionX.rawValue, 0x534C_5058)
        XCTAssertEqual(WSSSlimeSchedule.Stream.positionY.rawValue, 0x534C_5059)
        // Computed independently from the documented SplitMix64 formula.
        func reference(_ seed: UInt32, _ stream: UInt32, _ index: UInt64) -> Double {
            var z = (UInt64(seed) << 32 | UInt64(stream)) &+ index &* 0x9E37_79B9_7F4A_7C15
            z = z &+ 0x9E37_79B9_7F4A_7C15
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / 9_007_199_254_740_992
        }
        for (stream, golden): (WSSSlimeSchedule.Stream, [(UInt32, UInt64, UInt64)]) in [
            (
                .positionX,
                [
                    (1, 0, 5_290_662_596_222_159),
                    (1, 1, 5_281_796_724_875_272),
                    (1, 2, 5_003_360_906_838_363),
                    (2, 0, 4_575_961_969_498_254),
                    (.max, 0, 98_908_540_947_418),
                    (1, 1_000_000, 5_524_150_171_103_703),
                    (1, 1 << 53, 7_043_966_109_793_146),
                    (42, 7, 8_362_622_197_279_378),
                ]
            ),
            (
                .positionY,
                [
                    (1, 0, 3_608_418_200_925_926),
                    (1, 1, 4_920_586_782_737_602),
                    (1, 2, 7_457_136_304_587_781),
                    (2, 0, 5_374_584_275_295_773),
                    (.max, 0, 6_879_114_527_468_132),
                    (1, 1_000_000, 2_270_648_408_601_273),
                    (1, 1 << 53, 4_792_534_661_358_986),
                    (42, 7, 4_732_925_072_492_553),
                ]
            ),
        ] {
            for (seed, index, bits) in golden {
                let sample = WSSSlimeSchedule.sample(seed: seed, stream: stream, index: index)
                XCTAssertEqual(sample, Double(bits) / 9_007_199_254_740_992)
                XCTAssertEqual(sample, reference(seed, stream.rawValue, index))
            }
        }
    }

    func testPositionsFillTheRotatedRegionUniformly() throws {
        for rotation: Float in [0, 0.5, .pi / 2, 2.4, -1.1] {
            for (width, height): (Float, Float) in [(4, 4), (200, 6), (6, 200), (8192, 8192)] {
                let source = layer(width: width, height: height, rotation: rotation)
                let drawing = try drawing(source)
                var quadrants = [0, 0, 0, 0]
                var low = SIMD2<Float>(repeating: .infinity)
                var high = SIMD2<Float>(repeating: -.infinity)
                for index in UInt64(0)..<8000 {
                    let value = try offset(source, index)
                    let local = SIMD2(
                        simd_dot(value, SIMD2(cos(rotation), sin(rotation))) / width,
                        simd_dot(value, SIMD2(-sin(rotation), cos(rotation))) / height)
                    XCTAssertEqual(drawing.regionX.x, cos(rotation), accuracy: 1e-5)
                    low = simd_min(low, local)
                    high = simd_max(high, local)
                    quadrants[(local.x < 0 ? 0 : 1) + (local.y < 0 ? 0 : 2)] += 1
                }
                XCTAssertGreaterThanOrEqual(low.min(), -0.5001)
                XCTAssertLessThanOrEqual(high.max(), 0.5001)
                XCTAssertLessThan(low.max(), -0.495)
                XCTAssertGreaterThan(high.min(), 0.495)
                XCTAssertTrue(quadrants.allSatisfy { (1850...2150).contains($0) }, "\(quadrants)")
            }
        }
    }

    func testPositionTimeAndSizeAreIndependent() throws {
        let base = layer()
        var varied = base
        varied.configuration.timing = .automaticCycle
        varied.configuration.intervalVariation = 0.5
        varied.configuration.extraWait = 9
        varied.configuration.sizeVariation = 0.5
        varied.configuration.dropInterval = 33
        varied.configuration.cycleOffset = 0.7
        var other = base
        other.configuration.variationSeed = 8
        for index in UInt64(0)..<500 {
            XCTAssertEqual(try offset(varied, index), try offset(base, index))
            XCTAssertNotEqual(try offset(other, index), try offset(base, index))
            // Region size and rotation leave the size stream alone.
            var region = varied
            region.configuration.regionWidth = 900
            region.transform.rotation = 1
            XCTAssertEqual(
                region.configuration.sized(event: index).dropSize,
                varied.configuration.sized(event: index).dropSize)
            XCTAssertEqual(
                varied.configuration.sized(event: index).dropSize,
                {
                    var point = varied.configuration
                    point.spawnRegion = .point
                    return point.sized(event: index).dropSize
                }())
        }
    }

    // Position changes nothing but the origin and the pad: shape, travel, direction
    // and timing are those of the point source, for every timing and variation.
    func testEventsMatchThePointSourceExceptForOriginAndPad() throws {
        for (timing, time, size, wait): (Timing, Float, Float, Float) in [
            (.fixedInterval, 0, 0, 0), (.fixedInterval, 0.5, 0.5, 0),
            (.automaticCycle, 0, 0, 0), (.automaticCycle, 0, 0.5, 9),
        ] {
            for direction: Float in [180, 90, 33] {
                var region = layer(
                    timing, width: 900, height: 300, rotation: 0.7, size: size, time: time,
                    wait: wait)
                region.configuration.direction = direction
                region.configuration.cycleOffset = 0.3
                var point = region
                point.configuration.spawnRegion = .point
                for step in 0..<900 {
                    let t = Double(step) * 0.043
                    let a = try frames(region, t)
                    let b = try frames(point, t)
                    for drop in b.previousDrops + [b.source] {
                        XCTAssertEqual(drop.origin, .zero)
                        XCTAssertEqual(drop.padVisibility, 1)
                    }
                    XCTAssertEqual(a.source.drop.z, b.source.drop.z, accuracy: 0.01)
                    XCTAssertEqual(a.source.drop.w, b.source.drop.w, accuracy: 0.01)
                    XCTAssertEqual(a.source.drop.x, b.source.drop.x, accuracy: 0.01)
                    XCTAssertEqual(a.source.drop.y, b.source.drop.y, accuracy: 0.05)
                    XCTAssertEqual(a.source.visibility, b.source.visibility, accuracy: 0.001)
                    let falling = a.previousDrops.filter { $0.visibility > 0 }
                    XCTAssertEqual(falling.count, b.previousDrops.count)
                    for (x, y) in zip(falling, b.previousDrops) {
                        XCTAssertEqual(x.drop.y, y.drop.y, accuracy: 0.05)
                        XCTAssertEqual(x.visibility, y.visibility, accuracy: 0.001)
                    }
                }
            }
        }
    }

    // Every visible thing is tracked by its origin: none moves, appears or
    // disappears at once, and the pad always fades with its own event.
    func testNoOriginJumpsAndNoPersistentPad() throws {
        for (timing, time, wait, speed): (Timing, Float, Float, Float) in [
            (.fixedInterval, 0, 0, 2), (.fixedInterval, 0.5, 0, 1), (.automaticCycle, 0, 0, 1),
            (.automaticCycle, 0, 5, 2),
        ] {
            var source = layer(timing, time: time, wait: wait)
            source.configuration.speed = speed
            let transform = try source.nativeTransform()
            if timing == .fixedInterval {
                // The tightest valid spacing: the next drop starts right after a release.
                source.configuration.dropInterval =
                    source.fixedTiming(transform: transform).minimumInterval
            }
            var last: [SIMD2<Float>: Frame] = [:]
            var origins = Set<SIMD2<Float>>()
            var padFree = 0
            for step in 0..<20_000 {
                let current = try all(source, Double(step) * 0.002)
                var next: [SIMD2<Float>: Frame] = [:]
                for frame in current where frame.padVisibility > 0 || frame.visibility > 0 {
                    XCTAssertNil(next[frame.origin])
                    next[frame.origin] = frame
                    origins.insert(frame.origin)
                }
                for origin in Set(last.keys).union(next.keys) {
                    XCTAssertEqual(
                        last[origin]?.padVisibility ?? 0, next[origin]?.padVisibility ?? 0,
                        accuracy: 0.03, "pad step at \(step)")
                    XCTAssertEqual(
                        last[origin]?.visibility ?? 0, next[origin]?.visibility ?? 0,
                        accuracy: 0.15, "drop step at \(step)")
                }
                XCTAssertLessThanOrEqual(next.values.filter { $0.padVisibility > 0 }.count, 2)
                if !next.values.contains(where: { $0.padVisibility > 0 }) { padFree += 1 }
                last = next
            }
            XCTAssertGreaterThan(origins.count, 5)
            XCTAssertGreaterThan(padFree, 0)
        }
    }

    // A slow cycle and a short fall: the pad outlasts the drop and still fades.
    func testPadFadesAfterAFallShorterThanTheFade() throws {
        var source = layer()
        source.configuration.speed = 0.1
        source.configuration.distance = 24
        source.configuration.dropInterval = try XCTUnwrap(
            source.fixedTiming(transform: source.nativeTransform())
        ).minimumInterval
        var last: Float = 0
        let interval = Double(source.configuration.dropInterval)
        for step in 0..<3000 {
            let time = interval + Double(step) * 0.002
            let first = try offset(source, 0)
            let pad = try all(source, time).first { $0.origin == first }?.padVisibility ?? 0
            if step > 0 { XCTAssertEqual(pad, last, accuracy: 0.02) }
            last = pad
        }
        XCTAssertEqual(last, 0)
    }

    func testOverlapLimitsRestAndZeroSpeed() throws {
        var source = layer(width: 8192, height: 8192, size: 0.5, time: 0.5)
        source.configuration.distance = 6000
        var point = source
        point.configuration.spawnRegion = .point
        let transform = try source.nativeTransform()
        let minimum = source.fixedTiming(transform: transform).minimumInterval
        XCTAssertEqual(minimum, point.fixedTiming(transform: transform).minimumInterval)
        source.configuration.dropInterval = minimum
        point.configuration.dropInterval = minimum
        let capacity = try source.fallingCapacity(transform: transform)
        XCTAssertEqual(capacity, try point.fallingCapacity(transform: transform))
        XCTAssertLessThanOrEqual(capacity, WSSSlimeLayer.maxFallingPerSource)
        var distinct = 0
        for step in 0..<3000 {
            let drops = try frames(source, Double(step) * 0.07).previousDrops
            XCTAssertLessThanOrEqual(drops.count, WSSSlimeLayer.maxFallingPerSource)
            XCTAssertEqual(Set(drops.map(\.origin)).count, drops.count)
            distinct = max(distinct, drops.count)
        }
        XCTAssertGreaterThan(distinct, 2)

        for timing in Timing.allCases {
            var resting = layer(timing, wait: 3)
            resting.configuration.speed = 0
            for time in [0.0, 12, 1e9] {
                let value = try frames(resting, time)
                XCTAssertEqual(value.source.origin, .zero)
                XCTAssertEqual(value.source.padVisibility, 1)
                XCTAssertEqual(value.source.visibility, 0)
                XCTAssertTrue(value.previousDrops.isEmpty)
            }
        }
        // Nothing is shown at the source before the first drop begins.
        XCTAssertEqual(try frames(layer(.automaticCycle), 0).source.padVisibility, 0)
        XCTAssertEqual(try frames(layer(), 0).source.padVisibility, 0)
    }

    func testFramesAreIndependentOfAccessOrder() throws {
        for timing in Timing.allCases {
            let source = layer(timing, size: 0.5, time: 0.5, wait: 4)
            let times = stride(from: 0.0, to: 60, by: 0.37).map { $0 } + [1e9 + 0.25, 1e20]
            let forward = try times.map { try all(source, $0) }
            _ = try all(source, 1e12)
            for (index, time) in times.enumerated().reversed() {
                XCTAssertEqual(try all(source, time), forward[index])
            }
        }
    }

    func testHangingThreadKeepsButIgnoresTheRegion() throws {
        for timing in Timing.allCases {
            var hanging = layer(timing)
            hanging.configuration.mode = .hangingThread
            hanging.configuration.dropInterval = 7
            var point = hanging
            point.configuration.spawnRegion = .point
            XCTAssertFalse(hanging.configuration.usesSeed)
            XCTAssertEqual(hanging.editingTransform, hanging.transform)
            let drawing = try drawing(hanging)
            for time in stride(from: 0.0, to: 30, by: 0.31) {
                if timing == .fixedInterval {
                    let a = WSSSlimePrototype.fixedFrames(
                        at: time, configuration: hanging.configuration, drawing: drawing)
                    let b = WSSSlimePrototype.fixedFrames(
                        at: time, configuration: point.configuration, drawing: drawing)
                    XCTAssertEqual(a.source, b.source)
                    XCTAssertEqual(a.previousDrops, b.previousDrops)
                } else {
                    XCTAssertEqual(
                        WSSSlimePrototype.frame(at: time, configuration: hanging.configuration),
                        WSSSlimePrototype.frame(at: time, configuration: point.configuration))
                }
            }
        }
    }

    func testCanvasEditingChangesOnlyTheRegionAnchorAndRotation() throws {
        var source = layer(width: 200, height: 80, rotation: 0.4)
        XCTAssertEqual(source.editingTransform.size, [200, 80])
        XCTAssertEqual(source.editingTransform.center, source.transform.center)
        XCTAssertEqual(source.editingTransform.rotation, 0.4)
        let pad = source.transform

        var corner = WSSCanvasGesture(
            kind: .scale(2, independent: true), transform: source.editingTransform,
            start: try source.editingTransform.native().point(SIMD2(0.5, 0.5)))
        let native = try source.editingTransform.native()
        try source.applyEditingTransform(
            corner.transform(at: native.point(SIMD2(1, 0.75))))
        XCTAssertEqual(source.configuration.regionWidth, 300, accuracy: 0.01)
        XCTAssertEqual(source.configuration.regionHeight, 100, accuracy: 0.01)
        XCTAssertEqual(source.transform.size, pad.size)
        XCTAssertEqual(source.transform.scale, pad.scale)
        XCTAssertEqual(source.transform.rotation, pad.rotation)
        XCTAssertEqual(source.configuration.dropSize, 30)
        XCTAssertEqual(source.configuration.direction, 180)

        var edited = source.editingTransform
        edited.center = [500, 600]
        edited.rotation = 1.2
        try source.applyEditingTransform(edited)
        XCTAssertEqual(source.transform.center, [500, 600])
        XCTAssertEqual(source.transform.rotation, 1.2)

        let before = source
        for invalid: [Float] in [[3, 50], [50, 8193]] {
            var rejected = source.editingTransform
            rejected.size = invalid
            XCTAssertThrowsError(try source.applyEditingTransform(rejected))
        }
        XCTAssertEqual(source, before)

        var point = layer(region: .point)
        XCTAssertEqual(point.editingTransform, point.transform)
        var moved = point.transform
        moved.scale = [2, 2]
        try point.applyEditingTransform(moved)
        XCTAssertEqual(point.transform, moved)
        XCTAssertEqual(point.configuration.regionWidth, 200)
    }

    func testCodecLocalizationAndFixture() throws {
        func json(_ configuration: WSSSlimeConfiguration) throws -> [String: Any] {
            try XCTUnwrap(
                JSONSerialization.jsonObject(with: JSONEncoder().encode(configuration))
                    as? [String: Any])
        }
        func decode(_ value: [String: Any]) throws -> WSSSlimeConfiguration {
            try JSONDecoder().decode(
                WSSSlimeConfiguration.self, from: JSONSerialization.data(withJSONObject: value))
        }
        let legacy = try json(.init())
        for key in ["spawnRegion", "regionWidth", "regionHeight", "variationSeed"] {
            XCTAssertNil(legacy[key], key)
        }
        XCTAssertEqual(try decode(legacy).spawnRegion, .point)
        var configuration = WSSSlimeConfiguration()
        configuration.spawnRegion = .rectangle
        XCTAssertNotNil(try json(configuration)["variationSeed"])
        XCTAssertNil(try json(configuration)["regionWidth"])
        XCTAssertEqual(try decode(json(configuration)), configuration)
        configuration.regionWidth = 4
        configuration.regionHeight = 8192
        XCTAssertEqual(try decode(json(configuration)), configuration)
        // Stored values survive switching back to a point.
        configuration.spawnRegion = .point
        XCTAssertEqual(try decode(json(configuration)), configuration)
        for key in ["regionWidth", "regionHeight"] {
            for value: Any in [3.9, 8193, NSNull(), "20"] {
                var object = legacy
                object[key] = value
                XCTAssertThrowsError(try decode(object), "\(key) \(value)")
            }
        }
        var invalid = legacy
        invalid["spawnRegion"] = "circle"
        XCTAssertThrowsError(try decode(invalid))

        for (key, de, en) in [
            ("spawnRegion", "Startregion", "Spawn Region"), ("point", "Punkt", "Point"),
            ("rectangle", "Rechteck", "Rectangle"),
            ("regionWidth", "Regionsbreite (px)", "Region Width (px)"),
            ("regionHeight", "Regionshöhe (px)", "Region Height (px)"),
        ] {
            XCTAssertEqual(Localization.string(key: "editor.slime." + key, language: "de"), de)
            XCTAssertEqual(Localization.string(key: "editor.slime." + key, language: "en"), en)
        }
        for key in ["regionHelp", "regionTransformHelp"] {
            for language in ["de", "en"] {
                XCTAssertNotEqual(
                    Localization.string(key: "editor.slime." + key, language: language),
                    "editor.slime." + key)
            }
        }

        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Test-Wallpaper/WSS-Slime-Spawn-Region-v1/scene.wss.json")
        let model = try WSSSceneDocumentV1.decode(data: Data(contentsOf: url))
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: model.encoded()), model)
        let scene = try model.scene()
        XCTAssertNoThrow(try scene.validate())
        let sources = scene.layers.compactMap { node -> WSSSlimeLayer? in
            guard case .slime(let layer) = node else { return nil }
            return layer
        }
        XCTAssertEqual(sources.count, 11)
        for time in [3.7, 12.1, 47.9] {
            XCTAssertEqual(try all(sources[3], time), try all(sources[4], time))
            XCTAssertNotEqual(try all(sources[3], time), try all(sources[5], time))
        }
    }

    // Pixels, not just frames: the drop appears at its origin, equal to a point
    // source moved there, and no editing aid is drawn.
    func testMetalDrawsEachEventAtItsOwnOrigin() throws {
        let device = try WSSStaticTests().device()
        func pixels(_ layer: WSSSlimeLayer, time: Double) throws -> Data {
            let scene = WSSScene(
                width: 640, height: 1200, background: [0.2, 0.25, 0.3], layers: [.slime(layer)])
            let resources = try WSSStaticResources(
                scene: scene, assets: WSSStaticTests.Assets(values: [:]), device: device)
            return try WSSCloudsTests().render(resources, time: time, width: 640, height: 1200).0
        }
        // Event 0 fully formed, before its release: pad and drop at full coverage.
        var source = layer(width: 300, height: 100)
        source.transform.center = [320, 1000]
        source.configuration.speed = 1
        source.configuration.dropInterval = 100
        var point = source
        point.configuration.spawnRegion = .point
        // The rectangle at integer offsets, so that both rasterize identically.
        let value = try offset(source, 0)
        point.transform.center = [320 + value.x, 1000 + value.y]
        let a = try pixels(source, time: 0.849)
        let b = try pixels(point, time: 0.849)
        XCTAssertLessThanOrEqual(
            zip(a, b).map { abs(Int($0) - Int($1)) }.max() ?? 255, 2)
        // After the pad faded only the drop remains: fewer covered pixels.
        let late = try pixels(source, time: 2)
        let latePoint = try pixels(point, time: 2)
        XCTAssertNotEqual(late, latePoint)
        // Before the first event and long after the only fall nothing is drawn.
        let empty = try pixels(source, time: 0)
        XCTAssertEqual(try pixels(source, time: 60), empty)
        XCTAssertEqual(Set(stride(from: 0, to: empty.count, by: 4).map { empty[$0] }).count, 1)

        var overlapping = layer(width: 500, height: 80, size: 0.5)
        overlapping.transform.center = [320, 1100]
        let first = try pixels(overlapping, time: 11.3)
        XCTAssertEqual(try pixels(overlapping, time: 11.3), first)
        overlapping.configuration.variationSeed = 8
        XCTAssertNotEqual(try pixels(overlapping, time: 11.3), first)
    }

    @MainActor func testInspectorSeedVisibilityUndoDuplicateCanvasAndReopen() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        do {
            let doc = try XCTUnwrap(helper.doc)
            try doc.addSlime()
            let id = try XCTUnwrap(doc.selection?.layer)
            let host = NSHostingView(rootView: WSSSlimeParameterControls(document: doc, layer: id))
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 440, height: 1100),
                styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.orderFrontRegardless()
            defer { window.close() }

            func field(_ view: NSView, key: String) -> NSTextField? {
                if let field = view as? NSTextField,
                    field.accessibilityLabel() == WSSSlimeText.text(key)
                {
                    return field
                }
                return view.subviews.lazy.compactMap { field($0, key: key) }.first
            }
            func expect(region: Bool, seed: Bool) async throws {
                for _ in 0..<100 {
                    host.layoutSubtreeIfNeeded()
                    if (field(host, key: "regionWidth") != nil) == region,
                        (field(host, key: "regionHeight") != nil) == region,
                        (field(host, key: "variationSeed") != nil) == seed
                    {
                        return
                    }
                    try await Task.sleep(for: .milliseconds(10))
                }
                XCTFail("Expected region \(region) seed \(seed)")
            }
            func change(_ body: (inout WSSSlimeConfiguration) -> Void) throws {
                try doc.changeSlime(id, name: "Change") { body(&$0.configuration) }
            }

            for timing in Timing.allCases {
                try change {
                    $0.timing = timing
                    $0.dropInterval = 12
                    $0.mode = .directDrop
                    $0.spawnRegion = .point
                }
                try await expect(region: false, seed: false)
                try change { $0.spawnRegion = .rectangle }
                try await expect(region: true, seed: true)
                try change { $0.mode = .hangingThread }
                try await expect(region: false, seed: false)
                XCTAssertEqual(doc.slimeLayer(id)?.configuration.spawnRegion, .rectangle)
            }
            try change { $0.mode = .directDrop }
            try await expect(region: true, seed: true)
            let input = try XCTUnwrap(field(host, key: "regionWidth"))
            let width = try XCTUnwrap(input.delegate as? WSSParameterTextField.Coordinator)
            input.stringValue = "3"
            XCTAssertFalse(width.accept(input))
            input.stringValue = "333"
            XCTAssertTrue(width.accept(input))
            XCTAssertEqual(doc.slimeLayer(id)?.configuration.regionWidth, 333)

            // A canvas edit is one undo step on the region and leaves the pad alone.
            let original = try XCTUnwrap(doc.slimeLayer(id))
            XCTAssertTrue(doc.activateTransformMode(id))
            XCTAssertTrue(doc.beginCanvasTransform(id, kind: .scale(2, independent: true)))
            var edited = original.editingTransform
            edited.size = [500, 60]
            try doc.updateCanvasTransform(edited)
            doc.endCanvasTransform()
            XCTAssertEqual(doc.slimeLayer(id)?.configuration.regionWidth, 500)
            XCTAssertEqual(doc.slimeLayer(id)?.configuration.regionHeight, 60)
            XCTAssertEqual(doc.slimeLayer(id)?.transform.size, original.transform.size)
            doc.undoManager.undo()
            XCTAssertEqual(doc.slimeLayer(id), original)
            doc.undoManager.redo()
            XCTAssertEqual(doc.slimeLayer(id)?.configuration.regionWidth, 500)

            try change { $0.variationSeed = 4_294_967_295 }
            let configured = try XCTUnwrap(doc.slimeLayer(id)?.configuration)
            try change { $0.spawnRegion = .point }
            doc.undoManager.undo()
            XCTAssertEqual(doc.slimeLayer(id)?.configuration, configured)
            try await doc.duplicateLayer(id)
            let copy = try XCTUnwrap(doc.selection?.layer)
            XCTAssertEqual(doc.slimeLayer(copy)?.configuration, configured)
            await doc.waitForPreview()
            let expected = doc.state.workingModel
            let saved = await doc.save()
            XCTAssertTrue(saved)
            let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
            XCTAssertEqual(reopened.document, expected)
        } catch {
            try await helper.tearDown()
            throw error
        }
        try await helper.tearDown()
    }
}
