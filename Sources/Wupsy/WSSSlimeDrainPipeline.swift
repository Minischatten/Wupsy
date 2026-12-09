import CryptoKit
import Foundation

/// Bounded reuse of the drain stages between preparations of a puddle: the slime surface
/// (shared by every drain change), and the opening with its flow field (shared by every
/// change of lowering or motion). Identical simultaneous requests are computed once, and
/// everything is dropped when it has not been used for a while.
final class WSSSlimeDrainCache: @unchecked Sendable {
    static let shared = WSSSlimeDrainCache()

    /// Everything the slime surface depends on besides the drain.
    struct BaseKey: Hashable {
        let surface: WSSSlimePuddleSurfaceKey
        let digest: Data
    }
    struct FlowKey: Hashable {
        let base: BaseKey
        let drain: Data
        let field: WSSSlimeDrainField
    }

    static let baseLimit = 1
    static let flowLimit = 2
    /// Entries are dropped after this long without use.
    static let idleSeconds = 30.0

    private let condition = NSCondition()
    private var bases: [(BaseKey, WSSSlimePuddleField)] = []
    private var flows: [(FlowKey, WSSSlimeDrainFlow)] = []
    private var running = Set<FlowKey>()
    private var runningBases = Set<BaseKey>()
    private var generation = 0
    private(set) var baseComputations = 0
    private(set) var flowComputations = 0

    var entries: (bases: Int, flows: Int) {
        condition.lock()
        defer { condition.unlock() }
        return (bases.count, flows.count)
    }

    /// Bytes of the held CPU arrays.
    var bytes: Int {
        condition.lock()
        defer { condition.unlock() }
        return bases.reduce(0) { $0 + $1.1.distance.count * 16 }
            + flows.reduce(0) { $0 + $1.1.bytes }
    }

    var computations: (bases: Int, flows: Int) {
        condition.lock()
        defer { condition.unlock() }
        return (baseComputations, flowComputations)
    }

    func purge() {
        condition.lock()
        bases.removeAll()
        flows.removeAll()
        condition.unlock()
    }

    private func touched() {
        generation += 1
        let mine = generation
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.idleSeconds) {
            [weak self] in
            guard let self else { return }
            self.condition.lock()
            if self.generation == mine, self.running.isEmpty, self.runningBases.isEmpty {
                self.bases.removeAll()
                self.flows.removeAll()
            }
            self.condition.unlock()
        }
    }

    /// The slime surface of a key; computed once even when asked for concurrently.
    func base(
        _ key: BaseKey, make: () throws -> WSSSlimePuddleField
    ) throws -> WSSSlimePuddleField {
        condition.lock()
        while true {
            if let i = bases.firstIndex(where: { $0.0 == key }) {
                let entry = bases.remove(at: i)
                bases.append(entry)
                touched()
                condition.unlock()
                return entry.1
            }
            if runningBases.contains(key) {
                condition.wait()
                continue
            }
            runningBases.insert(key)
            break
        }
        condition.unlock()
        let made: WSSSlimePuddleField
        do { made = try make() } catch {
            condition.lock()
            runningBases.remove(key)
            condition.broadcast()
            condition.unlock()
            throw error
        }
        condition.lock()
        baseComputations += 1
        bases.append((key, made))
        while bases.count > Self.baseLimit { bases.removeFirst() }
        runningBases.remove(key)
        touched()
        condition.broadcast()
        condition.unlock()
        return made
    }

    /// The flow field of a key, or nil when `make` was cancelled.
    func flow(
        _ key: FlowKey, make: () -> WSSSlimeDrainFlow?
    ) -> WSSSlimeDrainFlow? {
        condition.lock()
        while true {
            if let i = flows.firstIndex(where: { $0.0 == key }) {
                let entry = flows.remove(at: i)
                flows.append(entry)
                touched()
                condition.unlock()
                return entry.1
            }
            if running.contains(key) {
                condition.wait()
                // The other request may have been cancelled: compute it here then.
                continue
            }
            running.insert(key)
            break
        }
        condition.unlock()
        let made = make()
        condition.lock()
        running.remove(key)
        if let made {
            flowComputations += 1
            flows.append((key, made))
            while flows.count > Self.flowLimit { flows.removeFirst() }
        }
        touched()
        condition.broadcast()
        condition.unlock()
        return made
    }
}

extension WSSSlimeDrainFlow {
    var bytes: Int {
        let count = phase.count
        return count * (4 + 4 + 1 + 4 + 8 + 4) + potential.count * 4 + prelude.raw.count * 4
            + prelude.reachable.count
    }
}

extension WSSSlimePuddlePrepared {
    /// Where a surface with a drain gets its field: the slime surface and the flow field from
    /// the stage caches, the lowering and the flow texture baked from them. Nil `drained`
    /// results mean a mask without effect: the plain surface stands.
    static func drainedField(
        _ key: WSSSlimePuddleSurfaceKey, slime: WSSMaskBitmap?, slimeDigest: Data,
        drain: WSSMaskBitmap, drainDigest: Data
    ) throws -> (field: WSSSlimePuddleField, baked: WSSSlimeDrainBaked)? {
        guard let setting = key.drain else { return nil }
        var plain = key
        plain.drain = nil
        let baseKey = WSSSlimeDrainCache.BaseKey(surface: plain, digest: slimeDigest)
        let cache = WSSSlimeDrainCache.shared
        let base = try cache.base(baseKey) {
            let mask =
                try slime
                ?? WSSSlimePuddleOutline.mask(
                    size: key.size, seed: key.seed, irregularity: key.irregularity)
            return try WSSSlimePuddleField(
                mask: mask, size: key.size,
                parameters: .init(
                    rim: key.rimWidth, doming: key.doming, undulation: key.undulation,
                    seed: key.seed))
        }
        try Task.checkCancellation()
        let parameters = WSSSlimeDrainParameters()
        let source = WSSSlimeDrainBase(base, local: key.size)
        guard
            let flow = cache.flow(
                .init(base: baseKey, drain: drainDigest, field: setting.field),
                make: {
                    WSSSlimeDrainFlow(
                        base: source, drain: drain, kind: setting.field,
                        parameters: parameters, cancelled: { Task.isCancelled })
                })
        else { throw CancellationError() }
        guard flow.hasDrain else { return (base, .plain(source)) }
        let layout: WSSSlimeDrainLayout =
            setting.moving ? .forField(setting.field) : .none
        let baked = WSSSlimeDrainBake.make(
            base: source, flow: flow, sink: setting.lowering, layout: layout)
        return (
            WSSSlimePuddleField(base, drained: baked.main, distance: flow.finalSigned), baked
        )
    }
}

extension WSSSlimeDrainBaked {
    /// A drain without effect: no flow data, no change.
    static func plain(_ base: WSSSlimeDrainBase) -> WSSSlimeDrainBaked {
        WSSSlimeDrainBaked(
            width: base.width, height: base.height, size: base.size, main: [],
            layout: .none, flowDual: nil, flowSingle: nil, phaseRange: 1, potentialRange: 1,
            speedReference: 1, hasDrain: false, baked: false)
    }
}
