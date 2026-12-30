// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
import Foundation
import Testing

@testable import CharacterRPG

/// What a roll of the Rules may never do, checked over many seeds: spend more than there is, pass a maximum or a rank, or
/// give what the level does not allow. And what a level-up may change.
@MainActor
@Suite("Character rule limits")
struct CharacterRuleLimitTests {
    private static let link = "[Talents](RPG://TABLES/0/99999999-2222-3333-4444-555555555555)"

    private func number(_ name: String, in values: [String: String]) -> Int {
        values[name].flatMap { Int($0) } ?? 0
    }

    @Test("Spent points stay within what there is and within each maximum", arguments: 1...40)
    func spending(seed: Int) {
        let steps = [
            RuleStep(kind: .set, name: "Points", expression: "11"),
            RuleStep(kind: .set, name: "Body", expression: "4"),
            RuleStep(kind: .set, name: "Mind", expression: "1"),
            RuleStep(kind: .spend, name: "Points", costs: [RuleStepCost(name: "Body", cost: 3, maximum: 7), RuleStepCost(name: "Mind", cost: 2, maximum: 4)])
        ]
        var generator = SeededGenerator(seed: UInt64(seed))
        var run = CharacterRuleRun(actions: steps.map { CharacterRuleAction($0) }, tables: [:])

        run.rollAll(using: &generator)

        let body = number("body", in: run.values), mind = number("mind", in: run.values)
        let spent = 3 * (body - 4) + 2 * (mind - 1)
        #expect((4...7).contains(body), "\(run.values)")
        #expect((1...4).contains(mind), "\(run.values)")
        #expect(spent > 0 && spent <= 11, "\(run.values)")
    }

    @Test("A choice respects ranks and the level an entry needs", arguments: 1...40)
    func ranks(seed: Int) {
        let rows = [
            CharacterRuleRun.Row(value: "Strike", maximumRank: 2),
            CharacterRuleRun.Row(value: "Guard"),
            CharacterRuleRun.Row(value: "Rage", level: 5)
        ]
        let step = RuleStep(kind: .choice, name: "Talent", tables: [RuleStepTable(link: Self.link)], count: 5)
        var generator = SeededGenerator(seed: UInt64(seed))
        var run = CharacterRuleRun(actions: [CharacterRuleAction(step)], tables: [Self.link: rows])

        run.rollAll(using: &generator)

        let held = CharacterRuleRun.parts(run.values["talent"]).map(CharacterRuleRun.ranked)
        #expect(Set(held.map(\.name)) == ["Strike", "Guard"], "\(run.values)")
        #expect(held.count == 2, "a rank is written into its entry: \(run.values)")
        #expect(held.first { $0.name == "Strike" }?.rank == 2)
        #expect(held.first { $0.name == "Guard" }?.rank == 1)
    }

    @Test("Spells never cost more than the levels give, and none is above the level", arguments: 1...40)
    func spellLevels(seed: Int) {
        let rows = [
            CharacterRuleRun.Row(value: "Spark", level: 1), CharacterRuleRun.Row(value: "Glow", level: 1),
            CharacterRuleRun.Row(value: "Flame", level: 2), CharacterRuleRun.Row(value: "Storm", level: 3),
            CharacterRuleRun.Row(value: "Nova", level: 4)
        ]
        let step = RuleStep(kind: .choice, name: "Spell", tables: [RuleStepTable(link: Self.link)], sumsToLevel: true)
        let actions = CharacterRuleRun.actions(creation: [], levelUp: [CharacterRuleAction(step)], level: 3)
        var generator = SeededGenerator(seed: UInt64(seed))
        var run = CharacterRuleRun(actions: actions, tables: [Self.link: rows])

        run.rollAll(using: &generator)

        let chosen = CharacterRuleRun.parts(run.values["spell"]).map { CharacterRuleRun.ranked($0).name }
        let levels = chosen.compactMap { name in rows.first { $0.value == name }?.level }
        #expect(!chosen.isEmpty)
        #expect(!chosen.contains("Nova"), "\(chosen)")
        #expect(Set(chosen).count == chosen.count, "\(chosen)")
        // The level-ups to 2 and to 3 give that many levels of spells.
        #expect(levels.reduce(0, +) <= 5, "\(chosen)")
    }

    @Test("A value held as a link stands for its words: in a condition, and when its entry gets a rank")
    func linkedValues() {
        let klasse = "[Krieger](RPG://TABLES/0/99999999-2222-3333-4444-555555555555)"
        let talent = "[Strike](RPG://TABLES/0/99999999-2222-3333-4444-555555555555)"
        let rows = [CharacterRuleRun.Row(value: "Strike", maximumRank: 3)]
        let step = RuleStep(
            kind: .choice, name: "Talent", tables: [RuleStepTable(link: Self.link)],
            conditions: [RuleStepCondition(name: "Klasse", value: "Krieger")]
        )
        var generator = SeededGenerator(seed: 1)
        var run = CharacterRuleRun(
            actions: [CharacterRuleAction(step)], tables: [Self.link: rows], base: ["klasse": klasse, "talent": talent]
        )

        run.rollAll(using: &generator)

        #expect(run.values["talent"] == "\(talent) II")
    }

    // MARK: - Level-up

    private struct Party {
        var root: CharacterRootModel
        var characterId: UUID
        var groupId: UUID
        var friendId: UUID
    }

    /// An elf with a group that holds its life points, and a link to another Character.
    private func makeParty() async throws -> Party {
        let root = try await MockRoot.importTestData()
        try await MockRoot.resetTestData(for: root)
        let characterId = UUID(), groupId = UUID(), friendId = UUID()
        root.itemController.replace(
            model: ValueModel(id: groupId, name: "Body", entries: [ValueEntryModel(id: UUID(), name: "LK", type: .number, value: "18")], groupId: characterId),
            isInsert: true
        )
        root.itemController.replace(
            model: ValueModel(id: friendId, name: "Friend", entries: [ValueEntryModel(id: UUID(), name: "LK", type: .number, value: "99")]),
            isInsert: true
        )
        root.itemController.replace(
            model: ValueModel(id: characterId, name: "Elf", entries: [
                ValueEntryModel(id: UUID(), name: "Friend", type: .text, value: "", valueId: friendId),
                ValueEntryModel(id: UUID(), name: "Body", type: .text, value: "", valueId: groupId)
            ]),
            isInsert: true
        )
        return Party(root: root, characterId: characterId, groupId: groupId, friendId: friendId)
    }

    private func result(for party: Party) -> CharacterLevelUpResult {
        CharacterLevelUpResult(
            characterId: party.characterId, level: 2,
            changes: [CharacterLevelUpChange(name: "LK", old: "18", new: "20"), CharacterLevelUpChange(name: "PP", old: "", new: "1")]
        )
    }

    private func library(_ id: UUID, in party: Party) throws -> ValueModel {
        try #require(party.root.itemController.itemSync(for: id, noGame: true))
    }

    private func values(of model: ValueModel) -> [String: String] {
        Dictionary(model.entries.filter { $0.valueId == nil }.map { ($0.name, $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    @Test("A level-up changes the Character and its groups, never a linked Character, and twice is like once")
    func levelUpOfGroups() async throws {
        let party = try await makeParty()
        #expect(party.root.levelUpCharacter(party.characterId)?.values == ["lk": "18"], "the friend's values are not the elf's")

        #expect(party.root.applyLevelUp(result(for: party)))
        #expect(party.root.applyLevelUp(result(for: party)))

        #expect(try library(party.characterId, in: party).level == 2)
        #expect(try values(of: library(party.characterId, in: party)) == ["PP": "1"])
        #expect(try library(party.characterId, in: party).entries.count == 3)
        #expect(try values(of: library(party.groupId, in: party)) == ["LK": "20"])
        #expect(try values(of: library(party.friendId, in: party)) == ["LK": "99"])
        #expect(try library(party.friendId, in: party).level == 1)
    }

    @Test("A level-up during a game reaches the library, without the damage of the game")
    func levelUpDuringGame() async throws {
        let party = try await makeParty()
        party.root.itemController.itemDataModel.isGameMode = true
        defer { party.root.itemController.itemDataModel.isGameMode = false }
        let group = try #require(party.root.itemController.itemSync(for: party.groupId))
        let damaged = group.copy()
        damaged.entries[0].value = "18|-3"
        party.root.itemController.replaceInGameMemory(model: damaged)

        #expect(party.root.applyLevelUp(result(for: party)))

        #expect(try library(party.characterId, in: party).level == 2)
        let saved = try values(of: library(party.groupId, in: party))
        #expect(saved == ["LK": "20"], "\(saved)")
        let inGame = try #require(party.root.itemController.itemSync(for: party.groupId))
        #expect(inGame.entries[0].value == "20|-3", "the damage of the game stays")

        while party.root.editController.canUndo { party.root.editController.undo() }

        #expect(try values(of: library(party.groupId, in: party)) == ["LK": "18"])
        let undone = try #require(party.root.itemController.itemSync(for: party.groupId))
        #expect(undone.entries[0].value == "18|-3", "the undo gives the game its own value back")
    }
}
#endif
