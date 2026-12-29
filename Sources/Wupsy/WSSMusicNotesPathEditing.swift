import AppKit
import Foundation
import simd

extension WSSMusicNotesPath {
    enum EditorTemplate: String, CaseIterable {
        case straightPath, ellipsePath, openArc

        /// `size` is the movement rectangle, where the shape depends on it.
        func makePath(
            direction: Direction, in size: SIMD2<Double> = SIMD2(repeating: 1)
        ) -> WSSMusicNotesPath {
            switch self {
            case .straightPath:
                return .init(
                    enabled: true, closed: false, direction: direction,
                    anchors: [
                        .init(
                            position: .init(0.15, 0.5), incoming: .init(0.15, 0.5),
                            outgoing: .init(0.38, 0.5)),
                        .init(
                            position: .init(0.85, 0.5), incoming: .init(0.62, 0.5),
                            outgoing: .init(0.85, 0.5)),
                    ])
            case .ellipsePath:
                return .init(
                    enabled: true, closed: true, direction: direction,
                    anchors: Self.quarters(radii: SIMD2(0.35, 0.32)))
            case .openArc:
                // Three quarters of a circle in the rectangle as it is now:
                // from the right over the top and the left to the bottom.
                let radius = 0.4 * min(size.x, size.y)
                var anchors = Self.quarters(radii: SIMD2(radius, radius) / size)
                anchors[0].incoming = anchors[0].position
                anchors[3].outgoing = anchors[3].position
                return .init(enabled: true, closed: false, direction: direction, anchors: anchors)
            }
        }

        /// Four anchors around the center, one per quarter turn.
        private static func quarters(radii: SIMD2<Double>) -> [Anchor] {
            let k = 4 * (sqrt(2.0) - 1) / 3
            let directions: [SIMD2<Double>] = [
                .init(1, 0), .init(0, 1), .init(-1, 0), .init(0, -1),
            ]
            return directions.map { radial in
                let point = SIMD2<Double>(repeating: 0.5) + radial * radii
                let tangent = SIMD2(-radial.y, radial.x) * radii * k
                return .init(
                    position: point, incoming: point - tangent, outgoing: point + tangent)
            }
        }
    }

    static var editorDefault: Self { EditorTemplate.straightPath.makePath(direction: .forward) }

    var segmentCount: Int { closed ? anchors.count : anchors.count - 1 }
    var canRemoveAnchor: Bool { anchors.count > Self.minimumAnchors }

    struct EditorSegment {
        let start, outgoing, incoming, end: SIMD2<Double>

        func split(at t: Double) -> (Self, Self) {
            func mix(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> SIMD2<Double> { a + (b - a) * t }
            let a = mix(start, outgoing)
            let b = mix(outgoing, incoming)
            let c = mix(incoming, end)
            let d = mix(a, b)
            let e = mix(b, c)
            let point = mix(d, e)
            return (
                Self(start: start, outgoing: a, incoming: d, end: point),
                Self(start: point, outgoing: e, incoming: c, end: end)
            )
        }

        func point(at t: Double) -> SIMD2<Double> {
            let u = 1 - t
            return start * (u * u * u) + outgoing * (3 * u * u * t)
                + incoming * (3 * u * t * t) + end * (t * t * t)
        }
    }

    func editorSegment(_ index: Int) -> EditorSegment {
        let a = anchors[index]
        let b = anchors[(index + 1) % anchors.count]
        return .init(start: a.position, outgoing: a.outgoing, incoming: b.incoming, end: b.position)
    }

    @discardableResult
    mutating func insertAnchor(in segment: Int, at fraction: Double) throws -> Int {
        guard anchors.count < Self.maximumAnchors, (0..<segmentCount).contains(segment),
            fraction > 0, fraction < 1
        else { throw WSSSceneError.invalid("musicNotes path anchor insertion") }
        let (first, second) = editorSegment(segment).split(at: fraction)
        anchors[segment].outgoing = first.outgoing
        anchors[(segment + 1) % anchors.count].incoming = second.incoming
        anchors.insert(
            .init(position: first.end, incoming: first.incoming, outgoing: second.outgoing),
            at: segment + 1)
        return segment + 1
    }

    mutating func setClosed(_ value: Bool, in region: WSSSceneDocumentV1.Region) throws {
        guard value != closed else { return }
        var candidate = self
        candidate.closed = value
        _ = try candidate.prepare(in: region)
        self = candidate
    }

    enum Handle: Equatable {
        case anchor(Int)
        case incoming(Int)
        case outgoing(Int)

        var index: Int {
            switch self {
            case .anchor(let index), .incoming(let index), .outgoing(let index): return index
            }
        }
    }

    func moving(_ handle: Handle, by delta: SIMD2<Double>) -> Self {
        guard delta.x.isFinite, delta.y.isFinite, anchors.indices.contains(handle.index) else {
            return self
        }
        var result = self
        let index = handle.index
        let original = anchors[index]
        switch handle {
        case .anchor:
            let position = Self.clamp(original.position + delta)
            let displacement = position - original.position
            result.anchors[index] = .init(
                position: position, incoming: Self.clamp(original.incoming + displacement),
                outgoing: Self.clamp(original.outgoing + displacement))
        case .incoming:
            result.anchors[index].incoming = Self.clamp(original.incoming + delta)
        case .outgoing:
            result.anchors[index].outgoing = Self.clamp(original.outgoing + delta)
        }
        guard result.anchors != anchors else { return self }
        // Each draft gets its own preparation so background validation cannot
        // hold the cache lock for the currently displayed curve.
        return Self(enabled: enabled, closed: closed, direction: direction, anchors: result.anchors)
    }

    mutating func smoothAnchor(at index: Int, in region: WSSSceneDocumentV1.Region) {
        guard anchors.count >= Self.minimumAnchors, anchors.indices.contains(index),
            !closed || anchors.count > 2
        else { return }
        let scale = SIMD2(Double(region.width), Double(region.height))
        guard scale.x.isFinite, scale.y.isFinite, scale.x > 0, scale.y > 0 else { return }

        let original = anchors[index]
        let previous = anchors[(index + anchors.count - 1) % anchors.count]
        let next = anchors[(index + 1) % anchors.count]
        let incoming = closed || index > 0 ? (original.position - previous.position) * scale : .zero
        let outgoing =
            closed || index < anchors.count - 1
            ? (next.position - original.position) * scale : .zero
        let incomingLength = simd_length(incoming)
        let outgoingLength = simd_length(outgoing)
        let hasIncoming = closed || index > 0
        let hasOutgoing = closed || index < anchors.count - 1
        guard !hasIncoming || incomingLength >= Self.minimumAnchorDistance,
            !hasOutgoing || outgoingLength >= Self.minimumAnchorDistance
        else { return }

        let direction =
            (hasIncoming ? incoming / incomingLength : .zero)
            + (hasOutgoing ? outgoing / outgoingLength : .zero)
        let magnitude = simd_length(direction)
        // Near a reversal the bisector is unstable.
        guard magnitude >= 0.1 else { return }
        let axis = direction / magnitude / scale

        func alignedGrip(_ grip: SIMD2<Double>, along ray: SIMD2<Double>, chord: Double)
            -> SIMD2<Double>?
        {
            let existing = simd_length((grip - original.position) * scale)
            var length = existing > 1e-8 ? min(existing, chord / 3) : chord / 3
            for dimension in 0..<2 {
                if ray[dimension] > 0 {
                    length = min(length, (1 - original.position[dimension]) / ray[dimension])
                } else if ray[dimension] < 0 {
                    length = min(length, -original.position[dimension] / ray[dimension])
                }
            }
            guard length > 1e-8 else { return nil }
            // Clamp only residual rounding at the boundary after clipping the ray.
            let result = Self.clamp(original.position + ray * length)
            return simd_distance(result, grip) < 1e-12 ? grip : result
        }

        var smoothed = original
        if hasIncoming {
            guard let grip = alignedGrip(original.incoming, along: -axis, chord: incomingLength)
            else { return }
            smoothed.incoming = grip
        }
        if hasOutgoing {
            guard let grip = alignedGrip(original.outgoing, along: axis, chord: outgoingLength)
            else { return }
            smoothed.outgoing = grip
        }
        anchors[index] = smoothed
    }

    private static func clamp(_ point: SIMD2<Double>) -> SIMD2<Double> {
        simd_clamp(point, .zero, SIMD2(repeating: 1))
    }
}

extension WSSMusicNotesLayer {
    var hasShortOpenPathFade: Bool {
        guard let path, path.enabled, !path.closed, notes.speed > 0,
            let table = try? path.prepare(in: region)
        else { return false }
        let seconds = table.length / Double(notes.speed) * 0.2
        return seconds < 2 / Double(WSSPreviewRenderPolicy.editor.fps)
    }
}

struct WSSMusicNotesPathGesture {
    let id = UUID()
    let layer: WSSLayerID
    let original: WSSSceneDocumentV1
    let start: WSSMusicNotesPath
    let region: WSSSceneDocumentV1.Region
    let handle: WSSMusicNotesPath.Handle
    var draft: WSSMusicNotesPath
    var lastChecked: WSSMusicNotesPath
}

/// The reason a released anchor or grip was refused, shown above the canvas while the
/// path still has the shape it had then and the layer is still being edited. For a
/// released movement frame `frame` holds the layer as it was then: the notice stays
/// while the layer is unchanged and its frame is shown.
struct WSSPathGestureNotice: Equatable {
    let layer: WSSLayerID
    let path: WSSMusicNotesPath?
    let message: String
    var frame: WSSSceneDocumentV1.Layer.Content? = nil
}

extension WSSEditorDocument {
    /// The error the path or the scene gives for a draft, nil if both accept it.
    func pathDraftError(_ path: WSSMusicNotesPath, layer id: WSSLayerID) -> Error? {
        guard var layer = pathLayer(id),
            let index = identity.layers.firstIndex(where: { $0.id == id })
        else { return nil }
        if state.workingModel.layers[index].pathLink != nil {
            // The whole group answers, also for a shape no path can take.
            layer.path = path
            do {
                _ = try linkedPathModel(at: index, content: layer.content, context: .gesture)
            } catch { return error }
            return nil
        }
        do { _ = try path.prepare(in: layer.region) } catch { return error }
        guard layer.validatesDraftsInScene else { return nil }
        layer.path = path
        var model = state.workingModel
        model.layers[index].content = layer.content
        do { _ = try model.scene() } catch { return error }
        return nil
    }

    /// The notice while it still applies: same layer being edited, path as it was.
    var visiblePathGestureNotice: WSSPathGestureNotice? {
        guard let notice = pathGestureNotice else { return nil }
        if notice.frame != nil {
            guard canvasTransform == nil, frameNoticeApplies(notice) else { return nil }
            return notice
        }
        guard musicNotesPathGesture == nil,
            notice.layer == musicNotesPathEditLayer, pathLayer(notice.layer)?.path == notice.path
        else { return nil }
        return notice
    }

    /// A frame notice holds while its frame is shown and the layer is as it was.
    private func frameNoticeApplies(_ notice: WSSPathGestureNotice) -> Bool {
        guard musicNotesPathEditLayer == nil, transformModeLayer == notice.layer,
            let index = identity.layers.firstIndex(where: { $0.id == notice.layer })
        else { return false }
        return state.workingModel.layers[index].content == notice.frame
    }

    /// The notice for a released gesture whose end position `error` refused: the
    /// outcome, what the model holds now (`adopted`: valid steps of the gesture were
    /// taken over), the reason with its advice, the path group where there is one, and
    /// the technical details last.
    func pathGestureNoticeMessage(
        for error: Error, layer id: WSSLayerID, adopted: Bool, language: String? = nil,
        context: WSSPathRejection.Context = .gesture
    ) -> String {
        let language = language.map {
            Localization.bundle.path(forResource: $0, ofType: "lproj") == nil ? "en" : $0
        }
        func text(_ key: String) -> String {
            if let language { return Localization.string(key: key, language: language) }
            return Localization.string(key: key)
        }
        func format(_ key: String, _ argument: String) -> String {
            String(
                format: text(key), locale: language.map(Locale.init(identifier:)) ?? .current,
                argument)
        }
        // A path preparation reason in the gesture's own wording, named for this layer.
        func parts(_ error: Error) -> (explanation: String, detail: String?) {
            if case WSSSceneError.invalid(let detail) = error,
                let reason = WSSPathRejection.reason(ofDetail: detail)
            {
                let named = pathLayer(id)?.pathErrorDetail(detail) ?? detail
                let rejection = WSSPathRejection(reason: reason, context: context, detail: named)
                return (rejection.localized(language: language), named)
            }
            if context == .frame, error as? WSSDocumentError == WSSCanvasGesture.crossingZero {
                return (text("editor.path.frame.flip"), nil)
            }
            return EditorErrorPresentation.parts(error, language: language)
        }
        var reason: (explanation: String, detail: String?)
        var group: [String] = []
        if let refusal = error as? WSSPathGroupRefusal {
            reason = parts(refusal.rejection.underlying)
            switch refusal.rejection.cause {
            case .effect:
                group.append(format("editor.path.gesture.member", refusal.names.first ?? ""))
            case .scene:
                group.append(text("editor.path.gesture.scene"))
            case .closedWithSlime:
                reason = (
                    format(
                        "editor.path.group.closedWithSlime",
                        refusal.names.joined(separator: ", ")), nil
                )
            case .geometry, .missingPath:
                break
            }
            group.append(text("editor.path.group.shared"))
        } else {
            reason = parts(error)
        }
        let outcome =
            text("editor.path.gesture.refused") + " "
            + text(
                adopted
                    ? "editor.path.gesture.partial"
                    : pathLayer(id) == nil
                        ? "editor.text.gestureUnchanged" : "editor.path.gesture.unchanged")
        let message = outcome + "\n" + ([reason.explanation] + group).joined(separator: " ")
        guard let detail = reason.detail else { return message }
        return EditorText.errorWithDetail.format(message, detail, language: language)
    }

    /// After a gesture: the reason if the released shape was refused, else no notice.
    /// Called once the gesture's last valid draft is installed, so the model tells
    /// whether anything of the gesture was taken over.
    private func updatePathGestureNotice(_ gesture: WSSMusicNotesPathGesture) {
        if let error = pathDraftError(gesture.draft, layer: gesture.layer) {
            let message = pathGestureNoticeMessage(
                for: error, layer: gesture.layer,
                adopted: gesture.original != state.workingModel)
            pathGestureNotice = .init(
                layer: gesture.layer, path: pathLayer(gesture.layer)?.path, message: message)
            NSAccessibility.post(
                element: NSApp as Any, notification: .announcementRequested,
                userInfo: [.announcement: message])
        } else if gesture.original != state.workingModel {
            pathGestureNotice = nil
        }
    }

    func changeMusicNotesPath(
        _ id: WSSLayerID, name: String, change: (inout WSSMusicNotesPath?) throws -> Void
    ) throws {
        guard permitsStructureEditing, finishEditing(),
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            var layer = pathLayer(id)
        else { return }
        try layer.changePath(change)
        var model = state.workingModel
        model.layers[index].content = layer.content
        // A linked path changes its whole group, or nothing.
        if let linked = try linkedPathModel(at: index, content: layer.content, context: .change) {
            model = linked
        }
        do { try mutate(model, name: name) } catch {
            throw WSSPathRejection.wrapping(error, in: .change)
        }
    }

    func setMusicNotesPathEnabled(_ enabled: Bool, layer id: WSSLayerID) throws {
        try changeMusicNotesPath(id, name: WSSMusicNotesText.text("motionMode")) {
            if enabled && $0 == nil { $0 = .editorDefault }
            $0?.enabled = enabled
        }
    }

    func applyMusicNotesPathTemplate(
        _ template: WSSMusicNotesPath.EditorTemplate, layer id: WSSLayerID
    ) throws {
        guard let region = pathLayer(id)?.region else { return }
        try changeMusicNotesPath(id, name: WSSMusicNotesText.text(template.rawValue)) {
            $0 = template.makePath(
                direction: $0?.direction ?? .forward,
                in: SIMD2(Double(region.width), Double(region.height)))
        }
        if musicNotesPathEditLayer == id { musicNotesPathAnchor = nil }
    }

    func beginMusicNotesPathEditing(_ id: WSSLayerID) {
        guard permitsStructureEditing, finishEditing(), selection == .layer(id),
            let layer = pathLayer(id), layer.visible, layer.usesActivePath
        else { return }
        cancelPathDrawing()
        directionCanvas.setEnabled(false)
        maskCanvas.setBrush(false)
        transformModeLayer = nil
        musicNotesPathAnchor = nil
        musicNotesPathEditLayer = id
    }

    func leaveMusicNotesPathEditing(restoreTransform: Bool) {
        finishMusicNotesPathGesture()
        pathGestureNotice = nil
        guard let id = musicNotesPathEditLayer else { return }
        musicNotesPathEditLayer = nil
        musicNotesPathAnchor = nil
        if restoreTransform, selection == .layer(id), canTransform(id) { transformModeLayer = id }
    }

    func reconcileMusicNotesPathEditing() {
        if let notice = pathGestureNotice,
            notice.frame != nil
                ? !frameNoticeApplies(notice)
                : notice.layer != musicNotesPathEditLayer
                    || pathLayer(notice.layer)?.path != notice.path
        {
            pathGestureNotice = nil
        }
        guard let id = musicNotesPathEditLayer else { return }
        if selection != .layer(id) || pathLayer(id)?.visible != true
            || pathLayer(id)?.usesActivePath != true
        {
            leaveMusicNotesPathEditing(restoreTransform: true)
        } else if let selected = musicNotesPathAnchor,
            pathLayer(id)?.path?.anchors.indices.contains(selected) != true
        {
            musicNotesPathAnchor = nil
        }
    }

    @discardableResult
    func beginMusicNotesPathGesture(_ handle: WSSMusicNotesPath.Handle) -> Bool {
        guard let id = musicNotesPathEditLayer, permitsStructureEditing,
            let layer = pathLayer(id), let path = layer.path,
            path.anchors.indices.contains(handle.index)
        else { return false }
        finishMusicNotesPathGesture()
        musicNotesPathAnchor = handle.index
        musicNotesPathGesture = .init(
            layer: id, original: state.workingModel, start: path, region: layer.region,
            handle: handle, draft: path, lastChecked: path)
        return true
    }

    func dragMusicNotesPath(by delta: SIMD2<Double>) {
        guard var gesture = musicNotesPathGesture, permitsStructureEditing else { return }
        gesture.draft = gesture.start.moving(gesture.handle, by: delta)
        musicNotesPathGesture = gesture
        guard musicNotesPathPreviewTask == nil, gesture.draft != gesture.lastChecked else { return }
        let token = gesture.id
        musicNotesPathPreviewTask = Task { [weak self] in
            defer {
                if self?.musicNotesPathGesture?.id == token {
                    self?.musicNotesPathPreviewTask = nil
                }
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                guard !Task.isCancelled, let self,
                    var next = musicNotesPathGesture, next.id == token,
                    next.draft != next.lastChecked
                else { return }
                let candidate = next.draft
                let region = next.region
                next.lastChecked = candidate
                musicNotesPathGesture = next
                let valid = await Task.detached(priority: .userInitiated) {
                    (try? candidate.prepare(in: region)) != nil
                }.value
                guard !Task.isCancelled, musicNotesPathGesture?.id == token else { return }
                if valid { installMusicNotesPathDraft(candidate, layer: next.layer) }
            }
        }
    }

    private func installMusicNotesPathDraft(_ path: WSSMusicNotesPath, layer id: WSSLayerID) {
        guard permitsStructureEditing, musicNotesPathEditLayer == id,
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            var layer = pathLayer(id), layer.path != path
        else { return }
        layer.path = path
        var model = state.workingModel
        model.layers[index].content = layer.content
        if model.layers[index].pathLink != nil {
            // The whole group follows each valid draft; a refused one keeps the last.
            guard
                let linked = try? linkedPathModel(
                    at: index, content: layer.content, context: .gesture)
            else { return }
            model = linked
        } else if layer.validatesDraftsInScene, (try? model.scene()) == nil {
            // A curve beyond a limit keeps the last valid one.
            return
        }
        installMutation(model, ids: nil, selected: nil)
    }

    @discardableResult
    func finishMusicNotesPathGesture(cancel: Bool = false) -> Bool {
        guard let gesture = musicNotesPathGesture else { return false }
        musicNotesPathPreviewTask?.cancel()
        musicNotesPathPreviewTask = nil
        musicNotesPathGesture = nil
        if cancel {
            if gesture.original != state.workingModel {
                installMutation(gesture.original, ids: nil, selected: nil)
            }
        } else {
            if (try? gesture.draft.prepare(in: gesture.region)) != nil {
                installMusicNotesPathDraft(gesture.draft, layer: gesture.layer)
            }
            // The released curve was refused: the path keeps its last valid shape.
            updatePathGestureNotice(gesture)
            if gesture.original != state.workingModel {
                registerModelUndo(gesture.original, name: WSSMusicNotesText.text("editPath"))
            }
        }
        return true
    }

    func insertMusicNotesPathAnchor(segment: Int, fraction: Double) throws {
        guard let id = musicNotesPathEditLayer else { return }
        var inserted: Int?
        try changeMusicNotesPath(id, name: WSSMusicNotesText.text("insertAnchor")) {
            inserted = try $0?.insertAnchor(in: segment, at: fraction)
        }
        if let inserted { musicNotesPathAnchor = inserted }
    }

    func canSmoothMusicNotesPathAnchor(on id: WSSLayerID) -> Bool {
        guard permitsStructureEditing, musicNotesPathEditLayer == id, selection == .layer(id),
            let index = musicNotesPathAnchor, let layer = pathLayer(id),
            layer.visible, layer.usesActivePath, let path = layer.path
        else { return false }
        return path.anchors.indices.contains(index)
    }

    func smoothMusicNotesPathAnchor(on id: WSSLayerID) throws {
        guard canSmoothMusicNotesPathAnchor(on: id) else { return }
        try changeMusicNotesPath(id, name: WSSMusicNotesText.text("smoothAnchor")) {
            guard canSmoothMusicNotesPathAnchor(on: id),
                let index = musicNotesPathAnchor, let region = pathLayer(id)?.region
            else { return }
            $0?.smoothAnchor(at: index, in: region)
        }
    }

    func removeMusicNotesPathAnchor() throws {
        guard let id = musicNotesPathEditLayer, let index = musicNotesPathAnchor,
            let path = pathLayer(id)?.path, path.canRemoveAnchor,
            path.anchors.indices.contains(index)
        else { return }
        try changeMusicNotesPath(id, name: WSSMusicNotesText.text("removeAnchor")) {
            _ = $0?.anchors.remove(at: index)
        }
        musicNotesPathAnchor = nil
    }
}
