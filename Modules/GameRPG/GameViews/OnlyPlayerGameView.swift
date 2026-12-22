// @copyright André Trettin

import CharacterRPG
import CoreRPG
import SwiftUI

struct OnlyPlayerGameView: View {
    let root: GameRoot
    /// A Solo Game: the slot also shows the Story View.
    var isSolo = false

    @Environment(GameScreenModel.self) private var gameScreenModel

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        if root.gameModel.gameType != .observer {
            NavigationStack {
                PlayerPrimarySidebarContent(root: root, isSolo: isSolo, showsWithoutCharacter: true)
            }
            // The shared side panel instead of a copy of it. See CODE_AUDIT_30 §9.2.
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
    OnlyPlayerGameView(root: .previewFixture(game: .player))
        .environment(GameScreenModel())
}
