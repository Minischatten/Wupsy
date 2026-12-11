import AppKit
import XCTest

@testable import Wupsy

@MainActor final class WSSPreviewTimerTransferTests: XCTestCase {
    private let fixture = WSSEditorLivePreviewTests()

    override func setUp() async throws { try await fixture.setUp() }
    override func tearDown() async throws { try await fixture.tearDown() }

    private func open(_ document: WSSEditorDocument) -> (WSSPreviewHost, NSWindow) {
        let host = WSSPreviewHost(document: document)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 330),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.center()
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        return (host, window)
    }

    private func checkFrames(
        _ player: WSSStaticPlayer, in window: NSWindow, windows: PresentationWindows,
        requirePresentation: Bool, _ phase: String
    ) async throws {
        let metrics = try XCTUnwrap(player.startMeasuring())
        let before = metrics.snapshot().frames
        let previous = player.onFrameEncoded
        var encoded = 0
        player.onFrameEncoded = { [weak player] time, command, texture in
            previous?(time, command, texture)
            if let player, !player.view.isPaused, !player.view.enableSetNeedsDisplay {
                encoded += 1
            }
        }
        defer { player.onFrameEncoded = previous }
        await windows.establish(window, phase)
        var presented = false
        for _ in 0..<120 {
            PresentationWindows.processEvents()
            if requirePresentation,
                (player.performanceSnapshot()?.frameWindow?.confirmedPresentations ?? 0) > 0
            {
                presented = true
            }
            if encoded >= 3, metrics.snapshot().frames >= before + 3,
                !requirePresentation || presented
            {
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail(
            "\(phase): encoded=\(encoded), completed=\(metrics.snapshot().frames - before), presented=\(presented)"
        )
    }

    func testRippleTransfersRenewOnlyTheContinuousView() async throws {
        guard PresentationWindows.isRequired else {
            throw XCTSkip("Requires a visible Metal test window")
        }
        let project = try await fixture.project("WSS-Ripple-v1")
        let doc = WSSEditorDocument(project: project)
        let (host, window) = open(doc)
        let windows = PresentationWindows()
        defer {
            windows.restore()
            host.shutdown()
            window.close()
            doc.close()
        }
        let surface = host.surface
        let player = try XCTUnwrap(surface.player)
        let resources = player.resources
        let initialTime = player.elapsed

        try await checkFrames(
            player, in: window, windows: windows, requirePresentation: true, "embedded")
        final class ReleasedView {
            weak var view: NSView?
            init(_ view: NSView) { self.view = view }
        }
        var previousViews: [ReleasedView] = []
        let preparedBytes = player.diagnostics.textureBytes
        for expanded in [true, false, true, false] {
            let view = player.view
            previousViews.append(ReleasedView(view))
            let before = player.elapsed
            if expanded { host.expand() } else { host.restore() }
            let target = expanded ? try XCTUnwrap(host.expandedWindow) : window
            XCTAssertTrue(surface.player === player)
            XCTAssertTrue(player.view === view)
            XCTAssertTrue(view.window === target)
            XCTAssertTrue(view.isPaused, "Do not rearm on the synchronous transfer stack")
            XCTAssertFalse(view.enableSetNeedsDisplay)
            XCTAssertGreaterThanOrEqual(player.elapsed, before)
            try await checkFrames(
                player, in: target, windows: windows, requirePresentation: !expanded,
                "after transfer")
            XCTAssertTrue(surface.player === player)
            XCTAssertTrue(player.resources === resources)
            XCTAssertFalse(player.view === view)
            XCTAssertTrue(player.view.window === target)
            XCTAssertNil(view.delegate)
            XCTAssertNil(view.superview)
            XCTAssertFalse(player.view.isPaused)
            if expanded {
                // App-scoped notifications only. The physical display stays awake.
                let workspace = NSWorkspace.shared.notificationCenter
                workspace.post(
                    name: NSWorkspace.screensDidSleepNotification, object: NSWorkspace.shared)
                XCTAssertTrue(player.view.isPaused)
                let frozen = player.elapsed
                XCTAssertEqual(player.elapsed, frozen)
                workspace.post(
                    name: NSWorkspace.screensDidWakeNotification, object: NSWorkspace.shared)
                XCTAssertFalse(player.view.isPaused)
                XCTAssertGreaterThanOrEqual(player.elapsed, frozen)
                try await checkFrames(
                    player, in: target, windows: windows, requirePresentation: false,
                    "after injected wake")
            }
        }
        XCTAssertGreaterThanOrEqual(player.elapsed, initialTime)
        XCTAssertEqual(player.diagnostics.textureBytes, preparedBytes)
        for _ in 0..<120 where previousViews.contains(where: { $0.view != nil }) {
            PresentationWindows.processEvents()
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(previousViews.allSatisfy { $0.view == nil })
        let currentView = player.view
        surface.transferPresentation {}
        XCTAssertTrue(player.view === currentView)
        XCTAssertFalse(currentView.isPaused)
        // A second transfer can supersede a queued restart before the main actor yields.
        host.expand()
        host.restore()
        XCTAssertTrue(player.view.isPaused)
        doc.playing = false
        host.update(doc)
        let frozen = player.elapsed
        await Task.yield()
        XCTAssertTrue(player.view.isPaused)
        host.expand()
        host.restore()
        XCTAssertTrue(surface.player === player)
        XCTAssertTrue(player.view.isPaused)
        XCTAssertTrue(player.view.enableSetNeedsDisplay)
        XCTAssertEqual(player.elapsed, frozen)
        surface.stepFrame(.forward)
        XCTAssertEqual(player.elapsed, frozen + 1.0 / 30, accuracy: 1e-8)
        doc.playing = true
        host.update(doc)
        XCTAssertFalse(player.view.isPaused)
        try await checkFrames(
            player, in: window, windows: windows, requirePresentation: true,
            "play after single step")
        if PresentationWindows.isRequired { XCTAssertFalse(player.resumeAtEditorStep) }
    }

    func testSyntheticComparisonLibraryAcrossWindows() async throws {
        guard PresentationWindows.isRequired,
            let directory = ProcessInfo.processInfo.environment["WUPSY_TRANSFER_FIXTURES"]
        else { throw XCTSkip("Requires the synthetic comparison library and visible windows") }
        for number in 1...10 {
            let name = String(format: "k9b-%02d", number)
            let root = URL(fileURLWithPath: directory).appendingPathComponent(name)
            let item = Wallpaper(
                title: name, path: root.appendingPathComponent("scene.wss.json").path,
                root: root.path, kind: .scene,
                managed: .init(directory: "WSS/" + name, entry: "scene.wss.json"),
                sceneSource: .nativeWSS)
            let project = try await WSSEditorProjectLoader().load(item)
            let doc = WSSEditorDocument(project: project)
            let (host, window) = open(doc)
            let windows = PresentationWindows()
            defer {
                windows.restore()
                host.shutdown()
                window.close()
                doc.close()
            }
            let surface = host.surface
            let player = try XCTUnwrap(surface.player)
            let resources = player.resources
            try await checkFrames(
                player, in: window, windows: windows, requirePresentation: false, name)
            for expanded in [true, false, true, false] {
                let oldView = player.view
                let time = player.elapsed
                if expanded { host.expand() } else { host.restore() }
                let target = expanded ? try XCTUnwrap(host.expandedWindow) : window
                try await checkFrames(
                    player, in: target, windows: windows, requirePresentation: false, name)
                XCTAssertTrue(surface.player === player, name)
                XCTAssertTrue(player.resources === resources, name)
                XCTAssertFalse(player.view === oldView, name)
                XCTAssertNil(oldView.delegate, name)
                XCTAssertNil(oldView.superview, name)
                XCTAssertGreaterThan(player.elapsed, time, name)
            }
        }
    }

    func testTransferWaitsForVisibilityNotificationAndThenLeavesItsStack() async throws {
        let project = try await fixture.project("WSS-Ripple-v1")
        let surface = WSSPreviewSurface(resources: project.resources, editorPlayback: true) {
            XCTFail($0)
        }
        let bounds = NSRect(x: 0, y: 0, width: 360, height: 260)
        let source = NSWindow(
            contentRect: bounds, styleMask: [.titled], backing: .buffered, defer: false)
        let target = VisibilityWindow(
            contentRect: bounds, styleMask: [.titled], backing: .buffered, defer: false)
        source.isReleasedWhenClosed = false
        target.isReleasedWhenClosed = false
        defer {
            surface.shutdown()
            source.close()
            target.close()
        }
        source.contentView = surface
        source.orderFrontRegardless()
        surface.setPlaying(true)
        let player = try XCTUnwrap(surface.player)
        XCTAssertFalse(player.view.isPaused)
        let oldView = player.view
        let before = player.elapsed
        let start = ProcessInfo.processInfo.systemUptime
        surface.transferPresentation {
            source.contentView = nil
            target.contentView = surface
            target.orderFrontRegardless()
        }
        XCTAssertTrue(player.view.isPaused)
        await Task.yield()
        XCTAssertTrue(
            player.view.isPaused, "An ordered window without confirmed visibility stays disarmed")
        XCTAssertEqual(
            player.elapsed - before, ProcessInfo.processInfo.systemUptime - start, accuracy: 0.02)
        XCTAssertTrue(player.view === oldView)

        target.reportedVisibility = [.visible]
        NotificationCenter.default.post(
            name: NSWindow.didChangeOcclusionStateNotification, object: target)
        XCTAssertTrue(player.view.isPaused, "Do not rearm on the notification stack")
        for _ in 0..<20 where player.view.isPaused { await Task.yield() }
        XCTAssertFalse(player.view.isPaused)
        XCTAssertTrue(surface.player === player)
        XCTAssertTrue(player.view.window === target)
        XCTAssertFalse(player.view === oldView)
    }

    private final class VisibilityWindow: NSWindow {
        var reportedVisibility: NSWindow.OcclusionState = []
        override var occlusionState: NSWindow.OcclusionState { reportedVisibility }
    }

    func testStaticSceneRemainsOnDemandAcrossTransfers() async throws {
        let project = try await fixture.project("WSS-Ripple-v1")
        let doc = WSSEditorDocument(project: project)
        defer { doc.close() }
        var model = doc.state.workingModel
        guard case .image(var image) = model.layers[0].content else {
            return XCTFail("Missing image")
        }
        image.effects = []
        model.layers[0].content = .image(image)
        var identity = doc.identity
        identity.layers[0].effects = []
        try doc.mutate(model, name: "Synthetic static scene", ids: identity)
        await doc.waitForPreview()
        let (host, window) = open(doc)
        defer {
            host.shutdown()
            window.close()
        }
        let player = try XCTUnwrap(host.surface.player)
        let view = player.view
        XCTAssertFalse(player.resources.isAnimated)
        host.expand()
        host.restore()
        XCTAssertTrue(host.surface.player === player)
        XCTAssertTrue(player.view === view)
        XCTAssertTrue(view.isPaused)
        XCTAssertTrue(view.enableSetNeedsDisplay)
    }
}
