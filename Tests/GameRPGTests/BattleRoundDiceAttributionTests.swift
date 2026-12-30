// @copyright André Trettin

import AdventureRPG
import CoreRPG
import DiceRPG
import Foundation
import Testing

@testable import GameRPG
@testable import MapRPG

@MainActor
@Suite("Battle round dice attribution")
struct BattleRoundDiceAttributionTests {
    @Test("Character dice results appear below the matching battle photo")
    func characterDiceMatchesPlayerAndNonPlayerRows() async throws {
        // Given
        let root = try await MockRoot.createGameRoot()
        let masterId = UUID()
        let playerId = UUID()
        let playerCharacterId = UUID()
        let monsterCharacterId = UUID()
        root.gameModel.gameConfig = GameConfigModel(
            id: masterId,
            state: .started,
            master: MasterGameModel(id: masterId, type: .master, name: "Master")
        )

        let room = MapEntryModel(
            id: UUID(),
            name: "Room",
            content: "",
            coordinates: [
                CGPoint(x: 0, y: 0),
                CGPoint(x: 100, y: 0),
                CGPoint(x: 100, y: 100),
                CGPoint(x: 0, y: 100)
            ],
            focused: true
        )
        let playerPin = MapPinModel(
            id: playerId,
            name: "Player",
            characterId: playerCharacterId,
            location: CGPoint(x: 20, y: 20),
            isPlayer: true,
            players: [playerId]
        )
        let monsterPin = MapPinModel(
            id: UUID(),
            name: "Monster",
            characterId: monsterCharacterId,
            location: CGPoint(x: 60, y: 60)
        )
        let map = MapModel(
            id: UUID(),
            name: "Battle map",
            entries: [room],
            mapPins: [playerPin, monsterPin]
        )
        root.mapRoot.gameController.setGame(item: map, itemId: map.id)
        #expect(root.mapRoot.gameController.startBattle(itemId: map.id))

        let battle = root.battleRoundController.model
        let player = try #require(battle.combatant(pinId: playerPin.id))
        let monster = try #require(battle.combatant(pinId: monsterPin.id))
        let playerRoll = result(characterId: playerCharacterId, total: 17)
        let monsterRoll = result(characterId: monsterCharacterId, total: 11)

        // When
        root.battleRoundController.recordDiceResult(playerRoll, senderId: playerId, isMaster: false)
        root.battleRoundController.recordDiceResult(monsterRoll, senderId: masterId, isMaster: true)

        // Then: Surprise stores each result on that combatant's own row.
        let playerEntry = try #require(battle.entries.first { $0.attackerId == player.id })
        let monsterEntry = try #require(battle.entries.first { $0.attackerId == monster.id })
        #expect(playerEntry.rolls.filter { $0.combatantId == player.id }.map(\.total) == [17])
        #expect(monsterEntry.rolls.filter { $0.combatantId == monster.id }.map(\.total) == [11])

        // An unlinked master die uses a manually selected non-player target.
        #expect(root.battleRoundController.selectRollRecipient(monster.id))
        root.battleRoundController.recordDiceResult(
            result(characterId: nil, total: 8),
            senderId: masterId,
            isMaster: true
        )
        let updatedMonsterEntry = try #require(
            battle.entries.first { $0.attackerId == monster.id }
        )
        #expect(updatedMonsterEntry.rolls.filter { $0.combatantId == monster.id }.map(\.total) == [11, 8])
    }

    /// CODE_AUDIT_31 §5.48: two monsters of one Character; the selected target gets the roll.
    @Test("A roll from a shared Character goes to the selected roll target")
    func sharedCharacterRollGoesToSelectedTarget() async throws {
        let root = try await MockRoot.createGameRoot()
        let masterId = UUID()
        let monsterCharacterId = UUID()
        root.gameModel.gameConfig = GameConfigModel(
            id: masterId,
            state: .started,
            master: MasterGameModel(id: masterId, type: .master, name: "Master")
        )
        let room = MapEntryModel(
            id: UUID(), name: "Room", content: "",
            coordinates: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100), CGPoint(x: 0, y: 100)],
            focused: true
        )
        let first = MapPinModel(id: UUID(), name: "Goblin 1", characterId: monsterCharacterId, location: CGPoint(x: 20, y: 20))
        let second = MapPinModel(id: UUID(), name: "Goblin 2", characterId: monsterCharacterId, location: CGPoint(x: 60, y: 60))
        let map = MapModel(id: UUID(), name: "Battle map", entries: [room], mapPins: [first, second])
        root.mapRoot.gameController.setGame(item: map, itemId: map.id)
        #expect(root.mapRoot.gameController.startBattle(itemId: map.id))
        let battle = root.battleRoundController.model
        let secondCombatant = try #require(battle.combatant(pinId: second.id))
        #expect(root.battleRoundController.selectRollRecipient(secondCombatant.id))

        root.battleRoundController.recordDiceResult(result(characterId: monsterCharacterId, total: 13), senderId: masterId, isMaster: true)

        let rolls = battle.entries.flatMap(\.rolls)
        #expect(rolls.map(\.combatantId) == [secondCombatant.id])
    }

    /// CODE_AUDIT_32 §5.80: the host of a Solo Game rolls its own dice without a Character on them.
    @Test("In a Solo Game the host's die on its Character's turn is its Character's")
    func soloHostRollsForItsCharacter() async throws {
        let root = try await MockRoot.createGameRoot()
        let masterId = UUID(), characterId = UUID(), adventureId = UUID(), endId = UUID()
        root.gameModel.gameConfig = GameConfigModel(
            id: masterId,
            state: .started,
            master: MasterGameModel(id: masterId, type: .master, name: "Master")
        )
        let room = MapEntryModel(
            id: UUID(), name: "Room", content: "",
            coordinates: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100), CGPoint(x: 0, y: 100)],
            focused: true
        )
        let hero = MapPinModel(id: UUID(), name: "Hero", characterId: characterId, location: CGPoint(x: 20, y: 20), isPlayer: true)
        let goblin = MapPinModel(id: UUID(), name: "Goblin", characterId: UUID(), location: CGPoint(x: 60, y: 60))
        let map = MapModel(id: UUID(), name: "Battle map", entries: [room], mapPins: [hero, goblin])
        root.mapRoot.gameController.setGame(item: map, itemId: map.id)
        #expect(root.mapRoot.gameController.startBattle(itemId: map.id))
        let link = LinkBuilder.markdown(name: "Go", module: .adventure, itemId: adventureId, entryId: endId)
        let tree = try #require(CoMasterTree(title: "T", entries: [
            AdventureEntryModel(id: UUID(), name: "Start", content: "→ \(link)"),
            AdventureEntryModel(id: endId, name: "End", content: "Done.")
        ]))
        root.gameModel.coMaster = CoMasterGameModel(tree: tree, adventureId: adventureId)
        root.gameModel.selectedCharacter = characterId

        let battle = root.battleRoundController.model
        let heroCombatant = try #require(battle.combatant(pinId: hero.id))
        let goblinCombatant = try #require(battle.combatant(pinId: goblin.id))
        #expect(root.battleRoundController.selectRollRecipient(goblinCombatant.id))
        battle.activeAttackerId = heroCombatant.id

        root.battleRoundController.recordDiceResult(result(characterId: nil, total: 7), senderId: masterId, isMaster: true)

        #expect(battle.entries.flatMap(\.rolls).map(\.combatantId) == [heroCombatant.id])

        // On the foe's turn it goes to the roll target, as before.
        battle.activeAttackerId = goblinCombatant.id
        root.battleRoundController.recordDiceResult(result(characterId: nil, total: 9), senderId: masterId, isMaster: true)

        #expect(battle.entries.flatMap(\.rolls).filter { $0.total == 9 }.map(\.combatantId) == [goblinCombatant.id])
    }

    @Test("A coup is stored as a critical roll and a fumble as a fumble")
    func diceResultMapsToBattleOutcome() {
        #expect(BattleRoundController.battleOutcome(of: result(characterId: nil, total: 20, result: .coup)) == .critical)
        #expect(BattleRoundController.battleOutcome(of: result(characterId: nil, total: 1, result: .fumble)) == .fumble)
        #expect(BattleRoundController.battleOutcome(of: result(characterId: nil, total: 12)) == nil)
    }

    private func result(
        characterId: UUID?,
        total: Int,
        result: DiceResultModel.DiceResult = .rolled
    ) -> DiceResultModel {
        let category = characterId.map {
            ResultCategory(id: $0, module: .value)
        } ?? ResultCategory(id: UUID(), module: .dice)
        let dice = DiceSnapshot(
            id: UUID(),
            name: "D20",
            dice: [],
            resultCategory: category
        )
        return DiceResultModel(
            diceModel: dice,
            result: result,
            values: "d20",
            sum: total,
            checked: false
        )
    }
}
