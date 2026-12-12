import AppKit
import simd

@MainActor final class WSSMusicNotesPathOverlay: NSView {
    var path: WSSMusicNotesPath?
    var region: WSSSceneDocumentV1.Region?
    var selected: Int?
    var isEditing = false
    var usesStraightSource = false
    /// Depth change points in percent of the path length, shown as numbered ticks.
    var depthMarks: [Float] = []
    /// The configured side of every section, one more than `depthMarks`, while the
    /// depth changes take effect. Empty draws the whole path as one solid line.
    var depthSides: [WSSMusicNotesDepth.Side] = []
    /// The change point selected in the inspector.
    var highlightedMark: Int?
    /// The unfinished pen drawing and where the pointer is.
    var drawing: WSSPathDrawing?
    var penCursor: CGPoint?
    /// Overrides the language of the endpoint labels in tests.
    var labelLanguage: String?
    var metrics = WupsyMetrics()
    private var hitRadiusSquared: Double {
        let radius = Double(metrics.target(8))
        return radius * radius
    }
    var imageOrigin = CGPoint.zero
    var sceneHeight: CGFloat = 0
    var zoom: CGFloat = 1

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func viewport(_ point: SIMD2<Double>) -> SIMD2<Double> {
        guard let region else { return .zero }
        return viewport(regionPoint: point * SIMD2(Double(region.width), Double(region.height)))
    }

    func viewport(regionPoint: SIMD2<Double>) -> SIMD2<Double> {
        guard let region else { return .zero }
        return SIMD2(
            Double(imageOrigin.x) + Double(zoom) * (Double(region.x) + regionPoint.x),
            Double(imageOrigin.y)
                + Double(zoom) * (Double(sceneHeight) - Double(region.y) - regionPoint.y))
    }

    private func grips(at index: Int, path: WSSMusicNotesPath) -> [(
        WSSMusicNotesPath.Handle, SIMD2<Double>
    )] {
        let anchor = path.anchors[index]
        let center = viewport(anchor.position)
        let previous = viewport(
            path.anchors[(index + path.anchors.count - 1) % path.anchors.count].position)
        let next = viewport(path.anchors[(index + 1) % path.anchors.count].position)
        let hasIncoming = path.closed || index > 0
        let hasOutgoing = path.closed || index + 1 < path.anchors.count
        let forward =
            !hasIncoming ? next - center : !hasOutgoing ? center - previous : next - previous
        let norm = simd_length(forward)
        let axis = norm > 0.001 ? forward / norm : SIMD2(1, 0)
        func knob(_ grip: SIMD2<Double>, fallback: SIMD2<Double>) -> SIMD2<Double> {
            let delta = viewport(grip) - center
            let length = simd_length(delta)
            // Ease the collapsed handle outward without switching direction
            // abruptly when the authored grip crosses the anchor.
            return center + delta + fallback * max(0, 12 - length)
        }
        var result: [(WSSMusicNotesPath.Handle, SIMD2<Double>)] = []
        if hasIncoming { result.append((.incoming(index), knob(anchor.incoming, fallback: -axis))) }
        if hasOutgoing { result.append((.outgoing(index), knob(anchor.outgoing, fallback: axis))) }
        return result
    }

    func handle(at point: CGPoint) -> WSSMusicNotesPath.Handle? {
        guard isEditing, let path else { return nil }
        let query = SIMD2(Double(point.x), Double(point.y))
        var candidates = path.anchors.enumerated().map {
            (WSSMusicNotesPath.Handle.anchor($0.offset), viewport($0.element.position))
        }
        if let selected, path.anchors.indices.contains(selected) {
            candidates += grips(at: selected, path: path)
        }
        let nearest = candidates.min {
            simd_distance_squared($0.1, query) < simd_distance_squared($1.1, query)
        }
        guard let nearest, simd_distance_squared(nearest.1, query) <= hitRadiusSquared else {
            return nil
        }
        return nearest.0
    }

    func segment(at point: CGPoint) -> (index: Int, fraction: Double)? {
        guard let path else { return nil }
        let query = SIMD2(Double(point.x), Double(point.y))
        var closest = hitRadiusSquared
        var result: (Int, Double)?
        for index in 0..<path.segmentCount {
            let curve = path.editorSegment(index)
            // Measure in screen points so zoom and aspect ratio do not change
            // the pick radius. Project onto chords, then refine the best span.
            let steps = 48
            var best = Double.infinity
            var interval = 0
            var a = viewport(curve.start)
            for step in 0..<steps {
                let b = viewport(curve.point(at: Double(step + 1) / Double(steps)))
                let edge = b - a
                let squared = simd_length_squared(edge)
                let weight = squared > 0 ? min(1, max(0, simd_dot(query - a, edge) / squared)) : 0
                let distance = simd_distance_squared(a + edge * weight, query)
                if distance < best {
                    best = distance
                    interval = step
                }
                a = b
            }
            var lower = Double(max(0, interval - 1)) / Double(steps)
            var upper = Double(min(steps, interval + 2)) / Double(steps)
            func distance(_ t: Double) -> Double {
                simd_distance_squared(viewport(curve.point(at: t)), query)
            }
            for _ in 0..<20 {
                let third = (upper - lower) / 3
                if distance(lower + third) < distance(upper - third) {
                    upper -= third
                } else {
                    lower += third
                }
            }
            let t = (lower + upper) / 2
            let measured = distance(t)
            if measured < closest {
                closest = measured
                result = (index, t)
            }
        }
        return result
    }

    /// The points on screen where the numbered depth ticks cross the path.
    func depthMarkPoints(_ path: WSSMusicNotesPath) -> [(point: CGPoint, normal: CGVector)] {
        guard !depthMarks.isEmpty, let region, let table = try? path.prepare(in: region) else {
            return []
        }
        return depthMarks.map { mark in
            let index = min(1, max(0, mark / 100)) * Float(table.samples.count - 1)
            let lower = min(table.samples.count - 2, Int(index))
            let a = table.samples[lower]
            let b = table.samples[lower + 1]
            let position = a.position + (b.position - a.position) * (index - Float(lower))
            let center = viewport(
                regionPoint: table.origin + SIMD2(Double(position.x), Double(position.y)))
            // The view is flipped, the region is not.
            return (
                CGPoint(x: center.x, y: center.y),
                CGVector(dx: CGFloat(a.tangent.y), dy: CGFloat(a.tangent.x))
            )
        }
    }

    private func stroke(_ line: NSBezierPath) {
        NSColor.black.withAlphaComponent(isEditing ? 0.65 : 0.4).setStroke()
        line.lineWidth = isEditing ? 5 : 3
        line.stroke()
        NSColor.systemTeal.withAlphaComponent(isEditing ? 1 : 0.75).setStroke()
        line.lineWidth = isEditing ? 2 : 1.25
        line.stroke()
    }

    private func drawCurve(_ path: WSSMusicNotesPath, sections: [WSSPathGuides.Section]) {
        func point(_ value: SIMD2<Double>) -> CGPoint { CGPoint(x: value.x, y: value.y) }
        guard !sections.isEmpty else {
            guard let first = path.anchors.first else { return }
            let curve = NSBezierPath()
            curve.move(to: point(viewport(first.position)))
            for index in 0..<path.segmentCount {
                let segment = path.editorSegment(index)
                curve.curve(
                    to: point(viewport(segment.end)),
                    controlPoint1: point(viewport(segment.outgoing)),
                    controlPoint2: point(viewport(segment.incoming)))
            }
            if path.closed { curve.close() }
            stroke(curve)
            return
        }
        for section in sections {
            let line = NSBezierPath()
            line.lineJoinStyle = .round
            line.move(to: section.points[0])
            for next in section.points.dropFirst() { line.line(to: next) }
            if let dash = section.dash {
                line.setLineDash([dash, dash * 0.8], count: 2, phase: 0)
            }
            stroke(line)
        }
    }

    private func drawDepthMarks(_ marks: [WSSPathGuides.Mark]) {
        // The highlighted tick last, so that no other one covers it.
        for mark in marks.sorted(by: { !$0.highlighted && $1.highlighted }) {
            let reach = metrics.target(mark.highlighted ? 14 : 9)
            let tick = NSBezierPath()
            tick.move(
                to: CGPoint(
                    x: mark.point.x - mark.normal.dx * reach,
                    y: mark.point.y - mark.normal.dy * reach))
            tick.line(
                to: CGPoint(
                    x: mark.point.x + mark.normal.dx * reach,
                    y: mark.point.y + mark.normal.dy * reach))
            NSColor.black.withAlphaComponent(0.7).setStroke()
            tick.lineWidth = mark.highlighted ? 8 : 5
            tick.stroke()
            NSColor.systemYellow.setStroke()
            tick.lineWidth = mark.highlighted ? 4 : 2
            tick.stroke()
            let text = "\(mark.number)" as NSString
            var attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: metrics.points(mark.highlighted ? 13 : 11)),
                .foregroundColor: mark.highlighted ? NSColor.black : NSColor.systemYellow,
            ]
            if mark.highlighted {
                // A filled badge with a ring: told apart by shape, not only by color.
                let badge = NSBezierPath(ovalIn: mark.numberRect.insetBy(dx: -3, dy: -3))
                NSColor.systemYellow.setFill()
                badge.fill()
                NSColor.black.setStroke()
                badge.lineWidth = 4
                badge.stroke()
                NSColor.white.setStroke()
                badge.lineWidth = 2
                badge.stroke()
            } else {
                attributes[.strokeColor] = NSColor.black
                attributes[.strokeWidth] = -3
            }
            let size = text.size(withAttributes: attributes)
            text.draw(
                at: CGPoint(
                    x: mark.numberRect.midX - size.width / 2,
                    y: mark.numberRect.midY - size.height / 2),
                withAttributes: attributes)
        }
    }

    private func drawArrows(_ arrows: [WSSPathGuides.Arrow]) {
        for arrow in arrows {
            let length = metrics.target(11)
            let width = metrics.target(6)
            let heading = arrow.heading
            let normal = CGVector(dx: -heading.dy, dy: heading.dx)
            let tip = CGPoint(
                x: arrow.center.x + heading.dx * length / 2,
                y: arrow.center.y + heading.dy * length / 2)
            func corner(_ side: CGFloat) -> CGPoint {
                CGPoint(
                    x: tip.x - heading.dx * length + normal.dx * width * side,
                    y: tip.y - heading.dy * length + normal.dy * width * side)
            }
            let shape = NSBezierPath()
            shape.move(to: tip)
            shape.line(to: corner(1))
            shape.line(to: corner(-1))
            shape.close()
            shape.lineJoinStyle = .round
            NSColor.black.setStroke()
            shape.lineWidth = 3
            shape.stroke()
            NSColor.systemTeal.setFill()
            shape.fill()
        }
    }

    private func drawEndpoint(_ endpoint: WSSPathGuides.Endpoint) {
        // The edit mode draws the same shapes as part of its anchors.
        if !isEditing {
            let radius = metrics.target(4)
            let rect = CGRect(
                x: endpoint.point.x - radius, y: endpoint.point.y - radius,
                width: 2 * radius, height: 2 * radius)
            let marker = endpoint.isStart ? NSBezierPath(rect: rect) : NSBezierPath(ovalIn: rect)
            (endpoint.isStart ? NSColor.systemTeal : NSColor.systemOrange).setFill()
            marker.fill()
            NSColor.black.setStroke()
            marker.stroke()
        }
        let box = NSBezierPath(roundedRect: endpoint.labelRect, xRadius: 4, yRadius: 4)
        NSColor.black.withAlphaComponent(0.75).setFill()
        box.fill()
        NSColor.white.withAlphaComponent(0.8).setStroke()
        box.lineWidth = 1
        box.stroke()
        let attributes = labelAttributes
        let text = endpoint.text as NSString
        let size = text.size(withAttributes: attributes)
        text.draw(
            at: CGPoint(
                x: endpoint.labelRect.midX - size.width / 2,
                y: endpoint.labelRect.midY - size.height / 2),
            withAttributes: attributes)
    }

    var labelAttributes: [NSAttributedString.Key: Any] {
        [
            .font: NSFont.boldSystemFont(ofSize: metrics.points(11)),
            .foregroundColor: NSColor.white,
        ]
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let path, !path.anchors.isEmpty else { return }
        defer { if let drawing { drawPen(drawing) } }
        func point(_ value: SIMD2<Double>) -> CGPoint { CGPoint(x: value.x, y: value.y) }
        let guides = guides(path)
        // While a new path is drawn, the old one stays faintly visible.
        if drawing?.phase == .new {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.cgContext.setAlpha(0.3)
            drawCurve(path, sections: [])
            NSGraphicsContext.restoreGraphicsState()
            return
        }
        drawCurve(path, sections: guides.sections)
        drawArrows(guides.arrows)
        drawDepthMarks(guides.marks)
        defer { guides.endpoints.forEach(drawEndpoint) }
        guard isEditing else { return }

        if let selected, path.anchors.indices.contains(selected) {
            let center = point(viewport(path.anchors[selected].position))
            for (_, knob) in grips(at: selected, path: path) {
                let line = NSBezierPath()
                line.move(to: center)
                line.line(to: point(knob))
                NSColor.white.setStroke()
                line.stroke()
                let radius = Double(metrics.target(3))
                let rect = CGRect(
                    x: knob.x - radius, y: knob.y - radius, width: radius * 2, height: radius * 2)
                NSColor.white.setFill()
                NSBezierPath(ovalIn: rect).fill()
            }
        }
        for (index, anchor) in path.anchors.enumerated() {
            let center = viewport(anchor.position)
            let radius = Double(metrics.target(index == selected ? 6 : 4))
            let rect = CGRect(
                x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
            let start = path.direction == .forward ? 0 : path.anchors.count - 1
            let end = path.anchors.count - 1 - start
            let marker =
                !path.closed && index == start
                ? NSBezierPath(rect: rect) : NSBezierPath(ovalIn: rect)
            let color: NSColor =
                index == selected
                ? .white : !path.closed && index == end ? .systemOrange : .systemTeal
            color.setFill()
            marker.fill()
            NSColor.black.setStroke()
            marker.stroke()
        }
    }
}
