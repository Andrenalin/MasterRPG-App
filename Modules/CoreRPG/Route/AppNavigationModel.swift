// @copyright André Trettin

import SwiftUI

@MainActor @Observable public final class AppNavigationModel {
#if os(macOS)
    public init(appGameStateModel: AppGameStateModel) {
        self.appGameStateModel = appGameStateModel
    }
#else
    public init(appGameStateModel: AppGameStateModel) {
        self.appGameStateModel = appGameStateModel
    }
    
    public func reset(sceneDelegate: AppWindowSceneModel) {
        self.sceneModel = sceneDelegate
    }
    
    public var sceneModel: AppWindowSceneModel?
#endif
    
    let appGameStateModel: AppGameStateModel
    
    public var initialRouteType: AppInitialRouteType = .initializing
    public var modeRouteType: AppModeRouteType {
        appGameStateModel.isGameRunning ? .game : AppNavigationModel.defaultMode
    }
    
#if os(iOS)
    static private let defaultMode = AppModeRouteType.editor
#elseif os(visionOS)
    static private let defaultMode = AppModeRouteType.gameVisionSetup
#else
    static private let defaultMode = AppModeRouteType.gameSetup
#endif
    
    /// Whether the system inspector beside the split view is in use. Off: the inspector is the
    /// panel in each module's detail view (`DetailInspectorViewModifier`). The system inspector's
    /// code stays, so it can be switched back on.
    public static let usesSystemInspector = false

    /// Whether the system inspector beside the split view can show: never while
    /// `usesSystemInspector` is off.
    public func canShowSystemInspector(appSizeModel: AppWindowSizeModel) -> Bool {
        Self.usesSystemInspector && canShowInspector(appSizeModel: appSizeModel)
    }

    /// Whether the module's inspector, in whichever form, is offered on this platform and window.
    public func canShowInspector(appSizeModel: AppWindowSizeModel) -> Bool {
#if os(macOS)
        true
#elseif os(iOS)
        appSizeModel.mode == .regular || appSizeModel.keepsInspector
#else
        false
#endif
    }
}

#if !os(macOS)
public protocol AppWindowSceneModel {
    var windowScene: UIWindowScene? { get }
}
#endif
