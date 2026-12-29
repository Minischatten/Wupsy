import Foundation

extension WSSEditorDocument {
    // Up and down are list directions, see WSSLayerListOrder.
    var moveUpHelp: String {
        effectAddress == nil ? EditorText.moveLayerUp.text : EditorText.moveEffectEarlier.text
    }
    var moveDownHelp: String {
        effectAddress == nil ? EditorText.moveLayerDown.text : EditorText.moveEffectLater.text
    }

    func select(_ target: WSSEditorSelection?) {
        guard !closed, !interactionLocked else { return }
        if target != selection { cancelMaskStrokeForSelectionChange() }
        guard finishEditing() else { return }
        guard let target else {
            selection = nil
            return
        }
        guard
            identity.layers.contains(where: { $0.id == target.layer })
        else {
            return
        }
        if case .effect(let layer, let effect) = target,
            identity.address(layer, effect: effect) == nil
        {
            return
        }
        selection = target
        if case .layer(let id) = target,
            stormLayer(id)?.visible == true || starfieldLayer(id)?.visible == true
                || musicNotesLayer(id)?.visible == true || slimeLayer(id)?.visible == true
                || slimePuddleLayer(id)?.visible == true || textLayer(id)?.visible == true
                || bubblesLayer(id).map({ $0.visible && $0.editsOnCanvas }) == true
        {
            _ = activateTransformMode(id)
        }
    }
    func beginLayerRename(_ id: WSSLayerID) -> Bool {
        guard renamingLayer != id, permitsStructureEditing else { return false }
        if selection != .layer(id) { select(.layer(id)) }
        guard selection == .layer(id), finishEditing() else { return false }
        renamingLayer = id
        return true
    }

    func renameLayer(_ id: WSSLayerID, to input: String) throws {
        guard permitsStructureEditing,
            let index = identity.layers.firstIndex(where: { $0.id == id })
        else { return }
        let current = layerDisplayName(at: index)
        guard input != current else { return }
        let name = try WallpaperTitle.normalized(input)
        guard name != current, finishParameterInteractions() else { return }
        var model = state.workingModel
        model.layers[index].name = name
        try mutate(model, name: EditorText.renameLayer.text)
    }

    func visibilityHelp(_ layer: WSSLayerID) -> String {
        guard let index = identity.layers.firstIndex(where: { $0.id == layer }) else { return "" }
        return workingScene.layers[index].visible
            ? EditorText.hideLayer.text : EditorText.showLayer.text
    }
    func toggleVisibility(_ layer: WSSLayerID) throws {
        guard let index = identity.layers.firstIndex(where: { $0.id == layer }) else { return }
        try setVisibility(!workingScene.layers[index].visible, layer: layer)
    }
    func setVisibility(_ visible: Bool, layer: WSSLayerID) throws {
        guard finishEditing(), let index = identity.layers.firstIndex(where: { $0.id == layer })
        else { return }
        var model = state.workingModel
        switch model.layers[index].content {
        case .image(var image):
            image.visible = visible
            model.layers[index].content = .image(image)
        case .particles(var layer):
            layer.visible = visible
            model.layers[index].content = .particles(layer)
        case .musicNotes(var layer):
            layer.visible = visible
            model.layers[index].content = .musicNotes(layer)
        case .text(var layer):
            layer.visible = visible
            model.layers[index].content = .text(layer)
        case .slimePuddle(var layer):
            layer.visible = visible
            model.layers[index].content = .slimePuddle(layer)
        case .slime(var layer):
            layer.visible = visible
            model.layers[index].content = .slime(layer)
        case .fog(var layer):
            layer.visible = visible
            model.layers[index].content = .fog(layer)
        case .bubbles(var layer):
            layer.visible = visible
            model.layers[index].content = .bubbles(layer)
        case .starfield(var layer):
            layer.visible = visible
            model.layers[index].content = .starfield(layer)
        case .storm(var storm):
            storm.visible = visible
            model.layers[index].content = .storm(storm)
        case .rain(var rain):
            rain.visible = visible
            model.layers[index].content = .rain(rain)
        case .trail(let config, _): model.layers[index].content = .trail(config, visible: visible)
        }
        try mutate(model, name: EditorText.layerVisibility.text)
        if !visible, transformModeLayer == layer { leaveTransformMode() }
    }
    func setImage(_ property: WSSImageProperty, value: Float, layer: WSSLayerID, undo: Bool = true)
        throws
    {
        if undo {
            endCanvasTransform()
            endSlider()
            endImageSlider()
        }
        guard let index = identity.layers.firstIndex(where: { $0.id == layer }),
            case .image(var image) = state.workingModel.layers[index].content
        else { return }
        // Preserve untouched native radians exactly when ending an unchanged text edit.
        guard property.value(image) != value else { return }
        try property.apply(value, to: &image)
        var model = state.workingModel
        model.layers[index].content = .image(image)
        try mutate(model, name: property.title, undo: undo)
    }
    var hasPendingImageSlider: Bool {
        guard let (layer, property, original) = canvasImageDrag,
            let index = identity.layers.firstIndex(where: { $0.id == layer }),
            case .image(let image) = state.workingModel.layers[index].content
        else { return false }
        return property.value(image) != original
    }
    func beginImageSlider(_ property: WSSImageProperty, layer: WSSLayerID) {
        endImageSlider()
        guard let index = identity.layers.firstIndex(where: { $0.id == layer }),
            case .image(let image) = state.workingModel.layers[index].content
        else { return }
        canvasImageDrag = (layer, property, property.value(image))
    }
    func endImageSlider() {
        guard let (layer, property, original) = canvasImageDrag else { return }
        canvasImageDrag = nil
        guard let index = identity.layers.firstIndex(where: { $0.id == layer }),
            case .image(var image) = state.workingModel.layers[index].content,
            property.value(image) != original
        else { return }
        try? property.apply(original, to: &image)
        var before = state.workingModel
        before.layers[index].content = .image(image)
        registerModelUndo(before, name: property.title)
        objectWillChange.send()
    }
    func moveLayer(_ id: WSSLayerID, by offset: Int) throws {
        guard let from = identity.layers.firstIndex(where: { $0.id == id }) else { return }
        try moveLayer(id, to: from + offset)
    }
    func moveLayer(_ id: WSSLayerID, to destination: Int) throws {
        guard permitsStructureEditing,
            let from = identity.layers.firstIndex(where: { $0.id == id }),
            destination != from, identity.layers.indices.contains(destination), finishEditing(),
            permitsStructureEditing,
            let current = identity.layers.firstIndex(where: { $0.id == id }),
            destination != current, identity.layers.indices.contains(destination)
        else { return }
        var model = state.workingModel
        var ids = identity
        model.layers.insert(model.layers.remove(at: current), at: destination)
        ids.layers.insert(ids.layers.remove(at: current), at: destination)
        try mutate(model, name: EditorText.moveLayer.text, ids: ids)
    }
    func duplicableLayer(_ target: WSSEditorSelection?) -> WSSLayerID? {
        guard permitsStructureEditing, !duplicatingLayer, identity.layers.count < 128,
            case .layer(let id) = target ?? selection,
            identity.layers.contains(where: { $0.id == id })
        else { return nil }
        return id
    }

    private func duplicateName(at index: Int) -> String {
        let names = Set(
            state.workingModel.layers.indices.map {
                layerDisplayName(at: $0).folding(options: .caseInsensitive, locale: nil)
            })
        let base = layerDisplayName(at: index)
            .components(separatedBy: CharacterSet.controlCharacters.union(.newlines))
            .joined(separator: " ").trimmingCharacters(in: .whitespaces)
        let copy = EditorText.layerCopySuffix.text
        for number in 1...128 {
            let suffix = number == 1 ? " (\(copy))" : " (\(copy) \(number))"
            let candidate = String(base.prefix(256 - suffix.count)) + suffix
            if !names.contains(candidate.folding(options: .caseInsensitive, locale: nil)) {
                return candidate
            }
        }
        // The global layer limit guarantees a free suffix before this fallback.
        return "\(copy) \(UUID().uuidString)"
    }

    func duplicateLayer(_ id: WSSLayerID) async throws {
        guard duplicableLayer(.layer(id)) != nil, finishEditing() else { return }
        try await maintenance.withMutationAsync {
            guard duplicableLayer(.layer(id)) != nil,
                let index = identity.layers.firstIndex(where: { $0.id == id })
            else { return }
            duplicatingLayer = true
            beginResourceOperation()
            defer {
                endResourceOperation()
                duplicatingLayer = false
            }

            let session = state.sessionID
            let revision = state.workingRevision
            let startingSelection = selection
            var model = state.workingModel
            var ids = identity
            var copy = model.layers[index]
            copy.name = duplicateName(at: index)
            // Editor IDs are session-local. A named depth target also has a
            // separate persistent ID that existing Music Notes keep referring to.
            if case .image(var image) = copy.content, image.depthID != nil {
                image.depthID = UUID()
                copy.content = .image(image)
            }
            // A puddle that sources fall into gets its own identity: the sources keep
            // their target, and a copy of a source keeps its link to the same puddle.
            if case .slimePuddle(var puddle) = copy.content, puddle.id != nil {
                puddle.id = UUID()
                copy.content = .slimePuddle(puddle)
            }
            let copyID = WSSLayerID()
            let effectIDs = ids.layers[index].effects.map { _ in WSSEffectID() }
            // After the source in painter order: in front of it, above it in the list.
            model.layers.insert(copy, at: index + 1)
            ids.layers.insert(.init(id: copyID, effects: effectIDs), at: index + 1)

            if case .slime = copy.content,
                model.slimeLayerCount > WSSSlimeLayer.maximumLayers
            {
                throw WSSSlimeTimingError.layerCapacity
            }
            _ = try model.explainingLimits { try model.encoded() }
            let basis = WSSProjectDiskBasis(
                identity: state.diskBasis.identity, manifest: state.diskBasis.manifest,
                assets: state.resourceCatalog)
            let paths = model.referencedPaths
            let assets = state.sessionAssets.filter { paths.contains($0.key) }
            let lease = state.pinPreviewResources(paths)
            defer { withExtendedLifetime(lease) {} }
            // Validate native resource budgets with the existing asset references.
            do {
                _ = try await documentPreviewPreparation.prepare(
                    model, basis: basis, handle: project.handle, sessionAssets: assets)
            } catch let error where !(error is CancellationError) {
                throw model.exceededEditorLimit ?? error
            }
            guard permitsStructureEditing, state.sessionID == session,
                state.workingRevision == revision, selection == startingSelection
            else { return }
            try mutate(
                model, name: EditorText.duplicateLayer.text, ids: ids, selected: .layer(copyID))
        }
    }

    var currentDeletableSelection: WSSDeletableTarget? {
        guard permitsStructureEditing, let selection,
            let index = identity.layers.firstIndex(where: { $0.id == selection.layer }),
            state.workingModel.layers.indices.contains(index)
        else { return nil }
        switch selection {
        case .layer(let id):
            return identity.layers.count > 1 ? .layer(id) : nil
        case .effect(let layer, let effect):
            guard let address = identity.address(layer, effect: effect),
                case .image(let image) = state.workingModel.layers[index].content,
                image.effects.indices.contains(address.effectIndex)
            else { return nil }
            return .effect(layer, effect)
        }
    }
    var deleteSelectionTitle: String { currentDeletableSelection?.title ?? ProductText.delete.text }
    func deleteSelection() throws {
        guard let target = currentDeletableSelection else { return }
        switch target {
        case .layer(let id): try deleteLayer(id)
        case .effect: try deleteEffect(target)
        }
    }
    func deleteLayer(_ id: WSSLayerID) throws {
        guard currentDeletableSelection == .layer(id), finishEditing(),
            currentDeletableSelection == .layer(id),
            let index = identity.layers.firstIndex(where: { $0.id == id })
        else { return }
        var model = state.workingModel
        var ids = identity
        let removed = model.layers.remove(at: index)
        ids.layers.remove(at: index)
        // A bubble layer that refracted this picture stops refracting instead of making
        // the scene invalid.
        if case .image(let image) = removed.content {
            model = model.retargetingBubbleImages(from: image.asset, to: nil)
        }
        // The other members of a path group keep their link; one left alone loses it in
        // the same step.
        if let group = removed.pathLink { _ = model.dissolvingSingleMember(of: group) }
        // The next layer below in the list is the previous one in the model; the
        // bottom layer selects the one above it.
        let next =
            selection?.layer == id
            ? WSSEditorSelection.layer(ids.layers[max(index - 1, 0)].id) : selection
        try mutate(model, name: EditorText.deleteLayer.text, ids: ids, selected: next)
    }
    func mutate(
        _ model: WSSSceneDocumentV1, name: String, undo: Bool = true, ids: WSSEditorIdentity? = nil,
        selected: WSSEditorSelection? = nil
    ) throws {
        guard !closed, !interactionLocked,
            model != state.workingModel || (ids != nil && ids != identity)
        else { return }
        guard permitsDocumentChange() else { return }
        _ = try model.explainingLimits { try model.scene() }
        try model.checkTextFields(
            replacing: state.workingModel, device: previewResources.device)
        if undo { registerModelUndo(state.workingModel, name: name) }
        installMutation(model, ids: ids, selected: selected)
    }
}
