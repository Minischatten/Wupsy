import XCTest

@testable import Wupsy

final class IsolatedBenchmarkTests: XCTestCase {
    private let files = FileManager.default
    private let id = UUID().uuidString
    private var domain: String { ProductIdentity.bundleIdentifier + ".benchmark." + id }
    private let settings = testDomain("isolated-benchmark")
    private var app: URL {
        files.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(id)
            .appendingPathComponent("Wupsy.app")
    }
    private var root: URL { IsolatedBenchmark.root(beside: app, id: id) }
    private var paths: ProductPaths {
        ProductPaths(
            applicationSupport: root.appendingPathComponent("Home/Library/Application Support"),
            caches: root.appendingPathComponent("Home/Library/Caches"), temporary: root)
    }
    private var arguments: [String] { ["Wupsy", "--benchmark", IsolatedBenchmark.flag, id] }

    override func setUpWithError() throws {
        for name in ["Preferences", "Application Support", "Caches"] {
            try files.createDirectory(
                at: root.appendingPathComponent("Home/Library/" + name),
                withIntermediateDirectories: true)
        }
        try Data("[]".utf8).write(to: paths.benchmarkLibrary)
        try WallpaperPlaylistStore(url: paths.benchmarkPlaylists).save(.init())
        try Data(#"{"manuallyPaused":true}"#.utf8).write(
            to: root.appendingPathComponent("initial.json"))
    }
    override func tearDownWithError() throws {
        UserDefaults(suiteName: settings)?.removePersistentDomain(forName: settings)
        try files.removeItem(at: app.deletingLastPathComponent())
    }
    private func prepare() throws {
        try IsolatedBenchmark.prepare(
            arguments: arguments, app: app, paths: paths, host: domain + ".host", domain: domain,
            expected: domain, settingsDomain: settings)
    }
    func testFreshDomainAndOneUseOnly() throws {
        try prepare()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: settings))
        XCTAssertTrue(defaults.bool(forKey: "manuallyPaused"))
        defaults.removePersistentDomain(forName: settings)
        XCTAssertThrowsError(try prepare())
    }
    func testWrongArgumentsPathsAndPreferencesFailBeforeClaim() throws {
        for args in [
            Array(arguments.dropLast()), ["Wupsy", IsolatedBenchmark.flag, id],
            arguments + ["--report"], Array(arguments.dropLast()) + ["../bad"],
        ] {
            XCTAssertThrowsError(
                try IsolatedBenchmark.prepare(
                    arguments: args, app: app, paths: paths, host: domain + ".host", domain: domain,
                    expected: domain, settingsDomain: settings))
        }
        XCTAssertThrowsError(
            try IsolatedBenchmark.prepare(
                arguments: arguments, app: app, paths: paths,
                host: ProductIdentity.bundleIdentifier, domain: domain, expected: domain,
                settingsDomain: settings))
        for expected in [nil, ProductIdentity.bundleIdentifier, ProductIdentity.benchmarkDomain] {
            XCTAssertThrowsError(
                try IsolatedBenchmark.prepare(
                    arguments: arguments, app: app, paths: paths, host: domain + ".host",
                    domain: domain, expected: expected, settingsDomain: settings
                ))
        }
        XCTAssertThrowsError(
            try IsolatedBenchmark.prepare(
                arguments: arguments, app: app, paths: .current, host: domain + ".host",
                domain: domain, expected: domain, settingsDomain: settings))
        let defaults = try XCTUnwrap(UserDefaults(suiteName: settings))
        defaults.set(1, forKey: "previous")
        XCTAssertThrowsError(try prepare())
        XCTAssertFalse(files.fileExists(atPath: paths.benchmarkSupport.path))
        XCTAssertNil(defaults.object(forKey: "manuallyPaused"))
    }
    func testMissingLinkedOrAliasedMetadataIsRejected() throws {
        let file = paths.benchmarkLibrary
        try files.removeItem(at: file)
        XCTAssertThrowsError(try prepare())
        try files.createSymbolicLink(at: file, withDestinationURL: paths.benchmarkPlaylists)
        XCTAssertThrowsError(try prepare())
        try files.removeItem(at: file)
        try files.linkItem(at: paths.benchmarkPlaylists, to: file)
        XCTAssertThrowsError(try prepare())
        XCTAssertFalse(files.fileExists(atPath: paths.benchmarkSupport.path))
    }
}
