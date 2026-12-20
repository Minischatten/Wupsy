import AppKit
import ImageIO
import MetalKit
import XCTest

@testable import Wupsy

@MainActor final class WallpaperTransitionTests: XCTestCase {

    func testNewPausedStaticSlotDrawsOnceAndResumesWithoutContinuousWork() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let item = fixture.staticScene
        let prepared = try await ScenePlayback.prepare(for: item)
        let renderer = Renderer(
            wallpaper: item, screen: fixture.screen, initiallyPaused: true,
            scenePlayback: prepared, onError: { XCTFail($0) })
        defer {
            renderer.stop()
            XCTAssertFalse(renderer.window.isVisible)
            XCTAssertFalse(renderer.window.isMiniaturized)
            XCTAssertFalse(renderer.hasLiveResources)
        }
        renderer.startDesktopSlot(offset: 7, reasons: [.manual], surfaceAvailable: true)
        let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
        let observer = PresentationObserver(player)
        defer { observer.detach() }
        for expected in 1...2 {
            if expected == 2 { renderer.applyPauseReasons([], surfaceAvailable: true) }
            for _ in 0..<150 where observer.counts.completed < expected {
                PresentationWindows.processEvents()
                try await Task.sleep(for: .milliseconds(20))
            }
            try await Task.sleep(for: .milliseconds(350))
            let counts = observer.counts
            XCTAssertEqual(counts.submitted, expected, counts.summary)
            XCTAssertEqual(counts.completed, expected, counts.summary)
            XCTAssertEqual(player.desktopFrozen, expected == 1)
            XCTAssertTrue(player.view.isPaused)
            if expected == 1 { XCTAssertEqual(player.elapsed, 7) }
        }
    }

    func testStaticTransitionRetiresItsStillOnlyAfterPositivePresentation() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let item = fixture.staticScene
        let prepared = try await ScenePlayback.prepare(for: item)
        let renderer = Renderer(
            wallpaper: item, screen: fixture.screen, initiallyPaused: true,
            scenePlayback: prepared, onError: { XCTFail($0) })
        defer {
            renderer.stop()
            XCTAssertFalse(renderer.window.isVisible)
            XCTAssertFalse(renderer.window.isMiniaturized)
            XCTAssertFalse(renderer.hasTransitionStill)
        }
        try await renderer.prepareTransition()
        renderer.presentTransition(above: nil)
        let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
        let container = try XCTUnwrap(renderer.window.contentView)
        let still = try XCTUnwrap(container.subviews.compactMap { $0 as? NSImageView }.first)
        // Inject timestamps before yielding. This checks callback handling, not screen output.
        XCTAssertNil(player.receivePresentation(at: 0))
        XCTAssertTrue(still.superview === container)
        let confirmation = try XCTUnwrap(player.receivePresentation(at: 1))
        await confirmation.value
        XCTAssertNil(still.superview)
        XCTAssertTrue(player.view.superview === container)
    }

    func testPausedRestorationPresentsFrozenScenes() async throws {
        guard PresentationWindows.isRequired else { throw XCTSkip("Needs on-screen presentation") }
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        for item in [fixture.animatedScene, fixture.staticScene] {
            fixture.store.defaults.set(true, forKey: "manuallyPaused")
            fixture.store.defaults.set(item.id.uuidString, forKey: "activeWallpaper")
            let library = fixture.library()
            defer { library.stop() }
            library.restorePlayback()
            for _ in 0..<500 where library.renderers.isEmpty {
                try await Task.sleep(for: .milliseconds(5))
            }
            let renderer = try XCTUnwrap(library.renderers.first)
            let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
            XCTAssertTrue(renderer.window.isVisible)
            XCTAssertTrue(player.desktopFrozen)
            XCTAssertTrue(player.view.isPaused)
            XCTAssertEqual(library.playbackStatus, .paused(.manual))
            let windows = PresentationWindows()
            defer { windows.restore() }
            let observer = PresentationObserver(player)
            await windows.require(
                "Frozen launch", observer: observer, attempts: 150, interval: .milliseconds(20)
            ) {
                observer.counts.confirmed > 0
            }
            print("Frozen launch", item.title, observer.counts)
            XCTAssertTrue((1...3).contains(observer.counts.submitted))
            XCTAssertEqual(player.elapsed, 0)
            let idle = PresentationObserver(player)
            try await Task.sleep(for: .milliseconds(350))
            idle.detach()
            XCTAssertEqual(idle.counts.submitted, 0)
            XCTAssertEqual(player.elapsed, 0)
            library.manuallyPaused = false
            try await Task.sleep(for: .milliseconds(250))
            XCTAssertTrue(library.playbackStatus.isPlaying)
            if item.id == fixture.animatedScene.id { XCTAssertGreaterThan(player.elapsed, 0) }
            library.manuallyPaused = true
            XCTAssertTrue(player.desktopFrozen)
            library.stop()
            XCTAssertFalse(renderer.window.isVisible)
            XCTAssertTrue(renderer.stopped)
        }
    }

    func testPausedRestorationShowsImageAndFirstGIFFrame() async throws {
        guard PresentationWindows.isRequired else { throw XCTSkip("Needs a window server") }
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        for item in [fixture.image, try animatedGIF(fixture)] {
            let library = fixture.library()
            defer { library.stop() }
            library.manuallyPaused = true
            try await accepted(library.apply(item, source: .restoration))
            let renderer = try XCTUnwrap(library.renderers.first)
            let view = try XCTUnwrap(renderer.window.contentView as? NSImageView)
            for _ in 0..<100 where view.image == nil {
                try await Task.sleep(for: .milliseconds(15))
            }
            let still = try XCTUnwrap(view.image)
            XCTAssertTrue(renderer.hasFrozenDesktop)
            let color = try await restoredWindowColor(renderer.window)
            if item.kind == .image {
                XCTAssertGreaterThan(color.z, color.y)
                XCTAssertGreaterThan(color.y, color.x)
            } else {
                XCTAssertGreaterThan(color.x, 200)
                XCTAssertGreaterThan(color.x, 2 * max(color.y, color.z))
                XCTAssertEqual(renderer.gif?.lastFrame, 0)
            }
            try await Task.sleep(for: .milliseconds(400))
            XCTAssertTrue(view.image === still)
            library.manuallyPaused = false
            if let gif = renderer.gif {
                for _ in 0..<100 where gif.lastFrame == 0 {
                    try await Task.sleep(for: .milliseconds(10))
                }
                XCTAssertNotEqual(gif.lastFrame, 0)
            }
            library.manuallyPaused = true
            XCTAssertTrue(renderer.hasFrozenDesktop)
        }
    }

    func testPausedRestorationCanBeStoppedOrReplacedDuringPreparation() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let prepared = try await ScenePlayback.prepare(for: fixture.animatedScene)
        for replace in [false, true] {
            var pending: CheckedContinuation<PreparedScenePlayback, Never>?
            let library = fixture.library(scenePreparation: { _ in
                await withCheckedContinuation { pending = $0 }
            })
            defer { library.stop() }
            library.manuallyPaused = true
            let request = library.apply(fixture.animatedScene, source: .restoration)
            for _ in 0..<100 where pending == nil { try await Task.sleep(for: .milliseconds(10)) }
            let resume = try XCTUnwrap(pending)
            library.updatePolicy()
            XCTAssertTrue(library.preparing)
            if replace { try await accepted(library.apply(fixture.image)) } else { library.stop() }
            resume.resume(returning: prepared)
            guard case .superseded = await request.outcome else {
                return XCTFail("Stale restoration")
            }
            await Task.yield()
            XCTAssertEqual(library.active?.id, replace ? fixture.image.id : nil)
            XCTAssertEqual(library.renderers.count, replace ? 1 : 0)
            XCTAssertNil(library.renderers.first?.scene)
        }
    }

    func testImageAndBothSceneKindsReplaceOnlyAfterCoverageIsInstalled() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        var started: [Renderer] = []
        let library = fixture.library(rendererStart: { renderer, _ in
            started.append(renderer)
            renderer.setPaused(false)
        })
        defer { library.stop() }
        try await accepted(library.apply(fixture.image))
        var previous = try XCTUnwrap(library.renderers.first)
        for item in [
            fixture.secondImage, fixture.staticScene, fixture.animatedScene, fixture.image,
        ] {
            let request = library.apply(item, source: .automatic)
            XCTAssertTrue(library.renderers.first === previous)
            XCTAssertFalse(previous.stopped)
            try await accepted(request)
            let current = try XCTUnwrap(library.renderers.first)
            XCTAssertTrue(current === started.last)
            XCTAssertTrue(current.window.isVisible)
            XCTAssertTrue(previous.stopped)
            XCTAssertFalse(previous.hasLiveResources)
            XCTAssertEqual(library.active?.id, item.id)
            XCTAssertEqual(
                fixture.store.defaults.string(forKey: "activeWallpaper"), item.id.uuidString)
            if item.kind == .scene {
                XCTAssertNotNil(current.scene)
                XCTAssertTrue(current.hasTransitionStill)
                XCTAssertNotNil(current.window.contentView)
                if item.id == fixture.animatedScene.id {
                    let player = try XCTUnwrap(current.scene)
                    let metrics = try XCTUnwrap(player.startMeasuring())
                    for _ in 0..<120 where metrics.snapshot().frames < 3 {
                        try await Task.sleep(for: .milliseconds(20))
                    }
                    XCTAssertGreaterThanOrEqual(metrics.snapshot().frames, 3)
                    XCTAssertGreaterThan(player.elapsed, 0)
                }
            } else {
                XCTAssertNotNil((current.window.contentView as? NSImageView)?.image)
            }
            previous = current
        }
        library.stop()
        XCTAssertFalse(previous.hasLiveResources)
    }

    func testDesktopTopologyPreservesExistingSlotAndFreezesAdditionalSlot() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        var screens = [fixture.screen]
        let library = fixture.library(screens: { screens })
        defer { library.stop() }
        library.allDisplays = true
        try await accepted(library.apply(fixture.animatedScene))
        let original = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(original.scene as? WSSStaticPlayer)
        library.manuallyPaused = true
        try await Task.sleep(for: .milliseconds(250))
        let time = player.elapsed

        // Two target slots on the same physical screen simulate topology, not presentation.
        screens.append(fixture.screen)
        library.displaysChanged()
        XCTAssertEqual(library.renderers.count, 2)
        XCTAssertTrue(library.renderers.first === original)
        XCTAssertTrue(original.scene === player)
        let added = try XCTUnwrap(library.renderers.last)
        let newPlayer = try XCTUnwrap(added.scene as? WSSStaticPlayer)
        XCTAssertFalse(newPlayer === player)
        XCTAssertTrue(newPlayer.resources === player.resources)
        XCTAssertTrue(newPlayer.desktopFrozen)
        XCTAssertEqual(newPlayer.elapsed, time)
        XCTAssertEqual(added.effectivePauseReason, .manual)
        XCTAssertTrue(library.manuallyPaused)

        screens.removeLast()
        library.displaysChanged()
        XCTAssertEqual(library.renderers.count, 1)
        XCTAssertTrue(library.renderers.first === original)
        XCTAssertTrue(original.scene === player)
        XCTAssertEqual(player.elapsed, time)
        XCTAssertTrue(added.stopped)
        XCTAssertFalse(added.hasLiveResources)
        screens.removeAll()
        library.displaysChanged()
        XCTAssertTrue(library.renderers.isEmpty)
        XCTAssertTrue(original.stopped)
        screens = [fixture.screen]
        library.displaysChanged()
        for _ in 0..<100 where library.renderers.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }
        let reconnected = try XCTUnwrap(library.renderers.first?.scene as? WSSStaticPlayer)
        XCTAssertFalse(reconnected === player)
        XCTAssertTrue(reconnected.desktopFrozen)
        XCTAssertEqual(reconnected.elapsed, time)
        XCTAssertEqual(
            WSSDesktopRefreshTargets.matchSlots(current: [41, 52], target: [52, 41, 63]),
            [1, 0, nil])
    }

    func testDesktopOcclusionReachesFrozenPlayerAfterTransitionAndReload() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        // Replacing a wallpaper installs the scene behind a transition still.
        try await accepted(library.apply(fixture.image))
        try await accepted(library.apply(fixture.animatedScene))
        let renderer = try XCTUnwrap(library.renderers.first)
        XCTAssertTrue(renderer.hasTransitionStill)
        let origin = fixture.screen.visibleFrame.origin
        renderer.window.level = .floating
        renderer.window.setFrame(
            CGRect(x: origin.x + 30, y: origin.y + 40, width: 300, height: 220), display: true)
        renderer.window.orderFrontRegardless()

        let strict = PresentationWindows.isRequired
        let windows = PresentationWindows()
        if strict { await windows.establish(renderer.window, "desktop transition") }
        // The first pass follows the transition still, the second a release and reload.
        for pass in ["transition", "reload"] {
            if pass == "reload" {
                library.manuallyPaused = false
                renderer.setPaused(true)
                XCTAssertNil(renderer.scene)
                renderer.setPaused(false)
                for _ in 0..<100 where renderer.scene == nil {
                    try await Task.sleep(for: .milliseconds(20))
                }
                renderer.window.orderFrontRegardless()
            }
            let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer, pass)
            let metrics = try XCTUnwrap(player.startMeasuring())
            // The first presented frame removes the transition still. Virtual
            // displays confirm none, so count the confirmations that do arrive.
            var confirmed = 0
            let observer = strict && pass == "transition" ? PresentationObserver(player) : nil
            var history = PresentationVisibilityHistory()
            for _ in 0..<150 {
                if observer != nil {
                    PresentationWindows.processEvents()
                    history.record(renderer.window.occlusionState.contains(.visible))
                }
                confirmed +=
                    player.performanceSnapshot()?.frameWindow?.confirmedPresentations ?? 0
                let covered =
                    renderer.window.contentView !== player.view
                    && player.view.superview?.subviews.count != 1
                if !covered, !strict || pass != "transition" || confirmed > 0 { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            observer?.detach()
            if pass == "transition" {
                XCTAssertFalse(renderer.window.contentView === player.view)
                let container = try XCTUnwrap(player.view.superview)
                XCTAssertTrue(container === renderer.window.contentView)
                let views = container.subviews
                XCTAssertTrue(views.last === player.view)
                if let observer {
                    XCTAssertGreaterThan(
                        confirmed, 0,
                        PresentationDiagnosis.message(
                            "No confirmed Metal presentation", counts: observer.counts,
                            state: .of(renderer.window), history: history))
                }
                if strict || confirmed > 0 {
                    XCTAssertEqual(views.count, 1)
                } else if views.count != 1 {
                    // Only the still may remain, directly below the player.
                    XCTAssertEqual(views.count, 2)
                    let still = try XCTUnwrap(views.first as? NSImageView)
                    XCTAssertNotNil(still.image)
                    XCTAssertFalse(still.isHidden)
                    XCTAssertEqual(still.frame, container.bounds)
                }
            }
            for _ in 0..<150 where metrics.snapshot().frames == 0 {
                try await Task.sleep(for: .milliseconds(20))
            }
            library.manuallyPaused = true
            try await Task.sleep(for: .milliseconds(500))
            XCTAssertTrue(player.desktopFrozen, pass)

            // An ordered-out window keeps the request pending until visibility changes.
            renderer.hideDesktopSlot()
            try await Task.sleep(for: .milliseconds(100))
            let start = metrics.snapshot().frames
            player.requestDesktopRecovery()
            try await Task.sleep(for: .milliseconds(150))
            XCTAssertEqual(metrics.snapshot().frames, start, pass)
            renderer.window.orderFrontRegardless()
            NotificationCenter.default.post(
                name: NSWindow.didChangeOcclusionStateNotification, object: renderer.window)
            for _ in 0..<100 where metrics.snapshot().frames == start {
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertEqual(metrics.snapshot().frames, start + 1, pass)
        }
    }

    func testRendererObservesOcclusionExactlyOnceUntilStopAndDeallocates() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        func deliveries(_ renderer: Renderer) -> Int {
            let before = renderer.occlusionNotificationCount
            NotificationCenter.default.post(
                name: NSWindow.didChangeOcclusionStateNotification, object: renderer.window)
            return renderer.occlusionNotificationCount - before
        }
        var replaced: [Renderer] = []
        for item in [
            fixture.image, fixture.animatedScene, fixture.staticScene, fixture.animatedScene,
        ] {
            try await accepted(library.apply(item, source: .automatic))
            let renderer = try XCTUnwrap(library.renderers.first)
            XCTAssertEqual(deliveries(renderer), 1)
            for _ in 0..<3 {
                renderer.setPaused(true)
                XCTAssertEqual(deliveries(renderer), 1)
                renderer.setPaused(false)
                XCTAssertEqual(deliveries(renderer), 1)
            }
            replaced.append(renderer)
        }
        library.stop()
        // Replaced and finally stopped renderers keep no registration.
        for renderer in replaced {
            XCTAssertTrue(renderer.stopped)
            XCTAssertEqual(deliveries(renderer), 0)
        }
    }

    func testStoppedRendererDeallocatesAfterTransitionAndReload() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        weak var released: Renderer?
        try await accepted(library.apply(fixture.image))
        try await accepted(library.apply(fixture.animatedScene))
        released = library.renderers.first
        released?.setPaused(true)
        released?.setPaused(false)
        XCTAssertNotNil(released)
        library.stop()
        for _ in 0..<150 where released != nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertNil(released)
    }

    func testSystemAndDisplayReasonsDoNotClearManualPause() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        var screens = [fixture.screen]
        let library = fixture.library(screens: { screens })
        defer { library.stop() }
        try await accepted(library.apply(fixture.animatedScene))
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
        library.manuallyPaused = true
        library.systemSleep()
        library.screenSleep()
        library.sessionInactive()
        let frozenTime = player.elapsed
        var trail = try WSSTrailSimulation(configuration: .init(colors: [.init(r: 1, g: 1, b: 1)]))
        trail.update(time: frozenTime, pointer: .init(20, 20))
        player.trailContext.restore([1: trail])
        XCTAssertEqual(renderer.globalPauseReasons, [.manual, .sleep, .session])
        screens = []
        library.displaysChanged()
        XCTAssertTrue(library.renderers.isEmpty)
        XCTAssertFalse(renderer.stopped)
        library.systemWake()
        XCTAssertEqual(renderer.globalPauseReasons, [.manual, .sleep, .session])
        library.screenWake()
        XCTAssertEqual(renderer.globalPauseReasons, [.manual, .sleep, .session])
        screens = [fixture.screen]
        library.displaysChanged()
        XCTAssertTrue(library.renderers.isEmpty)
        library.sessionActive()
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertEqual(player.elapsed, frozenTime)
        XCTAssertEqual(player.trailContext.snapshot()[1]?.samples, trail.samples)
        library.finishWakeTransition()
        XCTAssertEqual(renderer.effectivePauseReason, .manual)
        XCTAssertTrue(renderer.scene === player)
        XCTAssertTrue(player.desktopFrozen)

        renderer.setDisplayPauseReasons([.manual])
        library.manuallyPaused = false
        XCTAssertTrue(player.desktopFrozen)
        renderer.setDisplayPauseReasons([])
        XCTAssertFalse(player.desktopFrozen)
        XCTAssertTrue(renderer.scene === player)
    }

    func testFrozenGeometryRequestsOneRecoveryAndStopCancelsAnother() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        let trailConfiguration = WSSTrailConfiguration(colors: [.init(r: 1, g: 1, b: 1)])
        var manifest = fixture.scenes.document()
        var layers = try XCTUnwrap(manifest["layers"] as? [[String: Any]])
        let trailLayer = WSSSceneDocumentV1.Layer(
            content: .trail(trailConfiguration, visible: true))
        layers.append(
            try XCTUnwrap(
                JSONSerialization.jsonObject(with: JSONEncoder().encode(trailLayer))
                    as? [String: Any]))
        manifest["layers"] = layers
        let trailWallpaper = try WallpaperImporter.resolve(
            fixture.scenes.fixture(manifest, name: "Recovery Trail"))
        try await accepted(library.apply(trailWallpaper))
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
        renderer.window.level = .floating
        let origin = fixture.screen.visibleFrame.origin
        renderer.window.setFrame(
            CGRect(x: origin.x + 30, y: origin.y + 40, width: 300, height: 220), display: true)
        renderer.window.orderFrontRegardless()
        XCTAssertTrue(renderer.window.isVisible)
        let metrics = try XCTUnwrap(player.startMeasuring())
        library.manuallyPaused = true
        try await Task.sleep(for: .milliseconds(250))
        let time = player.elapsed
        var trail = try WSSTrailSimulation(configuration: trailConfiguration)
        trail.update(time: time - 0.1, pointer: .init(20, 20))
        trail.update(time: time, pointer: .init(50, 50))
        let samples = trail.samples
        player.trailContext.restore([1: trail])
        let start = metrics.snapshot().frames
        renderer.window.setFrame(
            CGRect(x: origin.x + 30, y: origin.y + 40, width: 410, height: 300), display: true)
        player.view.frame.size = CGSize(width: 410, height: 300)
        player.desktopGeometryChanged()
        player.requestDesktopRecovery()
        player.requestDesktopRecovery()
        for _ in 0..<100 where metrics.snapshot().frames == start {
            try await Task.sleep(for: .milliseconds(10))
        }
        let submitted = try XCTUnwrap(player.performanceSnapshot())
        XCTAssertEqual(submitted.completions.frames, start + 1)
        XCTAssertEqual(submitted.frameWindow?.submissions, 1)
        XCTAssertEqual(player.elapsed, time)
        XCTAssertEqual(player.trailContext.snapshot()[1]?.samples, samples)
        for _ in 0..<5 { player.view.draw() }
        try await Task.sleep(for: .milliseconds(400))
        let quiet = try XCTUnwrap(player.performanceSnapshot()?.frameWindow)
        XCTAssertEqual(quiet.submissions, 0)
        XCTAssertEqual(quiet.gpuCompletionsPerSecond, 0)
        XCTAssertEqual(metrics.snapshot().frames, start + 1)
        player.requestDesktopRecovery()
        library.stop()
        try await Task.sleep(for: .milliseconds(70))
        XCTAssertEqual(metrics.snapshot().frames, start + 1)
        XCTAssertTrue(renderer.stopped)
    }

    func testDesktopPauseKeepsVisiblePlayerAndDefersApply() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        try await accepted(library.apply(fixture.animatedScene))
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
        let view = player.view
        let collector = try XCTUnwrap(player.startMeasuring())
        for _ in 0..<120 where collector.snapshot().frames == 0 {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertGreaterThan(collector.snapshot().frames, 0)
        library.manuallyPaused = true
        // The pause completes after the last GPU completion; a frame window exists
        // again only then. `desktopFrozen` ties that to this pause.
        var settled = false
        for _ in 0..<250 where !settled {
            settled = player.desktopFrozen && player.performanceSnapshot()?.frameWindow != nil
            if !settled { try await Task.sleep(for: .milliseconds(20)) }
        }
        guard settled else { return XCTFail("The desktop pause did not complete within 5 s") }
        let frozen = player.elapsed
        _ = player.performanceSnapshot()
        let completed = collector.snapshot()
        for _ in 0..<5 { view.draw() }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(player.elapsed, frozen)
        XCTAssertEqual(collector.snapshot(), completed)
        XCTAssertTrue(renderer.window.isVisible)
        XCTAssertTrue(renderer.scene === player)
        XCTAssertTrue(player.view === view)
        let paused = try XCTUnwrap(player.performanceSnapshot())
        let frames = try XCTUnwrap(paused.frameWindow)
        XCTAssertEqual(paused.status, .paused)
        XCTAssertEqual(frames.submissions, 0)
        XCTAssertEqual(frames.presentedFPS, 0)
        XCTAssertEqual(frames.gpuCompletionsPerSecond, 0)
        XCTAssertNil(frames.averageCPUMilliseconds)
        XCTAssertNil(frames.averageGPUMilliseconds)

        library.manuallyPaused = false
        for _ in 0..<120 where collector.snapshot().frames < completed.frames + 3 {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertGreaterThanOrEqual(collector.snapshot().frames, completed.frames + 3)
        XCTAssertTrue(renderer.scene === player)
        XCTAssertGreaterThan(player.elapsed, frozen)
        library.manuallyPaused = true
        library.manuallyPaused = false
        library.manuallyPaused = true
        let replaced = library.apply(fixture.image, source: .automatic)
        let queued = library.apply(fixture.secondImage, source: .automatic)
        guard case .superseded = await replaced.outcome else {
            return XCTFail("Expected the newer deferred apply to replace the first")
        }
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertEqual(library.active?.id, fixture.animatedScene.id)
        XCTAssertTrue(renderer.window.isVisible)
        library.manuallyPaused = false
        try await accepted(queued)
        XCTAssertEqual(library.active?.id, fixture.secondImage.id)
        XCTAssertFalse(renderer.hasLiveResources)

        try await accepted(library.apply(fixture.animatedScene))
        let last = try XCTUnwrap(library.renderers.first)
        library.manuallyPaused = true
        let cancelled = library.apply(fixture.image, source: .automatic)
        library.stop()
        guard case .superseded = await cancelled.outcome else {
            return XCTFail("Expected Stop to cancel the deferred apply")
        }
        XCTAssertFalse(last.hasLiveResources)
        XCTAssertFalse(last.window.isVisible)
    }

    func testApplyStartsAfterStoppingPausedPlayback() async throws {
        try await assertApplyAfterStop(manuallyPaused: true, sameWallpaper: false)
    }

    func testReapplyingSameWallpaperStartsAfterStoppingPausedPlayback() async throws {
        try await assertApplyAfterStop(manuallyPaused: true, sameWallpaper: true)
    }

    func testApplyStartsAfterStoppingRunningPlayback() async throws {
        try await assertApplyAfterStop(manuallyPaused: false, sameWallpaper: false)
    }

    func testExplicitApplyStartsDifferentWallpaperFromManualPause() async throws {
        try await assertExplicitApplyFromManualPause(sameWallpaper: false)
    }

    func testExplicitApplyRestartsSameWallpaperFromManualPause() async throws {
        try await assertExplicitApplyFromManualPause(sameWallpaper: true)
    }

    private func assertExplicitApplyFromManualPause(sameWallpaper: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        try await accepted(library.apply(fixture.animatedScene))
        let previous = try XCTUnwrap(library.renderers.first)
        library.manuallyPaused = true

        let next = sameWallpaper ? fixture.animatedScene : fixture.staticScene
        let request = library.apply(next)

        XCTAssertFalse(library.manuallyPaused)
        XCTAssertFalse(fixture.store.defaults.bool(forKey: "manuallyPaused"))
        XCTAssertNil(library.pauseReason)
        XCTAssertTrue(library.renderers.first === previous)
        XCTAssertTrue(previous.hasFrozenScene)
        XCTAssertTrue(previous.window.isVisible)
        library.updatePolicy()
        XCTAssertTrue(previous.hasFrozenScene)
        try await accepted(request)
        XCTAssertEqual(library.active?.id, next.id)
        XCTAssertEqual(library.playbackStatus, .playing(displayCount: 1))
        XCTAssertTrue(previous.stopped)
    }

    func testAutomaticReapplyKeepsManualPause() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        try await accepted(library.apply(fixture.animatedScene))
        library.manuallyPaused = true

        library.profile = .balanced

        XCTAssertTrue(library.manuallyPaused)
        XCTAssertEqual(library.active?.id, fixture.animatedScene.id)
        XCTAssertEqual(library.playbackStatus, .paused(.manual))
    }

    func testExplicitApplyClearsOnlyManualPauseWhileSystemSleeps() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        try await accepted(library.apply(fixture.animatedScene))
        library.manuallyPaused = true
        library.systemSleep()

        let request = library.apply(fixture.staticScene)

        XCTAssertFalse(library.manuallyPaused)
        XCTAssertEqual(library.pauseReason, .sleep)
        XCTAssertEqual(library.playbackStatus, .paused(.sleep))
        // The shown wallpaper stays until the requested one is ready after waking.
        XCTAssertEqual(library.active?.id, fixture.animatedScene.id)
        XCTAssertFalse(library.renderers.isEmpty)
        library.systemWake()
        library.finishWakeTransition()
        try await accepted(request)
        XCTAssertEqual(library.active?.id, fixture.staticScene.id)
        XCTAssertEqual(library.playbackStatus, .playing(displayCount: 1))
    }

    private func assertApplyAfterStop(manuallyPaused: Bool, sameWallpaper: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        try await accepted(library.apply(fixture.animatedScene))
        let previous = try XCTUnwrap(library.renderers.first)
        library.manuallyPaused = manuallyPaused

        library.stop()

        XCTAssertFalse(library.manuallyPaused)
        XCTAssertFalse(fixture.store.defaults.bool(forKey: "manuallyPaused"))
        XCTAssertNil(library.pauseReason)
        XCTAssertNil(library.active)
        XCTAssertTrue(library.renderers.isEmpty)
        XCTAssertEqual(library.playbackStatus, .stopped)
        XCTAssertFalse(previous.window.isVisible)

        let next = sameWallpaper ? fixture.animatedScene : fixture.staticScene
        let request = library.apply(next)
        guard library.pauseReason == nil else { return XCTFail("Apply stayed paused after Stop") }
        try await accepted(request)
        XCTAssertEqual(library.active?.id, next.id)
        XCTAssertEqual(library.playbackStatus, .playing(displayCount: 1))
        XCTAssertFalse(library.renderers.first === previous)
        XCTAssertEqual(library.renderers.first?.window.isVisible, true)
    }

    func testApplyAfterStopWaitsForActiveSystemPauseReason() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        try await accepted(library.apply(fixture.animatedScene))
        library.manuallyPaused = true
        library.systemSleep()

        library.stop()

        XCTAssertFalse(library.manuallyPaused)
        XCTAssertEqual(library.pauseReason, .sleep)
        XCTAssertEqual(library.playbackStatus, .stopped)
        XCTAssertNil(library.active)
        XCTAssertTrue(library.renderers.isEmpty)

        let request = library.apply(fixture.staticScene)
        XCTAssertEqual(library.active?.id, fixture.staticScene.id)
        XCTAssertEqual(library.playbackStatus, .paused(.sleep))
        XCTAssertTrue(library.renderers.isEmpty)
        library.systemWake()
        guard library.pauseReason == nil else { return XCTFail("Apply stayed paused after wake") }
        try await accepted(request)
        XCTAssertEqual(library.playbackStatus, .playing(displayCount: 1))
    }

    func testRetainedDesktopPauseCanStillReleaseUnderSystemPolicy() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        try await accepted(library.apply(fixture.animatedScene))
        let renderer = try XCTUnwrap(library.renderers.first)
        library.manuallyPaused = true
        XCTAssertTrue(renderer.hasFrozenScene)
        var conditions = PlaybackConditions()
        conditions.manual = true
        conditions.memoryPressure = true
        XCTAssertEqual(conditions.reason(conserve: false, pauseOnBattery: false), .manual)
        XCTAssertEqual(conditions.systemReason(conserve: false, pauseOnBattery: false), .memory)
        renderer.setPaused(true, retainingScene: false)
        XCTAssertFalse(renderer.hasLiveResources)
        XCTAssertFalse(renderer.window.isVisible)
        await renderer.stopAndDrainForMaintenance()
        XCTAssertTrue(renderer.stopped)
    }

    func testAnimatedDesktopTransitionClockDoesNotWaitForPresentation() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        var document = fixture.scenes.document()
        var notes = WSSMusicNotesLayer(region: .init(x: 0, y: 0, width: 64, height: 64))
        notes.placement = .freeSingle
        notes.freeSymbol = .init()
        notes.freeSymbol?.rotationMode = .continuous
        notes.freeSymbol?.spinAxis = .vertical
        notes.freeSymbol?.spinPeriod = 5
        let node = WSSSceneDocumentV1.Layer(content: .musicNotes(notes))
        document["layers"] = [try JSONSerialization.jsonObject(with: JSONEncoder().encode(node))]
        let item = try WallpaperImporter.resolve(
            fixture.scenes.fixture(document, name: "Spinning Notes"))

        // No presented drawable is possible in this detached view. The
        // transition must still start the clock and arm the timed draw loop.
        let prepared = try await ScenePlayback.prepare(for: item)
        let detached = WSSStaticPlayer(
            resources: prepared.resources, size: CGSize(width: 128, height: 128), scale: 1,
            maxDimension: 128, fps: 30, resolution: .standard, offset: 0,
            onFirstFramePresented: { XCTFail("Detached view cannot present") },
            onError: { XCTFail($0) })
        let detachedMetrics = try XCTUnwrap(detached.startMeasuring())
        detached.playFromStill()
        XCTAssertFalse(detached.view.isPaused)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(detachedMetrics.snapshot().frames, 0)
        XCTAssertGreaterThan(detached.elapsed, 0)
        detached.stop()

        try await accepted(library.apply(fixture.image))
        try await accepted(library.apply(item))
        let desktop = try XCTUnwrap(library.renderers.first?.scene as? WSSStaticPlayer)
        let metrics = try XCTUnwrap(desktop.startMeasuring())
        guard case .musicNotes(let loaded) = desktop.resources.scene.layers.first else {
            return XCTFail("Saved Music Notes layer missing from desktop resources")
        }
        XCTAssertEqual(loaded, notes)
        for _ in 0..<120 where metrics.snapshot().frames < 3 {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertGreaterThanOrEqual(metrics.snapshot().frames, 3)
        let time = desktop.elapsed
        XCTAssertGreaterThan(time, 0)
        XCTAssertFalse(desktop.view.isPaused)
        let render = WSSStormLightingRenderTests()
        let still = try render.render(desktop.resources, time: 0).0
        let advanced = try render.render(desktop.resources, time: max(time, 0.3)).0
        XCTAssertNotEqual(still, advanced)
        desktop.pause()
        let paused = desktop.elapsed
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(desktop.elapsed, paused)
        let completed = metrics.snapshot().frames
        desktop.play()
        for _ in 0..<100 where metrics.snapshot().frames <= completed {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertGreaterThan(desktop.elapsed, paused)
        XCTAssertGreaterThan(metrics.snapshot().frames, completed)
    }

    func testFailureAndSupersessionKeepOldCoverageUntilNewestApply() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let entered = expectation(description: "B started preparing")
        var resumeB: CheckedContinuation<Void, Never>?
        let library = fixture.library(scenePreparation: { item in
            if item.id == fixture.animatedScene.id {
                await withCheckedContinuation {
                    resumeB = $0
                    entered.fulfill()
                }
            }
            return try await ScenePlayback.prepare(for: item)
        })
        defer {
            resumeB?.resume()
            library.stop()
        }
        try await accepted(library.apply(fixture.image))
        let old = try XCTUnwrap(library.renderers.first)

        try FileManager.default.removeItem(at: fixture.staticScene.url)
        let failed = await library.apply(fixture.staticScene).outcome
        guard case .failed = failed else { return XCTFail("Expected invalid scene to fail") }
        XCTAssertEqual(library.active?.id, fixture.image.id)
        XCTAssertTrue(library.renderers.first === old)
        XCTAssertTrue(old.window.isVisible)

        let b = library.apply(fixture.animatedScene)
        await fulfillment(of: [entered], timeout: 3)
        XCTAssertTrue(library.renderers.first === old)
        let c = library.apply(fixture.secondImage)
        guard case .superseded = await b.outcome else { return XCTFail("Expected B to cancel") }
        XCTAssertFalse(old.stopped)
        try await accepted(c)
        resumeB?.resume()
        resumeB = nil
        XCTAssertEqual(library.active?.id, fixture.secondImage.id)
        XCTAssertFalse(old.hasLiveResources)
    }

    func testTopologyChangeBeforeCommitDiscardsCandidate() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        var available = [fixture.screen]
        var candidate: Renderer?
        let library = fixture.library(
            screens: { available },
            rendererStart: { renderer, _ in
                renderer.setPaused(false)
                if renderer.wallpaper.id == fixture.secondImage.id, candidate == nil {
                    candidate = renderer
                    available = []
                }
            })
        defer { library.stop() }
        try await accepted(library.apply(fixture.image))
        let old = try XCTUnwrap(library.renderers.first)
        // A playlist change ends as interrupted and is issued again by its owner.
        let rotation = library.apply(fixture.secondImage, source: .automatic)
        guard case .superseded = await rotation.outcome else {
            return XCTFail("Expected the overtaken change to end")
        }
        XCTAssertTrue(rotation.interrupted)
        XCTAssertTrue(library.renderers.first === old)
        XCTAssertFalse(old.stopped)
        XCTAssertFalse(try XCTUnwrap(candidate).hasLiveResources)
        // An explicit Apply waits and is prepared again for the new configuration.
        available = [fixture.screen]
        candidate = nil
        let manual = library.apply(fixture.secondImage)
        for _ in 0..<200 where candidate == nil || library.preparing {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(library.renderers.first === old)
        XCTAssertFalse(try XCTUnwrap(candidate).hasLiveResources)
        XCTAssertEqual(library.active?.id, fixture.image.id)
        available = [fixture.screen]
        library.displaysChanged()
        library.updatePolicy()
        try await accepted(manual)
        XCTAssertEqual(library.active?.id, fixture.secondImage.id)
    }

    func testWebAndGIFReplaceOnlyAfterTheyAreReady() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let html = try fixture.store.file("index.html", bytes: Data("<html>Test</html>".utf8))
        let gif = try fixture.store.file(
            "animated.gif",
            bytes: XCTUnwrap(
                Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7")))
        let library = fixture.library()
        defer { library.stop() }
        for (url, nativeGIF) in [(html, false), (gif, true)] {
            try await accepted(library.apply(fixture.image))
            let old = try XCTUnwrap(library.renderers.first)
            let item = Wallpaper(
                title: "Media", path: url.path, root: url.deletingLastPathComponent().path,
                kind: .web)
            let request = library.apply(item)
            XCTAssertFalse(old.stopped)
            XCTAssertTrue(library.renderers.first === old)
            try await accepted(request)
            XCTAssertTrue(old.stopped)
            let current = try XCTUnwrap(library.renderers.first)
            XCTAssertEqual(current.gif != nil, nativeGIF)
            XCTAssertEqual(current.web != nil, !nativeGIF)
            XCTAssertFalse(current.hasTransitionStill)
        }
    }

    func testImageAndGIFPauseRetainViewsAndReconcileDisplaySlots() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let wallpaper = try animatedGIF(fixture)
        var screens = [fixture.screen]
        let library = fixture.library(screens: { screens })
        defer { library.stop() }
        library.allDisplays = true
        try await accepted(library.apply(fixture.image))
        let imageRenderer = try XCTUnwrap(library.renderers.first)
        let image = try XCTUnwrap(imageRenderer.window.contentView as? NSImageView)
        library.manuallyPaused = true
        XCTAssertTrue(imageRenderer.hasFrozenDesktop)
        XCTAssertTrue(imageRenderer.window.isVisible)
        XCTAssertTrue(imageRenderer.window.contentView === image)
        let automatic = library.apply(fixture.image, source: .automatic)
        XCTAssertTrue(library.renderers.first === imageRenderer)
        let explicit = library.apply(wallpaper)
        try await accepted(explicit)
        guard case .superseded = await automatic.outcome else {
            return XCTFail("Expected supersession")
        }
        XCTAssertTrue(imageRenderer.stopped)
        XCTAssertFalse(library.manuallyPaused)
        let renderer = try XCTUnwrap(library.renderers.first)
        let gif = try XCTUnwrap(renderer.gif)
        for _ in 0..<100 where gif.view.image == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        let first = try XCTUnwrap(gif.view.image)
        for _ in 0..<100 where gif.view.image === first {
            try await Task.sleep(for: .milliseconds(10))
        }
        let second = try XCTUnwrap(gif.view.image)
        XCTAssertFalse(first === second)
        library.manuallyPaused = true
        library.systemSleep()
        library.systemWake()
        library.finishWakeTransition()
        XCTAssertTrue(renderer.paused)
        screens.append(fixture.screen)
        library.displaysChanged()
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertEqual(library.renderers.count, 2)
        let added = try XCTUnwrap(library.renderers.last)
        XCTAssertTrue(added.hasFrozenDesktop)
        for _ in 0..<100 where added.gif?.view.image == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        let addedImage = try XCTUnwrap(added.gif?.view.image)
        let pausedCPU = Benchmark.cpuSeconds()
        for _ in 0..<4 {
            try await Task.sleep(for: .milliseconds(180))
            XCTAssertTrue(gif.view.image === second)
            XCTAssertTrue(added.gif?.view.image === addedImage)
        }
        let pausedMilliseconds = (Benchmark.cpuSeconds() - pausedCPU) * 1000
        screens.removeLast()
        library.displaysChanged()
        XCTAssertTrue(added.stopped)
        XCTAssertFalse(added.hasLiveResources)
        library.manuallyPaused = false
        XCTAssertTrue(gif.view.image === second)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertTrue(gif.view.image === second)
        for _ in 0..<100 where gif.view.image === second {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(gif.view.image === second)
        let playingCPU = Benchmark.cpuSeconds()
        var current = gif.view.image
        var replacements = 0
        for _ in 0..<4 {
            try await Task.sleep(for: .milliseconds(180))
            if gif.view.image !== current { replacements += 1 }
            current = gif.view.image
        }
        XCTAssertGreaterThan(replacements, 0)
        let playingMilliseconds = (Benchmark.cpuSeconds() - playingCPU) * 1000
        print(
            "Wupsy GIF in 720 ms: playing=\(replacements) replacements, \(playingMilliseconds) ms CPU; paused=0 replacements, \(pausedMilliseconds) ms CPU"
        )
        library.manuallyPaused = true
        library.stop()
        XCTAssertFalse(renderer.hasLiveResources)
        XCTAssertNil(gif.view.image)
    }

    func testRecordedWakeTopologyPreservesBothPausedGIFs() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let wallpaper = try animatedGIF(fixture)
        var ids: [UInt32] = [2, 5]
        let library = fixture.library(
            screens: { ids.map { _ in fixture.screen } },
            displaySlotID: { _, index in .number(ids[index]) })
        defer { library.stop() }
        library.allDisplays = true
        try await accepted(library.apply(wallpaper))
        let original = library.renderers
        let players = try original.map { try XCTUnwrap($0.gif) }
        for _ in 0..<100 where players.contains(where: { $0.view.image == nil }) {
            try await Task.sleep(for: .milliseconds(10))
        }
        let first = players.map { $0.view.image }
        for _ in 0..<100 where zip(players, first).contains(where: { $0.view.image === $1 }) {
            try await Task.sleep(for: .milliseconds(10))
        }
        library.manuallyPaused = true
        let frozenFrames = players.map(\.lastFrame)
        let frozenRemaining = players.map { $0.frameEnd - $0.position }
        let images = players.map { $0.view.image }
        XCTAssertFalse(zip(first, images).contains(where: { $0 === $1 }))

        library.systemSleep()
        library.screenSleep()
        ids = [12]
        library.displaysChanged()
        XCTAssertTrue(library.renderers.isEmpty)
        XCTAssertTrue(original.allSatisfy { !$0.stopped && !$0.window.isVisible })
        library.screenWake()
        library.systemWake()
        XCTAssertTrue(library.renderers.isEmpty)
        for targets: [UInt32] in [[2], [2, 5], [2], [2, 5]] {
            ids = targets
            library.displaysChanged()
            XCTAssertEqual(library.renderers.map(\.desktopSlotID), targets.map { .number($0) })
            XCTAssertTrue(library.renderers.first === original[0])
            if targets.count == 2 {
                XCTAssertTrue(library.renderers.last === original[1])
            } else {
                XCTAssertFalse(original[1].window.isVisible)
            }
        }
        library.finishWakeTransition()
        XCTAssertEqual(players.map(\.lastFrame), frozenFrames)
        XCTAssertEqual(players.map { $0.frameEnd - $0.position }, frozenRemaining)
        XCTAssertTrue(zip(players, images).allSatisfy { $0.view.image === $1 })
        XCTAssertTrue(library.manuallyPaused)
        XCTAssertTrue(library.renderers.allSatisfy { $0.window.isVisible && !$0.stopped })
    }

    func testWakeTransitionHandlesNewAndRemovedSlotsAndResumesWithoutManualPause() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        var ids: [UInt32] = [2]
        let library = fixture.library(
            screens: { ids.map { _ in fixture.screen } },
            displaySlotID: { _, index in .number(ids[index]) })
        defer { library.stop() }
        library.allDisplays = true
        try await accepted(library.apply(fixture.image))
        let original = try XCTUnwrap(library.renderers.first)
        let view = original.window.contentView
        for returnID: UInt32 in [2, 2, 5] {
            library.systemSleep()
            ids = []
            library.displaysChanged()
            library.systemWake()
            XCTAssertTrue(library.renderers.isEmpty)
            XCTAssertFalse(original.stopped)
            ids = [returnID]
            library.displaysChanged()
            if returnID == 2 {
                XCTAssertTrue(library.renderers.first === original)
                XCTAssertTrue(original.paused)
                XCTAssertTrue(original.window.contentView === view)
            } else {
                XCTAssertTrue(library.renderers.isEmpty)
            }
            library.finishWakeTransition()
            XCTAssertEqual(library.playbackStatus, .playing(displayCount: 1))
            XCTAssertEqual(library.renderers.first?.desktopSlotID, .number(returnID))
        }
        XCTAssertTrue(original.stopped)
        XCTAssertFalse(original.hasLiveResources)
        let replacement = try XCTUnwrap(library.renderers.first)
        ids = []
        library.displaysChanged()
        XCTAssertTrue(replacement.stopped)
    }

    func testParkedSlotsAreReleasedOnStopApplyAndCriticalPressure() async throws {
        for action in ["stop", "apply", "pressure"] {
            let fixture = try Fixture()
            defer { fixture.cleanUp() }
            var screens = [fixture.screen]
            let library = fixture.library(screens: { screens })
            defer { library.stop() }
            try await accepted(library.apply(fixture.image))
            let original = try XCTUnwrap(library.renderers.first)
            library.manuallyPaused = true
            library.systemSleep()
            screens = []
            library.displaysChanged()
            XCTAssertFalse(original.stopped)
            XCTAssertTrue(original.hasLiveResources)
            screens = [fixture.screen]
            switch action {
            case "stop":
                library.stop()
                library.systemWake()
            case "apply":
                let request = library.apply(fixture.secondImage)
                library.systemWake()
                try await accepted(request)
                XCTAssertEqual(library.active?.id, fixture.secondImage.id)
            default:
                library.handleCriticalMemoryPressure()
                library.systemWake()
                library.finishWakeTransition()
            }
            XCTAssertTrue(original.stopped)
            XCTAssertFalse(original.hasLiveResources)
            XCTAssertFalse(library.renderers.contains { $0 === original })
        }
    }

    private func animatedGIF(_ fixture: Fixture) throws -> Wallpaper {
        let url = try fixture.store.file("frames.gif", bytes: Data())
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithURL(
                url as CFURL, "com.compuserve.gif" as CFString, 3, nil))
        for (color, delay) in [(NSColor.red, 0.2), (.green, 0.65), (.blue, 0.4)] {
            let frame = NSImage(size: CGSize(width: 8, height: 8), flipped: false) { rect in
                color.setFill()
                rect.fill()
                return true
            }
            let image = try XCTUnwrap(frame.cgImage(forProposedRect: nil, context: nil, hints: nil))
            CGImageDestinationAddImage(
                destination, image,
                [
                    kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]
                ] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return try WallpaperImporter.resolve(url)
    }

    func testParticleDesktopRepeatedPauseSwitchStopWhenRequested() async throws {
        guard let directory = ProcessInfo.processInfo.environment["WUPSY_PRT4A_FIXTURES"],
            PresentationWindows.isRequired
        else { throw XCTSkip("Isolated PRT4a fixture and physical presentation required") }
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let input = URL(fileURLWithPath: directory).appendingPathComponent("scenes")
        let animated = try WallpaperImporter.resolve(input.appendingPathComponent("orbit"))
        let still = try WallpaperImporter.resolve(input.appendingPathComponent("static"))
        let library = fixture.library()
        defer { library.stop() }
        let start = ContinuousClock.now
        for cycle in 1...3 {
            let windows = PresentationWindows()
            defer { windows.restore() }
            try await accepted(library.apply(animated))
            let renderer = try XCTUnwrap(library.renderers.first)
            let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
            await windows.establish(renderer.window, "particle desktop start")
            let observer = PresentationObserver(player)
            await windows.require(
                "particle desktop start", observer: observer,
                attempts: 25, interval: .milliseconds(80)
            ) {
                observer.counts.confirmed > 0
            }
            // require detaches its observer. Let the desktop settle before comparing the clock.
            library.manuallyPaused = true
            try await Task.sleep(for: .milliseconds(250))
            let pausedObserver = PresentationObserver(player)
            let frozen = player.elapsed
            XCTAssertTrue(renderer.window.isVisible)
            XCTAssertTrue(renderer.scene === player)
            try await Task.sleep(for: .milliseconds(120))
            XCTAssertEqual(player.elapsed, frozen)
            XCTAssertEqual(pausedObserver.counts.submitted, 0)
            pausedObserver.detach()
            library.manuallyPaused = false
            let resumed = PresentationObserver(player)
            await windows.require(
                "particle desktop resume", observer: resumed,
                attempts: 25, interval: .milliseconds(80)
            ) {
                resumed.counts.confirmed > 0
            }
            XCTAssertGreaterThan(player.elapsed, frozen)
            try await accepted(library.apply(still))
            XCTAssertTrue(renderer.stopped)
            XCTAssertFalse(renderer.hasLiveResources)
            let staticRenderer = try XCTUnwrap(library.renderers.first)
            let staticPlayer = try XCTUnwrap(staticRenderer.scene as? WSSStaticPlayer)
            await windows.establish(staticRenderer.window, "particle desktop still")
            XCTAssertEqual(staticPlayer.rendererStatus, .onDemand)
            XCTAssertTrue(staticPlayer.view.isPaused)
            let staticObserver = PresentationObserver(staticPlayer)
            staticPlayer.view.draw()
            await windows.require(
                "particle desktop still", observer: staticObserver,
                attempts: 25, interval: .milliseconds(80)
            ) {
                staticObserver.counts.confirmed > 0
            }
            library.stop()
            XCTAssertFalse(staticRenderer.window.isVisible)
            XCTAssertFalse(staticRenderer.hasLiveResources)
            XCTAssertTrue(library.renderers.isEmpty)
            print(
                "PRT4a desktop cycle \(cycle): presented start/resume/still \(observer.counts.confirmed)/\(resumed.counts.confirmed)/\(staticObserver.counts.confirmed)"
            )
        }
        print("PRT4a desktop: 3 animated/static switches and stops, \(start.duration(to: .now))")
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
        let image: Wallpaper
        let secondImage: Wallpaper
        let staticScene: Wallpaper
        let animatedScene: Wallpaper

        init() throws {
            guard let display = NSScreen.main else { throw XCTSkip("Desktop display required") }
            screen = display
            try store.setUpWithError()
            try scenes.setUpWithError()
            store.defaults.set(false, forKey: "conserve")
            store.defaults.set(false, forKey: "pauseOnBattery")
            store.defaults.set(
                SceneRenderResolution.standard.rawValue, forKey: SceneRenderResolution.preferenceKey
            )
            image = try WallpaperImporter.resolve(store.file("a.png", bytes: scenes.png()))
            secondImage = try WallpaperImporter.resolve(store.file("c.png", bytes: scenes.png()))
            staticScene = try WallpaperImporter.resolve(scenes.fixture(name: "Static"))
            animatedScene = try WallpaperImporter.resolve(
                scenes.fixture(scenes.document(clouds: true), name: "Animated"))
            try store.save([image, secondImage, staticScene, animatedScene])
        }

        @MainActor func library(
            screens: (() -> [NSScreen])? = nil,
            displaySlotID:
                @escaping @MainActor (NSScreen, Int) -> DesktopPerformancePanel.DisplayID = {
                    screen, _ in DesktopPerformancePanel.DisplayID(screen)
                },
            rendererStart: @escaping @MainActor (Renderer, Int) throws -> Void = { renderer, _ in
                renderer.setPaused(false)
            },
            scenePreparation: @escaping (Wallpaper) async throws -> PreparedScenePlayback = {
                try await ScenePlayback.prepare(for: $0)
            }
        ) -> Library {
            Library(
                maintenance: MaintenanceCoordinator(), storage: store.storage,
                defaults: store.defaults,
                restoreOnLaunch: false, targetScreens: screens ?? { [screen] },
                displaySlotID: displaySlotID,
                rendererStart: rendererStart, scenePreparation: scenePreparation)
        }

        func cleanUp() {
            try? scenes.tearDownWithError()
            try? store.tearDownWithError()
        }
    }
}
