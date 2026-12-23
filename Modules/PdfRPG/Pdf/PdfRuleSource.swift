// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import PDFKit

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
    /// The reference Character the user chose as the template of the stat blocks; `nil` reads them as they are.
    public var templateId: UUID?
}

public extension PdfRootModel {
    /// The text, the tables, the creatures and the rule chapters of the PDF item `itemId`. Downloads the file when it is only
    /// an iCloud placeholder. All are read off the main actor; `progress` tells where the reading is, page by page.
    func ruleContent(
        for itemId: UUID, language chosen: OutputLanguage? = nil, progress: AdventurePdfProgressHandler? = nil
    ) async throws -> PdfRuleContent {
        guard let document = await itemController.pdfDocument(for: itemId) else {
            throw PdfSourceError.unavailable
        }
        let name = itemController.nameSync(itemId: itemId)
        let language = if let chosen { chosen } else { await documentLanguage(for: itemId) }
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
        let tables = try await ruleTables(name: name, document: document, text: text, progress: progress)
        let pictures = try await portraits(name: name, document: document, text: text, classification: classification, progress: progress)
        creatures = await PdfAdventureAssembly.creatures(name: name, text: text, classification: classification, pictures: pictures)
        creatures.language = language
        var content = PdfRuleContent(
            name: name, text: text, tables: tables, chapters: chapters, creatures: creatures, classification: classification
        )
        content.language = language
        return content
    }

    /// The pictures that belong to a stat block, like "New Monsters & NPCs from PDF" takes them. A reader that fails leaves
    /// the creatures without portraits, not the import without creatures.
    private func portraits(
        name: String, document: sending PDFDocument, text: AdventureText, classification: AdventureClassification,
        progress: AdventurePdfProgressHandler?
    ) async throws -> [AdventurePicture] {
        guard classification.segments.contains(where: { $0.kind == .character }) else { return [] }
        do {
            // The pixels of the portraits only: the other pictures are not wanted here.
            let found = try await AdventurePdfPictures.read(
                document, text: text, classification: classification,
                including: { if case .character = $0 { true } else { false } },
                progress: progress
            )
            // A picture the model sees as a map is no portrait.
            let pictures = try await AdventurePdfPictures.refined(found, text: text, classification: classification, progress: progress)
            return await PdfAdventureAssembly.named(pictures, pdfName: name)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return []
        }
    }

    /// The tables of every page. A reader that fails leaves the import without tables, not without rules.
    private func ruleTables(
        name: String, document: sending PDFDocument, text: AdventureText, progress: AdventurePdfProgressHandler?
    ) async throws -> PdfTableContent {
        let pages = Set(1...max(1, document.pageCount))
        do {
            let found = try await TablePdfImport.readAll(document, pageNumbers: pages, adventureText: text) { reading in
                progress?(AdventurePdfProgress(step: .readingTables, completed: reading.completed, total: reading.total, page: reading.page))
            }
            return PdfTableContent(name: name, tables: found.dice, lists: found.lists)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return PdfTableContent(name: name, tables: [])
        }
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
