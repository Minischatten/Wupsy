import Foundation

extension WSSStarfieldConfiguration {
    /// The settings of a new layer on this canvas, which a reset restores as well.
    static func standard(canvas: WSSSceneDocumentV1.Canvas) -> Self {
        var configuration = Self()
        configuration.width = Double(canvas.width)
        configuration.height = Double(canvas.height)
        return configuration
    }
}

extension WSSEditorDocument {
    func starfieldLayer(_ id: WSSLayerID) -> WSSStarfieldLayer? {
        guard let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .starfield(let layer) = state.workingModel.layers[index].content
        else { return nil }
        return layer
    }
    /// The stars and the Milky Way have independent seeds; without one the default stays.
    func addStarfield(seed: UInt32? = nil, milkyWaySeed: UInt32? = nil) throws {
        guard permitsStructureEditing, finishEditing(), permitsStructureEditing else { return }
        try maintenance.withMutation {
            var model = try modelAddingStarfield()
            if case .starfield(var layer) = model.layers[model.layers.count - 1].content {
                if let seed { layer.starfield.seed = seed }
                if let milkyWaySeed { layer.starfield.milkyWay.seed = milkyWaySeed }
                model.layers[model.layers.count - 1].content = .starfield(layer)
            }
            var ids = identity
            let id = WSSLayerID()
            ids.layers.append(.init(id: id, effects: []))
            try mutate(model, name: WSSStarfieldText.title, ids: ids, selected: .layer(id))
            _ = activateTransformMode(id)
        }
    }
    func modelAddingStarfield() throws -> WSSSceneDocumentV1 {
        var model = state.workingModel
        guard model.layers.count < 128 else { throw WSSImageImportError.layerLimit }
        model.layers.append(
            .init(content: .starfield(.init(starfield: .standard(canvas: model.canvas)))))
        _ = try model.explainingLimits { try model.encoded() }
        return model
    }
    func changeStarfield(
        _ id: WSSLayerID, name: String, undo: Bool = true,
        change: (inout WSSStarfieldLayer) throws -> Void
    ) throws {
        guard permitsStructureEditing else { return }
        if undo { guard finishParameterInteractions() else { return } }
        guard let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .starfield(var layer) = state.workingModel.layers[index].content
        else { return }
        try change(&layer)
        try layer.validate()
        var model = state.workingModel
        model.layers[index].content = .starfield(layer)
        if model != state.workingModel { try mutate(model, name: name, undo: undo) }
    }
    func setStarfield(_ parameter: WSSStarfieldParameter, value: Double, layer: WSSLayerID) throws {
        try changeStarfield(layer, name: parameter.title) {
            try parameter.apply(value, to: &$0.starfield)
        }
    }
    func beginStarfieldColorInteraction(_ layer: WSSLayerID, role: WSSStarfieldColorRole = .stars) {
        guard finishEditing() else { return }
        starfieldColorDrag = (layer, state.workingModel)
        starfieldColorRole = role
    }
    func endStarfieldColorInteraction() {
        guard let (_, before) = starfieldColorDrag else { return }
        let key = starfieldColorRole == .stars ? "color" : "milkyWay.color"
        starfieldColorRole = .stars
        starfieldColorDrag = nil
        if before != state.workingModel {
            registerModelUndo(before, name: WSSStarfieldText.text(key))
        }
    }
    func setStarfieldColor(
        _ color: WSSTrailColor, layer: WSSLayerID, role: WSSStarfieldColorRole = .stars,
        undo: Bool = true
    ) throws {
        try changeStarfield(
            layer, name: WSSStarfieldText.text(role == .stars ? "color" : "milkyWay.color"),
            undo: undo
        ) {
            if role == .stars {
                $0.starfield.red = Double(color.r)
                $0.starfield.green = Double(color.g)
                $0.starfield.blue = Double(color.b)
            } else {
                $0.starfield.milkyWay.red = Double(color.r)
                $0.starfield.milkyWay.green = Double(color.g)
                $0.starfield.milkyWay.blue = Double(color.b)
            }
        }
    }
    /// Writes the pasted components in the stored double precision, as one Undo step.
    func pasteStarfieldColor(
        _ color: WSSClipboardColor, layer: WSSLayerID, role: WSSStarfieldColorRole = .stars
    ) throws {
        let value = color.converted(to: .linearSRGB)
        try changeStarfield(
            layer, name: WSSStarfieldText.text(role == .stars ? "color" : "milkyWay.color")
        ) {
            if role == .stars {
                $0.starfield.red = value.red
                $0.starfield.green = value.green
                $0.starfield.blue = value.blue
            } else {
                $0.starfield.milkyWay.red = value.red
                $0.starfield.milkyWay.green = value.green
                $0.starfield.milkyWay.blue = value.blue
            }
        }
    }
}

extension WSSEditorDocument {
    func setShootingStars(_ parameter: WSSShootingStarParameter, value: Double, layer: WSSLayerID)
        throws
    {
        try changeStarfield(layer, name: parameter.title) {
            try parameter.apply(value, to: &$0.starfield.shootingStars)
        }
    }
    func setShootingStarsEnabled(_ enabled: Bool, layer: WSSLayerID) throws {
        try changeStarfield(layer, name: WSSStarfieldText.text("shootingStars.enabled")) {
            $0.starfield.shootingStars.enabled = enabled
        }
    }
}

extension WSSEditorDocument {
    func setShootingStarsDisplayValue(
        _ parameter: WSSShootingStarParameter, value: Double, layer: WSSLayerID
    ) throws {
        try changeStarfield(layer, name: parameter.title) {
            try parameter.applyDisplayValue(value, to: &$0.starfield.shootingStars)
        }
    }
    func selectShootingStarDirection(_ direction: WSSShootingStarDirection, layer: WSSLayerID)
        throws
    {
        // This is an explicit button action, unlike a numeric field's commit.
        // Validate/resign any draft first so it cannot overwrite the chosen arrow later.
        guard permitsStructureEditing, finishEditing() else { return }
        try setShootingStars(.direction, value: direction.rawValue, layer: layer)
    }
}
