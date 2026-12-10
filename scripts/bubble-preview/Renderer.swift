// B2 prototype (air and soap bubbles), not part of the product.
// Pass structure follows the product's light refraction: R0 and R1 draw in one pass on the
// target; R2 composes into a scene texture, copies the area of the layer into a second texture
// with a render pass (never a blit) and draws the bubbles over that copy.
import AppKit
import Metal
import simd

struct FrameConstants {
    var geom = SIMD4<Float>()
    var timing = SIMD4<Float>()
    var m0 = SIMD4<Float>()
    var m1 = SIMD4<Float>()
    var m2 = SIMD4<Float>()
    var m3 = SIMD4<Float>()
    var m4 = SIMD4<Float>()
    var m5 = SIMD4<Float>()
}

final class BubbleRenderer {
    let device: MTLDevice
    let queue: MTLCommandQueue
    private let bgImage: MTLRenderPipelineState
    private let bgRays: MTLRenderPipelineState
    private let bubbleBlend: MTLRenderPipelineState
    private let bubbleFetch1: MTLRenderPipelineState
    private let bubbleFetch2: MTLRenderPipelineState
    private let droplet: MTLRenderPipelineState
    private let copy: MTLRenderPipelineState
    private(set) var background: Background
    private var scene: MTLTexture?
    private var backdrop: MTLTexture?
    private var ring: [MTLBuffer] = []
    private var ringIndex = 0
    private let capacity = 1024
    let inFlight = DispatchSemaphore(value: 3)

    /// Counters of the last encoded frame, for the measurement mode only.
    private(set) var passCount = 0
    private(set) var drawCount = 0
    var instanceBufferBytes: Int { ring.reduce(0) { $0 + $1.length } }

    private let lock = NSLock()
    private var gpuSeconds = 0.0
    private var gpuFrames = 0

    /// Bytes of the textures that exist because of R2.
    var intermediateBytes: Int { (scene?.allocatedSize ?? 0) + (backdrop?.allocatedSize ?? 0) }

    init(background kind: BackgroundKind = .layers) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue()
        else { throw NSError(domain: "BubblePreview", code: 1) }
        self.device = device
        self.queue = queue
        let library = try device.makeLibrary(source: BubbleShader.source, options: nil)
        func pipeline(
            _ vertex: String, _ fragment: String, blend: Bool, mode: Int32? = nil
        ) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: vertex)
            if let mode {
                let values = MTLFunctionConstantValues()
                var m = mode
                values.setConstantValue(&m, type: .int, index: 0)
                d.fragmentFunction = try library.makeFunction(
                    name: fragment, constantValues: values)
            } else {
                d.fragmentFunction = library.makeFunction(name: fragment)
            }
            let a = d.colorAttachments[0]!
            a.pixelFormat = .bgra8Unorm
            a.isBlendingEnabled = blend
            if blend {
                a.sourceRGBBlendFactor = .one
                a.destinationRGBBlendFactor = .oneMinusSourceAlpha
                a.sourceAlphaBlendFactor = .one
                a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try device.makeRenderPipelineState(descriptor: d)
        }
        bgImage = try pipeline("bgVertex", "bgImageFragment", blend: true)
        bgRays = try pipeline("bgVertex", "bgRaysFragment", blend: true)
        bubbleBlend = try pipeline("bubbleVertex", "bubbleFragmentBlend", blend: true)
        bubbleFetch1 = try pipeline("bubbleVertex", "bubbleFragmentFetch", blend: false, mode: 1)
        bubbleFetch2 = try pipeline("bubbleVertex", "bubbleFragmentFetch", blend: false, mode: 2)
        droplet = try pipeline("dropletVertex", "dropletFragment", blend: true)
        copy = try pipeline("copyVertex", "copyFragment", blend: false)
        background = Backgrounds.make(kind, device: device, custom: nil)
        for _ in 0..<3 {
            ring.append(
                device.makeBuffer(
                    length: capacity * 64 + capacity * 16, options: .storageModeShared)!)
        }
    }

    func setBackground(_ kind: BackgroundKind, custom: MTLTexture?) {
        background = Backgrounds.make(kind, device: device, custom: custom)
    }

    func takeGPU() -> (seconds: Double, frames: Int) {
        lock.lock()
        defer { lock.unlock() }
        let r = (gpuSeconds, gpuFrames)
        gpuSeconds = 0
        gpuFrames = 0
        return r
    }

    // MARK: Geometry

    static func crop(output: SIMD2<Float>) -> SIMD2<Float> {
        let canvas = Params.canvas
        let canvasAspect = Float(canvas.x / canvas.y)
        let aspect = output.x / output.y
        return aspect > canvasAspect
            ? SIMD2(1, canvasAspect / aspect) : SIMD2(aspect / canvasAspect, 1)
    }

    static func constants(_ p: Params, time: Double, output: SIMD2<Float>) -> FrameConstants {
        let canvas = Params.canvas
        let crop = crop(output: output)
        var c = FrameConstants()
        c.geom = SIMD4(Float(canvas.x), Float(canvas.y), crop.x, crop.y)
        c.timing = SIMD4(output.x / (Float(canvas.x) * crop.x), Float(time), output.x, output.y)
        c.m0 = SIMD4(Float(p.bodyOpacity), Float(p.rimStrength), Float(p.rimPower), Float(p.glow))
        c.m1 = SIMD4(Float(p.tintR), Float(p.tintG), Float(p.tintB), Float(p.tintAmount))
        c.m2 = SIMD4(
            Float(p.keyLight), Float(p.fillLight), Float(p.highlightSize), Float(p.counterLight))
        c.m3 = SIMD4(
            Float(p.film), Float(p.filmGain), Float(p.filmThickness), Float(p.filmGradient))
        c.m4 = SIMD4(
            Float(p.refractStrength), Float(p.refractSign), Float(p.spatial), Float(p.darkRing))
        c.m5 = SIMD4(Float(p.darkWidth), 0, 0, 0)
        return c
    }

    /// Output pixel rectangle of the area the bubbles reach, with the largest lens offset.
    static func area(_ frame: BubbleFrame, output: SIMD2<Float>, crop: SIMD2<Float>) -> (
        x: Int, y: Int, w: Int, h: Int
    )? {
        guard !frame.bubbles.isEmpty else { return nil }
        let canvas = Params.canvas
        var low = SIMD2<Float>(repeating: .greatestFiniteMagnitude)
        var high = -low
        for b in frame.bubbles {
            let reach = b.a.z * 3.5
            low = simd_min(low, SIMD2(b.a.x - reach, b.a.y - reach))
            high = simd_max(high, SIMD2(b.a.x + reach, b.a.y + reach))
        }
        func pixel(_ c: SIMD2<Float>) -> SIMD2<Float> {
            let ndc = SIMD2(
                (c.x / Float(canvas.x) * 2 - 1) / crop.x, -(c.y / Float(canvas.y) * 2 - 1) / crop.y)
            return SIMD2((ndc.x * 0.5 + 0.5) * output.x, (0.5 - ndc.y * 0.5) * output.y)
        }
        let a = pixel(low)
        let b = pixel(high)
        let x0 = max(0, Int(simd_min(a, b).x.rounded(.down)))
        let y0 = max(0, Int(simd_min(a, b).y.rounded(.down)))
        let x1 = min(Int(output.x), Int(simd_max(a, b).x.rounded(.up)))
        let y1 = min(Int(output.y), Int(simd_max(a, b).y.rounded(.up)))
        guard x1 > x0, y1 > y0 else { return nil }
        return (x0, y0, x1 - x0, y1 - y0)
    }

    // MARK: Textures of R2

    private func ensureTextures(_ width: Int, _ height: Int) -> Bool {
        if let s = scene, s.width == width, s.height == height, backdrop != nil { return true }
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        d.storageMode = .private
        d.usage = [.renderTarget, .shaderRead]
        scene = device.makeTexture(descriptor: d)
        backdrop = device.makeTexture(descriptor: d)
        return scene != nil && backdrop != nil
    }

    /// Frees the R2 textures (mode change, closing).
    func releaseIntermediates() {
        scene = nil
        backdrop = nil
    }

    // MARK: Encoding

    private func drawBackground(_ e: MTLRenderCommandEncoder, _ k: inout FrameConstants) {
        e.setVertexBytes(&k, length: MemoryLayout<FrameConstants>.stride, index: 0)
        e.setFragmentBytes(&k, length: MemoryLayout<FrameConstants>.stride, index: 0)
        e.setRenderPipelineState(bgImage)
        e.setFragmentTexture(background.base, index: 0)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        drawCount += 1
        if let overlay = background.overlay {
            e.setFragmentTexture(overlay, index: 0)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            drawCount += 1
        }
        if background.rays {
            e.setRenderPipelineState(bgRays)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            drawCount += 1
        }
    }

    private func drawBubbles(
        _ e: MTLRenderCommandEncoder, _ frame: BubbleFrame, _ k: inout FrameConstants,
        pipeline: MTLRenderPipelineState, backdrop: MTLTexture?, buffer: MTLBuffer
    ) {
        e.setVertexBytes(&k, length: MemoryLayout<FrameConstants>.stride, index: 0)
        e.setFragmentBytes(&k, length: MemoryLayout<FrameConstants>.stride, index: 0)
        if !frame.bubbles.isEmpty {
            e.setRenderPipelineState(pipeline)
            if let backdrop { e.setFragmentTexture(backdrop, index: 0) }
            e.setVertexBuffer(buffer, offset: 0, index: 1)
            e.drawPrimitives(
                type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                instanceCount: frame.bubbles.count)
            drawCount += 1
        }
        if !frame.droplets.isEmpty {
            e.setRenderPipelineState(droplet)
            e.setVertexBuffer(buffer, offset: capacity * 64, index: 1)
            e.drawPrimitives(
                type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                instanceCount: frame.droplets.count)
            drawCount += 1
        }
    }

    /// Encodes one frame into `target`. Returns false when the frame needs a fallback.
    @discardableResult
    func encode(
        into target: MTLTexture, command: MTLCommandBuffer, params p: Params, frame f: BubbleFrame,
        time: Double
    ) -> Bool {
        passCount = 0
        drawCount = 0
        let output = SIMD2(Float(target.width), Float(target.height))
        var k = Self.constants(p, time: time, output: output)
        let crop = SIMD2(k.geom.z, k.geom.w)
        // Instances into the next buffer of the ring.
        let buffer = ring[ringIndex]
        ringIndex = (ringIndex + 1) % ring.count
        let count = min(capacity, f.bubbles.count)
        f.bubbles.prefix(count).withUnsafeBytes {
            if count > 0 {
                buffer.contents().copyMemory(from: $0.baseAddress!, byteCount: count * 64)
            }
        }
        let dcount = min(capacity, f.droplets.count)
        f.droplets.prefix(dcount).withUnsafeBytes {
            if dcount > 0 {
                (buffer.contents() + capacity * 64).copyMemory(
                    from: $0.baseAddress!, byteCount: dcount * 16)
            }
        }
        var frame = f
        if frame.bubbles.count > count { frame.bubbles.removeLast(frame.bubbles.count - count) }
        if frame.droplets.count > dcount {
            frame.droplets.removeLast(frame.droplets.count - dcount)
        }

        var mode = p.refractMode
        var area: (x: Int, y: Int, w: Int, h: Int)?
        if mode == 2 {
            area = Self.area(frame, output: output, crop: crop)
            if area == nil || !ensureTextures(target.width, target.height) { mode = 0 }
        }
        if mode != 2 { releaseIntermediates() }

        let clear = MTLClearColorMake(0, 0, 0, 1)
        func pass(
            _ texture: MTLTexture, load: MTLLoadAction
        ) -> MTLRenderPassDescriptor {
            let d = MTLRenderPassDescriptor()
            d.colorAttachments[0].texture = texture
            d.colorAttachments[0].loadAction = load
            d.colorAttachments[0].clearColor = clear
            d.colorAttachments[0].storeAction = .store
            return d
        }

        if mode == 2, let scene, let backdrop, let area {
            // 1. Everything below the bubbles into the scene texture.
            guard let e1 = command.makeRenderCommandEncoder(descriptor: pass(scene, load: .clear))
            else { return false }
            drawBackground(e1, &k)
            e1.endEncoding()
            // 2. Copy of the area, as a render pass.
            let copyPass = pass(backdrop, load: .load)
            guard let e2 = command.makeRenderCommandEncoder(descriptor: copyPass) else {
                return false
            }
            e2.setRenderPipelineState(copy)
            e2.setFragmentTexture(scene, index: 0)
            e2.setScissorRect(MTLScissorRect(x: area.x, y: area.y, width: area.w, height: area.h))
            e2.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e2.endEncoding()
            // 3. The bubbles over the scene, reading the copy.
            guard let e3 = command.makeRenderCommandEncoder(descriptor: pass(scene, load: .load))
            else { return false }
            drawBubbles(e3, frame, &k, pipeline: bubbleFetch2, backdrop: backdrop, buffer: buffer)
            e3.endEncoding()
            // 4. The scene into the target.
            guard let e4 = command.makeRenderCommandEncoder(descriptor: pass(target, load: .clear))
            else { return false }
            e4.setRenderPipelineState(copy)
            e4.setFragmentTexture(scene, index: 0)
            e4.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e4.endEncoding()
            passCount = 4
            drawCount += 2  // the two copies; the scene and bubble draws are counted above
            return true
        }
        passCount = 1
        guard let e = command.makeRenderCommandEncoder(descriptor: pass(target, load: .clear))
        else { return false }
        drawBackground(e, &k)
        if mode == 1 {
            drawBubbles(
                e, frame, &k, pipeline: bubbleFetch1, backdrop: background.base, buffer: buffer)
        } else {
            drawBubbles(e, frame, &k, pipeline: bubbleBlend, backdrop: nil, buffer: buffer)
        }
        e.endEncoding()
        return true
    }

    /// Submits a frame to a drawable and records the GPU time.
    func draw(drawable: CAMetalDrawable, params: Params, frame: BubbleFrame, time: Double) {
        guard inFlight.wait(timeout: .now()) == .success else { return }
        guard let command = queue.makeCommandBuffer() else {
            inFlight.signal()
            return
        }
        encode(into: drawable.texture, command: command, params: params, frame: frame, time: time)
        let sem = inFlight
        command.addCompletedHandler { [weak self] b in
            sem.signal()
            guard let self else { return }
            self.lock.lock()
            self.gpuSeconds += b.gpuEndTime - b.gpuStartTime
            self.gpuFrames += 1
            self.lock.unlock()
        }
        command.present(drawable)
        command.commit()
    }

    /// Measurement: renders into an ordinary texture at a fixed size and records the GPU time.
    func drawOffscreen(
        target: MTLTexture, params: Params, frame: BubbleFrame, time: Double
    ) -> (encodeSeconds: Double, ok: Bool) {
        inFlight.wait()
        let started = CACurrentMediaTime()
        guard let command = queue.makeCommandBuffer() else {
            inFlight.signal()
            return (0, false)
        }
        encode(into: target, command: command, params: params, frame: frame, time: time)
        let sem = inFlight
        command.addCompletedHandler { [weak self] b in
            sem.signal()
            guard let self else { return }
            self.lock.lock()
            self.gpuSeconds += b.gpuEndTime - b.gpuStartTime
            self.gpuFrames += 1
            self.gpuMax = max(self.gpuMax, b.gpuEndTime - b.gpuStartTime)
            self.gpuSamples.append(b.gpuEndTime - b.gpuStartTime)
            self.lock.unlock()
        }
        command.commit()
        return (CACurrentMediaTime() - started, true)
    }

    private var gpuMax = 0.0
    var gpuSamples: [Double] = []
    func resetGPUSamples() {
        lock.lock()
        gpuSamples = []
        gpuSeconds = 0
        gpuFrames = 0
        gpuMax = 0
        lock.unlock()
    }
    func gpuSnapshot() -> [Double] {
        lock.lock()
        defer { lock.unlock() }
        return gpuSamples
    }

    /// A still image for tests and documentation.
    func png(
        params: Params, time: Double, forced: [BubbleKey: Double] = [:], width: Int, height: Int
    )
        -> Data?
    {
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: d),
            let command = queue.makeCommandBuffer()
        else { return nil }
        let frame = BubbleModel.frame(params, time: time, forced: forced)
        encode(into: texture, command: command, params: params, frame: frame, time: time)
        command.commit()
        command.waitUntilCompleted()
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(
            &pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height),
            mipmapLevel: 0)
        for i in stride(from: 0, to: pixels.count, by: 4) { pixels.swapAt(i, i + 2) }
        guard
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: width * 4, bitsPerPixel: 32)
        else { return nil }
        pixels.withUnsafeBytes {
            rep.bitmapData!.update(
                from: $0.bindMemory(to: UInt8.self).baseAddress!, count: pixels.count)
        }
        return rep.representation(using: .png, properties: [:])
    }
}
