// @copyright André Trettin

import CoreRPG
import Foundation

/// What a map of a world says about itself, for the Adventure that tells about it.
public struct MapWorldSummary: Sendable, Equatable {
    public struct Place: Sendable, Equatable {
        /// The entry of its room on the map.
        public var id: UUID
        public var name: String
        public var content: String
    }

    public var name: String
    public var description: String
    /// The named rooms of the map: its cities, villages, buildings or rooms. Hex cells are none.
    public var places: [Place]
    /// The language of the map's names; `nil` for a map no generator made.
    public var languageCode: String?
    public var membership: MapWorldMembership?
}

extension MapRootModel {
    /// The record of a map of the library, without the changes of a running game.
    @MainActor
    func storedRecord(of mapId: UUID) -> MapGeneratorRecord? {
        itemController.itemSync(for: mapId, noGame: true)?.generation
    }

    /// Changes the record of a map, also while a game runs: the record is not part of what a game plays with.
    @MainActor
    func updateRecord(of mapId: UUID, _ change: (inout MapGeneratorRecord) -> Void) async {
        _ = await itemControllable.item(for: mapId)
        guard let model = itemController.itemSync(for: mapId, noGame: true)?.copy() else { return }
        var record = model.generation ?? MapGeneratorRecord()
        change(&record)
        guard record != model.generation else { return }
        // Also for a removal: see `MapGeneratorRecord.merged(local:)`.
        record.editedAt = .now
        model.generation = record
        itemController.replace(model: model, isInsert: false, forceSave: true, syncGameMemory: false)
        // The game's copy keeps it too, or the end of the game could bring the old one back.
        itemController.itemSync(for: mapId)?.generation = record
        await itemController.save()
    }

    /// What the Adventure of a world is written from; `nil` for a map that is not in the library.
    @MainActor
    public func worldSummary(of mapId: UUID) async -> MapWorldSummary? {
        _ = await itemControllable.item(for: mapId)
        guard let map = itemController.itemSync(for: mapId, noGame: true) else { return nil }
        let places = map.entries
            .filter { !$0.isHexGrid && !$0.isFill && $0.roomType == .room }
            .compactMap { entry -> MapWorldSummary.Place? in
                let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
                return name.isEmpty ? nil : .init(id: entry.id, name: map.placeTitle(of: entry), content: entry.content)
            }
        return MapWorldSummary(
            name: map.name, description: map.description, places: places, languageCode: map.generation?.language,
            membership: map.generation?.world
        )
    }

    /// Says which world a map belongs to, and which Adventure tells about it.
    @MainActor
    public func setWorldMembership(_ membership: MapWorldMembership, ofMap mapId: UUID) async {
        await updateRecord(of: mapId) { $0.world = membership }
    }

    /// Files maps made or linked from a map of a world in the world's Map folder, and has its Adventure written. Nothing
    /// happens for a map outside a world.
    /// - Parameters:
    ///   - mapIds: the main map first, then those that belong to it, such as the floors of a house.
    ///   - isNew: whether the maps were just made; a map the game master linked stays where they filed it.
    @MainActor
    func addToWorld(_ mapIds: [UUID], openedFrom parentId: UUID, isNew: Bool) async {
        guard let parent = storedRecord(of: parentId)?.world, let mainId = mapIds.first else { return }
        if isNew, let folderId = parent.mapFolderId, await itemControllable.item(for: folderId) != nil {
            for id in mapIds { editController.addItem(itemId: id, parentId: folderId) }
        }
        guard let membership = await worldChronicle?(mainId, parentId) else { return }
        for id in mapIds where storedRecord(of: id)?.world == nil {
            await setWorldMembership(membership, ofMap: id)
        }
    }

    /// Stores which map a spot of `mapId` opens; `nil` forgets it.
    @MainActor
    func setLink(_ target: UUID?, spot: String, on mapId: UUID) async {
        await updateRecord(of: mapId) { record in
            var links = record.links ?? [:]
            links[spot] = target
            record.links = links.isEmpty ? nil : links
        }
    }

    /// Every map of the library the game master can link, by name. Folders are none.
    @MainActor
    func linkableMaps() -> [MapLinkChoice] {
        itemController.itemDataModel.items
            .compactMap { itemController.itemSync(for: $0, noGame: true) }
            .filter { !$0.isFolder && !$0.isHidden }
            .map { MapLinkChoice(id: $0.id, name: $0.name, category: $0.category) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// A map of the list that can be linked to a spot of another one.
struct MapLinkChoice: Identifiable, Equatable {
    var id: UUID
    var name: String
    var category: ItemListCategory
}
