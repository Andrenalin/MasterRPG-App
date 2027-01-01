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
            listChoice: { content in Self.listChoice(of: content) },
            save: { [weak self] content, chapters, lists, reporter in
                await self?.saveRules(content, chapters: chapters, lists: lists, reporter: reporter) ?? RulePdfSavedRules()
            },
            finish: { [weak self] saved, content, addsMonsters, reporter in
                await self?.finishImport(saved, content: content, addsMonsters: addsMonsters, reporter: reporter) ?? saved.result
            },
            title: { pdfId in pdfRoot.pdfName(of: pdfId) },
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

    /// The Tables of a book as they can become list Rules, the dice tables first, then the lists, with those the chapters
    /// on creation and level-up name proposed.
    @MainActor
    static func listChoice(of content: PdfRuleContent) -> CharacterRuleListImportChoice {
        let candidates = content.tables.tables.map { table in
            CharacterRuleListCandidate(name: table.name, rows: table.rows.map { ($0.key, $0.content) }, page: table.page, isDice: true)
        } + content.tables.lists.map { list in
            CharacterRuleListCandidate(name: list.name, rows: list.entries.map { ($0.name, $0.content) }, page: list.page, isDice: false)
        }
        let derivation = RulePdfStepDeriver.derive(
            chapters: content.chapters, tables: derivationTables(of: content.tables), text: content.text, language: content.language.id
        )
        return CharacterRuleListImportChoice(
            candidates: candidates,
            texts: content.chapters.flatMap { $0.paragraphs.map(\.text) },
            computed: (derivation.creation + derivation.levelUp).filter { $0.step.kind == .formula }.map(\.step.name),
            language: content.language.id,
            classValue: derivation.creation.first { derived in
                derived.step.kind == .choice && ["klasse", "class", "อาชีพ"].contains(derived.step.name.lowercased())
            }?.step.name,
            classChoices: classChoices(of: derivation, tables: derivationTables(of: content.tables) + derivation.lists)
        )
    }

    /// What the derived steps choose besides things to have: classes, schools, peoples, hero classes.
    static func classChoices(
        of derivation: RulePdfDerivation, tables: [RulePdfTableContent]
    ) -> [(name: String, options: [String])] {
        (derivation.creation + derivation.levelUp).map(\.step)
            .filter { $0.kind == .choice && CharacterRuleListPlan.Kind(listName: $0.name) == .other }
            .map { step in
                let rows = step.tables.compactMap { RulePdfStepDeriver.tableNumber($0.link) }
                    .filter(tables.indices.contains)
                    .flatMap { tables[$0].rows.flatMap { [$0.name, $0.content] } }
                return (name: step.name, options: step.options + rows)
            }
    }

    /// The step of creating a Character that code gives an entry of the creation chapter for a Table it links and no
    /// derived step uses, so that the Rule makes Characters without any model: a point pool when every row has limits
    /// ("4-8") and the step says how many points there are, else one entry of a die Table or of a short list of options.
    /// `nil` for a long list.
    /// - Parameter rows: the texts of a list's entries; empty for a dice table.
    static func tableStep(tableName: String, link: String, rows: [String], stepText: String) -> RuleStep? {
        let isPool = !rows.isEmpty && rows.allSatisfy { $0.firstMatch(of: #/\d+\s*[-–]\s*\d+/#) != nil }
        if isPool, let match = stepText.firstMatch(of: #/(\d+)\s*(?i:punkte|punkten|points?|แต้ม)/#), let points = Int(match.1) {
            return RuleStep(kind: .pool, tables: [RuleStepTable(link: link)], amount: RuleStepLines.clamped(points))
        }
        guard rows.count <= 12 else { return nil }
        return RuleStep(kind: .choice, name: tableName, tables: [RuleStepTable(link: link)])
    }

    /// The Tables of a book as the step deriver reads them: the dice tables first, then the lists.
    static func derivationTables(of tables: PdfTableContent) -> [RulePdfTableContent] {
        tables.tables.map { table in
            RulePdfTableContent(name: table.name, page: table.page, rows: table.rows.map { .init(name: $0.key, content: $0.content) })
        } + tables.lists.map { list in
            RulePdfTableContent(name: list.name, page: list.page, rows: list.entries.map { .init(name: $0.name, content: $0.content) })
        }
    }

    /// `tables` with the lists the deriver read from the text added after its lists.
    static func adding(_ lists: [RulePdfTableContent], to tables: PdfTableContent) -> PdfTableContent {
        var result = PdfTableContent(
            name: tables.name, tables: tables.tables,
            lists: tables.lists + lists.map { list in
                PdfExtractedList(name: list.name, entries: list.rows.map { PdfListEntry(name: $0.name, content: $0.content) }, page: list.page)
            }
        )
        result.language = tables.language
        result.reusesExisting = tables.reusesExisting
        return result
    }

    /// The entries of one Rule: the steps of the model with their words, and the steps code derived, each at the entry
    /// whose paragraphs it comes from (several as its sub-entries), the others as entries of their own where they stand in
    /// the chapter.
    /// - Parameters:
    ///   - links: the link of each Table by its number.
    ///   - rows: the texts of the entries of each Table by its number; empty for a dice table.
    static func ruleEntries(
        of written: RulePdfWrittenChapter, derived: [RulePdfDerivedStep], links: [String], tableNames: [String],
        rows: [[String]], tablesLabel: String, listTables: Set<String> = []
    ) -> (entries: [RuleEntryModel], paragraphs: [UUID: [Int]]) {
        let derived = withConsumersLast(derived).map { item in
            var item = item
            item.step = item.step.mappingLinks { link in
                RulePdfStepDeriver.tableNumber(link).flatMap { links.indices.contains($0) ? links[$0] : nil } ?? link
            }
            // A Table that was not made has no link: the step is offered without it.
            item.step.tables.removeAll { RulePdfStepDeriver.tableNumber($0.link) != nil }
            return item
        }

        var attached: [Int: [RulePdfDerivedStep]] = [:]
        var alone: [RulePdfDerivedStep] = []
        for item in derived {
            if let place = written.steps.firstIndex(where: { $0.paragraphs.contains(item.paragraph) }) {
                attached[place, default: []].append(item)
            } else {
                alone.append(item)
            }
        }
        // A Table that became a list is taken from through the list.
        let used = Set(derived.flatMap { $0.step.tables.map(\.link) }).union(listTables)
        // The entries of one step: the step itself, and the sub-steps under it.
        func entries(
            of entry: RuleEntryModel, step: RuleStep, substeps: [RulePdfDerivedStep.Substep]
        ) -> [RuleEntryModel] {
            var entry = entry
            entry.step = step
            guard !substeps.isEmpty else { return [entry] }
            entry.kind = .group
            return [entry] + substeps.map { RuleEntryModel(id: UUID(), name: $0.title, content: "", parentId: entry.id, step: $0.step) }
        }
        let named = Set(derived.map { $0.step.name.lowercased() })

        var parts: [(paragraph: Int, entries: [RuleEntryModel], paragraphs: [Int])] = []
        for (number, step) in written.steps.enumerated() {
            let tableLinks = step.tables.compactMap { links.indices.contains($0) ? links[$0] : nil }
            var texts = [step.text]
            if !tableLinks.isEmpty {
                texts.append("\(tablesLabel) \(tableLinks.joined(separator: RulePdfLinks.separator))")
            }
            var steps = attached[number] ?? []
            if steps.isEmpty, written.chapter.kind == .creation {
                steps = step.tables.compactMap { index -> RulePdfDerivedStep? in
                    guard links.indices.contains(index), !used.contains(links[index]),
                          !named.contains(tableNames[index].lowercased()),
                          let fallback = tableStep(tableName: tableNames[index], link: links[index], rows: rows[index], stepText: step.text)
                    else { return nil }
                    return RulePdfDerivedStep(paragraph: number, title: tableNames[index], step: fallback)
                }
            }
            let title = step.title.isEmpty ? written.chapter.title : step.title
            var entry = RuleEntryModel(
                id: UUID(),
                // A heading of the book may have its number already ("1. Volk wählen").
                name: title.first?.isNumber == true ? title : "\(number + 1). \(title)",
                content: texts.filter { !$0.isEmpty }.joined(separator: "\n\n")
            )
            var result: [RuleEntryModel] = []
            if steps.count == 1 {
                result = entries(of: entry, step: steps[0].step, substeps: steps[0].substeps)
            } else if steps.isEmpty {
                result = [entry]
            } else {
                entry.kind = .group
                result = [entry] + steps.flatMap { item in
                    entries(
                        of: RuleEntryModel(id: UUID(), name: item.title, content: "", parentId: entry.id),
                        step: item.step, substeps: item.substeps
                    )
                }
            }
            parts.append((step.paragraphs.min() ?? number, result, step.paragraphs))
        }
        // A step no entry of the model covers stands where its paragraph is.
        for item in alone.sorted(by: { $0.paragraph < $1.paragraph }) {
            let entry = RuleEntryModel(id: UUID(), name: item.title, content: "")
            let place = parts.lastIndex { $0.paragraph <= item.paragraph }.map { $0 + 1 } ?? 0
            parts.insert((item.paragraph, entries(of: entry, step: item.step, substeps: item.substeps), [item.paragraph]), at: place)
        }
        var paragraphs: [UUID: [Int]] = [:]
        for part in parts {
            for entry in part.entries { paragraphs[entry.id] = part.paragraphs }
        }
        return (parts.flatMap(\.entries), paragraphs)
    }

    /// A choice that spends points (talents for talent points) stands after every step that gives them.
    static func withConsumersLast(_ steps: [RulePdfDerivedStep]) -> [RulePdfDerivedStep] {
        steps.map { item in
            guard !item.step.countFrom.isEmpty else { return item }
            let points = item.step.countFrom.lowercased()
            var item = item
            let feeders = steps.filter { other in
                (other.step.kind == .add && other.step.options.contains { $0.lowercased() == points })
                    || (other.step.kind == .spend && other.step.costs.contains { $0.name.lowercased() == points })
            }
            item.paragraph = max(item.paragraph, feeders.map(\.paragraph).max() ?? item.paragraph)
            return item
        }
    }

    /// What is made with "Make Tables" off: only the Tables a step links to, so that character creation still has its
    /// races, classes and points, and those of `keeping`. The steps' table numbers (dice tables first, then lists) are
    /// rewritten to fit, those of the derived steps too.
    static func linkedTables(
        of tables: PdfTableContent, in chapters: [RulePdfWrittenChapter], derivation: RulePdfDerivation = RulePdfDerivation(),
        keeping: Set<Int> = []
    ) -> (tables: PdfTableContent, chapters: [RulePdfWrittenChapter], derivation: RulePdfDerivation) {
        let derived = (derivation.creation + derivation.levelUp).flatMap { $0.step.tables.compactMap { RulePdfStepDeriver.tableNumber($0.link) } }
        let linked = Set(chapters.flatMap { $0.steps.flatMap(\.tables) } + derived).union(keeping)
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
        func renumberedSteps(_ steps: [RulePdfDerivedStep]) -> [RulePdfDerivedStep] {
            steps.map { derived in
                var derived = derived
                derived.step = derived.step.mappingLinks { link in
                    RulePdfStepDeriver.tableNumber(link).flatMap { numbers[$0] }.map(RulePdfStepDeriver.tableLink) ?? link
                }
                return derived
            }
        }
        var changed = derivation
        changed.creation = renumberedSteps(derivation.creation)
        changed.levelUp = renumberedSteps(derivation.levelUp)
        return (needed, renumbered, changed)
    }

    private static func tablesLabel(in language: OutputLanguage) -> String {
        var label = LocalizedStringResource("Tables:", bundle: .module)
        label.locale = Locale(identifier: language.id)
        return String(localized: label)
    }

    /// The extractor of this module: the entries of a Rule are the text it is analyzed from.
    @MainActor
    var summaryExtractor: ImportedSummaryExtractor {
        ImportedSummaryExtractor(module: .rule, itemController: itemController, editController: editController)
    }

    /// The first step of the save, in the library also during a game: the tables and the rules a PDF was read into. The Tables
    /// are the ones "New Table from PDF" makes. Each chapter is a Rule tagged with its kind, an entry for each step with the
    /// links to the Tables the step uses; the Rules go into a folder named like the PDF. Nothing is saved before this call, so
    /// a cancelled import leaves nothing behind. The Tables chosen in `lists` also become list Rules, one for each name.
    /// With monsters to add, the Rule for new characters gets its blueprint Character.
    @MainActor
    func saveRules(
        _ content: PdfRuleContent, chapters: [RulePdfWrittenChapter], lists: CharacterRuleListImportChoice? = nil,
        reporter: RulePdfSaveReporter
    ) async -> RulePdfSavedRules {
        guard let tableRoot, characterRoot != nil else { return RulePdfSavedRules() }
        let pdfName = content.name.trimmingCharacters(in: .whitespacesAndNewlines)

        // What the import takes from the library: it is not filed, not described and never deleted with the import.
        var reuse = ImportReuse()

        // What code can read of the steps from the book's Tables and sentences.
        var derivation = RulePdfStepDeriver.derive(
            chapters: chapters.map(\.chapter), tables: Self.derivationTables(of: content.tables), text: content.text,
            language: content.language.id
        )
        // The Tables first, so the steps can link them.
        var found = Self.adding(derivation.lists, to: content.tables)
        var chapters = chapters
        // The choice counts the Tables as the book was read; those read from the text stand after them.
        let chosen = (lists?.selection ?? []).sorted()
        var positions = Dictionary(uniqueKeysWithValues: (0..<found.count).map { ($0, $0) })
        if !content.makesTables {
            let linked = (derivation.creation + derivation.levelUp).flatMap { $0.step.tables.compactMap { RulePdfStepDeriver.tableNumber($0.link) } }
            let kept = Set(chapters.flatMap { $0.steps.flatMap(\.tables) } + linked + chosen)
            positions = Dictionary(uniqueKeysWithValues: (0..<found.count).filter(kept.contains).enumerated().map { ($0.element, $0.offset) })
            (found, chapters, derivation) = Self.linkedTables(of: found, in: chapters, derivation: derivation, keeping: Set(chosen))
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
            var item = RuleReviewItem(
                kind: .table, itemId: table.id, name: table.name, page: table.page, areas: areas,
                link: LinkBuilder.markdown(name: table.name, module: .table, itemId: table.id)
            )
            item.diceId = table.madeDiceId
            tableItems.append(item)
            reporter.made(item)
        }

        // A book is one game system, and its Rules stand in a folder of its name. Only there a Rule is reused or updated,
        // so the Rules of one system are never taken for another's.
        let folderName = pdfName.isEmpty ? String(localized: "Rules from PDF", bundle: .module) : pdfName
        let folderIds = content.reusesExisting ? ruleFolders(named: folderName) : []

        var ruleItems: [RuleReviewItem] = []
        var models: [(model: RuleModel, written: RulePdfWrittenChapter)] = []
        let tableLinks = tableItems.map { $0.link ?? "" }
        let tableNames = tableItems.map(\.name)

        // The list Rules first: the steps take from them.
        var listModels: [RuleModel] = []
        var listItems: [RuleReviewItem] = []
        var listTableLinks: Set<String> = []
        if let lists {
            // Named as in the book: a second Table of a name is saved with a number, which is nothing to name a list by.
            let chosenTables = chosen.compactMap { index -> (name: String, candidate: Int, table: RuleReviewItem)? in
                guard let position = positions[index], tableItems.indices.contains(position) else { return nil }
                let name = lists.candidates[index].name
                return (name.isEmpty ? tableItems[position].name : name, index, tableItems[position])
            }
            let made = listRules(
                of: chosenTables, choice: lists, pdfName: pdfName, language: content.language,
                folderIds: folderIds, reuse: &reuse
            )
            listModels = made.models
            listItems = made.items
            listTableLinks = Set(chosenTables.compactMap(\.table.link))
            let madeLists = made.items.compactMap { item -> RulePdfMadeList? in
                guard let first = chosenTables.first(where: {
                    ImportMatcher.normalizedName($0.name) == ImportMatcher.normalizedName(item.name)
                }) else { return nil }
                return RulePdfMadeList(
                    link: LinkBuilder.markdown(name: item.name, module: .rule, itemId: item.itemId),
                    plan: lists.plan(of: first.candidate)
                )
            }
            let lastParagraph = chapters.first { $0.chapter.kind == .creation }.map { max(0, $0.chapter.paragraphs.count - 1) } ?? 0
            derivation = Self.usingLists(
                derivation, names: tableNames, lists: madeLists, lastParagraph: lastParagraph, language: content.language.id
            )
        }

        let tableRows = (0..<found.count).map { index -> [String] in
            let list = index - found.tables.count
            return found.lists.indices.contains(list) ? found.lists[list].entries.map(\.content) : []
        }
        for written in chapters {
            let derived = written.chapter.kind == .creation ? derivation.creation : derivation.levelUp
            let (entries, paragraphs) = Self.ruleEntries(
                of: written, derived: derived, links: tableLinks, tableNames: tableNames, rows: tableRows,
                tablesLabel: Self.tablesLabel(in: content.language), listTables: listTableLinks
            )
            let entryAreas = paragraphs.mapValues { RulePdfAreas.areas(ofParagraphs: $0, in: written.chapter) }
            // Tagged from the start: the tag is how the Rule is found, also when the app is closed before the descriptions.
            let model = RuleModel(
                id: UUID(),
                name: written.chapter.title,
                description: ImportedSourceNote.text(page: written.chapter.firstPage, pdfName: pdfName, language: content.language),
                tags: [written.chapter.kind.tag],
                entries: entries
            )
            let areas = RulePdfAreas.areas(ofParagraphs: Array(written.chapter.paragraphs.indices), in: written.chapter)
            if let existing = useExistingRule(
                named: model.name, kind: written.chapter.kind, in: folderIds, excluding: Set(ruleItems.map(\.itemId))
            ) {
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

        ruleItems += listItems
        // A list of the library is there already; the new ones are reported once they are saved.
        listItems.filter { item in !listModels.contains { $0.id == item.itemId } }.forEach(reporter.made)

        var folderId = folderIds.first
        if folderId == nil, !models.isEmpty || !listModels.isEmpty {
            let folder = RuleModel(id: UUID(), name: folderName, category: .folder)
            itemController.replaceImportedModel(model: folder, isInsert: true, forceSave: true)
            folderId = folder.id
        }
        for model in models.map(\.model) + listModels {
            // Registers the links to the Tables, so that they follow a rename and go with a deletion.
            itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
            if let folderId { editController.addItem(itemId: model.id, parentId: folderId) }
            if let item = ruleItems.first(where: { $0.itemId == model.id }) { reporter.made(item) }
        }

        var saved = RulePdfSavedRules(
            madeRules: models.map {
                RulePdfSavedRules.MadeRule(id: $0.model.id, kind: $0.written.chapter.kind, page: $0.written.chapter.firstPage)
            },
            tables: tables
        )
        var blueprintItems: [RuleReviewItem] = []
        if content.makesCharacters, !content.creatures.isEmpty,
           let item = blueprintItem(of: ruleItems, chapters: chapters, reuse: &reuse) {
            saved.blueprintId = item.itemId
            blueprintItems = [item]
            reporter.made(item)
        }
        // Edits wait in a queue for the next save: what was saved and merged must not be lost when the app is closed while
        // the blueprint is changed.
        await itemController.save()

        saved.result = RulePdfImportResult(items: ruleItems + blueprintItems + tableItems, reuse: reuse)
        return saved
    }

    /// The blueprint of the Rule for new characters among `ruleItems`, made when it has none. One the Rule had is recorded as
    /// reused: it stays when the import is discarded.
    /// - Returns: its review item; `nil` without such a Rule or without steps to make a blueprint of.
    @MainActor
    private func blueprintItem(
        of ruleItems: [RuleReviewItem], chapters: [RulePdfWrittenChapter], reuse: inout ImportReuse
    ) -> RuleReviewItem? {
        guard let characterRoot,
              let place = chapters.firstIndex(where: { $0.chapter.kind == .creation }),
              ruleItems.indices.contains(place) else { return nil }
        let rule = ruleItems[place]
        let id: UUID
        if let named = characterRoot.namedBlueprint(ofRule: rule.itemId) {
            id = named
            characterRoot.fileBlueprint(id, ofRule: rule.itemId)
            reuse.record(id, .reused)
        } else {
            let entryIds = Set(itemController.itemSync(for: rule.itemId, noGame: true)?.entries.map(\.childId) ?? [])
            guard let made = characterRoot.blueprintCharacter(ofRule: rule.itemId) else { return nil }
            id = made
            // The step that names the blueprint leaves a Rule of the library again with the import.
            if reuse.keeps(rule.itemId) {
                let added = (itemController.itemSync(for: rule.itemId, noGame: true)?.entries ?? [])
                    .filter { !entryIds.contains($0.childId) }
                    .map { ImportAddition(itemId: rule.itemId, entryId: $0.childId) }
                if !added.isEmpty { reuse.record(rule.itemId, .merged(added: added)) }
            }
        }
        return RuleReviewItem(
            kind: .character, itemId: id, name: characterRoot.templateName(for: id), page: rule.page, areas: rule.areas
        )
    }

    /// The second step of the save: each stat block becomes a Character, a copy of the blueprint with its values, or without a
    /// blueprint the Character "New Monsters & NPCs from PDF" makes; its portrait is a Photo. Then everything the import made
    /// gets its description and tags.
    /// - Parameter addsMonsters: `false` when the user skipped the monsters.
    @MainActor
    func finishImport(
        _ saved: RulePdfSavedRules, content: PdfRuleContent, addsMonsters: Bool, reporter: RulePdfSaveReporter
    ) async -> RulePdfImportResult {
        guard let tableRoot, let characterRoot, let photoRoot else { return saved.result }
        let pdfName = content.name.trimmingCharacters(in: .whitespacesAndNewlines)
        var reuse = saved.result.reuse

        var characterItems: [RuleReviewItem] = []
        var described: [CharacterPdfImportedCreature] = []
        if addsMonsters, content.makesCharacters, !content.creatures.isEmpty {
            var creatures = content.creatures
            creatures.reusesExisting = content.reusesExisting
            let imported = await characterRoot.importPdfCreatures(creatures, blueprintId: saved.blueprintId)
            for creature in content.creatures.creatures {
                guard let imported = imported[creature.segmentIndex] else { continue }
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

        // The description replaces the tags: the kind tag goes back as soon as a description is there, not only at the end.
        func restoreKindTags() {
            for rule in saved.madeRules {
                guard let model = itemController.itemSync(for: rule.id), !rule.kind.isTagged(in: model.tags) else { continue }
                editController.reset(name: nil, description: nil, tags: model.tags + [rule.kind.tag], itemId: rule.id, forceSave: true)
            }
        }

        // Photos first: the text of a Character has the description of its portrait.
        if content.describesItems {
            await ImportedSummaryExtractor.run(
                [
                    ImportedSummaryExtractor.Group(
                        extractor: summaryExtractor,
                        items: saved.madeRules.map { ImportedSummaryExtractor.Item(id: $0.id, page: $0.page) }
                    ),
                    photoRoot.summaryGroup(
                        of: described.filter { !$0.isPhotoReused }.compactMap { creature in creature.photoId.map { ($0, creature.page) } }
                    ),
                    ImportedSummaryExtractor.Group(
                        extractor: characterRoot.summaryExtractor,
                        items: described.filter(\.origin.isMade).map { ImportedSummaryExtractor.Item(id: $0.id, page: $0.page) }
                    ),
                    tableRoot.summaryGroup(of: saved.tables.filter(\.origin.isMade)),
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
        await itemController.save()

        let items = saved.result.items
        return RulePdfImportResult(
            items: items.filter { $0.kind != .table } + characterItems + items.filter { $0.kind == .table }, reuse: reuse
        )
    }

    /// The list Rules of the saved Tables `tables`: one for each `name`, its entries linked to their rows. A list of that
    /// name in the folders `folderIds` of the book gets the entries it lacks instead.
    /// - Returns: the Rules that are still to be saved, and the review items of all of them.
    @MainActor
    private func listRules(
        of tables: [(name: String, candidate: Int, table: RuleReviewItem)], choice: CharacterRuleListImportChoice,
        pdfName: String, language: OutputLanguage, folderIds: [UUID], reuse: inout ImportReuse
    ) -> (models: [RuleModel], items: [RuleReviewItem]) {
        guard let characterRoot else { return ([], []) }
        var models: [RuleModel] = []
        var items: [RuleReviewItem] = []
        let named = Dictionary(grouping: tables) { ImportMatcher.normalizedName($0.name) }
        var seen = Set<String>()
        for (name, _, table) in tables where seen.insert(ImportMatcher.normalizedName(name)).inserted {
            let existing = libraryRules(named: name, in: folderIds)
                .first { rule in rule.entries.contains { $0.step?.kind == .listEntry } }
            let known = (existing?.entries ?? []).map { CharacterCreationRule.Step(id: $0.id, title: $0.name, text: "") }
            var steps: [CharacterCreationRule.Step] = []
            for same in named[ImportMatcher.normalizedName(name)] ?? [] {
                steps += characterRoot.listSteps(
                    ofTable: same.table.itemId, link: same.table.link ?? "", candidate: same.candidate, choice: choice,
                    existing: known + steps
                )
            }
            let entries = steps.map { RuleEntryModel(id: $0.id, name: $0.title, content: $0.text, step: $0.step) }
            let ruleId: UUID
            if let existing {
                let added = itemController.addImportedEntries(entries, to: existing.id)
                reuse.record(existing.id, added.isEmpty ? .reused : .merged(added: added))
                ruleId = existing.id
            } else {
                guard !entries.isEmpty else { continue }
                let model = RuleModel(
                    id: UUID(), name: name,
                    description: ImportedSourceNote.text(page: table.page, pdfName: pdfName, language: language),
                    tags: ["list"], entries: entries
                )
                models.append(model)
                ruleId = model.id
            }
            items.append(RuleReviewItem(kind: .rule, itemId: ruleId, name: existing?.name ?? name, page: table.page, areas: table.areas))
        }
        return (models, items)
    }

    /// The folders of the Rules named `name`.
    @MainActor
    private func ruleFolders(named name: String) -> [UUID] {
        let wanted = ImportMatcher.normalizedName(name)
        return itemController.itemDataModel.items.filter { id in
            guard let rule = itemController.itemSync(for: id, noGame: true), rule.isFolder, !rule.isHidden else { return false }
            return ImportMatcher.normalizedName(rule.name) == wanted
        }
    }

    /// The Rules named `name` in one of the folders `folderIds`.
    @MainActor
    private func libraryRules(named name: String, in folderIds: [UUID], excluding: Set<UUID> = []) -> [RuleModel] {
        guard !folderIds.isEmpty else { return [] }
        return itemController.importCandidates(named: name, excluding: excluding)
            .filter { rule in rule.parentId.map(folderIds.contains) == true }
    }

    /// The Rule of the book's folders that stands for a new one: one of the same name and chapter kind. It is kept as it
    /// is: the model words the steps of a chapter differently each time, so adding the ones it seems to lack would write
    /// its steps twice. `nil` when a new one has to be saved.
    @MainActor
    private func useExistingRule(
        named name: String, kind: RulePdfChapterKind, in folderIds: [UUID], excluding: Set<UUID>
    ) -> RuleModel? {
        libraryRules(named: name, in: folderIds, excluding: excluding).first { kind.isTagged(in: $0.tags) }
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
