// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI
import TipKit

struct SplitNavigation: View {
    @Environment(AppModel.self) private var appModel
    @Environment(ScenesManager.self) private var scenesManager

    private let restoresState: Bool
    private let usesStack: Bool

    @State private var column: NavigationSplitViewVisibility = .all
    @State private var preferredCompactColumn: NavigationSplitViewColumn = .content

    /// - Parameter usesStack: Every tab pushes its detail in a navigation stack, like the iPhone
    ///   layout, instead of showing it in a split view's detail column. The sidebar stays.
    init(restoresState: Bool = true, usesStack: Bool = false) {
        self.restoresState = restoresState
        self.usesStack = usesStack
    }

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()

        @Bindable var appModel = appModel

        SplitNavigationAllTabsView(column: $column, preferredCompactColumn: $preferredCompactColumn, usesStack: usesStack)
            .applyIf(restoresState) {
                $0.modifier(SplitNavigationRestorationModifier(appModel: appModel))
            }
            .focusedSceneValue(\.selectedModule, $appModel.menuSelectedModule)
            .onNavigationReceive(assign: $appModel.selectedModule, delay: NavigationTiming.tabSwitchMountDelay)
#if os(macOS)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        scenesManager.openWindow(.editor)
                        MasterRPGTips.recordWindowOpened()
                    } label: {
                        Label {
                            Text("Open Editor Window", bundle: .module)
                        } icon: {
                            Image(systemName: NetworkModules.editor.icon)
                        }
                    }
                    .popoverTip(MasterRPGTips.openAnotherWindow)
                }
            }
#endif
    }
}

#Preview {
    let appModel = AppModel.previewWithoutDatabase

    SplitNavigation(restoresState: false)
        .environment(appModel)
        .environment(appModel.appNavigationModel)
        .environment(AppWindowSizeModel())
}

private struct SplitNavigationRestorationModifier: ViewModifier {
    @AppStorage("MasterRPGCustomization") private var customization: TabViewCustomization
    @SceneStorage(RootRoute.sceneStorageKey) private var storedTab: RootRoute = RootRoute.defaultRoute

    let appModel: AppModel

    func body(content: Content) -> some View {
        @Bindable var appModel = appModel

        content
            .tabViewCustomization($customization)
            .syncOptionalState(
                source: $storedTab,
                destination: $appModel.selectedModule
            ) { newValue in
                if appModel.menuSelectedModule != newValue.module {
                    appModel.menuSelectedModule = newValue.module
                }
            }
    }
}

private struct SplitNavigationAllTabsView: View {
    @Environment(AppModel.self) private var appModel

    @Binding var column: NavigationSplitViewVisibility
    @Binding var preferredCompactColumn: NavigationSplitViewColumn
    let usesStack: Bool

    var body: some View {
        @Bindable var appModel = appModel

        TabView(selection: $appModel.selectedModule) {
            pageTab(for: .game)
                .customizationID("Tab.\(NetworkModules.game.token)")
#if !os(macOS)
                .customizationBehavior(.disabled, for: .sidebar, .tabBar)
#endif

            TabSection {
                pageTab(for: .search)
                    .customizationID("Tab.\(NetworkModules.search.token)")
            } header: {
                Text("Special", bundle: .module)
            }
            .customizationID("Tab.Special")
            .defaultVisibility(.hidden, for: .tabBar)

            TabSection {
                pageTab(for: .adventures)
                    .customizationID("Tab.\(NetworkModules.adventure.token)")
                pageTab(for: .values)
                    .customizationID("Tab.\(NetworkModules.value.token)")
                pageTab(for: .maps)
                    .customizationID("Tab.\(NetworkModules.map.token)")
                pageTab(for: .weathers)
                    .customizationID("Tab.\(NetworkModules.weather.token)")
            } header: {
                Text("Library", bundle: .module)
            }
            .customizationID("Tab.Library")
            .defaultVisibility(.hidden, for: .tabBar)


            TabSection {
                pageTab(for: .rules)
                    .customizationID("Tab.\(NetworkModules.rule.token)")
                pageTab(for: .pdfs)
                    .customizationID("Tab.\(NetworkModules.pdf.token)")
                pageTab(for: .tables)
                    .customizationID("Tab.\(NetworkModules.table.token)")
            } header: {
                Text("References", bundle: .module)
            }
            .customizationID("Tab.References")
            .defaultVisibility(.hidden, for: .tabBar)

            TabSection {
                pageTab(for: .audios)
                    .customizationID("Tab.\(NetworkModules.audio.token)")
                pageTab(for: .dice)
                    .customizationID("Tab.\(NetworkModules.dice.token)")
                pageTab(for: .photos)
                    .customizationID("Tab.\(NetworkModules.photo.token)")
                pageTab(for: .space)
                    .customizationID("Tab.\(NetworkModules.space.token)")
            } header: {
                Text("Material", bundle: .module)
            }
            .customizationID("Tab.Material")
            .defaultVisibility(.hidden, for: .tabBar)

            TabSection {
                pageTab(for: .settings)
                    .customizationID("Tab.\(NetworkModules.setting.token)")
            } header: {
                Text("Setting", bundle: .module)
            }
            .customizationID("Tab.Util")

        }
        .tabViewStyle(.sidebarAdaptable)
        .defaultTabBarPlacementAll(.sidebar)
    }

    private func pageTab(for tab: RootRoute) -> some TabContent<RootRoute?> {
        Tab(value: tab, role: tab.tabRole) {
            SplitNavigationPageView(tab: tab, column: $column, preferredCompactColumn: $preferredCompactColumn, usesStack: usesStack, appModel: appModel)
                .moduleTint(tab.module)
                .environment(appModel.itemRootController(for: tab.module))
        } label: {
            ModuleTabLabel(route: tab)
        }
    }
}

/// The page of one tab in the stack layout: the module's navigation stack with the inspector beside
/// it. The inspector hangs around the stack, not on a pushed screen, and sits outside the compact
/// size model so its content sees the real window.
private struct SplitNavigationStackPageView: View {
    let tab: RootRoute
    let appModel: AppModel

    @Environment(AppWindowSizeModel.self) private var appWindowSizeModel
    @Environment(AppNavigationModel.self) private var appNavigationModel
    @State private var compactSizeModel = AppWindowSizeModel(mode: .compact, keepsInspector: true)
    @State private var fallbackNavigationModel = ModuleNavigationModel()

    var body: some View {
        let controller = appModel.itemRootController(for: tab.module)
        @Bindable var model = controller?.navigationModel ?? fallbackNavigationModel
        let canShow = appNavigationModel.canShowSystemInspector(appSizeModel: appWindowSizeModel)
        let inspectorBinding = Binding(
            get: { canShow && model.showInspector },
            set: { if canShow { model.showInspector = $0 } }
        )

        ManagedNavigationStack(name: tab.title) { _ in
            tab
        }
        .environment(compactSizeModel)
        // Beside the stack, not in it, and outside the compact size model: the panel sees the real window.
        .detailInspectorPanel(root: controller)
        .inspectorAll(isPresented: inspectorBinding) {
            if canShow && model.showInspector {
                AppInspectorView(module: tab.module)
            }
        }
    }
}

/// The page of one tab: a split view with a detail column for the modules that have one, the
/// module's own navigation stack for the others. With `usesStack` the modules with a detail push it
/// in a stack of their own; the pages see a compact size model, which is what makes the lists push
/// instead of selecting into a detail column.
private struct SplitNavigationPageView: View {
    let tab: RootRoute
    @Binding var column: NavigationSplitViewVisibility
    @Binding var preferredCompactColumn: NavigationSplitViewColumn
    let usesStack: Bool
    let appModel: AppModel

    var body: some View {
        if tab.hasDetailView && usesStack {
            SplitNavigationStackPageView(tab: tab, appModel: appModel)
        } else if tab.hasDetailView {
            SplitWithDetailView(
                tab: tab,
                column: $column,
                preferredCompactColumn: $preferredCompactColumn,
                appModel: appModel
            )
        } else {
            ManagedPresentationView(name: tab.title) {
                tab
            }
        }
    }
}

#endif
