import Foundation
import Metal
import os
import simd

final class WSSParticlesLightBandRenderer {
    private struct Uniforms {
        var geometry, color, canvas, filter, perspective: SIMD4<Float>
    }

    private struct StructureUniforms {
        var coordinates: SIMD4<Float>
        var pattern: SIMD4<UInt32>
    }

    struct Correction {
        let buffer: MTLBuffer
        let patchCount: Int
        let regular: [Range<Int>]
        var drawCount: Int { regular.count + 1 }
    }

    /// The output pixel size is only known at encode time. Keep a bounded cache
    /// shared by compatible snapshots, including a cached miss for a regular path.
    final class Geometry {
        let path: WSSParticlesRenderer.Path
        let thickness: Float
        let halo: Float
        let perspective: SIMD2<Float>
        private struct Entry {
            let pixel: Float
            let correction: Correction?
        }

        private let entries = OSAllocatedUnfairLock(initialState: [Entry]())

        init(
            path: WSSParticlesRenderer.Path, thickness: Float, halo: Float,
            perspective: SIMD2<Float>
        ) {
            self.path = path
            self.thickness = thickness
            self.halo = halo
            self.perspective = perspective
        }

        func correction(pixel: Float) -> Correction? {
            entries.withLock { cached in
                if let index = cached.firstIndex(where: { $0.pixel == pixel }) {
                    let hit = cached.remove(at: index)
                    cached.append(hit)
                    return hit.correction
                }
                let plan = WSSParticlesLightBandGeometry(
                    path: path, width: thickness, halo: halo, pixel: pixel, perspective: perspective
                )
                let correction: Correction?
                if plan.patches.isEmpty {
                    correction = nil
                } else if let buffer = plan.patches.withUnsafeBytes({ bytes in
                    path.buffer.device.makeBuffer(
                        bytes: bytes.baseAddress!, length: bytes.count, options: .storageModeShared)
                }) {
                    correction = Correction(
                        buffer: buffer, patchCount: plan.patches.count, regular: plan.regular)
                } else {
                    WSSParticlesLightBandRenderer.logger.error(
                        "Could not allocate light band correction geometry")
                    correction = nil
                }
                // Allow simultaneous canvas, preview and desktop sizes without
                // retaining all intermediate sizes during an interactive resize.
                if cached.count == 4 { cached.removeFirst() }
                cached.append(Entry(pixel: pixel, correction: correction))
                return correction
            }
        }
    }

    private typealias PatchPipelines = [Bool: Result<MTLRenderPipelineState, Error>]
    private static let logger = Logger(
        subsystem: "com.wirdschonsoftware.wupsy", category: "LightBand")
    private let patchPipelines: OSAllocatedUnfairLock<PatchPipelines>
    let geometries: [Int: Geometry]
    let clean: MTLRenderPipelineState?
    let structured: MTLRenderPipelineState?
    private let library: MTLLibrary

    init(
        clean needsClean: Bool, structured needsStructure: Bool, device: MTLDevice,
        geometries: [Int: Geometry],
        previous: WSSParticlesLightBandRenderer?
    ) throws {
        let library = try previous?.library ?? device.makeLibrary(source: Self.shader, options: nil)
        self.library = library
        self.geometries = geometries
        patchPipelines = previous?.patchPipelines ?? OSAllocatedUnfairLock(initialState: [:])
        clean =
            needsClean
            ? try previous?.clean
                ?? Self.pipeline("lightBandFragment", library: library, device: device)
            : nil
        structured =
            needsStructure
            ? try previous?.structured
                ?? Self.pipeline("structuredBandFragment", library: library, device: device)
            : nil
    }

    private static func pipeline(
        _ fragment: String, vertex: String = "lightBandVertex", library: MTLLibrary,
        device: MTLDevice
    ) throws -> MTLRenderPipelineState {
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: vertex)
        descriptor.fragmentFunction = library.makeFunction(name: fragment)
        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = .bgra8Unorm
        WSSStaticResources.configureImageBlend(attachment, composition: .sourceOver)
        return try device.makeRenderPipelineState(descriptor: descriptor)
    }

    private func patchPipeline(structured: Bool) -> MTLRenderPipelineState? {
        patchPipelines.withLock { cache in
            if let result = cache[structured] { return try? result.get() }
            let result = Result {
                try Self.pipeline(
                    structured ? "patchStructured" : "patchClean", vertex: "patchVertex",
                    library: library, device: library.device)
            }
            if case .failure(let error) = result {
                Self.logger.error("Could not create light band correction pipeline: \(error)")
            }
            cache[structured] = result
            return try? result.get()
        }
    }

    func encode(
        _ style: WSSParticlesLayer.LightBand, index: Int, seed: UInt32,
        encoder: MTLRenderCommandEncoder, canvas: SIMD2<Float>, projection: SIMD2<Float>,
        pixel: Float, depth: WSSMusicNotesDepth.Uniforms
    ) {
        let pattern = style.structure.flatMap { $0.isEffective ? $0 : nil }
        guard let pipeline = (pattern == nil ? clean : structured), let geometry = geometries[index]
        else { return }
        let path = geometry.path
        let filterPixel = min(8, pixel)
        // Command buffers retain the allocation even if a later output size replaces the cache entry.
        let correction = geometry.correction(pixel: filterPixel)
        let patchPipeline = correction.flatMap { _ in self.patchPipeline(structured: pattern != nil)
        }
        let count = path.segments + (path.closed ? 1 : 3)
        let halo = geometry.halo
        var uniforms = Uniforms(
            geometry: SIMD4(projection.x, projection.y, style.thickness * 0.5, halo),
            color: SIMD4(style.color.red, style.color.green, style.color.blue, style.opacity),
            canvas: SIMD4(canvas.x, canvas.y, path.origin.x, path.origin.y),
            filter: SIMD4(filterPixel, style.glow, Float(path.segments), path.closed ? 1 : 0),
            perspective: SIMD4(geometry.perspective.x, geometry.perspective.y, 0, 0))
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(path.buffer, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        var depth = depth
        encoder.setFragmentBytes(
            &depth, length: MemoryLayout<WSSMusicNotesDepth.Uniforms>.stride, index: 2)
        if let pattern {
            let cells =
                path.closed ? max(1, UInt32((path.length / Double(pattern.size)).rounded())) : 0
            var structure = StructureUniforms(
                coordinates: SIMD4(
                    Float(path.length), 1 / pattern.size, pattern.strength, pattern.softness),
                pattern: SIMD4(seed ^ 0xB461_DDA9, pattern.profile == .grain ? 0 : 1, cells, 0))
            encoder.setFragmentBytes(
                &structure, length: MemoryLayout<StructureUniforms>.stride, index: 3)
        }
        guard let correction, let patchPipeline else {
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: count * 2)
            return
        }
        let cap = path.closed ? 0 : 1
        for range in correction.regular {
            let first = range.lowerBound == 0 ? 0 : range.lowerBound + cap
            let last = range.upperBound + cap + (range.upperBound == path.segments ? cap : 0)
            encoder.drawPrimitives(
                type: .triangleStrip, vertexStart: first * 2, vertexCount: (last - first + 1) * 2)
        }
        encoder.setRenderPipelineState(patchPipeline)
        encoder.setVertexBuffer(correction.buffer, offset: 0, index: 4)
        encoder.setFragmentBuffer(path.buffer, offset: 0, index: 4)
        encoder.drawPrimitives(
            type: .triangleStrip, vertexStart: 0, vertexCount: 4,
            instanceCount: correction.patchCount)
    }

    private static let shader = """
        #include <metal_stdlib>
        using namespace metal;
        \(WSSMusicNotesDepth.metalSide)

        struct BandUniforms {
            float4 geometry, color, canvas;
            float4 filter, perspective;
        };

        struct BandVertex {
            float4 position [[position]];
            float2 distance;
            float2 radii;
            float progress;
        };

        vertex BandVertex lightBandVertex(uint id [[vertex_id]],
            device const float4 *stations [[buffer(0)]], constant BandUniforms &u [[buffer(1)]]
        ) {
            int row = int(id >> 1) - (u.filter.w > 0 ? 0 : 1);
            int last = int(u.filter.z);
            int index = clamp(row, 0, last);
            float4 station = stations[index];
            float progress = float(index) / float(last);
            float cap = row < 0 ? -1.0 : (row > last ? 1.0 : 0.0);
            float2 normal = station.zw;
            float2 tangent = float2(normal.y, -normal.x);
            float scale = mix(u.perspective.x, u.perspective.y, progress);
            float core = u.geometry.z * scale;
            float halo = u.geometry.w * scale;
            // Keep a filter shoulder in the mesh, including at the round end caps.
            float extent = max(core, 0.5 * u.filter.x) + halo + u.filter.x;
            float lateral = (id & 1) != 0 ? extent : -extent;
            float axial = cap * extent;
            float2 position = u.canvas.zw + station.xy + normal * lateral + tangent * axial - u.canvas.xy * 0.5;
            return {float4(position * u.geometry.xy, 0, 1), float2(lateral, axial), float2(core, halo), progress};
        }

        inline float2 bandCoverage(BandVertex v, constant BandUniforms &u, float distance) {
            float pixel = u.filter.x;
            float coreRadius = max(v.radii.x, 0.5 * pixel);
            float energy = min(1.0, v.radii.x / coreRadius);
            float core = energy * (1 - smoothstep(coreRadius - 0.5 * pixel, coreRadius + 0.5 * pixel, distance));
            float glow = 0;
            if (v.radii.y > 0) {
                float fringe = max(0.0, distance - v.radii.x) / v.radii.y;
                glow = 0.46 * u.filter.y * exp(-3.2 * fringe * fringe) * (1 - smoothstep(0.62, 1.0, fringe));
                glow *= min(1.0, (v.radii.x + v.radii.y) / pixel);
            }
            return float2(core, glow);
        }

        inline float4 bandColor(float2 coverage, constant BandUniforms &u) {
            float alpha = u.color.a * (coverage.x + coverage.y * (1 - coverage.x));
            return float4(u.color.rgb * alpha, alpha);
        }

        fragment float4 lightBandFragment(BandVertex v [[stage_in]], constant BandUniforms &u [[buffer(1)]],
                                          constant PathDepth &depth [[buffer(2)]]) {
            if (!pathDepthMatches(v.progress, depth)) discard_fragment();
            return bandColor(bandCoverage(v, u, length(v.distance)), u);
        }

        struct StructureUniforms {
            float4 coordinates;
            uint4 pattern;
        };

        inline uint bandHash(int2 cell, uint seed, int period) {
            if (period > 0) {
                cell.x %= period;
                if (cell.x < 0) cell.x += period;
            }
            uint h = seed ^ (uint(cell.x) * 0x9E3779B9u) ^ (uint(cell.y) * 0x85EBCA6Bu);
            h = (h ^ (h >> 16)) * 0x7FEB352Du;
            h = (h ^ (h >> 15)) * 0x846CA68Bu;
            return h ^ (h >> 16);
        }

        inline float bandUnit(uint hash) { return float(hash >> 8) * (1.0 / 16777216.0); }

        inline float valueField(float2 p, uint seed, int period) {
            int2 cell = int2(floor(p));
            float2 f = fract(p);
            f = f * f * (3 - 2 * f);
            float a = bandUnit(bandHash(cell, seed, period));
            float b = bandUnit(bandHash(cell + int2(1, 0), seed, period));
            float c = bandUnit(bandHash(cell + int2(0, 1), seed, period));
            float d = bandUnit(bandHash(cell + int2(1, 1), seed, period));
            return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
        }

        inline float poreField(float2 p, uint seed, int period, float strength) {
            int2 cell = int2(floor(p));
            float2 local = fract(p);
            float nearest = 16;
            for (int y = -1; y <= 1; ++y) {
                for (int x = -1; x <= 1; ++x) {
                    int2 neighbor = int2(x, y);
                    uint h = bandHash(cell + neighbor, seed, period);
                    // Vary center, footprint, aspect and shear independently within each cell.
                    float2 random = float2(h & 255u, (h >> 8) & 255u) / 255.0;
                    float radius = mix(0.20, 0.63, float((h >> 16) & 255u) / 255.0);
                    radius *= mix(0.56, 1.06, strength);
                    float aspect = mix(0.58, 1.24, float((h >> 24) & 15u) / 15.0);
                    float shear = mix(-0.49, 0.49, float(h >> 28) / 15.0);
                    float2 delta = local - float2(neighbor) - (0.13 + 0.74 * random);
                    float2 q = float2(delta.x + shear * delta.y, delta.y / aspect) / radius;
                    nearest = min(nearest, dot(q, q));
                }
            }
            return sqrt(nearest) - 1;
        }

        inline float2 bandCoordinate(BandVertex v, constant BandUniforms &u,
                                     constant StructureUniforms &s) {
            // Periodic coordinates use the unwrapped station through the seam.
            if (s.pattern.z > 0) {
                return float2(v.progress * float(s.pattern.z), v.distance.x * s.coordinates.y);
            }
            float start = u.perspective.x;
            float slope = u.perspective.y - start;
            if (start == 1 && slope == 0) {
                return float2((v.progress * s.coordinates.x + v.distance.y) * s.coordinates.y,
                              v.distance.x * s.coordinates.y);
            }
            float scale = mix(start, u.perspective.y, v.progress);
            // Integrate the reciprocal scale to size the cells in the arc direction.
            float arc = abs(slope) < 0.001 ? v.progress / start : log(scale / start) / slope;
            return float2(arc * s.coordinates.x + v.distance.y / scale, v.distance.x / scale)
                * s.coordinates.y;
        }

        inline float2 structureModulation(float2 p, float footprint, constant StructureUniforms &s) {
            float strength = s.coordinates.z;
            float softness = s.coordinates.w;
            float signal;
            float edge;
            int period = int(s.pattern.z);
            uint seed = s.pattern.x;
            if (s.pattern.y == 0) {
                // A second, differently seeded octave gives uneven grain sizes.
                float coarse = valueField(p, seed, period);
                float fine = valueField(p * 2.0 + float2(0.3125, -0.625), seed ^ 0x54FA8391u, period * 2);
                fine = mix(fine, 0.5, smoothstep(0.15, 0.65, footprint));
                signal = 0.60 * coarse + 0.40 * fine - mix(0.31, 0.58, strength);
                edge = mix(0.022, 0.17, softness) + min(0.26, footprint * 0.36);
            } else {
                // A slower, independent field distorts the pore outlines. The warp
                // wraps with the same circumference as the main pore field.
                int warpPeriod = (period + 1) / 2;
                float xScale = period > 0 ? float(warpPeriod) / float(period) : 0.5;
                float2 q = p * float2(xScale, 0.5) + float2(0.6875, 0.3125);
                float2 warped = p + float2(0, 0.38 * (valueField(q, seed ^ 0x02CA116Du, warpPeriod) - 0.5));
                signal = poreField(warped, seed, period, strength);
                edge = mix(0.05, 0.44, softness) + min(0.75, footprint * 0.80);
            }
            float core = smoothstep(-edge, edge, signal);
            float halo = smoothstep(-edge * 1.42, edge * 1.22, signal);
            float resolved = 1 - smoothstep(0.45, 1.2, footprint);
            float meanCoverage = s.pattern.y == 0 ? mix(0.92, 0.32, strength) : mix(0.94, 0.56, strength);
            float amount = smoothstep(0.0, 0.90, strength);
            return mix(float2(1), mix(float2(meanCoverage), float2(core, halo), resolved), amount);
        }

        fragment float4 structuredBandFragment(BandVertex v [[stage_in]], constant BandUniforms &u [[buffer(1)]],
                                               constant PathDepth &depth [[buffer(2)]],
                                               constant StructureUniforms &s [[buffer(3)]]) {
            float2 p = bandCoordinate(v, u, s);
            float footprint = max(length(dfdx(p)), length(dfdy(p)));
            if (!pathDepthMatches(v.progress, depth)) discard_fragment();
            return bandColor(bandCoverage(v, u, length(v.distance)) * structureModulation(p, footprint, s), u);
        }

        struct Patch {
            float4 bounds;
            uint4 span;
        };

        struct PatchVertex {
            float4 position [[position]];
            float2 point;
            uint4 span [[flat]];
        };

        vertex PatchVertex patchVertex(uint id [[vertex_id]], uint instance [[instance_id]],
            constant BandUniforms &u [[buffer(1)]], device const Patch *patches [[buffer(4)]]) {
            Patch patch = patches[instance];
            float2 p = mix(patch.bounds.xy, patch.bounds.zw, float2(id & 1, id >> 1));
            return {float4((p - (u.canvas.xy * 0.5 - u.canvas.zw)) * u.geometry.xy, 0, 1), p, patch.span};
        }

        struct PatchSample {
            BandVertex band;
            float radial;
            bool clipped;
        };

        inline PatchSample samplePatch(PatchVertex in, device const float4 *stations,
                                       constant BandUniforms &u) {
            uint n = uint(u.filter.z);
            bool closed = u.filter.w > 0;
            uint first = closed ? in.span.x % n : in.span.x;
            uint last = closed ? in.span.y % n : in.span.y;
            float4 start = stations[first], end = stations[last];
            float2 startTangent = float2(start.w, -start.z);
            float2 endTangent = float2(end.w, -end.z);
            bool clipped = (in.span.z != 0 && dot(in.point - start.xy, startTangent) < 0)
                || (in.span.w != 0 && dot(in.point - end.xy, endTangent) >= 0);
            float best = INFINITY;
            float progress = 0, lateral = 0, axial = 0, radial = 0;
            for (uint i = in.span.x; i < in.span.y; ++i) {
                uint index = closed ? i % n : i;
                float2 a = stations[index].xy, b = stations[index + 1].xy;
                float2 ab = b - a;
                float d2 = dot(ab, ab);
                if (d2 < 1e-10) continue;
                float raw = dot(in.point - a, ab) / d2;
                float t = clamp(raw, 0.0, 1.0);
                float2 delta = in.point - (a + ab * t);
                float phase = (float(i) + t) / float(n);
                float distance = length(delta);
                float scale = mix(u.perspective.x, u.perspective.y, closed ? 0.0 : phase);
                float score = distance / scale;
                if (score < best - 1e-4) {
                    best = score;
                    progress = phase;
                    radial = distance;
                    float2 tangent = ab * rsqrt(d2);
                    lateral = dot(delta, float2(-tangent.y, tangent.x));
                    axial = !closed && ((i == 0 && raw < 0) || (i + 1 == n && raw > 1))
                        ? dot(delta, tangent) : 0;
                }
            }
            float scale = mix(u.perspective.x, u.perspective.y, closed ? 0.0 : progress);
            BandVertex band = {in.position, float2(lateral, axial), u.geometry.zw * scale, progress};
            return {band, radial, clipped || isinf(best)};
        }

        fragment float4 patchClean(PatchVertex in [[stage_in]], constant BandUniforms &u [[buffer(1)]],
            constant PathDepth &depth [[buffer(2)]], device const float4 *stations [[buffer(4)]]) {
            PatchSample sample = samplePatch(in, stations, u);
            float progress = u.filter.w > 0 ? fract(sample.band.progress) : sample.band.progress;
            if (sample.clipped || !pathDepthMatches(progress, depth)) discard_fragment();
            return bandColor(bandCoverage(sample.band, u, sample.radial), u);
        }

        fragment float4 patchStructured(PatchVertex in [[stage_in]], constant BandUniforms &u [[buffer(1)]],
            constant PathDepth &depth [[buffer(2)]], constant StructureUniforms &s [[buffer(3)]],
            device const float4 *stations [[buffer(4)]]) {
            PatchSample sample = samplePatch(in, stations, u);
            float2 p = bandCoordinate(sample.band, u, s);
            float2 dx = dfdx(p);
            float2 dy = dfdy(p);
            float period = float(s.pattern.z);
            if (period > 0) {
                dx.x -= round(dx.x / period) * period;
                dy.x -= round(dy.x / period) * period;
            }
            float footprint = max(length(dx), length(dy));
            float progress = u.filter.w > 0 ? fract(sample.band.progress) : sample.band.progress;
            if (sample.clipped || !pathDepthMatches(progress, depth)) discard_fragment();
            return bandColor(bandCoverage(sample.band, u, sample.radial) * structureModulation(p, footprint, s), u);
        }
        """
}
