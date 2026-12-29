// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import Testing

@testable import CharacterRPG

/// Talents and spells as entries of list Rules: who may take them, and what a level-up writes of them.
@MainActor
@Suite("Rule lists of talents and spells")
struct CharacterRuleListTests {

    private let talentsId = UUID()
    private let spellsId = UUID()
    private let akrobatId = UUID()
    private let healingId = UUID()

    private var talentsLink: String { LinkBuilder.markdown(name: "Talente", module: .rule, itemId: talentsId) }
    private var spellsLink: String { LinkBuilder.markdown(name: "Zauber", module: .rule, itemId: spellsId) }

    private var talents: CharacterRuleTable {
        CharacterRuleTable(link: talentsLink, name: "Talente", rows: [], list: [
            CharacterRuleList.Entry(id: akrobatId, name: "Akrobat", requirements: [
                RuleStepRequirement(name: "Klasse", value: "Krieger", level: 4, rank: 3),
                RuleStepRequirement(name: "Klasse", value: "Späher", level: 1, rank: 2)
            ])
        ])
    }

    private var spells: CharacterRuleTable {
        CharacterRuleTable(link: spellsLink, name: "Zauber", rows: [], list: [
            CharacterRuleList.Entry(
                id: healingId, name: "Allheilung",
                text: "[Allheilung](RPG://TABLES/x)\nZB: 0\nDistanz = Berühren\n**Preis**: 650",
                requirements: [RuleStepRequirement(name: "Klasse", value: "Heiler", level: 10)]
            )
        ])
    }

    /// A level-up Rule: points, a choice from the list, and the sub-steps that say what is written.
    private func rule(
        list: String, countFrom: String = "TP", writes value: String = "", raisesRank: Bool = true, writesFirst: Bool = false
    ) -> CharacterCreationRule {
        let points = CharacterCreationRule.Step(
            id: UUID(), title: "Point", text: "", step: RuleStep(kind: .add, options: ["TP"], amount: countFrom.isEmpty ? 0 : 1)
        )
        let choice = CharacterCreationRule.Step(
            id: UUID(), title: "Choice", text: "",
            step: RuleStep(kind: .choice, name: "Auswahl", tables: [RuleStepTable(link: list)], countFrom: countFrom)
        )
        let rank = CharacterCreationRule.Step(
            id: UUID(), title: "Rank", text: "", step: RuleStep(kind: .add, options: ["{entry}"], amount: 1), parentId: choice.id
        )
        let write = CharacterCreationRule.Step(
            id: UUID(), title: "Write", text: "", step: RuleStep(kind: .write, name: "Talent", expression: value),
            parentId: choice.id
        )
        let ranks = raisesRank ? [rank] : []
        let substeps = writesFirst ? [write] + ranks : ranks + [write]
        return CharacterCreationRule(id: UUID(), name: "Level up", steps: [points, choice] + substeps)
    }

    private func changes(
        _ rule: CharacterCreationRule, table: CharacterRuleTable, level: Int, values: [String: String]
    ) -> [String: CharacterLevelUpChange] {
        let character = CharacterLevelUpCharacter(
            id: UUID(), name: "Mira", level: level, values: values,
            names: Dictionary(uniqueKeysWithValues: values.keys.map { ($0, $0.capitalized) })
        )
        let model = CharacterLevelUpModel(steps: CharacterLevelUpSteps(
            rules: { [CharacterCreationRuleChoice(id: rule.id, name: rule.name)] },
            rule: { _ in rule },
            tables: { _ in [table] },
            character: { _ in character },
            apply: { _ in true }
        ))
        model.begin(characterId: character.id)
        return Dictionary(uniqueKeysWithValues: model.changes.map { ($0.id, $0) })
    }

    @Test("A new talent is written with rank 1, linked to its list entry, into the group of the step")
    func newTalent() {
        let changes = changes(rule(list: talentsLink), table: talents, level: 3, values: ["klasse": "Krieger", "tp": "0"])

        #expect(changes.keys.sorted() == ["akrobat"])
        #expect(changes["akrobat"]?.new == "1")
        #expect(changes["akrobat"]?.group == "Talent")
        #expect(changes["akrobat"]?.link == LinkBuilder.markdown(name: "Akrobat", module: .rule, itemId: talentsId, entryId: akrobatId))
    }

    @Test("Each class has its own level and highest rank; nobody else is offered the talent", arguments: [
        (level: 2, heroClass: "Krieger", rank: "", expected: nil),
        (level: 3, heroClass: "Krieger", rank: "", expected: "1"),
        (level: 9, heroClass: "Krieger", rank: "2", expected: "3"),
        (level: 9, heroClass: "Krieger", rank: "3", expected: nil),
        (level: 1, heroClass: "späher", rank: "1", expected: "2"),
        (level: 9, heroClass: "Späher", rank: "2", expected: nil),
        (level: 9, heroClass: "Heiler", rank: "", expected: nil),
        (level: 9, heroClass: "", rank: "", expected: nil)
    ])
    func requirements(level: Int, heroClass: String, rank: String, expected: String?) {
        var values = ["tp": "0"]
        if !heroClass.isEmpty { values["klasse"] = heroClass }
        if !rank.isEmpty { values["akrobat"] = rank }

        let changes = changes(rule(list: talentsLink), table: talents, level: level, values: values)

        #expect(changes["akrobat"]?.new == expected)
        // A point that buys nothing is kept.
        #expect(changes["tp"]?.new == (expected == nil ? "1" : nil))
    }

    @Test("Two points on one talent raise its rank by two")
    func twoPoints() {
        let changes = changes(rule(list: talentsLink), table: talents, level: 4, values: ["klasse": "Krieger", "tp": "1"])

        #expect(changes["akrobat"]?.new == "2")
        #expect(changes["tp"]?.new == "0")
    }

    // The editor makes the Write step when the list is added, so a rank step added later stands after it.
    @Test("Writing comes after the other sub-steps, wherever its step stands", arguments: ["", "1"])
    func writesLast(rank: String) {
        var values = ["klasse": "Krieger", "tp": "0"]
        if !rank.isEmpty { values["akrobat"] = rank }

        let changes = changes(rule(list: talentsLink, writesFirst: true), table: talents, level: 3, values: values)

        #expect(changes["akrobat"]?.new == (rank.isEmpty ? "1" : "2"))
    }

    @Test("A spell is written with a line of its entry, also 0, and is not taken again")
    func spell() {
        let rule = rule(list: spellsLink, countFrom: "", writes: "ZB", raisesRank: false)

        let new = changes(rule, table: spells, level: 9, values: ["klasse": "Heiler"])
        let known = changes(rule, table: spells, level: 12, values: ["klasse": "Heiler", "allheilung": "0"])

        #expect(new["allheilung"]?.new == "0")
        #expect(new["allheilung"]?.old == "")
        #expect(new["auswahl"] == nil)
        #expect(known["allheilung"] == nil)
    }

    @Test("A line with words is written as words")
    func words() {
        let rule = rule(list: spellsLink, countFrom: "", writes: "distanz", raisesRank: false)
        var composed = CharacterRuleComposer.compose(
            creation: CharacterCreationRule(id: UUID(), name: "Creation", steps: [
                CharacterCreationRule.Step(id: UUID(), title: "Klasse", text: "", step: RuleStep(kind: .set, name: "Klasse", expression: "Heiler"))
            ] + rule.steps),
            levelUp: nil, level: 1, tables: [spells], blueprint: { _ in nil }
        )
        var random = SeededGenerator(seed: 1)
        composed.run.rollAll(using: &random)
        // The entry asks for level 10.
        #expect(!composed.sheet.fields.contains { $0.id == "allheilung" })

        var levelled = CharacterRuleRun(
            actions: CharacterRuleAction.actions(of: rule).compactMap { $0.at(level: 10) },
            tables: [spellsLink: CharacterRuleRun.rows(of: spells)], base: ["klasse": "Heiler"]
        )
        levelled.rollAll(using: &random)

        #expect(levelled.values["allheilung"] == "Berühren")
        #expect(levelled.entryValues.first?.isText == true)
    }

    @Test("Values are lines of the text; a line with a link is none")
    func lines() {
        let values = CharacterRuleRun.values(in: spells.list[0].text)

        #expect(values == ["zb": "0", "distanz": "Berühren", "preis": "650"])
    }

    @Test("The new step kinds and requirements survive coding, and other steps encode as before")
    func coding() throws {
        let entry = RuleStep(kind: .listEntry, requirements: [RuleStepRequirement(name: "Klasse", value: "Krieger", level: 4, rank: 3)])
        #expect(try JSONDecoder().decode(RuleStep.self, from: JSONEncoder().encode(entry)) == entry)

        let plain = try #require(String(data: JSONEncoder().encode(RuleStep(kind: .choice)), encoding: .utf8))
        #expect(!plain.contains("listRequirements"))
    }

    @Test("Filling from a Table makes one entry for each row, with its classes, and skips those the list has")
    func fill() {
        let tableId = UUID()
        let blockId = UUID()
        let table = CharacterRuleTable(
            link: LinkBuilder.markdown(name: "Talente", module: .table, itemId: tableId), name: "Talente",
            rows: [("Akrobat", "KRI 4 (III), SPÄ 1 (I): Text."), ("Block", "Jeder."), ("Charmant 2 (III)", "")],
            entryIds: ["block": blockId]
        )
        let rows = CharacterRuleRun.rows(of: table)
        let existing = [CharacterCreationRule.Step(id: UUID(), title: "akrobat", text: "")]

        #expect(CharacterRuleListFill.classNames(in: rows) == ["KRI", "SPÄ"])
        let steps = CharacterRuleListFill.steps(
            rows: rows,
            classes: [CharacterRuleListFill.ClassName(short: "KRI", valueName: "Klasse", value: "Krieger")],
            existing: []
        )
        #expect(steps.map(\.title) == ["Akrobat", "Block", "Charmant"])
        #expect(steps[0].step?.requirements == [
            RuleStepRequirement(name: "Klasse", value: "Krieger", level: 4, rank: 3),
            // A short name nobody explained holds for everybody, at its level.
            RuleStepRequirement(name: "", value: "SPÄ", level: 1, rank: 1)
        ])
        #expect(steps[1].text == LinkBuilder.markdown(name: "Block", module: .table, itemId: tableId, entryId: blockId))
        #expect(steps[1].step?.requirements == [])
        #expect(steps[2].step?.requirements == [RuleStepRequirement(name: "", value: "", level: 2, rank: 3)])
        #expect(CharacterRuleListFill.steps(rows: rows, classes: [], existing: existing).map(\.title) == ["Block", "Charmant"])
    }

    @Test("A list entry is no step to run")
    func listRuleRunsNothing() {
        let rule = CharacterCreationRule(id: UUID(), name: "Talente", steps: [
            CharacterCreationRule.Step(id: UUID(), title: "Akrobat", text: "", step: RuleStep(kind: .listEntry))
        ])

        #expect(CharacterRuleAction.actions(of: rule).isEmpty)
        #expect(!rule.hasRunnableSteps)
    }
}

#endif
