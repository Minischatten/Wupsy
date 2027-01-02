import Darwin
import XCTest

@testable import Wupsy

/// What the recovery decides about leftovers, above all when it must keep them.
@MainActor final class WallpaperOperationRecoveryTests: XCTestCase {
    private struct Stop: Error {}
    private typealias Reason = WallpaperOperationRecovery.Reason
    private var fixture: OperationFixture!
    private let files = FileManager.default
    /// After every folder of this test, as if the Mac had been restarted since.
    private var restarted: Date { Date(timeIntervalSinceNow: 7200) }

    override func setUp() async throws {
        fixture = OperationFixture()
        try await fixture.fill()
    }
    override func tearDown() async throws { fixture.delete() }

    // MARK: Helpers

    /// Interrupts without any cleanup: the error handling fails at its first step as well.
    private func interrupt(
        _ step: WallpaperOperation.Step, _ body: (ManagedWallpaperStore) async throws -> Void
    ) async {
        nonisolated(unsafe) var stopped = false
        let hook: @Sendable (WallpaperOperation.Step) throws -> Void = {
            if $0 == step { stopped = true }
            if stopped { throw Stop() }
        }
        await WallpaperOperation.$hook.withValue(hook) { try? await body(fixture.store) }
        XCTAssertTrue(stopped)
    }
    /// The state after an abort between publication and library entry, built by hand.
    @discardableResult
    private func published(_ name: String = "WSS/Draft 2") throws -> URL {
        let operation = try WallpaperOperation.begin(
            .importing, wallpaper: UUID(), target: name, below: fixture.wallpapers)
        try files.copyItem(at: fixture.scene, to: operation.payload)
        try operation.recordContent(target: name)
        XCTAssertTrue(try operation.publish())
        return operation.url
    }
    /// The state after an abort between setting aside and library change.
    @discardableResult
    private func taken(_ index: Int = 0) throws -> (url: URL, item: Wallpaper) {
        let item = try fixture.store.load()[index]
        var info = stat()
        XCTAssertEqual(lstat(item.root, &info), 0)
        let operation = try WallpaperOperation.begin(
            .removing, wallpaper: item.id, target: item.managed!.directory,
            below: fixture.wallpapers, content: .init(folder: .init(info), files: nil))
        try operation.take()
        return (operation.url, item)
    }
    private func state() throws -> [String: Data] {
        try OperationFixture.contents(fixture.root).filter { !$0.key.hasPrefix(".restore") }
    }
    /// Everything stays exactly as it is, for this reason, however often it is tried.
    private func assertKept(
        _ reason: WallpaperOperationRecovery.Reason, _ name: String = "",
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let before = try state()
        for _ in 0..<2 {
            let report = fixture.recover(systemStart: restarted)
            XCTAssertEqual(
                Set(report.later.kept.values), [reason], name, file: file, line: line)
            XCTAssertEqual(
                report.start.restored + report.start.finished + report.later.finished, [], name,
                file: file, line: line)
            XCTAssertEqual(try state(), before, name, file: file, line: line)
        }
    }
    private func write(_ text: String, _ url: URL) throws { try Data(text.utf8).write(to: url) }
    private var library: URL { fixture.root.appendingPathComponent("library.json") }

    // MARK: The library decides

    func testNothingHappensWithoutAReadableLibrary() async throws {
        let bytes = try Data(contentsOf: library)
        try published()
        try taken()
        for damage in ["{", "[]x", ""] {
            try write(damage, library)
            try assertKept(.unreadableLibrary, damage)
        }
        try files.removeItem(at: library)
        try assertKept(.unreadableLibrary, "missing")
        try files.createSymbolicLink(
            at: library, withDestinationURL: fixture.root.appendingPathComponent("other"))
        try bytes.write(to: fixture.root.appendingPathComponent("other"))
        try assertKept(.unreadableLibrary, "link")
        try files.removeItem(at: library)
        // Readable again, so both are finished.
        try bytes.write(to: library)
        let report = fixture.recover()
        XCTAssertEqual(report.start.restored, ["WSS/Draft"])
        XCTAssertEqual(try fixture.folders(), try fixture.directories())
        XCTAssertEqual(try fixture.leftovers(), [])
    }

    func testAnEntryOfAnotherWallpaperKeepsThePublishedFolder() async throws {
        try published()
        var items = try fixture.store.load()
        var other = items[0]
        other.id = UUID()
        other.managed = .init(directory: "WSS/Draft 2", entry: "scene.wss.json")
        items.append(other)
        try JSONEncoder().encode(items).write(to: library)
        try assertKept(.contradiction)
        // The volume treats this as the same name.
        items[2].managed = .init(directory: "WSS/DRAFT 2", entry: "scene.wss.json")
        try JSONEncoder().encode(items).write(to: library)
        try assertKept(.contradiction)
    }

    func testAnInterruptedReplacementKeepsTheOldPicture() async throws {
        let item = try fixture.store.load()[0]
        let before = try fixture.listed()
        let target = "WSS/" + UUID().uuidString
        var operation: WallpaperOperation? = try .begin(
            .replacing, wallpaper: item.id, target: target, below: fixture.wallpapers)
        try files.copyItem(at: fixture.scene, to: operation!.payload)
        try operation!.recordContent(target: target)
        XCTAssertTrue(try operation!.publish())
        XCTAssertEqual(fixture.recover().later.kept.map(\.value), [.running])
        XCTAssertNotNil(operation)
        operation = nil
        XCTAssertEqual(fixture.recover().later.finished.count, 1)
        XCTAssertEqual(try fixture.listed(), before)
        XCTAssertEqual(try fixture.folders(), try fixture.directories())
    }

    // MARK: The only copy

    func testAnInterruptedRemovalIsUndoneBeforeTheRuntimeStarts() async throws {
        let before = try fixture.listed()
        let aside = try taken()
        XCTAssertFalse(files.fileExists(atPath: aside.item.path))
        var constructed = false
        try WupsyStartup.run(context: fixture.context) {
            XCTAssertEqual(try? fixture.listed(), before)
            XCTAssertTrue(files.fileExists(atPath: aside.item.path))
            constructed = true
        }
        XCTAssertTrue(constructed)
        XCTAssertEqual(try fixture.leftovers(), [])
    }

    func testAnOccupiedPlaceIsNeverReplaced() async throws {
        let aside = try taken()
        let place = URL(fileURLWithPath: aside.item.root)
        try files.createDirectory(at: place, withIntermediateDirectories: false)
        try assertKept(.occupied, "empty folder")
        try files.removeItem(at: place)
        try write("foreign", place)
        try assertKept(.occupied, "file")
        try files.removeItem(at: place)
        XCTAssertEqual(fixture.recover().start.restored, ["WSS/Draft"])
        XCTAssertTrue(files.fileExists(atPath: aside.item.path))
    }

    func testAnotherFolderInTheRecordIsNotTheRemovedWallpaper() async throws {
        let aside = try taken()
        let payload = aside.url.appendingPathComponent("payload")
        let kept = fixture.root.appendingPathComponent("kept")
        try files.moveItem(at: payload, to: kept)
        try files.copyItem(at: kept, to: payload)
        try assertKept(.unproven)
        var items = try fixture.store.load()
        items.removeAll { $0.id == aside.item.id }
        try JSONEncoder().encode(items).write(to: library)
        // Without the entry it would be deleted, and that needs the same proof.
        try assertKept(.unproven)
    }

    func testFailuresDuringARemovalLeaveTheWallpaper() async throws {
        let before = try fixture.listed()
        let item = try fixture.store.load()[0]
        for step in [WallpaperOperation.Step.recordPublished, .recordWritten, .lockCreated] {
            await interrupt(step) { _ = try await $0.remove(item, existing: []) }
            fixture.recover(systemStart: restarted)
            XCTAssertEqual(try fixture.listed(), before, "\(step)")
            XCTAssertEqual(try fixture.leftovers(), [], "\(step)")
        }
        // The library cannot be written: the wallpaper returns at once.
        chmod(fixture.root.path, 0o500)
        defer { chmod(fixture.root.path, 0o755) }
        do {
            _ = try await fixture.store.remove(item, existing: [])
            XCTFail("written")
        } catch {}
        XCTAssertEqual(try fixture.listed(), before)
        XCTAssertEqual(try fixture.leftovers(), [])
    }

    // MARK: Proof of ownership

    func testAChangedPublishedFolderStays() async throws {
        try published()
        let folder = fixture.wallpapers.appendingPathComponent("WSS/Draft 2")
        let added = folder.appendingPathComponent("assets/mine.txt")
        try write("mine", added)
        try assertKept(.unproven, "added")
        try files.removeItem(at: added)
        let picture = folder.appendingPathComponent("assets/a.png")
        let original = try Data(contentsOf: picture)
        try files.removeItem(at: picture)
        try assertKept(.unproven, "taken away")
        try original.write(to: picture)
        try assertKept(.unproven, "replaced by the same content")
    }
    func testFinderFilesAreNoChange() async throws {
        let url = try published()
        for folder in [
            url, fixture.wallpapers.appendingPathComponent("WSS/Draft 2"),
            fixture.wallpapers.appendingPathComponent("WSS/Draft 2/assets"),
        ] {
            try write("finder", folder.appendingPathComponent(".DS_Store"))
        }
        XCTAssertEqual(fixture.recover().later.finished, [url.lastPathComponent])
        XCTAssertEqual(try fixture.folders(), try fixture.directories())
        XCTAssertEqual(try fixture.leftovers(), [])
    }
    func testAnotherFolderAtTheTargetStays() async throws {
        try published()
        let folder = fixture.wallpapers.appendingPathComponent("WSS/Draft 2")
        let moved = fixture.root.appendingPathComponent("moved")
        try files.moveItem(at: folder, to: moved)
        try files.copyItem(at: moved, to: folder)
        let before = try OperationFixture.contents(folder)
        XCTAssertEqual(fixture.recover().later.finished.count, 1)
        XCTAssertEqual(try OperationFixture.contents(folder), before)
        XCTAssertEqual(try OperationFixture.contents(moved), before)
    }

    func testDamagedAndForeignRecordsStay() async throws {
        let url = try published()
        let record = url.appendingPathComponent("operation.json")
        let original = try Data(contentsOf: record)
        let text = String(decoding: original, as: UTF8.self)
        let outside = fixture.root.appendingPathComponent("outside.json")
        try original.write(to: outside)

        for (old, new) in [
            ("\"version\":1", "\"version\":2"), ("wupsy-wallpaper", "other"),
            ("importing", "removing"), ("importing", "saving"), ("importing", "unknown"),
            ("Draft 2", "../Draft"), ("WSS\\/", "Other\\/"), ("WSS\\/Draft 2", "WSS\\/.hidden"),
        ] {
            XCTAssertTrue(text.contains(old), old)
            try write(text.replacingOccurrences(of: old, with: new), record)
            try assertKept(.unproven, new)
        }
        for damage in ["", String(text.dropLast(10)), String(repeating: " ", count: 70_000) + text]
        {
            try write(damage, record)
            try assertKept(.unproven, "damaged")
        }
        try files.removeItem(at: record)
        try files.createSymbolicLink(at: record, withDestinationURL: outside)
        try assertKept(.unproven, "link")
        try files.removeItem(at: record)
        try files.linkItem(at: outside, to: record)
        try assertKept(.unproven, "hard link")
        try files.removeItem(at: record)
        try original.write(to: record)
        // A file of someone else in the record.
        let foreign = url.appendingPathComponent("note.txt")
        try write("mine", foreign)
        try assertKept(.unproven, "foreign")
        try files.removeItem(at: foreign)
        // The same record in another folder.
        let copy = url.deletingLastPathComponent().appendingPathComponent(
            ".import-" + UUID().uuidString)
        try files.copyItem(at: url, to: copy)
        let report = fixture.recover().later
        XCTAssertEqual(report.kept, [copy.lastPathComponent: .unproven])
        XCTAssertEqual(report.finished, [url.lastPathComponent])
    }

    func testLinksAreNeverFollowed() async throws {
        let outside = fixture.root.appendingPathComponent("outside")
        try files.copyItem(at: fixture.scene, to: outside)
        let before = try OperationFixture.contents(outside)
        // In the place of a whole leftover.
        try files.createSymbolicLink(
            at: fixture.wallpapers.appendingPathComponent(".import-" + UUID().uuidString),
            withDestinationURL: outside)
        XCTAssertEqual(fixture.recover(systemStart: restarted).later, .init())
        // Inside an unfinished copy: only the link goes.
        let operation = try WallpaperOperation.begin(
            .importing, wallpaper: UUID(), target: "WSS/Link", below: fixture.wallpapers)
        try files.createDirectory(at: operation.payload, withIntermediateDirectories: false)
        try files.createSymbolicLink(
            at: operation.payload.appendingPathComponent("link"), withDestinationURL: outside)
        try files.linkItem(
            at: outside.appendingPathComponent("scene.wss.json"),
            to: operation.payload.appendingPathComponent("hard"))
        try operation.dispose()
        XCTAssertEqual(try OperationFixture.contents(outside), before)
        // In the place of the published folder.
        try published()
        let folder = fixture.wallpapers.appendingPathComponent("WSS/Draft 2")
        try files.removeItem(at: folder)
        try files.createSymbolicLink(at: folder, withDestinationURL: outside)
        fixture.recover()
        XCTAssertEqual(try OperationFixture.contents(outside), before)
        XCTAssertNoThrow(try files.destinationOfSymbolicLink(atPath: folder.path))
    }

    func testMissingRightsPostponeTheCleanup() async throws {
        let before = try fixture.listed()
        try published()
        let area = fixture.wallpapers.appendingPathComponent("WSS").path
        let aside = try taken(1)
        let media = fixture.wallpapers.appendingPathComponent("Media").path
        chmod(area, 0o500)
        chmod(media, 0o500)
        defer { for path in [area, media] { chmod(path, 0o755) } }
        try assertKept(.storage)
        XCTAssertTrue(files.fileExists(atPath: aside.url.appendingPathComponent("payload").path))
        for path in [area, media] { chmod(path, 0o755) }
        XCTAssertEqual(fixture.recover().start.restored.count, 1)
        XCTAssertEqual(try fixture.listed(), before)
        XCTAssertEqual(try fixture.folders(), try fixture.directories())
        XCTAssertEqual(try fixture.leftovers(), [])
    }

    private func fill(_ url: URL) throws {
        let file = open(url.path, O_WRONLY | O_CREAT | O_APPEND, 0o600)
        defer { close(file) }
        for size in [1 << 20, 1 << 12, 512] {
            let block = Data(repeating: 1, count: size)
            while block.withUnsafeBytes({ Darwin.write(file, $0.baseAddress, size) }) == size {}
            XCTAssertEqual(errno, ENOSPC)
        }
    }
    func testFullVolumeKeepsAnInterruptedRemoval() async throws {
        try XCTSkipIf(OperationFixture.volume == nil, "needs a volume of its own")
        let before = try fixture.listed()
        for known in [false, true] {
            // Later on, the lock of the restore transaction already exists.
            if known { fixture.recover() }
            let aside = try taken()
            let filler = fixture.root.appendingPathComponent("filler")
            try fill(filler)
            let report = fixture.recover()
            let isBack = files.fileExists(atPath: aside.item.path)
            print("full volume, lock known \(known): returned \(isBack), \(report)")
            XCTAssertTrue(
                isBack
                    || files.fileExists(
                        atPath: aside.url.appendingPathComponent("payload").path)
            )
            try files.removeItem(at: filler)
            fixture.recover()
            XCTAssertEqual(try fixture.listed(), before)
            XCTAssertEqual(try fixture.leftovers(), [])
        }
    }
    /// Only with a small volume of its own, see `OperationFixture.volume`.
    func testFullVolume() async throws {
        try XCTSkipIf(OperationFixture.volume == nil, "needs a volume of its own")
        let before = try fixture.listed()
        let item = try fixture.store.load()[0]
        try published()
        let filler = fixture.root.appendingPathComponent("filler")
        try fill(filler)
        // Tidying up needs no space, or waits without any damage.
        let report = fixture.recover().later
        XCTAssertTrue(
            report.finished.count == 1 || report.kept.map(\.value) == [.storage]
                || report.skipped, "\(report)")
        try fill(filler)
        do {
            _ = try await fixture.store.importWallpaper(fixture.web, existing: []) { _ in true }
            XCTFail("imported")
        } catch {}
        XCTAssertEqual(try fixture.listed(), before)
        let warning = try? await fixture.store.remove(item, existing: [])
        let removed = try fixture.store.load().count == 1
        print("full volume: \(report), removed \(removed), warning \(warning ?? "-")")
        try files.removeItem(at: filler)
        fixture.recover(systemStart: restarted)
        XCTAssertEqual(
            try fixture.listed(), removed ? before.filter { $0.key != item.id } : before)
        XCTAssertEqual(try fixture.folders(), try fixture.directories())
        XCTAssertEqual(try fixture.leftovers(), [])
    }

    // MARK: Earlier versions

    private func oldImport(_ content: Bool = true) throws -> URL {
        let url = fixture.wallpapers.appendingPathComponent(".import-" + UUID().uuidString)
        XCTAssertEqual(mkdir(url.path, 0o700), 0)
        if content {
            try files.copyItem(at: fixture.scene, to: url.appendingPathComponent("payload"))
        }
        return url
    }
    func testOldImportsNeedProofOfTheirAge() async throws {
        let full = try oldImport()
        let empty = try oldImport(false)
        let before = try state()
        for start in [
            nil, Date(timeIntervalSince1970: 0), Date(), WallpaperOperationRecovery.systemStart(),
            Date(timeIntervalSinceNow: 1800),
        ] {
            let report = fixture.recover(systemStart: start).later
            XCTAssertEqual(report.kept.map(\.value), [.recent, .recent], "\(start as Any)")
            XCTAssertEqual(try state(), before)
        }
        let report = fixture.recover(systemStart: restarted).later
        XCTAssertEqual(
            Set(report.finished), [full.lastPathComponent, empty.lastPathComponent])
        XCTAssertEqual(try fixture.leftovers(), [])
    }
    func testOldImportsNeedTheirExactStructure() async throws {
        let extra = try oldImport()
        try write("mine", extra.appendingPathComponent("note.txt"))
        let open = try oldImport()
        chmod(open.path, 0o755)
        let link = try oldImport(false)
        try files.createSymbolicLink(
            at: link.appendingPathComponent("payload"), withDestinationURL: fixture.scene)
        let file = try oldImport(false)
        try write("mine", file.appendingPathComponent("payload"))
        // Names Wupsy never used.
        for name in [".import-draft", ".import-" + UUID().uuidString.lowercased(), "import"] {
            try files.createDirectory(
                at: fixture.wallpapers.appendingPathComponent(name),
                withIntermediateDirectories: false)
        }
        let save = fixture.wallpapers.appendingPathComponent("WSS/.wss-saveas-" + UUID().uuidString)
        try files.copyItem(at: fixture.scene, to: save)
        try assertKept(.unproven)
    }
    /// What an earlier version left when it ended between the two steps of a removal.
    private func oldRemoval(_ index: Int) throws -> (URL, Wallpaper) {
        let item = try fixture.store.load()[index]
        let url = fixture.wallpapers.appendingPathComponent(".remove-" + UUID().uuidString)
        try files.moveItem(atPath: item.root, toPath: url.path)
        return (url, item)
    }
    func testAnOldInterruptedRemovalReturnsOnlyIfItIsUnambiguous() async throws {
        let before = try fixture.listed()
        let folders = try fixture.folders()
        for index in 0..<2 {
            let (_, item) = try oldRemoval(index)
            XCTAssertEqual(fixture.recover().start.restored, [item.managed!.directory])
            XCTAssertEqual(try fixture.listed(), before)
            XCTAssertEqual(try fixture.leftovers(), [])
        }
        // Two folders fit.
        let (scene, item) = try oldRemoval(0)
        let twin = fixture.wallpapers.appendingPathComponent(".remove-" + UUID().uuidString)
        try files.copyItem(at: scene, to: twin)
        try assertKept(.unproven, "two folders")
        try files.removeItem(at: twin)
        // Two entries miss their folder.
        let (picture, _) = try oldRemoval(1)
        try assertKept(.unproven, "two entries")
        try files.moveItem(
            atPath: picture.path, toPath: try fixture.store.load()[1].root)
        // The folder is incomplete.
        let asset = scene.appendingPathComponent("assets/b.png")
        let bytes = try Data(contentsOf: asset)
        try files.removeItem(at: asset)
        try assertKept(.unproven, "incomplete")
        try bytes.write(to: asset)
        // The entry has its folder.
        try files.copyItem(atPath: scene.path, toPath: item.root)
        try assertKept(.unproven, "nothing missing")
        try files.removeItem(atPath: item.root)
        XCTAssertEqual(fixture.recover().start.restored, [item.managed!.directory])
        XCTAssertEqual(try fixture.listed(), before)
        XCTAssertEqual(try fixture.folders(), folders)
    }
    func testAnOldRemovalWithoutAnEntryStays() async throws {
        let (_, item) = try oldRemoval(0)
        let items = try fixture.store.load().filter { $0.id != item.id }
        try JSONEncoder().encode(items).write(to: library)
        try assertKept(.unproven)
    }
    func testCompleteFoldersWithoutAnEntryStay() async throws {
        for area in WallpaperOperation.areas {
            try files.createDirectory(
                at: fixture.wallpapers.appendingPathComponent(area),
                withIntermediateDirectories: true)
            try files.copyItem(
                at: fixture.scene,
                to: fixture.wallpapers.appendingPathComponent(area + "/" + UUID().uuidString))
        }
        let before = try state()
        try published()
        XCTAssertEqual(fixture.recover(systemStart: restarted).later.finished.count, 1)
        XCTAssertEqual(try state(), before)
    }

    // MARK: Temporary files

    func testOnlyMarkedTemporaryFilesGo() async throws {
        let item = try fixture.store.load()[0]
        let folder = URL(fileURLWithPath: item.root)
        let orphan = fixture.wallpapers.appendingPathComponent("WSS/Orphan")
        try files.copyItem(at: fixture.scene, to: orphan)
        func add(_ name: String, in place: URL, marked: Bool) throws -> URL {
            let url = place.appendingPathComponent(name)
            try write("unfinished", url)
            if marked {
                let descriptor = open(place.path, O_RDONLY | O_DIRECTORY)
                defer { close(descriptor) }
                XCTAssertNotNil(WSSTemporaryFile(name, in: descriptor))
            }
            return url
        }
        let gone = [
            try add(WSSTemporaryFile.manifestName(), in: folder, marked: true),
            try add(
                WSSTemporaryFile.assetName(), in: folder.appendingPathComponent("assets"),
                marked: true),
        ]
        var stays = [
            try add(WSSTemporaryFile.manifestName(), in: folder, marked: false),
            try add(WSSTemporaryFile.assetName(), in: folder, marked: false),
            try add(".wss-asset-note", in: folder, marked: true),
            try add("mine.tmp", in: folder, marked: true),
            // Without an entry in the library.
            try add(WSSTemporaryFile.assetName(), in: orphan, marked: true),
        ]
        // A copy takes the mark along, but not the name and the identity.
        let copy = folder.appendingPathComponent(WSSTemporaryFile.manifestName())
        XCTAssertEqual(
            copyfile(gone[0].path, copy.path, nil, copyfile_flags_t(COPYFILE_ALL)), 0)
        stays.append(copy)
        // A marked file that someone else still refers to under another name.
        let other = fixture.root.appendingPathComponent("other")
        try files.linkItem(at: gone[1], to: other)
        fixture.recover()
        for url in gone { XCTAssertFalse(files.fileExists(atPath: url.path)) }
        for url in stays { XCTAssertTrue(files.fileExists(atPath: url.path), url.path) }
        XCTAssertTrue(files.fileExists(atPath: other.path))
        _ = try WSSEditorProjectLoader.read(item)
    }

    // MARK: Backup and restore

    func testLeftoversAreNoPartOfABackup() async throws {
        let clean = try LibraryBackupPlan.analyze(storage: library)
        try published()
        XCTAssertEqual(
            try LibraryBackupPlan.analyze(storage: library).sources.map(\.path),
            clean.sources.map(\.path))
        // No cleanup while a backup reads the library.
        let backup = try XCTUnwrap(LibraryMutationBarrier.shared.trySnapshot())
        XCTAssertTrue(fixture.recover().later.skipped)
        withExtendedLifetime(backup) {}
    }

    func testLeftoversFromBeforeALibraryRestore() async throws {
        let restore = LibraryRestoreTransactionTests()
        try restore.setUpWithError()
        defer { try? restore.tearDownWithError() }
        try restore.a()
        let wallpapers = restore.root.appendingPathComponent("Wallpapers")
        let context = WupsyLaunchContext(
            supportRoot: restore.root, preferenceDomain: restore.domain)
        func copy(_ kind: WallpaperOperation.Kind, _ target: String) throws {
            let operation = try WallpaperOperation.begin(
                kind, wallpaper: UUID(), target: target, below: wallpapers)
            try files.copyItem(at: fixture.scene, to: operation.payload)
            try operation.recordContent(target: target)
            XCTAssertTrue(try operation.publish())
        }
        try copy(.importing, "Media/Interrupted")
        try copy(.saving, "WSS/" + UUID().uuidString)
        // While its journal is open, nothing else may touch the library.
        let prepared = try await restore.b()
        let plan = prepared.plan
        try restore.crash(prepared, point: .afterAllNew)
        let before = try restore.bytes()
        XCTAssertTrue(WallpaperOperationRecovery.cleanUp(context: context).skipped)
        XCTAssertEqual(try restore.bytes(), before)
        try WupsyStartup.run(context: context) {}
        // The old state is back, with its leftovers, and is tidied up now.
        XCTAssertEqual(
            WallpaperOperationRecovery.cleanUp(context: context).finished.count, 2)

        try copy(.importing, "Media/Interrupted")
        _ = try restore.transaction().publish(try await restore.b(), quiescence: restore.lease)
        XCTAssertEqual(
            WallpaperOperationRecovery.cleanUp(context: context).finished.count, 1)
        let library = try ManagedWallpaperStore(
            storage: restore.root.appendingPathComponent("library.json")
        ).load()
        XCTAssertEqual(library.map(\.title), plan.library.map(\.title))
        XCTAssertTrue(library.allSatisfy { files.fileExists(atPath: $0.path) })
        try restore.assertKept()
    }
}
