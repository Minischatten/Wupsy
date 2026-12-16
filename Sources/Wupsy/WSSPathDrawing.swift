import Foundation
import simd

/// An unfinished pen drawing: a new path, or new anchors at one end of an open
/// path. Editor state only; the document changes when the drawing is finished.
struct WSSPathDrawing: Equatable {
    enum Phase: Equatable {
        case new
        /// Waiting for the end of the existing path to continue from.
        case chooseEnd
        case extend(atStart: Bool)
    }

    enum Hint: String {
        case limit, tooFew, closeNeedsThree, chooseEnd, invalid
    }

    enum Placement: Equatable {
        case added, ignored, full
    }

    let layer: WSSLayerID
    /// The path and movement rectangle of the layer when drawing began.
    let base: WSSMusicNotesPath
    let region: WSSSceneDocumentV1.Region
    let canvas: SIMD2<Double>
    let allowsClosing: Bool
    /// Whether path editing was on, to return to it afterwards.
    let wasEditing: Bool

    private(set) var phase: Phase
    /// Anchors in scene units, origin bottom left, in the order of drawing: an
    /// extension at the start holds the existing path reversed.
    private(set) var anchors: [WSSMusicNotesPath.Anchor] = []
    /// How many of them belong to the existing path.
    private(set) var fixed = 0
    var hint: Hint?
    /// Why the last attempt to finish was refused.
    var failure: String?

    init(
        layer: WSSLayerID, base: WSSMusicNotesPath, region: WSSSceneDocumentV1.Region,
        canvas: SIMD2<Double>, allowsClosing: Bool, wasEditing: Bool, extending: Bool
    ) {
        self.layer = layer
        self.base = base
        self.region = region
        self.canvas = canvas
        self.allowsClosing = allowsClosing
        self.wasEditing = wasEditing
        phase = extending ? .chooseEnd : .new
        if extending { hint = .chooseEnd }
    }

    var added: Int { anchors.count - fixed }
    var isExtension: Bool { phase != .new }
    var isFull: Bool { anchors.count >= WSSMusicNotesPath.maximumAnchors }
    var canFinish: Bool {
        phase == .new
            ? anchors.count >= WSSMusicNotesPath.minimumAnchors : fixed > 0 && added > 0
    }
    var canClose: Bool { phase == .new && allowsClosing && anchors.count >= 3 }

    /// An anchor of the existing path in scene units.
    func scene(_ anchor: WSSMusicNotesPath.Anchor) -> WSSMusicNotesPath.Anchor {
        let size = SIMD2(Double(region.width), Double(region.height))
        let origin = SIMD2(Double(region.x), Double(region.y))
        return .init(
            position: origin + anchor.position * size,
            incoming: origin + anchor.incoming * size,
            outgoing: origin + anchor.outgoing * size)
    }

    /// The two places an extension can start from.
    var ends: (start: SIMD2<Double>, end: SIMD2<Double>) {
        (scene(base.anchors[0]).position, scene(base.anchors[base.anchors.count - 1]).position)
    }

    /// Points stay on the image, or within the movement rectangle where that
    /// reaches beyond it.
    func clamped(_ point: SIMD2<Double>) -> SIMD2<Double> {
        let low = simd_min(.zero, SIMD2(Double(region.x), Double(region.y)))
        let high = simd_max(
            canvas,
            SIMD2(Double(region.x + region.width), Double(region.y + region.height)))
        return simd_clamp(point, low, high)
    }

    mutating func chooseEnd(atStart: Bool) {
        guard phase == .chooseEnd else { return }
        var list = base.anchors.map { scene($0) }
        if atStart {
            list = list.reversed().map {
                .init(position: $0.position, incoming: $0.outgoing, outgoing: $0.incoming)
            }
        }
        // The grip beyond an open end is unused: a corner until the user drags.
        list[list.count - 1].outgoing = list[list.count - 1].position
        anchors = list
        fixed = list.count
        phase = .extend(atStart: atStart)
        hint = isFull ? .limit : nil
    }

    /// Adds a corner anchor.
    mutating func add(_ point: SIMD2<Double>) -> Placement {
        guard phase != .chooseEnd else { return .ignored }
        guard !isFull else {
            hint = .limit
            return .full
        }
        let value = clamped(point)
        if let last = anchors.last,
            simd_distance(last.position, value) < WSSMusicNotesPath.minimumAnchorDistance
        {
            return .ignored
        }
        anchors.append(.init(position: value, incoming: value, outgoing: value))
        hint = isFull ? .limit : nil
        failure = nil
        return .added
    }

    /// Dragging after a click pulls out the grips of the last anchor: the one
    /// ahead follows the pointer, the one behind mirrors it. The grip towards
    /// the existing path never changes.
    mutating func dragLast(to point: SIMD2<Double>) {
        guard let index = anchors.indices.last else { return }
        let value = clamped(point)
        anchors[index].outgoing = value
        if index >= fixed {
            anchors[index].incoming = clamped(2 * anchors[index].position - value)
        }
        failure = nil
    }

    /// Shapes the closing curve by dragging on the first anchor.
    mutating func dragClosing(to point: SIMD2<Double>) {
        guard canClose else { return }
        anchors[0].incoming = clamped(2 * anchors[0].position - clamped(point))
    }

    /// Takes back the last drawn anchor. False where nothing is left to take back.
    @discardableResult mutating func removeLast() -> Bool {
        guard added > 0 else { return false }
        anchors.removeLast()
        if fixed > 0, anchors.count == fixed {
            anchors[fixed - 1].outgoing = anchors[fixed - 1].position
        }
        hint = isFull ? .limit : nil
        failure = nil
        return true
    }

    /// The finished curve with the movement rectangle it needs. The rectangle only
    /// grows, and only where an anchor or grip lies outside of it.
    func result(closed: Bool) throws -> (
        path: WSSMusicNotesPath, region: WSSSceneDocumentV1.Region
    ) {
        guard canFinish, !closed || canClose else {
            throw WSSSceneError.invalid("musicNotes path anchor count")
        }
        let atStart = phase == .extend(atStart: true)
        var drawn = anchors
        if !closed {
            // New open ends carry no unused grips.
            if fixed == 0 { drawn[0].incoming = drawn[0].position }
            drawn[drawn.count - 1].outgoing = drawn[drawn.count - 1].position
        }
        let points = drawn.flatMap { [$0.position, $0.incoming, $0.outgoing] }
        let low = points.reduce(points[0], simd_min)
        let high = points.reduce(points[0], simd_max)
        let left = Double(region.x)
        let bottom = Double(region.y)
        let right = left + Double(region.width)
        let top = bottom + Double(region.height)
        let tolerance = 0.001
        var target = region
        if low.x < left - tolerance || low.y < bottom - tolerance || high.x > right + tolerance
            || high.y > top + tolerance
        {
            // Whole units, outwards.
            let x = low.x < left - tolerance ? low.x.rounded(.down) : left
            let y = low.y < bottom - tolerance ? low.y.rounded(.down) : bottom
            let maximumX = high.x > right + tolerance ? high.x.rounded(.up) : right
            let maximumY = high.y > top + tolerance ? high.y.rounded(.up) : top
            target = .init(
                x: Float(x), y: Float(y), width: Float(maximumX - x),
                height: Float(maximumY - y))
        }
        do { try WSSMusicNotesLayer.validateRegion(target) } catch {
            throw WSSPathRejection.wrapping(error, in: .drawing)
        }
        let origin = SIMD2(Double(target.x), Double(target.y))
        let size = SIMD2(Double(target.width), Double(target.height))
        func unit(_ point: SIMD2<Double>) -> SIMD2<Double> {
            simd_clamp((point - origin) / size, .zero, SIMD2(repeating: 1))
        }
        func normalized(_ anchor: WSSMusicNotesPath.Anchor) -> WSSMusicNotesPath.Anchor {
            .init(
                position: unit(anchor.position), incoming: unit(anchor.incoming),
                outgoing: unit(anchor.outgoing))
        }
        var list = drawn.map(normalized)
        if fixed > 0, target == region {
            // The existing anchors keep their stored numbers exactly.
            let kept: [WSSMusicNotesPath.Anchor] =
                atStart
                ? base.anchors.reversed().map {
                    .init(position: $0.position, incoming: $0.outgoing, outgoing: $0.incoming)
                } : base.anchors
            let join = list[fixed - 1].outgoing
            list.replaceSubrange(0..<fixed, with: kept)
            list[fixed - 1].outgoing = join
        }
        if atStart {
            list = list.reversed().map {
                .init(position: $0.position, incoming: $0.outgoing, outgoing: $0.incoming)
            }
        }
        let path = WSSMusicNotesPath(
            enabled: true, closed: closed, direction: base.direction, anchors: list)
        do { _ = try path.prepare(in: target) } catch {
            throw WSSPathRejection.wrapping(error, in: .drawing)
        }
        return (path, target)
    }

    /// Where a share of the old path length, in percent, lies on the extended path.
    func positionMap(
        to path: WSSMusicNotesPath, in target: WSSSceneDocumentV1.Region
    ) throws -> ((Float) -> Float)? {
        guard case .extend(let atStart) = phase else { return nil }
        let old = try base.prepare(in: region).length
        let new = try path.prepare(in: target).length
        let offset = atStart ? new - old : 0
        return { Float(min(100, max(0, (Double($0) / 100 * old + offset) / new * 100))) }
    }
}
