import Foundation

/// Path groups: Music Notes, text, Slime and Bézier Particles layers with the same scene-local
/// `pathLink` UUID share their path geometry. Every member keeps its complete path data;
/// the group invariant requires the same anchors and grips, the same open or closed state
/// and the same movement rectangle in every member. Direction, enablement and all other
/// settings stay individual. Nothing is aligned or repaired: a violation is invalid.
enum WSSPathLink {
    /// The geometry a path group shares.
    struct Geometry: Equatable {
        let region: WSSSceneDocumentV1.Region
        let closed: Bool
        let anchors: [WSSMusicNotesPath.Anchor]
    }

    /// Checks every group of the scene, hidden and inactive members included. One member
    /// alone is valid and has no effect.
    static func validate(_ layers: [WSSSceneDocumentV1.Layer]) throws {
        var groups: [UUID: (geometry: Geometry, slime: Bool)] = [:]
        for layer in layers {
            guard let id = layer.pathLink else { continue }
            guard layer.content.supportsPathLink else {
                throw WSSSceneError.invalid("path link on unsupported layer type")
            }
            guard let geometry = layer.content.linkableGeometry else {
                throw WSSSceneError.invalid("path link member without path")
            }
            let slime = layer.content.isSlime
            guard let group = groups[id] else {
                groups[id] = (geometry, slime)
                continue
            }
            // Slime paths are always open; name that cause before the mismatch.
            if (slime || group.slime) && (geometry.closed || group.geometry.closed) {
                throw WSSSceneError.invalid("path link closed path with slime")
            }
            guard geometry == group.geometry else {
                throw WSSSceneError.invalid("path link geometry differs")
            }
            groups[id] = (group.geometry, group.slime || slime)
        }
    }
}

extension WSSSceneDocumentV1.Layer.Content {
    /// Music Notes, text, Slime and Particles can belong to a path group.
    var supportsPathLink: Bool {
        switch self {
        case .musicNotes, .text, .slime, .particles: true
        default: false
        }
    }

    var isSlime: Bool {
        if case .slime = self { return true }
        return false
    }

    /// The stored path geometry a group member needs: a Music Notes path, a Slime path
    /// with its movement rectangle, a Bézier Particles source, or the path of text arranged
    /// along it: in the other arrangements the same rectangle is the place of the text.
    /// Nil otherwise.
    var linkableGeometry: WSSPathLink.Geometry? {
        switch self {
        case .musicNotes(let layer):
            guard let path = layer.path else { return nil }
            return .init(region: layer.region, closed: path.closed, anchors: path.anchors)
        case .text(let layer):
            guard layer.motion.arrangement == .path, let path = layer.path else { return nil }
            return .init(region: layer.region, closed: path.closed, anchors: path.anchors)
        case .slime(let layer):
            guard let path = layer.path, let region = layer.flowRegion else { return nil }
            return .init(region: region, closed: path.closed, anchors: path.anchors)
        case .particles(let layer):
            guard case .bezier(let region, let path) = layer.source else { return nil }
            return .init(region: region, closed: path.closed, anchors: path.anchors)
        default: return nil
        }
    }
}
