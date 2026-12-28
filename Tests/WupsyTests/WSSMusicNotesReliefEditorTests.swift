import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

@MainActor final class WSSMusicNotesReliefEditorTests: XCTestCase {
    private typealias Relief = WSSMusicNotesRelief
    private var fixtures: WSSEditorLivePreviewTests!
    private var project: WSSLoadedEditorProject!
    private var doc: WSSEditorDocument!
    private var id: WSSLayerID!

    override func setUp() async throws {
        fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
        let loaded = try await fixtures.project("WSS-Music-Notes-Paths")
        project = loaded
        let storage = fixtures.helper.root.appendingPathComponent("library.json")
        try JSONEncoder().encode([loaded.handle.wallpaper]).write(to: storage)
        let store = ManagedWallpaperStore(storage: storage)
        doc = WSSEditorDocument(
            project: loaded,
            save: { snapshot in
                let candidate = try await WSSManifestSaveValidator().prepare(
                    snapshot, handle: loaded.handle)
                return try await store.commitWSSManifest(candidate)
            })
        id = doc.identity.layers[0].id
        doc.select(.layer(id))
    }

    override func tearDown() async throws {
        doc?.close()
        await doc?.waitForDraftCleanup()
        try await fixtures?.tearDown()
    }

    private func layer(_ line: UInt = #line) throws -> WSSMusicNotesLayer {
        try XCTUnwrap(doc.musicNotesLayer(id), line: line)
    }
    private func relief(_ line: UInt = #line) throws -> Relief {
        try XCTUnwrap(layer(line).relief, line: line)
    }

    /// Marble as a custom pattern.
    private func addPicture(_ texture: WSSNoteTexture = .marble) async throws {
        try doc.changeMusicNotesRelief(id, name: "Pattern") {
            var pattern = $0.pattern ?? .init()
            pattern.enabled = true
            pattern.choose(.custom)
            $0.pattern = pattern
        }
        try await doc.importMusicNotesImage(
            texture.url(in: Localization.bundle), as: .pattern, layer: id, texture: texture)
    }

    func testCustomPatternKeepsItsPictureAndValues() async throws {
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        do {
            try await doc.importMusicNotesImage(
                WSSNoteTexture.grid.url(in: Localization.bundle), as: .pattern, layer: id)
            XCTFail("A picture needs a pattern")
        } catch { XCTAssertEqual(error as? WSSImageImportError, .stale) }
        try doc.changeMusicNotesRelief(id, name: "Pattern") {
            $0.pattern = .init(.custom)
            $0.pattern?.enabled = true
        }
        // Without a picture the notes are smooth.
        XCTAssertNil(try layer().activePattern)
        let empty = try layer()
        try await addPicture()
        let added = try XCTUnwrap(relief().pattern?.picture)
        XCTAssertEqual(added.form, .raised)
        XCTAssertEqual(added.strength, 0.7)
        XCTAssertEqual(added.size, 0.4)
        XCTAssertEqual(added.direction, 0)
        XCTAssertEqual(added.textureID, "marble")
        XCTAssertNil(try layer().surface)
        XCTAssertNotNil(try layer().activePattern)
        XCTAssertEqual(doc.undoManager.undoActionName, Relief.text("addPicture"))
        doc.undoManager.undo()
        XCTAssertEqual(try layer(), empty)
        doc.undoManager.redo()
        XCTAssertEqual(try relief().pattern?.picture, added)

        try doc.setMusicNotesRelief(.pictureStrength, value: 100, layer: id)
        try doc.setMusicNotesRelief(.pictureSize, value: 125, layer: id)
        try doc.setMusicNotesRelief(.pictureDirection, value: -170, layer: id)
        try doc.changeMusicNotesRelief(id, name: "Form") { $0.pattern?.picture?.form = .engraved }
        let changed = try XCTUnwrap(relief().pattern?.picture)
        for kind in WSSReliefPattern.Kind.allCases {
            try doc.changeMusicNotesRelief(id, name: "Kind") { $0.pattern?.choose(kind) }
            XCTAssertEqual(try relief().pattern?.picture, changed, "\(kind)")
            XCTAssertNoThrow(try relief().validate())
        }
        XCTAssertEqual(try layer().activePattern?.effectiveStrength, -1)
        // Another picture keeps the values, the surface stays independent.
        try await doc.importMusicNotesImage(
            WSSNoteTexture.waves.url(in: Localization.bundle), as: .surface, layer: id)
        try doc.setMusicNotesSurface(.scale, value: 50, layer: id)
        try await addPicture(.grid)
        XCTAssertEqual(doc.undoManager.undoActionName, Relief.text("replacePicture"))
        let replaced = try XCTUnwrap(relief().pattern?.picture)
        XCTAssertNotEqual(replaced.image.asset, changed.image.asset)
        XCTAssertEqual(replaced.size, 1.25)
        XCTAssertEqual(replaced.form, .engraved)
        XCTAssertEqual(try layer().surface?.scale, 0.5)
        XCTAssertNil(try layer().surface?.rotation)

        let ids = Set(doc.identity.layers.map(\.id))
        try await doc.duplicateLayer(id)
        let copy = try XCTUnwrap(doc.identity.layers.first { !ids.contains($0.id) }).id
        XCTAssertEqual(doc.musicNotesLayer(copy), try layer())
        try doc.changeMusicNotesRelief(copy, name: "Remove") { $0.pattern?.picture = nil }
        XCTAssertNil(doc.musicNotesLayer(copy)?.activePattern)
        XCTAssertEqual(try relief().pattern?.picture, replaced)

        // Turned off and with another kind the picture is still stored.
        try doc.changeMusicNotesRelief(id, name: "Kind") { $0.pattern?.choose(.weave) }
        try doc.setMusicNotesReliefEnabled(false, layer: id)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(project.handle.wallpaper)
        XCTAssertEqual(reopened.document, doc.state.workingModel)
        let root = project.handle.root
        func exists(_ asset: String) -> Bool {
            FileManager.default.fileExists(atPath: root.appendingPathComponent(asset).path)
        }
        XCTAssertTrue(exists(replaced.image.asset))
        XCTAssertFalse(exists(changed.image.asset))

        try doc.resetMusicNotesRelief(id)
        XCTAssertNil(try relief().pattern)
        XCTAssertNotNil(try layer().surface)
        doc.undoManager.undo()
        XCTAssertEqual(try relief().pattern?.picture, replaced)
        try doc.resetMusicNotes(id)
        XCTAssertNil(try layer().relief)
        XCTAssertFalse(doc.state.workingModel.referencedPaths.contains(replaced.image.asset))
        doc.undoManager.undo()
        let again = await doc.save()
        XCTAssertTrue(again)
        XCTAssertTrue(exists(replaced.image.asset))
    }

    func testPausedFramesShowTheCustomPattern() async throws {
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try await addPicture()
        await doc.waitForPreview()
        let resources = try XCTUnwrap(doc.previewResources)
        XCTAssertEqual(resources.musicNotes?.pictures.count, 1)
        let surface = WSSPreviewSurface(document: doc)
        defer { surface.shutdown() }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 300), styleMask: .titled,
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = surface
        window.orderFrontRegardless()
        defer { window.close() }
        surface.update(resources: resources, playing: false)
        surface.layoutSubtreeIfNeeded()
        let player = try XCTUnwrap(surface.player)
        let start = player.elapsed
        for _ in 0..<100 where !surface.frameControls.forward {
            try await Task.sleep(for: .milliseconds(20))
        }
        surface.stepFrame(.forward)
        XCTAssertEqual(player.elapsed, start + 1.0 / 30, accuracy: 1e-6)
        for _ in 0..<100 where !surface.frameControls.backward {
            try await Task.sleep(for: .milliseconds(20))
        }
        surface.stepFrame(.backward)
        XCTAssertEqual(player.elapsed, start, accuracy: 1e-6)
        // A slider keeps the prepared picture and the shown time.
        try doc.setMusicNotesRelief(.pictureSize, value: 90, layer: id)
        await doc.waitForPreview()
        let next = try XCTUnwrap(doc.previewResources)
        XCTAssertTrue(next.musicNotes === resources.musicNotes)
        surface.update(resources: next, playing: false)
        XCTAssertEqual(try XCTUnwrap(surface.player).elapsed, start, accuracy: 1e-6)
    }

    func testFirstActivationStartsWithGoldAndLaterOnesKeepSettings() throws {
        let before = try layer()
        XCTAssertNil(before.relief)
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        XCTAssertEqual(try relief(), Relief())
        XCTAssertEqual(try layer().shownColor, Relief.Material.gold.color)
        XCTAssertEqual(try layer().reliefMaterial, .gold)
        XCTAssertNil(try relief().activeShadow)
        XCTAssertEqual(try relief().outlineWidth, 0)
        doc.undoManager.undo()
        XCTAssertEqual(try layer(), before)
        doc.undoManager.redo()

        try doc.applyMusicNotesMaterial(.silver, layer: id)
        try doc.setMusicNotesRelief(.gloss, value: 33.3, layer: id)
        try doc.changeMusicNotesRelief(id, name: "Edge") { $0.choose(.rim) }
        try doc.changeMusicNotes(id, name: "Color") { $0.color.red = 0.25 }
        let custom = try layer()
        XCTAssertNil(custom.reliefMaterial)
        try doc.setMusicNotesReliefEnabled(false, layer: id)
        XCTAssertNil(try layer().activeRelief)
        var expected = custom
        expected.relief?.enabled = false
        XCTAssertEqual(try layer(), expected)
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        XCTAssertEqual(try layer(), custom)
    }

    func testMaterialsChangeOnlyColorMetalAndGloss() throws {
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try doc.changeMusicNotesRelief(id, name: "All") {
            $0.choose(.bevel)
            $0.height = 1.3
            $0.clef = .joined
            $0.light.direction = 20
            $0.shadow = .init()
            $0.outline = .init()
        }
        let red = WSSFogConfiguration.Color(red: 0.8, green: 0.1, blue: 0.1)
        for placement in WSSMusicNotesLayer.Placement.allCases {
            try doc.changeMusicNotesPlacement(id, name: "Placement") { $0.placement = placement }
            for material in Relief.Material.allCases {
                try doc.changeMusicNotesPlacement(id, name: "Color") { $0.shownColor = red }
                var expected = try layer()
                try doc.applyMusicNotesMaterial(material, layer: id)
                expected.relief?.metallic = material.metallic
                expected.relief?.gloss = material.gloss
                // Lacquer and matte keep the chosen color.
                expected.shownColor = material.color ?? red
                XCTAssertEqual(try layer(), expected, "\(placement) \(material)")
                XCTAssertEqual(try layer().reliefMaterial, material)
                try doc.setMusicNotesRelief(.metallic, value: 50, layer: id)
                XCTAssertNil(try layer().reliefMaterial)
                XCTAssertEqual(try relief().gloss, material.gloss)
                XCTAssertEqual(try layer().shownColor, material.color ?? red)
            }
        }
    }

    func testPatternChoiceKeepsChangedValuesAndReturnsAfterTurningOff() throws {
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try doc.changeMusicNotesRelief(id, name: "Pattern") {
            $0.pattern = .init()
            $0.pattern?.enabled = true
            $0.pattern?.choose(.weave)
        }
        XCTAssertEqual(try relief().pattern?.form, .raised)
        try doc.setMusicNotesRelief(.patternDirection, value: 12, layer: id)
        try doc.changeMusicNotesRelief(id, name: "Pattern") { $0.pattern?.choose(.hammered) }
        let chosen = try XCTUnwrap(relief().pattern)
        XCTAssertEqual(chosen.form, .engraved)
        XCTAssertEqual(chosen.direction, 12)
        XCTAssertEqual(Relief.Parameter.patternDirection.defaultValue(for: try relief()), 0)
        try doc.changeMusicNotesRelief(id, name: "Off") { $0.pattern?.enabled = false }
        XCTAssertNil(try layer().activePattern)
        try doc.changeMusicNotesRelief(id, name: "On") { $0.pattern?.enabled = true }
        XCTAssertEqual(try layer().activePattern, chosen)
        // Materials do not touch the pattern.
        try doc.applyMusicNotesMaterial(.lacquer, layer: id)
        XCTAssertEqual(try relief().pattern, chosen)
    }

    func testProfileWidthsFollowUntilChanged() {
        var relief = Relief()
        relief.choose(.bevel)
        XCTAssertEqual(relief.width, 0.03)
        relief.choose(.rim)
        XCTAssertEqual(relief.width, 0.045)
        relief.width = 0.06
        relief.choose(.round)
        XCTAssertEqual(relief.width, 0.06)
    }

    func testEveryNumberKeepsItsRangeAndResets() async throws {
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try await addPicture()
        for profile in Relief.Profile.allCases {
            try doc.changeMusicNotesRelief(id, name: "Profile") { $0.choose(profile) }
            for parameter in Relief.Parameter.allCases {
                let range = parameter.range
                let standard = parameter.defaultValue(for: try relief())
                XCTAssertTrue(range.contains(standard), parameter.rawValue)
                let original = try relief()
                for value in [range.lowerBound, range.upperBound] {
                    try doc.setMusicNotesRelief(parameter, value: value, layer: id)
                    XCTAssertEqual(parameter.value(in: try relief()), value)
                    XCTAssertNoThrow(try relief().validate())
                }
                for bad in [range.lowerBound - 0.01, range.upperBound + 0.01, .nan] {
                    let kept = try relief()
                    XCTAssertThrowsError(
                        try doc.setMusicNotesRelief(parameter, value: bad, layer: id))
                    XCTAssertEqual(try relief(), kept)
                }
                try doc.setMusicNotesRelief(parameter, value: standard, layer: id)
                for other in Relief.Parameter.allCases {
                    XCTAssertEqual(other.value(in: try relief()), other.value(in: original))
                }
                XCTAssertTrue(range.contains(parameter.rounded(range.lowerBound)))
                XCTAssertTrue(range.contains(parameter.rounded(range.upperBound)))
                // One keyboard step always moves the value.
                let span = range.upperBound - range.lowerBound
                for start in stride(from: 0.0, to: 0.99, by: 0.0137) {
                    let shown = parameter.rounded(range.lowerBound + start * span)
                    let position = (shown - range.lowerBound) / span
                    let next = WSSFineSliderPosition.stepped(position, up: true)
                    XCTAssertGreaterThan(
                        parameter.rounded(range.lowerBound + next * span), shown,
                        parameter.rawValue)
                }
            }
        }
    }

    func testSliderDragIsOneUndoStepAndPreparesNothing() async throws {
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try await addPicture()
        let before = try layer()
        let revision = doc.state.workingRevision
        try doc.setMusicNotesRelief(.gloss, value: 82, layer: id)
        XCTAssertEqual(doc.state.workingRevision, revision)
        for parameter in Relief.Parameter.allCases where parameter.hasSlider {
            XCTAssertTrue(doc.beginMusicNotesRelief(parameter, layer: id))
            let range = parameter.range
            for value in [range.lowerBound, range.upperBound, range.lowerBound] {
                try doc.setMusicNotesRelief(parameter, value: value, layer: id)
            }
            doc.endMusicNotesRelief()
            XCTAssertEqual(doc.undoManager.undoActionName, parameter.title)
            doc.undoManager.undo()
            XCTAssertEqual(try layer(), before, parameter.rawValue)
            doc.undoManager.redo()
            XCTAssertEqual(parameter.value(in: try relief()), range.lowerBound)
            doc.undoManager.undo()
        }
        // Undo during an open drag ends it.
        XCTAssertTrue(doc.beginMusicNotesRelief(.gloss, layer: id))
        try doc.setMusicNotesRelief(.gloss, value: 10, layer: id)
        doc.undoManager.undo()
        XCTAssertNil(doc.musicNotesReliefDrag)
        XCTAssertEqual(try layer(), before)
        doc.acceptInput = { false }
        doc.hasRejectedDraft = { true }
        XCTAssertFalse(doc.beginMusicNotesRelief(.gloss, layer: id))
        try doc.setMusicNotesReliefEnabled(false, layer: id)
        try doc.resetMusicNotesRelief(id)
        XCTAssertEqual(try layer(), before)
        doc.acceptInput = nil
        doc.hasRejectedDraft = nil
    }

    /// Ordinary parameters reuse the prepared shapes; only a new shape needs more.
    func testMaterialChangesReuseThePreparedShapes() async throws {
        try doc.changeMusicNotesPlacement(id, name: "Single") {
            $0.placement = .freeSingle
            $0.freeSymbol = .init()
            $0.freeSymbol?.symbol = .quarter
        }
        for other in doc.identity.layers.dropFirst() {
            try doc.changeMusicNotesPlacement(other.id, name: "Flat") { $0.relief = nil }
        }
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try await addPicture()
        let saved = await doc.save()
        XCTAssertTrue(saved)
        var model = doc.state.workingModel
        var resources = try WSSStaticResources(
            scene: model.scene(), assets: model.assetSource(root: project.handle.root),
            device: WSSStaticTests().device())
        let count = WSSMusicNotesPreparedMotif.preparations
        func update() throws {
            let next = doc.state.workingModel
            resources = try XCTUnwrap(resources.updatingTransforms(from: model, to: next))
            model = next
        }
        for material in Relief.Material.allCases {
            try doc.applyMusicNotesMaterial(material, layer: id)
            try update()
        }
        for parameter in Relief.Parameter.allCases {
            try doc.setMusicNotesRelief(parameter, value: parameter.range.upperBound, layer: id)
            try update()
        }
        for profile in Relief.Profile.allCases {
            try doc.changeMusicNotesRelief(id, name: "Profile") { $0.choose(profile) }
            try update()
        }
        for enabled in [false, true] {
            try doc.setMusicNotesReliefEnabled(enabled, layer: id)
            try update()
        }
        // Without its picture the scene is prepared again and the tile is released.
        try doc.resetMusicNotesRelief(id)
        XCTAssertNil(
            try resources.updatingTransforms(from: model, to: doc.state.workingModel))
        XCTAssertEqual(WSSMusicNotesPreparedMotif.preparations, count)
    }

    func testResetKeepsIndependentSettings() throws {
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try doc.changeMusicNotes(id, name: "Notes") {
            $0.size = 1024
            $0.speed = 12
            $0.symbols = [.trebleClef, .double]
            $0.color = .init(red: 0.1, green: 0.2, blue: 0.3)
        }
        var expected = try layer()
        try doc.changeMusicNotesRelief(id, name: "All") {
            $0.choose(.rim)
            $0.metallic = 0.2
            $0.light.reflection = 2
            $0.pattern = .init(.weave)
            $0.pattern?.enabled = true
            $0.shadow = .init()
            $0.shadow?.enabled = true
            $0.outline = .init()
            $0.outline?.enabled = true
        }
        let changed = try layer()
        try doc.resetMusicNotesRelief(id)
        expected.relief = .init()
        XCTAssertEqual(try layer(), expected)
        doc.undoManager.undo()
        XCTAssertEqual(try layer(), changed)
        // Changing the notes and the placement keeps the relief.
        try doc.setMusicNoteSymbol(.trebleClef, enabled: false, layer: id)
        XCTAssertFalse(try layer().showsTrebleClef)
        XCTAssertEqual(try layer().relief, changed.relief)
        try doc.resetMusicNotes(id)
        XCTAssertNil(try layer().relief)
    }

    func testDuplicateSaveAndReopen() async throws {
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try doc.applyMusicNotesMaterial(.copper, layer: id)
        try doc.changeMusicNotesRelief(id, name: "Shadow") {
            $0.shadow = .init()
            $0.shadow?.enabled = true
            $0.pattern = .init(.diamonds)
            $0.pattern?.enabled = true
            $0.pattern?.direction = -12.5
        }
        let ids = Set(doc.identity.layers.map(\.id))
        try await doc.duplicateLayer(id)
        let copy = try XCTUnwrap(doc.identity.layers.first { !ids.contains($0.id) }).id
        XCTAssertEqual(doc.musicNotesLayer(copy)?.relief, try relief())
        try doc.setMusicNotesRelief(.gloss, value: 5, layer: copy)
        XCTAssertEqual(try relief().gloss, 0.8)
        // One layer off, one on: both states are stored.
        try doc.setMusicNotesReliefEnabled(false, layer: id)
        let expected = doc.state.workingModel
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(project.handle.wallpaper)
        XCTAssertEqual(reopened.document, expected)
    }

    /// One editing session with everything the raised effect offers, on two layers.
    func testWholeSessionSurvivesUndoRedoResetsAndReopening() async throws {
        let original = doc.state.workingModel
        try doc.changeMusicNotes(id, name: "Size") { $0.size = 1024 }
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try doc.applyMusicNotesMaterial(.copper, layer: id)
        try doc.changeMusicNotesRelief(id, name: "Edge") {
            $0.choose(.rim)
            $0.clef = .joined
            $0.shadow = .init()
            $0.shadow?.enabled = true
            $0.outline = .init()
            $0.outline?.enabled = true
        }
        try await doc.importMusicNotesImage(
            WSSNoteTexture.waves.url(in: Localization.bundle), as: .surface, layer: id)
        try doc.setMusicNotesSurface(.scale, value: 50, layer: id)
        try await addPicture()
        try doc.setMusicNotesRelief(.pictureSize, value: 80, layer: id)
        let first = try layer()

        // The copy goes its own way.
        let ids = Set(doc.identity.layers.map(\.id))
        try await doc.duplicateLayer(id)
        let copy = try XCTUnwrap(doc.identity.layers.first { !ids.contains($0.id) }).id
        doc.select(.layer(copy))
        try doc.setMusicNotesRelief(.lightDirection, value: 300, layer: copy)
        try doc.changeMusicNotesRelief(copy, name: "Kind") { $0.pattern?.choose(.hammered) }
        XCTAssertEqual(try layer(), first)

        // Single values, the section and the whole layer return to their defaults.
        for parameter in Relief.Parameter.allCases {
            let relief = try XCTUnwrap(doc.musicNotesLayer(copy)?.relief)
            try doc.setMusicNotesRelief(
                parameter, value: parameter.defaultValue(for: relief), layer: copy)
        }
        let reset = try XCTUnwrap(doc.musicNotesLayer(copy)?.relief)
        XCTAssertEqual(reset.light.direction, 125)
        XCTAssertEqual(reset.pattern?.kind, .hammered)
        XCTAssertNotNil(reset.pattern?.picture)
        try doc.resetMusicNotesRelief(copy)
        XCTAssertEqual(doc.musicNotesLayer(copy)?.relief, Relief())
        XCTAssertEqual(doc.musicNotesLayer(copy)?.surface, first.surface)
        try doc.resetMusicNotes(copy)
        XCTAssertNil(doc.musicNotesLayer(copy)?.relief)
        XCTAssertNil(doc.musicNotesLayer(copy)?.surface)
        XCTAssertEqual(doc.musicNotesLayer(copy)?.notes, .init())
        XCTAssertEqual(try layer(), first)

        let final = doc.state.workingModel
        var steps = 0
        while doc.undoManager.canUndo {
            doc.undoManager.undo()
            steps += 1
        }
        XCTAssertEqual(doc.state.workingModel, original)
        while doc.undoManager.canRedo {
            doc.undoManager.redo()
            steps -= 1
        }
        XCTAssertEqual(steps, 0)
        XCTAssertEqual(doc.state.workingModel, final)
        await doc.waitForPreview()
        XCTAssertNil(doc.previewError)

        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(project.handle.wallpaper)
        XCTAssertEqual(reopened.document, final)
    }

    func testTextsExistInBothLanguages() throws {
        var keys = [
            "title", "enabled", "enabledHelp", "materialSection", "material", "materialHint",
            "material.individual", "edge", "profile", "clef", "clefHelp", "light", "extras",
            "shadow", "shadowHelp", "outline", "outlineHelp", "reset", "resetHelp", "resetValue",
            "patternSection", "pattern", "patternHelp", "patternKind", "patternForm",
            "patternFormHelp", "patternImageHint", "patternImageMissing",
            "pictureHint", "pictureMissing", "addPicture", "replacePicture", "removePicture",
            "choosePicture", "exchangePicture",
        ]
        keys += Relief.Material.allCases.map { "material." + $0.rawValue }
        keys += Relief.Profile.allCases.map { "profile." + $0.rawValue }
        keys += Relief.Clef.allCases.map { "clef." + $0.rawValue }
        for parameter in Relief.Parameter.allCases {
            keys.append(parameter.rawValue + "Help")
            // The numbers of a picture share the titles of the other patterns.
            if !parameter.rawValue.hasPrefix("picture") { keys.append(parameter.rawValue) }
        }
        keys += WSSReliefPattern.Kind.allCases.map { "pattern." + $0.rawValue }
        keys += WSSReliefPattern.Form.allCases.map { "patternForm." + $0.rawValue }
        keys = keys.map { "relief." + $0 }
        keys += WSSMusicNotesSurface.Parameter.allCases.flatMap {
            ["surface." + $0.rawValue, "surface." + $0.rawValue + "Help"]
        }
        for language in ["de", "en"] {
            let path = try XCTUnwrap(
                Localization.bundle.path(forResource: language, ofType: "lproj"))
            let bundle = try XCTUnwrap(Bundle(path: path))
            for key in keys {
                let full = "editor.musicNotes." + key
                XCTAssertNotEqual(
                    bundle.localizedString(forKey: full, value: full, table: nil), full, language)
            }
        }
    }

    // MARK: Inspector

    private func nodes(_ any: Any, _ depth: Int = 0) -> [NSObject] {
        guard depth < 40, let object = any as? NSObject else { return [] }
        var result = [object]
        if object.responds(to: #selector(NSAccessibilityProtocol.accessibilityChildren)),
            let children = object.value(forKey: "accessibilityChildren") as? [Any]
        {
            result += children.flatMap { nodes($0, depth + 1) }
        }
        return result
    }

    func testInspectorShowsOnlyRelevantSettings() async throws {
        _ = NSApplication.shared
        enableEnhancedUserInterface()
        try doc.changeMusicNotes(id, name: "Symbols") { $0.symbols = [.quarter] }
        let controls = AnyView(
            WSSMusicNotesReliefControls(
                document: doc, layer: id, initiallyExpanded: true
            ).fixedSize(horizontal: false, vertical: true)
                .padding(12).frame(width: 330, height: 1650, alignment: .top)
                .background(Color(nsColor: .windowBackgroundColor)))
        let host = NSHostingView(rootView: controls)
        let window = NSWindow(
            contentRect: NSRect(x: 40, y: 40, width: 330, height: 1650), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }

        func settle() async throws {
            for _ in 0..<4 {
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(50))
            }
        }
        func picture(_ name: String) throws {
            guard let folder = ProcessInfo.processInfo.environment["RELIEF_PICTURES"]
            else { return }
            let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: image)
            try image.representation(using: .png, properties: [:])?.write(
                to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
        }
        func shown() -> Set<String> {
            let prefix = "wss.musicNotes.relief."
            return Set(
                nodes(host).compactMap { node -> String? in
                    guard node.responds(to: NSSelectorFromString("accessibilityIdentifier")),
                        let name = node.value(forKey: "accessibilityIdentifier") as? String,
                        name.hasPrefix(prefix)
                    else { return nil }
                    return String(name.dropFirst(prefix.count))
                })
        }

        try await settle()
        XCTAssertEqual(shown(), ["enabled"])
        try picture("aus")
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try await settle()
        var visible = shown()
        for name in ["material", "profile", "slider.gloss", "slider.width", "shadow", "reset"] {
            XCTAssertTrue(visible.contains(name), name)
        }
        for name in ["clef", "slider.shadowOpacity", "slider.outlineWidth", "reset.gloss"] {
            XCTAssertFalse(visible.contains(name), name)
        }
        XCTAssertTrue(visible.contains("pattern"))
        XCTAssertFalse(visible.contains("patternKind"))
        try picture("gold")
        try doc.setMusicNoteSymbol(.trebleClef, enabled: true, layer: id)
        try doc.setMusicNotesRelief(.gloss, value: 40, layer: id)
        try doc.changeMusicNotesRelief(id, name: "Options") {
            $0.shadow = .init()
            $0.shadow?.enabled = true
            $0.outline = .init()
            $0.outline?.enabled = true
            $0.pattern = .init(.hammered)
            $0.pattern?.enabled = true
        }
        try await settle()
        visible = shown()
        for name in ["patternKind", "patternForm", "slider.patternSize", "slider.patternDirection"]
        {
            XCTAssertTrue(visible.contains(name), name)
        }
        for name in ["clef", "slider.shadowOpacity", "slider.outlineWidth", "reset.gloss"] {
            XCTAssertTrue(visible.contains(name), name)
        }
        try picture("alles")
        // Every slider, choice and field has a spoken name.
        for node in nodes(host)
        where node.responds(to: NSSelectorFromString("accessibilityRole"))
            && ["AXSlider", "AXPopUpButton", "AXCheckBox"].contains(
                node.value(forKey: "accessibilityRole") as? String)
        {
            // Before macOS 27 the nodes of SwiftUI have no title. Asking for it raises an exception.
            func text(_ key: String) -> String {
                guard node.responds(to: NSSelectorFromString(key)) else { return "" }
                return node.value(forKey: key) as? String ?? ""
            }
            let label = text("accessibilityLabel")
            let title = text("accessibilityTitle")
            XCTAssertFalse(label.isEmpty && title.isEmpty, "\(node)")
        }
        func fields(_ view: NSView) -> [NSTextField] {
            let own = (view as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? []
            return own + view.subviews.flatMap(fields)
        }
        let typed = fields(host)
        // Only the three numbers of a custom pattern are not shown.
        XCTAssertEqual(typed.count, Relief.Parameter.allCases.count - 3)
        XCTAssertTrue(typed.allSatisfy { !($0.accessibilityLabel() ?? "").isEmpty })
        // Typed values reach the document, values outside the range do not.
        let gloss = try XCTUnwrap(
            typed.first { $0.accessibilityLabel()?.hasPrefix(Relief.text("gloss")) == true })
        let coordinator = try XCTUnwrap(gloss.delegate as? WSSParameterTextField.Coordinator)
        gloss.stringValue = "55"
        XCTAssertTrue(coordinator.accept(gloss))
        XCTAssertEqual(try relief().gloss, 0.55)
        gloss.stringValue = "101"
        XCTAssertFalse(coordinator.accept(gloss))
        XCTAssertEqual(try relief().gloss, 0.55)
        gloss.stringValue = "55"
        XCTAssertTrue(coordinator.accept(gloss))
        // An image has its own size and direction. Without one the hint says what is missing.
        try doc.changeMusicNotesRelief(id, name: "Image") { $0.pattern?.choose(.image) }
        try await settle()
        visible = shown()
        XCTAssertTrue(visible.isSuperset(of: ["patternForm", "slider.patternStrength"]))
        XCTAssertTrue(visible.contains("imageMissing"))
        XCTAssertFalse(visible.contains("slider.patternSize"))
        XCTAssertFalse(visible.contains("slider.patternDirection"))
        try picture("bild")
        try doc.changeMusicNotesRelief(id, name: "Custom") { $0.pattern?.choose(.custom) }
        try await settle()
        visible = shown()
        XCTAssertTrue(visible.isSuperset(of: ["choosePicture", "pictureMissing"]))
        XCTAssertFalse(visible.contains("patternForm"))
        XCTAssertFalse(visible.contains("removePicture"))
        try picture("eigenes-leer")
        try await addPicture()
        try doc.setMusicNotesRelief(.pictureSize, value: 80, layer: id)
        try await settle()
        try await settle()
        visible = shown()
        for name in [
            "choosePicture", "removePicture", "pictureHint", "patternForm",
            "slider.pictureStrength", "slider.pictureSize", "slider.pictureDirection",
            "reset.pictureSize",
        ] {
            XCTAssertTrue(visible.contains(name), name)
        }
        for name in ["pictureMissing", "slider.patternSize", "reset.pictureStrength"] {
            XCTAssertFalse(visible.contains(name), name)
        }
        try picture("eigenes")
        try doc.changeMusicNotesRelief(id, name: "Image") { $0.pattern?.choose(.image) }
        let texture = try XCTUnwrap(WSSNoteTexture.allCases.first).url(in: Localization.bundle)
        try await doc.importMusicNotesImage(texture, as: .surface, layer: id)
        try doc.setMusicNotesSurface(.rotation, value: 30, layer: id)
        try await settle()
        XCTAssertTrue(shown().contains("imageHint"))
        host.rootView = AnyView(
            WSSMusicNotesSurfaceControls(
                document: doc, layer: id, surface: try layer().surface, initiallyExpanded: true
            ).fixedSize(horizontal: false, vertical: true)
                .padding(12).frame(width: 330, height: 1650, alignment: .top)
                .background(Color(nsColor: .windowBackgroundColor)))
        try await settle()
        let surface = Set(
            nodes(host).compactMap { node -> String? in
                guard node.responds(to: NSSelectorFromString("accessibilityIdentifier"))
                else { return nil }
                return node.value(forKey: "accessibilityIdentifier") as? String
            })
        XCTAssertTrue(surface.contains("wss.musicNotes.surface.slider.scale"))
        XCTAssertTrue(surface.contains("wss.musicNotes.surface.reset.rotation"))
        XCTAssertFalse(surface.contains("wss.musicNotes.surface.reset.scale"))
        try picture("oberflaeche")
        host.rootView = controls
        try await settle()
        try doc.setMusicNotesReliefEnabled(false, layer: id)
        try await settle()
        XCTAssertEqual(shown(), ["enabled"])
    }
}
