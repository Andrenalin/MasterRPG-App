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

    /// `centimeters` as the feet and inches fields show them, rounded to whole inches.
    public static func feetAndInches(_ centimeters: Int) -> (feet: Int, inches: Int) {
        let inches = Int((Double(centimeters) / centimetersPerInch).rounded())
        return (inches / 12, inches % 12)
    }

    /// The centimeters of typed feet and inches; an empty field counts as zero, `nil` when both are empty.
    public static func centimeters(feet: Int?, inches: Int?) -> Int? {
        guard feet != nil || inches != nil else { return nil }
        return Int((Double((feet ?? 0) * 12 + (inches ?? 0)) * centimetersPerInch).rounded())
    }
}
