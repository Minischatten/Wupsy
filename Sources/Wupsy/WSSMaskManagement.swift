import Foundation
import ImageIO
import UniformTypeIdentifiers

enum WSSMaskAction: String, CaseIterable {
    case create = "Create Mask"
    case replace = "Import Mask…"
    case remove = "Remove Mask"
    case clear = "Clear Mask"
    case fill = "Fill Mask"
    var title: String { localizedTitle() }
    func localizedTitle(language: String? = nil) -> String {
        switch self {
        case .create: return EditorText.maskCreate.localized(language: language)
        case .replace: return EditorText.maskImport.localized(language: language)
        case .remove: return EditorText.maskRemove.localized(language: language)
        case .clear: return EditorText.maskClear.localized(language: language)
        case .fill: return EditorText.maskFill.localized(language: language)
        }
    }
}

extension WSSEditorDocument {
    var maskManagementTarget: WSSMaskTarget? {
        guard !closed else { return nil }
        return snapshot.maskManagementTarget
    }
    func canManageMask(_ action: WSSMaskAction) -> Bool {
        guard permitsStructureEditing, !saving, let target = maskManagementTarget else {
            return false
        }
        // A custom puddle shape cannot be without its mask.
        if target.slot == .puddle && action == .remove { return false }
        // The drain opening is painted, cleared and removed; it has no import or fill.
        if target.slot == .puddleDrain {
            switch action {
            case .create: return selectedMaskTarget == nil
            case .clear, .remove: return selectedMaskTarget != nil
            case .replace, .fill: return false
            }
        }
        switch action {
        case .create: return selectedMaskTarget == nil
        case .replace: return true
        case .remove, .clear, .fill: return selectedMaskTarget != nil
        }
    }
    func performMaskAction(_ action: WSSMaskAction) async {
        if !closed, !interactionLocked, finishInputInteractions() == .rejected {
            await presentBlockedResourceAction?()
            return
        }
        do {
            if action == .replace {
                await chooseMaskReplacement()
            } else {
                try await manageMask(action)
            }
        } catch {
            guard !closed else { return }
            await presentMessage?(
                EditorText.maskChangeError.text, EditorErrorPresentation.message(error))
        }
    }
    func chooseMaskReplacement() async {
        try? await maintenance.withMutationAsync {

            guard canManageMask(.replace), finishEditing(), let target = maskManagementTarget else {
                return
            }
            let revision = state.workingRevision
            // Use the same import exclusion as the image picker and native commands.
            importingImage = true
            let url = await chooseMaskFile?()
            importingImage = false
            guard let url else { return }
            do {
                guard revision == state.workingRevision, maskManagementTarget == target else {
                    throw WSSMaskError.stale
                }
                try await manageMask(.replace, file: url)
            } catch {
                guard !closed else { return }
                await presentMessage?(
                    EditorText.maskImportError.text, EditorErrorPresentation.message(error))
            }

        }
    }
    func manageMask(_ action: WSSMaskAction, file: URL? = nil, capturedInput: Bool = false)
        async throws
    {
        try await reportingMaskFailure(.manage) {

            let ownedPreparation =
                capturedInput && action == .create && !closed
                && !interactionLocked && !saving && !saveAsBusy && !importingImage
                && selectedMaskTarget == nil
                && maskManagementTarget.map {
                    maskCanvas.ownsSourcePreparation($0, revision: state.workingRevision)
                } == true
            guard
                ownedPreparation
                    || (!capturedInput && canManageMask(action) && finishEditing()
                        && canManageMask(action)),
                let target = maskManagementTarget
            else { throw WSSMaskError.stale }
            beginResourceOperation()
            defer { endResourceOperation() }
            try Task.checkCancellation()
            let context = try snapshot.maskContext(target)
            let before = state.workingModel
            let revision = state.workingRevision
            let worker = WSSMaskPreparation()
            interactionLocked = true
            defer { interactionLocked = false }
            let bitmap: WSSMaskBitmap?
            switch action {
            case .remove: bitmap = nil
            case .replace:
                guard let file else { throw WSSMaskError.invalid }
                let imported = try await worker.importMask(file)
                bitmap =
                    target.slot == .bubbleSource
                    ? try WSSBubblesMaskDistribution.fitted(imported, canvas: context.size)
                    : imported
            case .create where target.slot == .puddleDrain:
                // The opening lies on the grid of the material area.
                guard case .slimePuddle(let puddle) = before.layers[context.layerIndex].content,
                    let mask = puddle.mask
                else { throw WSSMaskError.stale }
                bitmap = try WSSMaskBitmap(
                    width: mask.width, height: mask.height, uvScale: SIMD2(1, 1),
                    pixels: Data(count: mask.width * mask.height))
            case .create:
                bitmap = try await worker.uniformMask(
                    size: target.slot.newMaskSize(context.size), value: target.slot.initialValue)
            case .clear, .fill:
                let resolved = try resolveMaskTarget(target)
                let current = try await worker.read(
                    resolved, model: before, handle: project.handle,
                    generations: state.sessionAssets, basis: state.diskBasis)
                let value: UInt8 = action == .clear ? 0 : 255
                guard !current.pixels.allSatisfy({ $0 == value }) else { return }
                let area =
                    target.slot == .puddle
                    ? try WSSSlimePuddlePaintArea.renewed(
                        current, size: SIMD2(context.size[0], context.size[1]))
                    : current
                bitmap = try WSSMaskBitmap(
                    width: area.width, height: area.height, uvScale: area.uvScale,
                    pixels: Data(repeating: value, count: area.pixels.count))
            }
            var generation: WSSImageGeneration?
            if let bitmap {
                let used = state.sessionAssets.values.reduce(0) { $0 + $1.fingerprint.byteCount }
                generation = try await worker.generation(
                    bitmap, remainingBudget: WSSImageImporter.stagingLimit - used)
            }
            // A new grid of the material area takes the drain opening along.
            var companion: WSSDrainCompanion?
            if let bitmap, let generation, target.slot == .puddle {
                companion = try await companionDrain(
                    layerIndex: context.layerIndex, newMask: bitmap, worker: worker,
                    model: before,
                    remaining: WSSImageImporter.stagingLimit
                        - state.sessionAssets.values.reduce(0) { $0 + $1.fingerprint.byteCount }
                        - generation.fingerprint.byteCount)
            }
            let model = try snapshot.settingMask(
                generation.flatMap { bitmap?.definition(path: $0.path) }, target: target,
                drain: companion?.definition)
            var catalog = state.resourceCatalog
            var generations = state.sessionAssets
            if let generation {
                catalog[generation.path] = generation.fingerprint
                generations[generation.path] = generation
            }
            if let companion {
                catalog[companion.generation.path] = companion.generation.fingerprint
                generations[companion.generation.path] = companion.generation
            }
            let basis = WSSProjectDiskBasis(
                identity: state.diskBasis.identity,
                manifest: state.diskBasis.manifest, assets: catalog)
            do {
                _ = try model.encoded()
                _ = try await imagePreparation.prepare(
                    model, basis: basis, handle: project.handle, sessionAssets: generations)
            } catch let error where !(error is CancellationError) {
                throw model.exceededEditorLimit ?? error
            }
            try Task.checkCancellation()
            guard !closed, revision == state.workingRevision, maskManagementTarget == target,
                !capturedInput || maskCanvas.ownsSourcePreparation(target, revision: revision)
            else { throw WSSMaskError.stale }
            if let generation {
                try retainImageGenerations([generation] + (companion.map { [$0.generation] } ?? []))
            }
            registerModelUndo(before, name: action.title)
            installMutation(model, ids: nil, selected: nil)

        }
    }
}

/// The drain opening of a puddle on the new grid of its material area.
struct WSSDrainCompanion {
    let definition: WSSNativeImageDefinition
    let generation: WSSImageGeneration
}

extension WSSEditorDocument {
    /// The drain mask stretched over the same rectangle when the material area gets other
    /// pixel dimensions (a first import, or an empty area renewed at its size). Nil when
    /// both already share one grid or there is no opening.
    func companionDrain(
        layerIndex: Int, newMask: WSSMaskBitmap, worker: WSSMaskPreparation,
        model: WSSSceneDocumentV1, remaining: Int
    ) async throws -> WSSDrainCompanion? {
        guard case .slimePuddle(let puddle) = model.layers[layerIndex].content,
            let drain = puddle.drainMask,
            drain.width != newMask.width || drain.height != newMask.height
        else { return nil }
        let target = WSSMaskTarget(
            sessionID: state.sessionID, layerID: identity.layers[layerIndex].id,
            slot: .puddleDrain)
        let current = try await worker.read(
            resolveMaskTarget(target), model: model, handle: project.handle,
            generations: state.sessionAssets, basis: state.diskBasis)
        let stretched = try WSSSlimePuddlePaintArea.stretched(
            current, width: newMask.width, height: newMask.height)
        let generation = try await worker.generation(stretched, remainingBudget: remaining)
        return WSSDrainCompanion(
            definition: stretched.definition(path: generation.path), generation: generation)
    }

    /// A maintained mask mutation whose original error is logged before it is passed on.
    func reportingMaskFailure(
        _ operation: WSSMaskDiagnostics.Operation, _ body: () async throws -> Void
    ) async throws {
        do { try await maintenance.withMutationAsync(body) } catch {
            WSSMaskDiagnostics.report(operation, error)
            throw error
        }
    }
}

extension WSSMaskPreparation {
    // Local logical dimensions, independent of window zoom, screen density and layer scale.
    // Proportional downscaling only when the existing scalar limits require it.
    static func blackMaskDimensions(size: [Float]) throws -> (width: Int, height: Int) {
        guard size.count == 2, size.allSatisfy({ $0.isFinite && $0 > 0 }) else {
            throw WSSMaskError.invalid
        }
        let w = ceil(Double(size[0]))
        let h = ceil(Double(size[1]))
        let factor = min(1, 8192 / max(w, h), sqrt(Double(32 * 1024 * 1024) / (w * h)))
        let width = max(1, Int(floor(w * factor)))
        let height = max(1, Int(floor(h * factor)))
        return (width, height)
    }
    func blackMask(size: [Float]) throws -> WSSMaskBitmap {
        try uniformMask(size: size, value: 0)
    }
    static func blackMaskBitmap(size: [Float]) throws -> WSSMaskBitmap {
        try uniformMaskBitmap(size: size, value: 0)
    }
    func uniformMask(size: [Float], value: UInt8) throws -> WSSMaskBitmap {
        try Self.uniformMaskBitmap(size: size, value: value)
    }
    static func uniformMaskBitmap(size: [Float], value: UInt8) throws -> WSSMaskBitmap {
        let dimensions = try Self.blackMaskDimensions(size: size)
        return try WSSMaskBitmap(
            width: dimensions.width, height: dimensions.height, uvScale: SIMD2(1, 1),
            pixels: Data(repeating: value, count: dimensions.width * dimensions.height))
    }
    func importMask(_ url: URL) throws -> WSSMaskBitmap {
        try Task.checkCancellation()
        let bytes = try WSSAssetIO.read(
            root: url.deletingLastPathComponent(), path: url.lastPathComponent,
            limit: WSSImageImporter.inputLimit)
        let ext = url.pathExtension.lowercased()
        guard
            let source = CGImageSourceCreateWithData(
                bytes as CFData,
                [kCGImageSourceShouldCache: false] as CFDictionary),
            let type = CGImageSourceGetType(source) as String?,
            (type == UTType.png.identifier && ext == "png")
                || (type == UTType.jpeg.identifier && ["jpg", "jpeg"].contains(ext)),
            CGImageSourceGetCount(source) == 1,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int,
            CGImageSourceGetStatus(source) == .statusComplete
        else { throw WSSMaskError.invalid }
        try WSSImageImporter.validateDimensions(width, height)
        return try WSSMaskBitmap(
            WSSMaskAsset.decode(bytes, width: width, height: height, uvScale: SIMD2(1, 1)))
    }
}

extension WSSEditorDocument.Snapshot {
    var maskManagementTarget: WSSMaskTarget? {
        if case .layer(let layer) = selection,
            identity.layers.count == state.workingModel.layers.count,
            let index = identity.layers.firstIndex(where: { $0.id == layer })
        {
            switch state.workingModel.layers[index].content {
            case .rain:
                return WSSMaskTarget(sessionID: state.sessionID, layerID: layer, slot: .rain)
            case .slimePuddle(let puddle) where puddle.shape == .custom:
                return WSSMaskTarget(
                    sessionID: state.sessionID, layerID: layer,
                    slot: drainEditLayer == layer ? .puddleDrain : .puddle)
            case .fog: return WSSMaskTarget(sessionID: state.sessionID, layerID: layer, slot: .fog)
            case .bubbles(let bubbles) where bubbles.bubbles.source == .mask:
                return WSSMaskTarget(
                    sessionID: state.sessionID, layerID: layer, slot: .bubbleSource)
            default: return nil
            }
        }
        guard case .effect(let layer, let effect) = selection,
            let address = identity.checkedAddress(
                in: state.workingModel, layer: layer, effect: effect),
            case .image(let image) = state.workingModel.layers[address.layerIndex].content,
            let slot = image.effects[address.effectIndex].scalarMaskSlot
        else { return nil }
        return WSSMaskTarget(
            sessionID: state.sessionID, layerID: layer, effectID: effect, slot: slot)
    }
}
