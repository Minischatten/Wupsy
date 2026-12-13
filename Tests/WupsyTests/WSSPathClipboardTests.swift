import AppKit
import SwiftUI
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
        direction: WSSMusicNotesPath.Direction = .forward, region: Region? = nil
    ) throws -> WSSLayerID {
        let document: WSSEditorDocument = document ?? doc
        let region = region ?? Self.wide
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
        try doc.pastePath(target, original: true)
        var expected = old
        expected.region = Self.wide
        expected.path = doc.musicNotesLayer(source)?.path
        XCTAssertEqual(doc.musicNotesLayer(target), expected)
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
        try doc.pastePath(id, original: true)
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
            (json(version: "3"), .version),
            // Version 2 needs the position of the rectangle, also for a plain paste.
            (json(version: "2"), .field("frame.x")),
            (json(version: "2", frame: #"{"x":0,"width":400,"height":200}"#), .field("frame.y")),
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

    func testPositionedClipboardAndUndo() async throws {
        let region = Region(x: -10.125, y: 37.75, width: 500.5, height: 200.25)
        let music = try notes(closed: true, direction: .reverse, region: region)
        try doc.addParticles(seed: 123)
        let particle = try XCTUnwrap(doc.selection?.layer)
        try doc.changeParticlesSource(particle, to: .openPath)
        let target = try notes(region: Self.tall)
        doc.copyPath(music)
        XCTAssertEqual(pasteboard.pasteboardItems?.count, 1)
        XCTAssertNil(try doc.readPath(original: false).originalRegion)
        let source = try doc.readPath(original: true)
        XCTAssertEqual(source.originalRegion, region)
        XCTAssertEqual(source.canvas, doc.state.workingModel.canvas)
        XCTAssertEqual(try WSSPathClipboard(text: source.text), source)
        doc.undoManager.removeAllActions()
        let before = doc.state.workingModel
        XCTAssertThrowsError(try doc.pastePath(slime, original: true))
        XCTAssertEqual(before, doc.state.workingModel)
        XCTAssertFalse(doc.undoManager.canUndo)
        var expected = try XCTUnwrap(doc.particlesLayer(particle))
        expected.source = .bezier(region: region, path: source.path)
        try doc.pastePath(particle, original: true)
        XCTAssertEqual(doc.particlesLayer(particle), expected)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)
        doc.undoManager.redo()
        XCTAssertEqual(doc.particlesLayer(particle), expected)
        doc.copyPath(particle)
        try doc.pastePath(target, original: true)
        XCTAssertEqual(doc.pathLayer(target)?.region, region)
        XCTAssertEqual(doc.pathLayer(target)?.path, source.path)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, doc.state.workingModel)
    }

    func testOpenPathAcrossEffects() throws {
        let music = try notes()
        try doc.addParticles(seed: 17)
        let particle = try XCTUnwrap(doc.selection?.layer)
        try doc.changeParticlesSource(particle, to: .openPath)
        doc.copyPath(music)
        doc.undoManager.removeAllActions()
        let incompatible = doc.state.workingModel
        XCTAssertThrowsError(try doc.pastePath(slime, original: true) { _ in true })
        XCTAssertEqual(doc.state.workingModel, incompatible)
        XCTAssertFalse(doc.undoManager.canUndo)
        try doc.changeSlime(slime, name: "Setup") { $0.configuration.dropInterval = 30 }
        for source in [music, slime, particle] {
            doc.copyPath(source)
            let original = try doc.readPath(original: true)
            for target in [music, slime, particle] {
                let before = doc.state.workingModel
                try doc.pastePath(target, original: true) { _ in true }
                XCTAssertEqual(doc.pathLayer(target)?.region, original.originalRegion)
                XCTAssertEqual(doc.pathLayer(target)?.path, original.path)
                if doc.state.workingModel != before { doc.undoManager.undo() }
                XCTAssertEqual(doc.state.workingModel, before)
            }
        }
    }

    func testExternalPositionAndRefusals() throws {
        let id = try notes()
        let before = doc.state.workingModel
        func text(_ x: String) -> String {
            json(
                version: "2", frame: "{\"x\":\(x),\"y\":10,\"width\":400,\"height\":200}",
                extra: ",\"canvas\":{\"width\":800,\"height\":600}")
        }
        for bad in [
            json(), json(version: "2"), text("null"), text("true"), text("1000001"),
            text("1e400"), text("0").replacingOccurrences(of: "canvas", with: "unknown"),
        ] {
            put(bad)
            XCTAssertThrowsError(try doc.pastePath(id, original: true))
            XCTAssertEqual(doc.state.workingModel, before)
            XCTAssertFalse(doc.undoManager.canUndo)
        }
        let mixed = NSPasteboardItem()
        mixed.setString(json(), forType: .string)
        mixed.setData(Data(text("null").utf8), forType: WSSPathClipboard.positionedType)
        pasteboard.clearContents()
        XCTAssertTrue(pasteboard.writeObjects([mixed]))
        XCTAssertThrowsError(try doc.pastePath(id, original: true))
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)
        // The frame reaches onto the canvas but the entire line ends left of it.
        put(text("-380"))
        try doc.pastePath(id, original: true) { reasons in
            XCTAssertEqual(reasons, ["resolution", "outside"])
            return false
        }
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)
        try doc.pastePath(id, original: true) { _ in true }
        XCTAssertEqual(doc.pathLayer(id)?.region.x, -380)
        put(text("-100"))
        XCTAssertEqual(
            try doc.readPath(original: true).warnings(in: before.canvas), ["resolution", "partial"])
        put(text("-15"))
        XCTAssertEqual(try doc.readPath(original: true).warnings(in: before.canvas), ["resolution"])
    }

    func testNativePasteControl() async throws {
        let source = try notes()
        let target = try notes(region: Self.tall)
        let controls = WSSPathControls(
            document: doc, layer: target, value: try XCTUnwrap(doc.pathLayer(target)),
            perform: { action in do { try action() } catch { XCTFail(String(describing: error)) } },
            hint: { EmptyView() })
        let host = NSHostingView(rootView: VStack { controls }.frame(width: 360))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 650), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = host
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        func find(_ view: NSView) -> NSComboButton? {
            if let button = view as? NSComboButton { return button }
            return view.subviews.compactMap(find).first
        }
        let button = try XCTUnwrap(find(host))
        let menu = try XCTUnwrap(button.menu)
        put(json())
        menu.delegate?.menuNeedsUpdate?(menu)
        XCTAssertFalse(menu.items[0].isEnabled)
        doc.copyPath(source)
        XCTAssertTrue(button.sendAction(button.action, to: button.target))
        XCTAssertEqual(doc.pathLayer(target)?.region, Self.tall)
        try assertSameShape(
            try XCTUnwrap(doc.pathLayer(source)), try XCTUnwrap(doc.pathLayer(target)))
        menu.delegate?.menuNeedsUpdate?(menu)
        XCTAssertTrue(menu.items[0].isEnabled)
        menu.performActionForItem(at: 0)
        XCTAssertEqual(doc.pathLayer(target)?.region, Self.wide)
        XCTAssertEqual(doc.pathLayer(target)?.path, doc.pathLayer(source)?.path)
        doc.undoManager.undo()
        let enriched = try spatialSource()
        doc.undoManager.removeAllActions()
        let prior = doc.state.workingModel
        for cancel in [true, false] {
            menu.delegate?.menuNeedsUpdate?(menu)
            XCTAssertEqual(menu.items[1].title, WSSPathClipboardText.text("settings"))
            let timer = Timer(timeInterval: 0.25, repeats: false) { _ in
                MainActor.assumeIsolated {
                    func buttons(_ view: NSView) -> [NSButton] {
                        view.subviews.compactMap { $0 as? NSButton }
                            + view.subviews.flatMap(buttons)
                    }
                    guard let view = NSApp.modalWindow?.contentView else {
                        XCTFail()
                        NSApp.abortModal()
                        return
                    }
                    let all = buttons(view)
                    for key in ["original", "perspective", "depth"] {
                        guard
                            let check = all.first(where: {
                                $0.title == WSSPathClipboardText.text(key)
                            })
                        else {
                            XCTFail(key)
                            NSApp.abortModal()
                            return
                        }
                        XCTAssertEqual(check.state, .off)
                        XCTAssertTrue(check.isEnabled)
                        check.performClick(nil)
                    }
                    guard
                        let action = all.first(where: {
                            $0.title == WSSPathClipboardText.text(cancel ? "cancel" : "paste")
                        })
                    else {
                        XCTFail()
                        NSApp.abortModal()
                        return
                    }
                    action.performClick(nil)
                }
            }
            RunLoop.main.add(timer, forMode: .modalPanel)
            menu.performActionForItem(at: 1)
            timer.invalidate()
            if cancel {
                XCTAssertEqual(doc.state.workingModel, prior)
                XCTAssertFalse(doc.undoManager.canUndo)
            }
        }
        XCTAssertEqual(doc.musicNotesLayer(target)?.depth, doc.musicNotesLayer(enriched)?.depth)
        XCTAssertEqual(
            doc.musicNotesLayer(target)?.perspective, doc.musicNotesLayer(enriched)?.perspective)
        XCTAssertEqual(doc.pathLayer(target)?.region, Self.wide)
    }

    func testSyntheticPositionedGPUWhenRequested() async throws {
        guard let directory = ProcessInfo.processInfo.environment["WUPSY_PATH_SCENES"] else {
            throw XCTSkip("No local synthetic comparison requested")
        }
        let root = URL(fileURLWithPath: directory)
        for name in ["reference", "gold"] {
            let folder = root.appendingPathComponent("scenes/" + name)
            let wallpaper = Wallpaper(
                title: name, path: folder.appendingPathComponent("scene.wss.json").path,
                root: folder.path, kind: .scene,
                managed: .init(directory: "WSS/" + name, entry: "scene.wss.json"),
                sceneSource: .nativeWSS)
            let project = try await WSSEditorProjectLoader().load(wallpaper)
            let editor = WSSEditorDocument(project: project)
            defer { editor.close() }
            editor.pathPasteboard = pasteboard
            let source = editor.identity.layers[0].id
            let target = try XCTUnwrap(editor.identity.layers.last?.id)
            let gpu = WSSStaticTests()
            let before = try gpu.render(
                editor.previewResources, width: 960, height: 600, time: 1.25)
            XCTAssertNotEqual(editor.pathLayer(source)?.region, editor.pathLayer(target)?.region)
            editor.copyPath(source)
            try editor.pastePath(target, original: true)
            let a = try XCTUnwrap(editor.pathLayer(source))
            let b = try XCTUnwrap(editor.pathLayer(target))
            XCTAssertEqual(a.region, b.region)
            XCTAssertEqual(a.path, b.path)
            let table = try XCTUnwrap(a.path).prepare(in: a.region)
            XCTAssertEqual(table, try XCTUnwrap(b.path).prepare(in: b.region))
            await editor.waitForPreview()
            XCTAssertTrue(editor.previewIsCurrent)
            let after = try gpu.render(editor.previewResources, width: 960, height: 600, time: 1.25)
            XCTAssertNotEqual(before, after)
            try before.write(to: root.appendingPathComponent(name + "-before.bgra"))
            try after.write(to: root.appendingPathComponent(name + "-after.bgra"))
            print("Matched stations", name, table.samples.count)
        }
    }

    private func spatialSource(closed: Bool = false) throws -> WSSLayerID {
        let source = try notes(closed: closed, direction: .reverse)
        try doc.setDepthTarget(doc.identity.layers[0].id, for: source)
        try doc.changeMusicNotesPlacement(source, name: "Setup") {
            var scale = WSSPathPerspective()
            scale.start = 159.5
            scale.end = 57
            $0.perspective = scale
            $0.depth?.enabled = false
            $0.depth?.start = .behind
            $0.depth?.changes = [.init(position: 23.5, side: .inFront)]
            $0.depth?.includesStaff = true
        }
        doc.copyPath(source)
        return source
    }

    func testSettingsMatrix() async throws {
        let source = try spatialSource()
        let target = try notes(region: Self.tall)
        try doc.setDepthTarget(doc.identity.layers[1].id, for: target)
        let old = try XCTUnwrap(doc.musicNotesLayer(target))
        let copy = try doc.readPath(original: true)
        XCTAssertEqual(try WSSPathClipboard(text: copy.text), copy)
        XCTAssertNil(try doc.readPath(original: false).depth)
        XCTAssertNil(try doc.readPath(original: false).perspective)
        XCTAssertEqual(copy.depth?.enabled, false)
        XCTAssertEqual(copy.perspective?.enabled, false)
        for original in [false, true] {
            for mask in 0...3 {
                var choice = try WSSPathPasteSettings(doc, target)
                XCTAssertEqual(choice.automatic, doc.identity.layers[0].id)
                choice.perspective = mask & 1 != 0
                choice.depth = mask & 2 != 0
                let before = doc.state.workingModel
                doc.undoManager.removeAllActions()
                try doc.pastePath(target, original: original, settings: choice)
                var expected = old
                if original { expected.region = Self.wide }
                expected.path = original ? copy.path : copy.placed(in: SIMD2(240, 600))
                if choice.perspective { expected.perspective = copy.perspective }
                if choice.depth { expected.depth = copy.depth }
                XCTAssertEqual(doc.musicNotesLayer(target), expected)
                doc.undoManager.undo()
                XCTAssertFalse(doc.undoManager.canUndo)
                XCTAssertEqual(doc.state.workingModel, before)
                doc.undoManager.redo()
                XCTAssertEqual(doc.musicNotesLayer(target), expected)
                doc.undoManager.undo()
            }
        }
        var both = try WSSPathPasteSettings(doc, target)
        both.depth = true
        both.perspective = true
        try doc.pastePath(target, original: true, settings: both)
        XCTAssertEqual(doc.musicNotesLayer(target)?.depth, doc.musicNotesLayer(source)?.depth)
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, doc.state.workingModel)
    }

    func testSettingsExternalAndIdentity() async throws {
        _ = try spatialSource()
        let id = try notes(region: Self.tall)
        let value = try doc.readPath(original: true)
        let copy = WSSEditorLivePreviewTests()
        try await copy.setUp()
        defer { try? copy.helper.tearDownWithError() }
        let other = try await WSSEditorDocument(
            project: copy.project("WSS-Slime-Surface-Flow-Depth-v1"))
        other.pathPasteboard = pasteboard
        defer { other.close() }
        let foreign = try notes(in: other)
        XCTAssertEqual(other.depthTargetOptions.last?.depthID, value.depth?.target)
        var choice = try WSSPathPasteSettings(other, foreign)
        XCTAssertNil(choice.automatic)
        choice.depth = true
        XCTAssertThrowsError(try other.pastePath(foreign, settings: choice))
        XCTAssertFalse(other.undoManager.canUndo)
        choice.chosen = other.identity.layers[1].id
        try other.pastePath(foreign, settings: choice)
        XCTAssertEqual(
            other.musicNotesLayer(foreign)?.depth?.target,
            Array(other.depthTargetOptions.reversed())[1].depthID)
        let image = doc.identity.layers[0].id
        let stale = try WSSPathPasteSettings(doc, id)
        try doc.setVisibility(false, layer: image)
        XCTAssertThrowsError(try doc.pastePath(id, settings: stale))
        var hidden = try WSSPathPasteSettings(doc, id)
        XCTAssertNil(hidden.automatic)
        hidden.depth = true
        hidden.chosen = image
        XCTAssertThrowsError(try doc.pastePath(id, settings: hidden))
        doc.undoManager.undo()
        var model = doc.state.workingModel
        guard case .image(var replacement) = model.layers[0].content else { return XCTFail() }
        replacement.asset = "assets/leaf.png"
        model.layers[0].content = .image(replacement)
        try doc.mutate(model, name: "Replace")
        XCTAssertNil(try WSSPathPasteSettings(doc, id).automatic)
        doc.undoManager.undo()
        doc.select(.layer(image))
        try doc.deleteLayer(image)
        XCTAssertNil(doc.pathImageAsset(image))
        XCTAssertNil(try WSSPathPasteSettings(doc, id).automatic)
        doc.undoManager.undo()
        let current = try WSSPathPasteSettings(doc, id)
        put(value.text)
        XCTAssertThrowsError(try doc.pastePath(id, settings: current))
        var external = try WSSPathPasteSettings(doc, id)
        XCTAssertNil(external.automatic)
        external.depth = true
        let dialog = WSSPathPasteDialog(doc, external)
        dialog.depth.performClick(nil)
        XCTAssertFalse(dialog.alert.buttons[0].isEnabled)
        dialog.images.selectItem(at: 1)
        dialog.update()
        XCTAssertTrue(dialog.alert.buttons[0].isEnabled)
        dialog.depth.performClick(nil)
        XCTAssertFalse(dialog.images.isEnabled)
        external.chosen = image
        try doc.pastePath(id, settings: external)
        XCTAssertEqual(doc.musicNotesLayer(id)?.depth, value.depth)
    }

    func testSettingsImageIDAndIneligibleImage() throws {
        _ = try spatialSource()
        let id = try notes(region: Self.tall)
        var model = doc.state.workingModel
        guard case .image(var image) = model.layers[1].content else { return XCTFail() }
        image.depthID = nil
        model.layers[1].content = .image(image)
        try doc.mutate(model, name: "Setup")
        let chosen = doc.identity.layers[1].id
        var choice = try WSSPathPasteSettings(doc, id)
        put(choice.value.text)
        choice = try WSSPathPasteSettings(doc, id)
        choice.chosen = chosen
        choice.depth = true
        doc.undoManager.removeAllActions()
        try doc.pastePath(id, original: true, settings: choice)
        let after = doc.state.workingModel
        let bound = try XCTUnwrap(doc.musicNotesLayer(id)?.depth?.target)
        XCTAssertEqual(doc.depthTargetOptions.first(where: { $0.id == chosen })?.depthID, bound)
        XCTAssertNotEqual(bound, choice.value.depth?.target)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertFalse(doc.undoManager.canUndo)
        doc.undoManager.redo()
        XCTAssertEqual(doc.state.workingModel, after)
        doc.undoManager.undo()
        image.composition = "replace"
        model.layers[1].content = .image(image)
        try doc.mutate(model, name: "Setup")
        var rejected = try WSSPathPasteSettings(doc, id)
        rejected.chosen = chosen
        rejected.depth = true
        XCTAssertThrowsError(try doc.pastePath(id, settings: rejected))
        XCTAssertEqual(doc.state.workingModel, model)
    }

    func testSettingsAvailability() throws {
        let target = try notes()
        put(json())
        let plain = try WSSPathPasteDialog(doc, WSSPathPasteSettings(doc, target))
        XCTAssertFalse(plain.original.isEnabled)
        XCTAssertFalse(plain.perspective.isEnabled)
        XCTAssertFalse(plain.depth.isEnabled)
        put(json(version: "2", frame: #"{"x":0,"y":0,"width":400,"height":200}"#))
        let geometry = try WSSPathPasteDialog(doc, WSSPathPasteSettings(doc, target))
        XCTAssertTrue(geometry.original.isEnabled)
        XCTAssertFalse(geometry.perspective.isEnabled)
        XCTAssertFalse(geometry.depth.isEnabled)
        _ = try spatialSource()
        try doc.changeMusicNotesPlacement(target, name: "Setup") { $0.placement = .anchoredSingle }
        let single = try WSSPathPasteDialog(doc, WSSPathPasteSettings(doc, target))
        XCTAssertFalse(single.perspective.isEnabled)
        XCTAssertFalse(single.depth.isEnabled)
        try doc.changeMusicNotesPlacement(target, name: "Setup") { $0.placement = .freeSingle }
        XCTAssertThrowsError(try WSSPathPasteSettings(doc, target))
    }

    func testSettingsStrictData() throws {
        let frame = #"{"x":0,"y":0,"width":400,"height":200}"#
        let scale = #","perspective":{"enabled":false,"start":123,"end":10}"#
        let route =
            #","depth":{"target":"6F0E2C01-8F4B-4C1A-9E6D-0A1B2C3D4E5F","enabled":true,"start":"behind","changes":[{"position":20,"side":"inFront"}]}"#
        for part in [scale, route, scale + route] {
            XCTAssertNoThrow(
                try WSSPathClipboard(text: json(version: "2", frame: frame, extra: part)))
            XCTAssertThrowsError(try WSSPathClipboard(text: json(extra: part)))
        }
        for bad in [
            #","depth":null"#, #","perspective":null"#,
            scale.replacingOccurrences(of: "123", with: "201"),
            scale.replacingOccurrences(of: "false", with: "0"),
            route.replacingOccurrences(of: "20,", with: "100,"),
            route.replacingOccurrences(of: "inFront", with: "side"),
            route.replacingOccurrences(of: "target", with: "uuid"),
            route.replacingOccurrences(of: "true", with: "true,\"includesStaff\":null"),
        ] {
            XCTAssertThrowsError(
                try WSSPathClipboard(text: json(version: "2", frame: frame, extra: bad)))
        }
    }

    func testSettingsEffectsAndLimits() throws {
        let music = try spatialSource()
        try doc.addParticles(seed: 42)
        let particle = try XCTUnwrap(doc.selection?.layer)
        try doc.changeParticlesSource(particle, to: .openPath)
        try doc.changeSlime(slime, name: "Setup") { $0.configuration.dropInterval = 30 }
        for source in [music, particle, slime] {
            doc.copyPath(source)
            for target in [particle, slime, music] {
                var choice = try WSSPathPasteSettings(doc, target)
                choice.perspective = true
                choice.depth = true
                try doc.pastePath(target, original: true, settings: choice)
                XCTAssertEqual(
                    doc.pathLayer(target)?.depth?.includesStaff, target == music ? true : nil)
                XCTAssertEqual(doc.pathLayer(target)?.perspective, choice.value.perspective)
                XCTAssertEqual(doc.pathLayer(target)?.depth?.changes, choice.value.depth?.changes)
            }
        }
        _ = try spatialSource(closed: true)
        var closed = try WSSPathPasteSettings(doc, particle)
        closed.perspective = true
        closed.depth = true
        try doc.pastePath(particle, settings: closed)
        XCTAssertEqual(doc.pathLayer(particle)?.path?.closed, true)
        XCTAssertThrowsError(try WSSPathPasteSettings(doc, slime))
        try doc.changeParticles(particle, name: "Setup") {
            $0.count = 1024
            $0.appearance.halo = 48
            $0.appearance.glow = 1
        }
        try doc.changeMusicNotesPlacement(music, name: "Setup") {
            $0.perspective?.enabled = true
            $0.perspective?.start = 200
        }
        doc.copyPath(music)
        var large = try WSSPathPasteSettings(doc, particle)
        large.perspective = true
        large.depth = true
        doc.undoManager.removeAllActions()
        let before = doc.state.workingModel
        XCTAssertThrowsError(try doc.pastePath(particle, settings: large))
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.undoManager.canUndo)
    }

    func testSettingsGoldOrbitWhenRequested() async throws {
        guard let directory = ProcessInfo.processInfo.environment["WUPSY_K10C"] else {
            throw XCTSkip("No synthetic Goldorbit requested")
        }
        let root = URL(fileURLWithPath: directory)
        let folder = root.appendingPathComponent("scenes/gold")
        let wallpaper = Wallpaper(
            title: "gold", path: folder.appendingPathComponent("scene.wss.json").path,
            root: folder.path, kind: .scene,
            managed: .init(directory: "WSS/gold", entry: "scene.wss.json"), sceneSource: .nativeWSS)
        let project = try await WSSEditorProjectLoader().load(wallpaper)
        let editor = WSSEditorDocument(project: project)
        defer { editor.close() }
        editor.pathPasteboard = pasteboard
        let source = editor.identity.layers[0].id
        let target = editor.identity.layers[2].id
        let old = try XCTUnwrap(editor.musicNotesLayer(target))
        let gpu = WSSStaticTests()
        let before = try gpu.render(editor.previewResources, width: 960, height: 600)
        try before.write(to: root.appendingPathComponent("before.bgra"))
        editor.copyPath(source)
        var settings = try WSSPathPasteSettings(editor, target)
        XCTAssertEqual(settings.automatic, editor.identity.layers[1].id)
        settings.depth = true
        settings.perspective = true
        try editor.pastePath(target, original: true, settings: settings)
        let a = try XCTUnwrap(editor.pathLayer(source))
        let b = try XCTUnwrap(editor.musicNotesLayer(target))
        var expected = old
        expected.region = a.region
        expected.path = a.path
        expected.perspective = a.perspective
        expected.depth = a.depth
        XCTAssertEqual(b, expected)
        let table = try XCTUnwrap(a.path).prepare(in: a.region)
        XCTAssertEqual(table, try XCTUnwrap(b.path).prepare(in: b.region))
        print("Stations", table.samples.count)
        await editor.waitForPreview()
        XCTAssertTrue(editor.previewIsCurrent)
        func control(_ side: WSSMusicNotesDepth.Side) throws -> WSSStaticResources {
            var model = editor.state.workingModel
            var notes = b
            notes.depth?.start = side
            notes.depth?.changes = []
            model.layers[2].content = .musicNotes(notes)
            return try WSSStaticResources(
                scene: model.scene(), assets: project.assets, device: project.resources.device)
        }
        let front = try control(.inFront)
        let back = try control(.behind)
        for t in [0.0, 1.0, 2.0, 4.0] {
            func frame(_ resources: WSSStaticResources) throws -> Data {
                try gpu.render(resources, width: 960, height: 600, time: t)
            }
            let actual = try frame(editor.previewResources)
            try actual.write(to: root.appendingPathComponent("orbit-\(Int(t)).bgra"))
            XCTAssertNotEqual(before, actual)
            let f = try frame(front)
            let z = try frame(back)
            var visible = 0
            var covered = 0
            for i in stride(from: 0, to: f.count, by: 4) where abs(Int(f[i]) - Int(z[i])) > 20 {
                if abs(Int(actual[i]) - Int(f[i])) <= 2 { visible += 1 }
                if abs(Int(actual[i]) - Int(z[i])) <= 2 { covered += 1 }
            }
            print("Orbit", t, visible, covered)
            if t == 0 {
                XCTAssertGreaterThan(visible, 0)
                XCTAssertGreaterThan(covered, 0)
            }
            if t == 2 { XCTAssertEqual(visible + covered, 0) }
        }
    }

    func testTextsInBothLanguages() {
        for key in [
            "copy", "paste", "pasteUndo", "help", "original", "error.missingOrigin", "resolution",
            "partial", "outside", "cancel", "mode", "settings", "fitHint", "perspective", "depth",
            "on", "off", "behind", "inFront", "neutral", "missing", "single", "skipStaff", "target",
            "choose", "unverified", "lost", "error.changed", "error.image",
        ] {
            for language in ["de", "en"] {
                XCTAssertFalse(
                    WSSPathClipboardText.text(key, language: language).contains("editor."), key)
            }
        }
        XCTAssertEqual(WSSPathClipboardText.text("copy", language: "de"), "Pfad kopieren")
        XCTAssertEqual(WSSPathClipboardText.text("paste", language: "en"), "Paste Path")
    }
}
