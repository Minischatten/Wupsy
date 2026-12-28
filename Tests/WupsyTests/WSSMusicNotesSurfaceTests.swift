import AppKit
import XCTest

@testable import Wupsy

private typealias Surface = WSSMusicNotesSurface

private func surfaceImage(_ path: String = "assets/a.png", width: Int = 12, height: Int = 8)
    -> WSSNativeImageDefinition
{
    .init(
        asset: path, encoding: "image", width: width, height: height, uvScale: [1, 1],
        filter: "linear", edge: "clamp", mipmapped: true)
}

// Freeze the previous reader's allowlist independently of the current layer keys.
private struct PreviousNotesKeys: Decodable {
    init(from decoder: Decoder) throws {
        try decoder.fields([
            "type", "name", "visible", "region", "musicNotes", "path", "staff", "placement",
            "freeSymbol", "anchoredSymbol", "freePosition", "anchorPosition", "alignToPath",
            "depth", "perspective", "pathLink",
        ])
    }
}

final class WSSMusicNotesSurfaceTests: XCTestCase {
    private let original = Data(
        #"{"background":[0,0,0],"canvas":{"height":64,"width":64},"format":"wss-scene","layers":[{"musicNotes":{"color":{"blue":1,"green":1,"red":1},"count":1,"direction":0,"hover":false,"opacity":1,"rotation":false,"seed":1,"size":32,"speed":0,"symbols":["quarter"]},"region":{"height":64,"width":64,"x":0,"y":0},"type":"musicNotes"}],"title":"Notes","version":1}"#
            .utf8)

    func testCanonicalLegacyBytesAndPreviousReader() throws {
        var model = try WSSSceneDocumentV1.decode(data: original)
        XCTAssertEqual(try model.encoded(), original)
        XCTAssertTrue(model.referencedPaths.isEmpty)
        guard case .musicNotes(var layer) = model.layers[0].content else { return XCTFail() }
        func previous() throws {
            let bytes = try JSONEncoder().encode(model.layers[0])
            _ = try JSONDecoder().decode(PreviousNotesKeys.self, from: bytes)
        }
        try previous()
        layer.surface = Surface(image: surfaceImage(), enabled: false, intensity: 0)
        model.layers[0].content = .musicNotes(layer)
        XCTAssertThrowsError(try previous()) { error in
            guard case WSSDocumentError.unknownFields(["surface"], _) = error else {
                return XCTFail("\(error)")
            }
        }
        XCTAssertEqual(model.referencedPaths, ["assets/a.png"])
        layer.surface = nil
        model.layers[0].content = .musicNotes(layer)
        XCTAssertEqual(try model.encoded(), original)
    }

    func testRoundTripsAllModesMappingsAndPlacements() throws {
        var model = try WSSSceneDocumentV1.decode(data: original)
        guard case .musicNotes(var layer) = model.layers[0].content else { return XCTFail() }
        layer.visible = false
        XCTAssertEqual(Surface.Mode.allCases.count, 6)
        XCTAssertEqual(Surface.Mapping.allCases.count, 2)
        for placement in WSSMusicNotesLayer.Placement.allCases {
            layer.placement = placement
            for mode in Surface.Mode.allCases {
                for mapping in Surface.Mapping.allCases {
                    for value in [0.0, 0.42, 1.0] {
                        layer.surface = Surface(
                            image: surfaceImage(), enabled: value != 0.42, mode: mode,
                            intensity: value, mapping: mapping)
                        model.layers[0].content = .musicNotes(layer)
                        let read = try WSSSceneDocumentV1.decode(data: model.encoded())
                        XCTAssertEqual(read, model)
                        XCTAssertEqual(read.referencedPaths, ["assets/a.png"])
                    }
                }
            }
        }
    }

    func testStrictSurfaceAndImageFields() throws {
        let surface = Surface(image: surfaceImage())
        let raw = try JSONEncoder().encode(surface)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [String: Any])
        func rejected(_ value: [String: Any], line: UInt = #line) throws {
            let data = try JSONSerialization.data(withJSONObject: value)
            XCTAssertThrowsError(try JSONDecoder().decode(Surface.self, from: data), line: line)
        }
        for key in object.keys {
            var value = object
            value[key] = nil
            try rejected(value)
            value[key] = NSNull()
            try rejected(value)
        }
        for (key, bad) in [
            ("mode", "other" as Any), ("mapping", "repeat"), ("intensity", -0.1),
            ("intensity", 1.01), ("enabled", 1), ("unknown", 0),
        ] {
            var value = object
            value[key] = bad
            try rejected(value)
        }
        for (key, bad) in [
            ("asset", "../a.png" as Any), ("asset", "/tmp/a.png"), ("asset", "a.tiff"),
            ("encoding", "rgba8"), ("filter", "nearest"), ("uvScale", [1, 0.5]), ("edge", "repeat"),
            ("mipmapped", false), ("width", 8193), ("unknown", 1),
        ] {
            var image = try XCTUnwrap(object["image"] as? [String: Any])
            image[key] = bad
            var value = object
            value["image"] = image
            try rejected(value)
        }
        for invalid in [Double.nan, .infinity, -.infinity] {
            var value = surface
            value.intensity = invalid
            XCTAssertThrowsError(try value.validate())
        }
        let null = String(decoding: original, as: UTF8.self).replacingOccurrences(
            of: "\"region\":", with: "\"surface\":null,\"region\":")
        XCTAssertThrowsError(try WSSSceneDocumentV1.decode(data: Data(null.utf8)))
    }

    func testSharedImageAndIncompatibleImageOrMaskContracts() throws {
        var model = try WSSSceneDocumentV1.decode(data: original)
        guard case .musicNotes(var layer) = model.layers[0].content else { return XCTFail() }
        let definition = surfaceImage("assets/base.png", width: 2, height: 1)
        layer.surface = Surface(image: definition)
        model.layers[0].content = .musicNotes(layer)
        let json = WSSNativeSceneTests().document(clouds: true, mask: true)
        let base = try WSSSceneDocumentV1.decode(data: JSONSerialization.data(withJSONObject: json))
        model.layers.append(base.layers[0])
        XCTAssertThrowsError(try model.encoded())
        guard case .image(var image) = base.layers[0].content else { return XCTFail() }
        image.definition = definition
        model.layers[1].content = .image(image)
        var assets = try model.assetSource(root: FileManager.default.temporaryDirectory)
        assets.fileBytes = [definition.asset: try WSSNativeSceneTests().png()]
        var budget = 8
        try WSSNoteImage.validateAssets(in: model.scene(), assets: assets, budget: &budget)
        XCTAssertEqual(budget, 12)
        guard case .image(var masked) = base.layers[0].content else { return XCTFail() }
        layer.surface = Surface(image: surfaceImage("assets/mask.png", width: 2, height: 1))
        model.layers[0].content = .musicNotes(layer)
        let conflict = WSSNativeImageDefinition(
            asset: "assets/mask.png", encoding: "image", width: 2, height: 1, uvScale: [1, 1],
            filter: "linear", edge: "clamp", mipmapped: false)
        masked.effects[0] = try masked.effects[0].settingMask(slot: .clouds, definition: conflict)
        model.layers[1].content = .image(masked)
        XCTAssertThrowsError(try model.encoded())
    }

    func testDistinctImageBudgetAndInvalidPayloads() throws {
        var model = try WSSSceneDocumentV1.decode(data: original)
        let surface = Surface(image: surfaceImage(width: 2, height: 1), enabled: false)
        let notes = WSSMusicNotesLayer(
            visible: false, region: .init(x: 0, y: 0, width: 64, height: 64), surface: surface)
        model.layers = Array(repeating: .init(content: .musicNotes(notes)), count: 2)
        let scene = try model.scene()
        var assets = try model.assetSource(root: FileManager.default.temporaryDirectory)
        let bytes = try WSSNativeSceneTests().png()
        var reads = 0
        assets.didRead = { _, _ in reads += 1 }
        func validate(_ initial: Int = 0) throws -> Int {
            var total = initial
            try WSSNoteImage.validateAssets(in: scene, assets: assets, budget: &total)
            return total
        }
        assets.fileBytes = [surface.image.asset: bytes]
        XCTAssertEqual(try validate(), 12)
        XCTAssertEqual(reads, 1)
        XCTAssertThrowsError(try validate(128 * 1024 * 1024 - 11))
        for bad in [Data(), Data(bytes.prefix(bytes.count / 2)), Data("broken".utf8)] {
            assets.fileBytes = [surface.image.asset: bad]
            XCTAssertThrowsError(try validate())
        }
        assets.fileBytes = [:]
        XCTAssertThrowsError(try validate())
        var conflicting = notes
        conflicting.surface?.image = surfaceImage()
        model.layers.append(.init(content: .musicNotes(conflicting)))
        XCTAssertThrowsError(try model.encoded())
    }
}

@MainActor final class WSSMusicNotesSurfaceDocumentTests: XCTestCase {
    let restore = LibraryRestoreTests()
    private var fixture: LibraryBackupTests { restore.fixture }
    private var doc: WSSEditorDocument!
    private var store: ManagedWallpaperStore!
    private var id: WSSLayerID!
    private var png: URL!
    private var jpeg: URL!
    override func setUp() async throws {
        try restore.setUpWithError()
        let item = try fixture.native("Wallpapers/WSS/Notes")
        try fixture.save([item])
        let project = try await WSSEditorProjectLoader().load(item)
        let manager = ManagedWallpaperStore(storage: fixture.storage)
        store = manager
        doc = WSSEditorDocument(
            project: project,
            save: { snapshot in
                let candidate = try await WSSManifestSaveValidator().prepare(
                    snapshot, handle: project.handle)
                return try await manager.commitWSSManifest(candidate)
            })
        try doc.addMusicNotes()
        id = try XCTUnwrap(doc.selection?.layer)
        png = fixture.root.appendingPathComponent("source.png")
        jpeg = fixture.root.appendingPathComponent("source.jpg")
        try WSSImageImportTests().image(alpha: 0.4).write(to: png)
        try WSSImageImportTests().image(.jpeg, width: 7, height: 5).write(to: jpeg)
    }
    override func tearDown() async throws {
        doc?.close()
        doc = nil
        store = nil
        try restore.tearDownWithError()
    }
    private func surface(_ layer: WSSLayerID) throws -> Surface {
        try XCTUnwrap(doc.musicNotesLayer(layer)?.surface)
    }

    func testTextureCatalogAndLocalizedOrder() throws {
        let catalog = WSSNoteTexture.allCases
        XCTAssertEqual(Set(catalog.map(\.rawValue)).count, 6)
        for texture in catalog {
            let url = try texture.url()
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            let image = try XCTUnwrap(
                CGImageSourceCreateImageAtIndex(
                    source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary))
            XCTAssertEqual(image.width, 1024)
            XCTAssertEqual(image.height, 1024)
            let preview = try XCTUnwrap(texture.preview)
            XCTAssertEqual(preview.width, 96)
            XCTAssertTrue(texture.preview === preview)
        }
        for language in ["de", "en"] {
            let choices = WSSNoteTexture.choices(language: language)
            XCTAssertNil(choices[0])
            XCTAssertEqual(choices.count, 7)
            let names = choices.compactMap { $0?.title(language: language) }
            XCTAssertEqual(
                names,
                language == "de"
                    ? [
                        "Farbwellen", "Gebürstetes Metall", "Gewebe", "Gitter", "Marmor",
                        "Transparenzverlauf",
                    ]
                    : [
                        "Brushed Metal", "Color Waves", "Grid", "Marble", "Transparency Gradient",
                        "Woven Fabric",
                    ])
            XCTAssertEqual(
                Localization.string(key: "editor.musicNotes.texture.custom", language: language),
                language == "de"
                    ? "Eigenes Bild / eigene Textur …" : "Choose Custom Image / Texture …")
        }
    }

    func testOptionalTextureMetadataAndUnknownIDs() throws {
        let legacy = Surface(image: surfaceImage())
        func roundTrip(_ surface: Surface) throws -> Surface {
            try JSONDecoder().decode(Surface.self, from: JSONEncoder().encode(surface))
        }
        XCTAssertEqual(try roundTrip(legacy), legacy)
        XCTAssertNil(try roundTrip(legacy).displayName)
        var s = legacy
        s.textureID = "marble"
        XCTAssertThrowsError(try roundTrip(s))
        s.displayName = "Marmor"
        XCTAssertEqual(try roundTrip(s).textureTitle(language: "en"), "Marble")
        XCTAssertEqual(s.textureTitle(language: "de"), "Marmor")
        s.textureID = "retired-42"
        XCTAssertEqual(try roundTrip(s).textureTitle(language: "en"), "Marmor")
        for bad in [
            "", "../bad", "/Users/path.png", "a\\b", "\n", String(repeating: "x", count: 1025),
        ] {
            s.displayName = bad
            XCTAssertThrowsError(try roundTrip(s))
        }
        s.displayName = "Name"
        for bad in ["", "a/b", "a.b", "🚫", String(repeating: "x", count: 65)] {
            s.textureID = bad
            XCTAssertThrowsError(try roundTrip(s))
        }
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as? [String: Any])
        for key in ["displayName", "textureID"] {
            object[key] = NSNull()
            XCTAssertThrowsError(
                try JSONDecoder().decode(
                    Surface.self, from: JSONSerialization.data(withJSONObject: object)))
            object[key] = nil
        }
    }

    func testBundledSelectionAndMissingResource() async throws {
        doc.chooseImageFile = {
            XCTFail("Unexpected file panel")
            return nil
        }
        var errors = 0
        doc.presentMessage = { _, _ in errors += 1 }
        await doc.chooseMusicNotesImage(.surface, id, texture: .marble)
        let first = try surface(id)
        XCTAssertEqual(first.textureID, "marble")
        XCTAssertEqual(first.displayName, WSSNoteTexture.marble.title())
        XCTAssertTrue(first.image.asset.hasPrefix("assets/editor-"))
        XCTAssertEqual(
            first, Surface(image: first.image, displayName: first.displayName, textureID: "marble"))
        doc.undoManager.undo()
        XCTAssertNil(doc.musicNotesLayer(id)?.surface)
        doc.undoManager.redo()
        try doc.changeMusicNotesSurface(id, name: "Edit") {
            $0.enabled = false
            $0.mapping = .stretch
            $0.intensity = 0.3
            $0.mode = .imageColor
        }
        let disabled = try surface(id)
        await doc.chooseMusicNotesImage(.surface, id, texture: .waves)
        let second = try surface(id)
        XCTAssertEqual(second.textureID, "waves")
        XCTAssertFalse(second.enabled)
        XCTAssertEqual(second.mapping, .stretch)
        XCTAssertEqual(second.intensity, 0.3)
        XCTAssertEqual(second.mode, .imageColor)
        doc.undoManager.undo()
        XCTAssertEqual(try surface(id), disabled)
        doc.undoManager.redo()
        XCTAssertEqual(try surface(id), second)
        let revision = doc.state.workingRevision
        let folder = fixture.root.appendingPathComponent("Empty.bundle")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let empty = try XCTUnwrap(Bundle(url: folder))
        await doc.chooseMusicNotesImage(.surface, id, texture: .grid, bundle: empty)
        XCTAssertEqual(errors, 1)
        XCTAssertEqual(doc.state.workingRevision, revision)
        XCTAssertEqual(try surface(id), second)
        let corrupt = fixture.root.appendingPathComponent("Corrupt.bundle")
        try FileManager.default.createDirectory(at: corrupt, withIntermediateDirectories: true)
        try Data("broken".utf8).write(to: corrupt.appendingPathComponent("NoteTexture-grid.png"))
        let invalid = try XCTUnwrap(Bundle(url: corrupt))
        XCTAssertNoThrow(try WSSNoteTexture.grid.url(in: invalid))
        await doc.chooseMusicNotesImage(.surface, id, texture: .grid, bundle: invalid)
        XCTAssertEqual(errors, 2)
        XCTAssertEqual(doc.state.workingRevision, revision)
        XCTAssertEqual(try surface(id), second)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, doc.state.workingModel)
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: reopened.handle.root.appendingPathComponent(second.image.asset).path))
        doc.chooseImageFile = { [png] in png }
        await doc.chooseMusicNotesImage(.surface, id)
        XCTAssertNil(try surface(id).textureID)
        XCTAssertEqual(try surface(id).displayName, "source.png")
    }

    func testRetiredTextureReopensWithCopiedImageAndFallback() async throws {
        await doc.chooseMusicNotesImage(.surface, id, texture: .metal)
        let stored = try surface(id)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let item = doc.project.handle.wallpaper
        let json = try String(contentsOf: item.url, encoding: .utf8)
        let retired = json.replacingOccurrences(of: "\"metal\"", with: "\"retired-metal\"")
        try Data(retired.utf8).write(to: item.url, options: .atomic)
        let reopened = try await WSSEditorProjectLoader().load(item)
        guard case .musicNotes(let notes) = reopened.document.layers.last?.content else {
            return XCTFail()
        }
        let restored = try XCTUnwrap(notes.surface)
        XCTAssertEqual(restored.textureID, "retired-metal")
        XCTAssertEqual(restored.textureTitle(), stored.displayName)
        XCTAssertEqual(restored.image, stored.image)
        XCTAssertNotNil(reopened.resources.images[.init(value: stored.image.asset)])
    }

    func testSameUnicodeNameNormalizedAndSavedIndependently() async throws {
        let name = "März 音 🎵.tiff"
        var values = [Surface]()
        for width in [15, 23] {
            let dir = fixture.root.appendingPathComponent("private-\(width)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent(name)
            try WSSImageImportTests().image(.tiff, width: width).write(to: url)
            try await doc.importMusicNotesImage(url, as: .surface, layer: id)
            let s = try surface(id)
            XCTAssertEqual(s.textureTitle(), name)
            XCTAssertNil(s.textureID)
            XCTAssertTrue(s.image.asset.hasSuffix(".png"))
            XCTAssertEqual(s.image.width, width)
            XCTAssertFalse(
                String(decoding: try doc.state.workingModel.encoded(), as: UTF8.self).contains(
                    "private-"))
            values.append(s)
            if width == 15 { try await doc.duplicateLayer(id) }
        }
        XCTAssertNotEqual(values[0].image.asset, values[1].image.asset)
        doc.undoManager.undo()
        XCTAssertEqual(try surface(id), values[0])
        doc.undoManager.redo()
        XCTAssertEqual(try surface(id), values[1])
        let snapshot = try WSSSaveAsSnapshot(
            document: doc.state.workingModel, state: doc.state, source: doc.project.handle,
            name: "Unicode")
        let copy = try await store.saveWSSAs(snapshot)
        XCTAssertEqual(copy.project.document, snapshot.model)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, doc.state.workingModel)
    }

    func testSurfaceFilePanelAndSelection() async throws {
        var messages = [String]()
        doc.presentMessage = { title, detail in
            XCTAssertEqual(title, EditorText.imageImportError.text)
            messages.append(detail)
        }
        let source = try XCTUnwrap(png)
        doc.chooseImageFile = { source }
        await doc.chooseMusicNotesImage(.surface, id)
        let added = try surface(id)
        XCTAssertEqual(added, Surface(image: added.image, displayName: "source.png"))
        XCTAssertEqual(doc.undoManager.undoActionName, Surface.text("add"))
        try doc.changeMusicNotesSurface(id, name: Surface.text("toggle")) { $0.enabled = false }
        let disabled = try surface(id)
        let revision = doc.state.workingRevision
        doc.chooseImageFile = { nil }
        await doc.chooseMusicNotesImage(.surface, id)
        XCTAssertTrue(messages.isEmpty)
        try Data("broken".utf8).write(to: source)
        doc.chooseImageFile = { source }
        await doc.chooseMusicNotesImage(.surface, id)
        XCTAssertEqual(messages.count, 1)
        XCTAssertFalse(messages.first?.isEmpty ?? true)
        XCTAssertEqual(doc.state.workingRevision, revision)
        XCTAssertEqual(try surface(id), disabled)
        XCTAssertFalse(doc.importingImage)
        let replacement = try XCTUnwrap(jpeg)
        doc.chooseImageFile = { replacement }
        await doc.chooseMusicNotesImage(.surface, id)
        let replaced = try surface(id)
        XCTAssertFalse(replaced.enabled)
        XCTAssertNotEqual(replaced.image, added.image)
        XCTAssertEqual(doc.undoManager.undoActionName, Surface.text("replace"))
        try await doc.duplicateLayer(id)
        let other = try XCTUnwrap(doc.selection?.layer)
        var opened = false
        doc.chooseImageFile = {
            opened = true
            return replacement
        }
        await doc.chooseMusicNotesImage(.surface, id)
        XCTAssertFalse(opened)
        await doc.chooseMusicNotesImage(.surface, other)
        XCTAssertTrue(opened)
        XCTAssertNotEqual(try surface(other).image, replaced.image)
        XCTAssertEqual(try surface(id), replaced)
        try doc.removeMusicNotesSurface(other, name: Surface.text("remove"))
        XCTAssertNil(doc.musicNotesLayer(other)?.surface)
        doc.undoManager.undo()
        XCTAssertFalse(try surface(other).enabled)
    }

    func testIntensityDragAndInputLock() async throws {
        try await doc.importMusicNotesImage(png, as: .surface, layer: id)
        let revision = doc.state.workingRevision
        try doc.setMusicNotesIntensity(id, percent: 100)
        XCTAssertThrowsError(try doc.setMusicNotesIntensity(id, percent: 101))
        XCTAssertThrowsError(try doc.setMusicNotesIntensity(id, percent: .nan))
        XCTAssertEqual(doc.state.workingRevision, revision)
        XCTAssertTrue(doc.beginMusicNotesIntensity(id))
        for value in [90.0, 66.25, 0, 37.125] {
            try doc.setMusicNotesIntensity(id, percent: value)
            XCTAssertEqual(try surface(id).intensity, value / 100)
            XCTAssertTrue(try surface(id).enabled)
        }
        doc.endMusicNotesIntensity()
        XCTAssertEqual(doc.undoManager.undoActionName, Surface.text("changeIntensity"))
        doc.undoManager.undo()
        XCTAssertEqual(try surface(id).intensity, 1)
        doc.undoManager.redo()
        XCTAssertEqual(try surface(id).intensity, 0.37125)
        XCTAssertTrue(doc.beginMusicNotesIntensity(id))
        try doc.setMusicNotesIntensity(id, percent: 20)
        doc.undoManager.undo()
        XCTAssertNil(doc.musicNotesIntensityDrag)
        XCTAssertEqual(try surface(id).intensity, 0.37125)
        doc.acceptInput = { false }
        doc.hasRejectedDraft = { true }
        XCTAssertFalse(doc.beginMusicNotesIntensity(id))
        try doc.setMusicNotesIntensity(id, percent: 0)
        try doc.removeMusicNotesSurface(id, name: Surface.text("remove"))
        XCTAssertEqual(try surface(id).intensity, 0.37125)
        doc.chooseImageFile = {
            XCTFail("Panel opened for rejected input")
            return nil
        }
        await doc.chooseMusicNotesImage(.surface, id)
        doc.acceptInput = nil
        doc.hasRejectedDraft = nil
    }

    func testImageScaleAndRotation() async throws {
        try await doc.importMusicNotesImage(png, as: .surface, layer: id)
        let original = try surface(id)
        XCTAssertNil(original.scale)
        XCTAssertNil(original.rotation)
        for (parameter, values, bad) in [
            (Surface.Parameter.scale, [25.0, 33.3, 400], [24.9, 400.1, .nan]),
            (.rotation, [-180, 12.5, 180], [-180.1, 180.1, .infinity]),
        ] {
            for value in bad {
                XCTAssertThrowsError(
                    try doc.setMusicNotesSurface(parameter, value: value, layer: id))
            }
            XCTAssertEqual(try surface(id), original)
            XCTAssertTrue(doc.beginMusicNotesSurface(parameter, layer: id))
            for value in values {
                try doc.setMusicNotesSurface(parameter, value: value, layer: id)
                XCTAssertEqual(parameter.value(in: try surface(id)), value)
            }
            doc.endMusicNotesSurface()
            XCTAssertEqual(doc.undoManager.undoActionName, Surface.text(parameter.rawValue))
            doc.undoManager.undo()
            XCTAssertEqual(try surface(id), original)
            doc.undoManager.redo()
            XCTAssertEqual(parameter.value(in: try surface(id)), values.last)
            // The default is not stored, so the scene is as before.
            try doc.setMusicNotesSurface(parameter, value: parameter.standard, layer: id)
            XCTAssertEqual(try surface(id), original)
        }
        XCTAssertTrue(doc.beginMusicNotesSurface(.scale, layer: id))
        try doc.setMusicNotesSurface(.scale, value: 50, layer: id)
        doc.undoManager.undo()
        XCTAssertNil(doc.musicNotesSurfaceDrag)
        XCTAssertEqual(try surface(id), original)
        try doc.setMusicNotesSurface(.scale, value: 50, layer: id)
        try doc.setMusicNotesSurface(.rotation, value: -30, layer: id)
        // Another image keeps the settings.
        try await doc.importMusicNotesImage(jpeg, as: .surface, layer: id)
        XCTAssertEqual(try surface(id).scale, 0.5)
        XCTAssertEqual(try surface(id).rotation, -30)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, doc.state.workingModel)
        try doc.resetMusicNotes(id)
        XCTAssertNil(doc.musicNotesLayer(id)?.surface)
    }

    func testSurfaceChoicesAndLocalizedActions() async throws {
        try await doc.importMusicNotesImage(png, as: .surface, layer: id)
        for mode in Surface.Mode.allCases {
            try doc.changeMusicNotesSurface(id, name: Surface.text("changeMode")) { $0.mode = mode }
            XCTAssertEqual(try surface(id).mode, mode)
        }
        for mapping in Surface.Mapping.allCases {
            try doc.changeMusicNotesSurface(id, name: Surface.text("changeMapping")) {
                $0.mapping = mapping
            }
            XCTAssertEqual(try surface(id).mapping, mapping)
        }
        let options =
            Surface.Mode.allCases.map(\.rawValue) + Surface.Mapping.allCases.map(\.rawValue)
        let keys =
            [
                "title", "enabled", "mode", "intensity", "mapping", "image", "add", "replace",
                "remove",
                "toggle", "changeMode", "changeMapping", "changeIntensity",
            ] + options
        for key in keys {
            let full = "editor.musicNotes.surface." + key
            let en = Localization.string(key: full, language: "en")
            let de = Localization.string(key: full, language: "de")
            XCTAssertNotEqual(en, "Wupsy", key)
            XCTAssertNotEqual(en, de, key)
        }
        let edited = try surface(id)
        try doc.resetMusicNotes(id)
        XCTAssertNil(doc.musicNotesLayer(id)?.surface)
        doc.undoManager.undo()
        XCTAssertEqual(try surface(id), edited)
    }

    func testPausedPreviewUpdatesAndImageGenerations() async throws {
        func current() async -> WSSStaticResources {
            await doc.waitForPreview()
            XCTAssertTrue(doc.previewIsCurrent)
            return doc.previewResources
        }
        // The fixture's base image has moving clouds, omitted from the static canvas.
        try doc.setVisibility(false, layer: XCTUnwrap(doc.identity.layers.first).id)
        let base = await current().images.count
        try await doc.importMusicNotesImage(png, as: .surface, layer: id)
        let first = WSSAssetID(value: try surface(id).image.asset)
        let initial = await current()
        let texture = try XCTUnwrap(initial.images[first]?.texture)
        doc.playing = false
        doc.initialPreviewTime = 2
        let host = WSSPreviewHost(document: doc)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 300),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer {
            host.shutdown()
            window.close()
        }
        window.contentView?.layoutSubtreeIfNeeded()
        host.expand()
        XCTAssertNotNil(host.expandedWindow)
        let time = try XCTUnwrap(host.surface.player?.elapsed)
        XCTAssertEqual(time, 2)
        try doc.changeMusicNotesSurface(id, name: "Shader") {
            $0.mode = .imageColor
            $0.mapping = .stretch
            $0.intensity = 0.6
        }
        let changed = await current()
        XCTAssertTrue(changed.images[first]?.texture === texture)
        XCTAssertTrue(changed.musicNotes === initial.musicNotes)
        host.update(doc)
        XCTAssertTrue(host.surface.player?.resources === changed)
        host.restore()
        XCTAssertEqual(host.surface.player?.elapsed, time)
        XCTAssertFalse(doc.playing)
        for enabled in [false, true] {
            try doc.changeMusicNotesSurface(id, name: "Enabled") { $0.enabled = enabled }
            let r = await current()
            XCTAssertEqual(r.images[first] != nil, enabled)
        }
        for value in [0.0, 1.0] {
            try doc.changeMusicNotesSurface(id, name: "Strength") { $0.intensity = value }
            let r = await current()
            XCTAssertEqual(r.images[first] != nil, value > 0)
        }
        for visible in [false, true] {
            try doc.setVisibility(visible, layer: id)
            let r = await current()
            XCTAssertEqual(r.images[first] != nil, visible)
        }
        let canvas = try await WSSStaticCanvasPreparation().prepare(
            WSSStaticComposition.model(doc.state.workingModel), handle: doc.project.handle,
            catalog: doc.state.resourceCatalog, sessionAssets: doc.state.sessionAssets)
        XCTAssertNotNil(canvas.images[first])
        XCTAssertFalse(canvas.isAnimated)
        let animated = await current()
        XCTAssertTrue(animated.isAnimated)
        let renderer = WSSStormLightingRenderTests()
        let still = try renderer.render(canvas, time: 5).0
        XCTAssertTrue(still == (try renderer.render(animated, time: 0).0))
        try doc.changeMusicNotes(id, name: "Still") { $0.speed = 0 }
        let resting = await current()
        XCTAssertFalse(resting.isAnimated)
        host.update(doc)
        try doc.changeMusicNotes(id, name: "Move") { $0.speed = 24 }
        let moving = await current()
        XCTAssertTrue(moving.isAnimated)
        host.update(doc)
        XCTAssertEqual(host.surface.player?.elapsed, time)
        let seed = doc.musicNotesLayer(id)?.notes.seed
        try await doc.importMusicNotesImage(jpeg, as: .surface, layer: id)
        let second = WSSAssetID(value: try surface(id).image.asset)
        XCTAssertEqual(seed, doc.musicNotesLayer(id)?.notes.seed)
        let replaced = await current()
        XCTAssertNil(replaced.images[first])
        XCTAssertEqual(replaced.images[second]?.texture.width, 7)
        host.update(doc)
        XCTAssertEqual(host.surface.player?.elapsed, time)
        doc.undoManager.undo()
        let undone = await current()
        XCTAssertEqual(undone.images[first]?.texture.width, 12)
        XCTAssertNil(undone.images[second])
        doc.undoManager.redo()
        let redone = await current()
        XCTAssertEqual(redone.images[second]?.texture.width, 7)
        XCTAssertNil(redone.images[first])
        try await doc.duplicateLayer(id)
        let other = try XCTUnwrap(doc.selection?.layer)
        let duplicate = await current()
        XCTAssertEqual(duplicate.images.count, base + 1)
        try doc.deleteLayer(other)
        try WSSImageImportTests().image(.jpeg, orientation: 6).write(to: jpeg)
        try await doc.importMusicNotesImage(jpeg, as: .surface, layer: id)
        let normalized = WSSAssetID(value: try surface(id).image.asset)
        let rotated = await current()
        XCTAssertEqual(rotated.images[normalized]?.texture.width, 8)
        XCTAssertEqual(rotated.images[normalized]?.texture.height, 12)
        XCTAssertNil(rotated.images[second])
        try doc.removeMusicNotesSurface(id, name: "Remove")
        let removed = await current()
        XCTAssertEqual(removed.images.count, base)
        host.update(doc)
        XCTAssertEqual(host.surface.player?.elapsed, time)
        host.togglePlayback(nil)
        XCTAssertTrue(doc.playing)
    }

    func testImportFailureCancellationParametersAndResetAreAtomic() async throws {
        let before = doc.state.workingModel
        try await doc.importMusicNotesImage(png, as: .surface, layer: id)
        let value = try surface(id)
        XCTAssertTrue(value.enabled)
        XCTAssertEqual(value.mode, .modulate)
        XCTAssertEqual(value.mapping, .fill)
        XCTAssertEqual(value.intensity, 1)
        XCTAssertTrue(doc.inspection.flatMap(\.assetPaths).contains(value.image.asset))
        XCTAssertFalse(value.image.asset.contains(png.path))
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, before)
        doc.undoManager.redo()
        XCTAssertEqual(try surface(id), value)
        try doc.changeMusicNotesSurface(id, name: "Edit") {
            $0.enabled = false
            $0.intensity = 0
            $0.mode = .alphaMask
            $0.mapping = .stretch
        }
        let edited = doc.state.workingModel
        let catalog = doc.state.resourceCatalog
        try Data("broken".utf8).write(to: png)
        do {
            try await doc.importMusicNotesImage(png, as: .surface, layer: id)
            XCTFail("Accepted invalid image")
        } catch {}
        let task = Task {
            try await self.doc.importMusicNotesImage(self.jpeg, as: .surface, layer: self.id)
        }
        task.cancel()
        do {
            try await task.value
            XCTFail("Cancelled change committed")
        } catch {}
        XCTAssertThrowsError(
            try doc.changeMusicNotesSurface(id, name: "Invalid") { $0.intensity = .nan })
        XCTAssertEqual(doc.state.workingModel, edited)
        XCTAssertEqual(doc.state.resourceCatalog, catalog)
        doc.undoManager.undo()
        XCTAssertEqual(try surface(id), value)
        doc.undoManager.redo()
        try doc.resetMusicNotes(id)
        XCTAssertNil(doc.musicNotesLayer(id)?.surface)
        XCTAssertFalse(doc.state.workingModel.referencedPaths.contains(value.image.asset))
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, edited)
        try doc.removeMusicNotesSurface(id, name: "Remove")
        XCTAssertNil(doc.musicNotesLayer(id)?.surface)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, edited)
        doc.undoManager.redo()
        XCTAssertEqual(doc.state.workingModel, before)
    }

    func testDuplicateReplaceSaveUndoSaveAsRevertAndDelete() async throws {
        try await doc.importMusicNotesImage(png, as: .surface, layer: id)
        let original = try surface(id)
        try await doc.duplicateLayer(id)
        let other = try XCTUnwrap(doc.selection?.layer)
        XCTAssertNotEqual(other, id)
        XCTAssertEqual(try surface(other), original)
        XCTAssertEqual(doc.state.sessionAssets.count, 1)
        try doc.changeMusicNotesSurface(other, name: "Disable") { $0.enabled = false }
        try await doc.importMusicNotesImage(jpeg, as: .surface, layer: other)
        let replacement = try surface(other)
        XCTAssertFalse(replacement.enabled)
        XCTAssertTrue(replacement.image.asset.hasSuffix(".jpg"))
        XCTAssertNotEqual(replacement.image, original.image)
        XCTAssertEqual(try surface(id), original)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, doc.state.workingModel)
        doc.undoManager.undo()
        XCTAssertEqual(try surface(other).image, original.image)
        doc.undoManager.redo()
        XCTAssertEqual(try surface(other), replacement)
        try doc.deleteLayer(other)
        XCTAssertNil(doc.musicNotesLayer(other))
        XCTAssertTrue(doc.state.workingModel.referencedPaths.contains(original.image.asset))
        doc.undoManager.undo()
        XCTAssertEqual(try surface(other), replacement)
        try await doc.importMusicNotesImage(png, as: .surface, layer: other)
        let unsaved = try surface(other)
        let snapshot = try WSSSaveAsSnapshot(
            document: doc.state.workingModel, state: doc.state, source: doc.project.handle,
            name: "Copy")
        let copy = try await store.saveWSSAs(snapshot)
        XCTAssertEqual(copy.project.document, snapshot.model)
        XCTAssertNotNil(copy.project.diskBasis.assets[unsaved.image.asset])
        doc.revert()
        XCTAssertEqual(try surface(other), replacement)
        doc.undoManager.undo()
        XCTAssertEqual(try surface(other), unsaved)
    }

    func testUndoAfterReplacingLastReferenceAndSaving() async throws {
        try await doc.importMusicNotesImage(png, as: .surface, layer: id)
        try doc.changeMusicNotesSurface(id, name: "Off") { $0.enabled = false }
        let first = try surface(id)
        let bytes = try XCTUnwrap(doc.state.sessionAssets[first.image.asset]).read()
        try await doc.importMusicNotesImage(jpeg, as: .surface, layer: id)
        let second = try surface(id)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        XCTAssertNil(doc.state.diskBasis.assets[first.image.asset])
        doc.undoManager.undo()
        XCTAssertEqual(try surface(id), first)
        XCTAssertEqual(try doc.state.sessionAssets[first.image.asset]?.read(), bytes)
        doc.undoManager.redo()
        XCTAssertEqual(try surface(id), second)
        doc.undoManager.undo()
        let savedAgain = await doc.save()
        XCTAssertTrue(savedAgain)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, doc.state.workingModel)
        XCTAssertEqual(
            try Data(contentsOf: reopened.handle.root.appendingPathComponent(first.image.asset)),
            bytes)
        try doc.deleteLayer(id)
        XCTAssertFalse(doc.state.workingModel.referencedPaths.contains(first.image.asset))
        doc.undoManager.undo()
        XCTAssertEqual(try surface(id), first)
    }

    func testBackupRestoreSharedDisabledZeroAndUnicodeAfterReplacement() async throws {
        await doc.chooseMusicNotesImage(.surface, id, texture: .marble)
        let a = try surface(id).image.asset
        try await doc.duplicateLayer(id)
        let disabled = try XCTUnwrap(doc.selection?.layer)
        try doc.changeMusicNotesSurface(disabled, name: "Disable") { $0.enabled = false }
        try doc.setVisibility(false, layer: disabled)
        try await doc.duplicateLayer(id)
        let zero = try XCTUnwrap(doc.selection?.layer)
        let custom = fixture.root.appendingPathComponent("März 音.jpg")
        try FileManager.default.copyItem(at: jpeg, to: custom)
        try await doc.importMusicNotesImage(custom, as: .surface, layer: zero)
        try doc.changeMusicNotesSurface(zero, name: "Zero") { $0.intensity = 0 }
        let b = try surface(zero).image.asset
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let item = doc.project.handle.wallpaper
        let root = doc.project.handle.root
        let path = "assets/Äpfel-音.png"
        let url = root.appendingPathComponent(path)
        try FileManager.default.moveItem(at: root.appendingPathComponent(a), to: url)
        let manifest = try String(contentsOf: item.url, encoding: .utf8).replacingOccurrences(
            of: a, with: path)
        try Data(manifest.utf8).write(to: item.url)
        let payload = "payloads/" + item.id.uuidString + "/source/" + b
        let damaged = try restore.mutated { files in
            XCTAssertNotNil(files[payload])
            files[payload] = Data("invalid JPEG".utf8)
            try restore.rehash(&files)
        }
        await restore.rejected(damaged)
        let prepared = try await restore.prepare(restore.backup())
        defer { try? prepared.discard() }
        try prepared.validate()
        let restored = try XCTUnwrap(
            try ManagedWallpaperStore(
                storage: prepared.newRoot.appendingPathComponent("library.json")
            ).load().first)
        let project = try await WSSEditorProjectLoader().load(restored)
        let textures = project.document.layers.compactMap { node -> Surface? in
            guard case .musicNotes(let layer) = node.content else { return nil }
            return layer.surface
        }
        XCTAssertEqual(textures.filter { $0.textureID == "marble" }.count, 2)
        XCTAssertTrue(textures.contains { $0.displayName == "März 音.jpg" })
        XCTAssertEqual(project.document, try WSSSceneDocumentV1.decode(data: Data(manifest.utf8)))
        XCTAssertEqual(
            project.document.layers.flatMap(\.noteImages).map(\.asset).filter { $0 == path }
                .count, 2)
        for name in [path, b] {
            XCTAssertEqual(
                try Data(contentsOf: root.appendingPathComponent(name)),
                try Data(contentsOf: project.handle.root.appendingPathComponent(name)))
        }
        // Replace the directory entry, leaving the published read-only inode alone.
        try Data("broken".utf8).write(to: url, options: .atomic)
        XCTAssertThrowsError(try restore.backup())
        try FileManager.default.removeItem(at: url)
        XCTAssertThrowsError(try restore.backup())
    }
}
