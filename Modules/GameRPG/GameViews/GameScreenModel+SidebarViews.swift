// @copyright André Trettin

import CoreRPG
import Foundation

/// A view the first sidebar slot can show, with the button or menu item that switches to it.
struct GameSidebarPrimaryView: Identifiable {
    let module: NetworkModules
    let title: LocalizedStringResource
    let systemImage: String
    /// The module whose tint the switch takes when it is on.
    let tintModule: NetworkModules

    var id: NetworkModules { module }

    static let adventure = GameSidebarPrimaryView(
        module: .game, title: LocalizedStringResource("Game View", bundle: .module), systemImage: NetworkModules.game.icon, tintModule: .game
    )
    static let character = GameSidebarPrimaryView(
        module: .value, title: LocalizedStringResource("Character View", bundle: .module), systemImage: NetworkModules.value.icon, tintModule: .value
    )
    /// The step of a Solo Game's story. It is shown with the `.game` module of the slot, as the master's Adventure is.
    static let story = GameSidebarPrimaryView(
        module: .game, title: LocalizedStringResource("Story View", bundle: .module), systemImage: "book.closed", tintModule: .game
    )

    /// What the slot offers: the Adventure for the game master, the Character for a player, the Character and the Story in a Solo Game.
    static func views(isMaster: Bool, isSolo: Bool) -> [GameSidebarPrimaryView] {
        if isSolo { return [.character, .story] }
        return [isMaster ? .adventure : .character]
    }
}

/// The iOS sidebar content switches (primary view, other view, battle round), shared by the
/// compact sidebar menu and the regular-width button column. Callers wrap them in `withAnimation`.
extension GameScreenModel {
    /// Opens the sidebar on the Story View of a Solo Game.
    func showStoryView() {
        iOSSidebarShowsPrimaryView = true
        showMainTabIOS = true
#if os(macOS)
        gameMainTabDisplayMode = .inline
#endif
        showMainTab = .game
    }

    func setSidebarPrimaryView(_ isOn: Bool, primaryModule: NetworkModules, allowsPrimaryView: Bool) {
        guard allowsPrimaryView else { return }
        if isSplitSidebar {
            // The Game View is the split's first slot: off hides the whole sidebar.
            showMainTab = isOn ? primaryModule : .none
            showMainTabIOS = isInlineSidebarVisible
            return
        }
        iOSSidebarShowsPrimaryView = isOn
        showMainTab = isOn ? primaryModule : .none
        showMainTabIOS = isInlineSidebarVisible
    }

    func setSidebarOtherView(_ isOn: Bool) {
        if isSplitSidebar {
            // The split's second slot switches between Other View and Battle Round.
            guard isOn else { return }
            showSettingTab = .setting
            showMainTabIOS = isInlineSidebarVisible
            return
        }
        iOSSidebarShowsPrimaryView = !isOn
        showSettingTab = isOn ? .setting : .none
        showMainTabIOS = isInlineSidebarVisible
    }

    func setSidebarBattleRound(_ isOn: Bool) {
        if isSplitSidebar {
            guard isOn else { return }
            showsBattleRoundSidebar = true
            showMainTabIOS = isInlineSidebarVisible
            return
        }
        showsBattleRoundSidebar = isOn
        showMainTabIOS = isInlineSidebarVisible
    }

    // MARK: - Sidebar menu
    // Out of `IOSGameSidebarMenu` so they can be tested. See CODE_AUDIT_30 §8.2.

    /// Shows or hides the sidebar and remembers the choice for the role. `showContent` (the
    /// part to animate) shows the selected view or hides the inline sidebar.
    func setSidebarVisible(_ isVisible: Bool, isMaster: Bool, settings: AppSettingsModel) {
        showMainTabIOS = isVisible
        if isMaster {
            settings.autoShowMasterMainTab = isVisible
        } else {
            settings.autoShowPlayerMainTab = isVisible
        }
    }

    /// The content of a sidebar that was just shown: both slots of a split, else the view the
    /// person chose last.
    func showSelectedSidebarView(primaryModule: NetworkModules, allowsPrimaryView: Bool) {
        if isSplitSidebar {
            showMainTab = primaryModule
        } else if allowsPrimaryView && iOSSidebarShowsPrimaryView {
            showSettingTab = .none
            showMainTab = primaryModule
        } else {
            showMainTab = .none
            showSettingTab = .setting
        }
    }

#if os(macOS)
    /// The macOS game sidebar shown inline or hidden, remembered for the role. The caller
    /// closes the game window first and animates the call. See CODE_AUDIT_30 §8.2.
    func setGameSidebarDisplayMode(_ mode: GameMainTabDisplayMode, inlineModule: NetworkModules, role: GameToolbarRole, settings: AppSettingsModel) {
        showMainTab = mode == .inline ? inlineModule : .none
        gameMainTabDisplayMode = mode
        switch role {
        case .master:
            settings.masterMainTabDisplayMode = mode.rawValue
        case .player:
            settings.playerMainTabDisplayMode = mode.rawValue
        case .solo:
            // Every Solo Game opens on the Story View: nothing to remember.
            break
        }
    }
#endif

    /// Remembers the placement for the role; the caller animates `sidebarPlacement`.
    func rememberSidebarPlacement(_ placement: GameSidebarPlacement, isMaster: Bool, settings: AppSettingsModel) {
        if isMaster {
            settings.masterSidebarPlacement = placement.rawValue
        } else {
            settings.playerSidebarPlacement = placement.rawValue
        }
    }
}
