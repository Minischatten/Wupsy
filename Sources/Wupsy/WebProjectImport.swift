import Darwin
import Foundation

/// Protection of new web project folder imports. Only metadata is read. Stored
/// library entries and backup restore are not subject to these checks.
enum WebImportLimits {
    static let maximumEntries = 50_000
    static let maximumDepth = 29
    static let confirmationFiles = 2_000
    static let confirmationBytes: Int64 = 1 << 30
    static let reserveBytes: Int64 = 1 << 30
    /// Assumed metadata need of one cloned entry; a clone is not entirely free.
    static let cloneBytesPerEntry: Int64 = 4096
    /// A library backup stores a project below this prefix; its path rules apply
    /// to the whole of it.
    static let backupPrefix = "payloads/00000000-0000-0000-0000-000000000000/source/"
}

enum WebImportError: Error, LocalizedError, Equatable, Sendable {
    case entryLimit
    case depthLimit(String)
    case incompatiblePath(String)
    case nameCollision(String)
    case finderAlias(String)
    case insufficientSpace(required: Int64, available: Int64)
    case sourceChanged
    case cancelled(String)

    var errorDescription: String? { localized(language: "en") }
}

struct WebProjectMetrics: Equatable, Sendable {
    var files = 0
    var directories = 0
    var bytes: Int64 = 0
    /// Bytes that cannot be cloned onto the library volume and need real space.
    var copiedBytes: Int64 = 0
    var entries: Int { files + directories }
    var needsConfirmation: Bool {
        files >= WebImportLimits.confirmationFiles || bytes >= WebImportLimits.confirmationBytes
    }
    var requiredSpace: Int64 {
        let clones = copiedBytes == bytes && bytes > 0 ? 0 : Int64(entries)
        return Self.sum(
            Self.sum(WebImportLimits.reserveBytes, copiedBytes),
            clones * WebImportLimits.cloneBytesPerEntry)
    }

    /// Saturates instead of overflowing; negative sizes count as nothing.
    static func sum(_ a: Int64, _ b: Int64) -> Int64 {
        let (value, overflow) = a.addingReportingOverflow(max(0, b))
        return overflow ? .max : value
    }

    /// The copy must not be considerably larger than what was checked and, where
    /// needed, confirmed. Without a confirmation it must not need one.
    func verifyCopy(of approved: WebProjectMetrics) throws {
        guard approved.needsConfirmation else {
            if needsConfirmation { throw WebImportError.sourceChanged }
            return
        }
        let files = approved.files + max(100, approved.files / 10)
        let bytes = Self.sum(approved.bytes, max(100 << 20, approved.bytes / 10))
        guard self.files <= files, self.bytes <= bytes else { throw WebImportError.sourceChanged }
    }
}

/// Counts entries one by one and stops at the first violated rule.
struct WebProjectBudget {
    private(set) var metrics = WebProjectMetrics()
    private var keys: Set<String> = []

    mutating func add(_ components: [String], isDirectory: Bool, size: Int64, clonable: Bool)
        throws
    {
        guard metrics.entries < WebImportLimits.maximumEntries else {
            throw WebImportError.entryLimit
        }
        let path = components.joined(separator: "/").precomposedStringWithCanonicalMapping
        guard components.count <= WebImportLimits.maximumDepth else {
            throw WebImportError.depthLimit(path)
        }
        let key: String
        do { key = try LibraryBackupLimits.path(WebImportLimits.backupPrefix + path) } catch {
            throw WebImportError.incompatiblePath(path)
        }
        guard keys.insert(key).inserted else { throw WebImportError.nameCollision(path) }
        if isDirectory {
            metrics.directories += 1
        } else {
            metrics.files += 1
            metrics.bytes = WebProjectMetrics.sum(metrics.bytes, size)
            if !clonable {
                metrics.copiedBytes = WebProjectMetrics.sum(metrics.copiedBytes, size)
            }
        }
    }
}

/// Volume facts of the library destination, replaceable in tests.
struct WebImportVolume: Sendable {
    var device: @Sendable (URL) -> Int32?
    var supportsCloning: @Sendable (URL) -> Bool
    var availableBytes: @Sendable (URL) -> Int64?

    static let system = WebImportVolume(
        device: { url in
            var info = stat()
            return lstat(url.path, &info) == 0 ? info.st_dev : nil
        },
        supportsCloning: { url in
            (try? url.resourceValues(forKeys: [.volumeSupportsFileCloningKey]))?
                .volumeSupportsFileCloning == true
        },
        availableBytes: { url in
            let values = try? url.resourceValues(forKeys: [
                .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
            ])
            let important = values?.volumeAvailableCapacityForImportantUsage
            let plain = values?.volumeAvailableCapacity.map(Int64.init)
            // Some volumes report no value for important usage, or zero.
            return [important, plain].compactMap { $0 }.max()
        })

    private static func existing(_ url: URL) -> URL {
        var url = url
        while url.path != "/", !FileManager.default.fileExists(atPath: url.path) {
            url.deleteLastPathComponent()
        }
        return url
    }

    /// Metadata walk below a project folder. Links, special files and Finder
    /// aliases are refused; nothing is followed and no file content is read.
    func measure(_ root: URL, destination: URL) throws -> WebProjectMetrics {
        let destination = Self.existing(destination)
        let target = supportsCloning(destination) ? device(destination) : nil
        var failure: Error?
        guard
            let entries = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: [.isAliasFileKey], options: [],
                errorHandler: { _, error in
                    failure = error
                    return false
                })
        else { throw WallpaperImportDiagnostic(.storage, detail: "Unreadable project folder") }
        var budget = WebProjectBudget()
        var components: [String] = []
        for case let url as URL in entries {
            try Task.checkCancellation()
            components.removeLast(components.count - min(components.count, entries.level - 1))
            components.append(url.lastPathComponent)
            let path = components.joined(separator: "/")
            var info = stat()
            guard lstat(url.path, &info) == 0 else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
            let type = info.st_mode & mode_t(S_IFMT)
            guard type != mode_t(S_IFLNK) else {
                throw WallpaperImportDiagnostic(
                    .unsafePath, disposition: .invalidOrUnsafe, file: path)
            }
            let isDirectory = type == mode_t(S_IFDIR)
            guard isDirectory || type == mode_t(S_IFREG) else {
                throw WallpaperImportDiagnostic(
                    .unsafePath, disposition: .invalidOrUnsafe, file: path, detail: "Special file")
            }
            try budget.add(
                components, isDirectory: isDirectory, size: Int64(info.st_size),
                clonable: info.st_dev == target)
            if !isDirectory,
                try url.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile == true
            {
                throw WebImportError.finderAlias(path)
            }
        }
        if let failure { throw failure }
        return budget.metrics
    }

    func requireSpace(for metrics: WebProjectMetrics, destination: URL) throws {
        // An unknown capacity does not block; a failing copy is still handled.
        guard let available = availableBytes(Self.existing(destination)) else { return }
        guard available >= metrics.requiredSpace else {
            throw WebImportError.insufficientSpace(
                required: metrics.requiredSpace, available: available)
        }
    }
}

struct WebImportConfirmation: Equatable, Sendable {
    let name: String
    let files: Int
    let bytes: Int64
}
