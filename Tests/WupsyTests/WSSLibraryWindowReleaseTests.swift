import AppKit
import XCTest

@testable import Wupsy

/// Closing the main window releases the Library's live preview; opening it again
/// builds a new one for the current selection.
@MainActor final class WSSLibraryWindowReleaseTests: XCTestCase {
    private var helper: WSSEditorWorkspaceTests!
    override func setUp() async throws {
        helper = WSSEditorWorkspaceTests()
        try await helper.setUp()
    }
    override func tearDown() async throws { try await helper.tearDown() }

    @MainActor private final class Loads {
        var count = 0
        var running = 0
        var maximum = 0
        weak var resources: WSSStaticResources?
    }

    private func owner(
        _ loads: Loads, maintenance: MaintenanceCoordinator? = nil
    ) -> WSSLibraryPreviewOwner {
        WSSLibraryPreviewOwner(
            maintenance: maintenance,
            load: { item in
                loads.count += 1
                loads.running += 1
                loads.maximum = max(loads.maximum, loads.running)
                defer { loads.running -= 1 }
                let project = try await WSSEditorProjectLoader().load(item)
                loads.resources = project.resources
                return project
            })
    }

    /// The main window as the Library builds it: the state view plus a preview host.
    private func window(
        _ owner: WSSLibraryPreviewOwner
    ) -> (NSWindow, WSSLibraryPreviewHost) {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 800, height: 245),
            styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = NSView(frame: CGRect(x: 0, y: 0, width: 800, height: 245))
        let host = WSSLibraryPreviewHost(owner: owner)
        host.frame = content.bounds
        content.addSubview(WSSLibraryWindowStateView(owner: owner))
        content.addSubview(host)
        window.contentView = content
        window.orderFront(nil)
        return (window, host)
    }

    private func wait(
        _ what: String, seconds: Double = 5, file: StaticString = #filePath, line: UInt = #line,
        until done: () -> Bool
    ) async throws {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while !done(), ContinuousClock.now < deadline {
            PresentationWindows.processEvents()
            try await Task.sleep(for: .milliseconds(10))
        }
        // Throwing ends the test before it touches a state that was never reached.
        _ = try XCTUnwrap(done() ? true : nil, what, file: file, line: line)
    }

    func testClosingReleasesTheRendererAndReopeningBuildsANewOne() async throws {
        let loads = Loads()
        let owner = owner(loads)
        let (window, host) = window(owner)
        defer { window.close() }
        weak var player: WSSStaticPlayer?
        weak var surface: WSSPreviewSurface?
        weak var view: NSView?
        owner.select(helper.item)
        try await wait("first preview") { owner.state == .live }
        autoreleasepool {
            surface = owner.surface
            player = owner.surface?.player
            view = owner.surface?.player?.view
        }
        XCTAssertNotNil(loads.resources)
        window.performClose(nil)
        XCTAssertTrue(owner.windowClosed)
        try await wait("release") { owner.surface == nil }
        try await wait("deallocation") {
            surface == nil && player == nil && view == nil && loads.resources == nil
        }
        XCTAssertTrue(host.subviews.isEmpty)
        XCTAssertEqual(owner.wallpaperID, helper.item.id)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(owner.windowClosed)
        XCTAssertNil(owner.surface)
        XCTAssertEqual(loads.count, 1)

        window.orderFront(nil)
        try await wait("rebuilt preview") { owner.state == .live }
        XCTAssertFalse(owner.windowClosed)
        XCTAssertEqual(loads.count, 2)
        XCTAssertEqual(host.subviews.count, 1)
        XCTAssertTrue(owner.surface?.superview === host)
        host.shutdown()
        await owner.shutdownAndDrain()
    }

    func testNothingIsLoadedForAClosedWindow() async throws {
        let loads = Loads()
        let maintenance = MaintenanceCoordinator()
        let owner = owner(loads, maintenance: maintenance)
        let (window, host) = window(owner)
        defer { window.close() }
        owner.select(helper.item)
        try await wait("first preview") { owner.state == .live }
        window.close()
        try await wait("release") { owner.surface == nil }

        // Selection loss, a new selection, a saved change, a new policy, system
        // notifications and a cancelled maintenance freeze.
        owner.select(nil)
        owner.select(helper.item)
        let document = helper.document()
        defer { document.close() }
        try document.setImage(.centerX, value: 100, layer: document.identity.layers[0].id)
        try document.state.workingModel.encoded().write(to: helper.item.url)
        NotificationCenter.default.post(name: .wssPreviewCommitted, object: helper.item.id)
        owner.reload()
        owner.configure(policy: .library(profile: .eco, resolution: .standard, fps: 30), fit: true)
        owner.setHidden(true)
        owner.setHidden(false)
        owner.setSleeping(true)
        owner.setSleeping(false)
        let lease = try maintenance.reserve(.restore)
        try maintenance.freeze()
        try maintenance.cancelFreeze()
        lease.finish()
        try await Task.sleep(for: .milliseconds(200))
        await owner.waitForPreparation()
        XCTAssertEqual(loads.count, 1)
        XCTAssertNil(owner.surface)
        XCTAssertTrue(host.subviews.isEmpty)
        XCTAssertEqual(maintenance.activeOperationCount, 0)

        window.orderFront(nil)
        try await wait("rebuilt preview") { owner.state == .live }
        XCTAssertEqual(loads.count, 2)
        // The saved change made while the window was closed is what appears.
        XCTAssertEqual(
            owner.surface?.player?.resources.scene.imageLayers[0].transform.center.x, 100)
        XCTAssertEqual(owner.surface?.player?.resolution, .standard)
        host.shutdown()
        await owner.shutdownAndDrain()
    }

    func testLoadFinishingAfterTheCloseBuildsNoRenderer() async throws {
        var gates: [CheckedContinuation<WSSLoadedEditorProject, Error>] = []
        let project = helper.project!
        let owner = WSSLibraryPreviewOwner(load: { _ in
            try await withCheckedThrowingContinuation { gates.append($0) }
        })
        let (window, host) = window(owner)
        defer { window.close() }
        owner.select(helper.item)
        try await wait("load") { gates.count == 1 }
        window.close()
        gates[0].resume(returning: project)
        await owner.waitForPreparation()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(owner.surface)
        XCTAssertNil(owner.diagnostic)
        XCTAssertEqual(gates.count, 1)

        // Reopened while an older load is still running: only the newer one counts.
        window.orderFront(nil)
        try await wait("second load") { gates.count == 2 }
        window.close()
        window.orderFront(nil)
        try await wait("reopened") { !owner.windowClosed }
        gates[1].resume(throwing: WSSSceneError.invalid("stale"))
        try await wait("third load") { gates.count == 3 }
        XCTAssertNil(owner.surface)
        XCTAssertNil(owner.diagnostic)
        gates[2].resume(returning: project)
        try await wait("preview") { owner.state == .live }
        XCTAssertEqual(host.subviews.count, 1)
        host.shutdown()
        await owner.shutdownAndDrain()
    }

    func testRapidClosingAndOpeningLeavesAtMostOneRenderer() async throws {
        let loads = Loads()
        let owner = owner(loads)
        let (window, host) = window(owner)
        defer { window.close() }
        owner.select(helper.item)
        try await wait("first preview") { owner.state == .live }
        for round in 0..<10 {
            // Without a turn of the main actor in between.
            owner.setWindowClosed(true)
            owner.setWindowClosed(false)
            if round % 2 == 0 {
                owner.setWindowClosed(true)
                owner.setWindowClosed(false)
            }
            window.close()
            window.orderFront(nil)
        }
        try await wait("open preview") { !owner.windowClosed && owner.state == .live }
        try await Task.sleep(for: .milliseconds(200))
        await owner.waitForPreparation()
        XCTAssertEqual(loads.maximum, 1)
        XCTAssertEqual(host.subviews.count, 1)
        for _ in 0..<10 {
            window.close()
            try await wait("release") { owner.surface == nil }
            window.orderFront(nil)
            try await wait("preview") { owner.state == .live }
        }
        window.close()
        window.orderFront(nil)
        window.close()
        try await Task.sleep(for: .milliseconds(300))
        await owner.waitForPreparation()
        XCTAssertTrue(owner.windowClosed)
        XCTAssertNil(owner.surface)
        XCTAssertTrue(host.subviews.isEmpty)
        try await wait("deallocation") { loads.resources == nil }
        host.shutdown()
        await owner.shutdownAndDrain()
    }

    func testAnimationRunsAgainFromItsPositionAfterReopening() async throws {
        let fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
        addTeardownBlock { @MainActor in try await fixtures.tearDown() }
        let project = try await fixtures.project("WSS-Music-Notes-Paths")
        let owner = WSSLibraryPreviewOwner()
        let (window, host) = window(owner)
        defer { window.close() }
        owner.select(project.handle.wallpaper)
        func frames() -> Int { owner.surface?.player?.startMeasuring()?.snapshot().frames ?? 0 }
        try await wait("animation") { frames() >= 5 }
        var closedAt = 0.0
        for _ in 0..<3 {
            window.performClose(nil)
            let position = try XCTUnwrap(owner.surface?.player?.elapsed)
            XCTAssertGreaterThan(position, closedAt)
            closedAt = position
            try await wait("release") { owner.surface == nil }
            try await Task.sleep(for: .milliseconds(300))
            window.orderFront(nil)
            try await wait("preview") { owner.state == .live }
            let player = try XCTUnwrap(owner.surface?.player)
            // The time spent closed does not count.
            XCTAssertGreaterThanOrEqual(player.elapsed, position)
            XCTAssertLessThan(player.elapsed, position + 0.3)
            try await wait("animation after reopening") { frames() >= 5 }
            XCTAssertGreaterThan(player.elapsed, position)
        }
        // Another wallpaper selected while closed starts at its beginning.
        window.close()
        try await wait("release") { owner.surface == nil }
        owner.select(helper.item)
        window.orderFront(nil)
        try await wait("other wallpaper") { owner.state == .live }
        XCTAssertEqual(owner.wallpaperID, helper.item.id)
        XCTAssertLessThan(try XCTUnwrap(owner.surface?.player?.elapsed), 0.3)
        host.shutdown()
        await owner.shutdownAndDrain()
    }

    func testMinimizingKeepsTheRenderer() async throws {
        let loads = Loads()
        let owner = owner(loads)
        let (window, host) = window(owner)
        defer { window.close() }
        owner.select(helper.item)
        try await wait("first preview") { owner.state == .live }
        let surface = try XCTUnwrap(owner.surface)
        window.miniaturize(nil)
        try await wait("minimized") { window.isMiniaturized }
        XCTAssertTrue(owner.surface === surface)
        window.deminiaturize(nil)
        try await wait("restored") { !window.isMiniaturized }
        window.orderOut(nil)
        window.orderFront(nil)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertFalse(owner.windowClosed)
        XCTAssertTrue(owner.surface === surface)
        XCTAssertEqual(loads.count, 1)
        host.shutdown()
        await owner.shutdownAndDrain()
    }
}
