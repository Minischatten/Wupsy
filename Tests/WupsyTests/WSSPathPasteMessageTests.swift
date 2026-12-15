import AppKit
import XCTest

@testable import Wupsy

/// A refused path operation must be seen. The tests click **Paste Path**, the
/// whole-path transforms and the path templates in a real editor window and expect
/// a warning sheet that names the reason. Paste Path is a native button and is
/// found among the views. The SwiftUI controls are found in the accessibility
/// tree. All of them are scrolled into view and clicked with the mouse.
@MainActor final class WSSPathPasteMessageTests: XCTestCase {
    private var fixtures: WSSEditorLivePreviewTests!
    private var doc: WSSEditorDocument!
    private var controller: WSSEditorWindowController!
    private var window: NSWindow!
    private var pasteboard: NSPasteboard!
    private var generalChanges = 0

    override func setUp() async throws {
        generalChanges = NSPasteboard.general.changeCount
        pasteboard = NSPasteboard.withUniqueName()
        fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
        let loaded = try await fixtures.project("WSS-Slime-Surface-Flow-Depth-v1")
        doc = WSSEditorDocument(project: loaded, save: { _ in throw CancellationError() })
        doc.pathPasteboard = pasteboard
        controller = WSSEditorWindowController(document: doc, onClose: {})
        controller.showWindow(nil)
        window = try XCTUnwrap(controller.window)
        window.setContentSize(NSSize(width: 1400, height: 900))
        window.makeKeyAndOrderFront(nil)
        enableEnhancedUserInterface()
    }

    override func tearDown() async throws {
        if let window, let sheet = window.attachedSheet { window.endSheet(sheet) }
        // The document first: a changed document would otherwise keep the window
        // open, waiting for a save decision that never comes.
        doc?.close()
        controller?.close()
        XCTAssertFalse(window?.isVisible ?? false, "the editor window stays visible")
        await doc?.waitForDraftCleanup()
        pasteboard?.releaseGlobally()
        try await fixtures?.tearDown()
        XCTAssertEqual(NSPasteboard.general.changeCount, generalChanges)
    }

    private func settle() async throws {
        for _ in 0..<4 {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(60))
        }
    }

    private func inspector(_ view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView,
            String(describing: type(of: scroll)) == "HostingScrollView"
        {
            return scroll
        }
        return view.subviews.lazy.compactMap { self.inspector($0) }.first
    }

    /// Scrolls the native Paste Path button into view and returns a point on its
    /// main part, left of the menu arrow, in window coordinates.
    private func pasteButton() async throws -> NSPoint {
        try await settle()
        let content = try XCTUnwrap(window.contentView)
        let title = WSSPathClipboardText.text("paste")
        let button = try XCTUnwrap(
            views(content).compactMap { $0 as? NSComboButton }.first {
                $0.title == title && !$0.isHiddenOrHasHiddenAncestor
            }, "\(title) is not in the inspector")
        button.scrollToVisible(button.bounds)
        try await settle()
        let point = button.convert(
            NSPoint(x: button.bounds.width / 3, y: button.bounds.midY), to: nil)
        // `hitTest` expects the coordinates of the superview.
        let frameView = try XCTUnwrap(content.superview)
        let hit = try XCTUnwrap(content.hitTest(frameView.convert(point, from: nil)))
        XCTAssertTrue(hit.isDescendant(of: button), "\(title) is covered by \(hit)")
        return point
    }

    /// The buttons, group headers and menus of the editor by accessibility label.
    private func elements() -> [(label: String, object: NSObject)] {
        let roles: [NSAccessibility.Role] = [
            .button, .disclosureTriangle, .menuButton, .popUpButton,
        ]
        func find(_ any: Any, _ depth: Int) -> [(label: String, object: NSObject)] {
            guard depth < 40, let object = any as? NSObject else { return [] }
            func text(_ key: String) -> String {
                guard object.responds(to: Selector((key))) else { return "" }
                let value = object.value(forKey: key)
                // A SwiftUI menu reports its title as an attributed string.
                return value as? String ?? (value as? NSAttributedString)?.string ?? ""
            }
            if roles.map(\.rawValue).contains(text("accessibilityRole")) {
                let label = text("accessibilityLabel")
                return [(label.isEmpty ? text("accessibilityTitle") : label, object)]
            }
            guard object.responds(to: #selector(NSAccessibilityProtocol.accessibilityChildren)),
                let children = object.value(forKey: "accessibilityChildren") as? [Any]
            else { return [] }
            return children.flatMap { find($0, depth + 1) }
        }
        return window.contentView.map { find($0, 0) } ?? []
    }

    /// The middle of the control with this label, in window coordinates.
    private func middle(of label: String) throws -> NSRect {
        let found = elements()
        let element = try XCTUnwrap(
            found.first { $0.label == label }?.object,
            "\(label) is not in the inspector: \(found.map(\.label))")
        let frame = try XCTUnwrap(element.value(forKey: "accessibilityFrame") as? NSRect)
        return window.convertFromScreen(frame)
    }

    /// Scrolls the inspector until the control with this label is on screen and
    /// returns its middle in window coordinates.
    private func control(_ label: String) async throws -> NSPoint {
        try await settle()
        let scroll = try XCTUnwrap(inspector(try XCTUnwrap(window.contentView)))
        let document = try XCTUnwrap(scroll.documentView)
        document.scrollToVisible(document.convert(try middle(of: label), from: nil))
        try await settle()
        let frame = try middle(of: label)
        let point = NSPoint(x: frame.midX, y: frame.midY)
        XCTAssertTrue(
            scroll.convert(scroll.bounds, to: nil).contains(point),
            "\(label) was not scrolled into view: \(frame)")
        return point
    }

    /// A real mouse down and up through a window.
    private func click(_ point: NSPoint, in target: NSWindow) async throws {
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: target.windowNumber, context: nil, eventNumber: 0,
                    clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
        }
        // Queued first: a native control tracks the mouse inside its mouse down.
        NSApp.postEvent(try event(.leftMouseUp), atStart: false)
        target.sendEvent(try event(.leftMouseDown))
        while let up = NSApp.nextEvent(
            matching: .leftMouseUp, until: Date(), inMode: .default, dequeue: true)
        {
            target.sendEvent(up)
        }
        try await settle()
    }

    private func views(_ view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap { views($0) }
    }

    /// Expects the warning sheet with this reason, then closes it with its button.
    private func dismissWarning(
        containing reason: String, title: String? = nil, file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        for _ in 0..<100 where window.attachedSheet == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        let sheet = try XCTUnwrap(
            window.attachedSheet, "No warning: \(reason)", file: file, line: line)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(sheet.isVisible, file: file, line: line)
        let content = try XCTUnwrap(sheet.contentView)
        let shown = views(content).compactMap { ($0 as? NSTextField) }
            .filter { !$0.isHiddenOrHasHiddenAncestor && !$0.visibleRect.isEmpty }.map(
                \.stringValue)
        XCTAssertTrue(
            shown.contains(title ?? WSSPathClipboardText.text("refused")), "\(shown)", file: file,
            line: line)
        XCTAssertTrue(
            shown.contains { $0.contains(reason) }, "\(reason) not in \(shown)", file: file,
            line: line)
        let ok = try XCTUnwrap(
            views(content).compactMap { $0 as? NSButton }.first { $0.title == ProductText.ok.text },
            file: file, line: line)
        let middle = ok.convert(NSPoint(x: ok.bounds.midX, y: ok.bounds.midY), to: nil)
        try await click(middle, in: sheet)
        for _ in 0..<100 where window.attachedSheet != nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNil(window.attachedSheet, file: file, line: line)
    }

    private func put(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private func path(
        type: String = "wupsy.path", version: Int = 1, closed: Bool = false,
        frame: WSSSceneDocumentV1.Region = .init(x: 0, y: 0, width: 400, height: 200),
        anchors: [(Double, Double)] = [(0.1, 0.5), (0.9, 0.5)]
    ) -> String {
        let list = anchors.map {
            "{\"position\": [\($0.0), \($0.1)], \"incoming\": [\($0.0), \($0.1)], "
                + "\"outgoing\": [\($0.0), \($0.1)]}"
        }.joined(separator: ",")
        return "{\"type\": \"\(type)\", \"version\": \(version), "
            + "\"frame\": {\"width\": \(frame.width), \"height\": \(frame.height)}, \"closed\": \(closed), "
            + "\"direction\": \"forward\", \"anchors\": [\(list)]}"
    }

    private func message(_ error: WSSPathClipboardError) -> String { error.localized() }

    func testEveryRefusedPasteOpensAWarningThatNamesTheReason() async throws {
        let slime = doc.identity.layers[6].id
        doc.select(.layer(slime))
        let button = try await pasteButton()
        let model = doc.state.workingModel
        let zigzag = (0..<16).map { (Double($0) / 15, Double($0 % 2)) }
        // The interval message carries a computed number; its words are enough.
        let interval = String(
            WSSSlimeTimingError.flowMinimum(0).localized(language: nil).prefix(25))
        let cases: [(String, String)] = [
            (path(closed: true, anchors: [(0.1, 0.5), (0.5, 0.9), (0.9, 0.5)]), message(.closed)),
            (path(version: 3), message(.version)),
            ("just some text", message(.notJSON)),
            (path(type: "wupsy.color"), message(.notPathData)),
            ("{\"type\": \"wupsy.path\", \"version\": 1}", message(.field("frame"))),
            (path(anchors: (0..<17).map { (Double($0) / 20, 0.5) }), message(.anchorCount)),
            (path(anchors: [(0.1, 0.5), (1.5, 0.5)]), message(.coordinates)),
            (path(frame: try XCTUnwrap(doc.slimeLayer(slime)).region, anchors: zigzag), interval),
            // The same again: a closed warning does not block the next one.
            ("just some text", message(.notJSON)),
            ("just some text", message(.notJSON)),
        ]
        for (text, reason) in cases {
            put(text)
            try await click(button, in: window)
            try await dismissWarning(containing: reason)
            XCTAssertEqual(doc.state.workingModel, model, reason)
            XCTAssertFalse(doc.undoManager.canUndo, reason)
        }

        // After all of that a valid path still pastes, without any warning.
        put(path())
        try await click(button, in: window)
        XCTAssertNil(window.attachedSheet)
        XCTAssertNotEqual(doc.state.workingModel, model)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertFalse(doc.undoManager.canUndo)
    }

    func testMusicNotesShowTheWarningToo() async throws {
        try doc.addMusicNotes()
        let id = try XCTUnwrap(doc.selection?.layer)
        try doc.setMusicNotesPathEnabled(true, layer: id)
        doc.undoManager.removeAllActions()
        let button = try await pasteButton()
        let model = doc.state.workingModel
        put("just some text")
        try await click(button, in: window)
        try await dismissWarning(containing: message(.notJSON))
        pasteboard.clearContents()
        try await click(button, in: window)
        try await dismissWarning(containing: message(.empty))
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertFalse(doc.undoManager.canUndo)
        put(path(closed: true, anchors: [(0.1, 0.5), (0.5, 0.9), (0.9, 0.5)]))
        try await click(button, in: window)
        XCTAssertNil(window.attachedSheet)
        XCTAssertEqual(doc.pathLayer(id)?.path?.closed, true)
    }

    private var notChanged: String { Localization.string(key: "editor.path.notChanged") }

    private func transformButton(_ key: String) async throws -> NSPoint {
        try await control(WSSPathTransformText.text(key))
    }

    private func openTransformGroup() async throws {
        let header = try await control(WSSPathTransformText.text("title"))
        try await click(header, in: window)
    }

    func testRefusedTransformsOfSlimeOpenAWarning() async throws {
        let slime = doc.identity.layers[6].id
        doc.select(.layer(slime))
        try await openTransformGroup()
        let model = doc.state.workingModel
        // So much longer a path needs a longer emission interval.
        doc.pathTransformInput.size = 600
        let interval = String(
            WSSSlimeTimingError.flowMinimum(0).localized(language: nil).prefix(25))
        let scale = try await transformButton("scale")
        for _ in 0..<2 {
            try await click(scale, in: window)
            try await dismissWarning(containing: interval, title: notChanged)
            XCTAssertEqual(doc.state.workingModel, model)
            XCTAssertFalse(doc.undoManager.canUndo)
        }
        // Then a valid change through the same button.
        doc.pathTransformInput.size = 90
        try await click(try await transformButton("scale"), in: window)
        XCTAssertNil(window.attachedSheet)
        XCTAssertNotEqual(doc.state.workingModel, model)
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertFalse(doc.undoManager.canUndo)
    }

    func testRefusedTransformsOfMusicNotesOpenAWarning() async throws {
        try doc.addMusicNotes()
        let id = try XCTUnwrap(doc.selection?.layer)
        try doc.setMusicNotesPathEnabled(true, layer: id)
        try doc.changeMusicNotesPlacement(id, name: "Setup") {
            $0.region = .init(x: 0, y: 0, width: 900, height: 300)
        }
        doc.undoManager.removeAllActions()
        try await openTransformGroup()
        let model = doc.state.workingModel
        // 9,000 units are more than a movement rectangle may have.
        doc.pathTransformInput.size = 1000
        let reason: String
        do {
            _ = try model.layers.last!.content.transformingPath(.scale(x: 10, y: 10))
            return XCTFail("The change must be invalid")
        } catch { reason = EditorErrorPresentation.message(error) }
        try await click(try await transformButton("scale"), in: window)
        try await dismissWarning(containing: reason, title: notChanged)
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertFalse(doc.undoManager.canUndo)
        try await click(try await transformButton("mirrorHorizontal"), in: window)
        XCTAssertNil(window.attachedSheet)
        XCTAssertTrue(doc.undoManager.canUndo)
    }

    /// Opens the template menu with a click and chooses an entry of the real menu.
    private func choose(_ template: WSSMusicNotesPath.EditorTemplate) async throws {
        let title = WSSMusicNotesText.text(template.rawValue)
        var chosen = false
        let observer = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
        ) { notification in
            MainActor.assumeIsolated {
                guard let menu = notification.object as? NSMenu else { return }
                RunLoop.main.perform(inModes: [.common]) {
                    MainActor.assumeIsolated {
                        menu.update()
                        if let index = menu.items.firstIndex(where: { $0.title == title }) {
                            chosen = true
                            menu.performActionForItem(at: index)
                        }
                        menu.cancelTrackingWithoutAnimation()
                    }
                }
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        let menu = try await control(WSSMusicNotesText.text("pathTemplates"))
        try await click(menu, in: window)
        for _ in 0..<100 where !chosen { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(chosen, "The menu offers no \(title)")
        try await settle()
    }

    func testARefusedTemplateOpensAWarning() async throws {
        let slime = doc.identity.layers[6].id
        doc.select(.layer(slime))
        // A short path with an interval that just suffices for it.
        try doc.changeSlime(slime, name: "Setup") {
            $0.path = .init(
                enabled: true, closed: false, direction: .forward,
                anchors: [
                    .init(position: [0.48, 0.5], incoming: [0.48, 0.5], outgoing: [0.48, 0.5]),
                    .init(position: [0.52, 0.5], incoming: [0.52, 0.5], outgoing: [0.52, 0.5]),
                ])
        }
        let layer = try XCTUnwrap(doc.slimeLayer(slime))
        let minimum = layer.minimumFlowInterval(
            lifetime: try layer.flow(canvasHeight: 0).budgetWindow)
        try doc.changeSlime(slime, name: "Setup") {
            $0.configuration.dropInterval = (minimum * 100).rounded(.up) / 100
        }
        doc.undoManager.removeAllActions()
        let model = doc.state.workingModel
        let interval = String(
            WSSSlimeTimingError.flowMinimum(0).localized(language: nil).prefix(25))
        try await choose(.openArc)
        try await dismissWarning(containing: interval, title: notChanged)
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertFalse(doc.undoManager.canUndo)

        // With a long enough interval the same template is applied silently.
        try doc.changeSlime(slime, name: "Setup") { $0.configuration.dropInterval = 30 }
        try await choose(.openArc)
        XCTAssertNil(window.attachedSheet)
        XCTAssertEqual(doc.slimeLayer(slime)?.path?.anchors.count, 4)
    }
}
