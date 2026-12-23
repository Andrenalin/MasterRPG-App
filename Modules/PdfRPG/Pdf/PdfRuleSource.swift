// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import PDFKit

/// What the PDF module hands over for "New Rule from PDF": the name of the PDF, its text, the tables and lists of the whole
/// book, and the chapters on character creation and level-up.
public struct PdfRuleContent: Sendable {
    public init(name: String, text: AdventureText, tables: PdfTableContent, chapters: [RulePdfChapter]) {
        self.name = name
        self.text = text
        self.tables = tables
        self.chapters = chapters
    }

    public let name: String
    public let text: AdventureText
    /// The same as "New Table from PDF" finds.
    public let tables: PdfTableContent
    public let chapters: [RulePdfChapter]
    /// The language the PDF is written in, or the one the user chose: the items are written in it.
    public var language = OutputLanguage.forCurrentLocale()
}

public extension PdfRootModel {
    /// The text, the tables and the rule chapters of the PDF item `itemId`. Downloads the file when it is only an iCloud
    /// placeholder. The text and the tables are read off the main actor; `progress` tells where the reading is, page by page.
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
        // headings are not in it (drawn as pictures) is read again with Vision.
        var text = try await AdventurePdfText.read(document, readsImageText: false, progress: progress)
        var chapters = await PdfRuleAssembly.chapters(outline: outline, text: text)
        if chapters.isEmpty {
            text = try await AdventurePdfText.read(document, progress: progress)
            chapters = await PdfRuleAssembly.chapters(outline: outline, text: text)
        }
        let tables = try await ruleTables(name: name, document: document, text: text, progress: progress)
        var content = PdfRuleContent(name: name, text: text, tables: tables, chapters: chapters)
        content.language = language
        return content
    }

    /// The tables of every page. A reader that fails leaves the import without tables, not without rules.
    private func ruleTables(
        name: String, document: sending PDFDocument, text: AdventureText, progress: AdventurePdfProgressHandler?
    ) async throws -> PdfTableContent {
        let pages = Set(1...max(1, document.pageCount))
        do {
            let found = try await TablePdfImport.readAll(document, pageNumbers: pages, adventureText: text) { reading in
                progress?(AdventurePdfProgress(step: .readingTables, completed: reading.completed, total: reading.total))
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
