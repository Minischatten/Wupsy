import Darwin
import Foundation
import Sparkle
import os

/// The part of `SPUUpdater` the engine needs. Tests replace it.
@MainActor protocol SparkleUpdating: AnyObject {
    var sessionInProgress: Bool { get }
    func start() throws
    func checkForUpdates()
}
extension SPUUpdater: SparkleUpdating {}

/// Connects the update flow to Sparkle through its public interfaces only. This is the
/// only file that imports Sparkle. Sparkle runs one session at a time and answers every
/// reply later on the main queue, so a withdrawal is remembered until Sparkle offers a
/// way to carry it out.
@MainActor final class SparkleUpdateEngine: NSObject, UpdateEngine {
    private enum Phase {
        case none, searching, offered, downloading, extracting, ready, approved
        /// A second session that only cancels an installer that is still waiting.
        case resuming
    }
    /// Separate plain text elements of the signed feed. Sparkle itself would keep only one
    /// language of a repeated element.
    static let germanNotes = "wupsy:releaseNotesGerman"
    static let englishNotes = "wupsy:releaseNotesEnglish"
    private static let log = Logger(
        subsystem: ProductIdentity.bundleIdentifier, category: "updates")
    private static let refusal = "com.wirdschonsoftware.wupsy.update-refusal"

    var onEvent: ((UUID, UpdateEngineEvent) -> Void)?
    private let installed: () throws -> UpdateBuild
    private let feed: String?
    private let helperIsRunning: () -> Bool
    private let installers: () -> [UpdateInstallerProcess?]
    private let ownUsers: Set<uid_t>
    private let makeUpdater: (SparkleUpdateEngine) -> any SparkleUpdating
    private let leftoverDelay: Duration
    private var updater: (any SparkleUpdating)?
    private var operation: UUID?
    private var phase = Phase.none
    private var withdrawing = false
    /// The operation has already received its final event.
    private var reported = false
    /// Another session, such as a refused background check, has to end first.
    private var waitingForSession = false
    /// An installer of an earlier operation was found and cancelled; search again once.
    private var searchAgain = false
    private var removedInstaller = false
    private var discardedDownload = false
    private var installerWasStarted = false
    /// Sparkle has handed the installer to the system. It can start any time from now on.
    private var installerWasLaunched = false
    /// Installers from before the download; none of them belongs to this update.
    private var earlierInstallers: [UpdateInstallerProcess] = []
    /// The installer of this update, seen while it unpacked the archive.
    private var unpackingInstaller: UpdateInstallerProcess?
    private var expectedLength: UInt64 = 0
    private var receivedLength: UInt64 = 0
    private var sentProgress = 0.0
    // Valid for the current session only, each used once.
    private var cancelRunning: (() -> Void)?
    /// Sparkle's cancellation of the download, kept after its use: it owns the driver that
    /// still reports a prepared update if the cancellation came too late. Without it nobody
    /// could reach that installer, and it would install the update when Wupsy quits.
    private var usedCancel: (() -> Void)?
    private var answer: ((SPUUserUpdateChoice) -> Void)?
    private var askToQuitAgain: (() -> Void)?

    init(
        installed: @escaping () throws -> UpdateBuild, feed: String?,
        helperIsRunning: @escaping () -> Bool,
        installers: @escaping () -> [UpdateInstallerProcess?],
        ownUsers: Set<uid_t> = [getuid(), geteuid()], leftoverDelay: Duration = .seconds(3),
        makeUpdater: @escaping (SparkleUpdateEngine) -> any SparkleUpdating
    ) {
        self.installed = installed
        self.feed = feed
        self.helperIsRunning = helperIsRunning
        self.installers = installers
        self.ownUsers = ownUsers
        self.leftoverDelay = leftoverDelay
        self.makeUpdater = makeUpdater
    }
    convenience init(bundle: Bundle = .main) {
        self.init(
            installed: { try .installed(in: bundle) },
            feed: bundle.infoDictionary?["SUFeedURL"] as? String,
            helperIsRunning: { UpdateHelperProcess.isRunning(for: bundle.bundleURL) },
            installers: { UpdateHelperProcess.installers(for: bundle.bundleURL) },
            makeUpdater: {
                SPUUpdater(
                    hostBundle: bundle, applicationBundle: bundle, userDriver: $0, delegate: $0)
            })
    }

    // MARK: Requests

    var isIdle: Bool {
        phase == .none && updater?.sessionInProgress != true && !installerIsActive
    }
    var installerIsActive: Bool { helperIsRunning() }
    var installerHasOwnRights: Bool {
        let found = installers()
        let refused: String
        if found.count != 1 {
            refused = "\(found.count) installers"
        } else if let installer = found[0] {
            if earlierInstallers.contains(where: installer.isSame)
                || unpackingInstaller.map(installer.isSame) == false
            {
                refused = "not the installer of this update"
            } else if ownUsers.count != 1 || ownUsers.contains(0) || installer.users != ownUsers {
                refused = "other user rights"
            } else {
                return true
            }
        } else {
            refused = "unreadable installer"
        }
        Self.log.error("Update not approved: \(refused, privacy: .public)")
        return false
    }

    func search(_ operation: UUID) {
        guard phase == .none else {
            onEvent?(operation, .failed(.other(0)))
            return
        }
        self.operation = operation
        phase = .searching
        withdrawing = false
        reported = false
        searchAgain = false
        removedInstaller = false
        discardedDownload = false
        installerWasStarted = false
        installerWasLaunched = false
        unpackingInstaller = nil
        if updater == nil {
            let updater = makeUpdater(self)
            // Refused without a key or with a damaged configuration.
            do { try updater.start() } catch {
                report(.failed(Self.failure(for: error)))
                finish()
                return
            }
            self.updater = updater
        }
        check()
    }
    func download() {
        guard phase == .offered, let answer = take(&answer) else { return }
        phase = .downloading
        earlierInstallers = installers().compactMap { $0 }
        expectedLength = 0
        receivedLength = 0
        sentProgress = 0
        answer(.install)
    }
    func approve() {
        guard phase == .ready, let answer = take(&answer) else { return }
        phase = .approved
        answer(.install)
    }
    func cancelSearch() { withdraw() }
    func dismissOffer() { withdraw() }
    func cancelDownload() { withdraw() }
    func withdrawPrepared() { withdraw() }
    func withdrawApproved() { withdraw() }

    /// Uses whatever Sparkle offers right now. Otherwise the next callback calls it again.
    private func withdraw() {
        withdrawing = true
        switch phase {
        case .none: if installerIsActive { cancelWaitingInstaller() }
        case .searching: take(&cancelRunning)?()
        case .downloading:
            guard let cancel = take(&cancelRunning) else { return }
            usedCancel = cancel
            cancel()
        // Dismissing never marks the version as skipped.
        case .offered: take(&answer)?(.dismiss)
        case .extracting, .resuming: break
        // Ends the installer. Unlike in an offer, Sparkle stores no skipped version here.
        case .ready: take(&answer)?(.skip)
        // Asking to quit again makes Sparkle consult `updaterShouldRelaunchApplication`,
        // which ends the session. The installer is cancelled in a second session.
        case .approved: take(&askToQuitAgain)?()
        }
    }
    private func take<T>(_ value: inout T?) -> T? {
        defer { value = nil }
        return value
    }

    // MARK: Sessions

    private func check() {
        guard let updater else { return }
        if updater.sessionInProgress {
            waitingForSession = true
            return
        }
        updater.checkForUpdates()
        // Sparkle only logs a refused request.
        if !updater.sessionInProgress, phase != .none {
            report(.failed(.other(0)))
            finish()
        }
    }
    private func cancelWaitingInstaller() {
        phase = .resuming
        check()
    }
    /// Sparkle does not want a new session inside the callback that ends the previous one.
    private func later(_ action: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async { MainActor.assumeIsolated { action() } }
    }
    private func finish() {
        phase = .none
        operation = nil
        cancelRunning = nil
        usedCancel = nil
        answer = nil
        askToQuitAgain = nil
        waitingForSession = false
    }
    private func report(_ event: UpdateEngineEvent) {
        guard let operation, !reported else { return }
        switch event {
        case .upToDate, .failed: reported = true
        case .found, .progress, .preparing, .ready: break
        }
        onEvent?(operation, event)
    }
    func sessionEnded(_ error: Error?) {
        cancelRunning = nil
        answer = nil
        askToQuitAgain = nil
        guard phase != .none else { return }
        if waitingForSession {
            waitingForSession = false
            later { [self] in
                if withdrawing, phase == .searching { finish() } else { check() }
            }
            return
        }
        if phase == .extracting, withdrawing {
            endLateInstaller()
            return
        }
        if phase == .approved, withdrawing {
            later { [self] in cancelWaitingInstaller() }
            return
        }
        if searchAgain, !withdrawing {
            searchAgain = false
            later { [self] in if withdrawing { finish() } else { check() } }
            return
        }
        // Some errors, such as a declined authorization, reach only the delegate.
        if phase != .resuming, !withdrawing {
            report(.failed(error.map(failure) ?? .other(0)))
        }
        let wasResuming = phase == .resuming
        finish()
        if installerWasStarted, !wasResuming { removeLeftoverInstaller() }
    }
    /// The cancellation came too late: Sparkle launches the installer although the session has
    /// ended. It is withdrawn as soon as it is ready. A launched installer counts as gone only
    /// after its process has been seen; no waiting time proves that it will not start.
    private func endLateInstaller() {
        Task { [self] in
            if !installerWasLaunched { try? await Task.sleep(for: leftoverDelay) }
            while installerWasLaunched, phase == .extracting, !installerIsActive {
                try? await Task.sleep(for: .milliseconds(20))
            }
            let cancel = usedCancel
            finish()
            while installerIsActive { try? await Task.sleep(for: .milliseconds(20)) }
            withExtendedLifetime(cancel) {}
        }
    }
    /// Normally the installer ends by itself after an error. One that keeps waiting could
    /// still install the update when Wupsy quits.
    private func removeLeftoverInstaller() {
        Task { [weak self, leftoverDelay] in
            try? await Task.sleep(for: leftoverDelay)
            guard let self, phase == .none, installerIsActive else { return }
            cancelWaitingInstaller()
        }
    }

    // MARK: Results of a session

    func searchBegan(cancellation: @escaping () -> Void) {
        guard phase == .searching, !waitingForSession else { return }
        cancelRunning = cancellation
        if withdrawing { withdraw() }
    }
    func found(
        _ build: UpdateBuild?, _ notes: UpdateReleaseNotes, stage: SPUUserUpdateStage,
        reply: @escaping (SPUUserUpdateChoice) -> Void
    ) {
        cancelRunning = nil
        if stage == .installing {
            // Never an offer: this installer belongs to an operation that has ended.
            reply(.skip)
            guard phase == .searching else { return }
            if removedInstaller { report(.failed(.installerLost)) } else { searchAgain = true }
            removedInstaller = true
            return
        }
        if stage == .downloaded, phase == .searching, !withdrawing {
            // After a late cancellation Sparkle can keep the download as resumable although the
            // withdrawn installer has already used it up. Skipping it here discards it.
            reply(.skip)
            if discardedDownload { report(.failed(.other(0))) } else { searchAgain = true }
            discardedDownload = true
            return
        }
        guard phase == .searching, !withdrawing else {
            reply(.dismiss)
            return
        }
        guard let build, (try? build.isNewer(than: installed())) == true else {
            reply(.dismiss)
            report(.upToDate)
            return
        }
        phase = .offered
        answer = reply
        report(.found(build, notes))
    }
    func downloadBegan(cancellation: @escaping () -> Void) {
        guard phase == .downloading else { return }
        cancelRunning = cancellation
        if withdrawing { withdraw() }
    }
    func downloadExpects(_ length: UInt64) {
        expectedLength = length
        receivedLength = 0
    }
    func downloadReceived(_ length: UInt64) {
        guard phase == .downloading, !withdrawing, expectedLength > 0 else { return }
        receivedLength &+= length
        let value = min(1, Double(receivedLength) / Double(expectedLength))
        guard value - sentProgress >= 0.005 || (value == 1 && sentProgress < 1) else { return }
        sentProgress = value
        report(.progress(value))
    }
    func extractionBegan() {
        guard phase == .downloading else { return }
        cancelRunning = nil
        installerWasStarted = true
        phase = .extracting
        report(.preparing)
    }
    func extractionLaunched() {
        if phase == .extracting { installerWasLaunched = true }
    }
    /// The installer itself reports this progress, so it is running now.
    func extractionReported() {
        guard phase == .extracting, unpackingInstaller == nil else { return }
        let found = installers()
        if found.count == 1 { unpackingInstaller = found[0] }
    }
    func readyToInstall(reply: @escaping (SPUUserUpdateChoice) -> Void) {
        guard phase == .extracting || phase == .downloading else {
            reply(.skip)
            return
        }
        phase = .ready
        answer = reply
        // First of all, before anybody else can react.
        if withdrawing { withdraw() }
        report(.ready)
    }
    func installing(appHasQuit: Bool, askToQuitAgain: @escaping () -> Void) {
        guard phase == .approved, !appHasQuit else { return }
        self.askToQuitAgain = askToQuitAgain
        if withdrawing { withdraw() }
    }
    func sessionFailed(_ error: Error, acknowledgement: () -> Void) {
        if phase != .none, phase != .resuming, !waitingForSession {
            report(
                (error as NSError).domain == Self.refusal
                    ? .upToDate : .failed(failure(error)))
        }
        // Without it the session would never end.
        acknowledgement()
    }
    func nothingFound(acknowledgement: () -> Void) {
        if phase == .searching, !waitingForSession { report(.upToDate) }
        acknowledgement()
    }

    // MARK: Translation

    /// The original error goes to the log: Sparkle writes its texts there, Wupsy the codes.
    private func failure(_ error: Error) -> UpdateEngineFailure {
        let failure =
            phase == .searching ? Self.searchFailure(for: error) : Self.failure(for: error)
        if !reported {
            let codes = Self.chain(error).map { "\($0.domain) \($0.code)" }
            Self.log.error(
                "\(String(describing: failure), privacy: .public): \(codes.joined(separator: " > "), privacy: .public)"
            )
        }
        return failure
    }

    static func build(version: String, build: String) -> UpdateBuild? {
        guard !build.isEmpty, build.utf8.allSatisfy({ (48...57).contains($0) }),
            let number = UInt64(build), let version = try? ReleaseVersion(version)
        else { return nil }
        return UpdateBuild(version: version, build: number)
    }
    static func notes(_ properties: [AnyHashable: Any]) -> UpdateReleaseNotes {
        .init(
            german: properties[germanNotes] as? String,
            english: properties[englishNotes] as? String)
    }
    /// The error and its underlying errors, outermost first.
    private static func chain(_ error: Error) -> [NSError] {
        var errors = [error as NSError]
        while errors.count < 12,
            let next = errors.last?.userInfo[NSUnderlyingErrorKey] as? NSError
        { errors.append(next) }
        return errors
    }
    /// Names the cause of a failed search only if the error proves it. Everything that is
    /// not about loading or reading the feed keeps its meaning, above all `notAuthentic`.
    static func searchFailure(for error: Error) -> UpdateEngineFailure {
        let failure = failure(for: error)
        switch failure {
        case .network, .other: break
        default: return failure
        }
        let errors = chain(error)
        if let network = errors.last(where: { $0.domain == NSURLErrorDomain }) {
            switch network.code {
            case NSURLErrorNotConnectedToInternet: return .search(.offline)
            case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed,
                NSURLErrorCannotConnectToHost:
                return .search(.serverUnreachable)
            case NSURLErrorTimedOut: return .search(.timedOut)
            default: return failure
            }
        }
        if let status = errors.last.flatMap(httpStatus) {
            switch status {
            case 404, 410: return .search(.missing)
            case 500...599: return .search(.serverError)
            default: return failure
            }
        }
        let unreadable = errors.contains {
            $0.domain == SUSparkleErrorDomain
                && $0.code == Int(SUError.appcastParseError.rawValue)
        }
        return unreadable ? .search(.unreadable) : failure
    }
    /// Sparkle 2.11.2 passes a refused request on without the response: the status exists only
    /// at the end of this fixed, never translated text of `SPUDownloader`. Any other text
    /// gives no status. `SparkleFeedErrorTests` shows whether a new Sparkle keeps it.
    static func httpStatus(_ error: NSError) -> Int? {
        guard error.domain == SUSparkleErrorDomain,
            error.code == Int(SUError.downloadError.rawValue),
            let text = error.userInfo[NSLocalizedDescriptionKey] as? String,
            text.hasPrefix("A network error occurred while downloading "),
            let end = text.range(of: #"\([1-5][0-9]{2}\)$"#, options: .regularExpression)
        else { return nil }
        return Int(text[end].dropFirst().dropLast())
    }
    /// Sparkle wraps the actual cause, so the whole chain counts.
    static func failure(for error: Error) -> UpdateEngineFailure {
        let errors = chain(error)
        let codes = errors.filter { $0.domain == SUSparkleErrorDomain }.map { OSStatus($0.code) }
        let isNetwork = errors.contains { $0.domain == NSURLErrorDomain }
        func has(_ values: SUError...) -> Bool { values.contains { codes.contains($0.rawValue) } }
        if has(.validationError, .signatureError) { return .notAuthentic }
        if has(.downgradeError) { return .olderVersion }
        if has(.installationCanceledError) { return .authorizationDeclined }
        if has(.installationWriteNoPermissionError) { return .notWritable }
        if has(.runningFromDiskImageError, .runningTranslocated) { return .unsuitableLocation }
        if isNetwork || has(.downloadError) { return .network }
        if has(.installationError, .agentInvalidationError) { return .installerLost }
        return .other((error as NSError).code)
    }
}

// MARK: - Sparkle's callbacks

extension SparkleUpdateEngine: SPUUserDriver {
    func show(
        _ request: SPUUpdatePermissionRequest,
        reply: @escaping (SUUpdatePermissionResponse) -> Void
    ) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: false, sendSystemProfile: false))
    }
    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        searchBegan(cancellation: cancellation)
    }
    func showUpdateFound(
        with item: SUAppcastItem, state: SPUUserUpdateState,
        reply: @escaping (SPUUserUpdateChoice) -> Void
    ) {
        found(
            Self.build(version: item.displayVersionString, build: item.versionString),
            Self.notes(item.propertiesDictionary), stage: state.stage, reply: reply)
    }
    // Notes come from the signed feed only; nothing is loaded separately.
    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}
    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        nothingFound(acknowledgement: acknowledgement)
    }
    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        sessionFailed(error, acknowledgement: acknowledgement)
    }
    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        downloadBegan(cancellation: cancellation)
    }
    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        downloadExpects(expectedContentLength)
    }
    func showDownloadDidReceiveData(ofLength length: UInt64) { downloadReceived(length) }
    func showDownloadDidStartExtractingUpdate() { extractionBegan() }
    func showExtractionReceivedProgress(_ progress: Double) { extractionReported() }
    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        readyToInstall(reply: reply)
    }
    func showInstallingUpdate(
        withApplicationTerminated applicationTerminated: Bool,
        retryTerminatingApplication: @escaping () -> Void
    ) {
        installing(
            appHasQuit: applicationTerminated, askToQuitAgain: retryTerminatingApplication)
    }
    func showUpdateInstalledAndRelaunched(
        _ relaunched: Bool, acknowledgement: @escaping () -> Void
    ) { acknowledgement() }
    func dismissUpdateInstallation() {}
}

extension SparkleUpdateEngine: SPUUpdaterDelegate {
    /// Fixed: takes precedence over an address in the user's settings.
    func feedURLString(for updater: SPUUpdater) -> String? { feed }
    /// Sparkle never searches on its own, whatever its settings say.
    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        try permit(updateCheck)
    }
    func permit(_ check: SPUUpdateCheck) throws {
        if check != .updates || phase == .none { throw NSError(domain: Self.refusal, code: 1) }
    }
    func updater(
        _ updater: SPUUpdater, shouldProceedWithUpdate updateItem: SUAppcastItem,
        updateCheck: SPUUpdateCheck
    ) throws {
        // Sparkle compares the build only.
        guard !updateItem.isInformationOnlyUpdate,
            let build = Self.build(
                version: updateItem.displayVersionString, build: updateItem.versionString),
            build.isNewer(than: try installed())
        else { throw NSError(domain: Self.refusal, code: 2) }
    }
    func updater(
        _ updater: SPUUpdater, shouldDownloadReleaseNotesForUpdate updateItem: SUAppcastItem
    ) -> Bool { false }
    /// Despite its name called right after the installer has been launched.
    func updater(_ updater: SPUUpdater, didExtractUpdate item: SUAppcastItem) {
        extractionLaunched()
    }
    func updaterShouldRelaunchApplication(_ updater: SPUUpdater) -> Bool { mayInstall }
    var mayInstall: Bool { phase == .approved && !withdrawing }
    func updater(
        _ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck,
        error: Error?
    ) { sessionEnded(error) }
}

/// Sparkle's program that replaces the app. The start time tells it from a later process
/// with the same number.
struct UpdateInstallerProcess: Equatable {
    let id: pid_t
    let startSeconds: Int
    let startMicroseconds: Int32
    /// Effective, real and saved user.
    let users: Set<uid_t>

    func isSame(as other: Self) -> Bool {
        id == other.id && startSeconds == other.startSeconds
            && startMicroseconds == other.startMicroseconds
    }
    /// Readable for processes of every user. Nil if there is no such process.
    init?(id: pid_t) {
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, id]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        guard sysctl(&name, UInt32(name.count), &info, &size, nil, 0) == 0,
            size == MemoryLayout<kinfo_proc>.size, info.kp_proc.p_pid == id
        else { return nil }
        let start = info.kp_proc.p_un.__p_starttime
        self.init(
            id: id, startSeconds: start.tv_sec, startMicroseconds: start.tv_usec,
            users: [
                info.kp_eproc.e_ucred.cr_uid, info.kp_eproc.e_pcred.p_ruid,
                info.kp_eproc.e_pcred.p_svuid,
            ])
    }
    init(id: pid_t, startSeconds: Int, startMicroseconds: Int32, users: Set<uid_t>) {
        self.id = id
        self.startSeconds = startSeconds
        self.startMicroseconds = startMicroseconds
        self.users = users
    }
}

/// Sparkle's helper programs inside the given app. Other apps have their own.
enum UpdateHelperProcess {
    static func isRunning(for app: URL) -> Bool { !running(for: app).isEmpty }
    /// Every running installer of the app; nil for one that cannot be read reliably.
    static func installers(for app: URL) -> [UpdateInstallerProcess?] {
        running(for: app).filter { $0.path.hasSuffix("/Autoupdate") }.map { found in
            // The path has to belong to the same process as the rights.
            guard let before = UpdateInstallerProcess(id: found.id),
                running(for: app).contains(where: { $0 == found }),
                UpdateInstallerProcess(id: found.id) == before
            else { return nil }
            return before
        }
    }
    private static func running(for app: URL) -> [(id: pid_t, path: String)] {
        guard let resolved = realpath(app.path, nil) else { return [] }
        defer { free(resolved) }
        let folder = String(cString: resolved) + "/Contents/Frameworks/Sparkle.framework/"
        var ids = [pid_t](repeating: 0, count: Int(max(0, proc_listallpids(nil, 0))) + 64)
        let count = proc_listallpids(&ids, Int32(ids.count * MemoryLayout<pid_t>.size))
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        return ids.prefix(Int(max(0, count))).compactMap { id in
            guard proc_pidpath(id, &path, UInt32(path.count)) > 0 else { return nil }
            let path = String(cString: path)
            return path.hasPrefix(folder) ? (id, path) : nil
        }
    }
}
