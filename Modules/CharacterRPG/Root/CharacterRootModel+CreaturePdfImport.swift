// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import OSLog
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
            },
            describe: { [weak self] outcome, progress in
                guard let self else { return }
                // What the library had already keeps its description and tags.
                let characters = outcome.creatures.filter(\.origin.isMade).map { ImportedSummaryExtractor.Item(id: $0.id, page: $0.page) }
                let photos = outcome.creatures.filter { !$0.isPhotoReused }
                    .compactMap { creature in creature.photoId.map { ($0, creature.page) } }
                await ImportedSummaryExtractor.run(
                    summaryGroups(photos: photos, characters: characters), pdfName: outcome.pdfName, language: outcome.language
                ) {
                    progress(AdventurePdfProgress(step: .describing, completed: $0, total: $1))
                }
            }
        )
    }

    /// The extractor of this module: a Character is analyzed from its values and the description of its portrait.
    @MainActor
    public var summaryExtractor: ImportedSummaryExtractor {
        let controller = itemController
        let photoRoot = photoRoot
        return ImportedSummaryExtractor(
            module: .value,
            itemController: controller,
            editController: editController,
            entriesText: { itemId in
                guard let model = controller.itemSync(for: itemId) else { return "" }
                return CharacterSheetText.text(for: model, photoRoot: photoRoot) { controller.itemSync(for: $0) }
            }
        )
    }

    /// The Photos (portraits) and the Characters of an import to be described, the Photos first: the text of a Character has
    /// the description of its portrait.
    @MainActor
    func summaryGroups(photos: [(id: UUID, page: Int?)], characters: [ImportedSummaryExtractor.Item]) -> [ImportedSummaryExtractor.Group] {
        [
            photoRoot.summaryGroup(of: photos),
            ImportedSummaryExtractor.Group(extractor: summaryExtractor, items: characters)
        ]
    }

    /// Saves the creatures and persons a PDF was read into as Characters, in the library also during a game: their entries
    /// are the values of the stat block, their description the text no entry took, their portrait the picture of the PDF.
    /// Several Characters go into a folder named like the PDF. Nothing is saved before this call, so a cancelled import
    /// leaves nothing behind.
    /// - Parameter filesPhotos: the portraits go into a Photo folder named like the PDF too; `false` when the caller files
    ///   them with the other Photos of its import.
    /// - Parameter templateId: the reference Character the entries of the stat blocks are put into (see `templated`); none by default.
    /// - Parameter groupsEntries: without a reference Character the values are put into groups, as those of a sheet are.
    /// - Parameter systemFolder: the folder of the game system the creatures are of (see `saveStatBlocks`).
    /// - Parameter sheetId: without a reference Character, the character sheet PDF the values are grouped like.
    @MainActor
    func saveImportedCreatures(
        _ content: PdfCreatureContent, templateId: UUID? = nil, sheetId: UUID? = nil, groupsEntries: Bool = false,
        systemFolder: String? = nil, filesPhotos: Bool = true, progress: AdventurePdfProgressHandler? = nil
    ) async -> CreaturePdfImportOutcome? {
        let content = await templated(content, with: templateId, sheetId: sheetId, groupsEntries: groupsEntries)
        let blocks = Self.statBlocks(of: content)
        let saved = await saveStatBlocks(
            blocks, folderName: content.name, reuses: content.reusesExisting, systemFolder: systemFolder, progress: progress
        )
        let creatures = zip(content.creatures, blocks).compactMap { creature, block in
            saved.saved[block.key].map {
                CharacterPdfImportedCreature(
                    id: $0.id, name: $0.name, segmentIndex: creature.segmentIndex,
                    photoId: $0.photoId, page: creature.page, origin: $0.origin, isPhotoReused: $0.isPhotoReused
                )
            }
        }
        guard let first = creatures.first else { return nil }
        if filesPhotos {
            await photoRoot.fileImportedPhotos(
                creatures.filter { !$0.isPhotoReused }.compactMap(\.photoId), folderName: content.name
            )
        }
        return CreaturePdfImportOutcome(
            folderId: saved.folder?.id,
            firstCharacterId: first.id,
            folderName: saved.folder?.name ?? first.name,
            creatures: creatures,
            pdfName: content.name,
            language: content.language
        )
    }

    /// The creatures of a PDF that another import read (the stat blocks of an Adventure), saved like "New Monsters & NPCs
    /// from PDF" does. Gives the Character each stat block became, by its `AdventureCharacter.segmentIndex`, so the caller
    /// can link it.
    @MainActor
    public func importPdfCreatures(
        _ content: PdfCreatureContent, templateId: UUID? = nil, sheetId: UUID? = nil, groupsEntries: Bool = false,
        systemFolder: String? = nil
    ) async -> [Int: CharacterPdfImportedCreature] {
        let outcome = await saveImportedCreatures(
            content, templateId: templateId, sheetId: sheetId, groupsEntries: groupsEntries, systemFolder: systemFolder,
            filesPhotos: false
        )
        return Dictionary((outcome?.creatures ?? []).map { ($0.segmentIndex, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// A new Character named `name` without entries (the review of an Adventure from PDF makes one from the text of an entry
    /// and adds the entry). Saved in the library also during a game.
    /// - Returns: the id of the Character.
    @MainActor
    public func addCharacter(named name: String) -> UUID {
        let model = ValueModel(id: UUID(), name: name)
        itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
        return model.id
    }

    /// Makes the existing Photo `photoId` the portrait of the Character `characterId` (a Photo the review of an Adventure
    /// from PDF gives to a Character).
    @MainActor
    public func setPortrait(_ photoId: UUID, ofCharacter characterId: UUID) {
        // The library's Character, not a game's copy of it; nothing for one deleted in the meantime.
        guard let model = itemController.itemSync(for: characterId, noGame: true)?.copy() else { return }
        model.photoId = photoId
        if !model.photos.contains(photoId) { model.photos.append(photoId) }
        // Registers the link to the Photo, so that the Photo lists the Character.
        itemController.replaceImportedModel(model: model, isInsert: false, forceSave: true)
    }

    /// `content` with the entries of each stat block put into the structure of the reference Character `templateId`, by the
    /// code of "New Character from PDF" (see `AdventureStatBlockTemplate`). Without a template (none chosen, gone, or without
    /// entries) they are put into groups with `groupsEntries`, those of the character sheet `sheetId` where it has them;
    /// else they stay as they were read.
    @MainActor
    func templated(
        _ content: PdfCreatureContent, with templateId: UUID?, sheetId: UUID? = nil, groupsEntries: Bool = false
    ) async -> PdfCreatureContent {
        let template = importTemplate(referenceId: templateId).flatMap { $0.entryCount > 0 ? $0 : nil }
        guard !content.creatures.isEmpty, template != nil || groupsEntries else { return content }
        let tableLookup = CharacterTableImportLookup(tableRoot: tableRoot)
        let diceLookup = CharacterDiceImportLookup(diceRoot: diceRoot)
        var layout: CharacterTemplate?
        if template == nil, let sheetId {
            do {
                layout = try await characterSheetLayout(pdfId: sheetId)
            } catch {
                Logger(subsystem: "CharacterRPG", category: "CreaturePdfImport")
                    .notice("The character sheet could not be read: \(error.localizedDescription, privacy: .private)")
            }
        }
        var templated = content
        for index in templated.creatures.indices {
            let creature = templated.creatures[index]
            let result = await AdventureStatBlockTemplate.result(
                for: creature, template: template, tableLookup: tableLookup, diceLookup: diceLookup
            )
            templated.creatures[index].result = layout.map(result.grouped(like:)) ?? result
        }
        return templated
    }

    /// The stat blocks of `content` as Characters to save; a creature that nothing names is named after its page.
    static func statBlocks(of content: PdfCreatureContent) -> [CharacterFromStatBlock] {
        content.creatures.map { creature in
            CharacterFromStatBlock(
                key: creature.segmentIndex,
                name: creature.name ?? String(localized: "Creature on page \(creature.page)", bundle: .module),
                description: creature.description,
                result: creature.result,
                portraitData: content.portraits[creature.segmentIndex]?.data,
                hasOwnName: creature.name != nil
            )
        }
    }
}

#endif
