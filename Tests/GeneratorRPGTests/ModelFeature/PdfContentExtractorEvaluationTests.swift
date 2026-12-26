// @copyright André Trettin

#if !os(tvOS)

import Evaluations
import Foundation
import NaturalLanguage
import PDFKit
import Testing

@testable import GeneratorRPG

/// The pages of a small PDF with headings: "Extract PDF Text" must give its text back as blocks, unchanged.
private struct PdfTextFixture {
    var pages: [String]
    var headings: [String]
    var language: NLLanguage

    static let all: [String: PdfTextFixture] = [
        "German adventure": PdfTextFixture(
            pages: ["""
            Die alte Mühle

            Am Rand des Dorfes steht die alte Mühle am Fluss. Seit dem Herbst dreht sich das Rad bei Nacht, obwohl niemand dort wohnt.

            Der Müller

            Der Müller Kaspar Stein ist vor drei Wochen verschwunden. Seine Tochter Lene bittet die Helden um Hilfe und bietet zwölf Silbertaler.
            """],
            headings: ["Die alte Mühle", "Der Müller"],
            language: .german
        ),
        "English two pages": PdfTextFixture(
            pages: [
                """
                The Sunken Chapel

                The chapel sank into the marsh two hundred years ago. Only the bell tower still rises above the black water.

                The Ferryman

                Old Harl rows travellers to the tower for two silver pieces. He never stays after sunset.
                """,
                """
                The Bell

                The bronze bell carries the names of seven priests. Ringing it wakes the drowned congregation below.
                """
            ],
            headings: ["The Sunken Chapel", "The Ferryman", "The Bell"],
            language: .english
        )
    ]

    static func judge(_ name: String) async throws -> ModelRunVerdict {
        let fixture = try #require(all[name])
        let document = try PdfTagFixtureRenderer.makeDocument(pages: fixture.pages)
        let resultModel = await PdfContentExtractionResultModel()
        let blocks = try await PdfContentExtractor().extractWithProgress(from: document, resultModel: resultModel)
        let failedPages = await resultModel.failedPages

        var verdict = ModelRunVerdict()
        verdict.answer = blocks.map { "\($0.title): \($0.content)" }.joined(separator: "\n")
        let source = fixture.pages.joined(separator: "\n")
        let text = blocks.map { "\($0.title)\n\($0.content)" }.joined(separator: "\n")

        verdict.check(failedPages.isEmpty, "pages \(failedPages) failed")
        verdict.check(!blocks.isEmpty, "no blocks")
        verdict.check(blocks.allSatisfy { !$0.title.isEmpty && !$0.content.isEmpty }, "a block without a title or content")
        let kept = ModelTextChecks.recall(of: source, in: text)
        verdict.check(kept >= 0.9, "only \(kept.formatted(.percent)) of the page's words are kept")
        let own = ModelTextChecks.recall(of: text, in: source)
        verdict.check(own >= 0.85, "only \(own.formatted(.percent)) of the words are the page's")
        for heading in fixture.headings {
            verdict.check(blocks.contains { $0.title.localizedStandardContains(heading) }, "no block titled \(heading)")
        }
        verdict.check(ModelTextChecks.isWritten(in: fixture.language, text), "the language changed")
        return verdict
    }
}

/// Runs `PdfContentExtractor`, the "Extract PDF Text" of a PDF, with the on-device model:
///
///     TEST_RUNNER_PDF_TEXT_EVAL=1 xcodebuild test-without-building -testPlan MasterEvaluations \
///       -only-test-configuration "PDF Text" -destination 'platform=iOS Simulator,id=<iPhone 18 Pro id>' \
///       -only-testing:GeneratorRPGTests/PdfContentExtractorEvaluationTests
@Suite(
    "PDF text extraction evaluation",
    .tags(.evaluation),
    .serialized,
    .enabled(if: ModelEvaluationSettings.isRequested("PDF_TEXT_EVAL"), "Set TEST_RUNNER_PDF_TEXT_EVAL=1 to run the evaluation")
)
struct PdfContentExtractorEvaluationTests {
    static let settings = ModelEvaluationSettings(key: "PDF_TEXT_EVAL")
    static let evaluation = ModelFeatureEvaluation(
        name: "PDF text extraction", fixtures: ["German adventure", "English two pages"], runs: settings.runs,
        judge: { try await PdfTextFixture.judge($0) }
    )

    @Test(
        "The on-device model gives the text of a PDF back as titled blocks",
        .enabled(if: ModelEvaluationSettings.isModelAvailable, "Apple Intelligence is not available"),
        .evaluates(Self.evaluation, info: ["model": "on-device", "runs": "\(PdfContentExtractorEvaluationTests.settings.runs)"])
    )
    func extractionQuality() {
        Self.settings.expect(Self.evaluation)
    }
}

#endif
