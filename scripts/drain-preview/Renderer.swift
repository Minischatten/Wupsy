// G2 prototype (mask-based slime drain), not part of the product.
import AppKit
import Metal
import MetalKit
import simd

enum Variant: Int, CaseIterable {
    case staticSink = 0
    case waves, wavesAndStructure, flowMap
    var letter: String { ["A", "B", "C", "D"][rawValue] }
    func title(german: Bool) -> String {
        switch self {
        case .staticSink: return german ? "A  Statische Absenkung" : "A  Static lowering"
        case .waves: return german ? "B  Konvergierende Wellen" : "B  Converging waves"
        case .wavesAndStructure:
            return german ? "C  Wellen + Oberflächenstruktur" : "C  Waves + moving structure"
        case .flowMap: return german ? "D  Flow-Map" : "D  Flow map"
        }
    }
    var animated: Bool { self != .staticSink }
}

enum ShowMode: Int, CaseIterable {
    case material = 0
    case distance, direction
    func title(german: Bool) -> String {
        switch self {
        case .material: return german ? "Material" : "Material"
        case .distance: return german ? "Abstandsfeld" : "Distance field"
        case .direction: return german ? "Richtungen" : "Directions"
        }
    }
}

/// Everything the shader needs besides the textures.
struct RenderSettings {
    var variant: Variant = .waves
    var kind: FieldKind = .geodesic
    var show: ShowMode = .material
    var refraction = true
    var upperGrates = true
    var upperOpacity: Float = 0.9
    var speed: Float = 60
    var sink: Float = 1
    var structure: Float = 1
    /// Draw the drain at all; false is the reference without a drain.
    var drainActive = true
}

final class DrainRenderer {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLRenderPipelineState
    private(set) var main: MTLTexture?
    private(set) var flow: MTLTexture?
    private(set) var aid: MTLTexture?
    private(set) var field: DrainField?
    /// The dummy that stands in for textures a configuration does not need.
    private let placeholder: MTLTexture
    private(set) var texelSize = SIMD2<Float>(1, 1)
    private(set) var layout = FlowLayout.full8
    private(set) var phaseRange: Float = 1
    private(set) var potentialRange: Float = 1
    private(set) var speedReference: Float = 1
    private(set) var baked = false
    private(set) var textureSize = Point(1, 1)
    private(set) var installed = false
    /// Distance (texels) of the taps from which the shader derives the direction (compact layouts).
    var tapDistance: Float = Float(argument("--tap") ?? "1") ?? 1
    private(set) var scene: TestScene
    /// Accumulated GPU time of the finished frames, seconds, and their number.
    private let lock = NSLock()
    private var gpuSeconds: Double = 0
    private var frames = 0

    init(scene: TestScene) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue()
        else { throw NSError(domain: "DrainPreview", code: 1) }
        self.device = device
        self.queue = queue
        self.scene = scene
        let library = try device.makeLibrary(source: DrainShader.source, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "drainVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "drainFragment")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: 1, height: 1, mipmapped: false)
        d.usage = .shaderRead
        d.storageMode = .shared
        placeholder = device.makeTexture(descriptor: d)!
    }

    /// Allocated bytes of the permanent textures; the placeholder is a shared 1 texel
    /// stand-in and not counted.
    var textureBytes: (main: Int, flow: Int, aid: Int) {
        (main?.allocatedSize ?? 0, flow?.allocatedSize ?? 0, aid?.allocatedSize ?? 0)
    }

    /// Releases every field texture (scene change, closing); the placeholder stays.
    func releaseTextures() {
        main = nil
        flow = nil
        aid = nil
        field = nil
        installed = false
    }

    /// G2a path: textures from the baked output; only what the layout needs is created.
    func install(baked field: BakedField, scene: TestScene) {
        self.scene = scene
        self.field = nil
        func make(_ format: MTLPixelFormat, _ w: Int, _ h: Int) -> MTLTextureDescriptor {
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: w, height: h, mipmapped: false)
            d.usage = .shaderRead
            d.storageMode = .shared
            return d
        }
        let w = field.width
        let h = field.height
        let region = MTLRegionMake2D(0, 0, w, h)
        let newMain = device.makeTexture(descriptor: make(.rgba16Snorm, w, h))
        field.main.withUnsafeBytes {
            newMain?.replace(
                region: region, mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8)
        }
        var newFlow: MTLTexture?
        var newAid: MTLTexture?
        if let full = field.flowFull {
            newFlow = device.makeTexture(descriptor: make(.rgba16Float, w, h))
            full.withUnsafeBytes {
                newFlow?.replace(
                    region: region, mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8)
            }
        } else if let dual = field.flowDual {
            newFlow = device.makeTexture(descriptor: make(.rg16Unorm, w, h))
            dual.withUnsafeBytes {
                newFlow?.replace(
                    region: region, mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 4)
            }
        } else if let single = field.flowSingle {
            newFlow = device.makeTexture(descriptor: make(.r16Unorm, w, h))
            single.withUnsafeBytes {
                newFlow?.replace(
                    region: region, mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 2)
            }
        }
        if let values = field.aid {
            newAid = device.makeTexture(descriptor: make(.r16Float, w, h))
            values.withUnsafeBytes {
                newAid?.replace(
                    region: region, mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 2)
            }
        }
        // The previous textures are released when these assignments drop the last reference.
        main = newMain
        flow = newFlow
        aid = newAid
        layout = field.layout
        phaseRange = field.phaseRange
        potentialRange = field.potentialRange
        speedReference = field.speedReference
        baked = field.baked
        textureSize = field.size
        texelSize = SIMD2(1 / Float(w), 1 / Float(h))
        installed = true
    }

    func install(_ field: DrainField, scene: TestScene) {
        self.scene = scene
        self.field = field
        layout = .full8
        baked = false
        aid = nil
        phaseRange = 1
        textureSize = field.size
        texelSize = SIMD2(1 / Float(field.width), 1 / Float(field.height))
        installed = true
        func make(_ format: MTLPixelFormat) -> MTLTextureDescriptor {
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: field.width, height: field.height, mipmapped: false)
            d.usage = .shaderRead
            d.storageMode = .shared
            return d
        }
        main = device.makeTexture(descriptor: make(.rgba16Snorm))
        let region = MTLRegionMake2D(0, 0, field.width, field.height)
        field.main.withUnsafeBytes {
            main?.replace(
                region: region, mipmapLevel: 0, withBytes: $0.baseAddress!,
                bytesPerRow: field.width * 8)
        }
        if field.hasDrain {
            flow = device.makeTexture(descriptor: make(.rgba16Float))
            field.flow.withUnsafeBytes {
                flow?.replace(
                    region: region, mipmapLevel: 0, withBytes: $0.baseAddress!,
                    bytesPerRow: field.width * 8)
            }
        } else {
            // A puddle without a drain needs no flow texture: one texel stands for "no flow,
            // no opening" everywhere, which is the reference without the extra resource.
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba16Float, width: 1, height: 1, mipmapped: false)
            d.usage = .shaderRead
            d.storageMode = .shared
            flow = device.makeTexture(descriptor: d)
            var texel = [Float16](repeating: 0, count: 4)
            texel[0] = Float16(DrainField.noFlow)
            texel[3] = 4000
            flow?.replace(
                region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &texel,
                bytesPerRow: 8)
        }
    }

    /// The view that shows the whole puddle rectangle plus margin in a target of
    /// `pixels`; returns the scene origin and the scene pixels per output pixel.
    func fit(pixels: SIMD2<Float>) -> (origin: SIMD2<Float>, scale: Float) {
        let margin: Float = 30
        let area = scene.size + SIMD2(repeating: 2 * margin)
        let scale = max(area.x / pixels.x, area.y / pixels.y)
        let origin = SIMD2(-margin, -margin) - (pixels * scale - area) / 2
        return (origin, scale)
    }

    private func uniforms(_ s: RenderSettings, pixels: SIMD2<Float>, travel: Float) -> [SIMD4<
        Float
    >] {
        guard installed else { return [] }
        let view = fit(pixels: pixels)
        var p = [SIMD4<Float>](repeating: .zero, count: 15)
        p[0] = SIMD4(view.origin.x, view.origin.y, view.scale, travel)
        p[1] = SIMD4(scene.size.x, scene.size.y, DrainField.padding, 0)
        p[2] = SIMD4(textureSize.x, textureSize.y, s.sink, s.structure)
        p[3] = SIMD4(
            Float(s.variant.rawValue), Float(s.kind.rawValue), Float(s.show.rawValue),
            s.refraction ? 0.7 : 0)
        p[4] = SIMD4(
            scene.floor ? 1 : 0, s.upperGrates ? 1 : 0, s.upperOpacity, s.drainActive ? 1 : 0)
        p[5] = SIMD4(0.28, 0.80, 0.30, 0.87)
        p[6] = SIMD4(0.92, 1.0, 0.92, 1.0)
        p[7] = SIMD4(Float(scene.grates.count), 0, 0, 0)
        for (k, g) in scene.grates.prefix(2).enumerated() {
            p[8 + k] = SIMD4(g.center.x, g.center.y, g.half.x, g.half.y)
            p[10 + k] = SIMD4(Float(g.slots), Float(g.orientation), g.slotWidth, g.pitch)
        }
        let hasFlow = flow != nil && (flow?.width ?? 0) > 1
        p[12] = SIMD4(
            Float(layout == .full8 ? 0 : (layout == .dual4 ? 1 : 2)), phaseRange, baked ? 1 : 0,
            tapDistance)
        p[13] = SIMD4(texelSize.x, texelSize.y, hasFlow ? 1 : 0, aid != nil ? 1 : 0)
        p[14] = SIMD4(potentialRange, speedReference, 0, 0)
        return p
    }

    /// Encodes one frame into `target`; the command buffer is committed.
    func draw(
        to target: MTLTexture, settings: RenderSettings, travel: Float, wait: Bool = false,
        drawable: CAMetalDrawable? = nil
    ) {
        guard installed, let main, let buffer = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        var values = uniforms(
            settings, pixels: SIMD2(Float(target.width), Float(target.height)), travel: travel)
        encoder.setRenderPipelineState(pipeline)
        values.withUnsafeMutableBytes {
            encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0)
        }
        encoder.setFragmentTexture(main, index: 0)
        encoder.setFragmentTexture(flow ?? placeholder, index: 1)
        encoder.setFragmentTexture(aid ?? placeholder, index: 2)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        if let drawable { buffer.present(drawable) }
        buffer.addCompletedHandler { [weak self] b in
            guard let self else { return }
            self.lock.lock()
            self.gpuSeconds += max(0, b.gpuEndTime - b.gpuStartTime)
            self.frames += 1
            self.lock.unlock()
        }
        buffer.commit()
        if wait { buffer.waitUntilCompleted() }
    }

    /// Mean GPU time per frame in milliseconds since the last call.
    func takeGPUTime() -> (milliseconds: Double, frames: Int) {
        lock.lock()
        defer { lock.unlock() }
        let result = (frames > 0 ? gpuSeconds / Double(frames) * 1000 : 0, frames)
        gpuSeconds = 0
        frames = 0
        return result
    }

    /// A still image of the current state, as PNG data.
    func png(settings: RenderSettings, travel: Float, width: Int, height: Int) -> Data? {
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        guard let target = device.makeTexture(descriptor: d) else { return nil }
        draw(to: target, settings: settings, travel: travel, wait: true)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(
            &bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height),
            mipmapLevel: 0)
        for i in stride(from: 0, to: bytes.count, by: 4) { bytes.swapAt(i, i + 2) }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard
            let context = CGContext(
                data: &bytes, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
            let image = context.makeImage()
        else { return nil }
        let rep = NSBitmapImageRep(cgImage: image)
        return rep.representation(using: .png, properties: [:])
    }
}
