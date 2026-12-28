import Foundation
import ImageIO
import Metal
import simd

extension WSSReliefPattern {
    /// For the shader: kind, size, strength (negative for engraved), and the unit vector
    /// across the grooves (Y down), for a picture that of its height, with its aspect.
    var uniforms: (SIMD4<Float>, SIMD4<Float>) {
        let kind: Float =
            switch kind {
            case .grooves: 1
            case .weave: 2
            case .hammered: 3
            case .diamonds: 4
            case .image: 5
            case .custom: 6
            }
        if self.kind == .custom, let picture {
            let angle = Float(picture.direction) * .pi / 180
            return (
                SIMD4(kind, Float(picture.size), Float(effectiveStrength), 0),
                SIMD4(
                    sin(angle), cos(angle),
                    Float(picture.image.width) / Float(picture.image.height), 0)
            )
        }
        let angle = Float(direction) * .pi / 180
        return (
            SIMD4(kind, Float(size), Float(effectiveStrength), 0),
            SIMD4(sin(angle), cos(angle), 0, 0)
        )
    }

    /// Patterns in cells, for places in shape units. The height is 0…1.
    static let shader = """
        struct ReliefPattern {
            float2 slope;    // of the height, within the shape
            float height;
            float strength;  // negative for engraved patterns, 0 for none
            float cell;      // narrower strokes stay smooth, 0 for none
        };

        // Smaller than some pixels per cell a pattern fades out evenly instead of flickering.
        // The size on screen includes perspective, turns and the resolution.
        float calmPattern(float cell, float2 px, float2 py) {
            return smoothstep(3.0f, 7.0f, cell / max(max(length(px), length(py)), 1e-6f));
        }

        float patternThread(float f) {
            return smoothstep(0.0f, 1.0f, 1 - 2 * abs(f)) * 0.5f
                + 0.5f * sqrt(max(1 - 4 * f * f, 0.0f));
        }

        float patternHeight(int kind, float2 m) {
            if (kind == 1) {
                float d = abs(fract(m.x) - 0.5f);
                return exp(-d * d / 0.030f);
            }
            if (kind == 2) {
                // Plain weave: both threads change sides, the higher one counts.
                float2 cell = floor(m), f = fract(m) - 0.5f;
                float warp = patternThread(f.x) * (0.62f + 0.38f * sin(M_PI_F * (m.y + cell.x)));
                float weft = patternThread(f.y) * (0.62f - 0.38f * sin(M_PI_F * (m.x + cell.y)));
                return max(warp, weft);
            }
            // Quilted fields between crossed lines.
            float2 k = float2(m.x + 0.577f * m.y, m.x - 0.577f * m.y);
            float2 d = abs(sin(M_PI_F * k));
            return smoothstep(0.0f, 0.75f, d.x * d.y);
        }

        // An upright picture around the middle of the shape. Every other repetition is mirrored.
        ReliefPattern picturePattern(float2 q, float2 px, float2 py, float4 settings,
                                     float4 axis, texture2d<float> tile) {
            constexpr float detail = \(WSSPictureTile.cells);
            float cell = settings.y / detail;
            // A picture has details of any size, so narrow strokes show it as well.
            ReliefPattern out = {float2(0), 0, settings.z * calmPattern(cell, px, py), 0};
            if (abs(out.strength) <= 0.002f) { out.strength = 0; return out; }
            float2x2 turn = float2x2(float2(axis.y, -axis.x), axis.xy);
            float2 size = settings.y * float2(axis.z, 1);
            float2 uv = q * turn / size + 0.5f;
            constexpr sampler s(coord::normalized, address::mirrored_repeat, filter::linear,
                                mip_filter::linear);
            float3 value = tile.sample(s, uv, gradient2d(px * turn / size, py * turn / size)).xyz;
            float2 side = 1 - 2 * fmod(abs(floor(uv)), 2.0f);
            out.height = value.x;
            out.slope = turn * (value.yz * side) * (\(WSSReliefTile.slopeLimit) * 0.30f);
            return out;
        }

        ReliefPattern reliefPattern(float2 q, float2 px, float2 py, float4 settings, float4 axis,
                                    texture2d<float> tile) {
            float cell = settings.y;
            ReliefPattern out = {float2(0), 0, settings.z * calmPattern(cell, px, py), cell};
            if (abs(out.strength) <= 0.002f) { out.strength = 0; return out; }
            // Columns are the axes of the pattern: across and along the grooves.
            float2x2 turn = float2x2(axis.xy, float2(axis.y, -axis.x));
            float2 m = q * turn / cell;
            int kind = int(settings.x);
            float2 slope;
            if (kind == 3) {
                constexpr sampler s(coord::normalized, address::repeat, filter::linear,
                                    mip_filter::linear);
                constexpr float cells = \(WSSHammeredTile.cells);
                float3 value = tile.sample(
                    s, m / cells, gradient2d(px * turn / (cell * cells), py * turn / (cell * cells))
                ).xyz;
                out.height = value.x;
                slope = value.yz * \(WSSReliefTile.slopeLimit);
            } else {
                // Differences over about a pixel also smooth the pattern.
                float e = max(0.05f, 0.8f * max(length(px), length(py)) / cell);
                float2 x = float2(e, 0), y = float2(0, e);
                out.height = patternHeight(kind, m);
                slope = float2(patternHeight(kind, m + x) - patternHeight(kind, m - x),
                               patternHeight(kind, m + y) - patternHeight(kind, m - y)) / (2 * e);
            }
            out.slope = turn * slope * 0.30f;
            return out;
        }
        """
}

/// A prepared pattern: height and slope of every texel, with averaged smaller levels. Reading
/// it costs the shader one sample. It knows nothing about the shape it is drawn on.
final class WSSReliefTile {
    /// Slope per cell at the end of the stored range.
    static let slopeLimit: Float = 4
    let texture: MTLTexture

    private enum Content: Hashable {
        case hammered
        case picture(Data)
    }
    private struct Key: Hashable {
        let device: UInt64
        let content: Content
    }
    private struct Weak {
        weak var value: WSSReliefTile?
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var live: [Key: Weak] = [:]

    static func hammered(device: MTLDevice) throws -> WSSReliefTile {
        try shared(.hammered, device: device) {
            (WSSHammeredTile.texels(), WSSHammeredTile.side, WSSHammeredTile.side)
        }
    }

    /// Pictures with the same bytes share one tile, whatever their files are called.
    static func picture(_ bytes: Data, device: MTLDevice) throws -> WSSReliefTile {
        try shared(.picture(WSSContentFingerprint(bytes).sha256), device: device) {
            guard let picture = WSSPictureTile(bytes) else {
                throw WSSSceneError.preparationFailed("pattern picture")
            }
            return (picture.texels, picture.width, picture.height)
        }
    }

    /// Everything that draws a pattern shares its tile while any of it is in use.
    private static func shared(
        _ content: Content, device: MTLDevice,
        make: () throws -> (texels: [SIMD4<Int16>], width: Int, height: Int)
    ) throws -> WSSReliefTile {
        let key = Key(device: device.registryID, content: content)
        if let ready = lock.withLock({ live[key]?.value }) { return ready }
        // Computed without the lock, so that other scenes do not wait for a large picture.
        let (texels, width, height) = try make()
        let made = WSSReliefTile(
            try WSSReliefField.texture(texels, width: width, height: height, device: device))
        return lock.withLock {
            if let ready = live[key]?.value { return ready }
            live = live.filter { $0.value.value != nil }
            live[key] = Weak(value: made)
            return made
        }
    }

    private init(_ texture: MTLTexture) { self.texture = texture }
}

/// A picture as height and slope. Contrast and slopes are evened out, so that the same
/// strength looks alike for soft and for strong pictures.
struct WSSPictureTile {
    /// Texels of the longer side. More detail does not show on a note.
    static let longSide = 512
    /// Slopes count per eighth of the picture height, a typical size of its details.
    static let cells = 8
    let texels: [SIMD4<Int16>]
    let width, height: Int

    init?(_ bytes: Data) {
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        let share = Double(Self.longSide) / Double(max(image.width, image.height))
        let width = max(8, Int((Double(image.width) * share).rounded()))
        let height = max(8, Int((Double(image.height) * share).rounded()))
        guard let gray = Self.gray(image, width, height) else { return nil }
        self.width = width
        self.height = height
        texels = Self.texels(
            gray, width: width, height: height,
            aspect: Float(image.width) / Float(image.height))
    }

    /// Brightness 0…1. Transparent places are low.
    private static func gray(_ image: CGImage, _ width: Int, _ height: Int) -> [Float]? {
        var result = [Float](repeating: 0, count: width * height)
        let drawn = result.withUnsafeMutableBytes { bytes in
            guard let space = CGColorSpace(name: CGColorSpace.genericGrayGamma2_2),
                let context = CGContext(
                    data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 32,
                    bytesPerRow: width * MemoryLayout<Float>.stride, space: space,
                    bitmapInfo: CGImageAlphaInfo.none.rawValue
                        | CGBitmapInfo.floatComponents.rawValue
                        | CGBitmapInfo.byteOrder32Little.rawValue)
            else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? result : nil
    }

    private static func texels(_ gray: [Float], width: Int, height: Int, aspect: Float)
        -> [SIMD4<Int16>]
    {
        let ordered = gray.sorted()
        func share(_ part: Double) -> Float { ordered[Int(Double(ordered.count - 1) * part)] }
        // Without a few outliers, unless a small drawing on an even ground is all there is.
        var (low, high) = (share(0.01), share(0.99))
        if high - low < 0.1 { (low, high) = (ordered[0], ordered[ordered.count - 1]) }
        let contrast = high - low
        let range = max(contrast, 0.1)
        let heights = gray.map { simd_clamp(($0 - low) / range, 0, 1) }

        let perCell = SIMD2(
            Float(width) / (aspect * Float(cells)), Float(height) / Float(cells))
        var slopes = [SIMD2<Float>](repeating: .zero, count: heights.count)
        WSSMusicNotesContour.rows(of: &slopes, width: width, height: height) { row, y in
            func at(_ x: Int, _ dy: Int) -> Float {
                // Beyond the border the picture continues mirrored.
                let column = x < 0 ? 0 : x == width ? width - 1 : x
                let line = y + dy < 0 ? 0 : y + dy == height ? height - 1 : y + dy
                return heights[line * width + column]
            }
            for x in 0..<width {
                let right = at(x + 1, -1) + 2 * at(x + 1, 0) + at(x + 1, 1)
                let left = at(x - 1, -1) + 2 * at(x - 1, 0) + at(x - 1, 1)
                let below = at(x - 1, 1) + 2 * at(x, 1) + at(x + 1, 1)
                let above = at(x - 1, -1) + 2 * at(x, -1) + at(x + 1, -1)
                row[x] = SIMD2(right - left, below - above) / 8 * perCell
            }
        }
        // Only places with structure count, so an even ground does not raise the rest.
        let lengths = slopes.map { simd_length($0) }
        let steepest = lengths.max() ?? 0
        let structured = lengths.filter { $0 > 0.1 * steepest }.sorted()
        // The slope hammered dents reach as well.
        let target: Float = 2.6
        var gain: Float = 1
        if !structured.isEmpty {
            let typical = structured[Int(Double(structured.count - 1) * 0.95)]
            // The noise of a nearly even picture stays low.
            gain = min(target / max(typical, 1e-4), 6 * min(contrast / 0.1, 1))
        }
        let limit = WSSReliefTile.slopeLimit
        return zip(heights, slopes).map { height, slope in
            var slope = slope * gain
            let length = simd_length(slope)
            if length > limit { slope *= limit / length }
            slope *= 32767 / limit
            return SIMD4(Int16(height * 32767), Int16(slope.x), Int16(slope.y), 0)
        }
    }
}

/// A repeating square of dents at irregular places, computed once.
enum WSSHammeredTile {
    static let cells = 16
    static let texelsPerCell = 32
    static let side = cells * texelsPerCell

    /// Height and slope per cell of every texel.
    static func texels() -> [SIMD4<Int16>] {
        let slopeLimit = WSSReliefTile.slopeLimit
        let centers = Self.centers()
        var result = [SIMD4<Int16>](repeating: .zero, count: side * side)
        WSSMusicNotesContour.rows(of: &result, width: side, height: side) { row, y in
            for x in 0..<side {
                let p = (SIMD2(Float(x), Float(y)) + 0.5) / Float(texelsPerCell)
                let step: Float = 0.05
                let dx =
                    height(p + SIMD2(step, 0), centers) - height(p - SIMD2(step, 0), centers)
                let dy =
                    height(p + SIMD2(0, step), centers) - height(p - SIMD2(0, step), centers)
                let slope = simd_clamp(
                    SIMD2(dx, dy) / (2 * step * slopeLimit), SIMD2(repeating: -1),
                    SIMD2(repeating: 1))
                row[x] = SIMD4(
                    Int16(height(p, centers) * 32767), Int16(slope.x * 32767),
                    Int16(slope.y * 32767), 0)
            }
        }
        return result
    }

    /// One middle in every cell, moved by up to 0.3 cells.
    private static func centers() -> [SIMD2<Float>] {
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next() -> Float {
            // SplitMix64, the same on every Mac.
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Float((z ^ (z >> 31)) >> 40) / Float(1 << 24)
        }
        return (0..<(cells * cells)).map { _ in
            let x = next()
            return SIMD2(0.2 + 0.6 * x, 0.2 + 0.6 * next())
        }
    }

    private static func height(_ p: SIMD2<Float>, _ centers: [SIMD2<Float>]) -> Float {
        let cell = SIMD2<Int>(Int(p.x.rounded(.down)), Int(p.y.rounded(.down)))
        var sum: Float = 0
        for y in (cell.y - 1)...(cell.y + 1) {
            for x in (cell.x - 1)...(cell.x + 1) {
                let index = (y + cells) % cells * cells + (x + cells) % cells
                let offset = SIMD2(Float(x), Float(y)) + centers[index] - p
                // A soft minimum of the distances leaves no hard ridges.
                sum += exp(-14 * simd_length_squared(offset))
            }
        }
        return simd_clamp(1 + log(sum + 1e-6) / 14 * 2.6, 0, 1)
    }
}
