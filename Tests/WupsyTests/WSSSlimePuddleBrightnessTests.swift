import Metal
import XCTest

@testable import Wupsy

/// Order T2a.1: a wave must not change the brightness of the puddle away from its own
/// ripples. The taking shader once raised the thickness of every pixel within reach of an
/// active wave to the thickness of a plain edge. Around drain openings, where the stored
/// thickness is lower, this lit the surface for the lifetime of the wave and switched it
/// off again at once when the wave ended.
@MainActor final class WSSSlimePuddleBrightnessTests: XCTestCase {
    private let width = 800
    private let height = 450

    /// The test wallpaper with its first source; `link` nil leaves the source without a
    /// target puddle (drops fall as before), otherwise it falls into the puddle with or
    /// without the perspective.
    private func resources(
        _ link: TargetPerspective?, hideSource: Bool = false
    ) throws -> WSSStaticResources {
        var (model, scene, folder) = try WSSSlimeTargetFixtures.load()
        for index in scene.layers.indices {
            guard case .slime(var layer) = scene.layers[index] else { continue }
            layer.configuration.targetPuddle = link == nil ? nil : layer.configuration.targetPuddle
            layer.configuration.targetPerspective = link != .flat
            if link != nil {
                // A narrow strip at the left edge of the puddle, far from the openings: the
                // drops land there, so that their own ripples do not reach the openings.
                layer.configuration.regionWidth = 200
                layer.transform.center = [330, layer.transform.center[1]]
            }
            scene.layers[index] = .slime(layer)
        }
        if hideSource {
            scene.layers.removeAll { if case .slime = $0 { return true } else { return false } }
        }
        _ = model
        return try WSSStaticResources(
            scene: scene, assets: model.assetSource(root: folder),
            device: try WSSStaticTests().device())
    }

    /// Mean luminance difference to the same puddle without drops, over two disks
    /// around the two drain openings (scene pixels of the 1600 x 900 canvas).
    private func drainDifference(
        _ shown: Data, _ rest: Data
    ) -> [Double] {
        let zones: [(x: Double, y: Double, r: Double)] = [
            (1130, 468, 80), (755, 610, 100),
        ]
        let scale = Double(width) / 1600
        return zones.map { zone in
            var sum = 0.0
            var count = 0.0
            for y in 0..<height {
                for x in 0..<width {
                    let dx = Double(x) / scale - zone.x
                    let dy = Double(y) / scale - zone.y
                    guard dx * dx + dy * dy < zone.r * zone.r else { continue }
                    let k = (y * width + x) * 4
                    // The puddle only: its green exceeds red and blue in the resting frame.
                    guard rest[k + 1] > rest[k + 2] + 15, rest[k + 1] > rest[k] + 15 else {
                        continue
                    }
                    var delta = 0
                    for c in 0..<3 { delta += Int(shown[k + c]) - Int(rest[k + c]) }
                    sum += Double(delta) / 3
                    count += 1
                }
            }
            return sum / max(count, 1)
        }
    }

    func testWaveLeavesDrainBrightnessUntouched() throws {
        let rest = try resources(nil, hideSource: true)
        for (label, link) in [
            ("unlinked", nil), ("flat", TargetPerspective.flat),
            ("perspective", TargetPerspective.perspective),
        ] {
            let shown = try resources(link)
            // Times with active waves far from the openings, and the start of a wave.
            for time in [8.3, 9.35, 9.75, 10.4, 11.2] {
                let a = try WSSStormLightingRenderTests().render(
                    shown, time: time, width: width, height: height
                ).0
                let b = try WSSStormLightingRenderTests().render(
                    rest, time: time, width: width, height: height
                ).0
                for (index, value) in drainDifference(a, b).enumerated() {
                    XCTAssertLessThan(
                        abs(value), 0.35,
                        "\(label) at \(time) s lights the surface around opening \(index + 1)")
                }
            }
        }
    }

    /// Without any wave nothing is added: the resting and the reacting shader agree.
    func testResting() throws {
        let shown = try resources(.perspective)
        let rest = try resources(nil, hideSource: true)
        let a = try WSSStormLightingRenderTests().render(
            shown, time: 0.2, width: width, height: height
        ).0
        let b = try WSSStormLightingRenderTests().render(
            rest, time: 0.2, width: width, height: height
        ).0
        for value in drainDifference(a, b) { XCTAssertEqual(value, 0, accuracy: 0.05) }
    }
}
