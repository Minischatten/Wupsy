import MetalKit
import XCTest

@testable import Wupsy

@MainActor final class RendererReadinessTests: XCTestCase {
    func testImageReadinessRequiresInstalledImageAndFiresOnce() async throws {
        let fixture = try imageFixture()
        defer { try? fixture.helper.tearDownWithError() }
        let ready = expectation(description: "Image installed")
        var results: [RendererReadiness] = []
        let renderer = Renderer(
            maintenance: MaintenanceCoordinator(), wallpaper: fixture.item, screen: fixture.screen,
            initiallyPaused: true,
            onReadiness: {
                results.append($0)
                ready.fulfill()
            }, onError: { XCTFail($0) })
        defer { renderer.stop() }
        renderer.deferPresentation()
        renderer.setPaused(false)
        XCTAssertNil((renderer.window.contentView as? NSImageView)?.image)
        XCTAssertTrue(results.isEmpty)
        await fulfillment(of: [ready], timeout: 3)
        XCTAssertNotNil((renderer.window.contentView as? NSImageView)?.image)
        XCTAssertFalse(renderer.window.isVisible)
        await renderer.stopAndDrainForMaintenance()
        XCTAssertEqual(results, [.ready])
        XCTAssertFalse(renderer.hasLiveResources)
    }

    func testImageRefusedByHeaderCheckIsTerminal() async throws {
        let fixture = try imageFixture()
        defer { try? fixture.helper.tearDownWithError() }
        try Data("invalid image".utf8).write(to: fixture.item.url)
        XCTAssertEqual(MediaResourceCheck.rejection(fixture.item.url), .undecodable)
        try await assertImageFailure(fixture, .media(.undecodable))
    }

    func testImageDecodeFailureIsTerminal() async throws {
        let fixture = try imageFixture()
        defer { try? fixture.helper.tearDownWithError() }
        try undecodablePictureData().write(to: fixture.item.url)
        await assertFailsOnlyInDecoder(fixture.item.url)
        try await assertImageFailure(fixture, .imageDecode)
    }

    func testCancelledImageInitializationIsTerminal() async throws {
        try await assertCancelledImage(decodeFinishesFirst: false)
    }

    // The main actor stays blocked while the decoder works, so its result is
    // delivered only after the cancellation.
    func testImageResultArrivingAfterCancellationIsIgnored() async throws {
        try await assertCancelledImage(decodeFinishesFirst: true)
    }

    func testImageTransitionPreparationKeepsBothFailureReasons() async throws {
        let fixture = try imageFixture()
        defer { try? fixture.helper.tearDownWithError() }
        for refused in [true, false] {
            try (refused ? Data("invalid image".utf8) : undecodablePictureData())
                .write(to: fixture.item.url)
            if !refused { await assertFailsOnlyInDecoder(fixture.item.url) }
            let renderer = Renderer(
                maintenance: MaintenanceCoordinator(), wallpaper: fixture.item,
                screen: fixture.screen, initiallyPaused: true, onError: { XCTFail($0) })
            defer { renderer.stop() }
            do {
                try await renderer.prepareTransition()
                XCTFail("A transition was prepared without a picture")
            } catch {
                if refused {
                    XCTAssertEqual(error as? MediaResourceError, .undecodable)
                } else {
                    XCTAssertEqual(error as? RuntimeDiagnostic, .imageDecode)
                }
            }
            XCTAssertFalse(renderer.hasLiveResources)
        }
    }

    private func assertImageFailure(
        _ fixture: (helper: WSSNativeSceneTests, item: Wallpaper, screen: NSScreen),
        _ expected: RuntimeDiagnostic, file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        let finished = expectation(description: "Image attempt failed")
        var results: [RendererReadiness] = []
        var diagnostics: [RuntimeDiagnostic] = []
        let renderer = Renderer(
            maintenance: MaintenanceCoordinator(), wallpaper: fixture.item,
            screen: fixture.screen, initiallyPaused: true,
            onDiagnostic: { diagnostics.append($0) },
            onReadiness: {
                results.append($0)
                finished.fulfill()
            }, onError: { XCTFail($0) })
        defer { renderer.stop() }
        renderer.deferPresentation()
        renderer.setPaused(false)
        await fulfillment(of: [finished], timeout: 3)
        XCTAssertNil(
            (renderer.window.contentView as? NSImageView)?.image, file: file, line: line)
        XCTAssertFalse(renderer.takesSettingsWhilePlaying, file: file, line: line)
        await renderer.stopAndDrainForMaintenance()
        XCTAssertEqual(results, [.failed(expected)], file: file, line: line)
        XCTAssertEqual(diagnostics, [expected], file: file, line: line)
        XCTAssertFalse(renderer.hasLiveResources, file: file, line: line)
    }

    /// Cancels a valid and a broken picture. The renderer is only paused, not
    /// stopped, while a late result could arrive, so its callbacks still exist.
    private func assertCancelledImage(decodeFinishesFirst: Bool) async throws {
        let fixture = try imageFixture()
        defer { try? fixture.helper.tearDownWithError() }
        for broken in [false, true] {
            if broken { try undecodablePictureData().write(to: fixture.item.url) }
            var results: [RendererReadiness] = []
            var diagnostics: [RuntimeDiagnostic] = []
            let renderer = Renderer(
                maintenance: MaintenanceCoordinator(), wallpaper: fixture.item,
                screen: fixture.screen, initiallyPaused: true,
                onDiagnostic: { diagnostics.append($0) },
                onReadiness: { results.append($0) }, onError: { XCTFail($0) })
            defer { renderer.stop() }
            renderer.deferPresentation()
            // Reading the picture changes this old access date: proof that decoding began.
            let old = Date(timeIntervalSince1970: 1_000_000_000)
            try setAccessDate(old, of: fixture.item.url)
            XCTAssertEqual(try accessDate(of: fixture.item.url), old)
            renderer.setPaused(false)
            let view = try XCTUnwrap(renderer.window.contentView as? NSImageView)
            var decoding: Task<Void, Never>?
            if decodeFinishesFirst {
                decoding = try XCTUnwrap(
                    Mirror(reflecting: renderer).children.first { $0.label == "imageTask" }?.value
                        as? Task<Void, Never>)
                // The decoding task already waits for the main thread, so this runs after its
                // start. A result can only queue up behind it, and the cancellation is in here.
                await withCheckedContinuation { finished in
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            let limit = ContinuousClock.now + .seconds(3)
                            while (try? self.accessDate(of: fixture.item.url)) == old,
                                ContinuousClock.now < limit
                            { usleep(1000) }
                            XCTAssertNotEqual(
                                try? self.accessDate(of: fixture.item.url), old,
                                "decoding did not begin")
                            usleep(300_000)
                            XCTAssertTrue(results.isEmpty)
                            renderer.setPaused(true)
                        }
                        finished.resume()
                    }
                }
            } else {
                renderer.setPaused(true)
            }
            XCTAssertEqual(results, [.cancelled])
            XCTAssertFalse(renderer.hasLiveResources)
            // The decoder is serial: this returns after the cancelled request.
            _ = await ImageLoader.shared.image(fixture.item.url, maxPixel: 16)
            // The late result has been handled when its task ends.
            await decoding?.value
            try await Task.sleep(for: .milliseconds(100))
            XCTAssertNil(view.image)
            XCTAssertEqual(results, [.cancelled])
            XCTAssertTrue(diagnostics.isEmpty)
            XCTAssertFalse(renderer.hasLiveResources)
            await renderer.stopAndDrainForMaintenance()
            XCTAssertEqual(results, [.cancelled])
        }
    }

    private func accessDate(of url: URL) throws -> Date {
        var info = stat()
        guard stat(url.path, &info) == 0 else { throw POSIXError(.EIO) }
        return Date(timeIntervalSince1970: TimeInterval(info.st_atimespec.tv_sec))
    }

    private func setAccessDate(_ date: Date, of url: URL) throws {
        let times = [
            timespec(tv_sec: Int(date.timeIntervalSince1970), tv_nsec: 0),
            timespec(tv_sec: 0, tv_nsec: Int(UTIME_OMIT)),
        ]
        guard utimensat(AT_FDCWD, url.path, times, 0) == 0 else { throw POSIXError(.EIO) }
    }

    func testScenePreparationFailureIsTerminal() async throws {
        let fixture = try imageFixture()
        defer { try? fixture.helper.tearDownWithError() }
        let folder = try fixture.helper.fixture()
        let item = try WallpaperImporter.resolve(folder)
        try FileManager.default.removeItem(at: item.url)
        let failed = expectation(description: "Missing scene fails preparation")
        var results: [RendererReadiness] = []
        let renderer = Renderer(
            maintenance: MaintenanceCoordinator(), wallpaper: item, screen: fixture.screen,
            initiallyPaused: true,
            onReadiness: {
                results.append($0)
                failed.fulfill()
            }, onError: { _ in })
        defer { renderer.stop() }
        renderer.deferPresentation()
        renderer.setPaused(false)
        await fulfillment(of: [failed], timeout: 3)
        await renderer.stopAndDrainForMaintenance()
        XCTAssertEqual(results.count, 1)
        guard case .failed = results.first else { return XCTFail("Expected preparation failure") }
        XCTAssertFalse(renderer.hasLiveResources)
    }

    func testSceneEncodingFailureDoesNotReportPresentation() async throws {
        let fixture = try imageFixture()
        defer { try? fixture.helper.tearDownWithError() }
        let item = try WallpaperImporter.resolve(fixture.helper.fixture())
        let prepared = try await ScenePlayback.prepare(for: item)
        let window = DesktopWindow(
            contentRect: NSRect(x: 80, y: 80, width: 240, height: 160),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = .floating
        let failed = expectation(description: "Invalid playback time rejected while encoding")
        let player = prepared.makePlayer(
            size: window.frame.size, scale: 1, maxDimension: 240, fps: 30,
            resolution: .standard, offset: -.infinity,
            onFirstFramePresented: { XCTFail("An invalid frame was reported as presented") },
            onError: { _ in failed.fulfill() })
        defer {
            player.stop()
            window.close()
        }
        window.contentView = player.view
        window.orderFrontRegardless()
        player.play()
        for _ in 0..<100 {
            if player.view.delegate == nil { break }
            player.view.draw()
            try await Task.sleep(for: .milliseconds(20))
        }
        await fulfillment(of: [failed], timeout: 3)
        XCTAssertNil(player.view.delegate)
    }

    func testSceneGPUCompletionAndZeroTimeLeaveReadinessPending() async throws {
        let fixture = try imageFixture()
        defer { try? fixture.helper.tearDownWithError() }
        let item = try WallpaperImporter.resolve(fixture.helper.fixture())
        let prepared = try await ScenePlayback.prepare(for: item)
        var results: [RendererReadiness] = []
        let renderer = makeDetachedSceneRenderer(item, prepared, screen: fixture.screen) {
            results.append($0)
        }
        defer { renderer.stop() }
        let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
        XCTAssertFalse(renderer.window.isVisible)
        let resources = player.resources
        let target = try WSSRippleChainTests().target(resources.device)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        let command = try XCTUnwrap(resources.queue.makeCommandBuffer())
        try resources.encode(
            command: command, descriptor: pass, size: CGSize(width: 64, height: 64), time: 0,
            rippleContext: player.rippleContext)
        let metrics = try XCTUnwrap(player.startMeasuring())
        let completed = expectation(description: "Offscreen WSS completed")
        command.addCompletedHandler(
            player.frameCompletionHandler(retryTransitionFrame: false) { completed.fulfill() })
        command.commit()
        await fulfillment(of: [completed], timeout: 3)
        XCTAssertEqual(command.status, .completed)
        XCTAssertEqual(metrics.snapshot().frames, 1)
        XCTAssertTrue(results.isEmpty)
        XCTAssertNil(player.receivePresentation(at: 0))
        XCTAssertTrue(results.isEmpty)
        let presentation = try XCTUnwrap(player.receivePresentation(at: 1))
        let duplicate = try XCTUnwrap(player.receivePresentation(at: 2))
        await presentation.value
        await duplicate.value
        XCTAssertEqual(results, [.ready])
        await renderer.stopAndDrainForMaintenance()
        XCTAssertEqual(results, [.ready])
    }

    func testStoppedSceneIgnoresQueuedAndLatePresentationsAfterReplacement() async throws {
        let fixture = try imageFixture()
        defer { try? fixture.helper.tearDownWithError() }
        let first = try WallpaperImporter.resolve(fixture.helper.fixture(name: "First"))
        let next = try WallpaperImporter.resolve(fixture.helper.fixture(name: "Next"))
        let firstPrepared = try await ScenePlayback.prepare(for: first)
        let nextPrepared = try await ScenePlayback.prepare(for: next)
        var firstResults: [RendererReadiness] = []
        let firstRenderer = makeDetachedSceneRenderer(first, firstPrepared, screen: fixture.screen)
        {
            firstResults.append($0)
        }
        defer { firstRenderer.stop() }
        let stopped = try XCTUnwrap(firstRenderer.scene as? WSSStaticPlayer)
        let queued = try XCTUnwrap(stopped.receivePresentation(at: 1))
        firstRenderer.stop()
        XCTAssertEqual(firstResults, [.cancelled])

        var nextResults: [RendererReadiness] = []
        let nextRenderer = makeDetachedSceneRenderer(next, nextPrepared, screen: fixture.screen) {
            nextResults.append($0)
        }
        defer { nextRenderer.stop() }
        let current = try XCTUnwrap(nextRenderer.scene as? WSSStaticPlayer)
        XCTAssertFalse(stopped === current)
        let late = try XCTUnwrap(stopped.receivePresentation(at: 2))
        await queued.value
        await late.value
        XCTAssertEqual(firstResults, [.cancelled])
        XCTAssertTrue(nextResults.isEmpty)
        let presentation = try XCTUnwrap(current.receivePresentation(at: 3))
        await presentation.value
        XCTAssertEqual(nextResults, [.ready])

        var maintenanceResults: [RendererReadiness] = []
        let maintenanceRenderer = makeDetachedSceneRenderer(
            next, nextPrepared, screen: fixture.screen
        ) { maintenanceResults.append($0) }
        defer { maintenanceRenderer.stop() }
        let maintenancePlayer = try XCTUnwrap(maintenanceRenderer.scene as? WSSStaticPlayer)
        await maintenanceRenderer.stopAndDrainForMaintenance()
        let afterMaintenance = try XCTUnwrap(maintenancePlayer.receivePresentation(at: 4))
        await afterMaintenance.value
        XCTAssertEqual(maintenanceResults, [.cancelled])
        XCTAssertFalse(maintenanceRenderer.hasLiveResources)
    }

    private func makeDetachedSceneRenderer(
        _ item: Wallpaper, _ scene: PreparedScenePlayback, screen: NSScreen,
        onReadiness: @escaping (RendererReadiness) -> Void
    ) -> Renderer {
        let renderer = Renderer(
            maintenance: MaintenanceCoordinator(), wallpaper: item, screen: screen,
            initiallyPaused: true, scenePlayback: scene, sceneRenderResolution: .standard,
            onReadiness: onReadiness, onError: { XCTFail($0) })
        renderer.deferPresentation()
        renderer.setPaused(false)
        return renderer
    }

    func testScenePresentationWithDesktopWindowCover() async throws {
        try await checkScenePresentationWithDesktopWindowCover(rotationOnly: false)
    }

    func testRotationPresentationWithDesktopWindowCover() async throws {
        try await checkScenePresentationWithDesktopWindowCover(rotationOnly: true)
    }

    /// The order that made the cover test fail at times: the scene is confirmed before it
    /// is covered, and the frame for its new size is drawn while macOS confirms nothing.
    func testFrameDrawnUnderACoverIsShownAndTheNextOneIsConfirmed() async throws {
        try XCTSkipUnless(PresentationWindows.isRequired, "Needs confirmed presentation")
        let fixture = try imageFixture()
        defer { try? fixture.helper.tearDownWithError() }
        let folder = try fixture.helper.fixture(fixture.helper.document(clouds: false))
        let item = try WallpaperImporter.resolve(folder)
        let prepared = try await ScenePlayback.prepare(for: item)
        let cover = Renderer(
            maintenance: MaintenanceCoordinator(), wallpaper: fixture.item, screen: fixture.screen,
            onError: { XCTFail($0) })
        defer { cover.stop() }
        var results: [RendererReadiness] = []
        let renderer = Renderer(
            maintenance: MaintenanceCoordinator(), wallpaper: item, screen: fixture.screen,
            initiallyPaused: true, scenePlayback: prepared, sceneRenderResolution: .standard,
            onReadiness: { results.append($0) }, onError: { XCTFail($0) })
        defer { renderer.stop() }
        renderer.deferPresentation()
        renderer.setPaused(false)
        let player = try XCTUnwrap(renderer.scene as? WSSStaticPlayer)
        XCTAssertNotNil(player.startMeasuring())
        var drawsNewSize = false
        player.onFrameEncoded = { _, command, texture in
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor =
                drawsNewSize ? MTLClearColorMake(0, 1, 0, 1) : MTLClearColorMake(1, 0, 0, 1)
            command.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        }
        let area = fixture.screen.visibleFrame
        let frame = NSRect(x: area.midX, y: area.midY, width: 400, height: 300)
        let windows = PresentationWindows()
        defer { windows.restore() }
        for window in [cover.window, renderer.window] {
            window.setFrame(frame, display: true)
            windows.raise(window)
        }
        await windows.establish(renderer.window, "scene before the cover")
        await windows.require(
            "Scene did not become ready before the cover", observer: PresentationObserver(player),
            attempts: 150, interval: .milliseconds(20)
        ) {
            if results.isEmpty { player.view.draw() }
            return !results.isEmpty
        }

        renderer.window.order(.below, relativeTo: cover.window.windowNumber)
        for _ in 0..<100 where renderer.window.occlusionState.contains(.visible) {
            PresentationWindows.processEvents()
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertFalse(renderer.window.occlusionState.contains(.visible))
        drawsNewSize = true
        let small = NSRect(x: frame.minX + 50, y: frame.minY + 50, width: 240, height: 160)
        renderer.window.setFrame(small, display: true)
        try await Task.sleep(for: .milliseconds(300))
        let covered = try XCTUnwrap(player.performanceSnapshot()?.frameWindow)
        XCTAssertEqual(covered.submissions, 1)
        XCTAssertEqual(covered.confirmedPresentations, 0)

        cover.stop()
        await windows.establish(renderer.window, "scene after the cover")
        let color = try await restoredWindowColor(renderer.window)
        XCTAssertGreaterThan(color.y, color.x + 50, "The window shows the frame of the old size")
        let uncovered = try XCTUnwrap(player.performanceSnapshot()?.frameWindow)
        XCTAssertEqual(uncovered.submissions, 0, "Uncovering alone needs no new frame")

        renderer.window.setContentSize(NSSize(width: 280, height: 200))
        try await Task.sleep(for: .milliseconds(300))
        let visible = try XCTUnwrap(player.performanceSnapshot()?.frameWindow)
        XCTAssertGreaterThan(visible.confirmedPresentations, 0, "Visible WSS presentation")
        XCTAssertEqual(results, [.ready])
    }

    private func checkScenePresentationWithDesktopWindowCover(rotationOnly: Bool) async throws {
        _ = NSApplication.shared
        guard let screen = NSScreen.main else {
            return XCTFail("WUPSY_METAL_PROBE result=failed attempts=0 reason=no usable display")
        }
        let strict = ProcessInfo.processInfo.environment["WUPSY_REQUIRE_METAL_PRESENTATION"] == "1"
        switch await MetalPresentationProbe.run(on: screen) {
        case .confirmed:
            print("WUPSY_METAL_PROBE result=confirmed strict=\(strict) running cover test")
        case .notConfirmed:
            let reason =
                "WUPSY_METAL_PROBE result=notConfirmed strict=\(strict) "
                + "after 3 successful GPU completions, 2 zero timestamps before close, "
                + "and 1 zero timestamp during window close; no on-screen presentation confirmed"
            print(reason)
            if strict { return XCTFail(reason) }
            throw XCTSkip(reason)
        case .failed(let reason):
            return XCTFail("WUPSY_METAL_PROBE result=failed strict=\(strict) reason=\(reason)")
        }
        let fixture = try imageFixture(screen: screen)
        defer { try? fixture.helper.tearDownWithError() }
        for animated in (rotationOnly ? [true] : [false, true]) {
            var document = fixture.helper.document(clouds: animated && !rotationOnly)
            if rotationOnly {
                var layers = try XCTUnwrap(document["layers"] as? [[String: Any]])
                layers[0]["animation"] = try JSONSerialization.jsonObject(
                    with: JSONEncoder().encode(WSSImageRotation()))
                document["layers"] = layers
            }
            let folder = try fixture.helper.fixture(document)
            let item = try WallpaperImporter.resolve(folder)
            let prepared = try await ScenePlayback.prepare(for: item)
            let cover = Renderer(
                maintenance: MaintenanceCoordinator(), wallpaper: fixture.item, screen: screen,
                onError: { XCTFail($0) })
            defer { cover.stop() }
            var results: [RendererReadiness] = []
            let renderer = Renderer(
                maintenance: MaintenanceCoordinator(), wallpaper: item, screen: screen,
                initiallyPaused: true, scenePlayback: prepared, sceneRenderResolution: .standard,
                onReadiness: { results.append($0) }, onError: { XCTFail($0) })
            defer { renderer.stop() }
            renderer.deferPresentation()
            renderer.setPaused(false)
            let player = try XCTUnwrap(renderer.scene)
            let metrics = try XCTUnwrap(player.startMeasuring())
            XCTAssertTrue(results.isEmpty)
            renderer.window.order(.below, relativeTo: cover.window.windowNumber)
            XCTAssertTrue(renderer.window.isVisible)
            XCTAssertTrue(cover.window.isVisible)
            XCTAssertEqual(renderer.window.frame, cover.window.frame)
            // Bound the observation without treating GPU work as presentation.
            for _ in 0..<50 where results.isEmpty {
                try await Task.sleep(for: .milliseconds(20))
            }
            print(
                "Covered desktop WSS animated=\(animated), GPU frames=\(metrics.snapshot().frames), readiness=\(results)"
            )
            cover.stop()
            // A desktop-level window can remain covered by other apps on the test host.
            // Move the same view to a small, unobscured window for the positive control.
            renderer.window.level = .floating
            renderer.window.setFrame(
                NSRect(
                    x: screen.visibleFrame.midX, y: screen.visibleFrame.midY,
                    width: 240, height: 160),
                display: true)
            renderer.window.orderFrontRegardless()
            let windows = PresentationWindows()
            await windows.establish(renderer.window, "visible WSS, animated=\(animated)")
            await windows.require(
                "Visible WSS did not become ready, animated=\(animated)",
                observer: PresentationObserver(try XCTUnwrap(player as? WSSStaticPlayer)),
                attempts: 150, interval: .milliseconds(20)
            ) {
                if results.isEmpty, !animated { player.view.draw() }
                return !results.isEmpty
            }
            XCTAssertEqual(results, [.ready], "Visible WSS, animated=\(animated)")
            // The frame for the size above may be drawn before macOS lists the window as
            // visible. It is shown but never confirmed, and a scene that was ready before
            // draws no other one. Measure what the scene draws for a new size from here on.
            renderer.window.setContentSize(NSSize(width: 280, height: 200))
            // Give both Metal handlers time to report before closing the measurement window.
            try await Task.sleep(for: .seconds(1))
            let frameWindow = try XCTUnwrap(player.performanceSnapshot()?.frameWindow)
            XCTAssertGreaterThan(frameWindow.confirmedPresentations, 0, "Visible WSS presentation")
            let presentedRate = try XCTUnwrap(frameWindow.presentedFPS)
            print(
                "Visible WSS animated=\(animated), target FPS=\(player.view.preferredFramesPerSecond), "
                    + "presented FPS=\(presentedRate), confirmations=\(frameWindow.confirmedPresentations), "
                    + "GPU completions/s=\(frameWindow.gpuCompletionsPerSecond), "
                    + "CPU encoding ms=\(String(describing: frameWindow.averageCPUMilliseconds)) "
                    + "(n=\(frameWindow.cpuSamples)), "
                    + "GPU ms=\(String(describing: frameWindow.averageGPUMilliseconds)) "
                    + "(n=\(frameWindow.gpu.gpuSamples))"
            )
            if rotationOnly {
                let native = try XCTUnwrap(player as? WSSStaticPlayer)
                let resources = native.resources
                for profile in QualityProfile.allCases {
                    for resolution in SceneRenderResolution.allCases {
                        renderer.changeSettings(
                            .init(profile: profile, sceneFPS: 60, sceneRenderResolution: resolution)
                        )
                        XCTAssertTrue(renderer.scene === native)
                        XCTAssertTrue(native.resources === resources)
                        XCTAssertEqual(native.resolution, resolution)
                        XCTAssertEqual(
                            native.view.preferredFramesPerSecond,
                            profile == .original ? 60 : min(60, Int(profile.fps)))
                        XCTAssertFalse(native.view.isPaused)
                    }
                }
            }
            await renderer.stopAndDrainForMaintenance()
            XCTAssertEqual(results, [.ready])
            XCTAssertNil(player.view.delegate)
            XCTAssertFalse(renderer.hasLiveResources)
        }
    }

    private func imageFixture(screen providedScreen: NSScreen? = nil) throws -> (
        helper: WSSNativeSceneTests, item: Wallpaper, screen: NSScreen
    ) {
        guard let screen = providedScreen ?? NSScreen.main else {
            throw XCTSkip("Desktop display required")
        }
        let helper = WSSNativeSceneTests()
        try helper.setUpWithError()
        let url = helper.root.appendingPathComponent("wallpaper.png")
        try helper.png().write(to: url)
        return (helper, try WallpaperImporter.resolve(url), screen)
    }
}
