import AppKit
import MetalKit
import XCTest

@testable import Wupsy

@MainActor final class WSSPreviewResumeHandoverTests: XCTestCase {
    func testResumeCoversThePausedViewUntilPresentationAndKeepsAtMostOne() async throws {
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
        defer {
            host.shutdown()
            window.close()
        }
        let surface = host.surface
        let strict = PresentationWindows.isRequired
        let windows = PresentationWindows()
        defer { windows.restore() }
        if strict { await windows.establish(window, "resume handover") }
        func views() -> [MTKView] { surface.subviews.compactMap { $0 as? MTKView } }
        func playing(_ value: Bool) {
            doc.playing = value
            host.update(doc)
        }
        // The covered view goes only after the new player's confirmed presentation.
        func uncovered() async throws {
            await windows.require(
                "The new view did not present",
                observer: PresentationObserver(try XCTUnwrap(surface.player)), attempts: 200,
                interval: .milliseconds(10)
            ) { surface.coveredView == nil }
            XCTAssertNil(surface.coveredView)
            XCTAssertEqual(views().count, 1)
        }
        for _ in 0..<100 where surface.player?.view.isPaused != false {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNil(surface.coveredView)
        try await Task.sleep(for: .milliseconds(200))

        playing(false)
        let paused = try XCTUnwrap(surface.player)
        let frozen = paused.elapsed
        try await Task.sleep(for: .milliseconds(200))
        playing(true)
        let resumed = try XCTUnwrap(surface.player)
        XCTAssertFalse(resumed === paused)
        // The stopped view stays below the new one, which continues at the same time.
        XCTAssertTrue(surface.coveredView === paused.view)
        XCTAssertNil(paused.view.delegate)
        XCTAssertTrue(paused.view.isPaused)
        XCTAssertEqual(views(), [paused.view, resumed.view])
        XCTAssertEqual(paused.view.frame, resumed.view.frame)
        XCTAssertGreaterThanOrEqual(resumed.elapsed, frozen)
        XCTAssertLessThan(resumed.elapsed - frozen, 0.1)
        if strict { try await uncovered() }

        // Toggling faster than any presentation keeps the one visible image.
        playing(false)
        playing(true)
        let kept = try XCTUnwrap(surface.coveredView)
        for _ in 0..<5 {
            playing(false)
            playing(true)
            XCTAssertTrue(surface.coveredView === kept)
            XCTAssertEqual(views().count, 2)
        }
        if strict { try await uncovered() }

        // A window transfer and shutdown drop the covered view at once.
        playing(false)
        playing(true)
        XCTAssertNotNil(surface.coveredView)
        host.expand()
        XCTAssertNil(surface.coveredView)
        XCTAssertEqual(views().count, 1)
        host.restore()
        XCTAssertEqual(views().count, 1)
        for _ in 0..<100 where surface.player?.view.isPaused != false {
            try await Task.sleep(for: .milliseconds(10))
        }
        playing(false)
        playing(true)
        host.shutdown()
        XCTAssertNil(surface.coveredView)
        XCTAssertTrue(views().isEmpty)
    }
}
