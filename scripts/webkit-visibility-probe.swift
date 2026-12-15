// Stand-alone WebKit probe for the web preview capture: page visibility, process
// and page start, timers, animation frames and picture timing in the invisible
// capture window. It rebuilds the conditions of WebSnapshotSession
// (Sources/Wupsy/WebSnapshot.swift) without the Wupsy package: a borderless
// non-activating NSPanel, 1920x1080, floating, ignoring the mouse, not shared, in a
// process with the activation policy .prohibited; non-persistent data, network
// blocked by content rules; a picture after the load (or the load limit) plus the
// settle time with afterScreenUpdates, and a second picture if the first is blank.
//
//   webkit-visibility-probe env
//   webkit-visibility-probe <mode> <variant> <repetition> <work folder>
//
// Modes, each in a new process:
//   short    cold process, test limits (load 1 s, settle 300 ms): measure, late, frame
//   warm     a warm-up page first, then measure (test limits) and anim (product limits)
//   product  cold process, anim with product limits (load 6 s, settle 1.5 s), as
//            testAnimationFramesRun
// Variants: a0-on, a001-on, a0-off, a001-off (alpha 0 or 0.01, at the screen origin
// or beside all screens) and a1-on (fully visible control).
//
// All times are milliseconds after the window was ordered front, from one clock:
// pages report performance.timeOrigin + performance.now(). Every page is synthetic
// and local; blocking scripts stop by themselves after 3 s, and a watchdog thread
// ends the process (and with it its WebKit processes) after 40 s.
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
        let refresh = CGDisplayCopyDisplayMode(id)?.refreshRate ?? 0
        print(
            "PROBE-ENV screen\(index) name=\(screen.localizedName.replacingOccurrences(of: " ", with: "_")) frame=\(Int(screen.frame.minX)),\(Int(screen.frame.minY)),\(Int(screen.frame.width))x\(Int(screen.frame.height)) scale=\(screen.backingScaleFactor) refresh=\(refresh) maxfps=\(screen.maximumFramesPerSecond) asleep=\(CGDisplayIsAsleep(id)) online=\(CGDisplayIsOnline(id)) main=\(screen == NSScreen.main ? 1 : 0)"
        )
    }
    if NSScreen.screens.isEmpty { print("PROBE-ENV no screens") }
}

let arguments = CommandLine.arguments
if arguments.count == 2, arguments[1] == "env" {
    environment()
    exit(0)
}
let modes = ["short", "warm", "product"]
let variants = ["a0-on", "a001-on", "a0-off", "a001-off", "a1-on"]
guard arguments.count == 5, modes.contains(arguments[1]), variants.contains(arguments[2]),
    Int(arguments[3]) != nil
else {
    FileHandle.standardError.write(
        "usage: webkit-visibility-probe env | <mode> <variant> <rep> <folder>\n".data(using: .utf8)!
    )
    exit(64)
}

enum Config {
    static var mode: String { CommandLine.arguments[1] }
    static var variant: String { CommandLine.arguments[2] }
    static var repetition: Int { Int(CommandLine.arguments[3]) ?? 0 }
    static var folder: URL { URL(fileURLWithPath: CommandLine.arguments[4], isDirectory: true) }
    static var label: String { "mode=\(mode) variant=\(variant) rep=\(repetition)" }
}

// Ends the process whatever happens on the main thread.
Thread.detachNewThread {
    sleep(40)
    print("PROBE-ABORT \(Config.label) watchdog after 40 s")
    _exit(75)
}

// MARK: Pages

/// Shared head: records page start, DOM ready, load event and visibility in R and
/// reports them; E() is the wall clock in milliseconds, comparable with the probe.
let head = """
    <meta charset=utf-8><script>
    const E = () => performance.timeOrigin + performance.now();
    const R = {start: E(), vis: document.visibilityState + '/' + document.hidden, visLog: [],
      dom: null, load: null, timer: null, frames: []};
    const post = (name) => { try { webkit.messageHandlers.probe.postMessage({name, e: E()}); } catch (e) {} };
    post('start');
    document.addEventListener('DOMContentLoaded', () => { R.dom = E(); });
    addEventListener('load', () => { R.load = E(); post('load'); });
    document.addEventListener('visibilitychange', () => {
      R.visLog.push([E(), document.visibilityState]); post('visibility-' + document.visibilityState); });
    </script>
    """
let pages: [(String, String)] = [
    ("warmup.html", head + "<body style='margin:0;background:#00c000'>warm-up</body>"),
    (
        // Blue until a 100 ms timer turns it green; counts animation frames.
        "measure.html",
        head + """
            <body style='margin:0;background:#0000c0'><script>
            function f() { R.frames.push(E()); requestAnimationFrame(f); }
            requestAnimationFrame(f);
            const asked = E();
            setTimeout(() => { R.timer = E(); R.timerDelay = R.timer - asked;
              document.body.style.background = '#00c000'; post('timer'); }, 100);
            </script></body>
            """
    ),
    (
        // The page of testAnimationFramesRun: blue for 10 frames, then green.
        "anim.html",
        head + """
            <body style='margin:0;background:#c00000'><canvas id=c width=1920 height=1080></canvas>
            <script>let n=0;const x=c.getContext('2d');function f(){n++;R.frames.push(E());
            x.fillStyle=n>10?'#00c000':'#0000c0';x.fillRect(0,0,1920,1080);requestAnimationFrame(f)}
            requestAnimationFrame(f)</script>
            """
    ),
    (
        "late.html",
        head + """
            <body style='margin:0;background:#00c000'><script>
            onload = () => { R.load = E(); post('load'); setTimeout(() => {
              post('loop'); const end = Date.now() + 3000; while (Date.now() < end) {} post('loop-end'); }, 100); };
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
        <script>const E = () => performance.timeOrigin + performance.now();
        try { webkit.messageHandlers.probe.postMessage({name: 'inner', e: E()}); } catch (e) {}
        const end = Date.now() + 3000; while (Date.now() < end) {}
        try { webkit.messageHandlers.probe.postMessage({name: 'inner-end', e: E()}); } catch (e) {}</script>
        """
    ),
]
try? FileManager.default.createDirectory(at: Config.folder, withIntermediateDirectories: true)
for (name, text) in pages {
    try? Data(text.utf8).write(to: Config.folder.appendingPathComponent(name))
}

// MARK: Probe

@MainActor final class Probe: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    var origin = 0.0  // wall clock in ms when the window was ordered front
    var marks: [(String, Int)] = []
    var loaded = false
    var view: WKWebView?
    var window: NSPanel?
    var occlusionObserver: NSObjectProtocol?

    static func wall() -> Double { Date().timeIntervalSince1970 * 1000 }
    func ms() -> Int { Int(Self.wall() - origin) }
    func rel(_ epoch: Double?) -> String { epoch.map { "\(Int($0 - origin))" } ?? "-" }
    func mark(_ name: String, _ time: Int? = nil) {
        if !marks.contains(where: { $0.0 == name }) { marks.append((name, time ?? ms())) }
    }
    func time(_ name: String) -> Int? { marks.first(where: { $0.0 == name })?.1 }
    func value(_ name: String) -> String { time(name).map { "\($0)" } ?? "-" }

    func occluded() -> String {
        guard let window else { return "none" }
        return window.occlusionState.contains(.visible) ? "vis" : "hid"
    }

    func userContentController(
        _ controller: WKUserContentController, didReceive message: WKScriptMessage
    ) {
        guard let body = message.body as? [String: Any], let name = body["name"] as? String
        else { return }
        let epoch = body["e"] as? Double
        mark("page-" + name, epoch.map { Int($0 - origin) })
    }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { mark("commit") }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        mark("finish")
    }

    func sleep(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }

    /// Loads one page and takes pictures as WebSnapshotSession does. Returns after the
    /// blocking scripts have ended and the page state has been read.
    func run(page: String, load: Int, settle: Int, rules: WKContentRuleList) async {
        marks = []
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
        let variant = Config.variant
        window.alphaValue = variant.hasPrefix("a0-") ? 0 : variant.hasPrefix("a001") ? 0.01 : 1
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
        if variant.hasSuffix("-off") {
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
            MainActor.assumeIsolated {
                if self?.occluded() == "vis" { self?.mark("occlusion-visible") }
            }
        }
        origin = Self.wall()
        window.orderFrontRegardless()
        view.loadFileURL(
            Config.folder.appendingPathComponent(page), allowingReadAccessTo: Config.folder)
        // When the web content process exists (private, read only, if available).
        let processKey = NSSelectorFromString("_webProcessIdentifier")
        let watcher = Task { @MainActor [weak self] in
            guard view.responds(to: processKey) else { return }
            while !Task.isCancelled, let self, self.ms() < 8000 {
                if let pid = view.value(forKey: "_webProcessIdentifier") as? Int32, pid > 0 {
                    self.mark("process")
                    return
                }
                try? await Task.sleep(for: .milliseconds(5))
            }
        }

        // As WebSnapshotSession: wait for the load up to the limit, settle, picture;
        // a blank first picture is followed by one more after another settle time.
        while !loaded, ms() < load { await sleep(10) }
        var pictures: [String] = []
        var framesAtRequest: [String] = []
        let animated = page == "measure.html" || page == "anim.html"
        for attempt in 1...2 {
            await sleep(settle)
            if animated {
                // Only for pages that never block; read just before the request.
                framesAtRequest.append(
                    "\((try? await view.evaluateJavaScript("R.frames.length")) ?? "?")")
            }
            mark("request\(attempt)")
            var done = false
            var color = "none"
            let snapshot = WKSnapshotConfiguration()
            snapshot.afterScreenUpdates = true
            view.takeSnapshot(with: snapshot) { image, _ in
                MainActor.assumeIsolated {
                    done = true
                    color = Self.color(image)
                }
            }
            let requested = ms()
            while !done, ms() < requested + 4500 { await sleep(5) }
            if done { mark("done\(attempt)") }
            pictures.append(done ? color : "pending")
            if !done || (color != "white" && color != "black") { break }
        }

        var line = "PROBE \(Config.label) page=\(page.replacingOccurrences(of: ".html", with: ""))"
        line += " limits=\(load)/\(settle) pictures=\(pictures.joined(separator: ","))"
        line +=
            " frames-at-request=\(framesAtRequest.isEmpty ? "-" : framesAtRequest.joined(separator: ","))"
        line += " occlusion-at-request=\(occluded())"
        if animated || page == "warmup.html" {
            // At least 1.5 s of frames after the page start, then the page state.
            while ms() < max(1700, (time("page-start") ?? 5300) + 1700), ms() < 9000 {
                await sleep(20)
            }
            let json = try? await view.evaluateJavaScript("JSON.stringify(R)") as? String
            line += " " + summarize(json)
        } else {
            // Until the blocking scripts have ended by themselves.
            while ms() < max(4200, (time("page-start") ?? 5000) + 3800), ms() < 12000 {
                await sleep(50)
            }
            let json = try? await view.evaluateJavaScript("R.vis") as? String
            line += " vis=\(json ?? "?")"
        }
        watcher.cancel()
        for name in [
            "process", "commit", "page-start", "page-load", "finish", "occlusion-visible",
            "page-timer", "page-loop", "page-loop-end", "page-inner", "page-inner-end", "request1",
            "done1", "request2", "done2",
        ] {
            line += " \(name)=\(value(name))"
        }
        print(line)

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

    /// Visibility, timer and frame timing of the page, relative to the window.
    func summarize(_ json: String?) -> String {
        guard let json, let data = json.data(using: .utf8),
            let r = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return "state=unreadable" }
        let frames = (r["frames"] as? [Double] ?? []).map { Int($0 - origin) }
        let start = (r["start"] as? Double).map { Int($0 - origin) } ?? 0
        let changes = r["visLog"] as? [[Any]] ?? []
        var out = "vis=\(r["vis"] ?? "?") vis-changes=\(changes.count)"
        if let change = changes.first, change.count == 2, let at = change[0] as? Double {
            out += " vis-change1=\(Int(at - origin))/\(change[1])"
        }
        out += " dom=\(rel(r["dom"] as? Double))"
        out += " timer-delay=\((r["timerDelay"] as? Double).map { "\(Int($0))" } ?? "-")"
        let first = frames.first
        let span = first.map { f in frames.filter { $0 < f + 1500 } } ?? []
        var gaps: [Int] = []
        var longest = (gap: 0, at: 0)
        if span.count > 1 {
            for i in 1..<span.count {
                let gap = span[i] - span[i - 1]
                gaps.append(gap)
                if gap > longest.gap { longest = (gap, span[i - 1]) }
            }
        }
        gaps.sort()
        out += " frame1=\(first.map(String.init) ?? "-")"
        out += " frame10=\(frames.count >= 10 ? "\(frames[9])" : "-")"
        out += " frame11=\(frames.count >= 11 ? "\(frames[10])" : "-")"
        out += " frames-1500-after-first=\(span.count)"
        out += " frames-1500-after-start=\(frames.filter { $0 < start + 1500 }.count)"
        out += " interval-median=\(gaps.isEmpty ? "-" : "\(gaps[gaps.count / 2])")"
        out += " interval-max=\(gaps.isEmpty ? "-" : "\(longest.gap)@\(longest.at)")"
        return out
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
        if r > 150, g < 60, b < 60 { return "red" }
        if r > 252, g > 252, b > 252 { return "white" }
        if r < 3, g < 3, b < 3 { return "black" }
        return "rgb\(r)-\(g)-\(b)"
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let activity = ProcessInfo.processInfo.beginActivity(
    options: .userInitiatedAllowingIdleSystemSleep, reason: "WebKit visibility probe")
Task { @MainActor in
    let store = WKContentRuleListStore(
        url: Config.folder.appendingPathComponent("Rules", isDirectory: true))
    let rules = ["^[hH][tT][tT][pP][sS]?:", "^[wW][sS][sS]?:", "^[fF][tT][pP]:"].map {
        #"{"trigger":{"url-filter":""# + $0 + #""},"action":{"type":"block"}}"#
    }
    guard let store,
        let list = try? await store.compileContentRuleList(
            forIdentifier: "offline", encodedContentRuleList: "[\(rules.joined(separator: ","))]")
    else {
        print("PROBE-ABORT \(Config.label) no content rules")
        _exit(1)
    }
    let probe = Probe()
    switch Config.mode {
    case "short":
        // C: the reference with the short test limits, in a cold process.
        for page in ["measure.html", "late.html", "frame.html"] {
            await probe.run(page: page, load: 1000, settle: 300, rules: list)
        }
    case "warm":
        // A: the same process after a completely loaded warm-up page.
        await probe.run(page: "warmup.html", load: 6000, settle: 300, rules: list)
        await probe.run(page: "measure.html", load: 1000, settle: 300, rules: list)
        await probe.run(page: "anim.html", load: 6000, settle: 1500, rules: list)
    default:
        // B: testAnimationFramesRun in a cold process with the product limits.
        await probe.run(page: "anim.html", load: 6000, settle: 1500, rules: list)
    }
    _exit(0)
}
withExtendedLifetime(activity) { app.run() }
