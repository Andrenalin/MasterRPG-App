// @copyright André Trettin

import Foundation

/// Finds tables in the paragraphs of an adventure.
///
/// The text of a table has lost its grid, what is left is the numbers in front of the rows: a die
/// result or a range of results ("1-12: gut. 13-20: schlecht"), or the running number of a list
/// ("1 Abbas Fuluj … 2 Abdullah Faris …"). Three signs, strongest first:
/// 1. two or more ranges with a colon in one paragraph, or in consecutive paragraphs that start with one;
/// 2. numbers 1, 2, 3, 4 … counting up inside one paragraph, each in front of a capital letter;
/// 3. consecutive paragraphs that start with a number, when a die, "Tabelle" or "Zufall" is named
///    in the paragraph before or in the title ("1. …" with a full stop is a list of steps, and is
///    only a table with such a hint).
enum AdventureTableRules {
    /// Rows a run of numbered paragraphs needs without a hint.
    static let minimumRows = 3
    /// Rows with a hint.
    static let minimumHintedRows = 2
    /// Numbers counting up inside one paragraph that make it a table.
    static let minimumIndexRun = 4
    /// Ranges with a colon in one paragraph that make it a table.
    static let minimumRanges = 2

    /// The paragraph starts with a number or a range of numbers, and has text after it.
    struct Row: Equatable {
        var low: Int
        var high: Int
        /// "1." and "1)" count a list; "1 ", "1:" and "1-4:" a table row.
        var isNumberedList: Bool
        var isRange: Bool
    }

    static func row(of text: String) -> Row? {
        guard let match = text.prefixMatch(of: /\s*(\d{1,3})(?:\s?[–-]\s?(\d{1,3}))?([.):]?)(?=\s)\s*(.*)/.dotMatchesNewlines()) else { return nil }
        let rest = String(match.4)
        guard rest.filter(\.isLetter).count >= 3, let low = Int(match.1) else { return nil }
        let high = match.2.flatMap { Int($0) } ?? low
        guard high >= low else { return nil }
        return Row(low: low, high: high, isNumberedList: match.3 == "." || match.3 == ")", isRange: match.2 != nil)
    }

    /// "1-12:" or "13-20:" with a colon: a die range, not a span of years or pages.
    static func rangeCount(in text: String) -> Int {
        text.matches(of: /\d{1,3}\s?[–-]\s?\d{1,3}\s?:/).count { !isPreceded(in: text, at: $0.range.lowerBound, by: { $0.isNumber || "/.,".contains($0) }) }
    }

    /// The character before `index` is one of those `isAny` accepts. (Regular expressions here have no lookbehind.)
    private static func isPreceded(in text: String, at index: String.Index, by isAny: (Character) -> Bool) -> Bool {
        guard index > text.startIndex else { return false }
        return isAny(text[text.index(before: index)])
    }

    /// The longest run of numbers 1, 2, 3 … that count up inside the text, each in front of a capital letter.
    static func indexRun(in text: String) -> Int {
        var expected = 1
        var longest = 0
        var run = 0
        for match in text.matches(of: /(\d{1,3})(?=\s+\p{Lu})/) {
            guard !isPreceded(in: text, at: match.range.lowerBound, by: { $0.isNumber || "/.,-–+".contains($0) }),
                  let value = Int(match.1) else { continue }
            if value == expected {
                run += 1
                expected += 1
                longest = max(longest, run)
            } else if value == 1 {
                run = 1
                expected = 2
            }
        }
        return longest
    }

    /// A die ("W20", "2W6", "D20") or a word that says "table" is named.
    static func hasHint(_ text: String) -> Bool {
        let hasDie = text.matches(of: /\d{0,2}[WwDd]\d{1,3}(?![\p{L}\d])/).contains { !isPreceded(in: text, at: $0.range.lowerBound, by: { $0.isLetter || $0.isNumber }) }
        return hasDie || hintWords.contains { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    private static let hintWords = ["tabelle", "zufall", "generator", "würfel", "wurf", "ergebnis", "random table", "table"]

    struct Mark: Equatable {
        var confidence: Double
        var evidence: String
    }

    /// The paragraphs that are a table, with the reason. `hints` says for each paragraph whether
    /// the title of its section or the paragraph before names a die or a table.
    static func marks(in paragraphs: [String], hints: [Bool]) -> [Int: Mark] {
        var marks: [Int: Mark] = [:]
        for (index, text) in paragraphs.enumerated() {
            let ranges = rangeCount(in: text)
            if ranges >= minimumRanges {
                marks[index] = Mark(confidence: 0.85, evidence: "\(ranges) ranges with a colon")
            } else if indexRun(in: text) >= minimumIndexRun {
                marks[index] = Mark(confidence: 0.8, evidence: "numbers 1…\(indexRun(in: text)) counting up")
            }
        }
        // Consecutive paragraphs that start with a number.
        var index = 0
        while index < paragraphs.count {
            guard let first = row(of: paragraphs[index]) else {
                index += 1
                continue
            }
            var end = index
            var hinted = hints[index] || (index > 0 && hasHint(paragraphs[index - 1]) && paragraphs[index - 1].count <= 80)
            var ranges = first.isRange ? 1 : 0
            var lists = first.isNumberedList ? 1 : 0
            var cursor = index + 1
            while cursor < paragraphs.count, let next = row(of: paragraphs[cursor]), next.low >= (row(of: paragraphs[cursor - 1])?.low ?? 0) {
                hinted = hinted || hints[cursor]
                if next.isRange { ranges += 1 }
                if next.isNumberedList { lists += 1 }
                end = cursor
                cursor += 1
            }
            let count = end - index + 1
            let isTable: Bool
            let evidence: String
            let confidence: Double
            if ranges >= minimumHintedRows, ranges * 2 >= count {
                (isTable, evidence, confidence) = (true, "\(count) rows start with a range", 0.85)
            } else if hinted, count >= minimumHintedRows {
                (isTable, evidence, confidence) = (true, "\(count) numbered rows, a die or table is named", 0.8)
            } else if count >= minimumRows, lists * 2 < count {
                (isTable, evidence, confidence) = (true, "\(count) numbered rows", 0.6)
            } else {
                (isTable, evidence, confidence) = (false, "", 0)
            }
            if isTable {
                for paragraph in index...end where marks[paragraph] == nil {
                    marks[paragraph] = Mark(confidence: confidence, evidence: evidence)
                }
            }
            index = end + 1
        }
        return marks
    }
}
