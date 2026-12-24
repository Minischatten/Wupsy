import AVFoundation
import Darwin
import Foundation

// File work runs off the main actor. Final names are claimed with an exclusive
// same-volume rename, so collisions never replace an existing wallpaper.
actor ManagedWallpaperStore {
    nonisolated let supportRoot: URL
    nonisolated private let rootWasSymlink: Bool
    nonisolated let storage: URL
    nonisolated var wallpaperRoot: URL { supportRoot.appendingPathComponent("Wallpapers") }

    enum ImportStage {
        case sourcePublished, libraryPersistence
    }
    private let beforeMovePersistence: () throws -> Void
    private let importCheckpoint: (ImportStage) throws -> Void
    private let webVolume: WebImportVolume
    /// Above it, the first save of a restored draft goes through the import. Tests lower it.
    private let regularSaveLimit: Int

    init(
        storage: URL, webVolume: WebImportVolume = .system,
        regularSaveLimit: Int = WSSSaveAsPreparation.projectLimit,
        importCheckpoint: @escaping (ImportStage) throws -> Void = { _ in }
    ) {
        self.init(
            storage: storage, beforeMovePersistence: {}, webVolume: webVolume,
            regularSaveLimit: regularSaveLimit, importCheckpoint: importCheckpoint)
    }

    init(
        storage: URL, beforeMovePersistence: @escaping () throws -> Void,
        webVolume: WebImportVolume = .system,
        regularSaveLimit: Int = WSSSaveAsPreparation.projectLimit,
        importCheckpoint: @escaping (ImportStage) throws -> Void = { _ in }
    ) {
        self.regularSaveLimit = regularSaveLimit
        self.beforeMovePersistence = beforeMovePersistence
        self.importCheckpoint = importCheckpoint
        self.webVolume = webVolume
        let requestedRoot = storage.deletingLastPathComponent().standardizedFileURL
        let attributes = try? FileManager.default.attributesOfItem(atPath: requestedRoot.path)
        rootWasSymlink = attributes?[.type] as? FileAttributeType == .typeSymbolicLink
        supportRoot = requestedRoot.resolvingSymlinksInPath()
        self.storage = supportRoot.appendingPathComponent(storage.lastPathComponent)
    }

    nonisolated private func checkRoot() throws {
        guard !rootWasSymlink else {
            throw ImportFailure.message(
                "Application Support library root is a symlink; refusing managed file operations.")
        }
        try Self.checkPath(supportRoot)
    }
    nonisolated static func components(_ path: String) throws -> [String] {
        let pieces = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !pieces.isEmpty,
            pieces.allSatisfy({
                !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\\") && !$0.contains("\0")
            })
        else {
            throw ImportFailure.message("Unsafe managed wallpaper path.")
        }
        return pieces
    }
    nonisolated static func checkPath(_ url: URL) throws {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes?[.type] as? FileAttributeType != .typeSymbolicLink,
            url.standardizedFileURL.resolvingSymlinksInPath().path == url.standardizedFileURL.path
        else {
            throw ImportFailure.message("Unsafe symlink in wallpaper library path.")
        }
    }
    nonisolated func folder(for location: ManagedWallpaperLocation) throws -> URL {
        let parts = try Self.components(location.directory)
        guard parts.count == 2, ["Media", "Web", "WSS"].contains(parts[0])
        else {
            throw ImportFailure.message(
                "Unsafe managed wallpaper directory; refusing to access or delete a library root.")
        }
        let target = wallpaperRoot.appendingPathComponent(location.directory, isDirectory: true)
        try checkRoot()
        try Self.checkPath(target)
        return target
    }
    nonisolated func resolve(_ item: Wallpaper) throws -> Wallpaper {
        guard let location = item.managed else { return item }
        _ = try Self.components(location.entry)
        let root = try folder(for: location)
        let entry = root.appendingPathComponent(location.entry)
        try Self.checkPath(entry)
        var result = item
        result.root = root.path
        result.path = entry.path
        return result
    }
    /// One entry only: refuses a link or a special file.
    private nonisolated static func inspectEntry(_ url: URL) throws {
        let info = try url.resourceValues(forKeys: [
            .isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey,
        ])
        guard info.isSymbolicLink != true else {
            throw WallpaperImportDiagnostic(
                .unsafePath, disposition: .invalidOrUnsafe, file: url.lastPathComponent)
        }
        guard info.isDirectory == true || info.isRegularFile == true else {
            throw WallpaperImportDiagnostic(
                .unsafePath, disposition: .invalidOrUnsafe, file: url.lastPathComponent,
                detail: "Special file")
        }
    }
    nonisolated static func inspectTree(_ root: URL, cancellable: Bool = true) throws {
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey]
        try inspectEntry(root)
        if try root.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
            // Explicit traversal propagates directory read errors instead of silently
            // accepting an incomplete enumeration.
            var pending = [root]
            while let directory = pending.popLast() {
                if cancellable { try Task.checkCancellation() }
                for child in try FileManager.default.contentsOfDirectory(
                    at: directory, includingPropertiesForKeys: Array(keys))
                {
                    try inspectEntry(child)
                    if try child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
                        pending.append(child)
                    }
                }
            }
        }
    }
    nonisolated func load() throws -> [Wallpaper] {
        try LibraryMetadataRecovery.requireReadable(root: supportRoot)
        try checkRoot()
        try Self.checkPath(storage)
        return try JSONDecoder().decode([Wallpaper].self, from: Data(contentsOf: storage)).map {
            try resolve($0)
        }
    }
    nonisolated static func readableName(_ title: String) -> String {
        let cleaned = title.precomposedStringWithCanonicalMapping.unicodeScalars.map {
            CharacterSet.controlCharacters.contains($0) || "/\\:".unicodeScalars.contains($0)
                ? "-" : String($0)
        }.joined().trimmingCharacters(
            in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        var name = ""
        var count = 0
        for character in cleaned {
            let size = String(character).utf8.count
            guard count + size <= 120 else { break }
            name.append(character)
            count += size
        }
        return name.isEmpty ? "Wallpaper" : name
    }
    private func validate(_ item: Wallpaper) async throws {
        switch item.kind {
        case .scene:
            guard item.sceneSource == .nativeWSS else {
                throw SceneError.unsupported("legacy scene")
            }
            _ = try await WSSStaticPreparation.shared.prepare(item)
        case .video:
            guard try await AVURLAsset(url: item.url).load(.isPlayable) else {
                throw ImportFailure.message("This video cannot be played by macOS.")
            }
        case .image:
            try await validatePicture(item.url)
        case .web:
            if item.url.pathExtension.lowercased() == "gif" {
                try await validatePicture(item.url)
            }
            guard FileManager.default.isReadableFile(atPath: item.path) else {
                throw ImportFailure.message("The wallpaper file is not readable.")
            }
        }
    }
    /// Limits and completeness are checked before any pixel is decoded.
    private func validatePicture(_ url: URL) async throws {
        try MediaResourceCheck.inspectImport(url)
        guard await ImageLoader.shared.image(url, maxPixel: 64) != nil else {
            throw MediaResourceError.undecodable
        }
    }
    private func persist(_ items: [Wallpaper]) throws {
        try LibraryMetadataRecovery.requireReadable(root: supportRoot)
        do {
            try checkRoot()
            try Self.checkPath(storage)
            try FileManager.default.createDirectory(
                at: supportRoot, withIntermediateDirectories: true)
            try JSONEncoder().encode(items).write(to: storage, options: .atomic)
        } catch {
            throw ImportFailure.message(
                "Could not update library.json: \(error.localizedDescription)")
        }
    }
    /// Large web project folders are copied only after `confirm` agrees; without a
    /// confirmation handler they are not imported.
    func importWallpaper(
        _ input: URL, existing: [Wallpaper],
        confirm: @escaping @Sendable (WebImportConfirmation) async -> Bool = { _ in false }
    ) async throws -> Wallpaper {
        do {
            return try await performImport(input, existing: existing, confirm: confirm)
        } catch is CancellationError { throw CancellationError() } catch {
            if error is WSSDocumentError || error is WSSSceneError || error is WSSMaskError
                || error is WSSSlimeTimingError || error is WSSSlimePuddleError
                || error is MediaResourceError || error is WebImportError
            {
                throw error
            }
            throw WallpaperImportDiagnostic.wrapping(error, as: .storage)
        }
    }
    /// `check` sees the published files before the library knows them; an error takes the
    /// whole import back.
    private func performImport(
        _ input: URL, existing: [Wallpaper], id: UUID = UUID(),
        confirm: @Sendable (WebImportConfirmation) async -> Bool = { _ in false },
        check: (Wallpaper) throws -> Void = { _ in }
    ) async throws -> Wallpaper {
        let backupLease = try LibraryMutationBarrier.shared.mutation()
        defer { withExtendedLifetime(backupLease) {} }
        guard input.isFileURL else { throw WallpaperImportDiagnostic(.unsupportedSource) }
        try checkRoot()
        let fileManager = FileManager.default
        let inputValues: URLResourceValues
        do {
            inputValues = try input.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
        } catch {
            throw WallpaperImportDiagnostic.wrapping(error, as: .unsupportedSource)
        }
        guard inputValues.isSymbolicLink != true else {
            throw WallpaperImportDiagnostic(
                .unsafePath, disposition: .invalidOrUnsafe, file: input.lastPathComponent)
        }
        // A web project folder is only walked after its start page was found, with
        // its own limits. A native scene is never walked: its folder and manifest
        // are checked here, every referenced path where it is opened.
        let manifest = WallpaperImporter.nativeEntry(for: input)
        let webFolder = inputValues.isDirectory == true && manifest == nil
        if let manifest {
            try Self.inspectEntry(manifest.deletingLastPathComponent())
            try Self.inspectEntry(manifest)
        } else if !webFolder {
            try Self.inspectTree(input)
        }
        let source = try WallpaperImporter.resolve(input)
        let web = source.kind == .web && source.url.pathExtension.lowercased() != "gif"
        // Only an explicitly selected folder authorizes copying a web project tree.
        // A selected HTML file brings no siblings, whatever it may reference.
        let project = source.kind == .scene || (web && webFolder)
        let category = source.sceneSource == .nativeWSS ? "WSS" : web ? "Web" : "Media"
        let originalRoot = URL(fileURLWithPath: source.root).standardizedFileURL
        if project {
            let parent = originalRoot.pathComponents
            guard !wallpaperRoot.pathComponents.starts(with: parent) else {
                throw ImportFailure.message(
                    "The source project contains the managed library; recursive import refused.")
            }
        }
        var approved: WebProjectMetrics?
        if webFolder {
            approved = try await approveWebProject(originalRoot, confirm: confirm)
        }
        try await validate(source)
        let entry: String
        if project {
            let parts = source.url.pathComponents
            guard parts.starts(with: originalRoot.pathComponents),
                parts.count > originalRoot.pathComponents.count
            else {
                throw ImportFailure.message("Unsafe source project entry.")
            }
            entry = parts.dropFirst(originalRoot.pathComponents.count).joined(separator: "/")
        } else {
            entry = source.url.lastPathComponent
        }
        try Self.checkPath(wallpaperRoot)
        let area = wallpaperRoot.appendingPathComponent(category, isDirectory: true)
        try Self.checkPath(area)
        do { try fileManager.createDirectory(at: area, withIntermediateDirectories: true) } catch {
            throw ImportFailure.message(
                "Could not create managed wallpaper destination: \(error.localizedDescription)")
        }
        // What the import is about to do is on the volume before the first copied byte.
        let title =
            source.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (project
                ? originalRoot.lastPathComponent
                : source.url.deletingPathExtension().lastPathComponent)
            : source.title
        let name = Self.readableName(title)
        func target(_ number: Int) -> String {
            category + "/" + name + (number == 1 ? "" : " \(number)")
        }
        let operation: WallpaperOperation
        do {
            operation = try WallpaperOperation.begin(
                .importing, wallpaper: id, target: target(1), below: wallpaperRoot)
        } catch {
            throw ImportFailure.message(
                "Could not create temporary wallpaper destination: \(WallpaperOperation.describe(error))"
            )
        }
        do {
            let staging = operation.payload
            do {
                if source.kind == .scene {
                    try Self.copyScene(from: originalRoot, to: staging)
                } else if project {
                    try fileManager.copyItem(at: originalRoot, to: staging)
                } else {
                    try fileManager.createDirectory(at: staging, withIntermediateDirectories: false)
                    let copy = staging.appendingPathComponent(entry)
                    try fileManager.copyItem(at: source.url, to: copy)
                    // A source swapped for a folder after selection must not bring a tree.
                    guard
                        try copy.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
                    else {
                        throw WallpaperImportDiagnostic(
                            .unsafePath, disposition: .invalidOrUnsafe, file: entry)
                    }
                }
                if let approved {
                    // The source may have changed while it was confirmed or copied.
                    try webVolume.measure(staging, destination: wallpaperRoot)
                        .verifyCopy(of: approved)
                } else {
                    try Self.inspectTree(staging)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as WebImportError {
                throw error
            } catch let error as WSSDocumentError {
                throw error
            } catch {
                throw WallpaperImportDiagnostic.wrapping(error, as: .storage)
            }
            var item = Wallpaper(
                id: id, title: title, path: staging.appendingPathComponent(entry).path,
                root: staging.path, kind: source.kind, sceneSource: source.sceneSource)
            try await validate(item)
            try Task.checkCancellation()
            for number in 1...10_000 {
                let directory = target(number)
                let location = ManagedWallpaperLocation(directory: directory, entry: entry)
                let final = try folder(for: location)
                guard WallpaperOperation.isFree(directory, below: wallpaperRoot) else { continue }
                do {
                    try operation.recordContent(target: directory)
                    guard try operation.publish() else { continue }
                } catch {
                    throw WallpaperImportDiagnostic.wrapping(error, as: .publish)
                }
                item.managed = location
                do {
                    item = try resolve(item)
                    try importCheckpoint(.sourcePublished)
                    try check(item)
                    // Re-read after validation awaits so another completed import cannot
                    // be lost, even when the actor was re-entered during media validation.
                    let current =
                        fileManager.fileExists(atPath: storage.path) ? try load() : existing
                    try importCheckpoint(.libraryPersistence)
                    try Task.checkCancellation()
                    guard !current.contains(where: { $0.id == id }) else {
                        throw WSSSaveAsError.collision
                    }
                    try persist(current + [item])
                } catch {
                    // Remove only this import's freshly claimed directory, never a preexisting one.
                    let original = error
                    do {
                        guard try folder(for: location) == final else {
                            throw WallpaperImportDiagnostic(
                                .unsafePath, disposition: .invalidOrUnsafe)
                        }
                        try operation.withdraw()
                    } catch {
                        throw WallpaperImportDiagnostic(
                            .rollback, disposition: .invalidOrUnsafe,
                            detail: "Import: \(original); rollback: \(error)")
                    }
                    throw original
                }
                // COMMIT happened. If anything is uncertain, the record stays and the next
                // start removes it.
                do {
                    try WallpaperOperation.settle(storage)
                    try operation.finish()
                } catch {}
                return item
            }
            throw ImportFailure.message("Could not find an unused wallpaper name.")
        } catch {
            let original = error
            var cleanupFailures: [String] = []
            do { try operation.dispose() } catch {
                cleanupFailures.append("Source staging: \(error)")
            }
            if !cleanupFailures.isEmpty {
                throw WallpaperImportDiagnostic(
                    .cleanup, disposition: .invalidOrUnsafe,
                    detail:
                        "Import: \(original); cleanup: \(cleanupFailures.joined(separator: "; "))")
            }
            throw original
        }
    }
    /// Measures a web project folder, asks for confirmation where its size calls for
    /// one, and checks the free space. Returns what the copy is compared with.
    private func approveWebProject(
        _ root: URL, confirm: @Sendable (WebImportConfirmation) async -> Bool
    ) async throws -> WebProjectMetrics {
        var metrics = try webVolume.measure(root, destination: wallpaperRoot)
        if metrics.needsConfirmation {
            let name = root.lastPathComponent
            guard
                await confirm(.init(name: name, files: metrics.files, bytes: metrics.bytes))
            else { throw WebImportError.cancelled(name) }
            try Task.checkCancellation()
            // The confirmation may have been open for a long time.
            let current = try webVolume.measure(root, destination: wallpaperRoot)
            try current.verifyCopy(of: metrics)
            metrics = current
        }
        try webVolume.requireSpace(for: metrics, destination: wallpaperRoot)
        return metrics
    }
    /// A native scene brings its manifest and the files the manifest refers to,
    /// nothing else. Sources are opened without following links.
    private static func copyScene(from root: URL, to staging: URL) throws {
        let manifest = "scene.wss.json"
        let lock = WSSProjectLock.reading(root)
        defer { lock?.release() }
        let bytes = try WSSNativeAssets(root: root).read(
            manifest, limit: WSSSceneDocumentV1.byteLimit)
        let document = try WSSSceneDocumentV1.decode(data: bytes)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
        try bytes.write(to: staging.appendingPathComponent(manifest), options: .withoutOverwriting)
        for path in document.referencedPaths.sorted() {
            try Task.checkCancellation()
            try WallpaperOperation.step(.copying)
            try WSSNativeAssets.validatePath(path)
            let target = staging.appendingPathComponent(path)
            // Spellings that name one file on this volume are copied once.
            if FileManager.default.fileExists(atPath: target.path) { continue }
            try FileManager.default.createDirectory(
                at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try copyReference(path, below: root, to: target)
        }
    }
    private static func copyReference(_ path: String, below root: URL, to target: URL) throws {
        var parts = try components(path)
        let name = parts.removeLast()
        var directory = try WSSAssetIO.directory(root)
        defer { Darwin.close(directory) }
        func refusal() -> WSSDocumentError {
            errno == ENOENT ? .missingAsset(path) : .unsafePath(path)
        }
        for part in parts {
            let next = openat(directory, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
            guard next >= 0 else { throw refusal() }
            Darwin.close(directory)
            directory = next
        }
        let source = openat(directory, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard source >= 0 else { throw refusal() }
        defer { Darwin.close(source) }
        var info = stat()
        guard fstat(source, &info) == 0, info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else {
            throw WSSDocumentError.unsafePath(path)
        }
        // A clone where the volume allows it, otherwise a copy of the content.
        if fclonefileat(source, AT_FDCWD, target.path, 0) == 0 { return }
        let output = open(target.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o644)
        guard output >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { Darwin.close(output) }
        guard fcopyfile(source, output, nil, copyfile_flags_t(COPYFILE_DATA)) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }
    /// Reads and commits without suspension on this actor. Never accepts a UI snapshot.
    func move(wallpaperID: UUID, relativeTo targetID: UUID, placement: LibraryMovePlacement)
        throws -> [Wallpaper]
    {
        let lease = try LibraryMutationBarrier.shared.mutation()
        defer { withExtendedLifetime(lease) {} }
        try Task.checkCancellation()
        let current = try load()
        let reordered = try LibraryMove.reordered(
            current, wallpaperID: wallpaperID, relativeTo: targetID, placement: placement)
        if reordered != current {
            try beforeMovePersistence()
            try persist(reordered)
        }
        return reordered
    }

    /// Edits metadata only; media and native projects are deliberately not inspected.
    func rename(wallpaperID: UUID, newTitle: String) throws -> Wallpaper {
        let backupLease = try LibraryMutationBarrier.shared.mutation()
        defer { withExtendedLifetime(backupLease) {} }
        let title = try WallpaperTitle.normalized(newTitle)
        var current = try load()
        let matches = current.indices.filter { current[$0].id == wallpaperID }
        guard matches.count == 1, let index = matches.first else {
            throw ImportFailure.message(
                "The wallpaper no longer exists or its identity is ambiguous.")
        }
        if current[index].title != title {
            current[index].title = title
            try persist(current)
        }
        return current[index]
    }

    func remove(_ item: Wallpaper, existing: [Wallpaper]) throws -> String? {
        let backupLease = try LibraryMutationBarrier.shared.mutation()
        defer { withExtendedLifetime(backupLease) {} }
        let current = FileManager.default.fileExists(atPath: storage.path) ? try load() : existing
        guard let saved = current.first(where: { $0.id == item.id }), saved.managed == item.managed,
            saved.path == item.path, saved.root == item.root
        else {
            throw ImportFailure.message(
                "Wallpaper entry changed; refusing to remove a different item.")
        }
        let remaining = current.filter { $0.id != item.id }
        guard let location = item.managed else {
            try persist(remaining)
            return nil
        }
        guard current.filter({ $0.managed?.directory == location.directory }).count == 1 else {
            throw ImportFailure.message(
                "Managed wallpaper ownership is ambiguous; refusing to delete.")
        }
        let resolved = try resolve(item)
        guard item.root == resolved.root, item.path == resolved.path else {
            throw ImportFailure.message(
                "Managed wallpaper paths do not match ownership; refusing to delete.")
        }
        let folder = try folder(for: location)
        guard FileManager.default.fileExists(atPath: folder.path) else {
            try persist(remaining)
            return nil
        }
        try Self.inspectTree(folder)
        let operation: WallpaperOperation
        do {
            var info = stat()
            guard lstat(folder.path, &info) == 0 else { throw EditorDraftIO.failure("inspect") }
            operation = try WallpaperOperation.begin(
                .removing, wallpaper: item.id, target: location.directory, below: wallpaperRoot,
                content: .init(folder: .init(info), files: nil))
            do { try operation.take() } catch {
                try? operation.finish()
                throw error
            }
        } catch {
            throw ImportFailure.message(
                "Could not set the wallpaper aside: \(WallpaperOperation.describe(error))")
        }
        do { try persist(remaining) } catch {
            do { try operation.putBack() } catch let recoveryError {
                throw ImportFailure.message(
                    "Library update failed; managed files retained at \(operation.payload.path). Restore failed: \(WallpaperOperation.describe(recoveryError))"
                )
            }
            try? operation.finish()
            throw error
        }
        do {
            // Only now the last copy may go. A failure leaves it to the next start.
            try WallpaperOperation.settle(storage)
            try operation.dispose()
            return nil
        } catch {
            return
                "Entry removed, but managed files could not be cleaned up: \(WallpaperOperation.describe(error))"
        }
    }
}

extension ManagedWallpaperStore {
    func saveWSSAs(
        _ snapshot: WSSSaveAsSnapshot, id requestedID: UUID? = nil,
        checkpoint: WSSSaveAsCheckpoint? = nil
    ) async throws -> WSSSaveAsReceipt {
        guard snapshot.publication.replacement == nil, snapshot.source.origin != .draft else {
            throw WSSSaveAsError.conflict
        }
        return try await publishWSSProject(
            snapshot, id: requestedID ?? snapshot.destinationID,
            ownedDraft: false, checkpoint: checkpoint)
    }
    func publishWSSDraft(
        _ snapshot: WSSSaveAsSnapshot,
        checkpoint: WSSSaveAsCheckpoint? = nil
    ) async throws -> WSSSaveAsReceipt {
        guard snapshot.source.origin == .draft, snapshot.destinationID == snapshot.source.id else {
            throw WSSSaveAsError.conflict
        }
        if snapshot.isRestored, snapshot.publication.replacement == nil {
            do { try snapshot.checkBudget(limit: regularSaveLimit) } catch WSSSaveAsError.budget {
                return try await importRestoredDraft(snapshot, checkpoint: checkpoint)
            }
        }
        return try await publishWSSProject(
            snapshot, id: snapshot.destinationID,
            ownedDraft: true, checkpoint: checkpoint)
    }
    /// The first save of a restored wallpaper above the project limit of a regular save: the
    /// state is put together in a temporary folder and goes through the WSS import, which
    /// has its own checks. Files are cloned or copied in blocks.
    private func importRestoredDraft(
        _ snapshot: WSSSaveAsSnapshot, checkpoint: WSSSaveAsCheckpoint?
    ) async throws -> WSSSaveAsReceipt {
        guard let owner = snapshot.source.draftOwner,
            snapshot.diskBasis.identity.draftToken == owner.token
        else { throw WSSSaveAsError.conflict }
        do {
            try checkRoot()
            try owner.verify()
            let export = try WSSDraftOwner(wallpaperID: snapshot.destinationID)
            defer { try? export.discard() }
            try checkpoint?(.staging)
            try export.fill(with: snapshot, for: wallpaperRoot) { try checkpoint?(.resourceRead) }
            try checkpoint?(.preparation)
            let existing =
                FileManager.default.fileExists(atPath: storage.path) ? try load() : []
            var published: WSSLoadedEditorProject?
            _ = try await performImport(
                export.root, existing: existing, id: snapshot.destinationID,
                check: { item in
                    try checkpoint?(.finalValidation)
                    let project = try WSSEditorProjectLoader.read(item)
                    guard project.document == snapshot.model,
                        project.diskBasis.assets == snapshot.catalog
                    else { throw WSSSaveAsError.invalid }
                    published = project
                    try checkpoint?(.libraryCommit)
                })
            // COMMIT happened: from here on nothing may turn it into an unsaved result.
            guard let published else { throw WSSSaveAsError.invalid }
            try? checkpoint?(.afterCommit)
            return WSSSaveAsReceipt(
                operationID: snapshot.operationID, project: published, warnings: [])
        } catch let error as WSSSaveAsError {
            throw error
        } catch let error as CancellationError {
            throw error
        } catch {
            if let fault = WSSEditorResourceFault(error) {
                throw WSSSaveAsError.editorResource(fault, firstSave: true)
            }
            // Nothing of it is in the library: the import takes its files back.
            throw WSSSaveAsError.storage
        }
    }
    private func publishWSSProject(
        _ snapshot: WSSSaveAsSnapshot, id: UUID,
        ownedDraft: Bool, checkpoint: WSSSaveAsCheckpoint?
    ) async throws -> WSSSaveAsReceipt {
        let replacement = snapshot.publication.replacement
        let entryID = replacement?.wallpaper.id ?? id
        let backupLease = try LibraryMutationBarrier.shared.mutation()
        defer { withExtendedLifetime(backupLease) {} }
        func readLibrary() throws -> (bytes: Data?, items: [Wallpaper]) {
            try checkRoot()
            let directory = try WSSAssetIO.directory(supportRoot)
            defer { Darwin.close(directory) }
            let file = openat(
                directory, storage.lastPathComponent, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
            guard file >= 0 else {
                guard errno == ENOENT else { throw WSSSaveAsError.library }
                return (nil, [])
            }
            defer { Darwin.close(file) }
            let bytes = try WSSAssetIO.read(file, limit: WSSSaveAsPreparation.projectLimit)
            return (
                bytes,
                try JSONDecoder().decode([Wallpaper].self, from: bytes).map { try resolve($0) }
            )
        }
        func verifySource(_ items: [Wallpaper]) throws {
            if ownedDraft {
                try replacement?.verify(items)
                guard let owner = snapshot.source.draftOwner,
                    snapshot.diskBasis.identity.draftToken == owner.token
                else { throw WSSSaveAsError.conflict }
                try owner.verify()
                try snapshot.diskBasis.verify(snapshot.source)
                return
            }
            let identity = snapshot.diskBasis.identity
            let matches = items.filter { $0.id == identity.wallpaperID }
            guard let managed = identity.managed, identity.draftToken == nil,
                matches.count == 1, let source = matches.first,
                source.managed == identity.managed, source.sceneSource == identity.source,
                items.filter({ $0.managed?.directory == managed.directory }).count == 1,
                try WSSProjectDiskBasis.Identity(WSSExistingProjectResolver.resolve(source))
                    == identity
            else { throw WSSSaveAsError.conflict }
            try snapshot.diskBasis.verify(snapshot.source)
        }
        try checkRoot()
        try snapshot.checkBudget()
        if ownedDraft {
            try FileManager.default.createDirectory(
                at: wallpaperRoot, withIntermediateDirectories: true)
            try checkRoot()
        }
        let initial = try readLibrary().items
        try verifySource(initial)
        let location = ManagedWallpaperLocation(
            directory: "WSS/" + id.uuidString, entry: "scene.wss.json")
        guard
            !initial.contains(where: {
                ($0.id == entryID && replacement == nil)
                    || $0.managed?.directory == location.directory
            })
        else { throw WSSSaveAsError.collision }
        let final = try folder(for: location)
        let root = try WSSAssetIO.directory(wallpaperRoot)
        defer { Darwin.close(root) }
        if mkdirat(root, "WSS", mode_t(0o755)) != 0, errno != EEXIST {
            throw WSSSaveAsError.storage
        }
        guard fsync(root) == 0 else { throw WSSSaveAsError.storage }
        let item = Wallpaper(
            id: entryID, title: snapshot.model.title,
            path: final.appendingPathComponent("scene.wss.json").path, root: final.path,
            kind: .scene, managed: location, sceneSource: .nativeWSS)
        let staging: WSSSaveAsStaging
        do {
            let place = wallpaperRoot
            staging = try await WSSSaveAsPreparation().prepare(
                snapshot, item: item, checkpoint: checkpoint,
                begin: {
                    try WallpaperOperation.begin(
                        replacement == nil ? .saving : .replacing, wallpaper: entryID,
                        target: location.directory, below: place)
                })
        } catch let error as WSSSaveAsError { throw error } catch { throw WSSSaveAsError.conflict }
        do {
            try checkRoot()
            try verifySource(readLibrary().items)
            try checkpoint?(.projectPublish)
            try verifySource(readLibrary().items)
            try Task.checkCancellation()
            try staging.publish(to: id.uuidString)
            try checkpoint?(.finalValidation)
            let project = try WSSEditorProjectLoader.read(item)
            guard project.document == snapshot.model, project.diskBasis.assets == snapshot.catalog
            else { throw WSSSaveAsError.invalid }
            try checkpoint?(.libraryPersistence)
            // Re-read after preparation's await and project publication. Preserve every
            // entry committed by another actor operation while preparation was running.
            let library = try readLibrary()
            let before = library.bytes
            var current = library.items
            try verifySource(current)
            guard
                !current.contains(where: {
                    $0.managed?.directory == location.directory
                        || ($0.id == entryID && replacement == nil)
                })
            else { throw WSSSaveAsError.collision }
            try project.diskBasis.verify(project.handle)
            if let replacement {
                guard let index = current.firstIndex(where: { $0.id == replacement.wallpaper.id })
                else {
                    throw WSSImagePublicationError.conflict
                }
                current[index] = item
            } else {
                current.append(item)
            }
            let warnings = try WSSSaveAsLibraryWriter.commit(
                before: before, after: JSONEncoder().encode(current), storage: storage,
                checkpoint: checkpoint,
                precommit: {
                    try verifySource(readLibrary().items)
                    try project.diskBasis.verify(project.handle)
                })
            staging.finishPublication(storage)
            return WSSSaveAsReceipt(
                operationID: snapshot.operationID, project: project, warnings: warnings)
        } catch {
            if !staging.published {
                do { try staging.discard() } catch { throw WSSSaveAsError.cleanup }
            } else {
                do {
                    let current = try readLibrary().items
                    guard
                        !current.contains(where: {
                            $0.managed?.directory == location.directory
                                || ($0.id == entryID && replacement == nil)
                        })
                    else { throw WSSSaveAsError.cleanup }
                    try staging.rollbackUnregisteredPublication()
                } catch {
                    // The record stays, so the next start decides again. A copy keeps its
                    // own message, which says that a folder may remain.
                    if ownedDraft { throw WSSSaveAsError.cleanup }
                }
            }
            if let known = error as? WSSImagePublicationError { throw known }
            if let known = error as? WSSSaveAsError { throw known }
            throw staging.published ? WSSSaveAsError.library : WSSSaveAsError.invalid
        }
    }
}
