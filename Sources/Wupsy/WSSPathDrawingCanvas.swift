import AppKit
import simd

/// A pressed mouse button of the pen: dragging shapes the grips.
struct WSSPenPress {
    let start: CGPoint
    var active = false
    /// The press closes the path when released.
    var closing = false
}

extension WSSCanvasScrollView {
    func penDown(_ document: WSSEditorDocument, at point: CGPoint, clicks: Int) {
        guard var drawing = document.pathDrawing else { return }
        let overlay = surface.musicNotesPathOverlay
        func near(_ scene: SIMD2<Double>) -> Bool {
            overlay.distance(scene, to: point) <= overlay.metrics.target(9)
        }
        penPress = nil
        if drawing.phase == .chooseEnd {
            let ends = drawing.ends
            let atStart =
                overlay.distance(ends.start, to: point) < overlay.distance(ends.end, to: point)
            guard near(atStart ? ends.start : ends.end) else { return }
            // This press only chooses the end: a slip while clicking pulls no grip.
            drawing.chooseEnd(atStart: atStart)
        } else if drawing.canClose, near(drawing.anchors[0].position) {
            penPress = .init(start: point, closing: true)
        } else if let last = drawing.anchors.last, near(last.position) {
            // A double click ends the drawing; a drag reshapes the last grips.
            // With nothing added yet it is the second press on a chosen end,
            // which may follow the first one quickly and still drags.
            if clicks >= 2, !(drawing.isExtension && drawing.added == 0) {
                if drawing.canFinish { document.finishPathDrawing() }
                surface.update(document)
                return
            }
            penPress = .init(start: point)
        } else if drawing.phase == .new, drawing.allowsClosing, drawing.anchors.count == 2,
            near(drawing.anchors[0].position)
        {
            drawing.hint = .closeNeedsThree
        } else if drawing.add(overlay.scenePoint(point)) == .added {
            penPress = .init(start: point)
        }
        document.pathDrawing = drawing
        surface.update(document)
    }

    func penDragged(_ document: WSSEditorDocument, to point: CGPoint) {
        guard var press = penPress, var drawing = document.pathDrawing else { return }
        if !press.active {
            guard hypot(point.x - press.start.x, point.y - press.start.y) >= 3 else { return }
            press.active = true
            penPress = press
        }
        let scene = surface.musicNotesPathOverlay.scenePoint(point)
        if press.closing {
            drawing.dragClosing(to: scene)
        } else {
            drawing.dragLast(to: scene)
        }
        surface.musicNotesPathOverlay.penCursor = nil
        document.pathDrawing = drawing
        surface.update(document)
    }

    func penUp(_ document: WSSEditorDocument) {
        let closing = penPress?.closing == true
        penPress = nil
        if closing { document.finishPathDrawing(closed: true) }
        surface.update(document)
    }

    /// Return finishes, Delete takes back the last anchor. Escape goes the usual way.
    func penKey(_ document: WSSEditorDocument, code: UInt16) -> Bool {
        guard document.pathDrawing != nil else { return false }
        switch code {
        case 36, 76:
            penPress = nil
            document.finishPathDrawing()
        case 51, 117:
            penPress = nil
            document.pathDrawing?.removeLast()
        default: return false
        }
        surface.update(document)
        return true
    }

    /// The next section follows the pointer until it is placed.
    func penHover(at point: CGPoint) {
        surface.maskCursor = nil
        surface.toolTip = nil
        surface.musicNotesPathOverlay.penCursor = point
        surface.musicNotesPathOverlay.needsDisplay = true
        NSCursor.crosshair.set()
    }
}

extension WSSMusicNotesPathOverlay {
    func view(_ scene: SIMD2<Double>) -> CGPoint {
        CGPoint(
            x: Double(imageOrigin.x) + Double(zoom) * scene.x,
            y: Double(imageOrigin.y) + Double(zoom) * (Double(sceneHeight) - scene.y))
    }

    func scenePoint(_ point: CGPoint) -> SIMD2<Double> {
        SIMD2(
            Double(point.x - imageOrigin.x) / Double(zoom),
            Double(sceneHeight) - Double(point.y - imageOrigin.y) / Double(zoom))
    }

    func distance(_ scene: SIMD2<Double>, to point: CGPoint) -> CGFloat {
        let place = view(scene)
        return hypot(place.x - point.x, place.y - point.y)
    }

    private func outlined(_ line: NSBezierPath, color: NSColor, width: CGFloat) {
        NSColor.black.withAlphaComponent(0.65).setStroke()
        line.lineWidth = width + 3
        line.stroke()
        color.setStroke()
        line.lineWidth = width
        line.stroke()
    }

    private func dot(_ center: CGPoint, radius: CGFloat, square: Bool, fill: NSColor) {
        let rect = CGRect(
            x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
        let marker = square ? NSBezierPath(rect: rect) : NSBezierPath(ovalIn: rect)
        fill.setFill()
        marker.fill()
        NSColor.black.setStroke()
        marker.lineWidth = 1
        marker.stroke()
    }

    private func ring(_ center: CGPoint, radius: CGFloat) {
        let circle = NSBezierPath(
            ovalIn: CGRect(
                x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
        outlined(circle, color: .systemYellow, width: 2)
    }

    /// The drawn sections, the preview to the pointer, anchors and grips.
    func drawPen(_ drawing: WSSPathDrawing) {
        if drawing.phase == .chooseEnd {
            for end in [drawing.ends.start, drawing.ends.end] {
                dot(view(end), radius: metrics.target(4), square: false, fill: .white)
                ring(view(end), radius: metrics.target(9))
            }
            return
        }
        let anchors = drawing.anchors
        guard let last = anchors.last else {
            if let penCursor {
                dot(penCursor, radius: metrics.target(4), square: true, fill: .white)
            }
            return
        }
        // Only what is new: the existing path is drawn as usual underneath.
        let first = max(1, drawing.fixed)
        if anchors.count > first {
            let curve = NSBezierPath()
            curve.move(to: view(anchors[first - 1].position))
            for index in first..<anchors.count {
                curve.curve(
                    to: view(anchors[index].position),
                    controlPoint1: view(anchors[index - 1].outgoing),
                    controlPoint2: view(anchors[index].incoming))
            }
            outlined(curve, color: .white, width: 2)
        }
        if let penCursor, !drawing.isFull {
            let preview = NSBezierPath()
            preview.move(to: view(last.position))
            var target = penCursor
            var control = penCursor
            // On the first anchor the preview shows the closing curve.
            if drawing.canClose, distance(anchors[0].position, to: penCursor) <= metrics.target(9) {
                target = view(anchors[0].position)
                control = view(anchors[0].incoming)
                ring(target, radius: metrics.target(9))
            }
            preview.curve(to: target, controlPoint1: view(last.outgoing), controlPoint2: control)
            preview.setLineDash([6, 4], count: 2, phase: 0)
            outlined(preview, color: .white, width: 1.5)
        }
        for (index, anchor) in anchors.enumerated() {
            let center = view(anchor.position)
            // Grips of existing anchors are already part of the path.
            if index >= drawing.fixed - 1 {
                let grips =
                    index < drawing.fixed ? [anchor.outgoing] : [anchor.incoming, anchor.outgoing]
                for grip in grips where simd_distance(grip, anchor.position) > 0.01 {
                    let line = NSBezierPath()
                    line.move(to: center)
                    line.line(to: view(grip))
                    outlined(line, color: .systemYellow, width: 1)
                    dot(view(grip), radius: metrics.target(3), square: false, fill: .systemYellow)
                }
            }
            dot(
                center, radius: metrics.target(index == anchors.count - 1 ? 6 : 4),
                square: index == 0 && drawing.fixed == 0,
                fill: index == anchors.count - 1 ? .white : .systemTeal)
        }
    }
}
