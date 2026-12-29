import AppKit
import SwiftUI

/// The written text of a layer with its line breaks. Every keystroke changes the wallpaper;
/// what is typed without a pause becomes one Undo step.
struct WSSTextEntry: NSViewRepresentable {
    @Environment(\.wupsyMetrics) private var metrics
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    let string: String
    /// Why the last input was not taken over, nil once one was.
    let report: (Error?) -> Void

    private static let key = "string"

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let view = WSSTextEntryView(frame: .zero)
        view.isRichText = false
        view.importsGraphics = false
        // The editor has one Undo history.
        view.allowsUndo = false
        view.usesFindBar = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        // macOS must not add or change characters that nobody typed: each would be a change
        // of its own, which the memory budget can refuse after it took the typed one.
        view.isGrammarCheckingEnabled = false
        view.isAutomaticDataDetectionEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.isAutomaticTextCompletionEnabled = false
        view.inlinePredictionType = .no
        view.smartInsertDeleteEnabled = false
        view.enabledTextCheckingTypes = 0
        view.textContainerInset = NSSize(width: 2, height: 4)
        view.isVerticallyResizable = true
        view.autoresizingMask = .width
        view.textContainer?.widthTracksTextView = true
        view.string = string
        view.delegate = context.coordinator
        view.setAccessibilityLabel(WSSTextStrings.text("string"))
        view.setAccessibilityHelp(WSSTextStrings.text("stringHelp"))
        view.setAccessibilityIdentifier("wss.text.string")
        let scroll = NSScrollView()
        scroll.documentView = view
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        context.coordinator.parent = self
        view.font = .systemFont(ofSize: metrics.points(NSFont.systemFontSize))
        view.isEditable = context.environment.isEnabled
        view.isSelectable = context.environment.isEnabled
        view.textColor = context.environment.isEnabled ? .textColor : .disabledControlTextColor
        context.coordinator.show(string, in: view)
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        // Leaving the window also ends the editing, which would publish as well.
        (scroll.documentView as? NSTextView)?.delegate = nil
        coordinator.leave()
    }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: WSSTextEntry
        private var pause: DispatchWorkItem?
        /// How long a pause separates two Undo steps.
        static let pauseLength = 1.5
        /// The selection before the input, for input that is refused.
        private var selection: NSRange?

        init(_ parent: WSSTextEntry) { self.parent = parent }

        /// Shows the text of the layer. An input method that composes a character is left
        /// alone; its result arrives as a change.
        func show(_ string: String, in view: NSTextView) {
            guard !view.hasMarkedText(), view.string != string else { return }
            let selection = view.selectedRange()
            view.string = string
            let length = (string as NSString).length
            view.setSelectedRange(
                NSRange(location: min(selection.location, length), length: 0))
        }

        /// Capital letters at the start of a sentence and a period for two spaces have no
        /// switch for a single field. The text stays as typed.
        private static func isAutomatic(_ old: String, _ new: String) -> Bool {
            guard !old.isEmpty, old != new else { return false }
            return old.lowercased() == new.lowercased()
                || old.allSatisfy { $0 == " " } && new.first == "."
                    && new.dropFirst().allSatisfy { $0 == " " }
        }

        func textView(
            _ view: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?
        ) -> Bool {
            guard !view.hasMarkedText() else { return true }
            let selected = view.selectedRange()
            let text = view.string as NSString
            // Typing replaces the selection, macOS something else.
            if let replacementString, range != selected, NSMaxRange(range) <= text.length {
                let old = text.substring(with: range)
                if Self.isAutomatic(old, replacementString) {
                    // The period came in place of the second space.
                    if old == " ", NSMaxRange(range) == selected.location {
                        view.insertText(" ", replacementRange: selected)
                    }
                    return false
                }
            }
            selection = selected
            return true
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView, !view.hasMarkedText() else {
                return
            }
            let document = parent.document
            let next = WSSTextLayer.Configuration.normalized(view.string)
            var refused = false
            do {
                if document.beginTextChange(
                    parent.layer, key: WSSTextEntry.key, name: WSSTextStrings.text("string"))
                {
                    try document.changeText(
                        parent.layer, name: WSSTextStrings.text("string"), key: WSSTextEntry.key
                    ) { $0.text.string = next }
                }
                parent.report(nil)
            } catch {
                refused = true
                NSSound.beep()
                parent.report(error)
            }
            // Refused input goes back to what the wallpaper shows; nothing stays locked.
            if let string = document.textLayer(parent.layer)?.text.string {
                show(string, in: view)
                if refused, let selection,
                    NSMaxRange(selection) <= (view.string as NSString).length
                {
                    view.setSelectedRange(selection)
                }
            }
            selection = nil
            pause?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.finish() }
            pause = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.pauseLength, execute: work)
        }

        func textDidEndEditing(_ notification: Notification) { finish() }

        func finish() {
            pause?.cancel()
            pause = nil
            if parent.document.textDrag?.key == WSSTextEntry.key { parent.document.endTextChange() }
        }

        /// SwiftUI is taking the field away and must not hear of a change meanwhile.
        func leave() {
            pause?.cancel()
            pause = nil
            parent.document.endTextChangeLater(parent.layer, key: WSSTextEntry.key)
        }

        func textView(_ view: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            // Tab reaches the next control, as in the number fields. Return breaks the line.
            case #selector(NSResponder.insertTab(_:)): view.window?.selectNextKeyView(view)
            case #selector(NSResponder.insertBacktab(_:)):
                view.window?.selectPreviousKeyView(view)
            case #selector(NSResponder.cancelOperation(_:)), #selector(NSTextView.complete(_:)):
                view.window?.makeFirstResponder(nil)
            default: return false
            }
            return true
        }
    }
}

final class WSSTextEntryView: NSTextView {
    // Styled text and pictures of other applications arrive as plain text.
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }
}
