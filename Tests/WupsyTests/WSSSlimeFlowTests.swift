import Metal
import XCTest
import simd

@testable import Wupsy

/// Phase 4.1 prototype of Slime surface flow.
final class WSSSlimeFlowTests: XCTestCase {
    private typealias Flow = WSSSlimeFlow
    private typealias TestPath = WSSSlimeFlow.TestPath

    private func flow(_ path: TestPath) throws -> Flow { .init(course: try path.course()) }

    private func center(_ sample: SIMD4<Float>) -> SIMD2<Float> { SIMD2(sample.x, sample.y) }

    func testFramesDependOnlyOnTime() throws {
        for path in TestPath.allCases {
            let value = try flow(path)
            let times = stride(from: 0.0, to: value.cycle, by: 0.173).map { $0 }
            let forward = times.map { value.frame(at: $0) }
            let fresh = try flow(path)
            XCTAssertEqual(Array(times.reversed().map { fresh.frame(at: $0) }.reversed()), forward)
            for time in times {
                let a = value.frame(at: time)
                let b = value.frame(at: time + value.cycle * 1000)
                XCTAssertEqual(a.head, b.head, accuracy: 0.01)
                XCTAssertEqual(a.tail, b.tail, accuracy: 0.01)
            }
            XCTAssertEqual(value.frame(at: .nan), value.frame(at: 0))
            XCTAssertEqual(value.frame(at: -1), value.frame(at: 0))
            XCTAssertEqual(value.frame(at: 0).visibility, 0)
        }
    }

    func testHeadMovesAtConstantSpeedAlongTheArc() throws {
        for path in TestPath.allCases {
            var value = try flow(path)
            value.parameters.irregularity = 0
            let speed = value.parameters.speed
            // Arc length of the authored curve, measured independently of the table.
            let anchors = path.path.anchors
            var polyline: [SIMD2<Float>] = []
            for index in 0..<anchors.count - 1 {
                let segment = path.path.editorSegment(index)
                for step in 0...2000 {
                    let point = segment.point(at: Double(step) / 2000)
                    polyline.append(
                        SIMD2(
                            Float(point.x) * TestPath.canvas.x,
                            (1 - Float(point.y)) * TestPath.canvas.y))
                }
            }
            var total = [Float.zero]
            for (a, b) in zip(polyline, polyline.dropFirst()) {
                total.append(total.last! + simd_distance(a, b))
            }
            XCTAssertEqual(value.course.length, total.last!, accuracy: 0.1, path.rawValue)

            var distance: Float = 5
            while distance < value.course.length {
                let time = Flow.emergence + Double(distance / speed)
                XCTAssertEqual(value.frame(at: time).head, distance, accuracy: 0.001)
                let expected = polyline[total.firstIndex { $0 >= distance }!]
                // Within the tolerance of the shared path sampling.
                XCTAssertLessThan(
                    simd_distance(value.course.sample(at: distance).position, expected), 1.5,
                    "\(path.rawValue) at \(distance)")
                distance += 7
            }
        }
    }

    func testShortPathNeverReachesTheSegmentLengthAndStillCollectsEverything() throws {
        let value = try flow(.short)
        XCTAssertLessThan(value.course.length, value.parameters.length)
        var gathered: Float = 0
        for time in stride(from: 0.0, to: value.cycle, by: 1.0 / 60) {
            let frame = value.frame(at: time)
            XCTAssertLessThanOrEqual(frame.head, value.course.length)
            XCTAssertGreaterThanOrEqual(frame.tail, 0)
            XCTAssertLessThanOrEqual(frame.tail, frame.head)
            XCTAssertGreaterThanOrEqual(frame.gathered, gathered)
            gathered = frame.gathered
        }
        XCTAssertEqual(gathered, value.parameters.length)
        let end = value.frame(at: value.collected + Flow.shrinking)
        XCTAssertEqual(end.visibility, 0)
        XCTAssertEqual(end.tail, value.course.length)
    }

    func testOutlineChangesWithoutJumps() throws {
        for path in TestPath.allCases {
            let value = try flow(path)
            // The widest radius at fixed points, a quarter frame apart.
            let points = stride(from: Float(0), through: value.course.length, by: 8).map {
                value.course.sample(at: $0).position
            }
            func cover(_ frame: Flow.Frame) -> [Float] {
                points.map { point in
                    frame.capsules.reduce(Float(-4)) { result, capsule in
                        let a = center(capsule.a)
                        let axis = center(capsule.b) - a
                        let t = min(
                            1,
                            max(
                                0,
                                simd_dot(point - a, axis) / max(simd_length_squared(axis), 1e-5)))
                        let radius = capsule.a.z + (capsule.b.z - capsule.a.z) * t
                        return max(result, radius - simd_distance(point, a + axis * t))
                    } * min(1, frame.visibility * 4)
                }
            }
            var previous = cover(value.frame(at: 0))
            for time in stride(from: 1.0 / 240, to: value.cycle, by: 1.0 / 240) {
                let next = cover(value.frame(at: time))
                for (a, b) in zip(previous, next) where a > 0 || b > 0 {
                    XCTAssertLessThan(abs(a - b), 5, "\(path.rawValue) at \(time)")
                }
                previous = next
            }
        }
    }

    func testRenderGeometryIsBoundedAndTilesAreLocalAndDisjoint() throws {
        for path in TestPath.allCases {
            var value = try flow(path)
            value.parameters.length = 2000
            value.parameters.width = 6
            for time in stride(from: 0.0, to: value.cycle, by: value.cycle / 97) {
                let frame = value.frame(at: time)
                XCTAssertLessThanOrEqual(frame.capsules.count, Flow.maximumCapsules)
                for capsule in frame.capsules {
                    for sample in [capsule.a, capsule.b] {
                        XCTAssertTrue((0..<4).allSatisfy { sample[$0].isFinite })
                        XCTAssertGreaterThanOrEqual(sample.z, 0)
                        XCTAssertLessThan(sample.z, value.parameters.width * 2)
                    }
                }
                let bins = Flow.tiles(frame.capsules, margin: 2)
                let origins = bins.tiles.map(\.origin)
                XCTAssertEqual(Set(origins.map { "\($0.x),\($0.y)" }).count, origins.count)
                for tile in bins.tiles {
                    XCTAssertEqual(tile.origin.x.truncatingRemainder(dividingBy: Flow.tileSize), 0)
                    XCTAssertEqual(tile.origin.y.truncatingRemainder(dividingBy: Flow.tileSize), 0)
                    XCTAssertGreaterThan(tile.count, 0)
                }
                let canvasTiles = TestPath.canvas / Flow.tileSize
                XCTAssertLessThan(Float(bins.tiles.count), canvasTiles.x * canvasTiles.y / 3)
            }
        }
    }

    private struct Target {
        let device: MTLDevice
        let queue: MTLCommandQueue
        let renderer: WSSSlimeFlowRenderer
        let texture: MTLTexture
        let width = Int(TestPath.canvas.x)
        let height = Int(TestPath.canvas.y)

        init() throws {
            device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
            queue = try XCTUnwrap(device.makeCommandQueue())
            renderer = try WSSSlimeFlowRenderer(device: device)
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm, width: Int(TestPath.canvas.x),
                height: Int(TestPath.canvas.y), mipmapped: false)
            descriptor.storageMode = .shared
            descriptor.usage = .renderTarget
            texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        }

        func render(
            _ frame: WSSSlimeFlow.Frame, look: WSSSlimeFlowRenderer.Look = .init(),
            tileSize: Float = WSSSlimeFlow.tileSize
        ) throws -> [UInt8] {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            let command = try XCTUnwrap(queue.makeCommandBuffer())
            let encoder = try XCTUnwrap(command.makeRenderCommandEncoder(descriptor: pass))
            renderer.encode(
                frame, look: look, canvas: TestPath.canvas, tileSize: tileSize, encoder: encoder)
            encoder.endEncoding()
            command.commit()
            command.waitUntilCompleted()
            XCTAssertEqual(command.status, .completed, String(describing: command.error))
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            pixels.withUnsafeMutableBytes {
                texture.getBytes(
                    $0.baseAddress!, bytesPerRow: width * 4,
                    from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            }
            return pixels
        }

        /// BGRA at a scene position.
        func pixel(_ pixels: [UInt8], _ point: SIMD2<Float>) -> [Int] {
            let index = (Int(point.y) * width + Int(point.x)) * 4
            return pixels[index..<index + 4].map(Int.init)
        }
    }

    func testMetalTilesLeaveNoSeamsAndNoHoles() throws {
        let target = try Target()
        for path in TestPath.allCases {
            var value = try flow(path)
            // Long enough to cover a turn or the crossing completely.
            value.parameters.length = 420
            for phase in [0.25, 0.5, 0.75, 1.0] {
                let frame = value.frame(at: Flow.emergence + (value.arrival - 0.8) * phase)
                let pixels = try target.render(frame)
                // One tile over everything is the reference without any boundary.
                let whole = try target.render(frame, tileSize: 1024)
                let different = zip(pixels, whole).filter { abs(Int($0) - Int($1)) > 1 }.count
                XCTAssertEqual(different, 0, "\(path.rawValue) \(phase)")
                // Every part of the visible centerline is covered.
                for capsule in frame.capsules where min(capsule.a.z, capsule.b.z) > 2 {
                    let middle = (center(capsule.a) + center(capsule.b)) / 2
                    XCTAssertGreaterThan(
                        target.pixel(pixels, middle)[3], 90, "\(path.rawValue) \(phase)")
                }
                XCTAssertEqual(pixels, try target.render(frame))
            }
        }
    }

    func testMetalOverlapsAddNoOpacity() throws {
        let target = try Target()
        var look = WSSSlimeFlowRenderer.Look()
        look.gloss = 0
        look.density = 0.3
        func capsule(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Flow.Capsule {
            .init(a: SIMD4(a.x, a.y, 20, 0), b: SIMD4(b.x, b.y, 20, 0))
        }
        func frame(_ capsules: [Flow.Capsule]) -> Flow.Frame {
            .init(capsules: capsules, visibility: 1, head: 0, tail: 0, gathered: 0)
        }
        let horizontal = capsule(SIMD2(100, 200), SIMD2(300, 200))
        let vertical = capsule(SIMD2(200, 100), SIMD2(200, 300))
        let single = try target.render(frame([horizontal]), look: look)
        let crossed = try target.render(frame([horizontal, vertical, horizontal]), look: look)
        let alpha = target.pixel(single, SIMD2(150, 200))[3]
        XCTAssertTrue((50...100).contains(alpha), "\(alpha)")
        XCTAssertEqual(target.pixel(crossed, SIMD2(200, 200))[3], alpha, accuracy: 2)
        XCTAssertEqual(target.pixel(crossed, SIMD2(150, 200))[3], alpha, accuracy: 2)
        XCTAssertLessThanOrEqual(
            stride(from: 3, to: crossed.count, by: 4).map { crossed[$0] }.max()!, 100)

        // The real crossing and the tight turn stay within the single layer maximum.
        for path in [TestPath.selfCrossing, .tightTurn] {
            var value = try flow(path)
            value.parameters.length = 420
            let pixels = try target.render(value.frame(at: value.arrival - 0.5), look: look)
            let highest = stride(from: 3, to: pixels.count, by: 4).map { pixels[$0] }.max()!
            XCTAssertLessThanOrEqual(highest, 100, path.rawValue)
        }
    }

    func testMetalMaterialSettingsActIndependently() throws {
        let target = try Target()
        let value = try flow(.straight)
        let frame = value.frame(at: 3)
        let base = try target.render(frame)
        func changed(_ change: (inout WSSSlimeFlowRenderer.Look) -> Void) throws -> [UInt8] {
            var look = WSSSlimeFlowRenderer.Look()
            change(&look)
            return try target.render(frame, look: look)
        }
        func alpha(_ pixels: [UInt8]) -> [UInt8] {
            stride(from: 3, to: pixels.count, by: 4).map { pixels[$0] }
        }
        func sum(_ pixels: [UInt8], _ channel: Int) -> Int {
            stride(from: channel, to: pixels.count, by: 4).reduce(0) { $0 + Int(pixels[$1]) }
        }
        let color = try changed { $0.color = .init(red: 0.1, green: 0.2, blue: 0.9) }
        XCTAssertEqual(alpha(color), alpha(base))
        XCTAssertGreaterThan(sum(color, 0), sum(base, 0))
        let reflection = try changed { $0.reflection = .init(red: 1, green: 0.2, blue: 0.2) }
        XCTAssertEqual(alpha(reflection), alpha(base))
        XCTAssertGreaterThan(
            sum(reflection, 2) - sum(reflection, 1), sum(base, 2) - sum(base, 1))
        let matte = try changed { $0.gloss = 0 }
        XCTAssertLessThan(sum(matte, 1), sum(base, 1))
        XCTAssertEqual(
            try changed {
                $0.gloss = 0
                $0.reflection = .init(red: 1, green: 0, blue: 0)
            }, matte)
        let faint = try changed { $0.opacity = 0.5 }
        XCTAssertEqual(Double(sum(faint, 3)) / Double(sum(base, 3)), 0.5, accuracy: 0.02)
        XCTAssertTrue(try changed { $0.opacity = 0 }.allSatisfy { $0 == 0 })
    }

    /// Two flanks meeting in a crease used to blend into a surface facing the
    /// viewer, which showed as a fine bright line in tight turns.
    func testMetalCreasesCatchNoLightAndOpenSurfacesKeepTheirs() throws {
        let target = try Target()
        func capsule(_ y: Float, reversed: Bool = false) -> Flow.Capsule {
            let a = SIMD4<Float>(100, y, 14, 0)
            let b = SIMD4<Float>(300, y, 14, 0)
            return reversed ? .init(a: b, b: a) : .init(a: a, b: b)
        }
        func render(_ capsules: [Flow.Capsule], gloss: Float) throws -> [UInt8] {
            var look = WSSSlimeFlowRenderer.Look()
            look.gloss = gloss
            return try target.render(
                .init(capsules: capsules, visibility: 1, head: 0, tail: 0, gathered: 0), look: look)
        }
        let legs = [capsule(190), capsule(210, reversed: true)]
        let glossy = try render(legs, gloss: 1)
        let matte = try render(legs, gloss: 0)
        let single = try render([capsule(190)], gloss: 1)
        var reflections = 0
        for x in stride(from: Float(120), to: 280, by: 3) {
            // Both pixel rows along the seam between the legs.
            for y: Float in [199.5, 200.5] {
                let point = SIMD2(x, y)
                for channel in 0..<4 {
                    XCTAssertEqual(
                        target.pixel(glossy, point)[channel], target.pixel(matte, point)[channel],
                        accuracy: 3, "crease at \(point)")
                }
            }
            // The free side of a leg is exactly what a single tube shows.
            for y: Float in [177.5, 182.5, 186.5, 190.5] {
                let point = SIMD2(x, y)
                XCTAssertEqual(target.pixel(glossy, point), target.pixel(single, point), "\(point)")
                reflections = max(
                    reflections, target.pixel(glossy, point)[1] - target.pixel(matte, point)[1])
            }
        }
        XCTAssertGreaterThan(reflections, 20)
        // The seam stays closed and as opaque as the body.
        XCTAssertGreaterThan(target.pixel(glossy, SIMD2(200, 200))[3], 150)

        // The tight turn and the crossing stay free of holes along their creases.
        for path in [TestPath.tightTurn, .selfCrossing] {
            var value = try flow(path)
            value.parameters.length = 420
            value.parameters.width = 40
            let frame = value.frame(at: value.arrival - 0.5)
            let pixels = try target.render(frame)
            for item in frame.capsules where min(item.a.z, item.b.z) > 4 {
                XCTAssertGreaterThan(
                    target.pixel(pixels, center(item.a))[3], 150, path.rawValue)
            }
        }
    }
}
