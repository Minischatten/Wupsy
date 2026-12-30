import CryptoKit
import Network
import Sparkle
import XCTest

@testable import Wupsy

/// Answers every request on 127.0.0.1 with the same bytes.
private final class FeedServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "wupsy.test.feed")
    private var response = Data()
    private var count = 0
    private(set) var port: UInt16 = 0
    var requests: Int { queue.sync { count } }

    init() async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [unowned self] connection in
            connection.start(queue: queue)
            receive(connection, Data())
        }
        try await withCheckedThrowingContinuation { (ready: CheckedContinuation<Void, Error>) in
            listener.stateUpdateHandler = { [unowned listener] state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    ready.resume()
                case .failed(let error):
                    listener.stateUpdateHandler = nil
                    ready.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
        port = listener.port?.rawValue ?? 0
    }
    /// Nil closes the connection without an answer.
    func answer(_ status: Int?, _ body: Data = Data()) {
        queue.sync {
            response =
                status.map {
                    Data(
                        "HTTP/1.1 \($0) Test\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                            .utf8) + body
                } ?? Data()
        }
    }
    private func receive(_ connection: NWConnection, _ received: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) {
            [weak self] data, _, isComplete, error in
            guard let self, let data, error == nil else { return connection.cancel() }
            let request = received + data
            guard request.range(of: Data("\r\n\r\n".utf8)) != nil else {
                return isComplete ? connection.cancel() : receive(connection, request)
            }
            count += 1
            guard !response.isEmpty else { return connection.forceCancel() }
            connection.send(
                content: response, isComplete: true,
                completion: .contentProcessed { _ in connection.cancel() })
        }
    }
    func stop() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            listener.stateUpdateHandler = { if case .cancelled = $0 { done.resume() } }
            listener.cancel()
        }
    }
}

/// The real Sparkle searches on a local server. This shows which errors the embedded version
/// actually passes on, in particular the form of a refused request. The feed is signed with a
/// key that exists only during the test. Nothing is downloaded, installed or shown.
@MainActor final class SparkleFeedErrorTests: XCTestCase {
    private let key = Curve25519.Signing.PrivateKey()
    private var folder: URL!
    private var domain = ""
    private var defaults: UserDefaults!
    private var server: FeedServer!
    private var engine: SparkleUpdateEngine!
    private var updates: UpdateInstallCoordinator!
    private var window: UpdateWindow!
    private var presentation: UpdateInstallPresentation!

    override func setUp() async throws {
        _ = NSApplication.shared
        server = try await FeedServer()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(
            "WupsyFeedErrors-" + UUID().uuidString)
        domain = testDomain("test.wupsy.feederrors")
        defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        let app = folder.appendingPathComponent("Test.app")
        let contents = app.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try PropertyListSerialization.data(
            fromPropertyList: [
                "CFBundleIdentifier": domain, "CFBundleName": "Test", "CFBundleVersion": "8",
                "CFBundleShortVersionString": "0.11.0",
                "SUPublicEDKey": key.publicKey.rawRepresentation.base64EncodedString(),
                "SURequireSignedFeed": true, "SUVerifyUpdateBeforeExtraction": true,
                "SURequireFeedBundleIdentifier": true,
                "SUSignedFeedFailureExpirationInterval": 0,
                "SUEnableAutomaticChecks": false,
            ], format: .xml, options: 0
        ).write(to: contents.appendingPathComponent("Info.plist"))
        let bundle = try XCTUnwrap(Bundle(url: app))
        let installed = UpdateBuild(version: try ReleaseVersion("0.11.0"), build: 8)
        engine = SparkleUpdateEngine(
            installed: { installed }, feed: "http://127.0.0.1:\(server.port)/feed.xml",
            helperIsRunning: { false }, installers: { [] },
            makeUpdater: {
                SPUUpdater(
                    hostBundle: bundle, applicationBundle: bundle, userDriver: $0, delegate: $0)
            })
        updates = UpdateInstallCoordinator(
            engine: engine,
            environment: .init(
                installed: { installed }, appURL: app, locationProblem: { nil },
                resolveEditors: { nil }, editorsAreUnchanged: { _ in true },
                runBackup: { .cancelled }, cancelBackup: {}, dialogIsOpen: { false }),
            maintenance: MaintenanceCoordinator(),
            attempts: UpdateInstallAttemptStore(domain: folder.appendingPathComponent("a").path))
        window = UpdateWindow(
            appearance: WupsyAppearance(defaults: defaults), language: "de", onScreen: false,
            availableHeight: 900)
        presentation = UpdateInstallPresentation(
            coordinator: updates, reminder: UpdateReminder(defaults: defaults),
            environment: .init(
                installed: { "0.11.0" }, folder: "/Test", language: "de",
                canOpenWindow: { true }, revealDialog: {}, openDownloadPage: {}, quit: {},
                launchReview: { nil }),
            window: window)
    }
    override func tearDown() async throws {
        window.close()
        await server.stop()
        defaults.removePersistentDomain(forName: domain)
        try FileManager.default.removeItem(at: folder)
        presentation = nil
        updates = nil
        engine = nil
    }
    private func signed(_ text: String) -> Data {
        let content = Data(text.utf8)
        let signature = try! key.signature(for: content).base64EncodedString()
        return content
            + Data(
                "<!-- sparkle-signatures:\nedSignature: \(signature)\nlength: \(content.count)\n-->\n"
                    .utf8)
    }
    private func feed(build: Int, version: String, identifier: String? = nil) -> String {
        """
        <?xml version="1.0" encoding="utf-8"?>
        <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
        <channel><title>Test</title>
        <sparkle:bundleIdentifier>\(identifier ?? domain)</sparkle:bundleIdentifier>
        <item><title>\(version)</title><sparkle:version>\(build)</sparkle:version>
        <sparkle:shortVersionString>\(version)</sparkle:shortVersionString>
        <enclosure url="http://127.0.0.1:\(server.port)/none.dmg" length="1"
        type="application/octet-stream" sparkle:edSignature="AA=="/></item></channel></rss>
        """
    }
    private func until(
        _ what: String, line: UInt = #line, _ condition: () -> Bool
    ) async throws {
        for _ in 0..<2000 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Not reached: \(what); \(updates.state)", line: line)
        throw CancellationError()
    }
    /// A manual search up to its result, then the window is closed again.
    private func search(line: UInt = #line) async throws -> UpdateWindowContent {
        presentation.checkNow()
        try await until("result", line: line) {
            window.content?.form == .message || window.content?.form == .offer
        }
        let content = try XCTUnwrap(window.content)
        window.onAction?(content.dismiss ?? .close)
        try await until("closed", line: line) { window.panel == nil && engine.isIdle }
        return content
    }

    func testRealSparkleErrorsLeadToTheirMessages() async throws {
        typealias Text = UpdateInstallText
        let valid = signed(feed(build: 8, version: "0.11.0"))
        let cases: [(String, Int?, Data, Text)] = [
            ("404", 404, Data(), .searchMissing), ("410", 410, Data(), .searchMissing),
            ("500", 500, valid, .searchServerError), ("503", 503, Data(), .searchServerError),
            ("403", 403, Data(), .searchFailedDetail),
            ("no answer", nil, Data(), .searchFailedDetail),
            ("broken XML", 200, signed("<rss><channel>"), .searchUnreadable),
            (
                "other app", 200,
                signed(feed(build: 9, version: "0.12.0", identifier: "org.example.other")),
                .searchUnreadable
            ),
            // Without a valid signature the content is never read: the security message stays.
            ("unsigned", 200, Data("<html>404</html>".utf8), .notAuthenticDetail),
            ("changed", 200, Data("<!-- -->".utf8) + valid, .notAuthenticDetail),
        ]
        for (name, status, body, text) in cases {
            server.answer(status, body)
            let requests = server.requests
            let content = try await search()
            XCTAssertEqual(content.title, UpdateText.failed.text(language: "de"), name)
            XCTAssertEqual(content.detail, text.text(language: "de"), name)
            // No further request to find the cause. macOS itself can repeat an unanswered one.
            if status != nil { XCTAssertEqual(server.requests, requests + 1, name) }
        }
        server.answer(200, valid)
        let current = try await search()
        XCTAssertEqual(current.title, UpdateText.current.text(language: "de"))
        server.answer(200, signed(feed(build: 9, version: "0.12.0")))
        let offer = try await search()
        XCTAssertEqual(offer.form, .offer)
        XCTAssertTrue(offer.detail.contains("0.12.0"))
    }
    func testClosedPortIsAnUnreachableServer() async throws {
        await server.stop()
        let content = try await search()
        XCTAssertEqual(
            content.detail, UpdateInstallText.searchUnreachable.text(language: "de"))
        server = try await FeedServer()
    }
    func testAutomaticSearchStaysSilentAfterAnError() async throws {
        for status in [404, 503] {
            server.answer(status)
            let requests = server.requests
            presentation.offerAutomatically(try ReleaseVersion("0.12.0"))
            XCTAssertEqual(updates.state, .searching)
            try await until("idle") { updates.state == .idle && engine.isIdle }
            try await Task.sleep(for: .milliseconds(30))
            XCTAssertEqual(server.requests, requests + 1)
            XCTAssertNil(window.panel)
            XCTAssertFalse(presentation.showsOperation)
        }
    }
}
