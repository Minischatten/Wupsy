import CoreGraphics
import Foundation
import ImageIO
import os

/// The decode limit and display colour space one frame is prepared for.
struct GIFFrameFormat: @unchecked Sendable {
    var maxPixel: Int
    /// Without a colour space the decoded picture is handed over unchanged.
    var colorSpace: CGColorSpace?

    func hasColorSpace(of other: GIFFrameFormat) -> Bool {
        switch (colorSpace, other.colorSpace) {
        case (nil, nil): return true
        case (let a?, let b?):
            if CFEqual(a, b) { return true }
            guard let first = a.copyICCData(), let second = b.copyICCData() else { return false }
            return CFEqual(first, second)
        default: return false
        }
    }
}

/// Owns the ImageIO source of one player. Only its serial queue touches the
/// source. The player submits one job at a time, so nothing queues up behind a
/// slow decode. A running ImageIO call cannot be interrupted; `close` lets it
/// finish, drops its result and releases the source behind it without blocking
/// the caller.
final class GIFDecoder: @unchecked Sendable {
    /// Test hook, called on the decode queue before a frame is decoded.
    typealias DecodeProbe = @Sendable (Int) -> Void

    private let queue = DispatchQueue(
        label: "com.wirdschonsoftware.wupsy.gif", qos: .userInitiated,
        autoreleaseFrequency: .workItem)
    private let closed = OSAllocatedUnfairLock(initialState: false)
    private var source: CGImageSource?
    private let probe: DecodeProbe?

    init(probe: DecodeProbe? = nil) { self.probe = probe }

    private var isClosed: Bool { closed.withLock { $0 } }

    /// Checks the file, opens the source and reads the delay of every frame.
    func open(
        _ url: URL,
        completion: @escaping @MainActor @Sendable (Result<[Double], RuntimeDiagnostic>) -> Void
    ) {
        queue.async { [self] in
            guard !isClosed else { return }
            let result = Result { try read(url) }.mapError { RuntimeDiagnostic.capturing($0) }
            guard !isClosed else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { completion(result) } }
        }
    }

    private func read(_ url: URL) throws -> [Double] {
        // Canvas and frame count are checked before any frame is described.
        do { try MediaResourceCheck.inspect(url) } catch let error as MediaResourceError {
            throw error == .undecodable ? RuntimeDiagnostic.gifRead : .media(error)
        } catch { throw RuntimeDiagnostic.gifRead }
        guard
            let source = CGImageSourceCreateWithURL(
                url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { throw RuntimeDiagnostic.gifRead }
        let count = CGImageSourceGetCount(source)
        guard count > 0, count <= MediaResourceLimit.maximumGIFFrames else {
            throw RuntimeDiagnostic.gifFrames
        }
        var delays: [Double] = []
        delays.reserveCapacity(count)
        for index in 0..<count {
            if index % 256 == 0, isClosed { break }
            autoreleasepool {
                let properties =
                    CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
                let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
                delays.append(
                    (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
                        ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1)
            }
        }
        self.source = source
        return delays
    }

    /// Decodes one composed frame, scaled to the limit and converted into the
    /// display colour space. Nil means the frame could not be decoded.
    func decode(
        _ index: Int, format: GIFFrameFormat,
        completion: @escaping @MainActor @Sendable (CGImage?) -> Void
    ) {
        queue.async { [self] in
            guard !isClosed, let source else { return }
            probe?(index)
            guard !isClosed else { return }
            let image = autoreleasepool { Self.frame(source, index: index, format: format) }
            guard !isClosed else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { completion(image) } }
        }
    }

    /// Returns once the running job has ended and the source is released.
    @discardableResult func close() -> Task<Void, Never> {
        closed.withLock { $0 = true }
        let released = DispatchGroup()
        released.enter()
        queue.async { [self] in
            source = nil
            released.leave()
        }
        return Task {
            await withCheckedContinuation { continuation in
                released.notify(queue: .global(qos: .userInitiated)) { continuation.resume() }
            }
        }
    }

    static func frame(_ source: CGImageSource, index: Int, format: GIFFrameFormat) -> CGImage? {
        guard
            let decoded = CGImageSourceCreateThumbnailAtIndex(
                source, index,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: format.maxPixel,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceShouldCache: false,
                ] as CFDictionary)
        else { return nil }
        guard let space = format.colorSpace else { return decoded }
        return converted(decoded, to: space) ?? decoded
    }

    /// The same pixels at the same size in the display colour space, tagged with
    /// it, so that showing the picture needs no further colour matching.
    static func converted(_ image: CGImage, to space: CGColorSpace) -> CGImage? {
        guard space.model == .rgb,
            let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                    | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }
}
