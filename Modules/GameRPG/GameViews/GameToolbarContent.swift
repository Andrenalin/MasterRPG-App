// @copyright André Trettin

#if os(macOS)
import AudioRPG
import CoreRPG
import MapRPG
import SwiftUI

enum GameToolbarRole: Equatable {
    case master
    case player
    /// The host of a Solo Game: plays on the player screen, with the host's join code and hosting status.
    case solo

    /// Hosts the game: the master and the Solo Game's host.
    var isHost: Bool { self != .player }
}

struct GameToolbarContent: ToolbarContent {
    let root: GameRoot
    let role: GameToolbarRole
    let playerController: PlayerController?

    var body: some ToolbarContent {
        if role.isHost || root.gameModel.gameType != .observer {
            ToolbarSpacer(.fixed, placement: .navigation)

            ToolbarItem(placement: .navigation) {
                GameDiceToggleButton()
            }

            ToolbarSpacer(.fixed, placement: .navigation)
        }

        if role.isHost {
            ToolbarItem(placement: .navigation) {
                GameElapsedTimerText(startDate: root.gameModel.startGameTime)
            }
        }
        
        ToolbarItem(placement: .navigation) {
            GameQuitToolbarButton()
        }


        ToolbarItemGroup(placement: .principal) {
            root.audioRoot.viewController.toolbarVolumeButton(root: root.audioRoot, showsPlayer: role == .master)

            if role.isHost,
               root.mapRoot.mapGameControllable.battleRoundModel.isRunning {
                BattleRoundCounterView(
                    model: root.mapRoot.mapGameControllable.battleRoundModel
                )
                .allowsHitTesting(false)
            }

            if role == .solo {
                SoloBattleRoundToolbarButton()
            }

            if root.offersTablePlayers(isMaster: role.isHost) {
                TablePlayersButton(root: root)
            }

            if role == .player {
                PlayerBattleRoundToolbarStatus(
                    model: root.mapRoot.mapGameControllable.battleRoundModel
                )
            }

            GameJoinCodeRevealButton(
                root: root,
                isMaster: role.isHost,
                connectionStatus: root.hostingStatus(isMaster: role.isHost) ?? playerController.map {
                    GameConnectionStatusPresentation(
                        lostMaster: $0.gameModel.lostMaster,
                        sharePlayState: root.networkStore.sharePlayStore.connectionState,
                        isReconnecting: root.isLocalNetworkReconnecting
                    )
                }
            )

            BatteryView()
                .padding(.trailing, 8)
        }

        if role.isHost || root.gameModel.gameType != .observer {
            ToolbarItem(placement: .automatic) {
                GameSidebarToolbarMenu(role: role)
            }
        }
    }
}

/// Opens and closes the Battle Round window, where the host of a Solo Game enters the damage (the master finds this button in
/// the map's game toolbar, which a player does not get).
private struct SoloBattleRoundToolbarButton: View {
    @Environment(ScenesManager.self) private var scenesManager

    var body: some View {
        let isPresented = scenesManager.getSceneState(for: .battleRound).isPresentedInGameMenu
        Button {
            if isPresented {
                scenesManager.dismissWindow(.battleRound)
            } else {
                scenesManager.openWindow(.battleRound)
            }
        } label: {
            Label {
                Text("Battle Round", bundle: .module)
            } icon: {
                Image(systemName: "shield.lefthalf.filled")
                    .symbolVariant(isPresented ? .fill : .none)
            }
        }
        .help(Text("Battle Round", bundle: .module))
    }
}

private struct PlayerBattleRoundToolbarStatus: View {
    let model: BattleRoundModel

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        Group {
            if model.isRunning {
                Text(model.roundCounter, format: .number)
            } else {
                Text(verbatim: "-")
            }
        }
        .monospacedDigit()
        .help(accessibilityText)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: Text {
        if model.isRunning {
            Text("Round \(model.roundCounter)", bundle: .module)
        } else {
            Text("No active battle", bundle: .module)
        }
    }
}

#Preview("Player battle status") {
    PlayerBattleRoundToolbarStatus(
        model: GameRoot.previewFixture().mapRoot.mapGameControllable.battleRoundModel
    )
    .padding()
}
#endif
