import Darwin
import XCTest

@testable import Wupsy

final class LegacyFolderCleanupTests: XCTestCase {
    var base: URL!
    var support: URL { base.appendingPathComponent("Support") }
    var wallpapers: URL { support.appendingPathComponent("Wallpapers") }
    var context: WupsyLaunchContext {
        .init(supportRoot: support, preferenceDomain: "legacy-cleanup.tests." + UUID().uuidString)
    }
    let files = FileManager.default
    static let historical = ["NativeProjects", "Packages", "Loose"]

    override func setUpWithError() throws {
        base = files.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("legacy-cleanup.tests." + UUID().uuidString)
        try files.createDirectory(at: wallpapers, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws {
        // Restore permissions a test may have removed before deleting the fixture.
        chmod(wallpapers.path, 0o755)
        try files.removeItem(at: base)
    }
    func dir(_ name: String) throws {
        try files.createDirectory(
            at: wallpapers.appendingPathComponent(name), withIntermediateDirectories: true)
    }
    func exists(_ name: String) -> Bool {
        (try? files.attributesOfItem(atPath: wallpapers.appendingPathComponent(name).path)) != nil
    }
    func listing() -> [String] {
        ((try? files.contentsOfDirectory(atPath: wallpapers.path)) ?? []).sorted()
    }

    func testAllThreeEmptyFoldersAreRemovedAndActiveFoldersStay() throws {
        for name in Self.historical + ["Media", "Web", "WSS"] { try dir(name) }
        XCTAssertEqual(
            LegacyFolderCleanup.run(context: context),
            .finished(removed: ["NativeProjects", "Packages", "Loose"]))
        XCTAssertEqual(listing(), ["Media", "WSS", "Web"])
        // Repeating is harmless.
        XCTAssertEqual(LegacyFolderCleanup.run(context: context), .finished(removed: []))
        XCTAssertEqual(listing(), ["Media", "WSS", "Web"])
    }
    func testSingleFoldersAndAlreadyMissingFolders() throws {
        for name in Self.historical {
            try dir(name)
            XCTAssertEqual(LegacyFolderCleanup.run(context: context), .finished(removed: [name]))
            XCTAssertEqual(listing(), [])
        }
        XCTAssertEqual(LegacyFolderCleanup.run(context: context), .finished(removed: []))
    }
    func testMissingWallpapersAndMissingSupportRootAreRegular() throws {
        try files.removeItem(at: wallpapers)
        XCTAssertEqual(LegacyFolderCleanup.run(context: context), .finished(removed: []))
        XCTAssertFalse(exists(""))
        try files.removeItem(at: support)
        XCTAssertEqual(LegacyFolderCleanup.run(context: context), .finished(removed: []))
        XCTAssertFalse(files.fileExists(atPath: support.path))
    }
    func testNonEmptyDirectoriesAndDSStoreStayUnchanged() throws {
        for name in Self.historical {
            try dir(name + "/project")
            try Data("x".utf8).write(
                to: wallpapers.appendingPathComponent(name + "/project/scene.wss.json"))
        }
        XCTAssertEqual(LegacyFolderCleanup.run(context: context), .finished(removed: []))
        for name in Self.historical {
            XCTAssertEqual(
                try Data(
                    contentsOf: wallpapers.appendingPathComponent(
                        name + "/project/scene.wss.json")), Data("x".utf8))
        }
        // A folder holding only .DS_Store is deliberately not empty.
        for name in Self.historical {
            try files.removeItem(at: wallpapers.appendingPathComponent(name))
            try dir(name)
            try Data().write(to: wallpapers.appendingPathComponent(name + "/.DS_Store"))
        }
        XCTAssertEqual(LegacyFolderCleanup.run(context: context), .finished(removed: []))
        for name in Self.historical { XCTAssertTrue(exists(name + "/.DS_Store")) }
    }
    func testSymlinksAndRegularFilesUnderTheNamesStayUnchanged() throws {
        let outside = base.appendingPathComponent("outside")
        try files.createDirectory(at: outside, withIntermediateDirectories: true)
        try files.createSymbolicLink(
            at: wallpapers.appendingPathComponent("NativeProjects"), withDestinationURL: outside)
        try Data("file".utf8).write(to: wallpapers.appendingPathComponent("Packages"))
        let dangling = wallpapers.appendingPathComponent("Loose")
        try files.createSymbolicLink(
            at: dangling, withDestinationURL: base.appendingPathComponent("none"))
        XCTAssertEqual(LegacyFolderCleanup.run(context: context), .finished(removed: []))
        XCTAssertEqual(
            try files.destinationOfSymbolicLink(
                atPath: wallpapers.appendingPathComponent("NativeProjects").path), outside.path)
        XCTAssertTrue(files.fileExists(atPath: outside.path))
        XCTAssertEqual(
            try Data(contentsOf: wallpapers.appendingPathComponent("Packages")), Data("file".utf8))
        XCTAssertEqual(
            try files.destinationOfSymbolicLink(atPath: dangling.path),
            base.appendingPathComponent("none").path)
    }
    func testLinksInTheParentChainAreNotFollowed() throws {
        // Wallpapers is a link to a directory holding removable-looking empty folders.
        let outside = base.appendingPathComponent("outside-wallpapers")
        for name in Self.historical {
            try files.createDirectory(
                at: outside.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        try files.removeItem(at: wallpapers)
        try files.createSymbolicLink(at: wallpapers, withDestinationURL: outside)
        XCTAssertEqual(LegacyFolderCleanup.run(context: context), .skipped)
        for name in Self.historical {
            XCTAssertTrue(files.fileExists(atPath: outside.appendingPathComponent(name).path))
        }
        // The support root itself being a link is refused as well.
        try files.removeItem(at: wallpapers)
        let realSupport = base.appendingPathComponent("RealSupport")
        for name in Self.historical {
            try files.createDirectory(
                at: realSupport.appendingPathComponent("Wallpapers/" + name),
                withIntermediateDirectories: true)
        }
        try files.removeItem(at: support)
        try files.createSymbolicLink(at: support, withDestinationURL: realSupport)
        XCTAssertEqual(LegacyFolderCleanup.run(context: context), .finished(removed: []))
        XCTAssertFalse(
            files.fileExists(atPath: realSupport.appendingPathComponent(".restore").path))
        for name in Self.historical {
            XCTAssertTrue(
                files.fileExists(
                    atPath: realSupport.appendingPathComponent("Wallpapers/" + name).path))
        }
    }
    func testActiveRestoreLockAndJournalSkipCleanup() throws {
        for name in Self.historical { try dir(name) }
        do {
            let held = try RestoreTransactionIO(root: support)
            XCTAssertEqual(LegacyFolderCleanup.run(context: context), .skipped)
            withExtendedLifetime(held) {}
        }
        XCTAssertEqual(listing().sorted(), Self.historical.sorted())
        XCTAssertEqual(
            LegacyFolderCleanup.run(context: context, journalPresent: { _ in true }), .skipped)
        XCTAssertEqual(
            LegacyFolderCleanup.run(
                context: context, journalPresent: { _ in throw CocoaError(.fileReadNoPermission) }),
            .skipped)
        XCTAssertEqual(listing().sorted(), Self.historical.sorted())
    }
    func testCleanupFailureNeverPreventsStart() throws {
        for name in Self.historical { try dir(name) }
        // Without write permission the system refuses every removal.
        XCTAssertEqual(chmod(wallpapers.path, 0o555), 0)
        var constructed = false
        try WupsyStartup.run(context: context) { constructed = true }
        XCTAssertTrue(constructed)
        XCTAssertEqual(listing().sorted(), Self.historical.sorted())
    }

    // No restore infrastructure without work

    var restoreFolder: URL { support.appendingPathComponent(".restore") }
    func testNoRestoreInfrastructureWithoutHistoricalFolders() throws {
        // New installation: support root without Wallpapers.
        try files.removeItem(at: wallpapers)
        XCTAssertEqual(LegacyFolderCleanup.run(context: context), .finished(removed: []))
        XCTAssertFalse(files.fileExists(atPath: restoreFolder.path))
        // Existing library with only the active folders.
        for name in ["Media", "Web", "WSS"] { try dir(name) }
        XCTAssertEqual(LegacyFolderCleanup.run(context: context), .finished(removed: []))
        XCTAssertFalse(files.fileExists(atPath: restoreFolder.path))
        // Links and files under the names are no candidates either.
        try files.createSymbolicLink(
            at: wallpapers.appendingPathComponent("Packages"), withDestinationURL: base)
        try Data("f".utf8).write(to: wallpapers.appendingPathComponent("Loose"))
        XCTAssertEqual(LegacyFolderCleanup.run(context: context), .finished(removed: []))
        XCTAssertFalse(files.fileExists(atPath: restoreFolder.path))
        XCTAssertEqual(listing(), ["Loose", "Media", "Packages", "WSS", "Web"])
        // Full startup on such a library does not create it either.
        var constructed = false
        try WupsyStartup.run(context: context, constructRuntime: { constructed = true })
        XCTAssertTrue(constructed)
        XCTAssertFalse(files.fileExists(atPath: restoreFolder.path))
    }
    func testWallpapersLinkIsNoCandidateAndCreatesNothing() throws {
        let outside = base.appendingPathComponent("outside")
        try files.createDirectory(
            at: outside.appendingPathComponent("Packages"), withIntermediateDirectories: true)
        try files.removeItem(at: wallpapers)
        try files.createSymbolicLink(at: wallpapers, withDestinationURL: outside)
        XCTAssertEqual(LegacyFolderCleanup.run(context: context), .skipped)
        XCTAssertFalse(files.fileExists(atPath: restoreFolder.path))
        XCTAssertTrue(files.fileExists(atPath: outside.appendingPathComponent("Packages").path))
    }
    func testExistingRestoreInfrastructureStaysUnchanged() throws {
        let foreign = restoreFolder.appendingPathComponent("foreign/keep")
        try files.createDirectory(
            at: foreign.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("keep".utf8).write(to: foreign)
        let lock = restoreFolder.appendingPathComponent("transaction.lock")
        try Data("lock".utf8).write(to: lock)
        func state() -> [String: Data] {
            var result: [String: Data] = [:]
            for case let path as String in files.enumerator(atPath: restoreFolder.path)! {
                let url = restoreFolder.appendingPathComponent(path)
                result[path] = (try? Data(contentsOf: url)) ?? Data()
            }
            return result
        }
        let before = state()
        XCTAssertEqual(LegacyFolderCleanup.run(context: context), .finished(removed: []))
        XCTAssertEqual(state(), before)
        try dir("Packages")
        XCTAssertEqual(LegacyFolderCleanup.run(context: context), .finished(removed: ["Packages"]))
        XCTAssertEqual(
            state().filter { $0.key == "foreign/keep" }, ["foreign/keep": Data("keep".utf8)])
        XCTAssertTrue(files.fileExists(atPath: lock.path))
    }
    func testActualCleanupStillTakesTheLockAndRemovesEmptyFolders() throws {
        try dir("Loose")
        XCTAssertEqual(LegacyFolderCleanup.run(context: context), .finished(removed: ["Loose"]))
        XCTAssertTrue(
            files.fileExists(atPath: restoreFolder.appendingPathComponent("transaction.lock").path))
        // The lock still excludes a concurrent transaction.
        try dir("Loose")
        let held = try RestoreTransactionIO(root: support)
        XCTAssertEqual(LegacyFolderCleanup.run(context: context), .skipped)
        withExtendedLifetime(held) {}
        XCTAssertTrue(exists("Loose"))
    }

    // Startup order and recovery

    func testRunsOnceAfterRecoveryAndBeforeRuntime() throws {
        for name in Self.historical { try dir(name) }
        var events: [String] = []
        var cleanupRuns = 0
        try WupsyStartup.run(
            context: context, probe: { _ in true },
            recover: { _ in
                events.append("recover")
                XCTAssertEqual(self.listing().sorted(), Self.historical.sorted())
            },
            cleanup: { context in
                events.append("cleanup")
                cleanupRuns += 1
                _ = LegacyFolderCleanup.run(context: context, journalPresent: { _ in false })
            },
            constructRuntime: {
                events.append("runtime")
                XCTAssertEqual(self.listing(), [])
            }
        )
        XCTAssertEqual(events, ["recover", "cleanup", "runtime"])
        XCTAssertEqual(cleanupRuns, 1)
    }
    func testFailedRecoveryNeitherCleansNorStarts() throws {
        for name in Self.historical { try dir(name) }
        var cleaned = false
        var constructed = false
        XCTAssertThrowsError(
            try WupsyStartup.run(
                context: context, probe: { _ in true },
                recover: { _ in throw MaintenanceError.drainFailed },
                cleanup: { _ in cleaned = true }, constructRuntime: { constructed = true }
            ))
        XCTAssertFalse(cleaned)
        XCTAssertFalse(constructed)
        XCTAssertEqual(listing().sorted(), Self.historical.sorted())
    }
    func testRemainingJournalPreventsCleanupInRealStartup() throws {
        for name in Self.historical { try dir(name) }
        try files.createDirectory(
            at: support.appendingPathComponent(".restore"), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: support.appendingPathComponent(".restore/journal.json"))
        var constructed = false
        // The injected recovery leaves the journal in place; cleanup must refuse.
        try WupsyStartup.run(
            context: context, recover: { _ in }, constructRuntime: { constructed = true })
        XCTAssertTrue(constructed)
        XCTAssertEqual(listing().sorted(), Self.historical.sorted())
    }

    // Real restore transactions

    func fixtureWithRestoredB() async throws -> (
        LibraryRestoreTransactionTests, PreparedLibraryRestore
    ) {
        let fixture = LibraryRestoreTransactionTests()
        try fixture.setUpWithError()
        try fixture.a(full: false)
        let prepared = try await fixture.b()
        return (fixture, prepared)
    }
    func testRestoreRecreatesFoldersAndNextStartRemovesOnlyEmptyOnes() async throws {
        let (fixture, prepared) = try await fixtureWithRestoredB()
        defer { try? fixture.tearDownWithError() }
        _ = try fixture.transaction().publish(prepared, quiescence: fixture.lease)
        let wallpapers = fixture.root.appendingPathComponent("Wallpapers")
        let before = try files.contentsOfDirectory(atPath: wallpapers.path).sorted()
        XCTAssertEqual(before, ["Loose", "Media", "NativeProjects", "Packages", "WSS", "Web"])
        var constructed = false
        try WupsyStartup.run(
            context: .init(supportRoot: fixture.root, preferenceDomain: fixture.domain)
        ) { constructed = true }
        XCTAssertTrue(constructed)
        XCTAssertEqual(
            try files.contentsOfDirectory(atPath: wallpapers.path).sorted(),
            ["Media", "WSS", "Web"])
        try fixture.assertB(prepared.plan)
    }
    func testCommittedCrashIsRecoveredBeforeCleanup() async throws {
        let (fixture, prepared) = try await fixtureWithRestoredB()
        defer { try? fixture.tearDownWithError() }
        try fixture.crash(prepared, point: .afterCommit)
        var constructed = false
        try WupsyStartup.run(
            context: .init(supportRoot: fixture.root, preferenceDomain: fixture.domain)
        ) {
            constructed = true
            XCTAssertFalse(
                self.files.fileExists(
                    atPath: fixture.root.appendingPathComponent(".restore/journal.json").path))
        }
        XCTAssertTrue(constructed)
        XCTAssertEqual(
            try files.contentsOfDirectory(
                atPath: fixture.root.appendingPathComponent("Wallpapers").path
            ).sorted(), ["Media", "WSS", "Web"])
        try fixture.assertB(prepared.plan)
    }
    func testPendingTransactionCleanupKeepsFolders() async throws {
        let (fixture, prepared) = try await fixtureWithRestoredB()
        defer { try? fixture.tearDownWithError() }
        var transaction = try fixture.transaction()
        transaction.checkpoint = { point, _ in
            if point == .cleanupEntry { throw LibraryBackupError("cleanup failure") }
        }
        XCTAssertTrue(try transaction.publish(prepared, quiescence: fixture.lease).cleanupPending)
        var constructed = false
        // Recovery is injected away, so the journal stays; cleanup must refuse to run.
        try WupsyStartup.run(
            context: .init(supportRoot: fixture.root, preferenceDomain: fixture.domain),
            probe: { _ in false }, constructRuntime: { constructed = true })
        XCTAssertTrue(constructed)
        XCTAssertEqual(
            try files.contentsOfDirectory(
                atPath: fixture.root.appendingPathComponent("Wallpapers").path
            ).sorted(), ["Loose", "Media", "NativeProjects", "Packages", "WSS", "Web"])
    }
    func testRecoveryDataSurvivesBackupRestoreAndCleanup() async throws {
        let fixture = LibraryRestoreTransactionTests()
        try fixture.setUpWithError()
        defer { try? fixture.tearDownWithError() }
        try fixture.a(full: false)
        let orphan = UUID()
        // Source library with an orphan project and empty Packages/Loose.
        let sourceWallpapers = fixture.fixture.storage.deletingLastPathComponent()
            .appendingPathComponent("Wallpapers")
        _ = try fixture.fixture.native("Wallpapers/NativeProjects/" + orphan.uuidString, id: orphan)
        for name in ["Packages", "Loose"] {
            try files.createDirectory(
                at: sourceWallpapers.appendingPathComponent(name), withIntermediateDirectories: true
            )
        }
        let prepared = try await fixture.b(empty: true)
        XCTAssertEqual(prepared.plan.manifest.recovery.map(\.originalProjectID), [orphan])
        _ = try fixture.transaction().publish(prepared, quiescence: fixture.lease)
        let project = fixture.root.appendingPathComponent(
            "Wallpapers/NativeProjects/" + orphan.uuidString)
        let before = try ManagedLibraryTests().snapshot(project)
        try WupsyStartup.run(
            context: .init(supportRoot: fixture.root, preferenceDomain: fixture.domain)
        ) {}
        let names = try files.contentsOfDirectory(
            atPath: fixture.root.appendingPathComponent("Wallpapers").path)
        XCTAssertTrue(names.contains("NativeProjects"))
        XCTAssertFalse(names.contains("Packages"))
        XCTAssertFalse(names.contains("Loose"))
        XCTAssertEqual(try ManagedLibraryTests().snapshot(project), before)
        XCTAssertFalse(before.isEmpty)
    }
}
