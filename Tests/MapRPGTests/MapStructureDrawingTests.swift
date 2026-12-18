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
@Suite("Drawing walls, doors and windows in the editor", .serialized)
struct MapStructureDrawingEditorTests {
    @Test("The editor draws rooms until another type is chosen")
    func defaultsToRooms() {
        let context = makeContext()

        #expect(context.session.drawingType == .room)
        #expect(!context.session.drawsStructures)
        context.session.setDrawingType(.hexGrid)
        #expect(context.session.drawingType == .room, "a hex grid is not drawn by hand")
        context.session.setDrawingType(.door)
        #expect(context.session.drawsStructures)
    }

    @Test("Two taps make a wall of the chosen type, hidden and not a room, and the next tap continues from its end")
    func twoTapsMakeAPiece() throws {
        let context = makeContext()
        context.session.setDrawingType(.wall)

        #expect(context.controller.drawStructurePoint(atViewport: CGPoint(x: 50, y: 100), editorModel: context.session) == nil)
        #expect(context.session.pendingStructureStart != nil)
        let first = try #require(context.controller.drawStructurePoint(atViewport: CGPoint(x: 250, y: 100), editorModel: context.session))

        let copy = try #require(context.session.workingCopy)
        let wall = try #require(copy.entries.first { $0.id == first })
        #expect(wall.roomType == .wall)
        #expect(wall.coordinates.count == 4)
        #expect(wall.isStructure)
        #expect(!wall.isRoom)
        #expect(context.session.structures.contains { $0.id == first })
        #expect(context.session.entries.entries.isEmpty, "a wall is no room on the canvas")

        // The chain goes on from the end of the first piece.
        let second = try #require(context.controller.drawStructurePoint(atViewport: CGPoint(x: 250, y: 300), editorModel: context.session))
        #expect(copy.entries.count == 2)
        #expect(copy.entries.first { $0.id == second }?.roomType == .wall)
    }

    @Test("A drawn piece gets the height of its type, and Higher and Lower change it by a step, each one undo step")
    func heightSteps() throws {
        let context = makeContext()
        context.session.setDrawingType(.door)
        context.controller.drawStructurePoint(atViewport: CGPoint(x: 50, y: 100), editorModel: context.session)
        let id = try #require(context.controller.drawStructurePoint(atViewport: CGPoint(x: 250, y: 100), editorModel: context.session))
        let copy = try #require(context.session.workingCopy)
        let drawn = try #require(copy.entries.first { $0.id == id }?.standingHeight)
        #expect(drawn == Double(MapStructureShape.defaultHeight(for: .door, forCanvas: context.session.canvasSize)))

        #expect(context.controller.stepStructureHeight(higher: true, entryId: id, editorModel: context.session))
        #expect(copy.entries.first { $0.id == id }?.standingHeight == drawn * MapStructureShape.heightStep)
        #expect(context.controller.stepStructureHeight(higher: false, entryId: id, editorModel: context.session))
        #expect(try #require(copy.entries.first { $0.id == id }?.standingHeight) - drawn < 0.000_001)

        #expect(context.controller.undo(editorModel: context.session))
        #expect(context.session.workingCopy?.entries.first { $0.id == id }?.standingHeight == drawn * MapStructureShape.heightStep)
    }

    @Test("A door and a window take their own type")
    func doorsAndWindows() throws {
        let context = makeContext()
        context.session.setDrawingType(.door)
        context.controller.drawStructurePoint(atViewport: CGPoint(x: 10, y: 10), editorModel: context.session)
        let door = try #require(context.controller.drawStructurePoint(atViewport: CGPoint(x: 90, y: 10), editorModel: context.session))
        context.session.setDrawingType(.window)
        #expect(context.session.pendingStructureStart == nil, "changing the type ends the chain")
        context.controller.drawStructurePoint(atViewport: CGPoint(x: 10, y: 50), editorModel: context.session)
        let window = try #require(context.controller.drawStructurePoint(atViewport: CGPoint(x: 90, y: 50), editorModel: context.session))

        let copy = try #require(context.session.workingCopy)
        #expect(copy.entries.first { $0.id == door }?.roomType == .door)
        #expect(copy.entries.first { $0.id == window }?.roomType == .window)
    }

    @Test("Drawing a piece is one undo step")
    func undo() throws {
        let context = makeContext()
        context.session.setDrawingType(.wall)
        context.controller.drawStructurePoint(atViewport: CGPoint(x: 50, y: 100), editorModel: context.session)
        context.controller.drawStructurePoint(atViewport: CGPoint(x: 250, y: 100), editorModel: context.session)

        #expect(context.controller.undo(editorModel: context.session))
        #expect(context.session.workingCopy?.entries.isEmpty == true)
    }

    @Test("A tap on the start again draws nothing and keeps the start")
    func sameTapDrawsNothing() {
        let context = makeContext()
        context.session.setDrawingType(.wall)
        context.controller.drawStructurePoint(atViewport: CGPoint(x: 50, y: 100), editorModel: context.session)
        let start = context.session.pendingStructureStart

        #expect(context.controller.drawStructurePoint(atViewport: CGPoint(x: 50, y: 100), editorModel: context.session) == nil)
        #expect(context.session.pendingStructureStart == start)
        #expect(context.session.workingCopy?.entries.isEmpty == true)
    }

    @Test("Nothing is drawn while the room type is chosen")
    func roomTypeDrawsNothing() {
        let context = makeContext()

        #expect(context.controller.drawStructurePoint(atViewport: CGPoint(x: 50, y: 100), editorModel: context.session) == nil)
        #expect(context.session.pendingStructureStart == nil)
    }

    private struct Context {
        let controller: MapEditController
        let session: MapEditorSession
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
        return Context(controller: controller, session: session)
    }
}
#endif
