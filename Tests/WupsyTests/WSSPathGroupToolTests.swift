import XCTest
import simd

@testable import Wupsy

/// The path tools and gestures of the editor on linked paths, through the entry points
/// the canvas and the inspector call. Synthetic scenes only.
@MainActor final class WSSPathGroupToolTests: XCTestCase {
    typealias Document = WSSSceneDocumentV1
    typealias Layer = WSSSceneDocumentV1.Layer
    typealias Content = WSSSceneDocumentV1.Layer.Content
    typealias Path = WSSMusicNotesPath
    typealias Format = WSSPathLinkFormatTests

    let scenes = WSSPathGroupChangeTests()

    func linked(_ layer: Layer, _ id: UUID?) -> Layer { scenes.linked(layer, id) }

    /// Opens the scene in an editor and selects the layer at `index`.
    func edit(
        _ layers: [Layer], select index: Int = 0,
        _ body: (WSSEditorDocument, [WSSLayerID]) async throws -> Void
    ) async throws {
        try await scenes.withDocument(try scenes.scene(layers)) { editor in
            let ids = editor.identity.layers.map(\.id)
            editor.select(.layer(ids[index]))
            try await body(editor, ids)
        }
    }

    func geometry(_ editor: WSSEditorDocument, _ index: Int) -> WSSPathLink.Geometry? {
        editor.state.workingModel.layers[index].content.linkableGeometry
    }

    func assertShared(
        _ editor: WSSEditorDocument, _ members: [Int], file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let first = geometry(editor, members[0])
        XCTAssertNotNil(first, file: file, line: line)
        for index in members.dropFirst() {
            XCTAssertEqual(geometry(editor, index), first, "layer \(index)", file: file, line: line)
        }
        XCTAssertNoThrow(try editor.state.workingModel.scene(), file: file, line: line)
        // Saved and loaded again, the group still holds.
        XCTAssertNoThrow(
            try Document.decode(data: editor.state.workingModel.encoded()).scene(),
            file: file, line: line)
    }

    /// Everything but the shared geometry is as in `original`.
    func assertIndividual(
        _ editor: WSSEditorDocument, _ original: Document, _ members: [Int],
        file: StaticString = #filePath, line: UInt = #line
    ) {
        for index in members {
            let now = editor.state.workingModel.layers[index]
            XCTAssertEqual(
                scenes.restoringGeometry(now.content, from: original.layers[index].content),
                original.layers[index].content, "layer \(index)", file: file, line: line)
            XCTAssertEqual(now.pathLink, original.layers[index].pathLink, file: file, line: line)
            XCTAssertEqual(now.name, original.layers[index].name, file: file, line: line)
        }
    }

    func undoSteps(_ editor: WSSEditorDocument) -> Int {
        var count = 0
        while editor.undoManager.canUndo {
            editor.undoManager.undo()
            count += 1
        }
        for _ in 0..<count { editor.undoManager.redo() }
        return count
    }

    /// Waits for the draft task of a gesture.
    func settle(_ editor: WSSEditorDocument, until condition: () -> Bool) async throws {
        for _ in 0..<300 {
            if condition(), editor.musicNotesPathPreviewTask == nil { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("draft not settled")
    }

    func refusal(_ body: () throws -> Void) -> WSSPathGroupRefusal? {
        do {
            try body()
            XCTFail("accepted")
        } catch let error as WSSPathGroupRefusal {
            return error
        } catch {
            XCTFail("unexpected \(error)")
        }
        return nil
    }

    // MARK: Canvas gestures

    func testAnchorAndGripGesturesMoveEveryMemberWithOneUndo() async throws {
        let id = UUID()
        let layers = scenes.individualMembers().map { linked($0, id) } + [Format.notes()]
        for initiator in 0..<3 {
            try await edit(layers, select: initiator) { editor, ids in
                let original = editor.state.workingModel
                editor.beginMusicNotesPathEditing(ids[initiator])
                XCTAssertEqual(editor.musicNotesPathEditLayer, ids[initiator])
                for handle in [Path.Handle.anchor(1), .outgoing(0), .incoming(2)] {
                    let before = editor.state.workingModel
                    XCTAssertTrue(editor.beginMusicNotesPathGesture(handle))
                    editor.dragMusicNotesPath(by: [0.05, -0.04])
                    try await settle(editor) { editor.state.workingModel != before }
                    // The draft is installed for the whole group without an Undo step.
                    assertShared(editor, [0, 1, 2])
                    XCTAssertEqual(editor.state.workingModel.layers[3], original.layers[3])
                    editor.dragMusicNotesPath(by: [0.08, -0.06])
                    try await settle(editor) {
                        editor.state.workingModel.layers[initiator].content.storedPath
                            == editor.musicNotesPathGesture?.draft
                    }
                    assertShared(editor, [0, 1, 2])
                    XCTAssertTrue(editor.finishMusicNotesPathGesture())
                }
                assertIndividual(editor, original, [0, 1, 2])
                XCTAssertEqual(undoSteps(editor), 3)
                let changed = editor.state.workingModel
                editor.undoManager.undo()
                editor.undoManager.undo()
                editor.undoManager.undo()
                XCTAssertEqual(editor.state.workingModel, original)
                for _ in 0..<3 { editor.undoManager.redo() }
                XCTAssertEqual(editor.state.workingModel, changed)
            }
        }
    }

    func testRefusedDraftKeepsTheLastValidGroupShape() async throws {
        let id = UUID()
        let layers = [linked(Format.notes(), id), linked(Format.particles(), id)]
        try await edit(layers, select: 1) { editor, ids in
            let original = editor.state.workingModel
            editor.beginMusicNotesPathEditing(ids[1])
            XCTAssertTrue(editor.beginMusicNotesPathGesture(.anchor(1)))
            editor.dragMusicNotesPath(by: [0.04, 0.02])
            try await settle(editor) { editor.state.workingModel != original }
            let valid = editor.state.workingModel
            assertShared(editor, [0, 1])
            // Onto the neighbour: too close, never installed.
            let start = try XCTUnwrap(Format.open.anchors.first?.position)
            editor.dragMusicNotesPath(by: start - Format.open.anchors[1].position)
            try await Task.sleep(for: .milliseconds(150))
            try await settle(editor) { true }
            XCTAssertEqual(editor.state.workingModel, valid)
            XCTAssertTrue(editor.finishMusicNotesPathGesture())
            XCTAssertEqual(editor.state.workingModel, valid)
            // The notice explains why, for the group, without a dialog.
            let notice = try XCTUnwrap(editor.visiblePathGestureNotice)
            XCTAssertTrue(notice.message.contains(Self.current("shared")), notice.message)
            XCTAssertEqual(undoSteps(editor), 1)
            editor.undoManager.undo()
            XCTAssertEqual(editor.state.workingModel, original)
        }
    }

    func testEscapeRestoresTheWholeModelAndRefusedGesturesLeaveNoUndo() async throws {
        let id = UUID()
        let layers = scenes.individualMembers().map { linked($0, id) }
        try await edit(layers, select: 2) { editor, ids in
            let original = editor.state.workingModel
            editor.beginMusicNotesPathEditing(ids[2])
            // Escape after valid drafts.
            XCTAssertTrue(editor.beginMusicNotesPathGesture(.anchor(1)))
            editor.dragMusicNotesPath(by: [0.05, 0.05])
            try await settle(editor) { editor.state.workingModel != original }
            XCTAssertTrue(editor.cancelTransformInteraction())
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertFalse(editor.undoManager.canUndo)
            // Unchanged: no Undo.
            XCTAssertTrue(editor.beginMusicNotesPathGesture(.anchor(0)))
            XCTAssertTrue(editor.finishMusicNotesPathGesture())
            XCTAssertFalse(editor.undoManager.canUndo)
            // Only refused drafts: nothing installed, no Undo.
            XCTAssertTrue(editor.beginMusicNotesPathGesture(.anchor(1)))
            editor.dragMusicNotesPath(
                by: Format.open.anchors[0].position - Format.open.anchors[1].position)
            try await Task.sleep(for: .milliseconds(150))
            try await settle(editor) { true }
            XCTAssertTrue(editor.finishMusicNotesPathGesture())
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertFalse(editor.undoManager.canUndo)
            XCTAssertNotNil(editor.visiblePathGestureNotice)
        }
    }

    // MARK: Inspector tools

    func testAnchorToolsTemplatesAndPathTypeChangeTheGroup() async throws {
        let a = UUID()
        let b = UUID()
        let layers = [
            linked(scenes.individualMembers()[0], a), linked(Format.slime(), b),
            linked(scenes.individualMembers()[1], a), linked(Format.notes(), b),
            linked(Format.particles(Format.closed), nil),
        ]
        for initiator in [0, 2] {
            try await edit(layers, select: initiator) { editor, ids in
                let original = editor.state.workingModel
                let id = ids[initiator]
                editor.beginMusicNotesPathEditing(id)
                // Each change that changes anything is exactly one Undo step.
                var steps = 0
                @MainActor func step(_ body: () throws -> Void) rethrows {
                    let before = editor.state.workingModel
                    try body()
                    if editor.state.workingModel != before { steps += 1 }
                    XCTAssertEqual(undoSteps(editor), steps)
                }
                try step { try editor.insertMusicNotesPathAnchor(segment: 0, fraction: 0.5) }
                XCTAssertEqual(geometry(editor, 0)?.anchors.count, 4)
                assertShared(editor, [0, 2])
                editor.musicNotesPathAnchor = 1
                try step { try editor.smoothMusicNotesPathAnchor(on: id) }
                assertShared(editor, [0, 2])
                if editor.musicNotesPathEditLayer != id { editor.beginMusicNotesPathEditing(id) }
                editor.musicNotesPathAnchor = 1
                try step { try editor.removeMusicNotesPathAnchor() }
                XCTAssertEqual(geometry(editor, 2)?.anchors.count, 3)
                XCTAssertEqual(editor.pathTemplates(id), editor.pathLayer(id)?.pathTemplates)
                try step { try editor.applyMusicNotesPathTemplate(.ellipsePath, layer: id) }
                XCTAssertEqual(geometry(editor, 0)?.closed, true)
                assertShared(editor, [0, 2])
                try step {
                    try editor.changeMusicNotesPath(id, name: "Open") {
                        try $0?.setClosed(false, in: editor.pathLayer(id)!.region)
                    }
                }
                XCTAssertEqual(geometry(editor, 2)?.closed, false)
                assertShared(editor, [0, 2])
                try step { try editor.applyMusicNotesPathTemplate(.straightPath, layer: id) }
                assertShared(editor, [0, 2])
                // Direction stays with the edited member alone.
                try step {
                    try editor.changeMusicNotesPath(id, name: "Direction") {
                        let reversed = $0?.direction == .forward
                        $0?.direction = reversed ? .reverse : .forward
                    }
                }
                XCTAssertNotEqual(
                    editor.state.workingModel.layers[initiator].content.storedPath?.direction,
                    original.layers[initiator].content.storedPath?.direction)
                XCTAssertEqual(
                    editor.state.workingModel.layers[2 - initiator].content.storedPath?.direction,
                    original.layers[2 - initiator].content.storedPath?.direction)
                // The other group and the unlinked layer never moved.
                for index in [1, 3, 4] {
                    XCTAssertEqual(editor.state.workingModel.layers[index], original.layers[index])
                }
                assertIndividual(editor, original, [2 - initiator])
                XCTAssertGreaterThanOrEqual(steps, 6)
                while editor.undoManager.canUndo { editor.undoManager.undo() }
                XCTAssertEqual(editor.state.workingModel, original)
            }
        }
    }

    /// Text as the edited layer and as a follower: gesture, insert, smooth, template, pen.
    func testTextUsesEveryToolWithTheGroup() async throws {
        let id = UUID()
        let layers = [
            linked(scenes.textMember(letters: .rigid), id),
            linked(scenes.individualMembers()[0], id), linked(scenes.textMember("Zwei"), id),
            Format.text(),
        ]
        for initiator in 0..<3 {
            try await edit(layers, select: initiator) { editor, ids in
                let original = editor.state.workingModel
                let layer = ids[initiator]
                editor.beginMusicNotesPathEditing(layer)
                XCTAssertTrue(editor.beginMusicNotesPathGesture(.anchor(1)))
                editor.dragMusicNotesPath(by: [0.05, -0.04])
                try await settle(editor) { editor.state.workingModel != original }
                assertShared(editor, [0, 1, 2])
                editor.finishMusicNotesPathGesture()
                try editor.insertMusicNotesPathAnchor(segment: 0, fraction: 0.5)
                XCTAssertEqual(geometry(editor, 2 - initiator)?.anchors.count, 4)
                editor.musicNotesPathAnchor = 1
                XCTAssertTrue(editor.canSmoothMusicNotesPathAnchor(on: layer))
                let rough = editor.state.workingModel
                editor.musicNotesPathAnchor = 2
                try editor.smoothMusicNotesPathAnchor(on: layer)
                XCTAssertNotEqual(editor.state.workingModel, rough)
                assertShared(editor, [0, 1, 2])
                assertIndividual(editor, original, [0, 1, 2])
                try editor.applyMusicNotesPathTemplate(.ellipsePath, layer: layer)
                XCTAssertEqual(geometry(editor, 1)?.closed, true)
                assertShared(editor, [0, 1, 2])
                assertIndividual(editor, original, [0, 1, 2].filter { $0 != initiator })
                XCTAssertEqual(editor.state.workingModel.layers[3], original.layers[3])
                XCTAssertEqual(undoSteps(editor), 4)
                while editor.undoManager.canUndo { editor.undoManager.undo() }
                XCTAssertEqual(editor.state.workingModel, original)

                editor.beginPathDrawing(layer, extending: true)
                editor.choosePathDrawingEnd(atStart: false)
                XCTAssertEqual(editor.pathDrawing?.add([630, 350]), .added)
                let drawing = try XCTUnwrap(editor.pathDrawing)
                let result = try drawing.result(closed: false)
                let map = try XCTUnwrap(drawing.positionMap(to: result.path, in: result.region))
                XCTAssertTrue(editor.finishPathDrawing())
                XCTAssertEqual(
                    editor.state.workingModel,
                    original.replacingPathGeometryForTest(
                        result, places: map, members: [0, 1, 2], edited: initiator))
                guard case .text(let text) = editor.state.workingModel.layers[0].content
                else { return XCTFail() }
                XCTAssertLessThan(text.motion.position, 35)
                XCTAssertEqual(undoSteps(editor), 1)
            }
        }
    }

    func testHiddenAndInactiveMembersFollowTheTools() async throws {
        let id = UUID()
        var linear = Format.open
        linear.enabled = false
        var hidden = WSSParticlesLayer()
        hidden.source = .bezier(region: Format.region, path: Format.open)
        hidden.visible = false
        let layers = [
            linked(Format.notes(), id), linked(Format.notes(linear), id),
            linked(Layer(content: .particles(hidden)), id),
            linked(Format.slime(Format.open, flows: false), id),
        ]
        try await edit(layers) { editor, ids in
            let original = editor.state.workingModel
            editor.beginMusicNotesPathEditing(ids[0])
            try editor.insertMusicNotesPathAnchor(segment: 1, fraction: 0.25)
            assertShared(editor, [0, 1, 2, 3])
            XCTAssertTrue(editor.beginMusicNotesPathGesture(.outgoing(1)))
            editor.dragMusicNotesPath(by: [0.03, 0.03])
            let before = editor.state.workingModel
            try await settle(editor) { editor.state.workingModel != before }
            editor.finishMusicNotesPathGesture()
            assertShared(editor, [0, 1, 2, 3])
            assertIndividual(editor, original, [1, 2, 3])
            XCTAssertEqual(geometry(editor, 1)?.anchors.count, 4)
            XCTAssertEqual(
                editor.state.workingModel.layers[1].content.storedPath?.enabled, false)
        }
    }

    // MARK: Pen

    func testPenExtensionMovesEveryMembersPlacesByTheSameMap() async throws {
        let id = UUID()
        let layers = scenes.individualMembers().map { linked($0, id) }
        for initiator in 0..<3 {
            try await edit(layers, select: initiator) { editor, ids in
                let original = editor.state.workingModel
                editor.beginPathDrawing(ids[initiator], extending: true)
                editor.choosePathDrawingEnd(atStart: initiator == 1)
                // Beyond the rectangle, so that it grows as well.
                XCTAssertEqual(editor.pathDrawing?.add([630, 350]), .added)
                let drawing = try XCTUnwrap(editor.pathDrawing)
                let result = try drawing.result(closed: false)
                let map = try XCTUnwrap(drawing.positionMap(to: result.path, in: result.region))
                XCTAssertTrue(editor.finishPathDrawing())
                XCTAssertNil(editor.pathDrawing)
                assertShared(editor, [0, 1, 2])
                XCTAssertEqual(geometry(editor, 0)?.region, result.region)
                XCTAssertNotEqual(result.region, Format.region)
                let expected = original.replacingPathGeometryForTest(
                    result, places: map, members: [0, 1, 2], edited: initiator)
                XCTAssertEqual(editor.state.workingModel, expected)
                XCTAssertEqual(undoSteps(editor), 1)
                editor.undoManager.undo()
                XCTAssertEqual(editor.state.workingModel, original)
            }
        }
    }

    func testNewPenDrawingReplacesTheGroupShapeAndKeepsPlaces() async throws {
        let id = UUID()
        let layers = [
            linked(scenes.individualMembers()[0], id), linked(scenes.individualMembers()[1], id),
        ]
        try await edit(layers, select: 1) { editor, ids in
            let original = editor.state.workingModel
            editor.beginPathDrawing(ids[1], extending: false)
            XCTAssertEqual(editor.pathDrawing?.allowsClosing, true)
            for point: SIMD2<Double> in [[100, 100], [300, 220], [500, 120]] {
                XCTAssertEqual(editor.pathDrawing?.add(point), .added)
            }
            XCTAssertTrue(editor.finishPathDrawing(closed: true))
            assertShared(editor, [0, 1])
            XCTAssertEqual(geometry(editor, 0)?.closed, true)
            XCTAssertEqual(geometry(editor, 0)?.anchors.count, 3)
            assertIndividual(editor, original, [0, 1])
            XCTAssertEqual(undoSteps(editor), 1)
        }
    }

    // MARK: Slime and refusals

    /// The stored path with its middle anchor moved up or down, as a drag moves it.
    func shapes() -> [(delta: SIMD2<Double>, path: Path)] {
        stride(from: -0.12, through: 0.87, by: 0.01).map { dy in
            let delta = SIMD2(0, dy)
            return (delta, Format.open.moving(.anchor(1), by: delta))
        }
    }

    func length(_ path: Path) throws -> Double { try path.prepare(in: Format.region).length }

    func testSlimeGroupsOfferNoClosedShapesAndRefuseThem() async throws {
        let id = UUID()
        let layers = [
            linked(Format.notes(), id), linked(Format.particles(), id),
            linked(Format.slime(), id), Format.notes(), Format.particles(), Format.slime(),
        ]
        try await edit(layers) { editor, ids in
            let original = editor.state.workingModel
            let revision = editor.state.workingRevision
            XCTAssertFalse(editor.pathAllowsClosing(ids[0]))
            XCTAssertFalse(editor.pathAllowsClosing(ids[1]))
            XCTAssertEqual(editor.pathTemplates(ids[0]), [.straightPath])
            XCTAssertEqual(editor.pathTemplates(ids[1]), [.straightPath, .openArc])
            XCTAssertEqual(editor.pathTemplates(ids[2]), [.straightPath, .openArc])
            // Unlinked layers keep their own offers.
            XCTAssertTrue(editor.pathAllowsClosing(ids[3]))
            XCTAssertEqual(editor.pathTemplates(ids[3]), [.straightPath, .ellipsePath])
            XCTAssertEqual(editor.pathTemplates(ids[4]), [.straightPath, .openArc, .ellipsePath])
            XCTAssertFalse(editor.pathAllowsClosing(ids[5]))

            let slime = editor.layerDisplayName(at: 2)
            for attempt: () throws -> Void in [
                { try editor.applyMusicNotesPathTemplate(.ellipsePath, layer: ids[0]) },
                {
                    try editor.changeMusicNotesPath(ids[1], name: "Closed") {
                        try $0?.setClosed(true, in: Format.region)
                    }
                },
            ] {
                let error = refusal(attempt)
                XCTAssertEqual(error?.rejection.cause, .closedWithSlime)
                XCTAssertEqual(error?.names, [slime])
                XCTAssertTrue(error?.localized(language: "de").contains(slime) == true)
                XCTAssertEqual(editor.state.workingModel, original)
                XCTAssertEqual(editor.state.workingRevision, revision)
                XCTAssertFalse(editor.undoManager.canUndo)
            }
            // The pen offers no closing either.
            editor.select(.layer(ids[1]))
            editor.beginPathDrawing(ids[1], extending: false)
            XCTAssertEqual(editor.pathDrawing?.allowsClosing, false)
            editor.cancelPathDrawing()
        }
    }

    func testSlimeIntervalConflictNamesTheSlimeLayerAndKeepsItsInterval() async throws {
        let id = UUID()
        let (slime, interval) = try scenes.tightSlime(width: Format.region.width)
        let region = try XCTUnwrap(slime.content.linkableGeometry?.region)
        var tight = slime
        tight.name = "Rinnsal"
        let layers = [linked(Format.notes(region: region), id), linked(tight, id)]
        try await edit(layers) { editor, ids in
            let original = editor.state.workingModel
            editor.beginMusicNotesPathEditing(ids[0])
            // A longer path needs a longer interval; it is never adjusted.
            let longest = try XCTUnwrap(shapes().max { try length($0.path) < length($1.path) })
            XCTAssertGreaterThan(try length(longest.path), try length(Format.open))
            let error = refusal {
                try editor.changeMusicNotesPath(ids[0], name: "Longer") {
                    $0?.anchors = longest.path.anchors
                }
            }
            XCTAssertEqual(error?.rejection.cause, .effect)
            XCTAssertEqual(error?.names, ["Rinnsal"])
            let message = try XCTUnwrap(error?.localized(language: "de"))
            XCTAssertTrue(message.contains("„Rinnsal“"), message)
            XCTAssertTrue(message.contains(WSSPathGroupToolTests.text("keep.change", "de")))
            XCTAssertEqual(editor.state.workingModel, original)
            guard case .slime(let kept) = editor.state.workingModel.layers[1].content else {
                return XCTFail()
            }
            XCTAssertEqual(kept.configuration.dropInterval, interval)
            XCTAssertFalse(editor.undoManager.canUndo)
            // The same through a canvas gesture: refused with a notice, no Undo.
            XCTAssertTrue(editor.beginMusicNotesPathGesture(.anchor(1)))
            editor.dragMusicNotesPath(by: longest.delta)
            try await Task.sleep(for: .milliseconds(150))
            try await settle(editor) { true }
            XCTAssertTrue(editor.finishMusicNotesPathGesture())
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertTrue(editor.visiblePathGestureNotice?.message.contains("Rinnsal") == true)
            XCTAssertFalse(editor.undoManager.canUndo)
        }
    }

    func testSharedSlimeBudgetIsExplainedAsSharedCause() async throws {
        // A width where a flow on the stored path reserves 6 segments, and a longer
        // shape where it reserves 7: five members fit the budget of 32, then do not.
        func capacity(_ path: Path, width: Float) throws -> Int? {
            let (layer, _) = try scenes.tightSlime(width: width, interval: 2)
            guard case .slime(var slime) = layer.content else { return nil }
            slime.path = path
            return try? slime.flowCapacity()
        }
        var found: (width: Float, shape: Path)?
        search: for width in stride(from: Float(100), through: 4000, by: 10)
        where try capacity(Format.open, width: width) == 6 {
            for shape in shapes() where try capacity(shape.path, width: width) == 7 {
                found = (width, shape.path)
                break search
            }
        }
        let (width, shape) = try XCTUnwrap(found)
        let members = 5
        let id = UUID()
        let layers = try (0..<members).map { _ in
            linked(try scenes.tightSlime(width: width, interval: 2).0, id)
        }
        try await edit(layers, select: 1) { editor, ids in
            let original = editor.state.workingModel
            let error = refusal {
                try editor.changeMusicNotesPath(ids[1], name: "Longer") { $0 = shape }
            }
            XCTAssertEqual(error?.rejection.cause, .scene)
            XCTAssertEqual(error?.names, [])
            let message = try XCTUnwrap(error?.localized(language: "en"))
            XCTAssertTrue(message.contains("together exceed a limit of the scene"), message)
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertFalse(editor.undoManager.canUndo)
        }
    }

    func testRefusalsAreLocalized() throws {
        let underlying = WSSSceneError.invalid("musicNotes path anchors too close")
        func refusal(
            _ cause: WSSPathGeometryRejection.Cause, _ context: WSSPathRejection.Context,
            names: [String] = []
        ) -> WSSPathGroupRefusal {
            .init(
                rejection: .init(
                    cause: cause, layers: [], members: [0, 1], underlying: underlying),
                context: context, names: names)
        }
        let cases: [(WSSPathGroupRefusal, [String])] = [
            (refusal(.closedWithSlime, .change, names: ["A"]), ["keep.change"]),
            (refusal(.effect, .gesture, names: ["A"]), ["keep.gesture"]),
            (refusal(.scene, .drawing), ["keep.drawing"]),
            (refusal(.geometry(nil), .change), ["keep.change"]),
            (refusal(.missingPath, .change), ["keep.change"]),
            (refusal(.geometry(.tooClose), .gesture), ["shared"]),
        ]
        for (error, keys) in cases {
            let german = error.localized(language: "de")
            let english = error.localized(language: "en")
            XCTAssertNotEqual(german, english)
            for key in keys {
                XCTAssertTrue(german.contains(Self.text(key, "de")), german)
                XCTAssertTrue(english.contains(Self.text(key, "en")), english)
            }
            XCTAssertFalse(german.contains("editor.path.group"), german)
            XCTAssertFalse(english.contains("editor.path.group"), english)
            XCTAssertEqual(EditorErrorPresentation.message(error, language: "de"), german)
        }
        for key in [
            "keep.gesture", "keep.change", "keep.drawing", "shared", "closedWithSlime", "member",
            "scene", "invalid",
        ] {
            for language in ["de", "en"] {
                XCTAssertNotEqual(Self.text(key, language), "editor.path.group." + key)
            }
        }
        XCTAssertTrue(
            refusal(.effect, .change, names: ["Rinnsal"]).localized(language: "de")
                .hasPrefix("Die verknüpfte Ebene „Rinnsal“"))
        XCTAssertTrue(
            refusal(.effect, .change, names: ["Trickle"]).localized(language: "en")
                .hasPrefix("The linked layer “Trickle”"))
    }

    // MARK: Unlinked paths

    func testUnlinkedPathsKeepTheirToolsAndSingleLayerChanges() async throws {
        let layers = [Format.notes(), Format.particles(), Format.slime(), Format.notes()]
        try await edit(layers) { editor, ids in
            let original = editor.state.workingModel
            for index in 0..<3 {
                let id = ids[index]
                XCTAssertEqual(editor.pathTemplates(id), editor.pathLayer(id)?.pathTemplates)
                XCTAssertEqual(
                    editor.pathAllowsClosing(id), editor.pathLayer(id)?.allowsClosedPath)
                XCTAssertNil(editor.pathGroup(of: id))
            }
            editor.beginMusicNotesPathEditing(ids[0])
            try editor.insertMusicNotesPathAnchor(segment: 0, fraction: 0.5)
            XCTAssertTrue(editor.beginMusicNotesPathGesture(.anchor(0)))
            editor.dragMusicNotesPath(by: [0.02, 0.02])
            let before = editor.state.workingModel
            try await settle(editor) { editor.state.workingModel != before }
            editor.finishMusicNotesPathGesture()
            for index in 1..<4 {
                XCTAssertEqual(editor.state.workingModel.layers[index], original.layers[index])
            }
            XCTAssertEqual(geometry(editor, 0)?.anchors.count, 4)
            XCTAssertEqual(undoSteps(editor), 2)
            // Unlinked refusals keep their single-path wording.
            XCTAssertThrowsError(
                try editor.changeMusicNotesPath(ids[2], name: "Closed") {
                    $0 = Path.EditorTemplate.ellipsePath.makePath(direction: .forward)
                }
            ) { XCTAssertFalse($0 is WSSPathGroupRefusal) }
        }
    }

    /// In the language the app runs in.
    static func current(_ key: String) -> String {
        Localization.string(key: "editor.path.group." + key)
    }

    static func text(_ key: String, _ language: String = "en") -> String {
        Localization.string(key: "editor.path.group." + key, language: language)
    }
}

extension WSSSceneDocumentV1 {
    /// The expected model after a pen result: shared geometry for the members, each
    /// with its own direction and enablement and its own places moved by `places`.
    fileprivate func replacingPathGeometryForTest(
        _ result: (path: WSSMusicNotesPath, region: Region), places: (Float) -> Float,
        members: [Int], edited: Int
    ) -> Self {
        var model = self
        for index in members {
            let content = layers[index].content
            var path = result.path
            path.direction = content.storedPath!.direction
            path.enabled = content.storedPath!.enabled
            model.layers[index].content = content.withPathGeometry(path, region: result.region)
                .movingPathPlaces(places)
        }
        return model
    }
}
