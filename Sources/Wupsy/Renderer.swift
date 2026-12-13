import AVFoundation
import AppKit
import WebKit

final class DesktopWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
final class VideoView: NSView {
    private(set) var video = AVPlayerLayer()
    private var replacement: AVPlayerLayer?
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(video)
        video.videoGravity = .resizeAspectFill
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        video.frame = bounds
        replacement?.frame = bounds
        CATransaction.commit()
    }
    /// A second layer below the shown one. It is prepared out of sight and
    /// appears when the shown layer is removed. The caller finishes a previous
    /// replacement first.
    func addReplacement(_ player: AVPlayer) -> AVPlayerLayer {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let next = AVPlayerLayer()
        next.videoGravity = .resizeAspectFill
        next.frame = bounds
        next.player = player
        layer?.insertSublayer(next, below: video)
        replacement = next
        CATransaction.commit()
        return next
    }
    func finishReplacement(adopt: Bool) {
        guard let next = replacement else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let discarded = adopt ? video : next
        if adopt { video = next }
        discarded.player = nil
        discarded.removeFromSuperlayer()
        replacement = nil
        CATransaction.commit()
    }
}
/// The user settings a retained desktop renderer can take over without being replaced.
struct RendererSettings: Equatable {
    var profile: QualityProfile
    var sceneFPS: Int
    var sceneRenderResolution: SceneRenderResolution
}
enum RendererReadiness: Equatable {
    case ready
    case failed(RuntimeDiagnostic)
    case cancelled
    case unsupported
}

@MainActor final class Renderer: NSObject, WKNavigationDelegate {
    private(set) var screen: NSScreen
    var desktopSlotID: DesktopPerformancePanel.DisplayID
    let wallpaper: Wallpaper
    let window: DesktopWindow
    private(set) var mediaURL: URL
    /// The profile `mediaURL` was prepared for. A video changes its file only
    /// after resume, so it can lag behind `profile`.
    private(set) var mediaProfile: QualityProfile
    private(set) var profile: QualityProfile
    /// Chosen while paused; applied once playback may continue.
    private(set) var pendingSettings: RendererSettings?
    var pendingProfile: QualityProfile? {
        pendingSettings.flatMap { $0.profile == profile ? nil : $0.profile }
    }
    private let maintenance: MaintenanceCoordinator
    /// The decode limit of the current profile, the one the shown image was
    /// decoded with, and the one a running decode uses.
    private var imagePixelLimit: Int
    /// The longest side of the display in pixels, as far as pictures know it.
    private var displayPixels: Int
    private var shownImageLimit = 0
    private var decodingImageLimit: Int?
    /// A newer picture could not be loaded; the previous one stays in use.
    var onReplacementFailure: ((RuntimeDiagnostic) -> Void)?
    private var replacementID: UUID?
    private var discardReplacement: ((_ resume: Bool) -> Void)?
    private(set) var player: AVQueuePlayer?
    private(set) var looper: AVPlayerLooper?
    private(set) var web: WKWebView?
    private(set) var gif: GIFPlayer?
    private(set) var scene: (any ScenePlaybackSession)? {
        didSet { performanceSceneChanged?() }
    }
    var performanceSceneChanged: (() -> Void)?
    private(set) var occlusionNotificationCount = 0
    var measuresPerformance = false {
        didSet {
            if measuresPerformance {
                scene?.startMeasuring()
            } else {
                scene?.stopMeasuring()
            }
        }
    }
    private var preparedScene: PreparedScenePlayback?
    private var sceneTime = 0.0
    private var sceneRenderResolution: SceneRenderResolution
    private var sceneFPS: Int
    private let displayScale: CGFloat
    private(set) var paused = true
    private(set) var stopped = false
    private var hasFailed = false
    /// Retained formats change quality settings in their existing window. After a
    /// failure a renderer has to be rebuilt instead.
    var takesSettingsWhilePlaying: Bool {
        wallpaper.supportsRetainedDesktop && !stopped && !hasFailed
    }
    private var presentationDeferred = false
    private var transitionPrepared = false
    /// How long a replacement of a video, GIF or web wallpaper may take to become
    /// ready before it fails and the shown wallpaper stays.
    var readinessLimit: Duration = .seconds(20)
    private var preparingTransition = false
    private var preparationFailure: RuntimeDiagnostic?
    private var navigationFinished = false
    private var transitionStill: NSImage?
    private weak var transitionStillView: NSImageView?
    var hasTransitionStill: Bool { transitionStill != nil }
    private var resumeTime = CMTime.zero
    private let runtimeTasks = RuntimeTaskDrain()
    private var imageTask: Task<Void, Never>? {
        didSet { if let imageTask { runtimeTasks.track(imageTask) } }
    }
    private var onError: ((String) -> Void)?
    private var observation: NSKeyValueObservation?
    private var healthTimer: Timer?
    private var health = VideoHealth()
    private var onEvent: ((RuntimeDiagnostic) -> Void)?
    private var onDiagnostic: ((RuntimeDiagnostic) -> Void)?
    private var onReadiness: ((RendererReadiness) -> Void)?
    var hasLiveResources: Bool {
        player != nil || web != nil || gif != nil || scene != nil || preparedScene != nil
            || window.contentView != nil
    }
    init(
        maintenance: MaintenanceCoordinator? = nil,
        wallpaper: Wallpaper, screen: NSScreen, mediaURL: URL? = nil,
        profile: QualityProfile = .balanced, initiallyPaused: Bool = false,
        scenePlayback: PreparedScenePlayback? = nil, sceneFPS: Int = 30,
        mediaProfile: QualityProfile? = nil,
        sceneRenderResolution: SceneRenderResolution = .hiDPI,
        onEvent: ((RuntimeDiagnostic) -> Void)? = nil,
        onDiagnostic: ((RuntimeDiagnostic) -> Void)? = nil,
        onReadiness: ((RendererReadiness) -> Void)? = nil, onError: @escaping (String) -> Void
    ) {
        self.desktopSlotID = DesktopPerformancePanel.DisplayID(screen)
        self.maintenance = maintenance ?? .shared
        self.preparedScene = scenePlayback
        self.sceneRenderResolution = sceneRenderResolution
        self.sceneFPS = sceneFPS
        self.displayScale = screen.backingScaleFactor
        self.screen = screen
        self.wallpaper = wallpaper
        self.mediaURL = mediaURL ?? wallpaper.url
        self.profile = profile
        self.mediaProfile = mediaProfile ?? profile
        self.onError = onError
        self.onEvent = onEvent
        self.onDiagnostic = onDiagnostic
        self.onReadiness = onReadiness
        displayPixels = Self.pixels(screen)
        imagePixelLimit = min(profile.maxDimension, displayPixels)
        window = DesktopWindow(
            contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        super.init()
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.hasShadow = false
        window.backgroundColor = .black
        window.contentView = nil
        window.setFrame(screen.frame, display: true)
        NotificationCenter.default.addObserver(
            self, selector: #selector(desktopOcclusionChanged),
            name: NSWindow.didChangeOcclusionStateNotification, object: window)
        for name in [
            NSWindow.didChangeScreenNotification, NSWindow.didChangeScreenProfileNotification,
        ] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(desktopColorsChanged), name: name, object: window)
        }
        if !initiallyPaused { setPaused(false) }
    }
    private static func pixels(_ screen: NSScreen) -> Int {
        Int(max(screen.frame.width, screen.frame.height) * screen.backingScaleFactor)
    }
    private func report(_ diagnostic: RuntimeDiagnostic) {
        hasFailed = true
        if preparingTransition { preparationFailure = preparationFailure ?? diagnostic }
        if let transitionStill {
            scene?.stop()
            scene = nil
            window.contentView = imageView(transitionStill, scaling: .scaleAxesIndependently)
        }
        finishReadiness(.failed(diagnostic))
        if let onDiagnostic {
            onDiagnostic(diagnostic)
        } else {
            onError?(diagnostic.technicalDescription)
        }
    }
    // One result for this renderer's first start. An occluded scene may stay pending
    // until it presents or its owner pauses or stops it. No task waits for a drawable.
    private func finishReadiness(_ result: RendererReadiness) {
        let callback = onReadiness
        onReadiness = nil
        callback?(result)
    }

    private func load() {
        guard !stopped, maintenance.allowsMutation else {
            finishReadiness(.cancelled)
            return
        }
        switch wallpaper.kind {
        case .video:
            let player = installVideo()
            // A new paused slot needs a frame without starting the playback clock.
            if paused {
                player.seek(to: resumeTime, toleranceBefore: .zero, toleranceAfter: .zero)
            } else if resumeTime > .zero {
                player.seek(
                    to: resumeTime, toleranceBefore: CMTime(seconds: 0.2, preferredTimescale: 600),
                    toleranceAfter: CMTime(seconds: 0.2, preferredTimescale: 600))
            }
            if !paused { playVideo(player) }
        case .image:
            let view = NSImageView(frame: NSRect(origin: .zero, size: window.frame.size))
            view.imageScaling = .scaleProportionallyUpOrDown
            window.contentView = view
            decodeImage(into: view)
        case .scene:
            // Both pre-prepared and resumed scenes use the same WSS-only boundary.
            do { try ScenePlayback.requireAvailableBackend(for: wallpaper) } catch {
                preparedScene = nil
                report(.capturing(error))
                return
            }
            if let resources = preparedScene {
                preparedScene = nil
                do { try resources.validate(for: wallpaper) } catch {
                    report(.capturing(error))
                    return
                }
                installScene(resources)
            } else {
                guard let admission = try? maintenance.beginMutation(kind: .runtime) else {
                    finishReadiness(.cancelled)
                    return
                }
                imageTask = Task { [weak self] in
                    defer { admission.finish() }
                    await MaintenanceOperation.$id.withValue(admission.id) {
                        guard let wallpaper = self?.wallpaper else { return }
                        do {
                            let resources = try await ScenePlayback.prepare(for: wallpaper)
                            guard let self, !Task.isCancelled, !self.paused else { return }
                            self.installScene(resources)
                        } catch {
                            if !Task.isCancelled {
                                self?.report(.capturing(error))
                            }
                        }
                    }
                }
            }
        case .web:
            if wallpaper.url.pathExtension.lowercased() == "gif" {
                loadGIF()
            } else {
                loadWeb()
            }
        }
        if !stopped && !paused && !presentationDeferred { window.orderBack(nil) }
        if wallpaper.kind != .image && wallpaper.kind != .scene { finishReadiness(.unsupported) }
    }
    private func installVideo() -> AVQueuePlayer {
        let view = VideoView(frame: NSRect(origin: .zero, size: window.frame.size))
        let player = AVQueuePlayer()
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        let item = AVPlayerItem(url: mediaURL)
        item.preferredForwardBufferDuration = 1
        let looper = AVPlayerLooper(player: player, templateItem: item)
        self.looper = looper
        observeLooper(looper)
        self.player = player
        view.video.player = player
        window.contentView = view
        return player
    }
    // The window stays black until the first frame has been decoded off main.
    private func loadGIF() {
        let animation = GIFPlayer(
            url: wallpaper.url, size: window.frame.size, maxPixel: imagePixelLimit,
            fps: profile.fps,
            colorSpace: { [weak self] in
                guard let self else { return nil }
                return (window.screen ?? screen).colorSpace?.cgColorSpace
            })
        animation.onFailure = { [weak self, weak animation] diagnostic in
            guard let self, let animation, gif === animation else { return }
            runtimeTasks.track(animation.stop())
            gif = nil
            window.contentView = nil
            report(diagnostic)
        }
        gif = animation
        window.contentView = animation.view
        if paused { animation.pause() } else { animation.play() }
    }
    // The view keeps its current picture until the decoded one replaces it.
    private func decodeImage(into view: NSImageView) {
        cancelImageDecode()
        let limit = imagePixelLimit
        decodingImageLimit = limit
        imageTask = Task { [weak self, weak view] in
            guard let self else { return }
            let image = await ImageLoader.shared.desktopImage(wallpaper.url, maxPixel: limit)
            guard !Task.isCancelled, let view, window.contentView === view else { return }
            decodingImageLimit = nil
            guard let image else {
                let reason =
                    MediaResourceCheck.rejection(wallpaper.url).map(RuntimeDiagnostic.media)
                    ?? .imageDecode
                if view.image == nil {
                    report(reason)
                } else {
                    // The next change of the limit tries again.
                    imagePixelLimit = shownImageLimit
                    onReplacementFailure?(reason)
                }
                return
            }
            view.image = image
            shownImageLimit = limit
            finishReadiness(.ready)
        }
    }
    private func cancelImageDecode() {
        imageTask?.cancel()
        imageTask = nil
        decodingImageLimit = nil
    }
    /// Decodes only if the current limit would give another picture than the shown
    /// or the one already being decoded.
    private func updateImage() {
        guard wallpaper.kind == .image, let view = window.contentView as? NSImageView else {
            return
        }
        if let image = view.image,
            ImageLoader.isSufficient(image, decodedAt: shownImageLimit, for: imagePixelLimit)
        {
            cancelImageDecode()
        } else if decodingImageLimit != imagePixelLimit {
            decodeImage(into: view)
        }
    }
    // Refresh candidates load through the normal player path while the old window
    // remains visible. Showing the candidate is a separate, synchronous handoff.
    func deferPresentation() { presentationDeferred = true }
    func presentPreparedContent() {
        presentationDeferred = false
        if !paused && !stopped { window.orderBack(nil) }
    }

    private func imageView(_ image: NSImage, scaling: NSImageScaling) -> NSImageView {
        let view = NSImageView(frame: NSRect(origin: .zero, size: window.frame.size))
        view.autoresizingMask = [.width, .height]
        view.imageScaling = scaling
        view.image = image
        return view
    }

    var transitionRasterSize: CGSize {
        let bounds = window.frame.size
        return sceneRenderResolution.drawableSize(
            bounds: bounds,
            backing: CGSize(
                width: bounds.width * displayScale, height: bounds.height * displayScale),
            maxDimension: profile.maxDimension)
    }

    /// Brings a replacement up to the point where it can be shown, without showing
    /// it. A picture or scene gets a still picture; a video, GIF or web wallpaper
    /// is loaded in its unordered window. Playback does not start.
    func prepareTransition() async throws {
        if let preparedScene {
            let size = transitionRasterSize
            let still = try await WSSStaticPreparation.shared.renderDesktopFrame(
                preparedScene.resources, size: size)
            try Task.checkCancellation()
            transitionStill = still
            window.contentView = imageView(still, scaling: .scaleAxesIndependently)
        } else if wallpaper.kind == .image {
            let image = await ImageLoader.shared.image(wallpaper.url, maxPixel: imagePixelLimit)
            try Task.checkCancellation()
            guard let image else {
                throw MediaResourceCheck.rejection(wallpaper.url) ?? RuntimeDiagnostic.imageDecode
                    as Error
            }
            window.contentView = imageView(image, scaling: .scaleProportionallyUpOrDown)
            shownImageLimit = imagePixelLimit
        } else {
            try await prepareMedia()
        }
        transitionPrepared = true
    }

    private func prepareMedia() async throws {
        guard !stopped, maintenance.allowsMutation else { throw CancellationError() }
        // Pause reasons must not start a candidate; only its adoption may.
        transitionPrepared = true
        preparingTransition = true
        let deadline = ContinuousClock.now.advanced(by: readinessLimit)
        switch wallpaper.kind {
        case .video:
            _ = installVideo()
            // A status alone is not enough: the layer must have a picture.
            try await awaitReadiness(until: deadline) {
                if looper?.status == .failed || player?.currentItem?.status == .failed {
                    let error = player?.currentItem?.error ?? looper?.error
                    report(error.map(RuntimeDiagnostic.capturing) ?? .videoRecoveryFailed)
                    return false
                }
                return player?.currentItem?.status == .readyToPlay
                    && (window.contentView as? VideoView)?.video.isReadyForDisplay == true
            }
        case .web where wallpaper.isGIF:
            loadGIF()
            try await awaitReadiness(until: deadline) {
                guard let gif, gif.lastFrame >= 0 else { return false }
                if gif.view.image == nil { report(.gifRead) }
                return gif.view.image != nil
            }
        case .web:
            loadWeb()
            try await awaitReadiness(until: deadline) { navigationFinished }
            // A finished navigation promises no picture. A snapshot has to be
            // produced by the web process; its content is not judged, since a
            // page may be plain or transparent on purpose.
            var rendered: Bool?
            web?.takeSnapshot(with: nil) { image, _ in rendered = image != nil }
            try await awaitReadiness(until: deadline) {
                if rendered == false { report(.mediaNotReady) }
                return rendered == true
            }
        default:
            throw RuntimeDiagnostic.mediaNotReady
        }
    }

    private func awaitReadiness(
        until deadline: ContinuousClock.Instant, _ ready: () -> Bool
    ) async throws {
        while true {
            try Task.checkCancellation()
            guard !stopped else { throw CancellationError() }
            let isReady = ready()
            if let preparationFailure { throw preparationFailure }
            if isReady { return }
            guard ContinuousClock.now < deadline else { throw RuntimeDiagnostic.mediaNotReady }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func order(above previous: Renderer?) {
        if let previous, previous.window.isVisible {
            window.order(.above, relativeTo: previous.window.windowNumber)
        } else {
            window.orderBack(nil)
        }
    }

    /// Puts a prepared video or web wallpaper on screen above the shown one while
    /// it is still fully transparent, so the shown one stays visible. A web page
    /// runs its frame callbacks only in a window on screen; waiting for two of them
    /// is bounded, because a covered desktop delivers none.
    func surfaceTransition(above previous: Renderer?) async throws {
        guard wallpaper.kind == .video || web != nil, let content = window.contentView else {
            return
        }
        window.isOpaque = false
        window.backgroundColor = .clear
        content.alphaValue = 0
        order(above: previous)
        var drawn = false
        web?.callAsyncJavaScript(
            "await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))",
            arguments: [:], in: nil, in: .defaultClient
        ) { _ in drawn = true }
        let limit: Duration = web == nil ? .milliseconds(50) : .seconds(1)
        let deadline = ContinuousClock.now.advanced(by: limit)
        while !drawn, ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if let preparationFailure { throw preparationFailure }
            try await Task.sleep(for: .milliseconds(10))
        }
        try Task.checkCancellation()
        if let preparationFailure { throw preparationFailure }
    }

    /// Adopts a prepared replacement: shows it and starts its playback.
    func presentTransition(above previous: Renderer?) {
        transitionPrepared = false
        preparingTransition = false
        paused = false
        health = VideoHealth()
        applyPendingSettings()
        window.contentView?.alphaValue = 1
        window.isOpaque = true
        window.backgroundColor = .black
        order(above: previous)
        if let preparedScene {
            self.preparedScene = nil
            installScene(preparedScene)
        } else {
            if let player { playVideo(player) }
            gif?.play()
            finishReadiness(.ready)
        }
    }

    private func drawTransitionFrame() {
        guard transitionStillView != nil, let scene, scene.view.isPaused
        else { return }
        scene.view.draw()
    }
    func setSceneRenderResolution(_ resolution: SceneRenderResolution) {
        sceneRenderResolution = resolution
        scene?.setRenderResolution(resolution)
    }
    private var sceneFrameRate: Int {
        profile == .original ? sceneFPS : min(sceneFPS, Int(profile.fps))
    }
    private var settings: RendererSettings {
        RendererSettings(
            profile: profile, sceneFPS: sceneFPS, sceneRenderResolution: sceneRenderResolution)
    }
    /// Takes new user settings without replacing the renderer. A playing renderer
    /// applies them at once. A paused picture stays and only the latest choice is
    /// remembered. Without a picture there is nothing to keep, and the next load
    /// uses the new values.
    func changeSettings(_ value: RendererSettings) {
        guard !stopped, wallpaper.supportsRetainedDesktop else { return }
        if wallpaper.kind != .scene {
            // Only the profile concerns the other formats.
            sceneFPS = value.sceneFPS
            sceneRenderResolution = value.sceneRenderResolution
        }
        pendingSettings = value == settings ? nil : value
        if !paused || (scene == nil && !hasRetainedMedia) { applyPendingSettings() }
    }
    private func applyPendingSettings() {
        guard let value = pendingSettings else { return }
        pendingSettings = nil
        let changedProfile = value.profile != profile
        profile = value.profile
        sceneFPS = value.sceneFPS
        sceneRenderResolution = value.sceneRenderResolution
        (scene as? WSSStaticPlayer)?.setDesktopSettings(
            maxDimension: profile.maxDimension, fps: sceneFrameRate,
            resolution: sceneRenderResolution)
        guard changedProfile else { return }
        imagePixelLimit = min(profile.maxDimension, displayPixels)
        gif?.configure(maxPixel: imagePixelLimit, fps: profile.fps)
        updateImage()
    }
    /// A changed resolution or scale changes the size a picture or GIF is decoded
    /// at. A paused picture stays; resume decodes for the latest size.
    private func updateDisplayPixels() {
        let pixels = Self.pixels(screen)
        guard pixels != displayPixels else { return }
        displayPixels = pixels
        imagePixelLimit = min(profile.maxDimension, pixels)
        gif?.configure(maxPixel: imagePixelLimit, fps: profile.fps)
        if !paused { updateImage() }
    }
    /// A running video whose file was prepared for another profile.
    var needsVideoCopy: Bool {
        wallpaper.kind == .video && !stopped && !paused && mediaProfile != profile
    }
    /// Continues with the current file after the other copy could not be used.
    func keepVideoCopy() { mediaProfile = profile }
    /// Drops a player that is still being prepared behind the shown one.
    func abandonVideoReplacement(resume: Bool = true) { discardReplacement?(resume) }
    /// Switches a running video to another copy inside the same window. The old
    /// player continues until the layer behind it is ready for display, then holds
    /// its frame while the new player seeks to exactly that position. A pause,
    /// release, stop or newer replacement on the way discards the new player.
    func replaceVideo(with url: URL, for quality: QualityProfile) async throws {
        guard !stopped, !paused, quality == profile else { throw CancellationError() }
        guard url != mediaURL, let old = player, let view = window.contentView as? VideoView
        else {
            mediaURL = url
            mediaProfile = quality
            return
        }
        abandonVideoReplacement()
        let next = AVQueuePlayer()
        next.isMuted = true
        next.preventsDisplaySleepDuringVideoPlayback = false
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 1
        let nextLooper = AVPlayerLooper(player: next, templateItem: item)
        let layer = view.addReplacement(next)
        let id = UUID()
        replacementID = id
        discardReplacement = { [weak self, weak view] resume in
            guard let self else { return }
            replacementID = nil
            discardReplacement = nil
            view?.finishReplacement(adopt: false)
            nextLooper.disableLooping()
            next.removeAllItems()
            if resume, !stopped, !paused, player === old, old.rate == 0 {
                healthTimer?.invalidate()
                playVideo(old)
            }
        }
        defer { if replacementID == id { abandonVideoReplacement() } }
        func verify() throws {
            try Task.checkCancellation()
            guard !stopped, !paused, quality == profile, player === old, replacementID == id
            else { throw CancellationError() }
        }
        func wait(until ready: () -> Bool) async throws {
            for _ in 0..<1000 {
                try verify()
                if ready() { return }
                if nextLooper.status == .failed || next.currentItem?.status == .failed { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            throw RuntimeDiagnostic.videoRecoveryFailed
        }
        try await wait { next.currentItem?.status == .readyToPlay }
        await next.seek(to: old.currentTime(), toleranceBefore: .zero, toleranceAfter: .zero)
        try await wait { layer.isReadyForDisplay }
        healthTimer?.invalidate()
        healthTimer = nil
        old.pause()
        await next.seek(to: old.currentTime(), toleranceBefore: .zero, toleranceAfter: .zero)
        // A finished seek does not report its picture; allow a few refreshes.
        try await Task.sleep(for: .milliseconds(50))
        try verify()
        replacementID = nil
        discardReplacement = nil
        view.finishReplacement(adopt: true)
        observation = nil
        looper?.disableLooping()
        old.removeAllItems()
        player = next
        looper = nextLooper
        observeLooper(nextLooper)
        mediaURL = url
        mediaProfile = quality
        health = VideoHealth()
        playVideo(next)
    }
    private func observeLooper(_ looper: AVPlayerLooper) {
        observation = looper.observe(\.status, options: [.new]) { [weak self] looper, _ in
            if looper.status == .failed { Task { @MainActor in self?.checkVideoHealth() } }
        }
    }
    private func installScene(_ prepared: PreparedScenePlayback, initiallyFrozen: Bool = false) {
        let fps = sceneFrameRate
        let onFirstFramePresented: (@MainActor () -> Void)?
        if onReadiness != nil || transitionStill != nil {
            onFirstFramePresented = { [weak self] in
                guard let self else { return }
                self.transitionStillView?.removeFromSuperview()
                self.transitionStillView = nil
                self.finishReadiness(.ready)
            }
        } else {
            onFirstFramePresented = nil
        }
        let player = prepared.makePlayer(
            size: window.frame.size, scale: displayScale,
            maxDimension: profile.maxDimension, fps: fps, resolution: sceneRenderResolution,
            offset: sceneTime, desktopPlayback: true,
            onDiagnostic: { [weak self] diagnostic in self?.report(diagnostic) },
            onFirstFramePresented: onFirstFramePresented,
            onError: { [weak self] error in self?.report(.failure(error)) })
        if measuresPerformance { player.startMeasuring() }
        scene = player
        if let transitionStill, let player = player as? WSSStaticPlayer {
            let container = NSView(frame: NSRect(origin: .zero, size: window.frame.size))
            let stillView = imageView(transitionStill, scaling: .scaleAxesIndependently)
            transitionStillView = stillView
            container.addSubview(stillView)
            player.view.autoresizingMask = [.width, .height]
            container.addSubview(player.view)
            window.contentView = container
            player.playFromStill()
            Task { @MainActor [weak self] in self?.drawTransitionFrame() }
        } else {
            window.contentView = player.view
            if initiallyFrozen, let native = player as? WSSStaticPlayer {
                native.setDesktopSurfaceAvailable(surfaceAvailable)
                native.pauseDesktop()
            } else {
                player.play()
            }
        }
    }
    private func loadWeb() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        let view = WKWebView(
            frame: NSRect(origin: .zero, size: window.frame.size), configuration: configuration)
        view.navigationDelegate = self
        web = view
        window.contentView = view
        view.loadFileURL(
            wallpaper.url,
            allowingReadAccessTo: URL(fileURLWithPath: wallpaper.root, isDirectory: true))
    }
    private func playVideo(_ player: AVQueuePlayer) {
        player.play()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkVideoHealth() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        healthTimer = timer
    }

    func checkVideoHealth() {
        guard !paused, !stopped, let player else { return }
        let failed =
            player.status == .failed || player.currentItem?.status == .failed
            || looper?.status == .failed
        switch health.inspect(
            position: player.currentTime().seconds,
            item: player.currentItem.map(ObjectIdentifier.init), failed: failed)
        {
        case .none: break
        case .resume:
            onEvent?(.videoResuming)
            player.playImmediately(atRate: 1)
        case .rebuild:
            onEvent?(.decoderRebuilding)
            releaseResources()
            load()
        case .failed:
            report(.videoRecoveryFailed)
        }
    }
    private func releaseResources() {
        abandonVideoReplacement(resume: false)
        transitionStill = nil
        transitionStillView = nil
        transitionPrepared = false
        preparingTransition = false
        navigationFinished = false
        healthTimer?.invalidate()
        healthTimer = nil
        if let time = player?.currentTime(), time.isNumeric { resumeTime = time }
        cancelImageDecode()
        player?.pause()
        observation = nil
        looper?.disableLooping()
        looper = nil
        (window.contentView as? VideoView)?.video.player = nil
        player?.removeAllItems()
        player = nil
        if let gif { runtimeTasks.track(gif.stop()) }
        gif = nil
        if let scene {
            sceneTime = scene.elapsed
            scene.stop()
        }
        scene = nil
        preparedScene = nil
        web?.navigationDelegate = nil
        web?.stopLoading()
        web?.removeFromSuperview()
        web = nil
        window.contentView = nil
        window.orderOut(nil)
        // Nothing is shown any more, so a remembered choice takes effect now.
        applyPendingSettings()
    }
    private(set) var globalPauseReasons: Set<PauseReason> = []
    private(set) var displayPauseReasons: Set<PauseReason> = []
    var effectivePauseReason: PauseReason? {
        PauseReason.allCases.first {
            globalPauseReasons.contains($0) || displayPauseReasons.contains($0)
        }
    }
    private var surfaceAvailable = true

    func applyPauseReasons(_ reasons: Set<PauseReason>, surfaceAvailable: Bool) {
        let before = effectivePauseReason
        globalPauseReasons = reasons
        let recovered = !self.surfaceAvailable && surfaceAvailable
        self.surfaceAvailable = surfaceAvailable
        let effective = globalPauseReasons.union(displayPauseReasons)
        setPaused(!effective.isEmpty, retainingScene: Self.canRetainScene(for: effective))
        if let player = scene as? WSSStaticPlayer {
            player.setDesktopSurfaceAvailable(surfaceAvailable)
            if recovered { player.requestDesktopRecovery() }
        }
        if before != effectivePauseReason { performanceSceneChanged?() }
    }

    func setDisplayPauseReasons(_ reasons: Set<PauseReason>) {
        displayPauseReasons = reasons
        applyPauseReasons(globalPauseReasons, surfaceAvailable: surfaceAvailable)
        performanceSceneChanged?()
    }

    static func canRetainScene(for reasons: Set<PauseReason>) -> Bool {
        reasons.isSubset(of: [.manual, .sleep, .session])
    }

    func hideDesktopSlot() { window.orderOut(nil) }

    func showDesktopSlot() {
        if !stopped, window.contentView != nil { window.orderBack(nil) }
    }

    func updateScreen(_ screen: NSScreen) {
        self.screen = screen
        if window.frame != screen.frame { window.setFrame(screen.frame, display: true) }
        (scene as? WSSStaticPlayer)?.desktopGeometryChanged()
        updateDisplayPixels()
        gif?.refresh()
    }

    func startDesktopSlot(
        offset: Double, reasons: Set<PauseReason>, surfaceAvailable: Bool, restoring: Bool = false
    ) {
        sceneTime = offset
        globalPauseReasons = reasons
        self.surfaceAvailable = surfaceAvailable
        if !reasons.isEmpty, let preparedScene {
            self.preparedScene = nil
            installScene(preparedScene, initiallyFrozen: true)
            window.orderBack(nil)
            if restoring {
                (scene as? WSSStaticPlayer)?.requestInitialDesktopStill()
            } else {
                (scene as? WSSStaticPlayer)?.requestDesktopRecovery()
            }
        } else if !reasons.isEmpty {
            load()
            if !stopped, window.contentView != nil { window.orderBack(nil) }
        } else {
            setPaused(false)
        }
    }

    // The only occlusion observer lasts until stop. A transition draws only while
    // its still view is installed.
    @objc private func desktopOcclusionChanged() {
        occlusionNotificationCount += 1
        (scene as? WSSStaticPlayer)?.desktopVisibilityChanged()
        if window.occlusionState.contains(.visible) { drawTransitionFrame() }
    }

    // A playing GIF converts its frames into the colour space of its display.
    @objc private func desktopColorsChanged() { gif?.refresh() }

    var hasFrozenScene: Bool { (scene as? WSSStaticPlayer)?.desktopFrozen == true }

    var hasFrozenDesktop: Bool {
        hasFrozenScene
            || (paused && hasRetainedMedia)
    }

    private var hasRetainedMedia: Bool {
        player != nil || gif != nil || (wallpaper.kind == .image && window.contentView != nil)
    }

    func setPaused(_ value: Bool, retainingScene: Bool = false) {
        guard !stopped else { return }
        if transitionPrepared && !value { return }
        if paused == value {
            if value {
                preparedScene = nil
                if hasFrozenDesktop, !retainingScene {
                    releaseResources()
                    finishReadiness(.cancelled)
                }
            }
            return
        }
        paused = value
        health = VideoHealth()
        if !value {
            applyPendingSettings()
            updateImage()
        }
        if value {
            if retainingScene, let player = scene as? WSSStaticPlayer,
                player.rendererStatus != .failed, player.rendererStatus != .stopped
            {
                player.pauseDesktop()
            } else if retainingScene, hasRetainedMedia {
                // A newer picture waits for resume; a first one is still needed.
                if (window.contentView as? NSImageView)?.image != nil { cancelImageDecode() }
                player?.pause()
                healthTimer?.invalidate()
                healthTimer = nil
                gif?.pause()
            } else {
                releaseResources()
                finishReadiness(.cancelled)
            }
        } else if let scene {
            scene.play()
        } else if let player {
            playVideo(player)
        } else if let gif {
            gif.play()
        } else if !hasRetainedMedia {
            load()
        }
    }
    func stopAndDrainForMaintenance() async {
        stop()
        await runtimeTasks.cancelAndDrain()
    }
    func stop() {
        NotificationCenter.default.removeObserver(self)
        stopped = true
        paused = true
        releaseResources()
        onReplacementFailure = nil
        onError = nil
        onEvent = nil
        onDiagnostic = nil
        window.close()
        finishReadiness(.cancelled)
    }
    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        let url = navigationAction.request.url
        let allowed =
            url?.isFileURL == true
            && url!.standardizedFileURL.resolvingSymlinksInPath().path.hasPrefix(
                URL(fileURLWithPath: wallpaper.root).standardizedFileURL.resolvingSymlinksInPath()
                    .path + "/")
        decisionHandler(
            navigationAction.navigationType != .linkActivated && allowed ? .allow : .cancel)
    }
    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        if (error as NSError).code != NSURLErrorCancelled {
            report(.capturing(error))
        }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView === web { navigationFinished = true }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        // Only a replacement fails on this; a shown page keeps what it has.
        if preparingTransition, (error as NSError).code != NSURLErrorCancelled {
            report(.capturing(error))
        }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        report(.webStopped)
    }
}
