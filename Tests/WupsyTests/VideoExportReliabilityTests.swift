import AVFoundation
import AppKit
import XCTest
import os

@testable import Wupsy

/// Removal of temporary export folders, publication of the same copy twice and a
/// regular quit during a video export.
@MainActor final class VideoExportReliabilityTests: XCTestCase {
    private typealias Fixture = PausedSettingsChangeTests.Fixture

    /// Counts removal calls and lets chosen ones fail or take long.
    private final class Remover: Sendable {
        private struct State {
            var calls = 0
            var retriesOnMain = 0
        }
        private let state = OSAllocatedUnfairLock(initialState: State())
        let failures: Int
        let slowRetry: TimeInterval
        init(failures: Int, slowRetry: TimeInterval = 0) {
            self.failures = failures
            self.slowRetry = slowRetry
        }
        var calls: Int { state.withLock { $0.calls } }
        var retriesOnMain: Int { state.withLock { $0.retriesOnMain } }
        func remove(_ url: URL) throws {
            let call = state.withLock { value in
                value.calls += 1
                if value.calls > 1, Thread.isMainThread { value.retriesOnMain += 1 }
                return value.calls
            }
            if call > 1, slowRetry > 0 { Thread.sleep(forTimeInterval: slowRetry) }
            if call <= failures {
                throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)
            }
            try FileManager.default.removeItem(at: url)
        }
    }

    @MainActor private final class Reports {
        var values: [VideoWorkCleanup] = []
    }

    /// Holds an export in its running phase, so that a test acts on an export that is
    /// certainly running instead of deriving that from the work folder (which exists
    /// before the export starts and until after its publication). `entered` is set when
    /// the optimizer hands the session over, the hook then waits until the job is
    /// cancelled and never finishes an export by itself. `release()` ends the wait
    /// without a cancellation, and a hard limit keeps a failed test from hanging.
    @MainActor private final class ExportGate {
        private(set) var entered = false
        private(set) var cancelledWhileHeld = false
        private(set) var running = 0
        private var released = false
        func release() { released = true }
        func hold(_ session: AVAssetExportSession) async {
            entered = true
            running += 1
            defer { running -= 1 }
            for _ in 0..<12_000 where !Task.isCancelled && !released {
                try? await Task.sleep(for: .milliseconds(5))
            }
            if Task.isCancelled { cancelledWhileHeld = true }
        }
    }

    private func optimizer(
        _ directory: URL, _ remover: Remover = Remover(failures: 0), reports: Reports? = nil,
        move: ((URL, URL) throws -> Void)? = nil, gate: ExportGate? = nil
    ) -> VideoOptimizer {
        VideoOptimizer(
            directory: directory,
            moveFile: move ?? { try FileManager.default.moveItem(at: $0, to: $1) },
            removeWork: { try remover.remove($0) },
            onCleanup: { reports?.values.append($0) },
            runExport: { session in
                if let gate { await gate.hold(session) } else { await session.export() }
            })
    }

    private func cache(_ fixture: Fixture) -> URL {
        fixture.store.root.appendingPathComponent("Video cache")
    }

    private func entries(_ directory: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).sorted()
    }

    private func wait(
        _ label: String, file: StaticString = #filePath, line: UInt = #line,
        until condition: () -> Bool
    ) async throws {
        for _ in 0..<4000 where !condition() { try await Task.sleep(for: .milliseconds(2)) }
        XCTAssertTrue(condition(), label, file: file, line: line)
    }

    private func assertThrows(
        _ label: String, file: StaticString = #filePath, line: UInt = #line,
        _ body: () async throws -> URL
    ) async -> Error? {
        do {
            _ = try await body()
            XCTFail("\(label) must fail", file: file, line: line)
            return nil
        } catch { return error }
    }

    // MARK: Temporary folders

    func testSuccessfulExportRemovesItsFolderAtOnce() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let item = try await fixture.video()
        let remover = Remover(failures: 0)
        let reports = Reports()
        let url = try await optimizer(cache(fixture), remover, reports: reports)
            .preparedURL(for: item, profile: .eco)
        XCTAssertEqual(entries(cache(fixture)), [url.lastPathComponent])
        XCTAssertEqual(remover.calls, 1)
        XCTAssertEqual(reports.values.map(\.attempts), [1])
        XCTAssertEqual(reports.values.first?.removed, true)
    }

    func testTransientRemovalFailuresAreRetriedOffTheMainThread() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let item = try await fixture.video()
        for failures in [1, 4] {
            for name in entries(cache(fixture)) {
                try FileManager.default.removeItem(
                    at: cache(fixture).appendingPathComponent(name))
            }
            let remover = Remover(failures: failures)
            let reports = Reports()
            let url = try await optimizer(cache(fixture), remover, reports: reports)
                .preparedURL(for: item, profile: .eco)
            XCTAssertEqual(entries(cache(fixture)), [url.lastPathComponent])
            XCTAssertEqual(reports.values.map(\.attempts), [failures + 1])
            XCTAssertEqual(reports.values.first?.removed, true)
            XCTAssertEqual(remover.retriesOnMain, 0)
        }
    }

    func testPermanentFailureIsBoundedReportedAndLeftToTheLaterCleanup() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let item = try await fixture.video()
        let directory = cache(fixture)
        let foreign = directory.appendingPathComponent("foreign.exporting", isDirectory: true)
        try FileManager.default.createDirectory(at: foreign, withIntermediateDirectories: true)
        try Data([1]).write(to: directory.appendingPathComponent("other.mp4"))
        let remover = Remover(failures: .max)
        let reports = Reports()
        let url = try await optimizer(directory, remover, reports: reports)
            .preparedURL(for: item, profile: .eco)
        let report = try XCTUnwrap(reports.values.first)
        XCTAssertFalse(report.removed)
        XCTAssertEqual(report.attempts, VideoOptimizer.cleanupDelays.count + 1)
        XCTAssertEqual(remover.calls, report.attempts)
        XCTAssertEqual(report.failure, "domain=NSCocoaErrorDomain code=513")
        // The published copy, another copy and another job's folder stay.
        let own = entries(directory).filter {
            $0.hasSuffix(".exporting") && $0 != foreign.lastPathComponent
        }
        XCTAssertEqual(own.count, 1)
        XCTAssertEqual(
            Set(entries(directory)),
            Set(own + [foreign.lastPathComponent, "other.mp4", url.lastPathComponent]))
        // The cleanup of abandoned folders stays as a further safeguard.
        for name in own + [foreign.lastPathComponent] {
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSinceNow: -90_000)],
                ofItemAtPath: directory.appendingPathComponent(name).path)
        }
        _ = try await VideoOptimizer(directory: directory).preparedURL(
            for: item, profile: .balanced)
        XCTAssertEqual(entries(directory).filter { $0.hasSuffix(".exporting") }, [])
    }

    func testCancelledExportStillRemovesItsFolder() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let item = try await fixture.video()
        let directory = cache(fixture)
        let remover = Remover(failures: 3)
        let reports = Reports()
        let job = optimizer(directory, remover, reports: reports)
        let task = Task { try await job.preparedURL(for: item, profile: .eco) }
        try await wait("export folder") {
            entries(directory).contains { $0.hasSuffix(".exporting") }
        }
        task.cancel()
        let error = await assertThrows("cancelled export") { try await task.value }
        XCTAssertTrue(error is CancellationError, String(describing: error))
        XCTAssertEqual(entries(directory), [], "removed before the job ends, nothing published")
        XCTAssertEqual(reports.values.map(\.attempts), [4])
        XCTAssertEqual(remover.retriesOnMain, 0)
    }

    func testTrimDuringTheRetriesKeepsTheCopyThatIsNotYetHandedOver() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let item = try await fixture.video()
        let directory = cache(fixture)
        let remover = Remover(failures: 4)
        let job = optimizer(directory, remover)
        let task = Task { try await job.preparedURL(for: item, profile: .eco) }
        try await wait("first removal") { remover.calls >= 1 }
        try VideoOptimizer(directory: directory).trim(to: 0)
        let url = try await task.value
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        // Afterwards the copy is an ordinary cache member again.
        try VideoOptimizer(directory: directory).trim(to: 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    // MARK: The same copy published twice

    func testTwoConcurrentExportsOfOneKeyUseTheSameCopy() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let item = try await fixture.video()
        let directory = cache(fixture)
        for _ in 0..<3 {
            for name in entries(directory) {
                try FileManager.default.removeItem(at: directory.appendingPathComponent(name))
            }
            let jobs = (0..<2).map { _ in
                Task {
                    try await VideoOptimizer(directory: directory).preparedURL(
                        for: item, profile: .eco)
                }
            }
            let first = try await jobs[0].value
            let second = try await jobs[1].value
            XCTAssertEqual(first, second)
            XCTAssertEqual(entries(directory), [first.lastPathComponent])
        }
    }

    func testCancellingOneOfTwoExportsLeavesTheOtherAndNoFolder() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let item = try await fixture.video()
        let directory = cache(fixture)
        let jobs = (0..<2).map { _ in
            Task {
                try await VideoOptimizer(directory: directory).preparedURL(
                    for: item, profile: .eco)
            }
        }
        try await wait("both folders") {
            entries(directory).filter { $0.hasSuffix(".exporting") }.count == 2
        }
        jobs[0].cancel()
        let error = await assertThrows("cancelled participant") { try await jobs[0].value }
        XCTAssertTrue(error is CancellationError, String(describing: error))
        let url = try await jobs[1].value
        XCTAssertEqual(entries(directory), [url.lastPathComponent])
    }

    func testOnlyACompleteExistingCopyReplacesAFailedPublication() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let item = try await fixture.video()
        let directory = cache(fixture)
        let files = FileManager.default
        let good = try await VideoOptimizer(directory: directory).preparedURL(
            for: item, profile: .eco)
        let copy = try Data(contentsOf: good)
        let wrongSize = try await fixture.video(frames: 480, fps: 24)
        let foreign = try Data(contentsOf: wrongSize.url)
        let short = try await fixture.video(frames: 48, fps: 24)
        let truncated = copy.prefix(copy.count / 2)
        func publish(_ existing: @escaping (URL) throws -> Void) async throws -> URL {
            if files.fileExists(atPath: good.path) { try files.removeItem(at: good) }
            return try await optimizer(
                directory,
                move: { temporary, output in
                    try existing(output)
                    try files.moveItem(at: temporary, to: output)
                }
            ).preparedURL(for: item, profile: .eco)
        }
        let used = try await publish { try copy.write(to: $0) }
        XCTAssertEqual(used, good)
        XCTAssertEqual(entries(directory), [good.lastPathComponent])

        let invalid: [(String, Data)] = [
            ("empty", Data()), ("garbage", Data("broken".utf8)), ("truncated", Data(truncated)),
            ("other picture size", foreign),
            ("other length", try Data(contentsOf: short.url)),
        ]
        for (label, bytes) in invalid {
            let error = await assertThrows(label) { try await publish { try bytes.write(to: $0) } }
            XCTAssertEqual((error as NSError?)?.code, NSFileWriteFileExistsError, label)
            XCTAssertEqual(try Data(contentsOf: good), bytes, "\(label): target untouched")
            XCTAssertEqual(entries(directory), [good.lastPathComponent], label)
        }
        let linked = fixture.store.root.appendingPathComponent("linked.mp4")
        try copy.write(to: linked)
        _ = await assertThrows("link") {
            try await publish { try files.createSymbolicLink(at: $0, withDestinationURL: linked) }
        }
        XCTAssertEqual(entries(directory), [good.lastPathComponent])
    }

    func testOtherMoveFailuresAndCancelledJobsAreNoCacheHit() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let item = try await fixture.video()
        let directory = cache(fixture)
        let files = FileManager.default
        let good = try await VideoOptimizer(directory: directory).preparedURL(
            for: item, profile: .eco)
        let copy = try Data(contentsOf: good)
        try files.removeItem(at: good)
        let denied = await assertThrows("denied move") {
            try await optimizer(
                directory,
                move: { _, output in
                    try copy.write(to: output)
                    throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)
                }
            ).preparedURL(for: item, profile: .eco)
        }
        XCTAssertEqual((denied as NSError?)?.code, NSFileWriteNoPermissionError)
        XCTAssertEqual(entries(directory), [good.lastPathComponent])
        try files.removeItem(at: good)
        let cancelled = await assertThrows("cancelled job") {
            try await Task { @MainActor in
                try await self.optimizer(
                    directory,
                    move: { temporary, output in
                        try copy.write(to: output)
                        withUnsafeCurrentTask { $0?.cancel() }
                        try files.moveItem(at: temporary, to: output)
                    }
                ).preparedURL(for: item, profile: .eco)
            }.value
        }
        XCTAssertTrue(cancelled is CancellationError, String(describing: cancelled))
        XCTAssertEqual(entries(directory), [good.lastPathComponent])
    }

    // MARK: Regular quit

    private struct Quit {
        let library: Library
        let editors: WSSEditorCoordinator
        let maintenance: MaintenanceCoordinator
        /// The regular quit of the app, without AppKit's reply.
        @MainActor func run() async -> (approved: Bool, duration: Duration) {
            let began = ContinuousClock.now
            let approved = await WupsyDelegate.resolveTermination(
                editors: editors, restore: nil, updates: nil, maintenance: maintenance)
            return (approved, ContinuousClock.now - began)
        }
    }

    private func app(
        _ fixture: Fixture, remover: Remover = Remover(failures: 0), limit: Duration = .seconds(3),
        exports: Reports? = nil, gate: ExportGate? = nil
    ) -> Quit {
        let directory = cache(fixture)
        let maintenance = MaintenanceCoordinator()
        let screen = fixture.screen
        let library = Library(
            maintenance: maintenance, storage: fixture.store.storage,
            defaults: fixture.store.defaults, restoreOnLaunch: false,
            targetScreens: { [screen] },
            makeVideoOptimizer: {
                self.optimizer(directory, remover, reports: exports, gate: gate)
            })
        // Wired as in the app.
        let editors = WSSEditorCoordinator(
            maintenance: maintenance, lookup: { try library.wallpaperForEditor(id: $0) },
            onTermination: { library.prepareToQuit() },
            finishRuntime: { await library.finishVideoPreparations(limit: limit) })
        return Quit(library: library, editors: editors, maintenance: maintenance)
    }

    private func play(_ fixture: Fixture, _ library: Library) async throws -> Wallpaper {
        library.profile = .original
        let item = try await fixture.video()
        library.items = [item]
        guard case .accepted = await library.apply(item).outcome else {
            throw ImportFailure.message("Expected an accepted Apply request")
        }
        return item
    }

    private func exporting(_ fixture: Fixture) -> Bool { !fixture.partials().isEmpty }

    func testQuitWithoutAnExportDoesNotWait() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let quit = app(fixture)
        let item = try await play(fixture, quit.library)
        let result = await quit.run()
        print("Wupsy quit without export: \(result.duration)")
        XCTAssertTrue(result.approved)
        XCTAssertLessThan(result.duration, .milliseconds(500))
        XCTAssertEqual(
            fixture.store.defaults.string(forKey: "activeWallpaper"), item.id.uuidString)
    }

    func testQuitDuringAnExportRemovesItAndKeepsTheSelection() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let reports = Reports()
        let gate = ExportGate()
        defer { gate.release() }
        let quit = app(fixture, exports: reports, gate: gate)
        let item = try await play(fixture, quit.library)
        let renderer = try XCTUnwrap(quit.library.renderers.first)
        quit.library.profile = .eco
        try await wait("export running") { gate.entered }
        let result = await quit.run()
        print("Wupsy quit during export: \(result.duration)")
        XCTAssertTrue(result.approved)
        XCTAssertLessThan(result.duration, .seconds(3))
        XCTAssertTrue(gate.cancelledWhileHeld, "the running export is cancelled")
        XCTAssertEqual(gate.running, 0)
        XCTAssertEqual(fixture.partials(), [], "removed when the quit is answered")
        XCTAssertEqual(fixture.copies(), [])
        XCTAssertEqual(reports.values.count, 1)
        XCTAssertTrue(renderer.stopped)
        XCTAssertEqual(renderer.mediaURL, item.url)
        XCTAssertTrue(quit.library.renderers.isEmpty)
        XCTAssertEqual(
            fixture.store.defaults.string(forKey: "activeWallpaper"), item.id.uuidString)
        // Nothing new starts, and nothing arrives late.
        quit.library.profile = .balanced
        guard case .superseded = await quit.library.apply(item).outcome else {
            return XCTFail("Apply after quit")
        }
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(reports.values.count, 1)
        XCTAssertEqual(fixture.partials(), [])
        XCTAssertEqual(fixture.copies(), [])
        XCTAssertTrue(quit.library.renderers.isEmpty)
    }

    func testQuitDuringTheFirstPreparationRemovesItsExport() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let gate = ExportGate()
        defer { gate.release() }
        let quit = app(fixture, gate: gate)
        quit.library.profile = .eco
        let item = try await fixture.video()
        quit.library.items = [item]
        let request = quit.library.apply(item)
        try await wait("export running") { gate.entered }
        let result = await quit.run()
        XCTAssertTrue(result.approved)
        XCTAssertTrue(gate.cancelledWhileHeld, "the running export is cancelled")
        XCTAssertEqual(gate.running, 0)
        XCTAssertEqual(fixture.partials(), [])
        XCTAssertEqual(fixture.copies(), [])
        guard case .superseded = await request.outcome else { return XCTFail("Pending apply") }
    }

    /// The other permitted order: the export has finished and its copy is published
    /// before the quit. The valid cache entry stays, and no work folder remains. The export
    /// is a real one.
    func testQuitAfterACompletedExportKeepsItsPublishedCopy() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let reports = Reports()
        let quit = app(fixture, exports: reports)
        quit.library.profile = .eco
        let item = try await fixture.video()
        quit.library.items = [item]
        let request = quit.library.apply(item)
        guard case .accepted = await request.outcome else { return XCTFail("Apply") }
        let published = fixture.copies()
        XCTAssertEqual(published.count, 1, "the export published its copy")
        XCTAssertEqual(fixture.partials(), [], "its work folder is gone")
        XCTAssertEqual(reports.values.map(\.removed), [true])
        let url = cache(fixture).appendingPathComponent(try XCTUnwrap(published.first))
        let size = QualityProfile.eco.targetSize(CGSize(width: 64, height: 64))
        let before = await VideoOptimizer.isCompleteCopy(
            url, size: size, duration: CMTime(seconds: 10, preferredTimescale: 600))
        XCTAssertTrue(before, "a complete copy")
        let result = await quit.run()
        XCTAssertTrue(result.approved)
        XCTAssertEqual(fixture.copies(), published, "the valid cache entry is kept")
        XCTAssertEqual(fixture.partials(), [])
        XCTAssertEqual(reports.values.count, 1)
        let after = await VideoOptimizer.isCompleteCopy(
            url, size: size, duration: CMTime(seconds: 10, preferredTimescale: 600))
        XCTAssertTrue(after, "still a complete copy after the quit")
        XCTAssertTrue(quit.library.renderers.isEmpty)
    }

    func testQuitDuringACancellationAndDuringRetriesWaitsForTheRemoval() async throws {
        for stopFirst in [true, false] {
            let fixture = try Fixture()
            defer { fixture.cleanUp() }
            let remover = Remover(failures: 4)
            let reports = Reports()
            let gate = ExportGate()
            defer { gate.release() }
            let quit = app(fixture, remover: remover, exports: reports, gate: gate)
            _ = try await play(fixture, quit.library)
            quit.library.profile = .eco
            try await wait("export running") { gate.entered }
            if stopFirst {
                // The export is cancelled and its removal is being retried.
                quit.library.stop()
                try await wait("retrying") { remover.calls >= 2 }
                XCTAssertTrue(exporting(fixture))
            }
            let result = await quit.run()
            XCTAssertTrue(result.approved)
            XCTAssertEqual(fixture.partials(), [], "stop first: \(stopFirst)")
            XCTAssertEqual(reports.values.map(\.attempts), [5])
            XCTAssertEqual(remover.retriesOnMain, 0)
        }
    }

    func testQuitDoesNotWaitWithoutLimitForALongCancellation() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let remover = Remover(failures: 1, slowRetry: 2)
        let reports = Reports()
        let gate = ExportGate()
        defer { gate.release() }
        let quit = app(
            fixture, remover: remover, limit: .milliseconds(300), exports: reports, gate: gate)
        _ = try await play(fixture, quit.library)
        quit.library.profile = .eco
        try await wait("export running") { gate.entered }
        let result = await quit.run()
        print("Wupsy quit with a stuck removal: \(result.duration)")
        XCTAssertTrue(result.approved)
        XCTAssertGreaterThanOrEqual(result.duration, .milliseconds(290))
        XCTAssertLessThan(result.duration, .milliseconds(1500))
        XCTAssertTrue(reports.values.isEmpty, "still removing")
        let ended = await quit.library.finishVideoPreparations(limit: .seconds(10))
        XCTAssertTrue(ended)
        XCTAssertEqual(fixture.partials(), [])
    }
}
