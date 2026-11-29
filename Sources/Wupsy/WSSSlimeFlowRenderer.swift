import Metal
import simd

/// Draws one surface flow segment in local tiles. Coverage is the union of all
/// capsules, evaluated once per pixel, so overlaps never add opacity.
struct WSSSlimeFlowRenderer {
    struct Look {
        init() {}

        init(_ configuration: WSSSlimeConfiguration) {
            color = configuration.color
            reflection = configuration.reflectionColor
            gloss = configuration.gloss
            opacity = configuration.opacity
        }

        var color = WSSSlimeConfiguration().color
        var reflection = WSSSlimeConfiguration.defaultReflectionColor
        /// Body alpha, as in the accepted Slime material.
        var density: Float = 0.87
        var gloss: Float = 1
        var opacity: Float = 1
    }

    private let device: MTLDevice
    private let pipeline: MTLRenderPipelineState

    init(device: MTLDevice) throws {
        self.device = device
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "slimeFlowVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "slimeFlowFragment")
        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = .bgra8Unorm
        attachment.isBlendingEnabled = true
        attachment.sourceRGBBlendFactor = .one
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
    }

    /// `pixelSize` is the length of one output pixel in scene pixels.
    func encode(
        _ frame: WSSSlimeFlow.Frame, look: Look, canvas: SIMD2<Float>,
        crop: SIMD2<Float> = SIMD2(repeating: 1), pixelSize: Float = 1,
        tileSize: Float = WSSSlimeFlow.tileSize, encoder: MTLRenderCommandEncoder
    ) {
        guard frame.visibility > 0, look.opacity > 0, !frame.capsules.isEmpty else { return }
        let margin = max(2, 1.5 * pixelSize)
        let bins = WSSSlimeFlow.tiles(frame.capsules, margin: margin, size: tileSize)
        guard !bins.tiles.isEmpty else { return }
        // One allocation per segment and frame holds all three lists.
        func aligned(_ length: Int) -> Int { (length + 255) & ~255 }
        let capsuleLength = frame.capsules.count * MemoryLayout<WSSSlimeFlow.Capsule>.stride
        let indexLength = bins.indices.count * MemoryLayout<UInt32>.stride
        let tileLength = bins.tiles.count * MemoryLayout<WSSSlimeFlow.Tiles.Tile>.stride
        let indexOffset = aligned(capsuleLength)
        let tileOffset = indexOffset + aligned(indexLength)
        guard let lists = device.makeBuffer(length: tileOffset + tileLength) else { return }
        func copy<T>(_ values: [T], to offset: Int) {
            values.withUnsafeBytes {
                lists.contents().advanced(by: offset).copyMemory(
                    from: $0.baseAddress!, byteCount: $0.count)
            }
        }
        copy(frame.capsules, to: 0)
        copy(bins.indices, to: indexOffset)
        copy(bins.tiles, to: tileOffset)
        let projection = [
            SIMD4(canvas.x, canvas.y, tileSize, margin), SIMD4(crop.x, crop.y, 0, 0),
        ]
        let parameters = [
            SIMD4(look.color.red, look.color.green, look.color.blue, look.density),
            SIMD4(frame.visibility, look.gloss, look.opacity, 0),
            SIMD4(look.reflection.red, look.reflection.green, look.reflection.blue, margin),
        ]
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(lists, offset: tileOffset, index: 0)
        projection.withUnsafeBytes {
            encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 1)
        }
        encoder.setFragmentBuffer(lists, offset: 0, index: 0)
        encoder.setFragmentBuffer(lists, offset: indexOffset, index: 1)
        parameters.withUnsafeBytes {
            encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 2)
        }
        encoder.drawPrimitives(
            type: .triangleStrip, vertexStart: 0, vertexCount: 4,
            instanceCount: bins.tiles.count)
    }

    private static let shader = """
        #include <metal_stdlib>
        using namespace metal;

        \(WSSSlimePrototypeRenderer.materialSource)

        struct Tile { float2 origin; uint first; uint count; };
        struct Capsule { float4 a; float4 b; };
        struct Raster {
            float4 position [[position]];
            float2 p;
            uint first [[flat]];
            uint count [[flat]];
        };

        vertex Raster slimeFlowVertex(
            uint id [[vertex_id]], uint instance [[instance_id]],
            constant Tile *tiles [[buffer(0)]], constant float4 *projection [[buffer(1)]]
        ) {
            Tile tile = tiles[instance];
            float2 p = tile.origin + float2(id & 1, id >> 1) * projection[0].z;
            float2 clip = (float2(p.x, projection[0].y - p.y) / projection[0].xy * 2 - 1)
                / projection[1].xy;
            return { float4(clip, 0, 1), p, tile.first, tile.count };
        }

        struct Hit {
            float distance;
            float radius;
            float height;
            float2 slope;
            // The part of the slope across the piece. Zero weight for beads.
            float2 across;
            float directed;
        };

        Hit flowPiece(float2 p, Capsule c) {
            float2 axis = c.b.xy - c.a.xy;
            float lengthSquared = max(dot(axis, axis), 0.00001f);
            float t = clamp(dot(p - c.a.xy, axis) / lengthSquared, 0.0, 1.0);
            float2 delta = p - mix(c.a.xy, c.b.xy, t);
            float r = mix(c.a.z, c.b.z, t);
            float inverseLength = rsqrt(lengthSquared);
            float2 tangent = axis * inverseLength;
            float2 lateral = float2(tangent.y, -tangent.x);
            float taper = clamp((c.a.z - c.b.z) * inverseLength, -0.5f, 0.5f);
            float2 slope = delta / max(r, 0.1f) + tangent * taper;
            // The reflection breakup of the filament, here carried by the material.
            float m = mix(c.a.w, c.b.w, t);
            slope += lateral * (0.13f * sin(m * 0.16f) + 0.06f * sin(m * 0.37f));
            float distance = length(delta);
            float2 bounded = slope * rsqrt(max(1.0f, dot(slope, slope)));
            float directed = step(0.001f, dot(axis, axis));
            float2 across = (bounded - tangent * dot(bounded, tangent)) * directed;
            return {
                distance - r, r, sqrt(max(0.0f, r * r - distance * distance)), slope, across,
                directed
            };
        }

        fragment float4 slimeFlowFragment(
            Raster in [[stage_in]], constant Capsule *capsules [[buffer(0)]],
            constant uint *indices [[buffer(1)]], constant float4 *params [[buffer(2)]]
        ) {
            float2 p = in.p;
            float margin = params[2].w;
            float aa = max(length(dfdx(p)) + length(dfdy(p)), 0.001) * 0.5;
            float nearest = margin;
            float highest = 0;
            for (uint i = 0; i < in.count; ++i) {
                Hit hit = flowPiece(p, capsules[indices[in.first + i]]);
                if (hit.distance < margin) {
                    nearest = min(nearest, hit.distance);
                    highest = max(highest, hit.height);
                }
            }
            if (nearest >= aa) return float4(0);
            // Shade the tallest surfaces and blend them, so that joints, tight
            // turns and crossings have no creases.
            float2 slope = float2(0);
            float radius = 0;
            float total = 0;
            float2 across = float2(0);
            float squared = 0;
            float directed = 0;
            for (uint i = 0; i < in.count; ++i) {
                Hit hit = flowPiece(p, capsules[indices[in.first + i]]);
                if (hit.distance < margin) {
                    float weight = exp((hit.height - highest) / 1.5f)
                        * (1 - smoothstep(0.0f, margin, hit.distance));
                    slope += hit.slope * weight;
                    radius += hit.radius * weight;
                    across += hit.across * weight;
                    squared += dot(hit.across, hit.across) * weight;
                    directed += hit.directed * weight;
                    total += weight;
                }
            }
            if (total <= 0) return float4(0);
            slope /= total;
            radius /= total;
            // Where opposing flanks meet in a crease, their blend seems to face
            // the viewer and would catch both lights as a fine bright line. No
            // real surface is there, so it reflects nothing. The flanks of an
            // ordinary surface agree, so its reflections stay unchanged.
            float2 mean = across / max(directed, 0.00001f);
            float disagreement = max(0.0f, squared / max(directed, 0.00001f) - dot(mean, mean));
            float reflectivity = 1 - smoothstep(0.035f, 0.2f, disagreement);
            float coverage = (1 - smoothstep(-aa, aa, nearest)) * smoothstep(0.0f, aa, radius)
                * params[1].x;
            Surface surface = { nearest, radius, slope };
            float thickness = smoothstep(0.0, 9.0, radius);
            return shadeMaterial(
                surface, params[0], coverage, thickness, params[1].y * reflectivity, params[2].rgb)
                * params[1].z;
        }
        """
}
