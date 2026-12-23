// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

extension TableRootModel {
    /// A list Table of loot named `name`, one entry per line of `entries`, saved in the library also during a game. Rolling it
    /// picks one entry. With a `folderName` the Table stands in a new folder of that name.
    /// - Returns: the id of the Table; `nil` when `entries` is empty.
    @MainActor
    public func addLootTable(named name: String, description: String, entries: [String], folderName: String? = nil) -> UUID? {
        guard !entries.isEmpty else { return nil }
        let model = TableModel(
            id: UUID(), name: name, description: description, tags: [], category: .loot, tableType: .list,
            entries: entries.map { TableEntryModel(id: UUID(), name: $0, content: "") }
        )
        itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
        if let folderName {
            let folder = TableModel(id: UUID(), name: folderName, category: .folder, entries: [])
            itemController.replace(model: folder, isInsert: true, forceSave: true)
            editController.addItem(itemId: model.id, parentId: folder.id)
        }
        return model.id
    }
}

#endif
