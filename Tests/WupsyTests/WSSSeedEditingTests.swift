import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

/// The seed inputs of all effects: typed value, dice, new layers, copies and files.
/// Synthetic projects in isolated folders only. No assertion depends on two random values
/// being different by chance.
@MainActor final class WSSSeedEditingTests: XCTestCase {
    private var lab: WSSEditorProjectTests!
    private var store: ManagedWallpaperStore!
    override func setUp() async throws {
        lab = WSSEditorProjectTests()
        try lab.setUpWithError()
    }
    override func tearDown() async throws {
        store = nil
        try lab.tearDownWithError()
        lab = nil
    }

    private enum Kind: CaseIterable {
        case ripple, starfield, milkyWay, storm, slime, slimePuddle, bubbles
        case clouds, rain, musicNotes, trail, particles

        /// Image effects sit on the image layer instead of a layer of their own.
        var isEffect: Bool { self == .ripple || self == .clouds }
    }

    private func open() async throws -> WSSEditorDocument {
        let item = try lab.native()
        let json: [String: Any] = [
            "format": "wss-scene", "version": 1, "title": "Seed editor",
            "canvas": ["width": 64, "height": 64],
            "layers": [
                [
                    "image": "assets/base.png",
                    "transform": ["center": [32, 32], "size": [64, 64]], "composition": "replace",
                ]
            ],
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

    /// Adds one layer (or an image effect) and returns its layer. `nil` takes the path of
    /// the "+" menu with its random seed.
    @discardableResult private func add(
        _ kind: Kind, to doc: WSSEditorDocument, seed: UInt32?
    ) throws -> WSSLayerID {
        if kind.isEffect {
            let image = try XCTUnwrap(doc.identity.layers.first?.id)
            doc.select(.layer(image))
            let effect: WSSAddableEffect = kind == .ripple ? .ripple : .clouds
            if let seed {
                try doc.addEffect(effect, seed: seed)
            } else {
                try doc.addEffectFromMenu(effect)
            }
        } else if let seed {
            switch kind {
            case .ripple, .clouds: break
            case .rain: try doc.addRain(seed: seed)
            case .particles: try doc.addParticles(seed: seed)
            case .musicNotes: try doc.addMusicNotes(seed: seed)
            case .trail:
                try doc.addTrail()
                // Only a trail that picks a random color per sample uses its seed.
                let id = try XCTUnwrap(doc.selection?.layer)
                try doc.changeTrail(id, name: "legacy") {
                    $0.colorMode = .sampleRandom
                    $0.seed = seed
                }
            case .starfield: try doc.addStarfield(seed: seed, milkyWaySeed: 77)
            case .milkyWay: try doc.addStarfield(seed: 77, milkyWaySeed: seed)
            case .storm: try doc.addStorm(seed: seed)
            case .slime: try doc.addSlime(seed: seed)
            case .slimePuddle: try doc.addSlimePuddle(seed: seed)
            case .bubbles: try doc.addBubbles(seed: seed)
            }
        } else {
            switch kind {
            case .ripple, .clouds: break
            case .rain: try doc.addLayerFromMenu(.rain)
            case .particles: try doc.addLayerFromMenu(.particles)
            case .musicNotes: try doc.addLayerFromMenu(.musicNotes)
            case .trail: try doc.addLayerFromMenu(.trail)
            case .starfield, .milkyWay: try doc.addLayerFromMenu(.starfield)
            case .storm: try doc.addLayerFromMenu(.storm)
            case .slime: try doc.addLayerFromMenu(.slime)
            case .slimePuddle: try doc.addLayerFromMenu(.slimePuddle)
            case .bubbles: try doc.addLayerFromMenu(.bubbles)
            }
        }
        return try XCTUnwrap(doc.selection?.layer)
    }

    /// The address of the layer's last effect.
    private func rippleAddress(_ doc: WSSEditorDocument, _ layer: WSSLayerID) throws
        -> WSSEffectAddress
    {
        let ids = try XCTUnwrap(doc.identity.layers.first { $0.id == layer })
        return try XCTUnwrap(doc.identity.address(layer, effect: try XCTUnwrap(ids.effects.last)))
    }

    private func seed(_ kind: Kind, _ doc: WSSEditorDocument, _ layer: WSSLayerID) throws
        -> UInt32
    {
        switch kind {
        case .ripple:
            return try XCTUnwrap(
                WSSEditorParameter.rippleSeed(
                    in: doc.state.workingModel, at: try rippleAddress(doc, layer)))
        case .starfield: return try XCTUnwrap(doc.starfieldLayer(layer)).starfield.seed
        case .milkyWay: return try XCTUnwrap(doc.starfieldLayer(layer)).starfield.milkyWay.seed
        case .storm: return try XCTUnwrap(doc.stormLayer(layer)).storm.seed
        case .slime: return try XCTUnwrap(doc.slimeLayer(layer)).configuration.variationSeed
        case .slimePuddle: return try XCTUnwrap(doc.slimePuddleLayer(layer)).configuration.seed
        case .bubbles: return try XCTUnwrap(doc.bubblesLayer(layer)).bubbles.seed
        case .clouds:
            return try XCTUnwrap(
                WSSEditorParameter.cloudsSeed(
                    in: doc.state.workingModel, at: try rippleAddress(doc, layer)))
        case .rain: return try XCTUnwrap(doc.rainLayer(layer)).rain.effect.seed
        case .particles: return try XCTUnwrap(doc.particlesLayer(layer)).seed
        case .musicNotes: return try XCTUnwrap(doc.musicNotesLayer(layer)).notes.seed
        case .trail: return try XCTUnwrap(doc.trailLayer(layer)).seed
        }
    }

    private func set(
        _ kind: Kind, _ value: UInt32, _ doc: WSSEditorDocument, _ layer: WSSLayerID
    ) throws {
        switch kind {
        case .ripple:
            try doc.setRippleSeed(at: try rippleAddress(doc, layer), value: Double(value))
        case .starfield: try doc.setStarfield(.seed, value: Double(value), layer: layer)
        case .milkyWay: try doc.setMilkyWay(.seed, value: Double(value), layer: layer)
        case .storm: try doc.setStorm(.seed, value: Double(value), layer: layer)
        case .slime:
            try doc.changeSlime(layer, name: "seed") { $0.configuration.variationSeed = value }
        case .slimePuddle:
            try doc.changeSlimePuddle(layer, name: "seed") { $0.configuration.seed = value }
        case .bubbles: try doc.changeBubbles(layer, name: "seed") { $0.seed = value }
        case .clouds:
            try doc.setCloudsSeed(at: try rippleAddress(doc, layer), value: Double(value))
        case .rain: try doc.setRainSeed(value, layer: layer)
        case .particles: try doc.changeParticles(layer, name: "seed") { $0.seed = value }
        case .musicNotes: try doc.changeMusicNotes(layer, name: "seed") { $0.seed = value }
        case .trail: try doc.changeTrail(layer, name: "seed") { $0.seed = value }
        }
    }

    private func roll(_ kind: Kind, _ doc: WSSEditorDocument, _ layer: WSSLayerID) throws {
        switch kind {
        case .ripple: try doc.rerollRippleSeed(at: try rippleAddress(doc, layer))
        case .starfield: try doc.rerollStarfieldSeed(layer)
        case .milkyWay: try doc.rerollMilkyWaySeed(layer)
        case .storm: try doc.rerollStormSeed(layer)
        case .slime: try doc.rerollSlimeSeed(layer)
        case .slimePuddle: try doc.rerollSlimePuddleSeed(layer)
        case .bubbles: try doc.rerollBubblesSeed(layer)
        case .clouds: try doc.rerollCloudsSeed(at: try rippleAddress(doc, layer))
        case .rain: try doc.rerollRainSeed(layer)
        case .particles: try doc.rerollParticlesSeed(layer)
        case .musicNotes: try doc.rerollMusicNotesSeed(layer)
        case .trail: try doc.rerollTrailSeed(layer)
        }
    }

    func testBoundsRollOnlyThatSeedAndUndoRedo() async throws {
        for kind in Kind.allCases {
            let doc = try await open()
            defer { doc.close() }
            // A second layer of the same kind must stay untouched.
            if !kind.isEffect { try add(kind, to: doc, seed: 5) }
            let layer = try add(kind, to: doc, seed: 1234)
            XCTAssertEqual(try seed(kind, doc, layer), 1234, "\(kind)")
            for value: UInt32 in [0, .max, 4_000_000_001] {
                try set(kind, value, doc, layer)
                XCTAssertEqual(try seed(kind, doc, layer), value, "\(kind)")
            }
            let before = doc.state.workingModel
            try roll(kind, doc, layer)
            let rolled = doc.state.workingModel
            let value = try seed(kind, doc, layer)
            // The roll loop excludes the previous value, so this cannot fail by chance.
            XCTAssertNotEqual(value, 4_000_000_001, "\(kind)")
            await doc.waitForPreview()
            XCTAssertTrue(doc.previewIsCurrent, "\(kind)")
            // Putting the old seed back gives the old scene: nothing else changed.
            try set(kind, 4_000_000_001, doc, layer)
            XCTAssertEqual(doc.state.workingModel, before, "\(kind)")
            doc.undoManager.undo()
            XCTAssertEqual(doc.state.workingModel, rolled, "\(kind)")
            // One Undo step for the roll.
            doc.undoManager.undo()
            XCTAssertEqual(doc.state.workingModel, before, "\(kind)")
            doc.undoManager.redo()
            XCTAssertEqual(doc.state.workingModel, rolled, "\(kind)")
            XCTAssertEqual(try seed(kind, doc, layer), value, "\(kind)")
        }
    }

    func testAddingUndoRedoDuplicateSaveAndReopen() async throws {
        for kind in Kind.allCases {
            let doc = try await open()
            defer { doc.close() }
            let empty = doc.state.workingModel
            // The editor's own path, without a given seed.
            let layer = try add(kind, to: doc, seed: nil)
            let added = doc.state.workingModel
            let value = try seed(kind, doc, layer)
            doc.undoManager.undo()
            XCTAssertEqual(doc.state.workingModel, empty, "\(kind)")
            doc.undoManager.redo()
            // Redo restores the seed that was generated, it does not roll again.
            XCTAssertEqual(doc.state.workingModel, added, "\(kind)")
            let restored = try XCTUnwrap(
                kind.isEffect ? doc.identity.layers.first?.id : doc.identity.layers.last?.id)
            XCTAssertEqual(try seed(kind, doc, restored), value, "\(kind)")

            doc.select(.layer(restored))
            try await doc.duplicateLayer(restored)
            let copy = try XCTUnwrap(doc.selection?.layer)
            XCTAssertNotEqual(copy, restored, "\(kind)")
            XCTAssertEqual(try seed(kind, doc, copy), value, "\(kind)")

            let snapshot = doc.state.workingModel
            XCTAssertEqual(
                try WSSSceneDocumentV1.decode(data: snapshot.encoded()), snapshot, "\(kind)")
            let saved = await doc.save()
            XCTAssertTrue(saved, "\(kind)")
            let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
            XCTAssertEqual(reopened.document, snapshot, "\(kind)")
        }
    }

    /// Without a seed the add functions and the model keep their fixed defaults.
    func testModelDefaultsStayFixed() async throws {
        let doc = try await open()
        defer { doc.close() }
        try doc.addStorm()
        XCTAssertEqual(try seed(.storm, doc, try XCTUnwrap(doc.selection?.layer)), 1)
        try doc.addSlime()
        XCTAssertEqual(try seed(.slime, doc, try XCTUnwrap(doc.selection?.layer)), 1)
        try doc.addStarfield()
        let sky = try XCTUnwrap(doc.selection?.layer)
        XCTAssertEqual(try seed(.starfield, doc, sky), 1)
        XCTAssertEqual(try seed(.milkyWay, doc, sky), 1)
        try add(.ripple, to: doc, seed: 1)
        XCTAssertEqual(try seed(.ripple, doc, try XCTUnwrap(doc.selection?.layer)), 1)
        XCTAssertEqual(try doc.modelAddingStarfield(), try doc.modelAddingStarfield())
        XCTAssertEqual(try doc.modelAddingStorm(), try doc.modelAddingStorm())
        XCTAssertEqual(try doc.modelAddingSlimePuddle(), try doc.modelAddingSlimePuddle())
        XCTAssertEqual(WSSStarfieldConfiguration().seed, 1)
        XCTAssertEqual(WSSMilkyWay().seed, 1)
        XCTAssertEqual(WSSStormConfiguration().seed, 1)
        XCTAssertEqual(WSSRippleEffect().seed, 1)
        XCTAssertEqual(WSSSlimeConfiguration().variationSeed, 1)
        XCTAssertEqual(WSSSlimePuddleConfiguration().seed, 1)
        XCTAssertEqual(WSSBubblesConfiguration().seed, 1)
        try doc.addRain()
        XCTAssertEqual(try seed(.rain, doc, try XCTUnwrap(doc.selection?.layer)), 1)
        try doc.addMusicNotes()
        XCTAssertEqual(try seed(.musicNotes, doc, try XCTUnwrap(doc.selection?.layer)), 1)
        // A new trail colors by age; neither way of adding it touches the seed.
        try doc.addLayerFromMenu(.trail)
        let trail = try XCTUnwrap(doc.selection?.layer)
        XCTAssertEqual(try seed(.trail, doc, trail), 1)
        XCTAssertEqual(doc.trailLayer(trail)?.usesSeed, false)
        try add(.clouds, to: doc, seed: 1)
        XCTAssertEqual(try seed(.clouds, doc, try XCTUnwrap(doc.selection?.layer)), 1)
        XCTAssertEqual(try doc.modelAddingRain(), try doc.modelAddingRain())
        XCTAssertEqual(try doc.modelAddingMusicNotes(), try doc.modelAddingMusicNotes())
        XCTAssertEqual(WSSRainEffect().seed, 1)
        XCTAssertEqual(WSSCloudsEffect().seed, 1)
        XCTAssertEqual(WSSMusicNotesLayer.Configuration().seed, 1)
        XCTAssertEqual(WSSTrailConfiguration(colors: [.init(r: 1, g: 1, b: 1)]).seed, 1)
    }

    func testStarfieldSeedsAreIndependentAndSlimeModesKeepTheSeed() async throws {
        let doc = try await open()
        defer { doc.close() }
        try doc.addStarfield(seed: 11, milkyWaySeed: 22)
        let sky = try XCTUnwrap(doc.selection?.layer)
        try doc.rerollStarfieldSeed(sky)
        XCTAssertEqual(try seed(.milkyWay, doc, sky), 22)
        let stars = try seed(.starfield, doc, sky)
        try doc.rerollMilkyWaySeed(sky)
        XCTAssertEqual(try seed(.starfield, doc, sky), stars)

        try doc.addSlime(seed: 33)
        let slime = try XCTUnwrap(doc.selection?.layer)
        for mode in WSSSlimeConfiguration.Mode.allCases {
            try doc.changeSlimeMode(slime, to: mode)
            XCTAssertEqual(try seed(.slime, doc, slime), 33)
        }
    }

    /// While a typed value is rejected, the dice changes nothing.
    func testDiceIsLockedByARejectedDraft() async throws {
        for kind in Kind.allCases {
            let doc = try await open()
            defer { doc.close() }
            let layer = try add(kind, to: doc, seed: 9)
            let before = doc.state.workingModel
            let revision = doc.state.workingRevision
            doc.acceptInput = { false }
            doc.hasRejectedDraft = { true }
            try roll(kind, doc, layer)
            XCTAssertEqual(doc.state.workingModel, before, "\(kind)")
            XCTAssertEqual(doc.state.workingRevision, revision, "\(kind)")
            doc.acceptInput = nil
            doc.hasRejectedDraft = nil
            try roll(kind, doc, layer)
            XCTAssertNotEqual(try seed(kind, doc, layer), 9, "\(kind)")
        }
    }

    func testTypedValuesInTheInspectors() async throws {
        let doc = try await open()
        defer { doc.close() }
        let sky = try add(.starfield, to: doc, seed: 1)
        try await type(
            .starfield, WSSStarfieldParameter.seed.title, doc, sky,
            WSSStarfieldParameterControls(document: doc, layer: sky))
        try await type(
            .milkyWay, WSSMilkyWayParameter.seed.title, doc, sky,
            WSSStarfieldParameterControls(document: doc, layer: sky))
        let storm = try add(.storm, to: doc, seed: 1)
        try await type(
            .storm, WSSStormParameter.seed.title, doc, storm,
            WSSStormParameterControls(document: doc, layer: storm))
        let slime = try add(.slime, to: doc, seed: 1)
        // The slime seed is only shown while something uses it.
        try doc.changeSlime(slime, name: "region") { $0.configuration.spawnRegion = .rectangle }
        try await type(
            .slime, WSSSlimeText.text("variationSeed"), doc, slime,
            WSSSlimeParameterControls(document: doc, layer: slime))
        let puddle = try add(.slimePuddle, to: doc, seed: 1)
        try await type(
            .slimePuddle, WSSSlimePuddleText.text("seed"), doc, puddle,
            WSSSlimePuddleParameterControls(document: doc, layer: puddle))
        let rain = try add(.rain, to: doc, seed: 1)
        try await type(
            .rain, WSSSeedText.title, doc, rain,
            WSSRainParameterControls(document: doc, layer: rain))
        let notes = try add(.musicNotes, to: doc, seed: 1)
        try await type(
            .musicNotes, WSSSeedText.title, doc, notes,
            WSSMusicNotesParameterControls(document: doc, layer: notes))
        let particles = try add(.particles, to: doc, seed: 1)
        try await type(
            .particles, WSSSeedText.title, doc, particles,
            WSSParticlesParameterControls(document: doc, layer: particles, expandsGroups: true))
        let trail = try add(.trail, to: doc, seed: 1)
        try await type(
            .trail, WSSSeedText.title, doc, trail,
            WSSTrailParameterControls(document: doc, layer: trail))
        let image = try add(.clouds, to: doc, seed: 1)
        let effect = try XCTUnwrap(doc.identity.layers.first { $0.id == image }?.effects.last)
        try await type(
            .clouds, WSSSeedText.title, doc, image,
            ScrollView {
                VStack {
                    WSSEditorParameterControls(document: doc, layerID: image, effectID: effect)
                }
            })
    }

    /// The new seed reaches the preview picture, and the old seed gives the old picture
    /// again, pixel for pixel. The trail needs a pointer and is checked on its samples.
    func testPreviewFollowsTheSeed() async throws {
        for kind in [Kind.clouds, .rain, .musicNotes, .particles] {
            let doc = try await open()
            defer { doc.close() }
            let layer = try add(kind, to: doc, seed: 1)
            if kind == .clouds {
                // A new Clouds effect starts with an empty mask.
                let effect = try XCTUnwrap(
                    doc.identity.layers.first { $0.id == layer }?.effects.last)
                doc.select(.effect(layer, effect))
                try await doc.manageMask(.remove)
                let address = try rippleAddress(doc, layer)
                try doc.setParameter(.cloudsScale, at: address, value: 24)
                try doc.setParameter(.cloudsIntensity, at: address, value: 1)
            }
            func picture() async throws -> Data {
                await doc.waitForPreview()
                XCTAssertTrue(doc.previewIsCurrent, "\(kind)")
                return try WSSStormLightingRenderTests().render(doc.previewResources, time: 0.5).0
            }
            let first = try await picture()
            try set(kind, 2, doc, layer)
            let second = try await picture()
            XCTAssertNotEqual(first, second, "\(kind)")
            doc.undoManager.undo()
            let undone = try await picture()
            XCTAssertEqual(undone, first, "\(kind)")
            doc.undoManager.redo()
            let redone = try await picture()
            XCTAssertEqual(redone, second, "\(kind)")
        }
    }

    /// Where the seed has no effect, no field is offered.
    func testWhereTheSeedMatters() throws {
        func trail(_ seed: UInt32, mode: WSSTrailConfiguration.ColorMode) throws -> [SIMD4<Float>] {
            var configuration = WSSTrailConfiguration(colors: [
                .init(r: 1, g: 0, b: 0), .init(r: 0, g: 0, b: 1),
            ])
            configuration.colorMode = mode
            configuration.seed = seed
            var simulation = try WSSTrailSimulation(configuration: configuration)
            for step in 0..<20 {
                simulation.update(time: Double(step) / 40, pointer: SIMD2(Float(step) * 8, 8))
            }
            return simulation.vertices(time: 0.5).map(\.color)
        }
        XCTAssertFalse(try trail(1, mode: .sampleRandom).isEmpty)
        XCTAssertEqual(try trail(1, mode: .sampleRandom), try trail(1, mode: .sampleRandom))
        XCTAssertNotEqual(try trail(1, mode: .sampleRandom), try trail(2, mode: .sampleRandom))
        XCTAssertEqual(try trail(1, mode: .ageGradient), try trail(2, mode: .ageGradient))

        var configuration = WSSTrailConfiguration(colors: [
            .init(r: 1, g: 0, b: 0), .init(r: 0, g: 0, b: 1),
        ])
        XCTAssertTrue(configuration.usesSeed)
        configuration.colorMode = .ageGradient
        XCTAssertFalse(configuration.usesSeed)
        configuration.colorMode = .sampleRandom
        configuration.colors = [.init(r: 1, g: 0, b: 0)]
        XCTAssertFalse(configuration.usesSeed)

        var notes = WSSMusicNotesLayer(region: .init(x: 0, y: 0, width: 64, height: 64))
        XCTAssertTrue(notes.usesSeed)
        notes.placement = .freeSingle
        notes.notes.hover = false
        notes.notes.rotation = false
        XCTAssertFalse(notes.usesSeed)
        notes.notes.hover = true
        XCTAssertTrue(notes.usesSeed)
    }

    func testRejectedNumbersThroughTheSetters() async throws {
        let doc = try await open()
        defer { doc.close() }
        let ripple = try add(.ripple, to: doc, seed: 3)
        let rippleAt = try rippleAddress(doc, ripple)
        let sky = try add(.starfield, to: doc, seed: 3)
        let storm = try add(.storm, to: doc, seed: 3)
        let clouds = try add(.clouds, to: doc, seed: 3)
        let before = doc.state.workingModel
        for value in [-1, 1.5, 4_294_967_296, .infinity, .nan] {
            // Ripple was added first, Clouds is the last effect of the same image.
            XCTAssertThrowsError(
                try doc.setCloudsSeed(at: try rippleAddress(doc, clouds), value: value))
            XCTAssertThrowsError(
                try doc.setRippleSeed(at: rippleAt, value: value))
            XCTAssertThrowsError(try doc.setStarfield(.seed, value: value, layer: sky))
            XCTAssertThrowsError(try doc.setMilkyWay(.seed, value: value, layer: sky))
            XCTAssertThrowsError(try doc.setStorm(.seed, value: value, layer: storm))
        }
        XCTAssertEqual(doc.state.workingModel, before)
    }

    func testDiceTextsExistInBothLanguages() {
        XCTAssertEqual(Localization.string(key: "editor.seed.title", language: "de"), "Seed")
        XCTAssertEqual(Localization.string(key: "editor.seed.title", language: "en"), "Seed")
        for key in ["editor.seed.roll", "editor.seed.rollMilkyWay"] {
            let english = Localization.string(key: key, language: "en")
            let german = Localization.string(key: key, language: "de")
            XCTAssertNotEqual(english, key)
            XCTAssertNotEqual(german, key)
            XCTAssertNotEqual(english, german)
        }
    }

    private func type<Inspector: View>(
        _ kind: Kind, _ label: String, _ doc: WSSEditorDocument, _ layer: WSSLayerID,
        _ inspector: Inspector
    ) async throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 2400),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: inspector)
        window.contentView = hosting
        window.orderFront(nil)
        defer { window.close() }
        func find(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.accessibilityLabel() == label {
                return field
            }
            return view.subviews.lazy.compactMap { find($0) }.first
        }
        hosting.layoutSubtreeIfNeeded()
        for _ in 0..<100 where find(hosting) == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        let field = try XCTUnwrap(find(hosting), label)
        let coordinator = try XCTUnwrap(field.delegate as? WSSParameterTextField.Coordinator)
        let before = doc.state.workingModel
        for invalid in ["-1", "1.5", "4294967296", "abc", ""] {
            field.stringValue = invalid
            XCTAssertFalse(coordinator.accept(field), "\(kind) '\(invalid)'")
            XCTAssertEqual(doc.state.workingModel, before, "\(kind) '\(invalid)'")
        }
        for valid: UInt32 in [4_294_967_295, 0, 4_000_000_001] {
            field.stringValue = String(valid)
            XCTAssertTrue(coordinator.accept(field), "\(kind) \(valid)")
            XCTAssertEqual(try seed(kind, doc, layer), valid, "\(kind)")
        }
        if kind == .particles {
            let pending: UInt32 = 123_456_789
            field.stringValue = String(pending)
            doc.acceptInput = { coordinator.accept(field) }
            defer { doc.acceptInput = nil }
            try doc.rerollParticlesSeed(layer)
            XCTAssertNotEqual(try seed(kind, doc, layer), pending)
            doc.undoManager.undo()
            XCTAssertEqual(try seed(kind, doc, layer), pending)
        }
    }
}
