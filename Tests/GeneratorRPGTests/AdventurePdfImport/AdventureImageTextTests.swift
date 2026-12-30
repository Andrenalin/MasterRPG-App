// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing

@testable import GeneratorRPG

/// Text the PDF has no text layer for: the decisions are pure functions of what Vision read.
@Suite("Adventure PDF image text")
struct AdventureImageTextTests {
    private let size = CGSize(width: 595, height: 842)
    /// Vision measures the body text 10.5 pt high.
    private let bodyHeight: CGFloat = 10.5

    private func recognized(_ text: String, height: CGFloat, y: CGFloat = 500, confidence: Float = 1) -> AdventureImageText.Recognized {
        AdventureImageText.Recognized(text: text, bounds: CGRect(x: 50, y: y, width: 200, height: height), confidence: confidence)
    }

    private func isTitle(_ line: AdventureImageText.Recognized) -> Bool {
        AdventureImageText.isTitle(line, bodyHeight: bodyHeight, pageSize: size)
    }

    @Test("Capitals a little higher than the body text, or mixed case much higher, are titles")
    func heights() {
        #expect(isTitle(recognized("ERDGESCHOSS", height: 14)))
        #expect(isTitle(recognized("DER ENDKAMPF", height: 12.3)))
        #expect(!isTitle(recognized("DER ENDKAMPF", height: 10.5)))
        #expect(isTitle(recognized("Die Waffenkammer", height: 20)))
        #expect(!isTitle(recognized("Bewaffnung", height: 12.8)))
        #expect(!isTitle(recognized("Panzerung", height: 11)))
    }

    @Test("The heading of a level in the height of the body text is a title, read with a slip or not; other capitals are not")
    func levelHeading() {
        #expect(isTitle(recognized("ERSTE ETABE", height: 10.6)))
        #expect(isTitle(recognized("ERSTE ETAGE", height: 10.6)))
        #expect(!isTitle(recognized("DER ENDKAMPF", height: 10.6)))
        // A single word needs the height of any title.
        #expect(!isTitle(recognized("KELLER", height: 10.6)))
        #expect(!isTitle(recognized("ERSTE ETAGE", height: 8)))
    }

    @Test("Stat labels, numbers, the footer, low confidence and garbled text are no titles")
    func notTitles() {
        #expect(!isTitle(recognized("KÖR:", height: 14)))
        #expect(!isTitle(recognized("EP:", height: 16)))
        #expect(!isTitle(recognized("10", height: 16)))
        #expect(!isTitle(recognized("WWW.DUNGEONSLAYERS.DE", height: 15.8, y: 11)))
        #expect(!isTitle(recognized("ERDGESCHOSS", height: 14, confidence: 0.3)))
        #expect(!isTitle(recognized("Maca Betete wiRd desca Walte getroffen Der", height: 20)))
        #expect(!isTitle(recognized(Array(repeating: "WORT", count: 13).joined(separator: " "), height: 20)))
    }

    @Test("Running text read as one tall line is no title: a sentence, or a label with its text")
    func notSentences() {
        #expect(!isTitle(recognized("wisht sich die ce Ahrindipkeit somit auf Lautem X 4", height: 20)))
        #expect(!isTitle(recognized("Natürliche Waffen: Bei einem Schlagen-Patzer", height: 20)))
        // Capitals may be long ("EIN DS-ABENTEUER VON AGONIRA FÜR DIE STUFEN 1-4") and a short title may end in a colon.
        #expect(isTitle(recognized("EIN DS-ABENTEUER VON AGONIRA FÜR DIE STUFEN 1-4", height: 14)))
        #expect(isTitle(recognized("Der Pferch (A)", height: 20)))
    }

    @Test("A title with a number in front is a title")
    func numberedTitles() {
        #expect(isTitle(recognized("1. STOCK", height: 23)))
        #expect(isTitle(recognized("12 - KLIRRENDE KLINGEN", height: 14)))
    }

    @Test("A capital inside a word is the sign of text that was not read")
    func capitalInsideWord() {
        #expect(AdventureImageText.hasCapitalInsideWord("wiRd"))
        #expect(!AdventureImageText.hasCapitalInsideWord("Die Waffenkammer"))
        #expect(!AdventureImageText.hasCapitalInsideWord("ERDGESCHOSS"))
    }

    @Test("A bullet or asterisk in front of the title is not part of it")
    func cleaning() {
        #expect(AdventureImageText.cleaned("* DEFORMIERTER DRACHENWELPE") == "DEFORMIERTER DRACHENWELPE")
        #expect(AdventureImageText.cleaned("  1. STOCK ") == "1. STOCK")
    }

    @Test("Lines the text layer has are told from lines it has not, and the height of the first is the body height")
    func coverage() {
        let layer = [CGRect(x: 50, y: 600, width: 200, height: 11), CGRect(x: 50, y: 580, width: 200, height: 10)]
        let result = AdventureImageText.result(
            number: 1,
            size: size,
            recognized: [
                recognized("Text in der Ebene", height: 11, y: 600),
                recognized("Text in der Ebene", height: 10, y: 580),
                recognized("ERDGESCHOSS", height: 14, y: 700)
            ],
            layerLines: layer
        )

        #expect(result.uncovered.map(\.text) == ["ERDGESCHOSS"])
        #expect(result.coveredHeights == [11, 10])
        #expect(AdventureImageText.bodyHeight(of: [result]) == 11)
    }

    @Test("Without lines in the text layer the body height is the median of what was found")
    func bodyHeightWithoutLayer() {
        let result = AdventureImageText.PageResult(
            number: 1,
            size: size,
            uncovered: [recognized("a", height: 10), recognized("b", height: 11), recognized("c", height: 30)],
            coveredHeights: []
        )
        #expect(AdventureImageText.bodyHeight(of: [result]) == 11)
        #expect(AdventureImageText.bodyHeight(of: []) == nil)
    }

    // MARK: - Merge

    private func bodyLines(top: CGFloat = 700) -> [AdventureLayoutLine] {
        ["Die SC betreten den Turm.", "Eine Treppe führt nach oben.", "Dort wartet ein Golem."].enumerated().map { index, text in
            AdventureLayoutLine(text: text, bounds: CGRect(x: 50, y: top - CGFloat(index) * 13 - 11, width: 200, height: 11), fontSize: 10, isBold: false, isItalic: false)
        }
    }

    @Test("A title read from the page becomes a heading and starts a section; the picture that held it is resolved")
    func merge() {
        let picture = CGRect(x: 50, y: 740, width: 200, height: 30)
        let layout = AdventurePageLayout(
            number: 1, size: size, lines: bodyLines(), pictures: [picture],
            rawText: "Die SC betreten den Turm.\nEine Treppe führt nach oben.\nDort wartet ein Golem."
        )
        let result = AdventureImageText.PageResult(
            number: 1,
            size: size,
            uncovered: [AdventureImageText.Recognized(text: "ERDGESCHOSS", bounds: CGRect(x: 55, y: 745, width: 150, height: 16), confidence: 1)],
            coveredHeights: [11, 11, 11]
        )

        let merged = AdventureImageText.merged([layout], with: [result], bodyFontSize: 10)

        #expect(merged.titleCount == 1)
        #expect(merged.layouts[0].pictures.isEmpty)
        let text = AdventurePdfText.text(from: merged.layouts)
        #expect(text.sections.map(\.title) == ["ERDGESCHOSS"])
        #expect(text.sections[0].content == "Die SC betreten den Turm. Eine Treppe führt nach oben. Dort wartet ein Golem.")
        // The title is not content of the PDF's own text: nothing is reported lost.
        #expect(text.report.isUsable)
        #expect(!text.report.issues.contains(.pictureTitles))
    }

    // MARK: - Body text

    private func isText(_ line: AdventureImageText.Recognized, known: String = "") -> Bool {
        AdventureImageText.isText(line, pageSize: size, knownLetters: known)
    }

    @Test("A name on a picture is a label even when the text of the page has the same words; elsewhere it is a repeat")
    func nameOnPicture() {
        let line = recognized("von Crimlak", height: 10)
        let known = AdventureImageText.foldedLetters("Gruft von Crimlak am Friedhof")
        #expect(!AdventureImageText.isText(line, pageSize: size, knownLetters: known))
        #expect(AdventureImageText.isText(line, pageSize: size, knownLetters: known, pictures: [CGRect(x: 0, y: 450, width: 300, height: 100)]))
        #expect(!AdventureImageText.isText(line, pageSize: size, knownLetters: known, pictures: [CGRect(x: 0, y: 0, width: 300, height: 100)]))
        #expect(AdventureImageText.trimmedOrnaments("@Friedhof»") == "Friedhof")
        #expect(AdventureImageText.trimmedOrnaments("¿Friedhof") == "Friedhof")
        #expect(AdventureImageText.trimmedOrnaments("B12") == "B12")
        // The colon of a field name and the brackets of a value stay.
        #expect(AdventureImageText.trimmedOrnaments("KÖR:") == "KÖR:")
        #expect(AdventureImageText.trimmedOrnaments("(SW 20)") == "(SW 20)")
    }

    @Test("Readable lines are body text, also short ones; a lone digit needs a sure reading")
    func bodyText() {
        #expect(isText(recognized("Anfällig: Erhält doppelten Schaden durch Erd-, Fels und Steinangriffe.", height: 10)))
        #expect(isText(recognized("KÖR: 5", height: 10)))
        #expect(isText(recognized("GH:", height: 10)))
        #expect(isText(recognized("5", height: 10, confidence: 1)))
        #expect(!isText(recognized("5", height: 10, confidence: 0.6)))
        #expect(!isText(recognized("a", height: 10)))
        #expect(!isText(recognized("-", height: 10)))
        // The footer holds page numbers and web addresses; a line of words there (a cover's last line) is text.
        #expect(!isText(recognized("12", height: 10, y: 11)))
        #expect(!isText(recognized("WWW.DUNGEONSLAYERS.DE", height: 10, y: 11)))
        #expect(!isText(recognized("WWW.DUNEEOHSLAYERS.DE", height: 10, y: 11)))
        #expect(isText(recognized("- DISKURSREGELN • WÜSTENENCOUNTER UND -ZUFALLSBEGEGNUNGEN", height: 10, y: 11)))
        #expect(!isText(recognized("Schlechter Text", height: 10, confidence: 0.3)))
    }

    @Test("A line the page's own text has is not added a second time")
    func duplicate() {
        let known = AdventureImageText.foldedLetters("Die SC betreten den Turm.\nEine Treppe führt nach oben.")
        #expect(!isText(recognized("Eine Treppe führt nach oben.", height: 10), known: known))
        #expect(isText(recognized("Dort wartet ein Golem.", height: 10), known: known))
        // Short lines are no evidence of a duplicate.
        #expect(isText(recognized("Turm", height: 10), known: known))
    }

    @Test("Body text lines are added next to the page's text, in body size, and read in column order")
    func mergeBodyText() {
        let layout = AdventurePageLayout(
            number: 1, size: size, lines: bodyLines(), pictures: [],
            rawText: "Die SC betreten den Turm.\nEine Treppe führt nach oben.\nDort wartet ein Golem."
        )
        let result = AdventureImageText.PageResult(
            number: 1,
            size: size,
            uncovered: [
                AdventureImageText.Recognized(text: "Bewaffnung Luftstoß (WB+12-1/2m)", bounds: CGRect(x: 50, y: 600, width: 200, height: 11), confidence: 1),
                AdventureImageText.Recognized(text: "Panzerung Keine feste Gestalt (PA+8)", bounds: CGRect(x: 50, y: 587, width: 200, height: 11), confidence: 1),
                AdventureImageText.Recognized(text: "www.dungeonslayers.de", bounds: CGRect(x: 50, y: 11, width: 200, height: 11), confidence: 1)
            ],
            coveredHeights: [11, 11, 11]
        )

        let merged = AdventureImageText.merged([layout], with: [result], bodyFontSize: 10)

        #expect(merged.titleCount == 0)
        #expect(merged.textLineCount == 2)
        #expect(merged.layouts[0].lines.suffix(2).allSatisfy { $0.fontSize == 10 && !$0.isBold })
        let text = AdventurePdfText.text(from: merged.layouts)
        #expect(text.sections.count == 1)
        #expect(text.sections[0].content.contains("Luftstoß"))
        #expect(text.sections[0].content.contains("Keine feste Gestalt"))
        #expect(!text.sections[0].content.contains("www"))
        #expect(text.report.isUsable)
    }

    @Test("A word that Vision read apart is one again when the text layer has it")
    func rejoinedWords() {
        let known = AdventureImageText.knownWords("Zwei Luftelementardiener warten im Arbeitszimmer des Sturmrufers.")

        #expect(AdventureImageText.rejoined("LUFTE LEMENTARDIENER", knownWords: known) == "LUFTELEMENTARDIENER")
        #expect(AdventureImageText.rejoined("Das Arbeits zimmer", knownWords: known) == "Das Arbeitszimmer")
        #expect(AdventureImageText.rejoined("DER TURM DES STURMRUFERS", knownWords: known) == "DER TURM DES STURMRUFERS")
        #expect(AdventureImageText.rejoined("KÖR: 5 AGI: 5", knownWords: known) == "KÖR: 5 AGI: 5")
    }

    @Test("A display line read again keeps its place and height, reaches as far as the new reading, and a worse reading is dropped")
    func rereadDisplayLine() {
        typealias Recognized = AdventureImageText.Recognized
        let cut = Recognized(text: "ERSTER STOCK - GASTEC", bounds: CGRect(x: 218, y: 522, width: 104, height: 16), confidence: 1)
        let whole = Recognized(text: "ERSTER STOCK - GÄSTEQUARTIERE", bounds: CGRect(x: 219, y: 524, width: 145, height: 12), confidence: 1)

        let better = AdventureImageText.betterReading(of: cut, from: whole, knownWords: [])
        #expect(better.text == "ERSTER STOCK - GÄSTEQUARTIERE")
        #expect(better.bounds.height == 16)
        #expect(better.bounds.minX == 218)
        #expect(better.bounds.maxX == 364)
        // Fewer known words, much shorter, or unsure: the first reading stays.
        let known: Set<String> = ["erster", "stock"]
        let worse = Recognized(text: "FRSTFR STOGK", bounds: whole.bounds, confidence: 1)
        #expect(AdventureImageText.betterReading(of: cut, from: worse, knownWords: known) == cut)
        let unsure = Recognized(text: whole.text, bounds: whole.bounds, confidence: 0.3)
        #expect(AdventureImageText.betterReading(of: cut, from: unsure, knownWords: []) == cut)
        // The same letters with a lost diacritic come back; another slip in the same length does not.
        let page = Recognized(text: "ZWEITER STOCK - MAGIERGEMACHER", bounds: CGRect(x: 218, y: 207, width: 154, height: 14), confidence: 1)
        let umlaut = Recognized(text: "ZWEITER STOCK - MAGIERGEMÄCHER", bounds: page.bounds, confidence: 1)
        #expect(AdventureImageText.betterReading(of: page, from: umlaut, knownWords: []).text == umlaut.text)
        let hinter = Recognized(text: "HINTERGRUND", bounds: CGRect(x: 61, y: 489, width: 56, height: 14), confidence: 1)
        let slip = Recognized(text: "MINTERGRUND", bounds: hinter.bounds, confidence: 1)
        #expect(AdventureImageText.betterReading(of: hinter, from: slip, knownWords: []) == hinter)
        let elsewhere = Recognized(text: whole.text, bounds: CGRect(x: 219, y: 600, width: 145, height: 12), confidence: 1)
        #expect(AdventureImageText.betterReading(of: cut, from: elsewhere, knownWords: []) == cut)
    }

    @Test("The crop to read a display line again reaches to the right up to the next text or picture")
    func rereadArea() {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let line = CGRect(x: 218, y: 522, width: 104, height: 16)

        let free = AdventureImageText.rereadArea(for: line, page: page, obstacles: [])
        #expect(free.minX == 214)
        #expect(abs(free.maxX - 384.4) < 0.001)
        #expect(free.minY < line.minY && free.maxY > line.maxY)
        // A text line beside it stops the crop; one above or below does not.
        let beside = AdventureImageText.rereadArea(for: line, page: page, obstacles: [CGRect(x: 340, y: 520, width: 100, height: 11)])
        #expect(beside.maxX == 338)
        let below = AdventureImageText.rereadArea(for: line, page: page, obstacles: [CGRect(x: 340, y: 480, width: 100, height: 11)])
        #expect(abs(below.maxX - free.maxX) < 0.001)
        // The page edge.
        let edge = AdventureImageText.rereadArea(for: CGRect(x: 500, y: 522, width: 90, height: 16), page: page, obstacles: [])
        #expect(edge.maxX == 595)
    }

    @Test("The pieces of a display line on its row are put together from left to right")
    func joinedRow() {
        typealias Recognized = AdventureImageText.Recognized
        let row = CGRect(x: 218, y: 522, width: 104, height: 16)
        let lines = [
            Recognized(text: "QUARTIERE", bounds: CGRect(x: 280, y: 524, width: 60, height: 12), confidence: 0.9),
            Recognized(text: "ERSTER STOCK - GÄSTE", bounds: CGRect(x: 219, y: 524, width: 60, height: 12), confidence: 1),
            Recognized(text: "Zeile darunter", bounds: CGRect(x: 219, y: 500, width: 90, height: 12), confidence: 1)
        ]
        let joined = AdventureImageText.joinedRow(of: lines, matching: row)
        #expect(joined?.text == "ERSTER STOCK - GÄSTE QUARTIERE")
        #expect(joined?.confidence == 0.9)
        #expect(AdventureImageText.joinedRow(of: [], matching: row) == nil)
    }

    @Test("A stat label without a value is found, and a value is a number or the letter old-style figures make of one")
    func statValues() {
        #expect(AdventureImageText.endsWithDanglingLabel("ST: 2 BE:"))
        #expect(AdventureImageText.endsWithDanglingLabel("AU:"))
        #expect(!AdventureImageText.endsWithDanglingLabel("AU: 0"))
        #expect(!AdventureImageText.endsWithDanglingLabel("Anfällig:"))
        #expect(!AdventureImageText.endsWithDanglingLabel("Er sagt:"))

        #expect(AdventureImageText.statValue(from: "o") == "0")
        #expect(AdventureImageText.statValue(from: "O") == "0")
        #expect(AdventureImageText.statValue(from: "l") == "1")
        #expect(AdventureImageText.statValue(from: " 15 ") == "15")
        #expect(AdventureImageText.statValue(from: "3,5") == "3.5")
        #expect(AdventureImageText.statValue(from: "53") == "53")
        #expect(AdventureImageText.statValue(from: "kl") == nil)
        #expect(AdventureImageText.statValue(from: "GE:") == nil)
        #expect(AdventureImageText.statValue(from: "1.2.3") == nil)
        #expect(AdventureImageText.statValue(from: "") == nil)

        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let label = CGRect(x: 343, y: 748, width: 102, height: 9)
        // Room to the right, up to the next line of the row; none when the next line is right there.
        let free = AdventureImageText.valueArea(after: label, others: [], page: page)
        #expect(free?.minX == 444)
        #expect(free.map { abs($0.maxX - 485) < 0.001 } == true)
        let limited = AdventureImageText.valueArea(after: label, others: [CGRect(x: 460, y: 748, width: 39, height: 8)], page: page)
        #expect(limited?.maxX == 460)
        #expect(AdventureImageText.valueArea(after: label, others: [CGRect(x: 448, y: 748, width: 39, height: 8)], page: page) == nil)
        // A line above or below does not limit it.
        #expect(AdventureImageText.valueArea(after: label, others: [CGRect(x: 448, y: 700, width: 39, height: 8)], page: page)?.maxX == 485)
    }

    @Test("The value after a stat label that Vision read as a letter is written as the number")
    func statFigures() {
        #expect(AdventureImageText.withStatFigures("ST: 2 BE: o VE: 2") == "ST: 2 BE: 0 VE: 2")
        #expect(AdventureImageText.withStatFigures("AU: O") == "AU: 0")
        #expect(AdventureImageText.withStatFigures("GH: l GK: kl EP: 53") == "GH: 1 GK: kl EP: 53")
        // A letter that is a word of a sentence stays, and so does one after something that is no label.
        #expect(AdventureImageText.withStatFigures("Er sagt: o weh") == "Er sagt: o weh")
        #expect(AdventureImageText.withStatFigures("ein o und ein l") == "ein o und ein l")
        #expect(AdventureImageText.withStatFigures("BE: oo") == "BE: oo")
    }

    @Test("A label of a stat block that Vision misread is written as the label, a word of the book and a short word without colon stay")
    func mendedStatBlockLabels() {
        let known: Set<String> = ["bewachung"]
        #expect(AdventureStatBlockLabelMender.mended("Bewatinung Keine", knownWords: known) == "Bewaffnung Keine")
        #expect(AdventureStatBlockLabelMender.mended("BEWATINUNG", knownWords: known) == "BEWAFFNUNG")
        #expect(AdventureStatBlockLabelMender.mended("Beuta: 2 Gold", knownWords: known) == "Beute: 2 Gold")
        #expect(AdventureStatBlockLabelMender.mended("Bewaffnung Panzerung", knownWords: known) == "Bewaffnung Panzerung")
        // A word of the book is right, and a short word is no label without a colon.
        #expect(AdventureStatBlockLabelMender.mended("Bewachung", knownWords: known) == "Bewachung")
        #expect(AdventureStatBlockLabelMender.mended("Beuta", knownWords: known) == "Beuta")
        #expect(AdventureStatBlockLabelMender.mended("Zaubern Heute", knownWords: known) == "Zaubern Heute")
    }

    @Test("A word Vision misread in one letter is written as the text layer has it, in Vision's case")
    func mendedWords() {
        let vocabulary = AdventureOcrVocabulary("Im Dachgeschoss wartet ein Drachenwelpe. Die erste Etage ist leer. Eine Bande an Land, ein Lande-Platz.")

        #expect(AdventureImageText.mended("DAGHGESCHOSS", vocabulary: vocabulary) == "DACHGESCHOSS")
        #expect(AdventureImageText.mended("Deformierter Draghenwelpe,", vocabulary: vocabulary) == "Deformierter Drachenwelpe,")
        #expect(AdventureImageText.mended("ERSTE ETABE", vocabulary: vocabulary) == "ERSTE ETAGE")
        #expect(AdventureImageText.mended("Dachgeschoss", vocabulary: vocabulary) == "Dachgeschoss")
        // "Mande" could be "Bande" or "Lande": it stays.
        #expect(AdventureImageText.mended("Mande", vocabulary: vocabulary) == "Mande")
        // Another ending is another form of the word, no misreading.
        let forms = AdventureOcrVocabulary("Der deformierten Drachenwelpe.")
        #expect(AdventureImageText.mended("DEFORMIERTER", vocabulary: forms) == "DEFORMIERTER")
    }

    /// A mask per letter of a word is kept: unbounded, this one would be 10 GB.
    @Test("A run of thousands of letters is left out of the vocabulary", .timeLimit(.minutes(1)))
    func longRunOfLetters() {
        let run = String(repeating: "a", count: 100_000)
        let vocabulary = AdventureOcrVocabulary("Im Dachgeschoss \(run) wartet ein Drachenwelpe.")
        #expect(AdventureImageText.mended("DAGHGESCHOSS", vocabulary: vocabulary) == "DACHGESCHOSS")
        #expect(vocabulary.correction(of: run + "b") == nil)
    }

    @Test("A lost umlaut and a letter too many are mended; a word the text layer has stays, and so does another form of a word")
    func mendedUmlautAndExtraLetter() {
        let vocabulary = AdventureOcrVocabulary("Die Übersichtskarte zeigt das Zwergenviertel Kohlesenke. Die Taverne, die Mutter und die Mütter.")
        #expect(AdventureImageText.mended("Ubersichtskarte Barcamar", vocabulary: vocabulary) == "Übersichtskarte Barcamar")
        #expect(AdventureImageText.mended("UBERSICHTSKARTE", vocabulary: vocabulary) == "ÜBERSICHTSKARTE")
        #expect(AdventureImageText.mended("Zwergenviertel Kohllesenke", vocabulary: vocabulary) == "Zwergenviertel Kohlesenke")
        // "Mutter" is in the text layer as it is, whatever "Mütter" folds to.
        #expect(AdventureImageText.mended("Mutter", vocabulary: vocabulary) == "Mutter")
        #expect(AdventureImageText.mended("Tavernen", vocabulary: vocabulary) == "Tavernen")
    }

    @Test("A row in capitals of three words or more is a title, a stat block header or a row of values is not")
    func capitalRows() {
        #expect(AdventureImageText.isCapitalRow("MOD. ERKENNTNISSE AUS DEN UNTERLAGEN"))
        #expect(!AdventureImageText.isCapitalRow("BEWAFFNUNG PANZERUNG"))
        #expect(!AdventureImageText.isCapitalRow("KÖR: 5 AGI: 5 GEI: 2"))
        #expect(!AdventureImageText.isCapitalRow("Die SC betreten den Turm"))
    }

    @Test("Cells that Vision reads one by one are put into rows")
    func cellsIntoRows() {
        let layout = AdventurePageLayout(number: 1, size: size, lines: bodyLines(), pictures: [], rawText: "Die SC betreten den Turm.")
        let xs: [CGFloat] = [330, 380, 410, 455, 490, 530]
        let top = ["KÖR:", "5", "AGI:", "5", "GEI:", "2"]
        let bottom = ["ST:", "1", "BE:", "1", "VE:", "1"]
        var cells: [AdventureImageText.Recognized] = []
        for index in xs.indices {
            let width = CGFloat(top[index].count) * 6
            cells.append(AdventureImageText.Recognized(text: top[index], bounds: CGRect(x: xs[index], y: 520, width: width, height: 11), confidence: 1))
            let lowerWidth = CGFloat(bottom[index].count) * 6
            cells.append(AdventureImageText.Recognized(text: bottom[index], bounds: CGRect(x: xs[index], y: 503, width: lowerWidth, height: 11), confidence: 1))
        }
        let result = AdventureImageText.PageResult(number: 1, size: size, uncovered: cells, coveredHeights: [11, 11, 11])

        let merged = AdventureImageText.merged([layout], with: [result], bodyFontSize: 10)
        let lines: [String] = merged.layouts[0].lines.map { $0.text }

        #expect(lines.contains("KÖR: 5 AGI: 5 GEI: 2"))
        #expect(lines.contains("ST: 1 BE: 1 VE: 1"))
    }

    @Test("A picture that no title was read from stays reported")
    func unresolvedPicture() {
        let picture = CGRect(x: 50, y: 740, width: 200, height: 30)
        let layout = AdventurePageLayout(number: 1, size: size, lines: bodyLines(), pictures: [picture], rawText: "x")
        let result = AdventureImageText.PageResult(number: 1, size: size, uncovered: [], coveredHeights: [11])

        let merged = AdventureImageText.merged([layout], with: [result], bodyFontSize: 10)

        #expect(merged.titleCount == 0)
        #expect(merged.layouts[0].pictures == [picture])
    }

    @Test("Nothing is added when no body height is known")
    func noBodyHeight() {
        let layout = AdventurePageLayout(number: 1, size: size, lines: bodyLines(), pictures: [], rawText: "x")
        let merged = AdventureImageText.merged([layout], with: [], bodyFontSize: 10)
        #expect(merged.titleCount == 0)
        #expect(merged.layouts == [layout])
    }

    @Test("Pictures and boxes of a fair size are read on their own, one inside another with it")
    func regions() {
        let statBlock = CGRect(x: 320, y: 141, width: 234, height: 421)
        let map = CGRect(x: 320, y: 575, width: 232, height: 233)
        let icon = CGRect(x: 397, y: 204, width: 23, height: 23)
        let background = CGRect(x: 0, y: 0, width: 595, height: 842)
        let boxInStatBlock = CGRect(x: 330, y: 200, width: 200, height: 100)
        var layout = AdventurePageLayout(number: 1, size: size, lines: [], pictures: [], rawText: "")
        layout.images = [icon, map, statBlock, background]
        layout.boxes = [boxInStatBlock]

        #expect(AdventureImageText.regions(of: layout) == [statBlock, map])
    }

    @Test("Lines read from a region take the place of the whole page's lines there")
    func replacedInRegion() {
        let region = CGRect(x: 40, y: 100, width: 250, height: 400)
        let page = [recognized("Der Turm steht.", height: 11, y: 600), recognized("temerare aumenring", height: 8, y: 300)]
        let regionLines = [recognized("Elementare Aufzehrung", height: 8, y: 300)]

        let lines = AdventureImageText.replaced(page, in: region, with: regionLines)

        #expect(lines.map(\.text) == ["Der Turm steht.", "Elementare Aufzehrung"])
    }

    @Test("The page's reading of a line stays when the text layer knows more of its words")
    func pageReadingStays() {
        let region = CGRect(x: 40, y: 100, width: 250, height: 400)
        let known = AdventureImageText.knownWords("In der ersten Etage wartet die Elementare Aufzehrung.", minimumLetters: 4)
        let page = [recognized("ERSTE ETAGE", height: 20, y: 400), recognized("temerare aumenring", height: 8, y: 300)]
        let regionLines = [recognized("ERSTE ETABE", height: 20, y: 400), recognized("Elementare Aufzehrung", height: 8, y: 300)]

        let lines = AdventureImageText.replaced(page, in: region, with: regionLines, knownWords: known)

        #expect(lines.map(\.text) == ["ERSTE ETAGE", "Elementare Aufzehrung"])
    }
}
