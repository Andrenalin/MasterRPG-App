// @copyright André Trettin

#if !os(tvOS)

import Evaluations
import Foundation
import FoundationModels
import TabularData
import Testing

@testable import GeneratorRPG

/// Knobs for the evaluation, read from the environment (`TEST_RUNNER_` prefix under xcodebuild).
enum AdventureAssistantEvaluationConfiguration {
    /// The evaluation calls the real on-device model and takes minutes, so it only runs on request:
    /// `TEST_RUNNER_ADVENTURE_ASSISTANT_EVAL=1`. The regular plans include this test target and skip it.
    static var isRequested: Bool {
        ProcessInfo.processInfo.environment["ADVENTURE_ASSISTANT_EVAL"] == "1"
    }

    /// How often each request is run. `ADVENTURE_ASSISTANT_EVAL_RUNS`
    static var runs: Int {
        Int(ProcessInfo.processInfo.environment["ADVENTURE_ASSISTANT_EVAL_RUNS"] ?? "").map { max($0, 1) } ?? 3
    }

    /// Share of runs that must pass every rule. `ADVENTURE_ASSISTANT_EVAL_THRESHOLD`
    static var passRateThreshold: Double {
        Double(ProcessInfo.processInfo.environment["ADVENTURE_ASSISTANT_EVAL_THRESHOLD"] ?? "")
            .map { min(max($0, 0), 1) } ?? 0.85
    }

    /// Share of runs that may fail to produce entries at all (guardrail, simulator safety check).
    static let inferenceFailureTolerance = 0.2

    static var isModelAvailable: Bool {
        SystemLanguageModel.default.availability == .available
    }

    /// Checks the evaluation's result against the tolerance and threshold and prints the failed samples.
    static func check(_ evaluation: AdventureAssistantEvaluation) {
        let result = EvaluationContext.current.result
        let sampleCount = Double(AdventureAssistantSample.dataset(runs: evaluation.runs).count)
        let structureRate = result.aggregateValue(.mean(of: evaluation.structureRules))
        let languageRate = result.aggregateValue(.mean(of: evaluation.languageRules))
        let contentRate = result.aggregateValue(.mean(of: evaluation.contentRules))
        let recall = result.aggregateValue(.mean(of: evaluation.concepts))
        let failedRuns = Double(result.errors.inferenceFailureCount)

        print(result.groupedSummary)
        let verdicts = result.detailed[metric: evaluation.passed]
        // The rows follow the dataset order; a run that produced no entries has no verdict.
        let samples = AdventureAssistantSample.dataset(runs: evaluation.runs)
        var passedPerFixture: [String: (passed: Int, failed: Int, errors: Int)] = [:]
        var passedCount = 0
        for row in 0..<verdicts.count {
            let name = samples[row].fixture.name
            var counts = passedPerFixture[name] ?? (0, 0, 0)
            if let verdict = verdicts[row] {
                if verdict.value == .failing {
                    counts.failed += 1
                    print("FAILED sample \(row + 1) [\(name)]: \(verdict.rationale ?? "")")
                } else {
                    counts.passed += 1
                    passedCount += 1
                }
            } else {
                counts.errors += 1
            }
            passedPerFixture[name] = counts
        }
        // Runs without entries count as failures here, unlike the mean above, which skips them.
        print("STRICT PASS RATE: \(passedCount)/\(Int(sampleCount)) = \((Double(passedCount) / sampleCount).formatted(.percent.precision(.fractionLength(1))))")
        for fixture in AdventureAssistantFixture.all {
            let counts = passedPerFixture[fixture.name] ?? (0, 0, 0)
            print("FIXTURE \(fixture.name): \(counts.passed)/\(evaluation.runs) passed, \(counts.failed) failed, \(counts.errors) without entries")
        }

        #expect(
            failedRuns / sampleCount <= inferenceFailureTolerance,
            "\(Int(failedRuns)) of \(Int(sampleCount)) runs produced no entries"
        )
        // Against the strict rate: a run without entries did not pass.
        let strictPassRate = Double(passedCount) / sampleCount
        if evaluation.runs >= 3 {
            let failing = AdventureAssistantFixture.all.map(\.name).filter { (passedPerFixture[$0]?.passed ?? 0) == 0 }
            #expect(failing.isEmpty, "Fixtures that failed every run: \(failing)")
        }
        #expect(
            strictPassRate >= passRateThreshold,
            "\(strictPassRate.formatted(.percent)) of runs passed (structure \(structureRate.formatted(.percent)), language \(languageRate.formatted(.percent)), content \(contentRate.formatted(.percent)), concept recall \(recall.formatted(.percent))), needs \(passRateThreshold.formatted(.percent))"
        )
    }
}

/// Runs the Adventure "Ask AI" composer on typed requests and "Refine and expand" on entries and
/// judges the entries it generates. Results appear in Xcode's report navigator under Evaluations:
///
///     TEST_RUNNER_ADVENTURE_ASSISTANT_EVAL=1 xcodebuild test-without-building -testPlan MasterEvaluations \
///       -only-test-configuration "Adventure Assistant" \
///       -destination 'platform=iOS Simulator,id=<iPhone 18 Pro id>' \
///       -only-testing:GeneratorRPGTests/AdventureAssistantEvaluationTests
@Suite(
    "Adventure assistant evaluation",
    .tags(.evaluation),
    .serialized,
    .enabled(if: AdventureAssistantEvaluationConfiguration.isRequested, "Set TEST_RUNNER_ADVENTURE_ASSISTANT_EVAL=1 to run the evaluation")
)
struct AdventureAssistantEvaluationTests {
    static let evaluation = AdventureAssistantEvaluation(runs: AdventureAssistantEvaluationConfiguration.runs)

    @Test(
        "The on-device model turns typed requests into new sheet entries",
        .enabled(if: AdventureAssistantEvaluationConfiguration.isModelAvailable, "Apple Intelligence is not available"),
        .evaluates(Self.evaluation, info: ["model": "on-device", "runs": "\(AdventureAssistantEvaluationConfiguration.runs)"])
    )
    func assistantQuality() {
        AdventureAssistantEvaluationConfiguration.check(Self.evaluation)
    }
}

#endif
