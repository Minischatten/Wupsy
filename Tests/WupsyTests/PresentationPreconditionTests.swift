import AppKit
import XCTest

@testable import Wupsy

/// Counter-checks of the presentation test setup. The classification runs
/// everywhere; the window checks need a physical display and the strict setting.
@MainActor final class PresentationPreconditionTests: XCTestCase {
    func testViolatedWindowConditionsAreNamed() {
        let prefix = PresentationDiagnosis.precondition
        var never = PresentationVisibilityHistory()
        never.record(false)
        var lost = PresentationVisibilityHistory()
        lost.record(true)
        lost.record(false)
        var shown = PresentationVisibilityHistory()
        shown.record(false)
        shown.record(true)
        func violated(
            _ history: PresentationVisibilityHistory,
            _ change: (inout PresentationWindowState) -> Void
        ) -> String? {
            var state = PresentationWindowState()
            change(&state)
            return PresentationDiagnosis.violatedPrecondition(state, history)
        }
        XCTAssertNil(violated(shown) { _ in })
        XCTAssertEqual(
            violated(shown) { $0.isVisible = false }, prefix + "test window is not on screen")
        XCTAssertEqual(
            violated(shown) { $0.isMiniaturized = true }, prefix + "test window is not on screen")
        XCTAssertEqual(violated(lost) { _ in }, prefix + "test window is occluded")
        XCTAssertEqual(
            violated(never) {
                $0.occlusionVisible = false
                $0.coveredPercent = 100
            }, prefix + "test window is occluded")
        // A missing or stale state alone does not prove a covered window.
        for covered: Int? in [nil, 0, 99] {
            let message = violated(never) {
                $0.occlusionVisible = false
                $0.coveredPercent = covered
            }
            XCTAssertEqual(message?.hasPrefix(prefix + "macOS never reported"), true)
            XCTAssertEqual(message?.contains("test window is occluded"), false)
        }
    }

    func testMissingWorkAndMissingPresentationStayDistinct() {
        func failure(
            _ draws: Int?, _ submitted: Int, _ completed: Int, _ confirmed: Int, _ zero: Int
        ) -> String {
            PresentationDiagnosis.failure(
                PresentationCounts(
                    draws: draws, submitted: submitted, completed: completed, confirmed: confirmed,
                    presentedZero: zero))
        }
        XCTAssertEqual(failure(0, 0, 0, 0, 0), "No GPU work: no draw callback")
        XCTAssertEqual(failure(5, 0, 0, 0, 0), "No GPU work: no submission")
        XCTAssertEqual(failure(nil, 0, 0, 0, 0), "No GPU work: no submission")
        XCTAssertEqual(failure(5, 5, 0, 0, 0), "No GPU completion for the submitted work")
        // Completed GPU work never counts as a presentation.
        XCTAssertTrue(failure(5, 5, 5, 0, 5).hasPrefix("GPU work without confirmed presentation"))
        XCTAssertTrue(failure(5, 5, 5, 0, 0).hasPrefix("No presentation confirmation"))
        XCTAssertTrue(failure(5, 5, 5, 4, 0).hasPrefix("Presentation confirmed"))

        let counts = PresentationCounts(
            draws: 7, submitted: 6, completed: 5, confirmed: 3, presentedZero: 1)
        XCTAssertEqual(counts.pending, 2)
        var history = PresentationVisibilityHistory()
        history.record(true)
        let message = PresentationDiagnosis.message(
            "step", counts: counts, state: PresentationWindowState(), history: history)
        for part in [
            "[step]", "draws=7", "submitted=6", "gpuCompleted=5", "confirmed=3",
            "presentedTime0=1", "callbacksPendingAtEnd=2", "occlusionVisible=true",
        ] {
            XCTAssertTrue(message.contains(part), part)
        }
        XCTAssertFalse(message.contains(PresentationDiagnosis.precondition))
    }

    func testWindowConditionsOnScreen() async throws {
        guard PresentationWindows.isRequired else {
            throw XCTSkip("Needs on-screen Metal presentation")
        }
        let fixture = WSSMaskEditingTests()
        try await fixture.setUp()
        do {
            try await exercise(try XCTUnwrap(fixture.doc))
        } catch {
            try await fixture.tearDown()
            throw error
        }
        try await fixture.tearDown()
    }

    private func exercise(_ doc: WSSEditorDocument) async throws {
        try doc.addSlime()
        await doc.waitForPreview()
        let host = WSSPreviewHost(document: doc)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 330),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.center()
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        let windows = PresentationWindows()
        var covers: [NSWindow] = []
        defer {
            for cover in covers { cover.close() }
            windows.restore()
            host.shutdown()
            window.close()
        }
        func cover(_ level: NSWindow.Level) -> NSWindow {
            let frame = window.frame.insetBy(dx: -20, dy: -20)
            let cover = NSWindow(
                contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            cover.isReleasedWhenClosed = false
            cover.backgroundColor = .darkGray
            cover.level = level
            cover.setFrame(frame, display: true)
            cover.orderFrontRegardless()
            covers.append(cover)
            return cover
        }
        let above = NSWindow.Level(rawValue: PresentationWindows.level.rawValue + 1)
        var player: WSSStaticPlayer { host.surface.player! }
        // Three new confirmations; nil on success.
        func presents(_ step: String, attempts: Int = 100) async -> String? {
            let observer = PresentationObserver(player)
            let current = player
            let message = await windows.failure(
                step, observer: observer, attempts: attempts, interval: .milliseconds(20)
            ) { observer.counts.confirmed >= 3 }
            XCTAssertTrue(current.view.delegate === current, "\(step): delegate restored")
            XCTAssertNil(current.onFrameEncoded, "\(step): frame callback restored")
            print(
                "PRESENTATION_CHECK \(step): \(message ?? "confirmed \(observer.counts.summary)")")
            return message
        }

        await windows.establish(window, "normal preview")
        XCTAssertEqual(window.level, PresentationWindows.level)
        for _ in 0..<100 where player.view.isPaused {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(NSApp.isActive)
        var message = await presents("visible, inactive app")
        XCTAssertNil(message)

        // An ordinary window ordered to the front stays below the raised window.
        let ordinary = cover(.normal)
        message = await presents("ordinary window in front")
        XCTAssertNil(message)
        ordinary.close()

        // Covered before the check: fails although the GPU keeps completing frames.
        let full = cover(above)
        let setup = await windows.establishmentFailure(window, "covered setup")
        message = await presents("covered", attempts: 50)
        print("PRESENTATION_CHECK covered setup: \(setup ?? "no failure")")
        for text in [setup, message] {
            XCTAssertEqual(
                text?.hasPrefix("Presentation test precondition failed: test window is occluded"),
                true, text ?? "no failure")
        }
        XCTAssertEqual(message?.contains(" confirmed=0 "), true, message ?? "")
        XCTAssertEqual(message?.contains("gpuCompleted=0 "), false, message ?? "")
        full.close()

        await windows.establish(window, "visible again")
        message = await presents("visible again")
        XCTAssertNil(message)

        // Covered during the check.
        var late: NSWindow?
        let observer = PresentationObserver(player)
        message = await windows.failure(
            "covered during the check", observer: observer, attempts: 50,
            interval: .milliseconds(20)
        ) {
            if late == nil, observer.counts.confirmed > 0 { late = cover(above) }
            return false
        }
        print("PRESENTATION_CHECK covered during the check: \(message ?? "no failure")")
        XCTAssertEqual(
            message?.hasPrefix("Presentation test precondition failed: test window is occluded"),
            true, message ?? "no failure")
        late?.close()
        await windows.establish(window, "after the late cover")

        host.expand()
        windows.raise(host.expandedWindow)
        message = await presents("enlarged")
        XCTAssertNil(message)
        host.restore()
        message = await presents("restored")
        XCTAssertNil(message)

        // A paused frame step.
        doc.playing = false
        host.update(doc)
        await windows.establish(window, "paused preview")
        let paused = player
        for _ in 0..<100 where !paused.isEditorFrameSettled {
            try await Task.sleep(for: .milliseconds(20))
        }
        let step = PresentationObserver(paused)
        host.surface.stepFrame(.forward)
        XCTAssertTrue(paused.hasPendingEditorFrame)
        message = await windows.failure(
            "paused step", observer: step, attempts: 120, interval: .milliseconds(20)
        ) { !paused.hasPendingEditorFrame }
        XCTAssertNil(message)
        XCTAssertGreaterThan(step.counts.confirmed, 0)

        // Suitable window, but nothing is drawn: still a failure, not a precondition.
        message = await presents("paused without a step", attempts: 25)
        XCTAssertEqual(message?.hasPrefix("No GPU work: no draw callback"), true, message ?? "")

        windows.restore()
        XCTAssertEqual(window.level, .normal)
    }
}
