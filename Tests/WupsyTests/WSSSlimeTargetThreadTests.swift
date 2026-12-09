import Metal
import XCTest
import simd

@testable import Wupsy

/// Target planning of hanging filaments (orders T2c and T3, with and without the perspective): the
/// same plan as the direct drop, with the release at the filament's tip.
@MainActor final class WSSSlimeTargetThreadTests: XCTestCase {
    private let d = TargetPerspective.flat
    private let e = TargetPerspective.perspective

    private struct Fixture {
        let scene: WSSScene
        let surfaces: [Int: WSSSlimePuddlePrepared]
        let source: Int
        let puddle: Int

        func layer(_ scene: WSSScene, _ index: Int? = nil) -> WSSSlimeLayer {
            guard case .slime(let layer) = scene.layers[index ?? source] else { fatalError() }
            return layer
        }

        func plan(_ mode: TargetPerspective, _ change: (inout WSSScene) -> Void = { _ in })
            throws -> (scene: WSSScene, reports: [WSSSlimeTargetReport])
        {
            var scene = scene
            change(&scene)
            return try WSSSlimeTargetFixtures.plan(scene: scene, surfaces: surfaces, mode)
        }

        func edit(_ scene: inout WSSScene, _ change: (inout WSSSlimeLayer) -> Void) {
            guard case .slime(var layer) = scene.layers[source] else { return }
            change(&layer)
            scene.layers[source] = .slime(layer)
        }

        func interaction(_ scene: WSSScene) throws -> WSSSlimePuddleInteraction {
            try XCTUnwrap(WSSSlimePuddleInteraction(scene: scene, surfaces: surfaces))
        }
    }

    /// The direct drop test scene with its source turned into a hanging filament whose
    /// interval fits the time the filament needs.
    private func fixture(
        budget: Bool = false, interval: Float = 3.2, variation: Float = 0.2
    ) throws -> Fixture {
        let (model, loaded, folder) = try WSSSlimeTargetFixtures.load(budget: budget)
        var scene = loaded
        let resources = try WSSStaticResources(
            scene: scene, assets: model.assetSource(root: folder),
            device: try WSSStaticTests().device())
        let source = try XCTUnwrap(
            scene.layers.firstIndex { if case .slime = $0 { return true } else { return false } })
        let puddle = try XCTUnwrap(
            scene.layers.firstIndex {
                if case .slimePuddle = $0 { return true } else { return false }
            })
        guard case .slime(var layer) = scene.layers[source] else { fatalError() }
        layer.configuration.mode = .hangingThread
        layer.configuration.dropInterval = interval
        layer.configuration.intervalVariation = variation
        scene.layers[source] = .slime(layer)
        return Fixture(
            scene: scene, surfaces: resources.slimePuddles, source: source, puddle: puddle)
    }

    private func drawing(_ layer: WSSSlimeLayer) throws -> WSSSlimePrototype.Placement {
        WSSSlimePrototype.Placement(
            try layer.nativeTransform(), direction: layer.configuration.direction)
    }

    private func point(
        _ plan: WSSSlimeTargetPlan, _ target: WSSSlimeTargetPlan.Target, diameter: Float
    ) -> SIMD2<Float> {
        target.anchor + plan.normal * plan.shift(diameter) + plan.fall * target.way
    }

    // MARK: Planning of filaments

    func testBothPerspectiveModesPlanHangingFilaments() throws {
        let f = try fixture()
        for mode in [d, e] {
            let (scene, reports) = try f.plan(mode)
            let report = try XCTUnwrap(reports.first)
            XCTAssertTrue(report.hanging)
            let plan = try XCTUnwrap(f.layer(scene).configuration.puddleTarget)
            XCTAssertNotNil(plan.hang)
            XCTAssertTrue(plan.lateral)
            XCTAssertEqual(plan.perspective, mode == .perspective)
            // The stored scene is not touched.
            XCTAssertNil(f.layer(f.scene).configuration.puddleTarget)
        }
    }

    func testWithoutPlanNothingChanges() throws {
        let f = try fixture()
        let layer = f.layer(f.scene)
        let configuration = layer.configuration
        for event in UInt64(0)..<40 {
            XCTAssertEqual(configuration.sized(event: event), configuration.baseSized(event: event))
            XCTAssertEqual(
                configuration.spawnOffset(event: event, axisX: [1, 0], axisY: [0, 1]),
                configuration.plainSpawnOffset(event: event, axisX: [1, 0], axisY: [0, 1]))
        }
        // Without a link the filament frames are those of the stored scene.
        let (planned, _) = try f.plan(e) { f.edit(&$0) { $0.configuration.targetPuddle = nil } }
        let drawing = try drawing(layer)
        for time in stride(from: 0.2, to: 14.0, by: 0.37) {
            XCTAssertEqual(
                WSSSlimePrototype.fixedFrames(
                    at: time, configuration: f.layer(planned).configuration, drawing: drawing
                ).source,
                WSSSlimePrototype.fixedFrames(
                    at: time, configuration: configuration, drawing: drawing
                ).source)
        }
    }

    // MARK: The release at the filament's tip

    /// The drop lets go beside the anchor by the filament's lean: the planned point is
    /// on the line it then falls along, for every size.
    func testTheFallLineStartsAtTheTipAndHitsThePlannedPoint() throws {
        let f = try fixture()
        for settings in [d, e] {
            let (planned, reports) = try f.plan(settings)
            let report = try XCTUnwrap(reports.first)
            let layer = f.layer(planned)
            let plan = try XCTUnwrap(layer.configuration.puddleTarget)
            let drawing = try drawing(layer)
            let interaction = try f.interaction(planned)
            var hits = 0
            for drop in interaction.sources.drops(from: 0, to: 120) where drop.release > 0 {
                let (_, number) = WSSSlimeFormation.split(drop.event)
                let hit = try XCTUnwrap(interaction.hit(drop), "event \(drop.event)")
                hits += 1
                let target = try XCTUnwrap(
                    plan.target(event: number, configuration: layer.configuration))
                let sized = layer.configuration.sized(event: number)
                XCTAssertEqual(drop.diameter, sized.dropSize)
                let impact = drop.origin + drop.direction * hit.point
                XCTAssertEqual(
                    simd_length(impact - point(plan, target, diameter: sized.dropSize)), 0,
                    accuracy: 0.01)
                // The line is the one beside the anchor by the lean of this size.
                XCTAssertEqual(
                    simd_dot(drop.origin - target.anchor, plan.normal),
                    plan.shift(sized.dropSize), accuracy: 0.001)
                XCTAssertLessThan(plan.signedDistance(at: impact), 0)
                XCTAssertLessThanOrEqual(hit.point, report.effectiveDistance + 0.01)
                XCTAssertLessThan(hit.handover, hit.contactTime)
                // The anchor lies in the spawn rectangle: that is where the pad is drawn.
                let local = target.anchor - plan.center
                XCTAssertLessThanOrEqual(
                    abs(simd_dot(local, plan.regionX)), layer.configuration.regionWidth / 2 + 0.01)
                XCTAssertLessThanOrEqual(
                    abs(simd_dot(local, plan.regionY)), layer.configuration.regionHeight / 2 + 0.01)
                // The drop starts below the anchor by the filament, and the fit is one.
                XCTAssertEqual(plan.hang?.release.fit, 1)
                _ = drawing
            }
            XCTAssertGreaterThan(hits, 20)
        }
    }

    /// Every phase of an event is drawn at the anchor of its plan, and the release does
    /// not jump: not in position, not in size.
    func testNoJumpAtReleaseAndTheFilamentFollowsItsAnchor() throws {
        let f = try fixture()
        for settings in [d, e] {
            let (planned, _) = try f.plan(settings)
            let layer = f.layer(planned)
            let plan = try XCTUnwrap(layer.configuration.puddleTarget)
            let drawing = try drawing(layer)
            let speed = Double(layer.configuration.speed)
            let release = WSSSlimePrototype.release / speed
            let interaction = try f.interaction(planned)
            var checked = 0
            for drop in interaction.sources.drops(from: 0, to: 100) where drop.start > 0 {
                let (_, number) = WSSSlimeFormation.split(drop.event)
                let target = try XCTUnwrap(
                    plan.target(event: number, configuration: layer.configuration))
                var previous: WSSSlimePrototype.Frame?
                // From the first moment of the event until the retraction has ended.
                for step in stride(from: 0.02, through: release + 1.0, by: 0.02) {
                    let frames = WSSSlimePrototype.fixedFrames(
                        at: drop.start + step, configuration: layer.configuration,
                        drawing: drawing)
                    guard frames.sourceEvent == number else { continue }
                    let frame = frames.source
                    XCTAssertEqual(
                        simd_length(frame.origin - (target.anchor - plan.center)), 0,
                        accuracy: 0.001, "event \(number) at \(step)")
                    if let before = previous, step > release - 0.05, step < release + 0.1 {
                        // Position and size of the drop change smoothly over 0.02 s.
                        XCTAssertLessThan(
                            simd_length(
                                SIMD2(frame.drop.x - before.drop.x, frame.drop.y - before.drop.y)),
                            3.5, "event \(number) at \(step)")
                        XCTAssertEqual(frame.drop.z, before.drop.z, accuracy: 0.8)
                        XCTAssertEqual(frame.drop.w, before.drop.w, accuracy: 1.5)
                    }
                    previous = frame
                }
                // The detached drop is the one the puddle takes over, after the release.
                let time = drop.release + 0.1
                let frames = WSSSlimePrototype.fixedFrames(
                    at: time, configuration: layer.configuration, drawing: drawing)
                let drawn: WSSSlimePrototype.Frame? =
                    frames.previousEvents.firstIndex(of: number).map { frames.previousDrops[$0] }
                    ?? (frames.sourceEvent == number ? frames.source : nil)
                if let drawn, let state = interaction.sources.state(of: drop, at: time) {
                    XCTAssertEqual(state.radii.x, drawn.drop.z, accuracy: 1e-4)
                    XCTAssertEqual(state.radii.y, drawn.drop.w, accuracy: 1e-4)
                    checked += 1
                }
            }
            XCTAssertGreaterThan(checked, 10)
        }
    }

    /// Without the perspective, the target changes only the position of a filament: what is drawn of an event
    /// before the release is that of the scene without a plan, moved to its anchor.
    func testVariantDOnlyMovesTheFilament() throws {
        let f = try fixture()
        let (planned, _) = try f.plan(d)
        let layer = f.layer(planned)
        let plain = f.layer(f.scene)
        let drawing = try drawing(layer)
        let speed = Double(layer.configuration.speed)
        for time in stride(from: 0.3, to: 40.0, by: 0.7) {
            let moved = WSSSlimePrototype.fixedFrames(
                at: time, configuration: layer.configuration, drawing: drawing)
            let original = WSSSlimePrototype.fixedFrames(
                at: time, configuration: plain.configuration, drawing: drawing)
            guard moved.sourceEvent == original.sourceEvent else { continue }
            let number = moved.sourceEvent
            var base = moved.source
            // The age of the event within its own timing is the same: compare when the
            // interval was kept, which is the case for the test scene.
            if let age = intervalAge(time, layer.configuration, event: number),
                age < WSSSlimePrototype.release / speed
            {
                base.origin = original.source.origin
                base.padVisibility = original.source.padVisibility
                XCTAssertEqual(base, original.source, "time \(time)")
            }
        }
    }

    private func intervalAge(_ time: Double, _ configuration: WSSSlimeConfiguration, event: UInt64)
        -> Double?
    {
        WSSSlimePrototype.intervalEvents(at: time, configuration: configuration)
            .first { $0.index == event }?.age
    }

    // MARK: Target selection

    /// Material of the strip on lines one pixel apart, reachable and keeping the edge distance,
    /// with the lean of the nominal size: the model of the uniform distribution over the area.
    private func model(
        _ plan: WSSSlimeTargetPlan, _ configuration: WSSSlimeConfiguration, columns: Int,
        bands: Int
    ) -> [Double] {
        let diameter = configuration.dropSize
        let beside = plan.shift(diameter)
        let half =
            (abs(simd_dot(plan.normal, plan.regionX)) * configuration.regionWidth
                + abs(simd_dot(plan.normal, plan.regionY)) * configuration.regionHeight) / 2
        let margin = WSSSlimeTargetPlan.edgeFraction * diameter * 0.5
        var area = [Double](repeating: 0, count: columns * bands)
        var offset = -half + beside + 0.5
        while offset < half + beside {
            if let chord = plan.chord(across: offset - beside) {
                let reference = plan.center + plan.normal * offset + plan.fall * chord.entry
                var way = plan.begin(diameter)
                while way < chord.exit - chord.entry + plan.reach {
                    let p = reference + plan.fall * way
                    if -plan.signedDistance(at: p) >= margin {
                        let depth = min(0.999, max(0, (plan.high - p.y) / (plan.high - plan.low)))
                        let column = min(
                            columns - 1,
                            Int((offset - beside + half) / (2 * half) * Float(columns)))
                        area[column * bands + Int(depth * Float(bands))] += 1
                    }
                    way += 1
                }
            }
            offset += 1
        }
        return area
    }

    private func histogram(
        _ plan: WSSSlimeTargetPlan, _ configuration: WSSSlimeConfiguration, count: Int,
        columns: Int, bands: Int
    ) throws -> (observed: [Double], missing: Int) {
        let half =
            (abs(simd_dot(plan.normal, plan.regionX)) * configuration.regionWidth
                + abs(simd_dot(plan.normal, plan.regionY)) * configuration.regionHeight) / 2
        var observed = [Double](repeating: 0, count: columns * bands)
        var missing = 0
        let beside = plan.shift(configuration.dropSize)
        for event in 0..<count {
            guard let target = plan.target(event: UInt64(event), configuration: configuration)
            else {
                missing += 1
                continue
            }
            let diameter = configuration.sized(event: UInt64(event)).dropSize
            let p = point(plan, target, diameter: diameter)
            let across = simd_dot(p - plan.center, plan.normal) - beside
            let column = min(
                columns - 1, max(0, Int((across + half) / (2 * half) * Float(columns))))
            observed[column * bands + min(bands - 1, Int(target.depth * Float(bands)))] += 1
        }
        return (observed, missing)
    }

    func testHangingTargetsAreUniformOverTheAreaAndValid() throws {
        let f = try fixture()
        for settings in [d, e] {
            let (planned, _) = try f.plan(settings)
            let configuration = f.layer(planned).configuration
            let plan = try XCTUnwrap(configuration.puddleTarget)
            let columns = 10
            let bands = 8
            let (observed, missing) = try histogram(
                plan, configuration, count: 6000, columns: columns, bands: bands)
            XCTAssertEqual(missing, 0)
            let area = model(plan, configuration, columns: columns, bands: bands)
            let total = area.reduce(0, +)
            let scale = observed.reduce(0, +) / total
            var value = 0.0
            var degrees = -1
            for (o, m) in zip(observed, area) where m * scale >= 5 {
                value += (o - m * scale) * (o - m * scale) / (m * scale)
                degrees += 1
            }
            print("T2c \(settings) hanging: chi-square", value, "dof", degrees)
            XCTAssertLessThan(value, Double(degrees) + 4 * (2 * Double(degrees)).squareRoot())
            // Valid points: in the material, off the edge by the actual size, none in an opening.
            for event in 0..<4000 {
                let target = try XCTUnwrap(
                    plan.target(event: UInt64(event), configuration: configuration))
                let diameter = configuration.sized(event: UInt64(event)).dropSize
                let p = point(plan, target, diameter: diameter)
                XCTAssertLessThan(plan.signedDistance(at: p), 0)
                XCTAssertGreaterThanOrEqual(
                    -plan.signedDistance(at: p),
                    WSSSlimeTargetPlan.edgeFraction
                        * configuration.baseSized(event: UInt64(event)).dropSize * 0.5 * 0.98
                        - (settings == .perspective ? 0 : 0.001)
                        - (diameter < configuration.baseSized(event: UInt64(event)).dropSize
                            ? 0.001 : 0),
                    "event \(event)")
                XCTAssertGreaterThanOrEqual(target.way, plan.begin(diameter) - 0.01)
                XCTAssertLessThanOrEqual(target.way, plan.reach + 0.01)
            }
        }
    }

    func testRepeatableInAnyOrder() throws {
        let f = try fixture()
        for settings in [d, e] {
            let (planned, _) = try f.plan(settings)
            let (again, _) = try f.plan(settings)
            let configuration = f.layer(planned).configuration
            let plan = try XCTUnwrap(configuration.puddleTarget)
            let other = try XCTUnwrap(f.layer(again).configuration.puddleTarget)
            let forward = (0..<2000).map {
                plan.target(event: UInt64($0), configuration: configuration)
            }
            var backwards: [WSSSlimeTargetPlan.Target?] = []
            for event in (0..<2000).reversed() {
                backwards.append(
                    other.target(event: UInt64(event), configuration: f.layer(again).configuration))
            }
            XCTAssertEqual(forward, backwards.reversed())
            // The drops of a window do not depend on how the window was asked for.
            let sources = try f.interaction(planned).sources
            let whole = sources.drops(from: 0, to: 60).map(\.event)
            var pieces: [UInt64] = []
            for start in stride(from: 0.0, to: 60.0, by: 7.5) {
                pieces += sources.drops(from: start, to: start + 7.5).filter {
                    $0.release >= start && $0.release < start + 7.5
                }.map(\.event)
            }
            XCTAssertEqual(Set(whole.filter { _ in true }).isSuperset(of: Set(pieces)), true)
        }
    }

    /// A point source falls on one line; the planned point lies on it as well.
    func testPointSourceAndRotatedGeometry() throws {
        let f = try fixture()
        let cases: [(String, (inout WSSScene) -> Void)] = [
            ("point", { scene in f.edit(&scene) { $0.configuration.spawnRegion = .point } }),
            (
                "rotated",
                { scene in
                    f.edit(&scene) {
                        $0.transform.rotation = 0.35
                        $0.configuration.direction = 160
                    }
                }
            ),
            (
                "other fall direction",
                { scene in
                    f.edit(&scene) { $0.configuration.direction = 200 }
                }
            ),
        ]
        for settings in [d, e] {
            for (name, change) in cases {
                let (planned, reports) = try f.plan(settings, change)
                guard let report = reports.first else {
                    XCTFail("\(name): no plan")
                    continue
                }
                let layer = f.layer(planned)
                let plan = try XCTUnwrap(layer.configuration.puddleTarget)
                XCTAssertEqual(plan.lateral, name != "point", name)
                var valid = 0
                for event in 0..<2500 {
                    guard
                        let target = plan.target(
                            event: UInt64(event), configuration: layer.configuration)
                    else { continue }
                    valid += 1
                    let diameter = layer.configuration.sized(event: UInt64(event)).dropSize
                    let p = point(plan, target, diameter: diameter)
                    XCTAssertLessThan(plan.signedDistance(at: p), 0, "\(name) \(event)")
                    XCTAssertLessThanOrEqual(target.way, plan.reach + 0.01)
                }
                XCTAssertGreaterThan(valid, 2400, name)
                let interaction = try f.interaction(planned)
                var hits = 0
                for drop in interaction.sources.drops(from: 0, to: 120) where drop.release > 0 {
                    XCTAssertNotNil(interaction.hit(drop), "\(name) event \(drop.event)")
                    hits += 1
                }
                XCTAssertGreaterThan(hits, 20, name)
                XCTAssertEqual(report.unreachableShare, 0, accuracy: 0.05, name)
            }
        }
    }

    // MARK: Perspective of the filament

    /// The width of the filament stays as it is, whatever the perspective does to the drop.
    func testWidthStaysUnchanged() throws {
        let f = try fixture()
        for mode in [d, e] {
            let (planned, _) = try f.plan(mode)
            let plain = f.layer(planned).configuration
            var smaller = 0
            for event in UInt64(0)..<200 {
                let sized = plain.sized(event: event)
                XCTAssertEqual(sized.width, plain.width)
                if sized.dropSize < plain.baseSized(event: event).dropSize * 0.9 { smaller += 1 }
            }
            // The perspective changes the drops only.
            if mode == .perspective {
                XCTAssertGreaterThan(smaller, 20)
            } else {
                XCTAssertEqual(smaller, 0)
            }
        }
    }

    // MARK: Budget

    /// Simultaneously falling drops of all sources over a long time.
    private func peak(_ scene: WSSScene, until: Double = 90) throws -> (scene: Int, source: Int) {
        let sources = try WSSSlimeDropSources(scene: scene)
        var scenePeak = 0
        var sourcePeak = 0
        for time in stride(from: 0.0, to: until, by: 0.05) {
            let falling = sources.drops(from: time, to: time).filter {
                $0.release <= time && $0.end > time
            }
            scenePeak = max(scenePeak, falling.count)
            var counts: [Int: Int] = [:]
            for drop in falling { counts[drop.source, default: 0] += 1 }
            sourcePeak = max(sourcePeak, counts.values.max() ?? 0)
        }
        return (scenePeak, sourcePeak)
    }

    func testBudgetKeepsTheFullAreaAndTheLimits() throws {
        // Roomy: the stored interval stays.
        let f = try fixture()
        for settings in [d, e] {
            let (scene, reports) = try f.plan(settings)
            let report = try XCTUnwrap(reports.first)
            XCTAssertEqual(report.effectiveInterval, report.storedInterval)
            XCTAssertEqual(report.unreachableShare, 0, accuracy: 0.001)
            XCTAssertEqual(report.effectiveDistance, report.neededDistance, accuracy: 0.01)
            let peak = try peak(scene)
            XCTAssertLessThanOrEqual(peak.source, WSSSlimeLayer.maxFallingPerSource)
        }
        // Many sources: the later ones are slowed, the area stays reachable. An interval
        // at which the stored distance takes one falling drop per source and the needed one two.
        var interval: Float = 2.4
        let probe = try fixture(budget: true, interval: interval, variation: 0)
        let needed = try XCTUnwrap(probe.plan(e).reports.first).neededDistance
        func perSource(_ distance: Float, _ interval: Float) throws -> Int {
            var layer = probe.layer(probe.scene)
            layer.configuration.distance = distance
            layer.configuration.dropInterval = interval
            return try layer.fallingCapacity(transform: layer.nativeTransform())
        }
        let storedDistance = probe.layer(probe.scene).configuration.distance
        while try perSource(storedDistance, interval) != 1 || perSource(needed, interval) != 2 {
            interval += 0.02
            XCTAssertLessThan(interval, 12)
            if interval >= 12 { return }
        }
        let tight = try fixture(budget: true, interval: interval, variation: 0)
        for copies in [40, 60] {
            var scene = tight.scene
            let original = tight.layer(scene)
            for index in 0..<(copies - 1) {
                var copy = original
                copy.configuration.variationSeed = UInt32(100 + index)
                copy.transform.center = [Float(300 + 20 * index), copy.transform.center[1]]
                scene.layers.append(.slime(copy))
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
            XCTAssertEqual(reports.count, copies)
            // Identical sources get the same interval, whatever their order.
            XCTAssertEqual(Set(reports.map(\.effectiveInterval)).count, 1)
            let total = try capacity(planned)
            print(
                "T2c hanging scene budget \(copies) sources: stored \(stored), planned \(total) of 64, longest interval \(reports.map(\.effectiveInterval).max() ?? 0)"
            )
            XCTAssertLessThanOrEqual(total, WSSSlimeLayer.maxFallingPerScene)
            for r in reports { XCTAssertEqual(r.unreachableShare, 0, accuracy: 0.001) }
            XCTAssertGreaterThan(reports.map(\.effectiveInterval).max() ?? 0, interval)
            let seen = try peak(planned, until: 60)
            print("  peak falling drops: scene \(seen.scene), per source \(seen.source)")
            XCTAssertLessThanOrEqual(seen.scene, WSSSlimeLayer.maxFallingPerScene)
            XCTAssertLessThanOrEqual(seen.source, WSSSlimeLayer.maxFallingPerSource)
            for case .slime(let layer) in scene.layers {
                XCTAssertEqual(layer.configuration.dropInterval, interval)
            }
        }
    }

    /// Hanging filaments and direct drops of one scene plan side by side.
    func testMixedScene() throws {
        let f = try fixture()
        var scene = f.scene
        var direct = f.layer(scene)
        direct.configuration.mode = .directDrop
        direct.configuration.dropInterval = 0.6
        scene.layers.append(.slime(direct))
        let (planned, reports) = try WSSSlimeTargetFixtures.plan(
            scene: scene, surfaces: f.surfaces, e)
        XCTAssertEqual(reports.map(\.hanging), [true, false])
        XCTAssertNotNil(f.layer(planned, scene.layers.count - 1).configuration.puddleTarget)
    }
}
