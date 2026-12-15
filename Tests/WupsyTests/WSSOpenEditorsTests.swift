import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

@MainActor private final class ListedWindow: WSSEditorWindow {
    let document: WSSEditorDocument
    let onClose: () -> Void
    var focuses = 0
    init(_ document: WSSEditorDocument, _ onClose: @escaping () -> Void) {
        self.document = document
        self.onClose = onClose
    }
    func focus() { focuses += 1 }
    func close() { onClose() }
}

@MainActor final class WSSOpenEditorsTests: XCTestCase {
    private func loaded(_ project: WSSLoadedEditorProject, _ item: Wallpaper)
        -> WSSLoadedEditorProject
    {
        WSSLoadedEditorProject(
            handle: WSSProjectHandle(
                wallpaper: item, root: project.handle.root, entry: project.handle.entry,
                origin: .native), document: project.document, scene: project.scene,
            assets: project.assets, resources: project.resources, diskBasis: project.diskBasis)
    }

    func testListNamesNumbersRenamesAndRemovesWithoutCreatingEditors() async throws {
        _ = NSApplication.shared
        let policy = NSApp.activationPolicy()
        let (helper, project) = try await WSSEditorEditingTests().fixture()
        defer { try? helper.tearDownWithError() }
        var first = project.handle.wallpaper
        first.title = "Same"
        var second = first
        second.id = UUID()
        let entries = [first.id: first, second.id: second]
        var titles: [UUID: String] = [:]
        var windows: [ListedWindow] = []
        var changes = 0
        let coordinator = WSSEditorCoordinator(
            lookup: { try XCTUnwrap(entries[$0]) }, libraryTitle: { titles[$0] },
            load: { self.loaded(project, $0) },
            makeWindow: { document, close in
                let window = ListedWindow(document, close)
                windows.append(window)
                return window
            })
        defer { coordinator.shutdown() }
        let observation = coordinator.objectWillChange.sink { changes += 1 }
        defer { observation.cancel() }
        XCTAssertTrue(coordinator.openEditors.isEmpty)

        try await coordinator.open(wallpaperID: first.id)
        XCTAssertEqual(coordinator.openEditors.map(\.name), ["Same"])
        XCTAssertGreaterThan(changes, 0)
        try await coordinator.open(wallpaperID: second.id)
        XCTAssertEqual(coordinator.openEditors.map(\.name), ["Same", "Same (2)"])
        XCTAssertEqual(windows.map(\.focuses), [1, 1])

        let doc = windows[0].document
        try doc.setParameter(.rippleAmplitude, at: .init(layerIndex: 0, effectIndex: 0), value: 20)
        let model = doc.state.workingModel
        let entry = coordinator.openEditors[0]
        coordinator.showEditor(entry.id)
        XCTAssertEqual(windows.map(\.focuses), [2, 1])
        XCTAssertEqual(windows.count, 2)
        XCTAssertTrue(doc.isDirty)
        XCTAssertEqual(doc.state.workingModel, model)
        coordinator.showEditor(-1)
        XCTAssertEqual(windows.map(\.focuses), [2, 1])

        titles[first.id] = "Renamed"
        XCTAssertEqual(coordinator.openEditors.map(\.name), ["Renamed", "Same"])
        XCTAssertEqual(coordinator.openEditors[0].id, entry.id)
        // A literal name that looks like a number suffix must not collide.
        titles[first.id] = "Same (2)"
        titles[second.id] = "Same (2)"
        XCTAssertEqual(coordinator.openEditors.map(\.name), ["Same (2)", "Same (2) (2)"])

        let before = changes
        coordinator.close(wallpaperID: first.id)
        XCTAssertEqual(coordinator.openEditors.map(\.name), ["Same (2)"])
        XCTAssertGreaterThan(changes, before)
        XCTAssertFalse(windows[1].document.closed)
        coordinator.close(wallpaperID: second.id)
        XCTAssertTrue(coordinator.openEditors.isEmpty)
        XCTAssertEqual(NSApp.activationPolicy(), policy)
    }

    func testUnsavedNewWallpaperIsListedAndShown() async throws {
        _ = NSApplication.shared
        var windows: [ListedWindow] = []
        let coordinator = WSSEditorCoordinator(
            lookup: { _ in throw WSSEditorOpenError.unavailable },
            publishDraft: { _ in throw WSSSaveAsError.storage },
            makeWindow: { document, close in
                let window = ListedWindow(document, close)
                windows.append(window)
                return window
            })
        defer { coordinator.shutdown() }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let image = folder.appendingPathComponent("Morning Fog.png")
        let bitmap = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: image)
        coordinator.chooseNewImage = { image }
        coordinator.presentCreationError = { XCTFail("\($0)") }
        await coordinator.newWallpaper()
        await coordinator.newWallpaper()
        XCTAssertEqual(
            coordinator.openEditors.map(\.name), ["Morning Fog", "Morning Fog (2)"])
        coordinator.showEditor(coordinator.openEditors[0].id)
        XCTAssertEqual(windows.map(\.focuses), [2, 1])
        XCTAssertTrue(windows.allSatisfy { $0.document.isDirty })
    }

    func testShowRestoresAMinimizedAndACoveredEditorWindow() async throws {
        _ = NSApplication.shared
        let (helper, project) = try await WSSEditorEditingTests().fixture()
        addTeardownBlock { try? helper.tearDownWithError() }
        let windows = EditorWindows()
        let coordinator = WSSEditorCoordinator(
            lookup: { _ in project.handle.wallpaper }, load: { _ in project },
            makeWindow: { document, close in
                let controller = WSSEditorWindowController(document: document, onClose: close)
                windows.controllers.append(controller)
                return controller
            })
        // Runs before the fixture is removed, also after a failure. Restoring queues
        // ordering of the window that AppKit carries out in a later turn of the main
        // queue; closing the window before that lets AppKit order the closed window
        // in again (R6n.2). The checks after the close see that too.
        addTeardownBlock { @MainActor in
            await Task.yield()
            coordinator.shutdown()
            await Task.yield()
            for controller in windows.controllers {
                XCTAssertFalse(
                    controller.window?.isVisible ?? false, "an editor window stays visible")
            }
        }
        var controllers: [WSSEditorWindowController] { windows.controllers }
        try await coordinator.open(wallpaperID: project.handle.id)
        let window = try XCTUnwrap(controllers[0].window)
        let entry = try XCTUnwrap(coordinator.openEditors.first)
        let cover = NSWindow(
            contentRect: window.frame, styleMask: [.titled, .closable], backing: .buffered,
            defer: false)
        cover.isReleasedWhenClosed = false
        defer { cover.close() }
        cover.makeKeyAndOrderFront(nil)
        coordinator.showEditor(entry.id)
        let order = NSApp.orderedWindows
        XCTAssertLessThan(
            try XCTUnwrap(order.firstIndex(of: window)),
            try XCTUnwrap(order.firstIndex(of: cover)))
        window.miniaturize(nil)
        for _ in 0..<100 where !window.isMiniaturized {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertTrue(window.isMiniaturized)
        coordinator.showEditor(entry.id)
        for _ in 0..<100 where window.isMiniaturized {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertFalse(window.isMiniaturized)
        XCTAssertTrue(window.isVisible)
        XCTAssertEqual(controllers.count, 1)
    }

    /// Editor windows of one test, read by its teardown.
    @MainActor private final class EditorWindows {
        var controllers: [WSSEditorWindowController] = []
    }

    /// A real Command-W key event through the SwiftUI shortcut of the product command.
    private func commandW(_ target: NSWindow) throws {
        guard #available(macOS 14.4, *) else { throw XCTSkip("NSHostingMenu needs macOS 14.4") }
        let menu = NSHostingMenu(rootView: CloseWindowCommand(keyWindow: { target }))
        menu.update()
        let event = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command,
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: target.windowNumber, context: nil, characters: "w",
                charactersIgnoringModifiers: "w", isARepeat: false, keyCode: 13))
        XCTAssertTrue(menu.performKeyEquivalent(with: event))
    }

    func testCommandWClosesOnlyTheTargetAndKeepsTheUnsavedWarning() async throws {
        _ = NSApplication.shared
        let policy = NSApp.activationPolicy()
        let (helper, project) = try await WSSEditorEditingTests().fixture()
        defer { try? helper.tearDownWithError() }
        var second = project.handle.wallpaper
        second.id = UUID()
        let entries = [project.handle.id: project.handle.wallpaper, second.id: second]
        var controllers: [WSSEditorWindowController] = []
        let coordinator = WSSEditorCoordinator(
            lookup: { try XCTUnwrap(entries[$0]) }, load: { self.loaded(project, $0) },
            makeWindow: { document, close in
                let controller = WSSEditorWindowController(document: document, onClose: close)
                controllers.append(controller)
                return controller
            })
        defer { coordinator.shutdown() }
        try await coordinator.open(wallpaperID: project.handle.id)
        try await coordinator.open(wallpaperID: second.id)
        let document = controllers[0].editorDocument
        try document.setParameter(
            .rippleAmplitude, at: .init(layerIndex: 0, effectIndex: 0), value: 20)
        let model = document.state.workingModel
        var asked = 0
        var choice = WSSEditorDocument.CloseChoice.cancel
        document.chooseClose = {
            asked += 1
            return choice
        }
        let window = try XCTUnwrap(controllers[0].window)

        try commandW(window)
        for _ in 0..<1000 where asked == 0 || document.isResolvingClose { await Task.yield() }
        XCTAssertEqual(asked, 1)
        XCTAssertFalse(document.closed)
        XCTAssertEqual(document.state.workingModel, model)
        XCTAssertEqual(coordinator.openEditors.count, 2)
        XCTAssertTrue(window.isVisible)

        choice = .discard
        try commandW(window)
        for _ in 0..<1000 where coordinator.openEditors.count == 2 { await Task.yield() }
        XCTAssertEqual(asked, 2)
        XCTAssertTrue(document.closed)
        XCTAssertEqual(coordinator.openIDs, [second.id])
        XCTAssertFalse(controllers[1].editorDocument.closed)
        XCTAssertTrue(try XCTUnwrap(controllers[1].window).isVisible)

        // A clean editor closes without a question.
        try commandW(try XCTUnwrap(controllers[1].window))
        for _ in 0..<1000 where !coordinator.openEditors.isEmpty { await Task.yield() }
        XCTAssertTrue(coordinator.openEditors.isEmpty)
        XCTAssertEqual(NSApp.activationPolicy(), policy)
    }

    func testCommandWOnTheEnlargedPreviewKeepsTheEditor() async throws {
        _ = NSApplication.shared
        let (helper, project) = try await WSSEditorEditingTests().fixture()
        defer { try? helper.tearDownWithError() }
        let document = WSSEditorEditingTests().editor(project)
        let controller = WSSEditorWindowController(document: document, onClose: {})
        let host = WSSPreviewHost(document: document)
        controller.window?.contentView = host
        controller.window?.orderFront(nil)
        defer {
            host.shutdown()
            document.close()
            controller.close()
        }
        host.expand()
        try commandW(try XCTUnwrap(host.expandedWindow))
        for _ in 0..<1000 where host.expandedWindow != nil { await Task.yield() }
        XCTAssertNil(host.expandedWindow)
        XCTAssertFalse(document.closed)
        XCTAssertTrue(try XCTUnwrap(controller.window).isVisible)
    }

    func testCommandWClosesAnOrdinaryWindow() throws {
        _ = NSApplication.shared
        func window(_ style: NSWindow.StyleMask) -> NSWindow {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 320, height: 200), styleMask: style,
                backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.orderFront(nil)
            return window
        }
        // Library and Settings are titled, closable SwiftUI windows.
        let target = window([.titled, .closable])
        let other = window([.titled, .closable])
        defer {
            target.close()
            other.close()
        }
        try commandW(target)
        XCTAssertFalse(target.isVisible)
        XCTAssertTrue(other.isVisible)
    }
}
