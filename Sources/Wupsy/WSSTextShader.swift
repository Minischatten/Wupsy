/// The frame around the shared surface code: where text stands and in which order its parts
/// are drawn. Edges, light, patterns and image modes are the code of raised notes. Places are
/// in font sizes, Y points down.
enum WSSTextShader {
    static func source(textured: Bool, patterned: Bool, pictured: Bool) -> String {
        (textured ? "#define NOTE_SURFACE 1\n" : "")
            + (patterned ? "#define NOTE_PATTERN 1\n" : "")
            + (pictured ? "#define NOTE_PICTURE 1\n" : "") + text
    }

    private static let text = """
        #include <metal_stdlib>
        using namespace metal;

        \(WSSMusicNotesRenderer.surfaceShader)

        \(WSSColorGradient.shader)

        struct ReliefUniforms {
            float4 edge, light, material, shadow, pattern, patternAxis;
            float4 color;     // color, opacity
            float4 canvas;    // size, crop
            float4 window;    // scale and offset of the drawn part of the output
            float4 frame;     // middle and size of the whole text
            float4 areas;     // 1 for the whole text: pattern, image, light; 1 for flat text
            float4 line;      // start, step and number of the places along a path
            float4 region;    // movement rectangle: origin, size
            float4 fade;      // width of its soft border, canvas units per pixel, 1 for a
                              // gradient over the whole text
            ColorGradient gradient;
            SurfaceSettings image;
        };
        struct TextPart {
            float4 place;     // middle on the canvas, font size, angle
            float4 pose;      // turn around the vertical axis, opacity, 1 for bent
            float4 offset;    // origin of the field and turning point within the text
            float4 box;       // contour in the field: origin, size
            float4 tile;      // texture in the field: origin, size
            float4 depth;     // in a group: start, extent
        };
        struct ReliefVertex { float2 place; float4 pose; };
        struct TextVertex {
            float4 position [[position]];
            float2 text;
            float2 direction;
            float2 canvas;
            float visible;
            float2 turned [[flat]];
            float opacity [[flat]];
            float4 offset [[flat]];
            float4 box [[flat]];
            float4 tile [[flat]];
            float2 depth [[flat]];
        };

        vertex TextVertex textVertex(uint v [[vertex_id]], uint i [[instance_id]],
                                     constant ReliefUniforms &r [[buffer(5)]],
                                     device const TextPart *parts [[buffer(1)]],
                                     device const float4 *line [[buffer(2)]],
                                     constant float &strips [[buffer(3)]],
                                     device const float *visible [[buffer(4)]]) {
            TextPart part = parts[i];
            float size = part.place.z;
            float2 raw = float2(float(v >> 1) / strips, float(v & 1));
            float2 reach = r.edge.w + min(2.0f * r.fade.y / size, 0.05f);
            if (r.shadow.w > 0) {
                float far = length(r.shadow.xy);
                reach += r.shadow.z + far;
                reach.x += far / max(abs(part.pose.x), 0.08f) - far;
            }
            float2 p = part.offset.xy + part.box.xy - reach + raw * (part.box.zw + 2 * reach);
            TextVertex out;
            float2 place;
            out.visible = 1;
            if (part.pose.w > 0) {
                // The line follows a table of place, angle and size.
                float t = (p.x - r.line.x) / r.line.y;
                float n = clamp(floor(t), 0.0f, r.line.z - 2);
                float share = saturate(t - n);
                float4 m = mix(line[uint(n)], line[uint(n) + 1], share);
                float2 direction = float2(cos(m.z), sin(m.z));
                place = m.xy + direction * ((t - n - share) * r.line.y * m.w)
                    + float2(-direction.y, direction.x) * (p.y * m.w);
                out.direction = direction;
                out.visible = mix(visible[uint(n)], visible[uint(n) + 1], share);
            } else {
                float2 o = (p - part.offset.zw) * size;
                o.x *= part.pose.x;
                float c = cos(part.place.w), s = sin(part.place.w);
                place = part.place.xy + float2(c * o.x - s * o.y, s * o.x + c * o.y);
                out.direction = float2(c, s);
            }
            float2 clip = float2(place.x / r.canvas.x * 2 - 1, 1 - place.y / r.canvas.y * 2)
                / r.canvas.zw;
            out.position = float4(clip * r.window.xy + r.window.zw, 0, 1);
            out.text = p;
            out.canvas = place;
            out.turned = part.pose.xy;
            out.opacity = part.pose.z;
            out.offset = part.offset;
            out.box = part.box;
            out.tile = part.tile;
            out.depth = part.depth.xy;
            return out;
        }

        \(WSSMusicNotesRenderer.reliefMaterial)

        constant float2 textRounding = float2(1.0f, 1.9f);

        struct TextLook {
            float4 color;     // premultiplied, without the opacity of the layer
            float contour;    // distance to the contour
            float shadow;
        };

        constant int bothParts = 0, shadowPart = 1, facePart = 2;

        TextLook textLook(TextVertex in, int part, constant ReliefUniforms &r,
                          texture2d<float> fields, texture2d<float> tile,
                          texture2d<float> image, sampler filtering) {
            constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear,
                                mip_filter::linear);
            float2 q = in.text - in.offset.xy;
            float2 px = dfdx(q), py = dfdy(q);
            float2 dx = px / in.tile.zw, dy = py / in.tile.zw;
            // Outside of the texture the distance keeps growing.
            float2 end = in.tile.xy + in.tile.zw;
            float4 field = fields.sample(s, (q - in.tile.xy) / in.tile.zw, gradient2d(dx, dy))
                * 0.5f;
            field.x += length(max(max(in.tile.xy - q, q - end), 0.0f));
            float outline = r.edge.w;
            float pixel = min(length(px), length(py));
            float soft = max((length(px) + length(py)) * 0.5f, 1e-5f) * 0.75f;
            float coverage = 1 - smoothstep(-soft, soft, field.x - outline);
            float2 direction = normalize(in.direction);
            float3 color = r.color.rgb;
            float visible = in.visible;
            if (r.fade.x > 0) {
                float2 edge = in.canvas - r.region.xy;
                edge = min(edge, r.region.zw - edge);
                visible *= smoothstep(0.0f, r.fade.x, min(edge.x, edge.y));
            }
            TextLook out = {float4(0), field.x, 0};

            float2 middle = in.box.xy + in.box.zw * 0.5f;
            float2 inText = in.text - r.frame.xy;
            color = r.fade.z > 0 ? gradientColor(color, inText, r.frame.zw, r.gradient)
                                 : gradientColor(color, q - middle, in.box.zw, r.gradient);
            float alpha = coverage;
        #ifdef NOTE_SURFACE
            // A square of one font size around each character, or the frame of the whole text.
            bool whole = r.areas.y > 0;
            float2 at = whole ? inText : q - middle;
            float aspect = whole ? max(r.frame.z / r.frame.w, 0.02f) : 1.0f;
            float height = whole ? r.frame.w : 1.0f;
            float3 coordinates = float3(0.5f + at / (height * float2(aspect, 1)), aspect);
            float4 surface = shadeNote(color, 1.0f, coordinates, r.image, image, filtering);
            if (r.image.values.x >= 5) alpha *= surface.a; else color = surface.rgb;
        #endif
            alpha *= visible;
            if (part != facePart && r.shadow.w > 0) {
                float2 away = float2(direction.x * r.shadow.x + direction.y * r.shadow.y,
                                     -direction.y * r.shadow.x + direction.x * r.shadow.y);
                away.x /= abs(in.turned.x) < 0.08f ? (in.turned.x < 0 ? -0.08f : 0.08f)
                    : in.turned.x;
                float2 from = q - away;
                float d = fields.sample(s, (from - in.tile.xy) / in.tile.zw,
                                        gradient2d(dx, dy)).x * 0.5f
                    + length(max(max(in.tile.xy - from, from - end), 0.0f));
                float w = max(r.shadow.z, soft);
                float masked = visible;
        #ifdef NOTE_SURFACE
                if (r.image.values.x >= 5) {
                    float3 shifted = coordinates;
                    shifted.xy -= away / (height * float2(aspect, 1));
                    masked *= shadeNote(color, 1.0f, shifted, r.image, image, filtering).a;
                }
        #endif
                out.shadow = (1 - smoothstep(-w, w, d - outline)) * r.shadow.w * masked;
            }
            // Pixels next to the text take part in the differences between pixels below. Only
            // blocks of two by two without any part of it may end here.
            bool empty = alpha <= 0 && out.shadow <= 0;
            if (part == shadowPart || quad_all(empty)) return out;
            if (r.areas.w > 0) {
                out.color = float4(color * alpha, alpha);
                return out;
            }

        #ifdef NOTE_PATTERN
            float2 patternPlace = r.areas.x > 0 ? inText : q - middle;
            ReliefPattern pattern;
        #ifdef NOTE_PICTURE
            pattern = picturePattern(patternPlace, px, py, r.pattern, r.patternAxis, tile);
        #else
        #ifdef NOTE_SURFACE
            if (r.pattern.x > 4.5f) {
                pattern = imagePattern(px / height, py / height, r.pattern.z, coordinates,
                                       r.image, image, filtering);
            } else
        #endif
            {
                pattern = reliefPattern(patternPlace, px, py, r.pattern, r.patternAxis, tile);
            }
        #endif
        #endif
            // The light of notes changes over one note height. Wider shapes are fitted to it.
            float2 lit = r.areas.z > 0 ? inText / max(1.0f, max(r.frame.z, r.frame.w))
                                       : (q - middle) / max(1.0f, max(in.box.z, in.box.w));
            lit.x *= in.turned.x;
            lit = float2(direction.x * lit.x - direction.y * lit.y,
                         direction.y * lit.x + direction.x * lit.y);
            // A bevel or rim of few pixels has flanks narrower than a pixel. One look at the
            // middle of each pixel would turn slanted ones into dots. Their spread comes from
            // the looks as well, differences between pixels only exist in blocks of two.
            int looks = r.edge.x > 0.5f && r.edge.y < 10 * pixel ? 4 : 1;
            ReliefFace faces[4];
            for (int i = 0; i < looks; i++) {
                float2 moved = 0;
                float4 seen = field;
                if (looks > 1) {
                    constexpr float2 grid[4] = {{-0.125f, -0.375f}, {0.375f, -0.125f},
                                                {0.125f, 0.375f}, {-0.375f, 0.125f}};
                    moved = px * grid[i].x + py * grid[i].y;
                    seen = fields.sample(s, (q + moved - in.tile.xy) / in.tile.zw,
                                         gradient2d(dx * 0.5f, dy * 0.5f)) * 0.5f;
                }
                ReliefVertex shape = {q + moved - middle, float4(direction, in.turned)};
        #ifdef NOTE_PATTERN
                faces[i] = reliefFace(shape, seen, 0, pixel, textRounding, pattern, r);
        #else
                faces[i] = reliefFace(shape, seen, 0, pixel, textRounding, r);
        #endif
            }
            float spread;
            if (looks > 1) {
                float3 mean = (faces[0].normal + faces[1].normal + faces[2].normal
                               + faces[3].normal) * 0.25f;
                spread = 0;
                for (int i = 0; i < looks; i++) {
                    float3 d = faces[i].normal - mean;
                    spread += dot(d, d) * 0.28f;
                }
            } else {
                float3 nx = dfdx(faces[0].normal), ny = dfdy(faces[0].normal);
                spread = 0.35f * (dot(nx, nx) + dot(ny, ny));
            }
            if (empty) return out;
            float3 light = 0;
            for (int i = 0; i < looks; i++) {
                light += litMaterial(faces[i].normal, lit, color, faces[i].hollow,
                                     min(spread, 0.30f), r);
            }
            out.color = float4(light / looks * alpha, alpha);
            return out;
        }

        #define TEXT_INPUT TextVertex in [[stage_in]], constant ReliefUniforms &r [[buffer(5)]], \\
            texture2d<float> fields [[texture(0)]], texture2d<float> tile [[texture(1)]], \\
            texture2d<float> image [[texture(2)]], sampler filtering [[sampler(0)]]

        // Each character with its shadow, like notes.
        fragment float4 textBoth(TEXT_INPUT) {
            TextLook a = textLook(in, bothParts, r, fields, tile, image, filtering);
            float opacity = r.color.a * in.opacity;
            float4 c = a.color * opacity;
            return c + float4(0, 0, 0, a.shadow * opacity * (1 - c.a));
        }
        fragment float4 textShadow(TEXT_INPUT) {
            TextLook a = textLook(in, shadowPart, r, fields, tile, image, filtering);
            return float4(0, 0, 0, a.shadow * r.color.a * in.opacity);
        }
        fragment float4 textFace(TEXT_INPUT) {
            return textLook(in, facePart, r, fields, tile, image, filtering).color
                * (r.color.a * in.opacity);
        }

        // As a group: the strongest shadow, the face nearest to its contour, one opacity.
        struct TextGroup {
            float4 color [[color(0)]];
            float shadow [[color(1)]];
            float depth [[depth(any)]];
        };
        fragment TextGroup textGroupShadow(TEXT_INPUT) {
            float shadow = textLook(in, shadowPart, r, fields, tile, image, filtering).shadow;
            return {float4(0), shadow * in.opacity, 1};
        }
        fragment TextGroup textGroupFace(TEXT_INPUT) {
            TextLook a = textLook(in, facePart, r, fields, tile, image, filtering);
            if (a.color.a <= 0) discard_fragment();
            return {a.color * in.opacity, 0, in.depth.x + in.depth.y * saturate(0.5f + a.contour)};
        }

        vertex float4 textGroupVertex(uint v [[vertex_id]], constant float4 &window [[buffer(0)]]) {
            return float4(window.xy + float2(v & 1, v >> 1) * window.zw, 0, 1);
        }
        fragment float4 textGroupColor(float4 position [[position]],
                                       constant float &opacity [[buffer(0)]],
                                       constant uint2 &origin [[buffer(1)]],
                                       texture2d<float, access::read> color [[texture(0)]],
                                       texture2d<float, access::read> shadow [[texture(1)]]) {
            uint2 place = uint2(position.xy) - origin;
            float4 c = color.read(place) * opacity;
            return c + float4(0, 0, 0, shadow.read(place).r * opacity * (1 - c.a));
        }
        """
}
