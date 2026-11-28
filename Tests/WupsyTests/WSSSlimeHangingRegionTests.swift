import XCTest
import simd

@testable import Wupsy

/// Spawn rectangle of the hanging thread (3.3 D). The region mathematics, canvas
/// gestures and codec are shared with Direct Drop and covered there.
final class WSSSlimeHangingRegionTests: XCTestCase {
    private typealias Timing = WSSSlimeConfiguration.Timing
    private typealias Frame = WSSSlimePrototype.Frame
    // Animation seconds: the filament is retracted, and its pad has faded.
    private let retracted = WSSSlimePrototype.release + WSSSlimePrototype.retractionDuration
    private var gone: Double { retracted + WSSSlimePrototype.padFadeOut }

    private func layer(
        _ timing: Timing = .fixedInterval, width: Float = 200, height: Float = 80,
        rotation: Float = 0, size: Float = 0, time: Float = 0, wait: Float = 0, speed: Float = 1,
        distance: Float = 940, interval: Float? = nil
    ) throws -> WSSSlimeLayer {
        var configuration = WSSSlimeConfiguration()
        configuration.timing = timing
        configuration.speed = speed
        configuration.distance = distance
        configuration.dropSize = 30
        configuration.length = 180
        configuration.sizeVariation = size
        configuration.intervalVariation = time
        configuration.extraWait = wait
        configuration.variationSeed = 7
        configuration.spawnRegion = .rectangle
        configuration.regionWidth = width
        configuration.regionHeight = height
        var transform = WSSSceneDocumentV1.Transform(center: [200, 1100], size: [32, 16])
        transform.rotation = rotation
        var result = WSSSlimeLayer(transform: transform, configuration: configuration)
        // The tightest valid spacing, unless given.
        result.configuration.dropInterval =
            try interval
            ?? result.fixedTiming(transform: result.nativeTransform()).minimumInterval
        return result
    }

    private func drawing(_ layer: WSSSlimeLayer) throws -> WSSSlimePrototype.Placement {
        .init(try layer.nativeTransform(), direction: layer.configuration.direction)
    }

    private func frames(_ layer: WSSSlimeLayer, _ time: Double) throws
        -> WSSSlimePrototype.FixedFrames
    {
        let drawing = try drawing(layer)
        if layer.configuration.timing == .fixedInterval {
            return WSSSlimePrototype.fixedFrames(
                at: time, configuration: layer.configuration, drawing: drawing)
        }
        return .init(
            source: WSSSlimePrototype.hangingThreadFrame(
                at: time, configuration: layer.configuration, drawing: drawing),
            previousDrops: [])
    }

    private func all(_ layer: WSSSlimeLayer, _ time: Double) throws -> [Frame] {
        let value = try frames(layer, time)
        return value.previousDrops + [value.source]
    }

    private func restingStem(_ layer: WSSSlimeLayer) throws -> [SIMD4<Float>] {
        var resting = layer
        resting.configuration.speed = 0
        return try frames(resting, 0).source.stem
    }

    private func distance(_ a: [SIMD4<Float>], _ b: [SIMD4<Float>]) -> Float {
        zip(a, b).map { simd_distance($0, $1) }.max() ?? .infinity
    }

    func testStoredRegionTakesEffectInBothModes() throws {
        var source = try layer()
        XCTAssertTrue(source.configuration.spawnsInRectangle)
        XCTAssertTrue(source.configuration.usesSeed)
        XCTAssertEqual(source.editingTransform.size, [200, 80])
        let hanging = source.configuration
        source.configuration.mode = .directDrop
        XCTAssertTrue(source.configuration.spawnsInRectangle)
        source.configuration.mode = .hangingThread
        XCTAssertEqual(source.configuration, hanging)
        XCTAssertEqual(
            try JSONDecoder().decode(
                WSSSlimeConfiguration.self, from: JSONEncoder().encode(hanging)),
            hanging)
    }

    // Filament, neck, drop and timing are those of the point source. Only the
    // origin, the pad and the kept stub of the previous event differ.
    func testEventsMatchThePointSourceExceptForOriginAndPad() throws {
        for (timing, time, size, wait): (Timing, Float, Float, Float) in [
            (.fixedInterval, 0, 0, 0), (.fixedInterval, 0.5, 0.5, 0),
            (.automaticCycle, 0, 0, 0), (.automaticCycle, 0, 0.5, 9),
        ] {
            for (direction, reach): (Float, Float) in [(180, 940), (33, 940), (180, 24)] {
                var region = try layer(
                    timing, width: 900, height: 300, rotation: 0.7, size: size, time: time,
                    wait: wait, distance: reach)
                region.configuration.direction = direction
                region.configuration.cycleOffset = 0.3
                var point = region
                point.configuration.spawnRegion = .point
                for step in 0..<1500 {
                    let t = Double(step) * 0.043
                    let a = try frames(region, t)
                    let b = try frames(point, t)
                    // Without any variation the point path has no event index; the
                    // two schedules then agree only within floating-point noise.
                    XCTAssertLessThan(distance(a.source.stem, b.source.stem), 0.01)
                    XCTAssertLessThan(simd_distance(a.source.neck, b.source.neck), 0.01)
                    XCTAssertLessThan(simd_distance(a.source.drop, b.source.drop), 0.05)
                    XCTAssertEqual(a.source.visibility, b.source.visibility, accuracy: 0.001)
                    let falling = a.previousDrops.filter { $0.visibility > 0 }
                    XCTAssertEqual(falling.count, b.previousDrops.count)
                    for (x, y) in zip(falling, b.previousDrops) {
                        XCTAssertLessThan(simd_distance(x.drop, y.drop), 0.05)
                        XCTAssertEqual(x.visibility, y.visibility, accuracy: 0.001)
                    }
                }
            }
        }
    }

    func testBothModesShareTheRelativePositions() throws {
        var thread = try layer(rotation: 1.1, interval: 6)
        var direct = thread
        direct.configuration.mode = .directDrop
        for rotation: Float in [0, 1.1] {
            thread.transform.rotation = rotation
            direct.transform.rotation = rotation
            for index in 0..<40 {
                // Both pads are fully visible half a second into the same event.
                let time = Double(index) * 6 + 0.5
                let a = try frames(thread, time).source
                XCTAssertEqual(a.origin, try frames(direct, time).source.origin)
                let drawing = try drawing(thread)
                XCTAssertEqual(
                    a.origin,
                    thread.configuration.spawnOffset(
                        event: UInt64(index), axisX: drawing.regionX, axisY: drawing.regionY))
            }
        }
        // Neither time nor size variation moves an event.
        var varied = thread
        varied.configuration.sizeVariation = 0.5
        varied.configuration.intervalVariation = 0.5
        varied.configuration.dropInterval = 12
        let drawing = try drawing(thread)
        var origins = Set<SIMD2<Float>>()
        for step in 0..<600 {
            origins.insert(try frames(varied, Double(step) * 0.5).source.origin)
        }
        let expected = Set(
            (UInt64(0)..<40).map {
                thread.configuration.spawnOffset(
                    event: $0, axisX: drawing.regionX, axisY: drawing.regionY)
            })
        // 300 scene seconds hold at least 24 events of 6 to 18 s.
        XCTAssertGreaterThanOrEqual(origins.intersection(expected).count, 20)
    }

    // Everything is tracked by its origin: nothing moves or vanishes at once, a pad
    // is only transparent while its filament is the resting stub, and the number of
    // pads and extended filaments per source stays bounded.
    func testPadAndFilamentStayContinuousAtTheirOwnOrigin() throws {
        let maximal: (Timing, Float, Float, Float, Float, Float) = (
            .fixedInterval, 0.5, 0.5, 0, 3, 940
        )
        for (timing, time, size, wait, speed, reach): (Timing, Float, Float, Float, Float, Float)
            in [
                (.fixedInterval, 0, 0, 0, 1, 940), (.fixedInterval, 0, 0, 0, 3, 940), maximal,
                (.fixedInterval, 0, 0, 0, 0.5, 24), (.fixedInterval, 0, 0, 0, 3, 24),
                (.fixedInterval, 0, 0.5, 0, 2, 9159), (.automaticCycle, 0, 0, 0, 1, 940),
                (.automaticCycle, 0, 0.5, 5, 2, 940), (.automaticCycle, 0, 0, 0, 3, 24),
            ]
        {
            var source = try layer(
                timing, size: size, time: time, wait: wait, speed: speed, distance: reach)
            source.configuration.width = 36
            source.configuration.length = 300
            let rest = try restingStem(source)
            var last: [SIMD2<Float>: Frame] = [:]
            var origins = Set<SIMD2<Float>>()
            var padFree = 0
            var mostPads = 0
            // Steps of 6 ms in animation time.
            let step = 0.006 / Double(speed)
            for index in 0..<8000 {
                let current = try all(source, Double(index) * step)
                var next: [SIMD2<Float>: Frame] = [:]
                var extended = 0
                for frame in current where frame.padVisibility > 0 || frame.visibility > 0 {
                    XCTAssertNil(next[frame.origin])
                    next[frame.origin] = frame
                    origins.insert(frame.origin)
                    if frame.padVisibility > 0 {
                        XCTAssertEqual(frame.stem.count, WSSSlimePrototype.segments + 1)
                        let drift = distance(frame.stem, rest)
                        if drift > 0.5 { extended += 1 }
                        if frame.padVisibility < 1 {
                            XCTAssertLessThan(drift, 0.05, "transparent filament at \(index)")
                            XCTAssertEqual(frame.neck.z, 0, accuracy: 0.001)
                        }
                    }
                }
                for origin in Set(last.keys).union(next.keys) {
                    let old = last[origin]
                    let new = next[origin]
                    XCTAssertEqual(
                        old?.padVisibility ?? 0, new?.padVisibility ?? 0, accuracy: 0.05,
                        "pad step at \(index)")
                    if let old, let new, old.padVisibility > 0, new.padVisibility > 0 {
                        XCTAssertLessThan(distance(old.stem, new.stem), 6, "filament \(index)")
                    }
                }
                let pads = next.values.filter { $0.padVisibility > 0 }.count
                XCTAssertLessThanOrEqual(pads, 2)
                XCTAssertLessThanOrEqual(extended, 1)
                XCTAssertLessThanOrEqual(
                    current.count - 1, WSSSlimeLayer.maxFallingPerSource)
                mostPads = max(mostPads, pads)
                if pads == 0 { padFree += 1 }
                last = next
            }
            XCTAssertGreaterThan(origins.count, 3)
            if timing == .automaticCycle {
                XCTAssertLessThanOrEqual(mostPads, 1)
                XCTAssertGreaterThan(padFree, 0)
            } else if time == 0 {
                // The tightest spacing hands over: the old pad fades beside the new one.
                XCTAssertEqual(mostPads, 2)
            }
        }
    }

    func testPadStaysThroughRetractionAndFadesAfterwards() throws {
        for reach: Float in [24, 940] {
            let source = try layer(distance: reach, interval: 60)
            for (age, pad): (Double, Float) in [
                (0, 0), (0.125, 0.5), (0.25, 1), (WSSSlimePrototype.release, 1),
                (retracted - 0.01, 1), (retracted, 1), (retracted + 0.25, 0.5), (gone, 0),
            ] {
                let frame = try frames(source, age).source
                XCTAssertEqual(frame.padVisibility, pad, accuracy: 0.001, "age \(age)")
            }
            XCTAssertNotEqual(
                try frames(source, retracted - 0.2).source.stem, try restingStem(source))
        }
    }

    func testLimitsMatchThePointSourceAndRestsAtZeroSpeed() throws {
        var source = try layer(
            width: 8192, height: 8192, size: 0.5, time: 0.5, speed: 3, distance: 9159)
        var point = source
        point.configuration.spawnRegion = .point
        let transform = try source.nativeTransform()
        XCTAssertEqual(
            source.fixedTiming(transform: transform).minimumInterval,
            point.fixedTiming(transform: transform).minimumInterval)
        XCTAssertEqual(
            try source.fallingCapacity(transform: transform),
            try point.fallingCapacity(transform: transform))
        source.configuration.dropInterval = 0.2
        XCTAssertThrowsError(try source.fallingCapacity(transform: transform))

        for timing in Timing.allCases {
            let resting = try layer(timing, wait: 3, speed: 0, interval: 7)
            for time in [0.0, 12, 1e9] {
                let value = try frames(resting, time)
                XCTAssertEqual(value.source.origin, .zero)
                XCTAssertEqual(value.source.padVisibility, 1)
                XCTAssertEqual(value.source.visibility, 0)
                XCTAssertTrue(value.previousDrops.isEmpty)
            }
        }
        XCTAssertEqual(try frames(layer(), 0).source.padVisibility, 0)
        XCTAssertEqual(try frames(layer(.automaticCycle), 0).source.padVisibility, 0)
    }

    func testFramesAreIndependentOfAccessOrder() throws {
        for timing in Timing.allCases {
            let source = try layer(timing, size: 0.5, time: 0.5, wait: 4)
            let times = stride(from: 0.0, to: 60, by: 0.37).map { $0 } + [1e9 + 0.25, 1e20]
            let forward = try times.map { try all(source, $0) }
            _ = try all(source, 1e12)
            for (index, time) in times.enumerated().reversed() {
                XCTAssertEqual(try all(source, time), forward[index])
            }
        }
    }

    // Pixels: the filament is drawn like a point source moved to its origin, the
    // previous pad fades on, and nothing else is drawn.
    func testMetalDrawsFilamentAndRetractionAtTheirOwnOrigin() throws {
        let device = try WSSStaticTests().device()
        func pixels(_ layer: WSSSlimeLayer, time: Double) throws -> Data {
            let scene = WSSScene(
                width: 640, height: 1200, background: [0.2, 0.25, 0.3], layers: [.slime(layer)])
            let resources = try WSSStaticResources(
                scene: scene, assets: WSSStaticTests.Assets(values: [:]), device: device)
            return try WSSCloudsTests().render(resources, time: time, width: 640, height: 1200).0
        }
        func difference(_ a: Data, _ b: Data) -> Int {
            zip(a, b).map { abs(Int($0) - Int($1)) }.max() ?? 255
        }
        var source = try layer(width: 300, height: 100, interval: 100)
        source.transform.center = [320, 1000]
        let drawing = try drawing(source)
        let value = source.configuration.spawnOffset(
            event: 0, axisX: drawing.regionX, axisY: drawing.regionY)
        var point = source
        point.configuration.spawnRegion = .point
        point.transform.center = [320 + value.x, 1000 + value.y]
        // Growing filament, hanging drop, and retraction after the release.
        for time in [1.5, 3.5, 4.2] {
            XCTAssertLessThanOrEqual(
                difference(try pixels(source, time: time), try pixels(point, time: time)), 2,
                "time \(time)")
        }
        // The point keeps its pad, the event of the region has none left.
        XCTAssertGreaterThan(
            difference(try pixels(source, time: 6), try pixels(point, time: 6)), 20)
        let empty = try pixels(source, time: 0)
        XCTAssertEqual(try pixels(source, time: 60), empty)
        XCTAssertEqual(Set(stride(from: 0, to: empty.count, by: 4).map { empty[$0] }).count, 1)
    }

    func testFixtureLoadsAndShowsItsComparisons() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Test-Wallpaper/WSS-Slime-Hanging-Region-v1/scene.wss.json")
        let model = try WSSSceneDocumentV1.decode(data: Data(contentsOf: url))
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: model.encoded()), model)
        let scene = try model.scene()
        XCTAssertNoThrow(try scene.validate())
        let sources = scene.layers.compactMap { node -> WSSSlimeLayer? in
            guard case .slime(let layer) = node else { return nil }
            return layer
        }
        XCTAssertEqual(sources.count, 12)
        XCTAssertFalse(sources[0].configuration.spawnsInRectangle)
        var mostFalling = 0
        for step in 0..<400 {
            let time = Double(step) * 0.17
            XCTAssertEqual(try all(sources[7], time), try all(sources[8], time))
            mostFalling = max(
                mostFalling,
                try frames(sources[5], time).previousDrops.filter {
                    $0.visibility > 0
                }.count)
        }
        XCTAssertGreaterThanOrEqual(mostFalling, 2)
        XCTAssertNotEqual(try all(sources[7], 3.1), try all(sources[9], 3.1))
        XCTAssertEqual(sources[10].editingTransform, sources[11].editingTransform)
    }
}
