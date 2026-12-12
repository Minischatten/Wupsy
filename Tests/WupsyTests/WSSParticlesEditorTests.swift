import AppKit
import MetalKit
import XCTest

@testable import Wupsy

@MainActor final class WSSParticlesEditorTests: XCTestCase {
    private var lab: WSSEditorProjectTests!

    override func setUp() async throws {
        _ = NSApplication.shared
        lab = WSSEditorProjectTests()
        try lab.setUpWithError()
    }

    override func tearDown() async throws {
        try lab.tearDownWithError()
    }

    private func open() async throws -> WSSEditorDocument {
        let item = try lab.native()
        try Data(
            """
            {"format":"wss-scene","version":1,"title":"Particle editor",
            "canvas":{"width":960,"height":600},"layers":[
            {"image":"assets/base.png","transform":{"center":[480,300],"size":[960,600]},"composition":"replace"}
            ]}
            """.utf8
        ).write(to: item.url)
        try JSONEncoder().encode([item]).write(to: lab.root.appendingPathComponent("library.json"))
        return WSSEditorDocument(project: try await WSSEditorProjectLoader().load(item))
    }

    private func added(_ doc: WSSEditorDocument) throws -> WSSLayerID {
        try doc.addLayerFromMenu(.particles)
        return try XCTUnwrap(doc.selection?.layer)
    }

    func testEmptyWallpaperSourcesAndOneUndoForIncompatibleSettings() async throws {
        let doc = try await open()
        defer { doc.close() }
        let id = try added(doc)
        XCTAssertEqual(doc.particlesLayer(id)?.source, .scene)
        XCTAssertTrue(doc.particlesLayer(id)?.isEffective == true)
        XCTAssertNil(doc.particlesLayer(id)?.lightBand)
        try doc.renameLayer(id, to: "Authoring")
        for kind in WSSParticlesSourceKind.allCases {
            try doc.changeParticlesSource(id, to: kind)
            let current = try XCTUnwrap(doc.particlesLayer(id))
            XCTAssertEqual(WSSParticlesSourceKind(current.source), kind)
            for motion in kind.movements {
                try doc.changeParticles(id, name: "Motion") { $0.setMovement(motion) }
                XCTAssertEqual(doc.particlesLayer(id)?.motion.kind, motion)
            }
        }
        try doc.changeParticles(id, name: "Band") {
            $0.setMovement(.path)
            $0.motion.crossEnabled = true
            $0.lightBand = .init()
            $0.lightBand?.enabled = true
            $0.appearance.color = .init(red: 0.1, green: 0.4, blue: 1)
        }
        let before = try XCTUnwrap(doc.particlesLayer(id))
        try doc.changeParticlesSource(id, to: .point)
        let point = try XCTUnwrap(doc.particlesLayer(id))
        XCTAssertEqual(point.motion.kind, .stationary)
        XCTAssertFalse(point.motion.crossEnabled)
        XCTAssertNil(point.lightBand)
        XCTAssertEqual(point.appearance, before.appearance)
        XCTAssertEqual(point.seed, before.seed)
        doc.undoManager.undo()
        XCTAssertEqual(doc.particlesLayer(id), before)
        doc.undoManager.redo()
        XCTAssertEqual(doc.particlesLayer(id), point)
        try await doc.duplicateLayer(id)
        let copy = try XCTUnwrap(doc.selection?.layer)
        XCTAssertEqual(doc.particlesLayer(copy), point)
        try doc.moveLayer(copy, by: -1)
        try doc.setVisibility(false, layer: copy)
        XCTAssertFalse(try XCTUnwrap(doc.particlesLayer(copy)).visible)
        try doc.deleteLayer(copy)
        XCTAssertNil(doc.particlesLayer(copy))
    }

    func testPointerTransformsAndPathPenOnTheStaticCanvas() async throws {
        let doc = try await open()
        defer { doc.close() }
        let id = try added(doc)
        let canvas = WSSCanvasScrollView(document: doc)
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = canvas
        canvas.frame = window.contentRect(forFrameRect: window.frame)
        defer {
            canvas.shutdown()
            window.close()
        }

        func update() {
            canvas.update(doc, zoom: 0.7)
            canvas.layoutSubtreeIfNeeded()
        }
        update()
        let surface = try XCTUnwrap(canvas.documentView as? WSSStaticCanvasSurface)
        func event(_ type: NSEvent.EventType, _ scene: SIMD2<Float>) throws -> NSEvent {
            try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: type,
                    location: surface.convert(canvas.viewPoint(for: scene), to: nil),
                    modifierFlags: [],
                    timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                    clickCount: 1, pressure: 1))
        }
        func drag(_ start: SIMD2<Float>, _ end: SIMD2<Float>) throws {
            canvas.beginInteraction(try event(.leftMouseDown, start))
            canvas.dragInteraction(try event(.leftMouseDragged, end))
            canvas.endInteraction(try event(.leftMouseUp, end))
            update()
        }
        func click(_ point: SIMD2<Float>) throws {
            canvas.beginInteraction(try event(.leftMouseDown, point))
            canvas.endInteraction(try event(.leftMouseUp, point))
            update()
        }
        func source() throws -> WSSParticlesLayer.Source {
            try XCTUnwrap(doc.particlesLayer(id)).source
        }

        try doc.changeParticlesSource(id, to: .point)
        update()
        try drag([480, 300], [515, 325])
        try drag([539, 325], [570, 325])
        guard case .point(let center, let radius) = try source() else {
            return XCTFail("Point source")
        }
        XCTAssertEqual(center.x, 515, accuracy: 0.1)
        XCTAssertEqual(center.y, 325, accuracy: 0.1)
        XCTAssertEqual(radius, 55, accuracy: 0.1)

        try doc.changeParticlesSource(id, to: .line)
        update()
        try drag([768, 300], [795, 320])
        guard case .line(let start, let end, _) = try source() else {
            return XCTFail("Line source")
        }
        XCTAssertEqual(start.x, 192, accuracy: 0.1)
        XCTAssertEqual(end.x, 795, accuracy: 0.1)
        XCTAssertEqual(end.y, 320, accuracy: 0.1)

        try doc.changeParticlesSource(id, to: .rectangle)
        update()
        try drag([480, 300], [508, 315])
        let movedFrame = try XCTUnwrap(doc.particlesLayer(id)?.source.editorRegion)
        XCTAssertEqual(movedFrame.x, 220, accuracy: 0.1)
        try drag([508 + movedFrame.width / 2, 315], [548 + movedFrame.width / 2, 315])
        let sizedFrame = try XCTUnwrap(doc.particlesLayer(id)?.source.editorRegion)
        XCTAssertEqual(sizedFrame.width, movedFrame.width + 40, accuracy: 0.1)

        try doc.changeParticlesSource(id, to: .openPath)
        let old = try source()
        doc.beginPathDrawing(id, extending: false)
        update()
        try click([200, 200])
        XCTAssertFalse(doc.finishPathDrawing())
        XCTAssertEqual(try source(), old)
        try click([450, 450])
        try click([750, 230])
        XCTAssertTrue(doc.finishPathDrawing())
        let drawn = try source()
        XCTAssertNotEqual(drawn, old)
        doc.undoManager.undo()
        XCTAssertEqual(try source(), old)
        doc.undoManager.redo()
        XCTAssertEqual(try source(), drawn)
        doc.beginPathDrawing(id, extending: true)
        doc.choosePathDrawingEnd(atStart: false)
        update()
        try click([825, 375])
        XCTAssertTrue(doc.finishPathDrawing())
        XCTAssertEqual(doc.particlesLayer(id)?.path?.anchors.count, 4)

        doc.beginMusicNotesPathEditing(id)
        update()
        let edited = try XCTUnwrap(doc.particlesLayer(id))
        let anchor = try XCTUnwrap(edited.path?.anchors[1]).position
        let scene =
            SIMD2(edited.region.x, edited.region.y)
            + SIMD2<Float>(anchor) * SIMD2(edited.region.width, edited.region.height)
        try drag(scene, scene + SIMD2(18, -28))
        XCTAssertNotEqual(doc.particlesLayer(id)?.path, edited.path)
        doc.leaveMusicNotesPathEditing(restoreTransform: true)
        let untransformed = try source()
        try doc.transformPath(.rotate(degrees: 30), layer: id)
        try doc.transformPath(.mirrorHorizontally, layer: id)
        try doc.transformPath(.scale(x: 0.8, y: 1.2), layer: id)
        XCTAssertNotEqual(try source(), untransformed)
        doc.undoManager.removeAllActions()
        let beforeRefusal = try source()
        XCTAssertThrowsError(try doc.transformPath(.move(x: 2_000_000, y: 0), layer: id))
        XCTAssertEqual(try source(), beforeRefusal)
        XCTAssertFalse(doc.undoManager.canUndo)

        try doc.changeParticles(id, name: "Band") {
            $0.count = 0
            $0.lightBand = .init()
            $0.lightBand?.enabled = true
            $0.lightBand?.structure = .init()
            $0.lightBand?.structure?.enabled = true
        }
        update()
        await surface.preparationTask?.value
        let resources = try XCTUnwrap(surface.resources)
        let metal = try XCTUnwrap(surface.subviews.compactMap { $0 as? MTKView }.first)
        XCTAssertTrue(metal.isPaused && metal.enableSetNeedsDisplay)
        XCTAssertNotNil(resources.particles?.lightBand)
        XCTAssertTrue(try XCTUnwrap(resources.particles).populations.isEmpty)
    }

    func testSliderChangesReachPreviewAndUndoAsOneEdit() async throws {
        let doc = try await open()
        defer { doc.close() }
        let id = try added(doc)
        await doc.waitForPreview()
        let original = try XCTUnwrap(doc.particlesLayer(id))
        let population = try XCTUnwrap(doc.previewResources.particles?.populations.values.first)
        doc.undoManager.removeAllActions()
        XCTAssertTrue(doc.beginParticlesSlider(id, key: "size"))
        for size: Float in [6, 8, 14] {
            try doc.dragParticlesSlider(id, key: "size") { $0.appearance.size = size }
            XCTAssertEqual(doc.particlesLayer(id)?.appearance.size, size)
        }
        await doc.waitForPreview()
        XCTAssertTrue(doc.previewIsCurrent)
        XCTAssertTrue(doc.previewResources.particles?.populations.values.first === population)
        doc.endParticlesSlider()
        doc.undoManager.undo()
        XCTAssertEqual(doc.particlesLayer(id), original)
        XCTAssertFalse(doc.undoManager.canUndo)
        doc.undoManager.redo()
        XCTAssertEqual(doc.particlesLayer(id)?.appearance.size, 14)
    }

    func testIsolatedAuthoringScenesWhenRequested() throws {
        guard let directory = ProcessInfo.processInfo.environment["WUPSY_PRT3C_FIXTURES"] else {
            throw XCTSkip("No local particle authoring library requested")
        }
        let root = URL(fileURLWithPath: directory, isDirectory: true)
            .appendingPathComponent("scenes", isDirectory: true)
        let device = try WSSStaticTests().device()
        let scenes = try FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: nil)
        XCTAssertEqual(scenes.count, 7)
        for folder in scenes {
            let model = try WSSSceneDocumentV1.decode(
                data: Data(contentsOf: folder.appendingPathComponent("scene.wss.json")))
            let prepared = try WSSStaticResources(
                scene: model.scene(), assets: model.assetSource(root: folder), device: device)
            let frame = try WSSStaticTests().render(prepared, width: 480, height: 300, time: 0.8)
            XCTAssertEqual(frame.count, 480 * 300 * 4)
            if folder.lastPathComponent == "empty" {
                XCTAssertNil(prepared.particles)
            } else {
                XCTAssertNotNil(prepared.particles, folder.lastPathComponent)
            }
        }
    }

    func testRejectedLayerBudgetKeepsTheEditorAndUndoUnchanged() async throws {
        let doc = try await open()
        defer { doc.close() }
        for _ in 0..<WSSParticlesLayer.maximumLayers { _ = try added(doc) }
        let before = doc.state.workingModel
        doc.undoManager.removeAllActions()
        XCTAssertFalse(doc.additionWouldSucceed(.particles))
        XCTAssertThrowsError(try doc.addLayerFromMenu(.particles)) {
            XCTAssertEqual(($0 as? WSSEditorLimitError)?.limit, .particleLayers)
        }
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)
    }
}
