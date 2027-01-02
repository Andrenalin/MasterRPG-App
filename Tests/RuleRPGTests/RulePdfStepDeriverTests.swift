// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import CharacterRPG
@testable import GeneratorRPG
@testable import RuleRPG

/// A rulebook shaped like Dungeonslayers 4: short sentences of our own with the same structure, numbers and Tables.
private enum Book {
    static func title(_ text: String, page: Int = 13) -> RulePdfParagraph {
        RulePdfParagraph(text: text, isTitle: true, places: [RulePdfPlace(page: page, bounds: .zero)])
    }

    static func text(_ text: String, page: Int = 13) -> RulePdfParagraph {
        RulePdfParagraph(text: text, places: [RulePdfPlace(page: page, bounds: .zero)])
    }

    static let creation = RulePdfChapter(kind: .creation, title: "Charaktererschaffung", paragraphs: [
        title("1. VOLK WÄHLEN"),
        text("Jeder Charakter gehört zu einem der Völker Elfen, Menschen oder Zwerge."),
        title("VOLK VOLKSFÄHIGKEITEN"),
        title("2. KLASSE WÄHLEN", page: 14),
        text("Wähle eine Klasse.", page: 14),
        title("ZAUBERWIRKER", page: 14),
        title("3. ATTRIBUTE FESTLEGEN", page: 14),
        text("Auf die Attribute Körper, Agilität und Geist werden nun 20 Punkte verteilt, kein Wert über 8.", page: 14),
        title("4. EIGENSCHAFTEN FESTLEGEN", page: 14),
        text("Nun werden 8 Punkte auf die sechs Eigenschaften verteilt.", page: 14),
        text("Kein Wert darf jetzt über einen Wert von 4 gesteigert werden.", page: 14),
        title("5. VOLKS- & KLASSENBONUS", page: 14),
        text("Elf Bewegung, Geschick oder Aura +1 Mensch Eine beliebige Eigenschaft +1 Zwerg Stärke, Härte oder Geschick +1", page: 14),
        title("6. DER ERSTE ZAUBERSPRUCH", page: 15),
        text("Zauberwirker erlernen nun einen Zauberspruch der ersten Stufe.", page: 15),
        title("7. AUSRÜSTUNG", page: 15),
        text("Jeder hat zu Beginn auch über 10 Goldmünzen (GM).", page: 15),
        title("8. KAMPFWERTE", page: 15),
        text("Lebenskraft = KÖR + HÄ + 10 Abwehr = KÖR + HÄ + PA", page: 15),
        text("Beispiel:", page: 15),
        text("Lebenskraft 18 und 20 Punkte verteilen wir nicht.", page: 15),
        title("9. TALENT WÄHLEN", page: 16),
        text("Jeder Charakter erhält jetzt einen Talentpunkt (TP).", page: 16),
        title("10. LETZTE SCHLIFFE", page: 16),
        text("Er hat die erste Stufe, Null Erfahrungspunkte (EP) und Lernpunkte (LP).", page: 16),
    ])

    static let levelUp = RulePdfChapter(kind: .levelUp, title: "Erfahrung", paragraphs: [
        title("ERFAHRUNG", page: 18),
        text("Beim Aufstieg in eine neue Stufe erhält ein Charakter zwei Lernpunkte (LP) und 1 Talentpunkt (TP).", page: 18),
        text("Zauberwirker können außerdem in jeder neuen Stufe weitere Zaubersprüche erlernen.", page: 18),
        text("Ab der 10. Stufe kann ein Charakter in eine Heldenklasse wechseln.", page: 18),
        title("LP-KOSTEN ST HÄ BE GE VE AU LK TP", page: 18),
        text("Krieger 2 2 3 3 3 3 1 3 Späher 3 3 2 2 3 3 1 3 Zauberw. 3 3 3 3 2 2 1 3 Pro Zahlung +1", page: 18),
        text("Der maximal erreichbare Grundwert in jeder Eigenschaft beträgt 12.", page: 19),
        text("Die neuen Zaubersprüche einer Stufe: deren Stufensumme entspricht der neuen Stufe.", page: 19),
    ])

    static let others: [RulePdfParagraph] = [
        text("Die drei Attribute Körper, Agilität und Geist erhalten zu Beginn Werte von 4 bis 8.", page: 11),
        title("HELDENKLASSEN", page: 20),
        title("KLASSEN UND IHRE HELDENKLASSEN", page: 20),
        text("Krieger:", page: 20),
        text("Berserker Paladin", page: 20),
        text("Zauberer:", page: 20),
        text("Elementarist Erzmagier", page: 20),
        title("VORTEILE", page: 20),
        title("SPRÜCHE DER HEILER", page: 58),
        title("STUFE 1", page: 58),
        text("Blenden, Licht, Heilende", page: 58),
        text("Hand, Vertreiben", page: 58),
        title("STUFE 2", page: 58),
        text("Halt, Segen", page: 58),
        title("SPRÜCHE DER ZAUBERER", page: 59),
        title("STUFE 1", page: 59),
        text("Feuerstrahl, Licht, Öffnen", page: 59),
        title("STUFE 2", page: 59),
        text("Giftschutz, Springen", page: 59),
        title("3 STUFE", page: 59),
        text("Balancieren, Durchsicht", page: 59),
    ]

    static let book = others + creation.paragraphs + levelUp.paragraphs

    static func table(_ name: String, page: Int, _ rows: [(String, String)]) -> RulePdfTableContent {
        RulePdfTableContent(name: name, page: page, rows: rows.map { .init(name: $0.0, content: $0.1) })
    }

    static let tables = [
        table("Volk", page: 13, [
            ("Elf", "Volksfähigkeiten: Nachtsicht"), ("Mensch", "Volksfähigkeiten: 1 Talentpunkt"),
            ("Zwerg", "Volksfähigkeiten: Dunkelsicht"),
        ]),
        table("Volk", page: 14, [
            ("Elf", "Volksbonus: Bewegung, Geschick oder Aura +1"), ("Mensch", "Volksbonus: Eine beliebige Eigenschaft +1"),
            ("Zwerg", "Volksbonus: Stärke, Härte oder Geschick +1"),
        ]),
        table("Klasse", page: 14, [
            ("Krieger", "Klassenbonus: Stärke oder Härte +1"), ("Späher", "Klassenbonus: Bewegung oder Geschick +1"),
            ("Zauberw.", "Klassenbonus: Verstand oder Aura +1"),
        ]),
        table("Talentbeschreibungen", page: 27, [
            ("Ausweichen", "KRI 1 (III), SPÄ 1 (III), ZAW 1 (III)\nText"), ("Bildung", "KRI 1 (V), SPÄ 1 (V), ZAW 1 (V)"),
            ("Blocker", "KRI 1 (III), SPÄ 4 (III), Hei 8 (III)"), ("Feuermagier", "Zau 4 (III), Sch 1 (III)"),
            ("Fürsorger", "Hei 1 (III)"), ("Raserei", "BER 10 (V)"), ("Stabbindung", "ELE 10 (III)"),
        ]),
        table("Klasse", page: 19, [
            ("Krieger", "Bonus: Stärke und Härte +1"), ("Späher", "Bonus: Bewegung und Geschick +1"),
            ("Zauberw.", "Bonus: Verstand und Aura +1"),
        ]),
    ]

    static let derivation = RulePdfStepDeriver.derive(
        chapters: [creation, levelUp], tables: tables, book: book, language: "de"
    )
}

private let properties = ["stärke", "härte", "bewegung", "geschick", "verstand", "aura"]

private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) {
        state = seed &* 0x9E37_79B9_7F4A_7C15
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

@MainActor
@Suite("Rule PDF derived steps")
struct RulePdfStepDeriverTests {
    private func steps(_ derived: [RulePdfDerivedStep], _ kind: RuleStep.Kind) -> [RuleStep] {
        derived.map(\.step).filter { $0.kind == kind }
    }

    @Test("Creation: choices, the school of casters, both spreads with their limits, bonuses, money, points and formulas")
    func creation() throws {
        let creation = Book.derivation.creation
        let choices = steps(creation, .choice)

        #expect(choices.map(\.name) == ["Volk", "Klasse", "Zauberschule", "Zaubersprüche", "Talente"])
        #expect(choices[1].options == ["Krieger", "Späher", "Zauberwirker"])
        #expect(choices[2].options == ["Heiler", "Zauberer"])
        #expect(choices[2].conditions == [RuleStepCondition(name: "Klasse", value: "Zauberwirker")])
        #expect(choices[4].countFrom == "TP")
        let spreads = steps(creation, .spread)
        #expect(spreads.first == RuleStep(
            kind: .spread, options: ["Körper", "Agilität", "Geist"], amount: 20, minimum: 4, maximum: 8
        ))
        #expect(spreads.last?.options.map { $0.lowercased() }.sorted() == properties.sorted())
        #expect(spreads.last?.amount == 8)
        #expect(spreads.last?.maximum == 4)
        #expect(steps(creation, .add).count == 8) // 3 peoples, 3 classes, the human's talent point and everybody's
        #expect(steps(creation, .formula).map(\.name) == ["Lebenskraft", "Abwehr"])
        #expect(steps(creation, .set).map { "\($0.name)=\($0.expression)" } == [
            "Volksfähigkeiten=Nachtsicht", "Volksfähigkeiten=Dunkelsicht", "GM=10", "Stufe=1", "EP=0", "LP=0",
        ])
    }

    @Test("Level-up: the points of a level, what they cost by class, talents, spells and the hero class")
    func levelUp() throws {
        let levelUp = Book.derivation.levelUp

        #expect(steps(levelUp, .add).map { "\($0.amount) \($0.options[0])" } == ["2 LP", "1 TP"])
        let spend = steps(levelUp, .spend)
        #expect(spend.map(\.conditions) == ["Krieger", "Späher", "Zauberwirker"].map { [RuleStepCondition(name: "Klasse", value: $0)] })
        #expect(spend[0].costs.map(\.name) == ["Stärke", "Härte", "Bewegung", "Geschick", "Verstand", "Aura", "Lebenskraft", "TP"])
        #expect(spend[0].costs.map(\.cost) == [2, 2, 3, 3, 3, 3, 1, 3])
        #expect(spend[0].costs.map(\.maximum) == [13, 13, 12, 12, 12, 12, 0, 0])
        let choices = steps(levelUp, .choice)
        #expect(choices.map(\.name) == ["Talente", "Zaubersprüche", "Heldenklasse"])
        #expect(choices[1].sumsToLevel)
        #expect(choices[2].isOptional)
        #expect(choices[2].fromLevel == 10)
    }

    @Test("Spell lists join a name a line breaks and keep the level of their box; hero classes come from the overview")
    func lists() throws {
        let lists = Book.derivation.lists
        let healer = try #require(lists.first { $0.name == "Zaubersprüche Heiler" })
        #expect(healer.rows.map(\.name) == ["Blenden", "Licht", "Heilende Hand", "Vertreiben", "Halt", "Segen"])
        #expect(healer.rows.map(\.content) == ["Stufe 1", "Stufe 1", "Stufe 1", "Stufe 1", "Stufe 2", "Stufe 2"])
        let wizard = try #require(lists.first { $0.name == "Zaubersprüche Zauberer" })
        #expect(wizard.rows.last?.content == "Stufe 3")
        let heroes = try #require(lists.first { $0.name == "Heldenklasse" })
        #expect(heroes.rows.map { "\($0.name) \($0.content)" } == [
            "Berserker Krieger 10", "Paladin Krieger 10", "Elementarist Zauberer 10", "Erzmagier Zauberer 10",
        ])
    }

    // MARK: - Books without "=" and with "CLASS" grids

    private func chapter(_ paragraphs: [String]) -> RulePdfChapter {
        RulePdfChapter(kind: .levelUp, title: "Experience", paragraphs: paragraphs.map { Book.text($0) })
    }

    @Test("Formulas written without a \"=\" are read one after the other")
    func bareFormulas() {
        let found = RulePdfStepDeriver.bareFormulas(in: "Hit Points BOD+CO+10 Movement Rate MOB/2+1 Spellcasting MND+AU-AV")
        #expect(found.map(\.name) == ["Hit Points", "Movement Rate", "Spellcasting"])
        #expect(found.map(\.expression) == ["BOD + CO + 10", "MOB/2 + 1", "MND + AU - AV"])
    }

    @Test("A bonus on one value is no formula Table, sums of values are")
    func formulaTables() {
        let sums = Book.table("Combat", page: 15, [("Hit Points", "BOD+CO+10"), ("Defense", "BOD+CO+AV"), ("Move", "MOB/2+1")])
        let bonuses = Book.table("Priority", page: 62, [("Priority 2", "MW+2"), ("Priority 1", "MW+3")])
        #expect(RulePdfStepDeriver.isFormulaTable(sums))
        #expect(!RulePdfStepDeriver.isFormulaTable(bonuses))
    }

    @Test("A cost grid headed CLASS takes its points from the text above it")
    func classGrid() {
        let grid = RulePdfStepDeriver.costGrid(in: chapter([
            "2 Progress Points (PP) are gained; the cost of each depends on the class.",
            "CLASS ST CO TP", "Fighter 2 2 3", "Scout 3 3 3",
        ]))
        #expect(grid?.points == "PP")
        #expect(grid?.rows.map(\.label) == ["Fighter", "Scout"])
        #expect(RulePdfStepDeriver.costGrid(in: chapter(["CLASS ST CO TP", "Fighter 2 2 3"])) == nil)
    }

    @Test("Points of two words are a gain")
    func progressPoints() {
        let gains = RulePdfStepDeriver.gainsFound(in: [(0, "A character receives two Progress Points (PP) and 1 Talent Point (TP).", false)])
        #expect(gains.map(\.name) == ["PP", "TP"])
        #expect(gains.map(\.amount) == [2, 1])
    }

    // MARK: - From the book to a Character

    /// The Rules the import saves and the Tables they link, as the generator reads them.
    private func rules() throws -> (creation: CharacterCreationRule, levelUp: CharacterCreationRule, tables: [CharacterRuleTable]) {
        let derivation = Book.derivation
        let all = Book.tables + derivation.lists
        let ids = all.map { _ in UUID() }
        let links = zip(all, ids).map { LinkBuilder.markdown(name: $0.name, module: .table, itemId: $1) }
        let tables = zip(all, links).map { table, link in
            CharacterRuleTable(link: link, name: table.name, rows: table.rows.map { ($0.name, $0.content) })
        }
        func rule(_ chapter: RulePdfChapter, _ derived: [RulePdfDerivedStep]) -> CharacterCreationRule {
            let written = RulePdfWrittenChapter(chapter: chapter, steps: RulePdfStepWriter.plainSteps(chapter, tables: []))
            let entries = RuleRootModel.ruleEntries(
                of: written, derived: derived, links: links, tableNames: all.map(\.name),
                rows: all.map { $0.rows.map(\.content) }, tablesLabel: "Tabellen:"
            ).entries
            return CharacterCreationRule(id: UUID(), name: chapter.title, steps: entries.map {
                CharacterCreationRule.Step(id: $0.id, title: $0.name, text: $0.content, step: $0.step, parentId: $0.parentId)
            })
        }
        return (rule(Book.creation, derivation.creation), rule(Book.levelUp, derivation.levelUp), tables)
    }

    private func compose(level: Int, seed: UInt64) throws -> CharacterRuleComposer.Composed {
        let rules = try rules()
        var composed = CharacterRuleComposer.compose(
            creation: rules.creation, levelUp: rules.levelUp, level: level, tables: rules.tables, blueprint: { _ in nil }
        )
        var random = SeededGenerator(seed: seed)
        composed.run.rollAll(using: &random)
        return composed
    }

    private func number(_ values: [String: String], _ name: String) -> Int {
        Int(values[name] ?? "") ?? 0
    }

    private func entries(_ values: [String: String], _ name: String) -> [String] {
        CharacterRuleRun.parts(values[name])
    }

    @Test("A new Character gets its points within the limits, one talent and, as a caster, one spell of level 1", arguments: 1...30)
    func newCharacter(seed: Int) throws {
        let composed = try compose(level: 1, seed: UInt64(seed))
        let values = composed.run.values

        let attributes = ["körper", "agilität", "geist"].map { number(values, $0) }
        #expect(attributes.reduce(0, +) == 20)
        #expect(attributes.allSatisfy { (4...8).contains($0) })
        #expect(properties.map { number(values, $0) }.reduce(0, +) == 10)
        // A human's two points can go into one talent twice.
        #expect(entries(values, "talente").map { CharacterRuleRun.ranked($0).rank }.reduce(0, +) == (values["volk"] == "Mensch" ? 2 : 1))
        #expect(values["tp"] == "0")
        #expect(values["lp"] == "0")
        #expect(values["gm"] == "10")
        #expect(values["stufe"] == "1")
        if values["klasse"] == "Zauberwirker" {
            let school = try #require(values["zauberschule"])
            let spells = entries(values, "zaubersprüche")
            #expect(spells.count == 1)
            let level1 = school == "Heiler" ? ["Blenden", "Licht", "Heilende Hand", "Vertreiben"] : ["Feuerstrahl", "Licht", "Öffnen"]
            #expect(spells.allSatisfy(level1.contains))
        } else {
            #expect(values["zauberschule"] == nil)
            #expect(values["zaubersprüche"] == nil)
        }
        // Talents of other classes and higher levels are not offered.
        let talents = entries(values, "talente")
        #expect(!talents.contains("Raserei"))
        #expect(!talents.contains("Stabbindung"))
        if values["klasse"] == "Krieger" { #expect(talents.allSatisfy { ["Ausweichen", "Bildung", "Blocker"].contains(CharacterRuleRun.ranked($0).name) }) }

        let sheet = composed.sheet
        let all = sheet.values(from: values, additions: composed.run.additions)
        #expect(all["lebenskraft"] == String(number(values, "körper") + number(values, "härte") + 10))
    }

    @Test("Level-ups spend the learning points by the costs of the class and add talents and spells", arguments: 1...30)
    func higherLevel(seed: Int) throws {
        let composed = try compose(level: 6, seed: UInt64(seed))
        let values = composed.run.values

        #expect(values["stufe"] == "6")
        // Five levels give 10 learning points: each is spent at the price of the class, or kept.
        var spent = 0
        for slot in composed.run.slots {
            guard case let .spread(bought) = composed.run.results[slot.id] else { continue }
            let costs = composed.run.costs(of: slot)
            guard !costs.isEmpty, composed.run.activeSlots.contains(slot) else { continue }
            let klasse = try #require(composed.run.action(of: slot)?.step.conditions.first?.value)
            #expect(klasse == values["klasse"])
            spent += costs.reduce(0) { $0 + $1.cost * (bought[$1.name] ?? 0) }
        }
        #expect(spent + number(values, "lp") == 10)
        #expect(number(values, "tp") == 0)
        #expect(entries(values, "talente").map { CharacterRuleRun.ranked($0).rank }.reduce(0, +) >= 6)
        #expect(entries(values, "talente").allSatisfy { !$0.hasPrefix("Raserei") })
        if values["klasse"] == "Zauberwirker" {
            #expect(entries(values, "zaubersprüche").count > 1)
        }
    }

    /// The Rules as the import saves them when the talents and spells became list Rules.
    private func listRules() throws -> (creation: CharacterCreationRule, tables: [CharacterRuleTable]) {
        let derivation = Book.derivation
        let all = Book.tables + derivation.lists
        let candidates = [
            CharacterRuleListCandidate(
                name: "Talentbeschreibungen", rows: Book.tables[3].rows.map { ($0.name, $0.content) }, page: 27, isDice: false
            ),
            CharacterRuleListCandidate(name: "Liste der Zaubersprüche", rows: [
                ("Feuerstrahl", "Zielzauber, Zauberer 1: ZB: +1"), ("Licht", "Zaubern, Heiler 1, Zauberer 1: ZB: +0"),
                ("Heilende Hand", "Zaubern, Heiler 1: ZB: +1")
            ], page: 58, isDice: false)
        ]
        let choice = CharacterRuleListImportChoice(
            candidates: candidates, texts: [], computed: [],
            classChoices: RuleRootModel.classChoices(of: derivation, tables: all)
        )
        choice.selection = [0, 1]
        var lists: [CharacterRuleTable] = []
        var made: [RulePdfMadeList] = []
        for (index, candidate) in candidates.enumerated() {
            let link = LinkBuilder.markdown(name: candidate.name, module: .rule, itemId: UUID())
            let steps = choice.steps(
                of: CharacterRuleTable(link: "", name: candidate.name, rows: candidate.rows), candidate: index, existing: []
            )
            lists.append(CharacterRuleTable(link: link, name: candidate.name, rows: [], list: steps.map {
                CharacterRuleList.Entry(id: $0.id, name: $0.title, text: $0.text, requirements: $0.step?.requirements ?? [])
            }))
            made.append(RulePdfMadeList(link: link, plan: choice.plan(of: index)))
        }
        let wired = RuleRootModel.usingLists(derivation, names: all.map(\.name), lists: made, lastParagraph: 0, language: "de")
        let links = all.map { LinkBuilder.markdown(name: $0.name, module: .table, itemId: UUID()) }
        let written = RulePdfWrittenChapter(chapter: Book.creation, steps: RulePdfStepWriter.plainSteps(Book.creation, tables: []))
        let entries = RuleRootModel.ruleEntries(
            of: written, derived: wired.creation, links: links, tableNames: all.map(\.name),
            rows: all.map { $0.rows.map(\.content) }, tablesLabel: "Tabellen:"
        ).entries
        let creation = CharacterCreationRule(id: UUID(), name: "Erschaffung", steps: entries.map {
            CharacterCreationRule.Step(id: $0.id, title: $0.name, text: $0.content, step: $0.step, parentId: $0.parentId)
        })
        let tables = zip(all, links).map { table, link in
            CharacterRuleTable(link: link, name: table.name, rows: table.rows.map { ($0.name, $0.content) })
        }
        return (creation, tables + lists)
    }

    @Test("With list Rules, talents and spells go into their groups, spells calculated from a value with a die", arguments: 1...30)
    func fromLists(seed: Int) throws {
        let rules = try listRules()
        var composed = CharacterRuleComposer.compose(
            creation: rules.creation, levelUp: nil, level: 1, tables: rules.tables, blueprint: { _ in nil }
        )
        var random = SeededGenerator(seed: UInt64(seed))
        composed.run.rollAll(using: &random)

        let values = composed.run.values
        let talents = composed.run.entryValues.filter { $0.list == "Talente" }
        #expect(!talents.isEmpty)
        #expect(talents.allSatisfy { $0.expression == nil && $0.link?.contains("RPG://") == true })
        #expect(composed.sheet.groups.contains("Talente"))
        let spells = composed.run.entryValues.filter { $0.list == "Zauber" }
        if values["klasse"] == "Zauberwirker" {
            // The school, not the class, says which spells are offered.
            let school = try #require(values["zauberschule"])
            let spell = try #require(spells.first)
            #expect(spells.count == 1)
            #expect((school == "Heiler" ? ["Licht", "Heilende Hand"] : ["Feuerstrahl", "Licht"]).contains(spell.name))
            #expect(spell.dice == "D20")
            let expected = ["Feuerstrahl": "Zielzauber + 1", "Licht": "Zaubern + 0", "Heilende Hand": "Zaubern + 1"]
            #expect(spell.expression == expected[spell.name])
        } else {
            #expect(spells.isEmpty)
        }
    }

    @Test("A Character of the highest level is rolled within a few seconds", .timeLimit(.minutes(1)))
    func highestLevel() throws {
        let composed = try compose(level: CharacterRuleAction.largestLevel, seed: 5)

        #expect(composed.run.values["stufe"] == String(CharacterRuleAction.largestLevel))
    }

    @Test("Level Up of a Character that exists: points by its class, a talent rank and spells up to the new level")
    func levelUpOfACharacter() throws {
        let rules = try rules()
        var character = CharacterLevelUpCharacter(id: UUID(), name: "Elf", level: 3)
        character.values = [
            "klasse": "Zauberwirker", "zauberschule": "Zauberer", "talente": "Bildung", "tp": "0", "lp": "1",
            "verstand": "2", "aura": "3", "stufe": "3", "zaubersprüche": "Feuerstrahl",
        ]
        character.names = Dictionary(character.values.keys.map { ($0, $0.capitalized) }, uniquingKeysWith: { first, _ in first })
        character.formulas = ["lebenskraft"]
        let sut = CharacterLevelUpModel(steps: CharacterLevelUpSteps(
            rules: { [CharacterCreationRuleChoice(id: rules.levelUp.id, name: rules.levelUp.name)] },
            rule: { _ in rules.levelUp },
            tables: { _ in rules.tables },
            availableModels: { [] },
            character: { _ in character },
            apply: { _ in true }
        ))

        sut.begin(characterId: character.id)

        let changes = Dictionary(sut.changes.map { ($0.id, $0.new) }, uniquingKeysWith: { first, _ in first })
        #expect(sut.hasActions)
        #expect(changes["stufe"] == "4")
        let talents = CharacterRuleRun.parts(changes["talente"])
        #expect(talents.map { CharacterRuleRun.ranked($0).rank }.reduce(0, +) >= 2)
        #expect(talents.allSatisfy { ["Ausweichen", "Bildung", "Feuermagier"].contains(CharacterRuleRun.ranked($0).name) })
        let spells = CharacterRuleRun.parts(changes["zaubersprüche"])
        #expect(spells.first == "Feuerstrahl")
        #expect(spells.count > 1)
        // Three learning points: a property of the class for two, or saved.
        let points = Int(changes["lp"] ?? "1") ?? -1
        #expect((0...3).contains(points))
    }
}
#endif
