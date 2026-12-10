import AppKit
import simd

/// Where the path overlay of the editor puts its aids, in view points. Computed
/// only when the static canvas redraws.
struct WSSPathGuides {
    /// One stretch of the path on a configured side of the depth target.
    struct Section {
        let side: WSSMusicNotesDepth.Side
        let points: [CGPoint]
        /// Dash length of a section behind the target; nil draws a solid line.
        let dash: CGFloat?
    }

    struct Mark {
        let number: Int
        let point: CGPoint
        let normal: CGVector
        let numberRect: CGRect
        let highlighted: Bool
    }

    struct Arrow {
        let center: CGPoint
        /// Unit direction of travel.
        let heading: CGVector
    }

    struct Endpoint {
        let isStart: Bool
        let text: String
        let point: CGPoint
        let labelRect: CGRect
    }

    var sections: [Section] = []
    var marks: [Mark] = []
    var arrows: [Arrow] = []
    var endpoints: [Endpoint] = []
}

/// The path as a polyline that can be addressed by its share of the arc length.
struct WSSPathPolyline {
    let points: [CGPoint]
    let progress: [CGFloat]
    let length: CGFloat

    init(points: [CGPoint]) {
        var distances: [CGFloat] = [0]
        for index in points.indices.dropFirst() {
            let a = points[index - 1]
            let b = points[index]
            distances.append(distances[index - 1] + hypot(b.x - a.x, b.y - a.y))
        }
        self.points = points
        length = distances.last ?? 0
        let total = max(length, .leastNonzeroMagnitude)
        progress = distances.map { $0 / total }
    }

    func point(at fraction: CGFloat) -> CGPoint {
        let target = min(1, max(0, fraction))
        var lower = 0
        var upper = progress.count - 1
        while upper - lower > 1 {
            let middle = (lower + upper) / 2
            if progress[middle] <= target { lower = middle } else { upper = middle }
        }
        let span = progress[upper] - progress[lower]
        let share = span > 0 ? (target - progress[lower]) / span : 0
        let a = points[lower]
        let b = points[upper]
        return CGPoint(x: a.x + (b.x - a.x) * share, y: a.y + (b.y - a.y) * share)
    }

    func slice(from start: CGFloat, to end: CGFloat) -> [CGPoint] {
        [point(at: start)]
            + points.indices.filter { progress[$0] > start && progress[$0] < end }.map {
                points[$0]
            } + [point(at: end)]
    }

    /// The share on the edge ending at `index` that is closest to `target`, within
    /// `from...to`, with its distance.
    private func project(_ target: CGPoint, edge index: Int, from: CGFloat, to: CGFloat) -> (
        fraction: CGFloat, distance: CGFloat
    )? {
        let low = progress[index - 1]
        let span = progress[index] - low
        guard progress[index] >= from, low <= to, span > 0 else { return nil }
        let a = points[index - 1]
        let b = points[index]
        let dx = b.x - a.x
        let dy = b.y - a.y
        let raw = ((target.x - a.x) * dx + (target.y - a.y) * dy) / max(dx * dx + dy * dy, 1e-12)
        let share = min((to - low) / span, 1, max((from - low) / span, 0, raw))
        return (
            low + span * share, hypot(target.x - a.x - dx * share, target.y - a.y - dy * share)
        )
    }

    /// The closest share within a stretch. Among equal distances the one nearest to
    /// `preferring` wins.
    func nearest(to target: CGPoint, from: CGFloat, to: CGFloat, preferring: CGFloat) -> CGFloat {
        var best = (fraction: min(to, max(from, preferring)), cost: CGFloat.infinity)
        for index in points.indices.dropFirst() {
            guard let hit = project(target, edge: index, from: from, to: to) else { continue }
            let cost = hit.distance + abs(hit.fraction - preferring) * length * 0.01
            if cost < best.cost { best = (hit.fraction, cost) }
        }
        return best.fraction
    }

    /// Every separate stretch passing within `radius` of a point, nearest first.
    func passes(near target: CGPoint, within radius: CGFloat) -> [CGFloat] {
        var runs: [(fraction: CGFloat, distance: CGFloat)] = []
        var last: CGFloat?
        for index in points.indices.dropFirst() {
            guard let hit = project(target, edge: index, from: 0, to: 1), hit.distance <= radius
            else { continue }
            // Edges that follow each other along the path belong to one pass.
            if let last, (progress[index - 1] - last) * length < radius {
                if hit.distance < runs[runs.count - 1].distance { runs[runs.count - 1] = hit }
            } else {
                runs.append(hit)
            }
            last = progress[index]
        }
        return runs.sorted { $0.distance < $1.distance }.map(\.fraction)
    }

    /// Direction along the anchor order, measured over a few points so that a
    /// single tiny edge does not decide it.
    func direction(at fraction: CGFloat) -> CGVector? {
        let step = length > 0 ? min(0.5, 4 / length) : 0
        let a = point(at: fraction - step)
        let b = point(at: fraction + step)
        let distance = hypot(b.x - a.x, b.y - a.y)
        guard distance > 0.001 else { return nil }
        return CGVector(dx: (b.x - a.x) / distance, dy: (b.y - a.y) / distance)
    }
}

private func square(_ center: CGPoint, _ side: CGFloat) -> CGRect {
    CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
}

private func overlap(_ rect: CGRect, _ others: [CGRect]) -> CGFloat {
    others.reduce(0) {
        let common = rect.intersection($1)
        return common.isNull ? $0 : $0 + common.width * common.height
    }
}

extension WSSMusicNotesPathOverlay {
    /// Places the aids so that numbers come first, then the endpoint labels, and
    /// the arrows move out of the way of both.
    func guides(_ path: WSSMusicNotesPath) -> WSSPathGuides {
        var result = WSSPathGuides()
        guard let line = polyline(path) else { return result }

        if depthSides.count == depthMarks.count + 1 {
            let bounds = [0] + depthMarks.map { CGFloat(min(100, max(0, $0))) / 100 } + [1]
            for (index, side) in depthSides.enumerated() where bounds[index + 1] > bounds[index] {
                let length = (bounds[index + 1] - bounds[index]) * line.length
                // Short sections get shorter dashes, so that they still show gaps.
                let dash = min(metrics.target(8), max(2, length / 4.6))
                result.sections.append(
                    .init(
                        side: side,
                        points: line.slice(from: bounds[index], to: bounds[index + 1]),
                        dash: side == .behind ? dash : nil))
            }
        }

        let anchors = path.anchors.map { anchor -> CGPoint in
            let view = viewport(anchor.position)
            return CGPoint(x: view.x, y: view.y)
        }
        var occupied = isEditing ? anchors.map { square($0, metrics.target(14)) } : []

        let numberSide = metrics.points(14)
        for (index, mark) in depthMarkPoints(path).enumerated() {
            let highlighted = index == highlightedMark
            let offset = metrics.target(highlighted ? 14 : 9) + numberSide * 0.7
            let candidates = [1, -1, 1.9, -1.9].map { factor -> CGRect in
                square(
                    CGPoint(
                        x: mark.point.x + mark.normal.dx * offset * factor,
                        y: mark.point.y + mark.normal.dy * offset * factor), numberSide)
            }
            let rect = candidates.min { overlap($0, occupied) < overlap($1, occupied) }!
            result.marks.append(
                .init(
                    number: index + 1, point: mark.point, normal: mark.normal,
                    numberRect: rect, highlighted: highlighted))
            occupied.append(rect)
            occupied.append(square(mark.point, metrics.target(12)))
        }

        // A closed path has no end of its own; it starts at its first anchor.
        let reversed = path.direction == .reverse
        var ends: [(isStart: Bool, fraction: CGFloat)] = [(true, reversed && !path.closed ? 1 : 0)]
        if !path.closed { ends.append((false, reversed ? 0 : 1)) }
        occupied += ends.map { square(line.point(at: $0.fraction), metrics.target(12)) }
        for end in ends {
            let point = line.point(at: end.fraction)
            let text = Localization.string(
                key: end.isStart ? "editor.path.start" : "editor.path.end",
                language: labelLanguage)
            let size = (text as NSString).size(withAttributes: labelAttributes)
            let box = CGSize(width: ceil(size.width) + 10, height: ceil(size.height) + 4)
            // Preferably beyond the end of the line, then all around the point.
            var outward = line.direction(at: end.fraction) ?? CGVector(dx: 1, dy: 0)
            if end.fraction == 0 { outward = CGVector(dx: -outward.dx, dy: -outward.dy) }
            let preferred = atan2(outward.dy, outward.dx)
            var best: (rect: CGRect, cost: CGFloat)?
            for ring in 0..<3 {
                for turn in [0, 1, -1, 2, -2, 3, -3, 4] {
                    let angle = preferred + CGFloat(turn) * .pi / 4
                    let reach = metrics.target(9) + CGFloat(ring) * box.height
                    var rect = CGRect(
                        x: point.x + cos(angle) * (reach + box.width / 2) - box.width / 2,
                        y: point.y + sin(angle) * (reach + box.height / 2) - box.height / 2,
                        width: box.width, height: box.height)
                    if bounds.width > box.width, bounds.height > box.height {
                        rect.origin.x = min(max(0, rect.minX), bounds.width - box.width)
                        rect.origin.y = min(max(0, rect.minY), bounds.height - box.height)
                    }
                    let crossed = line.points.filter { rect.contains($0) }.count
                    let cost =
                        overlap(rect, occupied) * 10 + CGFloat(min(crossed, 20)) * 4
                        + CGFloat(ring) * 30 + CGFloat(abs(turn))
                    if best == nil || cost < best!.cost { best = (rect, cost) }
                }
            }
            result.endpoints.append(
                .init(isStart: end.isStart, text: text, point: point, labelRect: best!.rect))
            occupied.append(best!.rect)
        }

        // One arrow per 160 points on screen, at most eight; none on a stub.
        guard line.length >= 24 else { return result }
        let count = min(8, max(1, Int(line.length / 160)))
        let size = metrics.target(14)
        for index in 0..<count {
            // Try the even position first, then nearby ones within its share.
            for shift in [0, 0.15, -0.15, 0.3, -0.3, 0.42, -0.42] as [CGFloat] {
                let fraction = (CGFloat(index) + 0.5 + shift) / CGFloat(count)
                let point = line.point(at: fraction)
                let rect = square(point, size)
                guard overlap(rect, occupied) == 0, let along = line.direction(at: fraction)
                else { continue }
                let sign: CGFloat = reversed ? -1 : 1
                result.arrows.append(
                    .init(
                        center: point,
                        heading: CGVector(dx: along.dx * sign, dy: along.dy * sign)))
                occupied.append(rect)
                break
            }
        }
        return result
    }
}
