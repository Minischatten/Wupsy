import AVFoundation
import AppKit
import ImageIO
import XCTest
import os

@testable import Wupsy

/// Quality and performance settings changed while playback is paused. The last
/// picture stays; the latest choice applies when playback may continue.
@MainActor final class PausedSettingsChangeTests: XCTestCase {
    func testFrameRateChangeWhilePausedKeepsTheSceneWindowAndPlayer() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        try await accepted(library.apply(fixture.animatedScene))
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
        library.manuallyPaused = true

        library.sceneFPS = 24

        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertFalse(renderer.stopped)
        XCTAssertTrue(renderer.window.isVisible)
        XCTAssertTrue(renderer.scene === player)
        XCTAssertEqual(fixture.store.defaults.integer(forKey: "sceneFPS"), 24)
    }

    func testImageProfileChangeWhilePausedKeepsTheWindowAndPicture() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        try await assertKept(fixture, fixture.image)
    }

    func testGIFProfileChangeWhilePausedKeepsTheWindowAndPicture() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        try await assertKept(fixture, fixture.gif())
    }

    func testVideoProfileChangeWhilePausedKeepsTheWindowAndPlayer() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        try await assertKept(fixture, try await fixture.video())
    }

    func testSceneSettingsCombineInAnyOrderAndApplyOnlyOnResume() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.animatedScene))
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
        let view = player.view
        let encoded = OSAllocatedUnfairLock(initialState: [(Double, Int)]())
        player.onFrameEncoded = { time, _, texture in
            let width = texture.width
            encoded.withLock { $0.append((time, width)) }
        }
        let steps: [[@MainActor (Library) -> Void]] = [
            [
                { $0.profile = .eco }, { $0.sceneFPS = 24 },
                { $0.sceneRenderResolution = .standard },
            ],
            [{ $0.sceneFPS = 30 }, { $0.profile = .balanced }, { $0.sceneFPS = 60 }],
            [
                { $0.sceneRenderResolution = .hiDPI }, { $0.profile = .original },
                { $0.sceneFPS = 24 },
            ],
            [{ $0.profile = .eco }, { $0.profile = .original }, { $0.sceneFPS = 60 }],
        ]
        for (index, changes) in steps.enumerated() {
            library.manuallyPaused = true
            try await settle()
            let before = (view.drawableSize, view.preferredFramesPerSecond, player.elapsed)
            let count = encoded.withLock { $0.count }
            let intermediates = ObjectIdentifier(player.rippleContext)
            for change in changes { change(library) }
            try await settle()
            XCTAssertEqual(encoded.withLock { $0.count }, count, "step \(index): submissions")
            XCTAssertEqual(view.drawableSize, before.0, "step \(index)")
            XCTAssertEqual(view.preferredFramesPerSecond, before.1, "step \(index)")
            XCTAssertEqual(player.elapsed, before.2, "step \(index)")
            XCTAssertEqual(ObjectIdentifier(player.rippleContext), intermediates)
            library.manuallyPaused = false
            try await settle()
            XCTAssertTrue(library.renderers.first === renderer)
            XCTAssertTrue(renderer.scene === player)
            XCTAssertTrue(player.view === view)
            XCTAssertNil(renderer.pendingSettings)
            let expected = library.sceneRenderResolution.drawableSize(
                bounds: view.bounds.size, backing: view.convertToBacking(view.bounds).size,
                maxDimension: library.profile.maxDimension)
            XCTAssertEqual(view.drawableSize, expected, "step \(index)")
            XCTAssertEqual(
                view.preferredFramesPerSecond,
                library.profile == .original
                    ? library.sceneFPS : min(library.sceneFPS, Int(library.profile.fps)),
                "step \(index)")
            let first = try XCTUnwrap(encoded.withLock { $0.dropFirst(count).first })
            XCTAssertEqual(first.0, before.2, "step \(index): position")
            XCTAssertEqual(first.1, Int(expected.width), "step \(index): first frame size")
        }

        // Away and back again leaves nothing to apply.
        library.manuallyPaused = true
        let intermediates = ObjectIdentifier(player.rippleContext)
        library.sceneFPS = 24
        library.profile = .eco
        library.sceneRenderResolution = .standard
        library.sceneRenderResolution = .hiDPI
        library.profile = .original
        library.sceneFPS = 60
        XCTAssertNil(renderer.pendingSettings)
        library.manuallyPaused = false
        XCTAssertEqual(ObjectIdentifier(player.rippleContext), intermediates)

        // A playing scene takes further changes in the same renderer.
        library.sceneRenderResolution = .standard
        library.sceneFPS = 30
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertFalse(renderer.stopped)
        XCTAssertEqual(view.preferredFramesPerSecond, 30)
    }

    func testImageAppliesTheLastProfileOnResumeAndKeepsItsPictureUntilDecoded() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.image))
        let renderer = try XCTUnwrap(library.renderers.first)
        let view = try XCTUnwrap(renderer.window.contentView as? NSImageView)
        try await wait("first decode") { view.image != nil }
        let original = try XCTUnwrap(view.image)
        let width = pixelWidth(original)
        XCTAssertGreaterThan(width, 1280)

        library.manuallyPaused = true
        library.systemSleep()
        library.profile = .balanced
        library.profile = .eco
        try await settle()
        XCTAssertTrue(view.image === original)
        library.systemWake()
        library.finishWakeTransition()
        XCTAssertEqual(library.pauseReason, .manual)
        XCTAssertEqual(renderer.pendingProfile, .eco)
        XCTAssertTrue(view.image === original)
        library.manuallyPaused = false
        XCTAssertTrue(view.image === original, "the old picture stays while decoding")
        try await wait("decode") { view.image !== original }
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertTrue(renderer.window.contentView === view)
        XCTAssertEqual(pixelWidth(view.image), 1280)
        XCTAssertEqual(renderer.profile, .eco)

        let eco = view.image
        library.manuallyPaused = true
        library.profile = .original
        library.profile = .eco
        XCTAssertNil(renderer.pendingSettings)
        library.manuallyPaused = false
        try await settle()
        XCTAssertTrue(view.image === eco)

        // A running change stays in the same renderer.
        library.profile = .original
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertFalse(renderer.stopped)
    }

    func testGIFKeepsFrameAndRemainingTimeAcrossAProfileChange() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        try await accepted(library.apply(fixture.gif()))
        let renderer = try XCTUnwrap(library.renderers.first)
        let gif = try XCTUnwrap(renderer.gif)
        try await wait("second frame") { gif.lastFrame == 1 }
        try await Task.sleep(for: .milliseconds(150))
        library.manuallyPaused = true
        let frame = gif.lastFrame
        let position = gif.position
        let end = gif.frameEnd
        let image = try XCTUnwrap(gif.view.image)
        let limit = gif.maxPixel

        library.profile = .balanced
        library.profile = .eco
        try await Task.sleep(for: .milliseconds(1100))
        XCTAssertTrue(gif.view.image === image)
        XCTAssertEqual(gif.maxPixel, limit)
        XCTAssertEqual(gif.lastFrame, frame)
        XCTAssertEqual(gif.position, position)

        library.manuallyPaused = false
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertTrue(renderer.gif === gif)
        XCTAssertEqual(gif.lastFrame, frame)
        XCTAssertEqual(gif.position, position)
        XCTAssertEqual(gif.frameEnd, end)
        XCTAssertEqual(gif.maxPixel, 1280)
        XCTAssertEqual(gif.minimumInterval, 1 / 24.0)
        XCTAssertTrue(gif.view.image === image, "the old picture stays while decoding")
        let remaining = end - position
        let began = ContinuousClock.now
        try await wait("new size") { pixelWidth(gif.view.image) == 1280 }
        XCTAssertEqual(gif.lastFrame, frame)
        try await wait("next frame") { gif.lastFrame != frame }
        let taken = (ContinuousClock.now - began) / .seconds(1)
        XCTAssertGreaterThan(taken, remaining - 0.05)
        XCTAssertLessThan(taken, remaining + 0.3)
        XCTAssertEqual(gif.lastFrame, frame + 1)

        library.manuallyPaused = true
        let kept = gif.view.image
        library.profile = .original
        library.profile = .eco
        XCTAssertNil(renderer.pendingSettings)
        library.manuallyPaused = false
        XCTAssertTrue(gif.view.image === kept)
        library.profile = .original
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertFalse(renderer.stopped)
    }

    func testVideoSwitchesItsCopyAfterResumeAtTheSamePosition() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        let item = try await fixture.video()
        try await accepted(library.apply(item))
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(renderer.player)
        let view = try XCTUnwrap(renderer.window.contentView as? VideoView)
        let layer = view.video
        try await wait("playback") { player.currentTime().seconds > 1 }

        library.manuallyPaused = true
        try await settle()
        let frozen = player.currentTime().seconds
        library.profile = .balanced
        library.profile = .eco
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertTrue(renderer.player === player)
        XCTAssertTrue(view.video === layer)
        XCTAssertEqual(player.rate, 0)
        XCTAssertEqual(player.currentTime().seconds, frozen)
        XCTAssertEqual(renderer.mediaURL, item.url)
        XCTAssertEqual(fixture.copies(), [], "no export during the pause")

        let began = ContinuousClock.now
        library.manuallyPaused = false
        XCTAssertTrue(renderer.player === player, "the old file continues first")
        XCTAssertEqual(player.rate, 1)
        try await wait("copy") { renderer.mediaURL != item.url }
        let next = try XCTUnwrap(renderer.player)
        let elapsed = (ContinuousClock.now - began) / .seconds(1)
        let position = next.currentTime().seconds
        XCTAssertFalse(next === player)
        XCTAssertGreaterThanOrEqual(position, frozen)
        XCTAssertLessThanOrEqual(position, frozen + elapsed + 0.1)
        XCTAssertGreaterThan(position, frozen + elapsed - 0.5)
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertTrue(renderer.window.contentView === view)
        XCTAssertTrue(view.video.player === next)
        XCTAssertTrue(view.video.isReadyForDisplay)
        XCTAssertNil(layer.player)
        XCTAssertNil(layer.superlayer)
        XCTAssertEqual(view.layer?.sublayers?.count, 1)
        XCTAssertTrue(library.usingOptimizedVideo)
        XCTAssertNil(library.message)
        try await wait("continues") { next.currentTime().seconds > position + 0.2 }

        // Back to the active profile: the same player and file stay.
        let url = renderer.mediaURL
        library.manuallyPaused = true
        library.profile = .original
        library.profile = .eco
        library.manuallyPaused = false
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(renderer.player === next)
        XCTAssertEqual(renderer.mediaURL, url)

        // Original needs no export.
        library.manuallyPaused = true
        library.profile = .original
        let held = next.currentTime().seconds
        library.manuallyPaused = false
        try await wait("original") { renderer.mediaURL == item.url }
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(renderer.player).currentTime().seconds, held)
        XCTAssertFalse(library.usingOptimizedVideo)

        library.profile = .eco
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertFalse(renderer.stopped, "a running change keeps the renderer")
    }

    func testVideoChangeIsDroppedByPauseAndStop() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        let item = try await fixture.video()
        try await accepted(library.apply(item))
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(renderer.player)
        let view = try XCTUnwrap(renderer.window.contentView as? VideoView)
        try await wait("playback") { player.currentTime().seconds > 0.3 }

        library.manuallyPaused = true
        library.profile = .eco
        library.manuallyPaused = false
        library.manuallyPaused = true
        try await settle()
        let frozen = player.currentTime()
        try await Task.sleep(for: .milliseconds(800))
        XCTAssertTrue(renderer.player === player)
        XCTAssertEqual(player.currentTime(), frozen)
        XCTAssertEqual(renderer.mediaURL, item.url)
        XCTAssertEqual(view.layer?.sublayers?.count, 1)
        library.manuallyPaused = false
        try await wait("copy") { renderer.mediaURL != item.url }

        library.manuallyPaused = true
        library.profile = .balanced
        library.manuallyPaused = false
        library.stop()
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(renderer.stopped)
        XCTAssertNil(renderer.player)
        XCTAssertTrue(library.renderers.isEmpty)

        try await accepted(library.apply(item))
        let fresh = try XCTUnwrap(library.renderers.first)
        XCTAssertEqual(fresh.profile, .balanced)
        XCTAssertEqual(fresh.mediaProfile, .balanced)
        XCTAssertNil(fresh.pendingSettings)

        // An automatic change during the pause takes nothing along.
        library.manuallyPaused = true
        library.profile = .eco
        let request = library.apply(fixture.image, source: .automatic)
        library.manuallyPaused = false
        try await accepted(request)
        XCTAssertTrue(fresh.stopped)
        let image = try XCTUnwrap(library.renderers.first)
        XCTAssertEqual(image.profile, .eco)
        XCTAssertNil(image.pendingSettings)
    }

    func testVideoDisplayAddedDuringThePauseFollowsAfterResume() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        var screens = [fixture.screen]
        let library = fixture.library(screens: { screens })
        defer { library.stop() }
        library.allDisplays = true
        library.profile = .original
        let item = try await fixture.video()
        try await accepted(library.apply(item))
        let renderer = try XCTUnwrap(library.renderers.first)
        library.screenSleep()
        library.manuallyPaused = true
        library.profile = .eco
        screens = [fixture.screen, fixture.screen]
        library.screenWake()
        library.displaysChanged()
        library.finishWakeTransition()
        XCTAssertEqual(library.renderers.count, 2)
        let added = library.renderers[1]
        XCTAssertEqual(added.mediaURL, item.url)
        XCTAssertEqual(added.mediaProfile, .original)
        XCTAssertEqual(added.profile, .eco)
        XCTAssertEqual(fixture.copies(), [])
        library.manuallyPaused = false
        try await wait("both") {
            library.renderers.allSatisfy { $0.mediaURL != item.url }
        }
        XCTAssertTrue(library.renderers[0] === renderer && library.renderers[1] === added)
        XCTAssertEqual(renderer.mediaURL, added.mediaURL)
        XCTAssertEqual(fixture.copies().count, 1)
    }

    func testVideoThatFitsBothProfilesKeepsItsPlayer() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let library = fixture.library()
        defer { library.stop() }
        library.profile = .original
        let item = try await fixture.video(frames: 96, fps: 12)
        try await accepted(library.apply(item))
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(renderer.player)
        library.manuallyPaused = true
        library.profile = .eco
        library.manuallyPaused = false
        try await wait("checked") { renderer.mediaProfile == .eco }
        XCTAssertTrue(renderer.player === player)
        XCTAssertEqual(renderer.mediaURL, item.url)
        XCTAssertEqual(fixture.copies(), [])
    }

    func testUnusableVideoCopyKeepsTheCurrentFilePlaying() async throws {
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
        library.manuallyPaused = true
        library.profile = .eco
        library.manuallyPaused = false
        try await wait("failure") { library.message != nil }
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertTrue(renderer.player === player)
        XCTAssertEqual(renderer.mediaURL, item.url)
        XCTAssertFalse(renderer.needsVideoCopy)
        XCTAssertEqual(player.rate, 1)
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(300)) }

    private func wait(
        _ label: String, file: StaticString = #filePath, line: UInt = #line,
        until condition: () -> Bool
    ) async throws {
        for _ in 0..<1500 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition(), label, file: file, line: line)
    }

    private func pixelWidth(_ image: NSImage?) -> Int {
        image?.cgImage(forProposedRect: nil, context: nil, hints: nil)?.width ?? 0
    }

    private func assertKept(
        _ fixture: Fixture, _ item: Wallpaper, file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        let library = fixture.library()
        defer { library.stop() }
        try await accepted(library.apply(item))
        let renderer = try XCTUnwrap(library.renderers.first)
        try await Task.sleep(for: .milliseconds(300))
        library.manuallyPaused = true
        let view = renderer.window.contentView
        let player = renderer.player
        let gif = renderer.gif

        library.profile = .eco

        XCTAssertTrue(library.renderers.first === renderer, file: file, line: line)
        XCTAssertFalse(renderer.stopped, file: file, line: line)
        XCTAssertTrue(renderer.window.isVisible, file: file, line: line)
        XCTAssertNotNil(view, file: file, line: line)
        XCTAssertTrue(renderer.window.contentView === view, file: file, line: line)
        XCTAssertTrue(renderer.player === player, file: file, line: line)
        XCTAssertTrue(renderer.gif === gif, file: file, line: line)
        XCTAssertEqual(library.playbackStatus, .paused(.manual), file: file, line: line)
    }

    private func accepted(_ request: WallpaperApplyRequest) async throws {
        guard case .accepted = await request.outcome else {
            throw ImportFailure.message("Expected an accepted Apply request")
        }
    }

    @MainActor struct Fixture {
        let store = LibraryBackupTests()
        let scenes = WSSNativeSceneTests()
        let screen: NSScreen
        let image: Wallpaper
        let animatedScene: Wallpaper
        let staticScene: Wallpaper

        init() throws {
            guard let display = NSScreen.main else { throw XCTSkip("Desktop display required") }
            screen = display
            try store.setUpWithError()
            try scenes.setUpWithError()
            store.defaults.set(false, forKey: "conserve")
            store.defaults.set(false, forKey: "pauseOnBattery")
            store.defaults.set(60, forKey: "sceneFPS")
            image = try WallpaperImporter.resolve(
                store.file("a.png", bytes: Self.picture(width: 6000, height: 40)))
            animatedScene = try WallpaperImporter.resolve(
                scenes.fixture(scenes.document(clouds: true), name: "Animated"))
            staticScene = try WallpaperImporter.resolve(scenes.fixture(name: "Static"))
            try store.save([image, animatedScene, staticScene])
        }

        static func picture(width: Int, height: Int) throws -> Data {
            try WSSNativeSceneTests().png(
                [UInt8](repeating: 200, count: width * height * 4), width: width, height: height)
        }

        /// Three frames, wider than the Eco limit, with distinct delays.
        func gif() throws -> Wallpaper {
            let url = try store.file("frames.gif", bytes: Data())
            let destination = try XCTUnwrap(
                CGImageDestinationCreateWithURL(
                    url as CFURL, "com.compuserve.gif" as CFString, 3, nil))
            for (color, delay) in [(NSColor.red, 0.4), (.green, 0.9), (.blue, 0.6)] {
                let context = try XCTUnwrap(
                    CGContext(
                        data: nil, width: 3000, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.setFillColor(color.cgColor)
                context.fill(CGRect(x: 0, y: 0, width: 3000, height: 40))
                CGImageDestinationAddImage(
                    destination, try XCTUnwrap(context.makeImage()),
                    [
                        kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]
                    ] as CFDictionary)
            }
            XCTAssertTrue(CGImageDestinationFinalize(destination))
            return try WallpaperImporter.resolve(url)
        }

        /// Ten seconds at 48 FPS, so that Eco and Balanced need their own copies.
        func video(frames: Int = 480, fps: Int32 = 48) async throws -> Wallpaper {
            let url = store.root.appendingPathComponent(UUID().uuidString + ".mp4")
            let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
            let input = AVAssetWriterInput(
                mediaType: .video,
                outputSettings: [
                    AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64,
                    AVVideoHeightKey: 64,
                ])
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: input,
                sourcePixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
                    kCVPixelBufferWidthKey as String: 64, kCVPixelBufferHeightKey as String: 64,
                ])
            writer.add(input)
            XCTAssertTrue(writer.startWriting())
            writer.startSession(atSourceTime: .zero)
            var buffer: CVPixelBuffer?
            XCTAssertEqual(
                CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32ARGB, nil, &buffer),
                kCVReturnSuccess)
            let pixels = try XCTUnwrap(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            memset(
                try XCTUnwrap(CVPixelBufferGetBaseAddress(pixels)), 180,
                CVPixelBufferGetDataSize(pixels))
            CVPixelBufferUnlockBaseAddress(pixels, [])
            for index in 0..<frames {
                for _ in 0..<400 where !input.isReadyForMoreMediaData {
                    try await Task.sleep(for: .milliseconds(5))
                }
                XCTAssertTrue(
                    adaptor.append(
                        pixels, withPresentationTime: CMTime(value: Int64(index), timescale: fps)))
            }
            writer.endSession(atSourceTime: CMTime(value: Int64(frames), timescale: fps))
            input.markAsFinished()
            await writer.finishWriting()
            XCTAssertEqual(writer.status, .completed)
            return Wallpaper(title: "Video", path: url.path, root: store.root.path, kind: .video)
        }

        func smallImage() throws -> Wallpaper {
            let url = try store.file("small.png", bytes: Self.picture(width: 600, height: 40))
            return try WallpaperImporter.resolve(url)
        }

        func partials() -> [String] {
            let directory = store.root.appendingPathComponent("Video cache")
            return ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
                .filter { $0.contains(".partial.") || $0.hasSuffix(".exporting") }
        }

        func copies() -> [String] {
            let directory = store.root.appendingPathComponent("Video cache")
            return ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
                .filter { $0.hasSuffix(".mp4") && !$0.contains(".partial.") }
        }

        func library(screens: (() -> [NSScreen])? = nil, cache: String = "Video cache") -> Library {
            let directory = store.root.appendingPathComponent(cache)
            return Library(
                maintenance: MaintenanceCoordinator(), storage: store.storage,
                defaults: store.defaults, restoreOnLaunch: false,
                targetScreens: screens ?? { [screen] },
                makeVideoOptimizer: { VideoOptimizer(directory: directory) })
        }

        func cleanUp() {
            try? scenes.tearDownWithError()
            try? store.tearDownWithError()
        }
    }
}
