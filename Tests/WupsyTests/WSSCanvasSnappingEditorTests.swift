import AppKit
import XCTest
import simd

@testable import Wupsy

@MainActor final class WSSCanvasSnappingEditorTests: XCTestCase {
    private var helper: WSSEditorProjectTests!
    private var item: Wallpaper!
    private var project: WSSLoadedEditorProject!
    private var suite = ""
    private var defaults: UserDefaults!
    private var doc: WSSEditorDocument!
    private var canvas: WSSCanvasScrollView!
    private var window: NSWindow!

    override func setUp() async throws {
        helper = WSSEditorProjectTests()
        try helper.setUpWithError()
        item = try helper.native()
        let root = URL(fileURLWithPath: item.root)
        // A cut-out: visible texels x 10..<30, rows 2..<8 of 40 × 20.
        try helper.fixtures.png(cutout(), width: 40, height: 20).write(
            to: root.appendingPathComponent("assets/cutout.png"))
        var json = helper.fixtures.document()
        json["canvas"] = ["width": 400, "height": 300]
        var layers = json["layers"] as! [[String: Any]]
        layers[0]["transform"] = ["center": [200, 150], "size": [400, 300]]
        layers.append([
            "image": "assets/cutout.png", "composition": "sourceOver",
            "transform": ["center": [100, 80], "size": [40, 20]],
        ])
        json["layers"] = layers
        try JSONSerialization.data(withJSONObject: json).write(to: item.url)
        project = try await WSSEditorProjectLoader().load(item)
        suite = "wupsy.tests.snapping." + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        canvas?.shutdown()
        window?.close()
        doc?.close()
        canvas = nil
        window = nil
        doc = nil
        defaults.removePersistentDomain(forName: suite)
        try helper.tearDownWithError()
    }

    private func cutout() -> [UInt8] {
        var result = [UInt8](repeating: 0, count: 40 * 20 * 4)
        for y in 2..<8 {
            for x in 10..<30 {
                result.replaceSubrange(
                    (y * 40 + x) * 4..<(y * 40 + x) * 4 + 4, with: [200, 90, 40, 255])
            }
        }
        return result
    }

    private var layer: WSSLayerID { doc.identity.layers[1].id }
    private var center: [Float] { doc.state.workingModel.layers[1].imageTransform!.center }

    private func open(
        _ mode: WSSSnapMode, enabled: Bool = true,
        analyze: WSSAlphaBoundsStore.Analyze? = nil
    ) async throws {
        let settings = WSSSnappingSettings(defaults: defaults)
        settings.mode = mode
        settings.enabled = enabled
        doc = WSSEditorDocument(project: project, snapping: settings)
        if let analyze { doc.alphaBounds.analyze = analyze }
        canvas = WSSCanvasScrollView(document: doc)
        window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 700, height: 520),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = canvas
        window.makeKeyAndOrderFront(nil)
        doc.select(.layer(layer))
        XCTAssertTrue(doc.activateTransformMode(layer))
        canvas.update(doc, zoom: 1)
        canvas.layoutSubtreeIfNeeded()
        await canvas.surface.preparationTask?.value
    }

    private func mouse(
        _ type: NSEvent.EventType, _ scene: SIMD2<Float>, command: Bool = false
    ) -> NSEvent {
        NSEvent.mouseEvent(
            with: type,
            location: canvas.surface.convert(canvas.viewPoint(for: scene), to: nil),
            modifierFlags: command ? .command : [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1,
            pressure: 1)!
    }

    /// Starts at the layer center, so the pointer position equals the free center.
    private func press() {
        canvas.surface.mouseDown(with: mouse(.leftMouseDown, SIMD2(center[0], center[1])))
    }
    private func drag(_ x: Float, _ y: Float, command: Bool = false) {
        canvas.surface.mouseDragged(with: mouse(.leftMouseDragged, SIMD2(x, y), command: command))
    }
    private func release() { canvas.surface.mouseUp(with: mouse(.leftMouseUp, .zero)) }
    private func flags(command: Bool) {
        canvas.flagsChanged(
            with: NSEvent.keyEvent(
                with: .flagsChanged, location: .zero,
                modifierFlags: command ? .command : [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "",
                charactersIgnoringModifiers: "", isARepeat: false, keyCode: 55)!)
    }
    private func assertCenter(
        _ x: Float, _ y: Float, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(center[0], x, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(center[1], y, accuracy: 0.001, file: file, line: line)
    }

    func testFullBoundsSnapExactlyAsOneUndoStepWithoutAnalysis() async throws {
        let calls = Counter()
        try await open(
            .full,
            analyze: { _ in
                calls.add()
                return .full
            })
        press()
        drag(60, 50)
        drag(24, 14)
        assertCenter(20, 10)
        XCTAssertEqual(canvas.snapDisplay, WSSSnapDisplay(vertical: [0], horizontal: [0]))
        release()
        XCTAssertNil(canvas.snapDisplay)
        assertCenter(20, 10)
        doc.undoManager.undo()
        assertCenter(100, 80)
        XCTAssertFalse(doc.undoManager.canUndo)
        doc.undoManager.redo()
        assertCenter(20, 10)
        XCTAssertEqual(calls.value, 0)
    }

    func testVisibleContentSnapsItsEdgesAndMiddleAndAnalysesOnce() async throws {
        let calls = Counter()
        try await open(
            .content,
            analyze: {
                calls.add()
                return try await WSSAlphaAnalyzer.shared.content(of: $0)
            })
        await doc.alphaBounds.waitForAnalyses()
        press()
        drag(14, 1)
        assertCenter(10, -2)
        XCTAssertEqual(canvas.snapDisplay?.vertical, [0])
        XCTAssertEqual(canvas.snapDisplay?.horizontal, [0])
        XCTAssertEqual(canvas.snapDisplay?.contentMinimum?.x ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(canvas.snapDisplay?.contentMaximum?.y ?? -1, 6, accuracy: 0.001)
        drag(388, 289)
        assertCenter(390, 292)
        drag(203, 142)
        assertCenter(200, 145)
        for step in 0..<20 { drag(120 + Float(step), 90) }
        release()
        canvas.update(doc, zoom: 1)
        press()
        drag(14, 90)
        release()
        assertCenter(10, 90)
        XCTAssertEqual(calls.value, 1)
    }

    func testMoveBeforeTheAnalysisFinishesStaysFreeAndTheNextOneSnaps() async throws {
        let gate = Latch()
        try await open(
            .content,
            analyze: {
                await gate.wait()
                return try await WSSAlphaAnalyzer.shared.content(of: $0)
            })
        XCTAssertEqual(doc.alphaBounds.pendingCount, 1)
        press()
        drag(60, 80)
        gate.open()
        await doc.alphaBounds.waitForAnalyses()
        drag(14, 80)
        assertCenter(14, 80)
        XCTAssertNil(canvas.snapDisplay)
        release()
        press()
        drag(5, 80)
        assertCenter(10, 80)
        release()
    }

    func testCommandSuspendsAlsoWithoutMouseMovement() async throws {
        try await open(.full)
        press()
        drag(24, 80, command: true)
        assertCenter(24, 80)
        XCTAssertNil(canvas.snapDisplay)
        flags(command: false)
        assertCenter(20, 80)
        XCTAssertNotNil(canvas.snapDisplay)
        flags(command: true)
        assertCenter(24, 80)
        XCTAssertNil(canvas.snapDisplay)
        drag(23, 80)
        assertCenter(20, 80)
        release()
        doc.undoManager.undo()
        assertCenter(100, 80)
        XCTAssertFalse(doc.undoManager.canUndo)
    }

    func testDisabledSnappingMovesFreely() async throws {
        try await open(.content, enabled: false)
        XCTAssertEqual(doc.alphaBounds.pendingCount, 0)
        press()
        drag(23, 13)
        assertCenter(23, 13)
        XCTAssertNil(canvas.snapDisplay)
        release()
    }

    func testEscapeAndFocusLossRemoveLines() async throws {
        try await open(.full)
        press()
        drag(23, 80)
        XCTAssertNotNil(canvas.snapDisplay)
        canvas.cancelOperation(nil)
        XCTAssertNil(canvas.snapDisplay)
        assertCenter(100, 80)
        XCTAssertFalse(doc.isDirty)
        press()
        drag(23, 80)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        for _ in 0..<100 where canvas.isTransforming { await Task.yield() }
        XCTAssertNil(canvas.snapDisplay)
        assertCenter(20, 80)
    }

    func testScalingAndRotatingDoNotSnap() async throws {
        try await open(.full)
        // Top right corner at 120, 90: dragging it close to the canvas edge.
        canvas.surface.mouseDown(with: mouse(.leftMouseDown, SIMD2(120, 90)))
        drag(397, 228)
        XCTAssertNil(canvas.snapDisplay)
        let t = try XCTUnwrap(doc.state.workingModel.layers[1].imageTransform).native()
        XCTAssertNotEqual(t.point(SIMD2(0.5, 0.5)).x, 400, accuracy: 0.5)
        release()
    }

    func testReplacingTheImageAnalysesTheNewContentAndUndoReusesTheOld() async throws {
        let calls = Counter()
        try await open(
            .content,
            analyze: {
                calls.add()
                return try await WSSAlphaAnalyzer.shared.content(of: $0)
            })
        await doc.alphaBounds.waitForAnalyses()
        var opaque = cutout()
        for index in stride(from: 3, to: opaque.count, by: 4) { opaque[index] = 255 }
        let file = helper.root.appendingPathComponent("replacement.png")
        try helper.fixtures.png(opaque, width: 40, height: 20).write(to: file)
        doc.chooseImageFile = { file }
        await doc.chooseImage(replacing: layer)
        func refresh() async {
            XCTAssertTrue(doc.activateTransformMode(layer))
            canvas.update(doc, zoom: 1)
            await canvas.surface.preparationTask?.value
            canvas.update(doc, zoom: 1)
            await doc.alphaBounds.waitForAnalyses()
        }
        await refresh()
        XCTAssertEqual(calls.value, 2)
        press()
        drag(23, 80)
        assertCenter(20, 80)
        release()
        doc.undoManager.undo()
        doc.undoManager.undo()
        await refresh()
        XCTAssertEqual(calls.value, 2)
        press()
        drag(13, 80)
        assertCenter(10, 80)
        release()
    }

    func testSnappingChangesOnlyTheCenterAndNoFiles() async throws {
        let before = try helper.snapshot()
        try await open(.content)
        await doc.alphaBounds.waitForAnalyses()
        let original = doc.state.workingModel
        press()
        drag(14, 80)
        release()
        var expected = original
        guard case .image(var image) = expected.layers[1].content else { return XCTFail("image") }
        image.transform.center = center
        expected.layers[1].content = .image(image)
        XCTAssertEqual(doc.state.workingModel, expected)
        XCTAssertEqual(try helper.snapshot(), before)
        doc.close()
        XCTAssertEqual(doc.alphaBounds.pendingCount, 0)
    }

    func testSettingsDefaultOnVisibleContentAndPersist() {
        let first = WSSSnappingSettings(defaults: defaults)
        XCTAssertTrue(first.enabled)
        XCTAssertEqual(first.mode, .content)
        first.enabled = false
        first.mode = .full
        let second = WSSSnappingSettings(defaults: defaults)
        XCTAssertFalse(second.enabled)
        XCTAssertEqual(second.mode, .full)
    }

    func testTextsInBothLanguages() {
        XCTAssertEqual(EditorText.snappingContent.localized(language: "de"), "Sichtbarer Inhalt")
        XCTAssertEqual(EditorText.snappingContent.localized(language: "en"), "Visible content")
        XCTAssertEqual(EditorText.snappingFull.localized(language: "de"), "Ganze Bildfläche")
        XCTAssertEqual(EditorText.snappingFull.localized(language: "en"), "Full image bounds")
        for language in ["de", "en"] {
            for text in [EditorText.snappingOnHelp, .snappingOffHelp] {
                XCTAssertTrue(text.format("Mode", language: language).contains("(Mode)"))
            }
        }
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var value: Int { lock.withLock { count } }
        func add() { lock.withLock { count += 1 } }
    }
    private final class Latch: @unchecked Sendable {
        private let lock = NSLock()
        private var opened = false
        func open() { lock.withLock { opened = true } }
        func wait() async {
            while !lock.withLock({ opened }), !Task.isCancelled { await Task.yield() }
        }
    }
}
