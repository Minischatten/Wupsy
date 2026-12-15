// Stand-alone WebKit probe: does a page in an invisible capture window count as
// visible, and how do timers, animation frames and the picture relate in time?
// It rebuilds the conditions of WebSnapshotSession (Sources/Wupsy/WebSnapshot.swift)
// without the Wupsy package: a borderless non-activating NSPanel, 1920x1080,
// floating, ignoring the mouse, not shared, in a process with the activation policy
// .prohibited; non-persistent data, network blocked by content rules, a picture
// after the load plus 300 ms with afterScreenUpdates.
//
//   webkit-visibility-probe env
//   webkit-visibility-probe <variant> <repetition> <work folder>
//
// Variants: a0-on, a001-on, a0-off, a001-off (alpha 0 or 0.01, at the screen
// origin or beside all screens) and a1-on (fully visible control). Every page is
// synthetic and local; blocking scripts stop by themselves after 3 s, and a
// watchdog thread ends the process (and with it its WebKit processes) after 40 s.
import AppKit
import WebKit

setvbuf(stdout, nil, _IOLBF, 0)

func environment() {
    let info = ProcessInfo.processInfo
    print(
        "PROBE-ENV os=\(info.operatingSystemVersionString) cpus=\(info.activeProcessorCount) memory=\(info.physicalMemory >> 30)GB lowpower=\(info.isLowPowerModeEnabled) thermal=\(info.thermalState.rawValue)"
    )
    let session = CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:]
    print(
        "PROBE-ENV session onconsole=\(session["kCGSSessionOnConsoleKey"] ?? "?") locked=\(session["CGSSessionScreenIsLocked"] ?? 0) user=\(session["kCGSSessionUserNameKey"] != nil ? "yes" : "?")"
    )
    _ = NSApplication.shared
    for (index, screen) in NSScreen.screens.enumerated() {
        let id =
            (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
            .uint32Value ?? 0
        print(
            "PROBE-ENV screen\(index) name=\(screen.localizedName.replacingOccurrences(of: " ", with: "_")) frame=\(Int(screen.frame.minX)),\(Int(screen.frame.minY)),\(Int(screen.frame.width))x\(Int(screen.frame.height)) scale=\(screen.backingScaleFactor) asleep=\(CGDisplayIsAsleep(id)) builtin=\(CGDisplayIsBuiltin(id)) online=\(CGDisplayIsOnline(id)) main=\(screen == NSScreen.main ? 1 : 0)"
        )
    }
    if NSScreen.screens.isEmpty { print("PROBE-ENV no screens") }
}

let arguments = CommandLine.arguments
if arguments.count == 2, arguments[1] == "env" {
    environment()
    exit(0)
}
let variants = ["a0-on", "a001-on", "a0-off", "a001-off", "a1-on"]
guard arguments.count == 4, variants.contains(arguments[1]), let repetition = Int(arguments[2])
else {
    FileHandle.standardError.write(
        "usage: webkit-visibility-probe env | <variant> <rep> <folder>\n".data(using: .utf8)!)
    exit(64)
}
let variant = arguments[1]
let folder = URL(fileURLWithPath: arguments[3], isDirectory: true)

// Ends the process whatever happens on the main thread.
Thread.detachNewThread {
    sleep(40)
    print("PROBE-ABORT variant=\(variant) rep=\(repetition) watchdog after 40 s")
    _exit(75)
}

// MARK: Pages

let head = """
    <meta charset=utf-8><script>
    const T0 = performance.now(); const log = [];
    const post = (name, extra) => { const t = Math.round(performance.now());
      try { webkit.messageHandlers.probe.postMessage({name, t, extra: extra ?? ''}); } catch (e) {} };
    log.push([0, document.visibilityState, document.hidden]);
    post('start', document.visibilityState + '/' + document.hidden);
    document.addEventListener('visibilitychange', () => {
      log.push([Math.round(performance.now()), document.visibilityState, document.hidden]);
      post('visibility', document.visibilityState + '/' + document.hidden); });
    </script>
    """
let pages: [(String, String)] = [
    (
        "measure.html",
        head + """
            <body style='margin:0;background:#0000c0'><script>
            const frames = [];
            function f(t) { frames.push(Math.round(performance.now())); requestAnimationFrame(f); }
            requestAnimationFrame(f);
            const asked = performance.now();
            setTimeout(() => { document.body.style.background = '#00c000';
              window.timerDelay = Math.round(performance.now() - asked); post('timer', window.timerDelay); }, 100);
            </script></body>
            """
    ),
    (
        "late.html",
        head + """
            <body style='margin:0;background:#00c000'><script>
            onload = () => { const asked = performance.now(); setTimeout(() => {
              post('loop', Math.round(performance.now() - asked));
              const end = Date.now() + 3000; while (Date.now() < end) {} post('loop-end'); }, 100); };
            </script></body>
            """
    ),
    (
        "frame.html",
        head + """
            <body style='margin:0;background:#00c000'>
            <iframe src='inner.html' style='width:200px;height:100px;border:0'></iframe></body>
            """
    ),
    (
        "inner.html",
        """
        <script>try { webkit.messageHandlers.probe.postMessage({name: 'inner', t: Math.round(performance.now()), extra: document.visibilityState}); } catch (e) {}
        const end = Date.now() + 3000; while (Date.now() < end) {}
        try { webkit.messageHandlers.probe.postMessage({name: 'inner-end', t: Math.round(performance.now()), extra: ''}); } catch (e) {}</script>
        """
    ),
]
try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for (name, text) in pages {
    try? Data(text.utf8).write(to: folder.appendingPathComponent(name))
}

// MARK: Probe

enum Config {
    static var variant: String { CommandLine.arguments[1] }
    static var repetition: Int { Int(CommandLine.arguments[2]) ?? 0 }
    static var folder: URL { URL(fileURLWithPath: CommandLine.arguments[3], isDirectory: true) }
}

@MainActor final class Probe: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    let clock = ContinuousClock()
    var start = ContinuousClock.now
    var events: [String] = []
    var loaded = false
    var view: WKWebView?
    var window: NSPanel?
    var occlusionObserver: NSObjectProtocol?

    func ms() -> Int {
        let d = clock.now - start
        return Int(d.components.seconds * 1000 + d.components.attoseconds / 1_000_000_000_000_000)
    }
    func note(_ text: String) { events.append("\(text)@\(ms())") }

    func windowState() -> String {
        guard let window else { return "none" }
        return
            "occl=\(window.occlusionState.contains(.visible) ? "vis" : "hid"),visible=\(window.isVisible ? 1 : 0),space=\(window.isOnActiveSpace ? 1 : 0),screen=\(window.screen != nil ? 1 : 0)"
    }

    func userContentController(
        _ controller: WKUserContentController, didReceive message: WKScriptMessage
    ) {
        guard let body = message.body as? [String: Any] else { return }
        let name = body["name"] as? String ?? "?"
        let page = body["t"] as? Int ?? -1
        let extra = "\(body["extra"] ?? "")"
        note("\(name)[page=\(page)\(extra.isEmpty ? "" : ",\(extra)")]")
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        note("finish(\(windowState()))")
    }

    func sleep(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }

    func run(page: String, rules: WKContentRuleList) async {
        events = []
        loaded = false
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.userContentController.add(rules)
        configuration.userContentController.add(self, name: "probe")
        let bounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let view = WKWebView(frame: bounds, configuration: configuration)
        view.navigationDelegate = self
        let window = NSPanel(
            contentRect: bounds, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue =
            Config.variant.hasPrefix("a0-") ? 0 : Config.variant.hasPrefix("a001") ? 0.01 : 1
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .transient]
        window.isExcludedFromWindowsMenu = true
        window.hidesOnDeactivate = false
        window.canHide = false
        window.sharingType = .none
        window.setAccessibilityElement(false)
        window.contentView = view
        if Config.variant.hasSuffix("-off") {
            let right = NSScreen.screens.map(\.frame.maxX).max() ?? 0
            window.setFrameOrigin(NSPoint(x: right + 200, y: 0))
        } else if let screen = NSScreen.main {
            window.setFrameOrigin(screen.frame.origin)
        }
        self.view = view
        self.window = window
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.note("occlusion(\(self?.windowState() ?? ""))") }
        }
        start = clock.now
        window.orderFrontRegardless()
        note("front(\(windowState()))")
        view.loadFileURL(
            Config.folder.appendingPathComponent(page), allowingReadAccessTo: Config.folder)

        // As WebSnapshotSession with the short limits of the tests: load up to 1 s, settle 300 ms.
        while !loaded, ms() < 1000 { await sleep(20) }
        await sleep(300)
        var framesAtPicture = "-"
        if page == "measure.html" {
            framesAtPicture = "\((try? await view.evaluateJavaScript("frames.length")) ?? "?")"
        }
        let requested = ms()
        note("picture-request(\(windowState()))")
        var done = false
        var color = "none"
        let configurationSnapshot = WKSnapshotConfiguration()
        configurationSnapshot.afterScreenUpdates = true
        view.takeSnapshot(with: configurationSnapshot) { image, _ in
            MainActor.assumeIsolated {
                done = true
                color = Self.color(image)
                self.note("picture-done(\(color))")
            }
        }
        while !done, ms() < requested + 4500 { await sleep(10) }
        let pictureTime = done ? "\(ms() - requested)" : "pending"
        var summary = "picture=\(color) picture-wait=\(pictureTime) loaded=\(loaded ? 1 : 0)"
        if page == "measure.html" {
            while ms() < 1700 { await sleep(20) }
            let result = try? await view.evaluateJavaScript(
                "JSON.stringify({f: frames.filter(t => t - T0 < 1500).length, all: frames.length, d: window.timerDelay ?? -1, log})"
            )
            summary += " frames-at-picture=\(framesAtPicture) js=\(result ?? "?")"
        } else {
            // Until the blocking script has ended by itself, then the visibility log.
            while ms() < 4200 { await sleep(50) }
            let result = try? await view.evaluateJavaScript("JSON.stringify(log)")
            summary += " js=\(result ?? "?")"
        }
        summary += " webcontent=\(Self.webContentCount())"
        print(
            "PROBE variant=\(Config.variant) rep=\(Config.repetition) page=\(page.replacingOccurrences(of: ".html", with: "")) \(summary) events=\(events.joined(separator: ";"))"
        )
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
        view.navigationDelegate = nil
        view.stopLoading()
        view.configuration.userContentController.removeAllContentRuleLists()
        view.configuration.userContentController.removeScriptMessageHandler(forName: "probe")
        view.removeFromSuperview()
        window.contentView = nil
        window.close()
        self.view = nil
        self.window = nil
        await sleep(300)
    }

    static func color(_ image: NSImage?) -> String {
        guard let image, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return "none" }
        // Centre of the page, away from the small frame in the top left corner.
        context.draw(
            cg,
            in: CGRect(
                x: -CGFloat(cg.width) / 2, y: -CGFloat(cg.height) / 2, width: CGFloat(cg.width),
                height: CGFloat(cg.height)))
        guard let p = context.data?.bindMemory(to: UInt8.self, capacity: 4) else { return "none" }
        let (r, g, b) = (Int(p[0]), Int(p[1]), Int(p[2]))
        if g > 150, r < 60, b < 60 { return "green" }
        if b > 150, r < 60, g < 60 { return "blue" }
        return "rgb\(r)-\(g)-\(b)"
    }

    static func webContentCount() -> Int {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        task.arguments = ["-f", "com.apple.WebKit.WebContent"]
        let pipe = Pipe()
        task.standardOutput = pipe
        guard (try? task.run()) != nil else { return -1 }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").count
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let activity = ProcessInfo.processInfo.beginActivity(
    options: .userInitiatedAllowingIdleSystemSleep, reason: "WebKit visibility probe")
Task { @MainActor in
    let store = WKContentRuleListStore(
        url: folder.appendingPathComponent("Rules", isDirectory: true))
    let rules = ["^[hH][tT][tT][pP][sS]?:", "^[wW][sS][sS]?:", "^[fF][tT][pP]:"].map {
        #"{"trigger":{"url-filter":""# + $0 + #""},"action":{"type":"block"}}"#
    }
    guard let store,
        let list = try? await store.compileContentRuleList(
            forIdentifier: "offline", encodedContentRuleList: "[\(rules.joined(separator: ","))]")
    else {
        print("PROBE-ABORT variant=\(variant) rep=\(repetition) no content rules")
        _exit(1)
    }
    let probe = Probe()
    for page in ["measure.html", "late.html", "frame.html"] {
        await probe.run(page: page, rules: list)
    }
    _exit(0)
}
withExtendedLifetime(activity) { app.run() }
