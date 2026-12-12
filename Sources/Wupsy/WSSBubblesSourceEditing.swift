import AppKit
import simd

/// Direct editing of the line and point source on the large editor canvas.
enum WSSBubblesSourceHandle: Equatable {
    /// The whole line, or the point.
    case body
    /// One end of the line: 0 is left (or below), 1 right (or above) at the stored angle.
    case end(Int)
    case radius
}

extension WSSBubblesConfiguration {
    var editsSourceHandles: Bool { source == .line || source == .point }

    /// The two ends of the line source in scene pixels.
    var lineEnds: [SIMD2<Double>] {
        let angle = lineAngle * .pi / 180
        let half = SIMD2(cos(angle), sin(angle)) * (lineLength / 2)
        return [SIMD2(sourceX, sourceY) - half, SIMD2(sourceX, sourceY) + half]
    }

    /// The source after a drag by `delta` scene pixels, in hundredths. Moving keeps length and
    /// angle exactly; dragging an end keeps the other end where it was.
    func dragging(_ handle: WSSBubblesSourceHandle, by delta: SIMD2<Double>) -> Self {
        guard delta != .zero else { return self }
        func rounded(_ value: Double) -> Double { (value * 100).rounded() / 100 }
        var result = self
        switch handle {
        case .radius: break
        case .body:
            result.sourceX = rounded(sourceX + delta.x)
            result.sourceY = rounded(sourceY + delta.y)
        case .end(let index):
            guard source == .line, lineEnds.indices.contains(index) else { return self }
            let fixed = lineEnds[1 - index]
            let moved = lineEnds[index] + delta
            // From the first end to the second.
            let span = index == 1 ? moved - fixed : fixed - moved
            let length = simd_length(span)
            let center = (fixed + moved) / 2
            result.sourceX = rounded(center.x)
            result.sourceY = rounded(center.y)
            result.lineLength = rounded(length)
            if length > 0.005 {
                // A line has no direction: the stored angle stays within ±90 degrees.
                var angle = atan2(span.y, span.x) * 180 / .pi
                if angle > 90 { angle -= 180 }
                if angle < -90 { angle += 180 }
                result.lineAngle = rounded(angle)
            }
        }
        return result
    }
}

/// Scene-space controls shared by line and point sources.
enum WSSCanvasSourceShape {
    case line(center: SIMD2<Float>, direction: SIMD2<Double>, length: Double)
    case point(SIMD2<Float>, radius: Float?)

    init(_ configuration: WSSBubblesConfiguration) {
        if configuration.source == .line {
            let angle = configuration.lineAngle * .pi / 180
            self = .line(
                center: SIMD2(Float(configuration.sourceX), Float(configuration.sourceY)),
                direction: SIMD2(cos(angle), sin(angle)), length: configuration.lineLength)
        } else {
            self = .point(
                SIMD2(Float(configuration.sourceX), Float(configuration.sourceY)), radius: nil)
        }
    }
}

/// Where the handles are, in view points.
enum WSSBubblesSourceGeometry {
    /// The point, or the two ends of the line. The ends of a very short line are drawn apart,
    /// so that both stay reachable beside the part that moves the line.
    static func handles(
        _ c: WSSBubblesConfiguration, origin: CGPoint, zoom: CGFloat, height: CGFloat,
        minimumHalfLength: CGFloat
    ) -> [CGPoint] {
        handles(
            WSSCanvasSourceShape(c), origin: origin, zoom: zoom, height: height,
            minimumHalfLength: minimumHalfLength)
    }

    static func handles(
        _ shape: WSSCanvasSourceShape, origin: CGPoint, zoom: CGFloat, height: CGFloat,
        minimumHalfLength: CGFloat
    ) -> [CGPoint] {
        func point(_ scene: SIMD2<Float>) -> CGPoint {
            WSSCanvasGeometry.viewportPoint(scene, origin: origin, zoom: zoom, height: height)
        }
        switch shape {
        case .point(let scene, let radius):
            let center = point(scene)
            guard let radius else { return [center] }
            return [
                center,
                CGPoint(x: center.x + max(minimumHalfLength, CGFloat(radius) * zoom), y: center.y),
            ]
        case .line(let scene, let direction, let length):
            let center = point(scene)
            let half = max(minimumHalfLength, CGFloat(length) * zoom / 2)
            let x = CGFloat(direction.x) * half
            let y = -CGFloat(direction.y) * half
            return [
                CGPoint(x: center.x - x, y: center.y - y),
                CGPoint(x: center.x + x, y: center.y + y),
            ]
        }
    }

    /// `scale` turns standard point sizes into the sizes of the chosen interface scale.
    static func hit(
        _ point: CGPoint, _ c: WSSBubblesConfiguration, origin: CGPoint, zoom: CGFloat,
        height: CGFloat, scale: (CGFloat) -> CGFloat = { $0 }
    ) -> WSSBubblesSourceHandle? {
        guard c.editsSourceHandles else { return nil }
        return hit(
            point, WSSCanvasSourceShape(c), origin: origin, zoom: zoom, height: height, scale: scale
        )
    }

    static func hit(
        _ point: CGPoint, _ shape: WSSCanvasSourceShape, origin: CGPoint, zoom: CGFloat,
        height: CGFloat, scale: (CGFloat) -> CGFloat = { $0 }
    ) -> WSSBubblesSourceHandle? {
        guard zoom > 0 else { return nil }
        let points = handles(
            shape, origin: origin, zoom: zoom, height: height, minimumHalfLength: scale(16))
        func distance(_ other: CGPoint) -> CGFloat {
            hypot(point.x - other.x, point.y - other.y)
        }
        if case .point = shape {
            if points.count == 2, distance(points[1]) <= scale(8) { return .radius }
            return distance(points[0]) <= scale(14) ? .body : nil
        }
        let nearest = distance(points[0]) < distance(points[1]) ? 0 : 1
        if distance(points[nearest]) <= scale(10) { return .end(nearest) }
        let d = CGPoint(x: points[1].x - points[0].x, y: points[1].y - points[0].y)
        let t = max(
            0,
            min(
                1,
                ((point.x - points[0].x) * d.x + (point.y - points[0].y) * d.y)
                    / max(0.0001, d.x * d.x + d.y * d.y)))
        let onLine = CGPoint(x: points[0].x + d.x * t, y: points[0].y + d.y * t)
        return distance(onLine) <= scale(8) ? .body : nil
    }
}

extension WSSEditorDocument {
    /// The line or point source the canvas offers handles for.
    var editedBubblesSource: (layer: WSSLayerID, configuration: WSSBubblesConfiguration)? {
        guard musicNotesPathEditLayer == nil, let id = transformModeLayer,
            selection == .layer(id), let layer = bubblesLayer(id), layer.visible,
            layer.bubbles.editsSourceHandles
        else { return nil }
        return (id, layer.bubbles)
    }

    /// Starts a drag; it ends, is cancelled and undone like a frame drag.
    func beginBubblesSourceDrag(_ id: WSSLayerID, _ handle: WSSBubblesSourceHandle) -> Bool {
        guard finishEditing(), !closed, !interactionLocked, editedBubblesSource?.layer == id
        else { return false }
        canvasTransform = WSSCanvasTransformTransaction(
            layer: id, kind: .move, model: state.workingModel, identity: identity,
            selection: selection, bubblesHandle: handle)
        return true
    }

    /// `delta` is the way from the start of the drag, in scene pixels.
    func dragBubblesSource(by delta: SIMD2<Double>) throws {
        guard let transaction = canvasTransform, let handle = transaction.bubblesHandle,
            !closed, !interactionLocked,
            let index = identity.layers.firstIndex(where: { $0.id == transaction.layer }),
            let originalIndex = transaction.identity.layers.firstIndex(where: {
                $0.id == transaction.layer
            }),
            case .bubbles(let original) = transaction.model.layers[originalIndex].content,
            case .bubbles(var layer) = state.workingModel.layers[index].content
        else { return }
        layer.bubbles = original.bubbles.dragging(handle, by: delta)
        try layer.validate()
        var model = state.workingModel
        model.layers[index].content = .bubbles(layer)
        installMutation(model, ids: nil, selected: nil)
    }
}

/// The blue line or point over the canvas. It never takes part in the rendered picture.
@MainActor final class WSSBubblesSourceOverlay: NSView {
    var metrics = WupsyMetrics()
    var sceneHeight: CGFloat = 0
    var imageOrigin = CGPoint.zero
    var zoom: CGFloat = 1
    var shape: WSSCanvasSourceShape?
    var configuration: WSSBubblesConfiguration? {
        didSet { shape = configuration.flatMap { $0.editsSourceHandles ? .init($0) : nil } }
    }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let shape else { return }
        let points = WSSBubblesSourceGeometry.handles(
            shape, origin: imageOrigin, zoom: zoom, height: sceneHeight,
            minimumHalfLength: metrics.target(16))
        func dot(_ center: CGPoint, radius: CGFloat) {
            let path = NSBezierPath(
                ovalIn: CGRect(
                    x: center.x - radius, y: center.y - radius, width: radius * 2,
                    height: radius * 2))
            NSColor.windowBackgroundColor.setFill()
            path.fill()
            NSColor.controlAccentColor.setStroke()
            path.lineWidth = 2
            path.stroke()
        }
        if case .line = shape {
            let line = NSBezierPath()
            line.move(to: points[0])
            line.line(to: points[1])
            // A light edge keeps the line visible on blue and dark pictures.
            NSColor.white.withAlphaComponent(0.8).setStroke()
            line.lineWidth = 4
            line.stroke()
            NSColor.controlAccentColor.setStroke()
            line.lineWidth = 2
            line.stroke()
            for point in points { dot(point, radius: metrics.target(6)) }
            return
        }
        let center = points[0]
        if case .point(_, let radius?) = shape {
            let r = CGFloat(radius) * zoom
            let circle = NSBezierPath(
                ovalIn: CGRect(
                    x: center.x - r, y: center.y - r,
                    width: 2 * r, height: 2 * r))
            NSColor.controlAccentColor.setStroke()
            circle.lineWidth = 2
            circle.stroke()
            dot(points[1], radius: metrics.target(5))
        }
        let arm = metrics.target(13)
        let cross = NSBezierPath()
        cross.move(to: CGPoint(x: center.x - arm, y: center.y))
        cross.line(to: CGPoint(x: center.x + arm, y: center.y))
        cross.move(to: CGPoint(x: center.x, y: center.y - arm))
        cross.line(to: CGPoint(x: center.x, y: center.y + arm))
        NSColor.white.withAlphaComponent(0.8).setStroke()
        cross.lineWidth = 4
        cross.stroke()
        NSColor.controlAccentColor.setStroke()
        cross.lineWidth = 2
        cross.stroke()
        dot(center, radius: metrics.target(7))
        NSColor.controlAccentColor.setFill()
        let inner = metrics.target(3)
        NSBezierPath(
            ovalIn: CGRect(
                x: center.x - inner, y: center.y - inner, width: inner * 2, height: inner * 2)
        ).fill()
    }
}
