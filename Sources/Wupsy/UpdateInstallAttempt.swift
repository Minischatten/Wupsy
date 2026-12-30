import CoreFoundation
import Foundation
import Security

/// Remembers an installation beyond the end of the process.
struct UpdateInstallAttempt: Codable, Equatable {
    enum Stage: String, Codable { case begun, approved }
    let id: UUID
    var stage: Stage
    let fromVersion: String
    let fromBuild: UInt64
    let toVersion: String
    let toBuild: UInt64
    let date: Date
    let appPath: String

    init(
        id: UUID, stage: Stage, from: UpdateBuild, to: UpdateBuild, date: Date, appPath: String
    ) {
        self.id = id
        self.stage = stage
        fromVersion = from.version.description
        fromBuild = from.build
        toVersion = to.version.description
        toBuild = to.build
        self.date = date
        self.appPath = appPath
    }

    static let lifetime: TimeInterval = 30 * 24 * 60 * 60
    enum Assessment: Equatable {
        case installed
        /// The app ended before the approval, and the prepared update was installed.
        case installedWithoutApproval
        case notCompleted
        case obsolete
        /// Another copy of the app is running, or the installer still works.
        case undecided
    }
    func assess(
        running: UpdateBuild, appPath: String, now: Date, installerIsActive: Bool
    ) -> Assessment {
        guard now.timeIntervalSince(date) < Self.lifetime else { return .obsolete }
        let version = running.version.description
        if running.build == toBuild, version == toVersion {
            return stage == .approved ? .installed : .installedWithoutApproval
        }
        guard running.build == fromBuild, version == fromVersion else { return .obsolete }
        guard appPath == self.appPath, !installerIsActive else { return .undecided }
        return stage == .approved ? .notCompleted : .obsolete
    }
}

/// Explicit preference domain with confirmed synchronization, like the restore.
struct UpdateInstallAttemptStore {
    enum Failure: Error { case notDurable }
    static let key = "updates.installAttempt"
    let domain: String
    var synchronizeDomain: (String) -> Bool = {
        CFPreferencesSynchronize($0 as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    private func synchronize() throws {
        guard synchronizeDomain(domain) else { throw Failure.notDurable }
    }
    private func set(_ data: Data?) throws {
        CFPreferencesSetValue(
            Self.key as CFString, data as CFData?, domain as CFString, kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost)
        try synchronize()
        guard stored() as? Data == data else { throw Failure.notDurable }
    }
    private func stored() -> CFPropertyList? {
        CFPreferencesCopyValue(
            Self.key as CFString, domain as CFString, kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost)
    }
    func load() -> UpdateInstallAttempt? {
        (stored() as? Data).flatMap {
            try? JSONDecoder().decode(UpdateInstallAttempt.self, from: $0)
        }
    }
    func save(_ attempt: UpdateInstallAttempt) throws {
        try set(JSONEncoder().encode(attempt))
        guard load() == attempt else { throw Failure.notDurable }
    }
    func clear() throws { if stored() != nil { try set(nil) } }
}

/// The remembered attempt, assessed once at the next launch. Never prevents the launch.
enum UpdateLaunchReview {
    enum Notice: Equatable {
        /// `intact` is false if the installed app fails its signature check.
        case updated(version: String, intact: Bool)
        /// Possibly interrupted; the running app is unchanged.
        case notCompleted(version: String)
    }
    static func run(
        store: UpdateInstallAttemptStore, running: UpdateBuild, appPath: String, now: Date,
        installerIsActive: Bool, isIntact: () async -> Bool
    ) async -> Notice? {
        guard let attempt = store.load() else {
            try? store.clear()  // Unreadable data is of no use to a later launch either.
            return nil
        }
        let assessment = attempt.assess(
            running: running, appPath: appPath, now: now, installerIsActive: installerIsActive)
        guard assessment != .undecided else { return nil }
        // Cleared first, so that no message can ever repeat.
        try? store.clear()
        switch assessment {
        case .installed, .installedWithoutApproval:
            return .updated(version: attempt.toVersion, intact: await isIntact())
        case .notCompleted: return .notCompleted(version: attempt.toVersion)
        case .obsolete, .undecided: return nil
        }
    }
    /// Detects damage after an update, including nested code. No protection against an
    /// attacker, who could change this check as well.
    static func signatureIsIntact(_ app: URL) async -> Bool {
        await Task.detached {
            var code: SecStaticCode?
            guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code
            else { return false }
            let flags = SecCSFlags(
                rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode
                    | kSecCSStrictValidate)
            return SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess
        }.value
    }
}

/// Whether the app can be replaced without administrator rights.
enum UpdateInstallLocation {
    enum Problem: Equatable {
        case readOnlyVolume, translocated, notWritable, otherOwner
        /// Sparkle's installer would run as root, too.
        case runningAsRoot
    }
    static func problem(of app: URL, users: Set<uid_t> = [getuid(), geteuid()]) -> Problem? {
        if users.contains(0) { return .runningAsRoot }
        let app = app.resolvingSymlinksInPath()
        if app.pathComponents.contains("AppTranslocation") { return .translocated }
        var volume = statfs()
        guard statfs(app.path, &volume) == 0 else { return .notWritable }
        if volume.f_flags & UInt32(MNT_RDONLY) != 0 { return .readOnlyVolume }
        guard access(app.path, W_OK) == 0,
            access(app.deletingLastPathComponent().path, W_OK) == 0
        else { return .notWritable }
        // The new app gets the owner and group of the old one. The parent, such as
        // /Applications, may belong to the system as long as it is writable.
        var info = stat()
        guard lstat(app.path, &info) == 0 else { return .notWritable }
        var groups = [gid_t](repeating: 0, count: Int(max(0, getgroups(0, nil))))
        let count = getgroups(Int32(groups.count), &groups)
        guard info.st_uid == getuid(),
            info.st_gid == getegid() || groups.prefix(Int(max(0, count))).contains(info.st_gid)
        else { return .otherOwner }
        return nil
    }
}
