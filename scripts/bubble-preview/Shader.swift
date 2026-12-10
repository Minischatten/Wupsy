// B2 prototype (air and soap bubbles), not part of the product.
// Procedural bubble material. No textures of its own, no thread-local arrays, no compute.
enum BubbleShader {
    static let source = """
        #include <metal_stdlib>
        using namespace metal;

        // 0 none (blend), 1 image of the background layer, 2 copy of the scene.
        constant int refractMode [[function_constant(0)]];

        struct Frame {
            float4 geom;    // canvas size, crop
            float4 timing;  // output pixels per canvas pixel, time, output size
            float4 m0;      // body opacity, rim strength, rim power, glow
            float4 m1;      // tint rgb, tint amount
            float4 m2;      // key light, fill light, highlight size, counter light
            float4 m3;      // film mode, film gain, film thickness, film gradient
            float4 m4;      // refraction strength, refraction sign, spatial, dark ring
            float4 m5;      // dark ring width, reserved
        };
        struct Inst { float4 a, b, c, d; };

        float2 toClip(float2 pos, constant Frame &f) {
            return float2((pos.x / f.geom.x * 2 - 1) / f.geom.z,
                          -(pos.y / f.geom.y * 2 - 1) / f.geom.w);
        }

        // ---- Background layers ----------------------------------------------------------
        struct BGOut { float4 position [[position]]; float2 canvas; };
        vertex BGOut bgVertex(uint corner [[vertex_id]], constant Frame &f [[buffer(0)]]) {
            float2 uv = float2(corner % 2, corner / 2);
            float2 pos = uv * f.geom.xy;
            return { float4(toClip(pos, f), 0, 1), pos };
        }
        fragment float4 bgImageFragment(BGOut v [[stage_in]], constant Frame &f [[buffer(0)]],
                                        texture2d<float> tex [[texture(0)]]) {
            constexpr sampler s(coord::normalized, filter::linear, address::clamp_to_edge);
            return tex.sample(s, v.canvas / f.geom.xy);
        }
        // Moving light shafts: an animated layer above the background image.
        fragment float4 bgRaysFragment(BGOut v [[stage_in]], constant Frame &f [[buffer(0)]]) {
            float t = f.timing.y;
            float2 u = v.canvas / f.geom.xy;
            float a = 0.5 + 0.5 * sin(u.x * 18.0 + u.y * 3.0 + t * 0.35);
            float b = 0.5 + 0.5 * sin(u.x * 7.3 - u.y * 2.0 - t * 0.22);
            float shaft = pow(a * b, 2.5) * (1.0 - u.y) * 0.55;
            return float4(float3(0.55, 0.9, 1.0) * shaft, 0);
        }
        vertex float4 copyVertex(uint id [[vertex_id]]) {
            float2 uv = float2((id << 1) & 2, id & 2);
            return float4(uv * 2 - 1, 0, 1);
        }
        fragment float4 copyFragment(float4 position [[position]],
                                     texture2d<float> scene [[texture(0)]]) {
            constexpr sampler exact(coord::pixel, filter::nearest);
            return scene.sample(exact, position.xy);
        }

        // ---- Bubble -----------------------------------------------------------------------
        struct BOut {
            float4 position [[position]];
            float2 canvas;
            float2 uv;
            float4 a; float4 b; float4 c; float4 d;
        };
        vertex BOut bubbleVertex(uint corner [[vertex_id]], uint id [[instance_id]],
                                 constant Frame &f [[buffer(0)]], const device Inst *insts [[buffer(1)]]) {
            Inst s = insts[id];
            float2 uv = float2(corner % 2, corner / 2) * 2 - 1;
            float2 pos = s.a.xy + uv * s.d.x * s.a.z;
            BOut o;
            o.position = float4(toClip(pos, f), 0, 1);
            o.canvas = pos;
            o.uv = uv * s.d.x;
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
            float k = f.m4.x * f.m4.y * (0.30 + 0.9 * r * r * r);
            float lens = smoothstep(1.0, 0.86, r) * alpha;
            if (popP >= 0.0) lens *= (variant == 3 ? 0.0 : (1.0 - saturate(popP)));
            Shaded s;
            s.color = acc;
            s.lens = lens;
            s.offset = q * R * k;
            return s;
        }

        // R0: plain premultiplied blending.
        fragment float4 bubbleFragmentBlend(BOut v [[stage_in]], constant Frame &f [[buffer(0)]]) {
            return shadeBubble(v, f).color;
        }

        // R1 and R2: the lens replaces what lies behind the bubble by the shifted lookup.
        // `current` is the render target (framebuffer fetch); `backdrop` is the background
        // image (R1) or a copy of the scene (R2).
        fragment float4 bubbleFragmentFetch(BOut v [[stage_in]], constant Frame &f [[buffer(0)]],
                                            texture2d<float> backdrop [[texture(0)]],
                                            float4 current [[color(0)]]) {
            constexpr sampler pix(coord::pixel, filter::linear, address::clamp_to_edge);
            constexpr sampler nrm(coord::normalized, filter::linear, address::clamp_to_edge);
            Shaded s = shadeBubble(v, f);
            float3 shifted;
            float3 straight;
            if (refractMode == 2) {
                float2 px = v.position.xy;
                shifted = backdrop.sample(pix, px + s.offset * f.timing.x).rgb;
                straight = backdrop.sample(pix, px).rgb;
            } else {
                float2 uv = v.canvas / f.geom.xy;
                shifted = backdrop.sample(nrm, uv + s.offset / f.geom.xy).rgb;
                straight = backdrop.sample(nrm, uv).rgb;
            }
            float4 sh = s.color;
            float3 col = sh.rgb + (current.rgb + (shifted - straight) * s.lens) * (1.0 - sh.a);
            return float4(saturate(col), sh.a + current.a * (1.0 - sh.a));
        }

        // ---- Droplets of a burst --------------------------------------------------------
        struct DOut { float4 position [[position]]; float2 uv; float alpha; };
        vertex DOut dropletVertex(uint corner [[vertex_id]], uint id [[instance_id]],
                                  constant Frame &f [[buffer(0)]], const device float4 *d [[buffer(1)]]) {
            float4 s = d[id];
            float2 uv = float2(corner % 2, corner / 2) * 2 - 1;
            float2 pos = s.xy + uv * 1.3 * s.z;
            return { float4(toClip(pos, f), 0, 1), uv * 1.3, s.w };
        }
        fragment float4 dropletFragment(DOut v [[stage_in]]) {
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
