import AppKit
@preconcurrency import Metal
import MetalKit
import XCTest
import os

@testable import Wupsy

/// How many draws one paused frame may use. See "Paused editor frame and visibility"
/// in docs/METAL-PRESENTATION.md: three attempts, and more only for a window that is
/// revealed after they were used up without a confirmed presentation.
struct PausedFrameBudget: Equatable {
    private(set) var allowed = 3
    private(set) var draws = 0
    /// Reveals that allowed further draws.
    private(set) var grants = 0
    private var grantedForOutstandingDraw = false

    /// False for a draw that nothing allows.
    mutating func draw() -> Bool {
        draws += 1
        return draws <= allowed
    }

    /// `pending`: no presentation is confirmed yet. `outstanding`: the last draw still
    /// waits for its report.
    mutating func reveal(pending: Bool, outstanding: Bool) {
        guard pending, draws >= allowed else { return }
        if outstanding {
            guard !grantedForOutstandingDraw else { return }
            grantedForOutstandingDraw = true
            allowed = draws + 1
        } else {
            // A fresh request with its own three attempts.
            grantedForOutstandingDraw = false
            allowed = draws + 3
        }
        grants += 1
    }
}

/// Follows the draws of one paused frame and the reveals macOS reports for its window.
@MainActor private final class PausedFrameObserver {
    private(set) var budget = PausedFrameBudget()
    private(set) var times: [Double] = []
    private(set) var excess = 0
    private let player: WSSStaticPlayer
    private let previous: ((Double, MTLCommandBuffer, MTLTexture) -> Void)?
    private var token: (any NSObjectProtocol)?
    var onDraw: ((Int) -> Void)?

    init(_ player: WSSStaticPlayer, in window: NSWindow) {
        self.player = player
        let previous = player.onFrameEncoded
        self.previous = previous
        player.onFrameEncoded = { [weak self] time, command, texture in
            previous?(time, command, texture)
            guard let self else { return }
            times.append(time)
            if !budget.draw() { excess += 1 }
            onDraw?(budget.draws)
        }
        token = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self, weak window] _ in
            MainActor.assumeIsolated {
                guard let self, window?.occlusionState.contains(.visible) == true else { return }
                self.budget.reveal(
                    pending: self.player.hasPendingEditorFrame,
                    outstanding: self.player.editorSubmission != nil)
            }
        }
    }

    func detach() {
        if let token { NotificationCenter.default.removeObserver(token) }
        token = nil
        player.onFrameEncoded = previous
    }

    var summary: String {
        "draws=\(budget.draws) allowed=\(budget.allowed) reveals=\(budget.grants) "
            + "pending=\(player.hasPendingEditorFrame) "
            + "completions=\(player.performanceSnapshot()?.completions.frames ?? -1) "
            + "status=\(player.rendererStatus)"
    }
}

@MainActor final class WSSPreviewFrameStepTests: XCTestCase {
    private let fixture = WSSEditorLivePreviewTests()

    override func setUp() async throws { try await fixture.setUp() }
    override func tearDown() async throws { try await fixture.tearDown() }

    func testFrameIndexPreservesOffGridAnchorAndRestartsAtZero() {
        let anchor = 0.123456789
        var position = WSSPreviewFramePosition(anchor: anchor)
        for _ in 0..<900 { _ = position.step(.forward, fps: 30) }
        for _ in 0..<899 { _ = position.step(.backward, fps: 30) }
        XCTAssertEqual(position.step(.backward, fps: 30), anchor)
        for _ in 0..<3 { _ = position.step(.backward, fps: 30) }
        XCTAssertEqual(position.step(.backward, fps: 30), 0)
        XCTAssertEqual(position.step(.forward, fps: 30), 1.0 / 30)
        XCTAssertEqual(position.step(.backward, fps: 30), 0)
        XCTAssertEqual(position.step(.forward, fps: 24), 1.0 / 24)
    }

    func testFrameControlsHaveLocalizedLabelsAndAvailableSymbols() {
        for (direction, english, german): (WSSPreviewFrameDirection, String, String) in [
            (.backward, "Previous frame", "Einzelbild zurück"),
            (.forward, "Next frame", "Einzelbild vor"),
        ] {
            XCTAssertEqual(direction.title.localized(language: "en"), english)
            XCTAssertEqual(direction.title.localized(language: "de"), german)
            XCTAssertNotNil(
                NSImage(systemSymbolName: direction.symbol, accessibilityDescription: nil))
        }
    }

    func testExpandedArrowsShareButtonStepsAndRespectFocusAndPlayback() async throws {
        let project = try await fixture.project("WSS-Ripple-v1")
        let document = WSSEditorDocument(project: project)
        let (host, editor) = open(document, time: 0)
        defer {
            host.shutdown()
            document.close()
            editor.close()
        }
        host.expand()
        let preview = try XCTUnwrap(host.expandedWindow as? WSSExpandedPreviewWindow)
        let player = try XCTUnwrap(host.surface.player)
        let content = try XCTUnwrap(preview.contentView)
        let buttons = content.subviews.compactMap { $0 as? NSButton }
        let next = try XCTUnwrap(buttons.first { $0.toolTip == EditorText.nextFrame.text })
        let previous = try XCTUnwrap(buttons.first { $0.toolTip == EditorText.previousFrame.text })
        func arrow(_ code: UInt16) -> Bool {
            preview.handleArrow(code, modifiers: [.function, .numericPad], keyWindow: preview)
        }
        XCTAssertFalse(arrow(123))
        XCTAssertTrue(arrow(124))
        let step = player.elapsed
        XCTAssertEqual(step, 1.0 / 30)
        XCTAssertTrue(arrow(123))
        XCTAssertEqual(player.elapsed, 0)
        XCTAssertFalse(arrow(123))
        next.performClick(nil)
        XCTAssertEqual(player.elapsed, step)
        try await wait(for: { previous.isEnabled }, "Previous frame unavailable")
        previous.performClick(nil)
        XCTAssertEqual(player.elapsed, 0)
        XCTAssertFalse(document.playing)
        XCTAssertTrue(player.view.isPaused)

        XCTAssertFalse(preview.handleArrow(124, modifiers: [], keyWindow: editor))
        XCTAssertFalse(arrow(125))
        for flag: NSEvent.ModifierFlags in [.shift, .control, .command, .option] {
            XCTAssertFalse(preview.handleArrow(124, modifiers: flag, keyWindow: preview))
        }
        let text = NSTextView(frame: .zero)
        content.addSubview(text)
        XCTAssertTrue(preview.makeFirstResponder(text))
        XCTAssertFalse(arrow(124))
        XCTAssertEqual(player.elapsed, 0)
        XCTAssertTrue(preview.makeFirstResponder(nil))
        XCTAssertTrue(arrow(124))
        XCTAssertEqual(player.elapsed, step)

        preview.close()
        host.expand()
        let reopened = try XCTUnwrap(host.expandedWindow as? WSSExpandedPreviewWindow)
        XCTAssertFalse(arrow(124))
        XCTAssertTrue(reopened.handleArrow(123, modifiers: [], keyWindow: reopened))
        XCTAssertEqual(player.elapsed, 0)
        XCTAssertFalse(document.playing)
        host.togglePlayback(nil)
        XCTAssertFalse(reopened.handleArrow(124, modifiers: [], keyWindow: reopened))
        XCTAssertTrue(document.playing)
    }

    private func open(
        _ document: WSSEditorDocument, time: Double
    ) -> (WSSPreviewHost, NSWindow) {
        document.playing = false
        document.initialPreviewTime = time
        let host = WSSPreviewHost(document: document)
        let window = makeWindow(host)
        return (host, window)
    }

    private func makeWindow(_ content: NSView) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 300),
            styleMask: [.titled, .miniaturizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = content
        window.center()
        window.orderFrontRegardless()
        content.needsLayout = true
        content.layoutSubtreeIfNeeded()
        return window
    }

    private func wait(
        for predicate: () -> Bool, _ message: @autoclosure () -> String, attempts: Int = 120,
        file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        for _ in 0..<attempts {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(predicate(), message(), file: file, line: line)
    }

    // A pending paused frame ends only with a confirmed presentation. The observer
    // is created before the first draw of the step.
    private func requirePresentation(
        _ windows: PresentationWindows, _ observer: PresentationObserver, _ step: String,
        file: StaticString = #filePath, line: UInt = #line
    ) async {
        guard let player = observer.player else { return XCTFail("No player", file: file) }
        XCTAssertTrue(player.hasPendingEditorFrame, step, file: file, line: line)
        await windows.require(
            "Metal did not confirm presentation for \(step)", observer: observer,
            attempts: 120, interval: .milliseconds(20), file: file, line: line
        ) { !player.hasPendingEditorFrame }
    }

    func testSpatialSlimeStepsPresentInBothWindowsAndFirstResumeFrameUsesSelectedTime()
        async throws
    {
        try await exercisePresentation(
            "WSS-Slime-Spatial-v1", release: WSSSlimePrototype.release)
    }

    func testDirectDropStepsPresentInBothWindowsAndResumeAtSelectedTime() async throws {
        try await exercisePresentation(
            "WSS-Slime-Direct-Drop-v1", release: WSSSlimePrototype.directRelease)
    }

    func testSurfaceFlowStepsPresentInBothWindowsAndResumeAtSelectedTime() async throws {
        try await exercisePresentation("WSS-Slime-Surface-Flow-v1", release: 3.1)
    }

    func testSeveralFlowSegmentsStepPresentInBothWindowsAndResume() async throws {
        try await exercisePresentation("WSS-Slime-Surface-Flow-Multi-v1", release: 20)
    }

    func testFlowDepthStepsPresentInBothWindowsAndResume() async throws {
        try await exercisePresentation("WSS-Slime-Surface-Flow-Depth-v1", release: 6)
    }

    func testFlowPerspectiveStepsPresentInBothWindowsAndResume() async throws {
        try await exercisePresentation("WSS-Slime-Surface-Flow-Perspective-v1", release: 6)
    }

    func testFlowDripStepsPresentInBothWindowsAndResume() async throws {
        try await exercisePresentation("WSS-Slime-Surface-Flow-Drip-v1", release: 12)
    }

    func testOverlappingDropsPresentAcrossTransferAndResume() async throws {
        try await exercisePresentation("WSS-Slime-Overlapping-Drops-v1", release: 2.7)
    }

    func testSizeVariationStepsPresentInBothWindowsAndResumeAtSelectedTime() async throws {
        try await exercisePresentation("WSS-Slime-Size-Variation-v1", release: 2.7)
    }

    func testSpawnRegionStepsPresentInBothWindowsAndResumeAtSelectedTime() async throws {
        try await exercisePresentation("WSS-Slime-Spawn-Region-v1", release: 2.7)
    }

    func testHangingRegionStepsPresentInBothWindowsAndResumeAtSelectedTime() async throws {
        try await exercisePresentation(
            "WSS-Slime-Hanging-Region-v1", release: WSSSlimePrototype.release)
    }

    func testRotatingImageStepsInBothWindowsAndResumesAtSelectedTime() async throws {
        try await exercisePresentation("WSS-Ripple-v1", release: 1.25, rotation: true)
    }

    func testFrameBudgetAllowsFurtherDrawsOnlyAfterARelevantReveal() {
        // Without a reveal a fourth draw is always one too many.
        var budget = PausedFrameBudget()
        XCTAssertEqual((1...4).map { _ in budget.draw() }, [true, true, true, false])

        // Reveals before the last attempt and after a confirmed presentation add nothing.
        budget = PausedFrameBudget()
        for _ in 0..<2 {
            XCTAssertTrue(budget.draw())
            budget.reveal(pending: true, outstanding: true)
            budget.reveal(pending: true, outstanding: false)
        }
        XCTAssertTrue(budget.draw())
        budget.reveal(pending: false, outstanding: false)
        XCTAssertEqual(budget.grants, 0)
        XCTAssertFalse(budget.draw())

        // During the last outstanding attempt exactly one more, however often it is reported.
        budget = PausedFrameBudget()
        for _ in 0..<3 { XCTAssertTrue(budget.draw()) }
        for _ in 0..<4 { budget.reveal(pending: true, outstanding: true) }
        XCTAssertTrue(budget.draw())
        budget.reveal(pending: true, outstanding: true)
        XCTAssertFalse(budget.draw())

        // After the attempts a fresh request, three at most.
        budget = PausedFrameBudget()
        for _ in 0..<3 { XCTAssertTrue(budget.draw()) }
        for _ in 0..<4 { budget.reveal(pending: true, outstanding: false) }
        XCTAssertEqual((1...4).map { _ in budget.draw() }, [true, true, true, false])
    }

    /// The window is revealed after the third draw and before the frame settled.
    func testRevealWhileThePausedFrameSettlesDrawsItAgain() async throws {
        try await exercisePresentation(
            "WSS-Slime-Spawn-Region-v1", release: 2.7, reveal: .afterThirdDraw)
    }

    /// The window is revealed after three unconfirmed attempts have already ended.
    func testRevealAfterThePausedFrameSettledDrawsItAgain() async throws {
        try await exercisePresentation(
            "WSS-Slime-Spawn-Region-v1", release: 2.7, reveal: .afterSettling)
    }

    private enum Reveal { case afterThirdDraw, afterSettling }

    /// A window that really covers `window` until it is ordered out. Both lie above the
    /// raised windows of other test processes, so only this test decides about the reveal.
    private func cover(_ window: NSWindow) async throws -> NSWindow {
        window.level = .statusBar
        let frame = window.frame.insetBy(dx: -20, dy: -20)
        let cover = NSWindow(
            contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        cover.isReleasedWhenClosed = false
        cover.backgroundColor = .darkGray
        cover.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        cover.setFrame(frame, display: true)
        cover.orderFrontRegardless()
        try await waitProcessingEvents(
            for: { !window.occlusionState.contains(.visible) },
            "The window was not covered: \(PresentationWindowState.of(window).summary)")
        return cover
    }

    private func waitProcessingEvents(
        for predicate: () -> Bool, _ message: @autoclosure () -> String,
        file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        for _ in 0..<250 {
            PresentationWindows.processEvents()
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail(message(), file: file, line: line)
    }

    private func exercisePresentation(
        _ name: String, release: Double, rotation: Bool = false, reveal: Reveal? = nil
    ) async throws {
        var project = try await fixture.project(name)
        if rotation {
            let fixtureDocument = WSSEditorDocument(project: project)
            defer { fixtureDocument.close() }
            let image = fixtureDocument.identity.layers[0]
            let effect = try XCTUnwrap(image.effects.first)
            fixtureDocument.select(.effect(image.id, effect))
            try fixtureDocument.deleteEffect(.effect(image.id, effect))
            try fixtureDocument.editImageRotation(image.id, name: .imageRotationEnabled) {
                $0 = WSSImageRotation()
            }
            try fixtureDocument.state.workingModel.encoded().write(to: project.handle.entry)
            project = try await WSSEditorProjectLoader().load(project.handle.wallpaper)
            XCTAssertTrue(project.resources.scene.imageLayers[0].effects.isEmpty)
        }
        let document = WSSEditorDocument(project: project)
        let anchor = release - 1.0 / 60
        let (host, window) = open(document, time: anchor)
        defer {
            host.shutdown()
            document.close()
            window.close()
        }
        let player = try XCTUnwrap(host.surface.player)
        let resources = player.resources
        let originalView = player.view
        let revision = document.state.workingRevision
        let strict = PresentationWindows.isRequired
        let windows = PresentationWindows()
        defer { windows.restore() }
        if strict { await windows.establish(window, "normal preview") }
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertTrue(
            host.surface.frameControls.forward,
            "visible=\(window.isVisible) host=\(host.bounds) surface=\(host.surface.bounds) metal=\(player.view.bounds) status=\(player.rendererStatus)"
        )
        _ = player.startMeasuring()
        var observer = strict ? PresentationObserver(player) : nil
        document.stepPreviewFrame?(.forward)
        XCTAssertEqual(player.elapsed, anchor + 1.0 / 30)
        XCTAssertTrue(player.view === originalView)
        if let observer {
            await requirePresentation(windows, observer, "forward in the normal preview")
        }
        player.stopMeasuring()

        // Transfer synchronously before the queued backward draw can encode.
        _ = player.startMeasuring()
        document.stepPreviewFrame?(.backward)
        host.expand()
        // Before the queued draw, so the enlarged window is on top when it encodes.
        if strict { windows.raise(host.expandedWindow) }
        observer = strict ? PresentationObserver(player) : nil
        XCTAssertTrue(host.surface.player === player)
        XCTAssertTrue(player.view.window === host.expandedWindow)
        XCTAssertFalse(player.view === originalView)
        XCTAssertNil(originalView.delegate)
        XCTAssertEqual(player.elapsed, anchor)
        if let observer {
            await requirePresentation(windows, observer, "backward across the window transfer")
        }
        player.stopMeasuring()

        let enlarged = try XCTUnwrap(host.expandedWindow)
        host.interfaceMetrics = WupsyMetrics(scale: .largest)
        enlarged.setContentSize(NSSize(width: 350, height: 300))
        // The small test window must remain uncovered after resizing an inactive test app.
        enlarged.orderFrontRegardless()
        let content = try XCTUnwrap(enlarged.contentView)
        content.layoutSubtreeIfNeeded()
        let buttons = content.subviews.compactMap { $0 as? NSButton }
        let previous = try XCTUnwrap(buttons.first { $0.toolTip == EditorText.previousFrame.text })
        let play = try XCTUnwrap(buttons.first { $0.toolTip == EditorText.playPreview.text })
        let next = try XCTUnwrap(buttons.first { $0.toolTip == EditorText.nextFrame.text })
        XCTAssertLessThan(previous.frame.maxX, play.frame.minX)
        XCTAssertLessThan(play.frame.maxX, next.frame.minX)
        XCTAssertTrue([previous, play, next].allSatisfy { content.bounds.contains($0.frame) })
        _ = player.startMeasuring()
        try await wait(for: { next.isEnabled }, "Expanded step button did not enable")
        if strict { await windows.establish(enlarged, "resized enlarged preview") }
        observer = strict ? PresentationObserver(player) : nil
        next.performClick(nil)
        XCTAssertEqual(player.elapsed, anchor + 1.0 / 30)
        if let observer {
            await requirePresentation(windows, observer, "forward in the expanded preview")
        }
        player.stopMeasuring()
        let cover = reveal == nil ? nil : try await cover(window)
        defer { cover?.close() }
        host.restore()
        cover?.orderFrontRegardless()
        let frame = PausedFrameObserver(player, in: window)
        defer { frame.detach() }
        XCTAssertTrue(host.surface.player === player)
        XCTAssertTrue(player.resources === resources)
        XCTAssertTrue(player.view.isPaused)
        let target = player.elapsed
        _ = player.startMeasuring()
        if reveal == .afterThirdDraw {
            frame.onDraw = { if $0 == 3 { cover?.orderOut(nil) } }
            try await waitProcessingEvents(
                for: { frame.budget.grants == 1 },
                "No reveal after the third draw: \(frame.summary)")
        }
        // Without a confirmed presentation the paused frame is redrawn up to three
        // times, and again only when its window is revealed after that. Wait for that
        // request to end before requiring silence. A reveal during the silence starts
        // another request, which has to end and stay silent too.
        var silent = false
        for round in 0..<5 where !silent {
            try await waitProcessingEvents(
                for: { player.isEditorFrameSettled },
                "Paused frame did not settle: \(frame.summary)")
            if round == 0, reveal == .afterSettling {
                XCTAssertEqual(frame.budget.draws, 3, frame.summary)
                XCTAssertEqual(frame.budget.grants, 0, frame.summary)
                XCTAssertTrue(player.hasPendingEditorFrame, frame.summary)
                cover?.orderOut(nil)
                try await waitProcessingEvents(
                    for: { frame.budget.grants == 1 },
                    "No reveal after the frame settled: \(frame.summary)")
                continue
            }
            let count = try XCTUnwrap(player.performanceSnapshot()).completions.frames
            let reveals = frame.budget.grants
            XCTAssertGreaterThanOrEqual(count, 1, frame.summary)
            try await Task.sleep(for: .milliseconds(420))
            PresentationWindows.processEvents()
            guard frame.budget.grants == reveals else { continue }
            XCTAssertEqual(
                player.performanceSnapshot()?.completions.frames, count,
                "Paused frame was drawn again without a reveal: \(frame.summary)")
            silent = true
        }
        XCTAssertTrue(silent, "Paused frame never became silent: \(frame.summary)")
        XCTAssertEqual(frame.excess, 0, "Paused frame used too many draws: \(frame.summary)")
        XCTAssertEqual(
            player.performanceSnapshot()?.completions.frames, frame.budget.draws, frame.summary)
        XCTAssertTrue(frame.times.allSatisfy { $0 == target }, "\(frame.times) \(target)")
        if reveal != nil {
            XCTAssertGreaterThan(frame.budget.draws, 3, "No draw after the reveal")
        }
        // Only a visible window can confirm its picture.
        if strict, window.occlusionState.contains(.visible) {
            XCTAssertFalse(player.hasPendingEditorFrame, "No picture shown: \(frame.summary)")
        }
        frame.detach()
        XCTAssertEqual(player.elapsed, target)
        XCTAssertFalse(document.isDirty)
        XCTAssertFalse(document.undoManager.canUndo)
        XCTAssertEqual(document.state.workingRevision, revision)

        // Exercise the existing renewal when resuming after continuous animation.
        document.playing = true
        host.update(document)
        try await wait(for: { player.elapsed > target }, "Initial playback did not resume")
        document.playing = false
        host.update(document)
        XCTAssertTrue(host.surface.player === player)
        document.stepPreviewFrame?(.forward)
        let resumeTarget = player.elapsed
        var encoded: [Double] = []
        host.surface.performancePlayerChanged = {
            host.surface.player?.onFrameEncoded = { time, _, _ in encoded.append(time) }
        }
        defer { host.surface.performancePlayerChanged = nil }
        document.playing = true
        host.update(document)
        let resumed = try XCTUnwrap(host.surface.player)
        XCTAssertFalse(resumed === player)
        XCTAssertTrue(resumed.resources === resources)
        XCTAssertFalse(host.surface.frameControls.forward)
        try await wait(for: { encoded.count >= 2 }, "No continuous frames after resume")
        XCTAssertEqual(encoded.first, resumeTarget)
        XCTAssertGreaterThan(encoded[1], resumeTarget)
    }

    func testMixedInputsAndMultipleTrailsClearOnlyAfterAnEffectiveStep() async throws {
        let document = WSSEditorDocument(project: try await fixture.project("WSS-Rain-v1"))
        try document.addTrail()
        try document.addTrail()
        await document.waitForPreview()
        let (host, window) = open(document, time: 0)
        defer {
            host.shutdown()
            document.close()
            window.close()
        }
        let player = try XCTUnwrap(host.surface.player)
        let resources = player.resources
        let indices = resources.scene.layers.indices.filter {
            if case .trail = resources.scene.layers[$0] { return true }
            return false
        }
        XCTAssertEqual(indices.count, 2)
        let texture = try WSSRippleChainTests().target(resources.device)
        for (time, point): (Double, SIMD2<Float>) in [(0, SIMD2(10, 10)), (0.25, SIMD2(40, 35))] {
            _ = try render(
                resources, to: texture, at: time, trail: player.trailContext, pointer: point)
        }
        XCTAssertTrue(indices.allSatisfy { player.trailContext.sampleCount(index: $0) > 1 })
        player.view.draw()  // A normal paused redraw keeps recorded samples.
        XCTAssertTrue(indices.allSatisfy { player.trailContext.sampleCount(index: $0) > 1 })

        try await wait(for: { host.surface.frameControls.forward }, "Paused controls unavailable")
        XCTAssertFalse(host.surface.frameControls.backward)
        document.stepPreviewFrame?(.backward)
        XCTAssertEqual(player.elapsed, 0)
        XCTAssertTrue(indices.allSatisfy { player.trailContext.sampleCount(index: $0) > 1 })

        document.stepPreviewFrame?(.forward)
        XCTAssertTrue(indices.allSatisfy { player.trailContext.sampleCount(index: $0) == 0 })
        for direction: WSSPreviewFrameDirection in [
            .forward, .forward, .backward, .backward, .forward, .backward, .backward, .backward,
            .forward, .forward, .backward,
        ] {
            document.stepPreviewFrame?(direction)
        }
        XCTAssertEqual(player.elapsed, 1.0 / 30)
        try await Task.sleep(for: .milliseconds(140))
        XCTAssertTrue(indices.allSatisfy { player.trailContext.sampleCount(index: $0) == 0 })
        XCTAssertEqual(player.elapsed, 1.0 / 30)
    }

    func testMinimizingAndRestoringKeepsPausedTimeAndPresentsLatestStep() async throws {
        let doc = WSSEditorDocument(project: try await fixture.project("WSS-Slime-Spatial-v1"))
        let (host, window) = open(doc, time: 3)
        defer {
            host.shutdown()
            doc.close()
            window.close()
        }
        let player = try XCTUnwrap(host.surface.player)
        try await wait(for: { host.surface.frameControls.forward }, "Paused controls unavailable")
        doc.stepPreviewFrame?(.forward)
        doc.stepPreviewFrame?(.forward)
        window.miniaturize(nil)
        try await wait(for: { window.isMiniaturized }, "Preview window did not minimize")
        let frozen = 3 + 2.0 / 30
        XCTAssertEqual(player.elapsed, frozen)
        XCTAssertFalse(host.surface.frameControls.forward)
        doc.stepPreviewFrame?(.backward)
        XCTAssertEqual(player.elapsed, frozen)
        let windows = PresentationWindows()
        defer { windows.restore() }
        let observer = PresentationWindows.isRequired ? PresentationObserver(player) : nil
        window.deminiaturize(nil)
        if observer != nil { windows.raise(window) }
        try await wait(
            for: { host.surface.frameControls.forward }, "Paused controls did not return")
        if let observer {
            await windows.require(
                "Restored drawable did not present", observer: observer, attempts: 120,
                interval: .milliseconds(20)
            ) { !player.hasPendingEditorFrame }
        }
        XCTAssertEqual(player.elapsed, frozen)
        XCTAssertTrue(host.surface.player === player)
        XCTAssertTrue(player.view.isPaused)
    }

    private final class InterruptibleMetalView: MTKView {
        var omitPass = false
        var omitDrawable = false
        var passRequests = 0

        override var currentRenderPassDescriptor: MTLRenderPassDescriptor? {
            passRequests += 1
            return omitPass ? nil : super.currentRenderPassDescriptor
        }

        override var currentDrawable: CAMetalDrawable? {
            omitDrawable ? nil : super.currentDrawable
        }
    }

    func testSlotsWakeOnCompletionAndMissingSurfaceResourcesHaveBoundedRetries() async throws {
        let resources = try await fixture.project("WSS-Slime-Spatial-v1").resources
        let size = CGSize(width: 120, height: 180)
        let view = InterruptibleMetalView(
            frame: NSRect(origin: .zero, size: size), device: resources.device)
        let player = WSSStaticPlayer(
            resources: resources, size: size, scale: 1, maxDimension: 480, fps: 30,
            resolution: .hiDPI, offset: 2, metalView: view,
            editorFrameStepping: true, onError: { XCTFail($0) })
        let window = makeWindow(view)
        let event = try XCTUnwrap(resources.device.makeSharedEvent())
        defer {
            event.signaledValue = 1
            player.stop()
            window.close()
        }
        // The initial redraws must be done: the blocker needs both GPU slots free.
        try await wait(
            for: {
                view.displayIfNeeded()
                return !view.needsDisplay && player.isEditorFrameSettled
            }, "Initial drawing did not finish", attempts: 250)
        var encoded: [Double] = []
        player.onFrameEncoded = { time, _, _ in encoded.append(time) }

        let blocker = try XCTUnwrap(resources.queue.makeCommandBuffer())
        blocker.encodeWaitForEvent(event, value: 1)
        blocker.commit()
        view.draw()
        view.draw()
        XCTAssertEqual(encoded, [2, 2])
        player.stepEditorFrame(to: 3, resetTrail: true)
        player.stepEditorFrame(to: 4, resetTrail: false)
        try await Task.sleep(for: .milliseconds(65))
        XCTAssertEqual(encoded, [2, 2])
        event.signaledValue = 1
        try await wait(
            for: { encoded.contains(4) }, "In-flight completion did not wake the request")
        XCTAssertFalse(encoded.contains(3))

        view.omitPass = true
        let passBaseline = view.passRequests
        player.stepEditorFrame(to: 5, resetTrail: false)
        try await wait(
            for: { player.isEditorFrameSettled }, "Attempts without a pass did not end",
            attempts: 250)
        XCTAssertTrue((1...3).contains(view.passRequests - passBaseline))
        let exhausted = view.passRequests
        try await Task.sleep(for: .milliseconds(130))
        XCTAssertEqual(view.passRequests, exhausted)
        XCTAssertFalse(encoded.contains(5))
        XCTAssertEqual(player.elapsed, 5)
        view.omitPass = false
        view.omitDrawable = true
        player.setEditorSurfaceAvailable(false)
        let drawableBaseline = view.passRequests
        player.setEditorSurfaceAvailable(true)
        try await wait(
            for: { player.isEditorFrameSettled }, "Attempts without a drawable did not end",
            attempts: 250)
        XCTAssertTrue((1...3).contains(view.passRequests - drawableBaseline))
        XCTAssertFalse(encoded.contains(5))
        view.omitDrawable = false
        player.setEditorSurfaceAvailable(false)
        player.setEditorSurfaceAvailable(true)
        try await wait(
            for: { encoded.contains(5) }, "Restored drawable did not draw the current target")
        XCTAssertTrue(view.isPaused)
    }

    func testSteppedDrawableMatchesDirectRenderForEveryAnalyticEffect() async throws {
        for (name, entry) in [
            ("WSS-Flow-v1", 1.23), ("WSS-Ripple-v1", 1.23), ("WSS-Flow-Ripple-v1", 1.23),
            ("WSS-Clouds-v2", 1.23), ("WSS-Rain-v1", 1.23), ("WSS-Storm-Lighting-v1", 0.0),
            ("WSS-Starfield-Shooting-Stars-v1", 1.23), ("WSS-Music-Notes-Paths", 1.23),
            ("WSS-Slime-Spatial-v1", 3.78),
        ] {
            let document = WSSEditorDocument(project: try await fixture.project(name))
            defer { document.close() }
            var entries = [entry]
            if name == "WSS-Clouds-v2" {
                try document.addFog()
                await document.waitForPreview()
                XCTAssertNotNil(document.editorPreviewResources.fog)
            } else if name == "WSS-Storm-Lighting-v1" {
                let scene = document.editorPreviewResources.scene
                let flash = try XCTUnwrap(
                    (1...180).map { Double($0) / 30 }.first {
                        WSSStormLightingFrame.illumination(scene: scene, at: $0).isEffective
                    })
                entries = [flash - 1.0 / 30]
            } else if name == "WSS-Slime-Spatial-v1" {
                let scene = document.editorPreviewResources.scene
                guard case .slime(let layer) = scene.layers.first else {
                    return XCTFail("Expected spatial Slime layer")
                }
                let placement = WSSSlimePrototype.Placement(
                    try layer.nativeTransform(), direction: layer.configuration.direction)
                func frame(_ time: Double) -> WSSSlimePrototype.Frame {
                    WSSSlimePrototype.frame(
                        at: time, configuration: layer.configuration,
                        anchorTilt: placement.anchorTilt,
                        longitudinalScale: placement.longitudinalScale)
                }
                let fade = try XCTUnwrap(
                    (120...300).map { Double($0) / 30 }.first { frame($0).visibility == 0 })
                let wrap = try XCTUnwrap(
                    (1...30).map { fade + Double($0) / 30 }.first {
                        frame($0).drop.y < frame($0 - 1.0 / 30).drop.y
                    })
                entries += [fade - 1.0 / 30, wrap - 1.0 / 30]
            }
            for time in entries {
                try await compareSteppedPixels(document, time: time, fixtureName: name)
            }
        }
    }

    func testDirectDropSteppedPixelsAtGrowthReleaseAndFade() async throws {
        let name = "WSS-Slime-Direct-Drop-v1"
        let document = WSSEditorDocument(project: try await fixture.project(name))
        defer { document.close() }
        let source = try XCTUnwrap(
            document.editorPreviewResources.scene.layers.compactMap {
                if case .slime(let layer) = $0 { return layer }
                return nil
            }.first)
        let drawing = WSSSlimePrototype.Placement(
            try source.nativeTransform(), direction: source.configuration.direction)
        let fade = try XCTUnwrap(
            (30...100).map { Double($0) / 30 }.first {
                WSSSlimePrototype.directDropFrame(
                    at: $0, configuration: source.configuration, drawing: drawing
                ).visibility == 0
            })
        for time in [0.0, WSSSlimePrototype.directRelease - 1.0 / 60, fade - 1.0 / 30] {
            try await compareSteppedPixels(document, time: time, fixtureName: name)
        }
    }

    func testOverlappingDropSteppedPixelsAtReleaseAndCycleBoundary() async throws {
        let name = "WSS-Slime-Overlapping-Drops-v1"
        let document = WSSEditorDocument(project: try await fixture.project(name))
        defer { document.close() }
        for boundary in [2.65, 2.7, 3.95] {
            try await compareSteppedPixels(
                document, time: boundary - 1.0 / 60, fixtureName: name)
        }
    }

    private struct CapturedFrame {
        let time: Double
        let width: Int
        let height: Int
        let pixels: Data
    }

    private func compareSteppedPixels(
        _ document: WSSEditorDocument, time: Double, fixtureName: String
    ) async throws {
        let (host, window) = open(document, time: time)
        defer {
            host.shutdown()
            window.close()
        }
        let player = try XCTUnwrap(host.surface.player)
        player.view.framebufferOnly = false
        try await Task.sleep(for: .milliseconds(45))
        let capture = OSAllocatedUnfairLock<CapturedFrame?>(initialState: nil)
        player.onFrameEncoded = { time, command, texture in
            let width = texture.width
            let height = texture.height
            let stride = (width * 4 + 255) & ~255
            guard
                let buffer = texture.device.makeBuffer(
                    length: stride * height, options: .storageModeShared),
                let blit = command.makeBlitCommandEncoder()
            else { return XCTFail("Could not read the stepped drawable") }
            blit.copy(
                from: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(),
                sourceSize: MTLSize(width: width, height: height, depth: 1),
                to: buffer, destinationOffset: 0, destinationBytesPerRow: stride,
                destinationBytesPerImage: stride * height)
            blit.endEncoding()
            command.addCompletedHandler { command in
                guard command.status == .completed else { return }
                var pixels = Data()
                for row in 0..<height {
                    pixels.append(Data(bytes: buffer.contents() + row * stride, count: width * 4))
                }
                let frame = CapturedFrame(time: time, width: width, height: height, pixels: pixels)
                capture.withLock { $0 = frame }
            }
        }
        for (direction, expected): (WSSPreviewFrameDirection, Double) in [
            (.forward, time + 1.0 / 30), (.backward, time),
        ] {
            capture.withLock { $0 = nil }
            document.stepPreviewFrame?(direction)
            try await wait(
                for: { capture.withLock { $0?.time == expected } },
                "No drawable at the expected time for \(fixtureName)")
            let stepped = try XCTUnwrap(capture.withLock { $0 })
            XCTAssertEqual(stepped.time, expected, fixtureName)
            let resources = player.resources
            let direct = try WSSRippleChainTests().target(
                resources.device, width: stepped.width, height: stepped.height)
            let reference = try render(resources, to: direct, at: expected)
            XCTAssertTrue(
                stepped.pixels == reference, "Pixel mismatch for \(fixtureName) at \(expected)")
        }
    }

    private func render(
        _ resources: WSSStaticResources, to texture: MTLTexture, at time: Double,
        trail: WSSTrailRenderContext? = nil, pointer: SIMD2<Float>? = nil
    ) throws -> Data {
        let width = texture.width
        let height = texture.height
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        let color = resources.scene.background
        pass.colorAttachments[0].clearColor = MTLClearColorMake(
            Double(color.x), Double(color.y), Double(color.z), 1)
        let command = try XCTUnwrap(resources.queue.makeCommandBuffer())
        try resources.encode(
            command: command, descriptor: pass, size: CGSize(width: width, height: height),
            time: time, rippleContext: WSSRippleRenderContext(device: resources.device),
            trailContext: trail, pointer: pointer, projection: .fullCanvas,
            advanceTrail: trail != nil)
        command.commit()
        command.waitUntilCompleted()
        XCTAssertEqual(command.status, .completed)
        var pixels = Data(count: width * height * 4)
        pixels.withUnsafeMutableBytes {
            texture.getBytes(
                $0.baseAddress!, bytesPerRow: width * 4,
                from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        return pixels
    }
}
