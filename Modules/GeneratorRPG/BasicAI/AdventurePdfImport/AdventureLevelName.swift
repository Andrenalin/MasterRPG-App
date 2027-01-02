// @copyright André Trettin

import Foundation

/// The name of a level as a map of it prints it ("ERDGESCHOSS", "1. STOCK", "EBENE 2") and the number of a level in a title
/// of the text ("Erster Stock - Gästequartiere"), so the picture of a level and its text find each other.
enum AdventureLevelName {
    /// A level a picture is labelled with.
    struct Level: Equatable {
        /// Written like a name: "Erdgeschoss", "1. Stock", "Ebene 2".
        var name: String
        /// 0 is the ground floor, 1 the first floor; below ground is negative; `nil` for a level that has no number
        /// ("Hauptdeck").
        var number: Int?
    }

    /// The words that make a title a level, spelled as they are written in a name. A label that is one edit away from one of
    /// them (OCR: "STOCh", "ERDGESCHOS5") is read as that word.
    private static let levelWords = [
        "erdgeschoss", "obergeschoss", "untergeschoss", "dachgeschoss", "kellergeschoss", "stock", "etage", "ebene", "keller",
        "dachboden", "souterrain", "hauptdeck", "unterdeck", "oberdeck", "level", "floor", "basement", "cellar", "ground"
    ]

    /// By their folded spelling ("fünfter" is "funfter"), as the words of a title are looked up.
    private static let ordinals: [String: Int] = Dictionary(
        rawOrdinals.map { (AdventureStatBlockRules.fold($0.key), $0.value) }, uniquingKeysWith: { first, _ in first }
    )

    private static let rawOrdinals: [String: Int] = [
        "erster": 1, "erste": 1, "ersten": 1, "zweiter": 2, "zweite": 2, "zweiten": 2, "dritter": 3, "dritte": 3, "dritten": 3,
        "vierter": 4, "vierte": 4, "vierten": 4, "fünfter": 5, "fünfte": 5, "fuenfter": 5, "fünften": 5,
        "sechster": 6, "sechste": 6, "sechsten": 6, "siebter": 7, "siebte": 7, "siebten": 7,
        "achter": 8, "achte": 8, "achten": 8, "neunter": 9, "neunte": 9, "zehnter": 10, "zehnte": 10,
        "first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7
    ]

    /// The level a map is labelled with, `nil` when the text is no level name.
    static func label(from raw: String) -> Level? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.split(whereSeparator: \.isWhitespace).count <= AdventureMapRules.maximumLevelTitleWords else { return nil }
        let repaired = cleaned.split(whereSeparator: \.isWhitespace).map { repaired(word: String($0)) }.joined(separator: " ")
        guard AdventureMapRules.role(of: repaired) == .level else { return nil }
        return Level(name: written(repaired), number: number(of: repaired))
    }

    /// Whether `raw` is the level name and nothing else: "EBENE 2" and "1. STOCK" are, "11 11 EBENE 3 12" is the level name
    /// with the room numbers of the map around it.
    static func isClean(_ raw: String) -> Bool {
        raw.split(whereSeparator: \.isWhitespace).filter { $0.allSatisfy { $0.isNumber || $0 == "." } }.count <= 1
    }

    /// The number of the level a title names: "Erdgeschoss - Empfang" is 0, "Erster Stock - Gästequartiere" and "1. Stock" are 1,
    /// "Ebene 2" is 2, "Keller" is -1. `nil` when the title has no number.
    static func number(of title: String) -> Int? {
        // Only the part before " - ": what follows is the name of the level ("Erdgeschoss - Empfang").
        let head = title.components(separatedBy: CharacterSet(charactersIn: "–-—")).first ?? title
        let words = AdventureStatBlockRules.fold(head).split { !$0.isLetter && !$0.isNumber }.map(String.init)
        if words.contains(where: { $0.hasPrefix("erdgeschoss") || $0 == "parterre" || $0 == "ground" }) { return 0 }
        let counted = words.lazy.compactMap { ordinals[$0] ?? Int($0) }.first
        // "2. Kellergeschoss" is two floors down, a cellar without a number one.
        if words.contains(where: { $0.hasPrefix("keller") || $0.hasPrefix("untergeschoss") || $0 == "basement" || $0 == "cellar" }) {
            return -(counted ?? 1)
        }
        return counted
    }

    /// Whether `title` names the level `level` ("Hauptdeck - Brücke" names "Hauptdeck").
    static func title(_ title: String, names level: Level) -> Bool {
        if let wanted = level.number, let number = number(of: title) { return wanted == number }
        let head = title.components(separatedBy: CharacterSet(charactersIn: "–-—")).first ?? title
        return AdventureStatBlockRules.fold(head).trimmingCharacters(in: .whitespaces) == AdventureStatBlockRules.fold(level.name)
    }

    // MARK: - Writing

    /// "1. STOCK" is "1. Stock": the words in lower case with a capital, the digits as they are.
    private static func written(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).map { word in
            guard let first = word.first, first.isLetter else { return String(word) }
            return first.uppercased() + word.dropFirst().lowercased()
        }.joined(separator: " ")
    }

    // MARK: - Repairing OCR

    /// `word` as the level word it is one edit away from; the word itself otherwise. A word of four letters or fewer is not
    /// repaired: "stock" has five, so "stoc" stays what it is.
    private static func repaired(word: String) -> String {
        let letters = word.filter(\.isLetter)
        guard letters.count >= 5 else { return word }
        let folded = AdventureStatBlockRules.fold(word)
        if levelWords.contains(folded) { return word }
        // A one-letter slip: "stocK" → "stock" is not a slip (case), "stoch" and "stoc" are.
        for candidate in levelWords where abs(candidate.count - folded.count) <= 1 && distance(candidate, folded) <= 1 {
            return candidate
        }
        return word
    }

    /// The Levenshtein distance of two short words.
    static func distance(_ first: String, _ second: String) -> Int {
        let a = Array(first), b = Array(second)
        var previous = Array(0...b.count)
        for (i, left) in a.enumerated() {
            var row = [i + 1]
            for (j, right) in b.enumerated() {
                row.append(min(previous[j + 1] + 1, row[j] + 1, previous[j] + (left == right ? 0 : 1)))
            }
            previous = row
        }
        return previous[b.count]
    }
}
