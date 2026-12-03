import Metal
import XCTest
import simd

@testable import Wupsy

/// The merged surface of overlapping surface flow segments.
final class WSSSlimeFlowMergeTests: XCTestCase {
    private typealias Flow = WSSSlimeFlow

    private struct Target {
        let device: MTLDevice
        let queue: MTLCommandQueue
        let renderer: WSSSlimeFlowRenderer
        let texture: MTLTexture

        init() throws {
            device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
            queue = try XCTUnwrap(device.makeCommandQueue())
            renderer = try WSSSlimeFlowRenderer(device: device)
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm, width: 520, height: 160, mipmapped: false)
            descriptor.storageMode = .shared
            descriptor.usage = .renderTarget
            texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        }

        func render(
            _ frames: [Flow.Frame], look: WSSSlimeFlowRenderer.Look = .init(),
            tileSize: Float = Flow.tileSize
        ) -> [UInt8] {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            let command = queue.makeCommandBuffer()!
            let encoder = command.makeRenderCommandEncoder(descriptor: pass)!
            renderer.encode(
                frames, look: look, canvas: SIMD2(520, 160), blend: 7.2, tileSize: tileSize,
                encoder: encoder)
            encoder.endEncoding()
            command.commit()
            command.waitUntilCompleted()
            var pixels = [UInt8](repeating: 0, count: 520 * 160 * 4)
            pixels.withUnsafeMutableBytes {
                texture.getBytes(
                    $0.baseAddress!, bytesPerRow: 520 * 4,
                    from: MTLRegionMake2D(0, 0, 520, 160), mipmapLevel: 0)
            }
            return pixels
        }
    }

    private func flow(turn: Bool = false) throws -> Flow {
        var layer = WSSSlimeLayer(transform: .init(center: [100, 80], size: [32, 32]))
        layer.configuration.mode = .surfaceFlow
        layer.configuration.segmentLength = 150
        layer.flowRegion = .init(x: 0, y: 0, width: 520, height: 160)
        layer.path = .editorDefault
        if turn {
            layer.path?.anchors = [
                .init(position: [0.08, 0.65], incoming: [0.08, 0.65], outgoing: [0.4, 0.64]),
                .init(position: [0.8, 0.56], incoming: [0.7, 0.57], outgoing: [0.84, 0.555]),
                .init(position: [0.8, 0.44], incoming: [0.84, 0.445], outgoing: [0.7, 0.43]),
                .init(position: [0.1, 0.3], incoming: [0.4, 0.34], outgoing: [0.1, 0.3]),
            ]
        }
        return try layer.flow(canvasHeight: 160)
    }

    /// Two segments with their heads at these distances along the path.
    private func pair(_ flow: Flow, _ first: Float, _ second: Float, width: Float = 24)
        -> [Flow.Frame]
    {
        var other = flow
        other.parameters.width = width
        return [
            flow.frame(at: 0.8 + Double(first) / 60), other.frame(at: 0.8 + Double(second) / 60),
        ]
    }

    private func changed(_ a: [UInt8], _ b: [UInt8], by limit: Int) -> Int {
        zip(a, b).reduce(0) { $0 + (abs(Int($1.0) - Int($1.1)) > limit ? 1 : 0) }
    }

    private func alpha(_ pixels: [UInt8]) -> [Int] {
        stride(from: 3, to: pixels.count, by: 4).map { Int(pixels[$0]) }
    }

    /// The shader keeps no list of all bodies: the first two stay, further ones are
    /// made again from a mask. Every segment up to the limit must still count.
    func testEverySegmentUpToTheLimitShapesTheSurface() throws {
        let target = try Target()
        // One wide segment and narrower ones lying inside it, all on the same
        // stretch of path, so that pixels hold a body of each.
        let frames = (0..<Flow.maximumEvents).map { index -> Flow.Frame in
            var segment = try! flow()
            segment.parameters.width = index == 0 ? 44 : 28 - Float(index)
            return segment.frame(at: 0.8 + 220.0 / 60)
        }
        let all = target.render(frames)
        XCTAssertEqual(target.render(frames), all)
        for index in frames.indices {
            // The material compensation enters the surface of a body and nothing
            // else, neither the contour nor the depths.
            var other = frames
            for piece in other[index].capsules.indices {
                other[index].capsules[piece].fade.z = -40
            }
            XCTAssertGreaterThan(changed(all, target.render(other), by: 0), 0, "segment \(index)")
        }
    }

    /// What the shader relies on: a bit for every segment of one layer, and no
    /// source of segments beyond that limit, resting poses included.
    func testSegmentLimitsFitTheBodyMask() {
        XCTAssertLessThanOrEqual(Flow.maximumEvents, 32)
        XCTAssertEqual(
            Flow.maximumEvents, Flow.maximumPerSource + WSSSlimeLayer.maxFallingPerSource)
        // At most three example poses and one pose per depth change.
        XCTAssertLessThanOrEqual(3 + WSSMusicNotesDepth.maximumChanges, Flow.maximumEvents)
    }

    func testSeparateSegmentsLookExactlyAsEachAlone() throws {
        let target = try Target()
        let value = try flow()
        // Far apart, and with a clear gap between a head and the tail ahead.
        for (first, second): (Float, Float) in [(380, 160), (320, 130)] {
            let frames = pair(value, first, second)
            let together = target.render(frames)
            let one = target.render([frames[0]])
            let other = target.render([frames[1]])
            var different = 0
            for index in together.indices {
                // Neither covers the other, so the pictures simply add.
                let expected = min(255, Int(one[index]) + Int(other[index]))
                if abs(Int(together[index]) - expected) > 1 { different += 1 }
            }
            XCTAssertEqual(different, 0, "\(first) \(second)")
        }
    }

    func testOverlapAddsNoOpacityAndHardlyAnyArea() throws {
        let target = try Target()
        var look = WSSSlimeFlowRenderer.Look()
        look.density = 0.3
        look.gloss = 0
        for (turn, first, second): (Bool, Float, Float) in [
            (false, 300, 190), (false, 260, 215), (true, 500, 420),
        ] {
            let frames = pair(try flow(turn: turn), first, second, width: 30)
            let together = target.render(frames, look: look)
            XCTAssertEqual(target.render(frames, look: look), together)
            let one = alpha(target.render([frames[0]], look: look))
            let other = alpha(target.render([frames[1]], look: look))
            let both = alpha(together)
            XCTAssertLessThanOrEqual(both.max()!, 100)
            // The union of both, plus only the rounded corners.
            let union = zip(one, other).filter { max($0, $1) > 20 }.count
            let covered = both.filter { $0 > 20 }.count
            XCTAssertGreaterThanOrEqual(covered, union - 2)
            XCTAssertLessThan(covered, union + union / 25, "\(turn) \(first) \(second)")
        }
    }

    func testTilesLeaveNoSeamsInTheMergedSurface() throws {
        let target = try Target()
        for turn in [false, true] {
            let frames = pair(try flow(turn: turn), turn ? 500 : 300, turn ? 420 : 200)
            XCTAssertEqual(
                changed(target.render(frames), target.render(frames, tileSize: 1024), by: 1), 0,
                "\(turn)")
        }
    }

    func testOverlapBeginsAndEndsWithoutJumps() throws {
        let target = try Target()
        let value = try flow()
        // The follower closes in on the leader, a quarter pixel per step, from
        // clearly apart to far overlapped.
        var previous = target.render(pair(value, 320, 140))
        var worst = 0
        for step in 1...320 {
            let next = target.render(pair(value, 320, 140 + Float(step) * 0.25))
            // Pixels that change much at once, beyond plain movement.
            worst = max(worst, changed(previous, next, by: 48))
            previous = next
        }
        XCTAssertLessThan(worst, 120)
        // A segment fading out of an overlap leaves it gradually.
        let frames = pair(value, 300, 210)
        var faint = frames[1]
        faint.visibility = 0.002
        XCTAssertLessThanOrEqual(
            changed(target.render([frames[0], faint]), target.render([frames[0]]), by: 6), 60)
    }

    func testEightSegmentsStayWithinTheLimits() throws {
        let target = try Target()
        let value = try flow()
        let frames = (0..<8).map { value.frame(at: 0.8 + Double(80 + $0 * 45) / 60) }
        XCTAssertTrue(frames.allSatisfy { $0.capsules.count <= Flow.maximumCapsules })
        let image = target.render(frames)
        XCTAssertTrue(alpha(image).contains { $0 > 150 })
        XCTAssertEqual(target.render(frames), image)
    }
}
