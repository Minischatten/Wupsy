import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

/// The sliders for whole numbers of Bubbles and Particles, moved through the accessibility
/// actions VoiceOver uses: every step changes the number, and only a limit keeps it. A step
/// is a thousandth of the range, which for the bubbles is half a bubble.
@MainActor final class WSSCountSliderTests: XCTestCase {
    private var lab: WSSEditorProjectTests!

    override func setUp() async throws {
        _ = NSApplication.shared
        enableEnhancedUserInterface()
        lab = WSSEditorProjectTests()
        try lab.setUpWithError()
    }

    override func tearDown() async throws { try lab.tearDownWithError() }

    private struct Observed<Content: View>: View {
        @ObservedObject var document: WSSEditorDocument
        @ViewBuilder let content: (WSSEditorDocument) -> Content
        var body: some View { content(document) }
    }

    /// One slider in the shown inspector and the number it sets.
    private struct Count {
        let document: WSSEditorDocument
        let slider: () -> NSObject?
        let value: () -> Int
        let set: (Int) throws -> Void
        let range: ClosedRange<Int>

        /// One accessibility step, after the slider shows the number of the document.
        @MainActor func step(up: Bool) async throws -> Int {
            let span = Double(range.upperBound - range.lowerBound)
            let expected = Double(value() - range.lowerBound) / span
            for attempt in 0... {
                let shown = slider()?.value(forKey: "accessibilityValue") as? NSNumber
                if let shown, abs(shown.doubleValue - expected) < 1e-6 { break }
                guard attempt < 400 else {
                    throw WSSSceneError.invalid("slider shows \(shown as Any)")
                }
                try await Task.sleep(for: .milliseconds(2))
            }
            let name = up ? "accessibilityPerformIncrement" : "accessibilityPerformDecrement"
            _ = try XCTUnwrap(slider()).perform(NSSelectorFromString(name))
            await Task.yield()
            return value()
        }
    }

    private func nodes(_ any: Any, _ depth: Int = 0) -> [NSObject] {
        guard depth < 60, let object = any as? NSObject else { return [] }
        let children =
            object.responds(to: #selector(NSAccessibilityProtocol.accessibilityChildren))
            ? object.value(forKey: "accessibilityChildren") as? [Any] ?? [] : []
        return [object] + children.flatMap { nodes($0, depth + 1) }
    }

    private func open() async throws -> WSSEditorDocument {
        WSSEditorDocument(project: try await WSSEditorProjectLoader().load(lab.native()))
    }

    private func withCount(
        title: String, range: ClosedRange<Int>, document: WSSEditorDocument,
        value: @escaping () -> Int, set: @escaping (Int) throws -> Void,
        controls: @escaping (WSSEditorDocument) -> some View,
        _ body: (Count) async throws -> Void
    ) async throws {
        let host = NSHostingView(
            rootView: Observed(document: document) {
                controls($0).frame(width: 330, height: 3000, alignment: .top)
            })
        let window = NSWindow(
            contentRect: NSRect(x: 40, y: 40, width: 330, height: 3000), styleMask: .titled,
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(100))
        func find() -> NSObject? {
            nodes(host).first {
                $0.value(forKey: "accessibilityRole") as? String == "AXSlider"
                    && $0.value(forKey: "accessibilityLabel") as? String == title
            }
        }
        // The element stays while the inspector does; looking for it every time is slow.
        let element = try XCTUnwrap(find(), title)
        try await body(
            .init(
                document: document, slider: { element }, value: value, set: set, range: range))
        XCTAssertTrue(find() === element, title)
    }

    private func bubbles(
        slots: Bool, others: Int = 0, _ body: (Count) async throws -> Void
    ) async throws {
        let document = try await open()
        defer { document.close() }
        if others > 0 {
            try document.addBubbles()
            try document.changeBubbles(XCTUnwrap(document.selection?.layer), name: "Others") {
                $0.slots = others
            }
        }
        try document.addBubbles()
        let id = try XCTUnwrap(document.selection?.layer)
        try document.changeBubbles(id, name: "End") { $0.end = .tearDroplets }
        let path: WritableKeyPath<WSSBubblesConfiguration, Int> =
            slots ? \.slots : \.dropletCount
        try await withCount(
            title: WSSBubblesText.text(slots ? "slots" : "dropletCount"),
            range: slots
                ? WSSBubblesConfiguration.slotRange : WSSBubblesConfiguration.dropletRange,
            document: document, value: { document.bubblesLayer(id)!.bubbles[keyPath: path] },
            set: { value in
                try document.changeBubbles(id, name: "Set") { $0[keyPath: path] = value }
            },
            controls: {
                WSSBubblesParameterControls(document: $0, layer: id, expandsGroups: true)
            }, body)
    }

    private func particles(_ body: (Count) async throws -> Void) async throws {
        let document = try await open()
        defer { document.close() }
        try document.addLayerFromMenu(.particles)
        let id = try XCTUnwrap(document.selection?.layer)
        try await withCount(
            title: WSSParticlesText.text("count"), range: 0...WSSParticlesLayer.maximumCount,
            document: document, value: { document.particlesLayer(id)!.count },
            set: { value in
                try document.changeParticles(id, name: "Set") { $0.count = value }
            },
            controls: {
                WSSParticlesParameterControls(document: $0, layer: id, expandsGroups: true)
            }, body)
    }

    /// From one limit to the other and back; the largest single step.
    private func sweep(_ count: Count, _ label: String) async throws -> Int {
        var largest = 0
        for up in [true, false] {
            let end = up ? count.range.upperBound : count.range.lowerBound
            try count.set(up ? count.range.lowerBound : count.range.upperBound)
            while count.value() != end {
                let before = count.value()
                let after = try await count.step(up: up)
                guard up ? after > before : after < before else {
                    XCTFail("\(label) stays at \(before) going \(up ? "up" : "down")")
                    return largest
                }
                largest = max(largest, abs(after - before))
            }
            let same = try await count.step(up: up)
            XCTAssertEqual(same, end, label)
        }
        return largest
    }

    /// The numbers to turn around at: both ends and every 17th between them, or all of them
    /// with `WUPSY_ALL_COUNTS`, which takes minutes. `testAStepAlwaysReachesAnotherNumber`
    /// covers every number without the interface.
    private func turns(_ count: Count) -> [Int] {
        let every = ProcessInfo.processInfo.environment["WUPSY_ALL_COUNTS"] == nil ? 17 : 1
        let range = count.range
        return Array(stride(from: range.lowerBound, to: range.upperBound, by: every))
            + [range.upperBound - 1, range.upperBound]
    }

    /// Up, down, down, up around each of the numbers.
    private func turnAround(_ count: Count, _ values: [Int], _ label: String) async throws {
        for start in values {
            try count.set(start)
            for up in [true, false, false, true] {
                let before = count.value()
                let after = try await count.step(up: up)
                if before == (up ? count.range.upperBound : count.range.lowerBound) {
                    XCTAssertEqual(after, before, label)
                } else {
                    XCTAssertTrue(
                        up ? after > before : after < before,
                        "\(label) from \(start): \(before) to \(after), up \(up)")
                }
            }
        }
    }

    func testEveryStepChangesTheNumberOfBubbles() async throws {
        try await bubbles(slots: true) { count in
            let largest = try await sweep(count, "slots")
            XCTAssertEqual(largest, 1)
        }
    }

    func testTurningAroundChangesTheNumberOfBubbles() async throws {
        try await bubbles(slots: true) { count in
            try await turnAround(count, turns(count), "slots")
        }
    }

    func testEveryStepChangesTheNumberOfDroplets() async throws {
        try await bubbles(slots: false) { count in
            let largest = try await sweep(count, "droplets")
            XCTAssertEqual(largest, 1)
            try await turnAround(count, Array(count.range), "droplets")
        }
    }

    func testEveryStepChangesTheNumberOfParticles() async throws {
        try await particles { count in
            let largest = try await sweep(count, "particles")
            XCTAssertLessThanOrEqual(largest, 2)
        }
    }

    func testTurningAroundChangesTheNumberOfParticles() async throws {
        try await particles { count in
            try await turnAround(count, turns(count), "particles")
        }
    }

    /// Beside other bubble layers the slider ends at the number the scene still has free.
    func testBubblesStopAtTheFreeNumberAndUndoAndRedoStay() async throws {
        let free = 40
        try await bubbles(
            slots: true, others: WSSBubblesLayer.maximumSlotsPerScene - free
        ) { count in
            try count.set(free - 3)
            count.document.undoManager.removeAllActions()
            var values: [Int] = []
            for _ in 0..<5 { values.append(try await count.step(up: true)) }
            XCTAssertEqual(values, [free - 2, free - 1, free, free, free])
            let back = try await count.step(up: false)
            XCTAssertEqual(back, free - 1)
            // Each step is one Undo step; the two at the limit changed nothing and are none.
            let manager = count.document.undoManager
            let changed = [free - 3, free - 2, free - 1, free, free - 1]
            for expected in changed.dropLast().reversed() {
                XCTAssertTrue(manager.canUndo)
                manager.undo()
                XCTAssertEqual(count.value(), expected)
            }
            XCTAssertFalse(manager.canUndo)
            for expected in changed.dropFirst() {
                XCTAssertTrue(manager.canRedo)
                manager.redo()
                XCTAssertEqual(count.value(), expected)
            }
            XCTAssertFalse(manager.canRedo)
            let next = try await count.step(up: false)
            XCTAssertEqual(next, free - 2)
        }
    }

    /// The step logic itself, for every number and coarser and finer steps than the numbers.
    func testAStepAlwaysReachesAnotherNumber() {
        for range in [0...7, 1...512, 2...12, 0...1024, -180...180, 0...5000] {
            let exact = Double(range.lowerBound)...Double(range.upperBound)
            let span = exact.upperBound - exact.lowerBound
            func step(_ value: Double, up: Bool) -> Double {
                let position = (value - exact.lowerBound) / span
                return WSSFineSliderPosition.value(
                    after: value, steppedTo: WSSFineSliderPosition.stepped(position, up: up),
                    in: exact, rounded: { $0.rounded() })
            }
            for value in range {
                let value = Double(value)
                if value < exact.upperBound {
                    XCTAssertGreaterThan(step(value, up: true), value, "\(range)")
                } else {
                    XCTAssertEqual(step(value, up: true), value)
                }
                if value > exact.lowerBound {
                    XCTAssertLessThan(step(value, up: false), value, "\(range)")
                } else {
                    XCTAssertEqual(step(value, up: false), value)
                }
            }
        }
    }
}
