import AppKit
import XCTest

@testable import Wupsy

/// The still picture of a transition or thumbnail owns its readback pages: they
/// reach Core Graphics without a copy, live as long as the picture and then
/// leave the process.
@MainActor final class WSSStillPictureMemoryTests: XCTestCase {
    private let width = 640
    private let height = 360

    private func resources() throws -> WSSStaticResources {
        let image = WSSAssetID(value: "base")
        // Half transparent red over a blue background.
        return try WSSStaticResources(
            scene: WSSScene(
                width: 64, height: 36, background: SIMD3(0, 0, 1),
                layers: [
                    .image(
                        WSSImageLayer(
                            asset: image,
                            transform: WSSImageTransform(
                                center: SIMD2(32, 18), size: SIMD2(64, 36))))
                ]),
            assets: WSSStaticTests.Assets(values: [
                image: WSSImageAsset(width: 1, height: 1, payload: .rgba8(Data([255, 0, 0, 128])))
            ]),
            device: WSSStaticTests().device())
    }

    private func still(_ resources: WSSStaticResources) throws -> NSImage {
        try WSSLibraryThumbnail.renderFrame(
            resources, width: width, height: height, projection: .cover)
    }

    private func address(of image: NSImage) throws -> UnsafeMutableRawPointer {
        try autoreleasepool {
            let cg = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
            XCTAssertEqual(cg.bytesPerRow, width * 4)
            XCTAssertEqual(cg.alphaInfo, .noneSkipFirst)
            let bytes = try XCTUnwrap(cg.dataProvider?.data)
            XCTAssertEqual(CFDataGetLength(bytes), width * height * 4)
            return UnsafeMutableRawPointer(mutating: try XCTUnwrap(CFDataGetBytePtr(bytes)))
        }
    }

    /// msync refuses a range that is no longer mapped.
    private func isMapped(_ address: UnsafeMutableRawPointer) -> Bool {
        msync(address, width * height * 4, MS_ASYNC) == 0 || errno != ENOMEM
    }

    private func assertComposed(_ address: UnsafeMutableRawPointer) {
        let last = width * height * 4 - 4
        for offset in [0, last] {
            let pixel = (0..<3).map { address.load(fromByteOffset: offset + $0, as: UInt8.self) }
            XCTAssertEqual(pixel, [127, 0, 128], "blue, green, red at \(offset)")
        }
    }

    func testPictureOwnsItsPagesUntilItIsReleased() throws {
        var resources: WSSStaticResources? = try resources()
        var image: NSImage? = try autoreleasepool { try still(XCTUnwrap(resources)) }
        // The picture does not depend on the scene that drew it.
        resources = nil
        let pages = try address(of: XCTUnwrap(image))
        // A page aligned provider pointer shows that nobody copied the readback.
        XCTAssertEqual(Int(bitPattern: pages) % Int(getpagesize()), 0)
        XCTAssertTrue(isMapped(pages))
        assertComposed(pages)
        autoreleasepool { image = nil }
        XCTAssertFalse(isMapped(pages))
    }

    func testPictureStaysMappedWhileAWindowShowsIt() async throws {
        let screen = try XCTUnwrap(NSScreen.main)
        let window = NSWindow(
            contentRect: CGRect(
                origin: screen.visibleFrame.origin, size: CGSize(width: 64, height: 36)),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = .floating
        defer { window.close() }
        let resources = try resources()
        var pages: UnsafeMutableRawPointer?
        try autoreleasepool {
            let image = try still(resources)
            pages = try address(of: image)
            let view = NSImageView(image: image)
            view.imageScaling = .scaleAxesIndependently
            window.contentView = view
            window.orderFrontRegardless()
            window.displayIfNeeded()
            CATransaction.flush()
        }
        let memory = try XCTUnwrap(pages)
        try await settle()
        // Only the view holds the picture now.
        XCTAssertTrue(isMapped(memory))
        assertComposed(memory)
        autoreleasepool {
            window.contentView = NSView()
            CATransaction.flush()
        }
        let end = ContinuousClock.now + .seconds(5)
        while isMapped(memory), ContinuousClock.now < end { try await settle() }
        XCTAssertFalse(isMapped(memory))
    }

    func testThumbnailsKeepTheirPictureAfterManyReleases() throws {
        let resources = try resources()
        let kept = try WSSLibraryThumbnail.render(resources, maxPixel: 64)
        for _ in 0..<50 {
            try autoreleasepool { _ = try still(resources) }
        }
        // 1 x 1 pixel is small enough to be copied into the data value itself.
        let tiny = try autoreleasepool {
            try WSSLibraryThumbnail.render(resources, maxPixel: 1)
        }
        for image in [kept, tiny] {
            let cg = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
            let bytes = try XCTUnwrap(cg.dataProvider?.data)
            let pixel = try XCTUnwrap(CFDataGetBytePtr(bytes))
            XCTAssertEqual([pixel[0], pixel[1], pixel[2]], [127, 0, 128])
        }
    }

    private func settle() async throws {
        PresentationWindows.processEvents()
        try await Task.sleep(for: .milliseconds(100))
    }
}
