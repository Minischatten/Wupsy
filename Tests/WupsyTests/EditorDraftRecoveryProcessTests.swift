import Darwin
import XCTest

@testable import Wupsy

/// Ends real processes at the transitions of a restore: the parent leaves a draft, the child
/// restores it and ends itself with SIGKILL, and the parent restores it again.
@MainActor final class EditorDraftRecoveryProcessTests: XCTestCase {
    private static let variable = "WUPSY_EDITOR_DRAFT_RECOVERY_CHILD"
    private enum Original: String, Codable, CaseIterable {
        case unchanged, changed, missing, unsaved
    }
    private struct Order: Codable {
        /// "restore", "edit", "save" or "largeSave".
        var task: String
        var end: String
        var original: Original
        var draft = UUID()
        var root = URL(fileURLWithPath: "/")
    }
    private nonisolated static func die() -> Never {
        Darwin.kill(getpid(), SIGKILL)
        while true { pause() }
    }

    func testChildProcess() async throws {
        guard let text = ProcessInfo.processInfo.environment[Self.variable] else { return }
        // A child that never reaches its end must not block the parent.
        alarm(20)
        let order = try JSONDecoder().decode(Order.self, from: Data(text.utf8))
        nonisolated(unsafe) var armed = order.task == "restore"
        let point: (String) -> Void = {
            if armed, $0 == order.end { Self.die() }
        }
        let box = try EditorDraftSandbox(order.root)
        let manual = ManualDraftClock()
        let library = DraftLibrary(
            box, regularSaveLimit: order.task == "largeSave" ? 100 : .max,
            importCheckpoint: { point("import \($0)") })
        library.open(
            hooks: EditorDraftHooks(
                step: { point("backup \($0.rawValue)") }, restore: { point($0.rawValue) }),
            clock: manual.clock)
        _ = try await library.recovery.cleanUp()
        _ = try await library.coordinator.restoreDraft(order.draft)
        await library.settle()
        point("backedUp")
        guard order.task != "restore", let document = library.windows.last?.document else {
            return
        }
        if order.task == "edit" {
            try library.change(0.25, library.windows.count - 1)
            armed = true
            await manual.advance(2, library.drafts)
            return
        }
        armed = true
        library.publication = { point("save \($0)") }
        library.afterSave = { point("published") }
        _ = await document.save()
        await manual.advance(0, library.drafts)
        await library.settle()
    }

    private func launch(_ order: Order) throws -> (Process, Pipe) {
        let process = Process()
        process.executableURL = try XCTUnwrap(Bundle.main.executableURL)
        process.arguments = [
            "-XCTest", "WupsyTests.EditorDraftRecoveryProcessTests/testChildProcess",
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
    /// Leaves a draft with every kind of resource. Returns what its editor showed.
    private func prepare(_ library: DraftLibrary, _ original: Original) async throws -> String {
        let manual = ManualDraftClock()
        library.open(clock: manual.clock)
        let item = try library.items()[0]
        if original == .unsaved {
            await library.coordinator.newWallpaper()
        } else {
            try await library.coordinator.open(wallpaperID: item.id)
        }
        let document = library.windows[0].document
        try library.enrich(document)
        try library.change(0.5)
        await manual.advance(2, library.drafts)
        let content = try DraftLibrary.content(document)
        await library.restart(clock: manual.clock)
        switch original {
        case .changed:
            var scene = try WSSSceneDocumentV1.decode(data: Data(contentsOf: item.url))
            scene.title += " (changed)"
            try scene.encoded().write(to: item.url)
        case .missing: _ = try await library.store.remove(item, existing: library.items())
        case .unchanged, .unsaved: break
        }
        library.coordinator.shutdown()
        await library.coordinator.finishTermination()
        return content
    }

    func testKilledProcessAtEveryTransitionOfARestore() async throws {
        var orders: [Order] = []
        for original in Original.allCases {
            for step in EditorDraftRestoreStep.allCases
            // Independent wallpapers have their files in a project folder.
            where step != .resourcePlaced || original == .unchanged {
                orders.append(Order(task: "restore", end: step.rawValue, original: original))
            }
            orders.append(Order(task: "restore", end: "backedUp", original: original))
        }
        for step in ["manifestPartlyWritten", "manifestPublished"] {
            orders.append(
                Order(task: "restore", end: "backup " + step, original: .missing))
            for original in [Original.unchanged, .changed] {
                orders.append(Order(task: "edit", end: "backup " + step, original: original))
            }
        }
        for end in [
            "save staging", "save projectPublish", "save libraryPersistence", "save afterCommit",
            "published", "backup discardMarked", "backup manifestRemoved",
        ] { orders.append(Order(task: "save", end: end, original: .unsaved)) }
        for original in [Original.changed, .missing] {
            for end in [
                "save staging", "save resourceRead", "save preparation", "import sourcePublished",
                "save libraryCommit", "import libraryPersistence", "save afterCommit",
                "published", "backup discardMarked",
            ] { orders.append(Order(task: "largeSave", end: end, original: original)) }
        }

        var boxes: [EditorDraftSandbox] = []
        defer { for box in boxes { box.delete() } }
        for start in stride(from: 0, to: orders.count, by: 6) {
            var runs: [(Order, DraftLibrary, String, [String: String], Process, Pipe)] = []
            for var order in orders[start..<min(start + 6, orders.count)] {
                let box = try EditorDraftSandbox()
                boxes.append(box)
                let library = DraftLibrary(box)
                try await library.fill()
                let content = try await prepare(library, order.original)
                order.root = box.root
                order.draft = try XCTUnwrap(box.store().draftIDs().first)
                let files = try library.files()
                let (process, output) = try launch(order)
                runs.append((order, library, content, files, process, output))
            }
            for (order, library, content, files, process, output) in runs {
                let text = String(
                    decoding: try output.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
                process.waitUntilExit()
                let name = "\(order.task) \(order.original) \(order.end)"
                guard process.terminationReason == .uncaughtSignal,
                    process.terminationStatus == SIGKILL
                else {
                    XCTFail("\(name) was not reached: \(text.suffix(900))")
                    continue
                }
                try await check(library, order, content, files, name)
            }
        }
    }
    private func check(
        _ library: DraftLibrary, _ order: Order, _ content: String, _ files: [String: String],
        _ name: String
    ) async throws {
        let box = library.box
        let isSaved =
            order.end == "published" || order.end == "save afterCommit"
            || (order.task == "save" && order.end.hasPrefix("backup"))
            || (order.task == "largeSave" && order.end.hasPrefix("backup"))
        // Nothing that was there before has changed; only a finished save added something.
        let now = try library.files()
        for (path, value) in files where path != "library.json" || !isSaved {
            XCTAssertEqual(now[path], value, "\(name): \(path)")
        }
        let manual = ManualDraftClock()
        library.open(clock: manual.clock)
        defer { library.coordinator.shutdown() }
        if isSaved {
            let offered = try await library.recovery.entries()
            XCTAssertEqual(offered, [], name)
            _ = try await library.recovery.cleanUp()
            XCTAssertEqual(try box.store().draftIDs(), [], name)
            let item = try XCTUnwrap(library.items().last)
            XCTAssertEqual(try library.content(of: item), content, name)
            XCTAssertEqual(
                try library.items().count, order.original == .missing ? 2 : 3, name)
            return
        }
        for cleaned in [false, true] {
            if cleaned { _ = try await library.recovery.cleanUp() }
            let entries = try await library.recovery.entries()
            XCTAssertEqual(entries.map(\.id), [order.draft], name)
            XCTAssertEqual(entries.first?.canRestore, true, name)
            let interrupted =
                order.task == "restore" && !["finished", "backedUp"].contains(order.end)
                && !order.end.hasPrefix("backup")
            XCTAssertEqual(entries.first?.wasInterrupted, interrupted, name)
        }
        _ = try await library.coordinator.restoreDraft(order.draft)
        let document = try XCTUnwrap(library.windows.last).document
        if order.task == "edit", order.end.hasSuffix("manifestPublished") {
            XCTAssertEqual(DraftLibrary.opacity(document.state.workingModel), 0.25, name)
        } else {
            XCTAssertEqual(try DraftLibrary.content(document), content, name)
        }
        await library.settle()
        XCTAssertEqual(try box.store().draftIDs(), [order.draft], name)
        // And it can be saved, whatever the end left behind.
        let expected = try DraftLibrary.content(document)
        let saved = await document.save()
        XCTAssertTrue(saved, name)
        await library.settle()
        await manual.advance(0, library.drafts)
        await library.settle()
        let item = try XCTUnwrap(
            library.items().first { $0.id == document.project.handle.id })
        XCTAssertEqual(try library.content(of: item), expected, name)
        XCTAssertEqual(try box.store().draftIDs(), [], name)
    }
}
