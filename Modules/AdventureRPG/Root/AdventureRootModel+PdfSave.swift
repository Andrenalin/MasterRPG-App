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

/// One save of a read PDF (`importAdventure`): what it makes, kind by kind, and what it takes from the library instead. The
/// steps run in the order the Adventure needs them: the Photos first, then what takes text out of the Adventure (Tables, Maps,
/// Characters), then the Adventure with the links to them.
@MainActor
struct AdventurePdfSave {
    init(
        root: AdventureRootModel, content: PdfAdventureContent, progress: AdventurePdfProgressHandler?,
        made: (@MainActor (AdventureReviewItem) -> Void)?
    ) {
        self.root = root
        self.content = content
        self.progress = progress
        self.made = made
        portraitIndices = Set(content.creatures.portraitIndices.values)
        mapPictureIndices = Set(content.maps.maps.map(\.pictureIndex))
        unusedPictureIndices = portraitIndices.union(mapPictureIndices)
    }

    private let root: AdventureRootModel
    private let content: PdfAdventureContent
    private let progress: AdventurePdfProgressHandler?
    /// The screen of the import shows each item when it is made.
    private let made: (@MainActor (AdventureReviewItem) -> Void)?
    /// The stat blocks the text reader found become Characters (monsters, persons), made by the code of "New Monsters &
    /// NPCs from PDF"; the picture of one is its portrait, so it is not saved as a Photo of its own.
    private let portraitIndices: Set<Int>
    /// The picture of a level is the background of its Map (the Map module makes the Photo), so it is no Photo of its own.
    private let mapPictureIndices: Set<Int>
    /// The pictures of a Map or a Character are saved with it. When that Map or Character cannot be saved, or one of the
    /// library stands for it without a picture, its picture is saved as a Photo after all, so the import does not lose it.
    private var unusedPictureIndices: Set<Int>

    private var reviewItems: [AdventureReviewItem] = []
    private var links: [Int: [String]] = [:]
    private var pieces: [AdventurePdfPiece] = []
    /// Every Photo the import makes (the pictures, the backgrounds of the Maps, the portraits): they go into one Photo
    /// folder named like the PDF at the end, like the Characters, Maps and Tables of the import.
    private var photoIds: [UUID] = []
    // What the import made, to be described at the end ("Extract Information", in the language of the PDF).
    private var describedPhotos: [(id: UUID, page: Int?)] = []
    private var describedTables: [TablePdfImportedTable] = []
    private var describedMaps: [MapPdfImportedMap] = []
    private var describedCreatures: [CharacterPdfImportedCreature] = []
    /// What the import takes from the library: it is not filed, not described and never deleted with the import.
    private var reuse = ImportReuse()
    private var repointedLinks: [AdventureRepointedLink] = []

    private var classification: AdventureClassification { content.classification }

    private mutating func record(_ item: AdventureReviewItem) {
        reviewItems.append(item)
        if item.kind != .entry { made?(item) }
    }

    /// Runs the whole save.
    mutating func run() async -> AdventurePdfImportResult {
        await savePictures()
        await saveTables()
        await saveMaps()
        await saveCreatures()
        // A Map or Character that was not saved leaves its picture without an owner: it becomes a Photo.
        for index in unusedPictureIndices.sorted() where content.pictures.indices.contains(index) {
            await savePicture(content.pictures[index])
        }
        await root.photoRoot.fileImportedPhotos(photoIds, folderName: content.name)
        let adventure = saveAdventure()
        await describe(adventureId: adventure.id, isNew: adventure.isNew)
        return AdventurePdfImportResult(adventureId: adventure.id, items: reviewItems, reuse: reuse, repointedLinks: repointedLinks)
    }

    // MARK: - Photos

    private mutating func savePictures() async {
        progress?(AdventurePdfProgress(step: .savingPictures, completed: 0, total: content.pictures.count))
        for (done, picture) in content.pictures.enumerated() {
            if !portraitIndices.contains(done), !mapPictureIndices.contains(done) { await savePicture(picture) }
            progress?(AdventurePdfProgress(step: .savingPictures, completed: done + 1, total: content.pictures.count))
        }
    }

    /// Saves the picture as a Photo of its own. A picture whose file cannot be written is left out; the rest of the import
    /// goes on. Its name is written like a name, not in the capitals of the heading it was taken from.
    private mutating func savePicture(_ picture: AdventurePicture) async {
        let pictureName = AdventureTitleCase.normalized(picture.name)
        guard let photo = await root.photoRoot.importPhoto(
            data: picture.data, name: pictureName, reuses: content.reusesExisting, excluding: Set(photoIds)
        ) else { return }
        let photoId = photo.id
        if photo.isReused {
            reuse.record(photoId, .reused)
        } else {
            photoIds.append(photoId)
            describedPhotos.append((photoId, picture.page))
        }
        var link: String?
        if picture.use == .adventure, let sectionIndex = picture.sectionIndex {
            let markdown = LinkBuilder.markdown(name: pictureName, module: .photo, itemId: photoId)
            links[sectionIndex, default: []].append(markdown)
            link = markdown
        }
        record(AdventureReviewItem(
            kind: .photo, itemId: photoId, name: pictureName, page: picture.page,
            areas: picture.bounds.map { [PdfPageArea(page: picture.page, rect: $0)] } ?? [], link: link
        ))
    }

    /// The Photo a Map or Character was saved with.
    private mutating func recordPhoto(_ photoId: UUID, isReused: Bool, page: Int?) {
        if isReused {
            // A Photo this import made itself (the same picture twice in the PDF) is none of the library.
            if !photoIds.contains(photoId) { reuse.record(photoId, .reused) }
        } else {
            photoIds.append(photoId)
            describedPhotos.append((photoId, page))
        }
    }

    // MARK: - Tables

    /// The tables the table reader found are made like "New Table from PDF" makes them. The paragraphs of the table segments
    /// of their section are left out of the Adventure, which gets an entry with the link instead.
    private mutating func saveTables() async {
        guard !content.tables.isEmpty else { return }
        var tables = content.tables
        tables.reusesExisting = content.reusesExisting
        let importedTables = await root.tableRoot.importPdfTables(tables)
        describedTables = importedTables.filter(\.origin.isMade)
        for table in importedTables { reuse.record(table.id, table.origin) }
        // A table segment is the text of one table: the first table of a section takes the segments of the section, a
        // second table on the same page does not get them again (they would be given back twice, and removed twice).
        var claimedSegments = Set<Int>()
        for table in importedTables {
            let link = LinkBuilder.markdown(name: table.name, module: .table, itemId: table.id)
            // A table the text knows no section for is still a Table of the import: it is reviewed and linked, but takes no
            // text away from the Adventure.
            var segments: [Int] = []
            if let sectionIndex = classification.sectionIndex(ofTableOnPage: table.page, in: content.text) {
                segments = classification.segments.indices.filter {
                    classification.segments[$0].kind == .table && classification.segments[$0].sectionRange.contains(sectionIndex)
                        && !claimedSegments.contains($0)
                }
                claimedSegments.formUnion(segments)
                pieces.append(AdventurePdfPiece(
                    kind: .table, name: table.name, link: link, sectionIndex: sectionIndex, removedSegments: Set(segments)
                ))
            } else if let sectionIndex = content.text.sections.lastIndex(where: { $0.firstPage <= table.page })
                ?? content.text.sections.indices.first {
                pieces.append(AdventurePdfPiece(kind: .table, name: table.name, link: link, sectionIndex: sectionIndex))
            }
            record(AdventureReviewItem(
                kind: .table, itemId: table.id, name: table.name, page: table.page,
                areas: AdventureReviewAreas.areas(ofSegments: segments, in: content.text, classification: classification), link: link,
                sourceText: AdventureReviewAreas.text(ofSegments: segments, classification: classification)
            ))
        }
    }

    // MARK: - Maps

    /// The levels whose text is a map key and that have a picture are Maps, made by the code of "New Map from PDF": the
    /// picture is the background and the rooms are entries. All the sections of the level are one entry of the Adventure
    /// that links to the Map.
    private mutating func saveMaps() async {
        guard !content.maps.isEmpty else { return }
        // The names of the levels are written like names too ("ERDGESCHOSS" is "Erdgeschoss").
        var writtenMaps = PdfMapContent(name: content.maps.name, maps: content.maps.maps.map { map in
            AdventureMap(
                name: AdventureTitleCase.normalized(map.name), description: map.description, rooms: map.rooms, page: map.page,
                mapIndex: map.mapIndex, sectionIndex: map.sectionIndex, picture: map.picture, pictureIndex: map.pictureIndex
            )
        })
        writtenMaps.language = content.maps.language
        writtenMaps.reusesExisting = content.reusesExisting
        let saved = await root.mapRoot.importPdfMaps(writtenMaps)
        for map in content.maps.maps {
            guard let imported = saved[map.mapIndex] else { continue }
            // A Map of the library without a background leaves the picture of the level to be a Photo.
            if imported.photoId != nil { unusedPictureIndices.remove(map.pictureIndex) }
            reuse.record(imported.id, imported.origin)
            if imported.origin.isMade { describedMaps.append(imported) }
            if let photoId = imported.photoId { recordPhoto(photoId, isReused: imported.isPhotoReused, page: imported.page) }
            record(map: map, savedAs: imported)
        }
    }

    private mutating func record(map: AdventureMap, savedAs imported: MapPdfImportedMap) {
        // A map without a group of the text (a floor plan the model or its label found) takes no text away from the
        // Adventure: its entry only links to it.
        var sections = Set<Int>()
        // The paragraphs of the level that stand in the section of a creature (the text goes on after its stat block).
        var extraSegments: [Int] = []
        if classification.maps.indices.contains(map.mapIndex) {
            sections = Set(classification.maps[map.mapIndex].sectionIndices)
            sections.insert(map.sectionIndex)
            extraSegments = Array(Set(classification.maps[map.mapIndex].extra.map(\.segmentIndex))).sorted()
        }
        let link = LinkBuilder.markdown(name: imported.name, module: .map, itemId: imported.id)
        pieces.append(AdventurePdfPiece(
            kind: .map, name: imported.name, link: link, sectionIndex: map.sectionIndex, removedSections: sections,
            removedSegments: Set(extraSegments)
        ))
        // The review marks the picture and the text of the rooms (the sections that became the Map's entries).
        let pictureAreas = map.picture.bounds.map { [PdfPageArea(page: map.picture.page, rect: $0)] } ?? []
        let extraAreas = AdventureReviewAreas.areas(ofSegments: extraSegments, in: content.text, classification: classification)
        // Each room of the Map is marked by the section it was read from, when the entry of the room is selected.
        var roomAreas: [UUID: [PdfPageArea]] = [:]
        for (room, roomId) in zip(map.rooms, imported.roomIds) {
            guard let sectionIndex = room.sectionIndex else { continue }
            roomAreas[roomId] = AdventureReviewAreas.areas(ofSections: [sectionIndex], in: content.text)
        }
        // The last room goes on after the stat block: its mark has the text there too.
        if !extraAreas.isEmpty, let lastRoom = imported.roomIds.last {
            roomAreas[lastRoom, default: []] += extraAreas
        }
        let sourceText = [
            AdventureReviewAreas.text(ofSections: sections.sorted(), in: content.text),
            AdventureReviewAreas.text(ofSegments: extraSegments, classification: classification)
        ]
        record(AdventureReviewItem(
            kind: .map, itemId: imported.id, name: imported.name, page: imported.page ?? map.picture.page,
            areas: pictureAreas + AdventureReviewAreas.areas(ofSections: sections.sorted(), in: content.text) + extraAreas, link: link,
            sourceText: sourceText.filter { !$0.isEmpty }.joined(separator: "\n\n"), photoId: imported.photoId, entryAreas: roomAreas
        ))
    }

    // MARK: - Characters

    /// Each stat block is a Character with the values of the block; its paragraphs are left out of the Adventure, which
    /// gets an entry with the link instead.
    private mutating func saveCreatures() async {
        guard !content.creatures.isEmpty else { return }
        var creatures = content.creatures
        creatures.reusesExisting = content.reusesExisting
        let saved = await root.characterRoot.importPdfCreatures(creatures, templateId: content.templateId)
        for creature in content.creatures.creatures {
            guard let imported = saved[creature.segmentIndex] else { continue }
            // A Character of the library without a portrait leaves the picture of the creature to be a Photo.
            if imported.photoId != nil, let index = content.creatures.portraitIndices[creature.segmentIndex] {
                unusedPictureIndices.remove(index)
            }
            reuse.record(imported.id, imported.origin)
            if imported.origin.isMade { describedCreatures.append(imported) }
            if let photoId = imported.photoId { recordPhoto(photoId, isReused: imported.isPhotoReused, page: imported.page) }
            let link = LinkBuilder.markdown(name: imported.name, module: .value, itemId: imported.id)
            pieces.append(AdventurePdfPiece(
                kind: .character, name: imported.name, link: link, sectionIndex: creature.sectionIndex,
                removedSegments: [creature.segmentIndex]
            ))
            record(AdventureReviewItem(
                kind: .character, itemId: imported.id, name: imported.name, page: imported.page ?? creature.page,
                areas: AdventureReviewAreas.areas(ofSegments: [creature.segmentIndex], in: content.text, classification: classification),
                link: link, sourceText: AdventureReviewAreas.text(ofSegments: [creature.segmentIndex], classification: classification),
                photoId: imported.photoId
            ))
        }
    }

    // MARK: - The Adventure

    /// Saves the Adventure, or uses the one of the library that stands for it.
    /// - Returns: its id and whether it was made.
    private mutating func saveAdventure() -> (id: UUID, isNew: Bool) {
        let drafts = AdventureRootModel.importedEntryDrafts(
            text: content.text, classification: classification, pictureLinks: links, pieces: pieces
        )
        // A gamebook ("turn to 112") becomes a decision tree the Co-Master game can play.
        let adventureId = UUID()
        let entries = AdventureGamebook.converted(drafts.map(\.entry), adventureId: adventureId) ?? drafts.map(\.entry)
        for draft in drafts {
            guard let sectionIndex = draft.sectionIndex, content.text.sections.indices.contains(sectionIndex) else { continue }
            record(AdventureReviewItem(
                kind: .entry, entryId: draft.entry.id, name: draft.entry.name, page: content.text.sections[sectionIndex].firstPage,
                areas: AdventureReviewAreas.areas(ofSections: [sectionIndex], in: content.text)
            ))
        }
        let model = AdventureModel(
            id: adventureId,
            name: content.name.trimmingCharacters(in: .whitespacesAndNewlines),
            entries: entries
        )
        let existing = content.reusesExisting ? useExistingAdventure(for: model) : nil
        if let existing {
            reuse.record(existing.id, existing.origin)
            // Only the entries that were added are reviewed.
            let added = Set(existing.origin.additions.compactMap(\.entryId))
            reviewItems.removeAll { item in item.kind == .entry && item.entryId.map { !added.contains($0) } == true }
        } else {
            root.itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
        }
        made?(AdventureReviewItem(kind: .entry, entryId: nil, name: model.name, page: 1))
        return (existing?.id ?? model.id, existing == nil)
    }

    /// The Adventure of the library that stands for `new`: an equal one, or one of the same name with the entries it lacked
    /// added to it. `nil` when `new` has to be saved.
    private mutating func useExistingAdventure(for new: AdventureModel) -> (id: UUID, origin: ImportOrigin)? {
        let candidates = root.itemController.importCandidates(named: new.name, excluding: [])
        guard !candidates.isEmpty else { return nil }
        func importContent(of entries: [AdventureEntryModel]) -> ImportContent {
            ImportContent(entries: entries.map { ImportContent.Entry(name: $0.name, text: $0.content) })
        }
        let library = candidates.map { ($0.id, importContent(of: $0.entries)) }
        switch ImportMatcher.match(importContent(of: new.entries), among: library, mayMerge: true) {
        case .none:
            return nil
        case .equal(let id):
            repointDeadLinks(of: id, following: new.entries)
            return (id, .reused)
        case .differs(let id, let missing):
            guard let existing = candidates.first(where: { $0.id == id }) else { return nil }
            // The links of a gamebook point into the new Adventure: to the entries that stand for theirs they are pointed.
            var replacements = [new.id.uuidString: id.uuidString]
            var left = Dictionary(grouping: existing.entries) { ImportMatcher.normalizedName($0.name) }
            let lacking = Set(missing)
            for (index, entry) in new.entries.enumerated() where !lacking.contains(index) {
                let key = ImportMatcher.normalizedName(entry.name)
                guard let old = left[key]?.first else { continue }
                left[key]?.removeFirst()
                replacements[entry.id.uuidString] = old.id.uuidString
            }
            repointDeadLinks(of: id, following: new.entries)
            let entries = missing.map { index in
                var entry = new.entries[index]
                entry.content = replacements.reduce(entry.content) { $0.replacingOccurrences(of: $1.key, with: $1.value) }
                return entry
            }
            let added = root.itemController.addImportedEntries(entries, to: id)
            return (id, added.isEmpty ? .reused : .merged(added: added))
        }
    }

    /// The dead links of the library Adventure, pointed at what this import made or uses instead: a Map the user deleted and
    /// imports again, say. A link is only repointed when the new entry of the same name has a link with the same label to an
    /// item of the same module.
    private mutating func repointDeadLinks(of adventureId: UUID, following new: [AdventureEntryModel]) {
        guard let original = root.itemController.itemSync(for: adventureId, noGame: true) else { return }
        let controller = AdventurePdfReviewController(root: root)
        var entries = original.entries
        var newByName = Dictionary(grouping: new) { ImportMatcher.normalizedName($0.name) }
        for index in entries.indices {
            let key = ImportMatcher.normalizedName(entries[index].name)
            guard let counterpart = newByName[key]?.first else { continue }
            newByName[key]?.removeFirst()
            let candidates = LinkReplaceController.links(for: counterpart.content).filter { $0.command == nil && $0.entryId == nil }
            for link in LinkReplaceController.links(for: entries[index].content) where link.command == nil && link.entryId == nil {
                guard controller.isGone(link.itemId, module: link.module), let replacement = candidates.first(where: {
                    $0.module == link.module && ImportMatcher.normalizedName($0.name) == ImportMatcher.normalizedName(link.name)
                        && !controller.isGone($0.itemId, module: $0.module)
                }) else { continue }
                entries[index].content = entries[index].content
                    .replacingOccurrences(of: link.originalMarkDown, with: replacement.originalMarkDown)
                repointedLinks.append(AdventureRepointedLink(
                    entryId: entries[index].id, oldLink: link.originalMarkDown, newLink: replacement.originalMarkDown,
                    newItemId: replacement.itemId
                ))
            }
        }
        guard entries != original.entries else { return }
        let copy = original.copy()
        copy.entries = entries
        root.itemController.replaceImportedModel(model: copy, isInsert: false, forceSave: true)
    }

    // MARK: - Describe

    /// "Extract Information" on everything the import made: Photos first (the text of a Map or a Character has the
    /// description of its picture), the Adventure last. All of it in the language of the PDF.
    private func describe(adventureId: UUID, isNew: Bool) async {
        let groups = [
            root.photoRoot.summaryGroup(of: describedPhotos),
            root.tableRoot.summaryGroup(of: describedTables),
            ImportedSummaryExtractor.Group(
                extractor: root.mapRoot.summaryExtractor,
                items: describedMaps.map { ImportedSummaryExtractor.Item(id: $0.id, page: $0.page) }
            ),
            ImportedSummaryExtractor.Group(
                extractor: root.characterRoot.summaryExtractor,
                items: describedCreatures.map { ImportedSummaryExtractor.Item(id: $0.id, page: $0.page) }
            ),
            ImportedSummaryExtractor.Group(
                extractor: root.summaryExtractor, items: isNew ? [ImportedSummaryExtractor.Item(id: adventureId)] : []
            )
        ]
        await root.describeImport(
            groups, content.name, content.language,
            {
                progress?(AdventurePdfProgress(step: .describing, completed: $0, total: $1))
            },
            // The page of the item the model works on is shown; the Adventure itself has none, the last page stays.
            { item, done, total in
                guard let page = item.page else { return }
                progress?(AdventurePdfProgress(step: .describing, completed: done, total: total, page: page))
            }
        )
    }
}

#endif
