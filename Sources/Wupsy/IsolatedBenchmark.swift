import Darwin
import Foundation

/// Opt-in local runs only. Never infer a run from TMPDIR or an existing library.
enum IsolatedBenchmark {
    static let flag = "--isolated-benchmark"
    static let domainKey = "WUPSY_BENCHMARK_DOMAIN"
    static let runID = UUID(uuidString: CommandLine.arguments.last ?? "").flatMap {
        CommandLine.arguments.contains(flag) ? $0.uuidString : nil
    }
    static func root(beside app: URL, id: String) -> URL {
        app.deletingLastPathComponent().appendingPathComponent("BenchmarkRuns")
            .appendingPathComponent(id)
    }

    /// `settingsDomain` is for tests only: another place for the settings of the verified domain.
    static func prepare(
        arguments: [String], app: URL, paths: ProductPaths, host: String?, domain: String,
        expected: String?, settingsDomain: String? = nil
    ) throws {
        guard arguments.count == 4, arguments[1] == "--benchmark", arguments[2] == flag,
            let id = UUID(uuidString: arguments[3])?.uuidString, id == arguments[3],
            domain == ProductIdentity.bundleIdentifier + ".benchmark." + id, expected == domain,
            host == domain + ".host"
        else { throw LibraryBackupError("Invalid run ID or preference domain.") }

        let folder = root(beside: app, id: id)
        let home = folder.appendingPathComponent("Home/Library")
        guard paths.temporaryRoot.path == folder.path,
            paths.supportRoot.path == home.appendingPathComponent("Application Support/Wupsy").path,
            paths.cacheRoot.path == home.appendingPathComponent("Caches/Wupsy").path
        else { throw LibraryBackupError("Unexpected test storage or home directory.") }
        let fd = try WSSAssetIO.directory(folder)
        defer { close(fd) }
        for directory in ["Preferences", "Application Support", "Caches"] {
            close(try WSSAssetIO.directory(home.appendingPathComponent(directory)))
        }
        try ManagedWallpaperStore.inspectTree(folder)
        let settings = folder.appendingPathComponent("initial.json")
        for file in [paths.benchmarkLibrary, paths.benchmarkPlaylists, settings] {
            var info = stat()
            guard lstat(file.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                info.st_nlink == 1
            else { throw LibraryBackupError("Missing or unsafe file: " + file.lastPathComponent) }
        }
        guard let defaults = UserDefaults(suiteName: settingsDomain ?? domain),
            defaults.persistentDomain(forName: settingsDomain ?? domain) == nil
        else { throw LibraryBackupError("Test preferences already exist.") }
        // Claim the recovery root exclusively before any runtime can use this run.
        guard mkdirat(fd, paths.benchmarkSupport.lastPathComponent, 0o700) == 0 else {
            throw LibraryBackupError("Test run already used or inaccessible.")
        }
        struct Initial: Decodable {
            let activeWallpaper: String?
            let manuallyPaused: Bool
        }
        let initial = try JSONDecoder().decode(Initial.self, from: Data(contentsOf: settings))
        let items = try JSONDecoder().decode(
            [Wallpaper].self, from: Data(contentsOf: paths.benchmarkLibrary))
        let store = ManagedWallpaperStore(storage: paths.benchmarkLibrary)
        for item in items {
            guard item.managed != nil else { throw LibraryBackupError("External test entry.") }
            let resolved = try store.resolve(item)
            guard FileManager.default.fileExists(atPath: resolved.path) else {
                throw LibraryBackupError("Missing test wallpaper.")
            }
        }
        _ = try WallpaperPlaylistStore(url: paths.benchmarkPlaylists).load()
        defaults.set(initial.activeWallpaper, forKey: "activeWallpaper")
        defaults.set(initial.manuallyPaused, forKey: "manuallyPaused")
        fputs(
            "Benchmark: \(paths.benchmarkLibrary.path) | \(paths.benchmarkPlaylists.path) | \(domain)\n",
            stderr)
    }
}
