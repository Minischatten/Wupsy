import Darwin
import Foundation

// Source receipt captured when opening a managed image. Ordering is deliberately absent.
struct WSSImageReplacementTarget {
    let wallpaper: Wallpaper
    let fingerprint: WSSContentFingerprint
    func verify(_ items: [Wallpaper]) throws {
        do {
            let matches = items.filter { $0.id == wallpaper.id }
            guard wallpaper.kind == .image, let location = wallpaper.managed,
                matches.count == 1, matches.first == wallpaper,
                items.filter({ $0.managed?.directory == location.directory }).count == 1,
                WSSContentFingerprint(
                    try WSSAssetIO.read(
                        root: URL(fileURLWithPath: wallpaper.root), path: location.entry,
                        limit: WSSImageImporter.inputLimit)) == fingerprint
            else { throw WSSImagePublicationError.conflict }
        } catch { throw WSSImagePublicationError.conflict }
    }
}

enum WSSDraftPublication {
    case additional
    case replacing(WSSImageReplacementTarget)
    var replacement: WSSImageReplacementTarget? {
        if case .replacing(let target) = self { return target }
        return nil
    }
}

enum WSSImagePublicationError: LocalizedError {
    case conflict
    var errorDescription: String? {
        switch self {
        case .conflict: return EditorText.imageReplacementConflict.text
        }
    }
}

// A separate creation operation, never a normal save/receipt for source A.
struct WSSSaveAsSnapshot {
    let operationID = UUID()
    let publication: WSSDraftPublication
    let destinationID: UUID
    let sessionID: UUID
    let revision: UInt64
    let source: WSSProjectHandle
    let diskBasis: WSSProjectDiskBasis
    let model: WSSSceneDocumentV1
    let catalog: [String: WSSContentFingerprint]
    let generations: [String: WSSImageGeneration]
    /// The first save of a restored draft, which may be larger than `projectLimit`.
    let isRestored: Bool
    init(
        document: WSSSceneDocumentV1, state: WSSEditorDocumentState, source: WSSProjectHandle,
        name: String, destinationID: UUID = UUID(), publication: WSSDraftPublication = .additional,
        isRestored: Bool = false
    ) throws {
        self.isRestored = isRestored
        self.publication = publication
        self.destinationID = destinationID
        let title = try Self.title(name)
        sessionID = state.sessionID
        revision = state.workingRevision
        self.source = source
        diskBasis = state.diskBasis
        var model = document
        model.title = title
        _ = try model.encoded()
        self.model = model
        catalog = state.resourceCatalog.filter { model.referencedPaths.contains($0.key) }
        generations = state.writableAssets.filter { model.referencedPaths.contains($0.key) }
        guard Set(catalog.keys) == model.referencedPaths else { throw WSSSaveAsError.conflict }
    }
    static func title(_ name: String) throws -> String {
        let title = try WallpaperTitle.normalized(name)
        guard title.utf8.count <= 1024 else { throw WSSSaveAsError.name }
        return title
    }
    func checkBudget(limit: Int = WSSSaveAsPreparation.projectLimit) throws {
        var available = limit - (try model.encoded()).count
        guard available >= 0 else { throw WSSSaveAsError.budget }
        for fingerprint in catalog.values {
            guard fingerprint.byteCount >= 0, fingerprint.byteCount <= 128 * 1024 * 1024,
                fingerprint.byteCount <= available
            else { throw WSSSaveAsError.budget }
            available -= fingerprint.byteCount
        }
    }
}

struct WSSSaveAsReceipt {
    let operationID: UUID
    let project: WSSLoadedEditorProject
    let warnings: [String]
    // Construction means library.json has committed. Follow-up failures cannot undo it.
}

enum WSSSaveAsError: LocalizedError, Equatable {
    case name, budget, conflict, collision, storage, invalid, cleanup, library, busy
    /// A temporary editor work file the copy needed was unusable. Raised before
    /// anything was published; `firstSave` marks a never saved draft.
    case editorResource(WSSEditorResourceFault, firstSave: Bool)
    var errorDescription: String? {
        switch self {
        case .editorResource(let fault, _):
            return "Could not create the copy, " + fault.technicalDescription + "."

        case .busy: return "Wait for Save As to finish before opening this copy."
        case .name: return "Use a wallpaper name with at most 1024 UTF-8 bytes."
        case .budget: return "The new wallpaper exceeds the 512 MiB project budget."
        case .conflict:
            return
                "The source wallpaper or its resources changed. Your editor changes are still here."
        case .collision:
            return
                "The new wallpaper destination is already in use. Nothing was replaced. Please try again."
        case .storage:
            return
                "The new wallpaper could not be written safely. Your original wallpaper is unchanged."
        case .invalid:
            return
                "The copied wallpaper could not be validated. Your original wallpaper is unchanged."
        case .cleanup:
            return
                "The copy failed and its temporary project could not be safely removed. The original wallpaper is unchanged."
        case .library:
            return
                "The copy could not be added to the library. A complete unreferenced project may remain; your original wallpaper is unchanged."
        }
    }
}

enum WSSSaveAsStage {
    case resourceRead, staging, write, flush, close, fingerprint, preparation
    case projectPublish, finalValidation, libraryPersistence, libraryCommit, afterCommit
}
typealias WSSSaveAsCheckpoint = (WSSSaveAsStage) throws -> Void

// Owns exclusively created staging, with inode-checked descriptor-relative cleanup.
final class WSSSaveAsStaging: @unchecked Sendable {
    private(set) var parent: URL
    private(set) var name: String
    private(set) var parentFD: Int32
    let directory: Int32
    private let inode: ino_t
    private let device: dev_t
    private var files: [(String, ino_t, dev_t)] = []
    private var folders: [(String, ino_t, dev_t)] = []
    private(set) var published = false
    private var publishedName: String?
    var url: URL { parent.appendingPathComponent(name) }
    /// The record of a publication into the library. The staging is then its content.
    private let operation: WallpaperOperation?
    private let announce: ((String) throws -> Void)?
    convenience init(_ operation: WallpaperOperation) throws {
        try self.init(
            parent: operation.url, name: WallpaperOperation.payloadName, operation: operation)
    }
    /// The temporary project of a wallpaper that was never saved. `announce` gets the path of
    /// every file before it is created.
    convenience init(
        parent: URL, draft id: String, announce: @escaping (String) throws -> Void
    ) throws {
        try self.init(
            parent: parent, name: ProductIdentity.draftPrefix + id, operation: nil,
            announce: announce)
    }
    private init(
        parent: URL, name: String, operation: WallpaperOperation?,
        announce: ((String) throws -> Void)? = nil
    ) throws {
        self.announce = announce
        self.parent = parent
        self.name = name
        self.operation = operation
        let fd = try WSSAssetIO.directory(parent)
        guard mkdirat(fd, name, mode_t(0o700)) == 0 else {
            Darwin.close(fd)
            throw WSSSaveAsError.storage
        }
        let child = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        var info = stat()
        guard child >= 0, fstat(child, &info) == 0, info.st_uid == geteuid() else {
            if child >= 0 { Darwin.close(child) }
            unlinkat(fd, name, AT_REMOVEDIR)
            Darwin.close(fd)
            throw WSSSaveAsError.storage
        }
        parentFD = fd
        directory = child
        inode = info.st_ino
        device = info.st_dev
    }
    deinit {
        Darwin.close(directory)
        Darwin.close(parentFD)
    }
    private func parentDescriptor(_ path: String, create: Bool) throws -> (Int32, String) {
        try WSSNativeAssets.validatePath(path)
        let parts = path.split(separator: "/").map(String.init)
        var fd = dup(directory)
        guard fd >= 0 else { throw WSSSaveAsError.storage }
        do {
            var prefix: [String] = []
            for part in parts.dropLast() {
                prefix.append(part)
                if create {
                    if mkdirat(fd, part, mode_t(0o700)) == 0 {
                        var info = stat()
                        guard fstatat(fd, part, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
                            throw WSSSaveAsError.storage
                        }
                        folders.append((prefix.joined(separator: "/"), info.st_ino, info.st_dev))
                    } else if errno != EEXIST {
                        throw WSSSaveAsError.storage
                    }
                }
                let next = openat(fd, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
                guard next >= 0 else { throw WSSSaveAsError.storage }
                Darwin.close(fd)
                fd = next
            }
            return (fd, parts.last!)
        } catch {
            Darwin.close(fd)
            throw error
        }
    }
    func write(_ bytes: Data, path: String, checkpoint: WSSSaveAsCheckpoint?) throws {
        let (parent, leaf) = try parentDescriptor(path, create: true)
        defer { Darwin.close(parent) }
        try announce?(path)
        var file = openat(parent, leaf, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
        guard file >= 0 else { throw WSSSaveAsError.collision }
        defer { if file >= 0 { Darwin.close(file) } }
        var info = stat()
        guard fstat(file, &info) == 0 else { throw WSSSaveAsError.storage }
        files.append((path, info.st_ino, info.st_dev))
        try checkpoint?(.write)
        try WSSAssetIO.write(
            bytes, to: file,
            checkpoint: { stage in
                if stage == .assetFlush { try checkpoint?(.flush) }
            })
        try checkpoint?(.close)
        let result = Darwin.close(file)
        file = -1
        guard result == 0, fsync(parent) == 0 else { throw WSSSaveAsError.storage }
    }
    /// Like `write`, but `place` creates the file itself, for example as a clone. It must
    /// leave no file behind if it throws.
    func place(path: String, _ place: (Int32, String) throws -> Void) throws {
        let (parent, leaf) = try parentDescriptor(path, create: true)
        defer { Darwin.close(parent) }
        try announce?(path)
        try place(parent, leaf)
        var info = stat()
        guard fstatat(parent, leaf, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
            throw WSSSaveAsError.storage
        }
        files.append((path, info.st_ino, info.st_dev))
    }
    func syncDirectories(checkpoint: WSSSaveAsCheckpoint?) throws {
        for (path, _, _) in folders.reversed() {
            let (parent, leaf) = try parentDescriptor(path, create: false)
            defer { Darwin.close(parent) }
            let folder = openat(parent, leaf, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
            guard folder >= 0 else { throw WSSSaveAsError.storage }
            defer { Darwin.close(folder) }
            try checkpoint?(.flush)
            guard fsync(folder) == 0 else { throw WSSSaveAsError.storage }
        }
        guard fsync(directory) == 0 else { throw WSSSaveAsError.storage }
    }
    func verifyOwnership() throws {
        var info = stat()
        guard fstatat(parentFD, publishedName ?? name, &info, AT_SYMLINK_NOFOLLOW) == 0,
            info.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR), info.st_ino == inode,
            info.st_dev == device, info.st_uid == geteuid()
        else { throw WSSSaveAsError.cleanup }
        let currentParent = try WSSAssetIO.directory(parent)
        defer { Darwin.close(currentParent) }
        var pinned = stat()
        var current = stat()
        guard fstat(parentFD, &pinned) == 0, fstat(currentParent, &current) == 0,
            pinned.st_dev == current.st_dev, pinned.st_ino == current.st_ino
        else { throw WSSSaveAsError.cleanup }
    }
    func publish(to leaf: String) throws {
        try verifyOwnership()
        if let operation { return try publish(operation, to: leaf) }
        guard UUID(uuidString: leaf) != nil,
            renameatx_np(parentFD, name, parentFD, leaf, UInt32(RENAME_EXCL)) == 0
        else { throw WSSSaveAsError.collision }
        published = true
        publishedName = leaf
        guard fsync(parentFD) == 0 else { throw WSSSaveAsError.library }
    }
    /// The content is recorded before it moves, so that a later start can take it back.
    private func publish(_ operation: WallpaperOperation, to leaf: String) throws {
        guard UUID(uuidString: leaf) != nil else { throw WSSSaveAsError.collision }
        let area = parent.deletingLastPathComponent()
        let target = try WSSAssetIO.directory(area)
        do {
            try operation.recordContent(target: "WSS/" + leaf)
            guard try operation.publish() else { throw WSSSaveAsError.collision }
        } catch {
            // The move may have happened although the call failed.
            if try operation.target() != .own {
                Darwin.close(target)
                throw error
            }
            adopt(area, target, leaf)
            throw WSSSaveAsError.library
        }
        adopt(area, target, leaf)
    }
    private func adopt(_ area: URL, _ descriptor: Int32, _ leaf: String) {
        Darwin.close(parentFD)
        parent = area
        parentFD = descriptor
        published = true
        publishedName = leaf
    }
    func discard() throws {
        guard !published else { return }
        if let operation, operation.record.content != nil {
            try verifyOwnership()
            try operation.markDiscarded()
            name = WallpaperOperation.discardName
        }
        try removeOwnedFiles()
        try operation?.finish()
    }
    // Only the owning transaction may roll back before its Library commit.
    func rollbackUnregisteredPublication() throws {
        if let operation {
            try verifyOwnership()
            try operation.withdraw()
            return try operation.dispose()
        }
        try removeOwnedFiles()
    }
    /// After the commit. The record stays for the next start if anything is uncertain.
    func finishPublication(_ storage: URL) {
        guard let operation, published else { return }
        do {
            try WallpaperOperation.settle(storage)
            try operation.finish()
        } catch {}
    }
    private func removeOwnedFiles() throws {
        try verifyOwnership()
        for (path, inode, device) in files.reversed() {
            let (parent, leaf) = try parentDescriptor(path, create: false)
            defer { Darwin.close(parent) }
            var info = stat()
            guard fstatat(parent, leaf, &info, AT_SYMLINK_NOFOLLOW) == 0,
                info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG), info.st_ino == inode,
                info.st_dev == device, unlinkat(parent, leaf, 0) == 0
            else { throw WSSSaveAsError.cleanup }
        }
        for (path, inode, device) in folders.reversed() {
            let (parent, leaf) = try parentDescriptor(path, create: false)
            defer { Darwin.close(parent) }
            var info = stat()
            guard fstatat(parent, leaf, &info, AT_SYMLINK_NOFOLLOW) == 0,
                info.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR), info.st_ino == inode,
                info.st_dev == device, unlinkat(parent, leaf, AT_REMOVEDIR) == 0
            else { throw WSSSaveAsError.cleanup }
        }
        guard unlinkat(parentFD, publishedName ?? name, AT_REMOVEDIR) == 0 else {
            throw WSSSaveAsError.cleanup
        }
    }
}

actor WSSSaveAsPreparation {
    static let projectLimit = 512 * 1024 * 1024
    /// `begin` records the operation before the first file is written.
    func prepare(
        _ snapshot: WSSSaveAsSnapshot, item: Wallpaper, checkpoint: WSSSaveAsCheckpoint?,
        begin: @Sendable () throws -> WallpaperOperation
    ) throws -> WSSSaveAsStaging {
        try snapshot.checkBudget()
        try snapshot.diskBasis.verify(snapshot.source)
        try checkpoint?(.staging)
        let operation = try begin()
        let staging: WSSSaveAsStaging
        do { staging = try WSSSaveAsStaging(operation) } catch {
            try? operation.finish()
            throw error
        }
        do {
            for path in snapshot.model.referencedPaths.sorted() {
                try Task.checkCancellation()
                try checkpoint?(.resourceRead)
                guard let expected = snapshot.catalog[path] else { throw WSSSaveAsError.conflict }
                let bytes: Data
                if let generation = snapshot.generations[path] {
                    bytes = try generation.read()
                } else {
                    bytes = try WSSAssetIO.read(
                        root: snapshot.source.root, path: path, limit: expected.byteCount)
                }
                guard WSSContentFingerprint(bytes) == expected else {
                    throw WSSSaveAsError.conflict
                }
                try staging.write(bytes, path: path, checkpoint: checkpoint)
            }
            try staging.write(
                snapshot.model.encoded(), path: "scene.wss.json", checkpoint: checkpoint)
            try checkpoint?(.fingerprint)
            for (path, expected) in snapshot.catalog {
                guard
                    WSSContentFingerprint(
                        try WSSAssetIO.read(
                            root: staging.url, path: path, limit: expected.byteCount)) == expected
                else { throw WSSSaveAsError.conflict }
            }
            try checkpoint?(.preparation)
            var stagedItem = item
            stagedItem.root = staging.url.path
            stagedItem.path = staging.url.appendingPathComponent("scene.wss.json").path
            let loaded = try WSSEditorProjectLoader.read(stagedItem)
            guard loaded.document == snapshot.model, loaded.diskBasis.assets == snapshot.catalog
            else { throw WSSSaveAsError.invalid }
            try snapshot.diskBasis.verify(snapshot.source)
            try Task.checkCancellation()
            try staging.syncDirectories(checkpoint: checkpoint)
            return staging
        } catch {
            do { try staging.discard() } catch { throw WSSSaveAsError.cleanup }
            if let known = error as? WSSSaveAsError { throw known }
            if error is CancellationError { throw CancellationError() }
            if let fault = WSSEditorResourceFault(error) {
                throw WSSSaveAsError.editorResource(
                    fault, firstSave: snapshot.source.origin == .draft)
            }
            throw WSSSaveAsError.invalid
        }
    }
}

// Library replacement is the logical commit point, not the preceding project rename.
enum WSSSaveAsLibraryWriter {
    static func commit(
        before: Data?, after: Data, storage: URL, checkpoint: WSSSaveAsCheckpoint?,
        precommit: (() throws -> Void)? = nil
    )
        throws -> [String]
    {
        guard (before?.count ?? 0) <= WSSSaveAsPreparation.projectLimit,
            after.count <= WSSSaveAsPreparation.projectLimit
        else { throw WSSSaveAsError.library }
        let parent = try WSSAssetIO.directory(storage.deletingLastPathComponent())
        defer { Darwin.close(parent) }
        let original = openat(parent, storage.lastPathComponent, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        defer { if original >= 0 { Darwin.close(original) } }
        var info = stat()
        if let before {
            guard original >= 0, fstat(original, &info) == 0, info.st_uid == geteuid(),
                try WSSAssetIO.read(original, limit: before.count) == before
            else { throw WSSSaveAsError.library }
        } else {
            guard original < 0, errno == ENOENT else {
                throw WSSSaveAsError.library
            }
        }
        let temp = ".wss-library-" + UUID().uuidString
        var file = openat(parent, temp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
        guard file >= 0 else { throw WSSSaveAsError.library }
        var ownsTemp = true
        do {
            guard
                original < 0
                    || fcopyfile(original, file, nil, copyfile_flags_t(COPYFILE_SECURITY)) == 0
            else {
                throw WSSSaveAsError.library
            }
            try WSSAssetIO.write(
                after, to: file,
                checkpoint: { stage in
                    if stage == .assetFlush { try checkpoint?(.flush) }
                })
            try checkpoint?(.close)
            let result = Darwin.close(file)
            file = -1
            guard result == 0 else { throw WSSSaveAsError.library }
            try checkpoint?(.libraryCommit)
            let currentParent = try WSSAssetIO.directory(storage.deletingLastPathComponent())
            defer { Darwin.close(currentParent) }
            var pinned = stat()
            var current = stat()
            var target = stat()
            guard fstat(parent, &pinned) == 0, fstat(currentParent, &current) == 0,
                pinned.st_dev == current.st_dev, pinned.st_ino == current.st_ino
            else { throw WSSSaveAsError.library }
            if let before {
                guard fstatat(parent, storage.lastPathComponent, &target, AT_SYMLINK_NOFOLLOW) == 0,
                    target.st_ino == info.st_ino, target.st_dev == info.st_dev,
                    target.st_uid == info.st_uid, target.st_gid == info.st_gid,
                    target.st_mode == info.st_mode,
                    target.st_ctimespec.tv_sec == info.st_ctimespec.tv_sec,
                    target.st_ctimespec.tv_nsec == info.st_ctimespec.tv_nsec,
                    try WSSAssetIO.read(
                        root: storage.deletingLastPathComponent(),
                        path: storage.lastPathComponent, limit: before.count) == before
                else { throw WSSSaveAsError.library }
            }
            try precommit?()
            try Task.checkCancellation()
            let publishResult =
                before == nil
                ? renameatx_np(parent, temp, parent, storage.lastPathComponent, UInt32(RENAME_EXCL))
                : renameat(parent, temp, parent, storage.lastPathComponent)
            guard publishResult == 0 else { throw WSSSaveAsError.library }
            // COMMIT. No cancellation or failure may turn this into an unsaved result.
            ownsTemp = false
        } catch {
            if file >= 0 { Darwin.close(file) }
            if ownsTemp, unlinkat(parent, temp, 0) != 0, errno != ENOENT {
                throw WSSSaveAsError.cleanup
            }
            if let conflict = error as? WSSImagePublicationError { throw conflict }
            throw WSSSaveAsError.library
        }
        var warnings: [String] = []
        if fsync(parent) != 0 {
            warnings.append(EditorText.warningCopyDirectory.text)
        }
        do { try checkpoint?(.afterCommit) } catch {
            warnings.append(EditorText.warningCopyCommitted.text)
        }
        return warnings
    }
}
