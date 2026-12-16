import Darwin
import XCTest

@testable import Wupsy

// T3b: file names with canonically decomposable characters. The system libarchive
// returns ZIP entry names decomposed (NFD) whatever bytes the file holds; the read
// path normalizes them to NFC before the unchanged NFC check. Synthetic data only.
final class LibraryBackupUnicodeTests: XCTestCase {
    var r: LibraryRestoreTests!
    var f: LibraryBackupTests { r.fixture }
    override func setUpWithError() throws {
        r = LibraryRestoreTests()
        try r.setUpWithError()
    }
    override func tearDownWithError() throws { try r.tearDownWithError() }

    static let names: [(String, String)] = [
        ("ascii", "plain.png"),
        ("umlaut NFC", "M\u{00E4}nner-\u{00C4}pfel.png".precomposedStringWithCanonicalMapping),
        ("umlaut NFD", "M\u{00E4}nner-\u{00C4}pfel.png".decomposedStringWithCanonicalMapping),
        ("cyrillic NFC", "\u{0419}\u{043E}\u{0433}\u{0443}\u{0440}\u{0442}.png"),
        (
            "cyrillic NFD",
            "\u{0419}\u{043E}\u{0433}\u{0443}\u{0440}\u{0442}-2.png"
                .decomposedStringWithCanonicalMapping
        ),
        ("hangul NFC", "\u{D55C}\u{AE00}.png"),
        ("hangul NFD", "\u{D55C}\u{AE00}-2.png".decomposedStringWithCanonicalMapping),
        ("emoji", "Sonne \u{1F600}.png"),
        ("japanese", "\u{65E5}\u{672C}\u{8A9E}.png"),
    ]

    /// Writes the exact name bytes (POSIX), unlike Foundation, which decomposes on APFS.
    func rawFile(_ path: String, _ bytes: Data) throws {
        let url = f.storage.deletingLastPathComponent().appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        XCTAssertGreaterThanOrEqual(fd, 0, path)
        defer { close(fd) }
        _ = bytes.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
    }
    func nfc(_ s: String) -> String { s.precomposedStringWithCanonicalMapping }
    func message(_ url: URL) async -> String? {
        do {
            let prepared = try await r.prepare(url)
            try? prepared.discard()
            return nil
        } catch { return (error as? LibraryBackupError)?.detail ?? "\(error)" }
    }
    func restoredFiles(_ prepared: PreparedLibraryRestore, _ item: Wallpaper) throws -> [String:
        String]
    {
        let restored = try ManagedWallpaperStore(
            storage: prepared.newRoot.appendingPathComponent("library.json")
        ).load()
        let new = try XCTUnwrap(restored.first { $0.id == item.id })
        return try tree(URL(fileURLWithPath: new.root))
    }
    /// NFC relative name -> SHA-256 of the file.
    func tree(_ root: URL) throws -> [String: String] {
        var result: [String: String] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: root.path) {
            let url = root.appendingPathComponent(path)
            guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
            else { continue }
            result[nfc(path)] = LibraryBackupIO.digest(try Data(contentsOf: url))
        }
        return result
    }

    // MARK: Positive round trips

    /// The T3a reproduction: backup creation verifies its own archive.
    func testBackupVerificationAcceptsDecomposableNames() throws {
        for (label, name) in Self.names {
            let root = f.storage.deletingLastPathComponent().appendingPathComponent(
                "Wallpapers/Media/" + label)
            try rawFile("Wallpapers/Media/" + label + "/" + name, Data(label.utf8))
            let item = Wallpaper(
                title: label, path: root.appendingPathComponent(name).path, root: root.path,
                kind: .image, managed: .init(directory: "Media/" + label, entry: name))
            try f.save([item])
            let (stage, manifest) = try f.snapshot()
            defer { try? stage.discard() }
            let output = try f.archive(stage, manifest)
            defer { try? output.discard() }
            XCTAssertNoThrow(
                try LibraryBackupArchive.verify(fd: output.fd, expected: manifest), label)
            try? FileManager.default.removeItem(at: root)
        }
    }

    func testMixedUnicodeLibraryRoundtripIsByteIdentical() async throws {
        var items: [Wallpaper] = []
        var expected: [UUID: [String: String]] = [:]
        for (index, (label, name)) in Self.names.enumerated() {
            let bytes = Data("payload \(index) \(label)".utf8)
            let directory = "Media/Item\(index)"
            // Alternate Foundation (decomposes on disk) and POSIX (exact bytes).
            if index % 2 == 0 {
                _ = try f.file("Wallpapers/" + directory + "/" + name, bytes: bytes)
            } else {
                try rawFile("Wallpapers/" + directory + "/" + name, bytes)
            }
            let root = f.storage.deletingLastPathComponent().appendingPathComponent(
                "Wallpapers/" + directory)
            let item = Wallpaper(
                title: label, path: root.appendingPathComponent(name).path, root: root.path,
                kind: .image, managed: .init(directory: directory, entry: name))
            items.append(item)
            expected[item.id] = [nfc(name): LibraryBackupIO.digest(bytes)]
        }
        try f.save(items)
        let prepared = try await r.prepare(r.backup())
        defer { try? prepared.discard() }
        try prepared.validate()
        for item in items {
            XCTAssertEqual(try restoredFiles(prepared, item), expected[item.id], item.title)
        }
        let restored = try ManagedWallpaperStore(
            storage: prepared.newRoot.appendingPathComponent("library.json")
        ).load()
        XCTAssertEqual(restored.map(\.id), items.map(\.id))
        for item in restored {
            XCTAssertTrue(
                item.managed!.entry.utf8.elementsEqual(nfc(item.managed!.entry).utf8), item.title)
        }
    }

    func testNestedWebProjectWithUnicodePaths() async throws {
        let base = "Wallpapers/Web/Projekt"
        let files: [String: Data] = [
            "index.html": Data("<p>start</p>".utf8),
            "\u{00DC}b/\u{00E4}.css": Data("a".utf8),
            "a\u{0308}/o\u{0308}/deep/\u{0419}.js": Data("b".utf8),
            "\u{D55C}\u{AE00}/\u{1F600}/\u{65E5}\u{672C}.txt": Data("c".utf8),
            "plain/ascii.bin": Data("d".utf8),
        ]
        for (path, bytes) in files { _ = try f.file(base + "/" + path, bytes: bytes) }
        let root = f.storage.deletingLastPathComponent().appendingPathComponent(base)
        let item = Wallpaper(
            title: "Web", path: root.appendingPathComponent("index.html").path, root: root.path,
            kind: .web, managed: .init(directory: "Web/Projekt", entry: "index.html"))
        try f.save([item])
        let prepared = try await r.prepare(r.backup())
        defer { try? prepared.discard() }
        try prepared.validate()
        let expected = Dictionary(
            uniqueKeysWithValues: files.map { (nfc($0.key), LibraryBackupIO.digest($0.value)) })
        XCTAssertEqual(try restoredFiles(prepared, item), expected)
    }

    func testWSSSceneWithUnicodeAssetFileName() async throws {
        let item = try f.native("Wallpapers/WSS/Szene")
        let root = URL(fileURLWithPath: item.root)
        let assetName = "assets/B\u{00E4}se-\u{0419}-\u{D55C}\u{AE00}.png"
        try FileManager.default.moveItem(
            at: root.appendingPathComponent("assets/base.png"),
            to: root.appendingPathComponent(assetName))
        let sceneURL = root.appendingPathComponent("scene.wss.json")
        let text = String(decoding: try Data(contentsOf: sceneURL), as: UTF8.self)
        let escaped = "assets\\/base.png"  // JSONSerialization escapes slashes
        XCTAssertTrue(text.contains(escaped))
        try Data(
            text.replacingOccurrences(
                of: escaped, with: nfc(assetName).replacingOccurrences(of: "/", with: "\\/")
            ).utf8
        ).write(to: sceneURL)
        try f.save([item])
        let before = try tree(root).filter { !$0.key.hasPrefix("unreferenced") }
        let prepared = try await r.prepare(r.backup())
        defer { try? prepared.discard() }
        try prepared.validate()  // loads the scene: the reference must resolve
        let after = try restoredFiles(prepared, item)
        XCTAssertEqual(after[nfc(assetName)], before[nfc(assetName)])
        XCTAssertNotNil(after[nfc(assetName)])
        XCTAssertEqual(after["scene.wss.json"], before["scene.wss.json"])
        XCTAssertEqual(after["assets/mask.png"], before["assets/mask.png"])
    }

    func testBackupValidBeforeTheFixStillRestores() async throws {
        // Valid before the fix: names without decomposable characters only.
        var items: [Wallpaper] = []
        for name in ["plain.png", "Sonne \u{1F600}.png", "\u{65E5}\u{672C}.png"] {
            let item = try f.media(name)
            items.append(
                Wallpaper(
                    title: name, path: item.path, root: item.root, kind: .image,
                    managed: .init(
                        directory: "Media/" + UUID().uuidString, entry: name)))
            _ = try f.file(
                "Wallpapers/Media/" + items.last!.managed!.directory.dropFirst(6)
                    + "/" + name, bytes: Data(name.utf8))
        }
        // Rewrite roots to the files just created.
        items = items.map { old in
            var item = old
            let root = f.storage.deletingLastPathComponent().appendingPathComponent(
                "Wallpapers/" + old.managed!.directory)
            item.root = root.path
            item.path = root.appendingPathComponent(old.managed!.entry).path
            return item
        }
        try f.save(items)
        let prepared = try await r.prepare(r.backup())
        defer { try? prepared.discard() }
        try prepared.validate()
        for item in items {
            XCTAssertEqual(
                try restoredFiles(prepared, item)[nfc(item.managed!.entry)],
                LibraryBackupIO.digest(Data(item.managed!.entry.utf8)))
        }
    }

    // MARK: Negative cases: rejection by the intended criterion

    /// A library with one ASCII image; entry renamed in the archive to `name`.
    func renamedArchive(
        _ name: String, manifestName: String? = nil,
        edit: (inout [String: Data]) throws -> Void =
            { _ in }
    ) throws -> URL {
        let item = try f.media("plain.png")
        try f.save([item])
        let id = item.id.uuidString
        return try r.mutated { files in
            let old = "payloads/\(id)/source/plain.png"
            files["payloads/\(id)/source/" + name] = files.removeValue(forKey: old)
            for key in ["library.json", "backup.json"] {
                var text = String(decoding: files[key]!, as: UTF8.self)
                text = text.replacingOccurrences(of: "plain.png", with: manifestName ?? name)
                files[key] = Data(text.utf8)
            }
            try r.rehash(&files)
            try edit(&files)
        }
    }
    func testRawNFDZIPNameIsRejectedByThePathCheck() async throws {
        let url = try renamedArchive("Ma\u{0308}nner.png")
        let z = try Data(contentsOf: url)
        XCTAssertNotNil(z.range(of: Data("Ma\u{0308}nner.png".utf8)))  // bytes really NFD
        let m = await message(url)
        XCTAssertEqual(m, "Unsafe or oversized backup path.")
    }
    func testNFDManifestPathIsRejectedByThePathCheck() async throws {
        // ZIP holds the NFC name; only the manifest spells it decomposed.
        let id = try f.media("plain.png")
        try f.save([id])
        let url = try r.mutated { files in
            let old = "payloads/\(id.id.uuidString)/source/plain.png"
            files["payloads/\(id.id.uuidString)/source/M\u{00E4}nner.png"] = files.removeValue(
                forKey: old)
            for key in ["library.json", "backup.json"] {
                var text = String(decoding: files[key]!, as: UTF8.self)
                text = text.replacingOccurrences(
                    of: "plain.png",
                    with: key == "backup.json" ? "Ma\u{0308}nner.png" : "M\u{00E4}nner.png")
                files[key] = Data(text.utf8)
            }
            try r.rehash(&files)
        }
        let m = await message(url)
        XCTAssertEqual(m, "Unsafe or oversized backup path.")
    }
    func testNFCAndNFDEntryInOneZIPIsADuplicate() async throws {
        let url = try r.zip([
            ("M\u{00E4}nner.txt", Data()), ("Ma\u{0308}nner.txt", Data()),
        ])
        let m = await message(url)
        XCTAssertEqual(m, "Invalid or duplicate ZIP entry name.")
    }
    func testUnicodeTraversalAndPathSyntaxStillRejectedByThePathCheck() async throws {
        for name in [
            "M\u{00E4}nner/../x.png", "../M\u{00E4}nner.png", "/M\u{00E4}nner.png",
            "M\u{00E4}\\nner.png", "M\u{00E4}:nner.png", "M\u{00E4}\u{0007}nner.png",
            String(repeating: "\u{00E4}/", count: 33) + "x",
            String(repeating: "\u{D55C}", count: 90) + ".png",  // 270 bytes NFC
        ] {
            let url = try r.zip([(name, Data())])
            let m = await message(url)
            XCTAssertNotNil(m, name)
            XCTAssertTrue(
                m == "Unsafe or oversized backup path."
                    || m == "Invalid or duplicate ZIP entry name.",
                "\(name): \(m ?? "accepted")")
        }
    }
    func testCaseFoldCollisionOfUnicodeNamesIsRejected() async throws {
        let item = try f.media("plain.png")
        try f.save([item])
        let id = item.id.uuidString
        let url = try r.mutated { files in
            files["payloads/\(id)/source/\u{00C4}.png"] = Data("1".utf8)
            files["payloads/\(id)/source/\u{00E4}.png"] = Data("2".utf8)
            try r.json(&files, "backup.json") { manifest in
                var entries = manifest["files"] as! [[String: Any]]
                for name in ["\u{00C4}.png", "\u{00E4}.png"] {
                    entries.append([
                        "path": "payloads/\(id)/source/" + name, "size": 1,
                        "sha256": String(repeating: "0", count: 64),
                    ])
                }
                manifest["files"] = entries
                manifest["fileCount"] = entries.count + 1
            }
            try r.rehash(&files)
        }
        let m = await message(url)
        XCTAssertEqual(m, "Duplicate or file/directory collision in backup paths.")
    }
    func testUnicodeNameDoesNotBypassIntegrityOrTypeChecks() async throws {
        let name = "M\u{00E4}nner.png"
        // Altered content, hash not updated: rejected for the hash, not the name.
        let altered = try renamedArchive(name) { files in
            let key = files.keys.first { $0.hasSuffix("/" + name) }!
            files[key] = Data("sourcf".utf8)  // same size as "source", other hash
        }
        var m = await message(altered)
        XCTAssertEqual(m, "Backup integrity check failed.")
        // Special file type with a Unicode name (type bits patched like the existing test).
        for type in [UInt32(S_IFLNK), UInt32(S_IFIFO), UInt32(S_IFCHR)] {
            let url = try r.zip([(name, Data())])
            var data = try Data(contentsOf: url)
            let index = try XCTUnwrap(data.range(of: Data([0x50, 0x4b, 0x01, 0x02]))).lowerBound
            let mode = (type | 0o600) << 16
            for n in 0..<4 { data[index + 38 + n] = UInt8(truncatingIfNeeded: mode >> (n * 8)) }
            try data.write(to: url)
            m = await message(url)
            XCTAssertEqual(m, "ZIP links and special files are unsupported.", "type \(type)")
        }
    }
    func testPathCheckStaysStrictForNonNormalizedNames() throws {
        XCTAssertThrowsError(try LibraryBackupLimits.path("a\u{0308}.png"))
        XCTAssertThrowsError(try LibraryBackupLimits.path("\u{1112}\u{1161}\u{11AB}.png"))
        XCTAssertNoThrow(try LibraryBackupLimits.path("\u{00E4}.png"))
        // Normalization must not create path-significant characters.
        for value in 0x80...0x2FFFF {
            guard let scalar = Unicode.Scalar(value) else { continue }
            let normalized = String(Character(scalar)).precomposedStringWithCanonicalMapping
            XCTAssertFalse(
                normalized.unicodeScalars.contains { "/\\:.".unicodeScalars.contains($0) },
                String(format: "U+%04X", value))
        }
    }
}
