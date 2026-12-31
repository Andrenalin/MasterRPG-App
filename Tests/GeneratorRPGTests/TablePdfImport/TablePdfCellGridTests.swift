// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing

@testable import GeneratorRPG

/// Tables as a word processor draws them: each rule in pieces, with a little square at every crossing.
@Suite("Table PDF cell grids")
struct TablePdfCellGridTests {
    private func word(_ text: String, x: CGFloat, y: CGFloat, bold: Bool) -> TablePdfWord {
        TablePdfWord(text: text, rect: CGRect(x: x, y: y, width: CGFloat(text.count) * 5, height: 11), size: 10, isBold: bold)
    }

    /// A grid with a row for each entry of `rows`. A `nil` cell has no rule on its left: it is a part of the cell before.
    private func grid(rows: [[String?]], bold: Set<Int> = [], columns: [CGFloat] = [100, 180, 260, 340]) -> TablePdfPageWords {
        var words: [TablePdfWord] = []
        var shapes: [CGRect] = []
        let top: CGFloat = 700, pitch: CGFloat = 16
        for line in 0...rows.count {
            let y = top - CGFloat(line) * pitch
            for x in columns { shapes.append(CGRect(x: x - 0.5, y: y - 0.5, width: 1, height: 1)) }
            for (left, right) in zip(columns, columns.dropFirst()) { shapes.append(CGRect(x: left + 0.5, y: y, width: right - left - 1, height: 0)) }
        }
        for (number, row) in rows.enumerated() {
            let y = top - CGFloat(number + 1) * pitch
            for (column, x) in columns.enumerated() where column == 0 || column == columns.count - 1 || row[column] != nil {
                shapes.append(CGRect(x: x, y: y + 1, width: 0, height: pitch - 2))
            }
            for (column, text) in row.enumerated() {
                guard let text, !text.isEmpty else { continue }
                words.append(word(text, x: columns[column] + 3, y: y + 3, bold: bold.contains(number)))
            }
        }
        return TablePdfPageWords(number: 1, size: CGSize(width: 600, height: 800), words: words, shapes: shapes)
    }

    @Test("Pieces that meet at little squares are one rule; a page without them is left as it is")
    func joined() throws {
        let rules = try #require(TablePdfCellRules.joined(grid(rows: [["a", "b", "c"], ["d", "e", "f"], ["g", "h", "i"]]).shapes))
        #expect(rules.count == 4)
        #expect(rules.allSatisfy { $0.minX < 100 && $0.maxX > 340 })
        let whole = (0..<8).map { CGRect(x: 100, y: CGFloat($0) * 20, width: 200, height: 0) }
        #expect(TablePdfCellRules.joined(whole) == nil)
    }

    @Test("A bottom border in pieces without squares is one rule, so the last row is not lost")
    func openBottomBorder() throws {
        let page = grid(rows: [["a", "b", "c"], ["d", "e", "f"], ["g", "h", "i"]])
        let shapes = page.shapes.filter { !($0.width == 1 && $0.midY < 660) }
        let rules = try #require(TablePdfCellRules.joined(shapes))
        #expect(rules.count == 4)
    }

    @Test("A bold line across the top of a grid is its title")
    func titleRow() throws {
        let page = grid(rows: [["Bewegung", nil, nil], ["Gehen", "2 m", "kein"], ["Laufen", "4 m", "-1"], ["Rennen", "8 m", "-3"], ["Sprint", "9 m", "-6"]], bold: [0])
        let draft = try #require(TablePdfRuledGridFinder.drafts(on: page).first)
        #expect(draft.title == "Bewegung")
        #expect(draft.entries.map(\.name) == ["Gehen", "Laufen", "Rennen", "Sprint"])
    }

    @Test("A table set in halves side by side is one list, the left half first")
    func halves() throws {
        let page = grid(rows: [["Stufe", "Punkte", "Stufe", "Punkte"], ["1", "1", "11", "77"], ["2", "3", "12", "101"]], columns: [100, 160, 220, 280, 340])
        let draft = try #require(TablePdfRuledGridFinder.drafts(on: page).first)
        #expect(draft.entries.map(\.name) == ["1", "2", "11", "12"])
        #expect(draft.entries.last?.content == "Punkte: 101")
    }

    @Test("Words over a column of numbers name the columns")
    func wordsOverNumbers() throws {
        let page = grid(rows: [["Dauer", "Wirkung"], ["1", "1 Stunde"], ["5", "6 Stunden"]], columns: [100, 180, 260])
        let draft = try #require(TablePdfRuledGridFinder.drafts(on: page).first)
        #expect(draft.entries.first == PdfListEntry(name: "1", content: "Wirkung: 1 Stunde"))
    }

    @Test("A bold first row names the columns, and a cell across columns stays one cell")
    func labelsAndMergedCells() throws {
        let page = grid(rows: [["Attribut", "Werte", "Kosten"], ["BEW", "6", "72"], ["SCH", "28", "225"], ["Gesamtwert", nil, "297"]], bold: [0])
        let draft = try #require(TablePdfRuledGridFinder.drafts(on: page).first)
        #expect(draft.entries == [
            PdfListEntry(name: "BEW", content: "Werte: 6, Kosten: 72"),
            PdfListEntry(name: "SCH", content: "Werte: 28, Kosten: 225"),
            PdfListEntry(name: "Gesamtwert", content: "Kosten: 297"),
        ])
    }

    @Test("A row across all columns is a note, not an entry")
    func spanningRowIsANote() throws {
        let page = grid(rows: [["Einleitung", nil, nil], ["Fertigkeit", "Ding", "Wurf"], ["Reiten", "Kala", "5+"], ["Kochen", "Topf", "8+"]], bold: [1])
        let draft = try #require(TablePdfRuledGridFinder.drafts(on: page).first { !$0.entries.isEmpty })
        #expect(draft.note == "Einleitung")
        #expect(draft.entries.map(\.name) == ["Reiten", "Kochen"])
    }

    @Test("The values of a creature side by side are a stat block, not a table")
    func statSheet() {
        let page = grid(rows: [["BEW", "14", "SCH", "27"], ["RS", "0", "TRK", "10"], ["TP", "16", "PSI", "4"]], columns: [100, 160, 220, 280, 340])
        #expect(TablePdfRuledGridFinder.drafts(on: page).isEmpty)
    }
}
