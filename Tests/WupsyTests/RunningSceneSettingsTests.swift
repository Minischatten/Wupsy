import AppKit
import MetalKit
import XCTest
import os

@testable import Wupsy

/// Quality and performance settings changed while a native scene is playing. The
/// desktop window and player stay, so nothing behind the scene becomes visible.
@MainActor final class RunningSceneSettingsTests: XCTestCase {
    private typealias Fixture = PausedSettingsChangeTests.Fixture

    func testFrameRateChangeWhilePlayingKeepsWindowPlayerAndResources() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.animatedScene))
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
        let kept = Kept(renderer, player)
        let frames = Frames(player)
        try await wait("playing") { frames.all.count > 2 }
        let began = (player.elapsed, ProcessInfo.processInfo.systemUptime)

        for from in [24, 30, 60] {
            for to in [24, 30, 60] {
                library.sceneFPS = from
                library.sceneFPS = to
                kept.check(library, "\(from) to \(to)")
                XCTAssertEqual(player.view.preferredFramesPerSecond, to)
                XCTAssertNil(renderer.pendingSettings)
                try await Task.sleep(for: .milliseconds(60))
            }
        }

        XCTAssertEqual(
            player.elapsed - began.0, ProcessInfo.processInfo.systemUptime - began.1,
            accuracy: 0.05)
        let times = frames.all.map(\.time)
        XCTAssertEqual(times, times.sorted())
        XCTAssertLessThan(zip(times.dropFirst(), times).map(-).max() ?? 0, 0.25)
        XCTAssertEqual(fixture.store.defaults.integer(forKey: "sceneFPS"), 60)
        XCTAssertEqual(library.profile, .original)
        XCTAssertEqual(library.playbackStatus, .playing(displayCount: 1))
    }

    func testRapidFrameRateChangesEndAtTheLastChoice() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.animatedScene))
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
        let kept = Kept(renderer, player)
        for index in 0..<150 {
            library.sceneFPS = [60, 24, 30][index % 3]
            if index % 10 == 0 { try await Task.sleep(for: .milliseconds(5)) }
        }
        kept.check(library, "rapid")
        XCTAssertEqual(library.sceneFPS, 30)
        XCTAssertEqual(player.view.preferredFramesPerSecond, 30)
        let frames = Frames(player)
        try await wait("still playing") { frames.all.count > 5 }
    }

    /// The rate `MTKView` delivers for a preferred rate: the display's refresh rate
    /// divided by a whole number, the nearest one that does not exceed the preferred
    /// rate. A 60 Hz display delivers 20 FPS for 24; a 120 Hz display delivers 24.
    /// Measured with a bare `MTKView` on 60 Hz and 120 Hz displays (release record R3b).
    private static func deliveredRate(refresh: Int, preferred: Int) -> Double {
        Double(refresh) / (Double(refresh) / Double(preferred)).rounded(.up)
    }

    func testDeliveredRateModel() {
        let cases: [(refresh: Int, preferred: Int, expected: Double)] = [
            (60, 24, 20), (60, 30, 30), (60, 60, 60),
            (120, 24, 24), (120, 30, 30), (120, 60, 60),
        ]
        for item in cases {
            XCTAssertEqual(
                Self.deliveredRate(refresh: item.refresh, preferred: item.preferred),
                item.expected, "\(item.refresh) Hz, \(item.preferred) FPS")
        }
    }

    /// Counts submitted frames, which is the rate the view's own timer delivers. The
    /// expectation comes from the display's refresh rate, which the screen reports
    /// independently of the measured frames.
    func testChangedFrameRateIsReached() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.animatedScene))
        let player = try XCTUnwrap(library.renderers.first?.scene as? WSSStaticPlayer)
        let screen = try XCTUnwrap(player.view.window?.screen ?? NSScreen.main)
        let refresh = screen.maximumFramesPerSecond
        XCTAssertGreaterThan(refresh, 0, "the screen reports no refresh rate")
        let frames = Frames(player)
        for fps in [24, 60, 30] {
            library.sceneFPS = fps
            XCTAssertEqual(player.view.preferredFramesPerSecond, fps, "\(fps) FPS not applied")
            try await Task.sleep(for: .milliseconds(300))
            let count = frames.all.count
            let start = ProcessInfo.processInfo.systemUptime
            try await Task.sleep(for: .seconds(2))
            let rate =
                Double(frames.all.count - count) / (ProcessInfo.processInfo.systemUptime - start)
            let expected = Self.deliveredRate(refresh: refresh, preferred: fps)
            XCTAssertEqual(
                rate, expected, accuracy: expected * 0.1,
                "\(fps) FPS on a \(refresh) Hz display")
        }
    }

    func testProfileAndResolutionChangesWhilePlayingKeepWindowAndPlayer() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        for item in [fixture.animatedScene, fixture.staticScene] {
            let library = fixture.library()
            defer { library.stop() }
            library.profile = .original
            library.sceneFPS = 60
            library.sceneRenderResolution = .hiDPI
            try await accepted(library.apply(item))
            let renderer = try XCTUnwrap(library.renderers.first)
            let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
            let kept = Kept(renderer, player)
            let frames = Frames(player)
            try await Task.sleep(for: .milliseconds(200))
            let steps: [(String, @MainActor (Library) -> Void)] = [
                ("eco", { $0.profile = .eco }),
                ("standard", { $0.sceneRenderResolution = .standard }),
                ("fps 24", { $0.sceneFPS = 24 }),
                ("balanced", { $0.profile = .balanced }),
                ("hiDPI", { $0.sceneRenderResolution = .hiDPI }),
                ("original", { $0.profile = .original }),
                (
                    "all at once",
                    {
                        $0.profile = .eco
                        $0.sceneFPS = 60
                        $0.sceneRenderResolution = .standard
                    }
                ),
            ]
            for (name, change) in steps {
                let label = "\(item.title) \(name)"
                let count = frames.all.count
                let elapsed = player.elapsed
                let size = player.view.drawableSize
                change(library)
                kept.check(library, label)
                XCTAssertNil(renderer.pendingSettings, label)
                let expected = expectedSize(library, player)
                XCTAssertEqual(player.view.drawableSize, expected, label)
                XCTAssertEqual(
                    player.view.preferredFramesPerSecond,
                    library.profile == .original
                        ? library.sceneFPS : min(library.sceneFPS, Int(library.profile.fps)),
                    label)
                XCTAssertGreaterThanOrEqual(player.elapsed, elapsed, label)
                // A static scene redraws only when its size changes.
                if item.id == fixture.animatedScene.id || expected != size {
                    try await wait(label) { frames.all.dropFirst(count).last?.size == expected }
                    let first = try XCTUnwrap(frames.all.dropFirst(count).first, label)
                    XCTAssertEqual(first.size, expected, label)
                    XCTAssertGreaterThanOrEqual(first.time, elapsed, label)
                }
                try await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    func testChangesImmediatelyBeforeAndAfterAPause() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.animatedScene))
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
        let kept = Kept(renderer, player)
        let frames = Frames(player)
        try await wait("playing") { frames.all.count > 2 }
        for round in 0..<4 {
            library.sceneFPS = 24
            library.profile = .eco
            library.manuallyPaused = true
            try await Task.sleep(for: .milliseconds(300))
            let frozen = player.elapsed
            let count = frames.all.count
            let size = player.view.drawableSize
            library.sceneFPS = 30
            library.profile = .balanced
            try await Task.sleep(for: .milliseconds(200))
            XCTAssertEqual(frames.all.count, count, "round \(round)")
            XCTAssertEqual(player.elapsed, frozen)
            XCTAssertEqual(player.view.drawableSize, size)
            XCTAssertEqual(player.view.preferredFramesPerSecond, 24)
            XCTAssertNotNil(renderer.pendingSettings)
            library.manuallyPaused = false
            // Right after resume, before the first resumed frame.
            library.sceneFPS = 60
            library.profile = .original
            kept.check(library, "round \(round)")
            XCTAssertNil(renderer.pendingSettings)
            XCTAssertEqual(player.view.preferredFramesPerSecond, 60)
            XCTAssertEqual(player.view.drawableSize, expectedSize(library, player))
            try await wait("resumed") { frames.all.count > count + 3 }
            let first = try XCTUnwrap(frames.all.dropFirst(count).first, "round \(round)")
            XCTAssertEqual(first.time, frozen, "round \(round)")
        }

        library.sceneFPS = 24
        library.stop()
        XCTAssertTrue(renderer.stopped)
        XCTAssertNil(renderer.scene)
        XCTAssertFalse(renderer.window.isVisible)
        XCTAssertEqual(player.rendererStatus, .stopped)
    }

    func testRunningDisplaysAllTakeTheNewSettings() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library(screens: { [fixture.screen, fixture.screen] })
        defer { library.stop() }
        library.allDisplays = true
        library.profile = .original
        try await accepted(library.apply(fixture.animatedScene))
        let renderers = library.renderers
        XCTAssertEqual(renderers.count, 2)
        let players = renderers.compactMap { $0.scene as? WSSStaticPlayer }
        XCTAssertEqual(players.count, 2)

        library.sceneFPS = 24
        library.profile = .eco

        XCTAssertEqual(
            library.renderers.map(ObjectIdentifier.init), renderers.map(ObjectIdentifier.init))
        for (renderer, player) in zip(renderers, players) {
            XCTAssertTrue(renderer.scene === player)
            XCTAssertTrue(renderer.window.isVisible)
            XCTAssertEqual(renderer.profile, .eco)
            XCTAssertEqual(player.view.preferredFramesPerSecond, 24)
            XCTAssertEqual(player.view.drawableSize, expectedSize(library, player))
        }
        // One paused display waits for its own resume; the other changes at once.
        library.profile = .original
        renderers[1].setDisplayPauseReasons([.manual])
        library.sceneFPS = 30
        XCTAssertEqual(players[0].view.preferredFramesPerSecond, 30)
        XCTAssertEqual(players[1].view.preferredFramesPerSecond, 24)
        XCTAssertNotNil(renderers[1].pendingSettings)
        renderers[1].setDisplayPauseReasons([])
        XCTAssertEqual(players[1].view.preferredFramesPerSecond, 30)
        XCTAssertNil(renderers[1].pendingSettings)
    }

    /// Submission and GPU completion are not presentation; this needs a window
    /// that can actually present.
    func testFramesAfterARunningChangeArePresentedInTheSameWindow() async throws {
        guard PresentationWindows.isRequired else {
            throw XCTSkip("Needs on-screen Metal presentation")
        }
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        for item in [fixture.animatedScene, fixture.staticScene] {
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
            await windows.establish(renderer.window, "running settings change")
            let kept = Kept(renderer, player)
            let encoded = OSAllocatedUnfairLock(initialState: 0)
            // Scene time and width of every presented frame.
            let presented = OSAllocatedUnfairLock(initialState: [(Double, Int)]())
            player.onFrameEncoded = { time, _, texture in
                let width = texture.width
                encoded.withLock { $0 += 1 }
                MainActor.assumeIsolated {
                    player.view.currentDrawable?.addPresentedHandler { drawable in
                        if drawable.presentedTime > 0 {
                            presented.withLock { $0.append((time, width)) }
                        }
                    }
                }
            }
            var unchanged = 0
            for profile in [QualityProfile.eco, .original, .balanced] {
                let label =
                    "\(item.title) animated=\(player.resources.isAnimated) \(profile.rawValue)"
                try await Task.sleep(for: .milliseconds(200))
                let elapsed = player.elapsed
                let size = player.view.drawableSize
                let count = encoded.withLock { $0 }
                library.sceneFPS = profile == .eco ? 24 : 60
                library.profile = profile
                kept.check(library, label)
                let width = Int(expectedSize(library, player).width)
                if !player.resources.isAnimated && expectedSize(library, player) == size {
                    // Nothing to redraw: the presented picture simply stays.
                    try await Task.sleep(for: .milliseconds(200))
                    XCTAssertEqual(encoded.withLock { $0 }, count, label)
                    unchanged += 1
                    continue
                }
                try await wait(label) {
                    presented.withLock { $0.contains { $0.0 >= elapsed && $0.1 == width } }
                }
            }
            XCTAssertLessThan(unchanged, 2, item.title)
            player.onFrameEncoded = nil
        }
    }

    /// Everything a running change must leave alone.
    @MainActor private struct Kept {
        let renderer: Renderer
        let player: WSSStaticPlayer
        let view: MTKView
        let window: Int
        let resources: ObjectIdentifier
        let trail: ObjectIdentifier

        init(_ renderer: Renderer, _ player: WSSStaticPlayer) {
            self.renderer = renderer
            self.player = player
            view = player.view
            window = renderer.window.windowNumber
            resources = ObjectIdentifier(player.resources)
            trail = ObjectIdentifier(player.trailContext)
        }

        func check(
            _ library: Library, _ label: String, file: StaticString = #filePath,
            line: UInt = #line
        ) {
            XCTAssertTrue(library.renderers.first === renderer, label, file: file, line: line)
            XCTAssertFalse(renderer.stopped, label, file: file, line: line)
            XCTAssertTrue(renderer.window.isVisible, label, file: file, line: line)
            XCTAssertEqual(renderer.window.windowNumber, window, label, file: file, line: line)
            XCTAssertTrue(renderer.scene === player, label, file: file, line: line)
            XCTAssertTrue(player.view === view, label, file: file, line: line)
            XCTAssertTrue(renderer.window.contentView === view, label, file: file, line: line)
            XCTAssertEqual(
                ObjectIdentifier(player.resources), resources, label, file: file, line: line)
            XCTAssertEqual(
                ObjectIdentifier(player.trailContext), trail, label, file: file, line: line)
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

    private func expectedSize(_ library: Library, _ player: WSSStaticPlayer) -> CGSize {
        library.sceneRenderResolution.drawableSize(
            bounds: player.view.bounds.size,
            backing: player.view.convertToBacking(player.view.bounds).size,
            maxDimension: library.profile.maxDimension)
    }

    private func wait(
        _ label: String, file: StaticString = #filePath, line: UInt = #line,
        until condition: () -> Bool
    ) async throws {
        for _ in 0..<500 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition(), label, file: file, line: line)
    }

    private func accepted(_ request: WallpaperApplyRequest) async throws {
        guard case .accepted = await request.outcome else {
            throw ImportFailure.message("Expected an accepted Apply request")
        }
    }
}
