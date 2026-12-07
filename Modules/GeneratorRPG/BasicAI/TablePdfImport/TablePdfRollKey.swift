// @copyright André Trettin

import Foundation

/// The roll a row of a dice table is for: `7`, `1-5`, `13–20`. A key is the whole text of a word.
enum TablePdfRollKey {
    static let dashes = "-–—−‑"

    /// The rolls of `text`, or `nil` when it is no key. At most three digits, the high end at least the low end.
    static func range(of text: String) -> ClosedRange<Int>? {
        let text = text.trimmingCharacters(in: .whitespaces)
        if let single = text.wholeMatch(of: #/\d{1,3}/#), let value = Int(single.output) { return value...value }
        guard let match = text.wholeMatch(of: #/(\d{1,3})[-–—−‑](\d{1,3})/#),
              let low = Int(match.1), let high = Int(match.2), high >= low else { return nil }
        return low...high
    }

    /// The text of a key as the table prints it, rolls with a plain hyphen: `13–20` is `13-20`.
    static func text(of range: ClosedRange<Int>) -> String {
        range.lowerBound == range.upperBound ? "\(range.lowerBound)" : "\(range.lowerBound)-\(range.upperBound)"
    }

    /// A die in the header of a key column: `W20`, `5W20`, `D6`, `2d10`, `W100`. The notation the Dice module reads.
    static func isDie(_ text: String) -> Bool {
        text.wholeMatch(of: #/\d{0,2}[WwDd]\d{1,3}/#) != nil
    }
}
