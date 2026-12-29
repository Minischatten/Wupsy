import Foundation

// Regular resource limits an editor action can reach. Scene validation and resource
// preparation report an excess as invalid data, which is right for a file. An
// editor action reports the limit instead.
//
// This only explains a rejection that already happened. It never decides whether a
// scene is accepted, and no limit is defined here that validation does not enforce.
// Only text fields are different: a scene over their limit opens with coarser fields,
// and `checkTextFields` keeps edits from getting there.
struct WSSEditorLimitError: LocalizedError, Equatable {
    enum Limit: String, CaseIterable {
        case effectPasses, starfieldLayers, starfieldStars, stormLayers, musicNotesLayers,
            musicNotes, trailParticles, rippleMasks, cloudsMasks, rainMasks, fogMasks,
            bubblesLayers, bubblesSlots, particleLayers, particleCount, particleArea, textLayers,
            textCharacters, textFields
    }
    let limit: Limit

    /// The number the message names.
    var maximum: Int {
        switch limit {
        case .effectPasses: return WSSImageEffectPlan.maximumPassesPerScene
        case .starfieldLayers: return WSSStarfieldPopulation.maximumLayers
        case .starfieldStars: return WSSStarfieldPopulation.maximumPerScene
        case .stormLayers: return WSSStormGeometry.maximumLayers
        case .musicNotesLayers: return WSSMusicNotesLayer.maximumLayers
        case .musicNotes: return WSSMusicNotesLayer.maximumPerScene
        case .textLayers: return WSSTextLayer.maximumLayers
        case .textCharacters: return WSSTextLayer.maximumDrawnCharacters
        // Mebibytes.
        case .textFields: return WSSTextDemand.budget / (1024 * 1024)
        case .particleLayers: return WSSParticlesLayer.maximumLayers
        case .particleCount: return WSSParticlesLayer.maximumPerScene
        case .particleArea: return Int(WSSParticlesLayer.maximumQuadAreaPerScene)
        case .trailParticles: return 4096
        case .bubblesLayers: return WSSBubblesLayer.maximumLayers
        case .bubblesSlots: return WSSBubblesLayer.maximumSlotsPerScene
        // Mebibytes.
        case .rippleMasks, .cloudsMasks, .rainMasks, .fogMasks: return 32
        }
    }

    var technicalDetail: String {
        switch limit {
        case .effectPasses: return "scene effect pass budget (256)"
        case .starfieldLayers, .starfieldStars: return "starfield scene budget"
        case .stormLayers: return "storm scene budget"
        case .musicNotesLayers, .musicNotes: return "musicNotes scene budget"
        case .textLayers, .textCharacters: return "text scene budget"
        case .textFields: return "text field budget"
        case .particleLayers, .particleCount, .particleArea: return "particles scene budget"
        case .trailParticles: return "total trail budget"
        case .bubblesLayers, .bubblesSlots: return "bubbles scene budget"
        case .rippleMasks: return "ripple mask budget"
        case .cloudsMasks: return "clouds mask budget"
        case .rainMasks: return "rain mask budget"
        case .fogMasks: return "fog mask budget"
        }
    }

    var errorDescription: String? { localized() }

    func localized(language: String? = nil) -> String {
        [summary(language: language), detail(language: language)].compactMap { $0 }
            .joined(separator: " ")
    }

    /// What happened and what helps.
    func summary(language: String? = nil) -> String {
        text("editor.limit." + limit.rawValue, language)
    }

    /// The number and its reasons, where the message keeps them apart.
    func detail(language: String? = nil) -> String? {
        limit == .textFields ? text("editor.limit.textFields.detail", language) : nil
    }

    private func text(_ key: String, _ language: String?) -> String {
        String(
            format: Localization.string(key: key, language: language),
            locale: language.map(Locale.init(identifier:)) ?? .current, arguments: [maximum])
    }
}

extension WSSSceneDocumentV1 {
    /// The regular limit this rejected candidate exceeds, in the order validation
    /// checks them. The state before an editor action is valid, so only a limit
    /// that the action touched can be exceeded.
    var exceededEditorLimit: Error? {
        var passes = 0
        var stars: [Int] = []
        var storms = 0
        var notes: [Int] = []
        var texts: [Int] = []
        var trailParticles = 0.0
        var particleLayers = 0
        var particleCount = 0
        var particleArea = 0.0
        var raindrops = 0
        var rainExceeded = false
        // Scalar mask bytes by kind; a shared mask counts once.
        var rippleMasks: [String: Int] = [:]
        var cloudsMasks: [String: Int] = [:]
        var rainMasks: [String: Int] = [:]
        var fogMasks: [String: Int] = [:]
        var bubbleLayers = 0
        var bubbleSlots = 0
        for layer in layers {
            switch layer.content {
            case .image(let image):
                passes += image.effects.reduce(0) { $0 + WSSImageEffectPlan.passCost($1.native) }
                for effect in image.effects {
                    guard let mask = effect.maskDefinition else { continue }
                    switch effect.native {
                    case .ripple: rippleMasks[mask.asset] = mask.width * mask.height
                    case .clouds: cloudsMasks[mask.asset] = mask.width * mask.height
                    case .flow: break
                    }
                }
            case .starfield(let layer): stars.append(layer.starfield.count)
            case .storm: storms += 1
            case .musicNotes(let layer):
                notes.append(max(layer.notes.count, layer.singleSymbol == nil ? 0 : 1))
            case .text(let layer): texts.append(layer.drawnCharacters)
            case .trail(let configuration, _):
                trailParticles += configuration.lifetime * configuration.emissionRate
            case .rain(let rain):
                if let mask = rain.mask { rainMasks[mask.asset] = mask.width * mask.height }
                if case .rain(let native)? = try? layer.makeNative() {
                    do { raindrops += try WSSRainPopulation(native).instances.count } catch {
                        rainExceeded = true
                    }
                }
            case .fog(let fog):
                if let mask = fog.mask { fogMasks[mask.asset] = mask.width * mask.height }
            case .particles(let layer):
                particleLayers += 1
                particleCount += layer.count
                particleArea += layer.maximumQuadArea
            case .slime, .slimePuddle: break  // Reported by their own typed errors.
            case .bubbles(let layer):
                bubbleLayers += 1
                bubbleSlots += layer.bubbles.slots
            }
        }
        func limit(_ limit: WSSEditorLimitError.Limit) -> Error {
            WSSEditorLimitError(limit: limit)
        }
        func exceeds(_ value: Int, _ kind: WSSEditorLimitError.Limit) -> Bool {
            value > WSSEditorLimitError(limit: kind).maximum
        }
        func exceedsBytes(_ masks: [String: Int], _ kind: WSSEditorLimitError.Limit) -> Bool {
            masks.values.reduce(0, +) > WSSEditorLimitError(limit: kind).maximum * 1024 * 1024
        }
        if exceeds(passes, .effectPasses) { return limit(.effectPasses) }
        if exceeds(stars.count, .starfieldLayers) { return limit(.starfieldLayers) }
        if exceeds(stars.reduce(0, +), .starfieldStars) { return limit(.starfieldStars) }
        if exceeds(storms, .stormLayers) { return limit(.stormLayers) }
        if exceeds(notes.count, .musicNotesLayers) { return limit(.musicNotesLayers) }
        if exceeds(notes.reduce(0, +), .musicNotes) { return limit(.musicNotes) }
        if exceeds(texts.count, .textLayers) { return limit(.textLayers) }
        if exceeds(texts.reduce(0, +), .textCharacters) { return limit(.textCharacters) }
        if exceeds(particleLayers, .particleLayers) { return limit(.particleLayers) }
        if exceeds(particleCount, .particleCount) { return limit(.particleCount) }
        if particleArea > WSSParticlesLayer.maximumQuadAreaPerScene { return limit(.particleArea) }
        if trailParticles > Double(WSSEditorLimitError(limit: .trailParticles).maximum) {
            return limit(.trailParticles)
        }
        if rainExceeded || raindrops > WSSRainPopulation.budget {
            return WSSRainAuthoringError.capacity
        }
        if exceedsBytes(rippleMasks, .rippleMasks) { return limit(.rippleMasks) }
        if exceedsBytes(cloudsMasks, .cloudsMasks) { return limit(.cloudsMasks) }
        if exceedsBytes(rainMasks, .rainMasks) { return limit(.rainMasks) }
        if exceedsBytes(fogMasks, .fogMasks) { return limit(.fogMasks) }
        if exceeds(bubbleLayers, .bubblesLayers) { return limit(.bubblesLayers) }
        if exceeds(bubbleSlots, .bubblesSlots) { return limit(.bubblesSlots) }
        return nil
    }

    /// Runs a validation or preparation of this candidate and names an exceeded
    /// limit in place of its failure. Every other failure passes through.
    func explainingLimits<T>(_ body: () throws -> T) throws -> T {
        do { return try body() } catch { throw exceededEditorLimit ?? error }
    }
}
