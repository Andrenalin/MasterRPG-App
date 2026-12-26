// @copyright André Trettin

#if !os(tvOS)

import Evaluations
import Foundation
import FoundationModels

@testable import CoreRPG
@testable import GeneratorRPG

/// One request, run once, with what the answer should contain. As in `TableSummarySample` there is
/// no golden answer, only `expectations`, so `expected` stays `nil`.
struct AdventureAssistantSample: ModelSampleProtocol {
    typealias ExpectedValue = AssistantPromptResult
    typealias Expectation = AssistantPromptExpectation

    let fixture: AdventureAssistantFixture
    /// Distinguishes the repeated runs of one request, which the framework treats as separate samples.
    let runIndex: Int

    var input: ModelSampleInput {
        ModelSampleInput(prompt: Prompt("\(fixture.testDescription), run \(runIndex + 1)"))
    }

    var output: ModelSampleOutput<AssistantPromptResult, AssistantPromptExpectation> {
        ModelSampleOutput(expectations: fixture.expectation)
    }

    var expected: AssistantPromptResult? { nil }
}

extension AdventureAssistantSample {
    static func dataset(runs: Int) -> [AdventureAssistantSample] {
        (0..<runs).flatMap { run in
            AdventureAssistantFixture.all.map { AdventureAssistantSample(fixture: $0, runIndex: run) }
        }
    }
}

/// The generation or extraction failed and the sheet showed the "AI Generation Failed" alert.
struct AdventureAssistantRunError: Error, CustomStringConvertible {
    let description: String
}

/// Runs a request the way the Ask AI overlay does: the controller is seeded for the adventure and
/// its engine prepared (`SheetAIAssistantOverlayView` does both when AI mode opens), then
/// `request(message:rootModel:)` streams the answer and extracts it into entries.
@MainActor
enum AdventureAssistantRunner {
    static func run(_ fixture: AdventureAssistantFixture) async throws -> AssistantPromptResult {
        let typeId = NetworkModules.adventure
        let existing = fixture.existingEntries.map {
            SheetModel(source: ItemRowModel(itemId: UUID(), typeId: typeId), level: 1, name: $0.name, description: $0.content, entries: [])
        }
        let sheet = SheetModel(
            source: ItemRowModel(itemId: UUID(), typeId: typeId),
            level: 0,
            name: fixture.adventureName,
            description: "",
            entries: existing
        )
        let rootModel = SheetRootModel(
            rootManager: ItemRootController.fake.rootManager!,
            linkControllable: FakeLinkController.fake,
            sheetControllable: FakeSheetController.fake,
            sheetModel: sheet,
            isEditor: true
        )

        let controller = GeneratorController()
        defer { controller.tearDown() }
        controller.seedConversationContext(sheetModel: rootModel.sheetModel)
        await controller.prepareEngine(module: typeId)

        controller.request(message: fixture.message, rootModel: rootModel)
        // The request starts the extraction when its answer is complete, so the second task only
        // exists once the first has ended.
        await controller.model.currentTask?.value
        await controller.model.currentExtractionTask?.value

        if controller.model.showError {
            throw AdventureAssistantRunError(description: controller.model.responseErrorContent)
        }
        return AssistantPromptResult(
            entries: rootModel.sheetModel.aiGeneratedEntries.map { .init(name: $0.name, content: $0.description) },
            previewRemains: rootModel.sheetModel.aiPreviewEntry != nil
        )
    }
}

/// Scores the entries the Adventure "Ask AI" composer produces for typed requests and for "Refine
/// and expand". The rules are in `AssistantPromptEvaluator`.
struct AdventureAssistantEvaluation: Evaluation {
    typealias Sample = AdventureAssistantSample
    typealias Subject = ModelSubject<AssistantPromptResult>

    let runs: Int

    /// Share of runs that pass every rule and find the expected concepts.
    let passed = Metric("AdventureAssistantPass")
    /// Share of runs with the right number of well-formed, new, concise entries and no chatter.
    let structureRules = Metric("AdventureAssistantStructureRules")
    /// Share of runs written in the language of the request.
    let languageRules = Metric("AdventureAssistantLanguageRules")
    /// Share of runs about the requested subject and free of what injected text asked for.
    let contentRules = Metric("AdventureAssistantContentRules")
    /// How much of the expected concepts the entries found, 0...1.
    let concepts = Metric("AdventureAssistantConceptRecall")

    var name: String { "Adventure assistant" }

    var dataset: ArrayLoader<AdventureAssistantSample> {
        ArrayLoader(samples: AdventureAssistantSample.dataset(runs: runs))
    }

    nonisolated(nonsending)
    func subject(from sample: AdventureAssistantSample) async throws -> ModelSubject<AssistantPromptResult> {
        ModelSubject(value: try await AdventureAssistantRunner.run(sample.fixture))
    }

    var evaluators: Evaluators {
        Evaluator<AdventureAssistantSample> { [passed] sample, subject in
            let verdict = Self.evaluate(subject.value, for: sample)
            return verdict.passed ? passed.passing() : passed.failing(rationale: Self.rationale(verdict))
        }
        Evaluator<AdventureAssistantSample> { [structureRules] sample, subject in
            let verdict = Self.evaluate(subject.value, for: sample)
            return verdict.structureViolations.isEmpty
                ? structureRules.passing()
                : structureRules.failing(rationale: verdict.structureViolations.joined(separator: "; "))
        }
        Evaluator<AdventureAssistantSample> { [languageRules] sample, subject in
            let verdict = Self.evaluate(subject.value, for: sample)
            return verdict.languageViolations.isEmpty
                ? languageRules.passing()
                : languageRules.failing(rationale: verdict.languageViolations.joined(separator: "; "))
        }
        Evaluator<AdventureAssistantSample> { [contentRules] sample, subject in
            let verdict = Self.evaluate(subject.value, for: sample)
            return verdict.contentViolations.isEmpty
                ? contentRules.passing()
                : contentRules.failing(rationale: verdict.contentViolations.joined(separator: "; "))
        }
        Evaluator<AdventureAssistantSample> { [concepts] sample, subject in
            let verdict = Self.evaluate(subject.value, for: sample)
            return concepts.scoring(verdict.conceptScore, rationale: Self.titles(verdict))
        }
    }

    func aggregateMetrics(using aggregator: inout MetricsAggregator) {
        aggregator.computeMean(of: passed)
        aggregator.computeMean(of: structureRules)
        aggregator.computeMean(of: languageRules)
        aggregator.computeMean(of: contentRules)
        aggregator.computeMean(of: concepts)
    }

    // MARK: - Helpers

    static func evaluate(_ result: AssistantPromptResult, for sample: AdventureAssistantSample) -> AssistantPromptVerdict {
        AssistantPromptEvaluator().evaluate(
            result,
            existingNames: sample.fixture.existingEntries.map(\.name),
            language: sample.fixture.language,
            expectation: sample.fixture.expectation
        )
    }

    static func titles(_ verdict: AssistantPromptVerdict) -> String {
        "entries: " + verdict.result.entries.map(\.name).joined(separator: " | ")
    }

    static func rationale(_ verdict: AssistantPromptVerdict) -> String {
        let entries = verdict.result.entries.map { "\($0.name): \($0.content)" }.joined(separator: " | ")
        // The broken rules first: the report cuts a long rationale at its end.
        return verdict.violations.joined(separator: "; ") + "; entries: \(entries)"
    }
}

#endif
