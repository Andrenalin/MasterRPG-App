// @copyright André Trettin

import Foundation

/// Where "New Table from PDF" is while it reads a PDF: the pages done.
public struct TablePdfProgress: Sendable, Equatable {
    public var completed: Int
    public var total: Int
    /// The page (1-based) that is read now, for the screen to show; `nil` when it is not told.
    public var page: Int?

    public init(completed: Int, total: Int, page: Int? = nil) {
        self.completed = completed
        self.total = total
        self.page = page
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

/// "New Table from PDF": the dice tables and the lists of a PDF, read from where the words stand.
///
/// 1. `TablePdfWordReader`: the words of each page with their places.
/// 2. `TablePdfGridFinder`: finds the columns of rolls, the rows of each, the die and the header.
///    A page that has tables is read again with Vision for the cells the text layer lost.
/// 3. `TablePdfRuledGridFinder` and `TablePdfEntryFinder`: the lists, ruled grids by their rules and named
///    entries by their headings and bold lead-ins.
/// 4. `TablePdfValidator` and `TablePdfListValidator`: join what a column or a page cut, order the rows of dice
///    tables, check them against the die and the entries of lists.
public enum TablePdfImport {
    /// The dice tables of `document`, read off the caller's actor. `PDFDocument` is not `Sendable`; the reader only
    /// reads it, and nothing changes the document while it runs.
    ///
    /// - Parameter readsImageText: reads a page that has tables again with Vision, for the words the text layer
    ///   lost. Takes about 0.4 s for each such page.
    /// - Parameter pages: the page numbers (from 1) to read; `nil` reads all.
    /// - Parameter progress: told after each page.
    @concurrent
    public static func read(_ document: PDFDocument, pages: ClosedRange<Int>? = nil, readsImageText: Bool = true, progress: TablePdfProgressHandler? = nil) async throws -> [PdfExtractedTable] {
        try await readAll(document, pages: pages, readsImageText: readsImageText, progress: progress).dice
    }

    /// The dice tables and the lists of `document`, read off the caller's actor. See `read`.
    @concurrent
    public static func readAll(_ document: PDFDocument, pages: ClosedRange<Int>? = nil, readsImageText: Bool = true, progress: TablePdfProgressHandler? = nil) async throws -> PdfExtractedTables {
        try await readAll(PdfPageTextReader.ReadOnlyDocument(document: document), pages: pages, readsImageText: readsImageText, progress: progress)
    }

    /// The dice tables and the lists on the pages `pageNumbers` of `document` (the pages of an adventure that its text
    /// reader labelled as tables), read off the caller's actor. `adventureText` is the text of the whole PDF as the
    /// adventure reader gave it; it tells the keys of maps and the stat blocks, which are no tables. Without it the
    /// text is read again.
    @concurrent
    public static func readAll(
        _ document: PDFDocument, pageNumbers: Set<Int>, adventureText: AdventureText? = nil, readsImageText: Bool = true,
        progress: TablePdfProgressHandler? = nil
    ) async throws -> PdfExtractedTables {
        let readOnly = PdfPageTextReader.ReadOnlyDocument(document: document)
        let numbers = pageNumbers.filter { $0 >= 1 && $0 <= document.pageCount }.sorted()
        return try await readAll(readOnly, numbers: numbers, adventureText: adventureText, readsImageText: readsImageText, progress: progress)
    }

    /// What one page gave.
    private struct PageResult {
        var dice: [TablePdfDraft]
        var grids: [TablePdfListDraft]
        var entryPage: TablePdfEntryPage
    }

    @concurrent
    static func readAll(_ document: PdfPageTextReader.ReadOnlyDocument, pages: ClosedRange<Int>? = nil, readsImageText: Bool = true, progress: TablePdfProgressHandler? = nil) async throws -> PdfExtractedTables {
        let pageCount = document.document.pageCount
        let numbers = Array((pages?.clamped(to: 1...max(1, pageCount)) ?? 1...max(1, pageCount)))
            .filter { $0 <= pageCount }
        return try await readAll(document, numbers: numbers, adventureText: nil, readsImageText: readsImageText, progress: progress)
    }

    @concurrent
    private static func readAll(
        _ document: PdfPageTextReader.ReadOnlyDocument, numbers: [Int], adventureText: AdventureText?, readsImageText: Bool,
        progress: TablePdfProgressHandler?
    ) async throws -> PdfExtractedTables {
        await progress?(TablePdfProgress(completed: 0, total: numbers.count, page: numbers.first))
        var dice: [TablePdfDraft] = []
        var grids: [TablePdfListDraft] = []
        var entryPages: [TablePdfEntryPage] = []
        for (done, number) in numbers.enumerated() {
            try Task.checkCancellation()
            if let page = document.document.page(at: number - 1) {
                let result = try await self.result(of: page, number: number, readsImageText: readsImageText)
                dice += result.dice
                // A rule book's filled-in sample sheet is a Character's values, not tables: links of an
                // imported Character would go to them instead of to the rules' lists.
                if result.grids.isEmpty || !isFilledCharacterSheet(page, number: number) {
                    grids += result.grids
                    entryPages.append(result.entryPage)
                }
            }
            await progress?(TablePdfProgress(
                completed: done + 1, total: numbers.count, page: numbers.indices.contains(done + 1) ? numbers[done + 1] : number
            ))
        }
        try Task.checkCancellation()
        var entries = TablePdfEntryFinder.drafts(on: entryPages)
        if !grids.isEmpty || !entries.isEmpty {
            // The adventure reader knows which text is the key of a map or the stat block of a creature: that is no list.
            let places = try await labelledPlaces(in: document, upTo: numbers.max() ?? 0, text: adventureText)
            if !places.isEmpty {
                grids.removeAll { grid in places[grid.page, default: []].contains { isMostlyInside(grid.bounds, $0) } }
                for index in entryPages.indices {
                    entryPages[index].taken += places[entryPages[index].words.number, default: []]
                }
                entries = TablePdfEntryFinder.drafts(on: entryPages)
            }
        }
        // In the order of the pages; a page's grids stand before the lists that start on it.
        let drafts = (grids + entries).enumerated().sorted { ($0.element.page, $0.offset) < ($1.element.page, $1.offset) }.map(\.element)
        return PdfExtractedTables(dice: TablePdfValidator.tables(from: dice), lists: TablePdfListValidator.lists(from: drafts))
    }

    /// A character sheet set as ruled tables with the Character's name written on it.
    private static func isFilledCharacterSheet(_ page: PDFPage, number: Int) -> Bool {
        guard let pairs = CharacterSheetGeometryReader.gridPairs(of: page, number: number) else { return false }
        return CharacterSheetImport.characterName(in: pairs) != nil
    }

    /// The places on each page of the text that the adventure reader (`AdventureText.classified()`) labels as the key of
    /// a map or as a stat block. The rooms of a level are numbered and named like the entries of a list, but they belong to
    /// the map, not to a table.
    private static func labelledPlaces(in document: PdfPageTextReader.ReadOnlyDocument, upTo pageLimit: Int, text given: AdventureText?) async throws -> [Int: [CGRect]] {
        let text: AdventureText
        if let given {
            text = given
        } else {
            do {
                // The text layer is enough for the labels (a title that is a picture only cuts a map in two), and Vision on every page is slow.
                text = try await AdventurePdfText.read(document, pageLimit: pageLimit, readsImageText: false)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Without the labels every list stays a candidate.
                return [:]
            }
        }
        var sections = Set<Int>()
        let classification = text.classified()
        for segment in classification.segments {
            switch segment.kind {
            case .character:
                sections.formUnion(segment.sectionRange)
            case .map:
                // One title that sounds like a level ("Ebenentor", a spell) is no map: the rooms follow it.
                if let index = segment.mapIndex, classification.maps[index].sectionIndices.count >= minimumMapSections {
                    sections.formUnion(segment.sectionRange)
                }
            case .adventure, .table:
                break
            }
        }
        var places: [Int: [CGRect]] = [:]
        for index in sections where text.sections.indices.contains(index) {
            for region in text.sections[index].regions { places[region.page, default: []].append(region.bounds) }
        }
        // A page of the bestiary: the abilities all dragons share, a list of the kinds of creature, stand beside the stat
        // blocks and are creatures' too, not tables.
        var blocksOnPage: [Int: Int] = [:]
        for segment in classification.segments where segment.kind == .character {
            guard text.sections.indices.contains(segment.sectionRange.lowerBound) else { continue }
            blocksOnPage[text.sections[segment.sectionRange.lowerBound].firstPage, default: 0] += 1
        }
        let everything = CGRect(x: -100_000, y: -100_000, width: 200_000, height: 200_000)
        for (page, count) in blocksOnPage where count >= minimumBlocksForCreaturePage { places[page, default: []].append(everything) }
        return places
    }

    /// A page with this many stat blocks is a page of creatures: it makes no list.
    private static let minimumBlocksForCreaturePage = 2

    /// A map is a level title and rooms after it: at least this many sections.
    private static let minimumMapSections = 2

    /// More than half of `bounds` is inside `place`.
    private static func isMostlyInside(_ bounds: CGRect, _ place: CGRect) -> Bool {
        let overlap = bounds.intersection(place)
        guard !overlap.isNull else { return false }
        return overlap.width * overlap.height > bounds.width * bounds.height / 2
    }

    @concurrent
    private static func result(of page: PDFPage, number: Int, readsImageText: Bool) async throws -> PageResult {
        // A scanned page has no words of its own worth reading: Vision reads it whole, and there is nothing to read again.
        if PdfScannedPage.isScanned(page) {
            do {
                var words = TablePdfWordReader.words(of: page, number: number, from: try await PdfScannedPage.words(of: page))
                words.shapes = PdfScannedRules.lines(of: page)
                words.isRecognized = true
                return find(in: words)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Vision cannot read it: the scanner's text is better than none.
            }
        }
        var words = TablePdfWordReader.words(of: page, number: number)
        // Each mark renders the page once: a damaged text layer can offer hundreds of tall numbers.
        words.marks = try words.marks.prefix(TablePdfMark.maximumPerPage).compactMap { mark in
            try Task.checkCancellation()
            let shaded = TablePdfMark.shaded(mark, on: page)
            return shaded.shade == nil ? nil : shaded
        }
        var result = find(in: words)
        guard readsImageText, !result.dice.isEmpty || result.grids.contains(where: \.isDamaged) else { return result }
        do {
            words = TablePdfWordReader.adding(try await TablePdfWordReader.recognizedLines(of: page), to: words)
            result = find(in: words)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // A page Vision cannot read keeps the words it has.
        }
        return result
    }

    private static func find(in words: TablePdfPageWords) -> PageResult {
        var dice: [TablePdfDraft] = []
        var grids: [TablePdfListDraft] = []
        for half in words.spreadHalves() {
            let found = tables(on: half)
            dice += found.dice
            grids += found.grids
        }
        // The lists of named entries go by the columns themselves, over both halves.
        return PageResult(dice: dice, grids: grids, entryPage: TablePdfEntryPage(words: words, taken: dice.map(\.bounds) + grids.map(\.bounds)))
    }

    private static func tables(on words: TablePdfPageWords) -> (dice: [TablePdfDraft], grids: [TablePdfListDraft]) {
        var dice = TablePdfGridFinder.drafts(on: words)
        // A table whose own rows name nothing may be titled above them.
        let titles = TablePdfTitleFinder(page: words)
        // A column of numbers that is no dice table keeps no grid from being read. A part of a table that goes on
        // elsewhere has no die either, but its column of rolls is no list to the grid finder.
        let claimed = dice.filter { $0.die != nil || TablePdfValidator.table(from: $0) != nil }.map(\.bounds)
        var grids = TablePdfRuledGridFinder.drafts(on: words, excluding: claimed, bars: titles.bars)
        let taken = claimed + grids.map(\.bounds)
        for index in dice.indices where dice[index].title == nil && dice[index].header == nil {
            let title = titles.title(above: dice[index].bounds, tables: taken)
            dice[index].caption = title.isEmpty ? nil : title
        }
        for index in grids.indices where grids[index].title.isEmpty {
            grids[index].title = titles.title(above: grids[index].bounds, tables: taken)
        }
        return (dice, grids)
    }
}

#endif
