import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

/// The reset buttons of all effect inspectors, found and pressed in the real views. Every case
/// starts from a new layer, changes its settings and then resets them one by one. The stored
/// scene decides: each button restores exactly the values of a new layer, and every stored
/// value without a button has to be named as an exception.
/// Synthetic projects in isolated folders only.
@MainActor final class WSSInspectorResetTests: XCTestCase {
    typealias Content = WSSSceneDocumentV1.Layer.Content
    typealias Values = [String: String]

    private var lab: WSSEditorProjectTests!
    private var doc: WSSEditorDocument!
    private var window: NSWindow!
    /// The stored values that the cases met, and those that a button restored.
    private var seen: Set<String> = []
    private var reset: Set<String> = []
    /// The large inspectors of Music Notes and text press each button in one case only.
    private var pressed: Set<String> = []

    override func setUp() async throws {
        _ = NSApplication.shared
        enableEnhancedUserInterface()
        lab = WSSEditorProjectTests()
        try lab.setUpWithError()
        let item = try lab.native()
        let json: [String: Any] = [
            "format": "wss-scene", "version": 1, "title": "Reset",
            "canvas": ["width": 640, "height": 360],
            "layers": [
                [
                    "image": "assets/base.png",
                    "transform": ["center": [320, 180], "size": [640, 360]],
                    "composition": "sourceOver",
                ]
            ],
        ]
        try JSONSerialization.data(withJSONObject: json).write(to: item.url)
        let project = try await WSSEditorProjectLoader().load(item)
        let storage = lab.root.appendingPathComponent("library.json")
        try JSONEncoder().encode([project.handle.wallpaper]).write(to: storage)
        let store = ManagedWallpaperStore(storage: storage)
        doc = WSSEditorDocument(
            project: project,
            save: { snapshot in
                let candidate = try await WSSManifestSaveValidator().prepare(
                    snapshot, handle: project.handle)
                return try await store.commitWSSManifest(candidate)
            })
    }

    override func tearDown() async throws {
        window?.close()
        window = nil
        doc?.close()
        await doc?.waitForDraftCleanup()
        doc = nil
        try lab.tearDownWithError()
        lab = nil
    }

    // MARK: The view

    private func show<Content: View>(_ content: Content) async throws {
        window?.close()
        let host = NSHostingView(
            rootView: VStack(alignment: .leading) {
                content.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }.frame(width: 360, height: 3600))
        host.frame = NSRect(x: 0, y: 0, width: 360, height: 3600)
        window = NSWindow(
            contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        try await settle()
        // Open the groups, also those inside of others.
        for _ in 0..<2 {
            for group in nodes().filter({
                text($0, "accessibilityRole") == NSAccessibility.Role.disclosureTriangle.rawValue
                    && ($0.value(forKey: "accessibilityValue") as? NSNumber)?.boolValue == false
            }) { press(group) }
            try await settle()
        }
    }

    private func settle() async throws {
        for _ in 0..<3 {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(12))
        }
    }

    private func nodes() -> [NSObject] {
        func all(_ any: Any, _ depth: Int) -> [NSObject] {
            guard depth < 60, let object = any as? NSObject else { return [] }
            let selector = #selector(NSAccessibilityProtocol.accessibilityChildren)
            let children =
                object.responds(to: selector)
                ? object.value(forKey: "accessibilityChildren") as? [Any] ?? [] : []
            return [object] + children.flatMap { all($0, depth + 1) }
        }
        return all(window.contentView!, 0)
    }

    private func text(_ object: NSObject, _ key: String) -> String {
        guard object.responds(to: NSSelectorFromString(key)), let value = object.value(forKey: key)
        else { return "" }
        return "\(value)"
    }

    private func enabled(_ element: NSObject) -> Bool {
        let selector = NSSelectorFromString("isAccessibilityEnabled")
        guard element.responds(to: selector) else { return true }
        typealias Function = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(element.method(for: selector), to: Function.self)(element, selector)
    }

    private func press(_ element: NSObject) {
        _ = element.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
    }

    /// The buttons a person can see now, by identifier.
    private func buttons() -> [String: NSObject] {
        Dictionary(
            nodes().compactMap {
                let id = text($0, "accessibilityIdentifier")
                // A setting that the current display does not use is disabled with its button.
                return id.contains(".reset.") && enabled($0) ? (id, $0) : nil
            }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: The stored scene

    private func flat(_ any: Any?, _ path: String = "") -> Values {
        switch any {
        case let object as [String: Any]:
            return object.reduce(into: [:]) { result, entry in
                let key = path.isEmpty ? entry.key : path + "." + entry.key
                result.merge(flat(entry.value, key)) { first, _ in first }
            }
        case let list as [Any]:
            // The chosen symbols are one setting.
            guard !list.allSatisfy({ $0 is String }) else { return [path: "\(list)"] }
            return list.enumerated().reduce(into: [:]) { result, entry in
                result.merge(flat(entry.element, "\(path).\(entry.offset)")) { first, _ in first }
            }
        case .some(let value): return [path: "\(value)"]
        case nil: return [:]
        }
    }

    private func stored() throws -> Values {
        let object = try JSONSerialization.jsonObject(with: doc.state.workingModel.encoded())
        let layers = try XCTUnwrap((object as? [String: Any])?["layers"] as? [Any])
        return flat(layers[index])
    }

    private var index: Int { doc.state.workingModel.layers.count - 1 }

    private func change(_ body: (inout Content) throws -> Void) throws {
        var model = doc.state.workingModel
        try body(&model.layers[index].content)
        try doc.mutate(model, name: "Change")
    }

    /// The defaults of an optional part that a new layer does not store yet.
    private func implied<T: Encodable>(_ value: T, _ path: String) throws -> Values {
        flat(try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)), path)
    }

    private func difference(_ a: Values, _ b: Values) -> Set<String> {
        Set(a.keys).union(b.keys).filter { a[$0] != b[$0] }
    }

    /// Every stored value that the cases so far met has a button or is named here.
    private func assertComplete(
        _ name: String, without exceptions: Set<String>, line: UInt = #line
    ) {
        let missing = seen.subtracting(reset).filter { key in
            !exceptions.contains { key == $0 || key.hasPrefix($0 + ".") }
        }
        XCTAssertEqual(missing.sorted(), [], "\(name): values without a button", line: line)
        seen = []
        reset = []
        pressed = []
    }

    /// Presses every visible button once from the same changed state. Returns the stored
    /// values that the buttons cover, by button.
    @discardableResult private func check<Inspector: View>(
        _ name: String, _ inspector: @escaping (WSSLayerID) -> Inspector,
        prepare: (inout Content) throws -> Void = { _ in },
        change: (inout Content) throws -> Void, implied: Values = [:],
        without exceptions: Set<String>? = nil, once: Bool = false,
        dependents: [String: Set<String>] = [:], kept: Set<String>? = nil,
        line: UInt = #line
    ) async throws -> [String: Set<String>] {
        let new = try stored()
        try self.change(prepare)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        // The values of a new layer. What only exists after the preparation starts there.
        let fresh = try stored().merging(new) { _, new in new }.merging(implied) { $1 }
        let start = doc.state.workingModel
        try self.change(change)
        let changedModel = doc.state.workingModel
        let changed = try stored()
        try await show(inspector(id))
        XCTAssertEqual(try stored(), changed, "\(name): showing the inspector", line: line)
        // Reading the whole inspector is slow, so every state is read only once.
        var shown = buttons()
        let names = shown.keys.sorted()
        XCTAssertFalse(names.isEmpty, name, line: line)
        var covered: [String: Set<String>] = [:]
        for button in names {
            // The same buttons serve the notes and both single symbols.
            let own =
                button.hasSuffix(".patternForm")
                || button.hasPrefix("wss.musicNotes.reset.") && !button.contains("gradient")
            guard pressed.insert(button).inserted || own || !once else { continue }
            let label = "\(name) \(button)"
            let element = try XCTUnwrap(shown[button], "\(label) does not return", line: line)
            let spoken = text(element, "accessibilityLabel")
            XCTAssertFalse(spoken.isEmpty, label, line: line)
            XCTAssertEqual(text(element, "accessibilityHelp"), spoken, label, line: line)
            doc.undoManager.removeAllActions()
            press(element)
            try await settle()
            let result = try stored()
            let touched = difference(changed, result)
            XCTAssertFalse(touched.isEmpty, "\(label) changed nothing", line: line)
            let allowed = dependents[button] ?? []
            for key in touched
            where !allowed.contains(where: { key == $0 || key.hasPrefix($0 + ".") }) {
                XCTAssertEqual(result[key], fresh[key], "\(label): \(key)", line: line)
            }
            XCTAssertNil(buttons()[button], "\(label) stays", line: line)
            covered[button] = touched
            // One step back, one forward.
            XCTAssertTrue(doc.undoManager.canUndo, label, line: line)
            doc.undoManager.undo()
            XCTAssertEqual(try stored(), changed, "\(label): Undo", line: line)
            XCTAssertFalse(doc.undoManager.canUndo, "\(label): one step", line: line)
            doc.undoManager.redo()
            XCTAssertEqual(try stored(), result, "\(label): Redo", line: line)
            // Another change after the reset brings the button back.
            if doc.state.workingModel != changedModel {
                try doc.mutate(changedModel, name: "Change")
            }
            try await settle()
            shown = buttons()
        }
        XCTAssertEqual(shown.keys.sorted(), names, name, line: line)
        // No value belongs to two buttons.
        for (first, keys) in covered {
            for (second, others) in covered where first < second {
                // Mandatory dependent changes may also belong to a button of their own.
                guard dependents[first] == nil, dependents[second] == nil else { continue }
                let common = keys.intersection(others)
                XCTAssertEqual(common, [], "\(name): \(first) and \(second)", line: line)
            }
        }
        try await checkWhole(name, changed: changedModel, fresh: fresh, kept: kept, line: line)
        seen.formUnion(Set(fresh.keys).union(changed.keys))
        for keys in covered.values { reset.formUnion(keys) }
        if let exceptions { assertComplete(name, without: exceptions, line: line) }
        window.close()
        // The next case of the same effect starts with the new layer again.
        if start != doc.state.workingModel { try doc.mutate(start, name: "Start") }
        return covered
    }

    /// Presses "Reset to Defaults" in the open inspector. With `kept`, the stored values that
    /// stay by definition, every other value has to be the one of a new layer.
    private func checkWhole(
        _ name: String, changed: WSSSceneDocumentV1, fresh: Values, kept: Set<String>?,
        line: UInt
    ) async throws {
        XCTAssertEqual(doc.state.workingModel, changed, name, line: line)
        let before = try stored()
        let button = try XCTUnwrap(
            nodes().first {
                text($0, "accessibilityRole") == NSAccessibility.Role.button.rawValue
                    && [text($0, "accessibilityLabel"), text($0, "accessibilityTitle")]
                        .contains(WSSEffectReset.title)
            }, "\(name): Reset to Defaults", line: line)
        doc.undoManager.removeAllActions()
        press(button)
        try await settle()
        let result = doc.state.workingModel
        XCTAssertNotEqual(result, changed, name, line: line)
        if let kept {
            XCTAssertFalse(text(button, "accessibilityHelp").isEmpty, name, line: line)
            let after = try stored()
            for key in Set(after.keys).union(before.keys) {
                let stays = kept.union(general).contains { key == $0 || key.hasPrefix($0 + ".") }
                // An optional part that is gone equals its defaults.
                guard stays || after[key] != nil else { continue }
                XCTAssertEqual(
                    after[key], stays ? before[key] : fresh[key], "\(name) all: \(key)",
                    line: line)
            }
        }
        // The single buttons agree: nothing is left to reset.
        XCTAssertEqual(buttons().keys.sorted(), [], "\(name) all", line: line)
        XCTAssertEqual(result.layers.dropLast(), changed.layers.dropLast(), name, line: line)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, changed, "\(name) all: Undo", line: line)
        XCTAssertFalse(doc.undoManager.canUndo, "\(name) all: one step", line: line)
        doc.undoManager.redo()
        XCTAssertEqual(doc.state.workingModel, result, "\(name) all: Redo", line: line)
        try doc.mutate(changed, name: "Change")
    }

    /// A new layer shows no button at all.
    private func assertUntouched<Inspector: View>(
        _ inspector: (WSSLayerID) -> Inspector, line: UInt = #line
    ) async throws {
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        let before = try stored()
        try await show(inspector(id))
        XCTAssertEqual(buttons().keys.sorted(), [], line: line)
        XCTAssertEqual(try stored(), before, line: line)
    }

    // MARK: Effects

    /// Every number a little beside its default.
    private func shift<Root>(_ root: inout Root, _ paths: [WritableKeyPath<Root, Double>]) {
        for path in paths { root[keyPath: path] = root[keyPath: path] * 0.75 + 0.05 }
    }

    func testRain() async throws {
        try doc.addRain(seed: 7)
        let view = { WSSRainParameterControls(document: self.doc, layer: $0) }
        try await assertUntouched(view)
        let covered = try await check(
            "rain", view,
            change: {
                guard case .rain(var layer) = $0 else { return }
                var rain = layer.rain.effect
                rain.density = 80
                rain.speed = 400
                rain.direction = 340
                rain.profiles = [
                    .init(length: 25, width: 1.3), .init(length: 41, width: 1.7),
                    .init(length: 57, width: 2.1),
                ]
                layer.rain = .init(effect: rain)
                $0 = .rain(layer)
            },
            // Length and width of older scenes, which the profiles replace.
            without: general.union(["rain.seed", "rain.length", "rain.width", "rain.opacity"]),
            kept: ["rain.seed"])
        XCTAssertEqual(covered.count, 9)
    }

    private let general: Set<String> = ["type", "visible", "composition", "region", "name"]

    func testStorm() async throws {
        try doc.addStorm(seed: 7)
        let view = { WSSStormParameterControls(document: self.doc, layer: $0) }
        try await assertUntouched(view)
        try await check(
            "storm", view,
            change: {
                guard case .storm(var layer) = $0 else { return }
                self.shift(
                    &layer.storm,
                    [
                        \.x, \.y, \.direction, \.length, \.spread, \.width, \.glow, \.brightness,
                        \.red, \.green, \.blue, \.interval, \.duration, \.flashGap,
                        \.illumination.intensity, \.illumination.red, \.illumination.green,
                        \.illumination.blue, \.illumination.shadowLift,
                    ])
                layer.storm.branchDepth = 1
                layer.storm.flashes = 1
                layer.storm.boltEnabled = false
                layer.storm.illumination.enabled = true
                $0 = .storm(layer)
            }, implied: try implied(WSSStormIllumination(), "storm.illumination"),
            without: general.union(["storm.seed"]), kept: ["storm.seed"])
    }

    func testStarfield() async throws {
        try doc.addStarfield(seed: 7, milkyWaySeed: 8)
        let view = { WSSStarfieldParameterControls(document: self.doc, layer: $0) }
        try await assertUntouched(view)
        try await check(
            "starfield", view,
            change: {
                guard case .starfield(var layer) = $0 else { return }
                self.shift(
                    &layer.starfield,
                    [
                        \.x, \.y, \.width, \.height, \.size, \.brightness, \.red, \.green, \.blue,
                        \.colorVariation, \.twinkleIntensity, \.twinkleSpeed, \.driftX, \.driftY,
                        \.shootingStars.frequency, \.shootingStars.speed,
                        \.shootingStars.tailLength, \.shootingStars.brightness,
                        \.shootingStars.direction, \.shootingStars.directionVariation,
                        \.milkyWay.positionX, \.milkyWay.positionY, \.milkyWay.angle,
                        \.milkyWay.width, \.milkyWay.intensity, \.milkyWay.structure,
                        \.milkyWay.dust, \.milkyWay.red, \.milkyWay.green, \.milkyWay.blue,
                    ])
                layer.starfield.count = 900
                layer.starfield.twinkleEnabled = true
                layer.starfield.shootingStars.enabled = true
                layer.starfield.milkyWay.enabled = true
                $0 = .starfield(layer)
            },
            implied: try implied(WSSStarfieldShootingStars(), "starfield.shootingStars")
                .merging(try implied(WSSMilkyWay(), "starfield.milkyWay")) { old, _ in old },
            without: general.union(["starfield.seed", "starfield.milkyWay.seed"]),
            kept: ["starfield.seed", "starfield.milkyWay.seed"])
    }

    func testTrail() async throws {
        try doc.addTrail()
        let view = { WSSTrailParameterControls(document: self.doc, layer: $0) }
        try await assertUntouched(view)
        try await check(
            "trail", view,
            change: {
                guard case .trail(var trail, let visible) = $0 else { return }
                trail.colors = [.init(r: 1, g: 0, b: 0.5), .init(r: 0.5, g: 0.5, b: 0.5)]
                trail.maxLength = 33
                trail.width = 5
                trail.curveSmoothing = 0.4
                trail.lifetime = 2
                trail.fadeIn = 0.2
                trail.fadeOut = 1.8
                $0 = .trail(trail, visible: visible)
            },
            // Settings without a control in the inspector.
            without: general.union(
                [
                    "colorMode", "emissionRate", "opacity", "edgeSoftness", "seed",
                ].flatMap { [$0, "trail." + $0] }), kept: ["trail.seed", "seed"])
    }

    func testFog() async throws {
        try doc.addFog()
        let view = { WSSFogParameterControls(document: self.doc, layer: $0) }
        try await assertUntouched(view)
        try await check(
            "fog", view,
            change: {
                guard case .fog(var layer) = $0 else { return }
                for field in WSSFogParameter.allCases {
                    layer.fog[keyPath: field.keyPath] =
                        field.range.lowerBound * 0.4 + 0.6
                        * layer.fog[keyPath: field.keyPath] + 0.01
                }
                layer.fog.color = .init(red: 0.1, green: 0.2, blue: 0.3)
                $0 = .fog(layer)
            }, without: general.union(["mask"]))
    }

    private func changedBubbles(
        _ content: inout Content, _ change: (inout WSSBubblesConfiguration) -> Void
    ) {
        guard case .bubbles(var layer) = content else { return }
        for field in WSSBubblesConfiguration.fields {
            let value = layer.bubbles[keyPath: field.keyPath]
            let goal =
                value == field.range.lowerBound ? field.range.upperBound : field.range.lowerBound
            layer.bubbles[keyPath: field.keyPath] = value * 0.98 + goal * 0.02
        }
        layer.bubbles.film = .palette
        layer.bubbles.slots = 30
        layer.bubbles.emptyStart = true
        layer.bubbles.dropletCount = 5
        layer.bubbles.refraction = .scene
        layer.bubbles.lens = WSSBubblesLens.allCases.first { $0 != layer.bubbles.lens }!
        change(&layer.bubbles)
        content = .bubbles(layer)
    }

    func testBubbles() async throws {
        try doc.addBubbles(.airBubble, seed: 7)
        let view = {
            WSSBubblesParameterControls(document: self.doc, layer: $0, expandsGroups: true)
        }
        try await assertUntouched(view)
        var covered = try await check(
            "bubbles region", view,
            change: {
                changedBubbles(&$0) {
                    $0.source = .region
                    $0.end = .tearDroplets
                }
            }, kept: ["bubbles.seed", "bubbles.type"])
        covered.merge(
            try await check(
                "bubbles line", view, change: { changedBubbles(&$0) { $0.source = .line } },
                kept: ["bubbles.seed", "bubbles.type"])
        ) { $0.union($1) }
        // Everything but the material preset, the refracted image and the seed.
        let all = Set(WSSBubblesConfiguration.allNames.map { "bubbles." + $0 })
        XCTAssertEqual(
            all.subtracting(covered.values.reduce(into: []) { $0.formUnion($1) }).sorted(),
            ["bubbles.refractionImage", "bubbles.seed", "bubbles.type"])
    }

    /// The material belongs to the preset, so its own values are the defaults.
    func testBubblesOfEveryPresetReturnToTheirOwnValues() async throws {
        for preset in WSSBubblesConfiguration.MaterialPreset.allCases {
            try doc.addBubbles(preset, seed: 7)
            let before = try stored()
            let view = {
                WSSBubblesParameterControls(document: self.doc, layer: $0, expandsGroups: true)
            }
            try change { changedBubbles(&$0) { $0.source = .line } }
            try await show(view(try XCTUnwrap(doc.identity.layers.last?.id)))
            // The dark ring, the film, the refraction and the source hide their settings, so they come last.
            let last = ["darkRing", "film", "refraction", "source"].map {
                "wss.bubbles.reset." + $0
            }
            for button in buttons().keys.filter({ !last.contains($0) }).sorted() + last {
                press(try XCTUnwrap(buttons()[button], button))
                try await settle()
            }
            XCTAssertEqual(buttons().keys.sorted(), [])
            let region = Set(
                ["regionX", "regionY", "regionWidth", "regionHeight", "dropletCount", "popShare"]
                    + ["popDuration"]
            ).map { "bubbles." + $0 }
            XCTAssertEqual(difference(before, try stored()).sorted(), region.sorted(), "\(preset)")
        }
    }

    func testParticles() async throws {
        try doc.addParticles(seed: 7)
        let view = { WSSParticlesParameterControls(document: self.doc, layer: $0) }
        try await assertUntouched(view)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        // The source type replaces its geometry, turning the gradient off its color.
        let exceptions = general.union(["seed", "source.type"])
        func change(_ layer: inout WSSParticlesLayer) {
            for path: WritableKeyPath<WSSParticlesLayer, Float> in [
                \.bandWidth, \.motion.speed, \.motion.variation, \.motion.direction,
                \.motion.spread, \.motion.driftRadius, \.motion.driftFrequency,
                \.motion.driftVariation, \.motion.crossRadius, \.motion.crossFrequency,
                \.appearance.size, \.appearance.sizeVariation, \.appearance.opacity,
                \.appearance.opacityVariation, \.appearance.colorVariation, \.appearance.stars,
                \.appearance.halo, \.appearance.glow, \.appearance.twinkle,
                \.appearance.frequency,
            ] { layer[keyPath: path] = layer[keyPath: path] * 0.75 + 0.05 }
            layer.distribution = .random
            layer.count = 100
            layer.appearance.color = .init(red: 0.1, green: 0.2, blue: 0.3)
            layer.appearance.endColor = .init(red: 0.4, green: 0.5, blue: 0.6)
            layer.appearance.blend = .additive
        }
        var band = WSSParticlesLayer.LightBand()
        band.structure = .init()
        var covered: Set<String> = []
        for (kind, movement): (WSSParticlesSourceKind, WSSParticlesLayer.Movement) in [
            (.scene, .directed), (.rectangle, .drift), (.point, .drift), (.line, .path),
        ] {
            if kind != .scene { try doc.changeParticlesSource(id, to: kind) }
            let result = try await check(
                "particles \(kind)", view,
                change: {
                    guard case .particles(var layer) = $0 else { return }
                    change(&layer)
                    layer.motion.kind = movement
                    switch layer.source {
                    case .rectangle(let region):
                        layer.source = .rectangle(
                            .init(
                                x: region.x + 5, y: region.y + 6, width: region.width + 7,
                                height: region.height + 8))
                    case .point(let center, _):
                        layer.source = .point(center: center + SIMD2(3, 4), radius: 60)
                        // Hides the share of stars.
                        layer.appearance.shape = .star
                    case .line(let start, let end, _):
                        layer.source = .line(
                            start: start + SIMD2(3, 4), end: end - SIMD2(5, 6), reverse: true)
                        layer.motion.crossEnabled = true
                        layer.lightBand = .init()
                        layer.lightBand?.enabled = true
                        layer.lightBand?.thickness += 1
                        layer.lightBand?.opacity = 0.35
                        layer.lightBand?.halo += 1
                        layer.lightBand?.glow = 0.35
                        layer.lightBand?.color = .init(red: 0.1, green: 0.2, blue: 0.3)
                        layer.lightBand?.structure = .init()
                        layer.lightBand?.structure?.enabled = true
                        layer.lightBand?.structure?.profile = .porous
                        layer.lightBand?.structure?.strength = 0.3
                        layer.lightBand?.structure?.size = 11
                        layer.lightBand?.structure?.softness = 0.7
                    default: break
                    }
                    $0 = .particles(layer)
                },
                implied: try implied(band, "lightBand"),
                // The gradient starts with the base color, not with a value of its own.
                dependents: [
                    "wss.particles.reset.endColor": [
                        "appearance.endColor.red", "appearance.endColor.green",
                        "appearance.endColor.blue",
                    ]
                ], kept: ["seed", "source.type"])
            covered.formUnion(
                result.keys.map { String($0.dropFirst("wss.particles.reset.".count)) })
        }
        assertComplete("particles", without: exceptions)
        XCTAssertEqual(covered.count, 51)
    }

    // MARK: Slime

    private func changedSlime(_ layer: inout WSSSlimeLayer) {
        layer.transform.center = [200, 150]
        layer.transform.size = [40, 50]
        layer.configuration.color = .init(red: 0.1, green: 0.2, blue: 0.3)
        layer.configuration.reflectionColor = .init(red: 0.4, green: 0.2, blue: 0.3)
        layer.configuration.opacity = 0.7
        layer.configuration.gloss = 0.6
        layer.configuration.width = 20
        layer.configuration.length = 90
        layer.configuration.speed = 1.1
        layer.configuration.dropSize = 20
        layer.configuration.direction = 170
        layer.configuration.distance = 200
        layer.configuration.sizeVariation = 0.123
        layer.configuration.refraction = true
        layer.configuration.refractionStrength = 0.3
    }

    private let slimeKept: Set<String> = [
        "slime.cycleOffset", "slime.variationSeed", "slime.targetPuddle", "flowRegion",
        "path.anchors", "path.closed", "path.enabled",
    ]

    func testSlime() async throws {
        try doc.addSlime(seed: 7)
        let view = { WSSSlimeParameterControls(document: self.doc, layer: $0) }
        try await assertUntouched(view)
        var covered: Set<String> = []
        covered.formUnion(
            try await check(
                "slime filament", view,
                change: {
                    guard case .slime(var layer) = $0 else { return }
                    changedSlime(&layer)
                    layer.configuration.showsAnchor = false
                    layer.configuration.extraWait = 2
                    layer.configuration.spawnRegion = .rectangle
                    layer.configuration.regionWidth = 100
                    layer.configuration.regionHeight = 30
                    layer.configuration.formations = 2
                    $0 = .slime(layer)
                }, kept: slimeKept
            ).keys)
        covered.formUnion(
            try await check(
                "slime drop", view,
                change: {
                    guard case .slime(var layer) = $0 else { return }
                    changedSlime(&layer)
                    layer.configuration.mode = .directDrop
                    layer.configuration.timing = .fixedInterval
                    layer.configuration.dropInterval = 9
                    layer.configuration.intervalVariation = 0.07
                    $0 = .slime(layer)
                }, kept: slimeKept
            ).keys)
        let canvas = doc.state.workingModel.canvas
        for end in [WSSSlimeConfiguration.FlowEnd.drip, .drain] {
            covered.formUnion(
                try await check(
                    "slime flow \(end)", view,
                    change: {
                        guard case .slime(var layer) = $0 else { return }
                        changedSlime(&layer)
                        layer.configuration.mode = .surfaceFlow
                        layer.prepareSurfaceFlow(canvas: canvas)
                        layer.path?.direction = .reverse
                        layer.configuration.flowEnd = end
                        for value in WSSSlimeConfiguration.FlowValue.allCases {
                            layer.configuration[keyPath: value.keyPath] *= 0.93
                        }
                        layer.perspective = .init()
                        layer.perspective?.enabled = true
                        layer.perspective?.start = 80
                        layer.perspective?.end = 40
                        layer.configuration.perspectiveAttenuation = false
                        layer.configuration.timing = .fixedInterval
                        layer.configuration.dropInterval = 12
                        layer.configuration.intervalVariation = 0.07
                        $0 = .slime(layer)
                    },
                    implied: try implied(WSSPathPerspective(), "perspective").merging([
                        "path.direction": "forward"
                    ]) { old, _ in old }, kept: slimeKept
                ).keys)
        }
        // The path has its own points; the cycle offset depends on the other sources.
        assertComplete(
            "slime",
            without: general.union([
                "slime.cycleOffset", "slime.variationSeed", "path", "flowRegion",
                "transform.rotation", "transform.scale",
            ]))
        XCTAssertEqual(covered.count, 43)
    }

    func testSlimeTargetPerspective() async throws {
        try doc.addSlimePuddle(seed: 1)
        let puddle = try XCTUnwrap(doc.identity.layers.last?.id)
        try doc.addSlime(seed: 7)
        try doc.setPuddleTarget(puddle, for: try XCTUnwrap(doc.identity.layers.last?.id))
        let result = try await check(
            "target", { WSSSlimeParameterControls(document: self.doc, layer: $0) },
            change: {
                guard case .slime(var layer) = $0 else { return }
                layer.configuration.targetPerspective = false
                $0 = .slime(layer)
            }, kept: slimeKept)
        // The link itself has no button.
        XCTAssertEqual(Array(result.keys), ["wss.slime.reset.targetPerspective"])
    }

    func testSlimePuddle() async throws {
        try doc.addSlimePuddle(seed: 7)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        let view = { WSSSlimePuddleParameterControls(document: self.doc, layer: $0) }
        try await assertUntouched(view)
        func change(_ layer: inout WSSSlimePuddleLayer) {
            layer.transform.center = [200, 150]
            layer.transform.size = [140, 90]
            layer.transform.rotation = 0.3
            for value in WSSSlimePuddleConfiguration.Value.allCases {
                layer.configuration[keyPath: value.keyPath] =
                    layer.configuration[keyPath: value.keyPath] * 0.83 + 0.013
            }
            layer.configuration.color = .init(red: 0.1, green: 0.2, blue: 0.3)
            layer.configuration.reflectionColor = .init(red: 0.4, green: 0.2, blue: 0.3)
            layer.configuration.reaction = .ringing
            layer.configuration.splashes = true
            layer.configuration.splashStyle = .strong
            layer.configuration.splashAdapts = false
            layer.configuration.refraction = true
            layer.configuration.refractionStrength = 0.3
        }
        let kept = general.union(["puddle.seed", "id", "transform.scale"])
        try await check(
            "puddle", view,
            change: {
                guard case .slimePuddle(var layer) = $0 else { return }
                change(&layer)
                $0 = .slimePuddle(layer)
            }, without: kept, kept: ["puddle.seed", "id"])
        try await doc.setSlimePuddleShape(id, .custom)
        doc.setDrainEditing(id, true)
        try await doc.manageMask(.create)
        let mask = try XCTUnwrap(doc.slimePuddleLayer(id)?.mask)
        let result = try await check(
            "painted puddle", view,
            change: {
                guard case .slimePuddle(var layer) = $0 else { return }
                layer.drain.motion = .waves
                layer.drain.field = .direct
                layer.drain.lowering = 0.4
                layer.drain.speed = 50
                layer.drain.detail = 0.3
                layer.configuration.impactReactions = false
                $0 = .slimePuddle(layer)
            }, implied: try implied(WSSSlimePuddleDrain(), "drain"),
            // The generated shape is not stored; checked below.
            dependents: ["wss.slimePuddle.reset.shapeMode": ["shape"]])
        XCTAssertEqual(result.count, 6)
        // Back to the generated shape: the painted areas stay stored.
        XCTAssertEqual(doc.slimePuddleLayer(id)?.mask, mask)
        XCTAssertNotNil(doc.slimePuddleLayer(id)?.drainMask)
        try doc.change(id) { $0.drain.detail = 0.3 }
        try await show(view(id))
        press(try XCTUnwrap(buttons()["wss.slimePuddle.reset.drainDetail"]))
        XCTAssertEqual(doc.slimePuddleLayer(id)?.drain.detail, WSSSlimePuddleDrain().detail)
        press(try XCTUnwrap(buttons()["wss.slimePuddle.reset.shapeMode"]))
        XCTAssertEqual(doc.slimePuddleLayer(id)?.shape, .generated)
        XCTAssertEqual(doc.slimePuddleLayer(id)?.mask, mask)
        XCTAssertNotNil(doc.slimePuddleLayer(id)?.drainMask)
    }

    // MARK: Image effects

    func testImageEffects() async throws {
        let id = doc.identity.layers[0].id
        for (kind, count): (WSSAddableEffect, Int) in [(.ripple, 8), (.clouds, 6), (.flow, 3)] {
            doc.select(.layer(id))
            try doc.addEffect(kind)
            let effect = try XCTUnwrap(doc.identity.layers[0].effects.last)
            let view = { (layer: WSSLayerID) in
                WSSEditorParameterControls(document: self.doc, layerID: layer, effectID: effect)
            }
            try await assertUntouched(view)
            let address = try XCTUnwrap(doc.identity.address(id, effect: effect))
            var model = doc.state.workingModel
            for parameter in WSSEditorParameter.allCases {
                guard let value = parameter.value(in: model, at: address) else { continue }
                XCTAssertEqual(value, WSSAddableEffect.standard(parameter), "\(parameter)")
                let range = parameter.validRange
                let goal = value == range.lowerBound ? range.upperBound : range.lowerBound
                model = try parameter.applying(value * 0.98 + goal * 0.02, to: model, at: address)
            }
            let changed = model
            let result = try await check(
                "\(kind)", view, change: { $0 = changed.layers[0].content },
                without: general.union([
                    "image", "transform", "effects", "opacity", "color", "animation", "id",
                ]))
            XCTAssertEqual(result.count, count, "\(kind)")
        }
    }

    // MARK: Music Notes and text

    private func changedRelief() -> WSSMusicNotesRelief {
        var relief = WSSMusicNotesRelief()
        relief.profile = .bevel
        relief.width = 0.05
        relief.height = 0.7
        relief.clef = .joined
        relief.metallic = 0.6
        relief.gloss = 0.3
        relief.light.direction = 90
        relief.light.intensity = 0.7
        relief.light.reflection = 0.6
        relief.shadow = .init()
        relief.shadow?.enabled = true
        relief.shadow?.distance = 0.05
        relief.shadow?.softness = 0.04
        relief.shadow?.opacity = 0.4
        relief.outline = .init()
        relief.outline?.enabled = true
        relief.outline?.width = 0.02
        return relief
    }

    private func changedGradient() -> WSSColorGradient {
        var gradient = WSSColorGradient()
        gradient.kind = .radial
        gradient.start = .init(red: 0.7, green: 0.9, blue: 0.5)
        gradient.end = .init(red: 0.4, green: 0.2, blue: 0.9)
        gradient.angle = 100
        gradient.position = 0.3
        return gradient
    }

    /// The defaults of the optional parts. An absent part counts as switched off.
    private func optionalParts<Relief: Encodable>(_ relief: Relief) throws -> Values {
        var result = try implied(WSSPathPerspective(), "perspective")
        result.merge(try implied(WSSColorGradient(), "gradient")) { $1 }
        result.merge(try implied(relief, "relief")) { $1 }
        for key in ["gradient", "relief", "relief.shadow", "relief.outline"] {
            result[key + ".enabled"] = "0"
        }
        // The edge starts differently for every profile.
        result["relief.width"] = String(WSSMusicNotesRelief.Profile.bevel.defaultWidth)
        // A gradient starts with the color of the notes or the text.
        for (part, value) in ["red": "0.1", "green": "0.2", "blue": "0.3"] {
            result["gradient.start." + part] = value
        }
        result["path.direction"] = "forward"
        return result
    }

    private var region: WSSSceneDocumentV1.Region { .init(x: 40, y: 30, width: 500, height: 280) }

    /// Everything an inspector can store in a layer of notes, also what is switched off or
    /// belongs to another way of display.
    private func fill(_ layer: inout WSSMusicNotesLayer) {
        layer.notes.count = 5
        layer.notes.size = 60
        layer.notes.color = .init(red: 0.1, green: 0.2, blue: 0.3)
        layer.notes.opacity = 0.5
        layer.notes.direction = 45
        layer.notes.speed = 50
        layer.notes.hover = true
        layer.notes.rotation = true
        layer.notes.hoverStrength = 20
        layer.notes.hoverFrequency = 0.4
        layer.notes.rotationStrength = 30
        layer.notes.rotationFrequency = 0.3
        layer.notes.symbols = [.trebleClef]
        layer.path = .editorDefault
        layer.path?.enabled = true
        layer.path?.direction = .reverse
        layer.staff = .init()
        layer.staff?.enabled = true
        layer.staff?.spacing = 14
        layer.staff?.width = 2
        layer.staff?.color = .init(red: 0.3, green: 0.2, blue: 0.1)
        layer.staff?.opacity = 0.6
        layer.staff?.extendStart = true
        layer.staff?.extendEnd = true
        layer.perspective = .init()
        layer.perspective?.enabled = true
        layer.perspective?.start = 80
        layer.perspective?.end = 40
        var single = WSSMusicNotesLayer.SingleSymbol()
        single.symbol = .trebleClef
        single.size = 90
        single.color = .init(red: 0.1, green: 0.2, blue: 0.3)
        single.opacity = 0.4
        single.rotationMode = .continuous
        single.spinPeriod = 20
        single.spinDirection = .counterclockwise
        single.spinAxis = .vertical
        layer.freeSymbol = single
        layer.anchoredSymbol = single
        layer.freePosition = SIMD2(100, 90)
        layer.anchorPosition = 20
        layer.alignToPath = true
        layer.relief = changedRelief()
        layer.gradient = changedGradient()
    }

    private func withNotes(_ content: inout Content, _ body: (inout WSSMusicNotesLayer) -> Void) {
        guard case .musicNotes(var layer) = content else { return }
        body(&layer)
        content = .musicNotes(layer)
    }

    /// Gives a layer a surface and a pattern picture, takes the pictures and undoes the rest.
    private func pictures(
        _ id: WSSLayerID
    ) async throws -> (surface: WSSMusicNotesSurface, pattern: WSSReliefPattern.Picture) {
        let start = doc.state.workingModel
        await doc.chooseMusicNotesImage(.surface, id, texture: .marble, bundle: Localization.bundle)
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try doc.changeMusicNotesRelief(id, name: "Pattern") {
            $0.pattern = .init(.custom)
            $0.pattern?.enabled = true
        }
        await doc.chooseMusicNotesImage(.pattern, id, texture: .grid, bundle: Localization.bundle)
        let layer = try XCTUnwrap(doc.materialLayer(id))
        var surface = try XCTUnwrap(layer.surface)
        surface.mode = .darken
        surface.intensity = 0.4
        surface.mapping = .stretch
        surface.scale = 2
        surface.rotation = 20
        var picture = try XCTUnwrap(layer.sharedRelief?.pattern?.picture)
        picture.form = .engraved
        picture.strength = 0.3
        picture.size = 0.9
        picture.direction = 30
        try doc.mutate(start, name: "Start")
        return (surface, picture)
    }

    /// What differs between the cases of one inspector.
    private enum Material: CaseIterable { case radial, picture, pattern, switchedOff }

    private func apply(
        _ material: Material, _ pictures: (WSSMusicNotesSurface, WSSReliefPattern.Picture),
        gradient: inout WSSColorGradient?, surface: inout WSSMusicNotesSurface?,
        pattern: inout WSSReliefPattern?
    ) {
        surface = pictures.0
        switch material {
        case .radial: break
        case .picture:
            gradient?.kind = .linear
            pattern = .init(.custom)
            pattern?.picture = pictures.1
            pattern?.enabled = true
        case .pattern:
            gradient?.enabled = false
            pattern = .init()
            pattern?.enabled = true
            pattern?.form = .raised
            pattern?.strength = 0.4
            pattern?.size = 0.08
            pattern?.direction = 10
        case .switchedOff:
            gradient?.enabled = false
            surface?.enabled = false
        }
    }

    private func patternParts() throws -> Values {
        var parts = try implied(WSSReliefPattern(), "relief.pattern")
        parts["relief.pattern.enabled"] = "0"
        parts["relief.pattern.picture.form"] = "raised"
        parts["relief.pattern.picture.strength"] = "0.7"
        parts["relief.pattern.picture.size"] = "0.4"
        parts["relief.pattern.picture.direction"] = "0"
        parts["surface.enabled"] = "1"
        parts["surface.mode"] = "modulate"
        parts["surface.intensity"] = "1"
        parts["surface.mapping"] = "fill"
        return parts
    }

    /// Imported pictures, drawn curves, seeds.
    private let materialKept: Set<String> = [
        "surface.image", "surface.displayName", "surface.textureID", "relief.pattern.picture.image",
        "relief.pattern.picture.displayName", "relief.pattern.picture.textureID", "path.anchors",
        "path.closed",
    ]

    func testMusicNotes() async throws {
        try doc.addMusicNotes(seed: 7)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        let view = { WSSMusicNotesParameterControls(document: self.doc, layer: $0) }
        try await assertUntouched(view)
        let pictures = try await pictures(id)
        try change {
            withNotes(&$0) {
                $0.path = .editorDefault
                $0.path?.enabled = false
            }
        }
        try doc.setDepthTarget(doc.identity.layers[0].id, for: id)
        let depth = try XCTUnwrap(doc.musicNotesLayer(id)?.depth)
        var relief = WSSMusicNotesRelief()
        relief.shadow = .init()
        relief.outline = .init()
        var staff = WSSMusicNotesStaff()
        staff.enabled = false
        let symbol = WSSMusicNotesLayer.SingleSymbol()
        let parts = try optionalParts(relief)
            .merging(try implied(staff, "staff")) { $1 }
            .merging(try implied(symbol, "freeSymbol")) { $1 }
            .merging(try implied(symbol, "anchoredSymbol")) { $1 }
            .merging(try patternParts()) { $1 }
            .merging([
                "anchorPosition": "50", "freePosition.0": "320", "freePosition.1": "180",
                "freeSymbol.rotationMode": "none",
                "anchoredSymbol.rotationMode": "none", "depth.enabled": "1",
            ]) { $1 }
        let cases: [(WSSMusicNotesLayer.Placement, Bool, Material)] = [
            (.animatedPath, true, .radial), (.freeSingle, true, .pattern),
            (.anchoredSingle, true, .switchedOff), (.animatedPath, false, .picture),
            (.animatedPath, true, .switchedOff),
        ]
        for (placement, path, material) in cases {
            try await check(
                "notes \(placement) \(path)", view,
                change: {
                    withNotes(&$0) {
                        fill(&$0)
                        apply(
                            material, pictures, gradient: &$0.gradient, surface: &$0.surface,
                            pattern: &$0.relief!.pattern)
                        $0.placement = placement == .animatedPath ? nil : placement
                        $0.path?.enabled = path
                        $0.depth = depth
                        $0.depth?.enabled = material == .radial
                        $0.depth?.start = depth.start == .inFront ? .behind : .inFront
                        $0.depth?.includesStaff = true
                    }
                }, implied: parts, once: true,
                dependents: ["wss.musicNotes.relief.reset.patternKind": ["relief.pattern"]])
        }
        assertComplete(
            "notes",
            without: general.union(materialKept).union([
                "musicNotes.seed", "depth.target", "depth.changes",
            ]))
    }

    func testText() async throws {
        try doc.addText(seed: 7)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        let view = { WSSTextParameterControls(document: self.doc, layer: $0) }
        try await assertUntouched(view)
        let pictures = try await pictures(id)
        var relief = WSSTextRelief()
        // The own width of the edge starts with this number.
        relief.width = WSSMusicNotesRelief.Profile.bevel.defaultWidth
        relief.shadow = .init()
        relief.outline = .init()
        let motion = WSSTextLayer.Motion(
            hover: .init(strength: 12, frequency: 0.23),
            rocking: .init(strength: 100, frequency: 0.13), spin: .init())
        // Moving copies start with their own speed.
        let speed = ["motion.speed": "24"]
        let parts = try optionalParts(relief).merging(try implied(motion, "motion")) { $1 }
            .merging(try patternParts()) { $1 }.merging(speed) { $1 }
        for (arrangement, material) in zip(WSSTextLayer.Arrangement.allCases, Material.allCases) {
            try await check(
                "text \(arrangement)", view,
                change: {
                    guard case .text(var layer) = $0 else { return }
                    fill(&layer)
                    apply(
                        material, pictures, gradient: &layer.gradient, surface: &layer.surface,
                        pattern: &layer.relief!.pattern)
                    layer.relief?.patternArea = .text
                    layer.motion.arrangement = arrangement
                    $0 = .text(layer)
                }, implied: parts, once: true,
                dependents: [
                    // Following the strokes of the font removes the own width.
                    "wss.text.reset.edgeAutomatic": ["relief.width"],
                    "wss.musicNotes.relief.reset.patternKind": ["relief.pattern"],
                ])
        }
        assertComplete(
            "text",
            without: general.union(materialKept).union([
                "motion.seed", "motion.arrangement", "text.string", "path.enabled",
            ]))
    }

    // MARK: The reset of a whole layer

    func testTheGlobalResetOfMusicNotesCoversEverySetting() async throws {
        try doc.addMusicNotes(seed: 7)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        let new = try XCTUnwrap(doc.musicNotesLayer(id))
        let pictures = try await pictures(id)
        try doc.setDepthTarget(doc.identity.layers[0].id, for: id)
        for material in Material.allCases {
            try change {
                withNotes(&$0) {
                    fill(&$0)
                    apply(
                        material, pictures, gradient: &$0.gradient, surface: &$0.surface,
                        pattern: &$0.relief!.pattern)
                    $0.placement = material == .picture ? .freeSingle : nil
                    $0.region = region
                    if material == .switchedOff {
                        $0.path?.enabled = false
                        $0.staff?.enabled = false
                        $0.relief?.enabled = false
                        $0.perspective?.enabled = false
                        $0.depth?.enabled = false
                    }
                }
            }
            var expected = new
            // A new layer has a random seed, the reset the fixed one.
            expected.notes = .init()
            expected.region = region
            expected.path = doc.musicNotesLayer(id)?.path
            expected.path?.enabled = false
            expected.path?.direction = .forward
            try assertGlobal(
                id, "\(material)", reset: { try doc.resetMusicNotes(id) },
                expected: { doc.musicNotesLayer(id) == expected })
        }
    }

    func testTheGlobalResetOfTextCoversEverySetting() async throws {
        try doc.addText(seed: 7)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        let pictures = try await pictures(id)
        for (arrangement, material) in zip(WSSTextLayer.Arrangement.allCases, Material.allCases) {
            try change {
                guard case .text(var layer) = $0 else { return }
                fill(&layer)
                apply(
                    material, pictures, gradient: &layer.gradient, surface: &layer.surface,
                    pattern: &layer.relief!.pattern)
                layer.region = region
                layer.motion.arrangement = arrangement
                if material == .switchedOff { layer.relief?.enabled = false }
                $0 = .text(layer)
            }
            var expected = WSSTextLayer.standard(canvas: doc.state.workingModel.canvas)
            expected.region = region
            expected.text.string = "Reset\nme"
            expected.path = doc.textLayer(id)?.path
            expected.path?.direction = .forward
            try assertGlobal(
                id, "\(material)", reset: { try doc.resetText(id) },
                expected: { doc.textLayer(id) == expected })
        }
    }

    func testTheGlobalResetOfFogKeepsOnlyTheMask() async throws {
        try doc.addFog()
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        let mask = try XCTUnwrap(doc.fogLayer(id)?.mask)
        try change {
            guard case .fog(var layer) = $0 else { return }
            for parameter in WSSFogParameter.allCases {
                let range = parameter.range
                layer.fog[keyPath: parameter.keyPath] =
                    range.lowerBound * 0.3 + range.upperBound * 0.7
            }
            layer.fog.color = .init(red: 0.1, green: 0.2, blue: 0.3)
            $0 = .fog(layer)
        }
        try assertGlobal(
            id, "fog", reset: { try doc.resetFog(id) },
            expected: { doc.fogLayer(id)?.fog == .defaults && doc.fogLayer(id)?.mask == mask })
    }

    /// Changes every stored setting of a layer, also those of other modes and older scenes, and
    /// resets the whole effect. `kept` stays, `fixed` names what this layer cannot change here.
    private func assertWhole(
        _ name: String, kept: Set<String>, fixed: Set<String> = [], line: UInt = #line,
        change: (inout Content) throws -> Void
    ) throws {
        let start = doc.state.workingModel
        let new = try stored()
        try self.change(change)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        let changedModel = doc.state.workingModel
        let changed = try stored()
        func matches(_ key: String, _ set: Set<String>) -> Bool {
            set.contains { key == $0 || key.hasPrefix($0 + ".") }
        }
        // The case itself has to be complete.
        XCTAssertEqual(
            changed.filter { new[$0.key] == $0.value && !matches($0.key, fixed.union(kept)) }
                .keys.filter { !["type", "visible", "composition"].contains($0) }.sorted(), [],
            "\(name): not changed", line: line)
        doc.undoManager.removeAllActions()
        try doc.resetEffect(id)
        let result = doc.state.workingModel
        let after = try stored()
        for key in Set(after.keys).union(new.keys).union(changed.keys) {
            let expected = matches(key, kept) ? changed[key] : new[key]
            XCTAssertEqual(after[key], expected, "\(name): \(key)", line: line)
        }
        XCTAssertEqual(result.layers.dropLast(), changedModel.layers.dropLast(), line: line)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, changedModel, "\(name): Undo", line: line)
        XCTAssertFalse(doc.undoManager.canUndo, name, line: line)
        doc.undoManager.redo()
        XCTAssertEqual(doc.state.workingModel, result, "\(name): Redo", line: line)
        // A second reset finds nothing to do and adds no step.
        doc.undoManager.removeAllActions()
        try doc.resetEffect(id)
        XCTAssertFalse(doc.undoManager.canUndo, name, line: line)
        try doc.mutate(start, name: "Start")
    }

    func testTheGlobalResetCoversWhatAnInspectorDoesNotShow() throws {
        // An older rain without profiles.
        try doc.addRain(seed: 7)
        try assertWhole("rain", kept: ["rain.seed"], fixed: ["region"]) {
            guard case .rain(var layer) = $0 else { return }
            var rain = layer.rain.effect
            rain.profiles = nil
            rain.length = 50
            rain.width = 2
            rain.density = 80
            rain.speed = 400
            rain.direction = 340
            rain.opacity.min = 0.1
            rain.opacity.max = 0.2
            layer.rain = .init(effect: rain)
            $0 = .rain(layer)
        }
        // An older trail with a palette and without a length.
        try doc.addTrail()
        try assertWhole("trail", kept: ["seed", "trail.seed"]) {
            guard case .trail(var trail, let visible) = $0 else { return }
            trail.colors = [
                .init(r: 1, g: 0.1, b: 0.5), .init(r: 0.5, g: 0.5, b: 0.5),
                .init(r: 0.5, g: 0.5, b: 0),
            ]
            trail.colorMode = .sampleRandom
            trail.maxLength = nil
            trail.width = 5
            trail.curveSmoothing = 0.4
            trail.lifetime = 2
            trail.fadeIn = 0.2
            trail.fadeOut = 1.5
            trail.emissionRate = 20
            trail.opacity = 0.5
            trail.edgeSoftness = 0.2
            trail.seed = 9
            $0 = .trail(trail, visible: visible)
        }
        try doc.addBubbles(.soap, seed: 7)
        let picture = try XCTUnwrap(doc.bubbleImageChoices.first?.asset)
        try assertWhole(
            "bubbles", kept: ["bubbles.seed", "bubbles.type", "bubbles.refractionImage"]
        ) {
            changedBubbles(&$0) {
                $0.film = WSSBubblesFilm.allCases.first {
                    $0 != WSSBubblesConfiguration.standard(.soap).film
                }!
                $0.source = .region
                $0.end = .tearDroplets
                $0.refraction = .image
                $0.refractionImage = picture
            }
        }
    }

    private func changedDepth() -> WSSMusicNotesDepth? {
        var depth = doc.musicNotesLayer(doc.identity.layers.last!.id)?.depth
        depth?.enabled = false
        depth?.start = .behind
        depth?.changes = [.init(position: 30, side: .inFront), .init(position: 60, side: .behind)]
        return depth
    }

    func testTheGlobalResetOfParticlesKeepsCurveLinkAndDepth() throws {
        try doc.addMusicNotes(seed: 1)
        let notes = try XCTUnwrap(doc.identity.layers.last?.id)
        try change { withNotes(&$0) { $0.path = .editorDefault } }
        try change { withNotes(&$0) { $0.path?.enabled = true } }
        try doc.setDepthTarget(doc.identity.layers[0].id, for: notes)
        let depth = try XCTUnwrap(changedDepth())
        try doc.addParticles(seed: 7)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        for closed in [false, true] {
            try doc.changeParticlesSource(id, to: closed ? .closedPath : .openPath)
            let outcome = closed ? nil : try doc.linkPath(id, to: notes)
            try change {
                guard case .particles(var layer) = $0 else { return }
                layer.path?.direction = .reverse
                layer.motion.kind = .path
                layer.motion.crossEnabled = true
                layer.motion.speed = 20
                layer.count = 50
                layer.appearance.endColor = .init(red: 0.1, green: 0.2, blue: 0.3)
                layer.lightBand = .init()
                layer.lightBand?.enabled = true
                layer.perspective = .init()
                layer.perspective?.start = 80
                layer.depth = depth
                $0 = .particles(layer)
            }
            let before = doc.state.workingModel
            let link = before.layers[index].pathLink
            XCTAssertEqual(link != nil, !closed, "\(String(describing: outcome))")
            let old = try XCTUnwrap(doc.particlesLayer(id))
            try doc.resetEffect(id)
            var expected = WSSParticlesLayer()
            expected.seed = 7
            expected.source = old.source
            expected.path?.direction = .forward
            expected.depth = WSSMusicNotesDepth(target: depth.target)
            expected.depth?.changes = depth.changes
            XCTAssertEqual(doc.particlesLayer(id), expected)
            XCTAssertEqual(doc.particlesLayer(id)?.path?.anchors, old.path?.anchors)
            // The group stays together, and its other member as it is.
            let after = doc.state.workingModel
            XCTAssertEqual(after.layers[index].pathLink, link)
            XCTAssertEqual(after.layers.dropLast(), before.layers.dropLast())
            doc.undoManager.undo()
            XCTAssertEqual(doc.state.workingModel, before)
            if link != nil { _ = try doc.unlinkPath(id) }
        }
    }

    func testTheGlobalResetOfSlimeKeepsCurveTargetAndDepth() throws {
        try doc.addSlimePuddle(seed: 1)
        let puddle = try XCTUnwrap(doc.identity.layers.last?.id)
        try doc.addMusicNotes(seed: 1)
        let notes = try XCTUnwrap(doc.identity.layers.last?.id)
        try change { withNotes(&$0) { $0.path = .editorDefault } }
        try change { withNotes(&$0) { $0.path?.enabled = true } }
        try doc.setDepthTarget(doc.identity.layers[0].id, for: notes)
        let depth = try XCTUnwrap(changedDepth())
        try doc.addSlime(seed: 7)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        try doc.setPuddleTarget(puddle, for: id)
        try doc.changeSlimeMode(id, to: .surfaceFlow)
        _ = try doc.linkPath(id, to: notes)
        let canvas = doc.state.workingModel.canvas
        for mode in WSSSlimeConfiguration.Mode.allCases {
            try change {
                guard case .slime(var layer) = $0 else { return }
                changedSlime(&layer)
                layer.transform.rotation = 0.2
                layer.configuration.mode = mode
                layer.configuration.cycleOffset = 0.4
                layer.configuration.spawnRegion = .rectangle
                layer.configuration.regionWidth = 100
                layer.configuration.formations = 2
                layer.configuration.flowEnd = .drain
                layer.configuration.flowWidth = 30
                layer.configuration.targetPerspective = false
                layer.configuration.showsAnchor = false
                layer.configuration.extraWait = 2
                layer.path?.direction = .reverse
                layer.perspective = .init()
                layer.perspective?.start = 80
                layer.depth = depth
                $0 = .slime(layer)
            }
            let before = doc.state.workingModel
            let old = try XCTUnwrap(doc.slimeLayer(id))
            XCTAssertNotNil(old.configuration.targetPuddle)
            doc.undoManager.removeAllActions()
            try doc.resetEffect(id)
            var expected = WSSSlimeLayer.standard(canvas: canvas)
            expected.configuration.variationSeed = 7
            expected.configuration.cycleOffset = 0.4
            expected.configuration.targetPuddle = old.configuration.targetPuddle
            expected.flowRegion = old.flowRegion
            expected.path = old.path
            expected.path?.direction = .forward
            expected.depth = WSSMusicNotesDepth(target: depth.target)
            expected.depth?.changes = depth.changes
            XCTAssertEqual(doc.slimeLayer(id), expected, "\(mode)")
            let after = doc.state.workingModel
            XCTAssertNotNil(after.layers[index].pathLink, "\(mode)")
            XCTAssertEqual(after.layers[index].pathLink, before.layers[index].pathLink)
            XCTAssertEqual(after.layers.dropLast(), before.layers.dropLast())
            doc.undoManager.undo()
            XCTAssertEqual(doc.state.workingModel, before)
            XCTAssertFalse(doc.undoManager.canUndo)
        }
    }

    func testTheGlobalResetOfAPuddleKeepsThePaintingInItsFrame() async throws {
        try doc.addSlimePuddle(seed: 7)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        try await doc.setSlimePuddleShape(id, .custom)
        doc.setDrainEditing(id, true)
        try await doc.manageMask(.create)
        let puddleID = UUID()
        try doc.change(id) {
            $0.transform.center = [200, 150]
            $0.transform.size = [140, 50]
            $0.transform.rotation = 0.3
            $0.id = puddleID
            $0.drain.speed = 20
            $0.drain.motion = .waves
            $0.configuration.gloss = 0.4
            $0.configuration.splashes = true
        }
        let old = try XCTUnwrap(doc.slimePuddleLayer(id))
        for shape in WSSSlimePuddleShapeMode.allCases {
            try doc.change(id) { $0.shape = shape }
            try doc.resetEffect(id)
            var expected = WSSSlimePuddleLayer.standard(canvas: doc.state.workingModel.canvas)
            expected.configuration.seed = 7
            expected.id = puddleID
            expected.mask = old.mask
            expected.drainMask = old.drainMask
            expected.transform = old.transform
            XCTAssertNotNil(expected.drainMask)
            XCTAssertEqual(doc.slimePuddleLayer(id), expected, "\(shape)")
            doc.undoManager.undo()
        }
    }

    /// Painted areas stay stored, also where the default setting does not show them, and open
    /// canvas tools end with what they edited.
    func testTheGlobalResetKeepsPaintedAreasAndEndsTheirTools() async throws {
        try doc.addRain(seed: 7)
        let rain = try XCTUnwrap(doc.identity.layers.last?.id)
        await doc.maskCanvas.waitForLoad()
        try await doc.manageMask(.create)
        try doc.setRain(.speed, value: 1234.5, layer: rain)
        let rainMask = try XCTUnwrap(doc.rainLayer(rain)?.mask)
        let region = doc.rainLayer(rain)?.region
        try doc.resetEffect(rain)
        XCTAssertEqual(doc.rainLayer(rain)?.mask, rainMask)
        XCTAssertEqual(doc.rainLayer(rain)?.region, region)

        try doc.addBubbles(.soap, seed: 7)
        let bubbles = try XCTUnwrap(doc.identity.layers.last?.id)
        try doc.changeBubbles(bubbles, name: "Source") { $0.source = .mask }
        await doc.maskCanvas.waitForLoad()
        try await doc.manageMask(.create)
        doc.maskCanvas.setBrush(true)
        let painted = doc.state.workingModel
        let mask = try XCTUnwrap(doc.bubblesLayer(bubbles)?.mask)
        try doc.resetEffect(bubbles)
        XCTAssertEqual(doc.bubblesLayer(bubbles)?.mask, mask)
        XCTAssertEqual(doc.bubblesLayer(bubbles)?.bubbles.source, .scene)
        XCTAssertNil(doc.maskManagementTarget)
        XCTAssertFalse(doc.maskCanvas.brushEnabled)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, painted)

        try doc.addSlime(seed: 7)
        let slime = try XCTUnwrap(doc.identity.layers.last?.id)
        try doc.changeSlimeMode(slime, to: .surfaceFlow)
        doc.beginMusicNotesPathEditing(slime)
        XCTAssertEqual(doc.musicNotesPathEditLayer, slime)
        let path = doc.slimeLayer(slime)?.path
        try doc.resetEffect(slime)
        XCTAssertNil(doc.musicNotesPathEditLayer)
        XCTAssertEqual(doc.slimeLayer(slime)?.path, path)
        XCTAssertNotNil(path)
    }

    func testTheGlobalResetOfAnImageEffectKeepsItsMaskAndTheOtherEffects() async throws {
        let id = doc.identity.layers[0].id
        for kind in [WSSAddableEffect.ripple, .clouds, .flow] {
            doc.select(.layer(id))
            try doc.addEffect(kind)
            // Clouds bring a mask of their own.
            if kind == .ripple { try await doc.manageMask(.create) }
        }
        try doc.editImageRotation(id, name: .imageRotationEnabled) {
            $0 = .init()
            $0?.axis = .z
            $0?.choose(.pendulum)
        }
        let new = doc.state.workingModel
        guard case .image(var image) = new.layers[0].content else { return XCTFail("image") }
        for index in image.effects.indices {
            try image.effects[index].updateParameters {
                switch $0 {
                case .ripple(var ripple):
                    ripple.amplitude = 9
                    ripple.lateralDetail = 2
                    ripple.seed = 5
                    $0 = .ripple(ripple)
                case .clouds(var clouds):
                    clouds.density = 0.2
                    clouds.softness = 0.3
                    clouds.shadingAmount = 0.4
                    clouds.shadingDirection = 40
                    clouds.secondaryInfluence = 0.6
                    clouds.secondaryField = .init(velocity: SIMD2(3, 4), scale: 90)
                    clouds.seed = 6
                    $0 = .clouds(clouds)
                case .flow(var flow):
                    flow.speed = 12
                    flow.strength = 5
                    flow.edgeProtectionPixels = 7
                    $0 = .flow(flow)
                }
            }
        }
        var changed = new
        changed.layers[0].content = .image(image)
        try doc.mutate(changed, name: "Change")
        for (position, effect) in doc.identity.layers[0].effects.enumerated() {
            doc.undoManager.removeAllActions()
            try doc.resetImageEffect(effect, of: id)
            guard case .image(let reset) = doc.state.workingModel.layers[0].content,
                case .image(var expected) = new.layers[0].content
            else { return XCTFail("image") }
            // The seed of this effect stays.
            try expected.effects[position].updateParameters {
                switch $0 {
                case .ripple(var ripple):
                    ripple.seed = 5
                    $0 = .ripple(ripple)
                case .clouds(var clouds):
                    clouds.seed = 6
                    $0 = .clouds(clouds)
                case .flow: break
                }
            }
            for other in image.effects.indices {
                XCTAssertEqual(
                    reset.effects[other],
                    other == position ? expected.effects[other] : image.effects[other],
                    "\(position) \(other)")
            }
            XCTAssertEqual(reset.effects[position].maskPath, image.effects[position].maskPath)
            XCTAssertEqual(reset.effects[position].maskPath != nil, position < 2)
            XCTAssertEqual(reset.animation, image.animation)
            doc.undoManager.undo()
            XCTAssertEqual(doc.state.workingModel, changed)
            XCTAssertFalse(doc.undoManager.canUndo)
        }
        // The rotation goes back alone and stays on.
        try doc.resetImageRotation(id)
        var expected = image
        expected.animation = .init()
        XCTAssertEqual(doc.state.workingModel.layers[0].content, .image(expected))
    }

    /// The bubbles of a whole scene are limited. A new layer needs more than is left here.
    func testARefusedGlobalResetChangesNothingAndSaysWhy() async throws {
        try doc.addBubbles(.airBubble, seed: 1)
        try change { changedBubbles(&$0) { $0.slots = 5 } }
        let first = doc.state.workingModel.layers[index]
        while case let rest = WSSBubblesLayer.maximumSlotsPerScene - slotsInScene(), rest > 0 {
            try doc.addBubbles(.airBubble, seed: 1)
            try change { changedBubbles(&$0) { $0.slots = min(rest, 200) } }
        }
        // The small layer comes last, as the other cases expect it.
        var model = doc.state.workingModel
        model.layers.swapAt(1, index)
        try doc.mutate(model, name: "Order")
        XCTAssertEqual(doc.state.workingModel.layers[index], first)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        let before = doc.state.workingModel
        doc.undoManager.removeAllActions()
        try await show(WSSBubblesParameterControls(document: doc, layer: id, expandsGroups: true))
        let shown = buttons().keys.sorted()
        var message = ""
        XCTAssertThrowsError(try doc.resetEffect(id)) {
            message = EditorErrorPresentation.message($0)
        }
        XCTAssertFalse(message.isEmpty)
        press(
            try XCTUnwrap(
                nodes().first { text($0, "accessibilityIdentifier") == "wss.bubbles.resetAll" }))
        try await settle()
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)
        XCTAssertEqual(buttons().keys.sorted(), shown)
        XCTAssertTrue(
            nodes().contains {
                [text($0, "accessibilityValue"), text($0, "accessibilityLabel")].contains(message)
            }, message)
    }

    private func slotsInScene() -> Int {
        doc.state.workingModel.layers.reduce(0) {
            guard case .bubbles(let layer) = $1.content else { return $0 }
            return $0 + layer.bubbles.slots
        }
    }

    private func assertGlobal(
        _ id: WSSLayerID, _ name: String, line: UInt = #line, reset: () throws -> Void,
        expected: () -> Bool
    ) throws {
        let changed = doc.state.workingModel
        XCTAssertFalse(expected(), name, line: line)
        doc.undoManager.removeAllActions()
        try reset()
        XCTAssertTrue(expected(), name, line: line)
        let result = doc.state.workingModel
        // The other layers keep everything.
        XCTAssertEqual(result.layers.dropLast(), changed.layers.dropLast(), name, line: line)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, changed, name, line: line)
        XCTAssertFalse(doc.undoManager.canUndo, name, line: line)
        doc.undoManager.redo()
        XCTAssertEqual(doc.state.workingModel, result, name, line: line)
    }

    // MARK: Image rotation, files

    private struct RotationControls: View {
        @ObservedObject var document: WSSEditorDocument
        let layer: WSSLayerID
        var body: some View {
            if case .image(let image) = document.state.workingModel.layers[0].content {
                WSSImageRotationControls(
                    document: document, layer: layer, animation: image.animation)
            }
        }
    }

    func testImageRotation() async throws {
        let id = doc.identity.layers[0].id
        try doc.editImageRotation(id, name: .imageRotationEnabled) { $0 = .init() }
        let view = { RotationControls(document: self.doc, layer: $0) }
        try await assertUntouched(view)
        let result = try await check(
            "rotation", view,
            change: {
                guard case .image(var image) = $0 else { return }
                image.animation?.axis = .z
                image.animation?.choose(.pendulum)
                image.animation?.halfRangeDegrees = 50
                image.animation?.periodSeconds = 9
                image.animation?.direction = .negative
                image.animation?.startAngleDegrees = 20
                $0 = .image(image)
            }, implied: ["animation.halfRangeDegrees": "35"],
            without: general.union([
                "image", "transform", "composition", "effects", "opacity",
            ]),
            // Only a pendulum has a deflection.
            dependents: ["wss.image.rotation.reset.mode": ["animation.halfRangeDegrees"]])
        XCTAssertEqual(result.count, 6)
    }

    func testAResetSettingIsSavedAndReopened() async throws {
        try doc.addRain(seed: 7)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        let new = try stored()
        try doc.setRain(.speed, value: 1234.5, layer: id)
        let view = WSSRainParameterControls(document: doc, layer: id)
        try await show(view)
        for (resets, button) in [
            (false, ""), (true, "wss.rain.reset.speed"), (false, ""), (true, "wss.rain.resetAll"),
        ] {
            if !resets { try doc.setRain(.speed, value: 1234.5, layer: id) }
            try await settle()
            if resets {
                press(
                    try XCTUnwrap(
                        nodes().first { text($0, "accessibilityIdentifier") == button }, button))
                XCTAssertEqual(try stored(), new)
            }
            let expected = doc.state.workingModel
            let saved = await doc.save()
            XCTAssertTrue(saved)
            let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
            XCTAssertEqual(reopened.document, expected)
            // Opening the inspector of a saved scene changes nothing.
            let other = WSSEditorDocument(project: reopened)
            defer { other.close() }
            let layer = try XCTUnwrap(other.identity.layers.last?.id)
            try await show(WSSRainParameterControls(document: other, layer: layer))
            XCTAssertEqual(
                buttons().keys.sorted(), resets ? [] : ["wss.rain.reset.speed"])
            XCTAssertEqual(other.state.workingModel, expected)
            XCTAssertFalse(other.undoManager.canUndo)
            try await show(view)
        }
    }

    func testAResetIsPartOfTheAutomaticDraft() async throws {
        let box = try EditorDraftSandbox()
        defer { box.delete() }
        let manual = ManualDraftClock()
        let time = manual.time
        let autosave = EditorDraftAutosave(
            document: doc,
            writer: EditorDraftWriter(
                store: box.store(EditorDraftHooks()), appVersion: "0.0.1", appBuild: "7",
                uptime: { time.now }), clock: manual.clock)
        func draft() async throws -> WSSSceneDocumentV1 {
            await manual.advance(10, [autosave])
            let id = await autosave.writer.draftID
            let data = try Data(
                contentsOf: box.folder(try XCTUnwrap(id)).appendingPathComponent("draft.json"))
            guard case .valid(let manifest) = EditorDraftManifest.read(data) else {
                throw EditorDraftError.missing
            }
            return manifest.scene
        }
        try doc.addRain(seed: 7)
        let id = try XCTUnwrap(doc.identity.layers.last?.id)
        let new = doc.state.workingModel
        try doc.setRain(.speed, value: 1234.5, layer: id)
        let changed = try await draft()
        XCTAssertEqual(changed, doc.state.workingModel)
        XCTAssertNotEqual(changed, new)
        try await show(WSSRainParameterControls(document: doc, layer: id))
        press(try XCTUnwrap(buttons()["wss.rain.reset.speed"]))
        let restored = try await draft()
        XCTAssertEqual(restored, new)
        try doc.setRain(.speed, value: 1234.5, layer: id)
        let again = try await draft()
        XCTAssertEqual(again, changed)
        try doc.resetEffect(id)
        let whole = try await draft()
        XCTAssertEqual(whole, new)
    }

    private func fill(_ layer: inout WSSTextLayer) {
        layer.text.string = "Reset\nme"
        layer.text.font = .init(postScriptName: "Menlo-Regular", family: "Menlo", style: "Regular")
        layer.text.size = 60
        layer.text.color = .init(red: 0.1, green: 0.2, blue: 0.3)
        layer.text.opacity = 0.5
        layer.text.alignment = .left
        layer.text.lineSpacing = 1.2
        layer.text.tracking = 0.1
        layer.text.ligatures = false
        layer.rotation = 20
        layer.motion.count = 3
        layer.motion.direction = 45
        layer.motion.speed = 12
        layer.motion.position = 20
        layer.motion.letters = .rigid
        layer.motion.hover = .init(strength: 20, frequency: 0.4)
        layer.motion.rocking = .init(strength: 30, frequency: 0.3)
        layer.motion.spin = .init()
        layer.motion.spin?.axis = .vertical
        layer.motion.spin?.direction = .counterclockwise
        layer.motion.spin?.period = 20
        layer.path = .editorDefault
        layer.path?.enabled = true
        layer.path?.direction = .reverse
        layer.perspective = .init()
        layer.perspective?.enabled = true
        layer.perspective?.start = 80
        layer.perspective?.end = 40
        layer.gradient = changedGradient()
        layer.gradientArea = .character
        layer.surfaceArea = .text
        var relief = WSSTextRelief()
        let notes = changedRelief()
        relief.profile = .bevel
        relief.width = 0.05
        relief.height = 0.7
        relief.metallic = 0.6
        relief.gloss = 0.3
        relief.light = notes.light
        relief.shadow = notes.shadow
        relief.outline = notes.outline
        layer.relief = relief
    }
}

extension WSSEditorDocument {
    fileprivate func change(
        _ id: WSSLayerID, _ body: (inout WSSSlimePuddleLayer) -> Void
    ) throws {
        try changeSlimePuddle(id, name: "Change", change: body)
    }
}
