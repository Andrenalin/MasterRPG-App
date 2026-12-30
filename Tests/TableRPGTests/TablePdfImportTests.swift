// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
@testable import DiceRPG
import Foundation
import GeneratorRPG
@testable import PdfRPG
import Testing

@testable import TableRPG

@MainActor
@Suite("Table from PDF")
struct TablePdfImportTests {
    private func extracted(
        _ name: String, die: String? = "W20", detail: String = "", page: Int = 1,
        rows: [(String, ClosedRange<Int>, String)]? = nil, issues: [PdfTableIssue] = []
    ) -> PdfExtractedTable {
        let rows = rows ?? [("1-10", 1...10, "Schwert"), ("11-20", 11...20, "Schild")]
        return PdfExtractedTable(
            name: name, detail: detail, die: die,
            rows: rows.map { PdfTableRow(key: $0.0, content: $0.2, rolls: $0.1) },
            page: page, issues: issues
        )
    }

    // MARK: - Model

    private func steps(
        tables: [PdfExtractedTable], outcome: TablePdfImportOutcome? = nil, saved: SavedCounter = SavedCounter()
    ) -> TablePdfImportSteps {
        TablePdfImportSteps(
            read: { _, progress in
                progress(TablePdfProgress(completed: 1, total: 2))
                return PdfTableContent(name: "Regeln", tables: tables)
            },
            save: { _ in
                saved.count += 1
                return outcome
            }
        )
    }

    @MainActor final class SavedCounter { var count = 0 }

    private let outcome = TablePdfImportOutcome(folderId: UUID(), firstTableId: UUID(), folderName: "Regeln", tableCount: 2, hasWarnings: false)

    private func waitUntilDone(_ model: TablePdfImportModel) async {
        #expect(await awaitCondition { !model.isRunning })
    }

    @Test("The PDF is chosen first; the import starts when the choice sheet has closed")
    func startsAfterSheetDismiss() async throws {
        let saved = SavedCounter()
        let model = TablePdfImportModel(steps: steps(tables: [extracted("A")], outcome: outcome, saved: saved))
        model.begin()
        #expect(model.isChoosing)

        model.choosePdf(UUID())
        #expect(!model.isChoosing)
        #expect(model.phase == .idle)

        model.sheetDidDismiss()
        #expect(model.isRunning)
        await waitUntilDone(model)
        #expect(model.phase == .finished(outcome))
        #expect(saved.count == 1)
    }

    @Test("Without a choice the sheet's dismissal starts nothing")
    func cancelChoosing() {
        let model = TablePdfImportModel(steps: steps(tables: [extracted("A")], outcome: outcome))
        model.begin()
        model.cancelChoosing()
        model.sheetDidDismiss()
        #expect(model.phase == .idle)
        #expect(!model.isChoosing)
    }

    @Test("A PDF without tables fails with a message and saves nothing")
    func noTables() async {
        let saved = SavedCounter()
        let model = TablePdfImportModel(steps: steps(tables: [], outcome: outcome, saved: saved))
        model.start(pdfId: UUID())
        await waitUntilDone(model)
        guard case let .failed(message) = model.phase else { Issue.record("not failed: \(model.phase)"); return }
        #expect(!message.isEmpty)
        #expect(saved.count == 0)
    }

    @Test("A save that gives nothing back fails")
    func notSaved() async {
        let model = TablePdfImportModel(steps: steps(tables: [extracted("A")], outcome: nil))
        model.start(pdfId: UUID())
        await waitUntilDone(model)
        guard case .failed = model.phase else { Issue.record("not failed: \(model.phase)"); return }
    }

    @Test("Cancel ends a running import without saving")
    func cancel() async {
        let saved = SavedCounter()
        let slow = TablePdfImportSteps(
            read: { _, _ in
                try await Task.sleep(for: .seconds(30))
                return PdfTableContent(name: "x", tables: [])
            },
            save: { _ in saved.count += 1; return nil }
        )
        let model = TablePdfImportModel(steps: slow)
        model.start(pdfId: UUID())
        #expect(model.isRunning)
        model.cancel()
        #expect(model.phase == .idle)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(saved.count == 0)
        #expect(model.phase == .idle)
    }

    @Test("After the save the tables are bookmarked in the PDF, then described")
    func bookmarksThenDescribes() async {
        let first = UUID(), second = UUID()
        let made = TablePdfImportOutcome(
            folderId: UUID(), firstTableId: first, folderName: "Regeln", tableCount: 2, hasWarnings: false,
            tables: [
                TablePdfImportedTable(id: first, name: "A", page: 3),
                TablePdfImportedTable(id: second, name: "B", page: 5)
            ]
        )
        let pdfId = UUID()
        let log = StepLog()
        var custom = steps(tables: [extracted("A")], outcome: made)
        custom.addBookmarks = { id, tables in
            log.events.append("bookmarks \(id == pdfId) \(tables.map(\.name))")
        }
        custom.describe = { outcome, progress in
            log.events.append("describe \(outcome.tables.map(\.id) == [first, second])")
            progress(1, 2)
            progress(2, 2)
        }
        let model = TablePdfImportModel(steps: custom)
        model.start(pdfId: pdfId)
        await waitUntilDone(model)
        #expect(log.events == ["bookmarks true [\"A\", \"B\"]", "describe true"])
        #expect(model.phase == .finished(made))
        #expect(!model.isDescribing)
    }

    @Test("Cancel while the tables are described ends with the saved tables")
    func cancelWhileDescribing() async {
        let made = TablePdfImportOutcome(
            folderId: nil, firstTableId: UUID(), folderName: "A", tableCount: 1, hasWarnings: false,
            tables: [TablePdfImportedTable(id: UUID(), name: "A", page: 1)]
        )
        var custom = steps(tables: [extracted("A")], outcome: made)
        custom.describe = { _, progress in
            progress(0, 1)
            try? await Task.sleep(for: .seconds(30))
        }
        let model = TablePdfImportModel(steps: custom)
        model.start(pdfId: UUID())
        #expect(await awaitCondition { model.isDescribing })
        model.cancel()
        #expect(model.phase == .finished(made))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(model.phase == .finished(made))
        #expect(!model.isDescribing)
    }

    @Test("Cancel while the tables are saved lets the save finish and ends with them, without descriptions")
    func cancelWhileSaving() async throws {
        let made = TablePdfImportOutcome(
            folderId: nil, firstTableId: UUID(), folderName: "A", tableCount: 1, hasWarnings: false,
            tables: [TablePdfImportedTable(id: UUID(), name: "A", page: 1)]
        )
        let gate = SaveGate()
        let log = StepLog()
        var custom = steps(tables: [extracted("A")], outcome: made)
        custom.save = { _ in
            await gate.wait()
            return made
        }
        custom.describe = { _, _ in log.events.append("describe") }
        let model = TablePdfImportModel(steps: custom)
        model.start(pdfId: UUID())
        try #require(await awaitCondition { gate.isWaiting })

        model.cancel()

        #expect(model.isRunning)
        #expect(model.isFinishing)
        gate.open()
        try #require(await awaitCondition { !model.isRunning })
        #expect(model.phase == .finished(made))
        #expect(log.events.isEmpty)
    }

    @Test("A table of the name and die with other texts is made anew; the same one is reused")
    func otherTableOfTheName() async throws {
        let root = await root()
        func content(_ rows: [(String, ClosedRange<Int>, String)]) -> PdfTableContent {
            var content = PdfTableContent(name: "Buch", tables: [extracted("Gerüchte", rows: rows)])
            content.reusesExisting = true
            return content
        }
        let first = try #require(await root.saveImportedTables(content([("1-10", 1...10, "Schwert"), ("11-20", 11...20, "Schild")])))

        let other = try #require(await root.saveImportedTables(content([("1-10", 1...10, "Ein Hund"), ("11-20", 11...20, "Eine Katze")])))
        let again = try #require(await root.saveImportedTables(content([("1-10", 1...10, "Schwert"), ("11-20", 11...20, "Schild")])))

        #expect(other.tables.first?.origin == .made)
        #expect(other.firstTableId != first.firstTableId)
        #expect(again.tables.first?.origin == .reused)
        #expect(again.firstTableId == first.firstTableId)
        let kept = try #require(root.itemController.itemSync(for: first.firstTableId))
        #expect(kept.entries.map(\.content) == ["Schwert", "Schild"])
    }

    @MainActor final class SaveGate {
        private var continuation: CheckedContinuation<Void, Never>?
        var isWaiting: Bool { continuation != nil }
        func wait() async { await withCheckedContinuation { continuation = $0 } }
        func open() {
            continuation?.resume()
            continuation = nil
        }
    }

    @MainActor final class StepLog { var events: [String] = [] }

    @Test("The progress shows pages and a fraction")
    func progress() async {
        let model = TablePdfImportModel(steps: steps(tables: [extracted("A")], outcome: outcome))
        #expect(model.fractionCompleted == 0)
        #expect(model.detail == nil)
        model.start(pdfId: UUID())
        await waitUntilDone(model)
        #expect(model.fractionCompleted == 0.5)
        #expect(model.detail?.isEmpty == false)
    }

    @Test("A second start while one runs is ignored")
    func secondStartIgnored() {
        let saved = SavedCounter()
        let model = TablePdfImportModel(steps: steps(tables: [extracted("A")], outcome: outcome, saved: saved))
        model.start(pdfId: UUID())
        model.start(pdfId: UUID())
        model.begin()
        #expect(!model.isChoosing)
        #expect(model.isRunning)
        model.cancel()
    }

    // MARK: - Save

    private func root() async -> TableRootModel {
        let diceRoot = DiceRootModel.testRoot()
        let pdfRoot = PdfRootModel.testRoot()
        let root = TableRootModel.testRoot(diceRoot: diceRoot, pdfRoot: pdfRoot)
        await root.itemController.resetData()
        await root.diceRoot.itemControllable.resetData()
        return root
    }

    @Test("Several tables are saved in a folder named like the PDF, as dice tables named by their rolls")
    func savesFolderAndTables() async throws {
        let root = await root()
        let content = PdfTableContent(name: "Regelwerk", tables: [
            extracted("Beutetabelle A", detail: "Münzen", page: 4),
            extracted("Tränke", die: "5W20", page: 5, rows: [("5-60", 5...60, "Heiltrank"), ("61-100", 61...100, "Gift")]),
        ])

        let outcome = try #require(await root.saveImportedTables(content))

        #expect(outcome.tableCount == 2)
        #expect(outcome.folderName == "Regelwerk")
        #expect(!outcome.hasWarnings)
        let folderId = try #require(outcome.folderId)
        let folder = try #require(root.itemController.itemSync(for: folderId))
        #expect(folder.category == .folder)

        let tables = root.itemController.itemDataModel.items.compactMap { root.itemController.itemSync(for: $0) }.filter { $0.category != .folder }
        #expect(tables.count == 2)
        #expect(tables.allSatisfy { $0.parentId == folderId })
        let potions = try #require(tables.first { $0.name == "Tränke" })
        #expect(potions.tableType == .dice)
        #expect(potions.entries.map(\.name) == ["5-60", "61-100"])
        #expect(potions.entries.map(\.content) == ["Heiltrank", "Gift"])
        #expect(potions.diceId != nil)
        let loot = try #require(tables.first { $0.name == "Beutetabelle A" })
        #expect(loot.description.contains("Münzen"))
        #expect(loot.description.contains("Regelwerk"))
        #expect(outcome.firstTableId == loot.id)
    }

    /// CODE_AUDIT_32 §5.82: "Discard" in the Rule review takes the Dice back with the Tables.
    @Test("The dice made for imported tables go once no table rolls them")
    func deletesUnusedMadeDice() async throws {
        let root = await root()
        let content = PdfTableContent(name: "Regeln", tables: [extracted("A"), extracted("B")])

        let outcome = try #require(await root.saveImportedTables(content))

        let diceId = try #require(outcome.tables.first?.madeDiceId)
        #expect(outcome.tables.compactMap(\.madeDiceId) == [diceId, diceId])

        // The other table still rolls it.
        await root.editController.delete(itemId: outcome.tables[0].id)
        await root.deleteUnusedDice([diceId])
        #expect(root.diceRoot.itemControllable.itemSync(for: diceId) != nil)

        await root.editController.delete(itemId: outcome.tables[1].id)
        await root.deleteUnusedDice([diceId])
        #expect(root.diceRoot.itemControllable.itemSync(for: diceId) == nil)
    }

    @Test("The dice item made for an imported table knows that the table uses it")
    func registersDiceLink() async throws {
        let root = await root()

        let outcome = try #require(await root.saveImportedTables(PdfTableContent(name: "Regeln", tables: [extracted("A")])))

        let table = try #require(root.itemController.itemSync(for: outcome.firstTableId))
        let diceId = try #require(table.diceId)
        let register = root.itemController.linkRegisterController.model
        #expect(register.sourceItems[table.id]?.map(\.destination.itemId).contains(diceId) == true)
    }

    @Test("A dice item is made once for tables with the same die, and reused when it exists")
    func reusesDice() async throws {
        let root = await root()
        let content = PdfTableContent(name: "Regeln", tables: [extracted("A"), extracted("B"), extracted("C", die: "2W20", rows: [("2-20", 2...20, "x"), ("21-40", 21...40, "y")])])

        _ = await root.saveImportedTables(content)
        let dice = root.diceRoot.itemControllable.itemDataModel.items
        #expect(dice.count == 2)

        _ = await root.saveImportedTables(PdfTableContent(name: "Noch mal", tables: [extracted("D"), extracted("E")]))
        #expect(root.diceRoot.itemControllable.itemDataModel.items.count == 2)
        let tables = root.itemController.itemDataModel.items.compactMap { root.itemController.itemSync(for: $0) }
        let ids = Set(tables.filter { ["A", "B", "D", "E"].contains($0.name) }.compactMap(\.diceId))
        #expect(ids.count == 1)
    }

    @Test("A single table is saved without a folder")
    func singleTable() async throws {
        let root = await root()
        let outcome = try #require(await root.saveImportedTables(PdfTableContent(name: "Regeln", tables: [extracted("Nur eine")])))
        #expect(outcome.folderId == nil)
        #expect(outcome.folderName == "Nur eine")
        let table = try #require(root.itemController.itemSync(for: outcome.firstTableId))
        #expect(table.parentId == nil)
    }

    @Test("A table with doubtful rows says so in its description and in the outcome")
    func warnings() async throws {
        let root = await root()
        let doubtful = extracted("Lückenhaft", issues: [.missingRolls(6...10)])
        let outcome = try #require(await root.saveImportedTables(PdfTableContent(name: "Regeln", tables: [doubtful])))
        #expect(outcome.hasWarnings)
        let table = try #require(root.itemController.itemSync(for: outcome.firstTableId))
        #expect(table.description.contains("6"))
        #expect(table.description.contains("10"))
    }

    @Test("Tables with the same name get a number; a table without a name is named after its page")
    func names() async throws {
        let root = await root()
        let content = PdfTableContent(name: "Regeln", tables: [extracted("Zauber"), extracted("Zauber"), extracted("", page: 7)])
        _ = await root.saveImportedTables(content)
        let names = Set(root.itemController.itemDataModel.items.compactMap { root.itemController.itemSync(for: $0)?.name })
        #expect(names.contains("Zauber"))
        #expect(names.contains("Zauber 2"))
        #expect(names.contains { $0.contains("7") })
    }

    private func list(_ name: String, page: Int = 1, note: String = "", entries: [(String, String)]? = nil, issues: [PdfListIssue] = []) -> PdfExtractedList {
        let entries = entries ?? [("Axt", "WB: +1, Preis: 6GM"), ("Dolch", "WB: +0, Preis: 2GM")]
        return PdfExtractedList(name: name, note: note, entries: entries.map { PdfListEntry(name: $0.0, content: $0.1) }, page: page, issues: issues)
    }

    @Test("A list is saved as a list table with an entry for each name and its text, in the order of the PDF")
    func savesList() async throws {
        let root = await root()
        let content = PdfTableContent(name: "Regelwerk", tables: [], lists: [list("Waffen", page: 90, note: "*: zerbricht leicht", entries: [("Dolch", "Preis: 2GM"), ("Axt", "Preis: 6GM")])])

        let outcome = try #require(await root.saveImportedTables(content))

        #expect(outcome.folderId == nil)
        #expect(outcome.tableCount == 1)
        let table = try #require(root.itemController.itemSync(for: outcome.firstTableId))
        #expect(table.name == "Waffen")
        #expect(table.tableType == .list)
        #expect(table.diceId == nil)
        #expect(table.entries.map(\.name) == ["Dolch", "Axt"])
        #expect(table.entries.map(\.content) == ["Preis: 2GM", "Preis: 6GM"])
        #expect(table.description.contains("*: zerbricht leicht"))
        #expect(table.description.contains("90"))
        #expect(root.diceRoot.itemControllable.itemDataModel.items.isEmpty)
    }

    @Test("Dice tables and lists of one PDF go into one folder; the first table is the first dice table")
    func tablesAndLists() async throws {
        let root = await root()
        let content = PdfTableContent(name: "Regelwerk", tables: [extracted("Beutetabelle A")], lists: [list("Waffen"), list("Rüstungen")])

        let outcome = try #require(await root.saveImportedTables(content))

        #expect(outcome.tableCount == 3)
        let folderId = try #require(outcome.folderId)
        let tables = root.itemController.itemDataModel.items.compactMap { root.itemController.itemSync(for: $0) }.filter { $0.category != .folder }
        #expect(tables.count == 3)
        #expect(tables.allSatisfy { $0.parentId == folderId })
        #expect(tables.filter { $0.tableType == .list }.map(\.name).sorted() == ["Rüstungen", "Waffen"])
        #expect(tables.first { $0.id == outcome.firstTableId }?.name == "Beutetabelle A")
    }

    @Test("A list with an entry without text says so in its description and in the outcome")
    func listWarnings() async throws {
        let root = await root()
        let doubtful = list("Waffen", issues: [.emptyContent("Dolch"), .duplicateName("Axt")])
        let outcome = try #require(await root.saveImportedTables(PdfTableContent(name: "Regeln", tables: [], lists: [doubtful])))
        #expect(outcome.hasWarnings)
        let table = try #require(root.itemController.itemSync(for: outcome.firstTableId))
        #expect(table.description.contains("Dolch"))
        #expect(table.description.contains("Axt"))
    }

    @Test("Lists with the same name get a number; a list without a name is named after its page")
    func listNames() async throws {
        let root = await root()
        _ = await root.saveImportedTables(PdfTableContent(name: "Regeln", tables: [extracted("Volk")], lists: [list("Volk"), list("", page: 14)]))
        let names = Set(root.itemController.itemDataModel.items.compactMap { root.itemController.itemSync(for: $0)?.name })
        #expect(names.contains("Volk"))
        #expect(names.contains("Volk 2"))
        #expect(names.contains { $0.contains("14") })
    }

    @Test("A PDF with only lists is a result; the model saves it")
    func modelWithOnlyLists() async {
        let saved = SavedCounter()
        let steps = TablePdfImportSteps(
            read: { _, _ in PdfTableContent(name: "Regeln", tables: [], lists: [PdfExtractedList(name: "A", entries: [PdfListEntry(name: "x", content: "y")], page: 1)]) },
            save: { _ in
                saved.count += 1
                return self.outcome
            }
        )
        let model = TablePdfImportModel(steps: steps)
        model.start(pdfId: UUID())
        await waitUntilDone(model)
        #expect(model.phase == .finished(outcome))
        #expect(saved.count == 1)
    }

    @Test("Nothing to save gives no outcome")
    func nothing() async {
        let root = await root()
        #expect(await root.saveImportedTables(PdfTableContent(name: "x", tables: [])) == nil)
    }

    @Test("The name of the second table with a name is unique within the import")
    func uniqueName() {
        var used = Set<String>()
        #expect(TableRootModel.uniqueName("A", in: &used) == "A")
        #expect(TableRootModel.uniqueName("A", in: &used) == "A 2")
        #expect(TableRootModel.uniqueName("A", in: &used) == "A 3")
    }
}
#endif
