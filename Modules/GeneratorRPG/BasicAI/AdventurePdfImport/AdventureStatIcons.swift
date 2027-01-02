// @copyright André Trettin

import CoreGraphics
import Foundation

/// The values of a Dungeonslayers stat block that stand on icons instead of behind a label: hit points, defense, initiative,
/// movement, melee and ranged attack (in Gammaslayers the same six with other icons). The text layer has them as bare numbers
/// ("168 20 10 7 19"), so nothing but their place says what they are.
///
/// The six icons stand in the grid of the attributes above them: the values of KÖR, AGI and GEI are over the second, fourth and
/// sixth icon. So the KÖR row gives the six places, and a number at one of them is named by it, also when an icon before it has
/// no value (it is drawn pale). Values a PDF only draws (outlines, pictures) are not found.
enum AdventureStatIcons {
    /// What the icons stand for, from left to right.
    static let names = ["Lebenskraft", "Abwehr", "Initiative", "Laufen", "Schlagen", "Schießen"]
    /// The same in the English book, by its abbreviations.
    static let englishNames = ["HP", "DEF", "INI", "MR", "MAT", "RAT"]

    /// The labels that make the grid of a language: the attribute row and the first trait of the last row.
    private static let layouts = [
        (attributes: ["kor:", "agi:", "gei:"], trait: "ha:", names: names),
        (attributes: ["bod:", "mob:", "mnd:"], trait: "co:", names: englishNames),
    ]

    /// The words of a page with the values of each stat block's icons replaced by one word that names them
    /// ("Lebenskraft: 168 Abwehr: 20 …"). It stands where the numbers stood, so the page is laid out as before.
    static func named(_ words: [PdfLayerWord]) -> [PdfLayerWord] {
        var taken = Set<Int>()
        var named: [PdfLayerWord] = []
        for grid in grids(in: words) {
            guard let row = valueRow(below: grid, in: words, without: taken) else { continue }
            taken.formUnion(row.map(\.index))
            let text = row.sorted { $0.slot < $1.slot }.filter { isValue(words[$0.index].text) }
                .map { "\(grid.names[$0.slot]): \(words[$0.index].text)" }.joined(separator: " ")
            let place = row.map { words[$0.index].rect }.reduce(CGRect.null) { $0.union($1) }
            // The type of the attributes, not the large one of the numbers: a line with words in large type is a heading.
            named.append(PdfLayerWord(text: text, rect: place, fontSize: grid.fontSize, isBold: false, isItalic: false))
        }
        return words.indices.filter { !taken.contains($0) }.map { words[$0] } + named
    }

    /// The places of the icons of one stat block.
    private struct Grid {
        /// The middle of the first icon.
        var first: CGFloat
        /// The distance from one icon to the next.
        var pitch: CGFloat
        /// The foot of the last attribute row (HÄ); the values stand below it.
        var top: CGFloat
        var fontSize: CGFloat
        /// What the icons are called in the language of the block.
        var names: [String]

        func center(of slot: Int) -> CGFloat { first + pitch * CGFloat(slot) }
    }

    /// The grids of the stat blocks of a page: a "KÖR: 5 AGI: 5 GEI: 5" row with a "HÄ:" row below it.
    private static func grids(in words: [PdfLayerWord]) -> [Grid] {
        // Each block is searched in all words of the page; a page has a handful of them.
        words.filter { word in layouts.contains { $0.attributes[0] == folded(word.text) } }.prefix(maximumBlocks).compactMap { start in
            guard !Task.isCancelled, let layout = layouts.first(where: { $0.attributes[0] == folded(start.text) }) else { return nil }
            let row = words.filter { abs($0.rect.midY - start.rect.midY) < start.rect.height / 2 && $0.rect.minX > start.rect.minX }
                .sorted { $0.rect.minX < $1.rect.minX }
                .prefix(5)
            guard row.count == 5 else { return nil }
            let cells = Array(row)
            guard folded(cells[1].text) == layout.attributes[1], folded(cells[3].text) == layout.attributes[2],
                  // A swarm has dashes there; they stand where the numbers would.
                  [cells[0], cells[2], cells[4]].allSatisfy({ isValue($0.text) || isDash($0.text) }) else { return nil }
            let (body, agility, mind) = (cells[0].rect.midX, cells[2].rect.midX, cells[4].rect.midX)
            let pitch = (mind - body) / 4
            // The three attributes are evenly spaced; anything else is no grid.
            guard pitch > 0, abs((agility - body) - (mind - agility)) < pitch / 2 else { return nil }
            let last = words.filter {
                folded($0.text) == layout.trait && abs($0.rect.minX - start.rect.minX) < pitch
                    && $0.rect.midY < start.rect.midY && start.rect.midY - $0.rect.midY < pitch * 3
            }.max { $0.rect.midY < $1.rect.midY }
            guard let last else { return nil }
            return Grid(first: body - pitch, pitch: pitch, top: last.rect.minY, fontSize: last.fontSize, names: layout.names)
        }
    }

    private static let maximumBlocks = 100
    /// The icon values are at most this many icon distances below the HÄ row.
    private static let depth: CGFloat = 2.5
    /// A value belongs to an icon when its middle is at most this share of the icon distance from the icon's.
    private static let reach: CGFloat = 0.35
    /// A stat block always has hit points, defense and initiative; fewer numbers in a row are something else.
    private static let minimumValues = 3

    /// The first row below `grid` that has nothing but values, each at an icon of its own; with the slot of each word.
    private static func valueRow(below grid: Grid, in words: [PdfLayerWord], without taken: Set<Int>) -> [(index: Int, slot: Int)]? {
        let left = grid.center(of: 0) - grid.pitch / 2
        let right = grid.center(of: names.count - 1) + grid.pitch / 2
        let below = words.indices.filter { index in
            let rect = words[index].rect
            return !taken.contains(index) && rect.midY < grid.top && rect.midY > grid.top - grid.pitch * depth
                && rect.midX > left && rect.midX < right
        }.sorted { words[$0].rect.midY > words[$1].rect.midY }
        var rows: [[Int]] = []
        for index in below {
            if let previous = rows.last?.first, abs(words[previous].rect.midY - words[index].rect.midY) < words[index].rect.height / 2 {
                rows[rows.count - 1].append(index)
            } else {
                rows.append([index])
            }
        }
        for row in rows {
            let placed = row.compactMap { index -> (index: Int, slot: Int)? in
                let word = words[index]
                let slot = Int(((word.rect.midX - grid.first) / grid.pitch).rounded())
                guard names.indices.contains(slot), abs(word.rect.midX - grid.center(of: slot)) < grid.pitch * reach,
                      isValue(word.text) || isDash(word.text) else { return nil }
                return (index, slot)
            }
            guard placed.count == row.count, Set(placed.map(\.slot)).count == placed.count,
                  placed.filter({ isValue(words[$0.index].text) }).count >= minimumValues else { continue }
            return placed
        }
        return nil
    }

    /// "12", "3,5", "13+5", or "SCW" (the value of a character of the player).
    private static func isValue(_ text: String) -> Bool {
        text.wholeMatch(of: #/\d+(?:[.,]\d+)?(?:[+\-–]\d+)?|SCW/#) != nil
    }

    /// An icon without a value may say so with a dash.
    private static func isDash(_ text: String) -> Bool {
        ["-", "–", "—"].contains(text)
    }

    private static func folded(_ text: String) -> String {
        AdventureStatBlockRules.fold(text)
    }
}
