import AppKit
import Combine
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import WebKit
import XCTest

@testable import Wupsy

/// A display whose values a test can change. It does not touch the real displays.
final class SimulatedScreen: NSScreen {
    nonisolated(unsafe) var simulatedFrame = NSRect(x: 0, y: 0, width: 640, height: 360)
    nonisolated(unsafe) var simulatedScale: CGFloat = 1
    nonisolated(unsafe) var simulatedNumber: UInt32 = 901
    override var frame: NSRect { simulatedFrame }
    override var visibleFrame: NSRect { simulatedFrame }
    override var backingScaleFactor: CGFloat { simulatedScale }
    override var colorSpace: NSColorSpace? { .sRGB }
    override var localizedName: String { "Simulated" }
    override var deviceDescription: [NSDeviceDescriptionKey: Any] {
        [NSDeviceDescriptionKey("NSScreenNumber"): NSNumber(value: simulatedNumber)]
    }
    func resize(_ width: CGFloat, _ height: CGFloat, scale: CGFloat) {
        simulatedFrame = NSRect(x: 0, y: 0, width: width, height: height)
        simulatedScale = scale
    }
}

@MainActor private final class ManualScheduler: PlaylistScheduling {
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

/// Display changes, display loss, repeated display messages and the playlist
/// across temporary interruptions, settings changes and cancelled activations. All
/// displays are simulated.
@MainActor final class DisplayStabilityTests: XCTestCase {
    private var store: LibraryBackupTests!
    private var scenes: WSSNativeSceneTests!
    private var screen: SimulatedScreen!
    private var screens: [NSScreen] = []
    private var built: [Renderer] = []
    private var libraries: [Library] = []
    private var playlists: [WallpaperPlaylist] = []
    private var clock: ManualScheduler!
    /// Runs once, when the next renderer has been prepared and is about to start.
    private var onStart: (@MainActor () -> Void)?

    override func setUp() async throws {
        try XCTSkipIf(NSScreen.main == nil, "Desktop display required")
        store = LibraryBackupTests()
        scenes = WSSNativeSceneTests()
        try store.setUpWithError()
        try scenes.setUpWithError()
        store.defaults.set(false, forKey: "conserve")
        store.defaults.set(false, forKey: "pauseOnBattery")
        screen = SimulatedScreen()
        screens = [screen]
        built = []
        onStart = nil
        clock = ManualScheduler()
    }
    override func tearDown() async throws {
        for playlist in playlists { playlist.shutdown() }
        for library in libraries { library.stop() }
        playlists = []
        libraries = []
        try? scenes.tearDownWithError()
        try? store.tearDownWithError()
    }

    // MARK: HTML wallpapers without a display

    func testWebWallpaperWaitsWithoutDisplayAndReturnsOnTheSameOrAnotherDisplay() async throws {
        let item = try web("a")
        let library = try makeLibrary([item])
        try await accepted(library.apply(item))
        for number: UInt32 in [901, 902] {
            let previous = try XCTUnwrap(library.renderers.first)
            loseDisplays(library)
            try await wait("waiting") { !library.preparing }
            XCTAssertEqual(library.active?.id, item.id)
            XCTAssertTrue(library.renderers.isEmpty)
            XCTAssertTrue(previous.stopped)
            XCTAssertNil(library.message)
            XCTAssertEqual(
                store.defaults.string(forKey: "activeWallpaper"), item.id.uuidString)
            library.displaysChanged()
            library.updatePolicy()
            XCTAssertTrue(library.renderers.isEmpty)
            screen.simulatedNumber = number
            returnDisplays(library)
            try await wait("restored") { !library.renderers.isEmpty && !library.preparing }
            library.displaysChanged()
            XCTAssertEqual(library.renderers.count, 1)
            XCTAssertNotNil(library.renderers.first?.web)
            XCTAssertEqual(built.filter { !$0.stopped }.count, 1)
        }
    }

    func testWebWallpaperSurvivesWakingWithoutADisplay() async throws {
        let item = try web("a")
        let library = try makeLibrary([item])
        try await accepted(library.apply(item))
        library.systemSleep()
        library.screenSleep()
        loseDisplays(library)
        library.screenWake()
        library.systemWake()
        try await wait("waiting") { !library.preparing }
        XCTAssertEqual(library.active?.id, item.id)
        XCTAssertTrue(library.renderers.isEmpty)
        returnDisplays(library)
        try await wait("restored") { !library.renderers.isEmpty && !library.preparing }
        XCTAssertEqual(built.filter { !$0.stopped }.count, 1)
    }

    func testWebWallpaperStaysPausedWhenTheDisplayReturnsDuringAPause() async throws {
        let item = try web("a")
        let library = try makeLibrary([item])
        try await accepted(library.apply(item))
        loseDisplays(library)
        try await wait("waiting") { !library.preparing }
        library.manuallyPaused = true
        library.screenSleep()
        returnDisplays(library)
        try await settle()
        XCTAssertTrue(library.renderers.isEmpty)
        library.screenWake()
        try await settle()
        XCTAssertTrue(library.renderers.isEmpty)
        XCTAssertEqual(library.pauseReason, .manual)
        library.manuallyPaused = false
        try await wait("restored") { !library.renderers.isEmpty && !library.preparing }
        XCTAssertEqual(built.filter { !$0.stopped }.count, 1)
    }

    func testStopWhileWaitingForADisplayPreventsRestoration() async throws {
        let item = try web("a")
        let library = try makeLibrary([item])
        try await accepted(library.apply(item))
        loseDisplays(library)
        try await wait("waiting") { !library.preparing }
        library.stop()
        returnDisplays(library)
        try await settle()
        XCTAssertNil(library.active)
        XCTAssertTrue(library.renderers.isEmpty)
        XCTAssertNil(store.defaults.string(forKey: "activeWallpaper"))
    }

    func testExplicitApplyWithoutADisplayStillFails() async throws {
        let item = try web("a")
        let other = try web("b")
        let library = try makeLibrary([item, other])
        try await accepted(library.apply(item))
        loseDisplays(library)
        try await wait("waiting") { !library.preparing }
        guard case .failed = await library.apply(other).outcome else {
            return XCTFail("An explicit Apply without a display must fail")
        }
        // The accepted wallpaper is not given up for a change that failed.
        XCTAssertEqual(library.active?.id, item.id)
        XCTAssertNotNil(library.message)
        returnDisplays(library)
        try await wait("restored") { !library.renderers.isEmpty && !library.preparing }
        XCTAssertEqual(library.renderers.first?.wallpaper.id, item.id)
    }

    func testUnchangedDisplayMessagesDoNotRebuildAWebWallpaper() async throws {
        let item = try web("a")
        let library = try makeLibrary([item])
        try await accepted(library.apply(item))
        let renderer = try XCTUnwrap(library.renderers.first)
        XCTAssertNotNil(renderer.web)
        library.systemSleep()
        library.systemWake()
        for _ in 0..<4 {
            library.displaysChanged()
            try await settle()
        }
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertEqual(built.count, 1)
        XCTAssertNotNil(renderer.web)
        screen.resize(800, 450, scale: 1)
        library.displaysChanged()
        try await wait("rebuilt") { library.renderers.first.map { $0 !== renderer } == true }
        XCTAssertEqual(built.count, 2)
        XCTAssertEqual(built.filter { !$0.stopped }.count, 1)
    }

    // MARK: Picture and GIF size

    func testPictureIsDecodedAgainForANewResolutionOrScale() async throws {
        let item = try picture("large", width: 6000, height: 3375)
        let library = try makeLibrary([item])
        try await accepted(library.apply(item))
        let renderer = try XCTUnwrap(library.renderers.first)
        try await wait("first") { self.width(renderer) == 640 }
        // Larger, scale only, both, smaller.
        for (w, h, scale, expected) in [
            (1280.0, 720.0, 1.0, 1280), (1280, 720, 2, 2560), (1920, 1080, 2, 3840),
            (800, 450, 1, 800),
        ] as [(CGFloat, CGFloat, CGFloat, Int)] {
            let shown = image(renderer)
            screen.resize(w, h, scale: scale)
            library.displaysChanged()
            XCTAssertTrue(image(renderer) === shown, "the old picture stays until the new one")
            try await wait("\(expected)") { self.width(renderer) == expected }
            XCTAssertTrue(library.renderers.first === renderer)
            XCTAssertTrue(renderer.window.isVisible)
            XCTAssertEqual(renderer.window.frame.size, screen.frame.size)
        }
        // The same pixel size from other point and scale values decodes nothing.
        let shown = image(renderer)
        screen.resize(400, 225, scale: 2)
        library.displaysChanged()
        library.displaysChanged()
        try await settle()
        XCTAssertTrue(image(renderer) === shown)
    }

    func testQualityProfileLimitsTheNewPictureSize() async throws {
        let item = try picture("large", width: 6000, height: 3375)
        let library = try makeLibrary([item])
        library.profile = .eco
        try await accepted(library.apply(item))
        let renderer = try XCTUnwrap(library.renderers.first)
        try await wait("first") { self.width(renderer) == 640 }
        screen.resize(1920, 1080, scale: 2)
        library.displaysChanged()
        try await wait("eco") { self.width(renderer) == 1280 }
        library.profile = .balanced
        try await wait("balanced") { self.width(renderer) == 2560 }
        let shown = image(renderer)
        screen.resize(2048, 1152, scale: 2)
        library.displaysChanged()
        try await settle()
        XCTAssertTrue(image(renderer) === shown, "the profile limit is already reached")
    }

    func testSizeChangesDuringAPauseApplyOnlyTheLastOneOnResume() async throws {
        let item = try picture("large", width: 6000, height: 3375)
        let library = try makeLibrary([item])
        try await accepted(library.apply(item))
        let renderer = try XCTUnwrap(library.renderers.first)
        try await wait("first") { self.width(renderer) == 640 }
        library.manuallyPaused = true
        let frozen = image(renderer)
        for (w, scale) in [(1280.0, 1.0), (1920, 2), (960, 1)] as [(CGFloat, CGFloat)] {
            screen.resize(w, w * 9 / 16, scale: scale)
            library.displaysChanged()
        }
        try await settle()
        XCTAssertTrue(image(renderer) === frozen)
        XCTAssertEqual(renderer.window.frame.width, 960)
        library.manuallyPaused = false
        try await wait("last") { self.width(renderer) == 960 }
        XCTAssertTrue(library.renderers.first === renderer)
    }

    func testRapidChangesAndStopOrSwitchDiscardLateDecodes() async throws {
        let item = try picture("large", width: 6000, height: 3375)
        let other = try picture("small", width: 64, height: 36)
        let library = try makeLibrary([item, other])
        try await accepted(library.apply(item))
        let renderer = try XCTUnwrap(library.renderers.first)
        try await wait("first") { self.width(renderer) == 640 }
        for w: CGFloat in [3000, 2500, 2000, 1500, 1111] {
            screen.resize(w, w / 2, scale: 1)
            library.displaysChanged()
        }
        try await wait("last") { self.width(renderer) == 1111 }
        try await settle()
        XCTAssertEqual(width(renderer), 1111)
        screen.resize(3000, 1500, scale: 1)
        library.displaysChanged()
        let request = library.apply(other)
        try await accepted(request)
        try await settle()
        XCTAssertTrue(renderer.stopped)
        XCTAssertFalse(renderer.hasLiveResources)
        let next = try XCTUnwrap(library.renderers.first)
        XCTAssertEqual(width(next), 64)
        screen.resize(2000, 1000, scale: 1)
        library.displaysChanged()
        library.stop()
        try await settle()
        XCTAssertFalse(next.hasLiveResources)
    }

    func testGIFIsDecodedAgainAndKeepsItsFrame() async throws {
        let item = try gif("moving", width: 2000, height: 1126, delay: 30)
        let library = try makeLibrary([item])
        try await accepted(library.apply(item))
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(renderer.gif)
        try await wait("first") { self.width(renderer) == 640 }
        screen.resize(1280, 720, scale: 1)
        library.displaysChanged()
        try await wait("playing") { self.width(renderer) == 1280 }
        XCTAssertTrue(renderer.gif === player)
        library.manuallyPaused = true
        try await settle()
        let frozen = image(renderer)
        let (frame, position, end) = (player.lastFrame, player.position, player.frameEnd)
        screen.resize(1920, 1080, scale: 2)
        library.displaysChanged()
        screen.resize(320, 180, scale: 2)
        library.displaysChanged()
        try await settle()
        XCTAssertTrue(image(renderer) === frozen)
        XCTAssertFalse(player.isDecoding)
        XCTAssertFalse(player.hasPreparedFrame)
        library.manuallyPaused = false
        XCTAssertEqual(player.lastFrame, frame)
        XCTAssertEqual(player.position, position)
        XCTAssertEqual(player.frameEnd, end)
        try await wait("resumed") { self.width(renderer) == 640 }
        XCTAssertTrue(renderer.gif === player)
        XCTAssertTrue(library.renderers.first === renderer)
    }

    // MARK: Display messages during changes

    func testUnchangedDisplayMessageKeepsAManualSwitch() async throws {
        let a = try picture("a")
        let b = try picture("b")
        let library = try makeLibrary([a, b])
        try await accepted(library.apply(a))
        let request = library.apply(b)
        XCTAssertTrue(library.preparing)
        library.displaysChanged()
        library.displaysChanged()
        try await accepted(request)
        XCTAssertEqual(library.active?.id, b.id)
        XCTAssertEqual(built.filter { !$0.stopped }.count, 1)
    }

    func testRealDisplayChangePreparesAManualSwitchAgain() async throws {
        let a = try picture("a")
        let b = try picture("b")
        let library = try makeLibrary([a, b])
        try await accepted(library.apply(a))
        let request = library.apply(b)
        screen.resize(800, 450, scale: 1)
        library.displaysChanged()
        try await accepted(request)
        XCTAssertFalse(request.interrupted)
        XCTAssertEqual(library.active?.id, b.id)
        XCTAssertEqual(library.renderers.first?.window.frame.width, 800)
        XCTAssertEqual(built.filter { !$0.stopped }.count, 1)
    }

    func testUnchangedDisplayMessagesDoNotRestartTheFirstPreparation() async throws {
        let scene = try WallpaperImporter.resolve(scenes.fixture(name: "Static"))
        let resources = try await ScenePlayback.prepare(for: scene)
        var waiting: [CheckedContinuation<PreparedScenePlayback, Error>] = []
        let library = try makeLibrary(
            [scene],
            prepare: { _ in try await withCheckedThrowingContinuation { waiting.append($0) } })
        let request = library.apply(scene)
        try await wait("preparing") { waiting.count == 1 }
        for _ in 0..<3 { library.displaysChanged() }
        try await settle()
        XCTAssertEqual(waiting.count, 1)
        for continuation in waiting { continuation.resume(returning: resources) }
        waiting = []
        try await accepted(request)
        XCTAssertEqual(built.count, 1)
    }

    func testUnchangedMessagesDuringWakeStabilizationKeepTheRenderer() async throws {
        let item = try picture("a")
        let library = try makeLibrary([item])
        try await accepted(library.apply(item))
        let renderer = try XCTUnwrap(library.renderers.first)
        library.systemSleep()
        library.screenSleep()
        library.screenWake()
        library.systemWake()
        for _ in 0..<5 { library.displaysChanged() }
        XCTAssertTrue(renderer.paused)
        library.finishWakeTransition()
        XCTAssertFalse(renderer.paused)
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertEqual(built.count, 1)
    }

    // MARK: Playlist across interruptions

    func testPlaylistKeepsThePendingEntryThroughEachInterruption() async throws {
        for interruption in Interruption.allCases {
            let (library, playlist, items) = try await rotatingPlaylist(interruption.rawValue)
            built = []
            clock.advance(900)
            XCTAssertTrue(library.preparing, interruption.rawValue)
            begin(interruption, library)
            try await settle()
            XCTAssertNotNil(playlist.activePlaylistID, interruption.rawValue)
            if interruption != .resize {
                XCTAssertEqual(playlist.pendingWallpaperID, items[1].id, interruption.rawValue)
                XCTAssertEqual(library.active?.id, items[0].id, interruption.rawValue)
                clock.advance(100_000)
                try await settle()
                XCTAssertEqual(library.active?.id, items[0].id, interruption.rawValue)
                end(interruption, library)
            }
            try await wait("rotated \(interruption)") {
                playlist.pendingWallpaperID == nil && library.active?.id == items[1].id
            }
            try await settle()
            XCTAssertEqual(playlist.state.playback?.currentWallpaperID, items[1].id)
            XCTAssertEqual(playlist.state.playback?.enabled, true)
            XCTAssertNil(playlist.error, interruption.rawValue)
            XCTAssertEqual(built.filter { !$0.stopped }.count, 1, interruption.rawValue)
            XCTAssertEqual(clock.count, 1, interruption.rawValue)
            playlist.deactivatePlaylist(id: try XCTUnwrap(playlist.activePlaylistID))
            library.stop()
        }
    }

    func testRepeatedAndOverlappingInterruptionsRotateOnce() async throws {
        let (library, playlist, items) = try await rotatingPlaylist("repeated")
        clock.advance(900)
        library.manuallyPaused = true
        library.screenSleep()
        try await settle()
        library.manuallyPaused = false
        try await settle()
        XCTAssertEqual(playlist.pendingWallpaperID, items[1].id)
        XCTAssertEqual(library.active?.id, items[0].id)
        library.screenWake()
        library.finishWakeTransition()
        // Interrupt the repeated preparation again.
        for _ in 0..<100_000 where !library.preparing { await Task.yield() }
        XCTAssertTrue(library.preparing, "preparing again")
        library.manuallyPaused = true
        try await settle()
        XCTAssertEqual(playlist.pendingWallpaperID, items[1].id)
        built = []
        library.manuallyPaused = false
        try await wait("rotated") { library.active?.id == items[1].id && !library.preparing }
        try await settle()
        XCTAssertEqual(built.count, 1)
        XCTAssertEqual(playlist.state.playback?.currentWallpaperID, items[1].id)
        XCTAssertEqual(clock.count, 1)
    }

    func testRemainingTimeIsKeptWhileNoDisplayIsAvailable() async throws {
        let (library, playlist, items) = try await rotatingPlaylist("remaining")
        clock.advance(600)
        loseDisplays(library)
        XCTAssertTrue(playlist.suspended)
        clock.advance(100_000)
        try await settle()
        XCTAssertNil(playlist.pendingWallpaperID)
        XCTAssertNotNil(playlist.activePlaylistID)
        returnDisplays(library)
        try await wait("back") { !playlist.suspended }
        clock.advance(299)
        XCTAssertNil(playlist.pendingWallpaperID)
        clock.advance(1)
        try await wait("rotated") { library.active?.id == items[1].id }
    }

    func testWebPlaylistEntryWaitsForTheReturningDisplay() async throws {
        let items = [try web("a"), try web("b")]
        let (library, playlist, _) = try await rotatingPlaylist("web", items: items)
        clock.advance(900)
        loseDisplays(library)
        try await settle()
        XCTAssertEqual(playlist.pendingWallpaperID, items[1].id)
        XCTAssertNotNil(playlist.activePlaylistID)
        built = []
        returnDisplays(library)
        try await wait("rotated") {
            playlist.state.playback?.currentWallpaperID == items[1].id
                && playlist.pendingWallpaperID == nil
        }
        XCTAssertEqual(library.active?.id, items[1].id)
        // The lost web wallpaper is loaded again before it is replaced.
        XCTAssertEqual(built.map(\.wallpaper.id), [items[0].id, items[1].id])
        XCTAssertEqual(built.filter { !$0.stopped }.count, 1)
        XCTAssertNil(playlist.error)
    }

    func testExplicitActionsEndAnInterruptedRotation() async throws {
        for action in ["stop", "deactivate", "manualApply", "otherPlaylist"] {
            let (library, playlist, items) = try await rotatingPlaylist(action)
            let id = try XCTUnwrap(playlist.activePlaylistID)
            let other = try playlist.createPlaylist(name: "other " + action)
            try playlist.add(items[1].id, to: other)
            try playlist.add(items[0].id, to: other)
            clock.advance(900)
            library.manuallyPaused = true
            try await settle()
            XCTAssertEqual(playlist.pendingWallpaperID, items[1].id)
            switch action {
            case "stop": library.stop()
            case "deactivate": playlist.deactivatePlaylist(id: id)
            case "manualApply": try await accepted(library.apply(items[0]))
            default:
                playlist.activatePlaylist(id: other)
                try await wait("other") { playlist.activePlaylistID == other }
            }
            library.manuallyPaused = false
            try await settle()
            XCTAssertNotEqual(playlist.activePlaylistID, id, action)
            XCTAssertNil(playlist.pendingWallpaperID, action)
            if action == "stop" { XCTAssertNil(library.active) }
            if action == "manualApply" { XCTAssertEqual(library.active?.id, items[0].id) }
            if action == "otherPlaylist" { XCTAssertEqual(library.active?.id, items[1].id) }
            if action != "otherPlaylist" { XCTAssertEqual(clock.count, 0, action) }
            playlist.shutdown()
            library.stop()
        }
    }

    func testABrokenEntryStillEndsTheRotationWithoutRetries() async throws {
        let (library, playlist, items) = try await rotatingPlaylist("broken")
        try Data("not a picture".utf8).write(to: items[1].url)
        clock.advance(900)
        library.manuallyPaused = true
        try await settle()
        built = []
        library.manuallyPaused = false
        try await wait("halted") { playlist.activePlaylistID == nil }
        let attempts = built.count
        clock.advance(100_000)
        try await settle()
        XCTAssertEqual(built.count, attempts)
        XCTAssertLessThanOrEqual(attempts, 1)
        XCTAssertNotNil(playlist.error)
        XCTAssertEqual(clock.count, 0)
    }

    // MARK: Settings changes during a playlist change

    func testSettingsChangesDuringAPlaylistTransitionKeepIt() async throws {
        for pair in Pair.allCases {
            for setting in Setting.allCases {
                for late in [false, true] {
                    let label = "\(pair) \(setting) late \(late)"
                    let (library, playlist, items) = try await rotatingPlaylist(
                        "\(pair)-\(setting)-\(late)", items: try entries(pair))
                    built = []
                    if late { onStart = { setting.change(library) } }
                    clock.advance(900)
                    XCTAssertTrue(library.preparing, label)
                    if !late { setting.change(library) }
                    try await wait(label) {
                        playlist.pendingWallpaperID == nil && !library.preparing
                    }
                    try await settle()
                    XCTAssertEqual(playlist.activePlaylistID != nil, true, label)
                    XCTAssertNil(playlist.error, label)
                    XCTAssertEqual(library.active?.id, items[1].id, label)
                    XCTAssertEqual(playlist.state.playback?.currentWallpaperID, items[1].id, label)
                    XCTAssertEqual(built.count, 1, "no restart \(label)")
                    XCTAssertEqual(clock.count, 1, label)
                    try assertCurrentSettings(library, label)
                    clock.advance(899)
                    XCTAssertNil(playlist.pendingWallpaperID, label)
                    playlist.shutdown()
                    library.stop()
                    resetSettings()
                }
            }
        }
    }

    func testRapidSettingsChangesUseTheLatestChoice() async throws {
        for returning in [false, true] {
            let (library, playlist, items) = try await rotatingPlaylist(
                "rapid\(returning)", items: try entries(.scenes))
            built = []
            let change: @MainActor () -> Void = {
                for index in 0..<12 {
                    library.profile = [.eco, .balanced, .original][index % 3]
                    library.sceneFPS = [24, 60, 30][index % 3]
                    library.sceneRenderResolution = index % 2 == 0 ? .standard : .hiDPI
                }
                if returning {
                    library.profile = .original
                    library.sceneFPS = 30
                    library.sceneRenderResolution = .hiDPI
                } else {
                    library.profile = .balanced
                    library.sceneFPS = 24
                    library.sceneRenderResolution = .standard
                }
            }
            clock.advance(900)
            change()
            onStart = change
            try await wait("rapid") { playlist.pendingWallpaperID == nil && !library.preparing }
            try await settle()
            XCTAssertEqual(library.active?.id, items[1].id)
            XCTAssertNotNil(playlist.activePlaylistID)
            XCTAssertEqual(built.count, 1)
            XCTAssertEqual(built.filter { !$0.stopped }.count, 1)
            try assertCurrentSettings(library, "returning \(returning)")
            playlist.shutdown()
            library.stop()
            resetSettings()
        }
    }

    func testSettingsChangesCombinedWithInterruptionsWaitAndUseTheLatestChoice() async throws {
        for interruption in Interruption.allCases {
            let label = interruption.rawValue
            let (library, playlist, items) = try await rotatingPlaylist(
                "combined-" + label, items: try entries(.scenes))
            clock.advance(900)
            library.profile = .eco
            begin(interruption, library)
            library.sceneFPS = 60
            library.profile = .balanced
            try await settle()
            if interruption != .resize {
                XCTAssertEqual(playlist.pendingWallpaperID, items[1].id, label)
                XCTAssertEqual(library.active?.id, items[0].id, label)
                library.profile = .original
                clock.advance(100_000)
                try await settle()
                XCTAssertEqual(library.active?.id, items[0].id, label)
                built = []
                end(interruption, library)
            }
            try await wait("rotated " + label) {
                playlist.pendingWallpaperID == nil && library.active?.id == items[1].id
                    && !library.preparing
            }
            try await settle()
            XCTAssertEqual(playlist.state.playback?.currentWallpaperID, items[1].id, label)
            XCTAssertNil(playlist.error, label)
            XCTAssertEqual(built.filter { !$0.stopped }.count, 1, label)
            XCTAssertEqual(clock.count, 1, label)
            try assertCurrentSettings(library, label)
            playlist.shutdown()
            library.stop()
            resetSettings()
        }
    }

    func testSettingsChangeWhileARendererCannotTakeItRepeatsTheEntry() async throws {
        let (library, playlist, items) = try await rotatingPlaylist(
            "failed-renderer", items: try entries(.images))
        let outgoing = try XCTUnwrap(library.renderers.first)
        try await wait("shown") { self.width(outgoing) > 0 }
        clock.advance(900)
        // Any reported failure; this is the one entry point a test can reach.
        outgoing.webViewWebContentProcessDidTerminate(WKWebView())
        XCTAssertFalse(outgoing.takesSettingsWhilePlaying)
        built = []
        library.profile = .eco
        try await wait("rotated") {
            playlist.pendingWallpaperID == nil && library.active?.id == items[1].id
                && !library.preparing
        }
        try await settle()
        XCTAssertEqual(playlist.state.playback?.currentWallpaperID, items[1].id)
        XCTAssertNil(playlist.error)
        XCTAssertEqual(built.filter { !$0.stopped }.count, 1)
        try assertCurrentSettings(library, "failed renderer")
    }

    func testSettingsChangeDuringAPendingWebEntryKeepsThePlaylist() async throws {
        let items = [try web("a"), try web("b")]
        let (library, playlist, _) = try await rotatingPlaylist("web-settings", items: items)
        clock.advance(900)
        library.profile = .eco
        try await wait("rotated") {
            playlist.pendingWallpaperID == nil && library.active?.id == items[1].id
        }
        XCTAssertNotNil(playlist.activePlaylistID)
        XCTAssertNil(playlist.error)
    }

    func testSettingsChangeWithoutAPendingEntryKeepsTheRemainingTime() async throws {
        let (library, playlist, _) = try await rotatingPlaylist(
            "idle", items: try entries(.scenes))
        clock.advance(600)
        for setting in Setting.allCases { setting.change(library) }
        try await settle()
        clock.advance(299)
        XCTAssertNil(playlist.pendingWallpaperID)
        clock.advance(1)
        XCTAssertNotNil(playlist.pendingWallpaperID)
    }

    func testExplicitActionsAfterASettingsChangeDuringATransition() async throws {
        for action in ["stop", "deactivate", "manualApply", "otherPlaylist", "shutdown"] {
            let (library, playlist, items) = try await rotatingPlaylist(
                "after-" + action, items: try entries(.images))
            let id = try XCTUnwrap(playlist.activePlaylistID)
            let other = try playlist.createPlaylist(name: "other " + action)
            try playlist.add(items[1].id, to: other)
            try playlist.add(items[0].id, to: other)
            clock.advance(900)
            library.profile = .eco
            switch action {
            case "stop": library.stop()
            case "deactivate": playlist.deactivatePlaylist(id: id)
            case "manualApply": try await accepted(library.apply(items[0]))
            case "shutdown": playlist.shutdown()
            default:
                playlist.activatePlaylist(id: other)
                try await wait("other") { playlist.activePlaylistID == other }
            }
            try await settle()
            XCTAssertNil(playlist.pendingWallpaperID, action)
            if action != "shutdown" { XCTAssertNotEqual(playlist.activePlaylistID, id, action) }
            if action == "stop" { XCTAssertNil(library.active) }
            if action == "manualApply" { XCTAssertEqual(library.active?.id, items[0].id) }
            if action == "otherPlaylist" { XCTAssertEqual(library.active?.id, items[1].id) }
            if action != "otherPlaylist" { XCTAssertEqual(clock.count, 0, action) }
            playlist.shutdown()
            library.stop()
            resetSettings()
        }
    }

    func testExplicitStopDuringAnInterruptedChangeAfterASettingsChange() async throws {
        for action in ["stop", "deactivate", "shutdown"] {
            let (library, playlist, items) = try await rotatingPlaylist(
                "waiting-" + action, items: try entries(.scenes))
            clock.advance(900)
            library.profile = .eco
            library.manuallyPaused = true
            library.sceneFPS = 60
            try await settle()
            XCTAssertEqual(playlist.pendingWallpaperID, items[1].id, action)
            built = []
            switch action {
            case "stop": library.stop()
            case "deactivate":
                playlist.deactivatePlaylist(id: try XCTUnwrap(playlist.activePlaylistID))
            default: playlist.shutdown()
            }
            library.manuallyPaused = false
            clock.advance(100_000)
            try await settle()
            XCTAssertNil(playlist.pendingWallpaperID, action)
            XCTAssertNotEqual(library.active?.id, items[1].id, action)
            XCTAssertEqual(built.filter { $0.wallpaper.id == items[1].id }.count, 0, action)
            XCTAssertEqual(clock.count, 0, action)
            playlist.shutdown()
            library.stop()
            resetSettings()
        }
    }

    func testABrokenEntryWithASettingsChangeEndsTheRotationOnce() async throws {
        let (library, playlist, items) = try await rotatingPlaylist("broken-settings")
        let handle = try FileHandle(forWritingTo: items[1].url)
        try handle.truncate(atOffset: 40)
        try handle.close()
        built = []
        clock.advance(900)
        library.profile = .eco
        try await wait("halted") { playlist.activePlaylistID == nil }
        clock.advance(100_000)
        try await settle()
        XCTAssertEqual(built.count, 0)
        XCTAssertNotNil(playlist.error)
        XCTAssertEqual(clock.count, 0)
        XCTAssertEqual(library.active?.id, items[0].id)
    }

    func testAManualSwitchSurvivesASettingsChange() async throws {
        let items = try entries(.scenes)
        let library = try makeLibrary(items)
        try await accepted(library.apply(items[0]))
        let request = library.apply(items[1])
        library.profile = .eco
        library.sceneFPS = 24
        try await accepted(request)
        XCTAssertEqual(library.active?.id, items[1].id)
        try assertCurrentSettings(library, "manual")
    }

    func testPlaylistEditingWhileAChangeIsPendingAndAfterwards() async throws {
        let (library, playlist, items) = try await rotatingPlaylist("editing")
        let id = try XCTUnwrap(playlist.activePlaylistID)
        XCTAssertTrue(playlist.canDelete(id) && playlist.canSetPlaybackMode(id))
        clock.advance(900)
        library.manuallyPaused = true
        try await settle()
        XCTAssertFalse(playlist.canDelete(id))
        XCTAssertFalse(playlist.canSetPlaybackMode(id))
        XCTAssertTrue(playlist.canEditDefinition(id))
        library.manuallyPaused = false
        try await wait("done") { playlist.pendingWallpaperID == nil }
        XCTAssertTrue(playlist.canDelete(id) && playlist.canSetPlaybackMode(id))
        clock.advance(900)
        library.manuallyPaused = true
        try await settle()
        playlist.deactivatePlaylist(id: id)
        XCTAssertTrue(playlist.canDelete(id) && playlist.canSetPlaybackMode(id))
        try playlist.setPlaybackMode(playlistID: id, mode: .shuffle)
        try playlist.deletePlaylist(id: id)
        XCTAssertNil(playlist.definition(id))
        XCTAssertEqual(items.count, 2)
    }

    // MARK: Cancelling a pending activation

    func testThePlaylistSwitchCancelsAPendingActivation() async throws {
        let (library, playlist, gate, shown, entries) = try await shownWithHeldPlaylist("switch")
        let id = try XCTUnwrap(playlist.definition(playlist.state.definitions[0].id)?.id)
        let renderer = try XCTUnwrap(library.renderers.first)
        let host = try await hosted(library, playlist, id)
        defer { host.window.close() }
        XCTAssertEqual(try host.toggle().isOn, false)
        XCTAssertTrue(try host.toggle().isEnabled)
        playlist.activatePlaylist(id: id)
        try await wait("held") { gate.waiting == 1 }
        try await settle()
        XCTAssertEqual(playlist.pendingActivationID, id)
        XCTAssertEqual(try host.toggle().isOn, true, "pending shows as switched on")
        XCTAssertTrue(try host.toggle().isEnabled, "pending can be switched off")
        try host.toggle().press()
        XCTAssertNil(playlist.pendingActivationID)
        XCTAssertNil(playlist.pendingWallpaperID)
        XCTAssertFalse(library.preparing)
        try await settle()
        XCTAssertEqual(try host.toggle().isOn, false)
        XCTAssertTrue(try host.toggle().isEnabled)
        gate.release()
        try await settle()
        XCTAssertNil(playlist.activePlaylistID)
        XCTAssertNil(playlist.error)
        XCTAssertEqual(library.active?.id, shown.id)
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertFalse(renderer.stopped)
        XCTAssertEqual(built.filter { !$0.stopped }.count, 1)
        XCTAssertEqual(clock.count, 0)
        XCTAssertEqual(store.defaults.string(forKey: "activeWallpaper"), shown.id.uuidString)
        XCTAssertTrue(playlist.canEditDefinition(id))
        XCTAssertTrue(playlist.canDelete(id))
        XCTAssertTrue(playlist.canSetPlaybackMode(id))
        try playlist.setInterval(60, for: id)
        try playlist.setPlaybackMode(playlistID: id, mode: .shuffle)
        try playlist.setPlaybackMode(playlistID: id, mode: .inOrder)
        gate.held = []
        try host.toggle().press()
        try await wait("activated") { playlist.activePlaylistID == id && !library.preparing }
        XCTAssertEqual(library.active?.id, entries[0].id)
        XCTAssertEqual(built.filter { !$0.stopped }.count, 1)
        XCTAssertEqual(clock.count, 1)
        try host.toggle().press()
        XCTAssertNil(playlist.activePlaylistID)
        XCTAssertEqual(clock.count, 0)
        XCTAssertEqual(library.active?.id, entries[0].id)
    }

    func testCancellingWithoutAShownWallpaperShowsNothingLater() async throws {
        let gate = Gate()
        let entries = try scenePair("nothing")
        gate.held = [entries[0].id]
        let library = try makeLibrary(entries, prepare: gate.prepare)
        let (playlist, id) = try playlist("nothing", library, entries)
        playlist.activatePlaylist(id: id)
        try await wait("held") { gate.waiting == 1 }
        playlist.deactivatePlaylist(id: id)
        gate.release()
        try await settle()
        assertNothingShown(library, playlist)
        XCTAssertNil(store.defaults.string(forKey: "activeWallpaper"))
    }

    func testRepeatedActivationAndCancellationLeavesOnlyTheLastDecision() async throws {
        let (library, playlist, gate, shown, entries) = try await shownWithHeldPlaylist("rapid")
        let id = playlist.state.definitions[0].id
        for _ in 0..<8 {
            playlist.activatePlaylist(id: id)
            playlist.deactivatePlaylist(id: id)
        }
        playlist.activatePlaylist(id: id)
        try await wait("held") { gate.waiting >= 1 }
        playlist.deactivatePlaylist(id: id)
        playlist.activatePlaylist(id: id)
        gate.held = []
        gate.release()
        try await wait("activated") { playlist.activePlaylistID == id && !library.preparing }
        try await settle()
        XCTAssertNotEqual(library.active?.id, shown.id)
        XCTAssertEqual(library.active?.id, entries[0].id)
        XCTAssertEqual(built.filter { !$0.stopped }.count, 1)
        XCTAssertEqual(clock.count, 1)
        XCTAssertNil(playlist.error)
    }

    func testCancellingASwitchToAnotherPlaylistKeepsThePreviousOne() async throws {
        let gate = Gate()
        let first = try scenePair("first")
        let second = try scenePair("second")
        let third = try scenePair("third")
        let library = try makeLibrary(first + second + third, prepare: gate.prepare)
        let (playlist, a) = try playlist("previous", library, first)
        let b = try playlist.createPlaylist(name: "b")
        for item in second { try playlist.add(item.id, to: b) }
        let c = try playlist.createPlaylist(name: "c")
        for item in third { try playlist.add(item.id, to: c) }
        playlist.activatePlaylist(id: a)
        try await wait("a") { playlist.activePlaylistID == a && !library.preparing }
        clock.advance(300)
        let renderer = try XCTUnwrap(library.renderers.first)
        gate.held = [second[0].id, third[0].id]
        playlist.activatePlaylist(id: b)
        try await wait("b held") { gate.waiting == 1 }
        playlist.activatePlaylist(id: c)
        try await wait("c held") { gate.waiting == 2 }
        XCTAssertEqual(playlist.pendingActivationID, c)
        playlist.deactivatePlaylist(id: c)
        gate.release()
        try await settle()
        XCTAssertEqual(playlist.activePlaylistID, a)
        XCTAssertNil(playlist.pendingActivationID)
        XCTAssertNil(playlist.pendingWallpaperID)
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertEqual(built.filter { !$0.stopped }.count, 1)
        XCTAssertEqual(clock.count, 1)
        XCTAssertTrue(playlist.canEditDefinition(b) && playlist.canDelete(c))
        clock.advance(599)
        XCTAssertNil(playlist.pendingWallpaperID, "the remaining time is kept")
        clock.advance(1)
        XCTAssertEqual(playlist.pendingWallpaperID, first[1].id)
        try await wait("rotated") { playlist.pendingWallpaperID == nil }
        // Another playlist can still be chosen while one is pending.
        gate.held = [second[0].id]
        playlist.activatePlaylist(id: b)
        try await wait("b again") { gate.waiting == 1 }
        XCTAssertTrue(playlist.canSwitch(c))
        playlist.activatePlaylist(id: c)
        gate.held = []
        gate.release()
        try await wait("c") { playlist.activePlaylistID == c && !library.preparing }
        try await settle()
        XCTAssertEqual(library.active?.id, third[0].id)
        XCTAssertEqual(built.filter { !$0.stopped }.count, 1)
        XCTAssertEqual(clock.count, 1)
    }

    func testSwitchingOffThePreviousPlaylistDuringAPendingSwitchEndsRotation() async throws {
        let gate = Gate()
        let first = try scenePair("first")
        let second = try scenePair("second")
        let library = try makeLibrary(first + second, prepare: gate.prepare)
        let (playlist, a) = try playlist("previous", library, first)
        let b = try playlist.createPlaylist(name: "b")
        for item in second { try playlist.add(item.id, to: b) }
        playlist.activatePlaylist(id: a)
        try await wait("a") { playlist.activePlaylistID == a && !library.preparing }
        gate.held = [second[0].id]
        playlist.activatePlaylist(id: b)
        try await wait("held") { gate.waiting == 1 }
        XCTAssertTrue(playlist.isSwitchedOn(a) && playlist.isSwitchedOn(b))
        XCTAssertTrue(playlist.canSwitch(a) && playlist.canSwitch(b))
        playlist.deactivatePlaylist(id: a)
        gate.release()
        try await settle()
        XCTAssertNil(playlist.activePlaylistID)
        XCTAssertNil(playlist.pendingActivationID)
        XCTAssertEqual(library.active?.id, first[0].id)
        XCTAssertEqual(built.filter { !$0.stopped }.count, 1)
        XCTAssertEqual(clock.count, 0)
    }

    func testEndingAnActivePlaylistDropsItsPendingEntry() async throws {
        for paused in [false, true] {
            let gate = Gate()
            let items = try scenePair("ending\(paused)")
            let library = try makeLibrary(items, prepare: gate.prepare)
            let (playlist, id) = try playlist("ending\(paused)", library, items)
            playlist.activatePlaylist(id: id)
            try await wait("active") { playlist.activePlaylistID == id && !library.preparing }
            let renderer = try XCTUnwrap(library.renderers.first)
            gate.held = [items[1].id]
            clock.advance(900)
            try await wait("held") { gate.waiting == 1 }
            if paused {
                library.manuallyPaused = true
                try await settle()
                XCTAssertTrue(playlist.waitingToResume)
            }
            XCTAssertTrue(playlist.isSwitchedOn(id) && playlist.canSwitch(id))
            playlist.deactivatePlaylist(id: id)
            XCTAssertEqual(library.manuallyPaused, paused)
            gate.held = []
            gate.release()
            library.manuallyPaused = false
            clock.advance(100_000)
            try await settle()
            XCTAssertNil(playlist.activePlaylistID)
            XCTAssertNil(playlist.pendingWallpaperID)
            XCTAssertEqual(library.active?.id, items[0].id)
            XCTAssertTrue(library.renderers.first === renderer)
            XCTAssertEqual(built.filter { !$0.stopped && $0.wallpaper.id == items[1].id }.count, 0)
            XCTAssertEqual(clock.count, 0)
            XCTAssertTrue(playlist.canDelete(id) && playlist.canSetPlaybackMode(id))
            library.stop()
            resetSettings()
        }
    }

    func testCancellingAnActivationDuringAnInterruption() async throws {
        for interruption in Interruption.allCases {
            let label = interruption.rawValue
            screen.resize(640, 360, scale: 1)
            screens = [screen]
            let (library, playlist, gate, shown, _) = try await shownWithHeldPlaylist(label)
            let id = playlist.state.definitions[0].id
            playlist.activatePlaylist(id: id)
            try await wait("held " + label) { gate.waiting == 1 }
            begin(interruption, library)
            library.profile = .eco
            library.sceneFPS = 24
            try await settle()
            let reason = library.pauseReason
            XCTAssertTrue(playlist.canSwitch(id), label)
            playlist.deactivatePlaylist(id: id)
            XCTAssertEqual(library.pauseReason, reason, label)
            gate.held = []
            gate.release()
            try await settle()
            if interruption != .resize { end(interruption, library) }
            clock.advance(100_000)
            try await wait("settled " + label) { !library.preparing }
            try await settle()
            XCTAssertNil(playlist.activePlaylistID, label)
            XCTAssertNil(playlist.pendingActivationID, label)
            XCTAssertNil(playlist.error, label)
            XCTAssertEqual(library.active?.id, shown.id, label)
            XCTAssertEqual(
                built.filter { !$0.stopped }.map(\.wallpaper.id), [shown.id], label)
            XCTAssertEqual(clock.count, 0, label)
            playlist.shutdown()
            library.stop()
            resetSettings()
        }
    }

    func testStopAndQuitDuringAPendingActivation() async throws {
        for quit in [false, true] {
            let (library, playlist, gate, _, _) = try await shownWithHeldPlaylist("stop\(quit)")
            let id = playlist.state.definitions[0].id
            playlist.activatePlaylist(id: id)
            try await wait("held") { gate.waiting == 1 }
            if quit { library.prepareToQuit() } else { library.stop() }
            gate.held = []
            gate.release()
            clock.advance(100_000)
            try await settle()
            assertNothingShown(library, playlist)
        }
    }

    func testCancellingAVideoActivationKeepsTheShownWallpaper() async throws {
        for paused in [false, true] {
            let shown = try picture("before\(paused)")
            let videos = [try await video("a\(paused)"), try await video("b\(paused)")]
            let others = [try await video("c\(paused)"), try await video("d\(paused)")]
            let library = try makeLibrary([shown] + videos + others)
            library.profile = .eco
            let (playlist, id) = try playlist("video\(paused)", library, videos)
            let other = try playlist.createPlaylist(name: "other\(paused)")
            for item in others { try playlist.add(item.id, to: other) }
            try await accepted(library.apply(shown))
            let kept = try XCTUnwrap(library.renderers.first)
            built = []
            playlist.activatePlaylist(id: id)
            try await wait("export") { !self.exportFolders().isEmpty }
            XCTAssertTrue(library.renderers.first === kept)
            XCTAssertTrue(kept.window.isVisible)
            // A second activation replaces the first; the cancel still returns to the start.
            playlist.activatePlaylist(id: other)
            if paused { library.manuallyPaused = true }
            playlist.deactivatePlaylist(id: other)
            XCTAssertEqual(library.manuallyPaused, paused)
            XCTAssertNil(playlist.pendingActivationID)
            if paused {
                try await settle()
                XCTAssertTrue(library.renderers.first === kept)
                library.manuallyPaused = false
            }
            XCTAssertFalse(library.preparing)
            let finished = await library.finishVideoPreparations(limit: .seconds(10))
            XCTAssertTrue(finished)
            try await settle()
            XCTAssertEqual(library.active?.id, shown.id)
            XCTAssertTrue(library.renderers.first === kept)
            XCTAssertFalse(kept.stopped)
            XCTAssertTrue(built.isEmpty)
            XCTAssertEqual(exportFolders(), [])
            XCTAssertNil(playlist.activePlaylistID)
            XCTAssertNil(playlist.error)
            XCTAssertEqual(clock.count, 0)
            playlist.shutdown()
            library.stop()
            resetSettings()
        }
    }

    func testCancellingAVideoSwitchKeepsThePreviousPlaylist() async throws {
        let pictures = [try picture("p-a"), try picture("p-b")]
        let videos = [try await video("v-a"), try await video("v-b")]
        let library = try makeLibrary(pictures + videos)
        library.profile = .eco
        let (playlist, a) = try playlist("pictures", library, pictures)
        let b = try playlist.createPlaylist(name: "videos")
        for item in videos { try playlist.add(item.id, to: b) }
        playlist.activatePlaylist(id: a)
        try await wait("a") { playlist.activePlaylistID == a && !library.preparing }
        clock.advance(300)
        let kept = try XCTUnwrap(library.renderers.first)
        built = []
        playlist.activatePlaylist(id: b)
        try await wait("export") { !self.exportFolders().isEmpty }
        XCTAssertTrue(library.renderers.first === kept)
        playlist.deactivatePlaylist(id: b)
        XCTAssertFalse(library.preparing)
        let finished = await library.finishVideoPreparations(limit: .seconds(10))
        XCTAssertTrue(finished)
        try await settle()
        XCTAssertEqual(playlist.activePlaylistID, a)
        XCTAssertEqual(library.active?.id, pictures[0].id)
        XCTAssertTrue(library.renderers.first === kept)
        XCTAssertTrue(built.isEmpty)
        XCTAssertEqual(exportFolders(), [])
        XCTAssertEqual(clock.count, 1)
        clock.advance(599)
        XCTAssertNil(playlist.pendingWallpaperID)
        clock.advance(1)
        XCTAssertEqual(playlist.pendingWallpaperID, pictures[1].id)
    }

    func testCancellingWhileAFailedActivationIsRepairedKeepsThePreviousOne() async throws {
        let gate = Gate()
        let scenesA = try scenePair("repair")
        let videos = [try await video("repair-a"), try await video("repair-b")]
        let library = try makeLibrary(scenesA + videos, prepare: gate.prepare)
        library.profile = .eco
        let (playlist, a) = try playlist("repair", library, scenesA)
        let b = try playlist.createPlaylist(name: "broken")
        for item in videos { try playlist.add(item.id, to: b) }
        playlist.activatePlaylist(id: a)
        try await wait("a") { playlist.activePlaylistID == a && !library.preparing }
        let handle = try FileHandle(forWritingTo: videos[0].url)
        try handle.truncate(atOffset: 40)
        try handle.close()
        let kept = try XCTUnwrap(library.renderers.first)
        built = []
        gate.held = [scenesA[0].id]
        playlist.activatePlaylist(id: b)
        try await wait("repairing") { playlist.recovering && gate.waiting == 1 }
        XCTAssertTrue(playlist.isSwitchedOn(b) && playlist.canSwitch(b))
        playlist.deactivatePlaylist(id: b)
        gate.held = []
        gate.release()
        try await wait("done") { !library.preparing }
        try await settle()
        XCTAssertEqual(playlist.activePlaylistID, a)
        XCTAssertNil(playlist.pendingActivationID)
        XCTAssertEqual(library.active?.id, scenesA[0].id)
        XCTAssertTrue(library.renderers.first === kept)
        XCTAssertTrue(built.allSatisfy(\.stopped))
        XCTAssertEqual(clock.count, 1)
    }

    func testCancellingTheRestoredActivationAfterLaunchEndsRotation() async throws {
        let gate = Gate()
        let items = try scenePair("launch")
        let library = try makeLibrary(items, prepare: gate.prepare)
        let (first, id) = try playlist("launch", library, items)
        first.activatePlaylist(id: id)
        try await wait("active") { first.activePlaylistID == id && !library.preparing }
        first.shutdown()
        library.prepareToQuit()
        built = []
        gate.held = [items[0].id]
        let relaunched = try makeLibrary(items, prepare: gate.prepare)
        let restored = WallpaperPlaylist(
            library: relaunched, storage: store.root.appendingPathComponent("launch.json"),
            defaults: store.defaults, scheduler: clock)
        playlists.append(restored)
        restored.restorePlaybackOnLaunch()
        try await wait("held") { gate.waiting == 1 }
        XCTAssertTrue(restored.isSwitchedOn(id) && restored.canSwitch(id))
        restored.deactivatePlaylist(id: id)
        gate.held = []
        gate.release()
        try await settle()
        assertNothingShown(relaunched, restored)
    }

    func testCancellingAVideoActivationAfterStopShowsNothing() async throws {
        let shown = try picture("stopped")
        let videos = [try await video("s-a"), try await video("s-b")]
        let library = try makeLibrary([shown] + videos)
        library.profile = .eco
        let (playlist, id) = try playlist("stopped", library, videos)
        try await accepted(library.apply(shown))
        library.stop()
        playlist.activatePlaylist(id: id)
        try await wait("export") { !self.exportFolders().isEmpty }
        playlist.deactivatePlaylist(id: id)
        let finished = await library.finishVideoPreparations(limit: .seconds(10))
        XCTAssertTrue(finished)
        try await settle()
        assertNothingShown(library, playlist)
        XCTAssertEqual(exportFolders(), [])
    }

    // MARK: Support

    @MainActor private final class Gate {
        var held: Set<UUID> = []
        private var continuations: [CheckedContinuation<Void, Never>] = []
        var waiting: Int { continuations.count }
        func release() {
            let pending = continuations
            continuations = []
            for continuation in pending { continuation.resume() }
        }
        func prepare(_ item: Wallpaper) async throws -> PreparedScenePlayback {
            if held.contains(item.id) {
                await withCheckedContinuation { continuations.append($0) }
            }
            return try await ScenePlayback.prepare(for: item)
        }
    }
    private func scenePair(_ tag: String) throws -> [Wallpaper] {
        try ["1", "2"].map {
            try WallpaperImporter.resolve(
                scenes.fixture(scenes.document(clouds: true), name: tag + $0))
        }
    }
    private func playlist(_ name: String, _ library: Library, _ items: [Wallpaper]) throws
        -> (WallpaperPlaylist, UUID)
    {
        let playlist = WallpaperPlaylist(
            library: library, storage: store.root.appendingPathComponent(name + ".json"),
            defaults: store.defaults, scheduler: clock, restoreOnLaunch: false)
        playlists.append(playlist)
        let id = try playlist.createPlaylist(name: name)
        for item in items { try playlist.add(item.id, to: id) }
        try playlist.setInterval(900, for: id)
        return (playlist, id)
    }
    /// A manually shown scene and a playlist whose first entry is held in preparation.
    private func shownWithHeldPlaylist(_ name: String) async throws
        -> (Library, WallpaperPlaylist, Gate, Wallpaper, [Wallpaper])
    {
        let gate = Gate()
        let entries = try scenePair(name)
        let shown = try WallpaperImporter.resolve(
            scenes.fixture(scenes.document(clouds: true), name: name + "shown"))
        let library = try makeLibrary([shown] + entries, prepare: gate.prepare)
        let (playlist, _) = try playlist(name, library, entries)
        built = []
        try await accepted(library.apply(shown))
        gate.held = [entries[0].id]
        return (library, playlist, gate, shown, entries)
    }
    private func assertNothingShown(
        _ library: Library, _ playlist: WallpaperPlaylist, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertNil(library.active, file: file, line: line)
        XCTAssertTrue(library.renderers.isEmpty, file: file, line: line)
        XCTAssertTrue(built.allSatisfy(\.stopped), file: file, line: line)
        XCTAssertNil(playlist.activePlaylistID, file: file, line: line)
        XCTAssertNil(playlist.pendingActivationID, file: file, line: line)
        XCTAssertNil(playlist.pendingWallpaperID, file: file, line: line)
        XCTAssertEqual(clock.count, 0, file: file, line: line)
    }
    private func video(_ name: String) async throws -> Wallpaper {
        let fixture = try PausedSettingsChangeTests.Fixture()
        defer { fixture.cleanUp() }
        let source = try await fixture.video(frames: 960, fps: 48)
        return try WallpaperImporter.resolve(
            store.file(name + ".mp4", bytes: Data(contentsOf: source.url)))
    }

    /// The real playlist page, driven through its switch.
    @MainActor private struct Host {
        struct Switch {
            let node: NSObject
            let isOn: Bool
            let isEnabled: Bool
            @MainActor func press() throws {
                let selector = NSSelectorFromString("accessibilityPerformPress")
                try XCTSkipIf(!node.responds(to: selector), "No press action")
                _ = node.perform(selector)
            }
        }
        let view: NSView
        let window: NSWindow
        private func value(_ object: NSObject, _ name: String) -> Any? {
            let selector = NSSelectorFromString(name)
            guard object.responds(to: selector) else { return nil }
            return object.perform(selector)?.takeUnretainedValue()
        }
        private func nodes(_ root: NSObject) -> [NSObject] {
            var seen = Set<ObjectIdentifier>()
            func walk(_ node: NSObject) -> [NSObject] {
                guard seen.insert(ObjectIdentifier(node)).inserted else { return [] }
                let children =
                    (value(node, "accessibilityChildren") as? [NSObject] ?? [])
                    + ((node as? NSView)?.subviews ?? [])
                return [node] + children.flatMap(walk)
            }
            return walk(root)
        }
        func toggle() throws -> Switch {
            view.layoutSubtreeIfNeeded()
            let all = nodes(view)
            let node = try XCTUnwrap(
                all.first {
                    value($0, "accessibilitySubrole") as? String
                        == NSAccessibility.Subrole.switch.rawValue
                },
                all.map {
                    "\(type(of: $0))|\(value($0, "accessibilityRole") ?? "")|\(value($0, "accessibilitySubrole") ?? "")|\(value($0, "accessibilityLabel") ?? "")"
                }.joined(separator: "\n"))
            let selector = NSSelectorFromString("isAccessibilityEnabled")
            typealias Method = @convention(c) (AnyObject, Selector) -> Bool
            let enabled = unsafeBitCast(node.method(for: selector), to: Method.self)(
                node, selector)
            return Switch(
                node: node,
                isOn: (value(node, "accessibilityValue") as? NSNumber)?.boolValue ?? false,
                isEnabled: enabled)
        }
    }
    private func hosted(_ library: Library, _ playlist: WallpaperPlaylist, _ id: UUID) async throws
        -> Host
    {
        _ = NSApplication.shared
        let view = NSHostingView(
            rootView: WallpaperPlaylistView(playlistID: id)
                .environmentObject(library).environmentObject(playlist)
                .frame(width: 900, height: 700)
                .environment(\.accessibilityEnabled, true))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        try await settle()
        return Host(view: view, window: window)
    }

    private enum Pair: CaseIterable { case images, scenes, imageToScene, sceneToImage }
    private enum Setting: CaseIterable {
        case profile, frameRate, resolution
        @MainActor func change(_ library: Library) {
            switch self {
            case .profile: library.profile = .eco
            case .frameRate: library.sceneFPS = 24
            case .resolution: library.sceneRenderResolution = .standard
            }
        }
    }
    private func entries(_ pair: Pair) throws -> [Wallpaper] {
        let tag = UUID().uuidString.prefix(8)
        func scene(_ animated: Bool) throws -> Wallpaper {
            try WallpaperImporter.resolve(
                scenes.fixture(
                    animated ? scenes.document(clouds: true) : nil,
                    name: "\(tag)-\(animated)"))
        }
        switch pair {
        case .images:
            return [
                try picture("\(tag)-a", width: 3000, height: 1688),
                try picture("\(tag)-b", width: 3000, height: 1688),
            ]
        case .scenes: return [try scene(true), try scene(false)]
        case .imageToScene: return [try picture("\(tag)-a"), try scene(true)]
        case .sceneToImage: return [try scene(true), try picture("\(tag)-b")]
        }
    }
    private func resetSettings() {
        for key in ["profile", "sceneFPS", SceneRenderResolution.preferenceKey] {
            store.defaults.removeObject(forKey: key)
        }
    }
    /// The shown renderer has the latest choice and nothing left to apply.
    private func assertCurrentSettings(_ library: Library, _ label: String) throws {
        let renderer = try XCTUnwrap(library.renderers.first, label)
        XCTAssertEqual(renderer.profile, library.profile, label)
        XCTAssertNil(renderer.pendingSettings, label)
        if let player = renderer.scene as? WSSStaticPlayer {
            XCTAssertEqual(
                player.view.preferredFramesPerSecond,
                library.profile == .original
                    ? library.sceneFPS : min(library.sceneFPS, Int(library.profile.fps)), label)
            XCTAssertEqual(
                player.view.drawableSize,
                library.sceneRenderResolution.drawableSize(
                    bounds: player.view.bounds.size,
                    backing: player.view.convertToBacking(player.view.bounds).size,
                    maxDimension: library.profile.maxDimension), label)
        }
    }

    private enum Interruption: String, CaseIterable {
        case manual, displaySleep, systemSleep, displayLoss, resize
    }
    private func begin(_ interruption: Interruption, _ library: Library) {
        switch interruption {
        case .manual: library.manuallyPaused = true
        case .displaySleep: library.screenSleep()
        case .systemSleep: library.systemSleep()
        case .displayLoss: loseDisplays(library)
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
        case .displayLoss: returnDisplays(library)
        case .resize: break
        }
    }
    private func rotatingPlaylist(_ name: String, items given: [Wallpaper]? = nil) async throws
        -> (Library, WallpaperPlaylist, [Wallpaper])
    {
        screen.resize(640, 360, scale: 1)
        screens = [screen]
        onStart = nil
        let items = try given ?? [picture(name + "-a"), picture(name + "-b")]
        let library = try makeLibrary(items)
        let playlist = WallpaperPlaylist(
            library: library, storage: store.root.appendingPathComponent(name + ".json"),
            defaults: store.defaults, scheduler: clock, restoreOnLaunch: false)
        playlists.append(playlist)
        let id = try playlist.createPlaylist(name: name)
        for item in items { try playlist.add(item.id, to: id) }
        try playlist.setInterval(900, for: id)
        playlist.activatePlaylist(id: id)
        try await wait("active") { playlist.activePlaylistID == id && !library.preparing }
        return (library, playlist, items)
    }
    private func makeLibrary(
        _ items: [Wallpaper],
        prepare: @escaping (Wallpaper) async throws -> PreparedScenePlayback = {
            try await ScenePlayback.prepare(for: $0)
        }
    ) throws -> Library {
        try store.save(items)
        let library = Library(
            maintenance: MaintenanceCoordinator(), storage: store.storage,
            defaults: store.defaults, restoreOnLaunch: false,
            targetScreens: { [unowned self] in screens },
            rendererStart: { [unowned self] renderer, _ in
                built.append(renderer)
                renderer.setPaused(false)
                let action = onStart
                onStart = nil
                action?()
            },
            scenePreparation: prepare,
            makeVideoOptimizer: { [directory = videoCache] in
                VideoOptimizer(directory: directory)
            })
        libraries.append(library)
        return library
    }
    private var videoCache: URL { store.root.appendingPathComponent("Video cache") }
    private func exportFolders() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: videoCache.path)) ?? [])
            .filter { $0.hasSuffix(".exporting") }
    }
    private func loseDisplays(_ library: Library) {
        screens = []
        library.displaysChanged()
    }
    private func returnDisplays(_ library: Library) {
        screens = [screen]
        library.displaysChanged()
    }
    private func web(_ name: String) throws -> Wallpaper {
        let url = try store.file(name + "/index.html", bytes: Data("<html>\(name)</html>".utf8))
        return Wallpaper(
            title: name, path: url.path, root: url.deletingLastPathComponent().path, kind: .web)
    }
    private func bitmap(_ width: Int, _ height: Int, shade: Int = 0) throws -> NSBitmapImageRep {
        let bitmap = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor(calibratedHue: CGFloat(shade) / 4, saturation: 0.8, brightness: 0.8, alpha: 1)
            .setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSGraphicsContext.restoreGraphicsState()
        return bitmap
    }
    private func picture(_ name: String, width: Int = 8, height: Int = 8) throws -> Wallpaper {
        let data = try XCTUnwrap(bitmap(width, height).representation(using: .png, properties: [:]))
        return try WallpaperImporter.resolve(store.file(name + ".png", bytes: data))
    }
    /// `delay` is in seconds for each of the three frames.
    private func gif(_ name: String, width: Int, height: Int, delay: Double) throws -> Wallpaper {
        let data = NSMutableData()
        let target = try XCTUnwrap(
            CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, 3, nil))
        for shade in 0..<3 {
            CGImageDestinationAddImage(
                target, try XCTUnwrap(bitmap(width, height, shade: shade).cgImage),
                [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]]
                    as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(target))
        return try WallpaperImporter.resolve(store.file(name + ".gif", bytes: data as Data))
    }
    private func image(_ renderer: Renderer) -> NSImage? {
        (renderer.gif?.view ?? renderer.window.contentView as? NSImageView)?.image
    }
    private func width(_ renderer: Renderer) -> Int {
        image(renderer)?.cgImage(forProposedRect: nil, context: nil, hints: nil)?.width ?? 0
    }
    private func accepted(_ request: WallpaperApplyRequest) async throws {
        guard case .accepted = await request.outcome else {
            throw ImportFailure.message("The change was not accepted")
        }
    }
    private func settle() async throws { try await Task.sleep(for: .milliseconds(300)) }
    private func wait(
        _ label: String, file: StaticString = #filePath, line: UInt = #line,
        until condition: () -> Bool
    ) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), label, file: file, line: line)
    }
}
