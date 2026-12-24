// @copyright André Trettin

import Foundation

/// What the rows of a rulebook's Tables say in their text: who may take an entry, ranks, and short forms of names.
public enum RuleTableText {
    /// A class that may take an entry, from its level on.
    public struct Requirement: Equatable, Sendable {
        /// The class as the Table writes it, often short ("KRI").
        public var name: String
        public var level: Int
        public var maximumRank: Int

        public init(name: String, level: Int, maximumRank: Int) {
            self.name = name
            self.level = level
            self.maximumRank = maximumRank
        }
    }

    public static let romanNumerals = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]

    /// The classes of a line that is nothing but classes with their levels ("KRI 4 (III), SPÄ 1 (III)" or "Späher 10"), or
    /// that starts with them, each with its rank, before the text of the entry.
    public static func requirements(in line: String) -> [Requirement] {
        var line = line
        if let start = line.prefixMatch(of: #/\s*(?:\p{L}{3,}\.?\s+\d{1,2}\s*\(\s*(?:[IVX]+|\d{1,2})\s*\)\s*,?\s*)+/#) {
            line = String(start.0)
        }
        let parts = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let found = parts.compactMap { part -> Requirement? in
            guard let match = part.wholeMatch(of: #/(\p{L}{3,}\.?)\s+(\d{1,2})\s*(?:\(\s*([IVX]+|\d{1,2})\s*\))?/#),
                  let level = Int(match.2) else { return nil }
            return Requirement(name: String(match.1), level: level, maximumRank: match.3.flatMap { rank(String($0)) } ?? 1)
        }
        return found.count == parts.count ? found : []
    }

    /// The number of a rank written in digits or as a Roman numeral up to X.
    public static func rank(_ text: String) -> Int? {
        if let number = Int(text) { return number }
        return romanNumerals.firstIndex(of: text.uppercased()).map { $0 + 1 }
    }

    /// The name of `names` a short form stands for: the one it starts, else the one that has its letters in order and the
    /// same first letter ("ZAW" for "Zauberwirker"). Of several the shortest, so "Zau" is "Zauberer". In lower case.
    public static func resolve(_ short: String, among names: some Sequence<String>) -> String? {
        let short = short.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        guard short.count >= 2 else { return nil }
        let names = names.map { $0.lowercased() }.filter { !$0.contains(" ") }
        let prefixed = names.filter { $0.hasPrefix(short) }
        let found = prefixed.isEmpty ? names.filter { $0.first == short.first && isSubsequence(short, of: $0) } : prefixed
        return found.min { ($0.count, $0) < ($1.count, $1) }
    }

    private static func isSubsequence(_ short: String, of word: String) -> Bool {
        var rest = Substring(word)
        for character in short {
            guard let index = rest.firstIndex(of: character) else { return false }
            rest = rest[rest.index(after: index)...]
        }
        return true
    }
}
