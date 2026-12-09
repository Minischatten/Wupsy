import Foundation
import simd

/// The static surface of a puddle, derived once from its mask at the size shown:
/// signed distance, domed height and surface normals in local scene pixels.
/// Rotating or moving the puddle reuses it; a new mask, size or profile does not.
struct WSSSlimePuddleField {
    struct Parameters: Hashable {
        /// Width of the rounded rim in scene pixels.
        var rim: Float = 22
        /// From a flat middle (0) to a domed surface (1).
        var doming: Float = 0
        /// Strength of the gentle large undulations; 1 as accepted.
        var undulation: Float = 1
        var seed: UInt32 = 7
    }

    /// Longest side of the derived textures; larger puddles are coarser.
    static let maximumSide = 1024
    /// Room around the mask, also for the short contour bulges of impacts.
    static let padding: Float = 10

    let width: Int
    let height: Int
    /// Scene pixels covered by the field, including the padding.
    let size: SIMD2<Float>
    /// Signed distance to the contour in scene pixels, negative inside.
    let distance: [Float]
    /// Surface height in scene pixels, zero outside.
    let elevation: [Float]
    /// Normal x and y, distance / `distanceRange` and thickness per texel.
    let texels: [SIMD4<Int16>]

    static let distanceRange: Float = 64

    var texelSize: SIMD2<Float> { size / SIMD2(Float(width), Float(height)) }

    func index(at local: SIMD2<Float>) -> Int {
        let p = (local + SIMD2(repeating: Self.padding)) / texelSize
        let x = min(max(Int(p.x), 0), width - 1)
        let y = min(max(Int(p.y), 0), height - 1)
        return y * width + x
    }

    /// Bilinear signed distance at a local position, outside beyond the field.
    func signedDistance(at local: SIMD2<Float>) -> Float {
        Self.sample(distance, width: width, height: height, size: size, at: local)
    }

    static func sample(
        _ distance: [Float], width: Int, height: Int, size: SIMD2<Float>, at local: SIMD2<Float>
    ) -> Float {
        let texelSize = size / SIMD2(Float(width), Float(height))
        let p = (local + SIMD2(repeating: Self.padding)) / texelSize - SIMD2(repeating: 0.5)
        guard p.x > -0.5, p.y > -0.5, p.x < Float(width) - 0.5, p.y < Float(height) - 0.5
        else { return Self.distanceRange }
        let x0 = max(0, Int(p.x.rounded(.down)))
        let y0 = max(0, Int(p.y.rounded(.down)))
        let x1 = min(x0 + 1, width - 1)
        let y1 = min(y0 + 1, height - 1)
        let f = simd_clamp(p - SIMD2(Float(x0), Float(y0)), .zero, SIMD2(repeating: 1))
        let upper = distance[y0 * width + x0] * (1 - f.x) + distance[y0 * width + x1] * f.x
        let lower = distance[y1 * width + x0] * (1 - f.x) + distance[y1 * width + x1] * f.x
        return upper * (1 - f.y) + lower * f.y
    }

    func normal(_ index: Int) -> SIMD2<Float> {
        SIMD2(Float(texels[index].x), Float(texels[index].y)) / 32767
    }

    /// The same puddle with a drain: the opening cut out of the contour and the lowering
    /// part of the normals and thickness. Height stays that of the slime.
    init(_ field: WSSSlimePuddleField, drained texels: [SIMD4<Int16>], distance: [Float]) {
        width = field.width
        height = field.height
        size = field.size
        self.distance = distance
        elevation = field.elevation
        self.texels = texels
    }

    /// A rectangle without material, which needs no distances or heights.
    init(emptyRectangle local: SIMD2<Float>) {
        width = 3
        height = 3
        size = local + SIMD2(repeating: 2 * Self.padding)
        distance = [Float](repeating: Self.distanceRange, count: 9)
        elevation = [Float](repeating: 0, count: 9)
        texels = [SIMD4<Int16>](repeating: SIMD4(0, 0, 32767, 0), count: 9)
    }

    /// `size` is the puddle rectangle in scene pixels; the mask is stretched to it.
    /// Throws only on cancellation, between its steps.
    init(mask: WSSMaskBitmap, size local: SIMD2<Float>, parameters: Parameters) throws {
        try Task.checkCancellation()
        let total = local + SIMD2(repeating: 2 * Self.padding)
        let scale = min(1, Float(Self.maximumSide) / max(total.x, total.y))
        let width = max(3, Int((total.x * scale).rounded(.up)))
        let height = max(3, Int((total.y * scale).rounded(.up)))
        let step = total / SIMD2(Float(width), Float(height))
        // One length for isotropic filters; both axes differ by under one texel.
        let texel = (step.x + step.y) / 2
        let count = width * height

        // Bilinear mask coverage at every texel center, empty outside the mask.
        var coverage = [Float](repeating: 0, count: count)
        mask.pixels.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            func value(_ x: Int, _ y: Int) -> Float {
                x < 0 || y < 0 || x >= mask.width || y >= mask.height
                    ? 0 : Float(bytes[y * mask.width + x]) / 255
            }
            let maskScale = SIMD2(Float(mask.width), Float(mask.height)) / local
            for y in 0..<height {
                for x in 0..<width {
                    let position =
                        SIMD2(Float(x) + 0.5, Float(y) + 0.5) * step
                        - SIMD2(repeating: Self.padding)
                    if position.x < 0 || position.y < 0 || position.x > local.x
                        || position.y > local.y
                    {
                        continue
                    }
                    let p = position * maskScale - SIMD2(repeating: 0.5)
                    let x0 = Int(p.x.rounded(.down))
                    let y0 = Int(p.y.rounded(.down))
                    let f = p - SIMD2(Float(x0), Float(y0))
                    // The mask edge repeats up to its own border.
                    let left = max(x0, 0)
                    let right = min(x0 + 1, mask.width - 1)
                    let top = max(y0, 0)
                    let bottom = min(y0 + 1, mask.height - 1)
                    let upper = value(left, top) * (1 - f.x) + value(right, top) * f.x
                    let lower = value(left, bottom) * (1 - f.x) + value(right, bottom) * f.x
                    coverage[y * width + x] = upper * (1 - f.y) + lower * f.y
                }
            }
        }

        // Signed distance: exact Euclidean distance to the other side, with the
        // antialiased contour pixels placed by their coverage.
        let inside = coverage.map { $0 >= 0.5 }
        let toInside = Self.squaredDistances(width: width, height: height) { inside[$0] }
        let toOutside = Self.squaredDistances(width: width, height: height) { !inside[$0] }
        var signed = [Float](repeating: 0, count: count)
        for i in 0..<count {
            var value =
                inside[i]
                ? -(toOutside[i].squareRoot() - 0.5) : toInside[i].squareRoot() - 0.5
            if coverage[i] > 0.02, coverage[i] < 0.98, abs(value) <= 1 { value = 0.5 - coverage[i] }
            signed[i] = value * texel
        }
        // Removes the staircase of hard or low resolution masks.
        let maskStep = max(local.x / Float(mask.width), local.y / Float(mask.height))
        Self.blur(
            &signed, width: width, height: height,
            sigma: max(1, 0.6 * maskStep / texel))

        try Task.checkCancellation()
        // Height from a screened Poisson solution: smooth, without ridge lines.
        var elevation = [Float](repeating: 0, count: count)
        let rim = parameters.rim * (1 + 1.6 * parameters.doming)
        let peak = parameters.rim * (0.85 + 0.75 * parameters.doming)
        let u = Self.inflate(signed, width: width, height: height, lambda: rim / 2.5 / texel)
        for i in 0..<count where signed[i] < 0 { elevation[i] = peak * max(u[i], 0).squareRoot() }
        try Task.checkCancellation()

        if parameters.undulation > 0 {
            let strength = 4.5 * parameters.undulation
            for y in 0..<height {
                for x in 0..<width {
                    let i = y * width + x
                    guard signed[i] < 0 else { continue }
                    let p = SIMD2(Float(x) + 0.5, Float(y) + 0.5) * step
                    let value =
                        Self.noise(p / 78, seed: parameters.seed, octave: 0)
                        + 0.35 * Self.noise(p / 37, seed: parameters.seed, octave: 1)
                    elevation[i] += strength * (value - 0.675) * simd_smoothstep(0, rim, -signed[i])
                }
            }
        }

        // The solution starts from a pixel contour; this keeps its steps out of the
        // reflections.
        for _ in 0..<2 { Self.blur(&elevation, width: width, height: height, sigma: 1) }

        var texels = [SIMD4<Int16>](repeating: .zero, count: count)
        func quantized(_ value: Float) -> Int16 { Int16(simd_clamp(value, -1, 1) * 32767) }
        for y in 0..<height {
            for x in 0..<width {
                let i = y * width + x
                let dx =
                    (elevation[y * width + min(x + 1, width - 1)]
                        - elevation[y * width + max(x - 1, 0)]) / (2 * step.x)
                let dy =
                    (elevation[min(y + 1, height - 1) * width + x]
                        - elevation[max(y - 1, 0) * width + x]) / (2 * step.y)
                // The projected normal, as the Slime material expects it. The lying
                // surface leans slightly towards the viewer's side, so that wide flat
                // areas stay calm and the lit rim stands out.
                var normal = SIMD2(-dx, -dy) / (1 + dx * dx + dy * dy).squareRoot()
                normal.y += 0.14 * (1 - min(1, simd_length(normal)))
                texels[i] = SIMD4(
                    quantized(normal.x), quantized(normal.y),
                    quantized(signed[i] / Self.distanceRange),
                    quantized(simd_smoothstep(-1, 6, -signed[i])))
            }
        }

        self.width = width
        self.height = height
        self.size = total
        distance = signed
        self.elevation = elevation
        self.texels = texels
    }

    /// Smooth value noise 0…1 on a unit lattice, without a visible direction.
    private static func noise(_ p: SIMD2<Float>, seed: UInt32, octave: Int) -> Float {
        // A turned lattice per octave hides its axes.
        let angle: Float = octave == 0 ? 0.6 : -0.4
        let q = SIMD2(
            cos(angle) * p.x - sin(angle) * p.y, sin(angle) * p.x + cos(angle) * p.y)
        let cell = SIMD2(q.x.rounded(.down), q.y.rounded(.down))
        let f = q - cell
        let t = f * f * f * (f * (f * 6 - 15) + 10)
        func lattice(_ x: Float, _ y: Float) -> Float {
            let key =
                UInt64(bitPattern: Int64(x)) &* 0x9E37_79B9 &+ UInt64(bitPattern: Int64(y))
                &* 0x85EB_CA6B &+ UInt64(octave) &* 0xC2B2_AE35
            return Float(WSSSlimePuddleOutline.random(seed, key))
        }
        let upper = lattice(cell.x, cell.y) * (1 - t.x) + lattice(cell.x + 1, cell.y) * t.x
        let lower =
            lattice(cell.x, cell.y + 1) * (1 - t.x) + lattice(cell.x + 1, cell.y + 1) * t.x
        return upper * (1 - t.y) + lower * t.y
    }

    /// Squared Euclidean distance in texels to the nearest texel for which `site`
    /// is true (Felzenszwalb and Huttenlocher). The border counts as outside.
    private static func squaredDistances(
        width: Int, height: Int, site: (Int) -> Bool
    ) -> [Float] {
        let far: Float = 1e12
        var grid = (0..<width * height).map { site($0) ? Float(0) : far }
        let length = max(width, height)
        var f = [Float](repeating: 0, count: length)
        var hull = [Int](repeating: 0, count: length)
        var bounds = [Float](repeating: 0, count: length + 1)
        func transform(
            _ count: Int, offset: Int, stride: Int, grid: UnsafeMutablePointer<Float>,
            f: UnsafeMutablePointer<Float>, hull: UnsafeMutablePointer<Int>,
            bounds: UnsafeMutablePointer<Float>
        ) {
            var i = 0
            while i < count {
                f[i] = grid[offset + i * stride]
                i += 1
            }
            var k = 0
            hull[0] = 0
            bounds[0] = -.greatestFiniteMagnitude
            bounds[1] = .greatestFiniteMagnitude
            var q = 1
            while q < count {
                var s: Float = 0
                while true {
                    let p = hull[k]
                    s = (f[q] + Float(q * q) - f[p] - Float(p * p)) / Float(2 * (q - p))
                    if s > bounds[k] || k == 0 { break }
                    k -= 1
                }
                k += 1
                hull[k] = q
                bounds[k] = s
                bounds[k + 1] = .greatestFiniteMagnitude
                q += 1
            }
            k = 0
            q = 0
            while q < count {
                while bounds[k + 1] < Float(q) { k += 1 }
                let p = hull[k]
                grid[offset + q * stride] = Float((q - p) * (q - p)) + f[p]
                q += 1
            }
        }
        grid.withUnsafeMutableBufferPointer { grid in
            f.withUnsafeMutableBufferPointer { f in
                hull.withUnsafeMutableBufferPointer { hull in
                    bounds.withUnsafeMutableBufferPointer { bounds in
                        func run(_ count: Int, offset: Int, stride: Int) {
                            transform(
                                count, offset: offset, stride: stride, grid: grid.baseAddress!,
                                f: f.baseAddress!, hull: hull.baseAddress!,
                                bounds: bounds.baseAddress!)
                        }
                        for x in 0..<width { run(height, offset: x, stride: width) }
                        for y in 0..<height { run(width, offset: y * width, stride: 1) }
                    }
                }
            }
        }
        return grid
    }

    /// Separable Gaussian blur with clamped borders, `sigma` in texels.
    private static func blur(_ values: inout [Float], width: Int, height: Int, sigma: Float) {
        // Three box passes approximate the Gaussian at a cost independent of sigma.
        let radius = max(1, Int((sigma * sigma + 0.25).squareRoot().rounded()))
        var line = [Float](repeating: 0, count: max(width, height))
        func pass(_ count: Int, offset: Int, stride: Int) {
            for i in 0..<count { line[i] = values[offset + i * stride] }
            var sum: Float = 0
            for i in -radius...radius { sum += line[min(max(i, 0), count - 1)] }
            let scale = 1 / Float(2 * radius + 1)
            for i in 0..<count {
                values[offset + i * stride] = sum * scale
                sum += line[min(i + radius + 1, count - 1)] - line[max(i - radius, 0)]
            }
        }
        // A small sigma uses a single three texel kernel instead.
        if sigma <= 1 {
            for y in 0..<height {
                for x in 0..<width { line[x] = values[y * width + x] }
                for x in 0..<width {
                    values[y * width + x] =
                        0.25 * line[max(x - 1, 0)] + 0.5 * line[x]
                        + 0.25 * line[min(x + 1, width - 1)]
                }
            }
            for x in 0..<width {
                for y in 0..<height { line[y] = values[y * width + x] }
                for y in 0..<height {
                    values[y * width + x] =
                        0.25 * line[max(y - 1, 0)] + 0.5 * line[y]
                        + 0.25 * line[min(y + 1, height - 1)]
                }
            }
            return
        }
        for _ in 0..<3 {
            for y in 0..<height { pass(width, offset: y * width, stride: 1) }
            for x in 0..<width { pass(height, offset: x, stride: width) }
        }
    }

    /// Solves u - λ²∇²u = 1 inside the contour with u = 0 outside. The result rises
    /// from the contour, approaches 1 in wide areas, stays lower in narrow ones and
    /// has no ridges. Coarse grids first, then refinement.
    private static func inflate(
        _ distance: [Float], width: Int, height: Int, lambda: Float
    ) -> [Float] {
        var result: [Float] = []
        var previous = (width: 0, height: 0)
        for factor in [4, 2, 1] {
            let w = (width + factor - 1) / factor
            let h = (height + factor - 1) / factor
            var inside = [Bool](repeating: false, count: w * h)
            var u = [Float](repeating: 0, count: w * h)
            for y in 0..<h {
                for x in 0..<w {
                    let source =
                        min(y * factor + factor / 2, height - 1) * width
                        + min(x * factor + factor / 2, width - 1)
                    inside[y * w + x] =
                        distance[source] < 0 && x > 0 && y > 0 && x < w - 1 && y < h - 1
                    guard inside[y * w + x], !result.isEmpty else { continue }
                    // Bilinear start from the coarser solution.
                    let px = max(0, (Float(x) + 0.5) / 2 - 0.5)
                    let py = max(0, (Float(y) + 0.5) / 2 - 0.5)
                    let x0 = min(Int(px), previous.width - 1)
                    let y0 = min(Int(py), previous.height - 1)
                    let x1 = min(x0 + 1, previous.width - 1)
                    let y1 = min(y0 + 1, previous.height - 1)
                    let fx = px - Float(x0)
                    let fy = py - Float(y0)
                    let upper =
                        result[y0 * previous.width + x0] * (1 - fx)
                        + result[y0 * previous.width + x1] * fx
                    let lower =
                        result[y1 * previous.width + x0] * (1 - fx)
                        + result[y1 * previous.width + x1] * fx
                    u[y * w + x] = upper * (1 - fy) + lower * fy
                }
            }
            let level = max(lambda / Float(factor), 0.5)
            let k = level * level
            let rho = 4 * k / (1 + 4 * k)
            let omega = min(1.9, 2 / (1 + (1 - rho * rho).squareRoot()))
            let iterations =
                factor == 4 ? min(120, 20 + Int(4 * level)) : factor == 2 ? 30 : 20
            // Refinement levels start close, so a moderate relaxation is enough.
            let relaxation = factor == 4 ? omega : min(omega, 1.5)
            let cells = (0..<w * h).filter { inside[$0] }
            let scale = 1 / (1 + 4 * k)
            u.withUnsafeMutableBufferPointer { u in
                cells.withUnsafeBufferPointer { cells in
                    for _ in 0..<iterations {
                        for i in cells {
                            let next = (1 + k * (u[i - 1] + u[i + 1] + u[i - w] + u[i + w])) * scale
                            u[i] += relaxation * (next - u[i])
                        }
                    }
                }
            }
            result = u
            previous = (w, h)
        }
        return result
    }

    /// Connected areas of a signed distance field, numbered from one and spread by
    /// up to `reach` texels, so that waves and contour effects stay with their own
    /// area.
    static func areas(_ distance: [Float], width: Int, reach: Int = 14) -> [UInt8] {
        let count = distance.count
        var labels = [UInt8](repeating: 0, count: count)
        var next: UInt8 = 0
        var border: [Int] = []
        var stack: [Int] = []
        // Calls `body` with the up to four neighbors of a texel.
        func around(_ i: Int, _ body: (Int) -> Void) {
            let x = i % width
            if x > 0 { body(i - 1) }
            if x < width - 1 { body(i + 1) }
            if i >= width { body(i - width) }
            if i + width < count { body(i + width) }
        }
        for start in 0..<count where labels[start] == 0 && distance[start] < 0 {
            next = next == 255 ? 255 : next + 1
            labels[start] = next
            stack.append(start)
            while let i = stack.popLast() {
                var edge = false
                around(i) { n in
                    if distance[n] >= 0 {
                        edge = true
                    } else if labels[n] == 0 {
                        labels[n] = next
                        stack.append(n)
                    }
                }
                if edge { border.append(i) }
            }
        }
        for _ in 0..<reach {
            var grown: [Int] = []
            for i in border {
                around(i) { n in
                    if labels[n] == 0 {
                        labels[n] = labels[i]
                        grown.append(n)
                    }
                }
            }
            border = grown
        }
        return labels
    }
}

/// A stretch of material along a drop's path, in ways from its start.
struct WSSSlimePuddleStretch: Equatable {
    let entry: Float
    let exit: Float

    /// The first stretch of material along a path that starts within `limit` and
    /// is at least a quarter of the drop diameter long, at least two pixels.
    /// `distance` is the signed distance to the material after a way.
    static func first(
        diameter: Float, limit: Float, end: Float, distance: (Float) -> Float
    ) -> WSSSlimePuddleStretch? {
        /// The contour between an outside and an inside position.
        func contour(_ outside: Float, _ inside: Float) -> Float {
            var a = outside
            var b = inside
            for _ in 0..<12 {
                let m = (a + b) / 2
                if distance(m) < 0 { b = m } else { a = m }
            }
            return b
        }
        let minimum = max(2, diameter * 0.25)
        var s: Float = 0
        var previous: Float = 0
        var entry: Float?
        var wasInside = distance(0) < 0
        // A path starting on the material has not arrived from outside.
        while s <= end {
            let value = distance(s)
            let inside = value < 0
            if inside, !wasInside { entry = contour(previous, s) }
            if !inside, wasInside, let start = entry {
                let exit = contour(s, previous)
                if exit - start >= minimum {
                    return start < limit ? WSSSlimePuddleStretch(entry: start, exit: exit) : nil
                }
                entry = nil
            }
            wasInside = inside
            previous = s
            // The distance to the contour is a safe step, at least half a pixel.
            s += max(0.5, abs(value) * 0.8)
        }
        return nil
    }
}

extension WSSSlimePuddleStretch {
    /// Every stretch of material along a path between `start` and `limit`, each at
    /// least a quarter of the drop diameter long, at least two pixels. A stretch
    /// that is cut by `start` or `limit` is cut there. `distance` is the signed
    /// distance to the material after a way. Used by the target planning; the
    /// hit of a drop without a target still uses `first`.
    static func all(
        diameter: Float, start: Float, limit: Float, distance: (Float) -> Float
    ) -> [WSSSlimePuddleStretch] {
        func contour(_ outside: Float, _ inside: Float) -> Float {
            var a = outside
            var b = inside
            for _ in 0..<12 {
                let m = (a + b) / 2
                if distance(m) < 0 { b = m } else { a = m }
            }
            return b
        }
        let minimum = max(2, diameter * 0.25)
        var result: [WSSSlimePuddleStretch] = []
        func close(_ entry: Float, _ exit: Float) {
            if exit - entry >= minimum {
                result.append(WSSSlimePuddleStretch(entry: entry, exit: exit))
            }
        }
        guard limit > start else { return [] }
        var s = start
        var previous = start
        var value = distance(start)
        var wasInside = value < 0
        var entry: Float? = wasInside ? start : nil
        while s < limit {
            s = min(limit, s + max(0.5, abs(value) * 0.8))
            value = distance(s)
            let inside = value < 0
            if inside != wasInside {
                if inside {
                    entry = contour(previous, s)
                } else if let begin = entry {
                    close(begin, contour(s, previous))
                    entry = nil
                }
            }
            wasInside = inside
            previous = s
        }
        if wasInside, let begin = entry { close(begin, limit) }
        return result
    }
}
