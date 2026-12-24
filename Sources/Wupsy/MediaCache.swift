import AVFoundation
import AppKit
import CryptoKit
import ImageIO
import os

// Cache access stays available while a single generation job decodes or renders.
actor ImageLoader {
    static let shared = ImageLoader()
    struct CacheUsage: Sendable {
        let gridBytes: Int
        let detailBytes: Int
    }

    private struct Key: Hashable {
        let source: String
        let maxPixel: Int
        var sceneID: UUID?
    }

    private struct Cache {
        struct Entry {
            let image: NSImage
            let bytes: Int
            var access: UInt64
        }

        let budget: Int
        let limit: Int
        var entries: [Key: Entry] = [:]
        var bytes = 0
        private var clock: UInt64 = 0

        init(budget: Int, limit: Int) {
            self.budget = budget
            self.limit = limit
        }

        mutating func get(_ key: Key) -> NSImage? {
            guard let image = entries[key]?.image else { return nil }
            clock += 1
            entries[key]?.access = clock
            return image
        }

        mutating func insert(_ image: NSImage, for key: Key) {
            let pixels = image.representations.map { $0.pixelsWide * $0.pixelsHigh }.max() ?? 0
            let cost = max(pixels, Int(image.size.width * image.size.height)) * 4
            guard cost > 0, cost <= budget else { return }
            remove(key)
            while bytes + cost > budget || entries.count >= limit {
                guard let oldest = entries.min(by: { $0.value.access < $1.value.access }) else {
                    break
                }
                remove(oldest.key)
            }
            clock += 1
            entries[key] = Entry(image: image, bytes: cost, access: clock)
            bytes += cost
        }

        mutating func remove(_ key: Key) {
            if let entry = entries.removeValue(forKey: key) { bytes -= entry.bytes }
        }

        mutating func invalidate(_ id: UUID) {
            for key in entries.keys.filter({ $0.sceneID == id }) { remove(key) }
        }

        mutating func clear() {
            entries.removeAll()
            bytes = 0
        }
    }

    private var grid: Cache
    private var detail: Cache
    private var cacheGeneration = UUID()
    private var busy = false
    private var waiting: [(id: UUID, continuation: CheckedContinuation<Bool, Never>)] = []
    private let beforeThumbnailWork: @Sendable (Wallpaper) async -> Void

    init(
        gridBudget: Int = 24 * 1024 * 1024, detailBudget: Int = 8 * 1024 * 1024,
        beforeThumbnailWork: @escaping @Sendable (Wallpaper) async -> Void = { _ in }
    ) {
        grid = Cache(budget: gridBudget, limit: 64)
        detail = Cache(budget: detailBudget, limit: 8)
        self.beforeThumbnailWork = beforeThumbnailWork
    }

    func cacheUsage() -> CacheUsage { CacheUsage(gridBytes: grid.bytes, detailBytes: detail.bytes) }

    private func acquire() async -> Bool {
        guard !Task.isCancelled else { return false }
        if !busy {
            busy = true
            return true
        }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { waiting.append((id, $0)) }
        } onCancel: {
            Task { await self.cancelWaiter(id) }
        }
    }

    private func cancelWaiter(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: index).continuation.resume(returning: false)
    }

    private func release() {
        if waiting.isEmpty {
            busy = false
        } else {
            waiting.removeFirst().continuation.resume(returning: true)
        }
    }

    func clear() {
        cacheGeneration = UUID()
        grid.clear()
        detail.clear()
    }

    private func cached(_ key: Key) -> NSImage? {
        if key.maxPixel <= 480 { return grid.get(key) }
        return detail.get(key)
    }

    private func store(_ image: NSImage, key: Key, generation: UUID) {
        guard generation == cacheGeneration else { return }
        if key.maxPixel <= 480 {
            grid.insert(image, for: key)
        } else {
            detail.insert(image, for: key)
        }
    }

    private func sceneKey(_ item: Wallpaper, manifest: WSSContentFingerprint, maxPixel: Int) -> Key
    {
        Key(
            source: item.path + "|" + manifest.sha256.map { String(format: "%02x", $0) }.joined(),
            maxPixel: maxPixel, sceneID: item.id)
    }

    private func source(_ item: Wallpaper, maxPixel: Int) throws -> (Key, URL) {
        if item.kind == .scene, item.managed != nil {
            do {
                let handle = try WSSExistingProjectResolver.resolve(item)
                let bytes = try WSSNativeAssets(root: handle.root).read(
                    "scene.wss.json", limit: WSSSceneDocumentV1.byteLimit)
                return (
                    sceneKey(item, manifest: WSSContentFingerprint(bytes), maxPixel: maxPixel),
                    item.url
                )
            } catch WSSEditorOpenError.missingProject {
                // A missing native project can still use its original preview.
            }
        }
        let url =
            item.kind == .scene || (item.kind == .web && !item.isGIF)
            ? URL(fileURLWithPath: item.root).appendingPathComponent("preview.jpg") : item.url
        let values = try? url.resourceValues(
            forKeys: [.contentModificationDateKey, .attributeModificationDateKey, .fileSizeKey])
        let date = values?.contentModificationDate?.timeIntervalSince1970 ?? 0
        let attributes = values?.attributeModificationDate?.timeIntervalSince1970 ?? 0
        let key = Key(
            source: "\(item.kind)|\(url.path)|\(date)|\(attributes)|\(values?.fileSize ?? -1)",
            maxPixel: maxPixel
        )
        return (key, url)
    }

    @discardableResult
    func committedWSS(_ item: Wallpaper, basis: WSSProjectDiskBasis, resources: WSSStaticResources)
        async -> Bool
    {
        guard await acquire() else { return false }
        defer { release() }
        grid.invalidate(item.id)
        detail.invalidate(item.id)
        let generation = cacheGeneration
        var success = true
        // Only the exact successfully committed candidate is used, never editor Working N+1.
        for size in [480, 1280] {
            guard !Task.isCancelled else { return false }
            let key = sceneKey(item, manifest: basis.manifest, maxPixel: size)
            if let image = try? await Self.render(resources, maxPixel: size) {
                if (try? source(item, maxPixel: size).0) == key {
                    store(image, key: key, generation: generation)
                }
            } else {
                success = false
            }
        }
        return success
    }

    private nonisolated static func render(_ resources: WSSStaticResources, maxPixel: Int)
        async throws -> NSImage
    {
        let task = Task.detached(priority: .utility) {
            try Task.checkCancellation()
            return try WSSLibraryThumbnail.render(resources, maxPixel: maxPixel)
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    func image(_ url: URL, maxPixel: Int) -> NSImage? {
        Self.decodeImage(url, maxPixel: maxPixel)
    }
    /// A request cancelled while it waited its turn decodes nothing.
    func desktopImage(_ url: URL, maxPixel: Int) -> NSImage? {
        Task.isCancelled ? nil : Self.decodeImage(url, maxPixel: maxPixel)
    }
    /// Whether decoding the same file with `limit` would give this picture again.
    /// A picture below the limit it was decoded with already has the source size.
    nonisolated static func isSufficient(_ image: NSImage, decodedAt: Int, for limit: Int) -> Bool {
        if limit == decodedAt { return true }
        let side = image.representations.map { max($0.pixelsWide, $0.pixelsHigh) }.max() ?? 0
        return side > 0 && side < decodedAt && limit >= side
    }

    private nonisolated static func decodeImage(_ url: URL, maxPixel: Int) -> NSImage? {
        // Preview, desktop and transition pictures all pass the header check first.
        guard MediaResourceCheck.rejection(url) == nil,
            let source = CGImageSourceCreateWithURL(
                url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
            let cg = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                    kCGImageSourceShouldCacheImmediately: true,
                ] as CFDictionary)
        else { return nil }
        return NSImage(cgImage: cg, size: .zero)
    }
    func thumbnail(_ item: Wallpaper, maxPixel: Int = 480) async -> NSImage? {
        guard !Task.isCancelled, let (initial, initialURL) = try? source(item, maxPixel: maxPixel)
        else {
            return nil
        }
        // A web page without its own optional picture is the normal case, not a failed decode.
        if item.kind == .web, !item.isGIF,
            !FileManager.default.fileExists(atPath: initialURL.path)
        {
            return nil
        }
        if let image = cached(initial) {
            return image
        }
        guard await acquire() else { return nil }
        defer { release() }
        // The source or cache can have changed while this request was waiting.
        guard !Task.isCancelled, let (key, url) = try? source(item, maxPixel: maxPixel) else {
            return nil
        }
        if let image = cached(key) {
            return image
        }

        let generation = cacheGeneration
        await beforeThumbnailWork(item)
        guard !Task.isCancelled else { return nil }
        let result: NSImage?
        var finishedKey = key
        if key.sceneID != nil {
            // Existing invalid native WSS remains authoritative.
            guard let project = try? await WSSEditorProjectLoader().load(item), !Task.isCancelled
            else {
                return nil
            }
            finishedKey = sceneKey(item, manifest: project.diskBasis.manifest, maxPixel: maxPixel)
            result = try? await Self.render(project.resources, maxPixel: maxPixel)
        } else if item.kind == .video {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
            if let frame = try? await generator.image(at: .zero) {
                result = NSImage(cgImage: frame.image, size: .zero)
            } else {
                result = nil
            }
        } else {
            let task = Task.detached(priority: .utility) {
                Task.isCancelled ? nil : Self.decodeImage(url, maxPixel: maxPixel)
            }
            result = await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                task.cancel()
            }
        }
        guard let result, (try? source(item, maxPixel: maxPixel).0) == finishedKey else {
            return nil
        }
        store(result, key: finishedKey, generation: generation)
        return Task.isCancelled ? nil : result
    }
}

/// How the temporary folder of one export was removed.
struct VideoWorkCleanup: Sendable {
    var attempts = 1
    var removed = true
    /// Error numbers of the last failed attempt, without paths.
    var failure: String?
    var duration: Duration = .zero
}

@MainActor final class VideoOptimizer {
    static let budget: Int64 = 1024 * 1024 * 1024
    /// Pauses before the further attempts after a failed removal. Right after a
    /// cancelled export macOS can refuse the removal for a moment.
    static let cleanupDelays: [Duration] = [
        .milliseconds(10), .milliseconds(50), .milliseconds(100), .milliseconds(250),
        .milliseconds(500),
    ]
    private static let log = Logger(
        subsystem: ProductIdentity.bundleIdentifier, category: "video-cache")
    /// Copies already published whose job is still removing its temporary folder.
    /// No caller holds them yet, so every trim has to keep them.
    private static var unclaimed: [URL] = []
    let directory: URL
    private var session: AVAssetExportSession?
    private let removeFile: (URL) throws -> Void
    private let moveFile: (URL, URL) throws -> Void
    private let removeWork: @Sendable (URL) throws -> Void
    private let onCleanup: ((VideoWorkCleanup) -> Void)?
    private let runExport: @MainActor (AVAssetExportSession) async -> Void
    init(
        directory: URL? = nil,
        removeFile: @escaping (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) },
        moveFile: @escaping (URL, URL) throws -> Void = {
            try FileManager.default.moveItem(at: $0, to: $1)
        },
        removeWork: @escaping @Sendable (URL) throws -> Void = {
            try FileManager.default.removeItem(at: $0)
        },
        onCleanup: ((VideoWorkCleanup) -> Void)? = nil,
        runExport: @escaping @MainActor (AVAssetExportSession) async -> Void = {
            await $0.export()
        }
    ) {
        self.directory =
            directory
            ?? ProductPaths.current.videoCache
        self.removeFile = removeFile
        self.moveFile = moveFile
        self.removeWork = removeWork
        self.onCleanup = onCleanup
        self.runExport = runExport
    }
    func cancel() { session?.cancelExport() }
    func preparedURL(
        for item: Wallpaper, profile: QualityProfile,
        protectedURLs: () -> [URL] = { [] },
        beforeExport: (() async -> Void)? = nil
    ) async throws -> URL {
        guard item.kind == .video, profile != .original else { return item.url }
        try Task.checkCancellation()
        let asset = AVURLAsset(url: item.url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw ImportFailure.message("No video track was found.")
        }
        let natural = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let rect = CGRect(origin: .zero, size: natural).applying(transform)
        let source = CGSize(width: abs(rect.width), height: abs(rect.height))
        let rate = try await track.load(.nominalFrameRate)
        guard
            max(source.width, source.height) > CGFloat(profile.maxDimension)
                || rate > Float(profile.fps) + 0.1
        else { return item.url }
        let attributes = try item.url.resourceValues(forKeys: [
            .fileSizeKey, .contentModificationDateKey,
        ])
        let identity =
            "v2|\(item.path)|\(attributes.fileSize ?? 0)|\(attributes.contentModificationDate?.timeIntervalSince1970 ?? 0)|\(profile.rawValue)"
        let hash = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }
            .joined()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Recover abandoned temporary exports after a previous process crash.
        for file
            in (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        where file.lastPathComponent.hasSuffix(".partial.mp4")
            || file.pathExtension == "exporting"
        {
            if let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate, Date().timeIntervalSince(modified) > 86400
            {
                try? FileManager.default.removeItem(at: file)
            }
        }
        let output = directory.appendingPathComponent(hash + ".mp4")
        if FileManager.default.fileExists(atPath: output.path) {
            try? FileManager.default.setAttributes(
                [.modificationDate: Date()], ofItemAtPath: output.path)
            return output
        }
        // Only a preparation that really exports may displace another one.
        await beforeExport?()
        try Task.checkCancellation()
        // A cancelled export can still create its file afterwards. Without its own
        // folder, which is removed here, that file cannot appear in the cache.
        let work = directory.appendingPathComponent(
            UUID().uuidString + ".exporting", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: false)
        do {
            try await export(
                asset, track: track, source: source, transform: transform, rect: rect, rate: rate,
                profile: profile, into: work.appendingPathComponent("copy.partial.mp4"),
                publishingAs: output, protectedURLs: protectedURLs)
        } catch {
            session = nil
            await discard(work, published: nil)
            throw error
        }
        session = nil
        await discard(work, published: output)
        return output
    }
    private func export(
        _ asset: AVURLAsset, track: AVAssetTrack, source: CGSize, transform: CGAffineTransform,
        rect: CGRect, rate: Float, profile: QualityProfile, into temporary: URL,
        publishingAs output: URL, protectedURLs: () -> [URL]
    ) async throws {
        guard
            let export = AVAssetExportSession(
                asset: asset, presetName: AVAssetExportPresetHEVCHighestQuality)
        else {
            throw ImportFailure.message(
                "Could not prepare an efficient copy. Try Original quality.")
        }
        let target = profile.targetSize(source)
        let composition = AVMutableVideoComposition()
        composition.renderSize = target
        composition.frameDuration = CMTime(
            value: 1, timescale: min(profile.fps, max(1, Int32(rate.rounded(.up)))))
        let instruction = AVMutableVideoCompositionInstruction()
        let duration = try await asset.load(.duration)
        instruction.timeRange = CMTimeRange(start: .zero, duration: duration)
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        let adjusted = transform.concatenating(
            CGAffineTransform(translationX: -rect.minX, y: -rect.minY)
        ).concatenating(
            CGAffineTransform(scaleX: target.width / source.width, y: target.height / source.height)
        )
        layer.setTransform(adjusted, at: .zero)
        instruction.layerInstructions = [layer]
        composition.instructions = [instruction]
        export.videoComposition = composition
        export.outputURL = temporary
        export.outputFileType = .mp4
        export.shouldOptimizeForNetworkUse = false
        try Task.checkCancellation()
        session = export
        await withTaskCancellationHandler(
            operation: { await runExport(export) },
            onCancel: { [weak self] in Task { @MainActor in self?.cancel() } })
        try Task.checkCancellation()
        guard export.status == .completed else {
            throw export.error
                ?? ImportFailure.message("Could not optimize this video. Try Original quality.")
        }
        let size = Int64((try temporary.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0)
        guard size <= Self.budget else {
            throw ImportFailure.message(
                "The efficient copy exceeds the 1 GB cache budget. Choose a shorter video or Original quality."
            )
        }
        try trim(to: Self.budget - size, excluding: protectedURLs())
        do {
            try moveFile(temporary, output)
        } catch {
            // Another export of the same key may have published first. Only that
            // case, and only with a complete copy, counts as a cache hit.
            let value = error as NSError
            guard value.domain == NSCocoaErrorDomain, value.code == NSFileWriteFileExistsError
            else { throw error }
            let usable = await Self.isCompleteCopy(output, size: target, duration: duration)
            try Task.checkCancellation()
            guard usable else { throw error }
        }
    }
    /// A regular file within the budget whose video track has the expected size and
    /// the length of its source. A cut file has no readable track.
    static func isCompleteCopy(_ url: URL, size: CGSize, duration: CMTime) async -> Bool {
        guard
            let values = try? URL(fileURLWithPath: url.path).resourceValues(forKeys: [
                .isRegularFileKey, .fileSizeKey,
            ]), values.isRegularFile == true, let bytes = values.fileSize, bytes > 0,
            Int64(bytes) <= budget
        else { return false }
        let asset = AVURLAsset(url: url)
        guard let (playable, length) = try? await asset.load(.isPlayable, .duration), playable,
            let track = try? await asset.loadTracks(withMediaType: .video).first,
            let natural = try? await track.load(.naturalSize)
        else { return false }
        return abs(natural.width - size.width) <= 2 && abs(natural.height - size.height) <= 2
            && abs(length.seconds - duration.seconds) <= 0.25
    }
    /// Removes the folder of this job only, and returns after the last attempt. The
    /// further attempts run off the main thread and also for a cancelled job.
    private func discard(_ work: URL, published: URL?) async {
        let began = ContinuousClock.now
        let remove = removeWork
        var result = VideoWorkCleanup()
        do {
            try remove(work)
        } catch {
            if let published { Self.unclaimed.append(published) }
            defer {
                if let published, let index = Self.unclaimed.firstIndex(of: published) {
                    Self.unclaimed.remove(at: index)
                }
            }
            let first = Self.errorNumbers(error)
            let delays = Self.cleanupDelays
            // A detached task does not inherit the cancellation of this one.
            result = await Task.detached(priority: .userInitiated) {
                var result = VideoWorkCleanup(removed: false, failure: first)
                for delay in delays {
                    guard FileManager.default.fileExists(atPath: work.path) else {
                        result.removed = true
                        break
                    }
                    try? await Task.sleep(for: delay)
                    result.attempts += 1
                    do {
                        try remove(work)
                        result.removed = true
                        break
                    } catch { result.failure = Self.errorNumbers(error) }
                }
                if !result.removed, !FileManager.default.fileExists(atPath: work.path) {
                    result.removed = true
                }
                return result
            }.value
        }
        result.duration = ContinuousClock.now - began
        if !result.removed {
            Self.log.error(
                "temporary export folder not removed after \(result.attempts, privacy: .public) attempts: \(result.failure ?? "unknown", privacy: .public)"
            )
        } else if result.attempts > 1 {
            Self.log.notice(
                "temporary export folder removed after \(result.attempts, privacy: .public) attempts: \(result.failure ?? "unknown", privacy: .public)"
            )
        }
        onCleanup?(result)
    }
    nonisolated private static func errorNumbers(_ error: Error) -> String {
        let value = error as NSError
        var text = "domain=\(value.domain) code=\(value.code)"
        if let underlying = value.userInfo[NSUnderlyingErrorKey] as? NSError {
            text += " underlying=\(underlying.domain):\(underlying.code)"
        }
        return text
    }
    func trim(to budget: Int64, excluding usedURLs: [URL] = []) throws {
        let cache = directory.standardizedFileURL.resolvingSymlinksInPath().path
        // Only direct members of this cache can be protected. Canonical URLs also
        // match percent-encoded paths and macOS /var -> /private/var aliases. Compared as
        // paths: a URL formed before its folder existed lacks the final slash.
        let protected = Set(
            (usedURLs + Self.unclaimed).filter { $0.isFileURL }.map {
                $0.standardizedFileURL.resolvingSymlinksInPath()
            }.filter { $0.deletingLastPathComponent().path == cache }.map(\.path))
        let files =
            (try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? []
        let entries = files.filter {
            $0.pathExtension == "mp4" && !$0.lastPathComponent.contains(".partial.")
        }.map { url in
            (url, try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]))
        }.sorted {
            ($0.1?.contentModificationDate ?? .distantPast)
                < ($1.1?.contentModificationDate ?? .distantPast)
        }
        var total = entries.reduce(Int64(0)) { $0 + Int64($1.1?.fileSize ?? 0) }
        for (url, value) in entries where total > budget {
            guard !protected.contains(url.standardizedFileURL.resolvingSymlinksInPath().path)
            else {
                continue
            }
            try removeFile(url)
            total -= Int64(value?.fileSize ?? 0)
        }
    }
}
