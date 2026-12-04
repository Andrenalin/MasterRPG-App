// @copyright André Trettin

#if os(iOS)
import CoreRPG
import MapRPG
import SwiftUI

struct IOSGameOverlayMenu: View {
    let root: GameRoot
    let playerController: PlayerController?
    let isMaster: Bool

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
                        if isMaster {
                            IOSGameSidebarMenu(
                                isMaster: isMaster,
                                allowsPrimaryView: allowsPrimaryView,
                                showsViewToggles: false,
                                showsLayoutOptions: true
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
                                isMaster: isMaster,
                                allowsPrimaryView: allowsPrimaryView,
                                showsViewToggles: false
                            )
                            .hidden()
                            .overlay(alignment: .top) {
                                IOSGameSidebarViewButtons(
                                    isMaster: isMaster,
                                    allowsPrimaryView: allowsPrimaryView
                                )
                            }
                        }
                    }

                    IOSGameOverlayControlField(
                        root: root,
                        playerController: playerController,
                        isMaster: isMaster,
                        spacing: itemSpacing
                    )
                }
                .padding(.trailing, max(gameScreenModel.topMenuTrailingReservation, topTrailingOcclusionWidth + cornerInset))
                .padding(.leading, cornerInset)
                .padding(.top, cornerInset)
            } else {
                HStack(spacing: itemSpacing) {
                    IOSGameOverlayCloseButton()

                    if isMaster || root.gameModel.gameType != .observer {
                        IOSGameDiceToggleButtonField()
                    }
                    Spacer(minLength: 0)
                    IOSGameOverlayControlField(
                        root: root,
                        playerController: playerController,
                        isMaster: isMaster,
                        spacing: itemSpacing
                    )
                    IOSGameSidebarMenu(
                        isMaster: isMaster,
                        allowsPrimaryView: allowsPrimaryView,
                        showsPlacementOptions: true
                    )
                }
                .padding(.trailing, topTrailingOcclusionWidth)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var allowsPrimaryView: Bool {
        isMaster || root.gameModel.gameType != .observer
    }

    /// Only for the unfolded iPhone Duo: the regular size class where the top band is
    /// reclaimed next to a camera block. Zero on iPad (no camera block) and in the compact
    /// size class, so those layouts stay as they were.
    private var cornerInset: CGFloat {
        reclaimedCornerInset
    }

    private var itemSpacing: CGFloat {
        appWindowSizeModel.mode == .compact ? 4 : 8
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
