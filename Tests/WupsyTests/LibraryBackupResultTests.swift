import AppKit
import XCTest

@testable import Wupsy

/// The result of a whole backup job, with real snapshots and archives of a synthetic
/// library. Only the file dialog, the alert and single phases are replaced.
@MainActor final class LibraryBackupResultTests: XCTestCase {
    private struct Broken: Error {}
    private var fixture: LibraryBackupTests!
    private var maintenance: MaintenanceCoordinator!
    private var library: Library!
    private var alerts: [String] = []
    private var target: URL { fixture.root.appendingPathComponent("result.wssbackup") }
    private let old = Data("old backup".utf8)

    override func setUpWithError() throws {
        fixture = LibraryBackupTests()
        try fixture.setUpWithError()
        try fixture.save([fixture.media()])
        maintenance = MaintenanceCoordinator()
        library = Library(
            maintenance: maintenance, storage: fixture.storage, defaults: fixture.defaults,
            restoreOnLaunch: false)
        alerts = []
        MessageAlert.run = { [unowned self] in alerts.append($0.messageText) }
    }
    override func tearDownWithError() throws {
        MessageAlert.run = { $0.runModal() }
        library.stop()
        library = nil
        maintenance = nil
        try fixture.tearDownWithError()
    }

    private func coordinator(
        checkpoint: @escaping @Sendable (LibraryBackupCheckpoint) throws -> Void = { _ in }
    ) -> LibraryBackupCoordinator {
        LibraryBackupCoordinator(
            maintenance: maintenance, chooseDestination: { [unowned self] in target },
            perform: {
                try await LibraryBackupCoordinator.perform(
                    storage: $0, destination: $1, preferences: $2, release: $3, progress: $4,
                    checkpoint: checkpoint)
            })
    }
    private func assertReleased(
        _ backup: LibraryBackupCoordinator, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertFalse(backup.running, file: file, line: line)
        XCTAssertEqual(maintenance.state, .normal, file: file, line: line)
        XCTAssertNoThrow(try maintenance.reserve(.restore).finish(), file: file, line: line)
        let snapshot = LibraryMutationBarrier.shared.trySnapshot()
        XCTAssertNotNil(snapshot, file: file, line: line)
    }
    private func assertNoTemporaryFile(file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertFalse(
            try FileManager.default.contentsOfDirectory(atPath: fixture.root.path).contains {
                $0.hasPrefix(ProductIdentity.backupPartialPrefix)
            }, file: file, line: line)
    }
    private func wait(
        _ what: String, file: StaticString = #filePath, line: UInt = #line,
        until condition: () -> Bool
    ) async throws {
        // A condition may consume a semaphore, so it must not be asked again once true.
        for _ in 0..<1000 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTFail("Timed out: \(what)", file: file, line: line)
    }

    func testCompleteBackupIsPublishedVerifiedAndReleased() async throws {
        let backup = coordinator()
        guard case .complete(let url, let manifest) = await backup.run(library: library) else {
            return XCTFail("Expected a complete backup")
        }
        XCTAssertEqual(url, target)
        XCTAssertEqual(manifest.wallpapers.count, 1)
        let fd = try LibraryBackupIO.input(target)
        defer { close(fd) }
        try LibraryBackupArchive.verify(fd: fd, expected: manifest)
        assertReleased(backup)
        XCTAssertEqual(alerts, [], "The caller gets the result without a message.")
    }
    func testSuccessIsReturnedOnlyAfterPublication() async throws {
        let reached = DispatchSemaphore(value: 0)
        let proceed = DispatchSemaphore(value: 0)
        let backup = coordinator {
            guard $0 == .publication else { return }
            reached.signal()
            _ = proceed.wait(timeout: .now() + 10)
        }
        var result: LibraryBackupResult?
        let job = Task { result = await backup.run(library: library) }
        try await wait("publication") { reached.wait(timeout: .now()) == .success }
        // Written and verified, but not yet under its final name.
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(result)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        XCTAssertThrowsError(try maintenance.reserve(.restore))
        proceed.signal()
        await job.value
        guard case .complete? = result else { return XCTFail("\(String(describing: result))") }
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.path))
        assertReleased(backup)
    }
    /// The current writer rejects a missing source instead of marking the backup, so
    /// the mark is set on the manifest of a real backup.
    func testIncompleteBackupIsDistinguished() async throws {
        let backup = LibraryBackupCoordinator(
            maintenance: maintenance, chooseDestination: { [unowned self] in target },
            perform: {
                var manifest = try await LibraryBackupCoordinator.perform(
                    storage: $0, destination: $1, preferences: $2, release: $3, progress: $4)
                manifest.completeness = "incomplete"
                return manifest
            })
        guard case .incomplete(let url, _) = await backup.run(library: library) else {
            return XCTFail("Expected an incomplete backup")
        }
        XCTAssertEqual(url, target)
        assertReleased(backup)
        XCTAssertEqual(alerts, [])
        backup.start(library: library)
        try await wait("message") { !alerts.isEmpty }
        XCTAssertEqual(alerts, [BackupText.incomplete.text])
    }
    func testClosedFileDialogIsCancelled() async throws {
        var asked = 0
        let backup = LibraryBackupCoordinator(
            maintenance: maintenance,
            chooseDestination: { [unowned self] in
                asked += 1
                XCTAssertEqual(maintenance.state, .backup)
                return nil
            }, perform: { _, _, _, _, _ in throw Broken() })
        guard case .cancelled = await backup.run(library: library) else {
            return XCTFail("Expected a cancelled backup")
        }
        assertReleased(backup)
        backup.start(library: library)
        assertReleased(backup)
        XCTAssertEqual(asked, 2)
        XCTAssertEqual(alerts, [])
    }
    func testCancelInEveryPhaseKeepsTheOldBackup() async throws {
        try old.write(to: target)
        for phase in LibraryBackupCheckpoint.allCases {
            let reached = DispatchSemaphore(value: 0)
            let proceed = DispatchSemaphore(value: 0)
            let backup = coordinator {
                guard $0 == phase else { return }
                reached.signal()
                _ = proceed.wait(timeout: .now() + 10)
            }
            let job = Task { await backup.run(library: library) }
            try await wait("\(phase)") { reached.wait(timeout: .now()) == .success }
            backup.cancel()
            proceed.signal()
            let result = await job.value
            guard case .cancelled = result else {
                XCTFail("Expected a cancelled backup in \(phase), got \(result)")
                continue
            }
            XCTAssertEqual(try Data(contentsOf: target), old)
            try assertNoTemporaryFile()
            assertReleased(backup)
        }
        XCTAssertEqual(alerts, [])
    }
    /// The cleanup runs in the cancelled task. Failing there would report an error
    /// and leave a copy of the library behind.
    func testCancelledTaskStillRemovesTheSnapshot() async throws {
        let stage = try LibraryBackupStaging(parent: fixture.root)
        try Data("copy".utf8).write(to: stage.url.appendingPathComponent("library.json"))
        let url = stage.url
        try await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            XCTAssertTrue(Task.isCancelled)
            try stage.discard()
        }.value
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
    func testFailureNamesThePhaseAndKeepsTheOldBackup() async throws {
        try old.write(to: target)
        let expected: [(LibraryBackupCheckpoint, LibraryBackupPhase)] = [
            (.snapshot, .snapshot), (.archive, .archive), (.verification, .verification),
            (.publication, .publication),
        ]
        for (checkpoint, phase) in expected {
            let backup = coordinator { if $0 == checkpoint { throw Broken() } }
            guard case .failed(phase, let error) = await backup.run(library: library) else {
                XCTFail("Expected a failure in \(phase)")
                continue
            }
            XCTAssertTrue(error is Broken)
            XCTAssertEqual(try Data(contentsOf: target), old)
            try assertNoTemporaryFile()
            assertReleased(backup)
        }
        XCTAssertEqual(alerts, [])
    }
    /// The real publication refuses a destination that another writer changed.
    func testRefusedPublicationIsAFailure() async throws {
        try old.write(to: target)
        let target = target
        let other = Data("another writer".utf8)
        let backup = coordinator { if $0 == .publication { try other.write(to: target) } }
        guard case .failed(.publication, _) = await backup.run(library: library) else {
            return XCTFail("Expected a failed publication")
        }
        XCTAssertEqual(try Data(contentsOf: target), other)
        assertReleased(backup)
    }
    func testMissingSourceIsAFailureNotAnIncompleteBackup() async throws {
        try FileManager.default.removeItem(at: XCTUnwrap(library.items.first).url)
        let backup = coordinator()
        guard case .failed(.analysis, _) = await backup.run(library: library) else {
            return XCTFail("Expected a failed analysis")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        assertReleased(backup)
    }
    func testActiveMaintenanceJobIsLeftAlone() async throws {
        for job in [MaintenanceCoordinator.Job.backup, .restore] {
            let lease = try maintenance.reserve(job)
            let state = maintenance.state
            let backup = LibraryBackupCoordinator(
                maintenance: maintenance,
                chooseDestination: {
                    XCTFail("No file dialog while another job is active")
                    return nil
                })
            guard case .unavailable(let error) = await backup.run(library: library) else {
                XCTFail("Expected an unavailable backup")
                continue
            }
            XCTAssertEqual(error as? MaintenanceError, .jobActive)
            XCTAssertEqual(maintenance.state, state)
            XCTAssertThrowsError(try maintenance.reserve(.backup))
            lease.finish()
            assertReleased(backup)
        }
    }
    /// A second request neither disturbs the running backup nor takes over its job.
    func testSecondRequestDoesNotDisturbTheRunningBackup() async throws {
        let reached = DispatchSemaphore(value: 0)
        let proceed = DispatchSemaphore(value: 0)
        let backup = coordinator {
            guard $0 == .archive else { return }
            reached.signal()
            _ = proceed.wait(timeout: .now() + 10)
        }
        let job = Task { await backup.run(library: library) }
        try await wait("archive") { reached.wait(timeout: .now()) == .success }
        backup.start(library: library)
        guard case .unavailable = await backup.run(library: library) else {
            return XCTFail("Expected an unavailable backup")
        }
        XCTAssertTrue(backup.running)
        XCTAssertEqual(maintenance.state, .backup)
        proceed.signal()
        guard case .complete = await job.value else { return XCTFail("Expected success") }
        assertReleased(backup)
        XCTAssertEqual(alerts, [])
    }
    func testSettingsBackupKeepsItsMessages() async throws {
        coordinator().start(library: library)
        try await wait("success") { alerts.count == 1 }
        XCTAssertEqual(alerts.last, BackupText.completed.text)
        coordinator { if $0 == .verification { throw Broken() } }.start(library: library)
        try await wait("failure") { alerts.count == 2 }
        XCTAssertEqual(alerts.last, LibraryBackupPhase.verification.failureTitle)
        let lease = try maintenance.reserve(.restore)
        coordinator().start(library: library)
        XCTAssertEqual(alerts.count, 3, "Reported immediately, as from the button.")
        XCTAssertEqual(alerts.last, BackupText.unavailable.text)
        lease.finish()
        let cancelled = coordinator { if $0 == .archive { throw CancellationError() } }
        cancelled.start(library: library)
        try await wait("cancelled") { !cancelled.running }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(alerts.count, 3)
    }
}
