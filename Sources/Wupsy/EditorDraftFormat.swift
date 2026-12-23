import CryptoKit
import Foundation

// File format of the automatic editor drafts: safety copies of unsaved editor changes.
// Unrelated to `WSSDraftOwner`, the temporary workspace of a never saved wallpaper.
// The contract is described in docs/EDITOR-DRAFTS.md.

enum EditorDraftError: Error, Equatable {
    /// A system call failed. `code` is its errno.
    case storage(step: String, code: Int32)
    /// Another editor or another Wupsy process holds this draft.
    case inUse
    /// The draft does not exist (any more).
    case missing
    /// The folder is no longer the one this owner created or opened.
    case ownershipLost
    /// A resource of the editor could not be read or no longer has its known content.
    case sourceUnavailable(path: String)
    case sourceChanged(path: String)
    /// The request or the stored draft exceeds a limit of the format.
    case limit
    /// The editor's state cannot be stored.
    case invalidRequest(String)
}

/// Why a stored draft cannot be restored. The files stay until they are discarded.
enum EditorDraftDamage: Equatable {
    case unreadable(String)
    case missingResource(path: String)
    case changedResource(path: String)
}

struct EditorDraftFingerprint: Codable, Equatable {
    let bytes: Int
    /// Lowercase hexadecimal; also the name of the resource file.
    let sha256: String
    init(_ fingerprint: WSSContentFingerprint) {
        bytes = fingerprint.byteCount
        sha256 = Self.hex(fingerprint.sha256)
    }
    init(bytes: Int, digest: SHA256.Digest) {
        self.init(bytes: bytes, sha256: Self.hex(digest))
    }
    init(bytes: Int, sha256: String) {
        self.bytes = bytes
        self.sha256 = sha256
    }
    static func hex(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }
    static func isDigest(_ text: String) -> Bool {
        text.utf8.count == 64
            && text.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
    init(from decoder: Decoder) throws {
        try decoder.fields(["bytes", "sha256"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bytes = try c.decode(Int.self, forKey: .bytes)
        sha256 = try c.decode(String.self, forKey: .sha256)
        guard bytes >= 0, Self.isDigest(sha256) else {
            throw WSSDocumentError.invalid("draft fingerprint")
        }
    }
}

/// What the draft was made from. Recovery compares it with the library to decide
/// whether the original is unchanged, changed or replaced, or gone.
enum EditorDraftBase: Codable, Equatable {
    /// A saved wallpaper: its scene file and one digest over all its resources.
    case library(wallpaper: UUID, scene: EditorDraftFingerprint, resources: String)
    /// A wallpaper that was never saved. `document` is the identity its first save
    /// publishes, so that a draft left behind by a completed first save is recognized.
    case unsaved(document: UUID, replacing: Replacement?)

    /// The library image that a first save may replace.
    struct Replacement: Codable, Equatable {
        let wallpaper: UUID
        let image: EditorDraftFingerprint
        init(wallpaper: UUID, image: EditorDraftFingerprint) {
            self.wallpaper = wallpaper
            self.image = image
        }
        init(from decoder: Decoder) throws {
            try decoder.fields(["wallpaper", "image"])
            let c = try decoder.container(keyedBy: CodingKeys.self)
            wallpaper = try c.decode(UUID.self, forKey: .wallpaper)
            image = try c.decode(EditorDraftFingerprint.self, forKey: .image)
        }
    }

    static func library(_ wallpaper: UUID, basis: WSSProjectDiskBasis) -> Self {
        .library(
            wallpaper: wallpaper, scene: EditorDraftFingerprint(basis.manifest),
            resources: resourceDigest(basis.assets))
    }
    static func resourceDigest(_ assets: [String: WSSContentFingerprint]) -> String {
        var hash = SHA256()
        for (path, fingerprint) in assets.sorted(by: { $0.key < $1.key }) {
            // The length precedes the path, so different inputs never give the same text.
            let sha = EditorDraftFingerprint.hex(fingerprint.sha256)
            hash.update(data: Data("\(sha) \(fingerprint.byteCount) \(path.utf8.count) ".utf8))
            hash.update(data: Data(path.utf8))
        }
        return EditorDraftFingerprint.hex(hash.finalize())
    }

    private enum CodingKeys: String, CodingKey {
        case kind, wallpaper, scene, resources, document, replacing
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .library(let wallpaper, let scene, let resources):
            try c.encode("library", forKey: .kind)
            try c.encode(wallpaper, forKey: .wallpaper)
            try c.encode(scene, forKey: .scene)
            try c.encode(resources, forKey: .resources)
        case .unsaved(let document, let replacing):
            try c.encode("unsaved", forKey: .kind)
            try c.encode(document, forKey: .document)
            try c.encodeIfPresent(replacing, forKey: .replacing)
        }
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .kind) {
        case "library":
            try decoder.fields(["kind", "wallpaper", "scene", "resources"])
            let resources = try c.decode(String.self, forKey: .resources)
            guard EditorDraftFingerprint.isDigest(resources) else {
                throw WSSDocumentError.invalid("draft base")
            }
            self = .library(
                wallpaper: try c.decode(UUID.self, forKey: .wallpaper),
                scene: try c.decode(EditorDraftFingerprint.self, forKey: .scene),
                resources: resources)
        case "unsaved":
            try decoder.fields(["kind", "document", "replacing"])
            self = .unsaved(
                document: try c.decode(UUID.self, forKey: .document),
                replacing: try c.decodeIfPresent(Replacement.self, forKey: .replacing))
        default: throw WSSDocumentError.invalid("draft base kind")
        }
    }
}

/// How a session resource is created again. Absent for a file of the original project.
struct EditorDraftGeneration: Codable, Equatable {
    let kind: WSSEditorAssetKind
    let width: Int
    let height: Int
    init(kind: WSSEditorAssetKind, width: Int, height: Int) {
        self.kind = kind
        self.width = width
        self.height = height
    }
    private enum CodingKeys: String, CodingKey { case kind, width, height }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind.rawValue, forKey: .kind)
        try c.encode(width, forKey: .width)
        try c.encode(height, forKey: .height)
    }
    init(from decoder: Decoder) throws {
        try decoder.fields(["kind", "width", "height"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let kind = WSSEditorAssetKind(rawValue: try c.decode(String.self, forKey: .kind))
        else { throw WSSDocumentError.invalid("draft resource kind") }
        self.kind = kind
        width = try c.decode(Int.self, forKey: .width)
        height = try c.decode(Int.self, forKey: .height)
        guard width > 0, height > 0 else { throw WSSDocumentError.invalid("draft resource size") }
    }
}

/// Everything of a draft except the scene and the resource files.
struct EditorDraftInfo: Codable, Equatable {
    struct Resource: Codable, Equatable {
        /// The path the scene uses. Never used as a file name inside the draft.
        let path: String
        let content: EditorDraftFingerprint
        let generation: EditorDraftGeneration?
        init(path: String, content: EditorDraftFingerprint, generation: EditorDraftGeneration?) {
            self.path = path
            self.content = content
            self.generation = generation
        }
        init(from decoder: Decoder) throws {
            try decoder.fields(["path", "content", "generation"])
            let c = try decoder.container(keyedBy: CodingKeys.self)
            path = try c.decode(String.self, forKey: .path)
            try WSSNativeAssets.validatePath(path)
            content = try c.decode(EditorDraftFingerprint.self, forKey: .content)
            generation = try c.decodeIfPresent(EditorDraftGeneration.self, forKey: .generation)
        }
    }
    /// The name shown for the draft; the library title may differ from the scene title.
    let title: String
    let base: EditorDraftBase
    let resources: [Resource]
    /// Seconds since 1970 of the last change of content, never of a mere check.
    var savedAt: Int
    var appVersion: String
    var appBuild: String

    init(
        title: String, base: EditorDraftBase, resources: [Resource], savedAt: Int,
        appVersion: String, appBuild: String
    ) {
        self.title = title
        self.base = base
        self.resources = resources
        self.savedAt = savedAt
        self.appVersion = appVersion
        self.appBuild = appBuild
    }
    init(from decoder: Decoder) throws {
        try decoder.fields(["title", "base", "resources", "savedAt", "appVersion", "appBuild"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decode(String.self, forKey: .title)
        base = try c.decode(EditorDraftBase.self, forKey: .base)
        resources = try c.decode([Resource].self, forKey: .resources)
        savedAt = try c.decode(Int.self, forKey: .savedAt)
        appVersion = try c.decode(String.self, forKey: .appVersion)
        appBuild = try c.decode(String.self, forKey: .appBuild)
    }
    /// Time and version alone never make a new state.
    func hasSameContent(as other: Self) -> Bool {
        title == other.title && base == other.base && resources == other.resources
    }
}

/// `draft.json`, one line of valid JSON with a fixed field order:
///
///     {"format":"wupsy-editor-draft","version":1,"sha256":"…","sceneBytes":N,"scene":{…},"info":{…}}
///
/// The digest covers every byte after the `sha256` field. Scene and info are cut out by
/// position and checked before they are parsed, so no re-encoding takes part in the check
/// and a later Wupsy version may encode scenes differently. The name of the file and the
/// text up to the version number stay the same in every later version.
struct EditorDraftManifest {
    static let version = 1
    static let infoLimit = 4 * 1024 * 1024
    static let byteLimit = WSSSceneDocumentV1.byteLimit + infoLimit + 1024
    /// The largest file a scene may refer to. All files together have no limit: every
    /// wallpaper that can be edited can be backed up.
    static let resourceLimit = WSSImageImporter.inputLimit
    private static let head = Data(#"{"format":"wupsy-editor-draft","version":"#.utf8)
    private static let digestField = Data(#"1,"sha256":""#.utf8)
    private static let sizeField = Data(#"","sceneBytes":"#.utf8)
    private static let sceneField = Data(#","scene":"#.utf8)
    private static let infoField = Data(#","info":"#.utf8)
    private static let tail = Data("}\n".utf8)

    let scene: WSSSceneDocumentV1
    let info: EditorDraftInfo

    enum Reading {
        case valid(EditorDraftManifest)
        case newer(version: Int)
        case damaged(String)
    }

    /// `scene` must be the result of `WSSSceneDocumentV1.encoded()`.
    static func encode(scene: Data, info: EditorDraftInfo) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let information = try encoder.encode(info)
        guard scene.count <= WSSSceneDocumentV1.byteLimit, information.count <= infoLimit else {
            throw EditorDraftError.limit
        }
        var body = Data(String(scene.count).utf8)
        body.append(sceneField)
        body.append(scene)
        body.append(infoField)
        body.append(information)
        body.append(tail)
        var result = head
        result.append(digestField)
        result.append(Data(EditorDraftFingerprint.hex(digest(body)).utf8))
        result.append(sizeField)
        result.append(body)
        return result
    }

    static func read(_ data: Data) -> Reading {
        var rest = data[...]
        func take(_ expected: Data) -> Bool {
            guard rest.starts(with: expected) else { return false }
            rest = rest.dropFirst(expected.count)
            return true
        }
        func number(_ text: Data.SubSequence) -> Int? {
            let digits = text.prefix { (48...57).contains($0) }
            guard (1...9).contains(digits.count), digits.first != 48 else { return nil }
            return Int(String(decoding: digits, as: UTF8.self))
        }
        guard take(head), let version = number(rest) else { return .damaged("header") }
        if version > Self.version {
            // A digit cut off or added by damage must not look like a later version.
            let end = rest.dropFirst(String(version).utf8.count).first
            return end == UInt8(ascii: ",") ? .newer(version: version) : .damaged("header")
        }
        guard take(digestField) else { return .damaged("header") }
        let expected = String(decoding: rest.prefix(64), as: UTF8.self)
        rest = rest.dropFirst(64)
        guard EditorDraftFingerprint.isDigest(expected), take(sizeField) else {
            return .damaged("header")
        }
        guard EditorDraftFingerprint.hex(digest(rest)) == expected else {
            return .damaged("checksum")
        }
        guard let count = number(rest) else { return .damaged("scene size") }
        rest = rest.dropFirst(String(count).utf8.count)
        guard take(sceneField), count <= WSSSceneDocumentV1.byteLimit, rest.count > count else {
            return .damaged("scene size")
        }
        let scene = Data(rest.prefix(count))
        rest = rest.dropFirst(count)
        guard take(infoField), rest.suffix(tail.count) == tail else { return .damaged("layout") }
        do {
            let result = Self(
                scene: try .decode(data: scene),
                info: try JSONDecoder().decode(
                    EditorDraftInfo.self, from: Data(rest.dropLast(tail.count))))
            try result.info.validate(for: result.scene)
            return .valid(result)
        } catch {
            return .damaged("content: \(error)")
        }
    }
    private static func digest(_ data: some DataProtocol) -> SHA256.Digest {
        SHA256.hash(data: data)
    }
}

extension EditorDraftInfo {
    /// The draft is self-contained: exactly the resources of its scene, each once.
    func validate(for scene: WSSSceneDocumentV1) throws {
        var paths = Set<String>()
        var contents: [String: Int] = [:]
        for resource in resources {
            guard paths.insert(resource.path).inserted,
                contents.updateValue(resource.content.bytes, forKey: resource.content.sha256)
                    ?? resource.content.bytes == resource.content.bytes
            else { throw EditorDraftError.invalidRequest("resource list") }
        }
        guard paths == scene.referencedPaths else {
            throw EditorDraftError.invalidRequest("resource list does not match the scene")
        }
        let limits = scene.fieldByteLimits
        for resource in resources {
            let limit = limits[resource.path] ?? EditorDraftManifest.resourceLimit
            guard resource.content.bytes <= limit else { throw EditorDraftError.limit }
        }
    }
}

extension WSSSceneDocumentV1 {
    /// Files with a smaller limit than images and masks, as `WSSNativeAssets` reads them.
    fileprivate var fieldByteLimits: [String: Int] {
        var limits: [String: Int] = [:]
        func add(_ path: String, _ limit: Int) { limits[path] = min(limit, limits[path] ?? limit) }
        for layer in layers {
            guard case .image(let image) = layer.content else { continue }
            for effect in image.effects {
                if let field = effect.fieldDefinition?.asset.value {
                    let native = WSSVectorFieldAsset.byteLimit + WSSVectorFieldAsset.fileHeaderBytes
                    add(field, field.hasSuffix(".wssvf") ? native : 32 * 1024 * 1024)
                }
                if let region = effect.flowRegionID?.value {
                    add(region, WSSFlowRegion.byteLimit + 20)
                }
            }
        }
        return limits
    }
}
