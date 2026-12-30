// @copyright André Trettin

import CharacterRPG
import CoreRPG
import SwiftUI

/// What the first sidebar slot of the player screen shows: the Character, and in a Solo Game the Story as well, whichever the
/// sidebar switched to (`GameScreenModel.showMainTab`: `.value` or `.game`).
struct PlayerPrimarySidebarContent: View {
    let root: GameRoot
    let isSolo: Bool
    /// Whether the Character View shows without a selected Character (it then shows its own empty state).
    var showsWithoutCharacter = false

    @Environment(GameScreenModel.self) private var gameScreenModel

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        // By the module of the panel, which stays while it slides out: the shown tab changes before that.
        if isSolo, gameScreenModel.soloPrimaryModule == .game, let coMaster = root.gameModel.coMaster {
            CoMasterStoryView(root: root, model: coMaster)
        } else if let characterId = root.gameModel.selectedCharacter {
            root.characterRoot.viewController.gameView(root: root.characterRoot, select: characterId)
        } else if showsWithoutCharacter {
            root.characterRoot.viewController.gameView(root: root.characterRoot, select: nil)
        }
    }
}
