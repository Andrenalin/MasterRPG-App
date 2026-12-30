// @copyright André Trettin

import CoreGraphics
import Foundation

/// One word of the text layer of a PDF page. PDF coordinates: the origin is at the bottom left.
///
/// The first pass of reading a PDF page: the words the PDF has as text, with the characters it has
/// (no recognition can misread them), their places and fonts. The second pass (Vision on the rendered
/// page) adds what the layer lacks.
struct PdfLayerWord: Sendable, Equatable {
    var text: String
    /// Where the word stands. A word the end of a line cut (the PDF draws the hyphen but its text
    /// has none, "Kul" + "tes") stands where it starts: the whole word belongs to that line.
    var rect: CGRect
    /// The rest of a cut word, at the start of the next line.
    var continuation: CGRect?
    var fontSize: CGFloat
    /// The font's name has "bold", "black" or "heavy" in it.
    var isBold: Bool
    var isItalic: Bool
    /// The font's name as PDFKit gives it ("Georgia-Bold"); each reader can judge the face itself.
    var fontName = ""
}

/// One line of text of a PDF page with its place and type. PDF coordinates: the origin is at the
/// bottom left, `maxY` is the top of the line.
struct AdventureLayoutLine: Sendable, Equatable {
    var text: String
    var bounds: CGRect
    var fontSize: CGFloat
    /// Most of the line is set in a bold face.
    var isBold: Bool
    var isItalic: Bool
    /// Set upright at the edge of the page (`PdfLayerLines.uprightColumns`): a chapter tab, no text of the page.
    var isUpright = false
}

/// The text layer of one page.
struct PdfLayerPage: Sendable, Equatable {
    var number: Int
    var size: CGSize
    var words: [PdfLayerWord]
    /// Places where the page shows a picture or a character that is no text (PDFKit writes an
    /// object replacement character). Titles drawn as pictures are among them.
    var pictures: [CGRect]
    /// The boxes the page draws, each the outline of shapes that touch (`PdfLayerBoxes`).
    var boxes: [CGRect] = []
    /// `PDFPage.string`.
    var rawText: String
}

/// The boxes a page draws: a stat block is a frame, a title bar and the lines between its cells,
/// a table is its grid. Shapes that touch or overlap are one box; the box is the rectangle around
/// them. Lines and boxes as wide or high as most of the page (a frame around the page, a
/// background, a rule under the header) are no box.
enum PdfLayerBoxes {
    static func boxes(of shapes: [CGRect], pageSize: CGSize) -> [CGRect] {
        var seen = Set<[CGFloat]>()
        // A shape drawn twice (a filled and stroked frame) adds nothing and costs a comparison with every group.
        let candidates = shapes.filter {
            $0.width < pageSize.width * maximumShare && $0.height < pageSize.height * maximumShare
                && seen.insert([$0.minX, $0.minY, $0.width, $0.height]).inserted
        }
        // Each shape is compared with every group: a hatched map or a dotted background has no boxes to find, and would
        // hold the import up for seconds a page.
        guard candidates.count <= maximumShapes else { return [] }
        var groups: [CGRect] = []
        for (index, shape) in candidates.enumerated() {
            if index.isMultiple(of: 512), Task.isCancelled { return [] }
            var merged = shape
            // Joining two boxes can make the new one touch a third: merge until nothing touches.
            var changed = true
            while changed {
                changed = false
                if let index = groups.firstIndex(where: { touches($0, merged) }) {
                    merged = merged.union(groups.remove(at: index))
                    changed = true
                }
            }
            groups.append(merged)
        }
        return groups.filter { $0.width < pageSize.width * maximumShare && $0.height < pageSize.height * maximumShare && $0.width > 0 && $0.height > 0 }
    }

    /// A box is narrower and lower than this share of the page.
    static let maximumShare: CGFloat = 0.7
    /// A page that draws more shapes than this is a drawing, not a layout of boxes.
    static let maximumShapes = 20_000

    private static func touches(_ first: CGRect, _ second: CGRect) -> Bool {
        first.insetBy(dx: -1.5, dy: -1.5).intersects(second.insetBy(dx: -1.5, dy: -1.5))
    }
}

/// Lines from the words of a page: words on one baseline, cut where a gutter runs between them.
///
/// PDFKit's own lines join the text of neighbouring columns when their baselines are the same and
/// cut a word whose hyphen the text layer does not have. These lines are built from the words and
/// their places only.
enum PdfLayerLines {
    /// The lines of `words`, top to bottom, left to right within a row.
    /// - Parameter boxes: the boxes the page draws (`PdfLayerReader.boxes`): a stat block, a table
    ///   with its grid, a box of text. The words of one box are not cut apart but at a gutter between
    ///   two runs of text; words in different boxes, or in a box and outside it, are.
    static func lines(of words: [PdfLayerWord], boxes: [CGRect] = []) -> [AdventureLayoutLine] {
        let upright = uprightColumns(of: items(of: words))
        let rows = rows(of: upright.rest)
        let segmentsByRow = rows.indices.map { index in
            segments(of: rows[index], cutBefore: Set(cuts(of: rows[index], at: index, in: rows, boxes: boxes)))
        }
        var consumed: Set<[Int]> = []
        var lines: [AdventureLayoutLine] = []
        for (index, segments) in segmentsByRow.enumerated() {
            for (position, segment) in segments.enumerated() where !consumed.contains([index, position]) {
                // A table row in a box whose cells run over two lines is one line, cell by cell.
                if index + 1 < segmentsByRow.count, let box = boxOfAll(segment, in: boxes),
                   case let next = segmentsByRow[index + 1],
                   let partner = next.indices.first(where: { !consumed.contains([index + 1, $0]) && boxOfAll(next[$0], in: boxes) == box && overlaps(segment, next[$0]) }),
                   let cells = cellRows(segment, next[partner]) {
                    consumed.insert([index + 1, partner])
                    if let line = line(of: cells) { lines.append(line) }
                    continue
                }
                lines += splitRunInHeading(segment).compactMap(line(of:))
            }
        }
        return lines + upright.columns.compactMap(line(of:)).map { column in
            var line = column
            line.isUpright = true
            return line
        }
    }

    /// The box all of `items` stand in, if they share one.
    private static func boxOfAll(_ items: [Item], in boxes: [CGRect]) -> Int? {
        guard let first = items.first, let shared = box(of: first, in: boxes) else { return nil }
        return items.allSatisfy { box(of: $0, in: boxes) == shared } ? shared : nil
    }

    private static func overlaps(_ first: [Item], _ second: [Item]) -> Bool {
        guard let a = first.first, let b = second.first else { return false }
        let one = first.dropFirst().reduce(a.rect) { $0.union($1.rect) }
        let two = second.dropFirst().reduce(b.rect) { $0.union($1.rect) }
        return one.minX < two.maxX && two.minX < one.maxX
    }

    /// Two rows of a table whose cells run over both ("Hellebarde (WB+2), Lang- | Schuppenhaut, Ketten-"
    /// over "bogen (WB+2) | panzer, Helm (+4)"): the items cell by cell with the cut words whole, or
    /// `nil` when the rows are no such pair. The cells are parted at a gap both rows have; the parting
    /// must join a cut word and leave no cut word inside a cell.
    static func cellRows(_ first: [Item], _ second: [Item]) -> [Item]? {
        let top = first.filter { !$0.text.isEmpty }.sorted { $0.rect.minX < $1.rect.minX }
        let bottom = second.filter { !$0.text.isEmpty }.sorted { $0.rect.minX < $1.rect.minX }
        guard let size = (top + bottom).map(\.size).max(), size > 0,
              let topY = top.first?.rect.midY, let bottomY = bottom.first?.rect.midY,
              topY > bottomY, topY - bottomY <= size * 1.8 else { return nil }
        func gaps(_ row: [Item]) -> [(index: Int, from: CGFloat, to: CGFloat)] {
            zip(row.indices, row.indices.dropFirst()).compactMap { left, right in
                row[right].rect.minX - row[left].rect.maxX >= size * 0.3 ? (right, row[left].rect.maxX, row[right].rect.minX) : nil
            }
        }
        var best: (items: [Item], joins: Int)?
        for upper in gaps(top) {
            for lower in gaps(bottom) where upper.from < lower.to && lower.from < upper.to {
                let parts = [Array(top[..<upper.index]), Array(bottom[..<lower.index]), Array(top[upper.index...]), Array(bottom[lower.index...])]
                // A cut word may only end the upper part of a cell.
                guard parts.allSatisfy({ $0.dropLast().allSatisfy { !isCut($0) } }), !isCut(parts[1].last), !isCut(parts[3].last) else { continue }
                // A cell goes on below when its upper part ends in a cut word or leaves a bracket open
                // that its lower part closes; a lower part closes no bracket the upper did not open.
                let cells = [(parts[0], parts[1]), (parts[2], parts[3])]
                guard cells.allSatisfy({ upper, lower in
                    isCut(upper.last) == startsLowercase(lower.first) && (bracketBalance(lower) >= 0 || bracketBalance(upper) + bracketBalance(lower) == 0)
                }) else { continue }
                let joins = cells.filter { upper, lower in
                    isCut(upper.last) || bracketBalance(upper) > 0 && bracketBalance(upper) + bracketBalance(lower) == 0
                }.count
                guard joins > 0 else { continue }
                if joins > best?.joins ?? 0 { best = (stacked(parts[0], parts[1]) + stacked(parts[2], parts[3]), joins) }
            }
        }
        return best?.items
    }

    /// The upper and lower line of one cell, a word cut at the end of the upper joined to its rest.
    private static func stacked(_ upper: [Item], _ lower: [Item]) -> [Item] {
        guard let last = upper.last, let first = lower.first, isCut(last), startsLowercase(first) else { return upper + lower }
        var joined = last
        joined.text = String(last.text.dropLast()) + first.text
        joined.rect = last.rect.union(first.rect)
        return upper.dropLast() + [joined] + lower.dropFirst()
    }

    /// A word cut at the end of a line: a letter, then a hyphen.
    private static func isCut(_ item: Item?) -> Bool {
        guard let text = item?.text, text.count >= 3, text.last == "-" else { return false }
        return text.dropLast().last?.isLetter == true
    }

    /// Opening brackets less closing ones.
    private static func bracketBalance(_ items: [Item]) -> Int {
        items.reduce(0) { total, item in
            total + item.text.filter { $0 == "(" }.count - item.text.filter { $0 == ")" }.count
        }
    }

    private static func startsLowercase(_ item: Item?) -> Bool {
        item?.text.first?.isLowercase == true
    }

    /// Words set upright (turned a quarter), as the chapter tabs at the edge of a page: the words of
    /// one such column are one line, in the order of the text. The other items are `rest`.
    static func uprightColumns(of items: [Item]) -> (columns: [[Item]], rest: [Item]) {
        // Four letters or more: a short word two lines high ("ist" cut by a selection) is not upright.
        func isUpright(_ item: Item) -> Bool {
            item.text.count >= 4 && item.rect.height > item.rect.width * 2
        }
        var found: [(range: ClosedRange<CGFloat>, count: Int)] = []
        for item in items where isUpright(item) {
            let range = (item.rect.minX - 2)...(item.rect.maxX + 2)
            if let index = found.firstIndex(where: { $0.range.overlaps(range) }) {
                found[index].range = min(found[index].range.lowerBound, range.lowerBound)...max(found[index].range.upperBound, range.upperBound)
                found[index].count += 1
            } else {
                found.append((range, 1))
            }
        }
        // A column has two upright words at least.
        let ranges = found.filter { $0.count >= 2 }.map(\.range)
        guard !ranges.isEmpty else { return ([], items) }
        var columns = [[Item]](repeating: [], count: ranges.count)
        var rest: [Item] = []
        for item in items {
            // A short upright word ("DIE") is not taller than wide: it goes with the column whose narrow strip holds it.
            let isNarrow = item.size <= 0 || item.rect.width <= item.size * 1.6
            if !item.text.isEmpty, isUpright(item) || isNarrow,
               let index = ranges.firstIndex(where: { $0.contains(item.rect.minX) && $0.contains(item.rect.maxX) }) {
                columns[index].append(item)
            } else {
                rest.append(item)
            }
        }
        return (columns.filter { !$0.isEmpty }, rest)
    }

    /// The box `item` stands in: the largest of `boxes` that holds its middle.
    static func box(of item: Item, in boxes: [CGRect]) -> Int? {
        let middle = CGPoint(x: item.rect.midX, y: item.rect.midY)
        return boxes.indices.filter { boxes[$0].insetBy(dx: -1, dy: -1).contains(middle) }
            .max { boxes[$0].width * boxes[$0].height < boxes[$1].width * boxes[$1].height }
    }

    private static func segments(of row: [Item], cutBefore cuts: Set<Int>) -> [[Item]] {
        var segments: [[Item]] = []
        for (position, item) in row.enumerated() {
            if position == 0 || cuts.contains(position) { segments.append([item]) } else { segments[segments.count - 1].append(item) }
        }
        return segments
    }

    /// A word or the rest of a cut word (no text: it only widens the line it stands in).
    struct Item: Equatable {
        var text: String
        var rect: CGRect
        var fontSize: CGFloat
        var isBold: Bool
        var isItalic: Bool

        var size: CGFloat { fontSize > 0 ? fontSize : rect.height / 1.15 }
    }

    static func items(of words: [PdfLayerWord]) -> [Item] {
        var items: [Item] = []
        for word in words where word.rect.width > 0 && word.rect.height > 0 {
            var rect = word.rect
            // A damaged layer gives some words the box of a much larger line ("EIN 3 SEITEN" in 20 pt
            // type 163 pt high, beside a title of 140 pt): the word is put at the top of that box.
            if word.fontSize > 0, rect.height > word.fontSize * implausibleHeightFactor {
                let height = word.fontSize * plausibleHeightFactor
                rect = CGRect(x: rect.minX, y: rect.maxY - height, width: rect.width, height: height)
            }
            items.append(Item(text: word.text, rect: rect, fontSize: word.fontSize, isBold: word.isBold, isItalic: word.isItalic))
            if let rest = word.continuation, rest.width > 0, rest.height > 0 {
                items.append(Item(text: "", rect: rest, fontSize: word.fontSize, isBold: word.isBold, isItalic: word.isItalic))
            }
        }
        return items
    }

    /// Items on one baseline, top row first. Items of two columns whose lines happen to stand at
    /// the same height share a row; `segments` cuts them apart.
    static func rows(of items: [Item]) -> [[Item]] {
        let sorted = items.sorted { $0.rect.midY > $1.rect.midY }
        var rows: [[Item]] = []
        for item in sorted {
            // A row can only hold the item when its words stand at about the item's height; look
            // at the last rows only (the items come top to bottom).
            let candidates = rows.indices.suffix(8).reversed()
            if let index = candidates.first(where: { isSameRow(item, rows[$0]) }) {
                rows[index].append(item)
            } else {
                rows.append([item])
            }
        }
        return rows.map { $0.sorted { $0.rect.minX < $1.rect.minX } }
    }

    /// The item stands on the row's line: its middle or its foot where the row's are (compared with
    /// the median of the row, so a row does not creep up or down item by item), in a type of at
    /// most twice or half the row's size (a letter of a title drawn huge is no word of the line next to it).
    private static func isSameRow(_ item: Item, _ row: [Item]) -> Bool {
        let middle = median(row.map(\.rect.midY))
        let foot = median(row.map(\.rect.minY))
        let height = min(item.rect.height, median(row.map(\.rect.height)))
        let size = median(row.map(\.size))
        guard item.size <= size * maximumSizeRatio, size <= item.size * maximumSizeRatio else { return false }
        return abs(item.rect.midY - middle) < height * 0.4 || abs(item.rect.minY - foot) < height * 0.25
    }

    /// Words of one row differ in size by at most this factor.
    static let maximumSizeRatio: CGFloat = 2
    /// A word box higher than this many times its type size is the box of another line.
    static let implausibleHeightFactor: CGFloat = 3
    /// The height such a word gets, in type sizes.
    static let plausibleHeightFactor: CGFloat = 1.2

    private static func median(_ values: [CGFloat]) -> CGFloat {
        let sorted = values.sorted()
        return sorted.isEmpty ? 0 : sorted[sorted.count / 2]
    }

    /// Where the row is cut at a gutter (the positions of the words that start a new part): a gap
    /// between two words that the rows around it leave white too. The wide spaces of a justified line
    /// are no gutter, the rows above and below have words there.
    ///
    /// A word in another box than the word before it starts a part of its own; in one box only two
    /// runs of text are cut apart (two columns of text in a wide box), the cells of a table or stat
    /// block stay in their row.
    static func cuts(of row: [Item], at index: Int, in rows: [[Item]], boxes: [CGRect] = []) -> [Int] {
        row.indices.dropFirst().filter { position in
            let previous = row[position - 1]
            let item = row[position]
            let size = max(min(previous.size, item.size), 1)
            let previousBox = box(of: previous, in: boxes)
            let itemBox = box(of: item, in: boxes)
            if previousBox != itemBox { return item.rect.minX > previous.rect.maxX }
            guard item.rect.minX - previous.rect.maxX >= size * 0.8 else { return false }
            let sides = textSides(in: row, before: position)
            if previousBox != nil, sides < 2 { return false }
            // The number of a list entry stays with its text ("1 Piraten? Nehmt euch vor").
            let startsSegment = position == 1 || previous.rect.minX - row[position - 2].rect.maxX > size * 2
            if sides == 1, startsSegment, isListNumber(previous.text) { return false }
            return isGutter(from: previous.rect.maxX, to: item.rect.minX, size: size, row: index, in: rows, textSides: sides)
        }
    }

    /// A number or range in front of a list entry: "1", "11–12", "3.", "4)".
    static func isListNumber(_ text: String) -> Bool {
        text.wholeMatch(of: #/\d{1,3}(?:[–-]\d{1,3})?[.):]?/#) != nil
    }

    /// How many sides of the gap before `position` (0 to 2) have a run of text, not a short cell.
    static func textSides(in row: [Item], before position: Int) -> Int {
        let size = max(min(row[position - 1].size, row[position].size), 1)
        return [run(in: row, from: position - 1, step: -1), run(in: row, from: position, step: 1)].filter { $0 >= size * textRunSizes }.count
    }

    /// A white channel runs from the gap through the rows next to `row`: at least `gutterRows` of
    /// them, one after the other, leave a strip of the gap white. The spaces of a justified line do
    /// not line up with those of the lines around it; the gutter between two columns does, and so
    /// does the gap between the cells of a table with more rows than a stat block. A row that has
    /// no word near the gap says nothing about it and is passed over. Without such rows
    /// only a gap wider than two type sizes is a gutter.
    ///
    /// With a run of text on both sides of the gap (`textSides`, 0 to 2) two rows are enough (a
    /// block of five lines between two pictures has a short channel); the cells of a table are no runs
    /// of text.
    static func isGutter(from left: CGFloat, to right: CGFloat, size: CGFloat, row: Int, in rows: [[Item]], textSides: Int) -> Bool {
        let middle = rows[row].map(\.rect.midY).reduce(0, +) / CGFloat(rows[row].count)
        let reach = size * 14
        let narrowest = size * 0.4
        var free = 0
        var informative = 0
        for step in [-1, 1] {
            var channel = (left, right)
            var neighbour = row + step
            var counted = 0
            while counted < gutterRows, rows.indices.contains(neighbour) {
                let others = rows[neighbour]
                let height = others.map(\.rect.midY).reduce(0, +) / CGFloat(others.count)
                if abs(height - middle) > reach { break }
                neighbour += step
                let reachesLeft = others.contains { $0.rect.maxX > channel.0 - size * 3 && $0.rect.minX < channel.1 }
                let reachesRight = others.contains { $0.rect.minX < channel.1 + size * 3 && $0.rect.maxX > channel.0 }
                guard reachesLeft || reachesRight else { continue }
                informative += 1
                counted += 1
                guard let narrowed = widestFreeStrip(of: channel, between: others.map(\.rect)), narrowed.1 - narrowed.0 >= narrowest else { break }
                channel = narrowed
                free += 1
            }
        }
        if informative == 0 { return right - left > size * 2 }
        guard free >= 2 else { return false }
        return textSides == 2 || free >= gutterRows || (textSides == 1 && right - left > size * 4)
    }

    /// A run of text is at least this many type sizes wide: wider than the cells of a stat block
    /// ("Hellebarde (WB+2), Lang-" is nine), narrower than most lines of a column (twenty).
    static let textRunSizes: CGFloat = 12

    /// The width of the words that follow each other from `start` in direction `step` (-1 left,
    /// 1 right) with no gap wider than a word space of a justified line.
    static func run(in row: [Item], from start: Int, step: Int) -> CGFloat {
        var index = start
        var minX = row[start].rect.minX
        var maxX = row[start].rect.maxX
        while row.indices.contains(index + step) {
            let next = row[index + step]
            let gap = step > 0 ? next.rect.minX - row[index].rect.maxX : row[index].rect.minX - next.rect.maxX
            if gap > max(next.size, row[index].size) * 1.2 { break }
            minX = min(minX, next.rect.minX)
            maxX = max(maxX, next.rect.maxX)
            index += step
        }
        return maxX - minX
    }

    /// Rows next to a gap that must leave it white for it to be a gutter when no run of text stands
    /// on both sides of it (the short last lines of two paragraphs): more than a stat block without
    /// a frame has, whose cells are read row by row. A drawn table is a box and never cut.
    static let gutterRows = 4

    /// The widest part of `strip` that no rectangle covers.
    private static func widestFreeStrip(of strip: (CGFloat, CGFloat), between rects: [CGRect]) -> (CGFloat, CGFloat)? {
        var free = [strip]
        for rect in rects where rect.maxX > strip.0 && rect.minX < strip.1 {
            free = free.flatMap { part -> [(CGFloat, CGFloat)] in
                guard rect.maxX > part.0, rect.minX < part.1 else { return [part] }
                return [(part.0, rect.minX), (rect.maxX, part.1)].filter { $0.1 > $0.0 }
            }
        }
        return free.max { $0.1 - $0.0 < $1.1 - $1.0 }
    }

    /// "EINLEITUNG Findet ein Akolyth…": a title set in a type much larger than the text it runs
    /// into is a line of its own. At least three characters of title.
    static func splitRunInHeading(_ segment: [Item]) -> [[Item]] {
        let texts = segment.filter { !$0.text.isEmpty }
        guard let last = texts.last, let first = texts.first, last.fontSize > 0, first.fontSize >= last.fontSize * 1.25 else { return [segment] }
        let head = segment.prefix { $0.text.isEmpty || $0.fontSize >= last.fontSize * 1.25 }
        let letters = head.map(\.text.count).reduce(0, +)
        guard letters >= 3, head.count < segment.count else { return [segment] }
        return [Array(head), Array(segment.dropFirst(head.count))]
    }

    /// The line of the items: their text with a space between words, the size that sets most of its
    /// characters, bold or italic when nearly all of it is.
    static func line(of items: [Item]) -> AdventureLayoutLine? {
        let words = items.filter { !$0.text.isEmpty }
        guard !words.isEmpty, let first = items.first else { return nil }
        let bounds = items.dropFirst().reduce(first.rect) { $0.union($1.rect) }
        var sizes: [CGFloat: Int] = [:]
        var bold = 0
        var italic = 0
        var total = 0
        for word in words {
            let count = word.text.count
            sizes[word.fontSize, default: 0] += count
            total += count
            if word.isBold { bold += count }
            if word.isItalic { italic += count }
        }
        let size = sizes.max { $0.value < $1.value || ($0.value == $1.value && $0.key < $1.key) }?.key ?? 0
        let share = { (count: Int) in Double(count) / Double(max(total, 1)) }
        var text = ""
        for (index, word) in words.enumerated() {
            if index > 0, !isOneWord(words[index - 1], word) { text += " " }
            text += word.text
        }
        return AdventureLayoutLine(text: text, bounds: bounds, fontSize: size, isBold: share(bold) >= 0.8, isItalic: share(italic) >= 0.8)
    }

    /// Two words of display type with no space between are one word set in parts: an initial and a
    /// final letter larger than the rest ("D" "RACHE" "N").
    private static func isOneWord(_ first: Item, _ second: Item) -> Bool {
        let size = max(first.size, second.size)
        guard min(first.size, second.size) >= PdfLayerWordSplit.displaySize,
              first.text.last?.isLetter == true, second.text.first?.isLetter == true else { return false }
        let gap = second.rect.minX - first.rect.maxX
        let sideBySide = second.rect.minY < first.rect.maxY && first.rect.minY < second.rect.maxY
        return sideBySide && abs(gap) < size * touchingGapShare
    }

    /// Display words whose gap is less than this share of their size touch.
    static let touchingGapShare: CGFloat = 0.05
}

/// Where one token of the page text (no white space in it) is two words: some PDFs set a name and the
/// small line beside it without a space between ("Balthus Eichblatt" at 20 pt, "Nekromant" at 8 pt
/// make "EichblattNekromant").
enum PdfLayerWordSplit {
    /// A run of one font inside a token: where it starts (UTF-16 offset) and its size.
    struct Run: Equatable {
        var offset: Int
        var size: CGFloat
    }

    /// A word starts where the size changes by this factor…
    static let sizeRatio: CGFloat = 1.3

    /// The UTF-16 offsets inside `token` where a new word starts: a change of size by `sizeRatio`
    /// before a capital or a digit, with two characters or more on each side. A drop cap ("D" large,
    /// "ie" small) is no split: a lowercase letter follows; nor is a huge last letter of a title.
    static func splitOffsets(of token: [UInt16], runs: [Run]) -> [Int] {
        var offsets: [Int] = []
        for (previous, run) in zip(runs, runs.dropFirst()) {
            let start = offsets.last ?? 0
            guard run.offset - start >= 2, token.count - run.offset >= 2, previous.size > 0, run.size > 0,
                  max(previous.size, run.size) / min(previous.size, run.size) >= sizeRatio,
                  let scalar = Unicode.Scalar(token[run.offset]) else { continue }
            let properties = scalar.properties
            if properties.isUppercase || properties.numericType != nil { offsets.append(run.offset) }
        }
        return offsets
    }

    /// Display type from this size on: a title, where initials stand apart.
    static let displaySize: CGFloat = 20

    /// `words` with a large last letter of a title that the text stores as a word of its own put back
    /// on its word ("Drachenfest" and a huge "e" right after it).
    static func joiningFinalLetters(_ words: [PdfLayerWord]) -> [PdfLayerWord] {
        var result: [PdfLayerWord] = []
        for word in words {
            if let previous = result.last, word.text.count == 1, word.text.first?.isLowercase == true,
               previous.fontSize >= displaySize, word.fontSize >= previous.fontSize * sizeRatio,
               previous.text.last?.isLowercase == true,
               word.rect.minX >= previous.rect.maxX - 1, word.rect.minX - previous.rect.maxX < previous.fontSize * 0.3 {
                result[result.count - 1].text += word.text
                result[result.count - 1].rect = previous.rect.union(word.rect)
            } else {
                result.append(word)
            }
        }
        return result
    }

    /// The token may end in an initial that the text stores last (the reader checks where it is
    /// drawn): one letter `sizeRatio` times larger than the rest, or, in display type, a capital
    /// after a lowercase letter ("rachenfestD").
    static func mayEndInInitial(_ token: [UInt16], runs: [Run]) -> Bool {
        guard token.count >= 3, let lastScalar = Unicode.Scalar(token[token.count - 1]), lastScalar.properties.isAlphabetic else { return false }
        if runs.count >= 2, let last = runs.last, last.offset == token.count - 1,
           let before = runs.dropLast().last, before.size > 0, last.size >= before.size * sizeRatio {
            return true
        }
        guard (runs.map(\.size).max() ?? 0) >= displaySize, let previous = Unicode.Scalar(token[token.count - 2]) else { return false }
        return lastScalar.properties.isUppercase && previous.properties.isLowercase
    }
}

#if !os(tvOS)

import PDFKit

/// Reads the text layer of a PDF page word by word.
///
/// `PDFPage.characterBounds(at:)` drifts out of step with `PDFPage.string` on some PDFs (the box of
/// a character belongs to one six characters further on), so the places come from a selection of
/// each word, which PDFKit keeps in step.
enum PdfLayerReader {
    /// The words, pictures and boxes of `page`. `PDFPage` is not `Sendable`: call it where the document lives.
    static func page(_ page: PDFPage, number: Int) -> PdfLayerPage {
        let bounds = PdfPageImage.bounds(of: page)
        let read = words(of: page)
        let shapes = CharacterSheetDrawingReader.shapes(of: page).map(\.rect)
        return PdfLayerPage(
            number: number, size: bounds.size, words: read.words, pictures: mergedPictures(read.pictures),
            boxes: PdfLayerBoxes.boxes(of: shapes, pageSize: bounds.size), rawText: page.string ?? ""
        )
    }

    /// The words of `page` in the order of its text, and the places of the object replacement
    /// characters (pictures). Every reader of a PDF's text takes its words from here: the Adventure,
    /// Map, Character and Table imports.
    static func words(of page: PDFPage) -> (words: [PdfLayerWord], pictures: [CGRect]) {
        let string = page.string ?? ""
        let attributed = page.attributedString
        let fonts = attributed?.length == (string as NSString).length ? attributed : nil
        let nsString = string as NSString
        var words: [PdfLayerWord] = []
        var pictures: [CGRect] = []
        let transform = PdfPageImage.readerTransform(of: page)
        // Where a selection stands, upright: PDFKit gives page space, which ignores the rotation of the page.
        func place(_ selection: PDFSelection) -> CGRect { selection.bounds(for: page).applying(transform) }
        func add(_ range: NSRange, initialLast: Bool = false) {
            let raw = nsString.substring(with: range)
            guard let selection = page.selection(for: range) else { return }
            var text = raw.replacingOccurrences(of: "\u{FFFC}", with: "")
            // A large initial that the text stores after the rest of its word ("rachenfestD"): it is
            // drawn first.
            if initialLast, text.count >= 3, range.length >= 2,
               let initial = page.selection(for: NSRange(location: NSMaxRange(range) - 1, length: 1)).map(place),
               let rest = page.selection(for: NSRange(location: range.location, length: range.length - 1)).map(place),
               isPlace(initial), isPlace(rest), initial.minX < rest.minX - 1 {
                text = String(text.last!) + text.dropLast()
            }
            if text.count < raw.count {
                let parts = text.isEmpty ? [selection] : objectReplacementParts(of: raw, at: range.location, on: page)
                pictures += parts.map(place).filter(isPlace)
                if text.isEmpty { return }
            }
            let whole = place(selection)
            guard isPlace(whole) else { return }
            // A word on two lines (its hyphen hidden): where it starts, and the rest.
            let parts = selection.selectionsByLine().map(place).filter(isPlace)
            let rect = parts.count > 1 ? parts[0] : whole
            let continuation = parts.count > 1 ? parts.dropFirst(2).reduce(parts[1]) { $0.union($1) } : nil
            let firstLetter = raw.utf16.firstIndex { $0 != 0xFFFC }.map { raw.utf16.distance(from: raw.utf16.startIndex, to: $0) } ?? 0
            let font = fonts.map { fontInfo(in: $0, at: range.location + firstLetter) } ?? PdfLayerFont()
            words.append(PdfLayerWord(
                text: text, rect: rect, continuation: continuation, fontSize: font.size, isBold: font.isBold, isItalic: font.isItalic, fontName: font.name
            ))
        }
        for match in string.matches(of: #/\S+/#) {
            // A page of a large book has thousands of words, each a PDFKit selection: a cancelled import stops here. The words
            // so far are returned, and the caller (a loop that checks for cancellation per page) drops them.
            guard !Task.isCancelled else { break }
            let range = NSRange(match.range, in: string)
            var runs: [PdfLayerWordSplit.Run] = []
            fonts?.enumerateAttribute(.font, in: range) { value, runRange, _ in
                let size = ((value as? NSObject)?.value(forKey: "pointSize") as? Double) ?? 0
                runs.append(PdfLayerWordSplit.Run(offset: runRange.location - range.location, size: CGFloat(size)))
            }
            let token = Array(nsString.substring(with: range).utf16)
            let starts = [0] + PdfLayerWordSplit.splitOffsets(of: token, runs: runs) + [range.length]
            let initialLast = PdfLayerWordSplit.mayEndInInitial(token, runs: runs)
            for (start, end) in zip(starts, starts.dropFirst()) where end > start {
                add(NSRange(location: range.location + start, length: end - start), initialLast: initialLast && end == range.length)
            }
        }
        return (PdfLayerWordSplit.joiningFinalLetters(words), pictures)
    }

    /// Pieces of one picture that PDFKit reports one by one (a title drawn as four pieces, a
    /// picture in two rows) become one rectangle: pieces on the same row that touch or overlap.
    static func mergedPictures(_ pieces: [CGRect]) -> [CGRect] {
        var merged: [CGRect] = []
        for piece in pieces.sorted(by: { $0.minX < $1.minX }) {
            if let index = merged.firstIndex(where: { isSameRow($0, piece) && piece.minX - $0.maxX <= 6 }) {
                merged[index] = merged[index].union(piece)
            } else {
                merged.append(piece)
            }
        }
        return merged
    }

    private static func isSameRow(_ first: CGRect, _ second: CGRect) -> Bool {
        let overlap = min(first.maxY, second.maxY) - max(first.minY, second.minY)
        return overlap >= 0.6 * min(first.height, second.height)
    }

    private static func isPlace(_ rect: CGRect) -> Bool {
        rect.width > 0 && rect.height > 0 && !rect.isInfinite && !rect.isNull
    }

    /// The selections of the object replacement characters of a word that also has text.
    private static func objectReplacementParts(of raw: String, at location: Int, on page: PDFPage) -> [PDFSelection] {
        var parts: [PDFSelection] = []
        for (offset, unit) in raw.utf16.enumerated() where unit == 0xFFFC {
            if let selection = page.selection(for: NSRange(location: location + offset, length: 1)) { parts.append(selection) }
        }
        return parts
    }

    /// Size and face of the character at `index`, read through key value coding so no UIKit or
    /// AppKit type is needed.
    static func fontInfo(in attributed: NSAttributedString, at index: Int) -> PdfLayerFont {
        guard index < attributed.length, let font = attributed.attribute(.font, at: index, effectiveRange: nil) as? NSObject,
              let name = font.value(forKey: "fontName") as? String else { return PdfLayerFont() }
        // Font names are identifiers, not user text: a plain case-insensitive test, the same in every locale.
        let isBold = ["bold", "black", "heavy"].contains { name.range(of: $0, options: .caseInsensitive) != nil }
        let isItalic = ["italic", "oblique"].contains { name.range(of: $0, options: .caseInsensitive) != nil }
        // A crafted file can give any size; the readers count with it.
        let pointSize = (font.value(forKey: "pointSize") as? Double) ?? 0
        let size = pointSize.isFinite ? min(max(pointSize, 0), 10_000) : 0
        return PdfLayerFont(name: name, size: CGFloat(size), isBold: isBold, isItalic: isItalic)
    }
}

/// The font of a word as PDFKit names it.
struct PdfLayerFont {
    var name = ""
    var size: CGFloat = 0
    var isBold = false
    var isItalic = false
}

#endif
