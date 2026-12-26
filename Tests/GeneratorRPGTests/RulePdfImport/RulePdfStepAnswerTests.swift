// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import FoundationModels
import Testing

@testable import GeneratorRPG

/// The on-device model answers the Rule steps as text lines of fields, because permissive guardrails do not apply to guided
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

    @Test("Each line with fields is a step, talk around the lines is left out")
    func rows() throws {
        let answer = try #require(RulePdfStepWriter.answer(fromLines: """
        Here are the steps.
        name of the step | what to do | numbers of its paragraphs | numbers of its tables, or -
        --- | --- | --- | ---
        Volk | Würfle auf der Tabelle. | 1, 3 | 0
        2. **Attribute** | Verteile 20 Punkte. | [5] | -
        | [Talente] | Wähle eins | oder zwei. | 7 | NONE |
        """))

        #expect(answer.steps.map(\.title) == ["Volk", "Attribute", "Talente"])
        #expect(answer.steps.map(\.instruction) == ["Würfle auf der Tabelle.", "Verteile 20 Punkte.", "Wähle eins | oder zwei."])
        #expect(answer.steps.map(\.paragraphs) == [[1, 3], [5], [7]])
        #expect(answer.steps.map(\.tables) == [[0], [], []])
    }

    @Test("A line with fewer fields still is a step")
    func shortRows() throws {
        let answer = try #require(RulePdfStepWriter.answer(fromLines: "Volk | Wähle.\nAttribute | Verteile. | 5"))
        #expect(answer.steps.map(\.title) == ["Volk", "Attribute"])
        #expect(answer.steps.map(\.paragraphs) == [[], [5]])
    }

    @Test("NONE says there are no steps, another form is no answer", arguments: ["NONE", " none. ", "**NONE**", "NONE | - | - | -"])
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

    @Test("A short section whose numbers the step lost keeps the words of the book, and names its table")
    func lostNumbers() async throws {
        let place = RulePdfPlace(page: 13, bounds: .zero)
        let chapter = RulePdfChapter(kind: .creation, title: "Erschaffung", paragraphs: [
            RulePdfParagraph(text: "Volk", isTitle: true, places: [place]),
            RulePdfParagraph(text: "Würfle mit 1W20 auf die Tabelle Völker.", places: [place]),
        ])
        let draft = try await RulePdfStepWriter.draftInPieces(chapter, tables: tables) { _ in
            GeneratedRuleSteps(steps: [GeneratedRuleStep(title: "Volk", instruction: "Würfle.", paragraphs: [], tables: [])])
        }
        #expect(draft.steps == [RulePdfStep(title: "Volk", text: "Würfle mit 1W20 auf die Tabelle Völker.", paragraphs: [0, 1], tables: [0])])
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
