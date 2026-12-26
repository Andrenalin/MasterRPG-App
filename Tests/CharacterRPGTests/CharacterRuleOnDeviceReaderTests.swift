// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)

import CoreRPG
import Foundation
import Testing

@testable import CharacterRPG

/// What the code checks of the on-device model's reading of a Rule, without the model.
@Suite("Character rule on-device reader")
struct CharacterRuleOnDeviceReaderTests {
    private func reader(_ text: String, title: String = "Volk", tables: [CharacterRuleTable] = []) -> CharacterRuleOnDeviceReader {
        CharacterRuleOnDeviceReader(
            entry: CharacterCreationRule.Step(id: UUID(), title: title, text: text), number: 0, tables: tables,
            choices: [.init(name: "Volk", options: ["Elf", "Mensch", "Zwerg"])], names: [], isLevelUp: false
        )
    }

    @Test("A case is matched with the options chosen before, junk is dropped")
    func conditions() {
        let elf = RuleStepCondition(name: "Volk", value: "Elf")
        #expect(reader("Elfen erhalten +1.").condition("Elfen", "") == elf)
        #expect(reader("Elfen erhalten +1.").condition("", "") == elf)
        #expect(reader("Zwerge erhalten HÄ +1, Menschen KÖR +1.").condition("Zwerge", "#") == RuleStepCondition(name: "Volk", value: "Zwerg"))
        #expect(reader("Every new hero starts with 50 gold.").condition("new hero", "start") == nil)
        #expect(reader("Krieger erhalten +2.").condition("Klasse", "Krieger") == RuleStepCondition(name: "Klasse", value: "Krieger"))
    }

    @Test("One name for a spread is a bonus, a spread without a limit allows all points")
    func splits() {
        let subject = reader("")
        let bonus = subject.action(GeneratedRuleSplit(names: ["Lernpunkte"], total: 2, minimum: 0, maximum: 2))
        #expect(bonus.kind == "add" && bonus.amount == 2)
        let spread = subject.action(GeneratedRuleSplit(names: ["A", "B"], total: 8, minimum: 0, maximum: 0))
        #expect(spread.kind == "spread" && spread.maximum == 8)
    }

    @Test("A formula that is a number is a set value, one of itself is none")
    func formulas() {
        let subject = reader("")
        #expect(subject.action(GeneratedRuleFormula(name: "Gold", expression: "50"))?.kind == "set")
        #expect(subject.action(GeneratedRuleFormula(name: "Vitality", expression: "Vitality + 3")) == nil)
        #expect(subject.action(GeneratedRuleFormula(name: "LK", expression: "KÖR + 10"))?.kind == "formula")
    }

    @Test("A choice named after an option takes the entry's title; a linked Table makes it a pick")
    func choices() {
        let draft = GeneratedRuleChoice(
            name: "Elf", options: ["Elf", "Mensch"], table: -1, count: 1, countFrom: "", whenName: "", whenValue: "", fromLevel: 0
        )
        let listed = reader("Wähle: Elf oder Mensch.").action(draft)
        #expect(listed.kind == "choose" && listed.name == "Volk")
        let table = CharacterRuleTable(link: "[Volk](RPG://x)", name: "Volk", rows: [("Elf", "")])
        let picked = reader("Wähle.", tables: [table]).action(draft)
        #expect(picked.kind == "pick" && picked.table == 0)
        let other = CharacterRuleTable(link: "[Waffen](RPG://y)", name: "Waffen", rows: [("Axt", "")])
        #expect(reader("Wähle: Elf oder Mensch.", tables: [other]).action(draft).kind == "choose")
    }
}

#endif
