import XCTest
import simd

@testable import Wupsy

/// The notice of a refused canvas gesture: whether valid steps of the gesture were
/// taken over, the reason, the path group and the technical details, in this order,
/// for linked and unlinked paths. Synthetic scenes only.
@MainActor final class WSSPathGestureNoticeMessageTests: XCTestCase {
    typealias Document = WSSSceneDocumentV1
    typealias Layer = WSSSceneDocumentV1.Layer
    typealias Path = WSSMusicNotesPath
    typealias Format = WSSPathLinkFormatTests

    let tools = WSSPathGroupToolTests()
    var scenes: WSSPathGroupChangeTests { tools.scenes }

    /// The open wave of the manual test scene, in a large frame.
    static let wave = Path(
        enabled: true, closed: false, direction: .forward,
        anchors: [
            .init(position: [0.05, 0.3], incoming: [0.05, 0.3], outgoing: [0.25, 0.95]),
            .init(position: [0.5, 0.5], incoming: [0.3, 0.05], outgoing: [0.7, 0.95]),
            .init(position: [0.95, 0.7], incoming: [0.75, 0.05], outgoing: [0.95, 0.7]),
        ])
    static let waveRegion = Document.Region(x: 240, y: 160, width: 800, height: 400)

    enum Group {
        case none
        case geometry
        case effect(String)
        case scene
    }

    struct Case {
        let name: String
        let layers: [Layer]
        let initiators: [Int]
        let handle: Path.Handle
        /// Deltas of the handle from the gesture's start, in path units.
        let deltas: [SIMD2<Double>]
        let refused: (Error) -> Bool
        let group: Group
        /// The reason text the message must contain, in a language.
        let reason: (Error, String) -> String
        let detail: Bool
    }

    // MARK: Helpers

    static func text(_ key: String, _ language: String) -> String {
        Localization.string(key: "editor.path.gesture." + key, language: language)
    }

    static func groupText(_ key: String, _ language: String) -> String {
        Localization.string(key: "editor.path.group." + key, language: language)
    }

    static func detailMarker(_ language: String) -> String {
        language == "de" ? "\n\nTechnische Details: " : "\n\nTechnical details: "
    }

    static func geometryReason(_ error: Error, _ language: String) -> String {
        let underlying = (error as? WSSPathGroupRefusal)?.rejection.underlying ?? error
        guard case WSSSceneError.invalid(let detail) = underlying,
            let reason = WSSPathRejection.reason(ofDetail: detail)
        else { return "missing path reason" }
        return WSSPathRejection(reason: reason, context: .gesture, detail: "")
            .localized(language: language)
    }

    static func underlyingReason(_ error: Error, _ language: String) -> String {
        let underlying = (error as? WSSPathGroupRefusal)?.rejection.underlying ?? error
        return EditorErrorPresentation.parts(underlying, language: language).explanation
    }

    static func isPathReason(_ reason: WSSPathRejection.Reason) -> (Error) -> Bool {
        {
            if let refusal = $0 as? WSSPathGroupRefusal {
                return refusal.rejection.cause == .geometry(reason)
            }
            guard case WSSSceneError.invalid(let detail) = $0 else { return false }
            return WSSPathRejection.reason(ofDetail: detail) == reason
        }
    }

    static func isGroupCause(_ cause: WSSPathGeometryRejection.Cause) -> (Error) -> Bool {
        { ($0 as? WSSPathGroupRefusal)?.rejection.cause == cause }
    }

    /// A valid step and a refused end for the handle, found with the editor's own
    /// draft validation.
    func steps(
        _ editor: WSSEditorDocument, _ id: WSSLayerID, _ test: Case
    ) throws -> (valid: SIMD2<Double>, refused: SIMD2<Double>, error: Error) {
        let start = try XCTUnwrap(editor.pathLayer(id)?.path)
        var valid: SIMD2<Double>?
        var refused: (SIMD2<Double>, Error)?
        for delta in test.deltas {
            let draft = start.moving(test.handle, by: delta)
            guard draft != start else { continue }
            if let error = editor.pathDraftError(draft, layer: id) {
                if refused == nil, test.refused(error) { refused = (delta, error) }
            } else if valid == nil {
                valid = delta
            }
        }
        let (bad, error) = try XCTUnwrap(refused, "\(test.name): no refused end")
        return (try XCTUnwrap(valid, "\(test.name): no valid step"), bad, error)
    }

    /// Checks the parts of a notice and their order.
    func assertStructure(
        _ message: String, _ language: String, adopted: Bool, reason: String, group: Group,
        detail: Bool, _ name: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let outcome =
            Self.text("refused", language) + " "
            + Self.text(adopted ? "partial" : "unchanged", language)
        XCTAssertTrue(
            message.hasPrefix(outcome + "\n"), "\(name) \(language): \(message)",
            file: file, line: line)
        XCTAssertEqual(
            message.contains("⌘Z"), adopted, "\(name) \(language)", file: file, line: line)
        XCTAssertFalse(message.contains("editor.path"), message, file: file, line: line)
        var parts = [outcome, reason]
        switch group {
        case .none:
            XCTAssertFalse(
                message.contains(Self.groupText("shared", language)), message,
                file: file, line: line)
        case .geometry:
            parts.append(Self.groupText("shared", language))
        case .effect(let layer):
            parts.append(
                String(format: Self.text("member", language), layer))
            parts.append(Self.groupText("shared", language))
        case .scene:
            parts += [Self.text("scene", language), Self.groupText("shared", language)]
        }
        if detail { parts.append(Self.detailMarker(language)) }
        XCTAssertEqual(
            message.contains(Self.detailMarker(language)), detail,
            "\(name) \(language): \(message)", file: file, line: line)
        var position = message.startIndex
        for part in parts {
            guard let range = message.range(of: part, range: position..<message.endIndex) else {
                XCTFail(
                    "\(name) \(language): “\(part)” missing or out of order in “\(message)”",
                    file: file, line: line)
                return
            }
            position = range.upperBound
        }
        if detail {
            // The technical details are the last section.
            XCTAssertFalse(
                message[position...].contains("\n"), "\(name) \(language)", file: file, line: line)
        }
    }

    /// A gesture through the canvas entry points: `deltas` in turn, each valid one
    /// installed before the next, the last one refused.
    func drag(
        _ editor: WSSEditorDocument, _ id: WSSLayerID, _ handle: Path.Handle,
        _ deltas: [SIMD2<Double>]
    ) async throws {
        XCTAssertTrue(editor.beginMusicNotesPathGesture(handle))
        for delta in deltas.dropLast() {
            editor.dragMusicNotesPath(by: delta)
            try await tools.settle(editor) {
                editor.pathLayer(id)?.path == editor.musicNotesPathGesture?.draft
            }
        }
        editor.dragMusicNotesPath(by: deltas.last!)
        try await Task.sleep(for: .milliseconds(150))
        try await tools.settle(editor) { true }
        XCTAssertTrue(editor.finishMusicNotesPathGesture())
    }

    /// A partly taken over and a wholly refused gesture of every initiator.
    func check(_ test: Case) async throws {
        for initiator in test.initiators {
            try await scenes.withDocument(try scenes.scene(test.layers)) { editor in
                let ids = editor.identity.layers.map(\.id)
                let id = ids[initiator]
                editor.select(.layer(id))
                editor.beginMusicNotesPathEditing(id)
                XCTAssertEqual(editor.musicNotesPathEditLayer, id)
                let original = editor.state.workingModel
                let (valid, refused, _) = try steps(editor, id, test)
                let name = "\(test.name) #\(initiator)"

                // Partly taken over: the last valid step stays, one Undo step.
                try await drag(editor, id, test.handle, [valid, refused])
                let kept = editor.state.workingModel
                XCTAssertNotEqual(kept, original, name)
                let start = try XCTUnwrap(original.layers[initiator].content.storedPath)
                XCTAssertEqual(
                    editor.pathLayer(id)?.path, start.moving(test.handle, by: valid), name)
                var notice = try XCTUnwrap(editor.visiblePathGestureNotice, name)
                var error = try XCTUnwrap(
                    editor.pathDraftError(start.moving(test.handle, by: refused), layer: id))
                XCTAssertEqual(
                    notice.message,
                    editor.pathGestureNoticeMessage(for: error, layer: id, adopted: true), name)
                for language in ["de", "en"] {
                    assertStructure(
                        editor.pathGestureNoticeMessage(
                            for: error, layer: id, adopted: true, language: language),
                        language, adopted: true, reason: test.reason(error, language),
                        group: test.group, detail: test.detail, name)
                }
                XCTAssertEqual(tools.undoSteps(editor), 1, name)
                editor.undoManager.undo()
                XCTAssertEqual(editor.state.workingModel, original, name)
                XCTAssertNil(editor.visiblePathGestureNotice, name)
                editor.undoManager.redo()
                XCTAssertEqual(editor.state.workingModel, kept, name)
                editor.undoManager.undo()

                // Wholly refused: nothing taken over, no Undo step, no Undo advice.
                try await drag(editor, id, test.handle, [refused])
                XCTAssertEqual(editor.state.workingModel, original, name)
                XCTAssertFalse(editor.undoManager.canUndo, name)
                notice = try XCTUnwrap(editor.visiblePathGestureNotice, name)
                error = try XCTUnwrap(
                    editor.pathDraftError(start.moving(test.handle, by: refused), layer: id))
                XCTAssertEqual(
                    notice.message,
                    editor.pathGestureNoticeMessage(for: error, layer: id, adopted: false), name)
                for language in ["de", "en"] {
                    assertStructure(
                        editor.pathGestureNoticeMessage(
                            for: error, layer: id, adopted: false, language: language),
                        language, adopted: false, reason: test.reason(error, language),
                        group: test.group, detail: test.detail, name)
                }
                XCTAssertTrue(editor.undoManager.canRedo, "Redo of the earlier gesture stays")
            }
        }
    }

    /// Anchor 1 of a path towards anchor 0, in fine steps.
    static func towardsFirst(_ path: Path, from: Double = 0.4, step: Double = 0.0005)
        -> [SIMD2<Double>]
    {
        let delta = path.anchors[0].position - path.anchors[1].position
        return stride(from: from, through: 1, by: step).map { delta * $0 }
    }

    // MARK: Geometry

    func testTooCloseOnLinkedAndUnlinkedPaths() async throws {
        let id = UUID()
        let onto = Format.open.anchors[0].position - Format.open.anchors[1].position
        for (name, layers, initiators, group) in [
            (
                "linked", [tools.linked(Format.notes(), id), tools.linked(Format.particles(), id)],
                [0, 1], Group.geometry
            ),
            ("unlinked notes", [Format.notes()], [0], Group.none),
            ("unlinked particles", [Format.particles()], [0], Group.none),
        ] {
            try await check(
                .init(
                    name: "too close \(name)", layers: layers, initiators: initiators,
                    handle: .anchor(1), deltas: [onto * 0.5, onto],
                    refused: Self.isPathReason(.tooClose), group: group,
                    reason: Self.geometryReason, detail: true))
        }
    }

    func testSamplingBudgetOnLinkedAndUnlinkedPaths() async throws {
        let id = UUID()
        let notes = Format.notes(Self.wave, region: Self.waveRegion)
        let particles = Format.particles(Self.wave, region: Self.waveRegion)
        for (name, layers, initiators, group) in [
            (
                "linked", [tools.linked(notes, id), tools.linked(particles, id)], [0, 1],
                Group.geometry
            ),
            ("unlinked notes", [notes], [0], Group.none),
            ("unlinked particles", [particles], [0], Group.none),
        ] {
            try await check(
                .init(
                    name: "sampling \(name)", layers: layers, initiators: initiators,
                    handle: .anchor(1), deltas: Self.towardsFirst(Self.wave),
                    refused: Self.isPathReason(.sampling), group: group,
                    reason: Self.geometryReason, detail: true))
        }
    }

    // MARK: Effects and the scene

    func testSlimeIntervalConflictNamesTheLayer() async throws {
        let id = UUID()
        let (slime, interval) = try scenes.tightSlime(width: Format.region.width)
        let region = try XCTUnwrap(slime.content.linkableGeometry?.region)
        var tight = slime
        tight.name = "Rinnsal"
        let layers = [
            tools.linked(Format.notes(region: region), id),
            tools.linked(Format.particles(region: region), id), tools.linked(tight, id),
        ]
        try await check(
            .init(
                name: "slime interval", layers: layers, initiators: [0, 1],
                handle: .anchor(1), deltas: tools.shapes().map(\.delta),
                refused: Self.isGroupCause(.effect), group: .effect("Rinnsal"),
                reason: Self.underlyingReason, detail: false))
        // The interval is never adjusted.
        guard case .slime(let kept) = layers[2].content else { return XCTFail() }
        XCTAssertEqual(kept.configuration.dropInterval, interval)
    }

    func testSharedSlimeBudgetIsExplainedAsSharedCause() async throws {
        func capacity(_ path: Path, width: Float) throws -> Int? {
            let (layer, _) = try scenes.tightSlime(width: width, interval: 2)
            guard case .slime(var slime) = layer.content else { return nil }
            slime.path = path
            return try? slime.flowCapacity()
        }
        var found: Float?
        search: for width in stride(from: Float(100), through: 4000, by: 10)
        where try capacity(Format.open, width: width) == 6 {
            for shape in tools.shapes() where try capacity(shape.path, width: width) == 7 {
                found = width
                break search
            }
        }
        let width = try XCTUnwrap(found)
        let id = UUID()
        let layers = try (0..<5).map { _ in
            tools.linked(try scenes.tightSlime(width: width, interval: 2).0, id)
        }
        try await check(
            .init(
                name: "scene budget", layers: layers, initiators: [1],
                handle: .anchor(1), deltas: tools.shapes().map(\.delta),
                refused: Self.isGroupCause(.scene), group: .scene,
                reason: Self.underlyingReason, detail: false))
    }

    // MARK: Texts

    func testNewTextsExistInBothLanguages() {
        for key in ["refused", "partial", "unchanged", "member", "scene"] {
            let german = Self.text(key, "de")
            let english = Self.text(key, "en")
            XCTAssertFalse(german.hasPrefix("editor.path"), key)
            XCTAssertFalse(english.hasPrefix("editor.path"), key)
            XCTAssertNotEqual(german, english, key)
        }
        XCTAssertEqual(Self.text("refused", "de"), "Die gewünschte Endposition wurde abgelehnt.")
        XCTAssertTrue(Self.text("partial", "de").contains("⌘Z"))
        XCTAssertTrue(Self.text("partial", "en").contains("⌘Z"))
        XCTAssertFalse(Self.text("unchanged", "de").contains("⌘Z"))
        // The reasons of a gesture no longer state the outcome themselves.
        for reason in WSSPathRejection.Reason.allCases {
            for language in ["de", "en"] {
                let value = WSSPathRejection(reason: reason, context: .gesture, detail: "")
                    .localized(language: language)
                for outcome in [
                    "letzten gültigen Form", "last valid shape", "unverändert",
                    "unchanged",
                ] {
                    XCTAssertFalse(value.contains(outcome), "\(reason) \(language)")
                }
            }
        }
    }

    /// Changes outside gestures keep their message, now with the shared shape sentence
    /// before the technical details.
    func testGroupRefusalsPutTheDetailsLast() {
        let underlying = WSSSceneError.invalid("musicNotes path anchors too close")
        let refusal = WSSPathGroupRefusal(
            rejection: .init(
                cause: .geometry(.tooClose), layers: [], members: [0, 1], underlying: underlying),
            context: .change, names: [])
        for language in ["de", "en"] {
            let message = refusal.localized(language: language)
            let shared = try? XCTUnwrap(
                message.range(of: Self.groupText("shared", language))?.lowerBound)
            let details = try? XCTUnwrap(
                message.range(of: Self.detailMarker(language))?.lowerBound)
            XCTAssertNotNil(shared, message)
            XCTAssertNotNil(details, message)
            if let shared, let details { XCTAssertLessThan(shared, details, message) }
        }
    }
}
