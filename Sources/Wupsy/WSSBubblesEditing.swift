import Foundation

/// Editor actions of the bubble layer.
extension WSSEditorDocument {
    func bubblesLayer(_ id: WSSLayerID) -> WSSBubblesLayer? {
        guard let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .bubbles(let layer) = state.workingModel.layers[index].content
        else { return nil }
        return layer
    }

    func modelAddingBubbles(_ preset: WSSBubblesConfiguration.MaterialPreset = .decorative)
        throws
        -> WSSSceneDocumentV1
    {
        var model = state.workingModel
        guard model.layers.count < 128 else { throw WSSImageImportError.layerLimit }
        model.layers.append(.init(content: .bubbles(.init(bubbles: .standard(preset)))))
        return model
    }

    /// A new layer gets a random seed here, at the moment the user creates it; the model's
    /// default stays fixed.
    func addBubbles(
        _ preset: WSSBubblesConfiguration.MaterialPreset = .decorative,
        seed: UInt32? = nil
    ) throws {
        // Not a default argument: that would be evaluated outside the main actor.
        let seed = seed ?? WSSSeedField.randomSeed()
        guard permitsStructureEditing, finishEditing(), permitsStructureEditing else { return }
        try maintenance.withMutation {
            var model = try modelAddingBubbles(preset)
            if case .bubbles(var layer) = model.layers[model.layers.count - 1].content {
                layer.bubbles.seed = seed
                model.layers[model.layers.count - 1].content = .bubbles(layer)
            }
            var ids = identity
            let id = WSSLayerID()
            ids.layers.append(.init(id: id, effects: []))
            try mutate(model, name: WSSBubblesText.title, ids: ids, selected: .layer(id))
        }
    }

    /// One change of a bubble layer with its own Undo step.
    func changeBubbles(
        _ id: WSSLayerID, name: String, change: (inout WSSBubblesConfiguration) throws -> Void
    ) throws {
        guard permitsStructureEditing, finishParameterInteractions(),
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .bubbles(var layer) = state.workingModel.layers[index].content
        else { return }
        try change(&layer.bubbles)
        try layer.validate()
        var model = state.workingModel
        model.layers[index].content = .bubbles(layer)
        try mutate(model, name: name)
        if fieldNotice != nil { fieldNotice = nil }
    }

    /// A change while a slider is dragged: the preview follows at once, and the whole drag is
    /// one Undo step that `endBubblesSlider` registers.
    func dragBubbles(
        _ id: WSSLayerID, name: String, change: (inout WSSBubblesConfiguration) throws -> Void
    ) throws {
        guard permitsStructureEditing,
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .bubbles(var layer) = state.workingModel.layers[index].content
        else { return }
        if bubblesSlider?.layer != id {
            endBubblesSlider()
            bubblesSlider = (id, state.workingModel, name)
        }
        try change(&layer.bubbles)
        try layer.validate()
        var model = state.workingModel
        model.layers[index].content = .bubbles(layer)
        try mutate(model, name: name, undo: false)
    }

    func endBubblesSlider() {
        guard let drag = bubblesSlider else { return }
        bubblesSlider = nil
        guard drag.original != state.workingModel else { return }
        registerModelUndo(drag.original, name: drag.name)
        objectWillChange.send()
    }

    /// The material changes the look and the refraction strength, never the source, motion,
    /// lifetime, burst or seed (see `WSSBubblesConfiguration.presetParameters`).
    func applyBubblesPreset(_ id: WSSLayerID, _ preset: WSSBubblesConfiguration.MaterialPreset)
        throws
    {
        try changeBubbles(id, name: WSSBubblesText.text("preset")) { $0.apply(preset) }
    }

    /// The most slots this layer can have beside the other bubble layers of the scene.
    func availableBubbleSlots(for id: WSSLayerID) -> Int {
        var others = 0
        for (index, layer) in state.workingModel.layers.enumerated()
        where identity.layers.indices.contains(index) && identity.layers[index].id != id {
            if case .bubbles(let bubbles) = layer.content { others += bubbles.bubbles.slots }
        }
        return max(0, WSSBubblesLayer.maximumSlotsPerScene - others)
    }

    /// A new valid seed that differs from the current one; nothing else changes.
    func rerollBubblesSeed(_ id: WSSLayerID) throws {
        // Like the other dice: commit an open typed value first.
        guard finishEditing() else { return }
        try changeBubbles(id, name: WSSBubblesText.text("seed")) {
            $0.seed = WSSSeedField.randomSeed(differingFrom: $0.seed)
        }
    }

    /// Image layers a bubble layer can refract: one entry for each distinct picture.
    var bubbleImageChoices: [(asset: String, title: String)] {
        var seen = Set<String>()
        var result: [(String, String)] = []
        for (index, layer) in state.workingModel.layers.enumerated() {
            guard case .image(let image) = layer.content, seen.insert(image.asset).inserted
            else { continue }
            result.append((image.asset, layerDisplayName(at: index)))
        }
        return result
    }

    func setBubblesRefraction(_ id: WSSLayerID, _ mode: WSSBubblesRefraction) throws {
        let choices = bubbleImageChoices
        try changeBubbles(id, name: WSSBubblesText.text("refractionMode")) {
            if mode == .image {
                if $0.refractionImage.map({ asset in choices.contains { $0.asset == asset } })
                    != true
                {
                    guard let first = choices.first else {
                        throw WSSBubblesEditError.needsImageLayer
                    }
                    $0.refractionImage = first.asset
                }
            }
            $0.refraction = mode
        }
    }
}

extension WSSBubblesConfiguration {
    /// The settings of a new layer with this preset, which a reset restores as well.
    static func standard(_ preset: MaterialPreset) -> Self {
        var configuration = Self()
        configuration.apply(preset)
        return configuration
    }

    /// The birth region as the rectangle the canvas frame edits; a session-only proxy, not
    /// part of the scene format. Sides beyond the transform's size limit use its scale.
    var regionTransform: WSSSceneDocumentV1.Transform {
        let sides = [regionWidth, regionHeight]
        let size = sides.map { min($0, 8192) }
        var transform = WSSSceneDocumentV1.Transform(
            center: [Float(regionX + regionWidth / 2), Float(regionY + regionHeight / 2)],
            size: size.map { Float($0) })
        transform.scale = [Float(sides[0] / size[0]), Float(sides[1] / size[1])]
        return transform
    }

    /// The region after a frame gesture, in hundredths of a scene pixel. A move keeps width
    /// and height exactly.
    func applyingRegion(_ t: WSSSceneDocumentV1.Transform, kind: WSSCanvasGesture.Kind) -> Self {
        let baseline = regionTransform
        guard t != baseline else { return self }
        func rounded(_ value: Double) -> Double { (value * 100).rounded() / 100 }
        var result = self
        if case .move = kind {
            result.regionX = rounded(regionX + Double(t.center[0] - baseline.center[0]))
            result.regionY = rounded(regionY + Double(t.center[1] - baseline.center[1]))
            return result
        }
        // Only the sides that the gesture moved change, so the opposite ones stay exact.
        func side(_ axis: Int, _ origin: Double, _ length: Double) -> (Double, Double) {
            guard t.center[axis] != baseline.center[axis] || t.scale[axis] != baseline.scale[axis]
            else { return (origin, length) }
            let wanted = Double(t.size[axis]) * Double(t.scale[axis])
            let low = rounded(Double(t.center[axis]) - wanted / 2)
            let high = rounded(Double(t.center[axis]) + wanted / 2)
            return (low, rounded(high - low))
        }
        (result.regionX, result.regionWidth) = side(0, regionX, regionWidth)
        (result.regionY, result.regionHeight) = side(1, regionY, regionHeight)
        return result
    }
}

extension WSSBubblesLayer {
    /// Whether the canvas offers a frame for this layer.
    var editsRegion: Bool { bubbles.source == .region }
    /// Whether the canvas offers a frame, a line or a point for this layer.
    var editsOnCanvas: Bool { editsRegion || bubbles.editsSourceHandles }
}

extension WSSSceneLayer {
    var hasBubblesSourceHandles: Bool {
        if case .bubbles(let layer) = self { return layer.bubbles.editsSourceHandles }
        return false
    }
}
