import Darwin
import XCTest

@testable import Wupsy

/// Real process ends and locks between processes. The second process is this test
/// bundle again, running only `testChildProcess` with a task in its environment.
final class EditorDraftProcessTests: XCTestCase {
    private static let variable = "WUPSY_EDITOR_DRAFT_CHILD"
    private struct Order: Codable {
        /// `backup`, `first`, `remove`, `hold`, `sweep` or `race`.
        var task: String
        var step = ""
        var clones = true
        var root: URL
    }
    private struct Child {
        let process: Process
        let output: Pipe
        func waitForReady() throws {
            var text = ""
            while !text.contains("DRAFT-CHILD-READY") {
                let data = output.fileHandleForReading.availableData
                guard !data.isEmpty else { throw EditorDraftError.invalidRequest("child: " + text) }
                text += String(decoding: data, as: UTF8.self)
            }
        }
        func kill() {
            Darwin.kill(process.processIdentifier, SIGKILL)
            finish()
        }
        func finish() {
            _ = try? output.fileHandleForReading.readToEnd()
            process.waitUntilExit()
        }
    }
    private var boxes: [EditorDraftSandbox] = []
    override func tearDown() { for box in boxes { box.delete() } }
    private func sandbox() throws -> EditorDraftSandbox {
        let box = try EditorDraftSandbox()
        boxes.append(box)
        for name in ["a.png", "b.png", "c.png"] { try box.addFile(name) }
        return box
    }
    private func launch(_ order: Order) throws -> Child {
        let process = Process()
        process.executableURL = try XCTUnwrap(Bundle.main.executableURL)
        process.arguments = [
            "-XCTest", "WupsyTests.EditorDraftProcessTests/testChildProcess",
            Bundle(for: Self.self).bundlePath,
        ]
        var environment = ProcessInfo.processInfo.environment
        for name in environment.keys where name.hasPrefix("XCTest") || name.hasPrefix("LLVM_") {
            environment[name] = nil
        }
        environment[Self.variable] = String(
            decoding: try JSONEncoder().encode(order), as: UTF8.self)
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        return Child(process: process, output: output)
    }

    func testChildProcess() async throws {
        guard let text = ProcessInfo.processInfo.environment[Self.variable] else { return }
        let order = try JSONDecoder().decode(Order.self, from: Data(text.utf8))
        let box = try EditorDraftSandbox(order.root)
        var armed = false
        let hooks = EditorDraftHooks(
            step: {
                guard armed, $0.rawValue == order.step else { return }
                Darwin.kill(getpid(), SIGKILL)
                // The signal can take a moment; nothing more may be written until then.
                while true { pause() }
            },
            allowsClones: order.clones)
        func ready() {
            print("DRAFT-CHILD-READY")
            fflush(stdout)
        }
        let writer = EditorDraftWriter(store: box.store(hooks), appVersion: "1", appBuild: "1")
        switch order.task {
        case "sweep":
            ready()
            while true { _ = try box.store().removeLeftovers() }
        case "race":
            // Cleans up in the same order as the app, but only folders without a draft and
            // therefore much faster.
            var root: Int32 = -1
            while root < 0 { root = Darwin.open(box.drafts.path, O_RDONLY | O_DIRECTORY) }
            ready()
            let flags = O_RDWR | O_CREAT | O_EXLOCK | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC
            while true {
                for name in try EditorDraftIO.names(in: root) {
                    let folder = openat(root, name, EditorDraftIO.directoryFlags)
                    guard folder >= 0 else { continue }
                    let lock = openat(folder, EditorDraftFolder.lockName, flags, mode_t(0o600))
                    // A lock on a file that another process has just removed protects nothing.
                    if lock >= 0,
                        let current = try? EditorDraftIO.status(
                            EditorDraftFolder.lockName, in: folder),
                        try EditorDraftIO.Identity(current) == EditorDraftIO.Identity(lock)
                    {
                        unlinkat(folder, EditorDraftFolder.lockName, 0)
                        unlinkat(root, name, AT_REMOVEDIR)
                    }
                    if lock >= 0 { Darwin.close(lock) }
                    Darwin.close(folder)
                }
            }
        case "first": break
        default: _ = try await writer.write(box.snapshot(["a.png", "b.png"]))
        }
        ready()
        armed = true
        switch order.task {
        case "hold": while true { sleep(60) }
        case "remove": try await writer.remove()
        default: _ = try await writer.write(box.snapshot(["b.png", "c.png"]))
        }
    }

    func testKilledProcessAtEveryStep() async throws {
        struct Run {
            let order: Order
            let box: EditorDraftSandbox
            let child: Child
        }
        var orders: [Order] = []
        let root = URL(fileURLWithPath: "/")
        let copying: [EditorDraftStep] = [.resourcePartlyCopied, .resourceVerified]
        let common: [EditorDraftStep] = [
            .resourcePublished, .manifestPartlyWritten, .manifestFlushed, .manifestPublished,
            .backupFinished,
        ]
        for step in [.resourceCloned, .resourceVerified] + common + [.resourceRemoved] {
            orders.append(Order(task: "backup", step: step.rawValue, root: root))
        }
        for step in copying {
            orders.append(Order(task: "backup", step: step.rawValue, clones: false, root: root))
        }
        for step in [.folderCreated, .lockCreated, .resourceCloned] + common {
            orders.append(Order(task: "first", step: step.rawValue, root: root))
        }
        for step: EditorDraftStep in [
            .discardMarked, .resourceRemoved, .manifestRemoved, .lockRemoved,
        ] {
            orders.append(Order(task: "remove", step: step.rawValue, root: root))
        }
        for start in stride(from: 0, to: orders.count, by: 6) {
            var runs: [Run] = []
            for var order in orders[start..<min(start + 6, orders.count)] {
                let box = try sandbox()
                order.root = box.root
                runs.append(Run(order: order, box: box, child: try launch(order)))
            }
            for run in runs {
                run.child.finish()
                let name = "\(run.order.task) \(run.order.step) clones \(run.order.clones)"
                XCTAssertEqual(run.child.process.terminationReason, .uncaughtSignal, name)
                XCTAssertEqual(run.child.process.terminationStatus, SIGKILL, name)
                let ids = try run.box.store().draftIDs()
                XCTAssertEqual(ids.count, 1, name)
                let step = EditorDraftStep(rawValue: run.order.step)!
                let committed = [.manifestPublished, .resourceRemoved, .backupFinished].contains(
                    step)
                let old = try run.box.snapshot(["a.png", "b.png"])
                let new = try run.box.snapshot(["b.png", "c.png"])
                let removed = try run.box.store().removeLeftovers()
                switch run.order.task {
                case "remove": XCTAssertEqual(removed, ids, name)
                case "first" where !committed: XCTAssertEqual(removed, ids, name)
                default:
                    XCTAssertEqual(removed, [], name)
                    XCTAssertEqual(
                        try run.box.ready(ids[0]).scene, committed ? new.scene : old.scene, name)
                    XCTAssertEqual(
                        try FileManager.default.subpathsOfDirectory(
                            atPath: run.box.folder(ids[0]).path
                        ).count, 5, name)
                }
                if !removed.isEmpty { XCTAssertEqual(try run.box.contents(), [:], name) }
            }
        }
    }

    func testLockBetweenProcesses() async throws {
        let box = try sandbox()
        let child = try launch(Order(task: "hold", root: box.root))
        defer { child.kill() }
        try child.waitForReady()
        let id = try XCTUnwrap(box.store().draftIDs().first)
        let before = try box.contents()
        XCTAssertThrowsError(try box.store().open(id)) {
            XCTAssertEqual($0 as? EditorDraftError, .inUse)
        }
        XCTAssertEqual(try box.store().removeLeftovers(), [])
        XCTAssertEqual(try box.contents(), before)
        // Both processes keep a draft of their own.
        let own = EditorDraftWriter(store: box.store(), appVersion: "1", appBuild: "1")
        _ = try await own.write(box.snapshot(["c.png"]))
        XCTAssertEqual(try box.store().draftIDs().count, 2)
        child.kill()
        XCTAssertNoThrow(try box.ready(id))
    }

    func testCleanupInAnotherProcessNeverHarmsAWorkingEditor() async throws {
        let box = try sandbox()
        let children = try (0..<2).map { _ in try launch(Order(task: "sweep", root: box.root)) }
        defer { for child in children { child.kill() } }
        for child in children { try child.waitForReady() }
        for round in 0..<150 {
            let writer = EditorDraftWriter(store: box.store(), appVersion: "1", appBuild: "1")
            _ = try await writer.write(box.snapshot(["a.png"], opacity: Double(round) / 200))
            let outcome = try await writer.write(box.snapshot(["b.png"]))
            guard case .published = outcome else { return XCTFail("\(outcome)") }
            let removal = try await writer.remove()
            XCTAssertEqual(removal, .removed)
        }
        XCTAssertTrue(children.allSatisfy { $0.process.isRunning })
    }

    /// Folders vanish all the time between being created and being locked. The only permitted
    /// outcomes are a locked draft and giving up after the usual number of attempts.
    func testFoldersRemovedWhileBeingLockedNeverCountAsAStorageError() async throws {
        let box = try sandbox()
        // An open editor; its lock protects the draft.
        let writer = EditorDraftWriter(store: box.store(), appVersion: "1", appBuild: "1")
        _ = try await writer.write(box.snapshot(["a.png", "b.png"]))
        let existing = try box.contents()
        let children = try (0..<2).map { _ in try launch(Order(task: "race", root: box.root)) }
        defer { for child in children { child.kill() } }
        for child in children { try child.waitForReady() }
        var created = 0
        var attempts = 0
        var refused = 0
        var others: [String: Int] = [:]
        let store = box.store(EditorDraftHooks(step: { if $0 == .folderCreated { attempts += 1 } }))
        for _ in 0..<2000 {
            do {
                let folder = try store.create()
                created += 1
                XCTAssertEqual(
                    unlink(folder.url.path + "/lock"), 0, "a locked draft is left alone")
                rmdir(folder.url.path)
            } catch EditorDraftError.inUse { refused += 1 } catch {
                others["\(error)", default: 0] += 1
            }
        }
        print("Draft lock race: created \(created), attempts \(attempts), in use \(refused)")
        XCTAssertEqual(others, [:])
        XCTAssertEqual(created + refused, 2000)
        XCTAssertGreaterThan(attempts, created, "folders were removed before they were locked")
        XCTAssertTrue(children.allSatisfy { $0.process.isRunning })
        for child in children { child.kill() }
        XCTAssertNoThrow(try store.create(), "nothing stays blocked")
        try box.store().removeLeftovers()
        XCTAssertEqual(try box.contents(), existing, "the existing draft is untouched")
        let removal = try await writer.remove()
        XCTAssertEqual(removal, .removed, "the editor still owns its draft")
    }
}
