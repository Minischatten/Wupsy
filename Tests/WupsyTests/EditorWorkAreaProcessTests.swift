import Darwin
import XCTest

@testable import Wupsy

/// Ends real processes with SIGKILL while they create and use their work area and while they
/// remove the one of another process, and lets several run at the same time.
@MainActor final class EditorWorkAreaProcessTests: XCTestCase {
    private static let variable = "WUPSY_WORK_AREA_CHILD"
    private struct Order: Codable {
        enum Task: String, Codable { case edit, quit, cancelQuit, cleanUp }
        var task: Task
        /// The step at which the process ends itself. Empty: it runs to its end.
        var end = ""
        var count = 1
        /// Reports "ready" with an open editor and goes on after "go".
        var waits = false
        /// The library, and the temporary folder the process uses.
        var root = URL(fileURLWithPath: "/")
        var temporary = URL(fileURLWithPath: "/")
    }
    private static var template: URL!
    private var folder: URL!
    /// The clock refers to it without keeping it alive.
    private let manual = ManualDraftClock()
    private let files = FileManager.default
    private var isChild: Bool { ProcessInfo.processInfo.environment[Self.variable] != nil }

    override func setUp() async throws {
        guard !isChild else { return }
        if Self.template == nil {
            let library = DraftLibrary(try EditorDraftSandbox())
            try await library.fill()
            Self.template = library.box.root
        }
        folder = files.temporaryDirectory.appendingPathComponent("areas-" + UUID().uuidString)
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
    }
    override func tearDown() async throws {
        if let folder { try files.removeItem(at: folder) }
    }
    override class func tearDown() {
        MainActor.assumeIsolated {
            if let template { try? FileManager.default.removeItem(at: template) }
            template = nil
        }
    }

    // MARK: Child

    func testChildProcess() async throws {
        guard let text = ProcessInfo.processInfo.environment[Self.variable] else { return }
        // A child that never reaches its end must not block the parent.
        alarm(60)
        let order = try JSONDecoder().decode(Order.self, from: Data(text.utf8))
        let place = order.temporary
        ProductPaths.testTemporaryRoot = { place }
        nonisolated(unsafe) var seen = 0
        EditorWorkArea.hook = {
            guard $0.rawValue == order.end else { return }
            seen += 1
            if seen == order.count {
                Darwin.kill(getpid(), SIGKILL)
                while true { pause() }
            }
        }
        func report(_ name: String) throws {
            try Data().write(to: order.root.appendingPathComponent(name))
        }
        func wait() async throws {
            guard order.waits else { return }
            try report("ready")
            while !files.fileExists(atPath: order.root.appendingPathComponent("go").path) {
                try await Task.sleep(for: .milliseconds(2))
            }
        }
        if order.task == .cleanUp {
            try await wait()
            _ = EditorWorkAreaRecovery.cleanUp(below: place)
            return try report("done")
        }
        let library = DraftLibrary(try EditorDraftSandbox(order.root))
        library.open(clock: manual.clock)
        // A saved wallpaper and one that was never saved, both with new resources.
        try await library.openAll()
        await library.coordinator.newWallpaper()
        let documents = library.windows.map(\.document)
        guard documents.count == 3 else { return }
        for document in documents { try library.enrich(document) }
        // Files that only Undo needs, and originals kept for it after a save.
        documents[0].undoManager.undo()
        documents[0].undoManager.redo()
        guard await documents[0].save() else { return }
        await manual.advance(2, library.drafts)
        if order.task == .quit || order.task == .cancelQuit {
            library.answers = [{ .discard }, { order.task == .quit ? .discard : .cancel }]
            let approved = await library.coordinator.approveTermination()
            guard approved == (order.task == .quit) else { return }
            if approved {
                await library.coordinator.finishTermination()
                library.windows = []
                library.asked = []
                EditorWorkArea.shared.release()
                return try report("done")
            }
        }
        try await wait()
        // Everything is still there, whatever another process did in the meantime.
        for document in documents {
            for generation in document.state.sessionAssets.values { _ = try generation.read() }
            // The live preview reads the resources again.
            let revision = document.previewRevision
            document.undoManager.undo()
            document.requestPreview()
            await document.waitForPreview()
            document.undoManager.redo()
            document.requestPreview()
            await document.waitForPreview()
            guard document.preparationError == nil, document.previewRevision != revision else {
                return
            }
        }
        for document in documents where document.isDirty {
            guard await document.save() else { return }
        }
        try report("done")
    }

    // MARK: Parent

    private func launch(_ order: Order) throws -> (order: Order, process: Process) {
        var order = order
        order.root = folder.appendingPathComponent("library-" + UUID().uuidString)
        if order.temporary.path == "/" { order.temporary = try temporary() }
        try files.copyItem(at: Self.template, to: order.root)
        let process = Process()
        process.executableURL = try XCTUnwrap(Bundle.main.executableURL)
        process.arguments = [
            "-XCTest", "WupsyTests.EditorWorkAreaProcessTests/testChildProcess",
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
    private func temporary() throws -> URL {
        let url = folder.appendingPathComponent("temporary-" + UUID().uuidString)
        try files.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }
    private func areas(_ order: Order) throws -> [String] {
        try files.contentsOfDirectory(atPath: order.temporary.path)
    }
    private func isDone(_ order: Order) -> Bool {
        files.fileExists(atPath: order.root.appendingPathComponent("done").path)
    }
    private func end(
        _ child: (order: Order, process: Process), killed: Bool, _ text: String = "",
        file: StaticString = #filePath, line: UInt = #line
    ) {
        child.process.waitUntilExit()
        XCTAssertEqual(
            child.process.terminationReason, killed ? .uncaughtSignal : .exit, text, file: file,
            line: line)
        if killed {
            XCTAssertEqual(child.process.terminationStatus, SIGKILL, text, file: file, line: line)
        }
        XCTAssertEqual(isDone(child.order), !killed, text, file: file, line: line)
    }
    private func ready(_ children: [(order: Order, process: Process)]) async throws {
        for child in children {
            while child.process.isRunning,
                !files.fileExists(atPath: child.order.root.appendingPathComponent("ready").path)
            { try await Task.sleep(for: .milliseconds(5)) }
            XCTAssertTrue(child.process.isRunning)
        }
    }
    private func go(_ child: (order: Order, process: Process)) throws {
        try Data().write(to: child.order.root.appendingPathComponent("go"))
    }

    func testKilledWhileCreatingAndUsingTheArea() async throws {
        // Without the complete proof, the small unfinished folder stays.
        let unproven = ["folderCreated", "ownerCreated", "ownerPartlyWritten"]
        let cases =
            unproven.map { ($0, 1) }
            + [
                ("ownerWritten", 1), ("generationCreated", 1), ("draftFileRecorded", 1),
                ("draftFileRecorded", 2), ("generationCreated", 9),
            ]
        let children = try cases.map { try launch(.init(task: .edit, end: $0.0, count: $0.1)) }
        for ((step, count), child) in zip(cases, children) {
            end(child, killed: true, "\(step) \(count)")
            let names = try areas(child.order)
            XCTAssertEqual(names.count, 1, step)
            if step == "draftFileRecorded" {
                // The name is on record before the file exists, never the other way round.
                let created = try OperationFixture.contents(child.order.temporary).keys.filter {
                    $0.contains(ProductIdentity.draftPrefix) && $0.contains(".png")
                        || $0.hasSuffix("scene.wss.json")
                }
                XCTAssertEqual(created.count, count - 1, "\(step) \(count)")
            }
            let report = EditorWorkAreaRecovery.cleanUp(below: child.order.temporary)
            if unproven.contains(step) {
                XCTAssertEqual(report.kept, [names[0]: .unproven], step)
            } else {
                XCTAssertEqual(report.removed, names, step)
                XCTAssertEqual(try areas(child.order), [], step)
            }
        }
    }
    func testOpenEditorsOfOtherProcessesAreUntouched() async throws {
        let shared = try temporary()
        // Two that go on, one that is killed with open editors.
        let children = try (0..<3).map { _ in
            try launch(.init(task: .edit, waits: true, temporary: shared))
        }
        try await ready(children)
        let before = try OperationFixture.contents(shared)
        XCTAssertEqual(try areas(children[0].order).count, 3)
        for _ in 0..<3 {
            let report = EditorWorkAreaRecovery.cleanUp(below: shared)
            XCTAssertEqual(report.kept.map(\.value), [.running, .running, .running])
        }
        XCTAssertEqual(try OperationFixture.contents(shared), before)
        Darwin.kill(children[2].process.processIdentifier, SIGKILL)
        end(children[2], killed: true)
        let report = EditorWorkAreaRecovery.cleanUp(below: shared)
        XCTAssertEqual(report.removed.count, 1)
        XCTAssertEqual(report.kept.map(\.value), [.running, .running])
        for child in children.prefix(2) { try go(child) }
        for child in children.prefix(2) { end(child, killed: false) }
        // The drafts of the killed one are independent of its area.
        let library = DraftLibrary(try EditorDraftSandbox(children[2].order.root))
        library.open(clock: manual.clock)
        let drafts = try library.box.store().draftIDs()
        XCTAssertEqual(drafts.count, 2)
        for id in drafts { _ = try await library.coordinator.restoreDraft(id) }
        for window in library.windows {
            let saved = await window.document.save()
            XCTAssertTrue(saved)
        }
        library.coordinator.shutdown()
        await library.coordinator.finishTermination()
    }
    func testRegularAndCancelledQuit() async throws {
        let quit = try launch(.init(task: .quit))
        let cancelled = try launch(.init(task: .cancelQuit))
        end(quit, killed: false, "quit")
        XCTAssertEqual(try areas(quit.order), [])
        end(cancelled, killed: false, "cancelled")
        // This test process ends without a regular quit, which leaves its area.
        XCTAssertEqual(EditorWorkAreaRecovery.cleanUp(below: cancelled.order.temporary).kept, [:])
        XCTAssertEqual(try areas(cancelled.order), [])
    }
    func testKilledCleanupGoesOnAtTheNextStart() async throws {
        let first = try launch(.init(task: .edit, end: "generationCreated", count: 9))
        end(first, killed: true)
        let steps =
            [1, 2, 3, 5, 8, 12].map { ("entryRemoved", $0) }
            + [("contentRemoved", 1), ("ownerRemoved", 1)]
        var children: [(order: Order, process: Process)] = []
        for (step, count) in steps {
            // The proof names the original folder, so every case needs an area of its own.
            let place = try temporary()
            try autoreleasepool {
                let area = EditorWorkArea { place }
                for _ in 0..<4 {
                    try Data([1]).write(
                        to: area.makeGenerationFolder().appendingPathComponent("asset.png"))
                }
                let staging = try area.makeDraftStaging()
                for path in ["assets/a.png", "assets/b.png", "scene.wss.json"] {
                    try staging.write(Data([1]), path: path, checkpoint: nil)
                }
            }
            children.append(
                try launch(.init(task: .cleanUp, end: step, count: count, temporary: place)))
        }
        for ((step, count), child) in zip(steps, children) {
            end(child, killed: true, "\(step) \(count)")
            let report = EditorWorkAreaRecovery.cleanUp(below: child.order.temporary)
            if step == "ownerRemoved" {
                // Only an empty folder is left, and nothing proves whose it is.
                XCTAssertEqual(report.kept.map(\.value), [.unproven])
                let contents = try OperationFixture.contents(child.order.temporary)
                XCTAssertEqual(contents.count, 1)
            } else {
                XCTAssertEqual(report.removed.count, 1, "\(step) \(count)")
                XCTAssertEqual(try areas(child.order), [], "\(step) \(count)")
            }
            XCTAssertEqual(
                EditorWorkAreaRecovery.cleanUp(below: child.order.temporary).removed, [])
        }
    }
    func testSimultaneousCleanups() async throws {
        let shared = try temporary()
        for _ in 0..<30 {
            try autoreleasepool {
                let area = EditorWorkArea { shared }
                for _ in 0..<5 {
                    try Data([1]).write(
                        to: area.makeGenerationFolder().appendingPathComponent("asset.png"))
                }
            }
        }
        let used = EditorWorkArea { shared }
        let kept = try used.makeGenerationFolder()
        let children = try (0..<4).map { _ in
            try launch(.init(task: .cleanUp, waits: true, temporary: shared))
        }
        try await ready(children)
        for child in children { try go(child) }
        for child in children { end(child, killed: false) }
        XCTAssertEqual(
            try areas(children[0].order), [kept.deletingLastPathComponent().lastPathComponent])
        XCTAssertTrue(files.fileExists(atPath: kept.path))
    }
    /// A killed test process leaves nothing in the temporary folder of the user.
    func testKilledTestProcessesStayInTheFolderOfTheTests() throws {
        let user = NSTemporaryDirectory()
        func staged() throws -> Set<String> {
            Set(
                try files.contentsOfDirectory(atPath: user).filter {
                    $0.hasPrefix("wupsy-editor-") || $0.hasPrefix(ProductIdentity.draftPrefix)
                        || $0.hasPrefix(EditorWorkArea.prefix)
                })
        }
        let before = try staged()
        end(try launch(.init(task: .edit, end: "generationCreated", count: 9)), killed: true)
        XCTAssertEqual(try staged(), before)
    }
}
