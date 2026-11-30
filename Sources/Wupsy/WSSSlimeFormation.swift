import Foundation

/// The independent formations of one rectangle source. Each is the layer's own
/// configuration with another seed and start offset, so timing, geometry and
/// drops have one implementation. Formation 0 is the layer exactly as without
/// them.
enum WSSSlimeFormation {
    static let range = 1...4
    /// Start offsets advance by the golden section: no two coincide, and adding
    /// a formation leaves the others where they are.
    static let offsetStep = 0.618_033_988_749_894_8

    /// Event indices stay at or below 2⁵³ + 1, so the formation has its own bits.
    private static let shift: UInt64 = 56

    /// The identity of an event among all formations of its layer. That of
    /// formation 0 is its index.
    static func event(_ formation: Int, _ index: UInt64) -> UInt64 {
        index | UInt64(formation) << shift
    }

    static func split(_ event: UInt64) -> (formation: Int, index: UInt64) {
        (Int(event >> shift), event & (1 << shift - 1))
    }
}

extension WSSSlimeConfiguration {
    /// How many formations run: only falling modes with a spawn rectangle have
    /// more than one, and a resting source shows the first.
    var activeFormations: Int {
        guard mode != .surfaceFlow, spawnsInRectangle, speed > 0 else { return 1 }
        return formations
    }

    /// The configuration one formation follows.
    func formation(_ number: Int) -> Self {
        guard number > 0 else { return self }
        var result = self
        let sample = WSSSlimeSchedule.sample(
            seed: variationSeed, stream: .formation, index: UInt64(number))
        result.variationSeed = UInt32(sample * 4_294_967_296)
        let offset = (Double(cycleOffset) + Double(number) * WSSSlimeFormation.offsetStep)
            .truncatingRemainder(dividingBy: 1)
        result.cycleOffset = min(Float(offset), Float(1).nextDown)
        return result
    }
}
