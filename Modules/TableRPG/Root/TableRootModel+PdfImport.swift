// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import DiceRPG
import Foundation
import GeneratorRPG
import PdfRPG

extension TableRootModel {
    /// The real modules behind "New Table from PDF": the PDF module's reader and this module's save.
    @MainActor
    var pdfImportSteps: TablePdfImportSteps {
        TablePdfImportSteps(
            read: { [pdfRoot] pdfId, progress in
                try await pdfRoot.tableContent(for: pdfId, progress: progress)
            },
            save: { [weak self] content in
                await self?.saveImportedTables(content)
            },
            addBookmarks: { [pdfRoot] pdfId, tables in
                // In the order of the PDF, so the bookmark list reads like the book.
                let sections = tables.enumerated()
                    .sorted { ($0.element.page, $0.offset) < ($1.element.page, $1.offset) }
                    .map { PdfSection(heading: $0.element.name, summary: "", pageNumber: $0.element.page) }
                await pdfRoot.addBookmarks(sections, to: pdfId)
            },
            describe: { [weak self] outcome, progress in
                guard let self else { return }
                await ImportedSummaryExtractor.run(
                    [summaryGroup(of: outcome.tables.filter(\.origin.isMade))], pdfName: outcome.pdfName, language: outcome.language,
                    progress: progress
                )
            }
        )
    }

    /// The extractor of this module: the entries of a table are the text it is analyzed from.
    @MainActor
    var summaryExtractor: ImportedSummaryExtractor {
        ImportedSummaryExtractor(module: .table, itemController: itemController, editController: editController)
    }

    /// The tables of an import, to be described: name, description and tags are generated in the language of the PDF.
    @MainActor
    public func summaryGroup(of tables: [TablePdfImportedTable]) -> ImportedSummaryExtractor.Group {
        ImportedSummaryExtractor.Group(
            extractor: summaryExtractor,
            items: tables.map { ImportedSummaryExtractor.Item(id: $0.id, page: $0.page, checks: $0.checks) }
        )
    }

    /// Saves the tables a PDF was read into, in the library also during a game. The tables go into a folder
    /// named like the PDF (a lone table is not put in a folder). A dice table has entries named by their rolls
    /// (`7`, `2-3`) and uses a Dice item of the table's die, found by its notation or made. A list has an entry
    /// for each name and its text, in the order of the PDF.
    /// Nothing is saved before this call, so a cancelled import leaves nothing behind.
    @MainActor
    func saveImportedTables(_ content: PdfTableContent) async -> TablePdfImportOutcome? {
        guard !content.isEmpty else { return nil }
        let pdfName = content.name.trimmingCharacters(in: .whitespacesAndNewlines)

        var diceIds: [String: UUID] = [:]
        let diceBefore = Set(diceRoot.itemControllable.itemDataModel.items)
        // The Tables to make; `imported` has these and the ones of the library that stand for one of the PDF.
        var models: [TableModel] = []
        var imported: [TablePdfImportedTable] = []
        var names = Set<String>()
        var used = Set<UUID>()

        /// Takes a Table of the library for the one of the PDF when it may, else keeps it to be made.
        func add(
            name: String, hasOwnName: Bool, die: String?, rows: [(name: String, content: String)], page: Int, checks: [String],
            make: ([TableEntryModel]) async -> TableModel
        ) async {
            let entries = rows.map { TableEntryModel(id: UUID(), name: $0.name, content: $0.content) }
            if content.reusesExisting,
               let found = useExisting(name: name, mayMerge: hasOwnName, die: die, entries: entries, excluding: used) {
                used.insert(found.id)
                imported.append(TablePdfImportedTable(id: found.id, name: found.name, page: page, checks: checks, origin: found.origin))
                return
            }
            let model = await make(entries)
            used.insert(model.id)
            models.append(model)
            var table = TablePdfImportedTable(id: model.id, name: name, page: page, checks: checks)
            table.madeDiceId = model.diceId.flatMap { diceBefore.contains($0) ? nil : $0 }
            imported.append(table)
        }

        for table in content.tables {
            let name = Self.uniqueName(table.name.isEmpty ? Self.fallbackName(page: table.page) : table.name, in: &names)
            await add(
                name: name, hasOwnName: !table.name.isEmpty, die: table.die.flatMap { DiceExpression($0)?.text },
                rows: table.rows.map { ($0.key, $0.content) }, page: table.page, checks: Self.checks(of: table)
            ) { entries in
                TableModel(
                    id: UUID(),
                    name: name,
                    description: Self.description(of: table, pdfName: pdfName),
                    tableType: .dice,
                    diceId: await diceId(for: table.die, cache: &diceIds),
                    entries: entries
                )
            }
        }

        for list in content.lists {
            let name = Self.uniqueName(list.name.isEmpty ? Self.fallbackName(listOnPage: list.page) : list.name, in: &names)
            await add(
                name: name, hasOwnName: !list.name.isEmpty, die: nil,
                rows: list.entries.map { ($0.name, $0.content) }, page: list.page, checks: Self.checks(of: list)
            ) { entries in
                TableModel(
                    id: UUID(),
                    name: name,
                    description: Self.description(of: list, pdfName: pdfName),
                    tableType: .list,
                    entries: entries
                )
            }
        }

        var folder: TableModel?
        if models.count > 1 {
            let model = TableModel(
                id: UUID(),
                name: pdfName.isEmpty ? String(localized: "Tables from PDF", bundle: .module) : pdfName,
                category: .folder,
                entries: []
            )
            itemController.replace(model: model, isInsert: true, forceSave: true)
            folder = model
        }
        for model in models {
            // Registers the link to the Dice made for the Table.
            itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
            if let folder { editController.addItem(itemId: model.id, parentId: folder.id) }
        }
        // What the alert names and "Go to the tables" opens is what was made, not a Table the library had already.
        guard let first = imported.first(where: { table in models.contains { $0.id == table.id } }) ?? imported.first else {
            return nil
        }
        return TablePdfImportOutcome(
            folderId: folder?.id,
            firstTableId: first.id,
            folderName: folder?.name ?? first.name,
            tableCount: models.count,
            hasWarnings: content.tables.contains { !$0.isClean } || content.lists.contains { !$0.isClean },
            tables: imported,
            pdfName: pdfName,
            language: content.language
        )
    }

    /// The tables of a PDF that another import read (the sections of an Adventure that are tables), saved like "New Table
    /// from PDF" does: in a folder named like the PDF, dice tables with a Dice item. Gives each table with its page, so the
    /// caller can link it.
    @MainActor
    public func importPdfTables(_ content: PdfTableContent) async -> [TablePdfImportedTable] {
        await saveImportedTables(content)?.tables ?? []
    }

    /// Deletes the Dice of `ids` that no Table rolls, after the Tables an import made them for were deleted.
    @MainActor
    public func deleteUnusedDice(_ ids: Set<UUID>) async {
        guard !ids.isEmpty else { return }
        let used = Set(itemController.itemDataModel.items.compactMap { itemController.itemSync(for: $0, noGame: true)?.diceId })
        for id in ids.subtracting(used) {
            await diceRoot.editControllable.delete(itemId: id)
        }
    }

    /// The Table of the library that stands for one of the PDF: an equal one, or one of the same name and die, which gets
    /// the entries it lacks. `nil` when a new one has to be made.
    /// - Parameter die: the notation of a dice table's die; `nil` for a list.
    @MainActor
    private func useExisting(
        name: String, mayMerge: Bool, die: String?, entries: [TableEntryModel], excluding: Set<UUID>
    ) -> (id: UUID, name: String, origin: ImportOrigin)? {
        let candidates = itemController.importCandidates(named: name, excluding: excluding)
        guard !candidates.isEmpty else { return nil }
        let new = ImportContent(
            kind: die.map { "dice \($0)" } ?? "list", entries: entries.map { ImportContent.Entry(name: $0.name, text: $0.content) }
        )
        // A dice table's entry names are its rolls, the same in any table with the die: more than half of the rolls both have
        // must read the same for it to be the same table.
        let match = ImportMatcher.match(
            new, among: candidates.map { ($0.id, importContent(of: $0)) }, mayMerge: mayMerge,
            minimumAgreement: die == nil ? 0 : 0.5, namesAreRolls: die != nil
        )
        switch match {
        case .none:
            return nil
        case .equal(let id):
            return candidates.first { $0.id == id }.map { ($0.id, $0.name, .reused) }
        case .differs(let id, let missing):
            guard let existing = candidates.first(where: { $0.id == id }) else { return nil }
            let added = itemController.addImportedEntries(missing.map { entries[$0] }, to: id)
            return (id, existing.name, added.isEmpty ? .reused : .merged(added: added))
        }
    }

    @MainActor
    private func importContent(of model: TableModel) -> ImportContent {
        var kind = "list"
        if model.tableType == .dice {
            let dice = model.diceId.flatMap { diceRoot.itemControllable.itemSync(for: $0) as? DiceModel }
            kind = "dice \(dice?.inlineText ?? "")"
        }
        return ImportContent(kind: kind, entries: model.entries.map { ImportContent.Entry(name: $0.name, text: $0.content) })
    }

    /// A new list Table named `name` without entries (the review of an Adventure from PDF makes one from the text of an entry
    /// and adds the entry). Saved in the library also during a game.
    /// - Returns: the id of the Table.
    @MainActor
    public func addTable(named name: String) -> UUID {
        let model = TableModel(id: UUID(), name: name, tableType: .list, entries: [])
        itemController.replace(model: model, isInsert: true, forceSave: true)
        return model.id
    }

    /// The Tables `ids` (with the page they come from) to be described, like the ones an import made.
    @MainActor
    public func summaryGroup(ofTables tables: [(id: UUID, page: Int?)]) -> ImportedSummaryExtractor.Group {
        ImportedSummaryExtractor.Group(
            extractor: summaryExtractor,
            items: tables.map { ImportedSummaryExtractor.Item(id: $0.id, page: $0.page) }
        )
    }

    /// The Dice item of `die` (`W20`, `5W20`): one with that notation, or a new one. `nil` when the die is unknown.
    @MainActor
    private func diceId(for die: String?, cache: inout [String: UUID]) async -> UUID? {
        guard let die, let expression = DiceExpression(die) else { return nil }
        if let id = cache[expression.text] { return id }
        let controller = diceRoot.itemControllable
        for itemId in controller.itemDataModel.items {
            guard let dice = controller.itemSync(for: itemId) as? DiceModel,
                  !dice.isHidden, !dice.specialCategory,
                  dice.inlineText == expression.text else { continue }
            cache[expression.text] = dice.id
            return dice.id
        }
        var dice: [DieModel] = []
        for term in expression.terms {
            for _ in 0..<term.count { dice.append(DieModel(id: UUID(), die: RawDie(text: "d\(term.sides)"))) }
        }
        let model = DiceModel(id: UUID(), name: expression.text, category: .rules, dice: dice, modifier: Double(expression.modifier))
        await controller.insertNew(model: model, forceSave: true)
        cache[expression.text] = model.id
        return model.id
    }

    /// A table of the PDF without a name is named after its page.
    private static func fallbackName(page: Int) -> String {
        String(localized: "Table on page \(page)", bundle: .module)
    }

    /// A list of the PDF without a name is named after its page.
    private static func fallbackName(listOnPage page: Int) -> String {
        String(localized: "List on page \(page)", bundle: .module)
    }

    /// `name`, or `name 2`, `name 3` when a table of this import already has it.
    static func uniqueName(_ name: String, in used: inout Set<String>) -> String {
        var candidate = name
        var number = 2
        while !used.insert(candidate).inserted {
            candidate = "\(name) \(number)"
            number += 1
        }
        return candidate
    }

    /// What the table is, where it comes from, and what to check. This is what the table has until "Extract Information"
    /// has written its description (it needs Apple Intelligence).
    static func description(of table: PdfExtractedTable, pdfName: String) -> String {
        var lines: [String] = []
        if !table.detail.isEmpty { lines.append(table.detail) }
        lines.append(pdfName.isEmpty
            ? String(localized: "From page \(table.page) of a PDF.", bundle: .module)
            : String(localized: "From page \(table.page) of \(pdfName).", bundle: .module))
        lines += checks(of: table)
        return lines.joined(separator: "\n")
    }

    /// What the list is, where it comes from, and what to check.
    static func description(of list: PdfExtractedList, pdfName: String) -> String {
        var lines: [String] = []
        if !list.note.isEmpty { lines.append(list.note) }
        lines.append(pdfName.isEmpty
            ? String(localized: "From page \(list.page) of a PDF.", bundle: .module)
            : String(localized: "From page \(list.page) of \(pdfName).", bundle: .module))
        lines += checks(of: list)
        return lines.joined(separator: "\n")
    }

    /// What to check about a table: the lines that stay under the generated description.
    static func checks(of table: PdfExtractedTable) -> [String] {
        table.issues.compactMap(Self.text(of:))
    }

    /// What to check about a list.
    static func checks(of list: PdfExtractedList) -> [String] {
        list.issues.map { issue in
            switch issue {
            case let .emptyContent(name):
                String(localized: "Check the list: the entry \(name) has no text.", bundle: .module)
            case let .duplicateName(name):
                String(localized: "Check the list: the name \(name) is used twice.", bundle: .module)
            }
        }
    }

    private static func text(of issue: PdfTableIssue) -> String? {
        switch issue {
        case let .missingRolls(range):
            range.count == 1
                ? String(localized: "Check the table: no entry for the roll \(range.lowerBound).", bundle: .module)
                : String(localized: "Check the table: no entry for the rolls \(range.lowerBound) to \(range.upperBound).", bundle: .module)
        case let .overlappingRolls(key):
            String(localized: "Check the table: the roll \(key) is listed twice.", bundle: .module)
        case let .incompleteRolls(highest, expected):
            String(localized: "Check the table: the entries end at \(highest), the die gives up to \(expected).", bundle: .module)
        case let .rollsOutsideDie(key):
            String(localized: "Check the table: the roll \(key) is not possible with the die.", bundle: .module)
        case let .emptyResult(key):
            String(localized: "Check the table: the entry \(key) has no text.", bundle: .module)
        case .dieInferred:
            String(localized: "The PDF names no die; it was taken from the rolls.", bundle: .module)
        }
    }
}

#endif
