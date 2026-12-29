import CoreGraphics
import Foundation
import Metal
import simd

/// The relief field of one contour, computed from its shape by the code that raised notes use.
/// Lengths are fractions of the font size, Y points down.
final class WSSTextField {
    let texture: MTLTexture
    /// The contour, and the texture with its border around it.
    let box, tile: SIMD4<Float>
    /// Texels per font size. Very long joined contours get fewer than requested.
    let texels: Int
    /// Stroke widths on the middle lines: thin ones (a tenth is thinner), and the usual one,
    /// weighted by area so that hairlines do not decide.
    let thin, stroke: Float

    static let margin: CGFloat = 0.1
    /// Metal allows 16,384 texels per side.
    private static let maximumSide: CGFloat = 16000

    private struct Raster {
        let texels, width, height: Int

        init(_ box: CGRect, texels requested: Int) {
            let longest = max(box.width, box.height) + 2 * WSSTextField.margin
            texels = max(1, min(requested, Int(WSSTextField.maximumSide / longest)))
            let scale = CGFloat(texels)
            // Multiples of 32 keep the first smaller levels exactly aligned.
            func side(_ length: CGFloat) -> Int {
                (Int(((length + 2 * WSSTextField.margin) * scale).rounded(.up)) + 31) / 32 * 32
            }
            width = side(box.width)
            height = side(box.height)
        }
    }

    /// Size of the texture in texels without its smaller levels, known before it is computed.
    static func area(_ block: WSSTextSetting.Block, texels: Int) -> Int {
        let raster = Raster(block.box, texels: texels)
        return raster.width * raster.height
    }
    /// The memory Metal will give the texture, known before it is computed.
    static func bytes(_ block: WSSTextSetting.Block, texels: Int, device: MTLDevice) -> Int {
        let raster = Raster(block.box, texels: texels)
        let size = device.heapTextureSizeAndAlign(
            descriptor: WSSReliefField.descriptor(width: raster.width, height: raster.height))
        let page = 16384
        return (size.size + page - 1) / page * page
    }

    init(_ block: WSSTextSetting.Block, texels requested: Int, device: MTLDevice) throws {
        let outline = block.box
        let raster = Raster(outline, texels: requested)
        let width = raster.width
        let height = raster.height
        let scale = CGFloat(raster.texels)
        let margin = Self.margin
        let mask = try Self.mask(width: width, height: height) { context in
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: scale, y: -scale)
            context.translateBy(x: margin - outline.minX, y: margin - outline.minY)
            context.addPath(block.contour)
            context.fillPath(using: .winding)
        }
        let field = try WSSReliefField(
            mask: mask, width: width, height: height, scale: raster.texels)
        texture = try WSSReliefField.texture(
            field.texels, width: width, height: height, device: device)
        texels = raster.texels
        box = SIMD4(
            Float(outline.minX), Float(outline.minY), Float(outline.width), Float(outline.height))
        tile = SIMD4(
            Float(outline.minX - margin), Float(outline.minY - margin),
            Float(width) / Float(texels), Float(height) / Float(texels))
        (thin, stroke) = Self.strokes(field, texels: texels)
    }

    private static func mask(width: Int, height: Int, draw: (CGContext) -> Void) throws -> [Float] {
        var bytes = [UInt8](repeating: 0, count: width * height)
        try bytes.withUnsafeMutableBytes { memory in
            guard
                let context = CGContext(
                    data: memory.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
            else { throw WSSSceneError.preparationFailed("text contour") }
            context.setFillColor(gray: 1, alpha: 1)
            draw(context)
        }
        return bytes.map { Float($0) / 255 }
    }

    /// Reads the stroke widths where the distance to the contour is largest.
    private static func strokes(_ field: WSSReliefField, texels scale: Int) -> (
        thin: Float, stroke: Float
    ) {
        let width = field.width
        let counted = field.texels.withUnsafeBufferPointer { texels -> [Int] in
            var counts = [Int](repeating: 0, count: 32769)
            // Half a texel is not a stroke.
            let least = Int32(32767 / scale)
            for y in 1..<(field.height - 1) {
                for i in (y * width + 1)..<(y * width + width - 1) {
                    let d = texels[i].x
                    if d < 0, -Int32(d) > least, d <= texels[i - 1].x, d <= texels[i + 1].x,
                        d <= texels[i - width].x, d <= texels[i + width].x
                    {
                        counts[-Int(d)] += 1
                    }
                }
            }
            return counts
        }
        let total = counted.reduce(0, +)
        guard total > 0 else { return (0.02, 0.02) }
        // The distance is half a stroke in a range of half a font size.
        var remaining = total / 10
        var thin = 0
        for (value, count) in counted.enumerated() where count > 0 {
            thin = value
            remaining -= count
            if remaining < 0 { break }
        }
        var area = counted.enumerated().reduce(0) { $0 + $1.offset * $1.element } / 2
        var stroke = 0
        for (value, count) in counted.enumerated() where count > 0 {
            stroke = value
            area -= value * count
            if area <= 0 { break }
        }
        return (Float(thin) / 32767, Float(stroke) / 32767)
    }
}

/// All living fields. Equal contours share one, whatever layer, scene or display draws them;
/// a field ends with the last text that uses it.
enum WSSTextFields {
    private struct Key: Hashable {
        let device: UInt64
        let contour: Data
        let texels: Int
    }
    private struct Weak {
        weak var value: WSSTextField?
    }
    /// Held while computing, so that a second display waits for the result.
    private static let computing = NSLock()
    private static let lock = NSLock()
    nonisolated(unsafe) private static var live: [Key: Weak] = [:]
    nonisolated(unsafe) private static var computed = 0

    /// Counts computed fields, which living ones must not repeat.
    static var computations: Int { lock.withLock { computed } }
    static var living: Int { lock.withLock { live.values.count { $0.value != nil } } }

    /// Largest number of texels computed at the same time. It bounds the working memory of about
    /// 60 bytes per texel, which macOS keeps with the process for the next computation.
    static let parallelTexels = 2 * 1024 * 1024

    /// Returns the fields in the order of the blocks and computes missing ones at the same time.
    static func prepare(_ blocks: [WSSTextSetting.Block], texels: Int, device: MTLDevice) throws
        -> [WSSTextField]
    {
        func key(_ block: WSSTextSetting.Block) -> Key {
            Key(device: device.registryID, contour: block.contourID, texels: texels)
        }
        computing.lock()
        defer { computing.unlock() }
        var ready: [Key: WSSTextField] = [:]
        lock.withLock {
            live = live.filter { $0.value.value != nil }
            for block in blocks { ready[key(block)] = live[key(block)]?.value }
        }
        var missing: [(key: Key, block: WSSTextSetting.Block, area: Int)] = []
        var listed = Set(ready.keys)
        for block in blocks where listed.insert(key(block)).inserted {
            missing.append((key(block), block, WSSTextField.area(block, texels: texels)))
        }
        missing.sort { $0.area > $1.area }
        while !missing.isEmpty {
            // A superseded text stops between the groups.
            try Task.checkCancellation()
            var batch: [(key: Key, block: WSSTextSetting.Block, area: Int)] = []
            var area = 0
            missing.removeAll { item in
                guard batch.isEmpty || area + item.area <= parallelTexels else { return false }
                area += item.area
                batch.append(item)
                return true
            }
            let work = batch
            var made = [Result<WSSTextField, Error>?](repeating: nil, count: work.count)
            made.withUnsafeMutableBufferPointer { results in
                nonisolated(unsafe) let results = results
                DispatchQueue.concurrentPerform(iterations: work.count) { index in
                    results[index] = Result {
                        try autoreleasepool {
                            try WSSTextField(work[index].block, texels: texels, device: device)
                        }
                    }
                }
            }
            for (item, result) in zip(work, made) { ready[item.key] = try result?.get() }
            lock.withLock {
                computed += work.count
                for item in work { live[item.key] = Weak(value: ready[item.key]) }
            }
        }
        return try blocks.map { block in
            guard let field = ready[key(block)] else {
                throw WSSSceneError.preparationFailed("text field")
            }
            return field
        }
    }
}
