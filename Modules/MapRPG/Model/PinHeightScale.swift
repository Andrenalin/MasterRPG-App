// @copyright André Trettin

import CoreGraphics
import Foundation

/// How tall a pin's 3D standee is relative to what the pin's `size` already implies.
///
/// A standee is at most `1.8 ×` the token diameter tall, and the diameter grows with `MapPinSize`, so the
/// size alone already makes a huge monster taller than a normal one. A character's real height
/// refines that: a dwarf and a human of the same size category stand on the same token, but the
/// dwarf is shorter. The scale divides the size's own contribution out, so it is not counted twice.
public enum PinHeightScale {
    /// The height in meters that a normal-sized pin's standee stands for.
    public static let referenceHeight = 1.75
    /// Smallest and largest scale, so a typo in a sheet neither shrinks a figure to nothing nor
    /// lets it pierce the ceiling.
    public static let limits = 0.4...2.5

    /// The scale for a figure of `heightMeters` on a pin of `size`. `nil` (no height known) leaves
    /// the standee to the photo's shape and the size. A known height always gives a scale, also
    /// 1 for the standard height: the 3D table then fixes the figure's height by it.
    public static func scale(heightMeters: Double?, size: MapPinModel.MapPinSize) -> Double? {
        guard let heightMeters, heightMeters.isFinite, heightMeters > 0 else { return nil }
        let impliedMeters = referenceHeight * sizeRatio(size)
        return min(max(heightMeters / impliedMeters, limits.lowerBound), limits.upperBound)
    }

    /// What a pin stands for after reading its character's body height.
    public struct Reading: Equatable, Sendable {
        public var meters: Double
        public var scale: Double
        /// The character's body height decides the height, so the size changer is off for the pin.
        public var isFixed: Bool
    }

    /// The height of a pin of `size` whose character has `bodyHeight` (`nil`: no character). A
    /// measure, range or size category word fixes the height; a range and a category pick the
    /// point `roll` (0...1) in it, so the same pin keeps its height while two goblins differ.
    /// Otherwise the pin's own size category gives the range, and the size changer rolls again
    /// for the new category.
    ///
    /// A body height left at the default (the normal size's range) was set by nobody: a huge dragon
    /// is not drawn as tall as a human. Its pin follows its own size too.
    public static func resolve(bodyHeight: String?, size: MapPinModel.MapPinSize, roll: Double) -> Reading {
        let typed = bodyHeight.flatMap { PinHeightRange.range(from: $0) }
        let fixed = typed == PinHeightRange.range(for: .normal) ? nil : typed
        let range = fixed ?? PinHeightRange.range(for: size)
        let meters = PinHeightRange.meters(in: range, roll: roll)
        return Reading(
            meters: meters,
            scale: scale(heightMeters: meters, size: size) ?? 1,
            isFixed: fixed != nil
        )
    }

    /// The token size relative to a normal one: 0.5 for tiny up to about 2.9 for colossal.
    static func sizeRatio(_ size: MapPinModel.MapPinSize) -> Double {
        Double(size.size.width / MapPinModel.MapPinSize.normal.size.width)
    }
}
