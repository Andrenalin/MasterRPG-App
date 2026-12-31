// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing

@testable import GeneratorRPG

/// The titles that stand above a table and are not part of it.
@Suite("Table PDF titles")
struct TablePdfTitleTests {
    private let table = CGRect(x: 100, y: 500, width: 200, height: 100)

    private func word(_ text: String, x: CGFloat, y: CGFloat, size: CGFloat = 10, bold: Bool = false) -> TablePdfWord {
        TablePdfWord(text: text, rect: CGRect(x: x, y: y, width: CGFloat(text.count) * size * 0.5, height: size * 1.1), size: size, isBold: bold)
    }

    /// Body text far from the table, so that the size of the body is 10.
    private var bodyText: [TablePdfWord] {
        (0..<8).map { word("Fliesstext", x: 100, y: 100 + CGFloat($0) * 14) }
    }

    private func title(_ words: [TablePdfWord], shapes: [CGRect] = [], tables: [CGRect]? = nil) -> String {
        let page = TablePdfPageWords(number: 1, size: CGSize(width: 600, height: 800), words: words + bodyText, shapes: shapes)
        return TablePdfTitleFinder(page: page).title(above: table, tables: tables ?? [table])
    }

    @Test("A bold line in the middle of a bar names the table, with text between them")
    func bar() {
        // "Ausruestung" is 55 wide: from 172.5 it stands in the middle of the bar.
        let words = [word("Ausruestung", x: 172.5, y: 646, bold: true), word("Jeder", x: 100, y: 620)]
        #expect(title(words, shapes: [CGRect(x: 100, y: 645, width: 200, height: 13)]) == "Ausruestung")
    }

    @Test("A bar above another table of the column belongs to that one")
    func barOfAnotherTable() {
        let words = [word("Ausruestung", x: 172.5, y: 646, bold: true)]
        let other = CGRect(x: 100, y: 610, width: 200, height: 30)
        #expect(title(words, shapes: [CGRect(x: 100, y: 645, width: 200, height: 13)], tables: [table, other]).isEmpty)
    }

    @Test("A bold line without a bar names the table only in its middle and alone on its row")
    func boldLine() {
        #expect(title([word("Zeitraum", x: 180, y: 601, bold: true)]) == "Zeitraum")
        #expect(title([word("Zeitraum", x: 100, y: 601, bold: true)]).isEmpty)
        #expect(title([word("Zeitraum", x: 180, y: 601, bold: true), word("Kosten", x: 260, y: 601, bold: true)]).isEmpty)
    }

    @Test("A section heading above the table names it, without its number")
    func heading() {
        #expect(title([word("1.1.", x: 100, y: 620, size: 13), word("Abkuerzungen", x: 130, y: 620, size: 13)]) == "Abkuerzungen")
    }

    @Test("Body text above a table is no title")
    func bodyTextIsNoTitle() {
        #expect(title([word("Folgende", x: 180, y: 605)]).isEmpty)
    }
}
