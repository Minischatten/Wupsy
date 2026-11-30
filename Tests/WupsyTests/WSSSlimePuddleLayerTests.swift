import AppKit
import Metal
import SwiftUI
import XCTest
import simd

@testable import Wupsy

/// The regular Slime Puddle layer of phase 5.2.
@MainActor final class WSSSlimePuddleLayerTests: XCTestCase {
    private typealias Puddle = WSSSlimePuddleLayer

    private static var fixtureRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Test-Wallpaper/WSS-Slime-Puddle-v1")
    }

    private func fixture() throws -> WSSSceneDocumentV1 {
        try WSSSceneDocumentV1.load(
            entry: Self.fixtureRoot.appendingPathComponent("scene.wss.json"),
            root: Self.fixtureRoot)
    }

    private func puddles(_ model: WSSSceneDocumentV1) -> [Puddle] {
        model.layers.compactMap {
            if case .slimePuddle(let layer) = $0.content { return layer }
            return nil
        }
    }

    private func puddle(
        center: SIMD2<Float> = SIMD2(160, 90), size: SIMD2<Float> = SIMD2(200, 120),
        change: (inout WSSSlimePuddleConfiguration) -> Void = { _ in }
    ) -> Puddle {
        var layer = Puddle(
            transform: .init(center: [center.x, center.y], size: [size.x, size.y]))
        layer.configuration.undulation = 0
        change(&layer.configuration)
        return layer
    }

    // MARK: Format

    func testFixtureRoundTripAndSharedMaterialDefaults() throws {
        let model = try fixture()
        let layers = puddles(model)
        XCTAssertEqual(layers.count, Puddle.maximumLayers)
        XCTAssertEqual(Set(layers.map(\.configuration.seed)).count, 8)
        XCTAssertTrue(model.referencedPaths.allSatisfy { $0 == "assets/floor.png" })
        let data = try model.encoded()
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: data), model)
        let scene = try model.scene()
        XCTAssertFalse(scene.isAnimated)
        let defaults = WSSSlimePuddleConfiguration()
        XCTAssertEqual(defaults.color, WSSSlimeConfiguration().color)
        XCTAssertEqual(defaults.reflectionColor, WSSSlimeConfiguration.defaultReflectionColor)
        XCTAssertEqual(defaults.rimWidth, 22)
        XCTAssertEqual(defaults.doming, 0)
        XCTAssertEqual(defaults.undulation, 1)
    }

    func testStrictValidation() throws {
        let data = try Data(
            contentsOf: Self.fixtureRoot.appendingPathComponent("scene.wss.json"))
        func rejects(
            _ label: String, _ change: (inout [String: Any]) -> Void,
            file: StaticString = #filePath, line: UInt = #line
        ) throws {
            var root = try XCTUnwrap(
                JSONSerialization.jsonObject(with: data) as? [String: Any])
            var layers = try XCTUnwrap(root["layers"] as? [[String: Any]])
            change(&layers[1])
            root["layers"] = layers
            XCTAssertThrowsError(
                try WSSSceneDocumentV1.decode(
                    data: JSONSerialization.data(withJSONObject: root)), label, file: file,
                line: line)
        }
        func values(_ layer: inout [String: Any], _ change: (inout [String: Any]) -> Void) {
            var puddle = layer["puddle"] as! [String: Any]
            change(&puddle)
            layer["puddle"] = puddle
        }
        try rejects("unknown layer field") { $0["shape"] = "painted" }
        try rejects("unknown setting") { layer in values(&layer) { $0["reaction"] = "soft" } }
        for key in WSSSlimePuddleConfiguration().keys {
            try rejects("missing \(key)") { layer in values(&layer) { $0[key] = nil } }
        }
        for value in WSSSlimePuddleConfiguration.Value.allCases {
            for outside in [value.range.lowerBound - 0.01, value.range.upperBound + 0.01] {
                try rejects("\(value) \(outside)") { layer in
                    values(&layer) { $0[value.rawValue] = outside }
                }
            }
        }
        try rejects("color") { layer in
            values(&layer) { $0["color"] = ["red": 1.2, "green": 0, "blue": 0] }
        }
        try rejects("seed") { layer in values(&layer) { $0["seed"] = -1 } }
        try rejects("no transform") { $0["transform"] = nil }
        for size in [[15, 100], [100, 4097]] {
            try rejects("size \(size)") {
                $0["transform"] = ["center": [0, 0], "size": size]
            }
        }
    }

    func testSceneBudgetIsSeparateFromSlimeSources() throws {
        let layer = WSSSceneLayer.slimePuddle(puddle())
        var scene = WSSScene(
            width: 320, height: 180, layers: Array(repeating: layer, count: 8))
        XCTAssertNoThrow(try scene.validate())
        let sources = WSSSceneLayer.slime(
            WSSSlimeLayer(transform: .init(center: [10, 10], size: [32, 32])))
        scene.layers += Array(repeating: sources, count: WSSSlimeLayer.maximumLayers)
        XCTAssertNoThrow(try scene.validate())
        scene.layers.append(layer)
        XCTAssertThrowsError(try scene.validate())
    }

    // MARK: Shape and resources

    func testShapeIsDeterministicAndStaysInOnePiece() throws {
        func mask(_ seed: UInt32, _ irregularity: Float) throws -> WSSMaskBitmap {
            try WSSSlimePuddleOutline.mask(
                size: [300, 160], seed: seed, irregularity: irregularity)
        }
        XCTAssertEqual(try mask(4, 0.22), try mask(4, 0.22))
        XCTAssertNotEqual(try mask(4, 0.22), try mask(5, 0.22))
        XCTAssertEqual(try mask(4, 0), try mask(5, 0))
        for seed in UInt32(1)...12 {
            let mask = try mask(seed, 0.4)
            var pixels = mask.pixels.map { $0 >= 128 }
            XCTAssertTrue(pixels[80 * mask.width + 150])
            XCTAssertFalse(pixels[0])
            var stack = [80 * mask.width + 150]
            pixels[stack[0]] = false
            while let i = stack.popLast() {
                for n in [i - 1, i + 1, i - mask.width, i + mask.width]
                where pixels.indices.contains(n) && pixels[n] {
                    pixels[n] = false
                    stack.append(n)
                }
            }
            XCTAssertLessThan(pixels.filter { $0 }.count, 20, "seed \(seed)")
        }
        let large = try WSSSlimePuddleOutline.mask(
            size: [4096, 2048], seed: 1, irregularity: 0.2)
        XCTAssertEqual(large.width, 1024)
        XCTAssertEqual(large.height, 512)
    }

    func testSurfaceDependsOnlyOnShapeSizeAndProfile() throws {
        var layer = puddle()
        let key = layer.surface
        layer.transform.center = [1, 2]
        layer.transform.rotation = 1
        layer.configuration.color = .init(red: 1, green: 0, blue: 0)
        layer.configuration.reflectionColor = .init(red: 0, green: 1, blue: 0)
        layer.configuration.opacity = 0.3
        layer.configuration.gloss = 2
        XCTAssertEqual(layer.surface, key)
        var sizes = layer
        sizes.transform.scale = [1.5, 1]
        XCTAssertTrue(sizes.surface.differsOnlyInSize(from: key))
        for value in [
            WSSSlimePuddleConfiguration.Value.irregularity, .doming, .rimWidth, .undulation,
        ] {
            var changed = layer
            changed.configuration[keyPath: value.keyPath] += 0.01
            XCTAssertNotEqual(changed.surface, key, value.rawValue)
            XCTAssertFalse(changed.surface.differsOnlyInSize(from: key), value.rawValue)
        }
    }

    func testPreparedSurfacesAreSharedAndNotRepeated() throws {
        let device = try WSSStaticTests().device()
        let assets = WSSStaticTests.Assets(values: [:])
        let layer = puddle(size: [211, 117])
        var twin = layer
        twin.transform.center = [40, 40]
        twin.configuration.color = .init(red: 1, green: 0, blue: 0)
        let start = WSSSlimePuddlePrepared.preparations
        let scene = WSSScene(
            width: 320, height: 180, layers: [.slimePuddle(layer), .slimePuddle(twin)])
        let resources = try WSSStaticResources(scene: scene, assets: assets, device: device)
        XCTAssertEqual(WSSSlimePuddlePrepared.preparations, start + 1)
        XCTAssertTrue(resources.slimePuddles[0] === resources.slimePuddles[1])
        XCTAssertEqual(resources.textureBytes, resources.slimePuddles[0]?.texture.allocatedSize)
        // Rendering and preparing the same surface again reuse it.
        _ = try WSSStaticTests().render(resources, width: 320, height: 180)
        _ = try WSSStaticTests().render(resources, width: 320, height: 180)
        let again = try WSSStaticResources(scene: scene, assets: assets, device: device)
        XCTAssertEqual(WSSSlimePuddlePrepared.preparations, start + 1)
        XCTAssertTrue(again.slimePuddles[0] === resources.slimePuddles[0])
    }

    func testTransformUpdatesKeepResizeAndRefuseSurfaces() throws {
        let device = try WSSStaticTests().device()
        func model(_ layer: Puddle) -> WSSSceneDocumentV1 {
            var result = try! fixture()
            result.layers = [.init(content: .slimePuddle(layer))]
            return result
        }
        let layer = puddle(size: [230, 130])
        let resources = try WSSStaticResources(
            scene: model(layer).scene(), assets: WSSStaticTests.Assets(values: [:]), device: device)
        let start = WSSSlimePuddlePrepared.preparations
        var moved = layer
        moved.transform.center = [50, 70]
        moved.transform.rotation = 0.5
        moved.configuration.color = .init(red: 0.9, green: 0.1, blue: 0.1)
        moved.configuration.opacity = 0.5
        for staticCanvas in [false, true] {
            let updated = try XCTUnwrap(
                resources.updatingTransforms(
                    from: model(layer), to: model(moved), staticCanvas: staticCanvas))
            XCTAssertTrue(updated.sharesPreparedResources(with: resources))
            XCTAssertTrue(updated.slimePuddles[0] === resources.slimePuddles[0])
            XCTAssertTrue(updated.puddlesAreExact)
        }
        var resized = layer
        resized.transform.scale = [1.2, 1]
        // The canvas stretches for the moment; playback waits for the exact surface.
        let stretched = try XCTUnwrap(
            resources.updatingTransforms(
                from: model(layer), to: model(resized), staticCanvas: true))
        XCTAssertFalse(stretched.puddlesAreExact)
        XCTAssertNil(try resources.updatingTransforms(from: model(layer), to: model(resized)))
        var reshaped = layer
        reshaped.configuration.seed = 9
        for staticCanvas in [false, true] {
            XCTAssertNil(
                try resources.updatingTransforms(
                    from: model(layer), to: model(reshaped), staticCanvas: staticCanvas))
        }
        XCTAssertEqual(WSSSlimePuddlePrepared.preparations, start)
    }

    // MARK: Metal

    private struct Image: Equatable {
        let bytes: Data
        let width: Int
        func pixel(_ x: Int, _ y: Int) -> SIMD3<Int> {
            let i = (y * width + x) * 4
            return SIMD3(Int(bytes[i + 2]), Int(bytes[i + 1]), Int(bytes[i]))
        }
    }

    private func render(
        _ layers: [WSSSceneLayer], background: SIMD3<Float> = SIMD3(0, 0, 1),
        assets: [WSSAssetID: WSSImageAsset] = [:]
    ) throws -> Image {
        let scene = WSSScene(width: 320, height: 180, background: background, layers: layers)
        let resources = try WSSStaticResources(
            scene: scene, assets: WSSStaticTests.Assets(values: assets),
            device: WSSStaticTests().device())
        return Image(
            bytes: try WSSStaticTests().render(resources, width: 320, height: 180), width: 320)
    }

    func testMetalMaterialTransparencyAndOrder() throws {
        let red = puddle {
            $0.color = .init(red: 1, green: 0, blue: 0)
            $0.gloss = 0
        }
        let full = try render([.slimePuddle(red)])
        // Outside the contour nothing is touched, including the rectangle's corners.
        XCTAssertEqual(full.pixel(62, 32), SIMD3(0, 0, 255))
        XCTAssertEqual(full.pixel(5, 5), SIMD3(0, 0, 255))
        let center = full.pixel(160, 90)
        XCTAssertGreaterThan(center.x, 150)
        XCTAssertLessThan(center.z, 45)
        var faint = red
        faint.configuration.opacity = 0.4
        let through = try render([.slimePuddle(faint)]).pixel(160, 90)
        XCTAssertEqual(Double(through.z), 255 * (1 - 0.4 * 0.87), accuracy: 8)
        XCTAssertGreaterThan(through.x, 50)
        faint.configuration.opacity = 0
        XCTAssertEqual(try render([.slimePuddle(faint)]).pixel(160, 90), SIMD3(0, 0, 255))
        var reflective = red
        reflective.configuration.gloss = 2
        reflective.configuration.reflectionColor = .init(red: 1, green: 1, blue: 1)
        XCTAssertNotEqual(try render([.slimePuddle(reflective)]), full)
        // A later layer lies above.
        let green = puddle {
            $0.color = .init(red: 0, green: 1, blue: 0)
            $0.gloss = 0
        }
        let upper = try render([.slimePuddle(red), .slimePuddle(green)]).pixel(160, 90)
        XCTAssertGreaterThan(upper.y, upper.x * 3)
        var hidden = green
        hidden.visible = false
        XCTAssertEqual(try render([.slimePuddle(red), .slimePuddle(hidden)]), full)
        // An image above covers the puddle.
        let image = WSSImageLayer(
            asset: .init(value: "white"),
            transform: .init(center: SIMD2(160, 90), size: SIMD2(40, 40)))
        let covered = try render(
            [.slimePuddle(red), .image(image)],
            assets: [
                .init(value: "white"): WSSImageAsset(
                    width: 1, height: 1, payload: .rgba8(Data([255, 255, 255, 255])))
            ])
        XCTAssertEqual(covered.pixel(160, 90), SIMD3(255, 255, 255))
    }

    /// Y up in the scene: the position, size and rotation agree with other layers,
    /// and the light stays fixed on screen however the puddle turns.
    func testMetalPlacementRotationAndFixedLight() throws {
        var layer = puddle(center: [80, 140], size: [120, 40]) {
            $0.irregularity = 0
            $0.color = .init(red: 1, green: 0, blue: 0)
        }
        func covered(_ image: Image, _ x: Int, _ y: Int) -> Bool { image.pixel(x, y).x > 60 }
        let low = try render([.slimePuddle(layer)])
        XCTAssertTrue(covered(low, 80, 40))
        XCTAssertFalse(covered(low, 80, 140))
        XCTAssertTrue(covered(low, 130, 40))
        layer.transform.rotation = .pi / 2
        let turned = try render([.slimePuddle(layer)])
        XCTAssertTrue(covered(turned, 80, 85))
        XCTAssertFalse(covered(turned, 130, 40))

        var round = puddle(center: [160, 90], size: [140, 140]) {
            $0.irregularity = 0
            $0.color = .init(red: 0.2, green: 0.2, blue: 0.2)
            $0.reflectionColor = .init(red: 1, green: 1, blue: 1)
            $0.gloss = 2
        }
        for rotation: Float in [0, 0.5 * .pi, .pi] {
            round.transform.rotation = rotation
            let image = try render([.slimePuddle(round)], background: .zero)
            func rim(_ dx: Int, _ dy: Int) -> Int {
                (50...63).map { image.pixel(160 + dx * $0 * 7 / 10, 90 + dy * $0 * 7 / 10).x }
                    .max()!
            }
            // Upper left is lit, lower right is not.
            XCTAssertGreaterThan(rim(-1, -1), rim(1, 1) + 25, "\(rotation)")
        }
    }

    func testRestingPuddlesNeedNoContinuousRendering() throws {
        let model = try fixture()
        let resources = try WSSStaticResources(
            scene: model.scene(), assets: model.assetSource(root: Self.fixtureRoot),
            device: WSSStaticTests().device())
        XCTAssertFalse(resources.isAnimated)
        let player = WSSStaticPlayer(
            resources: resources, size: CGSize(width: 160, height: 90), scale: 1,
            maxDimension: 160, fps: 30, resolution: .standard, offset: 0,
            onError: { XCTFail($0) })
        player.play()
        XCTAssertTrue(player.view.isPaused)
        player.stop()
        let render = WSSStormLightingRenderTests()
        let first = try render.render(resources, time: 0, width: 640, height: 360).0
        XCTAssertEqual(try render.render(resources, time: 41.7, width: 640, height: 360).0, first)
    }

    func testThumbnailCanvasAndNativePreparationShowThePuddles() async throws {
        let helper = WSSEditorLivePreviewTests()
        try await helper.setUp()
        let loaded = try await helper.project("WSS-Slime-Puddle-v1")
        let desktop = try await WSSStaticPreparation.shared.prepare(loaded.handle.wallpaper)
        let preview = try await WSSEditorPreviewPreparation().prepare(
            loaded.document, basis: loaded.diskBasis, handle: loaded.handle)
        let canvas = try await WSSStaticCanvasPreparation().prepare(
            WSSStaticComposition.model(loaded.document), handle: loaded.handle,
            catalog: loaded.diskBasis.assets)
        let render = WSSStormLightingRenderTests()
        let expected = try render.render(desktop, time: 0, width: 640, height: 360).0
        for resources in [preview, canvas] {
            XCTAssertEqual(resources.slimePuddles.count, 8)
            XCTAssertEqual(
                try render.render(resources, time: 0, width: 640, height: 360).0, expected)
        }
        let thumbnail = try XCTUnwrap(
            try WSSLibraryThumbnail.render(desktop, maxPixel: 320).tiffRepresentation)
        var bare = loaded.document
        bare.layers = Array(bare.layers.prefix(1))
        let without = try WSSStaticResources(
            scene: bare.scene(), assets: bare.assetSource(root: loaded.handle.root),
            device: desktop.device)
        XCTAssertNotEqual(
            try WSSLibraryThumbnail.render(without, maxPixel: 320).tiffRepresentation, thumbnail)
        try await helper.tearDown()
    }

    func testPuddlesPresentOnScreen() async throws {
        let strict = ProcessInfo.processInfo.environment["WUPSY_REQUIRE_METAL_PRESENTATION"] == "1"
        guard let screen = NSScreen.main else {
            if strict { return XCTFail("No physical screen available") }
            throw XCTSkip("No screen available")
        }
        let scene = WSSScene(width: 320, height: 180, layers: [.slimePuddle(puddle())])
        switch await MetalPresentationProbe.run(on: screen, scene: scene, sceneTime: 0) {
        case .confirmed: break
        case .failed(let reason): XCTFail(reason)
        case .notConfirmed:
            if strict { XCTFail("Puddle Metal presentation was not confirmed") }
        }
    }

    // MARK: Editor

    func testEditorWorkflow() async throws {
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
        let added = try XCTUnwrap(doc.slimePuddleLayer(first))
        XCTAssertEqual(doc.transformModeLayer, first)
        XCTAssertEqual(added.configuration.seed, 1)
        XCTAssertEqual(
            doc.layerDisplayName(at: doc.selectedLayer), WSSSlimePuddleText.text("title"))
        await doc.waitForPreview()
        XCTAssertTrue(doc.previewIsCurrent)
        let canvas = try XCTUnwrap(doc.canvasModel)
        XCTAssertTrue(canvas.layers.contains { $0.content == .slimePuddle(added) })
        let resources = doc.previewResources

        // Canvas gestures: move, rotate, resize one side.
        doc.undoManager.removeAllActions()
        var placement = added.transform
        XCTAssertTrue(doc.beginCanvasTransform(first, kind: .move))
        placement.center[0] += 18
        try doc.updateCanvasTransform(placement)
        doc.endCanvasTransform()
        XCTAssertTrue(doc.beginCanvasTransform(first, kind: .rotate))
        placement.rotation = 0.4
        try doc.updateCanvasTransform(placement)
        doc.endCanvasTransform()
        await doc.waitForPreview()
        XCTAssertTrue(doc.previewResources.sharesPreparedResources(with: resources))
        XCTAssertTrue(doc.beginCanvasTransform(first, kind: .scaleEdge(1)))
        var tiny = placement
        tiny.scale = [0.001, 1]
        XCTAssertThrowsError(try doc.updateCanvasTransform(tiny))
        placement.scale = [1.25, 1]
        try doc.updateCanvasTransform(placement)
        doc.endCanvasTransform()
        XCTAssertEqual(doc.slimePuddleLayer(first)?.size.x, added.size.x * 1.25)
        doc.undoManager.undo()
        XCTAssertEqual(doc.slimePuddleLayer(first)?.transform.scale, [1, 1])
        doc.undoManager.redo()
        XCTAssertEqual(doc.slimePuddleLayer(first)?.transform, placement)

        // Inspector fields, with an invalid entry that changes nothing.
        try await type("200", in: "width", of: first, document: doc, rejecting: "3")
        XCTAssertEqual(doc.slimePuddleLayer(first)?.size.x, 200)
        try await type("90", in: "rotation", of: first, document: doc, rejecting: "abc")
        XCTAssertEqual(
            doc.slimePuddleLayer(first)?.transform.rotation ?? 0, .pi / 2, accuracy: 1e-5)
        try await type("40", in: "irregularity", of: first, document: doc, rejecting: "41")
        XCTAssertEqual(doc.slimePuddleLayer(first)?.configuration.irregularity, 0.4)
        try await type("4294967295", in: "seed", of: first, document: doc, rejecting: "1.5")
        XCTAssertEqual(doc.slimePuddleLayer(first)?.configuration.seed, .max)
        try await type("30", in: "rimWidth", of: first, document: doc, rejecting: "81")
        XCTAssertEqual(doc.slimePuddleLayer(first)?.configuration.rimWidth, 30)
        await doc.waitForPreview()
        XCTAssertTrue(doc.previewIsCurrent)
        XCTAssertTrue(doc.previewResources.puddlesAreExact)
        let configured = try XCTUnwrap(doc.slimePuddleLayer(first))
        XCTAssertThrowsError(
            try doc.changeSlimePuddle(first, name: "Opacity") { $0.configuration.opacity = 2 })
        XCTAssertEqual(doc.slimePuddleLayer(first), configured)

        // Layer operations.
        try await doc.duplicateLayer(first)
        let copy = try XCTUnwrap(doc.selection?.layer)
        XCTAssertNotEqual(copy, first)
        XCTAssertEqual(doc.slimePuddleLayer(copy), configured)
        try doc.renameLayer(copy, to: "Hollow")
        try doc.setVisibility(false, layer: copy)
        XCTAssertEqual(doc.slimePuddleLayer(copy)?.visible, false)
        doc.undoManager.undo()
        XCTAssertEqual(doc.slimePuddleLayer(copy)?.visible, true)
        try doc.moveLayer(copy, to: 0)
        XCTAssertEqual(doc.identity.layers.first?.id, copy)
        doc.select(.layer(first))
        try doc.deleteLayer(first)
        XCTAssertNil(doc.slimePuddleLayer(first))
        doc.undoManager.undo()
        XCTAssertEqual(doc.slimePuddleLayer(first), configured)

        let snapshot = doc.state.workingModel
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, snapshot)
        // Back to the saved version.
        try doc.changeSlimePuddle(first, name: "Gloss") { $0.configuration.gloss = 0.1 }
        doc.revert()
        XCTAssertEqual(doc.state.workingModel, snapshot)

        // The ninth puddle is refused with an explanation.
        while puddles(doc.state.workingModel).count < Puddle.maximumLayers {
            try doc.addSlimePuddle()
        }
        XCTAssertEqual(
            Set(puddles(doc.state.workingModel).map(\.configuration.seed)).count > 5, true)
        XCTAssertThrowsError(try doc.addSlimePuddle()) {
            XCTAssertEqual(
                EditorErrorPresentation.message($0),
                WSSSlimePuddleError.sceneCapacity.localized())
        }
    }

    private func type(
        _ text: String, in key: String, of layer: WSSLayerID, document: WSSEditorDocument,
        rejecting invalid: String
    ) async throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 900),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(
            rootView: WSSSlimePuddleParameterControls(document: document, layer: layer))
        window.contentView = hosting
        window.orderFront(nil)
        defer { window.close() }
        func find(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField,
                field.accessibilityLabel() == WSSSlimePuddleText.text(key)
            {
                return field
            }
            return view.subviews.lazy.compactMap { find($0) }.first
        }
        hosting.layoutSubtreeIfNeeded()
        for _ in 0..<100 where find(hosting) == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        let field = try XCTUnwrap(find(hosting), key)
        let coordinator = try XCTUnwrap(field.delegate as? WSSParameterTextField.Coordinator)
        let before = document.state.workingModel
        field.stringValue = invalid
        XCTAssertFalse(coordinator.accept(field), "\(key) \(invalid)")
        XCTAssertEqual(document.state.workingModel, before)
        field.stringValue = text
        XCTAssertTrue(coordinator.accept(field), "\(key) \(text)")
    }

    func testImportAndPlaybackPreparation() async throws {
        let helper = ManagedLibraryTests()
        try helper.setUpWithError()
        defer { try? helper.tearDownWithError() }
        let source = helper.root.appendingPathComponent("Puddle")
        try FileManager.default.copyItem(at: Self.fixtureRoot, to: source)
        let storage = helper.root.appendingPathComponent("Imported/library.json")
        let suite = "SlimePuddleImport." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = Library(storage: storage, defaults: defaults, restoreOnLaunch: false)
        defer { library.stop() }
        library.importURLs([source]) { _ in }
        try await helper.wait(library)
        let item = try XCTUnwrap(library.items.first)
        let project = try await WSSEditorProjectLoader().load(item)
        XCTAssertEqual(project.document, try fixture())
        let prepared = try await ScenePlayback.prepare(for: item)
        XCTAssertEqual(prepared.resources.slimePuddles.count, 8)
        XCTAssertFalse(prepared.resources.isAnimated)
    }
}

extension WSSSlimePuddleConfiguration {
    /// The stored keys, for the strict validation test.
    fileprivate var keys: [String] {
        let data = try! JSONEncoder().encode(self)
        return (try! JSONSerialization.jsonObject(with: data) as! [String: Any]).keys.sorted()
    }
}
