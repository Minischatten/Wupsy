import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

final class WSSSlimeVariationTests: XCTestCase {
    private func layer(
        _ mode: WSSSlimeConfiguration.Mode = .directDrop,
        timing: WSSSlimeConfiguration.Timing = .fixedInterval, variation: Float = 0.5,
        wait: Float = 0, seed: UInt32 = 7
    ) -> WSSSlimeLayer {
        var configuration = WSSSlimeConfiguration()
        configuration.mode = mode
        configuration.timing = timing
        configuration.speed = 2
        configuration.dropInterval = mode == .directDrop ? 1.2 : 5
        configuration.distance = 940
        configuration.intervalVariation = variation
        configuration.extraWait = wait
        configuration.variationSeed = seed
        return .init(
            transform: .init(center: [150, 1100], size: [32, 16]), configuration: configuration)
    }

    private func drawing(_ layer: WSSSlimeLayer) throws -> WSSSlimePrototype.Placement {
        .init(try layer.nativeTransform(), direction: layer.configuration.direction)
    }

    private func fixed(_ layer: WSSSlimeLayer, _ time: Double) throws
        -> WSSSlimePrototype.FixedFrames
    {
        WSSSlimePrototype.fixedFrames(
            at: time, configuration: layer.configuration, drawing: try drawing(layer))
    }

    private func automatic(_ layer: WSSSlimeLayer, _ time: Double) throws
        -> WSSSlimePrototype.Frame
    {
        let drawing = try drawing(layer)
        if layer.configuration.mode == .directDrop {
            return WSSSlimePrototype.directDropFrame(
                at: time, configuration: layer.configuration, drawing: drawing)
        }
        return WSSSlimePrototype.frame(
            at: time, configuration: layer.configuration, anchorTilt: drawing.anchorTilt,
            longitudinalScale: drawing.longitudinalScale)
    }

    // Persisted contract. A failure means saved patterns would change.
    func testHashGoldenValues() {
        for (seed, index, bits): (UInt32, UInt64, UInt64) in [
            (1, 0, 7_395_374_970_694_791), (1, 1, 8_969_022_651_269_424),
            (1, 2, 4_641_747_483_592_470), (2, 0, 5_382_024_644_197_679),
            (.max, 0, 6_549_161_034_328_694), (1, 1_000_000, 5_929_473_493_675_957),
            (1, 1 << 53, 8_934_636_217_264_000), (42, 7, 5_896_546_928_391_978),
        ] {
            XCTAssertEqual(
                WSSSlimeSchedule.sample(seed: seed, stream: .time, index: index),
                Double(bits) / 9_007_199_254_740_992)
        }
        XCTAssertEqual(WSSSlimeSchedule.Stream.time.rawValue, 0x534C_544D)
    }

    func testGapBoundsMeanAndNoDrift() {
        for seed: UInt32 in [0, 1, 7, .max] {
            for variation in [0.2, 0.5] {
                let interval = 5.0
                let schedule = WSSSlimeSchedule(
                    period: interval, offset: 0.3, amplitude: variation * interval / 2, seed: seed)
                func time(_ k: UInt64) -> Double {
                    (Double(k) - 0.3) * interval + schedule.shift(k)
                }
                var smallest = Double.infinity
                var largest = 0.0
                let count: UInt64 = 100_000
                for k in 0..<count {
                    let gap = time(k + 1) - time(k)
                    smallest = min(smallest, gap)
                    largest = max(largest, gap)
                    XCTAssertLessThanOrEqual(abs(schedule.shift(k)), variation * interval / 2)
                }
                XCTAssertGreaterThanOrEqual(smallest, interval * (1 - variation) - 1e-9)
                XCTAssertLessThanOrEqual(largest, interval * (1 + variation) + 1e-9)
                // The range is actually used, in both directions.
                XCTAssertLessThan(smallest, interval * (1 - variation * 0.9))
                XCTAssertGreaterThan(largest, interval * (1 + variation * 0.9))
                XCTAssertEqual(
                    (time(count) - time(0)) / Double(count), interval, accuracy: 0.0001)
            }
        }
    }

    func testRandomAccessMatchesEventTimesIncludingBoundariesAndStart() throws {
        let interval = 2.0
        for offset in [0.0, 0.4, 0.999] {
            let schedule = WSSSlimeSchedule(
                period: interval, offset: offset, amplitude: 0.5, seed: 3)
            let times = (0..<60).map { k in
                (Double(k) - offset) * interval + schedule.shift(UInt64(k))
            }
            var probes = [0.0, 1e-12, 0.5, 1.999, 2, 2.001]
            for start in times.prefix(50) where start > 0.001 {
                probes += [start - 1e-7, start + 1e-7, start + 0.7]
            }
            for t in probes.shuffled() {
                let expected = times.enumerated().filter { $0.element <= t }.reversed().prefix(5)
                let actual = Array(schedule.events(at: t).prefix(5))
                XCTAssertEqual(actual.map(\.index), expected.map { UInt64($0.offset) })
                for (event, start) in zip(actual, expected) {
                    XCTAssertEqual(event.age, t - start.element, accuracy: 1e-9)
                }
            }
        }
        // Distant times stay cheap, bounded and free of overflow.
        let schedule = WSSSlimeSchedule(period: 0.1, offset: 0.5, amplitude: 0.025, seed: 1)
        for t in [1e9, 1e12, 1e20, Double.greatestFiniteMagnitude] {
            let events = Array(schedule.events(at: t).prefix(9))
            XCTAssertEqual(events.count, 9)
            XCTAssertTrue(events.allSatisfy { $0.age >= 0 && $0.age < 2 })
        }
    }

    // Approved boundary behaviour: event 0 may start before scene time zero.
    func testStartShowsOnlyEventZeroOrTheRestingSource() throws {
        var early = 0
        var late = 0
        for seed in UInt32(0)..<40 {
            var source = layer(seed: seed)
            source.configuration.cycleOffset = 0
            let interval = Double(source.configuration.dropInterval)
            let schedule = WSSSlimeSchedule(
                period: interval, offset: 0, amplitude: interval / 4, seed: seed)
            let age = -schedule.shift(0)
            var unvaried = source
            unvaried.configuration.intervalVariation = 0
            let start = try fixed(source, 0)
            XCTAssertTrue(start.previousDrops.isEmpty)
            let expected = try fixed(unvaried, max(0, age)).source
            XCTAssertEqual(start.source.visibility, expected.visibility, accuracy: 0.0001)
            for coordinate in 0..<4 {
                XCTAssertEqual(
                    start.source.drop[coordinate], expected.drop[coordinate], accuracy: 0.001)
            }
            if age >= 0 { early += 1 } else { late += 1 }
            XCTAssertEqual(Array(schedule.events(at: 0)).map(\.index), age >= 0 ? [0] : [])
        }
        XCTAssertGreaterThan(early, 0)
        XCTAssertGreaterThan(late, 0)
    }

    func testFramesAreIndependentOfAccessOrderAndSeedSelectsPattern() throws {
        for mode in WSSSlimeConfiguration.Mode.falling {
            let source = layer(mode)
            var copy = source
            var other = source
            other.configuration.variationSeed = 8
            let times = stride(from: 0.0, to: 40, by: 0.37).map { $0 } + [1e9 + 0.25, 1e12]
            let forward = try times.map { try fixed(source, $0) }
            _ = try fixed(copy, 1e20)
            for (index, time) in times.enumerated().reversed() {
                let again = try fixed(copy, time)
                XCTAssertEqual(again.source, forward[index].source)
                XCTAssertEqual(again.previousDrops, forward[index].previousDrops)
            }
            XCTAssertTrue(
                try times.enumerated().contains {
                    try fixed(other, $0.element).source != forward[$0.offset].source
                })
            copy.configuration.speed = 0
            let resting = try fixed(copy, 12)
            XCTAssertTrue(resting.previousDrops.isEmpty)
            XCTAssertEqual(resting.source.visibility, 0)
        }
    }

    func testZeroVariationIgnoresSeedAndMatchesUnvariedSchedule() throws {
        for mode in WSSSlimeConfiguration.Mode.falling {
            var plain = layer(mode, variation: 0, seed: 1)
            plain.configuration.cycleOffset = 0.3
            var seeded = plain
            seeded.configuration.variationSeed = 4_000_000_000
            // Settings of the other timing stay stored and have no effect.
            seeded.configuration.extraWait = 100
            for time in stride(from: 0.0, to: 30, by: 0.173) {
                let a = try fixed(plain, time)
                let b = try fixed(seeded, time)
                XCTAssertEqual(a.source, b.source)
                XCTAssertEqual(a.previousDrops, b.previousDrops)
            }
            plain.configuration.timing = .automaticCycle
            seeded.configuration.timing = .automaticCycle
            seeded.configuration.extraWait = 0
            seeded.configuration.intervalVariation = 0.5
            for time in stride(from: 0.0, to: 30, by: 0.173) {
                XCTAssertEqual(try automatic(plain, time), try automatic(seeded, time))
            }
        }
    }

    func testMinimumCapacityAndSceneBudgetUseShortestGap() throws {
        for mode in WSSSlimeConfiguration.Mode.falling {
            for variation: Float in [0.01, 0.2, 0.5] {
                var source = layer(mode, variation: variation)
                var unvaried = source
                unvaried.configuration.intervalVariation = 0
                let transform = try source.nativeTransform()
                let base = Double(unvaried.fixedTiming(transform: transform).minimumInterval)
                let timing = source.fixedTiming(transform: transform)
                let minimum = timing.minimumInterval
                let factor = 1 - source.configuration.variationFraction
                XCTAssertGreaterThanOrEqual(Double(minimum) * factor, base - 0.0011)
                XCTAssertEqual(Double(minimum), base / factor, accuracy: 0.0025)
                source.configuration.dropInterval = minimum
                XCTAssertGreaterThanOrEqual(
                    Double(minimum) * factor, timing.readyTime - 1e-6)
                XCTAssertLessThanOrEqual(
                    try source.fallingCapacity(transform: transform),
                    WSSSlimeLayer.maxFallingPerSource)
                source.configuration.dropInterval = minimum - 0.002
                XCTAssertThrowsError(try source.fallingCapacity(transform: transform)) {
                    guard case WSSSlimeTimingError.minimum(let shown) = $0 else {
                        return XCTFail("\($0)")
                    }
                    XCTAssertEqual(shown, minimum)
                }
            }
        }
        // Exact millisecond results do not round up: 0.85 s at tempo 1 with 15 %.
        var exact = layer(variation: 0.15)
        exact.configuration.speed = 1
        exact.configuration.distance = 24
        XCTAssertEqual(exact.fixedTiming(transform: try exact.nativeTransform()).minimumInterval, 1)

        var source = layer()
        source.transform.size[1] = 4
        source.configuration.distance = WSSSlimeLayer.maximumDistance
        let transform = try source.nativeTransform()
        source.configuration.dropInterval =
            source.fixedTiming(transform: transform).minimumInterval
        XCTAssertEqual(try source.fallingCapacity(transform: transform), 8)
        let scene = WSSScene(
            width: 320, height: 1200, layers: Array(repeating: .slime(source), count: 8))
        XCTAssertNoThrow(try scene.validate())
        var full = scene
        full.layers.append(.slime(layer()))
        XCTAssertThrowsError(try full.validate()) {
            guard case WSSSlimeTimingError.sceneCapacity = $0 else { return XCTFail("\($0)") }
        }
    }

    func testVisibleFallsStayWithinCapacityAndFilamentIsRetractedAtMaximumVariation() throws {
        for mode in WSSSlimeConfiguration.Mode.falling {
            var source = layer(mode)
            source.configuration.distance = 6000
            let transform = try source.nativeTransform()
            let timing = source.fixedTiming(transform: transform)
            source.configuration.dropInterval = timing.minimumInterval
            let capacity = try source.fallingCapacity(transform: transform)
            let interval = Double(source.configuration.dropInterval)
            var most = 0
            for time in stride(from: 0.0, to: 300 * interval, by: interval / 41) {
                let schedule = WSSSlimeSchedule(
                    period: interval, offset: 0, amplitude: interval / 4,
                    seed: source.configuration.variationSeed)
                let events = Array(schedule.events(at: time).prefix(12))
                let falling = events.filter {
                    $0.age >= timing.releaseTime
                        && $0.age - timing.releaseTime < timing.fallDuration
                }
                most = max(most, falling.count)
                XCTAssertTrue(events.dropFirst().allSatisfy { $0.age >= timing.readyTime - 1e-6 })
                XCTAssertLessThanOrEqual(
                    try fixed(source, time).previousDrops.count, capacity)
            }
            XCTAssertLessThanOrEqual(most, capacity)
            XCTAssertGreaterThan(most, 1)
        }
    }

    func testVariedDropFallsExactlyLikeUnvariedDrop() throws {
        for mode in WSSSlimeConfiguration.Mode.falling {
            let source = layer(mode)
            var unvaried = source
            unvaried.configuration.intervalVariation = 0
            let schedule = WSSSlimeSchedule(
                period: Double(source.configuration.dropInterval), offset: 0,
                amplitude: Double(source.configuration.dropInterval) / 4, seed: 7)
            let start = 5 * Double(source.configuration.dropInterval) + schedule.shift(5)
            // Below the shortest possible gap, so event 5 is still the source.
            for age in [0.05, 0.4, 0.55] {
                let varied = try fixed(source, start + age).source
                let reference = try fixed(unvaried, age).source
                XCTAssertEqual(varied.visibility, reference.visibility, accuracy: 0.0001)
                for coordinate in 0..<4 {
                    XCTAssertEqual(
                        varied.drop[coordinate], reference.drop[coordinate], accuracy: 0.001)
                }
            }
        }
    }

    func testAutomaticExtraWaitOnlyLengthensAndShowsRestPose() throws {
        for mode in WSSSlimeConfiguration.Mode.falling {
            var source = layer(mode, timing: .automaticCycle, variation: 0, wait: 6)
            source.configuration.speed = 1
            var plain = source
            plain.configuration.extraWait = 0
            let rest = try automatic(plain, 0)
            // The unvaried cycle is periodic. Its length is the smallest repeat of phase zero.
            let drawing = try drawing(source)
            let cycle: Double
            if mode == .hangingThread {
                let released = try automatic(plain, WSSSlimePrototype.release)
                let travel =
                    source.configuration.distance
                    - (released.drop.y - WSSSlimePrototype.anchor.y)
                cycle = WSSSlimePrototype.cycleDuration(
                    distance: travel / drawing.longitudinalScale)
            } else {
                let released = try automatic(plain, WSSSlimePrototype.directRelease)
                let travel =
                    source.configuration.distance
                    - (released.drop.y - WSSSlimePrototype.anchor.y)
                cycle = max(
                    2.4,
                    WSSSlimePrototype.directRelease
                        + sqrt(Double(travel / drawing.longitudinalScale) / 96) + 0.05)
            }
            XCTAssertEqual(try automatic(plain, cycle + 0.5), try automatic(plain, 0.5))

            let schedule = WSSSlimeSchedule(
                period: cycle + 3, offset: 0, amplitude: 1.5, seed: 7)
            func start(_ k: UInt64) -> Double { Double(k) * (cycle + 3) + schedule.shift(k) }
            var longestWait = 0.0
            for k in UInt64(1)..<200 {
                let gap = start(k + 1) - start(k)
                XCTAssertGreaterThanOrEqual(gap, cycle - 1e-9)
                XCTAssertLessThanOrEqual(gap, cycle + 6 + 1e-9)
                longestWait = max(longestWait, gap - cycle)
                if k > 20 { continue }
                for age in [0.1, 1.0, cycle - 0.1] {
                    let actual = try automatic(source, start(k) + age)
                    let expected = try automatic(plain, age)
                    XCTAssertEqual(actual.visibility, expected.visibility, accuracy: 0.001)
                    for coordinate in 0..<4 {
                        XCTAssertEqual(
                            actual.drop[coordinate], expected.drop[coordinate], accuracy: 0.01)
                    }
                }
                if gap - cycle > 0.01 {
                    XCTAssertEqual(try automatic(source, start(k) + cycle + 0.005), rest)
                    XCTAssertEqual(try automatic(source, start(k + 1) - 0.005), rest)
                }
            }
            XCTAssertGreaterThan(longestWait, 5)
            // The end of a cycle looks like the rest pose.
            let end = try automatic(plain, cycle - 1e-6)
            XCTAssertEqual(end.visibility, rest.visibility, accuracy: 0.0001)
            XCTAssertEqual(end.neck.z, rest.neck.z, accuracy: 0.0001)
            for (a, b) in zip(end.stem, rest.stem) {
                XCTAssertEqual(a.x, b.x, accuracy: 0.001)
                XCTAssertEqual(a.y, b.y, accuracy: 0.001)
                XCTAssertEqual(a.z, b.z, accuracy: 0.001)
            }

            let probe = stride(from: 0.0, to: 80, by: 0.31).map { $0 }
            let reference = try probe.map { try automatic(source, $0) }
            XCTAssertEqual(
                try probe.reversed().map { try automatic(source, $0) }.reversed(),
                reference)
            var other = source
            other.configuration.variationSeed = 8
            XCTAssertNotEqual(try probe.map { try automatic(other, $0) }, reference)
            // The offset is a fraction of the mean period.
            var shifted = source
            shifted.configuration.cycleOffset = 0.5
            let offset = WSSSlimeSchedule(
                period: cycle + 3, offset: 0.5, amplitude: 1.5, seed: 7)
            let time = 3.5 * (cycle + 3) + offset.shift(4) + 0.5
            XCTAssertEqual(
                try automatic(shifted, time).visibility, try automatic(plain, 0.5).visibility,
                accuracy: 0.001)
            _ = try automatic(source, 1e20)
            source.configuration.speed = 0
            plain.configuration.speed = 0
            XCTAssertEqual(try automatic(source, 55), try automatic(plain, 0))
            XCTAssertEqual(
                try source.fallingCapacity(transform: source.nativeTransform()), 0)
        }
    }

    func testCodecDefaultsRoundtripAndInvalidValues() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let keys = ["intervalVariation", "extraWait", "variationSeed"]
        func json(_ configuration: WSSSlimeConfiguration) throws -> [String: Any] {
            try XCTUnwrap(
                JSONSerialization.jsonObject(with: encoder.encode(configuration))
                    as? [String: Any])
        }
        func decode(_ value: [String: Any]) throws -> WSSSlimeConfiguration {
            try decoder.decode(
                WSSSlimeConfiguration.self, from: JSONSerialization.data(withJSONObject: value))
        }
        let legacy = try json(.init())
        XCTAssertTrue(keys.allSatisfy { legacy[$0] == nil })
        let decoded = try decode(legacy)
        XCTAssertEqual(decoded.intervalVariation, 0)
        XCTAssertEqual(decoded.extraWait, 0)
        XCTAssertEqual(decoded.variationSeed, 1)

        var seeded = WSSSlimeConfiguration()
        seeded.variationSeed = .max
        XCTAssertNil(try json(seeded)["intervalVariation"])
        XCTAssertEqual(try decode(json(seeded)), seeded)
        var varied = layer(wait: 12.5, seed: 1).configuration
        XCTAssertNotNil(try json(varied)["variationSeed"])
        XCTAssertEqual(try decode(json(varied)), varied)
        varied.variationSeed = 0
        XCTAssertEqual(try decode(json(varied)), varied)

        for (key, values): (String, [Any]) in [
            ("intervalVariation", [-0.01, 0.51, NSNull(), "0.2"]),
            ("extraWait", [-1, 3601, NSNull(), "2"]),
            ("variationSeed", [-1, 1.5, 4_294_967_296 as Int64, NSNull(), "1"]),
        ] {
            for value in values {
                var object = legacy
                object[key] = value
                XCTAssertThrowsError(try decode(object), "\(key) \(value)")
            }
        }
        var nan = WSSSlimeConfiguration()
        nan.intervalVariation = .nan
        XCTAssertThrowsError(try nan.validate())
        nan = .init()
        nan.extraWait = .infinity
        XCTAssertThrowsError(try nan.validate())
    }

    func testLocalizedLabelsAndMessages() {
        for (key, de, en) in [
            ("intervalVariation", "Intervallvariation (±%)", "Interval Variation (±%)"),
            ("extraWait", "Zusätzliche Wartezeit, max. (s)", "Extra Wait, max. (s)"),
            ("variationSeed", "Seed", "Seed"),
        ] {
            XCTAssertEqual(Localization.string(key: "editor.slime." + key, language: "de"), de)
            XCTAssertEqual(Localization.string(key: "editor.slime." + key, language: "en"), en)
        }
        for language in ["de", "en"] {
            for key in ["spacing", "extraWaitHelp", "seedInvalid"] {
                XCTAssertNotEqual(
                    Localization.string(key: "editor.slime." + key, language: language),
                    "editor.slime." + key)
            }
            XCTAssertEqual(
                EditorErrorPresentation.message(WSSSlimeTimingError.seed, language: language),
                Localization.string(key: "editor.slime.seedInvalid", language: language))
        }
    }

    func testMetalPixelsFollowSeed() throws {
        let device = try WSSStaticTests().device()
        func pixels(_ layer: WSSSlimeLayer) throws -> Data {
            let scene = WSSScene(
                width: 320, height: 1200, background: [0.2, 0.25, 0.3], layers: [.slime(layer)])
            let resources = try WSSStaticResources(
                scene: scene, assets: WSSStaticTests.Assets(values: [:]), device: device)
            return try WSSCloudsTests().render(resources, time: 11.3, width: 320, height: 1200).0
        }
        let first = try pixels(layer(seed: 7))
        XCTAssertEqual(try pixels(layer(seed: 7)), first)
        XCTAssertNotEqual(try pixels(layer(seed: 8)), first)
        XCTAssertNotEqual(try pixels(layer(variation: 0)), first)
    }

    func testAcceptanceFixtureIsValidAndTwinSeedsMatch() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Test-Wallpaper/WSS-Slime-Time-Variation-v1/scene.wss.json")
        let model = try WSSSceneDocumentV1.decode(data: Data(contentsOf: url))
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: model.encoded()), model)
        let scene = try model.scene()
        XCTAssertNoThrow(try scene.validate())
        let sources = scene.layers.compactMap { node -> WSSSlimeLayer? in
            guard case .slime(let layer) = node else { return nil }
            return layer
        }
        XCTAssertEqual(sources.count, 9)
        for time in [0.0, 3.7, 12.1, 47.9] {
            XCTAssertEqual(try fixed(sources[2], time).source, try fixed(sources[3], time).source)
        }
        XCTAssertTrue(
            try stride(from: 0.0, to: 20, by: 0.25).contains {
                try fixed(sources[2], $0).source != fixed(sources[4], $0).source
            })
    }

    @MainActor func testEditorKeepsSeedThroughChangesDuplicateReorderAndReopen() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        do {
            let doc = try XCTUnwrap(helper.doc)
            try doc.addSlime()
            let id = try XCTUnwrap(doc.selection?.layer)
            XCTAssertEqual(doc.slimeLayer(id)?.configuration.variationSeed, 1)
            func change(_ body: (inout WSSSlimeConfiguration) -> Void) throws {
                try doc.changeSlime(id, name: "Change") { body(&$0.configuration) }
            }
            try change { $0.variationSeed = 4_294_967_295 }
            try change {
                $0.timing = .fixedInterval
                $0.dropInterval = 12
            }
            try change { $0.intervalVariation = 0.2 }
            try change { $0.intervalVariation = 0 }
            try change { $0.intervalVariation = 0.2 }
            try change { $0.mode = .directDrop }
            try change {
                $0.timing = .automaticCycle
                $0.extraWait = 4
            }
            try change { $0.extraWait = 0 }
            try change { $0.extraWait = 4 }
            try change { $0.timing = .fixedInterval }
            let configured = try XCTUnwrap(doc.slimeLayer(id)?.configuration)
            XCTAssertEqual(configured.variationSeed, .max)
            XCTAssertEqual(configured.intervalVariation, 0.2)
            XCTAssertEqual(configured.extraWait, 4)

            // A rejected combination changes nothing.
            XCTAssertThrowsError(try change { $0.dropInterval = 0.5 })
            XCTAssertThrowsError(try change { $0.speed = 0.05 })
            XCTAssertEqual(doc.slimeLayer(id)?.configuration, configured)

            try change { $0.variationSeed = 5 }
            doc.undoManager.undo()
            XCTAssertEqual(doc.slimeLayer(id)?.configuration, configured)
            doc.undoManager.redo()
            XCTAssertEqual(doc.slimeLayer(id)?.configuration.variationSeed, 5)

            try await doc.duplicateLayer(id)
            let copy = try XCTUnwrap(doc.selection?.layer)
            XCTAssertNotEqual(copy, id)
            XCTAssertEqual(doc.slimeLayer(copy)?.configuration, doc.slimeLayer(id)?.configuration)
            try doc.moveLayer(copy, by: -1)
            XCTAssertEqual(doc.slimeLayer(copy)?.configuration.variationSeed, 5)
            XCTAssertEqual(doc.slimeLayer(id)?.configuration.variationSeed, 5)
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

    @MainActor func testInspectorShowsRelevantFieldsAndValidatesSeedInput() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        do {
            let doc = try XCTUnwrap(helper.doc)
            try doc.addSlime()
            let id = try XCTUnwrap(doc.selection?.layer)
            let host = NSHostingView(rootView: WSSSlimeParameterControls(document: doc, layer: id))
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 440, height: 1000),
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

            func awaitFields(_ present: Set<String>) async throws {
                let keys = ["intervalVariation", "extraWait", "variationSeed"]
                for _ in 0..<100 {
                    host.layoutSubtreeIfNeeded()
                    if keys.allSatisfy({ (field(host, key: $0) != nil) == present.contains($0) }) {
                        return
                    }
                    try await Task.sleep(for: .milliseconds(10))
                }
                XCTFail("Expected fields \(present)")
            }

            func change(_ body: (inout WSSSlimeConfiguration) -> Void) throws {
                try doc.changeSlime(id, name: "Change") { body(&$0.configuration) }
            }

            try await awaitFields(["extraWait"])
            try change { $0.extraWait = 3 }
            try await awaitFields(["extraWait", "variationSeed"])
            try change {
                $0.timing = .fixedInterval
                $0.dropInterval = 12
            }
            try await awaitFields(["intervalVariation"])
            try change { $0.intervalVariation = 0.2 }
            try await awaitFields(["intervalVariation", "variationSeed"])

            let seed = try XCTUnwrap(field(host, key: "variationSeed"))
            let coordinator = try XCTUnwrap(seed.delegate as? WSSParameterTextField.Coordinator)
            for invalid in ["-1", "4294967296", "1.5", "abc", ""] {
                seed.stringValue = invalid
                XCTAssertFalse(coordinator.accept(seed), invalid)
                XCTAssertEqual(doc.slimeLayer(id)?.configuration.variationSeed, 1, invalid)
            }
            for valid: UInt32 in [0, 16_777_217, .max] {
                seed.stringValue = String(valid)
                XCTAssertTrue(coordinator.accept(seed))
                XCTAssertEqual(doc.slimeLayer(id)?.configuration.variationSeed, valid)
            }

            let variation = try XCTUnwrap(field(host, key: "intervalVariation"))
            let percent = try XCTUnwrap(
                variation.delegate as? WSSParameterTextField.Coordinator)
            variation.stringValue = "51"
            XCTAssertFalse(percent.accept(variation))
            variation.stringValue = "50"
            XCTAssertTrue(percent.accept(variation))
            XCTAssertEqual(doc.slimeLayer(id)?.configuration.intervalVariation, 0.5)
        } catch {
            try await helper.tearDown()
            throw error
        }
        try await helper.tearDown()
    }
}

extension WSSSlimeConfiguration.Mode {
    /// The modes with falling drops, which the schedule and fall tests cover.
    static let falling: [Self] = [.hangingThread, .directDrop]
}
