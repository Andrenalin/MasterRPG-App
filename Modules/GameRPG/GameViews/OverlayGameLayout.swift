// @copyright André Trettin

import CoreRPG
import DiceRPG
import SwiftUI

struct OverlayGameLayout<MenuTab: View, Side: View, ModuleMenu: View, ToolBar: View>: View {
    let root: GameRoot
    let hideDice: Bool
    /// Whether this screen offers the player's quick dice overlay.
    let offersQuickDice: Bool
    let menuOverlay: () -> MenuTab
    let sideOverlay: () -> Side
    let moduleMenuOverlay: () -> ModuleMenu
    let toolBarOverlay: () -> ToolBar

    init(
        root: GameRoot,
        hideDice: Bool,
        offersQuickDice: Bool = false,
        @ViewBuilder menuOverlay: @escaping () -> MenuTab,
        @ViewBuilder sideOverlay: @escaping () -> Side,
        @ViewBuilder moduleMenuOverlay: @escaping () -> ModuleMenu,
        @ViewBuilder toolBarOverlay: @escaping () -> ToolBar
    ) {
        self.root = root
        self.hideDice = hideDice
        self.offersQuickDice = offersQuickDice
        self.menuOverlay = menuOverlay
        self.sideOverlay = sideOverlay
        self.moduleMenuOverlay = moduleMenuOverlay
        self.toolBarOverlay = toolBarOverlay
    }
    
    @Environment(GameScreenModel.self) private var gameScreenModel
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
#if os(iOS)
    @Environment(AppWindowSizeModel.self) private var appWindowSizeModel
    /// Matches `IOSGameOverlayMenu.reclaimedCornerInset`.
    @ScaledMetric(relativeTo: .body) private var reclaimedCornerInset: CGFloat = 12
#endif

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()

        ZStack(alignment: .topLeading) {
            sideOverlay()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
#if os(iOS)
                // The slot must touch the safe-area edges: with the chrome padding in
                // between, the panel's `ignoresSafeArea()` has no horizontal effect and
                // the panel stops short of the screen edge.
                .onGeometryChange(for: EdgeInsets.self) { proxy in
                    proxy.safeAreaInsets
                } action: { insets in
                    gameScreenModel.updateChromeSafeAreaInsets(top: insets.top, trailing: insets.trailing, bottom: insets.bottom)
                }
#else
                .padding(.horizontal, horizontalPadding)
#endif
#if os(tvOS)
                // The panel runs to the top screen edge; its content needs the top
                // safe-area inset to start below the top menu.
                .onGeometryChange(for: EdgeInsets.self) { proxy in
                    proxy.safeAreaInsets
                } action: { insets in
                    gameScreenModel.updateChromeSafeAreaInsets(top: insets.top, trailing: 0, bottom: insets.bottom)
                }
#endif
                .zIndex(10)

            moduleMenuOverlay()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
#if os(iOS)
                .padding(.top, topContentInset)
#endif
                .padding(.horizontal, horizontalPadding)
                .zIndex(20)

            if offersQuickDice && gameScreenModel.showQuickDice {
                QuickDiceOverlay(root: root)
#if os(iOS)
                    // Like the side panel, it starts at the screen's trailing edge and keeps
                    // its own content clear of that edge's safe area.
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .ignoresSafeArea(.container, edges: .horizontal)
                    // Above a bottom sidebar panel, where the toggle button is.
                    .padding(.bottom, gameScreenModel.quickDiceToggleBottomReservation)
                    .animation(
                        accessibilityReduceMotion ? nil : .default,
                        value: gameScreenModel.quickDiceToggleBottomReservation
                    )
#else
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.horizontal, horizontalPadding)
                    .padding(.bottom, GameScreenModel.quickDiceBottomInset)
#endif
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                    .zIndex(15)
            }

            if offersQuickDice {
                // Beside the overlay or sidebar at the trailing edge, not in the top menu.
                QuickDiceToggleField()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, quickDiceTogglePadding)
                    .padding(.bottom, GameScreenModel.quickDiceBottomInset + gameScreenModel.quickDiceToggleBottomReservation)
                    .animation(
                        accessibilityReduceMotion ? nil : .bouncy,
                        value: gameScreenModel.quickDiceToggleTrailingReservation
                    )
                    .animation(
                        accessibilityReduceMotion ? nil : .bouncy,
                        value: gameScreenModel.quickDiceToggleBottomReservation
                    )
                    .zIndex(16)
            }

            if !hideDice && gameScreenModel.showDice {
                root.diceRoot.viewController.overlayGameView(root: root.diceRoot)
#if os(iOS)
                    // Dice and character/adventure content begin on the same
                    // row, one standard spacing step below the menu field.
                    .padding(.top, topContentInset)
                    .padding(.leading, diceLeadingCornerInset)
#endif
                    .padding(.horizontal, horizontalPadding)
                    .transition(.move(edge: .leading))
                    .zIndex(30)
            }

            toolBarOverlay()
                .padding(.bottom, valueFor(iOS: 0, macOS: 12, tvOS: 0, visionOS: 0) + gameScreenModel.toolBarBottomReservation)
                .animation(
                    accessibilityReduceMotion ? nil : .default,
                    value: gameScreenModel.toolBarBottomReservation
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(.horizontal, horizontalPadding)
                .zIndex(40)

            menuOverlay()
#if os(iOS) || os(tvOS)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { newHeight in
                    gameScreenModel.updateTopGameMenuHeight(newHeight)
                }
#endif
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, horizontalPadding)
                .zIndex(50)
        }
        .padding(.trailing, valueFor(iOS: 0, macOS: 0, tvOS: 0, visionOS: 20))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .animation(accessibilityReduceMotion ? nil : .bouncy, value: gameScreenModel.showDice)
        .animation(accessibilityReduceMotion ? nil : .bouncy, value: gameScreenModel.showQuickDice)
    }

    /// Applied per layer instead of to the whole stack, so the iOS side panel can reach
    /// the screen edge.
    private var horizontalPadding: CGFloat { GameScreenModel.chromeHorizontalPadding }

    /// Trailing padding of the quick dice toggle button: the screen edge, or the leading edge of
    /// the overlay or sidebar at the trailing edge, plus one spacing step.
    private var quickDiceTogglePadding: CGFloat {
        let reserved = gameScreenModel.quickDiceToggleTrailingReservation
        let nudge = GameScreenModel.quickDiceToggleTrailingInset
        guard reserved > 0 else { return horizontalPadding + nudge }
#if os(iOS)
        // The layer lies inside the trailing safe area; the overlay and sidebar reach the edge.
        return max(0, reserved - gameScreenModel.chromeTrailingSafeAreaInset) + GameScreenModel.mapOverlaySpacing
#else
        return horizontalPadding + reserved + GameScreenModel.mapOverlaySpacing + nudge
#endif
    }

#if os(iOS)
    /// The same leading inset the top menu gets in the regular size class
    /// (`IOSGameOverlayMenu`), so the dice line up with the menu buttons.
    private var diceLeadingCornerInset: CGFloat {
        appWindowSizeModel.mode == .regular ? reclaimedCornerInset : 0
    }

    private var topContentInset: CGFloat {
        gameScreenModel.topGameMenuHeight + GameScreenModel.mapOverlaySpacing
    }
#endif
}

#Preview(traits: .defaultLayout) {
    ZStack {
        Rectangle().fill(Color.black.gradient)
            .ignoresSafeArea()
        
        OverlayGameLayout(root: .preview, hideDice: false) {
            HStack {
                Spacer()
                Button { } label: {
                    Image(systemName: "xmark")
                }
#if !os(tvOS)
                .buttonStyle(.borderedProminent)
#endif
            }
        } sideOverlay: {
            RoundedRectangle(cornerRadius: 16).fill(Color.red.gradient)
                .frame(width: 200)
        } moduleMenuOverlay: {
            EmptyView()
        } toolBarOverlay: {
            Button { } label: {
                Image(systemName: "eraser")
            }
#if !os(tvOS)
            .buttonStyle(.borderedProminent)
#endif
        }
        .environment(GameScreenModel())
        .environment(DiceDisplayModel())
        .environment(AppGameStateModel())
        .preferredColorScheme(.dark)
    }
}
