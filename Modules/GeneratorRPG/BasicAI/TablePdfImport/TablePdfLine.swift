// @copyright André Trettin

import CoreGraphics
import Foundation

/// The words of one line of a page, left to right.
struct TablePdfLine: Sendable, Equatable {
    var words: [TablePdfWord]

    var text: String { words.map(\.text).joined(separator: " ") }
    var rect: CGRect { words.dropFirst().reduce(words[0].rect) { $0.union($1.rect) } }
    var midY: CGFloat { rect.midY }
    /// The size of the biggest word.
    var size: CGFloat { words.map(\.size).max() ?? 0 }
    /// Every word is set bold.
    var isBold: Bool { words.allSatisfy(\.isBold) }

    /// The lines of `words`, top to bottom. Words belong to one line when they stand at about the same height.
    static func lines(of words: [TablePdfWord]) -> [TablePdfLine] {
        let ordered = words.sorted { $0.midY > $1.midY }
        var groups: [[TablePdfWord]] = []
        var groupMidY: CGFloat = 0
        for word in ordered {
            if let last = groups.last, abs(word.midY - groupMidY) <= min(word.rect.height, last[0].rect.height) * 0.5 {
                groups[groups.count - 1].append(word)
                groupMidY = groups[groups.count - 1].reduce(0) { $0 + $1.midY } / CGFloat(groups[groups.count - 1].count)
            } else {
                groups.append([word])
                groupMidY = word.midY
            }
        }
        return groups.map { TablePdfLine(words: $0.sorted { $0.rect.minX < $1.rect.minX }) }
    }

    /// The lines of `words` cut where a gap is far wider than a word space: the two columns of a page that stand on
    /// the same baseline are two fragments, not one line.
    static func fragments(of words: [TablePdfWord]) -> [TablePdfLine] {
        var result: [TablePdfLine] = []
        for line in lines(of: words) {
            var current: [TablePdfWord] = []
            for word in line.words {
                if let last = current.last, isBreak(between: last, and: word) {
                    result.append(TablePdfLine(words: current))
                    current = []
                }
                current.append(word)
            }
            if !current.isEmpty { result.append(TablePdfLine(words: current)) }
        }
        return result
    }

    /// Two words of a line are in different fragments when a wide gap or a change of type size lies between them.
    private static func isBreak(between left: TablePdfWord, and right: TablePdfWord) -> Bool {
        let small = min(left.size, right.size), large = max(left.size, right.size)
        if small > 0, large > small * maximumSizeRatio { return true }
        return right.rect.minX - left.rect.maxX > small * maximumGapInSizes
    }

    /// Type this many times larger than its neighbour on a line is a heading next to text.
    private static let maximumSizeRatio: CGFloat = 1.3

    /// A gap wider than this many sizes of the type separates two fragments of a line.
    static let maximumGapInSizes: CGFloat = 1.6

    /// The text of `words` that stand in a cell: its lines one after the other, joined with a space.
    static func text(of words: [TablePdfWord]) -> String {
        lines(of: words).map(\.text).joined(separator: " ")
    }
}
