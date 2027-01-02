// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import Testing

@testable import GameRPG

@Suite("Game table auto open", .tags(.table3D))
struct GameTableAutoOpenPolicyTests {
    private func shouldOpen(
        running: Bool = true,
        stopping: Bool = false,
        state: GameState = .started,
        table: ScenesManager.SceneState = .closed,
        alreadyOpened: Bool = false
    ) -> Bool {
        GameTableAutoOpenPolicy.shouldOpen(
            isGameRunning: running, isStopping: stopping, gameState: state,
            tableSceneState: table, alreadyOpened: alreadyOpened
        )
    }

    @Test("A started game with a closed table opens it")
    func opensClosedTable() {
        #expect(shouldOpen())
        #expect(shouldOpen(table: .closing))
    }

    @Test("Nothing opens while the game is not running or being quit")
    func needsRunningGame() {
        #expect(!shouldOpen(running: false))
        #expect(!shouldOpen(stopping: true))
        #expect(!shouldOpen(state: .stopped))
    }

    @Test("An open or opening table is left alone")
    func leavesOpenTable() {
        #expect(!shouldOpen(table: .opened))
        #expect(!shouldOpen(table: .opening))
    }

    @Test("A table the screen already opened and the user closed stays closed")
    func oneShot() {
        #expect(!shouldOpen(alreadyOpened: true))
    }

    @Test("A Solo Game opens its story and the host's Character next to the table, never the Adventure")
    func soloOpensStory() {
        let characterId = UUID()
        let window = GameTableCompanionWindow.of(isMaster: true, isSolo: true, adventureId: UUID(), characterId: characterId)
        #expect(window == .story(characterId: characterId))
        #expect(GameTableCompanionWindow.of(isMaster: true, isSolo: true, adventureId: UUID(), characterId: nil)
            == .story(characterId: nil))
    }

    @Test("The game master gets the Adventure, a player the Character")
    func companionByRole() {
        let adventureId = UUID()
        let characterId = UUID()
        #expect(GameTableCompanionWindow.of(isMaster: true, isSolo: false, adventureId: adventureId, characterId: characterId)
            == .adventure(adventureId))
        #expect(GameTableCompanionWindow.of(isMaster: false, isSolo: false, adventureId: adventureId, characterId: characterId)
            == .character(characterId))
        #expect(GameTableCompanionWindow.of(isMaster: false, isSolo: false, adventureId: nil, characterId: nil) == nil)
    }
}
#endif
