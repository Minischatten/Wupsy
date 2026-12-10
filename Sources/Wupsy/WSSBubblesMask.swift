import Foundation

/// Where the bubbles of a layer with the source `mask` are born: a table of the summed gray
/// values of the painted mask. It is computed once for each mask picture, on the CPU; there
/// is no texture of it. The chance of a texel is proportional to its gray value, so the
/// intensity weighs the places and never changes the number of bubbles.
struct WSSBubblesMaskDistribution: Equatable {
    /// Texels on the longer side of a mask that the editor creates, and the most a file may
    /// declare on either side.
    static let resolution = 512

    let width: Int
    let height: Int
    /// `cumulative[i]` is the sum of the gray values of the texels 0 through i, row by row
    /// from the top. At most 512 × 512 × 255, which fits into 32 bits.
    private let cumulative: [UInt32]

    init(_ bitmap: WSSMaskBitmap) throws {
        guard bitmap.width <= Self.resolution, bitmap.height <= Self.resolution else {
            throw WSSMaskError.invalid
        }
        width = bitmap.width
        height = bitmap.height
        var sum: UInt32 = 0
        var table = [UInt32]()
        table.reserveCapacity(bitmap.pixels.count)
        for value in bitmap.pixels {
            sum += UInt32(value)
            table.append(sum)
        }
        cumulative = table
    }

    /// Whether nothing is painted, so that no bubble can be born.
    var isEmpty: Bool { (cumulative.last ?? 0) == 0 }
    var tableBytes: Int { cumulative.count * MemoryLayout<UInt32>.stride }

    /// The birth place for two numbers in [0, 1), as a fraction of the canvas with the
    /// origin at the lower left, Y up. `a` picks the texel and the place across it, `b` the
    /// place along it. Nil where nothing is painted.
    func point(_ a: Double, _ b: Double) -> SIMD2<Double>? {
        guard let total = cumulative.last, total > 0 else { return nil }
        let target = a * Double(total)
        // The first texel whose sum exceeds the target; texels without paint are never it.
        var low = 0
        var high = cumulative.count - 1
        while low < high {
            let middle = (low + high) / 2
            if Double(cumulative[middle]) > target { high = middle } else { low = middle + 1 }
        }
        let before = low > 0 ? cumulative[low - 1] : 0
        let weight = Double(cumulative[low] - before)
        let across = min(0.999_999, max(0, (target - Double(before)) / max(1, weight)))
        let x = (Double(low % width) + across) / Double(width)
        let fromTop = (Double(low / width) + b) / Double(height)
        return SIMD2(x, 1 - fromTop)
    }

    /// The size of a new mask over a canvas: its aspect, `resolution` on the longer side.
    static func maskSize(canvas: [Float]) -> [Float] {
        let longer = max(canvas.first ?? 1, canvas.last ?? 1)
        guard canvas.count == 2, longer > 0 else { return canvas }
        let factor = Float(resolution) / longer
        return canvas.map { max(1, ($0 * factor).rounded()) }
    }

    /// An imported picture of another size, averaged down to the mask size of the canvas.
    /// Pictures that are small enough stay as they are.
    static func fitted(_ bitmap: WSSMaskBitmap, canvas: [Float]) throws -> WSSMaskBitmap {
        guard max(bitmap.width, bitmap.height) > resolution else { return bitmap }
        let size = maskSize(canvas: canvas)
        let width = min(resolution, Int(size[0]))
        let height = min(resolution, Int(size[1]))
        var pixels = Data(count: width * height)
        let source = [UInt8](bitmap.pixels)
        for y in 0..<height {
            let top = y * bitmap.height / height
            let bottom = max(top + 1, (y + 1) * bitmap.height / height)
            for x in 0..<width {
                let left = x * bitmap.width / width
                let right = max(left + 1, (x + 1) * bitmap.width / width)
                var sum = 0
                for row in top..<bottom {
                    for column in left..<right { sum += Int(source[row * bitmap.width + column]) }
                }
                let count = (bottom - top) * (right - left)
                // Faint paint must not vanish: any paint keeps at least the lowest value.
                pixels[y * width + x] = sum == 0 ? 0 : UInt8(max(1, (sum + count / 2) / count))
            }
        }
        return try WSSMaskBitmap(width: width, height: height, uvScale: SIMD2(1, 1), pixels: pixels)
    }
}

extension WSSBubblesLayer {
    /// Whether drawing the layer needs the table of its mask.
    var neededMask: WSSNativeImageDefinition? {
        isAnimated && bubbles.source == .mask ? mask : nil
    }
}

extension WSSScene {
    /// The tables of all masks that bubble layers draw from: one for each picture, shared by
    /// the layers that use it. `known` tables are taken over instead of computed again.
    func bubbleMaskTables(
        assets: any WSSImageAssetSource, known: [String: WSSBubblesMaskDistribution] = [:]
    ) throws -> [String: WSSBubblesMaskDistribution] {
        var tables: [String: WSSBubblesMaskDistribution] = [:]
        for case .bubbles(let layer) in layers {
            guard let definition = layer.neededMask, tables[definition.asset] == nil else {
                continue
            }
            if let table = known[definition.asset] {
                tables[definition.asset] = table
                continue
            }
            try Task.checkCancellation()
            let bitmap = try WSSMaskBitmap(assets.mask(for: WSSAssetID(value: definition.asset)))
            guard bitmap.width == definition.width, bitmap.height == definition.height else {
                throw WSSMaskError.invalid
            }
            tables[definition.asset] = try WSSBubblesMaskDistribution(bitmap)
        }
        return tables
    }
}
