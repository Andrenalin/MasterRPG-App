// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// How the names of an Adventure made from a PDF are written. A PDF prints titles in capitals or small capitals ("ERDGESCHOSS",
/// "Der TURM vOn Barcamar"); the text layer and the OCR bring those capitals along. A title is written like a name: each word
/// starts with a capital and goes on in lowercase, the small words of a title ("von", "der") are lowercase inside it, the
/// abbreviations of stats ("KÖR", "AGI", "HP") and words with a digit ("W20") stay as printed.
public enum AdventureTitleCase {
    /// `title` written like a name. A title that is all capitals is written word by word; in any other title only the words
    /// that mix both cases ("TuRM") are repaired, so a proper noun that is typed in capitals on purpose is not touched. The
    /// parts of "PDF name – Title" (the names of the pictures) are written one by one.
    public static func normalized(_ title: String) -> String {
        title.components(separatedBy: " – ").map(normalizedPart).joined(separator: " – ")
    }

    /// Small words that a title has in capitals next to words that are not ("EIN Abenteuer BIS 3. Stufe") and that
    /// `TablePdfNaming` does not know.
    private static let moreSmallWords: Set<String> = ["bis", "nach", "aus", "gegen", "durch", "um", "als", "wie", "nur", "ins", "vor"]

    private static func normalizedPart(_ part: String) -> String {
        // A number in front of a title ("8. DER ÜBUNGSRAUM", "13 DIE HALLE") is no word of it: the title starts after it.
        let prefixLength = part.prefix { $0.isNumber || $0 == "." || $0 == ")" || $0.isWhitespace }.count
        let prefix = String(part.prefix(prefixLength))
        let title = String(part.dropFirst(prefixLength))
        guard prefix.contains(where: \.isNumber), !title.isEmpty else { return normalizedWords(part) }
        return prefix.split(whereSeparator: \.isWhitespace).joined(separator: " ") + " " + normalizedWords(title)
    }

    private static func normalizedWords(_ part: String) -> String {
        let original = part.split(whereSeparator: \.isWhitespace).map(String.init)
        let cased = TablePdfNaming.cased(part, mixedInnerCapitals: 1).split(separator: " ").map(String.init)
        // Both lists have one word for each word of `part`; if not, nothing is changed.
        guard original.count == cased.count else { return original.joined(separator: " ") }
        let isAllCapitals = part.filter(\.isLetter).allSatisfy(\.isUppercase)
        return zip(original.indices, zip(original, cased)).map { index, words in
            let (printed, written) = words
            if isStatAbbreviation(printed) { return printed }
            // In a title that is not all capitals, a word in capitals is a heading word or an abbreviation: the long ones and
            // the small words of a title are written like the rest, the short ones stay.
            // In an all-capitals title the words are written already; only the small words that `TablePdfNaming` takes for
            // abbreviations ("AUS", "BIS") are left.
            return capitalsOnly(printed, isFirst: index == 0, smallWordsOnly: isAllCapitals) ?? written
        }.joined(separator: " ")
    }

    /// `word` written as a name when it is in capitals and no abbreviation (four letters or more, or a small word); `nil` for
    /// any other word.
    private static func capitalsOnly(_ word: String, isFirst: Bool, smallWordsOnly: Bool) -> String? {
        let letters = word.filter(\.isLetter)
        guard letters.count >= 2, letters.allSatisfy(\.isUppercase), !word.contains(where: \.isNumber) else { return nil }
        let lower = word.lowercased()
        let bare = lower.filter(\.isLetter)
        if TablePdfNaming.smallWords.contains(bare) || moreSmallWords.contains(bare) {
            return isFirst ? lower.prefix(1).uppercased() + lower.dropFirst() : lower
        }
        guard !smallWordsOnly, letters.count >= 4, let first = lower.firstIndex(where: \.isLetter) else { return nil }
        return lower[..<first] + lower[first].uppercased() + lower[lower.index(after: first)...]
    }

    /// The words of `title` that still have a capital after their first letter and lowercase letters too ("TuRM", "McDonald"),
    /// the way a small-caps heading or an OCR slip comes out. A check of the names an import made: after `normalized` such a
    /// word is left only when it was typed so on purpose. Words in capitals only (abbreviations), with a digit or joined by a
    /// hyphen or slash are looked at part by part.
    public static func wordsWithInnerCapitals(in title: String) -> [String] {
        title.split(whereSeparator: { $0.isWhitespace || "–-—/".contains($0) }).map(String.init).filter { word in
            guard !word.contains(where: \.isNumber) else { return false }
            let letters = word.filter(\.isLetter)
            return letters.dropFirst().contains(where: \.isUppercase) && letters.contains(where: \.isLowercase)
        }
    }

    /// "KÖR", "AGI:", "(HP)": a stat abbreviation written in capitals.
    static func isStatAbbreviation(_ word: String) -> Bool {
        let letters = word.filter(\.isLetter)
        guard letters.count >= 2, letters.allSatisfy(\.isUppercase) else { return false }
        let folded = AdventureStatBlockRules.fold(letters)
        // "IN" is the German word as often as the stat.
        return AdventureStatBlockRules.abbreviations.contains(folded) && !wordLikeAbbreviations.contains(folded)
    }

    /// Stat abbreviations that are words of a title too.
    private static let wordLikeAbbreviations: Set<String> = ["in", "ab", "at", "be"]
}

#endif
