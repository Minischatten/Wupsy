import Darwin
import Foundation

/// Why a draft cannot be restored now. Its files are unchanged in every case.
enum EditorDraftRecoveryError: Error, Equatable {
    case damaged(EditorDraftDamage)
    case newerFormat(version: Int)
    /// The original is open with changes of its own, which must be decided first.
    case originalIsEdited
}

/// One draft of an earlier run, as the recovery window will show it.
struct EditorDraftEntry: Identifiable, Equatable {
    enum Original: Equatable {
        /// The wallpaper was never saved.
        case none
        /// As far as the scene file and the presence of its files tell. The content of large
        /// files is compared only when restoring.
        case unchanged
        /// Changed, replaced, or saved in another state than this draft.
        case changed
        /// No longer in the library, or its files cannot be read.
        case missing
    }
    enum State: Equatable {
        case ready(Original)
        case damaged(EditorDraftDamage)
        case newerFormat(version: Int)
        /// Open in an editor of this or another Wupsy process.
        case inUse
        /// Could not be examined at the moment.
        case unreadable(EditorDraftError)
    }
    let id: UUID
    let state: State
    /// To be shown in the Finder.
    let folder: URL
    var title: String?
    var savedAt: Date?
    /// The library wallpaper this draft belongs to, if it is still there.
    var original: UUID?
    var bytes = 0
    /// An earlier attempt to restore it ended before the editor was open.
    var wasInterrupted = false
    var canRestore: Bool {
        if case .ready = state { return true }
        return false
    }
}

/// A completely checked draft whose lock is held until an editor takes it over.
struct EditorDraftClaim {
    let folder: EditorDraftFolder
    let manifest: EditorDraftManifest
    let original: EditorDraftEntry.Original
    /// The library wallpaper this draft belongs to.
    let wallpaper: Wallpaper?
    /// The library image that a first save may still replace.
    let replacement: WSSImageReplacementTarget?
    /// For the independent wallpaper; nothing in the library uses it.
    let newID: UUID
}

/// Marks an editor that shows a restored draft, so that it is never mistaken for the
/// original.
struct EditorDraftRestoration: Equatable {
    enum Kind: Equatable {
        /// Unsaved changes of its unchanged original.
        case original
        /// A wallpaper of its own, not in the library before its first save.
        case independent(EditorDraftEntry.Original)
    }
    let draft: UUID
    let kind: Kind
    let savedAt: Date
}

/// What an editor of the unchanged original needs to continue with the draft.
struct EditorDraftInsertion {
    let scene: WSSSceneDocumentV1
    let generations: [WSSEditorAssetGeneration]
    let projectFiles: [String: WSSContentFingerprint]
}

/// Finds, judges and hands out the drafts of earlier runs. Never opens an editor and never
/// changes the library.
actor EditorDraftRecovery {
    let store: EditorDraftStore
    private let library: ManagedWallpaperStore

    init(store: EditorDraftStore, library: ManagedWallpaperStore) {
        self.store = store
        self.library = library
    }

    // MARK: Start

    /// Runs once at the start, after a restore of the library and before an editor opens.
    /// Finishes interrupted removals and removes drafts that are proven to equal their saved
    /// wallpaper. Returns the removed drafts.
    @discardableResult
    func cleanUp() throws -> [UUID] {
        var removed = try store.removeLeftovers()
        let items = try items()
        for id in try store.draftIDs() {
            guard let folder = try? open(id),
                case .ready(let manifest)? = try? folder.state(checkingResources: false),
                (try? isSaved(manifest, in: items)) == true,
                (try? folder.remove()) != nil
            else { continue }
            removed.append(id)
        }
        return removed
    }

    /// All drafts that need a decision, the latest first. Reads no resource, except to prove
    /// that a draft with the saved scene is saved completely and need not be offered.
    func entries() throws -> [EditorDraftEntry] {
        let items = try items()
        return try store.draftIDs().compactMap { try entry($0, items) }.sorted {
            ($0.savedAt ?? .distantPast, $0.id.uuidString)
                > ($1.savedAt ?? .distantPast, $1.id.uuidString)
        }
    }
    /// The latest restorable draft of a wallpaper that is about to be opened normally.
    func entry(forOpening wallpaper: UUID) throws -> EditorDraftEntry? {
        try entries().first { $0.canRestore && $0.original == wallpaper }
    }

    private func items() throws -> [Wallpaper] {
        // Without a library file nothing was ever saved. Any other failure is thrown: an
        // unreadable library must not look like a missing original.
        var info = stat()
        if lstat(library.storage.path, &info) != 0, errno == ENOENT { return [] }
        return try library.load()
    }
    /// Nil for a folder that contains nothing of this format, which is not even locked.
    private func open(_ id: UUID) throws -> EditorDraftFolder? {
        try store.hasOwnFiles(id) ? store.open(id) : nil
    }
    private func entry(_ id: UUID, _ items: [Wallpaper]) throws -> EditorDraftEntry? {
        func entry(_ state: EditorDraftEntry.State) -> EditorDraftEntry {
            EditorDraftEntry(
                id: id, state: state, folder: store.root.appendingPathComponent(id.uuidString))
        }
        do {
            guard let folder = try open(id) else { return nil }
            switch try folder.state(checkingResources: false) {
            case .discarded, .incomplete: return nil
            case .damaged(let damage): return entry(.damaged(damage))
            case .newerFormat(let version): return entry(.newerFormat(version: version))
            case .ready(let manifest):
                if try isSaved(manifest, in: items) { return nil }
                let found = try original(of: manifest, in: items, complete: false)
                var result = entry(.ready(found.state))
                result.title = manifest.info.title
                result.savedAt = Date(timeIntervalSince1970: Double(manifest.info.savedAt))
                result.original = found.wallpaper?.id
                result.bytes = manifest.info.resources.reduce(0) { $0 + $1.content.bytes }
                result.wasInterrupted = try folder.wasInterrupted()
                return result
            }
        } catch EditorDraftError.inUse {
            return entry(.inUse)
        } catch EditorDraftError.missing {
            return nil
        } catch let error as EditorDraftError {
            // One unreadable folder must not hide the others.
            return entry(.unreadable(error))
        }
    }

    // MARK: Comparison with the library

    private func original(
        of manifest: EditorDraftManifest, in items: [Wallpaper], complete: Bool
    ) throws -> (
        state: EditorDraftEntry.Original, wallpaper: Wallpaper?,
        replacement: WSSImageReplacementTarget?
    ) {
        switch manifest.info.base {
        case .library(let id, let scene, let resources):
            guard let item = items.first(where: { $0.id == id }) else {
                return (.missing, nil, nil)
            }
            guard item.kind == .scene else { return (.changed, item, nil) }
            guard let bytes = try projectFile("scene.wss.json", of: item) else {
                return (.missing, item, nil)
            }
            guard EditorDraftFingerprint(WSSContentFingerprint(bytes)) == scene,
                let document = try? WSSSceneDocumentV1.decode(data: bytes)
            else { return (.changed, item, nil) }
            var found: [String: WSSContentFingerprint] = [:]
            for path in document.referencedPaths {
                guard let content = try fingerprint(path, of: item, complete: complete) else {
                    return (.changed, item, nil)
                }
                found[path] = content
            }
            let same = !complete || EditorDraftBase.resourceDigest(found) == resources
            return (same ? .unchanged : .changed, item, nil)
        case .unsaved(let document, let replacing):
            // Saved for the first time, but in another state than this draft.
            if let item = saved(document, in: items) { return (.changed, item, nil) }
            guard let replacing else { return (.none, nil, nil) }
            guard let item = items.first(where: { $0.id == replacing.wallpaper }) else {
                return (.missing, nil, nil)
            }
            guard item.kind == .image, let entry = item.managed?.entry else {
                return (.changed, item, nil)
            }
            guard let found = try fingerprint(entry, of: item, complete: true) else {
                return (.missing, item, nil)
            }
            guard EditorDraftFingerprint(found) == replacing.image else {
                return (.changed, item, nil)
            }
            return (.none, item, WSSImageReplacementTarget(wallpaper: item, fingerprint: found))
        }
    }
    /// The wallpaper that the first save of a document published.
    private func saved(_ document: UUID, in items: [Wallpaper]) -> Wallpaper? {
        items.first {
            // A first save that replaced a library image keeps the identifier of the image.
            $0.id == document || $0.managed?.directory == "WSS/" + document.uuidString
        }
    }
    /// Only true if every byte of the draft is proven to be in the library.
    private func isSaved(_ manifest: EditorDraftManifest, in items: [Wallpaper]) throws -> Bool {
        let item: Wallpaper?
        var scene = manifest.scene
        let isFirstSave: Bool
        switch manifest.info.base {
        case .library(let id, _, _):
            item = items.first { $0.id == id }
            isFirstSave = false
        case .unsaved(let document, _):
            item = saved(document, in: items)
            isFirstSave = true
        }
        guard let item, item.kind == .scene,
            let bytes = try projectFile("scene.wss.json", of: item),
            let stored = try? WSSSceneDocumentV1.decode(data: bytes)
        else { return false }
        // The name was chosen while saving and is not part of the draft.
        if isFirstSave { scene.title = stored.title }
        guard stored == scene else { return false }
        return try manifest.info.resources.allSatisfy {
            guard let found = try fingerprint($0.path, of: item, complete: true) else {
                return false
            }
            return EditorDraftFingerprint(found) == $0.content
        }
    }
    private func projectFile(_ path: String, of item: Wallpaper) throws -> Data? {
        do {
            return try WSSAssetIO.read(
                root: URL(fileURLWithPath: item.root), path: path,
                limit: WSSSceneDocumentV1.byteLimit)
        } catch let error as WSSResourceExhaustion {
            throw EditorDraftIO.failure("read original", error)
        } catch { return nil }
    }
    /// `complete: false` looks only at the presence and size of the file. Nil if there is no
    /// readable file.
    private func fingerprint(_ path: String, of item: Wallpaper, complete: Bool) throws
        -> WSSContentFingerprint?
    {
        do {
            let file = try EditorDraftIO.openFile(path, below: URL(fileURLWithPath: item.root))
            defer { Darwin.close(file) }
            var info = stat()
            guard fstat(file, &info) == 0, EditorDraftIO.isRegular(info),
                info.st_size <= EditorDraftManifest.resourceLimit
            else { return nil }
            let size = Int(info.st_size)
            return WSSContentFingerprint(
                complete
                    ? try EditorDraftIO.fingerprint(of: file, expecting: size)
                    : EditorDraftFingerprint(
                        bytes: size, sha256: String(repeating: "0", count: 64)))
        } catch let error as EditorDraftError {
            if case .storage(_, let code) = error, WSSResourceExhaustion.codes.contains(code) {
                throw error
            }
            return nil
        } catch let error as WSSResourceExhaustion {
            throw EditorDraftIO.failure("read original", error)
        } catch let error as CancellationError {
            throw error
        } catch { return nil }
    }

    // MARK: Decisions

    /// Locks the draft, checks every byte and compares it with the library. The lock ends
    /// with the claim, unless an editor takes the folder over.
    func claim(_ id: UUID) throws -> EditorDraftClaim {
        let folder = try store.open(id)
        // Before the files are read: whatever ends Wupsy from here on is pointed out later.
        // Unusable drafts are not even noted.
        if case .ready = try folder.state(checkingResources: false) {
            try? folder.setRestoring(true)
        }
        do {
            try store.hooks.restore(.noted)
            let manifest: EditorDraftManifest
            switch try folder.state() {
            case .ready(let value): manifest = value
            case .damaged(let damage): throw EditorDraftRecoveryError.damaged(damage)
            case .newerFormat(let version):
                throw EditorDraftRecoveryError.newerFormat(version: version)
            case .discarded, .incomplete: throw EditorDraftError.missing
            }
            let items = try items()
            let found = try original(of: manifest, in: items, complete: true)
            try store.hooks.restore(.verified)
            return EditorDraftClaim(
                folder: folder, manifest: manifest, original: found.state,
                wallpaper: found.wallpaper, replacement: found.replacement,
                newID: newID(for: manifest, draft: id, items))
        } catch {
            try? folder.setRestoring(false)
            throw error
        }
    }
    /// The same identity after every restore, so that a completed first save is recognized
    /// even if the draft could not be updated in between.
    private func newID(
        for manifest: EditorDraftManifest, draft: UUID, _ items: [Wallpaper]
    ) -> UUID {
        var id = draft
        if case .unsaved(let document, _) = manifest.info.base { id = document }
        // A first save that was interrupted may have left its folder without an entry.
        let folder = library.wallpaperRoot.appendingPathComponent("WSS/" + id.uuidString)
        var info = stat()
        let isFree =
            saved(id, in: items) == nil && lstat(folder.path, &info) != 0 && errno == ENOENT
        return isFree ? id : UUID()
    }
    /// A failed restore leaves the draft as it was.
    func release(_ claim: EditorDraftClaim) { try? claim.folder.setRestoring(false) }

    /// Prepares the draft as an unsaved change of its unchanged original. Session resources
    /// get new names, because a save never accepts an existing file as its own. Nil if the
    /// project does not match the draft after all.
    func insertion(of claim: EditorDraftClaim, into project: WSSLoadedEditorProject) throws
        -> EditorDraftInsertion?
    {
        let basis = project.diskBasis
        guard case .library(let id, _, _) = claim.manifest.info.base,
            EditorDraftBase.library(id, basis: basis) == claim.manifest.info.base
        else { return nil }
        let temporary = ProductPaths.current.existingTemporaryRoot()
        let hooks = claim.folder.hooks
        func volume() throws -> EditorDraftVolume {
            try EditorDraftStore.volume(of: temporary, hooks: hooks)
        }
        let missing = claim.manifest.info.resources.filter { basis.assets[$0.path] == nil }
        let target = try volume()
        let copies = claim.folder.isOnVolume(target) ? [] : missing.filter { $0.generation != nil }
        let space = try EditorDraftSpace.shared.claim(
            Dictionary(
                copies.map { ($0.content.sha256, $0.content.bytes) }, uniquingKeysWith: { $1 }),
            on: target)
        var renamed: [String: String] = [:]
        var generations: [WSSEditorAssetGeneration] = []
        var projectFiles: [String: WSSContentFingerprint] = [:]
        for resource in claim.manifest.info.resources {
            try Task.checkCancellation()
            let content = WSSContentFingerprint(resource.content)
            if let known = basis.assets[resource.path] {
                guard known == content else { return nil }
            } else if let generation = resource.generation {
                let new = try WSSEditorAssetGeneration(
                    restoring: resource.content, as: generation
                ) { name, folder in
                    try claim.folder.place(resource, in: folder, as: name, space: space, on: volume)
                }
                generations.append(new)
                renamed[resource.path] = new.path
                try hooks.restore(.resourcePlaced)
            } else {
                guard
                    try fingerprint(
                        resource.path, of: project.handle.wallpaper, complete: true) == content
                else { return nil }
                projectFiles[resource.path] = content
            }
        }
        return EditorDraftInsertion(
            scene: try claim.manifest.scene.replacingResources(renamed), generations: generations,
            projectFiles: projectFiles)
    }
    func independentProject(of claim: EditorDraftClaim) throws -> WSSLoadedEditorProject {
        try WSSDraftPreparation.create(
            restoring: claim.folder, claim.manifest, id: claim.newID)
    }

    /// Deliberate and final. Recorded durably before the files go, so that an interruption
    /// never brings the draft back.
    func discard(_ id: UUID) throws {
        let folder = try store.open(id)
        try folder.markDiscarded()
        // What remains is removed at the next start.
        _ = try? folder.remove()
    }
}
