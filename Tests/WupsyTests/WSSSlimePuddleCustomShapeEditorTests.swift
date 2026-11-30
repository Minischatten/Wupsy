import AppKit
import XCTest
import simd

@testable import Wupsy

/// Painting a puddle shape in the editor, with real mouse events on the Canvas.
@MainActor final class WSSSlimePuddleCustomShapeEditorTests: XCTestCase {
    private func withEditor(
        _ body: @MainActor (WSSMaskEditingTests, WSSLayerID) async throws -> Void
    ) async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        do {
            try helper.doc.addSlimePuddle()
            let id = try XCTUnwrap(helper.doc.selection?.layer)
            try helper.doc.changeSlimePuddle(id, name: "Placement") {
                $0.transform.center = [32, 32]
                $0.transform.size = [40, 24]
                $0.transform.scale = [1.2, 1]
                $0.transform.rotation = 0.5
            }
            try await body(helper, id)
        } catch {
            try await helper.tearDown()
            throw error
        }
        try await helper.tearDown()
    }

    private func pixels(_ doc: WSSEditorDocument, _ id: WSSLayerID) async throws -> WSSMaskBitmap {
        let target = WSSMaskTarget(sessionID: doc.state.sessionID, layerID: id, slot: .puddle)
        // A hidden shape still has its mask file.
        let layer = try XCTUnwrap(doc.slimePuddleLayer(id))
        let definition = try XCTUnwrap(layer.mask)
        var source = try doc.state.workingModel.assetSource(root: doc.project.handle.root)
        source.sessionAssets = doc.state.sessionAssets
        _ = target
        return try WSSMaskBitmap(source.mask(for: WSSAssetID(value: definition.asset)))
    }

    private func value(_ mask: WSSMaskBitmap, _ x: Int, _ y: Int) -> UInt8 {
        mask.pixels[y * mask.width + x]
    }

    func testShapeModesKeepTheirDataAsSingleUndoSteps() async throws {
        try await withEditor { @MainActor helper, id in
            let doc = helper.doc!
            // A new puddle keeps the generated shape.
            let generated = try XCTUnwrap(doc.slimePuddleLayer(id))
            XCTAssertEqual(generated.shape, .generated)
            XCTAssertNil(generated.mask)
            XCTAssertTrue(doc.activateTransformMode(id))
            doc.undoManager.removeAllActions()
            try await doc.setSlimePuddleShape(id, .custom)
            await doc.maskCanvas.waitForBrushActivation()
            XCTAssertTrue(doc.maskCanvas.brushEnabled)
            XCTAssertTrue(doc.activeCanvasPaint === doc.maskCanvas)
            XCTAssertNil(doc.transformModeLayer)
            let custom = try XCTUnwrap(doc.slimePuddleLayer(id))
            XCTAssertEqual(custom.shape, .custom)
            XCTAssertEqual(custom.transform, generated.transform)
            XCTAssertEqual(custom.configuration, generated.configuration)
            XCTAssertEqual(custom.mask?.width, 48)
            XCTAssertEqual(custom.mask?.height, 24)
            let mask = try await self.pixels(doc, id)
            XCTAssertTrue(mask.pixels.allSatisfy { $0 == 0 })
            // The empty shape has no material and takes no drops.
            var assets = try doc.state.workingModel.assetSource(root: doc.project.handle.root)
            assets.sessionAssets = doc.state.sessionAssets
            let prepared = try WSSStaticResources(
                scene: doc.state.workingModel.scene(), assets: assets,
                device: WSSStaticTests().device())
            let surface = try XCTUnwrap(
                prepared.slimePuddles[doc.state.workingModel.layers.count - 1])
            XCTAssertTrue(surface.distance.allSatisfy { $0 > 0 })
            XCTAssertTrue(surface.areas.allSatisfy { $0 == 0 })
            doc.undoManager.undo()
            XCTAssertEqual(doc.slimePuddleLayer(id), generated)
            XCTAssertFalse(doc.undoManager.canUndo)
            XCTAssertFalse(doc.maskCanvas.brushEnabled)
            doc.undoManager.redo()
            XCTAssertEqual(doc.slimePuddleLayer(id), custom)

            // An existing empty shape returns as it is.
            try await doc.setSlimePuddleShape(id, .generated)
            XCTAssertEqual(doc.slimePuddleLayer(id)?.configuration, generated.configuration)
            try await doc.setSlimePuddleShape(id, .custom)
            XCTAssertEqual(doc.slimePuddleLayer(id), custom)
            let saved = await doc.save()
            XCTAssertTrue(saved)
            let reopened = WSSEditorDocument(
                project: try await WSSEditorProjectLoader().load(helper.helper.item))
            XCTAssertEqual(reopened.state.workingModel, doc.state.workingModel)
            let kept = try XCTUnwrap(reopened.slimePuddleLayer(reopened.identity.layers.last!.id))
            XCTAssertEqual(kept.mask, custom.mask)
            reopened.close()
            await reopened.waitForDraftCleanup()

            try await doc.performMaskActionForTest(.fill)
            let filled = try XCTUnwrap(doc.slimePuddleLayer(id)?.mask)
            XCTAssertNotEqual(filled, custom.mask)
            let all = try await self.pixels(doc, id).pixels.allSatisfy { $0 == 255 }
            XCTAssertTrue(all)
            try await doc.setSlimePuddleShape(id, .generated)
            XCTAssertEqual(doc.slimePuddleLayer(id)?.mask, filled)
            XCTAssertNil(doc.maskManagementTarget)
            try await doc.setSlimePuddleShape(id, .custom)
            XCTAssertEqual(doc.slimePuddleLayer(id)?.mask, filled)
            XCTAssertTrue(doc.canManageMask(.clear))
            XCTAssertFalse(doc.canManageMask(.remove))
            XCTAssertFalse(doc.canManageMask(.create))
        }
    }

    func testPaintingOnTheCanvasLeavesTransformAndOtherLayersAlone() async throws {
        try await withEditor { @MainActor helper, id in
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
            XCTAssertTrue(doc.activateTransformMode(id))
            let session = doc.maskCanvas
            // The first switch turns the brush on; painting can start at once.
            try await doc.setSlimePuddleShape(id, .custom)
            await session.waitForBrushActivation()
            XCTAssertTrue(session.brushEnabled)
            XCTAssertTrue(session.showsMask)
            XCTAssertNil(doc.transformModeLayer)

            let layer = try XCTUnwrap(doc.slimePuddleLayer(id))
            let native = try layer.nativeTransform()
            @MainActor func mouse(
                _ type: NSEvent.EventType, _ local: SIMD2<Float>, _ flags: NSEvent.ModifierFlags
            ) -> NSEvent {
                NSEvent.mouseEvent(
                    with: type,
                    location: canvas.surface.convert(
                        canvas.viewPoint(for: native.point(local)), to: nil),
                    modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            }
            // Local positions of the rectangle, -0.5…0.5, Y up.
            @MainActor func stroke(
                _ from: SIMD2<Float>, _ to: SIMD2<Float>,
                flags: NSEvent.ModifierFlags = []
            ) async {
                canvas.surface.mouseDown(with: mouse(.leftMouseDown, from, flags))
                canvas.surface.mouseDragged(with: mouse(.leftMouseDragged, to, flags))
                canvas.surface.mouseUp(with: mouse(.leftMouseUp, to, flags))
                await session.waitForFinish()
            }
            for zoom: CGFloat in [4, 8, 13] {
                canvas.update(doc, zoom: zoom)
                canvas.layoutSubtreeIfNeeded()
                try await doc.performMaskActionForTest(.clear)
                await session.waitForLoad()
                session.setDiameter(6)
                doc.undoManager.removeAllActions()
                let before = try XCTUnwrap(doc.slimePuddleLayer(id))
                // One fast movement along the upper left part, from near a corner.
                await stroke(SIMD2(-0.45, 0.3), SIMD2(0.2, 0.3))
                var mask = try await self.pixels(doc, id)
                // Row 0 is the top: local y 0.3 lies at 20 % of the height.
                for x in 4...32 {
                    XCTAssertEqual(self.value(mask, x, 4), 255, "\(zoom) \(x)")
                }
                XCTAssertEqual(self.value(mask, 20, 14), 0)
                // The brush is round in scene pixels although the mask is stretched.
                XCTAssertEqual(self.value(mask, 20, 6), 255)
                XCTAssertEqual(self.value(mask, 20, 9), 0)
                let after = try XCTUnwrap(doc.slimePuddleLayer(id))
                XCTAssertEqual(after.transform, before.transform)
                XCTAssertEqual(doc.selection, .layer(id))
                XCTAssertNil(doc.canvasTransform)
                XCTAssertTrue(session.brushEnabled)
                doc.undoManager.undo()
                XCTAssertEqual(doc.slimePuddleLayer(id), before)
                XCTAssertFalse(doc.undoManager.canUndo)
                doc.undoManager.redo()
                XCTAssertEqual(doc.slimePuddleLayer(id), after)
                await session.waitForLoad()
                await stroke(SIMD2(-0.1, 0.45), SIMD2(-0.1, 0.05), flags: .option)
                mask = try await self.pixels(doc, id)
                XCTAssertEqual(self.value(mask, 19, 4), 0, "\(zoom)")
                XCTAssertEqual(self.value(mask, 8, 4), 255)
                // The chosen eraser works without Option.
                session.setEraser(true)
                await stroke(SIMD2(-0.33, 0.45), SIMD2(-0.33, 0.05))
                mask = try await self.pixels(doc, id)
                XCTAssertEqual(self.value(mask, 8, 4), 0)
                session.setEraser(false)
            }
            // The canvas ends up with the surface of the last mask.
            canvas.update(doc, zoom: 13)
            while let task = canvas.surface.preparationTask { await task.value }
            let path = try XCTUnwrap(doc.slimePuddleLayer(id)?.mask?.asset)
            let index = doc.state.workingModel.layers.count - 1
            XCTAssertEqual(canvas.surface.resources?.slimePuddles[index]?.key.mask, path)

            // Escape ends painting; the handles are available again.
            XCTAssertTrue(doc.cancelPaintInteraction())
            XCTAssertFalse(session.brushEnabled)
            XCTAssertTrue(doc.activateTransformMode(id))
            canvas.update(doc, zoom: 8)
            XCTAssertTrue(canvas.surface.showsTransformHandles)
            session.setBrush(true)
            await session.waitForBrushActivation()
            XCTAssertNil(doc.transformModeLayer)
            doc.select(.layer(doc.identity.layers[0].id))
            XCTAssertFalse(session.brushEnabled)
            XCTAssertNil(doc.activeCanvasPaint)
        }
    }

    // MARK: The frame of an empty area beside the brush

    func testEmptyAreaIsPlacedByItsHandlesWhileTheBrushStaysOn() async throws {
        try await withEditor { @MainActor helper, id in
            let doc = helper.doc!
            let canvas = WSSCanvasScrollView(document: doc)
            let window = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 900, height: 900),
                styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = canvas
            window.makeKeyAndOrderFront(nil)
            defer {
                canvas.shutdown()
                window.close()
            }
            canvas.update(doc, zoom: 8)
            let session = doc.maskCanvas
            try await doc.setSlimePuddleShape(id, .custom)
            await session.waitForBrushActivation()
            @MainActor func layer() throws -> WSSSlimePuddleLayer {
                try XCTUnwrap(doc.slimePuddleLayer(id))
            }
            // View points of a local position, -0.5…0.5, Y up.
            @MainActor func at(_ local: SIMD2<Float>) throws -> CGPoint {
                canvas.viewPoint(for: try layer().nativeTransform().point(local))
            }
            @MainActor func event(
                _ type: NSEvent.EventType, _ point: CGPoint, _ flags: NSEvent.ModifierFlags = []
            ) -> NSEvent {
                NSEvent.mouseEvent(
                    with: type, location: canvas.surface.convert(point, to: nil),
                    modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            }
            @MainActor func drag(_ from: CGPoint, _ to: CGPoint) async {
                canvas.surface.mouseDown(with: event(.leftMouseDown, from))
                canvas.surface.mouseDragged(with: event(.leftMouseDragged, to))
                canvas.surface.mouseUp(with: event(.leftMouseUp, to))
                await session.waitForFinish()
                await session.waitForLoad()
                canvas.update(doc, zoom: canvas.presentationZoom)
            }
            @MainActor func offset(_ point: CGPoint, _ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: point.x + x, y: point.y + y)
            }
            @MainActor func assertFrame(
                _ shown: Bool, _ label: String, line: UInt = #line
            ) {
                XCTAssertEqual(canvas.surface.showsTransformHandles, shown, label, line: line)
                XCTAssertEqual(doc.brushFrameLayer != nil, shown, label, line: line)
                XCTAssertTrue(session.brushEnabled, label, line: line)
            }

            for zoom: CGFloat in [8, 11] {
                try doc.changeSlimePuddle(id, name: "Placement") {
                    $0.transform.center = [32, 32]
                    $0.transform.size = [36, 22]
                    $0.transform.scale = [1, 1]
                    $0.transform.rotation = 0.3
                }
                canvas.update(doc, zoom: zoom)
                canvas.layoutSubtreeIfNeeded()
                await session.waitForLoad()
                assertFrame(true, "empty \(zoom)")
                let mask = try layer().mask

                // The frame lines move the area.
                var before = try layer()
                doc.undoManager.removeAllActions()
                var start = try at(SIMD2(0.25, -0.5))
                XCTAssertEqual(canvas.brushFrameHit(at: start), .image(id))
                await drag(start, offset(start, 3 * zoom, 0))
                var after = try layer()
                XCTAssertEqual(
                    after.transform.center[0], before.transform.center[0] + 3, accuracy: 0.1)
                XCTAssertEqual(after.size, before.size)
                XCTAssertEqual(after.mask, mask)
                assertFrame(true, "moved")
                doc.undoManager.undo()
                XCTAssertEqual(try layer(), before)
                XCTAssertFalse(doc.undoManager.canUndo)
                await session.waitForLoad()

                // All eight square handles resize, the round one turns.
                let handles: [SIMD2<Float>] =
                    WSSCanvasInteractionGeometry.corners + WSSCanvasInteractionGeometry.edges
                for local in handles {
                    before = try layer()
                    start = try at(local)
                    await drag(start, try at(local * 1.15))
                    after = try layer()
                    XCTAssertNotEqual(after.size, before.size, "\(local)")
                    XCTAssertEqual(after.mask, mask)
                    assertFrame(true, "resized \(local)")
                    doc.undoManager.undo()
                    await session.waitForLoad()
                    canvas.update(doc, zoom: zoom)
                }
                before = try layer()
                let center = canvas.viewPoint(for: try before.nativeTransform().center)
                let top = try at(SIMD2(0, 0.5))
                let reach = hypot(top.x - center.x, top.y - center.y)
                let knob = CGPoint(
                    x: top.x + (top.x - center.x) / reach * 28,
                    y: top.y + (top.y - center.y) / reach * 28)
                XCTAssertEqual(canvas.brushFrameHit(at: knob), .rotation(id))
                await drag(knob, offset(knob, 30, 0))
                XCTAssertNotEqual(try layer().transform.rotation, before.transform.rotation)
                XCTAssertEqual(try layer().size, before.size)
                XCTAssertEqual(try layer().mask, mask)
                assertFrame(true, "turned")
            }

            // Escape ends a handle drag first and leaves the brush on.
            var before = try layer()
            var start = try at(SIMD2(0.5, 0.5))
            canvas.surface.mouseDown(with: event(.leftMouseDown, start))
            canvas.surface.mouseDragged(with: event(.leftMouseDragged, offset(start, 20, -20)))
            XCTAssertNotNil(doc.canvasTransform)
            XCTAssertFalse(session.isDrawing)
            canvas.cancelOperation(nil)
            XCTAssertEqual(try layer(), before)
            XCTAssertTrue(session.brushEnabled)

            // A much larger empty area is painted at its new resolution.
            try doc.changeSlimePuddle(id, name: "Size") {
                $0.transform.center = [32, 32]
                $0.transform.size = [40, 24]
                $0.transform.scale = [1.2, 1.5]
            }
            canvas.update(doc, zoom: 8)
            canvas.layoutSubtreeIfNeeded()
            await session.waitForLoad()
            before = try layer()
            doc.undoManager.removeAllActions()
            // Painting inside paints and transforms nothing.
            session.setDiameter(6)
            await drag(try at(SIMD2(-0.2, 0)), try at(SIMD2(0.2, 0)))
            let painted = try layer()
            XCTAssertEqual(painted.transform, before.transform)
            XCTAssertEqual(painted.mask?.width, 48)
            XCTAssertEqual(painted.mask?.height, 36)
            var mask = try await self.pixels(doc, id)
            XCTAssertEqual(self.value(mask, 24, 18), 255)
            XCTAssertEqual(self.value(mask, 2, 2), 0)
            assertFrame(false, "painted")
            // With material the old handle places belong to the brush.
            XCTAssertNil(canvas.brushFrameHit(at: try at(SIMD2(0.5, 0.5))))
            await drag(try at(SIMD2(0.48, 0.45)), try at(SIMD2(0.6, 0.6)))
            XCTAssertEqual(try layer().transform, before.transform)

            doc.undoManager.undo()
            doc.undoManager.undo()
            await session.waitForLoad()
            canvas.update(doc, zoom: 8)
            assertFrame(true, "undone")
            doc.undoManager.redo()
            await session.waitForLoad()
            canvas.update(doc, zoom: 8)
            assertFrame(false, "redone")

            // Erasing everything brings the frame back.
            session.setDiameter(80)
            session.setEraser(true)
            await drag(try at(SIMD2(-0.3, 0)), try at(SIMD2(0.3, 0)))
            session.setEraser(false)
            let erased = try await self.pixels(doc, id)
            XCTAssertFalse(erased.hasMaterial)
            assertFrame(true, "erased")

            for (action, shown) in [(WSSMaskAction.fill, false), (.clear, true)] {
                try await doc.performMaskActionForTest(action)
                await session.waitForLoad()
                canvas.update(doc, zoom: 8)
                assertFrame(shown, action.rawValue)
            }
            @MainActor func file(_ value: UInt8) throws -> URL {
                let url = helper.helper.helper.root.appendingPathComponent("\(value).png")
                try WSSMaskBitmap(
                    width: 8, height: 4, uvScale: SIMD2(1, 1),
                    pixels: Data(repeating: value, count: 32)
                ).encoded().write(to: url)
                return url
            }
            for (value, shown) in [(UInt8(255), false), (0, true)] {
                try await doc.manageMask(.replace, file: file(value))
                await session.waitForLoad()
                canvas.update(doc, zoom: 8)
                assertFrame(shown, "import \(value)")
            }
            // A coarse empty import is refined by the first stroke.
            await drag(try at(SIMD2(-0.2, 0)), try at(SIMD2(0.2, 0)))
            XCTAssertEqual(try layer().mask?.width, 48)
            mask = try await self.pixels(doc, id)
            XCTAssertTrue(mask.hasMaterial)

            // A painted shape is still transformed as a whole outside the brush.
            session.setBrush(false)
            XCTAssertTrue(doc.activateTransformMode(id))
            canvas.update(doc, zoom: 8)
            XCTAssertTrue(canvas.surface.showsTransformHandles)
            before = try layer()
            start = try at(SIMD2(0, 0.5))
            canvas.surface.mouseDown(with: event(.leftMouseDown, start))
            canvas.surface.mouseDragged(with: event(.leftMouseDragged, offset(start, 0, -24)))
            canvas.surface.mouseUp(with: event(.leftMouseUp, offset(start, 0, -24)))
            XCTAssertNotEqual(try layer().size, before.size)
            XCTAssertEqual(try layer().mask, before.mask)
        }
    }

    func testSavedEmptyShapeKeepsItsFrameAfterReopening() async throws {
        try await withEditor { @MainActor helper, id in
            let doc = helper.doc!
            try await doc.setSlimePuddleShape(id, .custom)
            let saved = await doc.save()
            XCTAssertTrue(saved)
            let reopened = WSSEditorDocument(
                project: try await WSSEditorProjectLoader().load(helper.helper.item))
            let copy = reopened.identity.layers.last!.id
            reopened.select(.layer(copy))
            XCTAssertNil(reopened.brushFrameLayer)
            reopened.maskCanvas.setBrush(true)
            await reopened.maskCanvas.waitForBrushActivation()
            XCTAssertEqual(reopened.brushFrameLayer, copy)
            // Another layer type keeps its brush without a frame.
            reopened.select(.layer(reopened.identity.layers[0].id))
            XCTAssertNil(reopened.brushFrameLayer)
            reopened.close()
            await reopened.waitForDraftCleanup()
        }
    }

    func testRapidChangesNeverLeaveAnOlderSurface() async throws {
        try await withEditor { @MainActor helper, id in
            let doc = helper.doc!
            try await doc.setSlimePuddleShape(id, .custom)
            let canvas = WSSCanvasScrollView(document: doc)
            defer { canvas.shutdown() }
            for action in [WSSMaskAction.fill, .clear, .fill, .clear, .fill] {
                try await doc.performMaskActionForTest(action)
                canvas.update(doc, zoom: 4)
            }
            while let task = canvas.surface.preparationTask { await task.value }
            let index = doc.state.workingModel.layers.count - 1
            let surface = try XCTUnwrap(canvas.surface.resources?.slimePuddles[index])
            XCTAssertEqual(surface.key.mask, doc.slimePuddleLayer(id)?.mask?.asset)
            XCTAssertNotEqual(surface.area(at: SIMD2(24, 12)), 0)
        }
    }

    func testImportDuplicateExtendSaveReopenAndRevert() async throws {
        try await withEditor { @MainActor helper, id in
            let doc = helper.doc!
            try await doc.setSlimePuddleShape(id, .custom)
            @MainActor func file(_ width: Int, _ height: Int, _ name: String) throws -> URL {
                var data = [UInt8](repeating: 0, count: width * height)
                for index in 0..<data.count where index % width < width / 2 { data[index] = 255 }
                let url = helper.helper.helper.root.appendingPathComponent(name)
                try WSSMaskBitmap(
                    width: width, height: height, uvScale: SIMD2(1, 1), pixels: Data(data)
                ).encoded().write(to: url)
                return url
            }
            let original = try XCTUnwrap(doc.slimePuddleLayer(id))
            do {
                try await doc.manageMask(.replace, file: file(2049, 4, "large.png"))
                XCTFail("too large")
            } catch let error as WSSSlimePuddleError {
                XCTAssertEqual(error, .maskSize)
            }
            XCTAssertEqual(doc.slimePuddleLayer(id), original)
            try await doc.manageMask(.replace, file: file(80, 40, "half.png"))
            XCTAssertEqual(doc.slimePuddleLayer(id)?.mask?.width, 80)

            try await doc.duplicateLayer(id)
            let copy = try XCTUnwrap(doc.selection?.layer)
            XCTAssertNotEqual(copy, id)
            let shared = try XCTUnwrap(doc.slimePuddleLayer(id)?.mask)
            XCTAssertEqual(doc.slimePuddleLayer(copy)?.mask, shared)
            try await doc.performMaskActionForTest(.fill)
            XCTAssertEqual(doc.slimePuddleLayer(id)?.mask, shared)
            XCTAssertNotEqual(doc.slimePuddleLayer(copy)?.mask, shared)
            let untouched = try await self.pixels(doc, id)
            XCTAssertEqual(self.value(untouched, 60, 20), 0)

            doc.undoManager.removeAllActions()
            let before = try XCTUnwrap(doc.slimePuddleLayer(copy))
            try await doc.extendSlimePuddlePaintArea(copy, side: .left, by: 20)
            let extended = try XCTUnwrap(doc.slimePuddleLayer(copy))
            XCTAssertGreaterThan(extended.size.x, before.size.x + 19)
            XCTAssertGreaterThan(try XCTUnwrap(extended.mask).width, before.mask!.width)
            doc.undoManager.undo()
            XCTAssertEqual(doc.slimePuddleLayer(copy), before)
            XCTAssertFalse(doc.undoManager.canUndo)
            doc.undoManager.redo()
            XCTAssertEqual(doc.slimePuddleLayer(copy), extended)

            let saved = await doc.save()
            XCTAssertTrue(saved)
            let reopened = WSSEditorDocument(
                project: try await WSSEditorProjectLoader().load(helper.helper.item))
            XCTAssertEqual(reopened.state.workingModel, doc.state.workingModel)
            let count = reopened.state.workingModel.layers.count
            XCTAssertNotNil(reopened.previewResources.slimePuddles[count - 1])
            reopened.close()
            await reopened.waitForDraftCleanup()

            try await doc.performMaskActionForTest(.clear)
            XCTAssertNotEqual(doc.slimePuddleLayer(copy), extended)
            doc.revert()
            XCTAssertEqual(doc.state.workingModel, doc.state.savedModel)
            doc.select(.layer(copy))
            try doc.deleteSelection()
            XCTAssertNil(doc.slimePuddleLayer(copy))
            XCTAssertNotNil(doc.slimePuddleLayer(id))
        }
    }
}

extension WSSEditorDocument {
    fileprivate func performMaskActionForTest(_ action: WSSMaskAction) async throws {
        try await manageMask(action)
    }
}
