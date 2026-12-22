// @copyright André Trettin

#if os(iOS)
import CoreRPG
import SwiftUI

struct IOSGameSidebarMenu: View {
    let isMaster: Bool
    let allowsPrimaryView: Bool
    /// A Solo Game: the Story View next to the Character View, and the Battle Round.
    var isSolo = false
    /// Whether the menu also holds the view switches. The regular width shows them as buttons
    /// below the menu button instead (`IOSGameSidebarViewButtons`).
    var showsViewToggles: Bool = true
    /// Whether the menu holds the sidebar switch and the enlarge item. Without them the view
    /// switches show and hide the sidebar.
    var showsSidebarControls: Bool = true
    /// Whether the menu button shows the symbol of the view the sidebar shows, instead of the sidebar's.
    var showsSelectedViewIcon: Bool = false
    /// Whether the menu offers the single / horizontal / vertical sidebar layouts (the game
    /// master on iPad).
    var showsLayoutOptions: Bool = false
    /// Whether the menu offers the trailing / bottom sidebar placements (the iPhone).
    var showsPlacementOptions: Bool = false

    @Environment(AppSettingsModel.self) private var appSettingsModel
    @Environment(GameScreenModel.self) private var gameScreenModel
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        let glass: Glass = if isSidebarVisible && !isLayoutMenu {
            .regular.tint(theme.tint(for: .game).opacity(0.7)).interactive()
        } else {
            .regular.interactive()
        }

        Menu {
            if showsViewToggles {
                // An observer has no character: only the Other View is left.
                if allowsPrimaryView {
                    ForEach(primaryViews) { view in
                        Toggle(isOn: primaryViewBinding(for: view)) {
                            Label {
                                Text(view.title)
                            } icon: {
                                Image(systemName: view.systemImage)
                            }
                        }
                    }
                }

                Toggle(isOn: otherViewBinding) {
                    Label {
                        Text("Other View", bundle: .module)
                    } icon: {
                        Image(systemName: GameScreenModel.otherViewSystemImage)
                    }
                }

                if isMaster || isSolo {
                    Toggle(isOn: battleRoundBinding) {
                        Label {
                            Text("Battle Round", bundle: .module)
                        } icon: {
                            Image(systemName: Self.battleRoundSystemImage)
                        }
                    }
                }
            }

            if showsSidebarControls {
                if showsViewToggles {
                    Divider()
                }

                Toggle(isOn: sidebarVisibilityBinding) {
                    Label {
                        Text("Sidebar", bundle: .module)
                    } icon: {
                        Image(systemName: "sidebar.right")
                    }
                }

                Button {
                    withAnimation(accessibilityReduceMotion ? nil : .default) {
                        gameScreenModel.toggleSidebarSize()
                    }
                } label: {
                    Label {
                        Text(
                            gameScreenModel.isSidebarEnlarged ? "Reduce Sidebar" : "Enlarge Sidebar",
                            bundle: .module
                        )
                    } icon: {
                        Image(
                            systemName: gameScreenModel.isSidebarEnlarged
                                ? "square.resize.down"
                                : "square.resize.up"
                        )
                    }
                }
                .disabled(!isSidebarVisible)
            }

            if showsPlacementOptions {
                if showsViewToggles || showsSidebarControls {
                    Divider()
                }

                ForEach(GameSidebarPlacement.allCases) { placement in
                    Toggle(isOn: placementBinding(for: placement)) {
                        Label {
                            Text(placement.title)
                        } icon: {
                            Image(systemName: placement.systemImage)
                        }
                    }
                }
            }

            if showsLayoutOptions {
                if showsViewToggles || showsSidebarControls || showsPlacementOptions {
                    Divider()
                }

                ForEach(GameSidebarLayout.allCases) { layout in
                    Toggle(isOn: layoutBinding(for: layout)) {
                        Label {
                            Text(layout.title)
                        } icon: {
                            Image(systemName: layout.systemImage)
                        }
                    }
                    // The horizontal layout stacks two panels in a column: not in the bottom panel.
                    .disabled(layout == .horizontal && gameScreenModel.isBottomSidebar)
                }
            }
        } label: {
            Label {
                Text("Sidebar", bundle: .module)
            } icon: {
                Image(systemName: buttonSystemImage)
                    .symbolVariant(isSidebarVisible && !isLayoutMenu ? .fill : .none)
            }
            .labelStyle(.iconOnly)
        }
        .buttonStyle(.plain)
        .imageScale(.large)
        .padding(8)
        .contentShape(.circle)
        .glassEffect(glass, in: .circle)
        .help(
            isLayoutMenu
                ? Text(gameScreenModel.sidebarLayout.title)
                : Text(
                    isSidebarVisible ? "Hide Sidebar" : "Show Sidebar",
                    bundle: .module
                )
        )
    }

    /// The menu only chooses how the sidebar is arranged (the game master on iPad): its button
    /// shows the layout and has no state of the sidebar being shown.
    private var isLayoutMenu: Bool {
        showsLayoutOptions && !showsSidebarControls && !showsViewToggles
    }

    private static let battleRoundSystemImage = "shield.lefthalf.filled"

    /// The menu button's symbol: the shown view's where the menu has no sidebar switch of its own
    /// (so a closed menu tells what the sidebar shows), else the sidebar's. With nothing shown it
    /// is the first view the menu offers, never the sidebar's.
    private var buttonSystemImage: String {
        // A menu of layouts only (the game master on iPad): the selected layout's symbol.
        if isLayoutMenu {
            return gameScreenModel.sidebarLayout.systemImage
        }
        guard showsSelectedViewIcon else { return "sidebar.right" }
        if isMaster || isSolo, gameScreenModel.showsBattleRoundSidebar { return Self.battleRoundSystemImage }
        if gameScreenModel.showSettingTab != .none { return GameScreenModel.otherViewSystemImage }
        if allowsPrimaryView {
            let shown = primaryViews.first { $0.module == gameScreenModel.showMainTab }
            return (shown ?? primaryViews.first(where: { $0.module == primaryModule }) ?? primaryViews[0]).systemImage
        }
        return GameScreenModel.otherViewSystemImage
    }

    private var primaryViews: [GameSidebarPrimaryView] {
        GameSidebarPrimaryView.views(isMaster: isMaster, isSolo: isSolo)
    }

    /// The module the sidebar brings back when it is shown again: the one the Solo Game showed last.
    private var primaryModule: NetworkModules {
        if isSolo { return gameScreenModel.soloPrimaryModule }
        return isMaster ? .game : .value
    }

    private var isSidebarVisible: Bool {
        gameScreenModel.isInlineSidebarVisible
    }

    private var sidebarVisibilityBinding: Binding<Bool> {
        Binding(
            get: { isSidebarVisible },
            set: { isVisible in
                setSidebarVisible(isVisible)
            }
        )
    }

    /// Only one layout is on at a time: turning the active one off keeps it on.
    private func layoutBinding(for layout: GameSidebarLayout) -> Binding<Bool> {
        Binding(
            get: { gameScreenModel.sidebarLayout == layout },
            set: { isOn in
                guard isOn else { return }
                setLayout(layout)
            }
        )
    }

    /// Only one placement is on at a time: turning the active one off keeps it on.
    private func placementBinding(for placement: GameSidebarPlacement) -> Binding<Bool> {
        Binding(
            get: { gameScreenModel.sidebarPlacement == placement },
            set: { isOn in
                guard isOn else { return }
                setPlacement(placement)
            }
        )
    }

    private func primaryViewBinding(for view: GameSidebarPrimaryView) -> Binding<Bool> {
        Binding(
            get: { gameScreenModel.showMainTab == view.module },
            set: { isOn in
                setPrimaryView(isOn, module: view.module)
            }
        )
    }

    private var otherViewBinding: Binding<Bool> {
        Binding(
            get: { gameScreenModel.showSettingTab == .setting },
            set: { isOn in
                setOtherView(isOn)
            }
        )
    }

    private var battleRoundBinding: Binding<Bool> {
        Binding(
            get: { gameScreenModel.showsBattleRoundSidebar },
            set: { isOn in
                setBattleRound(isOn)
            }
        )
    }

    private func setSidebarVisible(_ isVisible: Bool) {
        gameScreenModel.setSidebarVisible(isVisible, isMaster: isMaster, settings: appSettingsModel)
        withAnimation(accessibilityReduceMotion ? nil : .default) {
            if isVisible {
                gameScreenModel.showSelectedSidebarView(primaryModule: primaryModule, allowsPrimaryView: allowsPrimaryView)
            } else {
                gameScreenModel.hideInlineSidebar()
            }
        }
    }

    private func setPlacement(_ placement: GameSidebarPlacement) {
        gameScreenModel.rememberSidebarPlacement(placement, isMaster: isMaster, settings: appSettingsModel)
        withAnimation(accessibilityReduceMotion ? nil : .default) {
            gameScreenModel.sidebarPlacement = placement
        }
    }

    private func setLayout(_ layout: GameSidebarLayout) {
        appSettingsModel.masterSidebarLayout = layout.rawValue
        withAnimation(accessibilityReduceMotion ? nil : .default) {
            gameScreenModel.sidebarLayout = layout
        }
    }

    private func setPrimaryView(_ isOn: Bool, module: NetworkModules) {
        withAnimation(accessibilityReduceMotion ? nil : .default) {
            gameScreenModel.setSidebarPrimaryView(
                isOn,
                primaryModule: module,
                allowsPrimaryView: allowsPrimaryView
            )
        }
    }

    private func setOtherView(_ isOn: Bool) {
        withAnimation(accessibilityReduceMotion ? nil : .default) {
            gameScreenModel.setSidebarOtherView(isOn)
        }
    }

    private func setBattleRound(_ isOn: Bool) {
        withAnimation(accessibilityReduceMotion ? nil : .default) {
            gameScreenModel.setSidebarBattleRound(isOn)
        }
    }
}

#Preview {
    IOSGameSidebarMenu(isMaster: true, allowsPrimaryView: true)
        .environment(AppSettingsModel())
        .environment(GameScreenModel())
}
#endif
