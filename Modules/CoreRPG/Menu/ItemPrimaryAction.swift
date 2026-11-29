// @copyright André Trettin

import SwiftUI

@MainActor
enum ItemPrimaryAction {
    static func canPerform(
        root: any ItemRootControllable,
        itemId: UUID? = nil
    ) -> Bool {
        (itemId ?? root.currentSelectedItemId) != nil
            && (root.viewControllable.hasCustomSpaceAction
                || root.openFileWindowModel.enabled)
    }

    /// Opens the header editor for `itemId` (the shown item when `nil`). The editor and the
    /// detail edit the selected item, so a row's context menu selects its row first.
    /// See CODE_AUDIT_30 §5.5.
    static func editHeader(root: any ItemRootControllable, itemId: UUID? = nil) {
        select(itemId, in: root)
        root.navigationModel.openHeaderEditor = true
    }

    /// Selects `itemId` when another item is shown: the custom space action (Roll, Play) and
    /// the header editor act on the selected item, so a row's context menu acted on the item
    /// shown in the detail instead of its row. See CODE_AUDIT_30 §5.5.
    private static func select(_ itemId: UUID?, in root: any ItemRootControllable) {
        guard let itemId, root.currentSelectedItemId != itemId else { return }
        root.folderListControllable.listModel.set(selectedItemId: itemId)
    }

    static func perform(
        root: any ItemRootControllable,
        scenesManager: ScenesManager,
        itemId: UUID? = nil
    ) {
        guard let selectedItemId = itemId ?? root.currentSelectedItemId else { return }

        if root.viewControllable.hasCustomSpaceAction {
            select(selectedItemId, in: root)
            root.navigationModel.triggerSpaceAction = true
            return
        }

        let fileModel = root.openFileWindowModel
        guard fileModel.enabled else { return }
        fileModel.itemId = selectedItemId
        fileModel.entryId = nil

#if os(visionOS)
        // SpaceRPG has no 2D window on visionOS — route straight to its
        // ImmersiveSpace instead of the generic windowed viewer below.
        if root.configurable.module == .space {
            Task { await scenesManager.openSpaceViewer(selection: ItemSelection(itemId: selectedItemId, entryId: nil)) }
            return
        }
#endif
#if os(macOS) || os(visionOS)
        if let windowId = fileModel.windowId {
            scenesManager.openWindow(
                SceneId(rawValue: windowId),
                selection: WindowItemSelection(itemId: selectedItemId)
            )
            return
        }
#endif
        withAnimation {
            fileModel.showItem.toggle()
        }
    }
}
