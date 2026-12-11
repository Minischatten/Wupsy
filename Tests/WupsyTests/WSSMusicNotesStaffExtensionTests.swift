import Foundation
import XCTest
import simd

@testable import Wupsy

/// Staff lines of an open path continued to the canvas edge.
final class WSSMusicNotesStaffExtensionTests: XCTestCase {
    private typealias Point = SIMD2<Double>
    private typealias Geometry = WSSMusicNotesStaff.Geometry

    private let canvas = Point(400, 300)

    private func anchor(_ x: Double, _ y: Double) -> WSSMusicNotesPath.Anchor {
        let point = Point(x, y)
        return .init(position: point, incoming: point, outgoing: point)
    }

    private func layer(
        from a: Point, to b: Point, start: Bool = false, end: Bool = false,
        region: WSSSceneDocumentV1.Region = .init(x: 0, y: 0, width: 400, height: 300),
        closed: Bool = false
    ) -> WSSMusicNotesLayer {
        var staff = WSSMusicNotesStaff()
        staff.enabled = true
        staff.spacing = 12
        staff.width = 2
        staff.color = .init(red: 1, green: 0, blue: 0)
        staff.opacity = 1
        staff.extendStart = start ? true : nil
        staff.extendEnd = end ? true : nil
        var notes = WSSMusicNotesLayer.Configuration()
        notes.count = 0
        var layer = WSSMusicNotesLayer(region: region, notes: notes, staff: staff)
        var anchors = [anchor(a.x, a.y), anchor(b.x, b.y)]
        if closed { anchors.append(anchor(0.5, 0.9)) }
        layer.path = .init(enabled: true, closed: closed, direction: .forward, anchors: anchors)
        return layer
    }

    private func geometry(_ layer: WSSMusicNotesLayer) throws -> Geometry {
        try XCTUnwrap(layer.preparedStaff(canvas: canvas))
    }

    /// The vertices that the extensions add to each of the five lines.
    private func added(_ layer: WSSMusicNotesLayer) throws -> [[Point]] {
        var plain = layer
        plain.staff?.extendStart = nil
        plain.staff?.extendEnd = nil
        let base = try geometry(plain)
        let extended = try geometry(layer)
        XCTAssertEqual(extended.origin, base.origin)
        XCTAssertEqual(extended.hasTightTurns, base.hasTightTurns)
        return zip(base.lineRanges, extended.lineRanges).map { old, new in
            // The path itself is drawn exactly as before.
            XCTAssertEqual(
                Array(extended.vertices[new.prefix(old.count)]), Array(base.vertices[old]))
            XCTAssertEqual(
                Array(extended.progress[new.prefix(old.count)]), Array(base.progress[old]))
            return new.dropFirst(old.count).map {
                Point(extended.vertices[$0]) + extended.origin
                    + Point(Double(layer.region.x), Double(layer.region.y))
            }
        }
    }

    private func onEdge(_ point: Point) -> Bool {
        abs(point.x) < 0.01 || abs(point.y) < 0.01 || abs(point.x - canvas.x) < 0.01
            || abs(point.y - canvas.y) < 0.01
    }

    /// Every added vertex lies on the canvas and on the straight continuation of
    /// its line, and each requested end of each line reaches an edge.
    private func verify(
        _ layer: WSSMusicNotesLayer, scales: (Double, Double) = (1, 1),
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let region = Point(Double(layer.region.width), Double(layer.region.height))
        let offset = Point(Double(layer.region.x), Double(layer.region.y))
        let anchors = try XCTUnwrap(layer.path).anchors
        let a = anchors[0].position * region + offset
        let b = anchors[1].position * region + offset
        let direction = simd_normalize(b - a)
        let normal = Point(-direction.y, direction.x)
        let staff = try XCTUnwrap(layer.staff)
        for (index, vertices) in try added(layer).enumerated() {
            var before: [Point] = []
            var after: [Point] = []
            for vertex in vertices {
                XCTAssertTrue(
                    (-0.01...canvas.x + 0.01).contains(vertex.x)
                        && (-0.01...canvas.y + 0.01).contains(vertex.y),
                    "outside the canvas: \(vertex)", file: file, line: line)
                let beyondStart = simd_dot(vertex - (a + b) / 2, direction) < 0
                if beyondStart { before.append(vertex) } else { after.append(vertex) }
                // Spacing and width are those of this end, with no kink.
                let scale = beyondStart ? scales.0 : scales.1
                let distance = simd_dot(vertex - a, normal)
                let expected = Double(index - 2) * 12 * scale
                XCTAssertEqual(
                    abs(distance - expected), scale, accuracy: 0.01, file: file, line: line)
            }
            let reversed = layer.path?.direction == .reverse
            let first = reversed ? staff.extendEnd : staff.extendStart
            let last = reversed ? staff.extendStart : staff.extendEnd
            XCTAssertEqual(before.isEmpty, first != true, file: file, line: line)
            XCTAssertEqual(after.isEmpty, last != true, file: file, line: line)
            for side in [before, after] where !side.isEmpty {
                XCTAssertTrue(side.contains(where: onEdge), file: file, line: line)
            }
        }
    }

    func testSlantedHorizontalAndVerticalEndsReachTheCanvas() throws {
        let paths: [(Point, Point)] = [
            (Point(0.3, 0.35), Point(0.7, 0.65)),  // slanted
            (Point(0.2, 0.7), Point(0.8, 0.3)),  // slanted, falling
            (Point(0.25, 0.5), Point(0.75, 0.5)),  // horizontal
            (Point(0.5, 0.25), Point(0.5, 0.75)),  // vertical
        ]
        for (a, b) in paths {
            for (start, end) in [(true, false), (false, true), (true, true)] {
                try verify(layer(from: a, to: b, start: start, end: end))
            }
        }
    }

    func testTheScreenshotCaseClosesEveryGapAtASlantedImageEdge() throws {
        // The last anchor sits on the right canvas edge, reached at a slant, so the
        // lines on one side of the path stop short of it.
        let notes = layer(from: Point(0.3, 0.7), to: Point(1, 0.3), end: true)
        let lines = try added(notes)
        // The two lines inside, and the visible half of the middle one on the edge.
        XCTAssertEqual(lines.filter { !$0.isEmpty }.count, 3)
        for vertices in lines where !vertices.isEmpty {
            XCTAssertTrue(vertices.contains { abs($0.x - canvas.x) < 0.01 })
        }
    }

    func testTheCanvasIsTheLimitNotTheMovementFrame() throws {
        let notes = layer(
            from: Point(0, 0.5), to: Point(1, 0.5), start: true, end: true,
            region: .init(x: 100, y: 100, width: 150, height: 80))
        try verify(notes)
        let x = try added(notes).flatMap { $0 }.map(\.x)
        XCTAssertEqual(x.min()!, 0, accuracy: 0.01)
        XCTAssertEqual(x.max()!, canvas.x, accuracy: 0.01)
    }

    func testPerspectiveKeepsSpacingAndWidthOfEachEnd() throws {
        for (start, end): (Float, Float) in [(100, 30), (30, 100), (200, 200), (10, 150)] {
            var notes = layer(from: Point(0.25, 0.5), to: Point(0.75, 0.5), start: true, end: true)
            var perspective = WSSMusicNotesPerspective()
            perspective.enabled = true
            perspective.start = start
            perspective.end = end
            notes.perspective = perspective
            try verify(notes, scales: (Double(start) / 100, Double(end) / 100))
        }
    }

    /// Which geometric ends carry added lines: before the first anchor and beyond
    /// the last one, on a path that runs from left to right.
    private func extendedSides(_ layer: WSSMusicNotesLayer) throws -> [Bool] {
        let x = try added(layer).flatMap { $0 }.map(\.x)
        return [x.contains { $0 < canvas.x / 2 }, x.contains { $0 > canvas.x / 2 }]
    }

    func testOptionsFollowTheTravelDirection() throws {
        let cases: [(WSSMusicNotesPath.Direction, Bool, Bool, [Bool])] = [
            (.forward, false, false, [false, false]),
            (.forward, true, false, [true, false]),
            (.forward, false, true, [false, true]),
            (.forward, true, true, [true, true]),
            (.reverse, false, false, [false, false]),
            (.reverse, true, false, [false, true]),
            (.reverse, false, true, [true, false]),
            (.reverse, true, true, [true, true]),
        ]
        for (direction, start, end, expected) in cases {
            var notes = layer(from: Point(0.3, 0.4), to: Point(0.7, 0.6), start: start, end: end)
            notes.path?.direction = direction
            XCTAssertEqual(try extendedSides(notes), expected, "\(direction) \(start) \(end)")
            try verify(notes)
        }
    }

    func testSwitchingTheDirectionMovesOnlyASingleExtension() throws {
        for (start, end) in [(false, false), (true, true), (true, false), (false, true)] {
            var notes = layer(from: Point(0.3, 0.4), to: Point(0.7, 0.6), start: start, end: end)
            let forward = try geometry(notes)
            notes.path?.direction = .reverse
            if start == end {
                XCTAssertEqual(try geometry(notes), forward)
            } else {
                XCTAssertNotEqual(try geometry(notes), forward)
            }
            notes.path?.direction = .forward
            XCTAssertEqual(try geometry(notes), forward)
        }
    }

    @MainActor func testExtensionsSitAtTheMarkerOfTheSameName() throws {
        for direction: WSSMusicNotesPath.Direction in [.forward, .reverse] {
            for atStart in [true, false] {
                var notes = layer(
                    from: Point(0.3, 0.4), to: Point(0.7, 0.6), start: atStart, end: !atStart)
                notes.path?.direction = direction
                let path = try XCTUnwrap(notes.path)
                let overlay = WSSMusicNotesPathOverlay()
                overlay.frame = CGRect(x: 0, y: 0, width: 400, height: 300)
                overlay.region = notes.region
                overlay.sceneHeight = 300
                overlay.zoom = 1
                overlay.path = path
                let marker = try XCTUnwrap(
                    overlay.guides(path).endpoints.first { $0.isStart == atStart })
                let left = marker.point.x < 200
                XCTAssertEqual(try extendedSides(notes), [left, !left])
            }
        }
    }

    func testPerspectiveAndDepthStayWithTheGeometricEnd() throws {
        // Reversed, "start" is the last anchor: it takes that anchor's size and the
        // depth section at 100 %. "End" takes those of the first anchor.
        for atStart in [true, false] {
            var notes = layer(
                from: Point(0.25, 0.5), to: Point(0.75, 0.5), start: atStart, end: !atStart)
            notes.path?.direction = .reverse
            var perspective = WSSMusicNotesPerspective()
            perspective.enabled = true
            perspective.start = 160
            perspective.end = 40
            notes.perspective = perspective
            try verify(notes, scales: (1.6, 0.4))
            var plain = notes
            plain.staff?.extendStart = nil
            plain.staff?.extendEnd = nil
            let base = try geometry(plain)
            let extended = try geometry(notes)
            let progress = zip(base.lineRanges, extended.lineRanges).flatMap { old, new in
                new.dropFirst(old.count).map { extended.progress[$0] }
            }
            XCTAssertFalse(progress.isEmpty)
            XCTAssertTrue(progress.allSatisfy { $0 == (atStart ? 1 : 0) })
        }
    }

    func testEndsOutsideTheCanvas() throws {
        // Both ends already beyond the left and right edge: nothing to add.
        let beyond = layer(
            from: Point(0, 0.5), to: Point(1, 0.5), start: true, end: true,
            region: .init(x: -50, y: 0, width: 500, height: 300))
        XCTAssertTrue(try added(beyond).allSatisfy(\.isEmpty))
        // The end is left of the canvas and points into it. Continuing would cross
        // the whole picture, so no line appears.
        let inward = layer(
            from: Point(0, 0.5), to: Point(1, 0.5), end: true,
            region: .init(x: -120, y: 0, width: 80, height: 300))
        XCTAssertTrue(try added(inward).allSatisfy(\.isEmpty))
        // An end exactly on the edge and square to it has nothing left to cover.
        let flush = layer(from: Point(0, 0.5), to: Point(1, 0.5), start: true, end: true)
        XCTAssertTrue(try added(flush).allSatisfy(\.isEmpty))
        // Lines that run beside the canvas stay away from it.
        let beside = layer(
            from: Point(0, 0.5), to: Point(1, 0.5), start: true, end: true,
            region: .init(x: 100, y: 400, width: 200, height: 100))
        XCTAssertTrue(try added(beside).allSatisfy(\.isEmpty))
        // Of a staff straddling the edge the lines inside continue, and the visible
        // half of the middle one.
        let straddling = layer(
            from: Point(0.25, 0), to: Point(0.75, 0), start: true, end: true)
        XCTAssertEqual(try added(straddling).map(\.isEmpty), [true, true, false, false, false])
    }

    func testCurvedEndContinuesAlongItsBezierTangent() throws {
        var notes = layer(from: Point(0.25, 0.3), to: Point(0.75, 0.5), end: true)
        notes.path?.anchors[0].outgoing = Point(0.4, 0.8)
        notes.path?.anchors[1].incoming = Point(0.6, 0.3)
        let direction = simd_normalize((Point(0.75, 0.5) - Point(0.6, 0.3)) * canvas)
        let end = Point(0.75, 0.5) * canvas
        let normal = Point(-direction.y, direction.x)
        for (index, vertices) in try added(notes).enumerated() {
            XCTAssertFalse(vertices.isEmpty)
            for vertex in vertices {
                XCTAssertEqual(
                    abs(simd_dot(vertex - end, normal) - Double(index - 2) * 12), 1,
                    accuracy: 0.05)
            }
        }
    }

    func testClosedPathsAndHiddenStaffStayUnchanged() throws {
        var closed = layer(
            from: Point(0.3, 0.4), to: Point(0.7, 0.6), start: true, end: true, closed: true)
        let extended = try geometry(closed)
        closed.staff?.extendStart = nil
        closed.staff?.extendEnd = nil
        XCTAssertEqual(extended, try geometry(closed))

        var hidden = layer(from: Point(0.3, 0.4), to: Point(0.7, 0.6), start: true, end: true)
        hidden.staff?.enabled = false
        XCTAssertNil(try hidden.preparedStaff(canvas: canvas))

        var linear = layer(from: Point(0.3, 0.4), to: Point(0.7, 0.6), start: true, end: true)
        linear.path?.enabled = false
        let straight = try geometry(linear)
        linear.staff?.extendStart = nil
        linear.staff?.extendEnd = nil
        XCTAssertEqual(straight, try geometry(linear))
    }

    func testSwitchedOffOptionsAddNoDependencyOnPlacementOrCanvas() throws {
        var notes = layer(from: Point(0.3, 0.4), to: Point(0.7, 0.6))
        let staff = try XCTUnwrap(notes.staff)
        let key = WSSMusicNotesStaff.GeometryKey(layer: notes, staff: staff, canvas: canvas)
        XCTAssertNil(key.edges)
        notes.region = .init(x: 40, y: 20, width: 400, height: 300)
        XCTAssertEqual(
            key,
            WSSMusicNotesStaff.GeometryKey(layer: notes, staff: staff, canvas: Point(900, 900)))
    }

    func testBoundedVertexCount() throws {
        let notes = layer(from: Point(0.3, 0.35), to: Point(0.7, 0.65), start: true, end: true)
        let count = try added(notes).reduce(0) { $0 + $1.count }
        XCTAssertGreaterThan(count, 0)
        XCTAssertLessThanOrEqual(count, WSSMusicNotesStaff.maximumExtensionVertices)
    }

    func testOptionsAreStoredOnlyWhenSwitchedOn() throws {
        var staff = WSSMusicNotesStaff()
        staff.enabled = true
        let encoder = JSONEncoder()
        let old = String(decoding: try encoder.encode(staff), as: UTF8.self)
        XCTAssertFalse(old.contains("extend"))
        for (start, end) in [(true, false), (false, true), (true, true)] {
            staff.extendStart = start ? true : nil
            staff.extendEnd = end ? true : nil
            let data = try encoder.encode(staff)
            XCTAssertEqual(try JSONDecoder().decode(WSSMusicNotesStaff.self, from: data), staff)
            XCTAssertEqual(String(decoding: data, as: UTF8.self).contains("extendStart"), start)
            XCTAssertEqual(String(decoding: data, as: UTF8.self).contains("extendEnd"), end)
        }
        for value in ["null", "1", "\"true\""] {
            let invalid = old.dropLast() + ",\"extendEnd\":\(value)}"
            XCTAssertThrowsError(
                try JSONDecoder().decode(WSSMusicNotesStaff.self, from: Data(invalid.utf8)),
                value)
        }
    }

    // MARK: - Rendering

    private func document(_ notes: WSSMusicNotesLayer) throws -> WSSSceneDocumentV1 {
        let header = """
            {"format":"wss-scene","version":1,"title":"Staff","background":[0,0,0],
             "canvas":{"width":400,"height":300},"layers":[]}
            """
        var json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(header.utf8)) as? [String: Any])
        json["layers"] = [
            try JSONSerialization.jsonObject(
                with: JSONEncoder().encode(WSSSceneDocumentV1.Layer(content: .musicNotes(notes))))
        ]
        return try .decode(data: JSONSerialization.data(withJSONObject: json))
    }

    private func resources(_ layers: [WSSSceneLayer], assets: [WSSAssetID: WSSImageAsset] = [:])
        throws -> WSSStaticResources
    {
        try WSSStaticResources(
            scene: WSSScene(width: 400, height: 300, layers: layers),
            assets: WSSStaticTests.Assets(values: assets), device: WSSStaticTests().device())
    }

    private func render(_ resources: WSSStaticResources, time: Double = 0) throws -> Data {
        try WSSStormLightingRenderTests().render(resources, time: time, width: 400, height: 300).0
    }

    private func red(_ frame: Data, _ x: Int, _ y: Int) -> Int {
        Int(frame[((299 - y) * 400 + x) * 4 + 2])
    }

    func testRenderedLinesReachTheEdgeAndLeaveThePathUnchanged() throws {
        var notes = layer(from: Point(0.3, 0.5), to: Point(0.7, 0.5))
        let plain = try render(resources([.musicNotes(notes)]))
        for (start, end) in [(true, false), (false, true), (true, true)] {
            notes.staff?.extendStart = start ? true : nil
            notes.staff?.extendEnd = end ? true : nil
            let frame = try render(resources([.musicNotes(notes)]))
            for y in [126, 138, 150, 162, 174] {
                XCTAssertEqual(red(frame, 0, y) > 100, start)
                XCTAssertEqual(red(frame, 399, y) > 100, end)
                XCTAssertEqual(red(frame, 200, y), red(plain, 200, y))
                // No gap and no doubled coverage at the joins.
                XCTAssertEqual(red(frame, 120, y), start ? red(frame, 200, y) : red(plain, 120, y))
                XCTAssertEqual(red(frame, 279, y), end ? red(frame, 200, y) : red(plain, 279, y))
            }
        }
    }

    func testNoteMovementIsUnaffected() throws {
        var notes = layer(from: Point(0.3, 0.4), to: Point(0.7, 0.6))
        notes.notes.count = 9
        notes.notes.speed = 60
        notes.notes.hover = true
        notes.notes.rotation = true
        notes.notes.color = .init(red: 0, green: 1, blue: 0)
        notes.staff?.opacity = 0
        let plain = try resources([.musicNotes(notes)])
        notes.staff?.extendStart = true
        notes.staff?.extendEnd = true
        let extended = try resources([.musicNotes(notes)])
        XCTAssertTrue(extended.musicNotesStaffs.isEmpty)
        XCTAssertNil(extended.musicNotesStaffRenderer)
        for time in [0.0, 0.7, 3.4, 61] {
            XCTAssertEqual(try render(extended, time: time), try render(plain, time: time))
        }
        // The movement table depends on the path alone.
        XCTAssertEqual(
            try XCTUnwrap(notes.path).prepare(in: notes.region),
            try XCTUnwrap(layer(from: Point(0.3, 0.4), to: Point(0.7, 0.6)).path)
                .prepare(in: notes.region))
    }

    func testDepthOcclusionAppliesToTheExtensions() throws {
        let id = UUID()
        let asset = WSSAssetID(value: "foreground")
        var notes = layer(from: Point(0.3, 0.5), to: Point(0.7, 0.5), start: true, end: true)
        var depth = WSSMusicNotesDepth(target: id)
        depth.start = .behind
        depth.changes = [.init(position: 50, side: .inFront)]
        depth.includesStaff = true
        notes.depth = depth
        let image = WSSImageLayer(
            asset: asset, transform: .init(center: SIMD2(200, 150), size: SIMD2(400, 300)),
            depthID: id)
        let assets = [
            asset: WSSImageAsset(width: 1, height: 1, payload: .rgba8(Data([0, 0, 0, 255])))
        ]
        func frame() throws -> Data {
            try render(resources([.musicNotes(notes), .image(image)], assets: assets))
        }
        let routed = try frame()
        // The extension at the first anchor takes the section at 0 %, the one at the
        // last anchor that at 100 %.
        XCTAssertEqual(red(routed, 10, 150), 0)
        XCTAssertEqual(red(routed, 150, 150), 0)
        XCTAssertGreaterThan(red(routed, 250, 150), 200)
        XCTAssertGreaterThan(red(routed, 390, 150), 200)
        // Reversed, the start is at the last anchor, in front of the image.
        notes.path?.direction = .reverse
        notes.staff?.extendEnd = nil
        let reversed = try frame()
        XCTAssertGreaterThan(red(reversed, 390, 150), 200)
        notes.depth?.changes = [.init(position: 50, side: .behind)]
        notes.depth?.start = .inFront
        notes.staff?.extendEnd = true
        notes.staff?.extendStart = nil
        XCTAssertGreaterThan(red(try frame(), 10, 150), 200)
        notes.depth?.start = .behind
        notes.depth?.changes = [.init(position: 50, side: .inFront)]
        notes.staff?.extendStart = true
        notes.path?.direction = .forward
        // Lines that do not follow the depth changes stay behind the opaque image.
        notes.depth?.includesStaff = nil
        let unrouted = try frame()
        XCTAssertEqual(red(unrouted, 390, 150), 0)
    }

    func testRotatingAlphaTargetWithNotesAndExtendedStaff() throws {
        let id = UUID()
        let asset = WSSAssetID(value: "rotating")
        var notes = layer(from: Point(0.3, 0.5), to: Point(0.7, 0.5), start: true, end: true)
        notes.notes.count = 4
        notes.notes.speed = 0
        var depth = WSSMusicNotesDepth(target: id)
        depth.start = .behind
        depth.changes = [.init(position: 50, side: .inFront)]
        depth.includesStaff = true
        notes.depth = depth
        var image = WSSImageLayer(
            asset: asset, transform: .init(center: [200, 150], size: [400, 300]), depthID: id)
        let assets = [
            asset: WSSImageAsset(
                width: 2, height: 1, payload: .rgba8(Data([0, 0, 50, 128, 0, 0, 0, 0])),
                filter: .nearest)
        ]
        let transparent = [asset: WSSStaticTests().solid([0, 0, 0, 0])]
        let clean = try render(resources([.musicNotes(notes), .image(image)], assets: transparent))
        image.animation = WSSImageRotation()
        let rotated = try resources([.musicNotes(notes), .image(image)], assets: assets)
        let normal = try render(rotated)
        let narrow = try render(rotated, time: 4.0 / 3)
        let back = try render(rotated, time: 4)
        XCTAssertLessThan(red(normal, 10, 150), red(clean, 10, 150))
        XCTAssertEqual(red(narrow, 10, 150), red(clean, 10, 150))
        XCTAssertLessThan(red(narrow, 150, 150), red(clean, 150, 150))
        XCTAssertEqual(red(back, 10, 150), red(clean, 10, 150))
        XCTAssertEqual(red(back, 390, 150), red(clean, 390, 150))
        for time in [2.0, 6] {
            XCTAssertEqual(try render(rotated, time: time), clean)
        }
    }

    func testEditorUpdatesReuseOrRebuildTheStaffMesh() throws {
        var notes = layer(from: Point(0.3, 0.5), to: Point(0.7, 0.5))
        let initial = try document(notes)
        let first = try WSSStaticResources(
            scene: initial.scene(), assets: WSSStaticTests.Assets(values: [:]),
            device: WSSStaticTests().device())
        notes.staff?.extendEnd = true
        let switched = try document(notes)
        let second = try XCTUnwrap(first.updatingTransforms(from: initial, to: switched))
        XCTAssertFalse(first.musicNotesStaffs[0] === second.musicNotesStaffs[0])
        XCTAssertGreaterThan(red(try render(second), 399, 150), 200)
        // Turning the travel direction moves the extension to the other side.
        XCTAssertEqual(red(try render(second), 0, 150), 0)
        notes.path?.direction = .reverse
        let turned = try XCTUnwrap(
            second.updatingTransforms(from: switched, to: document(notes)))
        XCTAssertGreaterThan(red(try render(turned), 0, 150), 200)
        XCTAssertEqual(red(try render(turned), 399, 150), 0)
        notes.path?.direction = .forward
        // A moved frame keeps the lines on the canvas edge.
        notes.region = .init(x: -40, y: 0, width: 400, height: 300)
        let third = try XCTUnwrap(second.updatingTransforms(from: switched, to: document(notes)))
        XCTAssertFalse(second.musicNotesStaffs[0] === third.musicNotesStaffs[0])
        XCTAssertGreaterThan(red(try render(third), 399, 150), 200)
    }

    // MARK: - Editor

    @MainActor func testUndoRedoSaveReopenAndReset() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        addTeardownBlock { @MainActor in try await helper.tearDown() }
        let doc = try XCTUnwrap(helper.doc)
        try doc.addMusicNotes()
        let id = try XCTUnwrap(doc.selection?.layer)
        try doc.setMusicNotesPathEnabled(true, layer: id)
        try doc.changeMusicNotesStaff(id, name: "Staff") { $0.enabled = true }
        let path = doc.musicNotesLayer(id)?.path
        try doc.changeMusicNotesStaff(id, name: "Start") { $0.extendStart = true }
        try doc.changeMusicNotesStaff(id, name: "End") { $0.extendEnd = true }
        XCTAssertEqual(doc.musicNotesLayer(id)?.path, path)
        doc.undoManager.undo()
        XCTAssertEqual(doc.musicNotesLayer(id)?.staff?.extendStart, true)
        XCTAssertNil(doc.musicNotesLayer(id)?.staff?.extendEnd)
        doc.undoManager.undo()
        XCTAssertNil(doc.musicNotesLayer(id)?.staff?.extendStart)
        doc.undoManager.redo()
        doc.undoManager.redo()
        XCTAssertEqual(doc.musicNotesLayer(id)?.staff?.extendEnd, true)

        // A turned direction keeps the options and moves the visible extension.
        try doc.changeMusicNotesStaff(id, name: "End off") { $0.extendEnd = nil }
        let size = doc.state.workingModel.canvas
        let canvas = Point(Double(size.width), Double(size.height))
        func lines() throws -> Geometry? {
            try XCTUnwrap(doc.musicNotesLayer(id)).preparedStaff(canvas: canvas)
        }
        let forward = try lines()
        try doc.changeMusicNotesPath(id, name: "Direction") { $0?.direction = .reverse }
        XCTAssertEqual(doc.musicNotesLayer(id)?.staff?.extendStart, true)
        XCTAssertNil(doc.musicNotesLayer(id)?.staff?.extendEnd)
        let reversed = try lines()
        XCTAssertNotEqual(reversed, forward)
        doc.undoManager.undo()
        XCTAssertEqual(doc.musicNotesLayer(id)?.path?.direction, .forward)
        XCTAssertEqual(try lines(), forward)
        doc.undoManager.redo()
        XCTAssertEqual(doc.musicNotesLayer(id)?.path?.direction, .reverse)
        XCTAssertEqual(try lines(), reversed)

        let snapshot = doc.state.workingModel
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(doc.project.handle.wallpaper)
        XCTAssertEqual(reopened.document, snapshot)

        try doc.resetMusicNotes(id)
        XCTAssertNil(doc.musicNotesLayer(id)?.staff)
    }

    func testBackupAndRestoreKeepTheOptionsByteForByte() async throws {
        let restore = LibraryRestoreTests()
        try restore.setUpWithError()
        defer { try? restore.tearDownWithError() }
        let item = try restore.fixture.native("Wallpapers/WSS/ExtendedStaff")
        let directory = URL(fileURLWithPath: item.root)
        for name in ["base.png", "mask.png"] {
            try FileManager.default.removeItem(
                at: directory.appendingPathComponent("assets/" + name))
        }
        let model = try document(
            layer(from: Point(0.3, 0.4), to: Point(0.7, 0.6), start: true, end: true))
        let bytes = try model.encoded()
        try bytes.write(to: directory.appendingPathComponent("scene.wss.json"))
        try restore.fixture.save([item])
        let prepared = try await restore.prepare(restore.backup())
        defer { try? prepared.discard() }
        try prepared.validate()
        let wallpaper = try XCTUnwrap(
            ManagedWallpaperStore(storage: prepared.newRoot.appendingPathComponent("library.json"))
                .load().first)
        XCTAssertEqual(
            try Data(
                contentsOf: URL(fileURLWithPath: wallpaper.root).appendingPathComponent(
                    "scene.wss.json")), bytes)
        let project = try await WSSEditorProjectLoader().load(wallpaper)
        XCTAssertEqual(project.document, model)
    }

    /// The wallpapers of the manual check, written by
    /// `scripts/make-music-notes-staff-wallpapers.py`. Runs only when their folder is named.
    func testGeneratedWallpapersOpenLikeInTheApp() async throws {
        guard let path = ProcessInfo.processInfo.environment["WUPSY_K5_LIBRARY"] else {
            throw XCTSkip("WUPSY_K5_LIBRARY is not set")
        }
        let storage = URL(fileURLWithPath: path).appendingPathComponent(
            "Library/Application Support/Wupsy/library.json")
        let wallpapers = try ManagedWallpaperStore(storage: storage).load()
        XCTAssertEqual(wallpapers.count, 6)
        for wallpaper in wallpapers {
            let project = try await WSSEditorProjectLoader().load(wallpaper)
            _ = try await WSSStaticPreparation.shared.prepare(project.handle.wallpaper)
        }
    }
}
