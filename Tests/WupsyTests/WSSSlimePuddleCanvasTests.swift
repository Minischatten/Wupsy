import AppKit
import XCTest
import simd

@testable import Wupsy

/// The puddle's handles on the editing Canvas, with real mouse events.
@MainActor final class WSSSlimePuddleCanvasTests: XCTestCase {
    private typealias Geometry = WSSCanvasInteractionGeometry

    func testRotationHandleTurnsAndResizeHandlesResize() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        do {
            try exercise(helper.doc)
        } catch {
            try await helper.tearDown()
            throw error
        }
        try await helper.tearDown()
    }

    private func exercise(_ doc: WSSEditorDocument) throws {
        try doc.addSlimePuddle()
        let id = try XCTUnwrap(doc.selection?.layer)
        let canvas = WSSCanvasScrollView(document: doc)
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = canvas
        window.makeKeyAndOrderFront(nil)
        defer {
            canvas.shutdown()
            window.close()
        }
        let height = CGFloat(doc.workingScene.height)
        func mouse(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(
                with: type, location: canvas.surface.convert(point, to: nil), modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1,
                clickCount: 1, pressure: 1)!
        }
        func drag(_ from: CGPoint, _ to: CGPoint) {
            canvas.surface.mouseDown(with: mouse(.leftMouseDown, from))
            canvas.surface.mouseDragged(with: mouse(.leftMouseDragged, to))
            canvas.surface.mouseUp(with: mouse(.leftMouseUp, to))
        }
        // Normal, very flat and already turned; in the middle and touching the edges.
        let cases: [(size: [Float], rotation: Float, center: [Float])] = [
            ([40, 28], 0, [32, 32]), ([56, 16], 0, [32, 32]), ([40, 20], 0.7, [32, 32]),
            ([40, 20], 0, [32, 54]), ([24, 16], -2.4, [15, 15]),
        ]
        for value in cases {
            try doc.changeSlimePuddle(id, name: "Placement") {
                $0.transform.size = value.size
                $0.transform.scale = [1, 1]
                $0.transform.rotation = value.rotation
                $0.transform.center = value.center
            }
            doc.select(.layer(id))
            XCTAssertTrue(doc.activateTransformMode(id))
            for zoom: CGFloat in [1, 4, 8] {
                canvas.update(doc, zoom: zoom)
                canvas.layoutSubtreeIfNeeded()
                let before = try XCTUnwrap(doc.slimePuddleLayer(id))
                let native = try before.nativeTransform()
                // The handles in the same view points the Canvas uses.
                let center = canvas.viewPoint(for: native.center)
                let top = canvas.viewPoint(for: native.point(SIMD2(0, 0.5)))
                let length = hypot(top.x - center.x, top.y - center.y)
                let knob = CGPoint(
                    x: top.x + (top.x - center.x) / length * 28,
                    y: top.y + (top.y - center.y) / length * 28)
                let label = "\(value) zoom \(zoom)"
                XCTAssertTrue(canvas.surface.bounds.contains(knob), label)

                // The round handle turns and does nothing else.
                doc.undoManager.removeAllActions()
                let radius = hypot(knob.x - center.x, knob.y - center.y)
                let angle = atan2(knob.y - center.y, knob.x - center.x) + 0.5
                let end = CGPoint(
                    x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
                drag(knob, end)
                let turned = try XCTUnwrap(doc.slimePuddleLayer(id))
                XCTAssertEqual(turned.transform.center, before.transform.center, label)
                XCTAssertEqual(turned.transform.size, before.transform.size, label)
                XCTAssertEqual(turned.transform.scale, before.transform.scale, label)
                // View Y runs down, so a turn there is a negative scene angle.
                XCTAssertEqual(
                    turned.transform.rotation, before.transform.rotation - 0.5, accuracy: 0.01,
                    label)
                doc.undoManager.undo()
                XCTAssertEqual(doc.slimePuddleLayer(id), before, label)
                doc.undoManager.redo()
                XCTAssertEqual(doc.slimePuddleLayer(id), turned, label)
                doc.undoManager.undo()

                // Every other handle keeps its action.
                let points = Geometry.handles(
                    transform: native, origin: .zero, zoom: 8, height: height,
                    allowsRotation: true, allowsEdgeScaling: true)
                XCTAssertEqual(
                    Geometry.rotationHandle(allowsRotation: true, allowsEdgeScaling: true), 8)
                XCTAssertEqual(points.count, 9)
                for (index, point) in points.enumerated() {
                    let hit = Geometry.hit(
                        point: point, scene: doc.workingScene, identity: doc.identity, selected: id,
                        origin: .zero, zoom: 8)
                    let expected: WSSCanvasHit =
                        index == 8
                        ? .rotation(id) : index < 4 ? .corner(id, index) : .edge(id, index - 4)
                    XCTAssertEqual(hit, expected, "\(label) \(index)")
                }
            }
            // The bottom edge handle, formerly drawn round, still changes the height.
            canvas.update(doc, zoom: 4)
            canvas.layoutSubtreeIfNeeded()
            let before = try XCTUnwrap(doc.slimePuddleLayer(id))
            let native = try before.nativeTransform()
            let bottom = canvas.viewPoint(for: native.point(SIMD2(0, -0.5)))
            let outward = canvas.viewPoint(for: native.point(SIMD2(0, -0.9)))
            doc.undoManager.removeAllActions()
            drag(bottom, outward)
            let resized = try XCTUnwrap(doc.slimePuddleLayer(id))
            XCTAssertEqual(resized.transform.rotation, before.transform.rotation)
            XCTAssertGreaterThan(resized.size.y, before.size.y + 1)
            XCTAssertEqual(resized.size.x, before.size.x, accuracy: 0.001)
            doc.undoManager.undo()
        }
    }

    func testHandleLayoutOfOtherLayersIsUnchanged() {
        let transform = WSSImageTransform(center: SIMD2(10, 10), size: SIMD2(20, 10))
        func count(_ rotation: Bool, _ edges: Bool) -> Int {
            Geometry.handles(
                transform: transform, origin: .zero, zoom: 1, height: 100,
                allowsRotation: rotation, allowsEdgeScaling: edges
            ).count
        }
        XCTAssertEqual(count(true, false), 5)
        XCTAssertEqual(count(false, false), 4)
        XCTAssertEqual(count(false, true), 8)
        XCTAssertEqual(Geometry.rotationHandle(allowsRotation: true, allowsEdgeScaling: false), 4)
        XCTAssertNil(Geometry.rotationHandle(allowsRotation: false, allowsEdgeScaling: true))
    }
}
