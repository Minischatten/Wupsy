import AppKit
import XCTest
import simd

@testable import Wupsy

/// The path clipboard on linked paths, through the editor's copy and paste entry points.
/// Every test uses its own named pasteboard; the user's clipboard is never touched.
/// Synthetic scenes only.
@MainActor final class WSSPathGroupClipboardTests: XCTestCase {
    typealias Document = WSSSceneDocumentV1
    typealias Layer = WSSSceneDocumentV1.Layer
    typealias Content = WSSSceneDocumentV1.Layer.Content
    typealias Region = WSSSceneDocumentV1.Region
    typealias Path = WSSMusicNotesPath
    typealias Format = WSSPathLinkFormatTests

    let scenes = WSSPathGroupChangeTests()
    private var pasteboard: NSPasteboard!
    private var generalChanges = 0

    override func setUp() async throws {
        generalChanges = NSPasteboard.general.changeCount
        pasteboard = NSPasteboard.withUniqueName()
    }

    override func tearDown() async throws {
        pasteboard.releaseGlobally()
        XCTAssertEqual(NSPasteboard.general.changeCount, generalChanges)
    }

    func linked(_ layer: Layer, _ id: UUID?) -> Layer { scenes.linked(layer, id) }

    /// A source shape other than the group's: an S-curve in another rectangle.
    nonisolated static let otherPath = Path(
        enabled: true, closed: false, direction: .forward,
        anchors: [
            .init(position: [0.05, 0.2], incoming: [0.05, 0.2], outgoing: [0.3, 0.95]),
            .init(position: [0.5, 0.5], incoming: [0.3, 0.1], outgoing: [0.7, 0.9]),
            .init(position: [0.95, 0.8], incoming: [0.7, 0.05], outgoing: [0.95, 0.8]),
        ])
    nonisolated static let otherRegion = Region(x: 60, y: 50, width: 300, height: 180)

    static func source(_ path: Path = otherPath, region: Region = otherRegion) -> Layer {
        var layer = Format.notes(path, region: region)
        layer.name = "Quelle"
        return layer
    }

    static func image() -> Layer {
        let image = Document.Image(
            asset: "assets/base.png", definition: nil,
            transform: .init(center: [320, 180], size: [64, 64]), opacity: 1, visible: true,
            composition: "sourceOver", effects: [], depthID: nil, animation: nil)
        return Layer(content: .image(image))
    }

    func edit(
        _ layers: [Layer], _ body: (WSSEditorDocument, [WSSLayerID]) async throws -> Void
    ) async throws {
        try await scenes.withDocument(try scenes.scene(layers)) { editor in
            editor.pathPasteboard = pasteboard
            try await body(editor, editor.identity.layers.map(\.id))
        }
    }

    func geometry(_ editor: WSSEditorDocument, _ index: Int) -> WSSPathLink.Geometry? {
        editor.state.workingModel.layers[index].content.linkableGeometry
    }

    /// Every member has `expected`, and the scene, also saved and loaded, is valid.
    func assertShared(
        _ editor: WSSEditorDocument, _ members: [Int], _ expected: WSSPathLink.Geometry,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        for index in members {
            XCTAssertEqual(
                geometry(editor, index), expected, "layer \(index)", file: file, line: line)
        }
        XCTAssertNoThrow(try editor.state.workingModel.scene(), file: file, line: line)
        XCTAssertNoThrow(
            try Document.decode(data: editor.state.workingModel.encoded()).scene(),
            file: file, line: line)
    }

    /// Everything but the shared geometry of these layers is as in `original`.
    func assertIndividual(
        _ editor: WSSEditorDocument, _ original: Document, _ indices: [Int],
        file: StaticString = #filePath, line: UInt = #line
    ) {
        for index in indices {
            let now = editor.state.workingModel.layers[index]
            XCTAssertEqual(
                scenes.restoringGeometry(now.content, from: original.layers[index].content),
                original.layers[index].content, "layer \(index)", file: file, line: line)
            XCTAssertEqual(now.pathLink, original.layers[index].pathLink, file: file, line: line)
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

    /// The geometry a paste writes into the layer at `index`.
    func expected(
        _ editor: WSSEditorDocument, into index: Int, original: Bool
    ) throws -> WSSPathLink.Geometry {
        let copy = try editor.readPath(original: original)
        if original {
            let region = try XCTUnwrap(copy.originalRegion)
            return .init(region: region, closed: copy.path.closed, anchors: copy.path.anchors)
        }
        let region = try XCTUnwrap(geometry(editor, index)).region
        let placed = copy.placed(in: SIMD2(Double(region.width), Double(region.height)))
        return .init(region: region, closed: placed.closed, anchors: placed.anchors)
    }

    func refusal(_ body: () throws -> Void) -> WSSPathGroupRefusal? {
        do {
            try body()
        } catch let refusal as WSSPathGroupRefusal {
            return refusal
        } catch {
            XCTFail("unexpected \(error)")
        }
        return nil
    }

    // MARK: Copy

    func testCopyingFromALinkedLayerGivesAnIndependentPath() async throws {
        let id = UUID()
        let layers = scenes.individualMembers().map { linked($0, id) } + [Format.notes()]
        try await edit(layers) { editor, ids in
            let original = editor.state.workingModel
            for index in 0..<3 {
                editor.copyPath(ids[index])
                XCTAssertEqual(editor.state.workingModel, original)
                let text = try XCTUnwrap(pasteboard.string(forType: .string))
                let positioned = try XCTUnwrap(
                    pasteboard.data(forType: WSSPathClipboard.positionedType))
                for written in [text, String(decoding: positioned, as: UTF8.self)] {
                    XCTAssertFalse(written.contains("pathLink"), written)
                    XCTAssertFalse(written.contains(id.uuidString), written)
                }
                XCTAssertTrue(text.contains("\"version\": 1"))
                XCTAssertTrue(
                    String(decoding: positioned, as: UTF8.self).contains("\"version\": 2"))
                // Into the unlinked layer: exact, no link, the group untouched.
                try editor.pastePath(ids[3], original: true)
                let geometry = try XCTUnwrap(original.layers[index].content.linkableGeometry)
                XCTAssertEqual(self.geometry(editor, 3)?.region, geometry.region)
                XCTAssertEqual(self.geometry(editor, 3)?.anchors, geometry.anchors)
                XCTAssertNil(editor.state.workingModel.layers[3].pathLink)
                XCTAssertEqual(
                    Array(editor.state.workingModel.layers[0..<3]), Array(original.layers[0..<3]))
                XCTAssertNoThrow(try editor.state.workingModel.scene())
                editor.undoManager.undo()
                XCTAssertEqual(editor.state.workingModel, original)
            }
        }
    }

    // MARK: Paste into a group

    func testPastingIntoEveryKindOfMemberChangesTheWholeGroupInOneStep() async throws {
        let id = UUID()
        let layers =
            scenes.individualMembers().map { linked($0, id) } + [Self.source(), Format.notes()]
        try await edit(layers) { editor, ids in
            editor.copyPath(ids[3])
            let original = editor.state.workingModel
            for target in 0..<3 {
                for positioned in [false, true] {
                    let geometry = try expected(editor, into: target, original: positioned)
                    try editor.pastePath(ids[target], original: positioned)
                    let changed = editor.state.workingModel
                    assertShared(editor, [0, 1, 2], geometry)
                    // The others keep every individual setting; the target only takes
                    // the pasted direction, as an unlinked path does.
                    assertIndividual(editor, original, [0, 1, 2].filter { $0 != target })
                    XCTAssertEqual(
                        changed.layers[target].content.storedPath?.direction,
                        try WSSPathClipboard(
                            text: XCTUnwrap(pasteboard.string(forType: .string))
                        ).path.direction)
                    XCTAssertEqual(Array(changed.layers[3...]), Array(original.layers[3...]))
                    XCTAssertEqual(undoSteps(editor), 1, "target \(target) \(positioned)")
                    editor.undoManager.undo()
                    XCTAssertEqual(editor.state.workingModel, original)
                    editor.undoManager.redo()
                    XCTAssertEqual(editor.state.workingModel, changed)
                    editor.undoManager.undo()
                    XCTAssertFalse(editor.undoManager.canUndo)
                }
            }
        }
    }

    func testTextCopiesAnIndependentPathAndPastesIntoItsGroup() async throws {
        let id = UUID()
        let layers = [
            linked(scenes.textMember(), id), linked(scenes.individualMembers()[0], id),
            Self.source(), Format.text(),
        ]
        try await edit(layers) { editor, ids in
            let original = editor.state.workingModel
            for target in [0, 1] {
                editor.copyPath(ids[2])
                for positioned in [false, true] {
                    let geometry = try expected(editor, into: target, original: positioned)
                    try editor.pastePath(ids[target], original: positioned)
                    assertShared(editor, [0, 1], geometry)
                    assertIndividual(editor, original, [1 - target])
                    XCTAssertEqual(undoSteps(editor), 1)
                    editor.undoManager.undo()
                    XCTAssertEqual(editor.state.workingModel, original)
                }
            }
            // A copy of a linked path carries no link.
            editor.copyPath(ids[0])
            try editor.pastePath(ids[3], original: true)
            XCTAssertNil(editor.state.workingModel.layers[3].pathLink)
            XCTAssertEqual(geometry(editor, 3), geometry(editor, 0))
        }
    }

    func testAPlainTextPathOfVersionOnePastesIntoAGroup() async throws {
        let id = UUID()
        let layers = [linked(Format.notes(), id), linked(Format.slime(), id)]
        try await edit(layers) { editor, ids in
            var value = WSSPathClipboard(frame: [300, 180], path: Self.otherPath)
            value.originalRegion = nil
            pasteboard.clearContents()
            pasteboard.setString(value.text, forType: .string)
            XCTAssertThrowsError(try editor.pastePath(ids[1], original: true)) {
                XCTAssertEqual($0 as? WSSPathClipboardError, .missingOrigin)
            }
            let geometry = try expected(editor, into: 1, original: false)
            try editor.pastePath(ids[1])
            assertShared(editor, [0, 1], geometry)
            XCTAssertEqual(undoSteps(editor), 1)
        }
    }

    func testHiddenInactiveMembersAndOtherGroupsFollowTheirOwnGroupOnly() async throws {
        let first = UUID()
        let second = UUID()
        var linear = Format.open
        linear.enabled = false
        var hidden = WSSParticlesLayer()
        hidden.source = .bezier(region: Format.region, path: Format.open)
        hidden.visible = false
        let layers = [
            linked(Format.notes(linear), first),
            linked(Format.slime(Format.open, flows: false), first),
            linked(Layer(content: .particles(hidden)), first),
            linked(Format.notes(), second), linked(Format.particles(), second),
            Self.source(),
        ]
        try await edit(layers) { editor, ids in
            editor.copyPath(ids[5])
            let original = editor.state.workingModel
            let geometry = try expected(editor, into: 0, original: true)
            try editor.pastePath(ids[2], original: true)
            assertShared(editor, [0, 1, 2], geometry)
            let model = editor.state.workingModel
            XCTAssertEqual(model.layers[0].content.storedPath?.enabled, false)
            guard case .slime(let slime) = model.layers[1].content,
                case .particles(let particles) = model.layers[2].content
            else { return XCTFail() }
            XCTAssertFalse(slime.flows)
            XCTAssertFalse(particles.visible)
            XCTAssertEqual(Array(model.layers[3...]), Array(original.layers[3...]))
            assertIndividual(editor, original, [0, 1])
        }
    }

    func testPastingWithSettingsAppliesThemToTheTargetOnly() async throws {
        let id = UUID()
        var source = Self.source()
        if case .musicNotes(var notes) = source.content {
            var scale = WSSPathPerspective()
            scale.enabled = true
            scale.start = 150
            scale.end = 60
            notes.perspective = scale
            var depth = WSSMusicNotesDepth(target: UUID())
            depth.changes = [.init(position: 40, side: .inFront)]
            notes.depth = depth
            source.content = .musicNotes(notes)
        }
        let layers =
            scenes.individualMembers().map { linked($0, id) } + [source, Self.image()]
        try await edit(layers) { editor, ids in
            editor.copyPath(ids[3])
            let original = editor.state.workingModel
            let copy = try editor.readPath(original: true)
            // A single anchored symbol takes no settings, linked or not; nothing changes.
            var single = try WSSPathPasteSettings(editor, ids[0])
            XCTAssertFalse(single.supportsSettings)
            single.perspective = true
            XCTAssertThrowsError(try editor.pastePath(ids[0], original: true, settings: single))
            XCTAssertEqual(editor.state.workingModel, original)
            for target in 1..<3 {
                var settings = try WSSPathPasteSettings(editor, ids[target])
                XCTAssertNil(settings.automatic, "the source depth target is not this image")
                settings.perspective = true
                settings.depth = true
                settings.chosen = ids[4]
                let geometry = try expected(editor, into: target, original: true)
                try editor.pastePath(ids[target], original: true, settings: settings)
                let model = editor.state.workingModel
                assertShared(editor, [0, 1, 2], geometry)
                assertIndividual(editor, original, [0, 1, 2].filter { $0 != target })
                let layer = try XCTUnwrap(model.layers[target].content.pathLayer)
                XCTAssertEqual(layer.perspective, copy.perspective)
                guard case .image(let image) = model.layers[4].content else { return XCTFail() }
                XCTAssertNotNil(image.depthID)
                XCTAssertEqual(layer.depth?.target, image.depthID)
                XCTAssertEqual(layer.depth?.changes, copy.depth?.changes)
                XCTAssertEqual(undoSteps(editor), 1)
                editor.undoManager.undo()
                XCTAssertEqual(editor.state.workingModel, original)
            }
        }
    }

    func testMusicNotesOnTheirPathTakeSettingsAlone() async throws {
        let id = UUID()
        var source = Self.source()
        if case .musicNotes(var notes) = source.content {
            var scale = WSSPathPerspective()
            scale.enabled = true
            scale.start = 130
            notes.perspective = scale
            source.content = .musicNotes(notes)
        }
        var particles = Format.particles()
        if case .particles(var layer) = particles.content {
            var own = WSSPathPerspective()
            own.enabled = true
            own.end = 40
            layer.perspective = own
            particles.content = .particles(layer)
        }
        let layers = [linked(Format.notes(), id), linked(particles, id), source]
        try await edit(layers) { editor, ids in
            editor.copyPath(ids[2])
            let original = editor.state.workingModel
            var settings = try WSSPathPasteSettings(editor, ids[0])
            XCTAssertTrue(settings.supportsSettings)
            settings.perspective = true
            try editor.pastePath(ids[0], original: false, settings: settings)
            XCTAssertEqual(
                editor.musicNotesLayer(ids[0])?.perspective,
                try editor.readPath(original: true).perspective)
            XCTAssertEqual(geometry(editor, 0), geometry(editor, 1))
            assertIndividual(editor, original, [1])
            XCTAssertEqual(undoSteps(editor), 1)
            editor.undoManager.undo()
            XCTAssertEqual(editor.state.workingModel, original)
        }
    }

    func testUnresolvedSettingsChangeNothing() async throws {
        let id = UUID()
        var source = Self.source()
        if case .musicNotes(var notes) = source.content {
            notes.depth = WSSMusicNotesDepth(target: UUID())
            source.content = .musicNotes(notes)
        }
        let layers = [linked(Format.notes(), id), linked(Format.particles(), id), source]
        try await edit(layers) { editor, ids in
            editor.copyPath(ids[2])
            let original = editor.state.workingModel
            var settings = try WSSPathPasteSettings(editor, ids[0])
            settings.depth = true
            XCTAssertThrowsError(try editor.pastePath(ids[0], original: true, settings: settings)) {
                XCTAssertEqual($0 as? WSSPathClipboardError, .image)
            }
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertFalse(editor.undoManager.canUndo)
            // A settings snapshot after another change is refused as before.
            let stale = try WSSPathPasteSettings(editor, ids[0])
            try editor.pastePath(ids[1])
            editor.undoManager.undo()
            XCTAssertThrowsError(try editor.pastePath(ids[0], original: true, settings: stale)) {
                XCTAssertEqual($0 as? WSSPathClipboardError, .changed)
            }
            XCTAssertEqual(editor.state.workingModel, original)
        }
    }

    func testOriginalPositionFromAnotherResolutionAsksFirst() async throws {
        let id = UUID()
        let layers = [linked(Format.notes(), id), linked(Format.particles(), id)]
        try await edit(layers) { editor, ids in
            var value = WSSPathClipboard(frame: [300, 180], path: Self.otherPath)
            value.originalRegion = Self.otherRegion
            value.canvas = try JSONDecoder().decode(
                Document.Canvas.self, from: Data(#"{"width":1920,"height":1080}"#.utf8))
            let item = NSPasteboardItem()
            item.setString(value.text, forType: .string)
            item.setData(Data(value.text.utf8), forType: WSSPathClipboard.positionedType)
            pasteboard.clearContents()
            pasteboard.writeObjects([item])
            let original = editor.state.workingModel
            var asked: [[String]] = []
            try editor.pastePath(ids[0], original: true) {
                asked.append($0)
                return false
            }
            XCTAssertEqual(asked, [["resolution"]])
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertFalse(editor.undoManager.canUndo)
            try editor.pastePath(ids[0], original: true) { _ in true }
            assertShared(
                editor, [0, 1],
                .init(
                    region: Self.otherRegion, closed: false, anchors: Self.otherPath.anchors))
            XCTAssertEqual(undoSteps(editor), 1)
        }
    }

    // MARK: Refusals

    func testAClosedPathIsRefusedForAGroupWithSlime() async throws {
        let id = UUID()
        let layers = [
            linked(Format.notes(), id), linked(Format.particles(), id), linked(Format.slime(), id),
            Self.source(Format.closed),
        ]
        try await edit(layers) { editor, ids in
            editor.copyPath(ids[3])
            let original = editor.state.workingModel
            for target in [0, 1] {
                for positioned in [false, true] {
                    let error = refusal { try editor.pastePath(ids[target], original: positioned) }
                    XCTAssertEqual(error?.rejection.cause, .closedWithSlime)
                    XCTAssertEqual(error?.rejection.layers, [2])
                    XCTAssertEqual(error?.names, [editor.layerDisplayName(at: 2)])
                    XCTAssertEqual(editor.state.workingModel, original)
                    XCTAssertFalse(editor.undoManager.canUndo)
                }
            }
            // Slime itself refuses closed paths as before.
            XCTAssertThrowsError(try editor.pastePath(ids[2])) {
                XCTAssertEqual($0 as? WSSPathClipboardError, .closed)
            }
            XCTAssertEqual(editor.state.workingModel, original)
        }
    }

    func testTheSlimeIntervalNamesTheSlimeAndChangesNothing() async throws {
        let id = UUID()
        let (slime, interval) = try scenes.tightSlime(width: 160)
        let region = try XCTUnwrap(slime.content.linkableGeometry).region
        let layers = [
            linked(Format.notes(region: region), id), linked(slime, id),
            Self.source(Format.open, region: .init(x: 20, y: 40, width: 600, height: 240)),
        ]
        try await edit(layers) { editor, ids in
            editor.copyPath(ids[2])
            let original = editor.state.workingModel
            let error = refusal {
                try editor.pastePath(ids[0], original: true) { _ in true }
            }
            XCTAssertEqual(error?.rejection.cause, .effect)
            XCTAssertEqual(error?.rejection.layers, [1])
            guard case WSSSlimeTimingError.flowMinimum? = error?.rejection.underlying else {
                return XCTFail("\(String(describing: error))")
            }
            XCTAssertEqual(editor.state.workingModel, original)
            guard case .slime(let kept) = editor.state.workingModel.layers[1].content else {
                return XCTFail()
            }
            XCTAssertEqual(kept.configuration.dropInterval, interval)
            XCTAssertFalse(editor.undoManager.canUndo)
            // The message names the Slime layer, in both languages.
            for language in ["de", "en"] {
                let text = try XCTUnwrap(error).localized(language: language)
                XCTAssertTrue(text.contains(editor.layerDisplayName(at: 1)), text)
            }
        }
    }

    func testTheSharedSceneBudgetNamesNoSingleLayer() async throws {
        func capacity(_ width: Float) throws -> Int? {
            let (layer, _) = try scenes.tightSlime(width: width, interval: 2)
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
        let members = try (0..<5).map { _ in
            linked(try scenes.tightSlime(width: narrow, interval: 2).0, id)
        }
        let region = try XCTUnwrap(members[0].content.linkableGeometry).region
        let source = Self.source(
            Format.open,
            region: .init(x: region.x, y: region.y, width: wide, height: region.height))
        try await edit(members + [source]) { editor, ids in
            editor.copyPath(ids[5])
            let original = editor.state.workingModel
            let error = refusal { try editor.pastePath(ids[2], original: true) { _ in true } }
            XCTAssertEqual(error?.rejection.cause, .scene)
            XCTAssertEqual(error?.rejection.layers, [])
            XCTAssertEqual(error?.rejection.members, [0, 1, 2, 3, 4])
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertFalse(editor.undoManager.canUndo)
        }
    }

    func testInvalidClipboardDataChangesNoMember() async throws {
        let id = UUID()
        let layers = [linked(Format.notes(), id), linked(Format.particles(), id)]
        try await edit(layers) { editor, ids in
            let original = editor.state.workingModel
            for text in [
                "", "{", "{\"type\": \"wupsy.path\", \"version\": 3}",
                "{\"type\": \"other\", \"version\": 1}",
            ] {
                pasteboard.clearContents()
                pasteboard.setString(text, forType: .string)
                XCTAssertThrowsError(try editor.pastePath(ids[0]), text)
                XCTAssertEqual(editor.state.workingModel, original)
            }
            XCTAssertFalse(editor.undoManager.canUndo)
        }
    }

    // MARK: Unlinked paths and the Particles source type

    func testUnlinkedPathsPasteAsBefore() async throws {
        let layers = [Format.notes(), Format.particles(), Format.slime(), Self.source()]
        try await edit(layers) { editor, ids in
            editor.copyPath(ids[3])
            let original = editor.state.workingModel
            for target in 0..<3 {
                for positioned in [false, true] {
                    let geometry = try expected(editor, into: target, original: positioned)
                    var single = original
                    let copy = try editor.readPath(original: positioned)
                    let path =
                        positioned
                        ? copy.path
                        : copy.placed(
                            in: SIMD2(Double(geometry.region.width), Double(geometry.region.height))
                        )
                    single.layers[target].content = try original.layers[target].content
                        .replacingPath(path, region: geometry.region, stretched: false)
                    try editor.pastePath(ids[target], original: positioned)
                    XCTAssertEqual(editor.state.workingModel, single)
                    XCTAssertEqual(undoSteps(editor), 1)
                    editor.undoManager.undo()
                }
            }
        }
    }

    func testOpenAndClosedParticleSourcesChangeTheWholeGroup() async throws {
        let id = UUID()
        let layers = [
            linked(Format.notes(), id), linked(Format.particles(), id), Format.particles(),
        ]
        try await edit(layers) { editor, ids in
            let original = editor.state.workingModel
            try editor.changeParticlesSource(ids[1], to: .closedPath)
            XCTAssertEqual(geometry(editor, 0)?.closed, true)
            XCTAssertEqual(geometry(editor, 0), geometry(editor, 1))
            assertIndividual(editor, original, [0, 1])
            XCTAssertEqual(editor.state.workingModel.layers[2], original.layers[2])
            XCTAssertEqual(undoSteps(editor), 1)
            editor.undoManager.undo()
            XCTAssertEqual(editor.state.workingModel, original)
            // Unlinked: as before, only the layer itself.
            try editor.changeParticlesSource(ids[2], to: .closedPath)
            XCTAssertEqual(geometry(editor, 2)?.closed, true)
            XCTAssertEqual(
                Array(editor.state.workingModel.layers[0..<2]), Array(original.layers[0..<2]))
        }
        let slimeGroup = [linked(Format.particles(), id), linked(Format.slime(), id)]
        try await edit(slimeGroup) { editor, ids in
            let original = editor.state.workingModel
            let error = refusal { try editor.changeParticlesSource(ids[0], to: .closedPath) }
            XCTAssertEqual(error?.rejection.cause, .closedWithSlime)
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertFalse(editor.undoManager.canUndo)
        }
    }
}
