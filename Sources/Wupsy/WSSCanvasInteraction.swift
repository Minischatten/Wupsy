import Foundation
import simd

// All geometry uses scene units or view points, never backing pixels.
enum WSSCanvasHit: Equatable {
    case image(WSSLayerID)
    case corner(WSSLayerID, Int)
    case edge(WSSLayerID, Int)
    case rotation(WSSLayerID)
    case bubblesSource(WSSLayerID, WSSBubblesSourceHandle)
    var layer: WSSLayerID {
        switch self {
        case .image(let id), .corner(let id, _), .edge(let id, _), .rotation(let id),
            .bubblesSource(let id, _):
            return id
        }
    }
}
extension WSSSceneLayer {
    var isFreeMusicSymbol: Bool {
        if case .musicNotes(let layer) = self { return layer.placementMode == .freeSingle }
        return false
    }

    /// A spawn rectangle: dashed outline, and corners resize both sides freely.
    var isSpawnRectangle: Bool {
        if case .slime(let layer) = self {
            return !layer.flows && layer.configuration.spawnsInRectangle
        }
        if case .particles(let layer) = self, case .rectangle = layer.source { return true }
        if case .bubbles(let layer) = self { return layer.editsRegion }
        return false
    }

    var allowsCanvasEdgeScaling: Bool {
        if case .particles(let layer) = self { return layer.source.editorRegion != nil }
        if case .slimePuddle = self { return true }
        if case .bubbles(let layer) = self { return layer.editsRegion }
        if case .slime(let layer) = self { return layer.flows }
        if case .musicNotes(let layer) = self { return layer.placementMode != .freeSingle }
        if case .text(let layer) = self { return layer.motion.arrangement != .block }
        return false
    }
}
enum WSSCanvasInteractionGeometry {
    /// View points. A selected Slime layer moves within at least this width and
    /// height around its center, however flat or small it is on screen. The area is
    /// invisible and changes neither the outline nor the layer.
    static let minimumSlimeMoveSize: CGFloat = 24
    static let corners: [SIMD2<Float>] = [
        SIMD2(-0.5, -0.5), SIMD2(0.5, -0.5), SIMD2(0.5, 0.5), SIMD2(-0.5, 0.5),
    ]
    // Bottom, right, top, left in scene coordinates.
    static let edges: [SIMD2<Float>] = [
        SIMD2(0, -0.5), SIMD2(0.5, 0), SIMD2(0, 0.5), SIMD2(-0.5, 0),
    ]
    /// Where the round rotation handle sits in `handles`: after the corners and,
    /// where a layer has them, the edges. Nil without rotation.
    static func rotationHandle(allowsRotation: Bool, allowsEdgeScaling: Bool) -> Int? {
        guard allowsRotation else { return nil }
        return corners.count + (allowsEdgeScaling ? edges.count : 0)
    }
    static func handles(
        transform: WSSImageTransform, origin: CGPoint, zoom: CGFloat, height: CGFloat,
        allowsRotation: Bool = true, allowsEdgeScaling: Bool = false
    )
        -> [CGPoint]
    {
        var points = corners.map {
            WSSCanvasGeometry.viewportPoint(
                transform.point($0), origin: origin, zoom: zoom, height: height)
        }
        if allowsEdgeScaling {
            points += edges.map {
                WSSCanvasGeometry.viewportPoint(
                    transform.point($0), origin: origin, zoom: zoom, height: height)
            }
        }
        if !allowsRotation { return points }
        let top = CGPoint(x: (points[2].x + points[3].x) / 2, y: (points[2].y + points[3].y) / 2)
        let center = WSSCanvasGeometry.viewportPoint(
            transform.center, origin: origin, zoom: zoom, height: height)
        let dx = top.x - center.x
        let dy = top.y - center.y
        let length = max(0.0001, hypot(dx, dy))
        return points + [CGPoint(x: top.x + dx / length * 28, y: top.y + dy / length * 28)]
    }
    static func hit(
        point: CGPoint, scene: WSSScene, identity: WSSEditorIdentity, selected: WSSLayerID?,
        origin: CGPoint, zoom: CGFloat, handleRadius: CGFloat = 9,
        minimumSlimeMoveSize: CGFloat = minimumSlimeMoveSize
    ) -> WSSCanvasHit? {
        guard zoom > 0 else { return nil }
        if let selected, let index = identity.layers.firstIndex(where: { $0.id == selected }),
            scene.layers.indices.contains(index), !scene.layers[index].isFreeMusicSymbol,
            let transform = scene.layers[index].canvasTransform
        {
            let layer = scene.layers[index]
            let points = handles(
                transform: transform, origin: origin, zoom: zoom,
                height: CGFloat(scene.height),
                allowsRotation: layer.allowsCanvasRotation,
                allowsEdgeScaling: layer.allowsCanvasEdgeScaling)
            // Nearest handle wins even when a very small quad makes hit zones overlap.
            if let index = points.indices.min(by: {
                hypot(points[$0].x - point.x, points[$0].y - point.y)
                    < hypot(points[$1].x - point.x, points[$1].y - point.y)
            }), hypot(points[index].x - point.x, points[index].y - point.y) <= handleRadius {
                if index
                    == rotationHandle(
                        allowsRotation: layer.allowsCanvasRotation,
                        allowsEdgeScaling: layer.allowsCanvasEdgeScaling)
                {
                    return .rotation(selected)
                }
                return index < corners.count
                    ? .corner(selected, index) : .edge(selected, index - corners.count)
            }
        }
        let p = WSSCanvasGeometry.scenePoint(
            point, origin: origin, zoom: zoom, height: CGFloat(scene.height))
        // An explicitly selected procedural region remains draggable through foreground images.
        if let selected, let index = identity.layers.firstIndex(where: { $0.id == selected }),
            scene.layers.indices.contains(index), scene.layers[index].isPositionableRegion,
            let transform = scene.layers[index].canvasTransform,
            let uv = WSSCanvasGeometry.uv(p, transform: transform)
        {
            var reach = SIMD2<Float>(repeating: 0.5)
            if case .slime = scene.layers[index] {
                // Half the minimum size as a share of each side, along the layer axes.
                let half = Float(minimumSlimeMoveSize / (2 * zoom))
                reach = simd_max(
                    reach,
                    SIMD2(half / simd_length(transform.axisX), half / simd_length(transform.axisY)))
            }
            if abs(uv.x - 0.5) <= reach.x, abs(uv.y - 0.5) <= reach.y { return .image(selected) }
        }
        for index in scene.layers.indices.reversed() {
            guard identity.layers.indices.contains(index),
                let transform = imageOrFreeSymbolTransform(scene.layers[index]),
                let uv = WSSCanvasGeometry.uv(p, transform: transform),
                uv.x >= -0.00001, uv.x <= 1.00001, uv.y >= -0.00001, uv.y <= 1.00001
            else { continue }
            return .image(identity.layers[index].id)
        }
        return nil
    }
    private static func imageOrFreeSymbolTransform(_ layer: WSSSceneLayer) -> WSSImageTransform? {
        if layer.isFreeMusicSymbol { return layer.canvasTransform }
        if case .image(let image) = layer, image.visible { return image.transform }
        // Still text is picked like an image; moving text only by its selected rectangle.
        if case .text(let text) = layer, text.motion.arrangement == .block, text.drawsText {
            return layer.canvasTransform
        }
        return nil
    }

}

struct WSSCanvasGesture {
    enum Kind: Equatable {
        case move
        case scale(Int, independent: Bool)
        case scaleEdge(Int)
        case rotate
    }
    let kind: Kind
    let original: WSSSceneDocumentV1.Transform
    let start: SIMD2<Float>
    private var lastAngle: Float
    private var angleDelta: Float = 0
    init(kind: Kind, transform: WSSSceneDocumentV1.Transform, start: SIMD2<Float>) {
        self.kind = kind
        original = transform
        self.start = start
        lastAngle = atan2(start.y - transform.center[1], start.x - transform.center[0])
    }
    /// A corner or edge dragged past the opposite side.
    static let crossingZero = WSSDocumentError.invalid("scale cannot cross zero")
    mutating func transform(at point: SIMD2<Float>) throws -> WSSSceneDocumentV1.Transform {
        var result = original
        let native = try original.native()
        switch kind {
        case .move:
            let center = native.center + point - start
            result.center = [center.x, center.y]
        case .scale, .scaleEdge:
            let coordinates: [SIMD2<Float>]
            let index: Int
            let independent: Bool
            switch kind {
            case .scale(let corner, let free):
                coordinates = WSSCanvasInteractionGeometry.corners
                index = corner
                independent = free
            case .scaleEdge(let edge):
                coordinates = WSSCanvasInteractionGeometry.edges
                index = edge
                independent = true
            default: return result
            }
            guard coordinates.indices.contains(index) else { return result }
            let corner = coordinates[index]
            let anchor = native.point(-corner)
            let diagonal = native.point(corner) - anchor
            let delta = native.point(corner) + point - start - anchor
            var factor: SIMD2<Float>
            if independent {
                let local = simd_float2x2(columns: (native.axisX, native.axisY)).inverse * delta
                factor = SIMD2(
                    corner.x == 0 ? 1 : local.x / (corner.x * 2),
                    corner.y == 0 ? 1 : local.y / (corner.y * 2))
            } else {
                factor = SIMD2(repeating: simd_dot(delta, diagonal) / simd_dot(diagonal, diagonal))
            }
            guard factor.x.isFinite, factor.y.isFinite, factor.x > 0, factor.y > 0 else {
                throw Self.crossingZero
            }
            let scale = SIMD2(original.scale[0], original.scale[1])
            // Positive scales only; both axes share one bound in proportional mode.
            if independent {
                factor = simd_clamp(
                    factor, SIMD2(repeating: Float.leastNormalMagnitude) / scale,
                    SIMD2(repeating: 100) / scale)
            } else {
                let f = max(
                    Float.leastNormalMagnitude / min(scale.x, scale.y),
                    min(factor.x, 100 / max(scale.x, scale.y)))
                factor = SIMD2(repeating: f)
            }
            let scaled = scale * factor
            result.scale = [scaled.x, scaled.y]
            let center =
                anchor + native.axisX * corner.x * factor.x + native.axisY * corner.y * factor.y
            result.center = [center.x, center.y]
        case .rotate:
            let vector = point - native.center
            guard simd_length_squared(vector) > 0.000001 else {
                result.rotation = original.rotation + angleDelta
                return result
            }
            let angle = atan2(vector.y, vector.x)
            var step = angle - lastAngle
            if step > .pi { step -= 2 * .pi }
            if step < -.pi { step += 2 * .pi }
            angleDelta += step
            lastAngle = angle
            result.rotation = original.rotation + angleDelta
        }
        _ = try result.native()
        return result
    }
}
