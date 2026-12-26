import AppKit
import XCTest

@testable import Wupsy

/// A refused change of the Particles source type explains itself directly below the
/// **Source Type** picker. Real editor windows: the notice is found in the accessibility
/// tree and measured in window coordinates, against the picker, the visible part of the
/// inspector, the canvas and the live preview. Synthetic scenes only.
@MainActor final class WSSParticlesSourceNoticeTests: XCTestCase {
    typealias Document = WSSSceneDocumentV1
    typealias Layer = WSSSceneDocumentV1.Layer
    typealias Format = WSSPathLinkFormatTests

    let scenes = WSSPathGroupChangeTests()
    let windows = WSSFrameNoticePreviewGeometryTests()
    let identifier = "wss.particles.sourceNotice"
    var field: String { WSSParticlesText.text("sourceType") }

    override func setUp() async throws {
        _ = NSApplication.shared
        enableEnhancedUserInterface()
    }

    /// 0 Noten A, 1 Partikel A (group A, no Slime); 2 Noten C, 3 Partikel C, 4 Schleim C
    /// (group C, with Slime).
    func scene() throws -> Document {
        let a = UUID()
        let c = UUID()
        let named: [(Layer, UUID, String)] = [
            (Format.notes(), a, "Noten A"), (Format.particles(), a, "Partikel A"),
            (Format.notes(), c, "Noten C"), (Format.particles(), c, "Partikel C"),
            (Format.slime(), c, "Schleim C"),
        ]
        return try scenes.scene(
            named.map { layer, id, name in
                var layer = scenes.linked(layer, id)
                layer.name = name
                return layer
            })
    }

    // MARK: Accessibility and geometry

    /// Every accessibility element below the window content, with its identifier,
    /// role and label.
    func elements(_ window: NSWindow) -> [(
        id: String, role: String, label: String, object: NSObject
    )] {
        func text(_ object: NSObject, _ key: String) -> String {
            guard object.responds(to: Selector((key))) else { return "" }
            let value = object.value(forKey: key)
            return value as? String ?? (value as? NSAttributedString)?.string ?? ""
        }
        func walk(_ any: Any, _ depth: Int) -> [(String, String, String, NSObject)] {
            guard depth < 60, let object = any as? NSObject else { return [] }
            let own = (
                text(object, "accessibilityIdentifier"), text(object, "accessibilityRole"),
                text(object, "accessibilityLabel"), object
            )
            guard object.responds(to: #selector(NSAccessibilityProtocol.accessibilityChildren)),
                let children = object.value(forKey: "accessibilityChildren") as? [Any]
            else { return [own] }
            return [own] + children.flatMap { walk($0, depth + 1) }
        }
        return window.contentView.map { walk($0, 0) }?.map {
            (id: $0.0, role: $0.1, label: $0.2, object: $0.3)
        } ?? []
    }

    func frame(_ object: NSObject, _ window: NSWindow) throws -> NSRect {
        window.convertFromScreen(
            try XCTUnwrap(object.value(forKey: "accessibilityFrame") as? NSRect))
    }

    func notices(_ window: NSWindow) -> [NSObject] {
        elements(window).filter { $0.id == identifier }.map(\.object)
    }

    func picker(_ window: NSWindow) throws -> NSRect {
        let found = elements(window).filter {
            [NSAccessibility.Role.popUpButton.rawValue, NSAccessibility.Role.menuButton.rawValue]
                .contains($0.role) && $0.label == field
        }
        XCTAssertEqual(found.count, 1, "one Source Type picker")
        return try frame(try XCTUnwrap(found.first).object, window)
    }

    func inspector(_ window: NSWindow) throws -> NSScrollView {
        func find(_ view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView,
                String(describing: type(of: scroll)) == "HostingScrollView"
            {
                return scroll
            }
            return view.subviews.lazy.compactMap { find($0) }.first
        }
        return try XCTUnwrap(find(try XCTUnwrap(window.contentView)))
    }

    func visible(_ scroll: NSScrollView) -> NSRect { scroll.convert(scroll.bounds, to: nil) }

    func offset(_ scroll: NSScrollView) -> CGFloat { scroll.contentView.bounds.origin.y }

    /// The canvas and the live preview, which a notice must never move or resize.
    func stage(_ window: NSWindow) throws -> [NSRect] {
        let content = try XCTUnwrap(window.contentView)
        let canvas = try XCTUnwrap(windows.find(WSSCanvasScrollView.self, in: content))
        let preview = try XCTUnwrap(windows.find(WSSPreviewHost.self, in: content))
        return [canvas.convert(canvas.bounds, to: nil), preview.convert(preview.bounds, to: nil)]
    }

    func settle(_ window: NSWindow) async throws {
        for _ in 0..<8 {
            try await Task.sleep(for: .milliseconds(60))
            window.contentView?.layoutSubtreeIfNeeded()
        }
        await displayCycle()
    }

    /// Waits until the main run loop has finished its current pass with the display cycle.
    /// A layout forced from outside can leave the split view with provisional columns that
    /// only the display cycle of the same pass settles, before anything is shown.
    private func displayCycle() async {
        await withCheckedContinuation { continuation in
            let observer = CFRunLoopObserverCreateWithHandler(
                nil, CFRunLoopActivity.beforeWaiting.rawValue, false, Int.max
            ) { _, _ in continuation.resume() }
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        }
    }

    /// Scrolls the inspector so that the top of the picker lies `margin` below the top of
    /// the visible part, as far as the inspector can scroll. Returns the new offset.
    @discardableResult
    func scrollPicker(toTop window: NSWindow, margin: CGFloat) async throws -> CGFloat {
        let scroll = try inspector(window)
        let document = try XCTUnwrap(scroll.documentView)
        let rect = document.convert(try picker(window), from: nil)
        let height = scroll.contentView.bounds.height
        let maximum = max(0, document.bounds.height - height)
        let y = document.isFlipped ? rect.minY - margin : rect.maxY + margin - height
        scroll.contentView.scroll(to: NSPoint(x: 0, y: min(max(0, y), maximum)))
        scroll.reflectScrolledClipView(scroll.contentView)
        try await settle(window)
        return offset(scroll)
    }

    /// Refuses the closed path for Partikel C and checks what the window shows.
    func refuse(
        _ editor: WSSEditorDocument, _ window: NSWindow, name: String,
        file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        let layer = editor.identity.layers[3].id
        let model = editor.state.workingModel
        let revision = editor.state.workingRevision
        let steps = editor.undoManager.canUndo
        let scroll = try inspector(window)
        let before = try stage(window)
        let start = offset(scroll)
        let pickerBefore = try picker(window)
        let wasVisible = visible(scroll).contains(pickerBefore)

        editor.requestParticlesSource(layer, to: .closedPath)
        try await settle(window)

        // Nothing changed.
        XCTAssertEqual(editor.state.workingModel, model, name, file: file, line: line)
        XCTAssertEqual(editor.state.workingRevision, revision, name, file: file, line: line)
        XCTAssertEqual(editor.undoManager.canUndo, steps, name, file: file, line: line)
        // Exactly one notice, the expected text, nothing at the end of the inspector.
        let notice = try XCTUnwrap(editor.fieldNotice(layer: layer, field: field), name)
        XCTAssertEqual(notice.revision, revision)
        XCTAssertTrue(notice.text.hasPrefix(WSSParticlesText.text("sourceNotChanged")))
        XCTAssertTrue(notice.text.contains("Schleim C"), notice.text)
        let shown = notices(window)
        XCTAssertEqual(shown.count, 1, name, file: file, line: line)
        XCTAssertFalse(
            elements(window).contains { $0.id == "wss.particles.error" }, name, file: file,
            line: line)
        // The combined element reads the whole notice as its value.
        let label = (shown.first?.value(forKey: "accessibilityValue") as? String) ?? ""
        XCTAssertEqual(label, notice.text, file: file, line: line)
        XCTAssertTrue(
            label.contains(WSSParticlesText.text("sourceNotChanged")), label, file: file,
            line: line)
        // Directly below the picker, completely within the visible inspector.
        let box = try frame(try XCTUnwrap(shown.first), window)
        let below = try picker(window)
        let gap = below.minY - box.maxY
        XCTAssertTrue((-1...16).contains(gap), "\(name) gap \(gap)", file: file, line: line)
        XCTAssertLessThan(abs(box.minX - below.minX), 40, name, file: file, line: line)
        XCTAssertTrue(
            visible(scroll).insetBy(dx: -1, dy: -1).contains(box),
            "\(name) notice \(windows.rect(box)) visible \(windows.rect(visible(scroll)))",
            file: file, line: line)
        XCTAssertGreaterThan(box.height, 20, name, file: file, line: line)
        // At most the small correction of T8: never to the end of the inspector.
        let moved = abs(offset(scroll) - start)
        print(
            "T9d.3a \(name): picker visible before \(wasVisible), gap \(gap), scrolled \(moved), "
                + "notice \(windows.rect(box)), inspector \(windows.rect(visible(scroll)))")
        if wasVisible, visible(scroll).contains(box), moved == 0 {
            // No correction needed.
        } else {
            XCTAssertLessThanOrEqual(
                moved, box.height + 40, "\(name) scrolled \(moved)", file: file, line: line)
            XCTAssertLessThan(
                abs(box.minY - visible(scroll).minY), 40, "\(name) only as far as needed",
                file: file, line: line)
        }
        // Canvas and preview stay where they were.
        XCTAssertEqual(try stage(window), before, name, file: file, line: line)
    }

    // MARK: Tests

    func testTheRefusalIsShownBelowThePickerInEveryWindowAndScrollPosition() async throws {
        // Large and small windows; in the small ones the notice first reaches below the
        // visible part and needs the small scroll correction.
        for size in [
            NSSize(width: 1400, height: 900), NSSize(width: 1100, height: 640),
            NSSize(width: 1000, height: 520), NSSize(width: 1000, height: 470),
        ] {
            try await windows.withWindow(try scene(), size: size) { editor, window in
                editor.select(.layer(editor.identity.layers[3].id))
                try await settle(window)
                let name = "\(Int(size.width))×\(Int(size.height))"
                // Default position: the source group is the first group.
                try await refuse(editor, window, name: name + " top")
                // Scrolled down until the picker is at the top edge.
                editor.select(.layer(editor.identity.layers[1].id))
                editor.select(.layer(editor.identity.layers[3].id))
                try await settle(window)
                XCTAssertTrue(notices(window).isEmpty)
                let scrolled = try await scrollPicker(toTop: window, margin: 4)
                XCTAssertGreaterThan(scrolled, 0, name)
                try await refuse(editor, window, name: name + " scrolled")
                // The same refusal again, also when the notice is already there.
                try await refuse(editor, window, name: name + " again")
            }
        }
    }

    func testTheNoticeGoesWithASuccessfulChangeOrAnotherLayer() async throws {
        try await windows.withWindow(try scene(), size: NSSize(width: 1400, height: 900)) {
            editor, window in
            let ids = editor.identity.layers.map(\.id)
            editor.select(.layer(ids[3]))
            try await settle(window)
            try await refuse(editor, window, name: "first")

            // Another layer: gone at once and not back when returning.
            editor.select(.layer(ids[1]))
            XCTAssertNil(editor.fieldNotice)
            try await settle(window)
            XCTAssertTrue(notices(window).isEmpty)

            editor.select(.layer(ids[3]))
            try await settle(window)
            XCTAssertTrue(notices(window).isEmpty)

            // Not shown in group A; a successful change there closes both members.
            let original = editor.state.workingModel
            editor.select(.layer(ids[1]))
            editor.requestParticlesSource(ids[1], to: .closedPath)
            try await settle(window)
            XCTAssertTrue(notices(window).isEmpty)
            let model = editor.state.workingModel
            XCTAssertEqual(model.layers[0].content.linkableGeometry?.closed, true)
            XCTAssertEqual(
                model.layers[0].content.linkableGeometry, model.layers[1].content.linkableGeometry)
            XCTAssertEqual(Array(model.layers[2...]), Array(original.layers[2...]))
            editor.undoManager.undo()
            XCTAssertEqual(editor.state.workingModel, original)
            XCTAssertFalse(editor.undoManager.canUndo)
            editor.undoManager.redo()
            XCTAssertEqual(editor.state.workingModel, model)
            editor.undoManager.undo()

            // A successful change of the source in the same layer removes it.
            editor.select(.layer(ids[3]))
            try await settle(window)
            try await refuse(editor, window, name: "second")
            // Leaving the path of a linked layer asks first (T9f); cancelled, nothing
            // changes and the notice stays.
            var asked = 0
            editor.choosePathUnlink = { _ in
                asked += 1
                return false
            }
            editor.requestParticlesSource(ids[3], to: .rectangle)
            try await settle(window)
            XCTAssertEqual(asked, 1)
            XCTAssertEqual(notices(window).count, 1)
            XCTAssertEqual(editor.state.workingModel, original)

            // Any other change makes it stale: it is no longer shown.
            try editor.changeParticles(ids[3], name: "Count") { $0.count += 1 }
            try await settle(window)
            XCTAssertNil(editor.fieldNotice(layer: ids[3], field: field))
            XCTAssertTrue(notices(window).isEmpty)
            // Undo does not bring it back either.
            editor.undoManager.undo()
            try await settle(window)
            XCTAssertTrue(notices(window).isEmpty)
        }
    }

    func testASuccessfulChangeOfTheSameLayerRemovesTheNotice() async throws {
        let a = UUID()
        var particles = scenes.linked(Format.particles(), a)
        particles.name = "Partikel"
        var slime = scenes.linked(Format.slime(), a)
        slime.name = "Schleim"
        let document = try scenes.scene([particles, slime])
        try await windows.withWindow(document, size: NSSize(width: 1400, height: 900)) {
            editor, window in
            let ids = editor.identity.layers.map(\.id)
            editor.select(.layer(ids[0]))
            editor.requestParticlesSource(ids[0], to: .closedPath)
            try await settle(window)
            XCTAssertEqual(notices(window).count, 1)
            XCTAssertNotNil(editor.fieldNotice(layer: ids[0], field: field))
            // The picker's own successful change, here back to the same open path after
            // the Slime left the scene through a document change of the test.
            var unlinked = editor.state.workingModel
            unlinked.layers[0].pathLink = nil
            unlinked.layers[1].pathLink = nil
            try editor.mutate(unlinked, name: "Unlink")
            editor.requestParticlesSource(ids[0], to: .closedPath)
            try await settle(window)
            XCTAssertNil(editor.fieldNotice)
            XCTAssertTrue(notices(window).isEmpty)
            XCTAssertEqual(
                editor.state.workingModel.layers[0].content.linkableGeometry?.closed, true)
        }
    }

    /// The German and the English notice, also a long one with technical details, wrap
    /// completely below the picker in the narrowest inspector.
    func testLongNoticesInBothLanguagesAreShownCompletely() async throws {
        let budget = WSSPathGroupRefusal(
            rejection: .init(
                cause: .scene, layers: [], members: [2, 3, 4],
                underlying: WSSSceneError.invalid(
                    "surface flow budget exceeded: 1 024 drops requested, 512 available")),
            context: .change, names: [])
        let closed = WSSPathGroupRefusal(
            rejection: .init(
                cause: .closedWithSlime, layers: [4], members: [2, 3, 4],
                underlying: WSSSceneError.invalid("closed")),
            context: .change, names: ["Schleim C"])
        try await windows.withWindow(try scene(), size: NSSize(width: 1000, height: 470)) {
            editor, window in
            let layer = editor.identity.layers[3].id
            editor.select(.layer(layer))
            try await settle(window)
            let scroll = try inspector(window)
            var heights: [String: CGFloat] = [:]
            for language in ["de", "en"] {
                for (kind, error) in [("closed", closed), ("budget", budget)] {
                    let text = WSSEditorDocument.particlesSourceRefusal(error, language: language)
                    editor.publishFieldNotice(
                        layer, field, text, revision: editor.state.workingRevision)
                    try await settle(window)
                    let shown = notices(window)
                    XCTAssertEqual(shown.count, 1)
                    let box = try frame(try XCTUnwrap(shown.first), window)
                    let below = try picker(window)
                    XCTAssertTrue((-1...16).contains(below.minY - box.maxY), "\(language) \(kind)")
                    XCTAssertTrue(
                        visible(scroll).insetBy(dx: -1, dy: -1).contains(box),
                        "\(language) \(kind) \(windows.rect(box))")
                    XCTAssertEqual(
                        shown.first?.value(forKey: "accessibilityValue") as? String, text)
                    heights[language + kind] = box.height
                    print("T9d.3a \(language) \(kind): notice \(windows.rect(box))")
                }
            }
            // Longer texts take more lines instead of being cut.
            XCTAssertGreaterThan(heights["debudget"] ?? 0, heights["declosed"] ?? 0)
            XCTAssertGreaterThan(heights["enbudget"] ?? 0, heights["enclosed"] ?? 0)
        }
    }

    func testTheTextsInBothLanguages() throws {
        let rejection = WSSPathGeometryRejection(
            cause: .closedWithSlime, layers: [4], members: [2, 3, 4],
            underlying: WSSSceneError.invalid("closed"))
        let refusal = WSSPathGroupRefusal(
            rejection: rejection, context: .change, names: ["Schleim C"])
        let german = WSSEditorDocument.particlesSourceRefusal(refusal, language: "de")
        XCTAssertEqual(
            german,
            "Die Quellenart wurde nicht geändert.\n"
                + "Der Pfad ist mit Schleim verknüpft (Schleim C). Schleim folgt nur offenen Pfaden, "
                + "deshalb bleibt die ganze Gruppe offen. Keiner der verknüpften Pfade wurde geändert."
        )
        let english = WSSEditorDocument.particlesSourceRefusal(refusal, language: "en")
        XCTAssertTrue(english.hasPrefix("The source type was not changed.\n"), english)
        XCTAssertTrue(english.contains("Schleim C"), english)
        XCTAssertFalse(english.contains("Quellenart"), english)
        // Technical details of other causes come last.
        let budget = WSSPathGroupRefusal(
            rejection: .init(
                cause: .scene, layers: [], members: [2, 3, 4],
                underlying: WSSSceneError.invalid("flow budget")),
            context: .change, names: [])
        for language in ["de", "en"] {
            let text = WSSEditorDocument.particlesSourceRefusal(budget, language: language)
            let lines = text.components(separatedBy: "\n")
            XCTAssertEqual(
                lines.first,
                Localization.string(key: "editor.particles.sourceNotChanged", language: language))
            if let detail = text.range(of: "flow budget") {
                XCTAssertGreaterThan(
                    text.distance(from: text.startIndex, to: detail.lowerBound),
                    lines[0].count + 10, text)
            }
        }
    }
}
