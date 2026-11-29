import XCTest
import simd

@testable import Wupsy

/// The open arc path template of Slime surface flow.
@MainActor final class WSSSlimeOpenArcTests: XCTestCase {
    private typealias Template = WSSMusicNotesPath.EditorTemplate

    private func layer(width: Float = 800, height: Float = 400) -> WSSSlimeLayer {
        var layer = WSSSlimeLayer(transform: .init(center: [100, 100], size: [32, 32]))
        layer.configuration.mode = .surfaceFlow
        layer.configuration.flowSpeed = 200
        layer.configuration.segmentLength = 120
        layer.flowRegion = .init(x: 100, y: 100, width: width, height: height)
        layer.path = Template.openArc.makePath(
            direction: .forward, in: SIMD2(Double(width), Double(height)))
        return layer
    }

    func testThreeQuarterCircleWithTwoSeparateEnds() throws {
        for (width, height): (Float, Float) in [(800, 400), (300, 900), (500, 500)] {
            let value = layer(width: width, height: height)
            let path = try XCTUnwrap(value.path)
            XCTAssertFalse(path.closed)
            XCTAssertEqual(path.anchors.count, 4)
            XCTAssertEqual(path.anchors[0].incoming, path.anchors[0].position)
            XCTAssertEqual(path.anchors[3].outgoing, path.anchors[3].position)
            XCTAssertNoThrow(try value.validateFlowGeometry())
            let course = try value.flow(canvasHeight: 1000).course
            let radius = 0.4 * min(width, height)
            let center = SIMD2<Float>(100 + width / 2, 1000 - 100 - height / 2)
            XCTAssertEqual(course.length, 1.5 * .pi * radius, accuracy: radius * 0.003)
            for step in 0...48 {
                let point = course.sample(at: course.length * Float(step) / 48).position
                XCTAssertEqual(simd_distance(point, center), radius, accuracy: radius * 0.003)
            }
            // From the right, over the top and the left, to the bottom.
            let ends = [
                (0.0, SIMD2<Float>(radius, 0)), (1.0 / 3, SIMD2(0, -radius)),
                (2.0 / 3, SIMD2(-radius, 0)), (1.0, SIMD2(0, radius)),
            ]
            for (fraction, offset) in ends {
                let point = course.sample(at: course.length * Float(fraction)).position
                XCTAssertLessThan(simd_distance(point, center + offset), 1.5, "\(fraction)")
            }
        }
        // The straight line stays the one that is created on its own.
        var created = WSSSlimeLayer(transform: .init(center: [100, 100], size: [32, 32]))
        created.prepareSurfaceFlow(
            canvas: try JSONDecoder().decode(
                WSSSceneDocumentV1.Canvas.self, from: Data(#"{"width":640,"height":360}"#.utf8)))
        XCTAssertEqual(created.path, .editorDefault)
        XCTAssertEqual(layer().pathTemplates, [.straightPath, .openArc])
        let notes = WSSMusicNotesLayer(
            region: .init(x: 0, y: 0, width: 100, height: 100), path: .editorDefault)
        XCTAssertEqual(notes.pathTemplates, [.straightPath, .ellipsePath])
        for language in ["de", "en"] {
            let name = Localization.string(key: "editor.musicNotes.openArc", language: language)
            XCTAssertEqual(name, language == "de" ? "Offener Bogen" : "Open arc")
        }
    }

    func testFlowFunctionsWorkOnTheArc() throws {
        for reverse in [false, true] {
            var value = layer()
            value.path?.direction = reverse ? .reverse : .forward
            var perspective = WSSPathPerspective()
            perspective.enabled = true
            value.perspective = perspective
            value.configuration.perspectiveAttenuation = reverse
            value.configuration.flowEnd = .drip
            value.configuration.distance = 150
            value.configuration.timing = .fixedInterval
            value.configuration.sizeVariation = 0.3
            value.configuration.variationSeed = 8
            let flow = try value.flow(canvasHeight: 1000)
            value.configuration.dropInterval = value.minimumFlowInterval(
                lifetime: flow.budgetWindow)
            XCTAssertNoThrow(
                try WSSScene(width: 1000, height: 1000, layers: [.slime(value)]).validate())
            // The drop leaves the actual end: the bottom, or the right when reversed.
            let end = flow.course.sample(at: flow.course.length).position
            XCTAssertLessThan(
                simd_distance(end, reverse ? SIMD2(660, 700) : SIMD2(500, 860)), 1.5)
            let drop = flow.frame(at: flow.release + 0.6)
            XCTAssertTrue(drop.capsules.allSatisfy { $0.a.y > end.y })
            var most = 0
            for time in stride(from: 0.0, to: 20, by: 0.23) {
                let frames = try value.flowFrames(at: time, canvasHeight: 1000)
                most = max(most, frames.count)
                XCTAssertEqual(try value.flowFrames(at: time, canvasHeight: 1000), frames)
            }
            XCTAssertGreaterThan(most, 3)
            var still = value
            still.configuration.flowSpeed = 0
            still.showsExamplePoses = true
            XCTAssertEqual(try still.flowFrames(at: 0, canvasHeight: 1000).count, 3)
            value.configuration.flowEnd = .shrink
            XCTAssertFalse(try value.flowFrames(at: 5, canvasHeight: 1000).isEmpty)
        }
    }

    func testEditorAppliesEditsUndoesAndSaves() async throws {
        let fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
        let loaded = try await fixtures.project("WSS-Slime-Surface-Flow-Perspective-v1")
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
        let id = document.identity.layers[1].id
        let original = try XCTUnwrap(document.slimeLayer(id))
        XCTAssertThrowsError(try document.applyMusicNotesPathTemplate(.ellipsePath, layer: id))
        try document.applyMusicNotesPathTemplate(.openArc, layer: id)
        let arc = try XCTUnwrap(document.slimeLayer(id))
        let region = try XCTUnwrap(original.flowRegion)
        XCTAssertEqual(
            arc.path,
            Template.openArc.makePath(
                direction: original.path!.direction,
                in: SIMD2(Double(region.width), Double(region.height))))
        XCTAssertEqual(arc.perspective, original.perspective)
        document.undoManager.undo()
        XCTAssertEqual(document.slimeLayer(id), original)
        document.undoManager.redo()
        XCTAssertEqual(document.slimeLayer(id), arc)

        // The shared editing works on it like on any open path.
        document.select(.layer(id))
        document.beginMusicNotesPathEditing(id)
        try document.insertMusicNotesPathAnchor(segment: 1, fraction: 0.5)
        XCTAssertEqual(document.slimeLayer(id)?.path?.anchors.count, 5)
        try document.removeMusicNotesPathAnchor()
        try document.changeMusicNotesPath(id, name: "Direction") { $0?.direction = .reverse }
        XCTAssertEqual(document.slimeLayer(id)?.path?.direction, .reverse)
        XCTAssertEqual(document.slimeLayer(id)?.path?.closed, false)
        document.leaveMusicNotesPathEditing(restoreTransform: true)
        let edited = try XCTUnwrap(document.slimeLayer(id))
        try document.applyMusicNotesPathTemplate(.openArc, layer: id)
        XCTAssertEqual(document.slimeLayer(id)?.path?.direction, .reverse)
        document.undoManager.undo()
        XCTAssertEqual(document.slimeLayer(id), edited)

        let saved = await document.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(loaded.handle.wallpaper)
        XCTAssertEqual(reopened.document, document.state.workingModel)
        await document.waitForPreview()
        XCTAssertTrue(document.previewIsCurrent)
        document.close()
        await document.waitForDraftCleanup()
        try await fixtures.tearDown()
    }
}
