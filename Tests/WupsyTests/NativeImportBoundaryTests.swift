import Darwin
import XCTest

@testable import Wupsy

final class NativeImportBoundaryTests: XCTestCase {
    func testHistoricalLibraryCannotBeSilentlyRewrittenByNativeImport() async throws {
        let helper = ManagedLibraryTests()
        try helper.setUpWithError()
        defer { try? helper.tearDownWithError() }
        let source = try helper.nativeSource()
        let old = try JSONSerialization.data(withJSONObject: [
            [
                "id": UUID().uuidString, "title": "Historical", "kind": "scene",
                "ownership": "managed",
                "managed": ["directory": "Loose/Old", "entry": "scene.json"],
                "scenePlaybackMode": "compatibility",
            ]
        ])
        _ = try helper.write("Support/library.json", old)
        let original = try helper.snapshot(source.deletingLastPathComponent())
        await helper.fails { _ = try await helper.store.importWallpaper(source, existing: []) }
        XCTAssertEqual(try Data(contentsOf: helper.store.storage), old)
        XCTAssertEqual(try helper.snapshot(source.deletingLastPathComponent()), original)
        let area = helper.store.wallpaperRoot.appendingPathComponent("WSS")
        if FileManager.default.fileExists(atPath: area.path) {
            XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: area.path).isEmpty)
        }
    }

    func testUnreferencedLinksAndSpecialFilesDoNotAffectAScene() async throws {
        let helper = ManagedLibraryTests()
        try helper.setUpWithError()
        defer { try? helper.tearDownWithError() }
        let files = FileManager.default
        let outside = try helper.write("outside.txt", Data("preserved".utf8))
        for selectManifest in [false, true] {
            let manifest = try helper.nativeSource(selectManifest ? "byManifest" : "byFolder")
            let folder = manifest.deletingLastPathComponent()
            try files.createSymbolicLink(
                at: folder.appendingPathComponent("unused-link"), withDestinationURL: outside)
            try files.createSymbolicLink(
                at: folder.appendingPathComponent("assets/dangling"),
                withDestinationURL: folder.appendingPathComponent("nowhere"))
            XCTAssertEqual(mkfifo(folder.appendingPathComponent("unused-fifo").path, 0o600), 0)
            XCTAssertEqual(mkfifo(folder.appendingPathComponent("assets/fifo").path, 0o600), 0)
            for number in 0..<500 {
                _ = try helper.write(
                    folder.lastPathComponent + "/many/\(number % 10)/\(number):x.txt", Data())
            }
            // A folder that cannot be listed shows that nothing walks the source.
            let closed = folder.appendingPathComponent("closed")
            try files.createDirectory(at: closed, withIntermediateDirectories: false)
            try files.setAttributes([.posixPermissions: 0], ofItemAtPath: closed.path)
            defer {
                try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: closed.path)
            }
            let item = try await helper.store.importWallpaper(
                selectManifest ? manifest : folder, existing: [])
            let stored = try files.subpathsOfDirectory(atPath: item.root).sorted()
            let document = try WSSSceneDocumentV1.load(entry: manifest, root: folder)
            XCTAssertEqual(
                stored.filter { $0 != "assets" },
                document.referencedPaths.union(["scene.wss.json"]).sorted())
        }
        XCTAssertEqual(try Data(contentsOf: outside), Data("preserved".utf8))
    }

    func testLinksAndSpecialFilesOnUsedSourcePathsStayRejected() async throws {
        let helper = ManagedLibraryTests()
        try helper.setUpWithError()
        defer { try? helper.tearDownWithError() }
        let files = FileManager.default
        for variant in [
            "referencedLink", "referencedParentLink", "referencedFIFO", "referencedFolder",
            "manifestLink", "manifestFIFO", "folderLink", "manifestThroughFolderLink",
        ] {
            let manifest = try helper.nativeSource(variant)
            let folder = manifest.deletingLastPathComponent()
            let base = folder.appendingPathComponent("assets/base.png")
            let moved = helper.root.appendingPathComponent(variant + "-moved")
            func replaceByLink(_ url: URL) throws {
                try files.moveItem(at: url, to: moved)
                try files.createSymbolicLink(at: url, withDestinationURL: moved)
            }
            var selection = folder
            switch variant {
            case "referencedLink": try replaceByLink(base)
            case "referencedParentLink":
                try replaceByLink(folder.appendingPathComponent("assets"))
            case "referencedFIFO":
                try files.removeItem(at: base)
                XCTAssertEqual(mkfifo(base.path, 0o600), 0)
            case "referencedFolder":
                try files.removeItem(at: base)
                try files.createDirectory(at: base, withIntermediateDirectories: false)
            case "manifestLink": try replaceByLink(manifest)
            case "manifestFIFO":
                try files.removeItem(at: manifest)
                XCTAssertEqual(mkfifo(manifest.path, 0o600), 0)
            case "folderLink": try replaceByLink(folder)
            default:
                try replaceByLink(folder)
                selection = manifest
            }
            await helper.fails {
                _ = try await helper.store.importWallpaper(selection, existing: [])
            }
            XCTAssertFalse(files.fileExists(atPath: helper.store.storage.path), variant)
            let left =
                (files.enumerator(atPath: helper.store.wallpaperRoot.path)?.allObjects
                as? [String] ?? []).filter { $0 != "WSS" }
            XCTAssertEqual(left, [], variant)
        }
    }

    func testPublicationFailurePreservesExistingNativeProjectAndSource() async throws {
        let helper = ManagedLibraryTests()
        try helper.setUpWithError()
        defer { try? helper.tearDownWithError() }
        let source = try helper.nativeSource()
        let first = try await helper.store.importWallpaper(source, existing: [])
        let library = try Data(contentsOf: helper.store.storage)
        let project = try helper.snapshot(URL(fileURLWithPath: first.root))
        let original = try helper.snapshot(source.deletingLastPathComponent())
        let failing = ManagedWallpaperStore(storage: helper.store.storage) { stage in
            if stage == .sourcePublished { throw ImportFailure.message("synthetic failure") }
        }
        do {
            _ = try await failing.importWallpaper(source, existing: [first])
            XCTFail("Expected injected storage failure")
        } catch {
            let diagnostic = try XCTUnwrap(error as? WallpaperImportDiagnostic)
            XCTAssertEqual(diagnostic.category, .storage)
            XCTAssertTrue(diagnostic.technicalDetails.contains("synthetic failure"))
        }
        XCTAssertEqual(try Data(contentsOf: helper.store.storage), library)
        XCTAssertEqual(try helper.snapshot(URL(fileURLWithPath: first.root)), project)
        XCTAssertEqual(try helper.snapshot(source.deletingLastPathComponent()), original)
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(
                atPath: helper.store.wallpaperRoot.appendingPathComponent("WSS").path),
            [URL(fileURLWithPath: first.root).lastPathComponent])
    }
}
