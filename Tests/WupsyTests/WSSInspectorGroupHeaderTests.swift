import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

/// The collapsible group headers of the effect and layer inspectors: the whole row
/// toggles once per real mouse click, and toggling never touches the document.
/// Synthetic projects in isolated folders only.
@MainActor final class WSSInspectorGroupHeaderTests: XCTestCase {
    private var lab: WSSEditorProjectTests!
    private var window: NSWindow!
    override func setUp() async throws {
        _ = NSApplication.shared
        enableEnhancedUserInterface()
        lab = WSSEditorProjectTests()
        try lab.setUpWithError()
    }
    override func tearDown() async throws {
        window?.close()
        window = nil
        try lab.tearDownWithError()
        lab = nil
    }

    private func open() async throws -> WSSEditorDocument {
        let item = try lab.native()
        let json: [String: Any] = [
            "format": "wss-scene", "version": 1, "title": "Group headers",
            "canvas": ["width": 64, "height": 64],
            "layers": [
                [
                    "image": "assets/base.png",
                    "transform": ["center": [32, 32], "size": [64, 64]], "composition": "replace",
                ]
            ],
        ]
        try JSONSerialization.data(withJSONObject: json).write(to: item.url)
        let project = try await WSSEditorProjectLoader().load(item)
        return WSSEditorDocument(project: project, save: { _ in throw CancellationError() })
    }

    private func show<Content: View>(_ content: Content, height: CGFloat) async throws {
        let host = NSHostingView(
            rootView: VStack(alignment: .leading) {
                content.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }.frame(width: 360, height: height))
        host.frame = NSRect(x: 0, y: 0, width: 360, height: height)
        window = NSWindow(
            contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        try await settle()
    }

    private func settle() async throws {
        for _ in 0..<4 {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(60))
        }
    }

    private func nodes(_ any: Any, _ depth: Int = 0) -> [NSObject] {
        guard depth < 40, let object = any as? NSObject else { return [] }
        var result = [object]
        if object.responds(to: #selector(NSAccessibilityProtocol.accessibilityChildren)),
            let children = object.value(forKey: "accessibilityChildren") as? [Any]
        {
            result += children.flatMap { nodes($0, depth + 1) }
        }
        return result
    }
    private func string(_ object: NSObject, _ key: String) -> String? {
        object.responds(to: NSSelectorFromString(key)) ? object.value(forKey: key) as? String : nil
    }
    private func header(_ title: String) -> NSObject? {
        nodes(window.contentView!).first {
            string($0, "accessibilityRole") == NSAccessibility.Role.disclosureTriangle.rawValue
                && string($0, "accessibilityLabel")?.contains(title) == true
        }
    }
    private func frame(_ title: String) throws -> NSRect {
        let object = try XCTUnwrap(header(title), "no group header: \(title)")
        return try XCTUnwrap(object.value(forKey: "accessibilityFrame") as? NSRect)
    }
    /// The state a disclosure triangle reports to VoiceOver.
    private func isExpanded(_ title: String) throws -> Bool {
        let object = try XCTUnwrap(header(title), title)
        let value = try XCTUnwrap(object.value(forKey: "accessibilityValue") as? NSNumber, title)
        return value.boolValue
    }

    /// A real mouse down and up through the window, at a point in screen coordinates.
    private func click(_ screen: NSPoint) async throws {
        let point = window.convertPoint(fromScreen: screen)
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                    clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
        }
        // Queued first: a native control tracks the mouse inside its mouse down.
        NSApp.postEvent(try event(.leftMouseUp), atStart: false)
        window.sendEvent(try event(.leftMouseDown))
        while let up = NSApp.nextEvent(
            matching: .leftMouseUp, until: Date(), inMode: .default, dequeue: true)
        {
            window.sendEvent(up)
        }
        try await settle()
    }

    /// Chevron, gap beside it, title, free space, right edge, upper and lower edge: each
    /// click changes the state exactly once. Clicks outside the row change nothing.
    private func assertWholeRowToggles(_ title: String) async throws {
        let width = try frame(title).width
        XCTAssertGreaterThan(width, 330, "\(title): the header must span the row")
        let spots: [(String, (NSRect) -> NSPoint)] = [
            ("chevron", { NSPoint(x: $0.minX + 6, y: $0.midY) }),
            ("gap", { NSPoint(x: $0.minX + 15, y: $0.midY) }),
            ("title", { NSPoint(x: $0.minX + 45, y: $0.midY) }),
            ("free space", { NSPoint(x: $0.maxX - 45, y: $0.midY) }),
            ("right edge", { NSPoint(x: $0.maxX - 2, y: $0.midY) }),
            ("upper edge", { NSPoint(x: $0.midX, y: $0.maxY - 2) }),
            ("lower edge", { NSPoint(x: $0.midX, y: $0.minY + 2) }),
        ]
        for (name, spot) in spots {
            for _ in 0..<2 {
                let before = try isExpanded(title)
                try await click(spot(try frame(title)))
                XCTAssertEqual(try isExpanded(title), !before, "\(title): \(name)")
            }
        }
    }

    func testRippleAdvancedHeaderTogglesOverItsWholeRow() async throws {
        let doc = try await open()
        defer { doc.close() }
        let image = try XCTUnwrap(doc.identity.layers.first?.id)
        doc.select(.layer(image))
        try doc.addEffect(.ripple, seed: 1)
        let effect = try XCTUnwrap(doc.identity.layers[0].effects.last)
        try await show(
            WSSEditorParameterControls(document: doc, layerID: image, effectID: effect),
            height: 1400)
        let title = EditorText.rippleAdvanced.text
        XCTAssertFalse(try isExpanded(title), "starts closed")
        let model = doc.state.workingModel
        let undo = doc.undoManager.undoActionName
        let focus = window.firstResponder
        try await assertWholeRowToggles(title)
        XCTAssertFalse(try isExpanded(title))
        XCTAssertTrue(window.firstResponder === focus, "a click must not move the focus")
        // The content really appears, not only the reported state.
        func seedFields(_ view: NSView) -> Int {
            ((view as? NSTextField)?.accessibilityLabel() == EditorText.rippleSeed.text ? 1 : 0)
                + view.subviews.reduce(0) { $0 + seedFields($1) }
        }
        XCTAssertEqual(seedFields(window.contentView!), 0)
        let closed = try frame(title)
        try await click(NSPoint(x: closed.maxX - 45, y: closed.midY))
        XCTAssertEqual(seedFields(window.contentView!), 1)
        // Beside the row nothing toggles.
        let row = try frame(title)
        try await click(NSPoint(x: row.midX, y: row.maxY + 5))
        XCTAssertTrue(try isExpanded(title))
        // The VoiceOver press action still works.
        _ = try XCTUnwrap(header(title)).perform(
            #selector(NSAccessibilityProtocol.accessibilityPerformPress))
        try await settle()
        XCTAssertFalse(try isExpanded(title))
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertEqual(doc.undoManager.undoActionName, undo)
    }

    /// The advanced group belongs to ripples only; other image effects show no group.
    func testCloudsShowNoGroup() async throws {
        let doc = try await open()
        defer { doc.close() }
        let image = try XCTUnwrap(doc.identity.layers.first?.id)
        doc.select(.layer(image))
        try doc.addEffect(.clouds, seed: 1)
        let effect = try XCTUnwrap(doc.identity.layers[0].effects.last)
        try await show(
            WSSEditorParameterControls(document: doc, layerID: image, effectID: effect),
            height: 1400)
        XCTAssertNil(header(EditorText.rippleAdvanced.text))
    }

    /// The reference: all bubble groups, closed at the start.
    func testParticleSectionsAndConditionalControls() async throws {
        let doc = try await open()
        defer { doc.close() }
        try doc.addParticles(seed: 14)
        let id = try XCTUnwrap(doc.selection?.layer)
        func title(_ key: String) -> String { WSSParticlesText.text("section." + key) }
        try await show(WSSParticlesParameterControls(document: doc, layer: id), height: 1500)
        let perspective = WSSMusicNotesText.text("perspectiveTitle")
        let depth = WSSMusicNotesText.text("depthTitle")
        XCTAssertNil(header(perspective))
        XCTAssertNil(header(depth))
        XCTAssertNil(header(title("band")))
        for key in ["source", "distribution", "motion", "appearance", "color", "lighting"] {
            let frame = try frame(title(key))
            let before = try isExpanded(title(key))
            try await click(NSPoint(x: frame.maxX - 2, y: frame.midY))
            XCTAssertEqual(try isExpanded(title(key)), !before, key)
            try await click(NSPoint(x: frame.maxX - 2, y: frame.midY))
        }
        try doc.changeParticlesSource(id, to: .line)
        try await settle()
        for section in [perspective, depth] {
            let frame = try frame(section)
            XCTAssertGreaterThan(frame.width, 330)
            try await click(NSPoint(x: frame.maxX - 2, y: frame.midY))
            XCTAssertTrue(try isExpanded(section))
            try await click(NSPoint(x: frame.maxX - 2, y: frame.midY))
        }
        let frame = try frame(title("band"))
        try await click(NSPoint(x: frame.maxX - 2, y: frame.midY))
        XCTAssertTrue(try isExpanded(title("band")))
        func hasControl(_ key: String) -> Bool {
            nodes(window.contentView!).contains {
                string($0, "accessibilityIdentifier") == "wss.particles." + key
            }
        }
        XCTAssertFalse(hasControl("structureEnabled"))
        try doc.changeParticles(id, name: "Band") {
            $0.count = 0
            $0.lightBand = .init()
            $0.lightBand?.enabled = true
        }
        try await settle()
        XCTAssertTrue(hasControl("structureEnabled"))
        XCTAssertFalse(hasControl("profile"))
        try doc.changeParticles(id, name: "Structure") {
            $0.lightBand?.structure = .init()
            $0.lightBand?.structure?.enabled = true
        }
        try await settle()
        XCTAssertTrue(hasControl("profile"))
        try doc.changeParticlesSource(id, to: .closedPath)
        try await settle()
        XCTAssertNil(header(perspective))
        XCTAssertNotNil(header(depth))
        try doc.changeParticlesSource(id, to: .point)
        try await settle()
        XCTAssertNil(header(title("band")))
    }

    func testBubbleGroupsToggleOverTheirWholeRow() async throws {
        let doc = try await open()
        defer { doc.close() }
        try doc.addBubbles(seed: 1)
        let id = try XCTUnwrap(doc.selection?.layer)
        try await show(WSSBubblesParameterControls(document: doc, layer: id), height: 1400)
        let model = doc.state.workingModel
        let titles = ["source", "motion", "size", "material", "film", "refraction", "life"]
            .map { WSSBubblesText.text("section." + $0) }
        for title in titles { XCTAssertFalse(try isExpanded(title), title) }
        // From the bottom up, so that opened content never pushes the next row away.
        for title in titles.reversed() { try await assertWholeRowToggles(title) }
        for title in titles { XCTAssertFalse(try isExpanded(title), title) }
        XCTAssertEqual(doc.state.workingModel, model)
    }
}
