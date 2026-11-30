import Metal
import XCTest
import simd

@testable import Wupsy

/// The puddle material prototype of phase 5.1 A.
@MainActor final class WSSSlimePuddleTests: XCTestCase {
    private typealias Shape = WSSSlimePuddleShape
    private typealias Field = WSSSlimePuddleField

    private func field(
        _ shape: Shape, scale: SIMD2<Float> = SIMD2(repeating: 1), resolution: Float = 1,
        change: (inout Field.Parameters) -> Void = { _ in }
    ) throws -> Field {
        var parameters = Field.Parameters()
        parameters.undulation = 0
        change(&parameters)
        return try Field(
            mask: try shape.mask(resolution: resolution), size: shape.size * scale,
            parameters: parameters)
    }

    /// Connected inside areas, in texels.
    private func areas(_ field: Field) -> [Int] {
        var seen = field.distance.map { $0 >= 0 }
        var sizes: [Int] = []
        for start in seen.indices where !seen[start] {
            seen[start] = true
            var stack = [start]
            var count = 0
            while let i = stack.popLast() {
                count += 1
                for n in [i - 1, i + 1, i - field.width, i + field.width]
                where seen.indices.contains(n) && !seen[n] {
                    seen[n] = true
                    stack.append(n)
                }
            }
            sizes.append(count)
        }
        return sizes
    }

    // MARK: Shapes and fields

    func testShapesAreDeterministic() throws {
        for shape in Shape.allCases {
            XCTAssertEqual(try shape.mask(), try shape.mask(), shape.title)
        }
        XCTAssertNotEqual(
            try Shape.generated.mask(seed: 7), try Shape.generated.mask(seed: 8))
        XCTAssertNotEqual(
            try Shape.generated.mask(irregularity: 0.1), try Shape.generated.mask())
        let a = try field(.generated) { $0.undulation = 1 }
        let b = try field(.generated) { $0.undulation = 1 }
        XCTAssertEqual(a.texels, b.texels)
        XCTAssertNotEqual(
            a.texels,
            try field(.generated) {
                $0.undulation = 1
                $0.seed = 8
            }.texels)
    }

    func testShapesStayInsideTheirRectangle() throws {
        for shape in Shape.allCases {
            let mask = try shape.mask()
            for x in 0..<mask.width {
                XCTAssertEqual(mask.pixels[x], 0, shape.title)
                XCTAssertEqual(
                    mask.pixels[(mask.height - 1) * mask.width + x], 0, shape.title)
            }
            for y in 0..<mask.height {
                XCTAssertEqual(mask.pixels[y * mask.width], 0, shape.title)
                XCTAssertEqual(mask.pixels[y * mask.width + mask.width - 1], 0, shape.title)
            }
        }
    }

    func testHolesAndSeparateAreas() throws {
        let holes = try field(.holes)
        for center in [SIMD2<Float>(128, 118), SIMD2(292, 120), SIMD2(392, 138)] {
            let i = holes.index(at: center)
            XCTAssertGreaterThan(holes.distance[i], 0)
            XCTAssertEqual(holes.elevation[i], 0)
        }
        XCTAssertEqual(areas(holes).count, 1)
        let islands = try field(.islands)
        XCTAssertEqual(areas(islands).count, 7)
        let gap = islands.index(at: SIMD2(200, 100))
        XCTAssertGreaterThan(islands.distance[gap], 0)
        XCTAssertEqual(islands.elevation[gap], 0)
    }

    func testDistanceAndHeightProfile() throws {
        let flat = try field(.ellipse)
        func at(_ x: Float) -> Int { flat.index(at: SIMD2(x, 120)) }
        // The contour of the ellipse lies 16 px inside the left border.
        XCTAssertEqual(flat.distance[at(16)], 0, accuracy: 1.5)
        XCTAssertEqual(flat.distance[at(36)], -20, accuracy: 2)
        XCTAssertGreaterThan(flat.distance[at(4)], 8)
        XCTAssertLessThan(flat.elevation[at(20)], flat.elevation[at(36)])
        // A rounded rim facing outwards and a calm center without ridges.
        XCTAssertLessThan(flat.normal(at(19)).x, -0.5)
        XCTAssertLessThan(simd_length(flat.normal(at(240))), 0.2)
        let domed = try field(.ellipse) { $0.doming = 1 }
        let center = flat.index(at: SIMD2(240, 120))
        XCTAssertGreaterThan(domed.elevation[center], flat.elevation[center] * 1.4)
        let narrowRim = try field(.ellipse) { $0.rim = 12 }
        let wideRim = try field(.ellipse) { $0.rim = 36 }
        let inner = flat.index(at: SIMD2(40, 120))
        XCTAssertLessThan(
            simd_length(narrowRim.normal(inner)), simd_length(wideRim.normal(inner)))
    }

    func testNarrowAreasStayAndLieLower() throws {
        let field = try field(.narrow)
        let neck = field.index(at: SIMD2(214, 80))
        let wide = field.index(at: SIMD2(66, 100))
        XCTAssertLessThan(field.distance[neck], 0)
        XCTAssertGreaterThan(field.elevation[neck], 1)
        XCTAssertLessThan(field.elevation[neck], field.elevation[wide] * 0.7)
        XCTAssertEqual(areas(field).count, 1)
        XCTAssertEqual(areas(try self.field(.narrow, resolution: 0.5)).count, 1)
    }

    func testScalingKeepsTheRimWidthAndLimitsTheTexture() throws {
        let normal = try field(.ellipse)
        let stretched = try field(.ellipse, scale: SIMD2(1.8, 0.6))
        let padding = 2 * Field.padding
        XCTAssertEqual(stretched.size, SIMD2(480 * 1.8 + padding, 240 * 0.6 + padding))
        let a = normal.index(at: SIMD2(24, 120))
        let b = stretched.index(at: SIMD2(16 * 1.8 + 8, 72))
        XCTAssertEqual(
            simd_length(normal.normal(a)), simd_length(stretched.normal(b)), accuracy: 0.12)
        let large = try field(.large, scale: SIMD2(repeating: 2))
        XCTAssertEqual(large.width, Field.maximumSide)
        XCTAssertLessThanOrEqual(large.height, Field.maximumSide)
        XCTAssertGreaterThan(large.texelSize.x, 1.4)
    }
}
