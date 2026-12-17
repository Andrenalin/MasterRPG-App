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

    @Test("The writer gets the picked entry with its rolled tables nested, titled by their link labels, each linking its entry")
    func readableOutcomeNodes() throws {
        let (model, root, e2) = Self.beutetabelleE()
        let e1 = try #require(root.children.first)
        func link(_ occurrence: TableGenerationOccurrence) -> String? {
            occurrence.selectedEntry.map { LinkBuilder.address(module: .table, itemId: occurrence.tableId, entryId: $0.id) }
        }

        #expect(model.readableOutcomeNodes == [
            TableOutcomeNode(title: "Beutetabelle E", result: "Rüstungen", children: [
                TableOutcomeNode(title: "E1: Magische Effekte: Bonus", result: "Bonus + 1", link: link(e1)),
                TableOutcomeNode(title: "E2: Magische Effekte: Sonstige Effekte", result: "kein Effekt", link: link(e2))
            ], link: link(root), onlyLinksTables: true)
        ])
        #expect(link(e1) == "RPG://TABLES/0/\(Self.e1Id.uuidString)/\(e1.entries[1].id.uuidString)")
    }

    // MARK: - Simple outcome (no Apple Intelligence)

    @Test("A potion is its linked entry with 1, written without the writer")
    func simplePotionNeedsNoWriter() async throws {
        let (model, potion) = Self.beutetabelleMPotion()
        let link = LinkBuilder.address(module: .table, itemId: potion.tableId, entryId: try #require(potion.selectedEntry).id)

        await makeController(writer: nil).writeReadableOutcome(model: model)

        #expect(model.readableOutcome == TableReadableOutcome(name: "[Allheilungstrank](\(link))", content: "1"))
        #expect(!model.isReadableOutcomeWrittenByModel)
        #expect(model.summary?.name == "[Allheilungstrank](\(link))", "the link is in the name")
        #expect(model.summary?.value == "1")
    }

    @Test("The user's roll: the linked shield with its free action, without 'Gegenstände' and 'Freiaktion'")
    func shieldWithFreeAction() async throws {
        let (model, shield) = Self.beutetabelleMShieldWithFreeAction()
        let link = LinkBuilder.address(module: .table, itemId: shield.tableId, entryId: try #require(shield.selectedEntry).id)
        let writer = StubOutcomeWriter(outcome: TableReadableOutcome(name: "x", content: "y"), magicName: "Magischer Metallschild")

        await makeController(writer: writer).writeReadableOutcome(model: model)

        #expect(model.readableOutcome == TableReadableOutcome(name: "[Metallschild](\(link))", content: "Waffe aufheben, Nur 1x/Kampf"))
        #expect(writer.recorder.tableNames.isEmpty && writer.recorder.magicThings.isEmpty, "written in code alone")
        #expect(!model.isReadableOutcomeWrittenByModel)
    }

    @Test("A potion is not sent to an available writer")
    func simplePotionSkipsWriter() async {
        let (model, _) = Self.beutetabelleMPotion()
        let writer = StubOutcomeWriter(outcome: TableReadableOutcome(name: "x", content: "y"))

        await makeController(writer: writer).writeReadableOutcome(model: model)

        #expect(model.readableOutcome?.content == "1")
        #expect(writer.recorder.tableNames.isEmpty)
        #expect(writer.recorder.magicThings.isEmpty)
    }

    @Test("A hammer with a bonus asks the writer only for 'magisch': 'Magischer [Hammer]' / '+1'")
    func magicHammerAsksForTheWord() async throws {
        let (model, hammer) = Self.beutetabelleMHammer()
        let link = LinkBuilder.address(module: .table, itemId: hammer.tableId, entryId: try #require(hammer.selectedEntry).id)
        let writer = StubOutcomeWriter(magicName: "Magischer Hammer")

        await makeController(writer: writer).writeReadableOutcome(model: model)

        #expect(model.readableOutcome == TableReadableOutcome(name: "Magischer [Hammer](\(link))", content: "+1"))
        #expect(model.isReadableOutcomeWrittenByModel)
        #expect(writer.recorder.magicThings == ["Hammer"])
        #expect(writer.recorder.tableNames.isEmpty, "the roll is not written by the model")
    }

    @Test("Without Apple Intelligence, or when it fails, the hammer reads '[Hammer]' / 'magisch +1'")
    func magicHammerWithoutWriter() async throws {
        let (model, hammer) = Self.beutetabelleMHammer()
        let link = LinkBuilder.address(module: .table, itemId: hammer.tableId, entryId: try #require(hammer.selectedEntry).id)
        let expected = TableReadableOutcome(name: "[Hammer](\(link))", content: "magisch +1")

        await makeController(writer: StubOutcomeWriter(isAvailable: false)).writeReadableOutcome(model: model)
        #expect(model.readableOutcome == expected)
        #expect(!model.isReadableOutcomeWrittenByModel)

        let (failing, _) = Self.beutetabelleMHammer()
        await makeController(writer: StubOutcomeWriter(error: StubError())).writeReadableOutcome(model: failing)
        #expect(failing.readableOutcome?.content == "magisch +1")
        #expect(!failing.isReadableOutcomeWrittenByModel)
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

    /// An entry whose `links` roll the tables they name.
    private static func linkedEntry(_ name: String, _ content: String, links: [(id: UUID, name: String)] = []) -> TableGenerationEntry {
        TableGenerationEntry(
            id: UUID(), name: name, content: content,
            tableLinks: links.map { TableGenerationLink(itemId: $0.id, name: $0.name) }
        )
    }

    /// A dice table rolled to its only entry.
    private static func picked(
        _ tableName: String,
        tableId: UUID = UUID(),
        entry: TableGenerationEntry,
        depth: Int,
        sourceEntryId: UUID?,
        children: [TableGenerationOccurrence] = []
    ) -> TableGenerationOccurrence {
        let occurrence = TableGenerationOccurrence(
            tableId: tableId, tableName: tableName, tableType: .dice, diceId: UUID(),
            entries: [entry], depth: depth, tablePath: [tableId], sourceEntryId: sourceEntryId
        )
        occurrence.selectedEntryIds = [entry.id]
        occurrence.children = children
        return occurrence
    }

    /// "Beutetabelle M: Trank → T: Tränke: Allheilungstrank".
    private static func beutetabelleMPotion() -> (TableGenerationModel, potion: TableGenerationOccurrence) {
        let potionsId = UUID()
        let trank = linkedEntry("1-5", "Trank [T: Tränke](RPG://TABLES/0/\(potionsId.uuidString))", links: [(potionsId, "T: Tränke")])
        let potion = picked("Beutetabelle T", tableId: potionsId, entry: linkedEntry("5", "Allheilungstrank"), depth: 1, sourceEntryId: trank.id)
        let root = picked("Beutetabelle M", entry: trank, depth: 0, sourceEntryId: nil, children: [potion])
        return (TableGenerationModel(root: root), potion)
    }

    /// The user's roll: "Beutetabelle M 11: Rüstung → R 1 → RE 17: Schild, Metall-" with
    /// "E: Gegenstände → E3: Freiaktion → EA 11: Waffe aufheben, Nur 1x/Kampf".
    private static func beutetabelleMShieldWithFreeAction() -> (TableGenerationModel, shield: TableGenerationOccurrence) {
        let (armorId, extraId, effectsId, kindId, actionId) = (UUID(), UUID(), UUID(), UUID(), UUID())
        func link(_ id: UUID, _ name: String) -> String { "[\(name)](RPG://TABLES/0/\(id.uuidString))" }

        let ruestung = linkedEntry(
            "11", "Rüstung \(link(armorId, "R: Rüstungen")), \(link(effectsId, "E: Magische Effekte"))",
            links: [(armorId, "R: Rüstungen"), (effectsId, "E: Magische Effekte")]
        )
        let extra = linkedEntry("1-3", link(extraId, "RE: Ergänzende Rüstung"), links: [(extraId, "RE: Ergänzende Rüstung")])
        let gegenstaende = linkedEntry(
            "Gegenstände", link(kindId, "E3: Magische Effekte: Art des Effekts"), links: [(kindId, "E3: Magische Effekte: Art des Effekts")]
        )
        let freiaktion = linkedEntry("11-12", "Freiaktion \(link(actionId, "EA: Freiaktion"))", links: [(actionId, "EA: Freiaktion")])

        let shield = picked("Beutetabelle RE", tableId: extraId, entry: linkedEntry("17-19", "Schild, Metall-"), depth: 2, sourceEntryId: extra.id)
        let armor = picked("Beutetabelle R", tableId: armorId, entry: extra, depth: 1, sourceEntryId: ruestung.id, children: [shield])
        let effects = picked("Beutetabelle E", tableId: effectsId, entry: gegenstaende, depth: 1, sourceEntryId: ruestung.id, children: [
            picked("Beutetabelle E3", tableId: kindId, entry: freiaktion, depth: 2, sourceEntryId: gegenstaende.id, children: [
                picked("Beutetabelle EA", tableId: actionId, entry: linkedEntry("11", "Waffe aufheben, Nur 1x/Kampf"), depth: 3, sourceEntryId: freiaktion.id)
            ])
        ])
        let root = picked("Beutetabelle M", entry: ruestung, depth: 0, sourceEntryId: nil, children: [armor, effects])
        return (TableGenerationModel(root: root), shield)
    }

    /// "Beutetabelle M: Waffe → W → WN: Nahkampfwaffe ohne Klinge → WN2: Hammer" with
    /// "E: Waffen → E1: Bonus + 1, E2: kein Effekt" (the user's example).
    private static func beutetabelleMHammer() -> (TableGenerationModel, hammer: TableGenerationOccurrence) {
        let (weaponKindId, meleeId, bluntId, effectsId, bonusId, otherId) = (UUID(), UUID(), UUID(), UUID(), UUID(), UUID())
        func link(_ id: UUID, _ name: String) -> String { "[\(name)](RPG://TABLES/0/\(id.uuidString))" }

        let waffe = linkedEntry(
            "8", "Waffe \(link(weaponKindId, "W: Waffenart")), \(link(effectsId, "E: Magische Effekte"))",
            links: [(weaponKindId, "W: Waffenart"), (effectsId, "E: Magische Effekte")]
        )
        let melee = linkedEntry("6-20", link(meleeId, "WN: Nahkampfwaffeart"), links: [(meleeId, "WN: Nahkampfwaffeart")])
        let blunt = linkedEntry(
            "13-20", "Nahkampfwaffe ohne Klinge \(link(bluntId, "WN2: Stumpfe Waffen"))", links: [(bluntId, "WN2: Stumpfe Waffen")]
        )
        let waffen = linkedEntry(
            "Waffen", "\(link(bonusId, "E1: Magische Effekte: Bonus")), \(link(otherId, "E2: Magische Effekte: Sonstige Effekte"))",
            links: [(bonusId, "E1: Magische Effekte: Bonus"), (otherId, "E2: Magische Effekte: Sonstige Effekte")]
        )

        let hammer = picked("Beutetabelle WN2", tableId: bluntId, entry: linkedEntry("5", "Hammer"), depth: 3, sourceEntryId: blunt.id)
        let weaponKind = picked("Beutetabelle W", tableId: weaponKindId, entry: melee, depth: 1, sourceEntryId: waffe.id, children: [
            picked("Beutetabelle WN", tableId: meleeId, entry: blunt, depth: 2, sourceEntryId: melee.id, children: [hammer])
        ])
        let effects = picked("Beutetabelle E", tableId: effectsId, entry: waffen, depth: 1, sourceEntryId: waffe.id, children: [
            picked("Beutetabelle E1", tableId: bonusId, entry: linkedEntry("2-17", "Bonus + 1"), depth: 2, sourceEntryId: waffen.id),
            picked("Beutetabelle E2", tableId: otherId, entry: linkedEntry("1-15", "kein Effekt"), depth: 2, sourceEntryId: waffen.id)
        ])
        let root = picked("Beutetabelle M", entry: waffe, depth: 0, sourceEntryId: nil, children: [weaponKind, effects])
        return (TableGenerationModel(root: root), hammer)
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
    var magicThings: [String] = []
}

private struct StubOutcomeWriter: TableOutcomeWriting {
    @MainActor
    init(
        outcome: TableReadableOutcome? = nil,
        magicName: String? = nil,
        error: (any Error)? = nil,
        isAvailable: Bool = true,
        whileWriting: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        self.outcome = outcome
        self.magicAnswer = magicName
        self.error = error
        self.isAvailable = isAvailable
        self.whileWriting = whileWriting
        self.recorder = StubOutcomeRecorder()
    }

    let outcome: TableReadableOutcome?
    let magicAnswer: String?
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

    func magicName(of thing: String) async throws -> String? {
        await MainActor.run { recorder.magicThings.append(thing) }
        if let error { throw error }
        return magicAnswer
    }
}
