import AppKit
import Darwin
import ImageIO
import UniformTypeIdentifiers

// Descriptor-relative I/O is shared by session staging and exclusive publication.
enum WSSAssetIO {
    static func directory(_ url: URL, create: Bool = false) throws -> Int32 {
        var fd = Darwin.open("/", O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { throw WSSResourceExhaustion.or(WSSImageImportError.storage) }
        do {
            // macOS supplies these trusted system aliases for temporary URLs.
            let path = url.standardizedFileURL.path
            let canonical =
                (path == "/var" || path == "/tmp" || path.hasPrefix("/var/")
                    || path.hasPrefix("/tmp/")) ? "/private" + path : path
            for part in URL(fileURLWithPath: canonical).pathComponents where part != "/" {
                var next = openat(fd, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
                if next < 0, errno == ENOENT, create {
                    guard mkdirat(fd, part, 0o700) == 0 || errno == EEXIST else {
                        throw WSSImageImportError.storage
                    }
                    next = openat(fd, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
                }
                guard next >= 0 else { throw WSSResourceExhaustion.or(WSSImageImportError.storage) }
                Darwin.close(fd)
                fd = next
            }
            return fd
        } catch {
            Darwin.close(fd)
            throw error
        }
    }
    static func read(_ fd: Int32, limit: Int) throws -> Data {
        // A save that replaces the file changes the status time of the old and of the new one,
        // never their content. Then the same file is read again; any other change is an error.
        for _ in 0..<8 {
            if let bytes = try readUnchanged(fd, limit: limit) { return bytes }
        }
        throw WSSImageImportError.corrupt
    }
    /// `nil` if only the status time changed meanwhile.
    private static func readUnchanged(_ fd: Int32, limit: Int) throws -> Data? {
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
            info.st_size >= 0, info.st_size <= limit
        else { throw WSSImageImportError.fileSize }
        var bytes = Data(count: Int(info.st_size))
        try bytes.withUnsafeMutableBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let n = pread(
                    fd, buffer.baseAddress!.advanced(by: offset), buffer.count - offset,
                    off_t(offset))
                if n < 0, errno == EINTR { continue }
                guard n > 0 else { throw WSSImageImportError.corrupt }
                offset += n
            }
        }
        var after = stat()
        guard fstat(fd, &after) == 0, after.st_size == info.st_size,
            after.st_mtimespec.tv_sec == info.st_mtimespec.tv_sec,
            after.st_mtimespec.tv_nsec == info.st_mtimespec.tv_nsec
        else { throw WSSImageImportError.corrupt }
        let unchanged =
            after.st_ctimespec.tv_sec == info.st_ctimespec.tv_sec
            && after.st_ctimespec.tv_nsec == info.st_ctimespec.tv_nsec
        return unchanged ? bytes : nil
    }
    static func read(root: URL, path: String, limit: Int) throws -> Data {
        try WSSNativeAssets.validatePath(path)
        var fd = try directory(root)
        defer { Darwin.close(fd) }
        let parts = path.split(separator: "/").map(String.init)
        for part in parts.dropLast() {
            let next = openat(fd, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
            guard next >= 0 else { throw WSSResourceExhaustion.or(WSSImageImportError.storage) }
            Darwin.close(fd)
            fd = next
        }
        let file = openat(fd, parts.last!, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard file >= 0 else { throw WSSResourceExhaustion.or(WSSImageImportError.storage) }
        defer { Darwin.close(file) }
        return try read(file, limit: limit)
    }
    static func write(_ bytes: Data, to fd: Int32, checkpoint: WSSManifestWriter.Checkpoint? = nil)
        throws
    {
        try bytes.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let count = offset == 0 ? max(1, buffer.count / 2) : buffer.count - offset
                let n = Darwin.write(fd, buffer.baseAddress!.advanced(by: offset), count)
                if n < 0, errno == EINTR { continue }
                guard n > 0 else { throw WSSResourceExhaustion.or(WSSImageImportError.storage) }
                if offset == 0 { try checkpoint?(.assetPartialWrite) }
                offset += n
            }
        }
        try checkpoint?(.assetFlush)
        guard fsync(fd) == 0 else { throw WSSResourceExhaustion.or(WSSImageImportError.storage) }
        if fcntl(fd, F_FULLFSYNC) != 0, errno != ENOTSUP, errno != EINVAL {
            throw WSSImageImportError.storage
        }
    }
}

enum WSSImageImportError: LocalizedError {
    case unsupported, corrupt, dimensions, pixels, decodedBudget, fileSize, layerLimit,
        stagingBudget, incompatible, stale, storage, cleanup, truncated
    case clipboardUnsupported, clipboardCorrupt, clipboardSize
    var errorDescription: String? {
        switch self {
        case .clipboardUnsupported:
            return "The clipboard does not contain PNG, TIFF, JPEG or HEIC image data."
        case .clipboardCorrupt: return "The clipboard image could not be decoded as a single image."
        case .clipboardSize: return "The clipboard image exceeds the 128 MiB input limit."
        case .truncated:
            return "The JPEG file is incomplete. Choose a complete image file."
        case .unsupported:
            return "Choose one PNG, JPEG, HEIC or TIFF image with a matching file extension."
        case .corrupt:
            return
                "The image could not be decoded. Choose a valid single-image PNG, JPEG, HEIC or TIFF."
        case .dimensions: return "Images must be no larger than 8192 pixels on either axis."
        case .pixels: return "The image exceeds the 32-million-pixel limit."
        case .decodedBudget: return "The images exceed the 128 MiB decoded-image budget."
        case .fileSize:
            return "The image file exceeds the 128 MiB input limit or is not a regular file."
        case .layerLimit: return "The wallpaper already has 128 layers."
        case .stagingBudget:
            return
                "This editor session has reached its 512 MiB image staging budget. Close and reopen after saving to start a new session."
        case .incompatible:
            return
                "This image is incompatible with the layer or its existing effects and masks. The wallpaper has not changed."
        case .stale:
            return "The target layer changed while the image was being prepared. Please try again."
        case .cleanup:
            return
                "The image operation failed and its temporary file could not be removed. Your saved wallpaper is unchanged."
        case .storage:
            return
                "The image generation could not be staged or published safely. Your changes are still available to retry."
        }
    }
}

/// The system refused a file operation for lack of resources. Kept apart from
/// invalid or changed data, which no later attempt would accept.
struct WSSResourceExhaustion: LocalizedError, Equatable {
    let code: Int32
    static let codes: Set<Int32> = [EMFILE, ENFILE, ENOSPC, EDQUOT, ENOMEM]
    var errorDescription: String? {
        "The system lacks a resource for this file operation (errno \(code))."
    }
    /// Call directly after the failed system call, while `errno` is its result.
    static func or(_ fallback: Error) -> Error {
        let code = errno
        return codes.contains(code) ? Self(code: code) : fallback
    }
}

/// A private staging file no longer holds the bytes its generation was made from.
enum WSSStagingError: LocalizedError, Equatable {
    case missing, changed
    var errorDescription: String? {
        switch self {
        case .missing: return "A temporary editor file is missing."
        case .changed: return "A temporary editor file was changed or replaced."
        }
    }
}

// Immutable bytes/description. A generation owns a private staging file and opens it
// only while writing, reading or removing it: sessions keep far more generations
// than a process may hold descriptors. Every read checks that directory and file are
// still the ones created here and that the bytes read match the fingerprint.
// Snapshots and undo retain the generation independently of the live document.
enum WSSEditorAssetKind: String, CaseIterable, Sendable {
    case png, jpeg, vectorField, flowRegion
    /// PNG and JPEG are the two kinds of image resources a layer can show.
    var isImage: Bool { self == .png || self == .jpeg }
    var fileExtension: String {
        switch self {
        case .png: return "png"
        case .jpeg: return "jpg"
        case .vectorField: return "wssvf"
        case .flowRegion: return "wssregion"
        }
    }
}

final class WSSEditorAssetGeneration: @unchecked Sendable {
    let kind: WSSEditorAssetKind
    let path: String
    /// A file the wallpaper already had, kept under its own name. See `WSSRetainedResources`.
    let isOriginal: Bool
    private let stagingName: String
    let fingerprint: WSSContentFingerprint
    let width: Int
    let height: Int
    private struct FileIdentity {
        let device: dev_t
        let inode: ino_t
        init(_ info: stat) {
            device = info.st_dev
            inode = info.st_ino
        }
        func matches(_ info: stat, type: mode_t) -> Bool {
            info.st_dev == device && info.st_ino == inode && info.st_uid == geteuid()
                && info.st_mode & mode_t(S_IFMT) == type
        }
    }
    private let root: URL
    private let directoryIdentity: FileIdentity
    private let fileIdentity: FileIdentity
    /// The private staging file. Only diagnostics and tests address it by path.
    var stagingURL: URL { root.appendingPathComponent(stagingName) }
    private static func stagingName(_ kind: WSSEditorAssetKind) -> String {
        "asset." + kind.fileExtension
    }
    /// Everything a staging directory can contain.
    static let stagingNames = Set(WSSEditorAssetKind.allCases.map(stagingName))
    static func newPath(extension suffix: String) -> String {
        "assets/editor-" + UUID().uuidString.lowercased() + "." + suffix
    }
    private let lock = NSLock()
    private var publications: [String: UInt64] = [:]
    convenience init(bytes: Data, width: Int, height: Int) throws {
        try self.init(bytes: bytes, width: width, height: height, kind: .png)
    }
    /// A cleaned JPEG file kept as it is; see `WSSJPEGNativeImport`.
    convenience init(jpeg bytes: Data, width: Int, height: Int) throws {
        try self.init(bytes: bytes, width: width, height: height, kind: .jpeg)
    }
    static func vectorField(
        _ field: WSSVectorFieldAsset, remainingBudget: Int,
        checkpoint: WSSManifestWriter.Checkpoint? = nil
    ) throws
        -> WSSEditorAssetGeneration
    {
        let count =
            WSSVectorFieldAsset.fileHeaderBytes + field.vectors.count
            + (field.coverage?.count ?? 0)
        guard count <= remainingBudget else { throw WSSVectorFieldEditError.budget }
        let bytes = try field.encodedNative()
        return try Self(
            bytes: bytes, width: field.width, height: field.height, kind: .vectorField,
            checkpoint: checkpoint)
    }
    static func flowRegion(
        _ region: WSSFlowRegion, remainingBudget: Int,
        checkpoint: WSSManifestWriter.Checkpoint? = nil
    ) throws
        -> WSSEditorAssetGeneration
    {
        guard region.pixels.count + 20 <= remainingBudget else {
            throw WSSVectorFieldEditError.budget
        }
        return try Self(
            bytes: region.encoded(), width: region.width, height: region.height, kind: .flowRegion,
            checkpoint: checkpoint)
    }
    private convenience init(
        bytes: Data, width: Int, height: Int, kind: WSSEditorAssetKind,
        checkpoint: WSSManifestWriter.Checkpoint? = nil
    ) throws {
        try self.init(
            fingerprint: WSSContentFingerprint(bytes), width: width, height: height, kind: kind
        ) { try Self.stage(bytes, name: $0, in: $1, checkpoint: checkpoint) }
    }
    /// A resource of a restored draft. `place` creates the named file in the given folder
    /// with exactly this content, so that a large file never passes through memory.
    convenience init(
        restoring content: EditorDraftFingerprint, as generation: EditorDraftGeneration,
        originalPath: String? = nil,
        place: (String, Int32) throws -> Void
    ) throws {
        try self.init(
            fingerprint: WSSContentFingerprint(content), width: generation.width,
            height: generation.height, kind: generation.kind, originalPath: originalPath
        ) { name, root in
            let directory = try WSSAssetIO.directory(root)
            defer { Darwin.close(directory) }
            try place(name, directory)
            var folder = stat()
            var info = stat()
            guard fchmodat(directory, name, mode_t(0o400), AT_SYMLINK_NOFOLLOW) == 0,
                fstatat(directory, name, &info, AT_SYMLINK_NOFOLLOW) == 0,
                fstat(directory, &folder) == 0
            else {
                unlinkat(directory, name, 0)
                throw WSSImageImportError.storage
            }
            return (FileIdentity(folder), FileIdentity(info))
        }
    }
    private init(
        fingerprint: WSSContentFingerprint, width: Int, height: Int, kind: WSSEditorAssetKind,
        originalPath: String? = nil,
        stage: (String, URL) throws -> (FileIdentity, FileIdentity)
    ) throws {
        self.kind = kind
        path = originalPath ?? Self.newPath(extension: kind.fileExtension)
        isOriginal = originalPath != nil
        stagingName = Self.stagingName(kind)
        self.width = width
        self.height = height
        self.fingerprint = fingerprint
        let root = try EditorWorkArea.shared.makeGenerationFolder()
        self.root = root
        do {
            (directoryIdentity, fileIdentity) = try stage(stagingName, root)
        } catch {
            rmdir(root.path)
            throw error
        }
    }
    /// Creates the staging file and closes every descriptor again. A failure leaves
    /// the directory empty.
    private static func stage(
        _ bytes: Data, name: String, in root: URL, checkpoint: WSSManifestWriter.Checkpoint?
    ) throws -> (FileIdentity, FileIdentity) {
        let directory = try WSSAssetIO.directory(root)
        defer { Darwin.close(directory) }
        let file = openat(directory, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
        guard file >= 0 else { throw WSSResourceExhaustion.or(WSSImageImportError.storage) }
        var open = true
        do {
            try WSSAssetIO.write(bytes, to: file, checkpoint: checkpoint)
            var folder = stat()
            var info = stat()
            guard fchmod(file, mode_t(0o400)) == 0, fstat(file, &info) == 0,
                fstat(directory, &folder) == 0
            else { throw WSSImageImportError.storage }
            open = false
            guard Darwin.close(file) == 0 else {
                throw WSSResourceExhaustion.or(WSSImageImportError.storage)
            }
            return (FileIdentity(folder), FileIdentity(info))
        } catch {
            if open { Darwin.close(file) }
            unlinkat(directory, name, 0)
            throw error
        }
    }
    /// The staging directory, if it is still the one created for this generation.
    private func openDirectory() throws -> Int32 {
        let directory: Int32
        do { directory = try WSSAssetIO.directory(root) } catch let error as WSSResourceExhaustion {
            throw error
        } catch {
            var info = stat()
            throw lstat(root.path, &info) != 0 && errno == ENOENT
                ? WSSStagingError.missing : WSSStagingError.changed
        }
        var info = stat()
        guard fstat(directory, &info) == 0,
            directoryIdentity.matches(info, type: mode_t(S_IFDIR))
        else {
            Darwin.close(directory)
            throw WSSStagingError.changed
        }
        return directory
    }
    deinit {
        // A directory that was replaced is not ours to clean up.
        guard let directory = try? openDirectory() else { return }
        unlinkat(directory, stagingName, 0)
        Darwin.close(directory)
        rmdir(root.path)
    }
    /// The staging file itself. Its identity is checked, its content only by `read`.
    func openChecked() throws -> Int32 {
        let directory = try openDirectory()
        defer { Darwin.close(directory) }
        let file = openat(directory, stagingName, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard file >= 0 else {
            throw WSSResourceExhaustion.or(
                errno == ENOENT ? WSSStagingError.missing : WSSStagingError.changed)
        }
        var info = stat()
        guard fstat(file, &info) == 0, fileIdentity.matches(info, type: mode_t(S_IFREG)) else {
            Darwin.close(file)
            throw WSSStagingError.changed
        }
        return file
    }
    func read() throws -> Data {
        let file = try openChecked()
        defer { Darwin.close(file) }
        // The returned bytes are the checked bytes; the path is not opened again.
        let bytes: Data
        do { bytes = try WSSAssetIO.read(file, limit: fingerprint.byteCount) } catch {
            throw WSSStagingError.changed
        }
        guard WSSContentFingerprint(bytes) == fingerprint else { throw WSSStagingError.changed }
        return bytes
    }
    func published(_ identity: WSSProjectDiskBasis.Identity) -> UInt64? {
        lock.lock()
        defer { lock.unlock() }
        return publications["\(identity.root)|\(identity.device)|\(identity.inode)"]
    }
    func recordPublication(_ identity: WSSProjectDiskBasis.Identity, inode: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        publications["\(identity.root)|\(identity.device)|\(identity.inode)"] = inode
    }
    var definition: WSSNativeImageDefinition {
        precondition(kind.isImage)
        return .init(
            asset: path, encoding: "image", width: width, height: height,
            uvScale: [1, 1], filter: "linear", edge: "clamp", mipmapped: true)
    }
}

// Source compatibility for existing image/mask callers; the carrier has a closed asset kind.
typealias WSSImageGeneration = WSSEditorAssetGeneration

actor WSSImageImporter {
    static let inputLimit = 128 * 1024 * 1024
    static let stagingLimit = 512 * 1024 * 1024
    static func validateDimensions(_ width: Int, _ height: Int) throws {
        guard (1...8192).contains(width), (1...8192).contains(height) else {
            throw WSSImageImportError.dimensions
        }
        guard width <= (32 * 1024 * 1024) / height else { throw WSSImageImportError.pixels }
        guard width <= (128 * 1024 * 1024) / 4 / height else {
            throw WSSImageImportError.decodedBudget
        }
    }
    func load(_ url: URL, remainingBudget: Int = stagingLimit) throws -> WSSImageGeneration {
        try Task.checkCancellation()
        let bytes = try WSSAssetIO.read(
            root: url.deletingLastPathComponent(), path: url.lastPathComponent,
            limit: Self.inputLimit)
        return try normalize(
            bytes, extension: url.pathExtension.lowercased(), remainingBudget: remainingBudget)
    }
    func normalize(_ bytes: Data, extension ext: String, remainingBudget: Int = stagingLimit) throws
        -> WSSImageGeneration
    {
        guard bytes.count <= Self.inputLimit else { throw WSSImageImportError.fileSize }
        guard ["png", "jpg", "jpeg", "heic", "tiff"].contains(ext) else {
            throw WSSImageImportError.unsupported
        }
        guard
            let source = CGImageSourceCreateWithData(
                bytes as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
            let type = CGImageSourceGetType(source) as String?
        else { throw WSSImageImportError.corrupt }
        guard
            (type == UTType.png.identifier && ext == "png")
                || (type == UTType.jpeg.identifier && ["jpg", "jpeg"].contains(ext))
                || (type == UTType.heic.identifier && ext == "heic")
                || (type == UTType.tiff.identifier && ext == "tiff")
        else { throw WSSImageImportError.unsupported }
        guard CGImageSourceGetCount(source) == 1,
            let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = props[kCGImagePropertyPixelWidth] as? Int,
            let height = props[kCGImagePropertyPixelHeight] as? Int
        else {
            if type == UTType.jpeg.identifier, (try? MediaFileIntegrity.isTruncated(bytes)) == true
            {
                throw WSSImageImportError.truncated
            }
            throw WSSImageImportError.corrupt
        }
        try Self.validateDimensions(width, height)
        if type == UTType.jpeg.identifier,
            let native = try WSSJPEGNativeImport.prepare(
                bytes, source: source, properties: props, width: width, height: height)
        {
            guard native.count <= remainingBudget else { throw WSSImageImportError.stagingBudget }
            try Task.checkCancellation()
            return try WSSImageGeneration(jpeg: native, width: width, height: height)
        }
        guard
            let decoded = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: max(width, height),
                    kCGImageSourceShouldCacheImmediately: true,
                ] as CFDictionary), CGImageSourceGetStatus(source) == .statusComplete,
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: decoded.width, height: decoded.height,
                bitsPerComponent: 8, bytesPerRow: decoded.width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                    | CGBitmapInfo.byteOrder32Big.rawValue)
        else { throw WSSImageImportError.corrupt }
        context.draw(decoded, in: CGRect(x: 0, y: 0, width: decoded.width, height: decoded.height))
        let output = NSMutableData()
        guard let image = context.makeImage(),
            let destination = CGImageDestinationCreateWithData(
                output, UTType.png.identifier as CFString, 1, nil)
        else { throw WSSImageImportError.corrupt }
        CGImageDestinationAddImage(destination, image, [:] as CFDictionary)
        guard CGImageDestinationFinalize(destination), output.length <= Self.inputLimit else {
            throw WSSImageImportError.corrupt
        }
        guard output.length <= remainingBudget else { throw WSSImageImportError.stagingBudget }
        try Task.checkCancellation()
        return try WSSImageGeneration(
            bytes: output as Data, width: decoded.width, height: decoded.height)
    }
}

extension WSSNativeImageDefinition {
    init(
        asset: String, encoding: String, width: Int, height: Int, uvScale: [Float], filter: String,
        edge: String, mipmapped: Bool
    ) {
        self.asset = asset
        self.encoding = encoding
        self.width = width
        self.height = height
        self.uvScale = uvScale
        self.filter = filter
        self.edge = edge
        self.mipmapped = mipmapped
    }
}

// Display metadata only; never used for asset paths or layer identity.
enum WSSImageLayerName {
    static func fromSource(_ url: URL) -> String {
        let stem = url.deletingPathExtension().lastPathComponent
        let safe = String(
            stem.unicodeScalars.map {
                CharacterSet.controlCharacters.contains($0) ? " " : String($0)
            }.joined())
        return (try? WallpaperTitle.normalized(safe)) ?? "Image"
    }
}
