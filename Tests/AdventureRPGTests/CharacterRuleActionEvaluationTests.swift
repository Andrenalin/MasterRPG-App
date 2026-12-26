// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)

import CoreRPG
import Foundation
import FoundationModels
import GeneratorRPG
import Testing

@testable import CharacterRPG

/// Knobs for the rule action evaluation, read from the environment (`TEST_RUNNER_` prefix under xcodebuild).
enum CharacterRuleActionEvaluationConfiguration {
    /// Calls the real on-device model, so it only runs on request: `TEST_RUNNER_CHARACTER_RULE_ACTION_EVAL=1`.
    static var isRequested: Bool {
        ProcessInfo.processInfo.environment["CHARACTER_RULE_ACTION_EVAL"] == "1"
    }

    /// How often each Rule is read. `CHARACTER_RULE_ACTION_EVAL_RUNS`
    static var runs: Int {
        Int(ProcessInfo.processInfo.environment["CHARACTER_RULE_ACTION_EVAL_RUNS"] ?? "").map { max($0, 1) } ?? 3
    }

    /// Share of checks that must hold. `CHARACTER_RULE_ACTION_EVAL_THRESHOLD`
    static var passRateThreshold: Double {
        Double(ProcessInfo.processInfo.environment["CHARACTER_RULE_ACTION_EVAL_THRESHOLD"] ?? "")
            .map { min(max($0, 0), 1) } ?? 0.95
    }

    static var isModelAvailable: Bool {
        SystemLanguageModel.default.availability == .available
    }
}

/// An action a Rule describes, as far as the evaluation can ask for it: the parts that are empty are not checked.
struct ExpectedRuleAction: Sendable {
    var kind: RuleStep.Kind
    var name = ""
    /// Each must be among the step's options.
    var options: [String] = []
    var amount: Int?
    var minimum: Int?
    var maximum: Int?
    /// Compared without spaces, a long dash counts as a minus.
    var expression = ""
    /// The value the step must depend on, and the option it must have.
    var condition: (name: String, value: String)?

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacing("–", with: "-").replacing("−", with: "-").filter { !$0.isWhitespace }
    }

    /// Whether `step` says what this action asks for.
    func matches(_ step: RuleStep) -> Bool {
        guard step.kind == kind else { return false }
        if !name.isEmpty, Self.folded(step.name) != Self.folded(name) { return false }
        let found = Set(step.options.map(Self.folded))
        guard options.allSatisfy({ found.contains(Self.folded($0)) }) else { return false }
        if let amount, step.amount != amount { return false }
        if let minimum, step.minimum != minimum { return false }
        if let maximum, step.maximum != maximum { return false }
        if !expression.isEmpty, Self.folded(step.expression) != Self.folded(expression) { return false }
        if let condition {
            return step.conditions.contains {
                Self.folded($0.name) == Self.folded(condition.name) && Self.folded($0.value) == Self.folded(condition.value)
            }
        }
        return true
    }

    var description: String {
        "\(kind.rawValue) \(name) \(options.joined(separator: "/")) \(amount.map(String.init) ?? "") \(expression)"
    }
}

/// The words of a small creation or level-up Rule and the actions they describe.
struct CharacterRuleActionFixture: Sendable {
    var name: String
    var isLevelUp = false
    var steps: [(title: String, text: String)]
    var table: (name: String, rows: [String])?
    var expected: [ExpectedRuleAction]

    private static let tableLink = "[Peoples](RPG://TABLES/0/25321D0A-CBAC-4A6C-944C-C8916049FC45)"

    var rule: CharacterCreationRule {
        CharacterCreationRule(
            id: UUID(), name: name,
            steps: steps.map { CharacterCreationRule.Step(id: UUID(), title: $0.title, text: $0.text) }
        )
    }

    var tables: [CharacterRuleTable] {
        guard let table else { return [] }
        return [CharacterRuleTable(link: Self.tableLink, name: table.name, rows: table.rows.map { ($0, "") })]
    }

    static let all = [
        CharacterRuleActionFixture(
            name: "German creation",
            steps: [
                ("Volk", "Wähle ein Volk: Elf, Mensch oder Zwerg."),
                ("Attribute", "Verteile 20 Punkte auf Körper, Agilität und Geist. Jedes Attribut muss zwischen 4 und 8 liegen."),
                ("Bonus", "Elfen erhalten +1 auf Geschick."),
                ("Lebenskraft", "Lebenskraft = Körper + Härte + 10")
            ],
            expected: [
                ExpectedRuleAction(kind: .choice, options: ["Elf", "Mensch", "Zwerg"]),
                ExpectedRuleAction(kind: .spread, options: ["Körper", "Agilität", "Geist"], amount: 20, minimum: 4, maximum: 8),
                ExpectedRuleAction(kind: .add, options: ["Geschick"], amount: 1),
                ExpectedRuleAction(kind: .formula, name: "Lebenskraft", expression: "Körper + Härte + 10")
            ]
        ),
        CharacterRuleActionFixture(
            name: "English creation with a table",
            steps: [
                ("People", "Choose your people from the table \(tableLink)."),
                ("Attributes", "Spread 15 points over Might, Wits and Grace, each from 2 to 7."),
                ("Start", "Every new hero starts at level 1 with 50 gold.")
            ],
            table: ("Peoples", ["Elf", "Human", "Dwarf"]),
            expected: [
                ExpectedRuleAction(kind: .choice),
                ExpectedRuleAction(kind: .spread, options: ["Might", "Wits", "Grace"], amount: 15, minimum: 2, maximum: 7),
                ExpectedRuleAction(kind: .set, expression: "1"),
                ExpectedRuleAction(kind: .set, expression: "50")
            ]
        ),
        CharacterRuleActionFixture(
            name: "English level up",
            isLevelUp: true,
            steps: [
                ("Learning points", "At each new level you gain 2 learning points."),
                ("Vitality", "Your Vitality rises by 3 at every new level.")
            ],
            expected: [
                ExpectedRuleAction(kind: .add, amount: 2),
                ExpectedRuleAction(kind: .add, options: ["Vitality"], amount: 3)
            ]
        )
    ]
}

/// Runs `CharacterRuleActionWriter`, which reads the words of a Rule into typed steps, with the on-device model. Run it
/// alone, several evaluations at once fight over the model:
///
///     TEST_RUNNER_CHARACTER_RULE_ACTION_EVAL=1 xcodebuild test -workspace MasterRPG.xcworkspace -scheme MasterRPG \
///       -destination 'platform=iOS Simulator,id=<iPhone 18 Pro id>' \
///       -only-testing:AdventureRPGTests/CharacterRuleActionEvaluationTests
@MainActor
@Suite(
    "Character rule action evaluation",
    .tags(.evaluation),
    .serialized,
    .enabled(if: CharacterRuleActionEvaluationConfiguration.isRequested, "Set TEST_RUNNER_CHARACTER_RULE_ACTION_EVAL=1 to run the evaluation")
)
struct CharacterRuleActionEvaluationTests {
    @Test(
        "With the on-device model the words of a Rule become its actions",
        .enabled(if: CharacterRuleActionEvaluationConfiguration.isModelAvailable, "Apple Intelligence is not available")
    )
    func actionQuality() async throws {
        var tally = EvaluationTally()
        var perFixture: [String: (held: Int, checked: Int)] = [:]
        // The first request of a test process fails in the simulator: let it be one that does not count.
        _ = try? await LanguageModelSession().respond(to: "Answer with one word: hello")
        for run in 1...CharacterRuleActionEvaluationConfiguration.runs {
            for fixture in CharacterRuleActionFixture.all {
                let label = "\(fixture.name) run \(run)"
                let heldBefore = tally.held
                let checkedBefore = tally.checked
                defer {
                    perFixture[fixture.name, default: (0, 0)].held += tally.held - heldBefore
                    perFixture[fixture.name, default: (0, 0)].checked += tally.checked - checkedBefore
                }
                let rule = fixture.rule
                let reading: CharacterRuleReading
                do {
                    reading = try await CharacterRuleActionWriter.write(
                        rule, tables: fixture.tables, model: .onDevice, isLevelUp: fixture.isLevelUp
                    )
                } catch {
                    fixture.expected.forEach { tally.check(false, "\(label): \($0.description), \(error.localizedDescription)") }
                    continue
                }
                let steps = rule.steps.flatMap { reading.steps[$0.id] ?? [] }
                tally.check(reading.failedStepIds.isEmpty, "\(label): \(reading.failedStepIds.count) entries failed")
                for expected in fixture.expected {
                    tally.check(steps.contains(where: expected.matches), "\(label): no \(expected.description)")
                }
                // The words describe nothing else: far more actions than that are invented ones.
                tally.check(steps.count <= fixture.expected.count + 2, "\(label): \(steps.count) actions")
                if fixture.isLevelUp {
                    tally.check(
                        !steps.contains { $0.kind == .set && $0.name.localizedStandardContains("level") },
                        "\(label): a level up sets the level"
                    )
                }
                print("RULE ACTIONS \(label): " + steps.map {
                    "\($0.kind.rawValue) \($0.name) \($0.options.joined(separator: "/")) \($0.amount) \($0.expression)"
                }.joined(separator: " | "))
            }
        }

        for failure in tally.failures { print("RULE ACTIONS FAILED \(failure)") }
        print("RULE ACTIONS summary: \(tally.held)/\(tally.checked)")
        #expect(
            tally.rate >= CharacterRuleActionEvaluationConfiguration.passRateThreshold,
            "\(tally.rate.formatted(.percent)) of the checks held: \(tally.failures)"
        )
        if CharacterRuleActionEvaluationConfiguration.runs >= 3 {
            let failing = perFixture.filter { Double($0.value.held) < Double($0.value.checked) * 0.75 }.keys.sorted()
            #expect(failing.isEmpty, "Fixtures under 75% of their checks: \(failing)")
        }
    }
}

/// The evaluation's own matching, without the model.
@Suite("Expected rule actions")
struct ExpectedRuleActionTests {
    @Test("An action is matched by its parts, a long dash counts as a minus")
    func matches() {
        let spread = RuleStep(kind: .spread, options: ["KÖR", "AGI"], amount: 20, minimum: 4, maximum: 8)
        #expect(ExpectedRuleAction(kind: .spread, options: ["kor", "agi"], amount: 20, minimum: 4, maximum: 8).matches(spread))
        #expect(!ExpectedRuleAction(kind: .spread, amount: 15).matches(spread))
        #expect(!ExpectedRuleAction(kind: .spread, options: ["GEI"]).matches(spread))
        #expect(!ExpectedRuleAction(kind: .add).matches(spread))
        let formula = RuleStep(kind: .formula, name: "Zaubern", expression: "GEI+AU–PA")
        #expect(ExpectedRuleAction(kind: .formula, name: "zaubern", expression: "GEI + AU - PA").matches(formula))
    }

    @Test("A condition must be on the step")
    func condition() {
        let add = RuleStep(kind: .add, options: ["BE"], amount: 1, conditions: [RuleStepCondition(name: "Volk", value: "Elf")])
        #expect(ExpectedRuleAction(kind: .add, condition: ("volk", "elf")).matches(add))
        #expect(!ExpectedRuleAction(kind: .add, condition: ("Volk", "Zwerg")).matches(add))
        #expect(ExpectedRuleAction(kind: .add).matches(add))
    }
}

#endif
