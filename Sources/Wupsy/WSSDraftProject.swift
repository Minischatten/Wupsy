import Darwin
import Foundation

// Owns precisely the files written through its exclusive directory ledger.
// No scans, path-prefix ownership guesses, or persistent draft index.
final class WSSDraftOwner: @unchecked Sendable {
    let wallpaperID: UUID
    let token = UUID()
    private let staging: WSSSaveAsStaging
    private let lock = NSLock()
    private var discarded = false
    var root: URL { staging.url }
    init(wallpaperID: UUID) throws {
        self.wallpaperID = wallpaperID
        staging = try WSSSaveAsStaging(
            parent: FileManager.default.temporaryDirectory.resolvingSymlinksInPath(), draft: true)
    }
    func verify() throws {
        lock.lock()
        defer { lock.unlock() }
        guard !discarded else { throw WSSSaveError.targetDisappeared }
        try staging.verifyOwnership()
    }
    fileprivate func write(_ bytes: Data, path: String) throws {
        try staging.write(bytes, path: path, checkpoint: nil)
    }
    fileprivate func place(path: String, _ body: (Int32, String) throws -> Void) throws {
        try staging.place(path: path, body)
    }
    /// The complete state of a first save as a project folder of its own.
    func fill(
        with snapshot: WSSSaveAsSnapshot, for library: URL, step: () throws -> Void
    ) throws {
        let hooks = EditorDraftHooks()
        func volume() throws -> EditorDraftVolume {
            try EditorDraftStore.volume(of: root, hooks: hooks)
        }
        let here = try volume()
        let there = try EditorDraftStore.volume(of: library, hooks: hooks)
        let contents = snapshot.catalog.values.map(EditorDraftFingerprint.init)
        let bytes = Dictionary(
            contents.map { ($0.sha256, $0.bytes) }, uniquingKeysWith: { $1 })
        // The import copies again where it cannot clone. Both must fit before anything starts.
        let imported = try EditorDraftSpace.shared.claim(
            here.allowsClones && here.device == there.device ? [:] : bytes, on: there)
        defer { withExtendedLifetime(imported) {} }
        let space = try EditorDraftSpace.shared.claim(here.allowsClones ? [:] : bytes, on: here)
        for (path, expected) in snapshot.catalog.sorted(by: { $0.key < $1.key }) {
            try Task.checkCancellation()
            try step()
            let input: Int32
            if let generation = snapshot.generations[path] {
                input = try generation.openChecked()
            } else {
                input = try EditorDraftIO.openFile(path, below: snapshot.source.root)
            }
            defer { Darwin.close(input) }
            try place(path: path) {
                guard
                    try EditorDraftIO.duplicate(
                        input, holding: EditorDraftFingerprint(expected), to: $1, in: $0,
                        allowsClones: here.allowsClones, space: space, on: volume)
                else { throw WSSSaveAsError.conflict }
            }
        }
        try write(snapshot.model.encoded(), path: "scene.wss.json")
    }
    func discard() throws {
        lock.lock()
        defer { lock.unlock() }
        guard !discarded else { return }
        try staging.discard()
        discarded = true
    }
    deinit { try? discard() }
}

actor WSSDraftPreparation {
    /// The temporary project of a restored draft that has no original any more or never had
    /// one. Resources are cloned or copied in blocks; the draft itself is only read.
    static func create(
        restoring draft: EditorDraftFolder, _ manifest: EditorDraftManifest, id: UUID
    ) throws -> WSSLoadedEditorProject {
        let resources = manifest.info.resources
        let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        func volume() throws -> EditorDraftVolume {
            try EditorDraftStore.volume(of: temporary, hooks: draft.hooks)
        }
        let target = try volume()
        let copies = draft.isOnVolume(target) ? [] : resources
        let space = try EditorDraftSpace.shared.claim(
            Dictionary(
                copies.map { ($0.content.sha256, $0.content.bytes) }, uniquingKeysWith: { $1 }),
            on: target)
        let owner = try WSSDraftOwner(wallpaperID: id)
        do {
            var placed: [String: EditorDraftInfo.Resource] = [:]
            var renamed: [String: String] = [:]
            var expected: [String: WSSContentFingerprint] = [:]
            for resource in resources {
                try Task.checkCancellation()
                // Two spellings of one name meet on most volumes. One file is enough.
                let key = resource.path.precomposedStringWithCanonicalMapping.lowercased()
                var path = resource.path
                if let other = placed[key] {
                    if other.content == resource.content {
                        renamed[path] = other.path
                        continue
                    }
                    path = WSSEditorAssetGeneration.newPath(
                        extension: URL(fileURLWithPath: path).pathExtension)
                    renamed[resource.path] = path
                }
                placed[key] = placed[key] ?? resource
                try owner.place(path: path) {
                    try draft.place(resource, in: $0, as: $1, space: space, on: volume)
                }
                expected[path] = WSSContentFingerprint(resource.content)
                try draft.hooks.restore(.resourcePlaced)
            }
            var scene = try manifest.scene.replacingResources(renamed)
            // The name in the library may differ from the one in the scene.
            scene.title = (try? WSSSaveAsSnapshot.title(manifest.info.title)) ?? scene.title
            try owner.write(scene.encoded(), path: "scene.wss.json")
            let item = Wallpaper(
                id: id, title: scene.title,
                path: owner.root.appendingPathComponent("scene.wss.json").path,
                root: owner.root.path, kind: .scene, sceneSource: .nativeWSS)
            let project = try WSSEditorProjectLoader.read(
                handle: WSSProjectHandle(
                    wallpaper: item, root: owner.root, entry: item.url, origin: .draft,
                    draftOwner: owner))
            guard project.document == scene, project.diskBasis.assets == expected else {
                throw EditorDraftError.sourceChanged(path: "scene.wss.json")
            }
            return project
        } catch {
            do { try owner.discard() } catch { throw WSSSaveAsError.cleanup }
            throw error
        }
    }

    func create(libraryImage: Wallpaper) async throws -> (
        WSSLoadedEditorProject, WSSImageReplacementTarget
    ) {
        guard libraryImage.kind == .image, let managed = libraryImage.managed else {
            throw WSSEditorOpenError.unavailable
        }
        let basis = WSSImageReplacementTarget(
            wallpaper: libraryImage,
            fingerprint: WSSContentFingerprint(
                try WSSAssetIO.read(
                    root: URL(fileURLWithPath: libraryImage.root), path: managed.entry,
                    limit: WSSImageImporter.inputLimit)))
        let project = try await create(image: libraryImage.url, title: libraryImage.title)
        do {
            try basis.verify([libraryImage])
            return (project, basis)
        } catch {
            try project.handle.draftOwner?.discard()
            throw error
        }
    }

    func create(image url: URL, title proposedTitle: String? = nil) async throws
        -> WSSLoadedEditorProject
    {
        let generation = try await WSSImageImporter().load(url)
        try Task.checkCancellation()
        let id = UUID()
        let owner = try WSSDraftOwner(wallpaperID: id)
        do {
            let stem = url.deletingPathExtension().lastPathComponent
            let title =
                (try? WSSSaveAsSnapshot.title(proposedTitle ?? stem)) ?? "Untitled Wallpaper"
            let width = generation.width
            let height = generation.height
            // Decode through the same strict DTO boundary as any native project.
            let json: [String: Any] = [
                "format": "wss-scene", "version": 1, "title": title,
                "canvas": ["width": width, "height": height], "background": [0, 0, 0],
                "layers": [
                    [
                        "type": "image", "image": generation.path,
                        "transform": [
                            "center": [Double(width) / 2, Double(height) / 2],
                            "size": [width, height], "scale": [1, 1], "rotation": 0,
                        ],
                        "opacity": 1, "visible": true, "composition": "sourceOver",
                        "effects": [] as [String],
                    ]
                ],
            ]
            var model = try WSSSceneDocumentV1.decode(
                data: JSONSerialization.data(withJSONObject: json))
            if case .image(var image) = model.layers[0].content {
                image.name = WSSImageLayerName.fromSource(url)
                image.definition = generation.definition
                model.layers[0].content = .image(image)
            }
            try owner.write(generation.read(), path: generation.path)
            try owner.write(model.encoded(), path: "scene.wss.json")
            let item = Wallpaper(
                id: id, title: title,
                path: owner.root.appendingPathComponent("scene.wss.json").path,
                root: owner.root.path,
                kind: .scene, sceneSource: .nativeWSS)
            let handle = WSSProjectHandle(
                wallpaper: item, root: owner.root, entry: item.url,
                origin: .draft, draftOwner: owner)
            let project = try WSSEditorProjectLoader.read(handle: handle)
            try Task.checkCancellation()
            return project
        } catch {
            do { try owner.discard() } catch { throw WSSSaveAsError.cleanup }
            throw error
        }
    }
}
