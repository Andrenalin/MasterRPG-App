// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import PDFKit
import os.log

/// What the PDF module hands over for "New Rule from PDF": the name of the PDF, its text, the tables and lists of the whole
/// book, the creatures of its stat blocks, and the chapters on character creation and level-up.
public struct PdfRuleContent: Sendable {
    /// Without `classification` the paragraphs of `text` are labelled here.
    public init(
        name: String, text: AdventureText, tables: PdfTableContent, chapters: [RulePdfChapter], creatures: PdfCreatureContent? = nil,
        classification: AdventureClassification? = nil
    ) {
        self.name = name
        self.text = text
        self.tables = tables
        self.chapters = chapters
        self.creatures = creatures ?? PdfCreatureContent(name: name, creatures: [])
        self.classification = classification ?? text.classified()
    }

    public let name: String
    public let text: AdventureText
    /// What the text reader labelled the paragraphs of `text` as; it tells where a stat block stands.
    public let classification: AdventureClassification
    /// The same as "New Table from PDF" finds.
    public let tables: PdfTableContent
    /// The same as "New Monsters & NPCs from PDF" finds.
    public let creatures: PdfCreatureContent
    public let chapters: [RulePdfChapter]
    /// The language the PDF is written in, or the one the user chose: the items are written in it.
    public var language = OutputLanguage.forCurrentLocale()
    /// What the library has already is used instead of being made again (see `PdfImportSettings`).
    public var reusesExisting = false
    /// Name, description and tags are written for what was made ("Extract Information").
    public var describesItems = true
    /// Off: only the Tables the character rules link to are made.
    public var makesTables = true
    /// Off: the stat blocks of the book make no Characters.
    public var makesCharacters = true
    /// The template Character the values of the stat blocks are read into; without one they are grouped as a sheet's are.
    public var templateId: UUID?
    /// The PDF of a filled character sheet the values of the stat blocks are grouped like, where there is no template.
    public var sheetId: UUID?
}

public extension PdfRootModel {
    /// The text, the tables, the creatures and the rule chapters of the PDF item `itemId`. Downloads the file when it is only
    /// an iCloud placeholder. All are read off the main actor; `progress` tells where the reading is, page by page.
    /// - Parameter readsPortraits: `false` when no Characters are made: their pictures are not looked for.
    func ruleContent(
        for itemId: UUID, language chosen: OutputLanguage? = nil, readsPortraits: Bool = true,
        progress: AdventurePdfProgressHandler? = nil
    ) async throws -> PdfRuleContent {
        let document = try await readableDocument(for: itemId)
        let name = itemController.nameSync(itemId: itemId)
        let outline = PdfOutlineEntries.entries(of: document)
        // A rulebook is long and Vision reads about one page a second, so the text layer is read first. Only a book whose
        // headings or creature names are not in it (drawn as pictures) is read again with Vision.
        var text = try await AdventurePdfText.read(document, readsImageText: false, progress: progress)
        var chapters = await PdfRuleAssembly.chapters(outline: outline, text: text)
        var classification = await PdfAdventureAssembly.classification(of: text)
        var creatures = await PdfAdventureAssembly.creatures(name: name, text: text, classification: classification, pictures: [])
        let unnamed = creatures.creatures.filter { $0.name == nil }.count
        if chapters.isEmpty || unnamed * 2 > creatures.count {
            text = try await AdventurePdfText.read(document, progress: progress)
            chapters = await PdfRuleAssembly.chapters(outline: outline, text: text)
            classification = await PdfAdventureAssembly.classification(of: text)
        }
        let language = if let chosen { chosen } else { await PdfDocumentLanguage.detect(in: text) }
        let tables = try await documentTables(name: name, document: document, text: text, progress: progress)
        // A failure here leaves the creatures without portraits, not the import without creatures.
        let pictures: [AdventurePicture]
        do {
            pictures = readsPortraits
                ? try await portraitPictures(name: name, document: document, text: text, classification: classification, progress: progress)
                : []
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            Logger(subsystem: "PdfRPG", category: "Import").notice("The portraits of a PDF could not be read: \(error.localizedDescription, privacy: .private)")
            pictures = []
        }
        creatures = await PdfAdventureAssembly.creatures(name: name, text: text, classification: classification, pictures: pictures)
        creatures.language = language
        var content = PdfRuleContent(
            name: name, text: text, tables: tables, chapters: chapters, creatures: creatures, classification: classification
        )
        content.language = language
        return content
    }
}

enum PdfRuleAssembly {
    @concurrent
    static func chapters(outline: [RulePdfOutlineEntry], text: AdventureText) async -> [RulePdfChapter] {
        RulePdfChapterFinder.chapters(outline: outline, text: text)
    }
}

/// The bookmarks of a PDF as a flat list in their order, each with its level.
enum PdfOutlineEntries {
    static func entries(of document: PDFDocument) -> [RulePdfOutlineEntry] {
        guard let root = document.outlineRoot else { return [] }
        var result: [RulePdfOutlineEntry] = []
        func walk(_ node: PDFOutline, level: Int) {
            for index in 0..<node.numberOfChildren {
                guard let child = node.child(at: index) else { continue }
                if let title = child.label, let page = child.destination?.page {
                    let number = document.index(for: page)
                    if number != NSNotFound {
                        result.append(RulePdfOutlineEntry(title: title, page: number + 1, level: level))
                    }
                }
                // A damaged file can nest its bookmarks without end.
                if level < 8 { walk(child, level: level + 1) }
            }
        }
        walk(root, level: 0)
        return result
    }
}

#endif
