// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)

import CoreRPG
import Foundation
import FoundationModels
import NaturalLanguage
import Testing

@testable import AdventureRPG
@testable import CharacterRPG
@testable import GeneratorRPG
@testable import MapRPG

/// Knobs for the adventure generation evaluation, read from the environment (`TEST_RUNNER_` prefix under xcodebuild).
enum AdventureGeneratorEvaluationConfiguration {
    /// Calls the real on-device model for minutes, so it only runs on request: `TEST_RUNNER_ADVENTURE_GENERATOR_EVAL=1`.
    static var isRequested: Bool {
        ProcessInfo.processInfo.environment["ADVENTURE_GENERATOR_EVAL"] == "1"
    }

    /// How often each adventure is generated. `ADVENTURE_GENERATOR_EVAL_RUNS`
    static var runs: Int {
        Int(ProcessInfo.processInfo.environment["ADVENTURE_GENERATOR_EVAL_RUNS"] ?? "").map { max($0, 1) } ?? 1
    }

    /// Share of checks that must pass, for the adventures and for their people. `ADVENTURE_GENERATOR_EVAL_THRESHOLD`
    static var passRateThreshold: Double {
        Double(ProcessInfo.processInfo.environment["ADVENTURE_GENERATOR_EVAL_THRESHOLD"] ?? "")
            .map { min(max($0, 0), 1) } ?? 0.8
    }

    static var isModelAvailable: Bool {
        SystemLanguageModel.default.availability == .available
    }
}

/// What the game master asks for.
struct AdventureGeneratorFixture: Sendable {
    var name: String
    var kind: AdventureGeneratorKind
    var idea: String

    static let all = [
        AdventureGeneratorFixture(
            name: "cult", kind: .rescue,
            idea: "Ein Kult hat die Tochter des Müllers entführt. Der alte Priester und die Wirtin wissen etwas."
        ),
        AdventureGeneratorFixture(
            name: "heist", kind: .heist,
            idea: "Ein Händler will sein gestohlenes Amulett zurück. Die Diebin Kora und ihr Hehler haben es."
        ),
        AdventureGeneratorFixture(
            name: "haunting", kind: .haunting,
            idea: "Im Herrenhaus spukt es. Der Verwalter verschweigt etwas, und eine Heilerin will helfen."
        ),
    ]
}

/// The checks of an evaluation: how many held, and what did not.
struct EvaluationTally {
    var checked = 0
    var held = 0
    var failures: [String] = []

    mutating func check(_ isTrue: Bool, _ what: @autoclosure () -> String) {
        checked += 1
        if isTrue { held += 1 } else { failures.append(what()) }
    }

    var rate: Double { Double(held) / Double(max(1, checked)) }
}

/// Runs "New Adventure from Generator" with the on-device model, the Dungeonslayers 4 Rule and a template, in German, and
/// judges the Adventure and the Characters made for it. Only the describing step, which has evaluations of its own, is left
/// out. Run it alone:
///
///     TEST_RUNNER_ADVENTURE_GENERATOR_EVAL=1 xcodebuild test -workspace MasterRPG.xcworkspace -scheme MasterRPG \
///       -destination 'platform=iOS Simulator,id=<iPhone 18 Pro id>' \
///       -only-testing:AdventureRPGTests/AdventureGeneratorEvaluationTests
@MainActor
@Suite(
    "Adventure generation evaluation",
    .serialized,
    .enabled(if: AdventureGeneratorEvaluationConfiguration.isRequested, "Set TEST_RUNNER_ADVENTURE_GENERATOR_EVAL=1 to run the evaluation")
)
struct AdventureGeneratorEvaluationTests {
    private final class Made {
        var people: [(id: UUID, request: AdventurePersonRequest)] = []
    }

    /// Words that name a creature: somebody so called was wrongly made from the Rules of people.
    private static let creatureWords = [
        "rat", "wolf", "hound", "spider", "scorpion", "crawler", "wraith", "specter", "spectre", "ghost", "geist", "skeleton",
        "skelett", "zombie", "ghoul", "beast", "slime", "bat", "snake", "fledermaus", "spinne", "schlange",
    ]

    private func isNamedLikeACreature(_ name: String) -> Bool {
        let words = name.lowercased().split { !$0.isLetter }.map(String.init)
        return words.contains { word in
            Self.creatureWords.contains { word == $0 || ($0.count > 4 && word.hasSuffix($0)) }
        }
    }

    private func isGerman(_ text: String) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        return recognizer.dominantLanguage == .german
    }

    private func sentences(_ text: String) -> Int {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        return tokenizer.tokens(for: text.startIndex..<text.endIndex).count
    }

    @Test(
        "With the on-device model an Adventure has its places and people of the quality of the Character generator",
        .enabled(if: AdventureGeneratorEvaluationConfiguration.isModelAvailable, "Apple Intelligence is not available")
    )
    func adventureQuality() async throws {
        let root = try await CharacterGeneratorDS4.root()
        let ruleId = try #require(root.characterRoot.characterRuleChoices().creation.first?.id)
        let blueprintId = try #require(root.characterRoot.blueprintCharacter(ofRule: ruleId))
        let blueprint = try #require(root.characterRoot.itemController.itemSync(for: blueprintId) as? ValueModel)
        let sheet = blueprint.entries.map(\.name)
        let blueprintText = blueprint.entries.filter { $0.type == .text && !$0.value.isEmpty }.map(\.name)
        var adventures = EvaluationTally()
        var people = EvaluationTally()
        var creatures = EvaluationTally()
        var personCount = 0

        for run in 1...AdventureGeneratorEvaluationConfiguration.runs {
            for fixture in AdventureGeneratorFixture.all {
                let label = "\(fixture.name) run \(run)"
                var settings = AdventureGeneratorSettings()
                settings.kind = fixture.kind
                settings.idea = fixture.idea
                settings.locationCount = 2
                settings.size = .small
                settings.model = .onDevice
                settings.language = try #require(OutputLanguage.supported.first { $0.id == "de" })
                settings.creationRuleId = ruleId
                settings.seed = UInt64(run)

                let made = Made()
                var writers = AdventureGeneratorWriters.live
                let person = writers.person
                writers.person = { characters, request in
                    let id = try await person(characters, request)
                    if let id { made.people.append((id, request)) }
                    return id
                }
                writers.describe = { _, _, _ in }
                let encounters = writers.encounters
                writers.encounters = { request in
                    let result = try await encounters(request)
                    print("ADVENTURE   place \(request.locationName), foes '\(request.foes)': new \(result.newCreatures.keys.sorted()), "
                        + "people \(result.people.keys.sorted())")
                    return result
                }

                let outline: AdventureOutline
                let outcome: AdventureGeneratorOutcome
                do {
                    outline = try await AdventureOutlineWriter().write(settings.outlineRequest(language: "German"))
                    outcome = try await root.generateAdventure(outline: outline, settings: settings, writers: writers) { _ in }
                } catch {
                    adventures.check(false, "\(label): not generated, \(error.localizedDescription)")
                    continue
                }

                adventures.check(!outline.title.isEmpty, "\(label): no title")
                adventures.check(isGerman("\(outline.hook) \(outline.locations.map(\.summary).joined(separator: " "))"), "\(label): not German")
                adventures.check(outline.locations.count == 2, "\(label): \(outline.locations.count) places")
                adventures.check(outline.locations.allSatisfy { !$0.summary.isEmpty }, "\(label): a place without events")
                adventures.check(!outline.ending.isEmpty, "\(label): no ending")
                adventures.check(outcome.missingParts == nil, "\(label): \(outcome.missingParts ?? "")")

                let adventure = try #require(root.itemController.itemSync(for: outcome.adventureId) as? AdventureModel)
                adventures.check(adventure.entries.count > outline.locations.count, "\(label): \(adventure.entries.count) entries")
                let content = adventure.entries.map(\.content).joined(separator: "\n")
                let maps = root.mapRoot.itemController.itemDataModel.items.compactMap { root.mapRoot.itemController.itemSync(for: $0) }
                    .filter { content.contains(LinkBuilder.address(module: .map, itemId: $0.id)) }
                adventures.check(maps.count >= outline.locations.count, "\(label): \(maps.count) maps")
                let pinned = Set(maps.flatMap(\.mapPins).compactMap(\.characterId))
                adventures.check(!pinned.isEmpty, "\(label): nobody stands on the maps")
                print("ADVENTURE \(label): '\(outline.title)' \(outline.hook) | people \(made.people.map(\.request.name))")

                for (id, request) in made.people {
                    personCount += 1
                    let character = try #require(root.characterRoot.itemController.itemSync(for: id) as? ValueModel)
                    let values = CharacterGeneratorDS4.values(of: character, in: root)
                    let name = "\(label), \(character.name)"
                    let problems = CharacterGeneratorDS4.problems(of: values)
                    people.check(problems.isEmpty, "\(name): \(problems.joined(separator: ", "))")
                    people.check(character.name == request.name, "\(name): named unlike in the story, \(request.name)")
                    people.check(!isNamedLikeACreature(request.name), "\(name): a creature was made as a person")
                    people.check(character.entries.map(\.name).starts(with: sheet), "\(name): not on the blueprint's sheet")
                    people.check((3...14).contains(sentences(character.description)), "\(name): story of \(sentences(character.description)) sentences")
                    people.check(isGerman(character.description), "\(name): story not German")
                    people.check(!character.description.contains(where: \.isNumber), "\(name): numbers in the story")
                    people.check(CharacterGeneratorDS4.classValuesLead(values), "\(name): the values of \(values["klasse"] ?? "") are below the others")
                    print("ADVENTURE   person \(character.name), \(values["volk"] ?? ""), \(values["klasse"] ?? ""), "
                        + "\(values["geschlecht"] ?? ""): \(character.description.replacing("\n", with: " "))")
                }

                for id in pinned.subtracting(made.people.map(\.id)) {
                    let creature = try #require(root.characterRoot.itemController.itemSync(for: id) as? ValueModel)
                    let name = "\(label), \(creature.name)"
                    creatures.check(creature.entries.map(\.name) == sheet, "\(name): not on the blueprint's sheet")
                    let filled = creature.entries.filter { $0.type == .text && !$0.value.isEmpty }.map(\.name)
                    creatures.check(filled == blueprintText, "\(name): text in \(filled.joined(separator: ", "))")
                }
            }
        }

        for failure in adventures.failures + people.failures + creatures.failures {
            print("ADVENTURE FAILED \(failure)")
        }
        print("ADVENTURE summary: adventures \(adventures.held)/\(adventures.checked), people \(people.held)/\(people.checked) "
            + "(\(personCount) people), creatures \(creatures.held)/\(creatures.checked)")

        let threshold = AdventureGeneratorEvaluationConfiguration.passRateThreshold
        #expect(adventures.rate >= threshold, "\(adventures.failures)")
        #expect(personCount > 0, "No person of any story was made from the Rule")
        #expect(people.rate >= threshold, "\(people.failures)")
        #expect(creatures.rate >= threshold, "\(creatures.failures)")
    }
}

#endif
