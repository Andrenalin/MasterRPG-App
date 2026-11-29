// @copyright André Trettin

import Foundation

/// What a level search looks for.
public enum LevelSearchKind: String, Hashable, Sendable, CaseIterable {
    /// Adventures written for the level (their level tag or text).
    case adventure
    /// Monsters (Characters in the Monster category) whose level or challenge rating fits.
    case monster
}

/// The level part of a global search: "level 4 adventures", "monsters for level 9 characters".
/// Shown as a search token; the rest of the search text still narrows the results.
public struct LevelSearchFilter: Hashable, Identifiable, Sendable {
    public init(level: Int, upperLevel: Int? = nil, kind: LevelSearchKind? = nil) {
        self.level = level
        // A range of one level is a single level; a reversed range is put in order.
        self.upperLevel = upperLevel.flatMap { $0 == level ? nil : $0 }
        if let upper = self.upperLevel, upper < level {
            self.level = upper
            self.upperLevel = level
        }
        self.kind = kind
    }

    /// The character level, 1 to `AdventurePartyFacts.maximumLevel`. The lower end of a range.
    public var level: Int
    /// The upper end of a searched range ("level 3-5"), `nil` for a single level.
    /// See CODE_AUDIT_30 §5.6.
    public var upperLevel: Int?
    /// `nil` looks for adventures and monsters.
    public var kind: LevelSearchKind?

    public var id: String { "\(kind?.rawValue ?? "all")-\(level)-\(upperLevel ?? level)" }

    /// The searched levels: one level or a range.
    public var levels: ClosedRange<Int> { level...(upperLevel ?? level) }

    /// How far a monster's level or challenge rating may be from the searched level.
    public static let monsterTolerance = 1.0

    public func includes(_ kind: LevelSearchKind) -> Bool {
        self.kind == nil || self.kind == kind
    }

    /// An adventure matches when the levels it is written for share a level with the searched
    /// ones. See CODE_AUDIT_30 §5.6.
    public func matchesAdventure(levels: ClosedRange<Int>) -> Bool {
        levels.overlaps(self.levels)
    }

    /// An adventure matches when any of the ranges it names matches: its band tag or the range
    /// its text names. See CODE_AUDIT_30 §5.14.
    public func matchesAdventure(anyOf ranges: [ClosedRange<Int>]) -> Bool {
        ranges.contains(where: matchesAdventure(levels:))
    }

    /// How far `rating` is from the searched levels, `nil` when it is further than
    /// `monsterTolerance`. A smaller distance is a better match; inside a searched range it is 0.
    public func monsterDistance(rating: Double) -> Double? {
        let lower = Double(level)
        let upper = Double(upperLevel ?? level)
        let distance = rating < lower ? lower - rating : max(0, rating - upper)
        return distance <= Self.monsterTolerance ? distance : nil
    }
}

/// A search text read as a level search: the level, what to look for and the words left over.
/// "Give me level 4 adventures" is level 4, adventures, no text; "level 9 dragon" is level 9,
/// adventures and monsters, the text "dragon". Text without a level is no level search.
public struct LevelSearchQuery: Hashable, Sendable {
    public init(filter: LevelSearchFilter, text: String = "") {
        self.filter = filter
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var filter: LevelSearchFilter
    /// The words that are neither the level, the kind nor filler; they must match too.
    public var text: String

    public init?(parsing searchText: String) {
        let words = Self.withSpokenRanges(searchText).split { !$0.isLetter && !$0.isNumber && $0 != "/" }.map(String.init)
        let folded = words.map(Self.fold)
        guard let found = Self.firstLevel(in: folded) else { return nil }
        let partySize = Self.partySizeIndices(in: folded)

        let wantsAdventure = folded.contains { Self.adventureWords.contains($0) }
        let wantsMonster = found.isRating || folded.contains { Self.monsterWords.contains($0) }
        let kind: LevelSearchKind? = switch (wantsAdventure, wantsMonster) {
        case (true, false): .adventure
        case (false, true): .monster
        default: nil
        }

        let remaining = words.indices.filter { index in
            let word = folded[index]
            return !found.indices.contains(index)
                && !partySize.contains(index)
                && !Self.isNumberWordBeforeLevelOrKind(at: index, in: folded)
                && !Self.adventureWords.contains(word)
                && !Self.monsterWords.contains(word)
                && !Self.levelWords.contains(word)
                && !Self.ratingWords.contains(word)
                && !Self.fillerWords.contains(word)
        }
        self.init(
            filter: LevelSearchFilter(level: found.level, upperLevel: found.upperLevel, kind: kind),
            text: remaining.map { words[$0] }.joined(separator: " ")
        )
    }

    // MARK: - Monster ratings

    /// Whether a value entry of a monster holds its level or challenge rating ("Level", "CR",
    /// "Challenge Rating", "Stufe", "HG"), as typed in or imported from Foundry (`details.cr`,
    /// `details.level`).
    public static func isRatingEntryName(_ name: String) -> Bool {
        let folded = fold(name.trimmingCharacters(in: .whitespacesAndNewlines))
        return levelWords.contains(folded) || ratingWords.contains(folded) || ratingEntryNames.contains(folded)
    }

    // Compiled once: the monster search reads a rating per character. See CODE_AUDIT_30 §7.2.
    // `nonisolated(unsafe)`: never mutated, see `AdventurePartyFacts`.
    nonisolated(unsafe) private static let ratingRegex = try? Regex(#"^(\d{1,2})(?:\s*/\s*(\d{1,2})|[.,](\d{1,3}))?(?!\d)"#)
    nonisolated(unsafe) private static let spokenRangeRegex = try? Regex(#"(\d)\s*[-\u{2010}-\u{2015}\u{2212}]\s*(\d)"#)

    /// The number a level or challenge rating value starts with: "9", "1/4", "0.5", "2,5", "9 (5000 XP)".
    public static func rating(from value: String) -> Double? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        // The lookahead keeps "100" from reading as 10.
        guard let regex = ratingRegex,
              let match = trimmed.prefixMatch(of: regex),
              let whole = match.output[1].substring.flatMap({ Double($0) }) else { return nil }
        var rating = whole
        if let denominator = match.output[2].substring.flatMap({ Double($0) }) {
            guard denominator > 0 else { return nil }
            rating = whole / denominator
        } else if let fraction = match.output[3].substring {
            rating = Double("\(Int(whole)).\(fraction)") ?? whole
        }
        return rating <= Double(AdventurePartyFacts.maximumLevel) ? rating : nil
    }

    // MARK: - Parsing

    private struct FoundLevel {
        let level: Int
        var upperLevel: Int?
        var indices: Set<Int>
        /// "CR 9", "HG 9": a challenge rating, which only monsters have.
        let isRating: Bool
    }

    /// The first "level 4", "level4", "4th level", "CR 9" or "Stufe 9" in the words, with the
    /// range it opens or closes ("level 3 to 5", "level between 3 and 5", "3 to 5th level").
    /// A level word followed by its number wins over a number before a level word, so "one
    /// level 5 adventure" is level 5. See CODE_AUDIT_30 §5.6.
    private static func firstLevel(in words: [String]) -> FoundLevel? {
        for index in words.indices {
            let word = words[index]
            guard levelWords.contains(word) || ratingWords.contains(word) else { continue }
            let isRating = ratingWords.contains(word)
            if index + 1 < words.count, let level = levelNumber(words[index + 1]) {
                var found = FoundLevel(level: level, indices: [index, index + 1], isRating: isRating)
                if let (upper, indices) = rangeEnd(after: index + 1, in: words) {
                    found.upperLevel = upper
                    found.indices.formUnion(indices)
                }
                return found
            }
            // "level between 3 and 5", "Stufe zwischen 3 und 5"
            if index + 4 < words.count, betweenWords.contains(words[index + 1]),
               let level = levelNumber(words[index + 2]), andWords.contains(words[index + 3]),
               let upper = levelNumber(words[index + 4]) {
                return FoundLevel(level: level, upperLevel: upper, indices: Set(index...(index + 4)), isRating: isRating)
            }
        }
        for index in words.indices {
            if let (prefix, level) = attachedLevel(words[index]) {
                var found = FoundLevel(level: level, indices: [index], isRating: ratingWords.contains(prefix))
                if let (upper, indices) = rangeEnd(after: index, in: words) {
                    found.upperLevel = upper
                    found.indices.formUnion(indices)
                }
                return found
            }
        }
        for index in words.indices {
            guard let level = levelNumber(words[index]), index + 1 < words.count, levelWords.contains(words[index + 1]) else { continue }
            // "3 to 5th level": the range starts before the number.
            if index >= 2, rangeWords.contains(words[index - 1]), let lower = levelNumber(words[index - 2]) {
                return FoundLevel(level: lower, upperLevel: level, indices: Set((index - 2)...(index + 1)), isRating: false)
            }
            return FoundLevel(level: level, indices: [index, index + 1], isRating: false)
        }
        return nil
    }

    /// "to 5", "bis 5", "through 5" right after the number at `index`: the upper end of a range.
    private static func rangeEnd(after index: Int, in words: [String]) -> (Int, Set<Int>)? {
        guard index + 2 < words.count, rangeWords.contains(words[index + 1]),
              let upper = levelNumber(words[index + 2]) else { return nil }
        return (upper, [index + 1, index + 2])
    }

    /// The indices of a party size: numbers (and the range words between them) that lead to a
    /// party noun, "for 4 players", "für 3 bis 5 Spieler". They are no search text.
    /// See CODE_AUDIT_30 §5.6.
    private static func partySizeIndices(in words: [String]) -> Set<Int> {
        var result: Set<Int> = []
        for index in words.indices where partyWords.contains(words[index]) {
            var cursor = index - 1
            var run: Set<Int> = []
            while cursor >= 0, isNumber(words[cursor]) || (rangeWords.contains(words[cursor]) && !run.isEmpty) {
                run.insert(cursor)
                cursor -= 1
            }
            // A range word before the first number belongs to the text, not to the party size.
            while let lowest = run.min(), !isNumber(words[lowest]) {
                run.remove(lowest)
            }
            result.formUnion(run)
        }
        return result
    }

    /// "one" in "one level 5 adventure": a number word right before a level or kind word.
    private static func isNumberWordBeforeLevelOrKind(at index: Int, in words: [String]) -> Bool {
        guard numberWords[words[index]] != nil, index + 1 < words.count else { return false }
        let next = words[index + 1]
        return levelWords.contains(next) || adventureWords.contains(next) || monsterWords.contains(next)
    }

    private static func isNumber(_ word: String) -> Bool {
        Int(word) != nil || numberWords[word] != nil
    }

    /// "3-5", "3 – 5" with the dash spelled as a range word, because splitting the text into
    /// words drops the dash. See CODE_AUDIT_30 §5.6.
    private static func withSpokenRanges(_ text: String) -> String {
        guard let regex = spokenRangeRegex else { return text }
        return text.replacing(regex) { match in
            "\(match.output[1].substring ?? "") to \(match.output[2].substring ?? "")"
        }
    }

    /// "level4", "lvl4", "cr9": a level word and the number written together.
    private static func attachedLevel(_ word: String) -> (String, Int)? {
        guard let firstDigit = word.firstIndex(where: \.isNumber), firstDigit > word.startIndex else { return nil }
        let prefix = String(word[..<firstDigit])
        guard levelWords.contains(prefix) || ratingWords.contains(prefix),
              let level = levelNumber(String(word[firstDigit...])) else { return nil }
        return (prefix, level)
    }

    /// "4", "4th", "four", "vier" as a level within 1...`AdventurePartyFacts.maximumLevel`.
    private static func levelNumber(_ word: String) -> Int? {
        var digits = word
        for suffix in ["st", "nd", "rd", "th"] where digits.hasSuffix(suffix) {
            digits.removeLast(suffix.count)
            break
        }
        let number = Int(digits) ?? numberWords[word]
        guard let number, (1...AdventurePartyFacts.maximumLevel).contains(number) else { return nil }
        return number
    }

    /// Lower case without diacritics: "Für" is "fur", "Créature" is "creature".
    private static func fold(_ word: String) -> String {
        word.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    private static let levelWords: Set<String> = [
        "level", "levels", "lvl", "lv", "stufe", "stufen", "charakterstufe", "heldenstufe", "erfahrungsstufe",
        "niveau", "niveaux", "nivel", "livello", "poziom", "poziomu"
    ]

    /// Words between the two ends of a range: "level 3 to 5", "Stufe 3 bis 5". A dash is spelled
    /// "to" before the text is split (`withSpokenRanges`).
    private static let rangeWords: Set<String> = ["to", "bis", "through", "thru", "until", "till"]
    private static let betweenWords: Set<String> = ["between", "zwischen"]
    private static let andWords: Set<String> = ["and", "und"]

    /// The party nouns a number before them makes a party size: "4 players", "5 Spieler".
    private static let partyWords: Set<String> = [
        "character", "characters", "player", "players", "pc", "pcs", "hero", "heroes", "adventurer", "adventurers",
        "charakter", "charaktere", "charakteren", "spieler", "spielerinnen", "helden", "sc", "scs"
    ]

    /// Words for a challenge rating, which only monsters have.
    private static let ratingWords: Set<String> = [
        "cr", "hg", "challenge", "rating", "herausforderungsgrad"
    ]

    /// Entry names that hold a rating only as a whole phrase.
    private static let ratingEntryNames: Set<String> = [
        "challenge rating", "challengerating", "challenge level"
    ]

    private static let adventureWords: Set<String> = [
        "adventure", "adventures", "scenario", "scenarios", "campaign", "campaigns", "oneshot", "oneshots",
        "abenteuer", "szenario", "szenarien", "kampagne", "kampagnen",
        "aventure", "aventures", "campagne", "campagnes", "aventura", "aventuras", "escenario", "escenarios",
        "avventura", "avventure", "avontuur", "avonturen", "przygoda", "przygody"
    ]

    private static let monsterWords: Set<String> = [
        "monster", "monsters", "creature", "creatures", "enemy", "enemies", "foe", "foes", "opponent", "opponents",
        "beast", "beasts", "kreatur", "kreaturen", "gegner", "ungeheuer", "bestie", "bestien",
        "monstre", "monstres", "monstruo", "monstruos", "criatura", "criaturas", "mostro", "mostri", "creatura",
        "potwor", "potwory"
    ]

    /// Words a spoken request wraps around the search ("Give me … for level 9 characters"), in
    /// English and German, and the party nouns ("characters", "Helden").
    private static let fillerWords: Set<String> = [
        "give", "me", "show", "find", "search", "look", "looking", "get", "list", "any", "some", "all", "a", "an",
        "the", "for", "of", "with", "in", "i", "need", "want", "would", "like", "please", "are", "there", "is",
        "do", "does", "have", "has", "we", "you", "my", "our", "what", "which", "good", "suitable", "appropriate",
        "fitting", "matching", "that", "to", "can", "could", "something", "anything", "and", "or",
        "character", "characters", "player", "players", "pc", "pcs", "party", "group", "hero", "heroes",
        "adventurer", "adventurers",
        "gib", "gibt", "gibts", "es", "mir", "zeig", "zeige", "zeigen", "finde", "finden", "such", "suche",
        "suchen", "alle", "irgendein", "irgendeine", "irgendeinen", "irgendwelche", "ein", "eine", "einen",
        "einem", "einer", "der", "die", "das", "den", "dem", "des", "fur", "mit", "von", "im", "ich", "brauche",
        "mochte", "bitte", "welche", "passend", "passende", "passenden", "passendes", "etwas", "was", "wir", "du",
        "haben", "habe", "hast", "charakter", "charaktere", "charakteren", "spieler", "spielerinnen", "helden",
        "gruppe", "sc", "scs", "ab", "und", "oder"
    ]

    private static let numberWords: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
        "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16,
        "seventeen": 17, "eighteen": 18, "nineteen": 19, "twenty": 20,
        // "elf" (11) is left out: "elf level 5" names an elf, not level 11.
        "eins": 1, "zwei": 2, "drei": 3, "vier": 4, "funf": 5, "sechs": 6, "sieben": 7, "acht": 8, "neun": 9,
        "zehn": 10, "zwolf": 12
    ]
}

public extension AdventurePartyFacts {
    /// The levels an adventure is written for: a level tag first (the band the extraction writes,
    /// "1-4", or "Level 3"), else the first level its name or description names.
    static func adventureLevels(tags: [String], name: String, description: String) -> ClosedRange<Int>? {
        for tag in tags {
            if let levels = levels(inTag: tag) { return levels }
        }
        // Levels only: the character count is not needed. See CODE_AUDIT_30 §7.2.
        return AdventurePartyFacts.levels(inText: "\(name)\n\(description)")
    }

    /// Every level range an adventure names: its level tags (the bands the extraction writes)
    /// and the range its name or description names. The band "1-4" of an adventure "for levels
    /// 3-5" does not hold level 5, so the search matches either. See CODE_AUDIT_30 §5.14.
    static func adventureLevelRanges(tags: [String], name: String, description: String) -> [ClosedRange<Int>] {
        var ranges = tags.compactMap { levels(inTag: $0) }
        if let textLevels = AdventurePartyFacts.levels(inText: "\(name)\n\(description)") {
            ranges.append(textLevels)
        }
        var seen: Set<ClosedRange<Int>> = []
        return ranges.filter { seen.insert($0).inserted }
    }
}
