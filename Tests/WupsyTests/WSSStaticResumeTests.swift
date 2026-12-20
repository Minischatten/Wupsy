import AppKit
import MetalKit
import XCTest

@testable import Wupsy

/// A static desktop scene resumes with exactly one frame, and a request that
/// could not be drawn at once is not lost.
@MainActor final class WSSStaticResumeTests: XCTestCase {
    @MainActor private final class Playback {
        let player: WSSStaticPlayer
        let window: NSWindow
        private(set) var frames = 0

        init(_ resources: WSSStaticResources, maxDimension: Int = 2560) throws {
            let screen = try XCTUnwrap(NSScreen.main)
            let size = CGSize(width: 128, height: 128)
            player = WSSStaticPlayer(
                resources: resources, size: size, scale: 1, maxDimension: maxDimension, fps: 30,
                resolution: .standard, offset: 0, desktopPlayback: true, onError: { XCTFail($0) })
            window = NSWindow(
                contentRect: CGRect(origin: screen.visibleFrame.origin, size: size),
                styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = .floating
            window.contentView = player.view
            window.orderFrontRegardless()
            player.onFrameEncoded = { [weak self] _, _, _ in
                MainActor.assumeIsolated { self?.frames += 1 }
            }
        }

        func close() {
            player.stop()
            window.close()
        }
    }

    private func resources() throws -> WSSStaticResources {
        let image = WSSAssetID(value: "base")
        return try WSSStaticResources(
            scene: WSSScene(
                width: 64, height: 64,
                layers: [
                    .image(
                        WSSImageLayer(
                            asset: image,
                            transform: WSSImageTransform(
                                center: SIMD2(32, 32), size: SIMD2(64, 64))))
                ]),
            assets: WSSStaticTests.Assets(values: [
                image: WSSImageAsset(width: 1, height: 1, payload: .rgba8(Data([0, 0, 0, 255])))
            ]),
            device: WSSStaticTests().device())
    }

    /// Lets tasks, AppKit view callbacks and the GPU run.
    private func settle(_ milliseconds: Int = 400) async throws {
        let end = ContinuousClock.now + .milliseconds(milliseconds)
        repeat {
            PresentationWindows.processEvents()
            try await Task.sleep(for: .milliseconds(10))
        } while ContinuousClock.now < end
    }

    private func started() async throws -> Playback {
        let playback = try Playback(resources())
        XCTAssertFalse(playback.player.resources.isAnimated)
        playback.player.play()
        try await settle()
        if playback.frames == 0 { playback.player.view.draw() }
        try await settle()
        XCTAssertGreaterThan(playback.frames, 0)
        return playback
    }

    private func pause(_ playback: Playback, _ label: String) async throws {
        playback.player.pauseDesktop()
        try await settle()
        let count = playback.frames
        try await settle(200)
        XCTAssertEqual(playback.frames, count, "\(label): frames while paused")
    }

    func testStaticTexturedNotesSleepAndResumeOnce() async throws {
        let playback = try Playback(WSSMusicNotesSurfaceRenderingTests().staticScene())
        defer { playback.close() }
        XCTAssertFalse(playback.player.resources.isAnimated)
        playback.player.play()
        try await settle()
        if playback.frames == 0 { playback.player.view.draw() }
        try await settle()
        let count = playback.frames
        XCTAssertGreaterThan(count, 0)
        try await settle()
        XCTAssertEqual(playback.frames, count)
        try await pause(playback, "notes")
        playback.player.play()
        try await settle()
        XCTAssertEqual(playback.frames, count + 1)
    }

    func testStaticNotesStartAndRestartWithoutAnActiveSurface() async throws {
        let fixtures = WSSMusicNotesSurfaceRenderingTests()
        for scene in [
            try fixtures.staticScene { $0.surface = nil },
            try fixtures.staticScene { $0.surface?.enabled = false },
            try fixtures.staticScene { $0.surface?.intensity = 0 },
        ] {
            XCTAssertFalse(scene.isAnimated)
            for _ in 0..<2 {
                let playback = try Playback(scene)
                let observer = PresentationObserver(playback.player)
                defer {
                    observer.detach()
                    playback.close()
                    XCTAssertFalse(playback.window.isVisible)
                    XCTAssertFalse(playback.window.isMiniaturized)
                }
                playback.player.play()
                XCTAssertTrue(playback.player.view.isPaused)
                XCTAssertTrue(playback.player.view.enableSetNeedsDisplay)
                try await settle()
                let count = observer.counts.submitted
                XCTAssertGreaterThan(count, 0, observer.counts.summary)
                try await settle()
                let idle = observer.counts
                XCTAssertEqual(idle.submitted, count, idle.summary)
                XCTAssertEqual(idle.completed, count, idle.summary)
            }
        }
    }

    func testPausedStartUsesLimitedRenderTargetsAndFreshResumeDrawable() async throws {
        for restoring in [false, true] {
            let playback = try Playback(resources(), maxDimension: 64)
            let player = playback.player
            let view = player.view
            defer {
                playback.close()
                XCTAssertFalse(playback.window.isVisible)
                XCTAssertFalse(playback.window.isMiniaturized)
                XCTAssertNil(view.delegate)
            }
            XCTAssertEqual(view.bounds.size, CGSize(width: 128, height: 128))
            var limit = 64
            var ids: [Int] = []
            let encoded = player.onFrameEncoded
            player.onFrameEncoded = { [weak view] time, command, texture in
                encoded?(time, command, texture)
                MainActor.assumeIsolated {
                    guard let view, let drawable = view.currentDrawable,
                        let attachment = view.currentRenderPassDescriptor?.colorAttachments[0]
                            .texture
                    else { return XCTFail("Missing render target") }
                    let size = CGSize(width: limit, height: limit)
                    XCTAssertEqual(view.drawableSize, size)
                    XCTAssertEqual((view.layer as? CAMetalLayer)?.drawableSize, size)
                    for target in [attachment, drawable.texture, texture] {
                        XCTAssertEqual(target.width, limit)
                        XCTAssertEqual(target.height, limit)
                    }
                    ids.append(Int(drawable.drawableID))
                }
            }
            player.pauseDesktop()
            let frozen = player.elapsed
            if restoring {
                player.requestInitialDesktopStill()
            } else {
                player.requestDesktopRecovery()
            }
            try await settle()
            let initial = ids.count
            XCTAssertGreaterThan(initial, 0)
            if !restoring { XCTAssertEqual(initial, 1) }
            try await settle(200)
            XCTAssertEqual(ids.count, initial)
            XCTAssertEqual(player.elapsed, frozen)
            let previous = try XCTUnwrap(ids.last)
            player.play()
            try await settle()
            XCTAssertEqual(ids.count, initial + 1)
            XCTAssertNotEqual(ids.last, previous)
            limit = 96
            player.setDesktopSettings(maxDimension: limit, fps: 30, resolution: .standard)
            try await settle()
            XCTAssertEqual(ids.count, initial + 2)
            try await settle(200)
            XCTAssertEqual(ids.count, initial + 2)
        }
    }

    func testEveryResumeSubmitsOneFrame() async throws {
        let playback = try await started()
        defer { playback.close() }
        for cycle in 1...4 {
            try await pause(playback, "cycle \(cycle)")
            let count = playback.frames
            playback.player.play()
            try await settle()
            XCTAssertEqual(playback.frames, count + 1, "cycle \(cycle)")
        }
    }

    func testImmediatePauseAndResumeKeepsOneFrame() async throws {
        let playback = try await started()
        defer { playback.close() }
        try await pause(playback, "first")
        let count = playback.frames
        // The first request is still waiting when the desktop pauses again.
        playback.player.play()
        playback.player.pauseDesktop()
        try await settle()
        XCTAssertEqual(playback.frames, count)
        playback.player.play()
        try await settle()
        XCTAssertEqual(playback.frames, count + 1)
    }

    func testResumeOfAHiddenWindowKeepsTheRequest() async throws {
        let playback = try await started()
        defer { playback.close() }
        try await pause(playback, "hidden")
        playback.window.orderOut(nil)
        try await settle(200)
        let count = playback.frames
        playback.player.play()
        try await settle()
        playback.window.orderFrontRegardless()
        try await settle()
        XCTAssertEqual(playback.frames, count + 1)
    }

    func testRecoveryAndResolutionChangeStillDraw() async throws {
        let playback = try await started()
        defer { playback.close() }
        try await pause(playback, "recovery")
        var count = playback.frames
        playback.player.requestDesktopRecovery()
        try await settle()
        XCTAssertEqual(playback.frames, count + 1, "recovery while paused")

        // A lost surface keeps the request until it is available again.
        count = playback.frames
        playback.player.setDesktopSurfaceAvailable(false)
        playback.player.requestDesktopRecovery()
        try await settle(200)
        XCTAssertEqual(playback.frames, count)
        playback.player.setDesktopSurfaceAvailable(true)
        try await settle()
        XCTAssertEqual(playback.frames, count + 1, "recovery after the surface returns")

        // A new size while paused redraws once, and the resume draws it again.
        count = playback.frames
        let size = playback.player.view.drawableSize
        playback.window.setContentSize(CGSize(width: 192, height: 192))
        playback.player.desktopGeometryChanged()
        try await settle()
        XCTAssertNotEqual(playback.player.view.drawableSize, size)
        XCTAssertEqual(playback.frames, count + 1, "recovery at the new size")
        count = playback.frames
        playback.player.play()
        try await settle()
        XCTAssertEqual(playback.frames, count + 1, "resume at the new size")
    }

    func testStoppedPlayerDrawsNothingMore() async throws {
        let playback = try await started()
        defer { playback.close() }
        try await pause(playback, "stop")
        let count = playback.frames
        playback.player.play()
        playback.player.stop()
        try await settle()
        XCTAssertEqual(playback.frames, count)
    }

    func testConversionMemoryIsPrivatePagesReturnedOnRelease() throws {
        let page = Int(getpagesize())
        var address: UnsafeMutableRawPointer?
        try {
            var data = try WSSStaticResources.zeroedPages(count: 64 * page)
            XCTAssertEqual(data.count, 64 * page)
            XCTAssertTrue(data.allSatisfy { $0 == 0 })
            let read = data.withUnsafeBytes { $0.baseAddress }
            // Writing must not copy the mapping.
            data.withUnsafeMutableBytes { buffer in
                address = buffer.baseAddress
                buffer.storeBytes(of: 7, as: UInt8.self)
            }
            XCTAssertEqual(read, UnsafeRawPointer(address))
            XCTAssertEqual(Int(bitPattern: address) % page, 0)
            XCTAssertEqual(data.first, 7)
        }()
        // msync refuses a range that is no longer mapped.
        XCTAssertEqual(msync(address, 64 * page, MS_ASYNC), -1)
        XCTAssertEqual(errno, ENOMEM)
        XCTAssertThrowsError(try WSSStaticResources.zeroedPages(count: 0))
    }
}
