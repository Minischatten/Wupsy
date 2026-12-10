import AppKit
import SwiftUI
import XCTest
import simd

@testable import Wupsy

/// The editing aids on the static canvas for Music Notes and surface flow paths.
@MainActor final class WSSPathGuideTests: XCTestCase {
    private typealias Side = WSSMusicNotesDepth.Side
    private let region = WSSSceneDocumentV1.Region(x: 0, y: 0, width: 512, height: 256)

    private var straight: WSSMusicNotesPath {
        .init(
            enabled: true, closed: false, direction: .forward,
            anchors: [
                .init(position: [0.05, 0.5], incoming: [0.05, 0.5], outgoing: [0.35, 0.5]),
                .init(position: [0.95, 0.5], incoming: [0.65, 0.5], outgoing: [0.95, 0.5]),
            ])
    }

    private func overlay(
        _ path: WSSMusicNotesPath, marks: [Float] = [], sides: [Side] = [], zoom: CGFloat = 1
    ) -> WSSMusicNotesPathOverlay {
        let overlay = WSSMusicNotesPathOverlay()
        overlay.frame = CGRect(x: 0, y: 0, width: 512 * zoom, height: 256 * zoom)
        overlay.region = region
        overlay.sceneHeight = 256
        overlay.zoom = zoom
        overlay.path = path
        overlay.depthMarks = marks
        overlay.depthSides = sides
        return overlay
    }

    private func length(_ points: [CGPoint]) -> CGFloat {
        zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }

    func testWithoutEffectiveDepthThereIsOneSolidLineWithLabeledEnds() throws {
        let guides = overlay(straight).guides(straight)
        XCTAssertTrue(guides.sections.isEmpty)
        XCTAssertTrue(guides.marks.isEmpty)
        XCTAssertEqual(guides.endpoints.map(\.isStart), [true, false])
        XCTAssertEqual(guides.endpoints[0].point.x, 512 * 0.05, accuracy: 0.5)
        XCTAssertEqual(guides.endpoints[1].point.x, 512 * 0.95, accuracy: 0.5)
        XCTAssertFalse(guides.endpoints[0].labelRect.intersects(guides.endpoints[1].labelRect))
        XCTAssertEqual(guides.arrows.count, 2)
        XCTAssertTrue(guides.arrows.allSatisfy { $0.heading.dx > 0.99 })
    }

    func testReverseDirectionSwapsEndsAndTurnsArrowsButKeepsTheMarks() throws {
        var path = straight
        path.direction = .reverse
        let guides = overlay(path, marks: [25], sides: [.inFront, .behind]).guides(path)
        XCTAssertEqual(guides.endpoints[0].point.x, 512 * 0.95, accuracy: 0.5)
        XCTAssertEqual(guides.endpoints[1].point.x, 512 * 0.05, accuracy: 0.5)
        XCTAssertTrue(guides.arrows.allSatisfy { $0.heading.dx < -0.99 })
        // Positions count along the anchor order, whatever the travel direction.
        XCTAssertEqual(guides.marks[0].point.x, 512 * (0.05 + 0.9 * 0.25), accuracy: 1)
        XCTAssertEqual(guides.sections.map(\.side), [.inFront, .behind])
    }

    func testSectionsAreDashedBehindAndCoverTheArcLengthForBothStartSides() throws {
        var curved = straight
        curved.anchors = [
            .init(position: [0.05, 0.2], incoming: [0.05, 0.2], outgoing: [0.05, 1]),
            .init(position: [0.5, 0.5], incoming: [0.35, 0.9], outgoing: [0.65, 0.1]),
            .init(position: [0.95, 0.2], incoming: [0.9, 0], outgoing: [0.95, 0.2]),
        ]
        let table = try curved.prepare(in: region)
        for start in [Side.inFront, .behind] {
            for count in [0, 1, WSSMusicNotesDepth.maximumChanges] {
                let marks = (0..<count).map { Float($0 + 1) * 100 / Float(count + 1) + 1 }
                let other: Side = start == .inFront ? .behind : .inFront
                let sides = (0...count).map { $0 % 2 == 0 ? start : other }
                let guides = overlay(curved, marks: marks, sides: sides).guides(curved)
                XCTAssertEqual(guides.sections.map(\.side), sides)
                XCTAssertEqual(guides.marks.map(\.number), Array(1..<(count + 1)))
                for section in guides.sections {
                    XCTAssertEqual(section.dash != nil, section.side == .behind)
                }
                let boundaries = [0] + marks.map { CGFloat($0) / 100 } + [1]
                for (index, section) in guides.sections.enumerated() {
                    XCTAssertEqual(
                        length(section.points),
                        CGFloat(table.length) * (boundaries[index + 1] - boundaries[index]),
                        accuracy: 1.5)
                }
                // Every section starts where its numbered mark is drawn.
                for (mark, section) in zip(guides.marks, guides.sections.dropFirst()) {
                    XCTAssertLessThan(
                        hypot(
                            mark.point.x - section.points[0].x, mark.point.y - section.points[0].y),
                        2.5)
                }
            }
        }
    }

    func testClosedPathHasOneStartAndNoEndInBothDirections() throws {
        var path = WSSMusicNotesPath.EditorTemplate.ellipsePath.makePath(direction: .forward)
        let first = overlay(path).guides(path)
        XCTAssertEqual(first.endpoints.map(\.isStart), [true])
        path.direction = .reverse
        let second = overlay(path).guides(path)
        XCTAssertEqual(second.endpoints.map(\.isStart), [true])
        XCTAssertEqual(first.endpoints[0].point, second.endpoints[0].point)
        // Counterclockwise from the rightmost point: forward leaves upward on screen.
        XCTAssertFalse(first.arrows.isEmpty)
        let center = CGPoint(x: 256, y: 128)
        func turn(_ arrow: WSSPathGuides.Arrow) -> CGFloat {
            (arrow.center.x - center.x) * arrow.heading.dy
                - (arrow.center.y - center.y) * arrow.heading.dx
        }
        XCTAssertTrue(first.arrows.allSatisfy { turn($0) < 0 })
        XCTAssertTrue(second.arrows.allSatisfy { turn($0) > 0 })
    }

    func testShortPathsSelfCrossingsAndZoomLevels() throws {
        var tiny = straight
        tiny.anchors = [
            .init(position: [0.5, 0.5], incoming: [0.5, 0.5], outgoing: [0.51, 0.5]),
            .init(position: [0.53, 0.5], incoming: [0.52, 0.5], outgoing: [0.53, 0.5]),
        ]
        let short = overlay(tiny, marks: [50], sides: [.inFront, .behind]).guides(tiny)
        XCTAssertTrue(short.arrows.isEmpty)
        XCTAssertEqual(short.endpoints.count, 2)
        XCTAssertFalse(short.endpoints[0].labelRect.intersects(short.endpoints[1].labelRect))

        var loop = straight
        loop.anchors = [
            .init(position: [0.2, 0.2], incoming: [0.2, 0.2], outgoing: [1, 1]),
            .init(position: [0.8, 0.2], incoming: [0, 1], outgoing: [0.8, 0.2]),
        ]
        var previous = 0
        for zoom in [0.25, 1, 4] as [CGFloat] {
            let view = overlay(
                loop, marks: [20, 50, 80], sides: [.inFront, .behind, .inFront, .behind],
                zoom: zoom)
            let guides = view.guides(loop)
            XCTAssertEqual(guides.marks.count, 3)
            XCTAssertEqual(guides.endpoints.count, 2)
            XCTAssertGreaterThanOrEqual(guides.arrows.count, previous)
            XCTAssertLessThanOrEqual(guides.arrows.count, 8)
            previous = guides.arrows.count
            for endpoint in guides.endpoints {
                XCTAssertTrue(view.bounds.contains(endpoint.labelRect), "\(zoom)")
            }
            for arrow in guides.arrows {
                XCTAssertFalse(guides.endpoints.contains { $0.labelRect.contains(arrow.center) })
            }
            if zoom >= 1 {
                let rects = guides.marks.map(\.numberRect) + guides.endpoints.map(\.labelRect)
                for i in rects.indices {
                    for j in rects.indices where j > i {
                        XCTAssertFalse(rects[i].intersects(rects[j]), "\(zoom) \(i) \(j)")
                    }
                }
            }
        }
    }

    func testEndpointLabelsInBothLanguages() {
        for (language, texts) in [("de", ["Start", "Ende"]), ("en", ["Start", "End"])] {
            let view = overlay(straight)
            view.labelLanguage = language
            XCTAssertEqual(view.guides(straight).endpoints.map(\.text), texts)
        }
        for key in [
            "depthChangeHeading", "depthRange", "depthHighlightHint", "depthLineLegend",
            "depthReverseNote", "depthStart",
        ] {
            let de = Localization.string(key: "editor.musicNotes." + key, language: "de")
            let en = Localization.string(key: "editor.musicNotes." + key, language: "en")
            XCTAssertNotEqual(de, en, key)
            XCTAssertNotEqual(de, "Wupsy", key)
        }
    }

    /// Draws every variant once; the picture is attached for a visual check.
    func testDrawsEveryVariant() throws {
        var curved = straight
        curved.anchors = [
            .init(position: [0.08, 0.3], incoming: [0.08, 0.3], outgoing: [0.3, 1]),
            .init(position: [0.92, 0.6], incoming: [0.65, 0], outgoing: [0.92, 0.6]),
        ]
        for editing in [false, true] {
            let view = overlay(
                curved, marks: [30, 60, 80], sides: [.inFront, .behind, .inFront, .behind],
                zoom: 2)
            view.isEditing = editing
            view.selected = editing ? 0 : nil
            view.highlightedMark = 1
            XCTAssertEqual(view.guides(curved).sections.count, 4)
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            if let folder = ProcessInfo.processInfo.environment["WUPSY_PATH_GUIDE_IMAGES"] {
                try data.write(
                    to: URL(fileURLWithPath: folder)
                        .appendingPathComponent("guides-\(editing ? "edit" : "select").png"))
            }
            XCTAssertNil(view.hitTest(CGPoint(x: 100, y: 100)))
        }
    }

    // MARK: Editor

    private func withDocument(
        _ body: (WSSEditorDocument, WSSCanvasScrollView) async throws -> Void
    ) async throws {
        let fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
        let loaded = try await fixtures.project("WSS-Slime-Surface-Flow-Depth-v1")
        let storage = fixtures.helper.root.appendingPathComponent("library.json")
        try JSONEncoder().encode([loaded.handle.wallpaper]).write(to: storage)
        let store = ManagedWallpaperStore(storage: storage)
        let document = WSSEditorDocument(
            project: loaded,
            save: { snapshot in
                let candidate = try await WSSManifestSaveValidator().prepare(
                    snapshot, handle: loaded.handle)
                return try await store.commitWSSManifest(candidate)
            })
        let canvas = WSSCanvasScrollView(document: document)
        canvas.frame = CGRect(x: 0, y: 0, width: 900, height: 600)
        try await body(document, canvas)
        canvas.shutdown()
        document.close()
        await document.waitForDraftCleanup()
        try await fixtures.tearDown()
    }

    func testMusicNotesCanvasFollowsDepthEditsSelectionVisibilityAndUndo() async throws {
        try await withDocument { document, canvas in
            let image = document.identity.layers[0].id
            try document.addMusicNotes()
            let notes = try XCTUnwrap(document.selection?.layer)
            try document.setMusicNotesPathEnabled(true, layer: notes)
            let overlay = canvas.surface.musicNotesPathOverlay
            @MainActor func refresh() {
                canvas.update(document, zoom: nil)
            }
            refresh()
            XCTAssertNotNil(overlay.path)
            XCTAssertTrue(overlay.depthMarks.isEmpty)
            XCTAssertTrue(overlay.depthSides.isEmpty)

            try document.setDepthTarget(image, for: notes)
            try document.changeMusicNotesPlacement(notes, name: "Depth") {
                $0.depth?.start = .behind
                $0.depth?.changes = [.init(position: 40, side: .inFront)]
            }
            refresh()
            XCTAssertEqual(overlay.depthMarks, [40])
            XCTAssertEqual(overlay.depthSides, [.behind, .inFront])
            XCTAssertFalse(overlay.isEditing)
            XCTAssertEqual(overlay.guides(try XCTUnwrap(overlay.path)).endpoints.count, 2)

            try document.changeMusicNotesPlacement(notes, name: "Depth") {
                $0.depth?.changes[0].position = 55
            }
            refresh()
            XCTAssertEqual(overlay.depthMarks, [55])
            document.undoManager.undo()
            refresh()
            XCTAssertEqual(overlay.depthMarks, [40])
            document.undoManager.redo()
            refresh()
            XCTAssertEqual(overlay.depthMarks, [55])

            // The highlight is editor state only.
            let model = document.state.workingModel
            let revision = document.state.workingRevision
            document.highlightedDepthChange = .init(layer: notes, index: 0)
            refresh()
            XCTAssertEqual(overlay.highlightedMark, 0)
            XCTAssertEqual(document.state.workingModel, model)
            XCTAssertEqual(document.state.workingRevision, revision)

            // A changed path shape moves the mark with it.
            let before = overlay.depthMarkPoints(try XCTUnwrap(overlay.path))[0].point
            try document.changeMusicNotesPlacement(notes, name: "Shape") {
                $0.path?.anchors[1].position.y = 0.9
            }
            refresh()
            XCTAssertNotEqual(
                overlay.depthMarkPoints(try XCTUnwrap(overlay.path))[0].point, before)

            // Without a visible target the marks stay, the line stays solid.
            try document.setVisibility(false, layer: image)
            refresh()
            XCTAssertEqual(overlay.depthMarks, [55])
            XCTAssertTrue(overlay.depthSides.isEmpty)
            document.undoManager.undo()

            try document.changeMusicNotesPlacement(notes, name: "Off") {
                $0.depth?.enabled = false
            }
            refresh()
            XCTAssertTrue(overlay.depthMarks.isEmpty)
            XCTAssertTrue(overlay.depthSides.isEmpty)
            document.undoManager.undo()

            // Surface flow keeps its marks and gets the same line styles. The
            // highlight of another layer does not carry over.
            let slime = document.identity.layers[6].id
            document.select(.layer(slime))
            refresh()
            XCTAssertEqual(
                overlay.depthMarks, document.slimeLayer(slime)?.depth?.changes.map(\.position))
            XCTAssertEqual(overlay.depthSides.count, overlay.depthMarks.count + 1)
            XCTAssertNil(overlay.highlightedMark)

            document.select(.layer(image))
            refresh()
            XCTAssertNil(overlay.path)
            XCTAssertTrue(overlay.depthMarks.isEmpty)

            document.select(.layer(notes))
            try document.setVisibility(false, layer: notes)
            refresh()
            XCTAssertNil(overlay.path)
        }
    }

    func testFocusingAPositionFieldHighlightsItsMark() async throws {
        try await withDocument { document, _ in
            let slime = document.identity.layers[6].id
            let host = NSHostingView(
                rootView: WSSSlimeParameterControls(document: document, layer: slime))
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 440, height: 2200),
                styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.orderFrontRegardless()
            defer { window.close() }
            @MainActor func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
            var fields: [NSTextField] = []
            for _ in 0..<100 where fields.count < 4 {
                host.layoutSubtreeIfNeeded()
                fields = all(host).compactMap { $0 as? WSSFocusReportingTextField }
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertEqual(fields.count, 4)
            fields.sort {
                $0.convert($0.bounds, to: nil).midY > $1.convert($1.bounds, to: nil).midY
            }
            let model = document.state.workingModel
            for index in [2, 0] {
                XCTAssertTrue(window.makeFirstResponder(fields[index]))
                for _ in 0..<100 where document.highlightedDepthChange?.index != index {
                    try await Task.sleep(for: .milliseconds(10))
                }
                XCTAssertEqual(
                    document.highlightedDepthChange, .init(layer: slime, index: index))
            }
            XCTAssertEqual(document.state.workingModel, model)
        }
    }
}
