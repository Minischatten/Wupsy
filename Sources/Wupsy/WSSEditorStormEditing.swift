import Foundation

extension WSSStormConfiguration {
    /// The settings of a new layer on this canvas, which a reset restores as well.
    static func standard(canvas: WSSSceneDocumentV1.Canvas) -> Self {
        var configuration = Self()
        configuration.x = Double(canvas.width) * 0.5
        configuration.y = Double(canvas.height) * 0.95
        configuration.length = max(1, Double(canvas.height) * 0.8)
        configuration.spread = min(120, Double(canvas.width) * 0.1)
        return configuration
    }
}

extension WSSEditorDocument {
    func stormLayer(_ id: WSSLayerID) -> WSSStormLayer? {
        guard let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .storm(let layer) = state.workingModel.layers[index].content
        else { return nil }
        return layer
    }
    func modelAddingStorm() throws -> WSSSceneDocumentV1 {
        var model = state.workingModel
        guard model.layers.count < 128 else { throw WSSImageImportError.layerLimit }
        model.layers.append(
            .init(content: .storm(.init(storm: .standard(canvas: model.canvas)))))
        _ = try model.explainingLimits { try model.encoded() }
        return model
    }
    func addStorm(seed: UInt32? = nil) throws {
        guard permitsStructureEditing, finishEditing(), permitsStructureEditing else { return }
        try maintenance.withMutation {
            var model = try modelAddingStorm()
            if let seed,
                case .storm(var layer) = model.layers[model.layers.count - 1].content
            {
                layer.storm.seed = seed
                model.layers[model.layers.count - 1].content = .storm(layer)
            }
            var ids = identity
            let id = WSSLayerID()
            ids.layers.append(.init(id: id, effects: []))
            try mutate(model, name: WSSStormText.title, ids: ids, selected: .layer(id))
            _ = activateTransformMode(id)
        }
    }
    func setStorm(_ parameter: WSSStormParameter, value: Double, layer id: WSSLayerID) throws {
        guard permitsStructureEditing,
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .storm(var layer) = state.workingModel.layers[index].content,
            parameter.value(layer.storm) != value
        else { return }
        endStormColorInteraction()
        endCanvasTransform()
        try parameter.apply(value, to: &layer.storm)
        var model = state.workingModel
        model.layers[index].content = .storm(layer)
        try mutate(model, name: parameter.title)
    }
    func renameStorm(_ id: WSSLayerID, name: String) throws {
        guard stormLayer(id) != nil else { return }
        try renameLayer(id, to: name)
    }
    func beginStormColorInteraction(_ layer: WSSLayerID, role: WSSStormColorRole = .bolt) {
        endStormColorInteraction()
        endCanvasTransform()
        stormColorDrag = (layer, state.workingModel)
        stormColorRole = role
    }
    func endStormColorInteraction() {
        guard let (_, before) = stormColorDrag else { return }
        let name = stormColorRole == .illumination ? WSSStormText.lightColor : WSSStormText.color
        stormColorDrag = nil
        stormColorRole = nil
        if before != state.workingModel { registerModelUndo(before, name: name) }
    }
    func setStormColor(
        _ color: WSSTrailColor, layer id: WSSLayerID,
        role: WSSStormColorRole = .bolt, undo: Bool = true
    ) throws {
        try applyStormColor(
            SIMD3(Double(color.r), Double(color.g), Double(color.b)), layer: id, role: role,
            undo: undo)
    }
    /// Writes the pasted components in the stored double precision, as one Undo step.
    func pasteStormColor(
        _ color: WSSClipboardColor, layer id: WSSLayerID, role: WSSStormColorRole = .bolt
    ) throws {
        guard finishParameterInteractions() else { return }
        let value = color.converted(to: .linearSRGB)
        try applyStormColor(
            SIMD3(value.red, value.green, value.blue), layer: id, role: role, undo: true)
    }
    private func applyStormColor(
        _ color: SIMD3<Double>, layer id: WSSLayerID, role: WSSStormColorRole, undo: Bool
    ) throws {
        guard permitsStructureEditing,
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .storm(var layer) = state.workingModel.layers[index].content
        else { return }
        if undo {
            endStormColorInteraction()
            endCanvasTransform()
        }
        switch role {
        case .bolt:
            layer.storm.red = color.x
            layer.storm.green = color.y
            layer.storm.blue = color.z
        case .illumination:
            layer.storm.illumination.red = color.x
            layer.storm.illumination.green = color.y
            layer.storm.illumination.blue = color.z
        }
        try layer.validate()
        var model = state.workingModel
        model.layers[index].content = .storm(layer)
        try mutate(
            model, name: role == .bolt ? WSSStormText.color : WSSStormText.lightColor, undo: undo)
    }

    private func changeStormLighting(
        _ id: WSSLayerID, name: String,
        change: (inout WSSStormConfiguration) throws -> Void
    ) throws {
        guard permitsStructureEditing else { return }
        endStormColorInteraction()
        endCanvasTransform()
        guard let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .storm(var layer) = state.workingModel.layers[index].content
        else { return }
        try change(&layer.storm)
        try layer.validate()
        var model = state.workingModel
        model.layers[index].content = .storm(layer)
        try mutate(model, name: name)
    }
    func setStormBoltEnabled(_ enabled: Bool, layer: WSSLayerID) throws {
        try changeStormLighting(layer, name: WSSStormText.boltEnabled) { $0.boltEnabled = enabled }
    }
    func setStormIlluminationEnabled(_ enabled: Bool, layer: WSSLayerID) throws {
        try changeStormLighting(layer, name: WSSStormText.lightEnabled) {
            $0.illumination.enabled = enabled
        }
    }
    func setStormIllumination(
        _ parameter: WSSStormIlluminationParameter, value: Double,
        layer: WSSLayerID
    ) throws {
        try changeStormLighting(layer, name: parameter.title) {
            try parameter.apply(value, to: &$0.illumination)
        }
    }

}
