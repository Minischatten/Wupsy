import AppKit
import MetalKit
import XCTest

@testable import Wupsy

/// The resting stars and Milky Way on the large editor canvas. Synthetic projects in isolated
/// folders only.
@MainActor final class WSSStarfieldCanvasTests: XCTestCase {
    private var lab: WSSEditorProjectTests!
    private var doc: WSSEditorDocument!
    private var scroll: WSSCanvasScrollView!
    private var surface: WSSStaticCanvasSurface { scroll.surface }

    override func setUp() async throws {
        _ = NSApplication.shared
        lab = WSSEditorProjectTests()
        try lab.setUpWithError()
        doc = try await open()
        scroll = WSSCanvasScrollView(document: doc)
        scroll.frame = CGRect(x: 0, y: 0, width: 600, height: 500)
        scroll.update(doc, zoom: 1)
        await surface.preparationTask?.value
    }
    override func tearDown() async throws {
        scroll?.shutdown()
        doc?.close()
        scroll = nil
        doc = nil
        try lab.tearDownWithError()
        lab = nil
    }

    /// One dark image over the left half of the scene.
    private func open() async throws -> WSSEditorDocument {
        let item = try lab.native()
        let json: [String: Any] = [
            "format": "wss-scene", "version": 1, "title": "Still stars",
            "canvas": ["width": 256, "height": 256],
            "layers": [
                [
                    "image": "assets/base.png",
                    "transform": ["center": [64, 128], "size": [128, 256]],
                    "composition": "replace",
                ]
            ],
        ]
        try JSONSerialization.data(withJSONObject: json).write(to: item.url)
        let pixels = [[UInt8]](repeating: [40, 10, 10, 255], count: 64 * 64).flatMap { $0 }
        try WSSNativeSceneTests().png(pixels, width: 64, height: 64).write(
            to: URL(fileURLWithPath: item.root).appendingPathComponent("assets/base.png"))
        try JSONEncoder().encode([item]).write(to: lab.root.appendingPathComponent("library.json"))
        let store = ManagedWallpaperStore(storage: lab.root.appendingPathComponent("library.json"))
        let project = try await WSSEditorProjectLoader().load(item)
        return WSSEditorDocument(
            project: project,
            save: { snapshot in
                try await store.commitWSSManifest(
                    WSSManifestSaveValidator().prepare(snapshot, handle: project.handle))
            })
    }

    private func pixels(_ resources: WSSStaticResources, time: Double = 0) throws -> Data {
        try WSSStaticTests().render(resources, width: 256, height: 256, time: time)
    }
    /// What the open canvas shows now, which must equal a canvas prepared from the start.
    private func shown(_ name: String = "", line: UInt = #line) async throws -> Data {
        scroll.update(doc, zoom: 1)
        await surface.preparationTask?.value
        let picture = try pixels(XCTUnwrap(surface.resources))
        let fresh = try await WSSStaticCanvasPreparation().prepare(
            doc.canvasModel, handle: doc.project.handle, catalog: doc.state.resourceCatalog,
            sessionAssets: doc.state.sessionAssets)
        XCTAssertEqual(picture, try pixels(fresh), "\(name): out of date", line: line)
        return picture
    }
    private func add(milkyWay: Bool = false) throws -> WSSLayerID {
        try doc.addStarfield(seed: 7, milkyWaySeed: 8)
        let id = try XCTUnwrap(doc.selection?.layer)
        try change(id) {
            $0.count = 300
            $0.size = 2
            $0.milkyWay.enabled = milkyWay
        }
        return id
    }
    private func change(
        _ id: WSSLayerID, _ change: (inout WSSStarfieldConfiguration) -> Void
    ) throws {
        try doc.changeStarfield(id, name: "Change") { change(&$0.starfield) }
    }
    /// The places with light right of the image, whatever its color and strength.
    private func places(_ picture: Data) -> Set<Int> {
        Set(
            (0..<256 * 256).filter { place in
                place % 256 >= 130 && (0..<3).contains { picture[place * 4 + $0] > 12 }
            })
    }

    func testTheCanvasShowsStarsAndMilkyWayAsPlaybackDrawsThem() async throws {
        let empty = try await shown()
        let id = try add()
        let stars = try await shown("stars")
        XCTAssertGreaterThan(places(stars).count, 100)
        await doc.waitForPreview()
        XCTAssertEqual(stars, try pixels(doc.previewResources, time: 3.7))

        try change(id) { $0.milkyWay.enabled = true }
        let galaxy = try await shown("Milky Way")
        XCTAssertNotEqual(galaxy, stars)
        await doc.waitForPreview()
        XCTAssertEqual(galaxy, try pixels(doc.previewResources, time: 3.7))
        // The Milky Way alone, and a layer without any light.
        try change(id) { $0.count = 0 }
        let alone = try await shown("only Milky Way")
        XCTAssertNotEqual(alone, empty)
        XCTAssertNotEqual(alone, galaxy)
        try change(id) { $0.milkyWay.enabled = false }
        let dark = try await shown("nothing")
        XCTAssertEqual(dark, empty)
    }

    func testMotionNeverReachesTheCanvas() async throws {
        let id = try add(milkyWay: true)
        let still = try await shown()
        let resources = try XCTUnwrap(surface.resources)
        let model = doc.canvasModel
        XCTAssertFalse(resources.isAnimated)
        for step in 0..<4 {
            try change(id) {
                switch step {
                case 0:
                    $0.twinkleEnabled = true
                    $0.twinkleIntensity = 1
                    $0.twinkleSpeed = 2
                case 1:
                    $0.driftX = 10
                    $0.driftY = -7
                default:
                    $0.shootingStars.enabled = true
                    $0.shootingStars.frequency = step == 2 ? 12 : 11
                }
            }
            // Not even the model of the canvas changes, so nothing is drawn again.
            XCTAssertEqual(doc.canvasModel, model)
            let again = try await shown("\(step)")
            XCTAssertEqual(again, still)
            XCTAssertTrue(surface.resources === resources)
        }
        for time in [0.4, 2.5, 3600.25] { XCTAssertEqual(try pixels(resources, time: time), still) }
        let metal = try XCTUnwrap(surface.subviews.compactMap { $0 as? MTKView }.first)
        XCTAssertTrue(metal.isPaused && metal.enableSetNeedsDisplay)

        // Playback keeps all of it, and the document its values.
        await doc.waitForPreview()
        let playback = doc.previewResources
        XCTAssertTrue(playback.isAnimated)
        XCTAssertNotEqual(try pixels(playback, time: 0.4), try pixels(playback, time: 2.5))
        let stored = try XCTUnwrap(doc.starfieldLayer(id)?.starfield)
        XCTAssertTrue(stored.twinkleEnabled && stored.shootingStars.enabled)
        XCTAssertEqual(stored.driftX, 10)
        guard case .starfield(let played) = try XCTUnwrap(playback.scene.layers.last) else {
            return XCTFail("starfield")
        }
        XCTAssertEqual(played.starfield, stored)
        // Frames do not depend on what the canvas drew in between.
        let frame = try pixels(playback, time: 2.5)
        _ = try await shown()
        XCTAssertEqual(try pixels(playback, time: 2.5), frame)
    }

    func testOnlySeedAndCountDistributeAnew() async throws {
        let id = try add()
        let first = places(try await shown())
        let original = try XCTUnwrap(surface.resources)
        let buffer = original.starfield?.layers.values.first?.buffer
        let image = original.images.values.first?.texture
        func shares(_ resources: WSSStaticResources?) -> Bool {
            resources?.starfield?.layers.values.first?.buffer === buffer
        }
        let looks: [(String, (inout WSSStarfieldConfiguration) -> Void)] = [
            (
                "color",
                {
                    $0.red = 0.9
                    $0.blue = 0.8
                }
            ),
            ("variation", { $0.colorVariation = 0.5 }),
        ]
        for (name, look) in looks {
            try change(id, look)
            let now = places(try await shown(name))
            XCTAssertTrue(shares(surface.resources), name)
            // Colors move the visibility limit of faint pixels only.
            XCTAssertLessThan(
                Double(now.symmetricDifference(first).count), Double(first.count) * 0.15, name)
        }
        // Brighter or larger stars cover the old places.
        for look in [
            { $0.brightness = 1.6 }, { $0.size = 3 },
        ] as [(inout WSSStarfieldConfiguration) -> Void] {
            try change(id) {
                $0.red = 1
                $0.blue = 1
                $0.colorVariation = 0.15
            }
            try change(id, look)
            let now = places(try await shown())
            XCTAssertTrue(shares(surface.resources))
            XCTAssertLessThan(
                Double(first.subtracting(now).count), Double(first.count) * 0.02)
        }
        try change(id) {
            $0.brightness = 0.8
            $0.size = 2
            $0.seed = 9
        }
        // Another seed is ready at once and leaves the image where it is.
        scroll.update(doc, zoom: 1)
        XCTAssertNil(surface.preparationTask)
        let reseeded = places(try await shown("seed"))
        XCTAssertFalse(shares(surface.resources))
        XCTAssertTrue(surface.resources?.images.values.first?.texture === image)
        XCTAssertTrue(surface.resources?.starfield?.pipeline === original.starfield?.pipeline)
        XCTAssertGreaterThan(reseeded.symmetricDifference(first).count, first.count / 2)
        try change(id) { $0.count = 301 }
        _ = try await shown("count")
        XCTAssertEqual(surface.resources?.starfield?.bufferBytes, 301 * 32)
        try change(id) {
            $0.seed = 7
            $0.count = 300
        }
        let back = places(try await shown("back"))
        XCTAssertEqual(back, first)
    }

    func testEverySettingOfTheMilkyWayUpdatesTheCanvas() async throws {
        let id = try add(milkyWay: true)
        var last = try await shown()
        let stars = surface.resources?.starfield
        let changes: [(String, (inout WSSMilkyWay) -> Void)] = [
            ("x", { $0.positionX = 0.8 }), ("y", { $0.positionY = 0.7 }),
            ("angle", { $0.angle = 100 }), ("width", { $0.width = 0.5 }),
            ("intensity", { $0.intensity = 0.9 }), ("structure", { $0.structure = 0.2 }),
            ("dust", { $0.dust = 0.1 }), ("color", { $0.red = 0.1 }), ("seed", { $0.seed = 99 }),
            ("off", { $0.enabled = false }), ("on", { $0.enabled = true }),
        ]
        for (name, edit) in changes {
            try change(id) { edit(&$0.milkyWay) }
            let now = try await shown(name)
            XCTAssertNotEqual(now, last, name)
            XCTAssertTrue(surface.resources?.starfield === stars, name)
            last = now
        }
        // The frame moves and scales both.
        for edit in [
            { $0.x = 60 }, { $0.width = 100 }, { $0.height = 90 }, { $0.y = 40 },
        ] as [(inout WSSStarfieldConfiguration) -> Void] {
            try change(id, edit)
            let now = try await shown()
            XCTAssertNotEqual(now, last)
            last = now
        }
        for place in 0..<256 * 256 where place % 256 > 162 {
            guard last[place * 4..<place * 4 + 3].allSatisfy({ $0 == 0 }) else {
                return XCTFail("Light outside of the frame")
            }
        }
    }

    func testResetsAndUndoReachTheCanvas() async throws {
        try doc.addStarfield(seed: 7, milkyWaySeed: 8)
        let id = try XCTUnwrap(doc.selection?.layer)
        let new = try await shown("new")
        try change(id) {
            $0.size = 4
            $0.red = 0.2
            $0.milkyWay.enabled = true
            $0.milkyWay.width = 0.6
            $0.count = 500
        }
        let changed = try await shown("changed")
        XCTAssertNotEqual(changed, new)
        // One setting, as its button does it.
        let standard = WSSStarfieldConfiguration.standard(canvas: doc.state.workingModel.canvas)
        try doc.setStarfield(.size, value: standard.size, layer: id)
        let single = try await shown("single reset")
        XCTAssertNotEqual(single, changed)
        doc.undoManager.undo()
        let undone = try await shown("Undo")
        XCTAssertEqual(undone, changed)
        doc.undoManager.redo()
        let redone = try await shown("Redo")
        XCTAssertEqual(redone, single)
        try doc.resetEffect(id)
        let whole = try await shown("Reset to Defaults")
        XCTAssertEqual(whole, new)
        doc.undoManager.undo()
        let again = try await shown("Undo of the reset")
        XCTAssertEqual(again, single)
        doc.revert()
        let reverted = try await shown("reverted")
        XCTAssertEqual(places(reverted), [])
    }

    func testVisibilityOrderDuplicateAndRemoval() async throws {
        let image = doc.identity.layers[0].id
        let empty = try await shown()
        let id = try add(milkyWay: true)
        let over = try await shown("in front")
        /// Whether the stars light up the left half, where the image is.
        func lightsImage(_ picture: Data) -> Bool {
            (0..<256 * 256).contains {
                $0 % 256 < 126 && picture[$0 * 4..<$0 * 4 + 3] != empty[$0 * 4..<$0 * 4 + 3]
            }
        }
        XCTAssertTrue(lightsImage(over))
        try doc.moveLayer(id, to: 0)
        let behind = try await shown("behind")
        XCTAssertFalse(lightsImage(behind))
        XCTAssertEqual(places(behind), places(over))
        try doc.setVisibility(false, layer: image)
        let uncovered = try await shown("image hidden")
        XCTAssertNotEqual(uncovered, behind)
        try doc.setVisibility(true, layer: image)

        try doc.setVisibility(false, layer: id)
        let hidden = try await shown("hidden")
        XCTAssertEqual(hidden, empty)
        try doc.setVisibility(true, layer: id)
        let visible = try await shown("visible")
        XCTAssertEqual(visible, behind)

        try await doc.duplicateLayer(id)
        let copy = try XCTUnwrap(doc.selection?.layer)
        XCTAssertNotEqual(copy, id)
        let both = try await shown("two layers")
        XCTAssertNotEqual(both, behind)
        XCTAssertEqual(surface.resources?.starfield?.layers.count, 2)
        // The copy gets its own stars; the other layer keeps its buffer.
        let kept = surface.resources?.starfield?.layers[0]?.buffer
        try change(copy) { $0.seed = 70 }
        let apart = try await shown("copy with another seed")
        XCTAssertNotEqual(apart, both)
        XCTAssertTrue(surface.resources?.starfield?.layers[0]?.buffer === kept)
        try doc.deleteLayer(copy)
        let one = try await shown("copy deleted")
        XCTAssertEqual(one, behind)
        try doc.deleteLayer(id)
        let none = try await shown("deleted")
        XCTAssertEqual(none, empty)
        doc.undoManager.undo()
        let restored = try await shown("deletion undone")
        XCTAssertEqual(restored, behind)
    }

    func testQuickChangesEndAtTheLastOne() async throws {
        let id = try add(milkyWay: true)
        // The first changes arrive while the scene with the new layer is still prepared.
        for seed in 50..<55 {
            scroll.update(doc, zoom: 1)
            try change(id) { $0.seed = UInt32(seed) }
        }
        _ = try await shown("first")
        for step in 0..<40 {
            try change(id) {
                $0.brightness = 0.5 + Double(step) * 0.02
                $0.seed = UInt32(step)
                $0.count = 200 + step
                $0.milkyWay.enabled = !step.isMultiple(of: 3)
            }
            scroll.update(doc, zoom: 1)
            // Each step is shown at once, none waits for a new preparation of the scene.
            XCTAssertNil(surface.preparationTask)
        }
        _ = try await shown("last")
        guard case .starfield(let layer) = surface.resources?.scene.layers.last else {
            return XCTFail("starfield")
        }
        XCTAssertEqual(layer.starfield.count, 239)
        XCTAssertEqual(layer.starfield, doc.starfieldLayer(id)?.starfield)
    }

    func testResourcesGoWithTheLayerAndTheEditor() async throws {
        weak var renderer: WSSStarfieldRenderer?
        weak var galaxy: WSSMilkyWayRenderer?
        func remember() {
            renderer = surface.resources?.starfield
            galaxy = surface.resources?.milkyWay
        }
        func released() async throws -> Bool {
            for _ in 0..<200 where renderer != nil || galaxy != nil {
                try await Task.sleep(for: .milliseconds(10))
            }
            return renderer == nil && galaxy == nil
        }
        let id = try add(milkyWay: true)
        _ = try await shown()
        remember()
        XCTAssertNotNil(renderer)
        XCTAssertNotNil(galaxy)
        XCTAssertEqual(renderer?.bufferBytes, 300 * 32)
        try doc.deleteLayer(id)
        _ = try await shown("deleted")
        XCTAssertNil(surface.resources?.starfield)
        XCTAssertNil(surface.resources?.milkyWay)
        let afterDeletion = try await released()
        XCTAssertTrue(afterDeletion)

        doc.undoManager.undo()
        _ = try await shown("back")
        remember()
        XCTAssertNotNil(renderer)
        scroll.shutdown()
        XCTAssertNil(surface.resources)
        let afterClosing = try await released()
        XCTAssertTrue(afterClosing)
    }

    /// Saved scenes open with their stars, each editor with its own.
    func testSavedScenesOpenWithTheirOwnStars() async throws {
        _ = try add(milkyWay: true)
        let first = try await shown()
        let stored = doc.state.workingModel
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let project = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(project.document, stored)
        let other = WSSEditorDocument(project: project)
        let otherScroll = WSSCanvasScrollView(document: other)
        defer {
            otherScroll.shutdown()
            other.close()
        }
        await otherScroll.surface.preparationTask?.value
        XCTAssertFalse(other.isDirty)
        let opened = try pixels(XCTUnwrap(otherScroll.surface.resources))
        XCTAssertEqual(opened, first)
        try other.changeStarfield(other.identity.layers[1].id, name: "Seed") {
            $0.starfield.seed = 1234
        }
        otherScroll.update(other, zoom: 1)
        XCTAssertNotEqual(try pixels(XCTUnwrap(otherScroll.surface.resources)), first)
        let untouched = try await shown()
        XCTAssertEqual(untouched, first)
    }

    /// Writes pictures of canvas and playback of the synthetic starfield scenes, for review and
    /// for comparing playback frames between two builds.
    func testWritesReviewPicturesWhenRequested() throws {
        guard let path = ProcessInfo.processInfo.environment["WUPSY_STARFIELD_REVIEW"] else {
            throw XCTSkip("WUPSY_STARFIELD_REVIEW is not set")
        }
        let target = URL(fileURLWithPath: path)
        let scenes = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Test-Wallpaper")
        let device = try WSSStaticTests().device()
        for name in ["", "-Shooting-Stars", "-Milky-Way"] {
            let root = scenes.appendingPathComponent("WSS-Starfield\(name)-v1")
            let model = try WSSSceneDocumentV1.load(
                entry: root.appendingPathComponent("scene.wss.json"), root: root)
            func write(_ resources: WSSStaticResources, _ time: Double, _ kind: String) throws {
                let pixels = try WSSStaticTests().render(
                    resources, width: 960, height: 540, time: time)
                var image = [UInt8](pixels)
                for i in stride(from: 0, to: image.count, by: 4) { image.swapAt(i, i + 2) }
                try WSSNativeSceneTests().png(image, width: 960, height: 540).write(
                    to: target.appendingPathComponent("Starfield\(name)-\(kind).png"))
            }
            let assets = try model.assetSource(root: root)
            let playback = try WSSStaticResources(
                scene: model.scene(), assets: assets, device: device)
            for time in [0, 0.79, 12.3, 61.7, 3600.5] {
                try write(playback, time, "playback-\(time)")
            }
            let still = WSSStaticComposition.model(model)
            try write(
                WSSStaticResources(
                    scene: WSSStaticComposition.scene(still), assets: assets, device: device,
                    staticCanvas: true), 0, "canvas")
        }
    }

    /// Memory and times of the canvas on this machine. Only an optimized build says anything.
    func testMeasuresTheCanvasWhenRequested() throws {
        guard let path = ProcessInfo.processInfo.environment["WUPSY_STARFIELD_MEASURE"] else {
            throw XCTSkip("WUPSY_STARFIELD_MEASURE is not set")
        }
        let base = try WSSSceneDocumentV1.decode(
            data: Data(
                """
                {"format":"wss-scene","version":1,"title":"Stars",
                 "canvas":{"width":3840,"height":2160},
                 "layers":[{"type":"particles","source":{"type":"scene"}}]}
                """.utf8))
        let device = try WSSStaticTests().device()
        let size = CGSize(width: 2560, height: 1440)
        let target = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: 2560, height: 1440, mipmapped: false)
        target.storageMode = .private
        target.usage = [.renderTarget]
        let texture = try XCTUnwrap(device.makeTexture(descriptor: target))
        func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
        func milliseconds(_ work: () throws -> Void) rethrows -> Double {
            let start = ProcessInfo.processInfo.systemUptime
            try work()
            return (ProcessInfo.processInfo.systemUptime - start) * 1000
        }
        var report =
            "stars;milkyWay;bufferBytes;deviceBytes;prepareMs;lookMs;seedMs;gpuMs\n"
        for (count, milkyWay) in [
            (0, false), (400, false), (400, true), (8192, false), (8192, true), (16384, false),
            (16384, true),
        ] {
            try autoreleasepool {
                func model(_ edit: (inout WSSStarfieldConfiguration) -> Void) throws
                    -> WSSSceneDocumentV1
                {
                    var stars = WSSStarfieldConfiguration.standard(canvas: base.canvas)
                    stars.count = count
                    stars.milkyWay.enabled = milkyWay
                    edit(&stars)
                    var model = base
                    model.layers = [.init(content: .starfield(.init(starfield: stars)))]
                    return WSSStaticComposition.model(model)
                }
                let first = try model { _ in }
                let before = device.currentAllocatedSize
                var made: WSSStaticResources?
                let prepare = try milliseconds {
                    made = try WSSStaticResources(
                        scene: WSSStaticComposition.scene(first),
                        assets: WSSStaticTests.Assets(values: [:]), device: device,
                        staticCanvas: true)
                }
                let resources = try XCTUnwrap(made)
                let memory = device.currentAllocatedSize - before
                var look: [Double] = []
                var seed: [Double] = []
                var gpu: [Double] = []
                for step in 1...30 {
                    let bright = try model { $0.brightness = Double(step) / 40 }
                    look.append(
                        try milliseconds {
                            _ = try resources.updatingTransforms(
                                from: first, to: bright, staticCanvas: true)
                        })
                    let other = try model { $0.seed = UInt32(1000 + step) }
                    seed.append(
                        try milliseconds {
                            _ = try resources.updatingTransforms(
                                from: first, to: other, staticCanvas: true)
                        })
                    let pass = MTLRenderPassDescriptor()
                    pass.colorAttachments[0].texture = texture
                    pass.colorAttachments[0].loadAction = .clear
                    pass.colorAttachments[0].storeAction = .store
                    let command = try XCTUnwrap(resources.queue.makeCommandBuffer())
                    try resources.encode(
                        command: command, descriptor: pass, size: size, time: 0,
                        projection: .fullCanvas)
                    command.commit()
                    command.waitUntilCompleted()
                    gpu.append((command.gpuEndTime - command.gpuStartTime) * 1000)
                }
                let times = [prepare, median(look), median(seed), median(gpu)]
                    .map { String(format: "%.3f", $0) }.joined(separator: ";")
                report +=
                    "\(count);\(milkyWay);\(resources.starfield?.bufferBytes ?? 0);\(memory);\(times)\n"
            }
        }
        try report.write(toFile: path, atomically: true, encoding: .utf8)
    }
}
