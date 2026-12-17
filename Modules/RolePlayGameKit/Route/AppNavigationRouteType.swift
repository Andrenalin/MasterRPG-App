// @copyright André Trettin

import CoreRPG
import SwiftUI

public enum AppNavigationRouteType: Int, Codable {
    case tabbed
    case split
    case visionSplit
    case tabbedSplit
    /// The sidebar of `split`, but every tab pushes its detail like the iPhone layout does. For
    /// regular-width windows that are too narrow for three columns (iPhone Duo, small iPads).
    case sidebarStack
}

extension AppNavigationRouteType: NavigationDestination {
    public var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        
        switch self {
        case .tabbed:
            TabbedNavigation()
        case .split:
#if os(tvOS)
            EmptyView()
#elseif os(visionOS)
            SplitEditorNavigation()
#else
            SplitNavigation()
#endif
        case .visionSplit:
            SplitVisionNavigation()
        case .tabbedSplit:
            TabbedSplitNavigation()
        case .sidebarStack:
#if os(iOS)
            SplitNavigation(usesStack: true)
#else
            EmptyView()
#endif
        }
    }
}
