// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing

@testable import GeneratorRPG

@Suite("Table PDF validator")
struct TablePdfValidatorTests {
    private func draft(
        _ rows: [(ClosedRange<Int>, String)], die: String? = "W20", title: String? = nil, header: String? = nil,
        page: Int = 1, x: CGFloat = 100, top: CGFloat = 700
    ) -> TablePdfDraft {
        TablePdfDraft(
            page: page, title: title, header: header, die: die,
            rows: rows.map { TablePdfDraft.Row(range: $0.0, content: $0.1) },
            bounds: CGRect(x: x, y: top - 300, width: 100, height: 300),
            keyColumn: x...(x + 12), bodySize: 8
        )
    }

    private func rows(_ keys: [ClosedRange<Int>]) -> [(ClosedRange<Int>, String)] {
        keys.map { ($0, "Eintrag \($0.lowerBound)") }
    }

    // MARK: - Die

    @Test("The die of a header is read as count and sides", arguments: [
        ("W20", 1, 20), ("5W20", 5, 20), ("2w10", 2, 10), ("D6", 1, 6), ("3d8", 3, 8)
    ])
    func parsesDie(text: String, count: Int, sides: Int) {
        let die = TablePdfValidator.parse(die: text)
        #expect(die?.count == count)
        #expect(die?.sides == sides)
    }

    @Test("Text that is not a die is not parsed", arguments: ["W", "20", "Würfel", "0W20", "W1"])
    func rejectsNonDie(text: String) {
        #expect(TablePdfValidator.parse(die: text) == nil)
    }

    // MARK: - Checks

    @Test("A table that covers its die has no issue")
    func completeTable() throws {
        let table = try #require(TablePdfValidator.table(from: draft(rows([1...5, 6...10, 11...15, 16...20]))))
        #expect(table.issues.isEmpty)
        #expect(table.isClean)
        #expect(table.die == "W20")
        #expect(table.rows.map(\.key) == ["1-5", "6-10", "11-15", "16-20"])
    }

    @Test("Rows are put in the order of their rolls")
    func ordersRows() throws {
        let table = try #require(TablePdfValidator.table(from: draft(rows([11...20, 1...5, 6...10]))))
        #expect(table.rows.map(\.rolls.lowerBound) == [1, 6, 11])
        #expect(table.issues.isEmpty)
    }

    @Test("A roll without a row is reported with its range")
    func missingRolls() throws {
        let table = try #require(TablePdfValidator.table(from: draft(rows([1...5, 11...20]))))
        #expect(table.issues == [.missingRolls(6...10)])
        #expect(!table.isClean)
    }

    @Test("A table that stops short of its die is reported")
    func incompleteTable() throws {
        let table = try #require(TablePdfValidator.table(from: draft(rows([1...5, 6...10, 11...14]))))
        #expect(table.issues.contains(.missingRolls(15...20)))
    }

    @Test("A row for a roll that an earlier row has is an overlap")
    func overlap() throws {
        let table = try #require(TablePdfValidator.table(from: draft(rows([1...10, 8...12, 13...20]))))
        #expect(table.issues.contains(.overlappingRolls("8-12")))
    }

    @Test("A roll the die cannot give is reported")
    func outsideDie() throws {
        let table = try #require(TablePdfValidator.table(from: draft(rows([1...10, 11...20, 21...25]))))
        #expect(table.issues.contains(.rollsOutsideDie("21-25")))
    }

    @Test("A row without text is reported")
    func emptyResult() throws {
        let table = try #require(TablePdfValidator.table(from: draft([(1...10, "Schwert"), (11...20, "  ")])))
        #expect(table.issues.contains(.emptyResult("11-20")))
    }

    @Test("A table with fewer than two rows is none")
    func tooFewRows() {
        #expect(TablePdfValidator.table(from: draft([(1...20, "Alles")])) == nil)
    }

    // MARK: - No die

    @Test("A table without a die that covers 1 to 6 with several rows is taken for a d6")
    func infersDie() throws {
        let table = try #require(TablePdfValidator.table(from: draft(rows([1...1, 2...2, 3...3, 4...4, 5...5, 6...6]), die: nil)))
        #expect(table.die == "d6")
        #expect(table.issues == [.dieInferred])
        #expect(table.isClean)
    }

    @Test("A numbered list of paragraphs is not taken for a table without a die")
    func numberedParagraphs() {
        let paragraph = String(repeating: "Ein langer Absatz über das Abenteuer. ", count: 6)
        let list = (1...6).map { ($0...$0, paragraph) }
        #expect(TablePdfValidator.table(from: draft(list, die: nil)) == nil)
    }

    @Test("A table with a die is kept even when its results are long")
    func longResultsWithDie() throws {
        let paragraph = String(repeating: "Ein langer Absatz über das Abenteuer. ", count: 6)
        let table = try #require(TablePdfValidator.table(from: draft([(1...10, paragraph), (11...20, paragraph)])))
        #expect(table.isClean)
    }

    @Test("A table of four rows without a die is none")
    func fourRowsNoDie() {
        #expect(TablePdfValidator.table(from: draft(rows([1...1, 2...2, 3...3, 4...4]), die: nil)) == nil)
    }

    @Test("A table without a die that does not start at 1 is none")
    func noDieNoStart() {
        #expect(TablePdfValidator.table(from: draft(rows([3...3, 4...4, 5...5, 6...6]), die: nil)) == nil)
    }

    @Test("A table without a die whose last roll is not a die is none")
    func noDieOddEnd() {
        #expect(TablePdfValidator.table(from: draft(rows([1...1, 2...2, 3...3, 4...4, 5...5]), die: nil)) == nil)
    }

    @Test("A table without a die and with a gap is none")
    func noDieGap() {
        #expect(TablePdfValidator.table(from: draft(rows([1...1, 2...2, 4...4, 5...5, 6...6]), die: nil)) == nil)
    }

    // MARK: - Joining

    @Test("A column that goes on at the next roll, right of the first, is one table")
    func joinsColumns() {
        let first = draft(rows([2...20]), die: "2W20", header: "Zauber", x: 100)
        var second = draft(rows([21...40]), die: nil, x: 260)
        second.bounds = CGRect(x: 260, y: 400, width: 100, height: 300)
        let merged = TablePdfValidator.merged([first, second])
        #expect(merged.count == 1)
        #expect(merged[0].rows.count == 2)
        #expect(merged[0].header == "Zauber")
    }

    @Test("The order of the columns on the page does not matter")
    func joinsColumnsInAnyOrder() {
        let first = draft(rows([2...20]), die: "2W20", x: 100)
        var second = draft(rows([21...40]), die: nil, x: 260)
        second.bounds = CGRect(x: 260, y: 400, width: 100, height: 300)
        #expect(TablePdfValidator.merged([second, first]).count == 1)
    }

    @Test("A table that has every roll of its die is not continued")
    func completeTableIsNotContinued() {
        let first = draft(rows([1...10, 11...20]), die: "W20", x: 100)
        var second = draft(rows([21...30]), die: nil, x: 260)
        second.bounds = CGRect(x: 260, y: 400, width: 100, height: 300)
        #expect(TablePdfValidator.merged([first, second]).count == 2)
    }

    @Test("A column with its own die is a table of its own")
    func differentDieIsNotJoined() {
        let first = draft(rows([2...20]), die: "2W20", x: 100)
        var second = draft(rows([21...40]), die: "W20", x: 260)
        second.bounds = CGRect(x: 260, y: 400, width: 100, height: 300)
        #expect(TablePdfValidator.merged([first, second]).count == 2)
    }

    @Test("The part on the next page that has no header goes on the table")
    func joinsPages() {
        let first = draft(rows([1...10]), die: "W20", header: "Gegenstände", page: 4, x: 100)
        let second = draft(rows([11...20]), die: nil, page: 5, x: 100)
        let merged = TablePdfValidator.merged([first, second])
        #expect(merged.count == 1)
        #expect(merged[0].rows.map(\.range.upperBound) == [10, 20])
    }

    @Test("A table over three pages is one table")
    func joinsThreePages() {
        let parts = [
            draft(rows([1...30]), die: "W100", page: 4, x: 100), draft(rows([31...60]), die: nil, page: 5, x: 100),
            draft(rows([61...100]), die: nil, page: 6, x: 100)
        ]
        #expect(TablePdfValidator.merged(parts).map(\.rows.count) == [3])
    }

    @Test("A part is compared with the one before it: a right column, then the left one of the next page")
    func joinsColumnsAcrossPages() {
        let left = draft(rows([1...5]), die: "W20", page: 1, x: 60)
        let right = draft(rows([6...10]), die: nil, page: 1, x: 320)
        let nextLeft = draft(rows([11...15]), die: nil, page: 2, x: 62, top: 780)
        let nextRight = draft(rows([16...20]), die: nil, page: 2, x: 322, top: 780)

        #expect(TablePdfValidator.merged([left, right, nextLeft, nextRight]).map(\.rows.count) == [4])
    }

    @Test("A column further left and lower on the next page is not the same table")
    func lowerColumnOnNextPageIsNotJoined() {
        let first = draft(rows([1...10]), die: "W20", page: 1, x: 320)
        let second = draft(rows([11...20]), die: nil, page: 2, x: 60, top: 400)
        #expect(TablePdfValidator.merged([first, second]).count == 2)
    }

    @Test("A word broken in a table cell is mended, and a suspended hyphen stays", arguments: [
        ("Volks-", "und Klassenbonus", "Volks- und Klassenbonus"),
        ("Kultur-", "und Stand", "Kultur- und Stand"),
        ("Fallen-", "Schriftrolle", "Fallen-Schriftrolle"),
        ("Werk-", "bank", "Werkbank")
    ])
    func joinsBrokenWords(first: String, second: String, whole: String) {
        #expect(AdventureTextCleaner.joinedAtHyphen(first, second) == whole)
    }

    @Test("The part on the next page that prints the heading of the table again goes on the table")
    func joinsPagesWithRepeatedHeading() {
        let first = draft(rows([1...7]), die: "W20", header: "ZUFALLSBEGEGNUNGEN", page: 19, x: 59)
        let second = draft(rows([8...20]), die: "W20", header: "ZUFALLSBEGEGNUNGEN", page: 20, x: 57)
        let merged = TablePdfValidator.merged([first, second])
        #expect(merged.count == 1)
        #expect(merged[0].rows.map(\.range.upperBound) == [7, 20])
        #expect(TablePdfValidator.table(from: merged[0])?.isClean == true)
    }

    @Test("A part of another table, with another header, is not joined even when the roll follows")
    func otherHeaderIsNotJoined() {
        let first = draft(rows([1...7]), die: "W20", header: "REISEN", page: 19, x: 59)
        let second = draft(rows([8...20]), die: "W20", header: "GERÜCHTE", page: 20, x: 57)
        #expect(TablePdfValidator.merged([first, second]).count == 2)
    }

    @Test("A line of a paragraph over a table is no title", arguments: ["können, wird mit einem W20 gewürfelt.", "und weiter,", "Es gilt."])
    func sentenceIsNoTitle(text: String) {
        #expect(TablePdfGridFinder.isSentenceEnd(text))
    }

    @Test("A title is no sentence", arguments: ["BEUTETABELLE A", "Reisen in Barcamar", "Zufallsbegegnungen: Gruppe"])
    func titleIsNoSentence(text: String) {
        #expect(!TablePdfGridFinder.isSentenceEnd(text))
    }

    @Test("A part that does not start at the next roll is not joined")
    func gapIsNotJoined() {
        let first = draft(rows([1...10]), die: "W20", x: 100)
        var second = draft(rows([13...20]), die: nil, x: 260)
        second.bounds = CGRect(x: 260, y: 400, width: 100, height: 300)
        #expect(TablePdfValidator.merged([first, second]).count == 2)
    }

    // MARK: - Names

    @Test("A title in capitals is written like a name; a header that adds to it is the detail")
    func naming() {
        let names = TablePdfNaming.names(title: "BEUTETABELLE C", header: "ZIVILISIERTE HUMANOIDE (WILDNIS)")
        #expect(names.name == "Beutetabelle C: Zivilisierte Humanoide (Wildnis)")
        #expect(names.detail == "Zivilisierte Humanoide (Wildnis)")
    }

    @Test("A table with only a header is named after the header")
    func headerOnly() {
        let names = TablePdfNaming.names(title: nil, header: "EB1: EINZELNE PROBE")
        #expect(names.name == "EB1: Einzelne Probe")
        #expect(names.detail.isEmpty)
    }

    @Test("Abbreviations and codes with digits keep their capitals, small words stay small")
    func casing() {
        #expect(TablePdfNaming.cased("BONUS AUF WB BZW. PA") == "Bonus auf WB bzw. PA")
        #expect(TablePdfNaming.cased("WN2: OHNE KLINGE") == "WN2: Ohne Klinge")
        #expect(TablePdfNaming.cased("ART DES EFFEKTS") == "Art des Effekts")
    }

    @Test("Text that is not in capitals stays as it is")
    func mixedCaseStays() {
        #expect(TablePdfNaming.cased("Tränke der Heilung") == "Tränke der Heilung")
    }

    @Test("A header that the title contains is not repeated")
    func headerInTitle() {
        let names = TablePdfNaming.names(title: "Zauber der Wildnis", header: "Zauber")
        #expect(names.name == "Zauber der Wildnis")
    }
}
