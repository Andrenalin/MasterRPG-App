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
            read: { [pdfRoot] pdfId, language, progress in
                try await pdfRoot.adventureContent(for: pdfId, language: language, progress: progress)
            },
            language: { [pdfRoot] pdfId in await pdfRoot.documentLanguage(for: pdfId) },
            save: { [weak self] content, reporter in
                guard let self else { return AdventurePdfImportResult(adventureId: UUID()) }
                return await importAdventure(content, progress: reporter.tell, made: reporter.made)
            },
            name: { [weak self] id in self?.itemController.itemSync(for: id)?.name ?? "" },
            title: { [pdfRoot] pdfId in pdfRoot.pdfName(of: pdfId) },
            templateName: { [weak self] id in self?.characterRoot.templateName(for: id) ?? "" },
            pages: { [pdfRoot] pdfId in await pdfRoot.pageSnapshotter(of: pdfId) },
            review: { [weak self] session, pages in self?.makePdfReview(session, pages: pages) }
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
        await importAdventure(content, progress: progress).adventureId
    }

    /// `saveImportedAdventure` that also tells what was made, for the review: every Photo, Map, Character and Table with the
    /// place it was found at, and the entries that hold text.
    @MainActor
    func importAdventure(
        _ content: PdfAdventureContent, progress: AdventurePdfProgressHandler? = nil,
        made: (@MainActor (AdventureReviewItem) -> Void)? = nil
    ) async -> AdventurePdfImportResult {
        // The screen of the import shows each item when it is made.
        var reviewItems: [AdventureReviewItem] = []
        func record(_ item: AdventureReviewItem) {
            reviewItems.append(item)
            if item.kind != .entry { made?(item) }
        }
        var links: [Int: [String]] = [:]
        var pieces: [AdventurePdfPiece] = []
        // Every Photo the import makes (the pictures, the backgrounds of the Maps, the portraits): they go into one Photo
        // folder named like the PDF at the end, like the Characters, Maps and Tables of the import.
        var photoIds: [UUID] = []
        // What the import made, to be described at the end ("Extract Information", in the language of the PDF).
        var describedPhotos: [(id: UUID, page: Int?)] = []
        var describedTables: [TablePdfImportedTable] = []
        var describedMaps: [MapPdfImportedMap] = []
        var describedCreatures: [CharacterPdfImportedCreature] = []
        // What the import takes from the library: it is not filed, not described and never deleted with the import.
        var reuse = ImportReuse()
        let classification = content.classification
        // The stat blocks the text reader found become Characters (monsters, persons), made by the code of "New Monsters &
        // NPCs from PDF"; the picture of one is its portrait, so it is not saved as a Photo of its own.
        let portraitIndices = Set(content.creatures.portraitIndices.values)
        // The picture of a level is the background of its Map (the Map module makes the Photo), so it is no Photo of its own.
        let mapPictureIndices = Set(content.maps.maps.map(\.pictureIndex))
        /// Saves the picture as a Photo of its own. A picture whose file cannot be written is left out; the rest of the import
        /// goes on. Its name is written like a name, not in the capitals of the heading it was taken from.
        func savePicture(_ picture: AdventurePicture) async {
            let pictureName = AdventureTitleCase.normalized(picture.name)
            guard let photo = await photoRoot.importPhoto(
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
        // The pictures of a Map or a Character are saved with it. When that Map or Character cannot be saved, its picture
        // is saved as a Photo after all, so the import does not lose it.
        var unusedPictureIndices = portraitIndices.union(mapPictureIndices)
        progress?(AdventurePdfProgress(step: .savingPictures, completed: 0, total: content.pictures.count))
        for (done, picture) in content.pictures.enumerated() {
            if !portraitIndices.contains(done), !mapPictureIndices.contains(done) { await savePicture(picture) }
            progress?(AdventurePdfProgress(step: .savingPictures, completed: done + 1, total: content.pictures.count))
        }
        // The tables the table reader found are made like "New Table from PDF" makes them. The paragraphs of the table
        // segments of their section are left out of the Adventure, which gets an entry with the link instead.
        if !content.tables.isEmpty {
            var tables = content.tables
            tables.reusesExisting = content.reusesExisting
            let importedTables = await tableRoot.importPdfTables(tables)
            describedTables = importedTables.filter(\.origin.isMade)
            importedTables.forEach { reuse.record($0.id, $0.origin) }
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
        // The levels whose text is a map key and that have a picture are Maps, made by the code of "New Map from PDF": the
        // picture is the background and the rooms are entries. All the sections of the level are one entry of the Adventure
        // that links to the Map.
        if !content.maps.isEmpty {
            // The names of the levels are written like names too ("ERDGESCHOSS" is "Erdgeschoss").
            var writtenMaps = PdfMapContent(name: content.maps.name, maps: content.maps.maps.map { map in
                AdventureMap(
                    name: AdventureTitleCase.normalized(map.name), description: map.description, rooms: map.rooms, page: map.page,
                    mapIndex: map.mapIndex, sectionIndex: map.sectionIndex, picture: map.picture, pictureIndex: map.pictureIndex
                )
            })
            writtenMaps.language = content.maps.language
            writtenMaps.reusesExisting = content.reusesExisting
            let saved = await mapRoot.importPdfMaps(writtenMaps)
            for map in content.maps.maps {
                guard let imported = saved[map.mapIndex] else { continue }
                unusedPictureIndices.remove(map.pictureIndex)
                reuse.record(imported.id, imported.origin)
                if imported.origin.isMade { describedMaps.append(imported) }
                if let photoId = imported.photoId {
                    if imported.isPhotoReused {
                        // A Photo this import made itself (the same picture twice in the PDF) is none of the library.
                        if !photoIds.contains(photoId) { reuse.record(photoId, .reused) }
                    } else {
                        photoIds.append(photoId)
                        describedPhotos.append((photoId, imported.page))
                    }
                }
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
                record(AdventureReviewItem(
                    kind: .map, itemId: imported.id, name: imported.name, page: imported.page ?? map.picture.page,
                    areas: pictureAreas + AdventureReviewAreas.areas(ofSections: sections.sorted(), in: content.text) + extraAreas, link: link,
                    sourceText: ([AdventureReviewAreas.text(ofSections: sections.sorted(), in: content.text), AdventureReviewAreas.text(ofSegments: extraSegments, classification: classification)])
                        .filter { !$0.isEmpty }.joined(separator: "\n\n"),
                    photoId: imported.photoId, entryAreas: roomAreas
                ))
            }
        }
        // Each stat block is a Character with the values of the block; its paragraphs are left out of the Adventure, which
        // gets an entry with the link instead.
        if !content.creatures.isEmpty {
            var creatures = content.creatures
            creatures.reusesExisting = content.reusesExisting
            let saved = await characterRoot.importPdfCreatures(creatures, templateId: content.templateId)
            for creature in content.creatures.creatures {
                guard let imported = saved[creature.segmentIndex] else { continue }
                if let index = content.creatures.portraitIndices[creature.segmentIndex] { unusedPictureIndices.remove(index) }
                reuse.record(imported.id, imported.origin)
                if imported.origin.isMade { describedCreatures.append(imported) }
                if let photoId = imported.photoId {
                    if imported.isPhotoReused {
                        // A Photo this import made itself (the same picture twice in the PDF) is none of the library.
                        if !photoIds.contains(photoId) { reuse.record(photoId, .reused) }
                    } else {
                        photoIds.append(photoId)
                        describedPhotos.append((photoId, imported.page))
                    }
                }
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
        // A Map or Character that was not saved leaves its picture without an owner: it becomes a Photo.
        for index in unusedPictureIndices.sorted() where content.pictures.indices.contains(index) {
            await savePicture(content.pictures[index])
        }
        await photoRoot.fileImportedPhotos(photoIds, folderName: content.name)
        let drafts = Self.importedEntryDrafts(text: content.text, classification: classification, pictureLinks: links, pieces: pieces)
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
            itemController.replace(model: model, isInsert: true, forceSave: true)
        }
        made?(AdventureReviewItem(kind: .entry, entryId: nil, name: model.name, page: 1))

        // "Extract Information" on everything the import made: Photos first (the text of a Map or a Character has the
        // description of its picture), the Adventure last. All of it in the language of the PDF.
        let groups = [
            photoRoot.summaryGroup(of: describedPhotos),
            tableRoot.summaryGroup(of: describedTables),
            ImportedSummaryExtractor.Group(
                extractor: mapRoot.summaryExtractor,
                items: describedMaps.map { ImportedSummaryExtractor.Item(id: $0.id, page: $0.page) }
            ),
            ImportedSummaryExtractor.Group(
                extractor: characterRoot.summaryExtractor,
                items: describedCreatures.map { ImportedSummaryExtractor.Item(id: $0.id, page: $0.page) }
            ),
            ImportedSummaryExtractor.Group(
                extractor: summaryExtractor, items: existing == nil ? [ImportedSummaryExtractor.Item(id: model.id)] : []
            )
        ]
        await ImportedSummaryExtractor.run(
            groups, pdfName: content.name, language: content.language,
            progress: {
                progress?(AdventurePdfProgress(step: .describing, completed: $0, total: $1))
            },
            // The page of the item the model works on is shown; the Adventure itself has none, the last page stays.
            starting: { item, done, total in
                guard let page = item.page else { return }
                progress?(AdventurePdfProgress(step: .describing, completed: done, total: total, page: page))
            }
        )
        return AdventurePdfImportResult(adventureId: existing?.id ?? model.id, items: reviewItems, reuse: reuse)
    }

    /// The Adventure of the library that stands for `new`: an equal one, or one of the same name with the entries it lacked
    /// added to it. `nil` when `new` has to be saved.
    private func useExistingAdventure(for new: AdventureModel) -> (id: UUID, origin: ImportOrigin)? {
        let candidates = itemController.importCandidates(named: new.name, excluding: [])
        guard !candidates.isEmpty else { return nil }
        func content(of entries: [AdventureEntryModel]) -> ImportContent {
            ImportContent(entries: entries.map { ImportContent.Entry(name: $0.name, text: $0.content) })
        }
        switch ImportMatcher.match(content(of: new.entries), among: candidates.map { ($0.id, content(of: $0.entries)) }, mayMerge: true) {
        case .none:
            return nil
        case .equal(let id):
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
            let entries = missing.map { index in
                var entry = new.entries[index]
                entry.content = replacements.reduce(entry.content) { $0.replacingOccurrences(of: $1.key, with: $1.value) }
                return entry
            }
            let added = itemController.addImportedEntries(entries, to: id)
            return (id, added.isEmpty ? .reused : .merged(added: added))
        }
    }

    /// The review of the import `session`. `pages` renders the pages of the PDF without loading the file again; without it
    /// each page loads the file.
    func makePdfReview(_ session: AdventurePdfReviewSession, pages: PdfPageSnapshotter? = nil) -> AdventurePdfReviewModel {
        AdventurePdfReviewModel(
            session: session,
            controller: AdventurePdfReviewController(root: self),
            loadPage: { [pdfRoot] page in
                if let pages { return await pages.snapshot(pageNumber: page, longSide: PdfPageSnapshot.reviewLongSide) }
                return await pdfRoot.pageSnapshot(of: session.pdfId, pageNumber: page)
            }
        )
    }

    /// The extractor of this module: an Adventure is analyzed from the names and texts of its entries.
    @MainActor
    var summaryExtractor: ImportedSummaryExtractor {
        ImportedSummaryExtractor(module: .adventure, itemController: itemController, editController: editController)
    }

    /// The text with a line of links at the end (the links alone when there is no text).
    static func entryContent(text: String, links: [String]) -> String {
        guard !links.isEmpty else { return text }
        let line = links.joined(separator: " · ")
        return text.isEmpty ? line : text + "\n\n" + line
    }

    /// A title of this many parts or more ("Ein 4-Seiten-Dungeon – Der Turm des Sturmrufers – Ein DS-Abenteuer von …") on the
    /// first page is the banner of the cover, the lines of its lettering put together, no name of a section.
    static let minimumCoverBannerParts = 3

    /// The section's title. A section without one (its title is a picture, or the text comes
    /// before the first title) or whose title is the banner of the cover (`firstPage` is the page of the cover) is named after its page.
    static func entryName(of section: AdventureTextSection, coverPage: Int? = nil) -> String {
        var title = AdventureTitleCase.normalized(section.title)
        if section.firstPage == coverPage, title.components(separatedBy: " – ").count >= minimumCoverBannerParts { title = "" }
        return title.isEmpty ? String(localized: "Page \(section.firstPage)", bundle: .module) : title
    }
}

#endif
