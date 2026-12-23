// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import Foundation
import GeneratorRPG
import PdfRPG
import PhotoRPG
import TableRPG

extension RuleRootModel {
    /// The real modules behind "New Rule from PDF": the PDF module's reader, the chosen language model and this module's save.
    /// `nil` without the modules it saves to (previews): the menu entry is not shown then.
    @MainActor
    var pdfImportSteps: RulePdfImportSteps? {
        guard let pdfRoot, let tableRoot, let characterRoot, photoRoot != nil else { return nil }
        return RulePdfImportSteps(
            read: { pdfId, language, progress in
                try await pdfRoot.ruleContent(
                    for: pdfId, language: language, readsPortraits: PdfImportSelection.ruleCharacters.isOn, progress: progress
                )
            },
            language: { pdfId in await pdfRoot.documentLanguage(for: pdfId) },
            write: { chapter, tables, language, model in
                try await RulePdfStepWriter.write(chapter, tables: tables, language: language, model: model)
            },
            save: { [weak self] content, chapters, reporter in
                await self?.importRules(content, chapters: chapters, reporter: reporter) ?? RulePdfImportResult()
            },
            title: { pdfId in pdfRoot.pdfName(of: pdfId) },
            templateName: { itemId in characterRoot.templateName(for: itemId) },
            pages: { pdfId in await pdfRoot.pageSnapshotter(of: pdfId) },
            review: { [weak self] session, pages in
                guard let self, let photoRoot else { return nil }
                return RulePdfReviewModel(
                    session: session,
                    controller: RulePdfReviewController(
                        ruleRoot: self, tableRoot: tableRoot, characterRoot: characterRoot, photoRoot: photoRoot
                    ),
                    loadPage: { number in await pages?.snapshot(pageNumber: number, longSide: PdfPageSnapshot.reviewLongSide) }
                )
            }
        )
    }

    /// "Tables:" in front of the links of a step, in the language of the rules and not of the app.
    /// The action line code writes for a step that links a Table, so that the Rule makes Characters without any model: a
    /// point pool when every row has limits ("4-8") and the step says how many points there are, else one entry of the
    /// Table (rolled, or chosen by the user). "Read the Rule" can put better lines in its place.
    /// - Parameter rows: the texts of a list's entries; empty for a dice table.
    static func actionLine(tableName: String, link: String, rows: [String], stepText: String) -> String {
        let isPool = !rows.isEmpty && rows.allSatisfy { $0.firstMatch(of: #/\d+\s*[-–]\s*\d+/#) != nil }
        if isPool, let match = stepText.firstMatch(of: #/(\d+)\s*(?i:punkte|punkten|points?|แต้ม)/#) {
            return "⚙ spread \(match.1) on \(link)"
        }
        return "⚙ pick \(tableName) from \(link)"
    }

    /// What is made with "Make Tables" off: only the Tables a step links to, so that character creation still has its
    /// races, classes and points. The steps' table numbers (dice tables first, then lists) are rewritten to fit.
    static func linkedTables(
        of tables: PdfTableContent, in chapters: [RulePdfWrittenChapter]
    ) -> (tables: PdfTableContent, chapters: [RulePdfWrittenChapter]) {
        let linked = Set(chapters.flatMap { $0.steps.flatMap(\.tables) })
        let kept = (0..<tables.count).filter(linked.contains)
        let numbers = Dictionary(uniqueKeysWithValues: kept.enumerated().map { ($0.element, $0.offset) })
        var needed = PdfTableContent(
            name: tables.name,
            tables: tables.tables.enumerated().filter { linked.contains($0.offset) }.map(\.element),
            lists: tables.lists.enumerated().filter { linked.contains($0.offset + tables.tables.count) }.map(\.element)
        )
        needed.language = tables.language
        needed.reusesExisting = tables.reusesExisting
        let renumbered = chapters.map { chapter in
            var chapter = chapter
            chapter.steps = chapter.steps.map { step in
                var step = step
                step.tables = step.tables.compactMap { numbers[$0] }
                return step
            }
            return chapter
        }
        return (needed, renumbered)
    }

    private static func tablesLabel(in language: OutputLanguage) -> String {
        var label = LocalizedStringResource("Tables:", bundle: .forClass(Resources.self))
        label.locale = Locale(identifier: language.id)
        return String(localized: label)
    }

    /// The extractor of this module: the entries of a Rule are the text it is analyzed from.
    @MainActor
    var summaryExtractor: ImportedSummaryExtractor {
        ImportedSummaryExtractor(module: .rule, itemController: itemController, editController: editController)
    }

    /// Saves the tables, the creatures and the rules a PDF was read into, in the library also during a game. The Tables are the
    /// ones "New Table from PDF" makes, the Characters the ones "New Monsters & NPCs from PDF" makes (read into the template
    /// Character when one was chosen). Each chapter is a Rule tagged with its kind, an entry for each step with the links to the
    /// Tables the step uses; two Rules go into a folder named like the PDF. Then they get their description and tags.
    /// Nothing is saved before this call, so a cancelled import leaves nothing behind.
    @MainActor
    func importRules(
        _ content: PdfRuleContent, chapters: [RulePdfWrittenChapter], reporter: RulePdfSaveReporter
    ) async -> RulePdfImportResult {
        guard let tableRoot, let characterRoot, let photoRoot else { return RulePdfImportResult() }
        let pdfName = content.name.trimmingCharacters(in: .whitespacesAndNewlines)

        // What the import takes from the library: it is not filed, not described and never deleted with the import.
        var reuse = ImportReuse()

        // The Tables first, so the steps can link them.
        var found = content.tables
        var chapters = chapters
        if !content.makesTables {
            (found, chapters) = Self.linkedTables(of: found, in: chapters)
        }
        found.reusesExisting = content.reusesExisting
        let tables = await tableRoot.importPdfTables(found)
        tables.forEach { reuse.record($0.id, $0.origin) }
        let probes = found.tables.map { $0.rows.map(\.content) }
            + found.lists.map { list in list.entries.flatMap { [$0.name, $0.content] } }
        var tableItems: [RuleReviewItem] = []
        for (index, table) in tables.enumerated() {
            let areas = RulePdfAreas.areas(
                ofTableOnPage: table.page, title: table.name, probes: probes.indices.contains(index) ? probes[index] : [], in: content.text
            )
            let item = RuleReviewItem(
                kind: .table, itemId: table.id, name: table.name, page: table.page, areas: areas,
                link: LinkBuilder.markdown(name: table.name, module: .table, itemId: table.id)
            )
            tableItems.append(item)
            reporter.made(item)
        }

        // Each stat block is a Character; its portrait is a Photo.
        var characterItems: [RuleReviewItem] = []
        var described: [CharacterPdfImportedCreature] = []
        if content.makesCharacters, !content.creatures.isEmpty {
            var creatures = content.creatures
            creatures.reusesExisting = content.reusesExisting
            let saved = await characterRoot.importPdfCreatures(creatures, templateId: content.templateId)
            for creature in content.creatures.creatures {
                guard let imported = saved[creature.segmentIndex] else { continue }
                described.append(imported)
                reuse.record(imported.id, imported.origin)
                if imported.isPhotoReused, let photoId = imported.photoId { reuse.record(photoId, .reused) }
                let item = RuleReviewItem(
                    kind: .character, itemId: imported.id, name: imported.name, page: imported.page ?? creature.page,
                    areas: PdfPageArea.areas(ofSegments: [creature.segmentIndex], in: content.text, classification: content.classification),
                    photoId: imported.photoId
                )
                characterItems.append(item)
                reporter.made(item)
            }
            await photoRoot.fileImportedPhotos(
                described.filter { !$0.isPhotoReused }.compactMap(\.photoId), folderName: content.name
            )
        }

        var ruleItems: [RuleReviewItem] = []
        var models: [(model: RuleModel, written: RulePdfWrittenChapter)] = []
        for written in chapters {
            var entries: [RuleEntryModel] = []
            var entryAreas: [UUID: [PdfPageArea]] = [:]
            for (number, step) in written.steps.enumerated() {
                let links = step.tables.compactMap { tableItems.indices.contains($0) ? tableItems[$0].link : nil }
                var parts = [step.text]
                if !links.isEmpty {
                    parts.append("\(Self.tablesLabel(in: content.language)) \(links.joined(separator: RulePdfLinks.separator))")
                }
                let lines = step.tables.filter(tableItems.indices.contains).compactMap { index -> String? in
                    guard let link = tableItems[index].link else { return nil }
                    let list = index - found.tables.count
                    let rows = found.lists.indices.contains(list) ? found.lists[list].entries.map(\.content) : []
                    return Self.actionLine(tableName: tableItems[index].name, link: link, rows: rows, stepText: step.text)
                }
                parts.append(lines.joined(separator: "\n"))
                let title = step.title.isEmpty ? written.chapter.title : step.title
                let entry = RuleEntryModel(
                    id: UUID(),
                    // A heading of the book may have its number already ("1. Volk wählen").
                    name: title.first?.isNumber == true ? title : "\(number + 1). \(title)",
                    content: parts.filter { !$0.isEmpty }.joined(separator: "\n\n")
                )
                entries.append(entry)
                entryAreas[entry.id] = RulePdfAreas.areas(ofParagraphs: step.paragraphs, in: written.chapter)
            }
            // Tagged from the start: the tag is how the Rule is found, also when the app is closed before the descriptions.
            let model = RuleModel(
                id: UUID(),
                name: written.chapter.title,
                description: ImportedSourceNote.text(page: written.chapter.firstPage, pdfName: pdfName, language: content.language),
                tags: [written.chapter.kind.tag],
                entries: entries
            )
            let areas = RulePdfAreas.areas(ofParagraphs: Array(written.chapter.paragraphs.indices), in: written.chapter)
            if content.reusesExisting,
               let existing = useExistingRule(named: model.name, kind: written.chapter.kind, excluding: Set(ruleItems.map(\.itemId))) {
                reuse.record(existing.id, .reused)
                let item = RuleReviewItem(
                    kind: .rule, itemId: existing.id, name: existing.name, page: written.chapter.firstPage, areas: areas,
                    entryAreas: Self.areas(entryAreas, of: entries, on: existing.entries)
                )
                ruleItems.append(item)
                reporter.made(item)
                continue
            }
            models.append((model, written))
            ruleItems.append(RuleReviewItem(
                kind: .rule, itemId: model.id, name: model.name, page: written.chapter.firstPage, areas: areas, entryAreas: entryAreas
            ))
        }

        var folder: RuleModel?
        if models.count > 1 {
            let model = RuleModel(
                id: UUID(),
                name: pdfName.isEmpty ? String(localized: "Rules from PDF", bundle: .module) : pdfName,
                category: .folder
            )
            itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
            folder = model
        }
        for model in models.map(\.model) {
            // Registers the links to the Tables, so that they follow a rename and go with a deletion.
            itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
            if let folder { editController.addItem(itemId: model.id, parentId: folder.id) }
            if let item = ruleItems.first(where: { $0.itemId == model.id }) { reporter.made(item) }
        }

        // The description replaces the tags: the kind tag goes back as soon as a description is there, not only at the end.
        func restoreKindTags() {
            for (model, written) in models {
                let tags = itemController.itemSync(for: model.id)?.tags ?? []
                guard !tags.contains(written.chapter.kind.tag) else { continue }
                editController.reset(name: nil, description: nil, tags: tags + [written.chapter.kind.tag], itemId: model.id, forceSave: true)
            }
        }

        // Photos first: the text of a Character has the description of its portrait.
        if content.describesItems {
            await ImportedSummaryExtractor.run(
                [
                    ImportedSummaryExtractor.Group(
                        extractor: summaryExtractor,
                        items: models.map { ImportedSummaryExtractor.Item(id: $0.model.id, page: $0.written.chapter.firstPage) }
                    ),
                    photoRoot.summaryGroup(
                        of: described.filter { !$0.isPhotoReused }.compactMap { creature in creature.photoId.map { ($0, creature.page) } }
                    ),
                    ImportedSummaryExtractor.Group(
                        extractor: characterRoot.summaryExtractor,
                        items: described.filter(\.origin.isMade).map { ImportedSummaryExtractor.Item(id: $0.id, page: $0.page) }
                    ),
                    tableRoot.summaryGroup(of: tables.filter(\.origin.isMade)),
                ],
                pdfName: pdfName,
                language: content.language,
                progress: { completed, total in
                    restoreKindTags()
                    reporter.describing(completed, total)
                },
                starting: { item, _, _ in reporter.describingItem(item.id, item.page) }
            )
        }
        restoreKindTags()
        // Edits wait in a queue for the next save: the tags and what was merged must not be lost when the app is closed.
        await itemController.save()

        return RulePdfImportResult(items: ruleItems + characterItems + tableItems, reuse: reuse)
    }

    /// The Rule of the library that stands for a new one: one of the same name and chapter kind. It is kept as it is: the
    /// model words the steps of a chapter differently each time, so adding the ones it seems to lack would write its steps
    /// twice. `nil` when a new one has to be saved.
    private func useExistingRule(named name: String, kind: RulePdfChapterKind, excluding: Set<UUID>) -> RuleModel? {
        itemController.importCandidates(named: name, excluding: excluding).first { $0.tags.contains(kind.tag) }
    }

    /// The places of the new steps on the steps of the library Rule, for the marks of the review: the step of the same title,
    /// else the one at the same place.
    static func areas(
        _ areas: [UUID: [PdfPageArea]], of new: [RuleEntryModel], on existing: [RuleEntryModel]
    ) -> [UUID: [PdfPageArea]] {
        var left = Dictionary(grouping: existing) { ImportMatcher.normalizedName($0.name) }
        var result: [UUID: [PdfPageArea]] = [:]
        for (index, entry) in new.enumerated() {
            let key = ImportMatcher.normalizedName(entry.name)
            var target: UUID?
            if let found = left[key]?.first {
                left[key]?.removeFirst()
                target = found.id
            } else if existing.indices.contains(index) {
                target = existing[index].id
            }
            if let target, let places = areas[entry.id] { result[target, default: []] += places }
        }
        return result
    }
}

#endif
