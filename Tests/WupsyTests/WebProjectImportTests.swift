import Darwin
import XCTest

@testable import Wupsy

/// Synthetic folders, injected library roots and volume facts only.
final class WebProjectImportTests: XCTestCase {
    private var root: URL!
    private var store: ManagedWallpaperStore!
    private let files = FileManager.default
    override func setUpWithError() throws {
        root = files.temporaryDirectory.appendingPathComponent(
            "WupsyWebLimits-" + UUID().uuidString
        ).resolvingSymlinksInPath()
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        store = ManagedWallpaperStore(storage: storage)
    }
    override func tearDownWithError() throws { try files.removeItem(at: root) }
    private var storage: URL { root.appendingPathComponent("Support/library.json") }

    @discardableResult
    private func write(_ path: String, _ data: Data = Data("x".utf8)) throws -> URL {
        let url = root.appendingPathComponent(path)
        try files.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        return url
    }
    private func project(_ name: String, files count: Int = 2) throws -> URL {
        try write(name + "/index.html", Data("<p>synthetic</p>".utf8))
        for number in 1..<max(count, 1) { try write("\(name)/data/\(number).txt") }
        return root.appendingPathComponent(name)
    }
    private func grow(_ path: String, to size: Int64) throws {
        let url = try write(path, Data())
        XCTAssertEqual(truncate(url.path, off_t(size)), 0)
    }
    /// No entry, no published folder and no staging may remain.
    private func assertNothingStored(file: StaticString = #filePath, line: UInt = #line) {
        let support = root.appendingPathComponent("Support")
        let left = (files.enumerator(atPath: support.path)?.compactMap { $0 as? String } ?? [])
            .filter { !["Wallpapers", "Wallpapers/Web", "Wallpapers/WSS"].contains($0) }
        XCTAssertEqual(left, [], file: file, line: line)
    }
    private func refusal(
        _ source: URL, store: ManagedWallpaperStore? = nil, confirm: Bool = false,
        file: StaticString = #filePath, line: UInt = #line
    ) async -> Error? {
        do {
            _ = try await (store ?? self.store).importWallpaper(
                source, existing: [], confirm: { _ in confirm })
            XCTFail("Imported \(source.lastPathComponent)", file: file, line: line)
            return nil
        } catch { return error }
    }

    func testEntryLimitIsInclusiveAndStopsImmediately() throws {
        var budget = WebProjectBudget()
        for number in 0..<WebImportLimits.maximumEntries {
            try budget.add(
                ["f\(number)"], isDirectory: number % 2 == 0, size: 1, clonable: true)
        }
        XCTAssertEqual(budget.metrics.entries, 50_000)
        XCTAssertEqual(budget.metrics.files, 25_000)
        XCTAssertThrowsError(
            try budget.add(["last"], isDirectory: true, size: 0, clonable: true)
        ) { XCTAssertEqual($0 as? WebImportError, .entryLimit) }
    }

    func testDepthNamesAndCollisionsFollowTheBackupRules() throws {
        var budget = WebProjectBudget()
        let deep = Array(repeating: "d", count: 29)
        try budget.add(deep, isDirectory: false, size: 0, clonable: true)
        XCTAssertThrowsError(
            try budget.add(deep + ["e"], isDirectory: false, size: 0, clonable: true)
        ) {
            XCTAssertEqual(
                $0 as? WebImportError, .depthLimit((deep + ["e"]).joined(separator: "/")))
        }
        let room = 1024 - WebImportLimits.backupPrefix.utf8.count
        XCTAssertEqual(room, 971)
        let longest =
            Array(repeating: String(repeating: "a", count: 200), count: 4)
            + [String(repeating: "b", count: room - 804)]
        try budget.add(longest, isDirectory: false, size: 0, clonable: true)
        try budget.add(
            [String(repeating: "c", count: 255)], isDirectory: false, size: 0, clonable: true)
        var tooLong = longest
        tooLong[4] += "b"
        for components in [
            tooLong, [String(repeating: "c", count: 256)], ["a:b"], ["a\\b"], ["a\u{1}b"],
            ["line\nbreak"], ["folder", ".."],
        ] {
            XCTAssertThrowsError(
                try budget.add(components, isDirectory: false, size: 0, clonable: true)
            ) {
                guard case .incompatiblePath = $0 as? WebImportError else {
                    return XCTFail("\(components): \($0)")
                }
            }
        }
        // Decomposed names are stored composed by a backup and therefore allowed.
        try budget.add(["u\u{308}.txt"], isDirectory: false, size: 0, clonable: true)
        try budget.add(["Images"], isDirectory: true, size: 0, clonable: true)
        for name in ["images", "IMAGES", "\u{DC}.txt"] {
            XCTAssertThrowsError(
                try budget.add([name], isDirectory: false, size: 0, clonable: true)
            ) {
                guard case .nameCollision = $0 as? WebImportError else {
                    return XCTFail("\(name): \($0)")
                }
            }
        }
    }

    func testSizesSaturateAndThresholdsAreInclusive() throws {
        var budget = WebProjectBudget()
        try budget.add(["a"], isDirectory: false, size: .max, clonable: false)
        try budget.add(["b"], isDirectory: false, size: .max, clonable: false)
        try budget.add(["c"], isDirectory: false, size: -5, clonable: false)
        XCTAssertEqual(budget.metrics.bytes, .max)
        XCTAssertEqual(budget.metrics.copiedBytes, .max)
        XCTAssertEqual(budget.metrics.requiredSpace, .max)
        XCTAssertFalse(WebProjectMetrics(files: 1999, bytes: (1 << 30) - 1).needsConfirmation)
        XCTAssertTrue(WebProjectMetrics(files: 2000).needsConfirmation)
        XCTAssertTrue(WebProjectMetrics(files: 1, bytes: 1 << 30).needsConfirmation)
        XCTAssertFalse(WebProjectMetrics(files: 1999, directories: 5000).needsConfirmation)
    }

    func testRequiredSpaceDistinguishesClonesFromCopies() {
        let gib: Int64 = 1 << 30
        let copied = WebProjectMetrics(files: 10, bytes: 5000, copiedBytes: 5000)
        XCTAssertEqual(copied.requiredSpace, gib + 5000)
        let cloned = WebProjectMetrics(files: 10, directories: 2, bytes: 5000, copiedBytes: 0)
        XCTAssertEqual(cloned.requiredSpace, gib + 12 * 4096)
        let mixed = WebProjectMetrics(files: 10, bytes: 5000, copiedBytes: 1000)
        XCTAssertEqual(mixed.requiredSpace, gib + 1000 + 10 * 4096)
    }

    func testCopyMayNotBeConsiderablyLargerThanApproved() throws {
        let small = WebProjectMetrics(files: 10, bytes: 100)
        XCTAssertNoThrow(try WebProjectMetrics(files: 1999, bytes: 5000).verifyCopy(of: small))
        XCTAssertThrowsError(try WebProjectMetrics(files: 2000).verifyCopy(of: small))
        XCTAssertThrowsError(
            try WebProjectMetrics(files: 10, bytes: 1 << 30).verifyCopy(of: small))
        let large = WebProjectMetrics(files: 3000, bytes: 2 << 30)
        XCTAssertNoThrow(
            try WebProjectMetrics(files: 3300, bytes: (2 << 30) + (2 << 30) / 10)
                .verifyCopy(of: large))
        XCTAssertThrowsError(try WebProjectMetrics(files: 3301).verifyCopy(of: large))
        XCTAssertThrowsError(
            try WebProjectMetrics(files: 3000, bytes: (2 << 30) + (2 << 30) / 10 + 1)
                .verifyCopy(of: large))
    }

    func testRealFoldersKeepDepthLinkAliasAndNameProtection() async throws {
        let atLimit = try project("Deep")
        try write("Deep/" + String(repeating: "d/", count: 28) + "leaf.txt")
        let item = try await store.importWallpaper(atLimit, existing: [])
        XCTAssertTrue(files.fileExists(atPath: item.path))
        // A stored project at the limits still fits into a library backup.
        XCTAssertNoThrow(try LibraryBackupPlan.analyze(storage: storage))
        try files.removeItem(at: root.appendingPathComponent("Support"))

        let deeper = try project("Deeper")
        let path = String(repeating: "d/", count: 29) + "leaf.txt"
        try write("Deeper/" + path)
        let depth = await refusal(deeper)
        XCTAssertEqual(depth as? WebImportError, .depthLimit(path), "\(String(describing: depth))")

        let colon = try project("Colon")
        try write("Colon/images/a:b.png")
        let incompatible = await refusal(colon)
        XCTAssertEqual(incompatible as? WebImportError, .incompatiblePath("images/a:b.png"))

        let aliased = try project("Aliased")
        let target = try write("outside/target.txt")
        let bookmark = try target.bookmarkData(
            options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil,
            relativeTo: nil)
        try URL.writeBookmarkData(bookmark, to: aliased.appendingPathComponent("shortcut"))
        let alias = await refusal(aliased)
        XCTAssertEqual(alias as? WebImportError, .finderAlias("shortcut"))

        let linked = try project("Linked")
        try files.createSymbolicLink(
            at: linked.appendingPathComponent("link"), withDestinationURL: target)
        let link = await refusal(linked)
        XCTAssertEqual((link as? WallpaperImportDiagnostic)?.category, .unsafePath)
        XCTAssertEqual((link as? WallpaperImportDiagnostic)?.file, "link")

        let piped = try project("Piped")
        XCTAssertEqual(mkfifo(piped.appendingPathComponent("pipe").path, 0o600), 0)
        let pipe = await refusal(piped)
        XCTAssertEqual((pipe as? WallpaperImportDiagnostic)?.category, .unsafePath)
        assertNothingStored()
    }

    func testMissingStartPageIsReportedBeforeTheFolderIsWalked() async throws {
        try write("NoIndex/page.html")
        let outside = try write("outside/x.txt")
        try files.createDirectory(
            at: root.appendingPathComponent("NoIndex/deep"), withIntermediateDirectories: true)
        // A walk would report this link instead of the missing start page.
        try files.createSymbolicLink(
            at: root.appendingPathComponent("NoIndex/deep/link"), withDestinationURL: outside)
        try files.createDirectory(
            at: root.appendingPathComponent("FolderIndex/index.html"),
            withIntermediateDirectories: true)
        for name in ["NoIndex", "FolderIndex"] {
            let error = await refusal(root.appendingPathComponent(name))
            XCTAssertEqual((error as? WallpaperImportDiagnostic)?.category, .unsupportedSource)
        }
        assertNothingStored()
    }

    func testFreeSpaceIsCheckedForCopiesAndClones() async throws {
        let source = try project("Space", files: 3)
        let bytes = Int64("<p>synthetic</p>".utf8.count + 2)
        for foreign in [true, false] {
            var volume = WebImportVolume.system
            let real = volume.device
            // A different device number stands for a source on another volume.
            volume.device = { url in foreign ? -42 : real(url) }
            volume.supportsCloning = { _ in true }
            let metrics = try volume.measure(source, destination: storage)
            XCTAssertEqual(metrics.copiedBytes, foreign ? bytes : 0)
            XCTAssertEqual(metrics.entries, 4)
            let required = (1 << 30) + (foreign ? bytes : 4 * 4096)
            XCTAssertEqual(metrics.requiredSpace, required)
            volume.availableBytes = { _ in required - 1 }
            let error = await refusal(
                source, store: ManagedWallpaperStore(storage: storage, webVolume: volume))
            XCTAssertEqual(
                error as? WebImportError,
                .insufficientSpace(required: required, available: required - 1))
            assertNothingStored()
        }
        var volume = WebImportVolume.system
        volume.supportsCloning = { _ in false }
        XCTAssertEqual(try volume.measure(source, destination: storage).copiedBytes, bytes)
        XCTAssertNotNil(WebImportVolume.system.availableBytes(root))
    }

    private final class Asked: @unchecked Sendable { var values: [WebImportConfirmation] = [] }

    func testConfirmationAtTheFileThreshold() async throws {
        let asked = Asked()
        let below = try project("Below", files: 1999)
        let item = try await store.importWallpaper(
            below, existing: [],
            confirm: {
                asked.values.append($0)
                return false
            })
        XCTAssertEqual(asked.values, [])
        try files.removeItem(at: root.appendingPathComponent("Support"))
        _ = item

        let at = try project("AtLimit", files: 2000)
        do {
            _ = try await store.importWallpaper(
                at, existing: [],
                confirm: {
                    asked.values.append($0)
                    return false
                })
            XCTFail("Imported without consent")
        } catch { XCTAssertEqual(error as? WebImportError, .cancelled("AtLimit")) }
        XCTAssertEqual(asked.values.map(\.files), [2000])
        XCTAssertEqual(asked.values.map(\.name), ["AtLimit"])
        assertNothingStored()
        // Without a confirmation handler a large project is not imported.
        do {
            _ = try await store.importWallpaper(at, existing: [])
            XCTFail("Imported without consent")
        } catch { XCTAssertEqual(error as? WebImportError, .cancelled("AtLimit")) }
        let accepted = try await store.importWallpaper(at, existing: [], confirm: { _ in true })
        XCTAssertEqual(
            try files.subpathsOfDirectory(atPath: accepted.root).count,
            try files.subpathsOfDirectory(atPath: at.path).count)
    }

    func testConfirmationAtTheSizeThreshold() async throws {
        let asked = Asked()
        let source = try project("Sized", files: 1)
        let index = Int64("<p>synthetic</p>".utf8.count)
        // Sparse files declare the size without occupying it.
        try grow("Sized/big.bin", to: (1 << 30) - index - 1)
        _ = try await store.importWallpaper(
            source, existing: [],
            confirm: {
                asked.values.append($0)
                return false
            })
        XCTAssertEqual(asked.values, [])
        try files.removeItem(at: root.appendingPathComponent("Support"))
        try grow("Sized/big.bin", to: (1 << 30) - index)
        let error = await refusal(source)
        XCTAssertEqual(error as? WebImportError, .cancelled("Sized"))
        assertNothingStored()
    }

    func testChangesAfterTheCheckCannotBringALargerOrUnsafeFolder() async throws {
        let outside = try write("outside/secret.txt")
        // The space query runs between the check and the copy.
        func changing(_ change: @escaping @Sendable () -> Void) -> ManagedWallpaperStore {
            var volume = WebImportVolume.system
            volume.availableBytes = { _ in
                change()
                return .max
            }
            return ManagedWallpaperStore(storage: storage, webVolume: volume)
        }
        let grown = try project("Grown", files: 10)
        let growth = await refusal(
            grown,
            store: changing {
                for number in 0..<2000 {
                    FileManager.default.createFile(
                        atPath: grown.appendingPathComponent("new-\(number)").path,
                        contents: Data())
                }
            })
        XCTAssertEqual(growth as? WebImportError, .sourceChanged)
        assertNothingStored()

        let linked = try project("Swapped")
        let link = await refusal(
            linked,
            store: changing {
                try? FileManager.default.createSymbolicLink(
                    at: linked.appendingPathComponent("late"), withDestinationURL: outside)
            })
        XCTAssertEqual((link as? WallpaperImportDiagnostic)?.category, .unsafePath)
        assertNothingStored()

        let renamed = try project("Renamed")
        let name = await refusal(
            renamed,
            store: changing {
                FileManager.default.createFile(
                    atPath: renamed.appendingPathComponent("late:name").path, contents: Data())
            })
        XCTAssertEqual(name as? WebImportError, .incompatiblePath("late:name"))
        assertNothingStored()

        // A folder that grows while the question is open is not taken over.
        let waiting = try project("Waiting", files: 2000)
        do {
            _ = try await store.importWallpaper(
                waiting, existing: [],
                confirm: { _ in
                    for number in 0..<300 {
                        FileManager.default.createFile(
                            atPath: waiting.appendingPathComponent("more-\(number)").path,
                            contents: Data())
                    }
                    return true
                })
            XCTFail("Imported a changed folder")
        } catch { XCTAssertEqual(error as? WebImportError, .sourceChanged) }
        assertNothingStored()
        XCTAssertEqual(try Data(contentsOf: outside), Data("x".utf8))
    }

    @MainActor func testBatchNamesTheCancelledProjectAndKeepsTheOthers() async throws {
        let large = try project("Large", files: 2000)
        let small = try project("Small")
        try write("Broken/index.html")
        try write("Broken/a:b")
        let suite = "WupsyWebBatch-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "manuallyPaused")
        var asked: [String] = []
        let library = Library(
            storage: storage, defaults: defaults,
            confirmWebImport: {
                asked.append($0.name)
                return false
            })
        defer { library.stop() }
        func run(_ urls: [URL]) async throws {
            library.importURLs(urls)
            for _ in 0..<2000 where library.importing {
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertFalse(library.importing)
        }
        try await run([large])
        XCTAssertNil(library.importFailureReport)
        XCTAssertEqual(library.message, WebImportError.cancelled("Large").localized())
        try await run([large, small, root.appendingPathComponent("Broken")])
        XCTAssertEqual(asked, ["Large", "Large"])
        XCTAssertEqual(library.items.map(\.title), ["Small"])
        let report = try XCTUnwrap(library.importFailureReport)
        XCTAssertEqual(report.failures.map(\.sourceName), ["Broken"])
        XCTAssertEqual(
            report.failures.map(\.explanation), [WebImportError.incompatiblePath("a:b").localized()]
        )
        XCTAssertEqual(report.note, WebImportError.cancelled("Large").localized())
        XCTAssertEqual(
            try files.contentsOfDirectory(atPath: store.wallpaperRoot.path), ["Web"])
    }

    @MainActor func testMessagesAndConfirmationInBothLanguages() {
        let errors: [WebImportError] = [
            .entryLimit, .depthLimit("a/b"), .incompatiblePath("a:b"), .nameCollision("a/B"),
            .finderAlias("a/c"), .insufficientSpace(required: 3 << 30, available: 5 << 20),
            .sourceChanged, .cancelled("Name"),
        ]
        for error in errors {
            let german = error.localized(language: "de")
            let english = error.localized(language: "en")
            XCTAssertNotEqual(german, english)
            XCTAssertFalse((german + english).contains("web."))
            XCTAssertFalse((german + english).contains("%"))
            let shown = ImportFailurePresentation(
                source: root.appendingPathComponent("Folder"), error: error, language: "de")
            XCTAssertEqual(shown.explanation, german)
            XCTAssertFalse(shown.technicalDetails.contains(root.path))
        }
        XCTAssertTrue(errors[0].localized(language: "de").contains("50.000"))
        XCTAssertTrue(errors[1].localized(language: "en").contains("29"))
        let confirmation = WebImportConfirmation(
            name: "Demo", files: 3482, bytes: 1_932_735_283)
        let german = confirmation.alert(language: "de")
        XCTAssertEqual(german.messageText, "Großes Web-Wallpaper importieren?")
        XCTAssertEqual(german.buttons.map(\.title), ["Importieren", "Abbrechen"])
        XCTAssertTrue(german.informativeText.contains("3.482 Dateien"), german.informativeText)
        XCTAssertTrue(german.informativeText.contains("1,8 GiB"), german.informativeText)
        let english = confirmation.alert(language: "en")
        XCTAssertEqual(english.buttons.map(\.title), ["Import", "Cancel"])
        XCTAssertTrue(english.informativeText.contains("3,482 files"))
        XCTAssertTrue(english.informativeText.contains("1.8 GiB"))
        XCTAssertTrue(
            WebImportConfirmation(name: "One", files: 1, bytes: 1 << 30)
                .message(language: "en").contains("1 file with a total size of 1 GiB"))
        for text in WebImportText.allCases {
            XCTAssertNotEqual(text.localized(language: "de"), text.rawValue)
            XCTAssertNotEqual(text.localized(language: "en"), text.rawValue)
        }
    }
    func testSizeUsesAReadableBinaryUnit() {
        XCTAssertEqual(WebImportText.size(30 * 1024, language: "en"), "30 KiB")
        XCTAssertEqual(WebImportText.size(3 << 19, language: "en"), "1.5 MiB")
        XCTAssertEqual(WebImportText.size(3 << 29, language: "de"), "1,5 GiB")
    }
}

/// Native scenes bring only what their manifest refers to.
final class WSSSelectiveImportTests: XCTestCase {
    private var helper: ManagedLibraryTests!
    private let files = FileManager.default
    override func setUpWithError() throws {
        helper = ManagedLibraryTests()
        try helper.setUpWithError()
    }
    override func tearDownWithError() throws { try helper.tearDownWithError() }

    private func regularFiles(_ root: URL) throws -> Set<String> {
        Set(
            try files.subpathsOfDirectory(atPath: root.path).filter {
                var directory: ObjCBool = false
                _ = files.fileExists(
                    atPath: root.appendingPathComponent($0).path, isDirectory: &directory)
                return !directory.boolValue
            })
    }
    private func clutter(_ folder: URL) throws {
        for path in ["notes.txt", "assets/unused.png", "Other/deep/archive.bin"] {
            let url = folder.appendingPathComponent(path)
            try files.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("unrelated".utf8).write(to: url)
        }
    }
    /// Imports the folder, compares the stored files with the references and
    /// prepares the stored scene without its source.
    private func importAndCheck(
        _ folder: URL, file: StaticString = #filePath, line: UInt = #line
    ) async throws -> Set<String> {
        try clutter(folder)
        let before = try helper.snapshot(folder)
        let document = try WSSSceneDocumentV1.load(
            entry: folder.appendingPathComponent("scene.wss.json"), root: folder)
        let item = try await helper.store.importWallpaper(folder, existing: [])
        let stored = try regularFiles(URL(fileURLWithPath: item.root))
        XCTAssertEqual(
            stored, document.referencedPaths.union(["scene.wss.json"]), file: file, line: line)
        for path in stored {
            XCTAssertEqual(
                try Data(contentsOf: URL(fileURLWithPath: item.root).appendingPathComponent(path)),
                try Data(contentsOf: folder.appendingPathComponent(path)), path, file: file,
                line: line)
        }
        XCTAssertEqual(try helper.snapshot(folder), before, file: file, line: line)
        try files.moveItem(at: folder, to: folder.appendingPathExtension("away"))
        _ = try await WSSStaticPreparation.shared.prepare(item)
        XCTAssertNoThrow(
            try LibraryBackupPlan.analyze(storage: helper.store.storage), file: file, line: line)
        return document.referencedPaths
    }

    func testEveryKindOfReferencedResourceIsCopiedOnce() async throws {
        let scenes = WSSNativeSceneTests()
        scenes.root = helper.root
        let codec = WSSSceneCodecTests()
        var document = scenes.document(clouds: true, mask: true)
        var image = (document["layers"] as! [[String: Any]])[0]
        var ripple = codec.ripple(mask: "masks/deep/ripple.png")
        let clouds = (image["effects"] as! [[String: Any]])[0]
        let flow: [String: Any] = [
            "type": "flow",
            "flowMap": [
                "format": "wss-vector-field-f16", "version": 1,
                "asset": "fields/deep/field.wssvf",
            ],
            "edgeProtectionMode": "region", "edgeProtectionPixels": 8,
            "flowRegion": [
                "format": "wss-flow-region-r8", "version": 1, "asset": "fields/area.wssregion",
            ],
        ]
        image["effects"] = [ripple, clouds, flow]
        var second = image
        // The same mask and base image are referenced again.
        ripple["amplitude"] = 3
        second["effects"] = [ripple]
        second["composition"] = "sourceOver"
        let rainLayer = try XCTUnwrap(
            (JSONSerialization.jsonObject(
                with: Data(
                    contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                        .appendingPathComponent("../../Test-Wallpaper/WSS-Rain-v1/scene.wss.json")
                )) as? [String: Any])?["layers"] as? [[String: Any]])[1]
        var rain = rainLayer
        rain["region"] = ["x": 0, "y": 0, "width": 64, "height": 64]
        func mask(_ path: String) -> [String: Any] {
            [
                "asset": path, "encoding": "rgba8", "width": 2, "height": 1, "uvScale": [1, 1],
                "filter": "linear", "edge": "clamp", "mipmapped": false,
            ]
        }
        rain["mask"] = mask("masks/rain.rgba8")
        let fog: [String: Any] = [
            "type": "fog",
            "fog": [
                "density": 0.4, "softness": 0.7, "driftX": 1, "driftY": 0, "scale": 64,
                "height": 0.6, "color": ["red": 0.1, "green": 0.2, "blue": 0.3],
            ],
            "mask": mask("masks/fog.rgba8"),
        ]
        document["layers"] = [image, second, rain, fog]
        let folder = try scenes.fixture(document, name: "Everything")
        let extra: [String: Data] = [
            "masks/deep/ripple.png": try Data(
                contentsOf: folder.appendingPathComponent("assets/mask.png")),
            "fields/deep/field.wssvf": try WSSVectorFieldAsset(
                width: 1, height: 1, vectors: Data(repeating: 0, count: 4), coverage: nil,
                isNeutral: true
            ).encodedNative(),
            "fields/area.wssregion": try WSSFlowRegion(
                width: 2, height: 1, pixels: Data([255, 0])
            ).encoded(),
            "masks/rain.rgba8": Data([255, 255, 255, 255, 0, 0, 0, 255]),
            "masks/fog.rgba8": Data([255, 255, 255, 255, 0, 0, 0, 255]),
        ]
        for (path, data) in extra {
            let url = folder.appendingPathComponent(path)
            try files.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
        let references = try await importAndCheck(folder)
        XCTAssertEqual(
            references, Set(extra.keys).union(["assets/base.png", "assets/mask.png"]))
    }

    func testRepositoryScenesImportWithExactlyTheirReferences() async throws {
        let samples = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Test-Wallpaper").standardizedFileURL
        var count = 0
        for name in try files.contentsOfDirectory(atPath: samples.path).sorted() {
            let source = samples.appendingPathComponent(name)
            guard files.fileExists(atPath: source.appendingPathComponent("scene.wss.json").path)
            else { continue }
            let copy = helper.root.appendingPathComponent(name)
            try files.copyItem(at: source, to: copy)
            _ = try await importAndCheck(copy)
            try files.removeItem(at: helper.root.appendingPathComponent("Support"))
            count += 1
        }
        XCTAssertGreaterThan(count, 30)
    }

    func testMissingAndUnsafeReferencesStayRejected() async throws {
        let outside = try helper.write("outside/base.png", Data("outside".utf8))
        for variant in ["missing", "linkedFile", "linkedFolder", "escaping"] {
            let source = try helper.nativeSource(variant)
            let folder = source.deletingLastPathComponent()
            let base = folder.appendingPathComponent("assets/base.png")
            switch variant {
            case "missing": try files.removeItem(at: base)
            case "linkedFile":
                try files.removeItem(at: base)
                try files.createSymbolicLink(at: base, withDestinationURL: outside)
            case "linkedFolder":
                let assets = folder.appendingPathComponent("assets")
                let moved = helper.root.appendingPathComponent("moved-assets")
                try files.moveItem(at: assets, to: moved)
                try files.createSymbolicLink(at: assets, withDestinationURL: moved)
            default:
                let text = try String(contentsOf: source, encoding: .utf8)
                try Data(
                    text.replacingOccurrences(of: "base.png", with: "..\\/..\\/outside\\/base.png")
                        .utf8
                ).write(to: source)
            }
            await helper.fails {
                _ = try await self.helper.store.importWallpaper(source, existing: [])
            }
            XCTAssertFalse(files.fileExists(atPath: helper.store.storage.path), variant)
        }
        XCTAssertEqual(try Data(contentsOf: outside), Data("outside".utf8))
    }
}
