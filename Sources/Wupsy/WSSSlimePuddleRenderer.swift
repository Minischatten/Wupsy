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

    private init(
        key: WSSSlimePuddleSurfaceKey, texture: MTLTexture, distance: [Float], size: SIMD2<Float>
    ) {
        self.key = key
        self.texture = texture
        self.distance = distance
        self.size = size
    }

    private struct Entry: Hashable {
        let device: UInt64
        let key: WSSSlimePuddleSurfaceKey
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

    static func cached(_ key: WSSSlimePuddleSurfaceKey, device: MTLDevice)
        -> WSSSlimePuddlePrepared?
    {
        lock.lock()
        defer { lock.unlock() }
        return live[Entry(device: device.registryID, key: key)]?.value
    }

    /// The temporary mask, height and normal data are released on return.
    static func make(_ key: WSSSlimePuddleSurfaceKey, device: MTLDevice) throws
        -> WSSSlimePuddlePrepared
    {
        if let value = cached(key, device: device) { return value }
        let mask = try WSSSlimePuddleOutline.mask(
            size: key.size, seed: key.seed, irregularity: key.irregularity)
        let field = try WSSSlimePuddleField(
            mask: mask, size: key.size,
            parameters: .init(
                rim: key.rimWidth, doming: key.doming, undulation: key.undulation, seed: key.seed))
        let result = WSSSlimePuddlePrepared(
            key: key, texture: try WSSSlimePuddleRenderer.texture(field, device: device),
            distance: field.distance, size: field.size)
        lock.lock()
        defer { lock.unlock() }
        live = live.filter { $0.value.value != nil }
        live[Entry(device: device.registryID, key: key)] = Weak(value: result)
        preparationCount += 1
        return result
    }
}

/// Draws one prepared puddle in its local rectangle with the Slime material.
struct WSSSlimePuddleRenderer {
    /// The body alpha of the accepted Slime material.
    static let density: Float = 0.87

    private let pipeline: MTLRenderPipelineState

    init(device: MTLDevice) throws {
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "slimePuddleVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "slimePuddleFragment")
        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = .bgra8Unorm
        attachment.isBlendingEnabled = true
        attachment.sourceRGBBlendFactor = .one
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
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

    /// Scene coordinates have Y up. A surface prepared for another size is
    /// stretched to the layer's rectangle.
    func encode(
        _ layer: WSSSlimePuddleLayer, surface: WSSSlimePuddlePrepared, canvas: SIMD2<Float>,
        crop: SIMD2<Float> = SIMD2(repeating: 1), encoder: MTLRenderCommandEncoder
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
        let parameters = [
            SIMD4(transform.center.x, transform.center.y, canvas.x, canvas.y),
            SIMD4(
                transform.axisX.x * cover.x, transform.axisX.y * cover.x,
                transform.axisY.x * cover.y, transform.axisY.y * cover.y),
            SIMD4(unitX.x, unitX.y, unitY.x, unitY.y),
            SIMD4(crop.x, crop.y, surface.size.x, surface.size.y),
            SIMD4(color.red, color.green, color.blue, Self.density),
            SIMD4(reflection.red, reflection.green, reflection.blue, configuration.gloss),
            SIMD4(configuration.opacity, WSSSlimePuddleField.distanceRange, 0, 0),
        ]
        encoder.setRenderPipelineState(pipeline)
        parameters.withUnsafeBytes {
            encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 0)
            encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0)
        }
        encoder.setFragmentTexture(surface.texture, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    private static let shader = """
        #include <metal_stdlib>
        using namespace metal;

        \(WSSSlimePrototypeRenderer.materialSource)

        struct Raster { float4 position [[position]]; float2 uv; };

        vertex Raster slimePuddleVertex(uint id [[vertex_id]], constant float4 *params [[buffer(0)]]) {
            // The first texture row is the top of the puddle.
            float2 uv = float2(id & 1, id >> 1);
            float2 scene = params[0].xy + params[1].xy * (uv.x - 0.5) + params[1].zw * (0.5 - uv.y);
            float2 clip = (scene / params[0].zw * 2 - 1) / params[3].xy;
            return { float4(clip, 0, 1), uv };
        }

        fragment float4 slimePuddleFragment(
            Raster in [[stage_in]], constant float4 *params [[buffer(0)]],
            texture2d<float> field [[texture(0)]]
        ) {
            constexpr sampler linear(coord::normalized, filter::linear, address::clamp_to_edge);
            float4 value = field.sample(linear, in.uv);
            float distance = value.z * params[6].y;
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
            return shadeMaterial(
                    surface, params[4], coverage, value.w, params[5].w, params[5].rgb)
                * params[6].x;
        }
        """
}
