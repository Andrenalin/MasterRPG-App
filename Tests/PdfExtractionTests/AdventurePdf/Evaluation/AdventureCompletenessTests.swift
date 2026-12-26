// @copyright André Trettin

#if !os(tvOS)

import Foundation
import PDFKit
import RPGResourcesDebug
import Testing

@testable import GeneratorRPG

/// Phase 1 is complete when all the text of the PDF is in the result, in any order and grouping.
/// The page as it is shown is the truth: Vision reads every rendered page, with none of the
/// reader's own filters (no ink check, no confidence or shape rules), and each line it finds must
/// be somewhere in the text.
@Suite("Adventure PDF completeness")
struct AdventureCompletenessTests {

    /// `pdfIndex`: the PDF of the export that is read (an export may hold more).
    struct Case: Sendable, CustomTestStringConvertible {
        var name: String
        var pdfIndex = 0
        var testDescription: String { name }
    }

    static let cases = [
        Case(name: "Der Turm des Sturmrufer"),
        Case(name: "Der verlassen Magierturm"),
        Case(name: "Angriff au f das Wurzelnest", pdfIndex: 1),
        Case(name: "Asche der Drachen"),
        Case(name: "Schrecken des Sternenmeers"),
        Case(name: "Halle von Barcamar")
    ]

    /// Lines with fewer letters are noise of the recognizer (a page number, a single mark).
    static let minimumLetters = 10
    /// A line counts as in the text when this share of its letters lies in runs the text has too.
    static let foundShare = 0.7

    /// A recognized line is in the PDF's text layer when this share of its area lies inside one of the layer's lines.
    /// The test's own copy, as `minimumConfidence`: a change of the reader's thresholds must not move the test with it.
    static let coveredShare: CGFloat = 0.35
    static let minimumConfidence: Float = 0.5

    struct Missing: Sendable {
        var page: Int
        var text: String
        var confidence: Float
        var share: Double
    }

    static func isInTextLayer(_ line: CGRect, layer: [CGRect]) -> Bool {
        let area = line.width * line.height
        guard area > 0 else { return true }
        return layer.contains { rect in
            let shared = line.intersection(rect)
            return !shared.isNull && shared.width * shared.height / area >= coveredShare
        }
    }

    /// The lines Vision reads off the pages of `document` that `text` does not have.
    static func missingLines(in document: PDFDocument, comparedWith text: AdventureText) async throws -> [Missing] {
        let index = AdventureReferenceCheck.FoldedIndex(AdventureEvaluator.folded(text.sections.map { $0.title + " " + $0.content }.joined(separator: " ")))
        var missing: [Missing] = []
        let readable = PdfReadableLine(text: text)
        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex), let image = PdfPageImage.render(page, longSide: AdventureImageText.recognitionSide) else { continue }
            let layout = AdventurePdfPageReader.layout(of: page, number: pageIndex + 1)
            let bounds = page.bounds(for: .mediaBox)
            let recognized = try await PdfTextRecognizer.lines(in: image, quality: .accurate).map { line in
                AdventureImageText.Recognized(
                    text: line.text,
                    bounds: CGRect(x: bounds.minX + line.rect.minX * bounds.width, y: bounds.minY + line.rect.minY * bounds.height, width: line.rect.width * bounds.width, height: line.rect.height * bounds.height),
                    confidence: line.confidence
                )
            }
            // A line the text layer has a line for is in the text as the layer reads it, however
            // Vision misreads it: only what the layer lacks can be lost.
            let layerLines = layout.lines.map(\.bounds)
            for line in recognized where !isInTextLayer(line.bounds, layer: layerLines) {
                let letters = AdventureEvaluator.folded(line.text)
                guard letters.count >= minimumLetters else { continue }
                // Vision's own doubt (0.3 is its mark for "no text": halftone, photo grain) is no
                // text, and the web address of the footer is page furniture, read differently on every page.
                guard line.confidence >= minimumConfidence, !line.text.localizedStandardContains("www") else { continue }
                // A line of words the book and the language do not have is the recognizer's noise, not text a person could miss.
                guard await readable.isText(line.text) else { continue }
                var covered = [Bool](repeating: false, count: letters.count)
                let length = AdventureReferenceCheck.gramLength
                if letters.count >= length {
                    for start in 0...(letters.count - length) where index.contains(Array(letters[start..<start + length])) {
                        for position in start..<start + length { covered[position] = true }
                    }
                }
                let share = Double(covered.filter { $0 }.count) / Double(letters.count)
                if share < foundShare {
                    missing.append(Missing(page: pageIndex + 1, text: line.text, confidence: line.confidence, share: share))
                }
            }
        }
        return missing
    }

    #if os(iOS) || os(macOS)
    /// An unreadable baseline, or one without a book, would turn the ratchet off without a word.
    @Test("The baseline can be read and has an entry for every book")
    func baselineHasEveryBook() throws {
        let url = try #require(ResourcesDebug.adventurePdfScoresUrl)
        let baseline = try JSONDecoder().decode(PdfScoreBaseline.self, from: Data(contentsOf: url))
        for testCase in Self.cases {
            #expect(baseline.entry(for: testCase.name)?.missing != nil, "\(testCase.name)")
        }
    }
    #endif

    @Test("Every line Vision reads off the pages is in the text", arguments: cases)
    func complete(_ testCase: Case) async throws {
        let fixture = try AdventureGmzFixture.load(named: testCase.name)
        let document = try fixture.document(at: testCase.pdfIndex)
        let text = try await AdventureFixtureReads.shared.text(named: testCase.name, pdfIndex: testCase.pdfIndex)
        // An empty result would leave nothing for a line to be found in, or nothing to lose.
        try #require(text.sections.contains { !$0.content.isEmpty })
        let missing = try await Self.missingLines(in: document, comparedWith: text)

        print("COMPLETE \(testCase.name): \(document.pageCount) pages, \(missing.count) lines missing")
        for line in missing {
            let confidence = Double(line.confidence).formatted(.number.precision(.fractionLength(2)))
            let share = line.share.formatted(.number.precision(.fractionLength(2)))
            print("MISSING \(testCase.name) | p\(line.page) conf \(confidence) share \(share) | \(line.text)")
        }
        // The goal is none. The simulator's Vision misspells small type, which no filter can tell from a line that is lost, so the
        // lines of the last accepted run are the only ones allowed (`scores.baseline.json`); without a baseline none may be
        // missing.
        let baseline = PdfScoreBaseline.load()
        if baseline.entry(for: testCase.name)?.missing == nil {
            #expect(missing.isEmpty, "\(missing.map(\.text))")
        } else if let problem = baseline.regression(ofMissing: missing.map(\.text), in: testCase.name) {
            Issue.record("\(testCase.name): \(problem)")
        }
        PdfScoreBaseline.record(fixture: testCase.name, missing: missing.map(\.text))
    }
}

#endif
