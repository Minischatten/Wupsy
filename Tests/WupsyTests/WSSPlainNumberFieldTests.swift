import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

/// The five number fields outside the scene: brush size and opacity of masks, brush size of
/// Flow, added room of the Target Puddle and height of the custom widget. Everything is typed in
/// the windows of the app, in the language the tests run in.
@MainActor final class WSSPlainNumberFieldTests: XCTestCase {
    /// One field in its window.
    @MainActor private struct Entry {
        let name: String
        let window: NSWindow
        /// The name for accessibility clients.
        let title: String
        let digits: Int
        /// Nil where the value is checked only when it is used.
        let range: ClosedRange<Double>?
        /// The value behind the field, where a session holds it.
        var value: (() -> Double)?
        var set: ((Double) -> Void)?

        var field: NSTextField {
            get throws {
                try XCTUnwrap(
                    fields(try XCTUnwrap(window.contentView)).first {
                        $0.accessibilityLabel() == title
                    }, name)
            }
        }
        /// What the field got from the app after its last update.
        var stored: Double {
            get throws {
                let coordinator = try field.delegate as? WSSParameterTextField.Coordinator
                let given = try XCTUnwrap(coordinator?.parent.exactValue, name)
                if let value { XCTAssertEqual(given, value(), name) }
                return given
            }
        }
        var message: Bool {
            texts(window.contentView!).contains(EditorText.numberRange.text)
        }
        private func texts(_ any: Any, _ depth: Int = 0) -> [String] {
            guard depth < 60, let object = any as? NSObject else { return [] }
            func read(_ key: String) -> Any? {
                object.responds(to: NSSelectorFromString(key))
                    ? object.perform(NSSelectorFromString(key))?.takeUnretainedValue() : nil
            }
            return [read("accessibilityValue") as? String, read("accessibilityLabel") as? String]
                .compactMap { $0 }
                + (read("accessibilityChildren") as? [Any] ?? []).flatMap { texts($0, depth + 1) }
        }
        private func fields(_ view: NSView) -> [NSTextField] {
            (view as? NSTextField).map { $0.isEditable ? [$0] : [] }
                ?? view.subviews.flatMap(fields)
        }
        func settle() async throws {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(40))
            window.contentView?.layoutSubtreeIfNeeded()
        }
        /// SwiftUI shows and removes the hint in a later update, which can take longer on a busy
        /// system.
        func expectMessage(_ shown: Bool, _ step: String) async throws {
            let start = ContinuousClock.now
            while message != shown, ContinuousClock.now - start < .seconds(10) {
                try await settle()
            }
            // The next steps say nothing any more, and each would wait for its limit.
            guard message == shown else {
                XCTFail("hint \(shown ? "missing" : "left"): \(step)")
                throw CancellationError()
            }
        }
        enum End { case confirm, tab, leave, cancel, none }
        /// Types over the whole number, or changes nothing without a text.
        func type(_ text: String?, _ end: End) async throws {
            let field = try field
            if field.currentEditor() == nil {
                XCTAssertTrue(window.makeFirstResponder(field), name)
            }
            let editor = try XCTUnwrap(field.currentEditor() as? NSTextView, name)
            if let text {
                editor.selectAll(nil)
                editor.insertText(text, replacementRange: editor.selectedRange())
            }
            switch end {
            case .confirm: editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            case .tab: editor.doCommand(by: #selector(NSResponder.insertTab(_:)))
            case .leave: window.makeFirstResponder(nil)
            case .none: break
            case .cancel: editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            }
            try await settle()
        }
        func shown(_ value: Double) -> String {
            value.formatted(.number.grouping(.never).precision(.fractionLength(0...digits)))
        }
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        enableEnhancedUserInterface()
    }

    /// The same for every field.
    private func check(_ entry: Entry) async throws {
        let name = entry.name
        XCTAssertEqual(try entry.field.stringValue, entry.shown(try entry.stored), name)
        // The field takes the height of one line in its row, not the room the window has.
        XCTAssertLessThan(try XCTUnwrap(entry.field.superview).frame.height, 40, name)
        // Comma and point, whole numbers and decimals, however the entry ends.
        for (text, value) in [
            ("20", 20), ("12,5", 12.5), ("33", 33), ("12.5", 12.5), ("7,25", 7.25),
            ("100", 100), ("12.3456789", 12.3456789),
        ] {
            for end in [Entry.End.confirm, .tab, .leave] {
                try await entry.type("1", .confirm)
                try await entry.type(text, end)
                XCTAssertEqual(try entry.stored, value, accuracy: 1e-12, "\(name) \(text) \(end)")
                XCTAssertEqual(
                    try entry.field.stringValue, entry.shown(value), "\(name) \(text) \(end)")
                XCTAssertEqual(
                    try entry.field.currentEditor() != nil, end == .confirm, "\(name) \(end)")
            }
        }
        // An untouched field keeps the digits it does not show.
        let precise = try entry.stored
        for end in [Entry.End.confirm, .tab, .leave, .cancel] {
            try await entry.type(nil, end)
            XCTAssertEqual(try entry.stored.bitPattern, precise.bitPattern, "\(name) \(end)")
        }
        // Nothing invalid becomes another number.
        var refused = ["", "-", "abc", "12abc", "1.5.2", "1.234,5", "1,234.5", "nan"]
        if let range = entry.range {
            refused += ["-5", "99999", "\(Int(range.upperBound) + 1)"]
        }
        for text in refused {
            for end in [Entry.End.confirm, .tab, .leave] {
                try await entry.type(text, end)
                XCTAssertEqual(try entry.stored, precise, "\(name) \(text)")
                XCTAssertEqual(try entry.field.stringValue, text, "\(name) keeps the entry")
                XCTAssertNotNil(try entry.field.currentEditor(), "\(name) \(text) \(end)")
                try await entry.expectMessage(true, "\(name) \(text) \(end)")
                try await entry.type(nil, .cancel)
                XCTAssertEqual(try entry.field.stringValue, entry.shown(precise), name)
                XCTAssertEqual(try entry.stored.bitPattern, precise.bitPattern, name)
                try await entry.expectMessage(false, "\(name) \(text)")
            }
        }
        // Escape drops a valid entry too.
        try await entry.type("33", .cancel)
        XCTAssertEqual(try entry.stored.bitPattern, precise.bitPattern, name)
        XCTAssertNil(try entry.field.currentEditor(), name)
        // The limits themselves are valid, and the field follows other changes.
        if let range = entry.range {
            for limit in [range.lowerBound, range.upperBound] {
                try await entry.type("\(limit)", .confirm)
                XCTAssertEqual(try entry.stored, limit, "\(name) \(limit)")
            }
            entry.window.makeFirstResponder(nil)
        }
        if let set = entry.set {
            set(42.25)
            try await entry.settle()
            XCTAssertEqual(try entry.stored, 42.25, accuracy: 1e-12, name)
            XCTAssertEqual(try entry.field.stringValue, entry.shown(42.25), name)
        }
    }

    // MARK: Windows

    private func editor(
        _ document: WSSEditorDocument, _ body: (NSWindow) async throws -> Void
    ) async throws {
        let controller = WSSEditorWindowController(document: document, onClose: {})
        controller.showWindow(nil)
        let window = try XCTUnwrap(controller.window)
        window.setContentSize(NSSize(width: 1500, height: 950))
        window.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        try await body(window)
        document.close()
        controller.close()
    }

    func testMaskBrush() async throws {
        let fixture = WSSMaskManagementTests()
        try await fixture.setUp()
        try await fixture.unmask()
        let session = fixture.doc.maskCanvas
        try await editor(fixture.doc) { window in
            session.setBrush(true)
            await session.waitForBrushActivation()
            try await Task.sleep(for: .milliseconds(100))
            let model = fixture.doc.state.workingModel
            let undo = fixture.doc.undoManager.undoActionName
            try await check(
                Entry(
                    name: "mask size", window: window, title: EditorText.brushSizeAX.text,
                    digits: 1, range: 1...session.maximumDiameter, value: { session.diameter },
                    set: { session.setDiameter($0) }))
            try await check(
                Entry(
                    name: "mask opacity", window: window,
                    title: EditorText.maskOpacityPercent.text, digits: 1, range: 0...100,
                    value: { session.opacity * 100 }, set: { session.setOpacity($0 / 100) }))
            // A stroke uses the number typed last, and does not start with an invalid one.
            let size = Entry(
                name: "mask size", window: window, title: EditorText.brushSizeAX.text, digits: 1,
                range: nil, value: { session.diameter })
            try await size.type("9,5", .none)
            XCTAssertTrue(session.begin(SIMD2(8, 8), erase: false))
            XCTAssertEqual(session.diameter, 9.5)
            session.cancelStroke()
            try await size.settle()
            try await size.type("9x", .none)
            XCTAssertFalse(session.begin(SIMD2(8, 8), erase: false))
            XCTAssertEqual(session.diameter, 9.5)
            try await size.type(nil, .cancel)
            // Tool settings are not part of the scene.
            XCTAssertEqual(fixture.doc.state.workingModel, model)
            XCTAssertEqual(fixture.doc.undoManager.undoActionName, undo)
        }
        try await fixture.tearDown()
    }

    func testFlowBrush() async throws {
        let lab = WSSEditorProjectTests()
        try lab.setUpWithError()
        let document = WSSEditorDocument(
            project: try await WSSEditorProjectLoader().load(lab.native()))
        document.select(.layer(document.identity.layers[0].id))
        try document.addEffect(.flow)
        await document.waitForPreview()
        let session = document.directionCanvas
        await session.waitForLoad()
        try await editor(document) { window in
            let model = document.state.workingModel
            try await check(
                Entry(
                    name: "flow size", window: window, title: EditorText.directionDiameter.text,
                    digits: 1, range: session.minimumDiameter...session.maximumDiameter,
                    value: { session.diameter }, set: { session.setDiameter($0) }))
            XCTAssertEqual(document.state.workingModel, model)
        }
        try lab.tearDownWithError()
    }

    func testAddedRoomOfThePuddle() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        let document = try XCTUnwrap(helper.doc)
        try document.addSlimePuddle()
        let id = try XCTUnwrap(document.selection?.layer)
        try await document.setSlimePuddleShape(id, .custom)
        try await editor(document) { window in
            let model = document.state.workingModel
            try await check(
                Entry(
                    name: "puddle room", window: window,
                    title: WSSSlimePuddleText.text("extendAmount"), digits: 0, range: nil))
            XCTAssertEqual(document.state.workingModel, model)
            let entry = Entry(
                name: "puddle room", window: window,
                title: WSSSlimePuddleText.text("extendAmount"), digits: 0, range: nil)
            // The menu item runs the same two steps: finish the entry, then extend by it.
            try await entry.type("12,5", .none)
            XCTAssertTrue(document.finishEditing())
            try await entry.settle()
            let amount = try entry.stored
            XCTAssertEqual(amount, 12.5)
            let before = try XCTUnwrap(document.slimePuddleLayer(id)).size
            try await document.extendSlimePuddlePaintArea(id, side: .left, by: Float(amount))
            let after = try XCTUnwrap(document.slimePuddleLayer(id)).size
            XCTAssertGreaterThan(after.x, before.x)
            document.undoManager.undo()
            XCTAssertEqual(document.slimePuddleLayer(id)?.size, before)
            document.undoManager.redo()
            XCTAssertEqual(document.slimePuddleLayer(id)?.size, after)
            await document.waitForPreview()
            try await entry.settle()
            try await entry.type("4x", .none)
            XCTAssertFalse(document.finishEditing())
            XCTAssertEqual(try entry.stored, amount)
            try await entry.type(nil, .cancel)
        }
        try await helper.tearDown()
    }

    /// On the Widgets page of the main window, up to the applied widget.
    func testWidgetHeight() async throws {
        let domain = testDomain("widget-height.tests")
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomain(forName: domain)
            try? FileManager.default.removeItem(at: root)
        }
        let library = Library(
            maintenance: MaintenanceCoordinator(),
            storage: root.appendingPathComponent("library.json"), defaults: defaults,
            restoreOnLaunch: false, targetScreens: { [] })
        let playlist = WallpaperPlaylist(
            library: library, storage: root.appendingPathComponent("playlists.json"),
            defaults: defaults, restoreOnLaunch: false)
        let widgets = DesktopWidgets(defaults: defaults)
        defer { widgets.shutdownForMaintenance() }
        let window = NSWindow(
            contentRect: NSRect(x: 40, y: 40, width: 1100, height: 1500),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: LibraryView().environmentObject(library)
                .environmentObject(
                    WSSEditorCoordinator(lookup: { try library.wallpaperForEditor(id: $0) })
                )
                .environmentObject(widgets).environmentObject(playlist)
                .defaultAppStorage(defaults))
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        let entry = Entry(
            name: "widget height", window: window, title: EditorText.height.localized(),
            digits: 6, range: nil)
        try await entry.settle()
        func press(_ title: String) async throws {
            func nodes(_ any: Any, _ depth: Int = 0) -> [NSObject] {
                guard depth < 60, let object = any as? NSObject else { return [] }
                let key = #selector(NSAccessibilityProtocol.accessibilityChildren)
                guard object.responds(to: key) else { return [object] }
                let children = object.perform(key)?.takeUnretainedValue() as? [Any]
                return [object] + (children ?? []).flatMap { nodes($0, depth + 1) }
            }
            func text(_ object: NSObject, _ key: String) -> String {
                object.responds(to: NSSelectorFromString(key))
                    ? object.perform(NSSelectorFromString(key))?.takeUnretainedValue() as? String
                        ?? "" : ""
            }
            let button = nodes(window.contentView!).first {
                text($0, "accessibilityRole") == "AXButton"
                    && (text($0, "accessibilityLabel") + text($0, "accessibilityTitle"))
                        .hasPrefix(title)
            }
            _ = try XCTUnwrap(button, title).perform(
                #selector(NSAccessibilityProtocol.accessibilityPerformPress))
            try await entry.settle()
        }
        try await press(ProductText.navWidgets.text)
        try await check(entry)
        let decimal = Locale.current.decimalSeparator == "," ? "210.5" : "210,5"
        try await entry.type(decimal, .confirm)
        try await press(WidgetText.applyCode.localized())
        XCTAssertNil(widgets.error)
        XCTAssertEqual(widgets.custom.height, 210.5)
        // A click leaves the focus in the field. The number typed last counts all the same.
        try await entry.type("300", .none)
        try await press(WidgetText.applyCode.localized())
        XCTAssertEqual(widgets.custom.height, 300)
        XCTAssertEqual(try entry.stored, 300)
        // An invalid one is applied neither as another number nor as the old one.
        try await entry.type("3x0", .none)
        widgets.customEnabled = false
        try await press(WidgetText.applyCode.localized())
        XCTAssertFalse(widgets.customEnabled)
        XCTAssertEqual(try entry.field.stringValue, "3x0")
        XCTAssertTrue(entry.message)
        // A new template replaces what was typed.
        try await press(WidgetText.loadStarter.localized())
        XCTAssertEqual(
            try entry.field.stringValue, entry.shown(CustomWidgetPackage.starter.height))
        XCTAssertFalse(entry.message)
        try await press(WidgetText.applyCode.localized())
        XCTAssertEqual(widgets.custom.height, CustomWidgetPackage.starter.height)
        // The limits are checked when the widget is applied, as before.
        try await entry.type("601", .confirm)
        try await press(WidgetText.applyCode.localized())
        XCTAssertNotNil(widgets.error)
        XCTAssertEqual(widgets.custom.height, CustomWidgetPackage.starter.height)
    }
}
