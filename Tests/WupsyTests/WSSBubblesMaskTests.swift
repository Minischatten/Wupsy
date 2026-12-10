import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

/// The painted source of the bubbles, the random seed of new layers and the message of the
/// bubble count. Synthetic projects in isolated folders only.
@MainActor final class WSSBubblesMaskTests: XCTestCase {
    private var lab: WSSEditorProjectTests!
    private var store: ManagedWallpaperStore!
    override func setUp() async throws {
        lab = WSSEditorProjectTests()
        try lab.setUpWithError()
    }
    override func tearDown() async throws {
        try lab.tearDownWithError()
        lab = nil
        store = nil
    }

    private func open() async throws -> WSSEditorDocument {
        let item = try lab.native()
        let layer: [String: Any] = [
            "image": "assets/base.png",
            "transform": ["center": [32, 32], "size": [64, 64]], "composition": "replace",
        ]
        let json: [String: Any] = [
            "format": "wss-scene", "version": 1, "title": "Bubble mask",
            "canvas": ["width": 64, "height": 64], "layers": [layer],
        ]
        try JSONSerialization.data(withJSONObject: json).write(to: item.url)
        let storage = lab.root.appendingPathComponent("library.json")
        try JSONEncoder().encode([item]).write(to: storage)
        let store = ManagedWallpaperStore(storage: storage)
        self.store = store
        let project = try await WSSEditorProjectLoader().load(item)
        return WSSEditorDocument(
            project: project,
            save: { snapshot in
                let candidate = try await WSSManifestSaveValidator().prepare(
                    snapshot, handle: project.handle)
                return try await store.commitWSSManifest(candidate)
            })
    }

    private func bitmap(_ width: Int, _ height: Int, _ paint: [(Int, Int, UInt8)]) throws
        -> WSSMaskBitmap
    {
        var pixels = Data(count: width * height)
        for (x, y, value) in paint { pixels[y * width + x] = value }
        return try WSSMaskBitmap(width: width, height: height, uvScale: SIMD2(1, 1), pixels: pixels)
    }

    private func painted(_ doc: WSSEditorDocument) async throws -> WSSMaskBitmap {
        let target = try XCTUnwrap(doc.selectedMaskTarget)
        return try await WSSMaskPreparation().read(
            doc.resolveMaskTarget(target), model: doc.state.workingModel,
            handle: doc.project.handle, generations: doc.state.sessionAssets,
            basis: doc.state.diskBasis)
    }

    private let canvas = SIMD2<Double>(1000, 500)

    // MARK: Distribution

    func testBirthPlacesFollowThePaintAndItsStrength() throws {
        // Top right texel strong, bottom left a fifth of it; scene Y points up.
        let table = try WSSBubblesMaskDistribution(bitmap(4, 2, [(3, 0, 255), (0, 1, 51)]))
        var strong = 0
        var faint = 0
        for i in 0..<6000 {
            let a = (Double(i) + 0.5) / 6000
            let b = (Double(i % 97) + 0.5) / 97
            let p = try XCTUnwrap(table.point(a, b))
            if p.x >= 0.75, p.x < 1, p.y >= 0.5, p.y <= 1 {
                strong += 1
            } else {
                XCTAssertTrue(p.x >= 0 && p.x < 0.25 && p.y >= 0 && p.y <= 0.5, "\(p)")
                faint += 1
            }
        }
        XCTAssertEqual(Double(strong) / Double(faint), 5, accuracy: 0.02)
    }

    func testEmptyFullAndSingleTexelMasks() throws {
        let empty = try WSSBubblesMaskDistribution(bitmap(8, 8, []))
        XCTAssertTrue(empty.isEmpty)
        XCTAssertNil(empty.point(0.5, 0.5))
        var c = WSSBubblesConfiguration()
        c.source = .mask
        XCTAssertTrue(WSSBubblesModel.frame(c, canvas: canvas, time: 20, mask: empty).isEmpty)
        XCTAssertTrue(WSSBubblesModel.frame(c, canvas: canvas, time: 20, mask: nil).isEmpty)

        let full = try WSSBubblesMaskDistribution(
            WSSMaskBitmap(
                width: 512, height: 512, uvScale: SIMD2(1, 1),
                pixels: Data(repeating: 255, count: 512 * 512)))
        var quarters = [0, 0, 0, 0]
        for i in 0..<4000 {
            let p = try XCTUnwrap(
                full.point(
                    WSSBubblesModel.unit(1, .posA, UInt64(i)),
                    WSSBubblesModel.unit(1, .posB, UInt64(i))))
            quarters[(p.x < 0.5 ? 0 : 1) + (p.y < 0.5 ? 0 : 2)] += 1
        }
        for count in quarters { XCTAssertEqual(Double(count), 1000, accuracy: 120) }

        let one = try WSSBubblesMaskDistribution(bitmap(512, 288, [(100, 200, 1)]))
        for a in [0, 0.3, 0.999_999_9] {
            let p = try XCTUnwrap(one.point(a, 0.5))
            XCTAssertEqual(p.x, 100.5 / 512, accuracy: 1 / 512)
            XCTAssertEqual(p.y, 1 - 200.5 / 288, accuracy: 1e-9)
        }
        XCTAssertEqual(WSSBubblesMaskDistribution.maskSize(canvas: [1920, 1080]), [512, 288])
        XCTAssertEqual(WSSBubblesMaskDistribution.maskSize(canvas: [1080, 1920]), [288, 512])
        XCTAssertEqual(WSSBubblesMaskDistribution.maskSize(canvas: [64, 64]), [512, 512])
    }

    func testBubblesStartInThePaintAndThenMoveFreely() throws {
        // Only a small spot at the lower left is painted.
        var spot: [(Int, Int, UInt8)] = []
        for x in 10..<14 { for y in 56..<60 { spot.append((x, y, 255)) } }
        let table = try WSSBubblesMaskDistribution(bitmap(64, 64, spot))
        var c = WSSBubblesConfiguration()
        c.source = .mask
        c.slots = 60
        c.speed = 80
        for i in 0..<60 {
            let event = try XCTUnwrap(
                WSSBubblesModel.event(c, i, 3, canvas: canvas, mask: table))
            XCTAssertTrue((10.0 / 64 * 1000)...(14.0 / 64 * 1000) ~= event.origin.x)
            XCTAssertTrue((4.0 / 64 * 500)...(8.0 / 64 * 500) ~= event.origin.y)
        }
        let later = WSSBubblesModel.frame(c, canvas: canvas, time: 30, mask: table)
        XCTAssertGreaterThan(later.bubbles.map(\.a.y).max() ?? 0, 300)
        XCTAssertEqual(later, WSSBubblesModel.frame(c, canvas: canvas, time: 30, mask: table))
        XCTAssertGreaterThan(
            WSSBubblesModel.frame(c, canvas: canvas, time: 0, mask: table).bubbles.count, 0)
        c.emptyStart = true
        XCTAssertEqual(
            WSSBubblesModel.frame(c, canvas: canvas, time: 0, mask: table).bubbles.count, 0)
        XCTAssertGreaterThan(
            WSSBubblesModel.frame(c, canvas: canvas, time: 30, mask: table).bubbles.count, 0)
        // The other sources never look at a mask.
        for source in [WSSBubblesSource.scene, .region, .line, .point] {
            c.source = source
            XCTAssertEqual(
                WSSBubblesModel.frame(c, canvas: canvas, time: 30, mask: table),
                WSSBubblesModel.frame(c, canvas: canvas, time: 30))
        }
    }

    // MARK: Format and resources

    func testCodecAcceptsAndRejectsMasks() async throws {
        let doc = try await open()
        defer { doc.close() }
        try doc.addBubbles()
        let id = try XCTUnwrap(doc.selection?.layer)
        try doc.changeBubbles(id, name: "s") { $0.source = .mask }
        let without = doc.state.workingModel
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: without.encoded()), without)
        XCTAssertFalse(
            String(decoding: try without.encoded(), as: UTF8.self).contains("\"mask\":{"))
        try await doc.manageMask(.create)
        let with = doc.state.workingModel
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: with.encoded()), with)
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: with.encoded()) as? [String: Any])
        func rejected(_ edit: (inout [String: Any]) -> Void) throws {
            var scene = object
            var layers = try XCTUnwrap(scene["layers"] as? [[String: Any]])
            var mask = try XCTUnwrap(layers[1]["mask"] as? [String: Any])
            edit(&mask)
            layers[1]["mask"] = mask
            scene["layers"] = layers
            XCTAssertThrowsError(
                try WSSSceneDocumentV1.decode(
                    data: JSONSerialization.data(withJSONObject: scene)))
        }
        try rejected { $0["width"] = 513 }
        try rejected { $0["uvScale"] = [0.5, 1] }
        try rejected { $0["filter"] = "nearest" }
        try rejected { $0["asset"] = "../outside.png" }
        try rejected { $0["extra"] = 1 }
    }

    // MARK: Editor

    func testBrushPaintsTheSourceAndTheTableFollowsAfterTheStroke() async throws {
        let doc = try await open()
        defer { doc.close() }
        try doc.addBubbles()
        let id = try XCTUnwrap(doc.selection?.layer)
        XCTAssertNil(doc.maskManagementTarget)
        try doc.changeBubbles(id, name: "s") { $0.source = .mask }
        XCTAssertEqual(doc.maskManagementTarget?.slot, .bubbleSource)
        XCTAssertNil(doc.selectedMaskTarget)
        await doc.waitForPreview()
        XCTAssertTrue(doc.previewResources.bubbleMasks.isEmpty)

        let session = doc.maskCanvas
        session.setDiameter(16)  // Scene pixels: a quarter of the canvas.
        let point = SIMD2<Float>(16, 48)  // Left and, with Y up, at the top.
        XCTAssertTrue(session.begin(point, erase: false))
        session.finish(point)
        await session.waitForFinish()
        var mask = try await painted(doc)
        XCTAssertEqual([mask.width, mask.height], [512, 512])
        XCTAssertGreaterThan(mask.pixels[128 * 512 + 128], 200)
        XCTAssertEqual(mask.pixels[384 * 512 + 128], 0)
        XCTAssertEqual(mask.pixels[128 * 512 + 384], 0)
        // 16 scene pixels are 128 texels across.
        XCTAssertGreaterThan(mask.pixels[128 * 512 + 128 + 40], 0)
        XCTAssertEqual(mask.pixels[128 * 512 + 128 + 70], 0)
        await doc.waitForPreview()
        XCTAssertEqual(doc.previewResources.bubbleMasks.count, 1)

        // While a stroke runs, the document and the prepared scene stay as they are.
        await session.waitForLoad()
        let model = doc.state.workingModel
        let revision = doc.state.workingRevision
        let resources = doc.previewResources
        XCTAssertTrue(session.begin(SIMD2(40, 16), erase: false))
        session.append(SIMD2(48, 16))
        session.append(SIMD2(52, 20))
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertEqual(doc.state.workingRevision, revision)
        XCTAssertTrue(doc.previewResources === resources)
        session.finish(SIMD2(52, 20))
        await session.waitForFinish()
        XCTAssertNotEqual(doc.state.workingModel, model)
        let second = doc.state.workingModel
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, model)
        doc.undoManager.redo()
        XCTAssertEqual(doc.state.workingModel, second)

        // Another source keeps the mask, hides the tools and releases the table.
        try doc.changeBubbles(id, name: "s") { $0.source = .scene }
        XCTAssertNil(doc.maskManagementTarget)
        XCTAssertFalse(doc.maskBrushEnabled)
        XCTAssertNotNil(doc.bubblesLayer(id)?.mask)
        await doc.waitForPreview()
        XCTAssertTrue(doc.previewResources.bubbleMasks.isEmpty)
        try doc.changeBubbles(id, name: "s") { $0.source = .mask }
        XCTAssertEqual(doc.bubblesLayer(id)?.mask, second.layers[1].maskDefinitions.first)
        await doc.waitForPreview()
        XCTAssertEqual(doc.previewResources.bubbleMasks.count, 1)

        // A copy shares the picture and its table; deleting one keeps the other.
        try await doc.duplicateLayer(id)
        let copy = try XCTUnwrap(doc.selection?.layer)
        XCTAssertEqual(doc.bubblesLayer(copy)?.mask, doc.bubblesLayer(id)?.mask)
        XCTAssertEqual(doc.bubblesLayer(copy)?.bubbles.seed, doc.bubblesLayer(id)?.bubbles.seed)
        await doc.waitForPreview()
        XCTAssertEqual(doc.previewResources.bubbleMasks.count, 1)
        try doc.deleteLayer(copy)
        try doc.deleteLayer(id)
        XCTAssertTrue(doc.state.workingModel.referencedPaths.count == 1)
        await doc.waitForPreview()
        XCTAssertTrue(doc.previewResources.bubbleMasks.isEmpty)
        doc.undoManager.undo()
        XCTAssertNotNil(doc.bubblesLayer(id)?.mask)

        // Clear, fill and import use the common mask actions.
        doc.select(.layer(id))
        try await doc.manageMask(.clear)
        await session.waitForLoad()
        XCTAssertTrue(session.emptyBubbleMask)
        try await doc.manageMask(.fill)
        await session.waitForLoad()
        XCTAssertFalse(session.emptyBubbleMask)
        mask = try await painted(doc)
        XCTAssertTrue(mask.pixels.allSatisfy { $0 == 255 })
        let large = try WSSMaskBitmap(
            width: 1024, height: 1024, uvScale: SIMD2(1, 1),
            pixels: Data(repeating: 90, count: 1024 * 1024))
        let file = lab.root.appendingPathComponent("large.png")
        try large.encoded().write(to: file)
        try await doc.manageMask(.replace, file: file)
        mask = try await painted(doc)
        XCTAssertEqual([mask.width, mask.height], [512, 512])
        XCTAssertTrue(mask.pixels.allSatisfy { $0 == 90 })

        // Save, reopen and Save As carry the picture.
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let stored = doc.state.workingModel
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, stored)
        XCTAssertEqual(reopened.resources.bubbleMasks.count, 1)
        let snapshot = try WSSSaveAsSnapshot(
            document: stored, state: doc.state, source: doc.project.handle, name: "Mask copy")
        let saveAs = try await store.saveWSSAs(snapshot)
        XCTAssertEqual(saveAs.project.document, snapshot.model)
        XCTAssertEqual(Set(saveAs.project.diskBasis.assets.keys), stored.referencedPaths)
        try await doc.manageMask(.remove)
        XCTAssertNil(doc.bubblesLayer(id)?.mask)
        await doc.waitForPreview()
        XCTAssertTrue(doc.previewResources.bubbleMasks.isEmpty)
    }

    // MARK: Seed

    func testNewLayersGetARandomSeedThatUndoAndRedoKeep() async throws {
        let doc = try await open()
        defer { doc.close() }
        var seeds: [UInt32] = []
        for _ in 0..<3 {
            try doc.addBubbles()
            seeds.append(
                try XCTUnwrap(doc.bubblesLayer(try XCTUnwrap(doc.selection?.layer))).bubbles.seed)
        }
        XCTAssertEqual(Set(seeds).count, 3)
        let model = doc.state.workingModel
        doc.undoManager.undo()
        doc.undoManager.redo()
        XCTAssertEqual(doc.state.workingModel, model)
        let id = doc.identity.layers[3].id
        try doc.applyBubblesPreset(id, .soap)
        XCTAssertEqual(doc.bubblesLayer(id)?.bubbles.seed, seeds[2])
        try await doc.duplicateLayer(id)
        XCTAssertEqual(
            doc.bubblesLayer(try XCTUnwrap(doc.selection?.layer))?.bubbles.seed, seeds[2])
        XCTAssertEqual(WSSBubblesConfiguration().seed, 1)
    }

    // MARK: Message of the bubble count

    func testCountMessageAppearsWithoutMovingAnyControl() async throws {
        _ = NSApplication.shared
        let doc = try await open()
        defer { doc.close() }
        try doc.addBubbles()
        let other = try XCTUnwrap(doc.selection?.layer)
        try doc.changeBubbles(other, name: "n") { $0.slots = 300 }
        try doc.addBubbles()
        let id = try XCTUnwrap(doc.selection?.layer)
        try doc.changeBubbles(id, name: "n") { $0.slots = 12 }
        try doc.changeBubbles(other, name: "n") { $0.slots = 500 }
        let host = NSHostingView(
            rootView: WSSBubblesParameterControls(document: doc, layer: id)
                .frame(width: 300).frame(maxHeight: .infinity, alignment: .top))
        host.frame = NSRect(x: 0, y: 0, width: 300, height: 900)
        let window = NSWindow(
            contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        func settle() async throws {
            for _ in 0..<4 {
                try await Task.sleep(for: .milliseconds(60))
                host.layoutSubtreeIfNeeded()
            }
        }
        func fields(_ view: NSView) -> [NSTextField] {
            let own = (view as? NSTextField).flatMap { $0.isEditable ? $0 : nil }
            return [own].compactMap { $0 } + view.subviews.flatMap(fields)
        }
        func frames() -> [NSRect] { fields(host).map { $0.convert($0.bounds, to: host) } }
        try await settle()
        let input = try XCTUnwrap(
            fields(host).first { $0.accessibilityLabel() == WSSBubblesText.text("slots") })
        let before = frames()
        XCTAssertGreaterThanOrEqual(before.count, 3)
        func type(_ text: String) throws -> NSTextView {
            // A rejected draft keeps the field editing.
            if input.currentEditor() == nil { XCTAssertTrue(window.makeFirstResponder(input)) }
            let editor = try XCTUnwrap(input.currentEditor() as? NSTextView)
            editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
            editor.insertText(text, replacementRange: editor.selectedRange())
            return editor
        }
        // Out of range, then over the budget of the scene.
        for text in ["9999", "13", "0"] {
            let editor = try type(text)
            editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            try await settle()
            XCTAssertEqual(doc.bubblesLayer(id)?.bubbles.slots, 12, text)
            XCTAssertNotNil(input.currentEditor(), "focus stays: \(text)")
            XCTAssertEqual(frames(), before, "nothing moves: \(text)")
            if let directory = ProcessInfo.processInfo.environment["WUPSY_BUBBLES_SNAPSHOT"] {
                let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: image)
                try image.representation(using: .png, properties: [:])?.write(
                    to: URL(fileURLWithPath: directory).appendingPathComponent("count-\(text).png"))
            }
        }
        let editor = try type("11")
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        try await settle()
        XCTAssertEqual(doc.bubblesLayer(id)?.bubbles.slots, 11)
        XCTAssertEqual(frames(), before)
        for language in ["de", "en"] {
            for key in ["slotsRange", "maskHint", "maskEmpty", "source.mask"] {
                XCTAssertNotEqual(
                    WSSBubblesText.text(key, language: language), "editor.bubbles." + key)
            }
        }
        XCTAssertEqual(WSSBubblesText.text("source.mask", language: "de"), "Maske")
        XCTAssertEqual(WSSBubblesText.text("source.mask", language: "en"), "Mask")
    }
}
