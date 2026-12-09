// G2 prototype (mask-based slime drain), not part of the product.
// One fragment shader draws background, puddle and the optional upper grate layer
// in a single pass. The material function is a copy of the product's
// WSSSlimePrototypeRenderer.materialSource (9c2c510).
enum DrainShader {
    static let source = """
        #include <metal_stdlib>
        using namespace metal;

        struct Raster { float4 position [[position]]; };

        vertex Raster drainVertex(uint id [[vertex_id]]) {
            float2 uv = float2(id & 1, id >> 1);
            return { float4(uv * 2 - 1, 0, 1) };
        }

        // ---- copy of the product material -----------------------------------------
        struct Surface { float distance; float radius; float2 slope; };

        float4 shadeMaterial(
            Surface surface, float4 material, float coverage, float thickness, float intensity,
            float3 reflection
        ) {
            float2 slope = surface.slope * rsqrt(max(1.0f, dot(surface.slope, surface.slope)));
            float3 normal = float3(slope, sqrt(max(0.0f, 1 - dot(slope, slope))));
            float diffuse = saturate(dot(normal, float3(-0.49, -0.39, 0.78)));
            float key = smoothstep(0.64f, 1.0f, dot(normal, float3(-0.42, -0.38, 0.824)));
            float fill = smoothstep(0.60f, 1.0f, dot(normal, float3(0.60, 0.35, 0.72)));
            float rim = 1 - normal.z;
            float gloss = intensity * (0.38f * key * key + 0.13f * fill) * mix(0.35f, 1.0f, thickness);
            float alpha = coverage * saturate(
                material.a * mix(0.45f, 1.0f, thickness) + 0.22f * gloss + 0.06f * rim);
            float3 body = material.rgb * mix(0.54f, 1.02f, diffuse);
            float3 color = mix(body, reflection, gloss);
            return float4(color * alpha, alpha);
        }

        // ---- parameters -------------------------------------------------------------
        // P[0] view origin xy (scene px), scene px per output pixel, travel (px)
        // P[1] puddle size xy, padding, unused
        // P[2] texture size xy (with padding), sink strength, structure strength
        // P[3] variant, field kind, show mode, refraction strength
        // P[4] background (0 plain, 1 floor), upper grates on, grate opacity, drain active
        // P[5] material color rgb, density      P[6] reflection rgb, gloss
        // P[7] grate count, unused
        // P[8..9] grate center xy, half xy      P[10..11] slots, orientation, slot width, pitch
        // P[12] flow layout (0 full 8 B, 1 phase+speed 4 B, 2 phase 2 B), phase range px,
        //       lowering already baked into the main texture, tap distance (texels) of the derived direction
        // P[13] 1 / texture size xy, flow texture present, opening distance texture present
        // P[14] potential range (px^2) of the 4 byte layout, speed reference (px per px)

        float hash21(float2 p) {
            p = fract(p * float2(123.34f, 456.21f));
            p += dot(p, p + 45.32f);
            return fract(p.x * p.y);
        }

        float vnoise(float2 p) {
            float2 i = floor(p);
            float2 f = fract(p);
            f = f * f * f * (f * (f * 6 - 15) + 10);
            float a = hash21(i);
            float b = hash21(i + float2(1, 0));
            float c = hash21(i + float2(0, 1));
            float d = hash21(i + float2(1, 1));
            return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
        }

        float slotsDistance(float2 p, float4 g, float4 info) {
            float2 q = p - g.xy;
            float2 half2 = g.zw;
            if (info.y > 0.5f) { q = q.yx; half2 = g.wz; }
            float n = info.x;
            float idx = clamp(floor(q.x / info.w + n * 0.5f), 0.0f, n - 1);
            float cx = (idx + 0.5f - n * 0.5f) * info.w;
            float corner = info.z * 0.5f;
            float2 e = abs(float2(q.x - cx, q.y)) - float2(0, half2.y - 18 - corner);
            return length(max(e, 0.0f)) + min(max(e.x, e.y), 0.0f) - corner;
        }

        float frameDistance(float2 p, float4 g) {
            float2 e = abs(p - g.xy) - (g.zw - 6);
            return length(max(e, 0.0f)) + min(max(e.x, e.y), 0.0f) - 6;
        }

        // Grate bars: the frame without the slots. Returns color and coverage.
        float4 grateLayer(float2 p, constant float4 *P, float aa) {
            float4 result = float4(0);
            for (int k = 0; k < int(P[7].x); ++k) {
                float4 g = P[8 + k];
                float4 info = P[10 + k];
                float frame = frameDistance(p, g);
                float slot = slotsDistance(p, g, info);
                float cover = (1 - smoothstep(-aa, aa, frame)) * smoothstep(-aa, aa, slot);
                if (cover <= 0) { continue; }
                float edge = smoothstep(0.0f, 3.5f, slot) * smoothstep(0.0f, 4.0f, -frame);
                float3 metal = mix(float3(0.24, 0.25, 0.27), float3(0.52, 0.54, 0.57), edge);
                metal *= 0.92f + 0.08f * vnoise(p / 5);
                result = float4(metal, cover);
            }
            return result;
        }

        float3 floorColor(float2 p) {
            float2 cell = floor(p / 120);
            float2 g = abs(fract(p / 120 + 0.5f) - 0.5f) * 120;
            float grout = 1 - smoothstep(1.5f, 3.2f, min(g.x, g.y));
            float tone = 0.93f + 0.07f * hash21(cell);
            float3 base = float3(0.80, 0.77, 0.70) * tone * (0.95f + 0.05f * vnoise(p / 9));
            return mix(base, float3(0.34, 0.32, 0.29), grout * 0.85f);
        }

        float3 plainColor(float2 p) {
            float2 fine = abs(fract(p / 50 + 0.5f) - 0.5f) * 50;
            float2 coarse = abs(fract(p / 200 + 0.5f) - 0.5f) * 200;
            float lineFine = 1 - smoothstep(0.8f, 1.8f, min(fine.x, fine.y));
            float lineCoarse = 1 - smoothstep(1.2f, 2.8f, min(coarse.x, coarse.y));
            float3 base = float3(0.87, 0.88, 0.91) * (0.96f + 0.04f * vnoise(p / 13));
            base = mix(base, float3(0.62, 0.66, 0.74), lineFine * 0.6f);
            return mix(base, float3(0.34, 0.40, 0.52), lineCoarse * 0.8f);
        }

        // ---- flow texture access ----------------------------------------------------
        struct FlowSample { float D; float2 vel; };

        // Compact layouts: code 0 = no flow, codes 1...65535 span 0...range.
        float codePhase(float c, constant float4 *P) {
            return (c * 65535.0f - 1.0f) * (P[12].y / 65534.0f);
        }

        float holeDistanceAt(
            float2 uv, constant float4 *P, texture2d<float> flow, texture2d<float> aid
        ) {
            constexpr sampler linear(coord::normalized, filter::linear, address::clamp_to_edge);
            if (int(P[12].x) == 0) { return flow.sample(linear, uv).w; }
            if (P[13].w > 0.5f) { return aid.sample(linear, uv).x; }
            return 4000.0f;
        }

        FlowSample sampleFlow(texture2d<float> flow, constant float4 *P, float2 uv) {
            constexpr sampler linear(coord::normalized, filter::linear, address::clamp_to_edge);
            constexpr sampler nearest(coord::normalized, filter::nearest, address::clamp_to_edge);
            FlowSample r;
            r.D = -1;
            r.vel = float2(0);
            if (P[13].z < 0.5f) { return r; }
            int format = int(P[12].x);
            if (format == 0) {
                float4 fl = flow.sample(linear, uv);
                r.D = fl.x;
                r.vel = fl.yz;
                return r;
            }
            if (flow.sample(nearest, uv).x < 0.5f / 65535.0f) { return r; }
            float4 c = flow.sample(linear, uv);
            r.D = codePhase(c.x, P);
            float2 e = P[13].xy * P[12].w;
            float2 texel = float2(P[2].x * e.x, P[2].y * e.y);
            float floorCode = 0.5f / 65535.0f;
            // Poisson in the 4 byte layout: direction and speed from the gradient of the stored
            // potential (green channel), as the 8 byte layout was filled; everything else from
            // the gradient of the phase.
            bool potential = format == 1 && int(P[3].y) == 1;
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
            float scale = potential ? P[14].x : P[12].y / 65534.0f * 65535.0f;
            float2 g = float2(xp - xm, yp - ym) * scale / (2 * texel);
            float len = length(g);
            if (potential) {
                if (len > 1e-6f) {
                    r.vel = -g / len * clamp(len / P[14].y, 0.12f, 1.0f);
                }
            } else if (len > 0.02f) {
                r.vel = -g / len * (format == 1 ? c.y : 1.0f);
            }
            return r;
        }

        // The picture behind the puddle: floor, lower grates, or a plain grid with the pit.
        float3 sceneColor(
            float2 p, constant float4 *P, texture2d<float> flow, texture2d<float> aid, float aa
        ) {
            constexpr sampler linear(coord::normalized, filter::linear, address::clamp_to_edge);
            float3 color;
            if (P[4].x > 0.5f) {
                color = floorColor(p);
                for (int k = 0; k < int(P[7].x); ++k) {
                    float4 g = P[8 + k];
                    float4 info = P[10 + k];
                    float frame = frameDistance(p, g);
                    float slot = slotsDistance(p, g, info);
                    float inside = 1 - smoothstep(-aa, aa, frame);
                    float3 metal = mix(float3(0.24, 0.25, 0.27), float3(0.50, 0.52, 0.55),
                        smoothstep(0.0f, 4.0f, slot));
                    float3 pit = mix(float3(0.10, 0.10, 0.12), float3(0.02, 0.02, 0.03),
                        smoothstep(0.0f, -9.0f, slot));
                    float3 grate = mix(metal, pit, 1 - smoothstep(-aa, aa, slot));
                    color = mix(color, grate, inside);
                }
            } else {
                color = plainColor(p);
                float2 uv = (p + P[1].z) / P[2].xy;
                if (all(uv >= 0) && all(uv <= 1)) {
                    float sd = holeDistanceAt(uv, P, flow, aid);
                    float pit = 1 - smoothstep(-aa, aa, sd);
                    float3 inner = mix(float3(0.16, 0.16, 0.19), float3(0.02, 0.02, 0.03),
                        smoothstep(0.0f, -12.0f, sd));
                    color = mix(color, inner, pit);
                }
            }
            return color;
        }

        float bumpBase(float2 q) {
            return vnoise(q / 46.0f) + 0.5f * vnoise(q / 21.0f + 9.0f);
        }

        // World-space noise, smeared along the flow for the streaky variant.
        float bumpHeight(float2 q, float2 dir, float smear) {
            if (smear <= 0.0f) { return bumpBase(q); }
            float sum = 0;
            for (int k = -2; k <= 2; ++k) { sum += bumpBase(q + dir * (float(k) * smear)); }
            return sum * 0.2f;
        }

        // -grad of the bump height at q: a shift of the (Y down) normal.
        float2 bumpShift(float2 q, float2 dir, float stretch) {
            const float e = 1.3f;
            float hx = bumpHeight(q - float2(e, 0), dir, stretch) - bumpHeight(q + float2(e, 0), dir, stretch);
            float hy = bumpHeight(q - float2(0, e), dir, stretch) - bumpHeight(q + float2(0, e), dir, stretch);
            return float2(hx, hy) / (2 * e);
        }

        fragment float4 drainFragment(
            Raster in [[stage_in]], constant float4 *P [[buffer(0)]],
            texture2d<float> field [[texture(0)]], texture2d<float> flow [[texture(1)]],
            texture2d<float> aid [[texture(2)]]
        ) {
            constexpr sampler linear(coord::normalized, filter::linear, address::clamp_to_edge);
            float2 p = P[0].xy + in.position.xy * P[0].z;
            float aa = 0.5f * P[0].z;
            float travel = P[0].w;
            int variant = int(P[3].x);
            int mode = int(P[3].z);
            float refraction = P[3].w;
            float2 uv = (p + P[1].z) / P[2].xy;
            bool inField = all(uv >= 0) && all(uv <= 1);

            float3 background = sceneColor(p, P, flow, aid, aa);
            float4 fv = inField ? field.sample(linear, uv) : float4(0, 0, 1, 0);
            FlowSample fs;
            fs.D = -1;
            fs.vel = float2(0);
            if (inField) { fs = sampleFlow(flow, P, uv); }
            float distance = fv.z * 64.0f;
            float coverage = 1 - smoothstep(-aa, aa, distance);

            float D = fs.D;
            float2 vel = fs.vel;
            float speedFactor = length(vel);
            float2 dir = speedFactor > 0.001f ? vel / speedFactor : float2(0);
            bool flowing = D >= 0 && P[4].w > 0.5f && speedFactor > 0.001f;

            // ---- diagnostic views ------------------------------------------------------
            if (mode == 1 || mode == 2) {
                float3 color = background * 0.35f;
                if (coverage > 0) {
                    float3 view;
                    if (mode == 1) {
                        if (D < 0) { view = float3(0.25); }
                        else {
                            float band = abs(fract(D / 25) - 0.5f);
                            float line = 1 - smoothstep(0.0f, 0.05f, band) ;
                            float t = saturate(D / 400.0f);
                            float3 ramp = mix(float3(1.0, 0.85, 0.2), float3(0.1, 0.25, 0.85), sqrt(t));
                            view = mix(ramp, float3(0), line * 0.7f);
                        }
                    } else {
                        if (!flowing) { view = float3(0.25); }
                        else {
                            // cos(a + phase) from the unit vector: atan2 is unreliable near x = 0
                            // with fast math (it flipped the hue of nearly vertical directions).
                            float3 phase = float3(0, 2.094f, 4.188f);
                            float3 hue = 0.5f + 0.5f * (dir.x * cos(phase) - dir.y * sin(phase));
                            view = hue * (0.35f + 0.65f * speedFactor);
                        }
                    }
                    color = mix(color, view, coverage);
                }
                return float4(color, 1);
            }

            // ---- surface ---------------------------------------------------------------
            float2 n = float2(fv.x, fv.y);
            float thickness = fv.w;
            float sink = P[2].z;
            float structure = P[2].w;
            float inner = smoothstep(0.5f, 14.0f, -distance);
            if (flowing) {
                const float R = 46.0f;
                const float depth = 26.0f;
                float g = exp(-D / R);
                if (P[12].z < 0.5f) {
                    // The funnel towards the opening, as a baked lowering would add it.
                    n += dir * (sink * depth / R * g);
                    thickness *= max(0.2f, 1 - 0.55f * min(sink, 1.5f) * exp(-D / (R * 0.8f)));
                }
                if (variant == 1 || variant == 2) {
                    const float lambda = 44.0f;
                    float phase = 6.2832f * (D + travel) / lambda;
                    float fade = smoothstep(2.0f, 14.0f, D) * inner * smoothstep(0.02f, 0.3f, speedFactor);
                    n += dir * (1.7f * structure * 6.2832f / lambda * cos(phase) * fade);
                }
                if (variant == 2 || variant == 3) {
                    const float cycle = 90.0f;
                    float strength = variant == 2 ? 8.0f : (13.0f);
                    float stretch = variant == 2 ? 0.0f : 9.0f;
                    float2 shift = float2(0);
                    for (int i = 0; i < 2; ++i) {
                        float f = fract(travel / cycle + 0.5f * float(i));
                        float w = 1 - abs(2 * f - 1);
                        float2 q = p - dir * (cycle * f * (variant == 3 ? speedFactor : 1.0f));
                        shift += w * bumpShift(q, dir, stretch);
                    }
                    float fade = inner * smoothstep(1.0f, 10.0f, D) * smoothstep(0.02f, 0.3f, speedFactor);
                    n += shift * (strength * structure * fade);
                }
            }

            if (coverage <= 0) {
                float3 outside = background;
                if (P[4].y > 0.5f) {
                    float4 grate = grateLayer(p, P, aa);
                    outside = mix(outside, grate.rgb, grate.a * P[4].z);
                }
                return float4(outside, 1);
            }

            Surface surface;
            surface.distance = distance;
            surface.radius = 0;
            surface.slope = n;
            float4 shaded = shadeMaterial(
                surface, float4(P[5].rgb, 0.82f), coverage, thickness, P[6].w, P[6].rgb) * P[5].w;
            // Light refraction as in the product: the picture behind, shifted along the
            // slope, fading out towards the contour.
            float depthFade = saturate(-distance / 20.0f);
            float edge = smoothstep(0.0f, 0.55f, depthFade) * coverage;
            float2 bent = n * rsqrt(max(1.0f, dot(n, n)));
            float reach = 30.0f * refraction;
            float3 shifted = sceneColor(p - bent * (reach * edge), P, flow, aid, aa);
            float3 color = shaded.rgb + shifted * (1.0f - shaded.a);
            // Where nothing refracts, the picture behind is the plain one.
            if (refraction <= 0.0f) { color = shaded.rgb + background * (1.0f - shaded.a); }
            if (P[4].y > 0.5f) {
                float4 grate = grateLayer(p, P, aa);
                color = mix(color, grate.rgb, grate.a * P[4].z);
            }
            return float4(saturate(color), 1);
        }
        """
}
