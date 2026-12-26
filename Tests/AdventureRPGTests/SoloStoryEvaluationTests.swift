// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)

import CoreRPG
import Foundation
import FoundationModels
import NaturalLanguage
import Testing

@testable import AdventureRPG
@testable import GeneratorRPG
@testable import MapRPG

/// Runs "New Solo Game" with the on-device model in German and judges the story: how much of its conversations and scenes
/// the model wrote, and that the decision tree it becomes has no dead end. Run it alone:
///
///     TEST_RUNNER_SOLO_STORY_EVAL=1 xcodebuild test -workspace MasterRPG.xcworkspace -scheme MasterRPG \
///       -destination 'platform=iOS Simulator,id=<iPhone 18 Pro id>' \
///       -only-testing:AdventureRPGTests/SoloStoryEvaluationTests
@MainActor
@Suite(
    "Solo Game story evaluation",
    .tags(.evaluation),
    .serialized,
    .enabled(
        if: ProcessInfo.processInfo.environment["SOLO_STORY_EVAL"] == "1", "Set TEST_RUNNER_SOLO_STORY_EVAL=1 to run the evaluation"
    )
)
struct SoloStoryEvaluationTests {
    @MainActor
    private final class Written {
        var talks: [AdventureTalk] = []
        var scenes: [AdventureScenes] = []

        func add(_ talk: AdventureTalk) { talks.append(talk) }
        func add(_ scene: AdventureScenes) { scenes.append(scene) }
    }

    private func isGerman(_ text: String) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        return recognizer.dominantLanguage == .german
    }

    private func texts(of scenes: AdventureScenes) -> [String?] {
        [
            scenes.road, scenes.roadSuccess, scenes.roadFailure, scenes.detourName, scenes.detour, scenes.clueName, scenes.clueText,
            scenes.approach, scenes.trapFound, scenes.trapSprung, scenes.quietEntry, scenes.noticed, scenes.hiddenFound,
            scenes.hiddenMissed
        ]
    }

    @Test(
        "With the on-device model a huge story has its conversations, scenes and checks",
        .enabled(if: SystemLanguageModel.default.availability == .available, "Apple Intelligence is not available")
    )
    func storyQuality() async throws {
        let root = try await MockRoot.importTestData()
        // The first request of a test process fails in the simulator: let it be one that does not count.
        _ = try? await AdventureWriterModel.onDevice.respond(instructions: "Answer with one word.", prompt: "Hello")
        var tally = EvaluationTally()

        for (run, fixture) in AdventureGeneratorFixture.all.enumerated() {
            var settings = AdventureGeneratorSettings()
            settings.kind = fixture.kind
            settings.idea = fixture.idea
            var coMaster = CoMasterSettings()
            coMaster.story = .huge
            settings.coMaster = coMaster
            settings.locationCount = 2
            settings.model = .onDevice
            settings.language = try #require(OutputLanguage.supported.first { $0.id == "de" })
            settings.seed = UInt64(run + 1)

            let written = Written()
            var writers = AdventureGeneratorWriters.live
            writers.describe = { _, _, _ in }
            let talk = writers.talk
            writers.talk = { request in
                let result = try await talk(request)
                await written.add(result)
                return result
            }
            let scenes = writers.scenes
            writers.scenes = { request in
                let result = try await scenes(request)
                await written.add(result)
                return result
            }

            let outcome: AdventureGeneratorOutcome
            do {
                let outline = try await AdventureOutlineWriter().write(settings.outlineRequest(language: "German"))
                outcome = try await root.generateAdventure(outline: outline, settings: settings, writers: writers) { _ in }
            } catch {
                tally.check(false, "\(fixture.name): not generated, \(error.localizedDescription)")
                continue
            }

            for (index, talk) in written.talks.enumerated() {
                let name = "\(fixture.name) talk \(index)"
                tally.check(talk.person != nil, "\(name): nobody")
                tally.check(talk.greeting != nil, "\(name): no greeting")
                tally.check(talk.exchanges.count >= 3, "\(name): \(talk.exchanges.count) questions")
                tally.check(talk.secret != nil, "\(name): no secret")
                let text = talk.exchanges.map { "\($0.question) \($0.answer)" }.joined(separator: " ")
                tally.check(isGerman(text), "\(name): not German, \(text)")
                print("SOLO \(name): \(talk.person ?? "-") | \(talk.greeting ?? "-")")
                for exchange in talk.exchanges { print("SOLO   \(exchange.question) -> \(exchange.answer)") }
                print("SOLO   secret: \(talk.secret ?? "-")")
            }
            for (index, scenes) in written.scenes.enumerated() {
                let name = "\(fixture.name) scenes \(index)"
                let all = texts(of: scenes)
                let count = all.compactMap(\.self).count
                tally.check(count >= 10, "\(name): \(count) of \(all.count) written")
                tally.check(isGerman(all.compactMap(\.self).joined(separator: " ")), "\(name): not German")
                print("SOLO \(name): \(all.map { $0 ?? "-" }.joined(separator: " | "))")
            }

            let tree = try #require(root.coMasterTree(for: outcome.adventureId))
            let checks = tree.allNodes.flatMap(\.checks)
            tally.check(tree.reachableIds.count == tree.allNodes.count, "\(fixture.name): steps nothing leads to")
            tally.check(checks.count >= 8, "\(fixture.name): \(checks.count) checks")
            tally.check(Set(tree.allNodes.flatMap(\.mapIds)).count >= 5, "\(fixture.name): no world")
            print("SOLO \(fixture.name): \(tree.allNodes.count) steps, \(checks.map(\.title))")
        }

        for failure in tally.failures { print("SOLO FAILED \(failure)") }
        print("SOLO summary: \(tally.held)/\(tally.checked)")
        #expect(tally.rate >= AdventureGeneratorEvaluationConfiguration.passRateThreshold, "\(tally.failures)")
    }
}

#endif
