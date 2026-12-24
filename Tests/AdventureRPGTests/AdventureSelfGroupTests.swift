// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import Foundation
import Testing

@testable import AdventureRPG
import CoreRPG

/// A group entry that leads back to an Adventure which is already being walked. The Solo Game
/// generator wrote such entries, and deleting that Adventure never ended.
@MainActor
@Suite("Adventure group entry that points back")
struct AdventureSelfGroupTests {
    @Test("Deleting an Adventure whose entries point at itself ends and removes it", .timeLimit(.minutes(3)))
    func deleteSelfGroup() async throws {
        let root = try await MockRoot.importTestData()
        let id = UUID()
        let entries = (1...3).map { AdventureEntryModel(id: UUID(), name: "Step \($0)", content: "", adventureId: id) }
        root.itemController.replaceImportedModel(model: AdventureModel(id: id, name: "Solo", entries: entries), isInsert: true, forceSave: true)

        await root.editController.delete(itemId: id)

        #expect(root.itemController.itemSync(for: id) == nil)
    }

    @Test("Deleting two Adventures that are each other's group ends and removes both", .timeLimit(.minutes(3)))
    func deleteGroupCycle() async throws {
        let root = try await MockRoot.importTestData()
        let first = UUID()
        let second = UUID()
        for (id, other) in [(first, second), (second, first)] {
            let entry = AdventureEntryModel(id: UUID(), name: "Group", content: "", adventureId: other)
            root.itemController.replaceImportedModel(model: AdventureModel(id: id, name: "Cycle", entries: [entry]), isInsert: true, forceSave: true)
        }

        await root.editController.delete(itemId: first)

        #expect(root.itemController.itemSync(for: first) == nil)
        #expect(root.itemController.itemSync(for: second) == nil)
    }

    @Test("A stored group link to the Adventure itself is dropped on reading; other groups stay")
    func readingDropsSelfGroup() throws {
        let id = UUID()
        let other = UUID()
        let entries = [
            AdventureEntryModel(id: UUID(), name: "Self", content: "", adventureId: id),
            AdventureEntryModel(id: UUID(), name: "Group", content: "", adventureId: other)
        ]
        let stored = AdventureModel(id: id, name: "Solo", entries: entries)

        let decoded = try JSONDecoder().decode(AdventureModel.self, from: JSONEncoder().encode(stored))
        let fetched = AdventureSnapshot(stored).makeModel()

        #expect(decoded.entries.map(\.adventureId) == [nil, other])
        #expect(fetched.entries.map(\.adventureId) == [nil, other])
        #expect(decoded.entries.map(\.name) == ["Self", "Group"])
        #expect(decoded.entries_.update == stored.entries_.update, "reading is not an edit")
    }
}
#endif
