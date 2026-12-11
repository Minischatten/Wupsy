import AppKit
import SwiftUI

/// Command-W. SwiftUI's save command group replaces the standard Close item, and an
/// accessory app shows no menu bar, so the item only serves its key equivalent.
/// `performClose` behaves like the red button: unsaved editors still ask.
struct CloseWindowCommand: View {
    var keyWindow: @MainActor () -> NSWindow? = { NSApp.keyWindow }
    var body: some View {
        Button(ProductText.closeWindow.text) { keyWindow()?.performClose(nil) }
            .keyboardShortcut("w")
    }
}

/// The same document actions and validation serve menus and the native toolbar.
@MainActor struct WSSEditorCommands {
    enum Action {
        case save, saveAs, revert, delete, paste
        case duplicateLayer(WSSEditorSelection?)
        case zoom(WSSCanvasZoomCommand)
    }
    let document: WSSEditorDocument
    let window: NSWindow?

    private var hasSheet: Bool {
        var candidate = window
        while let current = candidate {
            if current.attachedSheet != nil || current.sheetParent != nil { return true }
            candidate = current.parent
        }
        return false
    }
    var permitsDocumentCommands: Bool {
        !document.closed && !document.interactionLocked && !document.saveAsBusy
            && !document.isResolvingClose && !document.importingImage
            && !document.hasActivePaintInteraction
            && !hasSheet
            && NSApp?.modalWindow == nil
    }
    func canPerform(_ action: Action) -> Bool {
        guard permitsDocumentCommands else { return false }
        switch action {
        case .save: return document.canSave
        case .saveAs: return document.canSaveAs
        case .revert: return document.canRevert
        case .paste:
            return !document.saving
                && !(window?.firstResponder is NSTextView)
                && !(window?.firstResponder is NSTextField)
        case .delete:
            return !(window?.firstResponder is NSTextView)
                && !(window?.firstResponder is NSTextField)
                && document.currentDeletableSelection != nil
        case .duplicateLayer(let target):
            return !(window?.firstResponder is NSTextView)
                && !(window?.firstResponder is NSTextField)
                && document.duplicableLayer(target) != nil
        case .zoom:
            if let text = window?.firstResponder as? NSTextView,
                text.isRichText && !text.isFieldEditor
            {
                return false
            }
            return document.canvasZoomCommand != nil && document.canvasZoomAvailable?() == true
        }
    }
    func perform(_ action: Action) {
        guard canPerform(action) else { return }
        // Capture this document before entering an asynchronous operation.
        let document = document
        switch action {
        case .save:
            Task {
                guard canPerform(.save) else { return }
                _ = await document.save()
            }
        case .saveAs:
            Task {
                guard canPerform(.saveAs) else { return }
                _ = await document.requestSaveAs?()
            }
        case .revert: document.revert()
        case .delete: try? document.deleteSelection()
        case .paste:
            Task { await document.pasteImage() }
        case .duplicateLayer(let target):
            guard let id = document.duplicableLayer(target) else { return }
            Task {
                do { try await document.duplicateLayer(id) } catch {
                    guard !document.closed else { return }
                    await document.presentMessage?(
                        EditorText.duplicateLayer.text, EditorErrorPresentation.message(error))
                }
            }
        case .zoom(let command): _ = document.canvasZoomCommand?(command)
        }
    }
    // A click on a visible delete or duplicate control is explicit. Unlike the
    // keyboard commands it also applies while a text field has the focus.
    func canPerformFromControl(_ action: Action) -> Bool {
        guard permitsDocumentCommands else { return false }
        switch action {
        case .delete: return document.currentDeletableSelection != nil
        case .duplicateLayer(let target): return document.duplicableLayer(target) != nil
        default: return canPerform(action)
        }
    }
    /// Commits a valid value and leaves its field before the action. An invalid one
    /// refuses the action quietly and keeps the focus.
    func performFromControl(_ action: Action) {
        guard canPerformFromControl(action), document.finishEditing() else { return }
        perform(action)
    }
    static func inWindow(_ window: NSWindow?) -> Self? {
        guard let document = WSSEditorCoordinator.document(in: window) else { return nil }
        return Self(document: document, window: window)
    }
}
