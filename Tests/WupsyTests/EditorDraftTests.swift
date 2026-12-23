import CryptoKit
import Darwin
import XCTest

@testable import Wupsy

/// Synthetic editor states in an isolated folder. Scenes are real, resource files
/// hold random bytes: a draft stores and checks content, it never decodes pictures.
final class EditorDraftSandbox {
    let root: URL
    let project: URL
    var support: URL { root.appendingPathComponent("support") }
    var drafts: URL { support.appendingPathComponent(EditorDraftStore.folderName) }

    init(_ root: URL? = nil) throws {
        self.root =
            root
            ?? FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("editor-draft-tests-" + UUID().uuidString)
        project = self.root.appendingPathComponent("project")
        try FileManager.default.createDirectory(
            at: project.appendingPathComponent("assets"), withIntermediateDirectories: true)
    }
    func delete() { try? FileManager.default.removeItem(at: root) }

    static func random(_ count: Int) -> Data {
        var data = Data(count: count)
        data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, $0.count) }
        return data
    }
    @discardableResult
    func addFile(_ name: String, _ bytes: Data = random(5000)) throws -> WSSContentFingerprint {
        try bytes.write(to: project.appendingPathComponent("assets/" + name))
        return WSSContentFingerprint(bytes)
    }
    static func scene(_ paths: [String], opacity: Double = 1) throws -> WSSSceneDocumentV1 {
        if paths.isEmpty {
            // A real scene without any resource file.
            let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("../../Test-Wallpaper/WSS-Storm-v1/scene.wss.json")
            return try .decode(data: Data(contentsOf: fixture.standardizedFileURL))
        }
        let layers = paths.map { path -> [String: Any] in
            [
                "type": "image", "image": path,
                "transform": [
                    "center": [50, 50], "size": [100, 100], "scale": [1, 1], "rotation": 0,
                ],
                "opacity": opacity, "visible": true, "composition": "sourceOver",
                "effects": [] as [String],
            ]
        }
        return try .decode(
            data: JSONSerialization.data(withJSONObject: [
                "format": "wss-scene", "version": 1, "title": "Draft",
                "canvas": ["width": 100, "height": 100], "background": [0, 0, 0],
                "layers": layers,
            ]))
    }
    /// A state that shows the given project files, read as they are now.
    func snapshot(
        _ names: [String], opacity: Double = 1, title: String = "Entwurf Übersicht",
        base: EditorDraftBase? = nil
    ) throws -> EditorDraftSnapshot {
        let paths = names.map { "assets/" + $0 }
        return EditorDraftSnapshot(
            scene: try Self.scene(paths, opacity: opacity), title: title,
            base: base
                ?? .library(
                    wallpaper: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                    scene: EditorDraftFingerprint(WSSContentFingerprint(Data("scene".utf8))),
                    resources: EditorDraftBase.resourceDigest([:])),
            resources: try paths.map {
                .init(
                    path: $0,
                    content: WSSContentFingerprint(
                        try Data(contentsOf: project.appendingPathComponent($0))),
                    project: project)
            })
    }
    func store(_ hooks: EditorDraftHooks = EditorDraftHooks()) -> EditorDraftStore {
        EditorDraftStore(supportRoot: support, hooks: hooks)
    }
    func folder(_ id: UUID) -> URL { drafts.appendingPathComponent(id.uuidString) }
    /// Every file below the drafts folder with inode, time and content.
    func contents() throws -> [String: String] {
        var result: [String: String] = [:]
        for name in try FileManager.default.subpathsOfDirectory(atPath: drafts.path) {
            var info = stat()
            let path = drafts.appendingPathComponent(name).path
            guard lstat(path, &info) == 0 else { throw EditorDraftIO.failure("lstat") }
            let bytes =
                EditorDraftIO.isRegular(info) ? FileManager.default.contents(atPath: path) : nil
            result[name] =
                "\(info.st_ino) \(info.st_mtimespec.tv_sec).\(info.st_mtimespec.tv_nsec) \(info.st_ctimespec.tv_nsec) "
                + (bytes.map { EditorDraftFingerprint(WSSContentFingerprint($0)).sha256 } ?? "-")
        }
        return result
    }
    /// The valid draft of a folder, with all resources checked.
    func ready(_ id: UUID) throws -> EditorDraftManifest {
        guard case .ready(let manifest) = try store().open(id).state() else {
            throw EditorDraftError.missing
        }
        return manifest
    }
}

final class TestClock: @unchecked Sendable {
    var now: TimeInterval = 1000
}

final class EditorDraftTests: XCTestCase {
    private var box: EditorDraftSandbox!
    private var clock = TestClock()
    override func setUpWithError() throws { box = try EditorDraftSandbox() }
    override func tearDown() { box.delete() }

    private func writer(_ hooks: EditorDraftHooks = EditorDraftHooks()) -> EditorDraftWriter {
        let clock = clock
        return EditorDraftWriter(
            store: box.store(hooks), appVersion: "0.0.1", appBuild: "7", uptime: { clock.now },
            date: { Date(timeIntervalSince1970: clock.now) })
    }
    private func report(_ outcome: EditorDraftWriter.Outcome) throws -> EditorDraftWriteReport {
        guard case .published(let report) = outcome else {
            throw EditorDraftError.invalidRequest("\(outcome)")
        }
        return report
    }
    private func assertThrows(
        _ expected: EditorDraftError, line: UInt = #line, _ body: () async throws -> Void
    ) async {
        do {
            try await body()
            XCTFail("no error", line: line)
        } catch { XCTAssertEqual(error as? EditorDraftError, expected, line: line) }
    }

    // MARK: Format

    func testDraftKeepsSceneInfoAndResources() async throws {
        let a = try box.addFile("a.png")
        let session = try WSSEditorAssetGeneration(
            bytes: EditorDraftSandbox.random(900), width: 30, height: 20)
        let base = EditorDraftBase.unsaved(
            document: UUID(),
            replacing: .init(wallpaper: UUID(), image: EditorDraftFingerprint(a)))
        let snapshot = EditorDraftSnapshot(
            scene: try EditorDraftSandbox.scene(["assets/a.png", session.path]),
            title: "Nächte / 1",
            base: base,
            resources: [
                .init(session), .init(path: "assets/a.png", content: a, project: box.project),
            ])
        let writer = writer()
        _ = try await writer.write(snapshot)
        let id = await writer.draftID
        let first = try XCTUnwrap(id)
        await assertThrows(.inUse) { _ = try self.box.store().open(first) }

        // Released only by the end of the writer.
        var other: EditorDraftWriter? = self.writer()
        _ = try await other?.write(snapshot)
        let second = await other?.draftID
        XCTAssertNotEqual(id, second)
        other = nil
        let folder = try box.store().open(XCTUnwrap(second))
        guard case .ready(let draft) = try folder.state() else { return XCTFail() }
        XCTAssertEqual(draft.scene, snapshot.scene)
        XCTAssertEqual(draft.info.title, "Nächte / 1")
        XCTAssertEqual(draft.info.base, base)
        XCTAssertEqual(draft.info.savedAt, 1000)
        XCTAssertEqual(draft.info.appVersion, "0.0.1")
        let stored = try XCTUnwrap(draft.info.resources.first { $0.path == session.path })
        XCTAssertEqual(stored.generation, .init(kind: .png, width: 30, height: 20))
        XCTAssertEqual(try folder.read(stored), try session.read())
        XCTAssertNil(draft.info.resources.first { $0.path == "assets/a.png" }?.generation)
        // One line of ordinary JSON, private to the user, outside Time Machine.
        let file = box.folder(try XCTUnwrap(second)).appendingPathComponent("draft.json")
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        XCTAssertEqual(json?["version"] as? Int, 1)
        XCTAssertNotNil(json?["scene"] as? [String: Any])
        for url in [box.drafts, box.folder(second!)] {
            var info = stat()
            XCTAssertEqual(lstat(url.path, &info), 0)
            XCTAssertEqual(info.st_mode & 0o777, 0o700)
        }
        XCTAssertEqual(
            try box.drafts.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup,
            true)
    }

    func testEveryDamagedByteIsDetected() throws {
        try box.addFile("a.png")
        let snapshot = try box.snapshot(["a.png"])
        let info = EditorDraftInfo(
            title: "x", base: snapshot.base,
            resources: snapshot.resources.map {
                .init(path: $0.path, content: $0.content, generation: nil)
            }, savedAt: 1, appVersion: "1", appBuild: "1")
        let data = try EditorDraftManifest.encode(scene: snapshot.scene.encoded(), info: info)
        guard case .valid = EditorDraftManifest.read(data) else { return XCTFail() }
        for index in data.indices {
            var changed = data
            changed[index] ^= 1
            switch EditorDraftManifest.read(changed) {
            case .damaged: break
            // The version digit itself: 1 becomes 0, never a later version.
            default: XCTFail("byte \(index)")
            }
        }
        for count in 0..<data.count {
            guard case .damaged = EditorDraftManifest.read(data.prefix(count)) else {
                return XCTFail("length \(count)")
            }
        }
        guard case .damaged = EditorDraftManifest.read(data + Data("\n".utf8)) else {
            return XCTFail()
        }
    }

    func testUnknownFieldsAndForeignResourceListsAreRefused() throws {
        try box.addFile("a.png")
        try box.addFile("b.png")
        let snapshot = try box.snapshot(["a.png"])
        let scene = try snapshot.scene.encoded()
        func info(_ snapshot: EditorDraftSnapshot) -> EditorDraftInfo {
            EditorDraftInfo(
                title: "x", base: snapshot.base,
                resources: snapshot.resources.map {
                    .init(path: $0.path, content: $0.content, generation: nil)
                }, savedAt: 1, appVersion: "1", appBuild: "1")
        }
        // A correct checksum does not make a wrong list valid.
        for names in [[], ["b.png"], ["a.png", "b.png"]] {
            let data = try EditorDraftManifest.encode(scene: scene, info: info(box.snapshot(names)))
            guard case .damaged = EditorDraftManifest.read(data) else {
                return XCTFail("\(names)")
            }
        }
        let encoder = JSONEncoder()
        var object =
            try JSONSerialization.jsonObject(with: encoder.encode(info(snapshot)))
            as! [String: Any]
        func decode() throws -> EditorDraftInfo {
            try JSONDecoder().decode(
                EditorDraftInfo.self, from: JSONSerialization.data(withJSONObject: object))
        }
        XCTAssertNoThrow(try decode())
        object["extra"] = 1
        XCTAssertThrowsError(try decode())
        object["extra"] = nil
        var base = object["base"] as! [String: Any]
        base["kind"] = "later"
        object["base"] = base
        XCTAssertThrowsError(try decode())
        for path in ["../a.png", "/a.png", "a/../b.png", ""] {
            XCTAssertThrowsError(
                try JSONDecoder().decode(
                    EditorDraftInfo.Resource.self,
                    from: JSONSerialization.data(withJSONObject: [
                        "path": path,
                        "content": ["bytes": 1, "sha256": String(repeating: "a", count: 64)],
                    ])), path)
        }
    }

    // MARK: Write load

    func testIdenticalStatesWriteNothing() async throws {
        try box.addFile("a.png")
        let writer = writer()
        _ = try await writer.write(box.snapshot(["a.png"]))
        let before = try box.contents()
        for _ in 0..<50 {
            clock.now += 100
            let outcome = try await writer.write(box.snapshot(["a.png"]))
            XCTAssertEqual(outcome, .unchanged)
        }
        // Not even a time stamp, an inode or a folder entry changed.
        XCTAssertEqual(try box.contents(), before)
        var probed = try box.snapshot(["a.png"])
        probed = EditorDraftSnapshot(
            scene: probed.scene, title: "Neuer Titel", base: probed.base,
            resources: probed.resources)
        _ = try report(await writer.write(probed))
    }

    func testUnchangedResourcesAreWrittenOnce() async throws {
        for name in ["a.png", "b.png", "c.png"] { try box.addFile(name) }
        // The same content under a second path is stored once.
        try box.addFile(
            "twin.png", Data(contentsOf: box.project.appendingPathComponent("assets/a.png")))
        let writer = writer()
        var result = try report(
            await writer.write(box.snapshot(["a.png", "b.png", "twin.png"])))
        XCTAssertEqual([result.newFiles, result.reusedFiles], [2, 0])
        XCTAssertEqual(result.clonedBytes + result.copiedBytes, 10_000)
        let id = await writer.draftID!
        let assets = box.folder(id).appendingPathComponent("assets")
        func files() throws -> [String: String] {
            try box.contents().filter { $0.key.contains("/assets/") }
        }
        let first = try files()
        for step in 1...20 {
            result = try report(
                await writer.write(
                    box.snapshot(["a.png", "b.png", "twin.png"], opacity: Double(step) / 40)))
            XCTAssertEqual([result.newFiles, result.reusedFiles], [0, 2])
            XCTAssertEqual(result.clonedBytes + result.copiedBytes, 0)
        }
        XCTAssertEqual(try files(), first)
        // No history: files the current state does not need are gone.
        _ = try await writer.write(box.snapshot(["b.png", "c.png"]))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: assets.path).count, 2)
        _ = try await writer.write(box.snapshot([]))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: assets.path), [])
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: box.folder(id).path).sorted(),
            ["assets", "draft.json", "lock"])
    }

    func testRepeatedFailuresAreSlowedDown() async throws {
        try box.addFile("a.png")
        var attempts = 0
        var broken = false
        let writer = writer(
            EditorDraftHooks(step: { step in
                guard broken, step == .manifestPartlyWritten else { return }
                attempts += 1
                throw EditorDraftError.storage(step: "test", code: ENOSPC)
            }))
        _ = try await writer.write(box.snapshot(["a.png"]))
        let before = try box.contents()
        broken = true
        // One hour of changes, one request every two seconds.
        for second in stride(from: 0, to: 3600, by: 2) {
            clock.now += 2
            _ = try? await writer.write(box.snapshot(["a.png"], opacity: Double(second) / 4000))
        }
        // 10, 20, 40, 80, 160 seconds, then every 300.
        XCTAssertEqual(attempts, 6 + (3600 - 310) / 300)
        let current = try await writer.write(box.snapshot(["a.png"], opacity: 0.99))
        guard case .postponed = current else { return XCTFail("\(current)") }
        XCTAssertEqual(try box.contents().keys, before.keys)
        // The last chance before closing does not wait, and success resets the delay.
        broken = false
        _ = try report(await writer.write(box.snapshot(["a.png"], opacity: 0.99), urgent: true))
        _ = try report(await writer.write(box.snapshot(["a.png"], opacity: 0.98)))
    }

    func testFailedStatesDoNotPileUp() async throws {
        var broken = false
        let writer = writer(
            EditorDraftHooks(step: {
                if broken, $0 == .manifestFlushed {
                    throw EditorDraftError.storage(step: "test", code: EIO)
                }
            }))
        try box.addFile("a.png")
        _ = try await writer.write(box.snapshot(["a.png"]))
        let id = await writer.draftID!
        broken = true
        for index in 0..<10 {
            try box.addFile("n\(index).png")
            _ = try? await writer.write(box.snapshot(["n\(index).png"]), urgent: true)
            let count = try FileManager.default.contentsOfDirectory(
                atPath: box.folder(id).appendingPathComponent("assets").path
            ).count
            XCTAssertEqual(count, 2)
        }
    }

    // MARK: Integrity of a backup

    func testFailureAtEveryStepKeepsAValidDraft() async throws {
        let steps: [EditorDraftStep] = [
            .resourceCloned, .resourcePartlyCopied, .resourceVerified, .resourcePublished,
            .manifestPartlyWritten, .manifestFlushed, .manifestPublished, .backupFinished,
        ]
        for clones in [true, false] {
            for failing in steps {
                box.delete()
                box = try EditorDraftSandbox()
                for name in ["a.png", "b.png", "c.png"] { try box.addFile(name) }
                var armed = false
                var reached = false
                var writer: EditorDraftWriter? = writer(
                    EditorDraftHooks(
                        step: { step in
                            guard armed, step == failing else { return }
                            reached = true
                            throw EditorDraftError.storage(step: "test", code: EIO)
                        }, allowsClones: clones))
                let old = try box.snapshot(["a.png", "b.png"])
                let new = try box.snapshot(["b.png", "c.png"])
                _ = try await writer!.write(old)
                let id = await writer!.draftID!
                armed = true
                do {
                    _ = try await writer!.write(new)
                    XCTAssertFalse(reached, "\(failing)")
                } catch { XCTAssertTrue(reached, "\(failing)") }
                writer = nil
                let committed = !reached || [.manifestPublished, .backupFinished].contains(failing)
                XCTAssertEqual(
                    try box.ready(id).scene, committed ? new.scene : old.scene,
                    "\(failing) clones \(clones)")
                XCTAssertFalse(
                    try FileManager.default.subpathsOfDirectory(atPath: box.drafts.path).contains {
                        $0.contains("tmp-")
                    }, "\(failing)")
            }
        }
    }

    func testChangedOrMissingSourceNeverReachesTheDraft() async throws {
        try box.addFile("a.png")
        try box.addFile("b.png")
        let writer = writer()
        _ = try await writer.write(box.snapshot(["a.png"]))
        let before = try box.contents()
        let next = try box.snapshot(["a.png", "b.png"])
        let file = box.project.appendingPathComponent("assets/b.png")
        // Same size, other bytes: only the content check can tell.
        try EditorDraftSandbox.random(5000).write(to: file)
        await assertThrows(.sourceChanged(path: "assets/b.png")) {
            _ = try await writer.write(next, urgent: true)
        }
        try Data("short".utf8).write(to: file)
        await assertThrows(.sourceChanged(path: "assets/b.png")) {
            _ = try await writer.write(next, urgent: true)
        }
        try FileManager.default.removeItem(at: file)
        await assertThrows(.sourceUnavailable(path: "assets/b.png")) {
            _ = try await writer.write(next, urgent: true)
        }
        try FileManager.default.createSymbolicLink(
            at: file, withDestinationURL: box.project.appendingPathComponent("assets/a.png"))
        await assertThrows(.sourceUnavailable(path: "assets/b.png")) {
            _ = try await writer.write(next, urgent: true)
        }
        XCTAssertEqual(
            Set(try box.contents().filter { !$0.key.hasSuffix("assets") }.map(\.value)),
            Set(before.filter { !$0.key.hasSuffix("assets") }.map(\.value)))
    }

    func testRefusedWritesKeepTheDraft() async throws {
        for name in ["a.png", "b.png"] { try box.addFile(name) }
        let writer = writer()
        _ = try await writer.write(box.snapshot(["a.png"]))
        let id = await writer.draftID!
        let folder = box.folder(id)
        let before = try box.contents().mapValues { $0.split(separator: " ").last }
        for name in ["assets", ""] {
            let path = folder.appendingPathComponent(name).path
            XCTAssertEqual(chmod(path, 0o500), 0)
            do {
                _ = try await writer.write(box.snapshot(["b.png"]), urgent: true)
                XCTFail(name)
            } catch {
                guard case .storage(_, EACCES)? = error as? EditorDraftError else {
                    XCTFail("\(error)")
                    continue
                }
            }
            XCTAssertEqual(chmod(path, 0o700), 0)
        }
        _ = try report(await writer.write(box.snapshot(["a.png"], opacity: 0.5), urgent: true))
        XCTAssertEqual(Set(try box.contents().keys), Set(before.keys))
    }

    func testDraftIsIndependentOfItsSources() async throws {
        for clones in [true, false] {
            box.delete()
            box = try EditorDraftSandbox()
            try box.addFile("a.png", EditorDraftSandbox.random(3_000_000))
            let file = box.project.appendingPathComponent("assets/a.png")
            // A protected original must not make the draft impossible to delete.
            XCTAssertEqual(chflags(file.path, UInt32(UF_IMMUTABLE)), 0)
            let original = try Data(contentsOf: file)
            var writer: EditorDraftWriter? = writer(EditorDraftHooks(allowsClones: clones))
            let result = try report(await writer!.write(box.snapshot(["a.png"])))
            XCTAssertEqual(result.copiedBytes, clones ? 0 : 3_000_000)
            XCTAssertEqual(result.clonedBytes, clones ? 3_000_000 : 0)
            let id = await writer!.draftID!
            writer = nil
            XCTAssertEqual(chflags(file.path, 0), 0)
            let handle = try FileHandle(forWritingTo: file)
            try handle.write(contentsOf: Data(count: 100))
            try handle.close()
            try FileManager.default.removeItem(at: file)
            let folder = try box.store().open(id)
            guard case .ready(let draft) = try folder.state() else { return XCTFail() }
            XCTAssertEqual(try folder.read(draft.info.resources[0]), original)
            XCTAssertEqual(try folder.remove(), .removed)
        }
    }

    func testDamageInAnOpenDraftIsRepaired() async throws {
        try box.addFile("a.png")
        let writer = writer()
        let snapshot = try box.snapshot(["a.png"])
        _ = try await writer.write(snapshot)
        let id = await writer.draftID!
        let folder = box.folder(id)
        let name = snapshot.resources[0].content.sha256
        try FileManager.default.removeItem(at: folder.appendingPathComponent("assets/" + name))
        var result = try report(await writer.write(snapshot))
        XCTAssertEqual(result.newFiles, 1)
        try FileManager.default.removeItem(at: folder.appendingPathComponent("draft.json"))
        result = try report(await writer.write(snapshot))
        XCTAssertEqual(result.newFiles, 0)
        // A folder that was moved away is given up, and the next backup starts anew.
        let moved = box.root.appendingPathComponent("moved")
        try FileManager.default.moveItem(at: folder, to: moved)
        await assertThrows(.ownershipLost) { _ = try await writer.write(snapshot) }
        clock.now += 20
        _ = try report(await writer.write(snapshot))
        let next = await writer.draftID
        XCTAssertNotEqual(next, id)
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: moved.appendingPathComponent("draft.json").path))
        // The same while discarding: nothing outside the drafts folder is deleted.
        let away = box.root.appendingPathComponent("away")
        try FileManager.default.moveItem(at: box.folder(try XCTUnwrap(next)), to: away)
        await assertThrows(.ownershipLost) { try await writer.remove() }
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: away.appendingPathComponent("draft.json").path))
        let removal = try await writer.remove()
        XCTAssertEqual(removal, .removed)
    }

    func testLimitsAndInvalidStates() async throws {
        try box.addFile("a.png")
        let writer = writer()
        let good = try box.snapshot(["a.png"])
        await assertThrows(.invalidRequest("resource list does not match the scene")) {
            _ = try await writer.write(
                EditorDraftSnapshot(
                    scene: good.scene, title: "", base: good.base, resources: []), urgent: true)
        }
        // Nothing is created for a state that cannot be stored.
        XCTAssertFalse(FileManager.default.fileExists(atPath: box.drafts.path))
        let huge = EditorDraftInfo(
            title: "", base: good.base,
            resources: [
                .init(
                    path: "assets/a.png",
                    content: .init(
                        bytes: EditorDraftManifest.resourceLimit + 1,
                        digest: SHA256.hash(data: Data())),
                    generation: nil)
            ], savedAt: 0, appVersion: "", appBuild: "")
        XCTAssertThrowsError(try huge.validate(for: good.scene)) {
            XCTAssertEqual($0 as? EditorDraftError, .limit)
        }
    }

    // MARK: Unreadable drafts

    private func closedDraft(_ names: [String] = ["a.png"]) async throws -> UUID {
        for name in names { try box.addFile(name) }
        let writer = writer()
        _ = try await writer.write(box.snapshot(names))
        return await writer.draftID!
    }

    func testDamagedDraftsAreReportedAndKept() async throws {
        enum Case: CaseIterable {
            case garbage, empty, oversized, link, directory, missing, changed, resized,
                resourceLink, noAssets, assetsLink
        }
        for kind in Case.allCases {
            box.delete()
            box = try EditorDraftSandbox()
            let id = try await closedDraft()
            let manifest = box.folder(id).appendingPathComponent("draft.json")
            let assets = box.folder(id).appendingPathComponent("assets")
            let file = assets.appendingPathComponent(
                try box.ready(id).info.resources[0].content.sha256)
            let files = FileManager.default
            let copy = box.root.appendingPathComponent("elsewhere")
            var expected: EditorDraftDamage?
            switch kind {
            case .garbage: try Data("garbage".utf8).write(to: manifest)
            case .empty: try Data().write(to: manifest)
            case .oversized: XCTAssertEqual(truncate(manifest.path, 100_000_000), 0)
            case .link:
                try files.moveItem(at: manifest, to: copy)
                try files.createSymbolicLink(at: manifest, withDestinationURL: copy)
            case .directory:
                try files.removeItem(at: manifest)
                try files.createDirectory(at: manifest, withIntermediateDirectories: false)
            case .missing:
                try files.removeItem(at: file)
                expected = .missingResource(path: "assets/a.png")
            case .changed:
                XCTAssertEqual(chmod(file.path, 0o600), 0)
                let handle = try FileHandle(forUpdating: file)
                let byte = try XCTUnwrap(handle.read(upToCount: 1))[0]
                try handle.seek(toOffset: 0)
                try handle.write(contentsOf: Data([byte ^ 1]))
                try handle.close()
                expected = .changedResource(path: "assets/a.png")
            case .resized:
                XCTAssertEqual(chmod(file.path, 0o600), 0)
                XCTAssertEqual(truncate(file.path, 10), 0)
                expected = .changedResource(path: "assets/a.png")
            case .resourceLink:
                try files.moveItem(at: file, to: copy)
                try files.createSymbolicLink(at: file, withDestinationURL: copy)
                expected = .changedResource(path: "assets/a.png")
            case .noAssets:
                try files.removeItem(at: assets)
                expected = .missingResource(path: "assets/a.png")
            case .assetsLink:
                try files.moveItem(at: assets, to: copy)
                try files.createSymbolicLink(at: assets, withDestinationURL: copy)
                expected = .changedResource(path: "assets/a.png")
            }
            let before = try box.contents()
            guard case .damaged(let damage) = try box.store().open(id).state() else {
                return XCTFail("\(kind)")
            }
            if let expected { XCTAssertEqual(damage, expected, "\(kind)") }
            XCTAssertEqual(try box.store().removeLeftovers(), [])
            XCTAssertEqual(try box.contents(), before, "\(kind)")
            // The user can still discard it; what a link points to stays.
            _ = try box.store().open(id).remove()
            XCTAssertFalse(files.fileExists(atPath: manifest.path), "\(kind)")
            if [.link, .resourceLink, .assetsLink].contains(kind) {
                XCTAssertTrue(files.fileExists(atPath: copy.path), "\(kind)")
            }
        }
    }

    func testLaterFormatIsKept() async throws {
        let id = try await closedDraft()
        let manifest = box.folder(id).appendingPathComponent("draft.json")
        let head = #"{"format":"wupsy-editor-draft","version":12,"other":true}"#
        for size in [head.utf8.count, 50_000_000] {
            try Data(head.utf8).write(to: manifest)
            XCTAssertEqual(truncate(manifest.path, off_t(size)), 0)
            guard case .newerFormat(12) = try box.store().open(id).state() else { return XCTFail() }
            XCTAssertEqual(try box.store().removeLeftovers(), [])
            XCTAssertTrue(FileManager.default.fileExists(atPath: manifest.path))
        }
        for text in [
            #"{"format":"wupsy-editor-draft","version":0,"#,
            #"{"format":"wupsy-editor-draft","version":2"#,
            #"{"format":"wupsy-editor-draft","version":99999999999999999999,"#,
            #"{"format":"other","version":2,"#,
        ] {
            guard case .damaged = EditorDraftManifest.read(Data(text.utf8)) else {
                return XCTFail(text)
            }
        }
    }

    // MARK: Discarding and cleaning up

    func testDiscardIsRecordedAndCanBeWithdrawn() async throws {
        try box.addFile("a.png")
        var writer: EditorDraftWriter? = writer()
        let snapshot = try box.snapshot(["a.png"])
        // Before the first backup there is nothing to record, but backups stop too.
        try await writer!.discard()
        var outcome = try await writer!.write(snapshot, urgent: true)
        XCTAssertEqual(outcome, .discarded)
        XCTAssertFalse(FileManager.default.fileExists(atPath: box.drafts.path))
        try await writer!.withdrawDiscard()
        _ = try report(await writer!.write(snapshot))
        let id = await writer!.draftID!
        try await writer!.discard()
        outcome = try await writer!.write(box.snapshot(["a.png"], opacity: 0.5), urgent: true)
        XCTAssertEqual(outcome, .discarded)
        try await writer!.withdrawDiscard()
        outcome = try await writer!.write(snapshot)
        XCTAssertEqual(outcome, .unchanged)
        // The process ends between the answer and the removal.
        try await writer!.discard()
        writer = nil
        guard case .discarded = try box.store().open(id).state() else { return XCTFail() }
        XCTAssertEqual(try box.store().removeLeftovers(), [id])
        XCTAssertEqual(try box.store().draftIDs(), [])
    }

    func testDiscardOnAFullVolume() async throws {
        try box.addFile("a.png")
        var writer: EditorDraftWriter? = writer(EditorDraftHooks(refusesDiscardRename: true))
        let snapshot = try box.snapshot(["a.png"])
        _ = try await writer!.write(snapshot)
        let id = await writer!.draftID!
        try await writer!.discard()
        // Withdrawn: the same state is written again, its files are still there.
        try await writer!.withdrawDiscard()
        let result = try report(await writer!.write(snapshot))
        XCTAssertEqual([result.newFiles, result.reusedFiles], [0, 1])
        try await writer!.discard()
        writer = nil
        XCTAssertEqual(try box.store().removeLeftovers(), [id])
        XCTAssertEqual(try box.contents(), [:])
    }

    func testRemovalAndTheNextDraft() async throws {
        try box.addFile("a.png")
        let writer = writer()
        _ = try await writer.write(box.snapshot(["a.png"]))
        let id = await writer.draftID
        let removal = try await writer.remove()
        XCTAssertEqual(removal, .removed)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: box.drafts.path), [])
        _ = try report(await writer.write(box.snapshot(["a.png"])))
        let next = await writer.draftID
        XCTAssertNotEqual(id, next)
    }

    func testForeignFilesSurviveEveryCleanup() async throws {
        let id = try await closedDraft()
        let files = FileManager.default
        let folder = box.folder(id)
        let target = box.root.appendingPathComponent("target")
        try files.createDirectory(at: target, withIntermediateDirectories: true)
        try Data("keep".utf8).write(to: target.appendingPathComponent("file"))
        try Data("note".utf8).write(to: folder.appendingPathComponent("note.txt"))
        try Data("x".utf8).write(to: folder.appendingPathComponent("assets/picture.png"))
        try Data("finder".utf8).write(to: folder.appendingPathComponent(".DS_Store"))
        let link = String(repeating: "a", count: 64)
        try files.createSymbolicLink(
            at: folder.appendingPathComponent("assets/" + link),
            withDestinationURL: target.appendingPathComponent("file"))
        // Outside the draft folders nothing is touched, whatever it is called.
        try Data("x".utf8).write(to: box.drafts.appendingPathComponent("draft.json"))
        try files.createDirectory(
            at: box.drafts.appendingPathComponent("Mein Ordner"), withIntermediateDirectories: true)
        try files.createSymbolicLink(
            at: box.drafts.appendingPathComponent(UUID().uuidString), withDestinationURL: target)
        XCTAssertEqual(try box.store().draftIDs(), [id])

        XCTAssertEqual(try box.store().open(id).remove(), .foreignFilesLeft)
        XCTAssertEqual(
            try files.subpathsOfDirectory(atPath: folder.path).sorted(),
            ["assets", "assets/" + link, "assets/picture.png", "note.txt"])
        XCTAssertEqual(
            try files.contentsOfDirectory(atPath: target.path), ["file"])
        // A purely foreign folder is not even locked.
        try files.removeItem(at: folder.appendingPathComponent("assets"))
        let before = try box.contents()
        XCTAssertEqual(try box.store().removeLeftovers(), [])
        XCTAssertEqual(try box.contents(), before)
    }

    func testLeftoversOfInterruptedBackups() async throws {
        let id = try await closedDraft()
        let folder = box.folder(id)
        let temporary = EditorDraftFolder.temporaryPrefix + UUID().uuidString
        for name in [
            temporary, "assets/" + temporary, "assets/" + String(repeating: "b", count: 64),
        ] { try Data("x".utf8).write(to: folder.appendingPathComponent(name)) }
        try Data("x".utf8).write(to: folder.appendingPathComponent("tmp-note"))
        let draft = try Data(contentsOf: folder.appendingPathComponent("draft.json"))
        // Folders without a draft: empty, only locked, half filled.
        let empty = UUID()
        let locked = UUID()
        let half = UUID()
        for id in [empty, locked, half] {
            try FileManager.default.createDirectory(
                at: box.folder(id), withIntermediateDirectories: false)
        }
        try Data().write(to: box.folder(locked).appendingPathComponent("lock"))
        try Data("{".utf8).write(to: box.folder(half).appendingPathComponent(temporary))
        XCTAssertEqual(Set(try box.store().removeLeftovers()), [empty, locked, half])
        XCTAssertEqual(try box.store().draftIDs(), [id])
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(),
            ["assets", "draft.json", "lock", "tmp-note"])
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(
                atPath: folder.appendingPathComponent("assets").path
            ).count, 1)
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("draft.json")), draft)
        // Nothing left to do: a second run changes nothing.
        let before = try box.contents()
        XCTAssertEqual(try box.store().removeLeftovers(), [])
        XCTAssertEqual(try box.contents(), before)
    }

    func testReadingNeedsNoDraftFolder() throws {
        XCTAssertEqual(try box.store().draftIDs(), [])
        XCTAssertEqual(try box.store().removeLeftovers(), [])
        XCTAssertThrowsError(try box.store().open(UUID())) {
            XCTAssertEqual($0 as? EditorDraftError, .missing)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: box.support.path))
    }

    func testLinkInPlaceOfTheDraftsFolderIsRefused() async throws {
        let target = box.root.appendingPathComponent("target")
        for url in [target, box.support] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        try FileManager.default.createSymbolicLink(at: box.drafts, withDestinationURL: target)
        try box.addFile("a.png")
        let writer = writer()
        do {
            _ = try await writer.write(box.snapshot(["a.png"]))
            XCTFail()
        } catch {}
        XCTAssertThrowsError(try box.store().draftIDs())
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: target.path), [])
    }
}
