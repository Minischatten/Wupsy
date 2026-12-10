// B2 prototype (air and soap bubbles), not part of the product.
// Synthetic backgrounds only, plus one image the operator picks at run time.
import AppKit
import Metal
import simd

enum BackgroundKind: Int, CaseIterable {
    case light, dark, gradient, underwater, checker, layers, custom
    var title: String {
        [
            "Hell", "Dunkel", "Farbverlauf", "Strukturiert (unterwasserartig)", "Schachbrett",
            "Mehrere Ebenen (Brechung R1/R2)", "Eigenes Bild",
        ][rawValue]
    }
}

struct Background {
    var base: MTLTexture
    var overlay: MTLTexture?
    var rays = false
}

enum Backgrounds {
    static let width = 1920
    static let height = 1080

    static func texture(_ device: MTLDevice, _ pixels: [UInt8]) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        d.usage = .shaderRead
        d.storageMode = .shared
        let t = device.makeTexture(descriptor: d)!
        pixels.withUnsafeBytes {
            t.replace(
                region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                withBytes: $0.baseAddress!, bytesPerRow: width * 4)
        }
        return t
    }

    /// Generates premultiplied BGRA from a per-pixel function returning straight RGBA.
    static func generate(_ f: (Float, Float, Int, Int) -> SIMD4<Float>) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let c = f(Float(x), Float(y), x, y)
                let a = min(1, max(0, c.w))
                let i = (y * width + x) * 4
                out[i] = UInt8(min(1, max(0, c.z * a)) * 255)
                out[i + 1] = UInt8(min(1, max(0, c.y * a)) * 255)
                out[i + 2] = UInt8(min(1, max(0, c.x * a)) * 255)
                out[i + 3] = UInt8(a * 255)
            }
        }
        return out
    }

    static func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
        a + (b - a) * min(1, max(0, t))
    }

    static func underwater() -> [UInt8] {
        let heightF = Float(height)
        return generate { x, y, _, _ in
            let v = y / heightF
            var c = mix(SIMD3(0.06, 0.58, 0.66), SIMD3(0.02, 0.08, 0.26), pow(v, 0.8))
            let a = sin(x * 0.021 + sin(y * 0.017) * 2) * sin(y * 0.025 - x * 0.012 + 1.7)
            c += SIMD3(0.5, 0.85, 0.9) * (pow(max(a, 0), 3) * 0.2 * (1 - v))
            if y > heightF * 0.88 {
                let s = 0.5 + 0.5 * sin(x * 0.03 + sin(y * 0.2) * 2)
                c = mix(c, SIMD3(0.55, 0.48, 0.32) * (0.6 + 0.3 * s), (y - heightF * 0.88) / 14)
            }
            for k in 0..<9 {
                let xk = 120 + Float(k) * 215
                let wob = 18 * sin(y * 0.01 + Float(k) * 1.7)
                let width = 8 * (1 - v * 0.3) + 4 * sin(Float(k))
                if y > heightF * 0.34 && abs(x - xk - wob) < width {
                    c = mix(c, SIMD3(0.04, 0.3, 0.14), 0.85)
                }
            }
            return SIMD4(c, 1)
        }
    }

    static func overlayShapes() -> [UInt8] {
        let widthF = Float(width)
        return generate { x, y, _, _ in
            var c = SIMD4<Float>(0, 0, 0, 0)
            func fish(_ cx: Float, _ cy: Float, _ s: Float, _ col: SIMD3<Float>) {
                let dx = (x - cx) / (70 * s)
                let dy = (y - cy) / (30 * s)
                if dx * dx + dy * dy < 1 { c = SIMD4(col, 1) }
                let tx = (x - (cx + 66 * s)) / (40 * s)
                let ty = (y - cy) / (34 * s)
                if tx > 0 && tx < 1 && abs(ty) < tx { c = SIMD4(col * 0.8, 1) }
                if (x - (cx - 38 * s)) * (x - (cx - 38 * s)) + (y - (cy - 6 * s))
                    * (y - (cy - 6 * s))
                    < 25 * s * s
                {
                    c = SIMD4(0.05, 0.05, 0.05, 1)
                }
            }
            fish(500, 420, 1.4, SIMD3(1.0, 0.5, 0.1))
            fish(1180, 620, 1.9, SIMD3(0.95, 0.8, 0.15))
            fish(1540, 330, 1.1, SIMD3(0.9, 0.3, 0.45))
            // Pole with a flag and rocks at the bottom.
            if abs(x - 820) < 14 && y > 200 { c = SIMD4(0.25, 0.18, 0.12, 1) }
            if x > 834 && x < 934 && y > 200 && y < 280 { c = SIMD4(0.85, 0.1, 0.1, 1) }
            let rx = (x - widthF * 0.2) / 260
            let ry = (y - 1010) / 150
            if rx * rx + ry * ry < 1 { c = SIMD4(0.18, 0.16, 0.2, 1) }
            let sx = (x - widthF * 0.78) / 340
            let sy = (y - 1030) / 170
            if sx * sx + sy * sy < 1 { c = SIMD4(0.22, 0.2, 0.24, 1) }
            return c
        }
    }

    static func make(_ kind: BackgroundKind, device: MTLDevice, custom: MTLTexture?) -> Background {
        let widthF = Float(width)
        let heightF = Float(height)
        switch kind {
        case .light:
            return Background(
                base: texture(
                    device,
                    generate { x, y, _, _ in
                        SIMD4(
                            SIMD3(repeating: 0.97 - 0.07 * (y / heightF) - 0.03 * (x / widthF)), 1)
                    }))
        case .dark:
            return Background(
                base: texture(
                    device,
                    generate { x, y, _, _ in
                        let d = length(SIMD2(x / widthF - 0.5, y / heightF - 0.5))
                        return SIMD4(SIMD3(0.02, 0.025, 0.04) + SIMD3(repeating: 0.03 * (1 - d)), 1)
                    }))
        case .gradient:
            return Background(
                base: texture(
                    device,
                    generate { x, y, _, _ in
                        let t = (x / widthF + y / heightF) / 2
                        let c =
                            t < 0.5
                            ? mix(SIMD3(0.55, 0.1, 0.55), SIMD3(0.95, 0.45, 0.2), t * 2)
                            : mix(SIMD3(0.95, 0.45, 0.2), SIMD3(0.1, 0.65, 0.7), (t - 0.5) * 2)
                        return SIMD4(c, 1)
                    }))
        case .underwater:
            return Background(base: texture(device, underwater()))
        case .checker:
            return Background(
                base: texture(
                    device,
                    generate { x, y, ix, iy in
                        let on = ((ix / 60) + (iy / 60)) % 2 == 0
                        var c: SIMD3<Float> = on ? SIMD3(0.12, 0.18, 0.34) : SIMD3(0.88, 0.92, 1.0)
                        if ix % 240 < 3 { c = SIMD3(0.9, 0.15, 0.15) }
                        if iy % 240 < 3 { c = SIMD3(0.1, 0.7, 0.2) }
                        return SIMD4(c, 1)
                    }))
        case .layers:
            return Background(
                base: texture(device, underwater()), overlay: texture(device, overlayShapes()),
                rays: true)
        case .custom:
            return Background(
                base: custom ?? texture(device, underwater()),
                overlay: nil, rays: false)
        }
    }

    /// An image chosen by the operator, scaled to fill the canvas.
    static func load(_ url: URL, device: MTLDevice) -> MTLTexture? {
        guard let image = NSImage(contentsOf: url),
            let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let info =
            CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard
                let ctx = CGContext(
                    data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: info)
            else { return false }
            let s = max(Double(width) / Double(cg.width), Double(height) / Double(cg.height))
            let w = Double(cg.width) * s
            let h = Double(cg.height) * s
            ctx.interpolationQuality = .high
            ctx.draw(
                cg,
                in: CGRect(
                    x: (Double(width) - w) / 2, y: (Double(height) - h) / 2, width: w, height: h))
            return true
        }
        return drawn ? texture(device, pixels) : nil
    }
}
