import Darwin
import XCTest

@testable import Wupsy

/// What the start removes of the work areas of ended processes, and above all what it keeps.
@MainActor final class EditorWorkAreaTests: XCTestCase {
    private var root: URL!
    private let files = FileManager.default

    override func setUpWithError() throws {
        root = files.temporaryDirectory.appendingPathComponent("work-area-" + UUID().uuidString)
        try files.createDirectory(at: root, withIntermediateDirectories: false)
    }
    override func tearDownWithError() throws { try files.removeItem(at: root) }

    // MARK: Helpers

    private func newArea() -> EditorWorkArea { EditorWorkArea { [root] in root! } }
    private func write(_ text: String, _ url: URL) throws { try Data(text.utf8).write(to: url) }
    /// Two generations and two temporary projects, one of them unfinished.
    @discardableResult
    private func fill(_ area: EditorWorkArea) throws -> [URL] {
        var result: [URL] = []
        for name in ["asset.png", "asset.wssvf"] {
            let folder = try area.makeGenerationFolder()
            try write(name, folder.appendingPathComponent(name))
            result.append(folder)
        }
        for paths in [["assets/ä/one.png", "assets/two.jpg", "scene.wss.json"], ["other/a.png"]] {
            let staging = try area.makeDraftStaging()
            for path in paths { try staging.write(Data(path.utf8), path: path, checkpoint: nil) }
            result.append(staging.url)
        }
        return result
    }
    /// The area of a process that ended without tidying up.
    private func orphan() throws -> URL {
        let area = newArea()
        return try fill(area)[0].deletingLastPathComponent()
    }
    private func names() throws -> [String] {
        try files.contentsOfDirectory(atPath: root.path).sorted()
    }
    private func assertKept(
        _ reason: EditorWorkAreaRecovery.Reason, _ text: String = "",
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let before = try OperationFixture.contents(root)
        for _ in 0..<2 {
            let report = EditorWorkAreaRecovery.cleanUp(below: root)
            XCTAssertEqual(report.removed, [], text, file: file, line: line)
            XCTAssertEqual(Set(report.kept.values), [reason], text, file: file, line: line)
        }
        XCTAssertEqual(try OperationFixture.contents(root), before, text, file: file, line: line)
    }

    // MARK: The area in use

    func testEverythingOfAProcessSharesOneLockedArea() throws {
        let area = newArea()
        XCTAssertEqual(try names(), [], "created before it is needed")
        let content = try fill(area)
        XCTAssertEqual(Set(content.map { $0.deletingLastPathComponent() }).count, 1)
        XCTAssertEqual(try names().count, 1)
        try assertKept(.running)
        for url in content.reversed() { try files.removeItem(at: url) }
        // Empty, but still in use.
        try assertKept(.running)
        area.release()
        XCTAssertEqual(try names(), [])
    }
    func testTheEditorUsesTheAreaOfTheProcess() async throws {
        let generation = try WSSEditorAssetGeneration(bytes: Data([1]), width: 1, height: 1)
        let place = generation.stagingURL.deletingLastPathComponent().deletingLastPathComponent()
        XCTAssertTrue(place.lastPathComponent.hasPrefix(EditorWorkArea.prefix))
        let picture = root.appendingPathComponent("a.png")
        try WSSImageImportTests().image(width: 12, height: 8).write(to: picture)
        let draft = try await WSSDraftPreparation().create(image: picture)
        XCTAssertEqual(draft.handle.root.deletingLastPathComponent().path, place.path)
        let report = EditorWorkAreaRecovery.cleanUp(below: ProductPaths.current.temporaryRoot)
        XCTAssertEqual(report.kept[place.lastPathComponent], .running)
        XCTAssertEqual(try generation.read(), Data([1]))
        try draft.handle.draftOwner?.verify()
        try draft.handle.draftOwner?.discard()
    }
    func testReleaseLeavesWhatIsStillUsed() throws {
        let area = newArea()
        let content = try fill(area)
        area.release()
        XCTAssertTrue(content.allSatisfy { files.fileExists(atPath: $0.path) })
        try assertKept(.running)
        // A cancelled or late end: the area works on.
        XCTAssertEqual(
            try area.makeGenerationFolder().deletingLastPathComponent(),
            content[0].deletingLastPathComponent())
    }
    func testALostAreaIsReplacedAndItsRestStaysLocked() throws {
        let area = newArea()
        let first = try fill(area)[0].deletingLastPathComponent()
        let owner = first.appendingPathComponent(EditorWorkArea.ownerName)
        // For example removed by a cleanup of the system, which goes by age.
        try files.removeItem(at: owner)
        let second = try area.makeGenerationFolder().deletingLastPathComponent()
        XCTAssertNotEqual(first, second)
        let report = EditorWorkAreaRecovery.cleanUp(below: root)
        XCTAssertEqual(
            report.kept,
            [first.lastPathComponent: .unproven, second.lastPathComponent: .running])
        try files.removeItem(at: second)
        let third = try area.makeGenerationFolder().deletingLastPathComponent()
        XCTAssertNotEqual(second, third)
        // Moved away for a moment.
        let moved = root.appendingPathComponent("moved")
        try files.moveItem(at: third, to: moved)
        _ = try area.makeGenerationFolder()
        try files.moveItem(at: moved, to: third)
        XCTAssertEqual(
            EditorWorkAreaRecovery.cleanUp(below: root).kept[third.lastPathComponent], .running)
    }

    // MARK: Leftovers

    func testAnOrphanIsRemovedCompletely() throws {
        for _ in 0..<3 { _ = try orphan() }
        let used = newArea()
        try fill(used)
        let report = EditorWorkAreaRecovery.cleanUp(below: root)
        XCTAssertEqual(report.removed.count, 3)
        XCTAssertEqual(report.kept.map(\.value), [.running])
        XCTAssertEqual(try names(), [report.kept.first!.key])
        XCTAssertEqual(EditorWorkAreaRecovery.cleanUp(below: root).removed, [])
        withExtendedLifetime(used) {}
    }
    func testWithoutAValidProofEverythingStays() throws {
        let place = try orphan()
        let owner = place.appendingPathComponent(EditorWorkArea.ownerName)
        let original = try Data(contentsOf: owner)
        let text = String(decoding: original, as: UTF8.self)
        try files.removeItem(at: owner)
        try assertKept(.unproven, "missing")
        for damage in [
            "", "{", "\n", String(text.prefix(40)), String(text.prefix { $0 != "\n" }),
            text.replacingOccurrences(of: "\"version\":1", with: "\"version\":2"),
            text.replacingOccurrences(of: "wupsy-editor-work", with: "other"),
            text.replacingOccurrences(of: "\"inode\":", with: "\"inode\":1"),
            text + "unknown\n",
        ] {
            XCTAssertNotEqual(damage, text)
            try write(damage, owner)
            try assertKept(.unproven, damage)
        }
        let outside = root.appendingPathComponent("outside")
        try original.write(to: outside)
        try files.removeItem(at: owner)
        try files.createSymbolicLink(at: owner, withDestinationURL: outside)
        try assertKept(.unproven, "link")
        try files.removeItem(at: owner)
        try files.linkItem(at: outside, to: owner)
        try assertKept(.unproven, "hard link")
        try files.removeItem(at: owner)
        XCTAssertEqual(mkfifo(owner.path, 0o600), 0)
        try assertKept(.unproven, "pipe")
        try files.removeItem(at: owner)
        try files.createDirectory(at: owner, withIntermediateDirectories: false)
        try assertKept(.unproven, "folder")
        try files.removeItem(at: owner)
        // An unfinished last line belongs to a file that was never created.
        try (original + Data("{\"draft\":".utf8)).write(to: owner)
        XCTAssertEqual(EditorWorkAreaRecovery.cleanUp(below: root).removed.count, 1)
        XCTAssertTrue(files.fileExists(atPath: outside.path))
    }
    func testAnotherFolderWithTheSameProofStays() throws {
        let place = try orphan()
        let copy = root.appendingPathComponent(EditorWorkArea.prefix + UUID().uuidString)
        try files.copyItem(at: place, to: copy)
        try files.removeItem(at: place)
        try assertKept(.unproven, "other name")
        try files.copyItem(at: copy, to: place)
        try files.removeItem(at: copy)
        try assertKept(.unproven, "same name")
        try files.removeItem(at: place)
        try files.moveItem(at: orphan(), to: copy)
        try assertKept(.unproven, "renamed")
        try files.moveItem(at: copy, to: place)
        chmod(place.path, 0o777)
        try assertKept(.unproven, "writable for others")
    }
    func testOlderFoldersAndSimilarNamesStay() throws {
        let id = UUID().uuidString
        for name in [
            "wupsy-editor-aB3dE6", ProductIdentity.draftPrefix + id,
            EditorWorkArea.prefix + id.lowercased(), EditorWorkArea.prefix + "x",
            EditorWorkArea.prefix, "x" + EditorWorkArea.prefix + id,
        ] {
            let folder = root.appendingPathComponent(name)
            try files.createDirectory(at: folder, withIntermediateDirectories: false)
            try write("old", folder.appendingPathComponent("asset.png"))
        }
        let before = try OperationFixture.contents(root)
        XCTAssertEqual(EditorWorkAreaRecovery.cleanUp(below: root), .init())
        XCTAssertEqual(try OperationFixture.contents(root), before)
    }
    func testForeignContentStaysWithItsFoldersAndTheProof() throws {
        var area: EditorWorkArea? = newArea()
        let content = try fill(area!)
        area = nil
        let place = content[0].deletingLastPathComponent()
        let outside = root.appendingPathComponent("outside")
        try files.createDirectory(at: outside, withIntermediateDirectories: false)
        let target = outside.appendingPathComponent("asset.png")
        try write("mine", target)
        // Beside the files of Wupsy, on every level.
        var kept = [
            place.appendingPathComponent("note.txt"),
            content[0].appendingPathComponent("note.png"),
            content[2].appendingPathComponent("assets/mine.png"),
            content[3].appendingPathComponent("new.txt"),
        ]
        for url in kept { try write("mine", url) }
        // Links, also in the place of something Wupsy creates.
        let links = [
            place.appendingPathComponent("wupsy-editor-aaaaaa"),
            content[1].appendingPathComponent("asset.png"),
        ]
        try files.createSymbolicLink(at: links[0], withDestinationURL: outside)
        try files.createSymbolicLink(at: links[1], withDestinationURL: target)
        // A file that someone gave a second name.
        let shared = place.appendingPathComponent("wupsy-editor-bbbbbb/asset.png")
        try files.createDirectory(
            at: shared.deletingLastPathComponent(), withIntermediateDirectories: false)
        try write("shared", shared)
        try files.linkItem(at: shared, to: outside.appendingPathComponent("second"))
        kept.append(shared)

        let report = EditorWorkAreaRecovery.cleanUp(below: root)
        XCTAssertEqual(report.kept, [place.lastPathComponent: .foreign])
        for url in kept { XCTAssertTrue(files.fileExists(atPath: url.path), url.path) }
        for url in links { XCTAssertNoThrow(try files.destinationOfSymbolicLink(atPath: url.path)) }
        XCTAssertEqual(try Data(contentsOf: target), Data("mine".utf8))
        // Everything else is gone, and the proof is still there.
        let left = try OperationFixture.contents(place).filter { !$0.value.isEmpty }.keys
        XCTAssertEqual(
            Set(left),
            Set(kept.map { String($0.path.dropFirst(place.path.count + 1)) } + ["owner.json"]))
        try assertKept(.foreign)
        for url in kept + links { try files.removeItem(at: url) }
        XCTAssertEqual(
            EditorWorkAreaRecovery.cleanUp(below: root).removed, [place.lastPathComponent])
        XCTAssertTrue(files.fileExists(atPath: target.path))
    }
    func testALinkInThePlaceOfAnAreaStays() throws {
        let place = try orphan()
        let moved = root.appendingPathComponent("moved")
        try files.moveItem(at: place, to: moved)
        try files.createSymbolicLink(at: place, withDestinationURL: moved)
        try assertKept(.unproven)
    }
    func testMissingRightsPostponeTheCleanup() throws {
        let place = try orphan()
        let folder = try XCTUnwrap(
            files.contentsOfDirectory(at: place, includingPropertiesForKeys: nil).first {
                $0.lastPathComponent.hasPrefix("wupsy-editor-")
            })
        let owner = place.appendingPathComponent(EditorWorkArea.ownerName)
        chmod(owner.path, 0)
        XCTAssertEqual(EditorWorkAreaRecovery.cleanUp(below: root).kept.map(\.value), [.storage])
        chmod(owner.path, 0o600)
        chmod(folder.path, 0o500)
        try {
            let report = EditorWorkAreaRecovery.cleanUp(below: root)
            XCTAssertEqual(report.kept.map(\.value), [.storage])
            XCTAssertEqual(try files.contentsOfDirectory(atPath: folder.path).count, 1)
            XCTAssertTrue(files.fileExists(atPath: owner.path))
        }()
        chmod(folder.path, 0o700)
        XCTAssertEqual(EditorWorkAreaRecovery.cleanUp(below: root).removed.count, 1)
        // The temporary folder itself.
        _ = try orphan()
        chmod(root.path, 0o500)
        let report = EditorWorkAreaRecovery.cleanUp(below: root)
        chmod(root.path, 0o700)
        XCTAssertEqual(report.kept.map(\.value), [.storage])
    }
    func testNothingIsStagedWhereNoAreaCanBeCreated() throws {
        chmod(root.path, 0o500)
        XCTAssertThrowsError(try newArea().makeGenerationFolder())
        XCTAssertThrowsError(try newArea().makeDraftStaging())
        chmod(root.path, 0o700)
        XCTAssertEqual(try names(), [])
        XCTAssertEqual(
            EditorWorkAreaRecovery.cleanUp(below: root.appendingPathComponent("missing")), .init())
    }

    // MARK: The tests themselves

    func testSettingsOfTestsStayInTheirFolder() throws {
        let domain = testDomain("Example")
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defaults.set(1, forKey: "value")
        XCTAssertTrue(defaults.synchronize())
        XCTAssertTrue(domain.hasPrefix(TestTemporaryFolder.url.path + "/Preferences/"))
        XCTAssertTrue(files.fileExists(atPath: domain + ".plist"))

        // A plain name would leave a file in the preferences folder of the user.
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for file in try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        where file.pathExtension == "swift" && file.path != #filePath {
            let text = try String(contentsOf: file, encoding: .utf8)
            var names = Set(["preferenceDomain:"])
            for match in text.matches(of: #/UserDefaults\(suiteName: ([A-Za-z]+)\)/#) {
                names.insert(match.1 + " =")
            }
            for name in names {
                for value in [" \"[^\"]", " UUID\\(\\)"] {
                    XCTAssertNil(
                        text.range(of: "\\b" + name + value, options: .regularExpression),
                        "\(file.lastPathComponent): \(name) needs testDomain")
                }
            }
            XCTAssertFalse(text.contains("UserDefaults(suiteName: \""), file.lastPathComponent)
        }
    }
    func testTestsStageInAFolderOfTheirOwn() throws {
        let folder = ProductPaths.current.temporaryRoot
        let user = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath()
        XCTAssertEqual(folder.deletingLastPathComponent().path, user.path)
        XCTAssertTrue(TestTemporaryFolder.isOwn(folder, below: user))
        XCTAssertEqual(files.temporaryDirectory, folder)
        // Nothing else is ever accepted, because the folder is removed at the end.
        for other in [
            user, user.deletingLastPathComponent(), root!, folder.appendingPathComponent("x"),
            URL(fileURLWithPath: folder.path + "/../" + folder.lastPathComponent),
            user.appendingPathComponent(TestTemporaryFolder.prefix),
            user.appendingPathComponent(TestTemporaryFolder.prefix + UUID().uuidString),
        ] {
            XCTAssertFalse(TestTemporaryFolder.isOwn(other, below: user), other.path)
        }
    }
}
