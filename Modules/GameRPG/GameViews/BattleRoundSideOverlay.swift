// @copyright André Trettin

import CoreRPG
import MapRPG
import SwiftUI

/// Presents battle management in the same trailing slot as the Adventure and
/// Character game views. The full-window game surface remains a sibling, so
/// showing this panel never changes the map or RealityView layout proposal.
///
/// The panel exists only while it is shown. Kept mounted and merely moved
/// off screen, the whole battle screen — navigation stack, cards, text
/// fields, glass buttons, drop targets — kept running invisibly inside the
/// game screen. The screen model is this view's state, so a pending choice
/// and the expanded settings survive hiding and showing the panel.
struct BattleRoundSideOverlay: View {
    init(root: GameRoot) {
        self.root = root
        // Lazy: the game screen re-evaluates often, and a plain
        // `State(wrappedValue:)` built a new screen model each time.
        _screenModel = CoreRPG.LazyState(
            wrappedValue: BattleRoundScreenModel(model: root.battleRoundController.model)
        )
    }

    let root: GameRoot

    @Environment(GameScreenModel.self) private var gameScreenModel
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.gameSidePanelSlot) private var slot
    @CoreRPG.LazyState private var screenModel: BattleRoundScreenModel

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        ZStack(alignment: .trailing) {
            if gameScreenModel.showsBattleRoundSidebar {
                BattleRoundSidePanel(root: root, screenModel: screenModel)
                    .transition(
                        accessibilityReduceMotion
                            ? .opacity
                            : .move(edge: slot.isBottomPlacement ? .bottom : .trailing).combined(with: .opacity)
                    )
            }
        }
        .animation(
            accessibilityReduceMotion ? nil : .bouncy,
            value: gameScreenModel.showsBattleRoundSidebar
        )
    }
}

/// The battle screen as a side panel: sized to the sidebar, on glass.
private struct BattleRoundSidePanel: View {
    let root: GameRoot
    let screenModel: BattleRoundScreenModel

    @Environment(GameScreenModel.self) private var gameScreenModel
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.gameSidePanelSlot) private var slot

    var body: some View {
        BattleRoundView(controller: root.battleRoundController, screenModel: screenModel, isSidePanel: true)
            .environment(root.mapRoot)
            .onChange(of: root.battleRoundController.model.isRunning) { wasRunning, isRunning in
                guard screenModel.battleRunningDidChange(
                    wasRunning: wasRunning,
                    isRunning: isRunning
                ) else { return }
                withAnimation(accessibilityReduceMotion ? nil : .default) {
                    gameScreenModel.showsBattleRoundSidebar = false
                }
            }
            // Inset from the panel's edge by the handle strip, the view's top-leading corner follows
            // the outer corner of the sidebar, as in the Game View and the Other View.
            .clipShape(.rect(
                topLeadingRadius: GameSidebarCardSurface.cornerRadius,
                topTrailingRadius: slot.isBottomPlacement ? GameSidebarCardSurface.cornerRadius : 0
            ))
            .gameSidePanelIgnoringTrailingSafeArea()
#if !os(tvOS)
            // Like the Game View and the Other View: clear of the leading handle (the bottom panel's
            // is on its top edge) and of the strip along the top edge, which is also where the
            // divider of the lower panel sits.
            .padding(.leading, slot.reservesLeadingHandleStrip ? GameSidebarResizeHandle.edgeReservation : 0)
            .padding(.top, GameSidebarResizeHandle.edgeReservation)
#endif
            .frame(
                maxWidth: slot.isBottomPlacement ? .infinity : gameScreenModel.panelWidth(.battle),
                maxHeight: .infinity,
                alignment: slot.isBottomPlacement ? .bottom : .trailing
            )
            .modifier(BattleRoundPanelSurfaceModifier(slot: slot))
            .gameSidePanelResizeHandle(panel: .battle)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                // In a split layout the Game View reports the width; this panel's own is derived
                // from the sizes (`inlineSidebarWidth`).
                guard slot == .full else { return }
                gameScreenModel.updateInlineMainOverlayWidth(width)
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                guard slot.isBottomPlacement else { return }
                gameScreenModel.updateBottomPanelHeight(height)
            }
    }
}

/// The surface of the battle panel: a panel like the Game View's, on material with a shadow. In a
/// split layout the shared card draws the surface.
private struct BattleRoundPanelSurfaceModifier: ViewModifier {
    let slot: GameSidePanelSlot

    @Environment(GameScreenModel.self) private var gameScreenModel

    func body(content: Content) -> some View {
        content
            .modifier(GameSidePanelSurfaceModifier(isShared: slot.isInSharedCard, isBottomPanel: slot == .bottomPanel))
            // Outside the surface, so the panel itself ends above the quick dice overlay.
            .padding(.bottom, slot.touchesBottomEdge ? gameScreenModel.quickDiceBottomReservation : 0)
            .shadow(radius: slot.isInSharedCard ? 0 : 8)
    }
}

private struct BattleRoundSideOverlayPreview: View {
    @State private var root: GameRoot
    @State private var screenModel: GameScreenModel
    @State private var scenesManager = ScenesManager()

    init() {
        let screenModel = GameScreenModel()
        screenModel.showsBattleRoundSidebar = true
        _root = State(initialValue: GameRoot.previewFixture())
        _screenModel = State(initialValue: screenModel)
    }

    var body: some View {
        BattleRoundSideOverlay(root: root)
            .environment(screenModel)
            .environment(scenesManager)
            .frame(width: 800, height: 700, alignment: .trailing)
    }
}

#Preview("Battle sidebar", traits: .mockData) {
    BattleRoundSideOverlayPreview()
        .environment(AppGameStateModel())
}
