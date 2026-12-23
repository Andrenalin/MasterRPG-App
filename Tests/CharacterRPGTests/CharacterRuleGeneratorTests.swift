// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import Testing

@testable import CharacterRPG

/// The same numbers every time.
private struct FixedRandom: RandomNumberGenerator {
    var state: UInt64 = 42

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

/// A short form of the creation rules of Dungeonslayers 4.
private let dungeonslayers = [
    "⚙ choose Volk from Elf; Mensch; Zwerg",
    "⚙ choose Klasse from Krieger; Späher; Zauberwirker",
    "⚙ choose Art from Heiler; Zauberer; Schwarzmagier if Klasse = Zauberw.",
    "⚙ spread 20 on KÖR, AGI, GEI (4-8)",
    "⚙ spread 8 on ST, HÄ, BE, GE, VE, AU (0-4)",
    "⚙ add 1 to BE, GE, AU if Volk = Elf",
    "⚙ choose Talent from Ausweichen; Charmant",
    "⚙ choose Talent from Blocker if Klasse = Krieger",
    "⚙ set Stufe = 1",
    "⚙ formula Lebenskraft = KÖR + HÄ + 10",
    "⚙ formula Abwehr = KÖR + HÄ + PA",
    "⚙ formula Initiative = AGI + BE",
    "⚙ formula Laufen = AGI/2 + 1",
    "⚙ formula Schlagen = KÖR + ST + WB",
    "⚙ formula Schießen = AGI + GE + WB",
    "⚙ formula Zaubern = GEI + AU + ZB – PA",
    "⚙ formula Zielzauber = GEI + GE + ZB - PA",
]

@Suite("Character rule actions")
struct CharacterRuleActionTests {
    @Test(
        "A line is read and written the same",
        arguments: [
            "⚙ pick Volk from [Volk](RPG://TABLES/0/25321D0A-CBAC-4A6C-944C-C8916049FC45)",
            "⚙ choose 2 Sprache from Elfisch; Zwergisch",
            "⚙ choose Paket from Langschwert, Holzschild; Streithammer if Klasse = Krieger",
            "⚙ spread 8 on ST, HÄ, BE (0-4)",
            "⚙ add 1 to BE, GE if Volk = Elf",
            "⚙ set Stufe = 1",
            "⚙ formula Laufen = AGI/2 + 1",
        ]
    )
    func roundTrip(line: String) throws {
        let action = try #require(CharacterRuleAction(line: line))
        #expect(action.line == line)
    }

    @Test("Words and lines that are no action are left alone")
    func words() {
        let text = "Wähle ein Volk.\n\n⚙ set Stufe = 1\n⚙ tanze wild"
        #expect(CharacterRuleAction.actions(in: text) == [CharacterRuleAction(.set(name: "Stufe", value: "1"))])
        #expect(CharacterRuleAction.words(of: text) == "Wähle ein Volk.")
        #expect(CharacterRuleAction(line: "Wähle ein Volk.") == nil)
        #expect(CharacterRuleAction(line: "⚙️ set EP = 0") == CharacterRuleAction(.set(name: "EP", value: "0")))
    }
}

@Suite("Character rule run")
struct CharacterRuleRunTests {
    private func rolled(_ lines: [String] = dungeonslayers, seed: UInt64 = 42) -> CharacterRuleRun {
        var run = CharacterRuleRun(actions: actions(lines))
        var random = FixedRandom(state: seed)
        run.rollAll(using: &random)
        return run
    }

    @Test("A spread gives all its points within its limits", arguments: 1...40)
    func spread(seed: Int) {
        let run = rolled(seed: UInt64(seed))
        let values = run.values
        let attributes = ["kör", "agi", "gei"].map { Int(values[$0] ?? "") ?? -1 }
        #expect(attributes.reduce(0, +) == 20)
        #expect(attributes.allSatisfy { (4...8).contains($0) })
        let bonus = values["volk"] == "Elf" ? 1 : 0
        let properties = ["st", "hä", "be", "ge", "ve", "au"].map { Int(values[$0] ?? "") ?? -1 }
        #expect(properties.reduce(0, +) == 8 + bonus)
    }

    @Test("A choice that depends on another follows it, also when the user changes it")
    func conditions() throws {
        var run = rolled()
        var random = FixedRandom()
        let slots = run.slots
        let klasse = slots[1].id
        let art = slots[2].id
        let talent = try #require(slots.last)

        run.change(klasse, to: .choice(["Zauberwirker"]), using: &random)
        #expect(run.activeSlots.contains { $0.id == art })
        #expect(run.values["art"] != nil)
        #expect(run.options(of: talent) == ["Ausweichen", "Charmant"])

        run.change(klasse, to: .choice(["Krieger"]), using: &random)
        #expect(!run.activeSlots.contains { $0.id == art })
        #expect(run.values["art"] == nil)
        #expect(run.options(of: talent) == ["Ausweichen", "Charmant", "Blocker"])
    }

    @Test("A plural or a short form in a condition means the same word", arguments: ["Elf", "Elfen", "Zauberw."])
    func wordForms(written: String) {
        let option = written.hasPrefix("Elf") ? "Elfen" : "Zauberwirker"
        var run = CharacterRuleRun(actions: actions(["⚙ choose Volk from \(option)", "⚙ set Sicht = Nacht if Volk = \(written)"]))
        var random = FixedRandom()
        run.rollAll(using: &random)
        #expect(run.values["sicht"] == "Nacht")
    }

    @Test("Adding to words leaves the words")
    func addToWords() {
        var run = CharacterRuleRun(actions: actions(["⚙ choose Talent from Parade", "⚙ add 1 to Talent"]))
        var random = FixedRandom()
        run.rollAll(using: &random)
        #expect(run.values["talent"] == "Parade")
    }

    @Test("A locked line stays when all are rolled again")
    func lock() {
        var run = rolled()
        var random = FixedRandom(state: 7)
        let volk = run.slots[0].id
        run.change(volk, to: .choice(["Zwerg"]), using: &random)
        for _ in 0..<20 {
            run.rollAll(using: &random)
            #expect(run.values["volk"] == "Zwerg")
        }
    }

    @Test("A table is picked from by the faces that lead to each row")
    func pick() {
        let table = "[Beute](RPG://TABLES/0/25321D0A-CBAC-4A6C-944C-C8916049FC45)"
        var run = CharacterRuleRun(
            actions: actions(["⚙ pick Beute from \(table)"]),
            tables: [table: [CharacterRuleRun.Row(value: "Gold", weight: 3), CharacterRuleRun.Row(value: "Nichts", weight: 0)]]
        )
        var random = FixedRandom()
        run.rollAll(using: &random)
        #expect(["Gold", "Nichts"].contains(run.values["beute"]))
        #expect(CharacterGeneratorModel.rows(of: CharacterRuleTable(link: table, name: "W20", rows: [("1-3", "Gold"), ("4", "Ring")]))
            == [CharacterRuleRun.Row(value: "Gold", weight: 3), CharacterRuleRun.Row(value: "Ring", weight: 1)])
        #expect(CharacterGeneratorModel.rows(of: CharacterRuleTable(link: table, name: "Volk", rows: [("Elf", "…"), ("Zwerg", "…")]))
            == [CharacterRuleRun.Row(value: "Elf", name: "Elf"), CharacterRuleRun.Row(value: "Zwerg", name: "Zwerg")])
    }

    @Test("The elf wizard of the book gets its combat values from the formulas")
    @MainActor
    func bookExample() {
        let sheet = CharacterRuleSheet(actions: actions(dungeonslayers))
        let values = sheet.values(from: ["kör": "6", "agi": "6", "gei": "8", "st": "0", "hä": "2", "be": "0", "ge": "4", "ve": "1", "au": "3"])
        let combat = ["lebenskraft", "abwehr", "initiative", "laufen", "schlagen", "schießen", "zaubern", "zielzauber"].map { values[$0] }
        #expect(combat == ["18", "8", "6", "4", "6", "10", "11", "12"])
        #expect(values["pa"] == "0")
        #expect(values["stufe"] == "0")
    }
}

@Suite("Character from rule")
@MainActor
struct CharacterRuleCreateTests {
    private final class Provider: CharacterCreationRuleProviding {
        init(rule: CharacterCreationRule) {
            self.rule = rule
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

    private func provider(lines: [String]) -> Provider {
        Provider(rule: CharacterCreationRule(id: UUID(), name: "Erschaffung", steps: [
            CharacterCreationRule.Step(id: UUID(), title: "1. Werte", text: (["Verteile die Punkte."] + lines).joined(separator: "\n")),
        ]))
    }

    private let lines = [
        "⚙ choose Volk from Zwerg",
        "⚙ spread 8 on KÖR (8-8)",
        "⚙ spread 2 on HÄ (2-2)",
        "⚙ formula Lebenskraft = KÖR + HÄ + 10",
        "⚙ formula Wunden = Lebenskraft/2",
    ]

    @Test("Create saves a blueprint once and a copy of it with its own formulas")
    func create() async throws {
        let root = try await MockRoot.importTestData()
        let provider = provider(lines: lines)
        root.ruleProvider = provider
        let model = CharacterGeneratorModel(steps: try #require(root.generatorSteps))
        model.begin()
        #expect(model.hasActions)
        #expect(model.values["lebenskraft"] == "20")
        model.name = "Borin"

        model.create()
        #expect(await awaitCondition { model.createdId != nil })

        let character = try #require(model.createdId.flatMap { root.itemController.itemSync(for: $0) })
        #expect(character.name == "Borin")
        #expect(character.entries.map(\.name) == ["Volk", "KÖR", "HÄ", "Lebenskraft", "Wunden", "Rule"])
        #expect(character.entries[0].value == "Zwerg")
        // The formulas of the copy link its own entries and calculate.
        let life = character.entries[3]
        #expect(life.value.contains(character.id.uuidString))
        #expect(root.linkController.calculate(entry: life) == "20")
        #expect(root.linkController.calculate(entry: character.entries[4]) == "10")

        // The Rule names the blueprint now, and the next Character copies the same one.
        let blueprint = try #require(CharacterRuleAction.actions(in: provider.rule.steps[0].text).first)
        guard case let .blueprint(link) = blueprint.kind else {
            Issue.record("The first action names the blueprint")
            return
        }
        let count = root.itemController.itemDataModel.items.count
        model.begin()
        #expect(model.sheet.fields.map(\.name) == ["Volk", "KÖR", "HÄ", "Lebenskraft", "Wunden"])
        #expect(model.values["wunden"] == "10")
        model.create()
        #expect(await awaitCondition { model.createdId != nil && !model.isPresented })
        #expect(root.itemController.itemDataModel.items.count == count + 1)
        #expect(link.contains("RPG"))
    }

    @Test("Reading a Rule writes its action lines and rolls")
    func read() async throws {
        let root = try await MockRoot.importTestData()
        let provider = provider(lines: [])
        root.ruleProvider = provider
        var steps = try #require(root.generatorSteps)
        steps.availableModels = { [.onDevice] }
        steps.write = { rule, _, _ in CharacterRuleReading(actions: [rule.steps[0].id: [CharacterRuleAction(.set(name: "Stufe", value: "1"))]]) }
        let model = CharacterGeneratorModel(steps: steps)
        model.begin()
        #expect(!model.hasActions)

        model.readRule()
        #expect(await awaitCondition { !model.isReading })

        #expect(provider.rule.steps[0].text == "Verteile die Punkte.\n⚙ set Stufe = 1")
        #expect(model.hasActions)
        #expect(model.values["stufe"] == "1")
    }
}

@Suite("Character rule actions of the model")
struct CharacterRuleDraftTests {
    private func draft(
        _ kind: String, name: String = "", names: [String] = [], amount: Int = 0, minimum: Int = 0, maximum: Int = 0,
        value: String = "", table: Int = -1, when: (String, String) = ("", "")
    ) -> GeneratedCharacterAction {
        GeneratedCharacterAction(
            step: 0, kind: kind, name: name, names: names, amount: amount, minimum: minimum, maximum: maximum, value: value,
            table: table, whenName: when.0, whenValue: when.1
        )
    }

    @Test("A bonus written as a choice and as an add is kept once")
    func doubledBonus() throws {
        let step = UUID()
        let lines = actions([
            "⚙ choose Volksbonus from Geschick; Aura if Volk = Elf",
            "⚙ add 1 to Aura, Geschick if Volk = Elf",
            "⚙ choose Talent from Aura if Volk = Elf",
        ])
        let kept = try #require(CharacterRuleCleanup.withoutDoubledBonuses([step: lines])[step])
        #expect(kept == Array(lines.dropFirst()))
    }

    @Test("A spread loses the names of a smaller one, and bonus tables are written from their rows")
    func bonusTables() throws {
        let volk = "[Volk](RPG://TABLES/0/25321D0A-CBAC-4A6C-944C-C8916049FC45)"
        let klasse = "[Klasse](RPG://TABLES/0/5F6D6D52-3DDB-4B20-8D45-DFB543799417)"
        let tables = [
            CharacterRuleTable(link: volk, name: "Volk", rows: [
                ("Elf", "Volksbonus: Bewegung oder Aura +1"), ("Mensch", "Volksbonus: Eine beliebige Eigenschaft +1"),
            ]),
            CharacterRuleTable(link: klasse, name: "Klasse", rows: [
                ("Krieger", "Klassenbonus: Stärke oder Härte +1"), ("Zauberw.", "Klassenbonus: Verstand oder Aura +1"),
            ]),
        ]
        let step = CharacterCreationRule.Step(id: UUID(), title: "Bonus", text: "Tabellen: \(volk) · \(klasse)")
        let rule = CharacterCreationRule(id: UUID(), name: "Regel", steps: [step])
        let written = actions([
            "⚙ choose Volk from Elfen; Menschen",
            "⚙ choose Klasse from Krieger; Zauberwirker",
            "⚙ spread 8 on Stärke, Härte, Bewegung, Verstand, Aura, Körper (0-4)",
            "⚙ spread 20 on Körper (4-8)",
            "⚙ add 1 to Stärke, Härte",
            "⚙ add 1 to Talentpunkt if Volk = Menschen",
        ])

        let lines = try #require(CharacterRuleCleanup.cleaned([step.id: written], rule: rule, tables: tables)[step.id]).map(\.line)

        #expect(lines == [
            "⚙ choose Volk from Elfen; Menschen",
            "⚙ choose Klasse from Krieger; Zauberwirker",
            "⚙ spread 8 on Stärke, Härte, Bewegung, Verstand, Aura (0-4)",
            "⚙ spread 20 on Körper (4-8)",
            "⚙ add 1 to Talentpunkt if Volk = Menschen",
            "⚙ add 1 to Bewegung, Aura if Volk = Elfen",
            "⚙ add 1 to Stärke, Härte, Bewegung, Verstand, Aura if Volk = Menschen",
            "⚙ add 1 to Stärke, Härte if Klasse = Krieger",
            "⚙ add 1 to Verstand, Aura if Klasse = Zauberwirker",
        ])

        // A choice that splits a row's word into its kinds, and a later step that offers the bonus once more.
        let later = CharacterCreationRule.Step(id: UUID(), title: "Volks- und Klassenbonus", text: klasse)
        let split = CharacterCreationRule(id: UUID(), name: "Regel", steps: [step, later])
        let kinds = actions([
            "⚙ choose Klasse from Krieger; Späher; Heiler; Zauberer",
            "⚙ spread 8 on Stärke, Härte, Verstand, Aura (0-4)",
        ])
        let repeated = actions(["⚙ choose Klassenbonus from Stärke; Härte; Verstand; Aura; Eine beliebige Eigenschaft"])

        var classes = tables[1]
        classes.rows.insert(("Späher", "Klassenbonus: Härte oder Aura +1"), at: 1)
        let cleaned = CharacterRuleCleanup.cleaned([step.id: kinds, later.id: repeated], rule: split, tables: [classes])

        #expect(cleaned[later.id] == [])
        #expect(cleaned[step.id]?.dropFirst(2).map(\.line) == [
            "⚙ add 1 to Stärke, Härte if Klasse = Krieger",
            "⚙ add 1 to Härte, Aura if Klasse = Späher",
            "⚙ add 1 to Verstand, Aura if Klasse = Heiler",
            "⚙ add 1 to Verstand, Aura if Klasse = Zauberer",
        ])
    }

    @Test("A formula's short forms stand for the names that start with them, each once")
    @MainActor
    func shortForms() {
        let sheet = CharacterRuleSheet(actions: actions([
            "⚙ spread 20 on Körper, Agilität, Geist (4-8)",
            "⚙ spread 8 on Härte, Geschick (0-4)",
            "⚙ formula Lebenskraft = KÖR + HÄ + 10",
            "⚙ formula Zielzauber = GEI + GE - PA",
        ]))
        let values = sheet.values(from: ["körper": "6", "agilität": "6", "geist": "8", "härte": "2", "geschick": "3"])
        #expect(sheet.fields.map(\.name) == ["Körper", "Agilität", "Geist", "Härte", "Geschick", "PA", "Lebenskraft", "Zielzauber"])
        #expect(values["lebenskraft"] == "18")
        #expect(values["zielzauber"] == "11")
    }

    @Test("An answer becomes the line of its kind; one that lacks what it needs is dropped")
    func drafts() {
        let table = CharacterRuleTable(link: "[Volk](RPG://TABLES/0/25321D0A-CBAC-4A6C-944C-C8916049FC45)", name: "Volk", rows: [])
        func line(_ draft: GeneratedCharacterAction) -> String? {
            CharacterRuleActionWriter.action(from: draft, tables: [table])?.line
        }
        #expect(line(draft("pick", name: "Volk", table: 0)) == "⚙ pick Volk from \(table.link)")
        #expect(line(draft("pick", name: "Volk", table: 4)) == nil)
        #expect(line(draft("spread", names: ["KÖR", "AGI"], amount: 20, minimum: 4, maximum: 8)) == "⚙ spread 20 on KÖR, AGI (4-8)")
        #expect(line(draft("spread", names: ["KÖR"], amount: 20, minimum: 8, maximum: 4)) == nil)
        #expect(line(draft("add", names: ["BE", "GE"], amount: 1, when: ("Volk", "Elf"))) == "⚙ add 1 to BE, GE if Volk = Elf")
        #expect(line(draft("formula", name: "Abwehr", value: "= KÖR + HÄ – PA")) == "⚙ formula Abwehr = KÖR + HÄ - PA")
        #expect(line(draft("choose", name: "Art")) == nil)
    }
}

#endif
