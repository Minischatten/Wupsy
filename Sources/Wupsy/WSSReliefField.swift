import Foundation
import Metal
import simd

/// Shape data for raised surfaces, computed from any coverage mask: it knows nothing about
/// notes. All lengths are in motif units, the motif height is 1. Y points down.
struct WSSReliefField {
    /// The 16-bit values cover ±0.5 motif units.
    static let range: Float = 0.5

    let width, height: Int
    /// Distance to the contour (negative inside), bulge √(2u) and the slope of u, where u
    /// solves ∇²u = −1 with u = 0 on the contour. In a stroke of half width r the bulge is a
    /// round rod exactly, wide areas rise further towards their middle.
    var texels: [SIMD4<Int16>]
    /// Only for strokes that pass over each other: distance to the whole shape, how much the
    /// upper stroke shades the lower one, and distance to the upper stroke at the crossing.
    var crossings: [SIMD4<Int16>]?

    static func encoded(_ value: Float) -> Int16 {
        Int16(simd_clamp(value / range, -1, 1) * 32767)
    }

    /// `scale` is the number of texels per motif height. The mask needs an empty border.
    init(mask: [Float], width: Int, height: Int, scale: Int) throws {
        self.width = width
        self.height = height
        let count = width * height
        // Edge texels start with the distance their coverage tells.
        let (outside, nearest) = Self.squaredDistances(width, height) { i in
            let a = mask[i]
            return a <= 0 ? .infinity : a >= 1 ? 0 : max(0, 0.5 - a) * max(0, 0.5 - a)
        }
        let (inside, _) = Self.squaredDistances(width, height) { i in
            let a = mask[i]
            return a >= 1 ? .infinity : a <= 0 ? 0 : max(0, a - 0.5) * max(0, a - 0.5)
        }
        try Task.checkCancellation()
        var distance = [Float](repeating: 0, count: count)
        for i in 0..<count { distance[i] = outside[i].squareRoot() - inside[i].squareRoot() }
        Self.smoothContour(&distance, mask: mask, width: width, height: height)
        let isInside = distance.map { $0 < 0 }
        let bulge = try Self.bulge(distance, inside: isInside, width: width, height: height)
        var slope = Self.slope(
            of: bulge, distance: distance, inside: isInside, width: width, height: height)
        Self.continueOutside(
            &slope, distance: &distance, inside: isInside, nearest: nearest, width: width,
            height: height)
        let unit = 1 / Float(scale)
        texels = (0..<count).map { i in
            SIMD4(
                Self.encoded(distance[i] * unit),
                Self.encoded((2 * max(bulge[i], 0)).squareRoot() * unit),
                Self.encoded(slope[i].x * unit), Self.encoded(slope[i].y * unit))
        }
    }

    init(
        width: Int, height: Int, texels: [SIMD4<Int16>], crossings: [SIMD4<Int16>]
    ) {
        self.width = width
        self.height = height
        self.texels = texels
        self.crossings = crossings
    }

    /// Close to the contour the distance comes from the slightly blurred coverage. That takes
    /// the ripple of the texel estimate out of straight and round edges. Hairlines, where
    /// both sides are near, keep their estimate.
    private static func smoothContour(
        _ distance: inout [Float], mask: [Float], width: Int, height: Int
    ) {
        let blurred = Self.blurred(mask, width: width, height: height, passes: 2)
        let original = distance
        for y in 3..<(height - 3) {
            for x in 3..<(width - 3) {
                let i = y * width + x
                let old = original[i]
                guard abs(old) < 1.6 else { continue }
                var low: Float = 0
                var high: Float = 0
                for b in stride(from: -3, through: 3, by: 3) {
                    for a in stride(from: -3, through: 3, by: 3) {
                        low = min(low, original[i + b * width + a])
                        high = max(high, original[i + b * width + a])
                    }
                }
                guard low < -1.8, high > 1.8 else { continue }
                // Inverse of the blurred edge, a normal distribution with deviation 1.04.
                let p = simd_clamp(blurred[i], 0.02, 0.98)
                let t = (-2 * log(min(p, 1 - p))).squareRoot()
                let z = t - (2.30753 + 0.27061 * t) / (1 + 0.99229 * t + 0.04481 * t * t)
                let new = (p < 0.5 ? z : -z) * 1.04
                distance[i] = old + (new - old) * (1 - simd_smoothstep(1.0, 1.6, abs(old)))
            }
        }
    }

    /// Every pass adds a variance of half a texel. The border stays as it is.
    private static func blurred(_ values: [Float], width: Int, height: Int, passes: Int)
        -> [Float]
    {
        var result = values
        for _ in 0..<passes {
            let a = result
            for y in 1..<(height - 1) {
                for x in 1..<(width - 1) {
                    let i = y * width + x
                    let sides = a[i - 1] + a[i + 1] + a[i - width] + a[i + width]
                    let corners =
                        a[i - 1 - width] + a[i + 1 - width] + a[i - 1 + width] + a[i + 1 + width]
                    result[i] = (4 * a[i] + 2 * sides + corners) / 16
                }
            }
        }
        return result
    }

    /// Continues the slope beyond the contour for thicker outlines and evens out the steps
    /// that whole texels leave in the distance. Ridges and corners keep the exact distance.
    private static func continueOutside(
        _ slope: inout [SIMD2<Float>], distance: inout [Float], inside: [Bool], nearest: [Int],
        width: Int, height: Int
    ) {
        let even = blurred(distance, width: width, height: height, passes: 12)
        // How steeply the shape begins at the nearest contour point.
        var steepness = slope.map(simd_length)
        for i in steepness.indices where !inside[i] {
            var j = nearest[i]
            if !inside[j] {
                // That contour texel is covered by less than half.
                var deepest: Float = 0
                for step in [
                    -width, width, -1, 1, -width - 1, 1 - width, width - 1, width + 1,
                ] {
                    let k = j + step
                    if inside.indices.contains(k), inside[k], distance[k] < deepest {
                        deepest = distance[k]
                        j = k
                    }
                }
            }
            steepness[i] = simd_length(slope[j])
        }
        let evenSteepness = blurred(steepness, width: width, height: height, passes: 12)
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let i = y * width + x
                let g = SIMD2(even[i + 1] - even[i - 1], even[i + width] - even[i - width]) / 2
                let length = simd_length(g)
                let share =
                    simd_smoothstep(0.95, 0.99, length)
                    * simd_smoothstep(1.2, 2.4, abs(distance[i]))
                distance[i] += (even[i] - distance[i]) * share
                guard length > 0.01 else { continue }
                // The distance grows outwards, the slope points inwards.
                if !inside[i] {
                    slope[i] = -g / length * evenSteepness[i]
                } else {
                    let direction = -g / length * simd_length(slope[i])
                    let near =
                        (1 - simd_smoothstep(3, 7, -distance[i]))
                        * simd_smoothstep(0.95, 0.99, length)
                    slope[i] += (direction - slope[i]) * near
                }
            }
        }
    }

    /// One-sided at the contour, then lightly smoothed inside the shape only, which keeps
    /// the texel steps out of the highlights.
    private static func slope(
        of u: [Float], distance d: [Float], inside: [Bool], width: Int, height: Int
    ) -> [SIMD2<Float>] {
        var result = [SIMD2<Float>](repeating: .zero, count: u.count)
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let i = y * width + x
                guard inside[i] else { continue }
                func axis(_ step: Int) -> Float {
                    let a = inside[i + step]
                    let b = inside[i - step]
                    if a && b { return (u[i + step] - u[i - step]) / 2 }
                    let ha = a ? 1 : max(d[i] / (d[i] - d[i + step]), 0.3)
                    let hb = b ? 1 : max(d[i] / (d[i] - d[i - step]), 0.3)
                    let ua = a ? u[i + step] : 0
                    let ub = b ? u[i - step] : 0
                    return hb / (ha * (ha + hb)) * (ua - u[i])
                        + ha / (hb * (ha + hb)) * (u[i] - ub)
                }
                result[i] = SIMD2(axis(1), axis(width))
            }
        }
        let neighbors: [(Int, Float)] = [
            (1, 2), (-1, 2), (width, 2), (-width, 2), (width + 1, 1), (width - 1, 1),
            (1 - width, 1), (-1 - width, 1),
        ]
        for _ in 0..<2 {
            let old = result
            for y in 1..<(height - 1) {
                for x in 1..<(width - 1) {
                    let i = y * width + x
                    guard inside[i] else { continue }
                    var sum = old[i] * 4
                    var weight: Float = 4
                    for (offset, k) in neighbors where inside[i + offset] {
                        sum += old[i + offset] * k
                        weight += k
                    }
                    result[i] = sum / weight
                }
            }
        }
        return result
    }

    /// Exact squared distances (Felzenszwalb and Huttenlocher) with their source texel.
    private static func squaredDistances(
        _ width: Int, _ height: Int, _ start: (Int) -> Float
    ) -> ([Float], [Int]) {
        var grid = (0..<width * height).map(start)
        var source = Array(0..<width * height)
        let longest = max(width, height)
        var f = [Float](repeating: 0, count: longest)
        var from = [Int](repeating: 0, count: longest)
        var hull = [Int](repeating: 0, count: longest)
        var limits = [Float](repeating: 0, count: longest + 1)
        for vertical in [true, false] {
            let n = vertical ? height : width
            let step = vertical ? width : 1
            for line in 0..<(vertical ? width : height) {
                let origin = vertical ? line : line * width
                for i in 0..<n {
                    f[i] = grid[origin + i * step]
                    from[i] = source[origin + i * step]
                }
                var k = -1
                for q in 0..<n where f[q].isFinite {
                    var s = -Float.infinity
                    while k >= 0 {
                        let p = hull[k]
                        s = ((f[q] - f[p]) + Float(q * q - p * p)) / Float(2 * (q - p))
                        if s > limits[k] { break }
                        k -= 1
                    }
                    if k < 0 { s = -.infinity }
                    k += 1
                    hull[k] = q
                    limits[k] = s
                    limits[k + 1] = .infinity
                }
                guard k >= 0 else { continue }
                var j = 0
                for q in 0..<n {
                    while limits[j + 1] < Float(q) { j += 1 }
                    let p = hull[j]
                    grid[origin + q * step] = Float((q - p) * (q - p)) + f[p]
                    source[origin + q * step] = from[p]
                }
            }
        }
        return (grid, source)
    }

    /// Solves ∇²u = −1 from coarse to fine with over-relaxation.
    private static func bulge(
        _ distance: [Float], inside: [Bool], width: Int, height: Int
    ) throws -> [Float] {
        struct Edge {
            var index: Int
            var weights: SIMD4<Float>
            var scale: Float
        }
        var coarse: [Float] = []
        var coarseWidth = 0
        var coarseHeight = 0
        var factor = 1
        while min(width, height) / (factor * 2) >= 24 { factor *= 2 }
        while true {
            try Task.checkCancellation()
            let w = (width + factor - 1) / factor
            let h = (height + factor - 1) / factor
            var a = [Float](repeating: 1, count: w * h)
            for y in 0..<h {
                for x in 0..<w {
                    if factor == 1 {
                        let d = distance[y * width + x]
                        a[y * w + x] = inside[y * width + x] ? min(d, -1e-3) : max(d, 1e-3)
                        continue
                    }
                    let i =
                        min(y * factor + factor / 2, height - 1) * width
                        + min(x * factor + factor / 2, width - 1)
                    let sum =
                        distance[i] + distance[i - 1] + distance[i - width]
                        + distance[i - width - 1]
                    a[y * w + x] = sum / 4 / Float(factor)
                }
            }
            var u = [Float](repeating: 0, count: w * h)
            var core: [Int] = []
            var edges: [Edge] = []
            var depth: Float = 1
            for y in 1..<(h - 1) {
                for x in 1..<(w - 1) {
                    let i = y * w + x
                    guard a[i] < 0 else { continue }
                    depth = max(depth, -a[i])
                    if !coarse.isEmpty {
                        let px = max(0, (Float(x) + 0.5) / 2 - 0.5)
                        let py = max(0, (Float(y) + 0.5) / 2 - 0.5)
                        let x0 = min(Int(px), coarseWidth - 2)
                        let y0 = min(Int(py), coarseHeight - 2)
                        let fx = px - Float(x0)
                        let fy = py - Float(y0)
                        let o = y0 * coarseWidth + x0
                        let top = coarse[o] * (1 - fx) + coarse[o + 1] * fx
                        let bottom =
                            coarse[o + coarseWidth] * (1 - fx) + coarse[o + coarseWidth + 1] * fx
                        u[i] = 4 * (top * (1 - fy) + bottom * fy)
                    }
                    if a[i + 1] < 0 && a[i - 1] < 0 && a[i + w] < 0 && a[i - w] < 0 {
                        core.append(i)
                        continue
                    }
                    func gap(_ j: Int) -> Float { a[j] < 0 ? 1 : max(a[i] / (a[i] - a[j]), 0.1) }
                    let e = gap(i + 1)
                    let g = gap(i - 1)
                    let s = gap(i + w)
                    let n = gap(i - w)
                    edges.append(
                        Edge(
                            index: i,
                            weights: SIMD4(
                                a[i + 1] < 0 ? 2 / (e * (e + g)) : 0,
                                a[i - 1] < 0 ? 2 / (g * (e + g)) : 0,
                                a[i + w] < 0 ? 2 / (s * (s + n)) : 0,
                                a[i - w] < 0 ? 2 / (n * (s + n)) : 0),
                            scale: 1 / (2 / (e * g) + 2 / (s * n))))
                }
            }
            let relaxation = 2 / (1 + sin(Float.pi / (2 * depth + 2)))
            let rounds = min(max(Int(3 * depth), 24), factor == 1 ? 60 : 120)
            u.withUnsafeMutableBufferPointer { u in
                for _ in 0..<rounds {
                    for i in core {
                        let mean = (1 + u[i + 1] + u[i - 1] + u[i + w] + u[i - w]) / 4
                        u[i] += relaxation * (mean - u[i])
                    }
                    for edge in edges {
                        let i = edge.index
                        let near = SIMD4(u[i + 1], u[i - 1], u[i + w], u[i - w])
                        u[i] = max((1 + (edge.weights * near).sum()) * edge.scale, 0)
                    }
                }
            }
            if factor == 1 { return u }
            coarse = u
            coarseWidth = w
            coarseHeight = h
            factor /= 2
        }
    }
}

extension WSSReliefField {
    /// Four values and all smaller levels.
    static func descriptor(width: Int, height: Int) -> MTLTextureDescriptor {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Snorm, width: width, height: height, mipmapped: true)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        return descriptor
    }

    /// Uploads the texels with all smaller levels, averaged here without a GPU pass.
    static func texture(
        _ texels: [SIMD4<Int16>], width: Int, height: Int, device: MTLDevice
    ) throws -> MTLTexture {
        let descriptor = Self.descriptor(width: width, height: height)
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw WSSSceneError.preparationFailed("relief texture")
        }
        var level = texels
        var w = width
        var h = height
        for index in 0..<descriptor.mipmapLevelCount {
            level.withUnsafeBytes {
                texture.replace(
                    region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: index,
                    withBytes: $0.baseAddress!, bytesPerRow: w * MemoryLayout<SIMD4<Int16>>.stride)
            }
            let nextWidth = max(1, w / 2)
            let nextHeight = max(1, h / 2)
            var next: [SIMD4<Int16>] = []
            next.reserveCapacity(nextWidth * nextHeight)
            for y in 0..<nextHeight {
                let top = min(2 * y, h - 1) * w
                let bottom = min(2 * y + 1, h - 1) * w
                for x in 0..<nextWidth {
                    let left = min(2 * x, w - 1)
                    let right = min(2 * x + 1, w - 1)
                    var sum = SIMD4<Int32>.zero
                    for i in [top + left, top + right, bottom + left, bottom + right] {
                        sum &+= SIMD4<Int32>(truncatingIfNeeded: level[i])
                    }
                    next.append(SIMD4<Int16>(truncatingIfNeeded: sum / 4))
                }
            }
            level = next
            w = nextWidth
            h = nextHeight
        }
        return texture
    }
}
