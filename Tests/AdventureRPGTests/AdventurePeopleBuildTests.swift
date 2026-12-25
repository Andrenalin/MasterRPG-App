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

    @Test("A shorter name of a person means the fuller one, unless it could mean two")
    func shortNames() {
        let names = AdventureGeneratorAssembler.shortNames(among: ["Diebin", "Diebin Kora", "Wirtin", "Alte Wirtin", "Junge Wirtin"])

        #expect(names == ["diebin": "Diebin Kora"])
    }

    /// A Character with a plain entry, a calculated one and a group, for the new Characters to take over.
    private func template(in root: AdventureRootModel) -> ValueModel {
        let controller = root.characterRoot.itemController
        let group = ValueModel(id: UUID(), name: "Gear", entries: [ValueEntryModel(id: UUID(), name: "Gold", type: .number, value: "50")])
        let template = ValueModel(id: UUID(), name: "Sheet", description: "An old story", entries: [
            ValueEntryModel(id: UUID(), name: "Body", type: .number, value: "6"),
            ValueEntryModel(id: UUID(), name: "Weapon", type: .text, value: "Axe"),
            ValueEntryModel(id: UUID(), name: "Gear", type: .text, value: "", valueId: group.id),
        ])
        group.groupId = template.id
        template.entries.append(ValueEntryModel(id: UUID(), name: "Life", type: .number, value: "0"))
        template.entries[3].value = CharacterRuleSheet.linked("Body + Gold", in: [template, group])
        controller.replaceImportedModel(model: group, isInsert: true, forceSave: true)
        controller.replaceImportedModel(model: template, isInsert: true, forceSave: true)
        return template
    }

    @Test("With a template the person is asked for on it, and monsters get its entries without its values")
    func templateForPeopleAndMonsters() async throws {
        let root = try await MockRoot.importTestData()
        let template = template(in: root)
        let requests = Requests()
        var writers = writers(requests: requests)
        let people = writers.encounters
        writers.encounters = { request in
            var result = try await people(request)
            if result.newCreatures["Cult acolyte"] != nil { result.newCreatures["Cave rat"] = "A large rat." }
            return result
        }
        var settings = settings()
        settings.templateId = template.id
        settings.language = try #require(OutputLanguage.supported.first { $0.id == "de" })

        _ = try await root.generateAdventure(outline: AdventureGeneratorTests.outline(), settings: settings, writers: writers) { _ in }

        #expect(requests.all.map(\.templateId) == [template.id])
        #expect(requests.all.map(\.language) == ["German"])
        let characters = root.characterRoot.itemController
        let rat = try #require(characters.itemDataModel.items.compactMap { characters.itemSync(for: $0) as? ValueModel }
            .first { $0.name == "Cave rat" })
        #expect(rat.description == "A large rat.")
        #expect(rat.category == .monster)
        #expect(rat.parentId != nil)
        #expect(rat.entries.map(\.name) == ["Body", "Weapon", "Gear", "Life"])
        #expect(rat.entries[0].value == "0")
        #expect(rat.entries[1].value == "")
        // The formula is the rat's own and counts its own empty values.
        #expect(root.characterRoot.linkController.calculate(entry: rat.entries[3]) == "0")
        let groupId = try #require(rat.entries[2].valueId)
        #expect(groupId != template.entries[2].valueId)
        #expect((characters.itemSync(for: groupId) as? ValueModel)?.entries.map(\.value) == ["0"])
        // The template is as it was.
        #expect(template.entries[0].value == "6")
    }

    @Test("A cancelled build takes back the Characters of a template with their groups")
    func cancelledBuildKeepsNoGroups() async throws {
        let root = try await MockRoot.importTestData()
        let template = template(in: root)
        var settings = settings()
        settings.creationRuleId = nil
        settings.templateId = template.id
        let characters = root.characterRoot.itemController
        let before = characters.itemDataModel.items.count

        let task = Task { @MainActor in
            try await root.generateAdventure(
                outline: AdventureGeneratorTests.outline(), settings: settings, writers: AdventureGeneratorTests.writers()
            ) { progress in
                // The Characters are saved by now.
                if progress.step == .saving { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        _ = try? await task.value

        #expect(characters.itemDataModel.items.count == before)
    }
}
#endif
