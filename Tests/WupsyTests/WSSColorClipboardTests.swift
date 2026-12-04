import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

final class WSSColorClipboardValueTests: XCTestCase {
    private var pasteboard: NSPasteboard!
    override func setUp() { pasteboard = NSPasteboard.withUniqueName() }
    override func tearDown() { pasteboard.releaseGlobally() }

    func testWupsyFormatKeepsEveryStoredBit() throws {
        var generator = SystemRandomNumberGenerator()
        var colors: [WSSClipboardColor] = [
            .init(space: .sRGB, red: 0, green: 1, blue: 0.5),
            .init(space: .linearSRGB, red: .ulpOfOne, green: 1.0.nextDown, blue: 1.0 / 3),
        ]
        for _ in 0..<200 {
            colors.append(
                .init(
                    WSSFogConfiguration.Color(
                        red: .random(in: 0...1, using: &generator), green: .random(in: 0...1),
                        blue: .random(in: 0...1))))
            colors.append(
                .init(
                    space: .linearSRGB, red: .random(in: 0...1), green: .random(in: 0...1),
                    blue: .random(in: 0...1)))
        }
        for color in colors {
            WSSColorPasteboard.copy(color, to: pasteboard)
            let read = try XCTUnwrap(WSSColorPasteboard.color(in: pasteboard))
            XCTAssertEqual(read.space, color.space)
            XCTAssertEqual(read.red.bitPattern, color.red.bitPattern)
            XCTAssertEqual(read.green.bitPattern, color.green.bitPattern)
            XCTAssertEqual(read.blue.bitPattern, color.blue.bitPattern)
            XCTAssertEqual(pasteboard.string(forType: .string), color.hex)
        }
    }

    func testHexImportAndExport() throws {
        let parsed = try XCTUnwrap(WSSClipboardColor(hex: " #1a2B3c\n"))
        XCTAssertEqual(
            parsed, .init(space: .sRGB, red: 26.0 / 255, green: 43.0 / 255, blue: 60.0 / 255))
        XCTAssertEqual(parsed.hex, "#1A2B3C")
        XCTAssertEqual(WSSClipboardColor(hex: "1A2B3C"), parsed)
        XCTAssertEqual(WSSClipboardColor(hex: "#fA0")?.hex, "#FFAA00")
        for invalid in [
            "", "#", "FA0", "bad", "#12345", "#1234", "#1234567", "#11223344", "11223344",
            "#GG0000", "0x112233", "##112233", "#11 22 33", "rgb(1,2,3)", "#１１２２３３",
        ] {
            XCTAssertNil(WSSClipboardColor(hex: invalid), invalid)
        }
        // Every 8-bit value survives both storage models.
        for byte in 0...255 {
            let text = String(format: "#%02X%02X%02X", byte, 255 - byte, byte)
            let color = try XCTUnwrap(WSSClipboardColor(hex: text))
            XCTAssertEqual(WSSClipboardColor(color.sdrColor).hex, text)
            XCTAssertEqual(WSSClipboardColor(color.linearColor).hex, text)
            XCTAssertEqual(color.converted(to: .linearSRGB).hex, text)
        }
        WSSColorPasteboard.copyHex(parsed, to: pasteboard)
        XCTAssertNil(WSSColorPasteboard.color(in: pasteboard))
        XCTAssertEqual(WSSColorPasteboard.hexColor(in: pasteboard), parsed)
    }

    func testConversionBetweenStorageSpaces() {
        let middle = WSSClipboardColor(space: .sRGB, red: 0.5, green: 0.02, blue: 1)
        let linear = middle.converted(to: .linearSRGB)
        XCTAssertEqual(linear.red, 0.214041140482, accuracy: 1e-10)
        XCTAssertEqual(linear.green, 0.02 / 12.92, accuracy: 1e-15)
        XCTAssertEqual(linear.blue, 1, accuracy: 1e-15)
        XCTAssertEqual(linear.converted(to: .linearSRGB), linear)
        // A round trip through the other model stays within Float precision.
        for step in 0...10_000 {
            let value = Float(step) / 10_000
            let source = WSSFogConfiguration.Color(red: value, green: value, blue: value)
            let back = WSSClipboardColor(WSSClipboardColor(source).linearColor).sdrColor
            XCTAssertEqual(back.red, value, accuracy: max(value.ulp * 2, 1e-9))
            // A Double target loses nothing visible to a Float.
            let wide = WSSClipboardColor(source).converted(to: .linearSRGB)
            XCTAssertEqual(wide.converted(to: .sRGB).sdrColor, source)
        }
    }

    func testUnsupportedPasteboardContentIsRejected() {
        func rejected(_ json: String, line: UInt = #line) {
            pasteboard.clearContents()
            pasteboard.setData(Data(json.utf8), forType: WSSColorPasteboard.type)
            XCTAssertNil(WSSColorPasteboard.color(in: pasteboard), line: line)
        }
        rejected("")
        rejected("not json")
        rejected(#"{"version":2,"color":{"space":"srgb","red":0,"green":0,"blue":0}}"#)
        rejected(#"{"version":1,"color":{"space":"p3","red":0,"green":0,"blue":0}}"#)
        rejected(#"{"version":1,"color":{"space":"srgb","red":1.5,"green":0,"blue":0}}"#)
        rejected(#"{"version":1,"color":{"space":"srgb","red":-0.1,"green":0,"blue":0}}"#)
        rejected(#"{"version":1,"color":{"space":"srgb","red":0,"green":0}}"#)
        pasteboard.clearContents()
        XCTAssertNil(WSSColorPasteboard.color(in: pasteboard))
        XCTAssertNil(WSSColorPasteboard.hexColor(in: pasteboard))
    }

    func testMenuAndTooltipAreLocalized() {
        let expected: [(EditorText, String, String)] = [
            (.copyColor, "Copy Color", "Farbe kopieren"),
            (.pasteColor, "Paste Color", "Farbe einfügen"),
            (.copyHexValue, "Copy HEX Value", "HEX-Wert kopieren"),
            (.pasteHexValue, "Paste HEX Value", "HEX-Wert einfügen"),
            (
                .colorClipboardHelp, "Right-click to copy or paste the color.",
                "Rechtsklick zum Kopieren oder Einfügen der Farbe."
            ),
        ]
        for (text, english, german) in expected {
            XCTAssertEqual(text.localized(language: "en"), english)
            XCTAssertEqual(text.localized(language: "de"), german)
        }
    }
}

/// The real inspector fields, hosted in windows and operated through their menus.
@MainActor final class WSSColorClipboardEditorTests: XCTestCase {
    private var editors: [WSSMaskEditingTests] = []
    private var windows: [NSWindow] = []
    private var pasteboard: NSPasteboard!

    override func setUp() async throws { pasteboard = NSPasteboard.withUniqueName() }
    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
        for editor in editors { try await editor.tearDown() }
        editors = []
        pasteboard.releaseGlobally()
    }

    private func editor() async throws -> WSSEditorDocument {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        editors.append(helper)
        return helper.doc
    }

    private func host(_ view: some View) async throws -> NSView {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 3200),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(
            rootView: VStack {
                view
                Spacer()
            }.frame(width: 400).environment(\.wssColorPasteboard, pasteboard))
        window.contentView = hosting
        window.orderFront(nil)
        windows.append(window)
        try await settle(hosting)
        return hosting
    }

    private func settle(_ view: NSView) async throws {
        for _ in 0..<5 {
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func views<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
        if let match = view as? T { return [match] }
        return view.subviews.flatMap { views(type, in: $0) }
    }

    /// Top to bottom.
    private func fields(_ view: NSView) -> [WSSColorClipboardView] {
        views(WSSColorClipboardView.self, in: view).sorted {
            $0.convert($0.bounds, to: nil).midY > $1.convert($1.bounds, to: nil).midY
        }
    }

    private func choose(_ title: EditorText, _ field: WSSColorClipboardView) throws {
        let menu = field.contextMenu()
        let index = menu.indexOfItem(withTitle: title.text)
        XCTAssertTrue(try XCTUnwrap(menu.item(at: index)).isEnabled, title.text)
        menu.performActionForItem(at: index)
    }

    private func enabled(_ field: WSSColorClipboardView) -> [Bool] {
        field.contextMenu().items.filter { !$0.isSeparatorItem }.map(\.isEnabled)
    }

    private func values(_ model: WSSSceneDocumentV1) throws -> [String: String] {
        var result: [String: String] = [:]
        func walk(_ value: Any, _ path: String) {
            if let object = value as? [String: Any] {
                for (key, entry) in object { walk(entry, path + "/" + key) }
            } else if let array = value as? [Any] {
                for (index, entry) in array.enumerated() { walk(entry, path + "/\(index)") }
            } else {
                result[path] = "\(value)"
            }
        }
        walk(try JSONSerialization.jsonObject(with: model.encoded()), "")
        return result
    }

    private struct Inspector {
        var name: String
        var document: WSSEditorDocument
        var view: NSView
        var count: Int
    }

    private func inspectors(_ doc: WSSEditorDocument) async throws -> [Inspector] {
        func layer() throws -> WSSLayerID { try XCTUnwrap(doc.selection?.layer) }
        var result: [Inspector] = []
        func add(_ name: String, _ count: Int, _ view: some View) async throws {
            result.append(
                .init(name: name, document: doc, view: try await host(view), count: count))
        }
        try doc.addSlime()
        try await add("slime", 2, WSSSlimeParameterControls(document: doc, layer: layer()))
        try doc.addSlimePuddle()
        try await add("puddle", 2, WSSSlimePuddleParameterControls(document: doc, layer: layer()))
        try doc.addFog()
        try await add("fog", 1, WSSFogParameterControls(document: doc, layer: layer()))
        try doc.addMusicNotes()
        let notes = try layer()
        try doc.changeMusicNotesStaff(notes, name: "Staff") { $0.enabled = true }
        try await add("notes", 2, WSSMusicNotesParameterControls(document: doc, layer: notes))
        try doc.addMusicNotes()
        let single = try layer()
        try doc.changeMusicNotesPlacement(single, name: "Single") {
            $0.placement = .freeSingle
            $0.freeSymbol = .init()
        }
        try await add(
            "single note", 1, WSSMusicNotesParameterControls(document: doc, layer: single))
        try doc.addStarfield()
        let stars = try layer()
        try doc.changeStarfield(stars, name: "Milky") { $0.starfield.milkyWay.enabled = true }
        try await add("starfield", 2, WSSStarfieldParameterControls(document: doc, layer: stars))
        try doc.addStorm()
        let storm = try layer()
        try doc.setStormIlluminationEnabled(true, layer: storm)
        try await add("storm", 2, WSSStormParameterControls(document: doc, layer: storm))
        try doc.addTrail()
        try await add("trail", 2, WSSTrailParameterControls(document: doc, layer: layer()))
        return result
    }

    func testEveryColorFieldPastesOnlyItsColorAsOneUndoStep() async throws {
        let doc = try await editor()
        let all = try await inspectors(doc)
        let source = WSSClipboardColor(space: .sRGB, red: 0.8125, green: 0.25, blue: 0.4375)
        var total = 0
        for inspector in all {
            try await settle(inspector.view)
            XCTAssertEqual(fields(inspector.view).count, inspector.count, inspector.name)
            for index in 0..<inspector.count {
                let context = "\(inspector.name) \(index)"
                let field = try XCTUnwrap(fields(inspector.view)[safe: index], context)
                doc.undoManager.removeAllActions()
                let before = doc.state.workingModel
                let original = field.color

                // Copying never changes the document.
                try choose(.copyColor, field)
                XCTAssertEqual(WSSColorPasteboard.color(in: pasteboard), original, context)
                try choose(.copyHexValue, field)
                XCTAssertEqual(pasteboard.string(forType: .string), original.hex, context)
                XCTAssertEqual(enabled(field), [true, false, true, true], context)
                XCTAssertEqual(doc.state.workingModel, before, context)
                XCTAssertFalse(doc.undoManager.canUndo, context)

                for hex in [false, true] {
                    if hex {
                        pasteboard.clearContents()
                        pasteboard.setString("#3366CC", forType: .string)
                    } else {
                        WSSColorPasteboard.copy(source, to: pasteboard)
                    }
                    let incoming = hex ? try XCTUnwrap(WSSClipboardColor(hex: "#3366CC")) : source
                    try choose(hex ? .pasteHexValue : .pasteColor, field)
                    // Long enough for the pickers' delayed end of interaction.
                    try await Task.sleep(for: .milliseconds(550))
                    try await settle(inspector.view)
                    let pasted = try XCTUnwrap(fields(inspector.view)[safe: index], context)
                    let target = incoming.converted(to: original.space)
                    // Storage is Float for some models and Double for others.
                    XCTAssertEqual(pasted.color.red, target.red, accuracy: 1e-7, context)
                    XCTAssertEqual(pasted.color.green, target.green, accuracy: 1e-7, context)
                    XCTAssertEqual(pasted.color.blue, target.blue, accuracy: 1e-7, context)
                    let after = doc.state.workingModel
                    let old = try values(before)
                    let new = try values(after)
                    // A default reflection colour is first written by its change.
                    let changed = Set(old.keys).union(new.keys).filter { old[$0] != new[$0] }
                    XCTAssertEqual(changed.count, 3, "\(context) \(changed)")
                    XCTAssertTrue(
                        changed.allSatisfy {
                            ["red", "green", "blue", "r", "g", "b"].contains(
                                String($0.split(separator: "/").last!))
                        }, "\(context) \(changed)")
                    doc.undoManager.undo()
                    XCTAssertEqual(doc.state.workingModel, before, context)
                    XCTAssertFalse(doc.undoManager.canUndo, context)
                    doc.undoManager.redo()
                    XCTAssertEqual(doc.state.workingModel, after, context)
                    doc.undoManager.undo()
                    try await settle(inspector.view)
                    XCTAssertEqual(doc.state.workingModel, before, context)
                }

                // Pasting the own value and unusable content change nothing.
                let current = try XCTUnwrap(fields(inspector.view)[safe: index], context)
                doc.undoManager.removeAllActions()
                WSSColorPasteboard.copy(current.color, to: pasteboard)
                try choose(.pasteColor, current)
                pasteboard.clearContents()
                pasteboard.setString("no color", forType: .string)
                XCTAssertEqual(enabled(current), [true, false, true, false], context)
                let menu = current.contextMenu()
                menu.performActionForItem(
                    at: menu.indexOfItem(withTitle: EditorText.pasteColor.text))
                XCTAssertEqual(doc.state.workingModel, before, context)
                XCTAssertFalse(doc.undoManager.canUndo, context)
                total += 1
            }
        }
        XCTAssertEqual(total, 14)
    }

    func testExactTransferBetweenEffectsAndEditorWindows() async throws {
        let first = try await editor()
        let second = try await editor()
        try first.addSlime()
        let slime = try XCTUnwrap(first.selection?.layer)
        let exact = WSSFogConfiguration.Color(red: 0.123456, green: 0.654321, blue: 1.0 / 3)
        try first.changeSlime(slime, name: "Color") { $0.configuration.color = exact }
        try second.addSlimePuddle()
        let puddle = try XCTUnwrap(second.selection?.layer)
        try second.addStarfield()
        let stars = try XCTUnwrap(second.selection?.layer)
        try second.addStorm()
        let storm = try XCTUnwrap(second.selection?.layer)

        let source = try await host(WSSSlimeParameterControls(document: first, layer: slime))
        let target = try await host(
            WSSSlimePuddleParameterControls(document: second, layer: puddle))
        try choose(.copyColor, fields(source)[0])
        try choose(.pasteColor, fields(target)[0])
        XCTAssertEqual(second.slimePuddleLayer(puddle)?.configuration.color, exact)

        // Linear Double storage keeps a pasted Double bit for bit and returns the
        // original sRGB Float.
        let starView = try await host(WSSStarfieldParameterControls(document: second, layer: stars))
        try choose(.pasteColor, fields(starView)[0])
        let linear = WSSClipboardColor(exact).converted(to: .linearSRGB)
        XCTAssertEqual(second.starfieldLayer(stars)?.starfield.red, linear.red)
        XCTAssertEqual(second.starfieldLayer(stars)?.starfield.green, linear.green)
        XCTAssertEqual(second.starfieldLayer(stars)?.starfield.blue, linear.blue)
        try await settle(starView)
        try choose(.copyColor, fields(starView)[0])
        let stormView = try await host(WSSStormParameterControls(document: second, layer: storm))
        try choose(.pasteColor, fields(stormView)[0])
        XCTAssertEqual(second.stormLayer(storm)?.storm.red, linear.red)
        XCTAssertEqual(second.stormLayer(storm)?.storm.blue, linear.blue)
        try first.changeSlime(slime, name: "Reset") {
            $0.configuration.color = .init(red: 0, green: 0, blue: 0)
        }
        try await settle(source)
        try choose(.pasteColor, fields(source)[0])
        XCTAssertEqual(first.slimeLayer(slime)?.configuration.color, exact)

        // Saved and reopened without another conversion.
        let saved = await second.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(second.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, second.state.workingModel)
    }

    func testOnlyContextClicksReachTheClipboardLayer() async throws {
        let doc = try await editor()
        for inspector in try await inspectors(doc) where ["fog", "trail"].contains(inspector.name) {
            let field = fields(inspector.view)[0]
            let window = try XCTUnwrap(inspector.view.window)
            XCTAssertEqual(field.toolTip, EditorText.colorClipboardHelp.text)
            let well = try XCTUnwrap(
                views(NSColorWell.self, in: inspector.view).first {
                    $0.convert($0.bounds, to: nil).intersects(field.convert(field.bounds, to: nil))
                }, inspector.name)
            let point = well.convert(
                NSPoint(x: well.bounds.midX, y: well.bounds.midY), to: nil)
            func hit(_ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags = []) throws
                -> NSView?
            {
                let event = try XCTUnwrap(
                    NSEvent.mouseEvent(
                        with: type, location: point, modifierFlags: flags,
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                        clickCount: 1, pressure: 1))
                NSApp.postEvent(event, atStart: true)
                // Dequeuing makes it the application's current event.
                _ = NSApp.nextEvent(
                    matching: .init(rawValue: 1 << UInt64(type.rawValue)),
                    until: Date(timeIntervalSinceNow: 1), inMode: .default, dequeue: true)
                XCTAssertEqual(NSApp.currentEvent?.type, type)
                return inspector.view.hitTest(
                    inspector.view.superview!.convert(point, from: nil))
            }
            XCTAssertTrue(try hit(.rightMouseDown) === field, inspector.name)
            XCTAssertTrue(try hit(.leftMouseDown, .control) === field, inspector.name)
            let left = try XCTUnwrap(hit(.leftMouseDown), inspector.name)
            XCTAssertTrue(left === well || left.isDescendant(of: well), "\(inspector.name) \(left)")
        }
    }

    func testPasteIntoAnActiveColorWellStaysExact() async throws {
        let doc = try await editor()
        let source = WSSClipboardColor(space: .sRGB, red: 0.123456, green: 0.654321, blue: 0.2)
        for inspector in try await inspectors(doc) where ["fog", "trail"].contains(inspector.name) {
            let field = fields(inspector.view)[0]
            let well = try XCTUnwrap(
                views(NSColorWell.self, in: inspector.view).first {
                    $0.convert($0.bounds, to: nil).intersects(field.convert(field.bounds, to: nil))
                })
            well.activate(true)
            try await settle(inspector.view)
            doc.undoManager.removeAllActions()
            let before = doc.state.workingModel
            WSSColorPasteboard.copy(source, to: pasteboard)
            try choose(.pasteColor, field)
            try await Task.sleep(for: .milliseconds(550))
            try await settle(inspector.view)
            XCTAssertFalse(well.isActive)
            let value = fields(inspector.view)[0].color
            let target = source.converted(to: value.space)
            XCTAssertEqual(Float(value.red), Float(target.red), inspector.name)
            XCTAssertEqual(Float(value.green), Float(target.green), inspector.name)
            doc.undoManager.undo()
            XCTAssertEqual(doc.state.workingModel, before, inspector.name)
            XCTAssertFalse(doc.undoManager.canUndo, inspector.name)
            NSColorPanel.shared.close()
        }
    }
}

extension Array {
    fileprivate subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
