import AppKit
import Metal
import SwiftUI
import XCTest
import simd

@testable import Wupsy

/// Regular impact reactions of phase 5.3 C.
@MainActor final class WSSSlimePuddleReactionTests: XCTestCase {
    private typealias Interaction = WSSSlimePuddleInteraction
    private typealias Configuration = WSSSlimePuddleConfiguration

    private func puddle(
        _ x: Float = 320, _ y: Float = 100, width: Float = 360, height: Float = 150,
        change: (inout Configuration) -> Void = { _ in }
    ) -> WSSSceneLayer {
        var layer = WSSSlimePuddleLayer(
            transform: .init(center: [x, y], size: [width, height]))
        layer.configuration.irregularity = 0
        layer.configuration.undulation = 0
        layer.configuration.color = .init(red: 0.2, green: 0.6, blue: 0.15)
        change(&layer.configuration)
        return .slimePuddle(layer)
    }

    private func direct(
        _ x: Float = 320, change: (inout WSSSlimeConfiguration) -> Void = { _ in }
    ) -> WSSSceneLayer {
        var layer = WSSSlimeLayer(transform: .init(center: [x, 440], size: [32, 32]))
        layer.configuration.mode = .directDrop
        layer.configuration.distance = 380
        layer.configuration.dropSize = 30
        change(&layer.configuration)
        return .slime(layer)
    }

    private func resources(_ layers: [WSSSceneLayer]) throws -> WSSStaticResources {
        try WSSStaticResources(
            scene: WSSScene(width: 640, height: 480, background: SIMD3(0, 0, 0), layers: layers),
            assets: WSSStaticTests.Assets(values: [:]), device: WSSStaticTests().device())
    }

    private func firstHit(_ interaction: Interaction) throws -> Interaction.Hit {
        try XCTUnwrap(
            interaction.sources.drops(from: 0, to: 40).lazy.filter { $0.release > 0 }
                .compactMap { interaction.hit($0) }.first)
    }

    // MARK: Format

    func testSettingsAreOptionalStrictAndKeptWhileOff() throws {
        func decode(_ extra: String) throws -> Configuration {
            let base =
                #""irregularity":0.2,"seed":1,"doming":0,"rimWidth":22,"undulation":1,"#
                + #""color":{"red":0,"green":0,"blue":0},"#
                + #""reflectionColor":{"red":1,"green":1,"blue":1},"opacity":1,"gloss":1"#
            return try JSONDecoder().decode(
                Configuration.self, from: Data("{\(base)\(extra)}".utf8))
        }
        // A puddle saved before reactions existed.
        let old = try decode("")
        XCTAssertTrue(old.impactReactions)
        XCTAssertEqual(old.reaction, .soft)
        XCTAssertEqual(old.reactionStrength, 1)
        XCTAssertEqual(old.wavePerspective, 1)
        func keys(_ value: Configuration) throws -> Set<String> {
            let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(value))
            return Set((object as! [String: Any]).keys)
        }
        XCTAssertEqual(try keys(old).count, 9)
        var changed = old
        changed.impactReactions = false
        changed.reaction = .heavy
        changed.reactionStrength = 1.5
        changed.wavePerspective = 0.4
        XCTAssertEqual(try keys(changed).count, 13)
        XCTAssertEqual(
            try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(changed)),
            changed)
        for invalid in [
            #","reaction":"splash""#, #","reaction":null"#, #","impactReactions":null"#,
            #","reactionStrength":0.2"#, #","reactionStrength":2.1"#,
            #","wavePerspective":0.2"#, #","wavePerspective":1.1"#, #","waves":3"#,
        ] {
            XCTAssertThrowsError(try decode(invalid), invalid)
        }
    }

    // MARK: Geometry on shapes like later painted ones

    private func field(_ shape: WSSSlimePuddleShape) throws -> WSSSlimePuddleField {
        var parameters = WSSSlimePuddleField.Parameters()
        parameters.undulation = 0
        return try WSSSlimePuddleField(
            mask: try shape.mask(), size: shape.size, parameters: parameters)
    }

    func testStretchesRespectHolesGapsAndNarrowParts() throws {
        func stretch(
            _ shape: WSSSlimePuddleShape, x: Float, diameter: Float, from: Float = -200,
            limit: Float = 600
        ) throws -> WSSSlimePuddleStretch? {
            let field = try field(shape)
            return WSSSlimePuddleStretch.first(diameter: diameter, limit: limit, end: 800) {
                field.signedDistance(at: SIMD2(x, from + $0))
            }
        }
        // Through the large hole the ring above it is met first.
        let ring = try XCTUnwrap(try stretch(.holes, x: 128, diameter: 24))
        XCTAssertLessThan(ring.exit - 200, 84)
        // A gap between separate areas, and the rectangle's empty corner.
        XCTAssertNil(try stretch(.islands, x: 214, diameter: 20))
        XCTAssertNil(try stretch(.ellipse, x: 12, diameter: 28))
        // A thin connection holds a small drop, a large one passes.
        XCTAssertNotNil(try stretch(.narrow, x: 396, diameter: 18))
        XCTAssertNil(try stretch(.narrow, x: 396, diameter: 44))
        // Beyond the fall distance nothing counts.
        XCTAssertNil(try stretch(.ellipse, x: 240, diameter: 28, limit: 100))
    }

    func testAreasKeepSeparateShapesApart() throws {
        let field = try field(.islands)
        let areas = WSSSlimePuddleField.areas(field.distance, width: field.width)
        let first = areas[field.index(at: [92, 112])]
        let second = areas[field.index(at: [268, 78])]
        XCTAssertNotEqual(first, 0)
        XCTAssertNotEqual(second, 0)
        XCTAssertNotEqual(first, second)
        // Just beyond its contour an area still applies.
        XCTAssertEqual(areas[field.index(at: [26, 112])], first)
    }

    // MARK: Waves from the shared hits

    func testEverySourceStartsAWaveAtItsContact() throws {
        var hanging = WSSSlimeLayer(transform: .init(center: [320, 440], size: [32, 32]))
        hanging.configuration.distance = 380
        hanging.configuration.dropSize = 30
        var flow = WSSSlimeLayer(transform: .init(center: [100, 100], size: [32, 32]))
        flow.configuration.mode = .surfaceFlow
        flow.configuration.flowEnd = .drip
        flow.configuration.flowSpeed = 200
        flow.configuration.distance = 380
        flow.configuration.dropSize = 30
        flow.flowRegion = .init(x: 160, y: 400, width: 160, height: 40)
        var path = WSSMusicNotesPath.editorDefault
        path.anchors = [
            .init(position: [0, 0.5], incoming: [0, 0.5], outgoing: [0.3, 0.5]),
            .init(position: [1, 0.5], incoming: [0.7, 0.5], outgoing: [1, 0.5]),
        ]
        flow.path = path
        for source in [direct(), .slime(hanging), .slime(flow)] {
            let interaction = try XCTUnwrap(
                try resources([puddle(), source]).puddleInteraction)
            let hit = try firstHit(interaction)
            XCTAssertNil(interaction.frame(at: hit.contactTime - 0.001).waves[0])
            let wave = try XCTUnwrap(interaction.frame(at: hit.contactTime + 0.5).waves[0]?.last)
            XCTAssertEqual(wave.start, hit.contactTime)
            XCTAssertEqual(wave.age, 0.5, accuracy: 1e-5)
            XCTAssertGreaterThanOrEqual(wave.strength, 0.35)
            XCTAssertLessThanOrEqual(wave.strength, 1.5)
            // Sunk long ago, its wave still shows; later nothing is left.
            XCTAssertNil(
                interaction.frame(at: hit.contactTime + 1).drops[0]?.first { $0.sinking > 0 })
            XCTAssertNotNil(interaction.frame(at: hit.contactTime + 1.9).waves[0])
            XCTAssertFalse(
                (interaction.frame(at: hit.contactTime + Interaction.waveLifetime + 0.001)
                    .waves[0] ?? []).contains { $0.start == hit.contactTime })
        }
    }

    func testSwitchingReactionsOffKeepsTheTaking() throws {
        let on = try XCTUnwrap(try resources([puddle(), direct()]).puddleInteraction)
        let off = try XCTUnwrap(
            try resources([puddle { $0.impactReactions = false }, direct()]).puddleInteraction)
        let strong = try XCTUnwrap(
            try resources([puddle { $0.reactionStrength = 2 }, direct()]).puddleInteraction)
        let hit = try firstHit(on)
        for offset in [-0.05, 0.05, 0.2, 0.5, 1.5] {
            let time = hit.contactTime + offset
            let reacting = on.frame(at: time)
            let quiet = off.frame(at: time)
            XCTAssertTrue(quiet.waves.isEmpty)
            XCTAssertEqual(quiet.takes, reacting.takes)
            XCTAssertEqual(quiet.drops, reacting.drops)
            XCTAssertEqual(
                strong.frame(at: time).waves[0]?.last?.strength,
                reacting.waves[0]?.last.map { $0.strength * 2 })
        }
    }

    private func dense(_ change: (inout Configuration) -> Void = { _ in }) -> [WSSSceneLayer] {
        [puddle(320, 100, width: 600, change: change)]
            + (0..<8).map { index in
                direct(80 + 68 * Float(index)) {
                    $0.timing = .fixedInterval
                    $0.dropInterval = 0.3
                    $0.speed = 3
                    $0.dropSize = 20
                    $0.cycleOffset = 0.11 * Float(index)
                }
            }
    }

    func testBudgetsHoldAtHighFrequency() throws {
        let interaction = try XCTUnwrap(try resources(dense()).puddleInteraction)
        var most = 0
        var previous: [Double: Float] = [:]
        var time = 2.0
        while time < 8 {
            let frame = interaction.frame(at: time)
            let waves = frame.waves[0] ?? []
            most = max(most, waves.count)
            let rasters = waves.map { Int(($0.start / Interaction.raster).rounded(.down)) }
            XCTAssertEqual(Set(rasters).count, rasters.count, "one wave per raster")
            XCTAssertLessThanOrEqual(frame.sinking[0] ?? 0, Interaction.maximumSinking)
            var current: [Double: Float] = [:]
            for wave in waves { current[wave.start] = wave.strength }
            // No wave disappears while clearly visible.
            for (start, strength) in previous where current[start] == nil {
                XCTAssertTrue(
                    strength < 0.1 || time - start >= Interaction.waveLifetime - 0.02,
                    "\(strength) \(time)")
            }
            previous = current
            time += 0.01
        }
        XCTAssertGreaterThanOrEqual(most, Interaction.regularWaves)
        XCTAssertLessThanOrEqual(most, Interaction.maximumWaves)
        // Backwards and repeated, the same.
        let times = [3.0, 3.0 + 1.0 / 60, 5.5, 100_000.25]
        XCTAssertEqual(
            times.map { interaction.frame(at: $0) },
            times.reversed().map { interaction.frame(at: $0) }.reversed())
    }

    // MARK: Metal

    private struct Image: Equatable {
        let bytes: Data
        func value(_ x: Int, _ y: Int, _ c: Int) -> Int { Int(bytes[(y * 640 + x) * 4 + c]) }
        /// Pixels around the puddle's middle that differ.
        func changed(_ other: Image, threshold: Int = 3) -> [SIMD2<Double>] {
            var points: [SIMD2<Double>] = []
            for y in 305..<455 {
                for x in 150..<490
                where (0..<3).contains(where: {
                    abs(value(x, y, $0) - other.value(x, y, $0)) > threshold
                }) {
                    points.append(SIMD2(Double(x), Double(y)))
                }
            }
            return points
        }
    }

    private func render(_ resources: WSSStaticResources, _ time: Double) throws -> Image {
        Image(
            bytes: try WSSStormLightingRenderTests().render(
                resources, time: time, width: 640, height: 480
            ).0)
    }

    /// A single drop on the middle, and the puddle alone.
    private func single(_ change: (inout Configuration) -> Void = { _ in }) throws
        -> (resources: WSSStaticResources, rest: Image, contact: Double)
    {
        let resources = try resources([puddle(change: change), direct()])
        let rest = try render(try self.resources([puddle(change: change)]), 0)
        let hit = try firstHit(try XCTUnwrap(resources.puddleInteraction))
        return (resources, rest, hit.contactTime)
    }

    func testMetalReactionsAppearDifferAndReturnToRest() throws {
        var images: [Image] = []
        for reaction in WSSSlimePuddleReaction.allCases {
            let value = try single { $0.reaction = reaction }
            let shown = try render(value.resources, value.contact + 0.45)
            XCTAssertGreaterThan(shown.changed(value.rest).count, 150, reaction.rawValue)
            // After the wave and before the next drop the resting puddle is exact.
            XCTAssertEqual(
                try render(value.resources, value.contact + Interaction.waveLifetime + 0.01)
                    .changed(value.rest, threshold: 0).count, 0, reaction.rawValue)
            images.append(shown)
        }
        XCTAssertEqual(Set(images.map(\.bytes)).count, 3)
        // Off: the same taking, no ripple once the drop has sunk.
        let quiet = try single { $0.impactReactions = false }
        XCTAssertEqual(
            try render(quiet.resources, quiet.contact + 0.45).changed(quiet.rest).count, 0)
    }

    /// Extent of the changed pixels along their main axes.
    private func shape(_ points: [SIMD2<Double>]) -> (ratio: Double, angle: Double) {
        let count = Double(points.count)
        let mean = points.reduce(SIMD2<Double>.zero, +) / count
        var xx = 0.0
        var yy = 0.0
        var xy = 0.0
        for point in points {
            let d = point - mean
            xx += d.x * d.x / count
            yy += d.y * d.y / count
            xy += d.x * d.y / count
        }
        let half = ((xx - yy) * (xx - yy) / 4 + xy * xy).squareRoot()
        return (
            (((xx + yy) / 2 - half) / ((xx + yy) / 2 + half)).squareRoot(),
            atan2(2 * xy, xx - yy) / 2
        )
    }

    func testMetalWavePerspectiveFlattensAndTurnsWithThePuddle() throws {
        let circle = try single()
        let flat = try single { $0.wavePerspective = 0.4 }
        let round = shape(try render(circle.resources, circle.contact + 0.45).changed(circle.rest))
        let squeezed = shape(try render(flat.resources, flat.contact + 0.45).changed(flat.rest))
        XCTAssertLessThan(squeezed.ratio, 0.7 * round.ratio)
        XCTAssertEqual(squeezed.angle, 0, accuracy: 0.12)
        // Turned by 20 degrees against the clock, the ellipse turns with it.
        var turned = WSSSlimePuddleLayer(transform: .init(center: [320, 100], size: [360, 150]))
        turned.configuration.irregularity = 0
        turned.configuration.undulation = 0
        turned.configuration.color = .init(red: 0.2, green: 0.6, blue: 0.15)
        turned.configuration.wavePerspective = 0.4
        turned.transform.rotation = .pi / 9
        let resources = try resources([.slimePuddle(turned), direct()])
        let rest = try render(try self.resources([.slimePuddle(turned)]), 0)
        let hit = try firstHit(try XCTUnwrap(resources.puddleInteraction))
        XCTAssertEqual(
            shape(try render(resources, hit.contactTime + 0.45).changed(rest)).angle,
            -.pi / 9, accuracy: 0.15)
    }

    func testMetalReactionsAddNoOpacity() throws {
        // Puddle and drop of one translucent material without reflections.
        let resources = try resources([
            puddle {
                $0.opacity = 0.4
                $0.gloss = 0
            },
            direct {
                $0.opacity = 0.4
                $0.gloss = 0
                $0.color = .init(red: 0.2, green: 0.6, blue: 0.15)
            },
        ])
        let contact = try firstHit(try XCTUnwrap(resources.puddleInteraction)).contactTime
        // One layer of this material at this opacity.
        let single = Int(0.4 * 255) + 3
        for offset in [0.05, 0.2, 0.45, 0.8] {
            let image = try render(resources, contact + offset)
            for y in 330..<430 {
                for x in 200..<440 {
                    XCTAssertLessThanOrEqual(image.value(x, y, 1), single)
                }
            }
        }
    }

    /// On a shape with separate areas a wave stays in its own.
    func testMetalWavesStayInTheirArea() throws {
        let device = try WSSStaticTests().device()
        let field = try field(.islands)
        var layer = WSSSlimePuddleLayer(
            transform: .init(center: [320, 240], size: [480, 240]))
        layer.configuration.color = .init(red: 0.2, green: 0.6, blue: 0.15)
        let surface = try WSSSlimePuddlePrepared.uncached(
            layer.surface, field: field, device: device)
        let renderer = try WSSSlimePuddleRenderer(device: device)
        let queue = try XCTUnwrap(device.makeCommandQueue())
        func render(_ waves: [Interaction.Wave]) throws -> Image {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm, width: 640, height: 480, mipmapped: false)
            descriptor.usage = .renderTarget
            descriptor.storageMode = .shared
            let texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1)
            let command = try XCTUnwrap(queue.makeCommandBuffer())
            let encoder = try XCTUnwrap(command.makeRenderCommandEncoder(descriptor: pass))
            try renderer.encode(
                layer, surface: surface, canvas: SIMD2(640, 480), waves: waves, encoder: encoder)
            encoder.endEncoding()
            command.commit()
            command.waitUntilCompleted()
            var bytes = Data(count: 640 * 480 * 4)
            bytes.withUnsafeMutableBytes {
                texture.getBytes(
                    $0.baseAddress!, bytesPerRow: 640 * 4, from: MTLRegionMake2D(0, 0, 640, 480),
                    mipmapLevel: 0)
            }
            return Image(bytes: bytes)
        }
        // The mask rectangle starts at canvas pixel (80, 120).
        let at = SIMD2<Float>(92, 112)
        let wave = Interaction.Wave(
            local: at, start: 0, age: 0.9, strength: 1.5, radius: 20,
            area: surface.area(at: at))
        let rest = try render([])
        let shown = try render([wave])
        var changed: [Int] = []
        for y in 120..<360 {
            for x in 80..<560
            where (0..<3).contains(where: {
                abs(shown.value(x, y, $0) - rest.value(x, y, $0)) > 1
            }) {
                changed.append(x - 80)
            }
        }
        XCTAssertGreaterThan(changed.count, 100)
        // The next area begins at x = 224.
        XCTAssertLessThan(changed.max() ?? 0, 200)
    }

    func testStillPictureShowsTheRestingPuddle() throws {
        let layers = [puddle(), direct { $0.cycleOffset = 0.9 }]
        let animated = try resources(layers)
        XCTAssertNotNil(animated.puddleInteraction)
        let still = animated.stillPicture()
        XCTAssertNil(still.puddleInteraction)
        XCTAssertTrue(still.sharesPreparedResources(with: animated))
        XCTAssertFalse(try resources([puddle()]).isAnimated)
    }

    // MARK: Acceptance wallpapers

    func testAcceptanceWallpapersShowTheirCases() async throws {
        for (wallpaper, puddles) in [("Reactions", 8), ("Impacts", 7)] {
            let helper = WSSEditorLivePreviewTests()
            try await helper.setUp()
            let loaded = try await helper.project("WSS-Slime-Puddle-\(wallpaper)-v1")
            let resources = try await WSSStaticPreparation.shared.prepare(loaded.handle.wallpaper)
            XCTAssertEqual(resources.slimePuddles.count, puddles, wallpaper)
            let interaction = try XCTUnwrap(resources.puddleInteraction, wallpaper)
            // Every source of both wallpapers meets a puddle.
            var missed = Set<Int>()
            for drop in interaction.sources.drops(from: 0, to: 30)
            where interaction.hit(drop) == nil {
                missed.insert(interaction.sources.sources[drop.source].layer)
            }
            XCTAssertEqual(missed, [], wallpaper)
            var reacting = Set<Int>()
            var time = 3.0
            while time < 14 {
                let frame = interaction.frame(at: time)
                reacting.formUnion(frame.waves.keys)
                XCTAssertLessThanOrEqual(
                    frame.waves.values.map(\.count).max() ?? 0, Interaction.maximumWaves)
                time += 0.1
            }
            // All puddles react except the one with reactions off.
            XCTAssertEqual(reacting.count, 7, wallpaper)
            try await helper.tearDown()
        }
    }

    // MARK: Editor

    func testInspectorKeepsHiddenValuesPerPuddle() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        do {
            try await exercise(helper.doc)
        } catch {
            try await helper.tearDown()
            throw error
        }
        try await helper.tearDown()
    }

    private func exercise(_ doc: WSSEditorDocument) async throws {
        try doc.addSlimePuddle()
        let first = try XCTUnwrap(doc.selection?.layer)
        try await doc.duplicateLayer(first)
        let second = try XCTUnwrap(doc.selection?.layer)
        try type("150", in: "reactionStrength", rejecting: "201", of: first, doc)
        try type("40", in: "wavePerspective", rejecting: "24", of: first, doc)
        try doc.changeSlimePuddle(first, name: "Reaction") { $0.configuration.reaction = .ringing }
        let configured = try XCTUnwrap(doc.slimePuddleLayer(first))
        XCTAssertEqual(configured.configuration.reactionStrength, 1.5)
        XCTAssertEqual(configured.configuration.wavePerspective, 0.4)
        XCTAssertEqual(doc.slimePuddleLayer(second)?.configuration.reaction, .soft)
        XCTAssertEqual(doc.slimePuddleLayer(second)?.configuration.reactionStrength, 1)

        // Off hides the settings and keeps them, also after saving.
        doc.undoManager.removeAllActions()
        try doc.changeSlimePuddle(first, name: "Reactions") {
            $0.configuration.impactReactions = false
        }
        XCTAssertNil(try field("reactionStrength", of: first, doc))
        XCTAssertNil(try field("wavePerspective", of: first, doc))
        doc.undoManager.undo()
        XCTAssertEqual(doc.slimePuddleLayer(first), configured)
        doc.undoManager.redo()
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, doc.state.workingModel)
        try doc.changeSlimePuddle(first, name: "Reactions") {
            $0.configuration.impactReactions = true
        }
        XCTAssertEqual(doc.slimePuddleLayer(first), configured)
    }

    private func field(_ key: String, of layer: WSSLayerID, _ document: WSSEditorDocument) throws
        -> NSTextField?
    {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 1100),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        windows.append(window)
        let hosting = NSHostingView(
            rootView: WSSSlimePuddleParameterControls(document: document, layer: layer))
        window.contentView = hosting
        window.orderFront(nil)
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        func find(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField,
                field.accessibilityLabel() == WSSSlimePuddleText.text(key)
            {
                return field
            }
            return view.subviews.lazy.compactMap { find($0) }.first
        }
        return find(hosting)
    }

    /// Windows opened by `field`; closed after every test, also after a failure.
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows {
            window.close()
            XCTAssertFalse(window.isVisible, "a parameter window stays visible")
            window.contentView = nil
        }
        windows = []
        try await super.tearDown()
    }

    private func type(
        _ text: String, in key: String, rejecting invalid: String, of layer: WSSLayerID,
        _ document: WSSEditorDocument
    ) throws {
        let field = try XCTUnwrap(try field(key, of: layer, document), key)
        let coordinator = try XCTUnwrap(field.delegate as? WSSParameterTextField.Coordinator)
        let before = document.state.workingModel
        field.stringValue = invalid
        XCTAssertFalse(coordinator.accept(field), invalid)
        XCTAssertEqual(document.state.workingModel, before)
        field.stringValue = text
        XCTAssertTrue(coordinator.accept(field), text)
    }
}
