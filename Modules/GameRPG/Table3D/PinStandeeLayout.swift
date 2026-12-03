// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import Foundation
import simd

/// Pure geometry of a pin's photo standee (the upright cutout on the token base), kept free of
/// RealityKit so it can be unit-tested on iOS.
struct PinStandeeLayout: Equatable {
    /// Standee height limit, in token diameters.
    static let maximumHeightFactor: Float = 1.8
    /// Standee width limit, in token diameters. A wide creature may overhang the base a little.
    static let maximumWidthFactor: Float = 1.3
    /// Standee width limit, in token diameters, once the character's real height decides the
    /// height. Looser than `maximumWidthFactor`, because a wide cutout is a weapon or a wing, not
    /// a shorter creature.
    static let maximumKnownHeightWidthFactor: Float = 2.6
    /// Local Y of the standee's bottom edge: the top of the photo disc on the base.
    static let bottomY: Float = 0.004
    /// Local Y of the lying (dead) standee, above the disc and below the death-mark bars.
    static let fallenY: Float = 0.0046
    /// Collision height of a token without a standee (and of a fallen one): the pin's hit box
    /// when it is built, defined once. See CODE_AUDIT_30 §9.2.
    static let flatCollisionHeight: Float = GameMetrics.Pin.collisionHeight

    let width: Float
    let height: Float

    /// Fits a cutout of `aspect` (width / height) into the limits for a token of `diameter`.
    ///
    /// Without a `heightScale` the figure is as tall as the token allows, and a wide one shrinks
    /// to fit the width limit: the photo's shape is all there is to go by. With one, the
    /// character's real height is known and decides the height alone: `maximumHeightFactor ×
    /// diameter × heightScale`, whatever the photo's shape. A dwarf holding a hammer (a wide
    /// cutout) is then as tall as a dwarf without one. The width follows the aspect and may
    /// overhang the base up to `maximumKnownHeightWidthFactor`; only a figure wider than that
    /// shrinks as a whole. A non-finite or non-positive scale counts as none.
    init(aspect: Float, diameter: Float, heightScale: Float? = nil) {
        let safeAspect = aspect.isFinite && aspect > 0 ? aspect : 1
        guard let heightScale, heightScale.isFinite, heightScale > 0 else {
            var height = diameter * Self.maximumHeightFactor
            var width = height * safeAspect
            let maximumWidth = diameter * Self.maximumWidthFactor
            if width > maximumWidth {
                width = maximumWidth
                height = width / safeAspect
            }
            self.width = width
            self.height = height
            return
        }
        var height = diameter * Self.maximumHeightFactor * heightScale
        var width = height * safeAspect
        let maximumWidth = diameter * Self.maximumKnownHeightWidthFactor
        if width > maximumWidth {
            width = maximumWidth
            height = width / safeAspect
        }
        self.width = width
        self.height = height
    }

    /// Hit-test box of an upright standee: covers the figure and the base. The footprint is
    /// square, because the billboard turns the figure to any direction and the box (on the pin
    /// entity, which does not turn) has to cover it from all of them.
    func collisionSize(diameter: Float) -> SIMD3<Float> {
        let footprint = max(width, diameter)
        return SIMD3(footprint, Self.bottomY + height, footprint)
    }

    /// Centre of `collisionSize`, so the box starts at the table surface.
    func collisionCenterY() -> Float {
        (Self.bottomY + height) / 2
    }

    /// Z shift of the root of a lying standee, which extends along -Z from its root: centres the
    /// figure on the base.
    var fallenRootZ: Float { height / 2 }
}
#endif
