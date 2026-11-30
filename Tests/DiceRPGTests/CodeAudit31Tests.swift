// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import Testing

@testable import DiceRPG

@MainActor
@Suite("Code audit 31: DiceRPG bugs")
struct CodeAudit31DiceBugTests {
    private func cocGame() async -> (DiceRootModel, DiceModel) {
        let root = DiceRootModel.testRoot()
        await root.itemController.resetData()
        await root.gameController.reset()
        let dice = DiceModel.diceCoC.copy()
        root.itemController.replace(model: dice, isInsert: true)
        root.gameController.setGame(item: root.gameController.gameItem(for: dice.id), itemId: dice.id)
        return (root, root.gameController.gameItem(for: dice.id))
    }

    private func roll(_ dice: DiceModel, tens: Int, ones: Int) {
        dice.dice = dice.dice.enumerated().map { index, die in
            var rolled = die
            rolled.result = [index == 0 ? tens : ones]
            return rolled
        }
    }

    /// §5.31: a percent set's coup and fumble compare the percentage, not the raw d10 faces.
    @Test("Call of Cthulhu: 14 is no coup, 01 is a coup and 100 a fumble")
    func percentCoupAndFumbleUseThePercentage() async {
        let (root, dice) = await cocGame()
        let sut = root.gameController

        roll(dice, tens: 1, ones: 4)
        #expect(!sut.coup(for: dice.id), "14")
        roll(dice, tens: 10, ones: 1)
        #expect(sut.coup(for: dice.id), "01")
        roll(dice, tens: 10, ones: 10)
        #expect(sut.fumble(for: dice.id), "00 is 100")
        #expect(dice.specialValueRange(isDiceValueMatch: false).contains(100))
    }
    /// §5.32: the editor's ranges hold a percent set's compare value and a modifier above 10.
    @Test("A percent set's compare range holds 65 and the modifier range holds +11")
    func editorRangesFitTheSet() {
        let coc = DiceModel.diceCoC.copy()

        #expect(coc.compareRange.contains(65))
        #expect(DiceModel.modifierRange.contains(11))
    }
}

/// CODE_AUDIT_31 §5.51: dice Lows.
@MainActor
@Suite("Code audit 31: dice Lows")
struct CodeAudit31DiceLowTests {
    @Test("A hidden player without a sender id stays hidden after the next roll")
    func hiddenPlayerStaysHidden() async throws {
        let root = DiceRootModel.testRoot()
        await root.itemController.resetData()
        await root.gameController.reset()
        let sut = root.gameController
        let dice = DiceModel(id: UUID(), name: "Attack", description: "", tags: [], category: .table, displayState: 3,
                             dice: [DieModel(id: UUID(), die: .twenty, rotation: 0, result: [7], displayState: 3)])
        root.itemController.replace(model: dice, isInsert: true)
        let data = await sut.createDiceResult(for: dice.id, resultCategory: nil)

        _ = sut.addGameDiceResult(data: data, name: "Alex", supporterTier: .none, isGameMaster: false, senderId: nil)
        let firstId = try #require(sut.diceGameModel.playerDice.first?.id)
        sut.toggleHidden(playerId: firstId)
        _ = sut.addGameDiceResult(data: data, name: "Alex", supporterTier: .none, isGameMaster: false, senderId: nil)

        let secondId = try #require(sut.diceGameModel.playerDice.first?.id)
        #expect(secondId != firstId)
        #expect(sut.isPlayerHidden(playerId: secondId))
    }

    @Test("Add dice every is bounded to what the store keeps")
    func addDiceEveryFitsTheStore() {
        #expect(DiceModel.boundedDiceEvery(1_000_000) == Int(Int16.max))
        #expect(DiceModel.boundedDiceEvery(-3) == 0)
    }
}
#endif
