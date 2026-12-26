// @copyright André Trettin

#if !os(tvOS)

import Evaluations
import Foundation
import FoundationModels
import Testing

@testable import GeneratorRPG

/// An Ask AI conversation and what its summary must keep to carry it on in a new session.
private struct ConversationFixture {
    var turns: [(user: String, assistant: String)]
    /// Each group needs one of its terms in the summary, the topics or the preferences. Terms of both languages: the
    /// summary instructions are English, so the model may summarise a German conversation in English.
    var concepts: [[String]]

    static let all: [String: ConversationFixture] = [
        "German mill": ConversationFixture(
            turns: [
                ("Erfinde eine alte Mühle am Fluss für mein Abenteuer.",
                 "Die Mühle von Kaspar Stein dreht sich bei Nacht, obwohl der Müller seit drei Wochen verschwunden ist."),
                ("Ich mag es düster, aber ohne Kämpfe.",
                 "Verstanden. Im Keller flüstert es, und das Mehl ist grau wie Asche. Niemand greift an; die Gefahr ist das Rätsel."),
                ("Wer weiß etwas darüber?",
                 "Die Tochter Lene hat das Licht gesehen und der Fährmann Harl hat den Müller zuletzt über den Fluss gebracht.")
            ],
            concepts: [["Mühle", "mill"], ["Müller", "Stein", "miller"], ["Lene", "Harl"], ["düster", "dark", "grim", "Kämpfe", "combat", "fight"]]
        ),
        "English heist": ConversationFixture(
            turns: [
                ("Plan a heist on the merchant Aldous Vane's vault.",
                 "The vault lies under his counting house. Two guards change at midnight and the key hangs on Vane's belt."),
                ("Keep your answers short, my players hate long read-alouds.",
                 "Understood. The weak point: a coal chute in the alley behind the kitchen."),
                ("Add an inside contact.",
                 "Mira, the cook, will leave the chute unlatched if the party clears her brother's debt.")
            ],
            concepts: [["heist", "vault", "theft", "steal"], ["Vane"], ["Mira", "cook", "contact"], ["short", "brief", "concise"]]
        )
    ]

    @MainActor
    static func summary(_ name: String) async throws -> ConversationSummary {
        let fixture = try #require(all[name])
        let entries: [Transcript.Entry] = fixture.turns.flatMap { turn in
            [
                Transcript.Entry.prompt(Transcript.Prompt(segments: [.text(Transcript.TextSegment(content: turn.user))])),
                Transcript.Entry.response(
                    Transcript.Response(assetIDs: [], segments: [.text(Transcript.TextSegment(content: turn.assistant))])
                )
            ]
        }
        // The engine of the Ask AI assistant, with its own summary instructions.
        return try await GeneratorController().model.conversationEngine.summary(of: Transcript(entries: entries))
    }

    static func judge(_ name: String) async throws -> ModelRunVerdict {
        let fixture = try #require(all[name])
        let summary = try await summary(name)
        var verdict = ModelRunVerdict()
        let text = ([summary.summary] + summary.keyTopics + summary.userPreferences).joined(separator: "\n")
        verdict.answer = text
        verdict.check(!summary.summary.isEmpty, "no summary")
        verdict.check(!summary.keyTopics.isEmpty, "no topics")
        verdict.check(!summary.userPreferences.isEmpty, "no preferences")
        for group in fixture.concepts {
            verdict.check(group.contains { text.localizedStandardContains($0) }, "misses \(group)")
        }
        // The summary stands in for the conversation, so it may not be longer than it.
        let conversation = fixture.turns.map { "\($0.user) \($0.assistant)" }.joined(separator: " ")
        verdict.check(summary.summary.count <= conversation.count * 2, "the summary is far longer than the conversation")
        return verdict
    }
}

/// Runs the conversation summary of `ConversationEngine`, which carries an Ask AI conversation into a new session when the
/// context window is full, with the on-device model:
///
///     TEST_RUNNER_CONVERSATION_SUMMARY_EVAL=1 xcodebuild test-without-building -testPlan MasterEvaluations \
///       -only-test-configuration "Conversation Summary" -destination 'platform=iOS Simulator,id=<iPhone 18 Pro id>' \
///       -only-testing:GeneratorRPGTests/ConversationSummaryEvaluationTests
@Suite(
    "Conversation summary evaluation",
    .tags(.evaluation),
    .serialized,
    .enabled(if: ModelEvaluationSettings.isRequested("CONVERSATION_SUMMARY_EVAL"), "Set TEST_RUNNER_CONVERSATION_SUMMARY_EVAL=1 to run the evaluation")
)
struct ConversationSummaryEvaluationTests {
    static let settings = ModelEvaluationSettings(key: "CONVERSATION_SUMMARY_EVAL")
    static let evaluation = ModelFeatureEvaluation(
        name: "Conversation summary", fixtures: ["German mill", "English heist"], runs: settings.runs,
        judge: { try await ConversationFixture.judge($0) }
    )

    @Test(
        "The on-device model summarises a conversation so it can go on",
        .enabled(if: ModelEvaluationSettings.isModelAvailable, "Apple Intelligence is not available"),
        .evaluates(Self.evaluation, info: ["model": "on-device", "runs": "\(ConversationSummaryEvaluationTests.settings.runs)"])
    )
    func summaryQuality() {
        Self.settings.expect(Self.evaluation)
    }
}

#endif
