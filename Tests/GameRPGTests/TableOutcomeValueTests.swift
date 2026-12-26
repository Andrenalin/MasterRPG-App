// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
import Foundation
import Testing

@testable import CharacterRPG
@testable import GameRPG
@testable import TableRPG

/// "Edit as Sheet" of a generated outcome and "Save outcome as value", which writes it into the library.
@MainActor
@Suite("Generated outcome as a value")
struct TableOutcomeValueTests {

    private struct Generation {
        var game: GameRoot
        var model: TableGenerationModel
        var controller: TableGenerationController
    }

    /// A rolled outcome of one Table with its sheet editor open.
    private func makeGeneration() async throws -> Generation {
        let game = try await MockRoot.createGameRoot()
        let entry = TableEntryModel(id: UUID(), name: "1", content: "Mace")
        let table = TableModel(id: UUID(), name: "Weapon", entries: [entry])
        game.tableRoot.itemController.replace(model: table, isInsert: true)
        let controller = game.tableRoot.generationController
        let model = controller.makeModel(itemId: table.id)
        controller.select(entryId: entry.id, in: model.root, model: model)
        controller.beginEditingOutcomeSheet(model: model)
        // What the sheet view does when it appears.
        model.outcomeEditingSession?.sheetRootModel.reconcileIfNeeded()
        return Generation(game: game, model: model, controller: controller)
    }

    private func setRows(_ rows: [(name: String, content: String)], in session: SimpleSheetEditingSession) {
        guard let result = session.resultModel else { return }
        let entries = rows.map { SimpleEntryModel(name: $0.name, content: $0.content) }
        session.rootController.itemControllable.replace(model: SimpleModel(id: result.id, entries: entries), isInsert: false, forceSave: false)
    }

    @Test("The rows of the sheet become the outcome", arguments: [
        ([], ""),
        ([("", "")], ""),
        ([("Loot", "Sword")], "Sword"),
        ([("Loot", "")], "Loot"),
        ([("Loot", "Sword"), ("Foe", "Goblin"), ("", "Night"), ("", "")], "Loot: Sword\nFoe: Goblin\nNight")
    ] as [([(String, String)], String)])
    func flattening(rows: [(String, String)], outcome: String) async throws {
        let generation = try await makeGeneration()
        let session = try #require(generation.model.outcomeEditingSession)
        setRows(rows.map { (name: $0.0, content: $0.1) }, in: session)

        generation.controller.endEditingOutcomeSheet(model: generation.model)

        #expect(generation.model.editedOutcome == outcome)
        #expect(generation.model.summary?.value == outcome)
        #expect(!generation.model.isEditingOutcomeSheet)
        #expect(generation.model.outcomeEditingSession === session, "reopening resumes the same sheet")
    }

    @Test("The value holds the name and the rows of the sheet, in the library also during a game", arguments: [false, true])
    func savedValue(duringGame: Bool) async throws {
        let generation = try await makeGeneration()
        let session = try #require(generation.model.outcomeEditingSession)
        let items = generation.game.characterRoot.itemController
        items.itemDataModel.isGameMode = duringGame
        defer { items.itemDataModel.isGameMode = false }

        let id = try #require(await generation.controller.addOutcomeToCharacter(session: session))

        let value = try #require(items.itemSync(for: id, noGame: true))
        #expect(value.name == "Weapon")
        #expect(value.entries.map(\.name) == ["Weapon"])
        #expect(value.entries.map(\.value) == ["Mace"])
    }
}
#endif
