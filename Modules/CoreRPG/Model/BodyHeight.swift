// @copyright André Trettin

import Foundation

/// The units a body height is shown and typed in. It is always stored in centimeters.
public enum BodyHeightUnit: String, CaseIterable, Sendable {
    case metric
    case imperial

    /// The unit of the region: feet and inches where the measurement system is not the metric one.
    public init(locale: Locale) {
        self = locale.measurementSystem == .metric ? .metric : .imperial
    }
}

/// The stored body height of a Character: centimeters ("175") or a range of them ("140-210").
public enum BodyHeight {
    private static let centimetersPerInch = 2.54

    /// The body height of a Character nobody has set one for: the normal size.
    public static let standard = stored(CreatureSize.normal.centimeters)

    /// `centimeters` as it is stored.
    public static func stored(_ centimeters: ClosedRange<Int>) -> String {
        centimeters.lowerBound == centimeters.upperBound
            ? "\(centimeters.lowerBound)"
            : "\(centimeters.lowerBound)-\(centimeters.upperBound)"
    }

    /// The centimeters of a stored body height, a measure of a sheet or a size word; `nil` when it says no height.
    public static func centimeters(of value: String) -> ClosedRange<Int>? {
        if let meters = CharacterHeight.range(from: value) { return centimeters(meters) }
        return CreatureSize(named: value)?.centimeters
    }

    private static func centimeters(_ meters: ClosedRange<Double>) -> ClosedRange<Int> {
        Int((meters.lowerBound * 100).rounded())...Int((meters.upperBound * 100).rounded())
    }

    /// The stored value as the editor shows it in `unit`; a value that says no height as it is.
    public static func text(_ value: String, unit: BodyHeightUnit) -> String {
        guard let range = centimeters(of: value) else { return value }
        switch unit {
        case .metric:
            return stored(range)
        case .imperial:
            let low = feetAndInches(range.lowerBound)
            return range.lowerBound == range.upperBound ? low : "\(low)-\(feetAndInches(range.upperBound))"
        }
    }

    private static func feetAndInches(_ centimeters: Int) -> String {
        let inches = Int((Double(centimeters) / centimetersPerInch).rounded())
        return "\(inches / 12)'\(inches % 12)\""
    }

    /// What was typed in `unit`, as it is stored. A unit that is typed wins over `unit`. Nothing typed is the standard;
    /// `nil` when the text says no height.
    public static func stored(typed: String, unit: BodyHeightUnit) -> String? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return standard }
        if unit == .imperial, CreatureSize(named: text) == nil, !CharacterHeight.hasMetricUnit(text) {
            return CharacterHeight.imperialRange(from: text).map { stored(centimeters($0)) }
        }
        return centimeters(of: text).map { stored($0) }
    }
}
