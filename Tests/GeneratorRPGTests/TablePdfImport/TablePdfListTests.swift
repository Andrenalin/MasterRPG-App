// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing

@testable import GeneratorRPG

/// The list finders on pages made of words and rules, and the check of what they find.
@Suite("Table PDF lists")
struct TablePdfListTests {
    private func word(_ text: String, x: CGFloat, y: CGFloat, size: CGFloat = 11, bold: Bool = false) -> TablePdfWord {
        TablePdfWord(text: text, rect: CGRect(x: x, y: y, width: CGFloat(text.count) * size * 0.5, height: size * 1.1), size: size, isBold: bold)
    }

    /// Words side by side with a normal space between them.
    private func line(_ texts: [String], x: CGFloat, y: CGFloat) -> [TablePdfWord] {
        var position = x
        return texts.map { text in
            defer { position += CGFloat(text.count) * 5.5 + 3 }
            return word(text, x: position, y: y)
        }
    }

    private func page(_ words: [TablePdfWord], shapes: [CGRect] = []) -> TablePdfPageWords {
        TablePdfPageWords(number: 1, size: CGSize(width: 600, height: 800), words: words, shapes: shapes)
    }

    // MARK: - Ruled grids

    /// A grid drawn like the equipment tables of a rule book: each row has a rule over it and a vertical rule at each edge.
    private func grid(columns: [CGFloat], rows: [[String]], top: CGFloat = 700, pitch: CGFloat = 16) -> (words: [TablePdfWord], shapes: [CGRect]) {
        var words: [TablePdfWord] = []
        var shapes: [CGRect] = []
        for (rowIndex, row) in rows.enumerated() {
            let y = top - CGFloat(rowIndex) * pitch
            shapes.append(CGRect(x: columns[0], y: y, width: columns.last! - columns[0], height: 0))
            for x in columns { shapes.append(CGRect(x: x, y: y - pitch + 0.5, width: 0, height: pitch - 1)) }
            for (index, text) in row.enumerated() where !text.isEmpty {
                words += text.split(separator: " ").enumerated().map { part, piece in
                    word(String(piece), x: columns[index] + 3 + CGFloat(part) * 40, y: y - pitch + 3)
                }
            }
        }
        shapes.append(CGRect(x: columns[0], y: top - CGFloat(rows.count) * pitch, width: columns.last! - columns[0], height: 0))
        return (words, shapes)
    }

    @Test("A ruled grid with a header bar is a list: the first column names the entry, the others get the header")
    func ruledGrid() throws {
        let built = grid(columns: [100, 200, 260], rows: [["RÜSTUNGEN", "PREIS"], ["Kettenpanzer", "10GM"], ["Lederpanzer", "4GM"], ["Robe", "1GM"]])
        let drafts = TablePdfRuledGridFinder.drafts(on: page(built.words, shapes: built.shapes))
        let draft = try #require(drafts.first)
        #expect(drafts.count == 1)
        #expect(draft.title == "RÜSTUNGEN")
        #expect(draft.entries == [
            PdfListEntry(name: "Kettenpanzer", content: "Preis: 10GM"),
            PdfListEntry(name: "Lederpanzer", content: "Preis: 4GM"),
            PdfListEntry(name: "Robe", content: "Preis: 1GM"),
        ])
    }

    @Test("A column without a header text stands in the text as it is")
    func columnWithoutHeader() throws {
        let built = grid(columns: [100, 200, 230, 290], rows: [["BELEUCHTUNG", "", "PREIS"], ["Fackel", "D", "1KM"], ["Laterne", "K", "5GM"], ["Kerze", "D", "1KM"]])
        let draft = try #require(TablePdfRuledGridFinder.drafts(on: page(built.words, shapes: built.shapes)).first)
        #expect(draft.entries.first == PdfListEntry(name: "Fackel", content: "D, Preis: 1KM"))
    }

    @Test("A header bar in the middle of a grid starts another list")
    func secondHeader() throws {
        let built = grid(columns: [100, 200, 260], rows: [
            ["SPEISEN", "PREIS"], ["Brot", "1KM"], ["Suppe", "2KM"], ["Braten", "5SM"],
            ["UNTERBRINGUNG", "PREIS"], ["Stall", "5KM"], ["Zimmer", "2SM"], ["Suite", "1GM"],
        ])
        let drafts = TablePdfRuledGridFinder.drafts(on: page(built.words, shapes: built.shapes))
        #expect(drafts.map(\.title) == ["SPEISEN", "UNTERBRINGUNG"])
        #expect(drafts.map(\.entries.count) == [3, 3])
    }

    @Test("A row of an abbreviation and its values is no header bar")
    func valueRowIsNoHeader() throws {
        let built = grid(columns: [100, 200, 260], rows: [["WERT", "KOSTEN"], ["BEW", "72"], ["SBO", "+1"], ["TP", "50"]])
        let drafts = TablePdfRuledGridFinder.drafts(on: page(built.words, shapes: built.shapes))
        #expect(drafts.map(\.title) == ["WERT"])
        #expect(drafts.first?.entries.map(\.name) == ["BEW", "SBO", "TP"])
    }

    @Test("A grid whose first column holds rolls is a dice table's, not a list")
    func rollColumnIsNoList() {
        let built = grid(columns: [100, 130, 260], rows: [["W20", "ERGEBNIS"], ["1-5", "Ratten"], ["6-10", "Wölfe"], ["11-20", "Bären"]])
        #expect(TablePdfRuledGridFinder.drafts(on: page(built.words, shapes: built.shapes)).isEmpty)
    }

    @Test("A footnote under the grid goes with the list")
    func footnote() throws {
        var built = grid(columns: [100, 200, 260], rows: [["WAFFEN", "PREIS"], ["Axt*", "6GM"], ["Dolch", "2GM"], ["Speer", "1GM"]])
        built.words += [word("*:", x: 100, y: 620), word("zerbricht", x: 118, y: 620), word("leicht", x: 160, y: 620)]
        let draft = try #require(TablePdfRuledGridFinder.drafts(on: page(built.words, shapes: built.shapes)).first)
        #expect(draft.note == "*: zerbricht leicht")
    }

    @Test("A cell without text marks the list as damaged, so the page is read again")
    func damaged() throws {
        let built = grid(columns: [100, 200, 260], rows: [["WAFFEN", "PREIS"], ["Axt", "6GM"], ["Dolch", ""], ["Speer", "1GM"]])
        let draft = try #require(TablePdfRuledGridFinder.drafts(on: page(built.words, shapes: built.shapes)).first)
        #expect(draft.isDamaged)
    }

    @Test("Rules that are no table (a few boxes, a form) give no list")
    func noTable() {
        let shapes = [CGRect(x: 100, y: 500, width: 200, height: 0), CGRect(x: 100, y: 480, width: 200, height: 0)]
        #expect(TablePdfRuledGridFinder.drafts(on: page([word("Text", x: 100, y: 490)], shapes: shapes)).isEmpty)
    }

    // MARK: - Entries

    /// A column of entries: a heading and two lines for each name.
    private func headingEntries(_ names: [String], x: CGFloat = 80, top: CGFloat = 650, label: String? = nil) -> [TablePdfWord] {
        var words: [TablePdfWord] = [word("TALENTBESCHREIBUNGEN", x: x, y: top + 60, size: 28)]
        for (index, name) in names.enumerated() {
            let y = top - CGFloat(index) * 80
            words.append(word(name, x: x, y: y, size: 24))
            if let label {
                words += [word(label, x: x, y: y - 16, bold: true), word("10GM", x: x + 40, y: y - 16)]
            }
            words += line(["Dieses", "Talent", "senkt", "die", "Zeit"], x: x, y: y - 32)
            words += line(["Pro", "Rang", "eine", "Runde"], x: x, y: y - 46)
        }
        return words
    }

    @Test("Headings larger than the text, one after the other, are the entries of a list under its title")
    func headingList() throws {
        let names = ["ADLER", "BÄR", "DACHS", "EULE", "FUCHS", "GEIER"]
        let drafts = TablePdfEntryFinder.drafts(on: [TablePdfEntryPage(words: page(headingEntries(names)), taken: [])])
        let draft = try #require(drafts.first)
        #expect(draft.title == "TALENTBESCHREIBUNGEN")
        #expect(draft.entries.map(\.name) == ["Adler", "Bär", "Dachs", "Eule", "Fuchs", "Geier"])
        #expect(draft.entries.first?.content == "Dieses Talent senkt die Zeit Pro Rang eine Runde")
    }

    @Test("Headings that go by no order are the sections of a chapter, not a list")
    func chapterIsNoList() {
        let names = ["KAMPF", "MAGIE", "ABENTEUER", "REISEN", "BEUTE", "DUNGEON"]
        #expect(TablePdfEntryFinder.drafts(on: [TablePdfEntryPage(words: page(headingEntries(names)), taken: [])]).isEmpty)
    }

    @Test("A bold word that starts every line of the book labels a value; it names no entry")
    func labelsAreText() throws {
        let names = ["ADLER", "BÄR", "DACHS", "EULE", "FUCHS", "GEIER"]
        let draft = try #require(TablePdfEntryFinder.drafts(on: [TablePdfEntryPage(words: page(headingEntries(names, label: "Preis:")), taken: [])]).first)
        #expect(draft.entries.map(\.name) == ["Adler", "Bär", "Dachs", "Eule", "Fuchs", "Geier"])
        #expect(draft.entries.allSatisfy { $0.content.contains("Preis: 10GM") })
    }

    @Test("A bold word at the start of a line, under a title, names an entry; its price stays in the text")
    func leadInList() throws {
        var words = [word("LISTE", x: 80, y: 700, size: 24), word("DER", x: 140, y: 700, size: 24), word("TRÄNKE", x: 190, y: 700, size: 24)]
        let potions = ["Abklingtrank", "Allheilungstrank", "Allsichttrank", "Berserkertrank", "Fliegentrank", "Heiltrank"]
        for (index, name) in potions.enumerated() {
            let y = 650 - CGFloat(index) * 50
            words += [word(name, x: 80, y: y, bold: true), word("(50GM)", x: 80 + CGFloat(name.count) * 5.5 + 6, y: y)]
            words += line(["Diese", "meist", "hellblauen", "Tränke"], x: 80, y: y - 13)
        }
        let draft = try #require(TablePdfEntryFinder.drafts(on: [TablePdfEntryPage(words: page(words), taken: [])]).first)
        #expect(draft.title == "LISTE DER TRÄNKE")
        #expect(draft.entries.map(\.name) == potions)
        #expect(draft.entries.first?.content.hasPrefix("(50GM)") == true)
    }

    @Test("Words inside a place a table took are not read as entries")
    func takenPlaces() {
        let names = ["ADLER", "BÄR", "DACHS", "EULE", "FUCHS", "GEIER"]
        let all = CGRect(x: 0, y: 0, width: 600, height: 800)
        #expect(TablePdfEntryFinder.drafts(on: [TablePdfEntryPage(words: page(headingEntries(names)), taken: [all])]).isEmpty)
    }

    @Test("The words of the page edge (running header, page number) are no entries")
    func pageEdge() {
        let words = headingEntries(["ADLER", "BÄR", "DACHS", "EULE", "FUCHS", "GEIER"], top: 760)
        // The first heading and the title stand in the top margin.
        let draft = TablePdfEntryFinder.drafts(on: [TablePdfEntryPage(words: page(words), taken: [])]).first
        #expect(draft?.entries.first?.name != "Adler")
    }

    // MARK: - Check

    private func draft(_ entries: [(String, String)], title: String = "RÜSTUNGEN", page: Int = 3, note: String = "") -> TablePdfListDraft {
        TablePdfListDraft(page: page, title: title, entries: entries.map { PdfListEntry(name: $0.0, content: $0.1) }, note: note, bounds: .zero)
    }

    @Test("The name of a list is written like a name and its entries are tidied")
    func validator() throws {
        let list = try #require(TablePdfListValidator.list(from: draft([("Stärke (ST):", "Wie  kräftig\nein  Charakter ist"), ("Härte", "Robust")], title: "BEMERKEN-MODIFIKATOREN")))
        #expect(list.name == "Bemerken-Modifikatoren")
        #expect(list.entries[0] == PdfListEntry(name: "Stärke (ST)", content: "Wie kräftig\nein Charakter ist"))
        #expect(list.page == 3)
        #expect(list.isClean)
    }

    @Test("An entry without text and a name used twice are reported; the entries stay")
    func issues() throws {
        let list = try #require(TablePdfListValidator.list(from: draft([("Axt", "6GM"), ("Dolch", ""), ("axt", "7GM")])))
        #expect(list.entries.count == 3)
        #expect(list.issues == [.emptyContent("Dolch"), .duplicateName("axt")])
        #expect(!list.isClean)
    }

    @Test("A title Vision read from a picture is no title")
    func junkTitle() throws {
        let list = try #require(TablePdfListValidator.list(from: draft([("a", "1"), ("b", "2")], title: "び")))
        #expect(list.name.isEmpty)
    }

    @Test("The credits, the licence and the contents of a book are no lists", arguments: ["IMPRESSUM", "Creative Commons", "Credits", "INHALTSVERZEICHNIS"])
    func frontMatter(title: String) {
        #expect(TablePdfListValidator.list(from: draft([("Autoren", "A. Imfeld"), ("Karten", "B. Stempfle")], title: title)) == nil)
    }

    @Test("A list of the roles of the people who made a book is no list, even with no title")
    func creditsWithoutTitle() {
        let credits = draft([("Autoren", "Andrea"), ("Covermotiv", "Alexander"), ("Lektorat", "Anna"), ("Layout", "Ben")], title: "")
        #expect(TablePdfListValidator.list(from: credits) == nil)
        #expect(TablePdfListValidator.list(from: draft([("Axt", "6GM"), ("Dolch", "2GM")], title: "")) != nil)
    }

    @Test("A list of stat blocks is no table: creatures and persons are Characters")
    func statBlocksAreNoList() {
        let wolf = "KÖR: 5 AGI: 7 GEI: 2 ST: 1 BE: 0 VE: 6 Beute: BW: 1A:5 GH: 6 EP: 78"
        let bear = "KÖR: 12 AGI: 4 GEI: 2 ST: 3 BE: 2 VE: 1 Beute: BW: 1B:14 GH: 7 EP: 89"
        #expect(TablePdfListValidator.list(from: draft([("Wolf", wolf), ("Bär", bear)], title: "BESTIARIUM")) == nil)
        // A list with one stat line among prices is still a list.
        #expect(TablePdfListValidator.list(from: draft([("Axt", "WB: +1, Preis: 6GM"), ("Dolch", "WB: +0, Preis: 2GM"), ("Wolf", wolf)], title: "WAFFEN")) != nil)
    }

    @Test("A list with fewer than two entries is none; the same list twice is made once")
    func fewAndTwice() {
        #expect(TablePdfListValidator.list(from: draft([("Axt", "6GM")])) == nil)
        let same = draft([("Axt", "6GM"), ("Dolch", "2GM")])
        #expect(TablePdfListValidator.lists(from: [same, same]).count == 1)
    }

    @Test("Names joined by a hyphen or a slash are cased part by part")
    func casing() {
        #expect(TablePdfNaming.cased("LP-KOSTEN") == "LP-Kosten")
        #expect(TablePdfNaming.cased("AN LAND/12H") == "An Land/12H")
        #expect(TablePdfNaming.cased("BEUTETABELLE A") == "Beutetabelle A")
        // Small capitals come out of the PDF as a mix of both cases.
        #expect(TablePdfNaming.cased("ZufaLLsEreignisse in SilbErsTein") == "Zufallsereignisse in Silberstein")
        #expect(TablePdfNaming.cased("GERüCHTE") == "Gerüchte")
        #expect(TablePdfNaming.cased("Reisen in Barcamar") == "Reisen in Barcamar")
    }
}
