import Metal
import XCTest
import simd

@testable import Wupsy

/// The shared path consumers with tables of the refinement stages, up to 4097 samples.
@MainActor final class WSSPathStageConsumersTests: XCTestCase {
    private typealias Tests = WSSPathSamplingStagesTests
    private let size = SIMD2(8000.0, 4000.0)

    /// Paths whose smallest stage is each of 1025, 2049 and 4097 (zigzags that are too
    /// sharp for the stage below).
    private func staged() throws -> [(Int, WSSMusicNotesPath)] {
        let region = Tests.region(size.x, size.y)
        var result: [Int: WSSMusicNotesPath] = [:]
        for (anchors, interior, length) in [
            (8, 60.0, 3000.0), (8, 60, 6000), (8, 17, 12000), (8, 30, 12000), (8, 17, 6000),
        ] {
            for seed in 0..<6 as Range<UInt64> {
                let path = Tests.zigzag(
                    anchors: anchors, interior: interior, length: length, in: size, seed: seed)
                if let count = try? path.prepare(in: region).samples.count, count > 513,
                    result[count] == nil
                {
                    result[count] = path
                }
            }
        }
        XCTAssertEqual(Set(result.keys), [1025, 2049, 4097])
        return result.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    func testSlimeFlowFollowsThePathAlongItsArcWithAndWithoutPerspective() throws {
        let region = Tests.region(size.x, size.y)
        for (count, path) in try staged() {
            for useDepth in [false, true] {
                var layer = WSSSlimeLayer(transform: .init(center: [100, 100], size: [32, 32]))
                layer.configuration.mode = .surfaceFlow
                layer.flowRegion = .init(x: 0, y: 0, width: Float(size.x), height: Float(size.y))
                layer.path = path
                if useDepth {
                    var perspective = WSSPathPerspective()
                    perspective.enabled = true
                    perspective.start = 50
                    perspective.end = 155
                    layer.perspective = perspective
                }
                let flow = try layer.flow(canvasHeight: Float(size.y))
                let course = flow.course
                let table = try path.prepare(in: region)
                XCTAssertEqual(table.samples.count, count)
                XCTAssertEqual(Double(course.geometricLength), table.length, accuracy: 0.5)
                let line = try path.staffCenterline(scale: size)
                var total = 0.0
                var cumulative = [0.0]
                for index in 1..<line.points.count {
                    total += simd_distance(line.points[index - 1], line.points[index])
                    cumulative.append(total)
                }
                for step in 0...20 {
                    let material = course.length * Float(step) / 20
                    let along = Double(course.authoredProgress(atMaterial: material)) * total
                    let upper = cumulative.firstIndex { $0 >= along } ?? cumulative.count - 1
                    let lower = max(0, upper - 1)
                    let span = cumulative[upper] - cumulative[lower]
                    let fraction = span > 0 ? (along - cumulative[lower]) / span : 0
                    let exact =
                        line.points[lower] + (line.points[upper] - line.points[lower]) * fraction
                    let expected = SIMD2(
                        table.origin.x + exact.x, size.y - table.origin.y - exact.y)
                    let found = SIMD2<Double>(course.sample(at: material).position)
                    XCTAssertLessThanOrEqual(
                        simd_distance(found, expected), 2.0005,
                        "\(count) \(useDepth) step \(step)")
                }
                // The animation runs through its whole cycle on the large table.
                var seen = 0
                for step in 0..<40 {
                    seen += flow.frame(at: flow.cycle * Double(step) / 40).capsules.count
                }
                XCTAssertGreaterThan(seen, 0, "\(count)")
            }
        }
    }

    func testMusicNotesAndParticlesPreparePathsOfEveryStage() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let region = Tests.region(size.x, size.y)
        for (count, path) in try staged() {
            let table = try path.prepare(in: region)
            let prepared = try WSSMusicNotesRenderer.PreparedPath(table, device: device)
            XCTAssertEqual(prepared.sampleCount, count)
            XCTAssertEqual(
                prepared.buffer.length, count * MemoryLayout<WSSMusicNotesPath.Table.Sample>.stride)
            XCTAssertEqual(prepared.length, table.length)

            let source = WSSParticlesLayer.Source.bezier(region: region, path: path)
            let particles = try XCTUnwrap(WSSParticlesRenderer.Path(source, device: device))
            XCTAssertEqual(particles.segments, count - 1)
            XCTAssertEqual(particles.length, table.length)
            XCTAssertEqual(particles.buffer.length, count * MemoryLayout<SIMD4<Float>>.stride)
            XCTAssertFalse(particles.closed)
        }
    }

    func testTableMemoryByStage() {
        let stride = MemoryLayout<WSSMusicNotesPath.Table.Sample>.stride
        XCTAssertEqual(stride, 16)
        XCTAssertEqual(
            [257, 513, 1025, 2049, 4097].map { $0 * stride }, [4112, 8208, 16400, 32784, 65552])
    }
}
