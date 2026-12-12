import SwiftUI

extension WSSEditorDocument {
    /// Runs a path operation the user asked for with a button or a menu. A refusal
    /// opens a warning: the error line of the inspector lies at its very end, out
    /// of sight of the control. Not for gestures, which must not be interrupted.
    func showingRefusal(_ title: String, _ operation: () throws -> Void) {
        do {
            try operation()
        } catch {
            let reason = EditorErrorPresentation.message(error)
            Task { await presentRefusal?(title, reason) }
        }
    }
}

/// Inspector controls of an active Bézier path, shared between path layers. They
/// are laid out as siblings in the surrounding stack. The texts are the generic
/// path strings, which are stored under the Music Notes keys.
struct WSSPathControls<Hint: View>: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    let value: any WSSPathLayer
    var showsDirection = true
    let perform: (() throws -> Void) -> Void
    /// Shown below the editing controls.
    @ViewBuilder var hint: Hint

    var body: some View {
        let path = value.path
        let enabled = path?.enabled == true
        let editing = document.musicNotesPathEditLayer == layer
        if let path, enabled {
            if value.allowsClosedPath {
                Picker(
                    WSSMusicNotesText.text("pathType"),
                    selection: Binding(
                        get: { document.pathLayer(layer)?.path?.closed ?? path.closed },
                        set: { closed in
                            perform {
                                try document.changeMusicNotesPath(
                                    layer, name: WSSMusicNotesText.text("pathType")
                                ) {
                                    try $0?.setClosed(closed, in: value.region)
                                }
                            }
                        }
                    )
                ) {
                    Text(WSSMusicNotesText.text("open")).tag(false)
                    Text(WSSMusicNotesText.text("closed")).tag(true)
                }.pickerStyle(.segmented)
            }
            if showsDirection {
                Picker(
                    WSSMusicNotesText.text("pathDirection"),
                    selection: Binding(
                        get: { path.direction },
                        set: { direction in
                            perform {
                                try document.changeMusicNotesPath(
                                    layer, name: WSSMusicNotesText.text("pathDirection")
                                ) {
                                    $0?.direction = direction
                                }
                            }
                        }
                    )
                ) {
                    Text(WSSMusicNotesText.text("forward")).tag(
                        WSSMusicNotesPath.Direction.forward)
                    Text(WSSMusicNotesText.text("reverse")).tag(
                        WSSMusicNotesPath.Direction.reverse)
                }.pickerStyle(.segmented)
            }
            Button(WSSMusicNotesText.text(editing ? "finishPath" : "editPath")) {
                if editing {
                    document.leaveMusicNotesPathEditing(restoreTransform: true)
                } else {
                    document.beginMusicNotesPathEditing(layer)
                }
            }.disabled(!value.visible)
            Button(WSSPathDrawingText.text("drawNew")) {
                document.beginPathDrawing(layer, extending: false)
            }
            .disabled(!value.visible || document.pathDrawing != nil)
            .accessibilityIdentifier("wss.\(value.pathSubject).drawPath")
            if !path.closed {
                Button(WSSPathDrawingText.text("extend")) {
                    document.beginPathDrawing(layer, extending: true)
                }
                .disabled(
                    !value.visible || document.pathDrawing != nil
                        || path.anchors.count >= WSSMusicNotesPath.maximumAnchors
                )
                .accessibilityIdentifier("wss.\(value.pathSubject).extendPath")
                if path.anchors.count >= WSSMusicNotesPath.maximumAnchors {
                    Text(WSSPathDrawingText.text("extendFull")).wupsyFont(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            WSSPathTransformControls(
                document: document, layer: layer, subject: value.pathSubject, perform: perform)
            if editing {
                Button(WSSMusicNotesText.text("smoothAnchor")) {
                    perform { try document.smoothMusicNotesPathAnchor(on: layer) }
                }
                .disabled(!document.canSmoothMusicNotesPathAnchor(on: layer))
                .accessibilityIdentifier("wss.\(value.pathSubject).smoothAnchor")
                Text(WSSMusicNotesText.text("pathHelp"))
                    .wupsyFont(size: 14)
                    .fixedSize(horizontal: false, vertical: true)
            }
            hint
        }
        if enabled {
            Menu(WSSMusicNotesText.text("pathTemplates")) {
                ForEach(value.pathTemplates, id: \.self) { template in
                    Button(WSSMusicNotesText.text(template.rawValue)) {
                        perform {
                            document.showingRefusal(
                                Localization.string(key: "editor.path.notChanged")
                            ) {
                                try document.applyMusicNotesPathTemplate(template, layer: layer)
                            }
                        }
                    }
                }
            }
        }
        HStack {
            if enabled {
                Button(WSSPathClipboardText.text("copy")) { document.copyPath(layer) }
                    .disabled(!document.canCopyPath(layer))
                    .accessibilityIdentifier("wss.\(value.pathSubject).copyPath")
            }
            WSSPathPasteButton(document: document, layer: layer, perform: perform)
                .fixedSize()
                .disabled(!document.canPastePath(layer))
                .accessibilityIdentifier("wss.\(value.pathSubject).pastePath")
        }
        .help(WSSPathClipboardText.text("help"))
        if path != nil && value.allowsPathRemoval {
            Button(WSSMusicNotesText.text("deletePath")) {
                perform {
                    try document.changeMusicNotesPath(
                        layer, name: WSSMusicNotesText.text("deletePath")
                    ) {
                        $0 = nil
                    }
                }
            }
        }
    }
}

struct WSSPathPasteButton: NSViewRepresentable {
    let document: WSSEditorDocument
    let layer: WSSLayerID
    let perform: (() throws -> Void) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSComboButton {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = context.coordinator
        menu.addItem(
            withTitle: WSSPathClipboardText.text("original"),
            action: #selector(Coordinator.original), keyEquivalent: ""
        ).target = context.coordinator
        let button = NSComboButton(
            title: WSSPathClipboardText.text("paste"), menu: menu,
            target: context.coordinator, action: #selector(Coordinator.fit))
        button.style = .split
        button.toolTip = WSSPathClipboardText.text("help")
        return button
    }

    func updateNSView(_ button: NSComboButton, context: Context) {
        context.coordinator.control = self
        button.isEnabled = context.environment.isEnabled && document.canPastePath(layer)
    }

    @MainActor final class Coordinator: NSObject, NSMenuDelegate {
        var control: WSSPathPasteButton
        init(_ control: WSSPathPasteButton) { self.control = control }

        func menuNeedsUpdate(_ menu: NSMenu) {
            guard let item = menu.items.first else { return }
            let doc = control.document
            var reason: String?
            if case .musicNotes(let notes) = doc.pathLayer(control.layer)?.content,
                notes.placementMode == .freeSingle
            {
                reason = "mode"
            } else if let value = try? doc.readPath(original: true), value.originalRegion == nil {
                reason = "error.missingOrigin"
            }
            item.title = WSSPathClipboardText.text("original")
            item.isEnabled = reason == nil && doc.canPastePath(control.layer)
            while menu.items.count > 1 { menu.removeItem(at: 1) }
            menu.addItem(
                withTitle: WSSPathClipboardText.text("settings"), action: #selector(settings),
                keyEquivalent: ""
            ).target = self
            menu.items[1].isEnabled = reason != "mode" && doc.canPastePath(control.layer)
            if let reason {
                menu.addItem(
                    withTitle: WSSPathClipboardText.text(reason), action: nil,
                    keyEquivalent: ""
                ).isEnabled = false
            }
        }

        @objc func fit() {
            control.perform { control.document.pastePathShowingRefusal(control.layer) }
        }

        @objc func original() { paste(withSettings: false) }
        @objc func settings() { paste(withSettings: true) }

        private func paste(withSettings: Bool) {
            let doc = control.document
            control.perform {
                doc.showingRefusal(WSSPathClipboardText.text("refused")) {
                    let id = control.layer
                    var settings: WSSPathPasteSettings?
                    var original = true
                    if withSettings {
                        guard doc.canPastePath(id), doc.finishEditing() else { return }
                        let dialog = try WSSPathPasteDialog(doc, WSSPathPasteSettings(doc, id))
                        guard let result = dialog.run() else { return }
                        settings = result
                        original = dialog.original.state == .on
                    }
                    try doc.pastePath(id, original: original, settings: settings) { warnings in
                        let alert = NSAlert()
                        alert.messageText = WSSPathClipboardText.text("original")
                        alert.informativeText = warnings.map { WSSPathClipboardText.text($0) }
                            .joined(separator: "\n")
                        alert.addButton(withTitle: WSSPathClipboardText.text("cancel"))
                            .keyEquivalent = "\r"
                        alert.addButton(withTitle: WSSPathClipboardText.text("original"))
                        return alert.runModal() == .alertSecondButtonReturn
                    }
                }
            }
        }
    }
}
