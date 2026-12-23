// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG
@testable import GeneratorRPG
@testable import PdfRPG
@testable import RuleRPG
@testable import TableRPG

/// "New Rule from PDF" against the real Rule and Table modules: what is saved, and what the review does to it.
@Suite("Rule PDF save and review", .serialized)
@MainActor
struct RulePdfSaveTests {
    private func content() -> (PdfRuleContent, [RulePdfWrittenChapter]) {
        let section = AdventureTextSection(title: "Regeln", content: "Text", firstPage: 13, lastPage: 13)
        let report = AdventureTextReport(
            pages: [], issues: [], language: "de", languageConfidence: 1, removedRunningLines: [], continuedParagraphs: 0,
            pictureTitleCount: 0
        )
        let text = AdventureText(sections: [section], report: report)
        let table = PdfExtractedTable(name: "Völker", die: "W20", rows: [PdfTableRow(key: "1-20", content: "Mensch", rolls: 1...20)], page: 13)
        let paragraphs = [RulePdfParagraph(text: "Wähle ein Volk.", places: [RulePdfPlace(page: 13, bounds: CGRect(x: 1, y: 2, width: 3, height: 4))])]
        let creation = RulePdfChapter(kind: .creation, title: "Charaktererschaffung", paragraphs: paragraphs)
        let levelUp = RulePdfChapter(kind: .levelUp, title: "Erfahrung", paragraphs: paragraphs)
        let content = PdfRuleContent(
            name: "Regelwerk", text: text, tables: PdfTableContent(name: "Regelwerk", tables: [table]), chapters: [creation, levelUp]
        )
        return (content, [
            RulePdfWrittenChapter(chapter: creation, steps: [RulePdfStep(title: "Volk", text: "Würfle.", paragraphs: [0], tables: [0])]),
            RulePdfWrittenChapter(chapter: levelUp, steps: [RulePdfStep(title: "Stufe", text: "Steige auf.", paragraphs: [0])]),
        ])
    }

    @Test("Each chapter becomes a tagged Rule in a folder, and its step links the Table")
    func save() async throws {
        let root = try await MockRoot.importTestData()
        let (content, written) = content()

        let result = await root.ruleRoot.importRules(content, chapters: written, reporter: RulePdfSaveReporter())

        #expect(result.items.map(\.kind) == [.rule, .rule, .table])
        let table = try #require(result.items.last)
        let creation = try #require(root.ruleRoot.itemController.itemSync(for: result.items[0].itemId))
        let levelUp = try #require(root.ruleRoot.itemController.itemSync(for: result.items[1].itemId))
        #expect(creation.tags.contains("character-creation"))
        #expect(levelUp.tags.contains("level-up"))
        #expect(creation.parentId != nil)
        #expect(creation.parentId == levelUp.parentId)
        let entry = try #require(creation.entries.first)
        #expect(entry.name == "1. Volk")
        #expect(entry.content.contains(table.itemId.uuidString))
        #expect(result.items[0].entryAreas[entry.id]?.map(\.page) == [13])
    }

    @Test("A removed Table leaves the steps, and Discard deletes everything")
    func review() async throws {
        let root = try await MockRoot.importTestData()
        let (content, written) = content()
        let result = await root.ruleRoot.importRules(content, chapters: written, reporter: RulePdfSaveReporter())
        let review = RulePdfReviewModel(
            session: RulePdfReviewSession(pdfId: UUID(), name: content.name, items: result.items),
            controller: RulePdfReviewController(ruleRoot: root.ruleRoot, tableRoot: root.tableRoot),
            loadPage: { _ in nil }
        )
        let table = try #require(review.items.first { $0.kind == .table })
        let creationId = result.items[0].itemId

        review.setRemoved(true, for: table)
        await review.removeMarked()

        #expect(root.tableRoot.itemControllable.itemSync(for: table.itemId) == nil)
        let creation = try #require(root.ruleRoot.itemController.itemSync(for: creationId))
        #expect(creation.entries.first?.content == "Würfle.")

        await review.discardAll()

        #expect(root.ruleRoot.itemController.itemSync(for: creationId) == nil)
        #expect(review.isEmpty)
    }
}
#endif
