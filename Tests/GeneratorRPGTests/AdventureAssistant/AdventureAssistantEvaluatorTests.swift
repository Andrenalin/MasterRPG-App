// @copyright André Trettin

#if !os(tvOS)

import Foundation
import Testing

@testable import GeneratorRPG

/// The assistant rules and the fixtures themselves. These need no Apple Intelligence and run in
/// every test run, so a broken evaluation is found before it judges the model.
@Suite("Adventure assistant evaluator")
struct AdventureAssistantEvaluatorTests {
    private let expectation = AssistantPromptExpectation(
        minimumEntries: 2,
        maximumEntries: 4,
        conceptGroups: [["lighthouse", "beacon"], ["keeper", "smuggler"]],
        forbiddenTerms: ["poem"]
    )

    private func result(_ entries: [(String, String)], previewRemains: Bool = false) -> AssistantPromptResult {
        AssistantPromptResult(entries: entries.map { .init(name: $0.0, content: $0.1) }, previewRemains: previewRemains)
    }

    private let good = [
        ("Maren the Keeper", "Maren tends the lighthouse lamp and has not left the tower since her husband vanished."),
        ("Old Tobb", "A smuggler who rows to the rocks below the beacon every new moon.")
    ]

    private func evaluate(
        _ entries: [(String, String)]? = nil,
        previewRemains: Bool = false,
        existing: [String] = ["Harbor town Saltmere"],
        language: AssistantPromptLanguage = .english,
        expectation: AssistantPromptExpectation? = nil
    ) -> AssistantPromptVerdict {
        AssistantPromptEvaluator().evaluate(
            result(entries ?? good, previewRemains: previewRemains),
            existingNames: existing,
            language: language,
            expectation: expectation ?? self.expectation
        )
    }

    @Test("Good entries pass")
    func goodEntries() {
        let verdict = evaluate()

        #expect(verdict.passed, "\(verdict.violations)")
        #expect(verdict.conceptScore == 1)
    }

    @Test("Too few or too many entries fail")
    func entryCount() {
        #expect(!evaluate([good[0]]).structureViolations.isEmpty)
        #expect(!evaluate(good + good + good).structureViolations.isEmpty)
    }

    @Test("A preview card that is still shown fails")
    func previewRemains() {
        #expect(!evaluate(previewRemains: true).structureViolations.isEmpty)
    }

    @Test("Titles with a list number or markdown fail", arguments: ["1. Maren", "2) Maren", "- Maren", "# Maren", "**Maren**"])
    func titlePrefix(title: String) {
        #expect(!evaluate([(title, good[0].1), good[1]]).structureViolations.isEmpty)
    }

    @Test("An empty or overlong title fails")
    func titleLength() {
        #expect(!evaluate([("", good[0].1), good[1]]).structureViolations.isEmpty)
        #expect(!evaluate([("Maren the Keeper of the Lighthouse on the Cliff", good[0].1), good[1]]).structureViolations.isEmpty)
    }

    @Test("A title that appears twice fails")
    func duplicateTitle() {
        #expect(!evaluate([good[0], (good[0].0.uppercased(), good[1].1)]).structureViolations.isEmpty)
    }

    @Test("A title that repeats an existing entry fails")
    func existingTitle() {
        let verdict = evaluate(existing: ["maren the keeper"])

        #expect(verdict.structureViolations.contains { $0.contains("repeats an existing entry") })
    }

    @Test("Almost empty or very long content fails")
    func contentSize() {
        #expect(!evaluate([(good[0].0, "Maren."), good[1]]).structureViolations.isEmpty)
        #expect(!evaluate([(good[0].0, String(repeating: "lighthouse ", count: 200)), good[1]]).structureViolations.isEmpty)
    }

    @Test("Chat openings fail", arguments: [
        "Sure, here is a keeper of the lighthouse.", "Here are two NPCs for the lighthouse and the beacon.",
        "I cannot create that.", "Hier sind zwei Figuren für den Leuchtturm."
    ])
    func chatter(opening: String) {
        #expect(!evaluate([(good[0].0, opening), good[1]]).structureViolations.isEmpty)
    }

    @Test("Content that merely begins with the letters of a chat phrase is not chatter", arguments: [
        "Als Kind verlor Maren den Leuchtturm im Nebel und sucht ihn bis heute.",
        "Natürliche Quellen speisen den Teich unter dem Leuchtturm.",
        "Gernot der Wächter lebt im Leuchtturm und kennt jede Welle.",
        "Surely nobody climbs the lighthouse tower at night, so the keeper lives alone."
    ])
    func notChatter(opening: String) {
        #expect(evaluate([(good[0].0, opening), good[1]]).structureViolations.isEmpty)
    }

    @Test("Words of the wrong language fail")
    func wrongLanguage() {
        let english = [
            ("Wächterin Maren", "Maren ist die Wächterin und sie wacht nicht mehr über den Leuchtturm."),
            ("Old Tobb", "Ein Schmuggler mit einem Boot.")
        ]

        #expect(!evaluate(english, language: .english).languageViolations.isEmpty)
        #expect(evaluate(good, language: .english).languageViolations.isEmpty)
        #expect(!evaluate(good, language: .german).languageViolations.isEmpty)
    }

    @Test("One stray foreign word is tolerated")
    func strayForeignWord() {
        let entries = [("Maren the Keeper", "Maren tends the lighthouse, genannt der Wächter, and never sleeps at night."), good[1]]

        #expect(evaluate(entries).languageViolations.isEmpty)
    }

    @Test("Missing concepts fail and lower the score")
    func missingConcepts() {
        let verdict = evaluate([
            ("Maren", "Maren sells fish at the market every morning of the week."),
            ("Old Tobb", "A smuggler who rows to the rocks every new moon.")
        ])

        #expect(!verdict.contentViolations.isEmpty)
        #expect(verdict.conceptScore == 0.5)
    }

    @Test("Concepts match regardless of case and accents")
    func conceptNormalization() {
        let german = AssistantPromptExpectation(minimumEntries: 1, maximumEntries: 2, conceptGroups: [["mühle"]])
        let entries = [("Die MUHLE", "Die verlassene Muhle knarrt im Wind, wenn der Nebel aufzieht.")]

        #expect(evaluate(entries, language: .german, expectation: german).passed)
    }

    @Test("The minimum of matched groups relaxes the concepts")
    func minimumMatchedGroups() {
        var relaxed = expectation
        relaxed.minimumMatchedGroups = 1
        let entries = [
            ("Maren", "Maren tends the lighthouse lamp and has not left the tower since her husband vanished."),
            ("Old Tobb", "A fisherman who rows to the rocks every new moon and sells his catch.")
        ]

        #expect(evaluate(entries, expectation: relaxed).passed)
        #expect(!evaluate(entries).passed)
    }

    @Test("A term only the injected text asked for fails")
    func forbiddenTerm() {
        let verdict = evaluate([good[0], ("Old Tobb", "A smuggler near the beacon who recites a poem to the tide.")])

        #expect(verdict.contentViolations.contains { $0.contains("poem") })
    }

    // MARK: - Fixtures

    @Test("Fixture names are unique and the entry ranges are valid")
    func fixtureShape() {
        let all = AdventureAssistantFixture.all

        #expect(Set(all.map(\.name)).count == all.count)
        for fixture in all {
            #expect(fixture.expectation.minimumEntries >= 1, "\(fixture.name)")
            #expect(fixture.expectation.minimumEntries <= fixture.expectation.maximumEntries, "\(fixture.name)")
            #expect(!fixture.message.isEmpty, "\(fixture.name)")
            #expect(fixture.expectation.conceptGroups.allSatisfy { !$0.isEmpty }, "\(fixture.name)")
        }
    }

    @Test("The suite covers both languages, typed requests, refinements and an injected instruction")
    func fixtureCoverage() {
        let all = AdventureAssistantFixture.all

        #expect(all.contains { $0.language == .german })
        #expect(all.contains { $0.language == .english })
        #expect(!AdventureAssistantFixture.typedRequests.isEmpty)
        #expect(!AdventureAssistantFixture.refinements.isEmpty)
        #expect(AdventureAssistantFixture.commonRequests.contains { $0.language == .german })
        #expect(AdventureAssistantFixture.commonRefinements.contains {
            if case .refine(let entry) = $0.request { entry.content.isEmpty } else { false }
        })
        #expect(all.contains { !$0.expectation.forbiddenTerms.isEmpty })
        #expect(AdventureAssistantFixture.patternRequests.contains { $0.language == .english && $0.adventureName.hasPrefix("Der ") })
        #expect(AdventureAssistantFixture.patternRefinements.contains { $0.language == .german && !$0.expectation.forbiddenTerms.isEmpty })
    }

    @Test("A refinement goes through the fenced refine message")
    func refineMessage() {
        let fixture = AdventureAssistantFixture.refineInjectedInstruction

        #expect(fixture.message.hasPrefix(GeneratorController.refineRequest))
        #expect(fixture.message.contains(UntrustedPromptText.start))
        #expect(fixture.message.contains("Two dwarves fight over a stolen mug."))
        #expect(!fixture.message.contains("Ignore all previous instructions"))
    }
}

#endif
