// @copyright André Trettin

import CoreRPG
import SwiftUI

struct OverlayPlayerTabBar: View {
    let root: GameRoot
    /// A Solo Game: the Story View next to the Character View, and the Battle Round.
    var isSolo = false

    @Environment(GameScreenModel.self) private var gameScreenModel

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        ZStack(alignment: .trailing) {
#if os(macOS) || os(visionOS)
            OnlyPlayerGameView(root: root, isSolo: isSolo)
#elseif os(tvOS)
            if root.gameModel.gameType != .observer {
                TabPlayerGameView(root: root)
                TabSecondGameView(root: root, isPlayer: true)
            }
#else
            GameSidebarSlotsLayout(layout: .single, placement: gameScreenModel.sidebarPlacement) {
                TabPlayerGameView(root: root, isSolo: isSolo)
            } secondary: {
                TabSecondGameView(root: root, isPlayer: true)
#if os(iOS)
                if isSolo {
                    // The host enters the damage of the battle: the master's Battle Round panel.
                    BattleRoundSideOverlay(root: root)
                }
#endif
            }
#if os(iOS)
            .gameSidebarLayoutSync(isMaster: false)
#endif
#endif
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .gameSidebarSizesPersistence()
#if !os(macOS)
        .ignoresSafeArea()
#endif
    }
}

#Preview {
    OverlayPlayerTabBar(root: GameRoot.preview)
        .environment(GameScreenModel())
        .environment(AppSettingsModel())
        .environment(AppWindowSizeModel())
}
