import Metal
import simd

extension WSSMusicNotesRenderer {
    private struct ReliefUniforms {
        /// Profile, width, height, thicker outline.
        var edge: SIMD4<Float>
        /// Unit vector towards the light (Y down), intensity, reflection.
        var light: SIMD4<Float>
        /// Metallic, gloss, separated clef, radius of the largest drawn quad.
        var material: SIMD4<Float>
        /// Offset on screen (Y down), softness, opacity.
        var shadow: SIMD4<Float>
        /// Rectangles in motif units for each symbol: the motif itself, and its textures.
        var pattern, patternAxis: SIMD4<Float>
        var bounds, tiles: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
    }

    func bind(
        _ relief: WSSMusicNotesRelief, pattern: WSSReliefPattern?, encoder: MTLRenderCommandEncoder
    ) {
        let angle = Float(relief.light.direction) * .pi / 180
        let light = SIMD2(cos(angle), -sin(angle))
        let shadow = relief.activeShadow
        let offset = shadow.map { -light * Float($0.distance) } ?? .zero
        let outline = Float(relief.outlineWidth)
        // Symbols of other layers may have no texture; this layer never selects them.
        let slots = WSSMusicNoteSymbol.allCases.map {
            motifs[WSSMusicNotesMotif($0, clef: relief.clef)]
        }
        // Reaches a little further than the vertex shader for a one pixel edge.
        let reach =
            outline + Float(shadow?.softness ?? 0) + simd_reduce_max(simd_abs(offset)) + 0.05
        var radius: Float = 0.708
        for (symbol, slot) in zip(WSSMusicNoteSymbol.allCases, slots) {
            guard let b = slot?.bounds else { continue }
            let middle = SIMD2<Float>(symbol == .trebleClef ? 0.25 : 0.5, 0.5)
            let far = simd_max(middle - b.lowHalf, b.lowHalf + b.highHalf - middle) + reach
            radius = max(radius, simd_length(far))
        }
        func rectangles(_ value: (WSSMusicNotesPreparedMotif) -> SIMD4<Float>)
            -> (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        {
            let r = slots.map { $0.map(value) ?? SIMD4(0, 0, 1, 1) }
            return (r[0], r[1], r[2], r[3])
        }
        let structure = pattern?.uniforms ?? (.zero, .zero)
        var uniforms = ReliefUniforms(
            edge: SIMD4(
                relief.profile.shaderIndex, Float(relief.width), Float(relief.height), outline),
            light: SIMD4(
                light.x, light.y, Float(relief.light.intensity), Float(relief.light.reflection)),
            material: SIMD4(
                Float(relief.metallic), Float(relief.gloss), slots[3]?.crossings == nil ? 0 : 1,
                radius),
            shadow: SIMD4(
                offset.x, offset.y, Float(shadow?.softness ?? 0), Float(shadow?.opacity ?? 0)),
            pattern: structure.0, patternAxis: structure.1,
            bounds: rectangles(\.bounds), tiles: rectangles(\.tile))
        let length = MemoryLayout<ReliefUniforms>.stride
        encoder.setVertexBytes(&uniforms, length: length, index: 5)
        encoder.setFragmentBytes(&uniforms, length: length, index: 5)
        for (index, slot) in slots.enumerated() {
            encoder.setFragmentTexture(slot?.field, index: 2 + index)
        }
        encoder.setFragmentTexture(slots[3]?.crossings ?? slots[3]?.edges, index: 6)
        switch pattern?.kind {
        case .hammered: encoder.setFragmentTexture(hammered?.texture, index: 7)
        case .custom:
            let tile = (pattern?.picture?.image.asset).flatMap { pictures[.init(value: $0)] }
            assert(tile != nil, "Missing prepared pattern picture")
            encoder.setFragmentTexture(tile?.texture, index: 7)
        default: break
        }
    }

    /// Geometry of raised notes. Motif units have Y down and the note height 1.
    static let reliefShader = """
        struct ReliefUniforms {
            float4 edge, light, material, shadow, pattern, patternAxis;
            float4 bounds[4], tiles[4];
        };

        struct ReliefTextures {
            texture2d<float> quarter [[texture(2)]];
            texture2d<float> eighth [[texture(3)]];
            texture2d<float> pair [[texture(4)]];
            texture2d<float> clef [[texture(5)]];
            texture2d<float> crossings [[texture(6)]];
        #ifdef NOTE_PATTERN
            texture2d<float> tile [[texture(7)]];
        #endif

            // Always inside the texture of the drawn symbol, so gradients stay valid.
            float4 sample(uint symbol, float2 uv, float2 dx, float2 dy) const {
                constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear,
                                    mip_filter::linear);
                switch (symbol) {
                    case 0: return quarter.sample(s, uv, gradient2d(dx, dy)) * 0.5;
                    case 1: return eighth.sample(s, uv, gradient2d(dx, dy)) * 0.5;
                    case 2: return pair.sample(s, uv, gradient2d(dx, dy)) * 0.5;
                    default: return clef.sample(s, uv, gradient2d(dx, dy)) * 0.5;
                }
            }
            float4 crossing(float2 uv, float2 dx, float2 dy) const {
                constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear,
                                    mip_filter::linear);
                return crossings.sample(s, uv, gradient2d(dx, dy));
            }
        };

        struct ReliefVertex {
            float2 place;            // motif units from the middle of the note
            float4 pose [[flat]];    // rotation on screen and turn around the vertical axis
            float2 shadow [[flat]];  // shadow offset within the turned note
            uint symbol [[flat]];
        };

        // Replaces the corner of the note rectangle by one around the motif with room for
        // its outline and shadow.
        ReliefVertex reliefVertex(uint symbol, thread float2 &corner, float angle, float2 turned,
                                  float size, constant ReliefUniforms &r) {
            ReliefVertex out;
            float c = cos(angle), s = -sin(angle);
            float2 offset = float2(c * r.shadow.x + s * r.shadow.y,
                                   -s * r.shadow.x + c * r.shadow.y);
            offset.x /= abs(turned.x) < 0.08f ? (turned.x < 0 ? -0.08f : 0.08f) : turned.x;
            float2 reach = r.edge.w + min(2.0f / size, 0.05f);
            if (r.shadow.w > 0) reach += r.shadow.z + abs(offset);
            float2 middle = float2(symbol == 3 ? 0.25f : 0.5f, 0.5f);
            float4 box = r.bounds[symbol];
            float2 raw = float2(corner.x, 1 - corner.y);
            float2 place = box.xy - reach + raw * (box.zw + 2 * reach);
            corner = float2(place.x / (2 * middle.x), 1 - place.y);
            out.place = place - middle;
            out.pose = float4(c, s, turned);
            out.shadow = offset;
            out.symbol = symbol;
            return out;
        }
        """

    /// Edges, surroundings and light of any raised shape. Expects `ReliefUniforms` with the six
    /// vectors below and `ReliefVertex` with `pose`. Text uses it too; notes and text only differ
    /// in where thin strokes become round.
    static let reliefMaterial = """
        #ifdef NOTE_PATTERN
        \(WSSReliefPattern.shader)

        #ifdef NOTE_SURFACE
        // The brightness of the surface image as height, wherever the image is on the note.
        ReliefPattern imagePattern(float2 px, float2 py, float strength, float3 coordinates,
                                   SurfaceSettings settings, texture2d<float> image,
                                   sampler filtering) {
            float2 unit = float2(1 / coordinates.z, 1);
            float2 uv = noteImagePlace(coordinates, settings);
            float2 right = noteImagePlace(coordinates + float3(unit.x, 0, 0), settings) - uv;
            float2 down = noteImagePlace(coordinates + float3(0, unit.y, 0), settings) - uv;
            float2 dx = right * px.x + down * px.y, dy = right * py.x + down * py.y;
            // Image widths per note height. Slopes and details follow the drawn image size.
            float share = max(max(length(right), length(down)), 1e-4f);
            constexpr float detail = 0.05f;
            ReliefPattern out = {float2(0), 0, strength * calmPattern(detail / share, px, py), 0};
            if (abs(out.strength) <= 0.002f) { out.strength = 0; return out; }
            float2 size = float2(image.get_width(), image.get_height());
            float texels = max(min(length(right * size), length(down * size)), 1e-4f);
            float e = max(1.5f / texels, 0.7f * max(length(px), length(py)));
            float4 h;
            const float2 steps[4] = {right * e, -right * e, down * e, -down * e};
            for (int i = 0; i < 4; ++i) {
                float4 p = image.sample(filtering, mirroredPlace(uv + steps[i]), gradient2d(dx, dy));
                h[i] = dot(p.rgb, float3(0.2126, 0.7152, 0.0722));
            }
            out.height = dot(h, float4(0.25f));
            out.slope = float2(h.x - h.y, h.z - h.w) / (2 * e) * (0.045f / share);
            return out;
        }
        #endif
        #endif

        // Slope of the height over the distance from the contour (0) to the inner end (1).
        float roundSlope(float t) {
            float x = 1 - saturate(t);
            return x / sqrt(max(1 - x * x, 0.012f));
        }

        float edgeSlope(int profile, float depth, float width, float radius, float middle,
                        float pixel) {
            if (profile == 0) return roundSlope(depth / min(width, radius));
            if (profile == 1) {
                // An even slope with a soft change to the top.
                float w = min(width, radius * 1.02f);
                float soft = max(0.12f * w, 1.2f * pixel);
                return (1 - smoothstep(w - soft, w + soft, depth)) * 0.95f
                    * smoothstep(0.0f, 0.16f, middle);
            }
            // A raised border, then down to the lower face.
            float t = depth / min(width, radius * 0.72f);
            float down = t > 0.5f ? sin(saturate((t - 0.5f) * 2) * M_PI_F) * 1.5f : 0.0f;
            return roundSlope(t * 2.0f) - down;
        }

        float bell(float x, float w) { x /= w; return exp(-x * x); }

        // Artificial surroundings: bright towards the light, a dark horizon, light areas and
        // some light from the opposite side. Roughness widens all of it.
        float surroundings(float3 r, float2 light, float rough, float metallic) {
            float a = dot(r.xy, light);
            float b = r.x * -light.y + r.y * light.x;
            float s = 0.03f + 0.75f * rough;
            float sky = mix(0.10f, 0.74f, smoothstep(-0.42f - s, 0.48f + s, a));
            sky *= 1 - 0.78f * (1 - rough) * bell(a + 0.36f, 0.12f + s);
            float soft = 0.06f + 0.5f * rough;
            float3 key = normalize(float3(light * 0.78f, 0.62f));
            float main = smoothstep(0.90f - soft, 0.90f + soft * 0.6f, dot(r, key));
            float band = bell(a + 0.70f, 0.10f + s) * 0.75f;
            float side = (bell(b - 0.72f, 0.09f + s) + 0.6f * bell(b + 0.80f, 0.08f + s)) * 0.42f;
            return sky + main * mix(mix(9.0f, 3.4f, metallic), 0.75f, sqrt(rough))
                + (band + side) * (1 - 0.6f * rough);
        }

        float3 linearColor(float3 c) {
            return select(pow((c + 0.055f) / 1.055f, 2.4f), c / 12.92f, c <= 0.04045f);
        }
        float3 encodedColor(float3 c) {
            return select(1.055f * pow(c, 1 / 2.4f) - 0.055f, c * 12.92f, c <= 0.0031308f);
        }

        float3 litMaterial(float3 n, float2 place, float3 color, float hollow, float spread,
                           constant ReliefUniforms &r) {
            float metallic = r.material.x;
            float rough = 1 - r.material.y;
            rough *= rough;
            // Where the direction changes much within one pixel the reflection gets wider,
            // which keeps small notes calm.
            rough = sqrt(min(rough * rough + spread, 1.0f));
            float2 light = r.light.xy;
            float3 base = linearColor(color);
            // The view is not exactly vertical everywhere, so flat faces show a gradient.
            float3 view = normalize(float3(-place * 0.32f, 1));
            float facing = saturate(dot(n, view));
            float3 f0 = mix(float3(0.045f), base, metallic);
            float3 f = f0 + (max(float3(1 - rough), f0) - f0) * pow(1 - facing, 5.0f)
                * mix(0.8f, 0.22f, metallic);
            float mirrored = surroundings(reflect(-view, n), light, rough, metallic) * r.light.w;
            float direct = saturate(dot(n, normalize(float3(light * 0.62f, 0.78f))));
            float3 diffuse = base * (1 - metallic) * (0.24f + 0.86f * direct);
            float3 c = (diffuse + f * mirrored * mix(1.0f, 1.25f, metallic)) * r.light.z * hollow;
            // A soft shoulder lets strong reflections end in white instead of clipping.
            float bright = dot(c, float3(0.2126, 0.7152, 0.0722));
            c += max(bright - 0.75f, 0.0f) * float3(0.10, 0.16, 0.34);
            c = c * (1 + c * 0.10f) / (1 + c * 0.62f) * 1.32f;
            return encodedColor(saturate(c));
        }

        struct ReliefFace {
            float3 normal;   // on screen
            float hollow;    // 1 is not shaded by the shape itself
        };

        // Normal of the note at one place of its field. A stroke becomes round where its half
        // width, in edge widths, falls through `rounding` from the upper to the lower value.
        ReliefFace reliefFace(ReliefVertex in, float4 field, float covered, float pixel,
                              float2 rounding,
        #ifdef NOTE_EDGES
                              float known,  // exact half stroke width, or 0
        #endif
        #ifdef NOTE_PATTERN
                              ReliefPattern pattern,
        #endif
                              constant ReliefUniforms &r) {
            float distance = field.x, outline = r.edge.w;
            // Half width of the stroke here, from bulge and distance; exact for even strokes.
            float depth = max(-distance, 0.0f);
            float inward = length(field.zw);
            // Right at the contour the quotient is uncertain, there both parts add up.
            float radius = mix(inward + depth,
                               field.y * field.y / max(2 * depth, 1e-4f) + depth * 0.5f,
                               smoothstep(2e-3f, 1e-2f, depth));
            radius = max(max(radius, inward), 1e-3f) + outline;
        #ifdef NOTE_EDGES
            if (known > 0) radius = known + outline;
        #endif
            depth = max(outline - distance, 0.0f);
            int profile = int(r.edge.x);
            float width = r.edge.y;
            float slope = edgeSlope(profile, depth, width, radius, inward / radius, pixel);
            // A thicker outline keeps the center line of the stroke.
            float across = min(inward + max(distance, 0.0f), radius);
            float bulge = outline > 0 ? sqrt(max(radius * radius - across * across, 0.0f)) : field.y;
            float rod = (outline > 0 ? across : inward) / max(bulge, 0.11f * radius);
            float hollow = 1 - 0.8f * covered;
            if (profile == 0) {
                // Edges wider than half the stroke become its full bulge.
                slope = mix(slope, rod, smoothstep(0.75f, 1.15f, width / radius));
            } else {
                // Strokes too thin for the profile become round, which calms their light.
                float room = smoothstep(rounding.x, rounding.y, radius / width);
                slope = mix(rod, slope, room);
                if (profile == 2) {
                    float w = min(width, radius * 0.72f);
                    hollow *= mix(1.0f, 0.62f, smoothstep(0.75f, 1.0f, depth / w) * room);
                }
            }
            float2 g = -field.zw / max(inward, 1e-6f) * slope * r.edge.z;
        #ifdef NOTE_PATTERN
            // The pattern starts within the edge, so the edge keeps its shape.
            float inside = smoothstep(0.0f, min(max(width, 0.02f), radius * 0.6f), depth);
            if (profile == 2) {
                // The raised rim stays smooth.
                float w = min(width, radius * 0.72f);
                inside = mix(inside, smoothstep(0.92f * w, 1.25f * w, depth),
                             smoothstep(rounding.x, rounding.y, radius / width));
            }
            // Strokes narrower than one cell stay smooth.
            if (pattern.cell > 0) inside *= smoothstep(0.55f, 1.1f, 2 * radius / pattern.cell);
            float strength = pattern.strength * inside;
            g -= pattern.slope * strength;
            float deep = strength > 0 ? 0.45f * (1 - pattern.height) : 0.75f * pattern.height;
            hollow *= 1 - deep * saturate(abs(strength));
        #endif

            // Turned around the vertical axis, then on screen.
            float c = in.pose.x, s = in.pose.y, ct = in.pose.z, st = in.pose.w;
            float3 n = normalize(float3(g, 1));
            n.z *= ct < 0 ? -1 : 1;
            n = float3(n.x * ct + n.z * st, n.y, -n.x * st + n.z * ct);
            n.z = max(n.z, 0.02f);
            n = normalize(n);
            n.xy = float2(c * n.x - s * n.y, s * n.x + c * n.y);
            return {n, hollow};
        }
        """

    /// Draws a note from its fields.
    static let reliefShading = """
        // Notes keep a bevel or rim down to narrow strokes, so it runs evenly along stems.
        constant float2 noteRounding = float2(0.45f, 0.8f);
        #ifdef NOTE_EDGES
        #define NOTE_ROUNDING(known) noteRounding, known
        #else
        #define NOTE_ROUNDING(known) noteRounding
        #endif

        float4 shadeRelief(ReliefVertex in, float3 color, float opacity,
                           constant ReliefUniforms &r, ReliefTextures fields
        #ifdef NOTE_SURFACE
                           , float3 coordinates, SurfaceSettings settings,
                           texture2d<float> image,
                           sampler filtering
        #endif
        ) {
            float2 q = in.place;
            float2 px = dfdx(q), py = dfdy(q);
            float2 middle = float2(in.symbol == 3 ? 0.25f : 0.5f, 0.5f);
            float4 tile = r.tiles[in.symbol];
            float2 uv = (q + middle - tile.xy) / tile.zw;
            float2 dx = px / tile.zw, dy = py / tile.zw;
            bool separated = in.symbol == 3 && r.material.z > 0;
            float4 field = fields.sample(in.symbol, uv, dx, dy);
            float contour = field.x, covered = 0, other = 0;
            float4 otherField = 0;
            float otherCovered = 0;
            float outline = r.edge.w;
            float pixel = min(length(px), length(py));
        #ifdef NOTE_EDGES
            bool mixed = false;  // near the edge of the upper stroke at a crossing
        #endif
            if (separated) {
                float4 crossing = fields.crossing(uv, dx, dy);
                contour = crossing.x * 0.5f;
                covered = crossing.y;
                // Next to the edge of the upper stroke filtering would mix both strokes. Large
                // notes read each stroke from its own side and blend them over one pixel.
                float texel = 1.5f / 512.0f;
                float edge = crossing.z * 0.5f;
        #ifdef NOTE_EDGES
                mixed = abs(edge) < 0.7f * max(texel, pixel) + 0.5f * pixel;
        #endif
                if (pixel < texel && abs(edge) < 2 * texel) {
                    float2 step = texel / tile.zw;
                    float2 g = float2(
                        fields.crossing(uv + float2(step.x, 0), dx, dy).z
                            - fields.crossing(uv - float2(step.x, 0), dx, dy).z,
                        fields.crossing(uv + float2(0, step.y), dx, dy).z
                            - fields.crossing(uv - float2(0, step.y), dx, dy).z);
                    if (dot(g, g) > 1e-10f) {
                        g = normalize(g);
                        float moved = max(edge + texel, 0.0f);
                        float2 above = uv - g / tile.zw * moved;
                        float2 below = uv - g / tile.zw * min(edge - texel, 0.0f);
                        float4 upper = fields.sample(3, above, dx, dy);
                        // Back to this place on the same round stroke.
                        float2 center = upper.zw - g * moved;
                        upper.y = sqrt(max(upper.y * upper.y + dot(upper.zw, upper.zw)
                                               - dot(center, center), 0.0f));
                        upper.zw = center;
                        upper.x += moved;
                        float4 lower = fields.sample(3, below, dx, dy);
                        float upperCovered = fields.crossing(above, dx, dy).y;
                        float lowerCovered = fields.crossing(below, dx, dy).y;
                        // Only a shaded stroke really lies below.
                        if (lowerCovered > 0.15f) {
                            float share = smoothstep(-0.75f * pixel, 0.75f * pixel, edge);
                            bool over = share < 0.5f;
                            field = over ? upper : lower;
                            covered = over ? upperCovered : lowerCovered;
                            otherField = over ? lower : upper;
                            otherCovered = over ? lowerCovered : upperCovered;
                            other = over ? share : 1 - share;
                        }
                    }
                }
            }
            float soft = max((length(px) + length(py)) * 0.5f, 1e-5f) * 0.75f;
            float coverage = 1 - smoothstep(-soft, soft, contour - outline);

            float alpha = coverage;
            float masked = 1;
        #ifdef NOTE_SURFACE
            // The existing six modes, before the light. Masks also shape the shadow.
            float4 surface = shadeNote(color, 1.0f, coordinates, settings, image, filtering);
            if (settings.values.x >= 5) {
                alpha *= surface.a;
            } else {
                color = surface.rgb;
            }
        #endif
            float shadow = 0;
            if (r.shadow.w > 0) {
                float2 at = uv - in.shadow / tile.zw;
                float d = separated ? fields.crossing(at, dx, dy).x * 0.5f
                                    : fields.sample(in.symbol, at, dx, dy).x;
                float w = max(r.shadow.z, soft);
        #ifdef NOTE_SURFACE
                if (settings.values.x >= 5) {
                    float3 shifted = coordinates;
                    shifted.xy -= in.shadow / (2 * middle);
                    masked = shadeNote(color, 1.0f, shifted, settings, image, filtering).a;
                }
        #endif
                shadow = (1 - smoothstep(-w, w, d - outline)) * r.shadow.w * masked;
            }
            // Pixels next to the note take part in the differences between pixels below. Only
            // blocks of two by two without any part of it may end here.
            bool empty = alpha <= 0 && shadow <= 0;
            if (quad_all(empty)) return float4(0);
        #ifdef NOTE_EDGES
            // The clef with joined strokes has its distance and stroke width without the small
            // unevenness of the field, which bevels and rims would show as waves and dots.
            bool joined = in.symbol == 3 && !separated;
            float known = 0;
            if (joined) {
                float2 exact = fields.crossing(uv, dx, dy).xy * 0.5f;
                field.x = exact.x;
                known = exact.y;
            }
        #endif

        #ifdef NOTE_PATTERN
            ReliefPattern pattern;
        #ifdef NOTE_PICTURE
            pattern = picturePattern(q, px, py, r.pattern, r.patternAxis, fields.tile);
        #else
        #ifdef NOTE_SURFACE
            if (r.pattern.x > 4.5f) {
                pattern = imagePattern(px, py, r.pattern.z, coordinates, settings, image,
                                       filtering);
            } else
        #endif
            {
                pattern = reliefPattern(q, px, py, r.pattern, r.patternAxis, fields.tile);
            }
        #endif
            ReliefFace face = reliefFace(in, field, covered, pixel,
                                         NOTE_ROUNDING(known), pattern, r);
        #else
            ReliefFace face = reliefFace(in, field, covered, pixel,
                                         NOTE_ROUNDING(known), r);
        #endif
            float c = in.pose.x, s = in.pose.y;
            float2 place = float2(q.x * in.pose.z, q.y);
            place = float2(c * place.x - s * place.y, s * place.x + c * place.y);
            float3 nx = dfdx(face.normal), ny = dfdy(face.normal);
            if (empty) return float4(0);
            float spread = min(0.35f * (dot(nx, nx) + dot(ny, ny)), 0.30f);
        #ifdef NOTE_EDGES
            float3 lit;
            // On a bevel or rim differences between pixels, which only exist in blocks of two,
            // turn slanted edges into dashes. Four looks within the pixel give a steady light
            // and its spread. Beyond the edge the face is even and needs no more than one.
            float edgeEnd = r.edge.y * 1.12f + 2 * pixel;
            if (!mixed && alpha > 0 && outline - field.x < edgeEnd) {
                constexpr float2 grid[4] = {{-0.125f, -0.375f}, {0.375f, -0.125f},
                                            {0.125f, 0.375f}, {-0.375f, 0.125f}};
                ReliefFace faces[4];
                float3 mean = 0;
                for (int i = 0; i < 4; i++) {
                    float2 moved = px * grid[i].x + py * grid[i].y;
                    float4 seen = fields.sample(in.symbol, uv + moved / tile.zw, dx * 0.5f,
                                                dy * 0.5f);
                    if (joined) {
                        float2 exact = fields.crossing(uv + moved / tile.zw, dx * 0.5f,
                                                       dy * 0.5f).xy * 0.5f;
                        seen.x = exact.x;
                        known = exact.y;
                    }
        #ifdef NOTE_PATTERN
                    faces[i] = reliefFace(in, seen, covered, pixel,
                                          NOTE_ROUNDING(known), pattern, r);
        #else
                    faces[i] = reliefFace(in, seen, covered, pixel,
                                          NOTE_ROUNDING(known), r);
        #endif
                    mean += faces[i].normal * 0.25f;
                }
                spread = 0;
                for (int i = 0; i < 4; i++) {
                    float3 d = faces[i].normal - mean;
                    spread += dot(d, d) * 0.28f;
                }
                spread = min(spread, 0.30f);
                lit = 0;
                for (int i = 0; i < 4; i++) {
                    lit += litMaterial(faces[i].normal, place, color, faces[i].hollow, spread, r)
                        * 0.25f;
                }
            } else {
                lit = litMaterial(face.normal, place, color, face.hollow, spread, r);
            }
        #else
            float3 lit = litMaterial(face.normal, place, color, face.hollow, spread, r);
        #endif
            if (other > 0.01f) {
        #ifdef NOTE_PATTERN
                face = reliefFace(in, otherField, otherCovered, pixel,
                                  NOTE_ROUNDING(0), pattern, r);
        #else
                face = reliefFace(in, otherField, otherCovered, pixel,
                                  NOTE_ROUNDING(0), r);
        #endif
                lit = mix(lit, litMaterial(face.normal, place, color, face.hollow, spread, r),
                          other);
            }
            alpha *= opacity;
            return float4(lit * alpha, alpha + shadow * opacity * (1 - alpha));
        }
        """
}

extension WSSMusicNotesRelief.Profile {
    var shaderIndex: Float {
        switch self {
        case .round: 0
        case .bevel: 1
        case .rim: 2
        }
    }
}
