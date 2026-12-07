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
    /// creature with no Character is a Photo the Adventure does not link. Nothing is saved before this call, so a cancelled import leaves nothing behind.
    /// - Returns: the new Adventure's id.
    @MainActor
    func saveImportedAdventure(_ content: PdfAdventureContent, progress: AdventurePdfProgressHandler? = nil) async -> UUID {
        var links: [Int: [String]] = [:]
        let classification = content.text.classified()
        // The stat blocks the text reader found become Characters (monsters, persons); the picture of one is its portrait, so
        // it is not saved as a Photo of its own.
        let characters = AdventureStatBlockReader.characters(in: content.text, classification: classification)
        var portraits: [Int: AdventurePicture] = [:]
        var portraitIndices = Set<Int>()
        for character in characters {
            guard let index = content.pictures.firstIndex(where: { $0.use == .character(segment: character.segmentIndex) }) else { continue }
            portraits[character.segmentIndex] = content.pictures[index]
            portraitIndices.insert(index)
        }
        // The picture of a level is the background of its Map (the Map module makes the Photo), so it is no Photo of its own.
        let mapPictureIndices = Set(content.maps.maps.map(\.pictureIndex))
        progress?(AdventurePdfProgress(step: .savingPictures, completed: 0, total: content.pictures.count))
        for (done, picture) in content.pictures.enumerated() {
            if portraitIndices.contains(done) || mapPictureIndices.contains(done) {
                progress?(AdventurePdfProgress(step: .savingPictures, completed: done + 1, total: content.pictures.count))
                continue
            }
            // A picture whose file cannot be written is left out; the rest of the import goes on.
            if let photoId = await photoRoot.addPhoto(data: picture.data, name: picture.name),
               picture.use == .adventure, let sectionIndex = picture.sectionIndex {
                links[sectionIndex, default: []].append(LinkBuilder.markdown(name: picture.name, module: .photo, itemId: photoId))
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
        // picture is the background and the rooms are entries. The entry of the level's first section links to its Map.
        if !content.maps.isEmpty {
            let saved = await mapRoot.importPdfMaps(content.maps)
            for map in content.maps.maps {
                guard let imported = saved[map.mapIndex] else { continue }
                links[map.sectionIndex, default: []].append(LinkBuilder.markdown(name: imported.name, module: .map, itemId: imported.id))
            }
        }
        // Each stat block is a Character with the values of the block; the entry of its section links to it.
        let blocks = characters.map { character in
            CharacterFromStatBlock(
                key: character.segmentIndex,
                name: character.name ?? String(localized: "Creature on page \(character.page)", bundle: .module),
                description: character.description,
                result: character.result,
                portraitData: portraits[character.segmentIndex]?.data
            )
        }
        let characterIds = await characterRoot.importStatBlocks(blocks, folderName: content.name)
        for (character, block) in zip(characters, blocks) {
            guard let id = characterIds[character.segmentIndex] else { continue }
            links[character.sectionIndex, default: []].append(LinkBuilder.markdown(name: block.name, module: .value, itemId: id))
        }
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
