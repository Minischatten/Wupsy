import AppKit
import XCTest

@testable import Wupsy

/// The number fields of an image layer: center, size, scale and rotation. They show at most
/// three decimals in the notation of the language, and the scene keeps every digit.
@MainActor final class WSSImageNumberFieldTests: XCTestCase {
    private var helper: WSSEditorWorkspaceTests!
    private var doc: WSSEditorDocument!
    private let properties = WSSImageProperty.allCases.filter { $0 != .opacity }
    private var layer: WSSLayerID { doc.identity.layers[0].id }

    override func setUp() async throws {
        _ = NSApplication.shared
        helper = WSSEditorWorkspaceTests()
        try await helper.setUp()
        doc = helper.document()
        doc.select(.layer(layer))
    }
    override func tearDown() async throws {
        doc.close()
        doc = nil
        try await helper.tearDown()
    }

    private func value(_ property: WSSImageProperty) throws -> Float {
        guard case .image(let image) = doc.state.workingModel.layers[0].content else {
            throw WSSDocumentError.invalid("no image layer")
        }
        return property.value(image)
    }
    /// The values an image could not be given by typing three decimals.
    private func setPrecise() throws {
        guard case .image(var image) = doc.state.workingModel.layers[0].content else {
            return XCTFail("no image layer")
        }
        image.transform.center = [-12.345678, 1234.5677]
        image.transform.size = [80.123456, 60.000124]
        image.transform.scale = [1.2345678, 0.012345678]
        image.transform.rotation = -0.78539816
        var model = doc.state.workingModel
        model.layers[0].content = .image(image)
        try doc.mutate(model, name: "Precise", undo: true)
    }

    // MARK: The field with an explicit language

    private func field(_ property: WSSImageProperty, _ locale: Locale) throws -> (
        WSSParameterTextField.Coordinator, NSTextField
    ) {
        let input = WSSParameterTextField(
            value: try value(property), range: property.range, title: property.title,
            maximumFractionDigits: 3, locale: locale
        ) { try self.doc.setImage(property, value: $0, layer: self.layer) }
        let coordinator = input.makeCoordinator()
        let field = NSTextField(string: "")
        coordinator.show(input.value, in: field)
        return (coordinator, field)
    }

    func testBothLanguagesReadCommaAndPointAndStoreEveryDigit() throws {
        for (identifier, separator) in [("de_DE", ","), ("en_US", ".")] {
            let locale = Locale(identifier: identifier)
            for property in properties {
                var entries = [("40", "40"), ("12,5", "12.5"), ("7.1234567", "7.123")]
                if property.range.lowerBound < 0 {
                    entries += [("-45", "-45"), ("-12,3456", "-12.346")]
                }
                for (entry, shown) in entries {
                    let before = doc.state.workingModel
                    let (coordinator, input) = try field(property, locale)
                    input.stringValue = entry
                    XCTAssertTrue(coordinator.accept(input), "\(property) \(entry)")
                    let expected = shown.replacingOccurrences(of: ".", with: separator)
                    XCTAssertEqual(input.stringValue, expected, "\(property)")
                    XCTAssertEqual(try field(property, locale).1.stringValue, expected)
                    let typed = try XCTUnwrap(
                        Float(entry.replacingOccurrences(of: ",", with: ".")))
                    if property == .rotation {
                        // Stored in radians.
                        XCTAssertEqual(try value(property), typed, accuracy: 0.00001)
                    } else {
                        XCTAssertEqual(try value(property).bitPattern, typed.bitPattern)
                    }
                    let after = doc.state.workingModel
                    doc.undoManager.undo()
                    XCTAssertEqual(doc.state.workingModel, before)
                    doc.undoManager.redo()
                    XCTAssertEqual(doc.state.workingModel, after)
                }
            }
        }
    }

    // MARK: The fields of the editor window

    private func fields(_ view: NSView) -> [NSTextField] {
        (view as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? view.subviews.flatMap(fields)
    }
    private func input(_ property: WSSImageProperty, _ window: NSWindow) throws -> NSTextField {
        try XCTUnwrap(
            fields(try XCTUnwrap(window.contentView)).first {
                $0.accessibilityLabel() == property.title
            }, "\(property)")
    }
    private func settle(_ window: NSWindow) async throws {
        window.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(60))
        window.contentView?.layoutSubtreeIfNeeded()
    }
    private func check(_ window: NSWindow, _ expected: [String], line: UInt = #line) async throws {
        let separator = Locale.current.decimalSeparator ?? "."
        let wanted = expected.map { $0.replacingOccurrences(of: ".", with: separator) }
        var shown: [String] = []
        for _ in 0..<60 {
            shown = try properties.map { try input($0, window).stringValue }
            if shown == wanted { return }
            try await settle(window)
        }
        XCTAssertEqual(shown, wanted, line: line)
    }
    private let precise = ["-12.346", "1234.568", "80.123", "60", "1.235", "0.0123", "-45"]

    func testFocusAndLeavingKeepPreciseValues() async throws {
        try setPrecise()
        let controller = WSSEditorWindowController(document: doc, onClose: {})
        controller.showWindow(nil)
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        try await settle(window)
        try await check(window, precise)
        let model = doc.state.workingModel
        let bytes = try model.encoded()
        let revision = doc.state.workingRevision
        for property in properties {
            let field = try input(property, window)
            XCTAssertTrue(window.makeFirstResponder(field))
            let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
            // Return keeps the focus, then the focus moves on.
            editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            XCTAssertNotNil(field.currentEditor(), "\(property)")
            XCTAssertTrue(window.makeFirstResponder(nil))
            try await settle(window)
            XCTAssertEqual(doc.state.workingModel, model, "\(property)")
        }
        XCTAssertEqual(doc.state.workingRevision, revision)
        XCTAssertEqual(try doc.state.workingModel.encoded(), bytes)
        try await check(window, precise)
        doc.undoManager.undo()
        XCTAssertFalse(doc.isDirty)
        doc.undoManager.redo()
        try await check(window, precise)
    }

    func testTransformToolsUpdateTheFields() async throws {
        let controller = WSSEditorWindowController(document: doc, onClose: {})
        controller.showWindow(nil)
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        try await settle(window)
        let original = doc.state.workingModel
        let start = try properties.map { try input($0, window).stringValue }
        XCTAssertFalse(start.contains { $0.hasSuffix(".0") || $0.hasSuffix(",0") })
        for kind: WSSCanvasGesture.Kind in [.move, .scale(2, independent: false), .rotate] {
            var next = try XCTUnwrap(original.layers[0].imageTransform)
            next.center = [-12.345678, 1234.5677]
            next.size = [80.123456, 60.000124]
            next.scale = [1.2345678, 0.012345678]
            next.rotation = -0.78539816
            XCTAssertTrue(doc.beginCanvasTransform(layer, kind: kind))
            try doc.updateCanvasTransform(next)
            doc.endCanvasTransform()
            XCTAssertEqual(doc.state.workingModel.layers[0].imageTransform, next)
            try await check(window, precise)
            XCTAssertEqual(doc.state.workingModel.layers[0].imageTransform, next)
            doc.undoManager.undo()
            XCTAssertEqual(doc.state.workingModel, original)
            for _ in 0..<60 {
                if try properties.map({ try input($0, window).stringValue }) == start { break }
                try await settle(window)
            }
            XCTAssertEqual(try properties.map { try input($0, window).stringValue }, start)
        }
    }

    func testSaveAndReopenKeepEveryDigit() async throws {
        let storage = helper.helper.root.appendingPathComponent("library.json")
        try JSONEncoder().encode([helper.item!]).write(to: storage)
        let store = ManagedWallpaperStore(storage: storage)
        let project = try XCTUnwrap(helper.project)
        doc.close()
        doc = WSSEditorDocument(
            project: project,
            save: { snapshot in
                let candidate = try await WSSManifestSaveValidator().prepare(
                    snapshot, handle: project.handle)
                return try await store.commitWSSManifest(candidate)
            })
        try setPrecise()
        for property in properties {
            let (coordinator, input) = try field(property, Locale(identifier: "de_DE"))
            XCTAssertTrue(coordinator.accept(input))
        }
        let model = doc.state.workingModel
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(helper.item)
        XCTAssertEqual(reopened.document, model)
        XCTAssertEqual(
            reopened.document.layers[0].imageTransform?.center.map(\.bitPattern),
            [Float(-12.345678), 1234.5677].map(\.bitPattern))
    }
}
