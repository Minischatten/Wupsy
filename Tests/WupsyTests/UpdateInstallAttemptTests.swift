import XCTest

@testable import Wupsy

@MainActor final class UpdateInstallAttemptTests: XCTestCase {
    private var store: UpdateInstallAttemptStore!
    private var root: URL!
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let path = "/Applications/Wupsy.app"

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "WupsyUpdateAttempt-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // A path as the domain keeps the file out of the user's preferences.
        store = .init(domain: root.appendingPathComponent("a").path)
    }
    override func tearDownWithError() throws {
        try store.clear()
        try FileManager.default.removeItem(at: root)
    }
    private func build(_ version: String, _ number: UInt64) throws -> UpdateBuild {
        try UpdateBuild(version: ReleaseVersion(version), build: number)
    }
    private func attempt(_ stage: UpdateInstallAttempt.Stage) throws -> UpdateInstallAttempt {
        .init(
            id: UUID(), stage: stage, from: try build("0.11.0", 8), to: try build("0.12.0", 10),
            date: now, appPath: path)
    }

    func testAssessmentTable() throws {
        typealias Row = (String, UInt64, String, UpdateInstallAttempt.Assessment)
        let other = "/Volumes/Wupsy/Wupsy.app"
        let rows: [(UpdateInstallAttempt.Stage, [Row])] = [
            (
                .approved,
                [
                    ("0.12.0", 10, path, .installed), ("0.11.0", 8, path, .notCompleted),
                    ("0.11.0", 8, other, .undecided),
                ]
            ),
            (
                .begun,
                [
                    ("0.12.0", 10, path, .installedWithoutApproval),
                    ("0.11.0", 8, path, .obsolete), ("0.11.0", 8, other, .undecided),
                ]
            ),
        ]
        for (stage, specific) in rows {
            let attempt = try attempt(stage)
            let common: [Row] = [
                ("0.13.0", 11, path, .obsolete), ("0.10.0", 7, path, .obsolete),
                ("0.11.1", 9, path, .obsolete), ("0.13.0", 11, other, .obsolete),
            ]
            for (version, number, location, expected) in specific + common {
                let running = try build(version, number)
                XCTAssertEqual(
                    attempt.assess(
                        running: running, appPath: location, now: now.addingTimeInterval(60),
                        installerIsActive: false), expected, "\(stage) \(version) \(location)")
                XCTAssertEqual(
                    attempt.assess(
                        running: running, appPath: location,
                        now: now.addingTimeInterval(UpdateInstallAttempt.lifetime),
                        installerIsActive: false), .obsolete, "expired \(stage) \(version)")
            }
            XCTAssertEqual(
                attempt.assess(
                    running: try build("0.11.0", 8), appPath: path, now: now,
                    installerIsActive: true), .undecided, "The exchange may still be running.")
        }
    }
    func testReviewReportsOnceAndKeepsUndecidedAttempts() async throws {
        let store = try XCTUnwrap(store)
        func review(
            _ version: String, _ number: UInt64, active: Bool = false, intact: Bool = true
        ) async throws -> UpdateLaunchReview.Notice? {
            await UpdateLaunchReview.run(
                store: store, running: try build(version, number), appPath: path, now: now,
                installerIsActive: active, isIntact: { intact })
        }
        let none = try await review("0.11.0", 8)
        XCTAssertNil(none)
        for intact in [true, false] {
            for stage in [UpdateInstallAttempt.Stage.begun, .approved] {
                try store.save(attempt(stage))
                let updated = try await review("0.12.0", 10, intact: intact)
                XCTAssertEqual(updated, .updated(version: "0.12.0", intact: intact))
                let again = try await review("0.12.0", 10)
                XCTAssertNil(again)
            }
        }
        try store.save(attempt(.approved))
        let active = try await review("0.11.0", 8, active: true)
        XCTAssertNil(active)
        XCTAssertNotNil(store.load())
        let failed = try await review("0.11.0", 8)
        XCTAssertEqual(failed, .notCompleted(version: "0.12.0"))
        XCTAssertNil(store.load())
        try store.save(attempt(.begun))
        let silent = try await review("0.11.0", 8)
        XCTAssertNil(silent)
        XCTAssertNil(store.load())
    }
    func testStoreReplacesAndSurvivesUnreadableData() async throws {
        try store.save(attempt(.begun))
        let second = try attempt(.approved)
        try store.save(second)
        XCTAssertEqual(UpdateInstallAttemptStore(domain: store.domain).load(), second)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: store.domain))
        defaults.set(Data("broken".utf8), forKey: UpdateInstallAttemptStore.key)
        defaults.synchronize()
        XCTAssertNil(store.load())
        let notice = await UpdateLaunchReview.run(
            store: store, running: try build("0.12.0", 10), appPath: path, now: now,
            installerIsActive: false, isIntact: { true })
        XCTAssertNil(notice)
        XCTAssertFalse(
            LibraryRestorePreferences.keys.contains(UpdateInstallAttemptStore.key),
            "Backups and restores never carry an attempt.")
    }
    func testSignatureCheckFindsDamage() async throws {
        let app = root.appendingPathComponent("Probe.app")
        let macOS = app.appendingPathComponent("Contents/MacOS")
        let resources = app.appendingPathComponent("Contents/Resources")
        for folder in [macOS, resources] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try FileManager.default.copyItem(
            at: URL(fileURLWithPath: "/usr/bin/true"), to: macOS.appendingPathComponent("Probe"))
        try PropertyListSerialization.data(
            fromPropertyList: [
                "CFBundleExecutable": "Probe", "CFBundleIdentifier": "org.local.probe",
                "CFBundlePackageType": "APPL",
            ], format: .xml, options: 0
        ).write(to: app.appendingPathComponent("Contents/Info.plist"))
        try Data("a".utf8).write(to: resources.appendingPathComponent("a.txt"))
        let sign = Process()
        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["--force", "--sign", "-", app.path]
        sign.standardError = FileHandle.nullDevice
        try sign.run()
        sign.waitUntilExit()
        XCTAssertEqual(sign.terminationStatus, 0)
        let intact = await UpdateLaunchReview.signatureIsIntact(app)
        XCTAssertTrue(intact)
        // The same kind of change as in F6.
        try Data("b".utf8).write(to: resources.appendingPathComponent("b.txt"))
        let damaged = await UpdateLaunchReview.signatureIsIntact(app)
        XCTAssertFalse(damaged)
    }
    func testLocationNeedsNoAdministrator() throws {
        let folder = root.appendingPathComponent("Folder")
        let app = folder.appendingPathComponent("Wupsy.app")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        XCTAssertNil(UpdateInstallLocation.problem(of: app))
        // Simulated: real, effective or both.
        for users in [[0], [0, 501]] as [Set<uid_t>] {
            XCTAssertEqual(UpdateInstallLocation.problem(of: app, users: users), .runningAsRoot)
        }
        for locked in [folder, app] {
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o555], ofItemAtPath: locked.path)
            XCTAssertEqual(UpdateInstallLocation.problem(of: app), .notWritable)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o755], ofItemAtPath: locked.path)
        }
        XCTAssertNotNil(
            UpdateInstallLocation.problem(
                of: URL(fileURLWithPath: "/System/Applications/Chess.app")))
        XCTAssertEqual(
            UpdateInstallLocation.problem(
                of: URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/y/d/Wupsy.app")),
            .translocated)
    }
}
