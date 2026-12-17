// @copyright André Trettin

import CoreRPG
import Foundation
import SwiftUI
import os.log

struct LinkController: Sendable {
    let itemController: ItemController

    public var itemControllable: any ItemControllable { itemController }
}

extension LinkController: LinkControllable {
    @MainActor
    public func toggleTextLink(linkNumber: Int, itemId: UUID, entryId: UUID?, command: String?, in text: String, shareResult: ShareValueResult?, toggler: ((UUID, NetworkModules) async -> Void)?, editAction: ((ItemRowModel) -> Bool)?) -> String {
        if let command {
            if let handled = standardCommand(linkNumber: linkNumber, itemId: itemId, entryId: entryId, command: command, in: text, toggler: toggler) {
                return handled
            }
            // Share is no link action of a photo: the link of a sheet shows the inline photo
            // (`SheetController`), which shares.
            return text
        } else {
            // The toggler runs on every tap of an item link (it opens and closes the inline
            // photo), so there is no Show to tap. An entry link does not toggle by itself and
            // keeps its Show, as a Pdf entry does.
            let item = itemController.itemOrEmpty(for: itemId)
            let showAction = (toggler != nil && entryId != nil) ? "\(specialLink(linkType: .show, linkNumber: linkNumber, itemId: itemId, entryId: entryId))" : ""
            let removeAction = autoToggleAndRemoveAction(linkNumber: linkNumber, itemId: itemId, entryId: entryId, toggler: toggler, editAction: editAction)
            let url = generateLink(linkNumber: linkNumber, itemId: itemId, entryId: entryId)
            return text.toggleLink(url: url, with: "\(showAction) \(item.description)\(removeAction)")
        }
    }

    @MainActor public func repairLinks(_ links: [LinkReplaceModel], in content: String) -> String {
        repairingOwnModuleLinks(links, in: content)
    }

    @MainActor public func validateLinks(on itemId: UUID) {
        repairItemLinks(itemId: itemId, as: PhotoModel.self) { inspectedItem in
            let replacedItem = inspectedItem.copy()
            // Entries are single-child references (`PhotoEntryModel`) with no free-text `content`
            // of their own to repair — only the item's own `description` can embed a link.
            replacedItem.description = repairLinks(LinkReplaceController.links(for: inspectedItem.description), in: inspectedItem.description)
            return replacedItem
        }
    }
}
