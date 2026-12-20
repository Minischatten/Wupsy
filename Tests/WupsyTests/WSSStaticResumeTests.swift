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

        init(_ resources: WSSStaticResources) throws {
            let screen = try XCTUnwrap(NSScreen.main)
            let size = CGSize(width: 128, height: 128)
            player = WSSStaticPlayer(
                resources: resources, size: size, scale: 1, maxDimension: 2560, fps: 30,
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
