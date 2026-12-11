import MetalKit
import XCTest

@testable import Wupsy

// K4: a wallpaper holds up to sixteen Music Notes layers. The note budget of all layers
// together and the limits of every other layer type stay as they were.
@MainActor final class WSSMusicNotesLayerLimitTests: XCTestCase {
    private static let target = UUID(uuidString: "6B340000-0000-4000-8000-000000000001")!

    /// Sixteen places on a 256 x 256 canvas, each with its own path, perspective and
    /// depth changes.
    private static func layer(_ index: Int) -> WSSMusicNotesLayer {
        var layer = WSSMusicNotesLayer(
            region: .init(
                x: Float(index % 4) * 64 + 2, y: Float(index / 4) * 64 + 2, width: 60,
                height: 60))
        layer.notes.count = 3
        layer.notes.size = 14
        layer.notes.seed = UInt32(index + 1)
        let bend = 0.1 + 0.05 * Double(index % 7)
        let closed = index % 4 == 3
        func anchor(_ p: SIMD2<Double>, _ i: SIMD2<Double>, _ o: SIMD2<Double>)
            -> WSSMusicNotesPath.Anchor
        { .init(position: p, incoming: i, outgoing: o) }
        let anchors =
            closed
            ? [
                anchor(.init(0.9, 0.5), .init(0.9, bend), .init(0.9, 1 - bend)),
                anchor(.init(0.1, 0.5), .init(0.1, 1 - bend), .init(0.1, bend)),
            ]
            : [
                anchor(.init(0.1, bend), .init(0.1, bend), .init(0.4, 0.9)),
                anchor(.init(0.9, 1 - bend), .init(0.6, 0.1), .init(0.9, 1 - bend)),
            ]
        layer.path = .init(enabled: true, closed: closed, direction: .forward, anchors: anchors)
        if !closed {
            var perspective = WSSMusicNotesPerspective()
            perspective.enabled = true
            perspective.start = Float(60 + index * 8)
            perspective.end = Float(170 - index * 8)
            layer.perspective = perspective
        }
        var depth = WSSMusicNotesDepth(target: target)
        depth.changes = [
            .init(
                position: Float(20 + index * 4),
                side: index % 2 == 0 ? .behind : .inFront)
        ]
        layer.depth = depth
        if index % 2 == 0 {
            var staff = WSSMusicNotesStaff()
            staff.enabled = true
            staff.spacing = 4
            staff.width = 1
            layer.staff = staff
        }
        return layer
    }

    private static func manifest(_ layers: [WSSMusicNotesLayer]) throws -> Data {
        let nodes = try layers.map {
            try JSONSerialization.jsonObject(
                with: JSONEncoder().encode(WSSSceneDocumentV1.Layer(content: .musicNotes($0))))
        }
        return try JSONSerialization.data(withJSONObject: [
            "format": "wss-scene", "version": 1, "title": "Sixteen note layers",
            "canvas": ["width": 256, "height": 256], "layers": nodes,
        ])
    }

    private static func layers(_ count: Int) -> [WSSMusicNotesLayer] {
        (0..<count).map { layer($0 % 16) }
    }

    func testOnlyTheLayerLimitOfMusicNotesChanged() {
        XCTAssertEqual(WSSMusicNotesLayer.maximumLayers, 16)
        XCTAssertEqual(WSSMusicNotesLayer.maximumPerScene, 512)
        XCTAssertEqual(WSSMusicNotesLayer.maximumCount, 128)
        XCTAssertEqual(WSSStarfieldPopulation.maximumLayers, 8)
        XCTAssertEqual(WSSStormGeometry.maximumLayers, 8)
        XCTAssertEqual(WSSBubblesLayer.maximumLayers, 8)
        XCTAssertEqual(WSSSlimePuddleLayer.maximumLayers, 8)
    }

    func testUpToSixteenLayersRoundTripAndASeventeenthIsRejected() throws {
        for count in [1, 8, 9, 10, 16] {
            let model = try WSSSceneDocumentV1.decode(data: Self.manifest(Self.layers(count)))
            XCTAssertEqual(model.layers.count, count)
            XCTAssertEqual(try WSSSceneDocumentV1.decode(data: model.encoded()), model)
            try model.scene().validate()
        }
        XCTAssertThrowsError(try WSSSceneDocumentV1.decode(data: Self.manifest(Self.layers(17))))
        // Hidden layers count.
        var hidden = Self.layers(17)
        hidden[16].visible = false
        XCTAssertThrowsError(try WSSSceneDocumentV1.decode(data: Self.manifest(hidden)))
    }

    func testTheNoteBudgetOfSixteenLayersStaysAt512() throws {
        var layers = Self.layers(16)
        for index in layers.indices { layers[index].notes.count = 32 }
        XCTAssertNoThrow(try WSSSceneDocumentV1.decode(data: Self.manifest(layers)))
        layers[15].notes.count = 33
        XCTAssertThrowsError(try WSSSceneDocumentV1.decode(data: Self.manifest(layers)))
    }

    func testGPUEveryLayerIsDrawnAndResourcesFollowTheUsedLayers() throws {
        let device = try WSSStaticTests().device()
        let asset = WSSAssetID(value: "foreground")
        // Half transparent, so notes behind it stay measurable.
        let pixels: [UInt8] = [80, 0, 0, 128, 0, 0, 0, 0]
        let assets = WSSStaticTests.Assets(values: [
            asset: WSSImageAsset(width: 2, height: 1, payload: .rgba8(Data(pixels)))
        ])
        func resources(_ layers: [WSSMusicNotesLayer]) throws -> WSSStaticResources {
            let image = WSSImageLayer(
                asset: asset, transform: .init(center: SIMD2(128, 128), size: SIMD2(256, 256)),
                depthID: Self.target)
            return try WSSStaticResources(
                scene: WSSScene(
                    width: 256, height: 256,
                    layers: layers.map { .musicNotes($0) } + [.image(image)]),
                assets: assets, device: device)
        }
        func frame(_ resources: WSSStaticResources) throws -> Data {
            try WSSStormLightingRenderTests().render(
                resources, time: 0.7, width: 256, height: 256
            ).0
        }
        var buffers: [Int: Int] = [:]
        for count in [1, 8, 9, 10, 16] {
            let prepared = try resources(Self.layers(count))
            XCTAssertEqual(prepared.musicNotesPaths.count, count)
            XCTAssertEqual(prepared.musicNotesStaffs.count, (count + 1) / 2)
            // One shared atlas, whatever the number of layers.
            XCTAssertEqual(
                prepared.musicNotes?.textureBytes,
                try resources(Self.layers(1))
                    .musicNotes?.textureBytes)
            XCTAssertEqual(prepared.musicNotes?.bufferBytes, count * 2048)
            buffers[count] = prepared.bufferBytes
        }
        XCTAssertLessThan(try XCTUnwrap(buffers[8]), try XCTUnwrap(buffers[9]))
        XCTAssertLessThan(try XCTUnwrap(buffers[10]), try XCTUnwrap(buffers[16]))

        let all = Self.layers(16)
        let complete = try frame(resources(all))
        for index in all.indices {
            var without = all
            without[index].visible = false
            XCTAssertNotEqual(try frame(resources(without)), complete, "layer \(index + 1)")
        }
    }

    func testEditorAddsDuplicatesDeletesUndoesSavesAndReopensSixteenLayers() async throws {
        let fixtures = WSSMaskEditingTests()
        try await fixtures.setUp()
        let doc = try XCTUnwrap(fixtures.doc)
        var model = doc.state.workingModel
        guard case .image(var image) = model.layers[0].content else {
            return XCTFail("Missing image layer")
        }
        image.composition = "sourceOver"
        model.layers[0].content = .image(image)
        try doc.mutate(model, name: "Depth target composition")
        let target = doc.identity.layers[0].id

        func noteLayers() -> Int {
            doc.state.workingModel.layers.filter {
                if case .musicNotes = $0.content { return true }
                return false
            }.count
        }
        func assertFull(_ action: () async throws -> Void) async {
            let before = doc.state.workingModel
            do {
                try await action()
                XCTFail("Accepted a seventeenth layer")
            } catch {
                XCTAssertEqual(error as? WSSEditorLimitError, .init(limit: .musicNotesLayers))
            }
            XCTAssertEqual(doc.state.workingModel, before)
        }

        var added: [WSSLayerID] = []
        for index in 0..<15 {
            try doc.addMusicNotes(seed: UInt32(index + 1))
            let id = try XCTUnwrap(doc.selection?.layer)
            try doc.setMusicNotesPathEnabled(true, layer: id)
            try doc.setDepthTarget(target, for: id)
            added.append(id)
            XCTAssertEqual(noteLayers(), index + 1)
        }
        // Each layer gets its own path and perspective.
        var distinct = doc.state.workingModel
        var next = 0
        for index in distinct.layers.indices {
            guard case .musicNotes(var layer) = distinct.layers[index].content else { continue }
            let template = Self.layer(next)
            layer.path = template.path
            layer.perspective = template.perspective
            layer.depth?.changes = template.depth?.changes ?? []
            distinct.layers[index].content = .musicNotes(layer)
            next += 1
        }
        try doc.mutate(distinct, name: "Distinct paths")

        // Duplicating makes the sixteenth.
        let fifteen = doc.state.workingModel
        try await doc.duplicateLayer(added[14])
        let copy = try XCTUnwrap(doc.selection?.layer)
        XCTAssertEqual(noteLayers(), 16)
        let sixteen = doc.state.workingModel
        await assertFull { try doc.addMusicNotes() }
        await assertFull { try await doc.duplicateLayer(copy) }

        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, fifteen)
        doc.undoManager.redo()
        XCTAssertEqual(doc.state.workingModel, sixteen)

        doc.select(.layer(added[3]))
        try doc.deleteSelection()
        XCTAssertEqual(noteLayers(), 15)
        let deleted = doc.state.workingModel
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, sixteen)
        doc.undoManager.redo()
        XCTAssertEqual(doc.state.workingModel, deleted)
        try doc.addMusicNotes(seed: 99)
        XCTAssertEqual(noteLayers(), 16)
        let final = doc.state.workingModel
        await assertFull { try doc.addMusicNotes() }

        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, final)
        // The desktop and the editor preview prepare the same sixteen layers.
        let desktop = try await WSSStaticPreparation.shared.prepare(reopened.handle.wallpaper)
        let preview = try await WSSEditorPreviewPreparation().prepare(
            reopened.document, basis: reopened.diskBasis, handle: reopened.handle)
        XCTAssertEqual(desktop.musicNotesPaths.count, preview.musicNotesPaths.count)
        XCTAssertEqual(desktop.bufferBytes, preview.bufferBytes)
        let render = WSSStormLightingRenderTests()
        XCTAssertEqual(
            try render.render(desktop, time: 1.3, width: 480, height: 270).0,
            try render.render(preview, time: 1.3, width: 480, height: 270).0)
        try await fixtures.tearDown()
    }

    func testSixteenLayersSurviveBackupAndRestoreByteForByte() async throws {
        let restore = LibraryRestoreTests()
        try restore.setUpWithError()
        defer { try? restore.tearDownWithError() }
        let item = try restore.fixture.native("Wallpapers/WSS/SixteenNotes")
        let directory = URL(fileURLWithPath: item.root)
        for name in ["base.png", "mask.png"] {
            try FileManager.default.removeItem(
                at: directory.appendingPathComponent("assets/" + name))
        }
        var layers = Self.layers(16)
        // Without a foreground image the stored depth settings stay inactive but kept.
        layers[15].visible = false
        let bytes = try Self.manifest(layers)
        try bytes.write(to: directory.appendingPathComponent("scene.wss.json"))
        try restore.fixture.save([item])
        let prepared = try await restore.prepare(restore.backup())
        defer { try? prepared.discard() }
        try prepared.validate()
        let restored = try ManagedWallpaperStore(
            storage: prepared.newRoot.appendingPathComponent("library.json")
        ).load()
        let wallpaper = try XCTUnwrap(restored.first)
        XCTAssertEqual(
            try Data(
                contentsOf: URL(fileURLWithPath: wallpaper.root).appendingPathComponent(
                    "scene.wss.json")), bytes)
        let project = try await WSSEditorProjectLoader().load(wallpaper)
        XCTAssertEqual(project.document.layers.count, 16)
        XCTAssertEqual(prepared.plan.manifest.backupFormatVersion, 1)
        XCTAssertEqual(prepared.plan.manifest.wssSceneSchemaVersion, 1)
    }

    /// The wallpapers of the manual check, written by
    /// `scripts/make-music-notes-layer-wallpapers.py`. Runs only when their folder is named.
    func testGeneratedWallpapersLoadAndTheOneWithSeventeenLayersDoesNot() async throws {
        guard let path = ProcessInfo.processInfo.environment["WUPSY_K4_SCENES"] else {
            throw XCTSkip("WUPSY_K4_SCENES is not set")
        }
        let root = URL(fileURLWithPath: path)
        for name in ["notes-01", "notes-08", "notes-09", "notes-10", "notes-16"] {
            let data = try Data(
                contentsOf: root.appendingPathComponent(name + "/scene.wss.json"))
            XCTAssertNoThrow(try WSSSceneDocumentV1.decode(data: data).scene().validate(), name)
        }
        let invalid = try Data(
            contentsOf: root.appendingPathComponent("notes-17-invalid/scene.wss.json"))
        XCTAssertThrowsError(try WSSSceneDocumentV1.decode(data: invalid))
        // The test library next to the scenes, opened the way the app opens it.
        let storage = root.deletingLastPathComponent().appendingPathComponent(
            "Test-Mediathek/Library/Application Support/Wupsy/library.json")
        let wallpapers = try ManagedWallpaperStore(storage: storage).load()
        XCTAssertEqual(wallpapers.count, 5)
        for wallpaper in wallpapers {
            let project = try await WSSEditorProjectLoader().load(wallpaper)
            _ = try await WSSStaticPreparation.shared.prepare(project.handle.wallpaper)
        }
    }
}
