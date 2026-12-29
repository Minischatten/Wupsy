import ImageIO
import MetalKit

// Independent static image backend. No compatibility pipelines, effect slots,
// simulation or external engine-resource provider are constructed here.
enum WSSRenderProjection { case cover, fullCanvas }

final class WSSStaticResources: @unchecked Sendable {
    private let family: NSObject
    let scene: WSSScene
    let device: MTLDevice
    let queue: MTLCommandQueue
    struct Image {
        let texture: MTLTexture
        let sampler: MTLSamplerState
        let uvScale: SIMD2<Float>
    }
    let images: [WSSAssetID: Image]
    let trail: WSSTrailRenderer?
    let milkyWay: WSSMilkyWayRenderer?
    let starfield: WSSStarfieldRenderer?
    let slime: WSSSlimePrototypeRenderer?
    let slimeFlow: WSSSlimeFlowRenderer?
    /// Prepared only where surface flow goes behind or in front of an image.
    let slimeDepth: WSSSlimeFlowRenderer?
    let slimePuddle: WSSSlimePuddleRenderer?
    /// The refracting variants of the Slime renderers, built when first used.
    let slimeRefraction: WSSSlimeRefractionKit
    /// Prepared puddle surfaces by scene layer index.
    let slimePuddles: [Int: WSSSlimePuddlePrepared]
    /// By layer index of each source with a target puddle: whether the link takes effect.
    let targetStates: [Int: WSSSlimeTargetState]
    /// Nil where no drop of the scene can reach a puddle.
    let puddleInteraction: WSSSlimePuddleInteraction?
    let bubbles: WSSBubblesRenderer?
    /// Birth places of bubble layers with a painted mask, by mask path.
    let bubbleMasks: [String: WSSBubblesMaskDistribution]
    let fog: WSSFogRenderer?
    let fogMasks: WSSFogMasks
    let musicNotes: WSSMusicNotesRenderer?
    /// Texts set and computed, by layer index.
    let texts: [Int: WSSTextPrepared]
    let textRenderer: WSSTextRenderer?
    /// Pictures that texts draw as patterns.
    private let textPictures: [WSSAssetID: WSSReliefTile]
    let particles: WSSParticlesRenderer?
    let musicNotesStaffRenderer: WSSMusicNotesStaffRenderer?
    let musicNotesStaffs: [Int: WSSMusicNotesStaffRenderer.Prepared]
    private let pathDepthPlan: [Int: [Int]]
    private let pathDepthSources: Set<Int>
    let musicNotesPaths: [Int: WSSMusicNotesRenderer.PreparedPath]
    let storm: WSSStormRenderer?
    let stormLighting: WSSStormLightingRenderer?
    let rain: WSSRainResources?
    let ripple: WSSRippleResources?
    let flow: WSSFlowResources?
    let vectorFields: WSSVectorFieldResources?
    private(set) var effectPlans: [Int: WSSImageEffectPlan] = [:]
    private var effectInputs: [MTLTexture] = []
    private let clouds: WSSCloudsResources?
    private let cloudsReplace: MTLRenderPipelineState?
    private let cloudsOver: MTLRenderPipelineState?
    private let cloudsExtendedReplace: MTLRenderPipelineState?
    private let cloudsExtendedOver: MTLRenderPipelineState?
    private let cloudsSoftReplace: MTLRenderPipelineState?
    private let cloudsSoftOver: MTLRenderPipelineState?
    private let replace: MTLRenderPipelineState
    private let sourceOver: MTLRenderPipelineState
    private var directionPreviewBytes = 0
    var bufferBytes: Int {
        musicNotesPaths.values.reduce(
            (rain?.bufferBytes ?? 0) + (musicNotes?.bufferBytes ?? 0)
                + (particles?.bufferBytes ?? 0)
                + musicNotesStaffs.values.reduce(0) { $0 + $1.bufferBytes }
        ) {
            $0 + $1.buffer.length
        }
    }
    var isAnimated: Bool {
        scene.requiresAnimation(fogIsEmpty: fogMasks.isEmpty) || movingDrain
    }

    /// A visible puddle whose drain moves the surface: only where the drain reaches material,
    /// so that a mask without effect never starts the animation.
    var movingDrain: Bool {
        slimePuddles.contains { index, surface in
            guard surface.flowTexture != nil, case .slimePuddle(let layer) = scene.layers[index]
            else { return false }
            return layer.drainMoves && layer.configuration.opacity > 0
        }
    }

    func hasEffectiveFog(_ layer: WSSFogLayer) -> Bool {
        layer.visible && layer.fog.density > 0 && !fogMasks.isEmpty(layer)
    }

    var textureBytes: Int {
        images.values.reduce(
            (clouds?.textureBytes ?? 0) + (ripple?.textureBytes ?? 0)
                + (vectorFields?.textureBytes ?? 0) + (flow?.regionTextureBytes ?? 0)
                + (rain?.textureBytes ?? 0) + (fog?.textureBytes ?? 0) + fogMasks.textureBytes
                + (musicNotes?.textureBytes ?? 0) + directionPreviewBytes
                + Self.puddleBytes(slimePuddles)
                + Self.textBytes(
                    texts, renderer: textRenderer, pictures: textPictures, notes: musicNotes)
        ) {
            $0 + $1.texture.allocatedSize
        }
    }

    /// The common limit for images, fields and masks of a scene. Text fields have their own,
    /// see `WSSTextDemand`.
    static let textureBudget = 128 * 1024 * 1024

    /// Texts with the same characters share their fields.
    static func textFieldBytes(_ texts: some Collection<WSSTextPrepared>) -> Int {
        var seen = Set<ObjectIdentifier>()
        return texts.lazy.flatMap(\.uniqueFields).reduce(0) {
            seen.insert(ObjectIdentifier($1)).inserted ? $0 + $1.texture.allocatedSize : $0
        }
    }

    /// Fields of all texts, their hammered pattern and their pattern pictures.
    private static func textBytes(
        _ texts: [Int: WSSTextPrepared], renderer: WSSTextRenderer?,
        pictures: [WSSAssetID: WSSReliefTile], notes: WSSMusicNotesRenderer?
    ) -> Int {
        // Tiles are shared with the notes and counted once.
        var tiles: [ObjectIdentifier: Int] = [:]
        for tile in pictures.values {
            tiles[ObjectIdentifier(tile)] = tile.texture.allocatedSize
        }
        for tile in notes?.pictures.values ?? [:].values {
            tiles[ObjectIdentifier(tile)] = nil
        }
        return textFieldBytes(texts.values) + tiles.values.reduce(0, +)
            + (notes?.hammered == nil ? renderer?.tileBytes ?? 0 : 0)
    }

    /// Puddles with the same surface share one texture.
    private static func puddleBytes(_ puddles: [Int: WSSSlimePuddlePrepared]) -> Int {
        var seen = Set<ObjectIdentifier>()
        return puddles.values.reduce(0) {
            seen.insert(ObjectIdentifier($1)).inserted ? $0 + $1.textureBytes : $0
        }
    }

    /// False while a resized puddle still shows its previous surface, stretched.
    var puddlesAreExact: Bool {
        slimePuddles.allSatisfy { index, surface in
            guard case .slimePuddle(let layer) = scene.layers[index] else { return false }
            return surface.key == layer.surface
        }
    }

    static func prepareWallpaper(
        scene: WSSScene, assets: any WSSImageAssetSource, device: MTLDevice
    ) throws -> WSSStaticResources {
        do {
            return try WSSStaticResources(scene: scene, assets: assets, device: device)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as WSSSceneError {
            if case .invalid(let detail) = error {
                throw WSSSceneError.preparationFailed(detail)
            }
            throw error
        } catch let error as WSSDocumentError {
            throw error
        } catch let error as WSSMaskError {
            throw error
        } catch let error as WSSSaveError {
            throw error
        } catch {
            throw WSSSceneError.preparationFailed(error.localizedDescription)
        }
    }

    /// Prepares the surface of every puddle of a scene by its layer index.
    private static func preparePuddles(
        scene: WSSScene, assets: any WSSImageAssetSource, device: MTLDevice
    ) throws -> [Int: WSSSlimePuddlePrepared] {
        var puddles: [Int: WSSSlimePuddlePrepared] = [:]
        var puddleMasks: [String: WSSMaskBitmap] = [:]
        for (index, node) in scene.layers.enumerated() {
            guard case .slimePuddle(let layer) = node else { continue }
            // A superseded preparation stops between puddles.
            try Task.checkCancellation()
            var painted: WSSMaskBitmap?
            // A retained mask is validated even while the generated shape shows.
            if let definition = layer.mask {
                let bitmap =
                    try puddleMasks[definition.asset]
                    ?? WSSMaskBitmap(assets.mask(for: WSSAssetID(value: definition.asset)))
                guard bitmap.width == definition.width, bitmap.height == definition.height else {
                    throw WSSSlimePuddleError.maskContract
                }
                puddleMasks[definition.asset] = bitmap
                if layer.shape == .custom { painted = bitmap }
            }
            var drained: WSSMaskBitmap?
            // A retained drain mask is read too; only a painted shape applies it.
            if let definition = layer.drainMask {
                let bitmap =
                    try puddleMasks[definition.asset]
                    ?? WSSMaskBitmap(assets.mask(for: WSSAssetID(value: definition.asset)))
                guard bitmap.width == definition.width, bitmap.height == definition.height else {
                    throw WSSSlimePuddleError.maskContract
                }
                puddleMasks[definition.asset] = bitmap
                if layer.shape == .custom { drained = bitmap }
            }
            puddles[index] = try WSSSlimePuddlePrepared.make(
                layer.surface, painted: painted, drained: drained, device: device)
        }
        return puddles
    }

    init(
        scene: WSSScene, assets: any WSSImageAssetSource, device: MTLDevice,
        staticCanvas: Bool = false, referenceFlowShader: String? = nil
    ) throws {
        try scene.validate(allowEmpty: staticCanvas)
        let puddles = try Self.preparePuddles(scene: scene, assets: assets, device: device)
        // Sources with a target puddle get their plan. The static canvas draws the stored
        // scene and only reports what the plan finds.
        let (targetPlanned, planStates) = try WSSSlimeTargetPlanner.plan(
            scene: scene, surfaces: puddles)
        let scene = staticCanvas ? scene : targetPlanned
        targetStates = planStates
        family = NSObject()
        self.scene = scene
        let depthPlan = WSSMusicNotesDepth.plan(for: scene)
        pathDepthPlan = depthPlan
        pathDepthSources = Set(depthPlan.values.joined())
        self.device = device
        guard let queue = device.makeCommandQueue() else {
            throw WSSSceneError.preparationFailed("Metal queue")
        }
        self.queue = queue
        let library = try device.makeLibrary(
            source: Self.shader + WSSCloudsResources.shader + WSSCloudsResources.extendedShader
                + WSSCloudsResources.softShader + WSSRainResources.shader
                + WSSRippleResources.shader, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "imageQuad")
        descriptor.fragmentFunction = library.makeFunction(name: "imageColor")
        let color = descriptor.colorAttachments[0]!
        color.pixelFormat = .bgra8Unorm
        Self.configureImageBlend(color, composition: .replace)
        replace = try device.makeRenderPipelineState(descriptor: descriptor)
        Self.configureImageBlend(color, composition: .sourceOver)
        sourceOver = try device.makeRenderPipelineState(descriptor: descriptor)
        if scene.imageLayers.contains(where: {
            $0.effects.contains {
                if case .clouds = $0 { return true }
                return false
            }
        }) {
            clouds = try WSSCloudsResources(scene: scene, assets: assets, device: device)
            descriptor.fragmentFunction = library.makeFunction(name: "cloudsColor")
            cloudsOver = try device.makeRenderPipelineState(descriptor: descriptor)
            Self.configureImageBlend(color, composition: .replace)
            cloudsReplace = try device.makeRenderPipelineState(descriptor: descriptor)
            descriptor.fragmentFunction = library.makeFunction(name: "cloudsExtendedColor")
            cloudsExtendedReplace = try device.makeRenderPipelineState(descriptor: descriptor)
            Self.configureImageBlend(color, composition: .sourceOver)
            cloudsExtendedOver = try device.makeRenderPipelineState(descriptor: descriptor)
            if scene.imageLayers.contains(where: { layer in
                layer.effects.contains {
                    if case .clouds(let e) = $0 { return e.softness > 0 }
                    return false
                }
            }) {
                descriptor.fragmentFunction = library.makeFunction(name: "cloudsSoftColor")
                cloudsSoftOver = try device.makeRenderPipelineState(descriptor: descriptor)
                Self.configureImageBlend(color, composition: .replace)
                cloudsSoftReplace = try device.makeRenderPipelineState(descriptor: descriptor)
            } else {
                cloudsSoftOver = nil
                cloudsSoftReplace = nil
            }
        } else {
            clouds = nil
            cloudsOver = nil
            cloudsReplace = nil
            cloudsExtendedReplace = nil
            cloudsExtendedOver = nil
            cloudsSoftOver = nil
            cloudsSoftReplace = nil
        }
        ripple =
            try scene.imageLayers.contains(where: {
                $0.effects.contains {
                    if $0.samplingRipple != nil { return true }
                    return false
                }
            })
            ? WSSRippleResources(scene: scene, assets: assets, device: device, library: library)
            : nil
        rain =
            try scene.layers.contains(where: {
                if case .rain = $0 { return true }
                return false
            })
            ? WSSRainResources(scene: scene, assets: assets, device: device, library: library) : nil
        trail =
            try scene.layers.contains {
                if case .trail = $0 { return true }
                return false
            }
            ? WSSTrailRenderer(device: device) : nil
        milkyWay = scene.hasEffectiveMilkyWay ? try WSSMilkyWayRenderer(device: device) : nil
        starfield =
            try scene.layers.contains {
                if case .starfield = $0 { return true }
                return false
            } ? WSSStarfieldRenderer(scene: scene, device: device) : nil
        particles = try WSSParticlesRenderer.prepare(scene: scene, device: device)
        let surfaceIDs = scene.activeNoteImages
        musicNotes =
            try scene.layers.contains {
                if case .musicNotes = $0 { return true }
                return false
            }
            ? WSSMusicNotesRenderer(
                scene: scene, device: device, needsSurfaces: !surfaceIDs.isEmpty) : nil
        musicNotesPaths = try WSSMusicNotesRenderer.preparePaths(scene: scene, device: device)
        let prepared = try WSSTextPrepared.prepare(scene: scene, device: device)
        texts = prepared
        let textDemand = WSSTextRenderer.Demand(scene: scene)
        let textRenderer = prepared.isEmpty ? nil : try WSSTextRenderer.shared(device: device)
        try textRenderer?.prepare(textDemand)
        self.textRenderer = textRenderer
        musicNotesStaffs = try WSSMusicNotesStaffRenderer.prepare(scene: scene, device: device)
        musicNotesStaffRenderer =
            musicNotesStaffs.isEmpty ? nil : try WSSMusicNotesStaffRenderer(device: device)
        slime =
            scene.layers.contains {
                if case .slime = $0 { return true }
                return false
            } ? try WSSSlimePrototypeRenderer(device: device) : nil
        slimeFlow =
            scene.hasSlimeSurfaceFlow ? try WSSSlimeFlowRenderer(device: device) : nil
        slimeDepth =
            scene.hasSlimeDepth ? try WSSSlimeFlowRenderer(device: device, depth: true) : nil
        slimePuddles = puddles
        slimePuddle = puddles.isEmpty ? nil : try WSSSlimePuddleRenderer(device: device)
        slimeRefraction = WSSSlimeRefractionKit(device: device)
        puddleInteraction =
            staticCanvas ? nil : try WSSSlimePuddleInteraction(scene: scene, surfaces: puddles)
        fogMasks = try WSSFogMasks(scene: scene, assets: assets, device: device)
        // Only scenes with a bubble layer that can show anything get the renderer, and it
        // builds its pipelines when they are first drawn.
        bubbles =
            scene.layers.contains {
                if case .bubbles(let layer) = $0 { return layer.bubbles.isEffective }
                return false
            } ? WSSBubblesRenderer(device: device) : nil
        bubbleMasks = try scene.bubbleMaskTables(assets: assets)
        fog =
            try scene.layers.contains {
                if case .fog = $0 { return true }
                return false
            } ? WSSFogRenderer(device: device) : nil
        storm =
            try scene.layers.contains {
                if case .storm = $0 { return true }
                return false
            }
            ? WSSStormRenderer(device: device) : nil
        stormLighting =
            scene.hasEffectiveStormIllumination
            ? try? WSSStormLightingRenderer(device: device) : nil
        let fieldIDs = scene.imageLayers.flatMap { layer in
            layer.effects.compactMap { e -> WSSAssetID? in
                if case .flow(let f) = e { return f.flowMap }
                return nil
            }
        }
        vectorFields =
            try fieldIDs.isEmpty
            ? nil
            : WSSVectorFieldResources(ids: fieldIDs, device: device) {
                try assets.vectorField(for: $0)
            }
        flow =
            try scene.imageLayers.contains { layer in
                layer.effects.contains {
                    if case .flow = $0 { return true }
                    return false
                }
            }
            ? WSSFlowResources(
                scene: scene, assets: assets, device: device, sharedFields: vectorFields,
                referenceShader: referenceFlowShader) : nil
        var loaded: [WSSAssetID: Image] = [:]
        var budget =
            (vectorFields?.textureBytes ?? 0) + (flow?.regionTextureBytes ?? 0)
            + (rain?.textureBytes ?? 0) + (musicNotes?.textureBytes ?? 0)
            + Self.puddleBytes(slimePuddles)
        let textBytes =
            textDemand.hammered && musicNotes?.hammered == nil ? textRenderer?.tileBytes ?? 0 : 0
        budget += textBytes
        guard textBytes == 0 || budget <= Self.textureBudget else {
            throw WSSSceneError.decodedImageBudget
        }
        var nonImageBytes = budget
        let uploadQueue = queue
        func prepareImage(_ asset: WSSImageAsset) throws -> Image {
            let texture = try Self.upload(asset, device: device, queue: uploadQueue)
            let settings = MTLSamplerDescriptor()
            settings.minFilter = asset.filter == .linear ? .linear : .nearest
            settings.magFilter = settings.minFilter
            settings.mipFilter =
                asset.mipmapped ? (asset.filter == .linear ? .linear : .nearest) : .notMipmapped
            settings.sAddressMode = asset.edge == .clamp ? .clampToEdge : .repeat
            settings.tAddressMode = settings.sAddressMode
            guard let sampler = device.makeSamplerState(descriptor: settings) else {
                throw WSSSceneError.preparationFailed("image sampler")
            }
            return Image(texture: texture, sampler: sampler, uvScale: asset.uvScale)
        }
        // One immutable generation per ID in this snapshot. Native contract validation
        // rejects incompatible uses before this point. Never cache across projects.
        let pictureIDs = musicNotes?.reliefDemand.pictures ?? []
        var pictures: [WSSAssetID: WSSReliefTile] = [:]
        try WSSNoteImage.validateAssets(in: scene, assets: assets, budget: &budget) {
            id, image in
            if pictureIDs.contains(id) || textDemand.pictures.contains(id),
                case .encoded(let bytes) = image.payload
            {
                pictures[id] = try WSSReliefTile.picture(bytes, device: device)
            }
            guard surfaceIDs.contains(id) else { return }
            guard image.mipmapped, image.filter == .linear, image.edge == .clamp,
                image.uvScale == SIMD2<Float>(repeating: 1)
            else {
                throw WSSDocumentError.invalidResource(id.value)
            }
            loaded[id] = try prepareImage(image)
        }
        textPictures = pictures.filter { textDemand.pictures.contains($0.key) }
        let notePictures = pictures.filter { pictureIDs.contains($0.key) }
        let onlyText = Set(textPictures.values.map(ObjectIdentifier.init))
            .subtracting(notePictures.values.map(ObjectIdentifier.init))
        if let bytes = musicNotes?.adopt(notePictures), bytes > 0 {
            budget += bytes
            nonImageBytes += bytes
            guard budget <= 128 * 1024 * 1024 else { throw WSSSceneError.decodedImageBudget }
        }
        if !onlyText.isEmpty {
            let bytes = Dictionary(
                textPictures.values.map { (ObjectIdentifier($0), $0.texture.allocatedSize) }
            ) { first, _ in first }.filter { onlyText.contains($0.key) }.values.reduce(0, +)
            budget += bytes
            nonImageBytes += bytes
            guard budget <= Self.textureBudget else { throw WSSSceneError.decodedImageBudget }
        }
        var charged = Set<WSSAssetID>()
        for layer in scene.imageLayers where charged.insert(layer.asset).inserted {
            if let shared = loaded[layer.asset] {
                budget += shared.texture.width * shared.texture.height * 4
                guard budget <= 128 * 1024 * 1024 else { throw WSSSceneError.decodedImageBudget }
                continue
            }
            try Task.checkCancellation()
            let asset = try assets.image(for: layer.asset)
            guard (1...8192).contains(asset.width), (1...8192).contains(asset.height),
                asset.uvScale.x.isFinite, asset.uvScale.y.isFinite,
                asset.uvScale.x > 0, asset.uvScale.x <= 1, asset.uvScale.y > 0, asset.uvScale.y <= 1
            else { throw WSSSceneError.invalid("image dimensions or UV bounds") }
            budget += asset.width * asset.height * 4
            guard budget <= 128 * 1024 * 1024 else {
                throw WSSSceneError.decodedImageBudget
            }
            loaded[layer.asset] = try prepareImage(asset)
        }
        if !surfaceIDs.isEmpty {
            let actual = loaded.values.reduce(nonImageBytes) { $0 + $1.texture.allocatedSize }
            guard actual <= 128 * 1024 * 1024 else { throw WSSSceneError.decodedImageBudget }
        }
        images = loaded
        for (index, node) in scene.layers.enumerated() {
            guard case .image(let layer) = node else { continue }
            effectPlans[index] = try WSSImageEffectPlan(
                effects: layer.effects,
                binding: { effect in
                    var binding = WSSImageEffectPlan.Binding()
                    switch effect {
                    case .ripple(let e):
                        binding.ripple = ripple
                        binding.mask = e.mask.flatMap { ripple?.masks[$0.asset]?.texture }
                    case .clouds(let e):
                        binding.clouds = clouds
                        binding.mask = e.mask.flatMap { clouds?.masks[$0.asset]?.texture }
                        binding.maskUV =
                            e.mask.flatMap { clouds?.masks[$0.asset]?.uvScale } ?? SIMD2(1, 1)
                        binding.noise = clouds?.noise[e.seed]
                    case .flow(let e):
                        binding.flow = flow
                        binding.field = vectorFields?.fields[e.flowMap]
                    }
                    return binding
                }, flowActive: { flow?.isActive($0) == true })
        }
        effectInputs = Array(images.values.map(\.texture))
        for plan in effectPlans.values {
            for stage in plan.stages {
                if let mask = stage.binding.mask { effectInputs.append(mask) }
                if let noise = stage.binding.noise { effectInputs.append(noise) }
                if let field = stage.binding.field {
                    effectInputs.append(field.vectors)
                    if let coverage = field.coverage { effectInputs.append(coverage) }
                }
            }
        }
    }
    // Transform/Storm value updates reuse immutable prepared GPU resources.
    private init(
        scene: WSSScene, sharing original: WSSStaticResources,
        flowOverride: WSSFlowResources? = nil,
        lightingOverride: WSSStormLightingRenderer? = nil,
        milkyWayOverride: WSSMilkyWayRenderer? = nil,
        starfieldOverride: WSSStarfieldRenderer? = nil,
        musicNotesPaths: [Int: WSSMusicNotesRenderer.PreparedPath]? = nil,
        particlesOverride: WSSParticlesRenderer?? = nil,
        staffRenderer: WSSMusicNotesStaffRenderer? = nil,
        staffs: [Int: WSSMusicNotesStaffRenderer.Prepared]? = nil,
        slimeFlowRenderer: WSSSlimeFlowRenderer? = nil,
        slimeDepthRenderer: WSSSlimeFlowRenderer? = nil,
        puddles: [Int: WSSSlimePuddlePrepared]? = nil,
        texts: [Int: WSSTextPrepared]? = nil,
        interaction: WSSSlimePuddleInteraction?? = nil,
        states: [Int: WSSSlimeTargetState]? = nil
    ) {
        self.scene = scene
        let depthPlan = WSSMusicNotesDepth.plan(for: scene)
        pathDepthPlan = depthPlan
        pathDepthSources = Set(depthPlan.values.joined())
        family = original.family
        device = original.device
        queue = original.queue
        images = original.images
        trail = original.trail
        milkyWay = milkyWayOverride ?? original.milkyWay
        starfield = starfieldOverride ?? original.starfield
        slime = original.slime
        slimePuddle = original.slimePuddle
        slimeRefraction = original.slimeRefraction
        slimePuddles = puddles ?? original.slimePuddles
        targetStates = states ?? original.targetStates
        puddleInteraction = interaction ?? original.puddleInteraction
        slimeFlow = slimeFlowRenderer ?? original.slimeFlow
        slimeDepth = slimeDepthRenderer ?? original.slimeDepth
        bubbles = original.bubbles
        // Tables that no layer draws from any more are released.
        let neededMasks = Set(
            scene.layers.compactMap { node -> String? in
                if case .bubbles(let layer) = node { return layer.neededMask?.asset }
                return nil
            })
        bubbleMasks = original.bubbleMasks.filter { neededMasks.contains($0.key) }
        fog = original.fog
        fogMasks = original.fogMasks
        particles = particlesOverride ?? original.particles
        musicNotes = original.musicNotes
        self.texts = texts ?? original.texts
        textRenderer = original.textRenderer
        textPictures = original.textPictures
        self.musicNotesPaths = musicNotesPaths ?? original.musicNotesPaths
        musicNotesStaffRenderer = staffRenderer ?? original.musicNotesStaffRenderer
        musicNotesStaffs = staffs ?? original.musicNotesStaffs
        storm = original.storm
        stormLighting = lightingOverride ?? original.stormLighting
        rain = original.rain
        ripple = original.ripple
        flow = flowOverride ?? original.flow
        directionPreviewBytes = flowOverride?.fields.textureBytes ?? original.directionPreviewBytes
        vectorFields = original.vectorFields
        effectPlans = original.effectPlans
        effectInputs = original.effectInputs
        clouds = original.clouds
        cloudsReplace = original.cloudsReplace
        cloudsOver = original.cloudsOver
        cloudsExtendedReplace = original.cloudsExtendedReplace
        cloudsExtendedOver = original.cloudsExtendedOver
        cloudsSoftReplace = original.cloudsSoftReplace
        cloudsSoftOver = original.cloudsSoftOver
        replace = original.replace
        sourceOver = original.sourceOver
    }
    func previewDirection(at address: WSSEffectAddress, state: WSSDirectionPaintState) throws
        -> WSSStaticResources
    {
        guard let original = flow, let plan = effectPlans[address.layerIndex],
            plan.stages.indices.contains(address.effectIndex),
            case .flow(let effect) = plan.stages[address.effectIndex].declaredEffect,
            case .image(let layer) = scene.layers[address.layerIndex]
        else { throw WSSVectorFieldEditError.stale }
        try state.field.validate()
        try state.region?.validate()
        let estimate =
            state.field.vectors.count + (state.field.coverage?.count ?? 0)
            + (state.region?.pixels.count ?? 0) * 5 + 4096
        // Budget two in-flight frames, the displayed state and the next upload.
        guard estimate <= (128 * 1024 * 1024 - textureBytes) / 4 else {
            throw WSSVectorFieldEditError.budget
        }
        let replacement = try WSSFlowResources(
            effect: effect, size: layer.transform.localSize,
            field: state.field, region: state.region, sharing: original, device: device)
        let regionBytes = replacement.regions.filter {
            $0.id == effect.flowRegion && $0.size == layer.transform.localSize
        }
        .reduce(0) { $0 + $1.region.allocatedSize + $1.distance.allocatedSize }
        guard
            replacement.fields.textureBytes + regionBytes <= (128 * 1024 * 1024 - textureBytes) / 4
        else { throw WSSVectorFieldEditError.budget }
        let result = WSSStaticResources(scene: scene, sharing: self, flowOverride: replacement)
        var stages = plan.stages
        let old = stages[address.effectIndex]
        var binding = old.binding
        binding.flow = replacement
        binding.field = replacement.fields.fields[effect.flowMap]
        stages[address.effectIndex] = WSSImageEffectPlan.Stage(
            manifestIndex: old.manifestIndex,
            declaredEffect: old.declaredEffect,
            effect: replacement.isActive(effect) ? .flow(effect) : nil, binding: binding)
        result.effectPlans[address.layerIndex] = WSSImageEffectPlan(stages: stages)
        if let field = binding.field {
            result.effectInputs.append(field.vectors)
            if let coverage = field.coverage { result.effectInputs.append(coverage) }
        }
        result.effectInputs += replacement.regions.flatMap { [$0.region, $0.distance] }
        return result
    }
    func sharesPreparedResources(with other: WSSStaticResources) -> Bool {
        family === other.family
    }
    /// The same resources for a still picture: puddles keep their resting shape.
    func stillPicture() -> WSSStaticResources {
        var resting = restingSlimeFlow()
        // Only the first formation of a rectangle source is pictured.
        var single = resting.scene
        for index in single.layers.indices {
            if case .slime(var layer) = single.layers[index], layer.configuration.formations > 1 {
                layer.configuration.formations = 1
                single.layers[index] = .slime(layer)
                resting = WSSStaticResources(scene: single, sharing: resting)
            }
        }
        guard resting.puddleInteraction != nil else { return resting }
        return WSSStaticResources(scene: resting.scene, sharing: resting, interaction: .some(nil))
    }
    /// The same resources with every surface flow resting at its example pose, for
    /// a single frame. Playback starts with nothing on the path.
    func restingSlimeFlow() -> WSSStaticResources {
        guard scene.hasSlimeSurfaceFlow else { return self }
        var resting = scene
        for index in resting.layers.indices {
            if case .slime(var layer) = resting.layers[index], layer.flows {
                layer.configuration.flowSpeed = 0
                resting.layers[index] = .slime(layer)
            }
        }
        // Resting flows release nothing; what else falls keeps its puddles.
        return WSSStaticResources(
            scene: resting, sharing: self,
            interaction: .some(
                try? WSSSlimePuddleInteraction(scene: resting, surfaces: slimePuddles)))
    }
    func updatingFogDrift(_ layer: WSSFogLayer, at index: Int) -> WSSStaticResources? {
        guard fog != nil, scene.layers.indices.contains(index),
            case .fog(let original) = scene.layers[index], original.mask == layer.mask
        else { return nil }
        var updated = scene
        updated.layers[index] = .fog(layer)
        return WSSStaticResources(scene: updated, sharing: self)
    }

    func updatingTransforms(
        from previous: WSSSceneDocumentV1, to candidate: WSSSceneDocumentV1,
        staticCanvas: Bool = false
    ) throws -> WSSStaticResources? {
        guard previous.layers.count == candidate.layers.count,
            scene.layers.count == previous.layers.count
        else { return nil }
        var normalized = candidate
        var updated = scene
        var puddles = slimePuddles
        var texts = texts
        var redistributesStars = false
        for index in previous.layers.indices {
            if case .slimePuddle = previous.layers[index].content,
                case .slimePuddle(let new) = normalized.layers[index].content
            {
                guard let surface = puddles[index] else { return nil }
                if surface.key != new.surface {
                    // Moving, turning and material changes keep the surface. A
                    // prepared one is taken over; on the canvas a resized puddle
                    // stretches until the exact one is ready.
                    // Within one session a mask path keeps its content; another
                    // path needs the mask to be read again.
                    if new.surface.mask == surface.key.mask,
                        let ready = WSSSlimePuddlePrepared.cached(
                            new.surface, device: device, digest: surface.digest)
                    {
                        puddles[index] = ready
                    } else if surface.isEmpty, new.surface.mask == surface.key.mask {
                        // Nothing to compute for an empty shape being resized.
                        puddles[index] = try WSSSlimePuddlePrepared.empty(
                            new.surface, digest: surface.digest, device: device)
                    } else if !staticCanvas || !new.surface.differsOnlyInSize(from: surface.key) {
                        return nil
                    }
                }
                updated.layers[index] = .slimePuddle(new)
                normalized.layers[index].content = previous.layers[index].content
                continue
            }
            if case .slime = previous.layers[index].content,
                case .slime(let new) = normalized.layers[index].content
            {
                updated.layers[index] = .slime(new)
                normalized.layers[index].content = previous.layers[index].content
                continue
            }
            if case .particles = previous.layers[index].content,
                case .particles(let new) = normalized.layers[index].content
            {
                updated.layers[index] = .particles(new)
                normalized.layers[index].content = previous.layers[index].content
                continue
            }
            if case .musicNotes(let old) = previous.layers[index].content,
                case .musicNotes(let new) = normalized.layers[index].content
            {
                guard old.notes.seed == new.notes.seed, old.storedImages == new.storedImages
                else { return nil }
                updated.layers[index] = .musicNotes(new)
                normalized.layers[index].content = previous.layers[index].content
                continue
            }
            if case .text(let old) = previous.layers[index].content,
                case .text(let new) = normalized.layers[index].content
            {
                guard old.storedImages == new.storedImages else { return nil }
                updated.layers[index] = .text(new)
                normalized.layers[index].content = previous.layers[index].content
                continue
            }
            if case .fog(let old) = previous.layers[index].content,
                case .fog(let new) = normalized.layers[index].content
            {
                guard old.mask == new.mask else { return nil }
                updated.layers[index] = .fog(new)
                normalized.layers[index].content = previous.layers[index].content
                continue
            }
            if case .starfield(let old) = previous.layers[index].content,
                case .starfield(let new) = normalized.layers[index].content
            {
                if old.starfield.count != new.starfield.count
                    || old.starfield.seed != new.starfield.seed
                {
                    // Another distribution needs only its own buffer on the canvas; the
                    // images stay prepared. Playback prepares its scene anew.
                    guard staticCanvas else { return nil }
                    redistributesStars = true
                }
                try new.validate()
                updated.layers[index] = .starfield(new)
                normalized.layers[index].content = previous.layers[index].content
                continue
            }
            if case .bubbles = previous.layers[index].content,
                case .bubbles(let new) = normalized.layers[index].content
            {
                try new.validate()
                // A layer that becomes active in a scene without the renderer needs a new
                // preparation.
                if new.bubbles.isEffective && bubbles == nil { return nil }
                // So does a mask that has not been read yet.
                if let mask = new.neededMask, bubbleMasks[mask.asset] == nil { return nil }
                updated.layers[index] = .bubbles(new)
                normalized.layers[index].content = previous.layers[index].content
                continue
            }
            if case .storm = previous.layers[index].content,
                case .storm(let new) = normalized.layers[index].content
            {
                try new.validate()
                updated.layers[index] = .storm(new)
                normalized.layers[index].content = previous.layers[index].content
                continue
            }
            if case .image(let old) = previous.layers[index].content,
                case .image(var new) = normalized.layers[index].content,
                case .image(var native) = updated.layers[index]
            {
                // Region distances are measured in local image pixels. View/layer
                // transforms can share textures, but changing local size cannot.
                if old.transform.size != new.transform.size,
                    old.effects.contains(where: { $0.flowRegionID != nil })
                {
                    return nil
                }
                native.transform = try new.transform.native()
                native.opacity = new.opacity
                native.animation = new.animation
                updated.layers[index] = .image(native)
                new.transform = old.transform
                new.opacity = old.opacity
                new.animation = old.animation
                normalized.layers[index].content = .image(new)
            }
        }
        guard normalized == previous, updated.activeNoteImages == scene.activeNoteImages else {
            return nil
        }
        // Raised notes need their motifs first, computed away from the main thread.
        let relief = WSSMusicNotesReliefDemand(scene: updated)
        guard relief == .init() || musicNotes?.reliefDemand.covers(relief) == true else {
            return nil
        }
        if let textRenderer {
            let demand = WSSTextRenderer.Demand(scene: updated)
            guard textRenderer.isReady(for: demand),
                demand.pictures.allSatisfy({ textPictures[$0] != nil })
            else { return nil }
            // Texts are set and computed ahead, see `WSSTextPreparation`.
            guard let ready = WSSTextPrepared.ready(scene: updated, device: device) else {
                return nil
            }
            texts = ready
        }
        try updated.validate(allowEmpty: staticCanvas)
        // Moving a puddle or a source, or changing a source, changes its plan.
        let (replanned, planStates) = try WSSSlimeTargetPlanner.plan(
            scene: updated, surfaces: puddles)
        if !staticCanvas { updated = replanned }
        let lighting =
            updated.hasEffectiveStormIllumination && stormLighting == nil
            ? try? WSSStormLightingRenderer(device: device) : stormLighting
        let galaxy =
            updated.hasEffectiveMilkyWay && milkyWay == nil
            ? try WSSMilkyWayRenderer(device: device) : milkyWay
        let stars =
            try redistributesStars
            ? starfield.map {
                try WSSStarfieldRenderer(scene: updated, device: device, sharing: $0)
            }
            : starfield
        let paths = try WSSMusicNotesRenderer.preparePaths(
            scene: updated, device: device, previous: self)
        let particleRenderer = try WSSParticlesRenderer.prepare(
            scene: updated, device: device, previous: particles)
        let staffs = try WSSMusicNotesStaffRenderer.prepare(
            scene: updated, device: device, previous: self)
        let staffRenderer =
            staffs.isEmpty
            ? nil : try musicNotesStaffRenderer ?? WSSMusicNotesStaffRenderer(device: device)
        // Only a first switch to surface flow needs its pipeline.
        let flowRenderer =
            updated.hasSlimeSurfaceFlow && slimeFlow == nil
            ? try WSSSlimeFlowRenderer(device: device) : slimeFlow
        let depthRenderer =
            updated.hasSlimeDepth && slimeDepth == nil
            ? try WSSSlimeFlowRenderer(device: device, depth: true) : slimeDepth
        return WSSStaticResources(
            scene: updated, sharing: self, lightingOverride: lighting, milkyWayOverride: galaxy,
            starfieldOverride: stars,
            musicNotesPaths: paths, particlesOverride: .some(particleRenderer),
            staffRenderer: staffRenderer, staffs: staffs,
            slimeFlowRenderer: flowRenderer, slimeDepthRenderer: depthRenderer, puddles: puddles,
            texts: texts,
            interaction: .some(
                staticCanvas
                    ? nil : try WSSSlimePuddleInteraction(scene: updated, surfaces: puddles)),
            states: planStates)
    }
    private func encodeSlimeDepth(
        _ layer: WSSSlimeLayer, side: WSSMusicNotesDepth.Side, time: Double,
        canvas: SIMD2<Float>, crop: SIMD2<Float>, outputWidth: Float,
        takes: [UInt64: WSSSlimePuddleTake], refracting: WSSSlimeFlowRenderer? = nil,
        encoder: MTLRenderCommandEncoder
    ) throws {
        guard layer.configuration.opacity > 0, let depth = layer.depth else { return }
        guard let slimeDepth = refracting ?? slimeDepth else {
            throw WSSSceneError.invalid("missing slime depth renderer")
        }
        let course = try layer.flow(canvasHeight: canvas.y).course
        let frames = try layer.flowFrames(at: time, canvasHeight: canvas.y, takes: takes)
        let drawn = WSSSlimeDepth.pieces(
            front: side == .inFront, frames: frames,
            progress: frames.map { WSSSlimeDepth.progress(of: $0, course: course) },
            depth: depth, pathLength: course.geometricLength)
        slimeDepth.encode(
            drawn.frames, look: .init(layer.configuration), canvas: canvas,
            blend: layer.flowBlend, crop: crop,
            pixelSize: canvas.x * crop.x / max(1, outputWidth),
            depth: .init(
                progress: drawn.progress,
                route: .init(
                    depth: .init(depth, side: side, closed: false),
                    scale: SIMD4(course.geometricLength, 0, 0, 0))),
            encoder: encoder)
    }

    /// Zeroed memory of its own mapping, returned to the system when the data is
    /// released. A freed large heap block stays in the process footprint.
    static func zeroedPages(count: Int) throws -> Data {
        guard count > 0,
            let memory = mmap(nil, count, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0),
            memory != MAP_FAILED
        else { throw WSSSceneError.preparationFailed("image allocation") }
        return Data(bytesNoCopy: memory, count: count, deallocator: .unmap)
    }
    /// JPEG resources: one ImageIO decode into an 8-bit sRGB bitmap (the editor's PNG
    /// normalization), then the existing loader path with private storage. Runs only
    /// when the resource is built, never per frame. The decoded image is released
    /// before the loader allocates its own copy.
    private static func uploadJPEG(
        _ source: CGImageSource, asset: WSSImageAsset, device: MTLDevice, queue: MTLCommandQueue
    ) throws -> MTLTexture {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw WSSSceneError.preparationFailed("image normalization")
        }
        var pixels = try zeroedPages(count: asset.width * asset.height * 4)
        let normalized: CGImage? = try pixels.withUnsafeMutableBytes { buffer in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: asset.width, height: asset.height,
                    bitsPerComponent: 8, bytesPerRow: asset.width * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
                        | CGBitmapInfo.byteOrder32Big.rawValue)
            else { return nil }
            try autoreleasepool {
                guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                    image.width == asset.width, image.height == asset.height,
                    image.bitsPerComponent == 8
                else { throw WSSDocumentError.invalidResource("encoded image") }
                context.draw(
                    image, in: CGRect(x: 0, y: 0, width: asset.width, height: asset.height))
            }
            return context.makeImage()
        }
        guard let normalized else { throw WSSSceneError.preparationFailed("image normalization") }
        defer { withExtendedLifetime(pixels) {} }
        return try MTKTextureLoader(device: device).newTexture(
            cgImage: normalized,
            options: [
                .SRGB: false, .origin: MTKTextureLoader.Origin.topLeft,
                .generateMipmaps: asset.mipmapped,
                .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue),
                .textureStorageMode: NSNumber(value: MTLStorageMode.private.rawValue),
            ])
    }
    private static func upload(_ asset: WSSImageAsset, device: MTLDevice, queue: MTLCommandQueue)
        throws -> MTLTexture
    {
        var pixels: Data
        switch asset.payload {
        case .rgba8(let bytes):
            guard bytes.count == asset.width * asset.height * 4 else {
                throw WSSDocumentError.invalidResource("RGBA byte count")
            }
            pixels = bytes
            pixels.withUnsafeMutableBytes { buffer in
                let bytes = buffer.bindMemory(to: UInt8.self)
                for i in stride(from: 0, to: bytes.count, by: 4) {
                    for c in 0..<3 {
                        bytes[i + c] = UInt8((Int(bytes[i + c]) * Int(bytes[i + 3]) + 127) / 255)
                    }
                }
            }
        case .encoded(let data):
            guard data.count <= 128 * 1024 * 1024,
                let source = CGImageSourceCreateWithData(
                    data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
                CGImageSourceGetCount(source) == 1,
                let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
                    as? [CFString: Any],
                properties[kCGImagePropertyPixelWidth] as? Int == asset.width,
                properties[kCGImagePropertyPixelHeight] as? Int == asset.height
            else { throw WSSDocumentError.invalidResource("encoded image") }
            // JPEG start-of-image signature; the reader already requires a PNG or JPEG file.
            if data.starts(with: [0xFF, 0xD8, 0xFF]) {
                return try uploadJPEG(source, asset: asset, device: device, queue: queue)
            }
            guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                image.width == asset.width, image.height == asset.height,
                image.bitsPerComponent == 8
            else { throw WSSDocumentError.invalidResource("encoded image") }
            if [CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) {
                return try MTKTextureLoader(device: device).newTexture(
                    cgImage: image,
                    options: [
                        .SRGB: false, .origin: MTKTextureLoader.Origin.topLeft,
                        .generateMipmaps: asset.mipmapped,
                        .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue),
                        .textureStorageMode: NSNumber(value: MTLStorageMode.private.rawValue),
                    ])
            }
            pixels = try zeroedPages(count: asset.width * asset.height * 4)
            let success = pixels.withUnsafeMutableBytes { buffer -> Bool in
                guard
                    let context = CGContext(
                        data: buffer.baseAddress, width: asset.width, height: asset.height,
                        bitsPerComponent: 8, bytesPerRow: asset.width * 4,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                            | CGBitmapInfo.byteOrder32Big.rawValue)
                else { return false }
                context.draw(
                    image, in: CGRect(x: 0, y: 0, width: asset.width, height: asset.height))
                return true
            }
            guard success else { throw WSSSceneError.preparationFailed("image normalization") }
        }
        let settings = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: asset.width, height: asset.height,
            mipmapped: asset.mipmapped)
        settings.usage = .shaderRead
        settings.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: settings) else {
            throw WSSSceneError.preparationFailed("image allocation")
        }
        pixels.withUnsafeBytes {
            texture.replace(
                region: MTLRegionMake2D(0, 0, asset.width, asset.height), mipmapLevel: 0,
                withBytes: $0.baseAddress!, bytesPerRow: asset.width * 4)
        }
        if asset.mipmapped {
            guard let command = queue.makeCommandBuffer(),
                let blit = command.makeBlitCommandEncoder()
            else { throw WSSSceneError.preparationFailed("mipmap encoder") }
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
            command.commit()
            command.waitUntilCompleted()
            guard command.status == .completed else {
                throw WSSSceneError.preparationFailed("mipmap generation")
            }
        }
        return texture
    }
    // Compatibility inspection API. Rendering addresses plans by scene-layer index.
    func stages(for layer: WSSImageLayer) -> [WSSImageEffect] {
        effectPlans.values.first { $0.stages.map(\.declaredEffect) == layer.effects }?.effects ?? []
    }
    struct Uniforms {
        var horizontal: SIMD4<Float>
        var vertical: SIMD4<Float>
        var sampling: SIMD4<Float>
    }
    func encode(
        command: MTLCommandBuffer, descriptor: MTLRenderPassDescriptor, size: CGSize,
        time: Double = 0, rippleContext: WSSRippleRenderContext? = nil,
        trailContext: WSSTrailRenderContext? = nil, pointer: SIMD2<Float>? = nil,
        projection: WSSRenderProjection = .cover, advanceTrail: Bool = true,
        stormContext: WSSStormRenderContext? = nil,
        lightingContext: WSSStormLightingRenderContext? = nil
    ) throws {
        // The scene textures serve the storm lighting and the light refraction. Both
        // are off for most scenes, which then keep the single direct pass.
        let refracts = scene.hasSceneRefraction
        if !scene.hasEffectiveStormIllumination && !refracts {
            lightingContext?.discardResources()
        }
        let frame = WSSStormLightingFrame.illumination(scene: scene, at: time)
        let lights = frame.isEffective && stormLighting != nil
        guard lights || refracts,
            descriptor.colorAttachments[0].loadAction == .clear,
            let output = descriptor.colorAttachments[0].texture,
            size == CGSize(width: output.width, height: output.height),
            command.commandQueue.device.registryID == device.registryID,
            !effectInputs.contains(where: { $0 === output })
        else {
            try encodeComposition(
                command: command, descriptor: descriptor, size: size, time: time,
                rippleContext: rippleContext, trailContext: trailContext, pointer: pointer,
                projection: projection, advanceTrail: advanceTrail, stormContext: stormContext)
            return
        }
        let context = lightingContext ?? WSSStormLightingRenderContext(device: device)
        // Without storm lighting the scene is copied into the output at the end, which
        // needs the copy pipeline; without it the scene is drawn directly, unrefracted.
        let copyPipeline = lights ? nil : slimeRefraction.copy
        if !lights && copyPipeline == nil {
            try encodeComposition(
                command: command, descriptor: descriptor, size: size, time: time,
                rippleContext: rippleContext, trailContext: trailContext, pointer: pointer,
                projection: projection, advanceTrail: advanceTrail, stormContext: stormContext)
            return
        }
        guard let lease = context.acquire(output: output, inputs: effectInputs) else {
            try encodeComposition(
                command: command, descriptor: descriptor, size: size, time: time,
                rippleContext: rippleContext, trailContext: trailContext, pointer: pointer,
                projection: projection, advanceTrail: advanceTrail, stormContext: stormContext)
            return
        }
        var completionOwnsLease = false
        // The refraction reads a copy of the scene, kept apart from the scene itself.
        // Where no copy is available the Slime draws as it always did.
        let backdropPool = refracts ? context.backdropPool : nil
        let backdropLease = backdropPool?.acquire(
            output: output, inputs: effectInputs + [lease.texture])
        func releaseLeases() {
            context.release(lease)
            if let backdropPool, let backdropLease { backdropPool.release(backdropLease) }
        }
        defer { if !completionOwnsLease { releaseLeases() } }
        let composition = MTLRenderPassDescriptor()
        composition.colorAttachments[0].texture = lease.texture
        composition.colorAttachments[0].loadAction = .clear
        composition.colorAttachments[0].clearColor = descriptor.colorAttachments[0].clearColor
        composition.colorAttachments[0].storeAction = .store
        try encodeComposition(
            command: command, descriptor: composition, size: size, time: time,
            rippleContext: rippleContext, trailContext: trailContext, pointer: pointer,
            projection: projection, advanceTrail: advanceTrail, stormContext: stormContext,
            backdrop: backdropLease?.texture)
        var written = false
        if lights, let stormLighting {
            written = stormLighting.encode(
                command: command, descriptor: descriptor, input: lease.texture, frame: frame)
        } else if let copyPipeline,
            let encoder = command.makeRenderCommandEncoder(descriptor: descriptor)
        {
            encoder.setRenderPipelineState(copyPipeline)
            encoder.setFragmentTexture(lease.texture, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            written = true
        }
        if !written {
            // A final encoder failure must not advance mutable Trail history twice.
            try encodeComposition(
                command: command, descriptor: descriptor, size: size, time: time,
                rippleContext: rippleContext, trailContext: trailContext, pointer: nil,
                projection: projection, advanceTrail: false, stormContext: stormContext)
        }
        command.addCompletedHandler { _ in releaseLeases() }
        completionOwnsLease = true
    }
    private func encodeComposition(
        command: MTLCommandBuffer, descriptor: MTLRenderPassDescriptor, size: CGSize,
        time: Double, rippleContext: WSSRippleRenderContext?,
        trailContext: WSSTrailRenderContext?, pointer: SIMD2<Float>?,
        projection: WSSRenderProjection, advanceTrail: Bool,
        stormContext: WSSStormRenderContext?, backdrop: MTLTexture? = nil
    ) throws {
        guard time.isFinite, time >= 0 else { throw WSSSceneError.invalid("playback time") }
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
            command.commandQueue.device.registryID == device.registryID,
            let output = descriptor.colorAttachments[0].texture, output.pixelFormat == .bgra8Unorm,
            output.sampleCount == 1, output.device.registryID == device.registryID
        else { throw WSSSceneError.invalid("render target") }
        guard !effectInputs.contains(where: { $0 === output }) else {
            throw WSSSceneError.invalid("effect input/output alias")
        }
        let aspect = Float(size.width / size.height)
        let canvasAspect = Float(scene.width) / Float(scene.height)
        let crop =
            projection == .fullCanvas
            ? SIMD2<Float>(repeating: 1)
            : (aspect > canvasAspect
                ? SIMD2<Float>(1, canvasAspect / aspect) : SIMD2<Float>(aspect / canvasAspect, 1))
        var requests: [WSSImageEffectRenderContext.Target: SIMD2<Int>] = [:]
        for (index, node) in scene.layers.enumerated() {
            guard case .image(let layer) = node, layer.visible,
                let plan = effectPlans[index], plan.intermediateCount > 0
            else { continue }
            let t = layer.transform
            let density = SIMD2(
                Float(size.width) / (Float(scene.width) * crop.x),
                Float(size.height) / (Float(scene.height) * crop.y))
            let width = ceil(simd_length(t.axisX * density))
            let height = ceil(simd_length(t.axisY * density))
            guard width.isFinite, height.isFinite, width >= 1, height >= 1,
                width <= 8192, height <= 8192
            else { throw WSSSceneError.invalid("effect projected dimensions") }
            for scratch in 0..<plan.intermediateCount {
                requests[.init(layer: index, scratch: scratch)] = SIMD2(Int(width), Int(height))
            }
        }
        let lease: WSSImageEffectRenderContext.Lease?
        if requests.isEmpty {
            lease = nil
        } else {
            guard let rippleContext, rippleContext.device.registryID == device.registryID else {
                throw WSSSceneError.invalid("effect stack requires its player's render context")
            }
            lease = try rippleContext.acquire(
                requests: requests, output: output, inputs: effectInputs)
        }
        var completionOwnsLease = false
        defer { if !completionOwnsLease, let lease { rippleContext?.release(lease) } }
        if let lease {
            for (index, node) in scene.layers.enumerated() {
                guard case .image(let layer) = node, layer.visible,
                    let plan = effectPlans[index], plan.intermediateCount > 0,
                    var input = images[layer.asset]
                else { continue }
                for (position, stage) in plan.activeStages.dropLast().enumerated() {
                    guard
                        let target = lease.intermediateTargets[
                            .init(layer: index, scratch: position % 2)],
                        input.texture !== target
                    else {
                        throw WSSSceneError.invalid("effect input/target alias or missing target")
                    }
                    let pass = MTLRenderPassDescriptor()
                    pass.colorAttachments[0].texture = target
                    pass.colorAttachments[0].loadAction = .clear
                    pass.colorAttachments[0].storeAction = .store
                    pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
                    guard let local = command.makeRenderCommandEncoder(descriptor: pass) else {
                        throw WSSSceneError.invalid("effect intermediate encoder")
                    }
                    local.setCullMode(.none)
                    do {
                        try encodeImageStage(
                            stage, input: input, layer: layer,
                            mode: .intermediate, time: time, encoder: local)
                    } catch {
                        local.endEncoding()
                        throw error
                    }
                    local.endEncoding()
                    input = try intermediateImage(target)
                }
            }
        }
        let canvas = SIMD2(Float(scene.width), Float(scene.height))
        let outputSize = SIMD2(output.width, output.height)
        var staffMasks: [Int: WSSMusicNotesStaffRenderer.Mask] = [:]
        if let musicNotesStaffRenderer {
            for (index, mesh) in musicNotesStaffs {
                guard case .musicNotes(let layer) = scene.layers[index], layer.drawsStaff,
                    let staff = layer.staff, staff.enabled, staff.opacity > 0
                else { continue }
                let origin = mesh.origin + SIMD2(Double(layer.region.x), Double(layer.region.y))
                let projection = WSSMusicNotesStaffRenderer.Projection(
                    outputSize: outputSize, canvas: canvas, crop: crop, origin: origin)
                staffMasks[index] = try musicNotesStaffRenderer.prepareMask(
                    mesh, projection: projection, command: command,
                    depth: pathDepthSources.contains(index)
                        && layer.depth?.includesStaff == true
                        ? layer.depth : nil)
            }
        }
        var textDrawings: [Int: WSSTextRenderer.Drawing] = [:]
        if let textRenderer {
            textRenderer.groups.trim()
            for (index, text) in texts {
                guard case .text(let layer) = scene.layers[index],
                    var drawing = try textRenderer.drawing(
                        layer, text: text, canvas: canvas, crop: crop, output: outputSize,
                        time: time, images: images, pictures: textPictures)
                else { continue }
                try textRenderer.encodeGroup(
                    &drawing, output: outputSize, animated: isAnimated, command: command)
                textDrawings[index] = drawing
            }
        }
        guard var encoder = command.makeRenderCommandEncoder(descriptor: descriptor) else {
            throw WSSSceneError.invalid("image encoder")
        }
        encoder.setCullMode(.none)
        // Light refraction ends the encoder and resumes it, so an encoder that could
        // not be resumed must not be ended twice.
        var encoderEnded = false
        func closeEncoder() {
            if !encoderEnded { encoder.endEncoding() }
            encoderEnded = true
        }
        let outputPixels = SIMD2(output.width, output.height)
        let sceneCanvas = SIMD2(Float(scene.width), Float(scene.height))
        let pixelScale = WSSSlimeRefractionKit.scalePixels(
            canvas: sceneCanvas, crop: crop, output: outputPixels)
        /// Copies the area of the scene drawn so far and resumes the layer over it,
        /// with the refracting shaders reading that copy. Returns whether it did.
        func startRefraction(strength: Float, area: WSSSlimeRefractionKit.Area?) throws -> Bool {
            guard let backdrop, let area, strength > 0, let copy = slimeRefraction.copy
            else { return false }
            encoder.endEncoding()
            encoderEnded = true
            guard
                WSSSlimeRefractionKit.encodeCopy(
                    area, from: output, into: backdrop, pipeline: copy, command: command)
            else { throw WSSSceneError.invalid("refraction copy encoder") }
            let resumed = descriptor.copy() as! MTLRenderPassDescriptor
            resumed.colorAttachments[0].loadAction = .load
            guard let next = command.makeRenderCommandEncoder(descriptor: resumed) else {
                throw WSSSceneError.invalid("refraction resume encoder")
            }
            encoder = next
            encoderEnded = false
            encoder.setCullMode(.none)
            encoder.setFragmentTexture(backdrop, index: 12)
            var parameters = SIMD4<Float>(strength, pixelScale, 0, 0)
            encoder.setFragmentBytes(
                &parameters, length: MemoryLayout<SIMD4<Float>>.stride, index: 12)
            return true
        }
        // The area of the output that a layer draws in, with the largest offset.
        func flowArea(_ frames: [WSSSlimeFlow.Frame], blend: Float) -> WSSSlimeRefractionKit.Area? {
            var low = SIMD2<Float>(repeating: .greatestFiniteMagnitude)
            var high = -low
            for frame in frames where frame.visibility > 0 {
                for capsule in frame.capsules {
                    for end in [capsule.a, capsule.b] {
                        low = simd_min(low, SIMD2(end.x, end.y) - end.z)
                        high = simd_max(high, SIMD2(end.x, end.y) + end.z)
                    }
                }
            }
            // The tiles reach beyond the capsules by the margin and the merge reach.
            let reach = WSSSlimeFlow.tileSize + 2 * max(2, blend) + 6
            return WSSSlimeRefractionKit.area(
                low: low - reach, high: high + reach, yDown: true, canvas: sceneCanvas,
                crop: crop, output: outputPixels)
        }
        func puddleArea(
            _ layer: WSSSlimePuddleLayer, surface: WSSSlimePuddlePrepared
        ) -> WSSSlimeRefractionKit.Area? {
            guard let transform = try? layer.nativeTransform() else { return nil }
            let cover = surface.size / surface.key.size
            let halfX = transform.axisX * cover.x / 2
            let halfY = transform.axisY * cover.y / 2
            let corners = [
                transform.center + halfX + halfY, transform.center + halfX - halfY,
                transform.center - halfX + halfY, transform.center - halfX - halfY,
            ]
            // Waves bulge the contour a few pixels.
            return WSSSlimeRefractionKit.area(
                low: corners.reduce(corners[0], simd_min) - 8,
                high: corners.reduce(corners[0], simd_max) + 8, yDown: false,
                canvas: sceneCanvas, crop: crop, output: outputPixels)
        }
        let storms = stormContext ?? WSSStormRenderContext()
        // One evaluation of the drop events serves every puddle and source.
        let taking = puddleInteraction?.frame(at: time)
        // Sources drawn around their target image: behind it and in front of it.
        func drawDepthSources(
            _ sources: [Int], side: WSSMusicNotesDepth.Side, targetDraws: Bool
        ) throws {
            for source in sources {
                if case .particles(let layer) = scene.layers[source], let depth = layer.activeDepth
                {
                    if !targetDraws && side == .inFront { continue }
                    if targetDraws && !depth.usesBothSides && side != depth.start { continue }
                    particles?.encode(
                        layer, index: source, encoder: encoder, canvas: canvas, crop: crop,
                        outputSize: size, time: time,
                        depthSide: targetDraws && depth.usesBothSides ? side : nil)
                    continue
                }
                if case .slime(let layer) = scene.layers[source] {
                    // A refracting layer sees the scene as it is at this side of the
                    // target: its own copy before each of the two draws.
                    var refracting: WSSSlimeFlowRenderer?
                    if layer.configuration.refracts, layer.configuration.opacity > 0,
                        let bent = slimeRefraction.depth,
                        let frames = try? layer.flowFrames(
                            at: time, canvasHeight: canvas.y, takes: taking?.takes[source] ?? [:]),
                        try startRefraction(
                            strength: layer.configuration.refractionStrength,
                            area: flowArea(frames, blend: layer.flowBlend))
                    {
                        refracting = bent
                    }
                    try encodeSlimeDepth(
                        layer, side: side, time: time, canvas: canvas, crop: crop,
                        outputWidth: Float(size.width), takes: taking?.takes[source] ?? [:],
                        refracting: refracting, encoder: encoder)
                    continue
                }
                guard case .musicNotes(let layer) = scene.layers[source] else { continue }
                if layer.depth?.includesStaff == true,
                    let mask = staffMasks[source], let staff = layer.staff
                {
                    musicNotesStaffRenderer?.encode(
                        mask, staff: staff, outputSize: outputSize, encoder: encoder,
                        depthSide: side)
                }
                musicNotes?.encode(
                    layer, path: musicNotesPaths[source], canvas: canvas, crop: crop,
                    time: time, images: images, encoder: encoder, depthSide: side)
            }
        }
        // A nil value stored in this frame's cache marks an exactly edge-on image.
        var imagePoses: [Int: WSSImageTransform?] = [:]
        func imagePose(_ layer: WSSImageLayer, at index: Int) -> WSSImageTransform? {
            guard let animation = layer.animation else { return layer.transform }
            if let cached = imagePoses[index] { return cached }
            let pose = animation.projectedAxes(of: layer.transform, at: time).map { axes in
                var transform = layer.transform
                transform.axisX = axes.x
                transform.axisY = axes.y
                return transform
            }
            imagePoses.updateValue(pose, forKey: index)
            return pose
        }

        for (index, node) in scene.layers.enumerated() where node.visible {
            if case .particles(let layer) = node {
                guard !pathDepthSources.contains(index) else { continue }
                particles?.encode(
                    layer, index: index, encoder: encoder, canvas: canvas, crop: crop,
                    outputSize: size, time: time)
                continue
            }
            if case .musicNotes(let layer) = node {
                if let mask = staffMasks[index], let staff = layer.staff,
                    !pathDepthSources.contains(index) || layer.depth?.includesStaff != true
                {
                    musicNotesStaffRenderer?.encode(
                        mask, staff: staff, outputSize: outputSize, encoder: encoder)
                }
                guard !pathDepthSources.contains(index) else { continue }
                musicNotes?.encode(
                    layer, path: musicNotesPaths[index],
                    canvas: SIMD2(Float(scene.width), Float(scene.height)), crop: crop,
                    time: time, images: images, encoder: encoder)
                continue
            }
            if case .text = node {
                if let drawing = textDrawings[index] {
                    textRenderer?.encode(drawing, output: outputSize, encoder: encoder)
                }
                continue
            }
            if case .slime(let layer) = node {
                let configuration = layer.configuration
                // Drawn at its depth target.
                guard configuration.opacity > 0, !pathDepthSources.contains(index)
                else { continue }
                if layer.flows {
                    do {
                        guard let slimeFlow else {
                            throw WSSSceneError.invalid("missing slime flow renderer")
                        }
                        let canvas = SIMD2(Float(scene.width), Float(scene.height))
                        let frames = try layer.flowFrames(
                            at: time, canvasHeight: canvas.y, takes: taking?.takes[index] ?? [:])
                        var drawer = slimeFlow
                        if configuration.refracts, let bent = slimeRefraction.flow,
                            try startRefraction(
                                strength: configuration.refractionStrength,
                                area: flowArea(frames, blend: layer.flowBlend))
                        {
                            drawer = bent
                        }
                        drawer.encode(
                            frames,
                            look: .init(configuration), canvas: canvas,
                            blend: layer.flowBlend, crop: crop,
                            pixelSize: canvas.x * crop.x / max(1, Float(size.width)),
                            encoder: encoder)
                    } catch {
                        closeEncoder()
                        throw error
                    }
                    continue
                }
                guard let slime, let transform = try? layer.nativeTransform() else {
                    closeEncoder()
                    throw WSSSceneError.invalid("missing or invalid slime render resources")
                }
                let color = configuration.color
                let takes = taking?.takes[index] ?? [:]
                var drawer = slime
                if configuration.refracts, let bent = slimeRefraction.drop {
                    let bounds = WSSSlimePrototypeRenderer.sceneBounds(
                        at: time, configuration: configuration, transform: transform,
                        canvas: canvas, takes: takes)
                    let area = bounds.flatMap {
                        WSSSlimeRefractionKit.area(
                            low: $0.low - 3, high: $0.high + 3, yDown: false, canvas: canvas,
                            crop: crop, output: outputPixels)
                    }
                    do {
                        if try startRefraction(
                            strength: configuration.refractionStrength, area: area)
                        {
                            drawer = bent
                        }
                    } catch {
                        closeEncoder()
                        throw error
                    }
                }
                drawer.encode(
                    at: time,
                    material: .init(
                        tintAndOpacity: SIMD4(color.red, color.green, color.blue, 0.87)),
                    configuration: configuration, transform: transform, canvas: canvas,
                    crop: crop, takes: taking?.takes[index] ?? [:], encoder: encoder)
                continue
            }
            if case .slimePuddle(let layer) = node {
                do {
                    guard let slimePuddle, let surface = slimePuddles[index] else {
                        throw WSSSceneError.invalid("missing slime puddle resources")
                    }
                    var drawer = slimePuddle
                    if layer.configuration.refracts, layer.configuration.opacity > 0,
                        let bent = slimeRefraction.puddle,
                        try startRefraction(
                            strength: layer.configuration.refractionStrength,
                            area: puddleArea(layer, surface: surface))
                    {
                        drawer = bent
                    }
                    try drawer.encode(
                        layer, surface: surface,
                        canvas: SIMD2(Float(scene.width), Float(scene.height)), crop: crop,
                        drops: taking?.drops[index] ?? [], waves: taking?.waves[index] ?? [],
                        time: time, encoder: encoder)
                } catch {
                    closeEncoder()
                    throw error
                }
                continue
            }
            if case .bubbles(let layer) = node {
                let configuration = layer.bubbles
                guard configuration.isEffective else { continue }
                do {
                    guard let bubbles else {
                        throw WSSSceneError.invalid("missing bubbles renderer")
                    }
                    let size = SIMD2(Double(scene.width), Double(scene.height))
                    let mask = layer.mask.flatMap { self.bubbleMasks[$0.asset] }
                    let frame =
                        layer.showsStill
                        ? WSSBubblesModel.still(configuration, canvas: size, mask: mask)
                        : WSSBubblesModel.frame(
                            configuration, canvas: size,
                            time: layer.restart?.layerTime(at: time) ?? time, mask: mask)
                    guard !frame.isEmpty else { continue }
                    var refraction = WSSBubblesRenderer.Refraction.none
                    switch configuration.refraction {
                    case .none: break
                    case .image:
                        // Selection is by the first matching asset, even if its layer is hidden
                        // or transparent. The texture is sampled before its layer opacity/effects.
                        if configuration.refractionStrength > 0,
                            let asset = configuration.refractionImage,
                            let image = images[WSSAssetID(value: asset)],
                            let (sourceIndex, placed) = imageRefractionSource(asset),
                            let pose = imagePose(placed, at: sourceIndex),
                            let weight = WSSBubblesRenderer.imageRefractionWeight(
                                pose: pose, base: placed.animation == nil ? nil : placed.transform),
                            bubbles.supports(.image)
                        {
                            refraction = .image(
                                texture: image.texture, transform: pose, uvScale: image.uvScale,
                                weight: weight)
                        }
                    case .scene:
                        if configuration.refractsScene, bubbles.supports(.scene),
                            let area = WSSBubblesRenderer.area(
                                frame, canvas: sceneCanvas, crop: crop, output: outputPixels),
                            try startRefraction(
                                strength: Float(configuration.refractionStrength), area: area)
                        {
                            refraction = .scene
                        }
                    }
                    try bubbles.encode(
                        frame: frame, configuration: configuration, refraction: refraction,
                        canvas: sceneCanvas, crop: crop, output: outputPixels, encoder: encoder,
                        command: command)
                } catch {
                    closeEncoder()
                    throw error
                }
                continue
            }
            if case .fog(let layer) = node {
                guard hasEffectiveFog(layer) else { continue }
                do {
                    guard let fog else { throw WSSSceneError.invalid("missing fog renderer") }
                    try fog.encode(
                        layer.fog, canvas: SIMD2(Float(scene.width), Float(scene.height)),
                        crop: crop, time: time, encoder: encoder,
                        mask: layer.mask.flatMap { fogMasks.masks[$0.asset] })
                } catch {
                    closeEncoder()
                    throw error
                }
                continue
            }
            if case .starfield(let layer) = node {
                do {
                    guard let starfield else {
                        throw WSSSceneError.invalid("missing starfield renderer")
                    }
                    try starfield.encode(
                        index: index, layer: layer, encoder: encoder,
                        canvas: SIMD2(Float(scene.width), Float(scene.height)), crop: crop,
                        drawableSize: size, time: time, milkyWay: milkyWay)
                } catch {
                    closeEncoder()
                    throw error
                }
                continue
            }
            if case .storm(let layer) = node {
                do {
                    guard let storm else { throw WSSSceneError.invalid("missing storm renderer") }
                    try storm.encode(
                        index: index, layer: layer, encoder: encoder, command: command,
                        context: storms, time: time,
                        canvas: SIMD2(Float(scene.width), Float(scene.height)), crop: crop)
                } catch {
                    closeEncoder()
                    throw error
                }
                continue
            }
            if case .trail(let layer) = node {
                do {
                    guard let trail, let trailContext else {
                        throw WSSSceneError.invalid("trail requires player context")
                    }
                    try trailContext.encode(
                        index: index, layer: layer, renderer: trail,
                        encoder: encoder, time: time, pointer: pointer,
                        canvas: SIMD2(Float(scene.width), Float(scene.height)), crop: crop,
                        advance: advanceTrail)
                } catch {
                    closeEncoder()
                    throw error
                }
                continue
            }
            if case .rain = node {
                rain?.encode(
                    index, encoder: encoder, canvas: SIMD2(Float(scene.width), Float(scene.height)),
                    crop: crop, time: time)
                continue
            }
            guard case .image(let layer) = node else { continue }
            guard let image = images[layer.asset] else {
                closeEncoder()
                throw WSSSceneError.invalid("missing prepared image")
            }
            do {
                guard let plan = effectPlans[index] else {
                    throw WSSSceneError.invalid("missing prepared effect plan")
                }
                let input: Image
                if plan.intermediateCount > 0 {
                    guard
                        let target = lease?.intermediateTargets[
                            .init(layer: index, scratch: (plan.activeStages.count - 2) % 2)]
                    else {
                        throw WSSSceneError.invalid("missing final effect input")
                    }
                    input = try intermediateImage(target)
                } else {
                    input = image
                }
                let pose = imagePose(layer, at: index)
                let targetDraws = pose != nil && layer.opacity > 0
                if let sources = pathDepthPlan[index] {
                    try drawDepthSources(sources, side: .behind, targetDraws: targetDraws)
                }
                if layer.animation == nil || layer.opacity > 0, let pose {
                    try encodeImageStage(
                        plan.activeStages.last, input: input, layer: layer,
                        mode: .composition(crop: crop, pose: pose), time: time, encoder: encoder)
                }
                if let sources = pathDepthPlan[index] {
                    try drawDepthSources(sources, side: .inFront, targetDraws: targetDraws)
                }
            } catch {
                closeEncoder()
                throw error
            }
        }
        closeEncoder()
        if let lease, let rippleContext {
            command.addCompletedHandler { _ in rippleContext.release(lease) }
            completionOwnsLease = true
        }
    }

    static func configureImageBlend(
        _ attachment: MTLRenderPipelineColorAttachmentDescriptor,
        composition: WSSImageLayer.Composition
    ) {
        attachment.isBlendingEnabled = true
        // Replace interpolates toward the legacy replacement color by layer
        // opacity. Its shader already applies layer opacity to the sampled alpha.
        let replacing = composition == .replace
        attachment.sourceRGBBlendFactor = replacing ? .blendAlpha : .one
        attachment.destinationRGBBlendFactor =
            replacing ? .oneMinusBlendAlpha : .oneMinusSourceAlpha
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationAlphaBlendFactor = attachment.destinationRGBBlendFactor
    }

    private func imageRefractionSource(_ asset: String) -> (Int, WSSImageLayer)? {
        for (index, node) in scene.layers.enumerated() {
            if case .image(let layer) = node, layer.asset.value == asset { return (index, layer) }
        }
        return nil
    }

    enum ImageOutputMode {
        // Preserve the frozen neutral output: opacity one, transparent clear + over.
        case intermediate
        case composition(crop: SIMD2<Float>, pose: WSSImageTransform? = nil)
    }

    // One outer contract for every active effect; the caller explicitly supplies
    // either the original image sampling contract or the preceding stage output.
    func encodeImageStage(
        _ stage: WSSImageEffectPlan.Stage?, input: Image, layer: WSSImageLayer,
        mode: ImageOutputMode, time: Double, encoder: MTLRenderCommandEncoder
    ) throws {
        let t = layer.transform
        let composition: WSSImageLayer.Composition
        var u: Uniforms
        switch mode {
        case .intermediate:
            composition = .sourceOver
            u = Uniforms(
                horizontal: SIMD4(2, 0, 0, 2), vertical: SIMD4(0, 2, 0, 2),
                sampling: SIMD4(input.uvScale.x, input.uvScale.y, 1, 0))
        case .composition(let crop, let pose):
            let geometry = pose ?? t
            composition = layer.composition
            u = Uniforms(
                horizontal: SIMD4(
                    geometry.axisX.x, geometry.axisY.x, geometry.center.x,
                    Float(scene.width) * crop.x),
                vertical: SIMD4(
                    geometry.axisX.y, geometry.axisY.y, geometry.center.y,
                    Float(scene.height) * crop.y),
                sampling: SIMD4(
                    input.uvScale.x, input.uvScale.y, layer.opacity,
                    composition == .replace ? 1 : 0))
            if composition == .replace {
                encoder.setBlendColor(red: 0, green: 0, blue: 0, alpha: layer.opacity)
            }
            u.horizontal.z -= Float(scene.width) / 2
            u.vertical.z -= Float(scene.height) / 2
        }
        if stage == nil {
            encoder.setRenderPipelineState(composition == .replace ? replace : sourceOver)
        }
        encoder.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentTexture(input.texture, index: 0)
        encoder.setFragmentSamplerState(input.sampler, index: 0)
        if let stage {
            guard let effect = stage.effect else {
                throw WSSSceneError.invalid("elided stage dispatched")
            }
            switch effect {
            case .ripple(let effect):
                guard let ripple = stage.binding.ripple else {
                    throw WSSSceneError.invalid("missing Ripple stage resources")
                }
                try ripple.bind(
                    effect, size: t.localSize, time: time,
                    composition: composition, encoder: encoder)
            case .flow(let effect):
                guard let flow = stage.binding.flow, let field = stage.binding.field else {
                    throw WSSSceneError.invalid("missing Flow stage resources")
                }
                try flow.bind(
                    effect, size: t.localSize, time: time,
                    composition: composition, encoder: encoder, boundField: field)
            case .clouds(let effect):
                guard let clouds = stage.binding.clouds, stage.binding.noise != nil else {
                    throw WSSSceneError.invalid("missing Clouds stage resources")
                }
                try bindClouds(
                    effect, stage: stage, clouds: clouds, transform: t,
                    time: time, composition: composition, encoder: encoder)
            }
        }
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    private func bindClouds(
        _ effect: WSSCloudsEffect, stage: WSSImageEffectPlan.Stage,
        clouds: WSSCloudsResources, transform t: WSSImageTransform, time: Double,
        composition: WSSImageLayer.Composition, encoder: MTLRenderCommandEncoder
    ) throws {
        let phase = try effect.phase(at: time, orientation: WSSCloudsNoise.orientation)
        let middle = try effect.phase(
            at: time, frequency: WSSCloudsNoise.middleFrequency,
            orientation: WSSCloudsNoise.orientation)
        let detail = try effect.phase(
            at: time, frequency: WSSCloudsNoise.detailFrequency,
            orientation: WSSCloudsNoise.orientation)
        let maskUV = stage.binding.maskUV
        let secondary = effect.secondaryField
        let secondaryPhase = try effect.secondaryPhase(at: time)
        let light = effect.shadingVector / 32 * (1 + effect.softness)
        let primaryLight = SIMD2(
            WSSCloudsNoise.orientation.x * light.x - WSSCloudsNoise.orientation.y * light.y,
            WSSCloudsNoise.orientation.y * light.x + WSSCloudsNoise.orientation.x * light.y)
        let secondaryLight =
            SIMD2(
                WSSCloudsNoise.secondaryOrientation.x * light.x - WSSCloudsNoise
                    .secondaryOrientation.y * light.y,
                WSSCloudsNoise.secondaryOrientation.y * light.x + WSSCloudsNoise
                    .secondaryOrientation.x * light.y)
            * (effect.scale / (secondary?.scale ?? effect.scale))
        var c = WSSCloudsResources.Uniforms(
            domain: SIMD4(
                simd_length(t.axisX) / effect.scale, simd_length(t.axisY) / effect.scale,
                phase.x, phase.y),
            appearance: SIMD4(
                effect.intensity, effect.density, WSSCloudsNoise.middleFrequency,
                WSSCloudsNoise.detailFrequency),
            maskUV: SIMD4(
                maskUV.x, maskUV.y, WSSCloudsNoise.orientation.x,
                WSSCloudsNoise.orientation.y),
            detailPhases: SIMD4(middle.x, middle.y, detail.x, detail.y),
            secondary: SIMD4(
                simd_length(t.axisX) / (secondary?.scale ?? effect.scale),
                simd_length(t.axisY) / (secondary?.scale ?? effect.scale),
                secondaryPhase.x, secondaryPhase.y),
            controls: SIMD4(
                secondary == nil ? 0 : effect.secondaryInfluence, effect.brightness,
                effect.shadingAmount, effect.softness),
            lightSteps: SIMD4(
                primaryLight.x, primaryLight.y, secondaryLight.x, secondaryLight.y))
        encoder.setRenderPipelineState(
            effect.softness > 0
                ? (composition == .replace ? cloudsSoftReplace! : cloudsSoftOver!)
                : effect.isExtended
                    ? (composition == .replace
                        ? cloudsExtendedReplace! : cloudsExtendedOver!)
                    : (composition == .replace ? cloudsReplace! : cloudsOver!))
        encoder.setFragmentBytes(
            &c, length: MemoryLayout<WSSCloudsResources.Uniforms>.stride, index: 1)
        encoder.setFragmentTexture(stage.binding.noise, index: 1)
        encoder.setFragmentTexture(stage.binding.mask ?? clouds.white, index: 2)
        encoder.setFragmentSamplerState(clouds.noiseSampler, index: 1)
        encoder.setFragmentSamplerState(clouds.maskSampler, index: 2)
    }

    private func intermediateImage(_ texture: MTLTexture) throws -> Image {
        guard let sampler = ripple?.sampler ?? vectorFields?.sampler ?? clouds?.maskSampler else {
            throw WSSSceneError.invalid("missing intermediate sampler")
        }
        return Image(texture: texture, sampler: sampler, uvScale: SIMD2(1, 1))
    }
    static let shader = """
        #include <metal_stdlib>
        using namespace metal;
        struct ImageTransform { float4 horizontal, vertical, sampling; };
        struct ImageVertex { float4 position [[position]]; float2 uv; };
        vertex ImageVertex imageQuad(uint corner [[vertex_id]], constant ImageTransform &t [[buffer(0)]]) {
            float2 cornerUV = float2(corner % 2, corner / 2);
            float2 q = cornerUV - 0.5;
            float x = (dot(t.horizontal.xy, q) + t.horizontal.z) * 2 / t.horizontal.w;
            float y = (dot(t.vertical.xy, q) + t.vertical.z) * 2 / t.vertical.w;
            return { float4(x, y, 0, 1), float2(cornerUV.x, 1-cornerUV.y) };
        }
        fragment float4 imageColor(ImageVertex v [[stage_in]], constant ImageTransform &t [[buffer(0)]], texture2d<float> image [[texture(0)]], sampler filtering [[sampler(0)]]) {
            float4 pixel = image.sample(filtering, v.uv * t.sampling.xy);
            if (t.sampling.w > 0.5) {
                return float4(pixel.a > 0 ? pixel.rgb / pixel.a : float3(0), pixel.a * t.sampling.z);
            }
            return pixel * t.sampling.z;
        }
        """
}

extension WSSScene {
    fileprivate var activeNoteImages: Set<WSSAssetID> {
        var ids = Set<WSSAssetID>()
        for case .musicNotes(let layer) in layers {
            if let surface = layer.activeSurface {
                ids.insert(WSSAssetID(value: surface.image.asset))
            }
        }
        for case .text(let layer) in layers {
            if let surface = layer.activeSurface {
                ids.insert(WSSAssetID(value: surface.image.asset))
            }
        }
        return ids
    }
}
