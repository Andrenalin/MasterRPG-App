// @copyright André Trettin

import CoreGraphics
import Foundation

/// Finds list tables that the page draws as a ruled grid: a header bar, then one ruled row for each entry
/// ("RÜSTUNGEN | PA | BESONDERES | PREIS"). The rules give the rows and the columns, so the cells are read
/// by where they lie, not by the order of the text layer (which lists a table's cells in any order).
///
/// The first column names the entry; the other cells become its text, each with the header of its column.
enum TablePdfRuledGridFinder {
    private struct Rule {
        var min: CGFloat
        var max: CGFloat
        var position: CGFloat
    }

    /// - Parameter bars: the titles in shaded bars of the page; one inside a grid starts another list, under its name.
    static func drafts(on page: TablePdfPageWords, excluding taken: [CGRect] = [], bars: [TablePdfTitleBar] = []) -> [TablePdfListDraft] {
        guard page.shapes.count <= PdfLayerBoxes.maximumShapes else { return [] }
        let joined = TablePdfCellRules.joined(page.shapes)
        let isCellDrawn = joined != nil
        let thickness = isCellDrawn ? TablePdfCellRules.thickness : thinness
        let horizontal = (joined ?? page.shapes).filter { $0.height < thickness && $0.width >= minimumRuleLength }
            .map { Rule(min: $0.minX, max: $0.maxX, position: $0.midY) }
        let vertical = page.shapes.filter { $0.width < thickness && $0.height >= minimumColumnRule }
            .map { Rule(min: $0.minY, max: $0.maxY, position: $0.midX) }
        // Rules are compared with each other: a hatched drawing has no table to find and would take minutes.
        guard horizontal.count > minimumRows, horizontal.count + vertical.count <= PdfLayerBoxes.maximumShapes else { return [] }
        var drafts: [TablePdfListDraft] = []
        for block in blocks(of: horizontal, vertical: vertical, isCellDrawn: isCellDrawn) {
            let region = CGRect(x: block.minX, y: block.minY, width: block.maxX - block.minX, height: block.maxY - block.minY)
            if taken.contains(where: { $0.intersects(region) }) { continue }
            drafts += self.drafts(of: block, vertical: vertical, page: page, bars: bars, isCellDrawn: isCellDrawn)
        }
        return drafts
    }

    // MARK: Blocks of rules

    private struct Block {
        var minX: CGFloat
        var maxX: CGFloat
        /// The y of the rules, top to bottom.
        var rows: [CGFloat]
        /// The x where a column of rules ends and the next begins (a table drawn column by column).
        var seams: [CGFloat] = []

        var maxY: CGFloat { rows.first ?? 0 }
        var minY: CGFloat { rows.last ?? 0 }
    }

    /// The rows rules of the same width make, one below the other. A gap far wider than the pitch of the rows
    /// separates two tables.
    private static func blocks(of rules: [Rule], vertical: [Rule], isCellDrawn: Bool) -> [Block] {
        var groups: [[Rule]] = []
        for (number, rule) in rules.enumerated() {
            if number.isMultiple(of: 512), Task.isCancelled { return [] }
            if let index = groups.firstIndex(where: { abs($0[0].min - rule.min) <= tolerance && abs($0[0].max - rule.max) <= tolerance }) {
                groups[index].append(rule)
            } else {
                groups.append([rule])
            }
        }
        var blocks: [Block] = []
        for group in groups where group.count > minimumRows {
            var positions = group.map(\.position)
            // Beside a cell that runs over several rows, the rules of those rows start further right.
            if isCellDrawn, let top = positions.max(), let bottom = positions.min() {
                positions += rules.filter {
                    abs($0.max - group[0].max) <= tolerance && $0.min > group[0].min + tolerance && $0.position < top && $0.position > bottom
                }.map(\.position)
            }
            var ys: [CGFloat] = []
            for y in positions.sorted(by: >) where ys.last.map({ $0 - y > tolerance }) ?? true { ys.append(y) }
            guard ys.count > minimumRows else { continue }
            let gaps = zip(ys, ys.dropFirst()).map { $0 - $1 }
            let pitch = gaps.sorted()[gaps.count / 2]
            // The rules of a row have a vertical rule at the edge of the table; the space between two tables has none.
            let edges = vertical.filter { abs($0.position - group[0].min) <= tolerance || abs($0.position - group[0].max) <= tolerance }
            func isRow(_ index: Int) -> Bool {
                guard !edges.isEmpty else { return true }
                let middle = (ys[index] + ys[index + 1]) / 2
                return edges.contains { $0.min <= middle && $0.max >= middle }
            }
            var current = [ys[0]]
            for (index, gap) in gaps.enumerated() {
                // Where the border of a table is drawn in pieces, it tells rows of very different heights apart from two tables.
                let isFar = gap > pitch * tableGapFactor && !(isCellDrawn && !edges.isEmpty)
                if isFar || !isRow(index) {
                    if current.count > minimumRows { blocks.append(block(group, current)) }
                    current = [ys[index + 1]]
                } else {
                    current.append(ys[index + 1])
                }
            }
            if current.count > minimumRows { blocks.append(block(group, current)) }
        }
        let result = merged(blocks)
        guard isCellDrawn else { return result }
        // The rows beside a tall cell are a part of their table, not a table of their own.
        return result.enumerated().filter { index, block in
            !result.enumerated().contains { other, outer in
                other != index && outer.minX < block.minX - tolerance && abs(outer.maxX - block.maxX) <= tolerance
                    && outer.maxY >= block.maxY - tolerance && outer.minY <= block.minY + tolerance
            }
        }.map(\.element)
    }

    /// A table drawn column by column (each column has rules of its own) is one table: blocks next to each other
    /// with rules at the same heights are joined.
    private static func merged(_ blocks: [Block]) -> [Block] {
        var pending = blocks.sorted { $0.maxY != $1.maxY ? $0.maxY > $1.maxY : $0.minX < $1.minX }
        var result: [Block] = []
        while !pending.isEmpty, !Task.isCancelled {
            var current = pending.removeFirst()
            while let index = pending.firstIndex(where: { isNext($0, after: current) }) {
                let next = pending.remove(at: index)
                current.seams += [current.maxX] + next.seams
                current.maxX = next.maxX
            }
            result.append(current)
        }
        return result
    }

    private static func isNext(_ block: Block, after current: Block) -> Bool {
        abs(block.minX - current.maxX) <= tolerance
            && block.rows.count == current.rows.count
            && zip(block.rows, current.rows).allSatisfy { abs($0 - $1) <= rowTolerance }
    }

    private static func block(_ group: [Rule], _ rows: [CGFloat]) -> Block {
        Block(minX: group.map(\.min).min() ?? 0, maxX: group.map(\.max).max() ?? 0, rows: rows)
    }

    // MARK: One grid

    private struct Row {
        var cells: [String]
        /// Every word of the row is set bold.
        var isBold: Bool
        /// A double rule stands under the row, as under a header.
        var isSetOff = false
    }

    /// A part of a grid under one title.
    private struct Segment {
        var title = ""
        var header: [String] = []
        var rows: [Row] = []
        /// Text that runs across all columns: an introduction or a footnote.
        var notes: [String] = []

        var isEmpty: Bool { title.isEmpty && header.isEmpty && rows.isEmpty && notes.isEmpty }
    }

    /// A short line that starts in bold ("Bewegung (5 sec)"), as a table's title is set.
    private static func isTitleRow(_ words: [TablePdfWord]) -> Bool {
        let lines = TablePdfLine.lines(of: words)
        return lines.count == 1 && words.count <= maximumTitleWords && lines[0].words.min { $0.midX < $1.midX }?.isBold == true
    }

    /// The lists of one grid: a header bar or a title bar in the middle of the grid starts another list.
    private static func drafts(of block: Block, vertical: [Rule], page: TablePdfPageWords, bars: [TablePdfTitleBar], isCellDrawn: Bool) -> [TablePdfListDraft] {
        let rowCount = block.rows.count - 1
        let columns = columnEdges(of: block, vertical: vertical, isCellDrawn: isCellDrawn)
        guard columns.count >= 3 else { return [] }
        let region = CGRect(x: block.minX - tolerance, y: block.minY - tolerance, width: block.maxX - block.minX + 2 * tolerance, height: block.maxY - block.minY + 2 * tolerance)
        let inside = page.words.filter { region.contains(CGPoint(x: $0.midX, y: $0.midY)) }
        var segments = [Segment()]
        for row in 0..<rowCount {
            let top = block.rows[row], bottom = block.rows[row + 1]
            let rowWords = inside.filter { $0.midY < top && $0.midY > bottom }
            // A title bar runs across the table; the shaded cell of one column header does not.
            if let bar = bars.first(where: {
                $0.area.midY < top && $0.area.midY > bottom && $0.area.maxX > block.minX && $0.area.minX < block.maxX
                    && $0.area.width >= (block.maxX - block.minX) * titleBarShare
            }) {
                segments.append(Segment(title: bar.text))
                continue
            }
            if isCellDrawn, rowWords.isEmpty, top - bottom <= doubleRuleGap, !segments[segments.count - 1].rows.isEmpty {
                segments[segments.count - 1].rows[segments[segments.count - 1].rows.count - 1].isSetOff = true
            }
            // Where the grid is drawn cell by cell, a column without its rule in this row is a part of the cell before.
            let middle = (top + bottom) / 2
            let starts = (0..<(columns.count - 1)).filter { column in
                !isCellDrawn || column == 0 || block.seams.contains { abs($0 - columns[column]) <= tolerance * 2 }
                    || vertical.contains { abs($0.position - columns[column]) <= tolerance * 2 && $0.min <= middle && $0.max >= middle }
            }
            for words in isCellDrawn ? lineRows(of: rowWords, columns: columns) : [rowWords] {
                let cells = (0..<(columns.count - 1)).map { column in
                    guard starts.contains(column) else { return "" }
                    let end = starts.first { $0 > column } ?? columns.count - 1
                    return TablePdfLine.text(of: words.filter { $0.midX > columns[column] && $0.midX <= columns[end] })
                }
                if starts.count == 1 {
                    if words.isEmpty { continue }
                    if isCellDrawn, segments[segments.count - 1].isEmpty, isTitleRow(words) {
                        segments[segments.count - 1].title = cells[0]
                    } else {
                        segments[segments.count - 1].notes.append(cells[0])
                    }
                } else if isHeader(cells) {
                    segments.append(Segment(header: cells))
                } else if !words.isEmpty {
                    segments[segments.count - 1].rows.append(Row(cells: cells, isBold: words.allSatisfy(\.isBold)))
                }
            }
        }
        let note = footnote(below: block, columns: columns, page: page)
        var drafts: [TablePdfListDraft] = []
        for (index, segment) in segments.enumerated() {
            let notes = (segment.notes + [index == segments.count - 1 ? note : ""]).filter { !$0.isEmpty }.joined(separator: "\n")
            guard let draft = draft(of: segment, page: page, region: region, note: notes, isCellDrawn: isCellDrawn) else { continue }
            drafts.append(draft)
        }
        return drafts
    }

    /// A row without a rule between its entries (they are told apart by shading) is cut into one row for each line,
    /// when every line has a name and fills the columns. Any other row is one row.
    private static func lineRows(of words: [TablePdfWord], columns: [CGFloat]) -> [[TablePdfWord]] {
        let size = words.map(\.size).max() ?? 0
        // Footnote marks stand higher than their line and would be lines of their own.
        let lines = TablePdfLine.lines(of: words.filter { $0.size >= size * markSize })
        let columnCount = columns.count - 1
        func filled(_ line: TablePdfLine) -> Int {
            (0..<columnCount).count { column in line.words.contains { $0.midX > columns[column] && $0.midX <= columns[column + 1] } }
        }
        guard columnCount >= 3, lines.count >= minimumUnruledLines, lines.allSatisfy({ line in
            line.words.contains { $0.midX <= columns[1] } && filled(line) * 2 > columnCount
        }) else { return [words] }
        var rows = lines.map(\.words)
        for mark in words where mark.size < size * markSize {
            guard let nearest = lines.indices.min(by: { abs(lines[$0].midY - mark.midY) < abs(lines[$1].midY - mark.midY) }) else { continue }
            rows[nearest].append(mark)
        }
        return rows
    }

    private static func draft(of segment: Segment, page: TablePdfPageWords, region: CGRect, note: String, isCellDrawn: Bool) -> TablePdfListDraft? {
        var rows = segment.rows
        var labels = segment.header
        // A first row in bold over plain rows names the columns ("Attribut | Werte | Kosten"), and so does a first row
        // that a double rule sets off, or words over a column of numbers ("Dauer | Wirkungsdauer").
        var isLabelled = labels.isEmpty && rows.first.map { first in
            first.cells.count(where: { !$0.isEmpty }) >= 2
                && (first.isSetOff || first.isBold && rows.dropFirst().contains { !$0.isBold } || isCellDrawn && isOverNumbers(rows))
        } == true
        // A table set in halves side by side ("Stufe | Punkte | Stufe | Punkte") is one list, the left half first.
        if segment.header.isEmpty, let first = rows.first, let width = repeatedWidth(of: first.cells) {
            let body = rows.dropFirst()
            rows = stride(from: 0, to: first.cells.count, by: width).flatMap { start in
                body.map { Row(cells: Array($0.cells[start..<start + width]), isBold: $0.isBold) }
            }.filter { $0.cells.contains { !$0.isEmpty } }
            labels = Array(first.cells.prefix(width))
            isLabelled = true
        } else if isLabelled {
            labels = rows.removeFirst().cells
        }
        guard !isStatSheet(rows) else { return nil }
        let firstColumn = rows.map { $0.cells[0] }.filter { !$0.isEmpty }
        guard firstColumn.count >= minimumRows else { return nil }
        // A column of rolls is the dice tables' job; a table that names its columns and that they did not take is a list.
        if !isLabelled, firstColumn.filter({ TablePdfRollKey.range(of: $0) != nil }).count * 10 >= firstColumn.count * 7 { return nil }
        let entries = entries(from: rows, labels: labels, repeats: isLabelled)
        guard entries.count >= minimumRows else { return nil }
        // A form (the empty boxes of a character sheet) is no list: most entries have no text.
        guard entries.filter({ $0.content.isEmpty }).count * 2 <= entries.count else { return nil }
        let title = segment.header.first ?? segment.title
        // Without anything to name it, a few rows are a piece of a picture or a stat block, not a table.
        guard !title.isEmpty || isLabelled || entries.count >= untitledMinimumRows else { return nil }
        let hasOrphanRow = rows.contains { $0.cells[0].isEmpty && $0.cells.dropFirst().contains { !$0.isEmpty } }
        let isDamaged = hasOrphanRow || entries.contains { $0.content.isEmpty }
        return TablePdfListDraft(page: page.number, title: title, entries: entries, note: note, bounds: region, isDamaged: isDamaged)
    }

    /// The first row is words only and every row under it starts with a number.
    private static func isOverNumbers(_ rows: [Row]) -> Bool {
        guard let first = rows.first, rows.count > 1 else { return false }
        return first.cells.allSatisfy { !$0.isEmpty && !$0.contains(where: \.isNumber) }
            && rows.dropFirst().allSatisfy { $0.cells[0].first?.isNumber == true }
    }

    /// The number of columns after which the labels of `cells` start again, or `nil` when they do not repeat.
    private static func repeatedWidth(of cells: [String]) -> Int? {
        guard cells.count >= 4, cells.allSatisfy({ $0.contains(where: \.isLetter) }) else { return nil }
        return (2...cells.count / 2).first { width in
            cells.count.isMultiple(of: width) && cells.indices.allSatisfy { cells[$0] == cells[$0 % width] }
        }
    }

    /// The values of a creature set side by side ("RS | 0 | TRK | 10"): a stat block, which belongs to a Character.
    private static func isStatSheet(_ rows: [Row]) -> Bool {
        func isAbbreviation(_ cell: String) -> Bool {
            let word = cell.prefix { !$0.isWhitespace }
            return (2...4).contains(word.count) && word.allSatisfy(\.isUppercase)
        }
        return rows.count { $0.cells.count >= 4 && isAbbreviation($0.cells[0]) && isAbbreviation($0.cells[2]) } >= minimumStatPairRows
    }

    /// The x of the column borders, left to right: the vertical rules that stand in most rows, and the table's edges.
    /// Where the grid is drawn cell by cell, cells run across columns and a border needs only two rows.
    private static func columnEdges(of block: Block, vertical: [Rule], isCellDrawn: Bool) -> [CGFloat] {
        let rowCount = block.rows.count - 1
        var positions: [(x: CGFloat, rows: Set<Int>)] = []
        for rule in vertical where rule.position >= block.minX - tolerance && rule.position <= block.maxX + tolerance {
            let middle = (rule.min + rule.max) / 2
            guard middle < block.maxY, middle > block.minY, let row = (0..<rowCount).first(where: { middle < block.rows[$0] && middle > block.rows[$0 + 1] }) else { continue }
            if let index = positions.firstIndex(where: { abs($0.x - rule.position) <= tolerance }) {
                positions[index].rows.insert(row)
            } else {
                positions.append((rule.position, [row]))
            }
        }
        var edges = positions.filter { Double($0.rows.count) >= Double(rowCount) * columnShare || isCellDrawn && $0.rows.count >= 2 }.map(\.x)
        edges.append(contentsOf: [block.minX, block.maxX] + block.seams)
        var result: [CGFloat] = []
        for x in edges.sorted() where result.last.map({ x - $0 > tolerance * 2 }) ?? true { result.append(x) }
        // The outer edges are the table's, however the rules stand.
        result[0] = block.minX - tolerance
        result[result.count - 1] = block.maxX + tolerance
        return result
    }

    /// A header bar prints its words in capitals (a row of capitals in the middle of a table is another header).
    /// The first cell with text names the table and is all capitals; the others are at least mostly capitals.
    /// "BEW | 6 | 72" and "SBO | +1" are rows of an abbreviation and its values, not a header.
    private static func isHeader(_ row: [String]) -> Bool {
        let texts = row.filter { $0.contains(where: \.isLetter) }
        guard let first = texts.first, first.filter(\.isLetter).count >= 3, first.filter(\.isLetter).allSatisfy(\.isUppercase) else { return false }
        if first.filter(\.isLetter).count == 3, row.contains(where: { $0.contains(where: \.isNumber) && !$0.contains(where: \.isLetter) }) { return false }
        return texts.allSatisfy { text in
            let letters = text.filter(\.isLetter)
            return letters.filter(\.isUppercase).count * 10 >= letters.count * 7
        }
    }

    /// - Parameter repeats: the header row may stand again further down with other columns (a table drawn sideways,
    ///   cut into several lines of values); the values of one name are then one entry.
    private static func entries(from rows: [Row], labels header: [String], repeats: Bool) -> [PdfListEntry] {
        var labels = header.map { $0.isEmpty ? "" : TablePdfNaming.cased($0) }
        var entries: [PdfListEntry] = []
        var isRepeated = false
        for line in rows {
            let row = line.cells
            if repeats, line.isBold, !row[0].isEmpty, row[0] == header.first {
                labels = row.map { $0.isEmpty ? "" : TablePdfNaming.cased($0) }
                isRepeated = true
                continue
            }
            let name = row[0]
            let parts: [String] = row.indices.dropFirst().compactMap { column in
                let value = row[column]
                guard !value.isEmpty, value != "-", value != "–" else { return nil }
                let label = column < labels.count ? labels[column] : ""
                return label.isEmpty ? value : "\(label): \(value)"
            }
            if name.isEmpty {
                // A row with no name continues the entry above (a cell that runs over two rows).
                if !parts.isEmpty, let last = entries.last {
                    entries[entries.count - 1].content = [last.content, parts.joined(separator: ", ")].filter { !$0.isEmpty }.joined(separator: " ")
                }
                continue
            }
            if isRepeated, let index = entries.firstIndex(where: { $0.name == name }) {
                entries[index].content = [entries[index].content, parts.joined(separator: ", ")].filter { !$0.isEmpty }.joined(separator: ", ")
                continue
            }
            entries.append(PdfListEntry(name: name, content: parts.joined(separator: ", ")))
        }
        return entries
    }

    /// The footnotes under a table: the lines right below it that start with a star.
    private static func footnote(below block: Block, columns: [CGFloat], page: TablePdfPageWords) -> String {
        let pitch = (block.rows.first ?? 0) - (block.rows.dropFirst().first ?? 0)
        let words = page.words.filter {
            $0.midY < block.minY && $0.midY > block.minY - pitch * footnoteReach
                && $0.midX > block.minX - tolerance && $0.midX < block.maxX + pitch
        }
        var notes: [String] = []
        for line in TablePdfLine.lines(of: words) {
            guard line.text.hasPrefix("*") else { break }
            notes.append(line.text)
        }
        return notes.joined(separator: "\n")
    }

    /// A bar this wide compared with its table is the table's title bar.
    private static let titleBarShare: CGFloat = 0.8
    private static let maximumTitleWords = 8
    /// A word this much smaller than its row is a footnote mark.
    private static let markSize: CGFloat = 0.75
    /// A row with fewer lines than this is a cell whose text wraps, not rows without rules.
    private static let minimumUnruledLines = 4
    /// Two rules this close are a double rule.
    private static let doubleRuleGap: CGFloat = 4
    /// This many rows with two values side by side make a stat block.
    private static let minimumStatPairRows = 2
    /// A rule is a shape thinner than this.
    private static let thinness: CGFloat = 1
    private static let minimumRuleLength: CGFloat = 8
    private static let minimumColumnRule: CGFloat = 4
    /// Rules of one width this close are the same rule or the same table edge.
    private static let tolerance: CGFloat = 1.5
    /// A table without a header bar needs this many rows.
    private static let untitledMinimumRows = 4
    /// The rules of two columns of one table stand at the same height within this.
    private static let rowTolerance: CGFloat = 1
    /// A table has at least this many rows (it needs one rule more than rows).
    private static let minimumRows = 2
    /// A gap this many times the pitch of the rows ends a table.
    private static let tableGapFactor: CGFloat = 1.8
    /// A column border is drawn in this share of the rows.
    private static let columnShare = 0.6
    /// The footnotes stand within this many rows below the table.
    private static let footnoteReach: CGFloat = 3
}
