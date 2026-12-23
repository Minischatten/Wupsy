import Darwin
import XCTest

@testable import Wupsy

/// Ends real processes at the transitions in the life of a draft: the parent starts itself
/// again with one order, the child opens two editors and ends itself with SIGKILL.
@MainActor final class EditorDraftLifetimeProcessTests: XCTestCase {
    private static let variable = "WUPSY_EDITOR_DRAFT_LIFETIME_CHILD"
    private struct Order: Codable {
        /// What the child does, see `testChildProcess`.
        var task: String
        /// The step of the writer, or a point named by the task.
        var end: String
        var root = URL(fileURLWithPath: "/")
    }
    private struct Case {
        let order: Order
        /// Unsaved states a restart offers. The first wallpaper starts with a draft of 0.5,
        /// the second with one of 0.6.
        let offered: [Float]
        /// The first wallpaper in the library; nil if both are possible.
        let saved: Float?
        init(_ task: String, _ end: String, _ offered: [Float], saved: Float? = 1) {
            order = Order(task: task, end: end)
            self.offered = offered
            self.saved = saved
        }
    }
    private static func die() -> Never {
        Darwin.kill(getpid(), SIGKILL)
        while true { pause() }
    }

    func testChildProcess() async throws {
        guard let text = ProcessInfo.processInfo.environment[Self.variable] else { return }
        // A child that never reaches its end must not block the parent.
        alarm(20)
        let order = try JSONDecoder().decode(Order.self, from: Data(text.utf8))
        let box = try EditorDraftSandbox(order.root)
        let manual = ManualDraftClock()
        let library = DraftLibrary(box)
        nonisolated(unsafe) var armed = false
        nonisolated(unsafe) var block: (EditorDraftStep) -> Void = { _ in }
        library.open(
            hooks: EditorDraftHooks(
                step: {
                    block($0)
                    if armed, $0.rawValue == order.end { Self.die() }
                }, refusesDiscardRename: order.task == "cancelQuitOnFullVolume"),
            clock: manual.clock)
        try await library.openAll()
        try library.change(0.5, 0)
        try library.change(0.6, 1)
        await manual.advance(2, library.drafts)
        guard try DraftOnDisk.offered(box).count == 2 else { return }
        func point(_ name: String) { if order.end == name { Self.die() } }
        let coordinator = library.coordinator!
        // The questions come in the order of random identifiers.
        func second() -> Int {
            library.windows[0].document === library.asked[0] ? 1 : 0
        }

        switch order.task {
        case "edit":
            try library.change(0.7)
            point("unsaved")
        case "save":
            try library.change(0.7)
            library.beforeSave = {
                await library.settle()
                point("beforeCommit")
            }
            library.afterSave = {
                await library.settle()
                point("afterCommit")
                armed = true
            }
            _ = await library.windows[0].document.save()
            await manual.advance(0, library.drafts)
        case "saveDuringBackup":
            armed = true
            try library.change(0.7)
            _ = await library.windows[0].document.save()
            await library.settle()
        case "close":
            armed = true
            library.answers = [
                {
                    point("question")
                    return .discard
                }
            ]
            await library.windows[0].userCloses()
            try await Task.sleep(for: .seconds(5))
        case "closeDuringBackup":
            let gate = DispatchSemaphore(value: 0)
            nonisolated(unsafe) var entered = false
            block = {
                guard $0 == .manifestPartlyWritten, !entered else { return }
                entered = true
                gate.wait()
            }
            try library.change(0.7)
            coordinator.backUpDraftsNow()
            while !entered { try await Task.sleep(for: .milliseconds(1)) }
            armed = true
            library.answers = [{ .discard }]
            let closing = Task { await library.windows[0].userCloses() }
            while library.asked.isEmpty { await Task.yield() }
            gate.signal()
            await closing.value
            try await Task.sleep(for: .seconds(5))
        case "quit":
            library.answers = [
                { .discard },
                {
                    // Tells the parent which one was not decided yet.
                    try? Data("\(second())".utf8).write(
                        to: box.root.appendingPathComponent("second"))
                    point("secondQuestion")
                    return .discard
                },
            ]
            guard await coordinator.approveTermination() else { return }
            point("decided")
            armed = true
            await coordinator.finishTermination()
            point("finished")
        case "cancelQuit", "cancelQuitOnFullVolume":
            library.answers = [
                { .discard },
                {
                    try? Data("\(second())".utf8).write(
                        to: box.root.appendingPathComponent("second"))
                    armed = true
                    return .cancel
                },
            ]
            _ = await coordinator.approveTermination()
            await library.settle()
            point("resumed")
        case "update":
            library.answers = [{ .discard }, { .discard }]
            guard let approval = await coordinator.approveChanges() else { return }
            await library.settle()
            point("prepared")
            guard await coordinator.approveTermination(approval) else { return }
            point("decided")
            armed = true
            await coordinator.finishTermination()
        default: break
        }
    }

    private func launch(_ order: Order) throws -> (Process, Pipe) {
        let process = Process()
        process.executableURL = try XCTUnwrap(Bundle.main.executableURL)
        process.arguments = [
            "-XCTest", "WupsyTests.EditorDraftLifetimeProcessTests/testChildProcess",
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
        return (process, output)
    }

    func testKilledProcessAtEveryTransition() async throws {
        let removal: [EditorDraftStep] = [
            .discardMarked, .resourceRemoved, .manifestRemoved, .lockRemoved,
        ]
        var cases = [
            Case("edit", "unsaved", [0.5, 0.6]),
            Case("save", "beforeCommit", [0.6, 0.7]),
            // The draft equals the saved wallpaper, which E5 recognizes.
            Case("save", "afterCommit", [0.6, 0.7], saved: 0.7),
            Case("saveDuringBackup", "manifestPartlyWritten", [0.5, 0.6], saved: nil),
            Case("saveDuringBackup", "manifestPublished", [0.6, 0.7], saved: nil),
            Case("close", "question", [0.5, 0.6]),
            Case("quit", "secondQuestion", [-1]),
            Case("quit", "decided", []),
            Case("quit", "finished", []),
            Case("cancelQuit", "resumed", [0.5, 0.6]),
            // Between the deletion that a full volume forces and the new backup there is
            // no draft; the editor's status says so.
            Case("cancelQuitOnFullVolume", "manifestPartlyWritten", [-1]),
            Case("cancelQuitOnFullVolume", "manifestPublished", [0.5, 0.6]),
            Case("update", "prepared", [0.5, 0.6]),
            Case("update", "decided", []),
        ]
        for step in removal {
            cases.append(Case("save", step.rawValue, [0.6], saved: 0.7))
            cases.append(Case("close", step.rawValue, [0.6]))
            cases.append(Case("closeDuringBackup", step.rawValue, [0.6]))
        }
        var boxes: [EditorDraftSandbox] = []
        defer { for box in boxes { box.delete() } }
        for start in stride(from: 0, to: cases.count, by: 6) {
            var runs: [(Case, DraftLibrary, Process, Pipe)] = []
            for item in cases[start..<min(start + 6, cases.count)] {
                let box = try EditorDraftSandbox()
                boxes.append(box)
                let library = DraftLibrary(box)
                try await library.fill()
                var order = item.order
                order.root = box.root
                let (process, output) = try launch(order)
                runs.append((item, library, process, output))
            }
            for (item, library, process, output) in runs {
                let text = String(
                    decoding: try output.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
                process.waitUntilExit()
                let name = "\(item.order.task) \(item.order.end)"
                guard process.terminationReason == .uncaughtSignal,
                    process.terminationStatus == SIGKILL
                else {
                    XCTFail("\(name) was not reached: \(text.suffix(600))")
                    continue
                }
                var expected = item.offered
                if expected == [-1] {
                    let second = try String(
                        contentsOf: library.box.root.appendingPathComponent("second"),
                        encoding: .utf8)
                    expected = [second == "0" ? 0.5 : 0.6]
                }
                // Also after the cleanup at the next start.
                for _ in 0..<2 {
                    let offered = try DraftOnDisk.offered(library.box).compactMap { $0 }.sorted()
                    XCTAssertEqual(offered, expected, name)
                    try library.box.store().removeLeftovers()
                }
                XCTAssertEqual(try library.box.store().draftIDs().count, expected.count, name)
                if let saved = item.saved {
                    XCTAssertEqual(try library.saved(0), saved, name)
                }
                XCTAssertEqual(try library.saved(1), 1, name)
            }
        }
    }
}
