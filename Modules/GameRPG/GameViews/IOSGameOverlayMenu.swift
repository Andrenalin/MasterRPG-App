// @copyright André Trettin

#if os(iOS)
import CoreRPG
import MapRPG
import SwiftUI

struct IOSGameOverlayMenu: View {
    let root: GameRoot
    let playerController: PlayerController?
    /// The host's features of the chrome: the join code and the hosting status, the table players.
    let isMaster: Bool
    /// A Solo Game: the host plays, so the sidebar is the player's (no layouts) with the Story View and the Battle Round added.
    var isSolo = false

    @Environment(AppWindowSizeModel.self) private var appWindowSizeModel
    @Environment(GameScreenModel.self) private var gameScreenModel
    @Environment(\.gameTopTrailingOcclusionWidth) private var topTrailingOcclusionWidth
    /// Keeps the buttons off the display's rounded corners and the camera block's corner
    /// where the game reclaims the top band (iPhone Duo).
    @ScaledMetric(relativeTo: .body) private var reclaimedCornerInset: CGFloat = 12

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        let buttonSpacing = GameScreenModel.mapOverlaySpacing
        GlassEffectContainerAll {
            if appWindowSizeModel.mode == .regular {
                ZStack {
                    HStack(spacing: itemSpacing) {
                        IOSGameOverlayCloseButton()

                        if isMaster || root.gameModel.gameType != .observer {
                            IOSGameDiceToggleButtonField()
                        }
                        Spacer()
                        if isMaster && !isSolo {
                            IOSGameSidebarMenu(
                                isMaster: isMaster,
                                allowsPrimaryView: allowsPrimaryView,
                                showsViewToggles: false,
                                showsSidebarControls: false,
                                showsLayoutOptions: true,
                                showsPlacementOptions: true
                            )
                            // An overlay, so the buttons do not change the measured menu height
                            // that positions the sidebar content and dice. They hang below the
                            // menu button and move with it.
                            .overlay(alignment: .bottom) {
                                IOSGameSidebarViewButtons(
                                    isMaster: isMaster,
                                    allowsPrimaryView: allowsPrimaryView
                                )
                                .alignmentGuide(.bottom) { $0[.top] - buttonSpacing }
                            }
                        } else {
                            // Players have no sidebar menu: nothing in it they need (no layouts,
                            // the view buttons show and hide the sidebar). The buttons start
                            // where the menu button would be. The hidden menu button keeps its
                            // place, so the measured menu height and the column stay as they were.
                            IOSGameSidebarMenu(
                                isMaster: false,
                                allowsPrimaryView: allowsPrimaryView,
                                isSolo: isSolo,
                                showsViewToggles: false
                            )
                            .hidden()
                            .overlay(alignment: .top) {
                                IOSGameSidebarViewButtons(
                                    isMaster: false,
                                    allowsPrimaryView: allowsPrimaryView,
                                    isSolo: isSolo
                                )
                            }
                        }
                    }

                    IOSGameOverlayControlField(
                        root: root,
                        playerController: playerController,
                        isMaster: isMaster,
                        isSolo: isSolo,
                        spacing: itemSpacing
                    )
                }
                .padding(.trailing, max(gameScreenModel.topMenuTrailingReservation, topTrailingOcclusionWidth + cornerInset))
                .padding(.leading, cornerInset)
                .padding(.top, cornerInset)
            } else {
                ZStack {
                    HStack(spacing: buttonSpacing) {
                        IOSGameOverlayCloseButton()

                        if isMaster || root.gameModel.gameType != .observer {
                            IOSGameDiceToggleButtonField()
                        }
                        Spacer(minLength: 0)
                        IOSGameSidebarMenu(
                            isMaster: isMaster && !isSolo,
                            allowsPrimaryView: allowsPrimaryView,
                            isSolo: isSolo,
                            showsSidebarControls: false,
                            showsSelectedViewIcon: true,
                            showsPlacementOptions: true
                        )
                    }

                    // Centered between the buttons at both ends, as in the regular size class.
                    IOSGameOverlayControlField(
                        root: root,
                        playerController: playerController,
                        isMaster: isMaster,
                        isSolo: isSolo,
                        spacing: itemSpacing
                    )
                }
                .padding(.trailing, topTrailingOcclusionWidth + horizontalInset)
                .padding(.leading, horizontalInset)
                .padding(.top, cornerInset)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var allowsPrimaryView: Bool {
        isMaster || root.gameModel.gameType != .observer
    }

    /// The inset that keeps the top menu off the display's rounded corners: in the regular size
    /// class (the unfolded iPhone Duo) and in a compact window that reaches the top screen edge
    /// (the Duo's split view). Zero in the compact window below a status bar.
    private var cornerInset: CGFloat {
        gameScreenModel.chromeCornerInset(
            reclaimedCornerInset,
            isRegular: appWindowSizeModel.mode == .regular
        )
    }

    /// The inset of the buttons at both ends from the screen's sides, in every size class.
    private var horizontalInset: CGFloat {
        reclaimedCornerInset
    }

    private var itemSpacing: CGFloat {
        appWindowSizeModel.mode == .compact ? 4 : 8
    }

    /// The space between the buttons at the leading end (close, dice toggle).
    private var buttonSpacing: CGFloat {
        GameScreenModel.mapOverlaySpacing
    }
}

#Preview(traits: .mockData) {
    let root = GameRoot.previewFixture(game: .player)
    IOSGameOverlayMenu(
        root: root,
        playerController: PlayerController(root: root, asGameMaster: false),
        isMaster: false
    )
    .environment(GameScreenModel())
}
#endif
