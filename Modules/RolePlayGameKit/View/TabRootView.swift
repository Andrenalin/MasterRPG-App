// @copyright André Trettin

import CoreRPG
import SwiftUI

struct TabRootView: View {
    let appModel: AppModel

    @Environment(AppWindowSizeModel.self) private var appSizeModel

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        layout
            .onAppear {
                appModel.isCompactGameWindow = appSizeModel.mode == .compact
            }
            .onChange(of: appSizeModel.mode) { _, newValue in
                appModel.isCompactGameWindow = newValue == .compact
            }
            .onChange(of: layout) { oldValue, newValue in
                // Only a real layout swap (iPhone/iPad tabbed ↔ split ↔ sidebar stack) loses the
                // route. On Mac and visionOS the layout stays, and re-navigating popped a pushed
                // detail. See CODE_AUDIT_Since_3.0.1 §5.16.
                if oldValue != newValue {
                    appModel.rememberRouteForLayoutChange()
                }
            }
            .task(id: appModel.layoutRestoreTarget) {
                guard appModel.layoutRestoreTarget != nil else { return }
                try? await Task.sleep(for: NavigationTiming.layoutChangeSettleDelay)
                guard !Task.isCancelled else { return }
                // The sidebar stack layout is regular width: it has a tab per module.
                appModel.restoreRouteAfterLayoutChange(isCompact: appSizeModel.mode == .compact)
            }
    }

    private var layout: AppNavigationRouteType {
        Self.layout(for: appSizeModel.mode, prefersStackNavigation: appSizeModel.prefersStackNavigation)
    }

    static func layout(for mode: AppSizeMode, prefersStackNavigation: Bool = false) -> AppNavigationRouteType {
#if os(iOS)
        if mode == .compact { return .tabbed }
        return prefersStackNavigation ? .sidebarStack : .split
#elseif os(macOS)
        .tabbedSplit
#elseif os(tvOS)
        .tabbed
#else
        .split
#endif
    }
}

#Preview {
    TabRootView(appModel: .preview)
        .environment(AppWindowSizeModel())
}
