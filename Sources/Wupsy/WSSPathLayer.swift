import Foundation

/// What shared Bézier path editing needs from a layer: its curve, the movement
/// rectangle the curve is normalized to, and what the curve may be. Canvas,
/// gestures, undo and the inspector controls work on this alone. The path type
/// and several editor members keep their Music Notes names.
protocol WSSPathLayer {
    var perspective: WSSPathPerspective? { get set }
    var depth: WSSMusicNotesDepth? { get set }
    var path: WSSMusicNotesPath? { get set }
    var region: WSSSceneDocumentV1.Region { get }
    var visible: Bool { get }
    /// Whether the layer currently follows its path, so that it can be edited.
    var usesActivePath: Bool { get }
    var allowsClosedPath: Bool { get }
    /// Whether the inspector may delete the path.
    var allowsPathRemoval: Bool { get }
    /// Whether parts of the layer can pass behind an image along the path.
    var supportsDepth: Bool { get }
    /// Whether a dragged curve also has to keep the whole scene valid.
    var validatesDraftsInScene: Bool { get }
    /// Names the layer in technical path error identifiers and control identifiers.
    var pathSubject: String { get }
    /// The layer as scene content, for writing an edited path back.
    var content: WSSSceneDocumentV1.Layer.Content { get }
    /// The templates the path menu offers.
    var pathTemplates: [WSSMusicNotesPath.EditorTemplate] { get }
}

extension WSSPathLayer {
    var validatesDraftsInScene: Bool { false }
    var supportsDepth: Bool { true }

    /// Straight line and ellipse, without closed shapes where they are not supported.
    var pathTemplates: [WSSMusicNotesPath.EditorTemplate] {
        [WSSMusicNotesPath.EditorTemplate.straightPath, .ellipsePath].filter {
            allowsClosedPath || !$0.makePath(direction: .forward).closed
        }
    }

    /// Applies an edit to the path. A closed result is rejected where only open
    /// paths are supported, and errors name this layer. On failure the layer
    /// stays unchanged.
    mutating func changePath(_ change: (inout WSSMusicNotesPath?) throws -> Void) throws {
        var candidate = path
        do {
            try change(&candidate)
        } catch WSSSceneError.invalid(let detail) {
            if let reason = WSSPathRejection.reason(ofDetail: detail) {
                throw WSSPathRejection(
                    reason: reason, context: .change, detail: pathErrorDetail(detail))
            }
            throw WSSSceneError.invalid(pathErrorDetail(detail))
        }
        guard allowsClosedPath || candidate?.closed != true else {
            throw WSSSceneError.invalid(pathErrorDetail("musicNotes path type"))
        }
        path = candidate
    }

    /// The shared geometry reports in the name of Music Notes, where it began.
    func pathErrorDetail(_ detail: String) -> String {
        let origin = "musicNotes "
        guard detail.hasPrefix(origin) else { return detail }
        return pathSubject + " " + detail.dropFirst(origin.count)
    }
}

extension WSSMusicNotesLayer: WSSPathLayer {
    var allowsClosedPath: Bool { true }
    var allowsPathRemoval: Bool { true }
    var pathSubject: String { "musicNotes" }
    var content: WSSSceneDocumentV1.Layer.Content { .musicNotes(self) }
}

/// Text has a path in one arrangement only, which always follows it.
extension WSSTextLayer: WSSPathLayer {
    var depth: WSSMusicNotesDepth? {
        get { nil }
        set {}
    }
    var allowsClosedPath: Bool { true }
    var allowsPathRemoval: Bool { false }
    var supportsDepth: Bool { false }
    var pathSubject: String { "text" }
}

/// Surface flow always follows an open path in its movement rectangle.
extension WSSSlimeLayer: WSSPathLayer {
    var region: WSSSceneDocumentV1.Region {
        flowRegion ?? .init(x: 0, y: 0, width: 1, height: 1)
    }
    var usesActivePath: Bool { flows && path?.enabled == true && flowRegion != nil }
    var allowsClosedPath: Bool { false }
    var allowsPathRemoval: Bool { false }
    var pathTemplates: [WSSMusicNotesPath.EditorTemplate] { [.straightPath, .openArc] }
    // The path length decides how many segments a fixed interval keeps under way.
    var validatesDraftsInScene: Bool { true }
    var pathSubject: String { "slime" }
    var content: WSSSceneDocumentV1.Layer.Content { .slime(self) }
}

extension WSSSceneDocumentV1.Layer.Content {
    var pathLayer: (any WSSPathLayer)? {
        switch self {
        case .particles(let layer) where layer.path != nil: return layer
        case .musicNotes(let layer): return layer
        case .text(let layer) where layer.motion.arrangement == .path: return layer
        case .slime(let layer) where layer.flows: return layer
        default: return nil
        }
    }
}

extension WSSEditorDocument {
    func pathLayer(_ id: WSSLayerID) -> (any WSSPathLayer)? {
        guard let index = identity.layers.firstIndex(where: { $0.id == id }) else { return nil }
        return state.workingModel.layers[index].content.pathLayer
    }
}
