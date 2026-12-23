// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG

extension CharacterRootModel {
    /// The extractor for the simple Characters a generator made: they have no values, so the model reads their name, the
    /// description the generator gave them and the story (`story`, the title and hook of the Adventure) they belong to.
    @MainActor
    public func generatedSummaryExtractor(story: String) -> ImportedSummaryExtractor {
        let controller = itemController
        return ImportedSummaryExtractor(
            module: .value,
            itemController: controller,
            editController: editController,
            entriesText: { itemId in
                guard let model = controller.itemSync(for: itemId), !model.name.isEmpty else { return "" }
                return ["\(String(localized: "Character", bundle: .module)): \(model.name)", model.description, story]
                    .filter { !$0.isEmpty }.joined(separator: "\n")
            }
        )
    }
}

/// A folder of Characters the game master can take the creatures of a generated adventure from.
public struct CharacterFolderChoice: Identifiable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    /// How many Characters are in it, those in its folders included.
    public var count: Int
}

extension CharacterRootModel {
    /// Every folder of the library with the number of Characters in it, by name. Empty folders are left out.
    @MainActor
    public func folderChoices() -> [CharacterFolderChoice] {
        let items = itemController.itemDataModel.items.compactMap { itemController.itemSync(for: $0) }
        let children = Dictionary(grouping: items, by: \.parentId)
        func count(in folderId: UUID) -> Int {
            (children[folderId] ?? []).reduce(0) { $0 + ($1.isFolder ? count(in: $1.id) : 1) }
        }
        return items.filter { $0.isFolder && !$0.isHidden }.compactMap { folder in
            let total = count(in: folder.id)
            return total > 0 ? CharacterFolderChoice(id: folder.id, name: folder.name, count: total) : nil
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The Characters in the folders `folderIds` and their folders, as the writer sees them.
    @MainActor
    public func creatureCandidates(inFolders folderIds: Set<UUID>) -> [CreatureCandidate] {
        let items = itemController.itemDataModel.items.compactMap { itemController.itemSync(for: $0) }
        let children = Dictionary(grouping: items, by: \.parentId)
        var result: [CreatureCandidate] = []
        var seen: Set<UUID> = []
        func collect(_ folderId: UUID) {
            for item in children[folderId] ?? [] {
                if item.isFolder {
                    collect(item.id)
                } else if !item.isHidden, !item.specialCategory, seen.insert(item.id).inserted {
                    result.append(CreatureCandidate(
                        id: item.id, name: item.name, kind: Self.kindName(of: item.category), tags: item.tags,
                        summary: Self.summary(of: item.description)
                    ))
                }
            }
        }
        for id in folderIds { collect(id) }
        return result
    }

    private static func kindName(of category: ItemListCategory) -> String {
        switch category {
        case .monster: "monster"
        case .gameMaster: "game master character"
        default: "character"
        }
    }

    private static func summary(of description: String) -> String {
        let flat = description.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(flat.prefix(100))
    }

    /// A folder named `folderName` with a simple Character (name and description, no values) for every creature of
    /// `creatures`, saved in the library also during a game.
    /// - Returns: the id of every Character by the creature's name.
    @MainActor
    public func addGeneratedCreatures(_ creatures: [String: String], folderName: String) -> [String: UUID] {
        let names = creatures.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        guard !names.isEmpty else { return [:] }
        let folder = ValueModel(id: UUID(), name: folderName, category: .folder)
        itemController.replaceImportedModel(model: folder, isInsert: true, forceSave: true)
        var ids: [String: UUID] = [:]
        for name in names {
            let model = ValueModel(id: UUID(), name: name, description: creatures[name] ?? "", category: .monster)
            itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
            editController.addItem(itemId: model.id, parentId: folder.id)
            ids[name] = model.id
        }
        return ids
    }
}

#endif
