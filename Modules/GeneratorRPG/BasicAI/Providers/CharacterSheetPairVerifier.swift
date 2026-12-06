// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation

/// A value of a character sheet with the label the sheet gives it, as the sheet writes both.
public struct CharacterSheetPair: Sendable, Equatable {
    public let label: String
    public let value: String
    public let page: Int
    /// The table the pair is a row of (the table's first header); empty for a pair outside any table.
    public let table: String
    /// Where the label stands on its page (left edge, middle of the line; PDF orientation, y
    /// grows upwards); `nil` for a table's row and where it is unknown. The order of the entries
    /// uses it. Two pairs are equal when they say the same, wherever they stand.
    public let origin: CGPoint?

    public init(label: String, value: String, page: Int, table: String = "", origin: CGPoint? = nil) {
        self.label = label
        self.value = value
        self.page = page
        self.table = table
        self.origin = origin
    }

    public static func == (a: CharacterSheetPair, b: CharacterSheetPair) -> Bool {
        a.label == b.label && a.value == b.value && a.page == b.page && a.table == b.table
    }
}

/// One line the model answered, before it is checked.
struct CharacterSheetPairLine: Equatable {
    let label: String
    let value: String
}

/// The model's answer: one `label | value` line per value.
enum CharacterSheetPairFormat {
    static let layout = "label | value"

    /// The lines of `text`, at most `limit`. A line without a separator, a separator-only line
    /// and a markdown table rule have no pair; bullets, numbering and outer pipes are removed;
    /// when a line has more than one separator the first part is the label and the rest the value.
    static func lines(from text: String, limit: Int) -> [CharacterSheetPairLine] {
        var result: [CharacterSheetPairLine] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            line = line.replacing(#/^(?:[-*•]\s+|\d+[.)]\s+)/#, with: "")
            if line.hasPrefix("|"), line.hasSuffix("|"), line.count > 1 {
                line = String(line.dropFirst().dropLast())
            }
            // A line without a pipe may still be `label: value`.
            if !line.contains("|"), let colon = line.firstIndex(of: ":") {
                line = line[..<colon] + "|" + line[line.index(after: colon)...]
            }
            let parts = line.split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "*_`\"'"))) }
            guard parts.count >= 2 else { continue }
            let value = parts.dropFirst().filter { !$0.isEmpty }.joined(separator: " | ")
            guard !parts[0].isEmpty, !value.isEmpty, !parts[0].allSatisfy({ $0 == "-" || $0 == ":" }) else { continue }
            result.append(CharacterSheetPairLine(label: parts[0], value: value))
            if result.count >= limit { break }
        }
        return result
    }
}

/// What the model read from a sheet is only kept when the sheet backs it: label and value are
/// words of the page, a value is not a printed caption, and nothing is kept twice. The checks
/// are code, the model can not talk its way past them.
enum CharacterSheetPairVerifier {
    enum Rejection: String, Sendable, CaseIterable {
        case labelNotOnSheet
        case valueNotOnSheet
        case placeholderValue
        case formulaCaption
        case valueIsLabel
        case duplicate
        case tooLong
    }

    struct Rejected: Equatable {
        let label: String
        let value: String
        let reason: Rejection
    }

    static let maximumLabelLength = 60
    static let maximumValueLength = 200

    /// The kept pairs of `lines`, in order, and the lines that were not kept with their reason.
    /// `seenLabels` are the folded labels kept before (other windows, other pages): a label is
    /// only kept once per sheet.
    static func verified(
        _ lines: [CharacterSheetPairLine],
        pageText: String,
        page: Int,
        seenLabels: Set<String> = []
    ) -> (pairs: [CharacterSheetPair], rejected: [Rejected]) {
        let sheet = folded(pageText)
        let labelsOfAnswer = Set(lines.map { folded(trimmedLabel($0.label)) })
        var seen = seenLabels
        var pairs: [CharacterSheetPair] = []
        var rejected: [Rejected] = []

        for line in lines {
            let label = trimmedLabel(line.label)
            let value = line.value.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
            func reject(_ reason: Rejection) { rejected.append(Rejected(label: label, value: value, reason: reason)) }

            guard label.count <= maximumLabelLength, value.count <= maximumValueLength else { reject(.tooLong); continue }
            let foldedLabel = folded(label)
            guard !foldedLabel.isEmpty, label.contains(where: \.isLetter), isOnSheet(foldedLabel, in: sheet, isValue: true) else {
                reject(.labelNotOnSheet)
                continue
            }
            guard !isPlaceholder(value) else { reject(.placeholderValue); continue }
            let foldedValue = folded(value)
            guard isOnSheet(foldedValue, in: sheet, isValue: true) else { reject(.valueNotOnSheet); continue }
            guard !looksLikeFormulaCaption(value) else { reject(.formulaCaption); continue }
            let valueWithoutColon = foldedValue.hasSuffix(":") ? String(foldedValue.dropLast()) : foldedValue
            if foldedValue.hasSuffix(":") || valueWithoutColon == foldedLabel || labelsOfAnswer.contains(valueWithoutColon) {
                reject(.valueIsLabel)
                continue
            }
            guard seen.insert(foldedLabel).inserted else { reject(.duplicate); continue }
            pairs.append(CharacterSheetPair(label: label, value: value, page: page))
        }
        return (pairs, rejected)
    }

    // MARK: - Pieces

    /// The label without a trailing colon.
    static func trimmedLabel(_ label: String) -> String {
        var result = label.trimmingCharacters(in: .whitespaces)
        while let last = result.last, ":=".contains(last) || last == " " { result.removeLast() }
        return result.trimmingCharacters(in: .whitespaces)
    }

    /// `text` without case, accents and width, a decimal comma as a point, whitespace collapsed.
    static func folded(_ text: String) -> String {
        var result = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        result = result.replacing(#/(\d),(\d)/#) { "\($0.output.1).\($0.output.2)" }
        return result.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Whether `needle` stands in `sheet` as whole words: not inside a longer word or number
    /// (`1` is not in `14`, `3.2` is not in `3.269`, `Mensch` is not in `Menschen`).
    static func isOnSheet(_ needle: String, in sheet: String, isValue: Bool) -> Bool {
        guard !needle.isEmpty else { return false }
        var start = sheet.startIndex
        while let range = sheet.range(of: needle, range: start..<sheet.endIndex) {
            let before = range.lowerBound > sheet.startIndex ? sheet[sheet.index(before: range.lowerBound)] : nil
            let after = range.upperBound < sheet.endIndex ? sheet[range.upperBound] : nil
            let beforeOk = before.map { !$0.isLetter && !$0.isNumber && !(needle.first?.isNumber == true && ".,".contains($0)) } ?? true
            let afterOk = after.map { !$0.isLetter && !$0.isNumber && !(needle.last?.isNumber == true && ".,".contains($0) && isDigit(after: range.upperBound, in: sheet)) } ?? true
            if beforeOk && afterOk { return true }
            start = sheet.index(after: range.lowerBound)
        }
        return false
    }

    private static func isDigit(after index: String.Index, in text: String) -> Bool {
        let next = text.index(after: index)
        return next < text.endIndex && text[next].isNumber
    }

    static func isPlaceholder(_ value: String) -> Bool {
        let folded = folded(value)
        return folded.isEmpty
            || folded.allSatisfy { "-–—_.?/".contains($0) }
            || ["none", "n/a", "na", "no", "null", "nil", "leer", "empty", "keine", "kein"].contains(folded)
    }

    /// A printed formula such as `KÖR+HÄ+PA`, `(AGI/2)+1` or `GEI+GE-PA`: the caption under a
    /// box, not what is in the box.
    static func looksLikeFormulaCaption(_ value: String) -> Bool {
        let text = value.trimmingCharacters(in: .whitespaces)
        if text.wholeMatch(of: #/\(\s*[A-ZÄÖÜ]{2,}\s*\/\s*\d+\s*\)\s*[+\-]\s*\d+/#) != nil { return true }
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZÄÖÜ0123456789()+-/* ")
        guard text.allSatisfy(allowed.contains), text.contains(where: { "+-/*".contains($0) }) else { return false }
        let letterRuns = text.split(whereSeparator: { !$0.isLetter }).count
        return letterRuns >= 2
    }
}

#endif
