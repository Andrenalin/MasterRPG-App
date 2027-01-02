// @copyright André Trettin

import CoreGraphics
import Foundation

/// Puts the lines and pictures of a page in reading order: what a reader sees as one column, one
/// after the other, and not the order in which the PDF happens to draw them.
///
/// The page is cut along its widest empty strip (the XY cut): a strip between two rows of the page
/// separates the top from the bottom, a strip between two columns separates left from right. Each
/// part is cut again until a part has no strip left, which is one column of text (or a picture).
/// A page with a title band, a picture and three columns of text comes out as the title, then the
/// columns from left to right, the picture where it sits between them.
enum AdventureReadingOrder {
    struct Item: Equatable {
        /// Identifies the item to the caller.
        var id: Int
        var rect: CGRect
        /// A picture, not a line of text.
        var isPicture = false
    }

    /// The parts the page falls into, in reading order. Each part lists its items from top to bottom.
    /// - Parameter lineHeight: the height of one line of text, which sets how wide a strip must
    ///   be to count: a gap between rows has to be at least `rowGapFactor` lines high, a gap
    ///   between columns `columnGapFactor`.
    static func parts(of items: [Item], lineHeight: CGFloat) -> [[Item]] {
        guard !items.isEmpty else { return [] }
        let rowGap = lineHeight * rowGapFactor
        let columnGap = lineHeight * columnGapFactor
        return cut(items, rowGap: rowGap, columnGap: columnGap, depth: 0)
    }

    /// As `parts(of:lineHeight:)`, with the lines of one box read together: title bars of boxes that stand side by side
    /// would otherwise all be read before what the boxes hold.
    static func parts(of items: [Item], boxes: [CGRect], lineHeight: CGFloat) -> [[Item]] {
        var contents: [Int: [Item]] = [:]
        var outer: [Item] = []
        for item in items {
            let middle = CGPoint(x: item.rect.midX, y: item.rect.midY)
            let box = boxes.indices.filter { !item.isPicture && boxes[$0].contains(middle) }
                .max { boxes[$0].width * boxes[$0].height < boxes[$1].width * boxes[$1].height }
            if let box { contents[box, default: []].append(item) } else { outer.append(item) }
        }
        let firstBoxId = (items.map(\.id).max() ?? 0) + 1
        outer += contents.keys.sorted().map { Item(id: firstBoxId + $0, rect: boxes[$0]) }
        var result: [[Item]] = []
        for part in parts(of: outer, lineHeight: lineHeight) {
            var loose: [Item] = []
            for item in part {
                guard item.id >= firstBoxId, let held = contents[item.id - firstBoxId] else {
                    loose.append(item)
                    continue
                }
                if !loose.isEmpty { result.append(loose) }
                loose = []
                result += parts(of: held, lineHeight: lineHeight)
            }
            if !loose.isEmpty { result.append(loose) }
        }
        return result
    }

    /// A strip between two rows must be this many lines high. Larger than a paragraph gap, so a
    /// gap in one column does not cut through the neighbouring column.
    static let rowGapFactor: CGFloat = 1.6
    /// Next to a band as wide as the region, a strip of this share of `rowGapFactor` is enough.
    static let bandGapShare: CGFloat = 0.1
    /// The narrowest strip (share of `rowGapFactor`, about half a line) that may separate a header
    /// from columns when nothing else cuts: narrower than the space between two lines of a paragraph.
    static let narrowGapShare: CGFloat = 0.3
    /// A strip between two columns must be this many lines wide.
    static let columnGapFactor: CGFloat = 0.6

    private static func cut(_ items: [Item], rowGap: CGFloat, columnGap: CGFloat, depth: Int) -> [[Item]] {
        guard items.count > 1, depth < 40 else { return [sortedTopDown(items)] }
        let rows = widestRowGap(of: items)
        let columns = widestColumnGap(of: items)
        let rowScore = rows.map { $0.gap / rowGap } ?? 0
        let columnScore = columns.map { $0.gap / columnGap } ?? 0
        if let rows, rowScore >= 1, rowScore >= columnScore {
            return cut(rows.first, rowGap: rowGap, columnGap: columnGap, depth: depth + 1)
                + cut(rows.second, rowGap: rowGap, columnGap: columnGap, depth: depth + 1)
        }
        if columnScore >= 1, let columns {
            return cut(columns.first, rowGap: rowGap, columnGap: columnGap, depth: depth + 1)
                + cut(columns.second, rowGap: rowGap, columnGap: columnGap, depth: depth + 1)
        }
        // A header that crosses the gutter (an icon, a title drawn as paths) keeps the columns
        // below it together. A narrow strip below it may still cut when columns then fall apart.
        if let split = narrowRowSplit(of: items, rowGap: rowGap, columnGap: columnGap) {
            return cut(split.first, rowGap: rowGap, columnGap: columnGap, depth: depth + 1)
                + cut(split.second, rowGap: rowGap, columnGap: columnGap, depth: depth + 1)
        }
        // A picture across the gutter of two columns, beside a third column that runs past it,
        // leaves no strip: the text is cut without the pictures, each picture goes with the part it
        // overlaps most.
        let pictures = items.filter(\.isPicture)
        let texts = items.filter { !$0.isPicture }
        if !pictures.isEmpty, texts.count > 1 {
            var parts = cut(texts, rowGap: rowGap, columnGap: columnGap, depth: depth + 1)
            if parts.count > 1 {
                for picture in pictures {
                    let index = parts.indices.max { overlap(of: picture, with: parts[$0]) < overlap(of: picture, with: parts[$1]) } ?? 0
                    parts[index] = sortedTopDown(parts[index] + [picture])
                }
                return parts
            }
        }
        return [sortedTopDown(items)]
    }

    /// How much of `picture` the bounds of `part` cover; a picture beside all parts counts its nearness.
    private static func overlap(of picture: Item, with part: [Item]) -> CGFloat {
        guard let first = part.first else { return -.infinity }
        let bounds = part.dropFirst().reduce(first.rect) { $0.union($1.rect) }
        let shared = bounds.intersection(picture.rect)
        if !shared.isNull, shared.width > 0, shared.height > 0 { return shared.width * shared.height }
        let dx = max(bounds.minX - picture.rect.maxX, picture.rect.minX - bounds.maxX, 0)
        let dy = max(bounds.minY - picture.rect.maxY, picture.rect.minY - bounds.maxY, 0)
        return -(dx + dy)
    }

    /// The widest strip between two rows that is too narrow to count on its own, but splits the
    /// items so that one side has columns. A strip as narrow as a title band's margin only counts
    /// next to a band: an item as wide as the region, or pictures that together are. (Text lines
    /// of a justified column are as wide as their region too, so for them the strip has to be
    /// half a line.)
    private static func narrowRowSplit(of items: [Item], rowGap: CGFloat, columnGap: CGFloat) -> Split? {
        let sorted = items.sorted { $0.rect.maxY > $1.rect.maxY }
        let regionWidth = (items.map(\.rect.maxX).max() ?? 0) - (items.map(\.rect.minX).min() ?? 0)
        var lowest = sorted[0].rect.minY
        var candidates: [(gap: CGFloat, index: Int)] = []
        for index in 1..<sorted.count {
            // Each step looks at the whole page: stop when the import is cancelled.
            if Task.isCancelled { return nil }
            let gap = lowest - sorted[index].rect.maxY
            if gap >= rowGap * narrowGapShare {
                candidates.append((gap, index))
            } else if gap >= rowGap * bandGapShare {
                let above = sorted[..<index].filter { $0.rect.minY - lowest < rowGap }
                let below = sorted[index...].filter { sorted[index].rect.maxY - $0.rect.maxY < rowGap }
                let lineHeight = rowGap / rowGapFactor
                if isBand(above, regionWidth: regionWidth, lineHeight: lineHeight) || isBand(below, regionWidth: regionWidth, lineHeight: lineHeight) {
                    candidates.append((gap, index))
                }
            }
            lowest = min(lowest, sorted[index].rect.minY)
        }
        for candidate in candidates.sorted(by: { $0.gap > $1.gap }) {
            if Task.isCancelled { return nil }
            let first = Array(sorted[..<candidate.index])
            let second = Array(sorted[candidate.index...])
            let hasColumns = [first, second].contains { side in
                side.count > 1 && (widestColumnGap(of: side).map { $0.gap >= columnGap } ?? false)
            }
            if hasColumns { return Split(gap: candidate.gap, first: first, second: second) }
        }
        return nil
    }

    private struct Split {
        var gap: CGFloat
        var first: [Item]
        var second: [Item]
    }

    /// The widest horizontal strip no item crosses: top items, bottom items.
    private static func widestRowGap(of items: [Item]) -> Split? {
        let sorted = items.sorted { $0.rect.maxY > $1.rect.maxY }
        var lowest = sorted[0].rect.minY
        var best: (gap: CGFloat, index: Int)?
        for index in 1..<sorted.count {
            let gap = lowest - sorted[index].rect.maxY
            if gap > 0, gap > (best?.gap ?? 0) {
                best = (gap, index)
            }
            lowest = min(lowest, sorted[index].rect.minY)
        }
        guard let best else { return nil }
        return Split(gap: best.gap, first: Array(sorted[..<best.index]), second: Array(sorted[best.index...]))
    }

    /// The items edge to edge: one item as wide as the region, or pictures that together are. Text
    /// columns that happen to start on the same line are no band.
    private static func isBand(_ edge: [Item], regionWidth: CGFloat, lineHeight: CGFloat) -> Bool {
        guard regionWidth > 0 else { return false }
        if edge.contains(where: { $0.rect.width >= regionWidth * 0.7 }) { return true }
        // Pictures, and lines of display type (a title set in letters many lines high: it is
        // text in the PDF, but no column of running text) that together reach across the region.
        let display = edge.filter { $0.isPicture || $0.rect.height >= lineHeight * Self.displayHeightFactor }
        guard let left = display.map(\.rect.minX).min(), let right = display.map(\.rect.maxX).max() else { return false }
        return right - left >= regionWidth * 0.7
    }

    /// A line this many lines high is display type, not running text.
    static let displayHeightFactor: CGFloat = 2

    /// The widest vertical strip no item crosses: left items, right items.
    private static func widestColumnGap(of items: [Item]) -> Split? {
        let sorted = items.sorted { $0.rect.minX < $1.rect.minX }
        var rightmost = sorted[0].rect.maxX
        var best: (gap: CGFloat, index: Int)?
        for index in 1..<sorted.count {
            let gap = sorted[index].rect.minX - rightmost
            if gap > 0, gap > (best?.gap ?? 0) {
                best = (gap, index)
            }
            rightmost = max(rightmost, sorted[index].rect.maxX)
        }
        guard let best else { return nil }
        return Split(gap: best.gap, first: Array(sorted[..<best.index]), second: Array(sorted[best.index...]))
    }

    /// Top to bottom. A line with a large initial reaches above the smaller line beside it; when
    /// one line spans the other's whole height, the one whose foot is higher comes first.
    private static func sortedTopDown(_ items: [Item]) -> [Item] {
        items.sorted { first, second in
            if !first.isPicture, !second.isPicture, spans(first.rect, second.rect) || spans(second.rect, first.rect),
               abs(first.rect.minY - second.rect.minY) > 1 {
                return first.rect.minY > second.rect.minY
            }
            if abs(first.rect.maxY - second.rect.maxY) > 1 { return first.rect.maxY > second.rect.maxY }
            return first.rect.minX < second.rect.minX
        }
    }

    /// `tall` spans the whole height of `short` and is much higher.
    private static func spans(_ tall: CGRect, _ short: CGRect) -> Bool {
        !tall.isEmpty && tall.minY <= short.minY && tall.maxY >= short.maxY && tall.height > short.height * spanningHeightFactor
    }

    /// An item spans another when it is this many times as high.
    static let spanningHeightFactor: CGFloat = 1.5
}
