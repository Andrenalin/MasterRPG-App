// @copyright André Trettin

#if !os(tvOS)

import Foundation
import PDFKit
import Testing

@testable import GeneratorRPG

/// The text of real adventure PDFs (the `TestPdfs` folder of `RPGResourcesDebug`): multi-column
/// layouts, titles set in another font, words broken at the end of a line.
@Suite("Adventure PDF text from real PDFs")
struct AdventurePdfTextTests {
    static let adventures = [
        "Angriff auf das Wurzelnest.pdf",
        "Der Rostige Schüssel.pdf",
        "Die Räuber von Lyrkenfenn.pdf",
        "Sturmelfen.pdf",
        "Valen Coladris.pdf"
    ]

    private func text(of file: String) async throws -> AdventureText {
        let url = try #require(PdfTagFixture.bundledPdfUrl(named: file))
        let document = try #require(PDFDocument(url: url))
        // The text layer alone: the text drawn as pictures or outlines is `AdventureImageTextTests`.
        return try await AdventurePdfText.read(PdfPageTextReader.ReadOnlyDocument(document: document), readsImageText: false)
    }

    @Test("The text is usable and no page lost text", arguments: adventures)
    func isUsable(file: String) async throws {
        let text = try await text(of: file)

        #expect(text.report.isUsable, "\(file): \(text.report.blockingIssues)")
        for page in text.report.pages where !page.issues.contains(.noTextLayer) {
            #expect(page.recall >= AdventureTextValidator.minimumRecall, "\(file) page \(page.number): recall \(page.recall)")
        }
        #expect(!text.sections.isEmpty)
    }

    @Test("The text is clean: no pictures, soft hyphens, doubled spaces or line breaks inside a paragraph", arguments: adventures)
    func isClean(file: String) async throws {
        let text = try await text(of: file)
        let all = text.sections.map { $0.title + "\n" + $0.content }.joined(separator: "\n")

        #expect(!all.contains("\u{FFFC}"))
        #expect(!all.contains("\u{00AD}"))
        #expect(!all.contains("  "))
        for section in text.sections {
            #expect(!section.content.contains(/[a-zäöü]-\n[a-zäöü]/), "\(file): \(section.title)")
        }
    }

    @Test("Titles and paragraphs of a three-column adventure")
    func wurzelnest() async throws {
        let text = try await text(of: "Angriff auf das Wurzelnest.pdf")
        let titles = text.sections.map(\.title)

        #expect(titles.contains("Der Pferch (A)"))
        #expect(titles.contains("Der Tümpel (B)"))
        // "Der Pferch" is read in one piece from its own column, not mixed with the next column.
        let pferch = try #require(text.sections.first { $0.title == "Der Pferch (A)" })
        #expect(pferch.content.hasPrefix("Ein Teil der Höhle ist mit feuchtem"))
        #expect(pferch.content.contains("Reittiere festbinden kann."))
    }

    @Test("Words broken at the end of a line are joined")
    func hyphenation() async throws {
        let text = try await text(of: "Valen Coladris.pdf")
        let all = text.sections.map(\.content).joined(separator: "\n")

        #expect(all.contains("gleichnamigen"))
        #expect(!all.contains("gleichnami-"))
    }

    @Test("A numbered list entry at the foot of a page is no page number: it stays whole")
    func listEntryAtFoot() async throws {
        let text = try await text(of: "Sturmelfen.pdf")
        let all = text.sections.map(\.content).joined(separator: "\n")

        // The page has no page numbers; its name lists end at the foot of the page.
        #expect(!text.report.removedRunningLines.contains("16"))
        #expect(all.contains("16 Girduin Linuissa"))
    }
}

#endif
