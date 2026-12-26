import CryptoKit
import Darwin
import Foundation

/// One state of an editor, taken at one moment. The caller keeps the files alive
/// until the backup has returned.
struct EditorDraftSnapshot: Equatable {
    /// A file with known content. It is only read, and its content is checked again.
    struct Source: Equatable {
        let path: String
        let content: EditorDraftFingerprint
        let generation: EditorDraftGeneration?
        let root: URL
        let file: String
        /// A file of the saved project.
        init(path: String, content: WSSContentFingerprint, project: URL) {
            self.path = path
            self.content = EditorDraftFingerprint(content)
            generation = nil
            root = project
            file = path
        }
        /// A file staged by the editor session.
        init(_ generation: WSSEditorAssetGeneration) {
            path = generation.path
            content = EditorDraftFingerprint(generation.fingerprint)
            self.generation = EditorDraftGeneration(
                kind: generation.kind, width: generation.width, height: generation.height)
            root = generation.stagingURL.deletingLastPathComponent()
            file = generation.stagingURL.lastPathComponent
        }
    }
    let scene: WSSSceneDocumentV1
    let title: String
    let base: EditorDraftBase
    let resources: [Source]
}

/// What a published backup wrote, without file system metadata.
struct EditorDraftWriteReport: Equatable {
    var manifestBytes = 0
    /// Content shared with the source through clones; no content is written for it.
    var clonedBytes = 0
    var copiedBytes = 0
    var newFiles = 0
    var reusedFiles = 0
}

/// Writes the draft of one editor. Creates nothing on disk before the first backup.
///
/// A backup publishes in this order: new resource files, then `draft.json` by an atomic
/// rename, then the removal of files the new state no longer needs. An interruption at
/// any point leaves the previous or the new state complete.
///
/// Files are cloned. Where that is impossible, they are only copied while
/// `EditorDraftSpace.reserve` stays free. A failed backup removes the files it added.
actor EditorDraftWriter {
    enum Outcome: Equatable {
        case published(EditorDraftWriteReport)
        /// The stored draft already has this content. Nothing was written.
        case unchanged
        /// A previous backup failed. Nothing was tried; ask again at this uptime.
        case postponed(until: TimeInterval)
        /// The draft is marked as discarded. Nothing was written.
        case discarded
    }
    static let firstRetryDelay: TimeInterval = 10
    static let longestRetryDelay: TimeInterval = 300

    private let store: EditorDraftStore
    private let uptime: @Sendable () -> TimeInterval
    private let date: @Sendable () -> Date
    private let appVersion: String
    private let appBuild: String

    private var folder: EditorDraftFolder?
    private var last: Published?
    private var files: [String: EditorDraftIO.Stamp] = [:]
    /// Sources found with other content. They are not copied again until they change.
    private var rejected: [String: EditorDraftIO.Stamp] = [:]
    private var isDiscarded = false
    /// The adopted draft still has the note about its restore.
    private var isRestoring = false
    private var failures = 0
    /// Uptime of the next regular attempt after a failure, otherwise 0.
    private(set) var retryAt: TimeInterval = 0

    private struct Published {
        var snapshot: EditorDraftSnapshot?
        let scene: Data
        let info: EditorDraftInfo
        let stamp: EditorDraftIO.Stamp
    }

    init(
        store: EditorDraftStore, appVersion: String, appBuild: String,
        uptime: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        date: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.store = store
        self.appVersion = appVersion
        self.appBuild = appBuild
        self.uptime = uptime
        self.date = date
    }

    init(store: EditorDraftStore, bundle: Bundle) {
        func value(_ key: String) -> String {
            bundle.object(forInfoDictionaryKey: key) as? String ?? "0"
        }
        self.init(
            store: store, appVersion: value("CFBundleShortVersionString"),
            appBuild: value(kCFBundleVersionKey as String))
    }

    var draftID: UUID? { folder?.id }

    /// Continues a restored draft instead of starting a second one. Its resources were just
    /// checked under the same lock, so later backups only add what is new. Call it before the
    /// first backup.
    func adopt(_ claim: EditorDraftClaim) throws {
        guard folder == nil else { throw EditorDraftError.invalidRequest("already has a draft") }
        let info = claim.manifest.info
        let directory = try claim.folder.openDirectory()
        defer { Darwin.close(directory) }
        guard
            let stamp = try EditorDraftIO.status(EditorDraftFolder.manifest, in: directory)
                .flatMap(EditorDraftIO.Stamp.init)
        else { throw EditorDraftError.missing }
        var found: [String: EditorDraftIO.Stamp] = [:]
        if let assets = try claim.folder.openAssets(in: directory) {
            defer { Darwin.close(assets) }
            for resource in info.resources {
                let name = resource.content.sha256
                found[name] = try EditorDraftIO.status(name, in: assets)
                    .flatMap(EditorDraftIO.Stamp.init)
            }
        }
        folder = claim.folder
        isRestoring = true
        files = found
        last = Published(
            snapshot: nil, scene: (try? claim.manifest.scene.encoded()) ?? Data(), info: info,
            stamp: stamp)
    }
    /// The editor is open. A later end of Wupsy is no failed restore any more.
    func finishRestoring() {
        guard isRestoring else { return }
        isRestoring = false
        try? folder?.setRestoring(false)
    }

    /// `urgent` skips the waiting time after a failure, for the last chance before the
    /// editor closes. Never use it for the regular rhythm.
    func write(_ snapshot: EditorDraftSnapshot, urgent: Bool = false) throws -> Outcome {
        // Only an open editor writes, and its first backup may overtake the call above.
        finishRestoring()
        guard !isDiscarded else { return .discarded }
        guard urgent || uptime() >= retryAt else { return .postponed(until: retryAt) }
        do {
            let outcome = try publish(snapshot)
            failures = 0
            retryAt = 0
            return outcome
        } catch let error as CancellationError {
            // Given up on purpose, see `EditorDraftAutosave`. The previous draft is unchanged.
            throw error
        } catch {
            delayNextAttempt()
            if error as? EditorDraftError == .ownershipLost {
                // Somebody moved or replaced the folder. It is no longer touched; the
                // next attempt starts a new draft.
                forgetFolder()
            }
            throw error
        }
    }

    private func delayNextAttempt() {
        let delay = Self.firstRetryDelay * pow(2, Double(min(failures, 10)))
        failures += 1
        retryAt = uptime() + min(delay, Self.longestRetryDelay)
    }

    /// Whether a restart would find a restorable draft of this editor. Looks at the files,
    /// because discarding on a full volume deletes the draft.
    var hasValidDraft: Bool {
        guard let last else { return false }
        return (try? isIntact(last)) == true
    }

    /// Records the deliberate discard. Later backups do nothing until it is withdrawn.
    func discard() throws {
        isDiscarded = true
        try folder?.markDiscarded()
    }
    /// The quit was cancelled: the stored draft is valid again, and backups continue. The
    /// caller writes the current state at once, because on a full volume it may be gone.
    func withdrawDiscard() throws {
        guard isDiscarded else { return }
        isDiscarded = false
        try folder?.withdrawDiscard()
    }
    /// Deletes the draft: saved, discarded, or equal to the original again. A later
    /// change starts a new draft.
    @discardableResult
    func remove() throws -> EditorDraftFolder.Removal {
        let result: EditorDraftFolder.Removal
        do { result = try folder?.remove() ?? .removed } catch EditorDraftError.ownershipLost {
            // Moved away by somebody else, who now decides about it.
            forgetFolder()
            throw EditorDraftError.ownershipLost
        } catch {
            delayNextAttempt()
            throw error
        }
        forgetFolder()
        isDiscarded = false
        failures = 0
        retryAt = 0
        return result
    }
    private func forgetFolder() {
        folder = nil
        last = nil
        files = [:]
    }

    private func publish(_ snapshot: EditorDraftSnapshot) throws -> Outcome {
        try Task.checkCancellation()
        if let last, last.snapshot == snapshot, try isIntact(last) { return .unchanged }
        let scene: Data
        do { scene = try snapshot.scene.encoded() } catch {
            throw EditorDraftError.invalidRequest("scene: \(error)")
        }
        let sources = snapshot.resources.sorted { $0.path < $1.path }
        let info = EditorDraftInfo(
            title: snapshot.title, base: snapshot.base,
            resources: sources.map {
                .init(path: $0.path, content: $0.content, generation: $0.generation)
            },
            savedAt: Int(date().timeIntervalSince1970), appVersion: appVersion, appBuild: appBuild)
        try info.validate(for: snapshot.scene)
        if let last, last.scene == scene, last.info.hasSameContent(as: info), try isIntact(last) {
            self.last?.snapshot = snapshot
            return .unchanged
        }
        let manifest = try EditorDraftManifest.encode(scene: scene, info: info)
        // Everything that can be known to fail does so before the first write.
        let space = try prepare(sources)

        let folder = try self.folder ?? store.create()
        self.folder = folder
        var report = EditorDraftWriteReport(manifestBytes: manifest.count)
        let directory = try folder.openDirectory()
        defer { Darwin.close(directory) }
        // Also without resources: files of the previous state may have to go.
        let assets = try folder.openAssets(in: directory, create: !sources.isEmpty)
        defer { if let assets { Darwin.close(assets) } }
        let needed = Set(sources.map(\.content.sha256))
        var added = Set<String>()
        var finished = false
        defer { if !finished, let assets { withdraw(added, in: assets, of: directory) } }
        if let assets {
            // Files of earlier attempts that failed. Without this they could pile up.
            let valid = Set(last?.info.resources.map(\.content.sha256) ?? [])
            removeFiles(
                files.keys.filter { !needed.contains($0) && !valid.contains($0) }, in: assets)
            var seen = Set<String>()
            for source in sources where seen.insert(source.content.sha256).inserted {
                try Task.checkCancellation()
                if try install(source, in: assets, space: space, report: &report) {
                    added.insert(source.content.sha256)
                    try store.hooks.step(.resourcePublished)
                }
            }
            if report.newFiles > 0 { try EditorDraftIO.flush(assets) }
        }
        try Task.checkCancellation()
        let stamp = try replaceManifest(manifest, in: directory)
        last = Published(snapshot: snapshot, scene: scene, info: info, stamp: stamp)
        finished = true
        try store.hooks.step(.manifestPublished)
        // The new state is valid. A failure from here on must not count as a failed
        // backup; what cannot be removed now is tried again with the next one.
        // The new `draft.json` must be on its way before files of the old one go.
        let unused = files.keys.filter { !needed.contains($0) }
        if let assets, !unused.isEmpty, (try? EditorDraftIO.barrier(directory)) != nil {
            removeFiles(unused, in: assets)
        }
        try store.hooks.step(.backupFinished)
        return .published(report)
    }

    /// Checks without writing that every new file is available and that those which
    /// cannot be cloned fit on the volume.
    private func prepare(_ sources: [EditorDraftSnapshot.Source]) throws -> EditorDraftSpace.Claim {
        var assets: Int32?
        if let folder {
            let directory = try folder.openDirectory()
            defer { Darwin.close(directory) }
            assets = try folder.openAssets(in: directory)
        }
        defer { if let assets { Darwin.close(assets) } }
        let volume = try store.volume()
        var copies: [String: Int] = [:]
        var seen = Set<String>()
        for source in sources where seen.insert(source.content.sha256).inserted {
            if let assets, try isPresent(source.content.sha256, in: assets) { continue }
            let input = try open(source)
            defer { Darwin.close(input) }
            let info = try inspect(input, of: source)
            if !volume.allowsClones || info.st_dev != volume.device {
                copies[source.content.sha256] = source.content.bytes
            }
        }
        return try EditorDraftSpace.shared.claim(copies, on: volume)
    }
    private func inspect(_ input: Int32, of source: EditorDraftSnapshot.Source) throws -> stat {
        var info = stat()
        guard fstat(input, &info) == 0 else { throw EditorDraftIO.failure("inspect source") }
        guard let stamp = EditorDraftIO.Stamp(info), info.st_size == source.content.bytes,
            rejected[source.content.sha256] != stamp
        else { throw EditorDraftError.sourceChanged(path: source.path) }
        return info
    }

    private func isIntact(_ published: Published) throws -> Bool {
        guard let folder else { return false }
        let directory = try folder.openDirectory()
        defer { Darwin.close(directory) }
        guard
            try EditorDraftIO.status(EditorDraftFolder.manifest, in: directory).flatMap(
                EditorDraftIO.Stamp.init) == published.stamp
        else { return false }
        guard !published.info.resources.isEmpty else { return true }
        guard let assets = try folder.openAssets(in: directory) else { return false }
        defer { Darwin.close(assets) }
        return try published.info.resources.allSatisfy {
            try isPresent($0.content.sha256, in: assets)
        }
    }
    private func isPresent(_ name: String, in assets: Int32) throws -> Bool {
        guard let known = files[name] else { return false }
        return try EditorDraftIO.status(name, in: assets).flatMap(EditorDraftIO.Stamp.init)
            == known
    }

    /// Adds one resource file under its content name. `false` if this writer already did.
    private func install(
        _ source: EditorDraftSnapshot.Source, in assets: Int32, space: EditorDraftSpace.Claim,
        report: inout EditorDraftWriteReport
    ) throws -> Bool {
        let name = source.content.sha256
        if try isPresent(name, in: assets) {
            report.reusedFiles += 1
            return false
        }
        files[name] = nil
        let input = try open(source)
        defer { Darwin.close(input) }
        var info = try inspect(input, of: source)
        let original = EditorDraftIO.Stamp(info)
        let temporary = EditorDraftFolder.temporaryPrefix + UUID().uuidString
        var published = false
        defer { if !published { unlinkat(assets, temporary, 0) } }
        var file: Int32 = -1
        defer { if file >= 0 { Darwin.close(file) } }
        let content: EditorDraftFingerprint
        let cloned = try clone(input, to: temporary, in: assets)
        if cloned {
            file = openat(assets, temporary, EditorDraftIO.fileFlags)
            guard file >= 0 else { throw EditorDraftIO.failure("open clone") }
            // A clone inherits the protection of its source and could not be removed.
            guard fstat(file, &info) == 0 else { throw EditorDraftIO.failure("inspect clone") }
            let locks = UInt32(UF_IMMUTABLE | UF_APPEND)
            if info.st_flags & locks != 0, fchflags(file, info.st_flags & ~locks) != 0 {
                throw EditorDraftIO.failure("unlock clone")
            }
            try store.hooks.step(.resourceCloned)
            content = try EditorDraftIO.fingerprint(of: file, expecting: source.content.bytes)
        } else {
            // Again before each file, because others use the volume as well.
            try space.require(name, bytes: source.content.bytes, on: store.volume())
            file = openat(
                assets, temporary, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC,
                mode_t(0o600))
            guard file >= 0 else { throw EditorDraftIO.failure("create resource") }
            content = try copy(input, to: file, bytes: source.content.bytes)
        }
        guard content == source.content else {
            rejected[name] = original
            throw EditorDraftError.sourceChanged(path: source.path)
        }
        guard fchmod(file, 0o400) == 0 else { throw EditorDraftIO.failure("protect resource") }
        try store.hooks.step(.resourceVerified)
        try EditorDraftIO.flush(file)
        guard fstat(file, &info) == 0 else { throw EditorDraftIO.failure("inspect resource") }
        // Replaces a file of this name that no longer has its content.
        guard renameat(assets, temporary, assets, name) == 0 else {
            throw EditorDraftIO.failure("publish resource")
        }
        published = true
        files[name] = EditorDraftIO.Stamp(info)
        space.settle(name)
        report.newFiles += 1
        if cloned {
            report.clonedBytes += source.content.bytes
        } else {
            report.copiedBytes += source.content.bytes
        }
        return true
    }
    private func open(_ source: EditorDraftSnapshot.Source) throws -> Int32 {
        var parts: [String]
        do { parts = try ManagedWallpaperStore.components(source.file) } catch {
            throw EditorDraftError.invalidRequest("source path")
        }
        let name = parts.removeLast()
        func unavailable() -> Error {
            WSSResourceExhaustion.codes.contains(errno)
                ? EditorDraftIO.failure("open source")
                : EditorDraftError.sourceUnavailable(path: source.path)
        }
        var directory: Int32
        do { directory = try WSSAssetIO.directory(source.root) } catch {
            if error is WSSResourceExhaustion {
                throw EditorDraftIO.failure("open source", error)
            }
            throw EditorDraftError.sourceUnavailable(path: source.path)
        }
        defer { Darwin.close(directory) }
        for part in parts {
            let next = openat(directory, part, EditorDraftIO.directoryFlags)
            guard next >= 0 else { throw unavailable() }
            Darwin.close(directory)
            directory = next
        }
        let file = openat(directory, name, EditorDraftIO.fileFlags)
        if file < 0, errno == ENOENT,
            let generation = WSSRemovedResources.shared.generation(
                source.path, project: source.root)
        {
            return try generation.openChecked()
        }
        guard file >= 0 else { throw unavailable() }
        return file
    }
    /// `false` where the volume has no clones or the source is on another volume.
    private func clone(_ input: Int32, to name: String, in assets: Int32) throws -> Bool {
        guard store.hooks.allowsClones else { return false }
        if fclonefileat(input, assets, name, 0) == 0 { return true }
        guard [ENOTSUP, EXDEV, EINVAL].contains(errno) else { throw EditorDraftIO.failure("clone") }
        return false
    }
    private func copy(_ input: Int32, to file: Int32, bytes: Int) throws -> EditorDraftFingerprint {
        var hash = SHA256()
        var count = 0
        try EditorDraftIO.forEachChunk(of: input, limit: bytes, partly: true) { chunk in
            hash.update(bufferPointer: chunk)
            let half = chunk.count / 2
            try EditorDraftIO.write(UnsafeRawBufferPointer(rebasing: chunk[..<half]), to: file)
            if count == 0 { try store.hooks.step(.resourcePartlyCopied) }
            try EditorDraftIO.write(UnsafeRawBufferPointer(rebasing: chunk[half...]), to: file)
            count += chunk.count
        }
        return EditorDraftFingerprint(bytes: count, digest: hash.finalize())
    }

    private func replaceManifest(_ data: Data, in directory: Int32) throws -> EditorDraftIO.Stamp {
        let temporary = EditorDraftFolder.temporaryPrefix + UUID().uuidString
        let file = openat(
            directory, temporary, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard file >= 0 else { throw EditorDraftIO.failure("create manifest") }
        defer { Darwin.close(file) }
        var published = false
        defer { if !published { unlinkat(directory, temporary, 0) } }
        try data.withUnsafeBytes { bytes in
            let half = bytes.count / 2
            try EditorDraftIO.write(UnsafeRawBufferPointer(rebasing: bytes[..<half]), to: file)
            try store.hooks.step(.manifestPartlyWritten)
            try EditorDraftIO.write(UnsafeRawBufferPointer(rebasing: bytes[half...]), to: file)
        }
        // Content and resources before the name that makes them valid.
        try EditorDraftIO.barrier(file)
        try store.hooks.step(.manifestFlushed)
        guard renameat(directory, temporary, directory, EditorDraftFolder.manifest) == 0 else {
            throw EditorDraftIO.failure("publish manifest")
        }
        published = true
        var info = stat()
        guard fstat(file, &info) == 0, let stamp = EditorDraftIO.Stamp(info) else {
            throw EditorDraftIO.failure("inspect manifest")
        }
        return stamp
    }

    /// Takes back the files of a failed backup, so that they do not occupy space.
    private func withdraw(_ added: Set<String>, in assets: Int32, of directory: Int32) {
        // Only while the stored `draft.json` is certainly the one before this attempt.
        do {
            let found = try EditorDraftIO.status(EditorDraftFolder.manifest, in: directory)
            guard found.flatMap(EditorDraftIO.Stamp.init) == last?.stamp else { return }
        } catch { return }
        let valid = Set(last?.info.resources.map(\.content.sha256) ?? [])
        removeFiles(added.subtracting(valid), in: assets)
    }

    /// Only for files this writer added itself.
    private func removeFiles(_ names: some Sequence<String>, in assets: Int32) {
        for name in names
        where (try? EditorDraftIO.removeFile(name, in: assets)) != nil {
            files[name] = nil
            try? store.hooks.step(.resourceRemoved)
        }
    }
}
