// @copyright André Trettin

import CoreGraphics
import Foundation

/// A title centred in a shaded bar.
struct TablePdfTitleBar: Sendable, Equatable {
    var area: CGRect
    var text: String
}

/// The titles a page sets above its tables but outside their grid or rolls: a bold line centred in a shaded bar
/// (the books that do not print their header rows in capitals), a bold line centred over the table, or a section
/// heading.
struct TablePdfTitleFinder {
    private enum Kind: Equatable {
        case bar
        case boldLine
        case heading
    }

    private struct Title {
        var line: TablePdfLine
        var kind: Kind
        /// The bar for a title in a bar, else the line: what must reach over the table.
        var area: CGRect
        var text: String
    }

    private let words: [TablePdfWord]
    private let titles: [Title]

    init(page: TablePdfPageWords) {
        words = page.words
        let body = TablePdfEntryFinder.bodySize(of: [TablePdfEntryPage(words: page, taken: [])])
        let bars = page.shapes.filter { $0.height >= Self.minimumBarHeight && $0.height <= Self.maximumBarHeight && $0.width >= Self.minimumBarWidth }
        let lines = TablePdfLine.fragments(of: page.words)
        titles = lines.compactMap { line in
            var text = Self.withoutSectionNumber(line.text)
            // A long heading goes on in a second line: the title is both.
            if body > 0, line.size >= body * Self.headingFactor, let above = Self.lineAbove(line, in: lines) {
                text = AdventureTextCleaner.joinedAtHyphen(Self.withoutSectionNumber(above.text), line.text)
                    ?? Self.withoutSectionNumber(above.text) + " " + line.text
            }
            guard text.filter(\.isLetter).count >= TablePdfListValidator.minimumTitleLetters,
                  text.split(separator: " ").count <= Self.maximumWords, !TablePdfGridFinder.isSentenceEnd(text) else { return nil }
            let rect = line.rect
            // Several boxes may be drawn for one bar (frame and fill): any of them will do.
            if line.isBold, let bar = bars.first(where: { $0.contains(CGPoint(x: rect.midX, y: rect.midY)) && abs($0.midX - rect.midX) <= Self.barCentering && $0.height <= rect.height * 2 }) {
                return Title(line: line, kind: .bar, area: bar, text: text)
            }
            if body > 0, line.size >= body * Self.headingFactor { return Title(line: line, kind: .heading, area: rect, text: text) }
            return line.isBold ? Title(line: line, kind: .boldLine, area: rect, text: text) : nil
        }
    }

    /// The titles of the page that stand in bars: a grid may hold one, between two of its tables.
    var bars: [TablePdfTitleBar] {
        titles.filter { $0.kind == .bar }.map { TablePdfTitleBar(area: $0.area, text: $0.text) }
    }

    /// The title nearest above the table at `bounds`, or an empty text. A title above another of the page's `tables`
    /// belongs to that one.
    func title(above bounds: CGRect, tables: [CGRect]) -> String {
        func overlapsAcross(_ rect: CGRect) -> Bool { rect.maxX > bounds.minX && rect.minX < bounds.maxX }
        let candidates = titles.filter { title in
            let height = title.line.rect.height
            let gap = title.line.rect.minY - bounds.maxY
            guard overlapsAcross(title.area), gap >= -height * 0.5, gap <= height * reach(of: title.kind) else { return false }
            guard !tables.contains(where: { $0 != bounds && overlapsAcross($0) && $0.maxY <= title.line.rect.minY && $0.minY >= bounds.maxY - 1 }) else { return false }
            // A bold line without a bar is a title only alone on its row and in the middle of the table; otherwise it
            // is the header of a column or emphasised text.
            guard title.kind == .boldLine else { return true }
            let rect = title.line.rect
            return abs(rect.midX - bounds.midX) <= Self.tableCentering && !words.contains { word in
                abs(word.midY - rect.midY) <= rect.height * 0.5 && overlapsAcross(word.rect) && !title.line.words.contains(word)
            }
        }
        return candidates.min { $0.line.rect.minY < $1.line.rect.minY }?.text ?? ""
    }

    /// How far above its table a title of `kind` may stand, in heights of its line: a bar or a heading may have a
    /// few lines of introduction below it.
    private func reach(of kind: Kind) -> CGFloat {
        switch kind {
        case .bar, .heading: 6
        case .boldLine: 2
        }
    }

    /// The line a heading started on, when `line` ends it: of the same size, close above, and left open with a hyphen
    /// or a bracket.
    private static func lineAbove(_ line: TablePdfLine, in lines: [TablePdfLine]) -> TablePdfLine? {
        lines.first { above in
            let gap = above.rect.minY - line.rect.maxY
            guard gap > -line.rect.height * 0.3, gap < line.rect.height * 0.6, abs(above.size - line.size) < 0.6,
                  above.rect.maxX > line.rect.minX, above.rect.minX < line.rect.maxX else { return false }
            return above.text.hasSuffix("-") || above.text.count(where: { $0 == "(" }) > above.text.count(where: { $0 == ")" })
        }
    }

    /// "1.4. Besondere Schreibweisen" is "Besondere Schreibweisen".
    static func withoutSectionNumber(_ text: String) -> String {
        let parts = text.split(separator: " ")
        guard let first = parts.first, parts.count > 1, first.contains("."), first.allSatisfy({ $0.isNumber || $0 == "." }) else { return text }
        return parts.dropFirst().joined(separator: " ")
    }

    private static let minimumBarHeight: CGFloat = 8
    private static let maximumBarHeight: CGFloat = 30
    private static let minimumBarWidth: CGFloat = 60
    /// The middle of a title in a bar is this close to the middle of the bar.
    private static let barCentering: CGFloat = 8
    /// The middle of a title without a bar is this close to the middle of its table.
    private static let tableCentering: CGFloat = 10
    /// Type this many times larger than the body text is a section heading.
    private static let headingFactor: CGFloat = 1.15
    private static let maximumWords = 6
}
