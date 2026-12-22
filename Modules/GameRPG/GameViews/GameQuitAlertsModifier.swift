// @copyright André Trettin

import AdventureRPG
import CoreRPG
import SwiftUI

/// The quit alert of a game screen. A game the device hosts (the game master's, a Solo Game's) offers to save the game of its
/// Adventure first; a player has nothing to save.
struct GameQuitAlertsModifier: ViewModifier {
    let root: GameRoot
    /// The Adventure of the hosted game; `nil` for a player.
    let saveAdventureId: UUID?
    @Bindable var gameScreenModel: GameScreenModel
    let endGame: () -> Void

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    func body(content: Content) -> some View {
        if let saveAdventureId {
            content
                .sheet(isPresented: $gameScreenModel.showExport) {
                    if gameScreenModel.showExport {
                        ExportProgressPanelView(
                            exportController: root.adventureRoot.exportControllable,
                            isSaveGame: true,
                            saveGameName: root.adventureRoot.networkTitle(for: saveAdventureId)
                        ) {
                            root.saveGame()
                        } finishedAction: {
                            gameScreenModel.showExport = false
                        } onResult: { result in
                            // "Save and Quit" quits once the game is saved. A cancelled or failed save
                            // keeps the game running, so a wrong destination does not cost the game.
                            // See CODE_AUDIT_26 §5.21.
                            if result.endsSaveAndQuit {
                                endGame()
                            }
                        }
                    }
                }
                .alert(Text("Save Game?", bundle: .module), isPresented: $gameScreenModel.showQuitGameAlert) {
                    Button {
                        withAnimation(accessibilityReduceMotion ? nil : .default) {
                            gameScreenModel.showExport = true
                        }
                    } label: {
                        Text("Save and Quit", bundle: .module)
                    }
                    Button {
                        endGame()
                    } label: {
                        Text("Quit", bundle: .module)
                    }
                    Button(role: .cancel) {
                    } label: {
                        Text("Cancel", bundle: .module)
                    }
                } message: {
                    Text("Do you really want to quit the game?", bundle: .module)
                }
        } else {
            content
                .alert(Text("Quit Game?", bundle: .module), isPresented: $gameScreenModel.showQuitGameAlert) {
                    Button {
                        endGame()
                    } label: {
                        Text("Quit", bundle: .module)
                    }
                    Button(role: .cancel) {
                    } label: {
                        Text("Cancel", bundle: .module)
                    }
                } message: {
                    Text("Do you really want to quit the game?", bundle: .module)
                }
        }
    }
}
