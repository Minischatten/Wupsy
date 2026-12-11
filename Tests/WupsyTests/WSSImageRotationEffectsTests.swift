import Foundation
import XCTest

@testable import Wupsy

final class WSSImageRotationEffectsTests: XCTestCase {
    private let source = WSSAssetID(value: "image")
    private let helper = WSSStaticTests()
    private let size = 160

    private func image(visible: Bool = true, opacity: Float = 1) -> WSSImageLayer {
        .init(
            asset: source, transform: .init(center: [80, 80], size: [146, 136], rotation: 0.17),
            opacity: opacity, visible: visible)
    }

    private func bubbles(_ refraction: WSSBubblesRefraction) -> WSSSceneLayer {
        var c = WSSBubblesConfiguration()
        c.apply(.soap)
        c.slots = 72
        c.sizeMin = 12
        c.sizeMax = 30
        c.life = 10
        c.refraction = refraction
        c.refractionImage = source.value
        c.refractionStrength = 1.2
        return .bubbles(.init(bubbles: c))
    }

    private func frame(
        _ layers: [WSSSceneLayer], time: Double = 3, clearTexture: Bool = false,
        file: StaticString = #filePath, line: UInt = #line
    ) throws -> Data {
        let photo =
            clearTexture ? Data(count: 64 * 64 * 4) : WSSArbitraryEffectChainTests.Assets().pixels
        let scene = WSSScene(
            width: size, height: size, background: [0.24, 0.19, 0.32], layers: layers)
        let resources = try WSSStaticResources(
            scene: scene,
            assets: WSSStaticTests.Assets(values: [
                source: .init(width: 64, height: 64, payload: .rgba8(photo))
            ]),
            device: helper.device())
        XCTAssertTrue(resources.isAnimated, file: file, line: line)
        return try helper.render(resources, width: size, height: size, time: time)
    }

    func testImageLensAndCompositorAgreeWithFrozenPoseOnEveryAxis() throws {
        for axis in WSSImageRotation.Axis.allCases {
            for angle: Float in [0, 40, 138, -147] {
                var rotating = image()
                var config = WSSImageRotation()
                config.axis = axis
                config.startAngleDegrees = angle
                rotating.animation = config
                let t = 0.0
                let axes = try XCTUnwrap(config.projectedAxes(of: rotating.transform, at: t))
                var frozen = rotating
                frozen.animation = nil
                frozen.transform.axisX = axes.x
                frozen.transform.axisY = axes.y
                let actual = try frame([.image(rotating), bubbles(.image)], time: t)
                let expected = try frame([.image(frozen), bubbles(.image)], time: t)
                XCTAssertEqual(actual, expected, "\(axis) at \(angle)")
                XCTAssertNotEqual(actual, try frame([.image(rotating), bubbles(.none)], time: t))
            }
        }
        // The R1 layer may be drawn before its source, so pose evaluation must be order independent.
        var moving = image(visible: false)
        moving.animation = WSSImageRotation()
        let t = 3.0
        let axes = try XCTUnwrap(moving.animation?.projectedAxes(of: moving.transform, at: t))
        var frozen = moving
        frozen.animation = nil
        frozen.transform.axisX = axes.x
        frozen.transform.axisY = axes.y
        XCTAssertEqual(
            try frame([bubbles(.image), .image(moving)]),
            try frame([bubbles(.image), .image(frozen)]))
    }

    func testFirstMatchingAssetKeepsItsPoseEvenWhenHiddenOrTransparent() throws {
        var first = image(visible: false)
        first.animation = WSSImageRotation()
        first.animation?.axis = .z
        var second = image(visible: false)
        second.transform.center = [8, 8]
        second.animation = WSSImageRotation()
        second.animation?.axis = .x
        let lens = bubbles(.image)

        let hidden = try frame([.image(first), lens])
        XCTAssertEqual(hidden, try frame([.image(first), .image(second), lens]))
        XCTAssertNotEqual(hidden, try frame([.image(second), .image(first), lens]))
        XCTAssertNotEqual(hidden, try frame([.image(first), bubbles(.none)]))
        first.visible = true
        first.opacity = 0
        XCTAssertEqual(hidden, try frame([.image(first), .image(second), lens]))
        XCTAssertNotEqual(hidden, try frame([.image(first), .image(second), lens], time: 4))
    }

    func testAFirstSourceAtTheEdgeDoesNotPromoteAnotherCopyOfTheAsset() throws {
        var first = image(visible: false)
        first.animation = WSSImageRotation()
        var second = image(visible: false)
        second.transform.center = [85, 100]
        let t = 2.0
        XCTAssertEqual(
            try frame([.image(first), .image(second), bubbles(.image)], time: t),
            try frame([.image(first), .image(second), bubbles(.none)], time: t))
        XCTAssertNotEqual(
            try frame([.image(second), bubbles(.image)], time: t),
            try frame([.image(second), bubbles(.none)], time: t))

        let clear = try frame([.image(second), bubbles(.image)], clearTexture: true)
        let plain = try frame([.image(second), bubbles(.none)], clearTexture: true)
        XCTAssertLessThanOrEqual(zip(clear, plain).map { abs(Int($0) - Int($1)) }.max() ?? 0, 1)
    }

    func testLensFadesThroughBothEdgesAndNeverInvertsAnUnsafeBasis() throws {
        for axis in [WSSImageRotation.Axis.x, .y] {
            for edge: Float in [90, -90] {
                for offset: Float in [-0.5, 0, 0.5] {
                    var rotating = image()
                    rotating.animation = WSSImageRotation()
                    rotating.animation?.axis = axis
                    rotating.animation?.startAngleDegrees = edge + offset
                    XCTAssertEqual(
                        try frame([.image(rotating), bubbles(.image)], time: 0),
                        try frame([.image(rotating), bubbles(.none)], time: 0))
                }
            }
        }
        let base = image().transform
        for sign: Float in [-1, 1] {
            var weights: [Float] = []
            for width: Float in [0, 0.001, 1.0 / 64, 0.025, 0.07, 0.11, 0.125, 1] {
                var pose = base
                pose.axisX *= sign * width
                weights.append(
                    WSSBubblesRenderer.imageRefractionWeight(pose: pose, base: base) ?? 0)
            }
            XCTAssertEqual(Array(weights.prefix(3)), [0, 0, 0])
            XCTAssertTrue(zip(weights[2..<7], weights[3..<8]).prefix(4).allSatisfy { $0.0 < $0.1 })
            XCTAssertEqual(Array(weights.suffix(2)), [1, 1])
        }
        var invalid = base
        invalid.axisY = base.axisX * 0.5 + base.axisY * 0.00001
        XCTAssertNil(WSSBubblesRenderer.imageRefractionWeight(pose: invalid, base: nil))
        invalid.axisX.x = .nan
        XCTAssertNil(WSSBubblesRenderer.imageRefractionWeight(pose: invalid, base: base))
        invalid.axisX.x = .infinity
        XCTAssertNil(WSSBubblesRenderer.imageRefractionWeight(pose: invalid, base: base))

        // In the transition band, the same sampled displacement contributes less than
        // full refraction, while the existing bubble shading stays visible.
        var moving = image()
        moving.animation = WSSImageRotation()
        moving.animation?.axis = .y
        moving.animation?.startAngleDegrees = 86
        let axes = try XCTUnwrap(moving.animation?.projectedAxes(of: moving.transform, at: 0))
        var frozen = moving
        frozen.animation = nil
        frozen.transform.axisX = axes.x
        frozen.transform.axisY = axes.y
        let plain = try frame([.image(moving), bubbles(.none)], time: 0)
        let faded = try frame([.image(moving), bubbles(.image)], time: 0)
        let full = try frame([.image(frozen), bubbles(.image)], time: 0)
        func delta(_ frame: Data) -> Int {
            zip(plain, frame).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        }
        XCTAssertGreaterThan(delta(faded), 0)
        XCTAssertLessThan(delta(faded), delta(full))
    }

    func testRotatingMaskedStagesAndCloudDomainMatchLocalPixels() throws {
        let stack = WSSArbitraryEffectChainTests()
        let stages = stack.effects()
        let device = try helper.device()
        let context = WSSRippleRenderContext(device: device)
        func render(_ effects: [WSSImageEffect], angle: Float?) throws -> Data {
            var scene = stack.scene(effects)
            if let angle {
                var animation = WSSImageRotation()
                animation.startAngleDegrees = angle
                scene.testImages[0].animation = animation
            }
            let resources = try WSSStaticResources(
                scene: scene, assets: WSSArbitraryEffectChainTests.Assets(), device: device)
            return try WSSRippleChainTests().render(resources, context: context, time: 0).0
        }

        for effects in stages.map({ [$0] }) + [stages, Array(stages.reversed())] {
            let base = try render(effects, angle: nil)
            XCTAssertEqual(try render(effects, angle: 0), base)
            XCTAssertEqual(try render(effects, angle: 90), Data(count: 64 * 64 * 4))
            let back = try render(effects, angle: 180)
            // Pixel centers still line up after the signed UV flip. The interpolation
            // direction may round differently at a few edge samples.
            let error = (0..<64).flatMap { y in
                (0..<64).flatMap { x in
                    zip(
                        helper.pixel(base, 63 - x, y, width: 64),
                        helper.pixel(back, x, y, width: 64)
                    ).map { abs(Int($0) - Int($1)) }
                }
            }
            XCTAssertLessThanOrEqual(error.max() ?? 0, 2)
        }

        // At cos(angle) = 1/7, interior samples land on every seventh original
        // texel center. The primary and secondary noise domains must be the same.
        let clouds = [stages[1]]
        let base = try render(clouds, angle: nil)
        let narrow = try render(clouds, angle: Float(acos(1.0 / 7) * 180 / .pi))
        for y in 5..<59 {
            for x in 28...35 {
                let local = helper.pixel(base, x * 7 - 189, y, width: 64)
                let projected = helper.pixel(narrow, x, y, width: 64)
                XCTAssertLessThanOrEqual(
                    zip(local, projected).map { abs(Int($0) - Int($1)) }.max() ?? 0, 2)
            }
        }
        XCTAssertEqual(helper.pixel(narrow, 20, 32, width: 64), [0, 0, 0, 0])
    }

    func testSceneLensReadsRotatingAndStaticLayersInPainterOrder() throws {
        var bottom = image()
        bottom.animation = WSSImageRotation()
        bottom.animation?.axis = .z
        bottom.composition = .replace
        var top = image(opacity: 0.55)
        top.animation = WSSImageRotation()
        top.animation?.axis = .y
        top.transform.center = [101, 80]
        let stationary = image(opacity: 0.2)
        let lens = bubbles(.scene)
        let rendered = try frame([.image(bottom), .image(top), lens, .image(stationary)])
        XCTAssertNotEqual(
            rendered, try frame([.image(bottom), .image(top), bubbles(.none), .image(stationary)]))
        XCTAssertNotEqual(
            rendered, try frame([.image(bottom), .image(top), .image(stationary), lens]))
        for index in [0, 1] {
            var item = index == 0 ? bottom : top
            let axes = try XCTUnwrap(item.animation?.projectedAxes(of: item.transform, at: 3))
            item.transform.axisX = axes.x
            item.transform.axisY = axes.y
            item.animation = nil
            if index == 0 { bottom = item } else { top = item }
        }
        XCTAssertEqual(
            rendered, try frame([.image(bottom), .image(top), lens, .image(stationary)]))
    }
}
