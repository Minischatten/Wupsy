import AppKit
import MetalKit
import XCTest

@testable import Wupsy

/// A paused editor frame and a window that is revealed while attempts run.
@MainActor final class WSSPreviewRevealTests: XCTestCase {
    private let fixture = WSSEditorLivePreviewTests()
    override func setUp() async throws { try await fixture.setUp() }
    override func tearDown() async throws { try await fixture.tearDown() }

    @MainActor private final class Preview {
        let player: WSSStaticPlayer
        let window: NSWindow
        private(set) var attempts = 0
        private(set) var submissions: [UUID] = []
        /// Runs while the given attempt is outstanding and returns the reported
        /// presentation time; zero means not presented.
        var outcome: (Int) -> Double = { _ in 0 }

        init(_ resources: WSSStaticResources, desktop: Bool = false) {
            let size = CGSize(width: 120, height: 180)
            let view = MTKView(frame: NSRect(origin: .zero, size: size), device: resources.device)
            player = WSSStaticPlayer(
                resources: resources, size: size, scale: 1, maxDimension: 480, fps: 30,
                resolution: .hiDPI, offset: 2, metalView: view, desktopPlayback: desktop,
                editorFrameStepping: !desktop, onError: { XCTFail($0) })
            window = NSWindow(
                contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless,
                backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view
            window.center()
            window.orderFrontRegardless()
        }

        /// Decides every submitted attempt itself, before the system can report.
        func observe() {
            player.onFrameEncoded = { [weak self] _, _, _ in
                Task { @MainActor [weak self] in
                    guard let self, let id = player.editorSubmission else { return }
                    attempts += 1
                    submissions.append(id)
                    let time = outcome(attempts)
                    player.editorFramePresented(id, at: time)
                }
            }
        }

        func close() {
            player.stop()
            window.close()
        }
    }

    private var loaded: WSSStaticResources?

    /// The fixture can copy each project only once.
    private func resources() async throws -> WSSStaticResources {
        if let loaded { return loaded }
        let value = try await fixture.project("WSS-Slime-Spatial-v1").resources
        loaded = value
        return value
    }

    private func preview(desktop: Bool = false) async throws -> Preview {
        let value = Preview(try await resources(), desktop: desktop)
        try await Task.sleep(for: .milliseconds(300))
        value.observe()
        return value
    }

    /// Waits until the attempts stop and checks that none follows.
    private func settle(
        _ preview: Preview, _ expected: Int, file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        for _ in 0..<200 where preview.attempts < expected || !preview.player.isEditorFrameSettled {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(preview.attempts, expected, file: file, line: line)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(preview.attempts, expected, "no further attempts", file: file, line: line)
        XCTAssertEqual(preview.player.elapsed, 3, "paused time", file: file, line: line)
        XCTAssertTrue(preview.player.view.isPaused, file: file, line: line)
    }

    func testRevealBeforeTheLastAttemptAddsNone() async throws {
        let preview = try await preview()
        defer { preview.close() }
        preview.outcome = { attempt in
            if attempt < 3 { preview.player.editorSurfaceRevealed() }
            return 0
        }
        preview.player.stepEditorFrame(to: 3, resetTrail: true)
        try await settle(preview, 3)
        XCTAssertTrue(preview.player.hasPendingEditorFrame)
    }

    func testRevealsDuringTheLastAttemptAddExactlyOne() async throws {
        for reveals in [1, 4] {
            let preview = try await preview()
            defer { preview.close() }
            preview.outcome = { attempt in
                if attempt >= 3 {
                    for _ in 0..<reveals { preview.player.editorSurfaceRevealed() }
                }
                return 0
            }
            preview.player.stepEditorFrame(to: 3, resetTrail: true)
            try await settle(preview, 4)
        }
    }

    func testPresentedFurtherAttemptEndsTheRequest() async throws {
        let preview = try await preview()
        defer { preview.close() }
        preview.outcome = { attempt in
            if attempt == 3 { preview.player.editorSurfaceRevealed() }
            return attempt == 4 ? 1 : 0
        }
        preview.player.stepEditorFrame(to: 3, resetTrail: true)
        try await settle(preview, 4)
        XCTAssertFalse(preview.player.hasPendingEditorFrame)
    }

    func testRevealAfterTheLastAttemptStartsAFreshRequest() async throws {
        let preview = try await preview()
        defer { preview.close() }
        preview.player.stepEditorFrame(to: 3, resetTrail: true)
        try await settle(preview, 3)
        preview.player.editorSurfaceRevealed()
        try await settle(preview, 6)
    }

    func testStopAndANewTargetDuringTheFurtherAttemptIgnoreItsLateReport() async throws {
        for stop in [true, false] {
            let preview = try await preview()
            defer { preview.close() }
            preview.outcome = { attempt in
                if attempt == 3 { preview.player.editorSurfaceRevealed() }
                if attempt == 4 {
                    if stop {
                        preview.player.stop()
                    } else {
                        preview.player.stepEditorFrame(to: 3, resetTrail: false)
                    }
                }
                return 0
            }
            preview.player.stepEditorFrame(to: 3, resetTrail: true)
            if stop {
                for _ in 0..<200 where preview.attempts < 4 {
                    try await Task.sleep(for: .milliseconds(10))
                }
                preview.player.editorFramePresented(preview.submissions[3], at: 0)
                preview.player.editorSurfaceRevealed()
                try await Task.sleep(for: .milliseconds(600))
                XCTAssertEqual(preview.attempts, 4)
                XCTAssertFalse(preview.player.hasPendingEditorFrame)
            } else {
                // The new target has its own three attempts.
                try await settle(preview, 7)
                preview.player.editorFramePresented(preview.submissions[3], at: 1)
                XCTAssertTrue(preview.player.hasPendingEditorFrame, "stale report")
            }
        }
    }

    func testDesktopPlaybackIgnoresTheReveal() async throws {
        let preview = try await preview(desktop: true)
        defer { preview.close() }
        preview.player.editorSurfaceRevealed()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(preview.attempts, 0)
        XCTAssertFalse(preview.player.hasPendingEditorFrame)
    }

    /// The order that failed before: a really covered window is revealed while
    /// the third attempt is outstanding.
    func testRevealedWindowPresentsAfterAThirdCoveredAttempt() async throws {
        guard PresentationWindows.isRequired else {
            throw XCTSkip("Needs on-screen Metal presentation")
        }
        let resources = try await resources()
        for round in 0..<3 {
            let preview = Preview(resources)
            let windows = PresentationWindows()
            await windows.establish(preview.window, "round \(round)")
            let frame = preview.window.frame.insetBy(dx: -20, dy: -20)
            let cover = NSWindow(
                contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            cover.isReleasedWhenClosed = false
            cover.backgroundColor = .darkGray
            cover.level = NSWindow.Level(rawValue: PresentationWindows.level.rawValue + 1)
            cover.setFrame(frame, display: true)
            cover.orderFrontRegardless()
            defer {
                cover.close()
                windows.restore()
                preview.close()
            }
            try await Task.sleep(for: .milliseconds(500))
            var attempts = 0
            preview.player.onFrameEncoded = { _, _, _ in
                attempts += 1
                if attempts == 3 {
                    Task { @MainActor in
                        cover.orderOut(nil)
                        preview.player.editorSurfaceRevealed()
                    }
                }
            }
            preview.player.stepEditorFrame(to: 3, resetTrail: true)
            for _ in 0..<300 where preview.player.hasPendingEditorFrame {
                PresentationWindows.processEvents()
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertFalse(preview.player.hasPendingEditorFrame, "round \(round)")
            XCTAssertTrue((3...4).contains(attempts), "\(attempts)")
            print("Wupsy reveal round \(round): attempts \(attempts)")
            XCTAssertEqual(preview.player.elapsed, 3)
        }
    }
}
