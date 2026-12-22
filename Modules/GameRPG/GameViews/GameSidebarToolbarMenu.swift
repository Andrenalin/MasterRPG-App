// @copyright André Trettin

#if os(macOS)
import CoreRPG
import SwiftUI

struct GameSidebarToolbarMenu: View {
    let role: GameToolbarRole

    @Environment(AppSettingsModel.self) private var appSettingsModel
    @Environment(GameScreenModel.self) private var gameScreenModel
    @Environment(ScenesManager.self) private var scenesManager
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        Menu {
            if role == .solo {
                ForEach(GameSidebarPrimaryView.views(isMaster: false, isSolo: true)) { view in
                    Toggle(isOn: soloViewBinding(for: view)) {
                        Label {
                            Text(view.title)
                        } icon: {
                            Image(systemName: view.systemImage)
                        }
                    }
                }
            } else {
                Toggle(isOn: gameSidebarBinding) {
                    Label {
                        Text("Game Sidebar", bundle: .module)
                    } icon: {
                        Image(systemName: NetworkModules.game.icon)
                    }
                }
            }

            Button {
                withAnimation(accessibilityReduceMotion ? nil : .default) {
                    gameScreenModel.toggleSideBarWidth()
                }
            } label: {
                Label {
                    Text(
                        gameScreenModel.isLargeSideBar ? "Reduce Game Sidebar" : "Enlarge Game Sidebar",
                        bundle: .module
                    )
                } icon: {
                    Image(
                        systemName: gameScreenModel.isLargeSideBar
                            ? "square.resize.down"
                            : "square.resize.up"
                    )
                }
            }
            .disabled(!isSidebarVisible)

            Button(action: toggleSideMenuButtons) {
                Label {
                    Text(
                        gameScreenModel.isSideMenuVisible
                            ? "Hide Side Menu Buttons"
                            : "Show Side Menu Buttons",
                        bundle: .module
                    )
                } icon: {
                    Image(systemName: "sidebar.right")
                        .symbolVariant(gameScreenModel.isSideMenuVisible ? .fill : .none)
                }
            }
        } label: {
            Label {
                Text("Game View", bundle: .module)
            } icon: {
                Image(systemName: NetworkModules.game.icon)
                    .symbolVariant(isSidebarVisible ? .fill : .none)
            }
            .labelStyle(.iconOnly)
        }
        .help(Text("Game View Menu", bundle: .module))
    }

    private var inlineModule: NetworkModules {
        role == .master ? .game : .value
    }

    private var windowModule: NetworkModules {
        role == .master ? .adventure : .value
    }

    private var isSidebarVisible: Bool {
        role == .solo ? gameScreenModel.showMainTab != .none : gameScreenModel.showMainTab == inlineModule
    }

    /// A Solo Game's sidebar shows the Character View or the Story View, one at a time.
    private func soloViewBinding(for view: GameSidebarPrimaryView) -> Binding<Bool> {
        Binding(
            get: { gameScreenModel.showMainTab == view.module },
            set: { isVisible in
                if isVisible {
                    // The Character's own window gives way to the inline view, as for a player.
                    let characterWindow = SceneId.viewerId(for: .value)
                    if view.module == .value, scenesManager.getSceneState(for: characterWindow).isPresentedInGameMenu {
                        scenesManager.dismissWindow(characterWindow)
                    }
                }
                withAnimation(accessibilityReduceMotion ? nil : .default) {
                    gameScreenModel.setGameSidebarDisplayMode(
                        isVisible ? .inline : .hidden,
                        inlineModule: view.module,
                        role: role,
                        settings: appSettingsModel
                    )
                }
            }
        )
    }

    private var gameSidebarBinding: Binding<Bool> {
        Binding(
            get: { isSidebarVisible },
            set: { isVisible in
                setGameSidebarVisible(isVisible)
            }
        )
    }

    private func setGameSidebarVisible(_ isVisible: Bool) {
        let nextMode: GameMainTabDisplayMode = isVisible ? .inline : .hidden

        if nextMode == .inline {
            let gameWindowScene = SceneId.viewerId(for: windowModule)
            switch scenesManager.getSceneState(for: gameWindowScene) {
            case .opening, .opened:
                scenesManager.dismissWindow(gameWindowScene)
            case .closing, .closed:
                break
            }
        }

        withAnimation(accessibilityReduceMotion ? nil : .default) {
            gameScreenModel.setGameSidebarDisplayMode(nextMode, inlineModule: inlineModule, role: role, settings: appSettingsModel)
        }
    }

    private func toggleSideMenuButtons() {
        withAnimation(accessibilityReduceMotion ? nil : .default) {
            gameScreenModel.isSideMenuVisible.toggle()
        }
    }
}

#Preview {
    GameSidebarToolbarMenu(role: .master)
        .environment(AppSettingsModel())
        .environment(GameScreenModel())
        .environment(ScenesManager())
}
#endif
