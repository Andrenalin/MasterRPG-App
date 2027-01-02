// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import Testing

@testable import CharacterRPG

private func run(_ lines: [String], tables: [String: [CharacterRuleRun.Row]] = [:]) -> CharacterRuleRun {
    var run = CharacterRuleRun(actions: ruleActions(lines), tables: tables)
    var random = SeededGenerator(seed: 7)
    run.rollAll(using: &random)
    return run
}

@Suite("Character rule run: fixes")
struct CharacterRuleRunFixTests {
    @Test("A locked choice whose condition no longer holds gives no value, and comes back with it")
    func lockedInactiveChoice() throws {
        var random = SeededGenerator(seed: 7)
        var run = run(["⚙ choose Klasse from Krieger; Zauberer", "⚙ choose Zauber from Feuerball; Licht if Klasse = Zauberer"])
        let klasse = run.slots[0].id
        let zauber = run.slots[1].id

        run.change(klasse, to: .choice(["Zauberer"]), using: &random)
        run.change(zauber, to: .choice(["Feuerball"]), using: &random)
        #expect(run.values["zauber"] == "Feuerball")

        run.change(klasse, to: .choice(["Krieger"]), using: &random)
        #expect(run.values["zauber"] == nil)
        #expect(!run.activeSlots.contains { $0.id == zauber })

        run.change(klasse, to: .choice(["Zauberer"]), using: &random)
        #expect(run.values["zauber"] == "Feuerball")
    }

    @Test("A table is found by its id, also when the link in the step is numbered or named differently")
    func renumberedTableLink() {
        let first = "[Volk](RPG://TABLES/0/25321D0A-CBAC-4A6C-944C-C8916049FC45)"
        let second = "[Völker](RPG://TABLES/1/25321D0A-CBAC-4A6C-944C-C8916049FC45)"
        let result = run(["⚙ pick Volk from \(second)"], tables: [first: [CharacterRuleRun.Row(value: "Elf")]])
        #expect(result.values["volk"] == "Elf")
        #expect(result.options(of: result.slots[0]) == ["Elf"])
    }

    @Test("Only the choices that hold say how many are chosen")
    func countOfActiveLines() {
        let result = run([
            "⚙ choose Klasse from Heiler",
            "⚙ choose Zauber from Licht; Schutz if Klasse = Heiler",
            "⚙ choose 2 Zauber from Feuer; Eis if Klasse = Magier",
        ])
        #expect(result.count(of: result.slots[1]) == 1)
        #expect(result.values["zauber"]?.contains(",") == false)
    }

    @Test("A condition on a value that is chosen further down applies")
    func laterCondition() {
        let result = run(["⚙ choose Waffe from Bogen if Volk = Elf", "⚙ set Sicht = Nacht if Volk = Elf", "⚙ choose Volk from Elf"])
        #expect(result.values["waffe"] == "Bogen")
        #expect(result.values["sicht"] == "Nacht")
        #expect(result.results[result.slots[0].id] != nil)
    }

    @Test("A list per class offers all of its options when another class's line comes first")
    func choicePerClass() {
        var random = SeededGenerator(seed: 7)
        var run = run([
            "⚙ choose Volk from Zwerg",
            "⚙ choose Sprache from Alt; Neu if Volk = Elf",
            "⚙ choose Sprache from Zwergisch; Trollisch if Volk = Zwerg",
        ])
        let sprache = run.slots[1]

        for pick in ["Trollisch", "Zwergisch", "Trollisch"] {
            run.change(sprache.id, to: .choice([pick]), using: &random)

            #expect(run.values["sprache"] == pick)
            #expect(run.options(of: sprache).sorted() == ["Trollisch", "Zwergisch"])
        }
    }

    @Test("Huge numbers of a shared Rule are cut down")
    func clampedNumbers() throws {
        let spread = try #require(RuleStepLines.step(line: "⚙ spread 999999999999 on A, B (0-999999999)"))
        #expect(spread == RuleStep(kind: .spread, options: ["A", "B"], amount: 1_000, maximum: 1_000))
        let add = try #require(RuleStepLines.step(line: "⚙ add -500000 to A"))
        #expect(add == RuleStep(kind: .add, options: ["A"], amount: -1_000))
        let rows = CharacterRuleRun.rows(of: CharacterRuleTable(link: "", name: "W", rows: [("1-999999999999", "x")]))
        #expect(rows.first?.weight == 1_000)
    }

    @Test("A step the model failed on keeps its settings; the others are written, several as sub-steps")
    func failedStepKeepsItsSettings() throws {
        let kept = CharacterCreationRule.Step(
            id: UUID(), title: "1", text: "Worte", step: RuleStep(kind: .set, name: "Stufe", expression: "9")
        )
        let read = CharacterCreationRule.Step(
            id: UUID(), title: "2", text: "Mehr", step: RuleStep(kind: .set, name: "Gold", expression: "1")
        )
        let new = CharacterCreationRule.Step(id: UUID(), title: "3", text: "Noch mehr")
        let rule = CharacterCreationRule(id: UUID(), name: "R", steps: [kept, read, new])
        let gold = RuleStep(kind: .set, name: "Gold", expression: "2")
        let bonus = RuleStep(kind: .add, options: ["A"], amount: 1)
        let points = RuleStep(kind: .add, options: ["TP"], amount: 1)
        let reading = CharacterRuleReading(
            steps: [read.id: [gold], new.id: [bonus, points]], failedStepIds: [kept.id, new.id]
        )

        let steps = CharacterGeneratorModel.steps(applying: reading, to: rule)

        #expect(steps.prefix(3).map(\.step) == [kept.step, gold, nil])
        #expect(steps.dropFirst(3).map(\.step) == [bonus, points])
        #expect(steps.dropFirst(3).allSatisfy { $0.parentId == new.id && $0.text.isEmpty })

        // Reading again replaces the sub-steps of the last read.
        let again = CharacterGeneratorModel.steps(
            applying: CharacterRuleReading(steps: [new.id: [gold]]), to: CharacterCreationRule(id: rule.id, name: "R", steps: steps)
        )
        #expect(again.count == 3)
        #expect(again.last?.step == gold)
    }

    @Test("Table rows share the budget of a request; with very many rows only the names are left")
    func rowBudget() {
        let long = String(repeating: "a", count: 1_000)
        let few = [CharacterRuleTable(link: "", name: "T", rows: [("Elf", long), ("Zwerg", long)])]
        #expect(CharacterRuleActionWriter.rowLength(of: few, budget: 3_600) == 400)
        let many = [CharacterRuleTable(link: "", name: "T", rows: (1...200).map { ("Talent \($0)", long) })]
        let length = CharacterRuleActionWriter.rowLength(of: many, budget: 3_600)
        #expect(length < 20)
        let dense = [CharacterRuleTable(link: "", name: "T", rows: (1...10).map { ("\($0)", String(repeating: "魔", count: 500)) })]
        #expect(CharacterRuleActionWriter.rowLength(of: dense, budget: 3_600) < 130)
    }

    @Test("A bonus table of a dice pick is matched by the results, and a rule of its own stays")
    func dicePickBonusTables() throws {
        let volk = "[Volk](RPG://TABLES/0/25321D0A-CBAC-4A6C-944C-C8916049FC45)"
        let bonus = "[Volksbonus](RPG://TABLES/0/5F6D6D52-3DDB-4B20-8D45-DFB543799417)"
        let tables = [
            CharacterRuleTable(link: volk, name: "Volk", rows: [("1-3", "Elf"), ("4-6", "Zwerg")]),
            CharacterRuleTable(link: bonus, name: "Volksbonus", rows: [("Elf", "Bonus: Aura +1"), ("Zwerg", "Bonus: Stärke +1")]),
        ]
        let people = CharacterCreationRule.Step(id: UUID(), title: "Volk", text: "\(volk) \(bonus)")
        let general = CharacterCreationRule.Step(id: UUID(), title: "Jeder", text: "Jeder bekommt +1.")
        let rule = CharacterCreationRule(id: UUID(), name: "R", steps: [people, general])
        let written: [UUID: [RuleStep]] = [
            people.id: ruleSteps(["⚙ pick Volk from \(volk)", "⚙ spread 4 on Aura, Stärke (0-4)"]),
            general.id: ruleSteps(["⚙ add 2 to Aura, Stärke"]),
        ]

        let cleaned = CharacterRuleCleanup.cleaned(written, rule: rule, tables: tables)

        #expect(cleaned[people.id]?.contains(ruleSteps(["⚙ add 1 to Aura if Volk = Elf"])[0]) == true)
        #expect(cleaned[people.id]?.contains(ruleSteps(["⚙ add 1 to Stärke if Volk = Zwerg"])[0]) == true)
        #expect(cleaned[general.id] == ruleSteps(["⚙ add 2 to Aura, Stärke"]))
    }
}

@Suite("Character from rule: fixes")
@MainActor
struct CharacterRuleCreateFixTests {
    @Test("Values of steps added after the blueprint exists are saved")
    func stepsAfterTheBlueprint() async throws {
        let root = try await MockRoot.importTestData()
        let provider = TestRuleProvider(rule: creationRule(["⚙ spread 8 on KÖR (8-8)"]))
        root.ruleProvider = provider
        let model = CharacterGeneratorModel(steps: try #require(root.generatorSteps).withoutModel)
        model.begin()
        model.create()
        #expect(await awaitCondition { model.createdId != nil && !model.isPresented })
        #expect(provider.rule.steps.compactMap(\.step).contains { $0.kind == .blueprint })

        provider.rule.steps += creationRule(["⚙ choose Talent from Parade", "⚙ formula Wucht = KÖR + Stufe", "⚙ set Stufe = 2"]).steps
        model.begin()
        #expect(model.values["talent"] == "Parade")
        #expect(model.values["wucht"] == "10")
        model.create()
        #expect(await awaitCondition { model.createdId != nil && !model.isPresented })

        let character = try #require(model.createdId.flatMap { root.itemController.itemSync(for: $0) })
        #expect(character.entries.first { $0.name == "Talent" }?.value == "Parade")
        let force = try #require(character.entries.first { $0.name == "Wucht" })
        // The formula links the Character's level: there is no entry "Stufe".
        #expect(character.level == 2)
        #expect(!character.entries.contains { $0.name == "Stufe" })
        #expect(root.linkController.calculate(entry: force) == "10")
    }
}

#endif
