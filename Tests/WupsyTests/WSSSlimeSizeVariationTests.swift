import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

final class WSSSlimeSizeVariationTests: XCTestCase {
    private typealias Mode = WSSSlimeConfiguration.Mode
    private typealias Timing = WSSSlimeConfiguration.Timing

    private func layer(
        _ mode: Mode = .directDrop, timing: Timing = .fixedInterval, size: Float = 0.5,
        time: Float = 0, wait: Float = 0, seed: UInt32 = 7
    ) -> WSSSlimeLayer {
        var configuration = WSSSlimeConfiguration()
        configuration.mode = mode
        configuration.timing = timing
        configuration.speed = 2
        configuration.dropInterval = mode == .directDrop ? 1.2 : 5
        configuration.distance = 940
        configuration.dropSize = 30
        configuration.sizeVariation = size
        configuration.intervalVariation = time
        configuration.extraWait = wait
        configuration.variationSeed = seed
        return .init(
            transform: .init(center: [150, 1100], size: [32, 16]), configuration: configuration)
    }

    private func drawing(_ layer: WSSSlimeLayer) throws -> WSSSlimePrototype.Placement {
        .init(try layer.nativeTransform(), direction: layer.configuration.direction)
    }

    /// The source and earlier drops, for either timing.
    private func frames(_ layer: WSSSlimeLayer, _ time: Double) throws
        -> WSSSlimePrototype.FixedFrames
    {
        let drawing = try drawing(layer)
        let configuration = layer.configuration
        if configuration.timing == .fixedInterval {
            return WSSSlimePrototype.fixedFrames(
                at: time, configuration: configuration, drawing: drawing)
        }
        let frame =
            configuration.mode == .directDrop
            ? WSSSlimePrototype.directDropFrame(
                at: time, configuration: configuration, drawing: drawing)
            : WSSSlimePrototype.frame(
                at: time, configuration: configuration, anchorTilt: drawing.anchorTilt,
                longitudinalScale: drawing.longitudinalScale)
        return .init(source: frame, previousDrops: [])
    }

    private func factor(_ layer: WSSSlimeLayer, _ index: UInt64) -> Float {
        layer.configuration.sized(event: index).dropSize / layer.configuration.dropSize
    }

    // Persisted contract. A failure means saved patterns would change.
    func testSizeStreamGoldenValues() {
        XCTAssertEqual(WSSSlimeSchedule.Stream.size.rawValue, 0x534C_535A)
        for (seed, index, bits): (UInt32, UInt64, UInt64) in [
            (1, 0, 6_951_519_967_915_195), (1, 1, 4_311_143_704_396_685),
            (1, 2, 1_841_952_704_727_967), (2, 0, 4_399_397_370_469_879),
            (.max, 0, 3_844_670_637_526_413), (1, 1_000_000, 6_608_598_654_760_805),
            (1, 1 << 53, 859_735_690_283_383), (42, 7, 1_274_065_670_229_758),
        ] {
            XCTAssertEqual(
                WSSSlimeSchedule.sample(seed: seed, stream: .size, index: index),
                Double(bits) / 9_007_199_254_740_992)
        }
    }

    func testSizesStayInBoundsAndFollowOnlySeedAndIndex() {
        let configuration = layer(size: 0.3).configuration
        XCTAssertEqual(configuration.dropSizeBounds, 21...39)
        var timed = configuration
        timed.intervalVariation = 0.5
        timed.extraWait = 9
        timed.timing = .automaticCycle
        timed.mode = .hangingThread
        timed.speed = 0.4
        timed.dropInterval = 33
        timed.cycleOffset = 0.7
        var other = configuration
        other.variationSeed = 8
        var sizes: [Float] = []
        for index in UInt64(0)..<20_000 {
            let size = configuration.sized(event: index).dropSize
            sizes.append(size)
            XCTAssertEqual(timed.sized(event: index).dropSize, size)
            var event = configuration.sized(event: index)
            event.dropSize = configuration.dropSize
            XCTAssertEqual(event, configuration, "only the drop size varies")
        }
        XCTAssertTrue(sizes.allSatisfy(configuration.dropSizeBounds.contains))
        XCTAssertLessThan(sizes.min()!, 21.1)
        XCTAssertGreaterThan(sizes.max()!, 38.9)
        XCTAssertEqual(sizes.reduce(0, +) / Float(sizes.count), 30, accuracy: 0.2)
        XCTAssertNotEqual((0..<20).map { other.sized(event: $0).dropSize }, Array(sizes.prefix(20)))

        for (nominal, bounds): (Float, ClosedRange<Float>) in [(9.5, 4.75...14.25), (38, 19...57)] {
            var extreme = configuration
            extreme.dropSize = nominal
            extreme.sizeVariation = 0.5
            XCTAssertEqual(extreme.dropSizeBounds, bounds)
        }
        var plain = configuration
        plain.sizeVariation = 0
        XCTAssertEqual(plain.sized(event: 5), plain)
        XCTAssertEqual(plain.dropSizeBounds, 30...30)
    }

    func testZeroSizeVariationIgnoresSeed() throws {
        for mode in Mode.allCases {
            for timing in Timing.allCases {
                let plain = layer(mode, timing: timing, size: 0, seed: 1)
                let seeded = layer(mode, timing: timing, size: 0, seed: 4_000_000_000)
                for time in stride(from: 0.0, to: 30, by: 0.173) {
                    let a = try frames(plain, time)
                    let b = try frames(seeded, time)
                    XCTAssertEqual(a.source, b.source)
                    XCTAssertEqual(a.previousDrops, b.previousDrops)
                }
            }
        }
    }

    // Visibility before the release and the filament depend only on the event
    // age, so they show that size variation leaves all event times alone.
    func testSizeVariationDoesNotMoveEventTimes() throws {
        for mode in Mode.allCases {
            for (timing, time, wait): (Timing, Float, Float) in [
                (.fixedInterval, 0, 0), (.fixedInterval, 0.5, 0), (.automaticCycle, 0, 0),
                (.automaticCycle, 0, 6),
            ] {
                var sized = layer(mode, timing: timing, time: time, wait: wait)
                sized.configuration.cycleOffset = 0.3
                var plain = sized
                plain.configuration.sizeVariation = 0
                for step in 0..<1500 {
                    let t = Double(step) * 0.043
                    let a = try frames(sized, t).source
                    let b = try frames(plain, t).source
                    XCTAssertEqual(a.stem.count, b.stem.count)
                    for (x, y) in zip(a.stem, b.stem) {
                        XCTAssertEqual(x.x, y.x, accuracy: 0.001)
                        XCTAssertEqual(x.y, y.y, accuracy: 0.001)
                        XCTAssertEqual(x.z, y.z, accuracy: 0.001, "filament width is unchanged")
                    }
                    XCTAssertEqual(a.neck.z, b.neck.z, accuracy: 0.001)
                    // Fading at the endpoint follows the travel of this drop.
                    if a.drop.y < 600 && b.drop.y < 600 {
                        XCTAssertEqual(a.visibility, b.visibility, accuracy: 0.001)
                    }
                }
            }
        }
    }

    // One event keeps its size from formation to the fade, while its neighbours
    // have their own sizes.
    func testEveryEventKeepsOneSizeThroughItsWholeLife() throws {
        for mode in Mode.allCases {
            for time: Float in [0, 0.5] {
                let sized = layer(mode, time: time)
                var plain = sized
                plain.configuration.sizeVariation = 0
                plain.configuration.intervalVariation = 0
                // One long cycle, so that every age belongs to the same unvaried event.
                plain.configuration.dropInterval = 100
                let interval = Double(sized.configuration.dropInterval)
                let schedule = WSSSlimeSchedule(
                    period: interval, offset: 0,
                    amplitude: Double(time) * interval / 2, seed: 7)
                for index: UInt64 in [3, 4, 5, 6] {
                    let start = Double(index) * interval + schedule.shift(index)
                    let ratio = factor(sized, index)
                    // As long as the event is the source it can be compared with age.
                    let next = Double(index + 1) * interval + schedule.shift(index + 1)
                    for age in stride(from: 0.02, to: next - start - 0.001, by: 0.011) {
                        let a = try frames(sized, start + age).source
                        let b = try frames(plain, age).source
                        XCTAssertEqual(a.drop.z, b.drop.z * ratio, accuracy: 0.01)
                        XCTAssertEqual(a.drop.w, b.drop.w * ratio, accuracy: 0.01)
                    }
                }
            }
        }
    }

    // No jump at formation, release or the fade: steps stay as small as unvaried.
    func testDropIsContinuousAndEndsAtTheConfiguredDistance() throws {
        for mode in Mode.allCases {
            for nominal: Float in [9.5, 38] {
                var sized = layer(mode, timing: .automaticCycle)
                sized.configuration.dropSize = nominal
                sized.configuration.speed = 1
                var plain = sized
                plain.configuration.sizeVariation = 0
                func largestStep(_ layer: WSSSlimeLayer) throws -> (Float, Float) {
                    var previous = try frames(layer, 0).source
                    var shape: Float = 0
                    var center: Float = 0
                    for step in 1..<40_000 {
                        let next = try frames(layer, Double(step) * 0.001).source
                        if next.visibility > 0.01 && previous.visibility > 0.01 {
                            shape = max(
                                shape, abs(next.drop.z - previous.drop.z),
                                abs(next.drop.w - previous.drop.w))
                            center = max(center, abs(next.drop.y - previous.drop.y))
                        }
                        let end = WSSSlimePrototype.anchor.y + layer.configuration.distance
                        if next.visibility > 0 { XCTAssertLessThanOrEqual(next.drop.y, end + 0.01) }
                        previous = next
                    }
                    return (shape, center)
                }
                let a = try largestStep(sized)
                let b = try largestStep(plain)
                XCTAssertLessThanOrEqual(a.0, b.0 * 1.51 + 0.001)
                XCTAssertLessThanOrEqual(a.1, b.1 * 1.05 + 0.05)
            }
        }
    }

    // A short distance shortens the filament. All events share that fit.
    func testShortDistanceKeepsOneFilamentForAllSizes() throws {
        for direction: Float in [180, 90, 0] {
            for distance: Float in [24, 60, 150] {
                var sized = layer(.hangingThread, timing: .automaticCycle)
                sized.configuration.distance = distance
                sized.configuration.direction = direction
                sized.configuration.length = 300
                sized.configuration.speed = 1
                var other = sized
                other.configuration.variationSeed = 99
                let end = WSSSlimePrototype.anchor.y + distance
                for step in 0..<2000 {
                    let time = Double(step) * 0.017
                    let a = try frames(sized, time).source
                    XCTAssertEqual(a.stem, try frames(other, time).source.stem)
                    XCTAssertTrue(a.drop.y.isFinite && a.drop.z > 0 && a.drop.w > 0)
                    if a.visibility > 0 { XCTAssertLessThanOrEqual(a.drop.y, end + 0.01) }
                }
                var direct = sized
                direct.configuration.mode = .directDrop
                for step in 0..<500 {
                    let a = try frames(direct, Double(step) * 0.017).source
                    if a.visibility > 0 { XCTAssertLessThanOrEqual(a.drop.y, end + 0.01) }
                }
            }
        }
    }

    // The automatic period only grows if a smaller drop would otherwise be cut off.
    func testAutomaticPeriodIsKeptAndLongestFallCompletes() throws {
        for mode in Mode.allCases {
            for (height, distance): (Float, Float) in [
                (16, 940), (4, 250), (4, 265), (4, 9159), (128, 9159),
            ] {
                var sized = layer(mode, timing: .automaticCycle)
                sized.transform.size[1] = height
                sized.configuration.distance = distance
                sized.configuration.dropSize = 38
                sized.configuration.speed = 1
                var last = try frames(sized, 0).source
                var cut = 0
                for step in 1..<400_000 {
                    let next = try frames(sized, Double(step) * 0.001).source
                    // A new cycle starts when the center jumps back to the anchor.
                    if next.drop.y < last.drop.y - 10, last.visibility > 0.02 { cut += 1 }
                    last = next
                    if Double(step) * 0.001 > 100 { break }
                }
                XCTAssertEqual(cut, 0, "\(mode) \(height) \(distance)")
            }
        }
    }

    func testOverlappingDropsHaveTheirOwnSizesAndLimitsAreUnchanged() throws {
        for mode in Mode.allCases {
            for time: Float in [0, 0.5] {
                var sized = layer(mode, time: time)
                sized.configuration.distance = 6000
                var plain = sized
                plain.configuration.sizeVariation = 0
                let transform = try sized.nativeTransform()
                let minimum = sized.fixedTiming(transform: transform).minimumInterval
                XCTAssertEqual(minimum, plain.fixedTiming(transform: transform).minimumInterval)
                sized.configuration.dropInterval = minimum
                plain.configuration.dropInterval = minimum
                let capacity = try sized.fallingCapacity(transform: transform)
                XCTAssertEqual(capacity, try plain.fallingCapacity(transform: transform))
                XCTAssertLessThanOrEqual(capacity, WSSSlimeLayer.maxFallingPerSource)
                var mixed = false
                for step in 0..<3000 {
                    let t = Double(step) * 0.07
                    let drops = try frames(sized, t).previousDrops
                    XCTAssertLessThanOrEqual(drops.count, capacity)
                    // Release offsets differ slightly, so a fall can end a moment apart.
                    XCTAssertLessThanOrEqual(
                        abs(drops.count - (try frames(plain, t).previousDrops.count)), 1)
                    mixed = mixed || Set(drops.map(\.drop.z)).count > 2
                }
                XCTAssertTrue(mixed)
            }
        }
    }

    func testFramesAreIndependentOfAccessOrderForBothTimings() throws {
        for mode in Mode.allCases {
            for timing in Timing.allCases {
                let source = layer(mode, timing: timing, time: 0.5, wait: 4)
                var other = source
                other.configuration.variationSeed = 8
                let times = stride(from: 0.0, to: 60, by: 0.37).map { $0 } + [1e9 + 0.25, 1e20]
                let forward = try times.map { try frames(source, $0) }
                _ = try frames(source, 1e12)
                for (index, time) in times.enumerated().reversed() {
                    let again = try frames(source, time)
                    XCTAssertEqual(again.source, forward[index].source)
                    XCTAssertEqual(again.previousDrops, forward[index].previousDrops)
                }
                XCTAssertTrue(
                    try times.enumerated().contains {
                        try frames(other, $0.element).source != forward[$0.offset].source
                    })
                var resting = source
                resting.configuration.speed = 0
                XCTAssertEqual(try frames(resting, 12).source.visibility, 0)
            }
        }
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
        XCTAssertNil(legacy["sizeVariation"])
        XCTAssertNil(legacy["variationSeed"])
        XCTAssertEqual(try decode(legacy).sizeVariation, 0)
        var configuration = WSSSlimeConfiguration()
        configuration.sizeVariation = 0.3
        XCTAssertNotNil(try json(configuration)["variationSeed"])
        XCTAssertEqual(try decode(json(configuration)), configuration)
        for value: Any in [-0.01, 0.51, NSNull(), "0.2"] {
            var object = legacy
            object["sizeVariation"] = value
            XCTAssertThrowsError(try decode(object), "\(value)")
        }
        configuration.sizeVariation = .nan
        XCTAssertThrowsError(try configuration.validate())

        XCTAssertEqual(
            Localization.string(key: "editor.slime.sizeVariation", language: "de"),
            "Tropfengrößenvariation (±%)")
        XCTAssertEqual(
            Localization.string(key: "editor.slime.sizeVariation", language: "en"),
            "Drop Size Variation (±%)")
        for language in ["de", "en"] {
            XCTAssertNotEqual(
                Localization.string(key: "editor.slime.dropSizes", language: language),
                "editor.slime.dropSizes")
        }

        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Test-Wallpaper/WSS-Slime-Size-Variation-v1/scene.wss.json")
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
            XCTAssertEqual(try frames(sources[2], time).source, try frames(sources[3], time).source)
        }
    }

    func testMetalRendersSizeVariationIncludingExtremes() throws {
        let device = try WSSStaticTests().device()
        func pixels(_ layer: WSSSlimeLayer) throws -> Data {
            let scene = WSSScene(
                width: 320, height: 1200, background: [0.2, 0.25, 0.3], layers: [.slime(layer)])
            let resources = try WSSStaticResources(
                scene: scene, assets: WSSStaticTests.Assets(values: [:]), device: device)
            return try WSSCloudsTests().render(resources, time: 11.3, width: 320, height: 1200).0
        }
        for mode in Mode.allCases {
            let first = try pixels(layer(mode, seed: 7))
            XCTAssertEqual(try pixels(layer(mode, seed: 7)), first)
            XCTAssertNotEqual(try pixels(layer(mode, seed: 8)), first)
            XCTAssertNotEqual(try pixels(layer(mode, size: 0)), first)
            for nominal: Float in [9.5, 38] {
                var extreme = layer(mode)
                extreme.configuration.dropSize = nominal
                XCTAssertNotEqual(try pixels(extreme), first)
            }
        }
    }

    @MainActor func testInspectorSeedVisibilityUndoDuplicateAndReopen() async throws {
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
            func awaitSeed(_ present: Bool) async throws {
                for _ in 0..<100 {
                    host.layoutSubtreeIfNeeded()
                    if field(host, key: "sizeVariation") != nil,
                        (field(host, key: "variationSeed") != nil) == present
                    {
                        return
                    }
                    try await Task.sleep(for: .milliseconds(10))
                }
                XCTFail("Expected seed \(present)")
            }
            func change(_ body: (inout WSSSlimeConfiguration) -> Void) throws {
                try doc.changeSlime(id, name: "Change") { body(&$0.configuration) }
            }

            for mode in Mode.allCases {
                for timing in Timing.allCases {
                    try change {
                        $0.mode = mode
                        $0.timing = timing
                        $0.dropInterval = 12
                        $0.sizeVariation = 0
                    }
                    try await awaitSeed(false)
                    try change { $0.sizeVariation = 0.2 }
                    try await awaitSeed(true)
                }
            }
            let input = try XCTUnwrap(field(host, key: "sizeVariation"))
            let percent = try XCTUnwrap(input.delegate as? WSSParameterTextField.Coordinator)
            input.stringValue = "51"
            XCTAssertFalse(percent.accept(input))
            XCTAssertEqual(doc.slimeLayer(id)?.configuration.sizeVariation, 0.2)
            input.stringValue = "50"
            XCTAssertTrue(percent.accept(input))
            XCTAssertEqual(doc.slimeLayer(id)?.configuration.sizeVariation, 0.5)

            try change { $0.variationSeed = 4_294_967_295 }
            let configured = try XCTUnwrap(doc.slimeLayer(id)?.configuration)
            try change { $0.sizeVariation = 0.1 }
            doc.undoManager.undo()
            XCTAssertEqual(doc.slimeLayer(id)?.configuration, configured)
            doc.undoManager.redo()
            XCTAssertEqual(doc.slimeLayer(id)?.configuration.sizeVariation, 0.1)
            doc.undoManager.undo()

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
