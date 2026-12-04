// @copyright André Trettin

import AdventureRPG
import CoreRPG
import Foundation
import SwiftUI

struct TabGameView: View {
    let root: GameRoot
    let adventureId: UUID

    @Environment(GameScreenModel.self) private var gameScreenModel
    @Environment(\.gameSidePanelSlot) private var slot

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        NavigationStack {
            root.adventureRoot.viewController.gameView(
                root: root.adventureRoot,
                focusedIds: [adventureId]
            )
            .gameSidePanelContent()
        }
        // Inset from the panel's edge by the handle strip, the view's top corners follow the outer
        // corner of the sidebar: the leading one, and the trailing one where another column follows.
        .clipShape(.rect(
            topLeadingRadius: GameSidebarCardSurface.cornerRadius,
            topTrailingRadius: slot == .leading || slot.isBottomPlacement ? GameSidebarCardSurface.cornerRadius : 0
        ))
        .gameSidePanelIgnoringTrailingSafeArea()
        .gameSidePanel(
            panel: .game,
            isShown: gameScreenModel.showMainTab != .none,
            animationValue: gameScreenModel.showMainTab,
            onWidthChange: gameScreenModel.updateInlineMainOverlayWidth
        )
    }
}

#Preview {
    TabGameView(root: .previewFixture(), adventureId: GamePreviewData.adventureId)
        .environment(GameScreenModel())
}
