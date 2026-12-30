// @copyright André Trettin

import Foundation

/// A character's real-world height, read from its body height (`ValueModel.bodyHeight`). Pure,
/// so it is unit-testable without a game.
public enum CharacterHeight {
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
        let text = normalized(value)
        guard !text.isEmpty else { return nil }
        if isImperial(text) {
            return imperialRange(from: text)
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

    /// Lowercased, with the quote marks the keyboard's smart punctuation types as the plain ones.
    private static func normalized(_ value: String) -> String {
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for mark in ["\u{2018}", "\u{2019}", "\u{2032}"] { text = text.replacingOccurrences(of: mark, with: "'") }
        for mark in ["\u{201C}", "\u{201D}", "\u{2033}", "''"] { text = text.replacingOccurrences(of: mark, with: "\"") }
        // German feet and inches.
        for unit in ["fuß", "fuss"] { text = text.replacingOccurrences(of: unit, with: "ft") }
        text = text.replacing(#/(\d)\s*zoll\b/#) { "\($0.output.1) in" }
        // "1m80" is 1.80 m.
        text = text.replacing(#/(\d+)\s*m\s*(\d{2})(?!\d)/#) { "\($0.output.1).\($0.output.2) m" }
        return text
    }

    private static func hasFeet(_ text: String) -> Bool {
        text.contains("'") || text.contains("ft") || text.contains("feet") || text.contains("foot")
    }

    private static func isImperial(_ text: String) -> Bool {
        hasFeet(text) || text.contains("\"") || text.contains(#/\d\s*in(ch|ches)?\b/#)
    }

    /// Whether the text names a metric unit after a number.
    static func hasMetricUnit(_ value: String) -> Bool {
        normalized(value).contains(#/\d\s*(cm|mm|m)\b/#)
    }

    /// Feet and inches ("5'10\"", "5 ft 10 in", "4'7\"-6'11\"") as meters. A bare number is feet when another part names
    /// feet or it is small enough to be feet, otherwise inches; two bare numbers are feet and inches.
    static func imperialRange(from value: String) -> ClosedRange<Double>? {
        let text = normalized(value)
        let parts = text
            .replacingOccurrences(of: " to ", with: "-")
            .replacingOccurrences(of: " bis ", with: "-")
            .split(whereSeparator: { "-\u{2013}\u{2014}".contains($0) })
            .map(String.init)
        // The dash of "5-foot-10" separates no range.
        let isRange = parts.allSatisfy { $0.contains(where: \.isNumber) }
        let feetNamed = hasFeet(text)
        let inches = (isRange ? parts : [text]).compactMap { inches(of: $0, feetNamed: feetNamed) }
        guard inches.count == (isRange ? parts.count : 1), let low = inches.min(), let high = inches.max() else { return nil }
        let meters = (low * 0.0254)...(high * 0.0254)
        guard validRange.contains(meters.lowerBound), validRange.contains(meters.upperBound) else { return nil }
        return meters
    }

    /// The largest bare number that is read as feet.
    private static let largestBareFeet = 30.0

    private static func inches(of part: String, feetNamed: Bool) -> Double? {
        let numbers = part.replacingOccurrences(of: ",", with: ".")
            .split(whereSeparator: { !($0.isASCII && $0.isNumber) && $0 != "." })
            .compactMap { Double($0) }
        guard let first = numbers.first else { return nil }
        if numbers.count > 1 { return first * 12 + numbers[1] }
        if hasFeet(part) { return first * 12 }
        if isImperial(part) { return first }
        return feetNamed || first <= largestBareFeet ? first * 12 : first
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
