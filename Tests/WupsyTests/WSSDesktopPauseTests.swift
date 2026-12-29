import AppKit
import MetalKit
import XCTest
import os

@testable import Wupsy

/// A desktop pause freezes the last submitted frame: scene time and Trail
/// history, whether or not the desktop is covered.
@MainActor final class WSSDesktopPauseTests: XCTestCase {
    private struct Frame {
        let time: Double
        let trail: [Int: [WSSTrailSample]]
    }

    @MainActor private final class Playback {
        let player: WSSStaticPlayer
        let window: NSWindow
        private(set) var frames: [Frame] = []
        private let confirmedTimes = OSAllocatedUnfairLock(initialState: [Double]())
        var confirmed: [Double] { confirmedTimes.withLock { $0 } }
        var pointerOffset: Float = 0

        init(_ resources: WSSStaticResources, offset: Double = 5) throws {
            let screen = try XCTUnwrap(NSScreen.main)
            let size = CGSize(width: 128, height: 128)
            var pointer: () -> SIMD2<Float>? = { nil }
            player = WSSStaticPlayer(
                resources: resources, size: size, scale: 1, maxDimension: 2560, fps: 30,
                resolution: .standard, offset: offset, pointerProvider: { pointer() },
                desktopPlayback: true, onError: { XCTFail($0) })
            window = NSWindow(
                contentRect: CGRect(origin: screen.visibleFrame.origin, size: size),
                styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = .floating
            window.contentView = player.view
            window.orderFrontRegardless()
            let began = ProcessInfo.processInfo.systemUptime
            pointer = { [weak self] in
                let angle = Float(ProcessInfo.processInfo.systemUptime - began) * 3
                let shift = self?.pointerOffset ?? 0
                return SIMD2(32 + shift + 18 * cos(angle), 32 + 18 * sin(angle))
            }
            let confirmedTimes = confirmedTimes
            player.onFrameEncoded = { [weak self] time, _, _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.frames.append(
                        Frame(
                            time: time,
                            trail: self.player.trailContext.snapshot().mapValues(\.samples)))
                    self.player.view.currentDrawable?.addPresentedHandler { drawable in
                        if drawable.presentedTime > 0 {
                            confirmedTimes.withLock { $0.append(time) }
                        }
                    }
                }
            }
        }

        var trail: [Int: [WSSTrailSample]] { player.trailContext.snapshot().mapValues(\.samples) }

        func close() {
            player.stop()
            window.close()
        }
    }

    // Two independent Trail layers above an image.
    private func resources(adding layers: [WSSSceneLayer] = []) throws -> WSSStaticResources {
        let image = WSSAssetID(value: "base")
        var second = WSSTrailTests().configuration()
        second.lifetime = 4
        second.emissionRate = 20
        second.seed = 7
        var first = WSSTrailTests().configuration()
        first.lifetime = 3
        return try WSSStaticResources(
            scene: WSSScene(
                width: 64, height: 64,
                layers: [
                    .image(
                        WSSImageLayer(
                            asset: image,
                            transform: WSSImageTransform(
                                center: SIMD2(32, 32), size: SIMD2(64, 64)))),
                    .trail(.init(configuration: first)), .trail(.init(configuration: second)),
                ] + layers),
            assets: WSSStaticTests.Assets(values: [
                image: WSSImageAsset(width: 1, height: 1, payload: .rgba8(Data([0, 0, 0, 255])))
            ]),
            device: WSSStaticTests().device())
    }

    private func wait(_ milliseconds: Int, processingEvents: Bool = false) async throws {
        let end = ContinuousClock.now + .milliseconds(milliseconds)
        repeat {
            if processingEvents { PresentationWindows.processEvents() }
            try await Task.sleep(for: .milliseconds(10))
        } while ContinuousClock.now < end
    }

    private func draw(_ playback: Playback, until condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() {
            playback.player.view.draw()
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition())
    }

    /// Pauses and checks the frozen state against the last submitted frame, then
    /// that nothing is submitted, ages or moves while paused.
    private func pauseAndCheck(
        _ playback: Playback, _ label: String, processingEvents: Bool = false,
        file: StaticString = #filePath, line: UInt = #line
    ) async throws -> Frame {
        let player = playback.player
        player.pauseDesktop()
        let last = try XCTUnwrap(playback.frames.last, label, file: file, line: line)
        let count = playback.frames.count
        try await wait(350, processingEvents: processingEvents)
        XCTAssertEqual(player.elapsed, last.time, label, file: file, line: line)
        XCTAssertEqual(playback.trail, last.trail, label, file: file, line: line)
        XCTAssertEqual(last.trail.count, 2, label, file: file, line: line)
        try await wait(250, processingEvents: processingEvents)
        XCTAssertEqual(
            playback.frames.count, count, "\(label): submissions", file: file, line: line)
        XCTAssertEqual(player.elapsed, last.time, label, file: file, line: line)
        XCTAssertEqual(playback.trail, last.trail, label, file: file, line: line)
        XCTAssertTrue(player.view.isPaused, label, file: file, line: line)
        XCTAssertTrue(player.desktopFrozen, label, file: file, line: line)
        return last
    }

    private func resumeAndCheck(
        _ playback: Playback, from frozen: Frame, _ label: String, file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let count = playback.frames.count
        playback.player.play()
        try await draw(playback) { playback.frames.count > count + 3 }
        // The first resumed frame shows the frozen time and Trail history.
        let first = playback.frames[count]
        XCTAssertEqual(first.time, frozen.time, label, file: file, line: line)
        XCTAssertEqual(first.trail, frozen.trail, label, file: file, line: line)
        XCTAssertGreaterThan(playback.player.elapsed, frozen.time, label, file: file, line: line)
    }

    func testPauseFreezesTheLastSubmittedFrameAndRedrawsItUnchanged() async throws {
        let playback = try Playback(resources())
        defer { playback.close() }
        playback.player.play()
        try await draw(playback) { playback.frames.count > 12 }
        let frozen = try await pauseAndCheck(playback, "pause")
        XCTAssertTrue(frozen.trail.values.allSatisfy { $0.count > 2 })

        // The on-demand redraw of a frozen desktop uses the same state.
        let count = playback.frames.count
        playback.player.requestDesktopRecovery()
        for _ in 0..<100 where playback.frames.count == count {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(playback.frames.count, count + 1)
        XCTAssertEqual(playback.frames.last?.time, frozen.time)
        XCTAssertEqual(playback.frames.last?.trail, frozen.trail)
        XCTAssertEqual(playback.trail, frozen.trail)

        try await resumeAndCheck(playback, from: frozen, "resume")
        // Pausing again takes the newer frame, not the earlier pause.
        let again = try await pauseAndCheck(playback, "second pause")
        XCTAssertGreaterThan(again.time, frozen.time)
    }

    func testMovingTextFreezesAndGoesOnWithTheTrail() async throws {
        var model = try WSSPathLinkFormatTests.unlinkedScene()
        var text = WSSTextLayer.standard(canvas: model.canvas)
        text.choose(.characters)
        model.layers = [.init(content: .text(text))]
        let playback = try Playback(resources(adding: model.scene().layers))
        defer { playback.close() }
        playback.player.play()
        try await draw(playback) { playback.frames.count > 12 }
        let frozen = try await pauseAndCheck(playback, "text")
        try await resumeAndCheck(playback, from: frozen, "text")
    }

    func testLinkedTextFreezesAndGoesOnWithItsGroup() async throws {
        typealias Format = WSSPathLinkFormatTests
        let scenes = WSSPathGroupChangeTests()
        let group = UUID()
        var model = try Format.unlinkedScene()
        model.layers = [
            scenes.linked(scenes.textMember(), group), scenes.linked(Format.notes(), group),
        ]
        let playback = try Playback(resources(adding: model.scene().layers))
        defer { playback.close() }
        playback.player.play()
        try await draw(playback) { playback.frames.count > 12 }
        let frozen = try await pauseAndCheck(playback, "linked text")
        try await resumeAndCheck(playback, from: frozen, "linked text")
    }

    func testSettingsChangeDuringPauseKeepsTimeAndTrailHistory() async throws {
        let playback = try Playback(resources())
        defer { playback.close() }
        playback.player.play()
        try await draw(playback) { playback.frames.count > 12 }
        let frozen = try await pauseAndCheck(playback, "pause")
        let count = playback.frames.count
        let size = playback.player.view.drawableSize

        playback.player.setDesktopSettings(maxDimension: 64, fps: 24, resolution: .standard)
        try await wait(300)
        XCTAssertNotEqual(playback.player.view.drawableSize, size)
        XCTAssertEqual(playback.frames.count, count)
        XCTAssertEqual(playback.player.elapsed, frozen.time)
        XCTAssertEqual(playback.trail, frozen.trail)
        try await resumeAndCheck(playback, from: frozen, "resume in the new size")
    }

    func testSettingsChangeWhilePlayingKeepsTrailHistory() async throws {
        let playback = try Playback(resources())
        defer { playback.close() }
        playback.player.play()
        try await draw(playback) { playback.frames.count > 12 }
        for (maxDimension, fps) in [(64, 24), (2560, 60), (64, 30)] {
            let count = playback.frames.count
            let before = try XCTUnwrap(playback.frames.last)
            playback.player.setDesktopSettings(
                maxDimension: maxDimension, fps: fps, resolution: .standard)
            try await draw(playback) { playback.frames.count > count }
            let after = playback.frames[count]
            XCTAssertGreaterThan(after.time, before.time)
            XCTAssertLessThan(after.time - before.time, 0.25)
            XCTAssertEqual(after.trail.count, 2)
            for (index, samples) in before.trail {
                XCTAssertGreaterThan(samples.count, 2)
                let kept = Set((after.trail[index] ?? []).map(\.birth))
                XCTAssertTrue(Set(samples.map(\.birth)).isSubset(of: kept), "layer \(index)")
            }
        }
    }

    func testPauseBeforeTheFirstFrameAndInANewPlayerKeepsTheirOwnTime() async throws {
        let shared = try resources()
        let first = try Playback(shared, offset: 40)
        first.player.play()
        try await draw(first) { first.frames.count > 3 }
        first.close()

        let next = try Playback(shared, offset: 7)
        defer { next.close() }
        next.player.pauseDesktop()
        try await wait(300)
        XCTAssertEqual(next.player.elapsed, 7)
        XCTAssertTrue(next.frames.isEmpty)
    }

    func testCoveredDesktopPauseFreezesTheCurrentState() async throws {
        guard PresentationWindows.isRequired else {
            throw XCTSkip("Needs on-screen Metal presentation")
        }
        let playback = try Playback(resources())
        let windows = PresentationWindows()
        var cover: NSWindow?
        defer {
            cover?.close()
            windows.restore()
            playback.close()
        }
        func coverDesktop() {
            let frame = playback.window.frame.insetBy(dx: -10, dy: -10)
            let window = NSWindow(
                contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.backgroundColor = .darkGray
            window.level = NSWindow.Level(rawValue: PresentationWindows.level.rawValue + 1)
            window.setFrame(frame, display: true)
            window.orderFrontRegardless()
            cover = window
        }
        func uncover() {
            cover?.close()
            cover = nil
        }
        // Visible playback with confirmed frames.
        func showPlayback(_ step: String) async throws {
            await windows.establish(playback.window, step)
            let known = playback.confirmed.count
            await windows.require(
                "No confirmed Metal presentation \(step)",
                observer: PresentationObserver(playback.player), attempts: 100,
                interval: .milliseconds(20)
            ) { playback.confirmed.count > known + 5 }
        }
        // Covered playback goes on although nothing more gets confirmed.
        func playCovered(_ milliseconds: Int) async throws -> Double {
            coverDesktop()
            try await wait(200, processingEvents: true)
            let confirmed = playback.confirmed.count
            let submitted = playback.frames.count
            let began = playback.player.elapsed
            try await wait(milliseconds, processingEvents: true)
            XCTAssertEqual(playback.confirmed.count, confirmed, "covered window confirmed")
            XCTAssertGreaterThan(playback.frames.count, submitted + 5)
            return began
        }
        playback.player.play()
        try await showPlayback("at the start")

        // Visible: the frozen frame is also the one last confirmed, so nothing jumps.
        var frozen = try await pauseAndCheck(playback, "visible", processingEvents: true)
        XCTAssertEqual(playback.confirmed.last, frozen.time)
        try await resumeAndCheck(playback, from: frozen, "visible resume")

        for milliseconds in [500, 2500] {
            try await showPlayback("before covering for \(milliseconds) ms")
            // Samples recorded under cover come from a pointer path of their own.
            let began = try await playCovered(milliseconds)
            playback.pointerOffset = 100
            try await wait(300, processingEvents: true)
            frozen = try await pauseAndCheck(
                playback, "covered \(milliseconds) ms", processingEvents: true)
            XCTAssertGreaterThan(frozen.time, began + Double(milliseconds) / 1000 * 0.8)
            XCTAssertGreaterThan(frozen.time, try XCTUnwrap(playback.confirmed.last) + 0.4)
            for samples in frozen.trail.values {
                XCTAssertTrue(samples.contains { $0.birth > began && $0.position.x > 80 })
            }
            // Uncovering a paused desktop needs no GPU work.
            let submitted = playback.frames.count
            uncover()
            try await wait(500, processingEvents: true)
            XCTAssertEqual(playback.frames.count, submitted)
            XCTAssertEqual(playback.player.elapsed, frozen.time)
            XCTAssertEqual(playback.trail, frozen.trail)
            try await resumeAndCheck(playback, from: frozen, "resume after \(milliseconds) ms")
            playback.pointerOffset = 0
        }

        // Pause, resume and pause again without ever uncovering.
        try await showPlayback("before the covered cycle")
        _ = try await playCovered(500)
        frozen = try await pauseAndCheck(playback, "still covered", processingEvents: true)
        try await resumeAndCheck(playback, from: frozen, "resume while covered")
        try await wait(500, processingEvents: true)
        let again = try await pauseAndCheck(
            playback, "paused again while covered", processingEvents: true)
        XCTAssertGreaterThan(again.time, frozen.time + 0.4)
    }
}
