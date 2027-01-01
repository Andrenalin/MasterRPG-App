// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation

/// A sheet set as tables with ruled cells (a word processor's sheet) is read cell by cell: the
/// rules tell which words belong together, so nothing is paired by distance.
///
/// - A cell set in larger type than the text is the title of a section; the cells below it, up to
///   the next title, belong to it.
/// - A row of words set off by a double rule names the columns; each row below it is one entry,
///   named by its first cell, with `Header: cell` for the others.
/// - In a section without such a row, two cells side by side are a label and its value.
/// - `Label: value` in a cell is a pair of its own.
///
/// `pairs` is `nil` for a page that is no such grid; it is then read by `CharacterSheetPairing`.
enum CharacterSheetGridReader {
    struct Word: Equatable {
        let text: String
        let rect: CGRect
        let size: CGFloat
    }

    private struct Cell {
        var rect: CGRect
        var words: [Word]
        /// The rules that touch each other are one table; this is the table of the cell.
        var table: Int
        var lines: [String] = []
        var isTitle = false

        var text: String { lines.joined(separator: " ") }
    }

    /// A rule is a shape thinner than this.
    static let ruleThickness: CGFloat = 2.5
    /// A column rule is at least this high.
    static let minimumColumnRule: CGFloat = 4
    /// This share of the words of a page stands in closed cells, or the page is no grid.
    static let minimumEnclosedShare = 0.8
    static let minimumCells = 20
    /// A grid has section titles; without two of them it is some other kind of sheet.
    static let minimumTitles = 2
    /// A title is set this much larger than the text.
    static let titleSizeRatio: CGFloat = 1.12
    static let maximumLabelWords = 4
    /// The two lines of a double rule are at most this far apart.
    static let doubleRuleGap: CGFloat = 4.5
    /// A rule at least this thick sets off a header; the rules between rows are thinner.
    static let heavyRule: CGFloat = 1.1

    static func pairs(of words: [Word], shapes: [CGRect], page: Int, pageSize: CGSize) -> [CharacterSheetPair]? {
        let thin = shapes.filter { min($0.width, $0.height) < ruleThickness }
        let horizontal = thin.filter { $0.height < ruleThickness }
        let vertical = thin.filter { $0.width < ruleThickness && $0.height >= minimumColumnRule }
        // Each word is compared with every rule: a hatched drawing is no sheet.
        guard !words.isEmpty, horizontal.count >= 8, vertical.count >= 8, thin.count <= 8_000 else { return nil }
        let tables = joinedRules(thin)

        var cells: [Cell] = []
        var loose: [Word] = []
        for word in words {
            guard let found = cell(around: word, horizontal: horizontal, vertical: vertical, pageSize: pageSize) else {
                loose.append(word)
                continue
            }
            if let index = cells.firstIndex(where: { isSame($0.rect, found.rect) }) {
                cells[index].words.append(word)
            } else {
                cells.append(Cell(rect: found.rect, words: [word], table: tables[found.top] ?? -1))
            }
        }
        guard Double(words.count - loose.count) >= Double(words.count) * minimumEnclosedShare, cells.count >= minimumCells else { return nil }

        var sizes: [Int: Int] = [:]
        for word in words { sizes[Int((word.size * 10).rounded()), default: 0] += 1 }
        let body = CGFloat(sizes.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? 0) / 10
        for index in cells.indices {
            cells[index].lines = lines(of: cells[index].words)
            let text = cells[index].text
            cells[index].isTitle = cells[index].words.allSatisfy { $0.size >= body * titleSizeRatio }
                && text.contains(where: \.isLetter)
                && labelled(text)?.value.isEmpty != false
        }
        let titles = cells.filter(\.isTitle).sorted(by: isBefore)
        guard titles.count >= minimumTitles else { return nil }

        // `Label: value` cells and lines are pairs of their own; the others form rows of their section.
        var result: [(order: (Int, CGFloat, CGFloat), pair: CharacterSheetPair)] = []
        var plain: [Int: [Cell]] = [:]
        for cell in cells where !cell.isTitle {
            let section = section(of: cell, titles: titles)
            let order = section.map { $0 + 1 } ?? 0
            let found = labelledPairs(in: cell.lines)
            if found.isEmpty {
                guard let section else { continue }
                plain[section, default: []].append(cell)
            } else {
                let title = section.map { sectionTitle(titles[$0]) } ?? ""
                for (offset, pair) in found.enumerated() {
                    result.append(((order, -cell.rect.midY + CGFloat(offset) * 0.01, cell.rect.minX), CharacterSheetPair(label: pair.label, value: pair.value, page: page, section: title)))
                }
            }
        }
        for (section, members) in plain {
            let title = sectionTitle(titles[section])
            let sectionWidth = (members.map(\.rect.maxX).max() ?? 0) - (members.map(\.rect.minX).min() ?? 0)
            var header: [Cell] = []
            let sectionRows = rows(of: members)
            for (number, row) in sectionRows.enumerated() {
                func add(_ label: String, _ value: String, table: String = "", at cell: Cell) {
                    // The cells of a row are a little apart in height: the row's first cell places them all.
                    result.append(((section + 1, -(row.first?.rect.midY ?? cell.rect.midY), cell.rect.minX),CharacterSheetPair(label: label, value: value, page: page, table: table, section: title)))
                }
                if isHeader(row, following: sectionRows.dropFirst(number + 1), isFirst: number == 0, horizontal: horizontal) {
                    header = row
                    continue
                }
                if let first = header.first {
                    var name: Cell?
                    var values: [String] = []
                    for cell in row {
                        guard let column = header.first(where: { cell.rect.midX >= $0.rect.minX && cell.rect.midX <= $0.rect.maxX }) else { continue }
                        // A header can stand over several columns: the first cell of the first one names the row.
                        if column.rect == first.rect, name == nil {
                            name = cell
                        } else if !isEmptyMark(cell.text) {
                            values.append("\(CharacterSheetPairVerifier.trimmedLabel(column.text)): \(cell.text)")
                        }
                    }
                    guard let name, !isEmptyMark(name.text) else { continue }
                    add(name.text, values.joined(separator: "; "), table: CharacterSheetPairVerifier.trimmedLabel(first.text), at: name)
                } else {
                    var index = 0
                    while index < row.count {
                        let label = row[index]
                        let next = index + 1 < row.count ? row[index + 1] : nil
                        if label.text.contains(where: \.isLetter), let next, next.rect.minX - label.rect.maxX <= 3 {
                            if !isEmptyMark(next.text) { add(CharacterSheetPairVerifier.trimmedLabel(label.text), next.text, at: label) }
                            index += 2
                        } else {
                            // A list: its cells are as wide as the section. A label with an empty value box is not.
                            if label.text.contains(where: \.isLetter), label.rect.width >= sectionWidth * 0.8 { add(label.text, "", at: label) }
                            index += 1
                        }
                    }
                }
            }
        }
        // Text outside the grid (the sheet's banner, a page number) is printed; only a written `Label: value` counts.
        for pair in labelledPairs(in: lines(of: loose)) {
            result.append(((0, 0, 0), CharacterSheetPair(label: pair.label, value: pair.value, page: page, section: "")))
        }
        return result.sorted { $0.order < $1.order }.map(\.pair)
    }

    // MARK: - Cells

    /// The closed cell around the middle of `word`: the nearest rule on each of the four sides.
    private static func cell(around word: Word, horizontal: [CGRect], vertical: [CGRect], pageSize: CGSize) -> (rect: CGRect, top: CGRect)? {
        let midX = word.rect.midX, midY = word.rect.midY
        let across = horizontal.filter { $0.minX - 0.5 <= midX && $0.maxX + 0.5 >= midX }
        let along = vertical.filter { $0.minY - 0.5 <= midY && $0.maxY + 0.5 >= midY }
        guard let top = across.filter({ $0.midY > midY }).min(by: { $0.midY < $1.midY }),
              let bottom = across.filter({ $0.midY < midY }).max(by: { $0.midY < $1.midY }),
              let left = along.filter({ $0.midX <= word.rect.minX + 1.5 }).max(by: { $0.midX < $1.midX }),
              let right = along.filter({ $0.midX >= word.rect.maxX - 1.5 }).min(by: { $0.midX < $1.midX })
        else { return nil }
        let rect = CGRect(x: left.midX, y: bottom.midY, width: right.midX - left.midX, height: top.midY - bottom.midY)
        guard rect.width < pageSize.width * 0.7, rect.height < pageSize.height * 0.5 else { return nil }
        return (rect, top)
    }

    private static func isSame(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 2 && abs(a.maxX - b.maxX) <= 2 && abs(a.minY - b.minY) <= 2 && abs(a.maxY - b.maxY) <= 2
    }

    /// Which table each rule belongs to: rules that touch are one table.
    private static func joinedRules(_ rules: [CGRect]) -> [CGRect: Int] {
        let sorted = rules.sorted { $0.minX < $1.minX }
        var parent = Array(sorted.indices)
        func root(_ index: Int) -> Int {
            var index = index
            while parent[index] != index {
                parent[index] = parent[parent[index]]
                index = parent[index]
            }
            return index
        }
        for a in sorted.indices {
            let reach = sorted[a].insetBy(dx: -0.8, dy: -0.8)
            for b in sorted.indices.dropFirst(a + 1) {
                if sorted[b].minX > reach.maxX { break }
                if reach.intersects(sorted[b].insetBy(dx: -0.8, dy: -0.8)) { parent[root(a)] = root(b) }
            }
        }
        return Dictionary(sorted.indices.map { (sorted[$0], root($0)) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: - Text

    /// The words of a cell as lines, top to bottom.
    private static func lines(of words: [Word]) -> [String] {
        var rows: [[Word]] = []
        for word in words.sorted(by: { $0.rect.midY > $1.rect.midY }) {
            if let first = rows.last?.first, abs(first.rect.midY - word.rect.midY) < max(first.rect.height, word.rect.height) * 0.5 {
                rows[rows.count - 1].append(word)
            } else {
                rows.append([word])
            }
        }
        return rows.map { row in
            var text = ""
            for word in row.sorted(by: { $0.rect.minX < $1.rect.minX }) {
                // A mark that the text layer has as a word of its own (a comma after a closing quote) stays with it.
                if !text.isEmpty, !word.text.allSatisfy({ ",.;:".contains($0) }) { text += " " }
                text += word.text
            }
            return text
        }
    }

    /// `Label: value`, when `line` is written that way.
    private static func labelled(_ line: String) -> (label: String, value: String)? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let label = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
        guard label.contains(where: \.isLetter), label.split(separator: " ").count <= maximumLabelWords else { return nil }
        return (label, String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces))
    }

    /// The written `Label: value` pairs of the lines of a cell; a line without a label goes on
    /// with the value above it.
    private static func labelledPairs(in lines: [String]) -> [(label: String, value: String)] {
        var result: [(label: String, value: String)] = []
        var isLabelled = false
        for line in lines {
            if let pair = labelled(line) {
                result.append(pair)
                isLabelled = true
            } else if isLabelled, let last = result.indices.last {
                result[last].value = [result[last].value, line].filter { !$0.isEmpty }.joined(separator: " ")
            }
        }
        return result.filter { !$0.value.isEmpty && !CharacterSheetPairVerifier.isPlaceholder($0.value) }
    }

    /// A cell with only dashes or slashes stands for nothing written.
    private static func isEmptyMark(_ text: String) -> Bool {
        text.allSatisfy { "-–—_./ ".contains($0) }
    }

    // MARK: - Sections and rows

    private static func isBefore(_ a: Cell, _ b: Cell) -> Bool {
        abs(a.rect.midY - b.rect.midY) < min(a.rect.height, b.rect.height) * 0.5 ? a.rect.minX < b.rect.minX : a.rect.midY > b.rect.midY
    }

    private static func sectionTitle(_ cell: Cell) -> String {
        CharacterSheetPairVerifier.trimmedLabel(cell.text)
    }

    /// The title a cell stands under, in its own table: the nearest row of titles above it (or
    /// beside it, for what is written into the title bar), in it the one that starts left of the cell.
    private static func section(of cell: Cell, titles: [Cell]) -> Int? {
        let above = titles.indices.filter {
            titles[$0].table == cell.table && titles[$0].rect.midY > cell.rect.midY - cell.rect.height * 0.5
        }
        guard let nearest = above.min(by: { titles[$0].rect.midY < titles[$1].rect.midY }) else { return nil }
        let row = above.filter { abs(titles[$0].rect.midY - titles[nearest].rect.midY) < titles[nearest].rect.height * 0.5 }
        let left = row.filter { titles[$0].rect.minX <= cell.rect.midX }
        return left.max { titles[$0].rect.minX < titles[$1].rect.minX } ?? row.min { titles[$0].rect.minX < titles[$1].rect.minX }
    }

    private static func rows(of cells: [Cell]) -> [[Cell]] {
        var rows: [[Cell]] = []
        for cell in cells.sorted(by: { $0.rect.midY > $1.rect.midY }) {
            if let first = rows.last?.first, abs(first.rect.midY - cell.rect.midY) < min(first.rect.height, cell.rect.height) * 0.5 {
                rows[rows.count - 1].append(cell)
            } else {
                rows.append([cell])
            }
        }
        return rows.map { $0.sorted { $0.rect.minX < $1.rect.minX } }
    }

    /// A row of column names: at least two cells of words over other rows, set off from them by a
    /// double or a heavier rule, or, as the first row of three columns or more, standing over numbers.
    private static func isHeader(_ row: [Cell], following: ArraySlice<[Cell]>, isFirst: Bool, horizontal: [CGRect]) -> Bool {
        guard row.count >= 2, let next = following.first,
              row.allSatisfy({ $0.text.contains(where: \.isLetter) && !$0.text.contains(where: \.isNumber) }) else { return false }
        let isSetOff = row.allSatisfy { cell in
            horizontal.contains {
                guard $0.minX <= cell.rect.midX, $0.maxX >= cell.rect.midX else { return false }
                let below = cell.rect.minY - $0.midY
                return abs(below) <= 0.8 ? $0.height >= heavyRule : below > 0.8 && below <= doubleRuleGap
            }
        }
        return isSetOff || isFirst && row.count >= 3 && next.contains { $0.text.contains(where: \.isNumber) }
    }
}

#endif
