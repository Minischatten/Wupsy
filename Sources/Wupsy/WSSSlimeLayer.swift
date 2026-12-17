import Foundation
import simd

struct WSSSlimeLayer: Equatable {
    static let maximumLayers = 16
    static let maxFallingPerSource = 8
    static let maxFallingPerScene = 64
    /// Scale one of the attachment pad. The renderers measure the pad against it.
    static let referenceSize: Float = 32
    /// Pad size of a source newly added in the editor, large enough to grab on the
    /// Canvas. Never a fallback: every stored source carries its own transform.
    static let newSourceSize: Float = 64
    static let sizeRange: ClosedRange<Float> = 4...128
    // Longest diagonal under the WSS 8192-axis and 32 Mi-pixel limits.
    static let maximumDistance = ceil(hypot(Float(8192), Float(4096)))

    func distanceInspectorLimit(canvas: WSSSceneDocumentV1.Canvas) -> Float {
        let down = WSSSlimePrototype.fallAxis(direction: configuration.direction)
        let span = abs(down.x) * Float(canvas.width) + abs(down.y) * Float(canvas.height)
        return min(Self.maximumDistance, max(450, configuration.distance, ceil(span)))
    }

    var transform: WSSSceneDocumentV1.Transform
    var configuration = WSSSlimeConfiguration()
    var visible = true
    /// Surface flow: the movement rectangle and the open path inside it. Both are
    /// created on the first switch to that mode and kept in the other modes.
    var flowRegion: WSSSceneDocumentV1.Region? = nil
    var path: WSSMusicNotesPath? = nil
    /// Size along the path in surface flow, kept in the other modes.
    var perspective: WSSPathPerspective? = nil
    /// Sections of the surface flow path behind or in front of an image, with the
    /// Music Notes data, kept in the other modes.
    var depth: WSSMusicNotesDepth? = nil
    /// Set on the static editing Canvas only, never stored: a flow with an active
    /// perspective then rests in several example poses.
    var showsExamplePoses = false

    var flows: Bool { configuration.mode == .surfaceFlow }

    /// Creates the rectangle and a straight path where surface flow needs them.
    mutating func prepareSurfaceFlow(canvas: WSSSceneDocumentV1.Canvas) {
        if flowRegion == nil {
            flowRegion = .init(
                x: 0, y: 0, width: Float(canvas.width), height: Float(canvas.height))
        }
        if path == nil { path = .editorDefault }
    }

    /// Stored flow geometry is validated in every mode. Surface flow requires it.
    func validateFlowGeometry() throws {
        // Staff lines belong to Music Notes alone.
        guard depth?.includesStaff == nil else { throw WSSDocumentError.invalid("slime.depth") }
        do { try depth?.validate() } catch WSSSceneError.invalid(let detail) {
            throw WSSSceneError.invalid(pathErrorDetail(detail))
        }
        do { try perspective?.validate() } catch WSSSceneError.invalid(let detail) {
            throw WSSSceneError.invalid(pathErrorDetail(detail))
        }
        if flows, flowRegion == nil || path == nil {
            throw WSSDocumentError.invalid("slime surface flow path")
        }
        if let path, path.closed || !path.enabled {
            throw WSSDocumentError.invalid("slime.path")
        }
        do {
            if let flowRegion { try WSSMusicNotesLayer.validateRegion(flowRegion) }
            if let path, let flowRegion { _ = try path.prepare(in: flowRegion) }
        } catch WSSSceneError.invalid(let detail) {
            throw WSSSceneError.invalid(pathErrorDetail(detail))
        }
    }

    /// The segment at a scene time. The cycle offset advances it by that fraction
    /// of its own cycle.
    func flow(canvasHeight: Float) throws -> WSSSlimeFlow {
        guard let path, let flowRegion else {
            throw WSSDocumentError.invalid("slime surface flow path")
        }
        var course = try WSSSlimeFlow.Course(
            path: path, region: flowRegion, canvasHeight: canvasHeight)
        course.apply(perspective)
        return .init(course: course, parameters: .init(configuration))
    }

    /// The merge width of overlapping segments, at the largest size factor. Local
    /// shares of it travel with the pieces.
    var flowBlend: Float {
        let largest =
            perspective.map { $0.isNeutral ? 1 : max($0.factors.x, $0.factors.y) } ?? 1
        return 0.3 * configuration.flowWidth * largest
    }

    /// Widens the resting poses so that the static Canvas shows every depth
    /// change inside one of them. Poses that come close become one.
    private func posesAtDepthChanges(
        _ flow: WSSSlimeFlow, beside poses: [WSSSlimeFlow.Frame]
    ) -> [WSSSlimeFlow.Frame] {
        guard let depth, depth.enabled, !depth.changes.isEmpty else { return poses }
        let width = flow.parameters.width
        let length = flow.course.length
        let spans =
            poses.map { ($0.tail, $0.head) }
            + depth.changes.map { change in
                let at = flow.course.material(atAuthored: change.position / 100)
                return (max(0, at - 2 * width), min(length, at + 2 * width))
            }
        var merged: [(low: Float, high: Float)] = []
        for span in spans.sorted(by: { $0.0 < $1.0 }) {
            if let last = merged.last, span.0 < last.high + 1.5 * width {
                merged[merged.count - 1].high = max(last.high, span.1)
            } else {
                merged.append(span)
            }
        }
        return merged.map { span in
            var pose = flow
            pose.parameters.speed = 0
            pose.parameters.length = span.high - span.low
            pose.restingHead = span.high
            return pose.frame(at: 0)
        }
    }

    /// Resting segments at the start, middle and end of the path that show how the
    /// size develops. Shorter ones or fewer of them where a path is too short, so
    /// that they do not run into each other.
    private func examplePoses(_ flow: WSSSlimeFlow) -> [WSSSlimeFlow.Frame] {
        let length = flow.course.length
        let width = flow.parameters.width
        let gap = 1.5 * width
        // Typed steps: Swift 6.3.3 cannot infer this as one expression.
        let candidates: [Int] = [3, 2]
        let fitting: Int? = candidates.first { (candidate: Int) -> Bool in
            let gaps: Float = Float(candidate - 1) * gap
            let share: Float = (length - gaps) / Float(candidate)
            return share >= 2 * width
        }
        let count: Int = fitting ?? 1
        var pose = flow
        pose.parameters.speed = 0
        guard count > 1 else { return [pose.frame(at: 0)] }
        let segment = min(
            flow.parameters.length, (length - Float(count - 1) * gap) / Float(count))
        pose.parameters.length = segment
        return (0..<count).map { index in
            pose.restingHead = segment + (length - segment) * Float(index) / Float(count - 1)
            return pose.frame(at: 0)
        }
    }

    /// Every visible segment at a scene time, oldest first. The work does not
    /// grow with the scene time.
    func flowFrames(
        at time: Double, canvasHeight: Float, takes: [UInt64: WSSSlimePuddleTake] = [:]
    ) throws -> [WSSSlimeFlow.Frame] {
        let flow = try flow(canvasHeight: canvasHeight)
        let configuration = configuration
        // At speed zero one resting segment of nominal width.
        guard configuration.flowSpeed > 0 else {
            guard showsExamplePoses else { return [flow.frame(at: 0)] }
            return posesAtDepthChanges(
                flow, beside: flow.course.warp != nil ? examplePoses(flow) : [flow.frame(at: 0)])
        }
        let time = time.isFinite && time > 0 ? time : 0

        func segment(age: Double, index: UInt64) -> WSSSlimeFlow.Frame {
            taken(flowEvent(flow, index: index).frame(at: age), takes[index])
        }
        // Only the free drop changes: a puddle draws a taken one.
        func taken(_ frame: WSSSlimeFlow.Frame, _ take: WSSSlimePuddleTake?)
            -> WSSSlimeFlow.Frame
        {
            guard let take, let first = frame.freeDrop else { return frame }
            var result = frame
            switch take {
            case .approaching: result.visibility = 1
            case .taken: result.capsules.removeSubrange(first...)
            }
            return result
        }

        if configuration.timing == .fixedInterval {
            var frames: [WSSSlimeFlow.Frame] = []
            // Newest first, so that ages only increase.
            for event in flowSchedule(flow).events(at: time) {
                if event.age >= flow.lifetime { break }
                let frame = segment(age: event.age, index: event.index)
                if frame.visibility > 0 { frames.append(frame) }
                // Validation keeps the number below this bound.
                if frames.count == WSSSlimeFlow.maximumEvents { break }
            }
            return frames.reversed()
        }

        guard configuration.extraWait > 0 || configuration.variesSize else {
            // The unvaried automatic cycle.
            let shifted = time + Double(configuration.cycleOffset) * flow.cycle
            var frame = flow.frame(at: shifted)
            if !takes.isEmpty {
                let age = shifted.truncatingRemainder(dividingBy: flow.cycle)
                let index = UInt64(
                    WSSSlimeSchedule.bounded(index: (shifted - age) / flow.cycle))
                frame = taken(frame, takes[index])
            }
            return frame.visibility > 0 ? [frame] : []
        }
        guard let event = flowSchedule(flow).events(at: time).first(where: { _ in true }),
            event.age < flow.lifetime
        else { return [] }
        let frame = segment(age: event.age, index: event.index)
        return frame.visibility > 0 ? [frame] : []
    }

    /// The event times of a moving flow, shared by its segments and their drops.
    /// The unvaried automatic cycle is the same grid without shifts.
    func flowSchedule(_ flow: WSSSlimeFlow) -> WSSSlimeSchedule {
        let offset = Double(configuration.cycleOffset)
        if configuration.timing == .fixedInterval {
            let interval = Double(configuration.dropInterval)
            return WSSSlimeSchedule(
                period: interval, offset: offset,
                amplitude: configuration.variationFraction * interval / 2,
                seed: configuration.variationSeed)
        }
        // Cycles start `cycle … cycle + extraWait` seconds apart and never overlap.
        let wait = Double(configuration.extraWait)
        return WSSSlimeSchedule(
            period: flow.cycle + wait / 2, offset: offset, amplitude: wait / 4,
            seed: configuration.variationSeed)
    }

    /// One event keeps its width from formation to the end.
    func flowEvent(_ flow: WSSSlimeFlow, index: UInt64) -> WSSSlimeFlow {
        guard configuration.variesSize else { return flow }
        var event = flow
        let sample = WSSSlimeSchedule.sample(
            seed: configuration.variationSeed, stream: .size, index: index)
        let factor = 1 + configuration.sizeFraction * (2 * sample - 1)
        event.parameters.width = Float(Double(configuration.flowWidth) * factor)
        // The drop of an event varies by the same factor as its width.
        if let drip = event.parameters.drip {
            event.parameters.drip?.diameter = Float(Double(drip.diameter) * factor)
        }
        return event
    }

    /// Segments this layer reserves in the scene budget, none unless it flows.
    /// Rejects an interval whose segments would exceed the limit per layer.
    func flowCapacity() throws -> Int {
        guard flows else { return 0 }
        // A resting segment and the automatic cycle show one.
        guard configuration.flowSpeed > 0, configuration.timing == .fixedInterval else {
            return 1
        }
        let flow = try flow(canvasHeight: 0)
        let minimum = minimumFlowInterval(lifetime: flow.budgetWindow)
        guard configuration.dropInterval >= minimum else {
            throw WSSSlimeTimingError.flowMinimum(minimum)
        }
        return events(within: flow.active)
    }

    /// Drops a surface flow layer reserves in the shared falling budget.
    private func flowFallingCapacity() throws -> Int {
        guard configuration.flowEnd == .drip, configuration.flowSpeed > 0 else { return 0 }
        guard configuration.timing == .fixedInterval else { return 1 }
        // Rejects the same intervals as the flow budget.
        _ = try flowCapacity()
        return events(within: try flow(canvasHeight: 0).fallTime)
    }

    // The shortest actual gap decides; size variation does not change times.
    private func events(within seconds: Double) -> Int {
        let gap = Double(configuration.dropInterval) * (1 - configuration.variationFraction)
        return Int(ceil(seconds / gap - 1e-6))
    }

    func minimumFlowInterval(lifetime: Double) -> Float {
        WSSSlimeSchedule.minimumInterval(
            shortestGap: lifetime / Double(WSSSlimeFlow.maximumPerSource),
            variation: configuration.variationFraction)
    }

    /// What the canvas handles edit: the spawn rectangle, or else the attachment pad.
    /// Both share the anchor as center and the layer rotation.
    var editingTransform: WSSSceneDocumentV1.Transform {
        if flows, let flowRegion {
            return .init(
                center: [
                    flowRegion.x + flowRegion.width / 2, flowRegion.y + flowRegion.height / 2,
                ], size: [flowRegion.width, flowRegion.height])
        }
        guard configuration.spawnsInRectangle else { return transform }
        var region = WSSSceneDocumentV1.Transform(
            center: transform.center,
            size: [configuration.regionWidth, configuration.regionHeight])
        region.rotation = transform.rotation
        return region
    }

    /// Takes over a canvas edit of `editingTransform`. The spawn rectangle never
    /// changes the pad size, and an edit outside its limits is rejected.
    mutating func applyEditingTransform(_ edited: WSSSceneDocumentV1.Transform) throws {
        if flows {
            // The movement rectangle is axis-aligned. The pad stays as it is.
            let width = edited.size[0] * edited.scale[0]
            let height = edited.size[1] * edited.scale[1]
            let region = WSSSceneDocumentV1.Region(
                x: edited.center[0] - width / 2, y: edited.center[1] - height / 2,
                width: width, height: height)
            var candidate = self
            candidate.flowRegion = region
            try candidate.validateFlowGeometry()
            flowRegion = region
            return
        }
        guard configuration.spawnsInRectangle else {
            transform = edited
            return
        }
        let width = edited.size[0] * edited.scale[0]
        let height = edited.size[1] * edited.scale[1]
        let range = WSSSlimeConfiguration.regionRange
        guard range.contains(width), range.contains(height) else {
            throw WSSDocumentError.invalid("slime spawn region")
        }
        configuration.regionWidth = width
        configuration.regionHeight = height
        transform.center = edited.center
        transform.rotation = edited.rotation
    }

    var isAnimated: Bool {
        visible && configuration.opacity > 0
            && (flows ? configuration.flowSpeed : configuration.speed) > 0
    }

    func fixedTiming(transform: WSSImageTransform) -> WSSSlimePrototype.FixedTiming {
        let drawing = WSSSlimePrototype.Placement(transform, direction: configuration.direction)
        return .init(configuration: configuration, drawing: drawing)
    }

    func fallingCapacity(transform: WSSImageTransform) throws -> Int {
        if flows { return try flowFallingCapacity() }
        guard configuration.speed > 0 else { return 0 }
        // The formations of one layer share its drop budget.
        let formations = configuration.activeFormations
        guard configuration.timing == .fixedInterval else { return formations }
        let timing = fixedTiming(transform: transform)
        guard configuration.dropInterval >= timing.minimumInterval else {
            throw formations > 1
                ? WSSSlimeTimingError.formationsMinimum(timing.minimumInterval)
                : WSSSlimeTimingError.minimum(timing.minimumInterval)
        }
        return formations * timing.capacity(interval: Double(configuration.dropInterval))
    }

    func nativeTransform() throws -> WSSImageTransform {
        let native = try transform.native()
        guard
            zip(transform.size, transform.scale).allSatisfy({
                Self.sizeRange.contains($0 * $1)
            })
        else { throw WSSDocumentError.invalid("slime transform size") }
        return native
    }
}

struct WSSSlimeConfiguration: Codable, Equatable {
    enum Mode: String, Codable, CaseIterable {
        case hangingThread, directDrop, surfaceFlow
    }

    /// What surface flow does at the path end.
    enum FlowEnd: String, Codable, CaseIterable {
        case shrink, drip, drain
    }

    enum Timing: String, Codable, CaseIterable {
        case automaticCycle, fixedInterval
    }

    enum SpawnRegion: String, Codable, CaseIterable {
        case point, rectangle
    }

    static let regionRange: ClosedRange<Float> = 4...8192
    static let defaultRegionWidth: Float = 120
    static let defaultRegionHeight: Float = 24

    static let defaultInterval: Float = 7
    static let intervalRange: ClosedRange<Float> = 0.1...3600
    var mode: Mode = .hangingThread
    var timing: Timing = .automaticCycle
    var dropInterval = Self.defaultInterval

    static let intervalVariationRange: ClosedRange<Float> = 0...0.5
    static let extraWaitRange: ClosedRange<Float> = 0...3600
    static let defaultVariationSeed: UInt32 = 1
    /// Fixed timing only, as a fraction of the nominal interval.
    var intervalVariation: Float = 0
    /// Automatic timing only, maximum additional scene seconds between cycles.
    var extraWait: Float = 0
    static let sizeVariationRange: ClosedRange<Float> = 0...0.5
    /// Fraction of `dropSize`, drawn once per event. Independent of the timing.
    var sizeVariation: Float = 0
    /// Where events start, in both modes.
    var spawnRegion: SpawnRegion = .point
    /// Order T3: the puddle that the drops of this source fall into, by the permanent
    /// identity of the puddle layer. Without one the drops meet whatever lies below.
    /// Direct drop and hanging filament only; kept in the other modes.
    var targetPuddle: UUID? = nil
    /// With a target: the drop size follows the depth of the point it falls to.
    var targetPerspective = true
    /// Hanging filament only, drawing only: the material collected at the anchor.
    /// Geometry, timing and drops do not depend on it.
    var showsAnchor = true
    /// Independent formations within a spawn rectangle, see `WSSSlimeFormation`.
    /// Kept without effect with a point source and in surface flow.
    var formations = 1
    /// Scene pixels along the layer rotation. Unrelated to pad and drop size.
    var regionWidth = Self.defaultRegionWidth
    var regionHeight = Self.defaultRegionHeight
    /// Shared by all per-event variations of this layer.
    var variationSeed = Self.defaultVariationSeed

    /// Surface flow only. Lengths are scene pixels.
    var flowSpeed: Float = 60
    var flowWidth: Float = 24
    var segmentLength: Float = 220
    /// Head diameter as a factor of the width.
    var headBulge: Float = 1.35
    var tailTaper: Float = 0.6
    var irregularity: Float = 0.25
    /// A drip uses `dropSize`, `direction` and `distance` from the path end.
    var flowEnd: FlowEnd = .shrink
    /// Drain only: the stretch before the path end over which the material tapers
    /// to nothing, in widths of the slime. Kept while another end is selected.
    static let defaultDrainIntake: Float = 2
    var drainIntake = Self.defaultDrainIntake
    /// Surface flow with perspective: attenuate the material by its size.
    var perspectiveAttenuation = true

    /// Optional light refraction: the scene behind the material is distorted by
    /// its surface slope. Off by default. The strength is kept while it is off.
    static let refractionRange: ClosedRange<Float> = 0...1
    static let defaultRefractionStrength: Float = 0.5
    var refraction = false
    var refractionStrength = Self.defaultRefractionStrength
    /// Whether the refraction draws at all; a strength of zero is the same as off.
    var refracts: Bool { refraction && refractionStrength > 0 }

    /// The settings of surface flow. All are optional in a manifest.
    enum FlowValue: String, CodingKey, CaseIterable {
        case flowSpeed, flowWidth, segmentLength, headBulge, tailTaper, irregularity, drainIntake

        var range: ClosedRange<Float> {
            switch self {
            case .flowSpeed: return 0...600
            case .flowWidth: return 6...96
            case .segmentLength: return 24...2000
            case .headBulge: return 1...2
            case .tailTaper, .irregularity: return 0...1
            case .drainIntake: return 1...8
            }
        }

        var keyPath: WritableKeyPath<WSSSlimeConfiguration, Float> {
            switch self {
            case .flowSpeed: return \.flowSpeed
            case .flowWidth: return \.flowWidth
            case .segmentLength: return \.segmentLength
            case .headBulge: return \.headBulge
            case .tailTaper: return \.tailTaper
            case .irregularity: return \.irregularity
            case .drainIntake: return \.drainIntake
            }
        }
    }

    /// A moving segment needs at least this speed, so that its cycle stays bounded.
    static let minimumFlowSpeed: Float = 1

    /// Removes Float noise, so that 20% means exactly 0.2 for timing and budgets.
    var variationFraction: Double { (Double(intervalVariation) * 1e6).rounded() / 1e6 }

    /// Whether the selected timing currently varies its event times.
    var variesTiming: Bool {
        timing == .fixedInterval ? variationFraction > 0 : extraWait > 0
    }

    var sizeFraction: Double { (Double(sizeVariation) * 1e6).rounded() / 1e6 }
    var variesSize: Bool { sizeFraction > 0 }
    var spawnsInRectangle: Bool { spawnRegion == .rectangle }
    /// Whether any active variation makes the seed relevant.
    var usesSeed: Bool { variesTiming || variesSize || spawnsInRectangle || puddleTarget != nil }

    /// Never stored: the target plan of this source (see WSSSlimeTargetPlanner), set on the scene
    /// that is prepared for playback only. Without one nothing here changes.
    var puddleTarget: WSSSlimeTargetPlan? = nil

    /// Never stored: the start of one event from the area based selection, set on the
    /// configuration of that event (`sized(event:)`), whose drop size no longer is the
    /// nominal one the plan reads. Only the planner sets it.
    var puddleSpawn: SIMD2<Float>? = nil

    /// Start position of one event relative to the anchor, in scene coordinates.
    /// `axisX` and `axisY` are the unit axes of the region.
    func spawnOffset(event index: UInt64, axisX: SIMD2<Float>, axisY: SIMD2<Float>)
        -> SIMD2<Float>
    {
        // The area based plan derives the start from the target point.
        if let fixed = puddleSpawn { return fixed }
        if let plan = puddleTarget, plan.lateral,
            let offset = plan.spawnOffset(event: index, configuration: self)
        {
            return offset
        }
        return plainSpawnOffset(event: index, axisX: axisX, axisY: axisY)
    }

    /// The start position of one event from the spawn region alone, uniform over it.
    func plainSpawnOffset(event index: UInt64, axisX: SIMD2<Float>, axisY: SIMD2<Float>)
        -> SIMD2<Float>
    {
        guard spawnsInRectangle else { return .zero }
        func coordinate(_ stream: WSSSlimeSchedule.Stream, _ size: Float) -> Float {
            let sample = WSSSlimeSchedule.sample(seed: variationSeed, stream: stream, index: index)
            return Float((sample - 0.5) * Double(size))
        }
        return axisX * coordinate(.positionX, regionWidth)
            + axisY * coordinate(.positionY, regionHeight)
    }

    /// Actual drop diameters in scene pixels. May exceed the nominal range of `dropSize`.
    var dropSizeBounds: ClosedRange<Float> {
        let nominal = Double(dropSize)
        return Float(nominal * (1 - sizeFraction))...Float(nominal * (1 + sizeFraction))
    }

    /// The configuration of one event, with its drop diameter. Everything else is unchanged.
    /// A target plan with a perspective scales the diameter by the depth of the target.
    func sized(event index: UInt64) -> Self {
        guard let plan = puddleTarget else { return baseSized(event: index) }
        var event = baseSized(event: index)
        event.dropSize *= plan.target(event: index, configuration: self)?.sizeFactor ?? 1
        if plan.lateral { event.puddleSpawn = plan.spawnOffset(event: index, configuration: self) }
        return event
    }

    /// The diameter of one event from the size variation alone.
    func baseSized(event index: UInt64) -> Self {
        guard variesSize else { return self }
        let sample = WSSSlimeSchedule.sample(seed: variationSeed, stream: .size, index: index)
        var event = self
        event.dropSize = Float(Double(dropSize) * (1 + sizeFraction * (2 * sample - 1)))
        return event
    }

    static let defaultReflectionColor = WSSFogConfiguration.Color(
        red: 0.87, green: 0.97, blue: 0.93)

    var reflectionColor = Self.defaultReflectionColor
    var color = WSSFogConfiguration.Color(red: 0.13, green: 0.26, blue: 0.15)
    var opacity: Float = 1
    var gloss: Float = 1
    var width: Float = 18
    var length: Float = 97
    var speed: Float = 1
    var cycleOffset: Float = 0
    var dropSize: Float = 19
    var direction: Float = 180
    var distance: Float = 258

    enum Value: String, CodingKey, CaseIterable {
        case color, reflectionColor, opacity, gloss, width, length, speed, dropSize, direction,
            distance, cycleOffset

        static var numeric: [Self] {
            allCases.filter { $0 != .color && $0 != .reflectionColor && $0 != .cycleOffset }
        }

        var range: ClosedRange<Float> {
            switch self {
            case .color, .reflectionColor, .opacity: return 0...1
            case .cycleOffset: return 0...Float(1).nextDown
            case .gloss: return 0...2
            case .width: return 9...36
            case .dropSize: return 9.5...38
            case .length: return 24...300
            case .speed: return 0...3
            case .direction: return 0...360
            case .distance: return 24...WSSSlimeLayer.maximumDistance
            }
        }

        var keyPath: WritableKeyPath<WSSSlimeConfiguration, Float> {
            switch self {
            case .color, .reflectionColor: preconditionFailure("Slime color has three components")
            case .opacity: return \.opacity
            case .gloss: return \.gloss
            case .width: return \.width
            case .length: return \.length
            case .speed: return \.speed
            case .cycleOffset: return \.cycleOffset
            case .dropSize: return \.dropSize
            case .direction: return \.direction
            case .distance: return \.distance
            }
        }
    }

    static func nextCycleOffset(occupied: [Float]) -> Float {
        let phases = occupied.map(Double.init).sorted()
        guard let first = phases.first else { return 0 }
        // Visit gaps by ascending start phase. Equal gaps keep the first one.
        var longest = -1.0
        var midpoint = 0.0
        for (start, end) in zip(phases, Array(phases.dropFirst()) + [first + 1]) {
            let gap = end - start
            if gap > longest {
                longest = gap
                midpoint = start + gap * 0.5
            }
        }
        return min(Float(midpoint.truncatingRemainder(dividingBy: 1)), Float(1).nextDown)
    }

    /// The fall parameters of the two falling modes. Surface flow has its own.
    var inspectorParameters: [Value] {
        switch mode {
        case .hangingThread: return Value.numeric
        case .directDrop: return Value.numeric.filter { $0 != .width && $0 != .length }
        case .surfaceFlow: return []
        }
    }

    private enum ModeKey: String, CodingKey, CaseIterable {
        case mode, timing, dropInterval, intervalVariation, extraWait, sizeVariation, variationSeed
        case spawnRegion, regionWidth, regionHeight, flowEnd, perspectiveAttenuation
        case showAnchor, formations, refraction, refractionStrength, targetPuddle
        case targetPerspective
    }

    init() {}

    init(from decoder: Decoder) throws {
        try decoder.fields(
            Value.allCases.map(\.rawValue) + ModeKey.allCases.map(\.rawValue)
                + FlowValue.allCases.map(\.rawValue))
        let flows = try decoder.container(keyedBy: FlowValue.self)
        for parameter in FlowValue.allCases where flows.contains(parameter) {
            self[keyPath: parameter.keyPath] = try flows.decode(Float.self, forKey: parameter)
        }
        let modes = try decoder.container(keyedBy: ModeKey.self)
        if modes.contains(.mode) { mode = try modes.decode(Mode.self, forKey: .mode) }
        if modes.contains(.flowEnd) {
            flowEnd = try modes.decode(FlowEnd.self, forKey: .flowEnd)
        }
        if modes.contains(.perspectiveAttenuation) {
            perspectiveAttenuation = try modes.decode(Bool.self, forKey: .perspectiveAttenuation)
        }
        if modes.contains(.showAnchor) {
            showsAnchor = try modes.decode(Bool.self, forKey: .showAnchor)
        }
        if modes.contains(.formations) {
            formations = try modes.decode(Int.self, forKey: .formations)
        }
        if modes.contains(.targetPuddle) {
            targetPuddle = try modes.decode(UUID.self, forKey: .targetPuddle)
        }
        if modes.contains(.targetPerspective) {
            // Only written together with a target, and only when switched off.
            guard targetPuddle != nil else {
                throw WSSDocumentError.invalid("slime.targetPerspective without a target")
            }
            targetPerspective = try modes.decode(Bool.self, forKey: .targetPerspective)
        }
        if modes.contains(.refraction) {
            refraction = try modes.decode(Bool.self, forKey: .refraction)
        }
        if modes.contains(.refractionStrength) {
            refractionStrength = try modes.decode(Float.self, forKey: .refractionStrength)
        }
        if modes.contains(.timing) { timing = try modes.decode(Timing.self, forKey: .timing) }
        if modes.contains(.dropInterval) {
            dropInterval = try modes.decode(Float.self, forKey: .dropInterval)
        }
        if modes.contains(.intervalVariation) {
            intervalVariation = try modes.decode(Float.self, forKey: .intervalVariation)
        }
        if modes.contains(.extraWait) {
            extraWait = try modes.decode(Float.self, forKey: .extraWait)
        }
        if modes.contains(.sizeVariation) {
            sizeVariation = try modes.decode(Float.self, forKey: .sizeVariation)
        }
        if modes.contains(.spawnRegion) {
            spawnRegion = try modes.decode(SpawnRegion.self, forKey: .spawnRegion)
        }
        if modes.contains(.regionWidth) {
            regionWidth = try modes.decode(Float.self, forKey: .regionWidth)
        }
        if modes.contains(.regionHeight) {
            regionHeight = try modes.decode(Float.self, forKey: .regionHeight)
        }
        if modes.contains(.variationSeed) {
            variationSeed = try modes.decode(UInt32.self, forKey: .variationSeed)
        }
        let c = try decoder.container(keyedBy: Value.self)
        color = try c.decode(WSSFogConfiguration.Color.self, forKey: .color)
        if c.contains(.reflectionColor) {
            reflectionColor = try c.decode(WSSFogConfiguration.Color.self, forKey: .reflectionColor)
        }
        cycleOffset = try c.decodeIfPresent(Float.self, forKey: .cycleOffset) ?? 0
        for parameter in Value.numeric {
            self[keyPath: parameter.keyPath] = try c.decode(Float.self, forKey: parameter)
        }
        try validate()
    }

    func encode(to encoder: Encoder) throws {
        try validate()
        let varied = intervalVariation != 0 || extraWait != 0 || sizeVariation != 0
        let storesSeed =
            varied || spawnRegion != .point || variationSeed != Self.defaultVariationSeed
        let storesRegion =
            spawnRegion != .point || regionWidth != Self.defaultRegionWidth
            || regionHeight != Self.defaultRegionHeight
        if mode != .hangingThread || timing != .automaticCycle
            || dropInterval != Self.defaultInterval || storesSeed || storesRegion
            || flowEnd != .shrink || !perspectiveAttenuation || !showsAnchor
            || formations != 1 || refraction || refractionStrength != Self.defaultRefractionStrength
            || targetPuddle != nil
        {
            var modes = encoder.container(keyedBy: ModeKey.self)
            if mode != .hangingThread { try modes.encode(mode, forKey: .mode) }
            if flowEnd != .shrink { try modes.encode(flowEnd, forKey: .flowEnd) }
            if !perspectiveAttenuation {
                try modes.encode(perspectiveAttenuation, forKey: .perspectiveAttenuation)
            }
            if !showsAnchor { try modes.encode(showsAnchor, forKey: .showAnchor) }
            if formations != 1 { try modes.encode(formations, forKey: .formations) }
            if let targetPuddle {
                try modes.encode(targetPuddle, forKey: .targetPuddle)
                if !targetPerspective {
                    try modes.encode(targetPerspective, forKey: .targetPerspective)
                }
            }
            if refraction { try modes.encode(refraction, forKey: .refraction) }
            if refractionStrength != Self.defaultRefractionStrength {
                try modes.encode(refractionStrength, forKey: .refractionStrength)
            }
            if timing != .automaticCycle { try modes.encode(timing, forKey: .timing) }
            if dropInterval != Self.defaultInterval {
                try modes.encode(dropInterval, forKey: .dropInterval)
            }
            if intervalVariation != 0 {
                try modes.encode(intervalVariation, forKey: .intervalVariation)
            }
            if extraWait != 0 { try modes.encode(extraWait, forKey: .extraWait) }
            if sizeVariation != 0 { try modes.encode(sizeVariation, forKey: .sizeVariation) }
            if spawnRegion != .point { try modes.encode(spawnRegion, forKey: .spawnRegion) }
            if regionWidth != Self.defaultRegionWidth {
                try modes.encode(regionWidth, forKey: .regionWidth)
            }
            if regionHeight != Self.defaultRegionHeight {
                try modes.encode(regionHeight, forKey: .regionHeight)
            }
            if storesSeed { try modes.encode(variationSeed, forKey: .variationSeed) }
        }
        let defaults = Self()
        let stored = FlowValue.allCases.filter {
            self[keyPath: $0.keyPath] != defaults[keyPath: $0.keyPath]
        }
        if !stored.isEmpty {
            var flows = encoder.container(keyedBy: FlowValue.self)
            for parameter in stored {
                try flows.encode(self[keyPath: parameter.keyPath], forKey: parameter)
            }
        }
        var c = encoder.container(keyedBy: Value.self)
        try c.encode(color, forKey: .color)
        try c.encode(cycleOffset, forKey: .cycleOffset)
        if reflectionColor != Self.defaultReflectionColor {
            try c.encode(reflectionColor, forKey: .reflectionColor)
        }
        for parameter in Value.numeric {
            try c.encode(self[keyPath: parameter.keyPath], forKey: parameter)
        }
    }

    func validate() throws {
        guard WSSSlimeFormation.range.contains(formations) else {
            throw WSSDocumentError.invalid("slime.formations")
        }
        guard Self.refractionRange.contains(refractionStrength) else {
            throw WSSDocumentError.invalid("slime.refractionStrength")
        }
        for parameter in FlowValue.allCases
        where !parameter.range.contains(self[keyPath: parameter.keyPath]) {
            throw WSSDocumentError.invalid("slime." + parameter.rawValue)
        }
        guard flowSpeed == 0 || flowSpeed >= Self.minimumFlowSpeed else {
            throw WSSSlimeTimingError.flowSpeed
        }
        guard Self.intervalRange.contains(dropInterval) else {
            throw WSSDocumentError.invalid("slime.dropInterval")
        }
        guard Self.intervalVariationRange.contains(intervalVariation) else {
            throw WSSDocumentError.invalid("slime.intervalVariation")
        }
        guard Self.extraWaitRange.contains(extraWait) else {
            throw WSSDocumentError.invalid("slime.extraWait")
        }
        guard Self.sizeVariationRange.contains(sizeVariation) else {
            throw WSSDocumentError.invalid("slime.sizeVariation")
        }
        guard Self.regionRange.contains(regionWidth) else {
            throw WSSDocumentError.invalid("slime.regionWidth")
        }
        guard Self.regionRange.contains(regionHeight) else {
            throw WSSDocumentError.invalid("slime.regionHeight")
        }
        for (key, tint) in [(Value.color, color), (.reflectionColor, reflectionColor)] {
            guard [tint.red, tint.green, tint.blue].allSatisfy(key.range.contains) else {
                throw WSSDocumentError.invalid("slime." + key.rawValue)
            }
        }
        guard Value.cycleOffset.range.contains(cycleOffset) else {
            throw WSSDocumentError.invalid("slime.cycleOffset")
        }
        for parameter in Value.numeric
        where !parameter.range.contains(self[keyPath: parameter.keyPath]) {
            throw WSSDocumentError.invalid("slime." + parameter.rawValue)
        }
    }
}

enum WSSSlimeTimingError: LocalizedError {
    case minimum(Float)
    case sceneCapacity
    case seed
    case flowSpeed
    case flowMinimum(Float)
    case flowSceneCapacity
    case formations
    case formationsMinimum(Float)
    /// An editor action would exceed the number of Slime layers per scene.
    case layerCapacity

    var errorDescription: String? { localized() }

    /// The neutral line under the interval field while the settings are valid.
    func hint(language: String? = nil) -> String {
        switch self {
        case .minimum(let seconds), .flowMinimum(let seconds):
            guard seconds <= WSSSlimeConfiguration.intervalRange.upperBound else {
                return localized(language: language)
            }
            return String(
                format: Localization.string(
                    key: "editor.slime.intervalMinimumHint", language: language),
                locale: language.map(Locale.init(identifier:)) ?? .current,
                arguments: [Double(seconds)])
        default: return localized(language: language)
        }
    }

    func localized(language: String? = nil) -> String {
        switch self {
        case .minimum(let seconds):
            if seconds > WSSSlimeConfiguration.intervalRange.upperBound {
                return Localization.string(
                    key: "editor.slime.intervalUnavailable", language: language)
            }
            let label = Localization.string(key: "editor.slime.intervalMinimum", language: language)
            return String(
                format: label, locale: language.map(Locale.init(identifier:)) ?? .current,
                arguments: [Double(seconds)])
        case .sceneCapacity:
            return Localization.string(key: "editor.slime.sceneDropLimit", language: language)
        case .seed:
            return Localization.string(key: "editor.slime.seedInvalid", language: language)
        case .flowSpeed:
            return Localization.string(key: "editor.slime.flowSpeedInvalid", language: language)
        case .flowMinimum(let seconds):
            if seconds > WSSSlimeConfiguration.intervalRange.upperBound {
                return Localization.string(
                    key: "editor.slime.flowIntervalUnavailable", language: language)
            }
            let label = Localization.string(
                key: "editor.slime.flowIntervalMinimum", language: language)
            return String(
                format: label, locale: language.map(Locale.init(identifier:)) ?? .current,
                arguments: [Double(seconds)])
        case .flowSceneCapacity:
            return Localization.string(key: "editor.slime.flowSceneLimit", language: language)
        case .formations:
            return Localization.string(key: "editor.slime.formationsInvalid", language: language)
        case .layerCapacity:
            let label = Localization.string(key: "editor.slime.layerLimit", language: language)
            return String(
                format: label, locale: language.map(Locale.init(identifier:)) ?? .current,
                arguments: [WSSSlimeLayer.maximumLayers])
        case .formationsMinimum(let seconds):
            let hint = Localization.string(key: "editor.slime.formationsHint", language: language)
            return Self.minimum(seconds).localized(language: language) + " " + hint
        }
    }
}
