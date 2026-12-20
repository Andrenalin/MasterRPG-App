// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import SwiftUI
import Testing

@testable import MapRPG

@MainActor
@Suite("The cover tile as a type of the map editor, and the actions of a room")
struct MapCoverAndFloorTests {
    private static let corners = [CGPoint(x: 10, y: 10), CGPoint(x: 90, y: 10), CGPoint(x: 90, y: 90), CGPoint(x: 10, y: 90)]

    @Test("The cover tile is drawn with the points of the tile and is no entry of the map")
    func drawingTheCover() throws {
        let context = makeContext()
        context.controller.changeDrawingType(.cover, editorModel: context.session)
        let id = try #require(context.controller.addEntry(editorModel: context.session))
        for point in Self.corners {
            context.controller.releaseAction(at: point, map: context.map, editorModel: context.session, hasEditableEntry: true)
        }

        let copy = try #require(context.session.workingCopy)
        #expect(id == copy.displayConfig.id)
        #expect(copy.displayConfig.tileCoordinates == Self.corners)
        #expect(copy.entries.isEmpty, "the cover tile is stored in the display configuration, not among the entries")
        #expect(context.session.editEntries.entries.first?.roomType == .cover)
        #expect(context.session.entries.entries.isEmpty)
        #expect(MapEditorEntryHeader.entries(in: copy, type: .cover).map(\.id) == [id])
        #expect(MapEditorEntryHeader.entries(in: copy, type: .room).isEmpty)
    }

    @Test("A map has one cover tile: another is not started while it has points")
    func oneCoverTile() throws {
        let context = makeContext(tile: Self.corners)
        context.controller.changeDrawingType(.cover, editorModel: context.session)

        #expect(context.controller.addEntry(editorModel: context.session) == nil)
        #expect(context.session.workingCopy?.displayConfig.tileCoordinates == Self.corners)
    }

    @Test("Moving a point of the cover tile writes it into the tile coordinates")
    func editingTheCover() throws {
        let context = makeContext(tile: Self.corners)
        context.controller.changeDrawingType(.cover, editorModel: context.session)
        let copy = try #require(context.session.workingCopy)
        let id = try #require(MapEditorEntryHeader.entries(in: copy, type: .cover).first?.id)
        context.controller.beginEditingEntry(id, editorModel: context.session)
        #expect(context.session.editEntries.entries.first?.coordinates == Self.corners)

        var moved = try #require(context.session.editEntries.entries.first)
        moved.coordinates[2] = CGPoint(x: 120, y: 120)
        context.session.editEntries.setEntry(entry: moved)
        context.controller.commitEntryCoordinates(entryId: id, editorModel: context.session)

        #expect(context.session.workingCopy?.displayConfig.tileCoordinates[2] == CGPoint(x: 120, y: 120))
    }

    @Test("Deleting the cover tile clears the tile coordinates, ends its editing and is one undo step")
    func deletingTheCover() throws {
        let context = makeContext(tile: Self.corners)
        context.controller.changeDrawingType(.cover, editorModel: context.session)
        let copy = try #require(context.session.workingCopy)
        let id = try #require(MapEditorEntryHeader.entries(in: copy, type: .cover).first?.id)
        context.controller.beginEditingEntry(id, editorModel: context.session)

        #expect(context.controller.deleteCover(editorModel: context.session))
        #expect(context.session.workingCopy?.displayConfig.tileCoordinates.isEmpty == true)
        #expect(context.session.editEntries.entries.isEmpty)
        #expect(context.controller.editController.editorModel.sheetEditorModel.entryId == nil)
        #expect(!context.controller.deleteCover(editorModel: context.session), "there is nothing left to delete")

        #expect(context.controller.undo(editorModel: context.session))
        #expect(context.session.workingCopy?.displayConfig.tileCoordinates == Self.corners)
    }

    @Test("Undo of an edit of the cover tile brings the cover tile back as the entry being edited")
    func undoKeepsTheCoverEdited() throws {
        let context = makeContext()
        context.controller.changeDrawingType(.cover, editorModel: context.session)
        let id = try #require(context.controller.addEntry(editorModel: context.session))
        context.controller.releaseAction(at: Self.corners[0], map: context.map, editorModel: context.session, hasEditableEntry: true)
        context.controller.releaseAction(at: Self.corners[1], map: context.map, editorModel: context.session, hasEditableEntry: true)

        #expect(context.controller.undo(editorModel: context.session))

        #expect(context.session.drawingType == .cover)
        #expect(context.controller.editController.editorModel.sheetEditorModel.entryId == id)
        #expect(context.session.editEntries.entries.first?.coordinates == [Self.corners[0]])
    }

    @Test("Deleting a room removes it, ends its editing and is one undo step; a wall is not deleted as a room")
    func deletingARoom() throws {
        let context = makeContext()
        let room = try #require(context.controller.addEntry(editorModel: context.session))
        for point in Self.corners {
            context.controller.releaseAction(at: point, map: context.map, editorModel: context.session, hasEditableEntry: true)
        }
        context.controller.changeDrawingType(.wall, editorModel: context.session)
        let wall = try #require(context.controller.addEntry(editorModel: context.session))
        #expect(!context.controller.deleteRoom(entryId: wall, editorModel: context.session))

        context.controller.changeDrawingType(.room, editorModel: context.session)
        context.controller.beginEditingEntry(room, editorModel: context.session)
        #expect(context.controller.deleteRoom(entryId: room, editorModel: context.session))

        #expect(context.session.workingCopy?.entries.contains { $0.id == room } == false)
        #expect(context.session.editEntries.entries.isEmpty)
        #expect(!context.session.entries.entries.contains { $0.id == room })
        #expect(context.controller.editController.editorModel.sheetEditorModel.entryId == nil)

        #expect(context.controller.undo(editorModel: context.session))
        #expect(context.session.workingCopy?.entries.first { $0.id == room }?.coordinates.count == 4)
    }

    @Test("A room takes a floor texture, and loses it again, each one undo step")
    func floorTexture() throws {
        let context = makeContext()
        let room = try #require(context.controller.addEntry(editorModel: context.session))
        for point in Self.corners {
            context.controller.releaseAction(at: point, map: context.map, editorModel: context.session, hasEditableEntry: true)
        }
        let textureId = MapSystemTexture.id(of: .allCases[0])

        #expect(context.controller.setFloorTexture(textureId, entryId: room, editorModel: context.session))
        #expect(context.session.workingCopy?.entries.first { $0.id == room }?.textureId == textureId)
        #expect(context.session.editEntries.entries.first?.textureId == textureId, "the entry being edited does not write the old texture back")
        #expect(context.session.floorRooms.map(\.id) == [room])
        #expect(!context.controller.setFloorTexture(textureId, entryId: room, editorModel: context.session), "nothing changed")

        context.controller.commitEntryCoordinates(entryId: room, editorModel: context.session)
        #expect(context.session.workingCopy?.entries.first { $0.id == room }?.textureId == textureId)

        #expect(context.controller.setFloorTexture(nil, entryId: room, editorModel: context.session))
        #expect(context.session.floorRooms.isEmpty)
        #expect(context.controller.undo(editorModel: context.session))
        #expect(context.session.workingCopy?.entries.first { $0.id == room }?.textureId == textureId)
    }

    @Test("Only a room has a floor texture")
    func wallHasNoFloor() throws {
        let context = makeContext()
        context.controller.changeDrawingType(.wall, editorModel: context.session)
        let wall = try #require(context.controller.addEntry(editorModel: context.session))

        #expect(!context.controller.setFloorTexture(UUID(), entryId: wall, editorModel: context.session))
    }

    @Test("The texture of a room is among the textures a map loads")
    func floorTexturesAreLoaded() {
        let photoId = UUID()
        let room = MapEntryModel(id: UUID(), name: "", content: "", coordinates: Self.corners, textureId: photoId)
        let fill = MapEntryModel(id: UUID(), name: "", content: "", coordinates: [], roomType: .fill, textureId: UUID())

        #expect(MapStructureTextureStore.textureIds(of: [room, fill]) == [photoId])
    }

    @Test("A floor is tiled unless the room needs more repeats than the budget allows")
    func floorTiling() {
        let side = MapRoomFloor.tileSide(forCanvas: CGSize(width: 3000, height: 1500))
        #expect(side == 240)
        #expect(MapRoomFloor.isTiled(roomBounds: CGRect(x: 0, y: 0, width: 1000, height: 1000), tileSide: side))
        #expect(!MapRoomFloor.isTiled(roomBounds: CGRect(x: 0, y: 0, width: 100_000, height: 100_000), tileSide: side))
        #expect(!MapRoomFloor.isTiled(roomBounds: CGRect(x: 0, y: 0, width: 10, height: 10), tileSide: 0))
    }

    private struct Context {
        let controller: MapEditController
        let session: MapEditorSession
        let map: MapModel
    }

    private func makeContext(tile: [CGPoint] = []) -> Context {
        let map = MapModel(
            id: UUID(),
            name: "Cover Test Map",
            entries: [],
            displayConfig: DisplayConfigModel(
                id: UUID(),
                tileCoordinates: tile,
                border: DisplayBorderViewModel(id: UUID())
            ),
            width: 400,
            height: 400,
            mapPins: []
        )
        let root = MapRootModel.previewFixture(models: [map])
        root.editController.setCurrentItem(model: map)
        let controller = MapEditController(editController: root.editController)
        let session = MapEditorSession(
            map: map,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 400, height: 400),
            configuration: MapEditorConfiguration(mode: .edit, displayMode: .master)
        )
        controller.prepareWorkingCopy(from: map, editorModel: session)
        session.resetEntries(newEntries: map.entries, map: map, appliesFocus: false)
        controller.changeMap(map: map, currentEntryId: nil, editorModel: session)
        return Context(controller: controller, session: session, map: map)
    }
}
#endif
