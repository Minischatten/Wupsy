import AppKit
import XCTest

@testable import Wupsy

@MainActor final class WSSPreviewTransferTests: XCTestCase {
    func testSlimeTransferPreservesPlayheadPauseAndPresentation() async throws {
        try await exerciseTransfer(effect: .slime)
    }

    func testHangingSlimeRegionTransferPreservesPlayheadPauseAndPresentation() async throws {
        try await exerciseTransfer(effect: .slimeThread)
    }

    func testSurfaceFlowTransferPreservesPlayheadPauseAndPresentation() async throws {
        try await exerciseTransfer(effect: .surfaceFlow)
    }

    /// Light refraction renders through the scene textures and must not change how
    /// the preview keeps its playhead, its pause and its presentation.
    func testRefractingSlimeTransferPreservesPlayheadPauseAndPresentation() async throws {
        try await exerciseTransfer(effect: .slimeRefraction)
    }

    func testStarfieldTransferKeepsPlayer() async throws {
        try await exerciseTransfer(effect: .starfield)
    }

    func testMusicNotesTransferKeepsPlayer() async throws {
        try await exerciseTransfer(effect: .musicNotes)
    }

    func testBubblesTransferKeepsPlayer() async throws {
        try await exerciseTransfer(effect: .bubbles)
    }

    func testImageRotationTransferKeepsPlayer() async throws {
        try await exerciseTransfer(effect: .rotation)
    }

    private enum TransferEffect {
        case slime, slimeThread, surfaceFlow, slimeRefraction, starfield, musicNotes, bubbles,
            rotation
    }

    private func exerciseTransfer(effect: TransferEffect) async throws {
        let fixture = WSSMaskEditingTests()
        try await fixture.setUp()
        do {
            try await exerciseTransfer(fixture.doc, effect: effect)
        } catch {
            try await fixture.tearDown()
            throw error
        }
        try await fixture.tearDown()
    }

    private func exerciseTransfer(_ doc: WSSEditorDocument, effect: TransferEffect) async throws {
        switch effect {
        case .slime, .slimeThread, .surfaceFlow: try doc.addSlime()
        case .slimeRefraction:
            try doc.addSlime()
            let id = try XCTUnwrap(doc.selection?.layer)
            try doc.changeSlime(id, name: "Refraction") {
                $0.configuration.refraction = true
                $0.configuration.opacity = 0.6
            }
        case .starfield:
            try doc.addStarfield()
            let id = try XCTUnwrap(doc.selection?.layer)
            try doc.changeStarfield(id, name: "Twinkle") { $0.starfield.twinkleEnabled = true }
        case .musicNotes: try doc.addMusicNotes()
        case .bubbles: try doc.addBubbles(seed: 1)
        case .rotation:
            let index = try XCTUnwrap(
                doc.state.workingModel.layers.firstIndex {
                    if case .image = $0.content { return true }
                    return false
                })
            try doc.editImageRotation(doc.identity.layers[index].id, name: .imageRotationEnabled) {
                $0 = WSSImageRotation()
            }
        }
        await doc.waitForPreview()
        XCTAssertTrue(doc.previewIsCurrent)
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
        defer {
            windows.restore()
            host.shutdown()
            window.close()
        }
        let presents = PresentationWindows.isRequired
        if presents { await windows.establish(window, "normal preview") }
        for _ in 0..<100 where host.surface.player?.view.isPaused != false {
            try await Task.sleep(for: .milliseconds(10))
        }

        let original = try XCTUnwrap(host.surface.player)
        XCTAssertFalse(original.view.isPaused)
        let slime = effect == .slime || effect == .slimeThread || effect == .surfaceFlow
        if effect == .surfaceFlow {
            // The first switch while playing keeps the player and its resources.
            let layer = try XCTUnwrap(doc.selection?.layer)
            try doc.changeSlimeMode(layer, to: .surfaceFlow)
            await doc.waitForPreview()
            host.update(doc)
            XCTAssertTrue(host.surface.player === original)
            XCTAssertTrue(doc.previewIsCurrent)
            XCTAssertNotNil(original.resources.slimeFlow)
        } else if slime {
            let layer = try XCTUnwrap(doc.selection?.layer)
            try doc.changeSlime(layer, name: "Gloss") {
                $0.configuration.gloss = 0.6
                $0.configuration.sizeVariation = 0.5
                $0.configuration.mode = effect == .slime ? .directDrop : .hangingThread
                $0.configuration.spawnRegion = .rectangle
            }
            await doc.waitForPreview()
            host.update(doc)
            XCTAssertTrue(host.surface.player === original)
            XCTAssertTrue(doc.previewIsCurrent)
        }
        let resources = original.resources

        func transfer(_ action: () -> Void) async throws {
            let oldView = original.view
            let time = original.elapsed
            let started = ProcessInfo.processInfo.systemUptime
            action()
            if presents { await windows.establish(host.expandedWindow ?? window, "transfer") }
            for _ in 0..<120 where original.view === oldView {
                PresentationWindows.processEvents()
                try await Task.sleep(for: .milliseconds(20))
            }
            let next = try XCTUnwrap(host.surface.player)
            XCTAssertTrue(next === original)
            XCTAssertFalse(next.view === oldView)
            XCTAssertTrue(next.resources === resources)
            XCTAssertNil(oldView.delegate)
            XCTAssertNil(oldView.superview)
            XCTAssertFalse(next.view.isPaused)
            XCTAssertGreaterThanOrEqual(next.elapsed, time)
            XCTAssertLessThanOrEqual(
                next.elapsed - time, ProcessInfo.processInfo.systemUptime - started + 0.02)
        }

        try await transfer { host.expand() }
        XCTAssertTrue(original.view.window === host.expandedWindow)
        await requirePresentation(of: original, windows, "after enlarging")
        try await transfer { host.restore() }
        XCTAssertTrue(original.view.window === window)
        XCTAssertNil(host.expandedWindow)
        await requirePresentation(of: original, windows, "after restoring")

        if slime {
            let restored = original
            doc.playing = false
            host.update(doc)
            let frozen = restored.elapsed
            host.expand()
            XCTAssertTrue(restored.view.window === host.expandedWindow)
            XCTAssertTrue(host.surface.player === restored)
            XCTAssertTrue(restored.view.isPaused)
            host.restore()
            XCTAssertTrue(restored.view.window === window)
            XCTAssertTrue(host.surface.player === restored)
            XCTAssertTrue(restored.view.isPaused)
            XCTAssertEqual(restored.elapsed, frozen)
            XCTAssertFalse(doc.playing)
        }

    }

    private func requirePresentation(
        of player: WSSStaticPlayer, _ windows: PresentationWindows, _ step: String
    ) async {
        guard PresentationWindows.isRequired else { return }
        XCTAssertNotNil(player.startMeasuring())
        defer { player.stopMeasuring() }
        await windows.require(
            "No confirmed Metal presentation \(step)", observer: PresentationObserver(player),
            attempts: 18, interval: .milliseconds(250)
        ) {
            (player.performanceSnapshot()?.frameWindow?.confirmedPresentations ?? 0) > 0
        }
    }
}
