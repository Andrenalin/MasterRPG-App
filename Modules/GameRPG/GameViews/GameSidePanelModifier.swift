// @copyright André Trettin

import CoreRPG
import SwiftUI

/// Where a side panel sits in the sidebar. The split layouts (see `GameSidebarLayout`) lay two
/// panels out in one sidebar, and the panels adapt their safe-area handling to their slot.
enum GameSidePanelSlot {
    /// The whole sidebar column.
    case full
    /// The upper half of the horizontal layout.
    case top
    /// The lower half of the horizontal layout.
    case bottom
    /// The leading column of the vertical layout.
    case leading
    /// The trailing column of the vertical layout.
    case trailing
    /// The full-width panel at the bottom of the screen (the iPhone's bottom placement).
    case bottomPanel
    /// The leading column of the bottom placement's vertical layout.
    case bottomLeading
    /// The trailing column of the bottom placement's vertical layout.
    case bottomTrailing

    /// The panel sits in the full-width panel at the bottom of the screen, alone or as one column of it.
    var isBottomPlacement: Bool {
        self == .bottomPanel || self == .bottomLeading || self == .bottomTrailing
    }

    /// The panel is one column of the bottom placement's vertical layout.
    var isBottomColumn: Bool {
        self == .bottomLeading || self == .bottomTrailing
    }

    /// The panel shares one card with the panel next to it (the split layouts): the card draws
    /// the material, shadow and slide, so the panel draws none of them.
    var isInSharedCard: Bool {
        self != .full && self != .bottomPanel
    }

    /// The panel leaves a strip along its leading edge for the handle that resizes it. The bottom
    /// panel's handle is on its top edge, and the leading column has no handle beside it.
    var reservesLeadingHandleStrip: Bool {
        self != .bottomPanel && self != .bottomLeading
    }

    /// The panels share one column (the horizontal layout), so the card carries their one
    /// leading resize handle. The columns of the vertical layout each have their own width and handle.
    var isStackedInColumn: Bool {
        self == .top || self == .bottom
    }

    /// The slot reaches the top screen edge, so its content clears the top safe area.
    var touchesTopEdge: Bool {
        self != .bottom && !isBottomPlacement
    }

    /// The slot reaches the trailing screen edge and is no wider than the sidebar column, so
    /// its navigation stack runs past the trailing safe area.
    var touchesTrailingEdge: Bool {
        self != .leading && !isBottomPlacement
    }

    /// The slot reaches the bottom screen edge, where the quick dice overlay can sit.
    var touchesBottomEdge: Bool {
        self != .top
    }
}

extension EnvironmentValues {
    @Entry var gameSidePanelSlot: GameSidePanelSlot = .full
}

extension View {
    /// The game screen's slide-in side panel: the panel's width, material background, a handle
    /// to resize it, and the slide, fade and hit-testing of a hidden panel. Shared by the main
    /// tab (game master and player) and the module list, which had three copies.
    /// See CODE_AUDIT_19 §9.19.
    ///
    /// - Parameter panel: Which view the panel shows. Each has its own width.
    /// - Parameter onWidthChange: Reports the panel's rendered width, for panels the screen
    ///   lays other content out around.
    func gameSidePanel<Value: Equatable>(
        panel: GameSidebarPanel,
        isShown: Bool,
        animationValue: Value,
        onWidthChange: (@MainActor (CGFloat) -> Void)? = nil
    ) -> some View {
        modifier(GameSidePanelModifier(
            panel: panel,
            isShown: isShown,
            animationValue: animationValue,
            onWidthChange: onWidthChange
        ))
    }

    /// The handle on the edge of a sidebar panel that resizes it: its width from the leading
    /// edge, or the height of the bottom panel from its top edge.
    func gameSidePanelResizeHandle(panel: GameSidebarPanel) -> some View {
        modifier(GameSidePanelResizeHandleModifier(panel: panel))
    }

    /// For a side panel's content (the root view of its navigation stack, or the content
    /// itself where there is no stack): keeps it inside the top safe area and, in the
    /// compact layout, below the top menu wherever the status bar and navigation bar don't
    /// already clear it (no top safe area and no or a compact navigation bar, as on
    /// iPhone Duo). On tvOS the top menu's buttons always lie over the panel, so its
    /// content always starts below them.
    func gameSidePanelContent() -> some View {
#if os(iOS) || os(tvOS)
        modifier(GameSidePanelContentModifier())
#else
        self
#endif
    }

    /// Lets a side panel's navigation stack run past the trailing screen edge by the
    /// trailing safe-area inset. UIKit hands the stack the window's full inset wherever the
    /// panel sits, so this is what lets its content span the whole panel. Apply it to the
    /// navigation stack itself: other content is not inset and would be pushed off screen.
    func gameSidePanelIgnoringTrailingSafeArea() -> some View {
#if os(iOS)
        modifier(GameSidePanelTrailingSafeAreaModifier())
#else
        self
#endif
    }
}

#if os(iOS) || os(tvOS)
private struct GameSidePanelContentModifier: ViewModifier {
    @Environment(GameScreenModel.self) private var gameScreenModel
    @Environment(\.gameSidePanelSlot) private var slot
#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
    @State private var systemTopInset: CGFloat?

    func body(content: Content) -> some View {
        content
            .safeAreaPadding(.top, topInset)
            // Measured outside the padding above: the inset the status bar and the
            // navigation bar provide on their own. The panel starts at the screen's top edge.
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.safeAreaInsets.top
            } action: { inset in
                systemTopInset = inset
            }
    }

    /// The top menu only overlaps the panel in the compact layout; in the regular one it
    /// ends at the panel's leading edge and the content only has to clear the safe area.
    /// The tvOS menu spans the screen, so it always overlaps the panel.
    private var topInset: CGFloat {
        guard let systemTopInset, slot.touchesTopEdge else { return 0 }
#if os(iOS)
        let contentTop = horizontalSizeClass == .compact
            ? gameScreenModel.sidePanelContentTop
            : gameScreenModel.chromeTopSafeAreaInset
#else
        let contentTop = gameScreenModel.sidePanelContentTop
#endif
        return max(0, contentTop - systemTopInset)
    }
}
#endif

#if os(iOS)
private struct GameSidePanelTrailingSafeAreaModifier: ViewModifier {
    @Environment(GameScreenModel.self) private var gameScreenModel
    @Environment(\.gameSidePanelSlot) private var slot

    func body(content: Content) -> some View {
        content
            .padding(.trailing, slot.touchesTrailingEdge ? -gameScreenModel.chromeTrailingSafeAreaInset : 0)
    }
}
#endif

private struct GameSidePanelResizeHandleModifier: ViewModifier {
    let panel: GameSidebarPanel

    @Environment(GameScreenModel.self) private var gameScreenModel
    @Environment(\.gameSidePanelSlot) private var slot

    func body(content: Content) -> some View {
#if os(tvOS)
        // No pointer or touch to drag with.
        content
#else
        if slot.isStackedInColumn || slot.isBottomColumn {
            // The card around both panels carries the handles.
            content
        } else if slot == .bottomPanel {
            content.overlay(alignment: .top) {
                PanelResizeHandle(
                    axis: .vertical,
                    value: gameScreenModel.bottomPanelHeight,
                    direction: -1,
                    onChange: resizeBottomPanel,
                    onReset: gameScreenModel.resetBottomSidebarHeightFraction
                )
            }
        } else {
            content.overlay(alignment: .leading) {
                PanelResizeHandle(
                    axis: .horizontal,
                    value: gameScreenModel.panelWidth(panel),
                    direction: -1,
                    onChange: { gameScreenModel.setPanelWidth($0, of: panel) },
                    onReset: { gameScreenModel.resetPanelWidth(of: panel) }
                )
            }
        }
#endif
    }

#if !os(tvOS)
    private func resizeBottomPanel(_ height: CGFloat) {
        let container = gameScreenModel.sidebarContainerHeight
        guard container > 0 else { return }
        gameScreenModel.setBottomSidebarHeightFraction(height / container)
    }
#endif
}

private struct GameSidePanelModifier<Value: Equatable>: ViewModifier {
    let panel: GameSidebarPanel
    let isShown: Bool
    let animationValue: Value
    let onWidthChange: (@MainActor (CGFloat) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(GameScreenModel.self) private var gameScreenModel
    @Environment(\.gameSidePanelSlot) private var slot

    func body(content: Content) -> some View {
        content
#if !os(tvOS)
            // The grabber lies along the panel's top edge (the bottom panel's, the lower panel's
            // under the divider) or its leading edge: keep the content clear of it. The Game View
            // and the Other View always get the strip, so their content never sits flush
            // against the panel's top edge.
            .padding(
                .top,
                isBottomPanel || panel != .battle || (slot == .bottom && gameScreenModel.isSplitSidebarVisible)
                    ? PanelResizeHandle.edgeReservation
                    : 0
            )
            .padding(.leading, slot.reservesLeadingHandleStrip ? PanelResizeHandle.edgeReservation : 0)
#endif
            .frame(
                maxWidth: isBottomPanel ? .infinity : width,
                maxHeight: .infinity,
                alignment: isBottomPanel
                    ? .bottom
                    : .trailing
            )
            .modifier(GameSidePanelSurfaceModifier(isShared: slot.isInSharedCard, isBottomPanel: slot == .bottomPanel))
            // Outside the background, so the panel itself ends above the quick dice overlay.
            .padding(.bottom, slot.touchesBottomEdge ? gameScreenModel.quickDiceBottomReservation : 0)
            .gameSidePanelResizeHandle(panel: panel)
            .offset(
                // A panel in a shared card stays put: the card slides.
                x: isShown || isBottomPanel || slot.isInSharedCard
                    ? 0
                    : width,
                y: isShown || slot != .bottomPanel ? 0 : gameScreenModel.bottomPanelHeight
            )
            .opacity(isShown ? 1 : 0)
            .allowsHitTesting(isShown)
            .accessibilityHidden(!isShown)
            .disabled(!isShown)
            .shadow(radius: slot.isInSharedCard ? 0 : 8)
            .animation(accessibilityReduceMotion ? nil : .bouncy, value: animationValue)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                // The bottom panel is as wide as the screen: not a sidebar column width.
                guard !isBottomPanel else { return }
                onWidthChange?(width)
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                guard isBottomPanel else { return }
                gameScreenModel.updateBottomPanelHeight(height)
            }
    }

    private var isBottomPanel: Bool {
        slot.isBottomPlacement
    }

    private var width: CGFloat {
        gameScreenModel.panelWidth(panel)
    }
}

/// The material a panel is drawn on, clipped to the panel's shape. A panel in a shared card
/// draws none: the card does (see `GameSidebarCardSurface`).
struct GameSidePanelSurfaceModifier: ViewModifier {
    let isShared: Bool
    let isBottomPanel: Bool

    func body(content: Content) -> some View {
        if isShared {
#if os(iOS)
            content.ignoresSafeArea()
#else
            content
#endif
        } else {
#if os(iOS)
            content
                .ignoresSafeArea()
                .clipShape(shape)
                .background(.ultraThinMaterial, in: shape)
#else
            content.background(.ultraThinMaterial, in: .rect(cornerRadius: ResolvedAppTheme.panelCornerRadius))
#endif
        }
    }

#if os(iOS)
    private var shape: UnevenRoundedRectangle {
        isBottomPanel ? Self.bottomPanelShape : GameSidebarCardSurface.shape
    }

    /// Rounded only on the top edge: the panel slides up from the bottom screen edge.
    private static var bottomPanelShape: UnevenRoundedRectangle {
        .rect(topLeadingRadius: 14, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 14)
    }
#endif
}

/// The one rounded material card behind both panels of the horizontal layout. It carries the
/// shadow and the slide of the whole sidebar column.
struct GameSidebarCardSurface: ViewModifier {
    let width: CGFloat
    let isShown: Bool

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(GameScreenModel.self) private var gameScreenModel

#if os(iOS)
    /// The radius of the sidebar's outer corners, which content inside it follows.
    static let cornerRadius: CGFloat = 14

    /// Rounded only on the leading edge: the card slides in from the trailing screen edge.
    static var shape: UnevenRoundedRectangle {
        .rect(topLeadingRadius: cornerRadius, bottomLeadingRadius: cornerRadius, bottomTrailingRadius: 0, topTrailingRadius: 0)
    }
#else
    static var cornerRadius: CGFloat { ResolvedAppTheme.panelCornerRadius }

    static var shape: RoundedRectangle {
        .rect(cornerRadius: cornerRadius)
    }
#endif

    func body(content: Content) -> some View {
        content
            // Clips the panels to the card's shape, as each panel did on its own.
            .mask(alignment: .trailing) {
                GameSidebarCardMask(width: width, reservation: gameScreenModel.quickDiceBottomReservation)
            }
            .background(alignment: .trailing) {
                Self.shape
                    .fill(.ultraThinMaterial)
                    .modifier(GameSidebarCardFrame(width: width, reservation: gameScreenModel.quickDiceBottomReservation))
                    .shadow(radius: 8)
            }
            .offset(x: isShown ? 0 : width)
            .opacity(isShown ? 1 : 0)
            .animation(accessibilityReduceMotion ? nil : .bouncy, value: isShown)
    }
}

/// The card's outline, which the panels in it are clipped to.
private struct GameSidebarCardMask: View {
    let width: CGFloat
    let reservation: CGFloat

    var body: some View {
        GameSidebarCardSurface.shape
            .modifier(GameSidebarCardFrame(width: width, reservation: reservation))
    }
}

/// The one rounded material card behind both columns of the bottom placement's vertical layout.
/// Rounded on the top edge only, like the single bottom panel; it carries the shadow and the
/// slide up from the bottom screen edge.
struct GameBottomCardSurface: ViewModifier {
    let isShown: Bool

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(GameScreenModel.self) private var gameScreenModel

    private static var shape: UnevenRoundedRectangle {
        .rect(
            topLeadingRadius: GameSidebarCardSurface.cornerRadius,
            bottomLeadingRadius: 0,
            bottomTrailingRadius: 0,
            topTrailingRadius: GameSidebarCardSurface.cornerRadius
        )
    }

    func body(content: Content) -> some View {
        content
#if os(iOS)
            .ignoresSafeArea()
#endif
            .clipShape(Self.shape)
            .background(.ultraThinMaterial, in: Self.shape)
            .shadow(radius: 8)
            .offset(y: isShown ? 0 : gameScreenModel.bottomPanelHeight)
            .opacity(isShown ? 1 : 0)
            .allowsHitTesting(isShown)
            .accessibilityHidden(!isShown)
            .animation(accessibilityReduceMotion ? nil : .bouncy, value: isShown)
    }
}

/// The card's extent: the column's width, the full height, ending above the quick dice overlay.
private struct GameSidebarCardFrame: ViewModifier {
    let width: CGFloat
    let reservation: CGFloat

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: width, maxHeight: .infinity, alignment: .trailing)
#if os(iOS)
            .ignoresSafeArea()
#endif
            .padding(.bottom, reservation)
    }
}
