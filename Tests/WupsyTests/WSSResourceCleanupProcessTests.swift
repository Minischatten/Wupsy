import Darwin
import XCTest

@testable import Wupsy

/// The cleanup of unused files with real second processes: ended with SIGKILL at every
/// transition of a save, or with an editor of their own open on the same wallpaper.
@MainActor final class WSSResourceCleanupProcessTests: XCTestCase {
    private static let variable = "WUPSY_RESOURCE_CLEANUP_CHILD"
    /// The clock refers to it without keeping it alive.
    private let manual = ManualDraftClock()
    private struct Order: Codable {
        /// Where the process ends itself; nil keeps an editor open until `stop` exists.
        var end: String?
        var undo = false
        var root = URL(fileURLWithPath: "/")
    }
    private static func name(_ step: WSSResourceCleanup.Step) -> String {
        switch step {
        case .locked: return "locked"
        case .beforeRemoval: return "beforeRemoval"
        case .afterRemoval: return "afterRemoval"
        }
    }
    private static func open(_ library: DraftLibrary) async throws -> WSSEditorDocument {
        try await library.coordinator.open(wallpaperID: library.items()[0].id)
        return try XCTUnwrap(library.windows.last).document
    }

    func testChildProcess() async throws {
        guard let text = ProcessInfo.processInfo.environment[Self.variable] else { return }
        alarm(30)
        let order = try JSONDecoder().decode(Order.self, from: Data(text.utf8))
        let library = DraftLibrary(try EditorDraftSandbox(order.root))
        library.open(clock: manual.clock)
        let document = try await Self.open(library)
        guard let end = order.end else {
            // A change that keeps the picture, so its file is read from the folder later.
            func mark(_ name: String) throws {
                try Data().write(to: order.root.appendingPathComponent(name))
            }
            try mark("ready")
            while !FileManager.default.fileExists(
                atPath: order.root.appendingPathComponent("stop").path)
            {
                usleep(5000)
            }
            for path in document.state.workingModel.referencedPaths {
                _ = try WSSNativeAssets(root: document.project.handle.root).read(
                    path, limit: 1 << 24)
            }
            try mark("complete")
            return
        }
        if order.undo {
            try library.enrich(document)
            guard await document.save() else { return }
        }
        nonisolated(unsafe) var removals = 0
        let point: (String) -> Void = {
            guard $0 == end else { return }
            // In the middle of several files.
            if $0.hasSuffix("Removal") { removals += 1 }
            guard !$0.hasSuffix("Removal") || removals == 2 else { return }
            Darwin.kill(getpid(), SIGKILL)
            while true { pause() }
        }
        library.manifestStep = { point("\($0)") }
        library.cleanupStep = { point(Self.name($0)) }
        if order.undo { document.undoManager.undo() } else { try library.enrich(document) }
        _ = await document.save()
    }
    private func launch(_ order: Order) throws -> Process {
        let process = Process()
        process.executableURL = try XCTUnwrap(Bundle.main.executableURL)
        process.arguments = [
            "-XCTest", "WupsyTests.WSSResourceCleanupProcessTests/testChildProcess",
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
    private static func files(_ item: Wallpaper) throws -> Set<String> {
        Set(
            try FileManager.default.contentsOfDirectory(atPath: item.root + "/assets").map {
                "assets/" + $0
            })
    }
    private func prepared() async throws -> DraftLibrary {
        let library = DraftLibrary(try EditorDraftSandbox())
        try await library.fill()
        library.open(clock: manual.clock)
        let document = try await Self.open(library)
        try library.enrich(document)
        let saved = await document.save()
        XCTAssertTrue(saved)
        library.coordinator.shutdown()
        await library.coordinator.finishTermination()
        library.windows = []
        return library
    }
    private func finish(_ library: DraftLibrary) async {
        library.coordinator.shutdown()
        await library.coordinator.finishTermination()
        library.box.delete()
    }

    private func check(undo: Bool, _ steps: [String]) async throws {
        for step in steps {
            let library = try await prepared()
            let item = try library.items()[0]
            let before = try Data(contentsOf: item.url)
            let process = try launch(Order(end: step, undo: undo, root: library.box.root))
            await Task.detached { process.waitUntilExit() }.value
            XCTAssertEqual(process.terminationReason, .uncaughtSignal, step)
            XCTAssertEqual(process.terminationStatus, SIGKILL, step)
            // Either scene, and always with all of its files.
            _ = try WSSEditorProjectLoader.read(item)
            let committed = ["afterCommit", "locked", "beforeRemoval", "afterRemoval"]
            if !undo {
                XCTAssertEqual(
                    try Data(contentsOf: item.url) != before, committed.contains(step), step)
            }
            // The next save in a new process removes what was left.
            library.open(clock: manual.clock)
            let document = try await Self.open(library)
            try library.change(0.3)
            let saved = await document.save()
            XCTAssertTrue(saved, step)
            XCTAssertEqual(
                try Self.files(item).filter { !$0.hasPrefix("assets/.") },
                document.state.workingModel.referencedPaths, step)
            await finish(library)
        }
    }
    func testKilledBeforeTheCommit() async throws {
        try await check(undo: false, ["assetPublish", "createTemp", "beforeCommit", "replace"])
    }
    func testKilledAfterTheCommit() async throws {
        try await check(
            undo: false, ["afterCommit", "locked", "beforeRemoval", "afterRemoval"])
    }
    func testKilledWhileUndoBringsFilesBack() async throws {
        try await check(
            undo: true,
            ["afterAssetPublish", "beforeCommit", "afterCommit", "beforeRemoval", "afterRemoval"])
    }

    func testAnEditorInAnotherProcessKeepsItsFiles() async throws {
        let library = try await prepared()
        let item = try library.items()[0]
        let old = try Self.files(item)
        let process = try launch(Order(end: nil, root: library.box.root))
        defer { if process.isRunning { process.terminate() } }
        let ready = library.box.root.appendingPathComponent("ready")
        for _ in 0..<2000 where !FileManager.default.fileExists(atPath: ready.path) {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: ready.path))
        library.open(clock: manual.clock)
        let document = try await Self.open(library)
        try library.enrich(document)
        let saved = await document.save()
        XCTAssertTrue(saved)
        XCTAssertTrue(try Self.files(item).isSuperset(of: old))
        try Data().write(to: library.box.root.appendingPathComponent("stop"))
        await Task.detached { process.waitUntilExit() }.value
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: library.box.root.appendingPathComponent("complete").path))
        // The other process has ended, so closing this editor removes them.
        library.windows[0].close()
        await document.waitForDraftCleanup()
        XCTAssertEqual(try Self.files(item), document.state.savedModel.referencedPaths)
        await finish(library)
    }
}
