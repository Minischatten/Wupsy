import AppKit
import Darwin
import XCTest

@testable import Wupsy

/// J4: native JPEG resources inside the editor's generation, history, save and copy paths.
@MainActor final class WSSNativeJPEGEditorTests: XCTestCase {
    var helper: WSSEditorWorkspaceTests!
    var doc: WSSEditorDocument!
    var store: ManagedWallpaperStore!
    var storage: URL!
    override func setUp() async throws {
        helper = WSSEditorWorkspaceTests()
        try await helper.setUp()
        storage = helper.helper.root.appendingPathComponent("library.json")
        try JSONEncoder().encode([helper.item!]).write(to: storage)
        let localStore = ManagedWallpaperStore(storage: storage)
        store = localStore
        let handle = helper.project.handle
        doc = WSSEditorDocument(
            project: helper.project,
            save: { snapshot in
                let candidate = try await WSSManifestSaveValidator().prepare(
                    snapshot, handle: handle)
                return try await localStore.commitWSSManifest(candidate)
            })
    }
    override func tearDown() async throws {
        doc.close()
        doc = nil
        store = nil
        try await helper.tearDown()
        helper = nil
    }

    // MARK: Fixtures

    func jpeg(
        _ width: Int = 40, _ height: Int = 30, content: WSSJPEGUploadTests.Content = .photo
    ) async throws -> WSSImageGeneration {
        let data = try WSSNativeJPEGImportTests.jpegWithMetadata(
            width: width, height: height, content: content)
        let generation = try await WSSImageImporter().normalize(data, extension: "jpg")
        XCTAssertEqual(generation.kind, .jpeg)
        return generation
    }
    func png(_ width: Int = 12, _ height: Int = 8) async throws -> WSSImageGeneration {
        let generation = try await WSSImageImporter().normalize(
            WSSImageImportTests().image(width: width, height: height), extension: "png")
        XCTAssertEqual(generation.kind, .png)
        return generation
    }
    func inode(_ path: String) throws -> UInt64 {
        let url = helper.project.handle.root.appendingPathComponent(path)
        return try XCTUnwrap(
            try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber]
                as? UInt64)
    }
    func stored(_ path: String) throws -> Data {
        try Data(contentsOf: helper.project.handle.root.appendingPathComponent(path))
    }
    func openDescriptors() -> Int {
        (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count) ?? 0
    }

    // MARK: Add, save, reopen

    func testAddSaveReopenAndResaveKeepTheStoredJPEGBytesUntouched() async throws {
        let generation = try await jpeg()
        let bytes = try generation.read()
        try await doc.installImage(generation)
        guard case .image(let layer) = doc.state.workingModel.layers.last?.content else {
            return XCTFail("missing image")
        }
        XCTAssertEqual(layer.asset, generation.path)
        XCTAssertEqual(layer.definition, generation.definition)
        XCTAssertEqual(layer.definition?.encoding, "image")
        XCTAssertEqual(layer.transform.size, [40, 30])
        await doc.waitForPreview()
        XCTAssertNotNil(doc.previewResources.images[.init(value: generation.path)])
        let first = await doc.save()
        XCTAssertTrue(first)
        XCTAssertTrue(generation.path.hasSuffix(".jpg"))
        XCTAssertEqual(try stored(generation.path), bytes)
        let inodeAfterSave = try inode(generation.path)
        // Reopen: the saved project refers to the file and prepares it.
        let loaded = try await WSSEditorProjectLoader().load(helper.item)
        XCTAssertEqual(loaded.document, doc.state.workingModel)
        XCTAssertTrue(loaded.document.referencedPaths.contains(generation.path))
        XCTAssertEqual(loaded.diskBasis.assets[generation.path], generation.fingerprint)
        // Changing only layer parameters saves without touching the resource.
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        try doc.setImage(.opacity, value: 0.5, layer: id)
        let second = await doc.save()
        XCTAssertTrue(second)
        XCTAssertEqual(try stored(generation.path), bytes)
        XCTAssertEqual(try inode(generation.path), inodeAfterSave)
        // Undo and redo around a save keep the same file.
        doc.undoManager.undo()
        let third = await doc.save()
        XCTAssertTrue(third)
        XCTAssertEqual(try stored(generation.path), bytes)
    }

    func testMixedPNGAndSeveralJPEGLayersSaveAndPrepare() async throws {
        let a = try await jpeg(40, 30, content: .saturated)
        let b = try await jpeg(50, 20, content: .sharpEdges)
        let c = try await png(16, 16)
        for generation in [a, c, b] { try await doc.installImage(generation) }
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let loaded = try await WSSEditorProjectLoader().load(helper.item)
        XCTAssertEqual(loaded.document, doc.state.workingModel)
        let resources = try await WSSStaticCanvasPreparation().prepare(
            doc.canvasModel, handle: helper.project.handle, catalog: doc.state.resourceCatalog,
            sessionAssets: doc.state.sessionAssets)
        for generation in [a, b, c] {
            XCTAssertNotNil(resources.images[.init(value: generation.path)], generation.path)
        }
        XCTAssertEqual(try stored(a.path), try a.read())
        XCTAssertEqual(try stored(b.path), try b.read())
        XCTAssertEqual(try stored(c.path), try c.read())
    }

    // MARK: Replace, undo, redo

    func testReplaceBetweenPNGAndJPEGWithUndoAndRedo() async throws {
        let target = doc.identity.layers[1].id
        let original = doc.state.workingModel
        let makers: [() async throws -> WSSImageGeneration] = [
            { try await self.jpeg(40, 30) }, { try await self.png(10, 14) },
            { try await self.jpeg(24, 36, content: .gradient) }, { try await self.png(10, 14) },
            { try await self.jpeg(40, 30) },
        ]
        var models = [original]
        for make in makers {
            let generation = try await make()
            try await doc.installImage(generation, replacing: target)
            models.append(doc.state.workingModel)
            guard case .image(let image) = doc.state.workingModel.layers[1].content else {
                return XCTFail("missing image")
            }
            XCTAssertEqual(image.asset, generation.path)
            XCTAssertEqual(image.definition?.width, generation.width)
            await doc.waitForPreview()
            XCTAssertTrue(doc.previewIsCurrent)
        }
        for expected in models.dropLast().reversed() {
            doc.undoManager.undo()
            XCTAssertEqual(doc.state.workingModel, expected)
        }
        XCTAssertFalse(doc.undoManager.canUndo)
        for expected in models.dropFirst() {
            doc.undoManager.redo()
            XCTAssertEqual(doc.state.workingModel, expected)
            await doc.waitForPreview()
            XCTAssertTrue(doc.previewIsCurrent)
        }
        // A new edit after undo drops the redo branch; nothing refers to its resource.
        doc.undoManager.undo()
        doc.undoManager.undo()
        let branch = try await jpeg(30, 30, content: .fineStripes)
        try await doc.installImage(branch, replacing: target)
        XCTAssertFalse(doc.undoManager.canRedo)
        XCTAssertTrue(doc.state.workingModel.referencedPaths.contains(branch.path))
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let loaded = try await WSSEditorProjectLoader().load(helper.item)
        XCTAssertEqual(loaded.document, doc.state.workingModel)
        // Only the referenced resources are on disk after the save.
        let referenced = loaded.document.referencedPaths
        XCTAssertTrue(referenced.contains(branch.path))
        let onDisk = try FileManager.default.contentsOfDirectory(
            atPath: helper.project.handle.root.appendingPathComponent("assets").path
        ).filter { $0.hasPrefix("editor-") }
        XCTAssertEqual(Set(onDisk.map { "assets/" + $0 }).subtracting(referenced), [])
    }

    func testJPEGGenerationsAreManagedLikePNGGenerations() async throws {
        // The same scenario with PNG and with JPEG leaves the same number of session assets.
        func run(_ make: () async throws -> WSSImageGeneration) async throws -> [Int] {
            var counts: [Int] = []
            let target = doc.identity.layers[1].id
            for _ in 0..<4 {
                try await doc.installImage(try await make(), replacing: target)
                counts.append(doc.state.sessionAssets.count)
            }
            doc.undoManager.undo()
            counts.append(doc.state.sessionAssets.count)
            return counts
        }
        let jpegCounts = try await run { try await self.jpeg() }
        doc.close()
        try await tearDown()
        try await setUp()
        let pngCounts = try await run { try await self.png() }
        XCTAssertEqual(jpegCounts, pngCounts)
    }

    func testManyJPEGGenerationsDoNotExhaustDescriptorsOrStagingBudget() async throws {
        let target = doc.identity.layers[1].id
        try await doc.installImage(try await jpeg(), replacing: target)
        let before = openDescriptors()
        for _ in 0..<120 {
            try await doc.installImage(try await jpeg(), replacing: target)
            if Bool.random() { doc.undoManager.undo() }
        }
        XCTAssertLessThanOrEqual(openDescriptors(), before + 2)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        XCTAssertLessThanOrEqual(openDescriptors(), before + 2)
        let loaded = try await WSSEditorProjectLoader().load(helper.item)
        XCTAssertEqual(loaded.document, doc.state.workingModel)
    }

    func testStagingFilesDisappearWhenTheSessionEnds() async throws {
        weak var weakGeneration: WSSImageGeneration?
        var path = ""
        do {
            let generation = try await jpeg()
            weakGeneration = generation
            path = generation.path
            try await doc.installImage(generation)
            let id = try XCTUnwrap(doc.identity.layers.last?.id)
            XCTAssertNotNil(doc.state.sessionAssets[path])
            try doc.deleteLayer(id)
        }
        doc.close()
        await Task.yield()
        XCTAssertNil(weakGeneration, "generation of \(path) still retained")
    }

    // MARK: Save As

    func testSaveAsCopiesJPEGResourcesByteForByte() async throws {
        let generation = try await jpeg()
        try await doc.installImage(generation)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let snapshot = try WSSSaveAsSnapshot(
            document: doc.state.workingModel, state: doc.state, source: doc.project.handle,
            name: "JPEG copy")
        let receipt = try await store.saveWSSAs(snapshot)
        let copy = receipt.project.handle.root.appendingPathComponent(generation.path)
        XCTAssertEqual(try Data(contentsOf: copy), try generation.read())
        XCTAssertNotEqual(
            try FileManager.default.attributesOfItem(atPath: copy.path)[.systemFileNumber]
                as? UInt64,
            try inode(generation.path))
        XCTAssertEqual(receipt.project.diskBasis.assets[generation.path], generation.fingerprint)
        let reloaded = try await WSSEditorProjectLoader().load(receipt.project.handle.wallpaper)
        XCTAssertEqual(reloaded.document, snapshot.model)
    }

    // MARK: New project from an image

    func testNewProjectFromJPEGStoresTheCleanedFile() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "j4-draft-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = try WSSNativeJPEGImportTests.jpegWithMetadata(width: 64, height: 48)
        let file = directory.appendingPathComponent("holiday.jpg")
        try source.write(to: file)
        let project = try await WSSDraftPreparation().create(image: file)
        defer { try? project.handle.draftOwner?.discard() }
        guard case .image(let layer) = project.document.layers[0].content else {
            return XCTFail("missing image")
        }
        XCTAssertTrue(layer.asset.hasSuffix(".jpg"))
        XCTAssertEqual(layer.definition?.encoding, "image")
        XCTAssertEqual([project.document.canvas.width, project.document.canvas.height], [64, 48])
        let saved = try Data(
            contentsOf: project.handle.root.appendingPathComponent(layer.asset))
        XCTAssertFalse(
            String(decoding: saved, as: UTF8.self).contains(
                WSSNativeJPEGImportTests.marker))
        XCTAssertLessThan(saved.count, source.count)
        XCTAssertEqual(try Data(contentsOf: file), source)
        // A truncated file creates no project and leaves no draft behind.
        let cut = directory.appendingPathComponent("cut.jpg")
        try source.prefix(source.count / 2).write(to: cut)
        do {
            _ = try await WSSDraftPreparation().create(image: cut)
            XCTFail("truncated file accepted")
        } catch let error as WSSImageImportError { XCTAssertEqual(error, .truncated) }
        // PNG sources still produce PNG projects.
        let pngFile = directory.appendingPathComponent("plain.png")
        try WSSImageImportTests().image(width: 20, height: 10).write(to: pngFile)
        let pngProject = try await WSSDraftPreparation().create(image: pngFile)
        defer { try? pngProject.handle.draftOwner?.discard() }
        guard case .image(let pngLayer) = pngProject.document.layers[0].content else {
            return XCTFail("missing image")
        }
        XCTAssertTrue(pngLayer.asset.hasSuffix(".png"))
    }

    // MARK: Display

    func testInspectorNamesTheStoredFormat() async throws {
        let j = try await jpeg()
        let p = try await png()
        try await doc.installImage(j)
        var rows = doc.inspection.flatMap(\.entries)
        XCTAssertTrue(rows.contains { $0.kind == .format && $0.value == "JPEG" })
        XCTAssertTrue(rows.contains { $0.kind == .asset && $0.value == j.path })
        try await doc.installImage(p)
        rows = doc.inspection.flatMap(\.entries)
        XCTAssertTrue(rows.contains { $0.kind == .format && $0.value == "PNG" })
    }
}
