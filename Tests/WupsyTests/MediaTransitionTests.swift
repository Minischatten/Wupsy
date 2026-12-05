import AVFoundation
import AppKit
import Combine
import XCTest

@testable import Wupsy

/// The shown wallpaper stays until its replacement of any kind is ready, and a
/// requested change survives temporary interruptions. All displays are simulated.
/// Readiness is what the renderer reports; it is no proof of a picture on glass.
@MainActor final class MediaTransitionTests: XCTestCase {
    private var store: LibraryBackupTests!
    private var scenes: WSSNativeSceneTests!
    private var videos: PausedSettingsChangeTests.Fixture!
    private var screen: SimulatedScreen!
    private var screens: [NSScreen] = []
    private var built: [Renderer] = []
    private var libraries: [Library] = []
    private var playlists: [WallpaperPlaylist] = []
    private var clock: TestScheduler!
    /// Runs once, when the next renderer is ready and before it is adopted.
    private var onReady: (@MainActor (Renderer) -> Void)?
    private var allDisplayDefault = false

    override func setUp() async throws {
        try XCTSkipIf(NSScreen.main == nil, "Desktop display required")
        store = LibraryBackupTests()
        scenes = WSSNativeSceneTests()
        videos = try PausedSettingsChangeTests.Fixture()
        try store.setUpWithError()
        try scenes.setUpWithError()
        store.defaults.set(false, forKey: "conserve")
        store.defaults.set(false, forKey: "pauseOnBattery")
        screen = SimulatedScreen()
        screens = [screen]
        built = []
        onReady = nil
        clock = TestScheduler()
    }
    override func tearDown() async throws {
        for playlist in playlists { playlist.shutdown() }
        for library in libraries {
            library.stop()
            await library.finishVideoPreparations()
        }
        playlists = []
        libraries = []
        videos?.cleanUp()
        try? scenes.tearDownWithError()
        try? store.tearDownWithError()
    }

    private enum Medium: String, CaseIterable { case image, scene, video, gif, web }
    private enum Interruption: String, CaseIterable {
        case manual, displaySleep, systemSleep, displayLoss, resize
    }

    // MARK: Matrix

    func testEveryTransitionKeepsTheShownWallpaperUntilTheNewOneIsReady() async throws {
        var shown: [Medium: Wallpaper] = [:]
        var requested: [Medium: Wallpaper] = [:]
        for medium in Medium.allCases {
            shown[medium] = try await item(medium, "old")
            requested[medium] = try await item(medium, "new")
        }
        let library = try makeLibrary(Array(shown.values) + Array(requested.values))
        for old in Medium.allCases {
            for new in Medium.allCases {
                let label = "\(old) → \(new)"
                try await accepted(library.apply(try XCTUnwrap(shown[old])), label)
                let previous = try XCTUnwrap(library.renderers.first, label)
                var checked = false
                onReady = { candidate in
                    checked = true
                    XCTAssertFalse(previous.stopped, label)
                    XCTAssertTrue(previous.window.isVisible, label)
                    XCTAssertTrue(library.renderers.first === previous, label)
                    XCTAssertEqual(library.active?.id, shown[old]?.id, label)
                    self.assertReadyButNotPlaying(candidate, new, label)
                }
                let request = library.apply(try XCTUnwrap(requested[new]))
                XCTAssertFalse(previous.stopped, label)
                try await accepted(request, label)
                XCTAssertTrue(checked, label)
                XCTAssertEqual(library.active?.id, requested[new]?.id, label)
                XCTAssertTrue(previous.stopped, label)
                XCTAssertEqual(live.count, 1, label)
                let renderer = try XCTUnwrap(library.renderers.first, label)
                XCTAssertTrue(renderer.window.isVisible, label)
                XCTAssertTrue(renderer.window.isOpaque, label)
                XCTAssertEqual(renderer.window.contentView?.alphaValue, 1, label)
                if new == .video {
                    try await wait("plays " + label) { (renderer.player?.rate ?? 0) > 0 }
                }
                XCTAssertNil(library.message, label)
            }
        }
        XCTAssertEqual(exportFolders(), [])
    }

    private func assertReadyButNotPlaying(_ renderer: Renderer, _ medium: Medium, _ label: String) {
        switch medium {
        case .image, .scene:
            XCTAssertNotNil((renderer.window.contentView as? NSImageView)?.image, label)
        case .video:
            XCTAssertEqual(renderer.player?.rate, 0, label)
            XCTAssertLessThan(renderer.player?.currentTime().seconds ?? 9, 0.05, label)
            XCTAssertEqual(
                (renderer.window.contentView as? VideoView)?.video.isReadyForDisplay, true, label)
        case .gif:
            XCTAssertEqual(renderer.gif?.lastFrame, 0, label)
            XCTAssertNotNil(renderer.gif?.view.image, label)
        case .web:
            XCTAssertNotNil(renderer.web, label)
        }
    }

    // MARK: Failures

    func testAFailingReplacementKeepsTheShownWallpaperWithoutRetrying() async throws {
        let old = try await item(.scene, "kept")
        let broken: [(String, Wallpaper)] = [
            ("video", try file("broken.mp4", "not a video", .video)),
            ("gif", try file("broken.gif", "not a gif", .web)),
            ("image", try file("broken.png", "not a picture", .image)),
            ("missing page", missing("gone/index.html", .web)),
            ("endless page", try page("endless", "<script>for(;;){}</script>")),
        ]
        let library = try makeLibrary([old] + broken.map(\.1), limit: .seconds(2))
        try await accepted(library.apply(old), "old")
        let renderer = try XCTUnwrap(library.renderers.first)
        for (label, item) in broken {
            library.message = nil
            let count = built.count
            guard case .failed = await library.apply(item).outcome else {
                XCTFail(label)
                continue
            }
            XCTAssertNotNil(library.message ?? library.importFailureReport?.heading, label)
            library.importFailureReport = nil
            try await settle()
            XCTAssertLessThanOrEqual(built.count, count + 1, label)
            XCTAssertTrue(library.renderers.first === renderer, label)
            XCTAssertFalse(renderer.stopped, label)
            XCTAssertEqual(library.active?.id, old.id, label)
            XCTAssertFalse(library.preparing, label)
            XCTAssertEqual(live.count, 1, label)
        }
        XCTAssertEqual(exportFolders(), [])
    }

    func testPagesThatShowNothingOrStartLateAreNotTreatedAsBroken() async throws {
        let old = try await item(.image, "before")
        let pages = [
            try page("black", "<body style='background:#000'></body>"),
            try page("white", "<body style='background:#fff'></body>"),
            try page("transparent", ""),
            try page(
                "late",
                "<script>setTimeout(()=>document.body.style.background='red',1500)</script>"),
            try page(
                "frames",
                "<canvas></canvas><script>function f(){requestAnimationFrame(f)};f()</script>"),
            try page(
                "slow", "<script>const e=Date.now()+700;while(Date.now()<e){}</script>done"),
        ]
        let library = try makeLibrary([old] + pages)
        for item in pages {
            try await accepted(library.apply(old), item.title)
            try await accepted(library.apply(item), item.title)
            XCTAssertEqual(library.active?.id, item.id)
            XCTAssertEqual(live.count, 1)
        }
    }

    // MARK: Interruptions

    func testAChosenWallpaperSurvivesEveryInterruption() async throws {
        let old = try await item(.scene, "shown")
        var requested: [Medium: Wallpaper] = [:]
        for medium in Medium.allCases { requested[medium] = try await item(medium, "wanted") }
        for medium in Medium.allCases {
            for interruption in Interruption.allCases {
                let label = "\(medium) during \(interruption)"
                screen.resize(640, 360, scale: 1)
                screens = [screen]
                built = []
                let item = try XCTUnwrap(requested[medium])
                let library = try makeLibrary([old, item])
                try await accepted(library.apply(old), label)
                let request = library.apply(item)
                begin(interruption, library)
                if interruption != .resize {
                    try await settle()
                    XCTAssertEqual(library.active?.id, old.id, label)
                    XCTAssertFalse(live.contains { $0.wallpaper.id == item.id }, label)
                    if interruption != .displayLoss {
                        XCTAssertEqual(live.map(\.wallpaper.id), [old.id], label)
                        XCTAssertTrue(live.first?.window.isVisible == true, label)
                    }
                    end(interruption, library)
                }
                try await accepted(request, label)
                XCTAssertFalse(request.interrupted, label)
                XCTAssertEqual(library.active?.id, item.id, label)
                try await settle()
                XCTAssertEqual(live.map(\.wallpaper.id), [item.id], label)
                library.stop()
                await library.finishVideoPreparations()
            }
        }
        XCTAssertEqual(exportFolders(), [])
    }

    func testAChoiceMadeDuringAPauseWaitsAndOnlyTheNewestIsShown() async throws {
        let items = [
            try await item(.image, "a"), try await item(.scene, "b"), try await item(.gif, "c"),
        ]
        let library = try makeLibrary(items)
        try await accepted(library.apply(items[0]), "a")
        library.screenSleep()
        let first = library.apply(items[1])
        let second = library.apply(items[2])
        try await settle()
        guard case .superseded = await first.outcome else { return XCTFail("replaced") }
        XCTAssertEqual(built.count, 1, "nothing is prepared during a pause")
        library.screenWake()
        library.finishWakeTransition()
        try await accepted(second, "c")
        XCTAssertEqual(built.map(\.wallpaper.id), [items[0].id, items[2].id])
    }

    func testStopAndDeletionDiscardAWaitingChoice() async throws {
        let old = try await item(.image, "old")
        let wanted = try await item(.gif, "wanted")
        for stop in [true, false] {
            let library = try makeLibrary([old, wanted])
            built = []
            try await accepted(library.apply(old), "old")
            library.screenSleep()
            let request = library.apply(wanted)
            if stop { library.stop() } else { library.remove(wanted) }
            guard case .superseded = await request.outcome else { return XCTFail("discarded") }
            library.screenWake()
            library.finishWakeTransition()
            try await settle()
            XCTAssertEqual(built.count, 1)
            XCTAssertEqual(library.active?.id, stop ? nil : old.id)
            XCTAssertEqual(live.count, stop ? 0 : 1)
            library.stop()
        }
    }

    // MARK: Cancelling and replacing

    func testCancellingBeforeOrAfterReadinessShowsNothingLater() async throws {
        let old = try await item(.scene, "old")
        for medium in [Medium.video, .gif, .web] {
            for ready in [false, true] {
                let label = "\(medium) ready \(ready)"
                let wanted = try await item(medium, "wanted\(ready)")
                let library = try makeLibrary([old, wanted])
                built = []
                try await accepted(library.apply(old), label)
                let renderer = try XCTUnwrap(library.renderers.first)
                var request: WallpaperApplyRequest?
                if ready { onReady = { _ in request?.cancel?() } }
                request = library.apply(wanted)
                if !ready { request?.cancel?() }
                guard case .superseded = await request!.outcome else {
                    XCTFail(label)
                    continue
                }
                try await settle()
                XCTAssertTrue(library.renderers.first === renderer, label)
                XCTAssertEqual(library.active?.id, old.id, label)
                XCTAssertEqual(live.count, 1, label)
                XCTAssertFalse(library.preparing, label)
                library.stop()
                await library.finishVideoPreparations()
            }
        }
        XCTAssertEqual(exportFolders(), [])
    }

    func testRapidChoicesAdoptOnlyTheLastOne() async throws {
        let old = try await item(.scene, "old")
        let wanted = [
            try await item(.video, "1"), try await item(.gif, "2"), try await item(.web, "3"),
            try await item(.video, "4"), try await item(.image, "5"),
        ]
        let library = try makeLibrary([old] + wanted)
        try await accepted(library.apply(old), "old")
        var requests: [WallpaperApplyRequest] = []
        for item in wanted {
            requests.append(library.apply(item))
            try await Task.sleep(for: .milliseconds(15))
        }
        try await accepted(requests[4], "last")
        for request in requests.dropLast() {
            if case .failed(let error) = await request.outcome { XCTFail("\(error)") }
        }
        await library.finishVideoPreparations()
        try await settle()
        XCTAssertEqual(library.active?.id, wanted[4].id)
        XCTAssertEqual(live.map(\.wallpaper.id), [wanted[4].id])
        XCTAssertEqual(exportFolders(), [])
    }

    func testStopDuringVideoPreparationRemovesEverything() async throws {
        let old = try await item(.scene, "old")
        let wanted = try await item(.video, "long")
        let library = try makeLibrary([old, wanted])
        // Only a limited profile needs its own copy.
        library.profile = .eco
        try await accepted(library.apply(old), "old")
        let request = library.apply(wanted)
        try await wait("exporting") { !self.exportFolders().isEmpty }
        XCTAssertEqual(live.map(\.wallpaper.id), [old.id], "no player during the export")
        library.stop()
        guard case .superseded = await request.outcome else { return XCTFail("stopped") }
        let ended = await library.finishVideoPreparations()
        XCTAssertTrue(ended)
        try await settle()
        XCTAssertNil(library.active)
        XCTAssertEqual(live.count, 0)
        XCTAssertEqual(exportFolders(), [])
    }

    func testQuittingDuringVideoPreparationLeavesNoTemporaryFiles() async throws {
        let old = try await item(.scene, "old")
        let wanted = try await item(.video, "quit")
        let library = try makeLibrary([old, wanted])
        // Only a limited profile needs its own copy.
        library.profile = .eco
        try await accepted(library.apply(old), "old")
        let request = library.apply(wanted)
        try await wait("exporting") { !self.exportFolders().isEmpty }
        library.prepareToQuit()
        let ended = await library.finishVideoPreparations()
        XCTAssertTrue(ended)
        guard case .superseded = await request.outcome else { return XCTFail("quit") }
        XCTAssertEqual(live.count, 0)
        XCTAssertEqual(exportFolders(), [])
        XCTAssertEqual(store.defaults.string(forKey: "activeWallpaper"), old.id.uuidString)
    }

    func testCacheClearingWaitsAndMaintenanceDrainsARunningPreparation() async throws {
        let old = try await item(.scene, "old")
        let wanted = try await item(.video, "maintenance")
        let library = try makeLibrary([old, wanted])
        library.profile = .eco
        try await accepted(library.apply(old), "old")
        let request = library.apply(wanted)
        try await wait("exporting") { !self.exportFolders().isEmpty }
        library.clearCache()
        XCTAssertNotNil(library.message, "the cache is not cleared under a running preparation")
        XCTAssertFalse(exportFolders().isEmpty)
        // The path of a restore: everything is ended and awaited.
        await library.stopAndDrainForMaintenance()
        guard case .superseded = await request.outcome else { return XCTFail("drained") }
        XCTAssertEqual(live.count, 0)
        XCTAssertEqual(exportFolders(), [])
    }

    func testCriticalMemoryPressureReleasesTheCandidateAndKeepsTheChoice() async throws {
        let old = try await item(.scene, "old")
        let wanted = try await item(.video, "pressure")
        let library = try makeLibrary([old, wanted])
        // Only a limited profile needs its own copy.
        library.profile = .eco
        try await accepted(library.apply(old), "old")
        let request = library.apply(wanted)
        try await wait("exporting") { !self.exportFolders().isEmpty }
        library.handleCriticalMemoryPressure()
        await library.finishVideoPreparations(limit: .seconds(3))
        try await settle()
        XCTAssertEqual(exportFolders(), [])
        XCTAssertFalse(live.contains { $0.wallpaper.id == wanted.id })
        XCTAssertEqual(library.active?.id, old.id)
        XCTAssertNotNil(request)
        library.stop()
        guard case .superseded = await request.outcome else { return XCTFail("discarded") }
    }

    // MARK: Settings

    func testProfileChangesDuringVideoPreparationRepeatItWithTheLatestProfile() async throws {
        let old = try await item(.scene, "old")
        let wanted = try await item(.video, "profile")
        let library = try makeLibrary([old, wanted])
        library.profile = .eco
        try await accepted(library.apply(old), "old")
        let request = library.apply(wanted)
        try await wait("exporting") { !self.exportFolders().isEmpty }
        for value: QualityProfile in [.balanced, .eco, .balanced, .eco] {
            library.profile = value
            try await Task.sleep(for: .milliseconds(20))
        }
        library.sceneFPS = 24
        library.sceneRenderResolution = .standard
        XCTAssertEqual(library.active?.id, old.id)
        try await accepted(request, "wanted")
        let renderer = try XCTUnwrap(library.renderers.first)
        XCTAssertEqual(renderer.profile, .eco)
        XCTAssertTrue(library.usingOptimizedVideo)
        await library.finishVideoPreparations()
        XCTAssertEqual(live.map(\.wallpaper.id), [wanted.id])
        XCTAssertEqual(built.filter { $0.wallpaper.id == wanted.id }.count, 1)
        XCTAssertEqual(exportFolders(), [])
    }

    func testSettingsChangedDuringASceneTransitionReachTheAdoptedRenderer() async throws {
        let old = try await item(.image, "old")
        let wanted = try await item(.scene, "settings")
        let library = try makeLibrary([old, wanted])
        try await accepted(library.apply(old), "old")
        onReady = { _ in
            library.profile = .eco
            library.sceneFPS = 24
        }
        try await accepted(library.apply(wanted), "wanted")
        let renderer = try XCTUnwrap(library.renderers.first)
        XCTAssertEqual(renderer.profile, .eco)
        XCTAssertNil(renderer.pendingSettings)
    }

    // MARK: Two displays

    func testTwoDisplaysAdoptTogetherOrNotAtAll() async throws {
        let second = SimulatedScreen()
        second.simulatedNumber = 902
        second.simulatedFrame = NSRect(x: 640, y: 0, width: 640, height: 360)
        screens = [screen, second]
        let old = try await item(.scene, "old")
        let video = try await item(.video, "both")
        let web = try await item(.web, "both")
        let library = try makeLibrary([old, video, web])
        library.allDisplays = true
        try await accepted(library.apply(old), "old")
        for item in [video, web] {
            let previous = library.renderers
            XCTAssertEqual(previous.count, 2)
            var ready = 0
            func check(_: Renderer) {
                ready += 1
                XCTAssertTrue(previous.allSatisfy { !$0.stopped && $0.window.isVisible })
                if ready == 1 { onReady = check }
            }
            onReady = check
            try await accepted(library.apply(item), item.title)
            XCTAssertEqual(ready, 2)
            XCTAssertEqual(live.map(\.wallpaper.id), [item.id, item.id])
            XCTAssertTrue(previous.allSatisfy(\.stopped))
        }
        // The second candidate fails: neither display changes.
        let previous = library.renderers
        var request: WallpaperApplyRequest?
        onReady = { [unowned self] _ in onReady = { _ in request?.cancel?() } }
        request = library.apply(video)
        guard case .superseded = await request!.outcome else { return XCTFail("cancelled") }
        XCTAssertTrue(zip(previous, library.renderers).allSatisfy { $0 === $1 })
        XCTAssertEqual(live.count, 2)
        // A display that disappears during preparation: the choice is repeated.
        onReady = { [unowned self] _ in
            screens = [screen]
            library.displaysChanged()
        }
        try await accepted(library.apply(video), "after unplugging")
        try await settle()
        XCTAssertEqual(live.map(\.wallpaper.id), [video.id])
    }

    // MARK: Playlist

    func testCancellingOrEndingAPlaylistDuringAVideoEntryKeepsTheShownWallpaper() async throws {
        let shown = try await item(.scene, "shown")
        let entry = try await item(.video, "entry")
        let next = try await item(.video, "next")
        let library = try makeLibrary([shown, entry, next])
        let playlist = WallpaperPlaylist(
            library: library, storage: store.root.appendingPathComponent("list.json"),
            defaults: store.defaults, scheduler: clock, restoreOnLaunch: false)
        playlists.append(playlist)
        let id = try playlist.createPlaylist(name: "videos")
        for item in [entry, next] { try playlist.add(item.id, to: id) }
        try playlist.setInterval(900, for: id)
        // Only a limited profile needs its own copy.
        library.profile = .eco
        try await accepted(library.apply(shown), "shown")
        let renderer = try XCTUnwrap(library.renderers.first)
        playlist.activatePlaylist(id: id)
        try await wait("exporting") { !self.exportFolders().isEmpty }
        XCTAssertEqual(clock.count, 0, "no interval before the first entry is shown")
        playlist.deactivatePlaylist(id: id)
        await library.finishVideoPreparations()
        try await settle()
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertNil(playlist.activePlaylistID)
        XCTAssertEqual(live.count, 1)
        // Now run it and end it while the second entry is prepared.
        playlist.activatePlaylist(id: id)
        try await wait("active") { playlist.activePlaylistID == id && !library.preparing }
        XCTAssertEqual(library.active?.id, entry.id)
        let first = try XCTUnwrap(library.renderers.first)
        clock.advance(900)
        try await wait("next") { !self.exportFolders().isEmpty }
        XCTAssertEqual(playlist.pendingWallpaperID, next.id)
        XCTAssertFalse(first.stopped)
        XCTAssertGreaterThan(first.player?.rate ?? 0, 0, "the shown video keeps playing")
        XCTAssertEqual(clock.count, 0)
        playlist.deactivatePlaylist(id: id)
        await library.finishVideoPreparations()
        clock.advance(100_000)
        try await settle()
        XCTAssertTrue(library.renderers.first === first)
        XCTAssertEqual(library.active?.id, entry.id)
        XCTAssertEqual(live.count, 1)
        XCTAssertEqual(exportFolders(), [])
        // Stopping is different: nothing stays.
        playlist.activatePlaylist(id: id)
        try await wait("again") { playlist.activePlaylistID == id && !library.preparing }
        library.stop()
        XCTAssertNil(playlist.activePlaylistID)
        XCTAssertEqual(live.count, 0)
    }

    // MARK: Support

    @MainActor private final class TestScheduler: PlaylistScheduling {
        var now: TimeInterval = 0
        private var alarms: [UUID: (TimeInterval, @MainActor () -> Void)] = [:]
        var count: Int { alarms.count }
        func schedule(after seconds: TimeInterval, _ action: @escaping @MainActor () -> Void)
            -> AnyCancellable
        {
            let id = UUID()
            alarms[id] = (now + seconds, action)
            return AnyCancellable { [weak self] in self?.alarms.removeValue(forKey: id) }
        }
        func advance(_ seconds: TimeInterval) {
            now += seconds
            for (id, alarm) in alarms where alarm.0 <= now {
                alarms.removeValue(forKey: id)
                alarm.1()
            }
        }
    }

    private var live: [Renderer] { built.filter { !$0.stopped } }
    private var videoCache: URL { store.root.appendingPathComponent("Video cache") }
    private func exportFolders() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: videoCache.path)) ?? [])
            .filter { $0.hasSuffix(".exporting") }
    }
    private func makeLibrary(_ items: [Wallpaper], limit: Duration = .seconds(20)) throws
        -> Library
    {
        try store.save(items)
        let library = Library(
            maintenance: MaintenanceCoordinator(), storage: store.storage,
            defaults: store.defaults, restoreOnLaunch: false,
            targetScreens: { [unowned self] in screens },
            rendererStart: { [unowned self] renderer, _ in
                built.append(renderer)
                let action = onReady
                onReady = nil
                action?(renderer)
                renderer.setPaused(false)
            },
            makeVideoOptimizer: { [directory = videoCache] in
                VideoOptimizer(directory: directory)
            },
            readinessLimit: limit)
        libraries.append(library)
        return library
    }
    private func file(_ name: String, _ text: String, _ kind: WallpaperKind) throws -> Wallpaper {
        let url = try store.file(name, bytes: Data(text.utf8))
        return Wallpaper(
            title: name, path: url.path, root: url.deletingLastPathComponent().path, kind: kind)
    }
    private func missing(_ name: String, _ kind: WallpaperKind) -> Wallpaper {
        let url = store.root.appendingPathComponent(name)
        return Wallpaper(
            title: name, path: url.path, root: url.deletingLastPathComponent().path, kind: kind)
    }
    private func page(_ name: String, _ body: String) throws -> Wallpaper {
        var item = try file(name + "/index.html", "<html>\(body)</html>", .web)
        item.title = name
        return item
    }
    private func item(_ medium: Medium, _ tag: String) async throws -> Wallpaper {
        let name = "\(medium)-\(tag)"
        switch medium {
        case .image:
            let url = try store.file(
                name + ".png",
                bytes: PausedSettingsChangeTests.Fixture.picture(width: 64, height: 36))
            return try WallpaperImporter.resolve(url)
        case .scene:
            return try WallpaperImporter.resolve(
                scenes.fixture(scenes.document(clouds: true), name: name))
        case .video:
            // 48 FPS needs an own copy in Eco and Balanced.
            let source = try await videos.video(frames: 480, fps: 48)
            return try WallpaperImporter.resolve(
                store.file(name + ".mp4", bytes: Data(contentsOf: source.url)))
        case .gif:
            let source = try videos.gif()
            return try WallpaperImporter.resolve(
                store.file(name + ".gif", bytes: Data(contentsOf: source.url)))
        case .web:
            return try page(name, "<body style='background:#246'>\(name)</body>")
        }
    }
    private func begin(_ interruption: Interruption, _ library: Library) {
        switch interruption {
        case .manual: library.manuallyPaused = true
        case .displaySleep: library.screenSleep()
        case .systemSleep: library.systemSleep()
        case .displayLoss:
            screens = []
            library.displaysChanged()
        case .resize:
            screen.resize(800, 450, scale: 1)
            library.displaysChanged()
        }
    }
    private func end(_ interruption: Interruption, _ library: Library) {
        switch interruption {
        case .manual: library.manuallyPaused = false
        case .displaySleep:
            library.screenWake()
            library.finishWakeTransition()
        case .systemSleep:
            library.systemWake()
            library.finishWakeTransition()
        case .displayLoss:
            screens = [screen]
            library.displaysChanged()
        case .resize: break
        }
    }
    private func accepted(_ request: WallpaperApplyRequest, _ label: String) async throws {
        let outcome = await request.outcome
        guard case .accepted = outcome else {
            throw ImportFailure.message("\(label): \(outcome)")
        }
    }
    private func settle() async throws { try await Task.sleep(for: .milliseconds(300)) }
    private func wait(
        _ label: String, file: StaticString = #filePath, line: UInt = #line,
        until condition: () -> Bool
    ) async throws {
        for _ in 0..<1000 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), label, file: file, line: line)
    }
}
