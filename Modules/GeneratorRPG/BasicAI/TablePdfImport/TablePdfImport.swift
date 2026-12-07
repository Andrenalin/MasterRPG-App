// @copyright André Trettin

import Foundation

/// Where "New Table from PDF" is while it reads a PDF: the pages done.
public struct TablePdfProgress: Sendable, Equatable {
    public var completed: Int
    public var total: Int

    public init(completed: Int, total: Int) {
        self.completed = completed
        self.total = total
    }

    /// 0...1 of the run.
    public var fraction: Double {
        total > 0 ? min(1, Double(max(0, completed)) / Double(total)) : 0
    }
}

/// Gets the progress on the main actor, where the screen shows it.
public typealias TablePdfProgressHandler = @MainActor @Sendable (TablePdfProgress) -> Void

#if !os(tvOS)

import PDFKit

/// "New Table from PDF": the dice tables of a PDF, read from where the words stand.
///
/// 1. `TablePdfWordReader`: the words of each page with their places.
/// 2. `TablePdfGridFinder`: finds the columns of rolls, the rows of each, the die and the header.
///    A page that has tables is read again with Vision for the cells the text layer lost.
/// 3. `TablePdfValidator`: joins what a column or a page cut, orders the rows and checks them against the die.
public enum TablePdfImport {
    /// The tables of `document`, read off the caller's actor. `PDFDocument` is not `Sendable`; the reader only
    /// reads it, and nothing changes the document while it runs.
    ///
    /// - Parameter readsImageText: reads a page that has tables again with Vision, for the words the text layer
    ///   lost. Takes about 0.4 s for each such page.
    /// - Parameter pages: the page numbers (from 1) to read; `nil` reads all.
    /// - Parameter progress: told after each page.
    @concurrent
    public static func read(_ document: PDFDocument, pages: ClosedRange<Int>? = nil, readsImageText: Bool = true, progress: TablePdfProgressHandler? = nil) async throws -> [PdfExtractedTable] {
        try await read(PdfPageTextReader.ReadOnlyDocument(document: document), pages: pages, readsImageText: readsImageText, progress: progress)
    }

    @concurrent
    static func read(_ document: PdfPageTextReader.ReadOnlyDocument, pages: ClosedRange<Int>? = nil, readsImageText: Bool = true, progress: TablePdfProgressHandler? = nil) async throws -> [PdfExtractedTable] {
        let pageCount = document.document.pageCount
        let numbers = Array((pages?.clamped(to: 1...max(1, pageCount)) ?? 1...max(1, pageCount)))
            .filter { $0 <= pageCount }
        await progress?(TablePdfProgress(completed: 0, total: numbers.count))
        var drafts: [TablePdfDraft] = []
        for (done, number) in numbers.enumerated() {
            try Task.checkCancellation()
            if let page = document.document.page(at: number - 1) {
                drafts += try await self.drafts(of: page, number: number, readsImageText: readsImageText)
            }
            await progress?(TablePdfProgress(completed: done + 1, total: numbers.count))
        }
        return TablePdfValidator.tables(from: drafts)
    }

    private static func drafts(of page: PDFPage, number: Int, readsImageText: Bool) async throws -> [TablePdfDraft] {
        var words = TablePdfWordReader.words(of: page, number: number)
        var drafts = TablePdfGridFinder.drafts(on: words)
        guard readsImageText, !drafts.isEmpty else { return drafts }
        do {
            words = TablePdfWordReader.adding(try await TablePdfWordReader.recognizedLines(of: page), to: words)
            drafts = TablePdfGridFinder.drafts(on: words)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // A page Vision cannot read keeps the words it has.
        }
        return drafts
    }
}

#endif
