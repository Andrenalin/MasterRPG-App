// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import Foundation
import GeneratorRPG
import MapRPG
import PdfRPG
import PhotoRPG
import TableRPG

extension AdventureRootModel {
    /// The real modules behind "New Adventure from PDF": the PDF module's text and this module's save.
    @MainActor
    var pdfImportSteps: AdventurePdfImportSteps {
        AdventurePdfImportSteps(
            read: { [pdfRoot] pdfId, progress in
                try await pdfRoot.adventureContent(for: pdfId, progress: progress)
            },
            save: { [weak self] content, progress in
                guard let self else { return UUID() }
                return await saveImportedAdventure(content, progress: progress)
            },
            name: { [weak self] id in self?.itemController.itemSync(for: id)?.name ?? "" }
        )
    }

    /// Saves the Adventure a PDF was read into, in the library also during a game (like
    /// `CreateAdventureIntent`). Each section is an entry: its title is the entry's name, its text
    /// the content. Every picture of the PDF becomes a Photo; the entry whose section holds a
    /// picture of the story ends with a line of links to those photos. The dice tables and lists
    /// of the sections that are tables become Tables, the stat blocks become Characters (the picture of a creature is its
    /// portrait), and the entry of their section links to them. The levels with a picture and numbered rooms become Maps
    /// (the picture is the background, each room an entry), linked from the entry of their first section. The picture of a
    /// creature with no Character is a Photo the Adventure does not link. All the Photos of the import go into one Photo
    /// folder named like the PDF (a lone Photo stays at the top). Nothing is saved before this call, so a cancelled import
    /// leaves nothing behind.
    /// - Returns: the new Adventure's id.
    @MainActor
    func saveImportedAdventure(_ content: PdfAdventureContent, progress: AdventurePdfProgressHandler? = nil) async -> UUID {
        var links: [Int: [String]] = [:]
        // Every Photo the import makes (the pictures, the backgrounds of the Maps, the portraits): they go into one Photo
        // folder named like the PDF at the end, like the Characters, Maps and Tables of the import.
        var photoIds: [UUID] = []
        let classification = content.text.classified()
        // The stat blocks the text reader found become Characters (monsters, persons), made by the code of "New Monsters &
        // NPCs from PDF"; the picture of one is its portrait, so it is not saved as a Photo of its own.
        let portraitIndices = Set(content.creatures.portraitIndices.values)
        // The picture of a level is the background of its Map (the Map module makes the Photo), so it is no Photo of its own.
        let mapPictureIndices = Set(content.maps.maps.map(\.pictureIndex))
        progress?(AdventurePdfProgress(step: .savingPictures, completed: 0, total: content.pictures.count))
        for (done, picture) in content.pictures.enumerated() {
            if portraitIndices.contains(done) || mapPictureIndices.contains(done) {
                progress?(AdventurePdfProgress(step: .savingPictures, completed: done + 1, total: content.pictures.count))
                continue
            }
            // A picture whose file cannot be written is left out; the rest of the import goes on.
            if let photoId = await photoRoot.addPhoto(data: picture.data, name: picture.name) {
                photoIds.append(photoId)
                if picture.use == .adventure, let sectionIndex = picture.sectionIndex {
                    links[sectionIndex, default: []].append(LinkBuilder.markdown(name: picture.name, module: .photo, itemId: photoId))
                }
            }
            progress?(AdventurePdfProgress(step: .savingPictures, completed: done + 1, total: content.pictures.count))
        }
        // The sections the text reader labelled as tables were read by the table reader: the Tables are made like "New Table
        // from PDF" makes them, and the entry of their section links to them. The text of the section stays.
        if !content.tables.isEmpty {
            for table in await tableRoot.importPdfTables(content.tables) {
                guard let sectionIndex = classification.sectionIndex(ofTableOnPage: table.page, in: content.text) else { continue }
                links[sectionIndex, default: []].append(LinkBuilder.markdown(name: table.name, module: .table, itemId: table.id))
            }
        }
        // The levels whose text is a map key and that have a picture are Maps, made by the code of "New Map from PDF": the
        // picture is the background and the rooms are entries. The entry of the level's first section links to its Map, and
        // the entry of each room's section to the room on the Map.
        if !content.maps.isEmpty {
            let saved = await mapRoot.importPdfMaps(content.maps)
            for map in content.maps.maps {
                guard let imported = saved[map.mapIndex] else { continue }
                if let photoId = imported.photoId { photoIds.append(photoId) }
                for (sectionIndex, link) in Self.mapLinks(of: map, imported: imported) {
                    links[sectionIndex, default: []].append(link)
                }
            }
        }
        // Each stat block is a Character with the values of the block; the entry of its section links to it.
        if !content.creatures.isEmpty {
            let saved = await characterRoot.importPdfCreatures(content.creatures)
            for creature in content.creatures.creatures {
                guard let imported = saved[creature.segmentIndex] else { continue }
                if let photoId = imported.photoId { photoIds.append(photoId) }
                links[creature.sectionIndex, default: []].append(LinkBuilder.markdown(name: imported.name, module: .value, itemId: imported.id))
            }
        }
        await photoRoot.fileImportedPhotos(photoIds, folderName: content.name)
        let entries = content.text.sections.enumerated().map { index, section in
            AdventureEntryModel(
                id: UUID(),
                name: Self.entryName(of: section),
                content: Self.entryContent(of: section, links: links[index] ?? [])
            )
        }
        let model = AdventureModel(
            id: UUID(),
            name: content.name.trimmingCharacters(in: .whitespacesAndNewlines),
            entries: entries
        )
        itemController.replace(model: model, isInsert: true, forceSave: true)
        return model.id
    }

    /// The links an Adventure gets to the Map `imported` that `map` became: the level's first section links to the Map, the
    /// section of each room to the room's entry on it. In the order of the text.
    static func mapLinks(of map: AdventureMap, imported: MapPdfImportedMap) -> [(sectionIndex: Int, link: String)] {
        var links = [(sectionIndex: map.sectionIndex, link: LinkBuilder.markdown(name: imported.name, module: .map, itemId: imported.id))]
        for (room, roomId) in zip(map.rooms, imported.roomIds) {
            guard let sectionIndex = room.sectionIndex else { continue }
            links.append((sectionIndex, LinkBuilder.markdown(name: room.name, module: .map, itemId: imported.id, entryId: roomId)))
        }
        return links
    }

    /// The section's text with a line of links to its pictures and tables at the end.
    static func entryContent(of section: AdventureTextSection, links: [String]) -> String {
        guard !links.isEmpty else { return section.content }
        let line = links.joined(separator: " · ")
        return section.content.isEmpty ? line : section.content + "\n\n" + line
    }

    /// The section's title. A section without one (its title is a picture, or the text comes
    /// before the first title) is named after its page.
    private static func entryName(of section: AdventureTextSection) -> String {
        let title = section.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? String(localized: "Page \(section.firstPage)", bundle: .module) : title
    }
}

#endif
