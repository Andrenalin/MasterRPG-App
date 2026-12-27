// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import MapRPG

/// The Adventures of a world: an Adventure folder named after it, with one Adventure for every map of the world. Each says
/// what is on its map and links to it, and to the closer maps made from it.
extension AdventureRootModel {
    /// Has the maps made or linked from a map of a world written up.
    @MainActor
    func connectWorldChronicle() {
        mapRoot.worldChronicle = { [weak self] mapId, parentMapId in
            await self?.writeWorldAdventure(ofMap: mapId, openedFrom: parentMapId)
        }
    }

    /// The folder and the Adventure of a new world.
    /// - Returns: how the world's map belongs to it; `nil` when the map is not in the library.
    @MainActor
    func createWorldAdventure(ofMap mapId: UUID, mapFolderId: UUID?) async -> MapWorldMembership? {
        guard let summary = await mapRoot.worldSummary(of: mapId) else { return nil }
        let folder = AdventureModel(id: UUID(), name: summary.name, category: .folder)
        itemController.replaceImportedModel(model: folder, isInsert: true, forceSave: true)
        let adventure = worldAdventure(ofMap: mapId, summary: summary, parent: nil)
        itemController.replaceImportedModel(model: adventure, isInsert: true, forceSave: true)
        editController.addItem(itemId: adventure.id, parentId: folder.id)
        await itemController.save()
        return MapWorldMembership(adventureFolderId: folder.id, mapFolderId: mapFolderId, adventureId: adventure.id)
    }

    /// Writes the Adventure of a map opened from a map of a world, and links it from the Adventure of that map.
    /// - Returns: how the map belongs to the world; `nil` when the map it was opened from is in none.
    @MainActor
    func writeWorldAdventure(ofMap mapId: UUID, openedFrom parentMapId: UUID) async -> MapWorldMembership? {
        guard let parent = await mapRoot.worldSummary(of: parentMapId), let membership = parent.membership,
              let summary = await mapRoot.worldSummary(of: mapId) else { return nil }
        _ = await itemController.item(for: membership.adventureId)
        let parentAdventure = itemController.itemSync(for: membership.adventureId, noGame: true)

        // A map that has its Adventure already keeps it.
        var adventureId = summary.membership?.adventureId
        if let existing = adventureId, await itemController.item(for: existing) == nil { adventureId = nil }
        if adventureId == nil {
            let adventure = worldAdventure(ofMap: mapId, summary: summary, parent: parentAdventure.map { ($0.id, $0.name) })
            itemController.replaceImportedModel(model: adventure, isInsert: true, forceSave: true)
            if await itemController.item(for: membership.adventureFolderId) != nil {
                editController.addItem(itemId: adventure.id, parentId: membership.adventureFolderId)
            }
            adventureId = adventure.id
        }
        guard let adventureId else { return nil }

        if let copy = itemController.itemSync(for: membership.adventureId, noGame: true)?.copy(),
           !copy.entries.contains(where: { $0.content.localizedStandardContains(mapId.uuidString) }) {
            copy.entries.append(AdventureEntryModel(
                id: UUID(), name: summary.name,
                content: [
                    summary.description,
                    LinkBuilder.markdown(name: summary.name, module: .map, itemId: mapId),
                    LinkBuilder.markdown(name: summary.name, module: .adventure, itemId: adventureId)
                ].filter { !$0.isEmpty }.joined(separator: "\n\n")
            ))
            itemController.replaceImportedModel(model: copy, isInsert: false, forceSave: true)
        }
        await itemController.save()
        return MapWorldMembership(
            adventureFolderId: membership.adventureFolderId, mapFolderId: membership.mapFolderId, adventureId: adventureId
        )
    }

    /// An overview of the map with a link to it, and an entry for every named place on it.
    @MainActor
    private func worldAdventure(
        ofMap mapId: UUID, summary: MapWorldSummary, parent: (id: UUID, name: String)?
    ) -> AdventureModel {
        var overview = [summary.description, LinkBuilder.markdown(name: summary.name, module: .map, itemId: mapId)]
        if let parent {
            overview.append(LinkBuilder.markdown(name: parent.name, module: .adventure, itemId: parent.id))
        }
        let title = AdventureGeneratorLanguage.text("Overview", code: summary.languageCode ?? OutputLanguage.forCurrentLocale().id)
        var entries = [AdventureEntryModel(id: UUID(), name: title, content: overview.filter { !$0.isEmpty }.joined(separator: "\n\n"))]
        entries += summary.places.map { place in
            AdventureEntryModel(
                id: UUID(), name: place.name,
                content: [place.content, LinkBuilder.markdown(name: place.name, module: .map, itemId: mapId, entryId: place.id)]
                    .filter { !$0.isEmpty }.joined(separator: "\n\n")
            )
        }
        return AdventureModel(id: UUID(), name: summary.name, description: summary.description, entries: entries)
    }
}

#endif
