// @copyright André Trettin

import CoreRPG
import AVFoundation
import Foundation
import Synchronization
import Observation
import os.log
import RPGResources

@MainActor @Observable
final class DiceGameModel {
    init() {}
    
    let audioPlayer: AVPlayer = AVPlayer()
    /// The players whose dice are hidden, by sender id (the dice id for a set without a known
    /// sender), not by display name: two players with one name hide separately.
    /// See CODE_AUDIT_26 §5.109.
    var hiddenPlayers: Set<UUID> = []
    var playerDice: [DiceModel] = []
    /// The device that shared each of `playerDice` (dice id to sender id).
    var playerDiceSenders: [UUID: UUID] = [:]
    var playerSupporterTiers: [UUID: SupporterTier] = [:]
    var masterDiceName: String?

    /// Cancelled and replaced on every roll so a rapid sequence of rolls can't queue up
    /// out-of-order widget updates. See CODE_AUDIT §3.3.
    @ObservationIgnored
    var diceUpdateWidgetTask: Task<Void, Never>?
    /// The delayed roll each dice set waits on, so a second `rollDice` before it fires replaces
    /// it instead of adding a second result to every die. See CODE_AUDIT_23 §5.14.
    @ObservationIgnored
    var pendingRollTasks: [UUID: Task<Void, Never>] = [:]
    /// Where each game dice's last roll is remembered, set by the app's game session. It outlives
    /// `reset()`: the session owns it and clears it itself.
    @ObservationIgnored
    var entryRolls: EntryRollModel?
    /// The character value entry each game dice belongs to (dice id to entry), learned from a roll
    /// that carried the entry's `ResultCategory`. A later roll of the same dice from anywhere else
    /// (the focused dice on the game screen, a toss on the table) is remembered for that entry too.
    @ObservationIgnored
    var rollEntryKeys: [UUID: EntryRollKey] = [:]

    func reset() {
        // A roll still waiting out its delay must not fire into the next game.
        pendingRollTasks.values.forEach { $0.cancel() }
        pendingRollTasks = [:]
        rollEntryKeys = [:]
        hiddenPlayers = []
        playerDice = []
        playerDiceSenders = [:]
        playerSupporterTiers = [:]
        masterDiceName = nil
    }
}

public extension DiceGameStorable {
    @discardableResult @MainActor
    func addGameDiceResult(
        data: NetworkCodableDataType,
        name: String,
        supporterTier: SupporterTier,
        isGameMaster: Bool
    ) -> (String?, ResultCategory?) {
        addGameDiceResult(data: data, name: name, supporterTier: supporterTier, isGameMaster: isGameMaster, senderId: nil)
    }
}

public protocol DiceGameStorable: Sendable {
    /// Keeps the roll as the dice its player last shared. `senderId` names the player's device:
    /// two players with the same display name then keep their own dice, and a table can tell
    /// them apart. Without it (a proxy's own rolls) the player is known by `name` alone.
    @MainActor func addGameDiceResult(
        data: NetworkCodableDataType,
        name: String,
        supporterTier: SupporterTier,
        isGameMaster: Bool,
        senderId: UUID?
    ) -> (String?, ResultCategory?)
    /// The device that shared the dice `diceId`, `nil` when it is not known.
    @MainActor func playerDiceSenderId(for diceId: UUID) -> UUID?
    func createGameData(for itemId: UUID, resultCategory: ResultCategory?) async throws -> NetworkCodableDataType
    func createVirtualGameData(
        numberOfSides: Int,
        name: String,
        resultCategory: ResultCategory
    ) async throws -> NetworkCodableDataType
    @MainActor func createGameDice(for diceId: UUID, gameDiceId: UUID?) -> UUID
    /// Removes a game dice made by `createGameDice` once nothing uses it any more.
    @MainActor func removeGameDice(_ gameDiceId: UUID)
    @MainActor func setFocusDice(on diceId: UUID?) async
    func updateGame(data: NetworkCodableDataType, hide: Bool, focus: Bool) async throws
    
    /// Rolls one die of a dice set the way the sheet does, and shares the result like a roll
    /// of the whole set. For a die tossed by hand on the 3D table; the sheet makes no sound for
    /// it. Returns the face the die shows, or `nil` if the set has no such die.
    @MainActor func rollDie(_ dieId: UUID, of diceId: UUID, networkActions: NetworkActions?) -> Int?
    /// Whether the dice overlay shows a result line for this dice set: one that sums up or
    /// compares.
    @MainActor func showsResult(for diceId: UUID) -> Bool
    /// The dice a player last shared, as the dice overlay lists them; `nil` if there are none
    /// or this device has hidden that player's dice.
    @MainActor func playerDiceId(named playerName: String) -> UUID?
    /// The visible dice of the player with `senderId` (by name only among dice of no known sender).
    @MainActor func playerDiceId(senderId: UUID?, named playerName: String) -> UUID?
    /// The dice of the player with `senderId`, hidden or not.
    @MainActor func playerDice(senderId: UUID?, named playerName: String) -> DiceModel?
    /// The dice every other player last shared, as the dice overlay lists them, hidden or not.
    @MainActor var sharedPlayerDice: [DiceModel] { get }
    @MainActor func validateForValue(diceId: UUID, compareValue: Int?)
    /// Keeps only the dice of the players that remain. A die is known by the device that shared it
    /// (`senderIds`); one whose sender is not known (a proxy's own roll) by the player's `names`.
    /// Display names alone cannot tell two players called "Alex" apart. See CODE_AUDIT_26 §5.17.
    @MainActor func resetPlayerDice(keepingSenders senderIds: Set<UUID>, names: [String])
}

struct GameController: Sendable {
    @MainActor init(itemController: ItemController, exportController: ExportController) {
        self.itemController = itemController
        self.exportController = exportController

        self.gameModel = ItemGameModel(itemDataModel: itemController.itemDataModel)
        self.diceGameModel = DiceGameModel()
    }

    let itemController: ItemController
    let exportController: ExportController

    let gameModel: ItemGameModel
    let diceGameModel: DiceGameModel
    
}

// gameItem(for:)/setGame(item:itemId:)/currentItem() come from
// ModuleGameControllable's default implementations — including
// currentItem(), which this bespoke copy previously omitted entirely.
// See CODE_AUDIT_Game §9.1.
extension GameController: ModuleGameControllable {}

extension GameController: GameControllable {
    var itemControllable: any ItemControllable { itemController as (any ItemControllable) }
    var exportControllable: any ExportControllable { exportController as ExportControllable }

    @MainActor func resetGameState() {
        diceGameModel.reset()
    }
}

extension GameController: DiceGameStorable {
    @discardableResult @MainActor
    func addGameDiceResult(
        data: NetworkCodableDataType,
        name: String,
        supporterTier: SupporterTier,
        isGameMaster: Bool,
        senderId: UUID?
    ) -> (String?, ResultCategory?) {
        guard let diceResult = DiceResultModel.decodeData(of: data.data) else { return (nil, nil) }
        let dice = diceResult.diceModel.makeModel(withId: UUID())
        dice.name = name
        dice.applyResult(text: diceResult.values)
        
        // A device keeps one set of dice: matched by its id when it is known, else by the name.
        func isSamePlayer(_ other: DiceModel) -> Bool {
            if let senderId {
                return diceGameModel.playerDiceSenders[other.id] == senderId
            }
            return other.name == name
        }
        var replacedId: UUID?
        if let index = diceGameModel.playerDice.firstIndex(where: { $0.id == dice.id || isSamePlayer($0) }) {
            replacedId = diceGameModel.playerDice[index].id
            diceGameModel.playerDice[index] = dice
        } else {
            diceGameModel.playerDice.insert(dice, at: 0)
        }
        // The replaced dice leave the game list by id: matching them by sender after clearing the
        // sender found nothing, so every roll added an item and never removed the old one.
        // See CODE_AUDIT_29 §5.11.
        if let replacedId {
            // Without a sender id the hidden mark is keyed by the dice id, which every roll
            // replaces: carry it over, or the next roll showed the hidden player again.
            // See CODE_AUDIT_31 §5.51.
            if diceGameModel.hiddenPlayers.remove(replacedId) != nil {
                diceGameModel.hiddenPlayers.insert(dice.id)
            }
            diceGameModel.playerSupporterTiers[replacedId] = nil
            diceGameModel.playerDiceSenders[replacedId] = nil
            gameModel.items.removeAll { $0 == replacedId }
            gameModel.itemData[replacedId] = nil
        }
        diceGameModel.playerSupporterTiers[dice.id] = supporterTier
        diceGameModel.playerDiceSenders[dice.id] = senderId
        if let index = gameModel.items.firstIndex(where: { id in
            id == dice.id || (gameModel.itemData[id] as? DiceModel).map(isSamePlayer) == true
        }) {
            gameModel.items.remove(at: index)
        }
        gameModel.items.insert(dice.id, at: 0)
        gameModel.itemData[dice.id] = dice
        if isGameMaster {
            diceGameModel.masterDiceName = name
        }
        return (diceResult.values, dice.resultCategory)
    }
    
    @MainActor
    func createDiceResult(for itemId: UUID, resultCategory: ResultCategory? = nil) async -> NetworkCodableDataType {
        if gameModel.itemData[itemId] == nil, let model = await itemControllable.item(for: itemId) {
            // A copy: the roll writes its result into the game item, and the library model must
            // not change with it. See CODE_AUDIT_30 §5.4.
            gameModel.itemData[model.id] = model.copy()
            gameModel.items.insert(model.id, at: 0)
        }
        let item = gameItem(for: itemId)
        // A roll that names no category keeps the one the dice already has.
        // See CODE_AUDIT_26 §5.34.
        if let resultCategory {
            item.resultCategory = resultCategory
        }
        // A roll shares the dice and the result, not the game master's notes on the dice.
        // See CODE_AUDIT_26 §6.8.
        let diceResult = result(itemId: itemId).reducedForSharing()
        return NetworkCodableDataType(id: itemId, type: .dice, version: 0, data: diceResult.encodeData())
    }
    
    /// Exports the dice with `resultCategory` for this share only. The category rides in a
    /// task-local read by the dice export controller, so the shared model is never touched and
    /// overlapping shares of one dice cannot restore each other's category. See CODE_AUDIT_26 §3.1.
    func createGameData(for itemId: UUID, resultCategory: ResultCategory?) async throws -> NetworkCodableDataType {
        try await DiceShareOverride.$current.withValue(DiceShareOverride(itemId: itemId, resultCategory: resultCategory)) {
            try await createGameData(for: itemId)
        }
    }

    func createVirtualGameData(
        numberOfSides: Int,
        name: String,
        resultCategory: ResultCategory
    ) async throws -> NetworkCodableDataType {
        let itemId = UUID()
        await createVirtualDiceModel(itemId: itemId, numberOfSides: numberOfSides, name: name, resultCategory: resultCategory)
        return try await createGameData(
            for: itemId,
            resultCategory: resultCategory
        )
    }

    @MainActor
    private func createVirtualDiceModel(itemId: UUID, numberOfSides: Int, name: String, resultCategory: ResultCategory) {
        let dice = DiceModel(
            id: itemId,
            name: name,
            category: .value,
            dice: [
                DieModel(
                    id: UUID(),
                    die: RawDie(.number(max(numberOfSides, 1)))
                )
            ],
            resultCategory: resultCategory
        )
        itemController.replaceForGame(
            model: dice,
            isInsert: true,
            policy: .memoryOnly
        )
    }
    
    @MainActor
    func removeGameDice(_ gameDiceId: UUID) {
        gameModel.items.removeAll { $0 == gameDiceId }
        gameModel.itemData[gameDiceId] = nil
    }

    @MainActor
    func createGameDice(for diceId: UUID, gameDiceId: UUID?) -> UUID {
        if let gameDiceId, gameModel.itemData[gameDiceId] != nil {
            return gameDiceId
        }
        let dice = itemController.itemOrEmpty(for: diceId).copy(withId: gameDiceId ?? UUID())
        dice.category = .value
        setGame(item: dice, itemId: dice.id)
        return dice.id
    }
    
    @MainActor func setFocusDice(on diceId: UUID?) async {
        if let diceId {
            await focus(on: diceId)
        } else {
            let gameDice = DiceModel.empty(UUID())
            gameDice.dice.append(DieModel.die20)
            setGame(item: gameDice, itemId: gameDice.id)
            await focus(on: gameDice.id)
        }
    }
    
    func updateGame(data: NetworkCodableDataType, hide: Bool, focus: Bool) async throws {
        try await updateGame(data: data, hide: hide, deep: false)
        if focus {
            await refocus(on: data.id)
        }
    }

    @MainActor
    private func refocus(on itemId: UUID) {
        if let index = gameModel.focusItemIds.firstIndex(where: { $0 == itemId }) {
            gameModel.focusItemIds.remove(at: index)
        }
        reset(for: itemId)
        gameModel.focusItemIds.insert(itemId, at: 0)
    }
    
    @MainActor
    func validateForValue(diceId: UUID, compareValue: Int?) {
        guard let compareValue, compareValue > 0 else { return }
        let validatedCompareValue = Double(compareValue)
        let model = gameItem(for: diceId)
        guard model.category == .value, model.compareValue != validatedCompareValue else { return }
        model.compareValue = validatedCompareValue
    }
    
    @MainActor
    func resetPlayerDice(keepingSenders senderIds: Set<UUID>, names: [String]) {
        let knownNames = Set(names)
        diceGameModel.playerDice = diceGameModel.playerDice.filter { dice in
            if let senderId = diceGameModel.playerDiceSenders[dice.id] {
                return senderIds.contains(senderId)
            }
            return knownNames.contains(dice.name)
        }
        let activeDiceIds = Set(diceGameModel.playerDice.map(\.id))
        diceGameModel.playerSupporterTiers = diceGameModel.playerSupporterTiers.filter {
            activeDiceIds.contains($0.key)
        }
        diceGameModel.playerDiceSenders = diceGameModel.playerDiceSenders.filter {
            activeDiceIds.contains($0.key)
        }
    }
}

