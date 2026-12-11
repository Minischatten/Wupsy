import AppKit
import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import Wupsy

@MainActor final class WSSEditorImagePasteTests: XCTestCase {
    private func commandV(in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "v",
                charactersIgnoringModifiers: "v", isARepeat: false, keyCode: 9))
    }

    private func waitForPaste(_ document: WSSEditorDocument, layerCount: Int) async throws {
        for _ in 0..<500 {
            if document.identity.layers.count == layerCount && !document.importingImage {
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Paste did not finish")
    }

    func testEditorShortcutAndPasteMenuAddLayersAndRoundTripTheSavedAssets() async throws {
        _ = NSApplication.shared
        let archive = LibraryRestoreTests()
        try archive.setUpWithError()
        defer { try? archive.tearDownWithError() }
        let item = try archive.fixture.native("Wallpapers/WSS/Paste")
        try archive.fixture.save([item])
        let store = ManagedWallpaperStore(storage: archive.fixture.storage)
        let project = try await WSSEditorProjectLoader().load(item)
        let document = WSSEditorDocument(
            project: project,
            save: { snapshot in
                let candidate = try await WSSManifestSaveValidator().prepare(
                    snapshot, handle: project.handle)
                return try await store.commitWSSManifest(candidate)
            })
        let controller = WSSEditorWindowController(document: document, onClose: {})
        defer {
            document.close()
            controller.close()
        }
        let window = try XCTUnwrap(controller.window as? WSSEditorNativeWindow)
        XCTAssertTrue(window.makeFirstResponder(window))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        document.imagePasteboard = board

        let original = document.state.workingModel
        let originalID = try XCTUnwrap(document.identity.layers.last?.id)
        document.select(.layer(originalID))
        let image = WSSImageImportTests()
        let png = try image.image(width: 12, height: 8, alpha: 0.5)
        let tiff = try image.image(.tiff, width: 2048, height: 1024, alpha: 0.5)
        board.clearContents()
        XCTAssertTrue(board.setData(png, forType: .png))
        XCTAssertTrue(board.setData(tiff, forType: .tiff))
        XCTAssertTrue(window.performKeyEquivalent(with: try commandV(in: window)))
        try await waitForPaste(document, layerCount: original.layers.count + 1)

        let first = try XCTUnwrap(document.identity.layers.last?.id)
        XCTAssertEqual(document.selection, .layer(first))
        XCTAssertEqual(Array(document.state.workingModel.layers.dropLast()), original.layers)
        guard case .image(let layer) = document.state.workingModel.layers.last?.content else {
            return XCTFail("Missing pasted image")
        }
        let firstGeneration = try XCTUnwrap(document.state.sessionAssets[layer.asset])
        XCTAssertEqual(firstGeneration.width, 12)
        XCTAssertEqual(firstGeneration.height, 8)
        let pixels = try XCTUnwrap(
            CGImageSourceCreateWithData(try firstGeneration.read() as CFData, nil))
        let decoded = try XCTUnwrap(CGImageSourceCreateImageAtIndex(pixels, 0, nil))
        XCTAssertFalse(
            [CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast].contains(decoded.alphaInfo))

        board.clearContents()
        XCTAssertTrue(board.setData(tiff, forType: .tiff))
        let menu = NSMenu(title: "Edit")
        let paste = NSMenuItem(
            title: "Paste", action: #selector(WSSEditorNativeWindow.paste(_:)), keyEquivalent: "v")
        paste.target = window
        menu.addItem(paste)
        menu.update()
        XCTAssertTrue(paste.isEnabled)
        menu.performActionForItem(at: 0)
        try await waitForPaste(document, layerCount: original.layers.count + 2)

        let second = try XCTUnwrap(document.identity.layers.last?.id)
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(document.selection, .layer(second))
        guard case .image(let secondLayer) = document.state.workingModel.layers.last?.content else {
            return XCTFail("Missing second pasted image")
        }
        let generation = try XCTUnwrap(document.state.sessionAssets[secondLayer.asset])
        XCTAssertEqual(generation.width, 2048)
        XCTAssertEqual(generation.height, 1024)
        XCTAssertEqual(generation.kind, .png)
        let canvas = original.canvas
        XCTAssertEqual(
            secondLayer.transform.center, [Float(canvas.width) / 2, Float(canvas.height) / 2])
        XCTAssertLessThanOrEqual(secondLayer.transform.size[0], Float(canvas.width))
        XCTAssertLessThanOrEqual(secondLayer.transform.size[1], Float(canvas.height))

        let after = document.state.workingModel
        window.undo(nil)
        XCTAssertEqual(document.selection, .layer(first))
        window.redo(nil)
        XCTAssertEqual(document.selection, .layer(second))
        XCTAssertEqual(document.state.workingModel, after)
        board.clearContents()

        let saved = await document.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(item)
        XCTAssertEqual(reopened.document, after)
        let restored = try await archive.prepare(archive.backup())
        defer { try? restored.discard() }
        try await LibraryRestorePublication.publish(
            restored,
            context: .init(
                supportRoot: archive.target, preferenceDomain: archive.fixture.suite))
        let restoredStore = ManagedWallpaperStore(
            storage: archive.target.appendingPathComponent("library.json"))
        let restoredItem = try XCTUnwrap(try restoredStore.load().first)
        let restoredProject = try await WSSEditorProjectLoader().load(restoredItem)
        XCTAssertEqual(restoredProject.document, after)
        for savedImage in [firstGeneration, generation] {
            let resource = restoredProject.handle.root.appendingPathComponent(savedImage.path)
            XCTAssertEqual(try Data(contentsOf: resource), try savedImage.read())
        }
    }

    func testClipboardRefusalsAndTextResponderExclusion() async throws {
        _ = NSApplication.shared
        let (helper, project) = try await WSSEditorEditingTests().fixture()
        defer { try? helper.tearDownWithError() }
        let document = WSSEditorEditingTests().editor(project)
        let controller = WSSEditorWindowController(document: document, onClose: {})
        defer {
            document.close()
            controller.close()
        }
        let window = try XCTUnwrap(controller.window as? WSSEditorNativeWindow)
        let content = NSView(frame: CGRect(x: 0, y: 0, width: 320, height: 100))
        window.contentView = content
        let paste = NSMenuItem(
            title: "Paste", action: #selector(WSSEditorNativeWindow.paste(_:)), keyEquivalent: "v")
        let plainField = NSTextField(string: "original")
        let numberField = NSTextField(string: "10")
        numberField.formatter = NumberFormatter()
        for (index, field) in [plainField, numberField].enumerated() {
            field.frame = CGRect(x: 10, y: 10 + index * 30, width: 100, height: 24)
            content.addSubview(field)
            field.selectText(nil)
            XCTAssertTrue(window.firstResponder is NSTextView)
            XCTAssertFalse(window.validateMenuItem(paste))
        }
        XCTAssertTrue(window.makeFirstResponder(window))

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        document.imagePasteboard = board
        var messages: [String] = []
        document.presentMessage = { _, reason in messages.append(reason) }
        let original = document.state.workingModel
        board.clearContents()
        await document.pasteImage()
        XCTAssertTrue(board.setString("plain text", forType: .string))
        await document.pasteImage()
        board.clearContents()
        XCTAssertTrue(board.setData(Data("broken".utf8), forType: .png))
        await document.pasteImage()
        board.clearContents()
        let oversized = try WSSImageImportTests().image(width: 8193, height: 1)
        XCTAssertTrue(board.setData(oversized, forType: .png))
        await document.pasteImage()
        XCTAssertEqual(
            messages,
            [
                .init(EditorText.errorClipboardImageUnsupported.text),
                .init(EditorText.errorClipboardImageUnsupported.text),
                .init(EditorText.errorClipboardImageCorrupt.text),
                EditorErrorPresentation.message(WSSImageImportError.dimensions),
            ])
        XCTAssertEqual(document.state.workingModel, original)
        XCTAssertFalse(document.undoManager.canUndo)
    }

    func testNativeJPEGAndHEICPasteboardRepresentations() async throws {
        let (helper, project) = try await WSSEditorEditingTests().fixture()
        defer { try? helper.tearDownWithError() }
        let document = WSSEditorEditingTests().editor(project)
        defer { document.close() }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        document.imagePasteboard = board
        document.presentMessage = { title, reason in XCTFail("\(title) \(reason)") }
        let originalCount = document.identity.layers.count
        for type in [UTType.jpeg, .heic] {
            board.clearContents()
            XCTAssertTrue(
                board.setData(
                    try WSSImageImportTests().image(type), forType: .init(type.identifier)))
            await document.pasteImage()
        }
        XCTAssertEqual(document.identity.layers.count, originalCount + 2)
    }

    func testFullSceneRefusesPasteBeforeReadingImageData() async throws {
        let (helper, project) = try await WSSEditorEditingTests().fixture()
        defer { try? helper.tearDownWithError() }
        var model = project.document
        var layer = try XCTUnwrap(model.layers.first)
        guard case .image(var image) = layer.content else {
            return XCTFail("Missing fixture image")
        }
        image.effects = []
        image.visible = false
        layer.content = .image(image)
        model.layers += Array(repeating: layer, count: 128 - model.layers.count)
        try model.encoded().write(to: project.handle.wallpaper.url)
        let loaded = try await WSSEditorProjectLoader().load(project.handle.wallpaper)
        let document = WSSEditorEditingTests().editor(loaded)
        defer { document.close() }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        document.imagePasteboard = board
        board.clearContents()
        XCTAssertTrue(board.setData(try WSSImageImportTests().image(), forType: .png))
        var reason: String?
        document.presentMessage = { _, message in reason = message }
        await document.pasteImage()
        XCTAssertEqual(reason, EditorErrorPresentation.message(WSSImageImportError.layerLimit))
        XCTAssertEqual(document.state.workingModel, model)
        XCTAssertFalse(document.undoManager.canUndo)
    }

}
