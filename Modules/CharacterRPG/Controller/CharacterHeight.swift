// @copyright André Trettin

import Foundation

/// A character's real-world height, read from a value entry named Height. Pure, so it is
/// unit-testable without a game.
public enum CharacterHeight {
    /// Entry names that hold the height, compared case-insensitively by their visible text.
    /// "Size", "Size Category" and "Größenkategorie" hold a size category word (Large, Huge, …)
    /// instead of a measure; the pin height mapping table reads those.
    public static let entryNames = [
        "Height", "Body Height", "Größe", "Körpergröße", "Taille", "Altura", "Altezza",
        "Size", "Size Category", "Größenkategorie"
    ]

    /// A bare number above this is read as centimeters, otherwise as meters: a sheet that says 175
    /// or 1.75 means the same person.
    private static let centimeterThreshold = 10.0
    /// Plausible range in meters; anything outside is a typo or another stat.
    private static let validRange = 0.05...300.0

    /// The height in meters of an entry value such as "1.75", "1,75 m", "175 cm", "175",
    /// "125-135 cm" (a range reads as its middle) or "5'10\"" (feet and inches), or `nil` when it
    /// holds no plausible height.
    public static func meters(from value: String) -> Double? {
        range(from: value).map { ($0.lowerBound + $0.upperBound) / 2 }
    }

    /// The heights in meters an entry value spans: "155-210 cm" is 1.55...2.1, and a single
    /// value such as "1.75 m" is a range of one (`1.75...1.75`). A pin picks a random height in a
    /// range, see `PinHeightScale`. `nil` when the value holds no plausible height.
    public static func range(from value: String) -> ClosedRange<Double>? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else { return nil }
        if let imperial = imperialMeters(from: text) {
            return validRange.contains(imperial) ? imperial...imperial : nil
        }
        guard let number = leadingNumber(in: text) else { return nil }
        let unit = text.dropFirst(number.length).trimmingCharacters(in: .whitespaces)
        let divisor: Double = if unit.hasPrefix("cm") {
            100
        } else if unit.hasPrefix("mm") {
            1000
        } else if unit.hasPrefix("m") {
            1
        } else if (number.low + number.high) / 2 > centimeterThreshold {
            100
        } else {
            1
        }
        let low = number.low / divisor
        let high = number.high / divisor
        guard validRange.contains(low), validRange.contains(high) else { return nil }
        return low...high
    }

    /// "5'10\"" and "5 ft 10 in" as meters.
    private static func imperialMeters(from text: String) -> Double? {
        guard text.contains("'") || text.contains("ft") || text.contains("feet") else { return nil }
        let numbers = text.split(whereSeparator: { !($0.isASCII && $0.isNumber) && $0 != "." }).compactMap { Double($0) }
        guard let feet = numbers.first else { return nil }
        let inches = numbers.dropFirst().first ?? 0
        return (feet * 12 + inches) * 0.0254
    }

    /// The number the text starts with. A range ("125-135", "125 to 135", "125 bis 135") gives
    /// both ends, smaller first, and `length` covers the whole range, so the unit follows it.
    private static func leadingNumber(in text: String) -> (low: Double, high: Double, length: Int)? {
        guard let first = number(in: text, from: text.startIndex) else { return nil }
        var end = first.end
        var other = first.value
        var cursor = end
        while cursor < text.endIndex, text[cursor] == " " { cursor = text.index(after: cursor) }
        for separator in ["-", "\u{2013}", "\u{2014}", "to", "bis"] where text[cursor...].hasPrefix(separator) {
            var next = text.index(cursor, offsetBy: separator.count)
            while next < text.endIndex, text[next] == " " { next = text.index(after: next) }
            if let second = number(in: text, from: next) {
                other = second.value
                end = second.end
            }
            break
        }
        return (min(first.value, other), max(first.value, other), text.distance(from: text.startIndex, to: end))
    }

    private static func number(in text: String, from start: String.Index) -> (value: Double, end: String.Index)? {
        var index = start
        var digits = ""
        while index < text.endIndex {
            let character = text[index]
            if character.isASCII && character.isNumber {
                digits.append(character)
            } else if character == "." || character == ",", !digits.contains("."), !digits.isEmpty {
                digits.append(".")
            } else {
                break
            }
            index = text.index(after: index)
        }
        guard let value = Double(digits) else { return nil }
        return (value, index)
    }
}
