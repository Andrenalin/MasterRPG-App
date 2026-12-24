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
        // `seen`: a merge of two devices can leave folders that contain each other.
        func count(in folderId: UUID, seen: inout Set<UUID>) -> Int {
            guard seen.insert(folderId).inserted else { return 0 }
            return (children[folderId] ?? []).reduce(0) { $0 + ($1.isFolder ? count(in: $1.id, seen: &seen) : 1) }
        }
        return items.filter { $0.isFolder && !$0.isHidden }.compactMap { folder in
            var seen: Set<UUID> = []
            let total = count(in: folder.id, seen: &seen)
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
        var seenFolders: Set<UUID> = []
        func collect(_ folderId: UUID) {
            guard seenFolders.insert(folderId).inserted else { return }
            for item in children[folderId] ?? [] {
                if item.isFolder {
                    collect(item.id)
                } else if !item.isHidden, !item.specialCategory, seen.insert(item.id).inserted {
                    result.append(CreatureCandidate(
                        id: item.id, name: item.name, kind: Self.kindName(of: item.category), tags: item.tags,
                        summary: Self.summary(of: item.description),
                        level: item.level == ValueModel.defaultLevel ? nil : item.level
                    ))
                }
            }
        }
        for id in folderIds { collect(id) }
        return result
    }

    /// The monsters and game master Characters of the library that have one of `names`, by the name asked for.
    @MainActor
    public func monsterIds(named names: [String]) -> [String: UUID] {
        guard !names.isEmpty else { return [:] }
        let items = itemController.itemDataModel.items.compactMap { itemController.itemSync(for: $0) }
            .filter { !$0.isFolder && !$0.isHidden && ($0.category == .monster || $0.category == .gameMaster) }
        var ids: [String: UUID] = [:]
        for name in names {
            ids[name] = items.first { $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }?.id
        }
        return ids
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
    /// - Parameters:
    ///   - levels: The level of each creature by name; a creature without one gets level 1.
    ///   - filing: Characters made already (from the Rules) that go into the same folder.
    @MainActor
    public func addGeneratedCreatures(
        _ creatures: [String: String], folderName: String, levels: [String: Int] = [:], filing: [UUID] = []
    ) -> [String: UUID] {
        let names = creatures.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        guard !names.isEmpty || !filing.isEmpty else { return [:] }
        let folder = ValueModel(id: UUID(), name: folderName, category: .folder)
        itemController.replaceImportedModel(model: folder, isInsert: true, forceSave: true)
        var ids: [String: UUID] = [:]
        for name in names {
            let model = ValueModel(
                id: UUID(), name: name, description: creatures[name] ?? "", category: .monster,
                level: levels[name] ?? ValueModel.defaultLevel
            )
            itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
            editController.addItem(itemId: model.id, parentId: folder.id)
            ids[name] = model.id
        }
        for id in filing { editController.addItem(itemId: id, parentId: folder.id) }
        return ids
    }
}

#endif
