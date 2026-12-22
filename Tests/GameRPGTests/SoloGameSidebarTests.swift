// @copyright André Trettin

#if canImport(Testing)
@testable import CoreRPG
import Foundation
import Testing

@testable import GameRPG

/// The sidebar of a Solo Game: the host plays on the player screen, with the Story View next to the Character View.
@MainActor
@Suite("Solo Game sidebar")
struct SoloGameSidebarTests {
    @Test("A Solo Game offers the Character View and the Story View, the others one view")
    func offeredViews() {
        #expect(GameSidebarPrimaryView.views(isMaster: false, isSolo: true).map(\.module) == [.value, .game])
        #expect(GameSidebarPrimaryView.views(isMaster: false, isSolo: false).map(\.module) == [.value])
        #expect(GameSidebarPrimaryView.views(isMaster: true, isSolo: false).map(\.module) == [.game])
    }

    @Test("The Story View opens the sidebar on the story")
    func storyViewOpensSidebar() {
        let model = GameScreenModel()

        model.showStoryView()

        #expect(model.showMainTab == .game)
        #expect(model.showMainTabIOS)
        #expect(model.isInlineSidebarVisible)
    }

    @Test("The Story View replaces the Other View and the Battle Round")
    func storyViewReplacesOtherPanels() {
        let model = GameScreenModel()
        model.showsBattleRoundSidebar = true

        model.showStoryView()

        #expect(!model.showsBattleRoundSidebar)
        #expect(model.showSettingTab == .none)
    }

    @Test("The sidebar remembers whether the Story View or the Character View was shown last")
    func remembersLastPrimaryView() {
        let model = GameScreenModel()

        model.showMainTab = .value
        #expect(model.soloPrimaryModule == .value)

        model.showMainTab = .game
        #expect(model.soloPrimaryModule == .game)

        // Hiding the sidebar does not forget it, so showing it again brings the same view back.
        model.showMainTab = .none
        #expect(model.soloPrimaryModule == .game)
    }

    @Test("Showing the Character View after the Story View switches the view, not the sidebar")
    func switchingViews() {
        let model = GameScreenModel()
        model.showStoryView()

        model.setSidebarPrimaryView(true, primaryModule: .value, allowsPrimaryView: true)

        #expect(model.showMainTab == .value)
        #expect(model.isInlineSidebarVisible)
    }
}
#endif
