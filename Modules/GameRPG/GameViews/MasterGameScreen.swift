// @copyright André Trettin

import CoreRPG
import DiceRPG
import SwiftUI
import MapRPG
import CharacterRPG
import AdventureRPG
import AudioRPG

struct MasterGameScreen: View {
    let root: GameRoot
    let playerController: PlayerController
    let adventureId: UUID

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
                emptyTitle: "Select Map, Photo, Table, Weather or 3D Object",
                contentType: .master,
                gameScreenModel: gameScreenModel
            )
        } chrome: {
            MasterOverlayMenu(
                root: root,
                adventureId: adventureId,
                playerController: playerController
            )
            .environment(diceShowOptionModel)
            .environment(gameScreenModel)
            .environment(gameScreenModel.searchBarVisibleModel)
        }
        .overlay {
            BattleRoundGameChrome(root: root)
                .environment(gameScreenModel)
        }
        .focusSectionAll()
        .modifier(GameQuitAlertsModifier(root: root, saveAdventureId: adventureId, gameScreenModel: gameScreenModel, endGame: endGame))
        .task {
            await prepareWindows()
        }
        .onDisappear {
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

private extension MasterGameScreen {
    func prepareWindows() async {
        do {
            try await Task.sleep(for: GameWindowToggle.windowPrepDelay)
        } catch {
            return
        }
        // The game may have been quit during the delay: its windows must not open then.
        guard appGameStateModel.isGameRunning, !root.isStopping, root.gameModel.gameConfig.state != .stopped else { return }

#if os(macOS)
        if gameScreenModel.restoreMainTab(
            savedMode: appSettingsModel.masterMainTabDisplayMode,
            tab: .game,
            animation: accessibilityReduceMotion ? nil : .default
        ) {
            scenesManager.openWindow(
                SceneId.viewerId(for: .adventure),
                selection: WindowItemSelection(itemId: adventureId)
            )
        }
#else
        let isShown = appSettingsModel.autoShowMasterMainTab
        gameScreenModel.showMainTabIOS = isShown

        if isShown {
            withAnimation(accessibilityReduceMotion ? nil : .default) { gameScreenModel.showMainTab = .game }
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

#Preview("iPad", traits: .mockData) {
    let root = GameRoot.previewFixture()
    MasterGameScreen(
        root: root,
        playerController: PlayerController(root: root, asGameMaster: true),
        adventureId: GamePreviewData.adventureId
    )
    .setAppSizeMode()
    .environment(AppFocusModel())
}
