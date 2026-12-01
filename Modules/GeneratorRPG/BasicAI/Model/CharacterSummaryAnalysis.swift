// @copyright André Trettin

import Foundation
import FoundationModels

/// What the model writes for a character sheet. Guided generation writes the properties in the
/// order they are declared, so the order is part of the prompt (measured on 2026-11-27):
/// - name and description first: with tag parts streamed before them, the output guardrail
///   stopped up to half of the analyses ("may contain sensitive content");
/// - the traits last: generated before the description, they copied whole background sentences.
/// The tags are race, class or occupation (only when the sheet names one), up to two traits and
/// the player's name (only when the sheet names a player, checked in code with
/// `verifiedPlayerName`). There is no sex tag.
/// A regex guide on the traits (`.pattern`, also as `.element(.pattern(...))`) made every request
/// fail with `LanguageModelError -1` on the simulator, so trait length is left to the prompt and
/// `cleanedTrait`.
@Generable(description: "Extracted tag parts, name and description of a role-playing game character")
struct CharacterSummaryGeneration: Equatable, Sendable {

    @Guide(
        description: """
        The character's name, written as a name, never as a description. When the sheet starts \
        with a name, it is exactly that name. Otherwise an invented personal name that fits the \
        race and world. No label, no period.
        """
    )
    var name: String

    @Guide(
        description: """
        One or two sentences in the output language about who the character is: it names the race \
        by its name, not by a body type or size, and the class or occupation, and what makes them \
        special. Write about the \
        character, never about entries, values, a sheet or a table. Do not use the words \
        \(GeneratedTagRules.bannedWordsText).
        """
    )
    var description: String

    @Guide(
        description: """
        The character's race, species or people in 1 to 3 words, always given: a people such as \
        human, dwarf, elf or gnome; the animal's name for an animal; the monster's own name for a \
        monster. A \
        name that only exists in the game's own world stays unchanged, for example "Fjordzwerg" \
        or "Kaiter"; a common race is written in the output language. Human for a person when the \
        sheet names no race.
        """
    )
    var race: String

    @Guide(
        description: """
        The character's class, occupation or role in 1 to 3 words, in the output language, only \
        when the sheet or the portrait names one. An empty text when nothing names one, as for \
        most animals and monsters. Never guess.
        """
    )
    var occupation: String

    @Guide(
        description: """
        The name of the player, the real person who plays this character, copied exactly from \
        the sheet when a value names the player. An empty text when the sheet names no player. \
        Never the character's own name.
        """
    )
    var playerName: String

    @Guide(
        description: """
        Up to two short tags of 1 to 3 words, in the output language, for what is special about \
        this character, only what the sheet or portrait says, never what you know about the race: \
        the value clearly higher than the others, or a special feature such as armor, a natural \
        ability, a talent or the background; an ordinary weapon only when nothing else stands out. \
        As close to the sheet's word as the output language allows, not a new word; for a text \
        value, what it says, never its label. None when nothing stands out. A low or average value is no trait. Not the race or the class or occupation again, no \
        label, no sentence, and no generic word such as Character, Stats or Attributes.
        """,
        .maximumCount(2)
    )
    var traits: [String]

}

extension CharacterSummaryGeneration {
    /// A trait without a short label and without values around it: "Strength 17" and
    /// "18 Strength" become "Strength", "Weapon: Harpoon" becomes "Harpoon", "Speer (WB" and
    /// "Schuppen (PA 1)" lose the parenthesis. A number before a unit ("60 ft cone") stays, and
    /// a label in front of a longer text stays, because the text after it is then a sentence.
    /// `traits(_:in:)` checks what is left against the sheet.
    static func cleanedTrait(_ trait: String) -> String {
        var text = trait.trimmingCharacters(in: .whitespacesAndNewlines)
        // A formula copied from a value: "Schlag+WB+mag" → "Schlag", "Geschicklichkeit+2" → "Geschicklichkeit".
        if let plus = text.firstIndex(of: "+"), plus != text.startIndex {
            text = text[..<plus].trimmingCharacters(in: .whitespaces)
        }
        text = withoutTrailingParenthesis(text)
        if let colon = text.firstIndex(of: ":") {
            let value = text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            let words = value.split(whereSeparator: \.isWhitespace)
            if !words.isEmpty, words.count <= GeneratedTagRules.maximumWordsPerTag {
                text = value
            }
        }
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        while words.count > 1, let last = words.last, isNumber(last) {
            words.removeLast()
        }
        while words.count > 1, isNumber(words[0]), !measureUnits.contains(words[1].lowercased()) {
            words.removeFirst()
        }
        return words.joined(separator: " ")
    }

    /// `text` without a parenthesis at its end, closed or cut off: "Speer (WB" → "Speer",
    /// "Volk (Narrländer)" → "Volk". A parenthesis in front ("(Wurf-) Dolch") stays.
    private static func withoutTrailingParenthesis(_ text: String) -> String {
        guard let open = text.lastIndex(of: "("), open != text.startIndex else { return text }
        let rest = text[open...]
        guard !rest.contains(")") || rest.hasSuffix(")") else { return text }
        return text[..<open].trimmingCharacters(in: .whitespaces)
    }

    /// Units after a number that make the number part of the trait ("60 ft cone").
    private static let measureUnits: Set<String> = [
        "ft", "ft.", "feet", "foot", "m", "km", "mi", "mile", "miles", "yd", "yards", "meter",
        "meters", "metres", "schritt", "rounds", "runden", "minutes", "minuten", "hours", "stunden"
    ]

    /// Whether a cleaned trait is worth a tag: not empty, not only a value ("3") and not a label or
    /// generic word ("Background", "Hintergrund"), which the model copies from the sheet.
    static func isUsefulTrait(_ trait: String) -> Bool {
        let key = trait.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return key.contains(where: \.isLetter) && !isNumber(key) && !genericTraitWords.contains(key)
    }

    /// Words that say nothing about a character, English and German.
    static let genericTraitWords: Set<String> = [
        "character", "characters", "stats", "statistics", "attributes", "values", "profile",
        "background", "personal", "individual", "npc", "player character", "monster", "creature",
        "charakter", "werte", "attribute", "profil", "hintergrund", "person", "figur", "nsc",
        "spielercharakter", "kreatur"
    ]

    /// "17", "+2", "70%", "3d10", "1W8": a value, not a word.
    private static func isNumber(_ word: String) -> Bool {
        let core = word.trimmingCharacters(in: CharacterSet(charactersIn: "+-%,.()"))
        guard let first = core.first, first.isNumber else { return false }
        return core.allSatisfy { $0.isNumber || "dDwW".contains($0) }
    }
}

/// Structured extraction result for a character sheet. The tags are separate parts, so each one
/// has its rule: the race, the class or occupation (only when the sheet names one), up to two
/// traits that are special about this character and the player's name (only when the sheet names
/// one). `summary` joins them into the title, description and the 2 to 5 tags the item stores.
public struct CharacterSummaryAnalysis: Equatable, Sendable, Codable {
    public var name: String
    public var description: String
    public var race: String
    /// Empty when the sheet names no class or occupation.
    public var occupation: String
    /// Up to two.
    public var traits: [String]
    /// The player who plays the character, empty when the sheet names none.
    public var playerName: String

    public init(name: String, description: String, race: String, occupation: String, traits: [String], playerName: String = "") {
        self.name = name
        self.description = description
        self.race = race
        self.occupation = occupation
        self.traits = traits
        self.playerName = playerName
    }

    /// The result as the item stores it: the name as title, and the tags race, occupation, the
    /// traits and the player's name, empty parts left out, cleaned like every generated tag list.
    public var summary: TableSummaryAnalysis {
        TableSummaryAnalysis(title: name, description: description, tags: Self.tags(race: race, occupation: occupation, traits: traits, playerName: playerName))
    }

    static func tags(race: String?, occupation: String?, traits: [String]?, playerName: String?) -> [String] {
        let parts = [race, occupation].compactMap { $0 } + (traits ?? []).prefix(2) + [playerName].compactMap { $0 }
        // The code-enforced rules of every generated tag list (the name is no tag source here,
        // so there is no title to drop). See CODE_AUDIT_30 §5.42.
        return GeneratedTagRules.cleaned(parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }, title: "")
    }
}

// MARK: - Traits checked against the sheet

extension CharacterSummaryGeneration {
    /// One "- name: value" line of the sheet text `TextSummaryExtractionFormatter` writes; the
    /// value is empty for a group or an entry without value.
    struct SheetEntry: Equatable, Sendable {
        let name: String
        let value: String
    }

    /// The traits the analysis keeps, at most two: each one cleaned (`cleanedTrait`) and checked
    /// against the sheet, because the model copies pieces of values instead of naming them
    /// (real examples 2026-12-01):
    /// - a trait with a number ("60 ft cone") or with more than
    ///   `GeneratedTagRules.maximumWordsPerTag` words ("recharges on 5 or", a copied sentence)
    ///   that is a piece of a value becomes the name of that value ("Breath Weapon"), or goes when
    ///   that name is no trait; a long trait that is no piece of a value goes too;
    /// - a new word built on an entry's name ("Schießfähigkeit" for "Schiessen") becomes that name;
    /// - an ordinary weapon goes when another trait remains, unless the portrait shows it;
    /// - with `sheetInOtherLanguage`, a trait of only sheet words ("Geschicklichkeit" in English
    ///   output) is untranslated and goes.
    /// - Parameter sheetInOtherLanguage: the sheet is clearly written in another language than
    ///   the output.
    static func traits(_ traits: [String], in sheetText: String, sheetInOtherLanguage: Bool = false) -> [String] {
        let entries = sheetEntries(in: sheetText)
        let sheetWords = Set(comparisonWords(in: sheetText))
        var result: [String] = []
        var seen = Set<String>()
        for trait in traits {
            guard let kept = sheetTrait(cleanedTrait(trait), entries: entries, sheetWords: sheetWords),
                  isUsefulTrait(kept),
                  !(sheetInOtherLanguage && comparisonWords(in: kept).allSatisfy(sheetWords.contains)),
                  seen.insert(comparisonWords(in: kept).joined(separator: " ")).inserted else {
                continue
            }
            result.append(kept)
        }
        let portraitWords = Set(comparisonWords(in: portraitText(in: sheetText)))
        let others = result.filter { !isOrdinaryWeapon($0, entries: entries, portraitWords: portraitWords) }
        if !others.isEmpty {
            result = others
        }
        return Array(result.prefix(2))
    }

    /// The "- name: value" and "- name" lines of `text`.
    static func sheetEntries(in text: String) -> [SheetEntry] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            guard line.hasPrefix("- ") else { return nil }
            let body = line.dropFirst(2)
            guard let separator = body.range(of: ": ") else {
                return SheetEntry(name: body.trimmingCharacters(in: .whitespaces), value: "")
            }
            return SheetEntry(
                name: body[..<separator.lowerBound].trimmingCharacters(in: .whitespaces),
                value: body[separator.upperBound...].trimmingCharacters(in: .whitespaces)
            )
        }
    }

    /// A cleaned trait as the sheet allows it, `nil` when it goes. See `traits(_:in:)`.
    static func sheetTrait(_ trait: String, entries: [SheetEntry], sheetWords: Set<String>) -> String? {
        let wordCount = trait.split(whereSeparator: \.isWhitespace).count
        let isTooLong = wordCount > GeneratedTagRules.maximumWordsPerTag
        guard isTooLong || trait.contains(where: \.isNumber) else {
            return entryNameBuiltOn(trait, entries: entries, sheetWords: sheetWords) ?? trait
        }
        guard let entry = entries.first(where: { !$0.value.isEmpty && containsAllWords(of: trait, in: $0.value) }) else {
            return isTooLong ? nil : trait
        }
        let name = cleanedTrait(entry.name)
        let isNameTrait = !name.isEmpty
            && !name.contains(where: \.isNumber)
            && name.split(whereSeparator: \.isWhitespace).count <= GeneratedTagRules.maximumWordsPerTag
            && !isWeaponWord(name)
        return isNameTrait ? name : nil
    }

    /// The cleaned name of the entry `trait` is built on, when `trait` is one word that is not on
    /// the sheet but starts with the stem of a one-word entry name: "Schießfähigkeit" → "Schiessen",
    /// "Schuppenhaut" → "Schuppen". A stem has at least 5 letters, so short names match nothing.
    private static func entryNameBuiltOn(_ trait: String, entries: [SheetEntry], sheetWords: Set<String>) -> String? {
        let traitWords = comparisonWords(in: trait)
        guard traitWords.count == 1, let traitWord = traitWords.first, !sheetWords.contains(traitWord) else {
            return nil
        }
        for entry in entries {
            let name = cleanedTrait(entry.name)
            let nameWords = comparisonWords(in: name)
            guard nameWords.count == 1, let nameWord = nameWords.first, !isWeaponWord(name) else { continue }
            // A German verb or plural ends in "en": "Schiessen" is built on "schiess".
            let stem = nameWord.count >= 7 && nameWord.hasSuffix("en") ? String(nameWord.dropLast(2)) : nameWord
            if stem.count >= 5, traitWord.count > stem.count, traitWord.hasPrefix(stem) {
                return name
            }
        }
        return nil
    }

    /// Whether `trait` is an ordinary weapon of the sheet the portrait does not show: in the value
    /// of a weapon entry ("Waffe: Langbogen, 1W8") or the name of an entry with a weapon bonus
    /// ("Speer (WB+1)", "Dolch: Schlagen+WB"). Natural attacks such as "Bite" are no weapon.
    static func isOrdinaryWeapon(_ trait: String, entries: [SheetEntry], portraitWords: Set<String>) -> Bool {
        let isWeapon = entries.contains { entry in
            if isWeaponWord(cleanedTrait(entry.name)) {
                return containsAllWords(of: trait, in: entry.value)
            }
            let entryWords = comparisonWords(in: entry.name + " " + entry.value)
            return entryWords.contains(where: weaponBonusWords.contains) && containsAllWords(of: trait, in: entry.name)
        }
        guard isWeapon else { return false }
        return !comparisonWords(in: trait).contains { $0.count >= 4 && portraitWords.contains($0) }
    }

    /// Entry names that hold the weapon in their value, in the app's languages.
    private static let weaponWords: Set<String> = [
        "weapon", "weapons", "waffe", "waffen", "arme", "armes", "arma", "armas", "armi", "wapen", "wapens", "bron"
    ]

    /// Abbreviations of a weapon bonus next to a weapon: "WB" (Waffenbonus, Dungeonslayers).
    private static let weaponBonusWords: Set<String> = ["wb"]

    private static func isWeaponWord(_ name: String) -> Bool {
        weaponWords.contains(comparisonWords(in: name).joined(separator: " "))
    }

    /// The "Portrait: …" and "Portrait tags: …" lines of the sheet text.
    private static func portraitText(in text: String) -> String {
        text.split(whereSeparator: \.isNewline)
            .filter { $0.hasPrefix("Portrait: ") || $0.hasPrefix("Portrait tags: ") }
            .joined(separator: "\n")
    }

    /// Whether every word of `part` is a word of `text`: "recharges on 5 or" is in "recharges on a
    /// 5 or 6".
    private static func containsAllWords(of part: String, in text: String) -> Bool {
        let partWords = comparisonWords(in: part)
        guard !partWords.isEmpty else { return false }
        let textWords = Set(comparisonWords(in: text))
        return partWords.allSatisfy(textWords.contains)
    }

    /// Lowercased words without diacritics, "ß" written "ss", split at everything that is not a
    /// letter or digit.
    static func comparisonWords(in text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "ß", with: "ss")
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }
}

// MARK: - Race

extension CharacterSummaryGeneration {
    /// The model's race, or Human when it wrote a common people race the sheet and portrait never
    /// name, or a class: the model sometimes makes a mage an Elf (or "Elfen") although nothing says
    /// so, or writes "Magierin" as her race, against the prompt's "Human for a person when the
    /// sheet names no race" (real example 2026-11-27).
    /// Any other race must be written on the sheet or the portrait (`isRaceInText`), else it is
    /// Human too: the model took the world race "Fjordzwerg" from the prompt's own example for a
    /// mage whose sheet names none (real example 2026-12-01). An animal or monster is named on the
    /// sheet ("Bear" in the portrait tags, "dragon" in the type). When the sheet is in another
    /// language than the output (`inputLanguage`), the race can be a translation of any word, so
    /// only the first check runs.
    /// In German output, a common race the sheet names in German keeps the sheet's word ("Gnom",
    /// not "Gnome").
    static func verifiedRace(_ race: String, in sheetText: String, outputLanguage: String, inputLanguage: String? = nil) -> String {
        if CharacterTermGlossary.isUnnamedCommonRace(race, in: sheetText) || CharacterTermGlossary.isClass(race) {
            return humanRace(in: outputLanguage)
        }
        if outputLanguage == "German", let german = CharacterTermGlossary.germanRace(for: race, in: sheetText) {
            return german
        }
        guard inputLanguage == nil, !isHumanRace(race), !CharacterTermGlossary.isRaceInText(race, in: sheetText) else {
            return race
        }
        return humanRace(in: outputLanguage)
    }

    /// Whether `race` is Human in one of the output languages ("Menschen", "Humans").
    static func isHumanRace(_ race: String) -> Bool {
        let names = humanNames.map { $0.lowercased() }
        return race.lowercased().split { !$0.isLetter }.contains { word in
            names.contains { word == $0 || CharacterTermGlossary.isForm(String(word), of: $0) }
        }
    }

    /// "Human" in `outputLanguage` (the English name of an `OutputLanguage`): every language but
    /// German got the English word. See CODE_AUDIT_30 §5.47.
    static func humanRace(in outputLanguage: String) -> String {
        let index = MapPlaceKind.languages.firstIndex(of: outputLanguage) ?? 0
        return humanNames[index]
    }

    /// "Human" in the order of `MapPlaceKind.languages`.
    private static let humanNames = ["Human", "Mensch", "Humain", "Humano", "Umano", "Humano", "Mens", "Człowiek", "人間"]
}

// MARK: - Occupation

extension CharacterSummaryGeneration {
    /// The model's occupation, or, when it gave none, a class word of the name the user typed
    /// ("Aquater Kämpfer" → Kämpfer) or of the portrait tags. A class in the name counts as named (user decision
    /// 2026-11-27), but the model left it empty in every run even when told so. Only glossary
    /// class words are taken, so a name such as "Brakka Ironvein" never becomes an occupation.
    /// The portrait tags the user chose count the same way ("MAGIERIN").
    /// - Parameter race: the model's race; a class written there ("Magierin") is the occupation
    ///   when the model left that empty.
    /// An occupation that only repeats the race ("Huge dragon" or "Dragon" for a dragon) counts as
    /// none: the model guesses it for monsters and animals whose sheet names no role (real
    /// examples 2026-12-01).
    static func occupation(_ occupation: String?, characterName: String, portraitTags: String = "", race: String = "", outputLanguage: String) -> String {
        let given = (occupation ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard given.isEmpty || isRaceRepeated(in: given, race: race) else { return given }
        for source in [characterName, portraitTags] {
            if let term = CharacterTermGlossary.matches(in: source).first(where: { $0.kind == .characterClass }) {
                return outputLanguage == "German" ? term.german : term.english
            }
        }
        let raceWord = race.trimmingCharacters(in: .whitespacesAndNewlines)
        return CharacterTermGlossary.isClass(raceWord) ? raceWord : ""
    }

    /// Whether `occupation` names the race and no class: "Huge dragon" for the race Dragon, but
    /// not "Dwarf Fighter" for a Dwarf.
    static func isRaceRepeated(in occupation: String, race: String) -> Bool {
        let raceWord = race.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raceWord.isEmpty, !CharacterTermGlossary.isClass(raceWord) else { return false }
        let hasClass = occupation.split(whereSeparator: \.isWhitespace).contains { CharacterTermGlossary.isClass(String($0)) }
        return !hasClass && CharacterTermGlossary.isRaceInText(raceWord, in: occupation)
    }
}

// MARK: - Player name

extension CharacterSummaryGeneration {
    /// The player's name the analysis keeps: only a name that really is in the analyzed text and
    /// is not the character's own name. The model is told to copy it, but it also invents one or
    /// repeats the character's name, and neither may become a tag.
    static func verifiedPlayerName(_ playerName: String?, in sheetText: String, characterName: String) -> String {
        let name = (playerName ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”„«»‚‘’"))
        guard name.count >= 2, name.count <= 60, sheetText.localizedStandardContains(name) else {
            return ""
        }
        let character = characterName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !character.isEmpty, character.localizedStandardContains(name) || name.localizedStandardContains(character) {
            return ""
        }
        return name
    }
}
