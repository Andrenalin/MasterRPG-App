// @copyright André Trettin

#if os(visionOS)
import CoreRPG
import SwiftUI

/// The front ornament's window-controls row entry: toggles the floating adventure (master) or
/// character sheet (player) window. The master needs an `adventureId` before it can show; a
/// player needs an active (non-observer) game. A separate `View` struct rather than a computed property on `GameTableView`
/// so it gets its own invalidation boundary.
@MainActor
struct WindowOpenButton: View {
    let root: GameRoot

    var body: some View {
        // The host of a Solo Game plays: its own window is its Character's, not the Adventure's.
        if root.gameModel.gameConfig.isMaster, root.gameModel.coMaster == nil {
            if let adventureId = root.gameModel.gameConfig.master.adventureId {
                GameWindowMenuButtonView(isMaster: true, itemId: adventureId)
            }
        } else if root.gameModel.gameType != .observer {
            GameWindowMenuButtonView(isMaster: false, itemId: root.gameModel.selectedCharacter)
        }
    }
}
#endif
