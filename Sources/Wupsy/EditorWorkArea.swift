import Darwin
import Foundation

/// The one temporary folder of this process for everything editors stage: resource
/// generations and the projects of wallpapers that were never saved.
///
/// `wupsy-work-<UUID>` contains `owner.json`, whose `flock` this process holds until it ends.
/// Its first line proves which folder it belongs to. Every further line names a file of a
/// temporary project before that file is created, because those names are not fixed.
/// Created with the first staged file. Contract: docs/WSS-RESOURCE-CLEANUP.md.
final class EditorWorkArea: @unchecked Sendable {
    static let shared = EditorWorkArea { ProductPaths.current.existingTemporaryRoot() }

    static let prefix = "wupsy-work-"
    static let ownerName = "owner.json"

    /// Points at which tests end the process.
    enum Step: String, CaseIterable {
        case folderCreated, ownerCreated, ownerPartlyWritten, ownerWritten
        case generationCreated, draftFileRecorded
        case entryRemoved, contentRemoved, ownerRemoved
    }
    /// Only set by tests, before anything is staged.
    nonisolated(unsafe) static var hook: (@Sendable (Step) -> Void)?
    fileprivate static func step(_ step: Step) { hook?(step) }

    fileprivate struct Owner: Codable {
        static let format = "wupsy-editor-work"
        var format = Owner.format
        var version = 1
        let id: UUID
        let folder: WallpaperOperation.Identity
    }
    fileprivate struct DraftFile: Codable {
        let draft: String
        let path: String
    }

    /// Holds the lock as long as it exists.
    private final class Place: @unchecked Sendable {
        let url: URL
        private let owner: Int32
        private let folder: EditorDraftIO.Identity
        private let file: EditorDraftIO.Identity

        init(below root: URL) throws {
            let id = UUID()
            let name = EditorWorkArea.prefix + id.uuidString
            let parent = try WSSAssetIO.directory(root)
            defer { Darwin.close(parent) }
            guard mkdirat(parent, name, 0o700) == 0 else {
                throw WSSResourceExhaustion.or(WSSImageImportError.storage)
            }
            EditorWorkArea.step(.folderCreated)
            var opened: [Int32] = []
            do {
                let folder = openat(parent, name, EditorDraftIO.directoryFlags)
                guard folder >= 0 else {
                    throw WSSResourceExhaustion.or(WSSImageImportError.storage)
                }
                opened.append(folder)
                // Waits for the moment in which another process finds the file still empty.
                let owner = openat(
                    folder, EditorWorkArea.ownerName,
                    O_RDWR | O_APPEND | O_CREAT | O_EXCL | O_EXLOCK | O_NOFOLLOW | O_CLOEXEC,
                    mode_t(0o600))
                guard owner >= 0 else {
                    throw WSSResourceExhaustion.or(WSSImageImportError.storage)
                }
                opened.append(owner)
                EditorWorkArea.step(.ownerCreated)
                var info = stat()
                guard fstat(folder, &info) == 0 else { throw WSSImageImportError.storage }
                var line = try JSONEncoder().encode(Owner(id: id, folder: .init(info)))
                line.append(0x0A)
                let half = line.count / 2
                try Self.write(line[..<half], to: owner)
                EditorWorkArea.step(.ownerPartlyWritten)
                try Self.write(line[half...], to: owner)
                EditorWorkArea.step(.ownerWritten)
                self.folder = .init(info)
                file = try .init(owner)
                self.owner = owner
                url = root.appendingPathComponent(name, isDirectory: true)
                Darwin.close(folder)
            } catch {
                if let folder = opened.first {
                    if opened.count == 2 { unlinkat(folder, EditorWorkArea.ownerName, 0) }
                    for descriptor in opened.reversed() { Darwin.close(descriptor) }
                }
                unlinkat(parent, name, AT_REMOVEDIR)
                throw error
            }
        }
        deinit { Darwin.close(owner) }

        private static func write(_ bytes: Data, to file: Int32) throws {
            let count = bytes.withUnsafeBytes { Darwin.write(file, $0.baseAddress, $0.count) }
            guard count == bytes.count else {
                throw count < 0
                    ? WSSResourceExhaustion.or(WSSImageImportError.storage)
                    : WSSResourceExhaustion(code: ENOSPC)
            }
        }
        /// Folder and proof are still where this process put them.
        var isIntact: Bool {
            var info = stat()
            guard lstat(url.path, &info) == 0, EditorDraftIO.Identity(info) == folder,
                lstat(url.appendingPathComponent(EditorWorkArea.ownerName).path, &info) == 0
            else { return false }
            return EditorDraftIO.Identity(info) == file
        }
        func record(_ entry: DraftFile) throws {
            var info = stat()
            guard fstat(owner, &info) == 0 else { throw WSSImageImportError.storage }
            var line = try JSONEncoder().encode(entry)
            line.append(0x0A)
            do { try Self.write(line, to: owner) } catch {
                // Half a line would make every later one unreadable.
                ftruncate(owner, info.st_size)
                throw error
            }
            EditorWorkArea.step(.draftFileRecorded)
        }
        /// Only if nothing else is left in it.
        func removeIfEmpty() {
            guard isIntact, let folder = try? WSSAssetIO.directory(url) else { return }
            defer { Darwin.close(folder) }
            guard (try? EditorDraftIO.names(in: folder)) == [EditorWorkArea.ownerName],
                unlinkat(folder, EditorWorkArea.ownerName, 0) == 0
            else { return }
            rmdir(url.path)
        }
    }

    private let root: () -> URL
    private let lock = NSLock()
    private var current: Place?
    /// Places that something else removed or changed. What they still hold stays locked.
    private var former: [Place] = []

    init(_ root: @escaping () -> URL) { self.root = root }

    private func place() throws -> Place {
        if let current {
            if current.isIntact { return current }
            former.append(current)
            self.current = nil
        }
        let new = try Place(below: root())
        current = new
        return new
    }
    /// A new private folder for one generation.
    func makeGenerationFolder() throws -> URL {
        lock.lock()
        defer { lock.unlock() }
        var template = Array(
            try place().url.appendingPathComponent(ProductIdentity.editorTemporaryTemplate)
                .path.utf8CString)
        guard let name = mkdtemp(&template) else {
            throw WSSResourceExhaustion.or(WSSImageImportError.storage)
        }
        let folder = URL(fileURLWithPath: String(cString: name))
        Self.step(.generationCreated)
        return folder
    }
    /// A new folder for the project of a wallpaper that was never saved.
    func makeDraftStaging() throws -> WSSSaveAsStaging {
        lock.lock()
        defer { lock.unlock() }
        let place = try place()
        let id = UUID().uuidString
        return try WSSSaveAsStaging(parent: place.url, draft: id) { [self] path in
            lock.lock()
            defer { lock.unlock() }
            try place.record(DraftFile(draft: id, path: path))
        }
    }
    /// At the very end of a regular quit. Whatever is still in use stays, with its proof, for
    /// the next start.
    func release() {
        lock.lock()
        defer { lock.unlock() }
        for place in former + [current].compactMap({ $0 }) { place.removeIfEmpty() }
    }
}

/// Removes the work areas of processes that ended without doing so. Runs once per app start,
/// in the background. Without proof of ownership everything stays.
enum EditorWorkAreaRecovery {
    enum Reason: String, Equatable {
        /// Its process still runs.
        case running
        /// No valid proof, or not the folder it was written for.
        case unproven
        /// Contains something Wupsy did not put there. The rest is gone, the proof stays.
        case foreign
        case storage
    }
    struct Report: Equatable {
        var removed: [String] = []
        var kept: [String: Reason] = [:]
    }
    private struct Kept: Error { let reason: Reason }
    private static let ownerLimit = 16 * 1024 * 1024

    static func cleanUp(below root: URL) -> Report {
        var report = Report()
        guard let parent = try? WSSAssetIO.directory(root) else { return report }
        defer { Darwin.close(parent) }
        for name in (try? EditorDraftIO.names(in: parent)) ?? [] {
            guard let id = uuid(name, after: EditorWorkArea.prefix) else { continue }
            do {
                try remove(name, id, in: parent)
                report.removed.append(name)
            } catch {
                report.kept[name] = (error as? Kept)?.reason ?? .storage
            }
        }
        return report
    }
    private static func uuid(_ name: String, after prefix: String) -> UUID? {
        guard name.hasPrefix(prefix) else { return nil }
        let text = String(name.dropFirst(prefix.count))
        guard let id = UUID(uuidString: text), id.uuidString == text else { return nil }
        return id
    }
    private static func remove(_ name: String, _ id: UUID, in parent: Int32) throws {
        let folder = openat(parent, name, EditorDraftIO.directoryFlags)
        guard folder >= 0 else {
            throw Kept(reason: [ENOTDIR, ELOOP].contains(errno) ? .unproven : .storage)
        }
        defer { Darwin.close(folder) }
        var outer = stat()
        var info = stat()
        guard fstat(parent, &outer) == 0, fstat(folder, &info) == 0 else {
            throw Kept(reason: .storage)
        }
        guard info.st_uid == geteuid(), info.st_dev == outer.st_dev, info.st_mode & 0o022 == 0
        else { throw Kept(reason: .unproven) }
        guard let proof = try EditorDraftIO.status(EditorWorkArea.ownerName, in: folder),
            EditorDraftIO.isRegular(proof)
        else { throw Kept(reason: .unproven) }
        let owner = openat(
            folder, EditorWorkArea.ownerName, EditorDraftIO.fileFlags | O_EXLOCK)
        guard owner >= 0 else {
            switch errno {
            case EWOULDBLOCK: throw Kept(reason: .running)
            case ENOENT, ELOOP: throw Kept(reason: .unproven)
            default: throw Kept(reason: .storage)
            }
        }
        // Held until everything is gone, so that no second cleanup works on it.
        defer { Darwin.close(owner) }
        let files = try draftFiles(owner, id, folder: info)
        // Neither was exchanged before the lock was obtained.
        guard
            try EditorDraftIO.status(EditorWorkArea.ownerName, in: folder)
                .map(EditorDraftIO.Identity.init) == EditorDraftIO.Identity(owner),
            try EditorDraftIO.status(name, in: parent).map(EditorDraftIO.Identity.init)
                == EditorDraftIO.Identity(info)
        else { throw Kept(reason: .unproven) }

        var problem: Reason?
        for entry in try EditorDraftIO.names(in: folder) where entry != EditorWorkArea.ownerName {
            do { try removeEntry(entry, in: folder, files) } catch {
                let reason = (error as? Kept)?.reason ?? .storage
                problem = problem == .foreign ? .foreign : reason
            }
        }
        if let problem { throw Kept(reason: problem) }
        guard try EditorDraftIO.names(in: folder) == [EditorWorkArea.ownerName] else {
            throw Kept(reason: .foreign)
        }
        EditorWorkArea.step(.contentRemoved)
        guard unlinkat(folder, EditorWorkArea.ownerName, 0) == 0 else {
            throw Kept(reason: .storage)
        }
        EditorWorkArea.step(.ownerRemoved)
        guard try EditorDraftIO.removeDirectory(name, in: parent) else {
            throw Kept(reason: .foreign)
        }
    }
    /// The recorded files of every temporary project, if the proof belongs to this folder.
    private static func draftFiles(_ owner: Int32, _ id: UUID, folder: stat) throws
        -> [String: Set<String>]
    {
        var info = stat()
        guard fstat(owner, &info) == 0 else { throw Kept(reason: .storage) }
        guard isOwn(info), info.st_size <= ownerLimit else { throw Kept(reason: .unproven) }
        let bytes: Data
        do { bytes = try WSSAssetIO.read(owner, limit: ownerLimit) } catch {
            throw Kept(reason: .storage)
        }
        // The process may have ended within the last line. Its file does not exist then.
        let lines = bytes.split(separator: 0x0A, omittingEmptySubsequences: false).dropLast()
        let decoder = JSONDecoder()
        guard let first = lines.first,
            let proof = try? decoder.decode(EditorWorkArea.Owner.self, from: first),
            proof.format == EditorWorkArea.Owner.format, proof.version == 1, proof.id == id,
            proof.folder == .init(folder)
        else { throw Kept(reason: .unproven) }
        var result: [String: Set<String>] = [:]
        for line in lines.dropFirst() {
            guard let file = try? decoder.decode(EditorWorkArea.DraftFile.self, from: line) else {
                throw Kept(reason: .unproven)
            }
            result[file.draft, default: []].insert(file.path)
        }
        return result
    }
    /// A regular file of this user without a second name.
    private static func isOwn(_ info: stat) -> Bool {
        EditorDraftIO.isRegular(info) && info.st_uid == geteuid() && info.st_nlink == 1
    }
    private static func isGeneration(_ name: String) -> Bool {
        let template = ProductIdentity.editorTemporaryTemplate
        let prefix = template.prefix { $0 != "X" }
        return name.hasPrefix(prefix) && name.utf8.count == template.utf8.count
            && name.dropFirst(prefix.count).utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
            }
    }
    private static func removeEntry(
        _ name: String, in area: Int32, _ files: [String: Set<String>]
    ) throws {
        if isGeneration(name) {
            try removeFolder(name, in: area, "", WSSEditorAssetGeneration.stagingNames)
        } else if let id = uuid(name, after: ProductIdentity.draftPrefix) {
            try removeFolder(name, in: area, "", files[id.uuidString] ?? [])
        } else {
            throw Kept(reason: .foreign)
        }
    }
    /// Removes the known files and the folders that lead to them. Links are never followed
    /// and never removed.
    private static func removeFolder(
        _ name: String, in parent: Int32, _ path: String, _ files: Set<String>
    ) throws {
        guard let info = try EditorDraftIO.status(name, in: parent) else { return }
        var outer = stat()
        guard fstat(parent, &outer) == 0 else { throw Kept(reason: .storage) }
        guard EditorDraftIO.isDirectory(info), info.st_uid == geteuid(),
            info.st_dev == outer.st_dev
        else { throw Kept(reason: .foreign) }
        let folder = openat(parent, name, EditorDraftIO.directoryFlags)
        guard folder >= 0 else { throw Kept(reason: .storage) }
        defer { Darwin.close(folder) }
        guard try EditorDraftIO.Identity(folder) == EditorDraftIO.Identity(info) else {
            throw Kept(reason: .foreign)
        }
        var problem: Reason?
        for child in try EditorDraftIO.names(in: folder) {
            let childPath = path + child
            do {
                if files.contains(childPath) {
                    guard let info = try EditorDraftIO.status(child, in: folder) else { continue }
                    guard isOwn(info) else { throw Kept(reason: .foreign) }
                    guard unlinkat(folder, child, 0) == 0 || errno == ENOENT else {
                        throw Kept(reason: .storage)
                    }
                    EditorWorkArea.step(.entryRemoved)
                } else if files.contains(where: { $0.hasPrefix(childPath + "/") }) {
                    try removeFolder(child, in: folder, childPath + "/", files)
                } else {
                    throw Kept(reason: .foreign)
                }
            } catch {
                let reason = (error as? Kept)?.reason ?? .storage
                problem = problem == .foreign ? .foreign : reason
            }
        }
        if let problem { throw Kept(reason: problem) }
        guard try EditorDraftIO.removeDirectory(name, in: parent) else {
            throw Kept(reason: .foreign)
        }
        EditorWorkArea.step(.entryRemoved)
    }
}
