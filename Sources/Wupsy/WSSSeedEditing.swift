import Foundation

enum WSSSeedText {
    static var title: String { Localization.string(key: "editor.seed.title") }
    static var roll: String { Localization.string(key: "editor.seed.roll") }
    static var rollMilkyWay: String { Localization.string(key: "editor.seed.rollMilkyWay") }
}

/// The dice of the seed inputs. Each changes exactly one seed, to a value that differs from
/// the current one, as one Undo step. A typed value that is still open is committed first, so
/// it cannot overwrite the rolled seed later; a rejected one keeps the document unchanged.
/// The bubble layer has its own `rerollBubblesSeed`, which follows the same rule.
extension WSSEditorDocument {
    func rerollRippleSeed(at address: WSSEffectAddress) throws {
        guard finishEditing(),
            let seed = WSSEditorParameter.rippleSeed(in: state.workingModel, at: address)
        else { return }
        try setRippleSeed(
            at: address, value: Double(WSSSeedField.randomSeed(differingFrom: seed)))
    }

    func rerollCloudsSeed(at address: WSSEffectAddress) throws {
        guard finishEditing(),
            let seed = WSSEditorParameter.cloudsSeed(in: state.workingModel, at: address)
        else { return }
        try setCloudsSeed(
            at: address, value: Double(WSSSeedField.randomSeed(differingFrom: seed)))
    }

    func rerollRainSeed(_ id: WSSLayerID) throws {
        guard finishEditing(), let seed = rainLayer(id)?.rain.effect.seed else { return }
        try setRainSeed(WSSSeedField.randomSeed(differingFrom: seed), layer: id)
    }

    func rerollMusicNotesSeed(_ id: WSSLayerID) throws {
        guard finishEditing() else { return }
        try changeMusicNotes(id, name: WSSSeedText.title) {
            $0.seed = WSSSeedField.randomSeed(differingFrom: $0.seed)
        }
    }

    func rerollTrailSeed(_ id: WSSLayerID) throws {
        guard finishEditing() else { return }
        try changeTrail(id, name: WSSSeedText.title) {
            $0.seed = WSSSeedField.randomSeed(differingFrom: $0.seed)
        }
    }

    func rerollStarfieldSeed(_ id: WSSLayerID) throws {
        guard finishEditing() else { return }
        try changeStarfield(id, name: WSSStarfieldParameter.seed.title) {
            $0.starfield.seed = WSSSeedField.randomSeed(differingFrom: $0.starfield.seed)
        }
    }

    func rerollMilkyWaySeed(_ id: WSSLayerID) throws {
        guard finishEditing() else { return }
        try changeStarfield(id, name: WSSMilkyWayParameter.seed.title) {
            $0.starfield.milkyWay.seed = WSSSeedField.randomSeed(
                differingFrom: $0.starfield.milkyWay.seed)
        }
    }

    func rerollStormSeed(_ id: WSSLayerID) throws {
        guard finishEditing(), let seed = stormLayer(id)?.storm.seed else { return }
        try setStorm(
            .seed, value: Double(WSSSeedField.randomSeed(differingFrom: seed)), layer: id)
    }

    func rerollTextSeed(_ id: WSSLayerID) throws {
        guard finishEditing() else { return }
        try changeText(id, name: WSSSeedText.title) {
            $0.motion.seed = WSSSeedField.randomSeed(differingFrom: $0.motion.seed)
        }
    }

    func rerollSlimeSeed(_ id: WSSLayerID) throws {
        guard finishEditing() else { return }
        try changeSlime(id, name: WSSSlimeText.text("variationSeed")) {
            $0.configuration.variationSeed = WSSSeedField.randomSeed(
                differingFrom: $0.configuration.variationSeed)
        }
    }

    func rerollSlimePuddleSeed(_ id: WSSLayerID) throws {
        guard finishEditing() else { return }
        try changeSlimePuddle(id, name: WSSSlimePuddleText.text("seed")) {
            $0.configuration.seed = WSSSeedField.randomSeed(differingFrom: $0.configuration.seed)
        }
    }
}

/// What the "+" menu calls: the one place where adding by hand draws random seeds. Loading,
/// duplicating, Undo and Redo never pass through here, and the add functions themselves keep
/// the fixed defaults.
extension WSSEditorDocument {
    func addLayerFromMenu(_ kind: WSSLayerAddition) throws {
        switch kind {
        // A new trail colors by age, which does not use the seed.
        case .trail: try addTrail()
        case .starfield:
            try addStarfield(
                seed: WSSSeedField.randomSeed(), milkyWaySeed: WSSSeedField.randomSeed())
        case .particles: try addParticles(seed: WSSSeedField.randomSeed())
        case .musicNotes: try addMusicNotes(seed: WSSSeedField.randomSeed())
        case .text: try addText(seed: WSSSeedField.randomSeed())
        case .slime: try addSlime(seed: WSSSeedField.randomSeed())
        case .slimePuddle: try addSlimePuddle(seed: WSSSeedField.randomSeed())
        case .storm: try addStorm(seed: WSSSeedField.randomSeed())
        case .rain: try addRain(seed: WSSSeedField.randomSeed())
        // The bubble layer draws its seed itself.
        case .bubbles: try addBubbles()
        }
    }

    func addEffectFromMenu(_ kind: WSSAddableEffect) throws {
        try addEffect(kind, seed: WSSSeedField.randomSeed())
    }
}
