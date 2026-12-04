import AppKit
import MetalKit
import XCTest
import os

@testable import Wupsy

/// A quality profile chosen while a native scene is paused is only remembered.
/// The paused window keeps its frame; the profile applies when playback may continue.
@MainActor final class WSSPausedProfileChangeTests: XCTestCase {
    func testProfileChangeWhilePausedKeepsTheDesktopWindowAndPlayer() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        for item in [fixture.staticScene, fixture.animatedScene] {
            let library = fixture.library()
            defer { library.stop() }
            library.profile = .original
            try await accepted(library.apply(item))
            let renderer = try XCTUnwrap(library.renderers.first)
            let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
            library.manuallyPaused = true

            library.profile = .eco

            XCTAssertTrue(library.renderers.first === renderer, item.title)
            XCTAssertFalse(renderer.stopped, item.title)
            XCTAssertTrue(renderer.window.isVisible, item.title)
            XCTAssertTrue(renderer.scene === player, item.title)
            XCTAssertTrue(renderer.window.contentView === player.view, item.title)
            XCTAssertEqual(fixture.store.defaults.string(forKey: "profile"), "eco")
            XCTAssertEqual(library.playbackStatus, .paused(.manual))
        }
    }

    func testEveryProfilePairAppliesOnResumeAtTheFrozenPosition() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        for item in [fixture.staticScene, fixture.animatedScene] {
            let library = fixture.library()
            defer { library.stop() }
            try await accepted(library.apply(item))
            let renderer = try XCTUnwrap(library.renderers.first)
            let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
            let view = player.view
            let frames = Frames(player)
            for from in QualityProfile.allCases {
                for to in QualityProfile.allCases {
                    let label = "\(item.title) \(from.rawValue) to \(to.rawValue)"
                    library.manuallyPaused = true
                    library.profile = from
                    try await resume(library, frames, label)
                    expect(renderer, from, label)

                    library.manuallyPaused = true
                    try await settle()
                    let frozen = player.elapsed
                    let count = frames.all.count
                    let size = view.drawableSize
                    let fps = view.preferredFramesPerSecond
                    let intermediates = ObjectIdentifier(player.rippleContext)

                    library.profile = to
                    try await settle()
                    XCTAssertEqual(frames.all.count, count, "\(label): submissions")
                    XCTAssertEqual(view.drawableSize, size, label)
                    XCTAssertEqual(view.preferredFramesPerSecond, fps, label)
                    XCTAssertEqual(ObjectIdentifier(player.rippleContext), intermediates, label)
                    XCTAssertEqual(renderer.profile, from, label)
                    XCTAssertEqual(renderer.pendingProfile, to == from ? nil : to, label)
                    XCTAssertEqual(player.elapsed, frozen, label)
                    XCTAssertTrue(player.desktopFrozen, label)

                    try await resume(library, frames, label)
                    XCTAssertTrue(library.renderers.first === renderer, label)
                    XCTAssertTrue(renderer.scene === player, label)
                    XCTAssertTrue(player.view === view, label)
                    expect(renderer, to, label)
                    // The first resumed frame already has the new size and the old time.
                    let first = try XCTUnwrap(frames.all.dropFirst(count).first, label)
                    XCTAssertEqual(first.time, frozen, label)
                    XCTAssertEqual(first.size, expectedSize(renderer, to), label)
                    XCTAssertEqual(
                        ObjectIdentifier(player.rippleContext) == intermediates,
                        first.size == size, label)
                    if item.id == fixture.staticScene.id {
                        XCTAssertEqual(frames.all.count, count + 1, "\(label): one resume frame")
                    }
                }
            }
        }
    }

    func testOnlyTheLastChoiceOfAPauseApplies() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.staticScene))
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
        let frames = Frames(player)
        library.manuallyPaused = true
        try await settle()
        let count = frames.all.count
        for profile in [QualityProfile.eco, .balanced, .eco, .original, .balanced] {
            library.profile = profile
        }
        XCTAssertEqual(renderer.pendingProfile, .balanced)
        try await settle()
        XCTAssertEqual(frames.all.count, count)
        try await resume(library, frames, "last choice")
        expect(renderer, .balanced, "last choice")
        XCTAssertEqual(frames.all.count, count + 1)

        // Back to the active profile: nothing is resized or replaced.
        library.manuallyPaused = true
        try await settle()
        let intermediates = ObjectIdentifier(player.rippleContext)
        library.profile = .eco
        library.profile = .balanced
        XCTAssertNil(renderer.pendingProfile)
        try await resume(library, frames, "original choice")
        XCTAssertTrue(renderer.scene === player)
        XCTAssertEqual(ObjectIdentifier(player.rippleContext), intermediates)
        expect(renderer, .balanced, "original choice")
    }

    func testProfileWaitsUntilEveryPauseReasonHasCleared() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.animatedScene))
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)

        // Display sleep first cleared, manual pause remains.
        library.manuallyPaused = true
        library.screenSleep()
        library.profile = .eco
        library.screenWake()
        library.finishWakeTransition()
        XCTAssertEqual(library.pauseReason, .manual)
        XCTAssertEqual(renderer.profile, .original)
        XCTAssertEqual(renderer.pendingProfile, .eco)
        XCTAssertTrue(player.desktopFrozen)
        library.manuallyPaused = false
        expect(renderer, .eco, "after manual pause")
        XCTAssertFalse(player.desktopFrozen)

        // Manual pause cleared first; session, sleep and wake transition remain.
        library.manuallyPaused = true
        library.sessionInactive()
        library.screenSleep()
        library.profile = .balanced
        library.manuallyPaused = false
        XCTAssertEqual(renderer.pendingProfile, .balanced)
        library.screenWake()
        XCTAssertEqual(library.pauseReason, .sleep, "wake transition")
        XCTAssertTrue(player.desktopFrozen)
        library.sessionActive()
        XCTAssertEqual(renderer.profile, .eco, "wake transition")
        XCTAssertTrue(player.desktopFrozen)
        library.finishWakeTransition()
        XCTAssertNil(library.pauseReason)
        expect(renderer, .balanced, "after wake")

        // System sleep alone.
        library.systemSleep()
        library.profile = .original
        XCTAssertEqual(renderer.pendingProfile, .original)
        library.systemWake()
        XCTAssertEqual(renderer.profile, .balanced)
        library.finishWakeTransition()
        expect(renderer, .original, "after system sleep")
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertTrue(renderer.scene === player)
    }

    func testEachDisplayAppliesWhenItsOwnPlaybackMayContinue() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        var screens = [fixture.screen, fixture.screen]
        let library = fixture.library(screens: { screens })
        defer { library.stop() }
        library.allDisplays = true
        library.profile = .original
        try await accepted(library.apply(fixture.animatedScene))
        XCTAssertEqual(library.renderers.count, 2)
        let first = library.renderers[0]
        let second = library.renderers[1]

        second.setDisplayPauseReasons([.manual])
        library.profile = .eco
        XCTAssertTrue(library.renderers[0] === first && library.renderers[1] === second)
        expect(first, .eco, "running display")
        XCTAssertEqual(second.profile, .original)
        XCTAssertEqual(second.pendingProfile, .eco)
        library.manuallyPaused = true
        library.manuallyPaused = false
        XCTAssertEqual(second.profile, .original, "its own pause reason remains")
        second.setDisplayPauseReasons([])
        expect(second, .eco, "released display")

        // A display added during the pause has no old picture and starts with the
        // current choice. The retained one still waits.
        screens = [fixture.screen]
        library.displaysChanged()
        library.manuallyPaused = true
        library.profile = .balanced
        screens = [fixture.screen, fixture.screen]
        library.displaysChanged()
        XCTAssertEqual(library.renderers.count, 2)
        XCTAssertTrue(library.renderers[0] === first)
        let added = library.renderers[1]
        XCTAssertEqual(added.profile, .balanced)
        XCTAssertNil(added.pendingProfile)
        XCTAssertEqual(first.pendingProfile, .balanced)
        library.manuallyPaused = false
        expect(first, .balanced, "retained display")
        expect(added, .balanced, "added display")
    }

    func testDisplayRestoredAfterSleepAppliesTheChoiceOnResume() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        var screens = [fixture.screen]
        let library = fixture.library(screens: { screens })
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.animatedScene))
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
        library.screenSleep()
        let frozen = player.elapsed
        screens = []
        library.displaysChanged()
        XCTAssertTrue(library.renderers.isEmpty)
        library.profile = .eco
        XCTAssertFalse(renderer.stopped)
        XCTAssertEqual(renderer.pendingProfile, .eco)
        screens = [fixture.screen]
        library.screenWake()
        library.displaysChanged()
        library.finishWakeTransition()
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertTrue(renderer.scene === player)
        XCTAssertGreaterThanOrEqual(player.elapsed, frozen)
        expect(renderer, .eco, "restored display")
    }

    func testReleasedSceneKeepsItsPositionAndLoadsWithTheChoice() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.animatedScene))
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
        try await Task.sleep(for: .milliseconds(150))
        library.manuallyPaused = true
        let frozen = player.elapsed
        library.profile = .eco
        // Critical memory pressure still releases the paused scene.
        renderer.applyPauseReasons([.manual, .memory], surfaceAvailable: true)
        XCTAssertNil(renderer.scene)
        XCTAssertFalse(renderer.window.isVisible)
        XCTAssertEqual(renderer.profile, .eco)
        XCTAssertNil(renderer.pendingProfile)
        library.profile = .balanced
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertNil(renderer.scene)
        XCTAssertEqual(renderer.profile, .balanced)
        library.manuallyPaused = false
        for _ in 0..<200 where renderer.scene == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        let reloaded = try XCTUnwrap(renderer.scene)
        XCTAssertGreaterThanOrEqual(reloaded.elapsed, frozen)
        expect(renderer, .balanced, "reloaded")
    }

    func testStopAndOtherWallpapersTakeNoRememberedChoiceAlong() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.animatedScene))
        var renderer = try XCTUnwrap(library.renderers.first)

        library.manuallyPaused = true
        library.profile = .eco
        library.stop()
        XCTAssertTrue(renderer.stopped)
        XCTAssertNil(renderer.pendingProfile)
        XCTAssertTrue(library.renderers.isEmpty)
        library.profile = .balanced
        try await accepted(library.apply(fixture.animatedScene))
        renderer = try XCTUnwrap(library.renderers.first)
        XCTAssertEqual(renderer.profile, .balanced)
        XCTAssertNil(renderer.pendingProfile)

        // An explicit apply ends the manual pause and uses the current choice.
        library.manuallyPaused = true
        library.profile = .eco
        try await accepted(library.apply(fixture.staticScene))
        XCTAssertTrue(renderer.stopped)
        renderer = try XCTUnwrap(library.renderers.first)
        XCTAssertEqual(renderer.profile, .eco)
        XCTAssertNil(renderer.pendingProfile)

        // An automatic change waits for resume and uses the latest choice.
        library.manuallyPaused = true
        library.profile = .original
        let request = library.apply(fixture.animatedScene, source: .automatic)
        library.profile = .balanced
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertEqual(renderer.profile, .eco)
        library.manuallyPaused = false
        try await accepted(request)
        XCTAssertTrue(renderer.stopped)
        renderer = try XCTUnwrap(library.renderers.first)
        XCTAssertEqual(library.active?.id, fixture.animatedScene.id)
        XCTAssertEqual(renderer.profile, .balanced)
        XCTAssertNil(renderer.pendingProfile)

        // Quit keeps the selection and drops the renderer with its choice.
        library.manuallyPaused = true
        library.profile = .eco
        await library.stopAndDrainForMaintenance()
        XCTAssertTrue(renderer.stopped)
        XCTAssertTrue(library.renderers.isEmpty)
    }

    func testRunningProfileChangeAppliesInTheSameRenderer() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.animatedScene))
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = renderer.scene
        library.profile = .eco
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertFalse(renderer.stopped)
        XCTAssertTrue(renderer.scene === player)
        expect(renderer, .eco, "running")
    }

    /// Submission and GPU completion are not presentation; this needs a window
    /// that can actually present.
    func testResumedFrameWithTheNewProfileIsPresented() async throws {
        guard PresentationWindows.isRequired else {
            throw XCTSkip("Needs on-screen Metal presentation")
        }
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        for item in [fixture.staticScene, fixture.animatedScene] {
            let library = fixture.library()
            defer { library.stop() }
            library.profile = .original
            try await accepted(library.apply(item))
            let renderer = try XCTUnwrap(library.renderers.first)
            let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
            let origin = fixture.screen.visibleFrame.origin
            renderer.window.level = .floating
            renderer.window.setFrame(
                CGRect(x: origin.x + 30, y: origin.y + 40, width: 1600, height: 900),
                display: true)
            renderer.window.orderFrontRegardless()
            let windows = PresentationWindows()
            defer { windows.restore() }
            await windows.establish(renderer.window, "paused profile change")
            library.manuallyPaused = true
            try await settle()
            library.profile = .eco
            let presented = OSAllocatedUnfairLock(initialState: [Int]())
            player.onFrameEncoded = { _, _, texture in
                let width = texture.width
                MainActor.assumeIsolated {
                    player.view.currentDrawable?.addPresentedHandler { drawable in
                        if drawable.presentedTime > 0 { presented.withLock { $0.append(width) } }
                    }
                }
            }
            try await settle()
            XCTAssertTrue(presented.withLock { $0.isEmpty }, item.title)
            library.manuallyPaused = false
            for _ in 0..<200 where presented.withLock({ $0.isEmpty }) {
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertEqual(
                presented.withLock { $0.first }, Int(expectedSize(renderer, .eco).width),
                item.title)
            player.onFrameEncoded = nil
        }
    }

    @MainActor private final class Frames {
        private(set) var all: [(time: Double, size: CGSize)] = []
        init(_ player: WSSStaticPlayer) {
            player.onFrameEncoded = { [weak self] time, _, texture in
                let size = CGSize(width: texture.width, height: texture.height)
                MainActor.assumeIsolated { self?.all.append((time, size)) }
            }
        }
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(300)) }

    private func resume(_ library: Library, _ frames: Frames, _ label: String) async throws {
        let count = frames.all.count
        library.manuallyPaused = false
        for _ in 0..<200 where frames.all.count == count {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertGreaterThan(frames.all.count, count, label)
        try await settle()
    }

    private func expectedSize(_ renderer: Renderer, _ profile: QualityProfile) -> CGSize {
        guard let view = renderer.scene?.view else { return .zero }
        return SceneRenderResolution.hiDPI.drawableSize(
            bounds: view.bounds.size, backing: view.convertToBacking(view.bounds).size,
            maxDimension: profile.maxDimension)
    }

    private func expect(
        _ renderer: Renderer, _ profile: QualityProfile, _ label: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(renderer.profile, profile, label, file: file, line: line)
        XCTAssertNil(renderer.pendingProfile, label, file: file, line: line)
        XCTAssertEqual(
            renderer.scene?.view.drawableSize, expectedSize(renderer, profile), label,
            file: file, line: line)
        let fps = profile == .original ? 60 : Int(profile.fps)
        XCTAssertEqual(
            renderer.scene?.view.preferredFramesPerSecond, fps, label, file: file, line: line)
    }

    private func accepted(_ request: WallpaperApplyRequest) async throws {
        guard case .accepted = await request.outcome else {
            throw ImportFailure.message("Expected an accepted Apply request")
        }
    }

    private struct Fixture {
        let store = LibraryBackupTests()
        let scenes = WSSNativeSceneTests()
        let screen: NSScreen
        let staticScene: Wallpaper
        let animatedScene: Wallpaper

        init() throws {
            guard let display = NSScreen.main else { throw XCTSkip("Desktop display required") }
            screen = display
            try store.setUpWithError()
            try scenes.setUpWithError()
            store.defaults.set(false, forKey: "conserve")
            store.defaults.set(false, forKey: "pauseOnBattery")
            store.defaults.set(60, forKey: "sceneFPS")
            staticScene = try WallpaperImporter.resolve(scenes.fixture(name: "Static"))
            animatedScene = try WallpaperImporter.resolve(
                scenes.fixture(scenes.document(clouds: true), name: "Animated"))
            try store.save([staticScene, animatedScene])
        }

        @MainActor func library(screens: (() -> [NSScreen])? = nil) -> Library {
            Library(
                maintenance: MaintenanceCoordinator(), storage: store.storage,
                defaults: store.defaults, restoreOnLaunch: false,
                targetScreens: screens ?? { [screen] })
        }

        func cleanUp() {
            try? scenes.tearDownWithError()
            try? store.tearDownWithError()
        }
    }
}
