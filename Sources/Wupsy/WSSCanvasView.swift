import Combine
import MetalKit
import SwiftUI

struct WSSCanvasPresentation {
    let zoom: CGFloat?
    let origin: CGPoint
}

struct WSSCanvasView: NSViewRepresentable {
    @Environment(\.wupsyMetrics) private var metrics
    @ObservedObject var document: WSSEditorDocument
    @Binding var zoom: CGFloat?  // nil is Fit; 1 is one Scene unit per point.
    func makeNSView(context: Context) -> WSSCanvasScrollView {
        WSSCanvasScrollView(document: document)
    }
    func updateNSView(_ view: WSSCanvasScrollView, context: Context) {
        view.interfaceMetrics = metrics
        view.onZoom = { zoom = $0 }
        view.update(document, zoom: zoom)
    }
    static func dismantleNSView(_ view: WSSCanvasScrollView, coordinator: ()) { view.shutdown() }
}

@MainActor final class WSSCanvasScrollView: NSScrollView {
    let surface: WSSStaticCanvasSurface
    private var zoom: CGFloat?
    private var pendingPresentation: WSSCanvasPresentation?
    private var currentZoom: CGFloat = 1
    var interfaceMetrics = WupsyMetrics() {
        didSet {
            if interfaceMetrics != oldValue { surface.interfaceMetrics = interfaceMetrics }
        }
    }
    private var imageOrigin = CGPoint.zero
    var onZoom: ((CGFloat?) -> Void)?
    var presentationZoom: CGFloat? { zoom }
    private weak var document: WSSEditorDocument?
    private typealias PendingGesture = (
        gesture: WSSCanvasGesture, layer: WSSLayerID, start: CGPoint, active: Bool,
        point: CGPoint, snap: WSSCanvasSnap?
    )
    private var pending: PendingGesture? {
        didSet { surface.snapOverlay.display = pending?.snap?.display }
    }
    private var snappingChanges: AnyCancellable?
    var snapDisplay: WSSSnapDisplay? { surface.snapOverlay.display }
    private var pathDragStart: (point: CGPoint, scale: SIMD2<Double>)?
    /// A pressed depth mark; it becomes a drag after a few points of movement.
    private var depthPress:
        (layer: WSSLayerID, index: Int, start: CGPoint, active: Bool, tracker: WSSDepthTracker)?
    private var sourceDrag:
        (layer: WSSLayerID, handle: WSSBubblesSourceHandle, start: CGPoint, active: Bool)?
    var penPress: WSSPenPress?
    private var focusObservers: [NSObjectProtocol] = []
    enum InteractionPhase {
        case idle, pendingTransform, moving, scaling, rotating, panning, painting
    }
    var interactionPhase: InteractionPhase {
        if panPoint != nil { return .panning }
        if document?.activeCanvasPaint?.isDrawing == true { return .painting }
        if let depthPress { return depthPress.active ? .moving : .pendingTransform }
        if let penPress { return penPress.active ? .moving : .pendingTransform }
        if let sourceDrag {
            if !sourceDrag.active { return .pendingTransform }
            return sourceDrag.handle == .body ? .moving : .scaling
        }
        guard let pending else { return .idle }
        guard pending.active else { return .pendingTransform }
        switch pending.gesture.kind {
        case .move: return .moving
        case .scale, .scaleEdge: return .scaling
        case .rotate: return .rotating
        }
    }
    var isTransforming: Bool {
        pending != nil || sourceDrag != nil || document?.musicNotesPathGesture != nil
            || depthPress != nil || penPress != nil
    }
    private var spaceDown: Bool { document?.canvasSpaceDown == true }
    private var panPoint: CGPoint?
    override var acceptsFirstResponder: Bool { true }
    // NSScrollView's default implementation forwards focus to its document view
    // (or the window). Canvas input must retain the responder it explicitly requests.
    override func becomeFirstResponder() -> Bool { true }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, let action = WSSCanvasZoomCommand.decode(event) {
            return performZoom(action)
        }
        return super.performKeyEquivalent(with: event)
    }
    var canPerformZoom: Bool {
        guard let document else { return false }
        return !document.closed && !isTransforming && !document.interactionLocked
            && !document.hasActivePaintInteraction
    }
    @discardableResult func performZoom(_ action: WSSCanvasZoomCommand) -> Bool {
        guard let document, !document.closed else { return false }
        // Consume valid shortcuts without a beep, but keep active gesture geometry frozen.
        guard canPerformZoom else { return true }
        switch action {
        case .zoomIn: setZoom(currentZoom * 1.25)
        case .zoomOut: setZoom(currentZoom / 1.25)
        case .fit: setZoom(nil)
        case .actualSize: setZoom(1)
        }
        return true
    }
    override func magnify(with event: NSEvent) {
        applyMagnification(
            event.magnification, at: surface.convert(event.locationInWindow, from: nil))
    }
    func applyMagnification(_ delta: CGFloat, at anchor: CGPoint) {
        guard delta.isFinite, delta != 0, delta > -1, anchor.x.isFinite, anchor.y.isFinite,
            let document, !document.closed, !isTransforming,
            !document.interactionLocked, !document.hasActivePaintInteraction
        else { return }
        setZoom(currentZoom * (1 + delta), anchor: anchor)
    }
    private func setZoom(_ value: CGFloat?, anchor: CGPoint? = nil) {
        let anchoredScene = anchor.map {
            WSSCanvasGeometry.scenePoint(
                $0, origin: imageOrigin, zoom: currentZoom, height: surface.sceneSize.height)
        }
        let viewportOffset = anchor.map {
            CGPoint(x: $0.x - contentView.bounds.minX, y: $0.y - contentView.bounds.minY)
        }
        zoom = value.map { min(4, max(0.05, $0)) }
        resizeCanvas()
        if let anchoredScene, let viewportOffset {
            let point = viewPoint(for: anchoredScene)
            let desired = CGPoint(x: point.x - viewportOffset.x, y: point.y - viewportOffset.y)
            contentView.scroll(
                to: contentView.constrainBoundsRect(CGRect(origin: desired, size: contentSize))
                    .origin)
            reflectScrolledClipView(contentView)
            refreshMaskCursor()
        }
        onZoom?(zoom)
    }
    override func keyDown(with event: NSEvent) {
        if let document, !isTransforming, penKey(document, code: event.keyCode) { return }
        if event.keyCode == 51 || event.keyCode == 117, document?.musicNotesPathEditLayer != nil {
            if let document {
                do { try document.removeMusicNotesPathAnchor() } catch { NSSound.beep() }
                surface.updateMusicNotesPath(document)
            }
            return
        }
        if event.keyCode == 53 {
            // A handle drag beside the brush ends before the brush does.
            if document?.canvasTransform != nil, document?.cancelTransformInteraction() == true {
                return
            }
            if document?.cancelPaintInteraction() == true
                || document?.cancelTransformInteraction() == true
            {
                return
            }
        }
        if event.keyCode == 49 {
            guard !isTransforming, document?.activeCanvasPaint?.isDrawing != true else { return }
            document?.canvasSpaceDown = true
        } else {
            super.keyDown(with: event)
        }
    }
    override func cancelOperation(_ sender: Any?) {
        if document?.canvasTransform != nil, document?.cancelTransformInteraction() == true {
            return
        }
        if document?.cancelPaintInteraction() != true
            && document?.cancelTransformInteraction() != true
        {
            super.cancelOperation(sender)
        }
    }
    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 {
            document?.canvasSpaceDown = false
        } else {
            super.keyUp(with: event)
        }
    }
    override func resignFirstResponder() -> Bool {
        cancelInputForFocusLoss()
        return super.resignFirstResponder()
    }
    private func cancelMaskStroke() {
        if surface.ownsMaskSession { document?.activeCanvasPaint?.cancelStroke() }
    }
    func beginPan(_ event: NSEvent) {
        if window?.firstResponder !== self { window?.makeFirstResponder(self) }
        if spaceDown {
            surface.maskCursor = nil
            panPoint = event.locationInWindow
            NSCursor.closedHand.set()
        }
    }
    func dragPan(_ event: NSEvent) {
        // The mouse gesture remains Pan-owned until mouse-up, but release stops
        // its motion immediately. A trailing drag must never turn into painting.
        guard let old = panPoint else { return }
        let point = event.locationInWindow
        panPoint = point
        guard spaceDown else { return }
        let origin = contentView.bounds.origin
        contentView.scroll(
            to: contentView.constrainBoundsRect(
                CGRect(
                    origin: CGPoint(x: origin.x - point.x + old.x, y: origin.y + point.y - old.y),
                    size: contentView.bounds.size)
            ).origin)
        reflectScrolledClipView(contentView)
        surface.refreshDirectionOverlay()
    }
    func endPan() {
        panPoint = nil
        updateSpaceCursor()
    }
    private func updateSpaceCursor() {
        let focusedView = window?.firstResponder as? NSView
        let hasCanvasFocus = focusedView === self || focusedView?.isDescendant(of: self) == true
        guard hasCanvasFocus || panPoint != nil,
            !isTransforming, document?.activeCanvasPaint?.isDrawing != true
        else { return }
        if spaceDown {
            surface.maskCursor = nil
            if panPoint == nil { NSCursor.openHand.set() } else { NSCursor.closedHand.set() }
        } else {
            refreshMaskCursor(force: true)
            if surface.maskCursor != nil, document?.paintBrushEnabled == true {
                NSCursor.crosshair.set()
            } else {
                NSCursor.arrow.set()
            }
        }
    }
    private func cancelInputForFocusLoss() {
        cancelMaskStroke()
        finishTransform()
        if surface.ownsMaskSession { document?.canvasSpaceDown = false }
        panPoint = nil
        surface.maskCursor = nil
        NSCursor.arrow.set()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        for observer in focusObservers { NotificationCenter.default.removeObserver(observer) }
        focusObservers.removeAll()
        if let window {
            for (name, object): (Notification.Name, AnyObject) in [
                (NSWindow.didResignKeyNotification, window),
                (NSApplication.didResignActiveNotification, NSApplication.shared),
            ] {
                focusObservers.append(
                    NotificationCenter.default.addObserver(
                        forName: name, object: object, queue: .main
                    ) { [weak self] _ in
                        MainActor.assumeIsolated { self?.cancelInputForFocusLoss() }
                    })
            }
        } else {
            cancelInputForFocusLoss()
        }
    }
    override func scrollWheel(with event: NSEvent) {
        cancelMaskStroke()
        guard !isTransforming else { return }
        super.scrollWheel(with: event)
        refreshMaskCursor()
    }
    private func refreshMaskCursor(force: Bool = false) {
        surface.refreshDirectionOverlay()
        guard force || surface.maskCursor != nil, document?.paintBrushEnabled == true, let window
        else { return }
        let point = surface.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        surface.maskCursor =
            surface.visibleRect.contains(point)
            ? WSSCanvasGeometry.scenePoint(
                point, origin: imageOrigin, zoom: currentZoom, height: surface.sceneSize.height)
            : nil
    }
    func viewPoint(for scenePoint: SIMD2<Float>) -> CGPoint {
        WSSCanvasGeometry.viewportPoint(
            scenePoint, origin: imageOrigin, zoom: currentZoom, height: surface.sceneSize.height)
    }
    func canvasHit(at point: CGPoint) -> WSSCanvasHit? {
        guard let document, !document.closed, !document.interactionLocked,
            document.musicNotesPathEditLayer == nil
        else { return nil }
        // Like a selected region, the line and the point stay reachable through images.
        if let source = document.editedSourceHandles,
            let handle = WSSBubblesSourceGeometry.hit(
                point, source.shape, origin: imageOrigin, zoom: currentZoom,
                height: surface.sceneSize.height, scale: { interfaceMetrics.target($0) })
        {
            return .bubblesSource(source.layer, handle)
        }
        return WSSCanvasInteractionGeometry.hit(
            point: point, scene: document.workingScene, identity: document.identity,
            selected: document.transformModeLayer, origin: imageOrigin, zoom: currentZoom,
            handleRadius: interfaceMetrics.target(9),
            minimumSlimeMoveSize: interfaceMetrics.target(
                WSSCanvasInteractionGeometry.minimumSlimeMoveSize))
    }
    /// While an empty puddle area is painted, its handles still resize and turn
    /// it and its frame lines move it; everything else belongs to the brush.
    func brushFrameHit(at point: CGPoint) -> WSSCanvasHit? {
        guard let document, !document.closed, !document.interactionLocked,
            let id = document.brushFrameLayer,
            let index = document.identity.layers.firstIndex(where: { $0.id == id }),
            document.workingScene.layers.indices.contains(index),
            let transform = document.workingScene.layers[index].canvasTransform
        else { return nil }
        let hit = WSSCanvasInteractionGeometry.hit(
            point: point, scene: document.workingScene, identity: document.identity,
            selected: id, origin: imageOrigin, zoom: currentZoom,
            handleRadius: interfaceMetrics.target(9))
        switch hit {
        case .corner(id, _), .edge(id, _), .rotation(id): return hit
        default: break
        }
        let corners = WSSCanvasInteractionGeometry.corners.map {
            viewPoint(for: transform.point($0))
        }
        func length(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
        // A small area keeps most of its inside for painting.
        let reach = min(
            interfaceMetrics.target(6),
            min(length(corners[0], corners[1]), length(corners[1], corners[2])) * 0.2)
        for side in 0..<4 {
            let a = corners[side]
            let b = corners[(side + 1) % 4]
            let d = CGPoint(x: b.x - a.x, y: b.y - a.y)
            let t = max(
                0,
                min(
                    1,
                    ((point.x - a.x) * d.x + (point.y - a.y) * d.y)
                        / max(0.0001, d.x * d.x + d.y * d.y)))
            if length(point, CGPoint(x: a.x + d.x * t, y: a.y + d.y * t)) <= reach {
                return .image(id)
            }
        }
        return nil
    }
    func beginInteraction(_ event: NSEvent) {
        guard let document, !document.closed, !document.interactionLocked else { return }
        if window?.firstResponder !== self {
            guard document.acceptInput?() ?? true,
                window?.makeFirstResponder(self) == true
            else { return }
        }
        let interactionInProgress =
            pending != nil || panPoint != nil || document.canvasTransform != nil
        // A new mouse-down also ends an abandoned drag whose outside mouse-up
        // was not delivered. Space is a held key, never a latched tool choice.
        if panPoint != nil { endPan() }
        if spaceDown {
            beginPan(event)
            return
        }
        let point = surface.convert(event.locationInWindow, from: nil)
        // While the pen is on, no other canvas tool takes the click.
        if document.pathDrawing != nil {
            finishTransform()
            penDown(document, at: point, clicks: event.clickCount)
            return
        }
        if let mark = depthMarkHit(at: point) {
            finishTransform()
            pressDepthMark(mark.layer, mark.index, at: point)
            return
        }
        if document.musicNotesPathEditLayer != nil {
            finishTransform()
            let overlay = surface.musicNotesPathOverlay
            if event.clickCount >= 2, let segment = overlay.segment(at: point) {
                do {
                    try document.insertMusicNotesPathAnchor(
                        segment: segment.index, fraction: segment.fraction)
                } catch { NSSound.beep() }
            } else if let handle = overlay.handle(at: point),
                document.beginMusicNotesPathGesture(handle)
            {
                if let gesture = document.musicNotesPathGesture {
                    pathDragStart = (
                        event.locationInWindow,
                        Double(currentZoom)
                            * SIMD2(Double(gesture.region.width), Double(gesture.region.height))
                    )
                }
            } else {
                document.musicNotesPathAnchor = nil
            }
            surface.updateMusicNotesPath(document)
            return
        }
        if let paint = document.activeCanvasPaint, paint.brushEnabled {
            // An abandoned handle drag ends before anything new starts.
            if pending != nil { finishTransform() }
            if let hit = brushFrameHit(at: point) {
                surface.maskCursor = nil
                beginGesture(hit, at: point, event: event)
                return
            }
            let scene = WSSCanvasGeometry.scenePoint(
                point, origin: imageOrigin, zoom: currentZoom, height: surface.sceneSize.height)
            _ = paint.begin(scene, erase: event.modifierFlags.contains(.option))
            window?.makeFirstResponder(self)
            surface.maskCursor = scene
            return
        }
        guard let hit = canvasHit(at: point) else {
            if event.type == .leftMouseDown, event.clickCount == 1,
                !interactionInProgress, document.transformModeLayer != nil
            {
                _ = document.cancelTransformInteraction()
                surface.update(document)
            }
            return
        }
        document.select(.layer(hit.layer))
        if event.clickCount >= 2 { document.activateTransformMode(hit.layer) }
        if document.musicNotesLayer(hit.layer)?.placementMode == .freeSingle {
            document.activateTransformMode(hit.layer)
        }
        surface.update(document)
        prepareSnapBounds()
        guard document.transformModeLayer == hit.layer else { return }
        beginGesture(hit, at: point, event: event)
    }
    private func beginGesture(_ hit: WSSCanvasHit, at point: CGPoint, event: NSEvent) {
        if case .bubblesSource(let layer, let handle) = hit {
            sourceDrag = (layer, handle, point, false)
            return
        }
        guard let document, document.selection == .layer(hit.layer),
            let index = document.identity.layers.firstIndex(where: { $0.id == hit.layer }),
            var transform = document.state.workingModel.layers[index].canvasTransform
        else { return }
        let kind: WSSCanvasGesture.Kind
        switch hit {
        case .image: kind = .move
        case .corner(_, let index):
            // Images keep their proportions and Shift frees them. Path rectangles
            // are free and Shift keeps their proportions.
            // Text at a fixed place only has a size.
            let text = document.textLayer(hit.layer)
            let isRegion = document.pathLayer(hit.layer) != nil || text != nil
            let shift = event.modifierFlags.contains(.shift)
            kind = .scale(
                index,
                independent: isRegion
                    ? !shift && text?.motion.arrangement != .block
                    : document.slimeLayer(hit.layer)?.configuration.spawnsInRectangle == true
                        || document.bubblesLayer(hit.layer) != nil
                        || document.particlesLayer(hit.layer).map {
                            WSSParticlesSourceKind($0.source) == .rectangle
                        } == true || shift)
        case .edge(_, let index): kind = .scaleEdge(index)
        case .rotation:
            kind = .rotate
            if let text = document.textLayer(hit.layer) { transform = text.rotationTransform }
        case .bubblesSource: return
        }
        let scene = WSSCanvasGeometry.scenePoint(
            point, origin: imageOrigin, zoom: currentZoom, height: surface.sceneSize.height)
        pending = (
            WSSCanvasGesture(kind: kind, transform: transform, start: scene), hit.layer, point,
            false, point, nil
        )
        surface.update(document)
    }
    func dragInteraction(_ event: NSEvent) {
        if panPoint != nil {
            dragPan(event)
            return
        }
        if depthPress != nil {
            dragDepthMark(to: surface.convert(event.locationInWindow, from: nil))
            return
        }
        if let document, penPress != nil {
            penDragged(document, to: surface.convert(event.locationInWindow, from: nil))
            return
        }
        if let document, let start = pathDragStart, document.musicNotesPathGesture != nil {
            let point = event.locationInWindow
            let delta = SIMD2(Double(point.x - start.point.x), Double(point.y - start.point.y))
            document.dragMusicNotesPath(by: delta / start.scale)
            surface.updateMusicNotesPath(document)
            return
        }
        if let document, document.activeCanvasPaint?.isDrawing == true {
            let scene = WSSCanvasGeometry.scenePoint(
                surface.convert(event.locationInWindow, from: nil), origin: imageOrigin,
                zoom: currentZoom, height: surface.sceneSize.height)
            document.activeCanvasPaint?.append(scene)
            surface.maskCursor = scene
            return
        }
        if let document, var drag = sourceDrag {
            let point = surface.convert(event.locationInWindow, from: nil)
            if !drag.active {
                guard hypot(point.x - drag.start.x, point.y - drag.start.y) >= 3 else { return }
                guard document.beginPointOrLineSourceDrag(drag.layer, drag.handle) else {
                    sourceDrag = nil
                    return
                }
                drag.active = true
                sourceDrag = drag
                if drag.handle == .body { NSCursor.closedHand.set() }
            }
            // View coordinates grow downwards. A drag beyond the allowed values keeps the
            // last valid source.
            let delta = SIMD2(
                Double(point.x - drag.start.x), Double(drag.start.y - point.y))
            try? document.dragPointOrLineSource(by: delta / Double(currentZoom))
            surface.update(document)
            return
        }
        guard let document, var value = pending else { return }
        let point = surface.convert(event.locationInWindow, from: nil)
        if !value.active {
            guard hypot(point.x - value.start.x, point.y - value.start.y) >= 3 else { return }
            guard document.beginCanvasTransform(value.layer, kind: value.gesture.kind) else {
                pending = nil
                return
            }
            value.active = true
            value.snap = makeSnap(value.layer, kind: value.gesture.kind)
        }
        value.point = point
        applyTransform(value, suspended: event.modifierFlags.contains(.command))
    }
    private func applyTransform(_ gesture: PendingGesture, suspended: Bool) {
        var value = gesture
        guard let document, document.canvasTransform?.layer == value.layer else {
            pending = nil
            return
        }
        let scene = WSSCanvasGeometry.scenePoint(
            value.point, origin: imageOrigin, zoom: currentZoom, height: surface.sceneSize.height)
        do {
            var transform = try value.gesture.transform(at: scene)
            if var snap = value.snap {
                let center = snap.apply(
                    SIMD2(transform.center[0], transform.center[1]), zoom: Double(currentZoom),
                    suspended: suspended)
                transform.center = [center.x, center.y]
                value.snap = snap
            }
            try document.updateCanvasTransform(transform)
        } catch {
            // Keep the last valid transform when a drag exceeds the WSS bounds; the
            // document tells why once the gesture is released there.
            document.refuseCanvasTransform(error)
            value.snap = pending?.snap
        }
        pending = value
        surface.update(document)
    }
    // Command suspends snapping also while the mouse rests.
    override func flagsChanged(with event: NSEvent) {
        if let value = pending, value.active, value.snap != nil {
            applyTransform(value, suspended: event.modifierFlags.contains(.command))
        }
        super.flagsChanged(with: event)
    }
    /// The image of a layer as the canvas has prepared it.
    private func alphaSource(_ layer: WSSLayerID) -> (key: WSSAlphaKey, source: WSSAlphaSource)? {
        guard let document, !document.closed,
            let index = document.identity.layers.firstIndex(where: { $0.id == layer }),
            case .image(let image) = document.state.workingModel.layers[index].content,
            let fingerprint = document.state.resourceCatalog[image.asset],
            let prepared = surface.resources?.images[WSSAssetID(value: image.asset)]
        else { return nil }
        return (
            WSSAlphaKey(
                content: fingerprint.sha256, width: prepared.texture.width,
                height: prepared.texture.height, uvScale: prepared.uvScale),
            WSSAlphaSource(texture: prepared.texture, uvScale: prepared.uvScale)
        )
    }
    /// Analyses the selected image ahead of a move, never during one.
    func prepareSnapBounds() {
        guard let document, !document.closed, document.canvasTransform == nil,
            document.snapping.enabled, document.snapping.mode == .content,
            case .layer(let id) = document.selection, let value = alphaSource(id)
        else { return }
        document.alphaBounds.request(value.key, source: value.source)
    }
    /// Fixed for the whole gesture: without a finished analysis it does not snap.
    private func makeSnap(_ layer: WSSLayerID, kind: WSSCanvasGesture.Kind) -> WSSCanvasSnap? {
        guard kind == .move, let document, document.snapping.enabled,
            let index = document.identity.layers.firstIndex(where: { $0.id == layer }),
            case .image(let image) = document.state.workingModel.layers[index].content,
            let transform = try? image.transform.native()
        else { return nil }
        let canvas = SIMD2(Float(surface.sceneSize.width), Float(surface.sceneSize.height))
        switch document.snapping.mode {
        case .full:
            return WSSCanvasSnap(bounds: .full(transform), canvas: canvas, showsContent: false)
        case .content:
            guard let value = alphaSource(layer),
                let content = document.alphaBounds.content(for: value.key)
            else { return nil }
            return WSSCanvasSnap(
                bounds: .content(content, transform: transform), canvas: canvas, showsContent: true)
        }
    }
    func finishTransform(cancel: Bool = false) {
        pending = nil
        sourceDrag = nil
        pathDragStart = nil
        depthPress = nil
        penPress = nil
        document?.finishMusicNotesPathGesture(cancel: cancel)
        document?.finishDepthDrag(cancel: cancel)
        document?.endCanvasTransform(cancel: cancel)
        if let document, !document.closed { surface.update(document) }
    }
    func endInteraction(_ event: NSEvent? = nil) {
        if panPoint != nil {
            finishTransform()
            endPan()
            return
        }
        if let event, pathDragStart != nil || depthPress?.active == true || penPress != nil {
            dragInteraction(event)
        }
        if let document, penPress != nil { penUp(document) }
        if let document, document.activeCanvasPaint?.isDrawing == true, let event {
            let scene = WSSCanvasGeometry.scenePoint(
                surface.convert(event.locationInWindow, from: nil), origin: imageOrigin,
                zoom: currentZoom, height: surface.sceneSize.height)
            document.activeCanvasPaint?.finish(scene)
        }
        finishTransform()
        endPan()
    }
    /// The depth mark of the selected layer at this place. Anchors, grips and the
    /// resize and rotation handles of the movement frame come first.
    func depthMarkHit(at point: CGPoint) -> (layer: WSSLayerID, index: Int)? {
        guard let document, !document.closed, !document.interactionLocked,
            document.pathDrawing == nil, !document.paintBrushEnabled,
            case .layer(let id) = document.selection,
            let index = surface.musicNotesPathOverlay.depthMark(at: point)
        else { return nil }
        if document.musicNotesPathEditLayer != nil {
            guard surface.musicNotesPathOverlay.handle(at: point) == nil else { return nil }
        } else {
            switch canvasHit(at: point) {
            case .corner, .edge, .rotation, .bubblesSource(_, .end), .bubblesSource(_, .radius):
                return nil
            default: break
            }
        }
        return (id, index)
    }
    private func pressDepthMark(_ layer: WSSLayerID, _ index: Int, at point: CGPoint) {
        let overlay = surface.musicNotesPathOverlay
        guard let document, let depth = document.pathDepth(layer),
            depth.changes.indices.contains(index), let path = overlay.path,
            let line = overlay.polyline(path)
        else { return }
        let position = CGFloat(depth.changes[index].position) / 100
        let range = depth.canvasRange(of: index)
        let limits =
            range.map { CGFloat($0.lowerBound) / 100...CGFloat($0.upperBound) / 100 }
            ?? position...position
        depthPress = (
            layer, index, point, false,
            WSSDepthTracker(line: line, fraction: position, limits: limits, grab: point)
        )
        document.highlightedDepthChange = .init(layer: layer, index: index)
        surface.update(document)
    }
    private func dragDepthMark(to point: CGPoint) {
        guard let document, var press = depthPress else { return }
        if !press.active {
            guard hypot(point.x - press.start.x, point.y - press.start.y) >= 3 else { return }
            guard document.beginDepthDrag(press.index, layer: press.layer) else {
                depthPress = nil
                return
            }
            press.active = true
            NSCursor.closedHand.set()
        } else if document.depthDrag == nil {
            // Escape or another document action has ended the drag.
            depthPress = nil
            return
        }
        let fraction = press.tracker.move(to: point)
        depthPress = press
        document.dragDepthChange(to: Float(fraction * 100))
        surface.update(document)
    }
    /// Right-click or Control-click: remove the mark under the pointer, or add one
    /// on the path of the selected layer. Never changes the path.
    func depthMenu(at point: CGPoint) -> NSMenu? {
        guard let document, !document.closed, !document.interactionLocked, !isTransforming,
            document.pathDrawing == nil, !document.paintBrushEnabled, !spaceDown,
            case .layer(let id) = document.selection,
            (document.pathLayer(id).map {
                $0.visible && $0.usesActivePath && $0.supportsDepth
            } ?? false)
                || document.particleLineDepthGuide(id) != nil,
            document.musicNotesLayer(id)?.placementMode != .anchoredSingle
        else { return nil }
        let overlay = surface.musicNotesPathOverlay
        let menu = NSMenu()
        menu.autoenablesItems = false
        func attempt(_ action: @escaping () throws -> Void) -> () -> Void {
            { [weak self] in
                do { try action() } catch { NSSound.beep() }
                if let self, let document = self.document { self.surface.update(document) }
            }
        }
        if let mark = overlay.depthMark(at: point) {
            menu.addItem(
                WSSActionMenuItem(
                    String(format: WSSMusicNotesText.text("depthRemoveNumber"), mark + 1),
                    run: attempt { try document.removeDepthChange(mark, layer: id) }))
            return menu
        }
        let positions = overlay.pathPositions(at: point)
        guard !positions.isEmpty else { return nil }
        guard let depth = document.pathDepth(id), depth.enabled else {
            menu.addItem(WSSActionMenuItem(WSSMusicNotesText.text("depthMenuDisabled"), run: nil))
            return menu
        }
        if depth.changes.count >= WSSMusicNotesDepth.maximumChanges {
            menu.addItem(WSSActionMenuItem(WSSMusicNotesText.text("depthLimit"), run: nil))
            return menu
        }
        for position in positions {
            let title = String(
                format: WSSMusicNotesText.text("depthAddHere"),
                position.formatted(.number.precision(.fractionLength(0...1))))
            menu.addItem(
                WSSActionMenuItem(
                    title,
                    run: depth.canInsertChange(at: position)
                        ? attempt { try document.addDepthChange(at: position, layer: id) } : nil))
        }
        return menu
    }
    func transformHelp(at point: CGPoint) -> String? {
        guard let hit = canvasHit(at: point) else { return nil }
        return document?.transformHelp(for: .layer(hit.layer))
    }
    func hover(_ event: NSEvent) {
        let scene = WSSCanvasGeometry.scenePoint(
            surface.convert(event.locationInWindow, from: nil), origin: imageOrigin,
            zoom: currentZoom, height: surface.sceneSize.height)
        let point = surface.convert(event.locationInWindow, from: nil)
        if !spaceDown, document?.pathDrawing != nil {
            penHover(at: point)
            return
        }
        if !spaceDown, let hit = brushFrameHit(at: point) {
            // The brush preview gives way to the handles and the frame.
            surface.maskCursor = nil
            surface.toolTip = WSSSlimePuddleText.text("frameHelp")
            if case .image = hit { NSCursor.openHand.set() } else { NSCursor.crosshair.set() }
            return
        }
        if !spaceDown, depthMarkHit(at: point) != nil {
            surface.maskCursor = nil
            surface.toolTip = WSSMusicNotesText.text("depthMarkHelp")
            NSCursor.openHand.set()
            return
        }
        surface.maskCursor = scene
        if document?.paintBrushEnabled == true {
            surface.toolTip =
                document?.directionCanvas.brushEnabled == true
                ? document?.directionCanvas.canvasHelp
                : EditorText.maskCanvas.text
            if spaceDown { NSCursor.openHand.set() } else { NSCursor.crosshair.set() }
            return
        }
        let help = transformHelp(at: surface.convert(event.locationInWindow, from: nil))
        if surface.toolTip != help { surface.toolTip = help }
        if spaceDown {
            NSCursor.openHand.set()
            return
        }
        switch canvasHit(at: surface.convert(event.locationInWindow, from: nil)) {
        case .image(let id):
            if document?.transformModeLayer == id {
                NSCursor.openHand.set()
            } else {
                NSCursor.arrow.set()
            }
        case .corner, .edge: NSCursor.crosshair.set()
        case .rotation: NSCursor.crosshair.set()
        case .bubblesSource(_, .body): NSCursor.openHand.set()
        case .bubblesSource: NSCursor.crosshair.set()
        case nil: NSCursor.arrow.set()
        }
    }

    init(document: WSSEditorDocument) {
        self.document = document
        surface = WSSStaticCanvasSurface(document: document)
        super.init(frame: .zero)
        surface.resourcesPrepared = { [weak self] in self?.prepareSnapBounds() }
        snappingChanges = document.snapping.changes.sink { [weak self] in
            MainActor.assumeIsolated { self?.prepareSnapBounds() }
        }
        documentView = surface
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        drawsBackground = true
        backgroundColor = .windowBackgroundColor
        document.canvasPreparationTask = { [weak self] in self?.surface.preparationTask }
        document.captureCanvasPresentation = { [weak self] in
            guard let self else { return nil }
            return WSSCanvasPresentation(zoom: zoom, origin: contentView.bounds.origin)
        }
        document.restoreCanvasPresentation = { [weak self] value in
            guard let self else { return }
            pendingPresentation = value
            zoom = value.zoom
            onZoom?(value.zoom)
            resizeCanvas()
            contentView.scroll(to: value.origin)
            reflectScrolledClipView(contentView)
        }
        document.canvasSpaceChanged = { [weak self] in self?.updateSpaceCursor() }
        document.canvasZoomCommand = { [weak self] in self?.performZoom($0) ?? false }
        document.canvasZoomAvailable = { [weak self] in self?.canPerformZoom ?? false }
        document.stopCanvas = { [weak self] in self?.shutdown() }
        document.finishCanvasInteraction = { [weak self] in self?.finishTransform() }
        document.focusCanvas = { [weak self] in
            guard let self else { return }
            window?.makeFirstResponder(self)
        }
        setAccessibilityLabel(EditorText.canvas.text)
    }
    required init?(coder: NSCoder) { fatalError() }
    func update(_ document: WSSEditorDocument, zoom: CGFloat?) {
        if !isTransforming {
            if let pendingPresentation {
                self.zoom = pendingPresentation.zoom
            } else {
                self.zoom = zoom
            }
        }
        surface.update(document)
        if let pending, pending.active, document.canvasTransform?.layer != pending.layer {
            surface.snapOverlay.display = nil
        }
        prepareSnapBounds()
        resizeCanvas()
        if let pendingPresentation {
            contentView.scroll(to: pendingPresentation.origin)
            reflectScrolledClipView(contentView)
            self.pendingPresentation = nil
        }
    }
    override func layout() {
        super.layout()
        resizeCanvas()
    }
    private func resizeCanvas() {
        let size = surface.sceneSize
        let fitContentSize = contentSize
        let z =
            zoom
            ?? WSSCanvasGeometry.fit(
                scene: size,
                viewport: CGSize(
                    width: max(1, fitContentSize.width - 56),
                    height: max(1, fitContentSize.height - 56)))
        let imageSize = CGSize(width: size.width * z, height: size.height * z)
        let frameSize = CGSize(
            width: max(contentSize.width, imageSize.width + 80),
            height: max(contentSize.height, imageSize.height + 80))
        let center = CGPoint(x: contentView.bounds.midX, y: contentView.bounds.midY)
        let logical = CGPoint(
            x: (center.x - imageOrigin.x) / currentZoom, y: (center.y - imageOrigin.y) / currentZoom
        )
        let changed = currentZoom != z
        if changed { cancelMaskStroke() }
        surface.configure(size: frameSize, imageSize: imageSize)
        imageOrigin = CGPoint(
            x: (frameSize.width - imageSize.width) / 2, y: (frameSize.height - imageSize.height) / 2
        )
        currentZoom = z
        if changed, zoom != nil {
            let origin = CGPoint(
                x: logical.x * z + imageOrigin.x - contentSize.width / 2,
                y: logical.y * z + imageOrigin.y - contentSize.height / 2)
            contentView.scroll(
                to: contentView.constrainBoundsRect(CGRect(origin: origin, size: contentSize))
                    .origin)
            reflectScrolledClipView(contentView)
        }
        refreshMaskCursor()
        // Resizing the document can hide legacy scrollers and change the fit viewport.
        // Recalculate on the next layout pass only if this calculation used an older size.
        if zoom == nil, contentSize != fitContentSize { needsLayout = true }
    }
    func shutdown() {
        if surface.ownsMaskSession {
            document?.canvasSpaceDown = false
            document?.canvasSpaceChanged = nil
            document?.canvasPreparationTask = nil
            document?.captureCanvasPresentation = nil
            document?.restoreCanvasPresentation = nil
            document?.canvasZoomCommand = nil
            document?.canvasZoomAvailable = nil
        }
        cancelInputForFocusLoss()
        for observer in focusObservers { NotificationCenter.default.removeObserver(observer) }
        focusObservers.removeAll()
        document = nil
        onZoom = nil
        snappingChanges = nil
        surface.resourcesPrepared = nil
        surface.shutdown()
    }
}

@MainActor final class WSSStaticCanvasSurface: NSView, MTKViewDelegate {
    private let metal: WSSCanvasMetalView
    private let outline = WSSCanvasOutline()
    var interfaceMetrics = WupsyMetrics() {
        didSet {
            outline.metrics = interfaceMetrics
            musicNotesPathOverlay.metrics = interfaceMetrics
            bubblesSourceOverlay.metrics = interfaceMetrics
            bubblesSourceOverlay.needsDisplay = true
            outline.needsDisplay = true
            musicNotesPathOverlay.needsDisplay = true
            message.font =
                interfaceMetrics.scale == .standard
                ? .systemFont(ofSize: NSFont.systemFontSize)
                : .systemFont(ofSize: interfaceMetrics.points(NSFont.systemFontSize))
        }
    }
    let musicNotesPathOverlay = WSSMusicNotesPathOverlay()
    let snapOverlay = WSSCanvasSnapOverlay()
    let bubblesSourceOverlay = WSSBubblesSourceOverlay()
    var resourcesPrepared: (() -> Void)?
    var showsMusicNotesPath: Bool { musicNotesPathOverlay.path != nil }
    private let maskOutline = WSSMaskCanvasOutline()
    private let directionOutline = WSSDirectionCanvasOverlay()
    private var maskOverlay: WSSMaskCanvasOverlay?
    private weak var maskSession: WSSMaskCanvasSession?
    private let maskOwner = UUID()
    private var fogOverlayEnvelope = SIMD2<Float>.zero
    private var maskDisplayVersion: UInt64?
    var ownsMaskSession: Bool { maskSession?.canvasOwner == maskOwner }
    var maskCursor: SIMD2<Float>? {
        get {
            directionOutline.session?.brushEnabled == true
                ? directionOutline.cursor : maskOutline.cursor
        }
        set {
            maskOutline.cursor = newValue
            directionOutline.cursor = newValue
            directionOutline.needsDisplay = true
            maskOutline.needsDisplay = true
        }
    }
    func refreshDirectionOverlay() { directionOutline.needsDisplay = true }
    private(set) var resources: WSSStaticResources?
    private var resourcesModel: WSSSceneDocumentV1?
    private var tracking: NSTrackingArea?
    private var task: Task<Void, Never>?
    var preparationTask: Task<Void, Never>? { task }
    private let preparation = WSSStaticCanvasPreparation()
    private var model: WSSSceneDocumentV1?
    private(set) var stopped = false
    private let message = NSTextField(wrappingLabelWithString: "")
    private var error: String? {
        didSet {
            message.stringValue = error.map { EditorText.canvasNotCurrent.format($0) } ?? ""
            message.isHidden = error == nil
        }
    }
    var showsTransformHandles: Bool { outline.showsHandles && outline.transform != nil }
    var pathGuideTransform: WSSImageTransform? { outline.showsHandles ? nil : outline.transform }
    let sceneSize: CGSize
    override var isFlipped: Bool { true }
    init(document: WSSEditorDocument) {
        sceneSize = CGSize(
            width: document.project.scene.width, height: document.project.scene.height)
        metal = WSSCanvasMetalView(frame: .zero, device: document.project.resources.device)
        super.init(frame: .zero)
        metal.colorPixelFormat = .bgra8Unorm
        metal.isPaused = true
        metal.enableSetNeedsDisplay = true
        metal.autoResizeDrawable = false
        metal.delegate = self
        addSubview(metal)
        outline.wantsLayer = true
        outline.setAccessibilityIdentifier("wss.transform-outline")
        outline.sceneSize = sceneSize
        addSubview(outline)
        bubblesSourceOverlay.sceneHeight = sceneSize.height
        bubblesSourceOverlay.setAccessibilityIdentifier("wss.bubbles.sourceOutline")
        addSubview(bubblesSourceOverlay)
        maskSession = document.maskCanvas
        do {
            maskOverlay = try WSSMaskCanvasOverlay(device: document.project.resources.device)
        } catch { document.maskCanvas.overlayFailed() }
        maskOutline.session = maskSession
        maskOutline.sceneSize = sceneSize
        addSubview(maskOutline)
        directionOutline.session = document.directionCanvas
        directionOutline.sceneSize = sceneSize
        addSubview(directionOutline)
        musicNotesPathOverlay.sceneHeight = sceneSize.height
        musicNotesPathOverlay.setAccessibilityIdentifier("wss.musicNotes.pathOutline")
        addSubview(musicNotesPathOverlay)
        snapOverlay.sceneSize = sceneSize
        snapOverlay.setAccessibilityElement(false)
        addSubview(snapOverlay)
        document.directionCanvas.canvasOwner = maskOwner
        document.directionCanvas.onChange = { [weak self] in
            guard let self, !stopped else { return }
            if directionOutline.session?.brushEnabled != true { directionOutline.cursor = nil }
            let enabled = directionOutline.session?.overlayVisible == true
            if maskOutline.isHidden != enabled {
                maskOutline.isHidden = enabled
                metal.setNeedsDisplay(metal.bounds)
            }
            directionOutline.needsDisplay = true
        }
        document.maskCanvas.canvasOwner = maskOwner
        document.maskCanvas.onChange = { [weak self, weak document] in
            guard let self, !stopped else { return }
            // The frame of an empty puddle area follows brush and mask content.
            if let document, !document.closed { updateFrame(document) }
            if maskDisplayVersion != maskSession?.displayVersion {
                maskDisplayVersion = maskSession?.displayVersion
                maskOverlay?.invalidate(region: maskSession?.dirtyRegion)
                metal.setNeedsDisplay(metal.bounds)
            }
            if maskSession?.brushEnabled != true && directionOutline.session?.brushEnabled != true {
                if maskOutline.cursor != nil, window?.isKeyWindow == true,
                    !(window?.firstResponder is NSTextView)
                {
                    NSCursor.arrow.set()
                }
                maskOutline.cursor = nil
            }
            maskOutline.needsDisplay = true
        }
        message.isHidden = true
        message.drawsBackground = true
        message.backgroundColor = .windowBackgroundColor
        message.setAccessibilityLabel(EditorText.canvasStatus.text)
        addSubview(message)
        update(document)
    }
    required init?(coder: NSCoder) { fatalError() }
    func updateMusicNotesPath(_ document: WSSEditorDocument) {
        var layer: (any WSSPathLayer)?
        if case .layer(let id) = document.selection,
            let selected = document.pathLayer(id), selected.visible
        {
            layer = selected
        }
        let selected = document.selection?.layer
        let line = selected.flatMap { document.particleLineDepthGuide($0) }
        let activePath = layer?.usesActivePath == true ? layer?.path : line?.path
        let editing =
            layer != nil && activePath != nil
            && document.musicNotesPathEditLayer == document.selection?.layer
        let draft = editing ? document.musicNotesPathGesture?.draft : nil
        musicNotesPathOverlay.isEditing = editing
        musicNotesPathOverlay.usesStraightSource = line != nil
        musicNotesPathOverlay.path = draft ?? activePath
        musicNotesPathOverlay.region = layer?.region ?? line?.region
        musicNotesPathOverlay.selected = editing ? document.musicNotesPathAnchor : nil
        let depth = activePath == nil ? nil : selected.flatMap { document.pathDepthGuide($0) }
        musicNotesPathOverlay.depthMarks = depth?.marks ?? []
        musicNotesPathOverlay.depthSides = depth?.sides ?? []
        let focus = document.highlightedDepthChange
        musicNotesPathOverlay.highlightedMark = focus?.layer == selected ? focus?.index : nil
        let drawing = document.pathDrawing
        musicNotesPathOverlay.drawing = drawing?.layer == selected ? drawing : nil
        if drawing == nil { musicNotesPathOverlay.penCursor = nil }
        // The old depth marks mean nothing on a new path.
        if drawing?.phase == .new {
            musicNotesPathOverlay.depthMarks = []
            musicNotesPathOverlay.depthSides = []
        }
        musicNotesPathOverlay.needsDisplay = true
    }

    private func updateFrame(_ document: WSSEditorDocument) {
        let scene = document.workingScene
        let modeLayer =
            document.musicNotesPathEditLayer ?? document.transformModeLayer
            ?? document.brushFrameLayer
        let selected = document.selectedLayer
        let hasOutline =
            modeLayer != nil && modeLayer == document.selection?.layer
            && scene.layers.indices.contains(selected)
        outline.transform = hasOutline ? scene.layers[selected].canvasTransform : nil
        outline.showsHandles =
            document.musicNotesPathEditLayer == nil
            && (!hasOutline || !scene.layers[selected].isFreeMusicSymbol)
        outline.allowsRotation = !hasOutline || scene.layers[selected].allowsCanvasRotation
        outline.allowsEdgeScaling = hasOutline && scene.layers[selected].allowsCanvasEdgeScaling
        outline.dashed = hasOutline && scene.layers[selected].isSpawnRectangle
        outline.needsDisplay = true
        bubblesSourceOverlay.configuration = document.editedBubblesSource?.configuration
        if let source = document.editedSourceHandles, document.particlesLayer(source.layer) != nil {
            bubblesSourceOverlay.shape = source.shape
        }
        bubblesSourceOverlay.needsDisplay = true
    }

    func update(_ document: WSSEditorDocument) {
        updateMusicNotesPath(document)
        let envelope = document.maskCanvas.fogOverlayEnvelope
        if fogOverlayEnvelope != envelope {
            fogOverlayEnvelope = envelope
            metal.setNeedsDisplay(metal.bounds)
        }
        updateFrame(document)
        let candidate = document.canvasModel
        guard model != candidate, !stopped else { return }
        model = candidate
        // Finish the first decode once; fold any transform-only updates into it.
        if resources == nil, task != nil { return }
        task?.cancel()
        if let resources, let resourcesModel,
            let reused = try? resources.updatingTransforms(
                from: resourcesModel, to: candidate, staticCanvas: true)
        {
            self.resources = reused
            self.resourcesModel = candidate
            error = nil
            metal.setNeedsDisplay(metal.bounds)
            // A stretched puddle surface is replaced by the exact one.
            if reused.puddlesAreExact { return }
        }
        let handle = document.project.handle
        let catalog = document.state.resourceCatalog
        let sessionAssets = document.state.sessionAssets
        let previous = resourcesModel.flatMap { model in resources.map { (model, $0) } }
        task = Task { [weak self, preparation] in
            do {
                var ready: WSSStaticResources?
                if let (model, resources) = previous,
                    let texts = try await WSSTextPreparation.ahead(
                        candidate, device: resources.device)
                {
                    ready = try withExtendedLifetime(texts) {
                        try resources.updatingTransforms(
                            from: model, to: candidate, staticCanvas: true)
                    }
                    if ready?.puddlesAreExact == false { ready = nil }
                }
                let value: WSSStaticResources
                if let ready {
                    value = ready
                } else {
                    value = try await preparation.prepare(
                        candidate, handle: handle, catalog: catalog, sessionAssets: sessionAssets)
                }
                guard let self, !Task.isCancelled, !stopped else { return }
                task = nil
                if model == candidate {
                    resources = value
                    resourcesModel = candidate
                } else if let latest = model,
                    let reused = try value.updatingTransforms(
                        from: candidate, to: latest, staticCanvas: true)
                {
                    resources = reused
                    resourcesModel = latest
                } else {
                    model = nil
                    update(document)
                    return
                }
                error = nil
                metal.setNeedsDisplay(metal.bounds)
                resourcesPrepared?()
            } catch {
                guard let self, !Task.isCancelled, !stopped else { return }
                task = nil
                if model != candidate {
                    model = nil
                    update(document)
                    return
                }
                self.error = EditorErrorPresentation.message(error)
                needsDisplay = true
            }
        }
    }
    func configure(size: CGSize, imageSize: CGSize) {
        if frame.size != size { setFrameSize(size) }
        let rect = CGRect(
            x: (size.width - imageSize.width) / 2, y: (size.height - imageSize.height) / 2,
            width: imageSize.width, height: imageSize.height)
        musicNotesPathOverlay.frame = CGRect(origin: .zero, size: size)
        musicNotesPathOverlay.imageOrigin = rect.origin
        musicNotesPathOverlay.zoom = rect.width / sceneSize.width
        musicNotesPathOverlay.needsDisplay = true
        directionOutline.frame = CGRect(origin: .zero, size: size)
        directionOutline.imageOrigin = rect.origin
        directionOutline.zoom = rect.width / sceneSize.width
        directionOutline.needsDisplay = true
        maskOutline.frame = CGRect(origin: .zero, size: size)
        maskOutline.imageOrigin = rect.origin
        maskOutline.zoom = rect.width / sceneSize.width
        snapOverlay.frame = CGRect(origin: .zero, size: size)
        snapOverlay.imageOrigin = rect.origin
        snapOverlay.zoom = rect.width / sceneSize.width
        bubblesSourceOverlay.frame = CGRect(origin: .zero, size: size)
        bubblesSourceOverlay.imageOrigin = rect.origin
        bubblesSourceOverlay.zoom = rect.width / sceneSize.width
        bubblesSourceOverlay.needsDisplay = true
        outline.frame = CGRect(origin: .zero, size: size)
        outline.imageOrigin = rect.origin
        outline.zoom = rect.width / sceneSize.width
        guard metal.frame != rect else { return }
        metal.frame = rect
        message.frame = CGRect(
            x: rect.minX + 12, y: rect.minY + 12, width: max(100, min(400, rect.width - 24)),
            height: 80)
        updateRaster()
    }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control), let menu = menu(for: event) {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
            return
        }
        (enclosingScrollView as? WSSCanvasScrollView)?.beginInteraction(event)
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        (enclosingScrollView as? WSSCanvasScrollView)?.depthMenu(
            at: convert(event.locationInWindow, from: nil))
    }
    override func magnify(with event: NSEvent) {
        (enclosingScrollView as? WSSCanvasScrollView)?.magnify(with: event)
    }
    override func mouseDragged(with event: NSEvent) {
        (enclosingScrollView as? WSSCanvasScrollView)?.dragInteraction(event)
    }
    override func mouseUp(with event: NSEvent) {
        (enclosingScrollView as? WSSCanvasScrollView)?.endInteraction(event)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self)
        addTrackingArea(area)
        tracking = area
    }
    override func mouseExited(with event: NSEvent) {
        musicNotesPathOverlay.penCursor = nil
        musicNotesPathOverlay.needsDisplay = true
        maskCursor = nil
        toolTip = nil
        NSCursor.arrow.set()
    }
    override func mouseMoved(with event: NSEvent) {
        (enclosingScrollView as? WSSCanvasScrollView)?.hover(event)
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateRaster()
    }
    private func updateRaster() {
        let scale = window?.backingScaleFactor ?? 1
        let width = max(1, metal.bounds.width * scale)
        let height = max(1, metal.bounds.height * scale)
        let limit = min(1, 2560 / max(width, height))
        metal.drawableSize = CGSize(width: width * limit, height: height * limit)
        metal.setNeedsDisplay(metal.bounds)
        outline.needsDisplay = true
    }
    func draw(in view: MTKView) {
        guard !stopped, let resources, let descriptor = view.currentRenderPassDescriptor,
            let drawable = view.currentDrawable, let command = resources.queue.makeCommandBuffer()
        else { return }
        do {
            let color = resources.scene.background
            descriptor.colorAttachments[0].loadAction = .clear
            descriptor.colorAttachments[0].storeAction = .store
            descriptor.colorAttachments[0].clearColor = MTLClearColorMake(
                Double(color.x), Double(color.y), Double(color.z), 1)
            try resources.encode(
                command: command, descriptor: descriptor, size: view.drawableSize,
                time: 0, projection: .fullCanvas)
            if let maskSession, maskSession.overlayAvailable,
                directionOutline.session?.brushEnabled != true
            {
                try maskOverlay?.encode(
                    session: maskSession, scene: sceneSize, command: command, descriptor: descriptor
                )
            }
            command.addCompletedHandler { [resources] _ in _ = resources }
            command.present(drawable)
            command.commit()
        } catch {
            maskSession?.overlayFailed()
            self.error = EditorErrorPresentation.message(error)
            needsDisplay = true
        }
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func shutdown() {
        guard !stopped else { return }
        stopped = true
        task?.cancel()
        task = nil
        resources = nil
        resourcesModel = nil
        if let tracking { removeTrackingArea(tracking) }
        tracking = nil
        if ownsMaskSession {
            maskSession?.cancelStroke()
            maskSession?.canvasOwner = nil
            maskSession?.onChange = nil
        }
        if directionOutline.session?.canvasOwner == maskOwner {
            directionOutline.session?.cancelStroke()
            directionOutline.session?.canvasOwner = nil
            directionOutline.session?.onChange = nil
        }
        directionOutline.session = nil
        maskOutline.session = nil
        maskOverlay = nil
        metal.delegate = nil
        metal.releaseDrawables()
    }
}
@MainActor private final class WSSCanvasOutline: NSView {
    var metrics = WupsyMetrics()
    var showsHandles = true
    var allowsRotation = true
    var allowsEdgeScaling = false
    var dashed = false
    var sceneSize = CGSize.zero
    var imageOrigin = CGPoint.zero
    var zoom: CGFloat = 1
    var transform: WSSImageTransform?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let transform, sceneSize.width > 0 else { return }
        let path = NSBezierPath()
        let corners: [SIMD2<Float>] = [
            SIMD2(-0.5, -0.5), SIMD2(0.5, -0.5), SIMD2(0.5, 0.5), SIMD2(-0.5, 0.5),
        ]
        for (i, corner) in corners.enumerated() {
            let p = WSSCanvasGeometry.viewportPoint(
                transform.point(corner), origin: imageOrigin, zoom: zoom,
                height: sceneSize.height)
            if i == 0 { path.move(to: p) } else { path.line(to: p) }
        }
        path.close()
        let stroke =
            showsHandles ? NSColor.controlAccentColor : NSColor.systemBlue.withAlphaComponent(0.65)
        stroke.setStroke()
        path.lineWidth = showsHandles ? 1.5 : 1
        if dashed { path.setLineDash([6, 4], count: 2, phase: 0) }
        path.stroke()
        guard showsHandles else { return }
        let handles = WSSCanvasInteractionGeometry.handles(
            transform: transform, origin: imageOrigin, zoom: zoom, height: sceneSize.height,
            allowsRotation: allowsRotation, allowsEdgeScaling: allowsEdgeScaling)
        let rotation = WSSCanvasInteractionGeometry.rotationHandle(
            allowsRotation: allowsRotation, allowsEdgeScaling: allowsEdgeScaling)
        if let rotation {
            let stem = NSBezierPath()
            stem.move(
                to: CGPoint(
                    x: (handles[2].x + handles[3].x) / 2, y: (handles[2].y + handles[3].y) / 2))
            stem.line(to: handles[rotation])
            stem.stroke()
        }
        let radius = metrics.target(4)
        for (index, point) in handles.enumerated() {
            let rect = CGRect(
                x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
            let handle =
                index == rotation ? NSBezierPath(ovalIn: rect) : NSBezierPath(rect: rect)
            NSColor.windowBackgroundColor.setFill()
            handle.fill()
            NSColor.controlAccentColor.setStroke()
            handle.stroke()
        }
    }
}

@MainActor private final class WSSCanvasMetalView: MTKView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
