// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation

/// A piece of text of a character sheet with the rectangle it occupies on the page (PDF
/// orientation: y grows upwards; a photo's normalized rectangle follows the same rule).
struct CharacterSheetPiece: Equatable, Sendable {
    enum Role: Equatable, Sendable {
        /// A form field's filled value: always a value.
        case value
        /// Printed text on a page with a form: always a label.
        case label
        /// Printed text on a page without a form: a label or a value, `CharacterSheetPairing`
        /// tells by how it is written.
        case text
    }

    var text: String
    var rect: CGRect
    var role: Role

    var midX: CGFloat { rect.midX }
    var midY: CGFloat { rect.midY }
}

/// Pairs the labels of a sheet with their values by where they stand: a value is right of its
/// label in the same row, or below it, or the label is inside or below the value's box. This is
/// code, not a guess: a pair is two pieces of the sheet that stand together, so a value is never
/// made up and never comes from the other side of the page.
enum CharacterSheetPairing {
    /// Pieces further apart than this share of the page's width (in a row) or height (in a
    /// column) do not belong together.
    static let maximumRowGapShare: CGFloat = 0.3
    static let maximumColumnGapShare: CGFloat = 0.08
    /// A longer piece is a sentence of prose, neither a label nor a value.
    static let maximumWordsPerPiece = 10
    /// A piece taller than this many times the typical piece is a banner.
    static let maximumBannerHeightFactor: CGFloat = 5

    /// Every written name and value of a page, as pairs: a table (a header with values stacked
    /// under it) gives one pair per row, with the table named by its first header; a label
    /// with a value beside or below it gives a pair; written text that no label claims is kept
    /// under the label nearest to it, so nothing that was written is dropped.
    static func pairs(of allPieces: [CharacterSheetPiece], page: Int, pageSize: CGSize, fields: [CGRect] = [], isForm: Bool = false) -> [CharacterSheetPair] {
        if !isForm, let prose = prosePair(of: allPieces, page: page) { return [prose] }
        let pieces = isForm ? allPieces : mergingAdjacentLabels(allPieces)
        // A banner (the sheet's title in large type) is neither a label nor a value.
        let heights = pieces.map(\.rect.height).sorted()
        let typical = heights.isEmpty ? 0 : heights[heights.count / 2]
        // A piece without a letter or digit (a lone "+" or "=") is a mark, not a label or value.
        let usable = pieces.filter {
            $0.rect.height <= typical * maximumBannerHeightFactor
                && $0.text.contains { $0.isLetter || $0.isNumber } && $0.text.split(separator: " ").count <= maximumWordsPerPiece
                && !CharacterSheetPairVerifier.looksLikeFormulaCaption($0.text)
        }
        let allLabels = usable.filter { isLabel($0) }
        var allValues = usable.filter { !isLabel($0) }

        // A name written beside a value box is the box's label (a language, a specialty); a name
        // beside an empty box is the box's and has no value.
        var named: [(rect: CGRect, pair: CharacterSheetPair)] = []
        if !isForm {
            let boxes = CharacterSheetValueBoxes.boxes(from: fields)
            var consumed: Set<Int> = []
            for (nameIndex, name) in allValues.enumerated() where name.role == .value && name.text.contains(where: \.isLetter) && !consumed.contains(nameIndex) {
                let n = name.rect
                guard let box = boxes
                    .filter({ $0.minX >= n.maxX - 2 && $0.minX - n.maxX <= maximumNameToBoxGap && abs($0.midY - n.midY) <= max(n.height, 8) * 0.8 })
                    .min(by: { $0.minX < $1.minX })
                else { continue }
                // A label right before the name (nothing between) is the name's own: the name is its value.
                let hasOwnLabel = allLabels.contains { label in
                    let l = label.rect
                    guard abs(l.midY - n.midY) <= max(l.height, n.height) * 0.6, l.maxX <= n.minX + 1 else { return false }
                    return !boxes.contains { $0.minX >= l.maxX - 1 && $0.maxX <= n.minX + 1 && abs($0.midY - n.midY) <= max(n.height, 8) * 0.8 }
                }
                guard !hasOwnLabel else { continue }
                let region = box.insetBy(dx: -1.5, dy: -1.5)
                let number = allValues.enumerated().first { index, other in
                    index != nameIndex && !consumed.contains(index) && other.role == .value && !other.text.contains(where: \.isLetter)
                        && region.contains(CGPoint(x: other.rect.midX, y: other.rect.midY))
                }
                consumed.insert(nameIndex)
                if let number {
                    consumed.insert(number.offset)
                    let text = number.element.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    let label = CharacterSheetPairVerifier.trimmedLabel(name.text)
                    if label.contains(where: \.isLetter), !CharacterSheetPairVerifier.isPlaceholder(text) {
                        named.append((name.rect, CharacterSheetPair(label: label, value: text, page: page, origin: CGPoint(x: name.rect.minX, y: name.rect.midY))))
                    }
                }
            }
            allValues = allValues.enumerated().filter { !consumed.contains($0.offset) }.map(\.element)
        }

        // Tables first: their headers and cells are not pairs of their own.
        let found = tables(labels: allLabels, values: allValues, pieces: usable, fields: fields, isForm: isForm)
        let labels = allLabels.enumerated().filter { !found.labelIndices.contains($0.offset) }.map(\.element)
        let values = allValues.enumerated().filter { !found.valueIndices.contains($0.offset) }.map(\.element)

        struct Candidate {
            let label: Int
            let value: Int
            let cost: CGFloat
        }
        var candidates: [Candidate] = []
        for (labelIndex, label) in labels.enumerated() {
            for (valueIndex, value) in values.enumerated() {
                guard let cost = cost(label: label, value: value, in: usable, pageSize: pageSize, typicalHeight: typical) else { continue }
                candidates.append(Candidate(label: labelIndex, value: valueIndex, cost: cost))
            }
        }
        candidates.sort { ($0.cost, $0.label, $0.value) < ($1.cost, $1.label, $1.value) }

        var usedLabels: Set<Int> = []
        var usedValues: Set<Int> = []
        // Each item stands where its label stands: top to bottom, then left to right.
        var items: [(rect: CGRect, pair: CharacterSheetPair)] = []
        func add(label: CharacterSheetPiece, value: CharacterSheetPiece) {
            let name = CharacterSheetPairVerifier.trimmedLabel(label.text)
            let text = value.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard name.contains(where: \.isLetter), !CharacterSheetPairVerifier.isPlaceholder(text) else { return }
            items.append((label.rect, CharacterSheetPair(label: name, value: text, page: page, origin: CGPoint(x: label.rect.minX, y: label.rect.midY))))
        }
        for candidate in candidates where !usedLabels.contains(candidate.label) && !usedValues.contains(candidate.value) {
            usedLabels.insert(candidate.label)
            usedValues.insert(candidate.value)
            add(label: labels[candidate.label], value: values[candidate.value])
        }
        // Written text no label claimed goes to the label nearest to it.
        for (valueIndex, value) in values.enumerated() where !usedValues.contains(valueIndex) && value.text.contains(where: \.isLetter) {
            let best = labels
                .compactMap { label in cost(label: label, value: value, in: usable, pageSize: pageSize, typicalHeight: typical).map { (label, $0) } }
                .min { $0.1 < $1.1 }
            if let best {
                add(label: best.0, value: value)
            } else if let nearest = labels.min(by: { distance($0.rect, value.rect) < distance($1.rect, value.rect) }) {
                add(label: nearest, value: value)
            }
        }
        items += named
        for table in found.tables {
            for row in table.rows {
                items.append((table.rect, CharacterSheetPair(label: row.name, value: row.value, page: page, table: table.title)))
            }
        }
        items.sort { a, b in
            abs(a.rect.midY - b.rect.midY) < max(a.rect.height, b.rect.height) * 0.5
                ? a.rect.minX < b.rect.minX
                : a.rect.midY > b.rect.midY
        }
        return items.map(\.pair)
    }

    /// How far a written name may stand from the value box it names.
    static let maximumNameToBoxGap: CGFloat = 90

    /// Two labels side by side with no gap are one label: a value written between their words
    /// (`Max.` `9` `TP`) split them.
    static func mergingAdjacentLabels(_ pieces: [CharacterSheetPiece]) -> [CharacterSheetPiece] {
        var result = pieces
        // A caption in parentheses right under a label (`IN` and `(Idee)`) belongs to the label
        // nearest to it.
        var index = 0
        while index < result.count {
            let caption = result[index]
            guard isLabel(caption), caption.text.hasPrefix("("), caption.text.hasSuffix(")"), caption.text.split(separator: " ").count <= 2 else { index += 1; continue }
            let candidates = result.indices.filter { other in
                guard other != index else { return false }
                let a = result[other]
                guard isLabel(a), a.role == caption.role, !a.text.hasPrefix("("), a.text.split(separator: " ").count <= 2 else { return false }
                let overlap = min(a.rect.maxX, caption.rect.maxX) - max(a.rect.minX, caption.rect.minX)
                return overlap >= min(a.rect.width, caption.rect.width) * 0.5 && a.rect.midY >= caption.rect.midY - 1
                    && a.rect.midY - caption.rect.midY <= max(a.rect.height, caption.rect.height)
            }
            guard let best = candidates.min(by: { result[$0].rect.midY - caption.rect.midY < result[$1].rect.midY - caption.rect.midY }) else { index += 1; continue }
            let a = result[best]
            result[best] = CharacterSheetPiece(text: a.text + " " + caption.text, rect: a.rect.union(caption.rect), role: a.role)
            result.remove(at: index)
            if best > index { /* the merged label moved down by one */ }
            index = 0
        }
        // Two labels side by side with no gap: a value written between their words split them.
        index = 0
        while index < result.count {
            let a = result[index]
            guard isLabel(a), a.text.split(separator: " ").count <= 2 else { index += 1; continue }
            let partner = result.indices.first { other in
                guard other != index else { return false }
                let b = result[other]
                guard isLabel(b), b.text.split(separator: " ").count <= 2, b.role == a.role else { return false }
                let gap = b.rect.minX - a.rect.maxX
                return gap >= -1 && gap <= max(a.rect.height, b.rect.height) * 0.4
                    && abs(a.rect.midY - b.rect.midY) <= max(a.rect.height, b.rect.height) * 0.3
            }
            guard let partner else { index += 1; continue }
            let b = result[partner]
            result[index] = CharacterSheetPiece(text: a.text + " " + b.text, rect: a.rect.union(b.rect), role: a.role)
            result.remove(at: partner)
            if partner < index { index -= 1 }
        }
        return result
    }

    // MARK: - Prose

    /// A page that is mostly sentences (a character's background story) is one value, under the
    /// page's heading: the text between the heading and the last sentence, in reading order.
    static func prosePair(of pieces: [CharacterSheetPiece], page: Int) -> CharacterSheetPair? {
        let long = pieces.filter { $0.text.split(separator: " ").count > maximumWordsPerPiece }
        let total = pieces.reduce(0) { $0 + $1.text.count }
        guard long.count >= 5, total > 0, Double(long.reduce(0) { $0 + $1.text.count }) / Double(total) >= 0.6 else { return nil }
        let top = long.map(\.rect.maxY).max() ?? 0
        let bottom = long.map(\.rect.minY).min() ?? 0
        let heading = pieces
            .filter { $0.rect.minY >= top - 1 && $0.text.count <= 40 && !$0.text.contains(where: \.isNumber) && $0.text.contains(where: \.isLetter) }
            .max { $0.rect.maxY < $1.rect.maxY }
        // The last line of a paragraph is short, and lies under the last long line.
        let lineHeight = long.map(\.rect.height).sorted()[long.count / 2]
        let body = pieces.filter { piece in
            piece.rect.midY >= bottom - lineHeight * 1.6 && piece.rect.midY <= (heading?.rect.minY ?? .infinity) - 1 && piece != heading
        }
        var rows: [[CharacterSheetPiece]] = []
        for piece in body.sorted(by: { $0.rect.midY > $1.rect.midY }) {
            if let row = rows.last, let first = row.first, abs(first.rect.midY - piece.rect.midY) < max(first.rect.height, piece.rect.height) * 0.5 {
                rows[rows.count - 1].append(piece)
            } else {
                rows.append([piece])
            }
        }
        var text = ""
        var previousY: CGFloat?
        var previousHeight: CGFloat = 0
        for row in rows {
            let y = row.map(\.rect.midY).reduce(0, +) / CGFloat(row.count)
            let height = row.map(\.rect.height).max() ?? 0
            if let previousY {
                text += previousY - y > min(previousHeight, height) * 1.9 ? "\n\n" : " "
            }
            text += row.sorted { $0.rect.minX < $1.rect.minX }.map(\.text).joined(separator: " ")
            previousY = y
            previousHeight = height
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let label = heading.map { CharacterSheetPairVerifier.trimmedLabel($0.text) } ?? ""
        return CharacterSheetPair(label: label.isEmpty ? "Text" : label, value: text, page: page)
    }

    // MARK: - Tables

    struct Table {
        var title: String
        /// The header row's box, to place the table in reading order.
        var rect: CGRect
        var rows: [(name: String, value: String)]
    }

    /// The tables of a page: a header (a label) with at least two values stacked under it in its
    /// column, and the headers on the same line that have a value under them. Each row of cells
    /// that stand on one line is a row: its first cell is the name, the others follow as
    /// `Header: cell`. A value with a label right beside it is that label's, not a cell. Columns
    /// on one line are one table, unless a column of text starts after a gap (two tables side by
    /// side, such as weapons and armor).
    static func tables(
        labels: [CharacterSheetPiece],
        values: [CharacterSheetPiece],
        pieces: [CharacterSheetPiece],
        fields: [CGRect] = [],
        isForm: Bool = false
    ) -> (tables: [Table], labelIndices: Set<Int>, valueIndices: Set<Int>) {
        // A label of a printed row (`WAFFENLOS +0`) is no header: it has a digit, or a piece with a
        // digit stands right of it on its line.
        let isPrintedRow: [Bool] = labels.indices.map { index in
            let l = labels[index].rect
            return labels[index].text.contains(where: \.isNumber) || (isForm ? labels : labels + values).contains { other in
                other.text.contains(where: \.isNumber) && other.rect.minX >= l.maxX
                    && other.rect.minX - l.maxX <= l.height * 8 && abs(other.rect.midY - l.midY) <= l.height * 0.6
            }
        }

        // Values that have a label beside them are pairs, not cells.
        let beside = Set(values.indices.filter { index in
            let v = values[index].rect
            return labels.indices.contains { labelIndex in
                let label = labels[labelIndex]
                if isPrintedRow[labelIndex] { return false }
                let l = label.rect
                let gap = v.minX - l.maxX
                let overlap = label.text.hasSuffix("=") || label.text.hasSuffix(":") ? l.height * 1.5 : l.height * 0.3
                guard gap >= -overlap, gap <= max(v.height, l.height) * (label.text.hasSuffix(":") ? 12 : 3), abs(v.midY - l.midY) <= max(v.height, l.height) * 0.6 + 1 else { return false }
                let between = CGRect(x: l.maxX, y: min(l.minY, v.minY), width: max(gap, 0), height: max(l.maxY, v.maxY) - min(l.minY, v.minY))
                return !isBlocked(between, by: pieces, except: [label, values[index]])
            }
        })

        // The values stacked under each label: a value belongs to the nearest header above it in
        // its column, so another header in between ends a stack. A header has letters.
        var stacks: [[Int]] = Array(repeating: [], count: labels.count)
        // Touching fields are one cluster (a table's cells).
        var cluster = Array(fields.indices)
        func root(_ index: Int) -> Int {
            var index = index
            while cluster[index] != index { cluster[index] = cluster[cluster[index]]; index = cluster[index] }
            return index
        }
        // Left to right, so a field is only compared with those that start before it ends: a page can draw many boxes.
        let leftToRight = fields.indices.sorted { fields[$0].minX < fields[$1].minX }
        for (position, a) in leftToRight.enumerated() {
            let reach = fields[a].insetBy(dx: -4, dy: -4)
            for b in leftToRight[(position + 1)...] {
                let other = fields[b].insetBy(dx: -4, dy: -4)
                if other.minX >= reach.maxX { break }
                if reach.intersects(other) { cluster[root(a)] = root(b) }
            }
        }
        // The cluster of the box around a point; a point between lines (a grid has no boxes) is in the
        // cluster of the nearest line, within reach of a cell.
        func fieldComponent(of rect: CGRect) -> Int? {
            let point = CGPoint(x: rect.midX, y: rect.midY)
            if let box = fields.indices.first(where: { fields[$0].width > 3 && fields[$0].height > 3 && fields[$0].contains(point) }) { return root(box) }
            var best: (index: Int, distance: CGFloat)?
            for index in fields.indices {
                let f = fields[index]
                let dx = max(f.minX - point.x, 0, point.x - f.maxX)
                let dy = max(f.minY - point.y, 0, point.y - f.maxY)
                let distance = hypot(dx, dy)
                if best == nil || distance < best!.distance { best = (index, distance) }
            }
            guard let best, best.distance <= 40 else { return nil }
            return root(best.index)
        }

        // Cells on the line of a printed row (`WAFFENLOS +0 …`) belong to that row, not to a table.
        let onPrintedRow = Set(values.indices.filter { index in
            let v = values[index].rect
            return labels.indices.contains { labelIndex in
                let l = labels[labelIndex].rect
                return isPrintedRow[labelIndex] && (fieldComponent(of: l) == nil || fieldComponent(of: l) == fieldComponent(of: v)) && v.minX >= l.maxX - 1 && v.minX - l.maxX <= max(v.height, l.height) * 12 && abs(v.midY - l.midY) <= max(v.height, l.height) * 0.6
            }
        })
        for index in values.indices where !beside.contains(index) && !(!isForm && onPrintedRow.contains(index)) {
            let v = values[index].rect
            let header = labels.indices
                .filter { !isPrintedRow[$0] && !labels[$0].text.hasSuffix(":") && labels[$0].text.filter(\.isLetter).count >= 2 && labels[$0].rect.height <= v.height * 3 && v.maxY <= labels[$0].rect.minY + labels[$0].rect.height * 0.3 && isColumn(labels[$0].rect, v) }
                .min { labels[$0].rect.minY - v.maxY < labels[$1].rect.minY - v.maxY }
            if let header { stacks[header].append(index) }
        }
        for index in stacks.indices {
            stacks[index].sort { values[$0].rect.maxY > values[$1].rect.maxY }
        }

        // Header lines: the labels with a stack that stand on one line, left to right.
        let withStack = labels.indices.filter { !stacks[$0].isEmpty }.sorted { labels[$0].rect.midY > labels[$1].rect.midY }
        var lines: [[Int]] = []
        for index in withStack {
            if let first = lines.last?.first, abs(labels[first].rect.midY - labels[index].rect.midY) <= max(labels[first].rect.height, labels[index].rect.height) * 0.6 {
                lines[lines.count - 1].append(index)
            } else {
                lines.append([index])
            }
        }

        var tables: [Table] = []
        var labelIndices: Set<Int> = []
        var valueIndices: Set<Int> = []
        for line in lines {
            let sorted = line.sorted { labels[$0].rect.minX < labels[$1].rect.minX }
            // Without a column of two values it is no table.
            // On a form a row of cells that touch is a table, even with one filled row.
            guard sorted.contains(where: { stacks[$0].count >= 2 }) || (!fields.isEmpty && sorted.count >= 2) else { continue }
            var groups: [[Int]] = []
            var previousMaxX = -CGFloat.infinity
            // Headers of the line without values (an empty column) still stand in the table.
            let lineMidY = labels[sorted[0]].rect.midY
            let lineHeaders = labels.indices.filter { !isPrintedRow[$0] && abs(labels[$0].rect.midY - lineMidY) <= labels[sorted[0]].rect.height * 0.6 }
            var previousComponent: Int?
            for column in sorted {
                let extent = stacks[column].reduce(labels[column].rect) { $0.union(values[$1].rect) }
                for header in lineHeaders where labels[header].rect.maxX <= extent.minX {
                    previousMaxX = max(previousMaxX, labels[header].rect.maxX)
                }
                // On a form the cells of one table touch: a column whose cells are not joined to
                // the previous column's cells starts a table, whatever the gap.
                let component = stacks[column].lazy.compactMap { fieldComponent(of: values[$0].rect) }.first
                let startsTable: Bool
                if let component, let previousComponent {
                    startsTable = component != previousComponent
                } else {
                    startsTable = groups.isEmpty
                    || extent.minX - previousMaxX >= minimumTableGap * 3.5
                    || (stacks[column].count >= 2 && extent.minX - previousMaxX >= minimumTableGap && isMostlyText(stacks[column].map { values[$0] }))
                }
                if let component { previousComponent = component }
                if startsTable { groups.append([column]) } else { groups[groups.count - 1].append(column) }
                previousMaxX = max(previousMaxX, extent.maxX)
            }
            for columns in groups {
                // A cell belongs to the column whose header is nearest to its middle.
                var cells: [(value: Int, column: Int)] = []
                for column in columns {
                    for index in stacks[column] where !valueIndices.contains(index) {
                        let owner = columns.filter { stacks[$0].contains(index) }
                            .min { abs(labels[$0].rect.midX - values[index].rect.midX) < abs(labels[$1].rect.midX - values[index].rect.midX) } ?? column
                        if owner == column { cells.append((index, column)) }
                    }
                }
                guard cells.count >= 2, isMostlyText(cells.filter { $0.column == columns[0] }.map { values[$0.value] }) else { continue }
                var rows: [[(value: Int, column: Int)]] = []
                for cell in cells.sorted(by: { values[$0.value].rect.midY > values[$1.value].rect.midY }) {
                    let v = values[cell.value].rect
                    if let first = rows.last?.first, abs(values[first.value].rect.midY - v.midY) <= max(values[first.value].rect.height, v.height) * 0.6 {
                        rows[rows.count - 1].append(cell)
                    } else {
                        rows.append([cell])
                    }
                }
                let title = CharacterSheetPairVerifier.trimmedLabel(labels[columns[0]].text)
                let tableRows = rows.map { row -> (name: String, value: String) in
                    let ordered = row.sorted { values[$0.value].rect.minX < values[$1.value].rect.minX }
                    // A row that does not start in the first column has no written name: a printed
                    // label at its left names it (`WAFFENLOS`), else the header of its first cell.
                    let isNamed = ordered[0].column == columns[0]
                    let first = values[ordered[0].value].rect
                    let printedName = isNamed ? nil : labels.indices.filter { index in
                        let l = labels[index].rect
                        return isPrintedRow[index] && l.maxX <= first.minX && l.minX >= labels[columns[0]].rect.minX - first.height
                            && abs(l.midY - first.midY) <= max(l.height, first.height) * 0.6
                    }.min { labels[$0].rect.minX < labels[$1].rect.minX }
                    if let printedName { labelIndices.insert(printedName) }
                    let name = isNamed
                        ? values[ordered[0].value].text.trimmingCharacters(in: .whitespacesAndNewlines)
                        : CharacterSheetPairVerifier.trimmedLabel(labels[printedName ?? ordered[0].column].text)
                    let rest = (isNamed ? Array(ordered.dropFirst()) : ordered).map {
                        "\(CharacterSheetPairVerifier.trimmedLabel(labels[$0.column].text)): \(values[$0.value].text.trimmingCharacters(in: .whitespacesAndNewlines))"
                    }
                    return (name, rest.joined(separator: "; "))
                }
                tables.append(Table(title: title, rect: labels[columns[0]].rect, rows: tableRows))
                labelIndices.formUnion(columns)
                valueIndices.formUnion(cells.map(\.value))
            }
        }
        return (tables, labelIndices, valueIndices)
    }

    /// Columns closer than this (points) are one table.
    static let minimumTableGap: CGFloat = 12

    /// Whether most of `cells` are words, not numbers.
    private static func isMostlyText(_ cells: [CharacterSheetPiece]) -> Bool {
        let words = cells.filter { cell in cell.text.filter(\.isLetter).count > cell.text.filter(\.isNumber).count }
        return words.count * 2 >= cells.count
    }

    /// How far apart the middles of two boxes are.
    private static func distance(_ a: CGRect, _ b: CGRect) -> CGFloat {
        hypot(a.midX - b.midX, a.midY - b.midY)
    }

    /// Whether `value` stands in the column of `header`: the middle of one is within the other.
    private static func isColumn(_ header: CGRect, _ value: CGRect) -> Bool {
        (value.minX...value.maxX).contains(header.midX) || (header.minX...header.maxX).contains(value.midX)
            || min(value.maxX, header.maxX) - max(value.minX, header.minX) > 0
    }

    /// Whether `piece` is a label: on a form's page the printed text is, otherwise a text that
    /// ends with a colon or is written in capitals (`VOLK:`, `KÖRPER`) and is not a number.
    static func isLabel(_ piece: CharacterSheetPiece) -> Bool {
        switch piece.role {
        case .value: return false
        case .label: return true
        case .text: break
        }
        let text = piece.text.trimmingCharacters(in: .whitespaces)
        if text.hasSuffix(":") { return true }
        // A roman numeral (a rank: I, III) is written, not printed.
        if text.wholeMatch(of: #/[IVXLC]+/#) != nil { return false }
        let letters = text.filter(\.isLetter)
        return letters.count >= 2 && letters.allSatisfy(\.isUppercase)
    }

    // MARK: - Cost

    /// How well `value` fits `label`, lower is better; `nil` when they do not stand together.
    /// Another piece between them (in their row or column) breaks the pairing.
    private static func cost(label: CharacterSheetPiece, value: CharacterSheetPiece, in pieces: [CharacterSheetPiece], pageSize: CGSize, typicalHeight: CGFloat) -> CGFloat? {
        let l = label.rect
        // A label set much larger than the text is a heading (`FERTIGKEITEN`): it names what
        // stands beside it, not the first value below it.
        let isHeading = label.role != .value && typicalHeight > 0 && l.height > typicalHeight * 1.8 && label.text.filter(\.isLetter).allSatisfy(\.isUppercase)
        let v = value.rect
        let height = max(l.height, v.height)
        let tolerance = height * 0.3
        // A piece several times taller than the other is a title or a banner, not a value.
        if value.role != .value, v.height > l.height * 3 || l.height > v.height * 3 { return nil }

        // The value is written over the label (a number in the middle of its caption).
        if value.role == .value, v.midX >= l.minX, v.midX <= l.maxX, v.midY >= l.minY - tolerance, v.midY <= l.maxY + tolerance {
            return 0.5
        }

        // The label stands inside the value's box (the box's caption in a corner).
        if v.insetBy(dx: -tolerance, dy: -tolerance).contains(CGPoint(x: l.minX, y: l.midY)), v.width > l.width * 0.5 {
            return 1
        }

        // The value is right of the label, in the same row.
        let gap = v.minX - l.maxX
        if gap >= -tolerance, abs(v.midY - l.midY) <= height * 0.6 + 1, gap <= pageSize.width * maximumRowGapShare {
            let between = CGRect(x: l.maxX, y: min(l.minY, v.minY), width: max(gap, 0), height: max(l.maxY, v.maxY) - min(l.minY, v.minY))
            if !isBlocked(between, by: pieces, except: [label, value]) {
                // A value far right in the row (a written line) still belongs to the label of its row.
                return gap > 24 ? 24 + (gap - 24) * 0.2 : max(gap, 0)
            }
        }

        // A value with another label in its own row (right before it) is that label's.
        let hasOwnRowLabel = pieces.contains { other in
            guard other != label, other != value, isLabel(other), other.text.hasSuffix(":") else { return false }
            let o = other.rect
            let rowGap = v.minX - o.maxX
            return rowGap >= -tolerance && rowGap <= height * 4 && abs(v.midY - o.midY) <= height * 0.6 + 1
        }

        // The value is below the label, in the same column.
        let below = l.minY - v.maxY
        if !hasOwnRowLabel, !isHeading, below >= -tolerance, below <= pageSize.height * maximumColumnGapShare, isSameColumn(l, v, height: height) {
            let between = CGRect(x: max(l.minX, v.minX), y: v.maxY, width: max(min(l.maxX, v.maxX) - max(l.minX, v.minX), 0), height: max(below, 0))
            if !isBlocked(between, by: pieces, except: [label, value]) {
                return 5 + below * 2 + abs(v.midX - l.midX) * 0.3
            }
        }

        // The label is below the value (the caption under a box or under a number).
        do {
            let above = v.minY - l.maxY
            if !hasOwnRowLabel, above >= -tolerance, above <= pageSize.height * maximumColumnGapShare, isSameColumn(l, v, height: 0) {
                let between = CGRect(x: max(l.minX, v.minX), y: l.maxY, width: max(min(l.maxX, v.maxX) - max(l.minX, v.minX), 0), height: max(above, 0))
                if !isBlocked(between, by: pieces, except: [label, value]) {
                    return 5 + above * 2 + abs(v.midX - l.midX) * 0.3
                }
            }
        }
        return nil
    }

    private static func isSameColumn(_ a: CGRect, _ b: CGRect, height: CGFloat) -> Bool {
        let overlap = min(a.maxX, b.maxX) - max(a.minX, b.minX)
        return overlap >= min(a.width, b.width) * 0.2 || -overlap <= height * 4
    }

    private static func isBlocked(_ region: CGRect, by pieces: [CharacterSheetPiece], except: [CharacterSheetPiece]) -> Bool {
        guard region.width > 0, region.height > 0 else { return false }
        return pieces.contains { piece in
            guard !except.contains(piece) else { return false }
            let overlap = piece.rect.intersection(region)
            return !overlap.isNull && overlap.width * overlap.height > piece.rect.width * piece.rect.height * 0.3
        }
    }
}

#endif
