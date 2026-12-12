import simd

struct WSSParticlesLightBandGeometry {
    struct Patch {
        let bounds: SIMD4<Float>
        let span: SIMD4<UInt32>  // First segment, exclusive end, clip-start and clip-end flags.
    }

    let patches: [Patch]
    let regular: [Range<Int>]

    init(
        path: WSSParticlesRenderer.Path, width: Float, halo: Float, pixel: Float,
        perspective: SIMD2<Float> = SIMD2(repeating: 1)
    ) {
        let n = path.segments
        guard n > 1 else {
            regular = [0..<n]
            patches = []
            return
        }
        let closed = path.closed
        let stations = path.buffer.contents().bindMemory(to: SIMD4<Float>.self, capacity: n + 1)
        func wrapped(_ index: Int) -> Int { (index % n + n) % n }
        func valid(_ index: Int) -> Bool { closed || (0..<n).contains(index) }
        func station(_ index: Int) -> SIMD4<Float> {
            stations[closed && index != n ? wrapped(index) : min(n, max(0, index))]
        }
        func point(_ i: Int) -> SIMD2<Float> { SIMD2(station(i).x, station(i).y) }
        func normal(_ i: Int) -> SIMD2<Float> { SIMD2(station(i).z, station(i).w) }
        func reach(_ i: Int) -> Float {
            let t = Float(i) / Float(n)
            let scale = perspective.x + (perspective.y - perspective.x) * t
            return max(width * 0.5 * scale, pixel * 0.5) + halo * scale + pixel
        }
        func area(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { a.x * b.y - a.y * b.x }

        var marked = [Bool](repeating: false, count: n)
        let step = Float(path.length) / Float(n)
        func mark(_ i: Int, radius: Float) {
            // Include the neighboring coverage envelope on both sides of the
            // flagged span before placing a butt interface with the old strip.
            let pad = min(n, max(1, Int(ceil(2 * radius / max(step, 0.001)))))
            for j in (i - pad)...(i + pad) where valid(j) { marked[wrapped(j)] = true }
        }
        for i in 0..<n {
            let a = point(i)
            let b = point(i + 1)
            let na = normal(i)
            let nb = normal(i + 1)
            let radius = reach(i)
            let nextRadius = reach(i + 1)
            let before = a - point(i - 1)
            let after = b - a
            let denom = simd_length(before) * simd_length(after)
            let chordTurn =
                (closed || i > 0) && denom > 1e-8
                && simd_dot(before, after) < denom * 0.88
            let am = a - na * radius
            let ap = a + na * radius
            let bm = b - nb * nextRadius
            let bp = b + nb * nextRadius
            // A flags sharp joins. B flags reversed or degenerate strip triangles.
            if chordTurn || simd_dot(na, nb) < 0.88
                || area(ap - am, bm - am) >= 0 || area(ap - bm, bp - bm) >= 0
            {
                mark(i, radius: max(radius, nextRadius))
            }
        }

        func runs(from start: Int, matching value: Bool) -> [Range<Int>] {
            var result: [Range<Int>] = []
            var lower: Int?
            for i in start...(start + n) {
                if i < start + n && marked[wrapped(i)] == value {
                    if lower == nil { lower = i }
                } else if let a = lower {
                    result.append(a..<i)
                    lower = nil
                }
            }
            return result
        }
        regular = runs(from: 0, matching: false)
        let begin = closed ? marked.firstIndex(of: false) ?? 0 : 0
        patches = runs(from: begin, matching: true).map { span in
            var lo = SIMD2<Float>(repeating: .infinity)
            var hi = -lo
            for i in span.lowerBound...span.upperBound {
                let p = point(i)
                let r = reach(closed ? wrapped(i) : i)
                lo = simd_min(lo, p - r)
                hi = simd_max(hi, p + r)
            }
            let clipStart = span.count < n && (closed || span.lowerBound > 0)
            let clipEnd = span.count < n && (closed || span.upperBound < n)
            return Patch(
                bounds: SIMD4(lo.x, lo.y, hi.x, hi.y),
                span: SIMD4(
                    UInt32(span.lowerBound), UInt32(span.upperBound),
                    clipStart ? 1 : 0, clipEnd ? 1 : 0))
        }
    }
}
