import Darwin
import Foundation

/// Removes files of a saved wallpaper that its manifest no longer uses.
///
/// Ownership comes from the manifest that named a file before, never from its name alone.
/// Every doubt and every failure keeps the file. Contract: docs/WSS-RESOURCE-CLEANUP.md.
enum WSSResourceCleanup {
    /// One file the editor session no longer needs in the wallpaper folder.
    struct Candidate {
        let content: WSSContentFingerprint
        /// The file seen or published under this name. Another one is never removed.
        let inode: UInt64
        /// Without a copy in the session, the file stays until the editor closes.
        let generation: WSSImageGeneration?
        func withoutGeneration() -> Self {
            Self(content: content, inode: inode, generation: nil)
        }
    }
    struct Request {
        var candidates: [String: Candidate]
        /// Files only the wallpaper folder has and the session may still need.
        var reserved: Set<String> = []
        /// Also looks once for unused files with an exact Wupsy name.
        var includesLeftovers = true
        /// The editor is closed: Undo needs no file any more.
        var isFinal = false
        let lock: WSSProjectLock?
    }
    struct Result {
        var removed: Set<String> = []
        var remaining: [String: Candidate] = [:]
        /// The folder was in use, so older files were not looked for.
        var leftoversPending = false
        static func nothing(_ request: Request) -> Self {
            Self(
                remaining: request.candidates, leftoversPending: request.includesLeftovers)
        }
    }
    enum Step: Equatable {
        case locked
        case beforeRemoval(String)
        case afterRemoval(String)
    }
    typealias Hook = (Step) throws -> Void

    private struct File: Hashable {
        let device: dev_t
        let inode: ino_t
        init(_ info: stat) {
            device = info.st_dev
            inode = info.st_ino
        }
    }

    /// Call while no other mutation of the library runs. `verify` proves that the library
    /// still has this wallpaper in this folder.
    static func run(
        _ request: Request, basis: WSSProjectDiskBasis, verify: () throws -> Void,
        hook: Hook? = nil
    ) -> Result {
        guard !request.candidates.isEmpty || request.includesLeftovers, let lock = request.lock
        else { return .nothing(request) }
        let result = try? lock.exclusively { root -> Result in
            try remove(request, basis: basis, root: root, verify: verify, hook: hook)
        }
        return (result ?? nil) ?? .nothing(request)
    }

    private static func remove(
        _ request: Request, basis: WSSProjectDiskBasis, root: Int32, verify: () throws -> Void,
        hook: Hook?
    ) throws -> Result {
        // The new manifest must have reached the drive before an old file goes.
        try EditorDraftIO.flushCompletely(root)
        var info = stat()
        guard fstat(root, &info) == 0, info.st_uid == geteuid(),
            UInt64(info.st_dev) == basis.identity.device,
            UInt64(info.st_ino) == basis.identity.inode
        else { throw WSSSaveError.targetDisappeared }
        try verify()
        let bytes = try EditorDraftIO.read(
            "scene.wss.json", in: root, limit: WSSSceneDocumentV1.byteLimit)
        guard WSSContentFingerprint(bytes) == basis.manifest else {
            throw WSSSaveError.externalConflict
        }
        let referenced = try WSSSceneDocumentV1.decode(data: bytes).referencedPaths
        // Compared as files: two spellings can name the same one.
        var used: Set<File> = []
        for path in referenced.union(["scene.wss.json"]) {
            try withFolder(of: path, below: root) { folder, name in
                guard let info = try EditorDraftIO.status(name, in: folder) else {
                    throw WSSSaveError.externalConflict
                }
                used.insert(File(info))
            }
        }
        try hook?(.locked)
        var result = Result()
        for (path, candidate) in request.candidates.sorted(by: { $0.key < $1.key }) {
            guard !referenced.contains(path) else { continue }
            guard candidate.generation != nil || request.isFinal else {
                result.remaining[path] = candidate
                continue
            }
            do {
                let project = URL(fileURLWithPath: basis.identity.root)
                // Work that began before still finds the content.
                if let generation = candidate.generation {
                    WSSRemovedResources.shared.add(generation, path: path, project: project)
                }
                let gone = try withFolder(of: path, below: root) { folder, name in
                    try removeFile(
                        name, in: folder, path: path, used: used, hook: hook
                    ) { file, info in
                        guard UInt64(info.st_ino) == candidate.inode,
                            info.st_size == candidate.content.byteCount
                        else { return false }
                        return try EditorDraftIO.fingerprint(
                            of: file, expecting: candidate.content.byteCount)
                            == EditorDraftFingerprint(candidate.content)
                    }
                }
                if gone { result.removed.insert(path) }
            } catch { result.remaining[path] = candidate }
        }
        if request.includesLeftovers {
            let kept = Set(request.reserved.union(request.candidates.keys).map { $0.lowercased() })
            result.removed.formUnion(try leftovers(root: root, used: used, kept: kept, hook: hook))
        }
        return result
    }

    /// Unused files whose exact name only Wupsy creates, in the folder of this wallpaper.
    private static func leftovers(root: Int32, used: Set<File>, kept: Set<String>, hook: Hook?)
        throws -> Set<String>
    {
        let folder = openat(root, "assets", EditorDraftIO.directoryFlags)
        guard folder >= 0 else { return [] }
        defer { Darwin.close(folder) }
        var info = stat()
        guard fstat(folder, &info) == 0, info.st_uid == geteuid() else { return [] }
        var removed: Set<String> = []
        for name in try EditorDraftIO.names(in: folder) {
            let path = "assets/" + name
            guard let kind = WSSEditorAssetKind(generatedName: name), !kept.contains(path) else {
                continue
            }
            let gone = try? removeFile(
                name, in: folder, path: path, used: used, hook: hook,
                isExpected: { file, _ in
                    try WSSEditorAssetKind(contentOf: file) == kind
                })
            if gone == true { removed.insert(path) }
        }
        return removed
    }

    /// `false` for a file that is not ours to remove, or that is already gone. Throws for a
    /// file that may be removed later.
    private static func removeFile(
        _ name: String, in folder: Int32, path: String, used: Set<File>, hook: Hook?,
        isExpected: (Int32, stat) throws -> Bool
    ) throws -> Bool {
        let file = openat(folder, name, EditorDraftIO.fileFlags)
        guard file >= 0 else {
            if [ENOENT, ELOOP].contains(errno) { return false }
            throw EditorDraftIO.failure("open")
        }
        defer { Darwin.close(file) }
        var info = stat()
        guard fstat(file, &info) == 0 else { throw EditorDraftIO.failure("inspect") }
        guard EditorDraftIO.isRegular(info), info.st_uid == geteuid(), info.st_nlink == 1,
            !used.contains(File(info)), try isExpected(file, info)
        else { return false }
        try hook?(.beforeRemoval(path))
        guard let current = try EditorDraftIO.status(name, in: folder),
            EditorDraftIO.Stamp(current) == EditorDraftIO.Stamp(info), current.st_nlink == 1
        else { return false }
        guard unlinkat(folder, name, 0) == 0 else { throw EditorDraftIO.failure("remove") }
        try? hook?(.afterRemoval(path))
        return true
    }

    static func withFolder<T>(
        of path: String, below root: Int32, create: Bool = false,
        _ body: (Int32, String) throws -> T
    ) throws -> T {
        try WSSNativeAssets.validatePath(path)
        var parts = path.split(separator: "/").map(String.init)
        let name = parts.removeLast()
        var folder = openat(root, ".", EditorDraftIO.directoryFlags)
        guard folder >= 0 else { throw EditorDraftIO.failure("open project") }
        defer { Darwin.close(folder) }
        for part in parts {
            if create, mkdirat(folder, part, 0o755) != 0, errno != EEXIST {
                throw EditorDraftIO.failure("create project folder")
            }
            let next = openat(folder, part, EditorDraftIO.directoryFlags)
            guard next >= 0 else { throw EditorDraftIO.failure("open project folder") }
            Darwin.close(folder)
            folder = next
        }
        return try body(folder, name)
    }
}

extension WSSEditorAssetKind {
    /// The kind of an exact name from `WSSEditorAssetGeneration.newPath`.
    init?(generatedName name: String) {
        guard name.hasPrefix("editor-") else { return nil }
        let parts = name.dropFirst(7).split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, let id = UUID(uuidString: String(parts[0])),
            id.uuidString.lowercased() == parts[0],
            let kind = [Self.png, .jpeg, .vectorField, .flowRegion].first(where: {
                $0.fileExtension == parts[1]
            })
        else { return nil }
        self = kind
    }
    init?(contentOf file: Int32) throws {
        var head = [UInt8](repeating: 0, count: 8)
        let count = pread(file, &head, 8, 0)
        guard count >= 0 else { throw EditorDraftIO.failure("read") }
        if head == [137, 80, 78, 71, 13, 10, 26, 10] {
            self = .png
        } else if head.starts(with: [0xFF, 0xD8, 0xFF]) {
            self = .jpeg
        } else if head == Array("WSSVF16\0".utf8) {
            self = .vectorField
        } else if head == Array("WSSREG1\0".utf8) {
            self = .flowRegion
        } else {
            return nil
        }
    }
}

/// Files that a cleanup removed while their editor is open. Work that captured a scene
/// shortly before reads them from the session instead. Holds nothing alive.
final class WSSRemovedResources: @unchecked Sendable {
    static let shared = WSSRemovedResources()
    private struct Entry { weak var generation: WSSImageGeneration? }
    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private func key(_ path: String, _ project: URL) -> String {
        project.standardizedFileURL.path + "\n" + path
    }
    func add(_ generation: WSSImageGeneration, path: String, project: URL) {
        lock.lock()
        defer { lock.unlock() }
        entries = entries.filter { $0.value.generation != nil }
        entries[key(path, project)] = Entry(generation: generation)
    }
    /// The file is back in the folder, whose content counts again.
    func forget(_ path: String, project: URL) {
        lock.lock()
        defer { lock.unlock() }
        entries[key(path, project)] = nil
    }
    func generation(_ path: String, project: URL) -> WSSImageGeneration? {
        lock.lock()
        defer { lock.unlock() }
        return entries[key(path, project)]?.generation
    }
}

/// What one editor session keeps so that Undo survives the cleanup: files that only the
/// wallpaper folder had, and files whose removal has to be tried again.
///
/// Kept apart from the staged generations, so it does not count toward their limits.
final class WSSRetainedResources: @unchecked Sendable {
    static let limit = 512 * 1024 * 1024
    /// Tests lower the limit, and replace the clone to simulate a volume without clones.
    var limit = WSSRetainedResources.limit
    var clone: (Int32, Int32, String) -> Int32 = { fclonefileat($0, $1, $2, 0) }
    private let lock = NSLock()
    private var kept: [String: WSSImageGeneration] = [:]
    private var waiting: [String: WSSResourceCleanup.Candidate] = [:]
    private var leftoversPending = false
    private var closed = false
    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }
    var generations: [String: WSSImageGeneration] { locked { kept } }
    var deferredPaths: Set<String> { locked { Set(waiting.keys) } }
    var byteCount: Int { locked { kept.values.reduce(0) { $0 + $1.fingerprint.byteCount } } }

    /// Before a save: secures every file the new scene drops. Never fails; what cannot be
    /// secured stays in the folder for now.
    func prepare(_ snapshot: WSSSaveSnapshot, session: [String: WSSImageGeneration], root: URL)
        -> [String: WSSResourceCleanup.Candidate]
    {
        let earlier = locked { waiting }
        let needed = snapshot.model.referencedPaths
        let identity = snapshot.diskBasis.identity
        var result: [String: WSSResourceCleanup.Candidate] = [:]
        for path in snapshot.savedModel.referencedPaths.union(earlier.keys).subtracting(needed)
            .sorted()
        {
            if let generation = session[path] ?? generations[path],
                let inode = generation.published(identity)
            {
                result[path] = .init(
                    content: generation.fingerprint, inode: inode, generation: generation)
            } else if let content = snapshot.diskBasis.assets[path] ?? earlier[path]?.content {
                result[path] =
                    adopt(
                        path, content, root: root, identity: identity,
                        inode: earlier[path]?.inode) ?? earlier[path]
            }
        }
        return result
    }
    private func adopt(
        _ path: String, _ content: WSSContentFingerprint, root: URL,
        identity: WSSProjectDiskBasis.Identity, inode: UInt64?
    ) -> WSSResourceCleanup.Candidate? {
        guard let file = try? EditorDraftIO.openFile(path, below: root) else { return nil }
        defer { Darwin.close(file) }
        var info = stat()
        guard fstat(file, &info) == 0, EditorDraftIO.isRegular(info),
            inode == nil || inode == UInt64(info.st_ino)
        else { return nil }
        let found = UInt64(info.st_ino)
        let unprotected = WSSResourceCleanup.Candidate(
            content: content, inode: found, generation: nil)
        guard content.byteCount <= limit - byteCount,
            let kind = try? WSSEditorAssetKind(contentOf: file)
        else { return unprotected }
        // A full copy is never made for this.
        guard
            let generation = try? WSSImageGeneration(
                restoring: EditorDraftFingerprint(content),
                as: EditorDraftGeneration(kind: kind, width: 1, height: 1), originalPath: path,
                place: { name, folder in
                    guard clone(file, folder, name) == 0 else {
                        throw EditorDraftIO.failure("clone")
                    }
                    do {
                        let copy = openat(folder, name, EditorDraftIO.fileFlags)
                        guard copy >= 0 else { throw EditorDraftIO.failure("open clone") }
                        defer { Darwin.close(copy) }
                        // Only the clone loses the protection it inherited.
                        guard fchflags(copy, 0) == 0,
                            try EditorDraftIO.fingerprint(of: copy, expecting: content.byteCount)
                                == EditorDraftFingerprint(content)
                        else { throw WSSImageImportError.storage }
                    } catch {
                        unlinkat(folder, name, 0)
                        throw error
                    }
                })
        else { return unprotected }
        // Should the file stay, a later save finds its own file again.
        generation.recordPublication(identity, inode: found)
        let accepted = locked { () -> Bool in
            guard !closed else { return false }
            kept[path] = generation
            return true
        }
        return accepted
            ? .init(content: content, inode: found, generation: generation) : unprotected
    }
    func finish(_ result: WSSResourceCleanup.Result) {
        locked {
            waiting = result.remaining.mapValues { $0.withoutGeneration() }
            leftoversPending = result.leftoversPending
        }
    }
    /// What is left to try once Undo has ended. Nil if there is nothing. `needed` includes
    /// the unsaved scene, whose draft can still refer to a file in the folder.
    func finalRequest(lock: WSSProjectLock?, needed: Set<String>) -> WSSResourceCleanup.Request? {
        locked {
            let candidates = waiting.filter { !needed.contains($0.key) }
            guard !candidates.isEmpty || leftoversPending else { return nil }
            return .init(
                candidates: candidates, reserved: needed, includesLeftovers: leftoversPending,
                isFinal: true, lock: lock)
        }
    }
    func close() {
        let released = locked { () -> [String: WSSImageGeneration] in
            closed = true
            defer { kept = [:] }
            return kept
        }
        withExtendedLifetime(released) {}
    }
}
