// @copyright André Trettin

import CoreRPG
@testable import DiceRPG
import Foundation
@testable import PdfRPG
import Testing
@testable import TableRPG

/// The plain and the written (Apple Intelligence) outcome of a finished generation, modelled on
/// "Beutetabelle E" of the TablePDFExtractor reference tables.
@MainActor
@Suite("Table generation readable outcome")
struct TableGenerationReadableOutcomeTests {
    static let e1Id = UUID(uuidString: "6462A413-F544-444E-8A57-CC76CD9EA442")!
    static let e2Id = UUID(uuidString: "F38DA20D-975E-4769-8894-AD789F937F1F")!
    static let linkContent = "[E1: Magische Effekte: Bonus](RPG://TABLES/0/\(e1Id.uuidString)), [E2: Magische Effekte: Sonstige Effekte](RPG://TABLES/0/\(e2Id.uuidString))"

    // MARK: - Entry text

    @Test("A list entry whose content only links the next tables reads as its name")
    func linkOnlyEntryReadsAsName() {
        let entry = Self.entry(name: "Rüstungen", content: Self.linkContent, links: [Self.e1Id, Self.e2Id])

        #expect(TableGenerationOutcomeText.displayText(for: entry) == "Rüstungen")
        #expect(TableGenerationOutcomeText.writerText(for: entry) == "Rüstungen")
    }

    @Test("A dice entry named by its range keeps the label of its entry link")
    func rangeNamedEntryKeepsEntryLinkLabel() {
        // ET1 links a table entry, not a table: it rolls nothing and its label is the result.
        let entry = Self.entry(name: "4-5", content: "[Heldenglück](RPG://TABLES/0/613F90EF-B62D-4475-8FB4-48279148576F/B8F12814-BB28-4E84-9E84-7334E55F1623)", links: [])

        #expect(TableGenerationOutcomeText.displayText(for: entry) == "Heldenglück")
        #expect(TableGenerationOutcomeText.writerText(for: entry) == "Heldenglück")
    }

    @Test("The writer text drops the next tables' links and the separators between them, a range name and a Foundry range line", arguments: [
        ("1", "kein Bonus, aber 1 Effekt [E3: Magische Effekte: Art des Effekts](RPG://TABLES/0/E25A550C-D178-4B36-8A94-03ACF69D0F3B)", "kein Bonus, aber 1 Effekt"),
        ("1-9", "einzelne Probe [EB1: Einzelne Probe](RPG://TABLES/0/72A7B748-4F4E-4AB5-818C-2140674C7D0F), [EBB1: Bonushöhe](RPG://TABLES/0/698FE9A3-FC13-41DF-AC55-E28096B1D841)", "einzelne Probe"),
        ("13-16", "[d20](RPG://DICE/0/75536B1E-7FE6-4C36-B13C-501BD2651C10) Ladungen eingebettet [Z: Zauber](RPG://TABLES/0/F15BA380-EFC7-4305-88FB-45DB91904DC1)", "d20 Ladungen eingebettet"),
        ("17", "Abklingzeit verkürzt [EZ1: Abklingzeit](RPG://TABLES/0/F48A737A-2B09-424E-9808-0E139F857906) & [Z: Zauber](RPG://TABLES/0/F15BA380-EFC7-4305-88FB-45DB91904DC1)", "Abklingzeit verkürzt"),
        ("Goblin", "Range: 1–50; Weight: 50", "Goblin"),
        ("Longsword", "d8 damage", "Longsword: d8 damage")
    ])
    func writerText(name: String, content: String, expected: String) {
        let entry = Self.entry(name: name, content: content, links: [])

        #expect(TableGenerationOutcomeText.writerText(for: entry) == expected)
    }

    @Test("Only a name that is nothing but a roll range counts as one")
    func rollRangeNames() {
        #expect(TableGenerationOutcomeText.isRollRange("2-17"))
        #expect(TableGenerationOutcomeText.isRollRange("**4 – 6**"))
        #expect(TableGenerationOutcomeText.isRollRange("20"))
        #expect(!TableGenerationOutcomeText.isRollRange("10 Goblins"))
        #expect(!TableGenerationOutcomeText.isRollRange("Rüstungen"))
        #expect(!TableGenerationOutcomeText.isRollRange(""))
    }

    // MARK: - Model

    @Test("The plain outcome names the list entry instead of repeating the link labels")
    func plainOutcomeUsesEntryName() {
        let (model, _, _) = Self.beutetabelleE()

        #expect(model.currentOutcome == "Beutetabelle E: Rüstungen / Bonus + 1 / kein Effekt")
    }

    @Test("The writer gets the picked entry with its rolled tables nested, titled by their link labels")
    func readableOutcomeNodes() {
        let (model, _, _) = Self.beutetabelleE()

        #expect(model.readableOutcomeNodes == [
            TableOutcomeNode(title: "Beutetabelle E", result: "Rüstungen", children: [
                TableOutcomeNode(title: "E1: Magische Effekte: Bonus", result: "Bonus + 1"),
                TableOutcomeNode(title: "E2: Magische Effekte: Sonstige Effekte", result: "kein Effekt")
            ])
        ])
    }

    @Test("There is nothing to write until every table is decided")
    func keyNeedsFullyDecidedGeneration() {
        let (model, root, _) = Self.beutetabelleE()
        #expect(model.readableOutcomeKey != nil)

        root.hiddenEntryIds = []

        #expect(model.readableOutcomeKey == nil, "the hidden entries are undecided again")
    }

    // MARK: - Controller

    @Test("The written outcome is shown, names the summary and starts the outcome sheet")
    func writtenOutcomeIsUsed() async throws {
        let (model, _, _) = Self.beutetabelleE()
        let outcome = TableReadableOutcome(name: "Magische Rüstung", groups: [
            TableReadableOutcome.Group(name: "Bonus", content: "+1"),
            TableReadableOutcome.Group(name: "", content: "glänzt")
        ])
        let writer = StubOutcomeWriter(outcome: outcome)
        let controller = makeController(writer: writer)

        await controller.writeReadableOutcome(model: model)

        #expect(model.readableOutcome == outcome)
        #expect(!model.isWritingReadableOutcome)
        #expect(model.summary?.name == "Magische Rüstung")
        #expect(model.summary?.value == "Bonus: +1; glänzt")
        #expect(writer.recorder.tableNames == ["Beutetabelle E"])

        controller.beginEditingOutcomeSheet(model: model)
        let session = try #require(model.outcomeEditingSession)
        #expect(session.currentModel?.entries.first?.name == "Magische Rüstung")
        let rows = try #require(session.resultModel?.entries)
        #expect(rows.map(\.content) == ["+1", "glänzt", "Rüstungen", "Bonus + 1", "kein Effekt"], "one row per group first, the table rows kept")
        #expect(rows.first?.name == "Bonus")
        #expect(rows.dropFirst().first.map { !$0.name.isEmpty } == true, "a group without a name gets the 'Outcome' row name")
    }

    @Test("The same decisions are written once; a failure keeps the plain outcome without writing again")
    func failureIsRecordedOnce() async {
        let (model, _, _) = Self.beutetabelleE()
        let writer = StubOutcomeWriter(error: StubError())
        let controller = makeController(writer: writer)

        await controller.writeReadableOutcome(model: model)
        await controller.writeReadableOutcome(model: model)

        #expect(model.readableOutcome == nil)
        #expect(model.readableOutcomeRecord?.key == model.readableOutcomeKey)
        #expect(writer.recorder.tableNames.count == 1)
        #expect(model.currentOutcome == "Beutetabelle E: Rüstungen / Bonus + 1 / kein Effekt")
    }

    @Test("A result for decisions that changed while writing is dropped")
    func staleResultIsDropped() async {
        let (model, _, e2) = Self.beutetabelleE()
        let writer = StubOutcomeWriter(outcome: TableReadableOutcome(name: "Rüstung", content: "magisch +1")) {
            // The user picks another E2 result while the model writes.
            e2.selectedEntryIds = [e2.entries[1].id]
        }
        let controller = makeController(writer: writer)

        await controller.writeReadableOutcome(model: model)

        #expect(model.readableOutcomeRecord == nil)
        #expect(model.readableOutcome == nil)
        #expect(!model.isWritingReadableOutcome)
    }

    @Test("Nothing is written when the writer is missing or unavailable")
    func unavailableWriterWritesNothing() async {
        let (model, _, _) = Self.beutetabelleE()
        let unavailable = StubOutcomeWriter(outcome: TableReadableOutcome(name: "x", content: "y"), isAvailable: false)

        await makeController(writer: nil).writeReadableOutcome(model: model)
        await makeController(writer: unavailable).writeReadableOutcome(model: model)

        #expect(model.readableOutcomeRecord == nil)
        #expect(unavailable.recorder.tableNames.isEmpty)
        #expect(!makeController(writer: unavailable).canWriteReadableOutcome)
    }

    // MARK: - Helpers

    private static func entry(name: String, content: String, links: [UUID]) -> TableGenerationEntry {
        TableGenerationEntry(
            id: UUID(),
            name: name,
            content: content,
            tableLinks: links.map { id in
                TableGenerationLink(itemId: id, name: id == e1Id ? "E1: Magische Effekte: Bonus" : "E2: Magische Effekte: Sonstige Effekte")
            }
        )
    }

    /// "Beutetabelle E" fully decided as in the user's screenshot: "Rüstungen" picked, the other
    /// entries hidden, E1 rolled "Bonus + 1" and E2 rolled "kein Effekt".
    private static func beutetabelleE() -> (TableGenerationModel, root: TableGenerationOccurrence, e2: TableGenerationOccurrence) {
        let waffen = entry(name: "Waffen", content: linkContent, links: [e1Id, e2Id])
        let ruestungen = entry(name: "Rüstungen", content: linkContent, links: [e1Id, e2Id])
        let gegenstaende = entry(name: "Gegenstände", content: "[E3: Magische Effekte: Art des Effekts](RPG://TABLES/0/E25A550C-D178-4B36-8A94-03ACF69D0F3B)", links: [])
        let root = TableGenerationOccurrence(
            tableId: UUID(), tableName: "Beutetabelle E", tableType: .list, diceId: nil,
            entries: [waffen, ruestungen, gegenstaende], depth: 0, tablePath: []
        )
        let diceId = UUID()
        let e1 = TableGenerationOccurrence(
            tableId: e1Id, tableName: "Beutetabelle E1", tableType: .dice, diceId: diceId,
            entries: [
                entry(name: "1", content: "kein Bonus, aber 1 Effekt", links: []),
                entry(name: "2-17", content: "Bonus + 1", links: [])
            ],
            depth: 1, tablePath: [root.tableId, e1Id], sourceEntryId: ruestungen.id
        )
        let e2 = TableGenerationOccurrence(
            tableId: e2Id, tableName: "Beutetabelle E2", tableType: .dice, diceId: diceId,
            entries: [
                entry(name: "1-15", content: "kein Effekt", links: []),
                entry(name: "16-18", content: "1 Effekt", links: [])
            ],
            depth: 1, tablePath: [root.tableId, e2Id], sourceEntryId: ruestungen.id
        )
        root.selectedEntryIds = [ruestungen.id]
        root.hiddenEntryIds = [waffen.id, gegenstaende.id]
        root.children = [e1, e2]
        e1.selectedEntryIds = [e1.entries[1].id]
        e2.selectedEntryIds = [e2.entries[0].id]
        return (TableGenerationModel(root: root), root, e2)
    }

    private func makeController(writer: StubOutcomeWriter?) -> TableGenerationController {
        let root = TableRootModel.testRoot(diceRoot: DiceRootModel.testRoot(), pdfRoot: PdfRootModel.testRoot())
        return TableGenerationController(
            itemController: root.itemController,
            diceRoot: root.diceRoot,
            rootManagerBox: TableGenerationRootManagerBox(),
            outcomeWriter: writer
        )
    }
}

private struct StubError: Error {}

@MainActor
private final class StubOutcomeRecorder {
    var tableNames: [String] = []
}

private struct StubOutcomeWriter: TableOutcomeWriting {
    @MainActor
    init(
        outcome: TableReadableOutcome? = nil,
        error: (any Error)? = nil,
        isAvailable: Bool = true,
        whileWriting: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        self.outcome = outcome
        self.error = error
        self.isAvailable = isAvailable
        self.whileWriting = whileWriting
        self.recorder = StubOutcomeRecorder()
    }

    let outcome: TableReadableOutcome?
    let error: (any Error)?
    let isAvailable: Bool
    let whileWriting: @MainActor @Sendable () -> Void
    let recorder: StubOutcomeRecorder

    func readableOutcome(tableName: String, nodes: [TableOutcomeNode]) async throws -> TableReadableOutcome? {
        await MainActor.run {
            recorder.tableNames.append(tableName)
            whileWriting()
        }
        if let error { throw error }
        return outcome
    }
}
