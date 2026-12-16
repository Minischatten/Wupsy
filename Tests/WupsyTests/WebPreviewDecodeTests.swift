import AppKit
import ImageIO
import SwiftUI
import XCTest

@testable import Wupsy

/// A web page without its own `preview.jpg` is the normal case: the loader makes no
/// decode attempt for it, and the generated picture still reaches every view once. All
/// pages are synthetic; captures are replaced by the store's injectable closure.
@MainActor final class WebPreviewDecodeTests: XCTestCase {
    private var root: URL!
    private var cache: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("WupsyWebPreviewDecodeTests-" + UUID().uuidString)
        cache = root.appendingPathComponent("Cache")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private enum Tint {
        case red, green, blue
        var color: CGColor {
            switch self {
            case .red: CGColor(red: 1, green: 0, blue: 0, alpha: 1)
            case .green: CGColor(red: 0, green: 1, blue: 0, alpha: 1)
            case .blue: CGColor(red: 0, green: 0, blue: 1, alpha: 1)
            }
        }
    }

    private func jpeg(_ tint: Tint) throws -> Data {
        let context = try XCTUnwrap(
            CGContext(
                data: nil, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 256,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(tint.color)
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
        let data = NSMutableData()
        let target = try XCTUnwrap(
            CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(target, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(target))
        return data as Data
    }

    /// A page; `preview` is the content of its own `preview.jpg`, if any.
    private func page(_ name: String, preview: Data? = nil) throws -> Wallpaper {
        let directory = root.appendingPathComponent("Pages/\(name)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let entry = directory.appendingPathComponent("index.html")
        try Data("<body></body>".utf8).write(to: entry)
        if let preview { try preview.write(to: directory.appendingPathComponent("preview.jpg")) }
        return Wallpaper(title: name, path: entry.path, root: directory.path, kind: .web)
    }

    @MainActor private final class Captures {
        var entries: [URL] = []
        var results: [String: WebSnapshotResult] = [:]
        var gated: Set<String> = []
        var running = 0
    }

    private func store(_ captures: Captures) -> WebThumbnailStore {
        WebThumbnailStore(directory: cache, maintenance: MaintenanceCoordinator()) { entry, _ in
            captures.entries.append(entry)
            captures.running += 1
            defer { captures.running -= 1 }
            let name = entry.deletingLastPathComponent().lastPathComponent
            while captures.gated.contains(name) {
                if (try? await Task.sleep(for: .milliseconds(5))) == nil { return .cancelled }
            }
            return captures.results[name] ?? .failed
        }
    }

    private func pump(_ seconds: Double) async throws {
        let end = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < end {
            PresentationWindows.processEvents()
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func wait(
        _ what: String, seconds: Double = 8, file: StaticString = #filePath, line: UInt = #line,
        until done: () -> Bool
    ) async throws {
        let end = ContinuousClock.now + .seconds(seconds)
        while !done(), ContinuousClock.now < end { try await pump(0.02) }
        XCTAssertTrue(done(), what, file: file, line: line)
    }

    private func host(_ view: some View, height: CGFloat = 107) -> (
        NSWindow, NSHostingView<AnyView>
    ) {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 190, height: height), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: AnyView(view))
        window.contentView = hosting
        window.orderFront(nil)
        return (window, hosting)
    }

    /// The colour at a point of the rendered view, as 0...255 channels.
    private func pixel(_ hosting: NSView, y: CGFloat = 53) throws -> (r: Int, g: Int, b: Int) {
        let rep = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        let color = try XCTUnwrap(
            rep.colorAt(x: Int(hosting.bounds.width / 2), y: Int(y))?.usingColorSpace(.sRGB))
        return (
            Int(color.redComponent * 255), Int(color.greenComponent * 255),
            Int(color.blueComponent * 255)
        )
    }

    /// The view's colour space differs from sRGB, so only the dominant channel counts.
    private func isRed(_ p: (r: Int, g: Int, b: Int)) -> Bool {
        p.r > 180 && p.r > p.g + 80 && p.r > p.b + 120
    }
    private func isGreen(_ p: (r: Int, g: Int, b: Int)) -> Bool {
        p.g > 180 && p.g > p.r + 80 && p.g > p.b + 80
    }
    private func isBlue(_ p: (r: Int, g: Int, b: Int)) -> Bool {
        p.b > 180 && p.b > p.r + 100 && p.b > p.g + 100
    }

    // MARK: Decode attempts

    func testMissingProjectPictureMakesNoDecodeAttempt() async throws {
        var attempts = 0
        let counter = Counter()
        let loader = ImageLoader(beforeThumbnailWork: { _ in await counter.hit() })
        let missing = try page("missing")
        let result = await loader.thumbnail(missing)
        XCTAssertNil(result)
        attempts = await counter.value
        XCTAssertEqual(attempts, 0)
        XCTAssertTrue(missing.usesGeneratedWebThumbnail)
        // A larger size takes the same way out.
        let large = await loader.thumbnail(missing, maxPixel: 1280)
        XCTAssertNil(large)
        let again = await counter.value
        XCTAssertEqual(again, 0)
    }

    func testExistingProjectPictureIsStillDecodedAndShown() async throws {
        let counter = Counter()
        let loader = ImageLoader(beforeThumbnailWork: { _ in await counter.hit() })
        let own = try page("own", preview: try jpeg(.blue))
        let image = await loader.thumbnail(own)
        XCTAssertNotNil(image)
        let attempts = await counter.value
        XCTAssertEqual(attempts, 1)
        XCTAssertFalse(own.usesGeneratedWebThumbnail)
        // In a view the project picture wins and nothing is captured.
        let captures = Captures()
        let store = store(captures)
        let (window, hosting) = host(
            WallpaperPreview(item: own).environment(\.webThumbnails, store))
        defer { window.close() }
        try await wait("blue") { (try? self.pixel(hosting)).map(self.isBlue) ?? false }
        XCTAssertEqual(captures.entries, [])
    }

    func testUndecodableProjectPictureIsTreatedAsBefore() async throws {
        let counter = Counter()
        let loader = ImageLoader(beforeThumbnailWork: { _ in await counter.hit() })
        let broken = try page("broken", preview: Data("not a picture".utf8))
        let result = await loader.thumbnail(broken)
        XCTAssertNil(result)
        // The decode is still tried, and the broken file stays authoritative.
        let attempts = await counter.value
        XCTAssertEqual(attempts, 1)
        XCTAssertFalse(broken.usesGeneratedWebThumbnail)
        let captures = Captures()
        let store = store(captures)
        let (window, hosting) = host(
            WallpaperPreview(item: broken).environment(\.webThumbnails, store))
        defer { window.close() }
        try await pump(0.6)
        XCTAssertEqual(captures.entries, [])
        let shown = try pixel(hosting)
        XCTAssertFalse(isRed(shown) || isGreen(shown) || isBlue(shown))
    }

    func testOtherKindsStillReachTheDecode() async throws {
        let counter = Counter()
        let loader = ImageLoader(beforeThumbnailWork: { _ in await counter.hit() })
        let missing = root.appendingPathComponent("gone")
        let items = [
            Wallpaper(title: "image", path: missing.path + ".png", root: root.path, kind: .image),
            Wallpaper(title: "gif", path: missing.path + ".gif", root: root.path, kind: .web),
            Wallpaper(title: "scene", path: missing.path + ".json", root: root.path, kind: .scene),
        ]
        for item in items { _ = await loader.thumbnail(item) }
        let attempts = await counter.value
        XCTAssertEqual(attempts, 3)
    }

    // MARK: Generated pictures in views

    func testGeneratedPictureIsShown() async throws {
        let captures = Captures()
        captures.results["gen"] = .picture(try jpeg(.red))
        let store = store(captures)
        let item = try page("gen")
        let (window, hosting) = host(
            WallpaperPreview(item: item).environment(\.webThumbnails, store))
        defer { window.close() }
        try await wait("red") { (try? self.pixel(hosting)).map(self.isRed) ?? false }
        XCTAssertEqual(captures.entries.count, 1)
    }

    func testSeveralViewsOfOneEntryCauseOneCapture() async throws {
        let captures = Captures()
        captures.results["multi"] = .picture(try jpeg(.red))
        captures.gated = ["multi"]
        let store = store(captures)
        let item = try page("multi")
        let stack = VStack(spacing: 0) {
            WallpaperPreview(item: item).frame(width: 190, height: 107)
            WallpaperPreview(item: item, maxPixel: 1280).frame(width: 190, height: 107)
            WallpaperPreview(item: item).frame(width: 190, height: 107)
        }.environment(\.webThumbnails, store)
        let (window, hosting) = host(stack, height: 321)
        defer { window.close() }
        try await wait("capture") { captures.running == 1 }
        try await pump(0.3)
        captures.gated = []
        try await wait("all red") {
            [53, 160, 267].allSatisfy {
                (try? self.pixel(hosting, y: CGFloat($0))).map(self.isRed) ?? false
            }
        }
        XCTAssertEqual(captures.entries.count, 1)
    }

    func testSwitchingEntriesShowsNoStalePicture() async throws {
        let captures = Captures()
        captures.results["a"] = .picture(try jpeg(.red))
        captures.results["b"] = .picture(try jpeg(.green))
        captures.gated = ["a"]
        let store = store(captures)
        let a = try page("a")
        let b = try page("b")
        let (window, hosting) = host(WallpaperPreview(item: a).environment(\.webThumbnails, store))
        defer { window.close() }
        try await wait("a running") { captures.running == 1 }
        hosting.rootView = AnyView(WallpaperPreview(item: b).environment(\.webThumbnails, store))
        try await pump(0.3)
        // A finishes while the view shows B: its picture must not appear.
        captures.gated = []
        var sawRed = false
        try await wait("b green") {
            if let p = try? self.pixel(hosting), self.isRed(p) { sawRed = true }
            return (try? self.pixel(hosting)).map(self.isGreen) ?? false
        }
        XCTAssertFalse(sawRed)
        XCTAssertEqual(
            captures.entries.map { $0.deletingLastPathComponent().lastPathComponent }, ["a", "b"])
    }

    func testFailuresAndTimeoutsAreNotRepeated() async throws {
        for (name, result) in [("fail", WebSnapshotResult.failed), ("late", .timedOut)] {
            let captures = Captures()
            captures.results[name] = result
            let store = store(captures)
            let item = try page(name)
            let (window, hosting) = host(
                WallpaperPreview(item: item).environment(\.webThumbnails, store))
            try await pump(0.6)
            for _ in 0..<3 {
                hosting.rootView = AnyView(Color.clear)
                try await pump(0.15)
                hosting.rootView = AnyView(
                    WallpaperPreview(item: item).environment(\.webThumbnails, store))
                try await pump(0.4)
            }
            window.close()
            XCTAssertEqual(captures.entries.count, 1, name)
            XCTAssertFalse(isRed(try pixel(hosting)), name)
        }
    }
}

private actor Counter {
    private(set) var value = 0
    func hit() { value += 1 }
}
