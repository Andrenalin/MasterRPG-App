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
