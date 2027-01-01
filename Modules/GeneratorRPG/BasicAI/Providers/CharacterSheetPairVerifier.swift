// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreRPG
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
    /// For a sheet set as a ruled grid (`CharacterSheetGridReader`): the title of the section the
    /// pair stands in, empty outside any section. `nil` for every other sheet.
    public let section: String?

    public init(label: String, value: String, page: Int, table: String = "", origin: CGPoint? = nil, section: String? = nil) {
        self.label = label
        self.value = value
        self.page = page
        self.table = table
        self.origin = origin
        self.section = section
    }

    public static func == (a: CharacterSheetPair, b: CharacterSheetPair) -> Bool {
        a.label == b.label && a.value == b.value && a.page == b.page && a.table == b.table && a.section == b.section
    }
}

/// Small checks on the text of a sheet that the reader and the later phases share.
enum CharacterSheetPairVerifier {
    /// The label without a trailing colon.
    static func trimmedLabel(_ label: String) -> String {
        var result = label.trimmingCharacters(in: .whitespaces)
        while let last = result.last, ":=".contains(last) || last == " " { result.removeLast() }
        return result.trimmingCharacters(in: .whitespaces)
    }

    /// `text` without case, accents and width, a decimal comma as a point, whitespace collapsed.
    static func folded(_ text: String) -> String {
        var result = text.widthFoldedKey
        result = result.replacing(#/(\d),(\d)/#) { "\($0.output.1).\($0.output.2)" }
        return result.split(whereSeparator: \.isWhitespace).joined(separator: " ")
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
