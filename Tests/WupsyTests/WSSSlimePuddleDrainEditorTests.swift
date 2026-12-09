import AppKit
import XCTest
import simd

@testable import Wupsy

/// The drain opening of a painted puddle in the editor: its own mask, undo steps and file.
@MainActor final class WSSSlimePuddleDrainEditorTests: XCTestCase {
    private let shape = WSSSlimePuddleCustomShapeEditorTests()

    private func drainPixels(_ doc: WSSEditorDocument, _ id: WSSLayerID) throws -> WSSMaskBitmap {
        let definition = try XCTUnwrap(doc.slimePuddleLayer(id)?.drainMask)
        var source = try doc.state.workingModel.assetSource(root: doc.project.handle.root)
        source.sessionAssets = doc.state.sessionAssets
        return try WSSMaskBitmap(source.mask(for: WSSAssetID(value: definition.asset)))
    }

    func testDrainMaskLifecycleUndoExtendDuplicateSaveAndRemove() async throws {
        try await shape.withEditor { @MainActor helper, id in
            let doc = helper.doc!
            try await doc.setSlimePuddleShape(id, .custom)
            let material = try XCTUnwrap(doc.slimePuddleLayer(id))
            XCTAssertNil(material.drainMask)
            // The slime area is the default target; the opening is chosen on purpose.
            XCTAssertEqual(doc.maskManagementTarget?.slot, .puddle)
            doc.setDrainEditing(id, true)
            XCTAssertEqual(doc.maskManagementTarget?.slot, .puddleDrain)
            XCTAssertTrue(doc.maskCanvas.paintsDrain)
            XCTAssertTrue(doc.canManageMask(.create))
            XCTAssertFalse(doc.canManageMask(.replace))
            XCTAssertFalse(doc.canManageMask(.fill))
            XCTAssertFalse(doc.canManageMask(.remove))
            doc.undoManager.removeAllActions()
            try await doc.manageMask(.create)
            var layer = try XCTUnwrap(doc.slimePuddleLayer(id))
            let drain = try XCTUnwrap(layer.drainMask)
            XCTAssertEqual(drain.width, material.mask?.width)
            XCTAssertEqual(drain.height, material.mask?.height)
            XCTAssertNotEqual(drain.asset, layer.mask?.asset)
            XCTAssertEqual(layer.mask, material.mask)
            XCTAssertEqual(layer.drain, WSSSlimePuddleDrain())
            XCTAssertTrue(try drainPixels(doc, id).pixels.allSatisfy { $0 == 0 })
            doc.undoManager.undo()
            XCTAssertNil(doc.slimePuddleLayer(id)?.drainMask)
            doc.undoManager.redo()
            XCTAssertEqual(doc.slimePuddleLayer(id)?.drainMask, drain)
            XCTAssertTrue(doc.canManageMask(.remove))

            // Extending grows both masks on one grid in one undo step.
            doc.undoManager.removeAllActions()
            let before = try XCTUnwrap(doc.slimePuddleLayer(id))
            try await doc.extendSlimePuddlePaintArea(id, side: .left, by: 20)
            layer = try XCTUnwrap(doc.slimePuddleLayer(id))
            XCTAssertGreaterThan(try XCTUnwrap(layer.mask).width, before.mask!.width)
            XCTAssertEqual(layer.drainMask?.width, layer.mask?.width)
            XCTAssertEqual(layer.drainMask?.height, layer.mask?.height)
            XCTAssertNotEqual(layer.drainMask?.asset, before.drainMask?.asset)
            XCTAssertEqual(try drainPixels(doc, id).width, layer.mask?.width)
            doc.undoManager.undo()
            XCTAssertEqual(doc.slimePuddleLayer(id), before)
            XCTAssertFalse(doc.undoManager.canUndo)
            doc.undoManager.redo()
            XCTAssertEqual(doc.slimePuddleLayer(id), layer)

            // A shape switch keeps both masks; the opening applies to a painted shape only.
            try await doc.setSlimePuddleShape(id, .generated)
            XCTAssertEqual(doc.slimePuddleLayer(id)?.drainMask, layer.drainMask)
            XCTAssertNil(doc.maskManagementTarget)
            XCTAssertFalse(doc.slimePuddleLayer(id)!.drainMoves)
            try await doc.setSlimePuddleShape(id, .custom)

            // A new slime mask on another grid takes the opening along, never shifting it.
            doc.setDrainEditing(id, false)
            XCTAssertEqual(doc.maskManagementTarget?.slot, .puddle)
            let url = helper.helper.helper.root.appendingPathComponent("grid.png")
            var data = [UInt8](repeating: 255, count: 80 * 40)
            data[0] = 0
            try WSSMaskBitmap(width: 80, height: 40, uvScale: SIMD2(1, 1), pixels: Data(data))
                .encoded().write(to: url)
            try await doc.manageMask(.replace, file: url)
            let imported = try XCTUnwrap(doc.slimePuddleLayer(id))
            XCTAssertEqual(imported.mask?.width, 80)
            XCTAssertEqual(imported.drainMask?.width, 80)
            XCTAssertEqual(imported.drainMask?.height, 40)
            // The same grid again leaves the opening exactly as it is.
            try await doc.manageMask(.replace, file: url)
            let again = try XCTUnwrap(doc.slimePuddleLayer(id))
            XCTAssertEqual(again.drainMask, imported.drainMask)

            // Duplicates share the opening until one of them changes it.
            try await doc.duplicateLayer(id)
            let copy = try XCTUnwrap(doc.selection?.layer)
            XCTAssertEqual(doc.slimePuddleLayer(copy)?.drainMask, again.drainMask)

            let saved = await doc.save()
            XCTAssertTrue(saved)
            let reopened = WSSEditorDocument(
                project: try await WSSEditorProjectLoader().load(helper.helper.item))
            XCTAssertEqual(reopened.state.workingModel, doc.state.workingModel)
            reopened.close()
            await reopened.waitForDraftCleanup()

            // Removing the opening takes its settings along and leaves the area alone.
            doc.select(.layer(id))
            doc.setDrainEditing(id, true)
            try doc.changeSlimePuddle(id, name: "drain") { $0.drain.speed = 80 }
            try await doc.manageMask(.remove)
            let removed = try XCTUnwrap(doc.slimePuddleLayer(id))
            XCTAssertNil(removed.drainMask)
            XCTAssertEqual(removed.drain, WSSSlimePuddleDrain())
            XCTAssertEqual(removed.mask, again.mask)
            doc.undoManager.undo()
            XCTAssertEqual(doc.slimePuddleLayer(id)?.drain.speed, 80)
            XCTAssertNotNil(doc.slimePuddleLayer(id)?.drainMask)
            // Selecting another layer leaves the drain mode.
            doc.select(.layer(copy))
            XCTAssertNil(doc.drainEditLayer)
        }
    }

    func testStrokesPaintOnlyTheChosenMaskAndUndoSeparately() async throws {
        try await shape.withEditor { @MainActor helper, id in
            let doc = helper.doc!
            let canvas = WSSCanvasScrollView(document: doc)
            let window = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 640, height: 640),
                styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = canvas
            window.makeKeyAndOrderFront(nil)
            defer {
                canvas.shutdown()
                window.close()
            }
            try await doc.setSlimePuddleShape(id, .custom)
            let session = doc.maskCanvas
            await session.waitForBrushActivation()
            canvas.update(doc, zoom: 8)
            canvas.layoutSubtreeIfNeeded()
            let native = try XCTUnwrap(doc.slimePuddleLayer(id)).nativeTransform()
            @MainActor func mouse(_ type: NSEvent.EventType, _ local: SIMD2<Float>) -> NSEvent {
                NSEvent.mouseEvent(
                    with: type,
                    location: canvas.surface.convert(
                        canvas.viewPoint(for: native.point(local)), to: nil),
                    modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            }
            @MainActor func stroke(_ from: SIMD2<Float>, _ to: SIMD2<Float>) async {
                canvas.surface.mouseDown(with: mouse(.leftMouseDown, from))
                canvas.surface.mouseDragged(with: mouse(.leftMouseDragged, to))
                canvas.surface.mouseUp(with: mouse(.leftMouseUp, to))
                await session.waitForFinish()
            }
            session.setDiameter(6)
            await stroke(SIMD2(-0.4, 0.2), SIMD2(0.3, 0.2))
            let material = try await shape.pixels(doc, id)
            XCTAssertTrue(material.pixels.contains(255))

            // The opening starts empty on the grid of the area and is painted on its own.
            doc.setDrainEditing(id, true)
            // Switching to the opening makes the empty mask for the brush.
            await session.waitForBrushActivation()
            await session.waitForLoad()
            XCTAssertNotNil(doc.slimePuddleLayer(id)?.drainMask)
            XCTAssertTrue(session.brushEnabled)
            doc.undoManager.removeAllActions()
            let before = try XCTUnwrap(doc.slimePuddleLayer(id))
            await stroke(SIMD2(-0.2, -0.2), SIMD2(0.2, -0.2))
            let opening = try drainPixels(doc, id)
            XCTAssertTrue(opening.pixels.contains(255))
            let after = try XCTUnwrap(doc.slimePuddleLayer(id))
            XCTAssertEqual(after.mask, before.mask)
            XCTAssertNotEqual(after.drainMask, before.drainMask)
            let untouched = try await shape.pixels(doc, id)
            XCTAssertEqual(untouched.pixels, material.pixels)
            doc.undoManager.undo()
            XCTAssertEqual(doc.slimePuddleLayer(id), before)
            XCTAssertFalse(doc.undoManager.canUndo)
            doc.undoManager.redo()
            XCTAssertEqual(doc.slimePuddleLayer(id), after)
            await session.waitForLoad()
            session.setEraser(true)
            let painted = try drainPixels(doc, id).pixels.filter { $0 > 0 }.count
            await stroke(SIMD2(-0.2, -0.2), SIMD2(0.2, -0.2))
            // The eraser, like the brush, only touches the chosen mask.
            XCTAssertLessThan(
                try drainPixels(doc, id).pixels.filter { $0 > 0 }.count,
                painted)
            let stillThere = try await shape.pixels(doc, id)
            XCTAssertEqual(stillThere.pixels, material.pixels)
            session.setEraser(false)
        }
    }
}
