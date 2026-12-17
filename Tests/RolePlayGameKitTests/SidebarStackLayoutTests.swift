// @copyright André Trettin

@testable import CoreRPG
import Testing

@testable import RolePlayGameKit

@MainActor
@Suite("Sidebar stack layout")
struct SidebarStackLayoutTests {
#if os(iOS)
    @Test("Regular width with a narrow window uses the sidebar stack")
    func narrowRegularWindowUsesSidebarStack() {
        #expect(TabRootView.layout(for: .regular, prefersStackNavigation: true) == .sidebarStack)
    }

    @Test("Regular width with a wide window keeps the split view")
    func wideRegularWindowUsesSplit() {
        #expect(TabRootView.layout(for: .regular, prefersStackNavigation: false) == .split)
    }

    @Test("Compact width stays tabbed whatever the window width")
    func compactStaysTabbed() {
        #expect(TabRootView.layout(for: .compact, prefersStackNavigation: true) == .tabbed)
        #expect(TabRootView.layout(for: .compact, prefersStackNavigation: false) == .tabbed)
    }

    @Test("An unmeasured window does not prefer the stack")
    func unmeasuredWindowKeepsSplit() {
        let model = AppWindowSizeModel(mode: .regular)
        #expect(model.isNarrowWindow == nil)
        #expect(!model.prefersStackNavigation)
    }

    @Test("Only a regular width model prefers the stack")
    func prefersStackNeedsRegularWidth() {
        let compact = AppWindowSizeModel(mode: .compact)
        compact.isNarrowWindow = true
        #expect(!compact.prefersStackNavigation)

        let regular = AppWindowSizeModel(mode: .regular)
        regular.isNarrowWindow = true
        #expect(regular.prefersStackNavigation)
    }

    @Test("The stack layout's compact pages keep the inspector, plain compact does not")
    func stackPagesKeepInspector() {
        let navigationModel = AppNavigationModel(appGameStateModel: AppGameStateModel())
        #expect(!navigationModel.canShowInspector(appSizeModel: AppWindowSizeModel(mode: .compact)))
        #expect(navigationModel.canShowInspector(appSizeModel: AppWindowSizeModel(mode: .compact, keepsInspector: true)))
        #expect(navigationModel.canShowInspector(appSizeModel: AppWindowSizeModel(mode: .regular)))
    }
#endif
}
