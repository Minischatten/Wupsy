import AppKit
import Darwin
import ImageIO
import SwiftUI
import WebKit
import XCTest

@testable import Wupsy

/// Static Library pictures of web wallpapers. Pictures are taken by the built
/// Wupsy executable in its capture mode, as in the app. All pages are synthetic and
/// local; the only network peer is a loopback listener of the test itself. Only
/// processes started by these tests are ever ended.
@MainActor final class WebThumbnailTests: XCTestCase {
    private var root: URL!
    private var cache: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("WupsyWebThumbnailTests-" + UUID().uuidString)
        cache = root.appendingPathComponent("Cache")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        PresentationWindows.processEvents()
        XCTAssertTrue(
            FileManager.default.isExecutableFile(atPath: executable.path), executable.path)
    }
    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult private func write(_ path: String, _ data: Data) throws -> URL {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        return url
    }

    private func page(_ name: String, _ html: String) throws -> Wallpaper {
        let url = try write("Pages/\(name)/index.html", Data(html.utf8))
        return Wallpaper(
            title: name, path: url.path, root: url.deletingLastPathComponent().path, kind: .web)
    }

    private func solid(_ name: String, color: String = "#00c000") throws -> Wallpaper {
        try page(name, "<body style='margin:0;background:\(color)'></body>")
    }

    private func png(_ color: CGColor) throws -> Data {
        let context = try XCTUnwrap(
            CGContext(
                data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(color)
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let data = NSMutableData()
        let target = try XCTUnwrap(
            CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(target, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(target))
        return data as Data
    }

    private var executable: URL {
        Bundle(for: WebThumbnailTests.self).bundleURL.deletingLastPathComponent()
            .appendingPathComponent("Wupsy")
    }
    private var rules: URL { cache.appendingPathComponent("Rules") }

    private func process(
        _ settings: WebSnapshotSettings = WebSnapshotSettings(),
        started: @escaping @Sendable (pid_t) -> Void = { _ in }
    ) -> WebSnapshotProcess {
        WebSnapshotProcess(executable: executable, settings: settings, started: started)
    }

    private func capture(
        _ item: Wallpaper, settings: WebSnapshotSettings = WebSnapshotSettings()
    ) async -> WebSnapshotResult {
        await process(settings).capture(
            entry: item.url, root: URL(fileURLWithPath: item.root, isDirectory: true),
            rules: rules)
    }

    /// RGB of one point of a stored picture, in picture coordinates from the top left.
    private func pixel(_ data: Data, _ x: Int, _ y: Int) throws -> [Int] {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 1280)
        XCTAssertEqual(image.height, 720)
        let color = try XCTUnwrap(NSBitmapImageRep(cgImage: image).colorAt(x: x, y: y))
        return [color.redComponent, color.greenComponent, color.blueComponent]
            .map { Int(($0 * 255).rounded()) }
    }

    /// Wide gamut displays and JPEG move values slightly; the channels stay clear.
    private func assertColor(
        _ data: Data, _ x: Int, _ y: Int, _ high: [Bool], file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let value = try pixel(data, x, y)
        for channel in 0..<3 {
            if high[channel] {
                XCTAssertGreaterThan(value[channel], 170, "\(value)", file: file, line: line)
            } else {
                XCTAssertLessThan(value[channel], 90, "\(value)", file: file, line: line)
            }
        }
    }

    private func picture(
        _ result: WebSnapshotResult, file: StaticString = #filePath, line: UInt = #line
    ) throws -> Data {
        guard case .picture(let data) = result else {
            XCTFail("no picture: \(result)", file: file, line: line)
            throw CancellationError()
        }
        return data
    }

    private static let green = [false, true, false]

    // MARK: Capture

    func testStaticPage() async throws {
        let data = try picture(await capture(solid("static")))
        try assertColor(data, 640, 360, Self.green)
        XCTAssertLessThan(data.count, 200_000)
    }

    /// Red without animation frames, blue from the first one, green only from the
    /// eleventh. Each frame does almost no drawing work, so the test depends on the
    /// frames running and not on how fast a slow graphics system fills a large
    /// canvas (CI runner, R6m).
    func testAnimationFramesRun() async throws {
        let item = try page(
            "animated",
            """
            <body style='margin:0;background:#c00000'>
            <script>let n=0;function f(){n++;if(n==1||n==11)
            document.body.style.background=n>10?'#00c000':'#0000c0';requestAnimationFrame(f)}
            requestAnimationFrame(f)</script>
            """)
        try assertColor(try picture(await capture(item)), 640, 360, Self.green)
    }

    func testProjectWithLocalResources() async throws {
        let item = try page(
            "project",
            """
            <link rel=stylesheet href='css/style.css'><body><img src='assets/blue.png'>
            <script src='js/draw.js'></script></body>
            """)
        _ = try write(
            "Pages/project/css/style.css",
            Data(
                "body{margin:0;background:#c00000}img{position:fixed;left:0;top:0;width:960px;height:1080px}"
                    .utf8))
        _ = try write(
            "Pages/project/assets/blue.png", try png(CGColor(red: 0, green: 0, blue: 1, alpha: 1)))
        _ = try write(
            "Pages/project/js/draw.js",
            Data(
                "const d=document.createElement('div');d.style.cssText='position:fixed;right:0;top:0;width:480px;height:1080px;background:#00c000';document.body.append(d)"
                    .utf8))
        let data = try picture(await capture(item))
        try assertColor(data, 100, 360, [false, false, true])
        try assertColor(data, 800, 360, [true, false, false])
        try assertColor(data, 1200, 360, Self.green)
    }

    func testTransparentContentAppearsOnWhite() async throws {
        let item = try page(
            "transparent",
            "<body style='margin:0;background:transparent'><div style='width:960px;height:1080px;background:#00c000'></div></body>"
        )
        let data = try picture(await capture(item))
        try assertColor(data, 200, 360, Self.green)
        try assertColor(data, 1000, 360, [true, true, true])
    }

    func testDelayedContent() async throws {
        let item = try page(
            "delayed",
            "<body style='margin:0;background:#c00000'><script>setTimeout(()=>document.body.style.background='#00c000',900)</script></body>"
        )
        try assertColor(try picture(await capture(item)), 640, 360, Self.green)
    }

    func testContentArrivingAfterABlankFirstPictureIsTaken() async throws {
        let item = try page(
            "late",
            "<body style='margin:0'><script>setTimeout(()=>document.body.style.background='#00c000',2300)</script></body>"
        )
        try assertColor(try picture(await capture(item)), 640, 360, Self.green)
    }

    func testEmptyAndMissingPagesGiveNoPicture() async throws {
        let empty = await capture(try page("empty", "<html></html>"))
        guard case .blank = empty else { return XCTFail("\(empty)") }
        var missing = try solid("missing")
        try FileManager.default.removeItem(at: missing.url)
        missing.title = "gone"
        let result = await capture(missing)
        guard case .failed = result else { return XCTFail("\(result)") }
    }

    // MARK: Processes

    private struct WebKitProcess {
        let pid: pid_t
        let name: String
    }

    private nonisolated static func output(_ tool: String, _ arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    /// The WebKit processes launchd runs for exactly this owner, from the owner's
    /// own launchd domain. Those of other applications never appear there.
    private nonisolated static func webKitProcesses(of owner: pid_t) -> [WebKitProcess] {
        output("/bin/launchctl", ["print", "pid/\(owner)"]).split(separator: "\n").compactMap {
            let fields = $0.split(whereSeparator: \.isWhitespace)
            guard fields.count == 3, fields[2].hasPrefix("com.apple.WebKit."),
                let pid = pid_t(fields[0]), pid > 0
            else { return nil }
            return WebKitProcess(pid: pid, name: String(fields[2]))
        }
    }

    private nonisolated static func processorLoad(_ pid: pid_t) -> Double {
        let value = output("/bin/ps", ["-o", "%cpu=", "-p", "\(pid)"])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Double(value.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    private nonisolated static func exists(_ pid: pid_t) -> Bool {
        kill(pid, 0) == 0 || errno != ESRCH
    }

    private struct NoBusyProcess: Error {}

    /// Waits until a web content process of this owner burns processor time, that
    /// of a looping page, and returns all WebKit processes of the owner with it first.
    private func busyProcesses(
        of owner: @autoclosure () -> pid_t?, seconds: Double = 8
    ) async throws -> [pid_t] {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < deadline {
            if let owner = owner() {
                let all = Self.webKitProcesses(of: owner)
                if let busy = all.first(where: {
                    $0.name.contains("WebContent") && Self.processorLoad($0.pid) > 40
                }) {
                    return [busy.pid] + all.map(\.pid).filter { $0 != busy.pid }
                }
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw NoBusyProcess()
    }

    private func assertGone(
        _ pids: [pid_t], seconds: Double = 4, file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while pids.contains(where: Self.exists), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(pids.filter(Self.exists), [], file: file, line: line)
    }

    private final class Started: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [pid_t] = []
        var pids: [pid_t] { lock.withLock { values } }
        func add(_ pid: pid_t) { lock.withLock { values.append(pid) } }
    }

    private static let endless = "const loop=()=>{for(;;){}};"

    /// Script that runs `body` right after the current event, without waiting for a
    /// frame: a late frame would let the picture be taken before `body` runs.
    private static func afterThisEvent(_ body: String) -> String {
        "setTimeout(()=>{\(body)},0)"
    }

    private func loopingPages() throws -> [(String, Wallpaper)] {
        let background = "<body style='background:#00c000'>"
        let inFrame = try page("frame-file", background + "<iframe src='inner.html'></iframe>")
        _ = try write("Pages/frame-file/inner.html", Data("<script>for(;;){}</script>".utf8))
        return [
            ("while loading", try page("loop-load", background + "<script>for(;;){}</script>")),
            (
                // Starts right after the load event, so the page is loaded before it
                // blocks; no frame or fixed delay that a slow page could outlast.
                "during the picture",
                try page(
                    "loop-late",
                    background + "<script>onload=()=>\(Self.afterThisEvent("for(;;){}"))</script>")
            ),
            (
                "inline frame",
                try page(
                    "frame-inline", background + "<iframe srcdoc='<script>for(;;){}</script>'>")
            ),
            ("frame file", inFrame),
        ]
    }

    /// Limits for pages that never answer. The capture moves on at the load event;
    /// the load limit only bounds pages whose load never ends. It is long enough for
    /// the slow first page start of a new process on the CI runner (up to about 3 s,
    /// R6m), so that the picture follows the load, and short enough that the picture
    /// is still requested before the capture process ends itself 1 s before the
    /// overall limit (3.5 s + 0.3 s < 4 s).
    private func shortLimits() -> WebSnapshotSettings {
        var settings = WebSnapshotSettings()
        settings.loadTimeout = .milliseconds(3500)
        settings.settle = .milliseconds(300)
        settings.timeout = .seconds(5)
        return settings
    }

    func testEndlessScriptsEndWithTheirProcesses() async throws {
        for (label, item) in try loopingPages() {
            let started = Started()
            let capturing = process(shortLimits()) { started.add($0) }
            let begin = ContinuousClock.now
            let task = Task {
                await capturing.capture(
                    entry: item.url, root: URL(fileURLWithPath: item.root, isDirectory: true),
                    rules: rules)
            }
            // The process checks below also run after an unexpected result.
            let web: [pid_t]
            do {
                web = try await busyProcesses(of: started.pids.first)
            } catch {
                XCTFail("\(label): no looping web content process")
                web = started.pids.first.map { Self.webKitProcesses(of: $0).map(\.pid) } ?? []
            }
            let result = await task.value
            if case .timedOut = result {
            } else {
                XCTFail("\(label): \(result)")
            }
            XCTAssertLessThan(ContinuousClock.now - begin, .seconds(6.5), label)
            XCTAssertEqual(started.pids.count, 1)
            // The call returns only after the own process was reaped.
            XCTAssertFalse(started.pids.contains(where: Self.exists), label)
            try await assertGone(web)
            print(
                "WEB-THUMBNAIL-LOOP \(label): helper \(started.pids) busy \(web.first.map(String.init) ?? "none"), all \(web) gone"
            )
        }
        // The next capture is not held up by an abandoned page.
        try assertColor(try picture(await capture(solid("after"))), 640, 360, Self.green)
    }

    func testCancellingEndsTheProcesses() async throws {
        let item = try loopingPages()[1].1
        let started = Started()
        let capturing = process { started.add($0) }
        let task = Task {
            await capturing.capture(
                entry: item.url, root: URL(fileURLWithPath: item.root, isDirectory: true),
                rules: rules)
        }
        let web = try await busyProcesses(of: started.pids.first)
        let begin = ContinuousClock.now
        task.cancel()
        let result = await task.value
        guard case .cancelled = result else { return XCTFail("\(result)") }
        XCTAssertLessThan(ContinuousClock.now - begin, .seconds(1))
        XCTAssertFalse(started.pids.contains(where: Self.exists))
        try await assertGone(web)
    }

    func testRemovalAndShutdownEndARealCapture() async throws {
        let started = Started()
        let capturing = process { started.add($0) }
        let rules = rules
        let store = WebThumbnailStore(directory: cache, maintenance: MaintenanceCoordinator()) {
            await capturing.capture(entry: $0, root: $1, rules: rules)
        }
        for (index, shutdown) in [false, true].enumerated() {
            let item = try loopingPages()[index].1
            let task = Task { await store.thumbnail(for: item) }
            let web = try await busyProcesses(of: started.pids.dropFirst(index).first)
            if shutdown { await store.shutdownAndDrain() } else { store.discard(item.id) }
            let url = await task.value
            XCTAssertNil(url)
            await store.waitUntilIdle()
            XCTAssertFalse(started.pids.contains(where: Self.exists))
            try await assertGone(web)
        }
        XCTAssertEqual(cachedFiles(), [])
    }

    func testACrashedCaptureProcessFailsAndLeavesNothing() async throws {
        let item = try loopingPages()[1].1
        let started = Started()
        let capturing = process { started.add($0) }
        let task = Task {
            await capturing.capture(
                entry: item.url, root: URL(fileURLWithPath: item.root, isDirectory: true),
                rules: rules)
        }
        let web = try await busyProcesses(of: started.pids.first)
        let helper = try XCTUnwrap(started.pids.first)
        XCTAssertEqual(kill(helper, SIGKILL), 0)
        let result = await task.value
        guard case .failed = result else { return XCTFail("\(result)") }
        try await assertGone([helper] + web)
    }

    /// A shell stands in for Wupsy as the parent of a capture process, so that
    /// ending the main process can be tried without touching any Wupsy instance.
    private func standInParent(
        _ item: Wallpaper, limit: Int
    ) throws -> (parent: Process, input: Pipe, helper: pid_t) {
        let parent = Process()
        parent.executableURL = URL(fileURLWithPath: "/bin/sh")
        parent.arguments = [
            "-c",
            "\"$1\" \(WebSnapshotProcess.argument) $$ \(UUID().uuidString) \"$2\" \"$3\" \"$4\" \(limit) 1000 300 >/dev/null 2>&1 & echo $!; read line",
            "sh", executable.path, item.path, item.root, rules.path,
        ]
        let input = Pipe()
        let output = Pipe()
        parent.standardInput = input
        parent.standardOutput = output
        try parent.run()
        let line = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
        let helper = try XCTUnwrap(pid_t(line.trimmingCharacters(in: .whitespacesAndNewlines)))
        return (parent, input, helper)
    }

    func testCaptureProcessDoesNotOutliveItsParent() async throws {
        for crash in [true, false] {
            let item = try loopingPages()[crash ? 0 : 1].1
            let (parent, input, helper) = try standInParent(item, limit: 60_000)
            defer { if parent.isRunning { parent.terminate() } }
            let web = try await busyProcesses(of: helper)
            XCTAssertTrue(Self.exists(helper))
            let begin = ContinuousClock.now
            if crash {
                XCTAssertEqual(kill(parent.processIdentifier, SIGKILL), 0)
            } else {
                try input.fileHandleForWriting.close()
            }
            parent.waitUntilExit()
            try await assertGone([helper] + web)
            print(
                "WEB-THUMBNAIL-PARENT \(crash ? "killed" : "quit"): gone after \(ContinuousClock.now - begin)"
            )
        }
    }

    func testCaptureProcessEndsByItsOwnLimit() async throws {
        let item = try loopingPages()[0].1
        // This parent never ends or signals the capture process.
        let (parent, input, helper) = try standInParent(item, limit: 4000)
        defer {
            try? input.fileHandleForWriting.close()
            parent.waitUntilExit()
        }
        let web = try await busyProcesses(of: helper)
        try await assertGone([helper] + web, seconds: 6)
        XCTAssertTrue(parent.isRunning)
    }

    private func script(_ body: String) throws -> URL {
        let url = try write("Scripts/\(UUID().uuidString)", Data("#!/bin/sh\n\(body)\n".utf8))
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }

    func testBrokenLateAndStubbornProcessesGiveNoPicture() async throws {
        var settings = WebSnapshotSettings()
        settings.timeout = .seconds(1)
        let item = try solid("script")
        let cases: [(String, String)] = [
            ("garbage", "printf garbage"),
            ("failure status", "printf 'WUPSYSHOT1 %s blank 0\\n' \"$3\"; exit 3"),
            ("cut off", "printf 'WUPSYSHOT1 %s picture 500\\nabc' \"$3\""),
            ("late", "sleep 3; printf 'WUPSYSHOT1 %s blank 0\\n' \"$3\""),
            ("ignores termination", "trap '' TERM; printf partial; exec sleep 30"),
        ]
        for (label, body) in cases {
            let started = Started()
            let broken = WebSnapshotProcess(executable: try script(body), settings: settings) {
                started.add($0)
            }
            let begin = ContinuousClock.now
            let result = await broken.capture(
                entry: item.url, root: URL(fileURLWithPath: item.root), rules: rules)
            switch (label, result) {
            case ("late", .timedOut), ("ignores termination", .timedOut): break
            case ("garbage", .failed), ("failure status", .failed), ("cut off", .failed): break
            default: XCTFail("\(label): \(result)")
            }
            XCTAssertLessThan(ContinuousClock.now - begin, .seconds(2.5), label)
            XCTAssertFalse(started.pids.contains(where: Self.exists), label)
        }
        let missing = WebSnapshotProcess(executable: root.appendingPathComponent("absent"))
        let result = await missing.capture(entry: item.url, root: root, rules: rules)
        guard case .failed = result else { return XCTFail("\(result)") }
    }

    func testOnlyCompleteResultsOfTheOwnJobAreAccepted() async throws {
        let data = try picture(await capture(solid("wire")))
        let job = UUID().uuidString
        let message = WebSnapshotWire.encode(.picture(data), job: job)
        func decode(_ message: Data, _ expected: String? = nil, width: Int = 1280)
            -> WebSnapshotResult
        {
            WebSnapshotWire.decode(message, job: expected ?? job, width: width, height: 720)
        }
        XCTAssertEqual(try picture(decode(message)), data)
        let broken: [WebSnapshotResult] = [
            decode(message.dropLast()), decode(message + Data([0])),
            decode(message, UUID().uuidString), decode(message, width: 640), decode(Data()),
            decode(WebSnapshotWire.encode(.picture(Data([0xFF, 0xD8, 0xFF, 0xD9])), job: job)),
            decode(WebSnapshotWire.encode(.picture(data.prefix(data.count / 2)), job: job)),
            decode(Data("WUPSYSHOT1 \(job) picture -1\n".utf8)),
        ]
        for result in broken {
            guard case .failed = result else { return XCTFail("\(result)") }
        }
        guard case .timedOut = decode(WebSnapshotWire.encode(.timedOut, job: job)),
            case .blank = decode(WebSnapshotWire.encode(.blank, job: job))
        else { return XCTFail("status results") }
    }

    /// Even without ending a process, a capture whose picture never comes releases
    /// its view. The page here stops looping by itself.
    func testSessionReleasesItsViewWhileThePictureIsStillOutstanding() async throws {
        let item = try page(
            "finite",
            "<body style='background:#00c000'><script>onload=()=>\(Self.afterThisEvent("const end=Date.now()+8000;while(Date.now()<end){}"))</script></body>"
        )
        let settings = shortLimits()
        weak var view: NSView?
        // The page blocks only after its load ended: then the picture is outstanding
        // on a loaded page, not on one that is still loading.
        var loadEnded = false
        let observer = Task {
            while !Task.isCancelled {
                PresentationWindows.processEvents()
                autoreleasepool {
                    if let found = NSApp.windows.compactMap({ $0.contentView as? WKWebView }).first
                    {
                        view = found
                        if !found.isLoading { loadEnded = true }
                    }
                }
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
        defer { observer.cancel() }
        var seen = false
        let task = Task {
            await WebSnapshotSession(settings: settings).capture(
                entry: item.url, root: URL(fileURLWithPath: item.root), rules: rules)
        }
        try await wait("view") {
            if view != nil { seen = true }
            return seen
        }
        let result = await task.value
        if case .timedOut = result {
        } else {
            XCTFail("\(result)")
        }
        XCTAssertTrue(loadEnded, "the page was still loading")
        try await wait("release", seconds: 3) { view == nil }
    }

    func testCaptureHasNoNetworkAccess() async throws {
        let listener = try LoopbackListener()
        defer { listener.close() }
        let base = "127.0.0.1:\(listener.port)"
        let item = try page(
            "network",
            """
            <head><link rel=preconnect href='http://\(base)'><link rel=stylesheet href='HTTP://\(base)/a.css'></head>
            <body style='margin:0;background:#00c000'><img src='http://\(base)/i.png'>
            <iframe src='http://\(base)/f.html' style='display:none'></iframe>
            <script src='http://\(base)/s.js'></script><script>
            fetch('http://\(base)/fetch').catch(()=>{});new WebSocket('ws://\(base)/ws');
            navigator.sendBeacon('http://\(base)/beacon','x');
            new Worker(URL.createObjectURL(new Blob(["fetch('http://\(base)/worker').catch(()=>{})"])));
            if (window.RTCPeerConnection) document.body.style.background='#c00000';
            setTimeout(()=>location.href='http://\(base)/navigate',300)</script></body>
            """)
        try assertColor(try picture(await capture(item)), 640, 360, Self.green)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(listener.connections(), 0)
    }

    func testConsecutiveCapturesLeaveNoProcesses() async throws {
        let started = Started()
        var seen: Set<pid_t> = []
        for index in 0..<8 {
            let item = try solid("repeat\(index)")
            let capturing = process { started.add($0) }
            let task = Task {
                await capturing.capture(
                    entry: item.url, root: URL(fileURLWithPath: item.root, isDirectory: true),
                    rules: rules)
            }
            try await wait("web processes") {
                guard let helper = started.pids.dropFirst(index).first else { return false }
                let web = Self.webKitProcesses(of: helper)
                guard web.contains(where: { $0.name.contains("WebContent") }) else { return false }
                seen.formUnion(web.map(\.pid))
                return true
            }
            _ = try picture(await task.value)
            XCTAssertFalse(started.pids.contains(where: Self.exists))
        }
        XCTAssertEqual(started.pids.count, 8)
        try await assertGone(Array(seen), seconds: 8)
        print(
            "WEB-THUMBNAIL-RESOURCES helpers \(started.pids.count) web processes \(seen.count) all gone"
        )
    }

    // MARK: Store

    @MainActor private final class Captures {
        var entries: [URL] = []
        var running = 0
        var maximum = 0
        var cancelled = 0
        var gate = false
        var result: WebSnapshotResult = .picture(Data([0xFF, 0xD8, 1, 0xFF, 0xD9]))
    }

    private func store(
        _ captures: Captures, maintenance: MaintenanceCoordinator? = nil, files: Int = 200,
        bytes: Int = 1 << 20
    ) -> WebThumbnailStore {
        WebThumbnailStore(
            directory: cache, maintenance: maintenance ?? MaintenanceCoordinator(),
            fileLimit: files, byteLimit: bytes
        ) { entry, _ in
            captures.entries.append(entry)
            captures.running += 1
            captures.maximum = max(captures.maximum, captures.running)
            defer { captures.running -= 1 }
            while captures.gate {
                if (try? await Task.sleep(for: .milliseconds(5))) == nil {
                    captures.cancelled += 1
                    return .cancelled
                }
            }
            await Task.yield()
            return captures.result
        }
    }

    private func cachedFiles() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: cache.path)) ?? [])
            .filter { $0 != "Rules" }.sorted()
    }

    private func wait(
        _ what: String, seconds: Double = 5, file: StaticString = #filePath, line: UInt = #line,
        until done: () -> Bool
    ) async throws {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while !done(), ContinuousClock.now < deadline {
            PresentationWindows.processEvents()
            try await Task.sleep(for: .milliseconds(10))
        }
        _ = try XCTUnwrap(done() ? true : nil, what, file: file, line: line)
    }

    func testPictureIsStoredReusedAfterRestartAndRemadeAfterReplacement() async throws {
        let captures = Captures()
        let item = try solid("reuse")
        let first = await store(captures).thumbnail(for: item)
        let url = try XCTUnwrap(first)
        let restarted = store(captures)
        let second = await restarted.thumbnail(for: item)
        XCTAssertEqual(second, url)
        XCTAssertEqual(captures.entries.count, 1)

        try Data("<body style='background:red'>changed</body>".utf8).write(to: item.url)
        let third = await restarted.thumbnail(for: item)
        XCTAssertNotEqual(third, url)
        XCTAssertEqual(captures.entries.count, 2)
        XCTAssertEqual(cachedFiles(), [try XCTUnwrap(third).lastPathComponent])
    }

    func testDamagedFileIsReplaced() async throws {
        let captures = Captures()
        let store = store(captures)
        let item = try solid("damaged")
        let made = await store.thumbnail(for: item)
        let url = try XCTUnwrap(made)
        try Data("broken".utf8).write(to: url)
        let again = await store.thumbnail(for: item)
        XCTAssertEqual(again, url)
        XCTAssertEqual(captures.entries.count, 2)
        // A file that stays undecodable is not remade without end.
        store.reject(url)
        _ = await store.thumbnail(for: item)
        store.reject(url)
        let final = await store.thumbnail(for: item)
        XCTAssertNil(final)
        XCTAssertEqual(captures.entries.count, 3)
    }

    func testFailuresAreNotRetriedAndTimeoutsStayRemembered() async throws {
        let captures = Captures()
        captures.result = .failed
        let first = store(captures)
        let failing = try solid("failing")
        for _ in 0..<3 {
            let url = await first.thumbnail(for: failing)
            XCTAssertNil(url)
        }
        XCTAssertEqual(captures.entries.count, 1)
        captures.result = .timedOut
        let hanging = try solid("hanging")
        _ = await first.thumbnail(for: hanging)
        let restarted = store(captures)
        _ = await restarted.thumbnail(for: hanging)
        restarted.prepare(hanging)
        await restarted.waitUntilIdle()
        XCTAssertEqual(captures.entries.count, 2)
        XCTAssertEqual(cachedFiles().count, 1)
        restarted.discard(hanging.id)
        XCTAssertEqual(cachedFiles(), [])
    }

    func testOnlyOneCaptureRunsAndAbandonedRequestsLeaveTheQueue() async throws {
        let captures = Captures()
        captures.gate = true
        let store = store(captures)
        let items = try (0..<6).map { try solid("queue\($0)") }
        let tasks = items.map { item in Task { await store.thumbnail(for: item) } }
        // Two views of one wallpaper share its capture.
        let twin = Task { await store.thumbnail(for: items[0]) }
        try await wait("queued") { store.pendingCount == 6 && captures.running == 1 }
        for task in tasks.dropFirst(2) { task.cancel() }
        try await wait("abandoned") { store.pendingCount == 2 }
        // Leaving views do not restart the running capture.
        tasks[0].cancel()
        captures.gate = false
        let shared = await twin.value
        XCTAssertNotNil(shared)
        let next = await tasks[1].value
        XCTAssertNotNil(next)
        await store.waitUntilIdle()
        XCTAssertEqual(captures.entries, [items[0].url, items[1].url])
        XCTAssertEqual(captures.maximum, 1)
    }

    func testRemovalDuringTheCaptureLeavesNothing() async throws {
        let captures = Captures()
        captures.gate = true
        let store = store(captures)
        let item = try solid("removed")
        let task = Task { await store.thumbnail(for: item) }
        try await wait("running") { captures.running == 1 }
        store.discard(item.id)
        let url = await task.value
        XCTAssertNil(url)
        await store.waitUntilIdle()
        XCTAssertEqual(captures.cancelled, 1)
        XCTAssertEqual(cachedFiles(), [])
        captures.gate = false
        let late = await store.thumbnail(for: item)
        XCTAssertNil(late)
    }

    func testResultForAChangedProjectIsDropped() async throws {
        let captures = Captures()
        captures.gate = true
        let store = store(captures)
        let item = try solid("changing")
        let task = Task { await store.thumbnail(for: item) }
        try await wait("running") { captures.running == 1 }
        try Data("<body>another page</body>".utf8).write(to: item.url)
        captures.gate = false
        let url = await task.value
        XCTAssertNil(url)
        XCTAssertEqual(cachedFiles(), [])
    }

    func testClosedWindowCancelsAndLoadsNothingUntilReopened() async throws {
        let captures = Captures()
        captures.gate = true
        let maintenance = MaintenanceCoordinator()
        let store = store(captures, maintenance: maintenance)
        let first = try solid("closing")
        let second = try solid("waiting")
        let tasks = [first, second].map { item in Task { await store.thumbnail(for: item) } }
        try await wait("running") { captures.running == 1 && store.pendingCount == 2 }
        var resumed = 0
        let observer = NotificationCenter.default.addObserver(
            forName: .webThumbnailsResumed, object: store, queue: nil
        ) { _ in MainActor.assumeIsolated { resumed += 1 } }
        defer { NotificationCenter.default.removeObserver(observer) }
        store.setSuspended(true)
        for task in tasks {
            let url = await task.value
            XCTAssertNil(url)
        }
        await store.waitUntilIdle()
        store.prepare(second)
        let closed = await store.thumbnail(for: second)
        XCTAssertNil(closed)
        XCTAssertEqual(captures.entries.count, 1)
        XCTAssertEqual(maintenance.activeOperationCount, 0)
        XCTAssertEqual(cachedFiles(), [])

        captures.gate = false
        store.setSuspended(false)
        XCTAssertEqual(resumed, 1)
        // An abandoned capture is not a failed one.
        let reopened = await store.thumbnail(for: first)
        XCTAssertNotNil(reopened)
        // Reopening before the abandoned capture has ended asks for it again.
        captures.gate = true
        let third = try solid("quick")
        let before = Task { await store.thumbnail(for: third) }
        try await wait("running again") { captures.running == 1 }
        store.setSuspended(true)
        store.setSuspended(false)
        let after = Task { await store.thumbnail(for: third) }
        try await wait("queued anew") { store.pendingCount == 1 }
        captures.gate = false
        let abandoned = await before.value
        XCTAssertNil(abandoned)
        let renewed = await after.value
        XCTAssertNotNil(renewed)
        XCTAssertEqual(captures.maximum, 1)
        await store.shutdownAndDrain()
        let ended = await store.thumbnail(for: second)
        XCTAssertNil(ended)
    }

    func testCacheStaysWithinItsLimits() async throws {
        let captures = Captures()
        let store = store(captures, files: 3)
        _ = try write("Cache/keep.txt", Data("foreign".utf8))
        var last: URL?
        for index in 0..<6 { last = await store.thumbnail(for: try solid("limit\(index)")) }
        XCTAssertEqual(cachedFiles().filter { $0.hasSuffix(".jpg") }.count, 3)
        XCTAssertTrue(cachedFiles().contains(try XCTUnwrap(last).lastPathComponent))
        XCTAssertTrue(cachedFiles().contains("keep.txt"))
    }

    func testProjectPictureAndOtherKindsAreLeftAlone() async throws {
        let captures = Captures()
        let store = store(captures)
        let own = try solid("own")
        _ = try write("Pages/own/preview.jpg", Data("anything".utf8))
        XCTAssertFalse(own.usesGeneratedWebThumbnail)
        let gif = Wallpaper(title: "g", path: "/tmp/a.gif", root: "/tmp", kind: .web)
        XCTAssertFalse(gif.usesGeneratedWebThumbnail)
        for item in [own, gif] {
            store.prepare(item)
            let url = await store.thumbnail(for: item)
            XCTAssertNil(url)
        }
        XCTAssertEqual(captures.entries, [])
    }

    // MARK: Library

    private func library(
        _ store: WebThumbnailStore, defaults: UserDefaults
    ) -> Library {
        Library(
            maintenance: MaintenanceCoordinator(),
            storage: root.appendingPathComponent("Support/library.json"), defaults: defaults,
            restoreOnLaunch: false, targetScreens: { [] }, webThumbnails: store)
    }

    func testImportPreparesThePictureAndRemovalDeletesIt() async throws {
        let suite = "WupsyWebThumbnailTests-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let captures = Captures()
        captures.gate = true
        let store = store(captures)
        let library = library(store, defaults: defaults)
        let source = try solid("imported")
        library.importURLs([source.url])
        // The import ends while its picture is still being made.
        try await wait("import") { !library.importing && library.items.count == 1 }
        try await wait("capture") { captures.running == 1 }
        captures.gate = false
        await store.waitUntilIdle()
        let item = try XCTUnwrap(library.items.first)
        XCTAssertEqual(captures.entries, [item.url])
        XCTAssertEqual(cachedFiles().count, 1)
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: item.root), ["index.html"])
        library.remove(item)
        try await wait("removal") { library.items.isEmpty && !library.importing }
        XCTAssertEqual(cachedFiles(), [])
        // Closing the main window reaches the pictures through the preview owner.
        library.livePreview.setWindowClosed(true)
        XCTAssertTrue(store.suspended)
        library.livePreview.setWindowClosed(false)
        XCTAssertFalse(store.suspended)
        await library.stopAndDrainForMaintenance()
    }

    func testCaptureLeavesARunningDesktopPageAlone() async throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let item = try solid("desktop")
        let renderer = Renderer(
            maintenance: MaintenanceCoordinator(), wallpaper: item, screen: screen,
            initiallyPaused: true, onError: { XCTFail($0) })
        defer { renderer.stop() }
        renderer.deferPresentation()
        renderer.setPaused(false)
        let page = try XCTUnwrap(renderer.web)
        try await wait("desktop page") { !page.isLoading }
        _ = try await page.evaluateJavaScript("window.marker = 7")
        let desktop = Self.webKitProcesses(of: getpid()).map(\.pid)
        XCTAssertFalse(desktop.isEmpty)
        _ = try picture(await capture(item))
        // A looping capture ending by force leaves the desktop page alone too.
        let looping = try loopingPages()[1].1
        let result = await capture(looping, settings: shortLimits())
        guard case .timedOut = result else { return XCTFail("\(result)") }
        XCTAssertEqual(desktop.filter { !Self.exists($0) }, [])
        XCTAssertTrue(renderer.web === page)
        XCTAssertTrue(renderer.window.contentView === page)
        XCTAssertFalse(renderer.paused)
        let marker = try await page.evaluateJavaScript("window.marker") as? Int
        XCTAssertEqual(marker, 7)
        await renderer.stopAndDrainForMaintenance()
    }

    /// An existing entry gets its picture once its preview is shown, and the real
    /// capture's picture is what the view decodes.
    func testShownPreviewGeneratesAnExistingEntry() async throws {
        let item = try solid("existing")
        let capturing = process()
        let rules = rules
        let store = WebThumbnailStore(directory: cache, maintenance: MaintenanceCoordinator()) {
            await capturing.capture(entry: $0, root: $1, rules: rules)
        }
        _ = try write("Cache/.dat.nosync0001.abc", Data("cut off".utf8))
        XCTAssertEqual(cachedFiles(), [".dat.nosync0001.abc"])
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 190, height: 107),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: WallpaperPreview(item: item).environment(\.webThumbnails, store))
        window.orderFront(nil)
        defer { window.close() }
        try await wait("picture", seconds: 15) {
            self.cachedFiles().contains { $0.hasSuffix(".jpg") }
        }
        await store.waitUntilIdle()
        let url = await store.thumbnail(for: item)
        let image = await ImageLoader.shared.image(try XCTUnwrap(url), maxPixel: 480)
        XCTAssertEqual(image?.representations.first?.pixelsWide, 480)
        XCTAssertEqual(cachedFiles(), [try XCTUnwrap(url).lastPathComponent])
    }
}

/// Counts connections to a loopback port without answering them.
private final class LoopbackListener {
    let port: UInt16
    private let descriptor: Int32

    init() throws {
        descriptor = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let handle = descriptor
        let ready = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(handle, $0, size) == 0 && listen(handle, 32) == 0
                    && getsockname(handle, $0, &size) == 0
            }
        }
        guard ready, fcntl(descriptor, F_SETFL, O_NONBLOCK) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        port = UInt16(bigEndian: address.sin_port)
    }

    func connections() -> Int {
        var count = 0
        while true {
            let client = accept(descriptor, nil, nil)
            guard client >= 0 else { return count }
            count += 1
            Darwin.close(client)
        }
    }

    func close() { Darwin.close(descriptor) }
}
