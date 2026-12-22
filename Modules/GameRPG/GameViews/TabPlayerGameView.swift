// @copyright André Trettin

import CharacterRPG
import CoreRPG
import SwiftUI

struct TabPlayerGameView: View {
    let root: GameRoot
    /// A Solo Game: the slot also shows the Story View.
    var isSolo = false

    @Environment(GameScreenModel.self) private var gameScreenModel

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        if root.gameModel.gameType != .observer {
            NavigationStack {
                PlayerPrimarySidebarContent(root: root, isSolo: isSolo)
                    .gameSidePanelContent()
            }
            .gameSidePanelIgnoringTrailingSafeArea()
            .gameSidePanel(
                panel: .game,
                isShown: gameScreenModel.showMainTab != .none,
                animationValue: gameScreenModel.showMainTab,
                onWidthChange: gameScreenModel.updateInlineMainOverlayWidth
            )
        }
    }
}

#Preview {
    TabPlayerGameView(root: .previewFixture(game: .player))
        .environment(GameScreenModel())
}
