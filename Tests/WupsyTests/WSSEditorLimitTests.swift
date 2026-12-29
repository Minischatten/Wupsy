import XCTest

@testable import Wupsy

// An editor action that would exceed a regular resource limit names the limit and
// leaves the document alone. Files beyond a limit stay invalid data.
@MainActor final class WSSEditorLimitTests: XCTestCase {
    private var fixtures: WSSEditorLivePreviewTests!
    /// One copy per test; documents of a test share it without saving.
    private var plain: WSSLoadedEditorProject?
    private var large: WSSLoadedEditorProject?

    override func setUp() async throws {
        fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
    }

    override func tearDown() async throws {
        plain = nil
        large = nil
        try await fixtures.tearDown()
    }

    /// Three image layers with image effects on a 1920 x 1080 canvas.
    private func document() async throws -> WSSEditorDocument {
        if plain == nil { plain = try await fixtures.project("WSS-Flow-Ripple-v1") }
        return WSSEditorDocument(project: try XCTUnwrap(plain))
    }

    private func selected(_ doc: WSSEditorDocument) throws -> WSSLayerID {
        try XCTUnwrap(doc.selection?.layer)
    }

    private func assertRejected(
        _ doc: WSSEditorDocument, _ limit: WSSEditorLimitError.Limit?,
        file: StaticString = #filePath, line: UInt = #line, _ action: () async throws -> Void
    ) async {
        let model = doc.state.workingModel
        let ids = doc.identity
        let selection = doc.selection
        let revision = doc.state.workingRevision
        let assets = Set(doc.state.sessionAssets.keys)
        let undo = (doc.undoManager.canUndo, doc.undoManager.undoActionName)
        do {
            try await action()
            XCTFail("Expected a limit", file: file, line: line)
        } catch {
            if let limit {
                XCTAssertEqual(
                    error as? WSSEditorLimitError, .init(limit: limit), "\(error)", file: file,
                    line: line)
            } else {
                // Rain keeps its own typed error.
                guard case WSSRainAuthoringError.capacity = error else {
                    return XCTFail("Unexpected error: \(error)", file: file, line: line)
                }
            }
            for language in ["en", "de"] {
                XCTAssertFalse(
                    EditorErrorPresentation.message(error, language: language).contains(
                        ImportText.wssInvalid.localized(language: language)), file: file, line: line
                )
            }
        }
        XCTAssertEqual(doc.state.workingModel, model, file: file, line: line)
        XCTAssertEqual(doc.identity, ids, file: file, line: line)
        XCTAssertEqual(doc.selection, selection, file: file, line: line)
        XCTAssertEqual(doc.state.workingRevision, revision, file: file, line: line)
        XCTAssertEqual(Set(doc.state.sessionAssets.keys), assets, file: file, line: line)
        XCTAssertEqual(doc.undoManager.canUndo, undo.0, file: file, line: line)
        XCTAssertEqual(doc.undoManager.undoActionName, undo.1, file: file, line: line)
        XCTAssertFalse(doc.undoManager.canRedo, file: file, line: line)
    }

    func testLayerLimitsOfStarfieldStormAndMusicNotes() async throws {
        let additions: [(WSSEditorLimitError.Limit, Int, (WSSEditorDocument) throws -> Void)] = [
            (.starfieldLayers, 8, { try $0.addStarfield() }),
            (.stormLayers, 8, { try $0.addStorm() }),
            (.musicNotesLayers, 16, { try $0.addMusicNotes() }),
        ]
        for (limit, count, add) in additions {
            let doc = try await document()
            defer { doc.close() }
            for _ in 0..<count { try add(doc) }
            // A hidden layer counts.
            try doc.toggleVisibility(try selected(doc))
            await assertRejected(doc, limit) { try add(doc) }
            await assertRejected(doc, limit) { try await doc.duplicateLayer(try selected(doc)) }
        }
    }

    func testTotalStarAndNoteCounts() async throws {
        let stars = try await document()
        defer { stars.close() }
        for _ in 0..<4 {
            try stars.addStarfield()
            try stars.setStarfield(.count, value: 16384, layer: try selected(stars))
        }
        await assertRejected(stars, .starfieldStars) { try stars.addStarfield() }
        await assertRejected(stars, .starfieldStars) {
            try await stars.duplicateLayer(try selected(stars))
        }
        try stars.setStarfield(.count, value: 100, layer: try selected(stars))
        try stars.addStarfield()
        await assertRejected(stars, .starfieldStars) {
            try stars.setStarfield(.count, value: 16384, layer: try selected(stars))
        }

        let notes = try await document()
        defer { notes.close() }
        for _ in 0..<4 {
            try notes.addMusicNotes()
            try notes.changeMusicNotes(try selected(notes), name: "Count") { $0.count = 128 }
        }
        await assertRejected(notes, .musicNotes) { try notes.addMusicNotes() }
        await assertRejected(notes, .musicNotes) {
            try await notes.duplicateLayer(try selected(notes))
        }
    }

    func testCursorTrailAndRainTotals() async throws {
        let trails = try await document()
        defer { trails.close() }
        // 32 particles per second and ten seconds: twelve trails fit into 4096.
        for _ in 0..<12 {
            try trails.addTrail()
            try trails.setTrailLifetime(10, layer: try selected(trails))
        }
        let last = try selected(trails)
        await assertRejected(trails, .trailParticles) { try await trails.duplicateLayer(last) }
        try trails.addTrail()
        await assertRejected(trails, .trailParticles) {
            try trails.setTrailLifetime(10, layer: try selected(trails))
        }
        // An invalid value is not reported as a limit.
        XCTAssertThrowsError(try trails.setTrailLifetime(11, layer: last)) {
            XCTAssertTrue($0 is WSSTrailAuthoringError)
        }

        let rain = try await document()
        defer { rain.close() }
        try rain.addRain()
        let first = try selected(rain)
        var rejected = false
        while !rejected, rain.identity.layers.count < 100 {
            do { try await rain.duplicateLayer(first) } catch { rejected = true }
        }
        XCTAssertTrue(rejected)
        await assertRejected(rain, nil) { try await rain.duplicateLayer(first) }
    }

    func testEffectPassesOfTheScene() async throws {
        let doc = try await document()
        defer { doc.close() }
        let image = doc.identity.layers[2].id
        doc.select(.layer(image))
        while doc.canAddEffect(.ripple) {
            try doc.addEffect(.ripple)
            doc.select(.layer(image))
        }
        var rejected = false
        while !rejected, doc.identity.layers.count < 20 {
            do { try await doc.duplicateLayer(image) } catch {
                rejected = true
                XCTAssertEqual(error as? WSSEditorLimitError, .init(limit: .effectPasses))
            }
            doc.select(.layer(image))
        }
        XCTAssertTrue(rejected)
        await assertRejected(doc, .effectPasses) { try await doc.duplicateLayer(image) }
    }

    /// A copy of the fixture whose canvas and images are as large as the scalar
    /// mask budget, so the second mask exceeds it.
    private func largeDocument() async throws -> WSSEditorDocument {
        if let large { return WSSEditorDocument(project: large) }
        let loaded = try await fixtures.project("WSS-Flow-Ripple-v1")
        let entry = loaded.handle.entry
        var scene = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: entry)) as? [String: Any])
        scene["canvas"] = ["width": 8192, "height": 4096]
        var layers = try XCTUnwrap(scene["layers"] as? [[String: Any]])
        // One plain image layer.
        var image = layers[0]
        var transform = try XCTUnwrap(image["transform"] as? [String: Any])
        transform["size"] = [8192, 4096]
        transform["center"] = [4096, 2048]
        image["transform"] = transform
        image["effects"] = [Any]()
        layers = [image]
        scene["layers"] = layers
        try JSONSerialization.data(withJSONObject: scene).write(to: entry)
        large = try await WSSEditorProjectLoader().load(loaded.handle.wallpaper)
        return WSSEditorDocument(project: try XCTUnwrap(large))
    }

    func testScalarMaskBudgetsOfFogCloudsAndRipple() async throws {
        let fog = try await largeDocument()
        defer { fog.close() }
        try fog.addFog()
        // A copy shares the mask and needs no further budget.
        try await fog.duplicateLayer(try selected(fog))
        await assertRejected(fog, .fogMasks) { try fog.addFog() }

        let clouds = try await largeDocument()
        defer { clouds.close() }
        let image = clouds.identity.layers[0].id
        try clouds.addEffect(.clouds)
        clouds.select(.layer(image))
        await assertRejected(clouds, .cloudsMasks) { try clouds.addEffect(.clouds) }

        let ripple = try await largeDocument()
        defer { ripple.close() }
        let owner = ripple.identity.layers[0].id
        try ripple.addEffect(.ripple)
        try await ripple.manageMask(.create)
        ripple.select(.layer(owner))
        try ripple.addEffect(.ripple)
        await assertRejected(ripple, .rippleMasks) { try await ripple.manageMask(.create) }
    }

    func testMessagesNameTheEffectTheLimitAndARemedyInBothLanguages() {
        let expected: [WSSEditorLimitError.Limit: (String, String, String, String)] = [
            .effectPasses: ("256", "256", "image effects", "Bildeffekte"),
            .starfieldLayers: ("8", "8", "Starfield", "Sternenfeld"),
            .starfieldStars: ("65,536", "65.536", "Starfield", "Sternenfeld"),
            .stormLayers: ("8", "8", "Storm", "Gewitter"),
            .musicNotesLayers: ("16", "16", "Music Notes", "Musiknoten"),
            .musicNotes: ("512", "512", "Music Notes", "Musiknoten"),
            .trailParticles: ("4,096", "4.096", "Cursor Trail", "Maustrail"),
            .rippleMasks: ("32 MiB", "32 MiB", "Ripple", "Wellen"),
            .cloudsMasks: ("32 MiB", "32 MiB", "Clouds", "Wolken"),
            .rainMasks: ("32 MiB", "32 MiB", "Rain", "Regen"),
            .fogMasks: ("32 MiB", "32 MiB", "Fog", "Nebel"),
            .bubblesLayers: ("8", "8", "Bubbles", "Blasen"),
            .bubblesSlots: ("512", "512", "Bubbles", "Blasen"),
            .particleLayers: ("8", "8", "particle", "Partikel"),
            .particleCount: ("4,096", "4.096", "particle", "Partikel"),
            .particleArea: ("24,000,000", "24.000.000", "particle", "Partikel"),
            .textLayers: ("16", "16", "text layer", "Schriftebene"),
            .textCharacters: ("4,096", "4.096", "text layer", "Schriftebene"),
            .textFields: ("128 MiB", "128 MiB", "text layer", "Schriftebene"),
        ]
        XCTAssertEqual(Set(expected.keys), Set(WSSEditorLimitError.Limit.allCases))
        for (limit, (english, german, englishName, germanName)) in expected {
            let error = WSSEditorLimitError(limit: limit)
            for (language, number, name, remedy) in [
                ("en", english, englishName, ["first", "then try again"]),
                ("de", german, germanName, ["zuerst", "erneut"]),
            ] {
                let message = error.localized(language: language)
                XCTAssertTrue(message.contains(number), message)
                XCTAssertTrue(message.contains(name), message)
                XCTAssertTrue(remedy.contains { message.contains($0) }, message)
                // Technical details stay available below the explanation.
                let shown = EditorErrorPresentation.message(error, language: language)
                XCTAssertTrue(shown.hasPrefix(message))
                XCTAssertTrue(shown.hasSuffix(error.technicalDetail))
            }
        }
        for language in ["en", "de"] {
            XCTAssertTrue(
                EditorErrorPresentation.message(
                    WSSRainAuthoringError.capacity, language: language
                ).contains("8192"))
        }
    }

    func testInvalidDataIsNotReportedAsALimit() async throws {
        let doc = try await document()
        defer { doc.close() }
        XCTAssertNil(doc.state.workingModel.exceededEditorLimit)
        XCTAssertThrowsError(
            try doc.state.workingModel.explainingLimits {
                throw WSSSceneError.invalid("image layer")
            }
        ) { XCTAssertEqual($0 as? WSSSceneError, .invalid("image layer")) }

        let loaded = try await fixtures.project("WSS-Starfield-v1")
        let entry = loaded.handle.entry
        var scene = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: entry)) as? [String: Any])
        var layers = try XCTUnwrap(scene["layers"] as? [[String: Any]])
        let star = try XCTUnwrap(layers.first { $0["type"] as? String == "starfield" })
        layers += Array(repeating: star, count: 8)
        scene["layers"] = layers
        try JSONSerialization.data(withJSONObject: scene).write(to: entry)
        do {
            _ = try await WSSEditorProjectLoader().load(loaded.handle.wallpaper)
            XCTFail("Expected invalid data")
        } catch {
            for language in ["en", "de"] {
                XCTAssertEqual(
                    WSSFailurePresentation(error, language: language)?.explanation,
                    ImportText.wssInvalid.localized(language: language), "\(error)")
            }
        }
    }
}
