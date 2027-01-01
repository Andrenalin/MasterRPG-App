// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// How the key (label) of a pair is written: a word starts with an uppercase letter and goes on
/// in lowercase (`Volk`, `Erfahrungspunkte`), whatever the sheet prints (`VOLK`). Uppercase stays
/// for abbreviations, which are two or three letters (`KÖR`, `HP`, `SR`).
enum CharacterSheetKeyCase {
    /// Short words that are words, not abbreviations.
    private static let shortWords: Set<String> = [
        "alt", "ort", "art", "mut", "tag", "age", "sex", "hit", "max", "min", "man", "job", "ego", "aim",
    ]
    static let maximumAbbreviationLength = 3

    /// `key` written as described above. A word with lowercase letters is kept, the first letter
    /// of the key is uppercase.
    static func normalized(_ key: String) -> String {
        var result = ""
        var run = ""
        var isFirstRun = true

        func flush() {
            guard !run.isEmpty else { return }
            result += word(run, isFirst: isFirstRun)
            isFirstRun = false
            run = ""
        }
        for character in key {
            if character.isLetter {
                run.append(character)
            } else {
                flush()
                result.append(character)
            }
        }
        flush()
        return result
    }

    /// The pair with a normalized label, and in a table row the normalized headers of its value
    /// (`WB: +1; GESAMT: 8` is `WB: +1; Gesamt: 8`, an abbreviation stays).
    static func normalized(_ pair: CharacterSheetPair) -> CharacterSheetPair {
        let label = normalized(pair.label)
        var value = pair.value
        if !pair.table.isEmpty {
            value = pair.value.components(separatedBy: "; ").map { part in
                guard let colon = part.range(of: ": ") else { return part }
                return normalized(String(part[..<colon.lowerBound])) + part[colon.lowerBound...]
            }.joined(separator: "; ")
        }
        return CharacterSheetPair(label: label, value: value, page: pair.page, table: pair.table, origin: pair.origin, section: pair.section)
    }

    private static func word(_ text: String, isFirst: Bool) -> String {
        let hasLowercase = text.contains(where: \.isLowercase)
        let isAbbreviation = !hasLowercase
            && text.count <= maximumAbbreviationLength
            && !shortWords.contains(text.lowercased())
        if isAbbreviation { return text }
        if hasLowercase {
            // Mixed case is the sheet's own writing; only the key's first letter is made uppercase.
            guard isFirst, let first = text.first, first.isLowercase else { return text }
            return first.uppercased() + text.dropFirst()
        }
        return text.prefix(1) + text.dropFirst().lowercased()
    }
}

#endif
