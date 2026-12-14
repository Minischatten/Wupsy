import AppKit
import XCTest

@testable import Wupsy

@MainActor final class WSSPreviewPresentationTests: XCTestCase {
    var fixtures: WSSEditorLivePreviewTests!
    override func setUp() async throws {
        fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
    }
    override func tearDown() async throws { try await fixtures.tearDown() }
    func hosted(_ doc: WSSEditorDocument) -> (WSSPreviewHost, NSWindow) {
        let host = WSSPreviewHost(document: doc)
        host.update(doc)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 220),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        return (host, window)
    }
    // A preview restarts in another window only after macOS reports that window visible,
    // so tests that expect playback after a move establish both windows, also without
    // the strict presentation setting.
    func settle() async throws { try await Task.sleep(nanoseconds: 40_000_000) }
    func testExpandedPlaybackButtonStaysIconOnlyAcrossTogglesAndTransfers() async throws {
        let doc = WSSEditorDocument(project: try await fixtures.project("WSS-Flow-v1"))
        let (host, window) = hosted(doc)
        defer {
            doc.close()
            window.close()
        }
        XCTAssertEqual(
            EditorText.playPreview.localized(language: "de"), "Live-Vorschau wiedergeben")
        XCTAssertEqual(
            EditorText.pausePreview.localized(language: "de"), "Live-Vorschau pausieren")
        XCTAssertEqual(EditorText.playPreview.localized(language: "en"), "Play live preview")
        XCTAssertEqual(EditorText.pausePreview.localized(language: "en"), "Pause live preview")

        host.interfaceMetrics = WupsyMetrics(scale: .largest)
        for width: CGFloat in [850, 480] {
            host.expand()
            let enlarged = try XCTUnwrap(host.expandedWindow)
            let content = try XCTUnwrap(enlarged.contentView)
            enlarged.setContentSize(NSSize(width: width, height: 360))
            content.layoutSubtreeIfNeeded()
            let initialLabel =
                doc.playing ? EditorText.pausePreview.text : EditorText.playPreview.text
            let play = try XCTUnwrap(
                content.subviews.compactMap { $0 as? NSButton }.first { $0.toolTip == initialLabel }
            )
            let size = play.frame.size
            for _ in 0..<4 {
                let label = doc.playing ? EditorText.pausePreview.text : EditorText.playPreview.text
                XCTAssertEqual(play.title, "")
                XCTAssertEqual(play.imagePosition, .imageOnly)
                XCTAssertEqual(play.toolTip, label)
                XCTAssertEqual(play.accessibilityLabel(), label)
                XCTAssertEqual(play.image?.accessibilityDescription, label)
                XCTAssertEqual(play.frame.size, size)
                let playing = doc.playing
                play.performClick(nil)
                XCTAssertEqual(doc.playing, !playing)
                content.layoutSubtreeIfNeeded()
            }
            host.restore()
            XCTAssertNil(host.expandedWindow)
            doc.playing.toggle()
            host.update(doc)
        }
    }

    func testPlayingExpansionReusesExactSurfacePlayerResourcesAndTimeline() async throws {
        let loaded = try await fixtures.project("WSS-Flow-v1")
        let doc = WSSEditorDocument(project: loaded)
        let (host, window) = hosted(doc)
        defer {
            doc.close()
            window.close()
        }
        let windows = PresentationWindows()
        defer {
            windows.restore()
            XCTAssertEqual(window.level, .normal)
        }
        await windows.establish(window, "editor")
        try await settle()
        let player = try XCTUnwrap(host.surface.player)
        let before = player.elapsed
        try await settle()
        XCTAssertGreaterThan(player.elapsed, before)  // Small preview works before expansion.
        let model = doc.state.workingModel
        let canvas = doc.canvasModel
        let time = player.elapsed
        let surface = host.surface
        host.expand()
        await windows.establish(host.expandedWindow, "enlarged preview")
        try await settle()
        let large = try XCTUnwrap(host.expandedWindow)
        XCTAssertTrue(doc.previewExpanded)
        XCTAssertTrue(host.surface === surface)
        XCTAssertTrue(host.surface.player === player)
        XCTAssertTrue(player.resources === loaded.resources)
        XCTAssertTrue(surface.window === large)
        XCTAssertEqual(
            surface.bounds.width / surface.bounds.height,
            CGFloat(loaded.scene.width) / CGFloat(loaded.scene.height), accuracy: 0.00001)
        XCTAssertFalse(host.subviews.contains { $0 === surface })
        XCTAssertGreaterThanOrEqual(player.elapsed, time)
        XCTAssertFalse(player.view.isPaused)
        let playingLarge = player.elapsed
        try await settle()
        XCTAssertGreaterThan(player.elapsed, playingLarge)
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertEqual(doc.canvasModel, canvas)
        XCTAssertFalse(doc.isDirty)
        XCTAssertTrue(doc.playing)
        host.restore()
        await windows.establish(window, "embedded preview")
        try await settle()
        XCTAssertNil(host.expandedWindow)
        XCTAssertFalse(large.isVisible)
        XCTAssertNil(large.contentView)
        XCTAssertTrue(surface.superview === host)
        XCTAssertTrue(surface.player === player)
        XCTAssertGreaterThanOrEqual(player.elapsed, playingLarge)
        XCTAssertFalse(player.view.isPaused)
        XCTAssertFalse(doc.previewExpanded)
        XCTAssertEqual(window.childWindows?.count ?? 0, 0)
    }
    func testAnimatedStarfieldRestartsDrawingAcrossPreviewWindows() async throws {
        let loaded = try await fixtures.project("WSS-Starfield-Shooting-Stars-v1")
        let doc = WSSEditorDocument(project: loaded)
        let (host, window) = hosted(doc)
        defer {
            doc.close()
            window.close()
        }
        let windows = PresentationWindows()
        defer {
            windows.restore()
            XCTAssertEqual(window.level, .normal)
        }
        await windows.establish(window, "editor")
        let surface = host.surface
        let initial = try XCTUnwrap(surface.player)
        XCTAssertTrue(initial.resources.scene.isAnimated)
        func requireFrames(_ player: WSSStaticPlayer) async throws {
            let metrics = try XCTUnwrap(player.startMeasuring())
            let target = metrics.snapshot().frames + 3
            for _ in 0..<200 where metrics.snapshot().frames < target {
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertGreaterThanOrEqual(metrics.snapshot().frames, target)
        }
        try await requireFrames(initial)
        surface.transferPresentation {}
        XCTAssertTrue(surface.player === initial)

        for expanded in [true, false] {
            let time = initial.elapsed
            let oldView = initial.view
            let start = ProcessInfo.processInfo.systemUptime
            if expanded { host.expand() } else { host.restore() }
            await windows.establish(
                host.expandedWindow ?? window, expanded ? "enlarged preview" : "embedded preview")
            for _ in 0..<120 where initial.view === oldView {
                PresentationWindows.processEvents()
                try await Task.sleep(for: .milliseconds(20))
            }
            let player = try XCTUnwrap(surface.player)
            let elapsed = player.elapsed
            XCTAssertTrue(host.surface === surface)
            XCTAssertTrue(surface.window === (expanded ? host.expandedWindow : window))
            XCTAssertTrue(player.view.window === surface.window)
            XCTAssertTrue(player === initial)
            XCTAssertFalse(player.view === oldView)
            XCTAssertNil(oldView.delegate)
            XCTAssertNil(oldView.superview)
            XCTAssertTrue(player.resources === initial.resources)
            XCTAssertGreaterThanOrEqual(elapsed, time)
            XCTAssertLessThanOrEqual(elapsed, time + (ProcessInfo.processInfo.systemUptime - start))
            XCTAssertTrue(doc.playing)
            XCTAssertFalse(player.view.isPaused)
            try await requireFrames(player)
            host.update(doc)
            XCTAssertTrue(surface.player === player)
        }
    }
    /// A puddle whose drain moves the surface is the only animated content of these scenes.
    /// Its preview must draw again after every move between the editor and the large preview.
    func testAnimatedDrainKeepsDrawingAcrossRepeatedPreviewWindows() async throws {
        for name in ["WSS-Slime-Drain-Mask-Variants-v1", "WSS-Slime-Drain-Mask-Floor-v1"] {
            let loaded = try await fixtures.project(name)
            let doc = WSSEditorDocument(project: loaded)
            let (host, window) = hosted(doc)
            defer {
                doc.close()
                window.close()
            }
            let windows = PresentationWindows()
            defer {
                windows.restore()
                XCTAssertEqual(window.level, .normal, name)
            }
            await windows.establish(window, "editor \(name)")
            let surface = host.surface
            let initial = try XCTUnwrap(surface.player)
            XCTAssertTrue(initial.resources.movingDrain, name)
            func requireFrames(_ player: WSSStaticPlayer) async throws {
                let metrics = try XCTUnwrap(player.startMeasuring())
                let target = metrics.snapshot().frames + 3
                for _ in 0..<300 where metrics.snapshot().frames < target {
                    try await Task.sleep(for: .milliseconds(10))
                }
                XCTAssertGreaterThanOrEqual(metrics.snapshot().frames, target, name)
            }
            try await requireFrames(initial)
            for expanded in [true, false, true, false, true, false] {
                let time = initial.elapsed
                let oldView = initial.view
                if expanded { host.expand() } else { host.restore() }
                await windows.establish(
                    host.expandedWindow ?? window,
                    "\(expanded ? "enlarged" : "embedded") preview \(name)")
                for _ in 0..<120 where initial.view === oldView {
                    PresentationWindows.processEvents()
                    try await Task.sleep(for: .milliseconds(20))
                }
                let player = try XCTUnwrap(surface.player)
                // A running view can stop receiving draw callbacks after the move, so a new
                // one takes over with the same prepared resources and the same time line.
                XCTAssertTrue(player === initial, name)
                XCTAssertFalse(player.view === oldView, name)
                XCTAssertNil(oldView.superview, name)
                XCTAssertTrue(player.resources === initial.resources, name)
                XCTAssertGreaterThanOrEqual(player.elapsed, time, name)
                XCTAssertFalse(player.view.isPaused, name)
                try await requireFrames(player)
                XCTAssertGreaterThan(player.elapsed, time, name)
                host.update(doc)
            }
            XCTAssertTrue(surface.window === window)
        }
    }

    /// A deliberately paused drain animation stays paused and keeps its time across the moves.
    func testPausedDrainStaysPausedAcrossPreviewWindows() async throws {
        let doc = WSSEditorDocument(
            project: try await fixtures.project("WSS-Slime-Drain-Mask-Floor-v1"))
        doc.playing = false
        let (host, window) = hosted(doc)
        defer {
            doc.close()
            window.close()
        }
        try await settle()
        let surface = host.surface
        let player = try XCTUnwrap(surface.player)
        let frozen = player.elapsed
        for _ in 0..<2 {
            host.expand()
            try await settle()
            XCTAssertTrue(surface.player?.view.isPaused ?? false)
            XCTAssertEqual(surface.player?.elapsed ?? -1, frozen, accuracy: 0.0001)
            host.restore()
            try await settle()
            XCTAssertTrue(surface.player?.view.isPaused ?? false)
            XCTAssertEqual(surface.player?.elapsed ?? -1, frozen, accuracy: 0.0001)
            XCTAssertFalse(doc.playing)
        }
    }

    func testStormVisibilityRestartsPreviewWithPreparedRenderer() async throws {
        let doc = WSSEditorDocument(project: try await fixtures.project("WSS-Storm-v1"))
        let (host, window) = hosted(doc)
        defer {
            doc.close()
            window.close()
        }
        let id = try XCTUnwrap(doc.identity.layers.first?.id)
        let initial = try XCTUnwrap(host.surface.player)
        let storm = try XCTUnwrap(initial.resources.storm)
        try doc.toggleVisibility(id)
        await doc.waitForPreview()
        host.update(doc)
        XCTAssertTrue(host.surface.player === initial)
        XCTAssertTrue(initial.view.isPaused)
        let time = initial.elapsed

        try doc.toggleVisibility(id)
        await doc.waitForPreview()
        host.update(doc)
        let visible = try XCTUnwrap(host.surface.player)
        XCTAssertFalse(visible === initial)
        XCTAssertNil(initial.view.delegate)
        XCTAssertTrue(visible.resources.storm === storm)
        XCTAssertGreaterThanOrEqual(visible.elapsed, time)
        XCTAssertFalse(visible.view.isPaused)
        let metrics = try XCTUnwrap(visible.startMeasuring())
        let target = metrics.snapshot().frames + 3
        for _ in 0..<150 where metrics.snapshot().frames < target {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertGreaterThanOrEqual(metrics.snapshot().frames, target)
    }

    func testPausedExpansionAndNativeClosePreserveFrozenTime() async throws {
        let doc = WSSEditorDocument(
            project: try await fixtures.project("WSS-Ripple-v1"))
        doc.playing = false
        let (host, window) = hosted(doc)
        defer {
            doc.close()
            window.close()
        }
        try await settle()
        let player = try XCTUnwrap(host.surface.player)
        let frozen = player.elapsed
        host.expand()
        try await settle()
        let large = try XCTUnwrap(host.expandedWindow)
        XCTAssertTrue(host.surface.player === player)
        XCTAssertEqual(player.elapsed, frozen)
        XCTAssertTrue(player.view.isPaused)
        XCTAssertFalse(doc.playing)
        large.performClose(nil)
        try await settle()
        XCTAssertNil(host.expandedWindow)
        XCTAssertTrue(host.surface.player === player)
        XCTAssertEqual(player.elapsed, frozen)
        XCTAssertTrue(player.view.isPaused)
        XCTAssertFalse(doc.previewExpanded)
        XCTAssertFalse(doc.isDirty)
    }
    func testExpandedWorkingResourcesUpdateAndSelectionDoesNotFilterEffects() async throws {
        let doc = WSSEditorDocument(project: try await fixtures.project("WSS-Flow-Ripple-v1"))
        let (host, window) = hosted(doc)
        defer {
            doc.close()
            window.close()
        }
        try await settle()
        host.expand()
        let originalPlayer = try XCTUnwrap(host.surface.player)
        let original = doc.previewResources.scene.imageLayers.map(\.effects)
        for row in doc.structureRows {
            doc.select(row.id)
            host.update(doc)
            XCTAssertTrue(host.surface.player === originalPlayer)
            XCTAssertEqual(
                host.surface.player?.resources.scene.imageLayers.map(\.effects), original)
            XCTAssertFalse(doc.isDirty)
        }
        let layer = try XCTUnwrap(doc.identity.layers.first { $0.effects.count == 2 })
        doc.select(.effect(layer.id, layer.effects[1]))
        let address = try XCTUnwrap(doc.effectAddress)
        try doc.setParameter(.rippleAmplitude, at: address, value: 24)
        await doc.waitForPreview()
        host.update(doc)
        let updated = try XCTUnwrap(host.surface.player)
        XCTAssertTrue(updated.resources === doc.previewResources)
        XCTAssertNotNil(updated.resources.flow)
        XCTAssertNil(originalPlayer.view.delegate)
        XCTAssertTrue(host.surface.window === host.expandedWindow)
        host.restore()
        XCTAssertTrue(host.surface.player === updated)
        XCTAssertEqual(
            updated.resources.scene.imageLayers.map(\.effects),
            doc.workingScene.imageLayers.map(\.effects))
    }
    func testDocumentCloseStopsExpandedPlayerAndReleasesPresentation() async throws {
        let doc = WSSEditorDocument(
            project: try await fixtures.project("WSS-Ripple-v1"))
        let (host, window) = hosted(doc)
        defer { window.close() }
        try await settle()
        host.expand()
        let large = try XCTUnwrap(host.expandedWindow)
        var player = host.surface.player
        weak let released = player
        XCTAssertNotNil(player?.resources.ripple)
        doc.close()
        XCTAssertNil(host.expandedWindow)
        XCTAssertFalse(large.isVisible)
        XCTAssertNil(large.contentView)
        XCTAssertNil(host.surface.player)
        XCTAssertNil(player?.view.delegate)
        XCTAssertNil(doc.togglePreviewExpansion)
        XCTAssertFalse(doc.previewExpanded)
        player = nil
        XCTAssertNil(released)
        host.shutdown()
    }
    func testActualWorkspaceExpandActionUsesAlreadyRunningSmallPlayer() async throws {
        let doc = WSSEditorDocument(project: try await fixtures.project("WSS-Flow-v1"))
        let controller = WSSEditorWindowController(document: doc, onClose: {})
        defer {
            doc.close()
            controller.close()
        }
        controller.showWindow(nil)
        let window = try XCTUnwrap(controller.window)
        let level = window.level
        let windows = PresentationWindows()
        defer {
            windows.restore()
            XCTAssertEqual(window.level, level)
        }
        await windows.establish(window, "workspace")
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        func host(_ view: NSView) -> WSSPreviewHost? {
            if let value = view as? WSSPreviewHost { return value }
            return view.subviews.lazy.compactMap { host($0) }.first
        }
        for _ in 0..<5 { try await settle() }
        let presentation = try XCTUnwrap(host(try XCTUnwrap(controller.window?.contentView)))
        let player = try XCTUnwrap(presentation.surface.player)
        let before = player.elapsed
        try await settle()
        XCTAssertGreaterThan(player.elapsed, before)
        XCTAssertNotNil(doc.togglePreviewExpansion)
        doc.togglePreviewExpansion?()
        await windows.establish(presentation.expandedWindow, "enlarged preview")
        try await settle()
        XCTAssertTrue(presentation.surface.player === player)
        XCTAssertTrue(doc.previewExpanded)
        XCTAssertTrue(WSSEditorCoordinator.document(in: presentation.expandedWindow) === doc)
        XCTAssertFalse(player.view.isPaused)
        doc.togglePreviewExpansion?()
        await windows.establish(window, "embedded preview")
        try await settle()
        XCTAssertTrue(presentation.surface.player === player)
        XCTAssertFalse(doc.previewExpanded)
        XCTAssertFalse(doc.isDirty)
    }
    func testTransferPreservesTrailSessionAndClearsLocalPointer() async throws {
        let loaded = try await fixtures.project("WSS-Rain-v1")
        var model = loaded.document
        var trail = model.layers[0]
        trail.content = .trail(WSSTrailTests().configuration(), visible: true)
        model.layers.append(trail)
        try model.encoded().write(to: loaded.handle.entry)
        let project = try await WSSEditorProjectLoader().load(loaded.handle.wallpaper)
        let doc = WSSEditorDocument(project: project)
        // Freeze automatic trail advancement while testing presentation transfer.
        // A running nil-pointer frame legitimately resets manually seeded trail samples.
        doc.playing = false
        let (host, window) = hosted(doc)
        defer {
            doc.close()
            window.close()
        }
        try await settle()
        let player = try XCTUnwrap(host.surface.player)
        let index = model.layers.count - 1
        _ = try WSSPreviewTests().render(
            player.resources, size: CGSize(width: 64, height: 64), time: player.elapsed,
            trail: player.trailContext, pointer: SIMD2(10, 20))
        XCTAssertGreaterThan(player.trailContext.sampleCount(index: index), 0)
        host.expand()
        XCTAssertTrue(host.surface.player === player)
        XCTAssertNil(player.currentPointer())
        XCTAssertGreaterThan(player.trailContext.sampleCount(index: index), 0)
        host.restore()
        XCTAssertTrue(host.surface.player === player)
        XCTAssertNil(player.currentPointer())
        XCTAssertGreaterThan(player.trailContext.sampleCount(index: index), 0)
    }

}
