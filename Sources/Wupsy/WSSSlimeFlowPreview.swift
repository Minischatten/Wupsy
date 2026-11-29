import AppKit
import simd

/// Controls and state of the surface flow view in the Slime debug preview.
struct WSSSlimeFlowPreview {
    typealias TestPath = WSSSlimeFlow.TestPath

    private static let widths: [Float] = [24, 40, 12]
    private static let lengths: [Float] = [220, 420, 110]
    private static let speeds: [Float] = [60, 120, 30]
    private static let irregularities: [Float] = [0.25, 0.6, 0]
    private static let glosses: [Float] = [1, 2, 0]
    private static let opacities: [Float] = [1, 0.6, 0.3]
    private static let colors: [(String, WSSFogConfiguration.Color)] = [
        ("green", WSSSlimeConfiguration().color),
        ("blue", .init(red: 0.10, green: 0.45, blue: 0.70)),
        ("purple", .init(red: 0.40, green: 0.14, blue: 0.48)),
    ]
    private static let reflections: [(String, WSSFogConfiguration.Color)] = [
        ("mint", WSSSlimeConfiguration.defaultReflectionColor),
        ("warm", .init(red: 1, green: 0.82, blue: 0.45)),
        ("pink", .init(red: 1, green: 0.55, blue: 0.80)),
    ]

    private(set) var testPath = TestPath.straight
    private var settings: [Character: Int] = [:]
    private(set) var showsPath = false
    private(set) var flow: WSSSlimeFlow

    init() throws {
        flow = try .init(course: TestPath.straight.course())
    }

    private func index(_ key: Character) -> Int { settings[key] ?? 0 }

    var look: WSSSlimeFlowRenderer.Look {
        var look = WSSSlimeFlowRenderer.Look()
        look.color = Self.colors[index("c")].1
        look.reflection = Self.reflections[index("k")].1
        look.gloss = Self.glosses[index("g")]
        look.opacity = Self.opacities[index("o")]
        return look
    }

    /// Returns whether the key belongs to the flow view. `jump` is a new pause time.
    mutating func handle(_ key: String, keyCode: UInt16) throws -> (handled: Bool, jump: Double?) {
        if keyCode == 125 || keyCode == 126 {
            let all = TestPath.allCases
            let step = keyCode == 125 ? 1 : all.count - 1
            testPath = all[(all.firstIndex(of: testPath)! + step) % all.count]
            flow = try .init(course: testPath.course(), parameters: flow.parameters)
            return (true, nil)
        }
        if let phase = Int(key), (1...5).contains(phase) { return (true, moment(phase)) }
        switch key {
        case "h": showsPath.toggle()
        case "w", "l", "v", "i", "g", "o", "c", "k":
            let character = Character(key)
            settings[character] = (index(character) + 1) % 3
            flow.parameters.width = Self.widths[index("w")]
            flow.parameters.length = Self.lengths[index("l")]
            flow.parameters.speed = Self.speeds[index("v")]
            flow.parameters.irregularity = Self.irregularities[index("i")]
        default: return (false, nil)
        }
        return (true, nil)
    }

    /// Emergence, leaving the start, mid path, collecting and contracting.
    func moment(_ phase: Int) -> Double {
        let parameters = flow.parameters
        let speed = Double(parameters.speed)
        switch phase {
        case 1: return 0.5
        case 2:
            let distance = min(parameters.length, flow.course.length * 0.6)
            return WSSSlimeFlow.emergence + Double(distance) / speed
        case 3:
            return WSSSlimeFlow.emergence
                + Double(flow.course.length + parameters.length * 0.5) * 0.5 / speed
        case 4:
            return flow.arrival + 0.6 * Double(min(parameters.length, flow.course.length)) / speed
        default: return flow.collected + WSSSlimeFlow.shrinking * 0.45
        }
    }

    var title: String {
        let p = flow.parameters
        return String(
            format:
                "Surface flow • %@ (%.0f px) • width %.0f  length %.0f  speed %.0f  irregularity %.0f%%"
                + "  gloss %.1f  opacity %.0f%%  %@/%@",
            testPath.rawValue, flow.course.length, p.width, p.length, p.speed,
            p.irregularity * 100, look.gloss, look.opacity * 100, Self.colors[index("c")].0,
            Self.reflections[index("k")].0)
    }

    @MainActor func update(_ overlay: WSSMusicNotesPathOverlay, size: CGSize) {
        overlay.frame = CGRect(origin: .zero, size: size)
        overlay.isHidden = !showsPath
        overlay.path = testPath.path
        overlay.region = TestPath.region
        overlay.sceneHeight = CGFloat(TestPath.canvas.y)
        overlay.zoom = size.width / CGFloat(TestPath.canvas.x)
        overlay.imageBounds = overlay.bounds
        overlay.isEditing = true
        overlay.needsDisplay = true
    }
}
