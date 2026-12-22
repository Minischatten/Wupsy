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

enum UpdateEngineFailure: Error, Equatable {
    case notAuthentic, network, unsuitableLocation, authorizationDeclined, notWritable
    /// The installer ended unexpectedly.
    case installerLost
    case olderVersion
    case other(Int)
}

enum UpdateEngineEvent: Equatable {
    case found(UpdateBuild)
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
