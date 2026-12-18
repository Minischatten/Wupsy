import AppKit
import OSLog
import XCTest

@testable import Wupsy

/// A notice above a slider must not disappear while that slider is dragged: removing it
/// moves the slider away from the mouse. Real editor windows and real mouse events: the
/// mouse down starts the slider's own tracking, which receives the drags and the mouse up
/// posted one by one from a timer in the tracking run loop mode. Positions are sampled in
/// window coordinates before, during and after the drag. Synthetic scenes only.
@MainActor final class WSSInspectorNoticeSliderTests: XCTestCase {
    let base = WSSParticlesSourceNoticeTests()
    var windows: WSSFrameNoticePreviewGeometryTests { base.windows }

    override func setUp() async throws {
        _ = NSApplication.shared
        enableEnhancedUserInterface()
    }

    // MARK: Inspector

    func header(_ window: NSWindow, _ title: String) -> NSObject? {
        base.elements(window).first {
            $0.role == NSAccessibility.Role.disclosureTriangle.rawValue && $0.label.contains(title)
        }?.object
    }

    func expand(_ window: NSWindow, _ section: String) async throws {
        let title = WSSParticlesText.text("section." + section)
        let object = try XCTUnwrap(header(window, title), "no group \(title)")
        if (object.value(forKey: "accessibilityValue") as? NSNumber)?.boolValue != true {
            _ = object.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
            try await base.settle(window)
        }
    }

    /// The slider of the Particles value `key` in window coordinates. The inspector's
    /// sliders are drawn by SwiftUI itself, without a native slider view; the
    /// accessibility element has the frame of the drawn slider.
    func slider(_ window: NSWindow, _ key: String, unit: String = "pixels") throws -> NSRect {
        let title =
            WSSParticlesText.text(key) + " (" + WSSParticlesText.text("unit." + unit) + ")"
        let found = base.elements(window).filter {
            $0.role == NSAccessibility.Role.slider.rawValue && $0.label == title
        }
        XCTAssertEqual(found.count, 1, title)
        return try base.frame(try XCTUnwrap(found.first, "no slider \(title)").object, window)
    }

    struct Sample: CustomStringConvertible {
        var step: String
        var slider: NSRect
        var mouse: NSPoint
        var value: Float
        var notice: Bool
        var revision: UInt64
        var mouseOnSlider: Bool { slider.insetBy(dx: -2, dy: -2).contains(mouse) }
        var description: String {
            String(
                format:
                    "%@: slider (%.1f, %.1f, %.1f × %.1f), mouse (%.1f, %.1f) %@, value %.3f, notice %@, revision %llu",
                step, slider.minX, slider.minY, slider.width, slider.height, mouse.x, mouse.y,
                mouseOnSlider ? "on slider" : "OFF slider", value, notice ? "shown" : "gone",
                revision)
        }
    }

    func event(_ type: NSEvent.EventType, _ point: NSPoint, _ window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1))
    }

    /// Presses at `start` (window coordinates), moves the mouse by `offsets` one after
    /// another and releases it; the window is sampled after every event.
    func drag(
        _ editor: WSSEditorDocument, _ window: NSWindow, key: String, unit: String = "pixels",
        value: () -> Float,
        start: NSPoint, offsets: [CGFloat], layer: WSSLayerID, release: Bool = true
    ) async throws -> [Sample] {
        func sample(_ step: String, _ mouse: NSPoint) throws -> Sample {
            window.contentView?.layoutSubtreeIfNeeded()
            return Sample(
                step: step, slider: try slider(window, key, unit: unit), mouse: mouse,
                value: value(),
                notice: editor.fieldNotice(layer: layer, field: base.field) != nil
                    && !base.notices(window).isEmpty,
                revision: editor.state.workingRevision)
        }
        var samples = [try sample("before", start)]
        window.sendEvent(try event(.leftMouseDown, start, window))
        try await base.settle(window)
        samples.append(try sample("down", start))
        var point = start
        for (index, offset) in offsets.enumerated() {
            point = NSPoint(x: start.x + offset, y: start.y)
            window.sendEvent(try event(.leftMouseDragged, point, window))
            try await base.settle(window)
            samples.append(try sample("drag \(index + 1)", point))
        }
        if release {
            window.sendEvent(try event(.leftMouseUp, point, window))
            try await base.settle(window)
            samples.append(try sample("up", point))
        }
        return samples
    }

    // MARK: Runtime warnings

    /// SwiftUI and AppKit layout warnings this process logged since `start`.
    func runtimeWarnings(since start: Date) throws -> [String] {
        let store = try OSLogStore(scope: .currentProcessIdentifier)
        let patterns = [
            "Publishing changes from within view updates", "AttributeGraph: cycle",
            "Unable to simultaneously satisfy", "onChange(of:", "invalid view geometry",
            "Modifying state during view update",
        ]
        return try store.getEntries(at: store.position(date: start)).compactMap {
            ($0 as? OSLogEntryLog)?.composedMessage
        }.filter { message in patterns.contains { message.contains($0) } }
    }

    // MARK: Setup

    /// Opens the scene with Partikel C selected, refuses the closed path, opens the group
    /// of `key` and scrolls the slider to the bottom (`atTop` false) or the top edge of
    /// the visible inspector.
    func prepare(
        _ editor: WSSEditorDocument, _ window: NSWindow, key: String, unit: String,
        section: String, atTop: Bool = false
    ) async throws -> WSSLayerID {
        let layer = editor.identity.layers[3].id
        editor.select(.layer(layer))
        try await base.settle(window)
        try await expand(window, section)
        editor.requestParticlesSource(layer, to: .closedPath)
        try await base.settle(window)
        XCTAssertEqual(base.notices(window).count, 1)
        let scroll = try base.inspector(window)
        let document = try XCTUnwrap(scroll.documentView)
        // The inspector may still be laying out the opened group: scroll until the slider
        // is really inside the visible part.
        for _ in 0..<10 {
            var target = document.convert(try slider(window, key, unit: unit), from: nil)
            if atTop {
                // Make the slider the first visible row: the rect reaches one view height down.
                let height = scroll.contentView.bounds.height
                if document.isFlipped {
                    target.size.height = height - 4
                } else {
                    target.origin.y -= height - 4 - target.height
                    target.size.height = height - 4
                }
            }
            document.scrollToVisible(target)
            try await base.settle(window)
            if base.visible(scroll).contains(try slider(window, key, unit: unit)) { break }
        }
        XCTAssertTrue(
            base.visible(scroll).contains(try slider(window, key, unit: unit)),
            "\(key) is not scrolled into view")
        XCTAssertNotNil(editor.fieldNotice(layer: layer, field: base.field))
        return layer
    }

    /// The point on the slider that stands for `fraction` of its range. The knob travels
    /// between the two knob radii; the exact radius does not matter for the tests.
    func point(_ box: NSRect, _ fraction: CGFloat) -> NSPoint {
        NSPoint(x: box.minX + 8 + fraction * (box.width - 16), y: box.midY)
    }

    /// Everything a drag must keep: during the drag the notice and the slider position,
    /// all the time the canvas and the preview.
    func assertSteady(
        _ samples: [Sample], stage: [NSRect], _ window: NSWindow, name: String,
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        for sample in samples { print("T9d.3b \(name)", sample) }
        let pressed = samples.filter { $0.step != "up" }
        for sample in pressed {
            XCTAssertEqual(
                sample.slider, pressed[0].slider, "\(name) \(sample)", file: file, line: line)
            XCTAssertTrue(sample.notice, "\(name) \(sample)", file: file, line: line)
            XCTAssertTrue(sample.mouseOnSlider, "\(name) \(sample)", file: file, line: line)
        }
        XCTAssertEqual(try base.stage(window), stage, name, file: file, line: line)
    }

    // MARK: Tests

    /// The reported case: the size slider, pressed and moved several times, then released.
    func testDraggingASliderKeepsTheNoticeUntilRelease() async throws {
        let start = Date()
        defer { XCTAssertEqual(try? runtimeWarnings(since: start), []) }
        for size in [NSSize(width: 1400, height: 900), NSSize(width: 1000, height: 520)] {
            for atTop in [false, true] {
                try await windows.withWindow(try base.scene(), size: size) { editor, window in
                    let name = "\(Int(size.width))×\(Int(size.height)) \(atTop ? "top" : "bottom")"
                    let layer = try await prepare(
                        editor, window, key: "size", unit: "pixels", section: "appearance",
                        atTop: atTop)
                    let original = editor.state.workingModel
                    let stage = try base.stage(window)
                    let value = { editor.particlesLayer(layer)?.appearance.size ?? .nan }
                    let box = try slider(window, "size")
                    let start = point(box, CGFloat((value() - 0.5) / 31.5))
                    let samples = try await drag(
                        editor, window, key: "size", value: value, start: start,
                        offsets: [6, 14, 24, 36, 50], layer: layer)
                    try assertSteady(samples, stage: stage, window, name: name)
                    // Every move was a model change with a live preview, not deferred.
                    let revisions = samples.map(\.revision)
                    XCTAssertEqual(Set(revisions.dropFirst(2)).count, 5, "\(name) \(revisions)")
                    XCTAssertGreaterThan(samples[samples.count - 2].value, samples[0].value)
                    // Released: the notice is gone, the change is one Undo step.
                    let up = try XCTUnwrap(samples.last)
                    XCTAssertFalse(up.notice, name)
                    XCTAssertNil(editor.fieldNotice)
                    XCTAssertNil(editor.heldFieldNotice)
                    let changed = editor.state.workingModel
                    XCTAssertNotEqual(changed, original)
                    editor.undoManager.undo()
                    try await base.settle(window)
                    XCTAssertEqual(editor.state.workingModel, original, name)
                    XCTAssertFalse(editor.undoManager.canUndo, name)
                    XCTAssertTrue(base.notices(window).isEmpty, "Undo brings no notice back")
                    editor.undoManager.redo()
                    try await base.settle(window)
                    XCTAssertEqual(editor.state.workingModel, changed, name)
                    XCTAssertTrue(base.notices(window).isEmpty, "Redo brings no notice back")
                    XCTAssertEqual(try base.stage(window), stage, name)
                }
            }
        }
    }

    /// Other sliders of the inspector use the same interaction: opacity in the same group,
    /// speed in another group.
    func testOtherSlidersBehaveAlike() async throws {
        let cases:
            [(
                key: String, unit: String, section: String, value: (WSSParticlesLayer) -> Float,
                range: ClosedRange<Float>
            )] = [
                ("opacity", "percent", "appearance", { $0.appearance.opacity }, 0...1),
                ("speed", "speed", "motion", { $0.motion.speed }, 0...300),
            ]
        for item in cases {
            try await windows.withWindow(try base.scene(), size: NSSize(width: 1100, height: 640)) {
                editor, window in
                let layer = try await prepare(
                    editor, window, key: item.key, unit: item.unit, section: item.section)
                let stage = try base.stage(window)
                let value = { editor.particlesLayer(layer).map(item.value) ?? .nan }
                let box = try slider(window, item.key, unit: item.unit)
                let fraction =
                    (value() - item.range.lowerBound)
                    / (item.range.upperBound - item.range.lowerBound)
                // Moved toward the free side, so every move is a change.
                let left = fraction > 0.5
                let samples = try await drag(
                    editor, window, key: item.key, unit: item.unit, value: value,
                    start: point(box, CGFloat(fraction)),
                    offsets: [8, 18, 30].map { left ? -$0 : $0 }, layer: layer)
                try assertSteady(samples, stage: stage, window, name: item.key)
                XCTAssertFalse(try XCTUnwrap(samples.last).notice, item.key)
            }
        }
    }

    /// A press that changes nothing keeps the notice after release.
    func testAPressWithoutChangeKeepsTheNotice() async throws {
        try await windows.withWindow(try base.scene(), size: NSSize(width: 1400, height: 900)) {
            editor, window in
            let layer = editor.identity.layers[3].id
            // The smallest size: pressing at the left end of the slider keeps it.
            editor.select(.layer(layer))
            try editor.changeParticles(layer, name: "Size") { $0.appearance.size = 0.5 }
            editor.undoManager.removeAllActions()
            _ = try await prepare(
                editor, window, key: "size", unit: "pixels", section: "appearance")
            let model = editor.state.workingModel
            let revision = editor.state.workingRevision
            let stage = try base.stage(window)
            let value = { editor.particlesLayer(layer)?.appearance.size ?? .nan }
            let box = try slider(window, "size")
            let samples = try await drag(
                editor, window, key: "size", value: value,
                start: NSPoint(x: box.minX + 2, y: box.midY), offsets: [-1, 0], layer: layer)
            try assertSteady(samples, stage: stage, window, name: "unchanged")
            XCTAssertEqual(editor.state.workingModel, model)
            XCTAssertEqual(editor.state.workingRevision, revision)
            XCTAssertTrue(try XCTUnwrap(samples.last).notice, "an unchanged press keeps it")
            XCTAssertNil(editor.heldFieldNotice)
            XCTAssertFalse(editor.undoManager.canUndo)
            // The same through the document entry points the slider calls.
            XCTAssertTrue(editor.beginParticlesSlider(layer, key: "size"))
            XCTAssertNotNil(editor.heldFieldNotice)
            editor.endParticlesSlider()
            XCTAssertNil(editor.heldFieldNotice)
            XCTAssertNotNil(editor.fieldNotice(layer: layer, field: base.field))
        }
    }

    /// An interaction that ends without a mouse up: another layer, or the window losing
    /// focus. No notice stays held.
    func testCancelledInteractionsReleaseTheNotice() async throws {
        for ending in ["layer", "focus"] {
            try await windows.withWindow(try base.scene(), size: NSSize(width: 1400, height: 900)) {
                editor, window in
                let layer = try await prepare(
                    editor, window, key: "size", unit: "pixels", section: "appearance")
                let value = { editor.particlesLayer(layer)?.appearance.size ?? .nan }
                let box = try slider(window, "size")
                let samples = try await drag(
                    editor, window, key: "size", value: value,
                    start: point(box, CGFloat((value() - 0.5) / 31.5)), offsets: [10, 20],
                    layer: layer, release: false)
                XCTAssertTrue(try XCTUnwrap(samples.last).notice, ending)
                XCTAssertNotNil(editor.heldFieldNotice)
                switch ending {
                case "layer":
                    editor.select(.layer(editor.identity.layers[1].id))
                default:
                    NotificationCenter.default.post(
                        name: NSWindow.didResignKeyNotification, object: window)
                }
                try await base.settle(window)
                XCTAssertNil(editor.heldFieldNotice, ending)
                XCTAssertNil(editor.fieldNotice, ending)
                XCTAssertTrue(base.notices(window).isEmpty, ending)
                window.sendEvent(
                    try event(.leftMouseUp, try XCTUnwrap(samples.last).mouse, window))
                try await base.settle(window)
                XCTAssertNil(editor.fieldNotice, ending)
                XCTAssertNil(editor.particlesSlider == nil ? nil : "still dragging", ending)
            }
        }
    }
}
