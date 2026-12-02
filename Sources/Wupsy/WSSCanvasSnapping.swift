import Foundation
import simd

// Magnetic snapping of a moved image layer to the canvas edges and middle lines.
// All positions are scene units; thresholds are view points, so the feel does not
// depend on the zoom. Nothing here is stored in the document.

/// How far the used bounds reach from the layer center, in scene units. The two
/// sides may differ, for example with asymmetric transparent margins.
struct WSSSnapBounds: Equatable {
    var minimum: SIMD2<Float>
    var maximum: SIMD2<Float>

    /// The axis-aligned box of the whole transformed image.
    static func full(_ transform: WSSImageTransform) -> Self {
        let half = (simd_abs(transform.axisX) + simd_abs(transform.axisY)) / 2
        return Self(minimum: -half, maximum: half)
    }

    /// The axis-aligned box of the transformed image content. Content without any
    /// visible pixel falls back to the whole image.
    static func content(_ content: WSSImageContent, transform: WSSImageTransform) -> Self {
        guard case .hull(let points) = content, let first = points.first else {
            return full(transform)
        }
        func offset(_ local: SIMD2<Float>) -> SIMD2<Float> {
            transform.axisX * local.x + transform.axisY * local.y
        }
        var result = Self(minimum: offset(first), maximum: offset(first))
        for point in points.dropFirst() {
            result.minimum = simd_min(result.minimum, offset(point))
            result.maximum = simd_max(result.maximum, offset(point))
        }
        return result
    }
}

enum WSSSnapTarget: Int, CaseIterable {
    /// Left or bottom canvas edge, canvas middle, right or top canvas edge.
    case low, middle, high
}

/// One axis with its held target. Both axes work independently.
struct WSSSnapAxis: Equatable {
    static let engage = 7.0
    static let release = 11.0
    /// How much nearer another target must be to take over from the held one.
    static let advantage = 2.0

    let length: Float
    let minimum: Float
    let maximum: Float
    private(set) var held: WSSSnapTarget?

    init(length: Float, minimum: Float, maximum: Float) {
        self.length = length
        self.minimum = minimum
        self.maximum = maximum
    }

    /// The layer center that puts the used bounds exactly on a target.
    func center(for target: WSSSnapTarget) -> Float {
        switch target {
        case .low: return -minimum
        case .middle: return length / 2 - (minimum + maximum) / 2
        case .high: return length - maximum
        }
    }

    func line(for target: WSSSnapTarget) -> Float {
        switch target {
        case .low: return 0
        case .middle: return length / 2
        case .high: return length
        }
    }

    mutating func snap(_ free: Float, zoom: Double) -> Float {
        func distance(_ target: WSSSnapTarget) -> Double {
            abs(Double(free) - Double(center(for: target))) * zoom
        }
        // The middle wins a tie.
        let nearest = [WSSSnapTarget.middle, .low, .high]
            .filter { distance($0) <= Self.engage }
            .min { distance($0) < distance($1) - 0.0001 }
        if let current = held, distance(current) <= Self.release {
            if let nearest, distance(nearest) + Self.advantage <= distance(current) {
                held = nearest
            }
        } else {
            held = nearest
        }
        return held.map { center(for: $0) } ?? free
    }

    mutating func letGo() { held = nil }

    /// Every target line the held position satisfies; coinciding targets all show.
    var lines: [Float] {
        guard let held else { return [] }
        let position = center(for: held)
        return WSSSnapTarget.allCases.filter { abs(center(for: $0) - position) < 0.01 }
            .map { line(for: $0) }
    }
}

/// What the editor draws while a layer is dragged. Scene units.
struct WSSSnapDisplay: Equatable {
    var vertical: [Float] = []
    var horizontal: [Float] = []
    /// The used content bounds, only in the visible-content mode.
    var contentMinimum: SIMD2<Float>?
    var contentMaximum: SIMD2<Float>?
}

/// The snapping state of one move gesture. The bounds are fixed when it starts.
struct WSSCanvasSnap: Equatable {
    let bounds: WSSSnapBounds
    let showsContent: Bool
    private(set) var x: WSSSnapAxis
    private(set) var y: WSSSnapAxis
    private(set) var display: WSSSnapDisplay?

    init(bounds: WSSSnapBounds, canvas: SIMD2<Float>, showsContent: Bool) {
        self.bounds = bounds
        self.showsContent = showsContent
        x = WSSSnapAxis(length: canvas.x, minimum: bounds.minimum.x, maximum: bounds.maximum.x)
        y = WSSSnapAxis(length: canvas.y, minimum: bounds.minimum.y, maximum: bounds.maximum.y)
    }

    mutating func apply(_ free: SIMD2<Float>, zoom: Double, suspended: Bool) -> SIMD2<Float> {
        if suspended {
            x.letGo()
            y.letGo()
            display = nil
            return free
        }
        let result = SIMD2(x.snap(free.x, zoom: zoom), y.snap(free.y, zoom: zoom))
        display = WSSSnapDisplay(
            vertical: x.lines, horizontal: y.lines,
            contentMinimum: showsContent ? result + bounds.minimum : nil,
            contentMaximum: showsContent ? result + bounds.maximum : nil)
        return result
    }
}
