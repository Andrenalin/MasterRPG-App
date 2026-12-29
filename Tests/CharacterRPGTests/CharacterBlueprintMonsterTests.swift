// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)

import Testing

@testable import CharacterRPG

@Suite("Monster on a blueprint")
struct CharacterBlueprintMonsterTests {
    private func numbers(_ names: String...) -> [CharacterBlueprintMonster.Slot] {
        names.map { CharacterBlueprintMonster.Slot(name: $0, isNumber: true) }
    }

    @Test("The abbreviations of Dungeonslayers find the entries they shorten")
    func abbreviations() {
        let slots = numbers("Körper", "Agilität", "Geist", "Stärke", "Härte", "Bewegung", "Geschick", "Verstand", "Aura")
        // GE stands before GEI in the book: the longer one still goes first.
        let matches = CharacterBlueprintMonster.matches(of: ["KÖR", "AGI", "ST", "HÄ", "BE", "GE", "VE", "GEI", "AU"], in: slots)

        #expect(matches == [
            "kör": "körper", "agi": "agilität", "gei": "geist", "st": "stärke", "hä": "härte", "be": "bewegung", "ge": "geschick",
            "ve": "verstand", "au": "aura",
        ])
    }

    @Test("The same name goes before an abbreviation")
    func sameName() {
        let matches = CharacterBlueprintMonster.matches(of: ["Abwehr", "AB"], in: numbers("Abwehr", "Abklingzeit"))

        #expect(matches == ["abwehr": "abwehr", "ab": "abklingzeit"])
    }

    @Test("What fits two entries, a text or no abbreviation stays on its own")
    func unclear() {
        let slots = numbers("Geist", "Geschick", "Entfernung") + [CharacterBlueprintMonster.Slot(name: "Volk", isNumber: false)]

        #expect(CharacterBlueprintMonster.matches(of: ["GE", "VO", "Ent", "EP"], in: slots).isEmpty)
    }
}

#endif
