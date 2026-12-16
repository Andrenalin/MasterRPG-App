// @copyright André Trettin

import SwiftUI

extension View {
    /// The toolbar button that shows and hides the module's inspector panel. The panel itself is
    /// not part of the detail: it hangs beside the detail's navigation stack
    /// (`detailInspectorPanel(root:)`), because the inspector has a navigation stack of its own
    /// and a stack nested in another stack's root does not work.
    public func detailInspectorModifier(root: any ItemRootControllable) -> some View {
        modifier(DetailInspectorViewModifier(root: root))
    }
}

struct DetailInspectorViewModifier: ViewModifier {
    let root: any ItemRootControllable

    @Environment(AppWindowSizeModel.self) private var appWindowSizeModel
    @Environment(AppNavigationModel.self) private var appNavigationModel

    func body(content: Content) -> some View {
        content
            .toolbar {
                if appNavigationModel.canShowInspector(appSizeModel: appWindowSizeModel) {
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
