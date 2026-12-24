import AppKit
import Darwin
import XCTest

@testable import Wupsy

/// The three cleanups together: files of saved wallpapers, interrupted library operations and
/// work folders of editors. Library, drafts and settings share one folder as in the app, real
/// processes end with SIGKILL, and every start runs the startup of the app.
@MainActor final class ResourceCleanupIntegrationTests: XCTestCase {
    private static let variable = "WUPSY_CLEANUP_INTEGRATION_CHILD"
    private struct Order: Codable {
        enum Task: String, Codable {
            /// Edits, saves, undoes and leaves unsaved changes with drafts.
            case edit
            /// The same, then an operation of the library that ends or stops at `step`.
            case scene, web, remove, firstSave, save
            /// A start that restores and saves every draft.
            case restore
        }
        var task: Task
        var step = ""
        var count = 1
        /// Stops at `step`, or with open editors, reports "ready" and goes on after "go".
        var waits = false
        var root = URL(fileURLWithPath: "/")
        var temporary = URL(fileURLWithPath: "/")
        /// Others have the same wallpaper open.
        var shared = false
        var name = UUID().uuidString
        var text: String { "\(task) \(step) \(count)" }
    }
    private typealias Child = (order: Order, process: Process)
    private static var template: OperationFixture!
    private let files = FileManager.default
    private let manual = ManualDraftClock()
    private var folder: URL!
    private var domains: [String] = []
    private var isChild: Bool { ProcessInfo.processInfo.environment[Self.variable] != nil }

    override func setUp() async throws {
        guard !isChild else { return }
        if Self.template == nil {
            let fixture = OperationFixture()
            try await fixture.fill()
            // Two scenes with a picture of their own beside the plain picture.
            try files.copyItem(at: fixture.picture, to: fixture.root.appending(path: "Example.png"))
            _ = try await fixture.store.importWallpaper(fixture.scene, existing: [])
            Self.template = fixture
        }
        folder = files.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("cleanup-integration-" + UUID().uuidString)
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
    }
    override func tearDown() async throws {
        for domain in domains { UserDefaults().removePersistentDomain(forName: domain) }
        if let folder { try files.removeItem(at: folder) }
    }
    override class func tearDown() {
        MainActor.assumeIsolated {
            template?.delete()
            template = nil
        }
    }

    // MARK: Shared by both sides

    private static func library(_ root: URL) throws -> DraftLibrary {
        let box = try EditorDraftSandbox(root)
        box.support = root
        return DraftLibrary(box)
    }
    private static func scenes(_ library: DraftLibrary) throws -> [Wallpaper] {
        try library.items().filter { $0.kind == .scene }
    }
    /// What the app does at its start, in the same order.
    private func start(_ root: URL, _ temporary: URL, domain: String) throws
        -> (WallpaperOperationRecovery.Report, EditorWorkAreaRecovery.Report)
    {
        let context = WupsyLaunchContext(supportRoot: root, preferenceDomain: domain)
        try WupsyStartup.run(context: context) {}
        return (
            WallpaperOperationRecovery.cleanUp(context: context),
            EditorWorkAreaRecovery.cleanUp(below: temporary)
        )
    }
    private static func replacePicture(_ document: WSSEditorDocument, _ width: Int) async throws {
        let image = try WSSImageGeneration(
            bytes: WSSImageImportTests().image(width: width, height: 9), width: width, height: 9)
        try await document.installImage(image, replacing: document.identity.layers[0].id)
    }
    private static func fades(_ document: WSSEditorDocument, _ value: Float) throws {
        try document.setImage(.opacity, value: value, layer: document.identity.layers[0].id)
    }
    /// Files in the folder of a scene that its manifest does not name.
    private static func unused(_ item: Wallpaper) throws -> Set<String> {
        let root = URL(fileURLWithPath: item.root)
        let names = try OperationFixture.contents(root).filter { !$0.value.isEmpty }.keys
        let scene = try WSSSceneDocumentV1.decode(
            data: Data(contentsOf: root.appendingPathComponent("scene.wss.json")))
        return Set(names).subtracting(scene.referencedPaths).subtracting(["scene.wss.json"])
    }
    /// Saves with replaced files, with Undo and with Redo. Nothing unused stays behind, except
    /// while the wallpaper is open elsewhere.
    private static func edit(
        _ library: DraftLibrary, _ document: WSSEditorDocument, shared: Bool = false
    ) async throws {
        let id = document.project.handle.id
        func save(_ line: Int = #line) async throws {
            guard await document.save() else { throw Failure(line: line) }
            let item = try XCTUnwrap(library.items().first { $0.id == id })
            guard try shared || unused(item).isEmpty,
                try library.content(of: item) == DraftLibrary.content(document)
            else { throw Failure(line: line) }
        }
        let original = try DraftLibrary.content(document)
        try library.enrich(document)
        try await save()
        try await replacePicture(document, 14)
        try library.enrich(document)
        try await save()
        let last = try DraftLibrary.content(document)
        while document.undoManager.canUndo { document.undoManager.undo() }
        guard try DraftLibrary.content(document) == original else { throw Failure(line: #line) }
        try await save()
        while document.undoManager.canRedo { document.undoManager.redo() }
        guard try DraftLibrary.content(document) == last else { throw Failure(line: #line) }
        try await save()
    }
    private struct Failure: Error { let line: Int }
    private static func preview(_ document: WSSEditorDocument) async -> Bool {
        // A restored draft starts without a history.
        guard document.undoManager.canUndo else {
            document.requestPreview()
            await document.waitForPreview()
            return document.preparationError == nil
        }
        let revision = document.previewRevision
        document.undoManager.undo()
        document.requestPreview()
        await document.waitForPreview()
        document.undoManager.redo()
        document.requestPreview()
        await document.waitForPreview()
        return document.preparationError == nil && document.previewRevision != revision
    }

    // MARK: Child

    func testChildProcess() async throws {
        guard let text = ProcessInfo.processInfo.environment[Self.variable] else { return }
        // A child that never reaches its end must not block the parent.
        alarm(60)
        let order = try JSONDecoder().decode(Order.self, from: Data(text.utf8))
        let place = order.temporary
        ProductPaths.testTemporaryRoot = { place }
        let mark: @Sendable (String, Data) -> Void = { name, data in
            try? data.write(
                to: order.temporary.deletingLastPathComponent().appendingPathComponent(
                    order.name + "." + name), options: .atomic)
        }
        do {
            try await run(order, mark)
            mark("done", Data())
        } catch {
            mark("failed", Data("\(error)".utf8))
        }
    }
    private func run(_ order: Order, _ mark: @escaping @Sendable (String, Data) -> Void)
        async throws
    {
        let go = order.temporary.deletingLastPathComponent().appendingPathComponent(
            order.name + ".go"
        ).path
        nonisolated(unsafe) var seen = 0
        let point: @Sendable (String) -> Void = {
            guard $0 == order.step else { return }
            seen += 1
            guard seen == order.count else { return }
            if order.waits {
                mark("ready", Data())
                while !FileManager.default.fileExists(atPath: go) { usleep(2000) }
                return
            }
            Darwin.kill(getpid(), SIGKILL)
            while true { pause() }
        }
        let library = try Self.library(order.root)
        if order.task == .restore {
            library.open(clock: manual.clock)
            var contents: [String] = []
            for id in try library.box.store().draftIDs() {
                _ = try await library.coordinator.restoreDraft(id)
                let document = try XCTUnwrap(library.windows.last).document
                contents.append(try DraftLibrary.content(document))
                guard await Self.preview(document), await document.save() else {
                    throw Failure(line: #line)
                }
            }
            await manual.advance(2, library.drafts)
            await library.settle()
            mark("contents", try JSONEncoder().encode(contents.sorted()))
            for window in library.windows { await window.userCloses() }
            library.coordinator.shutdown()
            await library.coordinator.finishTermination()
            library.windows = []
            return EditorWorkArea.shared.release()
        }
        library.open(clock: manual.clock)
        let first = try Self.scenes(library)[0]
        try await library.coordinator.open(wallpaperID: first.id)
        let saved = try XCTUnwrap(library.windows.last).document
        try await Self.edit(library, saved, shared: order.shared)
        // Unsaved changes in the saved wallpaper and in one that was never saved.
        try await Self.replacePicture(saved, 17)
        try library.enrich(saved)
        try Self.fades(saved, 0.37)
        await library.coordinator.newWallpaper()
        let new = try XCTUnwrap(library.windows.last).document
        try library.enrich(new)
        try Self.fades(new, 0.61)
        await manual.advance(2, library.drafts)
        await library.settle()
        mark(
            "contents",
            try JSONEncoder().encode([saved, new].map { try DraftLibrary.content($0) }.sorted()))
        let fixture = OperationFixture(order.root)
        let hook: @Sendable (WallpaperOperation.Step) -> Void = { point($0.rawValue) }
        try await WallpaperOperation.$hook.withValue(hook) {
            switch order.task {
            case .edit, .restore: point("")
            case .scene: _ = try await fixture.store.importWallpaper(fixture.scene, existing: [])
            case .web:
                _ = try await fixture.store.importWallpaper(
                    fixture.web, existing: [], confirm: { _ in true })
            case .remove:
                _ = try await fixture.store.remove(
                    XCTUnwrap(library.items().first { $0.kind == .image }), existing: [])
            case .firstSave: guard await new.save() else { throw Failure(line: #line) }
            case .save:
                library.manifestStep = { point("\($0)") }
                guard await saved.save() else { throw Failure(line: #line) }
            }
        }
        // Whatever other processes did meanwhile, everything is still there.
        for document in [saved, new] {
            for generation in document.state.sessionAssets.values { _ = try generation.read() }
            guard await Self.preview(document) else { throw Failure(line: #line) }
        }
        while saved.undoManager.canUndo { saved.undoManager.undo() }
        saved.requestPreview()
        await saved.waitForPreview()
        guard saved.preparationError == nil else { throw Failure(line: #line) }
        while saved.undoManager.canRedo { saved.undoManager.redo() }
        mark("checked", Data())
        for document in [saved, new] where document.isDirty {
            guard await document.save() else { throw Failure(line: #line) }
        }
    }

    // MARK: Parent

    /// A place with a library and a temporary folder.
    private func place() throws -> (root: URL, temporary: URL) {
        let base = folder.appendingPathComponent(UUID().uuidString)
        let temporary = base.appendingPathComponent("temporary")
        try files.createDirectory(at: temporary, withIntermediateDirectories: true)
        let root = base.appendingPathComponent("Wupsy")
        try files.copyItem(at: Self.template.root, to: root)
        return (root, temporary)
    }
    private func domain() -> String {
        let name = "cleanup-integration-tests." + UUID().uuidString
        domains.append(name)
        return name
    }
    private func launch(_ order: Order, _ place: (root: URL, temporary: URL)) throws -> Child {
        var order = order
        order.root = place.root
        order.temporary = place.temporary
        let process = Process()
        process.executableURL = try XCTUnwrap(Bundle.main.executableURL)
        process.arguments = [
            "-XCTest", "WupsyTests.ResourceCleanupIntegrationTests/testChildProcess",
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
        return (order, process)
    }
    private func file(_ child: Child, _ name: String) -> URL {
        child.order.temporary.deletingLastPathComponent().appendingPathComponent(
            child.order.name + "." + name)
    }
    private func ready(_ child: Child, line: UInt = #line) async throws {
        while child.process.isRunning, !files.fileExists(atPath: file(child, "ready").path) {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(child.process.isRunning, failure(child), line: line)
    }
    private func failure(_ child: Child) -> String {
        child.order.text + " "
            + ((try? String(contentsOf: file(child, "failed"), encoding: .utf8)) ?? "")
    }
    private func go(_ child: Child) throws { try Data().write(to: file(child, "go")) }
    private func end(_ child: Child, killed: Bool, line: UInt = #line) async {
        let process = child.process
        await Task.detached { process.waitUntilExit() }.value
        XCTAssertEqual(
            process.terminationReason, killed ? .uncaughtSignal : .exit, failure(child), line: line)
        if killed { XCTAssertEqual(process.terminationStatus, SIGKILL, line: line) }
        XCTAssertEqual(
            files.fileExists(atPath: file(child, "done").path), !killed, failure(child), line: line)
    }
    private func contents(_ child: Child) throws -> [String] {
        try JSONDecoder().decode([String].self, from: Data(contentsOf: file(child, "contents")))
    }
    private func drafts(_ root: URL) throws -> [String: Data] {
        try OperationFixture.contents(root.appendingPathComponent(EditorDraftStore.folderName))
    }
    /// Every entry has its folder, every folder its entry, and every scene its files.
    private func verify(_ root: URL, _ text: String, line: UInt = #line) async throws {
        let fixture = OperationFixture(root)
        XCTAssertEqual(try fixture.leftovers(), [], text, line: line)
        XCTAssertEqual(try fixture.folders(), try fixture.directories(), text, line: line)
        XCTAssertEqual(
            try OperationFixture.contents(fixture.sources),
            try OperationFixture.contents(Self.template.sources), text, line: line)
        for item in try fixture.store.load() where item.kind == .scene {
            _ = try await WSSStaticPreparation.shared.prepare(item)
            XCTAssertEqual(try Self.unused(item), [], text, line: line)
        }
    }
    /// The start after an abort, and then a process that restores and saves every draft.
    private func recover(_ child: Child, line: UInt = #line) async throws {
        let text = child.order.text
        let root = child.order.root
        let before = try drafts(root)
        let domain = domain()
        XCTAssertEqual(
            try files.contentsOfDirectory(atPath: child.order.temporary.path).count, 1, text,
            line: line)
        let report = try start(root, child.order.temporary, domain: domain)
        XCTAssertEqual(report.0.kept, [:], text, line: line)
        XCTAssertEqual(report.1.removed.count, 1, text, line: line)
        XCTAssertEqual(
            try files.contentsOfDirectory(atPath: child.order.temporary.path), [], text, line: line)
        XCTAssertEqual(try drafts(root), before, text, line: line)

        let next = try launch(
            .init(task: .restore), (root: root, temporary: child.order.temporary))
        await end(next, killed: false, line: line)
        XCTAssertEqual(try contents(next), try contents(child), text, line: line)
        XCTAssertEqual(try Self.library(root).box.store().draftIDs(), [], text, line: line)
        XCTAssertEqual(
            try files.contentsOfDirectory(atPath: child.order.temporary.path), [], text, line: line)
        if child.order.step == "afterCommit" {
            // The save was complete, only its cleanup is missing. The restored draft is a new
            // wallpaper, so the next save of this one does it.
            let library = try Self.library(root)
            library.open(clock: manual.clock)
            let item = try Self.scenes(library)[0]
            XCTAssertFalse(try Self.unused(item).isEmpty, text, line: line)
            try await library.coordinator.open(wallpaperID: item.id)
            let document = try XCTUnwrap(library.windows.last).document
            try Self.fades(document, 0.9)
            let saved = await document.save()
            XCTAssertTrue(saved, text, line: line)
            library.coordinator.shutdown()
            await library.coordinator.finishTermination()
        }
        try await verify(root, text, line: line)
        // What was restored and saved is what a further start finds.
        let last = try start(root, child.order.temporary, domain: domain)
        XCTAssertEqual(last.0, .init(), text, line: line)
        let library = try Self.library(root)
        let scenes = try Self.scenes(library).map { try library.content(of: $0) }
        for content in try contents(child) {
            XCTAssertTrue(scenes.contains(content), text, line: line)
        }
    }

    // MARK: Editing

    func testEditingAbortRestartAndRestore() async throws {
        let child = try launch(.init(task: .edit), place())
        await end(child, killed: true)
        XCTAssertEqual(try contents(child).count, 2)
        try await recover(child)
    }

    // MARK: Interrupted operations

    func testDraftsSurviveEveryInterruptedOperation() async throws {
        var orders: [Order] = []
        for step in ["copying", "published", "libraryWritten"] {
            orders.append(.init(task: .scene, step: step))
            orders.append(.init(task: .firstSave, step: step == "copying" ? "recordWritten" : step))
        }
        orders.append(.init(task: .web, step: "contentRecorded"))
        for step in ["taken", "libraryWritten", "entryRemoved"] {
            orders.append(.init(task: .remove, step: step))
        }
        for step in ["assetPublish", "beforeCommit", "afterCommit"] {
            orders.append(.init(task: .save, step: step))
        }
        for first in stride(from: 0, to: orders.count, by: 4) {
            let children = try orders[first..<min(first + 4, orders.count)].map {
                try launch($0, place())
            }
            for child in children {
                await end(child, killed: true)
                try await recover(child)
            }
        }
    }

    // MARK: Several processes

    /// Open editors, an import, a first save and a removal in processes of their own, while
    /// others start, clean up and save the same wallpaper.
    func testRunningWorkIsUntouchedByEveryCleanup() async throws {
        let place = try place()
        let orders = [
            Order(task: .edit, waits: true),
            Order(task: .scene, step: "copying", waits: true, shared: true),
            Order(task: .firstSave, step: "published", waits: true, shared: true),
            Order(task: .remove, step: "taken", waits: true, shared: true),
        ]
        // One after the other, because they all prepare the same wallpaper first.
        var children: [Child] = []
        for order in orders {
            children.append(try launch(order, place))
            try await ready(children.last!)
        }
        let dead = try launch(.init(task: .edit, shared: true), place)
        await end(dead, killed: true)
        let domain = domain()
        let library = try OperationFixture.contents(place.root)
        for round in 0..<3 {
            let report = try start(place.root, place.temporary, domain: domain)
            XCTAssertEqual(report.0.finished.count, 0)
            XCTAssertEqual(report.0.kept.count, 3, "\(report.0)")
            XCTAssertEqual(report.1.removed.count, round == 0 ? 1 : 0)
            XCTAssertEqual(report.1.kept.map(\.value), Array(repeating: .running, count: 4))
        }
        var now = try OperationFixture.contents(place.root)
        for name in now.keys where name.hasPrefix(".restore") { now[name] = nil }
        XCTAssertEqual(Set(now.keys), Set(library.keys.filter { !$0.hasPrefix(".restore") }))
        XCTAssertTrue(now.allSatisfy { library[$0.key] == $0.value })

        // Another editor saves other files in the wallpaper that is open everywhere.
        let mine = try Self.library(place.root)
        mine.open(clock: manual.clock)
        let item = try Self.scenes(mine)[0]
        let kept = try OperationFixture.contents(URL(fileURLWithPath: item.root))
        try await mine.coordinator.open(wallpaperID: item.id)
        let document = try XCTUnwrap(mine.windows.last).document
        try await Self.replacePicture(document, 21)
        try mine.enrich(document)
        let saved = await document.save()
        XCTAssertTrue(saved)
        let after = try OperationFixture.contents(URL(fileURLWithPath: item.root))
        for (name, bytes) in kept where name != "scene.wss.json" {
            XCTAssertEqual(after[name], bytes, name)
        }
        document.undoManager.undo()
        document.undoManager.undo()
        let undone = await document.save()
        XCTAssertTrue(undone)
        for window in mine.windows { window.close() }
        mine.coordinator.shutdown()
        await mine.coordinator.finishTermination()

        // The others finish. Their own save of the changed wallpaper is refused as a conflict,
        // and everything before it worked.
        // The removal comes first: it has read the library list already, and nothing merges the
        // lists of two processes.
        for child in children.reversed() {
            try go(child)
            await Task.detached { child.process.waitUntilExit() }.value
            XCTAssertTrue(
                files.fileExists(atPath: file(child, "checked").path), failure(child))
        }
        XCTAssertEqual(try mine.items().filter { $0.kind == .image }.count, 0)
        _ = try start(place.root, place.temporary, domain: domain)
        XCTAssertEqual(try OperationFixture(place.root).leftovers(), [])
        XCTAssertEqual(
            try OperationFixture(place.root).folders(),
            try OperationFixture(place.root).directories())
    }

    // MARK: Backup and restore

    func testBackupAndRestoreAfterCleanupsKeepTheDrafts() async throws {
        let place = try place()
        let domain = domain()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        let storage = place.root.appendingPathComponent("library.json")
        let archive = folder.appendingPathComponent("Library.wssbackup")
        // Edited several times, then ended with unsaved changes and an unfinished import.
        let child = try launch(.init(task: .scene, step: "published"), place)
        await end(child, killed: true)
        _ = try start(place.root, place.temporary, domain: domain)

        func saved() throws -> [UUID: [String: Data]] { try OperationFixture(place.root).listed() }
        let backedUp = try saved()
        let manifest = try await LibraryBackupCoordinator.perform(
            storage: storage, destination: archive,
            preferences: LibraryBackupPreferences(defaults: defaults), release: {},
            progress: { _ in })
        let descriptor = try LibraryBackupIO.input(archive)
        try LibraryBackupArchive.verify(fd: descriptor, expected: manifest)
        close(descriptor)

        // Changed after the backup, with files the backup does not have.
        let library = try Self.library(place.root)
        library.open(clock: manual.clock)
        let other = try Self.scenes(library)[1]
        try await library.coordinator.open(wallpaperID: other.id)
        try await Self.edit(library, try XCTUnwrap(library.windows.last).document)
        for window in library.windows { window.close() }
        library.coordinator.shutdown()
        await library.coordinator.finishTermination()
        XCTAssertNotEqual(try saved(), backedUp)

        let before = try drafts(place.root)
        XCTAssertFalse(before.isEmpty)
        let prepared = try await LibraryRestorePreparer(supportRoot: place.root).prepare(archive)
        try await LibraryRestorePublication.publish(
            prepared, context: .init(supportRoot: place.root, preferenceDomain: domain))
        let report = try start(place.root, place.temporary, domain: domain)
        XCTAssertEqual(report.0, .init())
        XCTAssertEqual(try saved(), backedUp)
        XCTAssertEqual(try drafts(place.root), before)

        // The restored wallpapers are edited, saved, cleaned up and loaded as before.
        let again = try Self.library(place.root)
        again.open(clock: manual.clock)
        try await again.coordinator.open(wallpaperID: other.id)
        try await Self.edit(again, try XCTUnwrap(again.windows.last).document)
        for window in again.windows { window.close() }
        again.coordinator.shutdown()
        await again.coordinator.finishTermination()
        let next = try launch(.init(task: .restore), place)
        await end(next, killed: false)
        XCTAssertEqual(try contents(next), try contents(child))
        XCTAssertEqual(try Self.library(place.root).box.store().draftIDs(), [])
        try await verify(place.root, "restored")
    }

    // MARK: Playback

    /// The wallpaper on the desktop is edited and saved through the same library as in the app.
    func testSavingTheWallpaperThatIsPlaying() async throws {
        let place = try place()
        let domain = domain()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defaults.set(false, forKey: "conserve")
        defaults.set(false, forKey: "pauseOnBattery")
        let screen = try XCTUnwrap(NSScreen.screens.first)
        func open() -> Library {
            Library(
                maintenance: MaintenanceCoordinator(),
                storage: place.root.appendingPathComponent("library.json"), defaults: defaults,
                restoreOnLaunch: false, targetScreens: { [screen] })
        }
        func apply(_ library: Library, _ item: Wallpaper, line: UInt = #line) async {
            guard case .accepted = await library.apply(item).outcome else {
                return XCTFail("not accepted", line: line)
            }
            XCTAssertEqual(library.active?.id, item.id, line: line)
            XCTAssertEqual(library.renderers.count, 1, line: line)
        }
        let library = open()
        let item = try XCTUnwrap(library.items.first { $0.kind == .scene })
        await apply(library, item)
        let project = try WSSEditorProjectLoader.read(library.wallpaperForEditor(id: item.id))
        let helper = try Self.library(place.root)
        let document = WSSEditorDocument(
            project: project, save: { try await library.saveWSSManifest($0) })
        document.cleanUpResources = { await library.cleanUpWSSResources($0, basis: $1) }
        for width in 30..<36 {
            let old = try XCTUnwrap(library.renderers.first)
            try await Self.replacePicture(document, width)
            try helper.enrich(document)
            if width == 33 { document.undoManager.undo() }
            let saved = await document.save()
            XCTAssertTrue(saved)
            XCTAssertEqual(try Self.unused(item), [])
            XCTAssertEqual(library.active?.id, item.id)
            let renderer = try XCTUnwrap(library.renderers.first)
            XCTAssertFalse(renderer === old)
            XCTAssertTrue(old.stopped)
            XCTAssertFalse(renderer.stopped)
            XCTAssertTrue(renderer.window.isVisible)
            XCTAssertTrue(library.playbackStatus.isPlaying, "\(library.playbackStatus)")
            // Loads the files again, as another quality does.
            if width == 34 { await apply(library, item) }
        }
        while document.undoManager.canUndo { document.undoManager.undo() }
        let undone = await document.save()
        XCTAssertTrue(undone)
        XCTAssertEqual(try Self.unused(item), [])
        XCTAssertTrue(library.playbackStatus.isPlaying)
        document.close()
        library.stop()
        await library.stopAndDrainForMaintenance()

        _ = try start(place.root, place.temporary, domain: domain)
        let next = open()
        await apply(next, item)
        XCTAssertTrue(next.playbackStatus.isPlaying)
        next.stop()
        await next.stopAndDrainForMaintenance()
    }
}
