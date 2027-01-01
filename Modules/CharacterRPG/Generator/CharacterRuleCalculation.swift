// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

/// What a `write` step calculates for an entry of a list, and what a paid choice takes from the money.
enum CharacterRuleCalculation {
    /// The calculation of `expression` for an entry with the lines `lines` (by name in lower case): "{Probe} + ZB" with the
    /// line "Probe: Zaubern" and "ZB: +1" gives "Zaubern + 1". A name that is a line of the entry is its number; every
    /// other name is a value of the Character. `nil` when `expression` is the name of one line, or empty: it is written as
    /// the entry says it.
    static func expression(_ expression: String, lines: [String: String]) -> String? {
        var text = CharacterRuleSheet.cleaned(expression)
        guard !text.isEmpty, lines[text.lowercased()] == nil, text.contains(where: { "+-*/(){}".contains($0) }) else { return nil }
        // "{Probe}" is the value the line names; a line that is not there takes its term with it.
        text = text.replacing(#/\{([^{}]*)\}/#) { match in
            lines[match.1.trimmingCharacters(in: .whitespaces).lowercased()] ?? ""
        }
        text = CharacterRuleSheet.replacingNames(in: text) { name in
            guard let line = lines[name.lowercased()] else { return name }
            return String(number(in: line))
        }
        return tidied(text)
    }

    /// The number a line writes ("+2 (zweihändig)" is 2), 0 without one.
    private static func number(in line: String) -> Int {
        line.firstMatch(of: #/[+\-–−]?\d{1,9}/#).flatMap {
            Int(String($0.0).replacing("–", with: "-").replacing("−", with: "-"))
        } ?? 0
    }

    /// `text` without the signs an empty term or a negative number leaves.
    private static func tidied(_ text: String) -> String {
        text.replacing(#/\+\s*-\s*/#, with: "- ")
            .replacing(#/-\s*-\s*/#, with: "+ ")
            .replacing(#/\+\s*\+\s*/#, with: "+ ")
            .replacing(#/^\s*\+/#, with: "")
            .replacing(#/[+\-*\/]\s*$/#, with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    /// The price of "8GM" (8), "2SM" (0,2) or "1GM 5SM" (1,5) in the coins the money value counts, where a silver coin is a
    /// tenth and a copper coin a hundredth; `nil` for a line without a number.
    static func price(_ line: String) -> Double? {
        let matches = line.matches(of: #/(\d{1,7}(?:[.,]\d{1,2})?)\s*(\p{L}*)/#)
        guard !matches.isEmpty else { return nil }
        return matches.reduce(0) { total, match in
            let amount = Double(String(match.1).replacing(",", with: ".")) ?? 0
            let unit = match.2.lowercased()
            let factor: Double = if ["s", "sm", "sp", "silber", "silver"].contains(unit) {
                0.1
            } else if ["k", "km", "kp", "c", "cp", "kupfer", "copper"].contains(unit) {
                0.01
            } else {
                1
            }
            return total + amount * factor
        }
    }

    /// What is paid in whole coins: a price with smaller coins is rounded up.
    static func cost(_ line: String) -> Int? {
        price(line).map { Int(($0 - 0.000_1).rounded(.up)) }.map { max(0, $0) }
    }
}

#endif
