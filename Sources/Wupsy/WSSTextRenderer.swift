import Foundation
import Metal
import simd

/// Draws prepared texts. All displays and previews of a device share its pipelines.
final class WSSTextRenderer: @unchecked Sendable {
    typealias Variant = WSSMusicNotesReliefDemand.Variant

    /// What the layers of a scene need besides their fields.
    struct Demand: Equatable {
        var variants: Set<Variant> = []
        var hammered = false
        var pictures: Set<WSSAssetID> = []

        init(scene: WSSScene) {
            self.init(
                scene.layers.compactMap { if case .text(let layer) = $0 { layer } else { nil } })
        }

        init(_ layers: [WSSTextLayer]) {
            for layer in layers where layer.drawsText {
                variants.insert(Self.variant(layer))
                hammered = hammered || layer.activePattern?.kind == .hammered
                if let picture = layer.patternPicture { pictures.insert(picture) }
            }
        }

        static func variant(_ layer: WSSTextLayer) -> Variant {
            Variant(
                textured: layer.activeSurface != nil, patterned: layer.activePattern != nil,
                pictured: layer.activePattern?.kind == .custom)
        }
    }

    fileprivate struct Pipelines {
        let both, shadow, face, groupShadow, groupFace: MTLRenderPipelineState
    }

    fileprivate struct Uniforms {
        /// The first six match the notes.
        var edge = SIMD4<Float>.zero
        var light = SIMD4<Float>.zero
        var material = SIMD4<Float>.zero
        var shadow = SIMD4<Float>.zero
        var pattern = SIMD4<Float>.zero
        var patternAxis = SIMD4<Float>.zero
        var color = SIMD4<Float>.zero
        var canvas = SIMD4<Float>.zero
        var window = SIMD4<Float>(1, 1, 0, 0)
        var frame = SIMD4<Float>.zero
        var areas = SIMD4<Float>.zero
        var line = SIMD4<Float>.zero
        var region = SIMD4<Float>.zero
        var fade = SIMD4<Float>.zero
        var gradient = WSSColorGradient.Uniforms()
        var image = WSSMusicNotesRenderer.SurfaceUniforms()
    }

    enum Order {
        /// One character after the other, each with its shadow.
        case notes
        /// All shadows of a text below all its characters, one copy after the other.
        case shadowsFirst
        /// Drawn apart and laid over the scene with one opacity.
        case group
    }

    /// One text at one moment.
    struct Drawing {
        fileprivate var uniforms: Uniforms
        fileprivate let frame: WSSTextFrame
        fileprivate let pipelines: Pipelines
        fileprivate let image: WSSStaticResources.Image?
        fileprivate let tile: MTLTexture?
        /// Pixels per font size at the largest place along a path.
        fileprivate let pixelsPerEm: Float
        /// Pixels of the output: origin and size.
        let area: SIMD4<Int>
        let order: Order
        fileprivate var group: WSSTextGroupPool.Lease?
    }

    private let device: MTLDevice
    private let lock = NSLock()
    private var pipelines: [Variant: Pipelines] = [:]
    private var tile: WSSReliefTile?
    private var composite: MTLRenderPipelineState?
    private let nearest, unordered: MTLDepthStencilState
    private let plain: MTLSamplerState
    private let empty: MTLTexture
    let groups: WSSTextGroupPool

    private struct Weak { weak var value: WSSTextRenderer? }
    private static let sharing = NSLock()
    nonisolated(unsafe) private static var live: [UInt64: Weak] = [:]

    static func shared(device: MTLDevice) throws -> WSSTextRenderer {
        try sharing.withLock {
            if let ready = live[device.registryID]?.value { return ready }
            let made = try WSSTextRenderer(device: device)
            live[device.registryID] = Weak(value: made)
            return made
        }
    }

    static func isReady(for layer: WSSTextLayer, device: MTLDevice) -> Bool {
        let renderer = sharing.withLock { live[device.registryID]?.value }
        return renderer?.isReady(for: Demand([layer])) ?? false
    }

    private init(device: MTLDevice) throws {
        self.device = device
        groups = WSSTextGroupPool(device: device)
        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .less
        depth.isDepthWriteEnabled = true
        let nearest = device.makeDepthStencilState(descriptor: depth)
        depth.depthCompareFunction = .always
        depth.isDepthWriteEnabled = false
        let pixel = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        guard let nearest, let unordered = device.makeDepthStencilState(descriptor: depth),
            let plain = device.makeSamplerState(descriptor: MTLSamplerDescriptor()),
            let empty = device.makeTexture(descriptor: pixel)
        else { throw WSSSceneError.preparationFailed("text renderer") }
        self.nearest = nearest
        self.unordered = unordered
        self.plain = plain
        self.empty = empty
    }

    /// Bytes of the hammered pattern, if a text uses it.
    var tileBytes: Int { lock.withLock { tile?.texture.allocatedSize ?? 0 } }

    func isReady(for demand: Demand) -> Bool {
        lock.withLock {
            demand.variants.allSatisfy { pipelines[$0] != nil } && (tile != nil || !demand.hammered)
        }
    }

    /// Builds missing pipelines. Never on the main thread.
    func prepare(_ demand: Demand) throws {
        for variant in demand.variants where lock.withLock({ pipelines[variant] }) == nil {
            try Task.checkCancellation()
            let made = try makePipelines(variant)
            lock.withLock { pipelines[variant] = made }
        }
        if demand.hammered, lock.withLock({ tile }) == nil {
            let made = try WSSReliefTile.hammered(device: device)
            lock.withLock { tile = made }
        }
    }

    private static func blend(_ attachment: MTLRenderPipelineColorAttachmentDescriptor) {
        attachment.pixelFormat = .bgra8Unorm
        attachment.isBlendingEnabled = true
        attachment.sourceRGBBlendFactor = .one
        attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
    }

    private func makePipelines(_ variant: Variant) throws -> Pipelines {
        let library = try device.makeLibrary(
            source: WSSTextShader.source(
                textured: variant.textured, patterned: variant.patterned,
                pictured: variant.pictured), options: nil)
        func pipeline(_ name: String, group: Bool = false) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "textVertex")
            descriptor.fragmentFunction = library.makeFunction(name: name)
            Self.blend(descriptor.colorAttachments[0])
            if group {
                let shadow = descriptor.colorAttachments[1]!
                descriptor.depthAttachmentPixelFormat = .depth32Float
                shadow.pixelFormat = .r8Unorm
                if name == "textGroupShadow" {
                    descriptor.colorAttachments[0].writeMask = []
                    shadow.isBlendingEnabled = true
                    shadow.rgbBlendOperation = .max
                    shadow.alphaBlendOperation = .max
                } else {
                    shadow.writeMask = []
                }
            }
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        if lock.withLock({ composite }) == nil {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "textGroupVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "textGroupColor")
            Self.blend(descriptor.colorAttachments[0])
            let made = try device.makeRenderPipelineState(descriptor: descriptor)
            lock.withLock { composite = made }
        }
        return try Pipelines(
            both: pipeline("textBoth"), shadow: pipeline("textShadow"),
            face: pipeline("textFace"), groupShadow: pipeline("textGroupShadow", group: true),
            groupFace: pipeline("textGroupFace", group: true))
    }

    // MARK: Drawing

    static func order(_ layer: WSSTextLayer) -> Order {
        if layer.motion.arrangement == .characters { return .notes }
        let relief = layer.activeRelief
        // Without shadow and outline the parts of a text never lie over each other.
        let overlaps = relief?.activeShadow != nil || (relief?.outlineWidth ?? 0) > 0
        return layer.text.opacity < 1 && overlaps ? .group : .shadowsFirst
    }

    /// Places the text. Nil if nothing of it is on the output.
    func drawing(
        _ layer: WSSTextLayer, text: WSSTextPrepared, canvas: SIMD2<Float>, crop: SIMD2<Float>,
        output: SIMD2<Int>, time: Double, images: [WSSAssetID: WSSStaticResources.Image],
        pictures: [WSSAssetID: WSSReliefTile]
    ) throws -> Drawing? {
        guard layer.drawsText, let setting = text.settings.first else { return nil }
        let (ready, hammered) = lock.withLock {
            (pipelines[Demand.variant(layer)], self.tile?.texture)
        }
        guard let ready else { throw WSSSceneError.invalid("missing text pipelines") }
        let relief = layer.activeRelief
        let motion = layer.motion
        let shadow = relief?.activeShadow
        var uniforms = Uniforms()
        var far: Float = 0
        if let relief {
            let angle = Float(relief.light.direction) * .pi / 180
            let light = SIMD2(cos(angle), -sin(angle))
            uniforms.edge = SIMD4(
                relief.profile.shaderIndex,
                Float(relief.edgeWidth(stroke: Double(text.strokes.stroke))),
                Float(relief.height), Float(relief.outlineWidth))
            uniforms.light = SIMD4(
                light.x, light.y, Float(relief.light.intensity), Float(relief.light.reflection))
            uniforms.material = SIMD4(Float(relief.metallic), Float(relief.gloss), 0, 0)
            if let shadow {
                let offset = -light * Float(shadow.distance)
                uniforms.shadow = SIMD4(
                    offset.x, offset.y, Float(shadow.softness), Float(shadow.opacity))
                far = simd_length(offset)
            }
            if let pattern = layer.activePattern {
                (uniforms.pattern, uniforms.patternAxis) = pattern.uniforms
            }
        }
        let color = layer.text.color
        uniforms.color = SIMD4(color.red, color.green, color.blue, layer.text.opacity)
        uniforms.canvas = SIMD4(canvas.x, canvas.y, crop.x, crop.y)
        let frame = setting.frame
        uniforms.frame = SIMD4(
            Float(frame.midX), Float(frame.midY), Float(frame.width), Float(frame.height))
        let single = motion.arrangement == .characters
        uniforms.areas = SIMD4(
            !single && relief?.patternArea == .text ? 1 : 0,
            !single && layer.surfaceArea == .text ? 1 : 0, single ? 0 : 1, relief == nil ? 1 : 0)
        let region = layer.region
        uniforms.region = SIMD4(
            region.x, canvas.y - region.y - region.height, region.width, region.height)
        let unitsPerPixel = canvas.x * crop.x / Float(output.x)
        uniforms.fade = SIMD4(
            single || motion.arrangement == .copies ? layer.text.size * WSSTextFrame.fadeWidth : 0,
            max(1, unitsPerPixel), !single && layer.gradientArea == .text ? 1 : 0, 0)
        if let gradient = layer.gradient { uniforms.gradient = gradient.uniforms }

        let reach = uniforms.edge.w + uniforms.shadow.z + 0.05
        let placed = try WSSTextFrame(
            layer, text: text, canvasHeight: canvas.y, reach: reach + far, time: time)
        uniforms.line = SIMD4(placed.lineStart, placed.lineStep, Float(placed.line.count), 0)
        guard let bounds = placed.bounds(reach: reach + far, shadow: far),
            let area = Self.area(bounds, canvas: canvas, crop: crop, output: output)
        else { return nil }

        var image: WSSStaticResources.Image?
        if let surface = layer.activeSurface {
            image = images[WSSAssetID(value: surface.image.asset)]
            guard image != nil else { throw WSSSceneError.invalid("missing text surface") }
            uniforms.image = .init(surface)
        }
        var tile: MTLTexture?
        switch layer.activePattern?.kind {
        case .hammered: tile = hammered
        case .custom: tile = layer.patternPicture.flatMap { pictures[$0]?.texture }
        default: break
        }
        return Drawing(
            uniforms: uniforms, frame: placed, pipelines: ready, image: image, tile: tile,
            pixelsPerEm: (placed.line.lazy.map(\.w).max() ?? 0) / unitsPerPixel, area: area,
            order: Self.order(layer))
    }

    private static func area(
        _ bounds: (low: SIMD2<Float>, high: SIMD2<Float>), canvas: SIMD2<Float>,
        crop: SIMD2<Float>, output: SIMD2<Int>
    ) -> SIMD4<Int>? {
        let extent = SIMD2<Float>(output)
        func pixel(_ place: SIMD2<Float>) -> SIMD2<Float> {
            ((place / canvas * 2 - 1) / crop + 1) / 2 * extent
        }
        let low = simd_clamp(pixel(bounds.low), .zero, extent)
        let high = simd_clamp(pixel(bounds.high), .zero, extent)
        let start = SIMD2(Int(low.x), Int(low.y))
        let end = SIMD2(Int(high.x.rounded(.up)), Int(high.y.rounded(.up)))
        guard end.x > start.x, end.y > start.y else { return nil }
        return SIMD4(start.x, start.y, end.x - start.x, end.y - start.y)
    }

    /// Draws a text of the order `group` apart, before the encoder of the scene starts.
    func encodeGroup(
        _ drawing: inout Drawing, output: SIMD2<Int>, animated: Bool, command: MTLCommandBuffer
    ) throws {
        guard drawing.order == .group else { return }
        let area = drawing.area
        let lease = try groups.acquire(width: area.z, height: area.w, keeps: animated)
        let pass = MTLRenderPassDescriptor()
        for (index, texture) in [lease.color, lease.shadow].enumerated() {
            let attachment = pass.colorAttachments[index]!
            attachment.texture = texture
            attachment.loadAction = .clear
            attachment.clearColor = MTLClearColorMake(0, 0, 0, 0)
            attachment.storeAction = .store
        }
        pass.depthAttachment.texture = lease.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else {
            throw WSSSceneError.invalid("text group encoder")
        }
        encoder.setCullMode(.none)
        encoder.setViewport(
            MTLViewport(
                originX: 0, originY: 0, width: Double(area.z), height: Double(area.w), znear: 0,
                zfar: 1))
        let extent = SIMD2<Float>(output)
        let size = SIMD2(Float(area.z), Float(area.w))
        let origin = SIMD2(Float(area.x), Float(area.y))
        let offset = (extent - 2 * origin) / size - 1
        drawing.uniforms.window = SIMD4(
            extent.x / size.x, extent.y / size.y, offset.x, -offset.y)
        if drawing.uniforms.shadow.w > 0 {
            encoder.setDepthStencilState(unordered)
            draw(drawing, drawing.pipelines.groupShadow, encoder)
        }
        encoder.setDepthStencilState(nearest)
        draw(drawing, drawing.pipelines.groupFace, encoder)
        encoder.endEncoding()
        // The textures return when the frame is done, or when its command is dropped.
        command.addCompletedHandler { _ in withExtendedLifetime(lease) {} }
        drawing.group = lease
    }

    func encode(_ drawing: Drawing, output: SIMD2<Int>, encoder: MTLRenderCommandEncoder) {
        switch drawing.order {
        case .notes:
            draw(drawing, drawing.pipelines.both, encoder)
        case .shadowsFirst:
            for copy in drawing.frame.copies {
                if drawing.uniforms.shadow.w > 0 {
                    draw(drawing, drawing.pipelines.shadow, encoder, runs: copy)
                }
                draw(drawing, drawing.pipelines.face, encoder, runs: copy)
            }
        case .group:
            guard let group = drawing.group, let composite = lock.withLock({ composite }) else {
                assertionFailure("Text group was not drawn")
                return
            }
            let area = drawing.area
            let scale = SIMD2<Float>(2, -2) / SIMD2<Float>(output)
            var window = SIMD4(
                Float(area.x) * scale.x - 1, Float(area.y) * scale.y + 1,
                Float(area.z) * scale.x, Float(area.w) * scale.y)
            var opacity = drawing.uniforms.color.w
            var origin = SIMD2(UInt32(area.x), UInt32(area.y))
            encoder.setRenderPipelineState(composite)
            encoder.setVertexBytes(&window, length: MemoryLayout.stride(ofValue: window), index: 0)
            encoder.setFragmentBytes(
                &opacity, length: MemoryLayout.stride(ofValue: opacity), index: 0)
            encoder.setFragmentBytes(
                &origin, length: MemoryLayout.stride(ofValue: origin), index: 1)
            encoder.setFragmentTexture(group.color, index: 0)
            encoder.setFragmentTexture(group.shadow, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
    }

    private func draw(
        _ drawing: Drawing, _ pipeline: MTLRenderPipelineState,
        _ encoder: MTLRenderCommandEncoder, runs: Range<Int>? = nil
    ) {
        var uniforms = drawing.uniforms
        let length = MemoryLayout<Uniforms>.stride
        let frame = drawing.frame
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&uniforms, length: length, index: 5)
        encoder.setFragmentBytes(&uniforms, length: length, index: 5)
        bind(frame.line.isEmpty ? [.zero, .zero] : frame.line, index: 2, encoder)
        bind(frame.visible.isEmpty ? [1, 1] : frame.visible, index: 4, encoder)
        encoder.setFragmentTexture(drawing.tile ?? empty, index: 1)
        encoder.setFragmentTexture(drawing.image?.texture ?? empty, index: 2)
        encoder.setFragmentSamplerState(drawing.image?.sampler ?? plain, index: 0)
        for run in frame.runs[runs ?? 0..<frame.runs.count] {
            let bent = run.parts[0].pose.w > 0
            // Strips of two pixels bend smoothly. Much narrower ones lose the precision that the
            // places in the text need, so a small output gets fewer.
            var strips: Float = 1
            if bent {
                let pixels = run.field.tile.z * drawing.pixelsPerEm / 2
                strips = min(max(8, pixels.rounded(.up)), 16000)
            }
            encoder.setVertexBytes(&strips, length: MemoryLayout<Float>.stride, index: 3)
            bind(run.parts, index: 1, encoder)
            encoder.setFragmentTexture(run.field.texture, index: 0)
            encoder.drawPrimitives(
                type: .triangleStrip, vertexStart: 0, vertexCount: 2 * Int(strips) + 2,
                instanceCount: run.parts.count)
        }
    }

    private func bind<T>(_ values: [T], index: Int, _ encoder: MTLRenderCommandEncoder) {
        values.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            if bytes.count <= 4096 {
                encoder.setVertexBytes(base, length: bytes.count, index: index)
            } else {
                encoder.setVertexBuffer(
                    device.makeBuffer(
                        bytes: base, length: bytes.count, options: .storageModeShared),
                    offset: 0, index: index)
            }
        }
    }
}

extension WSSTextLayer {
    /// The picture drawn as a pattern.
    var patternPicture: WSSAssetID? {
        guard let pattern = activePattern, pattern.kind == .custom else { return nil }
        return pattern.picture.map { WSSAssetID(value: $0.image.asset) }
    }
}

/// Textures for texts drawn as a group. They are only as large as the text on screen and are
/// reused as soon as their frame is finished.
final class WSSTextGroupPool: @unchecked Sendable {
    fileprivate struct Slot {
        let color, shadow, depth: MTLTexture
        var used: TimeInterval = 0
        var bytes: Int { color.allocatedSize + shadow.allocatedSize }
    }
    final class Lease: @unchecked Sendable {
        fileprivate let slot: Slot
        /// Nil for a still scene, whose textures go right after the frame.
        private weak var pool: WSSTextGroupPool?
        var color: MTLTexture { slot.color }
        var shadow: MTLTexture { slot.shadow }
        var depth: MTLTexture { slot.depth }

        fileprivate init(_ slot: Slot, pool: WSSTextGroupPool?) {
            self.slot = slot
            self.pool = pool
        }
        deinit { pool?.take(slot) }
    }

    private let device: MTLDevice
    private let lock = NSLock()
    private var free: [Slot] = []
    /// Seconds an unused texture waits for another frame.
    private static let patience: TimeInterval = 1

    init(device: MTLDevice) { self.device = device }

    var freeBytes: Int { lock.withLock { free.reduce(0) { $0 + $1.bytes } } }

    /// Every frame with text calls this, so textures of an ended group go with the next frames.
    func trim() {
        let now = ProcessInfo.processInfo.systemUptime
        lock.withLock { free.removeAll { now - $0.used > Self.patience } }
    }

    fileprivate func take(_ slot: Slot) {
        var slot = slot
        slot.used = ProcessInfo.processInfo.systemUptime
        lock.withLock { free.append(slot) }
    }

    func acquire(width: Int, height: Int, keeps: Bool) throws -> Lease {
        // Steps keep a moving text from asking for a new size in every frame.
        let step = 256
        let w = (width + step - 1) / step * step
        let h = (height + step - 1) / step * step
        let ready = lock.withLock { () -> Slot? in
            let index = free.indices.filter {
                let color = free[$0].color
                return color.width >= w && color.height >= h
                    && color.width * color.height <= 2 * w * h
            }.min { free[$0].bytes < free[$1].bytes }
            return index.map { free.remove(at: $0) }
        }
        let pool = keeps ? self : nil
        if let ready { return Lease(ready, pool: pool) }
        func texture(_ format: MTLPixelFormat) throws -> MTLTexture {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: w, height: h, mipmapped: false)
            let depth = format == .depth32Float
            descriptor.usage = depth ? .renderTarget : [.renderTarget, .shaderRead]
            descriptor.storageMode = depth ? .memoryless : .private
            guard let made = device.makeTexture(descriptor: descriptor) else {
                throw WSSSceneError.invalid("text group allocation")
            }
            return made
        }
        return Lease(
            try Slot(
                color: texture(.bgra8Unorm), shadow: texture(.r8Unorm),
                depth: texture(.depth32Float)), pool: pool)
    }
}
