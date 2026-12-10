import Foundation
import simd

/// The resting picture of a bubble layer for the large editor canvas: where bubbles are born
/// and what they look like. It is not a moment of the animation.
extension WSSBubblesModel {
    /// How many bubbles the still picture of a layer shows. All of them, except at a point,
    /// where they would hide one another: there the number grows with the square root.
    static func stillCount(_ c: WSSBubblesConfiguration) -> Int {
        guard c.source == .point else { return c.slots }
        return min(c.slots, Int((2.5 * Double(c.slots).squareRoot()).rounded()))
    }

    /// The first bubble of every slot, resting at its birth place, fully visible. A function
    /// of the configuration and the mask alone; "start without bubbles" does not apply.
    static func still(
        _ c: WSSBubblesConfiguration, canvas: SIMD2<Double>,
        mask: WSSBubblesMaskDistribution? = nil
    ) -> Frame {
        var out = Frame()
        guard c.isEffective else { return out }
        if c.source == .mask, mask?.isEmpty != false { return out }
        var born = c
        born.emptyStart = false
        let count = stillCount(c)
        for index in 0..<count {
            // Spread over all slots, so that far and near ones are both shown.
            let i = index * c.slots / count
            guard let e = event(born, i, 0, canvas: canvas, mask: mask) else { continue }
            var position = e.origin
            if c.source == .point {
                // A small cloud around the point, wide enough to tell the bubbles apart.
                let id = eventID(i, 0)
                let angle = 2 * Double.pi * unit(c.seed, .posA, id)
                let reach = max(c.spread, 1.5 * c.sizeMax) * unit(c.seed, .posB, id).squareRoot()
                position = SIMD2(c.sourceX, c.sourceY) + SIMD2(cos(angle), sin(angle)) * reach
            }
            // Half way through its growth.
            let radius = e.radius * (1 + 0.5 * c.growth)
            let deformation =
                c.wobble * sin(e.wobblePhase) - c.flatten * min(1.5, e.speed / 100)
            var instance = Instance()
            instance.a = SIMD4(
                Float(position.x), Float(position.y), Float(radius), Float(e.alpha * c.opacity))
            instance.b = SIMD4(
                Float(deformation), Float(atan2(-e.direction.y, e.direction.x)), Float(e.seed),
                Float(e.seed * 40))
            instance.c = SIMD4(-1, 0, Float(e.blur), 0)
            instance.d = SIMD4(1.35, Float(e.depth), 0, 0)
            out.bubbles.append(instance)
            out.quadArea += pow(2 * radius * 1.35, 2)
            let reach =
                Float(radius)
                * (1.35 + (c.refraction == .none ? 0 : Float(c.refractionStrength * 1.2)))
            let center = SIMD2(Float(position.x), Float(position.y))
            out.low = simd_min(out.low, center - reach)
            out.high = simd_max(out.high, center + reach)
        }
        return out
    }
}
