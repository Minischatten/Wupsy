import Foundation
import Metal
import simd

// Visible content of image textures, used only for editor snapping. The textures
// are read, never changed; nothing here reaches the document or the renderer.

enum WSSImageContent: Equatable, Sendable {
    /// Every part of the image counts.
    case full
    /// No pixel reaches the visibility threshold.
    case empty
    /// Convex hull of the visible texels including their edges, in local image
    /// coordinates (-0.5...0.5, Y up).
    case hull([SIMD2<Float>])
}

/// The prepared texture of one image. It is immutable after its upload.
struct WSSAlphaSource: @unchecked Sendable {
    let texture: MTLTexture
    let uvScale: SIMD2<Float>
}

struct WSSAlphaKey: Hashable, Sendable {
    let content: Data
    let width: Int
    let height: Int
    let uvScale: SIMD2<Float>
}

enum WSSAlphaAnalysis {
    /// Alpha from this value on is visible content (about 3 %).
    static let threshold: UInt8 = 8
    static let bufferLimit = 8 * 1024 * 1024

    static func stripRows(width: Int, height: Int) -> Int {
        max(1, min(height, bufferLimit / max(1, width * 4)))
    }

    static func content(of source: WSSAlphaSource) throws -> WSSImageContent {
        try Task.checkCancellation()
        let texture = source.texture
        // Only sources without an alpha channel are uploaded to private memory.
        guard texture.storageMode != .private,
            texture.pixelFormat == .rgba8Unorm || texture.pixelFormat == .bgra8Unorm
        else { return .full }
        let shown = SIMD2(
            source.uvScale.x * Float(texture.width), source.uvScale.y * Float(texture.height))
        let width = max(1, min(texture.width, Int(shown.x.rounded(.up))))
        let height = max(1, min(texture.height, Int(shown.y.rounded(.up))))
        var scan = Scan(height: height)
        let rows = stripRows(width: width, height: height)
        var strip = [UInt8](repeating: 0, count: width * rows * 4)
        var top = 0
        while top < height {
            try Task.checkCancellation()
            let count = min(rows, height - top)
            strip.withUnsafeMutableBytes {
                texture.getBytes(
                    $0.baseAddress!, bytesPerRow: width * 4,
                    from: MTLRegionMake2D(0, top, width, count), mipmapLevel: 0)
            }
            strip.withUnsafeBufferPointer { scan.add($0, width: width, top: top, rows: count) }
            top += count
        }
        return scan.content(width: width, shown: shown)
    }

    /// Straight RGBA rows, top row first. For tests of the pixel rules.
    static func content(
        rgba: [UInt8], width: Int, height: Int, uvScale: SIMD2<Float> = SIMD2(repeating: 1)
    ) -> WSSImageContent {
        var scan = Scan(height: height)
        rgba.withUnsafeBufferPointer { scan.add($0, width: width, top: 0, rows: height) }
        return scan.content(
            width: width, shown: SIMD2(uvScale.x * Float(width), uvScale.y * Float(height)))
    }

    /// Per horizontal texel boundary the leftmost and rightmost visible texel edge.
    private struct Scan {
        private var left: [Int32]
        private var right: [Int32]
        init(height: Int) {
            left = Array(repeating: .max, count: height + 1)
            right = Array(repeating: .min, count: height + 1)
        }
        mutating func add(_ pixels: UnsafeBufferPointer<UInt8>, width: Int, top: Int, rows: Int) {
            for row in 0..<rows {
                let alpha = row * width * 4 + 3
                var first = 0
                while first < width, pixels[alpha + first * 4] < WSSAlphaAnalysis.threshold {
                    first += 1
                }
                if first == width { continue }
                var last = width - 1
                while pixels[alpha + last * 4] < WSSAlphaAnalysis.threshold { last -= 1 }
                for boundary in (top + row)...(top + row + 1) {
                    left[boundary] = min(left[boundary], Int32(first))
                    right[boundary] = max(right[boundary], Int32(last + 1))
                }
            }
        }
        func content(width: Int, shown: SIMD2<Float>) -> WSSImageContent {
            // Sorted by row, then column, as the hull construction needs.
            var points: [SIMD2<Int32>] = []
            for y in left.indices where left[y] != .max {
                points.append(SIMD2(left[y], Int32(y)))
                points.append(SIMD2(right[y], Int32(y)))
            }
            guard !points.isEmpty else { return .empty }
            let hull = WSSAlphaAnalysis.convexHull(points)
            let height = Int32(left.count - 1)
            if hull.count == 4,
                hull.allSatisfy({
                    ($0.x == 0 || $0.x == Int32(width)) && ($0.y == 0 || $0.y == height)
                })
            {
                return .full
            }
            return .hull(
                hull.map {
                    SIMD2(
                        min(1, Float($0.x) / shown.x) - 0.5,
                        0.5 - min(1, Float($0.y) / shown.y))
                })
        }
    }

    /// Monotone chain over points sorted by (y, x).
    static func convexHull(_ points: [SIMD2<Int32>]) -> [SIMD2<Int32>] {
        guard points.count > 2 else { return points }
        func turns(_ o: SIMD2<Int32>, _ a: SIMD2<Int32>, _ b: SIMD2<Int32>) -> Int64 {
            Int64(a.x - o.x) * Int64(b.y - o.y) - Int64(a.y - o.y) * Int64(b.x - o.x)
        }
        func chain(_ sequence: some Sequence<SIMD2<Int32>>) -> [SIMD2<Int32>] {
            var result: [SIMD2<Int32>] = []
            for point in sequence {
                while result.count >= 2,
                    turns(result[result.count - 2], result[result.count - 1], point) <= 0
                {
                    result.removeLast()
                }
                result.append(point)
            }
            result.removeLast()
            return result
        }
        return chain(points) + chain(points.reversed())
    }
}

/// One analysis at a time in the whole process, so temporary memory does not grow
/// with the number of images or editors.
actor WSSAlphaAnalyzer {
    typealias Work = @Sendable (WSSAlphaSource) throws -> WSSImageContent
    static let shared = WSSAlphaAnalyzer()
    private let work: Work
    init(work: @escaping Work = { try WSSAlphaAnalysis.content(of: $0) }) { self.work = work }
    func content(of source: WSSAlphaSource) throws -> WSSImageContent {
        try Task.checkCancellation()
        return try work(source)
    }
}

/// The results of one editor session, keyed by image content. A replaced image has
/// another key, so a late result can never describe the new image.
@MainActor final class WSSAlphaBoundsStore {
    typealias Analyze = @Sendable (WSSAlphaSource) async throws -> WSSImageContent
    var analyze: Analyze = { try await WSSAlphaAnalyzer.shared.content(of: $0) }
    private var results: [WSSAlphaKey: WSSImageContent] = [:]
    private var tasks: [WSSAlphaKey: Task<Void, Never>] = [:]
    private var closed = false

    func content(for key: WSSAlphaKey) -> WSSImageContent? { results[key] }
    var pendingCount: Int { tasks.count }

    func request(_ key: WSSAlphaKey, source: WSSAlphaSource) {
        guard !closed, results[key] == nil, tasks[key] == nil else { return }
        let analyze = analyze
        tasks[key] = Task { [weak self] in
            let value = try? await analyze(source)
            guard let self, !closed, !Task.isCancelled else { return }
            tasks[key] = nil
            if let value { results[key] = value }
        }
    }

    func waitForAnalyses() async {
        for task in Array(tasks.values) { await task.value }
    }

    func close() {
        closed = true
        for task in tasks.values { task.cancel() }
        tasks.removeAll()
        results.removeAll()
    }
}
