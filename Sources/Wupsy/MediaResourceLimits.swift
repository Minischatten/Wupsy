import Foundation
import ImageIO

/// Size limits of normal images and GIFs. They are read from the file header,
/// before pixels are decoded or per-frame metadata is collected. Image resources
/// inside WSS scenes and in the editor keep their own, tighter limits.
struct MediaResourceLimit: Equatable, Sendable {
    let maximumPixels: Int
    let maximumSide: Int

    static let image = MediaResourceLimit(maximumPixels: 150_000_000, maximumSide: 32_768)
    static let gifCanvas = MediaResourceLimit(maximumPixels: 16_777_216, maximumSide: 8192)
    static let maximumGIFFrames = 20_000

    /// Both limits are inclusive. The product cannot overflow.
    func allows(width: Int, height: Int) -> Bool {
        guard width > 0, height > 0, width <= maximumSide, height <= maximumSide else {
            return false
        }
        let (pixels, overflow) = width.multipliedReportingOverflow(by: height)
        return !overflow && pixels <= maximumPixels
    }
}

enum MediaResourceError: Error, LocalizedError, Equatable, Sendable {
    case undecodable
    case invalidDimensions
    case imageTooLarge(width: Int, height: Int)
    case gifTooLarge(width: Int, height: Int)
    case gifFrameCount(Int)
    case truncated

    var errorDescription: String? { localized(language: "en") }
}

enum MediaResourceCheck {
    private static let pngSignature: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]

    /// Header check shared by import, preview, desktop, transition and apply. A
    /// file that cannot be opened throws its file system error, so that it stays
    /// distinct from a decoding failure.
    static func inspect(_ url: URL) throws {
        let head = try header(url)
        let isGIF = head.starts(with: Array("GIF8".utf8))
        // PNG and GIF declare their size at a fixed position. Reading it directly
        // also names the size of files that ImageIO refuses to describe at all.
        if isGIF, head.count >= 10 {
            let width = Int(head[6]) | Int(head[7]) << 8
            let height = Int(head[8]) | Int(head[9]) << 8
            if width > 0, height > 0 { try require(width, height, gif: true) }
        } else if head.count >= 24, head.starts(with: pngSignature),
            Array(head[12..<16]) == Array("IHDR".utf8)
        {
            func word(_ at: Int) -> Int { head[at..<at + 4].reduce(0) { $0 << 8 | Int($1) } }
            try require(word(16), word(20), gif: false)
        }
        guard
            let source = CGImageSourceCreateWithURL(
                url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
            CGImageSourceGetType(source) != nil
        else { throw MediaResourceError.undecodable }
        if isGIF {
            // Counting walks the block structure only; no frame is described yet.
            let count = CGImageSourceGetCount(source)
            guard count > 0, count <= MediaResourceLimit.maximumGIFFrames else {
                throw MediaResourceError.gifFrameCount(count)
            }
        }
        // macOS also leaves out the size of files whose data it refuses, such as
        // large GIFs with implausibly little data.
        guard
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { throw MediaResourceError.undecodable }
        try require(width, height, gif: isGIF)
    }

    /// New imports additionally reject files that are recognizably incomplete.
    /// Existing library entries are never checked for this.
    static func inspectImport(_ url: URL) throws {
        do { try inspect(url) } catch let error as MediaResourceError {
            switch error {
            case .imageTooLarge, .gifTooLarge: throw error
            case .gifFrameCount(let count) where count > 0: throw error
            default:
                if try MediaFileIntegrity.isTruncated(url) { throw MediaResourceError.truncated }
                throw error
            }
        }
        if try MediaFileIntegrity.isTruncated(url) { throw MediaResourceError.truncated }
    }

    /// The reason why the header check refuses this file, if it does.
    static func rejection(_ url: URL) -> MediaResourceError? {
        do { try inspect(url) } catch { return error as? MediaResourceError }
        return nil
    }

    private static func require(_ width: Int, _ height: Int, gif: Bool) throws {
        guard width > 0, height > 0 else { throw MediaResourceError.invalidDimensions }
        guard (gif ? MediaResourceLimit.gifCanvas : .image).allows(width: width, height: height)
        else {
            throw gif
                ? MediaResourceError.gifTooLarge(width: width, height: height)
                : .imageTooLarge(width: width, height: height)
        }
    }

    private static func header(_ url: URL) throws -> [UInt8] {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        return [UInt8](try file.read(upToCount: 24) ?? Data())
    }
}
