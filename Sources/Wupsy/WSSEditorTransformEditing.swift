import AppKit

struct WSSCanvasTransformTransaction {
    let layer: WSSLayerID
    let kind: WSSCanvasGesture.Kind
    let model: WSSSceneDocumentV1
    let identity: WSSEditorIdentity
    let selection: WSSEditorSelection?
    /// Set for a drag of a bubble line or point source, which is no frame transform.
    var bubblesHandle: WSSBubblesSourceHandle? = nil
}

enum WSSTransformHint: Hashable {
    case particles, freeNote, notesRegion, slimeFlow, slimeRegion, slime, puddle, starfield
    case bubbleLine, bubblePoint, bubbleRegion, image, storm, textBlock, textRegion

    var text: String {
        switch self {
        case .particles: WSSParticlesText.text("canvasHelp")
        case .freeNote: WSSMusicNotesText.text("freeDragHelp")
        case .notesRegion: WSSMusicNotesText.text("regionHelp")
        case .slimeFlow: WSSSlimeText.text("flowTransformHelp")
        case .slimeRegion: WSSSlimeText.text("regionTransformHelp")
        case .slime: WSSSlimeText.text("transformHelp")
        case .puddle: WSSSlimePuddleText.text("transformHelp")
        case .starfield: WSSStarfieldText.text("help")
        case .bubbleLine: WSSBubblesText.text("lineHelp")
        case .bubblePoint: WSSBubblesText.text("pointHelp")
        case .bubbleRegion: WSSBubblesText.text("regionFrameHelp")
        case .image: EditorText.transformHint.text
        case .storm: WSSStormText.transformHelp
        case .textBlock: WSSTextStrings.text("blockCanvasHelp")
        case .textRegion: WSSTextStrings.text("regionHelp")
        }
    }
}

extension WSSEditorDocument {
    func canTransform(_ layer: WSSLayerID) -> Bool {
        guard let index = identity.layers.firstIndex(where: { $0.id == layer }) else {
            return false
        }
        return supportsTransform(at: index) && workingScene.layers[index].visible
    }

    /// The list already knows visibility from the scene used for its eye symbols.
    func supportsTransform(at index: Int) -> Bool {
        guard !closed, !interactionLocked else { return false }
        let layer = identity.layers[index].id
        return state.workingModel.layers[index].canvasTransform != nil
            || bubblesLayer(layer)?.bubbles.editsSourceHandles == true
            || particlesLayer(layer)?.source.canvasSourceShape != nil
    }

    func transformHelp(for target: WSSEditorSelection) -> String? {
        guard case .layer(let id) = target, canTransform(id) else { return nil }
        return transformHint(for: id).text
    }

    func transformHint(for id: WSSLayerID) -> WSSTransformHint {
        if particlesLayer(id) != nil { return .particles }
        if let notes = musicNotesLayer(id) {
            return notes.placementMode == .freeSingle ? .freeNote : .notesRegion
        }
        if let text = textLayer(id) {
            return text.motion.arrangement == .block ? .textBlock : .textRegion
        }
        if let slime = slimeLayer(id) {
            if slime.flows { return .slimeFlow }
            return slime.configuration.spawnsInRectangle ? .slimeRegion : .slime
        }
        if slimePuddleLayer(id) != nil { return .puddle }
        if starfieldLayer(id) != nil { return .starfield }
        if let bubbles = bubblesLayer(id) {
            switch bubbles.bubbles.source {
            case .line: return .bubbleLine
            case .point: return .bubblePoint
            default: return .bubbleRegion
            }
        }
        return stormLayer(id) == nil ? .image : .storm
    }

    @discardableResult
    func activateStructureRow(_ target: WSSEditorSelection) -> Bool {
        let wasPainting = paintBrushEnabled
        select(target)
        guard !wasPainting, selection == target, case .layer(let id) = target else { return false }
        return activateTransformMode(id)
    }
    // Called by the native responder chain. Text-field Escape remains owned by
    // its field editor; only an actual transform interaction/mode is consumed.
    @discardableResult
    func cancelTransformInteraction() -> Bool {
        guard !closed, !interactionLocked else { return false }
        if cancelPathDrawing() {
            finishCanvasInteraction?()
            return true
        }
        if finishDepthDrag(cancel: true) {
            finishCanvasInteraction?()
            return true
        }
        if musicNotesPathEditLayer != nil {
            if !finishMusicNotesPathGesture(cancel: true) {
                leaveMusicNotesPathEditing(restoreTransform: true)
            }
            finishCanvasInteraction?()
            return true
        }
        if canvasTransform != nil {
            endCanvasTransform(cancel: true)
            finishCanvasInteraction?()
            return true
        }
        guard transformModeLayer != nil else { return false }
        leaveTransformMode()
        return true
    }

    @discardableResult
    func activateTransformMode(_ layer: WSSLayerID) -> Bool {
        guard !closed, !interactionLocked, finishEditing(), selection == .layer(layer),
            canTransform(layer)
        else { return false }
        cancelPathDrawing()
        leaveMusicNotesPathEditing(restoreTransform: false)
        directionCanvas.setEnabled(false)
        maskCanvas.setBrush(false)
        transformModeLayer = layer
        return true
    }
    func leaveTransformMode() {
        leaveMusicNotesPathEditing(restoreTransform: false)
        endCanvasTransform()
        transformModeLayer = nil
        finishCanvasInteraction?()
    }

    @discardableResult
    func beginCanvasTransform(_ layer: WSSLayerID, kind: WSSCanvasGesture.Kind) -> Bool {
        guard musicNotesPathEditLayer == nil, finishEditing(), !closed, !interactionLocked,
            let index = identity.layers.firstIndex(where: { $0.id == layer }),
            state.workingModel.layers[index].canvasTransform != nil,
            kind != .rotate || workingScene.layers[index].allowsCanvasRotation
        else { return false }
        if workingScene.layers[index].isFreeMusicSymbol && kind != .move { return false }
        if case .scaleEdge = kind, !workingScene.layers[index].allowsCanvasEdgeScaling {
            return false
        }
        canvasTransform = WSSCanvasTransformTransaction(
            layer: layer, kind: kind, model: state.workingModel, identity: identity,
            selection: selection)
        canvasTransformRefusal = nil
        return true
    }
    /// Installs the draft, or keeps the last valid one and remembers why this one was
    /// refused, for the notice when the gesture is released here.
    func updateCanvasTransform(_ transform: WSSSceneDocumentV1.Transform) throws {
        guard canvasTransform != nil else { return }
        do {
            try installCanvasTransformDraft(transform)
            canvasTransformRefusal = nil
        } catch {
            canvasTransformRefusal = error
            throw error
        }
    }
    /// A draft the gesture itself refuses before it reaches the document, such as a
    /// corner dragged past the opposite side.
    func refuseCanvasTransform(_ error: Error) {
        guard canvasTransform != nil else { return }
        canvasTransformRefusal = error
    }
    private func installCanvasTransformDraft(_ transform: WSSSceneDocumentV1.Transform) throws {
        guard let transaction = canvasTransform, !closed, !interactionLocked,
            let index = identity.layers.firstIndex(where: { $0.id == transaction.layer })
        else { return }
        _ = try transform.native()
        var model = state.workingModel
        if let changed = try pathGestureContent(transform, transaction) {
            if let linked = try linkedCanvasModel(
                index, changed.content, places: changed.places, transaction)
            {
                installMutation(linked, ids: nil, selected: nil)
                return
            }
            model.layers[index].content = changed.content
            _ = try model.scene()
            installMutation(model, ids: nil, selected: nil)
            return
        }
        switch model.layers[index].content {
        case .particles(var layer):
            let size = SIMD2(
                transform.size[0] * transform.scale[0], transform.size[1] * transform.scale[1])
            layer.source = layer.source.inEditorRegion(
                .init(
                    x: transform.center[0] - size.x / 2, y: transform.center[1] - size.y / 2,
                    width: size.x, height: size.y))
            try layer.source.validate()
            model.layers[index].content = .particles(layer)
        case .slimePuddle(var layer):
            layer.transform = transform
            _ = try layer.nativeTransform()
            model.layers[index].content = .slimePuddle(layer)
        case .slime(var layer):
            try layer.applyEditingTransform(transform)
            model.layers[index].content = .slime(layer)
        case .image(var image):
            image.transform = transform
            model.layers[index].content = .image(image)
        case .musicNotes(var layer):
            if layer.placementMode == .freeSingle {
                layer.freePosition = SIMD2(transform.center[0], transform.center[1])
                model.layers[index].content = .musicNotes(layer)
                break
            }
            let width = transform.size[0] * transform.scale[0]
            let height = transform.size[1] * transform.scale[1]
            layer.region = .init(
                x: transform.center[0] - width / 2, y: transform.center[1] - height / 2,
                width: width, height: height)
            model.layers[index].content = .musicNotes(layer)
        case .text(let layer):
            guard
                let originalIndex = transaction.identity.layers.firstIndex(where: {
                    $0.id == transaction.layer
                }), case .text(let original) = transaction.model.layers[originalIndex].content
            else { return }
            model.layers[index].content = .text(
                layer.applying(transform, original: original, kind: transaction.kind))
        case .starfield(var layer):
            guard
                let originalIndex = transaction.identity.layers.firstIndex(where: {
                    $0.id == transaction.layer
                }),
                case .starfield(let original) = transaction.model.layers[originalIndex].content
            else { return }
            if case .move = transaction.kind {
                let baseline = original.starfield.canvasTransform
                layer.starfield = original.starfield
                layer.starfield.x += Double(transform.center[0] - baseline.center[0])
                layer.starfield.y += Double(transform.center[1] - baseline.center[1])
                try layer.validate()
            } else {
                layer.starfield = try original.starfield.applying(transform)
            }
            model.layers[index].content = .starfield(layer)
        case .bubbles(var layer):
            guard
                let originalIndex = transaction.identity.layers.firstIndex(where: {
                    $0.id == transaction.layer
                }),
                case .bubbles(let original) = transaction.model.layers[originalIndex].content,
                original.editsRegion
            else { return }
            layer.bubbles = original.bubbles.applyingRegion(transform, kind: transaction.kind)
            try layer.validate()
            model.layers[index].content = .bubbles(layer)
        case .storm(var layer):
            guard
                let originalIndex = transaction.identity.layers.firstIndex(where: {
                    $0.id == transaction.layer
                }),
                case .storm(let original) = transaction.model.layers[originalIndex].content
            else { return }
            layer.storm = try WSSStormCanvas.applying(
                transform, original: original.storm, kind: transaction.kind)
            model.layers[index].content = .storm(layer)
        default: return
        }
        if let linked = try linkedCanvasModel(
            index, model.layers[index].content, places: nil, transaction)
        {
            installMutation(linked, ids: nil, selected: nil)
            return
        }
        _ = try model.scene()
        try model.checkTextFields(
            replacing: state.workingModel, device: previewResources.device)
        installMutation(model, ids: nil, selected: nil)
    }
    /// For a member of a path group: the draft for the whole group, from the model the
    /// gesture began with, so that every member gets the same validated geometry and
    /// places move once. Where the geometry is as it began (a free symbol moved, a pad
    /// moved, the frame dragged back), only the layer itself changes. Nil for a layer
    /// without a group. Throws `WSSPathGroupRefusal`; the last draft then stays.
    private func linkedCanvasModel(
        _ index: Int, _ content: WSSSceneDocumentV1.Layer.Content,
        places: ((Float) -> Float)?, _ transaction: WSSCanvasTransformTransaction
    ) throws -> WSSSceneDocumentV1? {
        guard transaction.model.layers.indices.contains(index),
            transaction.model.layers[index].pathLink != nil
        else { return nil }
        if let linked = try linkedPathModel(
            at: index, content: content, places: places, context: .gesture,
            base: transaction.model)
        {
            return linked
        }
        var model = transaction.model
        model.layers[index].content = content
        _ = try model.scene()
        return model
    }
    /// Turning or resizing the movement rectangle of a path, always computed from
    /// the layer as it was when the gesture began. Nil for every other gesture.
    /// In a path group the places of every member move by `places`, and a rotated
    /// rectangle keeps the shortest side every Music Notes member needs.
    private func pathGestureContent(
        _ transform: WSSSceneDocumentV1.Transform, _ transaction: WSSCanvasTransformTransaction
    ) throws -> (content: WSSSceneDocumentV1.Layer.Content, places: ((Float) -> Float)?)? {
        guard
            let index = transaction.identity.layers.firstIndex(where: { $0.id == transaction.layer }
            )
        else { return nil }
        let original = transaction.model.layers[index].content
        guard let layer = original.pathLayer, let path = layer.path else { return nil }
        if case .musicNotes(let notes) = original, notes.placementMode == .freeSingle {
            return nil
        }
        let linked = transaction.model.layers[index].pathLink != nil
        switch transaction.kind {
        case .move: return nil
        case .rotate:
            let change = WSSPathTransform.rotate(degrees: Double(transform.rotation) * 180 / .pi)
            if linked {
                return try original.transformedPathForGroup(
                    change, shortestSide: transaction.model.pathShortestSide(at: index))
            }
            return (try original.transformingPath(change), nil)
        case .scale, .scaleEdge:
            let width = transform.size[0] * transform.scale[0]
            let height = transform.size[1] * transform.scale[1]
            let region = WSSSceneDocumentV1.Region(
                x: transform.center[0] - width / 2, y: transform.center[1] - height / 2,
                width: width, height: height)
            guard linked else {
                return (try original.replacingPath(path, region: region, stretched: true), nil)
            }
            // The same map `replacingPath` uses for one layer, for every member.
            let places = try path.stretchMap(
                from: SIMD2(Double(layer.region.width), Double(layer.region.height)),
                to: SIMD2(Double(width), Double(height)))
            return (try original.replacingPath(path, region: region, stretched: false), places)
        }
    }
    func endCanvasTransform(cancel: Bool = false) {
        guard let transaction = canvasTransform else { return }
        canvasTransform = nil
        let refusal = canvasTransformRefusal
        canvasTransformRefusal = nil
        // After the Undo step, so the notice tells what the model holds now.
        defer { if !cancel { updateFrameGestureNotice(transaction, refusal: refusal) } }
        guard state.workingModel != transaction.model else { return }
        if cancel {
            installMutation(
                transaction.model, ids: transaction.identity, selected: transaction.selection)
        } else {
            let name: String
            switch transaction.kind {
            case .move: name = EditorText.moveImage.text
            case .scale, .scaleEdge: name = EditorText.scaleImage.text
            case .rotate: name = EditorText.rotateImage.text
            }
            let undoName: String
            if let bubbles = bubblesLayer(transaction.layer) {
                let key: String
                switch bubbles.bubbles.source {
                case .line:
                    key = transaction.bubblesHandle == .body ? "lineMoveUndo" : "lineEndUndo"
                case .point: key = "pointMoveUndo"
                default: key = transaction.kind == .move ? "regionMoveUndo" : "regionResizeUndo"
                }
                undoName = WSSBubblesText.text(key)
            } else if particlesLayer(transaction.layer) != nil {
                undoName =
                    transaction.kind == .rotate
                    ? WSSPathTransformText.text("rotateUndo")
                    : WSSParticlesText.text("geometryUndo")
            } else if starfieldLayer(transaction.layer) != nil {
                undoName = WSSStarfieldText.title
            } else if stormLayer(transaction.layer) != nil {
                undoName = WSSStormText.transformUndo(transaction.kind)
            } else if transaction.kind == .rotate, pathLayer(transaction.layer) != nil {
                undoName = WSSPathTransformText.text("rotateUndo")
            } else {
                undoName = name
            }
            registerModelUndo(
                transaction.model, name: undoName, ids: transaction.identity,
                selected: transaction.selection)
        }
    }
    /// After a frame gesture of a path layer: the reason if the released frame was
    /// refused, in the notice of refused path gestures; else no notice once the
    /// gesture changed something. A free single symbol has no frame of its own.
    private func updateFrameGestureNotice(
        _ transaction: WSSCanvasTransformTransaction, refusal: Error?
    ) {
        guard let index = identity.layers.firstIndex(where: { $0.id == transaction.layer }),
            pathLayer(transaction.layer) != nil || textLayer(transaction.layer) != nil,
            musicNotesLayer(transaction.layer)?.placementMode != .freeSingle
        else { return }
        let changed = transaction.model != state.workingModel
        guard let refusal else {
            if changed { pathGestureNotice = nil }
            return
        }
        let message = pathGestureNoticeMessage(
            for: refusal, layer: transaction.layer, adopted: changed, context: .frame)
        pathGestureNotice = .init(
            layer: transaction.layer, path: pathLayer(transaction.layer)?.path, message: message,
            frame: state.workingModel.layers[index].content)
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: message])
    }
}
