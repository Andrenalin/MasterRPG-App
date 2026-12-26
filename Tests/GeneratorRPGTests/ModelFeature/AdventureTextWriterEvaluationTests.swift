// @copyright André Trettin

#if !os(tvOS)

import Evaluations
import Foundation
import NaturalLanguage
import Testing

@testable import GeneratorRPG

/// The loot, the first decision and the room stories of a generated adventure. The adventure and Solo Game evaluations run
/// these writers but do not judge what they write.
private enum AdventureTextFixtures {
    static let germanHook = "Aus dem Kloster am Moor ist die geweihte Glocke verschwunden, und seit jener Nacht gehen die Toten um."
    static let englishHook = "The lighthouse keeper has vanished, and ships now wreck on the rocks every night."

    // MARK: - Loot

    static func judgeLoot(_ name: String) async throws -> ModelRunVerdict {
        let isGerman = name == "German loot"
        let request = AdventureLootRequest(
            adventureTitle: isGerman ? "Die stumme Glocke" : "The Dark Light",
            hook: isGerman ? germanHook : englishHook, tone: isGerman ? "grim" : "tense",
            places: isGerman ? ["Kloster", "Moorhütte"] : ["Lighthouse", "Smugglers' cove"],
            language: isGerman ? "German" : "English", model: .onDevice
        )
        let entries = try await AdventureLootWriter().write(request)
        var verdict = ModelRunVerdict()
        verdict.answer = entries.joined(separator: "\n")
        verdict.check(entries.count >= 10, "\(entries.count) of \(request.count) entries")
        verdict.check(!entries.contains(where: ModelTextChecks.hasGameNumbers), "numbers of game rules")
        verdict.check(!entries.contains(where: ModelTextChecks.opensLikeChat), "an entry talks to the reader")
        verdict.check(
            ModelTextChecks.isWritten(in: isGerman ? .german : .english, entries.joined(separator: ". ")), "wrong language"
        )
        return verdict
    }

    // MARK: - Choices

    static func judgeChoices(_ name: String) async throws -> ModelRunVerdict {
        let isGerman = name == "German choices"
        let request = AdventureChoiceRequest(
            adventureTitle: isGerman ? "Die stumme Glocke" : "The Dark Light",
            hook: isGerman ? germanHook : englishHook, type: "mystery investigation", tone: "tense",
            startPlace: "tavern with an inn", firstPlaceName: isGerman ? "Das Kloster" : "The Lighthouse",
            firstPlaceSummary: isGerman ? "Die Mönche schweigen über die Nacht." : "The lamp is cold and the door stands open.",
            language: isGerman ? "German" : "English", model: .onDevice
        )
        let texts = try await AdventureChoiceWriter().write(request)
        var verdict = ModelRunVerdict()
        let choices = texts.choices.compactMap(\.self)
        let answers = texts.answers.compactMap(\.self)
        let long = [texts.scene, texts.walkAway, texts.flee].compactMap(\.self)
        verdict.answer = (choices + answers + long).joined(separator: "\n")

        verdict.check(choices.count == 3, "\(choices.count) of 3 choices")
        verdict.check(answers.count == 2, "\(answers.count) of 2 answers")
        verdict.check(texts.scene != nil, "no scene")
        verdict.check(texts.walkAway != nil, "no walk away ending")
        verdict.check(texts.flee != nil, "no flee ending")
        verdict.check(ModelTextChecks.areDistinct(choices), "a choice twice")
        verdict.check((choices + answers).allSatisfy { ModelTextChecks.words(of: $0).count <= 10 }, "a choice is too long")
        verdict.check(!verdict.answer.contains("<") && !verdict.answer.contains(">"), "the brackets of the layout are kept")
        verdict.check(ModelTextChecks.isWritten(in: isGerman ? .german : .english, long.joined(separator: " ")), "wrong language")
        return verdict
    }

    // MARK: - Room stories

    private static let germanRooms = [
        AdventureRoomStoryRequest.Room(number: 1, kind: "entry hall", name: "Vorhalle"),
        AdventureRoomStoryRequest.Room(number: 2, kind: "chapel", name: "Kapelle", foes: "zwei Skelette"),
        AdventureRoomStoryRequest.Room(number: 3, kind: "library", name: "Bibliothek", plot: "ein rostiger Schlüssel"),
        AdventureRoomStoryRequest.Room(number: 4, kind: "vault", name: "Gruft", foes: "ein Ghul", loot: "ein silberner Kelch")
    ]

    static func judgeRoomStories(_: String) async throws -> ModelRunVerdict {
        let request = AdventureRoomStoryRequest(
            adventureTitle: "Die stumme Glocke", hook: germanHook, tone: "grim", locationName: "Das Kloster", place: "monastery",
            locationSummary: "Die Mönche schweigen über die Nacht.", rooms: germanRooms, language: "German", model: .onDevice
        )
        let result = try await AdventureRoomStoryWriter().write(request)
        var verdict = ModelRunVerdict()
        let rooms = result.rooms.sorted { $0.key < $1.key }
        verdict.answer = rooms.map { number, room in
            "\(number): \(room.search ?? "-") | \(room.bodies ?? "-") | \(room.listen ?? "-") | \(room.risk?.label ?? "-")"
        }.joined(separator: "\n")

        verdict.check(result.failedRooms.isEmpty, "rooms \(result.failedRooms) failed")
        for room in germanRooms {
            let story = result.rooms[room.number]
            verdict.check(story?.search != nil, "\(room.name): no search")
            if !room.foes.isEmpty {
                verdict.check(story?.bodies != nil, "\(room.name): nothing on the bodies")
                verdict.check(story?.listen != nil, "\(room.name): nothing to hear")
            }
        }
        // What lies in the room is what searching it finds.
        verdict.check(result.rooms[3]?.search?.localizedStandardContains("Schlüssel") == true, "the key is not found")
        verdict.check(result.rooms[4]?.search?.localizedStandardContains("Kelch") == true, "the chalice is not found")
        let risks = result.rooms.values.count { $0.risk != nil }
        verdict.check(risks >= 1 && risks < germanRooms.count, "\(risks) risks in \(germanRooms.count) rooms")
        let text = result.rooms.values.compactMap(\.search).joined(separator: " ")
        verdict.check(ModelTextChecks.isWritten(in: .german, text), "wrong language")
        return verdict
    }
}

/// Runs the loot, choice and room story writers of "New Adventure from Generator" with the on-device model:
///
///     TEST_RUNNER_ADVENTURE_TEXT_EVAL=1 xcodebuild test-without-building -testPlan MasterEvaluations \
///       -only-test-configuration "Adventure Texts" -destination 'platform=iOS Simulator,id=<iPhone 18 Pro id>' \
///       -only-testing:GeneratorRPGTests/AdventureTextWriterEvaluationTests
@Suite(
    "Adventure text writer evaluation",
    .tags(.evaluation),
    .serialized,
    .enabled(if: ModelEvaluationSettings.isRequested("ADVENTURE_TEXT_EVAL"), "Set TEST_RUNNER_ADVENTURE_TEXT_EVAL=1 to run the evaluation")
)
struct AdventureTextWriterEvaluationTests {
    static let settings = ModelEvaluationSettings(key: "ADVENTURE_TEXT_EVAL")
    static let loot = ModelFeatureEvaluation(
        name: "Adventure loot writer", fixtures: ["German loot", "English loot"], runs: settings.runs,
        judge: { try await AdventureTextFixtures.judgeLoot($0) }
    )
    static let choices = ModelFeatureEvaluation(
        name: "Adventure choice writer", fixtures: ["German choices", "English choices"], runs: settings.runs,
        judge: { try await AdventureTextFixtures.judgeChoices($0) }
    )
    static let roomStories = ModelFeatureEvaluation(
        name: "Adventure room story writer", fixtures: ["German monastery"], runs: settings.runs,
        judge: { try await AdventureTextFixtures.judgeRoomStories($0) }
    )

    @Test(
        "The on-device model writes a loot table",
        .enabled(if: ModelEvaluationSettings.isModelAvailable, "Apple Intelligence is not available"),
        .evaluates(Self.loot, info: ["model": "on-device"])
    )
    func lootQuality() {
        Self.settings.expect(Self.loot)
    }

    @Test(
        "The on-device model writes the first decision of a story",
        .enabled(if: ModelEvaluationSettings.isModelAvailable, "Apple Intelligence is not available"),
        .evaluates(Self.choices, info: ["model": "on-device"])
    )
    func choiceQuality() {
        Self.settings.expect(Self.choices)
    }

    @Test(
        "The on-device model writes what is found in the rooms of a story",
        .enabled(if: ModelEvaluationSettings.isModelAvailable, "Apple Intelligence is not available"),
        .evaluates(Self.roomStories, info: ["model": "on-device"])
    )
    func roomStoryQuality() {
        Self.settings.expect(Self.roomStories)
    }
}

#endif
