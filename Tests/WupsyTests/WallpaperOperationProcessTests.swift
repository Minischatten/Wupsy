import Darwin
import XCTest

@testable import Wupsy

/// A library folder with two wallpapers, a scene and a picture, and sources for more.
struct OperationFixture {
    private static let domain = testDomain("wallpaper-operation-tests")
    let root: URL
    var context: WupsyLaunchContext {
        .init(supportRoot: root, preferenceDomain: Self.domain)
    }
    var store: ManagedWallpaperStore {
        ManagedWallpaperStore(storage: root.appendingPathComponent("library.json"))
    }
    var wallpapers: URL { root.appendingPathComponent("Wallpapers") }
    var sources: URL { root.appendingPathComponent("sources") }
    var scene: URL { sources.appendingPathComponent("Scene") }
    var picture: URL { sources.appendingPathComponent("Picture.png") }
    var web: URL { sources.appendingPathComponent("Web") }

    /// Another place for the libraries, for checks on a volume of its own.
    static let volume = ProcessInfo.processInfo.environment["WUPSY_OPERATION_VOLUME"].map {
        URL(fileURLWithPath: $0)
    }
    init(_ root: URL? = nil) {
        self.root =
            root
            ?? (Self.volume ?? FileManager.default.temporaryDirectory.resolvingSymlinksInPath())
            .appendingPathComponent("wallpaper-operation-tests-" + UUID().uuidString)
    }
    @MainActor func fill() async throws {
        let files = FileManager.default
        for folder in [scene.appendingPathComponent("assets"), web] {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let image = try WSSImageImportTests().image(width: 12, height: 8)
        try image.write(to: picture)
        for name in ["a.png", "b.png", "c.png"] {
            try image.write(to: scene.appendingPathComponent("assets/" + name))
        }
        try EditorDraftSandbox.scene(["assets/a.png", "assets/b.png", "assets/c.png"]).encoded()
            .write(to: scene.appendingPathComponent("scene.wss.json"))
        try Data("<html></html>".utf8).write(to: web.appendingPathComponent("index.html"))
        for index in 0..<40 {
            let folder = web.appendingPathComponent("part \(index % 4)")
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            try EditorDraftSandbox.random(2000).write(
                to: folder.appendingPathComponent("\(index).bin"))
        }
        _ = try await store.importWallpaper(scene, existing: [])
        _ = try await store.importWallpaper(picture, existing: [])
    }
    /// A folder of its own for one case. Records and identities are created after this.
    func copy() throws -> OperationFixture {
        let result = OperationFixture()
        try FileManager.default.copyItem(at: root, to: result.root)
        return result
    }
    func delete() { try? FileManager.default.removeItem(at: root) }

    /// Every file below a folder with its content, folders with nothing.
    static func contents(_ folder: URL) throws -> [String: Data] {
        var result: [String: Data] = [:]
        guard let all = FileManager.default.enumerator(atPath: folder.path) else { return [:] }
        for case let path as String in all {
            let url = folder.appendingPathComponent(path)
            var info = stat()
            guard lstat(url.path, &info) == 0 else { continue }
            result[path] =
                info.st_mode & S_IFMT == S_IFREG ? try Data(contentsOf: url) : Data()
        }
        return result
    }
    /// The files of every wallpaper in the library.
    func listed() throws -> [UUID: [String: Data]] {
        var result: [UUID: [String: Data]] = [:]
        for item in try store.load() {
            result[item.id] = try Self.contents(URL(fileURLWithPath: item.root))
        }
        return result
    }
    /// Wallpaper folders, whether listed or not.
    func folders() throws -> Set<String> {
        var result: Set<String> = []
        for area in WallpaperOperation.areas {
            let names =
                (try? FileManager.default.contentsOfDirectory(
                    atPath: wallpapers.appendingPathComponent(area).path)) ?? []
            result.formUnion(names.filter { !$0.hasPrefix(".") }.map { area + "/" + $0 })
        }
        return result
    }
    /// Hidden folders and files of interrupted work, with their paths.
    func leftovers() throws -> [String] {
        try Self.contents(wallpapers).keys.filter {
            URL(fileURLWithPath: $0).lastPathComponent.hasPrefix(".")
        }.sorted()
    }
    func directories() throws -> Set<String> {
        Set(try store.load().compactMap { $0.managed?.directory })
    }
    @discardableResult
    func recover(systemStart: Date? = WallpaperOperationRecovery.systemStart())
        -> (start: WallpaperOperationRecovery.Report, later: WallpaperOperationRecovery.Report)
    {
        (
            WallpaperOperationRecovery.restoreRemovals(context: context),
            WallpaperOperationRecovery.cleanUp(context: context, systemStart: systemStart)
        )
    }
}

/// Ends real processes with SIGKILL at every transition of an import, a first save, a removal,
/// a regular save and of the recovery itself.
@MainActor final class WallpaperOperationProcessTests: XCTestCase {
    private static let variable = "WUPSY_WALLPAPER_OPERATION_CHILD"
    private struct Order: Codable {
        enum Task: String, Codable {
            case scene, picture, web, firstSave, draftSave, remove, save, recover
        }
        var task: Task
        /// The step at which the process ends itself; "wait" stops there instead.
        var end: String
        /// At which occurrence of it.
        var count = 1
        var waits = false
        var root = URL(fileURLWithPath: "/")
        var name: String { "\(task) \(end) \(count)" }
    }
    private static var template: OperationFixture!
    /// The clock refers to it without keeping it alive.
    private let manual = ManualDraftClock()

    override func setUp() async throws {
        guard ProcessInfo.processInfo.environment[Self.variable] == nil,
            Self.template == nil
        else { return }
        Self.template = OperationFixture()
        try await Self.template.fill()
    }
    override class func tearDown() {
        MainActor.assumeIsolated {
            template?.delete()
            template = nil
        }
    }

    // MARK: Child

    func testChildProcess() async throws {
        guard let text = ProcessInfo.processInfo.environment[Self.variable] else { return }
        // A child that never reaches its end must not block the parent.
        alarm(40)
        let order = try JSONDecoder().decode(Order.self, from: Data(text.utf8))
        let fixture = OperationFixture(order.root)
        nonisolated(unsafe) var seen = 0
        let point: @Sendable (String) -> Void = {
            guard $0 == order.end else { return }
            seen += 1
            guard seen == order.count else { return }
            if order.waits {
                try? Data().write(to: order.root.appendingPathComponent("ready"))
                while !FileManager.default.fileExists(
                    atPath: order.root.appendingPathComponent("go").path)
                {
                    usleep(2000)
                }
                return
            }
            Darwin.kill(getpid(), SIGKILL)
            while true { pause() }
        }
        let hook: @Sendable (WallpaperOperation.Step) -> Void = { point($0.rawValue) }
        try await WallpaperOperation.$hook.withValue(hook) {
            let store = fixture.store
            switch order.task {
            case .scene: _ = try await store.importWallpaper(fixture.scene, existing: [])
            case .picture: _ = try await store.importWallpaper(fixture.picture, existing: [])
            case .web:
                _ = try await store.importWallpaper(
                    fixture.web, existing: [], confirm: { _ in true })
            case .remove: _ = try await store.remove(try store.load()[0], existing: [])
            case .recover: fixture.recover()
            case .firstSave, .draftSave, .save:
                let library = DraftLibrary(try EditorDraftSandbox(order.root))
                library.open(clock: manual.clock)
                if order.task != .save {
                    try FileManager.default.copyItem(
                        at: fixture.picture,
                        to: fixture.root.appendingPathComponent("Example.png"))
                    await library.coordinator.newWallpaper()
                } else {
                    try await library.coordinator.open(wallpaperID: store.load()[0].id)
                    try library.enrich(try XCTUnwrap(library.windows.last).document)
                }
                if order.task == .draftSave {
                    try library.enrich(library.windows[0].document)
                    await manual.advance(2, library.drafts)
                    guard try DraftOnDisk.offered(library.box).count == 1 else { return }
                }
                library.manifestStep = { point("\($0)") }
                _ = await library.windows[0].document.save()
            }
        }
    }

    // MARK: Parent

    private static func launch(_ order: Order) throws -> Process {
        let process = Process()
        process.executableURL = try XCTUnwrap(Bundle.main.executableURL)
        process.arguments = [
            "-XCTest", "WupsyTests.WallpaperOperationProcessTests/testChildProcess",
            Bundle(for: Self.self).bundlePath,
        ]
        var environment = ProcessInfo.processInfo.environment
        for name in environment.keys where name.hasPrefix("XCTest") || name.hasPrefix("LLVM_") {
            environment[name] = nil
        }
        environment[Self.variable] = String(
            decoding: try JSONEncoder().encode(order), as: UTF8.self)
        process.environment = environment
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        return process
    }
    /// Runs a child to its end in a library of its own, several at once.
    private func kill(
        _ orders: [Order], from start: OperationFixture? = nil,
        _ check: (OperationFixture, Order) throws -> Void
    ) async throws {
        let start = start ?? Self.template!
        for first in stride(from: 0, to: orders.count, by: 6) {
            var running: [(OperationFixture, Order, Process)] = []
            for order in orders[first..<min(first + 6, orders.count)] {
                let fixture = try start.moved(for: order.task == .recover)
                var order = order
                order.root = fixture.root
                running.append((fixture, order, try Self.launch(order)))
            }
            for (fixture, order, process) in running {
                await Task.detached { process.waitUntilExit() }.value
                XCTAssertEqual(process.terminationReason, .uncaughtSignal, order.name)
                XCTAssertEqual(process.terminationStatus, SIGKILL, order.name)
                try check(fixture, order)
                fixture.delete()
            }
        }
    }
    /// What must hold after every recovery, whatever was interrupted.
    private func verify(
        _ fixture: OperationFixture, _ before: [UUID: [String: Data]], removed: UUID? = nil,
        added: Int, _ name: String, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let listed = try fixture.listed()
        for (id, files) in before where id != removed {
            XCTAssertEqual(listed[id], files, name, file: file, line: line)
        }
        XCTAssertEqual(
            listed.count, before.count + added - (removed == nil ? 0 : 1), name, file: file,
            line: line)
        XCTAssertTrue(listed.values.allSatisfy { !$0.isEmpty }, name, file: file, line: line)
        // No folder without an entry and no entry without a folder.
        XCTAssertEqual(
            try fixture.folders(), try fixture.directories(), name, file: file, line: line)
        XCTAssertEqual(
            try OperationFixture.contents(fixture.sources),
            try OperationFixture.contents(Self.template.sources), name, file: file, line: line)
    }
    /// The empty folder that remains if the process ends right after creating it or right
    /// before removing it. It goes after the next system start.
    private static let bare: Set<String> = ["folderCreated", "lockRemoved"]

    private func interrupt(
        _ task: Order.Task, before entry: [(String, Int)], after: [String]
    ) async throws {
        let before = try Self.template.listed()
        let orders = (entry + after.map { ($0, 1) }).map {
            Order(task: task, end: $0.0, count: $0.1)
        }
        try await kill(orders) { fixture, order in
            let committed = after.contains(order.end)
            XCTAssertFalse(try fixture.leftovers().isEmpty, order.name)
            let report = fixture.recover()
            try self.verify(fixture, before, added: committed ? 1 : 0, order.name)
            if Self.bare.contains(order.end) {
                XCTAssertEqual(report.later.kept.map(\.value), [.recent], order.name)
                XCTAssertEqual(try fixture.leftovers().count, 1, order.name)
                fixture.recover(systemStart: Date(timeIntervalSinceNow: 7200))
            } else {
                XCTAssertEqual(report.later.finished.count, 1, order.name)
                XCTAssertTrue(report.later.kept.isEmpty, order.name)
            }
            XCTAssertEqual(try fixture.leftovers(), [], order.name)
            XCTAssertEqual(fixture.recover().later, .init(), order.name)
            try self.verify(fixture, before, added: committed ? 1 : 0, order.name)
        }
    }
    private static let creating: [(String, Int)] = [
        ("folderCreated", 1), ("lockCreated", 1), ("recordPartlyWritten", 1),
        ("recordWritten", 1), ("recordPublished", 1),
    ]
    private static let publishing: [(String, Int)] = [
        ("recordPartlyWritten", 2), ("recordWritten", 2), ("recordPublished", 2),
        ("contentRecorded", 1), ("published", 1),
    ]
    private static let ending = [
        "libraryWritten", "librarySettled", "recordRemoved", "lockRemoved",
    ]

    func testKilledImportOfAScene() async throws {
        try await interrupt(
            .scene, before: Self.creating + [("copying", 1), ("copying", 3)] + Self.publishing,
            after: Self.ending)
    }
    func testKilledImportOfAPicture() async throws {
        try await interrupt(
            .picture, before: [("recordPublished", 1), ("contentRecorded", 1), ("published", 1)],
            after: Self.ending)
    }
    func testKilledImportOfAWebProject() async throws {
        try await interrupt(
            .web, before: [("recordPublished", 1), ("contentRecorded", 1), ("published", 1)],
            after: Self.ending)
    }
    func testKilledFirstSave() async throws {
        try await interrupt(
            .firstSave, before: Self.creating + Self.publishing, after: Self.ending)
    }

    /// The draft is still offered afterwards and can be saved as a wallpaper.
    func testKilledFirstSaveKeepsTheDraft() async throws {
        let before = try Self.template.listed()
        for step in ["recordPublished", "contentRecorded", "published"] {
            var interrupted: OperationFixture!
            try await kill([.init(task: .draftSave, end: step)]) { fixture, _ in
                interrupted = try fixture.moved(for: true)
            }
            defer { interrupted.delete() }
            interrupted.recover()
            try verify(interrupted, before, added: 0, step)
            XCTAssertEqual(try interrupted.leftovers(), [], step)
            let library = DraftLibrary(try EditorDraftSandbox(interrupted.root))
            let id = try XCTUnwrap(library.box.store().draftIDs().first)
            library.open(clock: manual.clock)
            _ = try await library.coordinator.restoreDraft(id)
            let saved = await library.windows[0].document.save()
            XCTAssertTrue(saved, step)
            try verify(interrupted, before, added: 1, step)
            XCTAssertEqual(try interrupted.leftovers(), [], step)
            library.coordinator.shutdown()
            await library.coordinator.finishTermination()
        }
    }

    func testKilledRemoval() async throws {
        let before = try Self.template.listed()
        let id = try Self.template.store.load()[0].id
        // Until the library has changed, the wallpaper comes back in full.
        try await kill(
            (Self.creating + [("taken", 1)]).map { .init(task: .remove, end: $0.0, count: $0.1) }
        ) { fixture, order in
            let taken = order.end == "taken"
            XCTAssertEqual(
                try fixture.folders() == fixture.directories(), !taken, order.name)
            let report = fixture.recover(systemStart: Date(timeIntervalSinceNow: 7200))
            // Before the library is read, not some time later.
            XCTAssertEqual(report.start.restored.count, taken ? 1 : 0, order.name)
            try self.verify(fixture, before, added: 0, order.name)
            XCTAssertEqual(try fixture.leftovers(), [], order.name)
        }
        // Afterwards the removal is completed.
        let after = [
            ("libraryWritten", 1), ("librarySettled", 1), ("discardMarked", 1),
            ("entryRemoved", 1), ("entryRemoved", 3), ("discardRemoved", 1),
            ("recordRemoved", 1), ("lockRemoved", 1),
        ]
        try await kill(after.map { .init(task: .remove, end: $0.0, count: $0.1) }) {
            fixture, order in
            let report = fixture.recover(systemStart: Date(timeIntervalSinceNow: 7200))
            XCTAssertEqual(report.start.restored, [], order.name)
            try self.verify(fixture, before, removed: id, added: 0, order.name)
            XCTAssertEqual(try fixture.leftovers(), [], order.name)
        }
    }

    /// The recovery ends in the middle of its own work, and a second one finishes it.
    func testKilledRecovery() async throws {
        let before = try Self.template.listed()
        let id = try Self.template.store.load()[0].id
        let cases: [(Order.Task, String, UUID?, [(String, Int)])] = [
            (
                .scene, "published", nil,
                [
                    ("withdrawn", 1), ("entryRemoved", 1), ("entryRemoved", 3),
                    ("discardRemoved", 1), ("recordRemoved", 1), ("lockRemoved", 1),
                ]
            ),
            (.web, "contentRecorded", nil, [("discardMarked", 1), ("entryRemoved", 20)]),
            (.scene, "libraryWritten", nil, [("recordRemoved", 1)]),
            (.remove, "taken", nil, [("returned", 1), ("recordRemoved", 1)]),
            (
                .remove, "libraryWritten", id,
                [("librarySettled", 1), ("discardMarked", 1), ("entryRemoved", 2)]
            ),
        ]
        for (task, end, removed, steps) in cases {
            nonisolated(unsafe) var interrupted: OperationFixture?
            for (step, count) in steps {
                // The first interruption for every second one: identities do not survive a copy.
                try await kill([.init(task: task, end: end)]) { fixture, _ in
                    interrupted = try fixture.moved(for: true)
                }
                try await kill([.init(task: .recover, end: step, count: count)], from: interrupted)
                { fixture, order in
                    let name = "\(task) \(end), \(order.name)"
                    fixture.recover(systemStart: Date(timeIntervalSinceNow: 7200))
                    try self.verify(
                        fixture, before, removed: removed,
                        added: task != .remove && end == "libraryWritten" ? 1 : 0, name)
                    XCTAssertEqual(try fixture.leftovers(), [], name)
                }
            }
        }
    }

    /// Ended from outside while a large folder is copied, at no chosen point.
    func testKilledInTheMiddleOfACopy() async throws {
        let fixture = try Self.template.copy()
        defer { fixture.delete() }
        for index in 0..<4000 {
            try Data("\(index)".utf8).write(
                to: fixture.web.appendingPathComponent("part 0/more \(index).txt"))
        }
        let source = try OperationFixture.contents(fixture.web)
        let before = try fixture.listed()
        let process = try Self.launch(.init(task: .web, end: "never", root: fixture.root))
        defer { if process.isRunning { process.terminate() } }
        var copied = 0
        while process.isRunning, copied < 200 {
            copied =
                try fixture.leftovers().first.map {
                    try OperationFixture.contents(
                        fixture.wallpapers.appendingPathComponent($0)
                    ).count
                } ?? 0
        }
        Darwin.kill(process.processIdentifier, SIGKILL)
        await Task.detached { process.waitUntilExit() }.value
        XCTAssertEqual(process.terminationReason, .uncaughtSignal)
        let payload = try XCTUnwrap(fixture.leftovers().first)
        let count = try OperationFixture.contents(
            fixture.wallpapers.appendingPathComponent(payload + "/payload")
        ).count
        XCTAssertGreaterThan(count, 100)
        XCTAssertLessThan(count, source.count)
        XCTAssertEqual(fixture.recover().later.finished.count, 1)
        XCTAssertEqual(try fixture.listed(), before)
        XCTAssertEqual(try fixture.folders(), try fixture.directories())
        XCTAssertEqual(try fixture.leftovers(), [])
        XCTAssertEqual(try OperationFixture.contents(fixture.web), source)
    }

    func testKilledRegularSaveLeavesNoTemporaryFiles() async throws {
        let id = try Self.template.store.load()[0].id
        let before = try Self.template.listed()
        try await kill(
            [
                ("assetPartialWrite", 1), ("assetPublish", 2), ("partialWrite", 1),
                ("beforeCommit", 1), ("replace", 1),
            ].map { .init(task: .save, end: $0.0, count: $0.1) }
        ) { fixture, order in
            let left = try fixture.leftovers()
            XCTAssertEqual(left.count, 1, order.name)
            let listed = try fixture.listed()[id]!
            let report = fixture.recover().later
            XCTAssertEqual(report.finished, left, order.name)
            XCTAssertEqual(try fixture.leftovers(), [], order.name)
            // Only the temporary file is gone, and the scene is the one before the save.
            XCTAssertEqual(
                try fixture.listed()[id],
                listed.filter { !URL(fileURLWithPath: $0.key).lastPathComponent.hasPrefix(".") },
                order.name)
            XCTAssertEqual(
                try fixture.listed()[id]!["scene.wss.json"], before[id]!["scene.wss.json"])
            _ = try WSSEditorProjectLoader.read(try fixture.store.load()[0])
        }
    }

    /// Another process works, this one tidies up: nothing it holds may be touched.
    func testRunningOperationsOfAnotherProcess() async throws {
        let before = try Self.template.listed()
        let id = try Self.template.store.load()[0].id
        for (task, end) in [
            (Order.Task.scene, "copying"), (.scene, "published"), (.firstSave, "contentRecorded"),
            (.remove, "taken"), (.remove, "libraryWritten"), (.save, "assetPublish"),
            (.save, "beforeCommit"),
        ] {
            let name = "\(task) \(end)"
            let fixture = try Self.template.copy()
            defer { fixture.delete() }
            let process = try Self.launch(
                .init(task: task, end: end, waits: true, root: fixture.root))
            defer { if process.isRunning { process.terminate() } }
            let ready = fixture.root.appendingPathComponent("ready").path
            for _ in 0..<4000 where !FileManager.default.fileExists(atPath: ready) {
                try await Task.sleep(for: .milliseconds(5))
            }
            let state = try OperationFixture.contents(fixture.wallpapers)
            let report = fixture.recover(systemStart: Date(timeIntervalSinceNow: 7200))
            XCTAssertEqual(report.later.kept.map(\.value), [.running], name)
            XCTAssertEqual(report.later.finished + report.start.finished, [], name)
            XCTAssertEqual(try OperationFixture.contents(fixture.wallpapers), state, name)
            try Data().write(to: fixture.root.appendingPathComponent("go"))
            await Task.detached { process.waitUntilExit() }.value
            XCTAssertEqual(process.terminationStatus, 0, name)
            XCTAssertEqual(try fixture.leftovers(), [], name)
            if task != .save {
                try verify(
                    fixture, before, removed: task == .remove ? id : nil,
                    added: task == .remove ? 0 : 1, name)
            }
        }
    }

    /// Two processes tidy up the same leftovers, one stopped in the middle of it.
    func testSimultaneousRecoveries() async throws {
        let before = try Self.template.listed()
        try await kill([.init(task: .scene, end: "published")]) { fixture, order in
            var order = order
            order.task = .recover
            order.end = "entryRemoved"
            order.waits = true
            let process = try Self.launch(order)
            let ready = fixture.root.appendingPathComponent("ready").path
            for _ in 0..<8000 where !FileManager.default.fileExists(atPath: ready) { usleep(2000) }
            XCTAssertTrue(fixture.recover().later.skipped)
            try Data().write(to: fixture.root.appendingPathComponent("go"))
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0)
            try self.verify(fixture, before, added: 0, "simultaneous")
            XCTAssertEqual(try fixture.leftovers(), [])
        }
    }
}

extension OperationFixture {
    /// The same folders under a new path, or a copy of them.
    fileprivate func moved(for reuse: Bool) throws -> OperationFixture {
        guard reuse else { return try copy() }
        let result = OperationFixture()
        try FileManager.default.moveItem(at: root, to: result.root)
        return result
    }
}
