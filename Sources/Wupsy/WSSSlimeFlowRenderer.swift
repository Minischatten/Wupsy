import Metal
import simd

/// Draws the surface flow segments of one layer together in local tiles.
/// Coverage is the union of all capsules, evaluated once per pixel, so overlaps
/// within a segment and between segments never add opacity or reflection.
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
    private let severalPipeline: MTLRenderPipelineState

    /// Draws only the part of the surface behind or in front of a depth target.
    struct Depth {
        struct Route {
            var depth: WSSMusicNotesDepth.Uniforms
            /// X is the geometric path length in scene pixels.
            var scale: SIMD4<Float>
        }

        /// Per frame and capsule: path progress 0…1 at both ends.
        var progress: [[SIMD4<Float>]]
        var route: Route
    }

    init(device: MTLDevice, depth: Bool = false, refraction: Bool = false) throws {
        self.device = device
        var options: MTLCompileOptions?
        if depth || refraction {
            let variant = MTLCompileOptions()
            var macros: [String: NSNumber] = [:]
            if depth { macros["SLIME_DEPTH"] = NSNumber(value: 1) }
            if refraction { macros["SLIME_REFRACT"] = NSNumber(value: 1) }
            variant.preprocessorMacros = macros
            options = variant
        }
        let library = try device.makeLibrary(source: Self.shader, options: options)
        // One segment keeps its own function, so that it renders exactly as a lone
        // segment always has.
        func state(_ fragment: String) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "slimeFlowVertex")
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            let attachment = descriptor.colorAttachments[0]!
            attachment.pixelFormat = .bgra8Unorm
            // Refraction composes the result itself, from the target it reads.
            attachment.isBlendingEnabled = !refraction
            attachment.sourceRGBBlendFactor = .one
            attachment.sourceAlphaBlendFactor = .one
            attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
            attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        pipeline = try state("slimeFlowFragment")
        severalPipeline = try state("slimeFlowSeveralFragment")
    }

    /// `pixelSize` is the length of one output pixel in scene pixels.
    func encode(
        _ frame: WSSSlimeFlow.Frame, look: Look, canvas: SIMD2<Float>,
        crop: SIMD2<Float> = SIMD2(repeating: 1), pixelSize: Float = 1,
        tileSize: Float = WSSSlimeFlow.tileSize, encoder: MTLRenderCommandEncoder
    ) {
        encode(
            [frame], look: look, canvas: canvas, crop: crop, pixelSize: pixelSize,
            tileSize: tileSize, encoder: encoder)
    }

    func encode(
        _ frames: [WSSSlimeFlow.Frame], look: Look, canvas: SIMD2<Float>, blend: Float = 7,
        crop: SIMD2<Float> = SIMD2(repeating: 1), pixelSize: Float = 1,
        tileSize: Float = WSSSlimeFlow.tileSize, depth: Depth? = nil,
        encoder: MTLRenderCommandEncoder
    ) {
        let shown = frames.indices.filter {
            frames[$0].visibility > 0 && !frames[$0].capsules.isEmpty
        }
        let visible = shown.map { frames[$0] }
        // The shader holds this many bodies per pixel, one for each segment.
        assert(visible.count <= WSSSlimeFlow.maximumEvents, "too many flow segments")
        guard look.opacity > 0, let first = visible.first else { return }
        // One segment fades as a whole. Several carry their visibility per capsule.
        let single = visible.count == 1
        let pieces =
            single
            ? first.capsules
            : visible.enumerated().flatMap { index, frame in
                frame.capsules.map {
                    var capsule = $0
                    capsule.fade = SIMD4(
                        frame.visibility, Float(index), capsule.fade.z, capsule.fade.w)
                    return capsule
                }
            }
        let margin = max(2, 1.5 * pixelSize)
        // Merging looks further, to round contours that are about to meet.
        let reach = single ? margin : margin + 2 * max(2, blend)
        let bins = WSSSlimeFlow.tiles(pieces, margin: reach, size: tileSize)
        guard !bins.tiles.isEmpty else { return }
        // One allocation per segment and frame holds all three lists.
        func aligned(_ length: Int) -> Int { (length + 255) & ~255 }
        let capsuleLength = pieces.count * MemoryLayout<WSSSlimeFlow.Capsule>.stride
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
        copy(pieces, to: 0)
        copy(bins.indices, to: indexOffset)
        copy(bins.tiles, to: tileOffset)
        let projection = [
            SIMD4(canvas.x, canvas.y, tileSize, margin), SIMD4(crop.x, crop.y, 0, 0),
        ]
        let parameters = [
            SIMD4(look.color.red, look.color.green, look.color.blue, look.density),
            SIMD4(single ? first.visibility : 1, look.gloss, look.opacity, max(2, blend)),
            SIMD4(look.reflection.red, look.reflection.green, look.reflection.blue, margin),
        ]
        encoder.setRenderPipelineState(single ? pipeline : severalPipeline)
        encoder.setVertexBuffer(lists, offset: tileOffset, index: 0)
        projection.withUnsafeBytes {
            encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 1)
        }
        encoder.setFragmentBuffer(lists, offset: 0, index: 0)
        encoder.setFragmentBuffer(lists, offset: indexOffset, index: 1)
        parameters.withUnsafeBytes {
            encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 2)
        }
        if let depth {
            let progress = shown.flatMap { depth.progress[$0] }
            guard progress.count == pieces.count,
                let buffer = device.makeBuffer(
                    bytes: progress, length: progress.count * MemoryLayout<SIMD4<Float>>.stride)
            else { return }
            encoder.setFragmentBuffer(buffer, offset: 0, index: 3)
            var route = depth.route
            encoder.setFragmentBytes(&route, length: MemoryLayout<Depth.Route>.stride, index: 4)
        }
        encoder.drawPrimitives(
            type: .triangleStrip, vertexStart: 0, vertexCount: 4,
            instanceCount: bins.tiles.count)
    }

    /// One capsule as a lit surface, shared with the puddle that takes a drop.
    static let pieceSource = """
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
        """

    private static let shader = """
        #include <metal_stdlib>
        using namespace metal;

        \(WSSSlimePrototypeRenderer.materialSource)

        struct Tile { float2 origin; uint first; uint count; };
        struct Capsule { float4 a; float4 b; float4 fade; };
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

        \(pieceSource)

        #ifdef SLIME_DEPTH
        // The fields of the Music Notes depth uniforms: change points, the sides
        // as bits, and in section.z the side drawn now (2 in front, 1 behind).
        struct DepthRoute { float4 first; float4 second; uint4 section; float4 scale; };

        float depthFront(constant DepthRoute &route, float progress, float soft) {
            float amount = float(route.section.y & 1);
            for (uint j = 0; j < route.section.x; ++j) {
                float change = j < 4 ? route.first[j] : route.second[j - 4];
                float side = float((route.section.y >> (j + 1)) & 1);
                amount = mix(amount, side, smoothstep(-soft, soft, progress - change));
            }
            return amount;
        }

        // Splits the shaded surface of one pixel between the two draws, so that
        // together, without anything between them, they equal one draw.
        float4 depthSplit(
            float4 color, float2 p, uint first, uint count, constant Capsule *capsules,
            constant uint *indices, constant float4 *progress, constant DepthRoute &route
        ) {
            float aa = max(length(dfdx(p)) + length(dfdy(p)), 0.001) * 0.5;
            float soft = aa / route.scale.x;
            // The piece the pixel lies deepest in decides along its own stretch
            // of path, which cuts a continuous body straight across.
            float nearest = INFINITY;
            float own = 0;
            float radius = 0;
            for (uint i = 0; i < count; ++i) {
                uint index = indices[first + i];
                Capsule c = capsules[index];
                float distance = flowPiece(p, c).distance;
                if (distance < nearest) {
                    float2 axis = c.b.xy - c.a.xy;
                    float t = clamp(
                        dot(p - c.a.xy, axis) / max(dot(axis, axis), 0.00001f), 0.0, 1.0);
                    nearest = distance;
                    own = mix(progress[index].x, progress[index].y, t);
                    radius = mix(c.a.z, c.b.z, t);
                }
            }
            float front = depthFront(route, own, soft);
            // Where another stretch of path covers the pixel too, as at a
            // crossing, the front one wins.
            float strand = (2.5 * radius + 6) / route.scale.x;
            for (uint i = 0; i < count; ++i) {
                uint index = indices[first + i];
                Capsule c = capsules[index];
                float distance = flowPiece(p, c).distance;
                if (distance >= aa) continue;
                float2 axis = c.b.xy - c.a.xy;
                float t = clamp(
                    dot(p - c.a.xy, axis) / max(dot(axis, axis), 0.00001f), 0.0, 1.0);
                float other = mix(progress[index].x, progress[index].y, t);
                if (abs(other - own) <= strand) continue;
                float covers = 1 - smoothstep(-aa, aa, distance);
                front = max(front, depthFront(route, other, soft) * covers);
            }
            if (route.section.z == 2) return color * front;
            return color * ((1 - front) / max(0.0001f, 1 - color.a * front));
        }
        #endif

        fragment float4 slimeFlowFragment(
            Raster in [[stage_in]], constant Capsule *capsules [[buffer(0)]],
            constant uint *indices [[buffer(1)]], constant float4 *params [[buffer(2)]]
        #ifdef SLIME_DEPTH
            , constant float4 *progress [[buffer(3)]], constant DepthRoute &route [[buffer(4)]]
        #endif
            SLIME_REFRACT_ARGUMENTS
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
            if (nearest >= aa) return SLIME_NOTHING;
            // Shade the tallest surfaces and blend them, so that joints, tight
            // turns and crossings have no creases.
            float2 slope = float2(0);
            float radius = 0;
            float total = 0;
            float2 across = float2(0);
            float squared = 0;
            float directed = 0;
            float nominal = 0;
            for (uint i = 0; i < in.count; ++i) {
                Hit hit = flowPiece(p, capsules[indices[in.first + i]]);
                if (hit.distance < margin) {
                    float weight = exp((hit.height - highest) / 1.5f)
                        * (1 - smoothstep(0.0f, margin, hit.distance));
                    nominal += hit.radius * capsules[indices[in.first + i]].fade.z * weight;
                    slope += hit.slope * weight;
                    radius += hit.radius * weight;
                    across += hit.across * weight;
                    squared += dot(hit.across, hit.across) * weight;
                    directed += hit.directed * weight;
                    total += weight;
                }
            }
            if (total <= 0) return SLIME_NOTHING;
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
            float thickness = smoothstep(0.0, 9.0, nominal / total);
            float4 result = shadeMaterial(
                surface, params[0], coverage, thickness, params[1].y * reflectivity, params[2].rgb)
                * params[1].z;
        #ifdef SLIME_DEPTH
            result = depthSplit(
                result, p, in.first, in.count, capsules, indices, progress, route);
        #endif
            return SLIME_REFRACTED(
                result, surface.distance, surface.radius, surface.slope, coverage);
        }

        // Several segments of one layer as one merged surface. Each is first shaded
        // like a lone one; the union of their contours rounds concave corners, and
        // where they overlap they read as one body. Their events stay independent.

        // Unit direction away from a piece at p.
        float2 flowOutward(float2 p, Capsule c) {
            float2 axis = c.b.xy - c.a.xy;
            float t = clamp(dot(p - c.a.xy, axis) / max(dot(axis, axis), 0.00001f), 0.0, 1.0);
            float2 delta = p - mix(c.a.xy, c.b.xy, t);
            return delta * rsqrt(max(dot(delta, delta), 0.00001f));
        }

        // What the pieces of one segment are at one pixel.
        struct Segment {
            // Behind its last piece in the list of the tile.
            uint end;
            float fade;
            // The distance to the nearest piece, at most the reach.
            float nearest;
            // The distance and the height of the pieces within the margin.
            float inner;
            float height;
            // The merge width of the piece nearest to the pixel.
            float merge;
        };

        Segment flowSegment(
            float2 p, uint first, uint start, uint total, float reach, float margin,
            constant Capsule *capsules, constant uint *indices
        ) {
            float id = capsules[indices[first + start]].fade.y;
            Segment segment = { start, 0, reach, margin, 0, 1 };
            for (; segment.end < total; ++segment.end) {
                Capsule capsule = capsules[indices[first + segment.end]];
                if (capsule.fade.y != id) break;
                segment.fade = capsule.fade.x;
                Hit hit = flowPiece(p, capsule);
                if (hit.distance < segment.nearest) segment.merge = capsule.fade.w;
                segment.nearest = min(segment.nearest, hit.distance);
                if (hit.distance < margin) {
                    segment.inner = min(segment.inner, hit.distance);
                    segment.height = max(segment.height, hit.height);
                }
            }
            return segment;
        }

        // Behind the last piece of the segment that begins at start.
        uint flowSegmentEnd(
            uint first, uint start, uint total, constant Capsule *capsules,
            constant uint *indices
        ) {
            float id = capsules[indices[first + start]].fade.y;
            uint end = start + 1;
            while (end < total && capsules[indices[first + end]].fade.y == id) ++end;
            return end;
        }

        // The surface of one segment at a pixel within its margin.
        struct Body {
            float2 slope;
            // The slope without the rounding of an end.
            float2 across;
            float radius;
            float reflectivity;
            float depth;
            float fade;
            float nominal;
            float merge;
        };

        // False where no piece has any weight, which can only happen at the very
        // edge of the margin.
        bool flowBody(
            float2 p, uint first, uint start, Segment segment, float margin,
            constant Capsule *capsules, constant uint *indices, thread Body &body
        ) {
            body = {};
            float2 across = float2(0);
            float squared = 0;
            float directed = 0;
            float weights = 0;
            for (uint i = start; i < segment.end; ++i) {
                Hit hit = flowPiece(p, capsules[indices[first + i]]);
                if (hit.distance < margin) {
                    float weight = exp((hit.height - segment.height) / 1.5f)
                        * (1 - smoothstep(0.0f, margin, hit.distance));
                    body.nominal += hit.radius * capsules[indices[first + i]].fade.z * weight;
                    body.slope += hit.slope * weight;
                    body.radius += hit.radius * weight;
                    across += hit.across * weight;
                    squared += dot(hit.across, hit.across) * weight;
                    directed += hit.directed * weight;
                    weights += weight;
                }
            }
            if (weights <= 0) return false;
            body.slope /= weights;
            body.radius /= weights;
            body.nominal /= weights;
            body.merge = segment.merge;
            float2 mean = across / max(directed, 0.00001f);
            float disagreement = max(0.0f, squared / max(directed, 0.00001f) - dot(mean, mean));
            body.reflectivity = 1 - smoothstep(0.035f, 0.2f, disagreement);
            body.across = directed > 0 ? mean : body.slope;
            body.depth = max(0.0f, -segment.inner);
            body.fade = segment.fade;
            return true;
        }

        // The body mask below has one bit for every segment of a layer.
        static_assert(\(WSSSlimeFlow.maximumEvents) <= 32, "more segments than mask bits");

        fragment float4 slimeFlowSeveralFragment(
            Raster in [[stage_in]], constant Capsule *capsules [[buffer(0)]],
            constant uint *indices [[buffer(1)]], constant float4 *params [[buffer(2)]]
        #ifdef SLIME_DEPTH
            , constant float4 *progress [[buffer(3)]], constant DepthRoute &route [[buffer(4)]]
        #endif
            SLIME_REFRACT_ARGUMENTS
        ) {
            float2 p = in.p;
            float margin = params[2].w;
            // Contours round into each other over this distance.
            float fillet = params[1].w;
            // The contour rounds over twice that, only where contours meet at an angle.
            float round = 2 * fillet;
            float reach = margin + round;
            float aa = max(length(dfdx(p)) + length(dfdy(p)), 0.001) * 0.5;

            // The union of the contours, filled in where two meet at an angle.
            float distance = reach;
            float2 outward = float2(0);
            float distanceFade = 0;
            float covered = 0;
            float separate = reach;
            float inside = 0;
            float distanceMerge = 1;

            // A list of all bodies would take graphics memory for every thread. The
            // first two are kept; further ones are only noted here, with the two
            // largest depths, and made again in the second pass.
            Body kept0 = {};
            Body kept1 = {};
            uint at0 = ~0u;
            uint at1 = ~0u;
            // One bit for every segment that is a body, by its place in the tile.
            uint mask = 0;
            // The largest and the next depth of a body, each times its visibility.
            float deepest = 0;
            float second = 0;
            uint count = 0;
            uint ordinal = 0;
            Segment segment = {};
            for (uint start = 0; start < in.count; start = segment.end, ++ordinal) {
                segment = flowSegment(
                    p, in.first, start, in.count, reach, margin, capsules, indices);
                float fade = segment.fade;
                float nearest = segment.nearest;
                float2 away = float2(0);
                float inner = segment.inner;
                float merge = segment.merge;
                if (nearest >= reach || fade <= 0) continue;
                // The contour direction, averaged so that it turns without steps
                // from one piece to the next.
                for (uint i = start; i < segment.end; ++i) {
                    Capsule capsule = capsules[indices[in.first + i]];
                    float d = flowPiece(p, capsule).distance;
                    away += flowOutward(p, capsule) * exp((nearest - d) / 1.5f);
                }
                away *= rsqrt(max(dot(away, away), 0.00001f));

                // Parallel contours stay as they are, so that nothing swells where
                // segments run along each other.
                // Two bodies round over the width of the smaller one.
                float local = max(0.001f, round * min(merge, distanceMerge));
                float h = max(0.0f, local - abs(distance - nearest)) / local;
                // Corners only. Contours facing each other across a gap stay apart.
                float facing = dot(outward, away);
                float bend = saturate(1 - facing * facing) * step(0.5f, dot(outward, outward));
                float joined = min(distance, nearest) - h * h * local * 0.25f * bend;
                float share = saturate(0.5f + 0.5f * (distance - nearest) / local);
                if (nearest < distance) distanceMerge = merge;
                outward = mix(outward, away, share);
                outward *= rsqrt(max(dot(outward, outward), 0.00001f));
                // The contour keeps the visibility of whichever body forms it.
                float forming = nearest < distance ? fade : distanceFade;
                distanceFade = distanceFade == 0 ? fade
                    : mix(forming, min(distanceFade, fade), h);
                distance = joined;
                separate = min(separate, nearest);
                inside = max(inside, -nearest);
                covered = max(covered, (1 - smoothstep(-aa, aa, nearest)) * fade);

                if (inner >= margin || count >= \(WSSSlimeFlow.maximumEvents)) continue;
                float depth;
                if (count < 2) {
                    Body body;
                    if (!flowBody(
                        p, in.first, start, segment, margin, capsules, indices, body))
                        continue;
                    depth = body.depth * body.fade;
                    if (count == 0) {
                        kept0 = body;
                        at0 = ordinal;
                    } else {
                        kept1 = body;
                        at1 = ordinal;
                    }
                } else {
                    // A body without any weight lies outside its contour, so its
                    // depth is zero, and behind two others it changes nothing here.
                    depth = max(0.0f, -inner) * fade;
                }
                if (depth > deepest) {
                    second = deepest;
                    deepest = depth;
                } else {
                    second = max(second, depth);
                }
                mask |= 1u << ordinal;
                ++count;
            }
            if (count == 0 || distance >= aa) return SLIME_NOTHING;

            float2 slope = float2(0);
            float radius = 0;
            float reflectivity = 0;
            float total = 0;
            float2 meanSlope = float2(0);
            float squaredSlope = 0;
            float nominal = 0;
            // The bodies once more, in the order of their segments.
            uint remaining = mask;
            uint next = 0;
            for (uint place = 0; remaining != 0; ++place) {
                uint start = next;
                bool isBody = (remaining & (1u << place)) != 0;
                remaining &= ~(1u << place);
                Body body;
                if (place == at0 || place == at1) {
                    body = place == at0 ? kept0 : kept1;
                    next = flowSegmentEnd(in.first, start, in.count, capsules, indices);
                } else if (isBody) {
                    Segment made = flowSegment(
                        p, in.first, start, in.count, reach, margin, capsules, indices);
                    next = made.end;
                    if (!flowBody(p, in.first, start, made, margin, capsules, indices, body))
                        continue;
                } else {
                    next = flowSegmentEnd(in.first, start, in.count, capsules, indices);
                    continue;
                }
                float soften = max(0.001f, fillet * body.merge);
                // How far another body goes on beneath this pixel.
                float beneath = body.depth * body.fade < deepest ? deepest : second;
                // Where one does, an end is no longer an end: only the flanks round.
                float deeper = beneath - body.depth * body.fade;
                float2 own = mix(
                    body.slope, body.across,
                    smoothstep(-soften, soften, deeper) * smoothstep(0.0f, soften, beneath));
                // A body counts by how deep the pixel lies inside it, and not at all
                // towards its own contour: no contour remains inside the union.
                // A fading body counts as shallower and so lets go gradually.
                float depth = body.depth * body.fade + 0.05f;
                float weight = count == 1 ? 1.0f : depth * depth * body.fade;
                slope += own * weight;
                radius += body.radius * weight;
                nominal += body.nominal * weight;
                reflectivity += body.reflectivity * weight;
                float2 bounded = own * rsqrt(max(1.0f, dot(own, own)));
                meanSlope += bounded * weight;
                squaredSlope += dot(bounded, bounded) * weight;
                total += weight;
            }
            if (total <= 0) return SLIME_NOTHING;
            slope /= total;
            radius /= total;
            reflectivity /= total;
            // Strongly opposed flanks of two bodies form a crease as well.
            meanSlope /= total;
            float opposed = max(0.0f, squaredSlope / total - dot(meanSlope, meanSlope));
            reflectivity *= 1 - smoothstep(0.2f, 0.5f, opposed);
            // What rounding adds between two contours belongs to neither body. It
            // takes the direction of the merged contour, never a flat top that
            // would catch the lights.
            float added = saturate(separate - distance) * (1 - smoothstep(0.0f, 3.0f, inside))
                * distanceFade;
            float2 rim = outward * saturate(1 + distance / max(radius, 1.0f));
            slope = mix(slope, rim, added);
            float coverage = max(covered, (1 - smoothstep(-aa, aa, distance)) * distanceFade)
                * smoothstep(0.0f, aa, radius) * params[1].x;
            Surface surface = { distance, radius, slope };
            float thickness = smoothstep(0.0, 9.0, nominal / total);
            float4 result = shadeMaterial(
                surface, params[0], coverage, thickness, params[1].y * reflectivity, params[2].rgb)
                * params[1].z;
        #ifdef SLIME_DEPTH
            result = depthSplit(
                result, p, in.first, in.count, capsules, indices, progress, route);
        #endif
            return SLIME_REFRACTED(
                result, surface.distance, surface.radius, surface.slope, coverage);
        }
        """
}
