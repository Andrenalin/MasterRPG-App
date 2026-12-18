// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import SwiftUI
import Testing

@testable import MapRPG

@Suite("Drawing walls, doors and windows")
struct MapStructureShapeTests {
    @Test("A line becomes a rectangle around it, thick across and as long as the line")
    func rectangleAroundALine() {
        let corners = MapStructureShape.rectangle(from: CGPoint(x: 0, y: 10), to: CGPoint(x: 100, y: 10), thickness: 6)

        #expect(corners.count == 4)
        #expect(corners[0] == CGPoint(x: 0, y: 13))
        #expect(corners[1] == CGPoint(x: 100, y: 13))
        #expect(corners[2] == CGPoint(x: 100, y: 7))
        #expect(corners[3] == CGPoint(x: 0, y: 7))
    }

    @Test("A line without length or a rectangle without thickness is no shape")
    func degenerate() {
        let point = CGPoint(x: 5, y: 5)
        #expect(MapStructureShape.rectangle(from: point, to: point, thickness: 4).isEmpty)
        #expect(MapStructureShape.rectangle(from: point, to: CGPoint(x: 50, y: 5), thickness: 0).isEmpty)
    }

    @Test("The thickness follows the map's size and is never thinner than 4")
    func thickness() {
        #expect(MapStructureShape.defaultThickness(forCanvas: CGSize(width: 3000, height: 1500)) == 20)
        #expect(MapStructureShape.defaultThickness(forCanvas: CGSize(width: 100, height: 100)) == 4)
    }
}

@MainActor
@Suite("The map editor's header and entries of a type")
struct MapEditorEntryHeaderTests {
    @Test("Previous and Next walk through the entries of the chosen type only")
    func entriesOfAType() {
        let room = MapEntryModel(id: UUID(), name: "Hall", content: "", coordinates: [])
        let wallA = MapEntryModel(id: UUID(), name: "", content: "", coordinates: [], roomType: .wall)
        let wallB = MapEntryModel(id: UUID(), name: "", content: "", coordinates: [], roomType: .wall)
        let door = MapEntryModel(id: UUID(), name: "", content: "", coordinates: [], roomType: .door)
        let map = MapModel.empty
        map.entries = [wallA, room, door, wallB]

        #expect(MapEditorEntryHeader.entries(in: map, type: .wall).map(\.id) == [wallA.id, wallB.id])
        #expect(MapEditorEntryHeader.entries(in: map, type: .room).map(\.id) == [room.id])
        #expect(MapEditorEntryHeader.entries(in: map, type: .door).map(\.id) == [door.id])
        #expect(MapEditorEntryHeader.entries(in: map, type: .window).isEmpty)
    }

    @Test("The header counts the entries of the type, and names the one being edited with its place among them")
    func subtitle() {
        let wallA = MapEntryModel(id: UUID(), name: "", content: "", coordinates: [], roomType: .wall)
        let wallB = MapEntryModel(id: UUID(), name: "", content: "", coordinates: [], roomType: .wall)
        let room = MapEntryModel(id: UUID(), name: "Hall", content: "", coordinates: [])
        let map = MapModel.empty
        map.entries = [room, wallA, wallB]

        let walls = MapEditorEntryHeader.subtitle(in: map, type: .wall, entryId: nil)
        #expect(walls.contains("2"))
        #expect(walls.localizedStandardContains(MapEditorEntryHeader.typeName(.wall)))

        let second = MapEditorEntryHeader.subtitle(in: map, type: .wall, entryId: wallB.id)
        #expect(second == "\(MapEditorEntryHeader.typeName(.wall)) 2/2")

        #expect(MapEditorEntryHeader.subtitle(in: map, type: .room, entryId: room.id) == "Hall 1/1")
    }
}

@MainActor
@Suite("Editing walls, doors and windows in the editor", .serialized)
struct MapStructureDrawingEditorTests {
    @Test("The editor edits rooms until another type is chosen, and a hex grid is not a type to choose")
    func defaultsToRooms() {
        let context = makeContext()

        #expect(context.session.drawingType == .room)
        context.session.setDrawingType(.hexGrid)
        #expect(context.session.drawingType == .room)
        context.controller.changeDrawingType(.door, editorModel: context.session)
        #expect(context.session.drawingType == .door)
    }

    @Test("A new wall is hidden and no room, and the taps that follow are its polygon, not a thickness")
    func wallIsAPolygon() throws {
        let context = makeContext()
        context.controller.changeDrawingType(.wall, editorModel: context.session)
        let id = try #require(context.controller.addEntry(editorModel: context.session))

        for point in [CGPoint(x: 50, y: 50), CGPoint(x: 300, y: 60), CGPoint(x: 310, y: 120), CGPoint(x: 150, y: 90), CGPoint(x: 40, y: 140)] {
            context.controller.releaseAction(at: point, map: context.map, editorModel: context.session, hasEditableEntry: true)
        }

        let copy = try #require(context.session.workingCopy)
        let wall = try #require(copy.entries.first { $0.id == id })
        #expect(wall.roomType == .wall)
        #expect(wall.isStructure)
        #expect(!wall.isRoom)
        #expect(wall.displayState == DisplayStateMask.groupHidden.rawValue)
        #expect(context.controller.editController.editorModel.sheetEditorModel.entryId == id)
        #expect(context.session.editEntries.entries.first?.id == id)
        #expect(context.session.editEntries.entries.first?.coordinates.count == 5, "every tap is a point, as in a room")
        #expect(context.session.entries.entries.isEmpty, "a wall is no room on the canvas")
    }

    @Test("Switching the type puts the entry being edited down and keeps its outline")
    func switchingEndsEditing() throws {
        let context = makeContext()
        let room = try #require(context.controller.addEntry(editorModel: context.session))
        for point in [CGPoint(x: 10, y: 10), CGPoint(x: 90, y: 10), CGPoint(x: 90, y: 90)] {
            context.controller.releaseAction(at: point, map: context.map, editorModel: context.session, hasEditableEntry: true)
        }

        context.controller.changeDrawingType(.wall, editorModel: context.session)

        #expect(context.session.drawingType == .wall)
        #expect(context.controller.editController.editorModel.sheetEditorModel.entryId == nil)
        #expect(context.session.editEntries.entries.isEmpty)
        #expect(context.session.workingCopy?.entries.first { $0.id == room }?.coordinates.count == 3)
        #expect(context.session.entries.entries.contains { $0.id == room }, "the room stays on the canvas")
    }

    @Test("A texture and a height set while the wall is edited survive the next outline change")
    func fieldsSurviveOutlineCommit() throws {
        let context = makeContext()
        context.controller.changeDrawingType(.wall, editorModel: context.session)
        let id = try #require(context.controller.addEntry(editorModel: context.session))
        for point in [CGPoint(x: 10, y: 10), CGPoint(x: 90, y: 10), CGPoint(x: 90, y: 90)] {
            context.controller.releaseAction(at: point, map: context.map, editorModel: context.session, hasEditableEntry: true)
        }
        let photoId = UUID()

        #expect(context.controller.setStructureTexture(photoId, entryId: id, editorModel: context.session))
        #expect(context.controller.stepStructureHeight(higher: true, entryId: id, editorModel: context.session))
        context.controller.commitEntryCoordinates(entryId: id, editorModel: context.session)

        let wall = try #require(context.session.workingCopy?.entries.first { $0.id == id })
        #expect(wall.textureId == photoId)
        #expect(wall.standingHeight == Double(MapStructureShape.defaultHeight(for: .wall, forCanvas: context.session.canvasSize)) * MapStructureShape.heightStep)
        #expect(wall.coordinates.count == 3, "the outline is not lost to the field change")
    }

    @Test("Higher and Lower change the height by a step, each one undo step")
    func heightSteps() throws {
        let context = makeContext()
        context.controller.changeDrawingType(.door, editorModel: context.session)
        let id = try #require(context.controller.addEntry(editorModel: context.session))
        let copy = try #require(context.session.workingCopy)
        let standard = Double(MapStructureShape.defaultHeight(for: .door, forCanvas: context.session.canvasSize))

        #expect(context.controller.stepStructureHeight(higher: true, entryId: id, editorModel: context.session))
        #expect(copy.entries.first { $0.id == id }?.standingHeight == standard * MapStructureShape.heightStep)
        #expect(context.controller.stepStructureHeight(higher: false, entryId: id, editorModel: context.session))
        #expect(try #require(copy.entries.first { $0.id == id }?.standingHeight) - standard < 0.000_001)

        #expect(context.controller.undo(editorModel: context.session))
        #expect(context.session.workingCopy?.entries.first { $0.id == id }?.standingHeight == standard * MapStructureShape.heightStep)
    }

    @Test("A door and a window take their own type")
    func doorsAndWindows() throws {
        let context = makeContext()
        context.controller.changeDrawingType(.door, editorModel: context.session)
        let door = try #require(context.controller.addEntry(editorModel: context.session))
        context.controller.changeDrawingType(.window, editorModel: context.session)
        let window = try #require(context.controller.addEntry(editorModel: context.session))

        let copy = try #require(context.session.workingCopy)
        #expect(copy.entries.first { $0.id == door }?.roomType == .door)
        #expect(copy.entries.first { $0.id == window }?.roomType == .window)
    }

    @Test("Deleting a wall removes it, ends its editing and is one undo step")
    func deleteWall() throws {
        let context = makeContext()
        context.controller.changeDrawingType(.wall, editorModel: context.session)
        let id = try #require(context.controller.addEntry(editorModel: context.session))
        for point in [CGPoint(x: 10, y: 10), CGPoint(x: 90, y: 10), CGPoint(x: 90, y: 90)] {
            context.controller.releaseAction(at: point, map: context.map, editorModel: context.session, hasEditableEntry: true)
        }

        #expect(context.controller.deleteStructure(entryId: id, editorModel: context.session))
        #expect(context.session.workingCopy?.entries.contains { $0.id == id } == false)
        #expect(context.session.editEntries.entries.isEmpty)
        #expect(context.controller.editController.editorModel.sheetEditorModel.entryId == nil)
        #expect(!context.session.structures.contains { $0.id == id })

        #expect(context.controller.undo(editorModel: context.session))
        #expect(context.session.workingCopy?.entries.first { $0.id == id }?.coordinates.count == 3)
    }

    @Test("A room is not deleted like a structure")
    func roomIsNoStructure() throws {
        let context = makeContext()
        let room = try #require(context.controller.addEntry(editorModel: context.session))

        #expect(!context.controller.deleteStructure(entryId: room, editorModel: context.session))
        #expect(context.session.workingCopy?.entries.contains { $0.id == room } == true)
    }

    @Test("A tap on a wall picks it to be edited and switches the type, but only while no entry is being edited")
    func tapPicksAWall() throws {
        let context = makeContext()
        context.controller.changeDrawingType(.wall, editorModel: context.session)
        let id = try #require(context.controller.addEntry(editorModel: context.session))
        for point in [CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 100), CGPoint(x: 300, y: 130), CGPoint(x: 100, y: 130)] {
            context.controller.releaseAction(at: point, map: context.map, editorModel: context.session, hasEditableEntry: true)
        }
        let inside = context.session.viewportPoint(fromContent: try #require(context.session.editEntries.entries.first?.coordinates.first))

        // The wall is being edited: the tap belongs to its points.
        #expect(!context.controller.selectStructure(atViewport: inside, editorModel: context.session))

        context.controller.endEditingEntry(editorModel: context.session)
        context.session.setDrawingType(.room)
        #expect(context.controller.selectStructure(atViewport: inside, editorModel: context.session))
        #expect(context.session.drawingType == .wall)
        #expect(context.controller.editController.editorModel.sheetEditorModel.entryId == id)
        #expect(context.session.editEntries.entries.first?.id == id)
    }

    @Test("Undo brings back the type of the entry that was being edited")
    func undoRestoresType() throws {
        let context = makeContext()
        context.controller.changeDrawingType(.wall, editorModel: context.session)
        let id = try #require(context.controller.addEntry(editorModel: context.session))
        context.controller.releaseAction(at: CGPoint(x: 20, y: 20), map: context.map, editorModel: context.session, hasEditableEntry: true)
        context.controller.changeDrawingType(.room, editorModel: context.session)

        #expect(context.controller.undo(editorModel: context.session))
        #expect(context.session.drawingType == .wall)
        #expect(context.controller.editController.editorModel.sheetEditorModel.entryId == id)
    }

    private struct Context {
        let controller: MapEditController
        let session: MapEditorSession
        let map: MapModel
    }

    private func makeContext() -> Context {
        let map = MapModel(
            id: UUID(),
            name: "Structure Test Map",
            entries: [],
            displayConfig: DisplayConfigModel(
                id: UUID(),
                tileCoordinates: [],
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
