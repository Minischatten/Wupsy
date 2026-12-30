import MetalKit

extension WSSMusicNotesLayer {
    var drawsSymbols: Bool {
        visible && (singleSymbol.map { $0.opacity > 0 } ?? (notes.count > 0 && notes.opacity > 0))
    }

    var activeSurface: WSSMusicNotesSurface? {
        guard let surface, surface.enabled, drawsSymbols,
            surface.intensity > 0 || activePattern?.kind == .image
        else { return nil }
        return surface
    }
}

extension WSSMusicNotesSurface.Mode {
    fileprivate var shaderIndex: Float {
        switch self {
        case .darken: 1
        case .modulate: 2
        case .lightAndShadow: 3
        case .imageColor: 4
        case .alphaMask: 5
        case .luminanceMask: 6
        }
    }
}

final class WSSMusicNotesRenderer {
    private static let atlasWidth = 256
    private static let atlasHeight = 256
    private let atlas: MTLTexture
    private struct Pipelines {
        let region, path: MTLRenderPipelineState
    }
    private let plain: Pipelines
    private let textured: Pipelines?
    private let raised: [WSSMusicNotesReliefDemand.Variant: Pipelines]
    private let flatGradients: [WSSMusicNotesReliefDemand.Variant: Pipelines]
    private let gradientBounds: [WSSMusicNotesMotif: SIMD4<Float>]
    let hammered: WSSReliefTile?
    /// Set once while the resources of a scene are prepared.
    private(set) var pictures: [WSSAssetID: WSSReliefTile] = [:]
    let motifs: [WSSMusicNotesMotif: WSSMusicNotesPreparedMotif]
    let reliefDemand: WSSMusicNotesReliefDemand
    private let instances: [UInt32: MTLBuffer]

    var textureBytes: Int {
        motifs.values.reduce(
            atlas.allocatedSize + (hammered?.texture.allocatedSize ?? 0) + pictureBytes
        ) { $0 + $1.textureBytes }
    }
    private var pictureBytes: Int {
        // Files with the same content share a tile.
        Dictionary(pictures.values.map { (ObjectIdentifier($0), $0.texture.allocatedSize) }) {
            first, _ in first
        }.values.reduce(0, +)
    }

    /// Takes the tiles of all pictures drawn as patterns and returns their bytes.
    func adopt(_ pictures: [WSSAssetID: WSSReliefTile]) -> Int {
        self.pictures = pictures
        return pictureBytes
    }
    var bufferBytes: Int { instances.values.reduce(0) { $0 + $1.length } }

    struct PreparedPath {
        let buffer: MTLBuffer
        let length: Double
        let origin: SIMD2<Float>
        let sampleCount: Int

        init(_ table: WSSMusicNotesPath.Table, device: MTLDevice) throws {
            guard
                let buffer = table.samples.withUnsafeBytes({ bytes in
                    device.makeBuffer(
                        bytes: bytes.baseAddress!, length: bytes.count, options: .storageModeShared)
                })
            else { throw WSSSceneError.invalid("musicNotes path buffer allocation") }
            self.buffer = buffer
            length = table.length
            origin = SIMD2<Float>(table.origin)
            sampleCount = table.samples.count
        }

        static func timing(length: Double, speed: Float, time: Double, closed: Bool) -> SIMD2<Float>
        {
            guard speed > 0 else { return .zero }
            let period = length / Double(speed)
            let phase = time.isFinite ? time.truncatingRemainder(dividingBy: period) / period : 0
            let fade = closed ? 0 : max(Double(Float.leastNormalMagnitude), min(0.2, 0.25 / period))
            return SIMD2(Float(phase), Float(fade))
        }
    }

    static func preparePaths(
        scene: WSSScene, device: MTLDevice, previous: WSSStaticResources? = nil
    ) throws -> [Int: PreparedPath] {
        var result: [Int: PreparedPath] = [:]
        for (index, node) in scene.layers.enumerated() {
            guard case .musicNotes(let layer) = node, let path = layer.path else { continue }
            if let previous, let prepared = previous.musicNotesPaths[index],
                case .musicNotes(let old) = previous.scene.layers[index],
                let oldPath = old.path, path.sameCurve(as: oldPath),
                layer.region.width == old.region.width, layer.region.height == old.region.height
            {
                result[index] = prepared
            } else if layer.usesActivePath {
                result[index] = try PreparedPath(path.prepare(in: layer.region), device: device)
            }
        }
        return result
    }

    init(scene: WSSScene, device: MTLDevice, needsSurfaces: Bool) throws {
        let width = Self.atlasWidth
        let height = Self.atlasHeight
        guard let url = Bundle.module.url(forResource: "MusicNotesAtlas", withExtension: "r8")
        else { throw WSSSceneError.invalid("missing music notes atlas") }
        let pixels = try Data(contentsOf: url)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: width, height: height, mipmapped: false)
        descriptor.storageMode = .shared
        descriptor.usage = .shaderRead
        guard pixels.count == width * height, let atlas = device.makeTexture(descriptor: descriptor)
        else { throw WSSSceneError.invalid("music notes atlas") }
        pixels.withUnsafeBytes {
            atlas.replace(
                region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                withBytes: $0.baseAddress!, bytesPerRow: width)
        }
        self.atlas = atlas

        func pipelines(
            surface: Bool, relief: Bool = false, pattern: Bool = false, picture: Bool = false,
            gradient: Bool = false, edged: Bool = false
        ) throws -> Pipelines {
            let source =
                (surface ? "#define NOTE_SURFACE 1\n" : "")
                + (relief ? "#define NOTE_RELIEF 1\n" : "")
                + (pattern ? "#define NOTE_PATTERN 1\n" : "")
                + (picture ? "#define NOTE_PICTURE 1\n" : "")
                + (gradient ? "#define NOTE_GRADIENT 1\n" : "")
                + (edged ? "#define NOTE_EDGES 1\n" : "") + Self.shader
            let library = try device.makeLibrary(source: source, options: nil)
            let render = MTLRenderPipelineDescriptor()
            render.vertexFunction = library.makeFunction(name: "musicNoteQuad")
            render.fragmentFunction = library.makeFunction(name: "musicNoteColor")
            let attachment = render.colorAttachments[0]!
            attachment.pixelFormat = .bgra8Unorm
            attachment.isBlendingEnabled = true
            attachment.sourceRGBBlendFactor = .one
            attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
            attachment.sourceAlphaBlendFactor = .one
            attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            let region = try device.makeRenderPipelineState(descriptor: render)
            render.vertexFunction = library.makeFunction(name: "musicNotePathQuad")
            render.fragmentFunction = library.makeFunction(name: "musicNotePathColor")
            return Pipelines(
                region: region, path: try device.makeRenderPipelineState(descriptor: render))
        }
        plain = try pipelines(surface: false)
        textured = needsSurfaces ? try pipelines(surface: true) : nil
        let demand = WSSMusicNotesReliefDemand(scene: scene)
        reliefDemand = demand
        raised = try Dictionary(
            uniqueKeysWithValues: demand.variants.map {
                (
                    $0,
                    try pipelines(
                        surface: $0.textured, relief: true, pattern: $0.patterned,
                        picture: $0.pictured, gradient: $0.gradient, edged: $0.edged)
                )
            })
        flatGradients = try Dictionary(
            uniqueKeysWithValues: demand.flat.map {
                ($0, try pipelines(surface: $0.textured, gradient: true))
            })
        gradientBounds = demand.hasGradients ? try WSSMusicNotesContour.allBounds.get() : [:]
        hammered = demand.hammered ? try WSSReliefTile.hammered(device: device) : nil
        motifs = try WSSMusicNotesPreparedMotif.prepare(demand.motifs, device: device)

        var buffers: [UInt32: MTLBuffer] = [:]
        for case .musicNotes(let layer) in scene.layers where buffers[layer.notes.seed] == nil {
            let buffer = WSSMusicNotesLayer.instances(seed: layer.notes.seed).withUnsafeBytes {
                device.makeBuffer(
                    bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)
            }
            guard let buffer else { throw WSSSceneError.invalid("music notes instance allocation") }
            buffers[layer.notes.seed] = buffer
        }
        instances = buffers
    }

    struct SurfaceUniforms {
        /// Mode, intensity, image aspect, fill.
        var values = SIMD4<Float>.zero
        /// Inverse turn and scale of the image, and whether there is any.
        var turn = SIMD4<Float>.zero

        init() {}

        init(_ surface: WSSMusicNotesSurface) {
            let angle = Float(surface.rotation ?? 0) * .pi / 180
            let scale = Float(surface.scale ?? 1)
            values = SIMD4(
                surface.mode.shaderIndex, Float(surface.intensity),
                Float(surface.image.width) / Float(surface.image.height),
                surface.mapping == .fill ? 1 : 0)
            turn = SIMD4(
                cos(angle) / scale, sin(angle) / scale, 0, angle != 0 || scale != 1 ? 1 : 0)
        }
    }

    private struct Uniforms {
        var projection, region, phase, color, shape: SIMD4<Float>
        var symbols: SIMD4<UInt32>
        var motion: SIMD4<Float>
        var perspective: SIMD4<Float>
    }

    func encode(
        _ layer: WSSMusicNotesLayer, path prepared: PreparedPath?, canvas: SIMD2<Float>,
        crop: SIMD2<Float>, time: Double,
        images: [WSSAssetID: WSSStaticResources.Image], encoder: MTLRenderCommandEncoder,
        depthSide: WSSMusicNotesDepth.Side? = nil
    ) {
        let notes = layer.notes
        let single = layer.singleSymbol
        guard let buffer = instances[notes.seed], layer.drawsSymbols else { return }
        let pipelines: Pipelines
        let relief = layer.activeRelief
        let gradient = layer.activeGradient
        if let surface = layer.activeSurface {
            let ready =
                relief != nil
                ? raised[layer.reliefVariant]
                : gradient != nil ? flatGradients[layer.reliefVariant] : textured
            guard let textured = ready,
                let image = images[WSSAssetID(value: surface.image.asset)]
            else {
                assertionFailure("Missing prepared note surface")
                return
            }
            pipelines = textured
            var settings = SurfaceUniforms(surface)
            encoder.setFragmentBytes(
                &settings, length: MemoryLayout<SurfaceUniforms>.stride, index: 1)
            encoder.setFragmentTexture(image.texture, index: 1)
            encoder.setFragmentSamplerState(image.sampler, index: 0)
        } else if relief != nil {
            guard let raised = raised[layer.reliefVariant] else {
                assertionFailure("Missing prepared note relief")
                return
            }
            pipelines = raised
        } else if gradient != nil {
            guard let flat = flatGradients[layer.reliefVariant] else {
                assertionFailure("Missing prepared note gradient")
                return
            }
            pipelines = flat
        } else {
            pipelines = plain
        }
        let region = layer.region
        let size =
            single != nil
            ? layer.drawnSingleSize : min(notes.size, min(region.width, region.height) * 0.48)
        var symbols = SIMD4<UInt32>.zero
        if let single {
            symbols.x = single.symbol.atlasIndex
        } else {
            for (index, symbol) in notes.symbols.enumerated() {
                symbols[index] = symbol.atlasIndex
            }
        }
        let path = layer.usesActivePath ? layer.path : nil
        let hoverAxis = path == nil && notes.hoverAmount > 0 ? layer.hoverAxis : .zero
        var uniforms = Uniforms(
            projection: .init(canvas.x, canvas.y, crop.x, crop.y),
            region: .init(region.x, region.y, region.width, region.height),
            phase: path == nil ? layer.phases(at: time) : .zero,
            color: .init(notes.color.red, notes.color.green, notes.color.blue, notes.opacity),
            shape: .init(size, hoverAxis.x, notes.rotationAmount, hoverAxis.y),
            symbols: symbols, motion: .init(notes.hoverAmount, Float(notes.symbols.count), 0, 0),
            perspective: .zero)
        var instanceCount = notes.count * 4
        if let single {
            let rocking = layer.rockingAmount(for: single)
            let mode = single.effectiveRotationMode(legacyRocking: notes.rotation)
            let oscillation = layer.oscillationPhases(at: time, rockingAmount: rocking)
            uniforms.shape.y = mode == .continuous ? single.spinPhase(at: time) : 0
            uniforms.shape.z = rocking
            uniforms.shape.w = mode == .continuous && single.spinAxis == .vertical ? 1 : 0
            uniforms.phase = .init(
                (layer.anchorPosition ?? 50) / 100, 0, oscillation.x, oscillation.y)
            uniforms.color = .init(
                single.color.red, single.color.green, single.color.blue, single.opacity)
            uniforms.motion.y = 1
            uniforms.motion.z = 1  // Fixed position and no edge fade.
            uniforms.motion.w = layer.alignToPath == true ? 1 : 0
            let table = path == nil ? nil : prepared
            if let table {
                uniforms.region.z = table.origin.x
                uniforms.region.w = table.origin.y
            } else {
                let center =
                    layer.placementMode == .freeSingle ? layer.singleCenter : layer.regionCenter
                uniforms.region = .init(center.x, center.y, 0, 0)
            }
            var counts = SIMD2(UInt32(1), UInt32(table.map { $0.sampleCount - 1 } ?? 0))
            encoder.setRenderPipelineState(pipelines.path)
            // With zero table intervals the shader never reads this binding.
            encoder.setVertexBuffer(table?.buffer ?? buffer, offset: 0, index: 2)
            encoder.setVertexBytes(&counts, length: MemoryLayout<SIMD2<UInt32>>.stride, index: 3)
            instanceCount = 1
        } else if let path, let prepared {
            if let perspective = layer.activePerspective {
                let factors = perspective.factors
                let limit = min(
                    max(notes.size, WSSMusicNotesLayer.perspectiveSizeLimit),
                    min(region.width, region.height) * 0.48)
                uniforms.perspective = .init(factors.x, factors.y, limit, 1)
            }
            let timing = PreparedPath.timing(
                length: prepared.length, speed: notes.speed, time: time, closed: path.closed)
            let oscillation = layer.oscillationPhases(at: time)
            uniforms.phase = .init(timing.x, timing.y, oscillation.x, oscillation.y)
            uniforms.region.z = prepared.origin.x
            uniforms.region.w = prepared.origin.y
            uniforms.shape.w = path.direction == .reverse ? 1 : 0
            var counts = SIMD2(UInt32(notes.count), UInt32(prepared.sampleCount - 1))
            encoder.setRenderPipelineState(pipelines.path)
            encoder.setVertexBuffer(prepared.buffer, offset: 0, index: 2)
            encoder.setVertexBytes(&counts, length: MemoryLayout<SIMD2<UInt32>>.stride, index: 3)
            instanceCount = notes.count
        } else {
            // All active paths are prepared before the snapshot is published.
            assert(path == nil)
            encoder.setRenderPipelineState(pipelines.region)
        }
        if single != nil || prepared != nil && path != nil {
            var depth = WSSMusicNotesDepth.Uniforms(
                layer.depth, side: depthSide, closed: path?.closed == true)
            encoder.setVertexBytes(
                &depth, length: MemoryLayout<WSSMusicNotesDepth.Uniforms>.stride, index: 4)
        }
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setVertexBuffer(buffer, offset: 0, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentTexture(atlas, index: 0)
        if let relief { bind(relief, pattern: layer.activePattern, encoder: encoder) }
        if let gradient { bind(gradient, clef: relief?.clef ?? .joined, encoder: encoder) }
        encoder.drawPrimitives(
            type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: instanceCount)
    }

    /// A gradient spans the drawn shape of each note, so it looks the same flat and raised.
    private func bind(
        _ gradient: WSSColorGradient, clef: WSSMusicNotesRelief.Clef,
        encoder: MTLRenderCommandEncoder
    ) {
        var uniforms = gradient.uniforms
        encoder.setFragmentBytes(
            &uniforms, length: MemoryLayout<WSSColorGradient.Uniforms>.stride, index: 2)
        let bounds = WSSMusicNoteSymbol.allCases.map {
            gradientBounds[WSSMusicNotesMotif($0, clef: clef)] ?? SIMD4(0, 0, 1, 1)
        }
        encoder.setVertexBytes(
            bounds, length: MemoryLayout<SIMD4<Float>>.stride * bounds.count, index: 6)
    }

    /// Surface images on any shape. The text goes into the shaders of the notes unchanged:
    /// even a rounding difference would alter existing scenes.
    static let surfaceShader = """
        struct SurfaceSettings { float4 values, turn; };

        float2 noteImagePlace(float3 coordinates, SurfaceSettings settings) {
            float2 uv = coordinates.xy;
            if (settings.turn.w > 0) {
                float2 aspect = float2(coordinates.z, 1);
                float2 p = (uv - 0.5) * aspect, t = settings.turn.xy;
                uv = 0.5 + float2(t.x * p.x - t.y * p.y, t.y * p.x + t.x * p.y) / aspect;
            }
            if (settings.values.w > 0) {
                float ratio = coordinates.z / settings.values.z;
                uv = 0.5 + (uv - 0.5) * min(float2(1), float2(ratio, 1.0 / ratio));
            }
            return uv;
        }

        // Every other repetition is mirrored, so any image continues without a seam.
        float2 mirroredPlace(float2 uv) { return 1 - abs(1 - (uv - 2 * floor(uv * 0.5))); }

        float4 shadeNote(float3 base, float alpha, float3 coordinates, SurfaceSettings settings,
                         texture2d<float> image, sampler filtering) {
            float2 uv = noteImagePlace(coordinates, settings);
            float4 p;
            if (settings.turn.w > 0) {
                p = image.sample(filtering, mirroredPlace(uv), gradient2d(dfdx(uv), dfdy(uv)));
            } else {
                p = image.sample(filtering, uv);
            }
            int mode = int(settings.values.x);
            float strength = settings.values.y;
            // Both the mip chain and interpolation operate on premultiplied samples.
            constexpr float3 weights = float3(0.2126, 0.7152, 0.0722);
            if (mode >= 5) {
                float mask = mode == 5 ? p.a : dot(p.rgb, weights);
                alpha *= mix(1.0f, mask, strength);
                return float4(base * alpha, alpha);
            }
            float3 color = p.rgb;
            if (mode != 4) {
                float y = dot(clamp(p.rgb / max(p.a, 1e-7f), 0.0, 1.0), weights);
                constexpr float mid = 128.0 / 255.0;
                float d = (y - mid) / (y < mid ? mid : 1.0 - mid);
                if (mode == 1) color = base * y;
                else if (mode == 2) color = base * (1.0 + d);
                else color = mix(base, float3(d > 0 ? 1 : 0), abs(d));
                color *= p.a;
            }
            float3 result = base * (1.0 - strength * p.a) + strength * color;
            return float4(clamp(result, 0.0, 1.0) * alpha, alpha);
        }
        """

    // Periodic copies continue the same sprite across a seam. The three
    // extra quads degenerate unless they intersect the movement rectangle.
    static let shader = """
        #include <metal_stdlib>
        using namespace metal;

        #ifdef NOTE_RELIEF
        \(reliefShader)
        #endif

        struct NotesUniforms {
            float4 projection, region, phase, color, shape;
            uint4 symbols;
            float4 motion, perspective;
        };

        uint musicSymbol(float selection, constant NotesUniforms &u) {
            uint count = uint(u.motion.y);
            return u.symbols[min(uint(selection * float(count)), count - 1)];
        }

        // Original 64-square tiles stay in the top row. The clef uses a
        // padded 96-by-192 tile with its long axis matching the logical size.
        float2 musicSymbolUV(uint symbol, float2 corner) {
            float2 uv = float2(corner.x, 1.0 - corner.y);
            if (symbol == 3) {
                return (float2(0, 64) + uv * float2(96, 192)) / 256.0;
            }
            return (float2(symbol * 64, 0) + uv * 64.0) / 256.0;
        }

        #ifdef NOTE_SURFACE
        // Coordinates in the original, unprojected quad. Signed spin width mirrors
        // the picture together with the atlas without a division at edge-on poses.
        float3 noteCoordinates(uint symbol, float2 corner) {
            return float3(corner.x, 1.0 - corner.y, symbol == 3 ? 0.5 : 1.0);
        }

        \(surfaceShader)
        #endif

        #ifdef NOTE_RELIEF
        \(reliefMaterial)

        \(reliefShading)
        #endif

        #ifdef NOTE_GRADIENT
        \(WSSColorGradient.shader)

        // Note heights from the middle of the symbol in the original, unprojected quad with Y
        // down, and the size of the symbol. It moves and turns with the note.
        // Metal needs names that no other part of the vertex has.
        struct GradientVertex {
            float2 colorPlace;
            float2 colorSize [[flat]];
        };
        GradientVertex noteGradient(uint symbol, float2 corner, constant float4 *bounds) {
            float4 box = bounds[symbol];
            float2 place = float2(corner.x * (symbol == 3 ? 0.5 : 1.0), 1.0 - corner.y);
            return {place - box.xy - box.zw * 0.5, box.zw};
        }
        #define NOTE_COLOR gradientColor(u.color.rgb, in.gradient.colorPlace, \
                                         in.gradient.colorSize, gradient)
        #else
        #define NOTE_COLOR u.color.rgb
        #endif

        struct NoteVertex {
            float4 position [[position]];
            float2 uv, local;
        #ifdef NOTE_SURFACE
            float3 coordinates;
        #endif
        #ifdef NOTE_RELIEF
            ReliefVertex relief;
        #endif
        #ifdef NOTE_GRADIENT
            GradientVertex gradient;
        #endif
        };

        vertex NoteVertex musicNoteQuad(
            uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
            constant NotesUniforms &u [[buffer(0)]],
            device const float4 *instances [[buffer(1)]]
        #ifdef NOTE_RELIEF
            , constant ReliefUniforms &relief [[buffer(5)]]
        #endif
        #ifdef NOTE_GRADIENT
            , constant float4 *bounds [[buffer(6)]]
        #endif
        ) {
            constexpr float turn = 6.28318530718;
            float4 note = instances[instanceID / 4];
            uint tile = instanceID % 4;
            float2 span = u.region.zw;
            float size = u.shape.x;
            float2 position = note.xy + u.phase.xy;
            position += u.shape.yw * size * u.motion.x
                * sin(turn * (note.w + u.phase.z)) / span;
            float2 center = fract(position) * span;
            float2 alternate = select(span, -span, center >= span * 0.5);
            center += alternate * float2(tile & 1, tile >> 1);
        #ifdef NOTE_RELIEF
            float extent = size * relief.material.w;
        #else
            float extent = size * 0.708;
        #endif
            if (any(center + extent <= 0.0) || any(center - extent >= span)) {
                NoteVertex none = {};
                none.position = float4(2, 2, 0, 1);
                return none;
            }

            float2 corner = float2(vertexID & 1, vertexID >> 1);
            uint symbol = musicSymbol(note.z, u);
            float angle = u.shape.z * 0.32 * sin(turn * (note.w + u.phase.w));
        #ifdef NOTE_RELIEF
            ReliefVertex raised = reliefVertex(symbol, corner, angle, float2(1, 0), size, relief);
        #endif
            float2 offset = (corner - 0.5) * size;
            if (symbol == 3) offset.x *= 0.5;
            float c = cos(angle), s = sin(angle);
            float2 local = center + float2(c * offset.x - s * offset.y, s * offset.x + c * offset.y);
            float2 clip = ((local + u.region.xy) / u.projection.xy * 2.0 - 1.0) / u.projection.zw;
            float2 uv = musicSymbolUV(symbol, corner);
            NoteVertex out;
            out.position = float4(clip, 0, 1);
            out.uv = uv;
            out.local = local;
        #ifdef NOTE_SURFACE
            out.coordinates = noteCoordinates(symbol, corner);
        #endif
        #ifdef NOTE_RELIEF
            out.relief = raised;
        #endif
        #ifdef NOTE_GRADIENT
            out.gradient = noteGradient(symbol, corner, bounds);
        #endif
            return out;
        }

        fragment float4 musicNoteColor(
            NoteVertex in [[stage_in]], constant NotesUniforms &u [[buffer(0)]],
        #ifdef NOTE_SURFACE
            constant SurfaceSettings &settings [[buffer(1)]], texture2d<float> image [[texture(1)]],
            sampler filtering [[sampler(0)]],
        #endif
        #ifdef NOTE_RELIEF
            constant ReliefUniforms &relief [[buffer(5)]],
            ReliefTextures fields,
        #endif
        #ifdef NOTE_GRADIENT
            constant ColorGradient &gradient [[buffer(2)]],
        #endif
            texture2d<float> atlas [[texture(0)]]
        ) {
            constexpr sampler sampleAtlas(coord::normalized, address::clamp_to_edge, filter::linear);
            float2 edge = min(in.local, u.region.zw - in.local);
            float fade = smoothstep(0.0, u.shape.x * 0.14, min(edge.x, edge.y));
        #ifdef NOTE_RELIEF
        #ifdef NOTE_SURFACE
            return shadeRelief(in.relief, NOTE_COLOR, fade * u.color.a, relief, fields,
                               in.coordinates, settings, image, filtering);
        #else
            return shadeRelief(in.relief, NOTE_COLOR, fade * u.color.a, relief, fields);
        #endif
        #endif
            float alpha = atlas.sample(sampleAtlas, in.uv).r * fade * u.color.a;
        #ifdef NOTE_SURFACE
            return shadeNote(NOTE_COLOR, alpha, in.coordinates, settings, image, filtering);
        #else
            return float4(NOTE_COLOR * alpha, alpha);
        #endif
        }

        struct PathVertex {
            float4 position [[position]];
            float2 uv;
            float fade [[flat]];
        #ifdef NOTE_SURFACE
            float3 coordinates;
        #endif
        #ifdef NOTE_RELIEF
            ReliefVertex relief;
        #endif
        #ifdef NOTE_GRADIENT
            GradientVertex gradient;
        #endif
        };

        struct NoteDepth {
            float4 first, second;
            uint4 section;
        };

        vertex PathVertex musicNotePathQuad(
            uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
            constant NotesUniforms &u [[buffer(0)]],
            device const float4 *instances [[buffer(1)]],
            device const float4 *samples [[buffer(2)]],
            constant uint2 &counts [[buffer(3)]],
            constant NoteDepth &depth [[buffer(4)]]
        #ifdef NOTE_RELIEF
            , constant ReliefUniforms &relief [[buffer(5)]]
        #endif
        #ifdef NOTE_GRADIENT
            , constant float4 *bounds [[buffer(6)]]
        #endif
        ) {
            constexpr float turn = 6.28318530718;
            float4 note = instances[instanceID];
            bool fixedPosition = u.motion.z > 0;
            float travel = fixedPosition ? u.phase.x
                : fract(u.phase.x + (float(instanceID) + 0.5) / float(counts.x));
            float2 center = float2(0);
            float size = u.shape.x;
            float2 tangent = float2(1, 0);
            float squared = 1.0;
            if (counts.y > 0) {
                float progress = !fixedPosition && u.shape.w > 0 ? 1.0 - travel : travel;
                if (depth.section.z > 0) {
                    float depthProgress = depth.section.w > 0 && progress == 1.0 ? 0.0 : progress;
                    uint section = 0;
                    for (uint j = 0; j < depth.section.x; ++j) {
                        float boundary = j < 4 ? depth.first[j] : depth.second[j - 4];
                        section += uint(depthProgress >= boundary);
                    }
                    uint side = 1 + ((depth.section.y >> section) & 1);
                    if (side != depth.section.z) {
                        PathVertex none = {};
                        none.position = float4(2, 2, 0, 1);
                        return none;
                    }
                }
                if (u.perspective.w > 0) {
                    float scale = u.perspective.x + (u.perspective.y - u.perspective.x) * progress;
                    size = min(size * scale, u.perspective.z);
                }
                float index = progress * float(counts.y);
                uint lower = min(uint(index), counts.y - 1);
                float fraction = index - float(lower);
                float4 a = samples[lower], b = samples[lower + 1];
                center = mix(a.xy, b.xy, fraction);

                if (u.motion.x > 0 || (fixedPosition && u.motion.w > 0)) {
                    // Authored orientation is independent of playback direction.
                    float2 blended = mix(a.zw, b.zw, fraction);
                    squared = dot(blended, blended);
                    tangent = squared > 1e-6 ? blended * rsqrt(max(squared, 1e-6))
                        : (fraction < 0.5 ? a.zw : b.zw);
                }
            }

            if (u.motion.x > 0) {
                float2 normal = float2(-tangent.y, tangent.x);
                center += normal * (size * u.motion.x * smoothstep(1e-6, 0.04, squared)
                    * sin(turn * (note.w + u.phase.z)));
            }

            float2 corner = float2(vertexID & 1, vertexID >> 1);
            uint symbol = musicSymbol(note.z, u);
            float angle = u.shape.z * 0.32 * sin(turn * (note.w + u.phase.w));
            float2 turned = float2(1, 0);
            if (fixedPosition && u.shape.y != 0.0) {
                float spin = turn * u.shape.y;
                if (u.shape.w > 0) {
                    // A signed width projects both faces with unchanged UVs.
                    // The composition encoder disables back-face culling.
                    float phase = abs(u.shape.y);
                    turned = float2(phase == 0.25 || phase == 0.75 ? 0.0 : cos(spin), sin(spin));
                } else {
                    angle += spin;
                }
            }
            if (fixedPosition && u.motion.w > 0 && counts.y > 0) {
                angle += atan2(tangent.y, tangent.x);
            }
        #ifdef NOTE_RELIEF
            ReliefVertex raised = reliefVertex(symbol, corner, angle, turned, size, relief);
        #endif
            float2 offset = (corner - 0.5) * size;
            if (symbol == 3) offset.x *= 0.5;
            offset.x *= turned.x;
            float c = cos(angle), s = sin(angle);
            float2 local = center + float2(c * offset.x - s * offset.y, s * offset.x + c * offset.y);
            float2 clip = ((local + u.region.zw + u.region.xy) / u.projection.xy * 2.0 - 1.0)
                / u.projection.zw;
            float2 uv = musicSymbolUV(symbol, corner);
            float fade = u.phase.y > 0 ? smoothstep(0.0, max(u.phase.y, 1e-7), min(travel, 1.0 - travel)) : 1.0;
            PathVertex out;
            out.position = float4(clip, 0, 1);
            out.uv = uv;
            out.fade = fade;
        #ifdef NOTE_SURFACE
            out.coordinates = noteCoordinates(symbol, corner);
        #endif
        #ifdef NOTE_RELIEF
            out.relief = raised;
        #endif
        #ifdef NOTE_GRADIENT
            out.gradient = noteGradient(symbol, corner, bounds);
        #endif
            return out;
        }

        fragment float4 musicNotePathColor(
            PathVertex in [[stage_in]], constant NotesUniforms &u [[buffer(0)]],
        #ifdef NOTE_SURFACE
            constant SurfaceSettings &settings [[buffer(1)]], texture2d<float> image [[texture(1)]],
            sampler filtering [[sampler(0)]],
        #endif
        #ifdef NOTE_RELIEF
            constant ReliefUniforms &relief [[buffer(5)]],
            ReliefTextures fields,
        #endif
        #ifdef NOTE_GRADIENT
            constant ColorGradient &gradient [[buffer(2)]],
        #endif
            texture2d<float> atlas [[texture(0)]]
        ) {
            constexpr sampler sampleAtlas(coord::normalized, address::clamp_to_edge, filter::linear);
        #ifdef NOTE_RELIEF
        #ifdef NOTE_SURFACE
            return shadeRelief(in.relief, NOTE_COLOR, in.fade * u.color.a, relief, fields,
                               in.coordinates, settings, image, filtering);
        #else
            return shadeRelief(in.relief, NOTE_COLOR, in.fade * u.color.a, relief, fields);
        #endif
        #endif
            float alpha = atlas.sample(sampleAtlas, in.uv).r * in.fade * u.color.a;
        #ifdef NOTE_SURFACE
            return shadeNote(NOTE_COLOR, alpha, in.coordinates, settings, image, filtering);
        #else
            return float4(NOTE_COLOR * alpha, alpha);
        #endif
        }
        """
}
