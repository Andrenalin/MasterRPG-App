// @copyright André Trettin

import CoreGraphics
import Foundation

/// Joins the parts of a table the page cut, orders the rows, and checks them against the die.
///
/// A dice table is right when its rows cover every roll of its die once: `W20` gives 1…20, `5W20`
/// gives 5…100. The rows are put in the order of their rolls; a roll that no row has, two rows for
/// one roll, a roll the die cannot give and a table that stops short of its die are reported, not
/// repaired: the table is made from what the PDF says.
enum TablePdfValidator {
    /// Sides of the dice a table without a printed die may be taken for.
    static let standardSides: Set<Int> = [2, 3, 4, 6, 8, 10, 12, 20, 100]
    /// A table without a die needs this many rows.
    static let minimumUndiedRows = 5
    /// The results of a table without a die are short: a numbered list of paragraphs is not a table.
    static let maximumUndiedAverageLength = 40
    static let maximumUndiedLength = 100

    static func tables(from drafts: [TablePdfDraft]) -> [PdfExtractedTable] {
        merged(drafts).compactMap(table(from:))
    }

    // MARK: - Joining

    /// A table that goes on in the next column or on the next page is one table: its first roll comes right
    /// after the last roll of the table before, and it has no die or header of its own, or the same ones.
    static func merged(_ drafts: [TablePdfDraft]) -> [TablePdfDraft] {
        var result = drafts
        // The last part of each table: a further part goes on from where that one stands, not the first one.
        var tails = drafts
        var changed = true
        while changed {
            changed = false
            outer: for base in result.indices {
                for other in result.indices where other != base && continues(result[other], after: result[base], endingWith: tails[base]) {
                    var joined = result[base]
                    joined.rows += result[other].rows
                    joined.bounds = joined.bounds.union(result[other].bounds)
                    if joined.title == nil { joined.title = result[other].title }
                    if joined.header == nil { joined.header = result[other].header }
                    if joined.die == nil { joined.die = result[other].die }
                    if joined.caption == nil { joined.caption = result[other].caption }
                    result[base] = joined
                    tails[base] = tails[other]
                    result.remove(at: other)
                    tails.remove(at: other)
                    changed = true
                    break outer
                }
            }
        }
        return result
    }

    private static func continues(_ draft: TablePdfDraft, after base: TablePdfDraft, endingWith tail: TablePdfDraft) -> Bool {
        guard let last = base.rows.last?.range, let first = draft.rows.first?.range, first.lowerBound == last.upperBound + 1 else { return false }
        guard draft.die == nil || draft.die == base.die, draft.header == nil || draft.header == base.header else { return false }
        // A table that already has every roll of its die is complete.
        if let die = base.die.flatMap(parse(die:)), last.upperBound >= die.count * die.sides { return false }
        if draft.page == tail.page {
            // The next column of the same table: to the right of it, starting at the same height.
            return draft.bounds.minX >= tail.bounds.maxX - 4 && abs(draft.bounds.maxY - tail.bounds.maxY) < base.bodySize * 4
        }
        // The next page: the table starts at the top and stands where the part before stood, or, after a right column, in a
        // column further left that starts no lower. A part may print the heading of the table again (die and header, or its
        // title): it is the same table when it says the same, and the first roll follows the last one.
        let shift = draft.keyColumn.lowerBound - tail.keyColumn.lowerBound
        let isBackToTheLeft = shift <= -maximumColumnShift && draft.bounds.maxY >= tail.bounds.maxY - base.bodySize * 4
        guard draft.page == tail.page + 1, abs(shift) < maximumColumnShift || isBackToTheLeft else { return false }
        return draft.title == nil || sameHeading(draft.title, base.title) || sameHeading(draft.title, base.header)
    }

    /// The columns of the two pages of one table stand this far apart at most (the margins of left and right pages differ).
    private static let maximumColumnShift: CGFloat = 40

    /// The two headings are the same words, whatever their case ("ZUFALLSBEGEGNUNGEN", "Zufallsbegegnungen").
    private static func sameHeading(_ first: String?, _ second: String?) -> Bool {
        guard let first, let second else { return false }
        return AdventureStatBlockRules.fold(first).trimmingCharacters(in: .whitespaces) == AdventureStatBlockRules.fold(second).trimmingCharacters(in: .whitespaces)
    }

    // MARK: - One table

    static func table(from draft: TablePdfDraft) -> PdfExtractedTable? {
        var rows = draft.rows.map { PdfTableRow(key: TablePdfRollKey.text(of: $0.range), content: clean($0.content), rolls: $0.range) }
        rows = ordered(rows)
        guard rows.count >= 2 else { return nil }

        var issues: [PdfTableIssue] = []
        var die = draft.die
        var expected: ClosedRange<Int>?
        if let printed = draft.die, let parsed = parse(die: printed) {
            expected = parsed.count...(parsed.count * parsed.sides)
        } else if draft.die != nil {
            die = nil
        }
        let lowest = rows.map(\.rolls.lowerBound).min() ?? 0
        let highest = rows.map(\.rolls.upperBound).max() ?? 0

        if expected == nil {
            // No usable die: only a table that covers 1…N of an ordinary die, with several rows, is one.
            guard lowest == 1, standardSides.contains(highest), rows.count >= minimumUndiedRows, gaps(of: rows).isEmpty, overlaps(of: rows).isEmpty else { return nil }
            let lengths = rows.map(\.content.count)
            guard lengths.reduce(0, +) / lengths.count <= maximumUndiedAverageLength, (lengths.max() ?? 0) <= maximumUndiedLength else { return nil }
            die = "d\(highest)"
            expected = 1...highest
            issues.append(.dieInferred)
        }
        guard let expected else { return nil }

        for key in overlaps(of: rows) { issues.append(.overlappingRolls(key)) }
        for gap in gaps(of: rows, within: expected) { issues.append(.missingRolls(gap)) }
        for row in rows where row.rolls.upperBound > expected.upperBound || row.rolls.lowerBound < expected.lowerBound {
            issues.append(.rollsOutsideDie(row.key))
        }
        if highest < expected.upperBound, !issues.contains(where: { if case .missingRolls = $0 { true } else { false } }) {
            issues.append(.incompleteRolls(highest: highest, expected: expected.upperBound))
        }
        for row in rows where row.content.isEmpty { issues.append(.emptyResult(row.key)) }

        let naming = TablePdfNaming.names(title: draft.title ?? (draft.header == nil ? draft.caption : nil), header: draft.header)
        return PdfExtractedTable(name: naming.name, detail: naming.detail, die: die, rows: rows, page: draft.page, issues: issues)
    }

    /// `W20`, `2w10`, `D6` as a count and the sides.
    static func parse(die text: String) -> (count: Int, sides: Int)? {
        guard let match = text.wholeMatch(of: #/(\d{0,2})[WwDd](\d{1,3})/#), let sides = Int(match.2), sides >= 2 else { return nil }
        let count = match.1.isEmpty ? 1 : (Int(match.1) ?? 0)
        return count >= 1 ? (count, sides) : nil
    }

    /// The rows in the order of their rolls; a row twice with the same text is one row.
    static func ordered(_ rows: [PdfTableRow]) -> [PdfTableRow] {
        var seen = Set<String>()
        let unique = rows.filter { seen.insert($0.key + "\u{0}" + $0.content).inserted }
        return unique.enumerated().sorted { first, second in
            (first.element.rolls.lowerBound, first.element.rolls.upperBound, first.offset) < (second.element.rolls.lowerBound, second.element.rolls.upperBound, second.offset)
        }.map(\.element)
    }

    /// Keys of rows whose rolls an earlier row has too.
    static func overlaps(of rows: [PdfTableRow]) -> [String] {
        var keys: [String] = []
        var highest = Int.min
        for row in rows {
            if row.rolls.lowerBound <= highest { keys.append(row.key) }
            highest = max(highest, row.rolls.upperBound)
        }
        return keys
    }

    /// Rolls of `range` (default: from the first to the last roll of the rows) that no row is for.
    static func gaps(of rows: [PdfTableRow], within range: ClosedRange<Int>? = nil) -> [ClosedRange<Int>] {
        guard let first = rows.map(\.rolls.lowerBound).min(), let last = rows.map(\.rolls.upperBound).max() else { return [] }
        let span = range ?? first...last
        var covered = Set<Int>()
        for row in rows { for roll in row.rolls where span.contains(roll) { covered.insert(roll) } }
        var gaps: [ClosedRange<Int>] = []
        var start: Int?
        for roll in span {
            if covered.contains(roll) {
                if let begin = start { gaps.append(begin...(roll - 1)); start = nil }
            } else if start == nil {
                start = roll
            }
        }
        if let begin = start { gaps.append(begin...span.upperBound) }
        return gaps
    }

    /// The text of a result with the spaces and breaks tidied.
    static func clean(_ content: String) -> String {
        content.split(separator: "\n", omittingEmptySubsequences: true).map { line in
            line.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
        }.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

/// The name of a table: its title and the header of its results, written like a name. A PDF prints
/// them in capitals ("BEUTETABELLE A").
enum TablePdfNaming {
    /// Words that stay small inside a name (German and English).
    static let smallWords: Set<String> = [
        "der", "die", "das", "den", "dem", "des", "ein", "eine", "und", "oder", "von", "vom", "zu", "zum", "zur", "auf", "bei",
        "mit", "ohne", "für", "im", "in", "am", "an", "bzw.", "bzw", "the", "of", "and", "or", "for", "with", "to", "at",
    ]
    /// Short words that are words, not abbreviations.
    private static let shortWords: Set<String> = [
        "art", "alt", "ort", "tag", "mut", "age", "sex", "hit", "max", "min", "man", "job", "ego", "aim", "tod", "tor", "rat",
        "elf", "ork", "gut", "bad", "hut", "ruf", "fee", "amt", "gift", "ei",
    ]
    /// Words of this many letters or fewer that are written in capitals stay so (WB, PA, EB1, E).
    static let abbreviationLength = 3

    /// `name` from the title, `detail` from the header; a table with only a header is named after it.
    static func names(title: String?, header: String?) -> (name: String, detail: String) {
        let title = title.map { cased($0) } ?? ""
        let header = header.map { cased($0) } ?? ""
        if title.isEmpty { return (header, "") }
        if header.isEmpty || title.range(of: header, options: [.caseInsensitive, .diacriticInsensitive]) != nil { return (title, "") }
        // A header that is only another table's letter ("T") or a column header such as "Bonus +1 Bonus +2" stays detail.
        return ("\(title): \(header)", header)
    }

    /// `text` with each word capitalized when the PDF printed it in capitals.
    static func cased(_ text: String, abbreviationLength: Int = abbreviationLength, mixedInnerCapitals: Int = 2) -> String {
        let text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let letters = text.filter(\.isLetter)
        guard !letters.isEmpty, letters.allSatisfy({ $0.isUppercase }) else {
            return text.split(separator: " ").enumerated().map { index, word in
                isMixedUp(word: String(word), innerCapitals: mixedInnerCapitals)
                    ? cased(word: word.uppercased(), isFirst: index == 0, abbreviationLength: abbreviationLength)
                    : String(word)
            }.joined(separator: " ")
        }
        var words: [String] = []
        for (index, word) in text.split(separator: " ").map(String.init).enumerated() {
            // The first word of the name and the first after a colon start a phrase.
            words.append(cased(word: word, isFirst: index == 0 || words.last?.hasSuffix(":") == true, abbreviationLength: abbreviationLength))
        }
        return words.joined(separator: " ")
    }

    /// Small capitals come out of a PDF as a mix of both cases ("ZufaLLsEreignisse", "GERüCHTE"): capitals inside a word, at
    /// least `innerCapitals` of them, with a lowercase letter among them.
    private static func isMixedUp(word: String, innerCapitals: Int) -> Bool {
        let letters = Array(word.filter(\.isLetter))
        return letters.dropFirst().filter(\.isUppercase).count >= innerCapitals && letters.contains { $0.isLowercase }
    }

    private static func cased(word: String, isFirst: Bool, abbreviationLength: Int) -> String {
        // A word joined by a hyphen or a slash is cased part by part: "BEMERKEN-MODIFIKATOREN", "LAND/12H".
        if word.contains(where: { $0 == "-" || $0 == "/" }) {
            var result = ""
            var part = ""
            var isFirstPart = isFirst
            for character in word {
                if character == "-" || character == "/" {
                    result += cased(word: part, isFirst: isFirstPart, abbreviationLength: abbreviationLength) + String(character)
                    part = ""
                    isFirstPart = false
                } else {
                    part.append(character)
                }
            }
            return result + cased(word: part, isFirst: isFirstPart, abbreviationLength: abbreviationLength)
        }
        let core = word.filter(\.isLetter)
        if core.isEmpty { return word }
        if smallWords.contains(word.lowercased()) && core.count > 1 {
            return isFirst ? word.prefix(1) + word.dropFirst().lowercased() : word.lowercased()
        }
        // An abbreviation, or a word with a digit (EB1, WN2): as printed.
        let isShortWord = shortWords.contains(core.lowercased())
        if (core.count <= abbreviationLength && !isShortWord) || word.contains(where: \.isNumber) { return word }
        // The first letter stays a capital, the rest is lowercase: "(WILDNIS)" is "(Wildnis)".
        guard let firstLetter = word.firstIndex(where: \.isLetter) else { return word }
        let next = word.index(after: firstLetter)
        return word[..<firstLetter] + word[firstLetter..<next] + word[next...].lowercased()
    }
}
