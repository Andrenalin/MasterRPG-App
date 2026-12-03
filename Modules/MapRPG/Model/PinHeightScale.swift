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

    /// The token size relative to a normal one: 0.5 for tiny up to about 2.9 for colossal.
    static func sizeRatio(_ size: MapPinModel.MapPinSize) -> Double {
        Double(size.size.width / MapPinModel.MapPinSize.normal.size.width)
    }
}
