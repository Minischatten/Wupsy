import AppKit
import ImageIO
import UniformTypeIdentifiers
import WebKit

/// Limits of one static Library picture of a web wallpaper.
struct WebSnapshotSettings: Sendable {
    /// Layout size of the page, independent of the connected displays.
    var viewport = CGSize(width: 1920, height: 1080)
    var outputWidth = 1280
    /// How long the load event is awaited before the page is taken as it is.
    var loadTimeout = Duration.seconds(6)
    /// Time for delayed content and animations before each picture.
    var settle = Duration.milliseconds(1500)
    /// Upper limit of the whole capture, also for a page that never answers.
    var timeout = Duration.seconds(12)
}

enum WebSnapshotResult: Sendable {
    case picture(Data)
    /// Only plain white or black: nothing was drawn, as far as can be told.
    case blank
    case failed
    case timedOut
    /// Abandoned from outside. Says nothing about the page.
    case cancelled
}

/// Loads one local web wallpaper in a temporary, invisible web view, takes one
/// picture and releases everything. It runs inside a `WebSnapshotProcess`, whose
/// end is what reliably ends a page that never answers. Loading runs the page's scripts, so this
/// view gets no network access at all, which is narrower than the desktop.
@MainActor final class WebSnapshotSession: NSObject, WKNavigationDelegate, WKUIDelegate {
    private let settings: WebSnapshotSettings
    private var view: WKWebView?
    private var window: NSWindow?
    private var loaded = false
    private var loadFailed = false
    private var continuation: CheckedContinuation<WebSnapshotResult, Never>?
    private var work: Task<Void, Never>?
    private var deadline: Task<Void, Never>?

    init(settings: WebSnapshotSettings = WebSnapshotSettings()) {
        self.settings = settings
    }

    /// `rules` is the folder of the compiled network block. Without that block
    /// nothing is loaded.
    func capture(entry: URL, root: URL, rules: URL) async -> WebSnapshotResult {
        guard let block = await Self.networkBlock(in: rules) else { return .failed }
        guard !Task.isCancelled else { return .cancelled }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                self.continuation = continuation
                guard !Task.isCancelled else { return finish(.cancelled) }
                start(entry: entry, root: root, block: block)
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finish(.cancelled) }
        }
    }

    private static func networkBlock(in folder: URL) async -> WKContentRuleList? {
        let rules = ["^[hH][tT][tT][pP][sS]?:", "^[wW][sS][sS]?:", "^[fF][tT][pP]:"].map {
            #"{"trigger":{"url-filter":""# + $0 + #""},"action":{"type":"block"}}"#
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let store = WKContentRuleListStore(url: folder) else { return nil }
        return try? await store.compileContentRuleList(
            forIdentifier: "offline", encodedContentRuleList: "[\(rules.joined(separator: ","))]")
    }

    /// Content rules do not cover peer connections; speech needs no media element.
    private static let isolationScript = """
        for (const name of ['RTCPeerConnection', 'webkitRTCPeerConnection', 'speechSynthesis']) {
            try { Object.defineProperty(window, name, { value: undefined, configurable: false }); }
            catch (error) {}
        }
        """

    private func start(entry: URL, root: URL, block: WKContentRuleList) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.userContentController.add(block)
        configuration.userContentController.addUserScript(
            WKUserScript(
                source: Self.isolationScript, injectionTime: .atDocumentStart,
                forMainFrameOnly: false))
        let bounds = CGRect(origin: .zero, size: settings.viewport)
        let view = WKWebView(frame: bounds, configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self
        self.view = view
        // WebKit runs animation frames only in a window it considers visible, so
        // the page sits in a fully transparent window that ignores the mouse.
        let window = NSPanel(
            contentRect: bounds, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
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
        if let screen = NSScreen.main { window.setFrameOrigin(screen.frame.origin) }
        window.orderFrontRegardless()
        self.window = window
        let timeout = settings.timeout
        deadline = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            self?.finish(.timedOut)
        }
        view.loadFileURL(entry, allowingReadAccessTo: root)
        work = Task { [weak self] in await self?.takePicture() }
    }

    private func takePicture() async {
        let clock = ContinuousClock()
        let start = clock.now
        while !loaded, !loadFailed, clock.now - start < settings.loadTimeout {
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
        }
        // A page that is still loading is pictured as it is; an endless request
        // or animation must not keep the capture waiting.
        for attempt in 1...2 {
            guard (try? await Task.sleep(for: settings.settle)) != nil else { return }
            if loadFailed { return finish(.failed) }
            let reply = SnapshotReply()
            guard requestSnapshot(into: reply) else { return }
            // Waiting here holds no reference to the view: a page that never
            // answers must not keep it alive after the capture ended.
            while !reply.done {
                guard (try? await Task.sleep(for: .milliseconds(25))) != nil else { return }
            }
            guard continuation != nil else { return }
            guard let image = reply.image else { return finish(.failed) }
            guard let picture = Self.scaled(image, to: settings) else { return finish(.failed) }
            if !Self.isBlank(picture) {
                guard let data = Self.jpeg(picture) else { return finish(.failed) }
                return finish(.picture(data))
            }
            if attempt == 2 { return finish(loaded ? .blank : .failed) }
        }
    }

    @MainActor private final class SnapshotReply {
        var done = false
        var image: NSImage?
    }

    private func requestSnapshot(into reply: SnapshotReply) -> Bool {
        guard let view else { return false }
        let configuration = WKSnapshotConfiguration()
        configuration.afterScreenUpdates = true
        view.takeSnapshot(with: configuration) { image, _ in
            MainActor.assumeIsolated {
                reply.image = image
                reply.done = true
            }
        }
        return true
    }

    private func finish(_ result: WebSnapshotResult) {
        guard let continuation else { return }
        self.continuation = nil
        work?.cancel()
        deadline?.cancel()
        work = nil
        deadline = nil
        if let view {
            view.navigationDelegate = nil
            view.uiDelegate = nil
            view.stopLoading()
            view.configuration.userContentController.removeAllUserScripts()
            view.configuration.userContentController.removeAllContentRuleLists()
            view.removeFromSuperview()
        }
        view = nil
        window?.contentView = nil
        window?.close()
        window = nil
        continuation.resume(returning: result)
    }

    // MARK: Pictures

    /// The visible page on white, as the desktop shows transparent content.
    private static func scaled(_ image: NSImage, to settings: WebSnapshotSettings) -> CGImage? {
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        let width = settings.outputWidth
        let height = max(
            1, Int((CGFloat(width) * settings.viewport.height / settings.viewport.width).rounded()))
        guard let context = bitmap(width: width, height: height) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private static func bitmap(width: Int, height: Int) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    static func isBlank(_ image: CGImage) -> Bool {
        let width = 320
        let height = 180
        guard let context = bitmap(width: width, height: height) else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return false }
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var white = true
        var black = true
        for offset in stride(from: 0, to: width * height * 4, by: 4) {
            for channel in 0..<3 {
                if pixels[offset + channel] < 253 { white = false }
                if pixels[offset + channel] > 2 { black = false }
            }
            if !white && !black { return false }
        }
        return true
    }

    private static func jpeg(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard
            let target = CGImageDestinationCreateWithData(
                data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(
            target, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(target) ? data as Data : nil
    }

    // MARK: Delegates

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded = true }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loaded = true
    }
    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        // A navigation refused below leaves the loaded page in place.
        if !loaded { loadFailed = true }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { finish(.failed) }
    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        let scheme = navigationAction.request.url?.scheme?.lowercased() ?? ""
        decisionHandler(["file", "about", "data", "blob"].contains(scheme) ? .allow : .cancel)
    }
    func webView(
        _ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void
    ) {
        decisionHandler(.deny)
    }
}
