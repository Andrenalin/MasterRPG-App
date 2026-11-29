// @copyright André Trettin

import CharacterRPG
import CoreRPG
import SwiftUI

struct OnlyPlayerGameView: View {
    let root: GameRoot

    @Environment(GameScreenModel.self) private var gameScreenModel

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        if root.gameModel.gameType != .observer {
            NavigationStack {
                root.characterRoot.viewController.gameView(
                    root: root.characterRoot,
                    select: root.gameModel.selectedCharacter
                )
            }
            // The shared side panel instead of a copy of it. See CODE_AUDIT_30 §9.2.
            .gameSidePanel(
                isShown: gameScreenModel.showMainTab != .none,
                width: gameScreenModel.sideBarWidth,
                animationValue: gameScreenModel.showMainTab,
                onWidthChange: gameScreenModel.updateInlineMainOverlayWidth
            )
        }
    }
}

#Preview {
    OnlyPlayerGameView(root: .previewFixture(game: .player))
        .environment(GameScreenModel())
}
