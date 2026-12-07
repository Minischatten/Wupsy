import AppKit
import Combine
import ImageIO
import XCTest

@testable import Wupsy

@MainActor final class GIFPlaybackTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "wupsy-gif-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: root) }

    // MARK: Order and timing
    //
    // The tests of the schedule run the real `GIFPlayer` on a manual clock
    // (`ManualGIFScheduler`): the player keeps its own planning, lateness rule and
    // timer, only the passing of time and the end of a decode are driven by the
    // test. Decoding itself is real and asynchronous; the tests wait for its
    // results by condition, never for a time. The last two tests of this section
    // run the system clock and check order and lower bounds only.

    func testPlaysEveryFrameInOrderWithItsOwnDelayAndRepeats() async throws {
        let delays = [20, 5, 30, 10]
        let run = DeterministicRun(try write(SyntheticGIF(delays: delays)), fps: 60)
        defer { run.player.stop() }
        run.player.play()
        try await run.start()
        for _ in 1..<10 { try await run.showNextFrame() }
        XCTAssertEqual(run.recorder.frames, [0, 1, 2, 3, 0, 1, 2, 3, 0, 1])
        // Every picture stays for its own delay, exactly; nothing is stretched.
        for (offset, gap) in run.recorder.gaps.enumerated() {
            XCTAssertEqual(gap, Double(delays[offset % 4]) / 100, accuracy: 1e-6, "gap \(offset)")
        }
        let planned = (0..<9).reduce(0.0) { $0 + Double(delays[$1 % 4]) / 100 }
        XCTAssertEqual(run.recorder.gaps.reduce(0, +), planned, accuracy: 1e-6)
    }

    func testFrameRateCapLeavesFramesOutAndKeepsTheTempo() async throws {
        // Twelve frames of 20 ms under a cap of 10 per second.
        let decodes = Probe()
        let run = DeterministicRun(
            try write(SyntheticGIF(delays: Array(repeating: 2, count: 12))), fps: 10,
            probe: decodes.record)
        defer { run.player.stop() }
        run.player.play()
        try await run.start()
        for _ in 1..<8 { try await run.showNextFrame() }
        XCTAssertEqual(run.recorder.frames, [0, 5, 10, 3, 8, 1, 6, 11])
        for (offset, gap) in run.recorder.gaps.enumerated() {
            XCTAssertEqual(gap, 0.1, accuracy: 1e-6, "gap \(offset)")
        }
        // Frames that the cap leaves out are never decoded by request.
        XCTAssertEqual(Array(decodes.frames.prefix(8)), [0, 5, 10, 3, 8, 1, 6, 11])
    }

    func testSlowDecodingRunsEvenlySlowerWithoutLeavingFramesOut() async throws {
        // Every decode of a frame after the first takes 0.12 s of player time, longer
        // than the 0.05 s delay of the frames.
        let stepper = Stepper()
        let run = DeterministicRun(
            try write(SyntheticGIF(delays: Array(repeating: 5, count: 6))), fps: 60,
            probe: stepper.record)
        defer {
            stepper.open()
            run.player.stop()
        }
        run.player.play()
        try await run.startStepping(stepper)
        for _ in 1..<14 { try await run.showNextFrame(decodeTime: 0.12, stepper) }
        XCTAssertEqual(run.recorder.frames, (0..<14).map { $0 % 6 })
        // Each picture stays for the decode time of its successor, evenly.
        for (offset, gap) in run.recorder.gaps.enumerated() {
            XCTAssertEqual(gap, 0.12, accuracy: 1e-6, "gap \(offset)")
        }
        // The clock follows the shown frames, so no delay accumulates.
        XCTAssertEqual(run.player.frameEnd - run.player.position, 0.05, accuracy: 1e-6)
        XCTAssertEqual(stepper.mostAtOnce, 1)
        XCTAssertLessThanOrEqual(stepper.frames.count, run.recorder.frames.count + 1)
        // Once decoding is quick again, a frame keeps its full duration: the animation
        // does not jump ahead to catch up with the time it lost.
        try await run.showNextFrame(decodeTime: 0, stepper)
        XCTAssertEqual(run.recorder.frames.last, 14 % 6)
        XCTAssertEqual(try XCTUnwrap(run.recorder.gaps.last), 0.05, accuracy: 1e-6)
    }

    func testSlowDecodingKeepsLongFramesAtTheirDelay() async throws {
        let stepper = Stepper()
        let run = DeterministicRun(
            try write(SyntheticGIF(delays: [40, 3, 3])), fps: 60, probe: stepper.record)
        defer {
            stepper.open()
            run.player.stop()
        }
        run.player.play()
        try await run.startStepping(stepper)
        for _ in 1..<7 { try await run.showNextFrame(decodeTime: 0.09, stepper) }
        XCTAssertEqual(run.recorder.frames, [0, 1, 2, 0, 1, 2, 0])
        // A decode that ends before the frame's time waits for it; a later one is shown
        // when it is ready, and the lost time is not made up.
        XCTAssertEqual(run.recorder.gaps[0], 0.4, accuracy: 1e-6)
        XCTAssertEqual(run.recorder.gaps[3], 0.4, accuracy: 1e-6)
        for index in [1, 2, 4, 5] {
            XCTAssertEqual(run.recorder.gaps[index], 0.09, accuracy: 1e-6, "gap \(index)")
        }
    }

    func testRealTimePlaybackShowsEveryFrameInOrderAndNeverEarly() async throws {
        let delays = [20, 5, 30, 10]
        let recorder = Recorder()
        let player = makePlayer(try write(SyntheticGIF(delays: delays)), fps: 60)
        defer { player.stop() }
        recorder.attach(player)
        player.play()
        // A stuck player fails here; the wait is a technical limit, not a timing check.
        try await wait("two loops") { recorder.frames.count >= 10 }
        XCTAssertGreaterThanOrEqual(recorder.frames.count, 10)
        XCTAssertEqual(Array(recorder.frames.prefix(10)), [0, 1, 2, 3, 0, 1, 2, 3, 0, 1])
        // No frame appears before its planned time. Late frames are allowed.
        var planned = 0.0
        for index in 1..<10 {
            planned += Double(delays[(index - 1) % 4]) / 100
            XCTAssertGreaterThanOrEqual(
                recorder.times[index] - recorder.times[0], planned - 0.001, "frame \(index)")
        }
        let image = try XCTUnwrap(Self.cgImage(player.view.image))
        XCTAssertEqual(image.width, 64)
    }

    func testRealTimeSlowDecodingKeepsOrderAndNeverShowsBeforeTheDecodeEnded() async throws {
        let recorder = Recorder()
        let probe = Probe(delay: 0.12)
        let player = makePlayer(
            try write(SyntheticGIF(delays: Array(repeating: 5, count: 6))), fps: 60,
            probe: probe.record)
        defer { player.stop() }
        recorder.attach(player)
        player.play()
        try await wait("frames") { recorder.frames.count >= 8 }
        XCTAssertEqual(Array(recorder.frames.prefix(8)), (0..<8).map { $0 % 6 })
        // A picture is shown only after its decode, which takes 0.12 s.
        for gap in recorder.gaps.prefix(7) { XCTAssertGreaterThanOrEqual(gap, 0.115) }
        XCTAssertEqual(probe.mostAtOnce, 1)
        XCTAssertLessThanOrEqual(probe.frames.count, recorder.frames.count + 1)
    }

    func testSingleFrameGIFIsDecodedOnce() async throws {
        let probe = Probe()
        let player = makePlayer(try write(SyntheticGIF(delays: [10])), probe: probe.record)
        defer { player.stop() }
        player.play()
        try await wait("picture") { player.view.image != nil }
        let image = player.view.image
        try await Task.sleep(for: .milliseconds(400))
        player.pause()
        player.configure(maxPixel: 4096, fps: 24)
        player.play()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(player.view.image === image)
        XCTAssertEqual(probe.frames, [0])
        XCTAssertFalse(player.hasPreparedFrame)
    }

    func testAtMostOneFrameIsPreparedAhead() async throws {
        let probe = Probe()
        let run = DeterministicRun(
            try write(SyntheticGIF(delays: Array(repeating: 100, count: 20))), fps: 30,
            probe: probe.record)
        defer { run.player.stop() }
        run.player.play()
        try await run.start()
        try await wait("prepared") { run.player.hasPreparedFrame }
        // Time passes, but less than the delay of the shown frame.
        run.clock.advance(by: 0.3)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(probe.frames, [0, 1])
        XCTAssertFalse(run.player.isDecoding)
        XCTAssertEqual(run.recorder.frames, [0])
    }

    // MARK: Pixels

    func testTransparencyAndDisposalMatchTheComposedCanvas() async throws {
        let gif = SyntheticGIF(delays: Array(repeating: 4, count: 12), partial: true)
        let expected = gif.canvases
        let url = try write(gif)
        // Unconverted and converted into sRGB, which is the space of the source.
        for space in [nil, CGColorSpace(name: CGColorSpace.sRGB)] {
            let player = makePlayer(url, fps: 60, space: space)
            defer { player.stop() }
            var shown: [Int: [UInt8]] = [:]
            var order: [Int] = []
            player.onFrame = { [unowned player] index in
                order.append(index)
                if shown[index] == nil { shown[index] = Self.pixels(player.view.image) }
            }
            player.play()
            // A second loop shows that nothing is left over from the first one.
            try await wait("loop") { order.count > 14 }
            XCTAssertEqual(shown.count, 12)
            for index in 0..<12 {
                XCTAssertEqual(shown[index], expected[index], "frame \(index)")
            }
            XCTAssertEqual(Self.pixels(player.view.image), expected[order.last!])
        }
    }

    func testFramesAreConvertedIntoTheDisplayColorSpaceAtTheirDecodeSize() async throws {
        let p3 = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let url = try write(SyntheticGIF(delays: [100, 100], partial: true))
        let player = makePlayer(url, maxPixel: 32, space: p3)
        defer { player.stop() }
        player.play()
        try await wait("picture") { player.view.image != nil }
        let image = try XCTUnwrap(Self.cgImage(player.view.image))
        XCTAssertEqual(image.colorSpace?.name, CGColorSpace.displayP3)
        XCTAssertEqual(max(image.width, image.height), 32)
        XCTAssertEqual(image.alphaInfo, .premultipliedFirst)
    }

    func testChangedDisplayColorSpaceRedecodesTheShownFrameOnlyWhilePlaying() async throws {
        let srgb = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let p3 = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let display = Display(srgb)
        let probe = Probe()
        let player = GIFPlayer(
            url: try write(SyntheticGIF(delays: [200, 200])), size: CGSize(width: 64, height: 48),
            maxPixel: 64, fps: 30, colorSpace: { display.space }, decodeProbe: probe.record)
        defer { player.stop() }
        player.play()
        try await wait("prepared") { player.hasPreparedFrame }
        player.refresh()
        XCTAssertEqual(probe.frames, [0, 1])
        player.pause()
        display.space = p3
        let image = player.view.image
        player.refresh()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(player.view.image === image)
        XCTAssertEqual(probe.frames, [0, 1])
        player.play()
        try await wait("converted again") { player.view.image !== image }
        XCTAssertEqual(player.lastFrame, 0)
        XCTAssertEqual(Self.cgImage(player.view.image)?.colorSpace?.name, CGColorSpace.displayP3)
        // A change while playing also replaces the prepared frame.
        try await wait("prepared again") { player.hasPreparedFrame }
        display.space = srgb
        player.refresh()
        try await wait("back") {
            Self.cgImage(player.view.image)?.colorSpace?.name == CGColorSpace.sRGB
        }
        XCTAssertEqual(player.lastFrame, 0)
    }

    // MARK: Pause, stop and settings

    func testPauseKeepsPictureAndPositionAndDecodesNothing() async throws {
        let probe = Probe()
        let run = DeterministicRun(
            try write(SyntheticGIF(delays: [60, 60, 60])), fps: 30, probe: probe.record)
        defer { run.player.stop() }
        let player = run.player
        let clock = run.clock
        player.play()
        try await run.start()
        try await wait("prepared") { player.hasPreparedFrame }
        clock.advance(by: 0.2)
        XCTAssertEqual(run.recorder.frames, [0], "the next frame is due at 0.6")
        player.pause()
        let image = player.view.image
        let position = player.position
        XCTAssertFalse(player.hasPreparedFrame)
        XCTAssertEqual(clock.pending, 0, "pausing cancels the timer")
        XCTAssertEqual(position, 0.2, accuracy: 1e-9)
        // A long pause: nothing moves and nothing is decoded.
        clock.advance(by: 0.7)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertTrue(player.view.image === image)
        XCTAssertEqual(player.position, position)
        XCTAssertEqual(player.lastFrame, 0)
        XCTAssertEqual(probe.frames, [0, 1])
        let resumed = clock.now
        player.play()
        XCTAssertTrue(player.view.image === image)
        try await wait("armed") { clock.pending == 1 }
        // The frame that was shown keeps the time it had left.
        XCTAssertEqual(try XCTUnwrap(clock.nextDue) - resumed, 0.6 - position, accuracy: 1e-9)
        try await run.showNextFrame()
        XCTAssertEqual(run.recorder.frames, [0, 1])
        XCTAssertEqual(run.recorder.times[1] - resumed, 0.6 - position, accuracy: 1e-9)
    }

    func testPauseDuringADecodeDropsItsResult() async throws {
        let gate = Gate(blocking: 1)
        let player = makePlayer(try write(SyntheticGIF(delays: [5, 5, 5])), probe: gate.wait)
        defer {
            gate.open()
            player.stop()
        }
        player.play()
        try await wait("blocked") { gate.isBlocked }
        player.pause()
        let image = player.view.image
        gate.open()
        try await wait("finished") { !player.isDecoding }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(player.view.image === image)
        XCTAssertEqual(player.lastFrame, 0)
        XCTAssertFalse(player.hasPreparedFrame)
    }

    func testNewPausedPlayerStillShowsItsFirstPicture() async throws {
        let probe = Probe()
        let player = makePlayer(try write(SyntheticGIF(delays: [5, 5])), probe: probe.record)
        defer { player.stop() }
        player.pause()
        try await wait("picture") { player.view.image != nil }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(probe.frames, [0])
        XCTAssertEqual(player.position, 0)
    }

    func testStopDuringADecodeDoesNotWaitAndReleasesAfterwards() async throws {
        let gate = Gate(blocking: 1)
        var player: GIFPlayer? = makePlayer(
            try write(SyntheticGIF(delays: [5, 5, 5])), probe: gate.wait)
        weak let released = player
        var frames: [Int] = []
        player?.onFrame = { frames.append($0) }
        player?.play()
        try await wait("blocked") { gate.isBlocked }
        let began = ProcessInfo.processInfo.systemUptime
        let closing = try XCTUnwrap(player?.stop())
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - began, 0.05)
        XCTAssertNil(player?.view.image)
        let view = player?.view
        var finished = false
        let observer = Task {
            await closing.value
            finished = true
        }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertFalse(finished, "the running decode has not ended yet")
        player = nil
        XCTAssertNil(released)
        gate.open()
        await observer.value
        XCTAssertTrue(finished)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(view?.image)
        XCTAssertEqual(frames, [0])
    }

    func testStopBeforeOpeningHasFinishedStaysSilent() async throws {
        let player = makePlayer(try write(SyntheticGIF(delays: [5, 5])))
        var events = 0
        player.onFrame = { _ in events += 1 }
        player.onFailure = { _ in events += 1 }
        player.play()
        await player.stop().value
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertNil(player.view.image)
        XCTAssertEqual(events, 0)
    }

    func testRapidSettingsChangesUseOnlyTheLatestOne() async throws {
        let gate = Gate(blocking: 0)
        let player = makePlayer(
            try write(SyntheticGIF(delays: [300, 300])), maxPixel: 64, probe: gate.wait)
        defer {
            gate.open()
            player.stop()
        }
        player.play()
        try await wait("blocked") { gate.isBlocked }
        for limit in [48, 40, 56, 24] { player.configure(maxPixel: limit, fps: 30) }
        XCTAssertNil(player.view.image)
        gate.open()
        try await wait("picture") { player.view.image != nil }
        // The outdated result was dropped; the first picture already fits.
        XCTAssertEqual(Self.cgImage(player.view.image)?.width, 24)
        try await wait("prepared") { player.hasPreparedFrame }
        XCTAssertEqual(gate.frames, [0, 0, 1])
        let image = player.view.image
        for limit in [48, 32, 40] { player.configure(maxPixel: limit, fps: 24) }
        XCTAssertTrue(player.view.image === image, "the old picture stays until the new one")
        try await wait("latest") { Self.cgImage(player.view.image)?.width == 40 }
        XCTAssertEqual(player.lastFrame, 0)
        XCTAssertEqual(gate.mostAtOnce, 1)
        XCTAssertLessThanOrEqual(gate.frames.count, 8)
    }

    // MARK: Errors and renderer lifecycle

    func testUnreadableFramesAndFilesDoNotStopTheProcess() async throws {
        let url = root.appendingPathComponent("broken.gif")
        try Data("not a picture".utf8).write(to: url)
        let player = makePlayer(url)
        defer { player.stop() }
        var failure: RuntimeDiagnostic?
        player.onFailure = { failure = $0 }
        player.play()
        try await wait("failure") { failure != nil }
        XCTAssertEqual(failure, .gifRead)
        XCTAssertNil(player.view.image)
        player.pause()
        player.play()
        player.configure(maxPixel: 32, fps: 24)
        XCTAssertFalse(player.isDecoding)
    }

    func testRendererReportsAnAsynchronousOpenFailureAndReleasesThePlayer() async throws {
        let screen = try display()
        let url = root.appendingPathComponent("broken.gif")
        try Data("not a picture".utf8).write(to: url)
        var failures: [RuntimeDiagnostic] = []
        let renderer = Renderer(
            wallpaper: Wallpaper(title: "Broken", path: url.path, root: root.path, kind: .web),
            screen: screen, onDiagnostic: { failures.append($0) }, onError: { _ in })
        defer { renderer.stop() }
        try await wait("failure") { !failures.isEmpty }
        XCTAssertEqual(failures, [.gifRead])
        XCTAssertNil(renderer.gif)
        XCTAssertNil(renderer.window.contentView)
    }

    func testRapidRendererReplacementReleasesEveryPlayer() async throws {
        let screen = try display()
        let url = try write(SyntheticGIF(delays: [2, 2, 2], width: 512, height: 384))
        let wallpaper = Wallpaper(title: "Fast", path: url.path, root: root.path, kind: .web)
        var players: [() -> GIFPlayer?] = []
        for round in 0..<12 {
            let renderer = Renderer(wallpaper: wallpaper, screen: screen, onError: { XCTFail($0) })
            weak let player = renderer.gif
            players.append { player }
            if round % 3 == 0 {
                try await wait("picture") { renderer.gif?.view.image != nil }
            }
            if round % 2 == 0 { renderer.setPaused(true, retainingScene: true) }
            await renderer.stopAndDrainForMaintenance()
            XCTAssertNil(renderer.gif)
            XCTAssertFalse(renderer.hasLiveResources)
        }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(players.allSatisfy { $0() == nil })
    }

    // MARK: Helpers

    private func display() throws -> NSScreen {
        guard let screen = NSScreen.main else { throw XCTSkip("Desktop display required") }
        return screen
    }

    private func write(_ gif: SyntheticGIF) throws -> URL {
        let url = root.appendingPathComponent(UUID().uuidString + ".gif")
        try gif.data.write(to: url)
        return url
    }

    private func makePlayer(
        _ url: URL, maxPixel: Int = 4096, fps: Int32 = 30, space: CGColorSpace? = nil,
        probe: GIFDecoder.DecodeProbe? = nil
    ) -> GIFPlayer {
        GIFPlayer(
            url: url, size: CGSize(width: 64, height: 48), maxPixel: maxPixel, fps: fps,
            colorSpace: { space }, decodeProbe: probe)
    }

    private func wait(
        _ label: String, file: StaticString = #filePath, line: UInt = #line,
        until condition: () -> Bool
    ) async throws {
        for _ in 0..<1000 where !condition() {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(condition(), label, file: file, line: line)
    }

    private static func cgImage(_ image: NSImage?) -> CGImage? {
        image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    /// Premultiplied BGRA in sRGB.
    private static func pixels(_ image: NSImage?) -> [UInt8] {
        guard let image = cgImage(image) else { return [] }
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        bytes.withUnsafeMutableBytes {
            let context = CGContext(
                data: $0.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: image.width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                    | CGBitmapInfo.byteOrder32Little.rawValue)
            context?.interpolationQuality = .none
            context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return bytes
    }
}

@MainActor private final class Display {
    var space: CGColorSpace
    init(_ space: CGColorSpace) { self.space = space }
}

@MainActor private final class Recorder {
    private(set) var frames: [Int] = []
    private(set) var times: [TimeInterval] = []
    var gaps: [TimeInterval] { zip(times.dropFirst(), times).map { $0 - $1 } }
    func attach(_ player: GIFPlayer) {
        player.onFrame = { [unowned self] in
            frames.append($0)
            times.append(ProcessInfo.processInfo.systemUptime)
        }
    }
}

/// Records the decodes of a player and optionally slows them down.
private class Probe: @unchecked Sendable {
    private let lock = NSLock()
    private let delay: TimeInterval
    private var decoded: [Int] = []
    private var running = 0
    private var most = 0
    init(delay: TimeInterval = 0) { self.delay = delay }
    var frames: [Int] { lock.withLock { decoded } }
    var mostAtOnce: Int { lock.withLock { most } }
    var record: GIFDecoder.DecodeProbe { { [self] in run($0) } }
    func run(_ index: Int) {
        lock.withLock {
            decoded.append(index)
            running += 1
            most = max(most, running)
        }
        hold(index)
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        lock.withLock { running -= 1 }
    }
    func hold(_ index: Int) {}
}

/// A clock and a timer that only move when a test says so. The player under test
/// plans, delays and cancels as in production; the test decides when time passes.
@MainActor private final class ManualGIFScheduler: GIFScheduling {
    private(set) var now: TimeInterval = 1_000
    private var alarms: [(id: UUID, due: TimeInterval, action: @MainActor () -> Void)] = []
    var pending: Int { alarms.count }
    var nextDue: TimeInterval? { alarms.map(\.due).min() }

    func schedule(after seconds: TimeInterval, _ action: @escaping @MainActor () -> Void)
        -> AnyCancellable
    {
        let id = UUID()
        alarms.append((id, now + seconds, action))
        return AnyCancellable { [weak self] in self?.alarms.removeAll { $0.id == id } }
    }

    func advance(by seconds: TimeInterval) { advance(to: now + seconds) }

    /// Moves the clock. Alarms that fall due run in order, each at its own time.
    func advance(to time: TimeInterval) {
        while let next = alarms.filter({ $0.due <= time }).min(by: { $0.due < $1.due }) {
            alarms.removeAll { $0.id == next.id }
            now = max(now, next.due)
            next.action()
        }
        now = max(now, time)
    }
}

/// Frames and the manual clock time at which they were shown.
@MainActor private final class ClockRecorder {
    private(set) var frames: [Int] = []
    private(set) var times: [TimeInterval] = []
    var gaps: [TimeInterval] { zip(times.dropFirst(), times).map { $0 - $1 } }
    func attach(_ player: GIFPlayer, _ clock: ManualGIFScheduler) {
        player.onFrame = { [unowned self, unowned clock] in
            frames.append($0)
            times.append(clock.now)
        }
    }
}

/// A decode that stays blocked until the test lets it end, standing for a decode
/// that takes a known time on the manual clock.
private final class Stepper: Probe, @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)
    private let state = NSLock()
    private var arrived = 0
    private var released = 0
    private var passing = false
    var waiting: Bool { state.withLock { arrived > released } }
    override func hold(_ index: Int) {
        let blocks = state.withLock {
            arrived += 1
            return !passing
        }
        // The limit only keeps a failed test from hanging.
        if blocks { _ = semaphore.wait(timeout: .now() + 30) }
    }
    func release() {
        state.withLock { released += 1 }
        semaphore.signal()
    }
    /// Lets every later decode pass at once, for cleanup.
    func open() {
        state.withLock { passing = true }
        for _ in 0..<64 { semaphore.signal() }
    }
}

/// The real `GIFPlayer` with its real decoding on a manual clock.
@MainActor private final class DeterministicRun {
    let clock = ManualGIFScheduler()
    let recorder = ClockRecorder()
    let player: GIFPlayer

    init(_ url: URL, fps: Int32, probe: GIFDecoder.DecodeProbe? = nil) {
        player = GIFPlayer(
            url: url, size: CGSize(width: 64, height: 48), maxPixel: 4096, fps: fps,
            colorSpace: { nil }, decodeProbe: probe, scheduler: clock)
        recorder.attach(player, clock)
    }

    /// The first picture. A player that never shows it fails here.
    func start() async throws {
        try await wait("first frame") { recorder.frames.count == 1 }
    }

    func startStepping(_ stepper: Stepper) async throws {
        try await wait("first decode blocked") { stepper.waiting }
        stepper.release()
        try await start()
    }

    /// Lets time pass until the next frame is shown: the prepared frame's timer is run
    /// at its time.
    func showNextFrame(file: StaticString = #filePath, line: UInt = #line) async throws {
        let before = recorder.frames.count
        try await wait("next frame or timer", file: file, line: line) {
            recorder.frames.count > before || clock.pending > 0
        }
        if recorder.frames.count == before, let due = clock.nextDue { clock.advance(to: due) }
        XCTAssertEqual(recorder.frames.count, before + 1, file: file, line: line)
    }

    /// As above, with a decode of the next frame that takes `decodeTime` on the clock.
    func showNextFrame(
        decodeTime: TimeInterval, _ stepper: Stepper, file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let before = recorder.frames.count
        try await wait("decode started", file: file, line: line) { stepper.waiting }
        clock.advance(by: decodeTime)
        stepper.release()
        try await showNextFrame(file: file, line: line)
        XCTAssertEqual(recorder.frames.count, before + 1, file: file, line: line)
    }

    /// Waits for a condition; the iteration limit only ends a stuck test.
    private func wait(
        _ label: String, file: StaticString = #filePath, line: UInt = #line,
        until condition: () -> Bool
    ) async throws {
        for _ in 0..<1000 where !condition() {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(condition(), label, file: file, line: line)
    }
}

/// Blocks the first decode of one frame until it is opened.
private final class Gate: Probe, @unchecked Sendable {
    private let blocking: Int
    private let semaphore = DispatchSemaphore(value: 0)
    private let state = NSLock()
    private var blocked = false
    private var opened = false
    init(blocking: Int) {
        self.blocking = blocking
        super.init()
    }
    var isBlocked: Bool { state.withLock { blocked } }
    var wait: GIFDecoder.DecodeProbe { record }
    override func hold(_ index: Int) {
        let holds = state.withLock {
            guard index == blocking, !blocked, !opened else { return false }
            blocked = true
            return true
        }
        if holds { _ = semaphore.wait(timeout: .now() + 10) }
    }
    func open() {
        let signal = state.withLock {
            defer { opened = true }
            return !opened
        }
        if signal { semaphore.signal() }
    }
}

/// A looping GIF with a 16 colour palette. Partial GIFs use transparency and
/// cycle through the disposal methods 1, 2 and 3 with partial frames.
private struct SyntheticGIF {
    let data: Data
    /// The composed canvas of every frame as premultiplied BGRA.
    let canvases: [[UInt8]]

    /// Delays are in hundredths of a second.
    init(delays: [Int], partial: Bool = false, width: Int = 64, height: Int = 48) {
        var palette: [[UInt8]] = []
        for index in 0..<16 {
            let red: Int = index * 17
            let green: Int = 255 - index * 13
            let blue: Int = (index * 71) % 256
            palette.append([UInt8(red), UInt8(green), UInt8(blue)])
        }
        let transparent = 15
        var data = Data("GIF89a".utf8)
        var canvases: [[UInt8]] = []
        func short(_ value: Int) {
            data.append(contentsOf: [UInt8(value & 255), UInt8(value >> 8)])
        }
        short(width)
        short(height)
        data.append(contentsOf: [0xF3, 0, 0])
        for color in palette { data.append(contentsOf: color) }
        data.append(contentsOf: [0x21, 0xFF, 11] + Array("NETSCAPE2.0".utf8) + [3, 1, 0, 0, 0])
        var canvas = [Int](repeating: -1, count: width * height)
        for (number, delay) in delays.enumerated() {
            let full = number == 0 || !partial
            let w = full ? width : width * 5 / 16
            let h = full ? height : height / 3
            let x0 = full ? 0 : (number * (width / 9)) % (width - w)
            let y0 = full ? 0 : (number * (height / 7)) % (height - h)
            let disposal = full ? 1 : [1, 2, 3][number % 3]
            var pixels = [Int](repeating: 0, count: w * h)
            for y in 0..<h {
                for x in 0..<w {
                    let cell = x / 4 + y / 4 + number
                    var value = cell % 15
                    if partial, cell % 3 == 0 { value = transparent }
                    if partial, full, x < width / 4, y < height / 4 { value = transparent }
                    pixels[y * w + x] = value
                }
            }
            data.append(contentsOf: [0x21, 0xF9, 4, UInt8(disposal << 2 | (partial ? 1 : 0))])
            short(delay)
            data.append(contentsOf: [UInt8(transparent), 0, 0x2C])
            short(x0)
            short(y0)
            short(w)
            short(h)
            data.append(0)
            Self.compress(pixels, into: &data)
            let before = canvas
            for y in 0..<h {
                for x in 0..<w where !partial || pixels[y * w + x] != transparent {
                    canvas[(y0 + y) * width + x0 + x] = pixels[y * w + x]
                }
            }
            var raw = [UInt8](repeating: 0, count: width * height * 4)
            for (offset, value) in canvas.enumerated() where value >= 0 {
                let color = palette[value]
                let bgra: [UInt8] = [color[2], color[1], color[0], 255]
                raw.replaceSubrange((offset * 4)..<(offset * 4 + 4), with: bgra)
            }
            canvases.append(raw)
            if disposal == 2 {
                for y in 0..<h {
                    for x in 0..<w { canvas[(y0 + y) * width + x0 + x] = -1 }
                }
            }
            if disposal == 3 { canvas = before }
        }
        data.append(0x3B)
        self.data = data
        self.canvases = canvases
    }

    /// LZW with a clear code before the table would grow beyond five bits.
    private static func compress(_ pixels: [Int], into data: inout Data) {
        var accumulator = 0
        var bits = 0
        var bytes: [UInt8] = []
        func emit(_ code: Int) {
            accumulator |= code << bits
            bits += 5
            while bits >= 8 {
                bytes.append(UInt8(accumulator & 255))
                accumulator >>= 8
                bits -= 8
            }
        }
        emit(16)
        for (offset, pixel) in pixels.enumerated() {
            if offset > 0, offset % 10 == 0 { emit(16) }
            emit(pixel)
        }
        emit(17)
        if bits > 0 { bytes.append(UInt8(accumulator & 255)) }
        data.append(4)
        for start in stride(from: 0, to: bytes.count, by: 255) {
            let block = bytes[start..<min(start + 255, bytes.count)]
            data.append(UInt8(block.count))
            data.append(contentsOf: block)
        }
        data.append(0)
    }
}
