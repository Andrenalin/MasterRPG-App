// @copyright André Trettin

import CharacterRPG
import Foundation

/// The mapping table between a pin's size category (tiny to colossal) and the body heights it
/// stands for, and the reading of a sheet value into such a range.
///
/// A character's Height entry may be one measure ("1.75 m"), a range ("155-210 cm": a creature
/// whose individuals differ) or a size category word ("Large"). Each reads as a range of meters;
/// the pin takes one height inside it, see `PinHeightScale.resolve`.
public enum PinHeightRange {
    /// Heights in meters per size category. The categories follow on from each other without a
    /// gap.
    public static func range(for size: MapPinModel.MapPinSize) -> ClosedRange<Double> {
        switch size {
        case .tiny: 0.1...0.6
        case .small: 0.6...1.4
        case .normal: 1.4...2.1
        case .large: 2.1...4
        case .huge: 4...8
        case .colossal: 8...16
        }
    }

    /// The category a word names, for sheets that carry a size category instead of a measure:
    /// "Large", "Gargantuan", "Sehr groß". `nil` for any other text.
    public static func size(named text: String) -> MapPinModel.MapPinSize? {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let size = categoryNames[name] { return size }
        let firstWord = name.split(whereSeparator: { !$0.isLetter }).first.map(String.init) ?? ""
        return categoryNames[firstWord]
    }

    /// The heights a sheet value spans: a measure or range read by `CharacterHeight`, otherwise
    /// the table range of a size category word. `nil` when the value is neither.
    public static func range(from value: String) -> ClosedRange<Double>? {
        if let measured = CharacterHeight.range(from: value) { return measured }
        return size(named: value).map { range(for: $0) }
    }

    /// The height at `roll` (0 = lower end, 1 = upper end) of `range`. A roll outside 0...1 or a
    /// non-finite one is clamped, so a bad value from the network cannot leave the range.
    public static func meters(in range: ClosedRange<Double>, roll: Double) -> Double {
        let fraction = roll.isFinite ? min(max(roll, 0), 1) : 0.5
        return range.lowerBound + (range.upperBound - range.lowerBound) * fraction
    }

    /// A new roll for `meters(in:roll:)`.
    public static func newRoll() -> Double {
        Double.random(in: 0...1)
    }

    /// English and German words, and the short forms of the d20 sheets.
    private static let categoryNames: [String: MapPinModel.MapPinSize] = [
        "tiny": .tiny, "winzig": .tiny, "sehr klein": .tiny,
        "small": .small, "sm": .small, "klein": .small,
        "normal": .normal, "medium": .normal, "med": .normal, "mittel": .normal, "mittelgroß": .normal, "mittelgross": .normal,
        "large": .large, "lg": .large, "groß": .large, "gross": .large,
        "huge": .huge, "riesig": .huge, "sehr groß": .huge, "sehr gross": .huge,
        "colossal": .colossal, "gargantuan": .colossal, "grg": .colossal, "gigantic": .colossal,
        "giant": .colossal, "kolossal": .colossal, "gigantisch": .colossal, "gewaltig": .colossal
    ]
}
