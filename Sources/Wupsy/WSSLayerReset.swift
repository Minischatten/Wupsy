import SwiftUI

// "Reset to Defaults" of a whole effect. Every effect starts again from the definition that
// also creates it and takes over only what the user made or chose for this one layer. Fog,
// Music Notes and text have their own reset with their own extent.

extension WSSRainEffect {
    func restored(canvas: WSSSceneDocumentV1.Canvas) throws -> Self {
        var fresh = try Self.standard(canvas: canvas)
        fresh.seed = seed
        return fresh
    }
}

extension WSSStormConfiguration {
    func restored(canvas: WSSSceneDocumentV1.Canvas) -> Self {
        var fresh = Self.standard(canvas: canvas)
        fresh.seed = seed
        return fresh
    }
}

extension WSSStarfieldConfiguration {
    func restored(canvas: WSSSceneDocumentV1.Canvas) -> Self {
        var fresh = Self.standard(canvas: canvas)
        fresh.seed = seed
        fresh.milkyWay.seed = milkyWay.seed
        return fresh
    }
}

extension WSSTrailConfiguration {
    func restored(canvas: WSSSceneDocumentV1.Canvas) -> Self {
        var fresh = Self.standard(canvas: canvas)
        fresh.seed = seed
        return fresh
    }
}

extension WSSBubblesConfiguration {
    /// The type stays: its values are the defaults, as for the single buttons.
    func restored() -> Self {
        var fresh = Self.standard(type)
        fresh.seed = seed
        fresh.refractionImage = refractionImage
        return fresh
    }
}

extension WSSMusicNotesDepth {
    /// The image and the drawn change points stay.
    func restored() -> Self {
        var fresh = Self(target: target)
        fresh.changes = changes
        return fresh
    }
}

extension WSSParticlesLayer {
    /// The source type stays, because another one would discard a drawn curve and what
    /// belongs to it. Its geometry goes back unless it is a curve in its frame.
    func restored(canvas: WSSSceneDocumentV1.Canvas) throws -> Self {
        var fresh = Self()
        fresh.visible = visible
        fresh.seed = seed
        if path != nil {
            fresh.source = source
            fresh.path?.direction = .forward
        } else {
            fresh.source = try .standard(.init(source), canvas: canvas)
        }
        if fresh.source.followsPath { fresh.depth = depth?.restored() }
        return fresh
    }
}

extension WSSParticlesLayer.Source {
    /// The geometry a source type starts with on this canvas.
    static func standard(
        _ kind: WSSParticlesSourceKind, canvas: WSSSceneDocumentV1.Canvas
    ) throws -> Self {
        try kind.source(
            replacing: .scene, canvas: SIMD2(Float(canvas.width), Float(canvas.height)))
    }
}

extension WSSSlimeLayer {
    /// A drawn curve stays with its frame, also in the modes that do not show it.
    func restored(canvas: WSSSceneDocumentV1.Canvas) -> Self {
        var fresh = Self.standard(canvas: canvas)
        fresh.visible = visible
        fresh.configuration.variationSeed = configuration.variationSeed
        fresh.configuration.cycleOffset = configuration.cycleOffset
        fresh.configuration.targetPuddle = configuration.targetPuddle
        fresh.flowRegion = flowRegion
        fresh.path = path
        fresh.path?.direction = .forward
        fresh.depth = depth?.restored()
        return fresh
    }
}

extension WSSSlimePuddleLayer {
    /// The painted areas stay stored. They are stretched over the rectangle, so with them the
    /// rectangle stays as well: another shape would distort the painting.
    func restored(canvas: WSSSceneDocumentV1.Canvas) -> Self {
        var fresh = Self.standard(canvas: canvas)
        fresh.visible = visible
        fresh.id = id
        fresh.configuration.seed = configuration.seed
        fresh.mask = mask
        fresh.drainMask = drainMask
        if mask != nil { fresh.transform = transform }
        return fresh
    }
}

extension WSSImageEffect {
    /// The mask, the painted directions and their area stay.
    func restored() -> Self {
        switch self {
        case .ripple(let ripple):
            var fresh = WSSRippleEffect()
            fresh.seed = ripple.seed
            fresh.mask = ripple.mask
            return .ripple(fresh)
        case .clouds(let clouds):
            var fresh = WSSCloudsEffect()
            fresh.seed = clouds.seed
            fresh.mask = clouds.mask
            return .clouds(fresh)
        case .flow(let flow):
            return .flow(WSSAddableEffect.standardFlow(map: flow.flowMap, region: flow.flowRegion))
        }
    }
}

extension WSSEditorDocument {
    /// All settings of the effect of a layer in one Undo step. A refusal changes nothing.
    func resetEffect(_ id: WSSLayerID) throws {
        guard permitsStructureEditing, finishEditing(),
            let index = identity.layers.firstIndex(where: { $0.id == id })
        else { return }
        let name = WSSEffectReset.title
        let canvas = state.workingModel.canvas
        switch state.workingModel.layers[index].content {
        case .rain(let layer):
            try installRain(layer.rain.effect.restored(canvas: canvas), at: index, name: name)
        case .storm(var layer):
            layer.storm = layer.storm.restored(canvas: canvas)
            var model = state.workingModel
            model.layers[index].content = .storm(layer)
            try mutate(model, name: name)
        case .starfield:
            try changeStarfield(id, name: name) {
                $0.starfield = $0.starfield.restored(canvas: canvas)
            }
        case .trail: try changeTrail(id, name: name) { $0 = $0.restored(canvas: canvas) }
        case .bubbles: try changeBubbles(id, name: name) { $0 = $0.restored() }
        case .particles:
            try changeParticles(id, name: name) { $0 = try $0.restored(canvas: canvas) }
            if fieldNotice?.layer == id { fieldNotice = nil }
        case .slime: try changeSlime(id, name: name) { $0 = $0.restored(canvas: canvas) }
        case .slimePuddle:
            try changeSlimePuddle(id, name: name) { $0 = $0.restored(canvas: canvas) }
        case .fog: try resetFog(id)
        case .musicNotes: try resetMusicNotes(id)
        case .text: try requestTextReset(id)
        // Its effects are reset one by one.
        case .image: break
        }
    }

    /// One effect of an image; the image and its other effects stay as they are.
    func resetImageEffect(_ effect: WSSEffectID, of id: WSSLayerID) throws {
        guard permitsStructureEditing, finishEditing(),
            let address = identity.address(id, effect: effect),
            case .image(var image) = state.workingModel.layers[address.layerIndex].content
        else { return }
        try image.effects[address.effectIndex].updateParameters { $0 = $0.restored() }
        var model = state.workingModel
        model.layers[address.layerIndex].content = .image(image)
        try mutate(model, name: WSSEffectReset.title)
    }

    /// The rotation stays switched on.
    func resetImageRotation(_ id: WSSLayerID) throws {
        guard permitsStructureEditing, finishEditing(),
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .image(var image) = state.workingModel.layers[index].content,
            image.animation != nil
        else { return }
        image.animation = .init()
        var model = state.workingModel
        model.layers[index].content = .image(image)
        try mutate(model, name: WSSEffectReset.title)
    }
}

/// The button at the end of an effect inspector.
struct WSSEffectResetButton: View {
    /// What else this effect keeps, beside the content every effect keeps.
    enum Keeps: String { case bubblesType, particlesSource, puddleFrame, rotation }

    let identifier: String
    var keeps: Keeps?
    let perform: (() throws -> Void) -> Void
    let reset: () throws -> Void

    private var help: String {
        let general = Localization.string(key: "editor.effect.resetHelp")
        guard let keeps else { return general }
        return general + " "
            + Localization.string(key: "editor.effect.resetKeeps." + keeps.rawValue)
    }

    var body: some View {
        Button(WSSEffectReset.title) { perform(reset) }
            .help(help)
            .accessibilityHint(help)
            .accessibilityIdentifier("wss." + identifier + ".resetAll")
    }
}
