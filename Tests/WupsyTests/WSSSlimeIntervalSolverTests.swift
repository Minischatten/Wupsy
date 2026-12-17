import XCTest

@testable import Wupsy

/// The pure solver that proposes a longer Slime emission interval for a refused edit.
/// Synthetic documents only.
final class WSSSlimeIntervalSolverTests: XCTestCase {
    // MARK: Fixtures

    private struct SplitMix: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private func document(_ layers: [WSSSlimeLayer]) throws -> WSSSceneDocumentV1 {
        let json = #"""
            {"format":"wss-scene","version":1,"title":"Solver","canvas":{"width":1080,"height":2400},
             "background":[0,0,0],"layers":[]}
            """#
        var model = try JSONDecoder().decode(WSSSceneDocumentV1.self, from: Data(json.utf8))
        model.layers = layers.map { .init(content: .slime($0)) }
        return model
    }

    private func layer(
        _ mode: WSSSlimeConfiguration.Mode = .hangingThread, speed: Float = 1,
        interval: Float = 7, variation: Float = 0, distance: Float = 258, sizeY: Float = 64,
        formations: Int = 1, fixed: Bool = true
    ) -> WSSSlimeLayer {
        var c = WSSSlimeConfiguration()
        c.mode = mode
        c.timing = fixed ? .fixedInterval : .automaticCycle
        c.speed = speed
        c.dropInterval = interval
        c.intervalVariation = variation
        c.distance = distance
        if formations > 1 {
            c.spawnRegion = .rectangle
            c.formations = formations
        }
        return .init(transform: .init(center: [540, 1100], size: [64, sizeY]), configuration: c)
    }

    private func flowLayer(speed: Float = 60, interval: Float = 4) throws -> WSSSlimeLayer {
        var value = layer(.surfaceFlow, interval: interval)
        value.configuration.flowSpeed = speed
        let canvas = try JSONDecoder().decode(
            WSSSceneDocumentV1.Canvas.self, from: Data(#"{"width":1080,"height":2400}"#.utf8))
        value.prepareSurfaceFlow(canvas: canvas)
        return value
    }

    private func slime(_ model: WSSSceneDocumentV1, _ index: Int = 0) -> WSSSlimeLayer {
        guard case .slime(let value) = model.layers[index].content else {
            preconditionFailure("not a Slime layer")
        }
        return value
    }

    private func edited(
        _ model: WSSSceneDocumentV1, _ index: Int = 0, _ change: (inout WSSSlimeLayer) -> Void
    ) -> WSSSceneDocumentV1 {
        var copy = model
        var value = slime(model, index)
        change(&value)
        copy.layers[index].content = .slime(value)
        return copy
    }

    private func isValid(_ model: WSSSceneDocumentV1) -> Bool {
        (try? model.explainingLimits { try model.scene() }) != nil
    }

    private func solve(
        _ base: WSSSceneDocumentV1, _ candidate: WSSSceneDocumentV1, _ index: Int = 0
    )
        -> WSSDependentProposal?
    {
        WSSSlimeIntervalSolver.proposal(baseline: base, candidate: candidate, layer: index)
    }

    /// The proposal is valid as a whole, changes nothing but the interval of its layer,
    /// and no shorter whole millisecond is valid.
    private func assertSound(
        _ proposal: WSSDependentProposal, candidate: WSSSceneDocumentV1, _ index: Int = 0,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertTrue(isValid(proposal.model), file: file, line: line)
        XCTAssertEqual(proposal.adjustments.count, 1, file: file, line: line)
        guard let change = proposal.adjustments.first else { return }
        XCTAssertEqual(change.layerIndex, index, file: file, line: line)
        XCTAssertEqual(change.parameter, .slimeEmissionInterval, file: file, line: line)
        XCTAssertEqual(
            change.old, slime(candidate, index).configuration.dropInterval, file: file, line: line)
        XCTAssertGreaterThan(change.new, change.old, file: file, line: line)
        XCTAssertLessThanOrEqual(
            change.new, WSSSlimeConfiguration.intervalRange.upperBound, file: file, line: line)
        // Nothing else differs from the requested candidate.
        let expected = edited(candidate, index) { $0.configuration.dropInterval = change.new }
        XCTAssertEqual(proposal.model, expected, file: file, line: line)
        // Minimal on the millisecond grid of the existing rule.
        let shorter = Float(Double((Double(change.new) * 1000).rounded() - 1) / 1000)
        XCTAssertFalse(
            isValid(edited(candidate, index) { $0.configuration.dropInterval = shorter }),
            "\(shorter) s must be refused", file: file, line: line)
    }

    // MARK: Logic tests 1 to 7

    func testSpeedReductionGetsTheMinimumFromTheExistingFormula() throws {
        let base = try document([layer()])
        XCTAssertTrue(isValid(base))
        let candidate = edited(base) { $0.configuration.speed = 0.5 }
        XCTAssertFalse(isValid(candidate))
        let proposal = try XCTUnwrap(solve(base, candidate))
        assertSound(proposal, candidate: candidate)
        let wanted = slime(candidate)
        let minimum = wanted.fixedTiming(transform: try wanted.nativeTransform()).minimumInterval
        XCTAssertEqual(proposal.adjustments[0].new, minimum)
        XCTAssertEqual(slime(proposal.model).configuration.speed, 0.5)
    }

    func testEveryRefusedSingleEditIsRepairedByTheMinimalInterval() throws {
        var rng = SplitMix(state: 0x7A8B_2026)
        var refused = 0
        var valid = 0
        for _ in 0..<1500 {
            let mode: WSSSlimeConfiguration.Mode =
                Bool.random(using: &rng) ? .hangingThread : .directDrop
            var start = layer(
                mode, speed: Float.random(in: 0.2...3, using: &rng), interval: 1,
                variation: Float.random(in: 0...0.5, using: &rng),
                distance: Float.random(in: 24...3000, using: &rng),
                sizeY: Float.random(in: 4...128, using: &rng),
                formations: Int.random(in: 1...4, using: &rng))
            let transform = try start.nativeTransform()
            start.configuration.dropInterval =
                start.fixedTiming(transform: transform).minimumInterval
            let base = try document([start])
            guard isValid(base) else { continue }
            let baseCopy = base
            let candidate = edited(base) {
                switch Int.random(in: 0..<6, using: &rng) {
                case 0: $0.configuration.speed = Float.random(in: 0.05...3, using: &rng)
                case 1: $0.configuration.distance = Float.random(in: 24...9000, using: &rng)
                case 2: $0.configuration.intervalVariation = Float.random(in: 0...0.5, using: &rng)
                case 3: $0.transform.size[1] = Float.random(in: 4...128, using: &rng)
                case 4:
                    $0.configuration.mode =
                        $0.configuration.mode == .hangingThread ? .directDrop : .hangingThread
                default:
                    $0.configuration.spawnRegion = .rectangle
                    $0.configuration.formations = Int.random(in: 1...4, using: &rng)
                }
            }
            let candidateCopy = candidate
            let proposal = solve(base, candidate)
            XCTAssertEqual(base, baseCopy)
            XCTAssertEqual(candidate, candidateCopy)
            if isValid(candidate) {
                valid += 1
                XCTAssertNil(proposal, "A valid edit needs no proposal")
                continue
            }
            refused += 1
            let found = try XCTUnwrap(proposal)
            assertSound(found, candidate: candidate)
        }
        XCTAssertGreaterThan(refused, 200)
        XCTAssertGreaterThan(valid, 200)
    }

    func testOnlyTheEmissionIntervalIsAdjusted() throws {
        let base = try document([layer(.directDrop, interval: 0.9, formations: 1)])
        let candidate = edited(base) {
            $0.configuration.spawnRegion = .rectangle
            $0.configuration.formations = 4
            $0.configuration.distance = 1500
        }
        let proposal = try XCTUnwrap(solve(base, candidate))
        assertSound(proposal, candidate: candidate)
        var restored = slime(proposal.model)
        restored.configuration.dropInterval = slime(candidate).configuration.dropInterval
        XCTAssertEqual(restored, slime(candidate))
    }

    func testBoundaryValues() throws {
        // Variation 50 % doubles the minimum.
        let base = try document([layer()])
        let wide = edited(base) { $0.configuration.intervalVariation = 0.5 }
        let doubled = try XCTUnwrap(solve(base, wide))
        assertSound(doubled, candidate: wide)
        XCTAssertEqual(doubled.adjustments[0].new, 9.441, accuracy: 0.0005)
        // Speed zero has no timing limit: nothing to propose.
        let still = edited(base) { $0.configuration.speed = 0 }
        XCTAssertTrue(isValid(still))
        XCTAssertNil(solve(base, still))
        // The minimum would exceed 3600 s.
        let slow = edited(base) { $0.configuration.speed = 0.0013 }
        XCTAssertFalse(isValid(slow))
        XCTAssertNil(solve(base, slow))
        // The lower end of the speed range that still has a solution.
        let tiny = edited(base) { $0.configuration.speed = 0.0014 }
        let near = try XCTUnwrap(solve(base, tiny))
        assertSound(near, candidate: tiny)
        XCTAssertLessThanOrEqual(near.adjustments[0].new, 3600)
        // Three drip sources use the integer share of eight.
        let direct = try document([layer(.directDrop, interval: 0.9, distance: 1500)])
        let three = edited(direct) {
            $0.configuration.spawnRegion = .rectangle
            $0.configuration.formations = 3
        }
        if !isValid(three) { assertSound(try XCTUnwrap(solve(direct, three)), candidate: three) }
    }

    func testIntervalItselfAutomaticTimingAndForeignChangesGetNoProposal() throws {
        let base = try document([layer(), layer(interval: 20)])
        // The interval is the requested value.
        let shortened = edited(base) { $0.configuration.dropInterval = 2 }
        XCTAssertFalse(isValid(shortened))
        XCTAssertNil(solve(base, shortened))
        // Automatic cycle: the interval does not matter.
        let automatic = try document([layer(fixed: false)])
        let slower = edited(automatic) { $0.configuration.speed = 0.5 }
        XCTAssertNil(solve(automatic, slower))
        // Another layer would have to change.
        let foreign = edited(edited(base) { $0.configuration.speed = 0.5 }, 1) {
            $0.configuration.opacity = 0.5
        }
        XCTAssertNil(solve(base, foreign))
        // Layer count differs, index out of range.
        let shorter = try document([layer()])
        XCTAssertNil(solve(base, shorter))
        XCTAssertNil(solve(base, base, 9))
    }

    func testIndependentValidationErrorsGetNoProposal() throws {
        let base = try document([layer()])
        // Out of range and a timing problem at once.
        let both = edited(base) {
            $0.configuration.speed = 0.5
            $0.configuration.sizeVariation = 0.9
        }
        XCTAssertFalse(isValid(both))
        XCTAssertNil(solve(base, both))
        let invalid = edited(base) { $0.configuration.speed = 99 }
        XCTAssertNil(solve(base, invalid))
        // Valid candidates need nothing.
        XCTAssertNil(solve(base, base))
    }

    /// A direct-drop layer that reserves exactly `count` falls at the shortest interval allowed
    /// for it, found through the existing capacity function.
    private func reserving(_ count: Int) throws -> WSSSlimeLayer {
        var value = layer(
            .directDrop, interval: 1, distance: WSSSlimeLayer.maximumDistance, sizeY: 4)
        let transform = try value.nativeTransform()
        var milliseconds = Int(value.fixedTiming(transform: transform).minimumInterval * 1000)
        while milliseconds < 3_600_000 {
            value.configuration.dropInterval = Float(Double(milliseconds) / 1000)
            if (try? value.fallingCapacity(transform: transform)) == count { return value }
            milliseconds += 1
        }
        throw XCTSkip("no interval reserves \(count) falls")
    }

    func testSceneBudgetConflicts() throws {
        let eight = try reserving(8)
        let six = try reserving(6)
        let four = try reserving(4)

        // Solvable, and the scene budget demands more than the layer's own minimum:
        // others reserve 60 (seven full layers and one with 4); the edited layer keeps 4.
        let tight = try document(Array(repeating: eight, count: 7) + [four, four])
        XCTAssertTrue(isValid(tight))
        let candidate = edited(tight, 8) { $0.configuration.intervalVariation = 0.5 }
        XCTAssertFalse(isValid(candidate))
        let proposal = try XCTUnwrap(solve(tight, candidate, 8))
        assertSound(proposal, candidate: candidate, 8)
        let wanted = slime(candidate, 8)
        let own = wanted.fixedTiming(transform: try wanted.nativeTransform()).minimumInterval
        XCTAssertGreaterThan(
            proposal.adjustments[0].new, own, "the budget needs more than the single minimum")
        let reserved = slime(proposal.model, 8)
        XCTAssertLessThanOrEqual(
            try reserved.fallingCapacity(transform: reserved.nativeTransform()), 4)

        // Not solvable by this layer alone: the others reserve 62; four drip sources need at
        // least four falls whatever the interval.
        let crowded = try document(
            Array(repeating: eight, count: 7) + [six, layer(.directDrop, interval: 7)])
        XCTAssertTrue(isValid(crowded))
        let fourSources = edited(crowded, 8) {
            $0.configuration.spawnRegion = .rectangle
            $0.configuration.formations = 4
        }
        XCTAssertFalse(isValid(fourSources))
        XCTAssertNil(solve(crowded, fourSources, 8))
        // With a free share the same edit is solvable.
        let roomy = try document(
            Array(repeating: eight, count: 7) + [layer(.directDrop, interval: 7)])
        let roomyCandidate = edited(roomy, 7) {
            $0.configuration.spawnRegion = .rectangle
            $0.configuration.formations = 4
        }
        XCTAssertTrue(isValid(roomyCandidate))
        XCTAssertNil(solve(roomy, roomyCandidate, 7), "valid needs no proposal")
    }

    func testSurfaceFlow() throws {
        let base = try document([try flowLayer()])
        XCTAssertTrue(isValid(base))
        let slower = edited(base) { $0.configuration.flowSpeed = 30 }
        XCTAssertFalse(isValid(slower))
        let proposal = try XCTUnwrap(solve(base, slower))
        assertSound(proposal, candidate: slower)
        XCTAssertEqual(proposal.adjustments[0].new, 4.317, accuracy: 0.002)
        // The path is too long for any interval up to 3600 s.
        let crawl = edited(base) { $0.configuration.flowSpeed = 0.01 }
        XCTAssertFalse(isValid(crawl))
        XCTAssertNil(solve(base, crawl))
        // Flow budget of the scene (32 segments): six layers use about 30, a seventh with a
        // long interval fits, until its speed and variation need more.
        let filler = Array(repeating: try flowLayer(), count: 6)
        let crowded = try document(filler + [try flowLayer(interval: 20)])
        XCTAssertTrue(isValid(crowded))
        let busy = edited(crowded, 6) {
            $0.configuration.flowSpeed = 30
            $0.configuration.intervalVariation = 0.5
        }
        XCTAssertFalse(isValid(busy))
        let grown = try XCTUnwrap(solve(crowded, busy, 6))
        assertSound(grown, candidate: busy, 6)
    }

    func testStoredIntervalOfATargetedSourceIsTheSubjectOfValidation() throws {
        var targeted = layer()
        targeted.configuration.targetPuddle = UUID()
        let base = try document([targeted])
        let candidate = edited(base) { $0.configuration.speed = 0.5 }
        let plain = try document([layer()])
        let plainCandidate = edited(plain) { $0.configuration.speed = 0.5 }
        guard !isValid(candidate) else { return XCTFail("the stored interval is validated") }
        let withTarget = try XCTUnwrap(solve(base, candidate))
        let without = try XCTUnwrap(solve(plain, plainCandidate))
        XCTAssertEqual(withTarget.adjustments[0].new, without.adjustments[0].new)
        XCTAssertEqual(
            slime(withTarget.model).configuration.targetPuddle, targeted.configuration.targetPuddle)
    }

    func testInputsStayUnchangedAfterSuccessAndFailure() throws {
        let base = try document([layer()])
        let ok = edited(base) { $0.configuration.speed = 0.5 }
        let hopeless = edited(base) { $0.configuration.speed = 0.0013 }
        let (baseCopy, okCopy, hopelessCopy) = (base, ok, hopeless)
        XCTAssertNotNil(solve(base, ok))
        XCTAssertNil(solve(base, hopeless))
        XCTAssertEqual(base, baseCopy)
        XCTAssertEqual(ok, okCopy)
        XCTAssertEqual(hopeless, hopelessCopy)
    }

    func testExistingRefusalsAreUnchanged() throws {
        let base = try document([layer()])
        let candidate = edited(base) { $0.configuration.speed = 0.5 }
        XCTAssertThrowsError(try candidate.scene()) {
            guard case WSSSlimeTimingError.minimum(let shown) = $0 else { return XCTFail("\($0)") }
            XCTAssertEqual(shown, 9.441, accuracy: 0.0005)
        }
        let slow = edited(base) { $0.configuration.speed = 0.0013 }
        XCTAssertThrowsError(try slow.scene()) {
            guard case WSSSlimeTimingError.minimum(let shown) = $0 else { return XCTFail("\($0)") }
            XCTAssertGreaterThan(shown, 3600)
        }
    }
}
