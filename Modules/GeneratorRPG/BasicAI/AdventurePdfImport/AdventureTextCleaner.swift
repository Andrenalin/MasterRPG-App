// @copyright André Trettin

import Foundation

/// Cleans the text of single lines read from an adventure PDF and joins lines to paragraphs.
///
/// A PDF stores glyphs, not text, so what PDFKit returns carries the typesetting along: object
/// replacement characters for pictures, soft hyphens, ligature glyphs, symbol fonts that map their
/// bullets into the private use area, words broken at the end of a line, titles set with a space
/// between the letters. This turns that back into text a reader would type.
enum AdventureTextCleaner {

    // MARK: - One line

    struct CleanedLine: Equatable {
        var text: String
        /// Characters of a symbol font (private use area) that were removed. A page that has many
        /// of them was probably read with a wrong font encoding.
        var privateUseCount = 0
        /// Characters PDFKit could not map to Unicode (U+FFFD). They stay out of the text.
        var replacementCount = 0
    }

    static func cleaned(_ line: String) -> CleanedLine {
        var result = CleanedLine(text: "")
        var text = ""
        text.reserveCapacity(line.count)
        for scalar in line.unicodeScalars {
            switch scalar.value {
            case 0xFFFC, 0x00AD, 0x200B...0x200F, 0x2060, 0xFEFF, 0x202A...0x202E:
                continue
            case 0xFFFD:
                result.replacementCount += 1
            case 0xE000...0xF8FF:
                result.privateUseCount += 1
                // The bullet of a symbol font stays a bullet.
                if text.allSatisfy(\.isWhitespace) { text.append("•") }
            case 0xFB00...0xFB06:
                text.append(ligatures[scalar.value] ?? "")
            case 0x00A0, 0x2000...0x200A, 0x202F, 0x205F, 0x3000, 0x0009:
                text.append(" ")
            case 0x0000...0x001F, 0x007F...0x009F:
                text.append(" ")
            default:
                text.unicodeScalars.append(scalar)
            }
        }
        text = collapsedLetterSpacing(text)
        text = collapsedLeaders(text)
        result.text = text.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        return result
    }

    private static let ligatures: [UInt32: String] = [
        0xFB00: "ff", 0xFB01: "fi", 0xFB02: "fl", 0xFB03: "ffi", 0xFB04: "ffl", 0xFB05: "st", 0xFB06: "st"
    ]

    /// "D A S  A B E N T E U E R" becomes "DAS ABENTEUER": a title set with a space between its
    /// letters, where a longer gap marks the words. Left alone when no gap tells where a word ends.
    private static func collapsedLetterSpacing(_ text: String) -> String {
        let pieces = text.split(separator: " ", omittingEmptySubsequences: false)
        let tokens = pieces.filter { !$0.isEmpty }
        guard tokens.count >= 5,
              Double(tokens.count { $0.count == 1 }) / Double(tokens.count) >= 0.8,
              pieces.contains(where: \.isEmpty) else {
            return text
        }
        var result = ""
        var previousWasGap = false
        for piece in pieces {
            if piece.isEmpty {
                if !previousWasGap, !result.isEmpty { result.append(" ") }
                previousWasGap = true
            } else {
                result.append(contentsOf: piece)
                previousWasGap = false
            }
        }
        return result
    }

    /// Table of contents leaders ("Pirat ......46") become one space.
    private static func collapsedLeaders(_ text: String) -> String {
        text.replacing(#/[.·•…_]{3,}/#, with: " ")
    }

    // MARK: - Joining lines

    /// `previous` and `next` as one text. A word broken at the end of the line is whole again:
    /// "Werk-" + "bänken" is "Werkbänken", "Fallen-" + "Schriftrolle" keeps its hyphen
    /// ("Fallen-Schriftrolle"), "Kultur-" + "und Klassen" is "Kultur- und Klassen".
    static func joined(_ previous: String, _ next: String) -> String {
        guard !previous.isEmpty else { return next }
        guard !next.isEmpty else { return previous }
        guard let last = previous.last, hyphens.contains(last),
              previous.dropLast().last?.isLetter == true,
              let first = next.first else {
            return previous + " " + next
        }
        let stem = String(previous.dropLast())
        if first.isLowercase {
            let firstWord = next.prefix { $0.isLetter }.lowercased()
            return conjunctions.contains(firstWord) ? previous + " " + next : stem + next
        }
        if first.isLetter || first.isNumber {
            // The hyphen stays: the line break fell in a compound written with one.
            return stem + "-" + next
        }
        return previous + " " + next
    }

    /// `joined(_:_:)` when the line broke behind the hyphen of a word; `nil` for lines that go together in another way.
    static func joinedAtHyphen(_ previous: String, _ next: String) -> String? {
        guard let last = previous.last, hyphens.contains(last), previous.dropLast().last?.isLetter == true,
              let first = next.first, first.isLetter || first.isNumber else { return nil }
        return joined(previous, next)
    }

    private static let hyphens: Set<Character> = ["-", "\u{2010}", "\u{2011}"]

    /// A word after a suspended hyphen ("Kultur- und Klassenbonus").
    static let conjunctions: Set<String> = ["und", "oder", "bzw", "sowie", "als", "and", "or", "to", "bis"]

    // MARK: - Sentences

    /// The text ends a sentence: a full stop, question or exclamation mark, a colon or semicolon
    /// (a list follows), or such a mark inside closing quotes or brackets.
    static func endsSentence(_ text: String) -> Bool {
        var index = text.endIndex
        while index > text.startIndex {
            index = text.index(before: index)
            let character = text[index]
            if closers.contains(character) { continue }
            return terminators.contains(character)
        }
        return false
    }

    private static let terminators: Set<Character> = [".", "!", "?", "…", ":", ";"]
    private static let closers: Set<Character> = ["\"", "'", "“", "”", "„", "«", "»", "‘", "’", "›", "‹", ")", "]", "*"]

    /// The text starts like a continuation of the text before it: a lowercase letter, or a comma
    /// or closing bracket, which no sentence starts with.
    static func startsLowercase(_ text: String) -> Bool {
        guard let first = text.first else { return false }
        if continuingPunctuation.contains(first) { return true }
        guard let letter = text.first(where: { $0.isLetter || $0.isNumber }) else { return false }
        return letter.isLowercase
    }

    private static let continuingPunctuation: Set<Character> = [",", ";", ")", "]", "”", "’", "…"]

    /// A page number: "12", "Seite 12", "- 12 -", "12 / 40".
    static func isPageNumber(_ text: String) -> Bool {
        text.wholeMatch(of: #/\s*[-–—]?\s*(?:(?:Seite|Page|S\.|p\.)\s*)?\d{1,4}\s*(?:(?:\/|von|of)\s*\d{1,4})?\s*[-–—]?\s*/#.ignoresCase()) != nil
    }

    // MARK: - Letters

    /// How often each letter and digit occurs, folded to lowercase. Ligatures, hyphens, spaces and
    /// line breaks do not count, so the same text read two ways (as PDFKit's page string, and as lines
    /// joined to paragraphs) gives the same counts.
    static func letterCounts(_ text: String) -> [Character: Int] {
        var counts: [Character: Int] = [:]
        for scalar in cleaned(text).text.unicodeScalars where scalar.properties.isAlphabetic || scalar.properties.numericType != nil {
            for character in String(scalar).lowercased() {
                counts[character, default: 0] += 1
            }
        }
        return counts
    }
}
