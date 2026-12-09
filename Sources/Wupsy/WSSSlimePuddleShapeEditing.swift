import Foundation
import simd

/// A side of the puddle's own rectangle; it turns with the puddle.
enum WSSSlimePuddleSide: String, CaseIterable {
    case left, right, top, bottom

    var isHorizontal: Bool { self == .left || self == .right }
}

/// Room added to a paint area. Existing material keeps its place and size in the
/// scene: whole empty mask pixels are added and the rectangle grows with them.
enum WSSSlimePuddlePaintArea {
    /// A new paint area over a rectangle in scene pixels, at the resolution of
    /// the generated contour: one mask pixel per scene pixel, at most 1024.
    static func empty(size: SIMD2<Float>) throws -> WSSMaskBitmap {
        let resolution = min(1, Float(WSSSlimePuddleField.maximumSide) / max(size.x, size.y))
        let width = max(1, Int((size.x * resolution).rounded()))
        let height = max(1, Int((size.y * resolution).rounded()))
        return try WSSMaskBitmap(
            width: width, height: height, uvScale: SIMD2(repeating: 1),
            pixels: Data(count: width * height))
    }

    /// A paint area without material gets the resolution of its current size,
    /// so that enlarging an empty area does not leave it coarse.
    static func renewed(_ mask: WSSMaskBitmap, size: SIMD2<Float>) throws -> WSSMaskBitmap {
        guard !mask.hasMaterial else { return mask }
        let fresh = try empty(size: size)
        return mask.width == fresh.width && mask.height == fresh.height ? mask : fresh
    }

    /// The same coverage over the same rectangle at other pixel dimensions: the maximum
    /// of the covered source pixels, so a thin opening survives a coarser grid.
    static func stretched(_ mask: WSSMaskBitmap, width: Int, height: Int) throws
        -> WSSMaskBitmap
    {
        guard mask.width != width || mask.height != height else { return mask }
        var data = [UInt8](repeating: 0, count: width * height)
        mask.pixels.withUnsafeBytes { (source: UnsafeRawBufferPointer) in
            for y in 0..<height {
                let y0 = y * mask.height / height
                let y1 = max(y0 + 1, ((y + 1) * mask.height + height - 1) / height)
                for x in 0..<width {
                    let x0 = x * mask.width / width
                    let x1 = max(x0 + 1, ((x + 1) * mask.width + width - 1) / width)
                    var best: UInt8 = 0
                    for yy in y0..<min(y1, mask.height) {
                        for xx in x0..<min(x1, mask.width) {
                            best = max(best, source[yy * mask.width + xx])
                        }
                    }
                    data[y * width + x] = best
                }
            }
        }
        return try WSSMaskBitmap(
            width: width, height: height, uvScale: mask.uvScale, pixels: Data(data))
    }

    /// The same room added to a mask of the same size, so that both masks stay one grid.
    static func padded(
        _ mask: WSSMaskBitmap, like grown: WSSMaskBitmap, original: WSSMaskBitmap,
        side: WSSSlimePuddleSide
    ) throws -> WSSMaskBitmap {
        precondition(mask.width == original.width && mask.height == original.height)
        let offsetX = side == .left ? grown.width - original.width : 0
        let offsetY = side == .top ? grown.height - original.height : 0
        var data = [UInt8](repeating: 0, count: grown.width * grown.height)
        mask.pixels.withUnsafeBytes { (source: UnsafeRawBufferPointer) in
            for y in 0..<mask.height {
                for x in 0..<mask.width {
                    data[(y + offsetY) * grown.width + x + offsetX] = source[y * mask.width + x]
                }
            }
        }
        return try WSSMaskBitmap(
            width: grown.width, height: grown.height, uvScale: mask.uvScale, pixels: Data(data))
    }

    static func extended(
        _ layer: WSSSlimePuddleLayer, mask: WSSMaskBitmap, side: WSSSlimePuddleSide,
        by amount: Float
    ) throws -> (layer: WSSSlimePuddleLayer, mask: WSSMaskBitmap) {
        let transform = try layer.nativeTransform()
        let axis = side.isHorizontal ? 0 : 1
        let pixels = side.isHorizontal ? mask.width : mask.height
        let shown = layer.size[axis]
        // Scene pixels per mask pixel, which the extension keeps.
        let step = shown / Float(pixels)
        guard amount.isFinite, amount > 0 else { throw WSSSlimePuddleError.paintArea }
        let room = min(
            Float(WSSSlimePuddleLayer.maximumMaskSide - pixels),
            ((WSSSlimePuddleLayer.sizeRange.upperBound - shown) / step + 0.001).rounded(.down))
        let added = Int(max(0, min((amount / step - 0.001).rounded(.up), room)))
        guard added > 0 else { throw WSSSlimePuddleError.paintArea }
        let width = mask.width + (side.isHorizontal ? added : 0)
        let height = mask.height + (side.isHorizontal ? 0 : added)
        // Row 0 is the top of the puddle.
        let offsetX = side == .left ? added : 0
        let offsetY = side == .top ? added : 0
        var data = [UInt8](repeating: 0, count: width * height)
        mask.pixels.withUnsafeBytes { (source: UnsafeRawBufferPointer) in
            for y in 0..<mask.height {
                for x in 0..<mask.width {
                    data[(y + offsetY) * width + x + offsetX] = source[y * mask.width + x]
                }
            }
        }
        var result = layer
        let size = Float(pixels + added) * step
        result.transform.size[axis] = size / result.transform.scale[axis]
        let direction = simd_normalize(side.isHorizontal ? transform.axisX : transform.axisY)
        let sign: Float = side == .right || side == .top ? 1 : -1
        let center = transform.center + direction * (sign * Float(added) * step / 2)
        result.transform.center = [center.x, center.y]
        return (
            result,
            try WSSMaskBitmap(
                width: width, height: height, uvScale: mask.uvScale, pixels: Data(data))
        )
    }
}

extension WSSEditorDocument {
    /// The puddle whose empty paint area can still be placed while it is painted.
    var brushFrameLayer: WSSLayerID? {
        guard paintBrushEnabled, let id = selection?.layer, maskCanvas.showsShapeFrame(id)
        else { return nil }
        return id
    }

    /// The first custom shape starts empty with the brush on, so painting can
    /// begin at once. Both shapes keep their data while the other one shows.
    func setSlimePuddleShape(_ id: WSSLayerID, _ shape: WSSSlimePuddleShapeMode) async throws {
        guard let current = slimePuddleLayer(id), current.shape != shape else { return }
        let name = WSSSlimePuddleText.text("shapeMode")
        guard shape == .custom, current.mask == nil else {
            guard finishEditing() else { return }
            try changeSlimePuddle(id, name: name) { $0.shape = shape }
            return
        }
        try await replaceSlimePuddleMask(id, name: name) { layer, _, _ in
            var result = layer
            result.shape = .custom
            return (result, try WSSSlimePuddlePaintArea.empty(size: layer.size), nil)
        }
        guard slimePuddleLayer(id)?.shape == .custom, selection == .layer(id) else { return }
        maskCanvas.setBrush(true)
    }

    func extendSlimePuddlePaintArea(
        _ id: WSSLayerID, side: WSSSlimePuddleSide, by amount: Float
    ) async throws {
        guard slimePuddleLayer(id)?.shape == .custom else { return }
        try await replaceSlimePuddleMask(
            id, name: WSSSlimePuddleText.text("extendPaintArea")
        ) { layer, current, drain in
            guard let current else { throw WSSMaskError.stale }
            let renewed = try WSSSlimePuddlePaintArea.renewed(current, size: layer.size)
            let grown = try WSSSlimePuddlePaintArea.extended(
                layer, mask: renewed, side: side, by: amount)
            // The opening grows with the material area, on the same grid and the same side.
            let opening = try drain.map {
                try WSSSlimePuddlePaintArea.padded(
                    WSSSlimePuddlePaintArea.stretched(
                        $0, width: renewed.width, height: renewed.height),
                    like: grown.mask, original: renewed, side: side)
            }
            return (grown.layer, grown.mask, opening)
        }
    }

    // One undo step for a new mask together with the layer values it belongs to.
    private func replaceSlimePuddleMask(
        _ id: WSSLayerID, name: String,
        make: (WSSSlimePuddleLayer, WSSMaskBitmap?, WSSMaskBitmap?) throws -> (
            WSSSlimePuddleLayer, WSSMaskBitmap, WSSMaskBitmap?
        )
    ) async throws {
        try await reportingMaskFailure(.shape) {
            guard permitsStructureEditing, !saving, finishEditing(), permitsStructureEditing,
                let index = identity.layers.firstIndex(where: { $0.id == id }),
                case .slimePuddle(let layer) = state.workingModel.layers[index].content
            else { return }
            beginResourceOperation()
            defer { endResourceOperation() }
            interactionLocked = true
            defer { interactionLocked = false }
            let before = state.workingModel
            let revision = state.workingRevision
            let worker = WSSMaskPreparation()
            var current: WSSMaskBitmap?
            if layer.shape == .custom {
                let target = WSSMaskTarget(
                    sessionID: state.sessionID, layerID: id, slot: .puddle)
                current = try await worker.read(
                    resolveMaskTarget(target), model: before, handle: project.handle,
                    generations: state.sessionAssets, basis: state.diskBasis)
            }
            var drain: WSSMaskBitmap?
            if layer.shape == .custom, layer.drainMask != nil {
                let target = WSSMaskTarget(
                    sessionID: state.sessionID, layerID: id, slot: .puddleDrain)
                drain = try await worker.read(
                    resolveMaskTarget(target), model: before, handle: project.handle,
                    generations: state.sessionAssets, basis: state.diskBasis)
            }
            var (result, bitmap, grownDrain) = try make(layer, current, drain)
            let used = state.sessionAssets.values.reduce(0) { $0 + $1.fingerprint.byteCount }
            let generation = try await worker.generation(
                bitmap, remainingBudget: WSSImageImporter.stagingLimit - used)
            result.mask = bitmap.definition(path: generation.path)
            var catalog = state.resourceCatalog
            catalog[generation.path] = generation.fingerprint
            var generations = state.sessionAssets
            generations[generation.path] = generation
            var drainGeneration: WSSImageGeneration?
            if let grownDrain {
                let second = try await worker.generation(
                    grownDrain,
                    remainingBudget: WSSImageImporter.stagingLimit - used
                        - generation.fingerprint.byteCount)
                result.drainMask = grownDrain.definition(path: second.path)
                catalog[second.path] = second.fingerprint
                generations[second.path] = second
                drainGeneration = second
            }
            try result.validate()
            var model = before
            model.layers[index].content = .slimePuddle(result)
            let basis = WSSProjectDiskBasis(
                identity: state.diskBasis.identity, manifest: state.diskBasis.manifest,
                assets: catalog)
            _ = try model.encoded()
            _ = try await imagePreparation.prepare(
                model, basis: basis, handle: project.handle, sessionAssets: generations)
            guard !closed, revision == state.workingRevision else { throw WSSMaskError.stale }
            try retainImageGenerations([generation] + (drainGeneration.map { [$0] } ?? []))
            registerModelUndo(before, name: name)
            installMutation(model, ids: nil, selected: nil)
        }
    }
}
