import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

/// Editor integration of the bubble layer. Synthetic projects in isolated folders only.
@MainActor final class WSSBubblesEditorTests: XCTestCase {
    private var lab: WSSEditorProjectTests!
    override func setUp() async throws {
        lab = WSSEditorProjectTests()
        try lab.setUpWithError()
    }
    override func tearDown() async throws {
        try lab.tearDownWithError()
        lab = nil
    }

    private func open(images: Int = 1) async throws -> WSSEditorDocument {
        let item = try lab.native()
        let layer: [String: Any] = [
            "image": "assets/base.png",
            "transform": ["center": [32, 32], "size": [64, 64]], "composition": "replace",
        ]
        let json: [String: Any] = [
            "format": "wss-scene", "version": 1, "title": "Bubbles editor",
            "canvas": ["width": 64, "height": 64],
            "layers": Array(repeating: layer, count: images),
        ]
        try JSONSerialization.data(withJSONObject: json).write(to: item.url)
        let storage = lab.root.appendingPathComponent("library.json")
        try JSONEncoder().encode([item]).write(to: storage)
        let store = ManagedWallpaperStore(storage: storage)
        let project = try await WSSEditorProjectLoader().load(item)
        return WSSEditorDocument(
            project: project,
            save: { snapshot in
                let candidate = try await WSSManifestSaveValidator().prepare(
                    snapshot, handle: project.handle)
                return try await store.commitWSSManifest(candidate)
            })
    }

    private func bubbles(_ doc: WSSEditorDocument) throws -> WSSBubblesConfiguration {
        try XCTUnwrap(doc.bubblesLayer(try XCTUnwrap(doc.selection?.layer))?.bubbles)
    }

    func testAddingEveryPresetSavesAndReopens() async throws {
        let doc = try await open()
        defer { doc.close() }
        for preset in WSSBubblesConfiguration.MaterialPreset.allCases {
            try doc.addBubbles(preset, seed: 1)
            var expected = WSSBubblesConfiguration()
            expected.apply(preset)
            XCTAssertEqual(try bubbles(doc), expected)
        }
        XCTAssertEqual(try bubbles(doc).darkRing, 0)  // The last one: decorative.
        var air = WSSBubblesConfiguration()
        air.apply(.airBubble)
        XCTAssertEqual(air.darkRing, 0.25)
        var soap = WSSBubblesConfiguration()
        soap.apply(.soap)
        XCTAssertEqual(soap.film, .interference)
        XCTAssertEqual(doc.state.workingModel.layers.count, 4)
        let model = doc.state.workingModel
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: model.encoded()), model)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        XCTAssertFalse(doc.isDirty)
    }

    func testPresetKeepsIndependentSettings() throws {
        var c = WSSBubblesConfiguration()
        c.source = .line
        c.lineLength = 123
        c.seed = 4_000_000_000
        c.life = 9
        c.end = .tearDroplets
        c.dropletCount = 5
        c.direction = 77
        c.slots = 33
        c.refraction = .scene
        c.opacity = 0.7
        c.sizeSkew = 2.5
        c.swayAmplitude = 33
        c.growth = 1.1
        let before = c
        for preset in WSSBubblesConfiguration.MaterialPreset.allCases {
            var changed = before
            changed.apply(preset)
            XCTAssertEqual(changed.source, before.source)
            XCTAssertEqual(changed.seed, before.seed)
            XCTAssertEqual(changed.end, before.end)
            XCTAssertEqual(changed.refraction, before.refraction)
            XCTAssertEqual(changed.dropletCount, before.dropletCount)
            for field in WSSBubblesConfiguration.fields
            where !WSSBubblesConfiguration.presetParameters.contains(field.name) {
                XCTAssertEqual(
                    changed[keyPath: field.keyPath], before[keyPath: field.keyPath], field.name)
            }
        }
    }

    func testSeedEntryRollUndoAndRedo() async throws {
        let doc = try await open()
        defer { doc.close() }
        try doc.addBubbles()
        let id = try XCTUnwrap(doc.selection?.layer)
        try doc.changeBubbles(id, name: "seed") { $0.seed = UInt32.max }
        XCTAssertEqual(try bubbles(doc).seed, UInt32.max)
        let before = try bubbles(doc)
        try doc.rerollBubblesSeed(id)
        var after = try bubbles(doc)
        XCTAssertNotEqual(after.seed, before.seed)
        after.seed = before.seed
        XCTAssertEqual(after, before, "rolling changes nothing but the seed")
        let rolled = try bubbles(doc)
        doc.undoManager.undo()
        XCTAssertEqual(try bubbles(doc), before)
        doc.undoManager.redo()
        XCTAssertEqual(try bubbles(doc), rolled)
    }

    func testSliderDragIsOneUndoStep() async throws {
        let doc = try await open()
        defer { doc.close() }
        try doc.addBubbles()
        let id = try XCTUnwrap(doc.selection?.layer)
        let original = try bubbles(doc)
        for value in stride(from: 0.1, through: 0.9, by: 0.1) {
            try doc.dragBubbles(id, name: "glow") { $0.glow = value }
        }
        XCTAssertEqual(try bubbles(doc).glow, 0.9, accuracy: 1e-9)
        doc.endBubblesSlider()
        doc.undoManager.undo()
        XCTAssertEqual(try bubbles(doc), original)
        doc.undoManager.redo()
        XCTAssertEqual(try bubbles(doc).glow, 0.9, accuracy: 1e-9)
    }

    func testHiddenValuesSurviveSwitchingFunctions() async throws {
        let doc = try await open()
        defer { doc.close() }
        try doc.addBubbles()
        let id = try XCTUnwrap(doc.selection?.layer)
        try doc.changeBubbles(id, name: "x") {
            $0.end = .tearDroplets
            $0.dropletCount = 11
            $0.popShare = 0.4
            $0.regionX = 5
            $0.filmGain = 3
        }
        try doc.changeBubbles(id, name: "x") {
            $0.end = .leave
            $0.source = .point
            $0.film = .off
        }
        try doc.changeBubbles(id, name: "x") {
            $0.end = .tearDroplets
            $0.source = .region
            $0.film = .interference
        }
        let c = try bubbles(doc)
        XCTAssertEqual(c.dropletCount, 11)
        XCTAssertEqual([c.regionX, c.filmGain], [5, 3])
        XCTAssertEqual(c.popShare, 0.4)
    }

    func testImageReferenceFollowsEditorOperations() async throws {
        let doc = try await open(images: 1)
        defer { doc.close() }
        try doc.addBubbles()
        let id = try XCTUnwrap(doc.selection?.layer)
        XCTAssertEqual(doc.bubbleImageChoices.count, 1)
        try doc.setBubblesRefraction(id, .image)
        XCTAssertEqual(try bubbles(doc).refractionImage, "assets/base.png")
        XCTAssertNoThrow(try doc.state.workingModel.scene())
        // Without any image layer the reference cannot stay: the layer stops refracting.
        let image = try XCTUnwrap(doc.identity.layers.first?.id)
        doc.select(.layer(image))
        try doc.deleteLayer(image)
        let remaining = try XCTUnwrap(doc.state.workingModel.layers.first)
        guard case .bubbles(let layer) = remaining.content else { return XCTFail() }
        XCTAssertEqual(layer.bubbles.refraction, .none)
        XCTAssertNoThrow(try doc.state.workingModel.scene())
        XCTAssertNoThrow(try WSSSceneDocumentV1.decode(data: doc.state.workingModel.encoded()))
        // No image layer left: choosing the image refraction is refused, nothing changes.
        XCTAssertThrowsError(try doc.setBubblesRefraction(id, .image)) {
            XCTAssertEqual($0 as? WSSBubblesEditError, .needsImageLayer)
        }
        // Undo brings the image layer and the reference back together.
        doc.undoManager.undo()
        let restored = doc.state.workingModel
        XCTAssertEqual(restored.layers.count, 2)
        guard case .bubbles(let back) = restored.layers[1].content else { return XCTFail() }
        XCTAssertEqual(back.bubbles.refraction, .image)
        XCTAssertEqual(back.bubbles.refractionImage, "assets/base.png")
        // A second layer with the same picture keeps the reference when one is deleted.
        let two = try await open(images: 2)
        defer { two.close() }
        try two.addBubbles()
        let bid = try XCTUnwrap(two.selection?.layer)
        try two.setBubblesRefraction(bid, .image)
        let first = try XCTUnwrap(two.identity.layers.first?.id)
        two.select(.layer(first))
        try two.deleteLayer(first)
        two.select(.layer(bid))
        XCTAssertEqual(try bubbles(two).refraction, .image)
        // Switching the refraction off keeps the stored reference.
        try two.setBubblesRefraction(bid, .none)
        XCTAssertEqual(try bubbles(two).refractionImage, "assets/base.png")
    }

    func testSceneBudgetsAndDuplicate() async throws {
        let doc = try await open()
        defer { doc.close() }
        for _ in 0..<WSSBubblesLayer.maximumLayers { try doc.addBubbles() }
        XCTAssertThrowsError(try doc.addBubbles()) {
            XCTAssertEqual($0 as? WSSEditorLimitError, WSSEditorLimitError(limit: .bubblesLayers))
        }
        let id = try XCTUnwrap(doc.selection?.layer)
        // 8 layers of 40 slots: raising one to 512 exceeds the scene total.
        XCTAssertThrowsError(try doc.changeBubbles(id, name: "slots") { $0.slots = 512 }) {
            XCTAssertEqual($0 as? WSSEditorLimitError, WSSEditorLimitError(limit: .bubblesSlots))
        }
        XCTAssertEqual(try bubbles(doc).slots, 40)
        try doc.deleteLayer(id)
        let source = try XCTUnwrap(doc.selection?.layer)
        let before = try XCTUnwrap(doc.bubblesLayer(source))
        try await doc.duplicateLayer(source)
        let copy = try XCTUnwrap(doc.selection?.layer)
        XCTAssertNotEqual(copy, source)
        XCTAssertEqual(doc.bubblesLayer(copy), before)
    }

    func testVisibilityAndInspectorText() async throws {
        let doc = try await open()
        defer { doc.close() }
        try doc.addBubbles()
        let id = try XCTUnwrap(doc.selection?.layer)
        try doc.setVisibility(false, layer: id)
        XCTAssertEqual(doc.bubblesLayer(id)?.visible, false)
        XCTAssertEqual(WSSBubblesText.text("title", language: "de"), "Blasen")
        XCTAssertEqual(
            WSSBubblesText.text("refractionOption.image", language: "de"), "Hintergrundbild")
        XCTAssertEqual(
            WSSBubblesText.text("refractionOption.scene", language: "en"), "Scene underneath")
    }

    func testNewLayerIsDecorativeAndTypeDisplayFollowsTheStoredMaterial() async throws {
        let doc = try await open()
        defer { doc.close() }
        try doc.addBubbles(seed: 1)
        var decorative = WSSBubblesConfiguration()
        decorative.apply(.decorative)
        XCTAssertEqual(try bubbles(doc), decorative)
        XCTAssertEqual(try bubbles(doc).type, .decorative)
        let id = try XCTUnwrap(doc.selection?.layer)
        try doc.changeBubbles(id, name: "x") {
            $0.source = .point
            $0.seed = 99
            $0.life = 7
        }
        for preset in WSSBubblesConfiguration.MaterialPreset.allCases {
            try doc.applyBubblesPreset(id, preset)
            let c = try bubbles(doc)
            XCTAssertEqual(c.type, preset)
            XCTAssertEqual([c.seed, UInt32(c.life)], [99, 7])
            XCTAssertEqual(c.source, .point)
            // A single edited material value neither changes the shown type nor re-applies it.
            try doc.changeBubbles(id, name: "x") { $0.glow = min(1, $0.glow + 0.04) }
            XCTAssertEqual(try bubbles(doc).type, preset)
        }
        // Edits survive saving, reopening the model, Undo/Redo and duplicating.
        let edited = try bubbles(doc)
        let model = doc.state.workingModel
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: model.encoded()), model)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        doc.undoManager.undo()
        XCTAssertEqual(try bubbles(doc).type, .soap)
        doc.undoManager.redo()
        XCTAssertEqual(try bubbles(doc), edited)
        try await doc.duplicateLayer(id)
        XCTAssertEqual(try bubbles(doc), edited)
        XCTAssertEqual(try bubbles(doc).type, .soap)
    }

    func testTypeTextsAndSortOrder() {
        for language in ["de", "en"] {
            let names = WSSBubblesConfiguration.MaterialPreset.allCases.map {
                WSSBubblesText.text("preset." + $0.rawValue, language: language)
            }.sorted()
            XCTAssertEqual(
                names,
                language == "de"
                    ? ["Dekorative Blasen", "Luftblasen", "Seifenblasen"]
                    : ["Air Bubbles", "Decorative Bubbles", "Soap Bubbles"])
        }
        XCTAssertEqual(WSSBubblesText.text("preset", language: "de"), "Art")
        XCTAssertEqual(WSSBubblesText.text("preset", language: "en"), "Type")
        XCTAssertEqual(WSSBubblesText.text("title", language: "en"), "Bubbles")
    }

    func testInspectorClosesAfterThrow() async throws {
        enum InspectorFailure: Error { case expected }
        _ = NSApplication.shared
        let doc = try await open()
        var opened: NSWindow?
        // The helper registers last, so this check runs after its teardown.
        addTeardownBlock { @MainActor in
            let window = try XCTUnwrap(opened)
            XCTAssertTrue(doc.closed)
            XCTAssertNil(window.contentView)
            XCTAssertFalse(window.isVisible)
            XCTAssertFalse(window.isMiniaturized)
            XCTAssertNil(window.attachedSheet)
        }
        let editor = WSSWindowTestSession(doc, in: self)
        func inspect() throws {
            let window = editor.showInspector(
                NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 200)))
            opened = window
            XCTAssertTrue(window.isVisible)
            throw InspectorFailure.expected
        }
        XCTAssertThrowsError(try inspect()) { XCTAssertTrue($0 is InspectorFailure) }
    }

    /// Every group header is one button over the full row width that toggles once per click.
    func testGroupHeadersAreFullWidthButtons() async throws {
        _ = NSApplication.shared
        enableEnhancedUserInterface()
        let doc = try await open()
        let editor = WSSWindowTestSession(doc, in: self)
        try doc.addBubbles()
        let id = try XCTUnwrap(doc.selection?.layer)
        let host = NSHostingView(
            rootView: WSSBubblesParameterControls(document: doc, layer: id).frame(width: 320))
        host.frame = NSRect(x: 0, y: 0, width: 320, height: 1200)
        editor.showInspector(host)
        host.layoutSubtreeIfNeeded()
        for _ in 0..<5 { try await Task.sleep(for: .milliseconds(80)) }
        func buttons(_ any: Any, _ depth: Int) -> [NSObject] {
            guard depth < 40, let object = any as? NSObject else { return [] }
            var result: [NSObject] = []
            if object.responds(to: #selector(NSAccessibilityProtocol.accessibilityRole)),
                ["AXButton", "AXDisclosureTriangle"].contains(
                    object.value(forKey: "accessibilityRole") as? String ?? "")
            {
                result.append(object)
            }
            if object.responds(to: #selector(NSAccessibilityProtocol.accessibilityChildren)),
                let children = object.value(forKey: "accessibilityChildren") as? [Any]
            {
                result += children.flatMap { buttons($0, depth + 1) }
            }
            return result
        }
        let titles = ["source", "motion", "size", "material", "film", "refraction", "life"]
            .map { WSSBubblesText.text("section." + $0) }
        let found = buttons(host, 0)
        for title in titles {
            let header = found.first {
                ($0.value(forKey: "accessibilityLabel") as? String)?.contains(title) == true
            }
            let object = try XCTUnwrap(header, title)
            let frame = object.value(forKey: "accessibilityFrame") as? NSRect ?? .zero
            XCTAssertGreaterThan(frame.width, 300, "\(title): header must span the row \(frame)")
            XCTAssertGreaterThanOrEqual(frame.height, 20, title)
        }
    }

    func testStoredTypeStaysWhenMaterialValuesChangeCompletely() async throws {
        let doc = try await open()
        defer { doc.close() }
        try doc.addBubbles()
        let id = try XCTUnwrap(doc.selection?.layer)
        // Give a decorative layer all values of soap by hand: the type stays decorative.
        var soap = WSSBubblesConfiguration()
        soap.apply(.soap)
        try doc.changeBubbles(id, name: "x") {
            let type = $0.type
            $0 = soap
            $0.type = type
        }
        XCTAssertEqual(try bubbles(doc).type, .decorative)
        XCTAssertEqual(try bubbles(doc).nearestPreset, .soap)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let model = doc.state.workingModel
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: model.encoded()), model)
        XCTAssertEqual(try bubbles(doc).type, .decorative)
        try doc.applyBubblesPreset(id, .airBubble)
        doc.undoManager.undo()
        XCTAssertEqual(try bubbles(doc).type, .decorative)
        XCTAssertEqual(try bubbles(doc).filmGain, soap.filmGain)
        doc.undoManager.redo()
        XCTAssertEqual(try bubbles(doc).type, .airBubble)
        try await doc.duplicateLayer(id)
        XCTAssertEqual(try bubbles(doc).type, .airBubble)
    }

    func testFilesWithoutTypeGetItOnceWithoutApplyingAPreset() throws {
        for preset in WSSBubblesConfiguration.MaterialPreset.allCases {
            var c = WSSBubblesConfiguration()
            c.apply(preset)
            c.glow = min(1, c.glow + 0.07)
            c.seed = 5
            var object = try XCTUnwrap(
                JSONSerialization.jsonObject(with: JSONEncoder().encode(c)) as? [String: Any])
            XCTAssertEqual(object["type"] as? String, preset.rawValue)
            object["type"] = nil
            let legacy = try JSONDecoder().decode(
                WSSBubblesConfiguration.self,
                from: JSONSerialization.data(withJSONObject: object))
            // Every value is exactly as stored; only the type is derived.
            XCTAssertEqual(legacy, c)
            for bad: Any in ["foam", NSNull(), 1] {
                object["type"] = bad
                XCTAssertThrowsError(
                    try JSONDecoder().decode(
                        WSSBubblesConfiguration.self,
                        from: JSONSerialization.data(withJSONObject: object)))
            }
        }
    }

    func testTypeDoesNotChangeThePicture() {
        var a = WSSBubblesConfiguration()
        a.apply(.soap)
        var b = a
        b.type = .airBubble
        let canvas = SIMD2<Double>(1920, 1080)
        XCTAssertEqual(
            WSSBubblesModel.frame(a, canvas: canvas, time: 8),
            WSSBubblesModel.frame(b, canvas: canvas, time: 8))
    }

    func testBubbleCountChangesWithUndoAndSceneBudget() async throws {
        let doc = try await open()
        defer { doc.close() }
        try doc.addBubbles()
        let first = try XCTUnwrap(doc.selection?.layer)
        XCTAssertEqual(try bubbles(doc).slots, 40)
        try doc.changeBubbles(first, name: "n") { $0.slots = 300 }
        XCTAssertEqual(try bubbles(doc).slots, 300)
        doc.undoManager.undo()
        XCTAssertEqual(try bubbles(doc).slots, 40)
        doc.undoManager.redo()
        XCTAssertEqual(try bubbles(doc).slots, 300)
        try doc.addBubbles()
        let second = try XCTUnwrap(doc.selection?.layer)
        XCTAssertEqual(doc.availableBubbleSlots(for: second), 212)
        XCTAssertEqual(doc.availableBubbleSlots(for: first), 472)
        XCTAssertThrowsError(try doc.changeBubbles(second, name: "n") { $0.slots = 213 })
        XCTAssertEqual(try bubbles(doc).slots, 40)
        try doc.changeBubbles(second, name: "n") { $0.slots = 212 }
        // A drag is one Undo step.
        for n in [100, 90, 80] { try doc.dragBubbles(second, name: "n") { $0.slots = n } }
        doc.endBubblesSlider()
        doc.undoManager.undo()
        XCTAssertEqual(try bubbles(doc).slots, 212)
        for language in ["de", "en"] {
            XCTAssertEqual(
                WSSBubblesText.text("slots", language: language),
                language == "de" ? "Blasenanzahl" : "Number of bubbles")
            XCTAssertTrue(WSSBubblesText.text("slotsHint", language: language).contains("512"))
        }
    }

    /// The count was missing in B4 because the row builder knew only fractional fields:
    /// every whole-number setting must have a typed field and a slider.
    func testWholeNumberSettingsHaveFieldAndSlider() async throws {
        _ = NSApplication.shared
        enableEnhancedUserInterface()
        let doc = try await open()
        let editor = WSSWindowTestSession(doc, in: self)
        try doc.addBubbles()
        let id = try XCTUnwrap(doc.selection?.layer)
        try doc.changeBubbles(id, name: "e") { $0.end = .tearDroplets }
        let host = NSHostingView(
            rootView: WSSBubblesParameterControls(document: doc, layer: id, expandsGroups: true)
                .frame(width: 320))
        host.frame = NSRect(x: 0, y: 0, width: 320, height: 4000)
        editor.showInspector(host)
        host.layoutSubtreeIfNeeded()
        for _ in 0..<5 { try await Task.sleep(for: .milliseconds(80)) }
        func fields(_ view: NSView) -> [String] {
            let own = (view as? NSTextField).flatMap {
                $0.isEditable ? $0.accessibilityLabel() : nil
            }
            return [own].compactMap { $0 } + view.subviews.flatMap(fields)
        }
        func sliders(_ any: Any, _ depth: Int) -> [String] {
            guard depth < 40, let object = any as? NSObject else { return [] }
            var result: [String] = []
            if object.responds(to: #selector(NSAccessibilityProtocol.accessibilityRole)),
                object.value(forKey: "accessibilityRole") as? String
                    == NSAccessibility.Role.slider.rawValue,
                let label = object.value(forKey: "accessibilityLabel") as? String
            {
                result.append(label)
            }
            if object.responds(to: #selector(NSAccessibilityProtocol.accessibilityChildren)),
                let children = object.value(forKey: "accessibilityChildren") as? [Any]
            {
                result += children.flatMap { sliders($0, depth + 1) }
            }
            return result
        }
        let typed = fields(host)
        let slid = sliders(host, 0)
        for key in ["slots", "dropletCount"] {
            XCTAssertTrue(typed.contains(WSSBubblesText.text(key)), key)
            XCTAssertTrue(slid.contains(WSSBubblesText.text(key)), key)
        }
    }
}
