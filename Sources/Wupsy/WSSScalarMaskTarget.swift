import Foundation

// One scalar-mask address for image effects and independently composed scene layers.
// Geometry always presents top-left mask UV, including lower-left scene regions.
struct WSSScalarMaskContext {
    let layerIndex: Int
    let effectIndex: Int?
    let transform: WSSImageTransform
    let size: [Float]
    let path: String?
    let definition: WSSNativeImageDefinition?
}

extension WSSSceneDocumentV1 {
    var fogMaskSize: [Float] { [Float(canvas.width), Float(canvas.height)] }
}

extension WSSEditorDocument.Snapshot {
    func maskContext(_ target: WSSMaskTarget) throws -> WSSScalarMaskContext {
        guard target.sessionID == state.sessionID,
            identity.layers.count == state.workingModel.layers.count,
            let index = identity.layers.firstIndex(where: { $0.id == target.layerID })
        else { throw WSSMaskError.stale }
        switch (target.location, state.workingModel.layers[index].content) {
        case (.imageEffect(let id), .image(let image)):
            guard
                let address = identity.checkedAddress(
                    in: state.workingModel, layer: target.layerID, effect: id),
                image.effects[address.effectIndex].scalarMaskSlot == target.slot
            else { throw WSSMaskError.stale }
            let effect = image.effects[address.effectIndex]
            return WSSScalarMaskContext(
                layerIndex: index, effectIndex: address.effectIndex,
                transform: try image.transform.native(), size: image.transform.size,
                path: effect.maskPath, definition: effect.maskDefinition)
        case (.layer, .slimePuddle(let puddle)) where target.slot == .puddle:
            guard puddle.shape == .custom else { throw WSSMaskError.stale }
            return WSSScalarMaskContext(
                layerIndex: index, effectIndex: nil,
                transform: try puddle.nativeTransform(), size: [puddle.size.x, puddle.size.y],
                path: puddle.mask?.asset, definition: puddle.mask)
        case (.layer, .slimePuddle(let puddle)) where target.slot == .puddleDrain:
            guard puddle.shape == .custom else { throw WSSMaskError.stale }
            return WSSScalarMaskContext(
                layerIndex: index, effectIndex: nil,
                transform: try puddle.nativeTransform(), size: [puddle.size.x, puddle.size.y],
                path: puddle.drainMask?.asset, definition: puddle.drainMask)
        case (.layer, .fog(let fog)) where target.slot == .fog:
            let size = SIMD2(
                Float(state.workingModel.canvas.width), Float(state.workingModel.canvas.height))
            return WSSScalarMaskContext(
                layerIndex: index, effectIndex: nil,
                transform: WSSImageTransform(center: size / 2, size: size),
                size: state.workingModel.fogMaskSize, path: fog.mask?.asset, definition: fog.mask)
        case (.layer, .bubbles(let bubbles)) where target.slot == .bubbleSource:
            let size = SIMD2(
                Float(state.workingModel.canvas.width), Float(state.workingModel.canvas.height))
            return WSSScalarMaskContext(
                layerIndex: index, effectIndex: nil,
                transform: WSSImageTransform(center: size / 2, size: size),
                size: [size.x, size.y], path: bubbles.mask?.asset, definition: bubbles.mask)
        case (.layer, .rain(let rain)):
            guard target.slot == .rain, identity.layers[index].effects.isEmpty else {
                throw WSSMaskError.stale
            }
            let r = rain.region
            return WSSScalarMaskContext(
                layerIndex: index, effectIndex: nil,
                transform: WSSImageTransform(
                    center: SIMD2(r.x + r.width / 2, r.y + r.height / 2),
                    size: SIMD2(r.width, r.height)), size: [r.width, r.height],
                path: rain.mask?.asset, definition: rain.mask)
        default: throw WSSMaskError.unsupported
        }
    }
    /// `drain` replaces the drain mask together with the material area, where a new grid
    /// of the area needs one of the same size.
    func settingMask(
        _ definition: WSSNativeImageDefinition?, target: WSSMaskTarget,
        drain: WSSNativeImageDefinition? = nil
    ) throws -> WSSSceneDocumentV1 {
        let context = try maskContext(target)
        var model = state.workingModel
        switch model.layers[context.layerIndex].content {
        case .image(var image):
            guard let effect = context.effectIndex else { throw WSSMaskError.stale }
            image.effects[effect] = try image.effects[effect].settingMask(
                slot: target.slot, definition: definition)
            model.layers[context.layerIndex].content = .image(image)
        case .slimePuddle(var puddle) where target.slot == .puddleDrain:
            // Without an opening the settings go back to their defaults, as the file
            // knows no settings without a drain mask.
            puddle.drainMask = definition
            if definition == nil { puddle.drain = WSSSlimePuddleDrain() }
            try puddle.validate()
            model.layers[context.layerIndex].content = .slimePuddle(puddle)
        case .slimePuddle(var puddle):
            // A custom shape always keeps a mask.
            guard let definition else { throw WSSMaskError.unsupported }
            puddle.mask = definition
            if let drain { puddle.drainMask = drain }
            try puddle.validate()
            model.layers[context.layerIndex].content = .slimePuddle(puddle)
        case .fog(var fog):
            fog.mask = definition
            model.layers[context.layerIndex].content = .fog(fog)
        case .bubbles(var layer):
            layer.mask = definition
            try layer.validate()
            model.layers[context.layerIndex].content = .bubbles(layer)
        case .rain(var rain):
            rain.mask = definition
            model.layers[context.layerIndex].content = .rain(rain)
        default: throw WSSMaskError.unsupported
        }
        return model
    }
}
