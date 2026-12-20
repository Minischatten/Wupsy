// Run with swift scripts/generate-note-textures.swift NEW_DIRECTORY on macOS.
// The output directory must not exist. The app uses the checked-in PNGs directly.
import AppKit

guard CommandLine.arguments.count == 2 else {
    fatalError("Expected a new output directory")
}
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)

enum Pattern: String, CaseIterable {
    case waves, metal, weave, grid, marble, fade
}
let n = 1024
let pi = Double.pi
func byte(_ v: Double) -> UInt8 { UInt8(max(0, min(255, (255 * v).rounded()))) }
for pattern in Pattern.allCases {
    let im = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bitmapFormat: .alphaNonpremultiplied, bytesPerRow: n * 4, bitsPerPixel: 32)!
    let p = im.bitmapData!
    for j in 0..<n {
        for i in 0..<n {
            let x = (Double(i) + 0.5) / Double(n)
            let y = (Double(j) + 0.5) / Double(n)
            var v = 0.0
            var a = 1.0
            var r = 0.0
            var g = 0.0
            var b = 0.0
            switch pattern {
            case .weave:
                let h = sin(128 * pi * x)
                let l = sin(128 * pi * y)
                v = 0.5 + 0.23 * (h + l) + 0.13 * sin(64 * pi * x) * sin(64 * pi * y)
            case .metal:
                let noise = sin(Double(j) * 782.17 + floor(x * 8) * 3.2) * 4321
                v =
                    0.52 + 0.34 * sin(x * 9) + 0.25 * (noise - floor(noise) - 0.5) + 0.09
                    * sin(Double(i + j * 73))
            case .marble:
                let z = sin(
                    x * 21 + y * 8 + 3 * sin(y * 9 + x * 3) + 0.45 * sin(x * 35 + y * 21) + 0.15
                        * sin(115 * y))
                v = 0.82 - 0.55 * pow(abs(z), 12) + 0.14 * z
            case .waves:
                let z = pi * 6 * (x + 0.18 * sin(9 * y))
                r = 0.55 + 0.45 * sin(z)
                g = 0.55 + 0.45 * sin(z + 2)
                b = 0.55 + 0.45 * sin(z + 4)
            case .fade:
                v = 1
                a = x
            case .grid:
                v = 1
                a = (i % (n / 16) < n / 64 || j % (n / 16) < n / 64) ? 1 : 0
            }
            if pattern != .waves {
                r = v
                g = v
                b = v
            }
            let q = p.advanced(by: 4 * (j * n + i))
            q[0] = byte(r)
            q[1] = byte(g)
            q[2] = byte(b)
            q[3] = byte(a)
        }
    }
    try im.representation(using: .png, properties: [:])!.write(
        to: directory.appendingPathComponent("NoteTexture-\(pattern.rawValue).png"),
        options: .withoutOverwriting)
}
