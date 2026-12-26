// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import RPGResourcesDebug
import Testing

@testable import MapRPG

@MainActor
struct SheetControllerTests {
    /// A map with a photo, a room that links to a second map, a room without a link and a hex grid cell.
    private func makeLinkedMap(in root: MapRootModel) throws -> (mapId: UUID, linkedId: UUID, photoId: UUID, hallId: UUID, yardId: UUID) {
        let ids = (mapId: UUID(), linkedId: UUID(), photoId: UUID(), hallId: UUID(), yardId: UUID())
        root.itemController.replace(model: MapModel(id: ids.linkedId, name: "Cellar"), isInsert: true)
        let link = root.linkController.generateLink(itemId: ids.linkedId)
        let entries = [
            MapEntryModel.fixture(id: ids.hallId, name: "Hall", content: "Stairs down \(link)"),
            MapEntryModel.fixture(id: ids.yardId, name: "Yard", content: "Nothing"),
            MapEntryModel.fixture(name: "Cell", isHexGrid: true)
        ]
        root.itemController.replace(model: MapModel(id: ids.mapId, name: "Keep", entries: entries), isInsert: true)
        root.linkController.validateLinks(on: ids.mapId)
        try #require(root.itemController.itemSync(for: ids.mapId)?.entries.count == 3)
        return ids
    }

    @Test func mapSheetBasic() async throws {
        let root = try await MockRoot.importTestData()

        let sut = SheetController(itemController: root.itemController)
        let itemId = root.itemController.itemDataModel.items.first
        try #require(itemId != nil)

        let rootManager = RootManager(anyRoot: root)

        let model = sut.sheet(root: rootManager, itemId: itemId!, destination: nil, level: 0, isShown: true, isEditor: false)

        #expect(model.isShown == true)
        #expect(model.level == 0)
        #expect(model.sheetType == SheetModelType.item)
        #expect(model.source.itemId == itemId)
        #expect(!model.name.isEmpty)
    }

    @Test("A map with a photo shows it inline; one without shows none")
    func mapSheetWithPhoto() async throws {
        let root = try await MockRoot.importTestData()
        let fixture = try makeLinkedMap(in: root)
        // Set after the link validation, which clears a photo that is not in the library.
        root.itemController.itemOrEmpty(for: fixture.mapId).photoId = fixture.photoId
        let sut = SheetController(itemController: root.itemController)

        let model = sut.sheet(root: RootManager(anyRoot: root), itemId: fixture.mapId, destination: nil, level: 0, isShown: true, isEditor: false)
        let linked = sut.sheet(root: RootManager(anyRoot: root), itemId: fixture.linkedId, destination: nil, level: 0, isShown: true, isEditor: false)

        let photo = try #require(model.inlineEntries.first)
        #expect(model.inlineEntries.count == 1)
        #expect(photo.sheetType == SheetModelType.photo)
        #expect(photo.source.itemId == fixture.photoId)
        #expect(photo.level == 0)
        #expect(linked.inlineEntries.isEmpty)
    }

    @Test("The sheet has one row per room, and none for a hex grid cell")
    func mapSheetEntries() async throws {
        let root = try await MockRoot.importTestData()
        let fixture = try makeLinkedMap(in: root)
        let sut = SheetController(itemController: root.itemController)

        let model = sut.sheet(root: RootManager(anyRoot: root), itemId: fixture.mapId, destination: nil, level: 0, isShown: true, isEditor: false)

        #expect(model.entries.map(\.source.entryId) == [fixture.hallId, fixture.yardId])
        #expect(model.entries.map(\.name) == ["Hall", "Yard"])
        #expect(model.entries.allSatisfy { $0.level == 0 })
    }

    @Test func mapSheetUpdateKeepsHexGridOut() async throws {
        let root = try await MockRoot.importTestData()

        let sut = SheetController(itemController: root.itemController)
        let itemId = try #require(root.itemController.itemDataModel.items.first)
        let rootManager = RootManager(anyRoot: root)
        let sheet = sut.sheet(root: rootManager, itemId: itemId, destination: nil, level: 0, isShown: true, isEditor: true)

        let item = try #require(root.itemController.itemSync(for: itemId))
        root.editController.createHexMap(model: item, hexMapScale: 0)
        try #require(item.entries.contains { $0.isHexGrid })

        sut.update(root: rootManager, sheetModel: sheet, isEditor: true)

        let hexIds = Set(item.entries.filter(\.isHexGrid).map(\.id))
        #expect(!sheet.entries.contains { $0.source.entryId.map(hexIds.contains) == true })
    }

    @Test("A linked map is one hidden, folded sheet a level down")
    func mapSheetWithLinks() async throws {
        let root = try await MockRoot.importTestData()
        let fixture = try makeLinkedMap(in: root)
        let sut = SheetController(itemController: root.itemController)

        let entries = sut.sheetEntries(root: RootManager(anyRoot: root), itemId: fixture.mapId, level: 0, moduleDepth: 0, isEditor: false)

        try #require(entries.count == 2)
        #expect(entries[0].entries.count == 1)
        let link = try #require(entries[0].entries.first)
        #expect(link.source.itemId == fixture.linkedId)
        #expect(link.source.typeId == NetworkModules.map)
        #expect(link.isShown == false) // Links default to hidden
        #expect(link.level == 1)
        #expect(link.isFolded)
        #expect(entries[1].entries.isEmpty)
    }

    @Test func mapSheetIsShownPropagation() async throws {
        let root = try await MockRoot.importTestData()

        let sut = SheetController(itemController: root.itemController)
        let itemId = root.itemController.itemDataModel.items.first
        try #require(itemId != nil)

        let modelShown = sut.sheet(root: RootManager(anyRoot: root), itemId: itemId!, destination: nil, level: 0, isShown: true, isEditor: false)
        #expect(modelShown.isShown == true)

        let modelHidden = sut.sheet(root: RootManager(anyRoot: root), itemId: itemId!, destination: nil, level: 0, isShown: false, isEditor: false)
        #expect(modelHidden.isShown == false)
    }

    @Test func mapSheetLevelLimit() async throws {
        let root = try await MockRoot.importTestData()

        let sut = SheetController(itemController: root.itemController)
        let itemId = root.itemController.itemDataModel.items.first
        try #require(itemId != nil)

        // Test isFolded at moduleDepth >= 1
        let modelFolded = sut.sheet(root: RootManager(anyRoot: root), itemId: itemId!, destination: nil, level: 0, isShown: true, moduleDepth: 1, isEditor: false)
        #expect(modelFolded.isFolded == true)
        #expect(modelFolded.entries.isEmpty)

        let modelNotFolded = sut.sheet(root: RootManager(anyRoot: root), itemId: itemId!, destination: nil, level: 0, isShown: true, moduleDepth: 0, isEditor: false)
        #expect(modelNotFolded.isFolded == false)

        // Test isFolded in editor mode at level > 0
        let modelFoldedEditor = sut.sheet(root: RootManager(anyRoot: root), itemId: itemId!, destination: nil, level: 1, isShown: true, moduleDepth: 0, isEditor: true)
        #expect(modelFoldedEditor.isFolded == true)
        #expect(modelFoldedEditor.entries.isEmpty)
    }

    @Test func mapSheetDestination() async throws {
        let root = try await MockRoot.importTestData()

        let sut = SheetController(itemController: root.itemController)
        let itemId = root.itemController.itemDataModel.items.first
        try #require(itemId != nil)

        let destination = ItemRowModel(itemId: Foundation.UUID(), typeId: NetworkModules.map)
        let model = sut.sheet(root: RootManager(anyRoot: root), itemId: itemId!, destination: destination, level: 0, isShown: true, isEditor: false)

        #expect(model.destination.itemId == destination.itemId)
    }

    @Test func mapUpdateRefreshesChangedFieldsAndEntries() async throws {
        let root = try await MockRoot.importTestData()
        let rootManager = RootManager(anyRoot: root)
        let sut = SheetController(itemController: root.itemController)
        let itemId = UUID()
        let originalPhotoId = UUID()
        let updatedPhotoId = UUID()
        let keptEntry = MapEntryModel.fixture(name: "Old Room", content: "Old notes")
        let removedEntry = MapEntryModel.fixture(name: "Removed Room", content: "Gone")

        root.itemController.replace(
            model: MapModel(
                id: itemId,
                name: "Old Map",
                description: "Old description",
                entries: [keptEntry, removedEntry],
                photoId: originalPhotoId
            ),
            isInsert: true
        )

        let sheetModel = sut.sheet(root: rootManager, itemId: itemId, destination: nil, level: 0, isShown: true, isEditor: false)

        var updatedEntry = keptEntry
        updatedEntry.name = "Updated Room"
        updatedEntry.content = "Updated notes"
        let newEntry = MapEntryModel.fixture(name: "New Room", content: "Fresh notes")
        let item = root.itemController.itemOrEmpty(for: itemId)
        item.name = "Updated Map"
        item.description = "Updated description"
        item.photoId = updatedPhotoId
        item.entries = [updatedEntry, newEntry]

        sut.update(root: rootManager, sheetModel: sheetModel, isEditor: false)

        #expect(sheetModel.name == "Updated Map")
        #expect(sheetModel.description == "Updated description")
        #expect(sheetModel.inlineEntries.map(\.source.itemId) == [updatedPhotoId])
        #expect(sheetModel.entries.map(\.source.entryId).contains(keptEntry.id))
        #expect(!sheetModel.entries.map(\.source.entryId).contains(removedEntry.id))
        #expect(sheetModel.entries.map(\.source.entryId).contains(newEntry.id))
        #expect(sheetModel.entries.first { $0.source.entryId == keptEntry.id }?.name == "Updated Room")
        #expect(sheetModel.entries.first { $0.source.entryId == keptEntry.id }?.description == "Updated notes")
    }

    @Test func mapUpdateLeavesFoldedEntriesCollapsed() async throws {
        let root = try await MockRoot.importTestData()
        let rootManager = RootManager(anyRoot: root)
        let sut = SheetController(itemController: root.itemController)
        let itemId = UUID()

        root.itemController.replace(
            model: MapModel(
                id: itemId,
                name: "Folded Map",
                description: "Folded description",
                entries: [MapEntryModel.fixture(name: "Hidden", content: "Hidden notes")]
            ),
            isInsert: true
        )

        let sheetModel = sut.sheet(root: rootManager, itemId: itemId, destination: nil, level: 0, isShown: true, moduleDepth: 1, isEditor: false)
        root.itemController.itemOrEmpty(for: itemId).name = "Folded Updated"

        sut.update(root: rootManager, sheetModel: sheetModel, isEditor: false)

        #expect(sheetModel.name == "Folded Updated")
        #expect(sheetModel.isFolded)
        #expect(sheetModel.entries.isEmpty)
    }
}
#endif
