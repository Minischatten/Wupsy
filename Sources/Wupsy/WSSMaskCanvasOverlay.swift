import AppKit
import MetalKit

// Editor-only pass. CPU bytes reach a private texture through ordered GPU blits;
// no texture sampled by an in-flight frame is overwritten by the CPU.
@MainActor final class WSSMaskCanvasOverlay {
    private let pipeline: MTLRenderPipelineState
    private let sampler: MTLSamplerState
    private var texture: MTLTexture?
    private var whiteTexture: MTLTexture?
    private var queueID: ObjectIdentifier?
    private var pending: CGRect?
    private var fullUpload = true
    init(device: MTLDevice) throws {
        let library = try device.makeLibrary(
            source: WSSStaticResources.shader + WSSFogRenderer.verticalEnvelopeShader + """
                fragment float4 maskOverlay(ImageVertex v [[stage_in]],
                    constant ImageTransform &t [[buffer(0)]], constant float4 &color [[buffer(1)]],
                    constant float2 &fogEnvelope [[buffer(2)]],
                    constant float &stripes [[buffer(3)]],
                    texture2d<float> mask [[texture(0)]], sampler filtering [[sampler(0)]]) {
                    float amount = mask.sample(filtering, v.uv * t.sampling.xy).r * color.a;
                    if (fogEnvelope.x > 0) {
                        amount *= fogVerticalEnvelope(
                            1.0 - v.uv.y, fogEnvelope.x, fogEnvelope.y, min(fogEnvelope.x, 1.0));
                    }
                    // The drain opening is striped, so that it differs from the material
                    // area by pattern and brightness, not only by hue.
                    if (stripes > 0.5) {
                        amount *= fract((v.position.x + v.position.y) / 12.0) < 0.5 ? 1.0 : 0.4;
                    }
                    return float4(color.rgb * amount, amount);
                }
                """, options: nil)
        let p = MTLRenderPipelineDescriptor()
        p.vertexFunction = library.makeFunction(name: "imageQuad")
        p.fragmentFunction = library.makeFunction(name: "maskOverlay")
        let c = p.colorAttachments[0]!
        c.pixelFormat = .bgra8Unorm
        c.isBlendingEnabled = true
        c.sourceRGBBlendFactor = .one
        c.destinationRGBBlendFactor = .oneMinusSourceAlpha
        c.sourceAlphaBlendFactor = .one
        c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipeline = try device.makeRenderPipelineState(descriptor: p)
        let s = MTLSamplerDescriptor()
        s.minFilter = .linear
        s.magFilter = .linear
        s.sAddressMode = .clampToEdge
        s.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: s) else {
            throw WSSMaskError.invalid
        }
        self.sampler = sampler
    }
    func invalidate(region: CGRect?) {
        if let region {
            pending = pending.map { $0.union(region) } ?? region
        } else {
            fullUpload = true
        }
    }
    func encode(
        session: WSSMaskCanvasSession, scene: CGSize, command: MTLCommandBuffer,
        descriptor: MTLRenderPassDescriptor
    ) throws {
        guard session.showsMask, let geometry = session.geometry else {
            texture = nil
            fullUpload = true
            return
        }
        let mask: MTLTexture
        if let bitmap = session.overlayBitmap, let pixels = session.pixels {
            mask = try upload(bitmap: bitmap, pixels: pixels, command: command)
        } else {
            texture = nil
            fullUpload = true
            guard session.virtualFogMaskTarget != nil else { return }
            mask = try whiteMask(device: command.device)
        }
        descriptor.colorAttachments[0].loadAction = .load
        guard let encoder = command.makeRenderCommandEncoder(descriptor: descriptor) else {
            throw WSSMaskError.invalid
        }
        defer { encoder.endEncoding() }
        let t = geometry.transform
        var u = WSSStaticResources.Uniforms(
            horizontal: SIMD4(
                t.axisX.x, t.axisY.x, t.center.x - Float(scene.width) / 2, Float(scene.width)),
            vertical: SIMD4(
                t.axisX.y, t.axisY.y, t.center.y - Float(scene.height) / 2, Float(scene.height)),
            sampling: SIMD4(geometry.uvScale.x, geometry.uvScale.y, 1, 0))
        let drain = session.paintsDrain
        var tint = drain ? SIMD4<Float>(1, 0.42, 0.05, 0.75) : WSSEditorOverlayAccent.selected.rgba
        var stripes: Float = drain ? 1 : 0
        var fogEnvelope = session.fogOverlayEnvelope
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&u, length: MemoryLayout.size(ofValue: u), index: 0)
        encoder.setFragmentBytes(&u, length: MemoryLayout.size(ofValue: u), index: 0)
        encoder.setFragmentBytes(&tint, length: MemoryLayout.size(ofValue: tint), index: 1)
        encoder.setFragmentBytes(
            &fogEnvelope, length: MemoryLayout.size(ofValue: fogEnvelope), index: 2)
        encoder.setFragmentBytes(&stripes, length: MemoryLayout<Float>.stride, index: 3)
        encoder.setFragmentTexture(mask, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    private func whiteMask(device: MTLDevice) throws -> MTLTexture {
        if let whiteTexture { return whiteTexture }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: 1, height: 1, mipmapped: false)
        descriptor.storageMode = .shared
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw WSSMaskError.invalid
        }
        var white: UInt8 = 255
        texture.replace(
            region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0,
            withBytes: &white, bytesPerRow: 1)
        whiteTexture = texture
        return texture
    }

    private func upload(bitmap: WSSMaskBitmap, pixels: Data, command: MTLCommandBuffer) throws
        -> MTLTexture
    {
        let queue = ObjectIdentifier(command.commandQueue)
        if texture?.width != bitmap.width || texture?.height != bitmap.height || queueID != queue {
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .r8Unorm, width: bitmap.width, height: bitmap.height, mipmapped: false)
            d.storageMode = .private
            d.usage = .shaderRead
            texture = command.device.makeTexture(descriptor: d)
            queueID = queue
            fullUpload = true
        }
        guard let texture else { throw WSSMaskError.invalid }
        let bounds = CGRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height)
        if let region = (fullUpload ? bounds : pending)?.intersection(bounds), !region.isEmpty {
            let x = Int(region.minX)
            let y = Int(region.minY)
            let w = Int(region.width)
            let h = Int(region.height)
            let stride = (w + 255) / 256 * 256
            guard
                let buffer = command.device.makeBuffer(
                    length: stride * h, options: .storageModeShared),
                let blit = command.makeBlitCommandEncoder()
            else { throw WSSMaskError.invalid }
            pixels.withUnsafeBytes { raw in
                for row in 0..<h {
                    memcpy(
                        buffer.contents().advanced(by: row * stride),
                        raw.baseAddress!.advanced(by: (y + row) * bitmap.width + x), w)
                }
            }
            blit.copy(
                from: buffer, sourceOffset: 0, sourceBytesPerRow: stride,
                sourceBytesPerImage: stride * h,
                sourceSize: MTLSize(width: w, height: h, depth: 1), to: texture,
                destinationSlice: 0, destinationLevel: 0,
                destinationOrigin: MTLOrigin(x: x, y: y, z: 0))
            blit.endEncoding()
            pending = nil
            fullUpload = false
        }
        return texture
    }
}

@MainActor final class WSSMaskCanvasOutline: NSView {
    weak var session: WSSMaskCanvasSession?
    var sceneSize = CGSize.zero
    var imageOrigin = CGPoint.zero
    var zoom: CGFloat = 1
    var cursor: SIMD2<Float>?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let session, session.showsMask, let geometry = session.geometry else { return }
        func path(_ points: [SIMD2<Float>]) -> NSBezierPath {
            let result = NSBezierPath()
            for (index, scene) in points.enumerated() {
                let point = WSSCanvasGeometry.viewportPoint(
                    scene, origin: imageOrigin, zoom: zoom, height: sceneSize.height)
                if index == 0 { result.move(to: point) } else { result.line(to: point) }
            }
            if !points.isEmpty { result.close() }
            return result
        }
        let t = geometry.transform
        let contour = path(
            [SIMD2(-0.5, -0.5), SIMD2(0.5, -0.5), SIMD2(0.5, 0.5), SIMD2(-0.5, 0.5)].map(t.point))
        // The transform frame of an empty shape takes the contour's place.
        let framed = session.loaded.map { session.showsShapeFrame($0.resolved.target.layerID) }
        if framed != true {
            NSColor.black.withAlphaComponent(0.75).setStroke()
            contour.lineWidth = 3
            contour.stroke()
            NSColor.white.withAlphaComponent(0.85).setStroke()
            contour.lineWidth = 1
            contour.stroke()
        }
        if session.brushEnabled, let cursor {
            let ring = path(session.brushFootprint(at: cursor))
            NSColor.black.setStroke()
            ring.lineWidth = 3
            ring.stroke()
            NSColor.white.setStroke()
            ring.lineWidth = 1
            ring.stroke()
        }
    }
}
