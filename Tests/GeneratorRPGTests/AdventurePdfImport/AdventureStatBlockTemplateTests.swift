// @copyright André Trettin

#if !os(tvOS)

import Foundation
import Testing

@testable import GeneratorRPG

/// A stat block read into the structure of a reference Character or into groups, by the code of "New Character from PDF".
@MainActor
@Suite("Adventure stat block template")
struct AdventureStatBlockTemplateTests {
    private func creature(_ values: [(String, String)]) -> AdventureCharacter {
        let entries = values.map { CharacterSheetEntries.entry(name: $0.0, value: $0.1) }
        let result = CharacterImportResult(sections: [CharacterImportResult.Section(id: UUID(), title: "", entries: entries)], pendingDice: [])
        return AdventureCharacter(segmentIndex: 0, name: "Goblin", sectionIndex: 0, page: 3, result: result, description: "")
    }

    private func entry(_ name: String, _ kind: CharacterTemplate.ValueKind = .number) -> CharacterTemplate.Entry {
        CharacterTemplate.Entry(name: name, kind: kind, supportsDice: false)
    }

    /// Körper, Agilität and Lebenspunkte of the Character itself, and a group "Waffen".
    private var template: CharacterTemplate {
        CharacterTemplate(sections: [
            CharacterTemplate.Section(title: "", entries: [entry("Körper"), entry("Agilität"), entry("Lebenspunkte")]),
            CharacterTemplate.Section(title: "Waffen", entries: [entry("Axt", .text), entry("Dolch", .text)])
        ])
    }

    @Test("The entries of the block go into the reference's groups and order, and nothing is lost")
    func result() async {
        // The sheet import matches a label to an entry by its name, without case and accents; the label keeps its spelling.
        let block = creature([("Lebenspunkte", "20"), ("körper", "8"), ("AGILITAT", "7"), ("Axt", "WB+1"), ("Dunkelsicht", "Sieht im Dunkeln.")])

        let imported = await AdventureStatBlockTemplate.result(for: block, template: template)

        let own = imported.sections.first { $0.title.isEmpty }?.entries ?? []
        // In the order of the reference, not of the block.
        #expect(own.map(\.name).starts(with: ["körper", "AGILITAT", "Lebenspunkte"]))
        #expect(own.first { $0.name == "körper" }?.kind == .number)
        #expect(own.first { $0.name == "körper" }?.value == "8")
        // Unknown to the reference: an entry of the Character itself, not of the group before it.
        #expect(own.contains { $0.name == "Dunkelsicht" })
        let weapons = imported.sections.first { $0.title == "Waffen" }?.entries ?? []
        #expect(weapons.map(\.name) == ["Axt"])
        #expect(weapons.first?.value == "WB+1")
        let names = imported.sections.flatMap(\.entries).map(\.name)
        #expect(Set(names) == ["körper", "AGILITAT", "Lebenspunkte", "Axt", "Dunkelsicht"])
    }

    @Test("A label the reference does not have is not sorted by the words of a sheet")
    func abbreviationsStayOwn() async {
        // On a sheet `ST` is an attribute, `EP` is currency and weapons and armor are groups; on a stat block they are numbers
        // and a row of the Character, so the reference's words alone place a label.
        let block = creature([("Körper", "5"), ("ST", "2"), ("GE", "1"), ("Bewaffnung / Panzerung", "Luftstoß (WB+1)"), ("EP", "53")])

        let imported = await AdventureStatBlockTemplate.result(for: block, template: template)

        #expect(imported.sections.map(\.title) == [""])
        #expect(imported.sections.first?.entries.map(\.name) == ["Körper", "ST", "GE", "Bewaffnung / Panzerung", "EP"])
    }

    @Test("Without a reference the values go into the groups of a sheet, read with the words of stat blocks")
    func grouped() async {
        let block = creature([
            ("KÖR", "8"), ("AGI", "6"), ("ST", "3"), ("Lebenskraft", "24"), ("Abwehr", "12"),
            ("Bewaffnung", "Axt (WB+1)"), ("Panzerung", "Helm (PA+1)"), ("EP", "53"), ("Beute", "Fell"),
            ("Angriff mit Gold", "Blendet."), ("Dunkelsicht", "Sieht im Dunkeln."),
        ])

        let imported = await AdventureStatBlockTemplate.result(for: block, template: nil)

        #expect(imported.sections.map(\.title) == ["", "Attribute", "Kampfwerte", "Waffen", "Rüstungen", "Ausrüstung"])
        // Experience is no coin, and an ability stays on the Character also when it names a word of a group.
        #expect(imported.sections.map { $0.entries.map(\.name) } == [
            ["EP", "Angriff mit Gold", "Dunkelsicht"], ["KÖR", "AGI", "ST"], ["Lebenskraft", "Abwehr"],
            ["Bewaffnung"], ["Panzerung"], ["Beute"],
        ])
    }

    @Test("A stat block with nothing the reference knows keeps all its entries")
    func nothingShared() async {
        let block = creature([("KÖR", "5"), ("AGI", "7")])

        let imported = await AdventureStatBlockTemplate.result(for: block, template: template)

        #expect(Set(imported.sections.flatMap(\.entries).map(\.name)) == ["KÖR", "AGI"])
    }
}

#endif
