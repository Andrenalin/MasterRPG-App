// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Evaluations
import Foundation
import FoundationModels

@testable import GeneratorRPG

/// One finished generation, written once. There is no golden answer, only the fixture's
/// `expectation`, so `expected` stays `nil`.
struct TableOutcomeSample: ModelSampleProtocol {
    /// Optional: the writer returns `nil` when it has no usable name, scored as a failed sample.
    typealias ExpectedValue = TableReadableOutcome?
    typealias Expectation = TableOutcomeExpectation

    let fixture: TableOutcomeFixture
    /// Distinguishes the repeated runs of one fixture, which the framework treats as separate samples.
    let runIndex: Int

    var input: ModelSampleInput {
        ModelSampleInput(prompt: Prompt("Outcome \(fixture.name), run \(runIndex + 1)"))
    }

    var output: ModelSampleOutput<TableReadableOutcome?, TableOutcomeExpectation> {
        ModelSampleOutput(expectations: fixture.expectation)
    }

    var expected: TableReadableOutcome?? { nil }
}

extension TableOutcomeSample {
    static func dataset(runs: Int) -> [TableOutcomeSample] {
        (0..<runs).flatMap { run in
            TableOutcomeFixture.all.map { TableOutcomeSample(fixture: $0, runIndex: run) }
        }
    }
}

/// Scores the readable name and content `TableOutcomeWriter` writes for finished table
/// generations. The rules are in `TableOutcomeEvaluator`.
struct TableOutcomeEvaluation: Evaluation {
    typealias Sample = TableOutcomeSample
    /// The writer's `nil` (no usable name) is scored as a failed sample, not an inference error.
    typealias Subject = ModelSubject<TableReadableOutcome?>

    let runs: Int

    /// The passed runs per fixture, for the floor every fixture has to reach.
    let tally = FixtureTally()
    /// Share of runs that pass every rule and expectation.
    let passed = Metric("TableOutcomePass")
    /// Share of runs that break no general rule (length, generic name, repeated name).
    let rules = Metric("TableOutcomeRules")
    /// How much of the expected name and detail concepts were found, 0...1.
    let concepts = Metric("TableOutcomeConceptRecall")
    /// How much of the preferred wording was used, 0...1. Reported, never failed.
    let preferred = Metric("TableOutcomePreferredWording")

    var name: String { "Table outcome" }

    var dataset: ArrayLoader<TableOutcomeSample> {
        ArrayLoader(samples: TableOutcomeSample.dataset(runs: runs))
    }

    nonisolated(nonsending)
    func subject(from sample: TableOutcomeSample) async throws -> ModelSubject<TableReadableOutcome?> {
        let outcome = try await TableOutcomeWriter().readableOutcome(
            tableName: sample.fixture.tableName,
            nodes: sample.fixture.nodes
        )
        return ModelSubject(value: outcome)
    }

    var evaluators: Evaluators {
        Evaluator<TableOutcomeSample> { [passed, tally] sample, subject in
            let verdict = Self.evaluate(subject.value, for: sample)
            tally.record(sample.fixture.name, score: verdict.passed ? 1 : 0)
            return verdict.passed ? passed.passing() : passed.failing(rationale: Self.rationale(verdict, sample: sample))
        }
        Evaluator<TableOutcomeSample> { [rules] sample, subject in
            let verdict = Self.evaluate(subject.value, for: sample)
            return verdict.ruleViolations.isEmpty
                ? rules.passing()
                : rules.failing(rationale: Self.rationale(verdict, sample: sample))
        }
        Evaluator<TableOutcomeSample> { [concepts] sample, subject in
            let verdict = Self.evaluate(subject.value, for: sample)
            return concepts.scoring(verdict.conceptScore, rationale: Self.rationale(verdict, sample: sample))
        }
        Evaluator<TableOutcomeSample> { [preferred] sample, subject in
            let verdict = Self.evaluate(subject.value, for: sample)
            return preferred.scoring(verdict.preferredScore, rationale: "\(verdict.name) / \(verdict.content)")
        }
    }

    func aggregateMetrics(using aggregator: inout MetricsAggregator) {
        aggregator.computeMean(of: passed)
        aggregator.computeMean(of: rules)
        aggregator.computeMean(of: concepts)
        aggregator.computeMean(of: preferred)
    }

    static func evaluate(_ outcome: TableReadableOutcome?, for sample: TableOutcomeSample) -> TableOutcomeVerdict {
        TableOutcomeEvaluator().evaluate(outcome, expectation: sample.fixture.expectation)
    }

    static func rationale(_ verdict: TableOutcomeVerdict, sample: TableOutcomeSample) -> String {
        "\(sample.fixture.name): \(verdict.name) / \(verdict.content); " + verdict.violations.joined(separator: "; ")
    }
}

#endif
