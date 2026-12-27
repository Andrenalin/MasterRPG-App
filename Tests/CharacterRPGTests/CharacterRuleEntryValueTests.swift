// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import Testing

@testable import CharacterRPG

/// Choices whose entries are values of their own: a talent is an entry of the Character, linked to the Table, that holds
/// its rank.
@MainActor
@Suite("Entries that are values with a rank")
struct CharacterRuleEntryValueTests {

    private let tableId = UUID()
    private let abklingenId = UUID()
    private let blockId = UUID()

    private var tableLink: String {
        LinkBuilder.markdown(name: "Talente", module: .table, itemId: tableId)
    }

    private var abklingenLink: String {
        LinkBuilder.markdown(name: "Abklingen", module: .table, itemId: tableId, entryId: abklingenId)
    }

    private var table: CharacterRuleTable {
        CharacterRuleTable(
            link: tableLink, name: "Talente",
            rows: [
                ("Abklingen", "ZAW 4 (V), ERZ 10 (X): Dieses Talent senkt die Zauberabklingzeit."),
                ("Block", "KRI 1 (III): Block.")
            ],
            entryIds: ["abklingen": abklingenId, "block": blockId]
        )
    }

    /// A level-up Rule with a talent point and its choice. No step of it names the class.
    private func rule() -> CharacterCreationRule {
        let choice = RuleStep(
            kind: .choice, name: "Talente", tables: [RuleStepTable(link: tableLink)], countFrom: "TP",
            entriesAreValues: true
        )
        return CharacterCreationRule(id: UUID(), name: "Level up", steps: [RuleStep(kind: .add, options: ["TP"], amount: 1), choice].map {
            CharacterCreationRule.Step(id: UUID(), title: $0.name, text: "", step: $0)
        })
    }

    private func character(level: Int, values: [String: String]) -> CharacterLevelUpCharacter {
        CharacterLevelUpCharacter(
            id: UUID(), name: "Mira", level: level, values: values,
            names: Dictionary(uniqueKeysWithValues: values.keys.map { ($0, $0.capitalized) })
        )
    }

    private func changes(level: Int, values: [String: String]) -> [String: CharacterLevelUpChange] {
        let rule = rule()
        let character = character(level: level, values: values)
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

    @Test("A talent point raises the rank the talent's own value holds, and no list is kept")
    func raisesRank() {
        let changes = changes(level: 4, values: ["klasse": "Zauberwirker", "abklingen": "1", "tp": "0"])

        #expect(changes.keys.sorted() == ["abklingen"])
        #expect(changes["abklingen"]?.old == "1")
        #expect(changes["abklingen"]?.new == "2")
    }

    @Test("The level and highest rank of the class hold, also with no step that names the class", arguments: [
        // The level that is reached has to be the one the Table asks for.
        (level: 2, heroClass: "", rank: "", expected: nil),
        (level: 3, heroClass: "", rank: "", expected: "1"),
        (level: 9, heroClass: "", rank: "4", expected: "5"),
        (level: 9, heroClass: "", rank: "5", expected: nil),
        // The hero class raises the highest rank from level 10.
        (level: 9, heroClass: "Erzmagier", rank: "5", expected: "6"),
        (level: 8, heroClass: "Erzmagier", rank: "5", expected: nil),
        (level: 20, heroClass: "Erzmagier", rank: "10", expected: nil)
    ])
    func classLimits(level: Int, heroClass: String, rank: String, expected: String?) {
        var values = ["klasse": "Zauberwirker", "tp": "0"]
        if !heroClass.isEmpty { values["heldenklasse"] = heroClass }
        if !rank.isEmpty { values["abklingen"] = rank }

        let changes = changes(level: level, values: values)

        #expect(changes["abklingen"]?.new == expected)
        // A point that buys nothing is kept.
        #expect(changes["tp"]?.new == (expected == nil ? "1" : nil))
    }

    @Test("A new talent is linked to its Table entry and belongs to the choice's group")
    func newTalent() {
        let changes = changes(level: 3, values: ["klasse": "Zauberwirker", "tp": "0"])

        #expect(changes["abklingen"]?.name == "Abklingen")
        #expect(changes["abklingen"]?.link == abklingenLink)
        #expect(changes["abklingen"]?.group == "Talente")
    }

    @Test("A talent of another class is not offered")
    func otherClass() {
        let changes = changes(level: 3, values: ["klasse": "Krieger", "tp": "0"])

        #expect(changes["block"]?.new == "1")
        #expect(changes["abklingen"] == nil)
    }

    @Test("A rank a list of talents holds counts, and the talent gets its own value from it")
    func rankFromList() {
        let changes = changes(level: 9, values: ["klasse": "Zauberwirker", "talente": "Abklingen III", "tp": "0"])

        #expect(changes["abklingen"]?.new == "4")
        #expect(changes["talente"] == nil)
    }

    @Test("The generator gives a chosen talent a number of its own, linked, and no list")
    func generatedSheet() {
        let creation = rule()
        var composed = CharacterRuleComposer.compose(
            creation: creation, levelUp: nil, level: 1, tables: [table], blueprint: { _ in nil }
        )
        var random = SeededGenerator(seed: 1)
        composed.run.rollAll(using: &random)

        let fields = composed.sheet.fields

        // Without a class every talent is open: one of the two was taken.
        let talents = fields.filter { $0.group == "Talente" }
        #expect(talents.count == 1)
        #expect(talents.first?.type == .number)
        #expect(talents.first?.isPerEntry == true)
        #expect(talents.first?.link?.contains(tableId.uuidString) == true)
        #expect(!fields.contains { $0.id == "talente" })
        #expect(talents.first.flatMap { composed.run.values[$0.id] } == "1")
    }

    @Test("Saving puts a new talent, linked, into the Character's group of that name")
    func savesIntoGroup() async throws {
        let root = try await MockRoot.importTestData()
        try await MockRoot.resetTestData(for: root)
        let characterId = UUID()
        let groupId = UUID()
        root.itemController.replace(
            model: ValueModel(id: groupId, name: "Talente", entries: [], groupId: characterId), isInsert: true
        )
        root.itemController.replace(
            model: ValueModel(id: characterId, name: "Mira", entries: [
                ValueEntryModel(id: UUID(), name: "Talente", type: .text, value: "", valueId: groupId)
            ]),
            isInsert: true
        )

        #expect(root.applyLevelUp(CharacterLevelUpResult(
            characterId: characterId, level: 4,
            changes: [CharacterLevelUpChange(name: "Abklingen", old: "", new: "1", link: abklingenLink, group: "Talente")]
        )))

        let group = try #require(root.itemController.itemSync(for: groupId))
        #expect(group.entries.map(\.name) == [abklingenLink])
        #expect(group.entries.map(\.value) == ["1"])
        // The next level-up reads it by its words.
        #expect(root.levelUpCharacter(characterId)?.values["abklingen"] == "1")
    }

    @Test("Only a step that has the setting writes it")
    func coding() throws {
        var step = RuleStep(kind: .choice, name: "Talente")
        let plain = try #require(String(data: JSONEncoder().encode(step), encoding: .utf8))
        #expect(!plain.contains("valueEntries"))

        step.entriesAreValues = true
        #expect(try JSONDecoder().decode(RuleStep.self, from: JSONEncoder().encode(step)) == step)
        step.entriesAreValues = false
        #expect(step == RuleStep(kind: .choice, name: "Talente"))
    }
}

#endif
