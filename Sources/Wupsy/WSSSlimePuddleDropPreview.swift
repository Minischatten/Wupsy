import Metal
import simd

/// The drop view of the Slime debug preview: fixed situations with direct drops
/// falling onto a prepared puddle.
@MainActor final class WSSSlimePuddleDropPreview {
    typealias Impact = WSSSlimePuddleImpact

    static let canvas = SIMD2<Float>(960, 720)
    static let rims: [Float] = [22, 36, 12]
    static let colors: [(String, WSSFogConfiguration.Color)] = [
        ("black", .init(red: 0.02, green: 0.025, blue: 0.03)),
        ("slime", WSSSlimeConfiguration().color),
        ("bright", .init(red: 0.30, green: 0.78, blue: 0.16)),
        ("pale", .init(red: 0.86, green: 0.88, blue: 0.80)),
        ("purple", .init(red: 0.38, green: 0.12, blue: 0.55)),
    ]
    static let reflections: [(String, WSSFogConfiguration.Color)] = [
        ("mint", WSSSlimeConfiguration.defaultReflectionColor),
        ("white", .init(red: 1, green: 1, blue: 1)),
        ("warm", .init(red: 1, green: 0.82, blue: 0.45)),
    ]
    static let glosses: [Float] = [1, 1.6, 0.4]
    static let opacities: [Float] = [1, 0.7, 0.4]
    static let densities: [Float] = [0.87, 0.30]

    /// One source, aimed at a local point of the unscaled shape.
    struct Aim {
        var target: SIMD2<Float>
        var diameter: Float = 28
        var period: Double = 2.8
        var phase: Double = 0
        /// Way from the source to the target and what the fall distance adds.
        var height: Float = 300
        var reserve: Float = 80
        var jitter: Double?
    }

    struct Scenario {
        let title: String
        let shape: WSSSlimePuddleShape
        var scale = SIMD2<Float>(1, 1)
        var rotation: Float = 0
        /// Fall direction, clockwise from straight down.
        var slant: Float = 0
        let aims: [Aim]
    }

    static let scenarios: [Scenario] = [
        .init(
            title: "single drop, generated", shape: .generated, aims: [.init(target: [240, 120])]),
        .init(
            title: "several drops", shape: .generated, scale: [1.2, 1.2],
            aims: [
                .init(target: [170, 110], diameter: 24, period: 2.3),
                .init(target: [255, 135], diameter: 34, period: 2.9, phase: 0.5),
                .init(target: [320, 115], diameter: 20, period: 2.6, phase: 1.1),
            ]),
        .init(
            title: "near the edge", shape: .ellipse,
            aims: [
                .init(target: [30, 120], diameter: 32),
                .init(target: [300, 28], diameter: 30, phase: 1.2, reserve: 6),
            ]),
        .init(
            title: "painted shape", shape: .irregular, scale: [1.2, 1.2],
            aims: [
                .init(target: [120, 120], diameter: 34),
                .init(target: [250, 96], period: 2.5, phase: 0.7),
                .init(target: [420, 140], diameter: 22, period: 3.1, phase: 1.3),
            ]),
        .init(
            title: "holes: miss inside, hit behind, wave at a hole", shape: .holes,
            scale: [1.2, 1.2],
            aims: [
                // Starts inside the large hole and ends there.
                .init(target: [128, 142], diameter: 18, height: 44, reserve: 0),
                .init(target: [292, 200], diameter: 24, phase: 0.6, height: 100),
                .init(target: [190, 100], diameter: 32, phase: 1.4),
            ]),
        .init(
            title: "narrow connections: small hits, large passes", shape: .narrow,
            scale: [1.4, 1.4],
            aims: [
                .init(target: [180, 82], diameter: 18),
                .init(target: [396, 106], diameter: 44, phase: 0.8),
                .init(target: [262, 103], diameter: 24, phase: 1.6),
            ]),
        .init(
            title: "separate areas and a gap", shape: .islands, scale: [1.3, 1.3],
            aims: [
                .init(target: [92, 112], diameter: 34),
                .init(target: [214, 150], diameter: 20, phase: 0.7),
                .init(target: [276, 80], diameter: 26, phase: 1.4),
            ]),
        .init(
            title: "slanted fall", shape: .large, slant: 0.6,
            aims: [
                .init(target: [260, 190], diameter: 34),
                .init(target: [580, 175], diameter: 24, phase: 1.1),
            ]),
        .init(
            title: "stretched and rotated", shape: .irregular, scale: [1.5, 0.8], rotation: 0.45,
            aims: [
                .init(target: [130, 120], diameter: 30),
                .init(target: [330, 168], diameter: 24, phase: 1.1),
            ]),
        .init(
            title: "high frequency, budgets", shape: .large,
            aims: [
                .init(target: [140, 200], diameter: 22, period: 0.16),
                .init(target: [240, 170], diameter: 30, period: 0.19, phase: 0.03),
                .init(target: [330, 190], diameter: 18, period: 0.14, phase: 0.05),
                .init(target: [420, 190], diameter: 26, period: 0.17, phase: 0.07),
                .init(target: [540, 180], diameter: 20, period: 0.15, phase: 0.02),
                .init(target: [610, 170], diameter: 24, period: 0.2, phase: 0.09),
            ]),
        .init(
            title: "very flat puddle", shape: .ellipse, scale: [1.5, 0.35],
            aims: [
                .init(target: [150, 120]),
                .init(target: [350, 120], diameter: 36, phase: 1.2),
            ]),
        .init(
            title: "round puddle", shape: .ellipse, scale: [0.62, 1.2],
            aims: [.init(target: [240, 120], diameter: 34)]),
        .init(
            title: "near simultaneous impacts", shape: .large,
            aims: (0..<12).map {
                .init(
                    target: [150 + 42 * Float($0), 185], diameter: 22, period: 2.6,
                    phase: 0.002 * Double($0), jitter: 0)
            }),
    ]

    /// Wave perspective in percent; 100 spreads in circles.
    static let perspectives = [100, 60, 40, 25]

    static let transforms: [(title: String, scale: SIMD2<Float>, rotation: Float)] = [
        ("as given", [1, 1], 0), ("rotated", [1, 1], 0.35), ("stretched", [1.2, 0.65], 0),
    ]
    static let sizes: [Float] = [1, 1.4, 0.65]
    static let dropMaterials = ["same as puddle", "other colors", "translucent"]

    static let help = """
        Puddle drop view keys
          J          back to the filament view
          ↑ ↓        choose the situation
          1…5        pause before contact / at contact / sinking / rebound / late wave
          Space      pause     S  quarter speed     R  restart     ← →  step 1/60 s
          V          reaction: soft / heavy / ringing
          A          impact point: inside / edge
          Q          wave perspective 100 / 60 / 40 / 25 %
          U          drops over budget: absorb / fade / fall through
          X          drop size ×1 / ×1.4 / ×0.65
          N          drop material: as puddle / other colors / translucent
          T          puddle: as given / rotated / stretched
          D          profile flat / domed     E  rim width     W  undulation
          C K        puddle material and reflection color
          M O G      dense or translucent, opacity, gloss
          B          background     H  show paths and impact points     Esc  close
        """

    private struct Key: Hashable {
        var shape: Int
        var scale: SIMD2<Float>
        var parameters: WSSSlimePuddleField.Parameters
    }
    private struct Surface {
        let field: WSSSlimePuddleField
        let labels: [UInt8]
        let texture: MTLTexture
        let areas: MTLTexture
    }

    private let renderer: WSSSlimePuddleImpactRenderer
    private let marks: MTLRenderPipelineState
    private let device: MTLDevice
    private var cache: [Key: Surface] = [:]
    private var settings: [String: Int] = [:]
    private(set) var scenario = 0
    private(set) var preparations = 0
    private var prepared: (impact: Impact, surface: Surface)?
    private(set) var last = Impact.Frame()
    /// Drops the puddle pass looked at in the last frame.
    private(set) var evaluated = 0

    init(device: MTLDevice) throws {
        self.device = device
        renderer = try WSSSlimePuddleImpactRenderer(device: device)
        let library = try device.makeLibrary(
            source: """
                #include <metal_stdlib>
                using namespace metal;
                vertex float4 markVertex(uint id [[vertex_id]], constant float2 *points [[buffer(0)]]) {
                    float2 clip = points[id] / float2(960, 720) * 2 - 1;
                    return float4(clip.x, -clip.y, 0, 1);
                }
                fragment float4 markFragment(constant float4 &color [[buffer(0)]]) { return color; }
                """, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "markVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "markFragment")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        marks = try device.makeRenderPipelineState(descriptor: descriptor)
    }

    private func value<T>(_ key: String, _ values: [T]) -> T {
        values[(settings[key] ?? 0) % values.count]
    }

    var reaction: WSSSlimePuddleImpactRenderer.Reaction {
        value("v", WSSSlimePuddleImpactRenderer.Reaction.allCases)
    }

    var puddle: WSSSlimePuddleImpactRenderer.Material {
        var look = WSSSlimeFlowRenderer.Look()
        look.color = value("c", Self.colors).1
        look.reflection = value("k", Self.reflections).1
        look.gloss = value("g", Self.glosses)
        look.opacity = value("o", Self.opacities)
        look.density = value("m", Self.densities)
        return .init(look: look)
    }

    var source: WSSSlimePuddleImpactRenderer.Material {
        var material = puddle
        switch value("n", [0, 1, 2]) {
        case 1:
            let other = (settings["c"] ?? 0) % Self.colors.count == 4 ? 2 : 4
            material.look.color = Self.colors[other].1
            material.look.reflection = Self.reflections[2].1
        case 2: material.look.density = 0.3
        default: break
        }
        return material
    }

    var perspective: Int { value("q", Self.perspectives) }
    var overflow: Impact.Overflow { value("u", Impact.Overflow.allCases) }

    var background: Int { value("b", [0, 1, 2]) }

    /// Returns whether the key belongs to this view. `jump` is a new pause time.
    func handle(_ key: String, keyCode: UInt16) throws -> (handled: Bool, jump: Double?) {
        if keyCode == 125 || keyCode == 126 {
            let count = Self.scenarios.count
            scenario = (scenario + (keyCode == 125 ? 1 : count - 1)) % count
            prepared = nil
            return (true, nil)
        }
        if let phase = Int(key), (1...5).contains(phase) { return (true, try moment(phase)) }
        switch key {
        case "v", "n", "c", "k", "g", "o", "m", "b", "h", "q":
            settings[key, default: 0] += 1
        case "a", "x", "t", "d", "e", "w", "u":
            settings[key, default: 0] += 1
            prepared = nil
        default: return (false, nil)
        }
        return (true, nil)
    }

    /// Fixed moments around the first impact of the first source that has one.
    func moment(_ phase: Int) throws -> Double {
        let impact = try current().impact
        let first =
            impact.sources.indices.lazy.compactMap { impact.impactTime(source: $0) }.first ?? 1.5
        return max(0, first + [-0.15, 0.001, 0.12, 0.45, 1.3][phase - 1])
    }

    private func surface(_ shape: WSSSlimePuddleShape, scale: SIMD2<Float>) throws -> Surface {
        var parameters = WSSSlimePuddleField.Parameters()
        parameters.doming = value("d", [0, 1])
        parameters.rim = value("e", Self.rims)
        parameters.undulation = value("w", [1, 0])
        let key = Key(shape: shape.rawValue, scale: scale, parameters: parameters)
        if let surface = cache[key] { return surface }
        let field = try WSSSlimePuddleField(
            mask: try shape.mask(), size: shape.size * scale, parameters: parameters)
        let labels = Impact.labels(field)
        let surface = Surface(
            field: field, labels: labels,
            texture: try WSSSlimePuddleRenderer.texture(field, device: device),
            areas: try renderer.texture(labels: labels, width: field.width, height: field.height))
        if cache.count >= 12 { cache.removeAll() }
        cache[key] = surface
        preparations += 1
        return surface
    }

    private func current() throws -> (impact: Impact, surface: Surface) {
        if let prepared { return prepared }
        let scenario = Self.scenarios[scenario]
        let transform = value("t", Self.transforms)
        let scale = scenario.scale * transform.scale
        let surface = try surface(scenario.shape, scale: scale)
        let size = scenario.shape.size * scale
        let placement = Impact.Placement(
            center: SIMD2(Self.canvas.x / 2, 500), size: size,
            rotation: scenario.rotation + transform.rotation)
        let direction = SIMD2(sin(scenario.slant), cos(scenario.slant))
        let factor = value("x", Self.sizes)
        let sources = scenario.aims.map { aim in
            Impact.Source(
                origin: placement.scene(aim.target * scale) - direction * aim.height,
                direction: direction, diameter: aim.diameter * factor,
                distance: aim.height + aim.reserve, period: aim.period, phase: aim.phase,
                jitter: aim.jitter)
        }
        var impact = Impact(
            field: surface.field, labels: surface.labels, placement: placement, sources: sources,
            point: value("a", Impact.ImpactPoint.allCases))
        impact.overflow = overflow
        let result = (impact, surface)
        prepared = result
        return result
    }

    func encode(at time: Double, encoder: MTLRenderCommandEncoder) throws {
        let (impact, surface) = try current()
        last = impact.frame(at: time)
        let lists = WSSSlimePuddleImpactRenderer.lists(
            last.drops, size: surface.field.size, placement: impact.placement)
        evaluated = lists.puddle.count
        renderer.encode(
            last, field: surface.texture, labels: surface.areas, size: surface.field.size,
            placement: impact.placement, puddle: puddle, source: source, reaction: reaction,
            perspective: Float(perspective) / 100, canvas: Self.canvas, encoder: encoder)
        guard value("h", [false, true]) else { return }
        var lines: [SIMD2<Float>] = []
        var points: [SIMD2<Float>] = []
        for (index, source) in impact.sources.enumerated() {
            lines += [source.origin, source.origin + source.direction * source.distance]
            if let hit = impact.hit(source: index, event: 0) {
                let p = impact.placement.scene(hit.local)
                points += [
                    p + SIMD2(-6, -6), p + SIMD2(6, 6), p + SIMD2(-6, 6), p + SIMD2(6, -6),
                ]
            }
        }
        encoder.setRenderPipelineState(marks)
        func draw(_ values: [SIMD2<Float>], _ color: SIMD4<Float>) {
            guard !values.isEmpty else { return }
            var color = color
            values.withUnsafeBytes {
                encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 0)
            }
            encoder.setFragmentBytes(&color, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            encoder.drawPrimitives(type: .line, vertexStart: 0, vertexCount: values.count)
        }
        draw(lines, SIMD4(0.5, 0.5, 0.55, 1))
        draw(points, SIMD4(1, 0.8, 0.1, 1))
    }

    var title: String {
        let scenario = Self.scenarios[scenario]
        let point = value("a", Impact.ImpactPoint.allCases)
        return "Drops \(self.scenario + 1)/\(Self.scenarios.count) • \(scenario.title)"
            + " • \(reaction.rawValue) • impact \(point.rawValue)"
            + " • drop ×\(value("x", Self.sizes)) \(value("n", Self.dropMaterials))"
            + " • \(value("t", Self.transforms).title)"
            + " • waves \(perspective)% • over budget: \(overflow.rawValue)"
            + " • events \(last.events) hits \(last.impacts) drops \(last.drops.count)"
            + " (\(evaluated) on puddle) waves \(last.waves.count) sinking \(last.sinking)"
            + " over \(last.overBudget)"
    }
}
