// @copyright André Trettin

import SwiftUI

public struct ModuleInspectorView: View {
    /// - Parameter itemId: The item the inspector is for. `nil`: the item selected in the module's navigation. A screen that
    ///   shows an item by itself, such as the review of an import, passes it so the selection of the library stays as it is.
    public init(rootController: ItemRootController, itemId: UUID? = nil) {
        self.rootController = rootController
        self.itemId = itemId
    }

    let rootController: ItemRootController
    let itemId: UUID?

    public var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        if let itemId = itemId ?? rootController.navigationModel.selectedItemId, let item = rootController.itemControllable.itemSync(for: itemId) {
            if item.specialCategory {
                LinkItemRootView(root: rootController, type: .inspector, itemSelectionModel: rootController.itemSelectionModel)
            } else if let editorLinkModel = rootController.inspectorEditorLinkModel, !editorLinkModel.firstRow.isEmpty {
                EditorLinkView(root: rootController, model: item, editorLinkModel: editorLinkModel)
            } else {
                ModuleInspectorNoContentView()
            }
        } else {
            ModuleInspectorNoContentView()
        }
    }
}

// MARK: - Extracted subviews (CODE_AUDIT §8.3)

private struct ModuleInspectorNoContentView: View {
    var body: some View {
        ContentUnavailableView {
            Label {
                Text("No Inspector for this item", bundle: .module)
            } icon: {
                Image(systemName: "scope")
            }
        }
    }
}

#Preview {
    ModuleInspectorView(rootController: .fake)
}
