// @copyright André Trettin

import CoreGraphics
import Foundation

/// The text of an adventure PDF as titles and content, with the report of how far it can be trusted.
public struct AdventureText: Sendable, Equatable {
    public internal(set) var sections: [AdventureTextSection]
    public internal(set) var report: AdventureTextReport
    /// The text that stands on pictures, out of the sections: room numbers and names of maps.
    public internal(set) var labels: [AdventurePictureLabel] = []
}

/// "New Adventure from PDF", phase 1: the text of the PDF as title and content.
///
/// 1. `AdventurePdfPageReader`: the lines of each page with place, size and weight.
/// 2. `AdventureTextAssembler`: cleans them, leaves out page numbers and running headers, puts
///    the columns in reading order, builds paragraphs and titles, joins what a break cut.
/// 3. `AdventureTextSections`: titles with the paragraphs under them.
/// 4. `AdventureTextValidator`: checks that nothing was lost and the text reads like text.
public enum AdventurePdfText {

    /// The text of already read page layouts. Pure: the same layouts give the same text. The text
    /// that stands on pictures becomes labels (`AdventurePictureLabels`), not text of the sections.
    static func text(from layouts: [AdventurePageLayout]) -> AdventureText {
        let separated = layouts.map(AdventurePictureLabels.separated)
        let assembly = AdventureTextAssembler.assemble(separated)
        let sections = AdventureTextSections.sections(from: assembly.blocks)
        var report = AdventureTextValidator.report(for: assembly, sections: sections)
        if lostInAssembly(assembly, sections: sections) {
            report.issues.insert(.lostText)
        }
        return AdventureText(sections: sections, report: report, labels: separated.flatMap(\.labels))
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
    /// - Parameter progress: told after each page of each step; see `AdventurePdfProgress`.
    @concurrent
    public static func read(_ document: PDFDocument, readsImageText: Bool = true, progress: AdventurePdfProgressHandler? = nil) async throws -> AdventureText {
        try await read(PdfPageTextReader.ReadOnlyDocument(document: document), readsImageText: readsImageText, progress: progress)
    }

    /// The text of the first `pageLimit` pages of `document`. `PDFDocument` is not `Sendable`; this
    /// only reads it, and nothing changes the document while it runs.
    @concurrent
    static func read(
        _ document: PdfPageTextReader.ReadOnlyDocument, pageLimit: Int = .max, readsImageText: Bool = true,
        progress: AdventurePdfProgressHandler? = nil
    ) async throws -> AdventureText {
        var layouts: [AdventurePageLayout] = []
        // Pages read with Vision as a whole: there is no more image text to read on them.
        var scanned = Set<Int>()
        let pageCount = min(document.document.pageCount, pageLimit)
        await progress?(AdventurePdfProgress(step: .readingText, completed: 0, total: pageCount))
        for index in 0..<pageCount {
            try Task.checkCancellation()
            guard let page = document.document.page(at: index) else { continue }
            var layout: AdventurePageLayout
            if PdfScannedPage.isScanned(page) {
                scanned.insert(index + 1)
                do {
                    layout = AdventurePdfPageReader.layout(ofScanned: try await PdfScannedPage.words(of: page), page: page, number: index + 1)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    // Vision cannot read it: the scanner's text is better than none.
                    layout = AdventurePdfPageReader.layout(of: page, number: index + 1)
                }
            } else {
                layout = AdventurePdfPageReader.layout(of: page, number: index + 1)
            }
            layouts.append(layout)
            let wordCount = layout.lines.reduce(0) { $0 + $1.text.split(whereSeparator: \.isWhitespace).count }
            await progress?(AdventurePdfProgress(
                step: .readingText, completed: index + 1, total: pageCount, page: index + 1, highlight: .words(wordCount)
            ))
        }
        var titleCount = 0
        var textLineCount = 0
        if readsImageText {
            var results: [AdventureImageText.PageResult] = []
            await progress?(AdventurePdfProgress(step: .readingImageText, completed: 0, total: layouts.count))
            for (done, layout) in layouts.enumerated() {
                try Task.checkCancellation()
                var recognized: String?
                if !scanned.contains(layout.number), let page = document.document.page(at: layout.number - 1) {
                    do {
                        if let result = try await AdventureImageText.read(page: page, layout: layout) {
                            results.append(result)
                            recognized = result.uncovered.max { $0.bounds.height < $1.bounds.height }?.text
                        }
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        // A page Vision cannot read keeps the text it has: the text is still the text.
                    }
                }
                await progress?(AdventurePdfProgress(
                    step: .readingImageText, completed: done + 1, total: layouts.count, page: layout.number,
                    highlight: recognized.map { .recognized($0) }
                ))
            }
            let merged = AdventureImageText.merged(layouts, with: results, bodyFontSize: AdventureTextAssembler.bodyFontSize(of: layouts))
            layouts = merged.layouts
            titleCount = merged.titleCount
            textLineCount = merged.textLineCount
        }
        // The word reader breaks off without a word when the task was cancelled: that text is not the text of the PDF.
        try Task.checkCancellation()
        var result = text(from: layouts)
        result.report.imageTitleCount = titleCount
        result.report.imageTextLineCount = textLineCount
        return result
    }
}

#endif
