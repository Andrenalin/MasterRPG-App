// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
@testable import DiceRPG
import Foundation
import GeneratorRPG
@testable import PdfRPG
import Testing

@testable import TableRPG

/// Runs the real on-device model on a table made by "New Table from PDF": the description, tags and name come back in the
/// language of the PDF. Opt-in because it needs Apple Intelligence and takes a minute:
///
///     TEST_RUNNER_TABLE_PDF_DESCRIBE_PROBE=1 xcodebuild test -scheme MasterRPG \
///       -destination 'platform=iOS Simulator,id=<iPhone 18 Pro id>' \
///       -only-testing:TableRPGTests/TablePdfImportDescribeProbeTests
@MainActor
@Suite("Table from PDF: describe with the real model", .enabled(if: ProcessInfo.processInfo.environment["TABLE_PDF_DESCRIBE_PROBE"] == "1"))
struct TablePdfImportDescribeProbeTests {
    private func table(_ name: String, rows: [String]) -> PdfExtractedTable {
        PdfExtractedTable(
            name: name, die: "W6",
            rows: rows.enumerated().map { PdfTableRow(key: "\($0.offset + 1)", content: $0.element, rolls: ($0.offset + 1)...($0.offset + 1)) },
            page: 4
        )
    }

    private func run(language: String, pdfName: String, table: PdfExtractedTable) async throws -> TableModel {
        let root = TableRootModel.testRoot(diceRoot: DiceRootModel.testRoot(), pdfRoot: PdfRootModel.testRoot())
        await root.itemController.resetData()
        await root.diceRoot.itemControllable.resetData()
        var content = PdfTableContent(name: pdfName, tables: [table])
        content.language = OutputLanguage.supported.first { $0.id == language }!
        let outcome = try #require(await root.saveImportedTables(content))
        guard ImportedSummaryExtractor.isModelAvailable else {
            Issue.record("Apple Intelligence is not available here")
            throw CancellationError()
        }
        let report = await ImportedSummaryExtractor.run(
            [root.summaryGroup(of: outcome.tables)], pdfName: pdfName, language: content.language
        )
        print("PROBE report", report)
        let saved = try #require(root.itemController.itemSync(for: outcome.firstTableId))
        print("PROBE name:", saved.name, "| tags:", saved.tags, "\nPROBE description:\n", saved.description)
        #expect(report.changed == 1)
        return saved
    }

    @Test("A German PDF gives a German description with a German source note")
    func german() async throws {
        let saved = try await run(
            language: "de", pdfName: "Regelwerk",
            table: table("Beute", rows: ["Ein rostiges Schwert", "Eine Handvoll Silbermünzen", "Ein Heiltrank", "Ein verfluchter Ring", "Ein Beutel Edelsteine", "Eine Karte zum Schatz"])
        )
        #expect(saved.description.contains("Von Seite 4 aus Regelwerk."))
        #expect(!saved.tags.isEmpty)
    }

    @Test("An English PDF gives an English description with an English source note")
    func english() async throws {
        let saved = try await run(
            language: "en", pdfName: "Rulebook",
            table: table("Loot", rows: ["A rusty sword", "A handful of silver coins", "A healing potion", "A cursed ring", "A pouch of gems", "A map to the treasure"])
        )
        #expect(saved.description.contains("From page 4 of Rulebook."))
        #expect(!saved.tags.isEmpty)
    }
}
#endif
