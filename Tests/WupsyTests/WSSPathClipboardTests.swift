import AppKit
import XCTest
import simd

@testable import Wupsy

/// Copying and pasting path shapes. Every test uses its own named pasteboard; the
/// clipboard of the user is never read or written.
@MainActor final class WSSPathClipboardTests: XCTestCase {
    private typealias Region = WSSSceneDocumentV1.Region
    private var fixtures: WSSEditorLivePreviewTests!
    private var doc: WSSEditorDocument!
    private var others: [WSSEditorDocument] = []
    private var pasteboard: NSPasteboard!
    private var generalChanges = 0

    override func setUp() async throws {
        generalChanges = NSPasteboard.general.changeCount
        pasteboard = NSPasteboard.withUniqueName()
        fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
        doc = try await open("WSS-Slime-Surface-Flow-Depth-v1")
    }

    override func tearDown() async throws {
        for document in [doc!] + others {
            document.close()
            await document.waitForDraftCleanup()
        }
        others = []
        pasteboard.releaseGlobally()
        try await fixtures.tearDown()
        XCTAssertEqual(NSPasteboard.general.changeCount, generalChanges)
    }

    private func open(_ name: String) async throws -> WSSEditorDocument {
        let loaded = try await fixtures.project(name)
        let storage = fixtures.helper.root.appendingPathComponent(name + ".library.json")
        try JSONEncoder().encode([loaded.handle.wallpaper]).write(to: storage)
        let store = ManagedWallpaperStore(storage: storage)
        let document = WSSEditorDocument(
            project: loaded,
            save: { snapshot in
                let candidate = try await WSSManifestSaveValidator().prepare(
                    snapshot, handle: loaded.handle)
                return try await store.commitWSSManifest(candidate)
            })
        document.pathPasteboard = pasteboard
        return document
    }

    /// A lopsided curve that crosses itself, with a hard corner.
    private static let anchors: [WSSMusicNotesPath.Anchor] = [
        .init(position: [0.05, 0.2], incoming: [0.05, 0.2], outgoing: [0.4, 0.25]),
        .init(position: [0.7, 0.8], incoming: [0.65, 0.5], outgoing: [0.75, 0.98]),
        .init(position: [0.35, 0.75], incoming: [0.4, 0.98], outgoing: [0.35, 0.75]),
        .init(position: [0.9, 0.15], incoming: [0.9, 0.15], outgoing: [0.9, 0.15]),
    ]
    private static let wide = Region(x: 390, y: 260, width: 500, height: 200)
    private static let tall = Region(x: 100, y: 40, width: 240, height: 600)

    private func notes(
        in document: WSSEditorDocument? = nil, closed: Bool = false,
        direction: WSSMusicNotesPath.Direction = .forward, region: Region = wide
    ) throws -> WSSLayerID {
        let document: WSSEditorDocument = document ?? doc
        try document.addMusicNotes()
        let id = try XCTUnwrap(document.selection?.layer)
        try document.setMusicNotesPathEnabled(true, layer: id)
        try document.changeMusicNotesPlacement(id, name: "Setup") {
            $0.region = region
            $0.path = .init(
                enabled: true, closed: closed, direction: direction, anchors: Self.anchors)
        }
        document.undoManager.removeAllActions()
        return id
    }

    private var slime: WSSLayerID { doc.identity.layers[6].id }

    private func put(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// All anchors and grips in pixels, relative to the middle of the rectangle.
    private func shape(_ layer: any WSSPathLayer) throws -> [SIMD2<Double>] {
        let size = SIMD2(Double(layer.region.width), Double(layer.region.height))
        return try XCTUnwrap(layer.path).anchors.flatMap {
            [$0.position, $0.incoming, $0.outgoing]
        }.map { $0 * size - size / 2 }
    }

    /// The pasted shape is the copied one, evenly scaled to fit and centered.
    private func assertSameShape(
        _ source: any WSSPathLayer, _ target: any WSSPathLayer,
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let fit = Double(
            min(
                target.region.width / source.region.width,
                target.region.height / source.region.height))
        let expected = try shape(source).map { $0 * fit }
        let actual = try shape(target)
        XCTAssertEqual(actual.count, expected.count, file: file, line: line)
        for (a, b) in zip(actual, expected) {
            XCTAssertLessThan(simd_distance(a, b), 0.001, "\(a) \(b)", file: file, line: line)
        }
        XCTAssertEqual(target.path?.closed, source.path?.closed, file: file, line: line)
        XCTAssertEqual(target.path?.direction, source.path?.direction, file: file, line: line)
    }

    func testCopyingWritesReadableTextAndLeavesTheDocumentAlone() throws {
        let id = try notes(closed: true, direction: .reverse)
        let model = doc.state.workingModel
        doc.copyPath(id)
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertFalse(doc.undoManager.canUndo)
        let text = try XCTUnwrap(pasteboard.string(forType: .string))
        XCTAssertTrue(text.contains("\"type\": \"wupsy.path\""))
        let copied = try WSSPathClipboard(text: text)
        XCTAssertEqual(copied.frame, SIMD2(500, 200))
        XCTAssertEqual(copied.path, doc.pathLayer(id)?.path)
    }

    func testPastingIntoTheSameRectangleIsExactAndOneUndoStep() throws {
        let source = try notes(direction: .reverse)
        let target = try notes()
        try doc.changeMusicNotesPath(target, name: "Setup") {
            $0 = .editorDefault
        }
        doc.undoManager.removeAllActions()
        let before = doc.state.workingModel
        let old = try XCTUnwrap(doc.musicNotesLayer(target))

        doc.copyPath(source)
        try doc.pastePath(target)
        var expected = old
        expected.path = doc.musicNotesLayer(source)?.path
        XCTAssertEqual(doc.musicNotesLayer(target), expected)
        let after = doc.state.workingModel

        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)
        doc.undoManager.redo()
        XCTAssertEqual(doc.state.workingModel, after)
    }

    func testOtherRectanglesKeepTheShapeAndEveryOtherSetting() throws {
        let source = try notes()
        for region in [
            Self.tall, Region(x: -900, y: 2_000, width: 1_000, height: 400),
            Region(x: 0, y: 0, width: 60, height: 60),
        ] {
            let target = try notes(region: region)
            try doc.changeMusicNotes(target, name: "Setup") {
                $0.size = 77
                $0.speed = 13
            }
            try doc.changeMusicNotesPath(target, name: "Setup") { $0 = .editorDefault }
            let old = try XCTUnwrap(doc.musicNotesLayer(target))
            doc.copyPath(source)
            try doc.pastePath(target)
            let pasted = try XCTUnwrap(doc.musicNotesLayer(target))
            try assertSameShape(try XCTUnwrap(doc.pathLayer(source)), pasted)
            XCTAssertEqual(pasted.region, region)
            var expected = old
            expected.path = pasted.path
            XCTAssertEqual(pasted, expected)
        }
    }

    func testDepthPerspectiveAndSymbolPlaceOfTheTargetStay() throws {
        let source = try notes()
        let target = try notes(region: Self.tall)
        try doc.setDepthTarget(doc.identity.layers[0].id, for: target)
        try doc.changeMusicNotesPlacement(target, name: "Setup") {
            $0.depth?.changes = [
                .init(position: 22, side: .behind), .init(position: 71, side: .inFront),
            ]
            $0.anchorPosition = 33
        }
        try doc.changeMusicNotesPath(target, name: "Setup") { $0 = .editorDefault }
        let old = try XCTUnwrap(doc.musicNotesLayer(target))
        doc.copyPath(source)
        // The text carries nothing but the shape.
        let text = try XCTUnwrap(pasteboard.string(forType: .string))
        for word in ["depth", "perspective", "target", "anchorPosition", "speed", "color"] {
            XCTAssertFalse(text.contains(word), word)
        }
        try doc.pastePath(target)
        let pasted = try XCTUnwrap(doc.musicNotesLayer(target))
        XCTAssertEqual(pasted.depth, old.depth)
        XCTAssertEqual(pasted.activePerspective, old.activePerspective)
        XCTAssertEqual(pasted.anchorPosition, 33)
        XCTAssertEqual(pasted.notes, old.notes)
    }

    func testPathsTravelBetweenWallpapers() async throws {
        let source = try notes(direction: .reverse)
        doc.copyPath(source)
        let other = try await open("WSS-Rain-v1")
        others.append(other)
        let target = try notes(in: other, region: Self.tall)
        try other.changeMusicNotesPath(target, name: "Setup") { $0 = .editorDefault }
        try other.pastePath(target)
        try assertSameShape(
            try XCTUnwrap(doc.pathLayer(source)), try XCTUnwrap(other.pathLayer(target)))
        let saved = await other.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(other.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, other.state.workingModel)
    }

    func testMusicNotesAndSlimeExchangeOpenPaths() async throws {
        let original = try XCTUnwrap(doc.slimeLayer(slime))
        let source = try notes(region: original.region)
        let music = try XCTUnwrap(doc.musicNotesLayer(source))

        // Slime to Music Notes.
        doc.copyPath(slime)
        try doc.pastePath(source)
        XCTAssertEqual(doc.musicNotesLayer(source)?.path, original.path)
        doc.undoManager.undo()
        XCTAssertEqual(doc.musicNotesLayer(source), music)

        // Music Notes to Slime: a smooth open curve.
        try doc.changeMusicNotesPath(source, name: "Setup") {
            $0 = .editorDefault
            $0?.direction = .reverse
        }
        doc.copyPath(source)
        try doc.pastePath(slime)
        let pasted = try XCTUnwrap(doc.slimeLayer(slime))
        try assertSameShape(try XCTUnwrap(doc.pathLayer(source)), pasted)
        var expected = original
        expected.path = pasted.path
        XCTAssertEqual(pasted, expected)

        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, doc.state.workingModel)
    }

    func testParticlesExchangePathsAndKeepTheirOwnStyle() async throws {
        let music = try notes(direction: .reverse)
        try doc.addParticles(seed: UInt32.max)
        let particle = try XCTUnwrap(doc.selection?.layer)
        try doc.changeParticlesSource(particle, to: .openPath)
        try doc.changeParticles(particle, name: "Style") {
            $0.count = 0
            $0.bandWidth = 27
            $0.lightBand = .init()
            $0.lightBand?.enabled = true
            $0.lightBand?.structure = .init()
            $0.lightBand?.structure?.enabled = true
            $0.lightBand?.structure?.profile = .porous
        }
        var expected = try XCTUnwrap(doc.particlesLayer(particle))
        for source in [music, slime] {
            doc.copyPath(source)
            try doc.pastePath(particle)
            let pasted = try XCTUnwrap(doc.particlesLayer(particle))
            try assertSameShape(try XCTUnwrap(doc.pathLayer(source)), pasted)
            expected.path = pasted.path
            XCTAssertEqual(pasted, expected)
        }
        try doc.addParticles(seed: 77)
        let second = try XCTUnwrap(doc.selection?.layer)
        try doc.changeParticlesSource(second, to: .closedPath)
        doc.copyPath(particle)
        for target in [music, slime, second] {
            try doc.pastePath(target)
            try assertSameShape(
                try XCTUnwrap(doc.pathLayer(particle)), try XCTUnwrap(doc.pathLayer(target)))
        }
        XCTAssertEqual(doc.particlesLayer(second)?.seed, 77)
        XCTAssertNil(doc.particlesLayer(second)?.lightBand)

        try doc.changeParticlesSource(particle, to: .closedPath)
        doc.copyPath(particle)
        doc.undoManager.removeAllActions()
        let before = doc.state.workingModel
        XCTAssertThrowsError(try doc.pastePath(slime)) {
            XCTAssertEqual($0 as? WSSPathClipboardError, .closed)
        }
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)

        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, doc.state.workingModel)
    }

    func testSlimeRefusesAClosedPath() throws {
        let source = try notes(closed: true)
        let model = doc.state.workingModel
        doc.copyPath(source)
        XCTAssertThrowsError(try doc.pastePath(slime)) {
            XCTAssertEqual($0 as? WSSPathClipboardError, .closed)
        }
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertFalse(doc.undoManager.canUndo)
    }

    func testLinearMusicNotesSwitchToPathMotion() throws {
        let source = try notes()
        try doc.addMusicNotes()
        let target = try XCTUnwrap(doc.selection?.layer)
        XCTAssertNotEqual(doc.pathLayer(target)?.path?.enabled, true)
        XCTAssertFalse(doc.canCopyPath(target))
        doc.undoManager.removeAllActions()
        let before = doc.state.workingModel
        doc.copyPath(source)
        try doc.pastePath(target)
        XCTAssertEqual(doc.pathLayer(target)?.usesActivePath, true)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, before)
    }

    func testNothingIsPastedOrCopiedWhileDrawing() throws {
        let id = try notes()
        doc.copyPath(id)
        doc.select(.layer(id))
        doc.beginPathDrawing(id, extending: false)
        XCTAssertNotNil(doc.pathDrawing)
        XCTAssertFalse(doc.canPastePath(id))
        XCTAssertFalse(doc.canCopyPath(id))
        let model = doc.state.workingModel
        try doc.pastePath(id)
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertNotNil(doc.pathDrawing)
    }

    private func json(
        type: String = "\"wupsy.path\"", version: String = "1",
        frame: String = "{\"width\": 400, \"height\": 200}", closed: String = "false",
        direction: String = "\"forward\"", anchors: String? = nil, extra: String = ""
    ) -> String {
        let usual = [anchor(0.1, 0.5), anchor(0.9, 0.5)].joined(separator: ",")
        return "{\"type\": \(type), \"version\": \(version), \"frame\": \(frame), "
            + "\"closed\": \(closed), \"direction\": \(direction), "
            + "\"anchors\": [\(anchors ?? usual)]\(extra)}"
    }

    private func anchor(_ x: Double, _ y: Double) -> String {
        "{\"position\": [\(x), \(y)], \"incoming\": [\(x), \(y)], \"outgoing\": [\(x), \(y)]}"
    }

    func testInvalidClipboardContentChangesNothing() throws {
        let id = try notes()
        let model = doc.state.workingModel
        let many = (0..<17).map { anchor(Double($0) / 20, 0.5) }.joined(separator: ",")
        let cases: [(String, WSSPathClipboardError)] = [
            ("hello", .notJSON),
            ("{\"type\": \"wupsy.path\",", .notJSON),
            (json() + " trailing", .notJSON),
            ("[1, 2]", .notPathData),
            ("{\"a\": 1}", .notPathData),
            ("#FF0000", .notJSON),
            (json(type: "\"wupsy.color\""), .notPathData),
            (json(type: "7"), .notPathData),
            (json(version: "2"), .version),
            (json(version: "\"1\""), .notPathData),
            ("{\"type\": \"wupsy.path\"}", .version),
            ("{\"type\": \"wupsy.path\", \"version\": 1}", .field("frame")),
            (json(frame: "{\"width\": 400}"), .field("frame.height")),
            (json(frame: "{\"width\": 0, \"height\": 200}"), .frame),
            (json(frame: "{\"width\": 9000, \"height\": 200}"), .frame),
            (json(frame: "{\"width\": 8000, \"height\": 8000}"), .frame),
            (json(closed: "1"), .field("closed")),
            (json(direction: "\"sideways\""), .field("direction")),
            (json(anchors: anchor(0.1, 0.5)), .anchorCount),
            (json(anchors: many), .anchorCount),
            (json(anchors: anchor(0.1, 0.5) + "," + anchor(1.2, 0.5)), .coordinates),
            (json(anchors: anchor(-0.1, 0.5) + "," + anchor(0.9, 0.5)), .coordinates),
            (json(anchors: anchor(0.5, 0.5) + "," + anchor(0.5, 0.5)), .tooClose),
            (json(extra: ", \"speed\": 3"), .unknownField("speed")),
            (String(repeating: " ", count: 70_000) + json(), .tooLarge),
        ]
        for (text, expected) in cases {
            put(text)
            XCTAssertThrowsError(try doc.pastePath(id), String(text.prefix(90))) {
                XCTAssertEqual($0 as? WSSPathClipboardError, expected, String(text.prefix(90)))
                for language in ["de", "en"] {
                    let message = EditorErrorPresentation.message($0, language: language)
                    XCTAssertFalse(message.contains("editor.path"), message)
                }
            }
        }
        // Values no number type holds, nulls and wrong shapes are refused as well.
        for text in [
            json(frame: "{\"width\": 1e999, \"height\": 200}"),
            json(frame: "{\"width\": NaN, \"height\": 200}"),
            json(frame: "null"),
            json(anchors: "{\"position\": [0.1], \"incoming\": [0, 0], \"outgoing\": [0, 0]}"),
            json(anchors: "1, 2"),
        ] {
            put(text)
            XCTAssertThrowsError(try doc.pastePath(id), text) {
                XCTAssertTrue($0 is WSSPathClipboardError, "\($0)")
            }
        }
        pasteboard.clearContents()
        XCTAssertThrowsError(try doc.pastePath(id)) {
            XCTAssertEqual($0 as? WSSPathClipboardError, .empty)
        }
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertFalse(doc.undoManager.canUndo)
    }

    /// A path the Slime layer cannot play with its interval is refused as a whole.
    func testSlimeLimitsOfTheSceneApply() throws {
        let original = try XCTUnwrap(doc.slimeLayer(slime))
        let zigzag = (0..<16).map { anchor(Double($0) / 15, $0 % 2 == 0 ? 0 : 1) }
        let size = original.region
        put(
            json(
                frame: "{\"width\": \(size.width), \"height\": \(size.height)}",
                anchors: zigzag.joined(separator: ",")))
        XCTAssertThrowsError(try doc.pastePath(slime)) {
            let message = EditorErrorPresentation.message($0, language: "de")
            XCTAssertTrue(message.contains("Emissionsintervall"), message)
        }
        XCTAssertEqual(doc.slimeLayer(slime), original)
        XCTAssertFalse(doc.undoManager.canUndo)
    }

    private func documentedExamples() throws -> [String] {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(
            contentsOf: repo.appendingPathComponent("docs/formats/WSS-PATH-CLIPBOARD.md"),
            encoding: .utf8)
        return text.components(separatedBy: "```json\n").dropFirst().map {
            $0.components(separatedBy: "```")[0]
        }
    }

    func testEveryDocumentedExamplePastes() throws {
        let examples = try documentedExamples()
        XCTAssertEqual(examples.count, 5)
        let music = try notes()
        for text in examples {
            let example = try WSSPathClipboard(text: text)
            put(text)
            try doc.pastePath(music)
            XCTAssertEqual(doc.pathLayer(music)?.path?.closed, example.path.closed)
            XCTAssertEqual(doc.pathLayer(music)?.path?.anchors.count, example.path.anchors.count)
            // Copying what was written and reading it again loses nothing.
            XCTAssertEqual(try WSSPathClipboard(text: example.text), example)
            let before = doc.state.workingModel
            if example.path.closed {
                XCTAssertThrowsError(try doc.pastePath(slime))
                XCTAssertEqual(doc.state.workingModel, before)
            } else {
                try doc.pastePath(slime)
                XCTAssertEqual(
                    doc.slimeLayer(slime)?.path?.anchors.count, example.path.anchors.count)
            }
        }
    }

    func testTextsInBothLanguages() {
        for key in ["copy", "paste", "pasteUndo", "help"] {
            for language in ["de", "en"] {
                XCTAssertFalse(
                    WSSPathClipboardText.text(key, language: language).contains("editor."), key)
            }
        }
        XCTAssertEqual(WSSPathClipboardText.text("copy", language: "de"), "Pfad kopieren")
        XCTAssertEqual(WSSPathClipboardText.text("paste", language: "en"), "Paste Path")
    }
}
