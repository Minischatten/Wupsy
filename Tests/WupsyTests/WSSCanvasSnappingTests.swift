import XCTest
import simd

@testable import Wupsy

final class WSSCanvasSnappingTests: XCTestCase {
    private let canvas = SIMD2<Float>(400, 300)

    private func transform(
        size: SIMD2<Float> = SIMD2(40, 20), scale: SIMD2<Float> = SIMD2(1, 1), rotation: Float = 0
    ) -> WSSImageTransform {
        WSSImageTransform(center: .zero, size: size, scale: scale, rotation: rotation)
    }

    private func snap(_ bounds: WSSSnapBounds, content: Bool = false) -> WSSCanvasSnap {
        WSSCanvasSnap(bounds: bounds, canvas: canvas, showsContent: content)
    }

    func testAllSixTargetsAndIndependentAxes() {
        let bounds = WSSSnapBounds.full(transform())
        for (x, line) in [(Float(23), Float(0)), (197, 200), (377, 400)] {
            var value = snap(bounds)
            let result = value.apply(SIMD2(x, 80), zoom: 1, suspended: false)
            XCTAssertEqual(result.y, 80)
            XCTAssertEqual(value.display?.vertical, [line])
            XCTAssertEqual(value.display?.horizontal, [])
        }
        for (y, line) in [(Float(13), Float(0)), (153, 150), (287, 300)] {
            var value = snap(bounds)
            let result = value.apply(SIMD2(80, y), zoom: 1, suspended: false)
            XCTAssertEqual(result.x, 80)
            XCTAssertEqual(value.display?.horizontal, [line])
            XCTAssertEqual(value.display?.vertical, [])
        }
        var corner = snap(bounds)
        XCTAssertEqual(corner.apply(SIMD2(24, 286), zoom: 1, suspended: false), SIMD2(20, 290))
        XCTAssertEqual(corner.display, WSSSnapDisplay(vertical: [0], horizontal: [300]))
    }

    func testThresholdIsMeasuredInViewPoints() {
        for zoom in [0.05, 1.0, 4.0] {
            // A wide canvas keeps the other targets out of reach at the smallest zoom.
            let bounds = WSSSnapBounds.full(transform())
            func snap(_ bounds: WSSSnapBounds) -> WSSCanvasSnap {
                WSSCanvasSnap(bounds: bounds, canvas: SIMD2(4000, 300), showsContent: false)
            }
            var near = snap(bounds)
            let inside = near.apply(SIMD2(20 + Float(6.9 / zoom), 80), zoom: zoom, suspended: false)
            XCTAssertEqual(inside.x, 20, "zoom \(zoom)")
            var far = snap(bounds)
            let free = Float(20 + 7.2 / zoom)
            XCTAssertEqual(far.apply(SIMD2(free, 80), zoom: zoom, suspended: false).x, free)
        }
    }

    func testHoldsUntilReleaseThresholdWithoutFlutter() {
        var value = snap(.full(transform()))
        func x(_ free: Float) -> Float {
            value.apply(SIMD2(free, 80), zoom: 1, suspended: false).x
        }
        XCTAssertEqual(x(28), 28)
        XCTAssertEqual(x(26.5), 20)
        XCTAssertEqual(x(29), 20)
        XCTAssertEqual(x(30.9), 20)
        XCTAssertEqual(x(31.2), 31.2)
        // Leaving does not catch again before the engage distance.
        XCTAssertEqual(x(29), 29)
        XCTAssertEqual(x(26), 20)
    }

    func testNearbyTargetsTakeOverOnlyWhenClearlyNearer() {
        // 6 units narrower than the canvas: left 197, middle 200, right 203.
        var value = snap(.full(transform(size: SIMD2(394, 20))))
        func x(_ free: Float) -> Float {
            value.apply(SIMD2(free, 80), zoom: 1, suspended: false).x
        }
        XCTAssertEqual(x(196), 197)
        XCTAssertEqual(x(198.6), 197)
        XCTAssertEqual(x(199.4), 197)
        XCTAssertEqual(x(199.6), 200)
        XCTAssertEqual(x(198.6), 200)
        XCTAssertEqual(x(202.6), 203)
    }

    func testTieChoosesTheMiddleAndCoincidingTargetsShowAllLines() {
        var tie = snap(.full(transform(size: SIMD2(392, 20))))
        XCTAssertEqual(tie.apply(SIMD2(198, 80), zoom: 1, suspended: false).x, 200)
        var exact = snap(.full(transform(size: SIMD2(400, 300))))
        XCTAssertEqual(exact.apply(SIMD2(203, 147), zoom: 1, suspended: false), SIMD2(200, 150))
        XCTAssertEqual(exact.display?.vertical, [0, 200, 400])
        XCTAssertEqual(exact.display?.horizontal, [0, 150, 300])
    }

    func testSnappedEdgesAreExactForRotationScaleAndOversizedImages() {
        let cases = [
            transform(rotation: .pi / 4), transform(rotation: .pi / 2),
            transform(scale: SIMD2(2.3, 0.7), rotation: 0.4),
            transform(size: SIMD2(900, 700)), transform(scale: SIMD2(1.37, 3.11)),
        ]
        for t in cases {
            let bounds = WSSSnapBounds.full(t)
            var low = snap(bounds)
            let a = low.apply(
                SIMD2(-bounds.minimum.x + 3, -bounds.minimum.y - 3), zoom: 1, suspended: false)
            XCTAssertEqual(a.x + bounds.minimum.x, 0, accuracy: 0.001)
            XCTAssertEqual(a.y + bounds.minimum.y, 0, accuracy: 0.001)
            var high = snap(bounds)
            let b = high.apply(canvas - bounds.maximum + SIMD2(4, -4), zoom: 1, suspended: false)
            XCTAssertEqual(b.x + bounds.maximum.x, 400, accuracy: 0.001)
            XCTAssertEqual(b.y + bounds.maximum.y, 300, accuracy: 0.001)
            // The outermost corner defines the box.
            let corners = WSSCanvasInteractionGeometry.corners.map { t.point($0) }
            XCTAssertEqual(corners.map(\.x).min()!, bounds.minimum.x, accuracy: 0.001)
            XCTAssertEqual(corners.map(\.y).max()!, bounds.maximum.y, accuracy: 0.001)
        }
    }

    func testSuspendingLetsGoAndHidesLines() {
        var value = snap(.full(transform()))
        XCTAssertEqual(value.apply(SIMD2(23, 80), zoom: 1, suspended: false).x, 20)
        XCTAssertEqual(value.apply(SIMD2(23, 80), zoom: 1, suspended: true).x, 23)
        XCTAssertNil(value.display)
        // Nothing is held afterwards: 9 points away stays free.
        XCTAssertEqual(value.apply(SIMD2(29, 80), zoom: 1, suspended: false).x, 29)
    }

    func testAsymmetricContentBoundsUseContentEdgesAndContentMiddle() {
        // Local content: x -0.25...0.25, y 0.1...0.4 of a 40 × 20 image.
        let content = WSSImageContent.hull([
            SIMD2(-0.25, 0.1), SIMD2(0.25, 0.1), SIMD2(0.25, 0.4), SIMD2(-0.25, 0.4),
        ])
        let bounds = WSSSnapBounds.content(content, transform: transform())
        XCTAssertEqual(bounds.minimum.x, -10, accuracy: 0.0001)
        XCTAssertEqual(bounds.minimum.y, 2, accuracy: 0.0001)
        XCTAssertEqual(bounds.maximum.y, 8, accuracy: 0.0001)
        var value = snap(bounds, content: true)
        let result = value.apply(SIMD2(12, 147), zoom: 1, suspended: false)
        XCTAssertEqual(result.x, 10, accuracy: 0.0001)
        XCTAssertEqual(result.y, 145, accuracy: 0.0001)
        XCTAssertEqual(value.display?.contentMinimum?.x ?? -1, 0, accuracy: 0.0001)
        XCTAssertEqual(value.display?.contentMaximum?.y ?? -1, 153, accuracy: 0.0001)
        for fallback in [WSSImageContent.full, .empty] {
            XCTAssertEqual(
                WSSSnapBounds.content(fallback, transform: transform()), .full(transform()))
        }
    }
}
