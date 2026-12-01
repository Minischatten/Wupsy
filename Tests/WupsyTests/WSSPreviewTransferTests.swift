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

    func testStarfieldTransferStillRenewsPlayer() async throws {
        try await exerciseTransfer(effect: .starfield)
    }

    func testMusicNotesTransferStillRenewsPlayer() async throws {
        try await exerciseTransfer(effect: .musicNotes)
    }

    private enum TransferEffect {
        case slime, slimeThread, surfaceFlow, slimeRefraction, starfield, musicNotes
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
        // Starfield and Music Notes transfers require no presentation.
        let presents =
            PresentationWindows.isRequired
            && (effect == .slime || effect == .slimeThread || effect == .surfaceFlow
                || effect == .slimeRefraction)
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

        func transfer(from previous: WSSStaticPlayer, _ action: () -> Void) throws
            -> WSSStaticPlayer
        {
            let time = previous.elapsed
            let started = ProcessInfo.processInfo.systemUptime
            action()
            let next = try XCTUnwrap(host.surface.player)
            XCTAssertFalse(next === previous)
            XCTAssertFalse(next.view === previous.view)
            XCTAssertTrue(next.resources === resources)
            XCTAssertNil(previous.view.delegate)
            XCTAssertFalse(next.view.isPaused)
            XCTAssertGreaterThanOrEqual(next.elapsed, time)
            XCTAssertLessThanOrEqual(
                next.elapsed - time, ProcessInfo.processInfo.systemUptime - started + 0.02)
            return next
        }

        let expanded = try transfer(from: original) { host.expand() }
        XCTAssertTrue(expanded.view.window === host.expandedWindow)
        if slime {
            await requirePresentation(of: expanded, windows, "after enlarging")
        }
        let restored = try transfer(from: expanded) { host.restore() }
        XCTAssertTrue(restored.view.window === window)
        XCTAssertNil(host.expandedWindow)
        if slime {
            await requirePresentation(of: restored, windows, "after restoring")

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
