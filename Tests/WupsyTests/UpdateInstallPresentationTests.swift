import AppKit
import Combine
import Sparkle
import XCTest

@testable import Wupsy

final class UpdateReleaseNotesTests: XCTestCase {
    private let both = UpdateReleaseNotes(german: "Neu: Test", english: "New: test")

    /// The way Wupsy resolves its own language from the languages of the system.
    private func appLanguage(_ system: [String]) -> String? {
        Bundle.preferredLocalizations(
            from: Localization.bundle.localizations, forPreferences: system
        ).first
    }
    func testNotesFollowTheResolvedAppLanguage() {
        for (system, language) in [
            (["de-DE"], "de"), (["de-AT", "en-US"], "de"), (["en-US"], "en"), (["en-GB"], "en"),
            // Not supported: Wupsy is English then, whatever the system speaks.
            (["fr-FR"], "en"), (["ja-JP"], "en"), (["es-ES", "it-IT"], "en"), (["ar"], "en"),
            (["zh-Hans-CN"], "en"),
            // Wupsy itself takes the first language it supports, and so do the notes.
            (["fr-FR", "de-DE"], "de"), (["fr-FR", "en-US", "de-DE"], "en"),
        ] {
            XCTAssertEqual(appLanguage(system), language, "\(system)")
            XCTAssertEqual(
                both.selection(language: appLanguage(system)),
                .matching(language == "de" ? "Neu: Test" : "New: test"), "\(system)")
        }
    }
    func testDefaultIsTheLanguageOfTheInterface() {
        let german = Localization.string(.libraryOpen) == "Wupsy öffnen"
        XCTAssertEqual(both.selection(), .matching(german ? "Neu: Test" : "New: test"))
    }
    func testOtherLanguageOnlyIfTheNeededOneIsMissing() {
        for empty in [nil, "", " \n\t"] as [String?] {
            let english = UpdateReleaseNotes(german: empty, english: "New")
            XCTAssertEqual(english.selection(language: "de"), .otherLanguage("New"))
            XCTAssertEqual(english.selection(language: "en"), .matching("New"))
            XCTAssertEqual(english.selection(language: appLanguage(["fr-FR"])), .matching("New"))
            let german = UpdateReleaseNotes(german: "Neu", english: empty)
            XCTAssertEqual(german.selection(language: "en"), .otherLanguage("Neu"))
            XCTAssertEqual(
                german.selection(language: appLanguage(["fr-FR"])), .otherLanguage("Neu"))
            XCTAssertEqual(
                UpdateReleaseNotes(german: empty, english: empty).selection(language: "de"),
                .missing)
        }
    }
}

final class UpdateReminderTests: XCTestCase {
    func testDeclinedVersionReturnsAfterSevenDaysAndNewerOnesAtOnce() throws {
        let name = testDomain("WupsyUpdateReminder")
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var time = start
        let reminder = UpdateReminder(defaults: defaults, now: { time })
        let version = try ReleaseVersion("0.12.0")
        XCTAssertTrue(reminder.allowsAutomaticOffer(of: version))
        reminder.recordDeclined(version)
        for (days, allowed) in [(0.0, false), (1, false), (6.999, false), (7, true), (30, true)] {
            time = start.addingTimeInterval(days * 86_400)
            // A new value reads the stored state, like after a restart.
            XCTAssertEqual(
                UpdateReminder(defaults: defaults, now: { time }).allowsAutomaticOffer(of: version),
                allowed, "\(days)")
        }
        time = start
        XCTAssertTrue(reminder.allowsAutomaticOffer(of: try ReleaseVersion("0.12.1")))
        // Declining again starts another seven days.
        time = start.addingTimeInterval(8 * 86_400)
        reminder.recordDeclined(version)
        time.addTimeInterval(6 * 86_400)
        XCTAssertFalse(reminder.allowsAutomaticOffer(of: version))
    }
    func testBackwardsClockAndSkippedVersion() throws {
        let name = testDomain("WupsyUpdateReminder")
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var time = Date(timeIntervalSince1970: 1_800_000_000)
        let reminder = UpdateReminder(defaults: defaults, now: { time })
        let version = try ReleaseVersion("0.12.0")
        reminder.recordDeclined(version)
        time.addTimeInterval(-365 * 86_400)
        XCTAssertFalse(reminder.allowsAutomaticOffer(of: version))
        time.addTimeInterval(7 * 86_400)
        XCTAssertTrue(reminder.allowsAutomaticOffer(of: version), "Seven days, not a year.")
        defaults.set("0.12.0", forKey: UpdateCheckCoordinator.Key.skipped)
        XCTAssertFalse(reminder.allowsAutomaticOffer(of: version))
        XCTAssertTrue(reminder.allowsAutomaticOffer(of: try ReleaseVersion("0.13.0")))
        XCTAssertFalse(LibraryRestorePreferences.keys.contains(UpdateReminder.Key.version))
        XCTAssertFalse(LibraryRestorePreferences.keys.contains(UpdateReminder.Key.date))
    }
}

/// The real coordinator and window with a simulated engine. Nothing reaches the screen.
@MainActor final class UpdateInstallPresentationTests: XCTestCase {
    private struct Broken: Error {}
    private typealias Text = UpdateInstallText
    private let notes = UpdateReleaseNotes(german: "Neu: Test", english: "New: test")
    private var engine: FakeEngine!
    private var updates: UpdateInstallCoordinator!
    private var presentation: UpdateInstallPresentation!
    private var window: UpdateWindow!
    private var maintenance: MaintenanceCoordinator!
    private var attempts: UpdateInstallAttemptStore!
    private var folder: URL!
    private var suite = ""
    private var defaults: UserDefaults!
    private var time = Date(timeIntervalSince1970: 1_800_000_000)
    // Answers of the replaced parts.
    private var backup: () async -> LibraryBackupResult = { .cancelled }
    private var editors: () async -> WSSEditorApproval? = { WSSEditorApproval([]) }
    private var editorsUnchanged = true
    private var problem: UpdateInstallLocation.Problem?
    private var canOpen = true
    private var launchNotices: [UpdateLaunchReview.Notice] = []
    private var revealed = 0
    private var pages = 0
    private var quits = 0

    override func setUp() async throws {
        _ = NSApplication.shared
        engine = FakeEngine()
        maintenance = MaintenanceCoordinator()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(
            "WupsyUpdateWindow-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        attempts = UpdateInstallAttemptStore(domain: folder.appendingPathComponent("a").path)
        suite = testDomain("WupsyUpdateWindow")
        defaults = UserDefaults(suiteName: suite)
        let installed = UpdateBuild(version: try ReleaseVersion("0.11.0"), build: 8)
        updates = UpdateInstallCoordinator(
            engine: engine,
            environment: .init(
                installed: { installed }, appURL: URL(fileURLWithPath: "/Test/Wupsy.app"),
                locationProblem: { [unowned self] in problem },
                resolveEditors: { [unowned self] in await editors() },
                editorsAreUnchanged: { [unowned self] _ in editorsUnchanged },
                runBackup: { [unowned self] in await backup() }, cancelBackup: {},
                dialogIsOpen: { false }),
            maintenance: maintenance, attempts: attempts,
            limits: .init(
                session: .milliseconds(150), preparation: .milliseconds(600),
                approved: .milliseconds(150), poll: .milliseconds(2)))
        make(language: "de")
    }
    override func tearDown() async throws {
        window.close()
        try attempts.clear()
        try FileManager.default.removeItem(at: folder)
        defaults.removePersistentDomain(forName: suite)
        presentation = nil
        updates = nil
    }
    /// The same coordinator setup with the real engine and a simulated Sparkle.
    private func useSparkleEngine() throws -> (SparkleUpdateEngine, () -> FakeUpdater) {
        let installed = UpdateBuild(version: try ReleaseVersion("0.11.0"), build: 8)
        var updater: FakeUpdater!
        let engine = SparkleUpdateEngine(
            installed: { installed }, feed: nil, helperIsRunning: { false },
            installers: { [] }, leftoverDelay: .milliseconds(5),
            makeUpdater: {
                updater = FakeUpdater($0)
                return updater
            })
        updates = UpdateInstallCoordinator(
            engine: engine,
            environment: .init(
                installed: { installed }, appURL: URL(fileURLWithPath: "/Test/Wupsy.app"),
                locationProblem: { nil }, resolveEditors: { WSSEditorApproval([]) },
                editorsAreUnchanged: { _ in true }, runBackup: { .cancelled },
                cancelBackup: {}, dialogIsOpen: { false }),
            maintenance: maintenance, attempts: attempts)
        make(language: "de")
        return (engine, { updater })
    }
    private func make(language: String, delay: Duration = .milliseconds(1)) {
        window?.close()
        window = UpdateWindow(
            appearance: WupsyAppearance(defaults: defaults), language: language, onScreen: false,
            availableHeight: 900)
        presentation = UpdateInstallPresentation(
            coordinator: updates,
            reminder: UpdateReminder(defaults: defaults, now: { [unowned self] in time }),
            environment: .init(
                installed: { "0.11.0" }, folder: "/Test", language: language,
                canOpenWindow: { [unowned self] in canOpen },
                revealDialog: { [unowned self] in revealed += 1 },
                openDownloadPage: { [unowned self] in pages += 1 },
                quit: { [unowned self] in quits += 1 },
                launchReview: { [unowned self] in
                    launchNotices.isEmpty ? nil : launchNotices.removeFirst()
                }, withdrawalDelay: delay),
            window: window)
    }
    private func until(
        _ what: String, file: StaticString = #filePath, line: UInt = #line,
        _ condition: () -> Bool
    ) async throws {
        for _ in 0..<1500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(2))
        }
        XCTFail(
            "Not reached: \(what); \(updates.state), \(window.content?.title ?? "no window")",
            file: file, line: line)
        throw Broken()
    }
    private func shows(
        _ text: Text, file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        let title = String(
            format: text.text(language: "de"), "0.12.0")
        try await until(title, file: file, line: line) {
            window.isShown && window.content?.title == title
        }
    }
    private func closed(file: StaticString = #filePath, line: UInt = #line) async throws {
        try await until("closed", file: file, line: line) {
            updates.state == .idle && !window.isShown && window.panel == nil
        }
    }
    /// Lets pending refreshes run where nothing visible is expected.
    private func settle() async { try? await Task.sleep(for: .milliseconds(30)) }
    private func press(_ action: UpdateWindowAction) {
        let content = window.content
        XCTAssertTrue(
            content?.dismiss == action || content?.actions.contains(action) == true,
            "\(action) in \(content?.title ?? "no window")")
        window.onAction?(action)
    }
    private func release(_ version: String) throws -> UpdateBuild {
        UpdateBuild(version: try ReleaseVersion(version), build: 9)
    }
    private func offer(_ version: String = "0.12.0", manual: Bool = true) async throws {
        if manual {
            presentation.checkNow()
        } else {
            presentation.offerAutomatically(try ReleaseVersion(version))
        }
        engine.send(.found(try release(version), notes))
        try await until("offer") { window.isShown && window.content?.form == .offer }
    }
    private func result(_ completeness: String) -> LibraryBackupResult {
        .init(
            published: LibraryBackupManifest(
                createdAt: Date(), appVersion: nil, appBuild: nil, completeness: completeness,
                notes: [], wallpapers: [], playlistIDs: [], recovery: [], files: [], fileCount: 1,
                totalLogicalSize: 0), at: URL(fileURLWithPath: "/Test/a.wssbackup"))
    }

    // MARK: Whole operation

    func testOneWindowAccompaniesTheUpdateWithAndWithoutBackup() async throws {
        for withBackup in [true, false] {
            let complete = result("complete")
            var hiddenDuringBackup = false
            backup = { [unowned self] in
                await settle()
                hiddenDuringBackup = !window.isShown && window.panel != nil
                return complete
            }
            presentation.checkNow()
            XCTAssertEqual(window.content?.title, Text.searching.text(language: "de"))
            XCTAssertNil(window.content?.defaultAction)
            XCTAssertTrue(presentation.showsOperation)
            let panel = try XCTUnwrap(window.panel)
            XCTAssertEqual(panel.styleMask, [.titled])
            panel.setFrameTopLeftPoint(NSPoint(x: 90, y: 700))
            let top = panel.frame.maxY
            func assertSamePlace(_ line: UInt = #line) {
                XCTAssertIdentical(window.panel, panel, line: line)
                XCTAssertEqual(panel.frame.maxY, top, accuracy: 1, line: line)
                XCTAssertEqual(panel.frame.minX, 90, accuracy: 1, line: line)
            }
            engine.send(.found(try release("0.12.0"), notes))
            try await until("offer") { window.content?.form == .offer }
            assertSamePlace()
            XCTAssertEqual(panel.styleMask, [.titled, .closable])
            let content = try XCTUnwrap(window.content)
            XCTAssertEqual(content.detail, "Installiert: 0.11.0\nVerfügbar: 0.12.0")
            XCTAssertEqual(content.dismiss, .cancel)
            XCTAssertEqual(content.actions, [.install, .backUpAndInstall])
            XCTAssertEqual(content.defaultAction, .backUpAndInstall)
            XCTAssertEqual(content.notes, "Neu: Test")
            XCTAssertNil(content.notesHint)

            press(withBackup ? .backUpAndInstall : .install)
            try await shows(.downloading)
            XCTAssertEqual(hiddenDuringBackup, withBackup)
            assertSamePlace()
            XCTAssertNil(window.progress.fraction, "No invented value.")
            engine.send(.progress(0.4))
            try await until("progress") { window.progress.fraction == 0.4 }
            engine.send(.preparing)
            try await shows(.preparing)
            XCTAssertNil(window.progress.fraction)
            assertSamePlace()
            engine.send(.ready)
            // Approved in the same call, no question in between.
            XCTAssertEqual(updates.state, .approved)
            try await shows(.restarting)
            XCTAssertNil(window.content?.dismiss)
            XCTAssertEqual(window.content?.actions, [])
            assertSamePlace()
            engine.calls = []
            updates.cancel()
            try await closed()
            XCTAssertFalse(presentation.showsOperation)
        }
    }
    func testIncompleteBackupNeedsConsentAndCancelIsTheDefault() async throws {
        let incomplete = result("incomplete")
        backup = { incomplete }
        for accepted in [false, true] {
            try await offer()
            press(.backUpAndInstall)
            try await shows(.incompleteTitle)
            XCTAssertEqual(window.content?.defaultAction, .cancel)
            XCTAssertEqual(window.content?.dismiss, .cancel)
            press(accepted ? .installAnyway : .cancel)
            if accepted {
                try await shows(.downloading)
                press(.cancel)
            }
            try await closed()
            XCTAssertEqual(engine.calls.contains("download"), accepted)
        }
    }

    // MARK: Automatic search and reminder

    func testAutomaticSearchIsSilentUntilTheSameOffer() async throws {
        try await offer()
        let manual = window.content
        press(.cancel)
        try await closed()
        defaults.removeObject(forKey: UpdateReminder.Key.version)

        presentation.offerAutomatically(try ReleaseVersion("0.12.0"))
        await settle()
        XCTAssertEqual(updates.state, .searching)
        XCTAssertNil(window.panel)
        XCTAssertFalse(presentation.showsOperation)
        // A second result does not start anything next to it.
        presentation.offerAutomatically(try ReleaseVersion("0.13.0"))
        XCTAssertEqual(engine.calls.filter { $0 == "search" }.count, 2)
        engine.send(.found(try release("0.12.0"), notes))
        try await until("offer") { window.isShown }
        XCTAssertEqual(window.content, manual)
        XCTAssertTrue(presentation.showsOperation)
        XCTAssertFalse(presentation.canPresent)
        press(.cancel)
        try await closed()

        for event in [
            UpdateEngineEvent.upToDate, .failed(.network), .failed(.notAuthentic),
            .failed(.search(.offline)), .failed(.search(.missing)),
        ] {
            presentation.offerAutomatically(try ReleaseVersion("0.14.0"))
            engine.send(event)
            try await until("idle") { updates.state == .idle }
            await settle()
            XCTAssertNil(window.panel, "\(event)")
        }
    }
    func testManualRequestRevealsARunningAutomaticSearch() async throws {
        presentation.offerAutomatically(try ReleaseVersion("0.12.0"))
        presentation.checkNow()
        XCTAssertEqual(window.content?.title, Text.searching.text(language: "de"))
        XCTAssertEqual(engine.calls, ["search"])
        engine.send(.failed(.network))
        try await until("message") {
            window.content?.title == UpdateText.failed.text(language: "de")
        }
    }
    /// Discarding a download that Sparkle has kept is no decision of the user.
    func testDiscardedDownloadLeavesTheReminderAlone() async throws {
        let (engine, updater) = try useSparkleEngine()
        let release = try release("0.12.0")
        func discardThenOffer() async throws {
            let checks = updater().checks
            var skipped = false
            engine.found(release, notes, stage: .downloaded) { skipped = $0 == .skip }
            XCTAssertTrue(skipped)
            updater().end()
            try await until("second search") { updater().checks == checks + 1 }
            XCTAssertNil(window.content.flatMap { $0.form == .offer ? $0 : nil })
            engine.found(release, notes, stage: .notDownloaded) { _ in }
            try await until("offer") { window.isShown && window.content?.form == .offer }
        }
        func decline() async throws {
            press(.cancel)
            await settle()
            updater().end()
            try await closed()
        }
        presentation.offerAutomatically(release.version)
        try await discardThenOffer()
        XCTAssertNil(defaults.object(forKey: UpdateReminder.Key.version))
        XCTAssertNil(defaults.object(forKey: UpdateReminder.Key.date))
        try await decline()
        let declined = time
        XCTAssertEqual(defaults.object(forKey: UpdateReminder.Key.date) as? Date, declined)

        time.addTimeInterval(3 * 86_400)
        presentation.checkNow()
        try await discardThenOffer()
        XCTAssertEqual(defaults.object(forKey: UpdateReminder.Key.date) as? Date, declined)
        try await decline()
        time.addTimeInterval(7 * 86_400 - 1)
        presentation.offerAutomatically(release.version)
        XCTAssertEqual(updates.state, .idle)
        time.addTimeInterval(1)
        presentation.offerAutomatically(release.version)
        XCTAssertEqual(updates.state, .searching)
        try await discardThenOffer()
        try await decline()
        XCTAssertNil(defaults.object(forKey: UpdateCheckCoordinator.Key.skipped))
    }
    func testDeclinedVersionWaitsSevenDaysButNeverForAManualSearch() async throws {
        try await offer(manual: false)
        press(.cancel)
        try await closed()
        for _ in 0..<2 {
            presentation.offerAutomatically(try ReleaseVersion("0.12.0"))
            XCTAssertEqual(updates.state, .idle)
            time.addTimeInterval(3 * 86_400)
        }
        try await offer()  // Manual on day six.
        press(.cancel)
        try await closed()
        time.addTimeInterval(6 * 86_400)
        presentation.offerAutomatically(try ReleaseVersion("0.12.0"))
        XCTAssertEqual(updates.state, .idle, "The last refusal counts.")
        try await offer("0.13.0", manual: false)
        press(.cancel)
        try await closed()
        time.addTimeInterval(7 * 86_400)
        try await offer("0.13.0", manual: false)
    }
    func testEngineResultIsCheckedAgainAndAClickMeanwhileIsNotLost() async throws {
        try await offer()
        press(.cancel)
        try await closed()
        for click in [false, true] {
            engine.calls = []
            presentation.offerAutomatically(try ReleaseVersion("0.12.1"))
            engine.send(.found(try release("0.12.0"), notes))
            try await until("withdrawing") { updates.state == .withdrawing }
            XCTAssertNil(window.panel)
            if click { presentation.checkNow() }
            if click {
                try await until("new search") { updates.state == .searching }
                XCTAssertTrue(window.isShown)
                XCTAssertEqual(engine.calls, ["search", "dismissOffer", "search"])
            } else {
                try await closed()
            }
        }
    }
    func testOnlyARefusalByTheUserStartsTheWait() async throws {
        try await offer()
        press(.install)
        try await shows(.downloading)
        engine.send(.failed(.network))
        try await shows(.failedTitle)
        press(.close)
        try await closed()
        XCTAssertNil(defaults.string(forKey: UpdateReminder.Key.version))
        try await offer()
        editors = { nil }
        press(.install)
        try await closed()
        XCTAssertEqual(defaults.string(forKey: UpdateReminder.Key.version), "0.12.0")
    }
    func testExistingAutomaticCheckLeadsToTheOffer() async throws {
        let release = GitHubRelease(
            version: try ReleaseVersion("0.12.0"), url: UpdateInstallPresentation.downloadPage)
        var answers = 0
        let found = UpdateCheckResult.available(
            installed: try ReleaseVersion("0.11.0"), release: release, skipped: false)
        presentation.present(found, manual: false) { action in
            XCTAssertEqual(action, .close)
            answers += 1
        }
        XCTAssertEqual(answers, 1)
        XCTAssertEqual(updates.state, .searching)
        XCTAssertFalse(presentation.canPresent)
        presentation.dismiss()
        XCTAssertEqual(updates.state, .searching, "Ended only by its coordinator.")
    }
    func testOfferWaitsWhileADialogIsOpen() async throws {
        canOpen = false
        presentation.offerAutomatically(try ReleaseVersion("0.12.0"))
        engine.send(.found(try release("0.12.0"), notes))
        await settle()
        XCTAssertFalse(window.isShown)
        XCTAssertTrue(presentation.showsOperation)
        canOpen = true
        try await until("offer") { window.isShown }
    }

    // MARK: Withdrawal

    func testShortWithdrawalDoesNotFlashAndALongOneExplainsItself() async throws {
        make(language: "de", delay: .seconds(5))
        try await offer()
        press(.cancel)
        try await until("withdrawing") { updates.state == .withdrawing }
        XCTAssertEqual(window.content?.form, .offer)
        try await closed()

        make(language: "de")
        try await offer()
        press(.install)
        try await shows(.downloading)
        engine.send(.preparing)
        try await shows(.preparing)
        press(.cancel)
        try await shows(.withdrawing)
        XCTAssertEqual(
            window.content?.detail, Text.withdrawingPreparing.text(language: "de"))
        XCTAssertNil(window.content?.dismiss)
        engine.send(.ready)
        try await closed()
        XCTAssertFalse(engine.calls.contains("approve"))
    }
    func testUnconfirmedWithdrawalWarnsStaysReachableAndPromisesNothing() async throws {
        try await offer()
        press(.install)
        try await shows(.downloading)
        engine.stuck = true
        press(.cancel)
        try await shows(.unconfirmedTitle)
        let detail = try XCTUnwrap(window.content?.detail)
        XCTAssertFalse(detail.contains(Text.unchanged.text(language: "de")))
        XCTAssertEqual(window.content?.actions, [.quitAnyway, .retry])
        XCTAssertEqual(window.content?.defaultAction, .retry)
        // Closing does not hide the problem for good.
        press(.close)
        await settle()
        XCTAssertFalse(window.isShown)
        XCTAssertTrue(presentation.showsOperation)
        presentation.checkNow()
        try await shows(.unconfirmedTitle)
        // A refused quit shows it again as well.
        press(.close)
        let refused = await updates.prepareToQuit()
        XCTAssertFalse(refused)
        try await shows(.unconfirmedTitle)
        // One click is enough after this warning.
        press(.quitAnyway)
        XCTAssertEqual(quits, 1)
        let allowed = await updates.prepareToQuit()
        XCTAssertTrue(allowed)
        _ = updates.completeQuit(editorsApproved: false)
        engine.stuck = false
        press(.retry)
        try await closed()
    }
    func testMenuItemFindsTheWindowAndExistingDialogs() async throws {
        XCTAssertEqual(
            UpdateMenuItem.title(showsOperation: false, language: "de"),
            "Jetzt nach Updates suchen")
        XCTAssertEqual(
            UpdateMenuItem.title(showsOperation: true, language: "de"), "Updatevorgang anzeigen")
        XCTAssertEqual(UpdateMenuItem.title(showsOperation: true, language: "en"), "Show Update")
        try await offer()
        presentation.checkNow()
        XCTAssertEqual(engine.calls, ["search"], "No second search.")
        XCTAssertEqual(window.content?.form, .offer)
        var answer = false
        editors = {
            while !answer { try? await Task.sleep(for: .milliseconds(2)) }
            return nil
        }
        press(.install)
        try await until("hidden") { !window.isShown }
        XCTAssertTrue(presentation.showsOperation)
        presentation.checkNow()
        XCTAssertEqual(revealed, 1)
        XCTAssertFalse(window.isShown)
        answer = true
        try await closed()
    }

    // MARK: Messages

    func testFailuresNameTheirPhaseAndPromiseOnlyWhatIsCertain() async throws {
        let unchanged = Text.unchanged.text(language: "de")
        for failure in [UpdateEngineFailure.network, .notAuthentic, .other(1)] {
            for phase in ["search", "offer", "download", "preparation", "approved"] {
                presentation.checkNow()
                if phase != "search" {
                    engine.send(.found(try release("0.12.0"), notes))
                    if phase != "offer" {
                        try await until("offer") { window.content?.form == .offer }
                        press(.install)
                        try await until("download") { updates.state == .downloading }
                        if phase != "download" { engine.send(.preparing) }
                        if phase == "approved" { engine.send(.ready) }
                    }
                }
                engine.send(.failed(failure))
                try await until("message") {
                    updates.state == .idle && window.content?.form == .message
                }
                let content = try XCTUnwrap(window.content)
                let label = "\(failure) \(phase)"
                switch phase {
                case "search":
                    XCTAssertEqual(content.title, UpdateText.failed.text(language: "de"), label)
                    XCTAssertFalse(content.detail.contains(unchanged), label)
                case "approved":
                    XCTAssertEqual(
                        content.title, Text.notCompletedTitle.text(language: "de"), label)
                    XCTAssertEqual(content.detail, Text.unclearDetail.text(language: "de"), label)
                default:
                    XCTAssertEqual(content.title, Text.failedTitle.text(language: "de"), label)
                    XCTAssertTrue(content.detail.hasSuffix(unchanged), label)
                }
                XCTAssertEqual(
                    content.detail.contains(Text.downloadFailedDetail.text(language: "de")),
                    failure == .network && phase == "download", label)
                XCTAssertEqual(
                    content.actions,
                    failure == .notAuthentic && phase != "approved"
                        ? [.downloadPage] : [.downloadPage, .searchAgain], label)
                XCTAssertFalse(presentation.showsOperation)
                press(.close)
                try await closed()
            }
        }
    }
    /// Fixed texts: only the proven cause is named, and only one message speaks of a missing
    /// internet connection.
    func testSearchFailuresHaveTheirOwnMessages() throws {
        let again = "Bitte versuche es später erneut."
        let later = "Please try again later."
        let cases: [(UpdateEngineFailure, String, String)] = [
            (
                .search(.offline),
                "macOS meldet, dass keine Internetverbindung besteht. Prüfe deine Verbindung und versuche es erneut.",
                "macOS reports that there is no internet connection. Check your connection and try again."
            ),
            (
                .search(.serverUnreachable),
                "Der Update-Server konnte nicht erreicht werden. Das kann an deiner Verbindung oder am Server liegen. "
                    + again,
                "The update server could not be reached. The cause can be your connection or the server. "
                    + later
            ),
            (
                .search(.timedOut), "Der Update-Server hat nicht rechtzeitig geantwortet. " + again,
                "The update server did not respond in time. " + later
            ),
            (
                .search(.missing),
                "Auf dem Server fehlen zurzeit die Updateinformationen. Wupsy kann deshalb nicht feststellen, ob es eine neue Version gibt. Bitte versuche es später erneut oder sieh auf der Downloadseite nach.",
                "The server currently has no update information. Wupsy therefore cannot tell whether there is a new version. Please try again later or have a look at the download page."
            ),
            (
                .search(.serverError), "Der Update-Server meldet eine Störung. " + again,
                "The update server reports a problem. " + later
            ),
            (
                .search(.unreadable),
                "Die Updateinformationen konnten nicht gelesen werden. " + again,
                "The update information could not be read. " + later
            ),
        ]
        let neutral = (
            "Wupsy konnte nicht nach Updates suchen. Die genaue Ursache ist nicht bekannt. "
                + again,
            "Wupsy could not check for updates. The exact cause is not known. " + later
        )
        let unknown = [UpdateEngineFailure.network, .other(0), .other(1), .installerLost]
        for (failure, german, english) in cases + unknown.map({ ($0, neutral.0, neutral.1) }) {
            for (language, text) in ["de": german, "en": english, "fr": english] {
                let content = try XCTUnwrap(
                    UpdateWindowContent(
                        .failed(failure), reached: .searching, installed: "0.11.0",
                        folder: "/Test", language: language))
                XCTAssertEqual(content.title, UpdateText.failed.text(language: language))
                XCTAssertEqual(content.detail, text, "\(failure)")
                XCTAssertEqual(content.actions, [.downloadPage, .searchAgain])
                XCTAssertEqual(content.dismiss, .close)
                XCTAssertEqual(content.form, .message)
            }
        }
    }
    func testEveryNoticeHasItsMessageAndActions() throws {
        typealias Notice = UpdateInstallCoordinator.Notice
        let again: [UpdateWindowAction] = [.downloadPage, .searchAgain]
        let cases: [(Notice, UpdateInstallCoordinator.Stage, Text?, [UpdateWindowAction], Bool)] =
            [
                (.cancelled, .offered, nil, [], false), (.quit, .offered, nil, [], false),
                (.editorsCancelled, .offered, nil, [], false),
                (.incompleteBackupDeclined, .offered, nil, [], false),
                (.withdrawalUnconfirmed, .approved, nil, [], false),
                (.maintenanceActive, .none, .busyTitle, [], false),
                (.backupUnavailable(Broken()), .offered, .busyTitle, [], false),
                (.location(.readOnlyVolume), .none, .locationTitle, [], false),
                (.location(.translocated), .none, .locationTitle, [], false),
                (.location(.notWritable), .none, .locationTitle, [.downloadPage], false),
                (.location(.otherOwner), .none, .locationTitle, [.downloadPage], false),
                (.location(.runningAsRoot), .none, .busyTitle, [], false),
                (.failed(.installerRights), .ready, .failedTitle, again, true),
                (.failed(.unsuitableLocation), .searching, .locationTitle, [], false),
                (.failed(.notWritable), .preparing, .locationTitle, [.downloadPage], false),
                (.failed(.olderVersion), .preparing, .failedTitle, again, true),
                (.failed(.authorizationDeclined), .preparing, .failedTitle, again, true),
                (.failed(.installerLost), .ready, .failedTitle, again, true),
                (.failed(.installerLost), .approved, .notCompletedTitle, again, false),
                (.conditionsChanged, .ready, .failedTitle, [.searchAgain], true),
                (.attemptNotRecorded, .offered, .failedTitle, again, true),
                (.quitRefused, .approved, .failedTitle, [.searchAgain], false),
                (.backupFailed(.archive, Broken()), .offered, .failedTitle, [.searchAgain], true),
            ]
        for language in ["de", "en"] {
            for (notice, reached, title, actions, unchanged) in cases {
                let content = UpdateWindowContent(
                    notice, reached: reached, installed: "0.11.0", folder: "/Test",
                    language: language)
                XCTAssertEqual(content?.title, title?.text(language: language), "\(notice)")
                XCTAssertEqual(content?.actions ?? [], actions, "\(notice)")
                XCTAssertEqual(
                    content?.detail.contains(Text.unchanged.text(language: language)) ?? false,
                    unchanged, "\(notice)")
                XCTAssertEqual(content?.dismiss, content == nil ? nil : .close, "\(notice)")
            }
        }
    }
    func testOnlyADeclinedAuthorizationIsReportedAsSuch() throws {
        let texts = [
            "de": "Die erforderliche Administratorfreigabe wurde nicht erteilt. "
                + "Das Update wurde abgebrochen.",
            "en": "The required administrator authorization was not granted. "
                + "The update was cancelled.",
        ]
        let failures: [UpdateEngineFailure] = [
            .authorizationDeclined, .installerLost, .other(4005), .other(4008), .olderVersion,
        ]
        for (language, text) in texts {
            for failure in failures {
                for reached in [UpdateInstallCoordinator.Stage.preparing, .approved] {
                    let content = try XCTUnwrap(
                        UpdateWindowContent(
                            .failed(failure), reached: reached, installed: "0.11.0",
                            folder: "/Test", language: language))
                    XCTAssertEqual(
                        content.detail.contains(text),
                        failure == .authorizationDeclined && reached == .preparing,
                        "\(failure) \(reached)")
                    XCTAssertEqual(
                        content.detail.contains(Text.unchanged.text(language: language)),
                        reached == .preparing, "\(failure) \(reached)")
                }
            }
        }
    }
    func testActionsOfMessages() async throws {
        problem = .notWritable
        presentation.checkNow()
        try await shows(.locationTitle)
        XCTAssertTrue(window.content?.detail.contains("/Test\n") == true)
        press(.downloadPage)
        XCTAssertEqual(pages, 1)
        try await closed()
        problem = nil
        presentation.checkNow()
        engine.send(.failed(.network))
        try await until("message") { window.content?.form == .message }
        press(.searchAgain)
        try await shows(.searching)
        engine.send(.upToDate)
        try await until("current") {
            window.content?.title == UpdateText.current.text(language: "de")
        }
        XCTAssertEqual(window.content?.defaultAction, .close)
        // The red button and Escape do what the leading button does.
        XCTAssertFalse(window.windowShouldClose(try XCTUnwrap(window.panel)))
        try await closed()
        XCTAssertEqual(quits, 0)
    }
    func testLaunchNoticeAppearsOnceAndWaitsForAnOperation() async throws {
        launchNotices = [.updated(version: "0.12.0", intact: true)]
        await presentation.reviewLaunch()
        try await shows(.updatedTitle)
        XCTAssertFalse(presentation.showsOperation)
        press(.close)
        try await closed()
        await presentation.reviewLaunch()
        await settle()
        XCTAssertNil(window.panel, "Only once.")

        for (notice, title) in [
            (.updated(version: "0.12.0", intact: false), .damagedTitle),
            (.notCompleted(version: "0.12.0"), .notCompletedTitle),
        ] as [(UpdateLaunchReview.Notice, Text)] {
            launchNotices = [notice]
            try await offer()
            await presentation.reviewLaunch()
            XCTAssertEqual(window.content?.form, .offer)
            press(.cancel)
            try await shows(title)
            XCTAssertEqual(window.lastArrival, .visible)
            XCTAssertEqual(window.panel?.accessibilitySubrole(), .standardWindow)
            XCTAssertFalse(
                window.content?.detail.contains(Text.unchanged.text(language: "de")) == true)
            // A warning is not replaced by a new search from the menu.
            XCTAssertTrue(presentation.showsOperation)
            presentation.checkNow()
            XCTAssertEqual(updates.state, .idle)
            press(.close)
            try await closed()
        }
    }

    // MARK: Texts and layout

    func testTextsExistInBothLanguages() {
        for text in Text.allCases {
            let german = text.text(language: "de")
            let english = text.text(language: "en")
            for value in [german, english] {
                XCTAssertFalse(value.isEmpty)
                XCTAssertNotEqual(value, "Wupsy", text.rawValue)
                XCTAssertFalse(value.hasPrefix("updates."), text.rawValue)
            }
            XCTAssertNotEqual(german, english)
            XCTAssertEqual(text.text(language: "fr"), english)
            XCTAssertEqual(
                german.components(separatedBy: "%@").count,
                english.components(separatedBy: "%@").count, text.rawValue)
        }
        let choices: [UpdateWindowAction] = [.backUpAndInstall, .install, .cancel]
        XCTAssertEqual(
            choices.map { $0.title(language: "de") },
            ["Backup erstellen und Update installieren", "Update installieren", "Abbrechen"])
        XCTAssertEqual(
            choices.map { $0.title(language: "en") },
            ["Back Up and Install Update", "Install Update", "Cancel"])
    }
    func testOfferShowsOneLanguageAndTheHints() async throws {
        let long = (1...400).map { "Zeile \($0) <b>x</b> https://example.com" }
            .joined(separator: "\n")
        for (value, language, text, hint) in [
            (notes, "de", "Neu: Test", nil), (notes, "en", "New: test", nil),
            (notes, "fr", "New: test", nil),
            (.init(german: nil, english: "New"), "de", "New", Text.notesOnlyEnglish),
            (.init(german: "Neu", english: nil), "en", "Neu", .notesOnlyGerman),
            (.none, "de", nil, .notesMissing), (.none, "en", nil, .notesMissing),
            (.init(german: long, english: nil), "de", long, nil),
        ] as [(UpdateReleaseNotes, String, String?, Text?)] {
            make(language: language)
            presentation.checkNow()
            engine.send(.found(try release("0.12.0"), value))
            try await until("offer") { window.content?.form == .offer }
            XCTAssertEqual(window.content?.notes, text)
            XCTAssertEqual(window.content?.notesHint, hint?.text(language: language))
            let view = try XCTUnwrap(window.panel?.contentView)
            view.layoutSubtreeIfNeeded()
            let field = view.firstSubview(NSTextView.self)
            XCTAssertEqual(field?.string, text)
            if let field {
                XCTAssertFalse(field.isEditable)
                XCTAssertTrue(field.isSelectable)
                XCTAssertFalse(field.isRichText)
                XCTAssertFalse(field.isAutomaticLinkDetectionEnabled)
            }
            press(.cancel)
            try await closed()
        }
    }
    /// A panel that hides with its inactive app is open but invisible, and VoiceOver points at
    /// an empty place.
    func testWindowStaysVisibleWhileWupsyIsInactive() async throws {
        launchNotices = [.updated(version: "0.12.0", intact: true)]
        await presentation.reviewLaunch()
        try await shows(.updatedTitle)
        XCTAssertEqual(window.panel?.hidesOnDeactivate, false)
        press(.close)
        try await closed()
        // Also for a new panel, and after its style changed with the content.
        try await offer(manual: false)
        XCTAssertEqual(window.panel?.hidesOnDeactivate, false)
        press(.install)
        try await shows(.downloading)
        XCTAssertEqual(window.panel?.hidesOnDeactivate, false)
        XCTAssertEqual(window.panel?.level, .normal, "Other apps can cover it.")
    }
    func testOnlyAManualSearchActivatesAndAnAutomaticOfferComesToTheFront() async throws {
        try await offer(manual: false)
        XCTAssertEqual(window.lastArrival, .inFront)
        XCTAssertEqual(window.panel?.accessibilitySubrole(), .standardWindow)
        // An ordinary dialog again as soon as the user asks for it.
        presentation.checkNow()
        XCTAssertNotEqual(window.panel?.accessibilitySubrole(), .standardWindow)
        press(.cancel)
        try await closed()
        try await offer()
        XCTAssertEqual(window.lastArrival, .activate)
        XCTAssertNotEqual(window.panel?.accessibilitySubrole(), .standardWindow)
        press(.cancel)
        try await closed()
        launchNotices = [.updated(version: "0.12.0", intact: true)]
        await presentation.reviewLaunch()
        try await shows(.updatedTitle)
        XCTAssertEqual(window.lastArrival, .behindKeyWindow)
    }
    func testReturnInsideTheNotesPressesTheDefaultButton() throws {
        var content = UpdateWindowContent(
            form: .offer, title: "A", dismiss: .cancel, actions: [.install, .backUpAndInstall])
        content.notes = "Neu"
        window.show(content, arrival: .key)
        var pressed: [UpdateWindowAction] = []
        window.onAction = { pressed.append($0) }
        let panel = try XCTUnwrap(window.panel)
        panel.contentView?.layoutSubtreeIfNeeded()
        let field = try XCTUnwrap(panel.contentView?.firstSubview(NotesTextView.self))
        for (characters, code) in [("\r", UInt16(36)), ("\u{3}", 76), ("x", 7)] {
            field.keyDown(
                with: try XCTUnwrap(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                        windowNumber: panel.windowNumber, context: nil, characters: characters,
                        charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
            )
        }
        XCTAssertEqual(pressed.first, .backUpAndInstall)
        XCTAssertFalse(pressed.contains(.cancel))
        XCTAssertEqual(field.string, "Neu")
        print("Return keys handled: \(pressed.count)")
    }
    func testEveryWindowFitsInAllSizesAndAppearances() throws {
        let installed = "0.11.0"
        let long = (1...200).map { "• Zeile \($0)" }.joined(separator: "\n")
        for language in ["de", "en"] {
            var contents: [UpdateWindowContent] = [
                .init(.updated(version: "0.12.0", intact: true), installed: installed),
                .init(.updated(version: "0.12.0", intact: false), installed: installed),
                .init(.notCompleted(version: "0.12.0"), installed: installed),
            ]
            for (notice, reached) in [
                (.upToDate, .searching), (.quitRefused, .approved), (.maintenanceActive, .none),
                (.conditionsChanged, .ready), (.attemptNotRecorded, .offered),
                (.location(.translocated), .none), (.location(.otherOwner), .none),
                (.location(.runningAsRoot), .none), (.failed(.installerRights), .ready),
                (.backupFailed(.archive, Broken()), .offered),
                (.failed(.notAuthentic), .downloading), (.failed(.network), .downloading),
                (.failed(.other(1)), .approved), (.failed(.other(1)), .searching),
                (.failed(.search(.offline)), .searching),
                (.failed(.search(.serverUnreachable)), .searching),
                (.failed(.search(.timedOut)), .searching),
                (.failed(.search(.missing)), .searching),
                (.failed(.search(.serverError)), .searching),
                (.failed(.search(.unreadable)), .searching),
            ] as [(UpdateInstallCoordinator.Notice, UpdateInstallCoordinator.Stage)] {
                contents.append(
                    try XCTUnwrap(
                        .init(
                            notice, reached: reached, installed: installed,
                            folder: "/Applications", language: language)))
            }
            var offer = UpdateWindowContent(
                form: .offer, title: UpdateText.available.text(language: language),
                detail: "Installiert: 0.11.0\nVerfügbar: 0.12.0", iconSize: 48, dismiss: .cancel,
                actions: [.install, .backUpAndInstall])
            offer.notesHint = Text.notesMissing.text(language: language)
            contents.append(offer)
            offer.notesTitle = "0.12.0"
            offer.notesHint = Text.notesOnlyEnglish.text(language: language)
            offer.notes = long
            contents.append(offer)
            for scale in WupsyInterfaceScale.allCases {
                let appearance = WupsyAppearance(defaults: defaults)
                appearance.scale = scale
                for name in [
                    NSAppearance.Name.aqua, .darkAqua, .accessibilityHighContrastAqua,
                    .accessibilityHighContrastDarkAqua,
                ] {
                    for content in contents {
                        // The visible area of a screen with 1024 × 640 points.
                        let window = UpdateWindow(
                            appearance: appearance, language: language, onScreen: false,
                            availableHeight: 612)
                        defer { window.close() }
                        window.show(content, arrival: .key)
                        let panel = try XCTUnwrap(window.panel)
                        panel.appearance = NSAppearance(named: name)
                        let view = try XCTUnwrap(panel.contentView)
                        view.layoutSubtreeIfNeeded()
                        XCTAssertEqual(view.frame.width, 560 * scale.factor, accuracy: 1)
                        XCTAssertEqual(view.frame.height, view.fittingSize.height, accuracy: 1)
                        XCTAssertGreaterThan(view.frame.height, 70)
                        XCTAssertLessThanOrEqual(view.frame.height, 612, content.title)
                    }
                }
            }
        }
    }
}

extension NSView {
    fileprivate func firstSubview<View: NSView>(_ type: View.Type) -> View? {
        if let view = self as? View { return view }
        return subviews.lazy.compactMap { $0.firstSubview(type) }.first
    }
}
