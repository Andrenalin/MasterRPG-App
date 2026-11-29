// @copyright André Trettin

import AdventureRPG
import CoreRPG
import Foundation
import SwiftUI

struct OnlyGameView: View {
    let root: GameRoot
    let adventureId: UUID

    @Environment(GameScreenModel.self) private var gameScreenModel

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        NavigationStack {
            root.adventureRoot.viewController.gameView(
                root: root.adventureRoot,
                focusedIds: [adventureId]
            )
        }
        // The shared side panel instead of a copy of it, which had drifted (it lacked the
        // quick dice reservation the player's copy had). See CODE_AUDIT_30 §9.2.
        .gameSidePanel(
            isShown: gameScreenModel.showMainTab != .none,
            width: gameScreenModel.sideBarWidth,
            animationValue: gameScreenModel.showMainTab,
            onWidthChange: gameScreenModel.updateInlineMainOverlayWidth
        )
    }
}

#Preview {
    OnlyGameView(root: .previewFixture(), adventureId: GamePreviewData.adventureId)
        .environment(GameScreenModel())
}
