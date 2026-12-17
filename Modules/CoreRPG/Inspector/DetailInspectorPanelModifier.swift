// @copyright André Trettin

import SwiftUI

extension View {
    /// Puts the module's inspector panel beside this view, on the trailing edge, and gives it the
    /// room: this view gets narrower while the panel is shown. Apply it to the whole split view
    /// (or the navigation stack of a stack layout), never inside a column or a stack: the
    /// inspector has a navigation stack of its own, and a stack in another stack's column takes
    /// over that column's pushes and pops, so a folder opened in the inspector replaced the
    /// detail and the navigation broke.
    ///
    /// The panel shows with the module's `showInspector`, which the toolbar button of
    /// `detailInspectorModifier(root:)` toggles. The first version has no other edge.
    ///
    /// - Parameter root: The module's root controller; without one there is no panel.
    public func detailInspectorPanel(root: ItemRootController?) -> some View {
#if os(tvOS)
        self
#else
        modifier(DetailInspectorPanelModifier(root: root))
#endif
    }
}

#if !os(tvOS)
private struct DetailInspectorPanelModifier: ViewModifier {
    let root: ItemRootController?

    @Environment(AppWindowSizeModel.self) private var appWindowSizeModel
    @Environment(AppNavigationModel.self) private var appNavigationModel
    @State private var containerWidth: CGFloat = 0

    func body(content: Content) -> some View {
        HStack(spacing: 0) {
            content
            if let root, appNavigationModel.canShowInspector(appSizeModel: appWindowSizeModel) {
                DetailInspectorPanelView(root: root, containerWidth: containerWidth)
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            containerWidth = width
        }
    }
}

/// The inspector panel of one module's detail view: the module's inspector on a material card,
/// with a handle on the leading edge that resizes it. Slides in and out with the module's
/// `showInspector`.
private struct DetailInspectorPanelView: View {
    let root: ItemRootController
    let containerWidth: CGFloat

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    /// The gap above the first module picker, as between the stacked pickers in the game.
    private static let topMargin: CGFloat = 8

    private static let shape = UnevenRoundedRectangle(
        topLeadingRadius: ResolvedAppTheme.panelCornerRadius,
        bottomLeadingRadius: ResolvedAppTheme.panelCornerRadius,
        bottomTrailingRadius: 0,
        topTrailingRadius: 0
    )

    var body: some View {
        let model = root.navigationModel
        let width = InspectorPanelSizing.width(stored: model.inspectorWidth, containerWidth: containerWidth)
        ZStack(alignment: .trailing) {
            if model.showInspector {
                ModuleInspectorView(rootController: root)
                    .padding(.top, Self.topMargin)
                    // Clear of the handle that lies along the leading edge.
                    .padding(.leading, PanelResizeHandle.edgeReservation)
                    .frame(width: width)
                    .frame(maxHeight: .infinity)
                    .clipShape(Self.shape)
                    .background(.ultraThinMaterial, in: Self.shape)
                    .overlay(alignment: .leading) {
                        PanelResizeHandle(
                            axis: .horizontal,
                            value: width,
                            direction: -1,
                            onChange: { model.inspectorWidth = InspectorPanelSizing.clamped($0, containerWidth: containerWidth) },
                            onReset: { model.inspectorWidth = nil }
                        )
                    }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(accessibilityReduceMotion ? nil : .bouncy, value: model.showInspector)
    }
}
#endif
