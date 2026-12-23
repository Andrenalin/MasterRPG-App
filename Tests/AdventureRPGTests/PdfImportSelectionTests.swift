// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG
@testable import GeneratorRPG
@testable import PdfRPG
@testable import RuleRPG

/// The kinds of item an import can be told not to make.
@MainActor
@Suite("PDF import selection")
struct PdfImportSelectionTests {
    @Test("Without Tables the Adventure keeps the table's text and no Table is made")
    func adventureWithoutTables() async throws {
        let root = try await MockRoot.importTestData()
        let content = AdventurePdfReviewTests.tableContent().making(maps: true, characters: true, tables: false)

        let result = await root.importAdventure(content)

        #expect(content.tables.isEmpty)
        #expect(!result.items.contains { $0.kind == .table })
        let adventure = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        #expect(adventure.entries.contains { $0.content.contains("Wölfe") })
    }

    @Test("Everything wanted leaves the content as it was")
    func everythingIsKept() {
        let content = AdventurePdfReviewTests.tableContent()

        let kept = content.making(maps: true, characters: true, tables: true)

        #expect(kept.tables.count == content.tables.count)
        #expect(kept.creatures.count == content.creatures.count)
        #expect(kept.maps.maps.count == content.maps.maps.count)
    }

    @Test("Without Tables a Rule import makes only the Tables its steps link to, and renumbers them")
    func ruleKeepsLinkedTables() {
        let table = { (name: String) in
            PdfExtractedTable(
                name: name, die: "W20", rows: [PdfTableRow(key: "1-20", content: name, rolls: 1...20)], page: 1
            )
        }
        let list = PdfExtractedList(name: "Sprachen", entries: [PdfListEntry(name: "Elfisch", content: "")], page: 2)
        let tables = PdfTableContent(name: "Buch", tables: [table("Beute"), table("Volk"), table("Wetter")], lists: [list])
        let chapter = RulePdfChapter(kind: .creation, title: "Erschaffung", paragraphs: [])
        let written = RulePdfWrittenChapter(chapter: chapter, steps: [
            RulePdfStep(title: "Volk", text: "Würfle.", tables: [1]),
            RulePdfStep(title: "Sprache", text: "Wähle.", tables: [3, 1])
        ])

        let needed = RuleRootModel.linkedTables(of: tables, in: [written])

        #expect(needed.tables.tables.map(\.name) == ["Volk"])
        #expect(needed.tables.lists.map(\.name) == ["Sprachen"])
        #expect(needed.chapters.first?.steps.map(\.tables) == [[0], [1, 0]])
    }
}
#endif
