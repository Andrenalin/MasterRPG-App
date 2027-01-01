// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import Testing

@testable import GeneratorRPG

@Suite("Character sheet ruled grid")
struct CharacterSheetGridReaderTests {
    static let page = CGSize(width: 600, height: 800)
    static let columns: [CGFloat] = [50, 150, 200, 250]
    static let rowHeight: CGFloat = 14

    /// The rules of a table whose rows start at `top`, drawn cell by cell as thin bars. The rule under a row in `heavy`
    /// is thicker, as a word processor sets off a title or a header.
    static func rules(top: CGFloat, rows: Int, columns: [CGFloat] = columns, heavy: Set<Int> = [0]) -> [CGRect] {
        var result: [CGRect] = []
        for row in 0...rows {
            let y = top - CGFloat(row) * rowHeight
            let thickness: CGFloat = heavy.contains(row - 1) ? 1.3 : 0.6
            for (left, right) in zip(columns, columns.dropFirst()) {
                result.append(CGRect(x: left, y: y - thickness / 2, width: right - left, height: thickness))
            }
        }
        for row in 0..<rows {
            let bottom = top - CGFloat(row + 1) * rowHeight
            for x in columns {
                result.append(CGRect(x: x - 0.3, y: bottom, width: 0.6, height: rowHeight))
            }
        }
        return result
    }

    static func word(_ text: String, column: Int, row: Int, top: CGFloat, size: CGFloat = 8.5, columns: [CGFloat] = columns) -> CharacterSheetGridReader.Word {
        CharacterSheetGridReader.Word(
            text: text,
            rect: CGRect(x: columns[column] + 3, y: top - CGFloat(row + 1) * rowHeight + 3, width: min(CGFloat(text.count) * 4, 90), height: 9),
            size: size
        )
    }

    /// Two tables: attributes (label and value) and skills (a header and a row per skill).
    static func sheet() -> (words: [CharacterSheetGridReader.Word], shapes: [CGRect]) {
        let attributes: CGFloat = 700
        var words = [word("Basiswerte", column: 0, row: 0, top: attributes, size: 10.1)]
        for (row, pair) in [("STR", "19"), ("GES", "13"), ("KON", "17"), ("WIS", "10")].enumerated() {
            words.append(word(pair.0, column: 0, row: row + 1, top: attributes))
            words.append(word(pair.1, column: 1, row: row + 1, top: attributes))
        }
        let skills: CGFloat = 500
        words.append(word("Fertigkeiten", column: 0, row: 0, top: skills, size: 10.1))
        for (column, header) in ["Fertigkeit", "Bonus", "Stufe"].enumerated() {
            words.append(word(header, column: column, row: 1, top: skills))
        }
        for (row, cells) in [["Reiten", "4/13", "2"], ["Heben", "-", "1"], ["Laufen", "+1", "0"]].enumerated() {
            for (column, cell) in cells.enumerated() {
                words.append(word(cell, column: column, row: row + 2, top: skills))
            }
        }
        return (words, rules(top: attributes, rows: 5) + rules(top: skills, rows: 5, heavy: [0, 1]))
    }

    @Test("A cell's neighbour is its value, a header names the columns of the rows below it")
    func sections() throws {
        let sheet = Self.sheet()
        let pairs = try #require(CharacterSheetGridReader.pairs(of: sheet.words, shapes: sheet.shapes, page: 1, pageSize: Self.page))

        let attributes = pairs.filter { $0.section == "Basiswerte" }
        #expect(attributes.map(\.label) == ["STR", "GES", "KON", "WIS"])
        #expect(attributes.map(\.value) == ["19", "13", "17", "10"])

        let skills = pairs.filter { $0.section == "Fertigkeiten" }
        #expect(skills.map(\.label) == ["Reiten", "Heben", "Laufen"])
        // A dash is nothing written.
        #expect(skills.map(\.value) == ["Bonus: 4/13; Stufe: 2", "Stufe: 1", "Bonus: +1; Stufe: 0"])
        #expect(skills.allSatisfy { $0.table == "Fertigkeit" })
    }

    @Test("Written `Label: value` lines are pairs of their own")
    func labelledCells() throws {
        var sheet = Self.sheet()
        let top: CGFloat = 300
        sheet.shapes += Self.rules(top: top, rows: 1, columns: [50, 250])
        sheet.words.append(Self.word("Name:", column: 0, row: 0, top: top, size: 10.1, columns: [50, 250]))
        sheet.words.append(CharacterSheetGridReader.Word(text: "Trantor", rect: CGRect(x: 90, y: top - 11, width: 30, height: 9), size: 10.1))

        let pairs = try #require(CharacterSheetGridReader.pairs(of: sheet.words, shapes: sheet.shapes, page: 1, pageSize: Self.page))

        #expect(pairs.first { $0.label == "Name" }?.value == "Trantor")
        #expect(CharacterSheetImport.characterName(in: pairs) == "Trantor")
    }

    @Test("A page without a grid is left to the pairing by position")
    func noGrid() {
        let sheet = Self.sheet()
        #expect(CharacterSheetGridReader.pairs(of: sheet.words, shapes: [], page: 1, pageSize: Self.page) == nil)
    }

    @Test("A ruled sheet's sections are its groups, in the sheet's order")
    func groups() throws {
        let sheet = Self.sheet()
        let pairs = try #require(CharacterSheetGridReader.pairs(of: sheet.words, shapes: sheet.shapes, page: 1, pageSize: Self.page))

        let groups = CharacterSheetOrdering.ordered(CharacterSheetGrouping.group(pairs))

        #expect(groups.map(\.title) == ["Basiswerte", "Fertigkeiten"])
        #expect(groups.map(\.kind) == [nil, .skills])
    }
}

#endif
