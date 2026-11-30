import AppKit
import Metal
import XCTest
import simd

@testable import Wupsy

/// Optional splashes of the Slime Puddle, phase 5.5.
@MainActor final class WSSSlimeSplashTests: XCTestCase {
    private typealias Splash = WSSSlimeSplash
    private typealias Wave = WSSSlimePuddleInteraction.Wave

    private static let size = (width: 480, height: 480)

    private func puddle(
        x: Float = 240, y: Float = 90, width: Float = 300,
        change: (inout WSSSlimePuddleConfiguration) -> Void = { _ in }
    ) -> WSSSlimePuddleLayer {
        var layer = WSSSlimePuddleLayer(transform: .init(center: [x, y], size: [width, 100]))
        layer.configuration.irregularity = 0
        layer.configuration.splashes = true
        change(&layer.configuration)
        return layer
    }

    private func source(
        x: Float = 240, change: (inout WSSSlimeConfiguration) -> Void = { _ in }
    ) -> WSSSlimeLayer {
        var layer = WSSSlimeLayer(transform: .init(center: [x, 400], size: [32, 32]))
        layer.configuration.mode = .directDrop
        layer.configuration.distance = 330
        layer.configuration.dropSize = 32
        change(&layer.configuration)
        return layer
    }

    private func resources(
        _ layers: [WSSSceneLayer], assets: [WSSAssetID: WSSImageAsset] = [:]
    ) throws -> WSSStaticResources {
        try WSSStaticResources(
            scene: WSSScene(
                width: Self.size.width, height: Self.size.height, background: SIMD3(0, 0, 0),
                layers: layers),
            assets: WSSStaticTests.Assets(values: assets), device: WSSStaticTests().device())
    }

    private func render(_ resources: WSSStaticResources, _ time: Double) throws -> [UInt8] {
        [UInt8](
            try WSSStormLightingRenderTests().render(
                resources, time: time, width: Self.size.width, height: Self.size.height
            ).0)
    }

    private static let times = (0..<90).map { 3 + Double($0) * 0.045 }

    /// Pixels that differ, as scene positions with Y up.
    private func changed(_ a: [UInt8], _ b: [UInt8]) -> [SIMD2<Int>] {
        var result: [SIMD2<Int>] = []
        for index in stride(from: 0, to: a.count, by: 4)
        where a[index] != b[index] || a[index + 1] != b[index + 1] || a[index + 2] != b[index + 2] {
            let pixel = index / 4
            result.append(
                SIMD2(pixel % Self.size.width, Self.size.height - 1 - pixel / Self.size.width))
        }
        return result
    }

    private func wave(impulse: Float = 1, impact: UInt64 = 7, age: Float = 0.2) -> Wave {
        Wave(
            local: SIMD2(150, 50), start: 1, age: age, strength: impulse, radius: 16, area: 1,
            impact: impact, impulse: impulse)
    }

    // MARK: Format

    func testSettingsAreOptionalStrictAndKept() throws {
        let plain = try JSONEncoder().encode(WSSSlimePuddleConfiguration())
        XCTAssertFalse(String(decoding: plain, as: UTF8.self).contains("splash"))
        func decode(_ extra: [String: Any]) throws -> WSSSlimePuddleConfiguration {
            var values = try XCTUnwrap(
                JSONSerialization.jsonObject(with: plain) as? [String: Any])
            values.merge(extra) { $1 }
            return try JSONDecoder().decode(
                WSSSlimePuddleConfiguration.self,
                from: JSONSerialization.data(withJSONObject: values))
        }
        let defaults = try decode([:])
        XCTAssertFalse(defaults.splashes)
        XCTAssertEqual(defaults.splashStyle, .subtle)
        XCTAssertEqual(defaults.splashStrength, 1)
        XCTAssertTrue(defaults.splashAdapts)
        let all = try decode([
            "splashes": true, "splashStyle": "elongated", "splashStrength": 1.75,
            "splashAdapts": false, "impactReactions": false,
        ])
        XCTAssertEqual(
            try JSONDecoder().decode(
                WSSSlimePuddleConfiguration.self, from: JSONEncoder().encode(all)), all)
        XCTAssertEqual(all.splashStyle, .elongated)
        for invalid: [String: Any] in [
            ["splashes": NSNull()], ["splashes": "yes"], ["splashStyle": "wild"],
            ["splashStyle": NSNull()], ["splashStrength": 0.2], ["splashStrength": 2.1],
            ["splashStrength": NSNull()], ["splashAdapts": 2], ["splashCount": 3],
        ] {
            XCTAssertThrowsError(try decode(invalid), "\(invalid)")
        }
    }

    // MARK: Motion

    private func extent(_ layer: WSSSlimePuddleLayer, _ value: Wave) throws
        -> (height: Float, reach: Float, radius: Float, flight: Float, count: Int)
    {
        var result = (
            height: Float(0), reach: Float(0), radius: Float(0), flight: Float(0), count: 0
        )
        for step in 0..<70 {
            var now = value
            now.age = Float(step) / 100
            let droplets = try Splash.droplets(now, puddle: layer)
            result.count = max(result.count, droplets.count)
            if !droplets.isEmpty { result.flight = now.age }
            for drop in droplets {
                result.height = max(result.height, drop.center.y - layer.transform.center[1])
                result.reach = max(
                    result.reach, abs(drop.center.x - layer.transform.center[0]))
                result.radius = max(result.radius, (drop.radii.x * drop.radii.y).squareRoot())
            }
        }
        return result
    }

    func testStrengthScalesTheSplashWithinTheLifetimeAndCount() throws {
        for style in WSSSlimeSplashStyle.allCases {
            for reaction in WSSSlimePuddleReaction.allCases {
                let values = try [Float(0.25), 1, 2].map { strength in
                    try extent(
                        puddle {
                            $0.splashStyle = style
                            $0.reaction = reaction
                            $0.splashStrength = strength
                        }, wave(impulse: 1.6))
                }
                XCTAssertLessThan(values[0].height, values[1].height)
                XCTAssertLessThan(values[1].height, values[2].height)
                XCTAssertLessThan(values[0].reach, values[2].reach)
                XCTAssertLessThan(values[0].radius, values[2].radius)
                for value in values {
                    XCTAssertLessThanOrEqual(value.count, Splash.maximumPerImpact)
                    XCTAssertLessThan(value.flight, Splash.lifetime)
                }
            }
        }
    }

    func testAdaptationFollowsTheReactionOnlyWhenOn() throws {
        for style in WSSSlimeSplashStyle.allCases {
            func droplets(_ reaction: WSSSlimePuddleReaction, _ adapts: Bool) throws
                -> [Splash.Droplet]
            {
                try Splash.droplets(
                    wave(),
                    puddle: puddle {
                        $0.splashStyle = style
                        $0.reaction = reaction
                        $0.splashAdapts = adapts
                    })
            }
            let soft = try droplets(.soft, true)
            XCTAssertEqual(try droplets(.soft, false), soft)
            XCTAssertEqual(try droplets(.heavy, false), soft)
            XCTAssertEqual(try droplets(.ringing, false), soft)
            XCTAssertNotEqual(try droplets(.heavy, true), soft)
            XCTAssertNotEqual(try droplets(.ringing, true), soft)
        }
    }

    func testPerspectiveFlattensTheSpreadAndRotationTurnsIt() throws {
        let round = try extent(puddle(), wave())
        let flat = try extent(puddle { $0.wavePerspective = 0.25 }, wave())
        XCTAssertGreaterThan(flat.height, round.height * 0.4)
        var turned = puddle()
        turned.transform.rotation = 0.6
        let a = try Splash.droplets(wave(age: 0.1), puddle: turned)
        let b = try Splash.droplets(wave(age: 0.1), puddle: puddle())
        XCTAssertNotEqual(a.map(\.center), b.map(\.center))
    }

    func testNoMoreThanSixteenAlsoAtRasterEdges() {
        // Impacts at every tenth of a second, looked at around every boundary.
        for offset in [0.0, 1e-9, -1e-9, 0.05] {
            for step in 0..<400 {
                let time = 10 + Double(step) * 0.05 + offset
                let waves = (0..<400).compactMap { index -> Wave? in
                    let start = Double(index) * 0.1
                    guard start <= time, time - start < 2 else { return nil }
                    var value = wave()
                    value.start = start
                    value.age = Float(time - start)
                    return value
                }
                XCTAssertLessThanOrEqual(
                    Splash.impacts(waves).count * Splash.maximumPerImpact, Splash.maximumPerPuddle)
            }
        }
    }

    // MARK: Interaction and drawing

    private var sources: [(String, WSSSlimeLayer)] {
        var hanging = source()
        hanging.configuration.mode = .hangingThread
        var flow = WSSSlimeLayer(transform: .init(center: [100, 100], size: [32, 32]))
        flow.configuration.mode = .surfaceFlow
        flow.configuration.flowEnd = .drip
        flow.configuration.flowSpeed = 200
        flow.configuration.segmentLength = 90
        flow.configuration.dropSize = 30
        flow.configuration.distance = 330
        flow.flowRegion = .init(x: 80, y: 360, width: 160, height: 40)
        var path = WSSMusicNotesPath.editorDefault
        path.anchors = [
            .init(position: [0, 0.5], incoming: [0, 0.5], outgoing: [0.3, 0.5]),
            .init(position: [1, 0.5], incoming: [0.7, 0.5], outgoing: [1, 0.5]),
        ]
        flow.path = path
        return [
            ("direct", source()), ("hanging", hanging), ("flow", flow),
            (
                "formations",
                source {
                    ($0.timing, $0.dropInterval) = (.fixedInterval, 1)
                    ($0.spawnRegion, $0.regionWidth, $0.formations) = (.rectangle, 200, 4)
                }
            ),
        ]
    }

    func testEverySourceSplashesAndTakingStaysUnchanged() throws {
        for (name, layer) in sources {
            let with = try XCTUnwrap(
                try resources([.slimePuddle(puddle()), .slime(layer)]).puddleInteraction)
            let without = try XCTUnwrap(
                try resources([.slimePuddle(puddle { $0.splashes = false }), .slime(layer)])
                    .puddleInteraction)
            XCTAssertEqual(
                with.sources.drops(from: 0, to: 30), without.sources.drops(from: 0, to: 30))
            var impacts = Set<UInt64>()
            for step in 0..<300 {
                let frame = with.frame(at: 3 + Double(step) * 0.05)
                XCTAssertEqual(frame, without.frame(at: 3 + Double(step) * 0.05), name)
                for waves in frame.waves.values {
                    XCTAssertLessThanOrEqual(
                        Splash.impacts(waves).count, Splash.maximumPerPuddle / 4)
                    for wave in Splash.impacts(waves) { impacts.insert(wave.impact) }
                }
            }
            XCTAssertGreaterThan(impacts.count, 0, name)
            let value = try resources([.slimePuddle(puddle()), .slime(layer)])
            let plain = try resources([
                .slimePuddle(puddle { $0.splashes = false }), .slime(layer),
            ])
            var pixels = 0
            for time in Self.times {
                pixels += changed(try render(value, time), try render(plain, time)).count
            }
            XCTAssertGreaterThan(pixels, 0, name)
        }
    }

    func testOffMeansExactlyThePuddleWithoutSplashes() throws {
        let layer = WSSSceneLayer.slime(source())
        let plain = try resources([.slimePuddle(puddle { $0.splashes = false }), layer])
        let silent = try resources([.slimePuddle(puddle { $0.impactReactions = false }), layer])
        let bare = try resources([
            .slimePuddle(
                puddle {
                    $0.splashes = false
                    $0.impactReactions = false
                }), layer,
        ])
        let full = try resources([.slimePuddle(puddle()), layer])
        for time in Self.times {
            XCTAssertEqual(try render(silent, time), try render(bare, time))
            XCTAssertEqual(try render(full, time), try render(full, time))
        }
        // Resting pictures show a resting puddle.
        XCTAssertEqual(try render(full.stillPicture(), 0), try render(plain.stillPicture(), 0))
        XCTAssertEqual(try render(full.stillPicture(), 4), try render(plain.stillPicture(), 4))
    }

    func testSplashesLeaveTheContourAndPassThroughNoMask() throws {
        var narrow = puddle(width: 70) {
            $0.splashStyle = .strong
            $0.splashStrength = 2
        }
        narrow.transform.size = [70, 60]
        let value = try resources([.slimePuddle(narrow), .slime(source())])
        let plain = try resources([
            .slimePuddle(
                {
                    var layer = narrow
                    layer.configuration.splashes = false
                    return layer
                }()), .slime(source()),
        ])
        var outside = 0
        for time in Self.times {
            outside +=
                changed(try render(value, time), try render(plain, time))
                .filter { abs($0.x - 240) > 37 }.count
        }
        XCTAssertGreaterThan(outside, 0)
    }

    func testSplashesLieAbovePaintedAndHoledShapes() throws {
        // Two separate columns with a hole in one of them.
        var pixels = [UInt8](repeating: 0, count: 120 * 40)
        for y in 0..<40 {
            for x in 0..<120 where x < 50 || x >= 70 {
                if !(x > 90 && x < 100 && y > 10 && y < 30) { pixels[y * 120 + x] = 255 }
            }
        }
        let mask = try WSSMaskBitmap(
            width: 120, height: 40, uvScale: SIMD2(1, 1), pixels: Data(pixels))
        var painted = puddle()
        painted.shape = .custom
        painted.mask = mask.definition(path: "assets/shape.png")
        var assets: [WSSAssetID: WSSImageAsset] = [:]
        assets[WSSAssetID(value: "assets/shape.png")] = WSSImageAsset(
            width: 120, height: 40, payload: .encoded(try mask.encoded()))
        let value = try resources(
            [.slimePuddle(painted), .slime(source(x: 160))], assets: assets)
        let interaction = try XCTUnwrap(value.puddleInteraction)
        var count = 0
        for time in Self.times {
            for wave in Splash.impacts(interaction.frame(at: time).waves[0] ?? []) {
                count += try Splash.droplets(wave, puddle: painted).count
            }
        }
        XCTAssertGreaterThan(count, 0)
        _ = try render(value, 4.2)
    }

    private func block(_ color: [UInt8]) -> WSSImageAsset {
        WSSImageAsset(width: 1, height: 1, payload: .rgba8(Data(color)))
    }

    private func cover(_ name: String, x: Float, width: Float) -> WSSSceneLayer {
        .image(
            WSSImageLayer(
                asset: WSSAssetID(value: name),
                transform: WSSImageTransform(center: SIMD2(x, 150), size: SIMD2(width, 200))))
    }

    func testLaterLayersCoverTheSplashesOfTheirPuddle() throws {
        let assets = [
            WSSAssetID(value: "solid"): block([40, 90, 160, 255]),
            WSSAssetID(value: "glass"): block([200, 200, 200, 128]),
        ]
        func scene(_ splashes: Bool, _ name: String) throws -> WSSStaticResources {
            // Lower puddle, a cover over its right half, an upper puddle, sources.
            try resources(
                [
                    .slimePuddle(
                        puddle(x: 150, width: 240) {
                            $0.splashes = splashes
                            $0.splashStyle = .strong
                        }),
                    cover(name, x: 210, width: 120),
                    .slimePuddle(
                        puddle(x: 390, width: 160) {
                            $0.splashes = splashes
                            $0.splashStyle = .strong
                        }),
                    .slime(
                        source(x: 150) {
                            ($0.spawnRegion, $0.regionWidth, $0.formations) = (.rectangle, 140, 4)
                        }),
                    .slime(source(x: 390)),
                ], assets: assets)
        }
        func inCover(_ value: SIMD2<Int>) -> Bool {
            (151..<269).contains(value.x) && (51..<249).contains(value.y)
        }
        let solid = (try scene(true, "solid"), try scene(false, "solid"))
        let glass = (try scene(true, "glass"), try scene(false, "glass"))
        var open = 0
        var upper = 0
        var behindGlass = 0
        for time in Self.times {
            let hidden = changed(try render(solid.0, time), try render(solid.1, time))
            // Nothing of the lower splashes passes the opaque layer above them. Only
            // the falling drops of the sources, drawn later, may differ there.
            let drops = try XCTUnwrap(solid.0.puddleInteraction).frame(at: time)
            if drops.drops[0, default: []].isEmpty {
                XCTAssertTrue(hidden.filter(inCover).isEmpty, "\(time)")
            }
            open += hidden.filter { $0.x < 150 }.count
            upper += hidden.filter { $0.x > 310 }.count
            behindGlass +=
                changed(try render(glass.0, time), try render(glass.1, time)).filter(inCover).count
        }
        XCTAssertGreaterThan(open, 0)
        XCTAssertGreaterThan(upper, 0)
        XCTAssertGreaterThan(behindGlass, 0)
    }

    func testPresentsOnScreen() async throws {
        guard let screen = NSScreen.main else { return XCTFail("No screen available") }
        let scene = try resources([.slimePuddle(puddle()), .slime(source())]).scene
        switch await MetalPresentationProbe.run(on: screen, scene: scene, sceneTime: 4.2) {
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
        let loaded = try await helper.project("WSS-Slime-Splashes-v1")
        let resources = try await WSSStaticPreparation.shared.prepare(loaded.handle.wallpaper)
        let interaction = try XCTUnwrap(resources.puddleInteraction)
        var splashing = Set<Int>()
        for step in 0..<400 {
            for (index, waves) in interaction.frame(at: 3 + Double(step) * 0.04).waves {
                guard case .slimePuddle(let layer) = resources.scene.layers[index],
                    layer.configuration.splashes, !Splash.impacts(waves).isEmpty
                else { continue }
                splashing.insert(index)
            }
        }
        XCTAssertEqual(splashing.count, 7)
        if let output = ProcessInfo.processInfo.environment["WUPSY_SNAPSHOT"] {
            let first =
                (0..<200).lazy.compactMap { step in
                    interaction.frame(at: 6 + Double(step) * 0.05).waves[1]?.last?.start
                }.first { $0 > 6 } ?? 6
            for step in 0..<40 {
                let time = first + Double(step) * 0.015
                let bytes = try WSSStormLightingRenderTests().render(
                    resources, time: time, width: 1280, height: 720
                ).0
                try Data(bytes).write(
                    to: URL(fileURLWithPath: output + "/t\(String(format: "%02d", step)).bgra"))
            }
        }
        try await helper.tearDown()
    }

    // MARK: Editor

    func testEditorKeepsAllSplashSettings() async throws {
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

    private func exercise(_ helper: WSSMaskEditingTests) async throws {
        let doc = helper.doc!
        try doc.addSlimePuddle()
        let id = try XCTUnwrap(doc.selection?.layer)
        func change(_ update: @escaping (inout WSSSlimePuddleConfiguration) -> Void) throws {
            try doc.changeSlimePuddle(id, name: "Test") { update(&$0.configuration) }
        }
        func configuration(_ layer: WSSLayerID) -> WSSSlimePuddleConfiguration? {
            doc.slimePuddleLayer(layer)?.configuration
        }
        XCTAssertEqual(configuration(id)?.splashes, false)
        doc.undoManager.removeAllActions()
        try change {
            $0.splashes = true
            $0.splashStyle = .elongated
            $0.splashStrength = 1.5
            $0.splashAdapts = false
        }
        let set = try XCTUnwrap(configuration(id))
        doc.undoManager.undo()
        XCTAssertEqual(configuration(id)?.splashStyle, .subtle)
        doc.undoManager.redo()
        XCTAssertEqual(configuration(id), set)
        XCTAssertThrowsError(try change { $0.splashStrength = 3 })
        try change { $0.splashes = false }
        try change { $0.impactReactions = false }
        try change {
            $0.impactReactions = true
            $0.splashes = true
        }
        XCTAssertEqual(configuration(id), set)
        try await doc.setSlimePuddleShape(id, .custom)
        try await doc.manageMask(.fill)
        try await doc.setSlimePuddleShape(id, .generated)
        try await doc.setSlimePuddleShape(id, .custom)
        XCTAssertEqual(configuration(id), set)
        try await doc.duplicateLayer(id)
        let copy = try XCTUnwrap(doc.selection?.layer)
        XCTAssertNotEqual(copy, id)
        XCTAssertEqual(configuration(copy)?.splashStyle, .elongated)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = WSSEditorDocument(
            project: try await WSSEditorProjectLoader().load(helper.helper.item))
        XCTAssertEqual(reopened.state.workingModel, doc.state.workingModel)
        reopened.close()
        await reopened.waitForDraftCleanup()
    }
}
