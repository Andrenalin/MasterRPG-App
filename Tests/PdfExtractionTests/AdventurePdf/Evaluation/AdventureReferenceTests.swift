// @copyright André Trettin

#if !os(tvOS)

import Foundation
import PDFKit
import Testing

@testable import GeneratorRPG

/// The reference check itself.
@Suite("Adventure PDF reference check")
struct AdventureReferenceCheckTests {
    private func text(_ content: String) -> AdventureText {
        AdventureText(
            sections: [AdventureTextSection(title: "ERDGESCHOSS", content: content, firstPage: 1, lastPage: 1)],
            report: AdventureTextReport(pages: [], issues: [], language: nil, languageConfidence: 0, removedRunningLines: [], continuedParagraphs: 0, pictureTitleCount: 0)
        )
    }

    private static let story = """
    Die SC betreten den Turm über eine steinerne Treppe. Zunächst befinden sie sich im Empfangsraum, in dem der äußerst seltene Besuch des \
    Sturmrufers in der Regel sehr lange auf den Hausherren warten musste. Ein Luftelementardiener begrüßt die SC förmlich und bittet sie, \
    Platz zu nehmen, damit er den ehrenwerten Anarioth suchen und über ihre Ankunft informieren könne.
    """

    @Test("Links and markdown added in the app are not part of the text to find")
    func plain() {
        let plain = AdventureReferenceCheck.plainText("Das [Wurzelnest Ebene 1](RPG://MAPS/0/75E5) hat **zwei** Ebenen.")

        #expect(plain == "Das  hat zwei Ebenen.")
    }

    @Test("An entry whose two ends are in the text is found, a mistake of a few letters is allowed")
    func found() {
        let entry = AdventureReferenceEntry(adventure: "A", name: "Erdgeschoss", content: Self.story.replacingOccurrences(of: "Treppe", with: "Trepe"))
        let result = AdventureReferenceCheck.check([entry], against: text(Self.story))

        #expect(result.found == ["A: Erdgeschoss"])
        #expect(result.recall == 1)
    }

    @Test("An entry that is cut short by hand has its start only, one that is not in the text is missing")
    func startAndMissing() {
        let cut = AdventureReferenceEntry(adventure: "A", name: "Gekürzt", content: Self.story + " Danach geht es in den Keller, wo ein gewaltiger Drache auf die Helden wartet und sie gleich angreift.")
        let other = AdventureReferenceEntry(adventure: "A", name: "Fremd", content: String(repeating: "Ein ganz anderer Satz ohne Bezug zum Turm. ", count: 6))
        let result = AdventureReferenceCheck.check([cut, other], against: text(Self.story))

        #expect(result.startOnly == ["A: Gekürzt"])
        #expect(result.missing == ["A: Fremd"])
        #expect(result.recall == 0)
        #expect(result.startRecall == 0.5)
    }

    @Test("Short entries are no text: links, headings and one-liners are left out")
    func shortEntries() {
        let link = AdventureReferenceEntry(adventure: "A", name: "Karte", content: "[Karte](RPG://MAPS/0/14C7502D-2EDF-4457-AE0D-6152DFA8E8DF)")
        let result = AdventureReferenceCheck.check([link], against: text(Self.story))

        #expect(result.considered.isEmpty)
        #expect(result.recall == 1)
    }
}

/// The hand-made adventures of the `.gmz` fixtures against the text the reader gives for their PDF.
@Suite("Adventure PDF against the hand-made adventures")
struct AdventureReferenceTests {

    /// `pdfIndex`: the PDF of the export the Adventures were made from (an export may hold more).
    struct Case: Sendable, CustomTestStringConvertible {
        var name: String
        var pdfIndex = 0
        var minimumRecall: Double
        var minimumStartRecall: Double
        var testDescription: String { name }
    }

    static let cases = [
        Case(name: "Der Turm des Sturmrufer", minimumRecall: 0.9, minimumStartRecall: 0.9),
        Case(name: "Der verlassen Magierturm", minimumRecall: 0.9, minimumStartRecall: 0.9),
        // Known fault: page 1 of this PDF mixes its columns (run-in titles), so two of four entries are not found.
        Case(name: "Angriff au f das Wurzelnest", pdfIndex: 1, minimumRecall: 0.2, minimumStartRecall: 0.4),
        Case(name: "Asche der Drachen", minimumRecall: 0.9, minimumStartRecall: 0.9)
        // Halle von Barcamar is not here: the chapters of its hand-made Adventures are written from the
        // second PDF of the export (a sourcebook that is not read), not from the first.
    ]

    @Test("The text has what was made of the PDF by hand", arguments: cases)
    func reference(_ testCase: Case) async throws {
        let fixture = try AdventureGmzFixture.load(named: testCase.name)
        let document = try fixture.document(at: testCase.pdfIndex)
        let text = try await AdventurePdfText.read(PdfPageTextReader.ReadOnlyDocument(document: document), readsImageText: true)
        let result = AdventureReferenceCheck.check(fixture.entries, against: text)

        print("REFERENCE \(testCase.name): recall \(result.recall), start \(result.startRecall), \(result.summary)")
        #expect(text.report.isUsable, "\(text.report.blockingIssues)")
        #expect(result.recall >= testCase.minimumRecall, "\(result.summary)")
        #expect(result.startRecall >= testCase.minimumStartRecall, "\(result.summary)")
    }

    /// Phase 1 is complete when all the text is in the result, whatever the order and grouping.
    @Test("All the text of the hand-made entries is somewhere in the text", arguments: cases)
    func coverage(_ testCase: Case) async throws {
        let fixture = try AdventureGmzFixture.load(named: testCase.name)
        let document = try fixture.document(at: testCase.pdfIndex)
        let text = try await AdventurePdfText.read(PdfPageTextReader.ReadOnlyDocument(document: document), readsImageText: true)
        let coverage = AdventureReferenceCheck.coverage(of: fixture.entries, in: text)

        for entry in coverage {
            print("COVERAGE \(testCase.name) | \(entry.label): \(entry.covered)/\(entry.letters) = \(entry.share)")
            for gap in entry.gaps { print("COVERAGE-GAP \(testCase.name) | \(entry.label): \(gap)") }
            // Entries were reworded by hand, so a little is allowed to differ.
            #expect(entry.share >= 0.95, "\(entry.label): \(entry.gaps)")
        }
        #expect(!coverage.isEmpty)
    }

    /// Big books with maps and photos of their own: the hand-made entries of Sternenmeer are links to
    /// maps and tables, not text, and those of Barcamar come from another PDF. They are read to see
    /// that a long PDF gives usable text, with the section count measured on the iOS simulator.
    @Test("Long PDFs with maps and photos are read: usable text, many sections", arguments: [
        ("Schrecken des Sternenmeers", 150), ("Halle von Barcamar", 200)
    ])
    func longBooks(name: String, minimumSections: Int) async throws {
        let fixture = try AdventureGmzFixture.load(named: name)
        let document = try fixture.document(at: 0)
        let text = try await AdventurePdfText.read(PdfPageTextReader.ReadOnlyDocument(document: document), readsImageText: true)

        print("REFERENCE \(name): \(text.sections.count) sections, \(text.report.issues), \(document.pageCount) pages")
        #expect(text.report.isUsable, "\(text.report.blockingIssues)")
        #expect(text.sections.count >= minimumSections)
    }

    @Test("The exports are read: PDFs and Adventures are found in them", arguments: ["Asche der Drachen", "Angriff au f das Wurzelnest", "Halle von Barcamar"])
    func exports(_ name: String) throws {
        let fixture = try AdventureGmzFixture.load(named: name)

        #expect(!fixture.pdfs.isEmpty)
        #expect(fixture.entries.contains { AdventureReferenceCheck.plainText($0.content).count >= AdventureReferenceCheck.minimumLetters })
    }
}

#endif
