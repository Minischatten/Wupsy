import Foundation
import simd

/// A change of a whole path, in scene units around the middle of its movement
/// rectangle. The result is an ordinary path in an ordinary rectangle.
enum WSSPathTransform: Equatable {
    /// To the right and upwards.
    case move(x: Double, y: Double)
    /// Counterclockwise.
    case rotate(degrees: Double)
    /// Factors for width and height.
    case scale(x: Double, y: Double)
    case mirrorHorizontally, mirrorVertically

    var undoKey: String {
        switch self {
        case .move: return "moveUndo"
        case .rotate: return "rotateUndo"
        case .scale: return "scaleUndo"
        case .mirrorHorizontally, .mirrorVertically: return "mirrorUndo"
        }
    }

    /// Whether lengths along the curve change by different amounts, so that
    /// percentages of the path length name other points than before.
    var stretches: Bool {
        if case .scale(let x, let y) = self { return abs(x - y) > 1e-9 * max(abs(x), abs(y)) }
        return false
    }
}

extension WSSMusicNotesPath {
    typealias Placed = (path: WSSMusicNotesPath, region: WSSSceneDocumentV1.Region)

    /// The path after the change. Anchor order and direction stay. Nothing is
    /// cut off: where the curve turns out of its rectangle, the rectangle follows.
    /// A rectangle fitted to a free angle has sides of at least `shortestSide`.
    func transformed(
        _ change: WSSPathTransform, in region: WSSSceneDocumentV1.Region, shortestSide: Double = 1
    ) throws -> Placed {
        let origin = SIMD2(Double(region.x), Double(region.y))
        let size = SIMD2(Double(region.width), Double(region.height))
        let center = origin + size / 2
        func around(_ middle: SIMD2<Double>, _ side: SIMD2<Double>) -> WSSSceneDocumentV1.Region {
            .init(
                x: Float(middle.x - side.x / 2), y: Float(middle.y - side.y / 2),
                width: Float(side.x), height: Float(side.y))
        }
        /// The same stored numbers, moved within the rectangle.
        func renumbered(_ change: (SIMD2<Double>) -> SIMD2<Double>) -> WSSMusicNotesPath {
            var result = self
            result.anchors = anchors.map {
                .init(
                    position: change($0.position), incoming: change($0.incoming),
                    outgoing: change($0.outgoing))
            }
            return result
        }
        let result: Placed
        switch change {
        case .move(let x, let y):
            guard x.isFinite, y.isFinite else {
                throw WSSSceneError.invalid("musicNotes region")
            }
            result = (self, around(center + SIMD2(x, y), size))
        case .scale(let x, let y):
            guard x.isFinite, y.isFinite, x > 0, y > 0 else {
                throw WSSSceneError.invalid("musicNotes region")
            }
            result = (self, around(center, size * SIMD2(x, y)))
        case .mirrorHorizontally:
            result = (renumbered { SIMD2(1 - $0.x, $0.y) }, region)
        case .mirrorVertically:
            result = (renumbered { SIMD2($0.x, 1 - $0.y) }, region)
        case .rotate(let degrees):
            guard degrees.isFinite else { throw WSSSceneError.invalid("musicNotes region") }
            let turn = (degrees.truncatingRemainder(dividingBy: 360) + 360)
                .truncatingRemainder(dividingBy: 360)
            let quarters = (turn / 90).rounded()
            if abs(turn - quarters * 90) < 1e-4 {
                // Quarter turns need no new fit: the rectangle turns with the curve.
                switch Int(quarters) % 4 {
                case 1: result = (renumbered { SIMD2(1 - $0.y, $0.x) }, around(center, yx(size)))
                case 2: result = (renumbered { SIMD2(1 - $0.x, 1 - $0.y) }, region)
                case 3: result = (renumbered { SIMD2($0.y, 1 - $0.x) }, around(center, yx(size)))
                default: result = (self, region)
                }
            } else {
                result = rotated(
                    by: turn * .pi / 180, origin: origin, size: size, shortestSide: shortestSide)
            }
        }
        _ = try result.path.prepare(in: result.region)
        return result
    }

    private func yx(_ value: SIMD2<Double>) -> SIMD2<Double> { SIMD2(value.y, value.x) }

    /// Fits a rectangle around the turned anchors and grips, centered on the
    /// middle they turned about, so that further turns have the same middle.
    private func rotated(
        by angle: Double, origin: SIMD2<Double>, size: SIMD2<Double>, shortestSide: Double
    ) -> Placed {
        let center = origin + size / 2
        let (sine, cosine) = (sin(angle), cos(angle))
        func turned(_ unit: SIMD2<Double>) -> SIMD2<Double> {
            let offset = origin + unit * size - center
            return center
                + SIMD2(
                    offset.x * cosine - offset.y * sine, offset.x * sine + offset.y * cosine)
        }
        let points = anchors.flatMap { [$0.position, $0.incoming, $0.outgoing] }.map(turned)
        let reach = points.reduce(SIMD2<Double>(0, 0)) { simd_max($0, simd_abs($1 - center)) }
        var side = SIMD2<Double>(0, 0)
        for axis in 0..<2 {
            // Whole units outwards; the tolerance keeps exact edges from growing.
            side[axis] = max((2 * reach[axis] - 0.001).rounded(.up), shortestSide, 1)
        }
        let region = WSSSceneDocumentV1.Region(
            x: Float(center.x - side.x / 2), y: Float(center.y - side.y / 2),
            width: Float(side.x), height: Float(side.y))
        let start = SIMD2(Double(region.x), Double(region.y))
        let extent = SIMD2(Double(region.width), Double(region.height))
        func unit(_ old: SIMD2<Double>) -> SIMD2<Double> {
            // Only removes rounding noise of the edges; every point lies inside.
            simd_clamp((turned(old) - start) / extent, SIMD2(0, 0), SIMD2(1, 1))
        }
        var result = self
        result.anchors = anchors.map {
            .init(
                position: unit($0.position), incoming: unit($0.incoming),
                outgoing: unit($0.outgoing))
        }
        return (result, region)
    }

    /// Where places given in percent of the path length lie after the rectangle
    /// changed from `old` to `new`: at the same points of the curve. Nil where
    /// both sides changed alike, so that every percentage keeps its point.
    ///
    /// A stretch maps each straight piece of the flattened curve onto a straight
    /// piece and keeps the ratios along it. So a place is found by its piece and
    /// its share of it, never by distance, and crossings can't be confused.
    func stretchMap(from old: SIMD2<Double>, to new: SIMD2<Double>) throws
        -> ((Float) -> Float)?
    {
        guard abs(old.x * new.y - old.y * new.x) > 1e-5 * abs(old.x * new.y) else { return nil }
        let points = try staffCenterline(scale: new).points
        var before = [0.0]
        var after = [0.0]
        for index in points.indices.dropFirst() {
            let step = points[index] - points[index - 1]
            after.append(after[index - 1] + simd_length(step))
            before.append(before[index - 1] + simd_length(step * old / new))
        }
        guard let oldLength = before.last, let newLength = after.last, oldLength > 0, newLength > 0
        else { return nil }
        return { percent in
            guard percent > 0, percent < 100 else { return percent }
            let target = Double(percent) / 100 * oldLength
            var low = 0
            var high = before.count - 1
            while high - low > 1 {
                let middle = (low + high) / 2
                if before[middle] < target { low = middle } else { high = middle }
            }
            let span = before[high] - before[low]
            let share = span > 0 ? (target - before[low]) / span : 0
            return Float((after[low] + share * (after[high] - after[low])) / newLength * 100)
        }
    }
}

extension WSSSceneDocumentV1.Layer.Content {
    /// The layer with another curve or movement rectangle. With `stretched`,
    /// depth change points and the place of a single symbol stay at their points
    /// of the curve. Every other setting stays as it is.
    func replacingPath(
        _ path: WSSMusicNotesPath, region: WSSSceneDocumentV1.Region, stretched: Bool
    ) throws -> Self {
        guard let current = pathLayer else { return self }
        if case .particles(var layer) = self {
            layer.source = .bezier(region: region, path: path)
            try layer.source.validate()
            if stretched, let depth = layer.depth, !depth.changes.isEmpty {
                let map = try path.stretchMap(
                    from: SIMD2(Double(current.region.width), Double(current.region.height)),
                    to: SIMD2(Double(region.width), Double(region.height)))
                if let map { layer.depth = depth.moved(map) }
            }
            return .particles(layer)
        }
        var map: ((Float) -> Float)?
        if stretched {
            map = try path.stretchMap(
                from: SIMD2(Double(current.region.width), Double(current.region.height)),
                to: SIMD2(Double(region.width), Double(region.height)))
        }
        switch self {
        case .musicNotes(var notes):
            notes.path = path
            notes.region = region
            if let map {
                notes.depth = notes.depth?.moved(map)
                if notes.anchorPosition != nil || notes.placementMode == .anchoredSingle {
                    notes.anchorPosition = map(notes.anchorPosition ?? 50)
                }
            }
            return .musicNotes(notes)
        case .text(var text):
            text.path = path
            text.region = region
            if let map { text.motion.position = map(text.motion.position) }
            return .text(text)
        case .slime(var slime):
            slime.path = path
            slime.flowRegion = region
            try slime.validateFlowGeometry()
            if let map { slime.depth = slime.depth?.moved(map) }
            return .slime(slime)
        default: return self
        }
    }

    /// Notes are drawn at most 48 % as large as the shorter side of their
    /// rectangle. A refitted rectangle keeps enough of that side that no note is
    /// drawn smaller or larger. 1 where nothing depends on it.
    var shortestSideKeepingNoteSize: Double {
        guard case .musicNotes(let notes) = self else { return 1 }
        let perspective = notes.activePerspective?.factors
        let largest =
            notes.singleSymbol?.size
            ?? notes.notes.size * max(1, perspective.map { max($0.x, $0.y) } ?? 1)
        return min(
            Double(min(notes.region.width, notes.region.height)), (Double(largest) / 0.48))
    }

    /// The layer with its whole path changed.
    func transformingPath(_ change: WSSPathTransform) throws -> Self {
        guard let layer = pathLayer, let path = layer.path else { return self }
        do {
            let result = try path.transformed(
                change, in: layer.region, shortestSide: shortestSideKeepingNoteSize)
            return try replacingPath(
                result.path, region: result.region, stretched: change.stretches)
        } catch WSSSceneError.invalid(let detail) {
            if let reason = WSSPathRejection.reason(ofDetail: detail) {
                throw WSSPathRejection(
                    reason: reason, context: .change, detail: layer.pathErrorDetail(detail))
            }
            throw WSSSceneError.invalid(layer.pathErrorDetail(detail))
        }
    }
}

extension WSSSceneDocumentV1.Layer.Content {
    /// For a member of a path group: the layer with its whole path changed, its own
    /// places left where they are, and the map that moves the places of every member
    /// where the change stretches the path. `shortestSide` comes from the whole group.
    func transformedPathForGroup(_ change: WSSPathTransform, shortestSide: Double) throws -> (
        content: Self, places: ((Float) -> Float)?
    ) {
        guard let layer = pathLayer, let path = layer.path else { return (self, nil) }
        do {
            let result = try path.transformed(change, in: layer.region, shortestSide: shortestSide)
            let content = try replacingPath(result.path, region: result.region, stretched: false)
            guard change.stretches else { return (content, nil) }
            let places = try result.path.stretchMap(
                from: SIMD2(Double(layer.region.width), Double(layer.region.height)),
                to: SIMD2(Double(result.region.width), Double(result.region.height)))
            return (content, places)
        } catch WSSSceneError.invalid(let detail) {
            throw WSSSceneError.invalid(layer.pathErrorDetail(detail))
        }
    }
}

extension WSSSceneDocumentV1 {
    /// The shortest side a refitted movement rectangle of the layer at `index` keeps: in a
    /// path group the largest any Music Notes member needs, so that no member's notes
    /// are drawn smaller. Members share the rectangle, so their own values compare.
    func pathShortestSide(at index: Int) -> Double {
        pathGroupMembers(of: index).map { layers[$0].content.shortestSideKeepingNoteSize }
            .max() ?? 1
    }
}

/// The values typed into the inspector. They belong to the editor, not the scene.
struct WSSPathTransformInput: Equatable {
    var moveX: Float = 0
    var moveY: Float = 0
    var angle: Float = 15
    var size: Float = 100
    var width: Float = 100
    var height: Float = 100
}

extension WSSEditorDocument {
    func canTransformPath(_ id: WSSLayerID) -> Bool {
        pathDrawing == nil && canDrawPath(id)
    }

    /// One whole-path change as one Undo step. An invalid result changes nothing.
    func transformPath(_ change: WSSPathTransform, layer id: WSSLayerID) throws {
        guard permitsStructureEditing, finishEditing(), canTransformPath(id),
            let index = identity.layers.firstIndex(where: { $0.id == id })
        else { return }
        finishMusicNotesPathGesture()
        endCanvasTransform()
        var model = state.workingModel
        if model.layers[index].pathLink != nil {
            // The whole group as one candidate: the shared geometry, one map for the
            // places of every member, the rectangle wide enough for every member's notes.
            let changed: (content: WSSSceneDocumentV1.Layer.Content, places: ((Float) -> Float)?)
            do {
                changed = try model.layers[index].content.transformedPathForGroup(
                    change, shortestSide: model.pathShortestSide(at: index))
            } catch {
                throw pathGroupGeometryRefusal(error, at: index, context: .change)
            }
            guard
                let linked = try linkedPathModel(
                    at: index, content: changed.content, places: changed.places,
                    context: .change)
            else { return }
            try mutate(linked, name: WSSPathTransformText.text(change.undoKey))
            return
        }
        model.layers[index].content = try model.layers[index].content.transformingPath(change)
        do { try mutate(model, name: WSSPathTransformText.text(change.undoKey)) } catch {
            throw WSSPathRejection.wrapping(error, in: .change)
        }
    }
}

extension WSSEditorDocument {
    /// A path the member's own preparation refuses, worded as a refusal of the shape all
    /// members share. Other errors stay as they are.
    func pathGroupGeometryRefusal(
        _ error: Error, at index: Int, context: WSSPathRejection.Context
    ) -> Error {
        guard case WSSSceneError.invalid(let detail) = error else { return error }
        return WSSPathGroupRefusal(
            rejection: .init(
                cause: .geometry(WSSPathRejection.reason(ofDetail: detail)), layers: [],
                members: state.workingModel.pathGroupMembers(of: index), underlying: error),
            context: context, names: [])
    }
}

enum WSSPathTransformText {
    static func text(_ key: String, language: String? = nil) -> String {
        let full = "editor.path.transform." + key
        if let language { return Localization.string(key: full, language: language) }
        return Localization.string(key: full)
    }
}
