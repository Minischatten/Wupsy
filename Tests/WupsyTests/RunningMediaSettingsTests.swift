import AVFoundation
import AppKit
import XCTest

@testable import Wupsy

/// Quality profiles changed while an image, GIF or video is playing. The desktop
/// window stays, the previous picture or player continues until the new one is
/// ready, and only the latest choice is applied.
@MainActor final class RunningMediaSettingsTests: XCTestCase {
    private typealias Fixture = PausedSettingsChangeTests.Fixture

    func testImageKeepsWindowViewAndPictureAcrossEveryProfilePair() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.image))
        let renderer = try XCTUnwrap(library.renderers.first)
        let view = try XCTUnwrap(renderer.window.contentView as? NSImageView)
        try await wait("first decode") { view.image != nil }
        let window = renderer.window.windowNumber
        var widths: [QualityProfile: Int] = [.original: pixelWidth(view.image)]
        for from in QualityProfile.allCases {
            for to in QualityProfile.allCases {
                for profile in [from, to] {
                    let label = "\(from.rawValue) to \(to.rawValue), \(profile.rawValue)"
                    let before = view.image
                    library.profile = profile
                    assertKept(library, renderer, view, window, label)
                    XCTAssertTrue(view.image === before, "\(label): old picture stays")
                    let limit = expectedWidth(fixture, profile)
                    try await wait(label) { pixelWidth(view.image) == limit }
                    widths[profile] = limit
                }
            }
        }
        XCTAssertEqual(widths[.eco], 1280)
        XCTAssertEqual(library.playbackStatus, .playing(displayCount: 1))
        XCTAssertNil(library.message)
    }

    func testImageSmallerThanEveryLimitIsNotDecodedAgain() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.smallImage()))
        let renderer = try XCTUnwrap(library.renderers.first)
        let view = try XCTUnwrap(renderer.window.contentView as? NSImageView)
        try await wait("first decode") { view.image != nil }
        let image = view.image
        for profile in [QualityProfile.eco, .balanced, .original, .eco] {
            library.profile = profile
            try await settle()
            XCTAssertTrue(view.image === image, profile.rawValue)
            XCTAssertTrue(library.renderers.first === renderer)
        }
    }

    func testRapidImageChangesApplyOnlyTheLastChoice() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.image))
        let renderer = try XCTUnwrap(library.renderers.first)
        let view = try XCTUnwrap(renderer.window.contentView as? NSImageView)
        try await wait("first decode") { view.image != nil }
        let original = view.image

        // Back to the shown profile before the new picture is ready.
        library.profile = .eco
        library.profile = .original
        try await settle()
        XCTAssertTrue(view.image === original)

        for index in 0..<30 {
            library.profile = QualityProfile.allCases[index % 3]
        }
        library.profile = .eco
        var seen: Set<Int> = []
        for _ in 0..<80 {
            seen.insert(pixelWidth(view.image))
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(pixelWidth(view.image), 1280)
        XCTAssertTrue(seen.isSubset(of: [pixelWidth(original), 1280]), "\(seen)")
        XCTAssertTrue(library.renderers.first === renderer)
    }

    func testFailedImageDecodeKeepsThePictureAndPlayback() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.image))
        let renderer = try XCTUnwrap(library.renderers.first)
        let view = try XCTUnwrap(renderer.window.contentView as? NSImageView)
        try await wait("first decode") { view.image != nil }
        let image = view.image
        let data = try Data(contentsOf: fixture.image.url)
        try Data("broken".utf8).write(to: fixture.image.url)

        library.profile = .eco
        try await wait("failure") { library.message != nil }
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertTrue(renderer.window.isVisible)
        XCTAssertTrue(view.image === image)
        XCTAssertFalse(library.manuallyPaused)
        XCTAssertFalse(renderer.paused)

        // The next change tries again.
        try data.write(to: fixture.image.url)
        library.profile = .original
        library.profile = .eco
        try await wait("recovered") { pixelWidth(view.image) == 1280 }
    }

    func testPauseDuringAnImageDecodeKeepsThePictureUntilResume() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.image))
        let renderer = try XCTUnwrap(library.renderers.first)
        let view = try XCTUnwrap(renderer.window.contentView as? NSImageView)
        try await wait("first decode") { view.image != nil }
        let image = view.image

        library.profile = .eco
        library.manuallyPaused = true
        try await settle()
        XCTAssertTrue(view.image === image)
        library.systemSleep()
        library.systemWake()
        library.finishWakeTransition()
        try await settle()
        XCTAssertTrue(view.image === image)
        library.manuallyPaused = false
        try await wait("resumed") { pixelWidth(view.image) == 1280 }
        XCTAssertTrue(library.renderers.first === renderer)

        library.profile = .original
        library.stop()
        try await settle()
        XCTAssertTrue(renderer.stopped)
        XCTAssertNil(renderer.window.contentView)
    }

    func testOtherWallpaperDuringAnImageDecodeWins() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.image))
        let renderer = try XCTUnwrap(library.renderers.first)
        try await settle()
        library.profile = .eco
        try await accepted(library.apply(fixture.smallImage(), source: .automatic))
        try await settle()
        XCTAssertTrue(renderer.stopped)
        XCTAssertNil(renderer.window.contentView)
        let view = try XCTUnwrap(library.renderers.first?.window.contentView as? NSImageView)
        XCTAssertEqual(pixelWidth(view.image), 600)
    }

    func testGIFKeepsPlayerWindowPositionAndRemainingTime() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.gif()))
        let renderer = try XCTUnwrap(library.renderers.first)
        let gif = try XCTUnwrap(renderer.gif)
        let view = renderer.window.contentView
        let window = renderer.window.windowNumber
        try await wait("second frame") { gif.lastFrame == 1 }
        for from in QualityProfile.allCases {
            for to in QualityProfile.allCases {
                for profile in [from, to] {
                    let frame = gif.lastFrame
                    let end = gif.frameEnd
                    library.profile = profile
                    assertKept(library, renderer, view, window, profile.rawValue)
                    XCTAssertTrue(renderer.gif === gif)
                    XCTAssertEqual(gif.lastFrame, frame)
                    XCTAssertEqual(gif.frameEnd, end)
                    let width = expectedWidth(fixture, profile, 3000)
                    try await wait("new size") { pixelWidth(gif.view.image) == width }
                }
                try await Task.sleep(for: .milliseconds(30))
            }
        }
        // The animation never restarted and still advances.
        library.profile = .eco
        let end = gif.frameEnd
        try await wait("next frame") { gif.frameEnd > end }
        XCTAssertGreaterThan(gif.frameEnd, 0.4)
    }

    func testVideoKeepsPlayingDuringExportAndContinuesInTheSameWindow() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        let item = try await fixture.video()
        try await accepted(library.apply(item))
        let renderer = try XCTUnwrap(library.renderers.first)
        let view = try XCTUnwrap(renderer.window.contentView as? VideoView)
        let window = renderer.window.windowNumber
        try await wait("playing") { (renderer.player?.currentTime().seconds ?? 0) > 0.5 }
        for profile in [QualityProfile.eco, .balanced, .original, .eco, .original] {
            let player = try XCTUnwrap(renderer.player)
            let url = renderer.mediaURL
            let position = player.currentTime().seconds
            library.profile = profile
            assertKept(library, renderer, view, window, profile.rawValue)
            XCTAssertTrue(renderer.player === player)
            XCTAssertEqual(player.rate, 1, "the old file plays during preparation")
            try await wait(profile.rawValue) {
                renderer.mediaProfile == profile && renderer.mediaURL != url
            }
            let next = try XCTUnwrap(renderer.player)
            XCTAssertFalse(next === player)
            XCTAssertEqual(next.rate, 1)
            XCTAssertGreaterThanOrEqual(next.currentTime().seconds, position)
            XCTAssertEqual(player.items().count, 0, "the old player is released")
            XCTAssertEqual(view.layer?.sublayers?.count, 1)
            XCTAssertTrue(view.video.player === next)
        }
        XCTAssertNil(library.message)
    }

    func testRapidVideoChangesApplyOnlyTheLastChoice() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        library.profile = .original
        let item = try await fixture.video()
        try await accepted(library.apply(item))
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(renderer.player)

        // Back to the shown profile while the copy is being prepared.
        library.profile = .eco
        library.profile = .original
        try await Task.sleep(for: .seconds(2))
        XCTAssertTrue(renderer.player === player)
        XCTAssertEqual(renderer.mediaURL, item.url)
        XCTAssertEqual(player.rate, 1)

        for index in 0..<12 {
            library.profile = QualityProfile.allCases[index % 3]
            try await Task.sleep(for: .milliseconds(index % 4 == 0 ? 60 : 1))
        }
        library.profile = .balanced
        try await wait("balanced") { renderer.mediaProfile == .balanced }
        try await Task.sleep(for: .seconds(1))
        let balanced = try await VideoOptimizer(
            directory: fixture.store.root.appendingPathComponent("Video cache")
        ).preparedURL(for: item, profile: .balanced)
        XCTAssertEqual(renderer.mediaURL, balanced)
        XCTAssertEqual(renderer.player?.rate, 1)
        let view = try XCTUnwrap(renderer.window.contentView as? VideoView)
        XCTAssertEqual(view.layer?.sublayers?.count, 1)
        await library.stopAndDrainForMaintenance()
        XCTAssertEqual(fixture.partials(), [])
    }

    func testPauseStopApplyAndQuitDuringVideoPreparation() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        library.profile = .original
        let item = try await fixture.video()
        try await accepted(library.apply(item))
        var renderer = try XCTUnwrap(library.renderers.first)
        var player = try XCTUnwrap(renderer.player)

        // Pause, with a further reason on top.
        library.profile = .eco
        library.manuallyPaused = true
        library.systemSleep()
        try await Task.sleep(for: .seconds(2))
        XCTAssertTrue(renderer.player === player)
        XCTAssertEqual(player.rate, 0)
        XCTAssertEqual(renderer.mediaURL, item.url)
        library.profile = .balanced
        library.systemWake()
        library.finishWakeTransition()
        XCTAssertEqual(player.rate, 0)
        library.manuallyPaused = false
        try await wait("resumed") { renderer.mediaProfile == .balanced }
        XCTAssertEqual(renderer.player?.rate, 1)

        // Another wallpaper, applied automatically.
        library.profile = .eco
        try await accepted(library.apply(fixture.image, source: .automatic))
        try await Task.sleep(for: .seconds(2))
        XCTAssertTrue(renderer.stopped)
        XCTAssertNil(renderer.player)
        XCTAssertEqual(library.active?.id, fixture.image.id)
        XCTAssertEqual(library.renderers.count, 1)
        XCTAssertNil(library.renderers.first?.player)

        // Stop.
        library.profile = .original
        try await accepted(library.apply(item))
        renderer = try XCTUnwrap(library.renderers.first)
        library.profile = .eco
        library.stop()
        try await Task.sleep(for: .seconds(2))
        XCTAssertTrue(renderer.stopped)
        XCTAssertNil(renderer.player)
        XCTAssertTrue(library.renderers.isEmpty)

        // Quit.
        library.profile = .original
        try await accepted(library.apply(item))
        renderer = try XCTUnwrap(library.renderers.first)
        player = try XCTUnwrap(renderer.player)
        library.profile = .balanced
        await library.stopAndDrainForMaintenance()
        XCTAssertTrue(renderer.stopped)
        XCTAssertEqual(player.items().count, 0)
        XCTAssertEqual(fixture.partials(), [])
    }

    func testFailedExportKeepsTheRunningVideo() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        // A file where the cache folder belongs makes every export fail.
        try Data().write(to: fixture.store.root.appendingPathComponent("blocked"))
        let library = fixture.library(cache: "blocked")
        defer { library.stop() }
        library.profile = .original
        let item = try await fixture.video()
        try await accepted(library.apply(item))
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(renderer.player)
        library.profile = .eco
        try await wait("failure") { library.message != nil }
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertTrue(renderer.window.isVisible)
        XCTAssertTrue(renderer.player === player)
        XCTAssertEqual(player.rate, 1)
        XCTAssertFalse(library.manuallyPaused)
    }

    func testFailedOrSupersededHandoffLeavesNoSecondPlayer() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let item = try await fixture.video()
        let renderer = Renderer(
            wallpaper: item, screen: fixture.screen, profile: .original, onError: { _ in })
        defer { renderer.stop() }
        let player = try XCTUnwrap(renderer.player)
        let view = try XCTUnwrap(renderer.window.contentView as? VideoView)
        renderer.changeSettings(
            RendererSettings(profile: .eco, sceneFPS: 30, sceneRenderResolution: .hiDPI))
        let broken = try fixture.store.file("broken.mp4", bytes: Data("broken".utf8))
        do {
            try await renderer.replaceVideo(with: broken, for: .eco)
            XCTFail("A broken file must not be adopted")
        } catch {}
        XCTAssertTrue(renderer.player === player)
        XCTAssertEqual(player.rate, 1)
        XCTAssertEqual(view.layer?.sublayers?.count, 1)

        // A newer handoff takes over from one that has not finished.
        let copy = try await fixture.video(frames: 96, fps: 24)
        let other = try await fixture.video(frames: 120, fps: 24)
        let first = Task { try await renderer.replaceVideo(with: copy.url, for: .eco) }
        await Task.yield()
        try await renderer.replaceVideo(with: other.url, for: .eco)
        _ = await first.result
        XCTAssertEqual(renderer.mediaURL, other.url)
        XCTAssertEqual(renderer.player?.rate, 1)
        XCTAssertEqual(view.layer?.sublayers?.count, 1)
        XCTAssertTrue(view.video.player === renderer.player)
    }

    func testEveryRunningDisplayTakesTheNewVideoProfile() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library(screens: { [fixture.screen, fixture.screen] })
        defer { library.stop() }
        library.allDisplays = true
        library.profile = .original
        let item = try await fixture.video()
        try await accepted(library.apply(item))
        let renderers = library.renderers
        XCTAssertEqual(renderers.count, 2)
        library.profile = .eco
        try await wait("both") { renderers.allSatisfy { $0.mediaURL != item.url } }
        XCTAssertEqual(
            library.renderers.map(ObjectIdentifier.init), renderers.map(ObjectIdentifier.init))
        XCTAssertEqual(renderers[0].mediaURL, renderers[1].mediaURL)
        XCTAssertEqual(fixture.copies().count, 1)
    }

    private func assertKept(
        _ library: Library, _ renderer: Renderer, _ view: NSView?, _ window: Int, _ label: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertTrue(library.renderers.first === renderer, label, file: file, line: line)
        XCTAssertFalse(renderer.stopped, label, file: file, line: line)
        XCTAssertTrue(renderer.window.isVisible, label, file: file, line: line)
        XCTAssertEqual(renderer.window.windowNumber, window, label, file: file, line: line)
        XCTAssertTrue(renderer.window.contentView === view, label, file: file, line: line)
    }

    private func expectedWidth(_ fixture: Fixture, _ profile: QualityProfile, _ source: Int = 6000)
        -> Int
    {
        let screen = fixture.screen
        let points = max(screen.frame.width, screen.frame.height)
        return min(source, min(profile.maxDimension, Int(points * screen.backingScaleFactor)))
    }

    private func pixelWidth(_ image: NSImage?) -> Int {
        image?.cgImage(forProposedRect: nil, context: nil, hints: nil)?.width ?? 0
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(400)) }

    private func wait(
        _ label: String, file: StaticString = #filePath, line: UInt = #line,
        until condition: () -> Bool
    ) async throws {
        for _ in 0..<2000 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition(), label, file: file, line: line)
    }

    private func accepted(_ request: WallpaperApplyRequest) async throws {
        guard case .accepted = await request.outcome else {
            throw ImportFailure.message("Expected an accepted Apply request")
        }
    }
}
