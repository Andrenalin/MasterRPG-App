// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)

import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG
@testable import CharacterRPG

/// The generator without a model on the Dungeonslayers 4 Rule: random values that keep the book's limits.
@MainActor
@Suite("Character generator on the DS4 Rule", .serialized)
struct CharacterGeneratorDS4Tests {
    private func generator() async throws -> CharacterGeneratorModel {
        var steps = try await CharacterGeneratorDS4.steps()
        steps.availableModels = { [] }
        let model = CharacterGeneratorModel(steps: steps)
        model.begin()
        return model
    }

    @Test("Without a model every roll is a Character the book allows, with a name")
    func randomCharacters() async throws {
        let model = try await generator()
        #expect(model.hasActions)
        var races = Set<String>()
        var classes = Set<String>()
        var names = Set<String>()
        for _ in 0..<60 {
            let values = model.values
            #expect(CharacterGeneratorDS4.problems(of: values) == [], "\(values)")
            #expect(model.story.isEmpty)
            races.insert(values["volk"] ?? "")
            classes.insert(String((values["klasse"] ?? "").prefix { $0 != "," }))
            names.insert(model.suggestedName)
            model.rollAll()
        }
        #expect(races.count == 3)
        #expect(classes.count == 3)
        #expect(names.count > 40)
    }

    @Test("Create saves the rolled Character with calculating formulas")
    func create() async throws {
        let model = try await generator()
        let name = model.suggestedName
        let values = model.values

        model.create()

        #expect(await awaitCondition { model.createdId != nil })
        let root = try await CharacterGeneratorDS4.root()
        let character = try #require(model.createdId.flatMap { root.characterRoot.itemController.itemSync(for: $0) })
        #expect(character.name == name)
        let life = try #require(character.entries.first { $0.name == "Lebenskraft" })
        #expect(root.characterRoot.linkController.calculate(entry: life) == values["lebenskraft"])
    }
}

#endif
