// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import CoreRPG
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import AdventureRPG
@testable import CharacterRPG
@testable import GeneratorRPG
@testable import PdfRPG
@testable import PhotoRPG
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

    /// A creature with a portrait, as the PDF module hands it over.
    private func content(with creatureValues: [(String, String)], templateId: UUID? = nil) throws -> PdfRuleContent {
        let entries = creatureValues.map { CharacterImportResult.Entry(name: $0.0, kind: .number, value: $0.1, diceId: nil) }
        let result = CharacterImportResult(sections: [CharacterImportResult.Section(id: UUID(), title: "", entries: entries)], pendingDice: [])
        let creature = AdventureCharacter(segmentIndex: 1, name: "Wolf", sectionIndex: 0, page: 13, result: result, description: "")
        let context = try #require(CGContext(
            data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        let portrait = AdventurePicture(page: 13, name: "Wolf", use: .character(segment: 1), pixelWidth: 40, pixelHeight: 40, data: data as Data)
        let base = content().0
        var content = PdfRuleContent(
            name: base.name, text: base.text, tables: base.tables, chapters: base.chapters,
            creatures: PdfCreatureContent(name: base.name, creatures: [creature], portraits: [1: portrait])
        )
        content.templateId = templateId
        return content
    }

    @Test("A stat block becomes a Character read into the template, and Discard deletes it with its portrait")
    func creatures() async throws {
        let root = try await MockRoot.importTestData()
        let template = ValueModel(id: UUID(), name: "Monster", entries: [
            ValueEntryModel(id: UUID(), name: "Körper", type: .number, value: "0"),
            ValueEntryModel(id: UUID(), name: "Lebenspunkte", type: .number, value: "0"),
        ])
        root.characterRoot.itemController.replaceImportedModel(model: template, isInsert: true, forceSave: true)
        let content = try content(with: [("Lebenspunkte", "12"), ("körper", "5")], templateId: template.id)

        let result = await root.ruleRoot.importRules(content, chapters: self.content().1, reporter: RulePdfSaveReporter())

        #expect(result.items.map(\.kind) == [.rule, .rule, .character, .table])
        let item = try #require(result.items.first { $0.kind == .character })
        let wolf = try #require(root.characterRoot.itemController.itemSync(for: item.itemId))
        // The order of the template, not of the stat block.
        #expect(wolf.entries.map(\.name) == ["körper", "Lebenspunkte"])
        let photoId = try #require(item.photoId)
        #expect(root.photoRoot.itemControllable.itemSync(for: photoId) != nil)

        let review = RulePdfReviewModel(
            session: RulePdfReviewSession(pdfId: UUID(), name: content.name, items: result.items),
            controller: RulePdfReviewController(
                ruleRoot: root.ruleRoot, tableRoot: root.tableRoot, characterRoot: root.characterRoot, photoRoot: root.photoRoot
            ),
            loadPage: { _ in nil }
        )
        await review.discardAll()

        #expect(root.characterRoot.itemController.itemSync(for: item.itemId) == nil)
        #expect(root.photoRoot.itemControllable.itemSync(for: photoId) == nil)
    }

    @Test("A removed Table leaves the steps, and Discard deletes everything")
    func review() async throws {
        let root = try await MockRoot.importTestData()
        let (content, written) = content()
        let result = await root.ruleRoot.importRules(content, chapters: written, reporter: RulePdfSaveReporter())
        let review = RulePdfReviewModel(
            session: RulePdfReviewSession(pdfId: UUID(), name: content.name, items: result.items),
            controller: RulePdfReviewController(
                ruleRoot: root.ruleRoot, tableRoot: root.tableRoot, characterRoot: root.characterRoot, photoRoot: root.photoRoot
            ),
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
