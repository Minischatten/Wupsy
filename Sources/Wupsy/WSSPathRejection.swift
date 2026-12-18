import Foundation

/// An interactive path change the geometry preparation refuses, with the reason and
/// the kind of action. The editor shows this instead of the scene-file message: the
/// document is intact and unchanged. Loading a scene file keeps its own presentation.
struct WSSPathRejection: Error, Equatable {
    enum Reason: String, CaseIterable {
        /// Too long or too sharp for the sample tables, see `WSSMusicNotesPath`.
        case sampling
        /// Too many flattened vertices or too deep a subdivision.
        case complexity
        /// The movement rectangle is outside its limits.
        case region
        case tooClose
    }

    enum Context: String, CaseIterable {
        /// The pen: a new path or an extension, not yet applied.
        case drawing
        /// A finished path would change: transform, template, other edits.
        case change
        /// An anchor or grip released at a position the preparation refuses; the path
        /// keeps its last valid shape, which may include earlier steps of the gesture.
        case gesture
        /// A movement frame released on the canvas at a change that is refused; the
        /// path keeps its last valid frame, which may include earlier steps.
        case frame
    }

    let reason: Reason
    let context: Context
    /// The technical identifier, for the detail line.
    let detail: String

    /// The reason a path preparation detail names, whatever layer type it names.
    static func reason(ofDetail detail: String) -> Reason? {
        if detail.hasSuffix("path sampling budget") { return .sampling }
        if detail.hasSuffix("path subdivision budget") || detail.hasSuffix("path subdivision depth")
        {
            return .complexity
        }
        if detail.hasSuffix(" region") { return .region }
        if detail.hasSuffix("path anchors too close") { return .tooClose }
        return nil
    }

    /// The error for an interactive action: a path rejection where the cause is one,
    /// otherwise the original error.
    static func wrapping(_ error: Error, in context: Context) -> Error {
        guard case WSSSceneError.invalid(let detail) = error,
            let reason = reason(ofDetail: detail)
        else { return error }
        return WSSPathRejection(reason: reason, context: context, detail: detail)
    }

    func localized(language: String? = nil) -> String {
        let key = "editor.path.reject.\(reason.rawValue).\(context.rawValue)"
        if let language { return Localization.string(key: key, language: language) }
        return Localization.string(key: key)
    }
}
