import CryptoKit
import Metal
import simd

/// The prepared surface of one puddle: its local texture and what later hit
/// tests need. Immutable, and shared by every puddle with the same surface.
final class WSSSlimePuddlePrepared: @unchecked Sendable {
    let key: WSSSlimePuddleSurfaceKey
    let texture: MTLTexture
    /// Signed distance to the contour in scene pixels per texel, negative inside.
    let distance: [Float]
    /// Scene pixels covered by the texture, including its padding.
    let size: SIMD2<Float>
    /// The connected area of each texel, which waves do not leave.
    let areas: [UInt8]
    let areaTexture: MTLTexture
    /// Content of the painted mask, empty for a generated shape.
    let digest: Data
    /// A painted mask without material.
    private(set) var isEmpty = false

    private let extentLock = NSLock()
    /// Placements whose extent is kept, at most eight.
    var cachedExtentCount: Int {
        extentLock.lock()
        defer { extentLock.unlock() }
        return extents.count
    }
    private var extents: [[Float]: (low: Float, high: Float)] = [:]

    /// Lowest and highest scene Y of the material for one placement of the surface, measured
    /// once (the target planning asks again after every change of a source). At most
    /// a few placements are kept, the newest.
    func verticalExtent(_ key: [Float], measure: () -> (low: Float, high: Float)) -> (
        low: Float, high: Float
    ) {
        extentLock.lock()
        if let found = extents[key] {
            extentLock.unlock()
            return found
        }
        extentLock.unlock()
        let value = measure()
        extentLock.lock()
        if extents.count >= 8 { extents.removeAll(keepingCapacity: true) }
        extents[key] = value
        extentLock.unlock()
        return value
    }
    /// What a moving drain adds: the flow texture (phase, and potential for the inflow) and
    /// its format, phase range, potential range and speed reference. Nil without movement.
    let flowTexture: MTLTexture?
    let flowSetup: SIMD4<Float>

    private init(
        key: WSSSlimePuddleSurfaceKey, digest: Data, field: WSSSlimePuddleField,
        flow: WSSSlimeDrainBaked? = nil, device: MTLDevice
    ) throws {
        self.key = key
        self.digest = digest
        if let flow, flow.layout != .none {
            flowTexture = try WSSSlimePuddleRenderer.flowTexture(flow, device: device)
            flowSetup = SIMD4(
                Float(flow.layout.rawValue), flow.phaseRange, flow.potentialRange,
                flow.speedReference)
        } else {
            flowTexture = nil
            flowSetup = .zero
        }
        texture = try WSSSlimePuddleRenderer.texture(field, device: device)
        distance = field.distance
        size = field.size
        areas = WSSSlimePuddleField.areas(field.distance, width: field.width)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Uint, width: field.width, height: field.height, mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let areaTexture = device.makeTexture(descriptor: descriptor) else {
            throw WSSSceneError.preparationFailed("slime puddle areas")
        }
        areas.withUnsafeBytes {
            areaTexture.replace(
                region: MTLRegionMake2D(0, 0, field.width, field.height), mipmapLevel: 0,
                withBytes: $0.baseAddress!, bytesPerRow: field.width)
        }
        self.areaTexture = areaTexture
    }

    var textureBytes: Int {
        texture.allocatedSize + areaTexture.allocatedSize + (flowTexture?.allocatedSize ?? 0)
    }

    /// The area at a position in the puddle's rectangle, Y down.
    func area(at local: SIMD2<Float>) -> UInt8 {
        let p =
            (local + SIMD2(repeating: WSSSlimePuddleField.padding)) / size
            * SIMD2(Float(texture.width), Float(texture.height))
        let x = min(max(Int(p.x), 0), texture.width - 1)
        let y = min(max(Int(p.y), 0), texture.height - 1)
        return areas[y * texture.width + x]
    }

    /// Signed distance at a position in the puddle's rectangle, Y down. Beyond
    /// the field it is a lower bound, so that no step towards it passes material.
    func signedDistance(at local: SIMD2<Float>) -> Float {
        let low = SIMD2<Float>(repeating: -WSSSlimePuddleField.padding)
        // Within the outermost texel centers, where the field is sampled.
        let inside = simd_clamp(local, low + 1.5, low + size - 1.5)
        let value = WSSSlimePuddleField.sample(
            distance, width: texture.width, height: texture.height, size: size, at: inside)
        let gap = simd_distance(local, inside)
        // All material lies within the field, so it is at least the gap away.
        return gap > 0 ? max(value - gap, gap) : value
    }

    private struct Entry: Hashable {
        let device: UInt64
        let key: WSSSlimePuddleSurfaceKey
        /// Equal relative paths of two wallpapers may hold different masks.
        let digest: Data
    }
    private struct Weak {
        weak var value: WSSSlimePuddlePrepared?
    }
    // Only what some prepared scene still holds stays alive.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var live: [Entry: Weak] = [:]
    nonisolated(unsafe) private static var preparationCount = 0

    /// Counts surface preparations, which unchanged shapes must not repeat.
    static var preparations: Int {
        lock.lock()
        defer { lock.unlock() }
        return preparationCount
    }

    static func cached(
        _ key: WSSSlimePuddleSurfaceKey, device: MTLDevice, digest: Data = Data()
    ) -> WSSSlimePuddlePrepared? {
        lock.lock()
        defer { lock.unlock() }
        return live[Entry(device: device.registryID, key: key, digest: digest)]?.value
    }

    static func digest(_ mask: WSSMaskBitmap) -> Data {
        var hash = SHA256()
        for value in [mask.width, mask.height] {
            withUnsafeBytes(of: UInt32(value)) { hash.update(bufferPointer: $0) }
        }
        hash.update(data: mask.pixels)
        return Data(hash.finalize())
    }

    /// A surface from any field, without the cache; for tests and later masks.
    static func uncached(
        _ key: WSSSlimePuddleSurfaceKey, field: WSSSlimePuddleField, device: MTLDevice
    ) throws -> WSSSlimePuddlePrepared {
        try WSSSlimePuddlePrepared(key: key, digest: Data(), field: field, device: device)
    }

    /// The temporary mask, height and normal data are released on return.
    /// `painted` is the mask of a custom shape, otherwise the contour is generated.
    static func make(
        _ key: WSSSlimePuddleSurfaceKey, painted: WSSMaskBitmap? = nil,
        drained: WSSMaskBitmap? = nil, device: MTLDevice
    ) throws -> WSSSlimePuddlePrepared {
        guard (painted == nil) == (key.mask == nil) else { throw WSSSlimePuddleError.maskMissing }
        guard (drained == nil) == (key.drain == nil), key.drain == nil || painted != nil else {
            throw WSSSlimePuddleError.drainMaskMissing
        }
        let slimeDigest = painted.map(Self.digest) ?? Data()
        let drainDigest = drained.map(Self.digest) ?? Data()
        let digest = slimeDigest + drainDigest
        if let value = cached(key, device: device, digest: digest) { return value }
        if let painted, !painted.hasMaterial {
            return try empty(key, digest: digest, device: device)
        }
        if let drained, let painted,
            let result = try drainedField(
                key, slime: painted, slimeDigest: slimeDigest, drain: drained,
                drainDigest: drainDigest)
        {
            return store(
                try WSSSlimePuddlePrepared(
                    key: key, digest: digest, field: result.field, flow: result.baked,
                    device: device),
                device: device)
        }
        let mask =
            try painted
            ?? WSSSlimePuddleOutline.mask(
                size: key.size, seed: key.seed, irregularity: key.irregularity)
        let field = try WSSSlimePuddleField(
            mask: mask, size: key.size,
            parameters: .init(
                rim: key.rimWidth, doming: key.doming, undulation: key.undulation, seed: key.seed))
        return store(
            try WSSSlimePuddlePrepared(key: key, digest: digest, field: field, device: device),
            device: device)
    }

    /// The surface of a mask without material, cheap enough to follow a drag.
    static func empty(_ key: WSSSlimePuddleSurfaceKey, digest: Data, device: MTLDevice) throws
        -> WSSSlimePuddlePrepared
    {
        if let value = cached(key, device: device, digest: digest) { return value }
        let result = try WSSSlimePuddlePrepared(
            key: key, digest: digest,
            field: WSSSlimePuddleField(emptyRectangle: key.size), device: device)
        result.isEmpty = true
        return store(result, device: device)
    }

    private static func store(_ result: WSSSlimePuddlePrepared, device: MTLDevice)
        -> WSSSlimePuddlePrepared
    {
        lock.lock()
        defer { lock.unlock() }
        live = live.filter { $0.value.value != nil }
        live[Entry(device: device.registryID, key: result.key, digest: result.digest)] = Weak(
            value: result)
        preparationCount += 1
        return result
    }
}

/// Draws one prepared puddle in its local rectangle with the Slime material.
struct WSSSlimePuddleRenderer {
    /// The body alpha of the accepted Slime material.
    static let density: Float = 0.87

    private let pipeline: MTLRenderPipelineState
    /// The same puddle while it takes drops, and their parts beyond it.
    private let taking: MTLRenderPipelineState
    private let beyond: MTLRenderPipelineState
    private let splash: MTLRenderPipelineState
    private let device: MTLDevice

    init(device: MTLDevice, refraction: Bool = false) throws {
        self.device = device
        var options: MTLCompileOptions?
        if refraction {
            let variant = MTLCompileOptions()
            variant.preprocessorMacros = ["SLIME_REFRACT": NSNumber(value: 1)]
            options = variant
        }
        let library = try device.makeLibrary(source: Self.shader, options: options)
        func state(_ vertex: String, _ fragment: String, refracts: Bool = false)
            throws -> MTLRenderPipelineState
        {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            let attachment = descriptor.colorAttachments[0]!
            attachment.pixelFormat = .bgra8Unorm
            // The refracting fragments compose the result themselves, from the
            // target they read. Drops beyond the puddle and splashes still blend.
            attachment.isBlendingEnabled = !(refraction && refracts)
            attachment.sourceRGBBlendFactor = .one
            attachment.sourceAlphaBlendFactor = .one
            attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
            attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        pipeline = try state("slimePuddleVertex", "slimePuddleFragment", refracts: true)
        taking = try state("slimePuddleVertex", "slimePuddleTakingFragment", refracts: true)
        beyond = try state("slimePuddleDropVertex", "slimePuddleDropFragment")
        splash = try state("slimeSplashVertex", "slimeSplashFragment")
    }

    /// One taken drop as the shader reads it.
    private struct Drop {
        var place: SIMD4<Float>
        var frame: SIMD4<Float>
        var state: SIMD4<Float>
        var pieces: SIMD4<Float>
        var color: SIMD4<Float>
        var reflection: SIMD4<Float>
        var bounds: SIMD4<Float>
    }

    /// The local texture of a field; made once per prepared field.
    static func texture(_ field: WSSSlimePuddleField, device: MTLDevice) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Snorm, width: field.width, height: field.height, mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw WSSSceneError.preparationFailed("slime puddle texture")
        }
        field.texels.withUnsafeBytes {
            texture.replace(
                region: MTLRegionMake2D(0, 0, field.width, field.height), mipmapLevel: 0,
                withBytes: $0.baseAddress!,
                bytesPerRow: field.width * MemoryLayout<SIMD4<Int16>>.stride)
        }
        return texture
    }

    /// The flow texture of a moving drain: phase codes, with the potential for the inflow.
    static func flowTexture(_ flow: WSSSlimeDrainBaked, device: MTLDevice) throws -> MTLTexture {
        let single = flow.layout == .single2
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: single ? .r16Unorm : .rg16Unorm, width: flow.width, height: flow.height,
            mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw WSSSceneError.preparationFailed("slime puddle flow")
        }
        let region = MTLRegionMake2D(0, 0, flow.width, flow.height)
        if single, let codes = flow.flowSingle {
            codes.withUnsafeBytes {
                texture.replace(
                    region: region, mipmapLevel: 0, withBytes: $0.baseAddress!,
                    bytesPerRow: flow.width * 2)
            }
        } else if let pairs = flow.flowDual {
            pairs.withUnsafeBytes {
                texture.replace(
                    region: region, mipmapLevel: 0, withBytes: $0.baseAddress!,
                    bytesPerRow: flow.width * 4)
            }
        } else {
            throw WSSSceneError.preparationFailed("slime puddle flow")
        }
        return texture
    }

    /// Scene coordinates have Y up. A surface prepared for another size is
    /// stretched to the layer's rectangle.
    func encode(
        _ layer: WSSSlimePuddleLayer, surface: WSSSlimePuddlePrepared, canvas: SIMD2<Float>,
        crop: SIMD2<Float> = SIMD2(repeating: 1),
        drops: [WSSSlimePuddleInteraction.Taken] = [],
        waves: [WSSSlimePuddleInteraction.Wave] = [], time: Double = 0,
        encoder: MTLRenderCommandEncoder
    ) throws {
        let configuration = layer.configuration
        guard configuration.opacity > 0 else { return }
        let transform = try layer.nativeTransform()
        // The texture reaches beyond the rectangle by its padding.
        let cover = surface.size / surface.key.size
        let unitX = simd_normalize(transform.axisX)
        let unitY = simd_normalize(transform.axisY)
        let color = configuration.color
        let reflection = configuration.reflectionColor
        let parameters =
            [
                SIMD4(transform.center.x, transform.center.y, canvas.x, canvas.y),
                SIMD4(
                    transform.axisX.x * cover.x, transform.axisX.y * cover.x,
                    transform.axisY.x * cover.y, transform.axisY.y * cover.y),
                SIMD4(unitX.x, unitX.y, unitY.x, unitY.y),
                SIMD4(crop.x, crop.y, surface.size.x, surface.size.y),
                SIMD4(color.red, color.green, color.blue, Self.density),
                SIMD4(reflection.red, reflection.green, reflection.blue, configuration.gloss),
                SIMD4(configuration.opacity, WSSSlimePuddleField.distanceRange, 0, 0),
            ] + drainParameters(layer, surface: surface, time: time)
        let resting = drops.isEmpty && waves.isEmpty
        encoder.setRenderPipelineState(resting ? pipeline : taking)
        parameters.withUnsafeBytes {
            encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 0)
            encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0)
        }
        encoder.setFragmentTexture(surface.texture, index: 0)
        // Without a moving drain the main texture stands in, which is never read then.
        encoder.setFragmentTexture(surface.flowTexture ?? surface.texture, index: 2)
        guard !resting else {
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            return
        }
        var values: [Drop] = []
        var capsules: [WSSSlimeFlow.Capsule] = []
        for drop in drops where drop.visibility > 0 && drop.squash.x > 0 && drop.squash.y > 0 {
            // A box around everything of the drop, for skipping distant pixels.
            var reach = max(drop.radii.x * drop.squash.x, drop.radii.y * drop.squash.y)
            for capsule in drop.capsules {
                for end in [capsule.a, capsule.b] {
                    reach = max(
                        reach,
                        (simd_length(SIMD2(end.x, end.y)) + end.z)
                            * max(drop.squash.x, drop.squash.y))
                }
            }
            reach += 4
            let material = drop.material
            values.append(
                Drop(
                    place: SIMD4(drop.center.x, drop.center.y, drop.along.x, drop.along.y),
                    frame: SIMD4(drop.across.x, drop.across.y, drop.radii.x, drop.radii.y),
                    state: SIMD4(drop.squash.x, drop.squash.y, drop.sinking, drop.merges ? 1 : 0),
                    pieces: SIMD4(
                        Float(capsules.count), Float(drop.capsules.count), drop.visibility,
                        material.compensation),
                    color: SIMD4(
                        material.color.red, material.color.green, material.color.blue,
                        material.density),
                    reflection: SIMD4(
                        material.reflectionColor.red, material.reflectionColor.green,
                        material.reflectionColor.blue, material.gloss),
                    bounds: SIMD4(
                        drop.center.x - reach, drop.center.y - reach, reach * 2, material.opacity
                    )))
            capsules += drop.capsules
        }
        if capsules.isEmpty {
            capsules = [.init(a: .zero, b: .zero)]
        }
        // As many entries as drops are being taken; the source budgets bound them.
        guard
            let dropBuffer = device.makeBuffer(
                bytes: values.isEmpty
                    ? [
                        Drop(
                            place: .zero, frame: .zero, state: .zero, pieces: .zero, color: .zero,
                            reflection: .zero, bounds: .zero)
                    ] : values,
                length: max(1, values.count) * MemoryLayout<Drop>.stride),
            let capsuleBuffer = device.makeBuffer(
                bytes: capsules,
                length: capsules.count * MemoryLayout<WSSSlimeFlow.Capsule>.stride)
        else { throw WSSSceneError.invalid("slime puddle drop buffers") }
        let shown = waves.suffix(WSSSlimePuddleInteraction.maximumWaves)
        var waveValues = shown.flatMap {
            [
                SIMD4($0.local.x, $0.local.y, $0.age, $0.strength),
                SIMD4(Float($0.area), $0.radius, 0, 0),
            ]
        }
        if waveValues.isEmpty { waveValues = [.zero, .zero] }
        waveValues.withUnsafeBytes {
            encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 4)
        }
        encoder.setFragmentTexture(surface.areaTexture, index: 1)
        let reaction = [
            configuration.reaction.dent, configuration.reaction.wave,
            SIMD4(
                configuration.wavePerspective, Float(WSSSlimePuddleInteraction.waveLifetime),
                surface.size.x, surface.size.y),
        ]
        reaction.withUnsafeBytes {
            encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 5)
        }
        var count = SIMD4<Float>(
            Float(values.count), Float(shown.count), WSSSlimePuddleField.padding, 0)
        encoder.setVertexBuffer(dropBuffer, offset: 0, index: 1)
        encoder.setFragmentBuffer(dropBuffer, offset: 0, index: 1)
        encoder.setFragmentBuffer(capsuleBuffer, offset: 0, index: 2)
        encoder.setFragmentBytes(&count, length: MemoryLayout<SIMD4<Float>>.stride, index: 3)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        if !values.isEmpty {
            encoder.setRenderPipelineState(beyond)
            encoder.drawPrimitives(
                type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: values.count)
        }
        try splashes(layer, waves: waves, canvas: canvas, crop: crop, encoder: encoder)
    }

    /// Format, motion, travel and the flow texture's ranges; all zero for a puddle whose
    /// drain does not move.
    private func drainParameters(
        _ layer: WSSSlimePuddleLayer, surface: WSSSlimePuddlePrepared, time: Double
    ) -> [SIMD4<Float>] {
        guard surface.flowTexture != nil, layer.drain.motion != .none,
            layer.effectiveDrainMask != nil
        else { return [.zero, .zero, .zero] }
        let drain = layer.drain
        let texture = surface.flowTexture!
        // Waves and structure move along the flow by the distance travelled so far.
        let travel = Float(time) * drain.speed
        return [
            SIMD4(surface.flowSetup.x, drain.motion == .waves ? 1 : 2, travel, 0),
            SIMD4(
                surface.flowSetup.y, surface.flowSetup.z, surface.flowSetup.w, drain.detail),
            SIMD4(
                1 / Float(texture.width), 1 / Float(texture.height), WSSSlimePuddleField.padding, 0),
        ]
    }

    /// Splashes lie above their own puddle and below every later layer. They are
    /// not clipped to the contour.
    private func splashes(
        _ layer: WSSSlimePuddleLayer, waves: [WSSSlimePuddleInteraction.Wave],
        canvas: SIMD2<Float>, crop: SIMD2<Float>, encoder: MTLRenderCommandEncoder
    ) throws {
        let configuration = layer.configuration
        guard configuration.splashes, configuration.impactReactions else { return }
        var impacts: [SplashImpact] = []
        for wave in WSSSlimeSplash.impacts(waves) {
            let droplets = try WSSSlimeSplash.droplets(wave, puddle: layer)
            if !droplets.isEmpty { impacts.append(Self.splashImpact(droplets)) }
        }
        guard !impacts.isEmpty else { return }
        let tint = configuration.color
        let shine = configuration.reflectionColor
        let parameters = [
            SIMD4(canvas.x, canvas.y, crop.x, crop.y),
            SIMD4(tint.red, tint.green, tint.blue, Self.density),
            SIMD4(shine.red, shine.green, shine.blue, configuration.gloss),
            SIMD4(configuration.opacity, 0, 0, 0),
        ]
        encoder.setRenderPipelineState(splash)
        parameters.withUnsafeBytes {
            encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 0)
            encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0)
        }
        impacts.withUnsafeBytes {
            encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 1)
            encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1)
        }
        encoder.drawPrimitives(
            type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: impacts.count)
    }

    /// One impact as the shader reads it: a box and per droplet its center and
    /// axis, then radii and visibility.
    private struct SplashImpact {
        var bounds: SIMD4<Float>
        var droplets:
            (
                SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
                SIMD4<Float>, SIMD4<Float>
            )
    }

    private static func splashImpact(_ droplets: [WSSSlimeSplash.Droplet]) -> SplashImpact {
        var values = [SIMD4<Float>](repeating: .zero, count: 8)
        var low = SIMD2<Float>(repeating: .greatestFiniteMagnitude)
        var high = -low
        for (index, drop) in droplets.prefix(WSSSlimeSplash.maximumPerImpact).enumerated() {
            values[index * 2] = SIMD4(drop.center.x, drop.center.y, drop.axis.x, drop.axis.y)
            values[index * 2 + 1] = SIMD4(drop.radii.x, drop.radii.y, drop.visibility, 0)
            let reach = max(drop.radii.x, drop.radii.y) + 3
            low = simd_min(low, drop.center - reach)
            high = simd_max(high, drop.center + reach)
        }
        return SplashImpact(
            bounds: SIMD4(low.x, low.y, high.x, high.y),
            droplets: (
                values[0], values[1], values[2], values[3], values[4], values[5], values[6],
                values[7]
            ))
    }

    private static let shader = """
        #include <metal_stdlib>
        using namespace metal;

        \(WSSSlimePrototypeRenderer.materialSource)

        struct Capsule { float4 a; float4 b; float4 fade; };
        \(WSSSlimeFlowRenderer.pieceSource)

        struct Raster { float4 position [[position]]; float2 uv; };

        vertex Raster slimePuddleVertex(uint id [[vertex_id]], constant float4 *params [[buffer(0)]]) {
            // The first texture row is the top of the puddle.
            float2 uv = float2(id & 1, id >> 1);
            float2 scene = params[0].xy + params[1].xy * (uv.x - 0.5) + params[1].zw * (0.5 - uv.y);
            float2 clip = (scene / params[0].zw * 2 - 1) / params[3].xy;
            return { float4(clip, 0, 1), uv };
        }

        // ---- drain: movement of the surface towards the opening --------------------
        // P[7] format (0 none, 1 phase, 2 phase and potential), variant (1 waves, 2 waves with
        // structure), travel in px; P[8] phase range, potential range, speed reference,
        // structure strength; P[9] 1 / flow texture size, padding.
        float drainHash(float2 p) {
            p = fract(p * float2(123.34f, 456.21f));
            p += dot(p, p + 45.32f);
            return fract(p.x * p.y);
        }

        float drainNoise(float2 p) {
            float2 i = floor(p);
            float2 f = fract(p);
            f = f * f * f * (f * (f * 6 - 15) + 10);
            return mix(mix(drainHash(i), drainHash(i + float2(1, 0)), f.x),
                mix(drainHash(i + float2(0, 1)), drainHash(i + float2(1, 1)), f.x), f.y);
        }

        float drainBump(float2 q) {
            return drainNoise(q / 46.0f) + 0.5f * drainNoise(q / 21.0f + 9.0f);
        }

        // The normal and thickness of a moving drain; the lowering is already in the texture.
        float4 drainSurface(
            float4 value, float distance, float2 uv, constant float4 *P,
            texture2d<float> flow
        ) {
            int format = int(P[7].x);
            if (format == 0) { return value; }
            constexpr sampler linear(coord::normalized, filter::linear, address::clamp_to_edge);
            constexpr sampler nearest(coord::normalized, filter::nearest, address::clamp_to_edge);
            if (flow.sample(nearest, uv).x < 0.5f / 65535.0f) { return value; }
            float4 c = flow.sample(linear, uv);
            float D = (c.x * 65535.0f - 1.0f) * (P[8].x / 65534.0f);
            float2 e = P[9].xy;
            float2 texel = P[3].zw * e;
            float floorCode = 0.5f / 65535.0f;
            bool potential = format == 2;
            float2 cm = flow.sample(linear, uv - float2(e.x, 0)).xy;
            float2 cp = flow.sample(linear, uv + float2(e.x, 0)).xy;
            float2 dm = flow.sample(linear, uv - float2(0, e.y)).xy;
            float2 dp = flow.sample(linear, uv + float2(0, e.y)).xy;
            float center = potential ? c.y : c.x;
            float xm = potential ? cm.y : cm.x;
            float xp = potential ? cp.y : cp.x;
            float ym = potential ? dm.y : dm.x;
            float yp = potential ? dp.y : dp.x;
            if (cm.x < floorCode) { xm = center; }
            if (cp.x < floorCode) { xp = center; }
            if (dm.x < floorCode) { ym = center; }
            if (dp.x < floorCode) { yp = center; }
            float scale = potential ? P[8].y : P[8].x / 65534.0f * 65535.0f;
            float2 g = float2(xp - xm, yp - ym) * scale / (2 * texel);
            float len = length(g);
            float2 vel = float2(0);
            if (potential) {
                if (len > 1e-6f) { vel = -g / len * clamp(len / P[8].z, 0.12f, 1.0f); }
            } else if (len > 0.02f) {
                vel = -g / len;
            }
            float speed = length(vel);
            if (speed <= 0.001f) { return value; }
            float2 dir = vel / speed;
            float travel = P[7].z;
            float2 n = value.xy;
            float inner = smoothstep(0.5f, 14.0f, -distance);
            const float lambda = 44.0f;
            float phase = 6.2832f * (D + travel) / lambda;
            float fade = smoothstep(2.0f, 14.0f, D) * inner * smoothstep(0.02f, 0.3f, speed);
            n += dir * (1.7f * P[8].w * 6.2832f / lambda * cos(phase) * fade);
            if (P[7].y > 1.5f) {
                const float cycle = 90.0f;
                float2 p = uv * P[3].zw - P[9].z;
                float2 shift = float2(0);
                for (int i = 0; i < 2; ++i) {
                    float f = fract(travel / cycle + 0.5f * float(i));
                    float w = 1 - abs(2 * f - 1);
                    float2 q = p - dir * (cycle * f);
                    const float h = 1.3f;
                    float hx = drainBump(q - float2(h, 0)) - drainBump(q + float2(h, 0));
                    float hy = drainBump(q - float2(0, h)) - drainBump(q + float2(0, h));
                    shift += w * float2(hx, hy) / (2 * h);
                }
                float fadeShift = inner * smoothstep(1.0f, 10.0f, D) * smoothstep(0.02f, 0.3f, speed);
                n += shift * (8.0f * P[8].w * fadeShift);
            }
            return float4(n, value.z, value.w);
        }

        fragment float4 slimePuddleFragment(
            Raster in [[stage_in]], constant float4 *params [[buffer(0)]],
            texture2d<float> field [[texture(0)]], texture2d<float> flow [[texture(2)]]
            SLIME_REFRACT_ARGUMENTS
        ) {
            constexpr sampler linear(coord::normalized, filter::linear, address::clamp_to_edge);
            float4 value = field.sample(linear, in.uv);
            float distance = value.z * params[6].y;
            value = drainSurface(value, distance, in.uv, params, flow);
            // Local length of one output pixel, as for the other Slime coverage.
            float2 size = params[3].zw;
            float aa = max(length(dfdx(in.uv) * size) + length(dfdy(in.uv) * size), 0.001) * 0.5;
            float coverage = 1 - smoothstep(-aa, aa, distance);
            if (coverage <= 0) { discard_fragment(); }
            // Stored normals are local with Y down. The light stays fixed on screen.
            float2 normal = params[2].xy * value.x - params[2].zw * value.y;
            Surface surface;
            surface.distance = distance;
            surface.radius = 0;
            surface.slope = float2(normal.x, -normal.y);
            return SLIME_REFRACTED(
                shadeMaterial(surface, params[4], coverage, value.w, params[5].w, params[5].rgb)
                    * params[6].x,
                distance, 20.0f, surface.slope, coverage);
        }

        // An impact: position, age and strength, then area and drop radius.
        struct Wave { float4 at; float4 area; };

        // Taking drops: positions of drops are scene pixels with Y down.
        struct Drop {
            float4 place; float4 frame; float4 state; float4 pieces; float4 color;
            float4 reflection; float4 bounds;
        };

        bool dropNear(float2 p, Drop drop, float margin) {
            float2 local = p - drop.bounds.xy;
            return all(local >= -margin) && all(local <= drop.bounds.z + margin);
        }

        // The surface of a drop and the coverage it is drawn with.
        struct Shape { float distance; float radius; float2 slope; float coverage; float nominal;
            float reflectivity; };

        Shape dropShape(float2 p, Drop drop, constant Capsule *capsules, float aa) {
            float2 offset = p - drop.place.xy;
            float2 across = drop.frame.xy;
            float2 along = drop.place.zw;
            float2 squash = max(drop.state.xy, 0.001f);
            Shape shape = { 1000, 0, float2(0), 0, 0, 1 };
            uint count = uint(drop.pieces.y);
            if (count == 0) {
                // The ellipse of a falling filament drop, as its source shades it.
                float2 radii = max(drop.frame.zw * squash, 0.01f);
                float2 q = float2(dot(offset, across), dot(offset, along)) / radii;
                float smaller = min(radii.x, radii.y);
                shape.distance = (length(q) - 1) * smaller;
                shape.radius = radii.x;
                shape.slope = q * smaller / radii;
                shape.nominal = radii.x;
                shape.coverage = (1 - smoothstep(-aa, aa, shape.distance)) * drop.pieces.z;
            } else {
                // A surface flow drop: the same blend of its capsules.
                float2 point = drop.place.xy + offset / squash;
                float scale = min(squash.x, squash.y);
                uint first = uint(drop.pieces.x);
                float margin = 2;
                float nearest = margin;
                float highest = 0;
                float2 local = point - drop.place.xy;
                for (uint i = 0; i < count; ++i) {
                    Hit hit = flowPiece(local, capsules[first + i]);
                    if (hit.distance < margin) {
                        nearest = min(nearest, hit.distance);
                        highest = max(highest, hit.height);
                    }
                }
                if (nearest >= margin) { return shape; }
                float2 slope = 0;
                float radius = 0;
                float total = 0;
                float2 side = 0;
                float squared = 0;
                float directed = 0;
                float nominal = 0;
                for (uint i = 0; i < count; ++i) {
                    Hit hit = flowPiece(local, capsules[first + i]);
                    if (hit.distance < margin) {
                        float weight = exp((hit.height - highest) / 1.5f)
                            * (1 - smoothstep(0.0f, margin, hit.distance));
                        nominal += hit.radius * drop.pieces.w * weight;
                        slope += hit.slope * weight;
                        radius += hit.radius * weight;
                        side += hit.across * weight;
                        squared += dot(hit.across, hit.across) * weight;
                        directed += hit.directed * weight;
                        total += weight;
                    }
                }
                if (total <= 0) { return shape; }
                float2 mean = side / max(directed, 0.00001f);
                float disagreement =
                    max(0.0f, squared / max(directed, 0.00001f) - dot(mean, mean));
                shape.reflectivity = 1 - smoothstep(0.035f, 0.2f, disagreement);
                shape.distance = nearest * scale;
                shape.radius = radius / total;
                shape.slope = slope / total;
                shape.nominal = nominal / total;
                shape.coverage = (1 - smoothstep(-aa, aa, shape.distance))
                    * smoothstep(0.0f, aa, shape.radius) * drop.pieces.z;
            }
            // A vanishing drop must not leave an antialiased dot behind.
            shape.coverage *= smoothstep(0.0f, 0.08f, min(squash.x, squash.y));
            return shape;
        }

        // Replaces what lies below inside `amount`, without adding opacity.
        float4 replaceBelow(float4 below, float4 above, float amount) {
            if (below.a <= 0) { return above * amount; }
            if (above.a <= 0) { return below; }
            float alpha = mix(below.a, max(below.a, above.a), amount);
            float3 color = mix(below.rgb / below.a, above.rgb / above.a, amount);
            return float4(color * alpha, alpha);
        }

        // `under` is the puddle surface at this pixel, whose look a sinking drop
        // takes over.
        float4 addDrop(
            float4 below, float2 p, Drop drop, constant Capsule *capsules, float aa,
            constant float4 *params, float2 under
        ) {
            if (!dropNear(p, drop, 2)) { return below; }
            Shape shape = dropShape(p, drop, capsules, aa);
            if (shape.coverage <= 0) { return below; }
            float sinking = drop.state.z;
            float taken = smoothstep(0.0f, 0.9f, sinking);
            float flat = smoothstep(0.0f, 0.8f, sinking);
            Surface surface;
            surface.distance = shape.distance;
            surface.radius = shape.radius;
            surface.slope = mix(shape.slope, under, flat);
            float4 material = mix(drop.color, params[4], taken);
            float4 reflection = mix(drop.reflection, params[5], taken);
            float opacity = mix(drop.bounds.w, params[6].x, taken);
            float thickness = mix(smoothstep(0.0f, 9.0f, shape.nominal), 1.0f, flat);
            float4 shaded = shadeMaterial(
                surface, material, 1, thickness,
                reflection.w * mix(shape.reflectivity, 1.0f, flat), reflection.rgb) * opacity;
            return replaceBelow(below, shaded, shape.coverage);
        }

        fragment float4 slimePuddleTakingFragment(
            Raster in [[stage_in]], constant float4 *params [[buffer(0)]],
            constant Drop *drops [[buffer(1)]], constant Capsule *capsules [[buffer(2)]],
            constant float4 &count [[buffer(3)]], constant Wave *waves [[buffer(4)]],
            constant float4 *reaction [[buffer(5)]], texture2d<float> field [[texture(0)]],
            texture2d<uint> areas [[texture(1)]], texture2d<float> flow [[texture(2)]]
            SLIME_REFRACT_ARGUMENTS
        ) {
            constexpr sampler linear(coord::normalized, filter::linear, address::clamp_to_edge);
            float4 value = field.sample(linear, in.uv);
            float distance = value.z * params[6].y;
            value = drainSurface(value, distance, in.uv, params, flow);
            // Dent, wave and contour bulge in the puddle's own pixels, Y down.
            float2 local = in.uv * reaction[2].zw - count.z;
            uint2 texel = uint2(
                clamp(in.uv, 0.0f, 0.9999f) * float2(areas.get_width(), areas.get_height()));
            float area = float(areas.read(texel).r);
            float4 dent = reaction[0];
            float4 ring = reaction[1];
            // Flattening across the puddle's own width axis.
            float flattening = reaction[2].x;
            float lifetime = reaction[2].y;
            float2 push = 0;
            float bulge = 0;
            for (uint i = 0; i < uint(count.y); ++i) {
                Wave wave = waves[i];
                // A wave never leaves its connected area.
                if (wave.area.x != area) { continue; }
                float age = wave.at.z;
                float2 offset = local - wave.at.xy;
                float2 circle = float2(offset.x, offset.y / flattening);
                float r = length(circle);
                // The normal of the ellipse, so that slopes are not amplified.
                float2 normal = float2(circle.x, circle.y / flattening);
                float2 outward = normal / max(length(normal), 0.001f);
                float window = (1 - smoothstep(lifetime - 0.6f, lifetime, age))
                    * smoothstep(0.0f, 0.08f, age) * wave.at.w;
                float radius = wave.area.y;
                float sigma = 1.4f * radius + 12 * age;
                float height = -dent.x * exp(-age / dent.z) * cos(dent.y * age)
                    * exp(-r * r / (sigma * sigma));
                float derivative = height * (-2 * r / (sigma * sigma));
                float u = (r - ring.x * age) / ring.y;
                derivative += dent.w * exp(-age / ring.z) / (1 + r / 160) * exp(-u * u)
                    * (-2 * u * cos(2.2f * u) - 2.2f * sin(2.2f * u)) / ring.y;
                push -= outward * derivative * window;
                float reach = 2.4f * radius;
                bulge += ring.w * exp(-age / 0.35f) * cos(dent.y * age)
                    * exp(-r * r / (reach * reach)) * window;
            }
            // Bounded, however many impacts overlap.
            float strength = length(push);
            if (strength > 0.0001f) { push *= min(strength, 0.7f) / strength; }
            float original = distance;
            distance -= clamp(bulge, -4.0f, 6.0f);
            float2 size = params[3].zw;
            float aa = max(length(dfdx(in.uv) * size) + length(dfdy(in.uv) * size), 0.001) * 0.5;
            float2 scene = params[0].xy + params[1].xy * (in.uv.x - 0.5)
                + params[1].zw * (0.5 - in.uv.y);
            float2 p = float2(scene.x, params[0].w - scene.y);
            float pixel = max(length(dfdx(p)) + length(dfdy(p)), 0.001) * 0.5;
            float2 surfaceNormal = value.xy + push * smoothstep(0.0f, 10.0f, -distance);
            float2 normal = params[2].xy * surfaceNormal.x - params[2].zw * surfaceNormal.y;
            float2 under = float2(normal.x, -normal.y);
            // The puddle contour reaches towards a drop merging into it.
            float merged = distance;
            for (uint i = 0; i < uint(count.x); ++i) {
                float sinking = drops[i].state.z;
                float k = 12 * smoothstep(0.0f, 0.3f, sinking)
                    * (1 - smoothstep(0.6f, 1.0f, sinking)) * drops[i].state.w;
                if (k <= 0 || !dropNear(p, drops[i], 16)) { continue; }
                float other = dropShape(p, drops[i], capsules, pixel).distance;
                float h = max(k - abs(distance - other), 0.0f) / k;
                merged -= h * h * k * 0.25f;
            }
            float coverage = 1 - smoothstep(-aa, aa, merged);
            float4 color = 0;
            if (coverage > 0) {
                Surface surface;
                surface.distance = merged;
                surface.radius = 0;
                surface.slope = under;
                // A pulled out contour needs the thickness of its new edge. Only what the
                // edge ramp gained there is added, so that the thickness of the interior
                // and of untouched edges stays as stored.
                float ramp = smoothstep(-1.0f, 6.0f, -merged);
                float thickness = merged < distance
                    ? max(value.w, ramp)
                    : bulge != 0
                        ? value.w + max(0.0f, ramp - smoothstep(-1.0f, 6.0f, -original))
                        : value.w;
                color = shadeMaterial(
                    surface, params[4], coverage, thickness, params[5].w, params[5].rgb)
                    * params[6].x;
            }
            for (uint i = 0; i < uint(count.x); ++i) {
                color = addDrop(color, p, drops[i], capsules, pixel, params, under);
            }
            if (color.a <= 0) { discard_fragment(); }
            return SLIME_REFRACTED(color, merged, 20.0f, under, coverage);
        }

        struct DropRaster {
            float4 position [[position]];
            float2 p;
            uint instance [[flat]];
        };

        vertex DropRaster slimePuddleDropVertex(
            uint id [[vertex_id]], uint instance [[instance_id]],
            constant float4 *params [[buffer(0)]], constant Drop *drops [[buffer(1)]]
        ) {
            Drop drop = drops[instance];
            float2 p = drop.bounds.xy + float2(id & 1, id >> 1) * drop.bounds.z;
            float2 scene = float2(p.x, params[0].w - p.y);
            float2 clip = (scene / params[0].zw * 2 - 1) / params[3].xy;
            return { float4(clip, 0, 1), p, instance };
        }

        fragment float4 slimePuddleDropFragment(
            DropRaster in [[stage_in]], constant float4 *params [[buffer(0)]],
            constant Drop *drops [[buffer(1)]], constant Capsule *capsules [[buffer(2)]],
            constant float4 &count [[buffer(3)]]
        ) {
            // The puddle's own quad already drew everything inside it.
            float2 scene = float2(in.p.x, params[0].w - in.p.y);
            float2 offset = scene - params[0].xy;
            float2 local = float2(dot(offset, params[2].xy), dot(offset, params[2].zw));
            float2 extent = float2(length(params[1].xy), length(params[1].zw)) * 0.5;
            if (all(abs(local) <= extent)) { discard_fragment(); }
            float aa = max(length(dfdx(in.p)) + length(dfdy(in.p)), 0.001) * 0.5;
            // Overlapping drops are composed once, by the first of their quads.
            for (uint i = 0; i < in.instance; ++i) {
                if (dropNear(in.p, drops[i], 0)
                    && dropShape(in.p, drops[i], capsules, aa).coverage > 0) {
                    discard_fragment();
                }
            }
            if (dropShape(in.p, drops[in.instance], capsules, aa).coverage <= 0) {
                discard_fragment();
            }
            float4 color = 0;
            for (uint i = in.instance; i < uint(count.x); ++i) {
                color = addDrop(color, in.p, drops[i], capsules, aa, params, float2(0));
            }
            return color;
        }

        struct SplashRaster { float4 position [[position]]; float2 p; uint instance [[flat]]; };
        struct SplashImpact { float4 bounds; float4 droplets[8]; };

        vertex SplashRaster slimeSplashVertex(
            uint id [[vertex_id]], uint instance [[instance_id]],
            constant float4 *params [[buffer(0)]], constant SplashImpact *impacts [[buffer(1)]]
        ) {
            float4 box = impacts[instance].bounds;
            float2 p = mix(box.xy, box.zw, float2(id & 1, id >> 1));
            return { float4((p / params[0].xy * 2 - 1) / params[0].zw, 0, 1), p, instance };
        }

        fragment float4 slimeSplashFragment(
            SplashRaster in [[stage_in]], constant float4 *params [[buffer(0)]],
            constant SplashImpact *impacts [[buffer(1)]]
        ) {
            float2 p = in.p;
            float aa = max(length(dfdx(p)) + length(dfdy(p)), 0.001) * 0.5;
            float coverage = 0, distance = 1000, radius = 0;
            float2 slope = 0;
            for (uint i = 0; i < \(WSSSlimeSplash.maximumPerImpact); ++i) {
                float4 place = impacts[in.instance].droplets[i * 2];
                float4 form = impacts[in.instance].droplets[i * 2 + 1];
                if (form.z <= 0 || form.y <= 0.05) { continue; }
                float2 axis = place.zw;
                float2 side = float2(-axis.y, axis.x);
                float2 offset = p - place.xy;
                float2 q = float2(dot(offset, axis), dot(offset, side)) / form.xy;
                // A slightly uneven, rounded contour.
                float turn = atan2(q.y, q.x);
                float uneven = 1 + 0.07 * sin(3 * turn + 5 * axis.x);
                float smaller = min(form.x, form.y);
                float d = (length(q) / uneven - 1) * smaller;
                // A droplet below a pixel fades instead of leaving a dot.
                float own = (1 - smoothstep(-aa, aa, d)) * form.z * smoothstep(0.0, 1.0, smaller);
                if (d < distance) {
                    distance = d;
                    radius = smaller;
                    float2 local = q * smaller / form.xy;
                    slope = axis * local.x + side * local.y;
                }
                coverage = max(coverage, own);
            }
            if (coverage <= 0) { discard_fragment(); }
            Surface surface;
            surface.distance = distance;
            surface.radius = radius;
            // The material shades with Y down.
            surface.slope = float2(slope.x, -slope.y);
            float thickness = smoothstep(0.0, 4.0, radius);
            return shadeMaterial(
                    surface, params[1], coverage, thickness, params[2].w, params[2].rgb)
                * params[3].x;
        }
        """
}
