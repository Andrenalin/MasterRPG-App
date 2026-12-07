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
}

#if !os(tvOS)

import PDFKit
import RPGResourcesDebug

/// The adventures of the `AbenteuerPDFextractor` fixtures: their titles are pictures (Der verlassene
/// Magierturm) or outlines (Der Turm des Sturmrufers), so the text layer has none of them.
@Suite("Adventure PDF titles of the fixtures")
struct AdventureImageTextFixtureTests {
    /// The PDF inside an export: the app's own framed file keeps it as it is.
    static func document(named name: String) throws -> PDFDocument {
        let url = try #require(ResourcesDebug.adventurePdfFixtureUrl(named: name), "fixture \(name) is not in the bundle")
        let data = try Data(contentsOf: url)
        let start = try #require(data.range(of: Data("%PDF-".utf8)), "no PDF in \(name)")
        let end = try #require(data.range(of: Data("%%EOF".utf8), options: .backwards), "PDF of \(name) has no end")
        let document = PDFDocument(data: data.subdata(in: start.lowerBound..<end.upperBound))
        return try #require(document, "PDF of \(name) cannot be opened")
    }

    private func titles(of name: String, readsImageText: Bool) async throws -> AdventureText {
        let document = try Self.document(named: name)
        return try await AdventurePdfText.read(PdfPageTextReader.ReadOnlyDocument(document: document), readsImageText: readsImageText)
    }

    /// What Vision reads differs a little between systems and versions ("ABERTEUERBEGINN",
    /// "ZWEITER STOGK"): a title is found when the start of one of the parts of a section title
    /// is at most two letters away from it.
    static func isFound(_ expected: String, in titles: [String]) -> Bool {
        titles.contains { title in
            title.components(separatedBy: " – ").contains { part in
                editDistance(Array(expected), Array(part.prefix(expected.count))) <= 2
            }
        }
    }

    static func editDistance(_ a: [Character], _ b: [Character]) -> Int {
        var previous = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var row = [i + 1]
            for (j, y) in b.enumerated() {
                row.append(min(previous[j + 1] + 1, row[j] + 1, previous[j] + (x == y ? 0 : 1)))
            }
            previous = row
        }
        return previous[b.count]
    }

    @Test("Titles that are pictures are read and most of the pictures are resolved")
    func pictureTitles() async throws {
        let without = try await titles(of: "Der verlassen Magierturm", readsImageText: false)
        #expect(without.report.pictureTitleCount > 0)
        #expect(without.sections.allSatisfy { $0.title.isEmpty })

        let text = try await titles(of: "Der verlassen Magierturm", readsImageText: true)
        let found = text.sections.map(\.title)

        #expect(text.report.imageTitleCount >= 8)
        // A title Vision misses stays a picture title (one of ten does on the simulator).
        #expect(text.report.pictureTitleCount <= without.report.pictureTitleCount / 3)
        #expect(text.report.isUsable)
        let expected = ["ERSTER STOCK", "ZWEITER STOCK", "DRITTER STOCK", "VIERTER STOCK", "FÜNFTER STOCK"]
        let missing = expected.filter { !Self.isFound($0, in: found) }
        #expect(missing.count <= 1, "missing \(missing) in \(found)")
    }

    @Test("Titles that are outlines are read")
    func outlineTitles() async throws {
        let without = try await titles(of: "Der Turm des Sturmrufer", readsImageText: false)
        #expect(without.sections.allSatisfy { $0.title.isEmpty })

        let text = try await titles(of: "Der Turm des Sturmrufer", readsImageText: true)
        let found = text.sections.map(\.title)

        #expect(text.report.imageTitleCount >= 8)
        #expect(text.report.isUsable)
        let expected = ["HINTERGRUND", "ABENTEUERBEGINN", "ERDGESCHOSS", "KELLER", "DER ENDKAMPF", "DER ABRISS"]
        let missing = expected.filter { !Self.isFound($0, in: found) }
        #expect(missing.count <= 1, "missing \(missing) in \(found)")
    }

    @Test("Text that is outlines, not only the titles, is read: the stat blocks")
    func outlineBodyText() async throws {
        let without = try await titles(of: "Der Turm des Sturmrufer", readsImageText: false)
        let text = try await titles(of: "Der Turm des Sturmrufer", readsImageText: true)
        let content = text.sections.map(\.content).joined(separator: "\n")

        #expect(text.report.imageTextLineCount >= 30)
        #expect(content.count > without.sections.map(\.content).joined().count + 500)
        #expect(text.report.isUsable)
        // Words of the stat blocks; Vision reads some of them wrong, so a few are enough.
        let words = ["Bewaffnung", "Panzerung", "Luftstoß", "Keine feste Gestalt", "doppelten Schaden", "Dunkelsicht"]
        let found = words.filter { content.localizedStandardContains($0) }
        #expect(found.count >= 3, "found only \(found)")
    }

    @Test("The fuzzy comparison finds a title with a letter wrong or a part cut off, and not another title")
    func fuzzy() {
        #expect(Self.isFound("ABENTEUERBEGINN", in: ["ABERTEUERBEGINN"]))
        #expect(Self.isFound("ERSTER STOCK", in: ["ERSTER STOCK - GASTEC"]))
        #expect(Self.isFound("DER ENDKAMPF", in: ["KELLER – DER ENDKAMPF"]))
        #expect(!Self.isFound("KELLER", in: ["DACH", "HINTERGRUND"]))
    }

    @Test("A page that needs no reading is not read: the ink outside the text layer is counted")
    func inkOfTextPage() throws {
        let document = try Self.document(named: "Der Turm des Sturmrufer")
        let page = try #require(document.page(at: 1))
        let layout = AdventurePdfPageReader.layout(of: page, number: 2)
        // The page draws its stat blocks as outlines: ink the layer does not account for.
        #expect(AdventureImageText.inkShare(of: page, outside: layout.lines.map(\.bounds)) >= AdventureImageText.minimumInkShare)
        // Everything on the page known: no ink left.
        #expect(AdventureImageText.inkShare(of: page, outside: [page.bounds(for: .mediaBox)]) == 0)
    }
}

#endif
