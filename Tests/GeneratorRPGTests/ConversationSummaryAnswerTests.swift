// @copyright André Trettin

#if !os(tvOS)

import Testing

@testable import GeneratorRPG

/// The summary of an Ask AI conversation comes as labelled lines, because permissive guardrails do not apply to guided
/// generation.
@Suite("Conversation summary answers")
struct ConversationSummaryAnswerTests {
    @Test("Labelled lines become the parts of the summary, lists are cut at commas and bullets")
    func labelledLines() {
        let summary = ConversationSummary(answer: """
        **Summary:** The party plans a heist.
        Mira opens the chute.
        Topics:
        - vault
        - guards, key
        Preferences: -> keep answers short
        """)
        #expect(summary.summary == "The party plans a heist. Mira opens the chute.")
        #expect(summary.keyTopics == ["vault", "guards", "key"])
        #expect(summary.userPreferences == ["keep answers short"])
    }

    @Test("Text without labels is the summary, a dash is no preference")
    func plainText() {
        #expect(ConversationSummary(answer: "The mill turns at night.").summary == "The mill turns at night.")
        #expect(ConversationSummary(answer: "Preferences: -").userPreferences.isEmpty)
    }
}

#endif
