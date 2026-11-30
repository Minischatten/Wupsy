import AppKit
import Metal
import XCTest
import simd

@testable import Wupsy

/// Independent formations within one spawn rectangle, phase 5.4.2.
@MainActor final class WSSSlimeFormationTests: XCTestCase {
    private typealias Formation = WSSSlimeFormation

    private static let size = (width: 480, height: 480)

    private func layer(
        _ formations: Int, mode: WSSSlimeConfiguration.Mode = .directDrop,
        change: (inout WSSSlimeConfiguration) -> Void = { _ in }
    ) -> WSSSlimeLayer {
        var layer = WSSSlimeLayer(transform: .init(center: [240, 440], size: [32, 32]))
        layer.configuration.mode = mode
        layer.configuration.spawnRegion = .rectangle
        layer.configuration.regionWidth = 360
        layer.configuration.regionHeight = 12
        layer.configuration.distance = 390
        layer.configuration.dropSize = 24
        layer.configuration.formations = formations
        change(&layer.configuration)
        return layer
    }

    /// The same formations as separate layers with their derived settings.
    private func separate(_ layer: WSSSlimeLayer) -> [WSSSlimeLayer] {
        (0..<layer.configuration.activeFormations).map { number in
            var single = layer
            single.configuration = layer.configuration.formation(number)
            single.configuration.formations = 1
            return single
        }
    }

    private static var variants: [(String, (inout WSSSlimeConfiguration) -> Void)] {
        [
            ("cycle", { _ in }),
            ("cycle varied", { ($0.extraWait, $0.sizeVariation) = (2, 0.4) }),
            ("interval", { ($0.timing, $0.dropInterval) = (.fixedInterval, 6) }),
            (
                "interval varied",
                {
                    ($0.timing, $0.dropInterval) = (.fixedInterval, 8)
                    ($0.intervalVariation, $0.sizeVariation, $0.cycleOffset) = (0.35, 0.45, 0.3)
                }
            ),
        ]
    }

    private func sources(_ layers: [WSSSlimeLayer]) throws -> WSSSlimeDropSources {
        try WSSSlimeDropSources(
            scene: WSSScene(
                width: Self.size.width, height: Self.size.height, background: SIMD3(0, 0, 0),
                layers: layers.map { .slime($0) }))
    }

    private func resources(_ layers: [WSSSceneLayer]) throws -> WSSStaticResources {
        try WSSStaticResources(
            scene: WSSScene(
                width: Self.size.width, height: Self.size.height, background: SIMD3(0, 0, 0),
                layers: layers),
            assets: WSSStaticTests.Assets(values: [:]), device: WSSStaticTests().device())
    }

    private func render(_ resources: WSSStaticResources, _ time: Double) throws -> [UInt8] {
        [UInt8](
            try WSSStormLightingRenderTests().render(
                resources, time: time, width: Self.size.width, height: Self.size.height
            ).0)
    }

    // MARK: Derivation

    func testEventIdentitiesSeparateFormationsAndKeepTheFirst() {
        let indices: [UInt64] = [0, 1, 12345, 1 << 53, (1 << 53) + 1]
        var seen = Set<UInt64>()
        for formation in Formation.range.map({ $0 - 1 }) {
            for index in indices {
                let event = Formation.event(formation, index)
                XCTAssertTrue(seen.insert(event).inserted)
                XCTAssertEqual(Formation.split(event).formation, formation)
                XCTAssertEqual(Formation.split(event).index, index)
                if formation == 0 { XCTAssertEqual(event, index) }
            }
        }
    }

    func testFormationsDeriveSeedAndOffsetIndependentlyOfTheirNumber() {
        var base = layer(4).configuration
        base.cycleOffset = 0.2
        base.variationSeed = 7
        XCTAssertEqual(base.formation(0), base)
        let formations = (0..<4).map { base.formation($0) }
        XCTAssertEqual(Set(formations.map(\.variationSeed)).count, 4)
        let offsets = formations.map(\.cycleOffset).sorted()
        XCTAssertTrue(offsets.allSatisfy { (0..<1).contains($0) })
        for (a, b) in zip(offsets, offsets.dropFirst()) { XCTAssertGreaterThan(b - a, 0.14) }
        var fewer = base
        fewer.formations = 2
        for number in 0..<4 {
            XCTAssertEqual(fewer.formation(number).variationSeed, formations[number].variationSeed)
            XCTAssertEqual(fewer.formation(number).cycleOffset, formations[number].cycleOffset)
        }
        // Only falling modes with a rectangle and a running source have several.
        XCTAssertEqual(base.activeFormations, 4)
        for change: (inout WSSSlimeConfiguration) -> Void in [
            { $0.spawnRegion = .point }, { $0.mode = .surfaceFlow }, { $0.speed = 0 },
        ] {
            var other = base
            change(&other)
            XCTAssertEqual(other.activeFormations, 1)
            XCTAssertEqual(other.formations, 4)
        }
    }

    func testFormatIsOptionalStrictAndOmittedForOne() throws {
        func decode(_ extra: String) throws -> WSSSlimeConfiguration {
            try JSONDecoder().decode(
                WSSSlimeConfiguration.self,
                from: Data(
                    #"{"color":{"red":0.1,"green":0.2,"blue":0.1},"opacity":1,"gloss":1,"width":18,"length":97,"speed":1,"dropSize":19,"direction":180,"distance":258\#(extra)}"#
                        .utf8))
        }
        func text(_ value: WSSSlimeConfiguration) throws -> String {
            String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
        }
        XCTAssertEqual(try decode("").formations, 1)
        XCTAssertFalse(try text(decode(#","formations":1"#)).contains("formations"))
        for count in 2...4 {
            let value = try decode(#","formations":\#(count)"#)
            XCTAssertEqual(value.formations, count)
            XCTAssertTrue(try text(value).contains(#""formations":\#(count)"#))
        }
        for invalid in ["0", "5", "-1", "2.5", "null", #""2""#, "true"] {
            XCTAssertThrowsError(try decode(#","formations":\#(invalid)"#), invalid)
        }
    }

    // MARK: Events

    func testFirstFormationIsTheSingleSourceAndMoreOnlyAddToIt() throws {
        for mode in [WSSSlimeConfiguration.Mode.directDrop, .hangingThread] {
            for (name, change) in Self.variants {
                let label = "\(mode.rawValue) \(name)"
                var previous: [WSSSlimeDrop] = []
                for count in 1...4 {
                    let value = try sources([layer(count, mode: mode, change: change)])
                    XCTAssertEqual(value.sources[0].formations, count, label)
                    let drops = value.drops(from: 0, to: 40)
                    XCTAssertEqual(Set(drops.map(\.event)).count, drops.count, label)
                    // Every formation of the smaller count is unchanged.
                    XCTAssertEqual(
                        drops.filter { Formation.split($0.event).formation < count - 1 },
                        previous, label)
                    XCTAssertEqual(
                        Set(drops.map { Formation.split($0.event).formation }),
                        Set(0..<count), label)
                    previous = drops
                    // No two formations start together.
                    let starts = drops.map(\.start).sorted()
                    if name == "cycle" || name == "interval" {
                        for (a, b) in zip(starts, starts.dropFirst()) {
                            XCTAssertGreaterThan(b - a, 0.3, label)
                        }
                    }
                    XCTAssertLessThanOrEqual(
                        value.drops(from: 30, to: 32.5).count, value.maximumDrops(window: 2.5))
                }
                // Positions differ between formations.
                XCTAssertEqual(
                    Set(previous.map { [$0.origin.x, $0.origin.y] }).count, previous.count, label)
            }
        }
    }

    func testEveryFormationEqualsItsOwnSourceAlsoAtLargeTimes() throws {
        for mode in [WSSSlimeConfiguration.Mode.directDrop, .hangingThread] {
            for (name, change) in Self.variants {
                let source = layer(3, mode: mode, change: change)
                let together = try sources([source])
                for time in [17.3, 1000.7, 1_000_003.25, 1e12] {
                    let drops = together.drops(from: time - 12, to: time)
                    XCTAssertEqual(together.drops(from: time - 12, to: time), drops)
                    XCTAssertEqual(Set(drops.map(\.event)).count, drops.count)
                    for (number, single) in separate(source).enumerated() {
                        let own = try sources([single])
                        let expected = own.drops(from: time - 12, to: time)
                        let mine = drops.filter { Formation.split($0.event).formation == number }
                        XCTAssertEqual(mine.count, expected.count, "\(name) \(time)")
                        for (a, b) in zip(mine, expected) {
                            XCTAssertEqual(Formation.split(a.event).index, b.event)
                            XCTAssertEqual(a.release, b.release)
                            XCTAssertEqual(a.end, b.end)
                            XCTAssertEqual(a.origin, b.origin)
                            XCTAssertEqual(a.diameter, b.diameter)
                            XCTAssertEqual(a.distance, b.distance)
                            let moment = (a.release + a.end) / 2
                            XCTAssertEqual(
                                together.state(of: a, at: moment), own.state(of: b, at: moment))
                        }
                    }
                }
            }
        }
    }

    // MARK: Drawing

    func testPictureEqualsTheFormationsDrawnAsSeparateSources() throws {
        for mode in [WSSSlimeConfiguration.Mode.directDrop, .hangingThread] {
            for (name, change) in Self.variants {
                for shows in [true, false] {
                    let source = layer(4, mode: mode) {
                        change(&$0)
                        $0.showsAnchor = shows
                    }
                    let together = try resources([.slime(source)])
                    let apart = try resources(separate(source).map { .slime($0) })
                    var drawn = 0
                    for time in [0.0, 1.3, 4.1, 7.9, 13.6, 1000.7] {
                        let image = try render(together, time)
                        XCTAssertEqual(image, try render(apart, time), "\(name) \(shows) \(time)")
                        XCTAssertEqual(image, try render(together, time))
                        drawn += image.reduce(0) { $0 + ($1 > 0 && $1 < 255 ? 1 : 0) }
                    }
                    XCTAssertGreaterThan(drawn, 0, name)
                }
            }
        }
    }

    func testRestingSourceAndStillPictureShowOnlyTheFirst() throws {
        for mode in [WSSSlimeConfiguration.Mode.directDrop, .hangingThread] {
            let resting: (inout WSSSlimeConfiguration) -> Void = { $0.speed = 0 }
            let one = try resources([.slime(layer(1, mode: mode, change: resting))])
            let four = try resources([.slime(layer(4, mode: mode, change: resting))])
            XCTAssertEqual(try render(one, 3), try render(four, 3))
            for time in [0.0, 2.0] {
                XCTAssertEqual(
                    try render(
                        try resources([.slime(layer(1, mode: mode))]).stillPicture(), time),
                    try render(
                        try resources([.slime(layer(4, mode: mode))]).stillPicture(), time))
            }
        }
    }

    // MARK: Puddles

    private func floor() -> WSSSceneLayer {
        var puddle = WSSSlimePuddleLayer(transform: .init(center: [240, 150], size: [460, 70]))
        puddle.configuration.irregularity = 0
        return .slimePuddle(puddle)
    }

    func testEveryDrawnDropOfEveryFormationIsTheOneThePuddleTakes() throws {
        for mode in [WSSSlimeConfiguration.Mode.directDrop, .hangingThread] {
            for (name, change) in Self.variants {
                let source = layer(4, mode: mode, change: change)
                let value = try resources([floor(), .slime(source)])
                let interaction = try XCTUnwrap(value.puddleInteraction)
                var taken = Set<Int>()
                for step in 0..<150 {
                    let time = 5 + Double(step) * 0.11
                    for event in interaction.frame(at: time).takes[1]?.keys.map({ $0 }) ?? [] {
                        taken.insert(Formation.split(event).formation)
                    }
                    // A drop the source still drew would appear below the puddle.
                    let image = try render(value, time)
                    let below = (Self.size.height - 95) * Self.size.width * 4
                    XCTAssertTrue(
                        stride(from: below + 1, to: image.count, by: 4).allSatisfy {
                            image[$0] == 0
                        }, "\(mode.rawValue) \(name) \(time)")
                }
                XCTAssertEqual(taken, Set(0..<4), "\(mode.rawValue) \(name)")
                for drop in interaction.sources.drops(from: 0, to: 30) {
                    XCTAssertNotNil(interaction.hit(drop), name)
                }
            }
        }
    }

    func testPuddleBudgetsHoldWithFourFrequentFormations() throws {
        let source = layer(4) {
            ($0.timing, $0.dropInterval, $0.distance) = (.fixedInterval, 0.85, 258)
            $0.regionWidth = 120
        }
        var second = source
        second.configuration.variationSeed = 9
        var puddle = WSSSlimePuddleLayer(transform: .init(center: [240, 230], size: [300, 90]))
        puddle.configuration.reaction = .ringing
        let value = try resources([.slimePuddle(puddle), .slime(source), .slime(second)])
        let interaction = try XCTUnwrap(value.puddleInteraction)
        var waves = 0
        for step in 0..<400 {
            let frame = interaction.frame(at: 10 + Double(step) * 0.031)
            waves = max(waves, frame.waves[0]?.count ?? 0)
            XCTAssertLessThanOrEqual(frame.sinking[0] ?? 0, 12)
        }
        XCTAssertGreaterThan(waves, 6)
        XCTAssertLessThanOrEqual(waves, WSSSlimePuddleInteraction.maximumWaves)
    }

    // MARK: Budgets

    func testFormationsShareTheDropBudgetOfTheirLayer() throws {
        func capacity(_ count: Int, distance: Float, interval: Float) throws -> Int {
            let value = layer(count) {
                ($0.timing, $0.dropInterval, $0.distance) = (.fixedInterval, interval, distance)
            }
            return try value.fallingCapacity(transform: value.nativeTransform())
        }
        func minimum(_ count: Int, distance: Float) throws -> Float {
            let value = layer(count) {
                ($0.timing, $0.distance) = (.fixedInterval, distance)
            }
            return value.fixedTiming(transform: try value.nativeTransform()).minimumInterval
        }
        XCTAssertEqual(try minimum(4, distance: 258), 0.85, accuracy: 0.001)
        XCTAssertEqual(try capacity(4, distance: 258, interval: 0.85), 8)
        XCTAssertEqual(try capacity(1, distance: 258, interval: 0.85), 2)
        XCTAssertEqual(try minimum(1, distance: 1500), 0.85, accuracy: 0.001)
        XCTAssertEqual(try minimum(2, distance: 1500), 0.989, accuracy: 0.002)
        XCTAssertEqual(try minimum(3, distance: 1500), 1.977, accuracy: 0.002)
        for count in 1...4 {
            for distance: Float in [100, 258, 1500, 9000] {
                let lowest = try minimum(count, distance: distance)
                let reserved = try capacity(count, distance: distance, interval: lowest)
                XCTAssertLessThanOrEqual(reserved, 8, "\(count) \(distance)")
            }
        }
        XCTAssertThrowsError(try capacity(2, distance: 1500, interval: 0.9)) { error in
            guard case WSSSlimeTimingError.formationsMinimum = error else {
                return XCTFail("\(error)")
            }
        }
        let hints = [
            "de": "Anzahl der Tropfquellen senken oder Emissionsintervall erhöhen.", "en": "Lower",
        ]
        for (language, hint) in hints {
            XCTAssertTrue(
                WSSSlimeTimingError.formationsMinimum(2).localized(language: language)
                    .contains(hint))
        }
        // Automatic cycles reserve one drop per formation; inactive ones none.
        for (change, expected): ((inout WSSSlimeConfiguration) -> Void, Int) in [
            ({ _ in }, 4), ({ $0.spawnRegion = .point }, 1), ({ $0.speed = 0 }, 0),
        ] {
            let value = layer(4, change: change)
            XCTAssertEqual(
                try value.fallingCapacity(transform: value.nativeTransform()), expected)
        }
        func scene(_ count: Int) throws {
            try WSSScene(
                width: 480, height: 480, background: SIMD3(0, 0, 0),
                layers: (0..<count).map { _ in
                    .slime(
                        self.layer(4) {
                            ($0.timing, $0.dropInterval, $0.distance) = (.fixedInterval, 0.85, 258)
                        })
                }
            ).validate()
        }
        try scene(8)
        XCTAssertThrowsError(try scene(9))
    }

    func testPresentsOnScreen() async throws {
        guard let screen = NSScreen.main else { return XCTFail("No screen available") }
        let scene = try resources([floor(), .slime(layer(4, mode: .hangingThread))]).scene
        switch await MetalPresentationProbe.run(on: screen, scene: scene, sceneTime: 9) {
        case .confirmed: break
        case .failed(let reason): XCTFail(reason)
        case .notConfirmed:
            if ProcessInfo.processInfo.environment["WUPSY_REQUIRE_METAL_PRESENTATION"] == "1" {
                XCTFail("Metal presentation was not confirmed")
            }
        }
    }

    // MARK: Acceptance wallpaper

    func testAcceptanceWallpaperShowsItsCases() async throws {
        let helper = WSSEditorLivePreviewTests()
        try await helper.setUp()
        let loaded = try await helper.project("WSS-Slime-Formations-v1")
        let resources = try await WSSStaticPreparation.shared.prepare(loaded.handle.wallpaper)
        let counts = loaded.document.layers.compactMap {
            if case .slime(let layer) = $0.content { return layer.configuration.formations }
            return nil
        }
        XCTAssertEqual(counts, [1, 2, 3, 4, 4, 3, 4, 3])
        let interaction = try XCTUnwrap(resources.puddleInteraction)
        var hit = Set<Int>()
        for drop in interaction.sources.drops(from: 0, to: 30) where interaction.hit(drop) != nil {
            hit.insert(drop.source)
        }
        XCTAssertEqual(hit.count, 2)
        if let output = ProcessInfo.processInfo.environment["WUPSY_SNAPSHOT"] {
            for time in [6.2, 8.9] {
                let bytes = try WSSStormLightingRenderTests().render(
                    resources, time: time, width: 1280, height: 720
                ).0
                try Data(bytes).write(to: URL(fileURLWithPath: output + "/t\(time).bgra"))
            }
        }
        try await helper.tearDown()
    }

    // MARK: Editor

    func testEditorKeepsTheCountAndRefusesInvalidCombinations() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        do {
            try await exercise(helper)
        } catch {
            try await helper.tearDown()
            throw error
        }
        try await helper.tearDown()
    }

    func testInspectorNamesTheNumberOfDripSourcesInBothLanguages() {
        for (key, de, en) in [
            ("formations", "Anzahl der Tropfquellen", "Number of Drip Sources"),
            ("formationsHelp", "unabhängiger Tropfquellen", "independent drip sources"),
            ("formationsTiming", "je Tropfquelle", "each drip source"),
            ("formationsHint", "Anzahl der Tropfquellen senken", "number of drip sources"),
            ("sceneDropLimit", "Anzahl der Tropfquellen", "number of drip sources"),
        ] {
            for (language, expected) in [("de", de), ("en", en)] {
                let text = Localization.string(key: "editor.slime." + key, language: language)
                XCTAssertTrue(text.contains(expected), "\(key) \(language): \(text)")
            }
        }
    }

    private func exercise(_ helper: WSSMaskEditingTests) async throws {
        let doc = helper.doc!
        try doc.addSlime()
        let id = try XCTUnwrap(doc.selection?.layer)
        func change(_ update: @escaping (inout WSSSlimeConfiguration) -> Void) throws {
            try doc.changeSlime(id, name: "Test") { update(&$0.configuration) }
        }
        func count() -> Int? { doc.slimeLayer(id)?.configuration.formations }
        XCTAssertEqual(count(), 1)
        try change {
            $0.mode = .directDrop
            $0.spawnRegion = .rectangle
        }
        doc.undoManager.removeAllActions()
        try change { $0.formations = 3 }
        doc.undoManager.undo()
        XCTAssertEqual(count(), 1)
        doc.undoManager.redo()
        XCTAssertEqual(count(), 3)
        XCTAssertThrowsError(try change { $0.formations = 5 })
        XCTAssertEqual(count(), 3)
        for mode in [WSSSlimeConfiguration.Mode.surfaceFlow, .hangingThread, .directDrop] {
            try doc.changeSlimeMode(id, to: mode)
            XCTAssertEqual(count(), 3, mode.rawValue)
        }
        // A short interval is fine for a point, not for three formations of it.
        try change {
            $0.spawnRegion = .point
            $0.distance = 1500
            $0.timing = .fixedInterval
            $0.dropInterval = 1
        }
        XCTAssertThrowsError(try change { $0.spawnRegion = .rectangle }) { error in
            guard case WSSSlimeTimingError.formationsMinimum = error else {
                return XCTFail("\(error)")
            }
        }
        XCTAssertEqual(doc.slimeLayer(id)?.configuration.spawnRegion, .point)
        XCTAssertEqual(count(), 3)
        try change { $0.dropInterval = 4 }
        try change { $0.spawnRegion = .rectangle }
        XCTAssertThrowsError(try change { $0.dropInterval = 1 })

        try await doc.duplicateLayer(id)
        let copy = try XCTUnwrap(doc.selection?.layer)
        XCTAssertNotEqual(copy, id)
        XCTAssertEqual(doc.slimeLayer(copy)?.configuration.formations, 3)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = WSSEditorDocument(
            project: try await WSSEditorProjectLoader().load(helper.helper.item))
        XCTAssertEqual(reopened.state.workingModel, doc.state.workingModel)
        reopened.close()
        await reopened.waitForDraftCleanup()
    }
}
