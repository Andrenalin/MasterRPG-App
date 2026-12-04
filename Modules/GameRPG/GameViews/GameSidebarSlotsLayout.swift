// @copyright André Trettin

import CoreRPG
import SwiftUI

/// Arranges the game master's sidebar panels: stacked in one column (`.single`), the Game View
/// above the second view (`.horizontal`), or the two side by side (`.vertical`).
///
/// A hidden panel stays mounted and slides out (see `gameSidePanel`), so the split slots are
/// fixed-size clear frames the panels fill, not stack children that would claim space while hidden.
struct GameSidebarSlotsLayout<Primary: View, Secondary: View>: View {
    let layout: GameSidebarLayout
    var placement: GameSidebarPlacement = .trailing
    @ViewBuilder let primary: () -> Primary
    @ViewBuilder let secondary: () -> Secondary

    @Environment(GameScreenModel.self) private var gameScreenModel
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    var body: some View {
        Group {
            if placement == .bottom {
                // Read here, not inside the layout closure below: that closure runs at layout time
                // and does not observe the model, so a change would only show on the next rebuild.
                let heightFraction = gameScreenModel.bottomSidebarHeightFraction
                // The container excludes the safe areas the panel runs under: the share is of the screen.
                let safeAreaHeight = gameScreenModel.chromeTopSafeAreaInset + gameScreenModel.chromeBottomSafeAreaInset
                // One view at a time in a full-width panel at the bottom, or the two side by side
                // (the vertical layout). The height is a share of the container's, set outside the
                // stack so a hidden panel (kept mounted, slid out) claims nothing.
                Group {
                    if layout == .vertical {
                        GameSidebarBottomColumns(primary: primary, secondary: secondary)
                    } else {
                        ZStack(alignment: .bottom) {
                            primary()
                            secondary()
                        }
                    }
                }
                .environment(\.gameSidePanelSlot, .bottomPanel)
                .containerRelativeFrame(.vertical, alignment: .bottom) { length, _ in
                    (length + safeAreaHeight) * heightFraction
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .animation(accessibilityReduceMotion ? nil : .default, value: heightFraction)
            } else {
                switch layout {
                case .single:
                    ZStack(alignment: .trailing) {
                        primary()
                        secondary()
                    }
                case .horizontal:
                    GameSidebarHorizontalSplit(primary: primary, secondary: secondary)
                case .vertical:
                    GameSidebarVerticalSplit(primary: primary, secondary: secondary)
                }
            }
        }
        // The area the sidebar sits in, which bounds how far a panel can be dragged.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: placement == .bottom ? .bottom : .trailing)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            gameScreenModel.updateSidebarContainerSize(width: size.width, height: size.height)
        }
    }
}

/// The vertical layout in the bottom placement: the Game View and the second view side by side in
/// one card along the bottom edge. The handle on the card's top edge sets its height, the divider
/// between the columns how the width is shared.
private struct GameSidebarBottomColumns<Primary: View, Secondary: View>: View {
    @ViewBuilder let primary: () -> Primary
    @ViewBuilder let secondary: () -> Secondary

    @Environment(GameScreenModel.self) private var gameScreenModel

    var body: some View {
        // Read here: the geometry closure runs at layout time and does not observe the model.
        let fraction = gameScreenModel.bottomColumnsLeadingFraction
        let isShown = gameScreenModel.isInlineSidebarVisible
        let isDividerShown = gameScreenModel.isSplitSidebarVisible
        let panelHeight = gameScreenModel.bottomPanelHeight
        GeometryReader { proxy in
            let leadingWidth = proxy.size.width * fraction
            HStack(spacing: 0) {
                Color.clear
                    .frame(width: leadingWidth)
                    .overlay {
                        primary().environment(\.gameSidePanelSlot, .bottomLeading)
                    }
                Color.clear
                    .frame(width: proxy.size.width - leadingWidth)
                    .overlay {
                        ZStack(alignment: .bottom) {
                            secondary()
                        }
                        .environment(\.gameSidePanelSlot, .bottomTrailing)
                    }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
#if !os(tvOS)
            .overlay(alignment: .top) {
                GameSidebarResizeHandle(
                    axis: .vertical,
                    value: panelHeight,
                    direction: -1,
                    onChange: { height in
                        let container = gameScreenModel.sidebarContainerHeight
                        guard container > 0 else { return }
                        gameScreenModel.setBottomSidebarHeightFraction(height / container)
                    },
                    onReset: gameScreenModel.resetBottomSidebarHeightFraction
                )
            }
            .overlay {
                if isDividerShown {
                    // Inside the trailing column along its leading edge, centered on the card.
                    GameSidebarResizeHandle(
                        axis: .horizontal,
                        value: leadingWidth,
                        direction: 1,
                        onChange: { width in
                            guard proxy.size.width > 0 else { return }
                            gameScreenModel.setBottomColumnsLeadingFraction(width / proxy.size.width)
                        },
                        onReset: gameScreenModel.resetBottomColumnsLeadingFraction
                    )
                    .position(
                        x: leadingWidth + GameSidebarResizeHandle.touchThickness / 2,
                        y: proxy.size.height / 2
                    )
                }
            }
#endif
            .modifier(GameBottomCardSurface(isShown: isShown))
        }
    }
}

/// The vertical layout: the Game View and the second view side by side in one card, with no gap
/// between them. Each column has its own width and its own leading handle (see `gameSidePanel`).
private struct GameSidebarVerticalSplit<Primary: View, Secondary: View>: View {
    @ViewBuilder let primary: () -> Primary
    @ViewBuilder let secondary: () -> Secondary

    @Environment(GameScreenModel.self) private var gameScreenModel

    var body: some View {
        // Read here: the model is not observed by anything that runs at layout time.
        let primaryWidth = gameScreenModel.panelWidth(.game)
        let secondaryWidth = gameScreenModel.panelWidth(gameScreenModel.splitSecondaryPanel)
        HStack(spacing: 0) {
            Color.clear
                .frame(width: primaryWidth)
                .overlay(alignment: .trailing) {
                    primary().environment(\.gameSidePanelSlot, .leading)
                }
            Color.clear
                .frame(width: secondaryWidth)
                .overlay(alignment: .trailing) {
                    ZStack(alignment: .trailing) {
                        secondary()
                    }
                    .environment(\.gameSidePanelSlot, .trailing)
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .modifier(GameSidebarCardSurface(
            width: primaryWidth + secondaryWidth,
            isShown: gameScreenModel.isInlineSidebarVisible
        ))
    }
}

/// The horizontal layout: the Game View above the second view in one card, with a divider between
/// them that sets how the height is shared and one handle on the card's leading edge that sets its
/// width. Both views share that width (see `GameScreenModel.panelWidth`).
private struct GameSidebarHorizontalSplit<Primary: View, Secondary: View>: View {
    @ViewBuilder let primary: () -> Primary
    @ViewBuilder let secondary: () -> Secondary

    @Environment(GameScreenModel.self) private var gameScreenModel

    var body: some View {
        // Read here: the geometry closure runs at layout time and does not observe the model.
        let fraction = gameScreenModel.splitTopFraction
        let isDividerShown = gameScreenModel.isSplitSidebarVisible
        let isCardShown = gameScreenModel.isInlineSidebarVisible
        let columnWidth = gameScreenModel.panelWidth(.game)
        let reservation = gameScreenModel.quickDiceBottomReservation
        GeometryReader { proxy in
            let topHeight = proxy.size.height * fraction
            VStack(spacing: 0) {
                Color.clear
                    .frame(height: topHeight)
                    .overlay(alignment: .trailing) {
                        primary().environment(\.gameSidePanelSlot, .top)
                    }
                Color.clear
                    .frame(height: proxy.size.height - topHeight)
                    .overlay(alignment: .trailing) {
                        ZStack(alignment: .trailing) {
                            secondary()
                        }
                        .environment(\.gameSidePanelSlot, .bottom)
                    }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
#if !os(tvOS)
            .overlay {
                if isCardShown, columnWidth > 0 {
                    // Centered on the card, which ends above the quick dice overlay.
                    GameSidebarResizeHandle(
                        axis: .horizontal,
                        value: columnWidth,
                        direction: -1,
                        onChange: { gameScreenModel.setPanelWidth($0, of: .game) },
                        onReset: { gameScreenModel.resetPanelWidth(of: .game) }
                    )
                    .position(
                        x: proxy.size.width - columnWidth + GameSidebarResizeHandle.touchThickness / 2,
                        y: (proxy.size.height - reservation) / 2
                    )
                }
                if isDividerShown, columnWidth > 0 {
                    GameSidebarResizeHandle(
                        axis: .vertical,
                        value: topHeight,
                        direction: 1,
                        onChange: { height in
                            guard proxy.size.height > 0 else { return }
                            gameScreenModel.setSplitTopFraction(height / proxy.size.height)
                        },
                        onReset: gameScreenModel.resetSplitTopFraction
                    )
                    // Inside the lower panel along its top edge, like the grabber of a sheet.
                    .position(
                        x: proxy.size.width - columnWidth / 2,
                        y: topHeight + GameSidebarResizeHandle.touchThickness / 2
                    )
                }
            }
#endif
            .modifier(GameSidebarCardSurface(width: columnWidth, isShown: isCardShown))
        }
    }
}

#Preview("Horizontal", traits: .mockData) {
    GameSidebarSlotsLayoutPreview(layout: .horizontal)
}

#Preview("Vertical", traits: .mockData) {
    GameSidebarSlotsLayoutPreview(layout: .vertical)
}

#Preview("Bottom", traits: .mockData) {
    GameSidebarSlotsLayoutPreview(layout: .single, placement: .bottom)
}

private struct GameSidebarSlotsLayoutPreview: View {
    let layout: GameSidebarLayout
    var placement: GameSidebarPlacement = .trailing

    @State private var root = GameRoot.previewFixture()
    @State private var screenModel = GameScreenModel()

    var body: some View {
        GameSidebarSlotsLayout(layout: layout, placement: placement) {
            TabGameView(root: root, adventureId: GamePreviewData.adventureId)
        } secondary: {
            TabSecondGameView(root: root)
            BattleRoundSideOverlay(root: root)
        }
        .environment(screenModel)
        .environment(ScenesManager())
        .environment(AppFocusModel())
        .background(Color.brown)
        .onAppear {
            screenModel.sidebarLayout = layout
            screenModel.sidebarPlacement = placement
            screenModel.showMainTab = .game
        }
    }
}

/// Applies the effective sidebar layout and placement to the screen model: the saved choices,
/// where they are offered (layouts on iPad for the game master, the bottom placement on iPhone).
struct GameSidebarLayoutSyncModifier: ViewModifier {
    let isMaster: Bool

    @Environment(GameScreenModel.self) private var gameScreenModel
    @Environment(AppSettingsModel.self) private var appSettingsModel
    @Environment(AppWindowSizeModel.self) private var appWindowSizeModel

    private struct Effective: Equatable {
        var layout: GameSidebarLayout
        var placement: GameSidebarPlacement
        var isCompact: Bool
    }

    private var effective: Effective {
        if appWindowSizeModel.mode == .regular {
            let layout = isMaster
                ? GameSidebarLayout(rawValue: appSettingsModel.masterSidebarLayout) ?? .single
                : .single
            // The game master chooses the placement on the iPad as well; players keep the trailing one.
            let placement = isMaster
                ? GameSidebarPlacement(rawValue: appSettingsModel.masterSidebarPlacement) ?? .trailing
                : .trailing
            return Effective(
                // The horizontal layout stacks two panels in a column, which the bottom panel has
                // not: it shows one view (the saved layout comes back with the trailing placement).
                layout: placement == .bottom && layout == .horizontal ? .single : layout,
                placement: placement,
                isCompact: false
            )
        }
        let saved = isMaster ? appSettingsModel.masterSidebarPlacement : appSettingsModel.playerSidebarPlacement
        return Effective(
            layout: .single,
            placement: GameSidebarPlacement(rawValue: saved) ?? .trailing,
            isCompact: true
        )
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: effective, initial: true) { _, effective in
                gameScreenModel.sidebarLayout = effective.layout
                gameScreenModel.sidebarPlacement = effective.placement
                gameScreenModel.isCompactWidth = effective.isCompact
            }
    }
}

/// Loads the sizes the sidebar panels were dragged to from the app settings and saves each change.
struct GameSidebarSizesPersistenceModifier: ViewModifier {
    @Environment(GameScreenModel.self) private var gameScreenModel
    @Environment(AppSettingsModel.self) private var appSettingsModel

    func body(content: Content) -> some View {
        content
            .onChange(of: appSettingsModel.gameSidebarSizes, initial: true) { _, json in
                let sizes = GameSidebarSizes(json: json)
                guard gameScreenModel.sidebarSizes != sizes else { return }
                gameScreenModel.sidebarSizes = sizes
            }
            .onChange(of: gameScreenModel.sidebarSizes) { _, sizes in
                appSettingsModel.gameSidebarSizes = sizes.json
            }
    }
}

extension View {
    func gameSidebarLayoutSync(isMaster: Bool) -> some View {
        modifier(GameSidebarLayoutSyncModifier(isMaster: isMaster))
    }

    func gameSidebarSizesPersistence() -> some View {
        modifier(GameSidebarSizesPersistenceModifier())
    }
}
