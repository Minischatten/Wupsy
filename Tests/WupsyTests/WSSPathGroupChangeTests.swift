import XCTest

@testable import Wupsy

/// The central geometry change of a path and its path group, with synthetic scenes only.
@MainActor final class WSSPathGroupChangeTests: XCTestCase {
    typealias Document = WSSSceneDocumentV1
    typealias Layer = WSSSceneDocumentV1.Layer
    typealias Content = WSSSceneDocumentV1.Layer.Content
    typealias Path = WSSMusicNotesPath
    typealias Format = WSSPathLinkFormatTests
    typealias Geometry = WSSPathLink.Geometry

    // MARK: Scenes

    func scene(_ layers: [Layer]) throws -> Document {
        var document = try Format.base()
        document.layers = layers
        return document
    }

    func linked(_ layer: Layer, _ id: UUID?) -> Layer {
        var layer = layer
        layer.pathLink = id
        return layer
    }

    /// A new geometry: one anchor and one grip moved, the rectangle moved and resized.
    var edited: Geometry {
        var anchors = Format.open.anchors
        anchors[1].position = [0.55, 0.4]
        anchors[0].outgoing = [0.25, 0.8]
        return Geometry(
            region: .init(x: 12.5, y: 30.25, width: 480.5, height: 260), closed: false,
            anchors: anchors)
    }

    /// Music Notes, Particles and Slime with their own direction, depth, perspective,
    /// symbol place and style.
    func individualMembers() -> [Layer] {
        var notesPath = Format.open
        notesPath.direction = .reverse
        var notes = WSSMusicNotesLayer(region: Format.region, path: notesPath)
        notes.placement = .anchoredSingle
        notes.anchorPosition = 30
        notes.notes.speed = 70
        var depth = WSSMusicNotesDepth(target: UUID())
        depth.changes = [.init(position: 20, side: .behind), .init(position: 70, side: .inFront)]
        notes.depth = depth
        var perspective = WSSPathPerspective()
        perspective.enabled = true
        perspective.start = 140
        notes.perspective = perspective

        var particles = WSSParticlesLayer()
        particles.source = .bezier(region: Format.region, path: Format.open)
        particles.motion.kind = .path
        particles.motion.speed = 15
        particles.appearance.size = 7
        var particleDepth = WSSMusicNotesDepth(target: UUID())
        particleDepth.changes = [.init(position: 55, side: .behind)]
        particles.depth = particleDepth

        var slimePath = Format.open
        slimePath.direction = .reverse
        var slime = WSSSlimeLayer(transform: .init(center: [100, 80], size: [32, 32]))
        slime.configuration.mode = .surfaceFlow
        slime.configuration.flowWidth = 30
        slime.flowRegion = Format.region
        slime.path = slimePath
        var slimeDepth = WSSMusicNotesDepth(target: UUID())
        slimeDepth.changes = [
            .init(position: 10, side: .behind), .init(position: 90, side: .inFront),
        ]
        slime.depth = slimeDepth
        return [
            Layer(content: .musicNotes(notes)), Layer(content: .particles(particles)),
            Layer(content: .slime(slime)),
        ]
    }

    /// Text on the shared path with everything set that stays its own.
    func textMember(_ string: String = "Wupsy", letters: WSSTextLayer.Motion.Letters = .bent)
        -> Layer
    {
        guard case .text(var text) = Format.text().content else { fatalError() }
        text.text.string = string
        text.text.size = 40
        text.path?.direction = .reverse
        text.motion.position = 35
        text.motion.letters = letters
        text.motion.speed = 20
        text.perspective = .init()
        text.perspective?.enabled = true
        text.perspective?.start = 140
        text.gradient = .init()
        text.relief = .init()
        return Layer(content: .text(text))
    }

    /// The content with the geometry of `other` written back, to compare the rest.
    func restoringGeometry(_ content: Content, from other: Content) -> Content {
        guard let geometry = other.linkableGeometry, let path = content.storedPath else {
            return content
        }
        var original = path
        original.closed = geometry.closed
        original.anchors = geometry.anchors
        return content.withPathGeometry(original, region: geometry.region)
    }

    func assertGeometry(
        _ document: Document, _ indices: [Int], _ geometry: Geometry,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        for index in indices {
            XCTAssertEqual(
                document.layers[index].content.linkableGeometry, geometry, "layer \(index)",
                file: file, line: line)
        }
    }

    // MARK: Group changes

    func testAChangeFromEveryEffectReachesTheWholeGroupAndKeepsTheRest() throws {
        let id = UUID()
        let members = individualMembers().map { linked($0, id) }
        let original = try scene(members + [Format.notes(), Format.particles()])
        for index in 0..<3 {
            let result = try original.replacingPathGeometry(at: index, with: edited)
            XCTAssertEqual(original.pathGroupMembers(of: index), [0, 1, 2])
            assertGeometry(result, [0, 1, 2], edited)
            for member in 0..<3 {
                XCTAssertEqual(result.layers[member].pathLink, id)
                // Everything but the shared geometry is as before.
                XCTAssertEqual(
                    restoringGeometry(
                        result.layers[member].content, from: original.layers[member].content),
                    original.layers[member].content, "member \(member) after edit of \(index)")
                XCTAssertEqual(
                    result.layers[member].content.storedPath?.direction,
                    original.layers[member].content.storedPath?.direction)
            }
            XCTAssertEqual(Array(result.layers[3...]), Array(original.layers[3...]))
            // Saved and loaded again, the group still holds.
            XCTAssertEqual(try Document.decode(data: result.encoded()), result)
        }
    }

    func testTwoMemberAndSeveralIndependentGroups() throws {
        let a = UUID()
        let b = UUID()
        let other = Document.Region(x: 5, y: 6, width: 300, height: 200)
        let original = try scene([
            linked(Format.notes(Format.closed, region: other), a),
            linked(Format.particles(), b),
            linked(Format.particles(Format.closed, region: other), a),
            linked(Format.slime(), b),
            linked(Format.notes(), b),
            Format.notes(),
        ])
        let result = try original.replacingPathGeometry(at: 3, with: edited)
        assertGeometry(result, [1, 3, 4], edited)
        for index in [0, 2, 5] { XCTAssertEqual(result.layers[index], original.layers[index]) }
        // A closed group without Slime changes closed geometry and may open it.
        var ellipse = Path.EditorTemplate.ellipsePath.makePath(direction: .forward).anchors
        ellipse[0].position.x = 0.8
        let closed = Geometry(region: other, closed: true, anchors: ellipse)
        let changed = try original.replacingPathGeometry(at: 2, with: closed)
        assertGeometry(changed, [0, 2], closed)
        let opened = Geometry(region: other, closed: false, anchors: ellipse)
        assertGeometry(try changed.replacingPathGeometry(at: 0, with: opened), [0, 2], opened)
        // The group's other UUID stays untouched in both.
        for index in [1, 3, 4] { XCTAssertEqual(changed.layers[index], original.layers[index]) }
    }

    func testPlacesOfEveryMemberMoveByTheSameMap() throws {
        let id = UUID()
        let original = try scene(individualMembers().map { linked($0, id) })
        let stretched = Document.Region(
            x: Format.region.x, y: Format.region.y, width: Format.region.width * 2,
            height: Format.region.height)
        let geometry = Geometry(region: stretched, closed: false, anchors: Format.open.anchors)
        let shape = Path(
            enabled: true, closed: false, direction: .forward, anchors: geometry.anchors)
        let map = try XCTUnwrap(
            shape.stretchMap(
                from: SIMD2(Double(Format.region.width), Double(Format.region.height)),
                to: SIMD2(Double(stretched.width), Double(stretched.height))))
        let result = try original.replacingPathGeometry(at: 1, with: geometry, places: map)
        func depth(_ content: Content) -> [Float] {
            switch content {
            case .musicNotes(let layer): return layer.depth?.changes.map(\.position) ?? []
            case .particles(let layer): return layer.depth?.changes.map(\.position) ?? []
            case .slime(let layer): return layer.depth?.changes.map(\.position) ?? []
            default: return []
            }
        }
        for index in 0..<3 {
            let before = depth(original.layers[index].content)
            XCTAssertFalse(before.isEmpty)
            XCTAssertEqual(depth(result.layers[index].content), before.map(map))
            XCTAssertNotEqual(depth(result.layers[index].content), before)
        }
        guard case .musicNotes(let notes) = result.layers[0].content else { return XCTFail() }
        XCTAssertEqual(notes.anchorPosition, map(30))
        // Without a map every member keeps its numbers.
        let kept = try original.replacingPathGeometry(at: 1, with: geometry)
        for index in 0..<3 {
            XCTAssertEqual(depth(kept.layers[index].content), depth(original.layers[index].content))
        }
    }

    func testTextFollowsTheGroupFromEveryMemberAndKeepsItsOwnSettings() throws {
        let id = UUID()
        let members =
            individualMembers() + [
                textMember(), textMember("Ein sehr langer Schriftzug am Pfad", letters: .rigid),
            ]
        let original = try scene(members.map { linked($0, id) } + [Format.text()])
        let map: (Float) -> Float = { $0 * 0.5 }
        for index in 0..<5 {
            let result = try original.replacingPathGeometry(at: index, with: edited)
            assertGeometry(result, [0, 1, 2, 3, 4], edited)
            for member in 0..<5 {
                XCTAssertEqual(
                    restoringGeometry(
                        result.layers[member].content, from: original.layers[member].content),
                    original.layers[member].content, "member \(member) after edit of \(index)")
            }
            XCTAssertEqual(result.layers[5], original.layers[5])
            XCTAssertEqual(try Document.decode(data: result.encoded()), result)
            // The place of the text is a share of the path and moves with the others.
            let moved = try original.replacingPathGeometry(at: index, with: edited, places: map)
            for member in [3, 4] {
                guard case .text(let text) = moved.layers[member].content else { return XCTFail() }
                XCTAssertEqual(text.motion.position, 17.5)
            }
        }
        // Perspective waits on a closed path and is back on an open one.
        let two = try scene([linked(textMember(), id), linked(Format.notes(), id)])
        let ring = Geometry(region: Format.region, closed: true, anchors: Format.closed.anchors)
        let closed = try two.replacingPathGeometry(at: 1, with: ring)
        guard case .text(let waiting) = closed.layers[0].content else { return XCTFail() }
        XCTAssertNil(waiting.activePerspective)
        XCTAssertEqual(waiting.perspective?.start, 140)
        let start = try XCTUnwrap(two.layers[1].content.linkableGeometry)
        XCTAssertEqual(try closed.replacingPathGeometry(at: 1, with: start), two)
    }

    func testHiddenAndInactiveMembersFollow() throws {
        let id = UUID()
        var linear = Format.open
        linear.enabled = false
        var hidden = WSSParticlesLayer()
        hidden.source = .bezier(region: Format.region, path: Format.open)
        hidden.visible = false
        let original = try scene([
            linked(Format.notes(linear), id),
            linked(Format.slime(Format.open, flows: false), id),
            linked(Layer(content: .particles(hidden)), id),
        ])
        let result = try original.replacingPathGeometry(at: 2, with: edited)
        assertGeometry(result, [0, 1, 2], edited)
        XCTAssertEqual(result.layers[0].content.storedPath?.enabled, false)
        guard case .slime(let slime) = result.layers[1].content,
            case .particles(let particles) = result.layers[2].content
        else { return XCTFail() }
        XCTAssertFalse(slime.flows)
        XCTAssertFalse(particles.visible)
    }

    func testUnlinkedPathsChangeAloneAsBefore() throws {
        let original = try scene([Format.notes(), Format.particles(), Format.slime()])
        for index in 0..<3 {
            XCTAssertEqual(original.pathGroupMembers(of: index), [index])
            let result = try original.replacingPathGeometry(at: index, with: edited)
            assertGeometry(result, [index], edited)
            for other in (0..<3) where other != index {
                XCTAssertEqual(result.layers[other], original.layers[other])
            }
            // The same as the single-layer replacement the tools use today.
            var path = try XCTUnwrap(original.layers[index].content.storedPath)
            path.anchors = edited.anchors
            XCTAssertEqual(
                result.layers[index].content,
                try original.layers[index].content.replacingPath(
                    path, region: edited.region, stretched: false))
        }
    }

    // MARK: Rejections

    func rejection(_ body: () throws -> Document) -> WSSPathGeometryRejection? {
        do {
            _ = try body()
            XCTFail("accepted")
        } catch let error as WSSPathGeometryRejection {
            return error
        } catch {
            XCTFail("unexpected \(error)")
        }
        return nil
    }

    func testInvalidGeometryIsRejectedForTheWholeGroup() throws {
        let id = UUID()
        let original = try scene([
            linked(Format.notes(), id), linked(Format.particles(), id), Format.notes(),
        ])
        var close = Format.open.anchors
        close[1].position = close[0].position
        let tooClose = Geometry(region: Format.region, closed: false, anchors: close)
        let wide = Geometry(
            region: .init(x: 0, y: 0, width: 9000, height: 10), closed: false,
            anchors: Format.open.anchors)
        for (geometry, reason) in [
            (tooClose, WSSPathRejection.Reason.tooClose), (wide, .region),
        ] {
            let error = rejection { try original.replacingPathGeometry(at: 1, with: geometry) }
            XCTAssertEqual(error?.cause, .geometry(reason))
            XCTAssertEqual(error?.layers, [0, 1])
            XCTAssertEqual(error?.members, [0, 1])
        }
        let missing = try scene([Format.notes(nil)])
        XCTAssertEqual(
            rejection { try missing.replacingPathGeometry(at: 0, with: edited) }?.cause,
            .missingPath)
    }

    func testClosedGeometryWithSlimeNamesTheSlimeMembers() throws {
        let id = UUID()
        let original = try scene([
            linked(Format.notes(), id), linked(Format.slime(), id), Format.slime(),
            linked(Format.slime(Format.open, flows: false), id),
        ])
        let closed = Geometry(
            region: Format.region, closed: true, anchors: Format.closed.anchors)
        let error = rejection { try original.replacingPathGeometry(at: 0, with: closed) }
        XCTAssertEqual(error?.cause, .closedWithSlime)
        XCTAssertEqual(error?.layers, [1, 3])
        XCTAssertEqual(error?.members, [0, 1, 3])
    }

    /// A Slime layer with a fixed interval just above its minimum on the stored path.
    func tightSlime(width: Float, interval: Float? = nil) throws -> (Layer, Float) {
        var slime = WSSSlimeLayer(transform: .init(center: [100, 80], size: [32, 32]))
        slime.configuration.mode = .surfaceFlow
        slime.configuration.timing = .fixedInterval
        slime.flowRegion = .init(
            x: Format.region.x, y: Format.region.y, width: width, height: Format.region.height)
        slime.path = Format.open
        if let interval {
            slime.configuration.dropInterval = interval
            return (Layer(content: .slime(slime)), interval)
        }
        slime.configuration.dropInterval = 0.1
        do {
            _ = try slime.flowCapacity()
            XCTFail("expected a minimum")
        } catch WSSSlimeTimingError.flowMinimum(let minimum) {
            slime.configuration.dropInterval = minimum
        }
        _ = try slime.flowCapacity()
        return (Layer(content: .slime(slime)), slime.configuration.dropInterval)
    }

    func testSlimeIntervalConflictNamesTheSlimeMemberAndChangesNothing() throws {
        let id = UUID()
        let (slime, interval) = try tightSlime(width: Format.region.width)
        let original = try scene([
            linked(Format.notes(region: slime.content.linkableGeometry!.region), id),
            linked(slime, id),
        ])
        let longer = Geometry(
            region: .init(x: 0, y: 0, width: Format.region.width * 3, height: Format.region.height),
            closed: false, anchors: Format.open.anchors)
        let error = rejection { try original.replacingPathGeometry(at: 0, with: longer) }
        XCTAssertEqual(error?.cause, .effect)
        XCTAssertEqual(error?.layers, [1])
        guard case WSSSlimeTimingError.flowMinimum? = error?.underlying else {
            return XCTFail("\(String(describing: error?.underlying))")
        }
        guard case .slime(let kept) = original.layers[1].content else { return XCTFail() }
        XCTAssertEqual(kept.configuration.dropInterval, interval)
    }

    func testSharedSlimeBudgetNamesNoSingleLayer() throws {
        // Find two widths where one surface flow reserves 6 and 7 segments at 2 s.
        func capacity(_ width: Float) throws -> Int? {
            let (layer, _) = try tightSlime(width: width, interval: 2)
            guard case .slime(let slime) = layer.content else { return nil }
            return try? slime.flowCapacity()
        }
        var six: Float?
        var seven: Float?
        for width in stride(from: Float(100), through: 4000, by: 10) {
            let value = try capacity(width)
            if value == 6, six == nil { six = width }
            if value == 7, seven == nil { seven = width }
        }
        let narrow = try XCTUnwrap(six)
        let wide = try XCTUnwrap(seven)
        let id = UUID()
        // Five members: 30 segments fit the scene budget of 32, 35 do not.
        let members = try (0..<5).map { _ in
            linked(try tightSlime(width: narrow, interval: 2).0, id)
        }
        let original = try scene(members)
        XCTAssertNoThrow(try original.scene())
        let region = members[0].content.linkableGeometry!.region
        let geometry = Geometry(
            region: .init(x: region.x, y: region.y, width: wide, height: region.height),
            closed: false, anchors: Format.open.anchors)
        let error = rejection { try original.replacingPathGeometry(at: 2, with: geometry) }
        XCTAssertEqual(error?.cause, .scene)
        XCTAssertEqual(error?.layers, [])
        XCTAssertEqual(error?.members, [0, 1, 2, 3, 4])
        guard case WSSSlimeTimingError.flowSceneCapacity? = error?.underlying else {
            return XCTFail("\(String(describing: error?.underlying))")
        }
    }

    // MARK: Editor, Undo and revision

    func withDocument(
        _ document: Document, _ body: (WSSEditorDocument) async throws -> Void
    ) async throws {
        let fixtures = WSSNativeSceneTests()
        try fixtures.setUpWithError()
        defer { try? fixtures.tearDownWithError() }
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: document.encoded()) as? [String: Any])
        let folder = try fixtures.fixture(object, name: "Wallpapers/WSS/PathGroups")
        let item = Wallpaper(
            title: "Path groups", path: folder.appendingPathComponent("scene.wss.json").path,
            root: folder.path, kind: .scene,
            managed: .init(directory: "WSS/PathGroups", entry: "scene.wss.json"),
            sceneSource: .nativeWSS)
        let loaded = try await WSSEditorProjectLoader().load(item)
        let editor = WSSEditorDocument(project: loaded, save: { _ in throw CancellationError() })
        try await body(editor)
        editor.close()
        await editor.waitForDraftCleanup()
    }

    func testOneUndoStepForAGroupAndNothingOnRejection() async throws {
        let id = UUID()
        let document = try scene(individualMembers().map { linked($0, id) } + [Format.notes()])
        try await withDocument(document) { editor in
            let ids = editor.identity.layers.map(\.id)
            let original = editor.state.workingModel
            let revision = editor.state.workingRevision
            XCTAssertFalse(editor.undoManager.canUndo)

            // Rejected: closed with Slime. Nothing installed, no Undo, same revision.
            let closed = Geometry(
                region: Format.region, closed: true, anchors: Format.closed.anchors)
            XCTAssertThrowsError(
                try editor.changePathGeometry(layer: ids[0], geometry: closed, name: "Edit")
            ) { error in
                let rejection = error as? WSSPathGeometryRejection
                XCTAssertEqual(rejection?.cause, .closedWithSlime)
                XCTAssertEqual(rejection.map { editor.layerIDs($0.layers) }, [ids[2]])
            }
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertEqual(editor.state.workingRevision, revision)
            XCTAssertFalse(editor.undoManager.canUndo)

            // The candidate alone installs nothing either.
            let candidate = try editor.pathGeometryCandidate(layer: ids[1], geometry: edited)
            assertGeometry(candidate, [0, 1, 2], edited)
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertFalse(editor.undoManager.canUndo)

            // Accepted: one Undo step for all members, Redo restores all of them.
            try editor.changePathGeometry(layer: ids[1], geometry: edited, name: "Edit")
            let changed = editor.state.workingModel
            XCTAssertEqual(changed, candidate)
            editor.undoManager.undo()
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertFalse(editor.undoManager.canUndo)
            editor.undoManager.redo()
            XCTAssertEqual(editor.state.workingModel, changed)
            XCTAssertTrue(editor.undoManager.canUndo)
        }
    }

    /// A tool not yet routed through the central change edits one member only; the group
    /// invariant still refuses that and the document stays as it was.
    func testGroupInvariantStaysTheSafetyNet() async throws {
        let id = UUID()
        let document = try scene([linked(Format.notes(), id), linked(Format.particles(), id)])
        try await withDocument(document) { editor in
            let ids = editor.identity.layers.map(\.id)
            let original = editor.state.workingModel
            // Any write that changes one member's geometry alone, past the central logic.
            editor.select(.layer(ids[0]))
            var single = original
            single.layers[0].content = try original.layers[0].content.replacingPath(
                Format.open, region: .init(x: 0, y: 0, width: 200, height: 100),
                stretched: false)
            XCTAssertThrowsError(try editor.mutate(single, name: "Single"))
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertFalse(editor.undoManager.canUndo)
            // Direction stays individual and passes.
            try editor.changeMusicNotesPath(ids[0], name: "Direction") { $0?.direction = .reverse }
            var expected = original
            if case .musicNotes(var notes) = expected.layers[0].content {
                notes.path?.direction = .reverse
                expected.layers[0].content = .musicNotes(notes)
            }
            XCTAssertEqual(editor.state.workingModel, expected)
            editor.undoManager.undo()
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertFalse(editor.undoManager.canUndo)
        }
    }
}
