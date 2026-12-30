import CoreGraphics
import Foundation
import Metal
import simd

/// The contour of one note motif in motif units: the note is 1 high, Y points down. Notes
/// lie in x 0…1, the clefs in 0…0.5, like the tiles of the flat atlas.
struct WSSMusicNotesContour: Decodable {
    struct Ellipse: Decodable { let x, y, a, b, angle: Double }
    /// Closed. A segment is a line with one point or a curve with three.
    struct Outline: Decodable {
        let start: [Double]
        let segments: [[Double]]
    }

    let motif: WSSMusicNotesMotif
    let width: Double
    let ellipses: [Ellipse]?
    let outlines: [Outline]?
    /// Center lines with points of x, y, half width and level.
    let strokes: [[[Double]]]?

    static func load() throws -> [WSSMusicNotesMotif: Self] {
        guard
            let url = Bundle.module.url(forResource: "MusicNotesContours", withExtension: "json")
        else { throw WSSSceneError.invalid("missing music notes contours") }
        let all = try JSONDecoder().decode([Self].self, from: Data(contentsOf: url))
        return Dictionary(all.map { ($0.motif, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The smallest rectangles around all motifs, without their fields.
    static let allBounds = Result {
        try load().mapValues { $0.bounds(($0.strokes ?? []).compactMap(WSSReliefStroke.init)) }
    }

    private var paths: [CGPath] {
        let round = (ellipses ?? []).map { e in
            CGPath(
                ellipseIn: CGRect(x: -e.a, y: -e.b, width: 2 * e.a, height: 2 * e.b),
                transform: [CGAffineTransform(translationX: e.x, y: e.y).rotated(by: e.angle)])
        }
        return round
            + (outlines ?? []).map { outline in
                let path = CGMutablePath()
                path.move(to: CGPoint(x: outline.start[0], y: outline.start[1]))
                for s in outline.segments {
                    if s.count == 2 {
                        path.addLine(to: CGPoint(x: s[0], y: s[1]))
                    } else {
                        path.addCurve(
                            to: CGPoint(x: s[4], y: s[5]), control1: CGPoint(x: s[0], y: s[1]),
                            control2: CGPoint(x: s[2], y: s[3]))
                    }
                }
                path.closeSubpath()
                return path
            }
    }

    /// The smallest rectangle around the motif, as x, y, width and height.
    func bounds(_ lines: [WSSReliefStroke]) -> SIMD4<Float> {
        var low = SIMD2<Float>(repeating: .infinity)
        var high = -low
        for path in paths {
            let box = path.boundingBoxOfPath
            low = simd_min(low, SIMD2(Float(box.minX), Float(box.minY)))
            high = simd_max(high, SIMD2(Float(box.maxX), Float(box.maxY)))
        }
        for p in lines.flatMap(\.points) {
            low = simd_min(low, SIMD2(p.x, p.y) - p.z)
            high = simd_max(high, SIMD2(p.x, p.y) + p.z)
        }
        return SIMD4(low.x, low.y, high.x - low.x, high.y - low.y)
    }

    /// Coverage of the contour on a grid starting at `origin`, `scale` texels per unit.
    func mask(
        _ lines: [WSSReliefStroke], origin: SIMD2<Float>, width: Int, height: Int, scale: Int
    ) throws -> [Float] {
        var bytes = [UInt8](repeating: 0, count: width * height)
        let drawn = bytes.withUnsafeMutableBytes { memory in
            guard
                let context = CGContext(
                    data: memory.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.setFillColor(gray: 1, alpha: 1)
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
            context.translateBy(x: -CGFloat(origin.x), y: -CGFloat(origin.y))
            for path in paths {
                context.addPath(path)
                context.fillPath()
            }
            return true
        }
        guard drawn else { throw WSSSceneError.preparationFailed("music notes contour") }
        var result = bytes.map { Float($0) / 255 }
        let unit = 1 / Float(scale)
        for line in lines {
            Self.rows(of: &result, width: width, height: height) { row, y in
                for x in 0..<width {
                    let p = SIMD2(Float(x) + 0.5, Float(y) + 0.5) * unit + origin
                    row[x] = max(row[x], simd_clamp(0.5 - line.distance(p) / unit, 0, 1))
                }
            }
        }
        return result
    }

    /// Fills independent rows on several threads.
    static func rows<T>(
        of values: inout [T], width: Int, height: Int,
        _ body: (UnsafeMutableBufferPointer<T>, Int) -> Void
    ) {
        values.withUnsafeMutableBufferPointer { values in
            nonisolated(unsafe) let values = values
            nonisolated(unsafe) let body = body
            DispatchQueue.concurrentPerform(iterations: height) { y in
                body(.init(rebasing: values[(y * width)..<((y + 1) * width)]), y)
            }
        }
    }
}

/// Distance to the contour and half stroke width of joined strokes and round dots, straight from
/// their geometry. The estimates from a mask are a little uneven, which narrow bevels and rims
/// would show as waves and dots. Only those use it, everything else keeps the field.
struct WSSReliefEdges {
    /// How gently the width passes from one stroke to another where they meet.
    private static let blend: Float = 0.02
    private static let reach = 8 * blend

    private struct Group {
        var center: SIMD2<Float>
        var radius: Float
        var parts: Range<Int>
    }

    private let lines: [WSSReliefStroke]
    /// Center and radius.
    private let dots: [SIMD3<Float>]
    /// The contour as short sections: start and end.
    private var contour: [SIMD4<Float>] = []
    private var groups: [Group] = []

    init(lines: [WSSReliefStroke], dots: [SIMD3<Float>]) {
        self.lines = lines
        self.dots = dots
        var sides = lines.flatMap(\.sides)
        for dot in dots {
            sides.append(
                (0...256).map {
                    let angle = Float($0) / 256 * 2 * .pi
                    return SIMD2(dot.x, dot.y) + SIMD2(cos(angle), sin(angle)) * dot.z
                })
        }
        // Parts of one shape within another one are no contour.
        for side in sides {
            let outer = side.map { shape($0) > -3e-4 }
            for i in 1..<side.count where outer[i - 1] && outer[i] {
                contour.append(SIMD4(lowHalf: side[i - 1], highHalf: side[i]))
            }
        }
        for start in stride(from: 0, to: contour.count, by: 32) {
            let parts = start..<min(start + 32, contour.count)
            let middle = contour[parts.lowerBound + parts.count / 2].lowHalf
            let radius = contour[parts].map {
                max(simd_distance(middle, $0.lowHalf), simd_distance(middle, $0.highHalf))
            }.max()!
            groups.append(Group(center: middle, radius: radius, parts: parts))
        }
    }

    /// Negative inside, exact outside.
    private func shape(_ p: SIMD2<Float>) -> Float {
        var result = Float.greatestFiniteMagnitude
        for line in lines { result = min(result, line.distance(p)) }
        for dot in dots { result = min(result, simd_distance(p, SIMD2(dot.x, dot.y)) - dot.z) }
        return result
    }

    /// Distance to the contour, negative inside, and half stroke width.
    func values(_ p: SIMD2<Float>) -> SIMD2<Float> {
        let outside = shape(p)
        var distance = outside
        if outside < 0 {
            var nearest = Float.greatestFiniteMagnitude
            for group in groups where simd_distance(p, group.center) - group.radius < nearest {
                for part in contour[group.parts] {
                    let e = part.highHalf - part.lowHalf
                    let w = p - part.lowHalf
                    let t = simd_clamp(simd_dot(w, e) / max(simd_dot(e, e), 1e-14), 0, 1)
                    nearest = min(nearest, simd_length(w - e * t))
                }
            }
            distance = -nearest
        }
        var sum: Float = 0
        var weight: Float = 0
        for line in lines {
            line.widths(p, from: outside, blend: Self.blend, reach: Self.reach, &sum, &weight)
        }
        for dot in dots {
            let d = simd_distance(p, SIMD2(dot.x, dot.y)) - dot.z
            let w = exp((outside - d) / Self.blend) * 4 * Self.blend
            sum += w * dot.z
            weight += w
        }
        return SIMD2(distance, sum / max(weight, 1e-12))
    }

    func texels(origin: SIMD2<Float>, width: Int, height: Int, scale: Int) -> [SIMD4<Int16>] {
        let unit = 1 / Float(scale)
        var result = [SIMD4<Int16>](repeating: .zero, count: width * height)
        WSSMusicNotesContour.rows(of: &result, width: width, height: height) { row, y in
            for x in 0..<width {
                let value = values(SIMD2(Float(x) + 0.5, Float(y) + 0.5) * unit + origin)
                row[x] = SIMD4(
                    WSSReliefField.encoded(value.x), WSSReliefField.encoded(value.y), 0, 0)
            }
        }
        return result
    }
}

/// A smooth line through its points with changing width and level.
struct WSSReliefStroke {
    private static let parts = 48
    /// x, y, half width, level.
    private(set) var points: [SIMD4<Float>] = []
    /// A circle around every section, to skip far ones: center and radius.
    private var circles: [SIMD3<Float>] = []

    struct Hit {
        /// Distance to the edge of the stroke, negative inside.
        var distance: Float
        /// From the center line to the point.
        var offset: SIMD2<Float>
        var radius: Float
        var level: Float
    }

    /// Centripetal Catmull-Rom, finely divided.
    init?(_ source: [[Double]]) {
        guard source.count > 1, source.allSatisfy({ $0.count == 4 }) else { return nil }
        let q = source.map { SIMD4<Float>(SIMD4($0[0], $0[1], $0[2], $0[3])) }
        func step(_ u: SIMD4<Float>, _ v: SIMD4<Float>) -> Float {
            max(simd_distance(u.lowHalf, v.lowHalf).squareRoot(), 1e-3)
        }
        for i in 0..<(q.count - 1) {
            let a = q[max(i - 1, 0)]
            let b = q[i]
            let c = q[i + 1]
            let d = q[min(i + 2, q.count - 1)]
            let t1 = step(a, b)
            let t2 = t1 + step(b, c)
            let t3 = t2 + step(c, d)
            for j in 0..<Self.parts {
                let t = t1 + (t2 - t1) * Float(j) / Float(Self.parts)
                let a1 = simd_mix(a, b, SIMD4(repeating: t / t1))
                let a2 = simd_mix(b, c, SIMD4(repeating: (t - t1) / (t2 - t1)))
                let a3 = simd_mix(c, d, SIMD4(repeating: (t - t2) / (t3 - t2)))
                let b1 = simd_mix(a1, a2, SIMD4(repeating: t / t2))
                let b2 = simd_mix(a2, a3, SIMD4(repeating: (t - t1) / (t3 - t1)))
                points.append(simd_mix(b1, b2, SIMD4(repeating: (t - t1) / (t2 - t1))))
            }
        }
        points.append(q[q.count - 1])
        for i in 0..<(q.count - 1) {
            let section = points[(i * Self.parts)...((i + 1) * Self.parts)]
            let middle = (section.first!.lowHalf + section.last!.lowHalf) / 2
            let radius = section.map { simd_distance(middle, $0.lowHalf) + $0.z }.max() ?? 0
            circles.append(SIMD3(middle.x, middle.y, radius))
        }
    }

    /// The nearest point of one part, or with `sphere` the one whose sphere rises highest.
    @inline(__always)
    private func hit(_ p: SIMD2<Float>, _ i: Int, sphere: Bool = false) -> Hit {
        let a = points[i]
        let b = points[i + 1]
        let e = b.lowHalf - a.lowHalf
        let w = p - a.lowHalf
        let growth = b.z - a.z
        let t =
            sphere
            ? (growth * a.z + simd_dot(e, w)) / max(simd_dot(e, e) - growth * growth, 1e-10)
            : simd_dot(w, e) / max(simd_dot(e, e), 1e-12)
        let place = simd_clamp(t, 0, 1)
        let offset = w - e * place
        let radius = a.z + growth * place
        return Hit(
            distance: simd_length(offset) - radius, offset: offset, radius: radius,
            level: a.w + (b.w - a.w) * place)
    }

    private func gap(_ p: SIMD2<Float>, _ section: Int) -> Float {
        let circle = circles[section]
        return simd_distance(p, SIMD2(circle.x, circle.y)) - circle.z
    }

    func distance(_ p: SIMD2<Float>) -> Float {
        var result = Float.greatestFiniteMagnitude
        for k in circles.indices where gap(p, k) < result {
            for i in (k * Self.parts)..<((k + 1) * Self.parts) {
                result = min(result, hit(p, i).distance)
            }
        }
        return result
    }

    /// Both sides with the round ends, as points in order.
    fileprivate var sides: [[SIMD2<Float>]] {
        var left: [SIMD2<Float>] = []
        var right: [SIMD2<Float>] = []
        for i in points.indices {
            let a = points[max(i - 1, 0)]
            let b = points[min(i + 1, points.count - 1)]
            let e = b.lowHalf - a.lowHalf
            let length = max(simd_length(e), 1e-6)
            let along = e / length
            let across = SIMD2(-along.y, along.x)
            // Where the width changes the contour is not parallel to the center line.
            let growth = simd_clamp((b.z - a.z) / length, -0.9, 0.9)
            let rest = (1 - growth * growth).squareRoot()
            let p = points[i]
            left.append(p.lowHalf + p.z * (across * rest - along * growth))
            right.append(p.lowHalf - p.z * (across * rest + along * growth))
        }
        func circle(_ p: SIMD4<Float>) -> [SIMD2<Float>] {
            (0...96).map {
                let angle = Float($0) / 96 * 2 * .pi
                return p.lowHalf + SIMD2(cos(angle), sin(angle)) * p.z
            }
        }
        return [left, right, circle(points[0]), circle(points[points.count - 1])]
    }

    /// Adds the half widths near a point, weighted by closeness and length.
    fileprivate func widths(
        _ p: SIMD2<Float>, from nearest: Float, blend: Float, reach: Float, _ sum: inout Float,
        _ weight: inout Float
    ) {
        for k in circles.indices where gap(p, k) < nearest + reach {
            for i in (k * Self.parts)..<((k + 1) * Self.parts) {
                let h = hit(p, i)
                guard h.distance < nearest + reach else { continue }
                let length = simd_distance(points[i].lowHalf, points[i + 1].lowHalf)
                let w = exp((nearest - h.distance) / blend) * length
                sum += w * h.radius
                weight += w
            }
        }
    }

    /// The field with separate strokes at crossings: the upper one counts, the lower one is
    /// covered. It needs the center line with levels, so it serves the clef only.
    func separatedField(origin: SIMD2<Float>, width: Int, height: Int, scale: Int)
        -> WSSReliefField
    {
        let unit = 1 / Float(scale)
        var both = [(SIMD4<Int16>, SIMD4<Int16>)](
            repeating: (.zero, .zero), count: width * height)
        WSSMusicNotesContour.rows(of: &both, width: width, height: height) { row, y in
            for x in 0..<width {
                row[x] = separated(SIMD2(Float(x) + 0.5, Float(y) + 0.5) * unit + origin)
            }
        }
        return WSSReliefField(
            width: width, height: height, texels: both.map(\.0), crossings: both.map(\.1))
    }

    private func separated(_ p: SIMD2<Float>) -> (SIMD4<Int16>, SIMD4<Int16>) {
        // Connected near sections of the line count as one strand.
        let reach: Float = 0.03
        var strands: [(top: Hit, distance: Float)] = []
        var open = false
        var nearest = hit(p, 0)
        for k in circles.indices {
            if gap(p, k) > max(reach, nearest.distance) {
                open = false
                continue
            }
            for i in (k * Self.parts)..<((k + 1) * Self.parts) {
                let h = hit(p, i)
                if h.distance < nearest.distance { nearest = h }
                guard h.distance < reach else {
                    open = false
                    continue
                }
                // The highest sphere of a strand makes a smooth hull at changing widths.
                let sphere = hit(p, i, sphere: true)
                func rise(_ h: Hit) -> Float {
                    h.radius * h.radius - simd_length_squared(h.offset)
                }
                if open, let last = strands.last {
                    strands[strands.count - 1] = (
                        rise(sphere) > rise(last.top) ? sphere : last.top,
                        min(last.distance, h.distance)
                    )
                } else {
                    strands.append((sphere, h.distance))
                    open = true
                }
            }
        }
        let top =
            strands.filter { $0.distance < 0 }.map(\.top).max { $0.level < $1.level } ?? nearest
        var shade: Float = 0
        for strand in strands where strand.top.level > top.level + 0.2 {
            let near = exp(-max(strand.distance, 0) / (0.45 * strand.top.radius))
            shade = max(shade, near * min(1, strand.top.level - top.level))
        }
        // The part of the highest strand that lies over another one, a little beyond it.
        var upper: Float = 1
        if let high = strands.max(by: { $0.top.level < $1.top.level }),
            let low = strands.filter({ $0.top.level < high.top.level - 0.2 }).map(\.distance)
                .min()
        {
            upper = max(high.distance, low - 0.02)
        }
        let height = max(top.radius * top.radius - simd_length_squared(top.offset), 0)
        return (
            SIMD4(
                WSSReliefField.encoded(top.distance), WSSReliefField.encoded(height.squareRoot()),
                WSSReliefField.encoded(-top.offset.x), WSSReliefField.encoded(-top.offset.y)),
            SIMD4(
                WSSReliefField.encoded(nearest.distance),
                Int16(simd_clamp(shade, 0, 1) * 32767), WSSReliefField.encoded(upper), 0)
        )
    }
}

/// One motif ready to draw. Every scene, preview and display that needs it shares it while
/// any of them holds it.
final class WSSMusicNotesPreparedMotif {
    /// Texels per note height.
    static let scale = 512
    /// Empty texels around the motif, wider than outline and shadow softness together.
    static let margin: Float = 0.1

    let field: MTLTexture
    let crossings: MTLTexture?
    /// Exact distance and stroke width for bevels and rims of the clef with joined strokes.
    let edges: MTLTexture?
    /// The motif itself and the part the textures cover, as x, y, width and height.
    let bounds, tile: SIMD4<Float>

    var textureBytes: Int {
        field.allocatedSize + (crossings?.allocatedSize ?? 0) + (edges?.allocatedSize ?? 0)
    }

    private struct Entry: Hashable {
        let device: UInt64
        let motif: WSSMusicNotesMotif
    }
    private struct Weak {
        weak var value: WSSMusicNotesPreparedMotif?
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var live: [Entry: Weak] = [:]
    nonisolated(unsafe) private static var preparationCount = 0

    /// Counts computed motifs, which live ones must not repeat.
    static var preparations: Int {
        lock.lock()
        defer { lock.unlock() }
        return preparationCount
    }

    /// Computes missing motifs, some tens of milliseconds each. Only scene preparation calls
    /// this, away from the main thread. The lock lets a second display wait for the result
    /// instead of computing it again.
    static func prepare(_ motifs: Set<WSSMusicNotesMotif>, device: MTLDevice) throws
        -> [WSSMusicNotesMotif: WSSMusicNotesPreparedMotif]
    {
        guard !motifs.isEmpty else { return [:] }
        lock.lock()
        defer { lock.unlock() }
        live = live.filter { $0.value.value != nil }
        var result: [WSSMusicNotesMotif: WSSMusicNotesPreparedMotif] = [:]
        var contours: [WSSMusicNotesMotif: WSSMusicNotesContour]?
        for motif in WSSMusicNotesMotif.allCases where motifs.contains(motif) {
            let entry = Entry(device: device.registryID, motif: motif)
            if let ready = live[entry]?.value {
                result[motif] = ready
                continue
            }
            try Task.checkCancellation()
            let known = try contours ?? WSSMusicNotesContour.load()
            contours = known
            guard let contour = known[motif] else {
                throw WSSSceneError.invalid("music notes contour")
            }
            let made = try WSSMusicNotesPreparedMotif(contour, device: device)
            live[entry] = Weak(value: made)
            result[motif] = made
            preparationCount += 1
        }
        return result
    }

    private init(_ contour: WSSMusicNotesContour, device: MTLDevice) throws {
        let scale = Self.scale
        let lines = (contour.strokes ?? []).compactMap(WSSReliefStroke.init)
        bounds = contour.bounds(lines)
        let origin = bounds.lowHalf - Self.margin
        // Multiples of 32 keep the first smaller levels exactly aligned.
        func texels(_ length: Float) -> Int {
            (Int(((length + 2 * Self.margin) * Float(scale)).rounded(.up)) + 31) / 32 * 32
        }
        let width = texels(bounds.z)
        let height = texels(bounds.w)
        tile = SIMD4(
            origin.x, origin.y, Float(width) / Float(scale), Float(height) / Float(scale))
        let result: WSSReliefField
        if contour.motif == .separatedTrebleClef, let line = lines.first {
            result = line.separatedField(
                origin: origin, width: width, height: height, scale: scale)
        } else {
            let mask = try contour.mask(
                lines, origin: origin, width: width, height: height, scale: scale)
            result = try WSSReliefField(mask: mask, width: width, height: height, scale: scale)
        }
        field = try WSSReliefField.texture(
            result.texels, width: width, height: height, device: device)
        crossings = try result.crossings.map {
            try WSSReliefField.texture($0, width: width, height: height, device: device)
        }
        if contour.motif == .trebleClef {
            let dots = (contour.ellipses ?? []).map {
                SIMD3(Float($0.x), Float($0.y), Float(min($0.a, $0.b)))
            }
            edges = try WSSReliefField.texture(
                WSSReliefEdges(lines: lines, dots: dots).texels(
                    origin: origin, width: width, height: height, scale: scale),
                width: width, height: height, device: device)
        } else {
            edges = nil
        }
    }
}
