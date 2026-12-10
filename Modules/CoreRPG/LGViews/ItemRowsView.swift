// @copyright André Trettin

import SwiftUI

struct ItemRowsView: View {
    let root: any ItemRootControllable
    let listController: any FolderListControllable
    let parentModel: (any ItemDataAccessible)?
    let listModel: FolderListModel
    let menuController: ContextMenuMultiController
    var focusedRowId: FocusState<UUID?>.Binding
    /// Deletes the row with this id: swipe to delete on iOS and visionOS 27, see `listRowSwipeDelete`.
    let deleteRow: (UUID) -> Void

    var body: some View {
        if listModel.list.isEmpty && parentModel != nil {
            DropHereView(root: root, addLink: addLink)
        }

        ForEach(listModel.list) { item in
            VStack(spacing: 0) {
                ListRowItemView(
                    root: root,
                    item: item,
                    level: item.level,
                    isSelectionMode: listController.listDisplayModel.isSelectionMode,
                    listController: listController,
                    parentModel: parentModel,
                    listModel: listModel,
                    menuController: menuController,
                    leadingPadding: leadingPadding,
                    focusedRowId: focusedRowId
                )
                .equatable()

                if item.isOpen {
                    Divider().padding(.leading, 8)
                }
            }
            .id(item.id)
            .listRowSwipeDelete(
                isEnabled: !listController.listDisplayModel.isSelectionMode,
                removesFromParent: parentModel != nil
            ) {
                deleteRow(item.id)
            }
        }
    }

    private func addLink(name: String, itemId: UUID, entryId: UUID?) {
        guard let parentModel else { return }
        addDroppedMember(itemId: itemId, to: parentModel.id, root: root, listController: listController)
    }
    
    private var leadingPadding: CGFloat {
        let value = listController.listDisplayModel.isSelectionMode ? 12 : 8
        return CGFloat(valueFor(iOS: value, macOS: 4, tvOS: value, visionOS: value))
    }
}

private extension View {
    /// Swipe to delete a row of the module list. The rows sit in a `LazyVStack`, not in a `List`:
    /// iOS and visionOS 27 swipe them once the scroll view is a `swipeActionsContainer()`
    /// (see `ListView`); before 27 the action has no effect. Other platforms have no swipe.
    /// In a folder's or collection's list the row is removed from it, not deleted.
    func listRowSwipeDelete(isEnabled: Bool, removesFromParent: Bool, action: @escaping () -> Void) -> some View {
#if os(iOS) || os(visionOS)
        modifier(ListRowSwipeDeleteModifier(isEnabled: isEnabled, removesFromParent: removesFromParent, action: action))
#else
        self
#endif
    }
}

#if os(iOS) || os(visionOS)
private struct ListRowSwipeDeleteModifier: ViewModifier {
    let isEnabled: Bool
    let removesFromParent: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        content.swipeActions {
            // Not in selection mode: the checked rows are deleted by the menu there.
            if isEnabled {
                Button(role: .destructive, action: action) {
                    Label {
                        if removesFromParent {
                            Text("Remove", bundle: .module)
                        } else {
                            Text("Delete", bundle: .module)
                        }
                    } icon: {
                        Image(systemName: removesFromParent ? "minus.circle" : "trash")
                    }
                }
            }
        }
    }
}
#endif

private struct DropHereView: View {
    @Environment(\.appTheme) private var theme

    let root: any ItemRootControllable
    let addLink: (String, UUID, UUID?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text("Drop here", bundle: .module)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding()
                .background(
                    theme.background(for: root.configurable.module).gradient,
                    in: .capsule
                )
                .padding()
                .dropDestination(for: root.configurable.module, isEnabled: true, handler: addLink)

            Text("Drag items from the list or the inspector on this drop field to add the item to the folder or collection. After the first item is added you can add more items by dropping it on the existing items in this detail list.", bundle: .module)
                .padding()
                .lineLimit(5)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

#Preview("Item Rows") {
    @Previewable @FocusState var focusedRowId: UUID?
    let fixture = FakeItemRootControllerFixture()
    ItemRowsView(
        root: fixture.root,
        listController: fixture.folderListController,
        parentModel: nil,
        listModel: fixture.folderListController.listModel,
        menuController: ContextMenuMultiController(
            editController: fixture.editController,
            itemController: fixture.itemController,
            listModel: fixture.folderListController.listModel
        ),
        focusedRowId: $focusedRowId,
        deleteRow: { _ in }
    )
}
