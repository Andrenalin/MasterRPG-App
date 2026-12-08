// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import PdfRPG
import PhotoRPG

extension CharacterRootModel {
    /// The real modules behind "New Monsters & NPCs from PDF": the PDF module's reader and this module's save.
    @MainActor
    var creaturePdfImportSteps: CreaturePdfImportSteps {
        CreaturePdfImportSteps(
            read: { [pdfRoot] pdfId, progress in
                try await pdfRoot.creatureContent(for: pdfId, progress: progress)
            },
            save: { [weak self] content, progress in
                await self?.saveImportedCreatures(content, progress: progress)
            }
        )
    }

    /// Saves the creatures and persons a PDF was read into as Characters, in the library also during a game: their entries
    /// are the values of the stat block, their description the text no entry took, their portrait the picture of the PDF.
    /// Several Characters go into a folder named like the PDF. Nothing is saved before this call, so a cancelled import
    /// leaves nothing behind.
    /// - Parameter filesPhotos: the portraits go into a Photo folder named like the PDF too; `false` when the caller files
    ///   them with the other Photos of its import.
    @MainActor
    func saveImportedCreatures(_ content: PdfCreatureContent, filesPhotos: Bool = true, progress: AdventurePdfProgressHandler? = nil) async -> CreaturePdfImportOutcome? {
        let blocks = Self.statBlocks(of: content)
        let saved = await saveStatBlocks(blocks, folderName: content.name, progress: progress)
        let creatures = zip(content.creatures, blocks).compactMap { creature, block in
            saved.ids[block.key].map {
                CharacterPdfImportedCreature(id: $0, name: block.name, segmentIndex: creature.segmentIndex, photoId: itemController.itemSync(for: $0)?.photoId)
            }
        }
        guard let first = creatures.first else { return nil }
        if filesPhotos {
            await photoRoot.fileImportedPhotos(creatures.compactMap(\.photoId), folderName: content.name)
        }
        return CreaturePdfImportOutcome(
            folderId: saved.folder?.id,
            firstCharacterId: first.id,
            folderName: saved.folder?.name ?? first.name,
            creatures: creatures
        )
    }

    /// The creatures of a PDF that another import read (the stat blocks of an Adventure), saved like "New Monsters & NPCs
    /// from PDF" does. Gives the Character each stat block became, by its `AdventureCharacter.segmentIndex`, so the caller
    /// can link it.
    @MainActor
    public func importPdfCreatures(_ content: PdfCreatureContent) async -> [Int: CharacterPdfImportedCreature] {
        let outcome = await saveImportedCreatures(content, filesPhotos: false)
        return Dictionary((outcome?.creatures ?? []).map { ($0.segmentIndex, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The stat blocks of `content` as Characters to save; a creature that nothing names is named after its page.
    static func statBlocks(of content: PdfCreatureContent) -> [CharacterFromStatBlock] {
        content.creatures.map { creature in
            CharacterFromStatBlock(
                key: creature.segmentIndex,
                name: creature.name ?? String(localized: "Creature on page \(creature.page)", bundle: .module),
                description: creature.description,
                result: creature.result,
                portraitData: content.portraits[creature.segmentIndex]?.data
            )
        }
    }
}

#endif
