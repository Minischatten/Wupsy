import AppKit
import WebKit
import WupsyObjC
import XCTest

@testable import Wupsy

private final class RejectingSetter: NSObject {
    @objc var drawsBackground: Bool {
        get { true }
        set {
            NSException(name: .internalInconsistencyException, reason: "synthetic", userInfo: nil)
                .raise()
        }
    }
}

private final class IgnoringSetter: NSObject {
    @objc var drawsBackground: Bool {
        get { true }
        set {}
    }
}

private final class AcceptingSetter: NSObject {
    @objc var drawsBackground = true
}

final class CustomWidgetBackgroundTests: XCTestCase {
    func testMissingRejectingAndIgnoringTargetsAreReportedWithoutCrashing() {
        // A plain object has no such key: KVC raises NSUnknownKeyException.
        XCTAssertFalse(WupsyDisableViewBackground(NSObject()))
        XCTAssertFalse(WupsyDisableViewBackground(RejectingSetter()))
        XCTAssertFalse(WupsyDisableViewBackground(IgnoringSetter()))
        let accepting = AcceptingSetter()
        XCTAssertTrue(WupsyDisableViewBackground(accepting))
        XCTAssertFalse(accepting.drawsBackground)
    }

    @MainActor func testCurrentWebKitStillAcceptsTheKey() {
        _ = NSApplication.shared
        XCTAssertTrue(WupsyDisableViewBackground(WKWebView(frame: .zero)))
    }

    @MainActor func testWidgetStaysTransparentAroundItsContent() async throws {
        let corner = try await cornerColor { WupsyDisableViewBackground($0) }
        XCTAssertEqual(corner.alphaComponent, 0, accuracy: 0.01)
    }

    @MainActor func testUnavailableTransparencyFallsBackToADarkSurface() async throws {
        let corner = try await cornerColor { _ in false }
        XCTAssertEqual(corner.alphaComponent, 1, accuracy: 0.01)
        // The widget text defaults to white and must stay readable.
        XCTAssertLessThan(corner.brightnessComponent, 0.25)
    }

    func testFallbackChangesOnlyThePageBackground() {
        let package = CustomWidgetPackage.starter
        XCTAssertFalse(package.document.contains("html{background:"))
        XCTAssertEqual(
            package.document(opaqueBackground: true).replacingOccurrences(
                of: "html{background:#1c1826}", with: ""),
            package.document)
    }

    @MainActor private func cornerColor(
        _ disableBackground: (NSObject) -> Bool
    ) async throws -> NSColor {
        _ = NSApplication.shared
        let host = CustomWidgetHost(
            package: .starter, size: NSSize(width: 360, height: 190), scale: 1,
            disableBackground: disableBackground)
        defer { host.stop() }
        var failure: String?
        host.error = { failure = $0 }
        for _ in 0..<150 {
            if host.ready { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertTrue(host.ready, "HTML must finish loading")
        try await Task.sleep(for: .milliseconds(300))
        let image = try await host.view.takeSnapshot(configuration: nil)
        XCTAssertNil(failure)
        let data = try XCTUnwrap(image.tiffRepresentation)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: data))
        // Outside the card margin only the page background shows.
        return try XCTUnwrap(bitmap.colorAt(x: 2, y: 2)?.usingColorSpace(.sRGB))
    }
}
