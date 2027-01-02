// @copyright André Trettin

import Foundation
import Testing

@testable import GeneratorRPG

/// The stat blocks of an adventure read into the entries of a Character.
@Suite("Adventure stat block reader")
struct AdventureStatBlockReaderTests {
    private func entries(_ text: String) throws -> (entries: [CharacterImportResult.Entry], description: String) {
        let parsed = try #require(AdventureStatBlockReader.parse(text))
        return (parsed.result.sections.flatMap(\.entries), parsed.description)
    }

    private let krieger = """
    KÖR: 8 AGI: 7 GEI: 5 ST: 5 BE: 1 VE: 1 HÄ: 4 GE: 0 AU: 0

    Bewaffnung Panzerung Axt (WB+1) Metallhelm (PA+1, I-1) Kettenpanzer (PA+2, L-0,5m) Talente: Parade I, Einstecker I

    Beute: BW: 1A:5, 1B:20+2, 1C:10 GH: 6 GK: no EP: 78
    """

    @Test("A label with a whole number is a number entry, any other value is text")
    func kinds() throws {
        let result = try entries(krieger).entries
        let byName = Dictionary(uniqueKeysWithValues: result.map { ($0.name, $0) })
        #expect(byName["KÖR"]?.kind == .number)
        #expect(byName["KÖR"]?.value == "8")
        #expect(byName["EP"]?.value == "78")
        #expect(byName["GK"]?.kind == .text)
        #expect(byName["GK"]?.value == "no")
    }

    @Test("The weapons under Bewaffnung and the armor under Panzerung are two entries")
    func equipment() throws {
        let result = try entries(krieger).entries
        #expect(result.first { $0.name == "Bewaffnung" }?.value == "Axt (WB+1)")
        #expect(result.first { $0.name == "Panzerung" }?.value == "Metallhelm (PA+1, I-1), Kettenpanzer (PA+2, L-0,5m)")
        #expect(!result.contains { $0.name == "Bewaffnung / Panzerung" })
        #expect(result.first { $0.name == "Talente" }?.value == "Parade I, Einstecker I")
    }

    @Test("A list that is only armor leaves no entry for the weapons; a dash over it is no weapon")
    func armorOnly() throws {
        let result = try entries("KÖR: 4 AGI: 6 GEI: 8 ST: 0\n\nBewaffnung\n\nPanzerung - Keine feste Gestalt\n\n(PA+8)").entries
        #expect(result.first { $0.name == "Panzerung" }?.value == "Keine feste Gestalt (PA+8)")
        #expect(!result.contains { $0.name == "Bewaffnung" })
    }

    @Test("A bonus whose 0 was read as a letter is written with the 0")
    func equipmentBonusRead() throws {
        let result = try entries("KÖR: 4 AGI: 6 GEI: 8 ST: 0\n\nBewaffnung Panzerung Wahrheit (WB+o) Wissen (PA+O)").entries
        #expect(result.first { $0.name == "Bewaffnung" }?.value == "Wahrheit (WB+0)")
        #expect(result.first { $0.name == "Panzerung" }?.value == "Wissen (PA+0)")
    }

    @Test("Abilities that the reading ran together are entries of their own")
    func runTogetherAbilities() throws {
        let block = """
        KÖR: 4 AGI: 6 GEI: 8 ST: 0

        Bewaffnung Panzerung Wahrheit (WB+0) Wissen (PA+0) Fliegen: Kann, statt zu laufen, mit doppeltem Laufen-Wert fliegen. Geistesimmun: Immun gegen geistesbeeinflussende Effekte (Bezauberungen, Hypnose usw.).

        Körperlos: Angriffe mit normalen Waffen sind wirkungslos. Schweben: Kann, statt zu laufen, auch schweben. Schwarm (fliegende Bücher): Gilt als einzelner Gegner.
        """
        let result = try entries(block).entries
        #expect(result.first { $0.name == "Fliegen" }?.value == "Kann, statt zu laufen, mit doppeltem Laufen-Wert fliegen.")
        #expect(result.first { $0.name == "Geistesimmun" }?.value == "Immun gegen geistesbeeinflussende Effekte (Bezauberungen, Hypnose usw.).")
        #expect(result.first { $0.name == "Körperlos" }?.value == "Angriffe mit normalen Waffen sind wirkungslos.")
        #expect(result.first { $0.name == "Schweben" }?.value == "Kann, statt zu laufen, auch schweben.")
        #expect(result.first { $0.name == "Schwarm (fliegende Bücher)" }?.value == "Gilt als einzelner Gegner.")
        #expect(result.first { $0.name == "Panzerung" }?.value == "Wissen (PA+0)")
    }

    @Test("A stat label after a sentence is read by its own rule, and the first word of a paragraph is no cut")
    func abilityCutsLeaveLabels() {
        #expect(AdventureStatBlockReader.abilityParagraphs(in: "Angst II: Kann Angst erzeugen. Beute: BW 2Z:20") == ["Angst II: Kann Angst erzeugen. Beute: BW 2Z:20"])
        #expect(AdventureStatBlockReader.abilityParagraphs(in: "Fliegen: Kann fliegen. Schweben: Kann schweben.") == ["Fliegen: Kann fliegen. ", "Schweben: Kann schweben."])
        // The name must follow a sentence or a bracket; in the middle of a sentence it is part of the text.
        #expect(AdventureStatBlockReader.abilityParagraphs(in: "Immun gegen Effekte wie Hypnose: sie wirkt nicht.") == ["Immun gegen Effekte wie Hypnose: sie wirkt nicht."])
    }

    @Test("A long label takes its text up to the next label, a short label only its value")
    func values() throws {
        let result = try entries(krieger).entries
        #expect(result.first { $0.name == "Talente" }?.value == "Parade I, Einstecker I")
        #expect(result.first { $0.name == "Beute" }?.value == "BW: 1A:5, 1B:20+2, 1C:10")
        #expect(result.first { $0.name == "GH" }?.value == "6")
    }

    @Test("The value of a label may stand in the next paragraph")
    func valueInNextParagraph() throws {
        let result = try entries("KÖR: 6 AGI: 6 GEI: 8 ST: 0\n\nBeute:\n\nBW: 1A:8, 1M:9 GH: 3 GK: no EP: 106").entries
        #expect(result.first { $0.name == "Beute" }?.value == "BW: 1A:8, 1M:9")
        #expect(result.first { $0.name == "EP" }?.value == "106")
    }

    @Test("An ability after the numbers is an entry of its own")
    func ability() throws {
        let result = try entries(krieger + "\n\nSturmangriff: Wird mindestens eine Distanz gerannt, kann noch ein Angriff erfolgen.").entries
        #expect(result.last?.name == "Sturmangriff")
        #expect(result.last?.value.hasPrefix("Wird mindestens") == true)
    }

    @Test("A list of spells with brackets is no ability; it goes on with the items before it")
    func bracketsAreNoAbility() throws {
        let result = try entries("KÖR: 6 AGI: 6 GEI: 8 ST: 0\n\nBewaffnung Panzerung Kampfstab (WB+1)\n\nHeilende Aura (PW: 14), Magische Waffe (PW: 13)").entries
        #expect(!result.contains { $0.name.contains("(PW") })
        #expect(result.first { $0.name == "Bewaffnung / Panzerung" }?.value.contains("Heilende Aura") == true)
    }

    @Test("What follows the value of a short label (the description) is not its value; it goes to the description")
    func descriptionAfterValue() throws {
        let parsed = try entries("KÖR: 5 AGI: 7 GEI: 8 ST: 1 GH: 6 GK: no EP: 87 Der älteste der Geschwister wirkt gemütlich.")
        #expect(parsed.entries.first { $0.name == "EP" }?.value == "87")
        #expect(parsed.description == "Der älteste der Geschwister wirkt gemütlich.")
    }

    @Test("A label a block names twice (two creatures cut into one) keeps the first value; the second goes to the description")
    func duplicateLabels() throws {
        let parsed = try entries("KÖR: 6 AGI: 8 ST: 2 BE: 4 ST: 4 BE: 2 KÖR: 8")
        #expect(parsed.entries.first { $0.name == "ST" }?.value == "2")
        #expect(parsed.entries.filter { $0.name == "ST" }.count == 1)
        #expect(parsed.description.contains("ST: 4"))
    }

    @Test("Text with no label makes no Character")
    func noLabels() {
        #expect(AdventureStatBlockReader.parse("Ein langer Gang führt nach Norden.") == nil)
    }

    @Test("Labels with no numbers (the headings of a blank character sheet) make no Character")
    func blankSheet() {
        let sheet = "LP-VERWALTUNG START/MAX.WERT GESTEIGERT BESONDERES GESAMT STÄRKE / + ST ( LP) / + HÄ (LP) / + BE ( LP) / + GE ( LP) / + VE ( LP) / + AU ( LP) LK: Zauber"
        #expect(AdventureStatBlockReader.parse(sheet) == nil)
        // One number is not enough either; two are.
        #expect(AdventureStatBlockReader.parse("Talente: Parade I GH: 6") == nil)
        #expect(AdventureStatBlockReader.parse("Talente: Parade I GH: 6 EP: 78") != nil)
    }

    @Test("The name of a creature is written as a name: small capitals and capitals alike")
    func names() {
        #expect(TablePdfNaming.creatureName("KriegEr dEr Karta (KRI 2)") == "Krieger der Karta (KRI 2)")
        #expect(TablePdfNaming.creatureName("GNOLLKRIEGER") == "Gnollkrieger")
        #expect(TablePdfNaming.creatureName("GnoLLJägEr") == "Gnolljäger")
        #expect(TablePdfNaming.creatureName("Balthus Eichblatt") == "Balthus Eichblatt")
    }

    @Test("The name of a creature is the last part of a title that has the chapter or the values in front", arguments: [
        ("Bestiarium D – Kriegsdämon", "Kriegsdämon"), ("88 14 4 3 – Adler", "Adler"), ("KÖR: 6 AGI: 8 GEI: 0 – Skelett", "Skelett"),
        ("Elementare – Bestiarium E – Erdelementar I", "Erdelementar I"), ("Bestiarium M - O – Oger", "Oger"), ("GNOLLKRIEGER", "Gnollkrieger"),
        ("Aquater-Kämpfer(in)", "Aquater-Kämpfer(in)"),
    ])
    func titleToName(title: String, name: String) {
        #expect(AdventureStatBlockReader.creatureName(from: title) == name)
    }

    @Test("A title that is only values, or a letter or two, is no name", arguments: ["KÖR: 16 AGI: 6 GEI: 1", "63 14 14 10 14 17", "Kreaturenbeispiele – EN", "-"])
    func noName(title: String) {
        #expect(AdventureStatBlockReader.creatureName(from: title) == nil)
    }

    @Test("An English stat block is read by its short names")
    func english() throws {
        let result = try entries("BOD: 8 MOB: 6 MND: 2 ST: 4 CO: 3 AG: 1 DX: 0\n\nHP: 21 DEF: 12 XP: 45 Size: no").entries
        let byName = Dictionary(uniqueKeysWithValues: result.map { ($0.name, $0.value) })
        #expect(byName["BOD"] == "8")
        #expect(byName["MND"] == "2")
        #expect(byName["XP"] == "45")
        #expect(byName["Size"] == "no")
    }

    @Test("The stat blocks of a classified text are Characters named after their section")
    func charactersInText() throws {
        let sections = [
            AdventureTextSection(title: "Einleitung", content: "Es war einmal.", firstPage: 1, lastPage: 1),
            AdventureTextSection(title: "GNOLLKRIEGER", content: krieger.replacingOccurrences(of: "\n\n", with: "\n\n"), firstPage: 3, lastPage: 3),
        ]
        let text = AdventureText(sections: sections, report: AdventureTextReport(pages: [], issues: [], language: "de", languageConfidence: 1, removedRunningLines: [], continuedParagraphs: 0, pictureTitleCount: 0))
        let characters = AdventureStatBlockReader.characters(in: text, classification: text.classified())
        let character = try #require(characters.first)
        #expect(characters.count == 1)
        #expect(character.name == "Gnollkrieger")
        #expect(character.sectionIndex == 1)
        #expect(character.page == 3)
    }
}
