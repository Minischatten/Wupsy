import Foundation
import simd

/// Where the fields of a text stand at one moment. Canvas places have Y down here.
struct WSSTextFrame {
    /// Matches `TextPart` in the shader.
    struct Part {
        var place: SIMD4<Float>
        var pose = SIMD4<Float>(1, 0, 1, 0)
        var offset, box, tile: SIMD4<Float>
        /// Start and extent of the depths in a group, where later copies cover earlier ones.
        var depth = SIMD4<Float>(0, 1, 0, 0)

        init(
            _ block: WSSTextSetting.Block, _ field: WSSTextField, middle: SIMD2<Float>,
            place: SIMD4<Float>
        ) {
            self.place = place
            offset = SIMD4(block.origin.x, block.origin.y, middle.x, middle.y)
            box = field.box
            tile = field.tile
        }
    }
    struct Run {
        let field: WSSTextField
        var parts: [Part]
    }

    private(set) var runs: [Run] = []
    /// The runs of each copy. A copy covers the earlier ones with its shadow.
    private(set) var copies: [Range<Int>] = []
    /// Place, angle and font size along a path, by the position in the text.
    private(set) var line: [SIMD4<Float>] = []
    private(set) var visible: [Float] = []
    private(set) var lineStart: Float = 0
    private(set) var lineStep: Float = 1

    /// Places per font size along a path.
    static let lineDensity: Float = 48
    /// A character keeps the angle of notes when it rocks at full strength.
    private static let rockingAngle: Float = 0.32
    /// The soft border of the movement rectangle and of open path ends, as for notes.
    static let fadeWidth: Float = 0.14

    /// - Parameter reach: Outline, shadow and one pixel around the contours, in font sizes.
    init(
        _ layer: WSSTextLayer, text: WSSTextPrepared, canvasHeight: Float, reach: Float,
        time: Double
    ) throws {
        guard !text.settings.isEmpty else { return }
        let keepsOrder = layer.motion.arrangement == .characters
        var indices: [ObjectIdentifier: Int] = [:]
        func add(_ field: WSSTextField, _ part: Part) {
            if keepsOrder {
                if let last = runs.indices.last, runs[last].field === field {
                    runs[last].parts.append(part)
                } else {
                    runs.append(Run(field: field, parts: [part]))
                }
                return
            }
            if let index = indices[ObjectIdentifier(field)] {
                runs[index].parts.append(part)
            } else {
                indices[ObjectIdentifier(field)] = runs.count
                runs.append(Run(field: field, parts: [part]))
            }
        }
        /// Sets one text around its middle. The canvas place still has Y up.
        func stand(
            _ index: Int, at center: SIMD2<Float>, size: Float, angle: Float,
            turned: SIMD2<Float>, depth: SIMD2<Float> = SIMD2(0, 1)
        ) {
            let setting = text.settings[index]
            let first = runs.count
            indices = [:]
            defer { if !keepsOrder { copies.append(first..<runs.count) } }
            for (block, field) in zip(setting.blocks, text.fields[index]) {
                var part = Part(
                    block, field, middle: setting.middle,
                    place: SIMD4(center.x, canvasHeight - center.y, size, -angle))
                part.pose = SIMD4(turned.x, turned.y, 1, 0)
                part.depth.x = depth.x
                part.depth.y = depth.y
                add(field, part)
            }
        }

        let motion = layer.motion
        let region = layer.region
        let origin = SIMD2(region.x, region.y)
        let extent = SIMD2(region.width, region.height)
        func fraction(_ value: Double) -> Float {
            value.isFinite ? Float(value.truncatingRemainder(dividingBy: 1)) : 0
        }
        func wave(_ phase: Float) -> Float { sin(2 * .pi * phase) }
        let hovering = fraction(time * (motion.hover?.frequency ?? 0))
        let rocking = fraction(time * (motion.rocking?.frequency ?? 0))
        var spin: Float = 0
        var turned = SIMD2<Float>(1, 0)
        if let turn = motion.spin {
            let phase =
                fraction(time / turn.period) * (turn.direction == .clockwise ? -1 : 1)
            if turn.axis == .vertical {
                // Exactly edge-on nothing may remain visible.
                turned = SIMD2(
                    abs(phase) == 0.25 || abs(phase) == 0.75 ? 0 : cos(2 * .pi * phase),
                    sin(2 * .pi * phase))
            } else {
                spin = 2 * .pi * phase
            }
        }
        let angle = Double(motion.direction.truncatingRemainder(dividingBy: 360)) * .pi / 180
        let heading = SIMD2(cos(angle), sin(angle))

        switch motion.arrangement {
        case .block:
            let size = layer.text.size
            let phase = WSSMusicNotesLayer.instances(seed: motion.seed)[0].w
            let hover = size * motion.hoverAmount * wave(phase + hovering)
            stand(
                0, at: layer.regionCenter + SIMD2(0, hover), size: size,
                angle: layer.blockAngle + spin
                    + motion.rockingAmount * Self.rockingAngle * wave(phase + rocking),
                turned: turned)

        case .copies, .characters:
            let size =
                keepsOrder
                ? min(layer.text.size, min(region.width, region.height) * 0.48) : layer.text.size
            let axis =
                motion.speed > 0 ? SIMD2(Float(-heading.y), Float(heading.x)) : SIMD2<Float>(0, 1)
            let seeds = WSSMusicNotesLayer.instances(seed: motion.seed)
            let share = 1 / Float(max(1, motion.count))
            for (number, value) in seeds.prefix(motion.count).enumerated() {
                let index = min(
                    Int(value.z * Float(text.settings.count)), text.settings.count - 1)
                // Every text leaves the rectangle completely before it enters again.
                let half =
                    (text.settings[index].radius + reach + motion.hoverAmount) * size
                let span = extent + 2 * half
                let way = heading * Double(motion.speed) * time
                var place = SIMD2(
                    value.x + fraction(way.x / Double(span.x)),
                    value.y + fraction(way.y / Double(span.y)))
                place -= SIMD2(floor(place.x), floor(place.y))
                let hover = axis * (size * motion.hoverAmount * wave(value.w + hovering))
                stand(
                    index, at: origin + place * span - half + hover, size: size,
                    angle: spin
                        + motion.rockingAmount * Self.rockingAngle * wave(value.w + rocking),
                    turned: turned,
                    depth: SIMD2(1 - Float(number + 1) * share, share))
            }

        case .path:
            guard layer.usesActivePath, let path = layer.path else {
                stand(0, at: layer.regionCenter, size: layer.text.size, angle: 0, turned: turned)
                return
            }
            let route = Route(
                try path.prepare(in: region), closed: path.closed, origin: origin,
                canvasHeight: canvasHeight)
            follow(route, layer: layer, setting: text.settings[0], time: time)
            for (block, field) in zip(text.settings[0].blocks, text.fields[0]) {
                // Rigid characters turn around their middle on the baseline.
                let middle = block.origin.x + field.box.x + field.box.z / 2
                let t = min(max((middle - lineStart) / lineStep, 0), Float(line.count) - 1.001)
                let lower = Int(t)
                let share = t - Float(lower)
                var part = Part(
                    block, field, middle: SIMD2(middle, 0),
                    place: line[lower] + (line[lower + 1] - line[lower]) * share)
                // The table lists the angle first.
                part.place = SIMD4(part.place.x, part.place.y, part.place.w, part.place.z)
                if motion.letters == .bent {
                    part.pose.w = 1
                } else {
                    part.pose.z = visible[lower] + (visible[lower + 1] - visible[lower]) * share
                }
                add(field, part)
            }
            copies = [0..<runs.count]
        }
        if keepsOrder { copies = [0..<runs.count] }
    }

    private mutating func follow(
        _ route: Route, layer: WSSTextLayer, setting: WSSTextSetting, time: Double
    ) {
        let motion = layer.motion
        let factors =
            layer.activePerspective?.factors ?? SIMD2(repeating: 1)
        func size(at way: Double) -> Float {
            let progress = Float(min(max(way / route.length, 0), 1))
            return layer.text.size * (factors.x + (factors.y - factors.x) * progress)
        }
        let width = Double(setting.frame.width) * Double(layer.text.size)
        // The text starts at its place on the path and leaves it completely at an open end.
        let share = Double(motion.position) / 100
        let moved =
            Double(motion.speed) * time * (layer.path?.direction == .reverse ? -1 : 1)
        var way: Double
        if route.closed {
            way = (route.length * share + moved).truncatingRemainder(dividingBy: route.length)
        } else {
            way = (route.length - width * Double(factors.x + factors.y) / 2) * share
            if motion.speed > 0 {
                let longest = width * Double(max(factors.x, factors.y))
                let cycle = route.length + longest
                way = (way + longest + moved).truncatingRemainder(dividingBy: cycle)
                way += (way < 0 ? cycle : 0) - longest
            }
        }
        // Half a font size more on both sides holds the outline and the shadow.
        let start = Float(setting.frame.minX) - 0.5
        let end = Float(setting.frame.maxX) + 0.5
        let steps = max(64, Int((end - start) * Self.lineDensity))
        lineStart = start
        lineStep = (end - start) / Float(steps)
        let fades = motion.speed > 0 && !route.closed
        way -= Double(0.5 * size(at: way))
        line.reserveCapacity(steps + 1)
        visible.reserveCapacity(steps + 1)
        for _ in 0...steps {
            let size = size(at: way)
            var place = route.place(at: way)
            if let last = line.last {
                // No jump between neighboring angles.
                place.z -= ((place.z - last.z) / (2 * .pi)).rounded() * 2 * .pi
            }
            line.append(SIMD4(place, size))
            var share: Float = 1
            if fades {
                let edge = Float(min(way, route.length - way)) / (Self.fadeWidth * size)
                let t = min(max(edge, 0), 1)
                share = t * t * (3 - 2 * t)
            }
            visible.append(share)
            way += Double(lineStep * size)
        }
    }

    /// A path by arc length, continued straight beyond open ends.
    private struct Route {
        let table: WSSMusicNotesPath.Table
        let closed: Bool
        let origin: SIMD2<Float>
        let canvasHeight: Float
        var length: Double { table.length }

        init(
            _ table: WSSMusicNotesPath.Table, closed: Bool, origin: SIMD2<Float>,
            canvasHeight: Float
        ) {
            self.table = table
            self.closed = closed
            self.origin = origin + SIMD2<Float>(table.origin)
            self.canvasHeight = canvasHeight
        }

        /// Place with Y down and the angle there.
        func place(at way: Double) -> SIMD3<Float> {
            var way = way
            if closed { way -= (way / length).rounded(.down) * length }
            let last = table.samples.count - 1
            let index = min(max(way / length * Double(last), 0), Double(last))
            let lower = min(Int(index), last - 1)
            let share = Float(index - Double(lower))
            let a = table.samples[lower]
            let b = table.samples[lower + 1]
            var tangent = a.tangent + (b.tangent - a.tangent) * share
            if simd_length_squared(tangent) < 1e-6 { tangent = share < 0.5 ? a.tangent : b.tangent }
            tangent = simd_normalize(tangent)
            var point = a.position + (b.position - a.position) * share + origin
            if way < 0 { point += tangent * Float(way) }
            if way > length { point += tangent * Float(way - length) }
            return SIMD3(point.x, canvasHeight - point.y, atan2(-tangent.y, tangent.x))
        }
    }

    /// The part of the canvas drawn in, or nil for nothing.
    func bounds(reach: Float, shadow: Float) -> (low: SIMD2<Float>, high: SIMD2<Float>)? {
        var low = SIMD2<Float>(repeating: .greatestFiniteMagnitude)
        var high = -low
        var across: Float = 0
        for part in runs.lazy.flatMap(\.parts) {
            let start = SIMD2(part.offset.x + part.box.x, part.offset.y + part.box.y)
            let end = start + SIMD2(part.box.z, part.box.w)
            if part.pose.w > 0 {
                across = max(across, abs(start.y) + reach, abs(end.y) + reach)
                continue
            }
            // As far as the vertex shader goes for a shadow on a turned text.
            let wide = reach + shadow / max(abs(part.pose.x), 0.08)
            let c = cos(part.place.w)
            let s = sin(part.place.w)
            for x in [start.x - wide, end.x + wide] {
                for y in [start.y - reach, end.y + reach] {
                    var o = (SIMD2(x, y) - SIMD2(part.offset.z, part.offset.w)) * part.place.z
                    o.x *= part.pose.x
                    let point =
                        SIMD2(part.place.x, part.place.y)
                        + SIMD2(c * o.x - s * o.y, s * o.x + c * o.y)
                    low = simd_min(low, point)
                    high = simd_max(high, point)
                }
            }
        }
        if across > 0 {
            for (place, share) in zip(line, visible) where share > 0 {
                let point = SIMD2(place.x, place.y)
                low = simd_min(low, point - across * place.w)
                high = simd_max(high, point + across * place.w)
            }
        }
        return low.x < high.x && low.y < high.y ? (low, high) : nil
    }
}

extension WSSTextSetting {
    /// From the middle to the farthest contour, in font sizes.
    var radius: Float {
        let low = SIMD2(Float(frame.minX), Float(frame.minY)) - middle
        let high = SIMD2(Float(frame.maxX), Float(frame.maxY)) - middle
        return simd_length(simd_max(simd_abs(low), simd_abs(high)))
    }
}
