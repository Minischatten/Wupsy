import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

/// What the sliders of the editor report as their value to accessibility clients such as
/// VoiceOver: the number of the field beside them with its unit, not the slider position.
/// These tests read the provided values; nothing here listens to VoiceOver itself.
@MainActor final class WSSSliderValueTests: XCTestCase {
    private var lab: WSSEditorProjectTests!

    override func setUp() async throws {
        _ = NSApplication.shared
        enableEnhancedUserInterface()
        lab = WSSEditorProjectTests()
        try lab.setUpWithError()
    }

    override func tearDown() async throws { try lab.tearDownWithError() }

    /// The parts of the inspector for the selection, as `WSSEditorView` puts them together.
    private struct Inspector: View {
        @ObservedObject var document: WSSEditorDocument
        var body: some View {
            if let id = document.selection?.layer {
                VStack(alignment: .leading) {
                    if case .image(let image) = document.state.workingModel.layers[
                        document.selectedLayer
                    ].content {
                        WSSImageOpacitySlider(
                            opacity: image.opacity,
                            update: { try? document.setImage(.opacity, value: $0, layer: id) },
                            editingChanged: { _ in })
                        ForEach(
                            document.identity.layers[document.selectedLayer].effects, id: \.self
                        ) {
                            WSSEditorParameterControls(
                                document: document, layerID: id, effectID: $0)
                        }
                    }
                    if document.musicNotesLayer(id) != nil {
                        WSSMusicNotesParameterControls(document: document, layer: id)
                    }
                    if document.textLayer(id) != nil {
                        WSSTextParameterControls(document: document, layer: id, expandsGroups: true)
                    }
                    if document.particlesLayer(id) != nil {
                        WSSParticlesParameterControls(
                            document: document, layer: id, expandsGroups: true)
                    }
                    if document.fogLayer(id) != nil {
                        WSSFogParameterControls(document: document, layer: id)
                    }
                    if document.bubblesLayer(id) != nil {
                        WSSBubblesParameterControls(
                            document: document, layer: id, expandsGroups: true)
                    }
                    if document.rainLayer(id) != nil {
                        WSSRainParameterControls(document: document, layer: id)
                    }
                    if document.trailLayer(id) != nil {
                        WSSTrailParameterControls(document: document, layer: id)
                    }
                    if document.starfieldLayer(id) != nil {
                        WSSStarfieldParameterControls(document: document, layer: id)
                    }
                    if document.stormLayer(id) != nil {
                        WSSStormParameterControls(document: document, layer: id)
                    }
                    if document.slimeLayer(id) != nil {
                        WSSSlimeParameterControls(document: document, layer: id)
                    }
                    if document.slimePuddleLayer(id) != nil {
                        WSSSlimePuddleParameterControls(document: document, layer: id)
                    }
                }.id(id)
            }
        }
    }

    /// A slider and the number field beside it.
    private struct Row {
        let slider: NSObject
        /// Missing while the inspector is being updated: SwiftUI reports a new slider before its
        /// field exists. `check` waits for the field.
        let field: NSTextField?
        let label: String
    }

    private func read(_ object: NSObject, _ key: String) -> Any? {
        object.responds(to: NSSelectorFromString(key))
            ? object.perform(NSSelectorFromString(key))?.takeUnretainedValue() : nil
    }

    private func nodes(_ any: Any, _ depth: Int = 0) -> [NSObject] {
        guard depth < 60, let object = any as? NSObject else { return [] }
        return [object]
            + (read(object, "accessibilityChildren") as? [Any] ?? []).flatMap {
                nodes($0, depth + 1)
            }
    }

    private func role(_ object: NSObject) -> String {
        read(object, "accessibilityRole") as? String ?? ""
    }
    /// The own name, or the text a visible label gives the control.
    private func label(_ object: NSObject) -> String {
        if let own = read(object, "accessibilityLabel") as? String, !own.isEmpty { return own }
        let title = read(object, "accessibilityTitleUIElement") as? NSObject
        return title.flatMap { read($0, "accessibilityValue") as? String } ?? ""
    }
    /// The text accessibility clients get for the value.
    private func spoken(_ slider: NSObject) -> String? {
        read(slider, "accessibilityValueDescription") as? String
    }

    private func fields(_ view: NSView) -> [NSTextField] {
        (view as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? view.subviews.flatMap(fields)
    }

    private func show(_ view: some View, width: CGFloat = 400) async throws -> NSView {
        let host = NSHostingView(
            rootView: view.frame(width: width, height: 6000, alignment: .top))
        let window = NSWindow(
            contentRect: NSRect(x: 40, y: 40, width: width, height: 6000), styleMask: .titled,
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        try await settle(host)
        for group in nodes(host)
        where role(group) == "AXDisclosureTriangle"
            && (read(group, "accessibilityValue") as? NSNumber)?.boolValue == false
        {
            _ = group.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
        }
        try await settle(host)
        return host
    }

    private func settle(_ host: NSView) async throws {
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(60))
        host.layoutSubtreeIfNeeded()
    }

    /// Every slider with its field: the one with the same name that is nearest to it.
    private func rows(_ host: NSView) -> [Row] {
        let fields = fields(host)
        return nodes(host).filter { role($0) == "AXSlider" }.compactMap { slider in
            let name = label(slider)
            func middle(_ object: NSObject) -> CGFloat {
                ((object.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue ?? .zero).midY
            }
            let y = middle(slider)
            let field = fields.filter {
                let title = $0.accessibilityLabel() ?? ""
                return title == name || title.hasPrefix(name + " (")
            }.min { abs(middle($0) - y) < abs(middle($1) - y) }
            // The opacity of an image has a text instead of a field, tested separately.
            if field == nil, name == EditorText.imageOpacity.text {
                return nil
            }
            return Row(slider: slider, field: field, label: name)
        }
    }

    /// The word for the unit in the name of a field, written out independently of the app.
    private func unit(_ field: NSTextField) -> String {
        let title = field.accessibilityLabel() ?? ""
        guard title.hasSuffix(")"), let start = title.lastIndex(of: "(") else { return "" }
        let content = title[title.index(after: start)...].dropLast()
        let german = Localization.bundle.preferredLocalizations.first == "de"
        for (symbol, words) in [
            ("px/s²", ("Pixel pro Quadratsekunde", "pixels per second squared")),
            ("px/s", ("Pixel pro Sekunde", "pixels per second")), ("px", ("Pixel", "pixels")),
            ("Hz", ("Hertz", "hertz")), ("%", ("Prozent", "percent")),
            ("°", ("Grad", "degrees")), ("s", ("Sekunden", "seconds")),
        ]
        where content == symbol || content.hasSuffix(" " + symbol)
            || (symbol == "°" && (content.hasPrefix("°,") || content.hasSuffix("°")))
        {
            guard field.stringValue == "1" else { return german ? words.0 : words.1 }
            return german
                ? words.0.replacingOccurrences(of: "Sekunden", with: "Sekunde")
                : words.1.replacingOccurrences(of: "pixels", with: "pixel")
                    .replacingOccurrences(of: "degrees", with: "degree")
                    .replacingOccurrences(of: "seconds", with: "second")
        }
        return ""
    }

    /// What is wrong with the value of a slider, or nil.
    private func problem(_ row: Row) -> String? {
        guard let field = row.field else { return "\(row.label): no number field" }
        guard let spoken = spoken(row.slider) else { return "\(row.label): no value" }
        let unit = unit(field)
        let shown = field.stringValue
        let expected = unit.isEmpty ? shown : shown + " " + unit
        return spoken == expected ? nil : "\(row.label): \(spoken) instead of \(expected)"
    }

    /// Waits for the inspector to follow the model, then reports what is still wrong.
    private func check(
        _ host: NSView, _ stage: String, _ find: () -> [Row], line: UInt = #line
    ) async throws {
        var problems: [String] = []
        for _ in 0..<60 {
            problems = find().compactMap(problem)
            if problems.isEmpty { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("\(stage): " + problems.joined(separator: "; "), line: line)
    }

    /// Types numbers into the field of every slider, steps the slider, undoes and redoes.
    private func exercise(
        _ name: String, _ document: WSSEditorDocument, minimum: Int, line: UInt = #line
    ) async throws {
        await document.waitForPreview()
        document.undoManager.removeAllActions()
        let host = try await show(Inspector(document: document))
        defer { host.window?.close() }
        let first = rows(host)
        XCTAssertGreaterThanOrEqual(first.count, minimum, name, line: line)
        try await check(host, name, { rows(host) }, line: line)
        for index in first.indices {
            let all = rows(host)
            guard all.count == first.count, all[index].label == first[index].label else {
                return XCTFail("\(name): other sliders after undo", line: line)
            }
            let row = all[index]
            let field = try XCTUnwrap(row.field, "\(name) \(row.label)", line: line)
            seen.insert(
                "\(name): \(row.label) [\(field.stringValue)] \(spoken(row.slider) ?? "")")
            let coordinator = try XCTUnwrap(
                field.delegate as? WSSParameterTextField.Coordinator)
            let range = coordinator.parent.range
            let lower = range.lowerBound > 0 && range.lowerBound < 0.001 ? 0.01 : range.lowerBound
            let whole = coordinator.parent.maximumFractionDigits == 0
            let between = lower + (range.upperBound - lower) * 0.3719
            for value in [lower, range.upperBound, whole ? between.rounded() : between] {
                let entry = Double(value).formatted(
                    .number.grouping(.never).precision(.fractionLength(0...3)))
                field.stringValue = entry
                // Limits between two numbers can refuse one; the field then shows the old one.
                if !coordinator.accept(field) { coordinator.discardDraft(in: field) }
                try await check(
                    host, "\(name) \(row.label) typed \(entry)", { [row] }, line: line)
            }
            for up in [true, true, true, false, false] {
                let key = up ? "accessibilityPerformIncrement" : "accessibilityPerformDecrement"
                _ = row.slider.perform(NSSelectorFromString(key))
                await Task.yield()
                try await check(host, "\(name) \(row.label) step \(up)", { [row] }, line: line)
            }
            try await check(host, "\(name) \(row.label) changed", { rows(host) }, line: line)
            while document.undoManager.canUndo { document.undoManager.undo() }
            try await check(host, "\(name) \(row.label) undone", { rows(host) }, line: line)
            while document.undoManager.canRedo { document.undoManager.redo() }
            try await check(host, "\(name) \(row.label) redone", { rows(host) }, line: line)
            // The button of this number: beside its field, not that of another setting.
            func middle(_ object: NSObject) -> CGFloat {
                ((object.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue ?? .zero).midY
            }
            let reset = nodes(host).first {
                role($0) == "AXButton"
                    && (read($0, "accessibilityIdentifier") as? String ?? "").contains("reset.")
                    && abs(middle($0) - middle(field)) < 8
            }
            if let reset {
                _ = reset.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
                try await check(host, "\(name) \(row.label) reset", { rows(host) }, line: line)
                resets += 1
            }
            while document.undoManager.canUndo { document.undoManager.undo() }
            // A reset can hide other sliders, which Undo brings back: wait until they are drawn.
            for _ in 0..<60 where rows(host).count != first.count {
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertEqual(
                rows(host).map(\.label), first.map(\.label), "\(name) \(row.label) end",
                line: line)
            try await check(host, "\(name) \(row.label) end", { rows(host) }, line: line)
        }
        if let reset = nodes(host).first(where: {
            role($0) == "AXButton"
                && [label($0), read($0, "accessibilityTitle") as? String ?? ""].contains(
                    WSSEffectReset.title)
        }) {
            _ = reset.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
            try await check(host, "\(name) all reset", { rows(host) }, line: line)
        }
    }
    private var seen: Set<String> = []
    private var resets = 0

    private func run(_ body: (WSSEditorDocument) async throws -> Void) async throws {
        let document = WSSEditorDocument(
            project: try await WSSEditorProjectLoader().load(lab.native()))
        defer { document.close() }
        try await body(document)
        for line in seen.sorted() { print("SLIDER", line) }
    }

    private func add(_ kind: WSSLayerAddition, to document: WSSEditorDocument) throws -> WSSLayerID
    {
        try document.addLayerFromMenu(kind)
        return try XCTUnwrap(document.selection?.layer)
    }

    // MARK: Layers

    func testImageEffects() async throws {
        for effect in WSSAddableEffect.allCases {
            try await run { document in
                document.select(.layer(document.identity.layers[0].id))
                try document.addEffect(effect)
                document.select(.layer(document.identity.layers[0].id))
                try await exercise(
                    effect.rawValue, document, minimum: [.ripple: 8, .clouds: 6, .flow: 3][effect]!)
            }
        }
    }

    func testTrailRainAndFog() async throws {
        try await run { document in
            _ = try add(.trail, to: document)
            try await exercise("trail", document, minimum: 4)
            _ = try add(.rain, to: document)
            try await exercise("rain", document, minimum: 9)
            try document.addFog()
            try await exercise("fog", document, minimum: 1)
        }
    }

    /// These inspectors work with number fields only. A slider added later needs a test here.
    func testLayersWithoutSliders() async throws {
        try await run { document in
            for kind in [WSSLayerAddition.starfield, .storm, .slime, .slimePuddle] {
                _ = try add(kind, to: document)
                try await exercise("\(kind)", document, minimum: 0)
            }
            XCTAssertEqual(seen, [])
        }
    }

    private func decorate(_ document: WSSEditorDocument, _ id: WSSLayerID) async throws {
        try await document.importMusicNotesImage(
            WSSNoteTexture.marble.url(in: Localization.bundle), as: .surface, layer: id,
            texture: .marble)
        try document.setMusicNotesReliefEnabled(true, layer: id)
        try document.changeMusicNotesRelief(id, name: "Extras") {
            $0.shadow = .init()
            $0.shadow?.enabled = true
            $0.outline = .init()
            $0.outline?.enabled = true
            $0.pattern = .init(.weave)
            $0.pattern?.enabled = true
        }
    }

    private func addPicture(_ document: WSSEditorDocument, _ id: WSSLayerID) async throws {
        try document.changeMusicNotesRelief(id, name: "Pattern") { $0.pattern?.choose(.custom) }
        try await document.importMusicNotesImage(
            WSSNoteTexture.grid.url(in: Localization.bundle), as: .pattern, layer: id,
            texture: .grid)
    }

    func testMusicNotes() async throws {
        try await run { document in
            let id = try add(.musicNotes, to: document)
            try document.changeMusicNotesStaff(id, name: "Staff") { $0.enabled = true }
            try document.changeMusicNotesPlacement(id, name: "Gradient") { $0.gradient = .init() }
            try await decorate(document, id)
            try await exercise("notes", document, minimum: 24)
            XCTAssertGreaterThan(resets, 10)
        }
    }

    func testMusicNotesWithOwnPattern() async throws {
        try await run { document in
            let id = try add(.musicNotes, to: document)
            try await decorate(document, id)
            try await addPicture(document, id)
            try await exercise("notes picture", document, minimum: 21)
        }
    }

    private func text(_ arrangement: WSSTextLayer.Arrangement, minimum: Int) async throws {
        try await run { document in
            let id = try add(.text, to: document)
            try document.setTextArrangement(arrangement, id)
            try await decorate(document, id)
            try document.changeText(id, name: "All") {
                $0.gradient = .init()
                $0.gradient?.enabled = true
                $0.relief?.width = 0.05
                if arrangement != .path {
                    $0.motion.hover = .hovering
                    $0.motion.rocking = .rocking
                }
            }
            try await exercise("text \(arrangement)", document, minimum: minimum)
        }
    }
    func testTextBlock() async throws { try await text(.block, minimum: 20) }
    func testTextCopies() async throws { try await text(.copies, minimum: 20) }
    func testTextCharacters() async throws { try await text(.characters, minimum: 20) }
    func testTextPath() async throws { try await text(.path, minimum: 18) }

    func testBubbles() async throws {
        try await run { document in
            let id = try add(.bubbles, to: document)
            try document.changeBubbles(id, name: "All") {
                $0.source = .line
                $0.film = .palette
                $0.darkRing = 0.5
                $0.refraction = .scene
                $0.end = .tearDroplets
                $0.popShare = 0.5
            }
            try await exercise("bubbles", document, minimum: 44)
        }
    }

    func testParticlesInTheScene() async throws {
        try await run { document in
            let id = try add(.particles, to: document)
            try document.changeParticles(id, name: "Directed") {
                $0.appearance.shape = .mixed
                $0.setMovement(.directed)
            }
            try await exercise("particles directed", document, minimum: 15)
            try document.changeParticles(id, name: "Drift") {
                $0.source = .point(center: SIMD2(100, 100), radius: 24)
                $0.setMovement(.drift)
            }
            try await exercise("particles drift", document, minimum: 15)
        }
    }

    func testParticlesOnAPath() async throws {
        try await run { document in
            let id = try add(.particles, to: document)
            let canvas = document.state.workingModel.canvas
            try document.changeParticles(id, name: "Path") {
                $0.appearance.shape = .mixed
                try? $0.changeSource(to: .openPath, canvas: canvas)
                $0.setMovement(.path)
                $0.bandWidth = 20
                $0.motion.crossEnabled = true
                $0.lightBand = .init()
                $0.lightBand?.enabled = true
                $0.lightBand?.glow = 0.5
                $0.lightBand?.structure = .init()
                $0.lightBand?.structure?.enabled = true
            }
            try await exercise("particles path", document, minimum: 23)
        }
    }

    func testImageOpacity() async throws {
        try await run { document in
            document.select(.layer(document.identity.layers[0].id))
            let host = try await show(Inspector(document: document))
            defer { host.window?.close() }
            for opacity: Float in [0, 0.07, 0.75, 1] {
                try document.setImage(
                    .opacity, value: opacity, layer: XCTUnwrap(document.selection?.layer))
                try await settle(host)
                let slider = try XCTUnwrap(nodes(host).first { role($0) == "AXSlider" })
                XCTAssertEqual(
                    spoken(slider),
                    Double(opacity).formatted(.percent.precision(.fractionLength(0))))
            }
        }
    }

    // MARK: Brush tools

    private struct Tools: View {
        let document: WSSEditorDocument
        var body: some View {
            VStack(alignment: .leading) {
                WSSMaskCanvasTools(document: document)
                WSSDirectionBrushTools(document: document)
            }
        }
    }

    private func brush(_ document: WSSEditorDocument, _ host: NSView, _ titles: [String]) throws
        -> [String?]
    {
        try titles.map { title in
            let slider = nodes(host).first { role($0) == "AXSlider" && label($0) == title }
            return spoken(try XCTUnwrap(slider, title))
        }
    }

    func testMaskBrush() async throws {
        let fixture = WSSMaskManagementTests()
        try await fixture.setUp()
        let session = fixture.doc.maskCanvas
        let host = try await show(Tools(document: fixture.doc), width: 1000)
        let titles = [EditorText.maskDiameter.text, EditorText.maskOpacityAX.text]
        for (diameter, opacity) in [(1.0, 0.0), (2.5, 0.755), (4, 1)] {
            session.setDiameter(diameter)
            session.setOpacity(opacity)
            try await settle(host)
            XCTAssertEqual(
                try brush(fixture.doc, host, titles),
                [
                    WSSValueUnit.pixels.spoken(diameter, digits: 1),
                    WSSValueUnit.percent.spoken(opacity * 100, digits: 1),
                ])
        }
        host.window?.close()
        try await fixture.tearDown()
    }

    func testDirectionBrush() async throws {
        try await run { document in
            document.select(.layer(document.identity.layers[0].id))
            try document.addEffect(.flow)
            await document.waitForPreview()
            let session = document.directionCanvas
            await session.waitForLoad()
            let host = try await show(Tools(document: document), width: 1000)
            defer { host.window?.close() }
            XCTAssertTrue(session.brushEnabled)
            let titles = [EditorText.directionDiameter.text, EditorText.vectorMagnitude.text]
            for (diameter, strength) in [(1.0, Float(0)), (12.5, 0.5), (30, 1)] {
                session.setDiameter(diameter)
                session.setMagnitude(strength)
                try await settle(host)
                XCTAssertEqual(
                    try brush(document, host, titles),
                    [
                        WSSValueUnit.pixels.spoken(session.diameter, digits: 1),
                        WSSValueUnit.percent.spoken(Double(strength) * 100, digits: 0),
                    ])
            }
        }
    }

    // MARK: Words and numbers

    func testNumbersAndUnitsInBothLanguages() {
        let german = Locale(identifier: "de_DE")
        let english = Locale(identifier: "en_US")
        for (unit, value, digits, de, en) in [
            (WSSValueUnit.none, 250.0, 0, "250", "250"), (.none, 1024, 0, "1024", "1024"),
            (.none, 2.5, 3, "2,5", "2.5"), (.degrees, 45, 3, "45 Grad", "45 degrees"),
            (.degrees, -12.25, 3, "-12,25 Grad", "-12.25 degrees"),
            (.percent, 75, 3, "75 Prozent", "75 percent"),
            (.pixels, 430, 3, "430 Pixel", "430 pixels"), (.pixels, 1, 3, "1 Pixel", "1 pixel"),
            (.speed, 0.004, 3, "0,004 Pixel pro Sekunde", "0.004 pixels per second"),
            (
                .acceleration, -40, 3, "-40 Pixel pro Quadratsekunde",
                "-40 pixels per second squared"
            ),
            (.frequency, 0.23, 3, "0,23 Hertz", "0.23 hertz"),
            (.seconds, 1, 2, "1 Sekunde", "1 second"),
            (.seconds, 1.5, 2, "1,5 Sekunden", "1.5 seconds"),
            (.none, Double(Float(0.1)), 3, "0,1", "0.1"),
            (.pixels, 40, 3, "40 Pixel", "40 pixels"),
        ] as [(WSSValueUnit, Double, Int, String, String)] {
            XCTAssertEqual(unit.spoken(value, digits: digits, locale: german, language: "de"), de)
            XCTAssertEqual(unit.spoken(value, digits: digits, locale: english, language: "en"), en)
        }
    }

    func testUnitsInTitles() {
        for (title, unit) in [
            ("Neigung (°)", WSSValueUnit.degrees), ("Direction (°, 0 = up)", .degrees),
            ("Auftrieb (px/s²)", .acceleration), ("Speed (px/s)", .speed), ("Radius (px)", .pixels),
            ("Lebensdauer (s)", .seconds), ("Frequenz (Hz)", .frequency),
            ("Deckkraft (%)", .percent),
            ("Farbvariation (0–1)", .none), ("Stärke", .none), ("(px) Stärke", .none), ("", .none),
        ] { XCTAssertEqual(WSSValueUnit(inTitle: title), unit, title) }
    }

    /// Units the shared number row gets as text must all have a word.
    func testEveryUnitOfTheSharedRowIsKnown() {
        let units =
            WSSTextParameter.allCases.map(\.unit)
            + WSSMusicNotesRelief.Parameter.allCases.map(\.unit)
            + WSSMusicNotesSurface.Parameter.allCases.map(\.unit)
        for unit in units { XCTAssertNotNil(WSSValueUnit(rawValue: unit), unit) }
    }
}
