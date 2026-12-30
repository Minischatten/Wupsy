import AppKit
import XCTest

@testable import Wupsy

/// The scroll position of the layer list in real editor windows. Before macOS 27, List moved
/// by the difference between the assumed and the real height of every row added at the top.
///
/// Reading row positions while List inserts a row hides that error. Therefore every change is
/// awaited with the selection alone, and rows are only read after the last change.
@MainActor final class WSSEditorLayerListScrollTests: XCTestCase {
    private var fixtures: WSSEditorLivePreviewTests!

    override func setUp() async throws {
        fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
    }

    override func tearDown() async throws { try await fixtures.tearDown() }

    private struct Editor {
        let document: WSSEditorDocument
        let window: NSWindow
        let list: NSTableView
        let clip: NSClipView
    }

    private func open(
        _ name: String = "WSS-Starfield-v1", scale: WupsyInterfaceScale = .standard,
        height: CGFloat = 900
    ) async throws -> Editor {
        let document = WSSEditorDocument(project: try await fixtures.project(name))
        let session = WSSWindowTestSession(document, in: self)
        let suite = "WSSEditorLayerListScrollTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(scale.rawValue, forKey: WupsyAppearance.key)
        let window = try session.showEditor(appearance: WupsyAppearance(defaults: defaults))
        window.setContentSize(NSSize(width: 1400, height: height))
        try await Task.sleep(for: .milliseconds(400))
        func find(_ view: NSView) -> NSTableView? {
            (view as? NSTableView) ?? view.subviews.lazy.compactMap(find).first
        }
        let list = try XCTUnwrap(window.contentView.flatMap(find))
        let clip = try XCTUnwrap(list.enclosingScrollView?.contentView)
        return Editor(document: document, window: window, list: list, clip: clip)
    }

    /// Waits until the list shows the rows and the selection of the document.
    private func settle(
        _ editor: Editor, file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        let rows = editor.document.displayedStructureRows
        let selected = rows.firstIndex { $0.id == editor.document.selection } ?? -1
        for _ in 0..<100
        where editor.list.numberOfRows != rows.count || editor.list.selectedRow != selected {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(editor.list.numberOfRows, rows.count, file: file, line: line)
        XCTAssertEqual(editor.list.selectedRow, selected, file: file, line: line)
        // List measures new rows after it has inserted them.
        try await Task.sleep(for: .milliseconds(150))
    }

    private func add(_ count: Int, to editor: Editor) async throws {
        let document = editor.document
        let kinds: [() throws -> Void] = [
            { try document.addMusicNotes() }, { try document.addParticles() },
            { try document.addRain() }, { try document.addSlime() },
            { try document.addStarfield() }, { try document.addStorm() },
        ]
        for index in 0..<count {
            try kinds[index % kinds.count]()
            try await settle(editor)
        }
    }

    private func assertUnmoved(
        _ editor: Editor, _ context: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let list = editor.list
        XCTAssertEqual(editor.clip.bounds.minY, 0, context, file: file, line: line)
        XCTAssertLessThan(
            list.rect(ofRow: list.numberOfRows - 1).maxY, editor.clip.bounds.height,
            "\(context): the rows need enough room", file: file, line: line)
        for row in 0..<list.numberOfRows {
            XCTAssertTrue(
                editor.clip.bounds.contains(list.rect(ofRow: row)), "\(context): row \(row)",
                file: file, line: line)
        }
    }

    private func checkAddedLayers(_ scale: WupsyInterfaceScale) async throws {
        let editor = try await open(scale: scale)
        XCTAssertEqual(editor.clip.bounds.minY, 0)
        try await add(6, to: editor)
        XCTAssertEqual(editor.list.numberOfRows, 8)
        assertUnmoved(editor, scale.title)
        // The height that List assumes for a new row is the real one of every layer row.
        let height = WSSLayerRowHeight(metrics: WupsyMetrics(scale: scale)).height
        for row in 0..<editor.list.numberOfRows {
            XCTAssertEqual(editor.list.rect(ofRow: row).height, height, "row \(row)")
        }
        if #available(macOS 27, *) {
            XCTAssertLessThan(editor.list.rowHeight, height, "List keeps its own assumption")
        } else {
            XCTAssertEqual(editor.list.rowHeight, height)
        }
    }

    func testAddedLayersStayCompletelyVisible() async throws {
        try await checkAddedLayers(.standard)
    }

    func testAddedLayersStayCompletelyVisibleWithLargeText() async throws {
        try await checkAddedLayers(.large)
    }

    func testAddedLayersStayCompletelyVisibleWithLargestText() async throws {
        try await checkAddedLayers(.largest)
    }

    /// An effect below an image is as tall as a layer where the height is named, and keeps
    /// its own height elsewhere.
    func testEffectRowsOnlyGrowWhereTheHeightIsNamed() async throws {
        let editor = try await open("WSS-Ripple-v1")
        try await add(3, to: editor)
        assertUnmoved(editor, "with an effect")
        let rows = editor.document.displayedStructureRows
        let effect = try XCTUnwrap(rows.firstIndex { $0.depth == 1 })
        let layer = editor.list.rect(ofRow: 0).height
        XCTAssertEqual(layer, 34)
        if #available(macOS 27, *) {
            XCTAssertEqual(editor.list.rect(ofRow: effect).height, 24)
        } else {
            XCTAssertEqual(editor.list.rect(ofRow: effect).height, layer)
        }
    }

    func testImportDuplicateDeleteUndoAndRedoKeepEveryRowVisible() async throws {
        let editor = try await open()
        let document = editor.document
        let source = fixtures.helper.root.appendingPathComponent("added.png")
        try NativeImageTestWriter().save(
            Data([20, 40, 100, 255]), width: 1, height: 1, to: source)
        let image = try await document.imageImporter.load(source)
        try await document.installImage(image, replacing: nil)
        try await settle(editor)
        try document.addMusicNotes()
        try await settle(editor)
        try await document.duplicateLayer(try XCTUnwrap(document.selection?.layer))
        try await settle(editor)
        XCTAssertEqual(editor.list.numberOfRows, 5)
        assertUnmoved(editor, "import, add and duplicate")
        try document.deleteSelection()
        try await settle(editor)
        XCTAssertEqual(editor.list.numberOfRows, 4)
        assertUnmoved(editor, "delete")
        for (count, context) in [(5, "undo of delete"), (4, "undo of duplicate")] {
            document.undoManager.undo()
            try await settle(editor)
            XCTAssertEqual(editor.list.numberOfRows, count, context)
            assertUnmoved(editor, context)
        }
        document.undoManager.redo()
        try await settle(editor)
        XCTAssertEqual(editor.list.numberOfRows, 5)
        assertUnmoved(editor, "redo of duplicate")
    }

    func testUndoneAndRedoneAdditionsKeepEveryRowVisible() async throws {
        let editor = try await open()
        try await add(3, to: editor)
        for _ in 0..<3 {
            editor.document.undoManager.undo()
            try await settle(editor)
        }
        for _ in 0..<3 {
            editor.document.undoManager.redo()
            try await settle(editor)
        }
        XCTAssertEqual(editor.list.numberOfRows, 5)
        assertUnmoved(editor, "undo and redo of three additions")
    }

    func testALongListKeepsItsPositionAndFollowsTheArrowKeys() async throws {
        let editor = try await open(height: 460)
        let list = editor.list
        try await add(12, to: editor)
        XCTAssertGreaterThan(list.rect(ofRow: 13).maxY, editor.clip.bounds.height + 100)
        // At the top, the newest layer is completely visible.
        XCTAssertEqual(editor.clip.bounds.minY, 0)
        XCTAssertTrue(editor.clip.bounds.contains(list.rect(ofRow: 0)))

        // A position chosen by hand stays when a layer is added.
        editor.clip.scroll(to: NSPoint(x: 0, y: 60))
        list.enclosingScrollView?.reflectScrolledClipView(editor.clip)
        try await Task.sleep(for: .milliseconds(150))
        // The new row lies above the visible part; List selects it only once it is shown.
        let count = list.numberOfRows
        try editor.document.addMusicNotes()
        for _ in 0..<100 where list.numberOfRows == count {
            try await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(list.numberOfRows, count + 1)
        XCTAssertEqual(editor.clip.bounds.minY, 60)

        // The arrow keys show the selected layer completely, down to the last row and back.
        func press(_ code: UInt16, _ key: Int) async throws {
            let text = String(try XCTUnwrap(UnicodeScalar(key)))
            list.keyDown(
                with: try XCTUnwrap(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [.numericPad, .function],
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: editor.window.windowNumber, context: nil, characters: text,
                        charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)))
            try await Task.sleep(for: .milliseconds(120))
        }
        XCTAssertTrue(editor.window.makeFirstResponder(list))
        editor.clip.scroll(to: .zero)
        list.enclosingScrollView?.reflectScrolledClipView(editor.clip)
        list.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        try await settle(editor)
        for (code, key, order) in [
            (UInt16(125), NSDownArrowFunctionKey, Array(1..<list.numberOfRows)),
            (UInt16(126), NSUpArrowFunctionKey, Array((0..<list.numberOfRows - 1).reversed())),
        ] {
            for row in order {
                try await press(code, key)
                XCTAssertEqual(list.selectedRow, row)
                XCTAssertEqual(
                    editor.document.selection, editor.document.displayedStructureRows[row].id)
                XCTAssertTrue(
                    editor.clip.bounds.contains(list.rect(ofRow: row)), "selected row \(row)")
            }
        }
    }
}
