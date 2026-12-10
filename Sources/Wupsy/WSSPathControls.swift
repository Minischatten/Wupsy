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
            Button(WSSPathClipboardText.text("paste")) {
                // Clears an older error line; a refusal opens its own warning.
                perform { document.pastePathShowingRefusal(layer) }
            }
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
