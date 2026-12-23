// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import FoundationModels
import Testing

@testable import GeneratorRPG

/// The on-device model answers the Rule steps as labelled text lines, because permissive guardrails do not apply to guided
/// generation.
@Suite("Rule PDF step answers")
struct RulePdfStepAnswerTests {
    private let tables = [RulePdfTableName(name: "Völker", page: 13)]

    /// Two headings, each with a text too long to go into one request together: two pieces.
    private func longChapter(second title: String) -> RulePdfChapter {
        let long = String(repeating: "Wort ", count: 400)
        return RulePdfChapter(kind: .creation, title: "Erschaffung", paragraphs: [
            RulePdfParagraph(text: "Volk", isTitle: true, places: [RulePdfPlace(page: 13, bounds: .zero)]),
            RulePdfParagraph(text: long, places: [RulePdfPlace(page: 13, bounds: .zero)]),
            RulePdfParagraph(text: title, isTitle: true, places: [RulePdfPlace(page: 14, bounds: .zero)]),
            RulePdfParagraph(text: long, places: [RulePdfPlace(page: 14, bounds: .zero)]),
        ])
    }

    @Test("Labelled blocks become steps, a line without a label goes on with the text before it")
    func labelledBlocks() throws {
        let answer = try #require(RulePdfStepWriter.answer(fromLines: """
        Here are the steps.
        STEP
        TITLE: Volk
        DO: Würfle auf der Tabelle.
        Dann trage das Volk ein.
        PARAGRAPHS: 1, 3
        TABLES: 0
        **STEP 2**
        **TITLE:** Attribute
        DO: Verteile 20 Punkte.
        PARAGRAPHS: 5
        TABLES: -
        """))

        #expect(answer.steps.map(\.title) == ["Volk", "Attribute"])
        #expect(answer.steps.map(\.instruction) == ["Würfle auf der Tabelle. Dann trage das Volk ein.", "Verteile 20 Punkte."])
        #expect(answer.steps.map(\.paragraphs) == [[1, 3], [5]])
        #expect(answer.steps.map(\.tables) == [[0], []])
    }

    @Test("Numbered labels and blocks without STEP lines are read")
    func numberedLabels() throws {
        let answer = try #require(RulePdfStepWriter.answer(fromLines: """
        1. TITLE: Volk
        DO: Wähle.
        2. TITLE: Attribute
        DO: Verteile.
        """))
        #expect(answer.steps.map(\.title) == ["Volk", "Attribute"])
    }

    @Test("NONE says there are no steps, another form is no answer", arguments: ["NONE", " none. ", "**NONE**"])
    func none(text: String) {
        #expect(RulePdfStepWriter.answer(fromLines: text)?.steps.isEmpty == true)
        #expect(RulePdfStepWriter.answer(fromLines: "I cannot help with that.") == nil)
    }

    @Test("A value of the rule in brackets stays, a citation goes")
    func valuesInBrackets() {
        let numbers: Set<Int> = [2, 3]
        #expect(RulePdfStepWriter.withoutNumbers("Add your Body bonus (2).", of: numbers) == ("Add your Body bonus (2).", []))
        #expect(RulePdfStepWriter.withoutNumbers("Choose a race (2).", of: numbers, listed: [2]) == ("Choose a race.", [2]))
        #expect(RulePdfStepWriter.withoutNumbers("Choose a race. (3)", of: numbers) == ("Choose a race.", [3]))
    }

    @Test("A piece whose steps all come out empty is kept as it is written")
    func emptyStepsArePlain() async throws {
        let draft = try await RulePdfStepWriter.draftInPieces(longChapter(second: "Attribute"), tables: tables) { prompt in
            guard prompt.contains("[0] Volk") else {
                return GeneratedRuleSteps(steps: [GeneratedRuleStep(title: " ", instruction: "", paragraphs: [], tables: [])])
            }
            return GeneratedRuleSteps(steps: [GeneratedRuleStep(title: "Volk", instruction: "Wähle.", paragraphs: [1], tables: [])])
        }
        #expect(draft.isPartlyPlain)
        #expect(draft.steps.map(\.title) == ["Volk", "Attribute"])
    }

    @Test("A piece the model says has no step adds nothing")
    func noStepsAreAccepted() async throws {
        let draft = try await RulePdfStepWriter.draftInPieces(longChapter(second: "Hintergrund"), tables: tables) { prompt in
            prompt.contains("[0] Volk")
                ? GeneratedRuleSteps(steps: [GeneratedRuleStep(title: "Volk", instruction: "Wähle.", paragraphs: [1], tables: [])])
                : GeneratedRuleSteps(steps: [])
        }
        #expect(!draft.isPartlyPlain)
        #expect(draft.steps.map(\.title) == ["Volk"])
    }

    @Test("Only a refusal or an unreadable answer is tried again in keywords")
    func keywordRetry() {
        struct Recitation: Error {}
        #expect(RulePdfStepWriter.isWorthKeywordRetry(Recitation()))
        #expect(!RulePdfStepWriter.isWorthKeywordRetry(LanguageModelError.contextSizeExceeded(.init(contextSize: 1, tokenCount: 2, debugDescription: ""))))
        #expect(!RulePdfStepWriter.isWorthKeywordRetry(PrivateCloudComputeLanguageModel.Error.networkFailure(.init(debugDescription: ""))))
        #expect(!RulePdfStepWriter.isWorthKeywordRetry(PrivateCloudComputeLanguageModel.Error.quotaLimitReached(.init(debugDescription: ""))))
    }
}

#endif
