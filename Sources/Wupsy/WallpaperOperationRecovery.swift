import Darwin
import Foundation

/// Finishes or reverts what an interrupted import, first save, removal or regular save left
/// in the library folder. Runs once per app start, which is also the only way out of a
/// library restore.
///
/// Never throws and never guesses: without a readable library, without proof of ownership
/// and with any contradiction everything stays. Contract: docs/WSS-RESOURCE-CLEANUP.md.
enum WallpaperOperationRecovery {
    enum Reason: String, Equatable {
        /// An operation in this or another process still works on it.
        case running
        /// Not proven to be Wupsy's, or not exactly what the record describes.
        case unproven
        /// From before the records, and not proven to be older than the last system start.
        case recent
        case unreadableLibrary, contradiction, occupied
        case storage
        /// A deletion, which waits until the app has started.
        case later
    }
    struct Report: Equatable {
        /// Wallpapers whose interrupted removal was undone, as `Media/Name`.
        var restored: [String] = []
        /// Names of the records and temporary files that are gone.
        var finished: [String] = []
        var kept: [String: Reason] = [:]
        /// Nothing was examined.
        var skipped = false
    }

    /// Before the library is read: only undoes interrupted removals, so that no wallpaper
    /// is loaded without its folder. Without a leftover it lists one folder.
    static func restoreRemovals(context: WupsyLaunchContext) -> Report {
        run(context, onlyRemovals: true)
    }
    /// Everything else, away from the start. Must not run on the main thread.
    static func cleanUp(
        context: WupsyLaunchContext, systemStart: Date? = systemStart()
    ) -> Report {
        var report = run(context, onlyRemovals: false, systemStart: systemStart)
        guard !report.skipped else { return report }
        removeTemporaryFiles(context, &report)
        return report
    }

    // MARK: Records

    /// Library entries as stored. Nothing is resolved, so a missing folder is no obstacle.
    private struct Library {
        let items: [Wallpaper]
        init?(_ root: URL) {
            guard (try? LibraryMetadataRecovery.requireReadable(root: root)) != nil,
                let support = try? WSSAssetIO.directory(root)
            else { return nil }
            defer { Darwin.close(support) }
            let file = openat(support, "library.json", EditorDraftIO.fileFlags)
            guard file >= 0 else { return nil }
            defer { Darwin.close(file) }
            guard let data = try? WSSAssetIO.read(file, limit: LibraryBackupLimits.manifest),
                let items = try? JSONDecoder().decode([Wallpaper].self, from: data)
            else { return nil }
            self.items = items
        }
        private static func key(_ directory: String) -> String {
            directory.precomposedStringWithCanonicalMapping.lowercased()
        }
        enum Entry {
            case present, absent, contradictory
            /// The target belongs to another wallpaper. Normal for a copy that never got
            /// there, because its final name is chosen last.
            case taken
        }
        /// Whether the library has exactly this wallpaper in exactly this folder.
        func entry(for record: WallpaperOperation.Record, below wallpapers: URL) -> Entry {
            let same = items.filter { $0.id == record.wallpaper }
            let there = items.filter {
                $0.managed.map { Self.key($0.directory) } == Self.key(record.target)
            }
            if same.count == 1, there.count == 1, same[0].managed?.directory == record.target,
                there[0].id == record.wallpaper
            {
                return .present
            }
            // A replaced picture is the only case in which the wallpaper itself is older.
            guard same.isEmpty || (record.kind == .replacing && same.count == 1) else {
                return .contradictory
            }
            guard there.isEmpty else {
                return record.kind == .removing || there.contains { $0.id == record.wallpaper }
                    ? .contradictory : .taken
            }
            // The volume decides what is one name, not this comparison.
            var target = stat()
            guard lstat(wallpapers.appendingPathComponent(record.target).path, &target) == 0
            else { return errno == ENOENT ? .absent : .contradictory }
            for directory in items.compactMap({ $0.managed?.directory }) {
                var info = stat()
                if stat(wallpapers.appendingPathComponent(directory).path, &info) == 0,
                    info.st_ino == target.st_ino, info.st_dev == target.st_dev
                {
                    return .contradictory
                }
            }
            return .absent
        }
    }

    private static func run(
        _ context: WupsyLaunchContext, onlyRemovals: Bool, systemStart: Date? = nil
    ) -> Report {
        var report = Report()
        let root = context.supportRoot
        let wallpapers = root.appendingPathComponent("Wallpapers", isDirectory: true)
        // Without a leftover nothing is locked, read or created.
        var found = leftovers(in: wallpapers, onlyRemovals: onlyRemovals)
        if !onlyRemovals { found += leftovers(in: wallpapers.appendingPathComponent("WSS")) }
        guard !found.isEmpty else { return report }
        report.skipped = true
        // Excludes a backup in this process and a library restore in any other.
        guard let lease = try? LibraryMutationBarrier.shared.mutation() else { return report }
        defer { withExtendedLifetime(lease) {} }
        guard let transaction = try? RestoreTransactionIO(root: root) else { return report }
        defer { withExtendedLifetime(transaction) {} }
        guard (try? WupsyStartup.needsRecovery(context)) == false else { return report }
        report.skipped = false

        var unmarked: [URL] = []
        for url in found {
            let name = url.lastPathComponent
            do {
                guard try isRecord(url) else {
                    unmarked.append(url)
                    continue
                }
                switch try WallpaperOperation.open(url, below: wallpapers) {
                case .running: report.kept[name] = .running
                case .unusable: report.kept[name] = .unproven
                case .bare(let operation):
                    if onlyRemovals {
                        report.kept[name] = .later
                    } else {
                        try operation.finish()
                        report.finished.append(name)
                    }
                case .ready(let operation):
                    // Only now: the ended operation can no longer change its entry.
                    guard let library = Library(root) else {
                        report.kept[name] = .unreadableLibrary
                        continue
                    }
                    let entry = library.entry(for: operation.record, below: wallpapers)
                    if let reason = try settle(
                        operation, entry, storage: root.appendingPathComponent("library.json"),
                        onlyRemovals: onlyRemovals, &report)
                    {
                        report.kept[name] = reason
                    } else {
                        report.finished.append(name)
                    }
                }
            } catch {
                report.kept[name] =
                    (error as? EditorDraftError) == .ownershipLost ? .unproven : .storage
            }
        }
        restoreUnmarkedRemoval(unmarked, wallpapers, root, &report)
        if !onlyRemovals {
            for url in unmarked where report.kept[url.lastPathComponent] == nil {
                removeUnmarked(url, systemStart, &report)
            }
        }
        return report
    }

    /// Nil if the record is gone, otherwise why it stays.
    private static func settle(
        _ operation: WallpaperOperation, _ entry: Library.Entry, storage: URL,
        onlyRemovals: Bool, _ report: inout Report
    ) throws -> Reason? {
        let hasPayload = try operation.holds(WallpaperOperation.payloadName)
        let hasDiscard = try operation.holds(WallpaperOperation.discardName)
        guard entry != .contradictory else { return .contradiction }
        guard operation.record.kind == .removing else {
            if entry == .present {
                // The result is complete and in the library. Only the record is left over.
                guard !hasPayload, !hasDiscard else { return .contradiction }
                try operation.finish()
                return nil
            }
            // Another folder at the target is not from this operation and does not matter.
            // Its own folder must not be in use under any entry.
            if entry == .taken, try operation.target() == .own { return .contradiction }
            try operation.dispose()
            return nil
        }
        switch entry {
        case .present:
            // The removal did not happen. This may be the only copy.
            guard !hasDiscard else { return .contradiction }
            switch try operation.target() {
            case .own:
                guard !hasPayload else { return .contradiction }
            case .foreign: return hasPayload ? .occupied : .contradiction
            case .missing:
                guard hasPayload else { return .contradiction }
                try operation.putBack()
                report.restored.append(operation.record.target)
            }
            try operation.finish()
            return nil
        case .absent:
            // An entry that is gone but whose folder never moved is no removal of ours.
            if try operation.target() == .own { return .contradiction }
            if onlyRemovals { return .later }
            try WallpaperOperation.settle(storage)
            try operation.dispose()
            return nil
        case .contradictory, .taken: return .contradiction
        }
    }

    /// Folders with an exact Wupsy name, directly in `folder`.
    private static func leftovers(in folder: URL, onlyRemovals: Bool = false) -> [URL] {
        guard let directory = try? WSSAssetIO.directory(folder) else { return [] }
        defer { Darwin.close(directory) }
        let isWSS = folder.lastPathComponent == "WSS"
        return ((try? EditorDraftIO.names(in: directory)) ?? []).filter { name in
            guard name.hasPrefix("."), let kinds = WallpaperOperation.kinds(of: name)?.kinds,
                kinds[0].isInsideWSS == isWSS, !onlyRemovals || kinds[0] == .removing,
                let info = try? EditorDraftIO.status(name, in: directory)
            else { return false }
            return EditorDraftIO.isDirectory(info) && info.st_uid == geteuid()
        }.map { folder.appendingPathComponent($0, isDirectory: true) }
    }
    private static func isRecord(_ url: URL) throws -> Bool {
        let folder = try open(url)
        defer { Darwin.close(folder) }
        return try EditorDraftIO.status(WallpaperOperation.lockName, in: folder) != nil
            || EditorDraftIO.status(WallpaperOperation.recordName, in: folder) != nil
    }
    private static func open(_ url: URL) throws -> Int32 {
        do { return try WSSAssetIO.directory(url) } catch {
            throw EditorDraftIO.failure("open leftover", error)
        }
    }

    // MARK: Leftovers of earlier versions

    /// A removal by an earlier version left the wallpaper folder itself under a hidden name.
    /// It returns only if exactly one entry misses its folder and exactly one folder fits.
    private static func restoreUnmarkedRemoval(
        _ unmarked: [URL], _ wallpapers: URL, _ root: URL, _ report: inout Report
    ) {
        let folders = unmarked.filter {
            $0.lastPathComponent.hasPrefix(WallpaperOperation.removePrefix)
        }
        guard !folders.isEmpty else { return }
        // A recorded removal that is still open may explain the missing folder.
        let open = report.kept.contains {
            $0.key.hasPrefix(WallpaperOperation.removePrefix) && $0.value != .later
        }
        guard !open, let library = Library(root) else {
            for url in folders {
                report.kept[url.lastPathComponent] = open ? .contradiction : .unreadableLibrary
            }
            return
        }
        var missing: [ManagedWallpaperLocation] = []
        for item in library.items {
            guard let managed = item.managed,
                (try? WallpaperOperation.split(managed.directory)) != nil
            else { continue }
            if WallpaperOperation.isFree(managed.directory, below: wallpapers) {
                missing.append(managed)
            }
        }
        let fitting =
            missing.count == 1 ? folders.filter { fits($0, missing[0], wallpapers) } : []
        for url in folders {
            guard fitting == [url] else {
                if !isEmpty(url) { report.kept[url.lastPathComponent] = .unproven }
                continue
            }
            do {
                try putBack(url, missing[0], wallpapers)
                report.restored.append(missing[0].directory)
                report.finished.append(url.lastPathComponent)
            } catch { report.kept[url.lastPathComponent] = .storage }
        }
    }
    private static func isEmpty(_ url: URL) -> Bool {
        guard let folder = try? open(url) else { return false }
        defer { Darwin.close(folder) }
        return
            (try? EditorDraftIO.names(in: folder).allSatisfy {
                $0 == WallpaperOperation.finderFile
            }) == true
    }
    private static func fits(
        _ url: URL, _ location: ManagedWallpaperLocation, _ wallpapers: URL
    ) -> Bool {
        func isFile(_ path: String) -> Bool {
            guard let file = try? EditorDraftIO.openFile(path, below: url) else { return false }
            defer { Darwin.close(file) }
            var info = stat()
            return fstat(file, &info) == 0 && EditorDraftIO.isRegular(info)
        }
        guard isFile(location.entry) else { return false }
        guard location.directory.hasPrefix("WSS/") else { return true }
        guard
            let data = try? WSSAssetIO.read(
                root: url, path: location.entry, limit: WSSSceneDocumentV1.byteLimit),
            let document = try? WSSSceneDocumentV1.decode(data: data)
        else { return false }
        return document.referencedPaths.allSatisfy(isFile)
    }
    private static func putBack(
        _ url: URL, _ location: ManagedWallpaperLocation, _ wallpapers: URL
    ) throws {
        let (area, name) = try WallpaperOperation.split(location.directory)
        let old = try open(wallpapers)
        defer { Darwin.close(old) }
        let new = try open(wallpapers.appendingPathComponent(area))
        defer { Darwin.close(new) }
        guard renameatx_np(old, url.lastPathComponent, new, name, UInt32(RENAME_EXCL)) == 0
        else { throw EditorDraftIO.failure("move") }
        try WallpaperOperation.step(.returned)
        try EditorDraftIO.flush(old)
        try EditorDraftIO.flushCompletely(new)
    }

    /// An unfinished import of an earlier version, or a folder without any content. Without
    /// a record only a system restart proves that no process works in it any more.
    private static func removeUnmarked(
        _ url: URL, _ systemStart: Date?, _ report: inout Report
    ) {
        let name = url.lastPathComponent
        do {
            let folder = try open(url)
            defer { Darwin.close(folder) }
            var info = stat()
            guard fstat(folder, &info) == 0 else { throw EditorDraftIO.failure("inspect") }
            let names = try EditorDraftIO.names(in: folder).filter {
                $0 != WallpaperOperation.finderFile
            }
            let copy = [WallpaperOperation.payloadName, WallpaperOperation.discardName]
            guard info.st_uid == geteuid(), info.st_mode & 0o777 == 0o700,
                names.isEmpty
                    || (name.hasPrefix(WallpaperOperation.importPrefix) && names.count == 1
                        && copy.contains(names[0]))
            else {
                report.kept[name] = .unproven
                return
            }
            for entry in names {
                guard let status = try EditorDraftIO.status(entry, in: folder),
                    EditorDraftIO.isDirectory(status), status.st_uid == geteuid()
                else {
                    report.kept[name] = .unproven
                    return
                }
            }
            guard isOlder(info, than: systemStart) else {
                report.kept[name] = .recent
                return
            }
            guard flock(folder, LOCK_EX | LOCK_NB) == 0 else {
                report.kept[name] = .running
                return
            }
            for entry in names { try WallpaperOperation.removeTree(entry, in: folder) }
            try EditorDraftIO.removeFile(WallpaperOperation.finderFile, in: folder)
            let parent = try open(url.deletingLastPathComponent())
            defer { Darwin.close(parent) }
            guard try EditorDraftIO.removeDirectory(name, in: parent) else {
                report.kept[name] = .unproven
                return
            }
            report.finished.append(name)
        } catch { report.kept[name] = .storage }
    }
    /// The date of creation, with an hour in reserve because both dates follow the clock.
    static func isOlder(_ info: stat, than systemStart: Date?) -> Bool {
        guard let systemStart, info.st_birthtimespec.tv_sec > 0 else { return false }
        return Double(info.st_birthtimespec.tv_sec) < systemStart.timeIntervalSince1970 - 3600
    }
    static func systemStart() -> Date? {
        var time = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0, time.tv_sec > 0 else {
            return nil
        }
        return Date(timeIntervalSince1970: Double(time.tv_sec))
    }

    // MARK: Temporary files of a regular save

    private static func removeTemporaryFiles(
        _ context: WupsyLaunchContext, _ report: inout Report
    ) {
        guard let lease = try? LibraryMutationBarrier.shared.mutation() else { return }
        defer { withExtendedLifetime(lease) {} }
        // Only in wallpapers the library knows. A folder without an entry is not touched.
        guard let library = Library(context.supportRoot) else { return }
        let wallpapers = context.supportRoot.appendingPathComponent("Wallpapers")
        for item in library.items where item.sceneSource == .nativeWSS {
            guard let directory = item.managed?.directory, directory.hasPrefix("WSS/"),
                (try? WallpaperOperation.split(directory)) != nil,
                let folder = try? open(wallpapers.appendingPathComponent(directory))
            else { continue }
            defer { Darwin.close(folder) }
            removeTemporaryFiles(in: folder, directory + "/", 0, &report)
        }
    }
    private static func removeTemporaryFiles(
        in folder: Int32, _ prefix: String, _ depth: Int, _ report: inout Report
    ) {
        guard depth <= 32, let names = try? EditorDraftIO.names(in: folder) else { return }
        for name in names {
            guard let info = try? EditorDraftIO.status(name, in: folder) else { continue }
            if EditorDraftIO.isDirectory(info) {
                let child = openat(folder, name, EditorDraftIO.directoryFlags)
                guard child >= 0 else { continue }
                defer { Darwin.close(child) }
                removeTemporaryFiles(in: child, prefix + name + "/", depth + 1, &report)
            } else if WSSTemporaryFile.isKnown(name) {
                switch WSSTemporaryFile.remove(name, in: folder) {
                case nil: report.finished.append(prefix + name)
                case let reason?: report.kept[prefix + name] = reason
                }
            }
        }
    }
}

/// Marks the temporary file of a regular save as Wupsy's while it is written.
///
/// The mark is an extended attribute with the file's own name and identity. It ends with the
/// save, and a file that was published under another name no longer matches it. The lock is
/// held until this object ends.
final class WSSTemporaryFile {
    private struct Mark: Codable, Equatable {
        var format = "wupsy-temporary-file"
        var version = 1
        let name: String
        /// No date: preserving the attributes of the old manifest changes it.
        let inode: UInt64
    }
    static let attribute = "com.wirdschonsoftware.wupsy.temporary"
    static let assetPrefix = ".wss-asset-"
    static let manifestPrefix = ".wss-save-"
    static let manifestSuffix = ".tmp"
    private let file: Int32

    static func assetName() -> String { assetPrefix + UUID().uuidString }
    static func manifestName() -> String { manifestPrefix + UUID().uuidString + manifestSuffix }
    static func isKnown(_ name: String) -> Bool {
        var text = Substring(name)
        if name.hasPrefix(assetPrefix) {
            text = text.dropFirst(assetPrefix.count)
        } else if name.hasPrefix(manifestPrefix), name.hasSuffix(manifestSuffix) {
            text = text.dropFirst(manifestPrefix.count).dropLast(manifestSuffix.count)
        } else {
            return false
        }
        return UUID(uuidString: String(text))?.uuidString == String(text)
    }

    /// Nil if the volume has no locks or attributes. The save does not depend on it; only
    /// an interruption would then leave the file for good.
    init?(_ name: String, in folder: Int32) {
        let file = openat(folder, name, EditorDraftIO.fileFlags)
        guard file >= 0 else { return nil }
        self.file = file
        var info = stat()
        // A clone may be write-protected like its source, which also protects attributes.
        guard flock(file, LOCK_EX | LOCK_NB) == 0, fchmod(file, 0o600) == 0,
            fstat(file, &info) == 0,
            let data = try? JSONEncoder().encode(Mark(name: name, inode: UInt64(info.st_ino))),
            data.withUnsafeBytes({ fsetxattr(file, Self.attribute, $0.baseAddress, $0.count, 0, 0) }
            )
                == 0
        else { return nil }
    }
    deinit { Darwin.close(file) }
    /// After publication. Failure is harmless, the mark no longer fits any name.
    func clear() {
        var info = stat()
        guard fremovexattr(file, Self.attribute, 0) != 0, errno == EACCES || errno == EPERM,
            fstat(file, &info) == 0, fchmod(file, 0o600) == 0
        else { return }
        fremovexattr(file, Self.attribute, 0)
        fchmod(file, info.st_mode & 0o777)
    }

    /// Nil if the file is gone, otherwise why it stays.
    static func remove(_ name: String, in folder: Int32) -> WallpaperOperationRecovery.Reason? {
        let file = openat(folder, name, EditorDraftIO.fileFlags)
        guard file >= 0 else { return .storage }
        defer { Darwin.close(file) }
        var info = stat()
        guard fstat(file, &info) == 0 else { return .storage }
        guard flock(file, LOCK_EX | LOCK_NB) == 0 else { return .running }
        var bytes = [UInt8](repeating: 0, count: 1024)
        let count = fgetxattr(file, attribute, &bytes, bytes.count, 0, 0)
        guard EditorDraftIO.isRegular(info), info.st_uid == geteuid(), count > 0,
            let mark = try? JSONDecoder().decode(Mark.self, from: Data(bytes[..<count])),
            mark == Mark(name: name, inode: UInt64(info.st_ino)),
            let current = try? EditorDraftIO.status(name, in: folder),
            EditorDraftIO.Identity(current) == EditorDraftIO.Identity(info)
        else { return .unproven }
        return unlinkat(folder, name, 0) == 0 ? nil : .storage
    }
}
