// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import Foundation
import Testing

@testable import GeneratorRPG

private func layerWord(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat = 20, height: CGFloat = 10, size: CGFloat = 8) -> PdfLayerWord {
    PdfLayerWord(
        text: text, rect: CGRect(x: x, y: y, width: width, height: height), continuation: nil, fontSize: size, isBold: false, isItalic: false,
        fontName: ""
    )
}

private func word(_ text: String, x: CGFloat, midY: CGFloat, width: CGFloat = 8, height: CGFloat = 8, size: CGFloat = 8) -> TablePdfWord {
    TablePdfWord(text: text, rect: CGRect(x: x, y: midY - height / 2, width: width, height: height), size: size, isBold: false)
}

@Suite("Words of a scanned page")
struct PdfScannedPageTests {
    /// A line as Vision gives it: in shares of the picture.
    private func line(_ text: String, y: CGFloat, height: CGFloat, confidence: Float = 1) -> PdfRecognizedWordLine {
        let rect = CGRect(x: 0.1, y: y, width: 0.4, height: height)
        return PdfRecognizedWordLine(words: [.init(text: text, rect: rect)], rect: rect, confidence: confidence)
    }

    @Test("Lines about as high as the body text get one size, the border of a table is no part of a word")
    func sizes() {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        let words = PdfScannedPage.words(of: [
            line("eins", y: 0.8, height: 0.010), line("|zwei", y: 0.7, height: 0.011), line("drei", y: 0.6, height: 0.012),
            line("Titel", y: 0.9, height: 0.030), line("unsicher", y: 0.5, height: 0.010, confidence: 0.1),
        ], on: bounds)
        #expect(words.map(\.text) == ["Titel", "eins", "zwei", "drei"])
        #expect(Set(words.dropFirst().map(\.fontSize)).count == 1)
        #expect(words[0].fontSize > words[1].fontSize * 2)
    }

    @Test("A badge at the end of a title bar is left out, a second title of the same size stays")
    func badges() {
        let words = [
            layerWord("DIEB", x: 250, y: 500, width: 24, height: 12, size: 13),
            layerWord("SPÄ5", x: 320, y: 500, width: 16, height: 10, size: 11),
            layerWord("EDELMANN", x: 480, y: 500, width: 55, height: 12, size: 13),
            layerWord("WACHE", x: 560, y: 500, width: 40, height: 12, size: 13),
        ]
        let kept = PdfScannedPage.withoutBadges(words, bodySize: 7, maximumGap: 100)
        #expect(kept.map(\.text) == ["DIEB", "EDELMANN", "WACHE"])
    }

    @Test("A number another reading found where this one has none is added")
    func missedNumbers() {
        let read = [layerWord("Kein", x: 100, y: 100)]
        let others = [layerWord("1", x: 40, y: 100, width: 5), layerWord("2-5", x: 105, y: 100, width: 5), layerWord("Wort", x: 10, y: 10)]
        #expect(PdfScannedPage.missedNumbers(in: others, besides: read).map(\.text) == ["1"])
    }
}

@Suite("Lines of a scanned table")
struct PdfScannedRulesTests {
    @Test("A thin dark line is traced, a filled area is none")
    func lines() {
        let width = 400, height = 200
        var pixels = [UInt8](repeating: 255, count: width * height)
        for x in 20..<380 { pixels[50 * width + x] = 0 }
        for y in 100..<180 {
            for x in 20..<380 { pixels[y * width + x] = 0 }
        }
        let lines = PdfScannedRules.lines(in: pixels, width: width, height: height, scale: 2)
        let rows = lines.filter { $0.height == 0 }
        #expect(rows.count == 1)
        #expect(rows.first?.minY == 75)
        #expect(rows.first?.minX == 10)
    }
}

@Suite("Table PDF words of a spread and of glued headers")
struct TablePdfSpreadTests {
    @Test("A landscape page with an empty gutter is read as its two pages")
    func spread() {
        let words = [word("links", x: 100, midY: 300, width: 40), word("rechts", x: 500, midY: 300, width: 40)]
        let page = TablePdfPageWords(number: 1, size: CGSize(width: 800, height: 600), words: words, shapes: [])
        #expect(page.spreadHalves().map { $0.words.map(\.text) } == [["links"], ["rechts"]])
    }

    @Test("A portrait page, one with text across its middle and one with a narrow column gap there stay whole")
    func whole() {
        func halves(_ words: [TablePdfWord], width: CGFloat = 800) -> Int {
            TablePdfPageWords(number: 1, size: CGSize(width: width, height: 600), words: words, shapes: []).spreadHalves().count
        }
        let sides = [word("links", x: 100, midY: 300, width: 40), word("rechts", x: 500, midY: 300, width: 40)]
        #expect(halves(sides, width: 600) == 1)
        #expect(halves([word("quer", x: 380, midY: 300, width: 40)]) == 1)
        #expect(halves([word("Wurf", x: 300, midY: 300, width: 95), word("Ergebnis", x: 405, midY: 300, width: 200)]) == 1)
    }

    @Test("A die glued to the label of its table is a word of its own", arguments: [
        ("2D20EB1:", ["2D20", "EB1:"]), ("3D20MAGIC", ["3D20", "MAGIC"]), ("W20", ["W20"]), ("D20+2", ["D20+2"]), ("D100s", ["D100s"]),
    ])
    func dieApart(text: String, parts: [String]) {
        #expect(TablePdfWordReader.dieApart(word(text, x: 0, midY: 10, width: 40)).map(\.text) == parts)
    }
}

@Suite("Table PDF roll columns")
struct TablePdfRollColumnTests {
    private func key(_ value: Int, midY: CGFloat, height: CGFloat = 8) -> TablePdfGridFinder.Key {
        TablePdfGridFinder.Key(range: value...value, word: word("\(value)", x: 100, midY: midY, height: height))
    }

    @Test("Rolls skipped across a wide gap start another table")
    func anotherTable() {
        let keys = [key(1, midY: 300), key(2, midY: 290), key(3, midY: 280), key(4, midY: 270), key(24, midY: 190), key(25, midY: 180)]
        #expect(TablePdfGridFinder.rollRuns(from: keys).map { $0.map(\.range.lowerBound) }.sorted { $0[0] < $1[0] } == [[1, 2, 3, 4], [24, 25]])
    }

    @Test("A page number under a column is no roll")
    func largeNumber() {
        let keys = [key(1, midY: 300), key(2, midY: 290), key(3, midY: 280), key(151, midY: 250, height: 24)]
        #expect(TablePdfGridFinder.withoutLargeNumbers(keys).map(\.range.lowerBound) == [1, 2, 3])
    }

    @Test("The first roll a reading lost is put back where a row stands without a number")
    func firstRoll() {
        let run = [key(2, midY: 186), key(3, midY: 172), key(4, midY: 158)]
        let words = [word("Kein", x: 130, midY: 200, width: 30)]
        #expect(TablePdfGridFinder.withFirstRoll(run, words: words).map(\.range.lowerBound) == [1, 2, 3, 4])
        #expect(TablePdfGridFinder.withFirstRoll(run, words: []).map(\.range.lowerBound) == [2, 3, 4])
    }

    @Test("A plus read as a division sign ends the die")
    func openRoll() {
        let last = key(17, midY: 100)
        let open = TablePdfGridFinder.openRoll(below: last, words: [word("18÷", x: 98, midY: 86, width: 12)], pitch: 14, upTo: 20)
        #expect(open?.range == 18...20)
        #expect(TablePdfGridFinder.openRoll(below: last, words: [word("19÷", x: 98, midY: 86)], pitch: 14, upTo: 20) == nil)
    }
}

@Suite("Table PDF lists by notation")
struct TablePdfNotationTests {
    @Test("Entries that repeat one bracketed notation are one list")
    func notation() {
        #expect(TablePdfEntryFinder.sharesNotation(["Akrobat (II/1LP) Flink (I/2LP)", "Handwerk (V/1LP) Jäger (III/1LP)"]))
        #expect(!TablePdfEntryFinder.sharesNotation(["Ein Satz (siehe unten).", "Noch ein Satz."]))
    }
}
#endif
