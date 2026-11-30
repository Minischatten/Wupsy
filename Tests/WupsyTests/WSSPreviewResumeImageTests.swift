import AppKit
import XCTest

@testable import Wupsy

/// Samples what the window server shows around a resume. A view without a
/// presented frame lets the window behind it through: black in the enlarged
/// preview, and the marker color set here in the normal one.
@MainActor final class WSSPreviewResumeImageTests: XCTestCase {
    // Obsoleted in the SDK, still the only way to read one of our own windows
    // without a screen recording permission. Test use only.
    private typealias Capture =
        @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?

    private func sample(_ window: NSWindow, _ view: NSView) throws -> SIMD3<Int> {
        let symbol = try XCTUnwrap(
            dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"))
        // Only this window (option 1 << 3), without its frame effects (1).
        let image = try XCTUnwrap(
            unsafeBitCast(symbol, to: Capture.self)(
                .null, 1 << 3, UInt32(window.windowNumber), 1)?.takeRetainedValue())
        let rect = view.convert(view.bounds, to: nil)
        let scale = CGFloat(image.width) / window.frame.width
        // Near the lower left corner, away from the animated layer.
        let x = Int((rect.minX + rect.width * 0.1) * scale)
        let y = Int((window.frame.height - rect.maxY + rect.height * 0.9) * scale)
        let color = try XCTUnwrap(NSBitmapImageRep(cgImage: image).colorAt(x: x, y: y))
        return SIMD3(
            Int(color.redComponent * 255), Int(color.greenComponent * 255),
            Int(color.blueComponent * 255))
    }

    private func difference(_ a: SIMD3<Int>, _ b: SIMD3<Int>) -> Int {
        max(abs(a.x - b.x), abs(a.y - b.y), abs(a.z - b.z))
    }

    func testResumeKeepsAnImageOnScreenInBothPreviewSizes() async throws {
        guard ProcessInfo.processInfo.environment["WUPSY_REQUIRE_METAL_PRESENTATION"] == "1"
        else { throw XCTSkip("Needs on-screen Metal presentation") }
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

    // The sampled background does not animate, so any other color is a gap.
    private func expectUnchanged(
        _ frozen: SIMD3<Int>, _ window: NSWindow, _ host: WSSPreviewHost, _ label: String,
        during action: () -> Void
    ) async throws {
        action()
        var worst = 0
        for _ in 0..<80 {
            worst = max(worst, difference(try sample(window, host.surface), frozen))
            try await Task.sleep(for: .milliseconds(2))
        }
        XCTAssertLessThanOrEqual(worst, 6, label)
    }

    private func exercise(_ doc: WSSEditorDocument) async throws {
        try doc.addSlime()
        await doc.waitForPreview()
        let host = WSSPreviewHost(document: doc)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 330),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .magenta
        window.contentView = host
        window.center()
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        let windows = PresentationWindows()
        defer {
            windows.restore()
            host.shutdown()
            window.close()
        }
        // The sampled frames must have been presented, so both sizes stay visible.
        func requireVisible(_ shown: NSWindow, _ step: String) async {
            await windows.establish(shown, step)
        }
        await requireVisible(window, "normal preview")
        func playing(_ value: Bool) {
            doc.playing = value
            host.update(doc)
        }
        // Normal, enlarged, and normal again after the window transfer.
        for size in ["normal", "enlarged", "restored"] {
            if size == "enlarged" { host.expand() }
            if size == "restored" { host.restore() }
            let shown = host.expandedWindow ?? window
            await requireVisible(shown, "\(size) preview")
            for round in 0..<4 {
                playing(true)
                try await Task.sleep(for: .milliseconds(500))
                playing(false)
                if round.isMultiple(of: 2) {
                    try await Task.sleep(for: .milliseconds(200))
                    host.surface.stepFrame(.forward)
                }
                try await Task.sleep(for: .milliseconds(500))
                let frozen = try sample(shown, host.surface)
                XCTAssertGreaterThan(difference(frozen, .zero), 20, size)
                XCTAssertGreaterThan(difference(frozen, SIMD3(255, 0, 255)), 20, size)
                try await expectUnchanged(frozen, shown, host, "\(size) resume \(round)") {
                    playing(true)
                }
            }
            await requireVisible(shown, "\(size) preview after sampling")
        }
        // Resume directly after a paused window transfer, in both directions.
        for transfer in [{ host.expand() }, { host.restore() }] {
            playing(false)
            transfer()
            windows.raise(host.expandedWindow)
            try await Task.sleep(for: .milliseconds(900))
            let shown = host.expandedWindow ?? window
            await requireVisible(shown, "after paused transfer")
            let frozen = try sample(shown, host.surface)
            XCTAssertGreaterThan(difference(frozen, .zero), 20)
            try await expectUnchanged(frozen, shown, host, "after paused transfer") {
                playing(true)
            }
            try await Task.sleep(for: .milliseconds(500))
        }
    }
}
