// @copyright André Trettin

#if !os(tvOS)

import Evaluations
import Foundation
import FoundationModels
import TabularData
import Testing

@testable import GeneratorRPG

/// Knobs for the table outcome evaluation, read from the environment (`TEST_RUNNER_` prefix under
/// xcodebuild).
enum TableOutcomeEvaluationConfiguration {
    /// Calls the real on-device model, so it only runs on request:
    /// `TEST_RUNNER_TABLE_OUTCOME_EVAL=1`. The regular plans include this test target and skip it.
    static var isRequested: Bool {
        ProcessInfo.processInfo.environment["TABLE_OUTCOME_EVAL"] == "1"
    }

    /// How often each generation is written. `TABLE_OUTCOME_EVAL_RUNS`
    static var runs: Int {
        Int(ProcessInfo.processInfo.environment["TABLE_OUTCOME_EVAL_RUNS"] ?? "").map { max($0, 1) } ?? 3
    }

    /// Share of runs that must pass every rule. `TABLE_OUTCOME_EVAL_THRESHOLD`
    static var passRateThreshold: Double {
        Double(ProcessInfo.processInfo.environment["TABLE_OUTCOME_EVAL_THRESHOLD"] ?? "")
            .map { min(max($0, 0), 1) } ?? 0.95
    }

    /// Share of runs that may fail to produce an outcome at all (guardrail, simulator safety check).
    static let inferenceFailureTolerance = 0.2

    static var isModelAvailable: Bool {
        SystemLanguageModel.default.availability == .available
    }
}

/// Runs `TableOutcomeWriter` on finished table generations and judges the name and content it
/// writes. The results appear in Xcode's report navigator under Evaluations:
///
///     xcodebuild test-without-building -testPlan MasterEvaluations \
///       -only-test-configuration "Table Outcome" \
///       -destination 'platform=iOS Simulator,id=<iPhone 18 Pro id>' \
///       -only-testing:GeneratorRPGTests/TableOutcomeEvaluationTests
@Suite(
    "Table outcome evaluation",
    .tags(.evaluation),
    .serialized,
    .enabled(if: TableOutcomeEvaluationConfiguration.isRequested, "Set TEST_RUNNER_TABLE_OUTCOME_EVAL=1 to run the evaluation")
)
struct TableOutcomeEvaluationTests {
    static let evaluation = TableOutcomeEvaluation(runs: TableOutcomeEvaluationConfiguration.runs)

    @Test(
        "The on-device model writes a readable name and content for finished table generations",
        .enabled(if: TableOutcomeEvaluationConfiguration.isModelAvailable, "Apple Intelligence is not available"),
        .evaluates(Self.evaluation, info: ["model": "on-device", "runs": "\(TableOutcomeEvaluationConfiguration.runs)"])
    )
    func outcomeQuality() {
        let result = EvaluationContext.current.result
        let sampleCount = Double(TableOutcomeSample.dataset(runs: Self.evaluation.runs).count)
        let answeredPassRate = result.aggregateValue(.mean(of: Self.evaluation.passed))
        let ruleRate = result.aggregateValue(.mean(of: Self.evaluation.rules))
        let recall = result.aggregateValue(.mean(of: Self.evaluation.concepts))
        let preferred = result.aggregateValue(.mean(of: Self.evaluation.preferred))
        let failedRuns = Double(result.errors.inferenceFailureCount)
        // A run that gave no answer did not pass.
        let passRate = answeredPassRate * (sampleCount - failedRuns) / sampleCount

        print(result.groupedSummary)
        let verdicts = result.detailed[metric: Self.evaluation.passed]
        for row in 0..<verdicts.count {
            if let verdict = verdicts[row] {
                print("\(verdict.value == .failing ? "FAILED" : "passed") sample \(row + 1): \(verdict.rationale ?? "")")
            }
        }
        let wordings = result.detailed[metric: Self.evaluation.preferred]
        for row in 0..<wordings.count {
            if let wording = wordings[row] {
                print("OUTCOME sample \(row + 1): \(wording.rationale ?? "")")
            }
        }

        #expect(
            failedRuns / sampleCount <= TableOutcomeEvaluationConfiguration.inferenceFailureTolerance,
            "\(Int(failedRuns)) of \(Int(sampleCount)) runs produced no outcome"
        )
        #expect(
            passRate >= TableOutcomeEvaluationConfiguration.passRateThreshold,
            "\(passRate.formatted(.percent)) of runs passed (rules \(ruleRate.formatted(.percent)), concept recall \(recall.formatted(.percent)), preferred wording \(preferred.formatted(.percent))), needs \(TableOutcomeEvaluationConfiguration.passRateThreshold.formatted(.percent))"
        )
        let fixtures = Set(TableOutcomeSample.dataset(runs: 1).map(\.fixture.name)).sorted()
        let failing = Self.evaluation.tally.fixtures(fixtures, under: 0.3, runs: Self.evaluation.runs)
        #expect(failing.isEmpty, "Fixtures that failed (nearly) every run: \(failing)")
    }
}

#endif
