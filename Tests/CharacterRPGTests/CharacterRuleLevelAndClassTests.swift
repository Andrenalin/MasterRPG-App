// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import Testing

@testable import CharacterRPG

/// The level as the Character's own, ranks and classes of list entries, level-up names, prices and sheet groups.
@MainActor
@Suite("Rule runs: level, classes, prices and groups")
struct CharacterRuleLevelAndClassTests {

    private let listLink = LinkBuilder.markdown(name: "Talente", module: .rule, itemId: UUID())

    private func list(_ requirement: RuleStepRequirement) -> CharacterRuleTable {
        CharacterRuleTable(link: listLink, name: "Talente", rows: [], list: [
            CharacterRuleList.Entry(id: UUID(), name: "Akrobat", requirements: [requirement])
        ])
    }

    private func offered(_ requirement: RuleStepRequirement, values: [String: String]) -> Bool {
        // A choice from a list writes nothing itself: its sub-step does.
        let choice = CharacterRuleAction(
            RuleStep(kind: .choice, name: "Talent", tables: [RuleStepTable(link: listLink)]),
            substeps: [CharacterRuleAction(RuleStep(kind: .write, name: "Talente"))]
        )
        var run = CharacterRuleRun(
            actions: [choice], tables: [listLink: CharacterRuleRun.rows(of: list(requirement))], base: values
        )
        var random = SeededGenerator(seed: 1)
        run.rollAll(using: &random)
        return run.values["akrobat"] == "1"
    }

    @Test("A short class name of a list is met by the class the Character holds")
    func shortClassNames() {
        let requirement = RuleStepRequirement(name: "Class", value: "KRI")
        #expect(offered(requirement, values: ["klasse": "Krieger"]))
        #expect(!offered(requirement, values: ["klasse": "Späher"]))
        // A whole word is no short form.
        #expect(!offered(RuleStepRequirement(name: "Class", value: "Elf"), values: ["klasse": "Elementarist"]))
    }

    @Test("A school counts as the class of a list entry")
    func schoolIsClass() {
        #expect(offered(RuleStepRequirement(name: "Klasse", value: "Heiler"), values: ["zauberschule": "Heiler"]))
    }

    @Test("A level-up that takes a talent again raises its rank")
    func rankWithoutBonusStep() {
        let choice = CharacterRuleAction(
            RuleStep(kind: .choice, name: "Auswahl", tables: [RuleStepTable(link: listLink)]), level: 2,
            substeps: [CharacterRuleAction(RuleStep(kind: .write, name: "Talente"), level: 2)]
        )
        var run = CharacterRuleRun(
            actions: [choice],
            tables: [listLink: CharacterRuleRun.rows(of: list(RuleStepRequirement(name: "Klasse", value: "Späher", rank: 3)))],
            base: ["klasse": "Späher", "akrobat": "1"]
        )
        var random = SeededGenerator(seed: 1)
        run.rollAll(using: &random)

        #expect(run.values["akrobat"] == "2")
    }

    @Test("A condition on the level is met at the level of its step")
    func levelOfTheStep() {
        let actions = CharacterRuleRun.actions(
            creation: ruleActions(["⚙ set LK = 10"]), levelUp: ruleActions(["⚙ add 1 to PP if Stufe = 2"]), level: 3
        )
        var run = CharacterRuleRun(actions: actions)
        var random = SeededGenerator(seed: 1)
        run.rollAll(using: &random)

        #expect(run.values["pp"] == "1")
        #expect(run.values["stufe"] == "3")
    }

    @Test("A level-up writes a Rule's short name to the entry it stands for, and no entry for the level")
    func shortNames() {
        let rule = creationRule(["⚙ add 2 to KÖR", "⚙ add 1 to PP if Stufe = 4"], name: "Level up")
        let character = CharacterLevelUpCharacter(
            id: UUID(), name: "Elf", level: 3, values: ["körper": "8"], names: ["körper": "Körper"]
        )
        let model = CharacterLevelUpModel(steps: CharacterLevelUpSteps(
            rules: { [CharacterCreationRuleChoice(id: rule.id, name: rule.name)] },
            rule: { _ in rule },
            tables: { _ in [] },
            character: { _ in character },
            apply: { _ in true }
        ))
        model.begin(characterId: character.id)

        #expect(Dictionary(uniqueKeysWithValues: model.changes.map { ($0.name, $0.new) }) == ["Körper": "10", "PP": "1"])
    }

    @Test("Without prices what the money does not cover is chosen too")
    func ignoredPrices() {
        let choice = CharacterRuleAction(
            RuleStep(kind: .choice, name: "Waffe", tables: [RuleStepTable(link: listLink)], paidFrom: "GM", priceLine: "Preis"),
            substeps: [CharacterRuleAction(RuleStep(kind: .write, name: "Waffen"))]
        )
        let weapons = CharacterRuleTable(link: listLink, name: "Waffen", rows: [], list: [
            CharacterRuleList.Entry(id: UUID(), name: "Breitschwert", text: "Preis: 8GM")
        ])
        var run = CharacterRuleRun(
            actions: [choice], tables: [listLink: CharacterRuleRun.rows(of: weapons)], base: ["gm": "1"]
        )
        var random = SeededGenerator(seed: 1)
        run.rollAll(using: &random)
        #expect(run.hasPaidChoices)
        #expect(run.values["breitschwert"] == nil)

        run.setIgnoresPrices(true, using: &random)

        #expect(run.values["breitschwert"] == "1")
        #expect(run.values["gm"] == "1")
    }

    @Test("The blueprint puts its entries into the groups of a character sheet")
    func sheetGroups() throws {
        let layout = CharacterTemplate(sections: [
            CharacterTemplate.Section(title: "Attribute", entries: [
                CharacterTemplate.Entry(name: "Körper", kind: .number, supportsDice: false)
            ])
        ])
        let sheet = CharacterRuleSheet(actions: ruleActions(["⚙ spread 8 on KÖR (8-8)", "⚙ formula Wucht = KÖR + Stufe"]))

        let models = sheet.grouped(like: layout).blueprint(named: "Vorlage")

        let group = try #require(models.dropFirst().first)
        #expect(group.name == "Attribute")
        #expect(group.entries.map(\.name) == ["KÖR"])
        #expect(models[0].entries.contains { $0.name == "Wucht" })
        #expect(!models.flatMap(\.entries).contains { $0.name == "Stufe" })
    }
}

#endif
