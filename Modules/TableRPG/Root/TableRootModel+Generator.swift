// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

/// A list Table of loot to be made: one entry per line of `entries`, rolling it picks one.
public struct TableLootDraft: Sendable, Equatable {
    public var name: String
    public var description: String
    public var entries: [String]

    public init(name: String, description: String, entries: [String]) {
        self.name = name
        self.description = description
        self.entries = entries
    }
}

/// A folder of Tables the game master can take the loot of a generated adventure from.
public struct TableFolderChoice: Identifiable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    /// How many Tables are in it, those in its folders included.
    public var count: Int
}

/// A Table of the library, as a generator picks one.
public struct TableCandidate: Identifiable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    public var description: String
    public var tags: [String]
    public var isLoot: Bool

    public init(id: UUID, name: String, description: String, tags: [String], isLoot: Bool) {
        self.id = id
        self.name = name
        self.description = description
        self.tags = tags
        self.isLoot = isLoot
    }
}

extension TableRootModel {
    /// Saves the drafts that have entries, in the library also during a game. With a `folderName` they stand together in one
    /// new folder of that name.
    /// - Returns: the ids of the Tables, one for each draft with entries, in their order.
    @MainActor
    public func addLootTables(_ drafts: [TableLootDraft], folderName: String? = nil) -> [UUID] {
        let models = drafts.filter { !$0.entries.isEmpty }.map { draft in
            TableModel(
                id: UUID(), name: draft.name, description: draft.description, tags: [], category: .loot, tableType: .list,
                entries: draft.entries.map { TableEntryModel(id: UUID(), name: $0, content: "") }
            )
        }
        guard !models.isEmpty else { return [] }
        for model in models { itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true) }
        if let folderName {
            let folder = TableModel(id: UUID(), name: folderName, category: .folder, entries: [])
            itemController.replace(model: folder, isInsert: true, forceSave: true)
            for model in models { editController.addItem(itemId: model.id, parentId: folder.id) }
        }
        return models.map(\.id)
    }

    /// Every folder of the library with the number of Tables in it, by name. Empty folders are left out.
    @MainActor
    public func folderChoices() -> [TableFolderChoice] {
        let items = libraryTables()
        let children = Dictionary(grouping: items, by: \.parentId)
        return items.filter { $0.isFolder && !$0.isHidden }.compactMap { folder in
            let total = tables(in: folder.id, children: children).count
            return total > 0 ? TableFolderChoice(id: folder.id, name: folder.name, count: total) : nil
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The Tables in the folders `folderIds` and their folders.
    @MainActor
    public func tableCandidates(inFolders folderIds: Set<UUID>) -> [TableCandidate] {
        let children = Dictionary(grouping: libraryTables(), by: \.parentId)
        var seen: Set<UUID> = []
        return folderIds.sorted { $0.uuidString < $1.uuidString }.flatMap { tables(in: $0, children: children) }
            .filter { seen.insert($0.id).inserted }
            .map { TableCandidate(id: $0.id, name: $0.name, description: $0.description, tags: $0.tags, isLoot: $0.category == .loot) }
    }

    @MainActor
    private func libraryTables() -> [TableModel] {
        itemController.itemDataModel.items.compactMap { itemController.itemSync(for: $0) as? TableModel }
    }

    /// The Tables in a folder and in its folders, by name.
    @MainActor
    private func tables(in folderId: UUID, children: [UUID?: [TableModel]]) -> [TableModel] {
        // `seen`: a merge of two devices can leave folders that contain each other.
        var seen: Set<UUID> = [folderId]
        var open = [folderId]
        var result: [TableModel] = []
        while let id = open.popLast() {
            for child in children[id] ?? [] where seen.insert(child.id).inserted {
                if child.isFolder { open.append(child.id) } else { result.append(child) }
            }
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

#endif
