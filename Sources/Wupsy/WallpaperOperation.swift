import CryptoKit
import Darwin
import Foundation

/// One import, first save or removal of a managed wallpaper, recorded on the volume before it
/// moves anything, so that a later start can finish or revert it.
///
/// The record is a hidden folder of its own with these entries:
/// - `operation.lock`: empty; its `flock` belongs to the running operation
/// - `operation.json`: what the operation does, for which wallpaper and which folder
/// - `payload`: the unfinished copy, or the wallpaper that is being removed
/// - `discard`: a former `payload` or published folder, decided to be deleted
///
/// It disappears only after the library has durably recorded the result.
/// Not thread-safe. Contract: docs/WSS-RESOURCE-CLEANUP.md.
final class WallpaperOperation {
    enum Kind: String, Codable {
        case importing, saving, replacing, removing
        var prefix: String {
            switch self {
            case .importing: return WallpaperOperation.importPrefix
            case .saving, .replacing: return WallpaperOperation.savePrefix
            case .removing: return WallpaperOperation.removePrefix
            }
        }
        /// First saves keep their record beside their target, everything else one level up.
        var isInsideWSS: Bool { self == .saving || self == .replacing }
    }
    /// Survives renames and restarts. The device number does not, so it is not part of it;
    /// whoever compares also checks that both are on one volume.
    struct Identity: Codable, Equatable {
        let inode: UInt64
        let seconds: Int
        let nanoseconds: Int
        init(_ info: stat) {
            inode = UInt64(info.st_ino)
            seconds = info.st_birthtimespec.tv_sec
            nanoseconds = info.st_birthtimespec.tv_nsec
        }
    }
    struct Content: Codable, Equatable {
        let folder: Identity
        /// Digest of all files as they were copied. Nil for a removal, which moves a folder
        /// whose content is the user's.
        let files: String?
    }
    struct Record: Codable, Equatable {
        static let format = "wupsy-wallpaper-operation"
        static let version = 1
        var format = Record.format
        var version = Record.version
        let kind: Kind
        /// The folder this record belongs to. A copied record proves nothing.
        let id: UUID
        let folder: Identity
        let wallpaper: UUID
        /// `Media/Name`, `Web/Name` or `WSS/Name`.
        var target: String
        /// Known as soon as the copy is complete, before it is moved.
        var content: Content?
    }
    /// Points at which tests end the process.
    enum Step: String, CaseIterable {
        case folderCreated, lockCreated, recordPartlyWritten, recordWritten, recordPublished
        case copying, contentRecorded, published, taken
        case libraryWritten, librarySettled
        case returned, withdrawn, discardMarked, entryRemoved, discardRemoved
        case recordRemoved, lockRemoved
    }
    @TaskLocal static var hook: (@Sendable (Step) throws -> Void)?
    static func step(_ step: Step) throws { try hook?(step) }

    static let importPrefix = ".import-"
    static let removePrefix = ".remove-"
    static let savePrefix = ".wss-saveas-"
    static let lockName = "operation.lock"
    static let recordName = "operation.json"
    static let payloadName = "payload"
    static let discardName = "discard"
    static let temporaryPrefix = "operation-"
    static let finderFile = ".DS_Store"
    static let recordLimit = 64 * 1024
    static let areas = ["Media", "Web", "WSS"]

    let url: URL
    private(set) var record: Record
    private let wallpapers: URL
    /// The folder that contains the record folder.
    private let parent: Int32
    private let folder: Int32
    private let lock: Int32

    var payload: URL { url.appendingPathComponent(Self.payloadName, isDirectory: true) }

    private init(
        url: URL, wallpapers: URL, record: Record, parent: Int32, folder: Int32, lock: Int32
    ) {
        self.url = url
        self.wallpapers = wallpapers
        self.record = record
        self.parent = parent
        self.folder = folder
        self.lock = lock
    }
    deinit {
        Darwin.close(lock)
        Darwin.close(folder)
        Darwin.close(parent)
    }

    // MARK: Beginning

    /// Creates and locks the record. Nothing has been copied or moved when this returns.
    static func begin(
        _ kind: Kind, wallpaper: UUID, target: String, below wallpapers: URL,
        content: Content? = nil
    ) throws -> WallpaperOperation {
        _ = try split(target)
        let place = kind.isInsideWSS ? wallpapers.appendingPathComponent("WSS") : wallpapers
        // Another process may tidy up the folder in the moment before it is locked.
        for _ in 0..<8 {
            let id = UUID()
            let name = kind.prefix + id.uuidString
            let parent = try WSSAssetIO.directory(place)
            var opened = [parent]
            func closeAll() { for descriptor in opened.reversed() { Darwin.close(descriptor) } }
            do {
                guard mkdirat(parent, name, 0o700) == 0 else {
                    throw EditorDraftIO.failure("create operation")
                }
                try step(.folderCreated)
                let folder = openat(parent, name, EditorDraftIO.directoryFlags)
                guard folder >= 0 else {
                    if errno == ENOENT {
                        closeAll()
                        continue
                    }
                    throw EditorDraftIO.failure("open operation")
                }
                opened.append(folder)
                let lock = openat(
                    folder, lockName,
                    O_RDWR | O_CREAT | O_EXCL | O_EXLOCK | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC,
                    mode_t(0o600))
                guard lock >= 0 else {
                    if [ENOENT, EEXIST, EWOULDBLOCK].contains(errno) {
                        closeAll()
                        continue
                    }
                    throw EditorDraftIO.failure("lock operation")
                }
                opened.append(lock)
                try step(.lockCreated)
                var info = stat()
                guard fstat(folder, &info) == 0 else { throw EditorDraftIO.failure("inspect") }
                let operation = WallpaperOperation(
                    url: place.appendingPathComponent(name, isDirectory: true),
                    wallpapers: wallpapers,
                    record: Record(
                        kind: kind, id: id, folder: Identity(info), wallpaper: wallpaper,
                        target: target, content: content),
                    parent: parent, folder: folder, lock: lock)
                opened = []
                do { try operation.write() } catch {
                    try? operation.finish()
                    throw error
                }
                return operation
            } catch {
                if opened.count == 3 { unlinkat(opened[1], lockName, 0) }
                if !opened.isEmpty { unlinkat(parent, name, AT_REMOVEDIR) }
                closeAll()
                throw error
            }
        }
        throw EditorDraftError.inUse
    }
    static func split(_ target: String) throws -> (area: String, name: String) {
        let parts = try ManagedWallpaperStore.components(target)
        guard parts.count == 2, areas.contains(parts[0]), !parts[1].hasPrefix(".") else {
            throw EditorDraftError.ownershipLost
        }
        return (parts[0], parts[1])
    }
    /// Replaces the record in one step. It reaches the volume before anything done later.
    private func write() throws {
        let name = Self.temporaryPrefix + UUID().uuidString
        let file = openat(
            folder, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard file >= 0 else { throw EditorDraftIO.failure("create record") }
        defer { Darwin.close(file) }
        do {
            try JSONEncoder().encode(record).withUnsafeBytes { bytes in
                let half = bytes.count / 2
                try EditorDraftIO.write(.init(rebasing: bytes[..<half]), to: file)
                try Self.step(.recordPartlyWritten)
                try EditorDraftIO.write(.init(rebasing: bytes[half...]), to: file)
            }
            try EditorDraftIO.barrier(file)
            try Self.step(.recordWritten)
            guard renameat(folder, name, folder, Self.recordName) == 0 else {
                throw EditorDraftIO.failure("publish record")
            }
        } catch {
            unlinkat(folder, name, 0)
            throw error
        }
        try EditorDraftIO.barrier(folder)
        try Self.step(.recordPublished)
    }

    // MARK: Moving

    private func openArea() throws -> Int32 {
        let root = try WSSAssetIO.directory(wallpapers)
        defer { Darwin.close(root) }
        let area = openat(root, try Self.split(record.target).area, EditorDraftIO.directoryFlags)
        guard area >= 0 else { throw EditorDraftIO.failure("open area") }
        return area
    }
    private static func move(_ old: String, in from: Int32, to new: String, in to: Int32) throws {
        guard renameatx_np(from, old, to, new, UInt32(RENAME_EXCL)) == 0 else {
            throw EditorDraftIO.failure("move")
        }
    }
    /// What is at the target now: nothing, something else, or the folder of this operation.
    enum Target { case missing, foreign, own }
    func target() throws -> Target {
        let area: Int32
        do { area = try openArea() } catch EditorDraftError.storage(_, ENOENT) { return .missing }
        defer { Darwin.close(area) }
        guard let info = try EditorDraftIO.status(Self.split(record.target).name, in: area)
        else { return .missing }
        return isOwn(info) ? .own : .foreign
    }
    private func isOwn(_ info: stat) -> Bool {
        var here = stat()
        guard fstat(folder, &here) == 0, here.st_dev == info.st_dev,
            EditorDraftIO.isDirectory(info), info.st_uid == geteuid()
        else { return false }
        return record.content?.folder == Identity(info)
    }
    /// The first free name for this title. Only `publish` decides about it.
    static func isFree(_ target: String, below wallpapers: URL) -> Bool {
        var info = stat()
        return lstat(wallpapers.appendingPathComponent(target).path, &info) != 0
            && errno == ENOENT
    }
    /// Records the complete copy and its final place, after its files are on the volume.
    func recordContent(target: String) throws {
        _ = try Self.split(target)
        let copy = openat(folder, Self.payloadName, EditorDraftIO.directoryFlags)
        guard copy >= 0 else { throw EditorDraftIO.failure("open copy") }
        defer { Darwin.close(copy) }
        var info = stat()
        guard fstat(copy, &info) == 0 else { throw EditorDraftIO.failure("inspect") }
        let files =
            try record.content?.files ?? Self.digest(of: copy, flushing: true)
        record.target = target
        record.content = Content(folder: Identity(info), files: files)
        try write()
        try Self.step(.contentRecorded)
    }
    /// `false` if the name was taken in the meantime. Never replaces anything.
    func publish() throws -> Bool {
        let area = try openArea()
        defer { Darwin.close(area) }
        guard
            renameatx_np(
                folder, Self.payloadName, area, try Self.split(record.target).name,
                UInt32(RENAME_EXCL)) == 0
        else {
            if errno == EEXIST { return false }
            throw EditorDraftIO.failure("publish")
        }
        guard fsync(area) == 0 else { throw EditorDraftIO.failure("flush area") }
        try Self.step(.published)
        return true
    }
    /// Moves the wallpaper that is to be removed out of its place.
    func take() throws {
        let area = try openArea()
        defer { Darwin.close(area) }
        let name = try Self.split(record.target).name
        guard let info = try EditorDraftIO.status(name, in: area), isOwn(info) else {
            throw EditorDraftError.ownershipLost
        }
        try Self.move(name, in: area, to: Self.payloadName, in: folder)
        try Self.step(.taken)
    }
    /// Returns a wallpaper whose removal did not happen. Never replaces anything.
    func putBack() throws {
        guard let info = try EditorDraftIO.status(Self.payloadName, in: folder), isOwn(info) else {
            throw EditorDraftError.ownershipLost
        }
        let area = try openArea()
        defer { Darwin.close(area) }
        try Self.move(
            Self.payloadName, in: folder, to: Self.split(record.target).name, in: area)
        try Self.step(.returned)
        try EditorDraftIO.flush(folder)
        // The record that explains this folder may only go after the folder is back for good.
        try EditorDraftIO.flushCompletely(area)
    }
    /// Takes a published folder back that never reached the library, exactly as it was copied.
    func withdraw() throws {
        let area = try openArea()
        defer { Darwin.close(area) }
        let name = try Self.split(record.target).name
        guard let info = try EditorDraftIO.status(name, in: area), isOwn(info),
            try hasRecordedFiles(name, in: area)
        else { throw EditorDraftError.ownershipLost }
        try Self.move(name, in: area, to: Self.discardName, in: folder)
        guard let moved = try EditorDraftIO.status(Self.discardName, in: folder), isOwn(moved)
        else {
            try Self.move(Self.discardName, in: folder, to: name, in: area)
            throw EditorDraftError.ownershipLost
        }
        try Self.step(.withdrawn)
    }
    /// Whether nothing was added, changed or taken away since the copy was recorded.
    private func hasRecordedFiles(_ name: String, in place: Int32) throws -> Bool {
        guard let files = record.content?.files else { return false }
        let copy = openat(place, name, EditorDraftIO.directoryFlags)
        guard copy >= 0 else { throw EditorDraftIO.failure("open copy") }
        defer { Darwin.close(copy) }
        return try Self.digest(of: copy, flushing: false) == files
    }
    /// From here on the copy is lost on purpose, also if the process ends in between.
    func markDiscarded() throws {
        guard let info = try EditorDraftIO.status(Self.payloadName, in: folder) else { return }
        if record.content != nil {
            guard isOwn(info) else { throw EditorDraftError.ownershipLost }
        } else {
            guard EditorDraftIO.isDirectory(info) else { throw EditorDraftError.ownershipLost }
        }
        if record.content?.files != nil {
            guard try hasRecordedFiles(Self.payloadName, in: folder) else {
                throw EditorDraftError.ownershipLost
            }
        }
        try Self.move(Self.payloadName, in: folder, to: Self.discardName, in: folder)
        try Self.step(.discardMarked)
    }

    // MARK: Ending

    /// Everything the library file says is on the volume when this returns.
    static func settle(_ storage: URL) throws {
        try step(.libraryWritten)
        let support = try WSSAssetIO.directory(storage.deletingLastPathComponent())
        defer { Darwin.close(support) }
        let file = openat(support, storage.lastPathComponent, EditorDraftIO.fileFlags)
        guard file >= 0 else { throw EditorDraftIO.failure("open library") }
        defer { Darwin.close(file) }
        try EditorDraftIO.flush(file)
        try EditorDraftIO.flushCompletely(support)
        try step(.librarySettled)
    }
    /// Deletes an unfinished copy, or a removed wallpaper, then the record. The library must
    /// not have the result of a copy, or no longer have the removed wallpaper.
    func dispose() throws {
        if record.kind != .removing, record.content != nil, try !holds(Self.discardName),
            try target() == .own
        {
            try withdraw()
        }
        try markDiscarded()
        try Self.removeTree(Self.discardName, in: folder)
        try Self.step(.discardRemoved)
        try finish()
    }
    /// Removes the record. Refuses while it still holds a wallpaper.
    func finish() throws {
        let names = try EditorDraftIO.names(in: folder)
        guard names.allSatisfy({ Self.isKnown($0) }), !names.contains(Self.payloadName),
            !names.contains(Self.discardName)
        else { throw EditorDraftError.ownershipLost }
        for name in names where Self.isTemporary(name) || name == Self.finderFile {
            try EditorDraftIO.removeFile(name, in: folder)
        }
        try EditorDraftIO.removeFile(Self.recordName, in: folder)
        try Self.step(.recordRemoved)
        // The lock is held through its descriptor until this object ends.
        try EditorDraftIO.removeFile(Self.lockName, in: folder)
        try Self.step(.lockRemoved)
        guard try EditorDraftIO.removeDirectory(url.lastPathComponent, in: parent) else {
            throw EditorDraftError.ownershipLost
        }
    }

    /// Technical, like the other causes in the messages of the managed store.
    static func describe(_ error: Error) -> String {
        guard case EditorDraftError.storage(let step, let code) = error else {
            return error is EditorDraftError
                ? "the folder is not the expected one" : error.localizedDescription
        }
        return step + ": " + String(cString: strerror(code))
    }

    // MARK: Files

    static func isKnown(_ name: String) -> Bool {
        [lockName, recordName, payloadName, discardName, finderFile].contains(name)
            || isTemporary(name)
    }
    static func isTemporary(_ name: String) -> Bool {
        name.hasPrefix(temporaryPrefix)
            && UUID(uuidString: String(name.dropFirst(temporaryPrefix.count))) != nil
    }
    /// A digest over names, identities, sizes and dates. Reads no content. Refuses links and
    /// special files, and ignores what Finder writes into every folder it shows.
    static func digest(of root: Int32, flushing: Bool) throws -> String {
        var hash = SHA256()
        var info = stat()
        guard fstat(root, &info) == 0 else { throw EditorDraftIO.failure("inspect") }
        let device = info.st_dev
        func visit(_ folder: Int32, _ prefix: String, _ depth: Int) throws {
            guard depth <= 64 else { throw EditorDraftError.limit }
            for name in try EditorDraftIO.names(in: folder) where name != finderFile {
                guard let info = try EditorDraftIO.status(name, in: folder), info.st_dev == device
                else { throw EditorDraftError.ownershipLost }
                let isFolder = EditorDraftIO.isDirectory(info)
                guard isFolder || EditorDraftIO.isRegular(info) else {
                    throw EditorDraftError.ownershipLost
                }
                var line = "\(prefix)\(name)\0\(info.st_ino)"
                if !isFolder {
                    let time = info.st_mtimespec
                    line += "\0\(info.st_size)\0\(time.tv_sec).\(time.tv_nsec)"
                }
                hash.update(data: Data((line + "\n").utf8))
                guard isFolder || flushing else { continue }
                let child = openat(
                    folder, name,
                    isFolder ? EditorDraftIO.directoryFlags : EditorDraftIO.fileFlags)
                guard child >= 0 else { throw EditorDraftIO.failure("open copy") }
                defer { Darwin.close(child) }
                if isFolder { try visit(child, prefix + name + "/", depth + 1) }
                if flushing { try EditorDraftIO.flush(child) }
            }
        }
        try visit(root, "", 0)
        if flushing { try EditorDraftIO.flush(root) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
    /// Deletes one entry with everything in it. Links are removed, never followed, and
    /// another volume mounted inside is never entered.
    static func removeTree(_ name: String, in parent: Int32, depth: Int = 0) throws {
        guard depth <= 64 else { throw EditorDraftError.limit }
        guard let info = try EditorDraftIO.status(name, in: parent) else { return }
        guard EditorDraftIO.isDirectory(info) else {
            guard unlinkat(parent, name, 0) == 0 || errno == ENOENT else {
                throw EditorDraftIO.failure("remove")
            }
            return try step(.entryRemoved)
        }
        var outer = stat()
        guard fstat(parent, &outer) == 0, outer.st_dev == info.st_dev else {
            throw EditorDraftError.ownershipLost
        }
        let folder = openat(parent, name, EditorDraftIO.directoryFlags)
        guard folder >= 0 else {
            if errno == ENOENT { return }
            throw EditorDraftIO.failure("open folder")
        }
        defer { Darwin.close(folder) }
        guard try EditorDraftIO.Identity(folder) == EditorDraftIO.Identity(info) else {
            throw EditorDraftError.ownershipLost
        }
        for child in try EditorDraftIO.names(in: folder) {
            try removeTree(child, in: folder, depth: depth + 1)
        }
        guard try EditorDraftIO.removeDirectory(name, in: parent) else {
            throw EditorDraftError.ownershipLost
        }
    }
}

extension WallpaperOperation {
    enum Opening {
        case ready(WallpaperOperation)
        /// Ended while it was created or removed: a lock without anything else.
        case bare(WallpaperOperation)
        /// The lock is taken. Its operation is not over.
        case running
        case unusable
    }
    /// Locks an existing record that no process works on any more, and proves that it is one.
    static func open(_ url: URL, below wallpapers: URL) throws -> Opening {
        let parent = try WSSAssetIO.directory(url.deletingLastPathComponent())
        var opened = [parent]
        defer { for descriptor in opened.reversed() { Darwin.close(descriptor) } }
        let folder = openat(parent, url.lastPathComponent, EditorDraftIO.directoryFlags)
        guard folder >= 0 else {
            if errno == ENOENT { return .running }
            throw EditorDraftIO.failure("open operation")
        }
        opened.append(folder)
        let lock = openat(
            folder, lockName, O_RDWR | O_EXLOCK | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard lock >= 0 else {
            if errno == EWOULDBLOCK || errno == ENOENT { return .running }
            throw EditorDraftIO.failure("lock operation")
        }
        opened.append(lock)
        var info = stat()
        var held = stat()
        guard fstat(folder, &info) == 0, fstat(lock, &held) == 0 else {
            throw EditorDraftIO.failure("inspect")
        }
        // The previous holder may have removed the file before releasing it.
        guard let current = try EditorDraftIO.status(lockName, in: folder),
            EditorDraftIO.Identity(current) == EditorDraftIO.Identity(held)
        else { return .running }
        guard info.st_uid == geteuid(), EditorDraftIO.isRegular(held), held.st_nlink == 1,
            held.st_uid == geteuid()
        else { return .unusable }
        let names = try EditorDraftIO.names(in: folder)
        guard names.allSatisfy(isKnown), let (kinds, id) = kinds(of: url.lastPathComponent) else {
            return .unusable
        }
        func operation(_ record: Record) -> WallpaperOperation {
            opened = []
            return WallpaperOperation(
                url: url, wallpapers: wallpapers, record: record, parent: parent, folder: folder,
                lock: lock)
        }
        guard names.contains(recordName) else {
            guard !names.contains(payloadName), !names.contains(discardName) else {
                return .unusable
            }
            return .bare(
                operation(
                    Record(
                        kind: kinds[0], id: id, folder: Identity(info), wallpaper: id, target: "")))
        }
        guard let file = try EditorDraftIO.status(recordName, in: folder),
            EditorDraftIO.isRegular(file), file.st_nlink == 1, file.st_uid == geteuid(),
            file.st_size <= recordLimit
        else { return .unusable }
        let data = try EditorDraftIO.read(recordName, in: folder, limit: recordLimit)
        guard let record = try? JSONDecoder().decode(Record.self, from: data),
            record.format == Record.format, record.version == Record.version,
            kinds.contains(record.kind), record.id == id, record.folder == Identity(info),
            let area = try? split(record.target).area, !record.kind.isInsideWSS || area == "WSS",
            record.kind != .removing || record.content != nil,
            !(names.contains(payloadName) && names.contains(discardName))
        else { return .unusable }
        return .ready(operation(record))
    }
    static func kinds(of name: String) -> (kinds: [Kind], id: UUID)? {
        for kinds: [Kind] in [[.importing], [.removing], [.saving, .replacing]]
        where name.hasPrefix(kinds[0].prefix) {
            let text = String(name.dropFirst(kinds[0].prefix.count))
            guard let id = UUID(uuidString: text), id.uuidString == text else { return nil }
            return (kinds, id)
        }
        return nil
    }
    func holds(_ name: String) throws -> Bool {
        try EditorDraftIO.status(name, in: folder) != nil
    }
}
