// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

extension TableRootModel {
    /// A list Table of loot named `name`, one entry per line of `entries`, saved in the library also during a game. Rolling it
    /// picks one entry.
    /// - Returns: the id of the Table; `nil` when `entries` is empty.
    @MainActor
    public func addLootTable(named name: String, description: String, entries: [String]) -> UUID? {
        guard !entries.isEmpty else { return nil }
        let model = TableModel(
            id: UUID(), name: name, description: description, tags: [], category: .loot, tableType: .list,
            entries: entries.map { TableEntryModel(id: UUID(), name: $0, content: "") }
        )
        itemController.replace(model: model, isInsert: true, forceSave: true)
        return model.id
    }
}

#endif
