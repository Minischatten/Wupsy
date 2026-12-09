import Metal
import XCTest

@testable import Wupsy

/// The target puddle of a drop source (order T3): permanent references in the scene format,
/// the behavior when the target is missing, hidden or lies above the source, and the
/// inspector's operations on the link.
@MainActor final class WSSSlimeTargetPuddleTests: XCTestCase {
    // MARK: Scene format

    private func wholeWallpaper() throws -> WSSSceneDocumentV1 {
        try WSSSlimeTargetFixtures.loadWhole().model
    }

    private func slimes(_ model: WSSSceneDocumentV1) -> [WSSSlimeLayer] {
        model.layers.compactMap {
            if case .slime(let layer) = $0.content { return layer }
            return nil
        }
    }

    private func puddle(_ model: WSSSceneDocumentV1) throws -> WSSSlimePuddleLayer {
        try XCTUnwrap(
            model.layers.compactMap {
                if case .slimePuddle(let layer) = $0.content { return layer }
                return nil
            }.first)
    }

    func testTheTestWallpaperHasPermanentReferences() throws {
        let model = try wholeWallpaper()
        let id = try XCTUnwrap(puddle(model).id)
        let sources = slimes(model)
        XCTAssertEqual(sources.map(\.configuration.mode), [.directDrop, .hangingThread])
        XCTAssertEqual(sources.map(\.configuration.targetPuddle), [id, id])
        // On by default, so it is not written.
        XCTAssertEqual(sources.map(\.configuration.targetPerspective), [true, true])
        XCTAssertNoThrow(try model.scene())
    }

    func testRoundTripAndKeysAreWrittenOnlyWhenUsed() throws {
        var model = try wholeWallpaper()
        let text = String(decoding: try model.encoded(), as: UTF8.self)
        XCTAssertTrue(text.contains("\"puddleID\""))
        XCTAssertTrue(text.contains("\"targetPuddle\""))
        XCTAssertFalse(text.contains("targetPerspective"))
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: model.encoded()), model)
        // Perspective off is written together with the target.
        for index in model.layers.indices {
            guard case .slime(var layer) = model.layers[index].content else { continue }
            layer.configuration.targetPerspective = false
            model.layers[index].content = .slime(layer)
        }
        let flat = try model.encoded()
        XCTAssertTrue(String(decoding: flat, as: UTF8.self).contains("\"targetPerspective\""))
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: flat), model)
        // Without any link nothing of it is written, and the stored layers do not change.
        for index in model.layers.indices {
            switch model.layers[index].content {
            case .slime(var layer):
                layer.configuration.targetPuddle = nil
                layer.configuration.targetPerspective = true
                model.layers[index].content = .slime(layer)
            case .slimePuddle(var layer):
                layer.id = nil
                model.layers[index].content = .slimePuddle(layer)
            default: break
            }
        }
        let plain = String(decoding: try model.encoded(), as: UTF8.self)
        for key in ["puddleID", "targetPuddle", "targetPerspective"] {
            XCTAssertFalse(plain.contains(key), key)
        }
    }

    func testExistingWallpapersStayUnchanged() throws {
        let root = WSSSlimeTargetFixtures.root("WSS-Slime-Puddle-v1")
        let model = try WSSSceneDocumentV1.load(
            entry: root.appendingPathComponent("scene.wss.json"), root: root)
        let text = String(decoding: try model.encoded(), as: UTF8.self)
        for key in ["puddleID", "targetPuddle", "targetPerspective"] {
            XCTAssertFalse(text.contains(key), key)
        }
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: model.encoded()), model)
    }

    func testPerspectiveWithoutTargetAndDuplicatePuddleIDsAreRejected() throws {
        let model = try wholeWallpaper()
        // Perspective off without a target is not a valid layer.
        // Written by hand: the encoder never writes it without a target.
        var json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: model.encoded()) as? [String: Any])
        var layers = try XCTUnwrap(json["layers"] as? [[String: Any]])
        let at = try XCTUnwrap(layers.firstIndex { $0["type"] as? String == "slime" })
        var slime = try XCTUnwrap(layers[at]["slime"] as? [String: Any])
        slime["targetPerspective"] = false
        layers[at]["slime"] = slime
        json["layers"] = layers
        // With the target it is valid, without it the layer is rejected.
        XCTAssertNoThrow(
            try WSSSceneDocumentV1.decode(data: JSONSerialization.data(withJSONObject: json)))
        slime["targetPuddle"] = nil
        layers[at]["slime"] = slime
        json["layers"] = layers
        XCTAssertThrowsError(
            try WSSSceneDocumentV1.decode(data: JSONSerialization.data(withJSONObject: json)))
        // Two puddles with the same identity.
        var twice = model
        let first = try XCTUnwrap(
            twice.layers.first {
                if case .slimePuddle = $0.content { return true } else { return false }
            })
        twice.layers.insert(first, at: 1)
        XCTAssertThrowsError(try twice.scene())
        // A target that no puddle has is valid: the link just takes no effect.
        var dangling = model
        for index in dangling.layers.indices {
            guard case .slime(var layer) = dangling.layers[index].content else { continue }
            layer.configuration.targetPuddle = UUID()
            dangling.layers[index].content = .slime(layer)
        }
        XCTAssertNoThrow(try dangling.scene())
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: dangling.encoded()), dangling)
    }

    // MARK: Missing, hidden and misplaced targets

    private struct Prepared {
        let scene: WSSScene
        let surfaces: [Int: WSSSlimePuddlePrepared]
        let source: Int
        let puddle: Int
        let device: MTLDevice

        func edit(_ change: (inout WSSScene) -> Void) -> WSSScene {
            var scene = scene
            change(&scene)
            return scene
        }

        func states(_ scene: WSSScene) throws -> [Int: WSSSlimeTargetState] {
            try WSSSlimeTargetPlanner.plan(scene: scene, surfaces: surfaces).states
        }

        func hits(_ scene: WSSScene, count: Int = 30) throws -> Int {
            guard let interaction = try WSSSlimePuddleInteraction(scene: scene, surfaces: surfaces)
            else { return 0 }
            return interaction.sources.drops(from: 0, to: 40).prefix(count).filter {
                interaction.hit($0) != nil
            }.count
        }
    }

    private func prepared() throws -> Prepared {
        let (model, scene, folder) = try WSSSlimeTargetFixtures.load()
        let device = try WSSStaticTests().device()
        let resources = try WSSStaticResources(
            scene: scene, assets: model.assetSource(root: folder), device: device)
        return Prepared(
            scene: scene, surfaces: resources.slimePuddles,
            source: try XCTUnwrap(
                scene.layers.firstIndex {
                    if case .slime = $0 { return true } else { return false }
                }),
            puddle: try XCTUnwrap(
                scene.layers.firstIndex {
                    if case .slimePuddle = $0 { return true } else { return false }
                }), device: device)
    }

    private func source(_ scene: WSSScene, _ index: Int) throws -> WSSSlimeLayer {
        guard case .slime(let layer) = scene.layers[index] else { throw XCTSkip("not a source") }
        return layer
    }

    private func setSource(
        _ scene: inout WSSScene, _ index: Int, _ change: (inout WSSSlimeLayer) -> Void
    ) {
        guard case .slime(var layer) = scene.layers[index] else { return }
        change(&layer)
        scene.layers[index] = .slime(layer)
    }

    func testLinkedSourceIsPlannedAndTheReportNamesTheEffectiveValues() throws {
        let p = try prepared()
        let state = try XCTUnwrap(p.states(p.scene)[p.source])
        let report = try XCTUnwrap(state.report)
        XCTAssertEqual(report.layer, p.source)
        XCTAssertGreaterThan(report.effectiveDistance, report.storedDistance)
        XCTAssertEqual(report.effectiveInterval, report.storedInterval)
        XCTAssertFalse(report.lengthensInterval)
        XCTAssertGreaterThan(
            try p.hits(
                WSSSlimeTargetFixtures.plan(
                    scene: p.scene, surfaces: p.surfaces, .perspective
                ).scene), 20)
    }

    func testMissingHiddenAndMisplacedTargetsTakeNoEffectAndNeverSwitchPuddle() throws {
        let p = try prepared()
        // A second puddle that must never be taken instead: a copy with its own identity.
        guard case .slimePuddle(var other) = p.scene.layers[p.puddle] else { return XCTFail() }
        other.id = UUID()
        func withSecondPuddle(_ scene: WSSScene) -> WSSScene {
            var scene = scene
            scene.layers.insert(.slimePuddle(other), at: p.puddle + 1)
            return scene
        }
        let source = p.source + 1
        // Missing.
        var scene = withSecondPuddle(p.scene)
        setSource(&scene, source) { $0.configuration.targetPuddle = UUID() }
        XCTAssertEqual(try p.states(scene)[source], .missing)
        // The drops do not hit the other puddle, which lies below the source as well.
        XCTAssertEqual(try planned(scene, p).hits, 0)
        // Hidden.
        scene = withSecondPuddle(p.scene)
        if case .slimePuddle(var hidden) = scene.layers[p.puddle] {
            hidden.visible = false
            scene.layers[p.puddle] = .slimePuddle(hidden)
        }
        XCTAssertEqual(try p.states(scene)[source], .hidden)
        XCTAssertEqual(try planned(scene, p).hits, 0)
        // The source lies below the puddle in the layer list.
        scene = p.scene
        let layer = scene.layers.remove(at: p.source)
        scene.layers.insert(layer, at: 0)
        if case .slime = scene.layers[0] {} else { XCTFail() }
        XCTAssertEqual(try p.states(scene)[0], .below)
        // Linked again above: the stored link is the same, it takes effect again.
        XCTAssertNotNil(try p.states(p.scene)[p.source]?.report)
    }

    private func planned(_ scene: WSSScene, _ p: Prepared) throws -> (scene: WSSScene, hits: Int) {
        let (result, _) = try WSSSlimeTargetPlanner.plan(scene: scene, surfaces: p.surfaces)
        // The surfaces are keyed by the layer index of the puddle they were made for.
        var surfaces: [Int: WSSSlimePuddlePrepared] = [:]
        for (index, node) in result.layers.enumerated() {
            if case .slimePuddle = node, let surface = p.surfaces[p.puddle] {
                surfaces[index] = surface
            }
        }
        let interaction = try WSSSlimePuddleInteraction(scene: result, surfaces: surfaces)
        let hits =
            interaction?.sources.drops(from: 0, to: 40).prefix(30).filter {
                interaction?.hit($0) != nil
            }.count ?? 0
        return (result, hits)
    }

    func testWithoutALinkTheDropsMeetThePuddleBelowAsBefore() throws {
        let p = try prepared()
        let scene = p.edit { setSource(&$0, p.source) { $0.configuration.targetPuddle = nil } }
        XCTAssertNil(try p.states(scene)[p.source])
        let (result, _) = try WSSSlimeTargetPlanner.plan(scene: scene, surfaces: p.surfaces)
        XCTAssertNil(try source(result, p.source).configuration.puddleTarget)
        // The stored distance ends in the middle of the puddle: the natural interaction.
        XCTAssertGreaterThan(try p.hits(scene), 10)
    }

    func testBudgetLengthensTheIntervalOfEverySourceByTheSameFactor() throws {
        let (model, scene, folder) = try WSSSlimeTargetFixtures.load(budget: true)
        let device = try WSSStaticTests().device()
        let surfaces = try WSSStaticResources(
            scene: scene, assets: model.assetSource(root: folder), device: device
        ).slimePuddles
        var many = scene
        guard
            let sourceIndex = scene.layers.firstIndex(where: {
                if case .slime = $0 { return true } else { return false }
            }), case .slime(let original) = scene.layers[sourceIndex]
        else { return XCTFail() }
        // Ten sources with different positions and seeds, in two different orders.
        for index in 0..<9 {
            var copy = original
            copy.configuration.variationSeed = UInt32(100 + index)
            copy.transform.center = [Float(500 + 60 * index), copy.transform.center[1]]
            many.layers.append(.slime(copy))
        }
        var reversed = many
        reversed.layers =
            Array(many.layers[0...sourceIndex]) + many.layers[(sourceIndex + 1)...].reversed()
        let one = try WSSSlimeTargetFixtures.plan(scene: many, surfaces: surfaces, .perspective)
        let other = try WSSSlimeTargetFixtures.plan(
            scene: reversed, surfaces: surfaces, .perspective)
        XCTAssertEqual(one.reports.count, 10)
        XCTAssertEqual(Set(one.reports.map(\.effectiveInterval)).count, 1)
        XCTAssertEqual(
            one.reports.map(\.effectiveInterval).sorted(),
            other.reports.map(\.effectiveInterval).sorted())
        XCTAssertTrue(one.reports.allSatisfy(\.lengthensInterval))
        // The stored intervals are untouched.
        for case .slime(let layer) in many.layers {
            XCTAssertEqual(layer.configuration.dropInterval, original.configuration.dropInterval)
        }
        // Planning twice gives the same result.
        let again = try WSSSlimeTargetFixtures.plan(scene: many, surfaces: surfaces, .perspective)
        XCTAssertEqual(one.reports, again.reports)
    }

    /// Moving, scaling or turning the puddle, or changing the source, plans again without
    /// preparing the surface again; a changed mask asks for the full preparation.
    func testTransformUpdatesPlanAgain() throws {
        let (model, scene, folder) = try WSSSlimeTargetFixtures.load()
        let device = try WSSStaticTests().device()
        let resources = try WSSStaticResources(
            scene: scene, assets: model.assetSource(root: folder), device: device)
        let source = try XCTUnwrap(
            scene.layers.firstIndex { if case .slime = $0 { return true } else { return false } })
        func plan(_ resources: WSSStaticResources) throws -> WSSSlimeTargetPlan {
            guard case .slime(let layer) = resources.scene.layers[source] else { throw XCTSkip("") }
            return try XCTUnwrap(layer.configuration.puddleTarget)
        }
        let before = try plan(resources)
        var moved = model
        for index in moved.layers.indices {
            guard case .slimePuddle(var layer) = moved.layers[index].content else { continue }
            layer.transform.center[0] += 120
            layer.transform.rotation = 0.1
            moved.layers[index].content = .slimePuddle(layer)
        }
        let reused = try XCTUnwrap(resources.updatingTransforms(from: model, to: moved))
        XCTAssertEqual(try plan(reused).puddleCenter.x, before.puddleCenter.x + 120, accuracy: 0.01)
        XCTAssertNotEqual(try plan(reused).puddleAxisX, before.puddleAxisX)
        XCTAssertEqual(reused.targetStates.count, 1)
        // A source change: the interval changes the effective interval, not the stored one.
        var changed = moved
        for index in changed.layers.indices {
            guard case .slime(var layer) = changed.layers[index].content else { continue }
            layer.configuration.dropSize = 30
            changed.layers[index].content = .slime(layer)
        }
        let again = try XCTUnwrap(reused.updatingTransforms(from: moved, to: changed))
        XCTAssertEqual(try plan(again).nominalDiameter, 30)
        // The stored scene is not changed by planning.
        XCTAssertNotNil(again.targetStates[source]?.report)
        XCTAssertEqual(
            again.targetStates[source]?.report?.storedDistance, 700)
    }

    // MARK: Resource lifecycle

    private func sourceLayer(_ resources: WSSStaticResources) throws -> (Int, WSSSlimeLayer) {
        for (index, node) in resources.scene.layers.enumerated() {
            if case .slime(let layer) = node { return (index, layer) }
        }
        throw XCTSkip("no source")
    }

    /// Plans and tables are values of the prepared resources: replaced with a changed scene,
    /// gone with the resources, bounded while they live, and no GPU resource of their own.
    func testPlansAreReplacedReleasedAndBounded() throws {
        let (model, scene, folder) = try WSSSlimeTargetFixtures.load()
        let device = try WSSStaticTests().device()
        let assets = try model.assetSource(root: folder)
        weak var firstPlan: WSSSlimeTargetPlan?
        var found = false
        weak var surface: WSSSlimePuddlePrepared?
        var plans: [WSSSlimeTargetPlan] = []
        autoreleasepool {
            var resources: WSSStaticResources? = try? WSSStaticResources(
                scene: scene, assets: assets, device: device)
            if let resources, let (index, layer) = try? sourceLayer(resources),
                let plan = layer.configuration.puddleTarget
            {
                firstPlan = plan
                found = true
                _ = index
                // Bounded caches: many events do not grow them.
                for event in 0..<3000 {
                    _ = plan.target(event: UInt64(event), configuration: layer.configuration)
                }
                XCTAssertLessThanOrEqual(plan.cachedTargetCount, 256)
                // The plan reads the puddle's own prepared surface: no surface, texture or
                // render pass of its own.
                surface = plan.surface
                XCTAssertTrue(
                    resources.slimePuddles.values.contains { $0 === plan.surface })
                // Changing the scene prepares a new plan; the old one is not kept by the new one.
                var changed = model
                for index in changed.layers.indices {
                    guard case .slime(var layer) = changed.layers[index].content else { continue }
                    layer.configuration.dropSize = 30
                    changed.layers[index].content = .slime(layer)
                }
                if let next = try? resources.updatingTransforms(from: model, to: changed),
                    let (_, nextLayer) = try? sourceLayer(next),
                    let nextPlan = nextLayer.configuration.puddleTarget
                {
                    XCTAssertFalse(nextPlan === plan)
                    plans.append(nextPlan)
                }
            }
            resources = nil
        }
        XCTAssertTrue(found)
        XCTAssertNil(firstPlan, "the plan lives with its resources")
        plans.removeAll()
        // Unlinking: the planned scene carries no plan any more.
        var unlinked = scene
        for case (let index, .slime(var layer)) in scene.layers.enumerated() {
            layer.configuration.targetPuddle = nil
            unlinked.layers[index] = .slime(layer)
        }
        let resources = try WSSStaticResources(scene: unlinked, assets: assets, device: device)
        let (_, layer) = try sourceLayer(resources)
        XCTAssertNil(layer.configuration.puddleTarget)
        XCTAssertTrue(resources.targetStates.isEmpty)
        // The measured extents of one surface stay bounded under many placements.
        let surface0 = try XCTUnwrap(resources.slimePuddles.values.first)
        for step in 0..<40 {
            _ = WSSSlimeTargetPlanner.verticalExtent(
                surface0, center: [Float(step), 0], axisX: [1, 0], axisY: [0, 1],
                size: [100, 100])
        }
        XCTAssertLessThanOrEqual(surface0.cachedExtentCount, 8)
    }

    /// Editor preview, the library's prepared resources, the still picture of a thumbnail and the
    /// resting frame of a pause plan the same way.
    func testEveryPathPlansTheSame() async throws {
        let (model, scene, folder) = try WSSSlimeTargetFixtures.load()
        let device = try WSSStaticTests().device()
        let direct = try WSSStaticResources(
            scene: scene, assets: model.assetSource(root: folder), device: device)
        let again = try WSSStaticResources(
            scene: scene, assets: model.assetSource(root: folder), device: device)
        XCTAssertEqual(direct.targetStates, again.targetStates)
        XCTAssertFalse(direct.targetStates.isEmpty)
        // A thumbnail and a paused frame share the plan.
        XCTAssertEqual(direct.stillPicture().targetStates, direct.targetStates)
        XCTAssertEqual(direct.restingSlimeFlow().targetStates, direct.targetStates)
        // The static canvas (editor drawing of the stored scene) only reports.
        let canvas = try WSSStaticResources(
            scene: scene, assets: model.assetSource(root: folder), device: device,
            staticCanvas: true)
        XCTAssertEqual(canvas.targetStates, direct.targetStates)
        let (_, canvasLayer) = try sourceLayer(canvas)
        XCTAssertNil(canvasLayer.configuration.puddleTarget)
    }

    // MARK: Editor

    private var workspace: WSSEditorWorkspaceTests!

    override func setUp() async throws {
        workspace = WSSEditorWorkspaceTests()
        try await workspace.setUp()
    }

    override func tearDown() async throws { try await workspace.tearDown() }

    /// A document with a puddle and a source above it (list order: source on top).
    private func document() throws -> (
        doc: WSSEditorDocument, puddle: WSSLayerID, source: WSSLayerID
    ) {
        let doc = workspace.document()
        try doc.addSlimePuddle()
        let puddle = try XCTUnwrap(doc.selection?.layer)
        try doc.addSlime()
        let source = try XCTUnwrap(doc.selection?.layer)
        return (doc, puddle, source)
    }

    private func target(_ doc: WSSEditorDocument, _ source: WSSLayerID) -> UUID? {
        doc.slimeLayer(source)?.configuration.targetPuddle
    }

    func testLinkRenameSameNamesUndoRedoAndModeSwitch() throws {
        let (doc, puddle, source) = try document()
        defer { doc.close() }
        try doc.changeSlimeMode(source, to: .directDrop)
        XCTAssertEqual(doc.targetLink(for: source), .none)
        XCTAssertNil(doc.slimePuddleLayer(puddle)?.id)
        // The identity is assigned when the first source links to the puddle.
        try doc.setPuddleTarget(puddle, for: source)
        let id = try XCTUnwrap(doc.slimePuddleLayer(puddle)?.id)
        XCTAssertEqual(target(doc, source), id)
        XCTAssertEqual(doc.targetLink(for: source), .linked)
        // Renaming changes the shown name at once and not the link.
        try doc.renameLayer(puddle, to: "Pond")
        XCTAssertEqual(doc.puddleTargetOptions.map(\.title), ["Pond"])
        XCTAssertEqual(target(doc, source), id)
        XCTAssertEqual(doc.slimePuddleLayer(puddle)?.id, id)
        // A second puddle with the same name: unambiguous titles, each its own identity.
        try doc.addSlimePuddle()
        let second = try XCTUnwrap(doc.selection?.layer)
        try doc.renameLayer(second, to: "Pond")
        let options = doc.puddleTargetOptions
        XCTAssertEqual(options.count, 2)
        XCTAssertEqual(Set(options.map(\.title)).count, 2)
        XCTAssertEqual(options.first { $0.id == puddle }?.puddleID, id)
        try doc.setPuddleTarget(second, for: source)
        let secondID = try XCTUnwrap(doc.slimePuddleLayer(second)?.id)
        XCTAssertNotEqual(secondID, id)
        XCTAssertEqual(target(doc, source), secondID)
        // One Undo step restores the link, and the identity assigned with it.
        doc.undoManager.undo()
        XCTAssertEqual(target(doc, source), id)
        XCTAssertNil(doc.slimePuddleLayer(second)?.id)
        doc.undoManager.redo()
        XCTAssertEqual(target(doc, source), secondID)
        // The link and the perspective stay while the mode changes.
        try doc.changeSlime(source, name: "Perspective") {
            $0.configuration.targetPerspective = false
        }
        try doc.changeSlimeMode(source, to: .surfaceFlow)
        try doc.changeSlimeMode(source, to: .hangingThread)
        XCTAssertEqual(target(doc, source), secondID)
        XCTAssertEqual(doc.slimeLayer(source)?.configuration.targetPerspective, false)
        // None removes the link; the stored values stay.
        let stored = try XCTUnwrap(doc.slimeLayer(source)?.configuration)
        try doc.setPuddleTarget(nil, for: source)
        XCTAssertNil(target(doc, source))
        XCTAssertEqual(doc.targetLink(for: source), .none)
        // The manual values were never touched, so they apply again.
        let back = try XCTUnwrap(doc.slimeLayer(source)?.configuration)
        XCTAssertEqual(back.distance, stored.distance)
        XCTAssertEqual(back.dropInterval, stored.dropInterval)
        XCTAssertEqual(doc.slimePuddleLayer(second)?.id, secondID)
    }

    func testDuplicatesDeleteHideAndLayerOrder() async throws {
        let (doc, puddle, source) = try document()
        defer { doc.close() }
        try doc.setPuddleTarget(puddle, for: source)
        let id = try XCTUnwrap(target(doc, source))
        // A copy of the source keeps the link; a copy of the puddle gets a new identity.
        try await doc.duplicateLayer(source)
        let sourceCopy = try XCTUnwrap(doc.selection?.layer)
        XCTAssertEqual(target(doc, sourceCopy), id)
        try await doc.duplicateLayer(puddle)
        let puddleCopy = try XCTUnwrap(doc.selection?.layer)
        let copyID = try XCTUnwrap(doc.slimePuddleLayer(puddleCopy)?.id)
        XCTAssertNotEqual(copyID, id)
        XCTAssertEqual(doc.slimePuddleLayer(puddle)?.id, id)
        XCTAssertEqual(target(doc, source), id)
        XCTAssertEqual(doc.targetLink(for: source), .linked)
        XCTAssertEqual(
            try WSSSceneDocumentV1.decode(data: doc.state.workingModel.encoded()),
            doc.state.workingModel)
        // Hidden target.
        try doc.setVisibility(false, layer: puddle)
        XCTAssertEqual(doc.targetLink(for: source), .hidden)
        try doc.setVisibility(true, layer: puddle)
        XCTAssertEqual(doc.targetLink(for: source), .linked)
        // The puddle moves above the source in the list: the link stays, marked as misplaced.
        let before = doc.identity
        try doc.moveLayer(source, to: 0)
        XCTAssertEqual(doc.targetLink(for: source), .below)
        XCTAssertEqual(target(doc, source), id)
        // The other puddle is never taken instead.
        XCTAssertEqual(doc.slimePuddleLayer(puddle)?.id, id)
        doc.undoManager.undo()
        XCTAssertEqual(doc.identity, before)
        XCTAssertEqual(doc.targetLink(for: source), .linked)
        // Deleting the target leaves a dangling link that takes no effect; Undo restores it.
        doc.select(.layer(puddle))
        try doc.deleteLayer(puddle)
        XCTAssertEqual(doc.targetLink(for: source), .missing)
        XCTAssertEqual(target(doc, source), id)
        XCTAssertFalse(doc.puddleTargetOptions.contains { $0.puddleID == id })
        doc.undoManager.undo()
        XCTAssertEqual(doc.targetLink(for: source), .linked)
    }

    func testPreviewResourcesFollowTheLink() async throws {
        let (doc, puddle, source) = try document()
        defer { doc.close() }
        // Make the geometry reachable: the source above the puddle's middle.
        try doc.changeSlimeMode(source, to: .directDrop)
        try doc.setPuddleTarget(puddle, for: source)
        await doc.waitForPreview()
        let index = try XCTUnwrap(doc.identity.layers.firstIndex { $0.id == source })
        XCTAssertNotNil(doc.editorPreviewResources.targetStates[index])
        try doc.setPuddleTarget(nil, for: source)
        await doc.waitForPreview()
        XCTAssertNil(doc.editorPreviewResources.targetStates[index])
    }
}
