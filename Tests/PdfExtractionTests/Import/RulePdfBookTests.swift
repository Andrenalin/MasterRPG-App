// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CharacterRPG
import CoreRPG
import Foundation
import PDFKit
import RPGResourcesDebug
import Testing

@testable import GeneratorRPG
@testable import PdfRPG
@testable import RuleRPG

/// "New Rule from PDF" on the rule book "Dungeonslayers 4": the chapters are found by its outline and headings.
@Suite("Rule PDF: Dungeonslayers", .serialized)
struct RulePdfBookTests {
    @Test("The chapters on creation and experience are found, and the tables have their places")
    func chapters() async throws {
        let url = try #require(ResourcesDebug.tablePdfFixtureUrl(named: "Dungeonslayers 4", extension: "pdf"))
        let document = try #require(PDFDocument(url: url))
        let outline = PdfOutlineEntries.entries(of: document)
        let text = try await AdventurePdfText.read(document, readsImageText: false)

        let chapters = RulePdfChapterFinder.chapters(outline: outline, text: text)
        for chapter in chapters {
            let steps = RulePdfStepWriter.plainSteps(chapter, tables: [])
            print("RULEPDF \(chapter.kind) '\(chapter.title)' pages \(chapter.firstPage)-\(chapter.lastPage) cut \(chapter.isCut) "
                + "letters \(chapter.paragraphs.reduce(0) { $0 + $1.text.count }) steps \(steps.map(\.title))")
        }

        let creation = try #require(chapters.first { $0.kind == .creation })
        #expect(creation.firstPage == 13)
        #expect((16...18).contains(creation.lastPage))
        let levelUp = try #require(chapters.first { $0.kind == .levelUp })
        #expect(levelUp.firstPage == 18)
        #expect((19...20).contains(levelUp.lastPage))

        // The bestiary is read without Vision: most stat blocks have their name in the text layer.
        let creatures = AdventureStatBlockReader.characters(in: text, classification: text.classified())
        print("RULEPDF creatures \(creatures.count), unnamed \(creatures.filter { $0.name == nil }.count)")
        #expect(creatures.count >= 90)
        #expect(creatures.filter { $0.name == nil }.count * 2 < creatures.count)

        let found = try await TablePdfImport.readAll(document, pageNumbers: Set(1...document.pageCount), adventureText: text)
        let probes = found.dice.map { ($0.page, $0.name, $0.rows.map(\.content)) }
            + found.lists.map { list in (list.page, list.name, list.entries.flatMap { [$0.name, $0.content] }) }
        let marked = probes.filter { !RulePdfAreas.areas(ofTableOnPage: $0.0, title: $0.1, probes: $0.2, in: text).isEmpty }
        print("RULEPDF tables \(probes.count), with places \(marked.count)")
        print("RULEPDF tables of pages 11-20 \(probes.filter { (11...20).contains($0.0) }.map { "\($0.1) p\($0.0)" })")
        #expect(!probes.isEmpty)
        #expect(marked.count * 4 >= probes.count * 3)
    }

    @Test("Talents, spells, armour and weapons are proposed as list Rules")
    func proposedLists() async throws {
        let url = try #require(ResourcesDebug.tablePdfFixtureUrl(named: "Dungeonslayers 4", extension: "pdf"))
        let document = try #require(PDFDocument(url: url))
        let text = try await AdventurePdfText.read(document, readsImageText: false)
        let chapters = RulePdfChapterFinder.chapters(outline: PdfOutlineEntries.entries(of: document), text: text)
        let found = try await TablePdfImport.readAll(document, pageNumbers: Set(1...document.pageCount), adventureText: text)
        let content = PdfRuleContent(
            name: "DS4", text: text, tables: PdfTableContent(name: "DS4", tables: found.dice, lists: found.lists), chapters: chapters
        )

        let choice = await RuleRootModel.listChoice(of: content)

        let proposed = await MainActor.run {
            choice.suggested.sorted().map { "\(choice.candidates[$0].name) p\(choice.candidates[$0].page)" }
        }
        print("RULELIST proposed \(proposed)")
        #expect(proposed == ["Talentbeschreibungen p27", "Liste der Zaubersprüche p60", "Rüstungen p90", "Waffen p90"])
    }

    @Test("Code derives the typed steps of creation and level-up from the book")
    func derivedSteps() async throws {
        let url = try #require(ResourcesDebug.tablePdfFixtureUrl(named: "Dungeonslayers 4", extension: "pdf"))
        let document = try #require(PDFDocument(url: url))
        let outline = PdfOutlineEntries.entries(of: document)
        let text = try await AdventurePdfText.read(document, readsImageText: false)
        let chapters = RulePdfChapterFinder.chapters(outline: outline, text: text)
        let found = try await TablePdfImport.readAll(document, pageNumbers: Set(11...47), adventureText: text)
        let content = PdfTableContent(name: "DS4", tables: found.dice, lists: found.lists)
        let tables = await RuleRootModel.derivationTables(of: content)

        let derivation = RulePdfStepDeriver.derive(chapters: chapters, tables: tables, text: text, language: "de")

        for (name, steps) in [("creation", derivation.creation), ("levelUp", derivation.levelUp)] {
            for derived in steps {
                print("RULESTEP \(name) p\(derived.paragraph) \(derived.step.kind) '\(derived.title)' \(derived.step.options) "
                    + "costs \(derived.step.costs.map { "\($0.name) \($0.cost) max \($0.maximum)" }) "
                    + "tables \(derived.step.tables.compactMap { RulePdfStepDeriver.tableNumber($0.link) }.map { ($0 < tables.count ? tables[$0].name : derivation.lists[$0 - tables.count].name) }) "
                    + "amount \(derived.step.amount) \(derived.step.minimum)-\(derived.step.maximum) \(derived.step.expression)")
            }
        }
        for list in derivation.lists {
            print("RULESTEP list '\(list.name)' \(list.rows.count): \(list.rows.prefix(8).map { "\($0.name) [\($0.content)]" })")
        }
        let creation = derivation.creation.map(\.step)
        #expect(creation.contains { $0.kind == .spread && $0.amount == 20 && $0.minimum == 4 && $0.maximum == 8 })
        #expect(creation.contains { $0.kind == .spread && $0.amount == 8 && $0.options.count == 6 })
        #expect(creation.contains { $0.kind == .formula && $0.name == "Lebenskraft" })
        #expect(creation.contains { $0.kind == .choice && $0.countFrom == "TP" })
        let levelUp = derivation.levelUp.map(\.step)
        #expect(levelUp.contains { $0.kind == .add && $0.options == ["LP"] && $0.amount == 2 })
        #expect(levelUp.contains { $0.kind == .add && $0.options == ["TP"] && $0.amount == 1 })
        #expect(levelUp.count { $0.kind == .spend } == 3)
    }
}
#endif
