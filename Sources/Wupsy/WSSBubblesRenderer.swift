import Foundation
import Metal
import simd

/// Draws the bubbles of one layer: one instanced draw for the bubbles and, only where bursts
/// have droplets, one for the droplets. The material is procedural; there are no textures of
/// its own and no compute or blit work. Pipelines are built when first needed, so that a scene
/// pays only for what it uses: the plain pipeline for no refraction, the image pipeline for
/// refraction of an image layer, the scene pipeline for the refraction of the whole scene, and
/// the droplet pipeline for bursts with droplets.
final class WSSBubblesRenderer: @unchecked Sendable {
    enum Refraction {
        case none
        /// The image behind the layer, looked up directly: the texture, its transform and UV
        /// scale. Needs no copy and no pass.
        case image(
            texture: MTLTexture, transform: WSSImageTransform, uvScale: SIMD2<Float>, weight: Float)
        /// The copy of the scene that the caller bound at fragment texture 12.
        case scene
    }

    private enum Kind: String { case plain, image, scene, droplet }

    private struct Constants {
        var geometry = SIMD4<Float>()  // canvas size, crop
        var timing = SIMD4<Float>()  // output pixels per scene unit
        var m0 = SIMD4<Float>()  // body opacity, rim strength, rim power, glow
        var m1 = SIMD4<Float>()  // tint rgb, tint amount
        var m2 = SIMD4<Float>()  // key light, fill light, highlight size, counter light
        var m3 = SIMD4<Float>()  // film, film gain, film thickness, film gradient
        // Signed refraction strength, image lens weight, spatial, dark ring.
        var m4 = SIMD4<Float>()
        var m5 = SIMD4<Float>()  // dark ring width
        var image0 = SIMD4<Float>()  // image center, axis x
        var image1 = SIMD4<Float>()  // image axis y, UV scale
    }

    private let device: MTLDevice
    /// Compiled when the first pipeline is needed.
    private var library: MTLLibrary?
    private let lock = NSLock()
    private var pipelines: [Kind: MTLRenderPipelineState] = [:]
    private var failed: Set<Kind> = []
    private let instances = BufferPool()
    private let droplets = BufferPool()

    /// Pipelines built so far, for tests that check the resources of inactive paths.
    var builtPipelines: Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return Set(pipelines.keys.map(\.rawValue))
    }
    var hasLibrary: Bool {
        lock.lock()
        defer { lock.unlock() }
        return library != nil
    }
    var bufferBytes: Int { instances.allocatedBytes + droplets.allocatedBytes }
    var dropletBufferBytes: Int { droplets.allocatedBytes }

    init(device: MTLDevice) { self.device = device }

    private func pipeline(_ kind: Kind) -> MTLRenderPipelineState? {
        lock.lock()
        defer { lock.unlock() }
        if let existing = pipelines[kind] { return existing }
        guard !failed.contains(kind) else { return nil }
        if library == nil { library = try? device.makeLibrary(source: Self.shader, options: nil) }
        guard let library else {
            failed.insert(kind)
            return nil
        }
        let d = MTLRenderPipelineDescriptor()
        let attachment = d.colorAttachments[0]!
        attachment.pixelFormat = .bgra8Unorm
        switch kind {
        case .plain, .droplet:
            d.vertexFunction = library.makeFunction(
                name: kind == .plain ? "bubbleVertex" : "bubbleDropletVertex")
            d.fragmentFunction = library.makeFunction(
                name: kind == .plain ? "bubbleFragmentBlend" : "bubbleDropletFragment")
            attachment.isBlendingEnabled = true
            attachment.sourceRGBBlendFactor = .one
            attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
            attachment.sourceAlphaBlendFactor = .one
            attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        case .image, .scene:
            // The fragment reads the target itself and writes the result: no blending.
            d.vertexFunction = library.makeFunction(name: "bubbleVertex")
            d.fragmentFunction = library.makeFunction(
                name: kind == .image ? "bubbleFragmentImage" : "bubbleFragmentScene")
        }
        do {
            let state = try device.makeRenderPipelineState(descriptor: d)
            pipelines[kind] = state
            return state
        } catch {
            failed.insert(kind)
            return nil
        }
    }

    /// Whether the pipeline of a refraction variant is available; where it is not, the layer
    /// draws without refraction.
    func supports(_ refraction: WSSBubblesRefraction) -> Bool {
        switch refraction {
        case .none: return pipeline(.plain) != nil
        case .image: return pipeline(.image) != nil
        case .scene: return pipeline(.scene) != nil
        }
    }

    /// Avoid inversion for degenerate bases. Fade a moving lens by projected area, so
    /// the threshold is independent of the authored image size, crop and display resolution.
    static func imageRefractionWeight(
        pose: WSSImageTransform, base: WSSImageTransform?
    ) -> Float? {
        func area(_ transform: WSSImageTransform) -> Float {
            abs(simd_determinant(simd_float2x2(columns: (transform.axisX, transform.axisY))))
        }
        let projected = area(pose)
        let axisProduct = simd_length(pose.axisX) * simd_length(pose.axisY)
        guard projected.isFinite, axisProduct.isFinite,
            projected > max(1e-12, axisProduct * 1e-4)
        else { return nil }
        guard let base else { return 1 }
        let baseArea = area(base)
        guard baseArea.isFinite, baseArea > 0 else { return nil }
        let ratio = projected / baseArea
        let lower: Float = 1.0 / 64
        let upper: Float = 1.0 / 8
        guard ratio.isFinite, ratio > lower else { return nil }
        let progress = min(1, (ratio - lower) / (upper - lower))
        return progress * progress * (3 - 2 * progress)
    }

    /// The area of the output that a frame of the layer reaches, for the copy of the scene.
    static func area(
        _ frame: WSSBubblesModel.Frame, canvas: SIMD2<Float>, crop: SIMD2<Float>,
        output: SIMD2<Int>
    ) -> WSSSlimeRefractionKit.Area? {
        guard !frame.bubbles.isEmpty else { return nil }
        return WSSSlimeRefractionKit.area(
            low: frame.low, high: frame.high, yDown: false, canvas: canvas, crop: crop,
            output: output)
    }

    /// Draws the frame of a layer into the current encoder.
    func encode(
        frame: WSSBubblesModel.Frame, configuration c: WSSBubblesConfiguration,
        refraction: Refraction, canvas: SIMD2<Float>, crop: SIMD2<Float>, output: SIMD2<Int>,
        encoder: MTLRenderCommandEncoder, command: MTLCommandBuffer
    ) throws {
        guard !frame.isEmpty else { return }
        var constants = Constants()
        constants.geometry = SIMD4(canvas.x, canvas.y, crop.x, crop.y)
        constants.timing = SIMD4(
            WSSSlimeRefractionKit.scalePixels(canvas: canvas, crop: crop, output: output), 0, 0, 0)
        constants.m0 = SIMD4(
            Float(c.bodyOpacity), Float(c.rimStrength), Float(c.rimPower), Float(c.glow))
        constants.m1 = SIMD4(Float(c.red), Float(c.green), Float(c.blue), Float(c.tintAmount))
        constants.m2 = SIMD4(
            Float(c.keyLight), Float(c.fillLight), Float(c.highlightSize), Float(c.counterLight))
        constants.m3 = SIMD4(
            c.film.shaderValue, Float(c.filmGain), Float(c.filmThickness), Float(c.filmGradient))
        constants.m4 = SIMD4(
            Float(c.refractionStrength * c.lens.sign), 0, Float(c.spatial), Float(c.darkRing))
        constants.m5 = SIMD4(Float(c.darkRingWidth), 0, 0, 0)
        var kind = Kind.plain
        var imageTexture: MTLTexture?
        switch refraction {
        case .none: break
        case .image(let texture, let t, let uvScale, let weight):
            kind = .image
            imageTexture = texture
            constants.m4.y = weight
            constants.image0 = SIMD4(t.center.x, t.center.y, t.axisX.x, t.axisX.y)
            constants.image1 = SIMD4(t.axisY.x, t.axisY.y, uvScale.x, uvScale.y)
        case .scene: kind = .scene
        }
        guard let main = pipeline(kind) else { throw WSSSceneError.invalid("bubbles pipeline") }
        if !frame.bubbles.isEmpty {
            let length = frame.bubbles.count * MemoryLayout<WSSBubblesModel.Instance>.stride
            guard let buffer = instances.acquire(length: length, device: device) else {
                throw WSSSceneError.invalid("bubbles instance allocation")
            }
            frame.bubbles.withUnsafeBytes {
                buffer.contents().copyMemory(from: $0.baseAddress!, byteCount: length)
            }
            command.addCompletedHandler { [instances, buffer] _ in instances.release(buffer) }
            encoder.setRenderPipelineState(main)
            encoder.setVertexBytes(&constants, length: MemoryLayout<Constants>.stride, index: 0)
            encoder.setFragmentBytes(&constants, length: MemoryLayout<Constants>.stride, index: 0)
            encoder.setVertexBuffer(buffer, offset: 0, index: 1)
            if let imageTexture { encoder.setFragmentTexture(imageTexture, index: 0) }
            encoder.drawPrimitives(
                type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                instanceCount: frame.bubbles.count)
        }
        if !frame.droplets.isEmpty {
            guard let dropletPipeline = pipeline(.droplet) else {
                throw WSSSceneError.invalid("bubbles droplet pipeline")
            }
            let length = frame.droplets.count * MemoryLayout<SIMD4<Float>>.stride
            guard let buffer = droplets.acquire(length: length, device: device) else {
                throw WSSSceneError.invalid("bubbles droplet allocation")
            }
            frame.droplets.withUnsafeBytes {
                buffer.contents().copyMemory(from: $0.baseAddress!, byteCount: length)
            }
            command.addCompletedHandler { [droplets, buffer] _ in droplets.release(buffer) }
            encoder.setRenderPipelineState(dropletPipeline)
            encoder.setVertexBytes(&constants, length: MemoryLayout<Constants>.stride, index: 0)
            encoder.setVertexBuffer(buffer, offset: 0, index: 1)
            encoder.drawPrimitives(
                type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                instanceCount: frame.droplets.count)
        }
    }

    /// Instance buffers handed out per command and returned when the command completes, so
    /// that a frame in flight is never overwritten. Created on first use only.
    final class BufferPool: @unchecked Sendable {
        private let lock = NSLock()
        private var idle: [MTLBuffer] = []
        private var total = 0
        private static let maximumIdle = 6
        var allocatedBytes: Int {
            lock.lock()
            defer { lock.unlock() }
            return total
        }

        func acquire(length: Int, device: MTLDevice) -> MTLBuffer? {
            lock.lock()
            defer { lock.unlock() }
            if let index = idle.indices.filter({ idle[$0].length >= length })
                .min(by: { idle[$0].length < idle[$1].length })
            {
                return idle.remove(at: index)
            }
            var capacity = 4096
            while capacity < length { capacity *= 2 }
            guard let buffer = device.makeBuffer(length: capacity, options: .storageModeShared)
            else { return nil }
            total += capacity
            return buffer
        }

        func release(_ buffer: MTLBuffer) {
            lock.lock()
            defer { lock.unlock() }
            if idle.count < Self.maximumIdle {
                idle.append(buffer)
            } else {
                total -= buffer.length
            }
        }
    }

    static let shader = """
        #include <metal_stdlib>
        using namespace metal;

        struct Frame {
            float4 geom;    // canvas size, crop
            float4 timing;  // output pixels per scene unit
            float4 m0;      // body opacity, rim strength, rim power, glow
            float4 m1;      // tint rgb, tint amount
            float4 m2;      // key light, fill light, highlight size, counter light
            float4 m3;      // film mode, film gain, film thickness, film gradient
            float4 m4;      // refraction strength x sign, -, spatial, dark ring
            float4 m5;      // dark ring width
            float4 image0;  // image center, axis x
            float4 image1;  // image axis y, UV scale
        };
        struct Inst { float4 a, b, c, d; };

        float2 toClip(float2 pos, constant Frame &f) {
            return float2((pos.x / f.geom.x * 2 - 1) / f.geom.z,
                          (pos.y / f.geom.y * 2 - 1) / f.geom.w);
        }

        struct BOut {
            float4 position [[position]];
            float2 canvas;
            float2 uv;
            float4 a; float4 b; float4 c; float4 d;
        };
        vertex BOut bubbleVertex(uint corner [[vertex_id]], uint id [[instance_id]],
                                 constant Frame &f [[buffer(0)]], const device Inst *insts [[buffer(1)]]) {
            Inst s = insts[id];
            float2 corners = float2(corner % 2, corner / 2) * 2 - 1;
            float2 pos = s.a.xy + corners * s.d.x * s.a.z;
            BOut o;
            o.position = float4(toClip(pos, f), 0, 1);
            o.canvas = pos;
            // The material is shaded in screen space with Y down.
            o.uv = float2(corners.x, -corners.y) * s.d.x;
            o.a = s.a; o.b = s.b; o.c = s.c; o.d = s.d;
            return o;
        }

        struct Shaded { float4 color; float lens; float2 offset; };

        float easeOut(float x) { x = saturate(x); return 1 - (1 - x) * (1 - x) * (1 - x); }

        Shaded shadeBubble(BOut v, constant Frame &f) {
            float R = v.a.z;
            float alpha = v.a.w;
            float eps = v.b.x, phi = v.b.y, seed = v.b.z, ft = v.b.w;
            float popP = v.c.x;
            int variant = int(v.c.y + 0.5);
            float blur = v.c.z;
            float2 q = v.uv;

            // Dynamic deformation: stretch along the axis phi, squeeze across it.
            float cp = cos(phi), sp = sin(phi);
            float2 qa = float2(cp * q.x + sp * q.y, -sp * q.x + cp * q.y);
            float2 pa = float2(qa.x / (1.0 + eps), qa.y / (1.0 - eps));
            float2 p = float2(cp * pa.x - sp * pa.y, sp * pa.x + cp * pa.y);
            float r = length(p);

            float soft = max(1.4 / (R * f.timing.x), blur);
            float inside = 1.0 - smoothstep(1.0 - soft, 1.0 + soft, r);

            float2 ps = p * f.m4.z;
            float lp = length(ps);
            float2 nxy = lp > 0.999 ? ps / lp * 0.999 : ps;
            float3 n = float3(nxy, sqrt(max(0.0, 1.0 - dot(nxy, nxy))));
            float rimT = pow(max(0.0, 1.0 - n.z), f.m0.z);

            float3 tint = mix(float3(1.0), f.m1.rgb, f.m1.a);

            // Body: transparent centre, brighter towards the rim.
            float ab = (f.m0.x + f.m0.y * rimT) * inside;
            float4 acc = float4(tint * ab, ab);

            // Dark ring (air bubble in water).
            float dw = max(0.02, f.m5.x);
            float ringC = 1.0 - dw * 0.5;
            float dr = (r - ringC) / (dw * 0.5);
            float ring = exp(-dr * dr) * inside * f.m4.w;
            acc = float4(acc.rgb * (1.0 - ring), ring + acc.a * (1.0 - ring));

            // Glow around the contour.
            float gx = (r - 1.0) / 0.14;
            float gl = f.m0.w * exp(-gx * gx);
            float ga = gl * 0.35;
            float3 gc = mix(tint, float3(1.0), 0.4) * ga;
            acc = float4(gc + acc.rgb * (1.0 - ga), ga + acc.a * (1.0 - ga));

            // Thin film interference.
            if (f.m3.x > 0.5) {
                float yd = p.y;
                float w1 = sin(3.1 * p.x + 1.7 * sin(2.3 * p.y + ft * 0.7 + seed * 6.283) + ft * 0.5);
                float w2 = sin(5.3 * p.y - 2.1 * p.x + 1.3 * sin(3.7 * p.x - ft * 0.6 + seed * 11.0) + ft * 0.8);
                float swirl = 0.6 * w1 + 0.4 * w2;
                float thick = 400.0 * f.m3.z * max(0.05, 1.0 + f.m3.w * yd * 0.6 + swirl * 0.35);
                float rc = min(r, 1.0);
                float cosT = sqrt(max(0.0, 1.0 - rc * rc / 1.769));
                float3 col;
                if (f.m3.x < 1.5) {
                    // F1: cosine palette of thickness and angle.
                    float tt = thick / 500.0 * cosT;
                    col = (0.5 + 0.5 * cos(6.2832 * (float3(tt) + float3(0.0, 0.33, 0.67))))
                        * f.m3.y * 0.08 * (0.4 + 1.6 * rimT);
                } else {
                    // F2: two-beam interference for three wavelengths.
                    float3 lam = float3(620.0, 550.0, 450.0);
                    float3 del = 12.566 * 1.33 * thick * cosT / lam;
                    float3 sh = sin(del * 0.5);
                    float rF = 0.02 + 0.98 * pow(max(0.0, 1.0 - n.z), 5.0);
                    float Fm = 4.0 * rF / ((1.0 - rF) * (1.0 - rF));
                    float3 Rl = Fm * sh * sh / (1.0 + Fm * sh * sh);
                    col = Rl * f.m3.y;
                }
                float fa = dot(col, float3(0.3, 0.5, 0.2)) * 0.7;
                acc = float4(acc.rgb + col * inside, acc.a + fa * inside * (1.0 - acc.a));
            }

            // Reflections.
            float3 Lk = normalize(float3(-0.42, -0.38, 0.824));
            float3 Lf = normalize(float3(0.60, 0.35, 0.72));
            float3 Lc = normalize(float3(0.42, 0.38, 0.50));
            float thr = 1.0 - 0.36 / max(0.2, f.m2.z);
            float key = smoothstep(thr, 1.0, dot(n, Lk));
            float fill = smoothstep(thr - 0.04, 1.0, dot(n, Lf));
            float counter = smoothstep(0.7, 1.0, dot(n, Lc));
            float h = f.m2.x * 0.9 * key * key + f.m2.y * 0.4 * fill + f.m2.w * 0.35 * counter * (0.3 + rimT);
            acc = float4(acc.rgb + float3(h) * inside, acc.a + h * 0.5 * inside * (1.0 - acc.a));

            // Bursting.
            if (popP >= 0.0) {
                float pe = saturate(popP);
                if (variant == 1 || variant == 2) {
                    // The skin tears at a point and the hole grows; the torn edge gathers.
                    float ang0 = seed * 6.2832;
                    float2 c0 = 0.65 * float2(cos(ang0), sin(ang0));
                    float2 dd = p - c0;
                    float dh = length(dd);
                    float th = atan2(dd.y, dd.x);
                    float rag = 0.14 * sin(th * 5.0 + seed * 20.0) + 0.08 * sin(th * 9.0 + seed * 7.0);
                    float rh = 2.6 * easeOut(pe);
                    float edge = rh + rag;
                    float keep = smoothstep(edge - 0.04, edge + 0.06, dh);
                    float band = exp(-pow((dh - edge) / 0.05, 2.0)) * (1.0 - pe) * inside;
                    acc *= keep * (1.0 - 0.4 * pe);
                    acc = float4(acc.rgb + tint * band * 0.7, acc.a + band * 0.55 * (1.0 - acc.a));
                } else if (variant == 3) {
                    float rr = 1.0 + 0.9 * easeOut(pe);
                    float wd = 0.035 + 0.04 * pe;
                    float rg = exp(-pow((r - rr) / wd, 2.0)) * pow(1.0 - pe, 1.5);
                    acc *= 1.0 - smoothstep(0.0, 0.25, pe);
                    acc = float4(acc.rgb + tint * rg * 0.9, acc.a + rg * 0.7 * (1.0 - acc.a));
                }
            }
            acc *= alpha;

            // Refraction: sample point displaced from the fragment; magnitude grows to the rim.
            float k = f.m4.x * (0.30 + 0.9 * r * r * r);
            float lens = smoothstep(1.0, 0.86, r) * alpha;
            if (popP >= 0.0) lens *= (variant == 3 ? 0.0 : (1.0 - saturate(popP)));
            Shaded s;
            s.color = acc;
            s.lens = lens;
            s.offset = q * R * k;
            return s;
        }

        // No refraction: plain premultiplied blending.
        fragment float4 bubbleFragmentBlend(BOut v [[stage_in]], constant Frame &f [[buffer(0)]]) {
            return shadeBubble(v, f).color;
        }

        // The lens replaces what lies behind the bubble by the shifted lookup.
        float4 composeLens(float4 shaded, float lens, float3 shifted, float3 straight, float4 current) {
            float3 col = shaded.rgb + (current.rgb + (shifted - straight) * lens) * (1.0 - shaded.a);
            return float4(saturate(col), shaded.a + current.a * (1.0 - shaded.a));
        }

        // Position in the image layer in [0, 1] x [0, 1], Y down like the image.
        float2 imageUV(float2 p, constant Frame &f) {
            float2 c = f.image0.xy, ax = f.image0.zw, ay = f.image1.xy;
            float det = ax.x * ay.y - ax.y * ay.x;
            float2 d = p - c;
            float lx = (d.x * ay.y - d.y * ay.x) / det;
            float ly = (ax.x * d.y - ax.y * d.x) / det;
            return float2(lx + 0.5, 0.5 - ly);
        }
        float edgeFactor(float2 uv) {
            return smoothstep(0.0, 0.004, min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y)));
        }

        // Image layer refraction: the picture of one image layer, looked up directly.
        fragment float4 bubbleFragmentImage(BOut v [[stage_in]], constant Frame &f [[buffer(0)]],
                                            texture2d<float> image [[texture(0)]],
                                            float4 current [[color(0)]]) {
            constexpr sampler linearClamp(coord::normalized, filter::linear, address::clamp_to_edge);
            Shaded s = shadeBubble(v, f);
            float2 shiftedPoint = v.canvas + float2(s.offset.x, -s.offset.y);
            float2 straightUV = imageUV(v.canvas, f);
            float2 shiftedUV = imageUV(shiftedPoint, f);
            float lens = s.lens * min(edgeFactor(straightUV), edgeFactor(shiftedUV)) * f.m4.y;
            float2 scale = f.image1.zw;
            float3 shifted = image.sample(linearClamp, shiftedUV * scale).rgb;
            float3 straight = image.sample(linearClamp, straightUV * scale).rgb;
            return composeLens(s.color, lens, shifted, straight, current);
        }

        // Scene refraction: the copy of the scene drawn so far, bound at texture 12.
        fragment float4 bubbleFragmentScene(BOut v [[stage_in]], constant Frame &f [[buffer(0)]],
                                            texture2d<float> backdrop [[texture(12)]],
                                            float4 current [[color(0)]]) {
            constexpr sampler exact(coord::pixel, filter::linear, address::clamp_to_edge);
            Shaded s = shadeBubble(v, f);
            float2 px = v.position.xy;
            float3 shifted = backdrop.sample(exact, px + s.offset * f.timing.x).rgb;
            float3 straight = backdrop.sample(exact, px).rgb;
            return composeLens(s.color, s.lens, shifted, straight, current);
        }

        // Droplets of a burst.
        struct DOut { float4 position [[position]]; float2 uv; float alpha; };
        vertex DOut bubbleDropletVertex(uint corner [[vertex_id]], uint id [[instance_id]],
                                        constant Frame &f [[buffer(0)]], const device float4 *d [[buffer(1)]]) {
            float4 s = d[id];
            float2 uv = float2(corner % 2, corner / 2) * 2 - 1;
            float2 pos = s.xy + uv * 1.3 * s.z;
            DOut o;
            o.position = float4(toClip(pos, f), 0, 1);
            o.uv = float2(uv.x, -uv.y) * 1.3;
            o.alpha = s.w;
            return o;
        }
        fragment float4 bubbleDropletFragment(DOut v [[stage_in]]) {
            float r = length(v.uv);
            float inside = 1.0 - smoothstep(0.9, 1.05, r);
            float3 n = float3(v.uv, sqrt(max(0.0, 1.0 - r * r)));
            float rim = 1.0 - n.z;
            float spec = smoothstep(0.7, 1.0, dot(n, normalize(float3(-0.4, -0.4, 0.8))));
            float a = inside * (0.25 + 0.5 * rim) * v.alpha;
            float3 c = mix(float3(0.75, 0.9, 1.0), float3(1.0), spec) * a + float3(spec * 0.5 * inside * v.alpha);
            return float4(c, a);
        }
        """
}
