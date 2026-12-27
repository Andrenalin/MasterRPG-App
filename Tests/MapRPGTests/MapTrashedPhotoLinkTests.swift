// @copyright André Trettin

#if canImport(Testing)
import Foundation
import Testing

@testable import CoreRPG
@testable import MapRPG
@testable import PhotoRPG

/// A deleted map stays in the trash until the next launch removes it. It is no reason to ask
/// whether its photo shall be removed, neither before nor after that launch.
@MainActor
struct MapTrashedPhotoLinkTests {
    private struct Fixture {
        let root: MapRootModel
        let mapId: UUID
        let photoId: UUID

        var mapRow: ItemRowModel { ItemRowModel(itemId: mapId, typeId: .map) }
        var photoRow: ItemRowModel { ItemRowModel(itemId: photoId, typeId: .photo) }
    }

    private func makeFixture() async throws -> Fixture {
        let root = try await MockRoot.emptyRoot()
        // Maps and photos share one link register, as in the app; each test root has its own.
        root.photoRoot.itemControllable.itemDataModel.linkRegisterController = root.itemController.linkRegisterController

        let photoId = await root.photoRoot.itemControllable.addNew(type: .item)
        let mapId = await root.itemController.addNew(type: .item)
        root.editController.add(photoId: photoId, itemId: mapId)
        try #require(root.itemController.itemSync(for: mapId)?.photoId == photoId)
        return Fixture(root: root, mapId: mapId, photoId: photoId)
    }

    /// What the delete panel shows for the photo.
    private func photoTree(_ fixture: Fixture) -> [RemoveLinkTreeModel] {
        RemoveEntryListModel.linkTree(itemControllable: fixture.root.photoRoot.itemControllable, removeItems: [fixture.photoRow])
    }

    private func deleteMap(_ fixture: Fixture) {
        let edit = fixture.root.editController
        edit.confirmRemoval(of: edit.collectionItemsForRemoval(for: [fixture.mapRow]), keeping: [], forceSave: true)
    }

    @Test func photoOfADeletedMapIsRemovedWithoutMarking() async throws {
        let fixture = try await makeFixture()
        #expect(photoTree(fixture).map(\.canRemove) == [false, false], "the map uses the photo")

        deleteMap(fixture)
        try #require(fixture.root.itemController.itemSync(for: fixture.mapId)?.isHidden == true)

        let row = try #require(photoTree(fixture).first)
        #expect(photoTree(fixture).count == 1, "no row for the deleted map")
        #expect(row.counter == 0)
        #expect(row.canRemove)
    }

    @Test func photoOfADeletedMapIsRemovedWithoutMarkingAfterARestart() async throws {
        let fixture = try await makeFixture()
        deleteMap(fixture)

        // What the next launch does with the trash.
        await fixture.root.rootController.itemDataCleanup()
        try #require(fixture.root.itemController.itemSync(for: fixture.mapId) == nil)

        #expect(photoTree(fixture).map(\.canRemove) == [true])
    }

    @Test func restoredMapUsesItsPhotoAgain() async throws {
        let fixture = try await makeFixture()
        deleteMap(fixture)

        fixture.root.editController.restore(itemId: fixture.mapId, forceSave: true)

        #expect(photoTree(fixture).map(\.canRemove) == [false, false])
    }
}
#endif
