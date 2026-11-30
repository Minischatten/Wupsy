import Metal
import simd

/// Draws one puddle with its impact reactions and the direct drops. Puddle and
/// drops share one coverage: a drop over the puddle replaces its surface instead
/// of adding a second layer of material.
struct WSSSlimePuddleImpactRenderer {
    /// How the surface answers an impact, for comparison in the prototype.
    enum Reaction: String, CaseIterable {
        case soft, heavy, ringing

        /// Dent depth, rebound rate, dent decay, wave height.
        var dent: SIMD4<Float> {
            switch self {
            case .soft: return SIMD4(9, 9, 0.35, 4)
            case .heavy: return SIMD4(24, 6, 0.8, 2.5)
            case .ringing: return SIMD4(8, 11, 0.4, 7)
            }
        }

        /// Wave speed, wave width, wave decay, contour bulge.
        var wave: SIMD4<Float> {
            switch self {
            case .soft: return SIMD4(90, 22, 0.75, 5)
            case .heavy: return SIMD4(55, 30, 0.8, 7)
            case .ringing: return SIMD4(130, 17, 0.95, 4)
            }
        }
    }

    struct Material {
        var look = WSSSlimeFlowRenderer.Look()

        fileprivate var values: [SIMD4<Float>] {
            [
                SIMD4(look.color.red, look.color.green, look.color.blue, look.density),
                SIMD4(
                    look.reflection.red, look.reflection.green, look.reflection.blue, look.gloss),
                SIMD4(look.opacity, 0, 0, 0),
            ]
        }
    }

    /// Enough for the densest prototype situation, falling drops included.
    static let maximumDrops = 128
    /// Lowest wave perspective, as a factor; flatter waves turn into lines.
    static let minimumPerspective: Float = 0.25

    private let device: MTLDevice
    private let puddle: MTLRenderPipelineState
    private let drops: MTLRenderPipelineState

    init(device: MTLDevice) throws {
        self.device = device
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        func state(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            let attachment = descriptor.colorAttachments[0]!
            attachment.pixelFormat = .bgra8Unorm
            attachment.isBlendingEnabled = true
            attachment.sourceRGBBlendFactor = .one
            attachment.sourceAlphaBlendFactor = .one
            attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
            attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        puddle = try state("puddleImpactVertex", "puddleImpactFragment")
        drops = try state("puddleDropVertex", "puddleDropFragment")
    }

    /// The local area labels of a field; made once per prepared field.
    func texture(labels: [UInt8], width: Int, height: Int) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Uint, width: width, height: height, mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw WSSSceneError.invalid("No puddle label texture")
        }
        labels.withUnsafeBytes {
            texture.replace(
                region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                withBytes: $0.baseAddress!, bytesPerRow: width)
        }
        return texture
    }

    private static func values(
        _ drop: WSSSlimePuddleImpact.Drop, puddle: Material, source: Material
    ) -> [SIMD4<Float>] {
        // While sinking, the drop takes over the puddle's material.
        let t = WSSSlimePrototype.ramp(drop.sinking / 0.9)
        let material = zip(source.values, puddle.values).map { $0 + ($1 - $0) * t }
        return [
            SIMD4(drop.center.x, drop.center.y, drop.direction.x, drop.direction.y),
            SIMD4(drop.radii.x, drop.radii.y, drop.sinking, drop.visibility),
        ] + material.dropLast() + [SIMD4(material[2].x, drop.merges ? 1 : 0, 0, 0)]
    }

    /// The drops each pass has to look at: those that can reach into the puddle's
    /// rectangle, and those that reach out of it. Their order stays.
    static func lists(
        _ drops: [WSSSlimePuddleImpact.Drop], size: SIMD2<Float>,
        placement: WSSSlimePuddleImpact.Placement
    ) -> (puddle: [WSSSlimePuddleImpact.Drop], outside: [WSSSlimePuddleImpact.Drop]) {
        var puddle: [WSSSlimePuddleImpact.Drop] = []
        var outside: [WSSSlimePuddleImpact.Drop] = []
        for drop in drops.suffix(maximumDrops) where drop.visibility > 0 {
            let offset = placement.rotated(drop.center - placement.center, by: -placement.rotation)
            let radius = max(drop.radii.x, drop.radii.y)
            let from = SIMD2(abs(offset.x), abs(offset.y)) - size / 2
            if max(from.x, from.y) < radius + 16 { puddle.append(drop) }
            if max(from.x, from.y) > -(radius + 2) { outside.append(drop) }
        }
        return (puddle, outside)
    }

    func encode(
        _ frame: WSSSlimePuddleImpact.Frame, field: MTLTexture, labels: MTLTexture,
        size: SIMD2<Float>, placement: WSSSlimePuddleImpact.Placement, puddle: Material,
        source: Material, reaction: Reaction, perspective: Float = 1, canvas: SIMD2<Float>,
        encoder: MTLRenderCommandEncoder
    ) {
        let lists = Self.lists(frame.drops, size: size, placement: placement)
        func buffer(_ drops: [WSSSlimePuddleImpact.Drop]) -> MTLBuffer? {
            var values = drops.flatMap { Self.values($0, puddle: puddle, source: source) }
            if values.isEmpty { values = [.zero, .zero, .zero, .zero, .zero] }
            // Too large for inline bytes.
            return device.makeBuffer(
                bytes: values, length: values.count * MemoryLayout<SIMD4<Float>>.stride)
        }
        guard let inside = buffer(lists.puddle), let outside = buffer(lists.outside) else { return }
        var waveValues = frame.waves.suffix(WSSSlimePuddleImpact.maximumWaves).flatMap {
            [
                SIMD4($0.local.x, $0.local.y, $0.age, $0.strength * $0.fade),
                SIMD4(Float($0.label), $0.radius, 0, 0),
            ]
        }
        let waveCount = waveValues.count / 2
        if waveValues.isEmpty { waveValues = [.zero, .zero] }
        let turn = SIMD2(cos(placement.rotation), sin(placement.rotation))
        var scene = [
            SIMD4(canvas.x, canvas.y, placement.center.x, placement.center.y),
            SIMD4(size.x, size.y, turn.x, turn.y),
            SIMD4(
                Float(lists.puddle.count), Float(waveCount), WSSSlimePuddleField.distanceRange,
                simd_clamp(perspective, Self.minimumPerspective, 1)),
            reaction.dent, reaction.wave,
            SIMD4(Float(WSSSlimePuddleImpact.waveLifetime), WSSSlimePuddleField.padding, 0, 0),
        ]
        let materials = puddle.values
        func set<T>(_ values: [T], _ index: Int) {
            values.withUnsafeBytes {
                encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: index)
                encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: index)
            }
        }
        set(scene, 0)
        set(materials, 1)
        encoder.setVertexBuffer(inside, offset: 0, index: 2)
        encoder.setFragmentBuffer(inside, offset: 0, index: 2)
        set(waveValues, 3)
        encoder.setFragmentTexture(field, index: 0)
        encoder.setFragmentTexture(labels, index: 1)
        encoder.setRenderPipelineState(self.puddle)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        // Drops beyond the puddle's rectangle, one quad each.
        if !lists.outside.isEmpty {
            scene[2].x = Float(lists.outside.count)
            set(scene, 0)
            encoder.setVertexBuffer(outside, offset: 0, index: 2)
            encoder.setFragmentBuffer(outside, offset: 0, index: 2)
            encoder.setRenderPipelineState(drops)
            encoder.drawPrimitives(
                type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                instanceCount: lists.outside.count)
        }
    }

    private static let shader = """
        #include <metal_stdlib>
        using namespace metal;

        \(WSSSlimePrototypeRenderer.materialSource)

        struct Drop { float4 place; float4 shape; float4 color; float4 reflection; float4 more; };
        struct Wave { float4 at; float4 area; };

        float2 turned(float2 v, float2 turn) {
            return float2(turn.x * v.x - turn.y * v.y, turn.y * v.x + turn.x * v.y);
        }

        // The ellipse of a falling drop, long axis along its path.
        Surface dropSurface(float2 p, Drop drop) {
            float2 along = drop.place.zw;
            float2 across = float2(along.y, -along.x);
            float2 radii = max(drop.shape.xy, 0.01f);
            float2 offset = p - drop.place.xy;
            float2 q = float2(dot(offset, across), dot(offset, along)) / radii;
            float smaller = min(radii.x, radii.y);
            float2 slope = q * smaller / radii;
            return { (length(q) - 1) * smaller, radii.x, across * slope.x + along * slope.y };
        }

        float dropCoverage(Surface surface, Drop drop, float aa) {
            // A vanishing drop must not leave an antialiased dot behind.
            return (1 - smoothstep(-aa, aa, surface.distance)) * drop.shape.w
                * smoothstep(0.0f, 1.5f, drop.shape.x);
        }

        // Replaces what lies below inside `amount`, without adding opacity.
        float4 replace(float4 below, float4 above, float amount) {
            if (below.a <= 0) { return above * amount; }
            if (above.a <= 0) { return below; }
            float alpha = mix(below.a, max(below.a, above.a), amount);
            float3 color = mix(below.rgb / below.a, above.rgb / above.a, amount);
            return float4(color * alpha, alpha);
        }

        bool near(float2 p, Drop drop) {
            float2 offset = abs(p - drop.place.xy);
            return max(offset.x, offset.y) < max(drop.shape.x, drop.shape.y) + 16;
        }

        // `under` is the puddle normal at this pixel, which a sinking drop adopts.
        float4 addDrop(float4 below, float2 p, Drop drop, float aa, float2 under) {
            if (!near(p, drop)) { return below; }
            Surface surface = dropSurface(p, drop);
            float coverage = dropCoverage(surface, drop, aa);
            if (coverage <= 0) { return below; }
            float sinking = drop.shape.z;
            surface.slope = mix(surface.slope, under, smoothstep(0.0f, 0.8f, sinking));
            float thickness = smoothstep(0.0f, 9.0f, surface.radius);
            float4 shaded = shadeMaterial(
                surface, drop.color, 1, mix(thickness, 1.0f, smoothstep(0.0f, 0.8f, sinking)),
                drop.reflection.w, drop.reflection.rgb) * drop.more.x;
            return replace(below, shaded, coverage);
        }

        struct Raster {
            float4 position [[position]];
            float2 scene;
            float2 uv;
            uint instance [[flat]];
        };

        vertex Raster puddleImpactVertex(
            uint id [[vertex_id]], constant float4 *scene [[buffer(0)]]
        ) {
            float2 uv = float2(id & 1, id >> 1);
            float2 p = scene[0].zw + turned((uv - 0.5) * scene[1].xy, scene[1].zw);
            float2 clip = p / scene[0].xy * 2 - 1;
            return { float4(clip.x, -clip.y, 0, 1), p, uv, 0 };
        }

        fragment float4 puddleImpactFragment(
            Raster in [[stage_in]], constant float4 *scene [[buffer(0)]],
            constant float4 *material [[buffer(1)]], constant Drop *drops [[buffer(2)]],
            constant Wave *waves [[buffer(3)]], texture2d<float> field [[texture(0)]],
            texture2d<uint> areas [[texture(1)]]
        ) {
            constexpr sampler linear(coord::normalized, filter::linear, address::clamp_to_edge);
            float4 value = field.sample(linear, in.uv);
            float distance = value.z * scene[2].z;
            float2 size = scene[1].xy;
            float2 turn = scene[1].zw;
            // Local position in the puddle's own pixels, without the padding.
            float2 local = in.uv * size - scene[5].y;
            float aa = max(length(dfdx(in.uv) * size) + length(dfdy(in.uv) * size), 0.001) * 0.5;
            uint2 texel = uint2(clamp(in.uv, 0.0f, 0.9999f) * float2(areas.get_width(), areas.get_height()));
            float area = float(areas.read(texel).r);

            float4 dent = scene[3];
            float4 ring = scene[4];
            float lifetime = scene[5].x;
            float2 push = 0;
            float bulge = 0;
            for (uint i = 0; i < uint(scene[2].y); ++i) {
                Wave wave = waves[i];
                // A wave never leaves its connected area.
                if (wave.area.x != area) { continue; }
                float age = wave.at.z;
                float2 offset = local - wave.at.xy;
                // Wave perspective: ellipses flattened across the puddle's own
                // width axis. Only the reaction is affected.
                float flattening = scene[2].w;
                float2 round = float2(offset.x, offset.y / flattening);
                float r = length(round);
                // The normal of the ellipse, so that slopes are not amplified.
                float2 across = float2(round.x, round.y / flattening);
                float2 outward = across / max(length(across), 0.001f);
                float window = (1 - smoothstep(lifetime - 0.6f, lifetime, age))
                    * smoothstep(0.0f, 0.08f, age) * wave.at.w;
                float radius = wave.area.y;
                // Dent and soft rebound at the impact.
                float sigma = 1.4f * radius + 12 * age;
                float height = -dent.x * exp(-age / dent.z) * cos(dent.y * age)
                    * exp(-r * r / (sigma * sigma));
                float derivative = height * (-2 * r / (sigma * sigma));
                // One slow, broad and strongly damped wave.
                float u = (r - ring.x * age) / ring.y;
                derivative += dent.w * exp(-age / ring.z) / (1 + r / 160) * exp(-u * u)
                    * (-2 * u * cos(2.2f * u) - 2.2f * sin(2.2f * u)) / ring.y;
                push -= outward * derivative * window;
                float reach = 2.4f * radius;
                bulge += ring.w * exp(-age / 0.35f) * cos(dent.y * age) * exp(-r * r / (reach * reach))
                    * window;
            }
            // Bounded, however many impacts overlap.
            float strength = length(push);
            if (strength > 0.0001f) { push *= min(strength, 0.7f) / strength; }
            distance -= clamp(bulge, -4.0f, 6.0f);

            float2 normal = value.xy + push * smoothstep(0.0f, 10.0f, -distance);
            float2 under = turned(normal, turn);
            // The puddle contour reaches towards a drop merging into it. Only this
            // meniscus is added here; the drop draws itself.
            float merged = distance;
            for (uint i = 0; i < uint(scene[2].x); ++i) {
                float sinking = drops[i].shape.z;
                float k = 12 * smoothstep(0.0f, 0.3f, sinking)
                    * (1 - smoothstep(0.6f, 1.0f, sinking));
                if (k <= 0 || drops[i].more.y <= 0 || !near(in.scene, drops[i])) { continue; }
                float other = dropSurface(in.scene, drops[i]).distance;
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
                float thickness = max(value.w, smoothstep(-1.0f, 6.0f, -merged));
                color = shadeMaterial(
                    surface, material[0], coverage, thickness, material[1].w, material[1].rgb)
                    * material[2].x;
            }
            for (uint i = 0; i < uint(scene[2].x); ++i) {
                color = addDrop(color, in.scene, drops[i], aa, under);
            }
            if (color.a <= 0) { discard_fragment(); }
            return color;
        }

        vertex Raster puddleDropVertex(
            uint id [[vertex_id]], uint instance [[instance_id]],
            constant float4 *scene [[buffer(0)]], constant Drop *drops [[buffer(2)]]
        ) {
            Drop drop = drops[instance];
            float reach = max(drop.shape.x, drop.shape.y) + 3;
            float2 p = drop.place.xy + (float2(id & 1, id >> 1) * 2 - 1) * reach;
            float2 clip = p / scene[0].xy * 2 - 1;
            return { float4(clip.x, -clip.y, 0, 1), p, 0, instance };
        }

        fragment float4 puddleDropFragment(
            Raster in [[stage_in]], constant float4 *scene [[buffer(0)]],
            constant Drop *drops [[buffer(2)]]
        ) {
            // The puddle pass already drew everything inside its rectangle.
            float2 turn = scene[1].zw;
            float2 inverse = turned(in.scene - scene[0].zw, float2(turn.x, -turn.y));
            if (all(abs(inverse) <= scene[1].xy * 0.5)) { discard_fragment(); }
            float aa = max(length(dfdx(in.scene)) + length(dfdy(in.scene)), 0.001) * 0.5;
            // Overlapping drops are composed once, by the first of their quads.
            for (uint i = 0; i < in.instance; ++i) {
                if (near(in.scene, drops[i])
                    && dropCoverage(dropSurface(in.scene, drops[i]), drops[i], aa) > 0) {
                    discard_fragment();
                }
            }
            if (dropCoverage(dropSurface(in.scene, drops[in.instance]), drops[in.instance], aa) <= 0) {
                discard_fragment();
            }
            float4 color = 0;
            for (uint i = in.instance; i < uint(scene[2].x); ++i) {
                color = addDrop(color, in.scene, drops[i], aa, float2(0));
            }
            return color;
        }
        """
}
