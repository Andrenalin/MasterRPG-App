// @copyright André Trettin

import SwiftUI

extension View {
    public func detailInspectorModifier(root: any ItemRootControllable) -> some View {
        modifier(DetailInspectorViewModifier(root: root))
    }
}

struct DetailInspectorViewModifier: ViewModifier {
    let root: any ItemRootControllable

    @Environment(AppWindowSizeModel.self) private var appWindowSizeModel
    @Environment(AppNavigationModel.self) private var appNavigationModel
    @State private var containerWidth: CGFloat = 0

    func body(content: Content) -> some View {
        let canShow = appNavigationModel.canShowInspector(appSizeModel: appWindowSizeModel)
        content
#if !os(tvOS)
            // The slide-in panel of the game, in the detail view: it sits on the trailing edge and
            // the content gives it room instead of lying under it. The first version has no other
            // edge.
            .safeAreaInset(edge: .trailing, spacing: 0) {
                if canShow {
                    DetailInspectorPanelView(root: root.rootController, containerWidth: containerWidth)
                }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                containerWidth = width
            }
#if os(iOS)
            // The inspector's own navigation stack hides its navigation bar, and that preference
            // reaches the bar of the stack the panel hangs in: without this the detail would lose
            // its toolbar, with the button that closes the panel, while the panel is open.
            .toolbarVisibility(canShow ? .visible : .automatic, for: .navigationBar)
#endif
#endif
            .toolbar {
                if canShow {
                    ToolbarItemGroup(placement: .secondaryActionAll) {
                        DetailInspectorViewModifierInspectorButtonView(root: root)
                    }
                }
            }
    }
}

// MARK: - Extracted subviews (CODE_AUDIT §8.3)

private struct DetailInspectorViewModifierInspectorButtonView: View {
    let root: any ItemRootControllable

    var body: some View {
        Button {
            withAnimation { root.navigationModel.showInspector.toggle() }
        } label: {
            Label {
                Text("Inspector", bundle: .module)
            } icon: {
                Image(systemName: "scope")
            }
        }
    }
}

#if !os(tvOS)
/// The inspector panel of one module's detail view: the module's inspector on the game's material
/// card, with a handle on the leading edge that resizes it. Slides in and out with the module's
/// `showInspector`, which is also what the toolbar button toggles.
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
