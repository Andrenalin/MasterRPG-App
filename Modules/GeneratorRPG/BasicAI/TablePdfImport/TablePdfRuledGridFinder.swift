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

    static func drafts(on page: TablePdfPageWords, excluding taken: [CGRect] = []) -> [TablePdfListDraft] {
        let horizontal = page.shapes.filter { $0.height < thinness && $0.width >= minimumRuleLength }
            .map { Rule(min: $0.minX, max: $0.maxX, position: $0.midY) }
        let vertical = page.shapes.filter { $0.width < thinness && $0.height >= minimumColumnRule }
            .map { Rule(min: $0.minY, max: $0.maxY, position: $0.midX) }
        // Rules are compared with each other: a hatched drawing has no table to find and would take minutes.
        guard horizontal.count > minimumRows, horizontal.count + vertical.count <= PdfLayerBoxes.maximumShapes else { return [] }
        var drafts: [TablePdfListDraft] = []
        for block in blocks(of: horizontal, vertical: vertical) {
            let region = CGRect(x: block.minX, y: block.minY, width: block.maxX - block.minX, height: block.maxY - block.minY)
            if taken.contains(where: { $0.intersects(region) }) { continue }
            drafts += self.drafts(of: block, vertical: vertical, page: page)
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
    private static func blocks(of rules: [Rule], vertical: [Rule]) -> [Block] {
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
            var ys: [CGFloat] = []
            for y in group.map(\.position).sorted(by: >) where ys.last.map({ $0 - y > tolerance }) ?? true { ys.append(y) }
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
                if gap > pitch * tableGapFactor || !isRow(index) {
                    if current.count > minimumRows { blocks.append(block(group, current)) }
                    current = [ys[index + 1]]
                } else {
                    current.append(ys[index + 1])
                }
            }
            if current.count > minimumRows { blocks.append(block(group, current)) }
        }
        return merged(blocks)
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

    /// The lists of one grid: a header bar in the middle of the grid starts another list.
    private static func drafts(of block: Block, vertical: [Rule], page: TablePdfPageWords) -> [TablePdfListDraft] {
        let rowCount = block.rows.count - 1
        let columns = columnEdges(of: block, vertical: vertical)
        guard columns.count >= 3 else { return [] }
        let region = CGRect(x: block.minX - tolerance, y: block.minY - tolerance, width: block.maxX - block.minX + 2 * tolerance, height: block.maxY - block.minY + 2 * tolerance)
        let inside = page.words.filter { region.contains(CGPoint(x: $0.midX, y: $0.midY)) }
        // cells[row][column]
        var cells: [[String]] = []
        for row in 0..<rowCount {
            let top = block.rows[row], bottom = block.rows[row + 1]
            let rowWords = inside.filter { $0.midY < top && $0.midY > bottom }
            cells.append((0..<(columns.count - 1)).map { column in
                TablePdfLine.text(of: rowWords.filter { $0.midX > columns[column] && $0.midX <= columns[column + 1] })
            })
        }
        var segments: [(header: [String], rows: [[String]])] = [([], [])]
        for row in cells {
            if isHeader(row) {
                segments.append((row, []))
            } else {
                segments[segments.count - 1].rows.append(row)
            }
        }
        let note = footnote(below: block, columns: columns, page: page)
        var drafts: [TablePdfListDraft] = []
        for (index, segment) in segments.enumerated() {
            guard let draft = draft(header: segment.header, rows: segment.rows, page: page, region: region, note: index == segments.count - 1 ? note : "") else { continue }
            drafts.append(draft)
        }
        return drafts
    }

    private static func draft(header: [String], rows: [[String]], page: TablePdfPageWords, region: CGRect, note: String) -> TablePdfListDraft? {
        let firstColumn = rows.map { $0[0] }.filter { !$0.isEmpty }
        guard firstColumn.count >= minimumRows else { return nil }
        // A column of rolls is the dice tables' job.
        if firstColumn.filter({ TablePdfRollKey.range(of: $0) != nil }).count * 10 >= firstColumn.count * 7 { return nil }
        let entries = entries(from: rows, header: header)
        guard entries.count >= minimumRows else { return nil }
        // A form (the empty boxes of a character sheet) is no list: most entries have no text.
        guard entries.filter({ $0.content.isEmpty }).count * 2 <= entries.count else { return nil }
        let title = header.first ?? ""
        // Without a header bar to name it, a few rows are a piece of a picture or a stat block, not a table.
        guard !title.isEmpty || entries.count >= untitledMinimumRows else { return nil }
        let hasOrphanRow = rows.contains { $0[0].isEmpty && $0.dropFirst().contains { !$0.isEmpty } }
        let isDamaged = hasOrphanRow || entries.contains { $0.content.isEmpty }
        return TablePdfListDraft(page: page.number, title: title, entries: entries, note: note, bounds: region, isDamaged: isDamaged)
    }

    /// The x of the column borders, left to right: the vertical rules that stand in most rows, and the table's edges.
    private static func columnEdges(of block: Block, vertical: [Rule]) -> [CGFloat] {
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
        var edges = positions.filter { Double($0.rows.count) >= Double(rowCount) * columnShare }.map(\.x)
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
    private static func isHeader(_ row: [String]) -> Bool {
        let texts = row.filter { $0.contains(where: \.isLetter) }
        guard let first = texts.first, first.filter(\.isLetter).count >= 3, first.filter(\.isLetter).allSatisfy(\.isUppercase) else { return false }
        return texts.allSatisfy { text in
            let letters = text.filter(\.isLetter)
            return letters.filter(\.isUppercase).count * 10 >= letters.count * 7
        }
    }

    private static func entries(from cells: [[String]], header: [String]) -> [PdfListEntry] {
        let labels = header.map { $0.isEmpty ? "" : TablePdfNaming.cased($0) }
        var entries: [PdfListEntry] = []
        for row in cells {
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
