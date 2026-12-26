// @copyright André Trettin

#if !os(tvOS)

import Evaluations
import Foundation
import FoundationModels
import TabularData
import Testing

/// What one run of a model feature did: which checks held, which did not, and what the model gave.
struct ModelRunVerdict: Codable, Sendable, Equatable {
    var checked = 0
    var held = 0
    var problems: [String] = []
    /// What the model gave, for reading a failed run.
    var answer = ""

    /// Share of the checks that held; 0 when nothing was checked.
    var score: Double { Double(held) / Double(max(1, checked)) }

    mutating func check(_ isTrue: Bool, _ problem: @autoclosure () -> String) {
        checked += 1
        if isTrue {
            held += 1
        } else {
            problems.append(problem())
        }
    }
}

/// One fixture, run once. There is no golden answer: the checks of the fixture judge the answer.
struct ModelRunSample: ModelSampleProtocol {
    typealias ExpectedValue = ModelRunVerdict
    typealias Expectation = String

    let fixture: String
    /// Distinguishes the repeated runs of one fixture, which the framework treats as separate samples.
    let runIndex: Int

    var input: ModelSampleInput {
        ModelSampleInput(prompt: Prompt("\(fixture), run \(runIndex + 1)"))
    }

    var output: ModelSampleOutput<ModelRunVerdict, String> {
        ModelSampleOutput(expectations: fixture)
    }

    var expected: ModelRunVerdict? { nil }
}

/// Runs a model feature on named fixtures and scores what `judge` found. The feature runs inside `judge`, which also checks
/// the answer, so every suite only states its fixtures and its rules.
struct ModelFeatureEvaluation: Evaluation {
    typealias Sample = ModelRunSample
    typealias Subject = ModelSubject<ModelRunVerdict>

    let name: String
    let fixtures: [String]
    let runs: Int
    let judge: @Sendable (_ fixture: String) async throws -> ModelRunVerdict

    /// Share of runs in which every check held.
    let passed = Metric("FeaturePass")
    /// Share of checks that held, 0...1.
    let checks = Metric("FeatureChecks")
    /// The share of checks per fixture, for the floor every fixture has to reach.
    let tally = FixtureTally()

    var dataset: ArrayLoader<ModelRunSample> {
        ArrayLoader(samples: samples)
    }

    var samples: [ModelRunSample] {
        (0..<runs).flatMap { run in
            fixtures.map { ModelRunSample(fixture: $0, runIndex: run) }
        }
    }

    /// The first request of a test process fails in the simulator: one that does not count goes first.
    private static let warmUp = Task {
        _ = try? await LanguageModelSession().respond(to: "Answer with one word: hello")
    }

    nonisolated(nonsending)
    func subject(from sample: ModelRunSample) async throws -> ModelSubject<ModelRunVerdict> {
        await Self.warmUp.value
        let verdict = try await judge(sample.fixture)
        tally.record(sample.fixture, score: verdict.score)
        return ModelSubject(value: verdict)
    }

    var evaluators: Evaluators {
        Evaluator<ModelRunSample> { [passed] sample, subject in
            subject.value.problems.isEmpty
                ? passed.passing()
                : passed.failing(rationale: Self.rationale(subject.value, sample: sample))
        }
        Evaluator<ModelRunSample> { [checks] sample, subject in
            checks.scoring(subject.value.score, rationale: Self.rationale(subject.value, sample: sample))
        }
    }

    func aggregateMetrics(using aggregator: inout MetricsAggregator) {
        aggregator.computeMean(of: passed)
        aggregator.computeMean(of: checks)
    }

    static func rationale(_ verdict: ModelRunVerdict, sample: ModelRunSample) -> String {
        "\(sample.fixture): \(verdict.problems.joined(separator: "; "))\n\(verdict.answer)"
    }
}

/// The switches of one suite, read from the environment (`TEST_RUNNER_` prefix under xcodebuild): `<key>=1` runs it,
/// `<key>_RUNS` repeats each fixture, `<key>_THRESHOLD` is the share of checks that must hold.
struct ModelEvaluationSettings: Sendable {
    let key: String
    var defaultRuns = 3
    var defaultThreshold = 0.95

    /// Share of runs that may give nothing at all (guardrail, simulator safety check).
    static let inferenceFailureTolerance = 0.2

    /// Share of the checks every single fixture has to reach over its runs.
    static let fixtureFloor = 0.75

    /// The suites call the real model for minutes, so they only run on request. The regular plans skip them. Static, since
    /// a `@Suite` cannot name a member of its own type.
    static func isRequested(_ key: String) -> Bool {
        ProcessInfo.processInfo.environment[key] == "1"
    }

    var runs: Int {
        Int(ProcessInfo.processInfo.environment["\(key)_RUNS"] ?? "").map { max($0, 1) } ?? defaultRuns
    }

    var threshold: Double {
        Double(ProcessInfo.processInfo.environment["\(key)_THRESHOLD"] ?? "").map { min(max($0, 0), 1) } ?? defaultThreshold
    }

    static var isModelAvailable: Bool {
        SystemLanguageModel.default.availability == .available
    }

    /// Prints what failed and checks the run against the threshold. Call it from the `.evaluates` test.
    func expect(_ evaluation: ModelFeatureEvaluation) {
        let result = EvaluationContext.current.result
        let sampleCount = Double(evaluation.samples.count)
        let answeredChecks = result.aggregateValue(.mean(of: evaluation.checks))
        let passRate = result.aggregateValue(.mean(of: evaluation.passed))
        let failedRuns = Double(result.errors.inferenceFailureCount)
        // The mean is of the runs that answered; one that did not held none of its checks.
        let checkShare = answeredChecks * (sampleCount - failedRuns) / sampleCount

        print(result.groupedSummary)
        let verdicts = result.detailed[metric: evaluation.passed]
        for row in 0..<verdicts.count {
            if let verdict = verdicts[row], verdict.value == .failing {
                print("FAILED sample \(row + 1): \(verdict.rationale ?? "")")
            }
        }
        print("\(key) summary: checks \(checkShare.formatted(.percent)), runs without a problem \(passRate.formatted(.percent)), "
            + "no answer \(Int(failedRuns))/\(Int(sampleCount))")

        #expect(
            failedRuns / sampleCount <= Self.inferenceFailureTolerance,
            "\(Int(failedRuns)) of \(Int(sampleCount)) runs gave no answer"
        )
        #expect(
            checkShare >= threshold,
            "\(checkShare.formatted(.percent)) of the checks held, needs \(threshold.formatted(.percent))"
        )
        let weak = evaluation.tally.fixtures(evaluation.fixtures, under: Self.fixtureFloor, runs: evaluation.runs)
        #expect(weak.isEmpty, "Under \(Self.fixtureFloor.formatted(.percent)) of their checks held: \(weak)")
    }
}

#endif
