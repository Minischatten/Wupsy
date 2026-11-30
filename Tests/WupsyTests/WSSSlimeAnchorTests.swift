import AppKit
import Metal
import XCTest
import simd

@testable import Wupsy

/// The optional anchor of the hanging filament, phase 5.4.1.
@MainActor final class WSSSlimeAnchorTests: XCTestCase {
    private typealias Prototype = WSSSlimePrototype

    private static let size = (width: 320, height: 400)
    /// The anchor in scene coordinates, Y up; row 60 of a rendered picture.
    private static let anchor = SIMD2<Float>(160, 340)

    private func layer(
        shows: Bool, change: (inout WSSSlimeConfiguration) -> Void = { _ in }
    ) -> WSSSlimeLayer {
        var layer = WSSSlimeLayer(
            transform: .init(center: [Self.anchor.x, Self.anchor.y], size: [32, 32]))
        layer.configuration.distance = 280
        layer.configuration.showsAnchor = shows
        change(&layer.configuration)
        return layer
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

    /// Green of the pixel at an offset from the anchor, Y down.
    private func pixel(_ image: [UInt8], _ x: Int, _ y: Int) -> Int {
        let row = Self.size.height - Int(Self.anchor.y) + y
        return Int(image[(row * Self.size.width + Int(Self.anchor.x) + x) * 4 + 1])
    }

    private func drawn(_ image: [UInt8]) -> Int {
        stride(from: 1, to: image.count, by: 4).reduce(0) { $0 + Int(image[$1]) }
    }

    // MARK: Format

    func testSettingIsOptionalStrictAndOmittedWhileShown() throws {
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
        let plain = try decode("")
        XCTAssertTrue(plain.showsAnchor)
        XCTAssertFalse(try text(plain).contains("showAnchor"))
        XCTAssertTrue(try decode(#","showAnchor":true"#).showsAnchor)
        let hidden = try decode(#","showAnchor":false"#)
        XCTAssertFalse(hidden.showsAnchor)
        XCTAssertTrue(try text(hidden).contains(#""showAnchor":false"#))
        XCTAssertEqual(
            try JSONDecoder().decode(
                WSSSlimeConfiguration.self, from: JSONEncoder().encode(hidden)), hidden)
        for invalid in [#","showAnchor":null"#, #","showAnchor":0"#, #","showAnchor":"no""#] {
            XCTAssertThrowsError(try decode(invalid), invalid)
        }
    }

    // MARK: Events

    func testEventsAndPuddleHitsDoNotDependOnTheAnchor() throws {
        let variants: [(String, (inout WSSSlimeConfiguration) -> Void)] = [
            ("cycle", { _ in }),
            (
                "interval",
                {
                    $0.timing = .fixedInterval
                    $0.dropInterval = 9
                    $0.intervalVariation = 0.3
                    $0.sizeVariation = 0.4
                }
            ),
            (
                "rectangle",
                {
                    $0.spawnRegion = .rectangle
                    $0.extraWait = 2
                    $0.sizeVariation = 0.3
                }
            ),
        ]
        var puddle = WSSSlimePuddleLayer(transform: .init(center: [160, 60], size: [260, 80]))
        puddle.configuration.irregularity = 0
        for (name, change) in variants {
            let shown = layer(shows: true, change: change)
            let hidden = layer(shows: false, change: change)
            let drawing = Prototype.Placement(try shown.nativeTransform(), direction: 180)
            for step in 0..<200 {
                let time = Double(step) * 0.137
                if shown.configuration.timing == .fixedInterval {
                    let a = Prototype.fixedFrames(
                        at: time, configuration: shown.configuration, drawing: drawing)
                    let b = Prototype.fixedFrames(
                        at: time, configuration: hidden.configuration, drawing: drawing)
                    XCTAssertEqual(a.source, b.source, name)
                    XCTAssertEqual(a.previousDrops, b.previousDrops, name)
                } else {
                    XCTAssertEqual(
                        Prototype.hangingThreadFrame(
                            at: time, configuration: shown.configuration, drawing: drawing),
                        Prototype.hangingThreadFrame(
                            at: time, configuration: hidden.configuration, drawing: drawing),
                        name)
                }
            }
            let a = try XCTUnwrap(
                try resources([.slimePuddle(puddle), .slime(shown)]).puddleInteraction)
            let b = try XCTUnwrap(
                try resources([.slimePuddle(puddle), .slime(hidden)]).puddleInteraction)
            let drops = a.sources.drops(from: 0, to: 40)
            XCTAssertFalse(drops.isEmpty, name)
            XCTAssertEqual(drops, b.sources.drops(from: 0, to: 40), name)
            for drop in drops {
                XCTAssertEqual(a.hit(drop), b.hit(drop), name)
            }
            for step in 0..<150 {
                XCTAssertEqual(a.frame(at: Double(step) * 0.2), b.frame(at: Double(step) * 0.2))
            }
        }
    }

    // MARK: Drawing

    func testHiddenAnchorLeavesNothingAtRestAndAfterRetraction() throws {
        for rectangle in [false, true] {
            let change: (inout WSSSlimeConfiguration) -> Void = {
                if rectangle {
                    $0.spawnRegion = .rectangle
                    $0.regionWidth = 4
                    $0.regionHeight = 4
                }
            }
            let shown = try resources([.slime(layer(shows: true, change: change))])
            let hidden = try resources([.slime(layer(shows: false, change: change))])
            // Before the filament forms, and once it has retracted.
            for time in [0.0, 0.28, 5.2, 6.9] {
                XCTAssertEqual(drawn(try render(hidden, time).falling(below: 150)), 0, "\(time)")
                XCTAssertEqual(drawnNearAnchor(try render(hidden, time)), 0, "\(time)")
            }
            XCTAssertGreaterThan(drawnNearAnchor(try render(shown, 0.28)), 0)
            // A resting source, as the static Canvas and cycle speed zero show it.
            let resting = try resources([
                .slime(
                    layer(shows: false) {
                        change(&$0)
                        $0.speed = 0
                    })
            ])
            for time in [0.0, 3.0, 100.0] {
                XCTAssertEqual(drawn(try render(resting, time)), 0)
            }
            XCTAssertEqual(drawn(try render(hidden.stillPicture(), 0)), 0)
        }
    }

    private func drawnNearAnchor(_ image: [UInt8]) -> Int {
        var sum = 0
        for y in -30...30 {
            for x in -30...30 { sum += pixel(image, x, y) }
        }
        return sum
    }

    func testOnlyTheAnchorGoesWhileFilamentAndDropStay() throws {
        let shown = try resources([.slime(layer(shows: true))])
        let hidden = try resources([.slime(layer(shows: false))])
        for time in [2.0, 3.0, 3.7, 3.9, 4.3] {
            let a = try render(shown, time)
            let b = try render(hidden, time)
            // The pad reaches 16 to each side, the filament root 9.
            XCTAssertGreaterThan(pixel(a, 13, 0), 10, "\(time)")
            if time < 3.8 {
                XCTAssertEqual(pixel(b, 13, 0), 0, "\(time)")
                XCTAssertGreaterThan(pixel(b, 0, 12), 10, "\(time)")
            }
            // Everything well below the anchor is drawn as before.
            let below = (60 + 30) * Self.size.width * 4
            XCTAssertEqual(Array(a[below...]), Array(b[below...]), "\(time)")
        }
        XCTAssertEqual(
            pixel(try render(hidden, 3.0), 0, 0), pixel(try render(shown, 3.0), 0, 0),
            accuracy: 40)
    }

    func testFilamentEmergesAndRetractsWithoutSteps() throws {
        let shown = try resources([.slime(layer(shows: true))])
        let hidden = try resources([.slime(layer(shows: false))])
        // Total change of the picture between neighboring sixtieths.
        func largest(_ value: WSSStaticResources) throws -> Int {
            var previous = try render(value, 0)
            var result = 0
            for step in 1...420 {
                let next = try render(value, Double(step) / 60)
                var change = 0
                for index in stride(from: 1, to: next.count, by: 4) {
                    change += abs(Int(next[index]) - Int(previous[index]))
                }
                result = max(result, change)
                previous = next
            }
            return result
        }
        let reference = try largest(shown)
        XCTAssertLessThanOrEqual(try largest(hidden), reference * 5 / 4)
    }

    func testOtherModesIgnoreTheSetting() throws {
        for mode in [WSSSlimeConfiguration.Mode.directDrop] {
            let a = try resources([.slime(layer(shows: true) { $0.mode = mode })])
            let b = try resources([.slime(layer(shows: false) { $0.mode = mode })])
            for time in [0.0, 0.5, 1.4] {
                XCTAssertEqual(try render(a, time), try render(b, time))
            }
        }
    }

    func testPresentsOnScreen() async throws {
        guard let screen = NSScreen.main else { return XCTFail("No screen available") }
        let scene = try resources([.slime(layer(shows: false))]).scene
        switch await MetalPresentationProbe.run(on: screen, scene: scene, sceneTime: 3) {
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
        let loaded = try await helper.project("WSS-Slime-Anchor-v1")
        let resources = try await WSSStaticPreparation.shared.prepare(loaded.handle.wallpaper)
        let hidden = loaded.document.layers.compactMap {
            if case .slime(let layer) = $0.content { return layer.configuration.showsAnchor }
            return nil
        }
        XCTAssertEqual(hidden, [true, false, true, false, false, false])
        let interaction = try XCTUnwrap(resources.puddleInteraction)
        XCTAssertTrue(
            interaction.sources.drops(from: 0, to: 30).contains { interaction.hit($0) != nil })
        if let output = ProcessInfo.processInfo.environment["WUPSY_SNAPSHOT"] {
            for time in [0.2, 1.2, 3.0, 4.2] {
                let bytes = try WSSStormLightingRenderTests().render(
                    resources, time: time, width: 1280, height: 720
                ).0
                try Data(bytes).write(to: URL(fileURLWithPath: output + "/t\(time).bgra"))
            }
        }
        try await helper.tearDown()
    }

    // MARK: Editor

    func testEditorKeepsTheChoiceAndTheHandlesOfAnInvisibleSource() async throws {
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
        try doc.addSlime()
        let id = try XCTUnwrap(doc.selection?.layer)
        XCTAssertEqual(doc.slimeLayer(id)?.configuration.showsAnchor, true)
        doc.undoManager.removeAllActions()
        try doc.changeSlime(id, name: "Anchor") { $0.configuration.showsAnchor = false }
        doc.undoManager.undo()
        XCTAssertEqual(doc.slimeLayer(id)?.configuration.showsAnchor, true)
        doc.undoManager.redo()
        let hidden = try XCTUnwrap(doc.slimeLayer(id))
        XCTAssertFalse(hidden.configuration.showsAnchor)
        for mode in [WSSSlimeConfiguration.Mode.directDrop, .surfaceFlow, .hangingThread] {
            try doc.changeSlimeMode(id, to: mode)
            XCTAssertEqual(doc.slimeLayer(id)?.configuration.showsAnchor, false, mode.rawValue)
        }
        try await doc.duplicateLayer(id)
        let copy = try XCTUnwrap(doc.selection?.layer)
        XCTAssertNotEqual(copy, id)
        XCTAssertEqual(doc.slimeLayer(copy)?.configuration.showsAnchor, false)

        // Nothing is visible, the handles are.
        doc.select(.layer(id))
        XCTAssertTrue(doc.activateTransformMode(id))
        let canvas = WSSCanvasScrollView(document: doc)
        defer { canvas.shutdown() }
        canvas.update(doc, zoom: 4)
        XCTAssertTrue(canvas.surface.showsTransformHandles)

        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = WSSEditorDocument(
            project: try await WSSEditorProjectLoader().load(helper.helper.item))
        XCTAssertEqual(reopened.state.workingModel, doc.state.workingModel)
        XCTAssertEqual(
            reopened.state.workingModel.layers.suffix(2).compactMap {
                if case .slime(let layer) = $0.content { return layer.configuration.showsAnchor }
                return nil
            }, [false, false])
        reopened.close()
        await reopened.waitForDraftCleanup()
    }
}

extension [UInt8] {
    /// The rows of a 320 wide picture from a row downwards.
    fileprivate func falling(below row: Int) -> [UInt8] {
        Array(self[(row * 320 * 4)...])
    }
}
