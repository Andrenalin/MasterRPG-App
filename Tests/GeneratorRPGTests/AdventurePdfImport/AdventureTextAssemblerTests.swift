// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing

@testable import GeneratorRPG

@Suite("Adventure PDF text assembly")
struct AdventureTextAssemblerTests {
    private let pageSize = CGSize(width: 595, height: 842)

    /// Lines of one column, 13 pt apart (a 10 pt font), the first line's top at `top`.
    private func lines(_ texts: [String], x: CGFloat, top: CGFloat = 700, width: CGFloat = 150, size: CGFloat = 10, bold: Bool = false) -> [AdventureLayoutLine] {
        texts.enumerated().map { index, text in
            AdventureLayoutLine(text: text, bounds: CGRect(x: x, y: top - CGFloat(index) * 13 - 11, width: width, height: 11), fontSize: size, isBold: bold, isItalic: false)
        }
    }

    private func page(_ number: Int, lines: [AdventureLayoutLine], pictures: [CGRect] = [], raw: String? = nil) -> AdventurePageLayout {
        AdventurePageLayout(number: number, size: pageSize, lines: lines, pictures: pictures, rawText: raw ?? lines.map(\.text).joined(separator: "\n"))
    }

    @Test("Two columns are read column by column, broken words are joined and paragraphs follow the gaps")
    func columnsAndParagraphs() {
        let left = lines(["Die SC betreten einen großen", "Raum mit Lang-", "schwertern an der Wand."], x: 50)
            + lines(["Eine Treppe führt nach oben."], x: 50, top: 700 - 3 * 13 - 14)
        let right = lines(["Im Keller wartet ein", "Gargyle auf die SC."], x: 400)
        let result = AdventureTextAssembler.assemble([page(1, lines: right + left)])

        #expect(result.blocks.map(\.text) == [
            "Die SC betreten einen großen Raum mit Langschwertern an der Wand.",
            "Eine Treppe führt nach oben.",
            "Im Keller wartet ein Gargyle auf die SC."
        ])
        #expect(result.blocks.allSatisfy { $0.kind == .paragraph })
    }

    @Test("A larger line is a title and starts a section")
    func titles() {
        let column = lines(["Der Eingang"], x: 50, size: 16)
            + lines(["Eine Treppe führt zur Tür.", "Sie ist verschlossen."], x: 50, top: 700 - 30)
            + lines(["Das Foyer"], x: 50, top: 700 - 100, size: 16)
            + lines(["Hier stehen Rüstungen."], x: 50, top: 700 - 130)
        let text = AdventurePdfText.text(from: [page(1, lines: column)])

        #expect(text.sections.map(\.title) == ["Der Eingang", "Das Foyer"])
        #expect(text.sections[0].content == "Eine Treppe führt zur Tür. Sie ist verschlossen.")
        #expect(text.sections[1].content == "Hier stehen Rüstungen.")
    }

    @Test("A bold line that stands alone is a title, a bold line inside a paragraph is not")
    func boldLines() {
        let paragraph = lines(["Zusätzlich schweben 4 Schwärme"], x: 50)
            + lines(["fliegender Bücher (je SCW = 20)"], x: 50, top: 700 - 13, bold: true)
            + lines(["durch den Raum und greifen an."], x: 50, top: 700 - 26)
        let withTitle = lines(["Erdgeschoss"], x: 50, top: 700 - 80, bold: true)
            + lines(["Die SC stehen im Raum."], x: 50, top: 700 - 110)
        let text = AdventurePdfText.text(from: [page(1, lines: paragraph + withTitle)])

        #expect(text.sections.map(\.title) == ["", "Erdgeschoss"])
        #expect(text.sections[0].content == "Zusätzlich schweben 4 Schwärme fliegender Bücher (je SCW = 20) durch den Raum und greifen an.")
    }

    @Test("A bold title that wraps over two lines is one title; a bold lead-in that goes on in plain text is not")
    func wrappedBoldTitle() {
        let column = lines(["Die SC betreten den Gang."], x: 50)
            + lines(["6 Brunnenschacht und Hyänen-", "zwinger"], x: 50, top: 700 - 40, bold: true)
            + lines(["Beim Betreten des Raumes sind", "Gnollkrieger im Raum verteilt."], x: 50, top: 700 - 40 - 26)
        let text = AdventurePdfText.text(from: [page(1, lines: column)])

        #expect(text.sections.map(\.title) == ["", "6 Brunnenschacht und Hyänenzwinger"])
        #expect(text.sections[1].content == "Beim Betreten des Raumes sind Gnollkrieger im Raum verteilt.")

        let leadIn = lines(["Dermar Donnerfang, 1 Gnollhexer", "und 1 Gnollkrieger"], x: 50, top: 700 - 90, bold: true)
            + lines(["sich hier. Die Treppen werden blockiert."], x: 50, top: 700 - 90 - 26)
        let inParagraph = AdventurePdfText.text(from: [page(1, lines: lines(["Hier befindet sich das Lager. Es sprechen"], x: 50, top: 700 - 90 + 13) + leadIn)])
        #expect(inParagraph.sections.count == 1)
    }

    @Test("A bold title right under a large chapter title is a title too, joined with it, and not the start of the text")
    func boldTitleUnderChapterTitle() throws {
        let column = lines(["Die Zwergenhallen"], x: 50, size: 24)
            + lines(["1 Das Tor von Barcamar"], x: 50, top: 700 - 40, bold: true)
            + lines(["Der Eingang nach Barcamar besteht", "aus einem alten Turm."], x: 50, top: 700 - 40 - 13)
        let text = AdventurePdfText.text(from: [page(1, lines: column)])

        let section = try #require(text.sections.first)
        #expect(text.sections.count == 1)
        #expect(section.title == "Die Zwergenhallen – 1 Das Tor von Barcamar")
        #expect(section.content == "Der Eingang nach Barcamar besteht aus einem alten Turm.")
        // The map reader names the room by the last part of a joined title.
        #expect(AdventureMapRules.role(of: section.title) == .room(prefix: "", number: 1))
        #expect(AdventureMapRules.roomName(of: section.title) == "1 Das Tor von Barcamar")
    }

    @Test("A picture the size of a title becomes an untitled section that remembers the picture")
    func pictureTitle() {
        let picture = CGRect(x: 50, y: 660, width: 120, height: 24)
        let body = lines(["Die SC stehen im Raum."], x: 50, top: 640)
        let text = AdventurePdfText.text(from: [page(1, lines: body, pictures: [picture])])

        #expect(text.sections.count == 1)
        #expect(text.sections[0].title.isEmpty)
        #expect(text.sections[0].titlePictures == [AdventureTitlePicture(page: 1, bounds: picture)])
        #expect(text.report.issues.contains(.pictureTitles))
    }

    @Test("A paragraph cut by a column or page break is one paragraph again")
    func continuedParagraph() {
        let first = page(1, lines: lines(["Die SC öffnen die Tür und sehen", "einen langen"], x: 50))
        let second = page(2, lines: lines(["dunklen Gang, der in die Tiefe führt."], x: 50))
        let result = AdventureTextAssembler.assemble([first, second])

        #expect(result.blocks.map(\.text) == ["Die SC öffnen die Tür und sehen einen langen dunklen Gang, der in die Tiefe führt."])
        #expect(result.continuedParagraphs == 1)
    }

    @Test("Each part of a paragraph that a column or page break cut has its place, so the review marks all of it")
    func continuedParagraphKeepsEveryPlace() {
        let title = lines(["Der Eingang"], x: 50, size: 16)
        let first = page(1, lines: title + lines(["Die SC öffnen die Tür und sehen", "einen langen"], x: 50, top: 700 - 30))
        let second = page(2, lines: lines(["dunklen Gang, der in die Tiefe führt."], x: 50))
        let text = AdventurePdfText.text(from: [first, second])

        let section = text.sections[0]
        let places = section.regions.filter { !$0.isTitle }
        #expect(places.map(\.page) == [1, 2])
        // The words of the whole paragraph are in the first place; the later one is marked as a part that was joined to it.
        #expect(places.map(\.isContinuation) == [false, true])
        #expect(places.last?.text == "dunklen Gang, der in die Tiefe führt.")
        #expect(places.last?.bounds.minX == 50)
        #expect(section.lastPage == 2)
        #expect(section.content == "Die SC öffnen die Tür und sehen einen langen dunklen Gang, der in die Tiefe führt.")
    }

    @Test("Rows of values are no titles, however large or bold; titles with a number are")
    func valueRows() {
        #expect(AdventureTextAssembler.isValueRow("KÖR: 8 AGI: 6 GEI: 6"))
        #expect(AdventureTextAssembler.isValueRow("21 13 6 4 13 7"))
        #expect(AdventureTextAssembler.isValueRow("KÖR: 5 AGI:"))
        #expect(!AdventureTextAssembler.isValueRow("Achtung: Falle!"))
        #expect(!AdventureTextAssembler.isValueRow("1 - Eingang"))
        #expect(!AdventureTextAssembler.isValueRow("Ebene 2"))
        #expect(!AdventureTextAssembler.isValueRow("Kapitel 12: Der Hort"))
    }

    @Test("A word cut at its hyphen by a page break is one word again, also before a capital")
    func continuedCutWord() {
        let first = page(1, lines: lines(["Hier wartet 1 Blutechsen-"], x: 50))
        let second = page(2, lines: lines(["Zauberer auf die SC und einprü-"], x: 50))
        let third = page(3, lines: lines(["gelt wird."], x: 50))
        let result = AdventureTextAssembler.assemble([first, second, third])

        #expect(result.blocks.map(\.text) == ["Hier wartet 1 Blutechsen-Zauberer auf die SC und einprügelt wird."])
    }

    @Test("Short text on a map is the map's labels, not text of the page")
    func pictureLabels() {
        let map = CGRect(x: 200, y: 450, width: 350, height: 300)
        let labels = [("Ebene 1", CGRect(x: 450, y: 720, width: 60, height: 14)), ("1", CGRect(x: 300, y: 600, width: 8, height: 14)), ("12", CGRect(x: 400, y: 500, width: 14, height: 14))]
            .map { AdventureLayoutLine(text: $0.0, bounds: $0.1, fontSize: 18, isBold: false, isItalic: false) }
        let body = lines(["Das Untergeschoss teilt sich in drei Bereiche.", "Im Westen liegen die Quartiere."], x: 50, top: 400, width: 300)
        var layout = page(1, lines: body + labels)
        layout.images = [map]

        let text = AdventurePdfText.text(from: [layout])

        #expect(text.labels.map(\.text) == ["Ebene 1", "1", "12"])
        #expect(text.labels.allSatisfy { $0.picture == map && $0.page == 1 })
        #expect(text.sections.map(\.content) == ["Das Untergeschoss teilt sich in drei Bereiche. Im Westen liegen die Quartiere."])
        #expect(!text.report.issues.contains(.lostText))
    }

    @Test("A title set as a picture is no label of it; a level name and a one-word logo on a picture are")
    func titlePictureIsNoLabel() {
        let body = lines(["Die SC werden angeheuert, einen Turm zu durchsuchen.", "Wichtig dabei ist der Zauber Öffnen."], x: 50, top: 400, width: 300)
        let banner = CGRect(x: 138, y: 721, width: 405, height: 55)
        let logo = CGRect(x: 50, y: 700, width: 100, height: 100)
        let map = CGRect(x: 220, y: 450, width: 324, height: 250)
        let title = AdventureLayoutLine(text: "DER VERLASSENE MAGIERTURM", bounds: CGRect(x: 138, y: 729, width: 389, height: 36), fontSize: 36, isBold: true, isItalic: false)
        let word = AdventureLayoutLine(text: "DUNGEON", bounds: CGRect(x: 58, y: 763, width: 68, height: 19), fontSize: 19, isBold: true, isItalic: false)
        let level = AdventureLayoutLine(text: "ERDGESCHOSS", bounds: CGRect(x: 222, y: 664, width: 98, height: 20), fontSize: 20, isBold: true, isItalic: false)
        var layout = page(1, lines: body + [title, word, level])
        layout.images = [banner, logo, map]

        let separated = AdventurePictureLabels.separated(layout)

        #expect(separated.labels.map(\.text).sorted() == ["DUNGEON", "ERDGESCHOSS"])
        #expect(separated.lines.map(\.text).contains("DER VERLASSENE MAGIERTURM"))

        // The other short lines of a picture that holds a title are text too: they are the cover's lettering.
        let cover = CGRect(x: 234, y: 631, width: 323, height: 175)
        let lettering = [("EIN 4-SEITEN-DUNGEON", 787.0, 12.0), ("DER TURM DES", 741.0, 33.0), ("STURMRUFERS", 700.0, 40.0), ("EIN DS ABENTEUER VON AGONIRA FÜR DIE STUFEN 1-4", 636.0, 20.0)]
            .map { AdventureLayoutLine(text: $0.0, bounds: CGRect(x: 240, y: $0.1, width: 300, height: $0.2), fontSize: $0.2, isBold: true, isItalic: false) }
        var front = page(1, lines: body + lettering)
        front.images = [cover]
        #expect(AdventurePictureLabels.separated(front).labels.isEmpty)
    }

    @Test("Small value lines that cover much of a picture are a stat block; large lettering that covers as much is labels")
    func statBlockPictureIsNoLabels() {
        let picture = CGRect(x: 380, y: 300, width: 160, height: 200)
        let bodyHeight: CGFloat = 11
        let body = (0..<20).map { index in
            AdventureLayoutLine(text: "Die Söldner halten die Bevölkerung unter Kontrolle.", bounds: CGRect(x: 50, y: 700 - CGFloat(index) * 13, width: 280, height: bodyHeight), fontSize: 9, isBold: false, isItalic: false)
        }
        /// `count` cells of 40 × `height`, in rows 30 pt apart.
        func cells(_ count: Int, height: CGFloat, texts: [String]) -> [AdventureLayoutLine] {
            (0..<count).map { index in
                AdventureLayoutLine(text: texts[index % texts.count], bounds: CGRect(x: 385 + CGFloat(index % 3) * 50, y: 470 - CGFloat(index / 3) * 30, width: 40, height: height), fontSize: height, isBold: false, isItalic: false)
            }
        }
        // 18 cells of 40 × 11: 25 % of the picture, in body type.
        var small = page(1, lines: body + cells(18, height: bodyHeight, texts: ["Helm", "7"]))
        small.images = [picture]
        // 9 cells of 40 × 22: 25 % too, in type twice as high.
        var large = page(1, lines: body + cells(9, height: 2 * bodyHeight, texts: ["EBENE", "7"]))
        large.images = [picture]
        // Few small lines, but field names: a stat block.
        var fields = page(1, lines: body + cells(4, height: bodyHeight, texts: ["KÖR:", "AGI: 8", "BE; 0", "Helm"]))
        fields.images = [picture]

        #expect(AdventurePictureLabels.separated(small).labels.isEmpty)
        #expect(AdventurePictureLabels.separated(large).labels.count == 9)
        #expect(AdventurePictureLabels.separated(fields).labels.isEmpty)
    }

    @Test("A picture behind a box of text keeps the text: it is no label")
    func pictureWithParagraphs() {
        let box = lines(["Ein langer Satz in einem Kasten mit Bild dahinter.", "Und noch ein langer Satz in diesem Kasten."], x: 60, top: 700, width: 280)
        var layout = page(1, lines: box)
        layout.images = [CGRect(x: 50, y: 650, width: 300, height: 60)]

        let text = AdventurePdfText.text(from: [layout])

        #expect(text.labels.isEmpty)
        #expect(text.sections.map(\.content).joined().contains("Kasten mit Bild"))
    }

    @Test("Page numbers and lines every page repeats are left out and counted as dropped")
    func runningLines() {
        func pageWith(_ number: Int, text: String) -> AdventurePageLayout {
            let body = lines([text], x: 50)
            let header = AdventureLayoutLine(text: "Der Turm des Magiers", bounds: CGRect(x: 50, y: 815, width: 150, height: 11), fontSize: 8, isBold: false, isItalic: false)
            let footer = AdventureLayoutLine(text: "\(number)", bounds: CGRect(x: 290, y: 20, width: 10, height: 11), fontSize: 8, isBold: false, isItalic: false)
            return page(number, lines: body + [header, footer])
        }
        let result = AdventureTextAssembler.assemble([pageWith(1, text: "Erste Seite."), pageWith(2, text: "Zweite Seite."), pageWith(3, text: "Dritte Seite.")])

        #expect(result.blocks.map(\.text) == ["Erste Seite.", "Zweite Seite.", "Dritte Seite."])
        #expect(result.pages.allSatisfy { $0.droppedLetters > 0 })
        #expect(result.removedRunningLines.contains("Der Turm des Magiers"))
    }
}

@Suite("Adventure PDF text validation")
struct AdventureTextValidatorTests {
    private func counts(raw: String, lines: String, dropped: Int = 0, unreadable: Int = 0, characters: Int = 0) -> AdventurePageCounts {
        AdventurePageCounts(
            number: 1,
            rawLetters: AdventureTextCleaner.letterCounts(raw),
            lineLetters: AdventureTextCleaner.letterCounts(lines),
            droppedLetters: dropped,
            unreadableCharacters: unreadable,
            characters: characters,
            partCount: 1,
            orderAgreement: 1,
            pictureTitleCount: 0
        )
    }

    private let longText = String(repeating: "Die Abenteurer erreichen den alten Turm am Rande des Waldes. ", count: 4)

    @Test("A page whose lines have all the letters of the page text lost nothing")
    func nothingLost() {
        let report = AdventureTextValidator.pageReport(counts(raw: longText, lines: longText))

        #expect(report.recall == 1)
        #expect(report.issues.isEmpty)
    }

    @Test("Letters of the page text that no line has are lost text")
    func lostText() {
        let report = AdventureTextValidator.pageReport(counts(raw: longText + longText, lines: longText))

        #expect(report.recall < AdventureTextValidator.minimumRecall)
        #expect(report.issues.contains(.lostText))
    }

    @Test("A page with hardly any letters has no text layer, one such page does not block the document")
    func noTextLayer() {
        let page = AdventureTextValidator.pageReport(counts(raw: "\u{FFFC}\u{FFFC}", lines: ""))
        let report = AdventureTextReport(pages: [page], issues: [], language: nil, languageConfidence: 0, removedRunningLines: [], continuedParagraphs: 0, pictureTitleCount: 0)

        #expect(page.issues == [.noTextLayer])
        #expect(report.isUsable)
        #expect(report.pagesWithoutText == [1])
    }

    @Test("A page with many unreadable characters has a broken font encoding")
    func garbled() {
        let report = AdventureTextValidator.pageReport(counts(raw: longText, lines: longText, unreadable: 30, characters: 240))

        #expect(report.issues.contains(.garbledEncoding))
    }

    @Test("Paragraphs of running text that stop in mid-sentence before a new sentence are a broken flow")
    func brokenFlow() {
        func paragraph(_ text: String) -> AdventureTextBlock {
            AdventureTextBlock(kind: .paragraph, text: text, page: 1, bounds: .zero, fontSize: 10)
        }
        let good = [
            paragraph("Die Abenteurer erreichen den alten Turm am Rande des Waldes."),
            paragraph("Im Inneren erwartet sie ein finsterer Gang mit vielen Türen."),
            paragraph("Die Spieler müssen jetzt eine schwere Entscheidung treffen und handeln.")
        ]
        let mixedUp = [
            paragraph("Die Abenteurer erreichen den alten Turm am Rande des dunklen"),
            paragraph("Im Inneren erwartet sie ein finsterer Gang mit vielen Türen und"),
            paragraph("Die Spieler müssen jetzt eine schwere Entscheidung treffen und handeln.")
        ]

        #expect(AdventureTextValidator.brokenFlowPairs(of: good).isEmpty)
        #expect(AdventureTextValidator.brokenFlowPairs(of: mixedUp).count == 2)
        // A table row or a credit line is no running text.
        let table = [paragraph("ST: 5 BE: 0 VE: 0 HÄ: 4 GE 1 AU: 0"), paragraph("Streitaxt WB+3, Ini-2 Talente Einstecker I, Schnelle Reflexe")]
        #expect(AdventureTextValidator.brokenFlowPairs(of: table).isEmpty)
    }

    @Test("Words cut into single letters are found")
    func fragmentedWords() {
        let spaced = String(repeating: "D i e  A b e n t e u r e r  s t e h e n  v o r  d e m  T u r m . ", count: 6)

        #expect(AdventureTextValidator.singleLetterShare(of: spaced) > AdventureTextValidator.maximumSingleLetterShare)
        #expect(AdventureTextValidator.singleLetterShare(of: String(repeating: "Die Abenteurer stehen vor dem Turm. ", count: 12)) == 0)
    }
}
