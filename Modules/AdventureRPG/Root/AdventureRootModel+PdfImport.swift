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
    /// portrait). The levels with a picture and numbered rooms become Maps (the picture is the background, each room an
    /// entry). What became a Map, Table or Character is no text of the Adventure any more: it has an entry named like it
    /// whose content is the link (see `importedEntries`). The picture of a
    /// creature with no Character is a Photo the Adventure does not link. All the Photos of the import go into one Photo
    /// folder named like the PDF (a lone Photo stays at the top). Nothing is saved before this call, so a cancelled import
    /// leaves nothing behind.
    /// - Returns: the new Adventure's id.
    @MainActor
    func saveImportedAdventure(_ content: PdfAdventureContent, progress: AdventurePdfProgressHandler? = nil) async -> UUID {
        var links: [Int: [String]] = [:]
        var pieces: [AdventurePdfPiece] = []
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
        // The tables the table reader found are made like "New Table from PDF" makes them. The paragraphs of the table
        // segments of their section are left out of the Adventure, which gets an entry with the link instead.
        if !content.tables.isEmpty {
            for table in await tableRoot.importPdfTables(content.tables) {
                guard let sectionIndex = classification.sectionIndex(ofTableOnPage: table.page, in: content.text) else { continue }
                let segments = classification.segments.indices.filter {
                    classification.segments[$0].kind == .table && classification.segments[$0].sectionRange.contains(sectionIndex)
                }
                pieces.append(AdventurePdfPiece(
                    kind: .table, name: table.name, link: LinkBuilder.markdown(name: table.name, module: .table, itemId: table.id),
                    sectionIndex: sectionIndex, removedSegments: Set(segments)
                ))
            }
        }
        // The levels whose text is a map key and that have a picture are Maps, made by the code of "New Map from PDF": the
        // picture is the background and the rooms are entries. All the sections of the level are one entry of the Adventure
        // that links to the Map.
        if !content.maps.isEmpty {
            let saved = await mapRoot.importPdfMaps(content.maps)
            for map in content.maps.maps {
                guard let imported = saved[map.mapIndex] else { continue }
                if let photoId = imported.photoId { photoIds.append(photoId) }
                var sections = Set(classification.maps.indices.contains(map.mapIndex) ? classification.maps[map.mapIndex].sectionIndices : [])
                sections.insert(map.sectionIndex)
                pieces.append(AdventurePdfPiece(
                    kind: .map, name: imported.name, link: LinkBuilder.markdown(name: imported.name, module: .map, itemId: imported.id),
                    sectionIndex: map.sectionIndex, removedSections: sections
                ))
            }
        }
        // Each stat block is a Character with the values of the block; its paragraphs are left out of the Adventure, which
        // gets an entry with the link instead.
        if !content.creatures.isEmpty {
            let saved = await characterRoot.importPdfCreatures(content.creatures)
            for creature in content.creatures.creatures {
                guard let imported = saved[creature.segmentIndex] else { continue }
                if let photoId = imported.photoId { photoIds.append(photoId) }
                pieces.append(AdventurePdfPiece(
                    kind: .character, name: imported.name, link: LinkBuilder.markdown(name: imported.name, module: .value, itemId: imported.id),
                    sectionIndex: creature.sectionIndex, removedSegments: [creature.segmentIndex]
                ))
            }
        }
        await photoRoot.fileImportedPhotos(photoIds, folderName: content.name)
        let entries = Self.importedEntries(text: content.text, classification: classification, pictureLinks: links, pieces: pieces)
        let model = AdventureModel(
            id: UUID(),
            name: content.name.trimmingCharacters(in: .whitespacesAndNewlines),
            entries: entries
        )
        itemController.replace(model: model, isInsert: true, forceSave: true)
        return model.id
    }

    /// The text with a line of links at the end (the links alone when there is no text).
    static func entryContent(text: String, links: [String]) -> String {
        guard !links.isEmpty else { return text }
        let line = links.joined(separator: " · ")
        return text.isEmpty ? line : text + "\n\n" + line
    }

    /// The section's title. A section without one (its title is a picture, or the text comes
    /// before the first title) is named after its page.
    static func entryName(of section: AdventureTextSection) -> String {
        let title = section.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? String(localized: "Page \(section.firstPage)", bundle: .module) : title
    }
}

#endif
