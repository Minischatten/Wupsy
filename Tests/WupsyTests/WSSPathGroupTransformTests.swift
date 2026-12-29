import XCTest
import simd

@testable import Wupsy

/// Whole-path transforms and frame changes of linked paths, through the entry points the
/// inspector buttons (`transformPath`) and the canvas frame (`beginCanvasTransform`,
/// `updateCanvasTransform`, `endCanvasTransform`) call. Synthetic scenes only.
@MainActor final class WSSPathGroupTransformTests: XCTestCase {
    typealias Document = WSSSceneDocumentV1
    typealias Layer = WSSSceneDocumentV1.Layer
    typealias Content = WSSSceneDocumentV1.Layer.Content
    typealias Path = WSSMusicNotesPath
    typealias Transform = WSSSceneDocumentV1.Transform
    typealias Format = WSSPathLinkFormatTests

    let tools = WSSPathGroupToolTests()
    var scenes: WSSPathGroupChangeTests { tools.scenes }

    func linked(_ layer: Layer, _ id: UUID?) -> Layer { scenes.linked(layer, id) }

    /// The changes the inspector offers, with uneven stretching both ways.
    static let changes: [WSSPathTransform] = [
        .move(x: 23.5, y: -11.25), .rotate(degrees: 90), .rotate(degrees: -90),
        .rotate(degrees: 180), .scale(x: 1.25, y: 1.25), .scale(x: 0.8, y: 0.8),
        .scale(x: 1.5, y: 0.75), .scale(x: 0.7, y: 1.3), .mirrorHorizontally, .mirrorVertically,
    ]

    /// A horizontal line through the middle of its frame: a free turn refits a flat
    /// rectangle, so the shortest side decides its height.
    static let straight = Path(
        enabled: true, closed: false, direction: .forward,
        anchors: [
            .init(position: [0.1, 0.5], incoming: [0.1, 0.5], outgoing: [0.3, 0.5]),
            .init(position: [0.9, 0.5], incoming: [0.7, 0.5], outgoing: [0.9, 0.5]),
        ])

    func content(_ editor: WSSEditorDocument, _ index: Int) -> Content {
        editor.state.workingModel.layers[index].content
    }

    /// Each member after a group change is what the same change gives that member alone:
    /// its own direction, places and settings, and the shared geometry.
    func assertLikeSingleChanges(
        _ editor: WSSEditorDocument, _ original: Document, _ members: [Int],
        _ change: WSSPathTransform, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        for member in members {
            let alone = try original.layers[member].content.transformingPath(change)
            XCTAssertEqual(
                content(editor, member), alone, "member \(member), \(change)", file: file,
                line: line)
        }
    }

    // MARK: Inspector transforms

    func testInspectorTransformsFromEveryEffectChangeTheWholeGroupOnce() async throws {
        let id = UUID()
        let layers =
            scenes.individualMembers().map { linked($0, id) } + [
                Format.notes(), Format.particles(),
            ]
        for initiator in 0..<3 {
            try await tools.edit(layers, select: initiator) { editor, ids in
                let original = editor.state.workingModel
                var steps = 0
                for change in Self.changes {
                    let before = editor.state.workingModel
                    try editor.transformPath(change, layer: ids[initiator])
                    steps += 1
                    tools.assertShared(editor, [0, 1, 2])
                    // Uneven stretching moves depth changes and the attached symbol of
                    // every member by the same map, as for a single layer.
                    try assertLikeSingleChanges(editor, before, [0, 1, 2], change)
                    for index in 3..<5 {
                        XCTAssertEqual(
                            editor.state.workingModel.layers[index], original.layers[index])
                    }
                }
                XCTAssertEqual(tools.undoSteps(editor), steps)
                let changed = editor.state.workingModel
                for _ in 0..<steps { editor.undoManager.undo() }
                XCTAssertEqual(editor.state.workingModel, original)
                for _ in 0..<steps { editor.undoManager.redo() }
                XCTAssertEqual(editor.state.workingModel, changed)
            }
        }
    }

    /// Text in a group: every change of the whole path from the inspector and the frame.
    func testTextTurnsAndStretchesWithTheGroup() async throws {
        let id = UUID()
        let layers = [
            linked(scenes.textMember(), id), linked(scenes.individualMembers()[0], id),
            linked(scenes.individualMembers()[2], id),
            linked(scenes.textMember("Zwei", letters: .rigid), id), Format.text(),
        ]
        for initiator in 0..<4 {
            try await tools.edit(layers, select: initiator) { editor, ids in
                let original = editor.state.workingModel
                for change in Self.changes {
                    let before = editor.state.workingModel
                    try editor.transformPath(change, layer: ids[initiator])
                    tools.assertShared(editor, [0, 1, 2, 3])
                    try assertLikeSingleChanges(editor, before, [0, 1, 2, 3], change)
                }
                XCTAssertEqual(tools.undoSteps(editor), Self.changes.count)
                while editor.undoManager.canUndo { editor.undoManager.undo() }
                XCTAssertEqual(editor.state.workingModel, original)

                let base = try frame(content(editor, initiator))
                for (kind, draft) in [
                    (WSSCanvasGesture.Kind.move, { $0.center[0] += 15 }),
                    (.scale(0, independent: true), { $0.scale = [1.4, 0.8] }),
                    (.rotate, { $0.rotation = .pi / 6 }),
                ] as [(WSSCanvasGesture.Kind, (inout Transform) -> Void)] {
                    XCTAssertTrue(editor.beginCanvasTransform(ids[initiator], kind: kind))
                    var transform = base
                    draft(&transform)
                    try editor.updateCanvasTransform(transform)
                    tools.assertShared(editor, [0, 1, 2, 3])
                    if case .scale = kind {
                        for member in 0..<4 {
                            XCTAssertEqual(
                                content(editor, member),
                                try original.layers[member].content.replacingPath(
                                    try XCTUnwrap(original.layers[member].content.storedPath),
                                    region: region(transform), stretched: true))
                        }
                    } else {
                        tools.assertIndividual(editor, original, [0, 1, 2, 3])
                    }
                    editor.endCanvasTransform()
                    XCTAssertEqual(tools.undoSteps(editor), 1)
                    XCTAssertEqual(editor.state.workingModel.layers[4], original.layers[4])
                    editor.undoManager.undo()
                    XCTAssertEqual(editor.state.workingModel, original)
                }
            }
        }
    }

    func testClosedPathsAndSeveralGroups() async throws {
        let first = UUID()
        let second = UUID()
        let layers = [
            linked(Format.notes(Format.closed), first),
            linked(Format.particles(Format.closed), first),
            linked(Format.notes(), second), linked(Format.slime(), second),
        ]
        try await tools.edit(layers, select: 1) { editor, ids in
            let original = editor.state.workingModel
            for change in Self.changes {
                let before = editor.state.workingModel
                try editor.transformPath(change, layer: ids[1])
                tools.assertShared(editor, [0, 1])
                try assertLikeSingleChanges(editor, before, [0, 1], change)
                XCTAssertEqual(geometry(editor, 0)?.closed, true)
                // The other group stays as it was.
                for index in 2..<4 {
                    XCTAssertEqual(editor.state.workingModel.layers[index], original.layers[index])
                }
            }
            try editor.transformPath(.rotate(degrees: 37), layer: ids[3])
            tools.assertShared(editor, [2, 3])
            XCTAssertNotEqual(geometry(editor, 2), original.layers[2].content.linkableGeometry)
        }
    }

    func geometry(_ editor: WSSEditorDocument, _ index: Int) -> WSSPathLink.Geometry? {
        tools.geometry(editor, index)
    }

    /// Hidden members, Linear and free Music Notes and Slime in a falling mode take the
    /// shared geometry and keep everything else, also their free symbol position.
    func testHiddenAndInactiveMembersFollowAndKeepTheirOwnSettings() async throws {
        let id = UUID()
        var hidden = WSSMusicNotesLayer(region: Format.region, path: Format.open)
        hidden.visible = false
        var linear = WSSMusicNotesLayer(region: Format.region, path: Format.open)
        linear.path?.enabled = false
        linear.notes.size = 30
        var free = WSSMusicNotesLayer(region: Format.region, path: Format.open)
        free.placement = .freeSingle
        free.freePosition = [210, 140]
        let layers = [
            linked(Format.particles(), id), linked(Layer(content: .musicNotes(hidden)), id),
            linked(Layer(content: .musicNotes(linear)), id),
            linked(Layer(content: .musicNotes(free)), id),
            linked(Format.slime(flows: false), id),
        ]
        try await tools.edit(layers) { editor, ids in
            let original = editor.state.workingModel
            for change in [
                WSSPathTransform.scale(x: 1.4, y: 0.8), .rotate(degrees: 25), .move(x: -30, y: 12),
            ] {
                try editor.transformPath(change, layer: ids[0])
                tools.assertShared(editor, Array(0..<5))
            }
            tools.assertIndividual(editor, original, Array(0..<5))
            guard case .musicNotes(let kept) = content(editor, 3) else { return XCTFail() }
            XCTAssertEqual(kept.freePosition, [210, 140])
            XCTAssertEqual(kept.placementMode, .freeSingle)
            guard case .musicNotes(let line) = content(editor, 2) else { return XCTFail() }
            XCTAssertEqual(line.path?.enabled, false)
            XCTAssertEqual(line.notes.size, 30)
            XCTAssertEqual(tools.undoSteps(editor), 3)
        }
    }

    /// A free turn refits the rectangle to the largest shortest side any Music Notes
    /// member needs, whichever member is turned; no note size changes.
    func testFreeTurnKeepsTheShortestSideOfTheLargestNotes() async throws {
        let id = UUID()
        var small = WSSMusicNotesLayer(region: Format.region, path: Self.straight)
        small.notes.size = 20
        var large = WSSMusicNotesLayer(region: Format.region, path: Self.straight)
        large.notes.size = 100
        let layers = [
            linked(Layer(content: .musicNotes(small)), id),
            linked(Format.particles(Self.straight), id),
            linked(Layer(content: .musicNotes(large)), id),
        ]
        let needed = Layer(content: .musicNotes(large)).content.shortestSideKeepingNoteSize
        let own = Layer(content: .musicNotes(small)).content.shortestSideKeepingNoteSize
        XCTAssertGreaterThan(needed, own)
        var results: [WSSPathLink.Geometry?] = []
        for initiator in 0..<3 {
            try await tools.edit(layers, select: initiator) { editor, ids in
                let original = editor.state.workingModel
                try editor.transformPath(.rotate(degrees: 30), layer: ids[initiator])
                tools.assertShared(editor, [0, 1, 2])
                let region = try XCTUnwrap(geometry(editor, 0)?.region)
                XCTAssertGreaterThanOrEqual(
                    Double(min(region.width, region.height)), needed - 1e-3)
                // The large notes' own turn gives the same rectangle.
                XCTAssertEqual(
                    geometry(editor, 0),
                    try original.layers[2].content.transformingPath(.rotate(degrees: 30))
                        .linkableGeometry)
                tools.assertIndividual(editor, original, [0, 1, 2])
                results.append(geometry(editor, 0))
            }
        }
        XCTAssertEqual(Set(results.map { "\(String(describing: $0))" }).count, 1)
        // Alone, the small notes keep their own, smaller side.
        let alone = try Layer(content: .musicNotes(small)).content
            .transformingPath(.rotate(degrees: 30)).linkableGeometry?.region
        XCTAssertLessThan(Double(try XCTUnwrap(alone).height), needed)
    }

    // MARK: Refusals

    func testRefusalsChangeNothingAndNameTheCause() async throws {
        let id = UUID()
        let (slime, interval) = try scenes.tightSlime(width: Format.region.width)
        var tight = slime
        tight.name = "Rinnsal"
        let region = try XCTUnwrap(slime.content.linkableGeometry?.region)
        let layers = [
            linked(Format.notes(region: region), id), linked(Format.particles(region: region), id),
            linked(tight, id),
        ]
        try await tools.edit(layers) { editor, ids in
            let original = editor.state.workingModel
            // Geometry: the rectangle beyond 8192 px.
            var error = tools.refusal {
                try editor.transformPath(.scale(x: 30, y: 1), layer: ids[0])
            }
            XCTAssertEqual(error?.rejection.cause, .geometry(.region))
            XCTAssertTrue(
                error?.localized(language: "de").contains(
                    WSSPathGroupToolTests.text("shared", "de")) == true)
            // The Slime interval: a longer path needs a longer interval, never adjusted.
            error = tools.refusal { try editor.transformPath(.scale(x: 2, y: 2), layer: ids[1]) }
            XCTAssertEqual(error?.rejection.cause, .effect)
            XCTAssertEqual(error?.names, ["Rinnsal"])
            XCTAssertEqual(editor.state.workingModel, original)
            guard case .slime(let kept) = content(editor, 2) else { return XCTFail() }
            XCTAssertEqual(kept.configuration.dropInterval, interval)
            XCTAssertFalse(editor.undoManager.canUndo)
            // Shorter is fine.
            try editor.transformPath(.scale(x: 0.8, y: 0.8), layer: ids[1])
            tools.assertShared(editor, [0, 1, 2])
        }
    }

    func testSharedSlimeBudgetRefusesAsSharedCause() async throws {
        func capacity(_ change: WSSPathTransform, width: Float) throws -> Int? {
            let (layer, _) = try scenes.tightSlime(width: width, interval: 2)
            guard case .slime(let slime) = try layer.content.transformingPath(change) else {
                return nil
            }
            return try? slime.flowCapacity()
        }
        var found: (width: Float, change: WSSPathTransform)?
        search: for width in stride(from: Float(100), through: 4000, by: 10)
        where try capacity(.move(x: 0, y: 0), width: width) == 6 {
            for factor in stride(from: 1.05, through: 3, by: 0.05) {
                let change = WSSPathTransform.scale(x: factor, y: 1)
                if try capacity(change, width: width) == 7 {
                    found = (width, change)
                    break search
                }
            }
        }
        let (width, change) = try XCTUnwrap(found)
        let id = UUID()
        let layers = try (0..<5).map { _ in
            linked(try scenes.tightSlime(width: width, interval: 2).0, id)
        }
        try await tools.edit(layers, select: 2) { editor, ids in
            let original = editor.state.workingModel
            let error = tools.refusal { try editor.transformPath(change, layer: ids[2]) }
            XCTAssertEqual(error?.rejection.cause, .scene)
            XCTAssertEqual(error?.names, [])
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertFalse(editor.undoManager.canUndo)
        }
    }

    // MARK: Canvas frame

    func frame(_ content: Content) throws -> Transform {
        switch content {
        case .musicNotes(let notes): return notes.canvasTransform
        case .particles(let particles): return try XCTUnwrap(particles.canvasTransform)
        case .slime(let slime): return slime.editingTransform
        case .text(let text): return text.canvasTransform
        default: throw XCTSkip("no frame")
        }
    }

    func region(_ transform: Transform) -> Document.Region {
        let width = transform.size[0] * transform.scale[0]
        let height = transform.size[1] * transform.scale[1]
        return .init(
            x: transform.center[0] - width / 2, y: transform.center[1] - height / 2,
            width: width, height: height)
    }

    /// Moving, freely and proportionally scaling and turning the frame on the canvas,
    /// from every effect: every draft is the whole group, places move once from the
    /// start of the gesture, one Undo step, Escape restores everything.
    func testCanvasFrameGesturesMoveTheWholeGroup() async throws {
        let id = UUID()
        let layers = scenes.individualMembers().map { linked($0, id) } + [Format.notes()]
        for initiator in 0..<3 {
            try await tools.edit(layers, select: initiator) { editor, ids in
                let original = editor.state.workingModel
                let start = try frame(original.layers[initiator].content)
                let path = try XCTUnwrap(original.layers[initiator].content.storedPath)
                var steps = 0
                @MainActor func gesture(
                    _ kind: WSSCanvasGesture.Kind, _ drafts: [(inout Transform) -> Void],
                    cancel: Bool = false
                ) throws -> Transform {
                    let base = try frame(content(editor, initiator))
                    XCTAssertTrue(editor.beginCanvasTransform(ids[initiator], kind: kind))
                    var last = base
                    for draft in drafts {
                        var transform = base
                        draft(&transform)
                        try editor.updateCanvasTransform(transform)
                        tools.assertShared(editor, [0, 1, 2])
                        last = transform
                    }
                    editor.endCanvasTransform(cancel: cancel)
                    if !cancel { steps += 1 }
                    return last
                }
                // Move.
                var before = editor.state.workingModel
                var final = try gesture(
                    .move,
                    [
                        { $0.center[0] += 15 },
                        { $0.center = [$0.center[0] + 40, $0.center[1] - 12] },
                    ])
                for member in 0..<3 {
                    XCTAssertEqual(
                        geometry(editor, member)?.region, region(final), "move \(member)")
                }
                tools.assertIndividual(editor, before, [0, 1, 2])
                XCTAssertEqual(editor.state.workingModel.layers[3], original.layers[3])

                // Free scaling through two drafts: places move once, from the start.
                before = editor.state.workingModel
                final = try gesture(
                    .scale(0, independent: true),
                    [{ $0.scale = [1.2, 0.9] }, { $0.scale = [1.5, 0.75] }])
                for member in 0..<3 {
                    let alone = try before.layers[member].content.replacingPath(
                        try XCTUnwrap(before.layers[member].content.storedPath),
                        region: region(final), stretched: true)
                    XCTAssertEqual(content(editor, member), alone, "stretch \(member)")
                }

                // Proportional scaling.
                before = editor.state.workingModel
                final = try gesture(.scale(2, independent: false), [{ $0.scale = [0.9, 0.9] }])
                for member in 0..<3 {
                    XCTAssertEqual(geometry(editor, member)?.region, region(final))
                }
                tools.assertIndividual(editor, before, [0, 1, 2])

                // Turning, from the start of the gesture.
                before = editor.state.workingModel
                _ = try gesture(.rotate, [{ $0.rotation = 0.2 }, { $0.rotation = .pi / 6 }])
                // The rectangle the Music Notes member's own turn gives (its shortest
                // side is the one the group needs), the rest of every member unchanged.
                let turned = Double(Float.pi / 6) * 180 / .pi
                XCTAssertEqual(
                    geometry(editor, initiator),
                    try before.layers[0].content.transformingPath(.rotate(degrees: turned))
                        .linkableGeometry)
                tools.assertIndividual(editor, before, [0, 1, 2])

                // Escape after several drafts restores every member.
                before = editor.state.workingModel
                _ = try gesture(
                    .scaleEdge(1), [{ $0.scale = [1.3, 1.1] }, { $0.center[0] += 5 }], cancel: true)
                XCTAssertEqual(editor.state.workingModel, before)

                // A draft beyond the limits keeps the last valid one.
                before = editor.state.workingModel
                let base = try frame(content(editor, initiator))
                XCTAssertTrue(editor.beginCanvasTransform(ids[initiator], kind: .scaleEdge(1)))
                var valid = base
                valid.scale = [1.1, 1.0]
                try editor.updateCanvasTransform(valid)
                let kept = editor.state.workingModel
                var refused = base
                refused.scale = [40, 1]
                // The frame's own limit refuses it before the group is asked.
                XCTAssertThrowsError(try editor.updateCanvasTransform(refused))
                XCTAssertEqual(editor.state.workingModel, kept)
                editor.endCanvasTransform()
                steps += 1
                tools.assertShared(editor, [0, 1, 2])

                // One Undo step per gesture, back to the start.
                XCTAssertEqual(tools.undoSteps(editor), steps)
                let changed = editor.state.workingModel
                for _ in 0..<steps { editor.undoManager.undo() }
                XCTAssertEqual(editor.state.workingModel, original)
                for _ in 0..<steps { editor.undoManager.redo() }
                XCTAssertEqual(editor.state.workingModel, changed)
                _ = (start, path)
            }
        }
    }

    /// A gesture that comes back to where it began, or is refused at once, leaves no
    /// Undo step; a free symbol moves alone.
    func testUnchangedAndIndividualCanvasGestures() async throws {
        // A frame with exact numbers, so that moving back gives the same rectangle.
        let exact = Document.Region(x: 40, y: 20, width: 400, height: 240)
        let id = UUID()
        var free = WSSMusicNotesLayer(region: exact, path: Format.open)
        free.placement = .freeSingle
        free.freePosition = [100, 90]
        let layers = [
            linked(Format.notes(region: exact), id), linked(Format.particles(region: exact), id),
            linked(Layer(content: .musicNotes(free)), id),
        ]
        try await tools.edit(layers) { editor, ids in
            let original = editor.state.workingModel
            let base = try frame(original.layers[0].content)
            XCTAssertTrue(editor.beginCanvasTransform(ids[0], kind: .move))
            var moved = base
            moved.center[0] += 30
            try editor.updateCanvasTransform(moved)
            tools.assertShared(editor, [0, 1, 2])
            try editor.updateCanvasTransform(base)
            editor.endCanvasTransform()
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertFalse(editor.undoManager.canUndo)
            // The free symbol moves alone; the shared frame stays.
            editor.select(.layer(ids[2]))
            let symbol = try frame(original.layers[2].content)
            XCTAssertTrue(editor.beginCanvasTransform(ids[2], kind: .move))
            var shifted = symbol
            shifted.center = [symbol.center[0] + 20, symbol.center[1] + 10]
            try editor.updateCanvasTransform(shifted)
            editor.endCanvasTransform()
            guard case .musicNotes(let after) = content(editor, 2) else { return XCTFail() }
            XCTAssertEqual(after.freePosition, [120, 100])
            for index in 0..<3 {
                XCTAssertEqual(
                    geometry(editor, index), original.layers[index].content.linkableGeometry)
            }
            for index in 0..<2 {
                XCTAssertEqual(editor.state.workingModel.layers[index], original.layers[index])
            }
            XCTAssertEqual(tools.undoSteps(editor), 1)
        }
        // Refused at once: the longer path breaks the Slime interval.
        let (slime, interval) = try scenes.tightSlime(width: Format.region.width)
        let region = try XCTUnwrap(slime.content.linkableGeometry?.region)
        try await tools.edit([linked(Format.notes(region: region), id), linked(slime, id)]) {
            editor, ids in
            let original = editor.state.workingModel
            let base = try frame(original.layers[0].content)
            XCTAssertTrue(editor.beginCanvasTransform(ids[0], kind: .scale(0, independent: false)))
            var larger = base
            larger.scale = [2, 2]
            XCTAssertThrowsError(try editor.updateCanvasTransform(larger)) {
                XCTAssertEqual(($0 as? WSSPathGroupRefusal)?.rejection.cause, .effect)
            }
            editor.endCanvasTransform()
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertFalse(editor.undoManager.canUndo)
            guard case .slime(let kept) = content(editor, 1) else { return XCTFail() }
            XCTAssertEqual(kept.configuration.dropInterval, interval)
        }
    }

    // MARK: Unlinked paths

    func testUnlinkedPathsKeepTheirSingleLayerTransforms() async throws {
        let layers = scenes.individualMembers() + [Format.notes()]
        try await tools.edit(layers) { editor, ids in
            for index in 0..<3 {
                editor.select(.layer(ids[index]))
                for change in Self.changes {
                    let before = editor.state.workingModel
                    try editor.transformPath(change, layer: ids[index])
                    var expected = before
                    expected.layers[index].content = try before.layers[index].content
                        .transformingPath(change)
                    XCTAssertEqual(editor.state.workingModel, expected, "\(index) \(change)")
                }
            }
            // Canvas scaling of one layer leaves the others.
            editor.select(.layer(ids[1]))
            let before = editor.state.workingModel
            var transform = try frame(before.layers[1].content)
            XCTAssertTrue(editor.beginCanvasTransform(ids[1], kind: .scaleEdge(1)))
            transform.scale = [1.3, 0.8]
            try editor.updateCanvasTransform(transform)
            editor.endCanvasTransform()
            for index in [0, 2, 3] {
                XCTAssertEqual(editor.state.workingModel.layers[index], before.layers[index])
            }
        }
    }
}
