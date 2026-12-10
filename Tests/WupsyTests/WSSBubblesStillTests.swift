import AppKit
import MetalKit
import XCTest
import simd

@testable import Wupsy

/// The resting picture of bubbles on the large editor canvas. Synthetic projects in isolated
/// folders only.
@MainActor final class WSSBubblesStillTests: XCTestCase {
    private var lab: WSSEditorProjectTests!
    override func setUp() async throws {
        lab = WSSEditorProjectTests()
        try lab.setUpWithError()
    }
    override func tearDown() async throws {
        try lab.tearDownWithError()
        lab = nil
    }

    private func open() async throws -> WSSEditorDocument {
        let item = try lab.native()
        let layer: [String: Any] = [
            "image": "assets/base.png",
            "transform": ["center": [128, 128], "size": [256, 256]], "composition": "replace",
        ]
        let json: [String: Any] = [
            "format": "wss-scene", "version": 1, "title": "Still bubbles",
            "canvas": ["width": 256, "height": 256], "layers": [layer],
        ]
        try JSONSerialization.data(withJSONObject: json).write(to: item.url)
        // A checkerboard, so that refraction has something to bend.
        var pixels: [UInt8] = []
        for y in 0..<64 {
            for x in 0..<64 {
                let value: UInt8 = (x / 4 + y / 4) % 2 == 0 ? 40 : 110
                pixels += [value, value, value, 255]
            }
        }
        try WSSNativeSceneTests().png(pixels, width: 64, height: 64).write(
            to: URL(fileURLWithPath: item.root).appendingPathComponent("assets/base.png"))
        let storage = lab.root.appendingPathComponent("library.json")
        try JSONEncoder().encode([item]).write(to: storage)
        let project = try await WSSEditorProjectLoader().load(item)
        return WSSEditorDocument(project: project)
    }

    private func configuration(_ source: WSSBubblesSource = .scene) -> WSSBubblesConfiguration {
        var c = WSSBubblesConfiguration()
        c.source = source
        c.slots = 40
        c.sizeMin = 6
        c.sizeMax = 18
        c.regionX = 20
        c.regionY = 30
        c.regionWidth = 90
        c.regionHeight = 60
        c.sourceX = 128
        c.sourceY = 100
        c.lineLength = 150
        c.lineAngle = 30
        c.spread = 4
        return c
    }

    private let canvas = SIMD2<Double>(256, 256)

    private func positions(_ frame: WSSBubblesModel.Frame) -> [SIMD2<Double>] {
        frame.bubbles.map { SIMD2(Double($0.a.x), Double($0.a.y)) }
    }

    /// The canvas picture of the working document, as the large canvas prepares and draws it.
    private func picture(_ doc: WSSEditorDocument, time: Double = 0) async throws -> Data {
        let resources = try await WSSStaticCanvasPreparation().prepare(
            doc.canvasModel, handle: doc.project.handle, catalog: doc.state.resourceCatalog,
            sessionAssets: doc.state.sessionAssets)
        return try WSSCloudsTests().render(resources, time: time, width: 256, height: 256).0
    }

    private func add(_ doc: WSSEditorDocument, _ source: WSSBubblesSource = .scene) throws
        -> WSSLayerID
    {
        try doc.addBubbles(seed: 7)
        let id = try XCTUnwrap(doc.selection?.layer)
        let wanted = configuration(source)
        try doc.changeBubbles(id, name: "setup") {
            var c = wanted
            c.apply($0.type)
            c.seed = $0.seed
            $0 = c
        }
        return id
    }

    func testStillBubblesRestAtTheBirthPlacesOfEverySource() throws {
        var c = configuration()
        let all = WSSBubblesModel.still(c, canvas: canvas)
        XCTAssertEqual(all.bubbles.count, 40)
        XCTAssertTrue(positions(all).allSatisfy { $0.x >= 0 && $0.x <= 256 && $0.y <= 256 })
        XCTAssertGreaterThan(Set(positions(all).map { Int($0.x / 64) }).count, 2)
        XCTAssertTrue(all.droplets.isEmpty)
        XCTAssertTrue(all.bubbles.allSatisfy { $0.a.w > 0 && $0.c.x < 0 })

        c.source = .region
        XCTAssertTrue(
            positions(WSSBubblesModel.still(c, canvas: canvas)).allSatisfy {
                (20.0...110).contains($0.x) && (30.0...90).contains($0.y)
            })

        c.source = .line
        let along = SIMD2(cos(Double.pi / 6), sin(Double.pi / 6))
        for p in positions(WSSBubblesModel.still(c, canvas: canvas)) {
            let offset = p - SIMD2(128, 100)
            XCTAssertLessThanOrEqual(abs(simd_dot(offset, along)), 75.001)
            XCTAssertLessThanOrEqual(abs(offset.x * -along.y + offset.y * along.x), 4.001)
        }

        c.source = .point
        let point = WSSBubblesModel.still(c, canvas: canvas)
        XCTAssertEqual(point.bubbles.count, 16)
        XCTAssertTrue(
            positions(point).allSatisfy { simd_distance($0, SIMD2(128, 100)) <= 27.001 })
        // The number still follows the setting.
        var counts: [Int] = []
        for slots in [1, 4, 12, 40, 100, 512] {
            c.slots = slots
            counts.append(WSSBubblesModel.still(c, canvas: canvas).bubbles.count)
        }
        XCTAssertEqual(counts, [1, 4, 9, 16, 25, 57])

        c = configuration(.mask)
        XCTAssertTrue(WSSBubblesModel.still(c, canvas: canvas).isEmpty)
        func table(_ paint: (Int, Int) -> UInt8) throws -> WSSBubblesMaskDistribution {
            var pixels = Data(count: 64 * 64)
            for y in 0..<64 { for x in 0..<64 { pixels[y * 64 + x] = paint(x, y) } }
            return try WSSBubblesMaskDistribution(
                WSSMaskBitmap(width: 64, height: 64, uvScale: SIMD2(1, 1), pixels: pixels))
        }
        XCTAssertTrue(
            WSSBubblesModel.still(c, canvas: canvas, mask: try table { _, _ in 0 }).isEmpty)
        c.slots = 500
        XCTAssertEqual(
            WSSBubblesModel.still(c, canvas: canvas, mask: try table { _, _ in 255 }).bubbles
                .count, 500)
        // Left strong, right a quarter as strong.
        let weighted = WSSBubblesModel.still(
            c, canvas: canvas,
            mask: try table { x, _ in x < 16 ? 200 : x >= 48 ? 50 : 0 })
        let left = positions(weighted).filter { $0.x <= 64 }.count
        let right = positions(weighted).filter { $0.x >= 192 }.count
        XCTAssertEqual(left + right, 500)
        XCTAssertEqual(Double(left) / 500, 0.8, accuracy: 0.06)
    }

    func testStillPictureIsReproducibleAndFollowsTheSettings() throws {
        let base = configuration()
        let picture = WSSBubblesModel.still(base, canvas: canvas)
        XCTAssertEqual(picture, WSSBubblesModel.still(base, canvas: canvas))
        var empty = base
        empty.emptyStart = true
        XCTAssertEqual(WSSBubblesModel.still(empty, canvas: canvas), picture)
        let changes: [(String, (inout WSSBubblesConfiguration) -> Void)] = [
            ("seed", { $0.seed = 99 }), ("count", { $0.slots = 41 }),
            ("size", { $0.sizeMax = 30 }), ("size spread", { $0.sizeSkew = 3 }),
            ("opacity", { $0.opacity = 0.4 }), ("depth", { $0.depthEffect = 0.9 }),
            ("wobble", { $0.wobble = 0.2 }), ("source", { $0.source = .point }),
        ]
        for (name, change) in changes {
            var c = base
            change(&c)
            XCTAssertNotEqual(WSSBubblesModel.still(c, canvas: canvas), picture, name)
        }
        var none = base
        none.opacity = 0
        XCTAssertTrue(WSSBubblesModel.still(none, canvas: canvas).isEmpty)
    }

    func testCanvasDrawsTypesAndMaterialsAndNeverMoves() async throws {
        let doc = try await open()
        defer { doc.close() }
        let without = try await picture(doc)
        let id = try add(doc)
        let decorative = try await picture(doc)
        XCTAssertNotEqual(decorative, without)
        let later = try await picture(doc, time: 47)
        XCTAssertEqual(later, decorative)
        let again = try await picture(doc)
        XCTAssertEqual(again, decorative)
        var seen = [decorative]
        for type in [WSSBubblesConfiguration.MaterialPreset.airBubble, .soap] {
            try doc.applyBubblesPreset(id, type)
            let image = try await picture(doc)
            XCTAssertFalse(seen.contains(image), "\(type)")
            seen.append(image)
        }
        let changes: [(String, (inout WSSBubblesConfiguration) -> Void)] = [
            (
                "tint",
                {
                    $0.red = 1
                    $0.green = 0.1
                    $0.blue = 0.1
                    $0.tintAmount = 1
                }
            ),
            ("rim", { $0.rimStrength = 1 }), ("dark ring", { $0.darkRing = 0.9 }),
            ("glow", { $0.glow = 1 }), ("highlight", { $0.keyLight = 0 }),
            (
                "scene refraction",
                {
                    $0.refraction = .scene
                    $0.refractionStrength = 1
                }
            ),
            ("no refraction", { $0.refraction = .none }),
            (
                "image refraction",
                {
                    $0.refraction = .image
                    $0.refractionImage = "assets/base.png"
                }
            ),
        ]
        for (name, change) in changes {
            let before = try await picture(doc)
            try doc.changeBubbles(id, name: name, change: change)
            let after = try await picture(doc)
            XCTAssertNotEqual(after, before, name)
        }
        // Undo and Redo bring the same pictures back.
        let last = try await picture(doc)
        doc.undoManager.undo()
        let previous = try await picture(doc)
        XCTAssertNotEqual(previous, last)
        doc.undoManager.redo()
        let redone = try await picture(doc)
        XCTAssertEqual(redone, last)
        // The stored document and the running preview know nothing of the resting picture.
        let stored = try doc.state.workingModel.scene()
        for case .bubbles(let layer) in stored.layers { XCTAssertFalse(layer.showsStill) }
    }

    func testLayersVisibilityOrderAndCopies() async throws {
        let doc = try await open()
        defer { doc.close() }
        let image = doc.identity.layers[0].id
        let without = try await picture(doc)
        let first = try add(doc)
        let one = try await picture(doc)
        try doc.setVisibility(false, layer: first)
        let hidden = try await picture(doc)
        XCTAssertEqual(hidden, without)
        try doc.setVisibility(true, layer: first)
        // An opaque picture above covers the bubbles, as in the wallpaper.
        try doc.moveLayer(image, to: 1)
        let covered = try await picture(doc)
        XCTAssertEqual(covered, without)
        doc.undoManager.undo()
        let uncovered = try await picture(doc)
        XCTAssertEqual(uncovered, one)
        let second = try add(doc, .region)
        let two = try await picture(doc)
        XCTAssertNotEqual(two, one)
        try await doc.duplicateLayer(second)
        let copy = try XCTUnwrap(doc.selection?.layer)
        let three = try await picture(doc)
        XCTAssertNotEqual(three, two)
        try doc.deleteLayer(copy)
        try doc.deleteLayer(second)
        let back = try await picture(doc)
        XCTAssertEqual(back, one)
        // Selecting changes nothing.
        let model = doc.canvasModel
        doc.select(.layer(image))
        doc.select(.layer(first))
        XCTAssertEqual(doc.canvasModel, model)
    }

    func testPaintedSourceChangesOnlyAfterTheStroke() async throws {
        let doc = try await open()
        defer { doc.close() }
        let without = try await picture(doc)
        let id = try add(doc, .mask)
        let unpainted = try await picture(doc)
        XCTAssertEqual(unpainted, without)
        try await doc.manageMask(.create)
        try await doc.manageMask(.clear)
        let empty = try await picture(doc)
        XCTAssertEqual(empty, without)
        let session = doc.maskCanvas
        await session.waitForLoad()
        session.setDiameter(80)
        let model = doc.canvasModel
        XCTAssertTrue(session.begin(SIMD2(64, 64), erase: false))
        session.append(SIMD2(90, 70))
        XCTAssertEqual(doc.canvasModel, model)
        session.finish(SIMD2(90, 70))
        await session.waitForFinish()
        XCTAssertNotEqual(doc.canvasModel, model)
        let painted = try await picture(doc)
        XCTAssertNotEqual(painted, without)
        // Another source keeps the mask in the document; the canvas does not read it.
        try doc.changeBubbles(id, name: "s") { $0.source = .scene }
        XCTAssertNotNil(doc.bubblesLayer(id)?.mask)
        let scene = try await picture(doc)
        XCTAssertNotEqual(scene, painted)
        try doc.changeBubbles(id, name: "s") { $0.source = .mask }
        let restored = try await picture(doc)
        XCTAssertEqual(restored, painted)
        try doc.setVisibility(false, layer: id)
        let hidden = try await picture(doc)
        XCTAssertEqual(hidden, without)
    }

    func testLargeCanvasShowsBubblesWithoutRunningARenderLoop() async throws {
        _ = NSApplication.shared
        let doc = try await open()
        defer { doc.close() }
        let id = try add(doc, .region)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scroll = WSSCanvasScrollView(document: doc)
        window.contentView = scroll
        scroll.frame = CGRect(x: 0, y: 0, width: 600, height: 500)
        scroll.update(doc, zoom: 1.5)
        defer {
            scroll.shutdown()
            window.close()
        }
        let surface = try XCTUnwrap(scroll.documentView as? WSSStaticCanvasSurface)
        func waitForBubbles(_ wanted: WSSBubblesConfiguration) async throws {
            for _ in 0..<200 {
                if let layers = surface.resources?.scene.layers,
                    layers.contains(where: {
                        if case .bubbles(let layer) = $0 {
                            return layer.showsStill && layer.bubbles == wanted
                        }
                        return false
                    })
                {
                    return
                }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTFail("The canvas never showed the bubbles")
        }
        try await waitForBubbles(try XCTUnwrap(doc.bubblesLayer(id)).bubbles)
        let resources = try XCTUnwrap(surface.resources)
        func metalViews(_ view: NSView) -> [MTKView] {
            [view as? MTKView].compactMap { $0 } + view.subviews.flatMap(metalViews)
        }
        let views = metalViews(surface)
        XCTAssertEqual(views.count, 1)
        XCTAssertTrue(views[0].isPaused)
        XCTAssertTrue(views[0].enableSetNeedsDisplay)
        // A moved region reuses everything that was prepared.
        try doc.changeBubbles(id, name: "x") { $0.regionX = 100 }
        scroll.update(doc, zoom: 1.5)
        try await waitForBubbles(try XCTUnwrap(doc.bubblesLayer(id)).bubbles)
        XCTAssertTrue(try XCTUnwrap(surface.resources).sharesPreparedResources(with: resources))
        // The frame stays usable.
        XCTAssertEqual(doc.transformModeLayer, id)
        XCTAssertNotNil(scroll.canvasHit(at: scroll.viewPoint(for: SIMD2(145, 60))))
    }
}
