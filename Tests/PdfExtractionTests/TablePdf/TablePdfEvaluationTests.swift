// @copyright André Trettin

#if !os(tvOS)

import Foundation
import PDFKit
import RPGResourcesDebug
import Testing

@testable import GeneratorRPG

/// The loot tables of the rule book "Dungeonslayers 4" (appendix A, pages 158-163): the reader must find them, with their die,
/// all rolls, and the text of the cells. The expectations were written from the rendered pages.
@Suite("Table PDF import, Dungeonslayers 4", .serialized)
struct TablePdfEvaluationTests {
    private static let loadedTables = LoadedTables()

    private final class LoadedTables: @unchecked Sendable {
        private var tables: [PdfExtractedTable]?
        private let lock = NSLock()

        func tables() async throws -> [PdfExtractedTable] {
            if let cached = lock.withLock({ tables }) { return cached }
            guard let url = ResourcesDebug.tablePdfFixtureUrl(named: "Dungeonslayers 4", extension: "pdf"),
                  let document = PDFDocument(url: url) else { return [] }
            // Only the pages of the loot tables: the whole book takes about 25 s.
            let result = try await TablePdfImport.read(document, pages: 158...163)
            lock.withLock { tables = result }
            return result
        }
    }

    private func table(named name: String) async throws -> PdfExtractedTable {
        let tables = try await Self.loadedTables.tables()
        return try #require(tables.first { $0.name.localizedStandardContains(name) }, "No table \(name) in \(tables.map(\.name))")
    }

    @Test("The book gives at least twenty-five tables")
    func count() async throws {
        let tables = try await Self.loadedTables.tables()
        #expect(tables.count >= 25)
    }

    @Test("Loot tables A to C and M are W20 tables with all twenty rolls", arguments: [
        ("Beutetabelle A", "Münzen"), ("Beutetabelle B", "Primitive Humanoide"),
        ("Beutetabelle C", "Zivilisierte Humanoide (Wildnis)"), ("Beutetabelle M", "Magische Gegenstände")
    ])
    func lootTables(name: String, detail: String) async throws {
        let table = try await table(named: name)
        #expect(table.die == "W20")
        #expect(table.detail == detail)
        #expect(table.isClean)
        #expect(table.rows.first?.rolls.lowerBound == 1)
        #expect(table.rows.last?.rolls.upperBound == 20)
        #expect(table.rows.allSatisfy { !$0.content.isEmpty })
    }

    /// The text layer of table D lacks the cell of roll 6 and the text of 7 stands in its place; where Vision does not
    /// give the line back (the simulator), the table is still found with all rolls, and an empty cell is reported.
    @Test("Loot table D has all twenty rolls, and a cell it lost is reported")
    func lootTableD() async throws {
        let table = try await table(named: "Beutetabelle D")
        #expect(table.die == "W20")
        #expect(table.detail == "Zivilisierte Humanoide (Urban)")
        #expect(table.rows.map(\.rolls.lowerBound) == Array(1...20))
        let empty = table.rows.filter { $0.content.isEmpty }.map(\.key)
        #expect(table.issues == empty.map { PdfTableIssue.emptyResult($0) })
    }

    @Test("The potion table is a 5W20 table with rolls 5 to 100")
    func potions() async throws {
        let table = try await table(named: "Tränke")
        #expect(table.die == "5W20")
        #expect(table.rows.first?.rolls.lowerBound == 5)
        #expect(table.rows.last?.rolls.upperBound == 100)
        #expect(table.rows.count >= 35)
        #expect(table.isClean)
    }

    @Test("A table in three columns on the page is one table (Z3 ... G: 3W20)")
    func joinsColumns() async throws {
        let table = try await table(named: "Beutetabelle G")
        #expect(table.die == "3W20")
        #expect(table.rows.last?.rolls.upperBound == 60)
        #expect(table.rows.count >= 55)
    }

    @Test("The effect tables of page 160 are found by their code, with their entries")
    func effectTables() async throws {
        let body = try await table(named: "EB5")
        #expect(body.rows.map(\.key) == ["1-7", "8-13", "14-20"])
        #expect(body.rows.map(\.content) == ["Körper", "Agilität", "Geist"])

        let free = try await table(named: "EA")
        #expect(free.rows.first?.content.localizedStandardContains("Aufstehen") == true)
        #expect(free.rows.last?.rolls.upperBound == 20)

        let single = try await table(named: "EB1")
        #expect(single.die == "2W20")
        #expect(single.rows.first?.content == "Flirten")
        #expect(single.rows.last?.content == "Gift trotzen")
    }

    @Test("The rows of a table are in the order of the die and do not overlap")
    func order() async throws {
        for table in try await Self.loadedTables.tables() {
            let lows = table.rows.map(\.rolls.lowerBound)
            #expect(lows == lows.sorted(), "\(table.name)")
            #expect(!table.issues.contains { if case .overlappingRolls = $0 { true } else { false } }, "\(table.name)")
        }
    }
}

#endif
