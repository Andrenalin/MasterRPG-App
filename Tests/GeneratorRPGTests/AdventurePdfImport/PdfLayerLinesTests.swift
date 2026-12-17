// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing

@testable import GeneratorRPG

@Suite("PDF text layer lines")
struct PdfLayerLinesTests {
    /// The words of `text` from `x` on, 9 pt type, each word as wide as 5 pt per character, `space` apart.
    private func words(_ text: String, x: CGFloat, y: CGFloat, space: CGFloat = 3, size: CGFloat = 9, isBold: Bool = false) -> [PdfLayerWord] {
        var left = x
        return text.split(separator: " ").map { (part: Substring) -> PdfLayerWord in
            let width = CGFloat(part.count) * size * 0.55
            defer { left += width + space }
            return PdfLayerWord(text: String(part), rect: CGRect(x: left, y: y, width: width, height: size * 1.1), fontSize: size, isBold: isBold, isItalic: false)
        }
    }

    /// Two columns of `count` lines, 12 pt apart: the left one from x 50 to about 200, the right one from x 215.
    private func twoColumns(count: Int, rightSpace: CGFloat = 3) -> [PdfLayerWord] {
        (0..<count).flatMap { row in
            let y = 700 - CGFloat(row) * 12
            return words("links Zeile \(row) mit Text", x: 50, y: y) + words("rechts Zeile \(row) mit Text", x: 215, y: y, space: rightSpace)
        }
    }

    @Test("Two columns on the same baselines are two lines per row, cut at the gutter")
    func gutter() {
        let lines = PdfLayerLines.lines(of: twoColumns(count: 6))

        #expect(lines.count == 12)
        #expect(lines.contains { $0.text == "links Zeile 3 mit Text" })
        #expect(lines.contains { $0.text == "rechts Zeile 3 mit Text" })
    }

    @Test("The wide spaces of a justified line are no gutter")
    func justified() {
        // The spaces of each line are wide, but they do not line up from row to row (the words differ).
        let rows = (0..<6).flatMap { row in
            words("\(String(repeating: "x", count: 2 + row * 3)) Satz mit weiten Lücken im Blocksatz", x: 50, y: 700 - CGFloat(row) * 12, space: 9 + CGFloat(row))
        }

        let lines = PdfLayerLines.lines(of: rows)

        #expect(lines.count == 6)
        #expect(lines.allSatisfy { $0.text.hasPrefix("xx") && $0.text.hasSuffix("Blocksatz") })
    }

    @Test("A column next to an empty area is cut from its neighbour where the neighbour's text stops")
    func columnBelowPicture() {
        // The right column starts lower (a picture above it): its first lines are next to the left column's last ones.
        let left = (0..<6).flatMap { words("links Zeile \($0) mit Text", x: 50, y: 700 - CGFloat($0) * 12) }
        let right = (3..<9).flatMap { words("rechts Zeile \($0) mit Text", x: 215, y: 700 - CGFloat($0) * 12) }

        let lines = PdfLayerLines.lines(of: left + right)

        #expect(!lines.contains { $0.text.contains("links") && $0.text.contains("rechts") })
    }

    @Test("A cut word stands whole at the end of the line where it starts")
    func cutWord() {
        var first = words("Findet ein Akolyth des", x: 50, y: 700)
        let start = first.last!.rect.maxX + 3
        first.append(PdfLayerWord(text: "Kultes", rect: CGRect(x: start, y: 700, width: 15, height: 9.9),
                                  continuation: CGRect(x: 50, y: 688, width: 15, height: 9.9), fontSize: 9, isBold: false, isItalic: false))
        let second = words("in den Straßen", x: 68, y: 688)

        let lines = PdfLayerLines.lines(of: first + second)

        #expect(lines.map(\.text) == ["Findet ein Akolyth des Kultes", "in den Straßen"])
        // The rest of the word widens the next line to the column's edge: it is not indented.
        #expect(lines.last?.bounds.minX == 50)
    }

    @Test("A title in larger type that runs into its text is a line of its own")
    func runInHeading() {
        let heading = words("EINLEITUNG", x: 50, y: 700, size: 13)
        let text = words("Findet ein Akolyth des Kultes", x: heading.last!.rect.maxX + 4, y: 700)

        let lines = PdfLayerLines.lines(of: heading + text)

        #expect(lines.map(\.text) == ["EINLEITUNG", "Findet ein Akolyth des Kultes"])
        #expect(lines.first?.fontSize == 13)
    }

    @Test("A huge letter of a title is no word of the line next to it")
    func hugeLetter() {
        let letter = PdfLayerWord(text: "D", rect: CGRect(x: 30, y: 690, width: 60, height: 110), fontSize: 119, isBold: false, isItalic: false)
        let line = words("RACHE", x: 100, y: 690, size: 40)

        let lines = PdfLayerLines.lines(of: [letter] + line)

        #expect(lines.map(\.text).sorted() == ["D", "RACHE"])
    }

    @Test("A small table of three rows stays one line per row")
    func statRows() {
        let rows = ["KÖR: 9 AGI: 8 GEI: 0", "ST: 4 BE: 2 VE: 0", "HÄ: 2 GE: 0 AU: 0"].enumerated().flatMap { index, row in
            words(row, x: 50, y: 700 - CGFloat(index) * 12, space: 12)
        }

        let lines = PdfLayerLines.lines(of: rows)

        #expect(lines.map(\.text) == ["KÖR: 9 AGI: 8 GEI: 0", "ST: 4 BE: 2 VE: 0", "HÄ: 2 GE: 0 AU: 0"])
    }

    /// A stat block in a drawn box from `x`: three rows of values, a row of headers, eight rows of
    /// weapons and armour whose cells line up (a long channel between them).
    private func statBlock(x: CGFloat) -> (words: [PdfLayerWord], box: CGRect) {
        let rows = ["KÖR: 9 AGI: 8 GEI: 0", "ST: 4 BE: 2 VE: 0", "HÄ: 2 GE: 0 AU: 0"].enumerated().flatMap { index, row in
            words(row, x: x, y: 700 - CGFloat(index) * 12, space: 12)
        }
        let table = (0..<8).flatMap { (index: Int) -> [PdfLayerWord] in
            let y: CGFloat = 660 - CGFloat(index) * 12
            let weapon = words(index == 0 ? "Bewaffnung" : "Schwert", x: x, y: y)
            let armour = words(index == 0 ? "Panzerung" : "Kette", x: x + 80, y: y)
            return weapon + armour
        }
        return (rows + table, CGRect(x: x - 2, y: 560, width: 150, height: 155))
    }

    @Test("The cells of a stat block in a box stay in their rows, two boxes side by side are cut apart")
    func boxes() {
        let left = statBlock(x: 50)
        let right = statBlock(x: 215)

        let lines = PdfLayerLines.lines(of: left.words + right.words, boxes: [left.box, right.box])

        #expect(lines.filter { $0.text == "KÖR: 9 AGI: 8 GEI: 0" }.count == 2)
        #expect(lines.filter { $0.text == "Schwert Kette" }.count == 14)
        #expect(!lines.contains { $0.text.contains("KÖR") && $0.bounds.width > 160 })
    }

    @Test("Upright chapter tabs at the edge of the page are one line; a short word two lines high is no tab")
    func uprightTabs() {
        let tabs = [("DIE", 15, 12, 15), ("WELT", 34, 12, 23), ("CAERA", 61, 12, 29), ("TALENTE", 665, 12, 38), ("CHARAKTERE", 760, 12, 59)].map { text, y, width, height in
            PdfLayerWord(text: text, rect: CGRect(x: 574, y: CGFloat(y), width: CGFloat(width), height: CGFloat(height)), fontSize: 20, isBold: false, isItalic: false)
        }
        let body = (0..<4).flatMap { words("Eine Zeile Text \($0)", x: 50, y: 700 - CGFloat($0) * 12) }
        let tall = PdfLayerWord(text: "ist", rect: CGRect(x: 145, y: 652, width: 9, height: 18), fontSize: 8, isBold: false, isItalic: false)

        let lines = PdfLayerLines.lines(of: body + [tall] + tabs)

        #expect(lines.contains { $0.text == "DIE WELT CAERA TALENTE CHARAKTERE" && $0.isUpright })
        #expect(!lines.contains { $0.text.hasPrefix("Eine Zeile") && $0.isUpright })
        #expect(lines.contains { $0.text == "ist" })
        #expect(lines.filter { $0.text.hasPrefix("Eine Zeile Text") }.count == 4)
    }

    @Test("A table row in a box whose cells run over two lines is one line, cell by cell, the cut words whole")
    func cellsOverTwoLines() {
        let size: CGFloat = 6
        let top = words("Hellebarde (WB+2), Lang-", x: 396, y: 638, space: 1.6, size: size) + words("Schuppenhaut, Ketten-", x: 480, y: 638, space: 1.6, size: size)
        let bottom = words("bogen (WB+2)", x: 396, y: 632, space: 1.6, size: size) + words("panzer, Helm (+4)", x: 480, y: 632, space: 1.6, size: size)
        let brackets = words("Kurzbogen+1 (WB+2,", x: 229, y: 336, space: 1.6, size: size) + words("Lederpanzer+1, -schienen", x: 300, y: 336, space: 1.6, size: size)
            + words("GA-1, Ini+1)", x: 229, y: 330, space: 1.6, size: size) + words("(+3), Umhang (Parade I)", x: 300, y: 330, space: 1.6, size: size)
        let box = CGRect(x: 220, y: 320, width: 340, height: 330)

        let lines = PdfLayerLines.lines(of: top + bottom + brackets, boxes: [box]).map(\.text)

        #expect(lines.contains("Hellebarde (WB+2), Langbogen (WB+2) Schuppenhaut, Kettenpanzer, Helm (+4)"))
        #expect(lines.contains("Kurzbogen+1 (WB+2, GA-1, Ini+1) Lederpanzer+1, -schienen (+3), Umhang (Parade I)"))
    }

    @Test("The number of a list entry stays with its text, though the numbers stand in a column of their own")
    func listNumbers() {
        var list: [PdfLayerWord] = []
        for entry in 0..<3 {
            let top = 700 - CGFloat(entry) * 48
            list += words("\(entry + 1)", x: 66, y: top)
            for line in 0..<4 {
                list += words("Ein Gerücht über Piraten im Hafen", x: 92, y: top - CGFloat(line) * 12)
            }
        }
        let lines = PdfLayerLines.lines(of: list).map(\.text)

        #expect(lines.filter { $0 == "1 Ein Gerücht über Piraten im Hafen" }.count == 1)
        #expect(lines.filter { $0 == "3 Ein Gerücht über Piraten im Hafen" }.count == 1)
        #expect(PdfLayerLines.isListNumber("11–12"))
        #expect(!PdfLayerLines.isListNumber("KÖR:"))
    }

    @Test("Display words that touch are one word: an initial and a final letter set larger")
    func touchingDisplayWords() {
        let title = [
            PdfLayerWord(text: "D", rect: CGRect(x: 229, y: 638, width: 53, height: 176), fontSize: 175, isBold: false, isItalic: false),
            PdfLayerWord(text: "RACHE", rect: CGRect(x: 283, y: 646, width: 176, height: 120), fontSize: 119, isBold: false, isItalic: false),
            PdfLayerWord(text: "N", rect: CGRect(x: 461, y: 638, width: 56, height: 176), fontSize: 175, isBold: false, isItalic: false)
        ]
        let spaced = words("DIE ASCHE DER", x: 286, y: 740, space: 10, size: 48)

        let lines = PdfLayerLines.lines(of: title + spaced).map(\.text)

        #expect(lines.contains("DRACHEN"))
        #expect(lines.contains("DIE ASCHE DER"))
    }

    @Test("Two lines of running text are no cells, also when a word is cut")
    func runningTextIsNoCells() {
        let text = words("Die SC betreten einen großen Raum mit Lang-", x: 50, y: 700, space: 2.5) + words("schwertern an der Wand und Tischen.", x: 50, y: 688, space: 2.5)
        let box = CGRect(x: 40, y: 680, width: 250, height: 40)

        let lines = PdfLayerLines.lines(of: text, boxes: [box]).map(\.text)

        #expect(lines == ["Die SC betreten einen großen Raum mit Lang-", "schwertern an der Wand und Tischen."])
    }

    @Test("Text next to a box is cut from the box")
    func textNextToBox() {
        let block = statBlock(x: 215)
        let text = (0..<11).flatMap { words("links eine Zeile Text", x: 50, y: 700 - CGFloat($0) * 12) }

        let lines = PdfLayerLines.lines(of: text + block.words, boxes: [block.box])

        #expect(lines.contains { $0.text == "links eine Zeile Text" })
        #expect(!lines.contains { $0.text.contains("links") && $0.text.contains("Schwert") })
    }
}

@Suite("PDF words without a space between")
struct PdfLayerWordSplitTests {
    private func offsets(_ token: String, _ runs: [(Int, CGFloat)]) -> [Int] {
        PdfLayerWordSplit.splitOffsets(of: Array(token.utf16), runs: runs.map { PdfLayerWordSplit.Run(offset: $0.0, size: $0.1) })
    }

    @Test("A name and the small line next to it are two words")
    func nameAndClass() {
        #expect(offsets("EichblattNekromant", [(0, 20), (9, 8)]) == [9])
        #expect(offsets("2GoEIN", [(0, 140), (3, 20)]) == [3])
    }

    @Test("A drop cap, a change of face and a last huge letter are no split")
    func noSplit() {
        #expect(offsets("Die", [(0, 40), (1, 9)]).isEmpty)
        #expect(offsets("Wurzelnest", [(0, 9), (5, 9.5)]).isEmpty)
        #expect(offsets("WuRZELNEST", [(0, 177), (1, 60), (9, 177)]).isEmpty)
    }

    @Test("A title word may end in its initial: a larger last letter, or a capital after lowercase in display type")
    func initialLast() {
        let runs = { (pairs: [(Int, CGFloat)]) in pairs.map { PdfLayerWordSplit.Run(offset: $0.0, size: $0.1) } }
        #expect(PdfLayerWordSplit.mayEndInInitial(Array("rachenfestD".utf16), runs: runs([(0, 84.6), (10, 173)])))
        #expect(PdfLayerWordSplit.mayEndInInitial(Array("rachenfestD".utf16), runs: runs([(0, 84.6)])))
        #expect(!PdfLayerWordSplit.mayEndInInitial(Array("iPad".utf16), runs: runs([(0, 9)])))
        #expect(!PdfLayerWordSplit.mayEndInInitial(Array("Text".utf16), runs: runs([(0, 9)])))
    }

    @Test("A huge last letter of a title that is a word of its own goes back on its word")
    func finalLetter() {
        let word = PdfLayerWord(text: "Drachenfest", rect: CGRect(x: 233, y: 634, width: 246, height: 166), fontSize: 84.6, isBold: false, isItalic: false)
        let letter = PdfLayerWord(text: "e", rect: CGRect(x: 496, y: 634, width: 53, height: 166), fontSize: 185.6, isBold: false, isItalic: false)
        let text = PdfLayerWord(text: "a", rect: CGRect(x: 50, y: 600, width: 5, height: 10), fontSize: 9, isBold: false, isItalic: false)

        #expect(PdfLayerWordSplit.joiningFinalLetters([word, letter]).map(\.text) == ["Drachenfeste"])
        #expect(PdfLayerWordSplit.joiningFinalLetters([text, letter]).map(\.text) == ["a", "e"])
    }
}

@Suite("PDF drawn boxes")
struct PdfLayerBoxesTests {
    private let page = CGSize(width: 595, height: 842)

    @Test("Shapes that touch are one box, also when a later shape joins two")
    func touching() {
        let frame = CGRect(x: 50, y: 500, width: 150, height: 200)
        let bar = CGRect(x: 50, y: 700, width: 150, height: 20)
        let line = CGRect(x: 125, y: 500, width: 0, height: 100)
        let other = CGRect(x: 300, y: 500, width: 100, height: 100)

        let boxes = PdfLayerBoxes.boxes(of: [frame, other, bar, line], pageSize: page)

        #expect(boxes.count == 2)
        #expect(boxes.contains(CGRect(x: 50, y: 500, width: 150, height: 220)))
    }

    @Test("A frame around the page and a rule across it are no box")
    func pageWide() {
        let boxes = PdfLayerBoxes.boxes(of: [CGRect(x: 20, y: 20, width: 555, height: 800), CGRect(x: 30, y: 780, width: 535, height: 0)], pageSize: page)

        #expect(boxes.isEmpty)
    }
}
