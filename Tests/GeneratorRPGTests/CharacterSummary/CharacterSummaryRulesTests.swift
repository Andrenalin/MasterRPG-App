// @copyright André Trettin

#if !os(tvOS)

import Foundation
import Testing

@testable import GeneratorRPG

/// The parts of the Character analysis that are code, not prompt: the player's name check, the
/// trait cleanup and the German class and race glossary. No Apple Intelligence needed.
@Suite("Character summary rules")
struct CharacterSummaryRulesTests {
    private let sheet = """
    Charakter: Helene Barth

    - Klasse: Waldläuferin
    - Volk: Elfe
    - Hintergrund: Sie bewacht die Grenze.
    """

    // MARK: - Player name

    @Test("A player's name is kept when it is on the sheet and not the character's name", arguments: ["Jonas Reuter", "\"Jonas Reuter\"", " jonas reuter "])
    func playerOnSheet(player: String) {
        let sheet = sheet + "\n- Spieler: Jonas Reuter"

        #expect(CharacterSummaryGeneration.verifiedPlayerName(player, in: sheet, characterName: "Helene Barth").localizedStandardContains("Jonas Reuter"))
    }

    @Test("An invented player or the character's own name is dropped", arguments: ["", " ", "x", "Sam Miller", "Helene Barth", "Helene", String(repeating: "a", count: 61)])
    func playerDropped(player: String) {
        #expect(CharacterSummaryGeneration.verifiedPlayerName(player, in: sheet, characterName: "Helene Barth").isEmpty)
    }

    @Test("A missing player stays empty")
    func playerMissing() {
        #expect(CharacterSummaryGeneration.verifiedPlayerName(nil, in: sheet, characterName: "").isEmpty)
    }

    // MARK: - Race

    @Test("A common race the sheet never names becomes Human", arguments: [
        ("Elf", "German", "Mensch"), ("Elfe", "German", "Mensch"), ("Elfen", "German", "Mensch"), ("Elf", "English", "Human"),
        ("Zwerge", "German", "Mensch"), ("Orks", "German", "Mensch"), ("Magierin", "German", "Mensch"), ("Wizard", "English", "Human")
    ])
    func unnamedRace(race: String, language: String, expected: String) {
        let sheet = "Charakter: Anaja\n\n- Klasse: Magierin\n- Schütze: 3"

        #expect(CharacterSummaryGeneration.verifiedRace(race, in: sheet, outputLanguage: language) == expected)
    }

    @Test("A race on the sheet, in either language, a world race, an animal or Human stays", arguments: [
        ("Elfe", "- Species: Elf"), ("Half-Orc", "- Species: Half-Orc"),
        ("Gnom", "- Volk (Narrländer): Gnom"), ("Narrländer", "- Volk (Narrländer): Gnom"),
        ("Aquater", "Charakter: Aquater Kämpfer\n\n- Ini: 12"), ("Fjordzwerg", "- Volk: Fjordzwerg"),
        ("Brown bear", "Portrait tags: Bear, Cave\n\n- Bite: 2d6"), ("Mensch", "- Ini: 12"), ("Human", "- Ini: 12"),
        ("Menschen", "- Ini: 12"), ("Gnoll", "- Type: Gnoll"), ("Elfenbeinwächter", "- Wächter: Elfenbeinwächter"),
        ("Seeteufel", "Portrait tags: Character, SEETEUFEL"), ("Dragon", "- Type: Huge dragon"),
        ("Goblin", "- Type: Small humanoid (goblinoid)"), ("Elven", "- Species: Elf")
    ])
    func namedRace(race: String, sheet: String) {
        #expect(CharacterSummaryGeneration.verifiedRace(race, in: sheet, outputLanguage: "German") == race)
    }

    @Test("A race the sheet and portrait never name becomes Human", arguments: [
        ("Fjordzwerg", "German", "Mensch"), ("Kaiter", "German", "Mensch"), ("Halfling", "English", "Human"),
        ("Cyborg", "English", "Human"), ("", "English", "Human"), ("Hobgoblin", "English", "Human")
    ])
    func raceNotOnSheet(race: String, language: String, expected: String) {
        let sheet = "Charakter: Anaja\nPortrait tags: BARCAMAR, MAGIERIN\n\n- Schütze: 3\n- Type: goblinoid"

        #expect(CharacterSummaryGeneration.verifiedRace(race, in: sheet, outputLanguage: language) == expected)
    }

    @Test("A sheet in another language keeps a race it may have translated")
    func raceTranslatedFromOtherLanguage() {
        let sheet = "- Typ: Riesiger Drache"

        #expect(CharacterSummaryGeneration.verifiedRace("Dragon", in: sheet, outputLanguage: "English", inputLanguage: "German") == "Dragon")
        #expect(CharacterSummaryGeneration.verifiedRace("Dragon", in: sheet, outputLanguage: "English") == "Human")
        // A common race the sheet never names is replaced in every language.
        #expect(CharacterSummaryGeneration.verifiedRace("Dwarf", in: sheet, outputLanguage: "English", inputLanguage: "German") == "Human")
    }

    @Test("A race is in the text as a word, with a short ending, or as a glossary term", arguments: [
        ("Goblin", "goblinoid", true), ("Dragons", "Huge dragon", true), ("Elf", "Volk: Elfe", true),
        ("Half-Orc", "Volk: Halbork", true), ("Cave Bear", "Bear, Cave", true), ("Orc", "Orchestra", false),
        ("Fjordzwerg", "Volk: Zwerg", false), ("Zwerg", "Volk: Fjordzwerg", false), ("", "Elf", false),
        ("Ox", "Large ox", true), ("Ox", "Oxen", false)
    ])
    func raceInText(race: String, text: String, found: Bool) {
        #expect(CharacterTermGlossary.isRaceInText(race, in: text) == found)
    }

    @Test("German output keeps the sheet's German word for a common race", arguments: [
        ("Gnome", "Charakter: Gnom Jägerin\n\n- Ini: 10", "German", "Gnom"),
        ("Dwarf", "- Volk: Zwerg", "German", "Zwerg"),
        ("Dwarf", "- Volk: Zwerg", "English", "Dwarf"),
        ("Elf", "- Volk: Elfe", "German", "Elfe"),
        ("Elf", "- Volk: Elfe", "English", "Elf"),
        ("Gnom", "Charakter: Gnom Jägerin", "German", "Gnom"),
        ("Gnome", "Charakter: Gnom Jägerin", "English", "Gnome"),
        ("Fjordzwerg", "- Volk: Fjordzwerg", "German", "Fjordzwerg")
    ])
    func germanRaceWord(race: String, sheet: String, language: String, expected: String) {
        #expect(CharacterSummaryGeneration.verifiedRace(race, in: sheet, outputLanguage: language) == expected)
    }

    @Test("An occupation that only repeats the race counts as none", arguments: [
        ("Huge dragon", "Dragon", ""), ("Dragon", "Dragon", ""), ("Bear", "Cave bear", ""),
        ("Dwarf Fighter", "Dwarf", "Dwarf Fighter"), ("Pilot", "Human", "Pilot"), ("Beast", "Bear", "Beast")
    ])
    func occupationRepeatingRace(occupation: String, race: String, expected: String) {
        #expect(CharacterSummaryGeneration.occupation(occupation, characterName: "Ash", race: race, outputLanguage: "English") == expected)
    }

    @Test("An occupation that repeats the race falls back to the class in the name")
    func occupationRepeatingRaceFallsBackToName() {
        #expect(CharacterSummaryGeneration.occupation("Aquater", characterName: "Aquater Kämpfer", race: "Aquater", outputLanguage: "German") == "Kämpfer")
    }

    @Test("The race may also come from the portrait")
    func raceFromPortrait() {
        let sheet = "- Ini: 12\n\nPortrait: Eine Elfe mit Bogen."

        #expect(CharacterSummaryGeneration.verifiedRace("Elf", in: sheet, outputLanguage: "English") == "Elf")
        // German output writes the portrait's German word.
        #expect(CharacterSummaryGeneration.verifiedRace("Elf", in: sheet, outputLanguage: "German") == "Elfe")
    }

    // MARK: - Occupation

    @Test("An empty occupation is taken from a class word in the character's name", arguments: [
        ("Aquater Kämpfer", "German", "Kämpfer"), ("Aquater Kämpfer", "English", "Fighter"),
        ("Grimbart der Schmied", "German", "Schmied"), ("Brakka Ironvein", "German", ""), ("", "German", "")
    ])
    func occupationFromName(name: String, language: String, occupation: String) {
        #expect(CharacterSummaryGeneration.occupation(nil, characterName: name, outputLanguage: language) == occupation)
        #expect(CharacterSummaryGeneration.occupation("  ", characterName: name, outputLanguage: language) == occupation)
    }

    @Test("A class the model wrote as the race becomes the occupation when that is empty")
    func occupationFromRace() {
        #expect(CharacterSummaryGeneration.occupation("", characterName: "Anaja", race: "Magierin", outputLanguage: "German") == "Magierin")
        #expect(CharacterSummaryGeneration.occupation("", characterName: "Anaja", race: "Elf", outputLanguage: "German").isEmpty)
        #expect(CharacterSummaryGeneration.occupation("Heilerin", characterName: "Anaja", race: "Magierin", outputLanguage: "German") == "Heilerin")
    }

    @Test("The model's occupation wins over the name")
    func occupationFromModel() {
        #expect(CharacterSummaryGeneration.occupation(" Söldner ", characterName: "Aquater Kämpfer", outputLanguage: "German") == "Söldner")
    }

    // MARK: - Traits

    @Test("Trailing values and short labels leave a trait", arguments: [
        ("Strength 17", "Strength"), ("Medizin 70", "Medizin"), ("Weapon: Harpoon", "Harpoon"),
        ("60 ft cone", "60 ft cone"), ("Initiative +2", "Initiative"), ("Bite 2d10", "Bite"), ("Nimble Escape", "Nimble Escape"),
        ("Hochseefahrt", "Hochseefahrt"), ("17", "17"), ("Schlag+WB+mag", "Schlag"), ("Geschicklichkeit+2", "Geschicklichkeit"),
        ("+2 Initiative", "Initiative"), ("18 Geschicklichkeit", "Geschicklichkeit"), ("30 ft", "30 ft"),
        ("Speer (WB", "Speer"), ("Speer (WB+1)", "Speer"), ("Schuppen (PA 1)", "Schuppen"), ("Volk (Narrländer)", "Volk"),
        ("(Wurf-) Dolch", "(Wurf-) Dolch"), ("3d10 fire", "fire")
    ])
    func cleanedTrait(trait: String, cleaned: String) {
        #expect(CharacterSummaryGeneration.cleanedTrait(trait) == cleaned)
    }

    @Test("Values, labels and generic words are no trait", arguments: ["", " ", "3", "+2", "1W8", "Background", "Hintergrund", "WERTE"])
    func uselessTrait(trait: String) {
        #expect(!CharacterSummaryGeneration.isUsefulTrait(trait))
    }

    @Test("Real traits are kept", arguments: ["Schiessen", "Magieresistent", "Strength", "60 ft cone", "Keen Smell"])
    func usefulTrait(trait: String) {
        #expect(CharacterSummaryGeneration.isUsefulTrait(trait))
    }

    @Test("A class in the portrait tags is the occupation when the model gives none")
    func occupationFromPortraitTags() {
        let text = "Charakter: Anaja\n\n- Talente\n- Kämpfer: 0\n\nPortrait: Kampagne\nPortrait tags: BARCAMAR, Character, MAGIERIN"
        let tags = CharacterSummaryAnalyzer.portraitTagsLine(in: text)

        #expect(tags == "Portrait tags: BARCAMAR, Character, MAGIERIN")
        #expect(CharacterSummaryGeneration.occupation(nil, characterName: "Anaja", portraitTags: tags, outputLanguage: "German") == "Magierin")
        #expect(CharacterSummaryAnalyzer.portraitTagsLine(in: "- Kämpfer: 0").isEmpty)
    }

    @Test("A label in front of a sentence stays, so the sentence is not passed off as a trait")
    func labelBeforeSentence() {
        let trait = "Background: A former mine guard who searches for the forge"

        #expect(CharacterSummaryGeneration.cleanedTrait(trait) == trait)
    }

    // MARK: - Traits checked against the sheet

    private static func sheetText(_ entries: [(String, String)], portraitDescription: String = "", portraitTags: [String] = []) -> String {
        TextSummaryExtractionFormatter.formatCharacter(
            title: "Character",
            name: "Vex",
            entries: entries.map { (name: $0.0, content: $0.1) },
            portraitDescription: portraitDescription,
            portraitTags: portraitTags
        )
    }

    private let monsterSheet = sheetText([
        ("Type", "Large beast"),
        ("Frost Spit", "A 30 ft line of ice, 2d8 cold damage, usable once per day."),
        ("Weapon", "Rusty Halberd of the Old Kings, 1d10+2"),
        ("Background", "Guards the bridge to the frozen pass for a forgotten lord.")
    ])

    @Test("The sheet's entries and values are read from the formatted text")
    func sheetEntries() {
        let entries = CharacterSummaryGeneration.sheetEntries(in: Self.sheetText([("Talente", ""), ("Schütze", "3")], portraitTags: ["Bear"]))

        #expect(entries == [
            CharacterSummaryGeneration.SheetEntry(name: "Talente", value: ""),
            CharacterSummaryGeneration.SheetEntry(name: "Schütze", value: "3")
        ])
    }

    @Test("A game-mechanics piece of a value becomes the value's name", arguments: ["30 ft line", "A 30 ft line", "usable once per day"])
    func mechanicsPieceBecomesEntryName(trait: String) {
        #expect(CharacterSummaryGeneration.traits([trait], in: monsterSheet) == ["Frost Spit"])
    }

    @Test("A long trait that is a weapon or a label's sentence, or no piece of a value, goes", arguments: [
        "Rusty Halberd of the Old Kings", "Guards the bridge to the pass", "Very big and very cold"
    ])
    func longTraitDropped(trait: String) {
        #expect(CharacterSummaryGeneration.traits([trait, "Frost Spit"], in: monsterSheet) == ["Frost Spit"])
    }

    @Test("A short trait with a number that is on no value stays")
    func mechanicsNotOnSheet() {
        #expect(CharacterSummaryGeneration.traits(["Level 20 hero", "3 arms"], in: monsterSheet) == ["Level 20 hero", "arms"])
    }

    @Test("A new word built on an entry's name becomes that name", arguments: [
        ("Schießfähigkeit", "Schiessen"), ("Schuppenhaut", "Schuppen"), ("Schießen", "Schießen"), ("Laufen", "Laufen"), ("Mut", "Mut")
    ])
    func wordBuiltOnEntryName(trait: String, expected: String) {
        let sheet = Self.sheetText([("Schiessen", "14"), ("Laufen", "5,5"), ("Schuppen (PA+1)", ""), ("Ini", "12")])

        #expect(CharacterSummaryGeneration.traits([trait], in: sheet) == [expected])
    }

    @Test("An ordinary weapon goes when another trait remains")
    func ordinaryWeaponDropped() {
        let sheet = Self.sheetText([
            ("Schiessen", "14"), ("Spiess (WB+1)", ""), ("Schuppen (PA+1)", ""),
            ("Waffe", "Kurzbogen, 1W6"), ("Dolch", "Schlagen+WB")
        ])

        #expect(CharacterSummaryGeneration.traits(["Spiess (WB", "Schiessen"], in: sheet) == ["Schiessen"])
        #expect(CharacterSummaryGeneration.traits(["Kurzbogen", "Schuppen"], in: sheet) == ["Schuppen"])
        #expect(CharacterSummaryGeneration.traits(["Dolch", "Schiessen"], in: sheet) == ["Schiessen"])
        #expect(CharacterSummaryGeneration.traits(["Spiess", "Dolch"], in: sheet) == ["Spiess", "Dolch"])
    }

    @Test("A weapon the portrait shows and a natural attack stay")
    func specialWeaponKept() {
        let sheet = Self.sheetText(
            [("Weapon", "Heavy Trident, 2d6"), ("Bite", "+6 to hit, 1d8+4 piercing"), ("Strength", "18")],
            portraitDescription: "A sailor with a trident on a ship.",
            portraitTags: ["Sea"]
        )

        #expect(CharacterSummaryGeneration.traits(["Heavy Trident", "Strength"], in: sheet) == ["Heavy Trident", "Strength"])
        #expect(CharacterSummaryGeneration.traits(["Bite", "Strength 18"], in: sheet) == ["Bite", "Strength"])
    }

    @Test("A trait copied from a sheet in another language is untranslated and goes")
    func untranslatedTraitDropped() {
        let sheet = Self.sheetText([("Geschicklichkeit", "18"), ("Begleiter", "Ein grauer Wolf")])
        let traits = ["18 Geschicklichkeit", "Grauer Wolf", "Wolf companion", "High agility"]

        #expect(CharacterSummaryGeneration.traits(traits, in: sheet, sheetInOtherLanguage: true) == ["Wolf companion", "High agility"])
        #expect(CharacterSummaryGeneration.traits(traits, in: sheet) == ["Geschicklichkeit", "Grauer Wolf"])
    }

    @Test("Repeated and useless traits go, at most two remain")
    func traitsDeduplicated() {
        #expect(CharacterSummaryGeneration.traits(["30 ft line", "2d8 cold", "Frost Spit", "Background", "Large", "Beast"], in: monsterSheet) == ["Frost Spit", "cold"])
    }

    // MARK: - Glossary

    @Test("German class and race words on the sheet get their game term")
    func glossaryHints() {
        let hints = CharacterTermGlossary.hints(in: sheet, outputLanguage: "English")

        #expect(hints == [
            "\"Waldläuferin\" is the class Ranger.",
            "\"Elfe\" is the race Elf."
        ])
    }

    @Test("German output needs no glossary")
    func glossaryGermanOutput() {
        #expect(CharacterTermGlossary.hints(in: sheet, outputLanguage: "German").isEmpty)
    }

    @Test("Only whole words match: world-specific races and longer words stay untouched", arguments: [
        "Volk: Fjordzwerg", "Beruf: Wirtschafter", "Stufe: elf", "Waffe: Zwergenaxt", "Klasse: Ranger"
    ])
    func glossaryWholeWords(text: String) {
        #expect(CharacterTermGlossary.matches(in: text).isEmpty)
    }

    @Test("Male forms and races match case insensitively")
    func glossaryMaleForms() {
        let matches = CharacterTermGlossary.matches(in: "- Klasse: krieger\n- Volk: ZWERG")

        #expect(matches.map(\.english) == ["Fighter", "Dwarf"])
    }

    @Test("The prompt block lists the hints only when there are some")
    func glossaryPromptBlock() {
        let text = CharacterSummaryAnalyzer.glossaryText(for: sheet, outputLanguage: "English")

        #expect(text.hasPrefix("\nWords on this sheet and their game terms, to write in English:\n- \"Waldläuferin\""))
        #expect(CharacterSummaryAnalyzer.glossaryText(for: "- Class: Bard", outputLanguage: "English").isEmpty)
    }

    @Test("Every glossary word is unique, so a sheet word maps to one term")
    func glossaryUniqueWords() {
        let words = CharacterTermGlossary.terms.map { $0.german.lowercased() }

        #expect(Set(words).count == words.count)
    }
}

#endif
