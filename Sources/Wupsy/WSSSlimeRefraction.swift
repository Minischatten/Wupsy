import Metal
import simd

/// Optional light refraction of Slime: the scene behind the material is seen
/// through its surface. The material shaders compute the surface slope and the
/// coverage already; with `SLIME_REFRACT` they shift the lookup into a copy of
/// the scene by `slope × strength`. This file holds what the composition needs
/// around that: the scene test, the pipelines for the final copy, the area of
/// the copy and the scaling rule.
///
/// Scaling rule. The strength `s` (0…1) is the share of the largest offset, in
/// scene pixels, `min(30, 1.5 × r)`, where `r` is the local radius of the
/// material, and a puddle counts as 20 pixels. A wide surface bends the picture
/// by up to 30 scene pixels, a thin thread by about one and a half widths of its
/// own, so that it never shows a distant part of the picture. The offset is
/// converted to output pixels with the scene pixels per output pixel of the
/// current render, so that 1080p, 1440p, 2160p and the editor previews show
/// the same distortion. The slope fades towards the contour: the offset is
/// zero at the contour and full from about a half radius inside.
final class WSSSlimeRefractionKit: @unchecked Sendable {
    /// The largest offset in scene pixels at a strength of 100 %.
    static let maximumOffset: Float = 30

    /// An area of the output in pixels.
    struct Area: Equatable {
        var x: Int
        var y: Int
        var width: Int
        var height: Int
    }

    private let device: MTLDevice
    private let lock = NSLock()
    private var dropRenderer: WSSSlimePrototypeRenderer?
    private var flowRenderer: WSSSlimeFlowRenderer?
    private var depthRenderer: WSSSlimeFlowRenderer?
    private var puddleRenderer: WSSSlimePuddleRenderer?
    private var copyPipeline: MTLRenderPipelineState?
    /// A failed build is not tried again every frame.
    private var failed: Set<String> = []

    init(device: MTLDevice) { self.device = device }

    private func lazy<T>(
        _ name: String, _ stored: inout T?, _ make: () throws -> T
    ) -> T? {
        lock.lock()
        defer { lock.unlock() }
        if let stored { return stored }
        guard !failed.contains(name) else { return nil }
        do {
            let value = try make()
            stored = value
            return value
        } catch {
            failed.insert(name)
            return nil
        }
    }

    var drop: WSSSlimePrototypeRenderer? {
        lazy("drop", &dropRenderer) {
            try WSSSlimePrototypeRenderer(device: device, refraction: true)
        }
    }
    var flow: WSSSlimeFlowRenderer? {
        lazy("flow", &flowRenderer) { try WSSSlimeFlowRenderer(device: device, refraction: true) }
    }
    var depth: WSSSlimeFlowRenderer? {
        lazy("depth", &depthRenderer) {
            try WSSSlimeFlowRenderer(device: device, depth: true, refraction: true)
        }
    }
    var puddle: WSSSlimePuddleRenderer? {
        lazy("puddle", &puddleRenderer) {
            try WSSSlimePuddleRenderer(device: device, refraction: true)
        }
    }

    /// Copies pixels unchanged: the composed scene into the output, where nothing
    /// else reads it, and the area of a refracting layer into its copy.
    var copy: MTLRenderPipelineState? {
        lazy("copy", &copyPipeline) {
            let library = try device.makeLibrary(source: Self.copySource, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "slimeRefractionCopyVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "slimeRefractionCopyFragment")
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
    }

    // MARK: Copy of an area

    /// Copies `area` of `source` into the same pixels of `target` in a render pass
    /// of its own and leaves the rest of the target as it is. Both textures have the
    /// same size and the pixel format of `pipeline`, which is `copy`. A blit encoder
    /// would give the same pixels, but holds much more graphics memory beside the
    /// render passes while the scene plays.
    static func encodeCopy(
        _ area: Area, from source: MTLTexture, into target: MTLTexture,
        pipeline: MTLRenderPipelineState, command: MTLCommandBuffer
    ) -> Bool {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .load
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else {
            return false
        }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(source, index: 0)
        encoder.setScissorRect(
            MTLScissorRect(x: area.x, y: area.y, width: area.width, height: area.height))
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        return true
    }

    // MARK: Area of the copy

    /// The copy and the lookups of one layer stay within this area of the output.
    /// `low` and `high` are the corners of what the layer draws in scene pixels,
    /// with Y up or down. The area also covers the largest offset and the
    /// antialiasing, and is clipped to the output.
    static func area(
        low: SIMD2<Float>, high: SIMD2<Float>, yDown: Bool, canvas: SIMD2<Float>,
        crop: SIMD2<Float>, output: SIMD2<Int>, extra: Float = 0
    ) -> Area? {
        guard low.x.isFinite, low.y.isFinite, high.x.isFinite, high.y.isFinite,
            low.x <= high.x, low.y <= high.y
        else { return nil }
        let size = SIMD2(Float(output.x), Float(output.y))
        // The tiles of surface flow count Y down, the other layers Y up.
        func pixel(_ point: SIMD2<Float>) -> SIMD2<Float> {
            let up = SIMD2(point.x, yDown ? canvas.y - point.y : point.y)
            let ndc = (up / canvas * 2 - 1) / crop
            return SIMD2(0.5 + ndc.x * 0.5, 0.5 - ndc.y * 0.5) * size
        }
        let a = pixel(low)
        let b = pixel(high)
        let margin =
            ceil(maximumOffset * scalePixels(canvas: canvas, crop: crop, output: output))
            + 3 + extra
        let lowest = simd_min(a, b) - margin
        let highest = simd_max(a, b) + margin
        let x0 = max(0, Int(lowest.x.rounded(.down)))
        let y0 = max(0, Int(lowest.y.rounded(.down)))
        let x1 = min(output.x, Int(highest.x.rounded(.up)))
        let y1 = min(output.y, Int(highest.y.rounded(.up)))
        guard x1 > x0, y1 > y0 else { return nil }
        return Area(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    /// Output pixels per scene pixel of the current render.
    static func scalePixels(canvas: SIMD2<Float>, crop: SIMD2<Float>, output: SIMD2<Int>) -> Float {
        Float(output.x) / max(1, canvas.x * crop.x)
    }

    private static let copySource = """
        #include <metal_stdlib>
        using namespace metal;

        struct CopyRaster { float4 position [[position]]; };

        vertex CopyRaster slimeRefractionCopyVertex(uint id [[vertex_id]]) {
            float2 uv = float2((id << 1) & 2, id & 2);
            return { float4(uv * 2 - 1, 0, 1) };
        }

        fragment float4 slimeRefractionCopyFragment(
            CopyRaster in [[stage_in]], texture2d<float> scene [[texture(0)]]
        ) {
            constexpr sampler exact(coord::pixel, filter::nearest);
            return scene.sample(exact, in.position.xy);
        }
        """
}

extension WSSScene {
    /// Whether any visible layer needs the scene texture and its copy: a refracting Slime layer
    /// or a bubble layer that refracts the whole scene.
    var hasSceneRefraction: Bool {
        hasSlimeRefraction
            || layers.contains {
                guard case .bubbles(let layer) = $0 else { return false }
                return layer.visible && layer.bubbles.refractsScene
            }
    }

    /// Whether any visible Slime layer refracts. Without one, no copy, no scene
    /// texture and no extra pass exist.
    var hasSlimeRefraction: Bool {
        layers.contains {
            switch $0 {
            case .slime(let layer):
                return layer.visible && layer.configuration.refracts
                    && layer.configuration.opacity > 0
            case .slimePuddle(let layer):
                return layer.visible && layer.configuration.refracts
                    && layer.configuration.opacity > 0
            default: return false
            }
        }
    }
}
