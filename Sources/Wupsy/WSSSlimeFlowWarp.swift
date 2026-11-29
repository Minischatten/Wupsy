import Foundation

extension WSSSlimeFlow {
    /// The perspective along one course: the size factor and the mapping between
    /// material coordinates and path arc length. A material coordinate `u` counts
    /// pixels at 100 %, u = ∫ ds / f(s), so that width, length and speed scale
    /// together.
    struct Warp: Equatable {
        /// Factors at the start and the end of the course.
        let first: Double
        let last: Double
        let pathLength: Double

        init(_ perspective: WSSPathPerspective, pathLength: Float, reversed: Bool) {
            let factors = perspective.factors
            first = Double(reversed ? factors.y : factors.x)
            last = Double(reversed ? factors.x : factors.y)
            self.pathLength = Double(pathLength)
        }

        var largest: Float { Float(max(first, last)) }

        /// Relative change of the factor from start to end.
        private var change: Double { (last - first) / first }

        // log1p(x)/x and expm1(x)/x, continuous through zero.
        private static func logRatio(_ x: Double) -> Double {
            abs(x) < 1e-8 ? 1 - x / 2 : log1p(x) / x
        }
        private static func expRatio(_ x: Double) -> Double {
            abs(x) < 1e-8 ? 1 + x / 2 : expm1(x) / x
        }

        /// Length of the course as the material measures it.
        var length: Double { pathLength / first * Self.logRatio(change) }

        func material(atPath s: Double) -> Double {
            let q = min(1, max(0, s / pathLength))
            return pathLength / first * q * Self.logRatio(change * q)
        }

        func path(atMaterial u: Double) -> Double {
            let clamped = min(length, max(0, u))
            let v = first * clamped / pathLength
            return pathLength * v * Self.expRatio(change * v)
        }

        /// The factor at a material coordinate.
        func factor(atMaterial u: Double) -> Float {
            let q = min(1, max(0, path(atMaterial: u) / pathLength))
            return Float(first + (last - first) * q)
        }
    }
}
