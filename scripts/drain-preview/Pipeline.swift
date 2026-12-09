// G2a prototype (mask-based slime drain), not part of the product.
//
// The staged preparation with its reuse rules, bounded caches and the "latest request wins"
// service. Concepts to be tried here only; nothing of this is wired into Wupsy.
import Foundation

/// What a request depends on, split by stage. Equal keys mean identical results.
struct BaseKey: Hashable {
    let scene: Int
}

/// The raw solution (opening and distance or potential) does not depend on the smoothing.
struct SolveKey: Hashable {
    let base: BaseKey
    let kind: FieldKind
    let drain: Bool
}

struct FlowKey: Hashable {
    let base: BaseKey
    let kind: FieldKind
    let drain: Bool
    let smoothing: Float
}

struct FieldRequest {
    var scene: TestScene
    var kind: FieldKind
    var drain: Bool
    var smoothing: Float
    /// nil: the G2 shape (lowering stays in the shader).
    var sink: Float?
    var layout: FlowLayout
    var aid: Bool

    var baseKey: BaseKey { BaseKey(scene: scene.id) }
    var solveKey: SolveKey { SolveKey(base: baseKey, kind: kind, drain: drain) }
    var flowKey: FlowKey {
        FlowKey(base: baseKey, kind: kind, drain: drain, smoothing: smoothing)
    }
}

/// Which stages a finished request computed and which it took from the caches.
struct FieldStats {
    var baseReused = false
    /// The raw solve (opening, distance or potential) came from the cache.
    var solveReused = false
    var flowReused = false
    var baseMilliseconds = 0.0
    var flowMilliseconds = 0.0
    var bakeMilliseconds = 0.0
    var flowTimings: [(String, Double)] = []
    var totalMilliseconds: Double { baseMilliseconds + flowMilliseconds + bakeMilliseconds }
}

struct FieldResult {
    var baked: BakedField
    var base: SlimeBase
    var flow: FlowData
    var stats: FieldStats
}

/// Bounded caches of the stages: at most one base and two flow results, least recently used
/// out first. The masks of the synthetic scenes are cheap to rebuild and cached by the model.
final class FieldPipeline {
    static let baseLimit = 1
    static let flowLimit = 2
    static let solveLimit = 2
    private var bases: [(BaseKey, SlimeBase)] = []
    private var flows: [(FlowKey, FlowData)] = []
    private var solves: [(SolveKey, FlowPrelude)] = []
    private let lock = NSLock()
    var maskProvider: (TestScene) -> (Bitmap, Bitmap?) = { ($0.slimeMask(), $0.drainMask()) }

    /// Bytes held by the cached CPU fields (base: 2 float arrays, flow: the arrays of its
    /// stage, a potential only for Poisson).
    var cachedBytes: Int {
        lock.lock()
        defer { lock.unlock() }
        let baseBytes = bases.reduce(0) { $0 + $1.1.slimeSigned.count * 8 }
        let flowBytes = flows.reduce(0) {
            $0 + $1.1.phase.count * (4 + 4 + 1 + 4 + 8 + 4) + $1.1.potential.count * 4
        }
        let solveBytes = solves.reduce(0) { $0 + $1.1.raw.count * 4 }
        return baseBytes + flowBytes + solveBytes
    }

    var cachedEntries: (base: Int, flow: Int, solve: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (bases.count, flows.count, solves.count)
    }

    func clear() {
        lock.lock()
        bases.removeAll()
        flows.removeAll()
        solves.removeAll()
        lock.unlock()
    }

    private func cachedBase(_ key: BaseKey) -> SlimeBase? {
        lock.lock()
        defer { lock.unlock() }
        guard let i = bases.firstIndex(where: { $0.0 == key }) else { return nil }
        let entry = bases.remove(at: i)
        bases.append(entry)
        return entry.1
    }

    private func store(_ key: BaseKey, _ value: SlimeBase) {
        lock.lock()
        bases.append((key, value))
        while bases.count > Self.baseLimit { bases.removeFirst() }
        lock.unlock()
    }

    private func cachedSolve(_ key: SolveKey) -> FlowPrelude? {
        lock.lock()
        defer { lock.unlock() }
        guard let i = solves.firstIndex(where: { $0.0 == key }) else { return nil }
        let entry = solves.remove(at: i)
        solves.append(entry)
        return entry.1
    }

    private func store(_ key: SolveKey, _ value: FlowPrelude) {
        lock.lock()
        solves.append((key, value))
        while solves.count > Self.solveLimit { solves.removeFirst() }
        lock.unlock()
    }

    private func cachedFlow(_ key: FlowKey) -> FlowData? {
        lock.lock()
        defer { lock.unlock() }
        guard let i = flows.firstIndex(where: { $0.0 == key }) else { return nil }
        let entry = flows.remove(at: i)
        flows.append(entry)
        return entry.1
    }

    private func store(_ key: FlowKey, _ value: FlowData) {
        lock.lock()
        flows.append((key, value))
        while flows.count > Self.flowLimit { flows.removeFirst() }
        lock.unlock()
    }

    /// Runs the stages the request needs; nil when `cancelled` turned true in between (what
    /// was finished stays cached).
    func run(_ request: FieldRequest, cancelled: () -> Bool = { false }) -> FieldResult? {
        var stats = FieldStats()
        var parameters = FieldParameters()
        parameters.drain = request.drain
        parameters.smoothing = request.smoothing
        let base: SlimeBase
        if let hit = cachedBase(request.baseKey) {
            base = hit
            stats.baseReused = true
        } else {
            let masks = maskProvider(request.scene)
            guard
                let made = SlimeBase(
                    slime: masks.0, local: request.scene.size, parameters: parameters,
                    cancelled: cancelled)
            else { return nil }
            base = made
            stats.baseMilliseconds = made.timings.reduce(0) { $0 + $1.1 }
            store(request.baseKey, made)
        }
        if cancelled() { return nil }
        let flow: FlowData
        if let hit = cachedFlow(request.flowKey) {
            flow = hit
            stats.flowReused = true
        } else {
            let solve = cachedSolve(request.solveKey)
            stats.solveReused = solve != nil
            let masks = maskProvider(request.scene)
            guard
                let made = FlowData(
                    base: base, drain: masks.1, kind: request.kind, parameters: parameters,
                    reuse: solve, cancelled: cancelled)
            else { return nil }
            flow = made
            stats.flowMilliseconds = made.timings.reduce(0) { $0 + $1.1 }
            stats.flowTimings = made.timings
            if solve == nil { store(request.solveKey, made.prelude) }
            store(request.flowKey, made)
        }
        if cancelled() { return nil }
        let t0 = DrainField.now()
        let baked = Bake.make(
            base: base, flow: flow, sink: request.sink, layout: request.layout, aid: request.aid)
        stats.bakeMilliseconds = DrainField.now() - t0
        return FieldResult(baked: baked, base: base, flow: flow, stats: stats)
    }
}

/// "Latest request wins": one worker, one waiting slot. Requests that are replaced before
/// they start are dropped (coalesced); a running request is cancelled when the newest one
/// needs different flow data, and left to finish when it only differs in the bake.
final class FieldService {
    let pipeline: FieldPipeline
    private let queue = DispatchQueue(label: "drain.field", qos: .userInitiated)
    private let lock = NSLock()
    private var waiting: (FieldRequest, (FieldResult?) -> Void)?
    private var newest: FieldRequest?
    private var running = false
    private(set) var submitted = 0
    private(set) var started = 0
    private(set) var dropped = 0
    private(set) var cancelledRuns = 0
    private(set) var finished = 0

    init(pipeline: FieldPipeline = FieldPipeline()) { self.pipeline = pipeline }

    func counters() -> (submitted: Int, started: Int, dropped: Int, cancelled: Int, finished: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (submitted, started, dropped, cancelledRuns, finished)
    }

    func submit(_ request: FieldRequest, completion: @escaping (FieldResult?) -> Void) {
        lock.lock()
        submitted += 1
        if let replaced = waiting {
            dropped += 1
            replaced.1(nil)
        }
        waiting = (request, completion)
        newest = request
        let start = !running
        if start { running = true }
        lock.unlock()
        if start { queue.async { self.work() } }
    }

    private func work() {
        while true {
            lock.lock()
            guard let job = waiting else {
                running = false
                lock.unlock()
                return
            }
            waiting = nil
            started += 1
            lock.unlock()
            let mine = job.0
            let result = pipeline.run(mine) { [self] in
                lock.lock()
                defer { lock.unlock() }
                guard let latest = newest else { return false }
                return latest.flowKey != mine.flowKey
            }
            lock.lock()
            if result == nil { cancelledRuns += 1 } else { finished += 1 }
            lock.unlock()
            job.1(result)
        }
    }
}
