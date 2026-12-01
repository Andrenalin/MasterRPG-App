// @copyright André Trettin

import Foundation

/// German class and race names with their English game term, for a German sheet analyzed into
/// another language. The on-device model translates such words literally ("Waldläuferin" →
/// "Woodrunner" instead of Ranger), so the analyzer adds one line per word that is really on
/// the sheet. Only matched words go into the prompt: the model copies examples it is shown, so a
/// fixed list of examples would turn unrelated characters into rangers or dwarves.
enum CharacterTermGlossary {
    struct Term: Sendable, Equatable {
        enum Kind: Sendable { case characterClass, race }

        /// The word as it appears on a German sheet.
        let german: String
        /// The English game term; the model writes it in the output language.
        let english: String
        let kind: Kind
    }

    /// Male and female form per class, then the races.
    static let terms: [Term] = classes.flatMap { german, female, english in
        [Term(german: german, english: english, kind: .characterClass)]
            + (female.map { [Term(german: $0, english: english, kind: .characterClass)] } ?? [])
    } + races.map { Term(german: $0.german, english: $0.english, kind: .race) }

    /// German D&D-style class and common occupation names: (male form, female form, English).
    private static let classes: [(String, String?, String)] = [
        ("Waldläufer", "Waldläuferin", "Ranger"),
        ("Krieger", "Kriegerin", "Fighter"),
        ("Kämpfer", "Kämpferin", "Fighter"),
        ("Magier", "Magierin", "Wizard"),
        ("Zauberer", "Zauberin", "Sorcerer"),
        ("Hexenmeister", "Hexenmeisterin", "Warlock"),
        ("Schurke", "Schurkin", "Rogue"),
        ("Dieb", "Diebin", "Thief"),
        ("Kleriker", "Klerikerin", "Cleric"),
        ("Priester", "Priesterin", "Priest"),
        ("Druide", "Druidin", "Druid"),
        ("Mönch", "Nonne", "Monk"),
        ("Barde", "Bardin", "Bard"),
        ("Barbar", "Barbarin", "Barbarian"),
        ("Paladin", "Paladinin", "Paladin"),
        ("Jäger", "Jägerin", "Hunter"),
        ("Heiler", "Heilerin", "Healer"),
        ("Söldner", "Söldnerin", "Mercenary"),
        ("Schmied", "Schmiedin", "Blacksmith"),
        ("Händler", "Händlerin", "Merchant"),
        ("Wirt", "Wirtin", "Innkeeper"),
        ("Arzt", "Ärztin", "Doctor"),
        ("Walfänger", "Walfängerin", "Whaler")
    ]

    /// Common German race names that differ from the English term. World-specific names such as
    /// "Fjordzwerg" are whole words of their own and do not match "Zwerg", so they stay unchanged.
    /// "Elf" is left out: in German it is also the number eleven.
    private static let races: [(german: String, english: String)] = [
        ("Mensch", "Human"),
        ("Elfe", "Elf"),
        ("Zwerg", "Dwarf"),
        ("Zwergin", "Dwarf"),
        ("Halbling", "Halfling"),
        ("Gnom", "Gnome"),
        ("Ork", "Orc"),
        ("Halbork", "Half-Orc"),
        ("Halbelf", "Half-Elf"),
        ("Drachengeborener", "Dragonborn"),
        ("Drachengeborene", "Dragonborn"),
        ("Riese", "Giant"),
        ("Echsenmensch", "Lizardfolk")
    ]

    /// The terms whose German word is a whole word of `text`, case insensitive, each once.
    static func matches(in text: String) -> [Term] {
        let words = Set(text.split { !$0.isLetter }.map { $0.lowercased() })
        return terms.filter { words.contains($0.german.lowercased()) }
    }

    /// Whether `race` is a common people race (Elf, Zwerg, Gnome …) that `text` never names, in
    /// German or English. Human is the default and never counts; a race of the game's own world,
    /// an animal or a monster is not in the list and never counts either.
    static func isUnnamedCommonRace(_ race: String, in text: String) -> Bool {
        guard let english = term(for: race, in: raceTerms)?.english, english != "Human" else {
            return false
        }
        let lowered = text.lowercased()
        let words = Set(lowered.split { !$0.isLetter }.map(String.init))
        let names = raceTerms.filter { $0.english == english }.flatMap { [$0.german, $0.english] }.map { $0.lowercased() }
        return !names.contains { $0.contains("-") ? lowered.contains($0) : words.contains($0) }
    }

    /// Whether `race` is written in `text`: one of its words is a word of the text, a word of three
    /// letters or more also with an ending of up to three letters on either side ("Goblin" for
    /// "goblinoid", "Dragons" for "dragon"), or the game term of a race word of the text ("Elf" for
    /// "Elfe"). An adjective form counts as its race ("Elven" for "Elf"). An empty race never is.
    static func isRaceInText(_ race: String, in text: String) -> Bool {
        let raceWords = race.lowercased()
            .split { !$0.isLetter }
            .map { adjectiveRaces[String($0)] ?? String($0) }
        guard !raceWords.isEmpty else { return false }
        var textWords = Set(text.lowercased().split { !$0.isLetter }.map(String.init))
        for term in matches(in: text) where term.kind == .race {
            textWords.formUnion(term.english.lowercased().split { !$0.isLetter }.map(String.init))
        }
        return raceWords.contains { raceWord in
            textWords.contains(raceWord) || textWords.contains { isForm($0, of: raceWord) || isForm(raceWord, of: $0) }
        }
    }

    /// The German race word of `text` when `race` is its English term: "Gnome" on a sheet that says
    /// "Gnom" is "Gnom". `nil` when `race` is no English race term or the text has no German word
    /// for it. The model wrote the English word into German output (real example 2026-12-01).
    static func germanRace(for race: String, in text: String) -> String? {
        let key = race.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return matches(in: text).first { term in
            term.kind == .race && term.english.lowercased() == key && term.german.lowercased() != key
        }?.german
    }

    /// Whether `word` is `stem` or `stem` with an ending of up to three letters; `stem` has three
    /// letters or more.
    static func isForm(_ word: String, of stem: String) -> Bool {
        stem.count >= 3 && word.hasPrefix(stem) && word.count - stem.count <= 3
    }

    /// Adjective forms of common races the model writes as the race, with the race word.
    private static let adjectiveRaces: [String: String] = [
        "elven": "elf", "elvish": "elf", "dwarven": "dwarf", "dwarvish": "dwarf", "gnomish": "gnome",
        "orcish": "orc", "draconic": "dragon", "elfisch": "elfe", "zwergisch": "zwerg"
    ]

    /// Whether `word` is a class or occupation of the list ("Magierin", "Fighter"), as the model
    /// sometimes writes into the race.
    static func isClass(_ word: String) -> Bool {
        term(for: word, in: terms.filter { $0.kind == .characterClass }) != nil
    }

    /// The term `word` is, in German or English, also with a German or plural ending ("Elfen",
    /// "Zwerge", "Orks"). A longer word of its own ("Elfenbein", "Gnoll") is no match.
    private static func term(for word: String, in list: [Term]) -> Term? {
        let key = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
        return list.first { term in
            [term.german, term.english].map { $0.lowercased() }.contains { name in
                key.hasPrefix(name) && inflectionEndings.contains(String(key.dropFirst(name.count)))
            }
        }
    }

    private static let inflectionEndings: Set<String> = ["", "e", "n", "en", "in", "innen", "s", "es"]

    /// The races plus "Elf", which the matching leaves out (the German number eleven) but a race
    /// written by the model can be.
    private static let raceTerms: [Term] = terms.filter { $0.kind == .race }
        + [Term(german: "Elf", english: "Elf", kind: .race)]

    /// The prompt lines for the matched words, empty when the output is German (the words are
    /// already right) or nothing matches.
    static func hints(in text: String, outputLanguage: String) -> [String] {
        guard outputLanguage != "German" else { return [] }
        return matches(in: text).map { term in
            switch term.kind {
            case .characterClass:
                "\"\(term.german)\" is the class \(term.english)."
            case .race:
                "\"\(term.german)\" is the race \(term.english)."
            }
        }
    }
}
