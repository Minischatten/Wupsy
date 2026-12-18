import XCTest

@testable import Wupsy

/// Linking, unlinking, deleting and duplicating path group members and the operations
/// that remove a member's path, through the productive document entry points. Synthetic
/// scenes only.
@MainActor final class WSSPathLinkLifecycleTests: XCTestCase {
    typealias Document = WSSSceneDocumentV1
    typealias Layer = WSSSceneDocumentV1.Layer
    typealias Geometry = WSSPathLink.Geometry
    typealias Format = WSSPathLinkFormatTests

    let scenes = WSSPathGroupChangeTests()
    let tools = WSSPathGroupToolTests()

    func linked(_ layer: Layer, _ id: UUID?) -> Layer { scenes.linked(layer, id) }

    /// A second geometry, different from `Format.open` in anchors and rectangle.
    var other: Geometry { scenes.edited }

    func withGeometry(_ layer: Layer, _ geometry: Geometry) -> Layer {
        var layer = layer
        var path = layer.content.storedPath!
        path.closed = geometry.closed
        path.anchors = geometry.anchors
        layer.content = layer.content.withPathGeometry(path, region: geometry.region)
        return layer
    }

    func edit(
        _ layers: [Layer], select index: Int = 0,
        _ body: (WSSEditorDocument, [WSSLayerID]) async throws -> Void
    ) async throws {
        try await tools.edit(layers, select: index, body)
    }

    func model(_ editor: WSSEditorDocument) -> Document { editor.state.workingModel }

    /// Saved and loaded with the productive codec, the scene is the same and valid.
    func assertPersists(
        _ editor: WSSEditorDocument, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let decoded = try Document.decode(data: model(editor).encoded())
        XCTAssertEqual(decoded, model(editor), file: file, line: line)
        XCTAssertNoThrow(try decoded.scene(), file: file, line: line)
    }

    /// Nothing changed: same model, revision and Undo stack.
    func assertUnchanged(
        _ editor: WSSEditorDocument, _ original: Document, _ revision: UInt64,
        undo steps: Int = 0, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(model(editor), original, file: file, line: line)
        XCTAssertEqual(editor.state.workingRevision, revision, file: file, line: line)
        XCTAssertEqual(tools.undoSteps(editor), steps, file: file, line: line)
    }

    func linkRefusal(_ body: () throws -> Void) -> WSSPathLinkRefusal? {
        do {
            try body()
            XCTFail("accepted")
        } catch let error as WSSPathLinkRefusal {
            return error
        } catch {
            XCTFail("unexpected \(error)")
        }
        return nil
    }

    /// One Undo step back to `before`, Redo to `after`, the same group IDs both times.
    func assertOneStep(
        _ editor: WSSEditorDocument, _ before: Document, _ after: Document,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(tools.undoSteps(editor), 1, file: file, line: line)
        editor.undoManager.undo()
        XCTAssertEqual(model(editor), before, file: file, line: line)
        editor.undoManager.redo()
        XCTAssertEqual(model(editor), after, file: file, line: line)
        editor.undoManager.undo()
        editor.undoManager.redo()
        XCTAssertEqual(model(editor), after, "no new group on Redo", file: file, line: line)
    }

    // MARK: Linking

    func testLinkingCreatesAGroupWithTheSourceGeometryAndKeepsSettings() async throws {
        var layers = scenes.individualMembers()
        layers[1] = withGeometry(layers[1], other)
        layers.append(Format.notes())
        for (target, source) in [(1, 0), (0, 1), (2, 1), (1, 2)] {
            try await edit(layers) { editor, ids in
                let original = model(editor)
                let outcome = try editor.linkPath(ids[target], to: ids[source])
                guard case .linked(let group, let created) = outcome else {
                    return XCTFail("\(outcome)")
                }
                XCTAssertTrue(created)
                let now = model(editor)
                XCTAssertEqual(now.layers[source].pathLink, group)
                XCTAssertEqual(now.layers[target].pathLink, group)
                // Geometry and rectangle of the source; the source itself is unchanged.
                XCTAssertEqual(
                    now.layers[target].content.linkableGeometry,
                    original.layers[source].content.linkableGeometry)
                XCTAssertEqual(now.layers[source].content, original.layers[source].content)
                // The target keeps direction, enablement and every own setting.
                XCTAssertEqual(
                    scenes.restoringGeometry(
                        now.layers[target].content, from: original.layers[target].content),
                    original.layers[target].content)
                for index in original.layers.indices where ![source, target].contains(index) {
                    XCTAssertEqual(now.layers[index], original.layers[index])
                }
                assertOneStep(editor, original, now)
                try assertPersists(editor)
            }
        }
    }

    func testLinkingExtendsTheSourceGroupAndLeavesOtherMembersAlone() async throws {
        let group = UUID()
        let second = UUID()
        var members = scenes.individualMembers()
        members[2] = withGeometry(members[2], other)
        let layers = [
            linked(members[0], group), linked(members[1], group), members[2],
            linked(withGeometry(Format.particles(), other), second),
            linked(withGeometry(Format.notes(), other), second),
        ]
        // From either member of the group, the new member joins the same group.
        for source in [0, 1] {
            try await edit(layers) { editor, ids in
                let original = model(editor)
                let outcome = try editor.linkPath(ids[2], to: ids[source])
                XCTAssertEqual(outcome, .linked(group: group, created: false))
                let now = model(editor)
                XCTAssertEqual(now.layers[2].pathLink, group)
                XCTAssertEqual(
                    now.layers[2].content.linkableGeometry,
                    original.layers[0].content.linkableGeometry)
                for index in [0, 1, 3, 4] {
                    XCTAssertEqual(now.layers[index], original.layers[index], "layer \(index)")
                }
                assertOneStep(editor, original, now)
                try assertPersists(editor)
            }
        }
    }

    func testLinkingTheSameGroupAgainChangesNothing() async throws {
        let group = UUID()
        let layers = [linked(Format.notes(), group), linked(Format.particles(), group)]
        try await edit(layers) { editor, ids in
            let original = model(editor)
            let revision = editor.state.workingRevision
            XCTAssertEqual(try editor.linkPath(ids[1], to: ids[0]), .unchanged)
            XCTAssertEqual(try editor.linkPath(ids[0], to: ids[1]), .unchanged)
            assertUnchanged(editor, original, revision)
        }
    }

    func testRefusedLinksChangeNothing() async throws {
        let group = UUID()
        let second = UUID()
        let fog = Layer(content: .fog(WSSFogLayer(fog: .defaults)))
        var scene = WSSParticlesLayer()
        scene.source = .scene
        let layers = [
            linked(Format.notes(), group), linked(Format.particles(), group),
            linked(Format.particles(), second), linked(Format.notes(), second),
            fog, Format.notes(nil), Layer(content: .particles(scene)),
            Format.slime(nil, flows: false),
            Format.notes(),
        ]
        try await edit(layers) { editor, ids in
            let original = model(editor)
            let revision = editor.state.workingRevision
            let cases: [(WSSLayerID, WSSLayerID, WSSPathLinkRefusal)] = [
                (ids[8], ids[8], .init(reason: .sameLayer, layers: [8])),
                (ids[0], ids[0], .init(reason: .sameLayer, layers: [0])),
                (ids[4], ids[0], .init(reason: .unsupportedLayer, layers: [4])),
                (ids[8], ids[4], .init(reason: .unsupportedLayer, layers: [4])),
                (ids[5], ids[8], .init(reason: .missingPath, layers: [5])),
                (ids[6], ids[8], .init(reason: .missingPath, layers: [6])),
                (ids[7], ids[8], .init(reason: .missingPath, layers: [7])),
                (ids[8], ids[5], .init(reason: .missingPath, layers: [5])),
                // A member of another group is neither moved nor merged.
                (ids[2], ids[0], .init(reason: .otherGroup, layers: [2])),
                (ids[0], ids[3], .init(reason: .otherGroup, layers: [0])),
            ]
            for (target, source, expected) in cases {
                XCTAssertEqual(
                    linkRefusal { try editor.linkPath(target, to: source) }, expected)
                assertUnchanged(editor, original, revision)
            }
        }
    }

    func testLinkingClosedPathsWithSlimeIsRefused() async throws {
        let group = UUID()
        let layers = [
            Format.particles(Format.closed), linked(Format.notes(), group),
            linked(Format.slime(), group), Format.slime(),
        ]
        try await edit(layers) { editor, ids in
            let original = model(editor)
            let revision = editor.state.workingRevision
            // A closed source for a Slime target: the Slime layer is named, nothing changes.
            for (target, source, named) in [(3, 0, [3])] {
                let error = tools.refusal { try editor.linkPath(ids[target], to: ids[source]) }
                XCTAssertEqual(error?.rejection.cause, .closedWithSlime)
                XCTAssertEqual(error?.rejection.layers, named)
                assertUnchanged(editor, original, revision)
            }
            // A closed Particles target takes an open group geometry and joins.
            XCTAssertNoThrow(try editor.linkPath(ids[0], to: ids[1]))
            XCTAssertEqual(model(editor).layers[0].content.linkableGeometry?.closed, false)
        }
    }

    func testEffectLimitsAndSceneBudgetsRefuseALink() async throws {
        // An effect limit: a fixed Slime interval that the longer source path breaks.
        let (tight, interval) = try scenes.tightSlime(width: Format.region.width)
        let longer = Geometry(
            region: .init(x: 0, y: 0, width: Format.region.width * 3, height: 240),
            closed: false, anchors: Format.open.anchors)
        try await edit([withGeometry(Format.notes(), longer), tight]) { editor, ids in
            let original = model(editor)
            let revision = editor.state.workingRevision
            let error = tools.refusal { try editor.linkPath(ids[1], to: ids[0]) }
            XCTAssertEqual(error?.rejection.cause, .effect)
            XCTAssertEqual(error?.rejection.layers, [1])
            assertUnchanged(editor, original, revision)
            guard case .slime(let kept) = model(editor).layers[1].content else {
                return XCTFail()
            }
            // No automatic adjustment of individual values.
            XCTAssertEqual(kept.configuration.dropInterval, interval)
        }

        // The shared Slime budget of the scene: 7 + 4 × 6 segments fit 32, linking two
        // narrow flows to the wide one needs 33.
        var six: Float?
        var seven: Float?
        for width in stride(from: Float(100), through: 4000, by: 10) {
            let (layer, _) = try scenes.tightSlime(width: width, interval: 2)
            guard case .slime(let slime) = layer.content else { continue }
            let value = try? slime.flowCapacity()
            if value == 6, six == nil { six = width }
            if value == 7, seven == nil { seven = width }
        }
        let narrow = try scenes.tightSlime(width: XCTUnwrap(six), interval: 2).0
        let wide = try scenes.tightSlime(width: XCTUnwrap(seven), interval: 2).0
        try await edit([wide, narrow, narrow, narrow, narrow]) { editor, ids in
            try editor.linkPath(ids[1], to: ids[0])
            let original = model(editor)
            let revision = editor.state.workingRevision
            let error = tools.refusal { try editor.linkPath(ids[2], to: ids[0]) }
            XCTAssertEqual(error?.rejection.cause, .scene)
            guard case WSSSlimeTimingError.flowSceneCapacity? = error?.rejection.underlying
            else { return XCTFail("\(String(describing: error?.rejection.underlying))") }
            assertUnchanged(editor, original, revision, undo: 1)
        }
    }

    func testHiddenAndInactiveLayersLinkAndStayAsTheyWere() async throws {
        var hidden = withGeometry(Format.notes(), other)
        if case .musicNotes(var notes) = hidden.content {
            notes.visible = false
            hidden.content = .musicNotes(notes)
        }
        var linear = withGeometry(Format.notes(), other)
        if case .musicNotes(var notes) = linear.content {
            notes.path?.enabled = false
            linear.content = .musicNotes(notes)
        }
        var falling = Format.slime(flows: false)
        falling = withGeometry(falling, other)
        let layers = [Format.particles(), hidden, linear, falling]
        try await edit(layers) { editor, ids in
            for target in [1, 2, 3] { try editor.linkPath(ids[target], to: ids[0]) }
            let now = model(editor)
            let group = try XCTUnwrap(now.layers[0].pathLink)
            for index in 0..<4 {
                XCTAssertEqual(now.layers[index].pathLink, group)
                XCTAssertEqual(
                    now.layers[index].content.linkableGeometry,
                    layers[0].content.linkableGeometry)
            }
            guard case .musicNotes(let notes) = now.layers[1].content,
                case .slime(let slime) = now.layers[3].content
            else { return XCTFail() }
            XCTAssertFalse(notes.visible)
            XCTAssertEqual(now.layers[2].content.storedPath?.enabled, false)
            XCTAssertNotEqual(slime.configuration.mode, .surfaceFlow)
            XCTAssertEqual(tools.undoSteps(editor), 3)
            try assertPersists(editor)
        }
    }

    // MARK: Unlinking

    func testUnlinkingKeepsTheLayerAndTheRestOfTheGroup() async throws {
        let group = UUID()
        let layers = scenes.individualMembers().map { linked($0, group) } + [Format.notes()]
        for index in 0..<3 {
            try await edit(layers) { editor, ids in
                let original = model(editor)
                XCTAssertEqual(try editor.unlinkPath(ids[index]), .unlinked(dissolved: nil))
                let now = model(editor)
                var expected = original
                expected.layers[index].pathLink = nil
                XCTAssertEqual(now, expected)
                assertOneStep(editor, original, now)
                try assertPersists(editor)
            }
        }
    }

    func testUnlinkingFromTwoMembersDissolvesTheGroupInOneStep() async throws {
        let group = UUID()
        let second = UUID()
        let layers = [
            linked(Format.notes(), group), linked(Format.slime(), group),
            linked(withGeometry(Format.particles(), other), second),
            linked(withGeometry(Format.notes(), other), second),
        ]
        try await edit(layers) { editor, ids in
            let original = model(editor)
            XCTAssertEqual(try editor.unlinkPath(ids[1]), .unlinked(dissolved: 0))
            let now = model(editor)
            var expected = original
            expected.layers[0].pathLink = nil
            expected.layers[1].pathLink = nil
            XCTAssertEqual(now, expected)
            assertOneStep(editor, original, now)
            try assertPersists(editor)

            // Not linked any more: nothing to do, no Undo step.
            let revision = editor.state.workingRevision
            XCTAssertEqual(try editor.unlinkPath(ids[1]), .unchanged)
            assertUnchanged(editor, now, revision, undo: 1)
        }
    }

    func testAStoredSingleMemberGroupLoadsAndUnlinks() async throws {
        let layers = [linked(Format.particles(), UUID()), Format.notes()]
        try await edit(layers) { editor, ids in
            // Loading keeps the stored link; it is valid and has no effect.
            XCTAssertNotNil(model(editor).layers[0].pathLink)
            try assertPersists(editor)
            let original = model(editor)
            XCTAssertEqual(try editor.unlinkPath(ids[0]), .unlinked(dissolved: nil))
            XCTAssertNil(model(editor).layers[0].pathLink)
            assertOneStep(editor, original, model(editor))
        }
    }

    // MARK: Deleting and duplicating layers

    func testDeletingAMemberKeepsTheOthersAndDissolvesALastOne() async throws {
        let group = UUID()
        let layers = scenes.individualMembers().map { linked($0, group) } + [Format.notes()]
        try await edit(layers) { editor, ids in
            let original = model(editor)
            editor.select(.layer(ids[1]))
            try editor.deleteLayer(ids[1])
            var expected = original
            expected.layers.remove(at: 1)
            XCTAssertEqual(model(editor), expected)
            let three = model(editor)

            editor.select(.layer(ids[0]))
            try editor.deleteLayer(ids[0])
            expected.layers.remove(at: 0)
            expected.layers[0].pathLink = nil
            XCTAssertEqual(model(editor), expected)
            try assertPersists(editor)

            // Undo restores the layer, its editor ID and its membership.
            editor.undoManager.undo()
            XCTAssertEqual(model(editor), three)
            editor.undoManager.undo()
            XCTAssertEqual(model(editor), original)
            XCTAssertEqual(editor.identity.layers.map(\.id), ids)
            editor.undoManager.redo()
            editor.undoManager.redo()
            XCTAssertEqual(model(editor), expected)
        }
    }

    func testDuplicatingAMemberKeepsTheCopyInTheGroup() async throws {
        let group = UUID()
        let layers = scenes.individualMembers().map { linked($0, group) }
        for index in 0..<3 {
            try await edit(layers) { editor, ids in
                let original = model(editor)
                editor.select(.layer(ids[index]))
                try await editor.duplicateLayer(ids[index])
                let now = model(editor)
                XCTAssertEqual(now.layers.count, 4)
                let copyID = try XCTUnwrap(editor.selection?.layer)
                XCTAssertFalse(ids.contains(copyID))
                XCTAssertEqual(editor.identity.layers[index + 1].id, copyID)
                var copy = original.layers[index]
                copy.name = now.layers[index + 1].name
                XCTAssertEqual(now.layers[index + 1], copy)
                XCTAssertEqual(now.layers[index + 1].pathLink, group)
                assertOneStep(editor, original, now)
                try assertPersists(editor)
            }
        }
    }

    func testARefusedDuplicateChangesNothing() async throws {
        // Slime members fill the scene budget: a copy is refused as a whole.
        var six: Float?
        for width in stride(from: Float(100), through: 4000, by: 10) {
            let (layer, _) = try scenes.tightSlime(width: width, interval: 2)
            guard case .slime(let slime) = layer.content else { continue }
            if (try? slime.flowCapacity()) == 6 {
                six = width
                break
            }
        }
        let group = UUID()
        let member = try linked(scenes.tightSlime(width: XCTUnwrap(six), interval: 2).0, group)
        try await edit(Array(repeating: member, count: 5)) { editor, ids in
            let original = model(editor)
            let revision = editor.state.workingRevision
            editor.select(.layer(ids[2]))
            do {
                try await editor.duplicateLayer(ids[2])
                XCTFail("accepted")
            } catch {}
            assertUnchanged(editor, original, revision)
            XCTAssertEqual(editor.identity.layers.map(\.id), ids)
        }
    }

    // MARK: Operations that remove a path

    func testDeletingTheMusicNotesPathOfAMemberNeedsUnlinking() async throws {
        let group = UUID()
        let layers = [
            linked(Format.notes(), group), linked(Format.particles(), group),
            linked(Format.slime(), group), Format.notes(),
        ]
        try await edit(layers) { editor, ids in
            let original = model(editor)
            let revision = editor.state.workingRevision
            XCTAssertEqual(
                editor.pathLinkConflict(ids[0], .removePath),
                .init(reason: .linked, layers: [0]))
            XCTAssertNil(editor.pathLinkConflict(ids[3], .removePath))
            XCTAssertEqual(
                linkRefusal { try editor.removeMusicNotesPath(ids[0], unlinking: false) },
                .init(reason: .linked, layers: [0]))
            assertUnchanged(editor, original, revision)
            // The existing button route stays refused by the group check.
            XCTAssertThrowsError(
                try editor.changeMusicNotesPath(ids[0], name: "Delete Path") { $0 = nil })
            assertUnchanged(editor, original, revision)

            // Confirmed: unlinked and removed in one step; the others stay linked.
            try editor.removeMusicNotesPath(ids[0], unlinking: true)
            let now = model(editor)
            XCTAssertNil(now.layers[0].pathLink)
            XCTAssertNil(now.layers[0].content.storedPath)
            XCTAssertEqual(Array(now.layers[1...]), Array(original.layers[1...]))
            assertOneStep(editor, original, now)
            try assertPersists(editor)

            // An unlinked layer deletes its path as before.
            try editor.removeMusicNotesPath(ids[3], unlinking: false)
            XCTAssertNil(model(editor).layers[3].content.storedPath)
        }
    }

    func testDeletingThePathOfOneOfTwoMembersDissolvesTheOther() async throws {
        let group = UUID()
        let layers = [linked(Format.notes(), group), linked(Format.particles(), group)]
        try await edit(layers) { editor, ids in
            let original = model(editor)
            try editor.removeMusicNotesPath(ids[0], unlinking: true)
            var expected = original
            expected.layers[0].pathLink = nil
            expected.layers[1].pathLink = nil
            if case .musicNotes(var notes) = expected.layers[0].content {
                notes.path = nil
                expected.layers[0].content = .musicNotes(notes)
            }
            XCTAssertEqual(model(editor), expected)
            assertOneStep(editor, original, expected)
        }
    }

    func testParticlesSourceChangesAndLinks() async throws {
        let group = UUID()
        let layers = [
            linked(Format.particles(), group), linked(Format.notes(), group),
            Layer(content: .particles(WSSParticlesLayer())),
        ]
        for kind in [WSSParticlesSourceKind.scene, .rectangle, .point, .line] {
            try await edit(layers) { editor, ids in
                let original = model(editor)
                let revision = editor.state.workingRevision
                XCTAssertEqual(
                    editor.pathLinkConflict(ids[0], .particlesSource(kind)),
                    .init(reason: .linked, layers: [0]))
                XCTAssertEqual(
                    linkRefusal {
                        try editor.changeParticlesSource(ids[0], to: kind, unlinking: false)
                    }, .init(reason: .linked, layers: [0]))
                assertUnchanged(editor, original, revision)
                // The picker's route is refused by the group check, as before.
                XCTAssertThrowsError(try editor.changeParticlesSource(ids[0], to: kind))
                assertUnchanged(editor, original, revision)

                try editor.changeParticlesSource(ids[0], to: kind, unlinking: true)
                let now = model(editor)
                XCTAssertNil(now.layers[0].pathLink)
                XCTAssertNil(now.layers[1].pathLink, "a single member is dissolved")
                XCTAssertEqual(editor.particlesLayer(ids[0]).map { .init($0.source) }, kind)
                XCTAssertEqual(now.layers[1].content, original.layers[1].content)
                assertOneStep(editor, original, now)
                try assertPersists(editor)
            }
        }
        try await edit(layers) { editor, ids in
            // Open ↔ closed stays a shared change: no conflict, nothing unlinked.
            XCTAssertNil(editor.pathLinkConflict(ids[0], .particlesSource(.closedPath)))
            try editor.changeParticlesSource(ids[0], to: .closedPath, unlinking: false)
            XCTAssertEqual(model(editor).layers[1].content.linkableGeometry?.closed, true)
            XCTAssertEqual(model(editor).layers[0].pathLink, group)
            // A non-path source becoming a path starts unlinked.
            XCTAssertNil(editor.pathLinkConflict(ids[2], .particlesSource(.openPath)))
            try editor.changeParticlesSource(ids[2], to: .openPath, unlinking: false)
            XCTAssertNotNil(model(editor).layers[2].content.linkableGeometry)
            XCTAssertNil(model(editor).layers[2].pathLink)
            try assertPersists(editor)
        }
    }

    func testDisablingHidingAndModeChangesKeepTheLink() async throws {
        let group = UUID()
        let layers = scenes.individualMembers().map { linked($0, group) }
        try await edit(layers) { editor, ids in
            try editor.setMusicNotesPathEnabled(false, layer: ids[0])
            try editor.setVisibility(false, layer: ids[1])
            try editor.changeSlime(ids[2], name: "Mode") { $0.configuration.mode = .hangingThread }
            try editor.resetMusicNotes(ids[0])
            let now = model(editor)
            XCTAssertEqual(now.layers.map(\.pathLink), [group, group, group])
            XCTAssertEqual(now.layers[0].content.storedPath?.enabled, false)
            guard case .particles(let particles) = now.layers[1].content,
                case .slime(let slime) = now.layers[2].content
            else { return XCTFail() }
            XCTAssertFalse(particles.visible)
            XCTAssertEqual(slime.configuration.mode, .hangingThread)
            XCTAssertNoThrow(try now.scene())
        }
    }

    // MARK: Editing changed groups with the accepted tools

    func testNewExtendedAndReducedGroupsEditTogether() async throws {
        let layers = [
            Format.notes(), withGeometry(Format.particles(), other),
            withGeometry(Format.slime(), other), Format.notes(),
        ]
        try await edit(layers) { editor, ids in
            // New group of two, edited from the target.
            try editor.linkPath(ids[1], to: ids[0])
            editor.select(.layer(ids[1]))
            try editor.transformPath(.rotate(degrees: 25), layer: ids[1])
            tools.assertShared(editor, [0, 1])
            XCTAssertNotEqual(
                model(editor).layers[3].content.linkableGeometry,
                model(editor).layers[0].content.linkableGeometry)

            // Extended to three, edited from the new member.
            try editor.linkPath(ids[2], to: ids[1])
            editor.select(.layer(ids[2]))
            try editor.transformPath(.scale(x: 0.8, y: 0.9), layer: ids[2])
            tools.assertShared(editor, [0, 1, 2])

            // Reduced by unlinking: the unlinked layer edits alone.
            try editor.unlinkPath(ids[0])
            let kept = model(editor).layers[0]
            editor.select(.layer(ids[1]))
            try editor.transformPath(.mirrorHorizontally, layer: ids[1])
            tools.assertShared(editor, [1, 2])
            XCTAssertEqual(model(editor).layers[0], kept)
            editor.select(.layer(ids[0]))
            let group = model(editor).layers[1]
            try editor.transformPath(.rotate(degrees: -10), layer: ids[0])
            XCTAssertNotEqual(model(editor).layers[0], kept)
            XCTAssertEqual(model(editor).layers[1], group)

            // Reduced by deleting: the remaining member is alone and edits alone.
            editor.select(.layer(ids[2]))
            try editor.deleteLayer(ids[2])
            XCTAssertNil(model(editor).layers[1].pathLink)
            editor.select(.layer(ids[1]))
            try editor.transformPath(.rotate(degrees: 15), layer: ids[1])
            XCTAssertNoThrow(try model(editor).scene())
            try assertPersists(editor)
        }
    }
}
