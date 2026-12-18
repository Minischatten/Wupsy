import Foundation
import simd

enum WSSParticlesText {
    static func text(_ key: String) -> String {
        Localization.string(key: "editor.particles." + key)
    }
}

enum WSSParticlesSourceKind: String, CaseIterable {
    case scene, rectangle, point, line, openPath, closedPath

    init(_ source: WSSParticlesLayer.Source) {
        switch source {
        case .scene: self = .scene
        case .rectangle: self = .rectangle
        case .point: self = .point
        case .line: self = .line
        case .bezier(_, let path): self = path.closed ? .closedPath : .openPath
        }
    }

    var movements: [WSSParticlesLayer.Movement] {
        switch self {
        case .scene, .rectangle, .point: [.stationary, .directed, .drift]
        case .line: [.stationary, .path, .directed]
        case .openPath, .closedPath: [.stationary, .path]
        }
    }

    func source(replacing source: WSSParticlesLayer.Source, canvas: SIMD2<Float>) throws
        -> WSSParticlesLayer.Source
    {
        if self == Self(source) { return source }
        let size = simd_clamp(canvas * 0.6, SIMD2(repeating: 1), SIMD2(repeating: 8192))
        let origin = (canvas - size) / 2
        let frame =
            source.editorRegion ?? .init(x: origin.x, y: origin.y, width: size.x, height: size.y)
        switch self {
        case .scene: return .scene
        case .rectangle: return .rectangle(frame)
        case .point: return .point(center: canvas / 2, radius: 24)
        case .line:
            let center = canvas / 2
            let half = SIMD2(min(4096, size.x / 2), 0)
            return .line(start: center - half, end: center + half, reverse: source.reverse)
        case .openPath, .closedPath:
            if case .bezier(_, var path) = source {
                try path.setClosed(self == .closedPath, in: frame)
                return .bezier(region: frame, path: path)
            }
            let template: WSSMusicNotesPath.EditorTemplate =
                self == .closedPath ? .ellipsePath : .openArc
            return .bezier(
                region: frame,
                path: template.makePath(
                    direction: source.reverse ? .reverse : .forward,
                    in: SIMD2(Double(frame.width), Double(frame.height))))
        }
    }
}

extension WSSParticlesLayer.Source {
    var editorRegion: WSSSceneDocumentV1.Region? {
        switch self {
        case .rectangle(let frame), .bezier(let frame, _): frame
        default: nil
        }
    }

    func inEditorRegion(_ region: WSSSceneDocumentV1.Region) -> Self {
        switch self {
        case .rectangle: .rectangle(region)
        case .bezier(_, let path): .bezier(region: region, path: path)
        default: self
        }
    }
}

extension WSSParticlesLayer: WSSPathLayer {
    var path: WSSMusicNotesPath? {
        get {
            if case .bezier(_, let path) = source { return path }
            return nil
        }
        set {
            guard case .bezier(let region, _) = source, let newValue else { return }
            source = .bezier(region: region, path: newValue)
        }
    }

    var region: WSSSceneDocumentV1.Region {
        source.editorRegion ?? .init(x: 0, y: 0, width: 1, height: 1)
    }
    var usesActivePath: Bool { path?.enabled == true }
    var allowsClosedPath: Bool { true }
    var allowsPathRemoval: Bool { false }
    var pathSubject: String { "particles" }
    var content: WSSSceneDocumentV1.Layer.Content { .particles(self) }
    var pathTemplates: [WSSMusicNotesPath.EditorTemplate] {
        [.straightPath, .openArc, .ellipsePath]
    }

    var canvasTransform: WSSSceneDocumentV1.Transform? {
        guard let frame = source.editorRegion else { return nil }
        return .init(
            center: [frame.x + frame.width / 2, frame.y + frame.height / 2],
            size: [frame.width, frame.height])
    }

    mutating func setMovement(_ kind: Movement) {
        motion.kind = kind
        if !source.followsPath || kind == .directed { motion.crossEnabled = false }
    }

    /// The source type picker's change: the new source and the settings it keeps.
    mutating func changeSource(to kind: WSSParticlesSourceKind, canvas: WSSSceneDocumentV1.Canvas)
        throws
    {
        source = try kind.source(
            replacing: source, canvas: SIMD2(Float(canvas.width), Float(canvas.height)))
        if !source.followsPath {
            lightBand = nil
            perspective = nil
            depth = nil
        }
        setMovement(kind.movements.contains(motion.kind) ? motion.kind : .stationary)
    }
}

extension WSSEditorDocument {
    func particlesLayer(_ id: WSSLayerID) -> WSSParticlesLayer? {
        guard let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .particles(let value) = state.workingModel.layers[index].content
        else { return nil }
        return value
    }

    func modelAddingParticles(seed: UInt32? = nil) throws -> WSSSceneDocumentV1 {
        var model = state.workingModel
        guard model.layers.count < 128 else { throw WSSImageImportError.layerLimit }
        var particles = WSSParticlesLayer()
        if let seed { particles.seed = seed }
        model.layers.append(.init(content: .particles(particles)))
        return model
    }

    func addParticles(seed: UInt32? = nil) throws {
        guard permitsStructureEditing, finishEditing(), permitsStructureEditing else { return }
        var ids = identity
        let id = WSSLayerID()
        ids.layers.append(.init(id: id, effects: []))
        try mutate(
            modelAddingParticles(seed: seed), name: WSSParticlesText.text("title"),
            ids: ids, selected: .layer(id))
    }

    func changeParticles(
        _ id: WSSLayerID, name: String,
        _ change: (inout WSSParticlesLayer) throws -> Void
    ) throws {
        guard permitsStructureEditing, finishParameterInteractions(),
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            var particles = particlesLayer(id)
        else { return }
        try change(&particles)
        var model = state.workingModel
        model.layers[index].content = .particles(particles)
        try mutate(model, name: name)
    }

    func beginParticlesSlider(_ id: WSSLayerID, key: String) -> Bool {
        guard permitsStructureEditing, finishEditing(), selection == .layer(id),
            particlesLayer(id) != nil
        else { return false }
        particlesSlider = (id, key, state.workingModel)
        holdFieldNotice()
        return true
    }

    func dragParticlesSlider(
        _ id: WSSLayerID, key: String, change: (inout WSSParticlesLayer) -> Void
    ) throws {
        guard permitsStructureEditing, particlesSlider?.layer == id, particlesSlider?.key == key,
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            var particles = particlesLayer(id)
        else { return }
        change(&particles)
        var model = state.workingModel
        model.layers[index].content = .particles(particles)
        try mutate(model, name: WSSParticlesText.text(key), undo: false)
    }

    func endParticlesSlider() {
        guard let drag = particlesSlider else { return }
        particlesSlider = nil
        if drag.original != state.workingModel {
            registerModelUndo(drag.original, name: WSSParticlesText.text(drag.key))
            objectWillChange.send()
        }
        releaseFieldNotice()
    }

    func changeParticlesSource(_ id: WSSLayerID, to kind: WSSParticlesSourceKind) throws {
        guard finishEditing(), let old = particlesLayer(id), kind != .init(old.source) else {
            return
        }
        let canvas = state.workingModel.canvas
        // Open and closed Bézier sources differ only in the path geometry a path group
        // shares: a linked layer changes its whole group, as with the path type picker.
        let paths: [WSSParticlesSourceKind] = [.openPath, .closedPath]
        if paths.contains(kind), paths.contains(.init(old.source)), permitsStructureEditing,
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            state.workingModel.layers[index].pathLink != nil
        {
            var layer = old
            layer.source = try kind.source(
                replacing: layer.source, canvas: SIMD2(Float(canvas.width), Float(canvas.height)))
            var model = state.workingModel
            model.layers[index].content = .particles(layer)
            if let linked = try linkedPathModel(
                at: index, content: .particles(layer), context: .change)
            {
                model = linked
            }
            try mutate(model, name: WSSParticlesText.text("sourceType"))
            return
        }
        try changeParticles(id, name: WSSParticlesText.text("sourceType")) { layer in
            try layer.changeSource(to: kind, canvas: canvas)
        }
        finishParticlesSourceChange(id)
    }

    /// After a source change: leave path editing without a path, and keep the transform
    /// mode matching what the new source can do.
    func finishParticlesSourceChange(_ id: WSSLayerID) {
        if particlesLayer(id)?.path == nil && musicNotesPathEditLayer == id {
            leaveMusicNotesPathEditing(restoreTransform: true)
        }
        if selection == .layer(id), musicNotesPathEditLayer != id {
            if canTransform(id) {
                _ = activateTransformMode(id)
            } else if transformModeLayer == id {
                leaveTransformMode()
            }
        }
    }

    /// The source type picker: the change, or else the reason directly below the picker.
    /// Nothing else changes on a refusal; the general error line stays empty.
    func requestParticlesSource(_ id: WSSLayerID, to kind: WSSParticlesSourceKind) {
        let field = WSSParticlesText.text("sourceType")
        let revision = state.workingRevision
        // Away from the path of a linked layer: ask, then unlink and change in one step.
        let asked = confirmingPathUnlink(
            id, .particlesSource(kind),
            perform: { [weak self] in
                guard let self else { return }
                try changeParticlesSource(id, to: kind, unlinking: true)
                if fieldNotice?.layer == id, fieldNotice?.field == field { fieldNotice = nil }
            },
            failed: { [weak self] error in
                guard let self else { return }
                publishFieldNotice(
                    id, field, Self.particlesSourceRefusal(error),
                    revision: state.workingRevision)
            })
        guard !asked else { return }
        do {
            try changeParticlesSource(id, to: kind)
            if fieldNotice?.layer == id, fieldNotice?.field == field { fieldNotice = nil }
        } catch {
            guard state.workingRevision == revision else { return }
            publishFieldNotice(
                id, field, Self.particlesSourceRefusal(error), revision: revision)
        }
    }

    /// What stayed unchanged first, then the reason, with any technical details last.
    static func particlesSourceRefusal(_ error: Error, language: String? = nil) -> String {
        let outcome =
            language.map {
                Localization.string(key: "editor.particles.sourceNotChanged", language: $0)
            } ?? Localization.string(key: "editor.particles.sourceNotChanged")
        let reason =
            (error as? WSSPathGroupRefusal)?.localized(language: language)
            ?? EditorErrorPresentation.message(error, language: language)
        return outcome + "\n" + reason
    }

    func rerollParticlesSeed(_ id: WSSLayerID) throws {
        guard finishEditing() else { return }
        try changeParticles(id, name: WSSSeedText.title) {
            $0.seed = WSSSeedField.randomSeed(differingFrom: $0.seed)
        }
    }
}

extension WSSParticlesLayer.Source {
    var canvasSourceShape: WSSCanvasSourceShape? {
        switch self {
        case .line(let start, let end, _):
            let span = SIMD2<Double>(end) - SIMD2<Double>(start)
            let length = simd_length(span)
            return .line(center: (start + end) / 2, direction: span / length, length: length)
        case .point(let center, let radius): return .point(center, radius: radius)
        default: return nil
        }
    }

    func dragging(_ handle: WSSBubblesSourceHandle, by delta: SIMD2<Float>) -> Self {
        switch (self, handle) {
        case (.point(let center, let radius), .body):
            .point(center: center + delta, radius: radius)
        case (.point(let center, let radius), .radius):
            .point(center: center, radius: min(200, max(0, radius + delta.x)))
        case (.line(let start, let end, let reverse), .body):
            .line(start: start + delta, end: end + delta, reverse: reverse)
        case (.line(let start, let end, let reverse), .end(let index)):
            .line(
                start: index == 0 ? start + delta : start, end: index == 1 ? end + delta : end,
                reverse: reverse)
        default: self
        }
    }
}

extension WSSEditorDocument {
    var editedSourceHandles: (layer: WSSLayerID, shape: WSSCanvasSourceShape)? {
        if let source = editedBubblesSource { return (source.layer, .init(source.configuration)) }
        guard musicNotesPathEditLayer == nil, let id = transformModeLayer, selection == .layer(id),
            let value = particlesLayer(id), value.visible,
            let shape = value.source.canvasSourceShape
        else { return nil }
        return (id, shape)
    }

    func beginPointOrLineSourceDrag(_ id: WSSLayerID, _ handle: WSSBubblesSourceHandle) -> Bool {
        if bubblesLayer(id) != nil { return beginBubblesSourceDrag(id, handle) }
        guard finishEditing(), !closed, !interactionLocked, editedSourceHandles?.layer == id else {
            return false
        }
        canvasTransform = .init(
            layer: id, kind: .move, model: state.workingModel, identity: identity,
            selection: selection, bubblesHandle: handle)
        return true
    }

    func dragPointOrLineSource(by delta: SIMD2<Double>) throws {
        guard let transaction = canvasTransform, let handle = transaction.bubblesHandle,
            !closed, !interactionLocked,
            let originalIndex = transaction.identity.layers.firstIndex(where: {
                $0.id == transaction.layer
            }),
            let index = identity.layers.firstIndex(where: { $0.id == transaction.layer })
        else { return }
        guard case .particles(var original) = transaction.model.layers[originalIndex].content else {
            try dragBubblesSource(by: delta)
            return
        }
        original.source = original.source.dragging(handle, by: SIMD2<Float>(delta))
        try original.source.validate()
        var model = state.workingModel
        model.layers[index].content = .particles(original)
        installMutation(model, ids: nil, selected: nil)
    }
}

extension WSSEditorDocument {
    /// An overlay-only straight curve. The source remains a line with its own
    /// grips and does not become eligible for Bézier editing or clipboard tools.
    func particleLineDepthGuide(_ id: WSSLayerID)
        -> (path: WSSMusicNotesPath, region: WSSSceneDocumentV1.Region)?
    {
        guard let particles = particlesLayer(id), particles.activeDepth != nil,
            case .line(let start, let end, let reverse) = particles.source
        else { return nil }
        let origin = simd_min(start, end)
        let size = simd_max(simd_abs(end - start), SIMD2(repeating: 1))
        let anchors = [start, end].map { point in
            let uv = (SIMD2<Double>(point) - SIMD2<Double>(origin)) / SIMD2<Double>(size)
            return WSSMusicNotesPath.Anchor(position: uv, incoming: uv, outgoing: uv)
        }
        return (
            .init(
                enabled: true, closed: false, direction: reverse ? .reverse : .forward,
                anchors: anchors), .init(x: origin.x, y: origin.y, width: size.x, height: size.y)
        )
    }
}
