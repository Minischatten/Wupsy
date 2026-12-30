import Foundation

struct UpdateBuild: Hashable, Sendable {
    let version: ReleaseVersion
    let build: UInt64
    /// Newer in version and build; anything else is never offered.
    func isNewer(than other: Self) -> Bool { version > other.version && build > other.build }
    static func installed(in bundle: Bundle = .main) throws -> Self {
        guard let text = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
            let build = UInt64(text)
        else { throw UpdateCheckFailure.invalidVersion }
        return try Self(version: .installed(in: bundle), build: build)
    }
}

/// Release notes as plain text, one version per language. The authenticated feed supplies
/// them separately; nothing is ever split out of a bilingual text.
struct UpdateReleaseNotes: Equatable, Sendable {
    static let none = Self()
    var german: String?
    var english: String?

    enum Selection: Equatable {
        case matching(String)
        /// Only the other language exists for this version.
        case otherLanguage(String)
        case missing
    }
    /// `language` is the language Wupsy itself uses, not the system language. Like all
    /// texts of Wupsy, everything but German gets English.
    func selection(language: String? = nil) -> Selection {
        let language = language ?? Localization.bundle.preferredLocalizations.first ?? "en"
        func text(_ value: String?) -> String? {
            let text = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return text.isEmpty ? nil : text
        }
        let (wanted, other) = language == "de" ? (german, english) : (english, german)
        if let wanted = text(wanted) { return .matching(wanted) }
        return text(other).map(Selection.otherLanguage) ?? .missing
    }
}

/// Why the update information could not be loaded or read. Only causes the error proves;
/// everything else stays a general failure.
enum UpdateSearchFailure: Equatable {
    /// macOS itself reports that there is no internet connection.
    case offline
    case serverUnreachable, timedOut
    /// The server answers, but has no update information (HTTP 404 or 410).
    case missing
    /// HTTP 5xx.
    case serverError
    /// Loaded, but not usable as update information.
    case unreadable
}

enum UpdateEngineFailure: Error, Equatable {
    /// Only while searching, never for the download or the installation.
    case search(UpdateSearchFailure)
    case notAuthentic, network, unsuitableLocation, authorizationDeclined, notWritable
    /// The installer ended unexpectedly.
    case installerLost
    case olderVersion
    /// Not provably the installer of this update with the rights of the user.
    case installerRights
    case other(Int)
}

enum UpdateEngineEvent: Equatable {
    case found(UpdateBuild, UpdateReleaseNotes = .none)
    case upToDate
    case progress(Double)
    /// The archive is being verified and unpacked; this step cannot be cancelled.
    case preparing
    /// From now on any end of the process installs the update, even without approval.
    case ready
    case failed(UpdateEngineFailure)
}

/// Searches, loads and installs one update at a time. Requests return at once; every
/// event carries the operation it belongs to. Repeated withdrawal requests are harmless.
@MainActor protocol UpdateEngine: AnyObject {
    var onEvent: ((_ operation: UUID, UpdateEngineEvent) -> Void)? { get set }
    /// True only when no session, no unfinished withdrawal and no helper process of
    /// this app is left. A later quit then installs nothing.
    var isIdle: Bool { get }
    var installerIsActive: Bool { get }
    /// Whether the only running installer belongs to this update and has exactly the rights
    /// of the user. False in every unclear case. Read anew each time.
    var installerHasOwnRights: Bool { get }
    func search(_ operation: UUID)
    func download()
    /// Final approval. The installer then asks the app to quit and reopens it.
    func approve()
    func cancelSearch()
    /// Must not mark the version as skipped.
    func dismissOffer()
    func cancelDownload()
    func withdrawPrepared()
    /// After approval, when the app refused to quit.
    func withdrawApproved()
}
