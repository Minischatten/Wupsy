import Metal
import XCTest
import simd

@testable import Wupsy

/// The reactive puddle prototype of phase 5.1 B.
@MainActor final class WSSSlimePuddleImpactTests: XCTestCase {
    private typealias Impact = WSSSlimePuddleImpact
    private typealias Shape = WSSSlimePuddleShape

    private func field(_ shape: Shape, scale: SIMD2<Float> = SIMD2(repeating: 1)) throws
        -> WSSSlimePuddleField
    {
        var parameters = WSSSlimePuddleField.Parameters()
        parameters.undulation = 0
        return try WSSSlimePuddleField(
            mask: try shape.mask(), size: shape.size * scale, parameters: parameters)
    }

    /// Vertical sources over local points of the unscaled shape.
    private func impact(
        _ shape: Shape, scale: SIMD2<Float> = SIMD2(repeating: 1), rotation: Float = 0,
        point: Impact.ImpactPoint = .inside, direction: SIMD2<Float> = SIMD2(0, 1),
        _ aims: [(target: SIMD2<Float>, diameter: Float, period: Double)],
        height: Float = 300, reserve: Float = 80
    ) throws -> Impact {
        let field = try field(shape, scale: scale)
        let placement = Impact.Placement(
            center: SIMD2(480, 500), size: shape.size * scale, rotation: rotation)
        return Impact(
            field: field, labels: Impact.labels(field), placement: placement,
            sources: aims.map {
                Impact.Source(
                    origin: placement.scene($0.target * scale) - direction * height,
                    direction: direction, diameter: $0.diameter, distance: height + reserve,
                    period: $0.period)
            }, point: point)
    }

    private func inside(_ impact: Impact, _ field: WSSSlimePuddleField, _ hit: Impact.Hit) -> Bool {
        field.signedDistance(at: hit.local) < 0
    }

    // MARK: Geometry

    func testHitsLieOnMaterialWithinTheFallDistance() throws {
        let field = try field(.ellipse)
        for point in Impact.ImpactPoint.allCases {
            let impact = try impact(.ellipse, point: point, [([240, 120], 28, 3)])
            for event in 0..<20 {
                let hit = try XCTUnwrap(impact.hit(source: 0, event: event))
                XCTAssertLessThan(field.signedDistance(at: hit.local), 0)
                XCTAssertLessThanOrEqual(hit.travel, impact.sources[0].distance)
                XCTAssertEqual(hit.local.x, 240, accuracy: 0.5)
                if point == .edge {
                    XCTAssertLessThan(hit.local.y, 40)
                } else {
                    XCTAssertEqual(hit.local.y, 120, accuracy: 35)
                }
            }
        }
        // The contour lies 16 px below the rectangle; the rectangle does not count.
        let entry = try XCTUnwrap(try impact(.ellipse, [([240, 120], 28, 3)]).targets[0]).entry
        XCTAssertEqual(entry, 300 - 120 + 16, accuracy: 1.5)
        // Rectangle corners hold no material.
        XCTAssertNil(try impact(.ellipse, [([12, 120], 28, 3)]).targets[0])
        // The fall distance is not extended.
        XCTAssertNil(try impact(.ellipse, [([240, 120], 28, 3)], reserve: -130).targets[0])
        let short = try impact(.ellipse, [([240, 120], 28, 3)], reserve: -80)
        XCTAssertLessThanOrEqual(try XCTUnwrap(short.hit(source: 0, event: 0)).travel, 220)
    }

    func testHolesGapsAndNarrowParts() throws {
        // Starting in the large hole and ending there.
        XCTAssertNil(
            try impact(.holes, [([128, 142], 20, 3)], height: 44, reserve: 0).targets[0])
        // Through the large hole from above, the ring is hit first, never the hole.
        let ring = try impact(.holes, [([128, 118], 24, 3)])
        let hit = try XCTUnwrap(ring.hit(source: 0, event: 0))
        XCTAssertLessThan(hit.local.y, 82)
        // Starting in the hole, the material behind it is hit.
        let behind = try impact(.holes, [([128, 190], 24, 3)], height: 80, reserve: 0)
        XCTAssertGreaterThan(try XCTUnwrap(behind.hit(source: 0, event: 0)).local.y, 154)
        // A gap between separate areas.
        XCTAssertNil(try impact(.islands, [([214, 150], 20, 3)]).targets[0])
        // A thin connection catches a small drop, a large one passes.
        XCTAssertNotNil(try impact(.narrow, [([396, 106], 18, 3)]).targets[0])
        XCTAssertNil(try impact(.narrow, [([396, 106], 44, 3)]).targets[0])
    }

    func testSlantedFallAndTransformedPuddles() throws {
        let direction = SIMD2<Float>(sin(0.6), cos(0.6))
        for (scale, rotation) in [
            (SIMD2<Float>(1, 1), Float(0)), (SIMD2(1.5, 0.7), 0.45), (SIMD2(1.5, 0.35), -0.3),
        ] {
            let field = try field(.irregular, scale: scale)
            let impact = try impact(
                .irregular, scale: scale, rotation: rotation, direction: direction,
                [([120, 120], 26, 3)])
            let hit = try XCTUnwrap(impact.hit(source: 0, event: 0), "\(scale)")
            XCTAssertLessThan(field.signedDistance(at: hit.local), 0)
            // The hit lies on the slanted path.
            let offset = impact.placement.scene(hit.local) - impact.sources[0].origin
            XCTAssertEqual(offset.x * direction.y - offset.y * direction.x, 0, accuracy: 0.05)
        }
    }

    // MARK: Time

    func testDropIsContinuousThroughContact() throws {
        let impact = try impact(.ellipse, [([240, 120], 30, 3)])
        let contact = try XCTUnwrap(impact.impactTime(source: 0))
        var previous: Impact.Drop?
        var time = contact - 0.2
        while time < contact + Impact.sinking - 0.01 {
            let drop = try XCTUnwrap(impact.frame(at: time).drops.first, "\(time)")
            if let previous {
                // No jump in place or size from one millisecond to the next.
                XCTAssertLessThan(simd_distance(drop.center, previous.center), 0.8, "\(time)")
                XCTAssertLessThan(simd_distance(drop.radii, previous.radii), 0.8, "\(time)")
                XCTAssertEqual(drop.visibility, previous.visibility, accuracy: 0.06)
            }
            if time < contact + Impact.sinking * 0.7 {
                XCTAssertEqual(drop.visibility, 1, accuracy: 0.001, "no early fade")
            }
            previous = drop
            time += 0.001
        }
        XCTAssertTrue(impact.frame(at: contact + Impact.sinking + 0.001).drops.isEmpty)
        XCTAssertTrue(impact.frame(at: contact - 0.001).waves.isEmpty)
        XCTAssertEqual(impact.frame(at: contact + 0.001).waves.count, 1)
    }

    func testMissKeepsTheExistingFallAndFade() throws {
        let impact = try impact(.islands, [([214, 150], 20, 3)])
        var visibilities: [Float] = []
        var last: Float = 0
        for step in 0..<300 {
            let frame = impact.frame(at: Double(step) * 0.01)
            XCTAssertTrue(frame.waves.isEmpty)
            guard let drop = frame.drops.first else { continue }
            visibilities.append(drop.visibility)
            XCTAssertEqual(drop.sinking, 0)
            last = drop.center.y - impact.sources[0].origin.y
        }
        XCTAssertLessThan(try XCTUnwrap(visibilities.last), 0.1)
        XCTAssertLessThanOrEqual(last, impact.sources[0].distance + 0.5)
    }

    func testStrengthIsBounded() {
        let small = Impact.strength(diameter: 14, speed: 300)
        let large = Impact.strength(diameter: 40, speed: 500)
        XCTAssertLessThan(small, large)
        XCTAssertEqual(Impact.strength(diameter: 1, speed: 1), 0.35)
        XCTAssertEqual(Impact.strength(diameter: 500, speed: 5000), 1.5)
    }

    func testBudgets() throws {
        // Twelve fast sources, far more than any budget.
        let impact = try impact(
            .large, (0..<12).map { (SIMD2<Float>(150 + Float($0) * 36, 185), 20, 0.1) })
        var most = (waves: 0, sinking: 0, over: 0)
        var previous: [Double: Float] = [:]
        var time = 2.0
        while time < 6 {
            let frame = impact.frame(at: time)
            most.waves = max(most.waves, frame.waves.count)
            most.sinking = max(most.sinking, frame.sinking)
            most.over = max(most.over, frame.overBudget)
            var starts: [Int] = []
            var current: [Double: Float] = [:]
            for wave in frame.waves {
                starts.append(Int((wave.start / Impact.raster).rounded(.down)))
                current[wave.start] = wave.fade
            }
            XCTAssertEqual(Set(starts).count, starts.count, "one wave per raster")
            XCTAssertLessThanOrEqual(frame.waves.filter { $0.fade == 1 }.count, 9)
            // A wave never vanishes while still clearly visible.
            for (start, fade) in previous where current[start] == nil {
                XCTAssertTrue(
                    fade < 0.1 || time - start >= Impact.waveLifetime - 0.02, "\(fade) \(time)")
            }
            previous = current
            time += 0.01
        }
        XCTAssertGreaterThanOrEqual(most.waves, Impact.regularWaves)
        XCTAssertLessThanOrEqual(most.waves, Impact.maximumWaves)
        XCTAssertGreaterThan(most.sinking, 6)
        XCTAssertLessThanOrEqual(most.sinking, Impact.maximumSinking)
        XCTAssertGreaterThan(most.over, 0)
    }

    func testSameTimeGivesTheSameFrameInAnyOrder() throws {
        let aims: [(SIMD2<Float>, Float, Double)] = [
            ([150, 185], 20, 0.14), ([300, 180], 30, 0.19), ([420, 190], 24, 0.17),
        ]
        let impact = try impact(.large, aims.map { ($0.0, $0.1, $0.2) })
        let contact = try XCTUnwrap(impact.impactTime(source: 0, event: 3))
        let times = [contact - 1.0 / 60, contact, contact + 1.0 / 60, 3.2, 5.7, 1000.25]
        let forward = times.map { impact.frame(at: $0) }
        let backward = times.reversed().map { impact.frame(at: $0) }
        XCTAssertEqual(forward, Array(backward.reversed()))
        let other = try self.impact(.large, aims.map { ($0.0, $0.1, $0.2) })
        XCTAssertEqual(forward, times.map { other.frame(at: $0) })
        XCTAssertFalse(forward[4].waves.isEmpty)
    }

    func testAreaLabelsKeepSeparateAreasApart() throws {
        let field = try field(.islands)
        let labels = Impact.labels(field)
        let first = labels[field.index(at: [92, 112])]
        let second = labels[field.index(at: [268, 78])]
        XCTAssertNotEqual(first, 0)
        XCTAssertNotEqual(second, 0)
        XCTAssertNotEqual(first, second)
        // Just beyond the contour the label of the area still applies.
        XCTAssertEqual(labels[field.index(at: [26, 112])], first)
    }

    // MARK: Metal

    private struct Image: Equatable {
        let bytes: [UInt8]
        func pixel(_ p: SIMD2<Float>) -> SIMD4<Int> {
            let i = (Int(p.y) * 960 + Int(p.x)) * 4
            return SIMD4(Int(bytes[i + 2]), Int(bytes[i + 1]), Int(bytes[i]), Int(bytes[i + 3]))
        }
        var maximumAlpha: UInt8 { stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }.max()! }
        /// Largest color difference within a square.
        func difference(_ other: Image, around p: SIMD2<Float>, radius: Int) -> Int {
            var largest = 0
            for y in -radius...radius {
                for x in -radius...radius {
                    let q = p + SIMD2(Float(x), Float(y))
                    let d = pixel(q) &- other.pixel(q)
                    largest = max(largest, abs(d.x), abs(d.y), abs(d.z), abs(d.w))
                }
            }
            return largest
        }
    }

    private func image(_ preview: WSSSlimePuddleDropPreview, at time: Double) throws -> Image {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: 960, height: 720, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        let texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        let command = try XCTUnwrap(queue.makeCommandBuffer())
        let encoder = try XCTUnwrap(command.makeRenderCommandEncoder(descriptor: pass))
        try preview.encode(at: time, encoder: encoder)
        encoder.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        XCTAssertNil(command.error)
        var bytes = [UInt8](repeating: 0, count: 960 * 720 * 4)
        texture.getBytes(
            &bytes, bytesPerRow: 960 * 4, from: MTLRegionMake2D(0, 0, 960, 720), mipmapLevel: 0)
        return Image(bytes: bytes)
    }

    private func preview(scenario: Int = 0, _ keys: String...) throws -> WSSSlimePuddleDropPreview {
        let preview = try WSSSlimePuddleDropPreview(
            device: try XCTUnwrap(MTLCreateSystemDefaultDevice()))
        for _ in 0..<scenario { XCTAssertTrue(try preview.handle("", keyCode: 125).handled) }
        for key in keys { XCTAssertTrue(try preview.handle(key, keyCode: 0).handled, key) }
        return preview
    }

    func testMetalReactionAppearsAndReturnsToRest() throws {
        let preview = try preview()
        let contact = try preview.moment(2)
        // The first event's growth has not begun at zero, so this is the resting puddle.
        let rest = try image(preview, at: 0)
        // The impact point of the single drop lies near the middle of its puddle.
        let center = SIMD2<Float>(480, 500)
        let reacting = try image(preview, at: contact + 0.45)
        XCTAssertGreaterThan(reacting.difference(rest, around: center, radius: 50), 8)
        // After the wave, before the next drop reaches the puddle's rectangle.
        let after = try image(preview, at: contact + Impact.waveLifetime + 0.01)
        XCTAssertLessThanOrEqual(after.difference(rest, around: center, radius: 50), 1)
        // The same time again gives the same pixels, whatever came in between.
        XCTAssertEqual(try image(preview, at: contact + 0.45), reacting)
        XCTAssertEqual(preview.preparations, 1)
    }

    func testMetalNeverAddsOpacityWhereDropAndPuddleMeet() throws {
        // Translucent puddle and drop of the same material, low layer opacity.
        let preview = try preview("o", "o")
        let contact = try preview.moment(2)
        let rest = try image(preview, at: 0).maximumAlpha
        for offset in [-0.2, -0.05, 0, 0.05, 0.12, 0.2, 0.28] {
            let image = try image(preview, at: contact + offset)
            XCTAssertLessThanOrEqual(image.maximumAlpha, 103, "\(offset)")
            XCTAssertLessThanOrEqual(Int(image.maximumAlpha), Int(rest) + 8, "\(offset)")
        }
    }

    func testMetalHandoverHasNoStep() throws {
        let preview = try preview("c", "c")
        _ = try preview.handle("n", keyCode: 0)
        let contact = try preview.moment(2) - 0.001
        let center = SIMD2<Float>(480, 500)
        for boundary in [contact, contact + Impact.sinking] {
            let before = try image(preview, at: boundary - 0.0002)
            let after = try image(preview, at: boundary + 0.0002)
            XCTAssertLessThan(after.difference(before, around: center, radius: 40), 24)
        }
    }

    func testMetalDrawsEverySituationWithItsVariants() throws {
        XCTAssertEqual(WSSSlimePuddleDropPreview.scenarios.count, 13)
        for scenario in WSSSlimePuddleDropPreview.scenarios.indices {
            let preview = try preview(scenario: scenario)
            let image = try image(preview, at: try preview.moment(3))
            XCTAssertGreaterThan(image.maximumAlpha, 100, "\(scenario)")
        }
        let preview = try preview()
        let time = try preview.moment(4)
        let soft = try image(preview, at: time)
        _ = try preview.handle("v", keyCode: 0)
        XCTAssertNotEqual(try image(preview, at: time), soft)
    }

    // MARK: Wave perspective and drops over budget (5.1 B.1)

    /// Size and direction of the pixels that differ from the resting puddle.
    private func reach(_ image: Image, _ rest: Image) -> (
        long: Double, short: Double, angle: Double
    ) {
        var points: [SIMD2<Double>] = []
        // Only the surroundings of the impact; later drops are still far above.
        for y in 420..<580 {
            for x in 380..<580 {
                let p = SIMD2<Float>(Float(x), Float(y))
                if image.difference(rest, around: p, radius: 0) > 3 {
                    points.append(SIMD2(Double(x), Double(y)))
                }
            }
        }
        XCTAssertGreaterThan(points.count, 100)
        let count = Double(points.count)
        let mean = points.reduce(SIMD2<Double>.zero, +) / count
        var xx = 0.0
        var yy = 0.0
        var xy = 0.0
        for point in points {
            let d = point - mean
            xx += d.x * d.x / count
            yy += d.y * d.y / count
            xy += d.x * d.y / count
        }
        let half = ((xx - yy) * (xx - yy) / 4 + xy * xy).squareRoot()
        return (
            ((xx + yy) / 2 + half).squareRoot(), ((xx + yy) / 2 - half).squareRoot(),
            atan2(2 * xy, xx - yy) / 2
        )
    }

    private static let round = 11
    private static let burst = 12

    func testMetalWavePerspectiveFlattensEveryReactionAndFollowsRotation() throws {
        XCTAssertEqual(WSSSlimePuddleDropPreview.scenarios[Self.round].title, "round puddle")
        for variant in 0..<3 {
            let preview = try preview(scenario: Self.round)
            for _ in 0..<variant { _ = try preview.handle("v", keyCode: 0) }
            let time = try preview.moment(4)
            let rest = try image(preview, at: 0)
            let circular = reach(try image(preview, at: time), rest)
            let frame = preview.last
            // 40 percent.
            for _ in 0..<2 { _ = try preview.handle("q", keyCode: 0) }
            XCTAssertEqual(preview.perspective, 40)
            // The resting shape and material, the hits and the motion stay.
            XCTAssertEqual(try image(preview, at: 0), rest, "\(variant)")
            let flat = reach(try image(preview, at: time), rest)
            XCTAssertEqual(preview.last, frame)
            // The directed light makes even circles show a little uneven.
            XCTAssertGreaterThan(circular.short / circular.long, 0.65, "\(variant)")
            XCTAssertLessThan(
                flat.short / flat.long, 0.7 * circular.short / circular.long, "\(variant)")
            print(
                "WUPSY_PUDDLE_PERSPECTIVE variant=\(variant) circle=\(circular) flat=\(flat)")
            XCTAssertEqual(flat.angle, 0, accuracy: 0.12, "\(variant)")
            // The ellipse turns with the puddle.
            _ = try preview.handle("t", keyCode: 0)
            let turned = try preview.moment(4)
            let turnedRest = try image(preview, at: 0)
            XCTAssertEqual(
                reach(try image(preview, at: turned), turnedRest).angle, 0.35, accuracy: 0.15,
                "\(variant)")
        }
    }

    func testDropsOverBudgetAreAbsorbedFadedOrFallThrough() throws {
        let aims: [(SIMD2<Float>, Float, Double)] = (0..<8).map {
            (SIMD2(150 + 64 * Float($0), 185), 26, 2.6)
        }
        var impact = try impact(.large, aims.map { ($0.0, $0.1, $0.2) })
        // Without a shift all eight arrive together.
        impact = Impact(
            field: try field(.large), labels: Impact.labels(try field(.large)),
            placement: impact.placement,
            sources: impact.sources.map {
                var source = $0
                source.jitter = 0
                return source
            })
        let contact = try XCTUnwrap(impact.impactTime(source: 0))
        let later = contact + 0.1
        var frames: [Impact.Overflow: Impact.Frame] = [:]
        for mode in Impact.Overflow.allCases {
            impact.overflow = mode
            frames[mode] = impact.frame(at: later)
        }
        let absorb = try XCTUnwrap(frames[.absorb])
        let fade = try XCTUnwrap(frames[.fade])
        let through = try XCTUnwrap(frames[.through])
        // The budgets and the reactions do not depend on the mode.
        for frame in [absorb, fade, through] {
            XCTAssertEqual(frame.waves, absorb.waves)
            XCTAssertEqual(frame.sinking, absorb.sinking)
            XCTAssertGreaterThan(frame.overBudget, 0)
        }
        XCTAssertEqual(absorb.drops.filter(\.merges).count, absorb.sinking)
        XCTAssertEqual(
            absorb.drops.filter { $0.sinking > 0 && !$0.merges }.count, absorb.overBudget)
        XCTAssertEqual(fade.drops.filter { $0.sinking == 0 }.count, fade.drops.count - fade.sinking)
        // Absorbed drops are gone shortly after; falling through they stay.
        let gone = contact + Impact.absorption + 0.08
        impact.overflow = .absorb
        XCTAssertEqual(impact.frame(at: gone).overBudget, 0)
        impact.overflow = .through
        XCTAssertGreaterThan(impact.frame(at: gone).overBudget, 0)
    }

    func testAbsorbedDropsMoveWithoutJumpAndVanishSoftly() throws {
        let impact = try impact(
            .large, (0..<8).map { (SIMD2<Float>(150 + 64 * Float($0), 185), 26, 2.6) })
        var seen = 0
        for index in impact.sources.indices {
            let origin = impact.sources[index].origin
            let contact = try XCTUnwrap(impact.impactTime(source: index))
            func drop(_ time: Double) -> Impact.Drop? {
                impact.frame(at: time).drops.first {
                    abs($0.center.x - origin.x) < 1 && $0.center.y > origin.y + 100
                }
            }
            // Only the ones over budget.
            guard let at = drop(contact + 0.01), !at.merges else { continue }
            seen += 1
            var previous = try XCTUnwrap(drop(contact - 0.02))
            XCTAssertEqual(previous.visibility, 1, "no fade above the puddle")
            var time = contact - 0.019
            while time < contact + Impact.absorption - 0.002 {
                let next = try XCTUnwrap(drop(time), "\(time)")
                XCTAssertLessThan(simd_distance(next.center, previous.center), 0.8)
                XCTAssertLessThan(simd_distance(next.radii, previous.radii), 1.5)
                XCTAssertEqual(next.visibility, previous.visibility, accuracy: 0.06)
                previous = next
                time += 0.001
            }
            XCTAssertLessThan(previous.visibility, 0.05)
            XCTAssertNil(drop(contact + Impact.absorption + 0.002))
        }
        XCTAssertGreaterThan(seen, 0)
        // Backwards across the contact gives the same frames.
        let contact = try XCTUnwrap(impact.impactTime(source: 7))
        let times = (-3...12).map { contact + Double($0) / 60 }
        let forward = times.map { impact.frame(at: $0) }
        XCTAssertEqual(forward, times.reversed().map { impact.frame(at: $0) }.reversed())
    }

    func testOnlyRelevantDropsReachTheShaderWithinTheBounds() throws {
        let preview = try preview(scenario: 9)
        for step in 0..<12 {
            _ = try image(preview, at: 3 + Double(step) * 0.37)
            let frame = preview.last
            XCTAssertLessThanOrEqual(frame.drops.count, WSSSlimePuddleImpactRenderer.maximumDrops)
            XCTAssertLessThanOrEqual(frame.waves.count, Impact.maximumWaves)
            XCTAssertLessThanOrEqual(frame.sinking, Impact.maximumSinking)
            XCTAssertLessThan(preview.evaluated, frame.drops.count * 3 / 4)
        }
        let placement = Impact.Placement(center: [480, 500], size: [200, 100], rotation: 0.5)
        func drop(_ local: SIMD2<Float>) -> Impact.Drop {
            Impact.Drop(
                center: placement.scene(local), direction: [0, 1], radii: [10, 14], visibility: 1)
        }
        let all = [drop([100, 50]), drop([100, -200]), drop([2, 50]), drop([-20, 50])]
        let lists = WSSSlimePuddleImpactRenderer.lists(all, size: [200, 100], placement: placement)
        XCTAssertEqual(lists.puddle, [all[0], all[2], all[3]])
        XCTAssertEqual(lists.outside, [all[1], all[2], all[3]])
    }

    func testMetalAbsorptionKeepsTranslucentCoverage() throws {
        for mode in 0..<2 {
            let preview = try preview(scenario: Self.burst, "o", "o")
            for _ in 0..<mode { _ = try preview.handle("u", keyCode: 0) }
            let contact = try preview.moment(2)
            for offset in [-0.05, 0, 0.04, 0.08, 0.12, 0.2] {
                let image = try image(preview, at: contact + offset)
                XCTAssertLessThanOrEqual(image.maximumAlpha, 103, "\(mode) \(offset)")
            }
        }
    }
}
