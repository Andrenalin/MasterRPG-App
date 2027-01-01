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

private extension RuleRootModel {
    /// Both steps of the save in one go, without the pause in which the blueprint is changed.
    func importRules(
        _ content: PdfRuleContent, chapters: [RulePdfWrittenChapter], lists: CharacterRuleListImportChoice? = nil,
        reporter: RulePdfSaveReporter
    ) async -> RulePdfImportResult {
        let saved = await saveRules(content, chapters: chapters, lists: lists, reporter: reporter)
        return await finishImport(saved, content: content, addsMonsters: true, reporter: reporter)
    }
}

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
        var content = PdfRuleContent(
            name: "Regelwerk", text: text, tables: PdfTableContent(name: "Regelwerk", tables: [table]), chapters: [creation, levelUp]
        )
        // Describing asks the on-device model: seconds of waiting per save, and no test reads what it writes.
        content.describesItems = false
        return (content, [
            RulePdfWrittenChapter(chapter: creation, steps: [RulePdfStep(title: "Volk", text: "Würfle.", paragraphs: [0], tables: [0])]),
            RulePdfWrittenChapter(chapter: levelUp, steps: [RulePdfStep(title: "Stufe", text: "Steige auf.", paragraphs: [0])]),
        ])
    }

    @Test("Each chapter becomes a tagged Rule in a folder, and its step links the Table")
    func save() async throws {
        let root = await MockRoot.emptyRoot()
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
    private func content(with creatureValues: [(String, String)]) throws -> PdfRuleContent {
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
        content.describesItems = base.describesItems
        return content
    }

    @Test("A stat block becomes a copy of the changed blueprint, and Discard deletes both with their groups and the portrait")
    func monsters() async throws {
        let root = await MockRoot.emptyRoot()
        let characters = root.characterRoot.itemController
        let content = try content(with: [("Lebenskraft", "30"), ("KÖR", "8"), ("GEI", "2"), ("GE", "4"), ("HÄ", "3"), ("Gift", "5")])
        let saved = await root.ruleRoot.saveRules(content, chapters: self.content().1, reporter: RulePdfSaveReporter())
        #expect(saved.result.items.map(\.kind) == [.rule, .rule, .character, .table])
        let blueprintId = try #require(saved.blueprintId)

        // What the user sets up while the import waits.
        let blueprint = try #require(characters.itemSync(for: blueprintId)).copy()
        let group = ValueModel(id: UUID(), name: "Eigenschaften", groupId: blueprintId)
        group.entries = [
            ValueEntryModel(id: UUID(), name: "Härte", type: .number, value: "0"),
            ValueEntryModel(id: UUID(), name: "Geschick", type: .number, value: "0"),
        ]
        let body = ValueEntryModel(id: UUID(), name: "Körper", type: .number, value: "0")
        blueprint.entries += [
            body,
            ValueEntryModel(id: UUID(), name: "Geist", type: .number, value: "0"),
            ValueEntryModel(id: UUID(), name: "Volk", type: .text, value: ""),
            ValueEntryModel(
                id: UUID(), name: "Lebenskraft", type: .number, value: "\(blueprint.url(linkNumber: 0, entryId: body.id)) + 10"
            ),
            ValueEntryModel(id: UUID(), name: "Eigenschaften", type: .text, value: "", valueId: group.id),
        ]
        characters.replaceImportedModel(model: group, isInsert: true, forceSave: true)
        characters.replaceImportedModel(model: blueprint, isInsert: false, forceSave: true)

        let result = await root.ruleRoot.finishImport(saved, content: content, addsMonsters: true, reporter: RulePdfSaveReporter())

        #expect(result.items.map(\.kind) == [.rule, .rule, .character, .character, .table])
        let item = try #require(result.items.first { $0.kind == .character && $0.itemId != blueprintId })
        let wolf = try #require(characters.itemSync(for: item.itemId))
        #expect(wolf.category == .monster)
        func value(_ name: String, of model: ValueModel) -> String? {
            model.entries.first { $0.name == name }?.value
        }
        #expect(value("Körper", of: wolf) == "8")
        #expect(value("Geist", of: wolf) == "2")
        // The printed number stands instead of the formula.
        #expect(value("Lebenskraft", of: wolf) == "30")
        #expect(value("Volk", of: wolf) == "")
        #expect(value("Gift", of: wolf) == "5")
        #expect(wolf.entries.map(\.name).filter { ["KÖR", "GEI", "GE", "HÄ"].contains($0) }.isEmpty)
        let groupId = try #require(wolf.entries.first { $0.name == "Eigenschaften" }?.valueId)
        #expect(groupId != group.id)
        let wolfGroup = try #require(characters.itemSync(for: groupId))
        #expect(wolfGroup.groupId == wolf.id)
        #expect(value("Härte", of: wolfGroup) == "3")
        #expect(value("Geschick", of: wolfGroup) == "4")
        // The blueprint keeps its own values.
        #expect(characters.itemSync(for: group.id).flatMap { value("Härte", of: $0) } == "0")
        let photoId = try #require(item.photoId)
        #expect(root.photoRoot.itemControllable.itemSync(for: photoId) != nil)

        await review(of: result, in: root, name: content.name).discardAll()

        for id in [wolf.id, groupId, blueprintId, group.id] {
            #expect(characters.itemSync(for: id) == nil)
        }
        #expect(root.photoRoot.itemControllable.itemSync(for: photoId) == nil)
    }

    @Test("Skipped monsters leave the Rules, the blueprint and the Tables")
    func skippedMonsters() async throws {
        let root = await MockRoot.emptyRoot()
        let content = try content(with: [("Lebenskraft", "30")])
        let saved = await root.ruleRoot.saveRules(content, chapters: self.content().1, reporter: RulePdfSaveReporter())

        let result = await root.ruleRoot.finishImport(saved, content: content, addsMonsters: false, reporter: RulePdfSaveReporter())

        #expect(result.items.map(\.kind) == [.rule, .rule, .character, .table])
        #expect(result.items.first { $0.kind == .character }?.itemId == saved.blueprintId)
    }

    private func review(of result: RulePdfImportResult, in root: AdventureRootModel, name: String) -> RulePdfReviewModel {
        RulePdfReviewModel(
            session: RulePdfReviewSession(pdfId: UUID(), name: name, items: result.items, reuse: result.reuse),
            controller: RulePdfReviewController(
                ruleRoot: root.ruleRoot, tableRoot: root.tableRoot, characterRoot: root.characterRoot, photoRoot: root.photoRoot
            ),
            loadPage: { _ in nil }
        )
    }

    @Test("The same book again makes nothing new, and Discard leaves the library as it was")
    func reimport() async throws {
        let root = await MockRoot.emptyRoot()
        var book = try content(with: [("Lebenspunkte", "12")])
        book.reusesExisting = true
        let first = await root.ruleRoot.importRules(book, chapters: content().1, reporter: RulePdfSaveReporter())
        let counts = [
            root.ruleRoot.itemController.itemDataModel.items.count, root.tableRoot.itemControllable.itemDataModel.items.count,
            root.characterRoot.itemController.itemDataModel.items.count, root.photoRoot.itemControllable.itemDataModel.items.count,
        ]

        let second = await root.ruleRoot.importRules(book, chapters: content().1, reporter: RulePdfSaveReporter())

        #expect(second.items.map(\.itemId) == first.items.map(\.itemId))
        #expect(second.items.allSatisfy { second.reuse.origin(of: $0.itemId) == .reused })
        #expect([
            root.ruleRoot.itemController.itemDataModel.items.count, root.tableRoot.itemControllable.itemDataModel.items.count,
            root.characterRoot.itemController.itemDataModel.items.count, root.photoRoot.itemControllable.itemDataModel.items.count,
        ] == counts)

        await review(of: second, in: root, name: book.name).discardAll()

        for item in first.items {
            let controllable: any ItemControllable = switch item.kind {
            case .rule: root.ruleRoot.itemControllable
            case .character: root.characterRoot.itemControllable
            case .table: root.tableRoot.itemControllable
            }
            #expect(controllable.itemSync(for: item.itemId) != nil)
        }
        // The blueprint comes first and has no portrait.
        let photoId = try #require(first.items.compactMap(\.photoId).first)
        #expect(root.photoRoot.itemControllable.itemSync(for: photoId) != nil)
    }

    @Test("A new row is added to the Table of the library, the Rule is kept as it is, and Discard takes the row out again")
    func merge() async throws {
        let root = await MockRoot.emptyRoot()
        let (base, chapters) = content()
        var written = chapters
        let die = "W20"
        let human = PdfTableRow(key: "1-10", content: "Mensch", rolls: 1...10)
        func book(rows: [PdfTableRow]) -> PdfRuleContent {
            let tables = [PdfExtractedTable(name: "Völker", die: die, rows: rows, page: 13)]
            var book = PdfRuleContent(
                name: base.name, text: base.text, tables: PdfTableContent(name: base.name, tables: tables), chapters: base.chapters
            )
            book.reusesExisting = true
            return book
        }
        let first = await root.ruleRoot.importRules(book(rows: [human]), chapters: written, reporter: RulePdfSaveReporter())
        let tableId = try #require(first.items.first { $0.kind == .table }).itemId
        let creationId = first.items[0].itemId

        let more = book(rows: [human, PdfTableRow(key: "11-20", content: "Elf", rolls: 11...20)])
        // The model words the steps anew each time: they are not added to the Rule of the library.
        written[0].steps.append(RulePdfStep(title: "Name", text: "Wähle einen Namen.", paragraphs: [0]))
        let second = await root.ruleRoot.importRules(more, chapters: written, reporter: RulePdfSaveReporter())

        func rows() -> [String] {
            (root.tableRoot.itemControllable.itemSync(for: tableId) as? TableModel)?.entries.map(\.name) ?? []
        }
        func steps() -> [String] {
            root.ruleRoot.itemController.itemSync(for: creationId)?.entries.map(\.name) ?? []
        }
        #expect(second.items.map(\.itemId) == first.items.map(\.itemId))
        #expect(rows() == ["1-10", "11-20"])
        #expect(steps() == ["1. Volk"])
        let step = try #require(root.ruleRoot.itemController.itemSync(for: creationId)?.entries.first)
        #expect(second.items[0].entryAreas[step.id]?.isEmpty == false)

        await review(of: second, in: root, name: base.name).discardAll()

        #expect(rows() == ["1-10"])
        #expect(steps() == ["1. Volk"])
    }

    @Test("The Rules register their links to the Tables")
    func registersLinks() async throws {
        let root = await MockRoot.emptyRoot()
        let (content, written) = content()

        let result = await root.ruleRoot.importRules(content, chapters: written, reporter: RulePdfSaveReporter())

        let tableId = try #require(result.items.last).itemId
        let creationId = result.items[0].itemId
        let links = root.ruleRoot.itemController.linkRegisterController.model.items[tableId] ?? []
        #expect(links.contains { $0.source.itemId == creationId })
    }

    @Test("A chosen Table also becomes a list Rule; a second import keeps it, and Discard of a first one deletes it")
    func lists() async throws {
        let root = await MockRoot.emptyRoot()
        let (base, written) = content()
        let entries = [
            PdfListEntry(name: "Akrobat", content: "KRI 4 (III)\nZB: +1"),
            PdfListEntry(name: "Blocker", content: "KRI 1 (V)\nZB: +2"),
        ]
        var book = PdfRuleContent(
            name: base.name, text: base.text,
            tables: PdfTableContent(name: base.name, tables: base.tables.tables, lists: [PdfExtractedList(name: "Kniffe", entries: entries, page: 27)]),
            chapters: base.chapters
        )
        book.reusesExisting = true
        // "Make Tables" off: the chosen one is made all the same.
        book.makesTables = false
        let choice = RuleRootModel.listChoice(of: book)
        choice.selection = [1]

        let first = await root.ruleRoot.importRules(book, chapters: written, lists: choice, reporter: RulePdfSaveReporter())

        #expect(first.items.map(\.kind) == [.rule, .rule, .rule, .table, .table])
        let item = try #require(first.items.first { $0.kind == .rule && $0.name == "Kniffe" })
        let rule = try #require(root.ruleRoot.itemController.itemSync(for: item.itemId))
        #expect(rule.tags == ["list"])
        #expect(rule.entries.map(\.name) == ["Akrobat", "Blocker"])
        #expect(rule.entries.first?.step?.requirements == [RuleStepRequirement(name: "Class", value: "KRI", level: 4, rank: 3)])
        #expect(rule.entries.first?.content.contains("RPG://") == true)
        #expect(rule.entries.first?.content.hasSuffix("\nZB: +1") == true)

        let second = await root.ruleRoot.importRules(book, chapters: written, lists: choice, reporter: RulePdfSaveReporter())

        #expect(second.items.first { $0.kind == .rule && $0.name == "Kniffe" }?.itemId == item.itemId)
        #expect(second.reuse.origin(of: item.itemId) == .reused)
        #expect(root.ruleRoot.itemController.itemSync(for: item.itemId)?.entries.count == 2)

        await review(of: first, in: root, name: book.name).discardAll()

        #expect(root.ruleRoot.itemController.itemSync(for: item.itemId) == nil)
    }

    @Test("Another book with the same chapter titles gets Rules, a blueprint and level-up Rules of its own")
    func otherSystem() async throws {
        let root = await MockRoot.emptyRoot()
        var first = try content(with: [("Lebenskraft", "30")])
        first.reusesExisting = true
        var second = PdfRuleContent(
            name: "Anderes Regelwerk", text: first.text, tables: first.tables, chapters: first.chapters,
            creatures: PdfCreatureContent(
                name: "Anderes Regelwerk", creatures: first.creatures.creatures, portraits: first.creatures.portraits
            )
        )
        second.describesItems = false
        second.reusesExisting = true

        let one = await root.ruleRoot.importRules(first, chapters: content().1, reporter: RulePdfSaveReporter())
        let other = await root.ruleRoot.importRules(second, chapters: content().1, reporter: RulePdfSaveReporter())

        let rules = root.ruleRoot.itemController
        let folders = try [one, other].map { result in
            try #require(rules.itemSync(for: result.items[0].itemId)?.parentId)
        }
        #expect(folders[0] != folders[1])
        #expect(folders.map { rules.itemSync(for: $0)?.name } == ["Regelwerk", "Anderes Regelwerk"])

        // Each blueprint and its monsters stand in the Characters folder of their book.
        let characters = root.characterRoot.itemController
        let characterFolders = try [one, other].map { result in
            let items = result.items.filter { $0.kind == .character }
            #expect(items.count == 2)
            let parents = Set(items.map { characters.itemSync(for: $0.itemId)?.parentId })
            #expect(parents.count == 1)
            return try #require(parents.first ?? nil)
        }
        #expect(characterFolders.map { characters.itemSync(for: $0)?.name } == ["Regelwerk", "Anderes Regelwerk"])
        let firstFolder = try #require(characters.itemSync(for: characterFolders[0]))
        #expect(Set(firstFolder.entries.map(\.childId)) == Set(one.items.filter { $0.kind == .character }.map(\.itemId)))

        // The level-up Rules offered for a system are those of its folder.
        let choices = root.characterRoot.characterRuleChoices()
        let creation = try #require(choices.creation.first { $0.id == other.items[0].itemId })
        #expect(choices.levelUp.ofSystem(of: creation).map(\.id) == [other.items[1].itemId])
    }

    @Test("A list Rule is named as the book names its Table, also when the Table is saved with a number")
    func listName() async throws {
        let root = await MockRoot.emptyRoot()
        let (base, written) = content()
        let lists = [("Alt", 5), ("Neu", 90)].map { prefix, page in
            let entries = [PdfListEntry(name: "\(prefix) eins", content: "PA: +1"), PdfListEntry(name: "\(prefix) zwei", content: "PA: +2")]
            return PdfExtractedList(name: "Plunder", entries: entries, page: page)
        }
        let book = PdfRuleContent(
            name: base.name, text: base.text, tables: PdfTableContent(name: base.name, tables: [], lists: lists), chapters: base.chapters
        )
        let choice = RuleRootModel.listChoice(of: book)
        choice.selection = [1]

        let result = await root.ruleRoot.importRules(book, chapters: written, lists: choice, reporter: RulePdfSaveReporter())

        let item = try #require(result.items.first { $0.kind == .rule && $0.name == "Plunder" })
        #expect(root.ruleRoot.itemController.itemSync(for: item.itemId)?.entries.map(\.name) == ["Neu eins", "Neu zwei"])
    }

    @Test("A removed Table leaves the steps, and Discard deletes everything")
    func review() async throws {
        let root = await MockRoot.emptyRoot()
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
