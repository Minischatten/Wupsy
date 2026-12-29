import AppKit
import UniformTypeIdentifiers

extension NSPasteboardItem {
    fileprivate static let editorImageTypes: [NSPasteboard.PasteboardType] = [
        .png, .tiff, .init(UTType.jpeg.identifier), .init(UTType.heic.identifier),
    ]
}

extension WSSEditorDocument {
    private var remainingImageStagingBudget: Int {
        WSSImageImporter.stagingLimit
            - state.sessionAssets.values.reduce(0) { $0 + $1.fingerprint.byteCount }
    }

    func pasteImage() async {
        guard !closed, !interactionLocked, !saving, !saveAsBusy, !importingImage else { return }
        guard finishInputInteractions() == .finished else {
            if hasRejectedDraft?() == true { await presentBlockedResourceAction?() }
            return
        }
        importingImage = true
        defer { importingImage = false }
        do {
            try await maintenance.withMutationAsync {
                guard state.workingModel.layers.count < 128 else {
                    throw WSSImageImportError.layerLimit
                }
                let types = NSPasteboardItem.editorImageTypes
                for item in imagePasteboard.pasteboardItems ?? [] {
                    guard let type = item.availableType(from: types) else { continue }
                    guard let bytes = item.data(forType: type) else {
                        throw WSSImageImportError.clipboardCorrupt
                    }
                    guard bytes.count <= WSSImageImporter.inputLimit else {
                        throw WSSImageImportError.clipboardSize
                    }
                    let ext = UTType(type.rawValue)?.preferredFilenameExtension ?? ""
                    let generation: WSSImageGeneration
                    do {
                        generation = try await imageImporter.normalize(
                            bytes, extension: ext, remainingBudget: remainingImageStagingBudget)
                    } catch WSSImageImportError.corrupt {
                        throw WSSImageImportError.clipboardCorrupt
                    } catch WSSImageImportError.unsupported {
                        throw WSSImageImportError.clipboardCorrupt
                    }
                    try await installImage(generation, displayName: EditorText.clipboardImage.text)
                    return
                }
                throw WSSImageImportError.clipboardUnsupported
            }
        } catch {
            guard !closed else { return }
            await presentMessage?(
                EditorText.pasteImageError.text, EditorErrorPresentation.message(error))
        }
    }

    func chooseImage(replacing target: WSSLayerID? = nil) async {
        // Before the file panel: the import could not be applied afterwards.
        if !closed, !interactionLocked, !importingImage, finishInputInteractions() == .rejected {
            await presentBlockedResourceAction?()
            return
        }
        try? await maintenance.withMutationAsync {

            guard !closed, !interactionLocked, !importingImage else { return }
            // Resolve before the panel/await; never retarget to a newer selection.
            let original = target.flatMap { id in
                identity.layers.firstIndex(where: { $0.id == id }).map {
                    state.workingModel.layers[$0]
                }
            }
            importingImage = true
            defer { importingImage = false }
            guard let url = await chooseImageFile?() else { return }
            do {
                let generation = try await imageImporter.load(
                    url, remainingBudget: remainingImageStagingBudget)
                if let target {
                    guard let index = identity.layers.firstIndex(where: { $0.id == target }),
                        state.workingModel.layers[index] == original
                    else { throw WSSImageImportError.stale }
                }
                try await installImage(
                    generation, replacing: target, displayName: WSSImageLayerName.fromSource(url))
            } catch {
                guard !closed else { return }
                await presentMessage?(
                    EditorText.imageImportError.text, EditorErrorPresentation.message(error))
            }

        }
    }
    func installImage(
        _ generation: WSSImageGeneration, replacing target: WSSLayerID? = nil,
        displayName: String? = nil
    )
        async throws
    {
        try await maintenance.withMutationAsync {

            guard generation.kind.isImage, !closed, !interactionLocked, finishEditing() else {
                throw WSSImageImportError.stale
            }
            beginResourceOperation()
            defer { endResourceOperation() }
            let revision = state.workingRevision
            let original = state.workingModel
            var model = original
            var ids = identity
            var selected = selection
            if let target {
                guard let index = ids.layers.firstIndex(where: { $0.id == target }),
                    case .image(var image) = model.layers[index].content
                else { throw WSSImageImportError.stale }
                let previousAsset = image.asset
                image.asset = generation.path
                image.definition = WSSNativeImageDefinition(
                    asset: generation.path, encoding: "image", width: generation.width,
                    height: generation.height, uvScale: [1, 1],
                    filter: image.definition?.filter ?? "linear",
                    edge: image.definition?.edge ?? "clamp",
                    mipmapped: image.definition?.mipmapped ?? true)
                model.layers[index].content = .image(image)
                model = model.retargetingBubbleImages(from: previousAsset, to: generation.path)
            } else {
                guard model.layers.count < 128 else { throw WSSImageImportError.layerLimit }
                let factor = min(
                    1,
                    min(
                        Float(model.canvas.width) / Float(generation.width),
                        Float(model.canvas.height) / Float(generation.height)))
                let transform = WSSSceneDocumentV1.Transform(
                    center: [Float(model.canvas.width) / 2, Float(model.canvas.height) / 2],
                    size: [Float(generation.width) * factor, Float(generation.height) * factor])
                model.layers.append(
                    .init(
                        image: .init(
                            name: displayName ?? "Image", asset: generation.path,
                            definition: generation.definition,
                            transform: transform, opacity: 1, visible: true,
                            composition: "sourceOver",
                            effects: [])))
                let layer = WSSEditorIdentity.Layer(id: WSSLayerID(), effects: [])
                ids.layers.append(layer)
                selected = .layer(layer.id)
            }
            try await prepareImageCandidate(model, generation: generation)
            guard !closed, !interactionLocked, revision == state.workingRevision else {
                throw WSSImageImportError.stale
            }
            // No catalog/model/undo mutation until the complete candidate has prepared.
            try retainImageGeneration(generation)
            registerModelUndo(
                original,
                name: target == nil ? EditorText.addImage.text : EditorText.replaceImage.text)
            leaveTransformMode()
            installMutation(model, ids: ids, selected: selected)

        }
    }
    private func prepareImageCandidate(_ model: WSSSceneDocumentV1, generation: WSSImageGeneration)
        async throws
    {
        let used = state.sessionAssets.values.reduce(0) { $0 + $1.fingerprint.byteCount }
        guard generation.fingerprint.byteCount <= WSSImageImporter.stagingLimit - used else {
            throw WSSImageImportError.stagingBudget
        }
        var catalog = state.resourceCatalog
        guard catalog[generation.path] == nil else { throw WSSImageImportError.storage }
        catalog[generation.path] = generation.fingerprint
        var generations = state.sessionAssets
        generations[generation.path] = generation
        let basis = WSSProjectDiskBasis(
            identity: state.diskBasis.identity, manifest: state.diskBasis.manifest,
            assets: catalog)
        do {
            _ = try model.encoded()
            _ = try await imagePreparation.prepare(
                model, basis: basis, handle: project.handle, sessionAssets: generations)
        } catch let error as WSSSaveError { throw error } catch let error as WSSSceneError {
            if error == .decodedImageBudget {
                throw WSSImageImportError.decodedBudget
            }
            throw WSSImageImportError.incompatible
        } catch { throw WSSImageImportError.incompatible }
    }

    /// Which image of a Music Notes or text layer an import replaces.
    enum MusicNotesImage {
        case surface
        /// The picture of a custom relief pattern, which is chosen with it in one step.
        case pattern
    }

    func chooseMusicNotesImage(
        _ use: MusicNotesImage, _ id: WSSLayerID, texture: WSSNoteTexture? = nil,
        bundle: Bundle = .module
    ) async {
        guard permitsStructureEditing, !saving, selection?.layer == id,
            materialLayer(id) != nil, finishEditing()
        else { return }
        let revision = state.workingRevision
        do {
            let url: URL
            if let texture {
                url = try texture.url(in: bundle)
            } else {
                importingImage = true
                defer { importingImage = false }
                guard let selected = await chooseImageFile?() else { return }
                url = selected
            }
            guard !closed, !Task.isCancelled, selection?.layer == id,
                revision == state.workingRevision
            else { return }
            try await importMusicNotesImage(url, as: use, layer: id, texture: texture)
        } catch is CancellationError {
            return
        } catch {
            guard !closed else { return }
            await presentMessage?(
                EditorText.imageImportError.text, EditorErrorPresentation.message(error))
        }
    }

    func importMusicNotesImage(
        _ url: URL, as use: MusicNotesImage, layer id: WSSLayerID, texture: WSSNoteTexture? = nil
    ) async throws {
        guard permitsStructureEditing, finishEditing(), permitsStructureEditing,
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            var layer = materialLayer(id),
            use == .surface || layer.sharedRelief?.pattern != nil
        else { throw WSSImageImportError.stale }
        let targetSelection = selection
        let revision = state.workingRevision
        let session = state.sessionID
        importingImage = true
        beginResourceOperation()
        defer {
            endResourceOperation()
            importingImage = false
        }
        try await maintenance.withMutationAsync {
            let generation = try await imageImporter.load(
                url, remainingBudget: remainingImageStagingBudget)
            try Task.checkCancellation()
            guard !closed, state.sessionID == session, revision == state.workingRevision else {
                throw WSSImageImportError.stale
            }
            let original = state.workingModel
            var model = original
            let image = generation.definition
            let displayName = texture?.title() ?? url.lastPathComponent
            let name: String
            switch use {
            case .surface:
                name = WSSMusicNotesSurface.text(layer.surface == nil ? "add" : "replace")
                var surface = layer.surface ?? .init(image: image)
                surface.image = image
                surface.displayName = displayName
                surface.textureID = texture?.rawValue
                layer.surface = surface
            case .pattern:
                let old = layer.sharedRelief?.pattern?.picture
                name = WSSMusicNotesRelief.text(old == nil ? "addPicture" : "replacePicture")
                var picture = old ?? .init(image: image)
                picture.image = image
                picture.displayName = displayName
                picture.textureID = texture?.rawValue
                layer.sharedRelief?.pattern?.picture = picture
                if layer.sharedRelief?.pattern?.kind != .custom {
                    layer.sharedRelief?.pattern?.choose(.custom)
                }
            }
            model.layers[index].content = layer.content
            try await prepareImageCandidate(model, generation: generation)
            try Task.checkCancellation()
            guard !closed, !interactionLocked, state.sessionID == session,
                revision == state.workingRevision, selection == targetSelection,
                permitsDocumentChange()
            else {
                throw WSSImageImportError.stale
            }
            try retainImageGeneration(generation)
            registerModelUndo(original, name: name)
            installMutation(model, ids: nil, selected: nil)
        }
    }

    func changeMusicNotesSurface(
        _ id: WSSLayerID, name: String,
        change: (inout WSSMusicNotesSurface) -> Void
    ) throws {
        guard permitsStructureEditing, finishParameterInteractions(),
            var surface = materialLayer(id)?.surface
        else { return }
        let original = surface
        change(&surface)
        guard original.image == surface.image, original.displayName == surface.displayName,
            original.textureID == surface.textureID
        else { throw WSSImageImportError.stale }
        try setMusicNotesSurface(surface, layer: id, name: name)
    }

    func removeMusicNotesSurface(_ id: WSSLayerID, name: String) throws {
        guard permitsStructureEditing, finishEditing() else { return }
        try setMusicNotesSurface(nil, layer: id, name: name)
    }

    func beginMusicNotesIntensity(_ id: WSSLayerID) -> Bool {
        guard permitsStructureEditing, finishEditing(),
            let surface = materialLayer(id)?.surface
        else { return false }
        musicNotesIntensityDrag = (id, surface.intensity)
        return true
    }

    func setMusicNotesIntensity(_ id: WSSLayerID, percent: Double) throws {
        guard (0...100).contains(percent) else {
            throw WSSDocumentError.invalid("musicNotes.surface")
        }
        let drag = musicNotesIntensityDrag?.layer == id
        guard permitsStructureEditing, drag || finishParameterInteractions(),
            var surface = materialLayer(id)?.surface, surface.intensity * 100 != percent
        else { return }
        surface.intensity = percent / 100
        try setMusicNotesSurface(
            surface, layer: id, name: WSSMusicNotesSurface.text("changeIntensity"), undo: !drag)
    }

    func endMusicNotesIntensity() {
        guard let drag = musicNotesIntensityDrag else { return }
        musicNotesIntensityDrag = nil
        guard let index = identity.layers.firstIndex(where: { $0.id == drag.layer }),
            var layer = materialLayer(drag.layer), let surface = layer.surface,
            surface.intensity != drag.original
        else { return }
        layer.surface?.intensity = drag.original
        var before = state.workingModel
        before.layers[index].content = layer.content
        registerModelUndo(before, name: WSSMusicNotesSurface.text("changeIntensity"))
        objectWillChange.send()
    }

    func setMusicNotesSurface(
        _ parameter: WSSMusicNotesSurface.Parameter, value: Double, layer id: WSSLayerID
    ) throws {
        guard parameter.range.contains(value) else {
            throw WSSDocumentError.invalid("musicNotes.surface")
        }
        let drag = musicNotesSurfaceDrag.map { $0.layer == id && $0.parameter == parameter } == true
        guard permitsStructureEditing, drag || finishParameterInteractions(),
            var surface = materialLayer(id)?.surface, parameter.value(in: surface) != value
        else { return }
        parameter.set(value, in: &surface)
        try setMusicNotesSurface(
            surface, layer: id, name: WSSMusicNotesSurface.text(parameter.rawValue), undo: !drag)
    }

    func beginMusicNotesSurface(
        _ parameter: WSSMusicNotesSurface.Parameter, layer id: WSSLayerID
    ) -> Bool {
        guard permitsStructureEditing, finishEditing(), materialLayer(id)?.surface != nil else {
            return false
        }
        musicNotesSurfaceDrag = (id, parameter, state.workingModel)
        return true
    }

    func endMusicNotesSurface() {
        guard let drag = musicNotesSurfaceDrag else { return }
        musicNotesSurfaceDrag = nil
        guard drag.original != state.workingModel else { return }
        registerModelUndo(
            drag.original, name: WSSMusicNotesSurface.text(drag.parameter.rawValue))
        objectWillChange.send()
    }

    private func setMusicNotesSurface(
        _ surface: WSSMusicNotesSurface?, layer id: WSSLayerID, name: String, undo: Bool = true
    ) throws {
        guard let index = identity.layers.firstIndex(where: { $0.id == id }),
            var layer = materialLayer(id)
        else { return }
        layer.surface = surface
        var model = state.workingModel
        model.layers[index].content = layer.content
        try mutate(model, name: name, undo: undo)
    }
}

extension WSSSceneDocumentV1.Transform {
    init(center: [Float], size: [Float]) {
        self.center = center
        self.size = size
        scale = [1, 1]
        rotation = 0
    }
}
extension WSSSceneDocumentV1.Layer {
    init(image: WSSSceneDocumentV1.Image) { content = .image(image) }
}
