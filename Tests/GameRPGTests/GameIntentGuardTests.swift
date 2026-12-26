// @copyright André Trettin

#if canImport(Testing)
#if !os(tvOS)
import AppIntents
import CoreRPG
import Foundation
import Network
import Testing

@testable import CharacterRPG
@testable import GameRPG
@testable import MapRPG

/// CODE_AUDIT_TestGaps §5.9: what the game intents (Siri, Shortcuts, Control Center) answer when
/// the situation does not allow the action: no battle, no game, or a player's device. These run
/// outside the game screens, so a wrong answer is visible only in Siri.
@Suite("Game intent guards", .serialized)
@MainActor
struct GameIntentGuardTests {
    private func makeRoot(master: Bool, started: Bool = true) async throws -> GameRoot {
        let root = try await MockRoot.createGameRoot()
        let id = UUID()
        root.gameModel.gameConfig = GameConfigModel(
            id: master ? id : UUID(),
            state: started ? .started : .stopped,
            master: MasterGameModel(id: id, type: .master, name: "Master")
        )
        return root
    }

    /// The localization key of a dialog. Its reflection also holds object addresses, which differ
    /// between two equal dialogs.
    private func text(_ dialog: IntentDialog) -> String {
        let reflection = String(reflecting: dialog)
        return reflection.firstMatch(of: /key: "([^"]+)"/)?.1.description ?? reflection
    }

    /// The dialog inside an intent result. `ProvidesDialog` has no public accessor, so it is read
    /// from the result's reflection.
    private func dialog(of result: some ProvidesDialog) -> String {
        for child in Mirror(reflecting: result).children where child.label == "dialog" {
            if let dialog = child.value as? IntentDialog { return text(dialog) }
        }
        return "no dialog in: \(String(reflecting: result))"
    }

    @Test("Next turn without a battle says so, as master and as player", arguments: [true, false])
    func nextTurnWithoutBattle(master: Bool) async throws {
        let root = try await makeRoot(master: master)
        let intent = NextTurnIntent()
        intent.root = root

        let result = try await intent.perform()

        #expect(dialog(of: result) == text(GameIntentDialog.noBattle))
    }

    @Test("Next round without a battle says so", arguments: [true, false])
    func nextRoundWithoutBattle(master: Bool) async throws {
        let root = try await makeRoot(master: master)
        let intent = NextRoundIntent()
        intent.root = root

        let result = try await intent.perform()

        #expect(dialog(of: result) == text(GameIntentDialog.noBattle))
    }

    @Test("End battle without a battle says so before it asks for a confirmation", arguments: [true, false])
    func endBattleWithoutBattle(master: Bool) async throws {
        let root = try await makeRoot(master: master)
        let intent = EndBattleIntent()
        intent.root = root

        let result = try await intent.perform()

        #expect(dialog(of: result) == text(GameIntentDialog.noBattle))
    }

    /// A running battle of two creatures on a shown map, started as the game master.
    private func makeBattle() async throws -> GameRoot {
        let root = try await makeRoot(master: true)
        root.networkStore = GameNetworkController(
            name: "Master", proxy: false,
            masterBuilder: { _, _ in MasterNetworkControllableMock() }, playerBuilder: { _, _ in PlayerStoreAbstractionMock() }
        )
        root.gameModel.masterController = MasterController(root: root, asProxy: false)
        let pins = ["Goblin", "Rat"].map {
            MapPinModel(id: UUID(), name: $0, characterId: UUID(), location: CGPoint(x: 50, y: 50), isShown: true)
        }
        let map = MapModel(id: UUID(), name: "Cellar", mapPins: pins)
        root.mapRoot.gameController.setGame(item: map, itemId: map.id)
        try #require(await root.mapRoot.gameControllable.setCurrent(itemId: map.id))
        try #require(root.battleRoundController.start())
        return root
    }

    /// The same device as a player: the battle is the master's.
    private func becomePlayer(_ root: GameRoot) {
        root.gameModel.gameConfig = GameConfigModel(id: UUID(), state: .started, master: MasterGameModel(id: UUID(), type: .master, name: "Master"))
    }

    @Test("A player's device cannot take a turn, start a round or end the battle")
    func playerCannotDriveTheBattle() async throws {
        let root = try await makeBattle()
        let model = root.battleRoundController.model
        becomePlayer(root)
        let turn = model.activeAttackerId
        let round = model.roundCounter

        let nextTurn = NextTurnIntent()
        nextTurn.root = root
        #expect(dialog(of: try await nextTurn.perform()) == text(GameIntentDialog.masterOnly))
        let nextRound = NextRoundIntent()
        nextRound.root = root
        #expect(dialog(of: try await nextRound.perform()) == text(GameIntentDialog.masterOnly))
        // Refused before the confirmation: asking for one throws outside the system.
        let end = EndBattleIntent()
        end.root = root
        #expect(dialog(of: try await end.perform()) == text(GameIntentDialog.masterOnly))
        #expect(!root.nextTurn(), "nor from Control Center")

        #expect(model.isRunning)
        #expect(model.activeAttackerId == turn)
        #expect(model.roundCounter == round)
    }

    @Test("The game master's intents move the battle on")
    func masterDrivesTheBattle() async throws {
        let root = try await makeBattle()
        let model = root.battleRoundController.model
        let turn = model.activeAttackerId
        let round = model.roundCounter

        let nextTurn = NextTurnIntent()
        nextTurn.root = root
        let taken = dialog(of: try await nextTurn.perform())
        #expect(taken != text(GameIntentDialog.masterOnly) && taken != text(GameIntentDialog.nobodyCanAct))
        #expect(model.activeAttackerId != turn)

        let nextRound = NextRoundIntent()
        nextRound.root = root
        _ = try await nextRound.perform()
        #expect(model.roundCounter == round + 1)
    }

    @Test("A join that fails sets the app's game flags back", arguments: [PlayerJoinFailure.unreachable, .timedOut, .badCode])
    func failedJoinRollsBack(failure: PlayerJoinFailure) async throws {
        DatabaseReadiness.markReady()
        let root = try await makeRoot(master: false, started: false)
        let player = PlayerStoreAbstractionMock()
        player.toggleConnectionResult = false
        player.networkModel.joinFailure = failure
        root.networkStore = GameNetworkController(
            name: "Player", proxy: false,
            masterBuilder: { _, _ in MasterNetworkControllableMock() }, playerBuilder: { _, _ in player }
        )
        root.gameModel.selectedCharacter = await root.characterRoot.itemController.addNew(type: .item)
        var flags: [Bool] = []
        let previous = IntentGameContext.setGameState
        IntentGameContext.setGameState = { isRunning, _ in flags.append(isRunning) }
        defer {
            IntentGameContext.setGameState = previous
            player.browserManager.stop()
        }
        // The browser already runs, so the intent reads the game it lists instead of searching anew.
        player.browserManager.screenAppeared()
        let intent = JoinGameIntent()
        intent.root = root
        intent.code = "1234"
        player.browserManager.updateGames(from: [BrowserManager.DiscoveredService(name: "Master \(UUID().uuidString.prefix(8))", txtRecord: NWTXTRecord())])

        if failure == .badCode {
            await #expect(throws: (any Error).self) { _ = try await intent.perform() }
        } else {
            let answer = dialog(of: try await intent.perform())
            #expect(answer != text(GameIntentDialog.masterOnly))
        }

        #expect(player.calledToggleConnection == 1, "the join was tried")
        #expect(root.gameModel.gameConfig.state == .stopped)
        #expect(flags == [false, false], "the flags follow the failed start back")
    }

    @Test("Stop game with no running game says so and changes no flags")
    func stopGameWithoutGame() async throws {
        let root = try await makeRoot(master: true, started: false)
        let intent = StopGameIntent()
        intent.root = root
        var flagChanges = 0
        let previous = IntentGameContext.setGameState
        IntentGameContext.setGameState = { _, _ in flagChanges += 1 }
        defer { IntentGameContext.setGameState = previous }

        let result = try await intent.perform()

        #expect(dialog(of: result) != text(GameIntentDialog.masterOnly))
        #expect(flagChanges == 0)
    }

    @Test("A player cannot stop the game of the master")
    func playerCannotStopTheGame() async throws {
        let root = try await makeRoot(master: false)
        let intent = StopGameIntent()
        intent.root = root
        var flagChanges = 0
        let previous = IntentGameContext.setGameState
        IntentGameContext.setGameState = { _, _ in flagChanges += 1 }
        defer { IntentGameContext.setGameState = previous }

        let result = try await intent.perform()

        #expect(dialog(of: result) == text(GameIntentDialog.masterOnly))
        #expect(flagChanges == 0)
        #expect(root.gameModel.gameConfig.state == .started, "the player's game is still running")
    }

    @Test("The Control Center's next turn does nothing without a battle")
    func controlCenterNextTurnWithoutBattle() async throws {
        let root = try await makeRoot(master: true)

        #expect(!root.nextTurn())
    }

    @Test("The dialogs of the three situations are different texts")
    func dialogsDiffer() {
        let texts = [GameIntentDialog.noBattle, GameIntentDialog.masterOnly, GameIntentDialog.nobodyCanAct].map(text)

        #expect(Set(texts).count == 3)
    }
}
#endif
#endif
