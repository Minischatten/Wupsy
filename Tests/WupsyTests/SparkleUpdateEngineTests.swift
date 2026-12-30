import Sparkle
import XCTest

@testable import Wupsy

/// Answers like Sparkle: one session at a time, replies take effect later.
@MainActor final class FakeUpdater: SparkleUpdating {
    unowned let engine: SparkleUpdateEngine
    var sessionInProgress = false
    var startError: Error?
    /// Sparkle ignores the request, as with a session it does not report.
    var ignoresChecks = false
    var checks = 0
    var starts = 0
    init(_ engine: SparkleUpdateEngine) { self.engine = engine }
    func start() throws {
        starts += 1
        if let startError { throw startError }
    }
    func checkForUpdates() {
        XCTAssertFalse(sessionInProgress, "Parallel session")
        guard !ignoresChecks else { return }
        checks += 1
        sessionInProgress = true
    }
    func end(_ error: Error? = nil) {
        sessionInProgress = false
        engine.sessionEnded(error)
    }
}

/// The translation between Sparkle's callbacks and the update flow. What Sparkle itself
/// does is checked with real updates, see docs/ARCHITECTURE.md.
@MainActor final class SparkleUpdateEngineTests: XCTestCase {
    private var engine: SparkleUpdateEngine!
    private var updater: FakeUpdater!
    private var events: [UpdateEngineEvent] = []
    private var operations: Set<UUID> = []
    private var helper = false
    private var installers: [UpdateInstallerProcess?] = []
    private var startError: Error?
    private let id = UUID()
    private var log: [String] = []

    override func setUp() async throws {
        let installed = UpdateBuild(version: try ReleaseVersion("0.11.0"), build: 8)
        engine = SparkleUpdateEngine(
            installed: { installed }, feed: "https://localhost:1/feed.xml",
            helperIsRunning: { [unowned self] in helper },
            installers: { [unowned self] in installers }, ownUsers: [501],
            leftoverDelay: .milliseconds(10),
            makeUpdater: { [unowned self] in
                updater = FakeUpdater($0)
                updater.startError = startError
                return updater
            })
        engine.onEvent = { [unowned self] in
            operations.insert($0)
            events.append($1)
        }
    }
    private func sparkle(_ code: SUError, _ underlying: Error? = nil) -> NSError {
        NSError(
            domain: SUSparkleErrorDomain, code: Int(code.rawValue),
            userInfo: underlying.map { [NSUnderlyingErrorKey: $0] } ?? [:])
    }
    private func newer() throws -> UpdateBuild {
        UpdateBuild(version: try ReleaseVersion("0.12.0"), build: 9)
    }
    private func reply(_ name: String) -> (SPUUserUpdateChoice) -> Void {
        { [unowned self] in
            log.append(name + [.skip: " skip", .install: " install", .dismiss: " dismiss"][$0]!)
        }
    }
    private func note(_ name: String) -> () -> Void { { [unowned self] in log.append(name) } }
    private func turn() async { try? await Task.sleep(for: .milliseconds(5)) }
    private func found(_ stage: SPUUserUpdateStage = .notDownloaded) throws {
        engine.found(try newer(), .none, stage: stage, reply: reply("offer"))
    }
    private func search() {
        engine.search(id)
        engine.searchBegan(cancellation: note("cancel search"))
    }
    private func offer() throws {
        search()
        try found()
    }
    private func download() throws {
        try offer()
        engine.download()
        engine.downloadBegan(cancellation: note("cancel download"))
    }
    private func prepare() throws {
        try download()
        engine.extractionBegan()
        helper = true
    }
    private func ready() throws {
        try prepare()
        engine.readyToInstall(reply: reply("ready"))
    }

    private func installer(
        _ id: pid_t = 70, start: Int = 1000, micro: Int32 = 5, users: Set<uid_t> = [501]
    ) -> UpdateInstallerProcess {
        .init(id: id, startSeconds: start, startMicroseconds: micro, users: users)
    }
    func testOnlyTheSingleInstallerWithOwnRightsMayBeApproved() throws {
        try ready()
        installers = [installer()]
        XCTAssertTrue(engine.installerHasOwnRights)
        let refused: [(String, [UpdateInstallerProcess?])] = [
            ("root", [installer(users: [0])]), ("other user", [installer(users: [502])]),
            ("effective root", [installer(users: [0, 501])]), ("unreadable", [nil]),
            ("none", []), ("two", [installer(), installer(71)]),
            ("one unreadable", [installer(), nil]),
        ]
        for (name, found) in refused {
            installers = found
            XCTAssertFalse(engine.installerHasOwnRights, name)
        }
        // An earlier success counts for nothing, an earlier refusal neither.
        installers = [installer()]
        XCTAssertTrue(engine.installerHasOwnRights)
        XCTAssertEqual(log, ["offer install"], "Checking approves nothing.")
    }
    func testInstallerFromBeforeTheDownloadIsRefused() throws {
        try offer()
        installers = [installer()]
        engine.download()
        engine.extractionBegan()
        engine.readyToInstall(reply: reply("ready"))
        XCTAssertFalse(engine.installerHasOwnRights)
        // The same number, but a later process.
        installers = [installer(start: 1001)]
        XCTAssertTrue(engine.installerHasOwnRights)
    }
    func testReplacedInstallerIsRefused() throws {
        for other in [installer(71), installer(start: 1001), installer(micro: 6)] {
            try setUpSession()
            engine.extractionReported()
            installers = [installer()]
            engine.extractionReported()
            installers = [other]
            engine.extractionReported()
            engine.readyToInstall(reply: reply("ready"))
            XCTAssertFalse(engine.installerHasOwnRights, "\(other)")
            installers = [installer()]
            XCTAssertTrue(engine.installerHasOwnRights)
            engine.withdrawPrepared()
            updater.end()
        }
        XCTAssertFalse(log.contains("ready install"))
    }
    private func setUpSession() throws {
        installers = []
        try download()
        engine.extractionBegan()
    }
    func testRootAsOwnUserNeverPasses() throws {
        for own in [[0], [0, 501], [501, 502]] as [Set<uid_t>] {
            let engine = SparkleUpdateEngine(
                installed: { try .installed() }, feed: nil, helperIsRunning: { true },
                installers: { [unowned self] in [installer(users: own)] }, ownUsers: own,
                makeUpdater: { FakeUpdater($0) })
            XCTAssertFalse(engine.installerHasOwnRights, "\(own)")
        }
    }
    func testWholeUpdateInOrder() throws {
        XCTAssertTrue(engine.isIdle)
        try offer()
        XCTAssertEqual(updater.starts, 1)
        XCTAssertFalse(engine.isIdle)
        engine.download()
        engine.download()
        XCTAssertEqual(log, ["offer install"], "Each reply is used once.")
        engine.downloadBegan(cancellation: note("cancel download"))
        engine.downloadReceived(10)
        engine.downloadExpects(1000)
        for _ in 0..<1000 { engine.downloadReceived(1) }
        engine.downloadReceived(500)
        engine.extractionBegan()
        helper = true
        XCTAssertFalse(engine.mayInstall)
        engine.readyToInstall(reply: reply("ready"))
        XCTAssertFalse(engine.mayInstall)
        XCTAssertTrue(engine.installerIsActive)
        engine.approve()
        engine.approve()
        XCTAssertTrue(engine.mayInstall)
        engine.installing(appHasQuit: false, askToQuitAgain: note("quit"))
        XCTAssertEqual(log, ["offer install", "ready install"])
        let progress = events.compactMap { event -> Double? in
            if case .progress(let value) = event { return value } else { return nil }
        }
        XCTAssertEqual(progress, progress.sorted())
        XCTAssertEqual(progress.last, 1)
        XCTAssertLessThanOrEqual(progress.count, 200)
        XCTAssertEqual(events.first, .found(try newer()))
        XCTAssertEqual(events.suffix(2), [.preparing, .ready])
        XCTAssertEqual(operations, [id])
    }
    func testOnlyHigherVersionAndBuildIsOffered() throws {
        for (version, build) in [("0.12.0", 8), ("0.11.0", 9), ("0.10.0", 9), ("0.12.0", 7)] {
            events = []
            log = []
            search()
            engine.found(
                UpdateBuild(version: try ReleaseVersion(version), build: UInt64(build)), .none,
                stage: .notDownloaded, reply: reply("offer"))
            XCTAssertEqual(events, [.upToDate], version)
            XCTAssertEqual(log, ["offer dismiss"])
            updater.end()
            XCTAssertTrue(engine.isIdle)
        }
        search()
        engine.found(nil, .none, stage: .notDownloaded, reply: reply("offer"))
        XCTAssertEqual(events.last, .upToDate)
        XCTAssertNil(SparkleUpdateEngine.build(version: "0.12.0", build: "9.1"))
        XCTAssertNil(SparkleUpdateEngine.build(version: "0.12.0", build: "+9"))
        XCTAssertNil(SparkleUpdateEngine.build(version: "0.12.0", build: ""))
        XCTAssertNil(SparkleUpdateEngine.build(version: "0.12", build: "9"))
        XCTAssertEqual(SparkleUpdateEngine.build(version: "0.12.0", build: "9"), try newer())
    }
    func testNotesKeepBothLanguagesApart() {
        let notes = SparkleUpdateEngine.notes([
            "wupsy:releaseNotesGerman": "Neu", "wupsy:releaseNotesEnglish": "New",
            "description": ["content": "<b>both</b>"],
        ])
        XCTAssertEqual(notes, .init(german: "Neu", english: "New"))
        XCTAssertEqual(SparkleUpdateEngine.notes(["description": "x"]), .none)
    }
    func testResultsWithoutOffer() {
        search()
        engine.nothingFound(acknowledgement: note("ok"))
        XCTAssertEqual(events, [.upToDate])
        XCTAssertEqual(log, ["ok"])
        updater.end(sparkle(.noUpdateError))
        XCTAssertEqual(events, [.upToDate], "Reported once.")
        XCTAssertTrue(engine.isIdle)
        search()
        engine.sessionFailed(sparkle(.appcastParseError), acknowledgement: note("ok"))
        updater.end(sparkle(.appcastParseError))
        XCTAssertEqual(events, [.upToDate, .failed(.search(.unreadable))])
        XCTAssertTrue(engine.isIdle)
    }
    func testRefusedStartIsReportedAndTriedAgain() {
        startError = sparkle(.noPublicDSAFoundError)
        engine.search(id)
        XCTAssertEqual(events, [.failed(.other(1))])
        XCTAssertTrue(engine.isIdle)
        startError = nil
        engine.search(id)
        XCTAssertEqual(updater.checks, 1)
        XCTAssertEqual(events.count, 1)
    }
    func testIgnoredCheckDoesNotWaitForever() {
        search()
        updater.end(sparkle(.noUpdateError))
        updater.ignoresChecks = true
        events = []
        engine.search(id)
        XCTAssertEqual(events, [.failed(.other(0))])
        XCTAssertTrue(engine.isIdle)
    }
    func testNoSecondOperation() throws {
        try download()
        let other = UUID()
        engine.search(other)
        XCTAssertEqual(events.last, .failed(.other(0)))
        XCTAssertEqual(operations, [id, other])
        XCTAssertEqual(updater.checks, 1)
        engine.extractionBegan()
        XCTAssertEqual(events.last, .preparing, "The first one continues.")
    }

    // MARK: Withdrawal

    func testWithdrawalBeforeSparkleOffersAWay() throws {
        // Search: the cancellation arrives after the request.
        engine.search(id)
        engine.cancelSearch()
        engine.cancelSearch()
        XCTAssertFalse(engine.isIdle)
        engine.searchBegan(cancellation: note("cancel search"))
        XCTAssertEqual(log, ["cancel search"])
        updater.end()
        XCTAssertTrue(engine.isIdle)
        // Too late for a cancellation: the offer is dismissed, never skipped.
        log = []
        search()
        engine.cancelSearch()
        try found()
        XCTAssertEqual(log, ["cancel search", "offer dismiss"])
        updater.end()
        // Download: same as in the search.
        log = []
        try offer()
        engine.download()
        engine.cancelDownload()
        XCTAssertEqual(log, ["offer install"])
        engine.downloadBegan(cancellation: note("cancel download"))
        XCTAssertEqual(log, ["offer install", "cancel download"])
        updater.end()
        XCTAssertTrue(engine.isIdle)
        XCTAssertFalse(events.contains { if case .failed = $0 { true } else { false } })
    }
    func testOfferIsDismissedWithoutSkipping() throws {
        try offer()
        engine.dismissOffer()
        engine.dismissOffer()
        engine.download()
        XCTAssertEqual(log, ["offer dismiss"])
        XCTAssertFalse(engine.isIdle)
        updater.end()
        XCTAssertTrue(engine.isIdle)
    }
    func testWithdrawalDuringPreparationWaitsForTheInstaller() async throws {
        try prepare()
        engine.cancelDownload()
        XCTAssertEqual(log, ["offer install"])
        engine.readyToInstall(reply: reply("ready"))
        XCTAssertEqual(log, ["offer install", "ready skip"])
        XCTAssertEqual(events.last, .ready)
        engine.approve()
        XCTAssertEqual(log.count, 2)
        updater.end()
        XCTAssertFalse(engine.isIdle, "Not before the helper program has ended.")
        helper = false
        XCTAssertTrue(engine.isIdle)
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(updater.checks, 1)
    }
    /// Sparkle's order after a late cancellation: the end of the download was already
    /// waiting, so the installer is launched although the session ends.
    private func cancelTooLate(launched: Bool = true) throws {
        try download()
        engine.cancelDownload()
        engine.extractionBegan()
        if launched { engine.extractionLaunched() }
        updater.end()
    }
    private func until(_ condition: () -> Bool) async {
        for _ in 0..<400 where !condition() { await turn() }
    }
    func testLateCancellationIsNotConfirmedBeforeTheInstallerWasSeen() async throws {
        for readyFirst in [false, true] {
            log = []
            try cancelTooLate()
            // Far beyond the waiting time: it proves nothing while the installer may start.
            try? await Task.sleep(for: .milliseconds(150))
            XCTAssertFalse(engine.isIdle)
            engine.search(UUID())
            XCTAssertEqual(events.last, .failed(.other(0)), "No new session meanwhile")
            engine.cancelDownload()
            engine.cancelDownload()
            helper = true
            if !readyFirst { try? await Task.sleep(for: .milliseconds(60)) }
            XCTAssertFalse(engine.isIdle)
            engine.readyToInstall(reply: reply("ready"))
            if readyFirst { engine.withdrawPrepared() }
            engine.approve()
            XCTAssertEqual(log, ["offer install", "cancel download", "ready skip"])
            XCTAssertFalse(engine.mayInstall)
            try? await Task.sleep(for: .milliseconds(60))
            XCTAssertFalse(engine.isIdle, "Not before the helper program has ended.")
            helper = false
            await until { engine.isIdle }
            XCTAssertTrue(engine.isIdle)
        }
    }
    func testLateCancellationWhenTheInstallerEndsByItself() async throws {
        try cancelTooLate()
        helper = true
        try? await Task.sleep(for: .milliseconds(60))
        helper = false
        await until { engine.isIdle }
        XCTAssertTrue(engine.isIdle)
        XCTAssertEqual(log, ["offer install", "cancel download"])
    }
    func testLateCancellationWithoutALaunchedInstaller() async throws {
        // A failed launch reaches the user driver, a declined authorization does not.
        for error in [sparkle(.installationError), nil] {
            events = []
            try cancelTooLate(launched: false)
            XCTAssertFalse(engine.isIdle, "Not at once")
            if let error { engine.sessionFailed(error, acknowledgement: note("ok")) }
            await until { engine.isIdle }
            XCTAssertTrue(engine.isIdle)
            updater.end(error)
            XCTAssertTrue(engine.isIdle)
        }
        XCTAssertEqual(updater.checks, 2)
    }
    func testLateMessagesDoNotTouchTheNextOperation() async throws {
        try cancelTooLate()
        helper = true
        try? await Task.sleep(for: .milliseconds(60))
        helper = false
        await until { engine.isIdle }
        log = []
        events = []
        try offer()
        engine.extractionLaunched()
        engine.readyToInstall(reply: reply("late"))
        XCTAssertEqual(log, ["late skip"])
        XCTAssertEqual(events, [.found(try newer())])
        engine.download()
        engine.downloadBegan(cancellation: note("cancel download"))
        engine.extractionBegan()
        engine.extractionLaunched()
        helper = true
        engine.readyToInstall(reply: reply("ready"))
        engine.approve()
        XCTAssertTrue(engine.mayInstall)
        XCTAssertEqual(log, ["late skip", "offer install", "ready install"])
    }
    /// The cancellation owns Sparkle's driver, so its lifetime decides whether a late
    /// installer can be withdrawn and whether anything stays behind.
    func testDriverLivesUntilTheWithdrawalHasEnded() async throws {
        final class Driver {}
        func cancelled(late: Bool) throws -> () -> Bool {
            weak var driver: Driver?
            try offer()
            engine.download()
            autoreleasepool {
                let owned = Driver()
                driver = owned
                engine.downloadBegan(cancellation: { withExtendedLifetime(owned) {} })
            }
            engine.cancelDownload()
            if late {
                engine.extractionBegan()
                engine.extractionLaunched()
            }
            updater.end()
            return { driver != nil }
        }
        for _ in 0..<20 {
            let lives = try cancelled(late: true)
            try? await Task.sleep(for: .milliseconds(15))
            XCTAssertTrue(lives(), "Before the installer was seen")
            helper = true
            try? await Task.sleep(for: .milliseconds(45))
            XCTAssertTrue(lives(), "While the installer runs")
            engine.readyToInstall(reply: reply("ready"))
            XCTAssertTrue(lives(), "The answer is carried out later")
            helper = false
            await until { !lives() }
            XCTAssertFalse(lives())
            XCTAssertTrue(engine.isIdle)
            let early = try cancelled(late: false)
            XCTAssertFalse(early(), "An effective cancellation ends at once")
            XCTAssertTrue(engine.isIdle)
        }
    }
    /// Sparkle keeps a download that the withdrawn installer has already used up and offers it
    /// in the next session.
    func testKeptDownloadIsDiscardedAndLoadedAgain() async throws {
        try cancelTooLate()
        helper = true
        await turn()
        helper = false
        await until { engine.isIdle }
        events = []
        log = []
        let checks = updater.checks
        let next = UUID()
        operations = []
        engine.search(next)
        try found(.downloaded)
        engine.download()
        XCTAssertEqual(log, ["offer skip"], "Never installed")
        XCTAssertEqual(events, [], "Never offered")
        XCTAssertFalse(engine.isIdle)
        updater.end()
        await turn()
        XCTAssertEqual(updater.checks, checks + 2)
        engine.searchBegan(cancellation: note("cancel search"))
        try found()
        XCTAssertEqual(events, [.found(try newer())])
        engine.download()
        engine.downloadBegan(cancellation: note("cancel download"))
        engine.downloadExpects(4)
        for _ in 0..<4 { engine.downloadReceived(1) }
        engine.extractionBegan()
        engine.extractionLaunched()
        helper = true
        engine.readyToInstall(reply: reply("ready"))
        engine.approve()
        XCTAssertTrue(engine.mayInstall)
        XCTAssertEqual(log, ["offer skip", "offer install", "ready install"])
        XCTAssertEqual(
            events,
            [
                .found(try newer()), .progress(0.25), .progress(0.5), .progress(0.75),
                .progress(1), .preparing, .ready,
            ])
        XCTAssertEqual(operations, [next])
    }
    func testKeptDownloadNeverLeadsToAnEndlessSearch() async throws {
        for round in 1...2 {
            events = []
            log = []
            search()
            for _ in 0..<2 {
                try found(.downloaded)
                updater.end()
                await turn()
            }
            XCTAssertEqual(events, [.failed(.other(0))])
            XCTAssertEqual(log, ["offer skip", "offer skip"])
            XCTAssertEqual(updater.checks, 2 * round)
            XCTAssertTrue(engine.isIdle)
        }
        // Together with an installer that comes back every time.
        events = []
        search()
        for stage in [SPUUserUpdateStage.installing, .downloaded, .installing] {
            try found(stage)
            updater.end()
            await turn()
        }
        XCTAssertEqual(events, [.failed(.installerLost)])
        XCTAssertEqual(updater.checks, 7)
        XCTAssertTrue(engine.isIdle)
    }
    func testWithdrawalWhileAKeptDownloadIsDiscarded() async throws {
        // Before: nothing is skipped on the user's behalf.
        search()
        engine.cancelSearch()
        try found(.downloaded)
        updater.end()
        XCTAssertEqual(log, ["cancel search", "offer dismiss"])
        XCTAssertTrue(engine.isIdle)
        // Afterwards: no further search.
        for late in [false, true] {
            search()
            let checks = updater.checks
            try found(.downloaded)
            if !late { engine.cancelSearch() }
            updater.end()
            if late { engine.cancelSearch() }
            await turn()
            XCTAssertEqual(updater.checks, checks)
            XCTAssertTrue(engine.isIdle)
        }
        XCTAssertEqual(events, [])
    }
    func testSeveralLateCancellationsInARow() async throws {
        final class Driver {}
        final class Session { weak var driver: Driver? }
        var sessions: [Session] = []
        for round in 0..<10 {
            log = []
            events = []
            search()
            if round > 0 {
                try found(.downloaded)
                updater.end()
                await turn()
                engine.searchBegan(cancellation: note("cancel search"))
            }
            try found()
            engine.download()
            let session = Session()
            sessions.append(session)
            autoreleasepool {
                let owned = Driver()
                session.driver = owned
                engine.downloadBegan(cancellation: { withExtendedLifetime(owned) {} })
            }
            engine.cancelDownload()
            engine.extractionBegan()
            engine.extractionLaunched()
            updater.end()
            helper = true
            await turn()
            engine.readyToInstall(reply: reply("ready"))
            XCTAssertNotNil(session.driver)
            helper = false
            await until { engine.isIdle && session.driver == nil }
            XCTAssertTrue(engine.isIdle)
            XCTAssertEqual(events, [.found(try newer()), .preparing])
            XCTAssertEqual(
                log, (round > 0 ? ["offer skip"] : []) + ["offer install", "ready skip"])
        }
        XCTAssertTrue(sessions.allSatisfy { $0.driver == nil })
        XCTAssertEqual(updater.checks, 19)
        XCTAssertEqual(updater.starts, 1)
    }
    func testPreparedUpdateIsSkippedOnce() throws {
        try ready()
        engine.withdrawPrepared()
        engine.withdrawPrepared()
        engine.approve()
        XCTAssertEqual(log, ["offer install", "ready skip"])
        XCTAssertFalse(engine.mayInstall)
    }
    func testApprovedUpdateIsWithdrawnInASecondSession() async throws {
        for early in [false, true] {
            events = []
            log = []
            try ready()
            let checks = updater.checks
            engine.approve()
            if early { engine.withdrawApproved() }
            engine.installing(appHasQuit: false, askToQuitAgain: note("quit"))
            XCTAssertEqual(engine.mayInstall, !early)
            engine.withdrawApproved()
            engine.withdrawApproved()
            XCTAssertFalse(engine.mayInstall)
            XCTAssertEqual(log, ["offer install", "ready install", "quit"])
            updater.end()
            XCTAssertFalse(engine.isIdle)
            await turn()
            XCTAssertEqual(updater.checks, checks + 1)
            engine.searchBegan(cancellation: note("cancel search"))
            engine.withdrawApproved()
            try found(.installing)
            XCTAssertEqual(log.last, "offer skip")
            helper = false
            XCTAssertFalse(engine.isIdle)
            updater.end()
            XCTAssertTrue(engine.isIdle)
            XCTAssertEqual(events.last, .ready, "The second session reports nothing.")
        }
    }
    func testRetryCancelsAnInstallerThatStillWaits() async throws {
        try ready()
        engine.approve()
        engine.installing(appHasQuit: false, askToQuitAgain: note("quit"))
        engine.withdrawApproved()
        updater.end()
        await turn()
        // Without the installer the second session is an ordinary search.
        try found()
        XCTAssertEqual(log.last, "offer dismiss")
        updater.end()
        XCTAssertFalse(engine.isIdle)
        engine.withdrawApproved()
        XCTAssertEqual(updater.checks, 3)
        try found(.installing)
        updater.end()
        helper = false
        XCTAssertTrue(engine.isIdle)
    }

    // MARK: Failures

    func testFailureAfterApprovalIsReportedAtOnce() async throws {
        try ready()
        engine.approve()
        engine.sessionFailed(sparkle(.installationError), acknowledgement: note("ok"))
        XCTAssertEqual(events.last, .failed(.installerLost))
        XCTAssertEqual(log.last, "ok")
        updater.end(sparkle(.installationError))
        // An installer that stays is cancelled, but only once. The waiting time of the
        // cleanup starts later than this test's own, so a fixed time could end first.
        await until { updater.checks == 2 }
        XCTAssertEqual(updater.checks, 2)
        try found(.installing)
        XCTAssertEqual(log.last, "offer skip")
        updater.end()
        try? await Task.sleep(for: .milliseconds(40))
        XCTAssertEqual(updater.checks, 2)
        XCTAssertFalse(engine.isIdle)
        helper = false
        XCTAssertTrue(engine.isIdle)
    }
    func testErrorsThatReachOnlyTheDelegate() throws {
        try download()
        updater.end(sparkle(.installationCanceledError))
        XCTAssertEqual(events.last, .failed(.authorizationDeclined))
        events = []
        try download()
        updater.end()
        XCTAssertEqual(events.last, .failed(.other(0)))
    }
    func testInstallerOfAnEarlierOperationIsNeverOffered() async throws {
        search()
        try found(.installing)
        XCTAssertEqual(log, ["offer skip"])
        XCTAssertEqual(events, [])
        updater.end()
        await turn()
        XCTAssertEqual(updater.checks, 2)
        try found()
        XCTAssertEqual(events, [.found(try newer())])
        engine.dismissOffer()
        updater.end()
        // It comes back every time: no endless search.
        events = []
        search()
        try found(.installing)
        updater.end()
        await turn()
        try found(.installing)
        XCTAssertEqual(events, [.failed(.installerLost)])
        updater.end()
        await turn()
        XCTAssertEqual(updater.checks, 4)
        XCTAssertTrue(engine.isIdle)
    }
    func testSparkleNeverSearchesOnItsOwn() async throws {
        XCTAssertThrowsError(try engine.permit(.updates), "No operation")
        search()
        XCTAssertNoThrow(try engine.permit(.updates))
        XCTAssertThrowsError(try engine.permit(.updatesInBackground))
        XCTAssertThrowsError(try engine.permit(.updateInformation))
        updater.end(sparkle(.noUpdateError))
        events = []
        // A refused background check is just ending: wait for it.
        updater.sessionInProgress = true
        engine.search(id)
        XCTAssertEqual(updater.checks, 1)
        engine.sessionFailed(NSError(domain: "x", code: 1), acknowledgement: note("ok"))
        updater.end(NSError(domain: "x", code: 1))
        await turn()
        XCTAssertEqual(updater.checks, 2)
        XCTAssertEqual(events, [])
        updater.end(sparkle(.noUpdateError))
        // Withdrawn meanwhile.
        updater.sessionInProgress = true
        engine.search(id)
        engine.cancelSearch()
        updater.end()
        await turn()
        XCTAssertEqual(updater.checks, 2)
        XCTAssertTrue(engine.isIdle)
    }
    func testCallbacksOutsideOfAnOperationChangeNothing() throws {
        try found()
        engine.readyToInstall(reply: reply("ready"))
        engine.downloadBegan(cancellation: note("cancel"))
        engine.extractionBegan()
        engine.installing(appHasQuit: false, askToQuitAgain: note("quit"))
        engine.sessionFailed(sparkle(.downloadError), acknowledgement: note("ok"))
        engine.sessionEnded(nil)
        engine.approve()
        engine.download()
        XCTAssertEqual(log, ["offer dismiss", "ready skip", "ok"])
        XCTAssertEqual(events, [])
        XCTAssertTrue(engine.isIdle)
        XCTAssertFalse(engine.mayInstall)
    }
    func testFailuresKeepTheirCause() {
        let url = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)
        let inner = NSError(
            domain: SUSparkleErrorDomain, code: 10,
            userInfo: [NSUnderlyingErrorKey: sparkle(.validationError)])
        let cases: [(NSError, UpdateEngineFailure)] = [
            (sparkle(.appcastParseError, sparkle(.validationError)), .notAuthentic),
            (sparkle(.installationError, inner), .notAuthentic),
            (sparkle(.appcastParseError), .other(1000)),
            (sparkle(.downloadError), .network), (sparkle(.downloadError, url), .network),
            (sparkle(.runningFromDiskImageError), .unsuitableLocation),
            (sparkle(.runningTranslocated), .unsuitableLocation),
            (sparkle(.installationCanceledError), .authorizationDeclined),
            (sparkle(.installationAuthorizeLaterError), .other(4008)),
            (sparkle(.installationWriteNoPermissionError), .notWritable),
            (sparkle(.installationError), .installerLost),
            (sparkle(.agentInvalidationError), .installerLost),
            (sparkle(.installationError, sparkle(.downgradeError)), .olderVersion),
            (sparkle(.unarchivingError), .other(3000)),
            (NSError(domain: "x", code: 3002), .other(3002)),
        ]
        for (error, expected) in cases {
            XCTAssertEqual(SparkleUpdateEngine.failure(for: error), expected, "\(error)")
        }
    }
    private func url(_ code: Int, _ underlying: Error? = nil) -> NSError {
        NSError(
            domain: NSURLErrorDomain, code: code,
            userInfo: underlying.map { [NSUnderlyingErrorKey: $0] } ?? [:])
    }
    /// Sparkle's own form of a refused request.
    private func http(_ status: Int, _ text: String? = nil) -> NSError {
        let text =
            text
            ?? "A network error occurred while downloading https://localhost/feed.xml. any (\(status))"
        return NSError(
            domain: SUSparkleErrorDomain, code: Int(SUError.downloadError.rawValue),
            userInfo: [NSLocalizedDescriptionKey: text])
    }
    /// As deep as Sparkle nests the errors of a feed that could not be loaded.
    private func feed(_ cause: NSError) -> NSError {
        sparkle(.downloadError, sparkle(.downloadError, cause))
    }
    func testSearchNamesOnlyProvenCauses() {
        let system = NSError(domain: "kCFErrorDomainCFNetwork", code: -1004)
        let cases: [(NSError, UpdateEngineFailure)] = [
            (feed(url(NSURLErrorNotConnectedToInternet)), .search(.offline)),
            (url(NSURLErrorNotConnectedToInternet), .search(.offline)),
            (feed(url(NSURLErrorCannotFindHost)), .search(.serverUnreachable)),
            (feed(url(NSURLErrorDNSLookupFailed)), .search(.serverUnreachable)),
            (feed(url(NSURLErrorCannotConnectToHost, system)), .search(.serverUnreachable)),
            (feed(url(NSURLErrorTimedOut)), .search(.timedOut)),
            (feed(http(404)), .search(.missing)), (feed(http(410)), .search(.missing)),
            (feed(http(500)), .search(.serverError)), (feed(http(503)), .search(.serverError)),
            (sparkle(.appcastParseError), .search(.unreadable)),
            (
                sparkle(.appcastParseError, NSError(domain: XMLParser.errorDomain, code: 4)),
                .search(.unreadable)
            ),
            // Not proven, so nothing is claimed.
            (feed(url(NSURLErrorNetworkConnectionLost)), .network),
            (feed(url(NSURLErrorSecureConnectionFailed)), .network),
            (feed(url(NSURLErrorServerCertificateUntrusted)), .network),
            (feed(http(403)), .network), (feed(http(429)), .network),
            (feed(system), .network), (sparkle(.downloadError), .network),
            (sparkle(.resumeAppcastError), .other(1004)),
            (NSError(domain: "x", code: 404), .other(404)),
            (NSError(domain: "x", code: NSURLErrorTimedOut), .other(NSURLErrorTimedOut)),
            // Numbers in other texts or errors are no status.
            (feed(http(404, "Not found (404)")), .network),
            (feed(http(404, "Die Adresse wurde nicht gefunden (404)")), .network),
            (
                feed(http(0, "A network error occurred while downloading http://a/(404). any (0)")),
                .network
            ),
            (sparkle(.appcastError, http(404)), .search(.missing)),
            // Security and location keep their own messages, whatever else is in the chain.
            (sparkle(.appcastParseError, sparkle(.validationError)), .notAuthentic),
            (sparkle(.signatureError, feed(url(NSURLErrorTimedOut))), .notAuthentic),
            (sparkle(.runningTranslocated), .unsuitableLocation),
            (sparkle(.installationWriteNoPermissionError), .notWritable),
        ]
        for (error, expected) in cases {
            XCTAssertEqual(SparkleUpdateEngine.searchFailure(for: error), expected, "\(error)")
        }
    }
    /// The same errors after the offer belong to the download.
    func testCausesOfTheSearchAreNotUsedForTheDownload() throws {
        let errors = [
            feed(url(NSURLErrorNotConnectedToInternet)), feed(url(NSURLErrorTimedOut)),
            feed(http(404)), feed(http(503)),
        ]
        for error in errors {
            for reachesDriver in [true, false] {
                events = []
                search()
                if reachesDriver { engine.sessionFailed(error, acknowledgement: {}) }
                updater.end(error)
                XCTAssertEqual(
                    events, [.failed(SparkleUpdateEngine.searchFailure(for: error))])
                XCTAssertNotEqual(events, [.failed(.network)])
                events = []
                try download()
                if reachesDriver { engine.sessionFailed(error, acknowledgement: {}) }
                updater.end(error)
                XCTAssertEqual(events.last, .failed(.network))
                XCTAssertTrue(engine.isIdle)
            }
        }
    }
    func testFeedAddressOfTheAppWinsOverSettings() throws {
        // A bundle of its own, so that no other settings are involved.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
            "WupsyFeed-" + UUID().uuidString + ".app")
        defer { try? FileManager.default.removeItem(at: folder) }
        let contents = folder.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let domain = testDomain("test.wupsy.feed")
        try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": domain, "CFBundleVersion": "8"],
            format: .xml, options: 0
        ).write(to: contents.appendingPathComponent("Info.plist"))
        let settings = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { settings.removePersistentDomain(forName: domain) }
        settings.set("https://localhost:2/other.xml", forKey: "SUFeedURL")
        let bundle = try XCTUnwrap(Bundle(url: folder))
        func address(_ delegate: SPUUpdaterDelegate?) -> String? {
            SPUUpdater(
                hostBundle: bundle, applicationBundle: bundle, userDriver: engine,
                delegate: delegate
            ).feedURL?.absoluteString
        }
        XCTAssertEqual(address(nil), "https://localhost:2/other.xml", "The setting is effective")
        XCTAssertEqual(address(engine), "https://localhost:1/feed.xml")
    }
    func testHelperProcessesBelongToOneApp() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
            "WupsyHelper-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let part = "Contents/Frameworks/Sparkle.framework/Versions/B"
        for name in ["A.app", "B.app"] {
            try FileManager.default.createDirectory(
                at: folder.appendingPathComponent(name).appendingPathComponent(part),
                withIntermediateDirectories: true)
        }
        let app = folder.appendingPathComponent("A.app")
        let tool = app.appendingPathComponent(part).appendingPathComponent("Autoupdate")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/bin/sleep"), to: tool)
        XCTAssertFalse(UpdateHelperProcess.isRunning(for: app))
        let process = Process()
        process.executableURL = tool
        process.arguments = ["20"]
        try process.run()
        defer { process.terminate() }
        XCTAssertTrue(UpdateHelperProcess.isRunning(for: app))
        let found = UpdateHelperProcess.installers(for: app)
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first??.id, process.processIdentifier)
        XCTAssertEqual(found.first??.users, [getuid()])
        XCTAssertEqual(
            UpdateHelperProcess.installers(for: folder.appendingPathComponent("B.app")), [])
        // A process of root is readable without its rights; a missing one gives nothing.
        XCTAssertEqual(UpdateInstallerProcess(id: 1)?.users, [0])
        XCTAssertNil(UpdateInstallerProcess(id: 999_999))
        XCTAssertFalse(UpdateHelperProcess.isRunning(for: folder.appendingPathComponent("B.app")))
        process.terminate()
        process.waitUntilExit()
        XCTAssertFalse(UpdateHelperProcess.isRunning(for: app))
    }
}
