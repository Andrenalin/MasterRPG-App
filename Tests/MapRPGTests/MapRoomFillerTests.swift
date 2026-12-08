// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import SwiftUI
import Testing

@testable import MapRPG

@Suite("Fill tool: finding a room from a tap")
struct MapRoomFillerTests {
    private static let width = 600
    private static let height = 400

    /// Two rooms with a floor of about one color, side by side, in a white surrounding: outer
    /// walls from (50, 50) to (550, 350) and a divider at x = 297, all 6 pixels thick. A grid of
    /// 2 pixel lines, a little darker than the floor, lies over everything.
    private static func picture(grid: Bool = true, canvasSize: CGSize = CGSize(width: width, height: height)) -> MapFillPicture {
        var rgb = [UInt8](repeating: 235, count: width * height * 3)
        func paint(x: Int, y: Int, width rectWidth: Int, height rectHeight: Int, _ color: (UInt8, UInt8, UInt8)) {
            for row in max(0, y)..<min(height, y + rectHeight) {
                for column in max(0, x)..<min(width, x + rectWidth) {
                    let index = (row * width + column) * 3
                    rgb[index] = color.0
                    rgb[index + 1] = color.1
                    rgb[index + 2] = color.2
                }
            }
        }
        paint(x: 50, y: 50, width: 506, height: 306, (60, 50, 45))
        paint(x: 56, y: 56, width: 494, height: 294, (140, 130, 120))
        paint(x: 297, y: 50, width: 6, height: 306, (60, 50, 45))
        if grid {
            for x in stride(from: 80, to: 550, by: 30) { paint(x: x, y: 56, width: 2, height: 294, (110, 100, 92)) }
            for y in stride(from: 80, to: 350, by: 30) { paint(x: 56, y: y, width: 494, height: 2, (110, 100, 92)) }
        }
        // Rebuild the walls over the grid lines of the divider.
        paint(x: 297, y: 50, width: 6, height: 306, (60, 50, 45))
        return MapRoomFiller.prepare(rgb: rgb, width: width, height: height, canvasSize: canvasSize)!
    }

    @Test("A tap fills the room around it and stops at the walls")
    func fillsTheTappedRoom() throws {
        let room = try #require(MapRoomFiller.fillRoom(in: Self.picture(), at: CGPoint(x: 150, y: 200), tolerance: 1))
        let bounds = try #require(room.polygon.bounds)

        #expect(room.polygon.count >= 3)
        #expect(bounds.minX >= 50 && bounds.maxX <= 300)
        #expect(bounds.minY >= 50 && bounds.maxY <= 356)
        // Most of the room: the room is 241 x 294 pixels.
        #expect(bounds.width > 220 && bounds.height > 270)
    }

    @Test("The room next to it is a room of its own")
    func otherRoomIsSeparate() throws {
        let room = try #require(MapRoomFiller.fillRoom(in: Self.picture(), at: CGPoint(x: 450, y: 200), tolerance: 1))
        let bounds = try #require(room.polygon.bounds)

        #expect(bounds.minX >= 296 && bounds.maxX <= 556)
        #expect(bounds.width > 220)
    }

    @Test("Thin grid lines over the floor do not cut the room")
    func gridDoesNotCutTheRoom() throws {
        let room = try #require(MapRoomFiller.fillRoom(in: Self.picture(grid: true), at: CGPoint(x: 100, y: 100), tolerance: 1))
        let bounds = try #require(room.polygon.bounds)

        #expect(bounds.width > 220 && bounds.height > 270)
    }

    @Test("A tap on a wall or outside finds no room")
    func tapOnWallFindsNothing() {
        let picture = Self.picture()

        #expect(MapRoomFiller.fillRoom(in: picture, at: CGPoint(x: 300, y: 200), tolerance: 1) == nil)
        // The surroundings are an area as well, but they reach the border of the picture; a tap
        // outside the picture finds nothing.
        #expect(MapRoomFiller.fillRoom(in: picture, at: CGPoint(x: -5, y: 10), tolerance: 1) == nil)
        #expect(MapRoomFiller.fillRoom(in: picture, at: CGPoint(x: 5000, y: 10), tolerance: 1) == nil)
    }

    @Test("The room is in the map's coordinates, not the picture's")
    func usesContentCoordinates() throws {
        let picture = Self.picture(canvasSize: CGSize(width: 1200, height: 800))
        // The left room's middle, at twice the picture's coordinates.
        let room = try #require(MapRoomFiller.fillRoom(in: picture, at: CGPoint(x: 300, y: 400), tolerance: 1))
        let bounds = try #require(room.polygon.bounds)

        #expect(bounds.minX >= 100 && bounds.maxX <= 600)
        #expect(bounds.minY >= 100 && bounds.maxY <= 712)
    }

    @Test("A larger tolerance fills at least as much")
    func toleranceGrowsTheRoom() throws {
        let picture = Self.picture()
        let tight = try #require(MapRoomFiller.fillRoom(in: picture, at: CGPoint(x: 150, y: 200), tolerance: 0.4))
        let loose = try #require(MapRoomFiller.fillRoom(in: picture, at: CGPoint(x: 150, y: 200), tolerance: 2.5))

        #expect(loose.share >= tight.share)
    }
}

@MainActor
@Suite("Fill tool in the editor", .serialized)
struct MapFillDetectionEditorTests {
    private func makeSession(displayMode: MapDisplayMode = .master, isTileEditor: Bool = false) -> (MapEditController, MapEditorSession) {
        let map = MapModel(
            id: UUID(),
            name: "Fill Test Map",
            displayConfig: DisplayConfigModel(id: UUID(), tileCoordinates: [], border: DisplayBorderViewModel(id: UUID())),
            width: 400,
            height: 200,
            mapPins: []
        )
        let root = MapRootModel.previewFixture(models: [map])
        let controller = MapEditController(editController: root.editController)
        let session = MapEditorSession(
            map: map,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 400, height: 200),
            configuration: MapEditorConfiguration(mode: .edit, displayMode: displayMode, isTileEditor: isTileEditor)
        )
        return (controller, session)
    }

    @Test("Without a usable picture the tool reports that the map could not be analyzed")
    func noPictureFails() {
        let (controller, session) = makeSession()
        #expect(session.canFillRooms)

        controller.startRoomFill(editorModel: session)

        #expect(session.fillDetection.phase == .failed)
        #expect(session.fillDetection.isVisible)
        controller.dismissRoomFill(editorModel: session)
        #expect(session.fillDetection.phase == .idle)
        #expect(!session.fillDetection.isVisible)
    }

    @Test("No fill tool in the player display mode or the tile editor")
    func gatedByTheEditorMode() {
        #expect(!makeSession(displayMode: .player).1.canFillRooms)
        #expect(!makeSession(isTileEditor: true).1.canFillRooms)
    }

    @Test("The model keeps the rooms of the taps and forgets them on clear")
    func modelKeepsRooms() throws {
        let model = MapFillDetectionModel()
        let picture = try #require(MapRoomFiller.prepare(
            rgb: [UInt8](repeating: 128, count: 16 * 16 * 3),
            width: 16,
            height: 16,
            canvasSize: CGSize(width: 16, height: 16)
        ))
        model.begin()
        #expect(model.phase == .preparing)
        #expect(!model.isReady)
        model.ready(with: picture)
        #expect(model.isReady)

        let room = MapFilledRoom(seed: CGPoint(x: 1, y: 1), polygon: [.zero, CGPoint(x: 4, y: 0), CGPoint(x: 4, y: 4)], share: 0.1)
        model.add(seed: room.seed, room: room)
        #expect(model.rooms.count == 1)
        #expect(!model.lastTapMissed)

        model.add(seed: CGPoint(x: 9, y: 9), room: nil)
        #expect(model.rooms.count == 1)
        #expect(model.lastTapMissed)

        model.clearRooms()
        #expect(model.rooms.isEmpty)
        #expect(model.isReady)
    }

    @Test("Starting the wall detection turns the fill tool off")
    func wallDetectionReplacesFillTool() {
        let (controller, session) = makeSession()
        controller.startRoomFill(editorModel: session)
        #expect(session.fillDetection.isVisible)

        controller.startWallDetection(editorModel: session)

        #expect(!session.fillDetection.isVisible)
    }
}
#endif
