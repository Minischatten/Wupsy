import AppKit

/// An open drag of one depth change point on the canvas: the model before it, for
/// one Undo step or for Escape.
struct WSSDepthDrag {
    let layer: WSSLayerID
    let index: Int
    let original: WSSSceneDocumentV1
}

extension WSSMusicNotesDepth {
    /// The smallest distance in percent a drag or the canvas menu keeps between two
    /// change points and to the ends of the path.
    static let canvasSpacing: Float = 0.1

    /// Inserts a change point at its place in the order. It switches to the other
    /// side than the section it splits.
    mutating func insertChange(at position: Float) -> Int {
        let index = changes.firstIndex { $0.position > position } ?? changes.count
        let side = index == 0 ? start : changes[index - 1].side
        changes.insert(
            .init(position: position, side: side == .inFront ? .behind : .inFront), at: index)
        return index
    }

    /// Where a change point may be moved without passing a neighbor. Nil where the
    /// neighbors leave no room.
    func canvasRange(of index: Int) -> ClosedRange<Float>? {
        guard changes.indices.contains(index) else { return nil }
        let lower = (index > 0 ? changes[index - 1].position : 0) + Self.canvasSpacing
        let upper =
            (index + 1 < changes.count ? changes[index + 1].position : 100) - Self.canvasSpacing
        return lower <= upper ? lower...upper : nil
    }

    /// Whether the canvas menu may add a change point here.
    func canInsertChange(at position: Float) -> Bool {
        changes.count < Self.maximumChanges && position >= Self.canvasSpacing
            && position <= 100 - Self.canvasSpacing
            && changes.allSatisfy { abs($0.position - position) >= Self.canvasSpacing }
    }
}

extension WSSEditorDocument {
    /// The depth settings of a path layer that can have change points.
    func pathDepth(_ id: WSSLayerID) -> WSSMusicNotesDepth? {
        if let notes = musicNotesLayer(id) {
            return notes.placementMode == .animatedPath ? notes.depth : nil
        }
        if let particles = particlesLayer(id), particles.source.followsPath {
            return particles.depth
        }
        return slimeLayer(id)?.depth
    }

    /// One Undo step through the same layer operations as the inspector.
    func changePathDepth(
        _ id: WSSLayerID, name: String, change: (inout WSSMusicNotesDepth) -> Void
    ) throws {
        guard finishEditing() else { return }
        if particlesLayer(id) != nil {
            try changeParticles(id, name: name) {
                guard var depth = $0.depth else { return }
                change(&depth)
                $0.depth = depth
            }
        } else if musicNotesLayer(id) != nil {
            try changeMusicNotesPlacement(id, name: name) {
                guard var depth = $0.depth else { return }
                change(&depth)
                $0.depth = depth
            }
        } else {
            try changeSlime(id, name: name) {
                guard var depth = $0.depth else { return }
                change(&depth)
                $0.depth = depth
            }
        }
    }

    func addDepthChange(at position: Float, layer id: WSSLayerID) throws {
        guard pathDepth(id)?.canInsertChange(at: position) == true else { return }
        var added: Int?
        try changePathDepth(id, name: WSSMusicNotesText.text("depthAdd")) {
            added = $0.insertChange(at: position)
        }
        if let added { highlightedDepthChange = .init(layer: id, index: added) }
    }

    func removeDepthChange(_ index: Int, layer id: WSSLayerID) throws {
        guard pathDepth(id)?.changes.indices.contains(index) == true else { return }
        // The following points move up by one number.
        highlightedDepthChange = nil
        try changePathDepth(id, name: WSSMusicNotesText.text("depthRemove")) {
            if $0.changes.indices.contains(index) { $0.changes.remove(at: index) }
        }
    }

    @discardableResult
    func beginDepthDrag(_ index: Int, layer id: WSSLayerID) -> Bool {
        guard permitsStructureEditing, finishEditing(), selection == .layer(id),
            pathDepth(id)?.changes.indices.contains(index) == true
        else { return false }
        depthDrag = .init(layer: id, index: index, original: state.workingModel)
        highlightedDepthChange = .init(layer: id, index: index)
        return true
    }

    func dragDepthChange(to position: Float) {
        guard let drag = depthDrag, permitsStructureEditing,
            let index = identity.layers.firstIndex(where: { $0.id == drag.layer }),
            var depth = pathDepth(drag.layer), let range = depth.canvasRange(of: drag.index)
        else { return }
        // Tenths of a percent read well in the inspector.
        let rounded = (position * 10).rounded() / 10
        let value = min(range.upperBound, max(range.lowerBound, rounded))
        guard value != depth.changes[drag.index].position else { return }
        depth.changes[drag.index].position = value
        var model = state.workingModel
        switch model.layers[index].content {
        case .particles(var layer):
            layer.depth = depth
            model.layers[index].content = .particles(layer)
        case .musicNotes(var notes):
            notes.depth = depth
            model.layers[index].content = .musicNotes(notes)
        case .slime(var slime):
            slime.depth = depth
            model.layers[index].content = .slime(slime)
        default: return
        }
        installMutation(model, ids: nil, selected: nil)
    }

    @discardableResult
    func finishDepthDrag(cancel: Bool = false) -> Bool {
        guard let drag = depthDrag else { return false }
        depthDrag = nil
        if drag.original != state.workingModel {
            if cancel {
                installMutation(drag.original, ids: nil, selected: nil)
            } else {
                registerModelUndo(drag.original, name: WSSMusicNotesText.text("depthMove"))
                objectWillChange.send()
            }
        }
        return true
    }
}

/// Follows the pointer along the path from where the mark is. Only a short stretch
/// around the current place is searched, so a crossing or a neighboring part of
/// the path never takes the mark over.
struct WSSDepthTracker {
    private let line: WSSPathPolyline
    /// Share of the arc length between 0 and 1.
    private(set) var fraction: CGFloat
    private let limits: ClosedRange<CGFloat>
    private var target: CGPoint
    /// From the pointer to the point on the path, as grabbed.
    private let grip: CGVector

    /// Distance of one search step and the stretch searched to either side, in points.
    private static let step: CGFloat = 4
    private static let reach: CGFloat = 12

    init(line: WSSPathPolyline, fraction: CGFloat, limits: ClosedRange<CGFloat>, grab: CGPoint) {
        self.line = line
        self.fraction = fraction
        self.limits = limits
        target = line.point(at: fraction)
        grip = CGVector(dx: target.x - grab.x, dy: target.y - grab.y)
    }

    @discardableResult mutating func move(to pointer: CGPoint) -> CGFloat {
        let next = CGPoint(x: pointer.x + grip.dx, y: pointer.y + grip.dy)
        let distance = hypot(next.x - target.x, next.y - target.y)
        // A fast movement is followed in short steps.
        let count = min(2000, max(1, Int((distance / Self.step).rounded(.up))))
        let window = Self.reach / max(line.length, 1)
        for index in 1...count {
            let share = CGFloat(index) / CGFloat(count)
            let point = CGPoint(
                x: target.x + (next.x - target.x) * share,
                y: target.y + (next.y - target.y) * share)
            let from = min(limits.upperBound, max(limits.lowerBound, fraction - window))
            let to = max(from, min(limits.upperBound, fraction + window))
            fraction = line.nearest(to: point, from: from, to: to, preferring: fraction)
        }
        target = next
        return fraction
    }
}

extension WSSMusicNotesPathOverlay {
    /// The path as the aids measure it, in view points.
    func polyline(_ path: WSSMusicNotesPath) -> WSSPathPolyline? {
        if usesStraightSource {
            return WSSPathPolyline(
                points: path.anchors.map {
                    let view = viewport($0.position)
                    return CGPoint(x: view.x, y: view.y)
                })
        }
        guard let region,
            let center = try? path.staffCenterline(
                scale: SIMD2(Double(region.width), Double(region.height)))
        else { return nil }
        let line = WSSPathPolyline(
            points: center.points.map {
                let view = viewport(regionPoint: center.origin + $0)
                return CGPoint(x: view.x, y: view.y)
            })
        return line.points.count > 1 ? line : nil
    }

    /// The change point whose tick or number is at this place. Of several, the one
    /// whose tick or number is closest, then the highlighted one.
    func depthMark(at point: CGPoint) -> Int? {
        guard let path, !depthMarks.isEmpty else { return nil }
        var best: (index: Int, distance: CGFloat)?
        for mark in guides(path).marks {
            let reach = metrics.target(mark.highlighted ? 14 : 9)
            let along =
                (point.x - mark.point.x) * mark.normal.dx
                + (point.y - mark.point.y) * mark.normal.dy
            let clamped = min(reach, max(-reach, along))
            let tick = hypot(
                point.x - mark.point.x - mark.normal.dx * clamped,
                point.y - mark.point.y - mark.normal.dy * clamped)
            let number = mark.numberRect.insetBy(dx: -3, dy: -3)
            let toNumber =
                number.contains(point)
                ? hypot(point.x - number.midX, point.y - number.midY) / 2 : .infinity
            guard tick <= metrics.target(8) || number.contains(point) else { continue }
            let distance = min(tick, toNumber) - (mark.highlighted ? 0.5 : 0)
            if best == nil || distance < best!.distance { best = (mark.number - 1, distance) }
        }
        return best?.index
    }

    /// The places of the path under the pointer in percent, nearest first. A
    /// crossing gives one for each of its two stretches.
    func pathPositions(at point: CGPoint) -> [Float] {
        guard let path, let line = polyline(path) else { return [] }
        return line.passes(near: point, within: metrics.target(8)).prefix(2).map {
            (Float($0) * 1000).rounded() / 10
        }
    }
}

/// A menu entry with its action.
final class WSSActionMenuItem: NSMenuItem {
    private var run: () -> Void = {}

    convenience init(_ title: String, run: (() -> Void)?) {
        self.init(title: title, action: nil, keyEquivalent: "")
        if let run {
            self.run = run
            target = self
            action = #selector(runEntry(_:))
        } else {
            isEnabled = false
        }
    }

    @objc private func runEntry(_ sender: Any?) { run() }
}
