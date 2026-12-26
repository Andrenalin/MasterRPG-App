// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)

import CoreRPG
import Foundation
import FoundationModels
import GeneratorRPG
import NaturalLanguage
import Testing

@testable import CharacterRPG

/// Knobs for the character generation evaluation, read from the environment (`TEST_RUNNER_` prefix under xcodebuild).
enum CharacterGeneratorEvaluationConfiguration {
    /// Calls the real on-device model, so it only runs on request: `TEST_RUNNER_CHARACTER_GENERATOR_EVAL=1`.
    static var isRequested: Bool {
        ProcessInfo.processInfo.environment["CHARACTER_GENERATOR_EVAL"] == "1"
    }

    /// How often each concept is generated. `CHARACTER_GENERATOR_EVAL_RUNS`
    static var runs: Int {
        Int(ProcessInfo.processInfo.environment["CHARACTER_GENERATOR_EVAL_RUNS"] ?? "").map { max($0, 1) } ?? 3
    }

    /// Share of runs that must pass every check. `CHARACTER_GENERATOR_EVAL_THRESHOLD`
    static var passRateThreshold: Double {
        Double(ProcessInfo.processInfo.environment["CHARACTER_GENERATOR_EVAL_THRESHOLD"] ?? "")
            .map { min(max($0, 0), 1) } ?? 0.92
    }

    /// Share of runs that may give no Character text at all (guardrail, simulator safety check).
    static let inferenceFailureTolerance = 0.2

    static var isModelAvailable: Bool {
        SystemLanguageModel.default.availability == .available
    }
}

/// A concept and what its Character must be: for each value a word it must hold.
struct CharacterGeneratorFixture: Sendable {
    var name: String
    var concept: String
    var expected: [String: String] = [:]

    static let all = [
        CharacterGeneratorFixture(name: "no concept", concept: ""),
        CharacterGeneratorFixture(
            name: "dwarf healer", concept: "A grumpy dwarf healer who guards a bridge",
            expected: ["volk": "Zwerg", "klasse": "Heiler"]
        ),
        CharacterGeneratorFixture(
            name: "elf thief", concept: "Eine junge Elfin, die als Diebin in den Gassen lebt",
            expected: ["volk": "Elf", "klasse": "Späher", "geschlecht": "weiblich"]
        ),
        CharacterGeneratorFixture(
            name: "old warrior", concept: "Ein alter Krieger, der viele Schlachten gesehen hat",
            expected: ["klasse": "Krieger", "geschlecht": "männlich"]
        ),
        CharacterGeneratorFixture(
            name: "wizard", concept: "Eine Zauberin, die verbotenes Wissen sucht",
            expected: ["klasse": "Zauber", "geschlecht": "weiblich"]
        ),
    ]
}

struct CharacterGeneratorSubject: Sendable {
    var name: String
    var story: String
    var tags: [String]
    var values: [String: String]
}

/// What is wrong with a generated Character, by the part that is judged.
struct CharacterGeneratorVerdict: Sendable {
    /// The book's limits, the name, the background story, the concept, and whether the values suit the class.
    enum Part: String, CaseIterable {
        case rules, name, story, concept, sense
    }

    var problems: [Part: [String]] = [:]

    mutating func add(_ problem: String, _ part: Part) {
        problems[part, default: []].append(problem)
    }

    @MainActor
    static func of(_ subject: CharacterGeneratorSubject, fixture: CharacterGeneratorFixture) -> CharacterGeneratorVerdict {
        var verdict = CharacterGeneratorVerdict()
        for problem in CharacterGeneratorDS4.problems(of: subject.values) {
            verdict.add(problem, .rules)
        }

        let words = subject.name.split(separator: " ")
        if !(1...5).contains(words.count) { verdict.add("name has \(words.count) words", .name) }
        if subject.name.contains(where: \.isNumber) { verdict.add("name has digits", .name) }
        let taken = ["Elf", "Mensch", "Zwerg", "Krieger", "Späher", "Zauberwirker", "Heiler", "Zauberer"]
        if words.contains(where: { word in taken.contains { $0.caseInsensitiveCompare(word) == .orderedSame } }) {
            verdict.add("name is a race or class: \(subject.name)", .name)
        }

        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = subject.story
        let sentences = tokenizer.tokens(for: subject.story.startIndex..<subject.story.endIndex).count
        if !(3...14).contains(sentences) { verdict.add("story has \(sentences) sentences", .story) }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(subject.story)
        if recognizer.dominantLanguage != .german { verdict.add("story is not German", .story) }
        if subject.story.contains(where: \.isNumber) { verdict.add("story has numbers", .story) }

        for (value, word) in fixture.expected.sorted(by: { $0.key < $1.key })
        where subject.values[value]?.localizedStandardContains(word) != true {
            verdict.add("\(value) is '\(subject.values[value] ?? "")', not \(word)", .concept)
        }

        if !CharacterGeneratorDS4.classValuesLead(subject.values) {
            verdict.add("the values of \(subject.values["klasse"] ?? "") are below the others", .sense)
        }
        return verdict
    }
}

/// Runs "New Character from Rule" with the on-device model on the Dungeonslayers 4 Rule and judges each Character. Run it
/// alone, several evaluations at once fight over the model:
///
///     TEST_RUNNER_CHARACTER_GENERATOR_EVAL=1 xcodebuild test -workspace MasterRPG.xcworkspace -scheme MasterRPG \
///       -destination 'platform=iOS Simulator,id=<iPhone 18 Pro id>' \
///       -only-testing:AdventureRPGTests/CharacterGeneratorEvaluationTests
@MainActor
@Suite(
    "Character generation evaluation",
    .tags(.evaluation),
    .serialized,
    .enabled(if: CharacterGeneratorEvaluationConfiguration.isRequested, "Set TEST_RUNNER_CHARACTER_GENERATOR_EVAL=1 to run the evaluation")
)
struct CharacterGeneratorEvaluationTests {
    /// Why no text came.
    struct Unwritten: Error {
        var reason: String
    }

    private func generate(_ concept: String) async throws -> CharacterGeneratorSubject {
        var steps = try await CharacterGeneratorDS4.steps()
        steps.availableModels = { [.onDevice] }
        let model = CharacterGeneratorModel(steps: steps)
        model.begin()
        // Picking the model again is what runs it with the concept.
        model.writerModel = nil
        model.concept = concept
        model.writerModel = .onDevice
        await model.waitForAdvice()
        if let reason = model.writingNote { throw Unwritten(reason: reason) }
        return CharacterGeneratorSubject(
            name: model.suggestedName, story: model.story, tags: model.advice?.tags ?? [], values: model.values
        )
    }

    @Test(
        "With the on-device model the DS4 Rule gives a named Character with a story and values that make sense",
        .enabled(if: CharacterGeneratorEvaluationConfiguration.isModelAvailable, "Apple Intelligence is not available")
    )
    func characterQuality() async throws {
        var judged = 0
        var passed = 0
        var unwritten = 0
        var failures: [CharacterGeneratorVerdict.Part: Int] = [:]
        var names = Set<String>()
        var passedFixtures = Set<String>()
        for run in 1...CharacterGeneratorEvaluationConfiguration.runs {
            for fixture in CharacterGeneratorFixture.all {
                let subject: CharacterGeneratorSubject
                do {
                    subject = try await generate(fixture.concept)
                } catch let error as Unwritten {
                    unwritten += 1
                    print("CHARACTER no text, \(fixture.name) run \(run): \(error.reason)")
                    continue
                }
                let verdict = CharacterGeneratorVerdict.of(subject, fixture: fixture)
                judged += 1
                names.insert(subject.name)
                if verdict.problems.isEmpty {
                    passed += 1
                    passedFixtures.insert(fixture.name)
                }
                for part in verdict.problems.keys {
                    failures[part, default: 0] += 1
                }
                let found = verdict.problems.values.flatMap { $0 }.joined(separator: "; ")
                print("CHARACTER \(verdict.problems.isEmpty ? "passed" : "FAILED") \(fixture.name) run \(run): \(subject.name), "
                    + "\(subject.values["volk"] ?? ""), \(subject.values["klasse"] ?? ""), \(subject.values["geschlecht"] ?? "") "
                    + "[\(found)] \(subject.tags.joined(separator: "/")) | \(subject.story.replacing("\n", with: " "))")
            }
        }

        let total = judged + unwritten
        // A run that gave no text did not pass.
        let passRate = Double(passed) / Double(max(1, total))
        let parts = CharacterGeneratorVerdict.Part.allCases
            .map { "\($0.rawValue) \(judged - (failures[$0] ?? 0))/\(judged)" }.joined(separator: ", ")
        print("CHARACTER summary: passed \(passed)/\(judged), \(parts), no text \(unwritten)/\(total), \(names.count) different names")

        #expect(
            Double(unwritten) / Double(max(1, total)) <= CharacterGeneratorEvaluationConfiguration.inferenceFailureTolerance,
            "\(unwritten) of \(total) runs gave no text"
        )
        #expect(
            passRate >= CharacterGeneratorEvaluationConfiguration.passRateThreshold,
            "\(passRate.formatted(.percent)) of runs passed (\(parts))"
        )
        if CharacterGeneratorEvaluationConfiguration.runs >= 3 {
            let failing = CharacterGeneratorFixture.all.map(\.name).filter { !passedFixtures.contains($0) }
            #expect(failing.isEmpty, "Fixtures that failed every run: \(failing)")
        }
    }
}

#endif
