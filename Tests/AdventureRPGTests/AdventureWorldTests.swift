// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG
@testable import MapRPG

@Suite("The Adventures of a world")
@MainActor
struct AdventureWorldTests {
    private static func map(_ name: String, in root: AdventureRootModel, places: [String] = []) -> MapModel {
        let entries = places.map {
            MapEntryModel(
                id: UUID(), name: $0, content: "About \($0).",
                coordinates: [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10)], isShown: true
            )
        }
        let map = MapModel(id: UUID(), name: name, description: "A wide land.", category: .landscape, entries: entries)
        root.mapRoot.itemController.replaceImportedModel(model: map, isInsert: true, forceSave: true)
        return map
    }

    @Test("Every map of a world has its Adventure in the world's folder, linked from the one it was opened from")
    func writesTheWorld() async throws {
        let root = AdventureRootModel.previewFixture(models: [])
        let world = Self.map("Aventir", in: root, places: ["1. Highgate"])
        let membership = try #require(await root.createWorldAdventure(ofMap: world.id, mapFolderId: nil))
        await root.mapRoot.setWorldMembership(membership, ofMap: world.id)

        let adventure = try #require(root.itemController.itemSync(for: membership.adventureId))
        #expect(root.itemController.itemSync(for: membership.adventureFolderId)?.name == "Aventir")
        #expect(adventure.parentId == membership.adventureFolderId)
        // The overview and the city.
        #expect(adventure.entries.count == 2)
        #expect(adventure.entries.last?.name == "Highgate")
        #expect(adventure.entries.last?.content.localizedStandardContains(world.id.uuidString) == true)

        let region = Self.map("Westmark", in: root)
        let child = try #require(await root.writeWorldAdventure(ofMap: region.id, openedFrom: world.id))
        await root.mapRoot.setWorldMembership(child, ofMap: region.id)

        #expect(child.adventureId != membership.adventureId)
        #expect(child.adventureFolderId == membership.adventureFolderId)
        #expect(root.itemController.itemSync(for: child.adventureId)?.parentId == membership.adventureFolderId)
        let parent = try #require(root.itemController.itemSync(for: membership.adventureId))
        #expect(parent.entries.count == 3)
        #expect(parent.entries.last?.content.localizedStandardContains(region.id.uuidString) == true)

        // Linked again, nothing is added.
        let again = try #require(await root.writeWorldAdventure(ofMap: region.id, openedFrom: world.id))
        #expect(again.adventureId == child.adventureId)
        #expect(root.itemController.itemSync(for: membership.adventureId)?.entries.count == 3)
    }

    @Test("A map outside a world gets no Adventure")
    func leavesOtherMapsAlone() async {
        let root = AdventureRootModel.previewFixture(models: [])
        let first = Self.map("Somewhere", in: root)
        let second = Self.map("Elsewhere", in: root)

        #expect(await root.writeWorldAdventure(ofMap: second.id, openedFrom: first.id) == nil)
    }
}
#endif
