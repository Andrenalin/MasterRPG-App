// @copyright André Trettin

import CoreRPG
import DiceRPG
import SwiftUI
import MapRPG
import SpaceRPG

struct PlayerGameScreen: View {
    let root: GameRoot
    let playerController: PlayerController
    /// A Solo Game: this device hosts the game and its host plays here, with the map the story allows, the Story View next to
    /// the Character View, and the host's quit alert (save the game first).
    var isSolo = false

    @Environment(AppGameStateModel.self) private var appGameStateModel
    @Environment(AppSettingsModel.self) private var appSettingsModel
    @Environment(ScenesManager.self) private var scenesManager
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    @State private var gameScreenModel = GameScreenModel()
    @State private var diceShowOptionModel = DiceDisplayModel()

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()

        GameScreenLayer {
            GameRootViewer(
                root: root,
                playerController: playerController,
                emptyTitle: "Game is running",
                // The host of a Solo Game taps the map the way the story allows: the map the game master's
                // viewer builds for it, shown in the players' view.
                contentType: isSolo ? .master : .player,
                gameScreenModel: gameScreenModel
            )
        } chrome: {
            PlayerOverlayMenu(root: root, playerController: playerController, isSolo: isSolo)
                .environment(diceShowOptionModel)
                .environment(gameScreenModel)
                .environment(gameScreenModel.searchBarVisibleModel)
        }
        .overlay {
            BattleRoundGameChrome(root: root)
                .environment(gameScreenModel)
        }
        .focusSectionAll()
        .modifier(GameQuitAlertsModifier(
            root: root,
            saveAdventureId: isSolo ? root.gameModel.gameConfig.master.adventureId : nil,
            gameScreenModel: gameScreenModel,
            endGame: endGame
        ))
        .modifier(CoMasterStoryEffectsModifier(root: root, model: isSolo ? root.gameModel.coMaster : nil, gameScreenModel: gameScreenModel))
        .task {
            await prepareWindows()
        }
        .onChange(of: root.gameModel.selectedCharacter, initial: true) { _, characterId in
            root.quickDiceSlots.load(characterId: characterId)
        }
        .onChange(of: root.offersQuickDice(isMaster: false), initial: true) { _, isOffered in
            root.quickDiceSlots.isOfferedNow = isOffered
        }
        .onDisappear {
            root.quickDiceSlots.load(characterId: nil)
            root.quickDiceSlots.isOfferedNow = false
            root.mapRoot.rootModel.clearGameEditorSession()
            // Covers dismissal via system window chrome (visionOS's own close affordance, or
            // any other path that tears down this view without going through the in-app Quit
            // alert): the game/network session must not stay dangling with no way to end it.
            // No-ops harmlessly if a stop is already in flight or the game already stopped —
            // `stopGame()` coalesces concurrent callers (see GameRoot.stopGameTask).
            guard root.gameModel.gameConfig.state != .stopped else { return }
            endGame()
        }
        .persistGameDiceVisibility(
            gameScreenModel: gameScreenModel,
            diceDisplayModel: diceShowOptionModel
        )
    }
}

private extension PlayerGameScreen {
    func prepareWindows() async {
        do {
            try await Task.sleep(for: GameWindowToggle.windowPrepDelay)
        } catch {
            return
        }
        // The game may have been quit during the delay: its windows must not open then.
        guard appGameStateModel.isGameRunning, !root.isStopping, root.gameModel.gameConfig.state != .stopped else { return }

        // A Solo Game opens on its first step: the Story View.
        if isSolo {
            withAnimation(accessibilityReduceMotion ? nil : .default) { gameScreenModel.showStoryView() }
            return
        }

#if os(macOS)
        if gameScreenModel.restoreMainTab(
            savedMode: appSettingsModel.playerMainTabDisplayMode,
            tab: .value,
            animation: accessibilityReduceMotion ? nil : .default
        ), let characterId = root.gameModel.selectedCharacter {
            scenesManager.openWindow(SceneId.viewerId(for: .value), selection: WindowItemSelection(itemId: characterId))
        }
#else
        let isShown = appSettingsModel.autoShowPlayerMainTab
        gameScreenModel.showMainTabIOS = isShown

        if isShown {
#if os(iOS)
            if root.gameModel.gameType == .observer {
                gameScreenModel.iOSSidebarShowsPrimaryView = false
                withAnimation(accessibilityReduceMotion ? nil : .default) { gameScreenModel.showSettingTab = .setting }
            } else {
                withAnimation(accessibilityReduceMotion ? nil : .default) { gameScreenModel.showMainTab = .value }
            }
#else
            withAnimation(accessibilityReduceMotion ? nil : .default) { gameScreenModel.showMainTab = .value }
#endif
        } else {
            withAnimation(accessibilityReduceMotion ? nil : .default) { gameScreenModel.showMainTab = .none }
        }
#endif
    }

    func endGame() {
        appGameStateModel.isGameRunning = false
        Task {
            await root.stopGame()
        }
    }

}

#Preview(traits: .mockData) {
    let root = GameRoot.previewFixture(game: .player)
    PlayerGameScreen(
        root: root,
        playerController: PlayerController(root: root, asGameMaster: false)
    )
    .setAppSizeMode()
}
