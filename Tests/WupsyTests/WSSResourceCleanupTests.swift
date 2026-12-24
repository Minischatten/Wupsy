import AppKit
import Darwin
import XCTest

@testable import Wupsy

/// Unused files leave the folder of a saved wallpaper, and nothing that is still needed does.
/// `WUPSY_CLEANUP_TEST_ROOT` moves the library to another volume, which needs a folder name
/// with `cleanup-test`.
@MainActor final class WSSResourceCleanupTests: XCTestCase {
    private var box: EditorDraftSandbox!
    private var manual: ManualDraftClock!
    private var library: DraftLibrary!

    override func setUp() async throws {
        let volume = ProcessInfo.processInfo.environment["WUPSY_CLEANUP_TEST_ROOT"]
        if let volume, !volume.contains("cleanup-test") { throw XCTSkip("unknown test root") }
        box = try EditorDraftSandbox(
            volume.map {
                URL(fileURLWithPath: $0).appendingPathComponent(
                    "editor-draft-tests-" + UUID().uuidString)
            })
        manual = ManualDraftClock()
        library = DraftLibrary(box)
        try await library.fill()
        library.open(clock: manual.clock)
    }
    override func tearDown() async throws {
        library.coordinator.shutdown()
        await library.coordinator.finishTermination()
        library = nil
        box.delete()
    }

    // MARK: Helpers

    private var root: URL { get throws { URL(fileURLWithPath: try library.items()[0].root) } }
    private func file(_ path: String) throws -> URL { try root.appendingPathComponent(path) }
    /// Every regular file with its bytes, except the manifest.
    private func files() throws -> [String: Data] {
        var result: [String: Data] = [:]
        for name in try FileManager.default.subpathsOfDirectory(atPath: root.path)
        where name != "scene.wss.json" {
            var info = stat()
            guard lstat(try file(name).path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
                continue
            }
            result[name] = try Data(contentsOf: file(name))
        }
        return result
    }
    private func manifest() throws -> WSSSceneDocumentV1 {
        try .decode(data: Data(contentsOf: file("scene.wss.json")))
    }
    private func unused() throws -> Set<String> {
        Set(try files().keys).subtracting(try manifest().referencedPaths)
    }
    private func closeEditors() async {
        for window in library.windows {
            window.close()
            await window.document.waitForDraftCleanup()
        }
        library.windows = []
    }
    private func open() async throws -> WSSEditorDocument {
        await closeEditors()
        try await library.coordinator.open(wallpaperID: library.items()[0].id)
        return try XCTUnwrap(library.windows.last).document
    }
    /// A saved wallpaper with a picture, a mask, a field and a region, opened again.
    private func rich(renaming name: ((Int, String) -> String)? = nil) async throws
        -> WSSEditorDocument
    {
        let document = try await open()
        try library.enrich(document)
        try await save(document)
        await closeEditors()
        if let name { try rename(name) }
        return try await open()
    }
    /// Gives the files names as an imported wallpaper can have them.
    private func rename(_ name: (Int, String) -> String) throws {
        let model = try manifest()
        var names: [String: String] = [:]
        for (index, path) in model.referencedPaths.sorted().enumerated() {
            let new = name(index, (path as NSString).pathExtension)
            names[path] = new
            let target = try file(new)
            try FileManager.default.createDirectory(
                at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: file(path), to: target)
        }
        try model.replacingResources(names).encoded().write(to: file("scene.wss.json"))
    }
    private func save(_ document: WSSEditorDocument, line: UInt = #line) async throws {
        let saved = await document.save()
        XCTAssertTrue(saved, line: line)
        XCTAssertFalse(document.isDirty, line: line)
    }
    private func replacePicture(_ document: WSSEditorDocument, width: Int = 14) async throws {
        let image = try WSSImageGeneration(
            bytes: WSSImageImportTests().image(width: width, height: 9), width: width, height: 9)
        try await document.installImage(image, replacing: document.identity.layers[0].id)
    }
    private func replaceAll(_ document: WSSEditorDocument) async throws {
        try library.enrich(document)
        try await replacePicture(document)
    }
    private func undoAll(_ document: WSSEditorDocument) {
        while document.undoManager.canUndo { document.undoManager.undo() }
    }
    private func checkPreview(_ document: WSSEditorDocument, line: UInt = #line) async {
        await document.waitForPreview()
        XCTAssertNil(document.preparationError, line: line)
    }
    private func change(_ document: WSSEditorDocument, _ value: Float) throws {
        try document.setImage(.opacity, value: value, layer: document.identity.layers[0].id)
    }

    private func checkUntouched(_ expected: [String: Data], line: UInt = #line) throws {
        let now = try files()
        for (path, bytes) in expected { XCTAssertEqual(now[path], bytes, path, line: line) }
    }

    // MARK: Undo

    private func checkSequence(_ name: ((Int, String) -> String)?) async throws {
        let document = try await rich(renaming: name)
        let first = try files()
        let old = try manifest().referencedPaths
        XCTAssertEqual(first.count, 4 + 1)
        let content = try DraftLibrary.content(document)
        try await replaceAll(document)
        try await save(document)
        let second = try files()
        XCTAssertEqual(try unused(), [])
        // The second layer of the first state stays in use, everything else is gone.
        XCTAssertEqual(
            old.intersection(second.keys), old.intersection(try manifest().referencedPaths))
        XCTAssertGreaterThanOrEqual(old.subtracting(second.keys).count, 4)

        undoAll(document)
        XCTAssertEqual(try DraftLibrary.content(document), content)
        await checkPreview(document)
        try await save(document)
        XCTAssertEqual(try files(), first)

        while document.undoManager.canRedo { document.undoManager.redo() }
        await checkPreview(document)
        try await save(document)
        XCTAssertEqual(try files(), second)
        undoAll(document)
        try await save(document)
        XCTAssertEqual(try files(), first)

        let again = try await open()
        await checkPreview(again)
        XCTAssertEqual(try DraftLibrary.content(again), content)
        XCTAssertEqual(library.messages, 0)
    }
    func testReplacedFilesLeaveTheFolderAndComeBackByUndo() async throws {
        try await checkSequence(nil)
    }
    func testTheSameWithForeignNamesAndFolders() async throws {
        try await checkSequence { index, suffix in
            index == 0
                ? "Hintergrund ä.\(suffix)"
                : "assets/Teil \(index % 2)/tief/Datei \(index).\(suffix)"
        }
    }
    func testOriginalsDoNotCountTowardTheStagingLimit() async throws {
        let document = try await rich()
        try await replaceAll(document)
        let staged = Set(document.state.sessionAssets.keys)
        try await save(document)
        XCTAssertEqual(Set(document.state.sessionAssets.keys), staged)
        XCTAssertGreaterThanOrEqual(document.state.retained.generations.count, 4)
    }
    func testRevertLayerRemovalAndSaveAsAfterUndo() async throws {
        let document = try await rich()
        let first = try files()
        let content = try DraftLibrary.content(document)
        let removed = document.identity.layers[1].id
        document.selection = .layer(removed)
        try document.deleteLayer(removed)
        try await save(document)
        XCTAssertEqual(try unused(), [])
        XCTAssertEqual(try files().count, first.count - 1)
        try change(document, 0.5)
        document.revert()
        XCTAssertFalse(document.isDirty)
        undoAll(document)
        XCTAssertEqual(try DraftLibrary.content(document), content)
        // Unsaved, so the copy cannot take the file from the folder.
        let copied = await library.coordinator.saveAs(document: document)
        XCTAssertTrue(copied)
        let copy = try XCTUnwrap(library.windows.first { !$0.document.closed }).document
        await checkPreview(copy)
        XCTAssertEqual(try DraftLibrary.content(copy), content)
        XCTAssertEqual(
            try copy.state.workingModel.referencedPaths.map {
                try Data(contentsOf: copy.project.handle.root.appendingPathComponent($0))
            }.map(\.count).sorted(), first.values.map(\.count).sorted())
    }
    func testDraftAfterUndoHoldsTheRemovedFiles() async throws {
        let document = try await rich()
        let content = try DraftLibrary.content(document)
        try await replaceAll(document)
        try await save(document)
        undoAll(document)
        await manual.advance(12, library.drafts)
        await library.settle()
        XCTAssertEqual(library.drafts.map(\.status), [.init(draft: .current, error: nil)])
        await library.restart(clock: manual.clock)
        let entries = try await library.recovery.entries()
        XCTAssertEqual(entries.count, 1)
        _ = try await library.coordinator.restoreDraft(XCTUnwrap(entries.first).id)
        let restored = try XCTUnwrap(library.windows.last).document
        await checkPreview(restored)
        XCTAssertEqual(try DraftLibrary.content(restored), content)
        try await save(restored)
        XCTAssertEqual(try unused(), [])
    }

    // MARK: Files that must stay

    /// The library refuses such a scene, so the cleanup is called directly.
    func testAFileInUseUnderAnotherSpellingStays() async throws {
        let document = try await rich()
        let picture = try XCTUnwrap(document.state.workingModel.layers[0].imageDefinition?.asset)
        let basis = document.state.diskBasis
        await closeEditors()
        let bytes = try Data(contentsOf: file(picture))
        let model = try manifest()
        for umlaut in [false, true] {
            // The same letters as one or as two characters, or in another case.
            let old = umlaut ? "assets/B\u{E4}r.png" : picture
            let new =
                umlaut
                ? "assets/Ba\u{308}r.png"
                : picture.replacingOccurrences(of: "assets/editor-", with: "assets/EDITOR-")
            if umlaut {
                try FileManager.default.moveItem(at: file(picture), to: file(old))
            }
            guard access(try root.path + "/" + new, F_OK) == 0 else {
                throw XCTSkip("volume with exact names")
            }
            let scene = try model.replacingResources([picture: new]).encoded()
            try scene.write(to: file("scene.wss.json"))
            var info = stat()
            XCTAssertEqual(lstat(try file(old).path, &info), 0)
            let request = WSSResourceCleanup.Request(
                candidates: [
                    old: .init(
                        content: WSSContentFingerprint(bytes), inode: UInt64(info.st_ino),
                        generation: nil)
                ], isFinal: true, lock: .reading(try root))
            let result = WSSResourceCleanup.run(
                request, basis: basis.replacingManifest(scene), verify: {})
            XCTAssertEqual(result.removed, [])
            XCTAssertFalse(result.leftoversPending)
            XCTAssertEqual(try Data(contentsOf: file(old)), bytes)
        }
    }
    func testAPictureUsedTwiceStaysUntilItsLastUse() async throws {
        let document = try await open()
        let first = document.identity.layers[0].id
        let picture = try XCTUnwrap(document.state.workingModel.referencedPaths.first)
        document.selection = .layer(first)
        try await document.duplicateLayer(first)
        try await save(document)
        XCTAssertEqual(document.state.workingModel.referencedPaths, [picture])
        try await replacePicture(document)
        try await save(document)
        XCTAssertNotNil(try files()[picture])
        let last = document.identity.layers[1].id
        document.selection = .layer(last)
        try document.deleteLayer(last)
        try await save(document)
        XCTAssertNil(try files()[picture])
        XCTAssertEqual(try unused(), [])
    }
    func testOlderFilesAreRemovedOnlyWithProof() async throws {
        let document = try await rich()
        let manager = FileManager.default
        func name(_ suffix: String) -> String {
            WSSEditorAssetGeneration.newPath(extension: suffix)
        }
        let png = try WSSImageImportTests().image(width: 3, height: 3)
        let old = [name("png"), name("wssregion")]
        try png.write(to: file(old[0]))
        try WSSFlowRegion(width: 8, height: 8, pixels: Data(repeating: 255, count: 64)).encoded()
            .write(to: file(old[1]))
        var kept = [
            "background.png", "assets/background.png", "assets/editor-notes.png",
            "assets/" + String(name("png").dropFirst(7)).uppercased(),
            "assets/deep/" + String(name("png").dropFirst(7)), name("png") + ".bak",
            name("heic"), name("jpg"), name("wssvf"),
        ]
        try manager.createDirectory(at: file("assets/deep"), withIntermediateDirectories: true)
        for path in kept { try png.write(to: file(path)) }
        // Another name for the same file, and a link to one.
        let linked = name("png")
        let hard = "assets/second.png"
        try png.write(to: file(linked))
        XCTAssertEqual(link(try file(linked).path, try file(hard).path), 0)
        kept += [linked, hard]
        let outside = box.root.appendingPathComponent("outside.png")
        try png.write(to: outside)
        let symbolic = name("png")
        try manager.createSymbolicLink(at: file(symbolic), withDestinationURL: outside)
        let folder = name("png")
        try manager.createDirectory(at: file(folder), withIntermediateDirectories: false)

        // Nothing happens without a save.
        try change(document, 0.4)
        XCTAssertNotNil(try files()[old[0]])
        try await save(document)
        XCTAssertEqual(library.lastCleanup?.removed, Set(old))
        let left = try files()
        for path in kept { XCTAssertEqual(left[path], png, path) }
        XCTAssertEqual(try Data(contentsOf: outside), png)
        XCTAssertNoThrow(try manager.destinationOfSymbolicLink(atPath: file(symbolic).path))
        XCTAssertTrue(manager.fileExists(atPath: try file(folder).path))
        _ = try await open()
    }
    func testAReplacedOrLinkedCandidateStays() async throws {
        for hard in [false, true] {
            let document = try await rich()
            let path = try XCTUnwrap(document.state.workingModel.layers[0].imageDefinition?.asset)
            let bytes = try Data(contentsOf: file(path))
            try await replacePicture(document, width: hard ? 21 : 20)
            library.cleanupStep = { [root = try root] in
                guard $0 == .locked else { return }
                let url = root.appendingPathComponent(path)
                if hard {
                    link(url.path, root.appendingPathComponent("own.png").path)
                } else {
                    // The same content, but not the file that was secured.
                    unlink(url.path)
                    try bytes.write(to: url)
                }
            }
            try await save(document)
            library.cleanupStep = nil
            XCTAssertEqual(try files()[path], bytes)
            try? FileManager.default.removeItem(at: file("own.png"))
        }
    }

    // MARK: Failures

    func testAFailedSaveRemovesNothing() async throws {
        let document = try await rich()
        let first = try files()
        try await replaceAll(document)
        library.manifestStep = { if case .replace = $0 { throw WSSImageImportError.storage } }
        let saved = await document.save()
        XCTAssertFalse(saved)
        try checkUntouched(first)
        library.manifestStep = nil
        undoAll(document)
        await checkPreview(document)
        try change(document, 0.3)
        // What the failed save had published goes as well.
        try await save(document)
        XCTAssertEqual(try files(), first)
    }
    func testAFailedCleanupKeepsTheSave() async throws {
        let document = try await rich()
        let first = try files()
        for (index, step) in ["locked", "removal"].enumerated() {
            library.cleanupStep = {
                switch $0 {
                case .locked where step == "locked": throw WSSImageImportError.storage
                case .beforeRemoval where step == "removal": throw WSSImageImportError.storage
                default: break
                }
            }
            index == 0 ? try await replaceAll(document) : try change(document, 0.2)
            try await save(document)
            try checkUntouched(first)
        }
        XCTAssertEqual(library.messages, 0)
        // A file that stayed is recognised again after Undo.
        undoAll(document)
        try await save(document)
        await checkPreview(document)
        library.cleanupStep = nil
        try change(document, 0.1)
        try await save(document)
        XCTAssertEqual(try files(), first)
    }
    func testProtectedFilesStay() async throws {
        let document = try await rich()
        let first = try files()
        let path = try XCTUnwrap(document.state.workingModel.layers[0].imageDefinition?.asset)
        XCTAssertEqual(chflags(try file(path).path, UInt32(UF_IMMUTABLE)), 0)
        defer { if let path = try? file(path).path { chflags(path, 0) } }
        try await replaceAll(document)
        try await save(document)
        XCTAssertEqual(try unused(), [path])
        var info = stat()
        XCTAssertEqual(lstat(try file(path).path, &info), 0)
        XCTAssertEqual(info.st_flags & UInt32(UF_IMMUTABLE), UInt32(UF_IMMUTABLE))
        undoAll(document)
        await checkPreview(document)
        try await save(document)
        XCTAssertEqual(try files(), first)
        XCTAssertEqual(library.messages, 0)
    }
    func testWithoutWriteAccessToTheFolderTheFileStays() async throws {
        let document = try await rich { index, suffix in "assets/original/\(index).\(suffix)" }
        let first = try files()
        let folder = try file("assets/original").path
        try await replaceAll(document)
        XCTAssertEqual(chmod(folder, 0o500), 0)
        defer { chmod(folder, 0o700) }
        try await save(document)
        try checkUntouched(first)
        undoAll(document)
        try await save(document)
        XCTAssertEqual(chmod(folder, 0o700), 0)
        while document.undoManager.canRedo { document.undoManager.redo() }
        try await save(document)
        XCTAssertEqual(try unused(), [])
        XCTAssertEqual(library.messages, 0)
    }

    // MARK: Later attempts

    private func checkUnsecured(_ prepare: (WSSRetainedResources) -> Void) async throws {
        let document = try await rich()
        let first = try files()
        prepare(document.state.retained)
        try await replaceAll(document)
        try await save(document)
        try checkUntouched(first)
        XCTAssertEqual(document.state.retained.generations.count, 0)
        undoAll(document)
        await checkPreview(document)
        try await save(document)
        XCTAssertEqual(try files(), first)
        while document.undoManager.canRedo { document.undoManager.redo() }
        try await save(document)
        XCTAssertGreaterThanOrEqual(document.state.retained.deferredPaths.count, 4)
        await closeEditors()
        XCTAssertEqual(try unused(), [])
        XCTAssertGreaterThanOrEqual(library.lastCleanup?.removed.count ?? 0, 4)
        await checkPreview(try await open())
    }
    func testAboveTheLimitFilesStayUntilTheEditorCloses() async throws {
        try await checkUnsecured { $0.limit = 10 }
    }
    func testWithoutClonesFilesStayUntilTheEditorCloses() async throws {
        try await checkUnsecured {
            $0.clone = { _, _, _ in
                errno = ENOTSUP
                return -1
            }
        }
    }
    func testALaterSaveSecuresWhatTheFirstCouldNot() async throws {
        let document = try await rich()
        let first = try files()
        document.state.retained.limit = 10
        try await replaceAll(document)
        try await save(document)
        document.state.retained.limit = WSSRetainedResources.limit
        try change(document, 0.7)
        try await save(document)
        XCTAssertEqual(try unused(), [])
        undoAll(document)
        await checkPreview(document)
        try await save(document)
        XCTAssertEqual(try files(), first)
    }
    func testClosingTrustsNoOldManifest() async throws {
        for usesTheFiles in [true, false] {
            let document = try await rich()
            let first = try files()
            document.state.retained.limit = 10
            try await replaceAll(document)
            let before = try Data(contentsOf: file("scene.wss.json"))
            try await save(document)
            // Someone else brought the earlier scene back, or saved another one.
            var other = try manifest()
            other.title += " 2"
            try (usesTheFiles ? before : other.encoded()).write(to: file("scene.wss.json"))
            await closeEditors()
            XCTAssertEqual(library.lastCleanup?.removed, [])
            try checkUntouched(first)
            await checkPreview(try await open())
        }
    }

    // MARK: Readers

    func testAReaderPostponesTheCleanup() async throws {
        let document = try await rich()
        try await replaceAll(document)
        var reader = WSSProjectLock.reading(try root)
        XCTAssertNotNil(reader)
        try await save(document)
        XCTAssertGreaterThanOrEqual(try unused().count, 4)
        try change(document, 0.6)
        try await save(document)
        XCTAssertGreaterThanOrEqual(try unused().count, 4)
        reader?.release()
        reader = nil
        await closeEditors()
        XCTAssertEqual(try unused(), [])
    }
    func testWorkFromBeforeTheCleanupStillFindsItsFiles() async throws {
        let document = try await rich()
        let model = document.state.workingModel
        let basis = document.state.diskBasis
        let handle = document.project.handle
        try await replaceAll(document)
        try await save(document)
        // Neither staged files nor a lock, as captured before the save.
        _ = try await WSSEditorPreviewPreparation().prepare(model, basis: basis, handle: handle)
        let path = try XCTUnwrap(model.layers[0].imageDefinition?.asset)
        await closeEditors()
        XCTAssertThrowsError(try WSSNativeAssets(root: handle.root).read(path, limit: 1 << 20))
    }
    /// A save replaces the scene file while others read it: they get the old or the new one.
    func testReadingAFileThatIsBeingReplacedNeverFails() async throws {
        let root = box.root.appendingPathComponent("replaced", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let target = root.appendingPathComponent("scene.wss.json")
        let contents = [Data(repeating: 1, count: 3000), Data(repeating: 2, count: 4000)]
        try contents[0].write(to: target)
        let replacing = Task.detached {
            for index in 1...20_000 {
                let next = root.appendingPathComponent("next")
                try contents[index % 2].write(to: next)
                guard Darwin.rename(next.path, target.path) == 0 else {
                    throw CocoaError(.fileWriteUnknown)
                }
            }
        }
        let reading = Task.detached { () -> (reads: Int, failures: Int) in
            var result = (reads: 0, failures: 0)
            while !Task.isCancelled {
                let bytes = try? WSSAssetIO.read(root: root, path: "scene.wss.json", limit: 5000)
                result.reads += 1
                if bytes.map(contents.contains) != true { result.failures += 1 }
            }
            return result
        }
        let written = await replacing.result
        reading.cancel()
        let result = try await reading.value
        try written.get()
        XCTAssertGreaterThan(result.reads, 1000)
        XCTAssertEqual(result.failures, 0)
    }
    func testLoadingDuringSavesNeverFails() async throws {
        let document = try await rich()
        let item = try library.items()[0]
        let store = library.store
        let loads = Task.detached { () -> Int in
            var count = 0
            while !Task.isCancelled {
                _ = try await WSSStaticPreparation.shared.prepare(store.resolve(item))
                do { _ = try WSSEditorProjectLoader.read(store.resolve(item)) } catch let error
                    as WSSSaveError where error == .externalConflict
                {
                    // Correct: a save replaced the scene while it was being loaded.
                }
                count += 1
            }
            return count
        }
        for width in 30..<50 {
            try await replacePicture(document, width: width)
            try await save(document)
        }
        loads.cancel()
        do {
            let count = try await loads.value
            XCTAssertGreaterThan(count, 0)
        } catch is CancellationError {
        }
        await closeEditors()
        let again = try await open()
        try change(again, 0.9)
        try await save(again)
        XCTAssertEqual(try unused(), [])
    }
    func testBackupAfterACleanupIsComplete() async throws {
        let document = try await rich()
        try await replaceAll(document)
        try await save(document)
        let names = try manifest().referencedPaths
        let plan = try LibraryBackupPlan.analyze(
            storage: box.root.appendingPathComponent("library.json"))
        let prefix = "payloads/" + (try library.items()[0].id.uuidString)
        XCTAssertEqual(
            Set(plan.sources.map(\.path).filter { $0.hasPrefix(prefix) }).count, names.count + 1)
    }
}
