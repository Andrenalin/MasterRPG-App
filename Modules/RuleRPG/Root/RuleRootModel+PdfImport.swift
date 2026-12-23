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
                try await pdfRoot.ruleContent(for: pdfId, language: language, progress: progress)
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
        found.reusesExisting = content.reusesExisting
        let tables = await tableRoot.importPdfTables(found)
        tables.forEach { reuse.record($0.id, $0.origin) }
        let probes = content.tables.tables.map { $0.rows.map(\.content) }
            + content.tables.lists.map { list in list.entries.flatMap { [$0.name, $0.content] } }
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
        if !content.creatures.isEmpty {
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
            let model = RuleModel(
                id: UUID(),
                name: written.chapter.title,
                description: ImportedSourceNote.text(page: written.chapter.firstPage, pdfName: pdfName, language: content.language),
                entries: entries
            )
            let areas = RulePdfAreas.areas(ofParagraphs: Array(written.chapter.paragraphs.indices), in: written.chapter)
            if content.reusesExisting, let existing = useExistingRule(for: model, kind: written.chapter.kind, excluding: Set(ruleItems.map(\.itemId))) {
                reuse.record(existing.id, existing.origin)
                let item = RuleReviewItem(
                    kind: .rule, itemId: existing.id, name: existing.name, page: written.chapter.firstPage, areas: areas,
                    entryAreas: entryAreas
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
            itemController.replace(model: model, isInsert: true, forceSave: true)
            folder = model
        }
        for model in models.map(\.model) {
            itemController.replace(model: model, isInsert: true, forceSave: true)
            if let folder { editController.addItem(itemId: model.id, parentId: folder.id) }
            if let item = ruleItems.first(where: { $0.itemId == model.id }) { reporter.made(item) }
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
                progress: reporter.describing,
                starting: { item, _, _ in reporter.describingItem(item.id, item.page) }
            )
        }

        // After the description: it replaces the tags, and the tag is how the rules are found.
        for (model, written) in models {
            let tags = itemController.itemSync(for: model.id)?.tags ?? []
            guard !tags.contains(written.chapter.kind.tag) else { continue }
            editController.reset(name: nil, description: nil, tags: tags + [written.chapter.kind.tag], itemId: model.id, forceSave: true)
        }
        // Edits wait in a queue for the next save: the tags and what was merged must not be lost when the app is closed.
        await itemController.save()

        return RulePdfImportResult(items: ruleItems + characterItems + tableItems, reuse: reuse)
    }

    /// The Rule of the library that stands for `new`: one of the same name and chapter kind, equal or with the steps it
    /// lacked added to it. `nil` when a new one has to be saved. Action lines of the Character generator are not compared.
    private func useExistingRule(
        for new: RuleModel, kind: RulePdfChapterKind, excluding: Set<UUID>
    ) -> (id: UUID, name: String, origin: ImportOrigin)? {
        let candidates = itemController.importCandidates(named: new.name, excluding: excluding)
        guard !candidates.isEmpty else { return nil }
        func content(of rule: RuleModel, kind: String) -> ImportContent {
            ImportContent(kind: kind, entries: rule.entries.map { entry in
                let words = entry.content.split(separator: "\n", omittingEmptySubsequences: false)
                    .filter { !$0.trimmingCharacters(in: .whitespaces).unicodeScalars.starts(with: "⚙".unicodeScalars) }
                    .joined(separator: "\n")
                return ImportContent.Entry(name: entry.name, text: words)
            })
        }
        let match = ImportMatcher.match(
            content(of: new, kind: kind.tag),
            among: candidates.map { rule in
                let tag = RulePdfChapterKind.allCases.map(\.tag).first { rule.tags.contains($0) }
                return (rule.id, content(of: rule, kind: tag ?? ""))
            },
            mayMerge: true
        )
        switch match {
        case .none:
            return nil
        case .equal(let id):
            return candidates.first { $0.id == id }.map { ($0.id, $0.name, .reused) }
        case .differs(let id, let missing):
            guard let existing = candidates.first(where: { $0.id == id }) else { return nil }
            let added = itemController.addImportedEntries(missing.map { new.entries[$0] }, to: id)
            if !added.isEmpty { linkControllable.validateLinks(on: id) }
            return (id, existing.name, added.isEmpty ? .reused : .merged(added: added))
        }
    }
}

#endif
