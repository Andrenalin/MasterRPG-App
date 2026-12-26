// @copyright André Trettin

#if !os(tvOS)

import Foundation
import PDFKit
import RPGResourcesDebug
import Testing

@testable import GeneratorRPG

/// The scorer itself: a measure that is wrong would make every number below meaningless.
@Suite("Adventure PDF evaluation measure")
struct AdventureEvaluatorTests {
    private func section(_ title: String, _ content: String = "", page: Int = 1) -> AdventureTextSection {
        AdventureTextSection(title: title, content: content, firstPage: page, lastPage: page)
    }

    private func text(_ sections: [AdventureTextSection]) -> AdventureText {
        AdventureText(sections: sections, report: AdventureTextReport(
            pages: [], issues: [], language: nil, languageConfidence: 0, removedRunningLines: [], continuedParagraphs: 0, pictureTitleCount: 0
        ))
    }

    private let truth = AdventureGroundTruth(
        name: "Test",
        sections: [
            AdventureExpectedSection(title: "Hintergrund", page: 1, startsWith: "Der Elementarist war ein Außenseiter"),
            AdventureExpectedSection(title: "Der Keller", page: 2, contains: ["Bewaffnung", "Panzerung"])
        ],
        sentinels: ["Er klagt lauthals sein Leid"],
        imageSentinels: ["Kann selbst in völliger Dunkelheit noch sehen"]
    )

    @Test("Titles match word by word: case, order of parts, a misread letter and extra words do not matter")
    func titleMatch() {
        #expect(AdventureEvaluator.titleMatch(expected: "Erster Stock – Gästequartiere", actual: "ERSTER STOCK - GASTEQUARTIERE").matches)
        #expect(AdventureEvaluator.titleMatch(expected: "Abenteuerbeginn", actual: "ABERTEUERBEGINN").matches)
        #expect(AdventureEvaluator.titleMatch(expected: "Dach", actual: "DACH").matches)
        let cover = AdventureEvaluator.titleMatch(expected: "Der verlassene Magierturm", actual: "VON SINTHOLOS – DUNGEON – DER VERLASSENE MAGIERTURM")
        #expect(cover.matches)
        #expect(cover.extraWords == 3)
    }

    @Test("A title is not another title: short words must be exact, all words must be there")
    func titleMismatch() {
        #expect(!AdventureEvaluator.titleMatch(expected: "Dach", actual: "DACHGESCHOSS").matches)
        #expect(!AdventureEvaluator.titleMatch(expected: "Dach", actual: "DASH").matches)
        #expect(!AdventureEvaluator.titleMatch(expected: "Erster Stock", actual: "ZWEITER STOCK").matches)
        #expect(!AdventureEvaluator.titleMatch(expected: "Erdgeschoss – Empfang", actual: "ERDGESCHOSS – DIE TURMUMGEBUNG").matches)
    }

    @Test("Approximate search finds a phrase inside longer text, with the letters that differ counted")
    func approximate() {
        let hay = AdventureEvaluator.folded("Es gibt Dunkelsicht: Kann selbst in völliger Dunkelheit noch schen. Dann")
        #expect(AdventureEvaluator.approximateDistance(of: AdventureEvaluator.folded("Kann selbst in völliger Dunkelheit noch sehen"), in: hay) == 1)
        #expect(AdventureEvaluator.approximateDistance(of: AdventureEvaluator.folded("Kann selbst"), in: hay) == 0)
        #expect(AdventureEvaluator.approximateDistance(of: AdventureEvaluator.folded("Panzerung"), in: hay) > 3)
        #expect(AdventureEvaluator.approximateDistance(of: [], in: hay) == 0)
    }

    @Test("A text that is right scores everything")
    func perfect() {
        let result = AdventureEvaluator.evaluate(text([
            section("HINTERGRUND", "Der Elementarist war ein Außenseiter und Einzelgänger. Er klagt lauthals sein Leid."),
            section("DER KELLER", "Bewaffnung Panzerung Dunkelsicht: Kann selbst in völliger Dunkelheit noch schen.", page: 2)
        ]), against: truth)

        #expect(result.titleRecall == 1)
        #expect(result.order == 1)
        #expect(result.pageAgreement == 1)
        #expect(result.contentStart == 1)
        #expect(result.phraseRecall == 1)
        #expect(result.junkShare == 0)
        #expect(result.sentinelRecall == 1)
        #expect(result.imageSentinelRecall == 1)
    }

    @Test("A text with a missing title, a wrong order, junk and lost sentences scores less")
    func faulty() {
        let result = AdventureEvaluator.evaluate(text([
            section("DER KELLER", "Bewaffnung", page: 1),
            section("ERDGESCHOSS", "Eine Karte."),
            section("HINTERGRUND", "Ein anderer Text.")
        ]), against: truth)

        #expect(result.titleRecall == 1)
        #expect(result.order == 0)
        #expect(result.pageAgreement == 0.5)
        #expect(result.contentStart == 0)
        #expect(result.phraseRecall == 0.5)
        #expect(result.unexpectedTitles == ["ERDGESCHOSS"])
        #expect(result.junkShare == 1.0 / 3)
        #expect(result.sentinelRecall == 0)
        #expect(result.imageSentinelRecall == 0)

        let missing = AdventureEvaluator.evaluate(text([section("HINTERGRUND")]), against: truth)
        #expect(missing.titleRecall == 0.5)
    }
}

/// The evaluation set: real adventures with the sections and sentences a person reads off their
/// pages. The thresholds sit a little below what the reader reaches now; a change that makes the
/// text worse fails here, and a change that makes it better should move them up.
@Suite("Adventure PDF evaluation set")
struct AdventureEvaluationTests {

    private func evaluation(of truth: AdventureGroundTruth) async throws -> AdventureEvaluation {
        let document: PDFDocument
        switch truth.source {
        case .adventureFixture:
            document = try AdventureGmzFixture.load(named: truth.name).document(at: 0)
        case .testPdf:
            // The bundle can store "Schüssel" decomposed.
            let wanted = truth.name.precomposedStringWithCanonicalMapping
            let url = try #require(ResourcesDebug.testPdfUrls.first { $0.lastPathComponent.precomposedStringWithCanonicalMapping == wanted })
            document = try #require(PDFDocument(url: url))
        }
        let text = try await AdventurePdfText.read(PdfPageTextReader.ReadOnlyDocument(document: document), readsImageText: true)
        let result = AdventureEvaluator.evaluate(text, against: truth)
        print("EVALUATION \(truth.name): \(result.summary)")
        print("EVALUATION titles: \(text.sections.map { "p\($0.firstPage) \($0.title)" })")
        return result
    }

    @Test("Der Turm des Sturmrufer: titles and stat blocks are outlines")
    func sturmrufer() async throws {
        let result = try await evaluation(of: .sturmrufer)

        #expect(result.titleRecall >= 0.85, "\(result.summary)")
        #expect(result.order >= 0.9, "\(result.summary)")
        #expect(result.pageAgreement >= 0.9, "\(result.summary)")
        #expect(result.contentStart >= 0.9, "\(result.summary)")
        #expect(result.phraseRecall >= 0.6, "\(result.summary)")
        #expect(result.junkShare <= 0.25, "\(result.summary)")
        #expect(result.sentinelRecall >= 0.9, "\(result.summary)")
        #expect(result.imageSentinelRecall >= 0.5, "\(result.summary)")
    }

    @Test("Angriff auf das Wurzelnest: titles run into the first line of their text")
    func wurzelnest() async throws {
        let result = try await evaluation(of: .wurzelnest)

        #expect(result.titleRecall >= 0.9, "\(result.summary)")
        #expect(result.order >= 0.8, "\(result.summary)")
        #expect(result.pageAgreement >= 0.9, "\(result.summary)")
        #expect(result.junkShare <= 0.2, "\(result.summary)")
        // Known faults, measured: a title that runs into its text ("EINLEITUNG Findet …") joins the
        // title before it, and a column that starts under a heading is read late. Raise these as
        // the reading order learns run-in titles.
        #expect(result.contentStart >= 0.6, "\(result.summary)")
        #expect(result.sentinelRecall >= 0.4, "\(result.summary)")
    }

    @Test("Der verlassene Magierturm: titles are pictures, three columns")
    func magierturm() async throws {
        let result = try await evaluation(of: .magierturm)

        #expect(result.titleRecall >= 0.7, "\(result.summary)")
        #expect(result.order >= 0.9, "\(result.summary)")
        // Content start and sentences were above 90 % until the Vision of iOS 27.3, which misses one title
        // picture ("Dritter Stock – Bibliothek") and with it what follows it: 7 of 8 each. The reader of commit
        // 1b6ced5ef scores the same on this system.
        #expect(result.contentStart >= 0.87, "\(result.summary)")
        #expect(result.phraseRecall >= 0.6, "\(result.summary)")
        #expect(result.junkShare <= 0.25, "\(result.summary)")
        #expect(result.sentinelRecall >= 0.87, "\(result.summary)")
        #expect(result.imageSentinelRecall >= 0.25, "\(result.summary)")
    }
}

#endif
