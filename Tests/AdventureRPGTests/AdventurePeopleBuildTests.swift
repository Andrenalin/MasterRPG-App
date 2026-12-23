// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG
@testable import CharacterRPG
@testable import GeneratorRPG
@testable import MapRPG
@testable import TableRPG

/// A generated Adventure whose new people are made from the character Rules.
@MainActor
@Suite("Adventure generator: people from Rules")
struct AdventurePeopleBuildTests {
    private func writers(requests: Requests) -> AdventureGeneratorWriters {
        var writers = AdventureGeneratorTests.writers()
        let encounters = writers.encounters
        writers.encounters = { request in
            var result = try await encounters(request)
            if result.newCreatures["Cult acolyte"] != nil { result.people["Cult acolyte"] = AdventurePerson(isFoe: true) }
            return result
        }
        writers.person = { characters, request in
            requests.all.append(request)
            let model = ValueModel(id: UUID(), name: request.name, category: .monster)
            characters.itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
            requests.ids.append(model.id)
            return model.id
        }
        return writers
    }

    @MainActor
    private final class Requests {
        var all: [AdventurePersonRequest] = []
        var ids: [UUID] = []
    }

    private func settings() -> AdventureGeneratorSettings {
        var settings = AdventureGeneratorSettings()
        settings.size = .small
        settings.partyLevel = 4
        settings.creationRuleId = UUID()
        return settings
    }

    @Test("A new person is made from the Rule once, at a level near the party's, and stands in the Adventure's folder")
    func personFromRule() async throws {
        let root = try await MockRoot.importTestData()
        let requests = Requests()

        let id = try await root.generateAdventure(
            outline: AdventureGeneratorTests.outline(), settings: settings(), writers: writers(requests: requests)
        ) { _ in }.adventureId

        #expect(requests.all.count == 1)
        let request = try #require(requests.all.first)
        #expect((4...6).contains(request.level))
        #expect(request.concept.contains("foe"))
        let personId = try #require(requests.ids.first)
        let person = try #require(root.characterRoot.itemController.itemSync(for: personId) as? ValueModel)
        #expect(person.parentId != nil)
        let adventure = try #require(root.itemController.itemSync(for: id))
        #expect(adventure.entries.contains { $0.content.contains(personId.uuidString) })
    }

    @Test("Without a creation Rule no person is made from it")
    func withoutRule() async throws {
        let root = try await MockRoot.importTestData()
        let requests = Requests()
        var settings = settings()
        settings.creationRuleId = nil

        _ = try await root.generateAdventure(
            outline: AdventureGeneratorTests.outline(), settings: settings, writers: writers(requests: requests)
        ) { _ in }

        #expect(requests.all.isEmpty)
    }
}
#endif
