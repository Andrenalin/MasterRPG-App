// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import Testing

@testable import CharacterRPG

/// Spells, weapons and armor taken from list Rules: what is calculated and bought, what is proposed for them, and how the
/// steps of a Rule are changed to take from them.
@MainActor
@Suite("Character entries from list Rules")
struct CharacterRuleListPlanTests {

    private let weaponsId = UUID()
    private var weaponsLink: String { LinkBuilder.markdown(name: "Waffen", module: .rule, itemId: weaponsId) }

    private var weapons: CharacterRuleTable {
        CharacterRuleTable(link: weaponsLink, name: "Waffen", rows: [], list: [
            CharacterRuleList.Entry(id: UUID(), name: "Dolch", text: "WB: +0\nPreis: 2GM\nProbe: Schlagen"),
            CharacterRuleList.Entry(id: UUID(), name: "Zweihänder", text: "WB: +3\nPreis: 40GM\nProbe: Schlagen")
        ])
    }

    @Test("A calculation takes the line's value and the entry's numbers", arguments: [
        ("{Probe} + ZB", "+1", "Zaubern + 1"),
        ("{Probe} + ZB", "-2", "Zaubern - 2"),
        ("{Probe} + ZB", "+0 (magisch)", "Zaubern + 0")
    ])
    func calculation(expression: String, bonus: String, expected: String) {
        let lines = ["probe": "Zaubern", "zb": bonus]

        #expect(CharacterRuleCalculation.expression(expression, lines: lines) == expected)
    }

    @Test("The name of a line alone is no calculation, and a missing line takes its term with it")
    func lineOrNothing() {
        #expect(CharacterRuleCalculation.expression("ZB", lines: ["zb": "+1"]) == nil)
        #expect(CharacterRuleCalculation.expression("", lines: [:]) == nil)
        #expect(CharacterRuleCalculation.expression("{Probe} + ZB", lines: ["zb": "2"]) == "2")
    }

    @Test("A price counts silver as a tenth, and is paid in whole coins", arguments: [
        ("8GM", 8), ("2SM", 1), ("1GM 5SM", 2), ("650 GM", 650)
    ])
    func price(line: String, cost: Int) {
        #expect(CharacterRuleCalculation.cost(line) == cost)
    }

    private func purchase() -> CharacterCreationRule {
        let money = CharacterCreationRule.Step(id: UUID(), title: "GM", text: "", step: RuleStep(kind: .set, name: "GM", expression: "10"))
        let choice = CharacterCreationRule.Step(
            id: UUID(), title: "Waffe", text: "",
            step: RuleStep(
                kind: .choice, name: "Waffen", tables: [RuleStepTable(link: weaponsLink)], paidFrom: "GM", priceLine: "Preis"
            )
        )
        let write = CharacterCreationRule.Step(
            id: UUID(), title: "Waffen", text: "",
            step: RuleStep(kind: .write, name: "Waffen", expression: "{Probe} + WB", dice: "D20"), parentId: choice.id
        )
        return CharacterCreationRule(id: UUID(), name: "Creation", steps: [money, choice, write])
    }

    @Test("Only what the money covers is bought, its price is taken, and the entry calculates with a die")
    func buys() throws {
        var composed = CharacterRuleComposer.compose(
            creation: purchase(), levelUp: nil, level: 1, tables: [weapons], blueprint: { _ in nil }
        )
        var random = SeededGenerator(seed: 1)
        composed.run.rollAll(using: &random)

        let entry = try #require(composed.run.entryValues.first)
        #expect(composed.run.entryValues.count == 1)
        #expect(entry.name == "Dolch")
        #expect(entry.expression == "Schlagen + 0")
        #expect(entry.dice == "D20")
        #expect(composed.run.values["gm"] == "8")
        let sheet = composed.sheet
        #expect(sheet.groups == ["Waffen"])
        #expect(sheet.fields.first { $0.id == "dolch" }?.expression == "Schlagen + 0")
        // What the calculation names and no step gives is a number of the Character.
        #expect(sheet.fields.contains { $0.id == "schlagen" })
        #expect(sheet.values(from: ["schlagen": "5"])["dolch"] == "5")
    }

    @Test("A list is a kind by its name; a Table of classes or schools is none", arguments: [
        ("Talentbeschreibungen", CharacterRuleListPlan.Kind.talents), ("Liste der Zaubersprüche", .spells),
        ("Waffen", .weapons), ("Rüstungen", .armor), ("Zauberschule", .other), ("Heldenklasse", .other), ("Volk", .other)
    ])
    func kind(name: String, expected: CharacterRuleListPlan.Kind) {
        #expect(CharacterRuleListPlan.Kind(listName: name) == expected)
    }

    @Test("A sheet gives the group titles, the bonus column and the values to roll with")
    func hints() {
        let hints = CharacterRuleSheetHints(pairs: [
            CharacterSheetPair(label: "ZAUBERN", value: "15", page: 1),
            CharacterSheetPair(label: "ZIELZAUBER", value: "8", page: 1),
            CharacterSheetPair(label: "Heilende Hand", value: "ZB: +1; GESAMT: 17; ABKL.: 0", page: 1, table: "ZAUBER")
        ])
        let plan = CharacterRuleListPlan.proposed(
            listName: "Liste der Zaubersprüche",
            entries: [("Heilende Hand", "Type: Zauber\nZB: +1"), ("Feuerstrahl", "Type: Zielzauber\nZB: +2")],
            hints: hints, language: "de"
        )

        #expect(plan.group == "Zauber")
        #expect(plan.value == .calculated)
        #expect(plan.bonusLine == "ZB")
        #expect(plan.die == "D20")
        #expect(plan.bases.map(\.name) == ["Zaubern", "Zielzauber"])
        #expect(
            plan.completing(text: "Type: Zielzauber", name: "Feuerstrahl", language: "de")
                == "Type: Zielzauber\nProbe: Zielzauber\nZB: 0"
        )
    }

    @Test("A talent keeps its rank; weapons are rolled by their reach and are bought")
    func proposals() {
        let talents = CharacterRuleListPlan.proposed(listName: "Talente", entries: [], hints: .init(), language: "de")
        let weapons = CharacterRuleListPlan.proposed(
            listName: "Waffen", entries: [("Dolch", "WB: +0\nPreis: 2GM"), ("Langbogen", "WB: +1\nPreis: 7GM")],
            hints: .init(), language: "de"
        )

        #expect(talents.value == .rank)
        #expect(talents.writeStep(language: "de") == RuleStep(kind: .write, name: "Talente"))
        #expect(weapons.bases.map(\.name) == ["Schlagen", "Schießen"])
        #expect(weapons.priceLine == "Preis")
        #expect(weapons.writeStep(language: "de").expression == "{Probe} + WB")
    }

    @Test("Conditions on the class ask for the value the Rule chooses it in, with its full name")
    func classConditions() {
        let choices = [
            CharacterCreationRule.Step(
                id: UUID(), title: "Klasse", text: "",
                step: RuleStep(kind: .choice, name: "Klasse", options: ["Krieger", "Zauberwirker"])
            ),
            CharacterCreationRule.Step(
                id: UUID(), title: "Schule", text: "",
                step: RuleStep(kind: .choice, name: "Zauberschule", options: ["Heiler", "Zauberer"])
            )
        ]
        let requirements = [
            RuleStepRequirement(name: "Class", value: "ZAW", level: 4, rank: 3),
            RuleStepRequirement(name: "Class", value: "Heiler"),
            RuleStepRequirement(name: "Class", value: "Barde"),
            RuleStepRequirement(name: "Volk", value: "Elf")
        ]

        let renamed = CharacterRuleSheetRewrite.renaming(
            requirements, classValue: "Klasse",
            options: CharacterRuleSheetRewrite.classOptions(of: choices, rows: { _ in [] })
        )

        #expect(renamed.map(\.name) == ["Klasse", "Zauberschule", "Klasse", "Volk"])
        #expect(renamed.map(\.value) == ["Zauberwirker", "Heiler", "Barde", "Elf"])
        #expect(renamed.first?.rank == 3)
    }

    @Test("Applying to a Rule takes from the list, writes under the choice and buys a weapon once")
    func rewrite() throws {
        let tableLink = LinkBuilder.markdown(name: "Talentbeschreibungen", module: .table, itemId: UUID())
        let money = CharacterCreationRule.Step(id: UUID(), title: "GM", text: "", step: RuleStep(kind: .set, name: "GM", expression: "10"))
        let talent = CharacterCreationRule.Step(
            id: UUID(), title: "Talent", text: "",
            step: RuleStep(kind: .choice, name: "Talente", tables: [RuleStepTable(link: tableLink)], countFrom: "TP")
        )
        let talentsPlan = CharacterRuleListPlan.proposed(listName: "Talente", entries: [], hints: .init(), language: "de")
        let weaponsPlan = CharacterRuleListPlan.proposed(
            listName: "Waffen", entries: [("Dolch", "Preis: 2GM")], hints: .init(), language: "de"
        )
        let lists = [
            CharacterRuleSheetRewrite.List(link: "talents", plan: talentsPlan),
            CharacterRuleSheetRewrite.List(link: weaponsLink, plan: weaponsPlan)
        ]
        func rewritten(_ steps: [CharacterCreationRule.Step]) -> [CharacterCreationRule.Step] {
            CharacterRuleSheetRewrite.steps(
                steps, lists: lists, isCreation: true, language: "de",
                tableName: { [tableLink: "Talentbeschreibungen", "talents": "Talente", weaponsLink: "Waffen"][$0] }
            )
        }

        let steps = rewritten([money, talent])

        let choice = try #require(steps.first { $0.id == talent.id }?.step)
        #expect(choice.tables == [RuleStepTable(link: "talents")])
        #expect(choice.countFrom == "TP")
        #expect(steps.first { $0.parentId == talent.id }?.step == RuleStep(kind: .write, name: "Talente"))
        let bought = try #require(steps.first { $0.step?.paidFrom == "GM" })
        #expect(bought.step?.tables == [RuleStepTable(link: weaponsLink)])
        #expect(steps.contains { $0.parentId == bought.id && $0.step?.kind == .write })
        // A second time changes no step of it.
        #expect(rewritten(steps).map(\.step) == steps.map(\.step))
    }
}

#endif
