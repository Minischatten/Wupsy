import Foundation

/// Deterministic event times for varied Slime timing, independent of rendering.
///
/// Event k (k ≥ 0) starts at `(k − offset) · period + shift(k)`, with a shift in
/// `[-amplitude, amplitude)`. Neighbouring events are therefore
/// `period ± 2 · amplitude` apart and never drift from the regular grid.
///
/// The sample of event k is a persisted contract (see docs/effects/SLIME.md):
/// output k of SplitMix64 whose state starts at `seed << 32 | stream`.
/// Changing it would change the patterns of saved wallpapers.
struct WSSSlimeSchedule {
    /// Each per-event attribute draws from its own stream of the shared seed.
    enum Stream: UInt32 {
        case time = 0x534C_544D  // SLTM
        case size = 0x534C_535A  // SLSZ
        case positionX = 0x534C_5058  // SLPX
        case positionY = 0x534C_5059  // SLPY
        /// Seeds of the further independent formations of a layer.
        case formation = 0x534C_464D  // SLFM
        /// Offset of the target depth sequence of the target planning.
        case target = 0x534C_5447  // SLTG
    }

    struct Event: Equatable {
        let index: UInt64
        /// Scene seconds since the event started.
        let age: Double
    }

    let period: Double
    /// Fraction of one period that the whole grid is advanced by.
    let offset: Double
    /// At most a quarter of the period for fixed intervals, below half in any case.
    let amplitude: Double
    let seed: UInt32

    // Indices stay exact in Double up to here, far beyond any real scene runtime.
    private static let lastIndex = 9_007_199_254_740_992.0

    /// A computed grid index as a usable number, also for absurd scene times.
    static func bounded(index value: Double) -> Double {
        value.isFinite ? min(max(0, value.rounded()), lastIndex) : lastIndex
    }

    static func sample(seed: UInt32, stream: Stream, index: UInt64) -> Double {
        let state = UInt64(seed) << 32 | UInt64(stream.rawValue)
        return WSSStormRandom.unit(state &+ index &* 0x9E37_79B9_7F4A_7C15)
    }

    /// Smallest nominal interval, rounded up to milliseconds, whose shortest
    /// actual gap under this variation still reaches `shortestGap`.
    static func minimumInterval(shortestGap: Double, variation: Double) -> Float {
        let lower = WSSSlimeConfiguration.intervalRange.lowerBound
        var bound = shortestGap
        var tolerance = 0.0
        if variation > 0 {
            bound = max(bound, Double(lower)) / (1 - variation)
            // Keeps exact millisecond results such as 4 s / 0.8 from rounding up.
            tolerance = 1e-9
        }
        let rounded = ceil((bound - tolerance) * 1000) / 1000
        let seconds = Float(rounded)
        return max(
            lower, Double(seconds) < bound - tolerance ? Float(rounded + 0.001) : seconds)
    }

    func shift(_ index: UInt64) -> Double {
        amplitude * (2 * Self.sample(seed: seed, stream: .time, index: index) - 1)
    }

    /// Events started at a finite, nonnegative scene time, newest first. The
    /// sequence is lazy: reaching the newest event inspects at most three
    /// indices, each further event one, independently of the scene time.
    func events(at time: Double) -> some Sequence<Event> {
        let remainder = time.truncatingRemainder(dividingBy: period)
        var cell = min(((time - remainder) / period).rounded(), Self.lastIndex)
        var local = remainder + offset * period
        if local >= period {
            local -= period
            cell += 1
        }
        let grid = Int64(cell)
        return stride(from: grid + 1, through: 0, by: -1).lazy.map { index in
            Event(
                index: UInt64(index),
                age: local + Double(grid - index) * period - shift(UInt64(index)))
        }.drop { $0.age < 0 }
    }
}
