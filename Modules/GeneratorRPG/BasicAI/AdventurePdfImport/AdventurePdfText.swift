// @copyright André Trettin

import CoreGraphics
import Foundation

/// The text of an adventure PDF as titles and content, with the report of how far it can be trusted.
public struct AdventureText: Sendable, Equatable {
    public internal(set) var sections: [AdventureTextSection]
    public internal(set) var report: AdventureTextReport
}

/// "New Adventure from PDF", phase 1: the text of the PDF as title and content.
///
/// 1. `AdventurePdfPageReader`: the lines of each page with place, size and weight.
/// 2. `AdventureTextAssembler`: cleans them, leaves out page numbers and running headers, puts
///    the columns in reading order, builds paragraphs and titles, joins what a break cut.
/// 3. `AdventureTextSections`: titles with the paragraphs under them.
/// 4. `AdventureTextValidator`: checks that nothing was lost and the text reads like text.
public enum AdventurePdfText {

    /// The text of already read page layouts. Pure: the same layouts give the same text.
    static func text(from layouts: [AdventurePageLayout]) -> AdventureText {
        let assembly = AdventureTextAssembler.assemble(layouts)
        let sections = AdventureTextSections.sections(from: assembly.blocks)
        var report = AdventureTextValidator.report(for: assembly, sections: sections)
        if lostInAssembly(assembly, sections: sections) {
            report.issues.insert(.lostText)
        }
        return AdventureText(sections: sections, report: report)
    }

    /// The assembly turned lines into sections and must not lose a letter on the way: the letters
    /// of the lines, less what was left out as page furniture, are the letters of the sections.
    /// Letters of a title that is a picture are not in either.
    static func lostInAssembly(_ assembly: AdventureAssembly, sections: [AdventureTextSection]) -> Bool {
        var expected = 0
        for page in assembly.pages {
            expected += page.lineLetters.values.reduce(0, +) - page.droppedLetters
        }
        var actual = 0
        for section in sections {
            actual += AdventureTextCleaner.letterCounts(section.title + section.content).values.reduce(0, +)
        }
        guard expected > 0 else { return false }
        return Double(expected - actual) / Double(expected) > 0.005
    }
}

#if !os(tvOS)

import PDFKit

extension AdventurePdfText {
    /// The text of `document`, read off the caller's actor. `PDFDocument` is not `Sendable`; the
    /// reader only reads it, and nothing changes the document while it runs.
    ///
    /// - Parameter readsImageText: also reads the text the PDF draws as pictures or outlines (titles,
    ///   stat blocks; it has no text layer) from the rendered pages with Vision. Takes about 0.4 s
    ///   for each page that needs it.
    @concurrent
    public static func read(_ document: PDFDocument, readsImageText: Bool = true) async throws -> AdventureText {
        try await read(PdfPageTextReader.ReadOnlyDocument(document: document), readsImageText: readsImageText)
    }

    /// The text of the first `pageLimit` pages of `document`. `PDFDocument` is not `Sendable`; this
    /// only reads it, and nothing changes the document while it runs.
    @concurrent
    static func read(_ document: PdfPageTextReader.ReadOnlyDocument, pageLimit: Int = .max, readsImageText: Bool = true) async throws -> AdventureText {
        var layouts: [AdventurePageLayout] = []
        for index in 0..<min(document.document.pageCount, pageLimit) {
            try Task.checkCancellation()
            guard let page = document.document.page(at: index) else { continue }
            layouts.append(AdventurePdfPageReader.layout(of: page, number: index + 1))
        }
        var titleCount = 0
        var textLineCount = 0
        if readsImageText {
            var results: [AdventureImageText.PageResult] = []
            for layout in layouts {
                try Task.checkCancellation()
                guard let page = document.document.page(at: layout.number - 1) else { continue }
                do {
                    if let result = try await AdventureImageText.read(page: page, layout: layout) { results.append(result) }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    // A page Vision cannot read keeps the text it has: the text is still the text.
                    continue
                }
            }
            let merged = AdventureImageText.merged(layouts, with: results, bodyFontSize: AdventureTextAssembler.bodyFontSize(of: layouts))
            layouts = merged.layouts
            titleCount = merged.titleCount
            textLineCount = merged.textLineCount
        }
        var result = text(from: layouts)
        result.report.imageTitleCount = titleCount
        result.report.imageTextLineCount = textLineCount
        return result
    }
}

#endif
