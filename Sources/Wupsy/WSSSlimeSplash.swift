import simd

/// How the splashes of a puddle fly.
enum WSSSlimeSplashStyle: String, Codable, CaseIterable {
    case subtle, strong, elongated
}

/// Small splashes where drops arrive on a puddle. They follow from the waves of
/// the puddle interaction and the scene time alone: nothing is remembered, and
/// a droplet is no drop, so it causes no hit, wave or further splash.
enum WSSSlimeSplash {
    /// The shared parameters of one style.
    struct Variant: Equatable {
        var count: ClosedRange<Int>
        /// Radius as a part of the arriving drop's radius.
        var size: Float
        var height: ClosedRange<Float>
        var reach: ClosedRange<Float>
        var gravity: Float
        /// Elongation early in the flight that draws together again.
        var strand: Float

        init(_ style: WSSSlimeSplashStyle) {
            switch style {
            case .subtle:
                (count, size, height, reach, gravity, strand) = (
                    2...3, 0.28, 7...17, 10...22, 700, 0
                )
            case .strong:
                (count, size, height, reach, gravity, strand) = (
                    3...4, 0.42, 20...38, 26...58, 850, 0
                )
            case .elongated:
                (count, size, height, reach, gravity, strand) = (
                    3...4, 0.38, 16...34, 22...48, 800, 1.8
                )
            }
        }
    }
    /// One flying piece in scene pixels with Y up.
    struct Droplet: Equatable {
        var center: SIMD2<Float>
        /// Unit direction of its length.
        var axis: SIMD2<Float>
        /// Half length and half width.
        var radii: SIMD2<Float>
        var visibility: Float
    }

    static let maximumPerImpact = 4
    /// Only the first wave of this many seconds splashes.
    static let raster = 0.2
    static let lifetime: Float = 0.6
    /// Impacts younger than the lifetime start in at most four rasters.
    static let maximumPerPuddle = 16

    /// The waves of one puddle that splash now, oldest first.
    static func impacts(_ waves: [WSSSlimePuddleInteraction.Wave])
        -> [WSSSlimePuddleInteraction.Wave]
    {
        var previous: Double?
        return waves.filter { wave in
            let cell = (wave.start / raster).rounded(.down)
            defer { previous = cell }
            return cell != previous && wave.age >= 0 && wave.age < lifetime
        }
    }

    /// How the puddle's reaction colours the splash, if it should.
    private static func character(_ reaction: WSSSlimePuddleReaction)
        -> (height: Float, reach: Float, size: Float, gravity: Float, extra: Int)
    {
        switch reaction {
        case .soft: return (1, 1, 1, 1, 0)
        case .heavy: return (0.65, 0.75, 1.25, 0.8, -1)
        case .ringing: return (1.25, 1.15, 0.8, 1.15, 1)
        }
    }

    private static func ramp(_ low: Float, _ high: Float, _ value: Float) -> Float {
        let t = min(1, max(0, (value - low) / (high - low)))
        return t * t * (3 - 2 * t)
    }

    /// The droplets of one impact at the wave's age, as the puddle is set.
    static func droplets(
        _ wave: WSSSlimePuddleInteraction.Wave, puddle: WSSSlimePuddleLayer
    ) throws -> [Droplet] {
        guard wave.age >= 0, wave.age < lifetime else { return [] }
        let configuration = puddle.configuration
        let variant = Variant(configuration.splashStyle)
        // Height and reach follow the splash strength, the radius its root.
        let intensity = configuration.splashStrength
        let transform = try puddle.nativeTransform()
        let across = simd_normalize(transform.axisX)
        let up = simd_normalize(transform.axisY)
        let size = puddle.size
        let impact =
            transform.center + across * (wave.local.x - size.x / 2)
            + up * (size.y / 2 - wave.local.y)
        func random(_ index: Int) -> Float {
            Float(
                WSSStormRandom.unit(
                    (wave.impact ^ 0x534C_5350_0000_0000)  // SLSP
                        &+ UInt64(index) &* 0x9E37_79B9_7F4A_7C15))
        }
        let like: (height: Float, reach: Float, size: Float, gravity: Float, extra: Int) =
            configuration.splashAdapts ? character(configuration.reaction) : (1, 1, 1, 1, 0)
        let strength = min(1.6, max(0.35, wave.impulse))
        let scale = strength.squareRoot()
        let spread = Float(variant.count.upperBound - variant.count.lowerBound)
        let count = min(
            maximumPerImpact,
            max(1, variant.count.lowerBound + Int(spread * ramp(0.5, 1.1, strength)) + like.extra))
        let gravity = variant.gravity * like.gravity
        let turn = random(0) * 2 * .pi
        var result: [Droplet] = []
        for index in 0..<count {
            let k = 1 + index * 4
            func between(_ range: ClosedRange<Float>, _ value: Float) -> Float {
                range.lowerBound + (range.upperBound - range.lowerBound) * value
            }
            // Directions share the circle, each somewhat off its place.
            let angle = turn + (Float(index) + 0.7 * (random(k) - 0.5)) * 2 * .pi / Float(count)
            // The flight always ends within the lifetime; a splash made stronger
            // than that falls faster instead of longer.
            let height =
                min(
                    between(variant.height, random(k + 1)) * like.height * scale,
                    gravity * lifetime * lifetime / 8) * intensity
            let fall = max(gravity, 8 * height / (lifetime * lifetime))
            let reach = between(variant.reach, random(k + 2)) * like.reach * scale * intensity
            let flight = min(lifetime, 2 * (2 * height / fall).squareRoot())
            let t = wave.age / flight
            guard t < 1 else { continue }
            // Along the surface the wave perspective flattens the spread; above it
            // the height stays as it is, straight up on screen.
            let direction =
                across * cos(angle) + up * (sin(angle) * configuration.wavePerspective)
            let drag: Float = 2.2
            let travelled = (1 - exp(-drag * t)) / (1 - exp(-drag))
            let position =
                impact + direction * (reach * travelled)
                + SIMD2(0, 4 * height * t * (1 - t))
            let velocity =
                direction * (reach * drag * exp(-drag * t) / (1 - exp(-drag)))
                + SIMD2(0, 4 * height * (1 - 2 * t))
            let speed = simd_length(velocity)
            let stretch =
                1 + 0.35 * min(1, speed / max(1, 4 * height + reach))
                + variant.strand * (1 - ramp(0, 0.65, t))
            let radius =
                wave.radius * variant.size * like.size * (scale * intensity).squareRoot()
                * (0.7 + 0.6 * random(k + 3)) * (0.6 + 0.4 * ramp(0, 0.12, t))
                * (1 - 0.8 * ramp(0.7, 1, t))
            result.append(
                Droplet(
                    center: position,
                    axis: speed > 0.001 ? velocity / speed : SIMD2(0, 1),
                    radii: SIMD2(radius * stretch.squareRoot(), radius / stretch.squareRoot()),
                    visibility: ramp(0, 0.03, wave.age) * (1 - ramp(0.8, 1, t))))
        }
        return result
    }
}
