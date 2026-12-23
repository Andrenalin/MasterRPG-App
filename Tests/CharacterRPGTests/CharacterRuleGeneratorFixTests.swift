// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import Testing

@testable import CharacterRPG

private struct SeededRandom: RandomNumberGenerator {
    var state: UInt64 = 7

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

private func actions(_ lines: [String]) -> [CharacterRuleAction] {
    CharacterRuleAction.actions(in: lines.joined(separator: "\n"))
}

private func run(_ lines: [String], tables: [String: [CharacterRuleRun.Row]] = [:]) -> CharacterRuleRun {
    var run = CharacterRuleRun(actions: actions(lines), tables: tables)
    var random = SeededRandom()
    run.rollAll(using: &random)
    return run
}

@Suite("Character rule run: fixes")
struct CharacterRuleRunFixTests {
    @Test("A locked choice whose condition no longer holds gives no value, and comes back with it")
    func lockedInactiveChoice() throws {
        var random = SeededRandom()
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

    @Test("A table is found by its id, also when the link in the line is numbered or named differently")
    func renumberedTableLink() {
        let first = "[Volk](RPG://TABLES/0/25321D0A-CBAC-4A6C-944C-C8916049FC45)"
        let second = "[Völker](RPG://TABLES/1/25321D0A-CBAC-4A6C-944C-C8916049FC45)"
        let result = run(["⚙ pick Volk from \(second)"], tables: [first: [CharacterRuleRun.Row(value: "Elf")]])
        #expect(result.values["volk"] == "Elf")
        #expect(result.options(of: result.slots[0]) == ["Elf"])
    }

    @Test("Only the lines that hold say how many are chosen")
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

    @Test("Huge numbers of a shared Rule are cut down")
    func clampedNumbers() throws {
        let spread = try #require(CharacterRuleAction(line: "⚙ spread 999999999999 on A, B (0-999999999)"))
        #expect(spread.kind == .spread(total: 1_000, names: ["A", "B"], minimum: 0, maximum: 1_000))
        let add = try #require(CharacterRuleAction(line: "⚙ add -500000 to A"))
        #expect(add.kind == .add(amount: -1_000, names: ["A"]))
        let rows = CharacterGeneratorModel.rows(of: CharacterRuleTable(link: "", name: "W", rows: [("1-999999999999", "x")]))
        #expect(rows.first?.weight == 1_000)
    }

    @Test("A step the model failed on keeps its lines; the others are written")
    func failedStepKeepsItsLines() {
        let kept = CharacterCreationRule.Step(id: UUID(), title: "1", text: "Worte\n⚙ set Stufe = 9")
        let read = CharacterCreationRule.Step(id: UUID(), title: "2", text: "Mehr\n⚙ set Gold = 1")
        let new = CharacterCreationRule.Step(id: UUID(), title: "3", text: "Noch mehr")
        let rule = CharacterCreationRule(id: UUID(), name: "R", steps: [kept, read, new])
        let bonus = CharacterRuleAction(.add(amount: 1, names: ["A"]))
        let reading = CharacterRuleReading(
            actions: [read.id: [CharacterRuleAction(.set(name: "Gold", value: "2"))], new.id: [bonus]],
            failedStepIds: [kept.id, new.id]
        )

        let lines = CharacterGeneratorModel.lines(of: reading, for: rule)

        #expect(lines[kept.id] == nil)
        #expect(lines[read.id] == ["⚙ set Gold = 2"])
        #expect(lines[new.id] == ["⚙ add 1 to A"])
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
        let written: [UUID: [CharacterRuleAction]] = [
            people.id: actions(["⚙ pick Volk from \(volk)", "⚙ spread 4 on Aura, Stärke (0-4)"]),
            general.id: actions(["⚙ add 2 to Aura, Stärke"]),
        ]

        let cleaned = CharacterRuleCleanup.cleaned(written, rule: rule, tables: tables)

        #expect(cleaned[people.id]?.map(\.line).contains("⚙ add 1 to Aura if Volk = Elf") == true)
        #expect(cleaned[people.id]?.map(\.line).contains("⚙ add 1 to Stärke if Volk = Zwerg") == true)
        #expect(cleaned[general.id]?.map(\.line) == ["⚙ add 2 to Aura, Stärke"])
    }
}

@Suite("Character from rule: fixes")
@MainActor
struct CharacterRuleCreateFixTests {
    private final class Provider: CharacterCreationRuleProviding {
        init(lines: [String]) {
            rule = CharacterCreationRule(id: UUID(), name: "Erschaffung", steps: [
                CharacterCreationRule.Step(id: UUID(), title: "1. Werte", text: (["Verteile die Punkte."] + lines).joined(separator: "\n")),
            ])
        }

        var rule: CharacterCreationRule

        func creationRules() -> [CharacterCreationRuleChoice] { [CharacterCreationRuleChoice(id: rule.id, name: rule.name)] }
        func creationRule(_ ruleId: UUID) -> CharacterCreationRule? { ruleId == rule.id ? rule : nil }

        func saveActionLines(_ lines: [UUID: [String]], ruleId: UUID) {
            for index in rule.steps.indices {
                guard let new = lines[rule.steps[index].id] else { continue }
                rule.steps[index].text = ([CharacterRuleAction.words(of: rule.steps[index].text)] + new).joined(separator: "\n")
            }
        }
    }

    @Test("Values of lines written after the blueprint exists are saved, and a line with a mistake stays in the Rule")
    func linesAfterTheBlueprint() async throws {
        let root = try await MockRoot.importTestData()
        let provider = Provider(lines: ["⚙ spread 8 on KÖR (8-8)", "⚙ tanze wild"])
        root.ruleProvider = provider
        let model = CharacterGeneratorModel(steps: try #require(root.generatorSteps))
        model.begin()
        model.create()
        #expect(await awaitCondition { model.createdId != nil && !model.isPresented })
        #expect(provider.rule.steps[0].text.contains("⚙ tanze wild"))

        provider.rule.steps[0].text += "\n⚙ choose Talent from Parade\n⚙ formula Wucht = KÖR + Stufe\n⚙ set Stufe = 2"
        model.begin()
        #expect(model.values["talent"] == "Parade")
        #expect(model.values["wucht"] == "10")
        model.create()
        #expect(await awaitCondition { model.createdId != nil && !model.isPresented })

        let character = try #require(model.createdId.flatMap { root.itemController.itemSync(for: $0) })
        #expect(character.entries.first { $0.name == "Talent" }?.value == "Parade")
        let force = try #require(character.entries.first { $0.name == "Wucht" })
        #expect(root.linkController.calculate(entry: force) == "10")
    }
}

#endif
