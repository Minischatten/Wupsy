import CryptoKit
import Darwin
import Foundation

/// Points at which tests interrupt a backup or a removal.
enum EditorDraftStep: String, CaseIterable {
    case folderCreated, lockCreated
    case resourceCloned, resourcePartlyCopied, resourceVerified, resourcePublished
    case manifestPartlyWritten, manifestFlushed, manifestPublished
    case resourceRemoved, backupFinished
    case discardMarked, manifestRemoved, lockRemoved
}

/// Points at which tests interrupt a restore. All of them come before the editor's writer
/// has the draft, except the last two.
enum EditorDraftRestoreStep: String, CaseIterable {
    case noted, verified, resourcePlaced, projectPrepared, adopted, opened, finished
}

/// Fault injection for tests. The app uses the defaults.
struct EditorDraftHooks {
    var step: (EditorDraftStep) throws -> Void = { _ in }
    var restore: (EditorDraftRestoreStep) throws -> Void = { _ in }
    var allowsClones = true
    /// Free bytes instead of those of the volume.
    var freeSpace: (() -> Int)?
    /// Behaves like a completely full APFS volume, which refuses to rename.
    var refusesDiscardRename = false
    /// The error for creating the lock file of this draft folder, instead of trying it.
    var lockFailure: ((URL) -> Int32?)?
}

/// The folder that holds all drafts, one subfolder each. Knows no editor and no library.
///
/// Contents of a draft folder, which is named by the draft's own UUID:
/// - `lock`: empty; its `flock` belongs to the open editor
/// - `draft.json`: the only valid entry, see `EditorDraftManifest`
/// - `assets/<SHA-256>`: one immutable file per content
/// - `discarded`: the former `draft.json` of a deliberately discarded draft
/// - `restoring`: empty; a restore started and no editor has taken the draft over yet
/// - `tmp-<UUID>`: unfinished file of an interrupted backup, here or in `assets`
struct EditorDraftStore {
    static let folderName = "EditorDrafts"
    let root: URL
    var hooks = EditorDraftHooks()

    init(supportRoot: URL, hooks: EditorDraftHooks = EditorDraftHooks()) {
        root = supportRoot.appendingPathComponent(Self.folderName, isDirectory: true)
        self.hooks = hooks
    }

    /// Identifiers of all draft folders. Everything else in the root is ignored.
    func draftIDs() throws -> [UUID] {
        guard let folder = try openRoot() else { return [] }
        defer { Darwin.close(folder) }
        return try EditorDraftIO.names(in: folder).compactMap { name in
            guard let id = UUID(uuidString: name), id.uuidString == name,
                try EditorDraftIO.status(name, in: folder).map(EditorDraftIO.isDirectory) == true
            else { return nil }
            return id
        }
    }

    /// Creates and locks a new, empty draft folder.
    func create() throws -> EditorDraftFolder {
        let folder: Int32
        do { folder = try WSSAssetIO.directory(root, create: true) } catch {
            throw EditorDraftIO.failure("root", error)
        }
        defer { Darwin.close(folder) }
        excludeFromTimeMachine()
        // Another process may remove the folder in the moment before it is locked.
        for _ in 0..<8 {
            let id = UUID()
            guard mkdirat(folder, id.uuidString, 0o700) == 0 else {
                throw EditorDraftIO.failure("create folder")
            }
            do {
                try hooks.step(.folderCreated)
                if let result = try EditorDraftFolder(id: id, root: root, hooks: hooks, new: true) {
                    try hooks.step(.lockCreated)
                    return result
                }
            } catch {
                unlinkat(folder, id.uuidString, AT_REMOVEDIR)
                throw error
            }
        }
        throw EditorDraftError.inUse
    }

    /// Locks an existing draft. Throws `inUse` while an editor or another process holds it.
    func open(_ id: UUID) throws -> EditorDraftFolder {
        guard let result = try EditorDraftFolder(id: id, root: root, hooks: hooks, new: false)
        else { throw EditorDraftError.missing }
        return result
    }

    /// Finishes what an interruption left behind: folders without a draft are deleted,
    /// restorable drafts lose files they do not use. Everything else stays: drafts that
    /// are open, unreadable or of a later format, and foreign files. A folder that
    /// cannot be examined is skipped, so that it does not hold up the others.
    /// Returns the drafts whose folders were deleted.
    @discardableResult
    func removeLeftovers() throws -> [UUID] {
        try draftIDs().filter { id in
            // Without this first look, locking would write into a purely foreign folder.
            guard (try? hasOwnFiles(id)) == true, let folder = try? open(id) else { return false }
            return (try? folder.removeLeftovers()) == true
        }
    }
    func hasOwnFiles(_ id: UUID) throws -> Bool {
        guard let root = try openRoot() else { return false }
        defer { Darwin.close(root) }
        let folder = openat(root, id.uuidString, EditorDraftIO.directoryFlags)
        guard folder >= 0 else { throw EditorDraftIO.failure("open folder") }
        defer { Darwin.close(folder) }
        let names = try EditorDraftIO.names(in: folder)
        return names.isEmpty || names.contains(where: EditorDraftFolder.isKnown)
    }

    private func openRoot() throws -> Int32? {
        var info = stat()
        if lstat(root.path, &info) != 0, errno == ENOENT { return nil }
        do { return try WSSAssetIO.directory(root) } catch {
            throw EditorDraftIO.failure("root", error)
        }
    }
    /// The volume for the drafts, also before the first draft exists. Creates nothing.
    func volume() throws -> EditorDraftVolume { try Self.volume(of: root, hooks: hooks) }
    static func volume(of target: URL, hooks: EditorDraftHooks) throws -> EditorDraftVolume {
        var url = target
        var info = stat()
        while lstat(url.path, &info) != 0, errno == ENOENT, url.path != "/" {
            url.deleteLastPathComponent()
        }
        let folder: Int32
        do { folder = try WSSAssetIO.directory(url) } catch {
            throw EditorDraftIO.failure("root", error)
        }
        defer { Darwin.close(folder) }
        var volume = statfs()
        guard fstat(folder, &info) == 0, fstatfs(folder, &volume) == 0 else {
            throw EditorDraftIO.failure("inspect volume")
        }
        let clones = try? url.resourceValues(forKeys: [.volumeSupportsFileCloningKey])
        return EditorDraftVolume(
            device: info.st_dev,
            allowsClones: hooks.allowsClones && clones?.volumeSupportsFileCloning == true,
            free: hooks.freeSpace?() ?? Int(volume.f_bavail) * Int(volume.f_bsize))
    }
    /// Written once. A failure does not prevent the backup of unsaved work.
    private func excludeFromTimeMachine() {
        var url = root
        guard
            (try? url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup)
                != true
        else { return }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}

/// One locked draft folder. The lock ends with this object or with the process.
/// Not thread-safe; `EditorDraftWriter` serializes access.
final class EditorDraftFolder {
    enum Removal: Equatable {
        case removed
        /// The draft is gone, but files Wupsy did not create keep the folder.
        case foreignFilesLeft
    }
    enum State {
        case ready(EditorDraftManifest)
        case damaged(EditorDraftDamage)
        case newerFormat(version: Int)
        case discarded
        /// The first backup was never finished.
        case incomplete
    }
    static let manifest = "draft.json"
    static let discarded = "discarded"
    static let restoring = "restoring"
    static let lockName = "lock"
    static let assets = "assets"
    static let temporaryPrefix = "tmp-"
    // Finder writes this file into every folder it shows.
    private static let finderFile = ".DS_Store"

    let id: UUID
    let url: URL
    let hooks: EditorDraftHooks
    private let lock: Int32
    private let folderIdentity: EditorDraftIO.Identity
    private let lockIdentity: EditorDraftIO.Identity

    /// `nil` if the folder does not exist or was removed at the same moment.
    fileprivate init?(id: UUID, root: URL, hooks: EditorDraftHooks, new: Bool) throws {
        self.id = id
        self.hooks = hooks
        url = root.appendingPathComponent(id.uuidString, isDirectory: true)
        let parent: Int32
        do { parent = try WSSAssetIO.directory(root) } catch {
            var info = stat()
            if lstat(root.path, &info) != 0, errno == ENOENT { return nil }
            throw EditorDraftIO.failure("root", error)
        }
        defer { Darwin.close(parent) }
        let folder = openat(parent, id.uuidString, EditorDraftIO.directoryFlags)
        guard folder >= 0 else {
            if errno == ENOENT { return nil }
            throw EditorDraftIO.failure("open folder")
        }
        defer { Darwin.close(folder) }
        // A new folder needs a new lock file. Whoever finds the folder before that and
        // cleans it up creates the file first, and this attempt gives way.
        let flags =
            O_RDWR | O_CREAT | O_EXLOCK | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC | (new ? O_EXCL : 0)
        let injected = hooks.lockFailure?(url)
        let lock = injected == nil ? openat(folder, Self.lockName, flags, mode_t(0o600)) : -1
        guard lock >= 0 else {
            let code = injected ?? errno
            if code == ENOENT || (new && [EEXIST, EWOULDBLOCK].contains(code)) { return nil }
            if code == EWOULDBLOCK { throw EditorDraftError.inUse }
            // While another process removes the folder, macOS rarely reports EINVAL instead of
            // ENOENT. It only counts as removed if the folder is proven to be gone.
            if new, code == EINVAL, EditorDraftIO.isMissing(id.uuidString, in: parent) {
                return nil
            }
            throw EditorDraftError.storage(step: "lock", code: code)
        }
        do {
            folderIdentity = try EditorDraftIO.Identity(folder)
            lockIdentity = try EditorDraftIO.Identity(lock)
            // The previous holder may have removed the file before releasing it.
            guard let current = try EditorDraftIO.status(Self.lockName, in: folder),
                EditorDraftIO.Identity(current) == lockIdentity,
                EditorDraftIO.isRegular(current)
            else {
                Darwin.close(lock)
                return nil
            }
        } catch {
            Darwin.close(lock)
            throw error
        }
        self.lock = lock
    }
    deinit { Darwin.close(lock) }

    /// Opens the folder again and proves that it is still the locked one.
    func openDirectory() throws -> Int32 {
        let folder: Int32
        do { folder = try WSSAssetIO.directory(url) } catch let error as WSSResourceExhaustion {
            throw EditorDraftIO.failure("open folder", error)
        } catch {
            throw EditorDraftError.ownershipLost
        }
        do {
            guard try EditorDraftIO.Identity(folder) == folderIdentity,
                try EditorDraftIO.status(Self.lockName, in: folder).map(EditorDraftIO.Identity.init)
                    == lockIdentity
            else { throw EditorDraftError.ownershipLost }
            return folder
        } catch {
            Darwin.close(folder)
            throw error
        }
    }
    func openAssets(in folder: Int32, create: Bool = false) throws -> Int32? {
        if create, mkdirat(folder, Self.assets, 0o700) != 0, errno != EEXIST {
            throw EditorDraftIO.failure("create assets")
        }
        let result = openat(folder, Self.assets, EditorDraftIO.directoryFlags)
        if result >= 0 { return result }
        if errno == ENOENT { return nil }
        throw EditorDraftIO.failure("open assets")
    }

    // MARK: Reading

    /// `checkingResources: false` reads only `draft.json` and the presence and size of
    /// the resource files. Restoring always needs the full check. A failing system call
    /// throws and never counts as damage.
    func state(checkingResources: Bool = true) throws -> State {
        let folder = try openDirectory()
        defer { Darwin.close(folder) }
        guard let info = try EditorDraftIO.status(Self.manifest, in: folder) else {
            return try EditorDraftIO.status(Self.discarded, in: folder) == nil
                ? .incomplete : .discarded
        }
        guard EditorDraftIO.isRegular(info) else {
            return .damaged(.unreadable("not a regular file"))
        }
        guard info.st_size <= EditorDraftManifest.byteLimit else {
            // A later format may allow more; only its first bytes are needed to tell.
            let head = try EditorDraftIO.read(Self.manifest, in: folder, limit: 256, partly: true)
            if case .newer(let version) = EditorDraftManifest.read(head) {
                return .newerFormat(version: version)
            }
            return .damaged(.unreadable("size"))
        }
        let data = try EditorDraftIO.read(
            Self.manifest, in: folder, limit: EditorDraftManifest.byteLimit)
        switch EditorDraftManifest.read(data) {
        case .newer(let version): return .newerFormat(version: version)
        case .damaged(let detail): return .damaged(.unreadable(detail))
        case .valid(let manifest):
            for resource in manifest.info.resources {
                if let damage = try check(resource, in: folder, content: checkingResources) {
                    return .damaged(damage)
                }
            }
            return .ready(manifest)
        }
    }
    private func check(_ resource: EditorDraftInfo.Resource, in folder: Int32, content: Bool)
        throws -> EditorDraftDamage?
    {
        var info = stat()
        guard fstatat(folder, Self.assets, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
            if errno == ENOENT { return .missingResource(path: resource.path) }
            throw EditorDraftIO.failure("inspect assets")
        }
        guard EditorDraftIO.isDirectory(info) else { return .changedResource(path: resource.path) }
        guard let assets = try openAssets(in: folder) else {
            return .missingResource(path: resource.path)
        }
        defer { Darwin.close(assets) }
        guard let file = try EditorDraftIO.status(resource.content.sha256, in: assets) else {
            return .missingResource(path: resource.path)
        }
        guard EditorDraftIO.isRegular(file), file.st_size == resource.content.bytes,
            try !content || EditorDraftIO.holds(resource.content, in: assets)
        else { return .changedResource(path: resource.path) }
        return nil
    }
    /// The verified bytes of one resource. The bytes returned are the bytes checked.
    func read(_ resource: EditorDraftInfo.Resource) throws -> Data {
        let folder = try openDirectory()
        defer { Darwin.close(folder) }
        guard let assets = try openAssets(in: folder) else {
            throw EditorDraftError.sourceUnavailable(path: resource.path)
        }
        defer { Darwin.close(assets) }
        guard try EditorDraftIO.status(resource.content.sha256, in: assets) != nil else {
            throw EditorDraftError.sourceUnavailable(path: resource.path)
        }
        let bytes = try EditorDraftIO.read(
            resource.content.sha256, in: assets, limit: resource.content.bytes)
        guard EditorDraftFingerprint(WSSContentFingerprint(bytes)) == resource.content else {
            throw EditorDraftError.sourceChanged(path: resource.path)
        }
        return bytes
    }

    // MARK: Restoring

    /// Whether files of this draft can be cloned to that volume.
    func isOnVolume(_ volume: EditorDraftVolume) -> Bool {
        volume.allowsClones && folderIdentity.device == volume.device
    }
    /// Whether an earlier restore of this draft ended before an editor took it over.
    func wasInterrupted() throws -> Bool {
        let folder = try openDirectory()
        defer { Darwin.close(folder) }
        return try EditorDraftIO.status(Self.restoring, in: folder) != nil
    }
    /// Only a hint for the next start; the draft itself is the same with and without it.
    func setRestoring(_ active: Bool) throws {
        let folder = try openDirectory()
        defer { Darwin.close(folder) }
        guard active else { return try EditorDraftIO.removeFile(Self.restoring, in: folder) }
        let file = openat(
            folder, Self.restoring, O_WRONLY | O_CREAT | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard file >= 0 else { throw EditorDraftIO.failure("note restore") }
        Darwin.close(file)
    }
    /// Clones or copies one resource into a folder outside the drafts and proves that the
    /// new file has the known content. The draft only gets read. A failure leaves no file.
    func place(
        _ resource: EditorDraftInfo.Resource, in target: Int32, as name: String,
        space: EditorDraftSpace.Claim, on volume: () throws -> EditorDraftVolume
    ) throws {
        let folder = try openDirectory()
        defer { Darwin.close(folder) }
        guard let assets = try openAssets(in: folder) else {
            throw EditorDraftError.sourceUnavailable(path: resource.path)
        }
        defer { Darwin.close(assets) }
        let input = openat(assets, resource.content.sha256, EditorDraftIO.fileFlags)
        guard input >= 0 else { throw EditorDraftIO.failure("open resource") }
        defer { Darwin.close(input) }
        guard
            try EditorDraftIO.duplicate(
                input, holding: resource.content, to: name, in: target,
                allowsClones: hooks.allowsClones, space: space, on: volume)
        else { throw EditorDraftError.sourceChanged(path: resource.path) }
    }

    // MARK: Discarding and removing

    /// Records durably that the draft is deliberately discarded, in one atomic step.
    /// From here on it is never offered again. `false` if there is none.
    @discardableResult
    func markDiscarded() throws -> Bool {
        let folder = try openDirectory()
        defer { Darwin.close(folder) }
        guard try mark(folder) else { return false }
        // Rare and deliberate, so the strongest available flush is justified here.
        try EditorDraftIO.flushCompletely(folder)
        return true
    }
    private func mark(_ folder: Int32) throws -> Bool {
        if hooks.refusesDiscardRename {
            errno = ENOSPC
        } else if renameat(folder, Self.manifest, folder, Self.discarded) == 0 {
            try hooks.step(.discardMarked)
            return true
        }
        if errno == ENOENT { return false }
        // A completely full volume refuses to rename but still deletes. The discard
        // counts more than the chance to withdraw it; the next backup writes again.
        guard [ENOSPC, EDQUOT].contains(errno) else {
            throw EditorDraftIO.failure("mark discarded")
        }
        guard unlinkat(folder, Self.manifest, 0) == 0 || errno == ENOENT else {
            throw EditorDraftIO.failure("mark discarded")
        }
        try hooks.step(.discardMarked)
        return true
    }
    /// Takes `markDiscarded` back, for a quit that was cancelled. `false` if the draft had
    /// to be deleted instead of marked; then only the next backup restores it.
    @discardableResult
    func withdrawDiscard() throws -> Bool {
        let folder = try openDirectory()
        defer { Darwin.close(folder) }
        guard renameatx_np(folder, Self.discarded, folder, Self.manifest, UInt32(RENAME_EXCL)) == 0
        else {
            if errno == ENOENT || errno == EEXIST { return false }
            throw EditorDraftIO.failure("withdraw discard")
        }
        // The discard was flushed just as completely, and the next backup may find
        // nothing to write.
        try EditorDraftIO.flushCompletely(folder)
        return true
    }

    /// `true` if the whole folder was deleted.
    fileprivate func removeLeftovers() throws -> Bool {
        switch try state(checkingResources: false) {
        case .discarded, .incomplete: return try remove() == .removed
        case .ready(let manifest):
            try removeUnusedFiles(keeping: Set(manifest.info.resources.map(\.content.sha256)))
            return false
        case .damaged, .newerFormat: return false
        }
    }
    fileprivate static func isKnown(_ name: String) -> Bool {
        [manifest, discarded, restoring, lockName, assets].contains(name) || isTemporary(name)
    }
    static func isTemporary(_ name: String) -> Bool {
        name.hasPrefix(temporaryPrefix)
            && UUID(uuidString: String(name.dropFirst(temporaryPrefix.count))) != nil
    }

    /// Deletes the draft. Only regular files with names of this format are unlinked;
    /// links are never followed and foreign files stay. An interruption leaves either
    /// the complete draft or a leftover that `removeLeftovers` finishes.
    /// Do not use this object afterwards.
    func remove() throws -> Removal {
        let folder = try openDirectory()
        defer { Darwin.close(folder) }
        _ = try mark(folder)
        if let assets = try existingAssets(in: folder) {
            defer { Darwin.close(assets) }
            for name in try EditorDraftIO.names(in: assets)
            where EditorDraftFingerprint.isDigest(name) || Self.isTemporary(name)
                || name == Self.finderFile
            {
                try EditorDraftIO.removeFile(name, in: assets)
                try hooks.step(.resourceRemoved)
            }
        }
        try EditorDraftIO.removeDirectory(Self.assets, in: folder)
        for name in try EditorDraftIO.names(in: folder)
        where [Self.discarded, Self.restoring, Self.finderFile].contains(name)
            || Self.isTemporary(name)
        {
            try EditorDraftIO.removeFile(name, in: folder)
        }
        try hooks.step(.manifestRemoved)
        // The lock is held through its descriptor until this object ends.
        try EditorDraftIO.removeFile(Self.lockName, in: folder)
        try hooks.step(.lockRemoved)
        let parent: Int32
        do { parent = try WSSAssetIO.directory(url.deletingLastPathComponent()) } catch {
            throw EditorDraftIO.failure("root", error)
        }
        defer { Darwin.close(parent) }
        // Only an empty folder can be removed, so a foreign file is never at risk.
        if try EditorDraftIO.removeDirectory(id.uuidString, in: parent) { return .removed }
        // A lock file alone is that of another process, which finishes the empty folder.
        return try EditorDraftIO.names(in: folder).contains { $0 != Self.lockName }
            ? .foreignFilesLeft : .removed
    }
    /// `nil` also for a link or file in its place, which stays as a foreign entry.
    private func existingAssets(in folder: Int32) throws -> Int32? {
        guard
            try EditorDraftIO.status(Self.assets, in: folder).map(EditorDraftIO.isDirectory) == true
        else { return nil }
        return try openAssets(in: folder)
    }

    private func removeUnusedFiles(keeping names: Set<String>) throws {
        let folder = try openDirectory()
        defer { Darwin.close(folder) }
        for name in try EditorDraftIO.names(in: folder) where Self.isTemporary(name) {
            try EditorDraftIO.removeFile(name, in: folder)
        }
        guard let assets = try openAssets(in: folder) else { return }
        defer { Darwin.close(assets) }
        for name in try EditorDraftIO.names(in: assets)
        where Self.isTemporary(name)
            || (EditorDraftFingerprint.isDigest(name) && !names.contains(name))
        {
            try EditorDraftIO.removeFile(name, in: assets)
        }
    }
}

/// Descriptor-relative file access that never follows links.
enum EditorDraftIO {
    static let directoryFlags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
    static let fileFlags = O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC
    private static let chunk = 1024 * 1024

    struct Identity: Equatable {
        let device: dev_t
        let inode: ino_t
        init(_ info: stat) {
            device = info.st_dev
            inode = info.st_ino
        }
        init(_ descriptor: Int32) throws {
            var info = stat()
            guard fstat(descriptor, &info) == 0 else { throw failure("inspect") }
            self.init(info)
        }
    }
    /// Shows without reading whether a file is still the one that was written.
    struct Stamp: Equatable {
        let identity: Identity
        let size: off_t
        let seconds: Int
        let nanoseconds: Int
        init?(_ info: stat) {
            guard isRegular(info) else { return nil }
            identity = Identity(info)
            size = info.st_size
            seconds = info.st_mtimespec.tv_sec
            nanoseconds = info.st_mtimespec.tv_nsec
        }
    }

    /// Call directly after the failed system call, while `errno` is its result.
    static func failure(_ step: String) -> EditorDraftError { .storage(step: step, code: errno) }
    static func failure(_ step: String, _ error: Error) -> EditorDraftError {
        .storage(step: step, code: (error as? WSSResourceExhaustion)?.code ?? EIO)
    }
    static func isRegular(_ info: stat) -> Bool { info.st_mode & mode_t(S_IFMT) == S_IFREG }
    static func isDirectory(_ info: stat) -> Bool { info.st_mode & mode_t(S_IFMT) == S_IFDIR }
    static func status(_ name: String, in folder: Int32) throws -> stat? {
        var info = stat()
        if fstatat(folder, name, &info, AT_SYMLINK_NOFOLLOW) == 0 { return info }
        if errno == ENOENT { return nil }
        throw failure("inspect")
    }
    /// Only true if the system says that there is no such entry; any other failure proves nothing.
    static func isMissing(_ name: String, in folder: Int32) -> Bool {
        var info = stat()
        return fstatat(folder, name, &info, AT_SYMLINK_NOFOLLOW) != 0 && errno == ENOENT
    }
    static func names(in folder: Int32) throws -> [String] {
        // A descriptor of its own: `fdopendir` takes ownership and moves the position.
        let copy = openat(folder, ".", directoryFlags)
        guard copy >= 0 else { throw failure("list") }
        guard let stream = fdopendir(copy) else {
            let error = failure("list")
            Darwin.close(copy)
            throw error
        }
        defer { closedir(stream) }
        var result: [String] = []
        while true {
            errno = 0
            guard let entry = readdir(stream) else {
                guard errno == 0 else { throw failure("list") }
                return result.sorted()
            }
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) {
                    String(cString: $0)
                }
            }
            if name != ".", name != ".." { result.append(name) }
        }
    }
    /// Only regular files. Anything else under a known name was not created here.
    static func removeFile(_ name: String, in folder: Int32) throws {
        guard let info = try status(name, in: folder), isRegular(info) else { return }
        guard unlinkat(folder, name, 0) == 0 || errno == ENOENT else { throw failure("remove") }
    }
    /// `false` if something is left in it or it is no folder.
    @discardableResult
    static func removeDirectory(_ name: String, in folder: Int32) throws -> Bool {
        if unlinkat(folder, name, AT_REMOVEDIR) == 0 || errno == ENOENT { return true }
        guard errno == ENOTEMPTY || errno == EEXIST || errno == ENOTDIR else {
            throw failure("remove folder")
        }
        return false
    }

    static func read(_ name: String, in folder: Int32, limit: Int, partly: Bool = false) throws
        -> Data
    {
        let file = openat(folder, name, fileFlags)
        guard file >= 0 else { throw failure("open") }
        defer { Darwin.close(file) }
        var result = Data()
        try forEachChunk(of: file, limit: limit, partly: partly) { result.append(contentsOf: $0) }
        return result
    }
    static func holds(_ content: EditorDraftFingerprint, in folder: Int32) throws -> Bool {
        let file = openat(folder, content.sha256, fileFlags)
        guard file >= 0 else { throw failure("open") }
        defer { Darwin.close(file) }
        return try fingerprint(of: file, expecting: content.bytes) == content
    }
    /// Stops at one byte more than expected, so a growing file cannot keep it busy.
    static func fingerprint(of file: Int32, expecting bytes: Int) throws -> EditorDraftFingerprint {
        var hash = SHA256()
        var count = 0
        try forEachChunk(of: file, limit: bytes + 1, partly: true) {
            hash.update(bufferPointer: $0)
            count += $0.count
        }
        return EditorDraftFingerprint(bytes: count, digest: hash.finalize())
    }
    static func forEachChunk(
        of file: Int32, limit: Int, partly: Bool = false,
        _ body: (UnsafeRawBufferPointer) throws -> Void
    ) throws {
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: chunk, alignment: 16)
        defer { buffer.deallocate() }
        var offset = 0
        while offset < limit || !partly {
            // A large copy must not hold up a decision about the draft.
            try Task.checkCancellation()
            let wanted = partly ? min(chunk, limit - offset) : chunk
            let n = pread(file, buffer.baseAddress, wanted, off_t(offset))
            if n < 0, errno == EINTR { continue }
            guard n >= 0 else { throw failure("read") }
            if n == 0 { return }
            offset += n
            guard offset <= limit else { throw EditorDraftError.limit }
            try body(UnsafeRawBufferPointer(rebasing: buffer[..<n]))
        }
    }
    /// Creates `name` as a clone, or as a copy in blocks where a clone is impossible.
    /// `false` if the file does not have the expected content; then nothing is left.
    static func duplicate(
        _ input: Int32, holding content: EditorDraftFingerprint, to name: String, in folder: Int32,
        allowsClones: Bool, space: EditorDraftSpace.Claim, on volume: () throws -> EditorDraftVolume
    ) throws -> Bool {
        var kept = false
        var created = false
        defer { if created, !kept { unlinkat(folder, name, 0) } }
        if allowsClones, fclonefileat(input, folder, name, 0) == 0 {
            created = true
            // A clone inherits the protection of its source and could not be removed.
            let file = openat(folder, name, fileFlags)
            guard file >= 0 else { throw failure("open clone") }
            defer { Darwin.close(file) }
            guard fchflags(file, 0) == 0, fchmod(file, 0o600) == 0 else {
                throw failure("unlock clone")
            }
            kept = try fingerprint(of: file, expecting: content.bytes) == content
            return kept
        }
        guard !allowsClones || [ENOTSUP, EXDEV, EINVAL].contains(errno) else {
            throw failure("clone")
        }
        try space.require(content.sha256, bytes: content.bytes, on: volume())
        let file = openat(
            folder, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard file >= 0 else { throw failure("create copy") }
        created = true
        defer { Darwin.close(file) }
        var hash = SHA256()
        var count = 0
        try forEachChunk(of: input, limit: content.bytes + 1, partly: true) { chunk in
            hash.update(bufferPointer: chunk)
            try write(chunk, to: file)
            count += chunk.count
        }
        try flush(file)
        kept = EditorDraftFingerprint(bytes: count, digest: hash.finalize()) == content
        space.settle(content.sha256)
        return kept
    }
    /// A file of a wallpaper project, opened without following links.
    static func openFile(_ path: String, below root: URL) throws -> Int32 {
        try WSSNativeAssets.validatePath(path)
        var parts = path.split(separator: "/").map(String.init)
        let name = parts.removeLast()
        var folder = try WSSAssetIO.directory(root)
        defer { Darwin.close(folder) }
        for part in parts {
            let next = openat(folder, part, directoryFlags)
            guard next >= 0 else { throw failure("open project folder") }
            Darwin.close(folder)
            folder = next
        }
        let file = openat(folder, name, fileFlags)
        guard file >= 0 else { throw failure("open project file") }
        return file
    }
    static func write(_ bytes: UnsafeRawBufferPointer, to file: Int32) throws {
        var offset = 0
        while offset < bytes.count {
            let n = Darwin.write(file, bytes.baseAddress! + offset, bytes.count - offset)
            if n < 0, errno == EINTR { continue }
            guard n > 0 else { throw failure("write") }
            offset += n
        }
    }
    static func flush(_ file: Int32) throws {
        guard fsync(file) == 0 else { throw failure("flush") }
    }
    /// Everything written before reaches the drive before anything written later. This
    /// orders, but does not wait until the data is permanently stored.
    static func barrier(_ file: Int32) throws {
        if fcntl(file, F_BARRIERFSYNC) == 0 { return }
        guard [ENOTSUP, EINVAL, ENOTTY].contains(errno) else { throw failure("barrier") }
        try flushCompletely(file)
    }
    static func flushCompletely(_ file: Int32) throws {
        try flush(file)
        if fcntl(file, F_FULLFSYNC) != 0, ![ENOTSUP, EINVAL, ENOTTY].contains(errno) {
            throw failure("full flush")
        }
    }
}
