import AppKit
import simd

/// Temporary alignment lines and content frame during a move. Editor only.
@MainActor final class WSSCanvasSnapOverlay: NSView {
    /// How far a line reaches beyond the canvas, so edge lines stand out.
    static let overhang: CGFloat = 12
    static let color = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)
    var sceneSize = CGSize.zero
    var imageOrigin = CGPoint.zero { didSet { needsDisplay = true } }
    var zoom: CGFloat = 1 { didSet { needsDisplay = true } }
    var display: WSSSnapDisplay? {
        didSet { if display != oldValue { needsDisplay = true } }
    }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func view(_ point: SIMD2<Float>) -> CGPoint {
        WSSCanvasGeometry.viewportPoint(
            point, origin: imageOrigin, zoom: zoom, height: sceneSize.height)
    }

    var guidePaths: [(CGPoint, CGPoint)] {
        guard let display else { return [] }
        let width = Float(sceneSize.width)
        let height = Float(sceneSize.height)
        let extra = Self.overhang
        return display.vertical.map {
            let top = view(SIMD2($0, height))
            let bottom = view(SIMD2($0, 0))
            return (CGPoint(x: top.x, y: top.y - extra), CGPoint(x: bottom.x, y: bottom.y + extra))
        }
            + display.horizontal.map {
                let left = view(SIMD2(0, $0))
                let right = view(SIMD2(width, $0))
                return (
                    CGPoint(x: left.x - extra, y: left.y), CGPoint(x: right.x + extra, y: right.y)
                )
            }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let display, sceneSize.width > 0 else { return }
        if let minimum = display.contentMinimum, let maximum = display.contentMaximum {
            let a = view(SIMD2(minimum.x, maximum.y))
            let b = view(SIMD2(maximum.x, minimum.y))
            stroke(
                NSBezierPath(rect: CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)),
                dashed: true)
        }
        for (start, end) in guidePaths {
            let path = NSBezierPath()
            path.move(to: start)
            path.line(to: end)
            stroke(path, dashed: false)
        }
    }

    /// A dark underlay keeps the line readable on light and dark ground.
    private func stroke(_ path: NSBezierPath, dashed: Bool) {
        if dashed { path.setLineDash([4, 3], count: 2, phase: 0) }
        NSColor.black.withAlphaComponent(0.45).setStroke()
        path.lineWidth = 3
        path.stroke()
        Self.color.setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}
