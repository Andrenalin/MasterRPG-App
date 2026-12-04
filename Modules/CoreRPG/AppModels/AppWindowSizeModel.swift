// @copyright André Trettin

import SwiftUI

public enum AppSizeMode {
    case compact
    case regular
}

public extension View {
    func setAppSizeMode() -> some View {
        modifier(HorizontalSizeViewModifier())
    }
}

struct HorizontalSizeViewModifier: ViewModifier {
    @State private var model: AppWindowSizeModel = AppWindowSizeModel()
    
#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
    
    func body(content: Content) -> some View {
        content
            .environment(model)
#if os(iOS)
            .onChange(of: horizontalSizeClass, initial: true) {
                model.mode = mode
            }
            // A `Bool` transform: the action runs when the window crosses the threshold, not on
            // every point of a live resize.
            .onGeometryChange(for: Bool.self) { proxy in
                proxy.size.width < AppWindowSizeModel.stackNavigationMaxWidth
            } action: { isNarrow in
                model.isNarrowWindow = isNarrow
            }
#endif
    }
    
#if os(iOS)
    var mode: AppSizeMode {
        horizontalSizeClass == .compact ? .compact : .regular
    }
#endif
}

@MainActor @Observable public final class AppWindowSizeModel: Sendable {
    public init() {}

    /// A model with a fixed mode, for a subtree that must behave as that mode whatever the window
    /// size class is (the sidebar stack layout reports `.compact` to its pushed pages).
    /// - Parameter keepsInspector: The subtree still offers the inspector although its mode is
    ///   `.compact` (the sidebar stack layout hosts the inspector beside the stack).
    public init(mode: AppSizeMode, keepsInspector: Bool = false) {
        self.mode = mode
        self.keepsInspector = keepsInspector
    }

    /// Whether the inspector is available even in `.compact` mode.
    public private(set) var keepsInspector = false

#if os(iOS)
    public internal(set) var mode: AppSizeMode = .compact
#else
    public internal(set) var mode: AppSizeMode = .regular
#endif

    /// Windows narrower than this use a stack instead of a split view even at regular width:
    /// the iPhone Duo inner display, small iPads in portrait and half-width Split View.
    public nonisolated static let stackNavigationMaxWidth: CGFloat = 900

    /// Whether the window is narrower than `stackNavigationMaxWidth`; `nil` until it is measured.
    public internal(set) var isNarrowWindow: Bool?

    /// Regular width, but too narrow for sidebar, list and detail side by side: keep the sidebar,
    /// push the detail instead of showing it in a column.
    public var prefersStackNavigation: Bool {
        mode == .regular && isNarrowWindow == true
    }
}
