import Foundation
import Metal
import simd

final class WSSParticlesRenderer {
    struct Instance: Equatable {
        var placement: SIMD4<Float>
        var variation: SIMD4<Float>
        var rhythm: SIMD4<Float>
        var movement: SIMD4<Float>

        static func prepare(count: Int, seed: UInt32) -> [Self] {
            func fraction(_ x: Double) -> Float { Float(x - floor(x)) }
            return (0..<count).map { index in
                func unit(_ stream: UInt64, index: Int) -> Float {
                    let key = (UInt64(seed) << 32) | (stream << 20) | UInt64(index)
                    var z = key &+ 0x9E37_79B9_7F4A_7C15
                    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
                    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
                    return Float(z >> 40) / 16_777_216
                }
                func u(_ stream: UInt64) -> Float { unit(stream, index: index) }
                let uniformX = fraction(
                    Double(unit(13, index: 0)) + Double(index) * 0.754877666 + Double(u(0) - 0.5)
                        * 0.021)
                let uniformY = fraction(
                    Double(unit(14, index: 0)) + Double(index) * 0.569840291 + Double(u(1) - 0.5)
                        * 0.021)
                return Self(
                    placement: SIMD4(u(0), u(1), u(2) + u(12) - 1, 0.5 + 0.74 * (u(11) - 0.5)),
                    variation: SIMD4(u(3), u(4), u(5), u(6)),
                    rhythm: SIMD4(u(7), u(8), u(9), u(10)),
                    movement: SIMD4(uniformX, uniformY, 2 * u(15) - 1, floor(8 * u(16))))
            }
        }
    }

    struct Path {
        let source: WSSParticlesLayer.Source
        let buffer: MTLBuffer
        let length: Double
        let segments: Int
        let closed: Bool
        let origin: SIMD2<Float>

        init?(_ source: WSSParticlesLayer.Source, device: MTLDevice) throws {
            let samples: [SIMD4<Float>]
            switch source {
            case .line(let start, let end, _):
                closed = false
                let delta = end - start
                length = simd_length(SIMD2<Double>(delta))
                let normal = simd_normalize(SIMD2(-delta.y, delta.x))
                samples = [
                    SIMD4(0, 0, normal.x, normal.y), SIMD4(delta.x, delta.y, normal.x, normal.y),
                ]
                origin = start
            case .bezier(let region, let path):
                closed = path.closed
                let table = try path.prepare(in: region)
                length = table.length
                samples = table.samples.map {
                    SIMD4($0.position.x, $0.position.y, -$0.tangent.y, $0.tangent.x)
                }
                origin = SIMD2(region.x, region.y) + SIMD2<Float>(table.origin)
            default: return nil
            }
            self.source = source
            segments = samples.count - 1
            buffer = try WSSParticlesRenderer.makeBuffer(samples, device: device)
        }
    }

    struct PopulationKey: Hashable {
        let seed: UInt32
        let count: Int
    }

    let populations: [PopulationKey: MTLBuffer]
    let paths: [Int: Path]
    let lightBand: WSSParticlesLightBandRenderer?
    private let pipelines: [WSSParticlesLayer.Blend: MTLRenderPipelineState]

    var bufferBytes: Int {
        populations.values.reduce(0) { $0 + $1.length }
            + paths.values.reduce(0) { $0 + $1.buffer.length }
    }

    static func prepare(
        scene: WSSScene, device: MTLDevice, previous: WSSParticlesRenderer? = nil
    ) throws -> WSSParticlesRenderer? {
        var populations: [PopulationKey: MTLBuffer] = [:]
        var paths: [Int: Path] = [:]
        var bandGeometries: [Int: WSSParticlesLightBandRenderer.Geometry] = [:]
        var needsCleanBand = false
        var needsStructuredBand = false
        for (index, node) in scene.layers.enumerated() {
            guard case .particles(let layer) = node, layer.isEffective || layer.showsLightBand
            else { continue }
            if layer.isEffective {
                let key = PopulationKey(seed: layer.seed, count: layer.count)
                if populations[key] == nil {
                    populations[key] =
                        try previous?.populations[key]
                        ?? makeBuffer(
                            Instance.prepare(count: key.count, seed: key.seed), device: device)
                }
            }
            if layer.showsLightBand {
                if layer.lightBand?.hasStructure == true {
                    needsStructuredBand = true
                } else {
                    needsCleanBand = true
                }
            }
            if let old = previous?.paths[index], layer.source.samePath(as: old.source) {
                paths[index] = old
            } else {
                paths[index] = try Path(layer.source, device: device)
            }
            if layer.showsLightBand, let band = layer.lightBand, let path = paths[index] {
                let halo = band.glow > 0 ? band.halo : 0
                let perspective = layer.perspectiveFactors
                if let old = previous?.lightBand?.geometries[index],
                    old.path.buffer === path.buffer, old.thickness == band.thickness,
                    old.halo == halo, old.perspective == perspective
                {
                    bandGeometries[index] = old
                } else {
                    bandGeometries[index] = WSSParticlesLightBandRenderer.Geometry(
                        path: path, thickness: band.thickness, halo: halo, perspective: perspective)
                }
            }
        }
        guard !populations.isEmpty || needsCleanBand || needsStructuredBand else { return nil }
        let lightBand =
            needsCleanBand || needsStructuredBand
            ? try WSSParticlesLightBandRenderer(
                clean: needsCleanBand, structured: needsStructuredBand, device: device,
                geometries: bandGeometries, previous: previous?.lightBand)
            : nil
        return try WSSParticlesRenderer(
            populations: populations, paths: paths, lightBand: lightBand, device: device,
            previous: previous)
    }

    private init(
        populations: [PopulationKey: MTLBuffer], paths: [Int: Path],
        lightBand: WSSParticlesLightBandRenderer?, device: MTLDevice,
        previous: WSSParticlesRenderer?
    ) throws {
        self.populations = populations
        self.paths = paths
        self.lightBand = lightBand
        if populations.isEmpty {
            pipelines = [:]
            return
        }
        if let previous, !previous.pipelines.isEmpty {
            pipelines = previous.pipelines
            return
        }
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "particleVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "particleFragment")
        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = .bgra8Unorm
        WSSStaticResources.configureImageBlend(attachment, composition: .sourceOver)
        let over = try device.makeRenderPipelineState(descriptor: descriptor)
        attachment.destinationRGBBlendFactor = .one
        attachment.writeMask = [.red, .green, .blue]
        pipelines = [
            .sourceOver: over,
            .additive: try device.makeRenderPipelineState(descriptor: descriptor),
        ]
    }

    private static func makeBuffer<T>(_ values: [T], device: MTLDevice) throws -> MTLBuffer {
        guard
            let buffer = values.withUnsafeBytes({ bytes in
                device.makeBuffer(
                    bytes: bytes.baseAddress!, length: bytes.count, options: .storageModeShared)
            })
        else { throw WSSSceneError.invalid("particles buffer allocation") }
        return buffer
    }

    private struct Uniforms {
        var projection, appearance, primary, secondary, lighting, phase: SIMD4<Float>
        var options, motionOptions: SIMD4<UInt32>
        var source, pathParams, direction, drift, cross: SIMD4<Float>
        var motionPhaseLo, motionPhaseHi, speedsLo, speedsHi: SIMD4<Float>
        var canvas, perspective: SIMD4<Float>
    }

    func encode(
        _ layer: WSSParticlesLayer, index: Int, encoder: MTLRenderCommandEncoder,
        canvas: SIMD2<Float>, crop: SIMD2<Float>, outputSize: CGSize, time: Double,
        depthSide: WSSMusicNotesDepth.Side? = nil
    ) {
        let path = paths[index]
        let extent = canvas * crop
        let projection = 2 / extent
        let pixel = max(extent.x / Float(outputSize.width), extent.y / Float(outputSize.height))
        var depth = WSSMusicNotesDepth.Uniforms(
            layer.activeDepth, side: depthSide, closed: path?.closed == true)
        if layer.showsLightBand, let style = layer.lightBand {
            lightBand?.encode(
                style, index: index, seed: layer.seed, encoder: encoder, canvas: canvas,
                projection: projection, pixel: pixel, depth: depth)
        }
        let key = PopulationKey(seed: layer.seed, count: layer.count)
        guard layer.isEffective, let population = populations[key] else { return }
        var uniforms = Self.uniforms(
            layer, path: path, canvas: canvas, projection: projection, pixel: pixel, time: time)
        encoder.setRenderPipelineState(pipelines[layer.appearance.blend]!)
        encoder.setVertexBuffer(population, offset: 0, index: 0)
        encoder.setVertexBuffer(path?.buffer ?? population, offset: 0, index: 2)
        encoder.setVertexBytes(
            &depth, length: MemoryLayout<WSSMusicNotesDepth.Uniforms>.stride, index: 3)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.drawPrimitives(
            type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: layer.count)
    }

    private static func uniforms(
        _ layer: WSSParticlesLayer, path: Path?, canvas: SIMD2<Float>, projection: SIMD2<Float>,
        pixel: Float, time: Double
    ) -> Uniforms {
        let a = layer.appearance
        let m = layer.motion
        let pulse =
            layer.twinkles
            ? phases(time, SIMD4<Double>(0.73, 0.92, 1.08, 1.29) * Double(a.frequency)) : .zero
        let lifetimeLo = SIMD4<Float>(2.65, 3.04, 3.42, 3.71)
        let lifetimeHi = SIMD4<Float>(2.82, 3.27, 3.56, 4.12)
        let speedLo =
            (1 + SIMD4<Double>(-1, -0.714, -0.429, -0.143) * Double(m.variation)) * Double(m.speed)
        let speedHi =
            (1 + SIMD4<Double>(0.143, 0.429, 0.714, 1) * Double(m.variation)) * Double(m.speed)
        let length = path?.length ?? 1
        var motionLo = SIMD4<Float>.zero
        var motionHi = SIMD4<Float>.zero
        let movement: UInt32
        switch layer.activeMovement {
        case .path:
            movement = 1
            motionLo = phases(time, speedLo / length)
            motionHi = phases(time, speedHi / length)
        case .directed:
            movement = 2
            motionLo = phases(time, 1 / SIMD4<Double>(lifetimeLo))
            motionHi = phases(time, 1 / SIMD4<Double>(lifetimeHi))
        case .drift:
            movement = 3
            let groups = 1 + SIMD4<Double>(-1, -0.33, 0.33, 1) * Double(m.driftVariation)
            motionLo = phases(time, groups * Double(m.driftFrequency))
            motionHi = phases(time, groups * (Double(m.driftFrequency) * 0.79))
        case .stationary: movement = 0
        }

        let source: UInt32
        var bounds = SIMD4<Float>.zero
        var pointRadius: Float = 0
        switch layer.source {
        case .scene: source = 0
        case .rectangle(let rect):
            source = 1
            bounds = SIMD4(
                rect.x + rect.width * 0.5, rect.y + rect.height * 0.5, rect.width, rect.height)
        case .point(let center, let radius):
            source = 2
            bounds = SIMD4(center.x, center.y, 0, 0)
            pointRadius = radius
        case .line:
            source = 3
        case .bezier(_, let path):
            source = path.closed ? 5 : 4
        }
        let shape: UInt32 =
            switch a.shape {
            case .soft: 0
            case .sharp: 1
            case .star: 2
            case .mixed: 3
            }
        let cross =
            layer.crosses
            ? phases(time, SIMD4<Double>(0.79, 0.94, 1.11, 1.27) * Double(m.crossFrequency)) : .zero
        let end = a.endColor ?? a.color
        let origin = path?.origin ?? .zero
        let factors = layer.perspectiveFactors
        return Uniforms(
            projection: SIMD4(projection.x, projection.y, a.size, a.glow > 0 ? a.halo : 0),
            appearance: SIMD4(a.sizeVariation, a.opacity, a.opacityVariation, a.colorVariation),
            primary: SIMD4(a.color.red, a.color.green, a.color.blue, 0),
            secondary: SIMD4(end.red, end.green, end.blue, a.endColor == nil ? 0 : 1),
            lighting: SIMD4(a.glow, a.twinkle, a.stars, pixel),
            phase: pulse,
            options: SIMD4(shape, layer.twinkles ? 1 : 0, 0, 0),
            motionOptions: SIMD4(
                source, movement, layer.distribution == .random ? 1 : 0, UInt32(layer.count)),
            source: bounds,
            pathParams: SIMD4(
                layer.bandWidth * 0.5, layer.source.reverse ? -1 : 1,
                Float(min(0.18, max(0.012, Double(m.speed) * 0.30 / length))),
                layer.crosses ? m.crossRadius : 0),
            direction: SIMD4(
                m.direction * .pi / 180, m.spread * .pi / 180, pointRadius,
                Float(path?.segments ?? 1)),
            drift: SIMD4(m.driftRadius, 0, 0, 0),
            cross: cross,
            motionPhaseLo: motionLo, motionPhaseHi: motionHi,
            speedsLo: movement == 2 ? SIMD4<Float>(speedLo) * lifetimeLo : .zero,
            speedsHi: movement == 2 ? SIMD4<Float>(speedHi) * lifetimeHi : .zero,
            canvas: SIMD4(canvas.x, canvas.y, origin.x, origin.y),
            perspective: SIMD4(factors.x, factors.y, 0, 0))
    }

    private static func phases(_ time: Double, _ rates: SIMD4<Double>) -> SIMD4<Float> {
        guard time.isFinite else { return .zero }
        var phase = SIMD4<Float>.zero
        for group in 0..<4 where rates[group] > 0 {
            let period = 1 / rates[group]
            phase[group] = Float(time.truncatingRemainder(dividingBy: period) / period)
        }
        return phase
    }

    private static let shader = """
        #include <metal_stdlib>
        using namespace metal;
        \(WSSMusicNotesDepth.metalSide)

        inline float4 pathFrame(device const float4 *stations, uint segments, float progress) {
            float index = clamp(progress, 0.0, 1.0) * float(segments);
            uint lower = min(uint(index), segments - 1);
            return mix(stations[lower], stations[lower + 1], index - float(lower));
        }

        struct Particle {
            float4 placement, variation;
            float4 rhythm, movement;
        };

        struct Uniforms {
            float4 projection; // Clip scale, core size, halo radius in scene pixels.
            float4 appearance; // Size variance, opacity, opacity variance, color variance.
            float4 primary, secondary; // Secondary alpha enables gradient.
            float4 lighting; // Glow, twinkle, star fraction, scene pixels per render pixel.
            float4 phase;
            uint4 options, motionOptions; // Shape and pulse, source/motion/spacing/count.
            float4 source, pathParams, direction, drift, cross;
            float4 motionPhaseLo, motionPhaseHi, speedsLo, speedsHi;
            float4 canvas, perspective;
        };

        struct Sprite {
            float4 position [[position]];
            float2 local;
            float3 tint [[flat]];
            float4 light [[flat]]; // Radius, halo extension, opacity, rotation.
            uint shape [[flat]];
        };

        struct Placement {
            float2 center;
            float gradient, fade, progress, scale;
        };

        Placement position(Particle p, uint id, constant Uniforms &u, device const float4 *stations) {
            constexpr float turn = 6.28318530718;
            uint source = u.motionOptions.x, mode = u.motionOptions.y;
            bool random = u.motionOptions.z != 0;
            float2 spread = random ? p.placement.xy : p.movement.xy;
            uint group = uint(p.movement.w);
            float phase = group < 4 ? u.motionPhaseLo[group] : u.motionPhaseHi[group - 4];
            Placement result = {float2(0), spread.x, 1.0, 0.0, 1.0};
            if (source >= 3) {
                float progress = random ? p.placement.x : (float(id) + p.placement.w) / float(u.motionOptions.w);
                if (mode == 1) {
                    progress = fract(progress + u.pathParams.y * phase);
                    if (source < 5) result.fade = smoothstep(0.0, u.pathParams.z, min(progress, 1 - progress));
                }
                result.gradient = source >= 5 ? 0.5 - 0.5 * cos(turn * progress) : progress;
                float offset = u.pathParams.x * p.placement.z;
                if (u.pathParams.w > 0) {
                    float room = u.pathParams.x - abs(offset);
                    offset += min(room, u.pathParams.w) * sin(turn * (p.rhythm.z + u.cross[group & 3]));
                }
                result.progress = progress;
                result.scale = mix(u.perspective.x, u.perspective.y, progress);
                offset *= result.scale;
                float4 frame = pathFrame(stations, uint(u.direction.w), progress);
                result.center = u.canvas.zw + frame.xy + normalize(frame.zw) * offset;
            } else if (source == 0) {
                result.center = spread * u.canvas.xy;
            } else if (source == 1) {
                result.center = u.source.xy + (spread - 0.5) * u.source.zw;
            } else {
                float angle = spread.x * turn;
                result.center = u.source.xy + float2(cos(angle), sin(angle)) * (sqrt(spread.y) * u.direction.z);
            }
            if (mode == 2) {
                // A pre-filled stream of repeating lives. Both sides of the reset are transparent.
                float age = fract(p.rhythm.z + phase);
                float angle = u.direction.x + u.direction.y * p.movement.z;
                float travel = group < 4 ? u.speedsLo[group] : u.speedsHi[group - 4];
                result.center += float2(cos(angle), sin(angle)) * travel * age;
                result.fade *= smoothstep(0.0, 0.12, age) * (1 - smoothstep(0.67, 1.0, age));
                if (source == 2) result.gradient = age;
            } else if (mode == 3) {
                uint lane = group & 3;
                float x = sin(turn * (p.rhythm.z + u.motionPhaseLo[lane]));
                float y = sin(turn * (p.rhythm.w + u.motionPhaseHi[lane]));
                result.center += float2(x, y) * (u.drift.x * 0.70710678);
            }
            return result;
        }

        vertex Sprite particleVertex(
            uint corner [[vertex_id]], uint id [[instance_id]],
            device const Particle *particles [[buffer(0)]], constant Uniforms &u [[buffer(1)]],
            device const float4 *stations [[buffer(2)]], constant PathDepth &depth [[buffer(3)]]
        ) {
            Particle p = particles[id];
            Placement placed = position(p, id, u, stations);
            if (!pathDepthMatches(placed.progress, depth)) {
                return {float4(2, 2, 0, 1), float2(0), float3(0), float4(0), 0};
            }
            uint shape = u.options.x;
            if (shape == 3) shape = p.variation.w < u.lighting.z ? 2 : 0;
            float core = 0.5 * u.projection.z
                * (1 + u.appearance.x * (2 * p.variation.x - 1));
            float angle = (p.rhythm.x - 0.5) * 0.9;
            if (shape == 2) core *= 1.65;
            core *= placed.scale;
            float halo = u.projection.w * placed.scale;
            float extent = core + halo + u.lighting.w;
            float2 local = (float2(corner & 1, corner >> 1) * 2 - 1) * extent;
            float2 logical = placed.center + local - u.canvas.xy * 0.5;
            float3 tint = mix(u.primary.xyz, u.secondary.xyz, placed.gradient * u.secondary.w);
            tint = saturate(tint + (p.variation.z * 2 - 1) * u.appearance.w * float3(0.20, 0.31, 0.38));
            float opacity = u.appearance.y * (1 + u.appearance.z * (2 * p.variation.y - 1));
            if (u.options.y != 0) {
                float wave = 0.5 + 0.5 * cos(6.2831853 * (p.rhythm.y + u.phase[id & 3]));
                opacity *= mix(1.0, 0.15 + 0.85 * wave * wave, u.lighting.y);
            }
            return {float4(logical * u.projection.xy, 0, 1), local, tint,
                    float4(core, halo, saturate(opacity) * placed.fade, angle), shape};
        }

        fragment float4 particleFragment(Sprite s [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
            const float pixel = u.lighting.w;
            const float radius = s.light.x;
            // Tiny cores retain a smooth one-pixel footprint and lose energy with area.
            float footprint = max(radius, 0.68 * pixel);
            float coverage = min(1.0, radius * radius / (footprint * footprint));
            float distance = length(s.local);
            float aa = 0.65 * pixel;
            float core;
            if (s.shape == 0) {
                float normalized = distance / footprint;
                core = exp(-2.8 * normalized * normalized)
                    * (1 - smoothstep(0.65 * footprint, footprint + aa, distance));
            } else if (s.shape == 1) {
                core = 1 - smoothstep(footprint - aa, footprint + aa, distance);
            } else {
                float c = cos(s.light.w), a = sin(s.light.w);
                float2 p = abs(float2(c * s.local.x - a * s.local.y, a * s.local.x + c * s.local.y));
                // Tapered cross arms with a radial bound and a small round highlight.
                float2 limit = footprint * (0.13 + 0.24 * saturate(1 - p.yx / footprint));
                float arm = 1 - smoothstep(-aa, aa, min(p.x - limit.x, p.y - limit.y));
                float tip = 1 - smoothstep(0.33 * footprint, footprint + aa, distance);
                float center = 1 - smoothstep(0.08 * footprint, 0.44 * footprint + aa, distance);
                core = max(arm * tip, center);
            }
            core *= coverage;
            float halo = 0;
            if (s.light.y > 0) {
                float reach = radius + s.light.y;
                float q = distance / reach;
                halo = u.lighting.x * 0.42 * exp(-4.2 * q * q) * (1 - smoothstep(0.62, 1.0, q));
                halo *= min(1.0, reach * reach / (pixel * pixel));
            }
            float coreAlpha = core * s.light.z;
            float haloAlpha = halo * s.light.z * (1 - coreAlpha);
            float whitening = s.shape == 2 ? 0.35 : 0.10;
            float3 highlight = mix(s.tint, float3(1), core * whitening);
            return float4(highlight * coreAlpha + s.tint * haloAlpha, coreAlpha + haloAlpha);
        }
        """
}
