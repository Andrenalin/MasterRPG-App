// @copyright André Trettin

#if !os(tvOS)

import Foundation
import PDFKit
import Testing

@testable import GeneratorRPG

@Suite("PDF page truth scorer")
struct PdfTruthScorerTests {
    private func text(_ regions: [(page: Int, text: String, isTitle: Bool)], labels: [(page: Int, text: String)] = []) -> AdventureText {
        let section = AdventureTextSection(
            title: "", content: "", firstPage: 1, lastPage: 1,
            regions: regions.map { AdventureTextRegion(page: $0.page, bounds: .zero, text: $0.text, isTitle: $0.isTitle) }
        )
        return AdventureText(
            sections: [section],
            report: AdventureTextReport(pages: [], issues: [], language: nil, languageConfidence: 0, removedRunningLines: [], continuedParagraphs: 0, pictureTitleCount: 0),
            labels: labels.map { AdventurePictureLabel(text: $0.text, page: $0.page, bounds: .zero, picture: .zero) }
        )
    }

    @Test("The format: pages, headings, labels, paragraphs, comments")
    func parse() {
        let truth = PdfPageTruth.parse("""
        % comment
        document: 1
        === page 1
        # Ebene 1
        Das Untergeschoss teilt sich.
        @ 15
        === page 2
        1 - Eingang Die Tore.
        """)
        #expect(truth.document == 1)
        #expect(truth.pages.map(\.number) == [1, 2])
        #expect(truth.pages[0].blocks == [.init(kind: .heading, text: "Ebene 1"), .init(kind: .paragraph, text: "Das Untergeschoss teilt sich."), .init(kind: .label, text: "15")])
    }

    @Test("Hyphens and case do not count, labels are no flow")
    func words() {
        #expect(PdfTruthScorer.words(of: "Schatten-horn, Blutechsen-Koloss: 2W20") == ["schattenhorn", "blutechsenkoloss", "2w20"])
        let truth = PdfPageTruth.parse("=== page 1\n# Ebene 1\nDer Drache Schattenhorn.\n@ 15")
        let score = PdfTruthScorer.score(text([(1, "EBENE 1", true), (1, "Der Drache Schatten-horn.", false)], labels: [(1, "15")]), against: truth)
        #expect(score.isPerfect, "\(score.summary)")
    }

    @Test("Labels are compared per page as words in any order")
    func labels() {
        let truth = PdfPageTruth.parse("=== page 1\nText.\n@ Ebene 1\n@ 1\n@ 2\n=== page 2\nMehr.")
        let right = PdfTruthScorer.score(text([(1, "Text.", false), (2, "Mehr.", false)], labels: [(1, "2"), (1, "eBene"), (1, "1"), (1, "1")]), against: truth)
        #expect(right.isPerfect, "\(right.summary)")
        let wrong = PdfTruthScorer.score(text([(1, "Text.", false), (2, "Mehr.", false)], labels: [(1, "Ebene 1"), (2, "2")]), against: truth)
        #expect(wrong.labelsMissing.map(\.text).sorted() == ["1", "2"])
        #expect(wrong.labelsExtra.map(\.page) == [2])
    }

    @Test("A map label in the flow is extra, a block in the wrong place is moved")
    func errors() {
        let truth = PdfPageTruth.parse("=== page 1\nalpha beta gamma\ndelta epsilon\nzeta eta\n@ 15")
        let score = PdfTruthScorer.score(text([(1, "alpha beta gamma 15", false), (1, "zeta eta", false), (1, "delta epsilon", false)]), against: truth)
        #expect(score.extra.map(\.text).contains("15"))
        #expect(!score.moved.isEmpty)
        #expect(!score.isPerfect)
    }

    @Test("Only words the PDF has as pixels may be misread")
    func misread() {
        let truth = PdfPageTruth.parse("=== page 1\n~# Luftelementardiener\n~ KÖR: 5 AGI: 5\nDer Turm steht.")
        let ocr = PdfTruthScorer.score(text([(1, "LUFTELEMENTARDIENER", true), (1, "KOR: 5 AGl: 5", false), (1, "Der Turm steht.", false)]), against: truth)
        #expect(ocr.isPerfect, "\(ocr.summary)")
        #expect(ocr.misread == 1)
        let layer = PdfTruthScorer.score(text([(1, "LUFTELEMENTARDIENER", true), (1, "KÖR: 5 AGI: 5", false), (1, "Der Turn steht.", false)]), against: truth)
        #expect(!layer.isPerfect)
    }

    @Test("Headings must be headings on their page")
    func headings() {
        let truth = PdfPageTruth.parse("=== page 1\n# Hintergrund\nText hier.")
        let score = PdfTruthScorer.score(text([(1, "Hintergrund", false), (1, "Text hier.", false)]), against: truth)
        #expect(score.recall == 1)
        #expect(score.headingsMissing.map(\.text) == ["hintergrund"])
    }

    @Test("The alignment is the longest common subsequence")
    func alignment() {
        let pairs = PdfTokenAlignment.pairs(["a", "b", "c", "d", "e", "b"], ["a", "c", "b", "d", "e", "x", "b"])
        #expect(pairs.count == 5)
    }
}

/// The text of every fixture compared word by word with its page truth (`<fixture>.truth.txt`).
@Suite("PDF page truth", .serialized)
struct PdfPageTruthTests {
    struct Case: Sendable, CustomTestStringConvertible {
        var name: String
        var pdfIndex = 0
        /// The goal is 100 %; the floor keeps what is reached (December 2026, iOS simulator Vision).
        var minimumScore = 0.98
        var testDescription: String { name }
    }

    /// The fixtures with a truth file. The second PDFs of Barcamar and the Wurzelnest sourcebook
    /// are not needed (user decision 2026-12-06). The two large books, Schrecken des Sternenmeers and
    /// Halle von Barcamar, have no truth file yet; add the case together with the file.
    static let cases = [
        Case(name: "Die Schrecken der Drachenfeste", minimumScore: 0.99),
        Case(name: "Der Turm des Sturmrufer"),
        // 96.1 % recall with the Vision of iOS 27.3 (99.2 % before), 95.97 % with the one of macOS 27.3. The reader
        // of commit 1b6ced5ef scores the same on iOS, so the recognizer changed, not the reader.
        Case(name: "Der verlassen Magierturm", minimumScore: 0.95),
        Case(name: "Asche der Drachen"),
        Case(name: "Angriff au f das Wurzelnest", pdfIndex: 1, minimumScore: 0.99)
    ]

    /// `TEST_RUNNER_PDF_TRUTH_DRAFT=<folder>` writes a draft of each fixture's truth there.
    static var draftFolder: String? { ProcessInfo.processInfo.environment["PDF_TRUTH_DRAFT"] }

    @Test("Draft the page truth of the fixtures", .enabled(if: draftFolder != nil))
    func draft() async throws {
        let folder = URL(fileURLWithPath: try #require(Self.draftFolder))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for testCase in Self.cases {
            let document = try AdventureGmzFixture.load(named: testCase.name).document(at: testCase.pdfIndex)
            let text = try await AdventurePdfText.read(PdfPageTextReader.ReadOnlyDocument(document: document), readsImageText: true)
            let draft = PdfPageTruth.draft(of: text, pageCount: document.pageCount, name: testCase.name, document: testCase.pdfIndex)
            try draft.write(to: folder.appending(path: "\(testCase.name).truth.txt"), atomically: true, encoding: .utf8)
        }
    }

    /// `TEST_RUNNER_PDF_TRUTH_DRAFT=<folder>` also writes `<fixture>.facts.txt`: per page the placed
    /// pictures (top-left fractions of the page, pixels) and the text-layer lines over each, to decide
    /// labels while writing the truth.
    @Test("Page facts of the fixtures", .enabled(if: draftFolder != nil))
    func facts() async throws {
        let folder = URL(fileURLWithPath: try #require(Self.draftFolder))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for testCase in Self.cases {
            let document = try AdventureGmzFixture.load(named: testCase.name).document(at: testCase.pdfIndex)
            var lines: [String] = []
            for index in 0..<document.pageCount {
                guard let page = document.page(at: index) else { continue }
                let bounds = page.bounds(for: .mediaBox)
                let layout = AdventurePdfPageReader.layout(of: page, number: index + 1)
                lines.append("=== page \(index + 1)")
                for image in PdfPageImageFinder.images(on: page, number: index + 1) {
                    let rect = image.rect
                    func share(_ value: CGFloat) -> String { Double(value).formatted(.number.precision(.fractionLength(2))) }
                    let x0 = share((rect.minX - bounds.minX) / bounds.width)
                    let y0 = share((bounds.maxY - rect.maxY) / bounds.height)
                    let x1 = share((rect.maxX - bounds.minX) / bounds.width)
                    let y1 = share((bounds.maxY - rect.minY) / bounds.height)
                    let over = layout.lines.filter { rect.insetBy(dx: -1, dy: -1).contains($0.bounds) }.map(\.text)
                    lines.append("picture \(image.pixelWidth)x\(image.pixelHeight) at \(x0),\(y0)-\(x1),\(y1): \(over.count) lines \(over.prefix(12))")
                }
            }
            try lines.joined(separator: "\n").write(to: folder.appending(path: "\(testCase.name).facts.txt"), atomically: true, encoding: .utf8)
        }
    }

    @Test("Every fixture case has its truth file", arguments: cases)
    func hasTruth(_ testCase: Case) throws {
        let truth = try #require(try PdfPageTruth.load(named: testCase.name), "no truth file for \(testCase.name)")
        #expect(!truth.pages.isEmpty)
    }

    @Test("The text is the page truth, word for word and in order", arguments: cases)
    func matchesTruth(_ testCase: Case) async throws {
        let truth = try #require(try PdfPageTruth.load(named: testCase.name), "no truth file for \(testCase.name)")
        let text = try await AdventureFixtureReads.shared.text(named: testCase.name, pdfIndex: truth.document)
        let score = PdfTruthScorer.score(text, against: truth)
        print("TRUTH \(testCase.name): \(score.summary)")
        for run in score.missing { print("TRUTH MISSING \(testCase.name) p\(run.page): \(run.text)") }
        for run in score.extra { print("TRUTH EXTRA \(testCase.name) p\(run.page): \(run.text)") }
        for run in score.headingsMissing { print("TRUTH HEADING MISSING \(testCase.name) p\(run.page): \(run.text)") }
        for run in score.headingsExtra { print("TRUTH HEADING EXTRA \(testCase.name) p\(run.page): \(run.text)") }
        for run in score.labelsMissing { print("TRUTH LABEL MISSING \(testCase.name) p\(run.page): \(run.text)") }
        for run in score.labelsExtra { print("TRUTH LABEL EXTRA \(testCase.name) p\(run.page): \(run.text)") }
        print("TRUTH \(testCase.name) is perfect: \(score.isPerfect)")
        #expect(score.recall >= testCase.minimumScore, "\(score.summary)")
        #expect(score.precision >= testCase.minimumScore, "\(score.summary)")

        // The scores of the last accepted run: lower fails, higher is told.
        let baseline = PdfScoreBaseline.load()
        if let problem = baseline.regression(of: testCase.name, recall: score.recall, precision: score.precision) {
            Issue.record("\(testCase.name): \(problem)")
        }
        if baseline.improvement(of: testCase.name, recall: score.recall, precision: score.precision) {
            print("BASELINE \(testCase.name) improved: recall \(PdfScoreBaseline.percent(score.recall)), precision \(PdfScoreBaseline.percent(score.precision))")
        }
        PdfScoreBaseline.record(fixture: testCase.name, recall: score.recall, precision: score.precision)
    }
}

#endif
