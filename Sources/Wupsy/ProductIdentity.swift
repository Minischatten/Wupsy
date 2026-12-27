import Foundation

/// The regular app and the optional development build with its own data. Same program code;
/// only the bundle identifier decides. Rules: CONTRIBUTING.md, "Personal checks, identifiers
/// and test data".
enum ProductVariant: CaseIterable {
    case regular, development

    /// Nil for every other identifier.
    init?(bundleIdentifier: String?) {
        guard let match = Self.allCases.first(where: { $0.bundleIdentifier == bundleIdentifier })
        else { return nil }
        self = match
    }
    /// Tests, benchmarks and previews have identifiers of their own and count as regular here.
    /// A normal start refuses them, see `WupsyLaunchContext`.
    static let running = Self(bundleIdentifier: Bundle.main.bundleIdentifier) ?? .regular

    var bundleIdentifier: String {
        switch self {
        case .regular: return "com.wirdschonsoftware.wupsy"
        case .development: return "com.wirdschonsoftware.wupsydev"
        }
    }
    var name: String { self == .regular ? "Wupsy" : "Wupsy Dev" }
    /// Below Application Support and Caches.
    var folderName: String { self == .regular ? "Wupsy" : "WupsyDev" }
    /// A development build never starts at login and never searches for or installs updates.
    var allowsLoginItemAndUpdates: Bool { self == .regular }
}

// Product boundaries only; never probes another application's namespace.
// Inject base directories in tests. Constructing this value performs no I/O.
enum ProductIdentity {
    static let name = ProductVariant.running.name
    static let bundleIdentifier = ProductVariant.running.bundleIdentifier
    static let benchmarkDomain =
        bundleIdentifier + ".benchmark" + (IsolatedBenchmark.runID.map { "." + $0 } ?? "")
    static let backupFormat = "wupsy-library-backup"
    static let backupTemporaryTemplate = "Wupsy-backup-XXXXXX"
    static let backupPartialPrefix = ".Wupsy-backup-"
    static let draftPrefix = ".wupsy-draft-"
    static let editorTemporaryTemplate = "wupsy-editor-XXXXXX"
}

struct ProductPaths: Sendable {
    let supportRoot: URL
    let cacheRoot: URL
    let temporaryRoot: URL

    init(
        applicationSupport: URL, caches: URL, temporary: URL, variant: ProductVariant = .regular
    ) {
        supportRoot = applicationSupport.appendingPathComponent(variant.folderName)
        cacheRoot = caches.appendingPathComponent(variant.folderName)
        temporaryRoot =
            variant == .regular ? temporary : temporary.appendingPathComponent(variant.folderName)
    }
    /// The regular app uses the temporary folder of the user, which always exists. The folder of
    /// a development build is created when needed; a failure shows up at the first use.
    func existingTemporaryRoot(variant: ProductVariant = .running) -> URL {
        if variant == .development { _ = mkdir(temporaryRoot.path, 0o700) }
        return temporaryRoot
    }
    /// Set by the tests before anything is staged, so that they never use the folder of the user.
    nonisolated(unsafe) static var testTemporaryRoot: (() -> URL)?
    static var current: Self {
        let files = FileManager.default
        return Self(
            applicationSupport: files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[
                0],
            caches: files.urls(for: .cachesDirectory, in: .userDomainMask)[0],
            temporary: IsolatedBenchmark.runID.map {
                IsolatedBenchmark.root(beside: Bundle.main.bundleURL, id: $0)
            } ?? testTemporaryRoot?() ?? files.temporaryDirectory.resolvingSymlinksInPath(),
            variant: .running)
    }
    var library: URL { supportRoot.appendingPathComponent("library.json") }
    var playlists: URL { supportRoot.appendingPathComponent("playlists.json") }
    var videoCache: URL { cacheRoot.appendingPathComponent("Video-v2") }
    var webThumbnails: URL { cacheRoot.appendingPathComponent("WebPreviews") }
    var benchmarkSupport: URL { temporaryRoot.appendingPathComponent("Wupsy-benchmark-support") }
    var benchmarkLibrary: URL {
        temporaryRoot.appendingPathComponent("Wupsy-benchmark-no-library.json")
    }
    var benchmarkPlaylists: URL {
        temporaryRoot.appendingPathComponent("Wupsy-benchmark-playlists.json")
    }
}
