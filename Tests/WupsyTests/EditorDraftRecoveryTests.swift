import AppKit
import Darwin
import XCTest

@testable import Wupsy

extension DraftLibrary {
    /// Ends all editors without any decision and starts again, like after a crash.
    func restart(hooks: EditorDraftHooks = .init(), clock: EditorDraftClock) async {
        coordinator.shutdown()
        await coordinator.finishTermination()
        coordinator = nil
        recovery = nil
        windows = []
        asked = []
        answers = []
        open(hooks: hooks, clock: clock)
    }
    /// Adds one session resource of every kind: image, mask, direction field and region.
    func enrich(_ document: WSSEditorDocument) throws {
        func gray() throws -> Data {
            let bitmap = try XCTUnwrap(
                NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: 12, pixelsHigh: 8, bitsPerSample: 8,
                    samplesPerPixel: 1, hasAlpha: false, isPlanar: false,
                    colorSpaceName: .deviceWhite, bytesPerRow: 0, bitsPerPixel: 0))
            memset(bitmap.bitmapData!, 90, bitmap.bytesPerRow * 8)
            return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        }
        let picture = try WSSEditorAssetGeneration(
            bytes: WSSImageImportTests().image(width: 10, height: 6), width: 10, height: 6)
        let mask = try WSSEditorAssetGeneration(bytes: gray(), width: 12, height: 8)
        let field = try WSSEditorAssetGeneration.vectorField(
            WSSVectorFieldAsset(
                width: 8, height: 8, vectors: Data(repeating: 40, count: 8 * 8 * 4),
                coverage: nil, isNeutral: false), remainingBudget: 1 << 20)
        let region = try WSSEditorAssetGeneration.flowRegion(
            WSSFlowRegion(width: 8, height: 8, pixels: Data(repeating: 255, count: 64)),
            remainingBudget: 1 << 20)
        try document.retainImageGenerations([picture, mask, field, region])
        var json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: document.state.workingModel.encoded())
                as? [String: Any])
        var layers = try XCTUnwrap(json["layers"] as? [[String: Any]])
        layers[0]["effects"] = [
            [
                "type": "ripple", "amplitude": 18, "wavelength": 140, "stretch": 3,
                "direction": 180, "travelSpeed": 65, "evolutionRate": 0.2, "seed": 17,
                "mask": mask.path,
            ],
            [
                "type": "flow", "edgeProtectionMode": "region",
                "flowMap": ["format": "wss-vector-field-f16", "version": 1, "asset": field.path],
                "flowRegion": [
                    "format": "wss-flow-region-r8", "version": 1, "asset": region.path,
                ],
            ],
        ]
        layers.append([
            // A name that looks like a resource must stay as it is.
            "name": picture.path, "type": "image", "image": picture.path,
            "transform": ["center": [5, 3], "size": [10, 6], "scale": [1, 1], "rotation": 0],
            "opacity": 0.123_456_789, "visible": true, "composition": "sourceOver",
            "effects": [] as [String],
        ])
        json["layers"] = layers
        let model = try WSSSceneDocumentV1.decode(
            data: JSONSerialization.data(withJSONObject: json))
        document.registerModelUndo(document.state.workingModel, name: "Test")
        document.installMutation(model, ids: WSSEditorIdentity(model), selected: nil)
    }
    /// Path, content and inode of every file below the library.
    func files() throws -> [String: String] {
        var result: [String: String] = [:]
        for name in ["library.json"]
            + (try FileManager.default.subpathsOfDirectory(
                atPath: box.root.appendingPathComponent("Wallpapers").path
            ).map { "Wallpapers/" + $0 })
        {
            let url = box.root.appendingPathComponent(name)
            var info = stat()
            guard lstat(url.path, &info) == 0 else { throw EditorDraftIO.failure("lstat") }
            guard EditorDraftIO.isRegular(info) else { continue }
            result[name] =
                "\(info.st_ino) "
                + EditorDraftFingerprint(WSSContentFingerprint(try Data(contentsOf: url))).sha256
        }
        return result
    }
    func items() throws -> [Wallpaper] { try store.load() }
    /// The state an editor shows, with the content of each file in place of its name.
    static func content(_ document: WSSEditorDocument) throws -> String {
        try content(document.state.workingModel) {
            guard let content = document.state.resourceCatalog[$0] else {
                throw EditorDraftError.sourceUnavailable(path: $0)
            }
            return EditorDraftFingerprint(content).sha256
        }
    }
    static func content(_ scene: WSSSceneDocumentV1, _ digest: (String) throws -> String) throws
        -> String
    {
        var scene = scene
        scene.title = "-"
        var text = String(decoding: try scene.encoded(), as: UTF8.self)
        for path in scene.referencedPaths {
            for key in ["asset", "image", "mask"] {
                text = text.replacingOccurrences(
                    of: "\"\(key)\":\"\(path)\"", with: "\"\(key)\":\"\(try digest(path))\"")
            }
        }
        return text
    }
    /// The state a wallpaper of the library has on disk.
    func content(of item: Wallpaper) throws -> String {
        let project = try WSSEditorProjectLoader.read(item)
        return try Self.content(project.document) {
            EditorDraftFingerprint(try XCTUnwrap(project.diskBasis.assets[$0])).sha256
        }
    }
}

@MainActor final class EditorDraftRecoveryTests: XCTestCase {
    private var box: EditorDraftSandbox!
    private var manual: ManualDraftClock!
    private var library: DraftLibrary!
    private nonisolated(unsafe) var step: (EditorDraftRestoreStep) throws -> Void = { _ in }
    private struct Interruption: Error {}

    override func setUp() async throws {
        box = try EditorDraftSandbox()
        manual = ManualDraftClock()
        try await fill()
    }
    private func fill(limit: Int = WSSSaveAsPreparation.projectLimit) async throws {
        library = DraftLibrary(box, regularSaveLimit: limit)
        try await library.fillAgain()
        library.open(hooks: hooks, clock: manual.clock)
        step = { _ in }
    }
    override func tearDown() async throws {
        step = { _ in }
        library.windowError = nil
        library.coordinator.shutdown()
        await library.coordinator.finishTermination()
        library = nil
        box.delete()
    }
    private var hooks: EditorDraftHooks {
        EditorDraftHooks(restore: { [unowned self] in try step($0) })
    }
    private func restart(_ hooks: EditorDraftHooks? = nil) async {
        // A backup that still runs keeps the lock, which only the end of a process ends.
        await settle()
        await library.restart(hooks: hooks ?? self.hooks, clock: manual.clock)
    }
    private func settle() async {
        await library.settle()
        await manual.advance(0, library.drafts)
        await library.settle()
    }
    private func entries() async throws -> [EditorDraftEntry] {
        try await library.recovery.entries()
    }
    private func onlyEntry() async throws -> EditorDraftEntry {
        let entries = try await entries()
        XCTAssertEqual(entries.count, 1)
        return try XCTUnwrap(entries.first)
    }
    /// The first wallpaper with a rich unsaved state, whose editor ended without a decision.
    private func interrupted() async throws -> (item: Wallpaper, content: String, id: UUID) {
        let item = try library.items()[0]
        try await library.coordinator.open(wallpaperID: item.id)
        let document = library.windows[0].document
        try library.enrich(document)
        try library.change(0.5)
        await manual.advance(2, library.drafts)
        let content = try DraftLibrary.content(document)
        await restart()
        return (item, content, try await onlyEntry().id)
    }
    private func assertOneDraft(_ id: UUID, line: UInt = #line) async throws {
        XCTAssertEqual(try box.store().draftIDs(), [id], line: line)
        let open = await library.coordinator.openDraftIDs()
        XCTAssertEqual(open, [id], line: line)
        XCTAssertEqual(library.drafts.last?.status, .init(draft: .current), line: line)
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: box.folder(id).appendingPathComponent("restoring").path), line: line)
    }
    private func assertThrows<E: Error & Equatable>(
        _ expected: E, line: UInt = #line, _ body: () async throws -> Void
    ) async {
        do {
            try await body()
            XCTFail("no error", line: line)
        } catch { XCTAssertEqual(error as? E, expected, "\(error)", line: line) }
    }
    private func save(_ index: Int = 0, line: UInt = #line) async {
        let saved = await library.windows[index].document.save()
        XCTAssertTrue(saved, line: line)
        await settle()
    }

    // MARK: States of the original

    func testUnchangedOriginal() async throws {
        let (item, content, id) = try await interrupted()
        let files = try library.files()
        let entry = try await onlyEntry()
        XCTAssertEqual(entry.state, .ready(.unchanged))
        XCTAssertEqual(entry.title, item.title)
        XCTAssertEqual(entry.original, item.id)
        XCTAssertEqual(entry.folder.path, box.folder(id).path)
        XCTAssertGreaterThan(entry.bytes, 0)
        XCTAssertFalse(entry.wasInterrupted)

        guard case .original = try await library.coordinator.restoreDraft(id) else {
            return XCTFail()
        }
        let document = library.windows[0].document
        XCTAssertEqual(library.windows.count, 1)
        XCTAssertEqual(document.project.handle.id, item.id)
        XCTAssertEqual(document.restoration?.kind, .original)
        XCTAssertEqual(library.coordinator.openEditors[0].restoration, document.restoration)
        XCTAssertTrue(document.isDirty)
        XCTAssertFalse(document.undoManager.canUndo)
        XCTAssertEqual(try DraftLibrary.content(document), content)
        await document.waitForPreview()
        XCTAssertNil(document.preparationError)
        await settle()
        try await assertOneDraft(id)
        XCTAssertEqual(try library.files(), files)

        // Revert leads to the original, Undo back to the draft.
        document.revert()
        XCTAssertFalse(document.isDirty)
        XCTAssertEqual(try DraftLibrary.content(document), try library.content(of: item))
        document.undoManager.undo()
        XCTAssertEqual(try DraftLibrary.content(document), content)
        XCTAssertEqual(try library.files(), files)

        await save()
        XCTAssertNil(document.restoration)
        XCTAssertFalse(document.isDirty)
        XCTAssertEqual(try library.content(of: item), content)
        XCTAssertEqual(try box.store().draftIDs(), [])
        // The other wallpaper and all former files of this one are untouched.
        let after = try library.files()
        for (name, value) in files where !name.hasSuffix("scene.wss.json") {
            XCTAssertEqual(after[name], value, name)
        }
        try library.change(0.3)
        await save()
    }

    func testChangedOriginalOpensBothStates() async throws {
        let (item, content, id) = try await interrupted()
        try await library.coordinator.open(wallpaperID: item.id)
        try library.change(0.9)
        await save()
        await restart()
        let files = try library.files()
        let entry = try await onlyEntry()
        XCTAssertEqual(entry.state, .ready(.changed))

        guard
            case .independent(original: .opened) = try await library.coordinator.restoreDraft(id)
        else { return XCTFail() }
        XCTAssertEqual(library.windows.count, 2)
        let original = library.windows[0].document
        let draft = library.windows[1].document
        XCTAssertEqual(original.project.handle.id, item.id)
        XCTAssertFalse(original.isDirty)
        XCTAssertNil(original.restoration)
        XCTAssertEqual(DraftLibrary.opacity(original.state.workingModel), 0.9)
        XCTAssertNotEqual(draft.project.handle.id, item.id)
        XCTAssertTrue(draft.isUnpublished)
        XCTAssertEqual(draft.restoration?.kind, .independent(.changed))
        XCTAssertEqual(try DraftLibrary.content(draft), content)
        let editors = library.coordinator.openEditors
        XCTAssertEqual(Set(editors.map(\.name)).count, 2)
        XCTAssertEqual(editors.map { $0.restoration != nil }, [false, true])
        await settle()
        try await assertOneDraft(id)
        XCTAssertEqual(try library.files(), files)

        library.firstSaveName = "Recovered"
        await save(1)
        XCTAssertEqual(try library.items().map(\.title).last, "Recovered")
        XCTAssertEqual(try library.items().count, 3)
        XCTAssertEqual(try library.content(of: library.items()[2]), content)
        XCTAssertNil(draft.restoration)
        XCTAssertEqual(try box.store().draftIDs(), [])
        let after = try library.files()
        for (name, value) in files where name != "library.json" {
            XCTAssertEqual(after[name], value, name)
        }
    }

    /// Only the content of a resource differs, which the overview does not read.
    func testChangedResourceIsNoticedWhenRestoring() async throws {
        let (item, _, id) = try await interrupted()
        let project = try WSSEditorProjectLoader.read(item)
        let path = try XCTUnwrap(project.document.referencedPaths.first)
        let file = project.handle.root.appendingPathComponent(path)
        let size = try Data(contentsOf: file).count
        var other = try WSSImageImportTests().image(width: 12, height: 8, alpha: 0.7)
        XCTAssertLessThanOrEqual(other.count, size + 4096)
        other.append(Data(count: max(0, size - other.count)))
        try FileManager.default.removeItem(at: file)
        try other.write(to: file)
        let files = try library.files()
        guard case .independent(let original) = try await library.coordinator.restoreDraft(id)
        else { return XCTFail() }
        guard case .opened = original else { return XCTFail("\(original)") }
        XCTAssertEqual(try library.files(), files)
    }

    func testReplacedAndUnusableOriginal() async throws {
        let (item, content, id) = try await interrupted()
        // The same entry now shows an image, as after another application or a restore.
        var items = try library.items()
        let folder = box.root.appendingPathComponent("Wallpapers/Media/Other")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try WSSImageImportTests().image(width: 4, height: 4).write(
            to: folder.appendingPathComponent("a.png"))
        items[0] = Wallpaper(
            id: item.id, title: "Other", path: folder.appendingPathComponent("a.png").path,
            root: folder.path, kind: .image,
            managed: .init(directory: "Media/Other", entry: "a.png"))
        try JSONEncoder().encode(items).write(to: library.store.storage)
        let state = try await onlyEntry().state
        XCTAssertEqual(state, .ready(.changed))
        guard
            case .independent(original: .opened) = try await library.coordinator.restoreDraft(id)
        else { return XCTFail() }
        XCTAssertEqual(library.windows.count, 2)
        XCTAssertEqual(try DraftLibrary.content(library.windows[1].document), content)

        // An original that cannot be opened does not hold up the draft.
        await restart()
        try Data("x".utf8).write(to: folder.appendingPathComponent("a.png"))
        guard case .independent = try await library.coordinator.restoreDraft(id) else {
            return XCTFail()
        }
        XCTAssertEqual(library.windows.count, 1)
        XCTAssertEqual(try DraftLibrary.content(library.windows[0].document), content)
    }

    func testUnreadableOriginalIsReported() async throws {
        let (item, content, id) = try await interrupted()
        try Data("{}".utf8).write(to: item.url)
        let state = try await onlyEntry().state
        XCTAssertEqual(state, .ready(.changed))
        guard
            case .independent(original: .failed) = try await library.coordinator.restoreDraft(id)
        else { return XCTFail() }
        XCTAssertEqual(library.windows.count, 1)
        XCTAssertEqual(try DraftLibrary.content(library.windows[0].document), content)
        XCTAssertEqual(try Data(contentsOf: item.url), Data("{}".utf8))
    }

    func testMissingOriginal() async throws {
        for removesEntry in [true, false] {
            let (item, content, id) = try await interrupted()
            if removesEntry {
                _ = try await library.store.remove(item, existing: library.items())
            } else {
                try FileManager.default.removeItem(atPath: item.root)
            }
            let files = try library.files()
            let state = try await onlyEntry().state
            XCTAssertEqual(state, .ready(.missing))
            guard
                case .independent(original: .none) = try await library.coordinator.restoreDraft(id)
            else { return XCTFail() }
            XCTAssertEqual(library.windows.count, 1)
            let document = library.windows[0].document
            XCTAssertEqual(document.restoration?.kind, .independent(.missing))
            XCTAssertEqual(try DraftLibrary.content(document), content)
            await settle()
            try await assertOneDraft(id)
            XCTAssertEqual(try library.files(), files)
            let count = try library.items().count
            await save()
            XCTAssertEqual(try library.items().count, count + 1)
            XCTAssertEqual(try library.content(of: library.items().last!), content)
            XCTAssertEqual(try box.store().draftIDs(), [])
            guard removesEntry else { return }
            library.coordinator.shutdown()
            await library.coordinator.finishTermination()
            box.delete()
            box = try EditorDraftSandbox()
            try await fill()
        }
    }

    func testNeverSavedWallpaper() async throws {
        await library.coordinator.newWallpaper()
        try library.enrich(library.windows[0].document)
        try library.change(0.5)
        await manual.advance(2, library.drafts)
        let content = try DraftLibrary.content(library.windows[0].document)
        let document = library.windows[0].document.project.handle.id
        await restart()
        let files = try library.files()
        let entry = try await onlyEntry()
        XCTAssertEqual(entry.state, .ready(.none))
        XCTAssertNil(entry.original)
        guard
            case .independent(original: .none) = try await library.coordinator.restoreDraft(
                entry.id)
        else { return XCTFail() }
        let restored = library.windows[0].document
        XCTAssertEqual(restored.project.handle.id, document)
        XCTAssertEqual(restored.restoration?.kind, .independent(EditorDraftEntry.Original.none))
        XCTAssertEqual(try DraftLibrary.content(restored), content)
        await settle()
        // No change was made since, and the draft stays nevertheless.
        await manual.advance(60, library.drafts)
        try await assertOneDraft(entry.id)
        XCTAssertEqual(try library.files(), files)
        await save()
        XCTAssertEqual(try library.items().last?.id, document)
        XCTAssertEqual(try library.content(of: library.items().last!), content)
        XCTAssertEqual(try box.store().draftIDs(), [])
    }

    func testDraftOfALibraryImageKeepsItsReplacement() async throws {
        let image = try await library.store.importWallpaper(
            box.root.appendingPathComponent("Example.png"), existing: [])
        for changed in [false, true] {
            try await library.coordinator.open(wallpaperID: image.id)
            try library.change(0.5)
            await manual.advance(2, library.drafts)
            await restart()
            if changed {
                try WSSImageImportTests().image(width: 7, height: 7).write(to: image.url)
            }
            let entry = try await onlyEntry()
            XCTAssertEqual(entry.state, .ready(changed ? .changed : .none))
            XCTAssertEqual(entry.original, image.id)
            _ = try await library.coordinator.restoreDraft(entry.id)
            XCTAssertEqual(library.windows.count, changed ? 2 : 1)
            let document = try XCTUnwrap(library.windows.last).document
            XCTAssertEqual(document.libraryImageReplacement?.wallpaper.id, changed ? nil : image.id)
            if changed { return }
            // Published in place of the image, and recognized although the draft came back.
            document.chooseImageFirstSave = { .init(name: $0, replace: true) }
            await settle()
            let backup = box.root.appendingPathComponent("backup")
            try FileManager.default.copyItem(at: box.drafts, to: backup)
            await save()
            XCTAssertEqual(try library.items().first { $0.id == image.id }?.kind, .scene)
            await restart()
            try FileManager.default.removeItem(at: box.drafts)
            try FileManager.default.moveItem(at: backup, to: box.drafts)
            let offered = try await entries()
            XCTAssertEqual(offered, [])
            let removed = try await library.recovery.cleanUp()
            XCTAssertEqual(removed, [entry.id])
            // Back to an image for the second round.
            var items = try library.items()
            items[items.firstIndex { $0.id == image.id }!] = image
            try JSONEncoder().encode(items).write(to: library.store.storage)
        }
    }

    /// A file that only Undo brought back is not in the saved scene. The save removed it from
    /// the project, or had to leave it there.
    func testProjectFileThatTheSavedSceneNoLongerUses() async throws {
        try await checkFileFromUndo(staysInProject: false)
    }
    func testProjectFileThatHadToStayInTheProject() async throws {
        try await checkFileFromUndo(staysInProject: true)
    }
    private func checkFileFromUndo(staysInProject: Bool) async throws {
        let item = try library.items()[0]
        try await library.coordinator.open(wallpaperID: item.id)
        try library.enrich(library.windows[0].document)
        await save()
        await restart()
        try await library.coordinator.open(wallpaperID: item.id)
        let document = library.windows[0].document
        let full = document.state.workingModel
        var less = full
        less.layers.removeLast()
        if staysInProject { document.state.retained.limit = 0 }
        document.installMutation(less, ids: WSSEditorIdentity(less), selected: nil)
        await save()
        document.installMutation(full, ids: WSSEditorIdentity(full), selected: nil)
        await manual.advance(2, library.drafts)
        let content = try DraftLibrary.content(document)
        await restart()
        let id = try await onlyEntry().id
        guard case .original = try await library.coordinator.restoreDraft(id) else {
            return XCTFail()
        }
        let restored = library.windows[0].document
        XCTAssertEqual(try DraftLibrary.content(restored), content)
        // A file that left the project returns as a new one.
        XCTAssertEqual(restored.state.workingModel == full, staysInProject)
        await save()
        XCTAssertEqual(try library.content(of: item), content)
    }

    // MARK: Saved, discarded and unusable drafts

    /// Wupsy ended after the save and before the removal of the draft.
    func testSavedDraftIsNotOfferedAgain() async throws {
        for isNew in [false, true] {
            if isNew {
                await library.coordinator.newWallpaper()
            } else {
                try await library.coordinator.open(wallpaperID: library.items()[0].id)
            }
            try library.enrich(library.windows[0].document)
            library.firstSaveName = "Another name"
            await manual.advance(2, library.drafts)
            let backup = box.root.appendingPathComponent("backup")
            try FileManager.default.copyItem(at: box.drafts, to: backup)
            await save()
            await restart()
            try FileManager.default.removeItem(at: box.drafts)
            try FileManager.default.moveItem(at: backup, to: box.drafts)
            let id = try XCTUnwrap(box.store().draftIDs().first)
            let offered = try await entries()
            XCTAssertEqual(offered, [])

            // Without proof nothing is removed: other content, or an unreadable library.
            let item = isNew ? try library.items().last! : try library.items()[0]
            let path = try XCTUnwrap(
                box.ready(id).info.resources.first { $0.generation != nil }?.path)
            let file = URL(fileURLWithPath: item.root).appendingPathComponent(path)
            let bytes = try Data(contentsOf: file)
            var other = bytes
            other[other.count - 1] ^= 1
            try FileManager.default.removeItem(at: file)
            try other.write(to: file)
            var removed = try await library.recovery.cleanUp()
            XCTAssertEqual(removed, [])
            let state = try await onlyEntry().state
            XCTAssertEqual(state, .ready(.changed))
            try FileManager.default.removeItem(at: file)
            try bytes.write(to: file)

            let list = try Data(contentsOf: library.store.storage)
            try Data("broken".utf8).write(to: library.store.storage)
            do {
                _ = try await library.recovery.cleanUp()
                XCTFail()
            } catch {}
            do {
                _ = try await entries()
                XCTFail()
            } catch {}
            XCTAssertEqual(try box.store().draftIDs(), [id])
            try list.write(to: library.store.storage)

            let files = try library.files()
            removed = try await library.recovery.cleanUp()
            XCTAssertEqual(removed, [id])
            XCTAssertEqual(try box.store().draftIDs(), [])
            XCTAssertEqual(try library.files(), files)
        }
    }

    func testEveryStateInTheOverviewAndTheCleanup() async throws {
        func draft(_ opacity: Double) async throws -> UUID {
            let writer = EditorDraftWriter(store: box.store(), appVersion: "1", appBuild: "1")
            let name = "\(opacity).png"
            try box.addFile(name)
            _ = try await writer.write(box.snapshot([name], opacity: opacity))
            let id = await writer.draftID
            return try XCTUnwrap(id)
        }
        let valid = try await draft(0.1)
        let missing = try await draft(0.2)
        let changed = try await draft(0.3)
        let newer = try await draft(0.4)
        let broken = try await draft(0.5)
        let used = try await draft(0.6)
        let discarded = try await draft(0.7)
        let incomplete = try await draft(0.8)
        let foreign = UUID()
        func file(_ id: UUID, _ name: String) -> URL { box.folder(id).appendingPathComponent(name) }
        func asset(_ id: UUID) throws -> URL {
            file(id, "assets/" + (try box.ready(id)).info.resources[0].content.sha256)
        }
        try FileManager.default.removeItem(at: asset(missing))
        let changedFile = try asset(changed)
        var bytes = try Data(contentsOf: changedFile)
        bytes[0] ^= 1
        try FileManager.default.removeItem(at: changedFile)
        try bytes.write(to: changedFile)
        try Data(#"{"format":"wupsy-editor-draft","version":7,"other":1}"#.utf8).write(
            to: file(newer, "draft.json"))
        try Data("{".utf8).write(to: file(broken, "draft.json"))
        try box.store().open(discarded).markDiscarded()
        try FileManager.default.removeItem(at: file(incomplete, "draft.json"))
        try FileManager.default.createDirectory(
            at: box.folder(foreign), withIntermediateDirectories: false)
        try Data("mine".utf8).write(to: file(foreign, "notes.txt"))
        try Data("mine".utf8).write(to: box.drafts.appendingPathComponent("notes.txt"))
        // Left by an interrupted backup of the valid draft.
        try Data("x".utf8).write(to: file(valid, "tmp-" + UUID().uuidString))
        try Data("x".utf8).write(
            to: file(valid, "assets/" + String(repeating: "a", count: 64)))
        let kept = try Data(contentsOf: file(newer, "draft.json"))

        var lock: EditorDraftFolder? = try box.store().open(used)
        let expected: [UUID: EditorDraftEntry.State] = [
            valid: .ready(.missing),
            missing: .damaged(.missingResource(path: "assets/0.2.png")),
            // Same size: only the complete check before a restore finds it.
            changed: .ready(.missing),
            newer: .newerFormat(version: 7), broken: .damaged(.unreadable("header")),
            used: .inUse,
        ]
        let before = try box.contents()
        for cleaned in [false, true] {
            if cleaned {
                let removed = try await library.recovery.cleanUp()
                XCTAssertEqual(Set(removed), [discarded, incomplete])
            }
            let entries = try await entries()
            XCTAssertEqual(
                Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.state) }), expected)
        }
        XCTAssertNotNil(lock)
        lock = nil
        XCTAssertEqual(
            Set(try FileManager.default.contentsOfDirectory(atPath: box.drafts.path)),
            Set(expected.keys.map(\.uuidString) + [foreign.uuidString, "notes.txt"]))
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: box.folder(foreign).path),
            ["notes.txt"])
        XCTAssertEqual(
            Set(try FileManager.default.contentsOfDirectory(atPath: box.folder(valid).path)),
            ["lock", "draft.json", "assets"])
        XCTAssertEqual(try Data(contentsOf: file(newer, "draft.json")), kept)
        for (name, value) in try box.contents() where !name.hasSuffix(valid.uuidString) {
            guard
                EditorDraftFingerprint.isDigest(String(name.suffix(64)))
                    || name.hasSuffix("draft.json")
            else { continue }
            XCTAssertEqual(value, before[name], name)
        }

        // None of them opens an editor, and all of them stay.
        let recovery = library.coordinator!
        await assertThrows(
            EditorDraftRecoveryError.damaged(.missingResource(path: "assets/0.2.png"))
        ) { _ = try await recovery.restoreDraft(missing) }
        await assertThrows(
            EditorDraftRecoveryError.damaged(.changedResource(path: "assets/0.3.png"))
        ) { _ = try await recovery.restoreDraft(changed) }
        await assertThrows(EditorDraftRecoveryError.newerFormat(version: 7)) {
            _ = try await recovery.restoreDraft(newer)
        }
        let held = try box.store().open(used)
        await assertThrows(EditorDraftError.inUse) { _ = try await recovery.restoreDraft(used) }
        await assertThrows(EditorDraftError.inUse) { [library] in
            try await library!.recovery.discard(used)
        }
        withExtendedLifetime(held) {}
        await assertThrows(EditorDraftError.missing) { _ = try await recovery.restoreDraft(UUID()) }
        XCTAssertTrue(library.windows.isEmpty)
        XCTAssertEqual(try box.store().draftIDs().count, 7)
        // Discarding works for unusable drafts as well.
        for id in [missing, newer, broken] {
            try await library.recovery.discard(id)
            XCTAssertFalse(FileManager.default.fileExists(atPath: box.folder(id).path))
        }
    }

    // MARK: Interruptions and failures

    func testFailureAtEveryStepLeavesEverythingAsItWas() async throws {
        let (item, content, id) = try await interrupted()
        let files = try library.files()
        let draft = try box.contents().filter { !$0.key.hasSuffix("lock") && $0.value.count > 60 }
        func check(_ name: String) async throws {
            await settle()
            XCTAssertEqual(try library.files(), files, name)
            XCTAssertEqual(try box.store().draftIDs(), [id], name)
            let now = try box.contents()
            for (path, value) in draft { XCTAssertEqual(now[path], value, name) }
            let entry = try await onlyEntry()
            XCTAssertTrue(entry.canRestore, name)
            XCTAssertFalse(entry.wasInterrupted, name)
            XCTAssertTrue(library.coordinator.draftAutosaves.isEmpty, name)
        }
        for removed in [false, true] {
            if removed {
                _ = try await library.store.remove(item, existing: library.items())
            }
            let files = try library.files()
            for failing in EditorDraftRestoreStep.allCases
            where ![.opened, .finished].contains(failing) {
                step = { if $0 == failing { throw Interruption() } }
                do {
                    _ = try await library.coordinator.restoreDraft(id)
                    XCTFail(failing.rawValue)
                } catch { XCTAssertTrue(error is Interruption, "\(error)") }
                step = { _ in }
                if !removed { try await check(failing.rawValue) }
                XCTAssertEqual(try library.files(), files)
                XCTAssertTrue(library.windows.isEmpty)
            }
            library.windowError = Interruption()
            do {
                _ = try await library.coordinator.restoreDraft(id)
                XCTFail()
            } catch { XCTAssertTrue(error is Interruption, "\(error)") }
            library.windowError = nil
            if !removed { try await check("window") }
            guard case .library = try box.ready(id).info.base else { return XCTFail() }
        }
        _ = try await library.coordinator.restoreDraft(id)
        XCTAssertEqual(try DraftLibrary.content(library.windows[0].document), content)
    }
    /// Also while an editor uses the draft.
    private func manifest(of id: UUID) throws -> EditorDraftManifest {
        guard
            case .valid(let manifest) = EditorDraftManifest.read(
                try Data(contentsOf: box.folder(id).appendingPathComponent("draft.json")))
        else { throw EditorDraftError.missing }
        return manifest
    }

    func testQuittingWhileRestoring() async throws {
        let (_, _, id) = try await interrupted()
        let coordinator = library.coordinator!
        let gate = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var entered = false
        step = {
            guard $0 == .verified else { return }
            entered = true
            gate.wait()
        }
        let restoring = Task { try await coordinator.restoreDraft(id) }
        while !entered { await Task.yield() }
        let quitting = Task { await coordinator.approveTermination() }
        for _ in 0..<20 { await Task.yield() }
        gate.signal()
        let approved = await quitting.value
        XCTAssertTrue(approved)
        await assertCancelled { _ = try await restoring.value }
        XCTAssertTrue(library.windows.isEmpty)
        let entry = try await onlyEntry()
        XCTAssertTrue(entry.canRestore)
    }
    /// The last moment before the editor would open.
    func testShutdownAfterTheDraftWasAdopted() async throws {
        let (item, _, id) = try await interrupted()
        for removed in [false, true] {
            if removed {
                _ = try await library.store.remove(item, existing: library.items())
            }
            step = { [unowned self] in
                guard $0 == .adopted else { return }
                MainActor.assumeIsolated { library.coordinator.shutdown() }
            }
            await assertCancelled { _ = try await self.library.coordinator.restoreDraft(id) }
            step = { _ in }
            XCTAssertTrue(library.windows.isEmpty)
            await restart()
            let entry = try await onlyEntry()
            XCTAssertTrue(entry.canRestore)
        }
    }
    private func assertCancelled(_ body: () async throws -> Void) async {
        do {
            try await body()
            XCTFail("not cancelled")
        } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
    }

    func testNoSpaceForCopies() async throws {
        let (item, content, id) = try await interrupted()
        nonisolated(unsafe) var free = EditorDraftSpace.reserve - 1
        for removed in [false, true] {
            if removed {
                _ = try await library.store.remove(item, existing: library.items())
            }
            await restart(EditorDraftHooks(allowsClones: false, freeSpace: { free }))
            let files = try library.files()
            free = EditorDraftSpace.reserve - 1
            await assertThrows(EditorDraftError.storage(step: "free space", code: ENOSPC)) {
                _ = try await library.coordinator.restoreDraft(id)
            }
            XCTAssertTrue(library.windows.isEmpty)
            XCTAssertEqual(try library.files(), files)
            let entry = try await onlyEntry()
            XCTAssertTrue(entry.canRestore)
        }
        // Another program takes the space after the first copy.
        free = EditorDraftSpace.reserve * 2
        nonisolated(unsafe) var copies = 0
        await restart(
            EditorDraftHooks(
                restore: {
                    guard $0 == .resourcePlaced else { return }
                    copies += 1
                    free = EditorDraftSpace.reserve - 1
                }, allowsClones: false, freeSpace: { free }))
        await assertThrows(EditorDraftError.storage(step: "free space", code: ENOSPC)) {
            _ = try await library.coordinator.restoreDraft(id)
        }
        XCTAssertEqual(copies, 1)
        let entry = try await onlyEntry()
        XCTAssertTrue(entry.canRestore)
        await restart(EditorDraftHooks(allowsClones: false, freeSpace: { free }))
        // With space every file is copied.
        free = EditorDraftSpace.reserve * 2
        _ = try await library.coordinator.restoreDraft(id)
        XCTAssertEqual(try DraftLibrary.content(library.windows[0].document), content)
    }

    // MARK: Life after the restore

    func testTheSameDraftGoesOnAfterRepeatedCrashes() async throws {
        let (item, _, id) = try await interrupted()
        for removed in [false, true] {
            if removed {
                _ = try await library.store.remove(item, existing: library.items())
            }
            for round in 1...3 {
                _ = try await library.coordinator.restoreDraft(id)
                if round > 1 {
                    // Edited, and protected in the same rhythm by the same draft.
                    try library.change(Float(round) / 10)
                    await manual.advance(2, library.drafts)
                    XCTAssertEqual(try DraftOnDisk.offered(box), [Float(round) / 10])
                }
                await settle()
                try await assertOneDraft(id)
                let content = try DraftLibrary.content(library.windows[0].document)
                let count = try manifest(of: id).info.resources.count
                XCTAssertEqual(
                    try FileManager.default.contentsOfDirectory(
                        atPath: box.folder(id).appendingPathComponent("assets").path
                    ).count, count)
                await restart()
                _ = try await library.recovery.cleanUp()
                _ = try await library.coordinator.restoreDraft(id)
                XCTAssertEqual(
                    try DraftLibrary.content(library.windows[0].document), content)
                await restart()
            }
        }
    }

    func testRepeatedRequestsLeadToOneEditor() async throws {
        let (item, _, id) = try await interrupted()
        let coordinator = library.coordinator!
        async let first = coordinator.restoreDraft(id)
        async let second = coordinator.restoreDraft(id)
        async let opened: Void = coordinator.open(wallpaperID: item.id)
        _ = try await (first, second, opened)
        guard case .alreadyOpen = try await coordinator.restoreDraft(id) else { return XCTFail() }
        XCTAssertEqual(library.windows.filter { !$0.document.closed }.count, 1)
        XCTAssertNotNil(library.windows.last?.document.restoration)
        await settle()
        try await assertOneDraft(id)
    }

    func testOriginalThatIsAlreadyOpen() async throws {
        let (item, content, id) = try await interrupted()
        let coordinator = library.coordinator!
        try await coordinator.open(wallpaperID: item.id)
        try library.change(0.7)
        await assertThrows(EditorDraftRecoveryError.originalIsEdited) {
            _ = try await coordinator.restoreDraft(id)
        }
        XCTAssertFalse(library.windows[0].document.closed)
        library.windows[0].document.undoManager.undo()
        guard case .original = try await coordinator.restoreDraft(id) else { return XCTFail() }
        XCTAssertTrue(library.windows[0].document.closed)
        XCTAssertEqual(coordinator.openEditors.count, 1)
        XCTAssertEqual(try DraftLibrary.content(library.windows[1].document), content)
        await settle()
        try await assertOneDraft(id)
    }

    func testDecisionsInARestoredEditor() async throws {
        for removed in [false, true] {
            await restart()
            let (item, _, id) = try await interrupted()
            if removed {
                _ = try await library.store.remove(item, existing: library.items())
            }
            _ = try await library.coordinator.restoreDraft(id)
            let files = try library.files()
            await settle()
            library.answers = [{ .cancel }]
            await library.windows[0].userCloses()
            try await assertOneDraft(id)
            library.answers = [{ .discard }]
            await library.windows[0].userCloses()
            XCTAssertEqual(library.asked.count, 2)
            // The removal goes on after its editor is gone.
            for _ in 0..<500 where try !box.store().draftIDs().isEmpty {
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertEqual(try box.store().draftIDs(), [])
            XCTAssertEqual(try library.files(), files)
        }
    }

    func testSeveralDraftsAtTheSameTime() async throws {
        try await library.openAll()
        try library.change(0.5, 0)
        try library.change(0.6, 1)
        await library.coordinator.newWallpaper()
        try library.change(0.7, 2)
        await manual.advance(2, library.drafts)
        await restart()
        let files = try library.files()
        let ids = try await entries().map(\.id)
        XCTAssertEqual(ids.count, 3)
        let coordinator = library.coordinator!
        try await withThrowingTaskGroup(of: Void.self) { group in
            for id in ids { group.addTask { _ = try await coordinator.restoreDraft(id) } }
            try await group.waitForAll()
        }
        await settle()
        XCTAssertEqual(library.windows.count, 3)
        let open = await coordinator.openDraftIDs()
        XCTAssertEqual(open, Set(ids))
        XCTAssertEqual(try DraftOnDisk.offered(box).compactMap { $0 }.sorted(), [0.5, 0.6, 0.7])
        XCTAssertEqual(try library.files(), files)
        for index in 0..<3 { await save(index) }
        XCTAssertEqual(try box.store().draftIDs(), [])
        XCTAssertEqual(try library.items().count, 3)
    }

    /// The first save ended after its folder was published, but before the library knew it.
    func testFolderOfAnInterruptedFirstSaveIsNoObstacle() async throws {
        await library.coordinator.newWallpaper()
        try library.change(0.5)
        await manual.advance(2, library.drafts)
        let document = library.windows[0].document.project.handle.id
        await restart()
        let left = box.root.appendingPathComponent("Wallpapers/WSS/" + document.uuidString)
        try FileManager.default.createDirectory(at: left, withIntermediateDirectories: false)
        let id = try await onlyEntry().id
        _ = try await library.coordinator.restoreDraft(id)
        XCTAssertNotEqual(library.windows[0].document.project.handle.id, document)
        await save()
        XCTAssertEqual(try library.items().count, 3)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: left.path), [])
    }

    // MARK: Above the limit of a regular save

    func testLargeDraftGoesThroughTheImport() async throws {
        library.coordinator.shutdown()
        await library.coordinator.finishTermination()
        try await fill(limit: 100)
        let (item, content, id) = try await interrupted()
        _ = try await library.store.remove(item, existing: library.items())
        _ = try await library.coordinator.restoreDraft(id)
        let document = library.windows[0].document
        // Also with changes made after the restore.
        try library.change(0.4)
        let edited = try DraftLibrary.content(document)
        XCTAssertNotEqual(edited, content)
        await manual.advance(2, library.drafts)
        let files = try library.files()
        let stages: [WSSSaveAsStage] = [
            .staging, .resourceRead, .preparation, .finalValidation, .libraryCommit,
        ]
        for failing in stages {
            library.publication = { if $0 == failing { throw Interruption() } }
            let saved = await document.save()
            XCTAssertFalse(saved, "\(failing)")
            await settle()
            // The end of a failed save checks the draft again in the usual rhythm.
            await manual.advance(2, library.drafts)
            XCTAssertEqual(try library.files(), files, "\(failing)")
            XCTAssertTrue(document.isUnpublished)
            try await assertOneDraft(id)
            XCTAssertEqual(try DraftOnDisk.offered(box), [0.4])
        }
        XCTAssertEqual(library.messages, stages.count)
        library.publication = nil
        library.firstSaveName = nil
        let cancelled = await document.save()
        XCTAssertFalse(cancelled)
        try await assertOneDraft(id)

        library.firstSaveName = "Large"
        nonisolated(unsafe) var usesImport = false
        library.publication = { if $0 == .libraryCommit { usesImport = true } }
        library.afterSave = { [unowned self] in
            // In the library, but not adopted yet.
            XCTAssertEqual(try DraftOnDisk.offered(box), [0.4])
        }
        let before = document.project.handle.id
        await save()
        XCTAssertTrue(usesImport)
        let new = try XCTUnwrap(library.items().last)
        XCTAssertEqual(new.id, before)
        XCTAssertEqual(new.title, "Large")
        XCTAssertEqual(new.managed?.directory, "WSS/Large")
        XCTAssertEqual(try library.content(of: new), edited)
        XCTAssertEqual(try box.store().draftIDs(), [])
        XCTAssertFalse(document.isDirty)
        // A normal wallpaper from here on.
        library.afterSave = {}
        try library.change(0.2)
        await save()
        XCTAssertEqual(DraftLibrary.opacity(document.state.savedModel), 0.2)
    }

    // MARK: Interface for the recovery window

    func testOffers() async throws {
        let (item, _, id) = try await interrupted()
        let suite = "wupsy-draft-offers-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func offers() -> EditorDraftOffers {
            EditorDraftOffers(
                recovery: library.recovery, editors: library.coordinator, defaults: defaults)
        }
        var model = offers()
        await model.start()
        XCTAssertEqual(model.entries.map(\.id), [id])
        XCTAssertTrue(model.needsAttention)
        XCTAssertEqual(model.waiting, 1)
        // The window did not appear, for example because Wupsy ended before: offered again.
        model = offers()
        await model.start()
        XCTAssertTrue(model.needsAttention)
        let before = try box.contents()
        model.wasShown()
        XCTAssertFalse(model.needsAttention)
        model.later()
        XCTAssertEqual(try box.contents(), before)
        let waiting = await model.entry(forOpening: item.id)
        XCTAssertEqual(waiting?.id, id)
        let other = try await model.entry(forOpening: library.items()[1].id)
        XCTAssertNil(other)

        // Only once by itself.
        await restart()
        model = offers()
        await model.start()
        XCTAssertEqual(model.entries.map(\.id), [id])
        XCTAssertFalse(model.needsAttention)
        _ = try await model.restore(id)
        XCTAssertEqual(model.entries, [])
        XCTAssertEqual(model.busy, [])
        let open = await model.entry(forOpening: item.id)
        XCTAssertNil(open)
        await settle()

        // It ended unexpectedly again.
        await restart()
        model = offers()
        await model.start()
        XCTAssertTrue(model.needsAttention)
        try await model.discard(id)
        XCTAssertEqual(model.entries, [])
        XCTAssertEqual(try box.store().draftIDs(), [])
        await model.start()
        XCTAssertFalse(model.needsAttention)
        XCTAssertNil(defaults.object(forKey: "editorDraftsOffered"))
    }

    func testInterruptedRestoreIsPointedOut() async throws {
        let (_, _, id) = try await interrupted()
        try box.store().open(id).setRestoring(true)
        _ = try await library.recovery.cleanUp()
        var entry = try await onlyEntry()
        XCTAssertTrue(entry.wasInterrupted)
        XCTAssertTrue(entry.canRestore)
        _ = try await library.coordinator.restoreDraft(id)
        await restart()
        entry = try await onlyEntry()
        XCTAssertFalse(entry.wasInterrupted)
        try box.store().open(id).setRestoring(true)
        try await library.recovery.discard(id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: box.folder(id).path))
    }

    /// The first backup of the restored editor may reach the writer before the end of the
    /// restore does.
    func testFirstBackupEndsTheRestore() async throws {
        let (_, _, id) = try await interrupted()
        let claim = try await library.recovery.claim(id)
        let note = box.folder(id).appendingPathComponent("restoring").path
        XCTAssertTrue(FileManager.default.fileExists(atPath: note))
        nonisolated(unsafe) var noted: [Bool] = []
        let hooks = EditorDraftHooks(step: {
            if $0 == .manifestPartlyWritten {
                noted.append(FileManager.default.fileExists(atPath: note))
            }
        })
        let writer = EditorDraftWriter(store: box.store(hooks), appVersion: "1", appBuild: "1")
        try await writer.adopt(claim)
        XCTAssertTrue(FileManager.default.fileExists(atPath: note))
        _ = try await writer.write(
            EditorDraftSnapshot(
                scene: try EditorDraftSandbox.scene([]), title: "T",
                base: .unsaved(document: UUID(), replacing: nil), resources: []))
        XCTAssertEqual(noted, [false])
    }

    /// Names that only differ in spelling meet on most volumes.
    func testSpellingsOfOneNameStayApart() async throws {
        let picture = try WSSImageImportTests().image(width: 10, height: 6)
        let other = try WSSImageImportTests().image(width: 6, height: 10)
        let paths = ["assets/A.png", "assets/a.png", "assets/\u{c4}.png", "assets/\u{e4}.png"]
        let snapshot = EditorDraftSnapshot(
            scene: try EditorDraftSandbox.scene(paths), title: "T",
            base: .unsaved(document: UUID(), replacing: nil),
            resources: try zip(paths, [picture, other, picture, other]).map { path, bytes in
                let project = box.root.appendingPathComponent(UUID().uuidString)
                let file = project.appendingPathComponent(path)
                try FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try bytes.write(to: file)
                return .init(path: path, content: .init(bytes), project: project)
            })
        func write() async throws {
            let writer = EditorDraftWriter(store: box.store(), appVersion: "1", appBuild: "1")
            _ = try await writer.write(snapshot)
        }
        try await write()
        let id = try await onlyEntry().id
        _ = try await library.coordinator.restoreDraft(id)
        let document = library.windows[0].document
        let restored = document.state.workingModel.referencedPaths
        XCTAssertEqual(Set(restored.map { $0.lowercased() }).count, restored.count)
        XCTAssertEqual(
            try Set(
                restored.map {
                    EditorDraftFingerprint(try XCTUnwrap(document.state.resourceCatalog[$0])).sha256
                }
            ).count, 2)
        XCTAssertEqual(restored.count, paths.count)
        await save()
        XCTAssertEqual(try library.items().count, 3)
    }
}
