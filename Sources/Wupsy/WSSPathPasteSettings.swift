import AppKit

/// Never serialized. Only the editor that wrote this pasteboard generation has the receipt.
struct WSSPathCopyOrigin {
    let board: NSPasteboard
    let count: Int
    let session: UUID
    let wallpaper: UUID
    let image: WSSLayerID
    let asset: String
    let value: WSSPathClipboard
}

extension WSSEditorDocument {
    func pathImageAsset(_ id: WSSLayerID) -> String? {
        guard let i = identity.layers.firstIndex(where: { $0.id == id }),
            case .image(let image) = state.workingModel.layers[i].content
        else { return nil }
        return image.asset
    }

    func trustedPathImage(_ value: WSSPathClipboard) -> WSSLayerID? {
        guard let origin = pathCopyOrigin, origin.board === pathPasteboard,
            origin.count == pathPasteboard.changeCount,
            origin.session == state.sessionID, origin.wallpaper == project.handle.wallpaper.id,
            origin.value == value, let depth = value.depth,
            pathImageAsset(origin.image) == origin.asset
        else { return nil }
        let matches = depthTargetOptions.filter { $0.depthID == depth.target }
        guard matches.count == 1, matches.first?.id == origin.image, matches.first?.visible == true
        else { return nil }
        return origin.image
    }
}

@MainActor struct WSSPathPasteSettings {
    let value: WSSPathClipboard
    private let board: NSPasteboard
    private let count: Int
    private let session: UUID
    private let wallpaper: UUID
    private let target: WSSLayerID
    private let revision: UInt64
    private let selection: UInt64
    let automatic: WSSLayerID?
    let supportsSettings: Bool
    let supportsDepth: Bool
    let music: Bool
    var perspective = false
    var depth = false
    var chosen: WSSLayerID?

    init(_ doc: WSSEditorDocument, _ id: WSSLayerID) throws {
        guard doc.canPastePath(id), let layer = doc.pathLayer(id) else {
            throw WSSPathClipboardError.changed
        }
        board = doc.pathPasteboard
        count = board.changeCount
        value = try doc.readPath(original: true)
        guard !value.path.closed || layer.allowsClosedPath else {
            throw WSSPathClipboardError.closed
        }
        if case .musicNotes(let notes) = layer.content {
            guard notes.placementMode != .freeSingle else {
                throw WSSPathClipboardError.field("placement")
            }
            music = true
            supportsSettings = notes.placementMode == .animatedPath
        } else {
            music = false
            supportsSettings = true
        }
        supportsDepth = supportsSettings && layer.supportsDepth
        target = id
        session = doc.state.sessionID
        wallpaper = doc.project.handle.wallpaper.id
        revision = doc.state.workingRevision
        selection = doc.selectionRevision
        automatic = doc.trustedPathImage(value)
        try check(doc, id)
    }

    func check(_ doc: WSSEditorDocument, _ id: WSSLayerID) throws {
        guard !doc.closed, doc.canPastePath(id), target == id, board === doc.pathPasteboard,
            count == board.changeCount, session == doc.state.sessionID,
            wallpaper == doc.project.handle.wallpaper.id,
            revision == doc.state.workingRevision, selection == doc.selectionRevision,
            try doc.readPath(original: true) == value, board.changeCount == count
        else { throw WSSPathClipboardError.changed }
        if depth && chosen == nil {
            guard let automatic, doc.trustedPathImage(value) == automatic else {
                throw WSSPathClipboardError.image
            }
        }
    }

    func apply(to model: inout WSSSceneDocumentV1, index: Int, document: WSSEditorDocument) throws {
        guard var layer = model.layers[index].content.pathLayer,
            supportsSettings || !perspective, supportsDepth || !depth
        else { throw WSSPathClipboardError.changed }
        if perspective {
            guard let scale = value.perspective else {
                throw WSSPathClipboardError.field("perspective")
            }
            layer.perspective = scale
        }
        if depth {
            guard var route = value.depth, let imageID = chosen ?? automatic,
                let i = document.identity.layers.firstIndex(where: { $0.id == imageID }),
                case .image(var image) = model.layers[i].content, image.visible,
                image.composition == "sourceOver"
            else { throw WSSPathClipboardError.image }
            route.target = image.depthID ?? UUID()
            image.depthID = route.target
            model.layers[i].content = .image(image)
            route.includesStaff = music ? (route.includesStaff ?? layer.depth?.includesStaff) : nil
            layer.depth = route
        }
        model.layers[index].content = layer.content
    }
}

@MainActor final class WSSPathPasteDialog: NSObject {
    let alert = NSAlert()
    let original = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    let perspective = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    let depth = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    let images = NSPopUpButton()
    private let ids: [WSSLayerID]
    private let snapshot: WSSPathPasteSettings

    init(_ doc: WSSEditorDocument, _ settings: WSSPathPasteSettings) {
        snapshot = settings
        let options = doc.depthTargetOptions.filter { $0.visible }
        ids = options.map(\.id)
        super.init()
        func text(_ key: String) -> String { WSSPathClipboardText.text(key) }
        let value = settings.value
        alert.messageText = text("settings")
        alert.informativeText = text("fitHint")
        alert.addButton(withTitle: text("paste"))
        alert.addButton(withTitle: text("cancel")).keyEquivalent = "\u{1b}"
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 7
        func note(_ string: String) {
            let label = NSTextField(wrappingLabelWithString: string)
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            label.textColor = .secondaryLabelColor
            label.preferredMaxLayoutWidth = 350
            label.widthAnchor.constraint(equalToConstant: 350).isActive = true
            stack.addArrangedSubview(label)
        }
        original.title = text("original")
        original.isEnabled = value.originalRegion != nil
        stack.addArrangedSubview(original)
        if !original.isEnabled { note(text("error.missingOrigin")) }
        func state(_ enabled: Bool) -> String { text(enabled ? "on" : "off") }
        perspective.title = text("perspective")
        perspective.isEnabled = settings.supportsSettings && value.perspective != nil
        stack.addArrangedSubview(perspective)
        if let scale = value.perspective, settings.supportsSettings {
            note("\(state(scale.enabled)) · \(scale.start) % → \(scale.end) %")
            if value.path.closed { note(text("neutral")) }
        } else {
            note(text(settings.supportsSettings ? "missing" : "single"))
        }
        depth.title = text("depth")
        depth.isEnabled = settings.supportsDepth && value.depth != nil && !options.isEmpty
        stack.addArrangedSubview(depth)
        if let route = value.depth, settings.supportsDepth {
            note(
                ([state(route.enabled), text(route.start.rawValue)]
                    + route.changes.map {
                        "\($0.position) % " + text($0.side.rawValue)
                    }).joined(separator: " · "))
            if route.includesStaff != nil && !settings.music { note(text("skipStaff")) }
            if options.isEmpty {
                note(text("error.image"))
            } else if let id = settings.automatic,
                let option = options.first(where: { $0.id == id })
            {
                note(text("target") + " " + option.title)
            } else {
                note(
                    text(
                        doc.pathCopyOrigin?.count == doc.pathPasteboard.changeCount
                            || doc.depthTargetOptions.contains(where: {
                                $0.depthID == route.target && !$0.visible
                            })
                            ? "lost" : "unverified"))
                images.addItem(withTitle: text("choose"))
                for option in options {
                    images.menu?.addItem(withTitle: option.title, action: nil, keyEquivalent: "")
                }
                images.widthAnchor.constraint(equalToConstant: 350).isActive = true
                stack.addArrangedSubview(images)
            }
        } else if settings.supportsSettings, !settings.supportsDepth {
            note(text("noDepth"))
        } else {
            note(text(settings.supportsSettings ? "missing" : "single"))
        }
        for control in [depth as NSControl, images] {
            control.target = self
            control.action = #selector(update)
        }
        update()
        stack.frame.size = stack.fittingSize
        alert.accessoryView = stack
    }

    @objc func update() {
        images.isEnabled = depth.state == .on
        alert.buttons[0].isEnabled =
            !images.isEnabled || snapshot.automatic != nil || images.indexOfSelectedItem > 0
    }

    func run() -> WSSPathPasteSettings? {
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        var result = snapshot
        result.perspective = perspective.state == .on
        result.depth = depth.state == .on
        if result.depth && images.indexOfSelectedItem > 0 {
            result.chosen = ids[images.indexOfSelectedItem - 1]
        }
        return result
    }
}
