import Foundation

/// A path link operation refused before any change, with the layers it concerns. The
/// interface that offers these operations words the reasons; nothing was changed.
struct WSSPathLinkRefusal: LocalizedError, Equatable {
    enum Reason: Equatable {
        /// Source and target are the same layer.
        case sameLayer
        /// The layer type cannot belong to a path group.
        case unsupportedLayer
        /// The layer has no path data a group could share: a Music Notes or Slime layer
        /// without a path, or Particles with another source than a Bézier path.
        case missingPath
        /// The target already belongs to another group. Groups are never merged and a
        /// layer never changes its group silently.
        case otherGroup
        /// The operation would remove the path of a group member: unlink it first, or
        /// confirm the combined operation.
        case linked
        /// The layer, the selection or the scene changed while a confirmation was open.
        case stale
    }
    let reason: Reason
    /// Model indices of the layers the reason belongs to.
    let layers: [Int]

    var errorDescription: String? { localized() }

    func localized(language: String? = nil) -> String {
        WSSPathLinkText.text("refusal." + String(describing: reason), language: language)
    }
}

/// What linking did.
enum WSSPathLinkOutcome: Equatable {
    /// The target joined the source's group, created where the source had none.
    case linked(group: UUID, created: Bool)
    /// Both layers already belong to the same group: nothing changed.
    case unchanged
}

/// What unlinking did.
enum WSSPathUnlinkOutcome: Equatable {
    /// The layer left its group. `dissolved` is the model index of the last remaining
    /// member, whose link was removed in the same step, if one remained alone.
    case unlinked(dissolved: Int?)
    /// The layer was not linked: nothing changed.
    case unchanged
}

/// The operations that remove a path from a layer and so end its membership.
enum WSSPathLifecycleOperation: Equatable {
    /// Music Notes **Delete Path**.
    case removePath
    /// A Particles source change; only a change away from a Bézier path removes the path.
    case particlesSource(WSSParticlesSourceKind)
    /// Another arrangement of text; only **Along a path** has a path to share.
    case textArrangement(WSSTextLayer.Arrangement)
    /// **Reset to Defaults** of text, which returns it to a fixed place.
    case resetText
}

extension WSSSceneDocumentV1 {
    /// The scene with the layer at `target` in the path group of the layer at `source`,
    /// carrying the source's geometry. A source without a group gets `newGroup()`. Every
    /// member keeps its own direction, enablement and settings. Validated as a whole; nil
    /// where both are in the same group already. Throws `WSSPathLinkRefusal` or
    /// `WSSPathGeometryRejection`; this model is never changed.
    func linkingPath(target: Int, to source: Int, newGroup: () -> UUID) throws -> (
        model: Self, group: UUID, created: Bool
    )? {
        guard layers.indices.contains(target), layers.indices.contains(source) else {
            throw WSSSceneError.invalid("path layer missing")
        }
        guard target != source else {
            throw WSSPathLinkRefusal(reason: .sameLayer, layers: [target])
        }
        let unsupported = [source, target].filter { !layers[$0].content.supportsPathLink }
        guard unsupported.isEmpty else {
            throw WSSPathLinkRefusal(reason: .unsupportedLayer, layers: unsupported)
        }
        let missing = [source, target].filter { layers[$0].content.linkableGeometry == nil }
        guard missing.isEmpty else {
            throw WSSPathLinkRefusal(reason: .missingPath, layers: missing)
        }
        let existing = layers[source].pathLink
        if let existing, layers[target].pathLink == existing { return nil }
        guard layers[target].pathLink == nil else {
            throw WSSPathLinkRefusal(reason: .otherGroup, layers: [target])
        }
        let group = existing ?? newGroup()
        var candidate = self
        candidate.layers[source].pathLink = group
        candidate.layers[target].pathLink = group
        // The source's geometry for the whole group: the target takes it, every other
        // member has it already and is written unchanged.
        let geometry = layers[source].content.linkableGeometry!
        return (
            try candidate.replacingPathGeometry(at: source, with: geometry), group,
            existing == nil
        )
    }

    /// The scene with the layer at `index` out of its group, its path data unchanged.
    /// A member left alone loses its link in the same change. Nil where not linked.
    func unlinkingPath(at index: Int) -> (model: Self, dissolved: Int?)? {
        guard layers.indices.contains(index), let group = layers[index].pathLink else {
            return nil
        }
        var model = self
        model.layers[index].pathLink = nil
        let dissolved = model.dissolvingSingleMember(of: group)
        return (model, dissolved)
    }

    /// Removes the link of the only remaining member of `group`, if exactly one remains.
    /// Returns that member's index.
    mutating func dissolvingSingleMember(of group: UUID) -> Int? {
        let remaining = layers.indices.filter { layers[$0].pathLink == group }
        guard remaining.count == 1 else { return nil }
        layers[remaining[0]].pathLink = nil
        return remaining[0]
    }
}

extension WSSEditorDocument {
    private func layerIndex(_ id: WSSLayerID) -> Int? {
        identity.layers.firstIndex(where: { $0.id == id })
    }

    /// Links `target` with the path of `source` as one Undo step: the target joins the
    /// source's group, or both form a new one. The target takes the source's geometry and
    /// movement rectangle and keeps its own settings. Throws `WSSPathLinkRefusal` or
    /// `WSSPathGroupRefusal`; a refusal changes nothing and registers no Undo.
    @discardableResult
    func linkPath(_ target: WSSLayerID, to source: WSSLayerID) throws -> WSSPathLinkOutcome {
        guard permitsStructureEditing, finishEditing(),
            let targetIndex = layerIndex(target), let sourceIndex = layerIndex(source)
        else { return .unchanged }
        let result: (model: WSSSceneDocumentV1, group: UUID, created: Bool)?
        do {
            result = try state.workingModel.linkingPath(
                target: targetIndex, to: sourceIndex, newGroup: UUID.init)
        } catch let rejection as WSSPathGeometryRejection {
            throw WSSPathGroupRefusal(
                rejection: rejection, context: .change,
                names: rejection.layers.map { layerDisplayName(at: $0) }, linking: true)
        }
        guard let result else { return .unchanged }
        try mutate(result.model, name: WSSPathLinkText.text("link"))
        return .linked(group: result.group, created: result.created)
    }

    /// Takes the layer out of its group as one Undo step. It keeps its path, movement
    /// rectangle and settings; the other members stay unchanged, and one left alone
    /// loses its link in the same step.
    @discardableResult
    func unlinkPath(_ id: WSSLayerID) throws -> WSSPathUnlinkOutcome {
        guard permitsStructureEditing, finishEditing(), let index = layerIndex(id),
            let result = state.workingModel.unlinkingPath(at: index)
        else { return .unchanged }
        try mutate(result.model, name: WSSPathLinkText.text("unlink"))
        return .unlinked(dissolved: result.dissolved)
    }

    /// Whether `operation` would remove the path of a group member, which needs the
    /// member unlinked first. Nil where the operation needs no unlinking.
    func pathLinkConflict(_ id: WSSLayerID, _ operation: WSSPathLifecycleOperation)
        -> WSSPathLinkRefusal?
    {
        guard let index = layerIndex(id), state.workingModel.layers[index].pathLink != nil
        else { return nil }
        let removes: Bool
        switch operation {
        case .removePath:
            removes = musicNotesLayer(id)?.path != nil
        case .particlesSource(let kind):
            removes = particlesLayer(id)?.path != nil && ![.openPath, .closedPath].contains(kind)
        case .textArrangement(let arrangement):
            removes = textLayer(id)?.motion.arrangement == .path && arrangement != .path
        case .resetText:
            removes = textLayer(id)?.motion.arrangement == .path
        }
        return removes ? WSSPathLinkRefusal(reason: .linked, layers: [index]) : nil
    }

    /// Music Notes **Delete Path**. A group member needs `unlinking`, the explicitly
    /// confirmed combined operation: unlinking and removing are then one Undo step.
    /// Without it a member is refused with `WSSPathLinkRefusal` (`.linked`).
    func removeMusicNotesPath(_ id: WSSLayerID, unlinking: Bool) throws {
        guard permitsStructureEditing, finishEditing(), let index = layerIndex(id),
            var layer = pathLayer(id)
        else { return }
        if let conflict = pathLinkConflict(id, .removePath), !unlinking { throw conflict }
        var model = state.workingModel.unlinkingPath(at: index)?.model ?? state.workingModel
        try layer.changePath { $0 = nil }
        model.layers[index].content = layer.content
        do { try mutate(model, name: WSSMusicNotesText.text("deletePath")) } catch {
            throw WSSPathRejection.wrapping(error, in: .change)
        }
    }

    /// The Particles source type. Open and closed Bézier paths change a group's shared
    /// geometry. A change away from the path ends a membership and needs `unlinking`, the
    /// explicitly confirmed combined operation: unlinking and the source change are then
    /// one Undo step. Without it a member is refused with `WSSPathLinkRefusal` (`.linked`).
    func changeParticlesSource(
        _ id: WSSLayerID, to kind: WSSParticlesSourceKind, unlinking: Bool
    ) throws {
        guard let conflict = pathLinkConflict(id, .particlesSource(kind)) else {
            return try changeParticlesSource(id, to: kind)
        }
        guard unlinking else { throw conflict }
        guard permitsStructureEditing, finishParameterInteractions(),
            let index = layerIndex(id), var particles = particlesLayer(id),
            var model = state.workingModel.unlinkingPath(at: index)?.model
        else { return }
        try particles.changeSource(to: kind, canvas: model.canvas)
        model.layers[index].content = .particles(particles)
        try mutate(model, name: WSSParticlesText.text("sourceType"))
        finishParticlesSourceChange(id)
    }
}

enum WSSPathLinkText {
    static func text(_ key: String) -> String {
        Localization.string(key: "editor.path.link." + key)
    }
}
