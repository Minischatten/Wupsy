import Metal
import XCTest
import simd

@testable import Wupsy

/// The area based target selection (orders T2b and T3, with and without the perspective):
/// the target point is chosen over the reachable material first and the start
/// follows from it.
@MainActor final class WSSSlimeTargetAreaTests: XCTestCase {
    private struct Fixture {
        let model: WSSSceneDocumentV1
        let scene: WSSScene
        let folder: URL
        let surfaces: [Int: WSSSlimePuddlePrepared]
        let sourceIndex: Int
        let puddleIndex: Int

        func plan(
            _ mode: TargetPerspective, change: (inout WSSScene) -> Void = { _ in }
        ) throws -> (scene: WSSScene, reports: [WSSSlimeTargetReport]) {
            var scene = scene
            change(&scene)
            return try WSSSlimeTargetFixtures.plan(scene: scene, surfaces: surfaces, mode)
        }

        func source(_ scene: WSSScene, _ index: Int? = nil) -> WSSSlimeLayer {
            guard case .slime(let layer) = scene.layers[index ?? sourceIndex] else {
                fatalError()
            }
            return layer
        }

        func interaction(_ scene: WSSScene) throws -> WSSSlimePuddleInteraction {
            try XCTUnwrap(WSSSlimePuddleInteraction(scene: scene, surfaces: surfaces))
        }

        func edit(_ scene: inout WSSScene, _ change: (inout WSSSlimeLayer) -> Void) {
            guard case .slime(var layer) = scene.layers[sourceIndex] else { return }
            change(&layer)
            scene.layers[sourceIndex] = .slime(layer)
        }
    }

    private let d = TargetPerspective.flat
    private let e = TargetPerspective.perspective

    private func fixture(budget: Bool = false) throws -> Fixture {
        let (model, scene, folder) = try WSSSlimeTargetFixtures.load(budget: budget)
        let resources = try WSSStaticResources(
            scene: scene, assets: model.assetSource(root: folder),
            device: try WSSStaticTests().device())
        let source = try XCTUnwrap(
            scene.layers.firstIndex { if case .slime = $0 { return true } else { return false } })
        let puddle = try XCTUnwrap(
            scene.layers.firstIndex {
                if case .slimePuddle = $0 { return true } else { return false }
            })
        return Fixture(
            model: model, scene: scene, folder: folder, surfaces: resources.slimePuddles,
            sourceIndex: source, puddleIndex: puddle)
    }

    private func targets(
        _ plan: WSSSlimeTargetPlan, _ configuration: WSSSlimeConfiguration, count: Int
    ) -> [(event: UInt64, point: SIMD2<Float>, target: WSSSlimeTargetPlan.Target)?] {
        (0..<count).map { event in
            guard let target = plan.target(event: UInt64(event), configuration: configuration)
            else { return nil }
            return (UInt64(event), target.anchor + plan.fall * target.way, target)
        }
    }

    /// The model: every material point of the strip that keeps the edge distance and is
    /// reachable, on lines one pixel apart, with the lateral column and the depth band.
    private func model(
        _ plan: WSSSlimeTargetPlan, _ configuration: WSSSlimeConfiguration, columns: Int,
        bands: Int
    ) -> [Double] {
        let normal = SIMD2(-plan.fall.y, plan.fall.x)
        let half =
            (abs(simd_dot(normal, plan.regionX)) * configuration.regionWidth
                + abs(simd_dot(normal, plan.regionY)) * configuration.regionHeight) / 2
        let margin = WSSSlimeTargetPlan.edgeFraction * configuration.dropSize * 0.5
        var area = [Double](repeating: 0, count: columns * bands)
        var offset = -half + 0.5
        while offset < half {
            if let chord = plan.chord(across: offset) {
                let reference = plan.center + normal * offset + plan.fall * chord.entry
                var way = plan.padExtent + configuration.dropSize * 1.175
                while way < chord.exit - chord.entry + plan.reach {
                    let point = reference + plan.fall * way
                    if -plan.signedDistance(at: point) >= margin {
                        let depth = min(
                            0.999, max(0, (plan.high - point.y) / (plan.high - plan.low)))
                        let column = min(
                            columns - 1, Int((offset + half) / (2 * half) * Float(columns)))
                        area[column * bands + Int(depth * Float(bands))] += 1
                    }
                    way += 1
                }
            }
            offset += 1
        }
        return area
    }

    private func chiSquare(observed: [Double], model: [Double]) -> (value: Double, degrees: Int) {
        let total = model.reduce(0, +)
        let scale = observed.reduce(0, +) / total
        var value = 0.0
        var degrees = -1
        for (o, m) in zip(observed, model) where m * scale >= 5 {
            value += (o - m * scale) * (o - m * scale) / (m * scale)
            degrees += 1
        }
        return (value, degrees)
    }

    private func histogram(
        _ plan: WSSSlimeTargetPlan,
        _ list: [(event: UInt64, point: SIMD2<Float>, target: WSSSlimeTargetPlan.Target)?],
        half: Float, columns: Int, bands: Int
    ) -> [Double] {
        let normal = SIMD2(-plan.fall.y, plan.fall.x)
        var observed = [Double](repeating: 0, count: columns * bands)
        for case let entry? in list {
            let across = simd_dot(entry.point - plan.center, normal)
            let column = min(
                columns - 1, max(0, Int((across + half) / (2 * half) * Float(columns))))
            observed[column * bands + min(bands - 1, Int(entry.target.depth * Float(bands)))] += 1
        }
        return observed
    }

    private func half(_ plan: WSSSlimeTargetPlan, _ configuration: WSSSlimeConfiguration) -> Float {
        let normal = SIMD2(-plan.fall.y, plan.fall.x)
        return
            (abs(simd_dot(normal, plan.regionX)) * configuration.regionWidth
            + abs(simd_dot(normal, plan.regionY)) * configuration.regionHeight) / 2
    }

    /// Whether every target of the plan is valid in the geometry of its own source.
    private func checkValid(
        _ plan: WSSSlimeTargetPlan, _ configuration: WSSSlimeConfiguration, count: Int,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        for event in 0..<count {
            guard let target = plan.target(event: UInt64(event), configuration: configuration)
            else {
                XCTFail("no target for event \(event)", file: file, line: line)
                continue
            }
            let point = target.anchor + plan.fall * target.way
            XCTAssertLessThan(plan.signedDistance(at: point), 0, file: file, line: line)
            let diameter = configuration.baseSized(event: UInt64(event)).dropSize
            XCTAssertGreaterThanOrEqual(
                -plan.signedDistance(at: point),
                WSSSlimeTargetPlan.edgeFraction * diameter * 0.5 * 0.98, "event \(event)",
                file: file, line: line)
            // The start lies in the spawn rectangle, the drop falls straight to the point.
            let local = target.anchor - plan.center
            XCTAssertLessThanOrEqual(
                abs(simd_dot(local, plan.regionX)), configuration.regionWidth / 2 + 0.01,
                file: file, line: line)
            XCTAssertLessThanOrEqual(
                abs(simd_dot(local, plan.regionY)), configuration.regionHeight / 2 + 0.01,
                file: file, line: line)
            XCTAssertGreaterThanOrEqual(
                target.way, plan.padExtent + diameter * 1.175 - 0.01,
                "event \(event) pad \(plan.padExtent) diameter \(diameter) way \(target.way) anchor \(target.anchor) entry \(target.entry)",
                file: file, line: line)
            XCTAssertLessThanOrEqual(target.way, plan.reach + 0.01, file: file, line: line)
            XCTAssertEqual(
                configuration.spawnOffset(
                    event: UInt64(event), axisX: plan.regionX, axisY: plan.regionY),
                local, file: file, line: line)
        }
    }

    /// Over the area of the strip the points are uniform.
    func testAreaDistributionMatchesTheModel() throws {
        let f = try fixture()
        let columns = 10
        let bands = 8
        let n = 6000
        for (label, settings) in [("D", d)] {
            let (planned, _) = try f.plan(settings)
            let configuration = f.source(planned).configuration
            let plan = try XCTUnwrap(configuration.puddleTarget)
            let list = targets(plan, configuration, count: n)
            XCTAssertEqual(list.compactMap { $0 }.count, n, label)
            let observed = histogram(
                plan, list, half: half(plan, configuration), columns: columns, bands: bands)
            let area = model(plan, configuration, columns: columns, bands: bands)
            let fit = chiSquare(observed: observed, model: area)
            XCTAssertLessThan(
                fit.value, Double(fit.degrees) + 4 * (2 * Double(fit.degrees)).squareRoot(), label)
        }
    }

    func testTargetsAreValidInBothVariants() throws {
        let f = try fixture()
        let assets = try f.model.assetSource(root: f.folder)
        guard case .slimePuddle(let puddle) = f.scene.layers[f.puddleIndex],
            let definition = puddle.drainMask
        else { return XCTFail("no drain mask") }
        let mask = try WSSMaskBitmap(assets.mask(for: WSSAssetID(value: definition.asset)))
        for settings in [d, e] {
            let (planned, reports) = try f.plan(settings)
            let configuration = f.source(planned).configuration
            let plan = try XCTUnwrap(configuration.puddleTarget)
            XCTAssertTrue(plan.lateral)
            checkValid(plan, configuration, count: 5000)
            // The painted openings: none of the points lies in one.
            for case let entry? in targets(plan, configuration, count: 5000) {
                let local = plan.local(entry.point)
                let x = min(max(Int(local.x), 0), mask.width - 1)
                let y = min(max(Int(local.y), 0), mask.height - 1)
                XCTAssertLessThan(Int(mask.pixels[y * mask.width + x]), 128)
            }
            let report = try XCTUnwrap(reports.first)
            XCTAssertGreaterThan(report.tableCells, 0)
        }
    }

    /// A region much wider than the puddle makes no failures, and the points reach
    /// the whole width of the puddle; a narrow or shifted one serves only its strip.
    func testWideNarrowAndShiftedRegions() throws {
        let f = try fixture()
        let natural = try f.plan(d).scene
        let puddleLow = try XCTUnwrap(
            f.surfaces[f.puddleIndex]
        )
        _ = puddleLow
        for (label, width, centerX): (String, Float, Float) in [
            ("wide", 2800, 800), ("narrow", 160, 800), ("shifted", 300, 330),
            ("shifted right", 260, 1330),
        ] {
            let (planned, reports) = try f.plan(d) {
                f.edit(&$0) { layer in
                    layer.configuration.regionWidth = width
                    layer.transform.center = [centerX, layer.transform.center[1]]
                }
            }
            XCTAssertEqual(reports.count, 1, label)
            let configuration = f.source(planned).configuration
            let plan = try XCTUnwrap(configuration.puddleTarget)
            checkValid(plan, configuration, count: 4000)
            let list = targets(plan, configuration, count: 4000)
            XCTAssertEqual(list.compactMap { $0 }.count, 4000, "no failures with \(label)")
            let xs = list.compactMap { $0?.point.x }
            let low = xs.min() ?? 0
            let high = xs.max() ?? 0
            print("T2b region \(label): points from x \(low) to \(high)")
            XCTAssertGreaterThanOrEqual(low, centerX - width / 2 - 0.01, label)
            XCTAssertLessThanOrEqual(high, centerX + width / 2 + 0.01, label)
            if label == "wide" {
                // The puddle spans about 230 to 1490.
                XCTAssertLessThan(low, 260)
                XCTAssertGreaterThan(high, 1450)
            }
        }
        _ = natural
    }

    /// A region beside the puddle reaches nothing: the source stays as it was, with
    /// no plan and so no hit that is not on material.
    func testNothingReachableLeavesTheSourceUnplanned() throws {
        let f = try fixture()
        let (planned, reports) = try f.plan(d) {
            f.edit(&$0) { layer in
                layer.configuration.regionWidth = 120
                layer.transform.center = [-3000, layer.transform.center[1]]
            }
        }
        XCTAssertTrue(reports.isEmpty)
        let layer = f.source(planned)
        XCTAssertNil(layer.configuration.puddleTarget)
        // Nothing of the source can reach a puddle: no hits at all.
        var hits = 0
        if let interaction = try WSSSlimePuddleInteraction(scene: planned, surfaces: f.surfaces) {
            for drop in interaction.sources.drops(from: 0, to: 40)
            where interaction.hit(drop) != nil { hits += 1 }
        }
        XCTAssertEqual(hits, 0)
    }

    /// Rotated puddle and source, another direction of fall: the same guarantees.
    func testRotatedGeometryAndOtherFallDirection() throws {
        let f = try fixture()
        for (rotation, direction, puddleRotation): (Float, Float, Float) in [
            (0.35, 180, 0), (-0.5, 160, 0.2), (0, 200, -0.15),
        ] {
            let (planned, reports) = try f.plan(e) {
                f.edit(&$0) { layer in
                    layer.transform.rotation = rotation
                    layer.configuration.direction = direction
                }
                if case .slimePuddle(var puddle) = $0.layers[f.puddleIndex] {
                    puddle.transform.rotation = puddleRotation
                    $0.layers[f.puddleIndex] = .slimePuddle(puddle)
                }
            }
            guard let report = reports.first else {
                XCTFail("no plan for rotation \(rotation) direction \(direction)")
                continue
            }
            let configuration = f.source(planned).configuration
            let plan = try XCTUnwrap(configuration.puddleTarget)
            checkValid(plan, configuration, count: 3000)
            let columns = 8
            let bands = 6
            let list = targets(plan, configuration, count: 6000)
            let fit = chiSquare(
                observed: histogram(
                    plan, list, half: half(plan, configuration), columns: columns, bands: bands),
                model: model(plan, configuration, columns: columns, bands: bands))
            print(
                "T2b rotation \(rotation) direction \(direction): chi-square", fit.value, "dof",
                fit.degrees, "distance", report.effectiveDistance, "interval",
                report.effectiveInterval)
            XCTAssertLessThan(
                fit.value, Double(fit.degrees) + 4 * (2 * Double(fit.degrees)).squareRoot())
            let layer = f.source(planned)
            XCTAssertLessThanOrEqual(
                try layer.fallingCapacity(transform: layer.nativeTransform()),
                WSSSlimeLayer.maxFallingPerSource)
        }
    }

    /// A puddle of one large body, a thin protrusion, a separate island and a hole:
    /// every part receives drops in proportion to its area, the hole none.
    func testIslandsProtrusionsAndHoles() throws {
        let base = try fixture()
        guard case .slimePuddle(var puddle) = base.scene.layers[base.puddleIndex],
            let definition = puddle.mask
        else { return XCTFail("no puddle mask") }
        let width = definition.width
        let height = definition.height
        var pixels = [UInt8](repeating: 0, count: width * height)
        func paint(_ inside: (Float, Float) -> Bool, _ value: UInt8) {
            for y in 0..<height {
                for x in 0..<width where inside(Float(x), Float(y)) {
                    pixels[y * width + x] = value
                }
            }
        }
        // Body, narrow protrusion to the right (40 px), island (45 px radius), hole (40 px).
        paint({ pow(($0 - 500) / 420, 2) + pow(($1 - 260) / 160, 2) < 1 }, 255)
        paint({ $0 > 880 && $0 < 1120 && abs($1 - 251) < 20 }, 255)
        paint({ hypot($0 - 1180, $1 - 380) < 45 }, 255)
        paint({ hypot($0 - 380, $1 - 260) < 40 }, 0)
        let bitmap = try WSSMaskBitmap(
            width: width, height: height, uvScale: SIMD2(1, 1), pixels: Data(pixels))
        puddle.mask = definition
        puddle.drainMask = nil
        puddle.shape = .custom
        var scene = base.scene
        scene.layers[base.puddleIndex] = .slimePuddle(puddle)
        var surfaces = base.surfaces
        surfaces[base.puddleIndex] = try WSSSlimePuddlePrepared.make(
            puddle.surface, painted: bitmap, device: try WSSStaticTests().device())
        let f = Fixture(
            model: base.model, scene: scene, folder: base.folder, surfaces: surfaces,
            sourceIndex: base.sourceIndex, puddleIndex: base.puddleIndex)
        let (planned, reports) = try f.plan(d) {
            f.edit(&$0) { layer in
                layer.configuration.regionWidth = 1500
                layer.configuration.sizeVariation = 0
                layer.transform.center = [870, layer.transform.center[1]]
            }
        }
        XCTAssertEqual(reports.count, 1)
        let configuration = f.source(planned).configuration
        let plan = try XCTUnwrap(configuration.puddleTarget)
        checkValid(plan, configuration, count: 5000)
        let columns = 24
        let bands = 4
        let list = targets(plan, configuration, count: 10000)
        let fit = chiSquare(
            observed: histogram(
                plan, list, half: half(plan, configuration), columns: columns, bands: bands),
            model: model(plan, configuration, columns: columns, bands: bands))
        print("T2b islands: chi-square", fit.value, "dof", fit.degrees)
        do {
            let o = histogram(
                plan, list, half: half(plan, configuration), columns: columns, bands: bands)
            let m = model(plan, configuration, columns: columns, bands: bands)
            let k = o.reduce(0, +) / m.reduce(0, +)
            for i in 0..<o.count where m[i] * k >= 5 {
                let z = (o[i] - m[i] * k) * (o[i] - m[i] * k) / (m[i] * k)
                if z > 8 {
                    print(
                        "  cell col", i / bands, "band", i % bands, "obs", o[i], "model", m[i] * k)
                }
            }
            for c in 0..<columns {
                let oc = (0..<bands).reduce(0.0) { $0 + o[c * bands + $1] }
                let mc = (0..<bands).reduce(0.0) { $0 + m[c * bands + $1] } * k
                print("  col", c, "obs", oc, "model", Int(mc))
            }
        }
        XCTAssertLessThan(
            fit.value, Double(fit.degrees) + 4 * (2 * Double(fit.degrees)).squareRoot())
        // The share per separate area, against its share of the material.
        var seen: [Int: Double] = [:]
        for case let entry? in list {
            seen[Int(plan.surface.area(at: plan.local(entry.point))), default: 0] += 1
        }
        XCTAssertEqual(seen.count, 2, "body with protrusion, and the island: \(seen)")
        let islandPixels = Double.pi * 45 * 45
        let bodyPixels = Double.pi * 420 * 160 - Double.pi * 40 * 40 + 240 * 40 - 0
        let islandWanted = islandPixels / (islandPixels + bodyPixels)
        let island = seen.min { $0.value < $1.value }!
        let share = island.value / Double(list.count)
        print("T2b island share of the drops \(share), share of the area \(islandWanted)")
        // The edge distance takes more of the small island than of the large body.
        XCTAssertGreaterThan(share, 0.5 * islandWanted)
        XCTAssertLessThan(share, 1.3 * islandWanted)
        // The thin protrusion (x beyond the body) is served.
        let protrusion = list.compactMap { $0 }.filter {
            $0.point.x > 228 + 940 && $0.point.x < 228 + 1110
        }
        XCTAssertGreaterThan(protrusion.count, 10, "thin protrusion served")
    }

    func testRepeatableInAnyOrder() throws {
        let f = try fixture()
        for settings in [d, e] {
            let (planned, _) = try f.plan(settings)
            let (again, _) = try f.plan(settings)
            let configuration = f.source(planned).configuration
            let plan = try XCTUnwrap(configuration.puddleTarget)
            let other = try XCTUnwrap(f.source(again).configuration.puddleTarget)
            let forward = targets(plan, configuration, count: 2500)
            var backwards: [WSSSlimeTargetPlan.Target?] = []
            for event in (0..<2500).reversed() {
                backwards.append(
                    other.target(
                        event: UInt64(event), configuration: f.source(again).configuration))
            }
            for (a, b) in zip(forward, backwards.reversed()) {
                XCTAssertEqual(a?.target, b)
            }
            // Formations take their own seeds from the same plan.
            let second = configuration.formation(1)
            XCTAssertNotEqual(
                plan.target(event: 4, configuration: second),
                plan.target(event: 4, configuration: configuration))
            XCTAssertEqual(
                plan.target(event: 4, configuration: second),
                other.target(event: 4, configuration: second))
        }
    }

    /// Source drawing, drop events and hit agree on start, size and the point.
    func testDrawingPathsAgreeAndEveryDropHits() throws {
        let f = try fixture()
        for settings in [d, e] {
            let (planned, report) = try f.plan(settings)
            let effective = try XCTUnwrap(report.first).effectiveDistance
            let layer = f.source(planned)
            let plan = try XCTUnwrap(layer.configuration.puddleTarget)
            let drawing = WSSSlimePrototype.Placement(
                try layer.nativeTransform(), direction: layer.configuration.direction)
            let interaction = try f.interaction(planned)
            var hits = 0
            for drop in interaction.sources.drops(from: 0, to: 60) where drop.release > 0 {
                let (formation, number) = WSSSlimeFormation.split(drop.event)
                XCTAssertEqual(formation, 0)
                let hit = try XCTUnwrap(interaction.hit(drop), "event \(drop.event)")
                hits += 1
                let target = try XCTUnwrap(
                    plan.target(event: number, configuration: layer.configuration))
                let point = drop.origin + drop.direction * hit.point
                // The drop of the events starts below the spawn position of its event.
                XCTAssertEqual(
                    simd_length(point - (target.anchor + plan.fall * target.way)), 0, accuracy: 0.01
                )
                XCTAssertEqual(
                    drop.diameter, layer.configuration.sized(event: number).dropSize)
                XCTAssertLessThan(hit.handover, hit.contactTime)
                XCTAssertLessThanOrEqual(hit.point, effective + 0.01)
                XCTAssertLessThan(plan.signedDistance(at: point), 0)
                // Sideways from the spawn position the drop never moves.
                let across = SIMD2(-plan.fall.y, plan.fall.x)
                XCTAssertEqual(simd_dot(drop.origin - target.anchor, across), 0, accuracy: 0.01)
                // The pad of the source is drawn where the event starts.
                let frames = WSSSlimePrototype.fixedFrames(
                    at: drop.start + 0.3, configuration: layer.configuration, drawing: drawing)
                if frames.sourceEvent == number {
                    XCTAssertEqual(
                        simd_length(frames.source.origin - (target.anchor - plan.center)), 0,
                        accuracy: 0.001)
                }
            }
            XCTAssertGreaterThan(hits, 20)
            // The drawn drop of a moment equals the state the puddle takes over.
            for time in stride(from: 1.0, to: 20.0, by: 0.61) {
                let frames = WSSSlimePrototype.fixedFrames(
                    at: time, configuration: layer.configuration, drawing: drawing)
                let drawn =
                    zip(frames.previousEvents, frames.previousDrops).map { ($0, $1) }
                    + [(frames.sourceEvent, frames.source)]
                for (event, frame) in drawn where frame.visibility > 0 {
                    guard
                        let drop = interaction.sources.drops(from: time, to: time).first(where: {
                            $0.event == event
                        }), let state = interaction.sources.state(of: drop, at: time)
                    else { continue }
                    XCTAssertEqual(state.radii.x, frame.drop.z, accuracy: 1e-4)
                    XCTAssertEqual(state.radii.y, frame.drop.w, accuracy: 1e-4)
                }
            }
        }
    }

    // MARK: Budget

    func testNoNeedlessLengtheningAndTheBudgetCase() throws {
        // Roomy: the interval stays, nothing is unreachable.
        let roomy = try fixture()
        let (roomyScene, roomyReports) = try roomy.plan(d)
        let report = try XCTUnwrap(roomyReports.first)
        XCTAssertEqual(report.effectiveInterval, report.storedInterval)
        XCTAssertEqual(report.unreachableShare, 0, accuracy: 0.001)
        XCTAssertEqual(report.effectiveDistance, report.neededDistance, accuracy: 0.01)
        // The budget case: the whole area stays reachable, the interval grows.
        let tight = try fixture(budget: true)
        for settings in [d, e] {
            let (scene, reports) = try tight.plan(settings)
            let r = try XCTUnwrap(reports.first)
            XCTAssertEqual(r.effectiveDistance, r.neededDistance, accuracy: 0.01)
            XCTAssertEqual(r.unreachableShare, 0, accuracy: 0.001)
            XCTAssertGreaterThanOrEqual(r.effectiveInterval, r.storedInterval)
            let layer = tight.source(scene)
            XCTAssertLessThanOrEqual(
                try layer.fallingCapacity(transform: layer.nativeTransform()),
                WSSSlimeLayer.maxFallingPerSource)
            // The stored settings are not touched.
            XCTAssertEqual(
                tight.source(tight.scene).configuration.dropInterval, r.storedInterval)
        }
        _ = roomyScene
    }

    /// Several sources of one scene share the budget of 64: the planning keeps it and
    /// lengthens the interval of the sources later in the layer order, where the area
    /// asks for more than the scene has left.
    func testSeveralSourcesShareTheSceneBudget() throws {
        let tight = try fixture(budget: true)
        for (copies, interval) in [(11, Float(1.4)), (10, Float(0.7)), (10, Float(0.58))] {
            var scene = tight.scene
            let original = tight.source(scene)
            for index in 0..<(copies - 1) {
                var copy = original
                copy.configuration.variationSeed = UInt32(100 + index)
                copy.transform.center = [Float(500 + 60 * index), copy.transform.center[1]]
                scene.layers.append(.slime(copy))
            }
            for case (let index, .slime(var layer)) in scene.layers.enumerated() {
                layer.configuration.dropInterval = interval
                scene.layers[index] = .slime(layer)
            }
            func capacity(_ scene: WSSScene) throws -> Int {
                try scene.layers.reduce(0) {
                    guard case .slime(let l) = $1 else { return $0 }
                    return $0 + (try l.fallingCapacity(transform: l.nativeTransform()))
                }
            }
            let stored = try capacity(scene)
            XCTAssertLessThanOrEqual(stored, WSSSlimeLayer.maxFallingPerScene)
            let (planned, reports) = try WSSSlimeTargetFixtures.plan(
                scene: scene, surfaces: tight.surfaces, e)
            let total = try capacity(planned)
            for case .slime(let layer) in planned.layers {
                XCTAssertLessThanOrEqual(
                    try layer.fallingCapacity(transform: layer.nativeTransform()),
                    WSSSlimeLayer.maxFallingPerSource)
            }
            print(
                "T2b scene budget interval \(interval): stored \(stored), planned \(total) of 64, "
                    + "\(reports.count) of \(copies) planned")
            for r in reports {
                print(
                    "  source", r.layer, "distance", r.effectiveDistance, "needed",
                    r.neededDistance, "interval", r.effectiveInterval, "stored",
                    r.storedInterval, "unreachable", r.unreachableShare)
            }
            XCTAssertLessThanOrEqual(total, WSSSlimeLayer.maxFallingPerScene)
            XCTAssertEqual(reports.count, copies)
            // The result does not depend on the layer order: identical sources get the same.
            XCTAssertEqual(Set(reports.map(\.effectiveInterval)).count, 1)
            // The area has priority over the rate, the stored settings stay as they were.
            for r in reports { XCTAssertEqual(r.unreachableShare, 0, accuracy: 0.001) }
            for case .slime(let layer) in scene.layers {
                XCTAssertEqual(layer.configuration.dropInterval, interval)
            }
        }
    }

    func testPlanIsPureAndSmall() throws {
        let f = try fixture()
        let (planned, reports) = try f.plan(e)
        let report = try XCTUnwrap(reports.first)
        // At most 512 cells of four bytes plus the small header.
        XCTAssertLessThanOrEqual(report.tableBytes, 512 * 4 + 4 + 64)
        XCTAssertGreaterThanOrEqual(report.tableCells, 64)
        // Without a link the scene stays as it was.
        let (same, none) = try f.plan(e) { f.edit(&$0) { $0.configuration.targetPuddle = nil } }
        XCTAssertTrue(none.isEmpty)
        XCTAssertNil(f.source(same).configuration.puddleTarget)
        _ = planned
    }
}
