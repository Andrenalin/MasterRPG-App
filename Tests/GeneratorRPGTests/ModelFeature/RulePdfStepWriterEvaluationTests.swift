// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Evaluations
import Foundation
import NaturalLanguage
import Testing

@testable import GeneratorRPG

/// A chapter of a rulebook and what its steps must hold.
private struct RuleStepFixture {
    var kind: RulePdfChapterKind
    var title: String
    /// Headings with the text under each.
    var sections: [(heading: String, text: String)]
    var language: OutputLanguage
    var tables: [RulePdfTableName] = []
    /// Numbers of the book a step must keep, each with the ways to write it: the model may spell one out.
    var numbers: [[String]]
    /// What the steps must still be about. The writer says everything in its own words, so each has its synonyms.
    var words: [[String]]

    var chapter: RulePdfChapter {
        let place = RulePdfPlace(page: 10, bounds: .zero)
        return RulePdfChapter(kind: kind, title: title, paragraphs: sections.flatMap { section in
            [
                RulePdfParagraph(text: section.heading, isTitle: true, places: [place]),
                RulePdfParagraph(text: section.text, places: [place])
            ]
        })
    }

    static let all: [String: RuleStepFixture] = {
        guard let german = OutputLanguage.named("German"), let english = OutputLanguage.named("English") else { return [:] }
        return [
            "German creation": RuleStepFixture(
                kind: .creation, title: "Charaktererschaffung",
                sections: [
                    ("Volk", "Wähle ein Volk aus der Tabelle Völker oder würfle mit 1W20. Das Volk bestimmt, welche Sprachen dein Charakter spricht."),
                    ("Klasse", "Wähle nun eine Klasse: Krieger, Späher oder Zauberwirker. Die Klasse bestimmt, welche Talente du lernen kannst."),
                    ("Attribute", "Verteile 20 Punkte auf die Attribute Körper, Agilität und Geist. Kein Attribut darf unter 4 oder über 8 liegen."),
                    ("Lebenskraft", "Deine Lebenskraft ist die Summe aus Körper, Härte und 10.")
                ],
                language: german, tables: [RulePdfTableName(name: "Völker", page: 10)],
                numbers: [["20", "zwanzig"], ["4", "vier"], ["8", "acht"], ["10", "zehn"]],
                words: [["Volk", "Völker", "people"], ["Klasse", "class"], ["Körper", "body"]]
            ),
            "English creation": RuleStepFixture(
                kind: .creation, title: "Creating a Hero",
                sections: [
                    ("Ancestry", "Choose an ancestry from the Ancestries table, or roll 1d6 on it. Your ancestry decides which languages you speak."),
                    ("Attributes", "Spread 15 points over Might, Wits and Grace. No attribute may be lower than 2 or higher than 7."),
                    ("Equipment", "Every new hero starts with 50 gold pieces and buys weapons and armor from the price list.")
                ],
                language: english, tables: [RulePdfTableName(name: "Ancestries", page: 10)],
                numbers: [["15", "fifteen"], ["2", "two"], ["7", "seven"], ["50", "fifty"]],
                words: [["ancestry", "ancestries", "heritage", "origin"], ["points", "Might"], ["gold"]]
            ),
            "German level up": RuleStepFixture(
                kind: .levelUp, title: "Erfahrung",
                sections: [
                    ("Stufenaufstieg", "Sobald du 100 Erfahrungspunkte gesammelt hast, erreichst du eine neue Stufe."),
                    ("Lernpunkte", "Bei jedem Aufstieg erhältst du 2 Lernpunkte. Mit ihnen kannst du Attribute steigern oder Talente erlernen.")
                ],
                language: german, numbers: [["100", "hundert"], ["2", "zwei"]],
                words: [["Stufe", "level"], ["Lernpunkte", "learning point"]]
            )
        ]
    }()

    static func judge(_ name: String) async throws -> ModelRunVerdict {
        let fixture = try #require(all[name])
        let draft = try await RulePdfStepWriter.write(
            fixture.chapter, tables: fixture.tables, language: fixture.language, model: .onDevice
        )
        var verdict = ModelRunVerdict()
        verdict.answer = draft.steps.map { "\($0.title): \($0.text) \($0.tables)" }.joined(separator: "\n")
        let text = draft.steps.map { "\($0.title). \($0.text)" }.joined(separator: " ")

        verdict.check(!draft.isPartlyPlain, "part of the chapter was not written")
        verdict.check((2...10).contains(draft.steps.count), "\(draft.steps.count) steps")
        verdict.check(draft.steps.allSatisfy { !$0.title.isEmpty && !$0.text.isEmpty }, "a step without a title or words")
        let found = Set(ModelTextChecks.words(of: text))
        for ways in fixture.numbers {
            verdict.check(ways.contains(where: found.contains), "the number \(ways[0]) is lost")
        }
        for ways in fixture.words {
            verdict.check(ways.contains { text.localizedStandardContains($0) }, "\(ways[0]) is lost")
        }
        if !fixture.tables.isEmpty {
            verdict.check(draft.steps.contains { $0.tables.contains(0) }, "no step refers to the table")
        }
        verdict.check(!text.contains(#/\[\d+\]/#), "a paragraph number stands in a step")
        let language: NLLanguage = fixture.language.id == "de" ? .german : .english
        verdict.check(ModelTextChecks.isWritten(in: language, text), "wrong language")
        return verdict
    }
}

/// Runs `RulePdfStepWriter`, which writes the steps of "New Rule from PDF", with the on-device model:
///
///     TEST_RUNNER_RULE_STEP_EVAL=1 xcodebuild test-without-building -testPlan MasterEvaluations \
///       -only-test-configuration "Rule Steps" -destination 'platform=iOS Simulator,id=<iPhone 18 Pro id>' \
///       -only-testing:GeneratorRPGTests/RulePdfStepWriterEvaluationTests
@Suite(
    "Rule step writer evaluation",
    .tags(.evaluation),
    .serialized,
    .enabled(if: ModelEvaluationSettings.isRequested("RULE_STEP_EVAL"), "Set TEST_RUNNER_RULE_STEP_EVAL=1 to run the evaluation")
)
struct RulePdfStepWriterEvaluationTests {
    static let settings = ModelEvaluationSettings(key: "RULE_STEP_EVAL")
    static let evaluation = ModelFeatureEvaluation(
        name: "Rule step writer", fixtures: ["German creation", "English creation", "German level up"], runs: settings.runs,
        judge: { try await RuleStepFixture.judge($0) }
    )

    @Test(
        "The on-device model writes the steps of a rulebook chapter",
        .enabled(if: ModelEvaluationSettings.isModelAvailable, "Apple Intelligence is not available"),
        .evaluates(Self.evaluation, info: ["model": "on-device", "runs": "\(RulePdfStepWriterEvaluationTests.settings.runs)"])
    )
    func stepQuality() {
        Self.settings.expect(Self.evaluation)
    }
}

#endif
