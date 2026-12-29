import SwiftUI
import simd

extension WSSMusicNotesDepth {
    /// The same change points at other shares of the path length.
    func moved(_ map: (Float) -> Float) -> Self {
        var result = self
        for index in result.changes.indices {
            result.changes[index].position = map(result.changes[index].position)
        }
        return result
    }
}

extension WSSEditorDocument {
    func canDrawPath(_ id: WSSLayerID) -> Bool {
        guard let layer = pathLayer(id) else { return false }
        return layer.visible && layer.usesActivePath && layer.path != nil
    }

    func canExtendPath(_ id: WSSLayerID) -> Bool {
        guard canDrawPath(id), let path = pathLayer(id)?.path else { return false }
        return !path.closed && path.anchors.count < WSSMusicNotesPath.maximumAnchors
    }

    /// Turns the pen on: for a new path, or to continue an open one.
    func beginPathDrawing(_ id: WSSLayerID, extending: Bool) {
        guard permitsStructureEditing, finishEditing(), selection == .layer(id),
            extending ? canExtendPath(id) : canDrawPath(id),
            let layer = pathLayer(id), let path = layer.path
        else { return }
        let wasEditing = musicNotesPathEditLayer == id
        leaveMusicNotesPathEditing(restoreTransform: false)
        directionCanvas.setEnabled(false)
        maskCanvas.setBrush(false)
        endCanvasTransform()
        transformModeLayer = nil
        highlightedDepthChange = nil
        pathDrawing = .init(
            layer: id, base: path, region: layer.region,
            canvas: SIMD2(
                Double(state.workingModel.canvas.width),
                Double(state.workingModel.canvas.height)),
            allowsClosing: pathAllowsClosing(id), wasEditing: wasEditing, extending: extending)
        focusCanvas?()
    }

    /// Discards the drawing. The document was never changed.
    @discardableResult
    func cancelPathDrawing() -> Bool {
        guard let drawing = pathDrawing else { return false }
        pathDrawing = nil
        restoreModeAfterDrawing(drawing)
        return true
    }

    private func restoreModeAfterDrawing(_ drawing: WSSPathDrawing) {
        guard !closed, selection == .layer(drawing.layer) else { return }
        if drawing.wasEditing {
            beginMusicNotesPathEditing(drawing.layer)
        } else if canTransform(drawing.layer) {
            transformModeLayer = drawing.layer
        }
    }

    /// Takes back the last anchor, and ends drawing where there is none.
    func undoPathDrawingStep() {
        guard pathDrawing != nil else { return }
        if pathDrawing?.removeLast() != true { cancelPathDrawing() }
    }

    /// Writes the drawing into the layer as one Undo step. A drawing that can't be
    /// used stays open, with the reason.
    @discardableResult
    func finishPathDrawing(closed: Bool = false) -> Bool {
        guard var drawing = pathDrawing, drawing.phase != .chooseEnd, permitsStructureEditing,
            finishEditing()
        else { return false }
        // An extension without a new anchor changes nothing.
        if drawing.isExtension, drawing.added == 0 { return cancelPathDrawing() }
        guard drawing.canFinish else {
            drawing.hint = .tooFew
            pathDrawing = drawing
            return false
        }
        guard let index = identity.layers.firstIndex(where: { $0.id == drawing.layer }) else {
            cancelPathDrawing()
            return false
        }
        do {
            let result = try drawing.result(closed: closed)
            var model = state.workingModel
            let map = try drawing.positionMap(to: result.path, in: result.region)
            if model.layers[index].pathLink != nil,
                let linked = try linkedPathModel(
                    at: index,
                    content: model.layers[index].content.withPathGeometry(
                        result.path, region: result.region),
                    places: map, context: .drawing)
            {
                // The drawing becomes the shape of the whole group in one step.
                pathDrawing = nil
                try mutate(
                    linked,
                    name: WSSPathDrawingText.text(drawing.isExtension ? "extendUndo" : "drawUndo"))
                restoreModeAfterDrawing(drawing)
                return true
            }
            switch model.layers[index].content {
            case .particles(var layer):
                layer.source = .bezier(region: result.region, path: result.path)
                if let depth = layer.depth, !depth.changes.isEmpty,
                    let map = try drawing.positionMap(to: result.path, in: result.region)
                {
                    layer.depth = depth.moved(map)
                }
                model.layers[index].content = .particles(layer)
            case .musicNotes(var notes):
                notes.path = result.path
                notes.region = result.region
                // Places along the path are stored in percent of its length.
                if let map = try drawing.positionMap(to: result.path, in: result.region) {
                    notes.depth = notes.depth?.moved(map)
                    if notes.anchorPosition != nil || notes.placementMode == .anchoredSingle {
                        notes.anchorPosition = map(notes.anchorPosition ?? 50)
                    }
                }
                model.layers[index].content = .musicNotes(notes)
            case .text(var text):
                text.path = result.path
                text.region = result.region
                if let map = try drawing.positionMap(to: result.path, in: result.region) {
                    text.motion.position = map(text.motion.position)
                }
                model.layers[index].content = .text(text)
            case .slime(var slime):
                slime.path = result.path
                slime.flowRegion = result.region
                if let map = try drawing.positionMap(to: result.path, in: result.region) {
                    slime.depth = slime.depth?.moved(map)
                }
                model.layers[index].content = .slime(slime)
            default: return false
            }
            _ = try model.explainingLimits { try model.scene() }
            pathDrawing = nil
            try mutate(
                model,
                name: WSSPathDrawingText.text(drawing.isExtension ? "extendUndo" : "drawUndo"))
            restoreModeAfterDrawing(drawing)
            return true
        } catch {
            var error = error
            // The technical detail names the layer, not Music Notes, where it began.
            if let rejection = error as? WSSPathRejection, let layer = pathLayer(drawing.layer) {
                error = WSSPathRejection(
                    reason: rejection.reason, context: rejection.context,
                    detail: layer.pathErrorDetail(rejection.detail))
            }
            drawing.hint = .invalid
            drawing.failure = EditorErrorPresentation.message(error)
            pathDrawing = drawing
            return false
        }
    }

    /// Drawing belongs to one unchanged path of the selected layer.
    func reconcilePathDrawing() {
        guard let drawing = pathDrawing else { return }
        let layer = pathLayer(drawing.layer)
        if selection != .layer(drawing.layer) || !canDrawPath(drawing.layer)
            || layer?.path != drawing.base || layer?.region != drawing.region
        {
            pathDrawing = nil
        }
    }
}

enum WSSPathDrawingText {
    static func text(_ key: String, language: String? = nil) -> String {
        let full = "editor.path.pen." + key
        if let language { return Localization.string(key: full, language: language) }
        return Localization.string(key: full)
    }
}

/// Shown above the canvas only while the pen is on.
struct WSSPathDrawingBar: View {
    @ObservedObject var document: WSSEditorDocument

    var body: some View {
        if let drawing = document.pathDrawing {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Label(title(drawing), systemImage: "pencil.tip")
                        .wupsyFont(.headline)
                    if drawing.phase != .chooseEnd {
                        Text(
                            String(
                                format: WSSPathDrawingText.text("count"), drawing.anchors.count,
                                WSSMusicNotesPath.maximumAnchors)
                        )
                        .wupsyFont(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if drawing.phase == .chooseEnd {
                        Button(WSSPathDrawingText.text("atStart")) {
                            document.choosePathDrawingEnd(atStart: true)
                        }
                        Button(WSSPathDrawingText.text("atEnd")) {
                            document.choosePathDrawingEnd(atStart: false)
                        }
                    } else {
                        Button(WSSPathDrawingText.text("removeLast")) {
                            document.undoPathDrawingStep()
                        }.disabled(drawing.added == 0)
                        Button(WSSPathDrawingText.text("finish")) {
                            document.finishPathDrawing()
                        }.disabled(!drawing.canFinish)
                    }
                    Button(WSSPathDrawingText.text("cancel")) { document.cancelPathDrawing() }
                }
                Text(help(drawing)).wupsyFont(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                if let hint = drawing.hint, hint != .chooseEnd {
                    Text(drawing.failure ?? WSSPathDrawingText.text(hint.rawValue))
                        .wupsyFont(.caption).fontWeight(.semibold).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if drawing.isExtension,
                    document.pathPerspectiveAffectsLength(drawing.layer)
                {
                    Text(WSSPathDrawingText.text("perspective")).wupsyFont(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .wupsyPadding(.horizontal, 10).wupsyPadding(.bottom, 8)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("wss.path.pen")
        }
    }

    private func title(_ drawing: WSSPathDrawing) -> String {
        WSSPathDrawingText.text(drawing.isExtension ? "extendTitle" : "newTitle")
    }

    private func help(_ drawing: WSSPathDrawing) -> String {
        if drawing.phase == .chooseEnd { return WSSPathDrawingText.text("chooseEnd") }
        if drawing.isExtension { return WSSPathDrawingText.text("extendHelp") }
        return WSSPathDrawingText.text(drawing.allowsClosing ? "newHelpClosable" : "newHelp")
    }
}

extension WSSEditorDocument {
    func choosePathDrawingEnd(atStart: Bool) {
        pathDrawing?.chooseEnd(atStart: atStart)
        focusCanvas?()
    }

    /// Whether a changed path length moves a size gradient along the old part.
    func pathPerspectiveAffectsLength(_ id: WSSLayerID) -> Bool {
        let perspective =
            musicNotesLayer(id)?.perspective ?? slimeLayer(id)?.perspective
            ?? particlesLayer(id)?.perspective ?? textLayer(id)?.perspective
        guard let perspective else { return false }
        return perspective.enabled && perspective.start != perspective.end
    }
}

/// Shown over the top of the canvas while a refused anchor or grip gesture explains
/// itself. It takes no layout space and no clicks, so the canvas geometry and the
/// handles under it stay where they are.
struct WSSPathGestureNoticeBar: View {
    @ObservedObject var document: WSSEditorDocument

    var body: some View {
        if let notice = document.visiblePathGestureNotice {
            Label(notice.message, systemImage: "exclamationmark.triangle")
                .wupsyFont(.caption).fontWeight(.semibold).foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .wupsyPadding(.all, 8)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                .wupsyPadding(.horizontal, 10).wupsyPadding(.top, 6)
                .allowsHitTesting(false)
                .accessibilityIdentifier("wss.path.notice")
        }
    }
}
